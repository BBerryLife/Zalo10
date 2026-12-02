#include "CallEngineHost.hpp"
#include "CallAlertDialog.hpp"
#include "../ServiceHandoff.hpp"
#include "../../utils/json/ZaloMessageJson.hpp"

#include <QLocalSocket>
#include <QProcess>
#include <QSettings>
#include <QDir>
#include <QCoreApplication>
#include <QFile>
#include <QFileInfo>
#include <QDateTime>
#include <QStringList>
#include <QDebug>

namespace {
const int kMaxConnectTries = 25;       // 25 * 300 ms: python3.2 + session_probe start slowly
const int kMaxFrame = 1024 * 1024;
const int kStaleMs = 60000;            // same limit as callcore.py
const int kGuardMs = 45000;            // request shown, engine never confirmed it (a call rings for ~45 s)
const int kAcceptWatchdogMs = 5000;    // accepted, the app should be up by now
const int kIdleQuitMs = 2500;
}

CallEngineHost::CallEngineHost(QObject *parent)
    : QObject(parent)
    , m_socket(new QLocalSocket(this))
    , m_process(0)
    , m_probe(0)
    , m_probeStarted(false)
    , m_probeSeq(0)
    , m_dialog(new CallAlertDialog(this))
    , m_state(QLatin1String("idle"))
    , m_lastCallMs(0)
    , m_video(false)
    , m_engineReady(false)
    , m_released(false)
    , m_accepted(false)
    , m_confirmed(false)
    , m_attachOnly(false)
    , m_attached(false)
    , m_engineBroken(true)   // measured on the device: ulimit data = 3072 KB (soft = hard), Python dies with PyErr_NoMemory
    , m_engineDead(false)
    , m_readyFalse(0)
    , m_connectTries(0)
    , m_lastFailMs(0)
{
    connect(m_socket, SIGNAL(connected()),    this, SLOT(onConnected()));
    connect(m_socket, SIGNAL(disconnected()), this, SLOT(onDisconnected()));
    connect(m_socket, SIGNAL(readyRead()),    this, SLOT(onData()));

    m_retry.setSingleShot(true);
    m_retry.setInterval(300);
    connect(&m_retry, SIGNAL(timeout()), this, SLOT(connectEngine()));

    m_acceptWatchdog.setSingleShot(true);
    m_acceptWatchdog.setInterval(kAcceptWatchdogMs);
    connect(&m_acceptWatchdog, SIGNAL(timeout()), this, SLOT(onAcceptWatchdog()));

    m_idleQuit.setSingleShot(true);
    m_idleQuit.setInterval(kIdleQuitMs);
    connect(&m_idleQuit, SIGNAL(timeout()), this, SLOT(onIdleQuit()));

    m_probeTimer.setSingleShot(true);
    m_probeTimer.setInterval(10000);
    connect(&m_probeTimer, SIGNAL(timeout()), this, SLOT(onProbeDone()));

    m_guard.setSingleShot(true);
    m_guard.setInterval(kGuardMs);
    connect(&m_guard, SIGNAL(timeout()), this, SLOT(onGuard()));

    connect(m_dialog, SIGNAL(accepted()),        this, SLOT(onAccepted()));
    connect(m_dialog, SIGNAL(declined()),        this, SLOT(onDeclined()));
    connect(m_dialog, SIGNAL(hangupRequested()), this, SLOT(onHangupRequested()));
    connect(m_dialog, SIGNAL(unavailable()),     this, SLOT(onDialogUnavailable()));
    connect(m_dialog, SIGNAL(openAppRequested()), this, SLOT(onDialogOpenApp()));
}

CallEngineHost::~CallEngineHost()
{
    if (m_socket->state() == QLocalSocket::ConnectedState && m_state == QLatin1String("idle"))
        disconnectEngine(true);
}

// ---------------------------------------------------------------- paths (same layout rules as VoiceCallBridge)

