#include "VoiceCallBridge.hpp"
#include "VideoCallMedia.hpp"
#include "CallAlertDialog.hpp"
#include "../HubIntegration.hpp"
#include "../ServiceHandoff.hpp"
#include "../ZaloService.hpp"
#include "../../utils/json/ZaloMessageJson.hpp"

#include <bb/cascades/Application>
#include <bb/cascades/Window>
#include <bb/cascades/ScreenIdleMode>
#include "RingtonePlayer.hpp"

#include <QLocalSocket>
#include <QProcess>
#include <QSettings>
#include <QDir>
#include <QCoreApplication>
#include <QFile>
#include <QFileInfo>
#include <QDateTime>
#include <QUrl>
#include <QTimer>
#include <QDebug>

namespace {
const int kMaxFrame = 1024 * 1024;     // engine frames are small; bound the buffer anyway
const int kMaxConnectTries = 25;       // 25 * 300 ms: python3.2 + session_probe start slowly

// BB10 app layout: <appdata>/<id>/{app/native, data, tmp}. Depending on how the app was started the
// working directory is either <id> (seen on device) or <id>/app/native, so don't assume one.
QString appRoot()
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
}

VoiceCallBridge::VoiceCallBridge(ZaloService *service, QObject *parent)
    : QObject(parent)
    , m_service(service)
    , m_socket(new QLocalSocket(this))
    , m_process(0)
    , m_state("idle")
    , m_muted(false)
    , m_speaker(false)
    , m_engineReady(false)
    , m_wasIncoming(false)
    , m_appVisible(true)
    , m_sheetOpen(false)
    , m_bringAttempt(0)
    , m_awaitingDial(false)
    , m_connectTries(0)
    , m_readyFalse(0)
    , m_lastFailMs(0)
    , m_connectedAtMs(0)
    , m_provisional(false)
    , m_suppressUi(false)
    , m_dialog(new CallAlertDialog(this))
    , m_ringback(0)
    , m_ringbackWanted(false)
    , m_attachOnly(false)
    , m_videoMedia(new VideoCallMedia(this))
    , m_video(false)
    , m_videoRunning(false)
    , m_cameraWanted(true)
    , m_lastKeyReqMs(0)
{
    connect(m_videoMedia, SIGNAL(localFrameEncoded(bool,QByteArray)), this, SLOT(onLocalVideo(bool,QByteArray)));
    connect(m_videoMedia, SIGNAL(keyframeNeeded()), this, SLOT(onKeyframeNeeded()));
    connect(m_videoMedia, SIGNAL(remoteImageChanged()), this, SIGNAL(remoteFrameChanged()));
    connect(m_videoMedia, SIGNAL(localImageChanged()), this, SIGNAL(localFrameChanged()));
    connect(m_videoMedia, SIGNAL(cameraChanged()), this, SIGNAL(cameraChanged()));

    // System Accept/Decline prompt for a call that rings while the call screen cannot be seen (app minimized,
    // screen off, locked). "Accept" also carries an OS-side invoke that brings the app to the front.
    m_provTimer.setSingleShot(true);
    connect(&m_provTimer, SIGNAL(timeout()), this, SLOT(onProvisionalTimeout()));
    // The engine no longer rings (its raw PCM path crackled). Incoming ring = banner sound from res_hub/ringtone.wav,
    // exactly what the headless service plays while the app is closed.
    m_dialog->setBannerRingtone(true);
    connect(m_dialog, SIGNAL(accepted()),         this, SLOT(onDialogAccepted()));
    connect(m_dialog, SIGNAL(declined()),         this, SLOT(onDialogDeclined()));
    connect(m_dialog, SIGNAL(hangupRequested()),  this, SLOT(onDialogHangup()));
    connect(m_dialog, SIGNAL(openAppRequested()), this, SLOT(onDialogOpenApp()));

    connect(m_socket, SIGNAL(connected()),    this, SLOT(onEngineConnected()));
    connect(m_socket, SIGNAL(disconnected()), this, SLOT(onEngineDisconnected()));
    connect(m_socket, SIGNAL(readyRead()),    this, SLOT(onEngineData()));

    m_retry.setSingleShot(true);
    m_retry.setInterval(300);
    connect(&m_retry, SIGNAL(timeout()), this, SLOT(connectEngine()));

    m_dialTimer.setSingleShot(true);
    m_dialTimer.setInterval(40000);   // engine waits up to 30 s for the native API helper
    connect(&m_dialTimer, SIGNAL(timeout()), this, SLOT(onDialTimeout()));

    m_tick.setInterval(1000);
    connect(&m_tick, SIGNAL(timeout()), this, SLOT(onTick()));

    bb::cascades::Application *app = bb::cascades::Application::instance();
    if (app) {
        connect(app, SIGNAL(fullscreen()), this, SLOT(onAppFullscreen()));
        connect(app, SIGNAL(thumbnail()),  this, SLOT(onAppHidden()));
        connect(app, SIGNAL(invisible()),  this, SLOT(onAppHidden()));
    }

    if (m_service) {
        connect(m_service, SIGNAL(voiceCallControl(QVariantMap)), this, SLOT(control(QVariantMap)));
        connect(m_service, SIGNAL(avatarReady(QString,QString)), this, SLOT(onAvatarReady(QString,QString)));
    }
}

