#include "CallEngineHost.hpp"
#include "CallAlertDialog.hpp"
#include "LockCallOverlay.hpp"
#include "../ZaloService.hpp"
#include <sys/resource.h>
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

#include "CallEngineHostInternal.hpp"

using namespace callengine;

// Python needs far more than the stock 3 MiB data limit; the community headless-mem addon raises it.
static bool pythonCannotRun()
{
    struct rlimit rl;
    if (::getrlimit(RLIMIT_DATA, &rl) != 0) return true;
    return rl.rlim_cur != RLIM_INFINITY && rl.rlim_cur < 64u * 1024u * 1024u;
}

CallEngineHost::CallEngineHost(QObject *parent)
    : QObject(parent)
    , m_socket(new QLocalSocket(this))
    , m_process(0)
    , m_probe(0)
    , m_probeStarted(false)
    , m_probeSeq(0)
    , m_dialog(new CallAlertDialog(this))
    , m_overlay(new LockCallOverlay(this))
    , m_service(0)
    , m_state(QLatin1String("idle"))
    , m_lastCallMs(0)
    , m_video(false)
    , m_engineReady(false)
    , m_released(false)
    , m_accepted(false)
    , m_confirmed(false)
    , m_attachOnly(false)
    , m_attached(false)
    , m_engineBroken(pythonCannotRun())
    , m_engineDead(false)
    , m_readyFalse(0)
    , m_connectTries(0)
    , m_lastFailMs(0)
{
    connect(m_overlay, SIGNAL(action(QString)), this, SLOT(onOverlayAction(QString)));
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

// paths (same layout rules as VoiceCallBridge)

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

// frame helpers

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

// entry points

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
            m_overlay->close("ended");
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
    const QString peerId = data.value("uidN").toString();
    const QString avatar = m_service ? m_service->localAvatarFor(peerId) : QString();
    if (!LockCallOverlay::available() || !m_overlay->launch(m_peerName, avatar))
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
    m_overlay->close("ui_foreground");
    m_dialog->close(); m_dialog->stopRinging();
    stopProbe(1500);

    // The UI came up before the engine confirmed the call: hand it the request frame so it is not lost.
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
        m_overlay->close("ended");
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
        if (!m_accepted && !m_overlay->isActive() && !m_dialog->isShowing()) m_dialog->showIncoming(m_peerName, m_video);
    } else if (st == "connected") {
        if (m_overlay->isActive()) { m_dialog->stopRinging(); m_overlay->setConnected(); return; }
        if (m_dialog->kind() == CallAlertDialog::Incoming) m_dialog->close(); m_dialog->stopRinging();
        // Answered from the dialog: give the app a few seconds to come up before putting another dialog on screen.
        if (!m_acceptWatchdog.isActive() && !ServiceHandoff::isUiAlive() && !m_dialog->isShowing())
            m_dialog->showInCall(m_peerName, m_video);
    } else {
        // answering / negotiating / calling / ringing
        if (m_dialog->kind() == CallAlertDialog::Incoming) m_dialog->close(); m_dialog->stopRinging();
    }
}

// lock screen buttons

void CallEngineHost::onOverlayAction(const QString &action)
{
    qDebug() << "[CallHost] lock screen:" << action << "engineDead=" << m_engineDead;
    QVariantMap f;
    if (action == "silence") {
        m_dialog->silence();
    } else if (action == "accept") {
        m_dialog->muteRinging();
        if (m_engineDead) {          // no audio possible here: unlock and let the app take the call
            m_accepted = true;
            writePendingCall(true);
            m_overlay->close("unlock");
            m_overlay->openAppWhenUnlocked();
        } else {
            onAccepted();
            m_overlay->setConnecting();
        }
    } else if (action == "decline") {
        m_dialog->stopRinging();
        m_overlay->close("ended");
        onDeclined();
    } else if (action == "hangup") {
        m_overlay->close("ended");
        onHangupRequested();
    } else if (action == "mute") {
        m_overlay->toggleMuted();
        f["action"] = "mute"; f["muted"] = m_overlay->muted();
        queueFrame(f);
    } else if (action == "speaker") {
        m_overlay->toggleSpeaker();
        f["action"] = "speaker"; f["on"] = m_overlay->speaker();
        queueFrame(f);
    } else if (action == "video") {  // the helper asks for the unlock itself; the engine keeps the call
        m_overlay->close("ui_foreground");
        m_overlay->openAppWhenUnlocked();
    }
}

// dialog choices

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
    m_overlay->close("ended");
    m_dialog->close(); m_dialog->stopRinging();
    stopProbe(0);
    m_pending.clear();
    m_state = QLatin1String("idle");
    m_requestFrame.clear();
    m_idleQuit.start();
}

// decline without the app / without Python

// the call for the app to pick up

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

// the native helper (session_probe)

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

