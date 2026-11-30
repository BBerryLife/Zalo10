#ifndef SERVICEHANDOFF_HPP
#define SERVICEHANDOFF_HPP

// WebSocket handoff between the UI app and the headless service.
// The UI pid file is the source of truth: UI alive -> service yields the WS,
// UI dead -> service keeps it. Invokes only speed this up (service also polls the file).

#include <QString>
#include <QDir>
#include <QFile>
#include <QCoreApplication>
#include <QByteArray>
#include <QLocalSocket>
#include <bb/system/InvokeManager>
#include <bb/system/InvokeRequest>
#include <bb/system/InvokeTargetReply>
#include <signal.h>
#include <errno.h>
#include <sys/types.h>

namespace ServiceHandoff {

static const char *const TARGET_SERVICE   = "com.BerryLife.Zalo10.service";
static const char *const ACTION_UI_OPENED = "com.BerryLife.Zalo10.service.UI_OPENED";
static const char *const ACTION_UI_CLOSED = "com.BerryLife.Zalo10.service.UI_CLOSED";

inline QString pidFilePath() { return QDir::homePath() + "/zalo10_ui.pid"; }

// The call the service is ringing for while the app is closed ({"frame": <call frame>, "accepted": bool}). The app reads
// it as the first thing it does, so its engine starts while the QML is still loading.
inline QString pendingCallPath() { return QDir::homePath() + "/zalo10_pending_call.json"; }

// Local socket the service listens on; the UI writes "open_ui" to it when an incoming call needs the app in front.
inline QString cmdSocketPath() { return QDir::homePath() + "/zalo10_svc.sock"; }

// Tell the headless service something over its local command socket (the app's own invoke to the service is refused
// with NoTarget on this device). Fire and forget; false if the service is not listening.
//   "open_ui"   bring the app to the front for a call
//   "ui_closed" the app is quitting: take the WebSocket now instead of at the next poll (a call that rings
//               meanwhile is lost, and the gap was several seconds)
//   "ui_opened" the app is starting: let go of the WebSocket now
inline bool notifyService(const char *cmd)
{
    QLocalSocket sock;
    sock.connectToServer(cmdSocketPath());
    if (!sock.waitForConnected(300)) return false;
    sock.write(cmd);
    sock.flush();
    sock.waitForBytesWritten(300);
    sock.disconnectFromServer();
    return true;
}

inline bool requestOpenUi() { return notifyService("open_ui"); }

inline void markUiAlive()
{
    QFile f(pidFilePath());
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        f.write(QByteArray::number((qlonglong)QCoreApplication::applicationPid()));
}

inline void markUiGone() { QFile::remove(pidFilePath()); }

inline bool isUiAlive()
{
    QFile f(pidFilePath());
    if (!f.open(QIODevice::ReadOnly)) return false;
    bool ok = false;
    qlonglong pid = f.readAll().trimmed().toLongLong(&ok);
    if (!ok || pid <= 0) return false;
    return (::kill((pid_t)pid, 0) == 0) || (errno == EPERM);
}

inline bb::system::InvokeTargetReply *pingService(bb::system::InvokeManager *im, const char *action)
{
    if (!im) return 0;
    bb::system::InvokeRequest req;
    req.setTarget(TARGET_SERVICE);
    req.setAction(action);
    return im->invoke(req);
}

}

#endif