VoiceCallBridge::~VoiceCallBridge()
{
    m_ringbackWanted = false;
    if (m_ringback) m_ringback->stop();
    if (m_socket->state() == QLocalSocket::ConnectedState) {
        QVariantMap quit; quit["action"] = "quit";
        sendFrame(quit);
        m_socket->flush();
    }
}

// ---------------------------------------------------------------- paths

QString VoiceCallBridge::socketPath() const
{
    // The engine only accepts <appdata>/com.BerryLife.Zalo10.*/data/zaloone-engine.sock.
    return appRoot() + "/data/zaloone-engine.sock";
}

QString VoiceCallBridge::peerAvatar() const
{
    return m_service ? m_service->localAvatarFor(m_peerId) : QString();
}

// The caller's avatar may finish downloading while the call screen is already up.
void VoiceCallBridge::onAvatarReady(const QString &threadId, const QString &localPath)
{
    Q_UNUSED(localPath);
    if (!m_peerId.isEmpty() && threadId == m_peerId) emit changed();
}

QString VoiceCallBridge::engineDir() const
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

// ---------------------------------------------------------------- engine lifecycle

void VoiceCallBridge::ensureRunning() { startEngine(true); }

// force: user-initiated (dial). Background triggers (incoming control frames) respect a 30 s
// back-off after a failed start, so a missing/broken engine can't spin or spam the UI.
void VoiceCallBridge::startEngine(bool force)
{
    if (m_socket->state() == QLocalSocket::ConnectedState || m_retry.isActive())
        return;
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (!force && m_lastFailMs > 0 && now - m_lastFailMs < 30000)
        return;
    m_attachOnly = false;
    m_connectTries = 0;
    connectEngine();
}

void VoiceCallBridge::attachIfRunning()
{
    if (m_socket->state() != QLocalSocket::UnconnectedState || m_retry.isActive())
        return;
    if (!QFile::exists(socketPath()))
        return;
    qDebug() << "[Voice] attaching to a running engine";
    m_attachOnly = true;
    m_connectTries = 0;
    connectEngine();
}

void VoiceCallBridge::connectEngine()
{
    if (m_socket->state() != QLocalSocket::UnconnectedState)
        return;
    m_socket->connectToServer(socketPath());
    if (!m_socket->waitForConnected(150)) {
        m_socket->abort();
        if (m_attachOnly) {          // nothing is running: nothing to attach to, and no engine is started for this
            m_attachOnly = false;
            return;
        }
        if (m_connectTries == 0) {
            startEngineProcess();
            // Nothing to wait for if the engine can't even be launched on this device.
            if (engineDir().isEmpty() || !QFile::exists("/usr/bin/python3.2")) {
                m_lastFailMs = QDateTime::currentMSecsSinceEpoch();
                failDial("engine_error");
                return;
            }
        }
        if (++m_connectTries < kMaxConnectTries) {
            m_retry.start();
        } else {
            m_engineReady = false;
            m_lastFailMs = QDateTime::currentMSecsSinceEpoch();
            qDebug() << "[Voice] engine did not come up; socket=" << socketPath()
                     << "dir=" << engineDir() << "sockErr=" << m_socket->errorString();
            failDial("engine_error");   // also drops queued frames so a stale dial can't fire later
        }
    }
}