QString CallEngineHost::appRoot() const
{
    QString cwd = QDir::cleanPath(QDir::currentPath());
    if (QFile::exists(cwd + "/app/native"))
        return cwd;
    const QString tail = "/app/native";
    if (cwd.endsWith(tail))
        return cwd.left(cwd.size() - tail.size());
    QString exe = QDir::cleanPath(QCoreApplication::applicationDirPath());   // .../app/native
    if (exe.endsWith(tail))
        return exe.left(exe.size() - tail.size());
    return cwd;
}

QString CallEngineHost::socketPath() const
{
    // Must be the same file VoiceCallBridge uses: the engine only accepts <appdata>/com.BerryLife.Zalo10.*/data/...
    return appRoot() + "/data/zaloone-engine.sock";
}

QString CallEngineHost::engineDir() const
{
    const QString root = appRoot();
    const QString candidates[] = {
        root + "/app/native/voice",
        QDir::cleanPath(QCoreApplication::applicationDirPath()) + "/voice",
        QDir::cleanPath(QDir::currentPath()) + "/voice"
    };
    for (int i = 0; i < 3; ++i)
        if (QFile::exists(candidates[i] + "/phone_engine.py"))
            return candidates[i];
    return QString();
}

// ---------------------------------------------------------------- frame helpers

QVariantMap CallEngineHost::asMap(const QVariant &v)
{
    if (v.type() == QVariant::String)
        return jsonToMap(v.toString().toUtf8());
    return v.toMap();
}

bool CallEngineHost::isStale(const QVariantMap &data)
{
    const double ts = data.value("ts").toDouble();
    if (ts <= 0) return false;
    return double(QDateTime::currentMSecsSinceEpoch()) - ts > kStaleMs;
}

// ---------------------------------------------------------------- entry points

void CallEngineHost::control(const QVariantMap &content)
{
    const QString act = content.value("act").toString();
    if (act != "request" && act != "cancel" && act != "end_call" && act != "reject" &&
        act != "busy" && act != "answer" && act != "answer_ack" && act != "ring_ring")
        return;
    qDebug() << "[CallHost] voip frame act=" << act << "uiAlive=" << ServiceHandoff::isUiAlive()
             << "state=" << m_state << "engineConnected=" << (m_socket->state() == QLocalSocket::ConnectedState);
    if (ServiceHandoff::isUiAlive()) return;     // the UI owns calls while it runs

    if (act != "request") {
        if (m_engineDead && m_state == QLatin1String("incoming")
            && (act == "cancel" || act == "end_call" || act == "reject" || act == "busy" || act == "answer")) {
            qDebug() << "[CallHost] call ended by the peer (no engine) -> dialog removed";
            clearPendingCall();
            m_dialog->close(); m_dialog->stopRinging();
            stopProbe(1500);
            m_guard.stop();
            m_state = QLatin1String("idle");
            m_engineDead = false;
            m_requestFrame.clear();
            return;
        }
        // cancel/end/busy for a call we never saw would only start Python for nothing.
        if (m_socket->state() != QLocalSocket::ConnectedState) return;
        QVariantMap f; f["action"] = "control"; f["content"] = content;
        queueFrame(f);
        return;
    }

    const QVariantMap data = asMap(content.value("data"));
    if (isStale(data)) { qDebug() << "[CallHost] stale call request ignored"; return; }

    QString callId = data.value("callId").toString();
    if (callId.isEmpty()) callId = data.value("id").toString();
    if (callId.isEmpty()) callId = content.value("callId").toString();
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (!callId.isEmpty() && callId == m_lastCallId && now - m_lastCallMs < kStaleMs) {          // repeated frame
        qDebug() << "[CallHost] repeated request ignored";
        return;
    }
    if (m_state != QLatin1String("idle")) {                                                      // already in a call
        qDebug() << "[CallHost] request ignored, state=" << m_state;
        return;
    }
    m_lastCallId = callId;
    m_lastCallMs = now;

    const QVariantMap params = asMap(data.value("params"));
    const QVariantMap extra  = asMap(params.value("extendData"));
    m_peerName = params.value("Dname").toString();
    m_video = (extra.value("callType").toInt() == 1);
    m_requestFrame = content;
    m_engineDead = false;
    // "Accept" starts the app through the OS (the service itself cannot: its own invoke answers NoTarget). The frame goes
    // along, and so does the fact that the user already pressed Accept: the app shows the call and answers it as soon
    // as its engine is up.
    writePendingCall(false);
    m_acceptData = QByteArray("zalo10:call-answer|") + variantToJsonCompact(QVariant(content));
    m_dialog->setAcceptData(m_acceptData);
    m_dialog->setBannerRingtone(true);    // no engine rings here: the media player plays res_hub/ringtone.wav
    m_dialog->startRinging();
    m_state = QLatin1String("incoming");
    m_confirmed = false;
    m_accepted = false;
    m_attached = false;
    m_released = false;
    m_idleQuit.stop();
    m_guard.start();
    qDebug() << "[CallHost] incoming call while the app is closed, video=" << m_video << "-> engine + dialog";

    QVariantMap f; f["action"] = "control"; f["content"] = content;
    if (m_engineBroken) {
        // The engine already crashed in this process (no memory for Python here): do not spend seconds on it again.
        m_engineDead = true;
        // The caller gives up 15 s after the request unless it gets the ringing ack (the engine sends it at once; with
        // it the call rings for 45 s). Without an engine the native helper sends it.
        ackRinging();
    } else {
        queueFrame(f);
        ensureEngine();
    }

    // Do not wait for Python: the dialog also plays the system alert/vibration straight away.
    m_dialog->showIncoming(m_peerName, m_video);
}

