#ifndef CALLALERTDIALOG_HPP
#define CALLALERTDIALOG_HPP

// What the user sees for a call that rings while the call screen cannot be seen (app minimized / screen off / app
// closed). Shared by the UI (VoiceCallBridge) and the headless service (CallEngineHost).
//
//   1. a banner notification (bb::platform::Notification), posted FIRST and posted again every few seconds while the
//      call rings: each post makes the system light the screen and play the sound, so the screen is already on when
//      the user picks the phone up. Tapping it opens the app (OS-side invoke, see setAcceptData()).
//   2. ONE system dialog [Decline] [Accept] (bb::platform::NotificationDialog, plain buttons), shown once.
//
// What was measured on the device (logs of 2026-11-30): a NotificationDialog whose button carries an InvokeRequest is
// never displayed; libbps system dialogs answer EACCES; SystemDialog with global modality needs elevated permissions.
// A plain NotificationDialog is displayed and reports the button. So "Accept" cannot start the app by itself: the
// owner gets openAppRequested() and starts it (the banner stays, retitled, as the way in if that fails).
//
// Texts are English; Vietnamese when the app language is Vietnamese (setting "language", or the device language
// when it is "system"), the same rule as the app's translator.
// close() removes everything from outside and never emits a signal.

#include <QObject>
#include <QString>
#include <QByteArray>
#include <QTimer>

#include <bb/platform/NotificationResult>
#include <bb/system/SystemUiResult>

class RingtonePlayer;

namespace bb {
namespace platform { class NotificationDialog; class Notification; }
namespace system   { class SystemDialog; class SystemUiButton; }
}

class CallAlertDialog : public QObject
{
    Q_OBJECT
public:
    enum Kind { None, Incoming, InCall };

    explicit CallAlertDialog(QObject *parent = 0);
    virtual ~CallAlertDialog();

    bool isShowing() const { return m_kind != None; }
    Kind kind() const { return m_kind; }

    // No-ops if the same kind is already up.
    void showIncoming(const QString &name, bool video);
    void showInCall(const QString &name, bool video);

    // Data of the OS-side OPEN invoke carried by the banner (default "zalo10:call").
    void setAcceptData(const QByteArray &data) { m_acceptData = data; }
    // Ring with res_hub/ringtone.wav while an incoming call is up (the engine does not ring any more). It is played
    // by the media player; if that fails, the banner plays it as its notification sound.
    void setBannerRingtone(bool on) { m_bannerRingtone = on; }

    // The ringing (media player, res_hub/ringtone.wav, looped) is separate from the dialog: the call screen rings too
    // when the app is in front and no dialog is shown. The owner starts and stops it; choosing a button stops it.
    void startRinging();
    void stopRinging();           // also lets the next call ring again
    void muteRinging();           // the user answered or declined: silent until stopRinging() (the call may still report "incoming")

    void close();

signals:
    void accepted();            // Incoming: "Accept"
    void declined();            // Incoming: "Decline"
    void hangupRequested();     // InCall:   "End call"
    void openAppRequested();    // the app has to be brought up (after Accept / "Open Zalo")
    void unavailable();         // no dialog could be shown

private slots:
    void onNotificationFinished(bb::platform::NotificationResult::Type result);
    void onRingtoneFailed();
    void onSystemFinished(bb::system::SystemUiResult::Type result);
    void onRenotify();

private:
    void present(Kind kind, const QString &name, bool video);
    void postBanner();
    void clearBanner();
    void presentNotification();
    void presentSystem();
    void dispose();
    void choose(bool primary, bool osInvoked);
    void logSettings();
    QString titleText() const;
    QString primaryLabel() const;
    QString secondaryLabel() const;

    Kind    m_kind;
    QString m_name;
    bool    m_video;
    bool    m_bannerRingtone;
    bool    m_accepted;
    int     m_renotifyLeft;
    QTimer  m_renotify;
    QByteArray m_acceptData;

    bb::platform::NotificationDialog *m_notif;
    bb::system::SystemDialog         *m_sys;
    bb::platform::Notification       *m_banner;
    bb::system::SystemUiButton       *m_primary;     // owned by m_notif
    bb::system::SystemUiButton       *m_secondary;   // owned by m_notif
    RingtonePlayer                   *m_ring;        // the ringing itself (media player), see RingtonePlayer
    bool                              m_ringMuted;
    bool                              m_ringFailed;  // the media player could not play it: the banner sound is the fallback
};

#endif