void VoiceCallBridge::startEngineProcess()
{
    QString dir = engineDir();
    if (dir.isEmpty()) {
        qDebug() << "[Voice] engine files not found; cwd=" << QDir::currentPath()
                 << "appDir=" << QCoreApplication::applicationDirPath() << "root=" << appRoot();
        return;
    }
    if (!QFile::exists("/usr/bin/python3.2")) {
        qDebug() << "[Voice] /usr/bin/python3.2 not found";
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
        connect(m_process, SIGNAL(error(QProcess::ProcessError)), this, SLOT(onProcessError()));
        connect(m_process, SIGNAL(readyRead()), this, SLOT(onProcessOutput()));
    }
    // Same environment as the reference build: Python 3.2 from the OS image, engine dir on the path.
    const char *script =
        "export PYTHONHOME=/usr Q10_CA_FILE=\"$1/q10-ca.pem\" "
        "PYTHONPATH=\"$1:/usr/lib/python32.zip:/usr/lib/python3.2/lib-dynload\" "
        "LD_LIBRARY_PATH=/usr/lib/qt4/lib:/base/usr/lib:/base/lib:/base/lib/dll:/proc/boot; "
        "exec /usr/bin/python3.2 \"$1/phone_engine.py\" --settings \"$2\" --socket \"$3\"";
    QStringList args;
    args << "-c" << QString::fromLatin1(script) << "sh" << dir << settings << socketPath();
    qDebug() << "[Voice] starting engine, dir=" << dir << "socket=" << socketPath();
    m_process->start("/bin/sh", args);
}

void VoiceCallBridge::onProcessError()
{
    qDebug() << "[Voice] engine process error:" << m_process->errorString();
}

void VoiceCallBridge::onProcessOutput()
{
    // Python tracebacks etc. Never contains call media/session data (engine logs none).
    QByteArray out = m_process->readAll();
    if (out.size() > 600) out.truncate(600);
    qDebug() << "[Voice] engine:" << QString::fromUtf8(out.constData(), out.size()).trimmed();
}

void VoiceCallBridge::onProcessFinished()
{
    qDebug() << "[Voice] engine process exited, code=" << (m_process ? m_process->exitCode() : -1);
    logEngineTrace();
}

void VoiceCallBridge::onEngineConnected()
{
    m_buffer.clear();
    m_retry.stop();
    m_attachOnly = false;
    // First frame: the Accept/Decline dialog is shown from this side (CallAlertDialog); the engine keeps the
    // ringtone but opens no libbps popup and does not try to launch the app by itself.
    QVariantMap nui; nui["action"] = "native_ui"; nui["enabled"] = true;
    sendFrame(nui);
    if (m_sheetOpen && m_appVisible) pushForeground();
}

void VoiceCallBridge::onEngineDisconnected()
{
    m_engineReady = false;
    m_buffer.clear();
    if (m_state != "idle") {
        // Usually the engine is still running the call (it drops a client that stops reading).
        // Reconnect: on connect it replays its current state, which keeps or ends the call screen.
        // If it really is gone, connectEngine() gives up after its retries and failDial() ends the call.
        qDebug() << "[Voice] engine connection lost during a call; reconnecting";
        m_connectTries = 1;           // the process is (most likely) still there: don't start another
        m_retry.start();
        return;
    }
    emit changed();
}

// ---------------------------------------------------------------- engine I/O

void VoiceCallBridge::sendFrame(const QVariantMap &frame)
{
    if (m_socket->state() != QLocalSocket::ConnectedState)
        return;
    // variantToJsonCompact (recursive, single line). Not mapToJson(): that one is flat and turns
    // nested maps such as the call "content" into "", which crashed the engine mid-call.
    QByteArray line = variantToJsonCompact(QVariant(frame));
    line.append('\n');
    m_socket->write(line);
}

void VoiceCallBridge::flushPending()
{
    while (!m_pending.isEmpty() && m_engineReady)
        sendFrame(m_pending.takeFirst());
}

void VoiceCallBridge::onEngineData()
{
    m_buffer.append(m_socket->readAll());
    int nl;
    while ((nl = m_buffer.indexOf('\n')) >= 0) {
        QByteArray line = m_buffer.left(nl);
        m_buffer.remove(0, nl + 1);
        if (line.isEmpty()) continue;
        if (handleRemoteVideoLine(line)) continue;
        applyEvent(jsonToMap(line));
    }
    // Checked after splitting: several video frames can arrive in one read. Only an unfinished
    // line this large is malformed.
    if (m_buffer.size() > kMaxFrame) {
        m_buffer.clear();
        m_socket->abort();
    }
}