void CallEngineHost::release()
{
    if (m_released) return;
    m_released = true;
    qDebug() << "[CallHost] UI took over, state=" << m_state;

    m_retry.stop();
    m_guard.stop();
    m_idleQuit.stop();
    m_acceptWatchdog.stop();
    m_dialog->close(); m_dialog->stopRinging();
    stopProbe(1500);

    // The UI came up before the engine confirmed the call: hand it the frame the old way so it is not lost.
    const bool unconfirmed = (m_state == QLatin1String("incoming") && !m_confirmed && !m_requestFrame.isEmpty());
    const QByteArray payload = unconfirmed
        ? QByteArray("zalo10:call|") + variantToJsonCompact(QVariant(m_requestFrame)) : QByteArray();

    m_pending.clear();
    if (m_socket->state() != QLocalSocket::UnconnectedState) {
        m_socket->flush();
        m_socket->disconnectFromServer();   // no "quit": the call, if any, goes on and the UI attaches to it
    }
    m_engineReady = false;
    m_state = QLatin1String("idle");
    m_confirmed = false;
    m_accepted = false;
    m_requestFrame.clear();
    if (!payload.isEmpty()) emit fallbackOpenApp(payload);
}

void CallEngineHost::attachIfRunning()
{
    m_released = false;
    if (m_socket->state() != QLocalSocket::UnconnectedState || m_retry.isActive()) return;
    if (!QFile::exists(socketPath())) return;
    qDebug() << "[CallHost] UI is gone -> looking for a running engine";
    m_attachOnly = true;
    m_attached = true;
    m_connectTries = 0;
    connectEngine();
}

// ---------------------------------------------------------------- engine lifecycle

void CallEngineHost::ensureEngine()
{
    if (m_socket->state() == QLocalSocket::ConnectedState || m_retry.isActive())
        return;
    m_attachOnly = false;
    m_connectTries = 0;
    connectEngine();
}

