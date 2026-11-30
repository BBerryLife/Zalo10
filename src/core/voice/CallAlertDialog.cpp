#include "CallAlertDialog.hpp"
#include "../HubIntegration.hpp"
#include "../ServiceHandoff.hpp"

#include <bb/platform/NotificationDialog>
#include <bb/platform/Notification>
#include <bb/platform/NotificationError>
#include <bb/platform/NotificationApplicationSettings>
#include <bb/platform/NotificationGlobalSettings>
#include <bb/system/SystemDialog>
#include <bb/system/SystemUiButton>
#include <bb/system/SystemUiModality>
#include <bb/system/InvokeRequest>

#include <QDebug>
#include <QUrl>
#include <QFile>
#include <QLocale>
#include <QSettings>

namespace {

// OPEN on the app target in the shape its <invoke-target> filter expects (mime + pim: uri, same as the Hub tap).
bb::system::InvokeRequest openAppRequest(const QByteArray &data)
{
    bb::system::InvokeRequest r;
    r.setTarget("com.BerryLife.Zalo10.invoke");
    r.setAction("bb.action.OPEN");
    r.setMimeType("application/vnd.zalo10.hub.chat");
    r.setUri(QUrl("pim:application/vnd.zalo10.hub.chat"));
    r.setData(data);
    return r;
}

const int kRenotifyMs = 8500;  // = length of ringtone.wav: the banner sound then runs as a continuous ring
const int kRenotifyMax = 6;    // ~50 s: longer than a call rings

// English, unless the app language is Vietnamese (same rule as ApplicationUI::onSystemLanguageChanged()).
bool vietnamese()
{
    QSettings s("BerryLife", "Zalo10");
    const QString lang = s.value("language", "system").toString();
    if (lang == QLatin1String("en")) return false;
    const QString locale = (lang.isEmpty() || lang == QLatin1String("system")) ? QLocale().name() : lang;
    return locale.startsWith(QLatin1String("vi"));
}

QString pick(const QString &en, const QString &vi)
{
    return vietnamese() ? vi : en;
}

} // namespace

CallAlertDialog::CallAlertDialog(QObject *parent)
    : QObject(parent)
    , m_kind(None)
    , m_video(false)
    , m_bannerRingtone(false)
    , m_accepted(false)
    , m_renotifyLeft(0)
    , m_acceptData("zalo10:call")
    , m_notif(0)
    , m_sys(0)
    , m_banner(0)
    , m_primary(0)
    , m_secondary(0)
    , m_notifB(0)
    , m_primaryB(0)
{
    m_renotify.setSingleShot(true);
    m_renotify.setInterval(kRenotifyMs);
    connect(&m_renotify, SIGNAL(timeout()), this, SLOT(onRenotify()));
}

CallAlertDialog::~CallAlertDialog()
{
    dispose();
}

QString CallAlertDialog::titleText() const
{
    if (m_kind == InCall)
        return pick(QString::fromUtf8("Zalo \xE2\x80\x94 Call in progress"), QString::fromUtf8("Zalo \xE2\x80\x94 \xC4\x90" "ang trong cu\xE1\xBB\x99" "c g\xE1\xBB\x8Di"));
    if (m_video)
        return pick(QString::fromUtf8("Zalo \xE2\x80\x94 Incoming video call"), QString::fromUtf8("Zalo \xE2\x80\x94 Cu\xE1\xBB\x99" "c g\xE1\xBB\x8Di video"));
    return pick(QString::fromUtf8("Zalo \xE2\x80\x94 Incoming call"), QString::fromUtf8("Zalo \xE2\x80\x94 Cu\xE1\xBB\x99" "c g\xE1\xBB\x8Di \xC4\x91\xE1\xBA\xBFn"));
}

QString CallAlertDialog::primaryLabel() const
{
    if (m_kind == InCall) return pick(QString::fromLatin1("Open Zalo"), QString::fromUtf8("M\xE1\xBB\x9F Zalo"));
    return pick(QString::fromLatin1("Accept"), QString::fromUtf8("Nh\xE1\xBA\xADn"));
}