// Received video arrives up to ~15 times a second as {"data": "<base64>", "event": "remote_video", "key": b}
// (the engine writes sorted keys). It is read here directly: a general JSON parse of a 20-300 KB
// line per frame would cost more than decoding the picture.
bool VoiceCallBridge::handleRemoteVideoLine(const QByteArray &line)
{
    static const QByteArray head("{\"data\": \"");
    if (!line.startsWith(head) || line.indexOf("\"event\": \"remote_video\"") < 0)
        return false;
    const int end = line.indexOf('"', head.size());
    if (end < 0) return true;
    if (m_video && m_videoRunning) {
        const bool key = line.endsWith("\"key\": true}");
        m_videoMedia->pushRemote(key, QByteArray::fromBase64(line.mid(head.size(), end - head.size())));
    }
    return true;
}

void VoiceCallBridge::onLocalVideo(bool key, const QByteArray &h264)
{
    if (!m_video || m_state != "connected" || !m_cameraWanted) return;
    if (m_socket->state() != QLocalSocket::ConnectedState) return;
    // The engine accepts at most 350000 base64 characters per frame.
    QByteArray b64 = h264.toBase64();
    if (b64.size() > 350000) return;
    // Built by hand for the same reason as handleRemoteVideoLine().
    QByteArray line;
    line.reserve(b64.size() + 64);
    line.append("{\"action\":\"video_frame\",\"key\":");
    line.append(key ? "true" : "false");
    line.append(",\"data\":\"");
    line.append(b64);
    line.append("\"}\n");
    m_socket->write(line);
}

void VoiceCallBridge::onKeyframeNeeded()
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (now - m_lastKeyReqMs < 1000) return;       // the engine also limits PLIs to one a second
    m_lastKeyReqMs = now;
    QVariantMap f; f["action"] = "video_keyframe";
    sendFrame(f);
}

// Camera and decoding run only while a video call is connected.
void VoiceCallBridge::updateVideoMedia()
{
    const bool want = m_video && m_state == "connected";
    if (want && !m_videoRunning) {
        if (!m_videoMedia->load(engineDir())) {
            qDebug() << "[Video] video libraries unavailable; continuing as a voice call";
            return;
        }
        m_videoRunning = true;
        m_videoMedia->start();
        if (m_cameraWanted && !m_videoMedia->startCamera(true) && !m_videoMedia->startCamera(false)) {
            m_cameraWanted = false;
            QVariantMap f; f["action"] = "camera_off";
            sendFrame(f);
        }
        onKeyframeNeeded();
        emit cameraChanged();
    } else if (!want && m_videoRunning) {
        qDebug() << "[Video] call counters:" << m_videoMedia->counters();
        m_videoRunning = false;
        m_videoMedia->stop();
        emit cameraChanged();
    }
}

bool VoiceCallBridge::cameraOn() const { return m_videoRunning && m_videoMedia->cameraOn(); }
bool VoiceCallBridge::frontCamera() const { return m_videoMedia->frontCamera(); }
bool VoiceCallBridge::hasRemoteVideo() const { return m_videoRunning && m_videoMedia->hasRemote(); }
QVariant VoiceCallBridge::remoteFrame() const { return m_videoMedia->remoteImage(); }
QVariant VoiceCallBridge::localFrame() const { return m_videoMedia->localImage(); }
bool VoiceCallBridge::previewMirror() const { return m_videoMedia->previewMirror(); }

void VoiceCallBridge::setCameraOn(bool on)
{
    if (!m_video) return;
    m_cameraWanted = on;
    if (!m_videoRunning) { emit cameraChanged(); return; }
    if (on) {
        if (!m_videoMedia->startCamera(m_videoMedia->frontCamera())) {
            m_cameraWanted = false;
            emit cameraChanged();
        }
    } else {
        m_videoMedia->stopCamera();
        QVariantMap f; f["action"] = "camera_off";
        sendFrame(f);
    }
}

void VoiceCallBridge::switchCamera()
{
    if (!m_videoRunning || !m_videoMedia->cameraOn()) return;
    const bool front = !m_videoMedia->frontCamera();
    m_videoMedia->stopCamera();
    if (!m_videoMedia->startCamera(front) && !m_videoMedia->startCamera(!front)) {
        m_cameraWanted = false;
        QVariantMap f; f["action"] = "camera_off";
        sendFrame(f);
    }
}

