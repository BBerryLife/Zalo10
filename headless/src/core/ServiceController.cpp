#include "core/ServiceController.hpp"
#include "core/ZaloService.hpp"
#include "core/ServiceHandoff.hpp"
#include "core/HubIntegration.hpp"
#include "core/voice/CallEngineHost.hpp"
#include "utils/ZaloServiceUtils.hpp"
#include "utils/json/ZaloMessageJson.hpp"

#include <bb/system/InvokeManager>
#include <bb/system/InvokeRequest>
#include <bb/system/InvokeTarget>
#include <bb/system/InvokeAction>
#include <bb/system/InvokeQueryTargetsRequest>
#include <bb/system/InvokeQueryTargetsReply>
#include <bb/system/InvokeTargetReply>
#include <QTimer>
#include <QCoreApplication>
#include <QDateTime>
#include <QLocalServer>
#include <QLocalSocket>
#include <QUrl>
#include <QDebug>

static const int UI_POLL_MS = 4000;

ServiceController::ServiceController(QObject *parent)
    : QObject(parent),
      m_svc(new ZaloService(this)),
      m_poll(new QTimer(this)),
      m_heartbeat(new QTimer(this)),
      m_invoke(new bb::system::InvokeManager(this)),
      m_active(false), m_sessionDead(false), m_lastUiAlive(false), m_lastCallLaunchMs(0), m_cmdServer(new QLocalServer(this)),
      m_targetsQueried(false), m_call(new CallEngineHost(this))
{
    m_svc->setAppForeground(false);

    connect(m_svc, SIGNAL(sessionExpired()), this, SLOT(onSessionExpired()));
    connect(m_svc, SIGNAL(voiceCallControl(QVariantMap)), this, SLOT(onVoiceCallControl(QVariantMap)));
    connect(m_call, SIGNAL(fallbackOpenApp(QByteArray)), this, SLOT(onCallFallbackOpenApp(QByteArray)));
    connect(m_call, SIGNAL(openAppRequested(QByteArray)), this, SLOT(onCallOpenAppRequested(QByteArray)));

    // The UI cannot reach this service with an invoke from the background (BadRequest), so it talks to it over
    // a local socket: "open_ui" = bring the app to the front for an incoming call.
    QLocalServer::removeServer(ServiceHandoff::cmdSocketPath());
    if (m_cmdServer->listen(ServiceHandoff::cmdSocketPath()))
        connect(m_cmdServer, SIGNAL(newConnection()), this, SLOT(onCmdConnection()));
    else
        qWarning() << "[Service] cannot listen on" << ServiceHandoff::cmdSocketPath() << m_cmdServer->errorString();
    connect(m_invoke, SIGNAL(invoked(const bb::system::InvokeRequest&)),
            this,     SLOT(onInvoked(const bb::system::InvokeRequest&)));
    connect(m_poll, SIGNAL(timeout()), this, SLOT(onPollTimer()));
    m_poll->start(UI_POLL_MS);

    connect(m_heartbeat, SIGNAL(timeout()), this, SLOT(onHeartbeat()));
    m_heartbeat->start(120000);
    connect(QCoreApplication::instance(), SIGNAL(aboutToQuit()), this, SLOT(onAboutToQuit()));

    qDebug() << "[Service] started, pid file:" << ServiceHandoff::pidFilePath();
    evaluate();
}

void ServiceController::onInvoked(const bb::system::InvokeRequest &request)
{

    if (HubIntegration::isItemAction(request.action())) {
        QVariantMap attrs = jsonToMap(request.data()).value("attributes").toMap();
        QString threadId = attrs.value("sourceId").toString();
        if (threadId.isEmpty()) threadId = attrs.value("messageid").toString();
        m_svc->handleHubAction(request.action(), threadId);
        return;
    }
    if (request.action() == QLatin1String("com.BerryLife.Zalo10.service.OPEN_UI")) {
        // The app (minimized, incoming call) cannot bring itself forward: it asks here, and this OPEN comes from
        // another process, like a Hub tap.
        qDebug() << "[Service] OPEN_UI -> bringing the app to the front";
        openAppForCall(QByteArray("zalo10:call"));
        return;
    }
    if (request.action() == QLatin1String("bb.action.OPEN")
        || request.action() == QLatin1String("bb.action.VIEW")) {
        // Hub tap. The service has no window, so it cannot show the reply card itself: it always hands the tap to the
        // app (OPEN on the app target, which also declares VIEW). With "Reply Card in Hub" on (Zalo10 Settings >
        // Notifications, default on) the app then opens the reply card for a chat item (ApplicationUI::onInvoked());
        // with it off, and for the Feeds item, the app goes straight to the chat / the Feeds tab.
        qDebug() << "[Service] Hub tap action=" << request.action() << "-> forwarding to the app";

        bb::system::InvokeRequest fwd;
        fwd.setTarget("com.BerryLife.Zalo10.invoke");
        fwd.setAction("bb.action.OPEN");
        fwd.setMimeType(request.mimeType());
        fwd.setUri(request.uri());
        fwd.setData(request.data());
        bb::system::InvokeTargetReply *reply = m_invoke->invoke(fwd);
        if (reply) {
            connect(reply, SIGNAL(finished()), reply, SLOT(deleteLater()));
        } else {
            qWarning() << "[Service] could not forward the Hub tap to the app";
        }
        return;
    }
    evaluate();
}