QString CallAlertDialog::secondaryLabel() const
{
    if (m_kind == InCall) return pick(QString::fromLatin1("End call"), QString::fromUtf8("K\xE1\xBA\xBFt th\xC3\xBA" "c"));
    return pick(QString::fromLatin1("Decline"), QString::fromUtf8("T\xE1\xBB\xAB ch\xE1\xBB\x91i"));
}

void CallAlertDialog::showIncoming(const QString &name, bool video) { present(Incoming, name, video); }
void CallAlertDialog::showInCall(const QString &name, bool video)   { present(InCall, name, video); }

void CallAlertDialog::logSettings()
{
    bb::platform::NotificationApplicationSettings as;
    bb::platform::NotificationGlobalSettings gs;
    qDebug() << "[CallAlert] notification settings: alerts=" << as.alertsEnabled() << "sound=" << (int)as.sound()
             << "vibrate=" << (int)as.vibrate() << "led=" << (int)as.led() << "preview=" << (int)as.preview()
             << "| global mode=" << (int)gs.mode();
}

void CallAlertDialog::present(Kind kind, const QString &name, bool video)
{
    if (m_kind == kind && (m_notif || m_sys)) return;
    dispose();
    clearBanner();
    m_kind = kind;
    m_name = name.isEmpty() ? QString::fromLatin1("Zalo") : name;
    m_video = video;
    m_accepted = false;
    qDebug() << "[CallAlert] present kind=" << (int)kind << "video=" << video << "language=" << (vietnamese() ? "vi" : "en");
    if (kind == Incoming) {
        logSettings();
        postBanner();           // first: it lights the screen while the dialog is being created
    }
    presentNotification();
    if (kind == Incoming) presentInvokeDialog();
}

// Banner + sound/vibration/LED per the user's notification settings; a tap opens the app. Posted again while the
// call rings: one post makes one sound and lights the screen once.
void CallAlertDialog::postBanner()
{
    clearBanner();
    bb::platform::Notification *n = new bb::platform::Notification(this);
    n->setTitle(titleText());
    n->setBody(m_name + pick(QString::fromUtf8(" \xE2\x80\x94 tap to accept"), QString::fromUtf8(" \xE2\x80\x94 ch\xE1\xBA\xA1m \xC4\x91\xE1\xBB\x83 nh\xE1\xBA\xADn")));
    n->setInvokeRequest(openAppRequest(m_acceptData));
    if (m_bannerRingtone) {
        const QString path = HubIntegration::publicAssetPath() + QString::fromLatin1("ringtone.wav");
        n->setSoundUrl(QUrl::fromLocalFile(path));
    }
    const int rc = (int)n->notify();
    qDebug() << "[CallAlert] banner notify rc=" << rc << "(0 = ok)";
    m_banner = n;
    m_renotifyLeft = kRenotifyMax;
    m_renotify.start();
}

void CallAlertDialog::onRenotify()
{
    if (m_kind != Incoming || !m_banner || m_renotifyLeft <= 0) return;
    --m_renotifyLeft;
    const int rc = (int)m_banner->notify();
    qDebug() << "[CallAlert] banner re-notify rc=" << rc << "left=" << m_renotifyLeft;
    m_renotify.start();
}

void CallAlertDialog::clearBanner()
{
    m_renotify.stop();
    if (!m_banner) return;
    const int rc = (int)m_banner->deleteFromInbox();
    qDebug() << "[CallAlert] banner removed rc=" << rc;
    m_banner->deleteLater();
    m_banner = 0;
}