void VoiceCallBridge::applyEvent(const QVariantMap &event)
{
    const QString kind = event.value("event").toString();
    if (kind == "ready") {
        m_engineReady = event.value("voice_service").toBool();
        qDebug() << "[Voice] engine ready, voice_service=" << m_engineReady;
        if (m_engineReady) {
            m_readyFalse = 0;
            flushPending();
        } else if (++m_readyFalse >= 2) {
            // The first "false" is the engine greeting us while its native helper is still booting;
            // a second one means the helper itself reported voice as unavailable.
            qDebug() << "[Voice] native helper reports voice unavailable";
            logEngineTrace();
            failDial("engine_error");
        }
        emit changed();
    } else if (kind == "speaker") {
        const bool on = event.value("on").toBool();
        if (m_speaker != on) { m_speaker = on; emit changed(); }
    } else if (kind == "open_ui") {
        bringToFront();
    } else if (kind == "state") {
        applyState(event);
    } else if (kind == "error") {
        qDebug() << "[Voice] engine error:" << event.value("reason").toString()
                 << "kind=" << event.value("kind").toString()
                 << "where=" << event.value("where").toString()
                 << "stage=" << event.value("stage").toString()
                 << "code=" << event.value("code").toString();
        logEngineTrace();
        // The engine reports a command or control frame it could not use and carries on with the
        // call; ending the call screen here left the call running without a UI (seen on device).
        if (event.value("reason").toString() == "invalid_ui_command") return;
        emit engineError(event.value("reason").toString());
        failDial("engine_error");
    }
    // api_result / media_preparing / call_control / alert_status are diagnostics: ignored.
}

// Ringback while the other phone rings (we dialled): res_hub/ringback.wav, played by the media player (PCM 16-bit WAV;
// the engine's own raw PCM writes crackled, and a 32-bit float WAV is not played at all).
void VoiceCallBridge::updateRingback()
{
    const bool want = (m_state == QLatin1String("calling") || m_state == QLatin1String("ringing"));
    if (want == m_ringbackWanted) return;
    m_ringbackWanted = want;
    if (want) {
        if (!m_ringback) m_ringback = new RingtonePlayer(this);
        m_ringback->start(HubIntegration::publicAssetPath() + QLatin1String("ringback.wav"), QLatin1String("ringback"));
    } else if (m_ringback) {
        m_ringback->stop();
    }
}

void VoiceCallBridge::applyState(const QVariantMap &event)
{
    const QString st = event.value("state").toString();
    const QString reason = event.value("reason").toString();
    qDebug() << "[Voice] state" << st << "reason=" << reason;
    if (st == "idle" && event.contains("media_counts")) {
        // Per-call audio counters from the engine (packets, concealed frames, mic/speaker levels,
        // xruns, active tuning). Numbers only; no ids or audio.
        const QVariantMap mc = event.value("media_counts").toMap();
        QStringList parts;
        for (QVariantMap::const_iterator it = mc.constBegin(); it != mc.constEnd(); ++it)
            parts << (it.key() + "=" + it.value().toString());
        qDebug() << "[Voice] media:" << parts.join(" ");
    }

    if (m_suppressUi) {                       // a call that ended before the engine caught up
        if (st == "idle" && !reason.isEmpty()) m_suppressUi = false;
        return;
    }
    if (m_provisional) {
        if (st == "idle" && reason.isEmpty()) return;     // the engine's greeting replay, not the end of this call
        m_provisional = false;
        m_provTimer.stop();
    }
    if (st == "incoming") {
        m_peerId = event.value("peer").toString();
        m_peerName = event.value("name").toString();
        if (m_peerName.isEmpty()) m_peerName = QString::fromLatin1("Zalo");
        m_wasIncoming = true;
        qDebug() << "[Voice] incoming peer=" << m_peerId << "avatar=" << peerAvatar();
    }
    // On connect the engine replays its (idle) state right after "ready"; that must not cancel a
    // dial we have just queued. A real end-of-call idle always carries a reason.
    if (m_awaitingDial) {
        if (st == "idle" && reason.isEmpty()) return;
        m_awaitingDial = false;
        m_dialTimer.stop();
    }
    const QString previous = m_state;
    m_state = st.isEmpty() ? QString::fromLatin1("idle") : st;
    updateRingback();
    if (m_state != "idle" && event.contains("video")) {
        const bool v = event.value("video").toBool();
        if (v && !m_video) m_cameraWanted = true;   // new video call: camera starts on
        m_video = v;
    }

    if (m_state == "connected" && previous != "connected") {
        m_connectedAtMs = QDateTime::currentMSecsSinceEpoch();
        m_tick.start();
    }
    if (m_state == "idle") {
        int secs = 0;
        if (m_connectedAtMs > 0)
            secs = int((QDateTime::currentMSecsSinceEpoch() - m_connectedAtMs) / 1000);
        m_tick.stop();
        m_connectedAtMs = 0;
        m_muted = false;
        m_speaker = false;
        m_lastReason = reason;
        const bool wasActive = (previous != "idle");
        m_wasIncoming = false;
        updateVideoMedia();
        m_video = false;
        updateCallDialog();
        emit changed();
        if (wasActive) emit callEnded(reason, secs);
        return;
    }
    updateVideoMedia();
    updateCallDialog();
    emit changed();
    emit durationChanged();
}