void CallEngineHost::connectEngine()
{
    if (m_socket->state() != QLocalSocket::UnconnectedState)
        return;
    m_socket->connectToServer(socketPath());
    if (m_socket->waitForConnected(150))
        return;
    m_socket->abort();

    if (m_attachOnly) {            // nothing running: nothing to attach to
        m_attachOnly = false;
        m_attached = false;
        return;
    }
    if (m_connectTries == 0) {
        startEngineProcess();
        if (engineDir().isEmpty() || !QFile::exists("/usr/bin/python3.2")) {
            failEngine();
            return;
        }
    }
    if (++m_connectTries < kMaxConnectTries) {
        m_retry.start();
    } else {
        qDebug() << "[CallHost] engine did not come up; socket=" << socketPath();
        failEngine();
    }
}

void CallEngineHost::startEngineProcess()
{
    const QString dir = engineDir();
    if (dir.isEmpty()) {
        qDebug() << "[CallHost] engine files not found; cwd=" << QDir::currentPath()
                 << "appDir=" << QCoreApplication::applicationDirPath() << "root=" << appRoot();
        return;
    }
    if (!QFile::exists("/usr/bin/python3.2")) {
        qDebug() << "[CallHost] /usr/bin/python3.2 not found";
        return;
    }
    if (m_process && m_process->state() != QProcess::NotRunning)
        return;

    QSettings s("BerryLife", "Zalo10");
    s.sync();
    const QString settings = s.fileName();

    if (!m_process) {
        m_process = new QProcess(this);
        m_process->setProcessChannelMode(QProcess::MergedChannels);
        connect(m_process, SIGNAL(finished(int, QProcess::ExitStatus)), this, SLOT(onProcessFinished()));
        connect(m_process, SIGNAL(readyRead()), this, SLOT(onProcessOutput()));
    }
    // Identical environment to VoiceCallBridge::startEngineProcess().
    // /bin/sh here has no `tr`, and its ulimit rejects "unlimited": print the limits as they are and try to raise the
    // soft limits to the hard ones (Python died with PyErr_NoMemory when started from this process).
    const char *script =
        "echo limits-before; ulimit -a 2>&1; "
        "for o in d v m s; do h=$(ulimit -H -$o 2>/dev/null); ulimit -S -$o \"$h\" 2>&1; done; "
        "echo limits-after; ulimit -a 2>&1; "
        "export PYTHONHOME=/usr Q10_CA_FILE=\"$1/q10-ca.pem\" "
        "PYTHONPATH=\"$1:/usr/lib/python32.zip:/usr/lib/python3.2/lib-dynload\" "
        "LD_LIBRARY_PATH=/usr/lib/qt4/lib:/base/usr/lib:/base/lib:/base/lib/dll:/proc/boot; "
        "exec /usr/bin/python3.2 \"$1/phone_engine.py\" --settings \"$2\" --socket \"$3\"";
    QStringList args;
    args << "-c" << QString::fromLatin1(script) << "sh" << dir << settings << socketPath();
    qDebug() << "[CallHost] starting engine, dir=" << dir << "socket=" << socketPath();
    m_process->start("/bin/sh", args);
}

void CallEngineHost::onProcessOutput()
{
    QByteArray out = m_process->readAll();
    if (out.size() > 2000) out.truncate(2000);
    qDebug() << "[CallHost] engine:" << QString::fromUtf8(out.constData(), out.size()).trimmed();
}

void CallEngineHost::onProcessFinished()
{
    qDebug() << "[CallHost] engine process exited, code=" << (m_process ? m_process->exitCode() : -1)
             << "status=" << (m_process ? (int)m_process->exitStatus() : -1);
    if (m_state == QLatin1String("incoming") && !m_confirmed && !m_engineDead
        && m_socket->state() != QLocalSocket::ConnectedState) {
        m_engineBroken = true;
        failEngine();
    }
}