void CallAlertDialog::presentNotification()
{
    dispose();
    if (m_kind == None) return;

    bb::platform::NotificationDialog *d = new bb::platform::NotificationDialog(this);
    d->setTitle(titleText());
    d->setBody(m_name);
    d->setRepeat(false);

    // Button order on screen: Accept first, Decline second. Plain buttons: with an InvokeRequest attached the dialog
    // is never displayed on this device.
    m_primary   = new bb::system::SystemUiButton(primaryLabel());
    m_secondary = new bb::system::SystemUiButton(secondaryLabel());
    d->appendButton(m_primary);
    d->appendButton(m_secondary);

    connect(d, SIGNAL(finished(bb::platform::NotificationResult::Type)),
            this, SLOT(onNotificationFinished(bb::platform::NotificationResult::Type)));
    m_notif = d;
    d->show();
    qDebug() << "[CallAlert] dialog shown, error=" << (int)d->error() << "result=" << (int)d->result();
}

// EXPERIMENT (to be removed one way or the other after the next log). A dialog whose Accept button carries an
// InvokeRequest would let the OS start the app from the dialog, which the service cannot do itself (its own invokes
// answer NoTarget). Such a dialog was never displayed here, but it was always built with ONE plain button and one
// invoking button. The documentation does not say whether the buttons must be alike, so this one gives BOTH an
// invoke (Decline: a harmless ping of the service). It is shown in addition to the plain dialog above. If it is
// displayed, pressing it is logged ("dialog B") and the app is started by the OS.
void CallAlertDialog::presentInvokeDialog()
{
    if (m_kind != Incoming) return;
    bb::platform::NotificationDialog *d = new bb::platform::NotificationDialog(this);
    d->setTitle(titleText());
    d->setBody(m_name);
    d->setRepeat(false);

    bb::system::InvokeRequest ping;
    ping.setTarget(ServiceHandoff::TARGET_SERVICE);
    ping.setAction(ServiceHandoff::ACTION_UI_OPENED);

    bb::system::SystemUiButton *accept  = new bb::system::SystemUiButton(primaryLabel());
    bb::system::SystemUiButton *decline = new bb::system::SystemUiButton(secondaryLabel());
    d->appendButton(accept, openAppRequest(m_acceptData));
    d->appendButton(decline, ping);
    m_primaryB = accept;

    connect(d, SIGNAL(finished(bb::platform::NotificationResult::Type)),
            this, SLOT(onInvokeDialogFinished(bb::platform::NotificationResult::Type)));
    m_notifB = d;
    d->show();
    qDebug() << "[CallAlert] dialog B (invoke on both buttons) shown, error=" << (int)d->error();
}

void CallAlertDialog::onInvokeDialogFinished(bb::platform::NotificationResult::Type result)
{
    bb::platform::NotificationDialog *d = qobject_cast<bb::platform::NotificationDialog *>(sender());
    qDebug() << "[CallAlert] dialog B finished, result=" << (int)result << "current=" << (d && d == m_notifB);
    if (!d || d != m_notifB) return;
    if (result == bb::platform::NotificationResult::ButtonSelection) {
        bb::system::SystemUiButton *sel = d->buttonSelection();
        const bool primary = (sel && sel == m_primaryB);
        qDebug() << "[CallAlert] DIALOG B IS VISIBLE AND WAS USED, button:" << (primary ? "accept" : "decline");
        choose(primary, true);
    }
}

void CallAlertDialog::presentSystem()
{
    dispose();
    if (m_kind == None) return;

    bb::system::SystemDialog *s = new bb::system::SystemDialog(primaryLabel(), secondaryLabel(), this);
    s->setTitle(titleText());
    s->setBody(m_name);
    connect(s, SIGNAL(finished(bb::system::SystemUiResult::Type)),
            this, SLOT(onSystemFinished(bb::system::SystemUiResult::Type)));
    m_sys = s;
    s->show();
    qDebug() << "[CallAlert] SystemDialog (fallback) shown, error=" << (int)s->error();
}