// The call screen is the UI while the app is on screen. While it is minimized / the screen is off / the device is
// locked, an incoming call is shown as a system dialog instead (Accept / Decline).
void VoiceCallBridge::updateCallDialog()
{
    // While the call screen is on and the call still rings, the screen must not time out before it is answered.
    // (A screen that is already off cannot be turned on from here: that is what the notification/dialog effects do.)
    bb::cascades::Application *capp = bb::cascades::Application::instance();
    if (capp && capp->mainWindow())
        capp->mainWindow()->setScreenIdleMode(m_state == "incoming" ? bb::cascades::ScreenIdleMode::KeepAwake
                                                                    : bb::cascades::ScreenIdleMode::Normal);
    // The engine does not ring any more: the media player does, in front or not.
    if (m_state == "incoming") m_dialog->startRinging();
    else                       m_dialog->stopRinging();

    if (!m_appVisible && m_state == "incoming")
        m_dialog->showIncoming(m_peerName, m_video);
    else
        m_dialog->close();
}

void VoiceCallBridge::onDialogAccepted()
{
    qDebug() << "[Voice] dialog: Accept";
    answer();          // the dialog button's invoke brings the app to the front
}

void VoiceCallBridge::onDialogDeclined()
{
    qDebug() << "[Voice] dialog: Decline";
    hangup();          // the app stays where it is; the engine signals the decline to Zalo
}

void VoiceCallBridge::onDialogHangup() { hangup(); }

// Only when the system could not run the button's own invoke (SystemDialog fallback).
void VoiceCallBridge::onDialogOpenApp()
{
    if (!ServiceHandoff::requestOpenUi())
        emit bringToFrontRequested(3);
}

void VoiceCallBridge::onTick() { emit durationChanged(); }

void VoiceCallBridge::onDialTimeout()
{
    qDebug() << "[Voice] dial timed out waiting for the engine";
    logEngineTrace();
    failDial("engine_error");
}

// The engine keeps a small privacy-safe trace (event names, error codes; no ids or media) next to
// its socket. Replaying its tail into the app log is how we see why a call never started.
void VoiceCallBridge::logEngineTrace()
{
    QFile f(QFileInfo(socketPath()).absolutePath() + "/zaloone-call-events");
    if (!f.open(QIODevice::ReadOnly)) {
        qDebug() << "[Voice] no engine trace file";
        return;
    }
    if (f.size() > 3000) f.seek(f.size() - 3000);
    const QList<QByteArray> lines = f.readAll().split('\n');
    const int from = lines.size() > 16 ? lines.size() - 16 : 0;
    for (int i = from; i < lines.size(); ++i)
        if (!lines.at(i).isEmpty())
            qDebug() << "[Voice] trace:" << QString::fromUtf8(lines.at(i).constData(), lines.at(i).size());
}

void VoiceCallBridge::failDial(const QString &reason)
{
    m_pending.clear();
    m_dialTimer.stop();
    m_awaitingDial = false;
    if (m_state != "idle") {
        m_state = "idle";
        m_lastReason = reason;
        updateVideoMedia();
        m_video = false;
        updateCallDialog();
        emit changed();
        emit callEnded(reason, 0);
    }
}

// ---------------------------------------------------------------- QML API

void VoiceCallBridge::dial(const QString &peer, const QString &name) { startDial(peer, name, false); }
void VoiceCallBridge::dialVideo(const QString &peer, const QString &name) { startDial(peer, name, true); }

void VoiceCallBridge::startDial(const QString &peer, const QString &name, bool video)
{
    if (m_state != "idle" || peer.isEmpty()) return;
    for (int i = 0; i < peer.size(); ++i)
        if (!peer.at(i).isDigit()) return;          // engine also rejects non-numeric ids

    m_peerId = peer;
    m_peerName = name.isEmpty() ? QString::fromLatin1("Zalo") : name;
    m_state = "calling";                              // optimistic; engine confirms
    m_video = video;
    m_cameraWanted = true;
    m_awaitingDial = true;
    m_dialTimer.start();
    m_lastReason.clear();
    emit changed();

    QVariantMap frame;
    frame["action"] = "call";
    frame["peer"] = peer;
    frame["name"] = m_peerName;
    frame["video"] = video;
    m_pending.append(frame);
    startEngine(true);
    flushPending();
}

