#ifndef VOICECALLBRIDGE_HPP
#define VOICECALLBRIDGE_HPP

// UI-side bridge between QML (context property "voice") and the voice engine (voice/phone_engine.py), over
// JSON lines on a private unix socket. The engine owns call state (callcore.py), media and the ringtone; this
// class starts it, relays Zalo "voip" control frames into it and mirrors its state as QML properties.
// 1:1 calls only; VideoCallMedia adds the camera and decoded pictures for video.

#include <QObject>
#include <QString>
#include <QVariantMap>
#include <QList>
#include <QStringList>
#include <QByteArray>
#include <QTimer>

class QLocalSocket;
class QProcess;
class ZaloService;
class VideoCallMedia;
class CallAlertDialog;
class LockCallOverlay;
class RingtonePlayer;

class VoiceCallBridge : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString state     READ state     NOTIFY changed)
    Q_PROPERTY(QString status    READ status    NOTIFY changed)
    Q_PROPERTY(QString peerName  READ peerName  NOTIFY changed)
    Q_PROPERTY(QString peerId    READ peerId    NOTIFY changed)
    Q_PROPERTY(QString peerAvatar READ peerAvatar NOTIFY changed)
    Q_PROPERTY(bool active       READ active    NOTIFY changed)
    Q_PROPERTY(bool incoming     READ incoming  NOTIFY changed)
    Q_PROPERTY(bool connected    READ connected NOTIFY changed)
    Q_PROPERTY(bool muted        READ muted     NOTIFY changed)
    Q_PROPERTY(bool speakerOn    READ speakerOn NOTIFY changed)
    Q_PROPERTY(bool available    READ available NOTIFY changed)
    Q_PROPERTY(QString duration  READ duration  NOTIFY durationChanged)
    // Video calls (VideoCallMedia): the current call carries video, the camera is sending, and the
    // latest decoded pictures (bb::cascades::Image, invalid until the first one) for an ImageView.
    Q_PROPERTY(bool video        READ video     NOTIFY changed)
    Q_PROPERTY(bool cameraOn     READ cameraOn  NOTIFY cameraChanged)
    Q_PROPERTY(bool frontCamera  READ frontCamera NOTIFY cameraChanged)
    Q_PROPERTY(bool hasRemoteVideo READ hasRemoteVideo NOTIFY remoteFrameChanged)
    Q_PROPERTY(QVariant remoteFrame READ remoteFrame NOTIFY remoteFrameChanged)
    Q_PROPERTY(QVariant localFrame  READ localFrame  NOTIFY localFrameChanged)
    Q_PROPERTY(bool previewMirror READ previewMirror NOTIFY cameraChanged)

public:
    explicit VoiceCallBridge(ZaloService *service, QObject *parent = 0);
    virtual ~VoiceCallBridge();

    QString state() const { return m_state; }
    QString status() const;
    QString peerName() const { return m_peerName; }
    QString peerId() const { return m_peerId; }
    QString peerAvatar() const;   // local file of the peer's cached avatar, empty if none
    bool active() const { return m_state != "idle"; }
    bool incoming() const { return m_state == "incoming"; }
    bool connected() const { return m_state == "connected"; }
    bool muted() const { return m_muted; }
    bool speakerOn() const { return m_speaker; }
    bool available() const { return m_engineReady; }
    QString duration() const;
    bool video() const { return m_video; }
    bool cameraOn() const;
    bool frontCamera() const;
    bool hasRemoteVideo() const;
    QVariant remoteFrame() const;
    QVariant localFrame() const;
    bool previewMirror() const;

public slots:
    Q_INVOKABLE void dial(const QString &peer, const QString &name);
    Q_INVOKABLE void dialVideo(const QString &peer, const QString &name);
    Q_INVOKABLE void setCameraOn(bool on);
    Q_INVOKABLE void switchCamera();
    Q_INVOKABLE void answer();
    Q_INVOKABLE void silenceRing();
    Q_INVOKABLE void hangup();
    Q_INVOKABLE void setMuted(bool muted);
    Q_INVOKABLE void setSpeaker(bool on);
    // The call sheet is open: the engine drops its popup once the app is also in front.
    Q_INVOKABLE void setForeground(bool foreground);
    Q_INVOKABLE void ensureRunning();
    // Connect to an engine that is already running (started by the headless service for a call that was
    // answered while the app was closed) without starting one. The engine replays its state, which opens the call screen.
    Q_INVOKABLE void attachIfRunning();
    // Wired to ZaloService::voiceCallControl (WS "voip" frames).
    void control(const QVariantMap &content);

