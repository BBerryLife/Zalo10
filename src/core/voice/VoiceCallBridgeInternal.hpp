#ifndef ZALO10_VOICE_CALL_BRIDGE_INTERNAL_HPP
#define ZALO10_VOICE_CALL_BRIDGE_INTERNAL_HPP

// Constants and helpers shared by the VoiceCallBridge_*.cpp files.

#include <QString>
#include <QDir>
#include <QFile>
#include <QCoreApplication>

namespace voicebridge {

const int kMaxFrame = 1024 * 1024;     // engine frames are small; bound the buffer anyway
const int kMaxConnectTries = 25;       // 25 * 300 ms: python3.2 + session_probe start slowly

// BB10 app layout: <appdata>/<id>/{app/native, data, tmp}. Depending on how the app was started the
// working directory is either <id> (seen on device) or <id>/app/native, so don't assume one.
inline QString appRoot()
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

} // namespace voicebridge

#endif