void VoiceCallBridge::answer()
{
    m_dialog->muteRinging();
    QVariantMap f; f["action"] = "answer";
    if (m_provisional) { m_pending.append(f); return; }   // the engine is not up yet: goes out right behind the request
    sendFrame(f);
}

void VoiceCallBridge::hangup()
{
    if (m_state == "idle") return;
    m_dialog->muteRinging();
    if (m_provisional) {
        // Declined before the engine was up: the request stays queued and the decline follows it, so Zalo is told.
        QVariantMap h; h["action"] = "hangup";
        m_pending.append(h);
        m_provisional = false;
        m_suppressUi = true;
        m_provTimer.start(20000);
        m_state = "idle";
        m_wasIncoming = false;
        updateCallDialog();
        emit changed();
        emit callEnded(QString::fromLatin1("local_hangup"), 0);
        return;
    }
    for (int i = m_pending.size() - 1; i >= 0; --i)
        if (m_pending.at(i).value("action").toString() == "call") m_pending.removeAt(i);
    m_awaitingDial = false;
    m_dialTimer.stop();
    QVariantMap f; f["action"] = "hangup";
    if (m_socket->state() == QLocalSocket::ConnectedState) {
        sendFrame(f);
    } else {                                          // dial never reached the engine
        m_pending.clear();
        m_state = "idle";
        emit changed();
        emit callEnded(QString::fromLatin1("local_hangup"), 0);
    }
}

void VoiceCallBridge::setSpeaker(bool on)
{
    if (m_speaker == on) return;
    m_speaker = on;   // optimistic; the engine's "speaker" event corrects it if the switch failed
    QVariantMap f; f["action"] = "speaker"; f["on"] = on;
    sendFrame(f);
    emit changed();
}

void VoiceCallBridge::setMuted(bool muted)
{
    if (m_muted == muted) return;
    m_muted = muted;
    QVariantMap f; f["action"] = "mute"; f["muted"] = muted;
    sendFrame(f);
    emit changed();
}

void VoiceCallBridge::setForeground(bool foreground)
{
    m_sheetOpen = foreground;
    pushForeground();
}

// The engine counts the call screen as "in front" only while the sheet is open AND the app is visible;
// a sheet that opened inside a minimized app must not silence the engine.
void VoiceCallBridge::pushForeground()
{
    QVariantMap f; f["action"] = "ui_foreground"; f["foreground"] = (m_sheetOpen && m_appVisible);
    sendFrame(f);
}

void VoiceCallBridge::onAppFullscreen()
{
    m_appVisible = true;
    pushForeground();
    updateCallDialog();
}

void VoiceCallBridge::onAppHidden()
{
    m_appVisible = false;
    pushForeground();
    updateCallDialog();
}

void VoiceCallBridge::control(const QVariantMap &content)
{
    // WS frame -> engine. Engine ignores stale/foreign call ids; we only bound what we forward.
    const QString act = content.value("act").toString();
    qDebug() << "[Voice] control act=" << act;
    if (act != "request" && act != "cancel" && act != "end_call" && act != "reject" &&
        act != "busy" && act != "answer" && act != "answer_ack" && act != "ring_ring")
        return;
    // Only a new call ("request") is worth launching the engine for; cancel/end/busy for a call
    // we never saw would just start Python for nothing.
    const bool ending = (act == "cancel" || act == "end_call" || act == "reject" || act == "busy");
    if (m_socket->state() != QLocalSocket::ConnectedState && act != "request" && !(m_provisional && ending))
        return;
    QVariantMap f;
    f["action"] = "control";
    f["content"] = content;
    if (act == "request" && m_state == "idle" && !m_engineReady)
        beginProvisionalIncoming(content);
    m_pending.append(f);
    if (m_provisional && ending) {
        // The caller hung up before the engine was even up. The frame still goes to it (it must not ring for a
        // cancelled call), but the call screen goes away now and the engine's own states for it are ignored.
        m_provisional = false;
        m_suppressUi = true;
        m_provTimer.start(20000);
        m_state = "idle";
        m_wasIncoming = false;
        updateCallDialog();
        emit changed();
        emit callEnded(QString::fromLatin1("peer_cancel"), 0);
    }
    startEngine(false);
    flushPending();
}