void ServiceController::onPollTimer() { evaluate(); }

// Call signalling while the app is closed: the service holds the WebSocket, so it is the one that sees the call
// frames. CallEngineHost starts the voice engine itself (ringtone at once), shows the system Accept/Decline dialog
// and answers/declines through the engine; Accept also opens the app (OS-side invoke of the dialog button).
void ServiceController::onVoiceCallControl(const QVariantMap &content)
{
    if (ServiceHandoff::isUiAlive()) return;
    m_call->control(content);
}

// The engine could not be started on this device: the old behaviour, hand the call frame to the app.
void ServiceController::onCallFallbackOpenApp(const QByteArray &data)
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (m_lastCallLaunchMs > 0 && now - m_lastCallLaunchMs < 5000) return;
    m_lastCallLaunchMs = now;
    qDebug() << "[Service] no voice engine here -> opening the app with the call frame";
    openAppForCall(data);
}

// The call needs the app on screen (video accepted, "Mo Zalo", dialog unavailable). The app attaches to the engine.
void ServiceController::onCallOpenAppRequested(const QByteArray &data)
{
    queryAppTargets();
    qDebug() << "[Service] call needs the app -> opening it, payload bytes=" << data.size();
    openAppForCall(data);
}

// Opens the app on the call screen. Three request shapes are tried in turn (the next only if Navigator rejects
// the previous one): mime + the pim: uri of the target's filter, mime only (the Hub-tap forward above), and a
// bare OPEN. Each result is logged with its attempt number.
// Attempts with InvokeTarget::Self answered BadRequest (Self is for target queries only), so it is not used. 0 and 1
// name the target type Application; 2..4 are the old shapes, which answer NoTarget on this device. 0 uses the target id
// as the system lists it for this application (queryAppTargets()), when that differs from the declared one.
void ServiceController::openAppForCall(const QByteArray &data, int attempt)
{
    bb::system::InvokeRequest req;
    req.setAction("bb.action.OPEN");
    if (attempt != 1) req.setTarget(attempt == 0 && !m_appTarget.isEmpty() ? m_appTarget : QString::fromLatin1("com.BerryLife.Zalo10.invoke"));
    if (attempt <= 2) {
        req.setMimeType("application/vnd.zalo10.hub.chat");
        req.setUri(QUrl("pim:application/vnd.zalo10.hub.chat"));
    } else if (attempt == 3) {
        req.setMimeType("application/vnd.zalo10.hub.chat");
    }
    if (attempt <= 1)
        req.setTargetTypes(bb::system::InvokeTarget::Application);
    req.setData(data);
    bb::system::InvokeTargetReply *reply = m_invoke->invoke(req);
    if (!reply) { qWarning() << "[Service] could not open the app for the call, attempt" << attempt; return; }
    reply->setProperty("attempt", attempt);
    reply->setProperty("data", data);
    connect(reply, SIGNAL(finished()), this, SLOT(onCallInvokeFinished()));
}

// What the system lists as invoke targets for "open this chat mime/uri", own application included (Self is valid in
// queries). Logged so the next log shows the real target id and type.
void ServiceController::queryAppTargets()
{
    if (m_targetsQueried) return;
    m_targetsQueried = true;
    bb::system::InvokeQueryTargetsRequest q;
    q.setAction("bb.action.OPEN");
    q.setMimeType("application/vnd.zalo10.hub.chat");
    q.setUri(QUrl("pim:application/vnd.zalo10.hub.chat"));
    q.setTargetTypes(bb::system::InvokeTarget::Application | bb::system::InvokeTarget::Self);
    bb::system::InvokeQueryTargetsReply *r = m_invoke->queryTargets(q);
    if (!r) { qWarning() << "[Service] target query not started"; return; }
    connect(r, SIGNAL(finished()), this, SLOT(onTargetsQueried()));
}

