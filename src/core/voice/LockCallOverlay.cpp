#include "LockCallOverlay.hpp"

#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QLocale>
#include <QProcess>
#include <QSettings>

namespace {
const int kPollMs = 150;
const int kOpenTimeoutTicks = 200;   // 30 s to unlock the device

QString stateFile()  { return QDir::homePath() + "/lockcall_state.txt"; }
QString actionFile() { return QDir::homePath() + "/lockcall_action.txt"; }

QString nativeFile(const QString &name)
{
    const QString a = QCoreApplication::applicationDirPath() + "/" + name;
    if (QFile::exists(a)) return a;
    const QString b = QDir::currentPath() + "/app/native/" + name;
    return QFile::exists(b) ? b : QString();
}

QString text(const char *en, const char *vi)
{
    const QString lang = QSettings("BerryLife", "Zalo10").value("language", "system").toString();
    const QString locale = (lang.isEmpty() || lang == "system") ? QLocale().name() : lang;
    return QString::fromUtf8(locale.startsWith("vi") ? vi : en);
}

bool runAsRoot(const QString &shell, const QByteArray &script, const QProcessEnvironment &env)
{
    QProcess p;
    p.setProcessEnvironment(env);
    p.start(shell, QStringList());
    if (!p.waitForStarted(2000)) return false;
    p.write(script);
    p.closeWriteChannel();
    return p.waitForFinished(3000) && p.exitCode() == 0;
}

QProcessEnvironment rootEnv()
{
    QProcessEnvironment env;
    env.insert("PATH", "/proc/boot:/bin:/usr/bin:/sbin:/usr/sbin:/base/bin");
    env.insert("HOME", "/root");
    return env;
}
}

LockCallOverlay::LockCallOverlay(QObject *parent)
    : QObject(parent), m_connectedTs(0), m_openTicks(0), m_active(false), m_muted(false), m_speaker(false)
{
    m_poll.setInterval(kPollMs);
    connect(&m_poll, SIGNAL(timeout()), this, SLOT(poll()));
}

QString LockCallOverlay::rootShell()
{
    if (QFile::exists("/base/bin/__root")) return "/base/bin/__root";
    return QFile::exists("/base/bin/u_root") ? "/base/bin/u_root" : QString();
}

bool LockCallOverlay::available()
{
    return !rootShell().isEmpty() && !nativeFile("voice/lockscreen_call").isEmpty() && !nativeFile("voice/lockscreen_spawn").isEmpty();
}

bool LockCallOverlay::launch(const QString &name, const QString &avatarPath)
{
    m_name = name;
    m_name.replace('\n', ' ').replace('\r', ' ');
    // The root helper needs a plain path it can reach: copy the picture out of the app's /tmp.
    QString src = avatarPath;
    if (src.startsWith("file://")) src = src.mid(7);
    m_avatar.clear();
    if (!src.isEmpty()) {
        const QString copy = QDir::homePath() + "/lockcall_avatar." + QFileInfo(src).suffix();
        QFile::remove(copy);
        if (QFile::copy(src, copy)) m_avatar = copy;
    }
    qDebug() << "[LockCall] avatar copied=" << !m_avatar.isEmpty();
    m_state = "ringing";
    m_connectedTs = 0;
    m_openTicks = 0;
    m_muted = m_speaker = false;
    QFile::remove(actionFile());
    write();

    QProcessEnvironment env = rootEnv();
    env.insert("LC_BIN", nativeFile("voice/lockscreen_call"));
    env.insert("LC_SPAWN", nativeFile("voice/lockscreen_spawn"));
    env.insert("LC_STATE", stateFile());
    env.insert("LC_ACTION", actionFile());
    env.insert("LC_LOG", QDir::homePath() + "/lockcall.log");
    env.insert("LC_PPID", QString::number(QCoreApplication::applicationPid()));
    m_active = runAsRoot(rootShell(),
        "cd /\numask 077\n"
        "D=/var/tmp/z10-lc.$$\n"
        "rm -rf \"$D\" && mkdir -m 700 \"$D\" || exit 1\n"
        "cp \"$LC_SPAWN\" \"$D/z10-spawn\" && cp \"$LC_BIN\" \"$D/z10-lockcall\" || exit 1\n"
        "for f in \"$D/z10-spawn\" \"$D/z10-lockcall\"; do chmod 700 \"$f\"; /proc/boot/pathtrust \"!$f\" >/dev/null 2>&1; done\n"
        "\"$D/z10-spawn\" \"$D/z10-lockcall\" \"$LC_STATE\" \"$LC_ACTION\" \"$LC_LOG\" \"$LC_PPID\" </dev/null >/dev/null 2>&1\n", env);
    qDebug() << "[LockCall] launch ok=" << m_active;
    if (m_active) m_poll.start();
    return m_active;
}