// The engine needs several seconds (Python + native helper) before it reports "incoming". The call screen is
// shown from the frame meanwhile: name and kind of call are in it. Accept / Decline pressed in that window are
// queued behind the request (answer() / hangup()).
void VoiceCallBridge::beginProvisionalIncoming(const QVariantMap &content)
{
    QVariantMap d = content.value("data").type() == QVariant::String
        ? jsonToMap(content.value("data").toString().toUtf8()) : content.value("data").toMap();
    const double ts = d.value("ts").toDouble();
    if (ts > 0 && double(QDateTime::currentMSecsSinceEpoch()) - ts > 60000) return;   // the engine drops it too
    QVariantMap p = d.value("params").type() == QVariant::String
        ? jsonToMap(d.value("params").toString().toUtf8()) : d.value("params").toMap();
    QVariantMap extra = p.value("extendData").type() == QVariant::String
        ? jsonToMap(p.value("extendData").toString().toUtf8()) : p.value("extendData").toMap();
    m_peerName = p.value("Dname").toString();
    if (m_peerName.isEmpty()) m_peerName = QString::fromLatin1("Zalo");
    m_video = (extra.value("callType").toInt() == 1);
    m_suppressUi = false;
    m_provisional = true;
    m_wasIncoming = true;
    m_state = "incoming";
    m_provTimer.start(25000);
    qDebug() << "[Voice] provisional incoming call screen (engine still starting), video=" << m_video;
    updateCallDialog();
    emit changed();
}

void VoiceCallBridge::onProvisionalTimeout()
{
    m_suppressUi = false;
    if (!m_provisional) return;
    qDebug() << "[Voice] engine never confirmed the call -> screen removed";
    m_provisional = false;
    m_state = "idle";
    m_wasIncoming = false;
    m_video = false;
    updateCallDialog();
    emit changed();
}

// Engine asked for the call screen (incoming call while minimized or locked). The request shapes are tried in turn
// by ApplicationUI, every 1.5 s until the app is in front.
void VoiceCallBridge::bringToFront()
{
    m_bringAttempt = 0;
    tryBringToFront();
}

void VoiceCallBridge::tryBringToFront()
{
    static const int kShapes = 3;
    if (m_appVisible || m_bringAttempt >= kShapes) return;
    if (m_bringAttempt > 0 && !active()) return;
    emit bringToFrontRequested(m_bringAttempt++);
    QTimer::singleShot(1500, this, SLOT(tryBringToFront()));
}

// ---------------------------------------------------------------- presentation

QString VoiceCallBridge::reasonText(const QString &r)
{
    if (r == "peer_reject" || r == "recipient_declined") return QString::fromLatin1("Call declined");
    if (r == "peer_busy")                                 return QString::fromLatin1("User is busy");
    if (r == "peer_cancel")                               return QString::fromLatin1("Call cancelled");
    if (r == "peer_end_call" || r == "peer_ended")        return QString::fromLatin1("Call ended");
    if (r == "timeout")                                   return QString::fromLatin1("No answer");
    if (r == "microphone_or_speaker_unavailable")         return QString::fromLatin1("Microphone unavailable");
    if (r == "answered_on_another_device")                return QString::fromLatin1("Answered on another device");
    if (r.isEmpty() || r == "local_hangup")               return QString::fromLatin1("Call ended");
    return QString::fromLatin1("Call failed");
}

QString VoiceCallBridge::status() const
{
    if (m_state == "calling" || m_state == "negotiating") return QString::fromLatin1("Calling...");
    if (m_state == "ringing")   return QString::fromLatin1("Ringing...");
    if (m_state == "incoming")  return QString::fromLatin1(m_video ? "Incoming Zalo video call" : "Incoming Zalo call");
    if (m_state == "answering") return QString::fromLatin1("Connecting...");
    if (m_state == "connected") return QString::fromLatin1(m_video ? "Zalo video call" : "Zalo call connected");
    return reasonText(m_lastReason);
}

QString VoiceCallBridge::duration() const
{
    if (m_connectedAtMs <= 0) return QString::fromLatin1("0:00");
    int s = int((QDateTime::currentMSecsSinceEpoch() - m_connectedAtMs) / 1000);
    if (s < 0) s = 0;
    return QString::number(s / 60) + ":" + QString("%1").arg(s % 60, 2, 10, QLatin1Char('0'));
}
