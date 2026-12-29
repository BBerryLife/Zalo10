#ifndef CALLENGINEHOST_HPP
#define CALLENGINEHOST_HPP

// Runs the voice engine (voice/phone_engine.py) for the headless service while the UI app is closed:
//   1. starts the engine at once (it plays the ringtone/ringback),
//   2. shows the system Accept/Decline dialog (CallAlertDialog),
//   3. Accept: sends `answer` and opens the app; Decline: sends `hangup`.
// An accepted voice call keeps running in the engine without the UI. For video the UI attaches to the running
// engine (VoiceCallBridge::attachIfRunning()). The engine serves one client and the newest wins, so the
// service calls release() when ServiceHandoff says the UI is alive, and attaches again if the UI goes away.

#include <QObject>
#include <QVariantMap>
#include <QList>
#include <QByteArray>
#include <QString>
#include <QTimer>

class QLocalSocket;
class QProcess;
class CallAlertDialog;
class LockCallOverlay;
class ZaloService;

class CallEngineHost : public QObject
{
    Q_OBJECT
public:
    explicit CallEngineHost(QObject *parent = 0);
    virtual ~CallEngineHost();

    // A WebSocket "voip" frame received while the UI is closed. act == "request" starts everything;
    // other acts (cancel, end_call, busy, ...) are forwarded only if an engine is connected.
    void control(const QVariantMap &content);

    // The UI took over (or is starting): stop talking to the engine without ending the call.
    void release();
    void setService(ZaloService *service) { m_service = service; }   // caller avatar
    // The UI went away: reconnect to a still-running engine (a call may be in progress).
    void attachIfRunning();

    bool callActive() const { return m_state != QLatin1String("idle"); }

signals:
    // The engine could not be started (no python, no engine files): the service falls back to launching the app
    // with the call frame, which is what it did before this class existed. `data` is the invoke payload.
    void fallbackOpenApp(const QByteArray &data);
    // The call needs the app now (Accept, "Open Zalo", engine asked for the UI). `data` is the invoke payload.
    void openAppRequested(const QByteArray &data);

private slots:
    void connectEngine();
    void onConnected();
    void onDisconnected();
    void onData();
    void onProcessFinished();
    void onProcessOutput();
    void onAccepted();
    void onOverlayAction(const QString &action);
    void onDeclined();
    void onHangupRequested();
    void onDialogUnavailable();
    void onAcceptWatchdog();
    void onIdleQuit();
    void onGuard();
    void onDialogOpenApp();
    void onProbeStarted();
    void onProbeOutput();
    void onProbeDone();

private:
    QString appRoot() const;
    QString engineDir() const;
    QString socketPath() const;
    void startEngineProcess();
    void ensureEngine();
    void sendFrame(const QVariantMap &frame);
    void queueFrame(const QVariantMap &frame);
    void flushPending();
    void applyEvent(const QVariantMap &event);
    void applyState(const QVariantMap &event);
    void failEngine();
    // The service cannot run Python (see kEngineBroken), so everything that has to reach Zalo goes through the native
    // helper the engine uses (session_probe): the ringing ack (407) at once, "declined" (402 status 3) on Decline.
    bool callInfo(qlonglong &id, QString &peer, QString &session) const;
    void probeSend(int command, const QVariantMap &data);
    void stopProbe(int afterMs);
    void writePendingCall(bool accepted);
    void clearPendingCall();
    void ackRinging();
    void declineViaProbe();
    void disconnectEngine(bool quitEngine);
    static QVariantMap asMap(const QVariant &v);
    static bool isStale(const QVariantMap &data);

    QLocalSocket *m_socket;
    QProcess     *m_process;
    QTimer        m_retry;
    QTimer        m_acceptWatchdog;   // accepted, but the app still is not up
    QTimer        m_idleQuit;         // call over: let the engine go after a short grace period
    QProcess     *m_probe;            // session_probe, used only to send "declined" when the engine cannot run
    QTimer        m_probeTimer;
    bool          m_probeStarted;
    int           m_probeSeq;
    QList<QByteArray> m_probeQueue;
    QTimer        m_guard;            // the engine never confirmed the incoming call (frame rejected / engine stuck)
    QByteArray    m_buffer;
    QByteArray    m_acceptData;       // invoke payload that opens the app on this call
    QList<QVariantMap> m_pending;
    CallAlertDialog   *m_dialog;
    LockCallOverlay   *m_overlay;
    ZaloService       *m_service;

    QString  m_state;
    QString  m_peerName;
    QString  m_lastCallId;
    qint64   m_lastCallMs;
    bool     m_video;
    bool     m_engineReady;
    bool     m_released;          // the UI owns the engine; do not reconnect
    bool     m_accepted;
    bool     m_confirmed;         // the engine reported a real call state (incoming/answering/connected)
    bool     m_attachOnly;        // connect to a running engine, never start one
    bool     m_attached;          // reconnected to an engine we did not start for this call
    bool     m_engineBroken;      // Python cannot run in the headless process (data segment limit 3 MB): never start it
    bool     m_engineDead;        // the engine could not run for this call: dialog + banner stay, Accept opens the app
    int      m_readyFalse;
    int      m_connectTries;
    qint64   m_lastFailMs;
    QVariantMap m_requestFrame;   // the "request" that started this call (fallback payload)
};

#endif
