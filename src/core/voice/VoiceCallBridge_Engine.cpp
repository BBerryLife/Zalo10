#include "VoiceCallBridge.hpp"
#include "VoiceDeviceProfile.hpp"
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
#include "VoiceCallBridgeInternal.hpp"

using namespace voicebridge;

// paths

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

// engine lifecycle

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
        "export PYTHONHOME=/usr Q10_CA_FILE=\"$1/q10-ca.pem\" ZALO10_MODEL=\"$4\" "
        "PYTHONPATH=\"$1:/usr/lib/python32.zip:/usr/lib/python3.2/lib-dynload\" "
        "LD_LIBRARY_PATH=/usr/lib/qt4/lib:/base/usr/lib:/base/lib:/base/lib/dll:/proc/boot; "
        "exec /usr/bin/python3.2 \"$1/phone_engine.py\" --settings \"$2\" --socket \"$3\"";
    QStringList args;
    args << "-c" << QString::fromLatin1(script) << "sh" << dir << settings << socketPath() << voiceDeviceModel();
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

// engine I/O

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
