#include "CallEngineHost.hpp"
#include "VoiceDeviceProfile.hpp"
#include "CallAlertDialog.hpp"
#include "LockCallOverlay.hpp"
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

// engine lifecycle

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
        "export PYTHONHOME=/usr Q10_CA_FILE=\"$1/q10-ca.pem\" ZALO10_MODEL=\"$4\" "
        "PYTHONPATH=\"$1:/usr/lib/python32.zip:/usr/lib/python3.2/lib-dynload\" "
        "LD_LIBRARY_PATH=/usr/lib/qt4/lib:/base/usr/lib:/base/lib:/base/lib/dll:/proc/boot; "
        "exec /usr/bin/python3.2 \"$1/phone_engine.py\" --settings \"$2\" --socket \"$3\"";
    QStringList args;
    args << "-c" << QString::fromLatin1(script) << "sh" << dir << settings << socketPath() << voiceDeviceModel();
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
    m_overlay->close("ended");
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

// engine I/O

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