void CallAlertDialog::onNotificationFinished(bb::platform::NotificationResult::Type result)
{
    bb::platform::NotificationDialog *d = qobject_cast<bb::platform::NotificationDialog *>(sender());
    qDebug() << "[CallAlert] dialog finished, result=" << (int)result << "current=" << (d && d == m_notif);
    if (!d || d != m_notif) return;

    if (result == bb::platform::NotificationResult::ButtonSelection) {
        bb::system::SystemUiButton *sel = d->buttonSelection();
        choose(sel && sel == m_primary, false);
    } else if (result == bb::platform::NotificationResult::Error) {
        qWarning() << "[CallAlert] dialog error" << (int)d->error() << "-> SystemDialog";
        presentSystem();
    }
    // Dismissed without a choice: nothing more is shown (the dialog appears once); the banner keeps ringing.
}

void CallAlertDialog::onSystemFinished(bb::system::SystemUiResult::Type result)
{
    bb::system::SystemDialog *s = qobject_cast<bb::system::SystemDialog *>(sender());
    qDebug() << "[CallAlert] SystemDialog finished, result=" << (int)result << "current=" << (s && s == m_sys);
    if (!s || s != m_sys) return;

    if (result == bb::system::SystemUiResult::ConfirmButtonSelection) {
        choose(true, false);
    } else if (result == bb::system::SystemUiResult::CancelButtonSelection) {
        choose(false, false);
    } else if (result == bb::system::SystemUiResult::Error) {
        qWarning() << "[CallAlert] SystemDialog error" << (int)s->error();
        dispose();
        if (m_kind != None) emit unavailable();
    }
}

void CallAlertDialog::choose(bool primary, bool osInvoked)
{
    const Kind k = m_kind;
    dispose();
    qDebug() << "[CallAlert] button:" << (primary ? "primary" : "secondary");
    if (k == Incoming) {
        if (primary && osInvoked) {
            m_accepted = true;                 // the OS starts the app; the banner goes when the app takes over
            m_renotify.stop();
            emit accepted();
        } else if (primary) {
            // The banner stays as the way into the call if the app cannot be started from here: it is retitled and
            // posted once more (a new preview, a new sound).
            m_accepted = true;
            m_renotify.stop();
            if (m_banner) {
                m_banner->setBody(m_name + pick(QString::fromUtf8(" \xE2\x80\x94 accepted, tap to open Zalo"), QString::fromUtf8(" \xE2\x80\x94 \xC4\x91\xC3\xA3 nh\xE1\xBA\xADn, ch\xE1\xBA\xA1m \xC4\x91\xE1\xBB\x83 m\xE1\xBB\x9F Zalo")));
                const int rc = (int)m_banner->notify();
                qDebug() << "[CallAlert] banner (accepted) notify rc=" << rc;
            }
            emit accepted();
            emit openAppRequested();
        } else {
            m_kind = None;
            clearBanner();
            emit declined();
        }
    } else if (k == InCall) {
        m_kind = None;
        if (primary) { if (!osInvoked) emit openAppRequested(); }
        else emit hangupRequested();
    }
}

void CallAlertDialog::close()
{
    if (m_kind != None || m_banner) qDebug() << "[CallAlert] close() kind=" << (int)m_kind;
    m_kind = None;
    m_accepted = false;
    dispose();
    clearBanner();
}

// Drops whatever is on screen without emitting: the signals are disconnected first, so cancel() and the
// deleteLater() of the dialog cannot come back as a user choice.
void CallAlertDialog::dispose()
{
    if (m_notif) {
        m_notif->disconnect(this);
        m_notif->cancel();
        m_notif->deleteLater();
        m_notif = 0;
    }
    if (m_sys) {
        m_sys->disconnect(this);
        m_sys->cancel();
        m_sys->deleteLater();
        m_sys = 0;
    }
    if (m_notifB) {
        m_notifB->disconnect(this);
        m_notifB->cancel();
        m_notifB->deleteLater();
        m_notifB = 0;
    }
    m_primary = 0;
    m_secondary = 0;
    m_primaryB = 0;
}
