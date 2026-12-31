#ifndef SERVICECONTROLLER_HPP
#define SERVICECONTROLLER_HPP

#include <QObject>
#include <QVariantMap>

class QTimer;
class QLocalServer;
class ZaloService;
class CallEngineHost;
namespace bb { namespace system { class InvokeManager; class InvokeRequest; } }

class ServiceController : public QObject
{
    Q_OBJECT
public:
    explicit ServiceController(QObject *parent = 0);
    ZaloService *service() const { return m_svc; }

private slots:
    void onInvoked(const bb::system::InvokeRequest &request);
    void onPollTimer();
    void onSessionExpired();
    void onHeartbeat();
    void onAboutToQuit();
    void onVoiceCallControl(const QVariantMap &content);
    void onCallInvokeFinished();
    void onCallFallbackOpenApp(const QByteArray &data);
    void onCallOpenAppRequested(const QByteArray &data);
    void onTargetsQueried();
    void onCmdConnection();
    void onCmdReadyRead();

private:
    void openAppForCall(const QByteArray &data, int attempt = 0);

private slots:

private:
    void evaluate();

    ZaloService *m_svc;
    QTimer      *m_poll;
    QTimer      *m_heartbeat;
    bb::system::InvokeManager *m_invoke;
    bool m_active;
    bool m_sessionDead;
    bool m_lastUiAlive;
    qint64 m_lastCallLaunchMs;
    QLocalServer *m_cmdServer;
    QString m_appTarget;        // id of the app's own invoke target as the system lists it (empty: not found)
    bool    m_targetsQueried;
    void queryAppTargets();
    CallEngineHost *m_call;     // runs the voice engine + system Accept/Decline dialog while the UI is closed
};

#endif