void CallEngineHost::onConnected()
{
    m_buffer.clear();
    m_retry.stop();
    m_readyFalse = 0;
    // First frame, before the engine can see any call: no libbps popups, no auto-open of the app. This class
    // (and VoiceCallBridge, when the UI is the client) shows the Accept/Decline dialog.
    QVariantMap nui; nui["action"] = "native_ui"; nui["enabled"] = true;
    sendFrame(nui);
    // The service shows no pictures: do not send it the received video (up to ~15 large frames a second).
    QVariantMap vrx; vrx["action"] = "video_rx"; vrx["enabled"] = false;
    sendFrame(vrx);
}

void CallEngineHost::onDisconnected()
{
    m_engineReady = false;
    m_buffer.clear();
    if (m_released || ServiceHandoff::isUiAlive())
        return;                         // the UI connected (newest client wins) or is about to
    if (m_state != QLatin1String("idle")) {
        qDebug() << "[CallHost] engine connection lost during a call; reconnecting";
        m_attachOnly = true;            // do not start a second engine: it is there or the call is gone
        m_connectTries = 1;
        m_retry.start();
    }
}

void CallEngineHost::failEngine()
{
    m_retry.stop();
    m_acceptWatchdog.stop();
    m_lastFailMs = QDateTime::currentMSecsSinceEpoch();
    m_pending.clear();
    if (m_socket->state() != QLocalSocket::UnconnectedState) m_socket->abort();

    const bool ringing = (m_state == QLatin1String("incoming") && !m_confirmed && !m_accepted && !m_requestFrame.isEmpty());
    if (ringing) {
        // No engine for this call (it crashed or cannot start in this process). The call itself is still ringing at
        // the caller: keep the dialog and the banner up; "Accept" starts the app through the OS with the call frame
        // in its data, and the app runs the call with its own engine. The guard timer removes them if nobody answers.
        qDebug() << "[CallHost] no engine for this call -> dialog/banner stay, Accept will start the app";
        m_engineDead = true;
        m_attachOnly = false;
        m_attached = false;
        return;
    }

    m_guard.stop();
    m_dialog->close(); m_dialog->stopRinging();
    m_state = QLatin1String("idle");
    m_confirmed = false;
    m_accepted = false;
    m_attachOnly = false;
    m_attached = false;
    m_requestFrame.clear();
}

void CallEngineHost::disconnectEngine(bool quitEngine)
{
    if (m_socket->state() == QLocalSocket::ConnectedState) {
        if (quitEngine) {
            QVariantMap q; q["action"] = "quit";
            sendFrame(q);
        }
        m_socket->flush();
        m_socket->disconnectFromServer();
    }
    m_engineReady = false;
    m_buffer.clear();
}

// ---------------------------------------------------------------- engine I/O

void CallEngineHost::sendFrame(const QVariantMap &frame)
{
    if (m_socket->state() != QLocalSocket::ConnectedState)
        return;
    QByteArray line = variantToJsonCompact(QVariant(frame));
    line.append('\n');
    m_socket->write(line);
}

void CallEngineHost::queueFrame(const QVariantMap &frame)
{
    m_pending.append(frame);
    flushPending();
}

void CallEngineHost::flushPending()
{
    while (!m_pending.isEmpty() && m_engineReady && m_socket->state() == QLocalSocket::ConnectedState)
        sendFrame(m_pending.takeFirst());
}

void CallEngineHost::onData()
{
    m_buffer.append(m_socket->readAll());
    int nl;
    while ((nl = m_buffer.indexOf('\n')) >= 0) {
        QByteArray line = m_buffer.left(nl);
        m_buffer.remove(0, nl + 1);
        if (line.isEmpty()) continue;
        // Received video arrives as huge "remote_video" lines. Nobody is looking at them here.
        if (line.startsWith("{\"data\": \"") && line.indexOf("\"event\": \"remote_video\"") >= 0) continue;
        applyEvent(jsonToMap(line));
    }
    if (m_buffer.size() > kMaxFrame) {
        m_buffer.clear();
        m_socket->abort();
    }
}