signals:
    void changed();
    void durationChanged();
    // reason is the engine's code, e.g. "peer_reject", "timeout", "local_hangup".
    void callEnded(const QString &reason, int seconds);
    void engineError(const QString &message);
    void bringToFrontRequested(int shape);
    void cameraChanged();
    void remoteFrameChanged();
    void localFrameChanged();

private slots:
    void onLocalVideo(bool key, const QByteArray &h264);
    void onKeyframeNeeded();
    void connectEngine();
    void onEngineConnected();
    void onEngineDisconnected();
    void onEngineData();
    void onProcessFinished();
    void onAvatarReady(const QString &threadId, const QString &localPath);
    void onProcessError();
    void onProcessOutput();
    void onTick();
    void onDialTimeout();
    void onAppFullscreen();
    void onAppHidden();
    void tryBringToFront();
    void onDialogAccepted();
    void onDialogDeclined();
    void onOverlayAction(const QString &action);
    void onDialogHangup();
    void onDialogOpenApp();
    void onProvisionalTimeout();

private:
    void updateCallDialog();
    void beginProvisionalIncoming(const QVariantMap &content);
    void sendFrame(const QVariantMap &frame);
    void pushForeground();
    void bringToFront();
    void flushPending();
    void applyEvent(const QVariantMap &event);
    void applyState(const QVariantMap &event);
    QString socketPath() const;
    QString engineDir() const;
    void startEngineProcess();
    void startEngine(bool force);
    static QString reasonText(const QString &reason);
    void startDial(const QString &peer, const QString &name, bool video);
    void updateVideoMedia();                 // start/stop camera + decoding to follow the call state
    bool handleRemoteVideoLine(const QByteArray &line);

    bool    m_provisional;       // incoming call shown from the WS frame while the engine is still starting
    bool    m_suppressUi;        // that call ended before the engine caught up: ignore its states
    QTimer  m_provTimer;
    LockCallOverlay *m_overlay;      // lock-screen call UI (AutoRoot)
    bool             m_overlayTried; // one launch per call
    CallAlertDialog *m_dialog;   // system Accept/Decline prompt while the call screen is not in front
    RingtonePlayer *m_ringback;   // res_hub/ringback.wav while the other phone rings (outgoing call)
    bool    m_ringbackWanted;
    void updateRingback();
    bool    m_attachOnly;        // connectEngine(): connect to a running engine, never start one
    VideoCallMedia *m_videoMedia;
    bool    m_video;
    bool    m_videoRunning;      // VideoCallMedia started for the current call
    bool    m_cameraWanted;      // user's camera choice for this call (on by default)
    qint64  m_lastKeyReqMs;

    ZaloService  *m_service;
    QLocalSocket *m_socket;
    QProcess     *m_process;
    QTimer        m_retry;
    QTimer        m_tick;
    QTimer        m_dialTimer;      // engine never answered the dial (hung / silent)
    QByteArray    m_buffer;
    QList<QVariantMap> m_pending;
    QString m_state;
    QString m_peerName;
    QString m_peerId;
    QString m_lastReason;
    bool    m_muted;
    bool    m_speakerOnConnect;   // answered with "Speaker on Answer" set: the loudspeaker goes on once the call connects
    bool    m_speaker;   // loudspeaker in use (video calls start on it); the engine confirms
    bool    m_engineReady;
    bool    m_wasIncoming;
    bool    m_appVisible;     // app window is full screen (not minimized / screen off)
    bool    m_sheetOpen;      // call sheet reports itself open
    int     m_bringAttempt;
    bool    m_awaitingDial;   // dial sent, engine has not left its initial idle state yet
    void failDial(const QString &reason);
    void logEngineTrace();
    int     m_connectTries;
    int     m_readyFalse;     // 'ready' frames with voice_service=false seen this session
    qint64  m_lastFailMs;       // back-off so a broken engine isn't relaunched on every event
    qint64  m_connectedAtMs;
};

#endif
