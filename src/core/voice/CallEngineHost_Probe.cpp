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
#include "CallEngineHostInternal.hpp"

using namespace callengine;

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