void CallEngineHost::applyEvent(const QVariantMap &event)
{
    const QString kind = event.value("event").toString();
    if (kind == "ready") {
        m_engineReady = event.value("voice_service").toBool();
        qDebug() << "[CallHost] engine ready, voice_service=" << m_engineReady;
        if (m_engineReady) {
            m_readyFalse = 0;
            flushPending();
        } else if (++m_readyFalse >= 2) {
            qDebug() << "[CallHost] native helper reports voice unavailable";
            failEngine();
        }
    } else if (kind == "state") {
        applyState(event);
    } else if (kind == "open_ui") {
        // Only meaningful after the user chose Accept (video call / "Mo Zalo"): until then the dialog is the UI.
        if (m_accepted) emit openAppRequested(m_acceptData);
    } else if (kind == "error") {
        const QString reason = event.value("reason").toString();
        qDebug() << "[CallHost] engine error:" << reason << "code=" << event.value("code").toString();
        if (reason == "invalid_ui_command") return;
        m_dialog->close(); m_dialog->stopRinging();
        if (!m_confirmed) failEngine();
    }
    // api_result / media_preparing / call_control / alert_status / local_choice are diagnostics: ignored.
}

void CallEngineHost::applyState(const QVariantMap &event)
{
    const QString st = event.value("state").toString();
    const QString reason = event.value("reason").toString();
    qDebug() << "[CallHost] state" << st << "reason=" << reason;

    if (st == "idle") {
        // Right after connecting the engine replays its current (idle) state: not the end of our call.
        if (!m_confirmed && reason.isEmpty()) {
            if (m_attached && m_pending.isEmpty()) m_idleQuit.start();   // reattached to an engine with nothing going on
            return;
        }
        m_state = QLatin1String("idle");
        m_confirmed = false;
        m_accepted = false;
        m_attached = false;
        m_requestFrame.clear();
        m_guard.stop();
        m_acceptWatchdog.stop();
        m_dialog->close(); m_dialog->stopRinging();
        m_idleQuit.start();              // the engine is not needed any more; let it exit
        return;
    }

    m_confirmed = true;
    m_guard.stop();
    m_idleQuit.stop();
    if (event.contains("video")) m_video = event.value("video").toBool();
    const QString name = event.value("name").toString();
    if (!name.isEmpty()) m_peerName = name;
    m_state = st;

    if (st == "incoming") {
        if (!m_accepted && !m_dialog->isShowing()) m_dialog->showIncoming(m_peerName, m_video);
    } else if (st == "connected") {
        if (m_dialog->kind() == CallAlertDialog::Incoming) m_dialog->close(); m_dialog->stopRinging();
        // Answered from the dialog: give the app a few seconds to come up before putting another dialog on screen.
        if (!m_acceptWatchdog.isActive() && !ServiceHandoff::isUiAlive() && !m_dialog->isShowing())
            m_dialog->showInCall(m_peerName, m_video);
    } else {
        // answering / negotiating / calling / ringing
        if (m_dialog->kind() == CallAlertDialog::Incoming) m_dialog->close(); m_dialog->stopRinging();
    }
}

// ---------------------------------------------------------------- dialog choices

void CallEngineHost::onAccepted()
{
    qDebug() << "[CallHost] Accept";
    m_accepted = true;
    writePendingCall(true);
    QVariantMap f; f["action"] = "answer";
    if (!m_engineDead) queueFrame(f);
    // The dialog button already asked the OS to open the app. If the UI is still not running after a few seconds
    // (locked device, invoke refused) the service asks once more itself.
    m_acceptWatchdog.start();
}