void ServiceController::onTargetsQueried()
{
    bb::system::InvokeQueryTargetsReply *r = qobject_cast<bb::system::InvokeQueryTargetsReply *>(sender());
    if (!r) return;
    qDebug() << "[Service] target query: error=" << (int)r->error();
    const QList<bb::system::InvokeAction> actions = r->actions();
    for (int i = 0; i < actions.size(); ++i) {
        const QList<bb::system::InvokeTarget> targets = actions.at(i).targets();
        for (int j = 0; j < targets.size(); ++j) {
            const bb::system::InvokeTarget &t = targets.at(j);
            qDebug() << "[Service] target:" << t.name() << "type=" << (int)t.type() << "label=" << t.label();
            if (m_appTarget.isEmpty() && t.name().startsWith(QLatin1String("com.BerryLife.Zalo10")) && t.name().endsWith(QLatin1String(".invoke")))
                m_appTarget = t.name();
        }
    }
    r->deleteLater();
}

void ServiceController::onCmdConnection()
{
    while (QLocalSocket *sock = m_cmdServer->nextPendingConnection()) {
        connect(sock, SIGNAL(readyRead()), this, SLOT(onCmdReadyRead()));
        connect(sock, SIGNAL(disconnected()), sock, SLOT(deleteLater()));
        if (sock->bytesAvailable() > 0) QMetaObject::invokeMethod(this, "onCmdReadyRead", Qt::QueuedConnection);
    }
}

void ServiceController::onCmdReadyRead()
{
    QLocalSocket *sock = qobject_cast<QLocalSocket *>(sender());
    if (!sock) return;
    const QByteArray data = sock->readAll();
    if (data.startsWith("ui_closed") || data.startsWith("ui_opened")) {
        qDebug() << "[Service]" << data << "from the app -> re-evaluating now";
        evaluate();
    } else if (data.startsWith("open_ui")) {
        qDebug() << "[Service] open_ui request from the app -> bringing the app to the front";
        openAppForCall(QByteArray("zalo10:call"));
    }
    sock->disconnectFromServer();
}

void ServiceController::onCallInvokeFinished()
{
    bb::system::InvokeTargetReply *reply = qobject_cast<bb::system::InvokeTargetReply*>(sender());
    if (!reply) return;
    const int error = (int)reply->error();
    const int attempt = reply->property("attempt").toInt();
    const QByteArray data = reply->property("data").toByteArray();
    qDebug() << "[Service] open-app-for-call reply error=" << error << "attempt" << attempt;
    reply->deleteLater();
    if (error != 0 && attempt < 4) openAppForCall(data, attempt + 1);
}

void ServiceController::onHeartbeat()
{
    qDebug() << "[Service] alive: active =" << m_active << "sessionDead =" << m_sessionDead
             << "uiAlive =" << ServiceHandoff::isUiAlive()
             << "loggedIn =" << m_svc->property("loggedIn")
             << "suspended =" << m_svc->realtimeSuspended();
}

void ServiceController::onAboutToQuit()
{
    qDebug() << "[Service] aboutToQuit - process is being stopped (e.g. SIGTERM from the system)";
}

void ServiceController::onSessionExpired()
{
    qWarning() << "[Service] session expired - idle until user logs in via the app";
    m_sessionDead = true;
    if (m_active) { m_svc->suspendRealtime(); m_active = false; }
}

void ServiceController::evaluate()
{
    bool ui = ServiceHandoff::isUiAlive();

    const bool uiJustClosed = (m_lastUiAlive && !ui);
    if (uiJustClosed) m_sessionDead = false;
    m_lastUiAlive = ui;

    if (ui) {
        m_call->release();    // the UI attaches to the engine itself; newest client wins
        if (m_active) {
            qDebug() << "[Service] UI is running -> handing WebSocket over";
            m_svc->suspendRealtime();
            m_active = false;
        }
        return;
    }

    if (uiJustClosed) m_call->attachIfRunning();   // a call may still be running without the UI

    if (m_active || m_sessionDead) return;

    qDebug() << "[Service] UI not running -> taking WebSocket";
    m_active = true;
    bool resumed = m_svc->resumeRealtime();
    if (!resumed) {
        qDebug() << "[Service] no saved session - idle";
        m_active = false;
        m_sessionDead = true;
    }
}