void LockCallOverlay::write()
{
    QString s = "state=" + m_state + "\ncaller=" + m_name + "\navatar_path=" + m_avatar
        + "\nmuted=" + (m_muted ? "1" : "0") + "\nspeaker=" + (m_speaker ? "1" : "0")
        + "\nconnected_ts=" + QString::number(m_connectedTs)
        + "\nassets=" + QDir::currentPath() + "/app/native/assets/images/ChatView/call"
        + "\nlbl_connecting=" + text("Connecting...", "\xc4\x90" "ang k\xe1\xba\xbft n\xe1\xbb\x91i...")
        + "\nlbl_incoming=" + text("Incoming Zalo call", "Cu\xe1\xbb\x99" "c g\xe1\xbb\x8di Zalo \xc4\x91\xe1\xba\xbfn")
        + "\nlbl_answer=" + text("Answer", "Nghe")
        + "\nlbl_decline=" + text("Decline", "T\xe1\xbb\xab ch\xe1\xbb\x91i")
        + "\nlbl_mute=" + text("Mute", "T\xe1\xba\xaft mic")
        + "\nlbl_unmute=" + text("Unmute", "B\xe1\xba\xadt mic")
        + "\nlbl_video=Video"
        + "\nlbl_silence=" + text("Silence", "T\xe1\xba\xaft chu\xc3\xb4ng") + "\n";
    QFile f(stateFile());
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) f.write(s.toUtf8());
}

void LockCallOverlay::setConnecting()
{
    if (!m_active || m_state != "ringing") return;
    m_state = "connecting";
    write();
}

void LockCallOverlay::setConnected()
{
    if (!m_active) return;
    m_state = "connected";
    if (m_connectedTs == 0) m_connectedTs = QDateTime::currentMSecsSinceEpoch() / 1000;
    write();
}

void LockCallOverlay::close(const QString &finalState)
{
    if (!m_active) return;
    m_active = false;
    m_state = finalState;
    write();
    if (m_openTicks == 0) m_poll.stop();
}

void LockCallOverlay::openAppWhenUnlocked()
{
    m_openTicks = kOpenTimeoutTicks;
    m_poll.start();
}

void LockCallOverlay::poll()
{
    if (m_openTicks > 0) {
        QFile nav("/pps/services/navigator/state");
        if (nav.open(QIODevice::ReadOnly) && nav.readAll().contains("isDeviceLocked::notLocked")) {
            m_openTicks = 0;
            // The service cannot invoke its own app, so root asks the navigator to launch it.
            QProcessEnvironment env = rootEnv();
            env.insert("LC_DNAME", QFileInfo(QDir::currentPath()).fileName());
            runAsRoot(rootShell(), "exec 3<>/pps/system/navigator/control && "
                      "print -u3 \"msg::launchApp\\nid::1\\ndat::$LC_DNAME\" && sleep 1\n", env);
        } else {
            --m_openTicks;
        }
    }
    if (!m_active) {
        if (m_openTicks == 0) m_poll.stop();
        return;
    }
    QFile f(actionFile());
    if (!f.open(QIODevice::ReadOnly)) return;
    const QString a = QString::fromUtf8(f.readAll()).trimmed();
    f.close();
    f.remove();
    if (!a.isEmpty()) emit action(a);
}