void CallEngineHost::onDeclined()
{
    qDebug() << "[CallHost] Decline, engineDead=" << m_engineDead;
    m_guard.stop();
    clearPendingCall();
    if (m_engineDead && m_state == QLatin1String("incoming")) {
        declineViaProbe();            // no engine: tell Zalo through the native helper; the app stays closed
        m_state = QLatin1String("idle");
        m_engineDead = false;
        m_requestFrame.clear();
        return;
    }
    QVariantMap f; f["action"] = "hangup";
    queueFrame(f);          // engine: 402 status 3 to Zalo = declined; the app stays closed
}

void CallEngineHost::onHangupRequested()
{
    QVariantMap f; f["action"] = "hangup";
    queueFrame(f);
}

void CallEngineHost::onDialogOpenApp()
{
    emit openAppRequested(m_acceptData);
}

void CallEngineHost::onDialogUnavailable()
{
    qDebug() << "[CallHost] no dialog could be shown";
}

void CallEngineHost::onAcceptWatchdog()
{
    if (ServiceHandoff::isUiAlive()) return;
    qDebug() << "[CallHost] app still not running after Accept -> asking again";
    emit openAppRequested(m_acceptData);
    if (m_state == QLatin1String("connected") && !m_dialog->isShowing())
        m_dialog->showInCall(m_peerName, m_video);
}

void CallEngineHost::onIdleQuit()
{
    if (m_released || m_state != QLatin1String("idle")) return;
    qDebug() << "[CallHost] call over -> stopping the engine";
    disconnectEngine(true);
    m_attached = false;
}

void CallEngineHost::onGuard()
{
    if (m_confirmed || m_state != QLatin1String("incoming")) return;
    qDebug() << "[CallHost] engine never confirmed the call -> dropping it";
    clearPendingCall();
    m_dialog->close(); m_dialog->stopRinging();
    stopProbe(0);
    m_pending.clear();
    m_state = QLatin1String("idle");
    m_requestFrame.clear();
    m_idleQuit.start();
}

// ---------------------------------------------------------------- decline without the app / without Python

// ---------------------------------------------------------------- the call for the app to pick up

void CallEngineHost::writePendingCall(bool accepted)
{
    QVariantMap saved;
    saved["frame"] = m_requestFrame;
    saved["accepted"] = accepted;
    QFile f(ServiceHandoff::pendingCallPath());
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        f.write(variantToJsonCompact(QVariant(saved)));
}

void CallEngineHost::clearPendingCall()
{
    QFile::remove(ServiceHandoff::pendingCallPath());
}

// ---------------------------------------------------------------- the native helper (session_probe)

bool CallEngineHost::callInfo(qlonglong &id, QString &peer, QString &session) const
{
    const QVariantMap d = asMap(m_requestFrame.value("data"));
    const QVariantMap p = asMap(d.value("params"));
    session = d.value("session").toString();
    if (session.isEmpty()) session = p.value("sessId").toString();
    id = d.value("callId").toLongLong();
    peer = d.value("uidN").toString();
    return !session.isEmpty() && id > 0 && !peer.isEmpty();
}

// One helper per call, started at once and left running until the call is over: Zalo's caller gives up after 15 s
// without the ringing ack, so there is no time to start it when it is needed. Frames wait until it has started.
void CallEngineHost::probeSend(int command, const QVariantMap &data)
{
    if (!m_probe) {
        const QString dir = engineDir();
        if (dir.isEmpty()) { qDebug() << "[CallHost] native helper: voice files not found"; return; }
        QSettings s("BerryLife", "Zalo10");
        s.sync();
        m_probe = new QProcess(this);
        m_probeStarted = false;
        m_probe->setProcessChannelMode(QProcess::MergedChannels);
        connect(m_probe, SIGNAL(started()), this, SLOT(onProbeStarted()));
        connect(m_probe, SIGNAL(readyRead()), this, SLOT(onProbeOutput()));
        connect(m_probe, SIGNAL(finished(int, QProcess::ExitStatus)), this, SLOT(onProbeDone()));
        const char *script =
            "export Q10_CA_FILE=\"$1/q10-ca.pem\" LD_LIBRARY_PATH=/usr/lib/qt4/lib:/base/usr/lib:/base/lib; "
            "exec \"$1/session_probe\" \"$2\" --serve";
        QStringList args;
        args << "-c" << QString::fromLatin1(script) << "sh" << dir << s.fileName();
        qDebug() << "[CallHost] starting the native helper";
        m_probe->start("/bin/sh", args);
    }
    QVariantMap frame;
    frame["id"] = ++m_probeSeq;
    frame["command"] = command;
    frame["data"] = data;
    QByteArray line = variantToJsonCompact(QVariant(frame));
    line.append('\n');
    qDebug() << "[CallHost] native helper: request" << command << "id" << m_probeSeq;
    if (m_probeStarted) m_probe->write(line);
    else m_probeQueue.append(line);
}

void CallEngineHost::onProbeStarted()
{
    m_probeStarted = true;
    qDebug() << "[CallHost] native helper started, queued requests:" << m_probeQueue.size();
    while (!m_probeQueue.isEmpty() && m_probe)
        m_probe->write(m_probeQueue.takeFirst());
}

void CallEngineHost::onProbeOutput()
{
    if (!m_probe) return;
    const QByteArray out = m_probe->readAll();
    int pos = 0;
    while (pos < out.size()) {      // one JSON answer per line: log only whether it worked
        int nl = out.indexOf('\n', pos);
        if (nl < 0) nl = out.size();
        const QByteArray line = out.mid(pos, nl - pos).trimmed();
        pos = nl + 1;
        if (line.isEmpty()) continue;
        const QVariantMap r = jsonToMap(line);
        if (r.contains("ok"))
            qDebug() << "[CallHost] native helper: answer id" << r.value("id").toInt()
                     << "ok=" << r.value("ok").toBool() << "error_code=" << r.value("error_code").toInt();
        else
            qDebug() << "[CallHost] native helper:" << QString::fromUtf8(line.left(160).constData(), qMin(160, line.size()));
    }
}

void CallEngineHost::onProbeDone()
{
    m_probeTimer.stop();
    if (!m_probe) return;
    QProcess *p = m_probe;
    m_probe = 0;
    m_probeStarted = false;
    m_probeQueue.clear();
    qDebug() << "[CallHost] native helper ended, exit code" << p->exitCode() << "status" << (int)p->exitStatus();
    p->disconnect(this);
    if (p->state() != QProcess::NotRunning) p->kill();
    p->deleteLater();
}

void CallEngineHost::stopProbe(int afterMs)
{
    if (!m_probe) return;
    if (afterMs <= 0) { onProbeDone(); return; }
    m_probe->closeWriteChannel();         // the helper ends at end of input; the timer is the safety net
    m_probeTimer.start(afterMs);
}

void CallEngineHost::ackRinging()
{
    qlonglong id; QString peer, session;
    if (!callInfo(id, peer, session)) { qDebug() << "[CallHost] cannot ack ringing: call data incomplete"; return; }
    QVariantMap data;
    data["callId"] = id;
    data["callerId"] = peer;
    probeSend(407, data);
}

// What CallCore.finish() sends for an incoming call: 402 with status 3 (declined).
void CallEngineHost::declineViaProbe()
{
    qlonglong id; QString peer, session;
    if (!callInfo(id, peer, session)) { qDebug() << "[CallHost] cannot decline: call data incomplete"; return; }
    QVariantMap data;
    data["callId"] = id;
    data["callerId"] = peer;
    data["status"] = 3;
    data["codec"] = QString::fromLatin1("[]\n");
    data["extendData"] = QString::fromLatin1("{}\n");
    data["rtcpAddress"] = QString();
    data["rtpAddress"] = QString();
    data["session"] = session;
    probeSend(402, data);
    stopProbe(4000);                      // leave time for the answer
}
