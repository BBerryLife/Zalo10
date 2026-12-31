#include "core/HubIntegration.hpp"

#include <bb/pim/unified/unified_data_source.h>

#include <QDebug>
#include <QByteArray>
#include <QLatin1String>
#include <QDir>
#include <QStringList>
#include <QSettings>
#include <QDateTime>
#include <QMap>
#include <QUrl>
#include <bb/platform/Notification>
#include <bb/platform/NotificationApplicationSettings>
#include <bb/platform/NotificationPolicy>
#include <bb/device/Led>
#include <bb/device/LedColor>
#include <bb/system/InvokeRequest>
#include "core/HubIntegrationInternal.hpp"

// Banner and tone for a new message come from a HubOff notification: it adds no second Hub row, gives the instant
// preview its icon and lists the app in Settings > Notifications. The UDS row stays the chat entry
// (notification_state=false, so nothing alerts twice). HubOff never lights the LED, so startLed() does that.
namespace {
QMap<QString, bb::platform::Notification *> g_alerts;   // one per thread: posting again with the same key replaces it

bb::system::InvokeRequest openThreadRequest(const QString &threadId, bool isGroup)
{
    bb::system::InvokeRequest r;
    r.setTarget("com.BerryLife.Zalo10.invoke");
    r.setAction("bb.action.OPEN");
    r.setMimeType("application/vnd.zalo10.hub.chat");
    r.setUri(QUrl("pim:application/vnd.zalo10.hub.chat"));
    r.setData((threadId + (isGroup ? "|1" : "|0")).toUtf8());   // the legacy "threadId|isGroup" shape ApplicationUI parses
    return r;
}
}

void HubIntegration::postAlert(const QString &threadId, bool isGroup, const QString &title, const QString &preview, qint64 timestampMs)
{
    bb::platform::Notification *old = g_alerts.take(threadId);
    if (old) old->deleteLater();
    bb::platform::Notification *n = new bb::platform::Notification(threadId, this);
    n->setType(bb::platform::NotificationType::HubOff);
    // The instant preview takes its icon from the notification, not from the Hub account or item.
    n->setIconUrl(QUrl::fromLocalFile(publicAssetPath() + QLatin1String(iconFor(threadId, true, -1))));
    n->setTitle(title);
    n->setBody(preview);
    n->setTimestamp(QDateTime::fromMSecsSinceEpoch(timestampMs));
    n->setInvokeRequest(openThreadRequest(threadId, isGroup));
    // Settings > Notifications > Message sound. Empty = the BBM "present" tone set as the app default.
    QSettings prefs("BerryLife", "Zalo10");
    prefs.sync();
    const QString sound = prefs.value("notifySound").toString();
    if (!sound.isEmpty())
        n->setSoundUrl(QUrl::fromLocalFile(publicAudioPath() + QString::fromLatin1("bbm_noti/") + sound + QString::fromLatin1(".m4a")));
    const int rc = (int)n->notify();
    qDebug() << "[Hub] alert for thread" << threadId << "notify rc=" << rc << "(0 = ok)";
    g_alerts.insert(threadId, n);
    startLed();
}

void HubIntegration::startLed()
{
    if (m_foreground) return;
    bb::platform::NotificationApplicationSettings settings;
    if (settings.led() == bb::platform::NotificationPolicy::Deny) return;   // turned off for Zalo10 in Settings
    if (!m_led) {
        m_led = new bb::device::Led(this);
        m_led->setColor(bb::device::LedColor::Red);
    }
    if (!m_ledOn) m_led->flash();   // until cancel()
    m_ledOn = true;
    m_ledTimer.start();
}

void HubIntegration::stopLed()
{
    m_ledTimer.stop();
    if (m_led && m_ledOn) m_led->cancel();
    m_ledOn = false;
}

// A chat can be marked read by the other process (Hub action in the service while the UI's LED is flashing), and
// only the Led object that started the flashing is sure to stop it: watch the shared item state.
void HubIntegration::checkLed()
{
    if (!anyStoredUnread()) stopLed();
}

bool HubIntegration::anyStoredUnread()
{
    QSettings s("BerryLife", "Zalo10");
    s.sync();
    s.beginGroup("hubItems");
    const QStringList ids = s.childGroups();
    for (int i = 0; i < ids.size(); ++i) {
        if (s.value(ids.at(i) + "/unread", 0).toInt() > 0) return true;
    }
    return false;
}

void HubIntegration::clearAlert(const QString &threadId)
{
    bb::platform::Notification *old = g_alerts.take(threadId);
    if (old) old->deleteLater();
    bb::platform::Notification tmp;
    tmp.clearEffects(threadId);
    tmp.deleteFromInbox(threadId);
}

// Action names Hub sends to the invoke-target; must match <action> in bar-descriptor.xml.
const char *HubIntegration::ACTION_OPEN        = "bb.action.OPEN";
const char *HubIntegration::ACTION_MARK_READ   = "bb.action.MARKREAD";
const char *HubIntegration::ACTION_REPLY       = "bb.action.REPLY";
const char *HubIntegration::ACTION_MARK_UNREAD = "bb.action.MARKUNREAD";
const char *HubIntegration::ACTION_DELETE      = "bb.action.DELETE";

bool HubIntegration::isItemAction(const QString &action)
{
    return action == QLatin1String(ACTION_MARK_READ)
        || action == QLatin1String(ACTION_MARK_UNREAD)
        || action == QLatin1String(ACTION_DELETE);
}

unsigned int HubIntegration::contextStateFor(bool unread)
{
    return unread ? HUB_CONTEXT_STATE_UNREAD : HUB_CONTEXT_STATE_READ;
}

const char *HubIntegration::FEED_ITEM_ID = "feed:updates";

bool HubIntegration::isFeedId(const QString &id)
{
    return id.startsWith(QLatin1String("feed:"));
}

long long HubIntegration::accountIdFor(const QString &threadId)
{
    Q_UNUSED(threadId);
    return ACCOUNT_ID;
}

long long HubIntegration::categoryIdFor(const QString &threadId)
{
    return isFeedId(threadId) ? HUB_CATEGORY_FEEDS_ID : HUB_CATEGORY_ID;
}

// The item icon switches between the branded ic_hub_unread / ic_hub_read pair; the per-message state tracking
// (outState, advanceOutgoingState, noteOutgoing) is kept so the Hub item state stays correct.
const char *HubIntegration::iconFor(const QString &threadId, bool unread, int outState)
{
    Q_UNUSED(outState);
    if (isFeedId(threadId)) return unread ? HUB_ICON_FEEDS_UNREAD_FILE : HUB_ICON_FEEDS_READ_FILE;
    return unread ? HUB_ICON_UNREAD_FILE : "ic_hub_read.png";
}

HubIntegration::HubIntegration(QObject *parent)
    : QObject(parent), m_feedsReady(false), m_accountUnread(false), m_disabled(false), m_udsHandle(0), m_ready(false), m_initAttempted(false),
      m_lastInitAttemptMs(0), m_initFailures(0), m_retrying(false), m_led(0), m_ledOn(false), m_foreground(true)
{
    m_ledTimer.setInterval(3000);
    connect(&m_ledTimer, SIGNAL(timeout()), this, SLOT(checkLed()));
}

HubIntegration::~HubIntegration()
{
    if (m_udsHandle) {
        uds_context_t h = static_cast<uds_context_t>(m_udsHandle);
        uds_close(&h);
        m_udsHandle = 0;
    }
}

// Not __progname: in .bar builds it is the entry point name ("Zalo10.so"), not the app id, so the asset path
// would point to a missing /apps/Zalo10.so/public/res_hub/.
extern char *__progname;

// The app id comes from QDir::homePath() ("/accounts/1000/appdata/<app-id>/data"), which matches
// the real id in both Debug and Release builds.
static QString appIdFromHomePath()
{
    QStringList parts = QDir::homePath().split(QLatin1Char('/'), QString::SkipEmptyParts);
    if (parts.size() >= 2 && parts.last() == QLatin1String("data")) {
        QString appId = parts.at(parts.size() - 2);
        return appId;
    }
    // Fallback to __progname: a wrong path is better than crashing (Hub is an optional feature).
    return QString::fromLatin1(__progname);
}

QString HubIntegration::publicAssetPath()
{
    // "res_hub" must match the dest in bar-descriptor.xml and must not start with "assets" (Momentics NDK 10.3.1
    // blocks such names).
    return QString("/apps/%1/public/res_hub/").arg(appIdFromHomePath());
}

QString HubIntegration::publicAudioPath()
{
    return QString("/apps/%1/public/audio/").arg(appIdFromHomePath());
}

QUrl HubIntegration::hubIconUrl()
{
    return QUrl::fromLocalFile(publicAssetPath() + QLatin1String(HUB_ICON_FILE));
}

void HubIntegration::upsertFeedItem(const QString &preview, qint64 timestampMs, int addCount)
{
    if (addCount < 1) addCount = 1;
    upsertThreadItemN(QString::fromLatin1(FEED_ITEM_ID), false,
                      QString::fromLatin1("Zalo10 Feeds"), preview, timestampMs, addCount);
}

void HubIntegration::upsertThreadItem(const QString &threadId, bool isGroup,
                                       const QString &title, const QString &preview,
                                       qint64 timestampMs)
{
    upsertThreadItemN(threadId, isGroup, title, preview, timestampMs, 1);
}

void HubIntegration::upsertThreadItemN(const QString &threadId, bool isGroup,
                                        const QString &title, const QString &preview,
                                        qint64 timestampMs, int addUnread)
{
    if (threadId.isEmpty()) return;
    if (!init()) return;
    if (isFeedId(threadId) && !m_feedsReady) return;

    setAccountUnread(true);   // before the item, so the instant preview already shows ic_hub_unread.png
    m_threadItemState.remove(threadId);
    m_unreadCounts.remove(threadId);
    ensureState(threadId);
    int unread = m_unreadCounts.value(threadId, 0) + addUnread;
    m_unreadCounts[threadId] = unread;

    QByteArray threadIdUtf8 = threadId.toUtf8();
    QByteArray titleUtf8    = title.toUtf8();
    QByteArray previewUtf8  = preview.toUtf8();

    uds_inbox_item_data_t *item = uds_inbox_item_data_create();
    uds_inbox_item_data_set_account_id(item, accountIdFor(threadId));
    uds_inbox_item_data_set_source_id(item, const_cast<char*>(threadIdUtf8.constData()));
    uds_inbox_item_data_set_name(item, titleUtf8.constData());
    uds_inbox_item_data_set_description(item, previewUtf8.constData());
    uds_inbox_item_data_set_icon(item, iconFor(threadId, true, -1));
    uds_inbox_item_data_set_mime_type(item, HUB_MIME_TYPE_MESSAGE);
    uds_inbox_item_data_set_category_id(item, categoryIdFor(threadId));
    uds_inbox_item_data_set_timestamp(item, timestampMs);
    uds_inbox_item_data_set_unread_count(item, unread);
    uds_inbox_item_data_set_total_count(item, unread);
    uds_inbox_item_data_set_context_state(item, contextStateFor(true));
    // Banner, tone and LED come from the notification posted below; the row itself must not alert again.
    uds_inbox_item_data_set_notification_state(item, false);

    // Try update first, then add: m_knownThreadIds only lives for this session and Hub has no query
    // API to check whether the item exists from an earlier one.
    int rc = uds_item_updated(m_udsHandle, item);
    const int updateRc = rc;
    if (rc != UDS_SUCCESS) {
        rc = uds_item_added(m_udsHandle, item);
    }
    qDebug() << "[Hub] notify thread=" << threadId << "unread=" << unread << "update rc=" << updateRc << "final rc=" << rc;
    if (rc == UDS_SUCCESS) {
        m_knownThreadIds.insert(threadId);
        // Keep the full state sent: uds_item_updated() replaces the whole record, so markThreadRead()
        // must rebuild every field (see ThreadItemState).
        ThreadItemState st;
        st.title = title;
        st.preview = preview;
        st.timestampMs = timestampMs;
        st.isGroup = isGroup;
        st.unread = unread;
        st.total  = unread;
        st.outState = -1;   // a new message of theirs is the last one
        m_threadItemState[threadId] = st;
        saveState(threadId);
    }
    uds_inbox_item_data_destroy(item);
    if (rc == UDS_SUCCESS) postAlert(threadId, isGroup, title, preview, timestampMs);

    if (rc != UDS_SUCCESS) {
        qWarning() << "[Hub] upsertThreadItem failed for thread" << threadId
                  << "isGroup=" << isGroup << "rc=" << rc;
        // The UDS connection can be dead (Hub restarted while this long-lived process kept running): reconnect and
        // post once more, otherwise every later alert of this process is lost silently.
        if (!m_retrying) {
            m_retrying = true;
            dropConnection();
            m_initAttempted = false;
            upsertThreadItemN(threadId, isGroup, title, preview, timestampMs, addUnread);
            m_retrying = false;
        }
    }
}

void HubIntegration::setAccountUnread(bool unread)
{
    if (!m_ready || m_accountUnread == unread) return;
    uds_account_data_t *account = uds_account_data_create();
    uds_account_data_set_id(account, ACCOUNT_ID);
    uds_account_data_set_name(account, "Zalo10");
    QSettings labelStore("BerryLife", "Zalo10");
    labelStore.sync();
    const QByteArray label = labelStore.value("hubAccountLabel").toString().toUtf8();
    uds_account_data_set_description(account, label.constData());
    uds_account_data_set_icon(account, unread ? HUB_ICON_UNREAD_FILE : HUB_ICON_FILE);
    uds_account_data_set_target_name(account, HUB_INVOKE_TARGET);   // per the setup note at the top: the invoke-target id
    uds_account_data_set_supports_compose(account, false);
    uds_account_data_set_type(account, UDS_ACCOUNT_TYPE_IM);
    int rc = uds_account_updated(m_udsHandle, account);
    uds_account_data_destroy(account);
    qDebug() << "[Hub] account icon" << (unread ? "unread" : "normal") << "rc=" << rc;
    if (rc == UDS_SUCCESS) m_accountUnread = unread;
}

bool HubIntegration::anyUnread()
{
    for (QMap<QString, int>::const_iterator it = m_unreadCounts.constBegin(); it != m_unreadCounts.constEnd(); ++it) {
        if (it.value() > 0) return true;
    }
    QSettings s("BerryLife", "Zalo10");
    s.sync();
    s.beginGroup("hubItems");
    const QStringList ids = s.childGroups();
    for (int i = 0; i < ids.size(); ++i) {
        if (s.value(ids.at(i) + "/unread", 0).toInt() > 0) return true;
    }
    return false;
}

void HubIntegration::markThreadRead(const QString &threadId)
{
    if (threadId.isEmpty() || !m_ready) return;
    if (!ensureState(threadId)) return;
    if (m_threadItemState[threadId].unread == 0 && m_unreadCounts.value(threadId, 0) == 0)
        return;

    m_unreadCounts[threadId] = 0;
    m_threadItemState[threadId].unread = 0;
    saveState(threadId);
    clearAlert(threadId);   // stop a still-ringing banner of this chat

    bool ok = publishState(threadId, false , false );
    qDebug() << "[Hub] mark read" << (ok ? "ok" : "no item in Hub");
    if (!anyUnread()) setAccountUnread(false);
}

void HubIntegration::reconcileUnread(const QStringList &unreadThreadIds, bool feedsUnseen)
{
    if (!m_ready) return;
    QStringList stale;
    {
        QSettings s("BerryLife", "Zalo10");
        s.sync();
        s.beginGroup("hubItems");
        const QStringList ids = s.childGroups();
        for (int i = 0; i < ids.size(); ++i) {
            if (s.value(ids.at(i) + "/unread", 0).toInt() <= 0) continue;
            const bool keep = isFeedId(ids.at(i)) ? feedsUnseen : unreadThreadIds.contains(ids.at(i));
            if (!keep) stale.append(ids.at(i));
        }
    }
    for (QMap<QString, int>::const_iterator it = m_unreadCounts.constBegin(); it != m_unreadCounts.constEnd(); ++it) {
        if (it.value() <= 0 || stale.contains(it.key())) continue;
        const bool keep = isFeedId(it.key()) ? feedsUnseen : unreadThreadIds.contains(it.key());
        if (!keep) stale.append(it.key());
    }
    for (int i = 0; i < stale.size(); ++i) markThreadRead(stale.at(i));
    if (!stale.isEmpty()) qDebug() << "[Hub] reconciled" << stale.size() << "stale unread item(s)";
    if (m_accountUnread && !anyUnread()) setAccountUnread(false);
}

void HubIntegration::markThreadUnread(const QString &threadId, const QString &title,
                                      const QString &preview, qint64 timestampMs, bool isGroup)
{
    if (threadId.isEmpty()) return;
    if (!init()) return;
    if (!ensureState(threadId)) {
        if (title.isEmpty()) { qDebug() << "[Hub] mark unread skipped: no item and no title"; return; }
        ThreadItemState st;
        st.title = title;
        st.preview = preview;
        st.timestampMs = timestampMs > 0 ? timestampMs : QDateTime::currentMSecsSinceEpoch();
        st.isGroup = isGroup;
        m_threadItemState[threadId] = st;
    }
    if (m_threadItemState[threadId].unread < 1) m_threadItemState[threadId].unread = 1;
    if (m_threadItemState[threadId].total  < 1) m_threadItemState[threadId].total  = 1;
    m_unreadCounts[threadId] = m_threadItemState[threadId].unread;
    saveState(threadId);
    bool ok = publishState(threadId, false , true);
    qDebug() << "[Hub] mark unread" << (ok ? "ok" : "failed");
}

bool HubIntegration::ensureState(const QString &threadId)
{
    if (m_threadItemState.contains(threadId)) return true;
    QSettings s("BerryLife", "Zalo10");
    s.sync();
    s.beginGroup("hubItems");
    s.beginGroup(threadId);
    if (!s.contains("title")) return false;
    ThreadItemState st;
    st.title       = s.value("title").toString();
    st.preview     = s.value("preview").toString();
    st.timestampMs = s.value("ts").toLongLong();
    st.isGroup     = s.value("group", false).toBool();
    st.unread      = s.value("unread", 0).toInt();
    st.total       = s.value("total", qMax(st.unread, 1)).toInt();
    st.outState    = s.value("out", -1).toInt();
    m_threadItemState[threadId] = st;
    if (!m_unreadCounts.contains(threadId)) m_unreadCounts[threadId] = st.unread;
    return true;
}

void HubIntegration::saveState(const QString &threadId)
{
    if (!m_threadItemState.contains(threadId)) return;
    const ThreadItemState &st = m_threadItemState[threadId];
    QSettings s("BerryLife", "Zalo10");
    s.beginGroup("hubItems");
    s.beginGroup(threadId);
    s.setValue("title", st.title);
    s.setValue("preview", st.preview);
    s.setValue("ts", st.timestampMs);
    s.setValue("group", st.isGroup);
    s.setValue("unread", st.unread);
    s.setValue("total", st.total);
    s.setValue("out", st.outState);
}

void HubIntegration::forgetState(const QString &threadId)
{
    QSettings s("BerryLife", "Zalo10");
    s.beginGroup("hubItems");
    s.remove(threadId);
    m_knownThreadIds.remove(threadId);
    m_unreadCounts.remove(threadId);
    m_threadItemState.remove(threadId);
}

bool HubIntegration::publishState(const QString &threadId, bool notify, bool allowAdd)
{
    if (!init()) return false;
    if (!ensureState(threadId)) return false;
    const ThreadItemState st = m_threadItemState[threadId];

    QByteArray threadIdUtf8 = threadId.toUtf8();
    QByteArray titleUtf8    = st.title.toUtf8();
    QByteArray previewUtf8  = st.preview.toUtf8();

    uds_inbox_item_data_t *item = uds_inbox_item_data_create();
    uds_inbox_item_data_set_account_id(item, accountIdFor(threadId));
    uds_inbox_item_data_set_source_id(item, const_cast<char*>(threadIdUtf8.constData()));
    uds_inbox_item_data_set_name(item, titleUtf8.constData());
    uds_inbox_item_data_set_description(item, previewUtf8.constData());
    uds_inbox_item_data_set_icon(item, iconFor(threadId, st.unread > 0, st.outState));
    uds_inbox_item_data_set_mime_type(item, HUB_MIME_TYPE_MESSAGE);
    uds_inbox_item_data_set_category_id(item, categoryIdFor(threadId));
    uds_inbox_item_data_set_timestamp(item, st.timestampMs);
    uds_inbox_item_data_set_unread_count(item, st.unread);
    uds_inbox_item_data_set_total_count(item, qMax(st.total, qMax(st.unread, 1)));
    uds_inbox_item_data_set_context_state(item, contextStateFor(st.unread > 0));
    uds_inbox_item_data_set_notification_state(item, notify);

    int rc = uds_item_updated(m_udsHandle, item);
    if (rc != UDS_SUCCESS && allowAdd) rc = uds_item_added(m_udsHandle, item);
    uds_inbox_item_data_destroy(item);

    if (rc == UDS_SUCCESS) m_knownThreadIds.insert(threadId);
    return rc == UDS_SUCCESS;
}

// Second line under the "Zalo10" Hub account: who is signed in. init() and setAccountUnread() read the stored name.
void HubIntegration::setAccountLabel(const QString &name)
{
    QSettings settings("BerryLife", "Zalo10");
    settings.sync();
    const QString label = name.isEmpty() ? QString() : QString::fromLatin1("@") + name;
    if (settings.value("hubAccountLabel").toString() == label) return;
    settings.setValue("hubAccountLabel", label);
    settings.sync();
    if (!m_ready) return;
    const bool unread = m_accountUnread;   // push the account again with the new description
    m_accountUnread = !unread;
    setAccountUnread(unread);
}

void HubIntegration::retitleThread(const QString &threadId, const QString &title)
{
    if (threadId.isEmpty() || title.isEmpty()) return;
    m_threadItemState.remove(threadId);    // reload: the other process may have changed it
    if (!m_knownThreadIds.contains(threadId) || !ensureState(threadId)) return;
    ThreadItemState &st = m_threadItemState[threadId];
    if (st.title == title) return;
    st.title = title;
    saveState(threadId);
    publishState(threadId, false, false);
}

void HubIntegration::removeThreadItem(const QString &threadId)
{
    if (threadId.isEmpty()) return;

    if (m_ready) {
        QByteArray threadIdUtf8 = threadId.toUtf8();
        int rc = uds_item_removed(m_udsHandle, accountIdFor(threadId), const_cast<char*>(threadIdUtf8.constData()));
        if (rc != UDS_SUCCESS) {
            // The item may already be gone in Hub (account recreated at startup); still clear the saved state.
        }
    }
    clearAlert(threadId);
    forgetState(threadId);
    if (!anyUnread()) setAccountUnread(false);
}

void HubIntegration::noteOutgoing(const QString &threadId, const QString &preview, qint64 timestampMs)
{
    if (m_disabled || !m_ready || threadId.isEmpty() || isFeedId(threadId)) return;
    if (!ensureState(threadId)) return;   // no Hub item for this thread: nothing to update

    ThreadItemState &st = m_threadItemState[threadId];
    if (!preview.isEmpty()) st.preview = preview;
    st.timestampMs = timestampMs > 0 ? timestampMs : QDateTime::currentMSecsSinceEpoch();
    st.unread   = 0;       // answering a chat means it was read
    st.outState = 1;       // sent; delivered / read follow from the receipts
    m_unreadCounts[threadId] = 0;
    saveState(threadId);

    bool ok = publishState(threadId, false /* no banner or sound */, false /* never create the item */);
    qDebug() << "[Hub] our message is the last one:" << (ok ? "ok" : "no item in Hub");
    if (!anyUnread()) setAccountUnread(false);
}

void HubIntegration::advanceOutgoingState(const QString &threadId, int state)
{
    if (m_disabled || !m_ready || threadId.isEmpty() || isFeedId(threadId)) return;
    if (!ensureState(threadId)) return;

    ThreadItemState &st = m_threadItemState[threadId];
    if (st.outState < 0 || state <= st.outState) return;   // the last message is theirs, or no progress
    st.outState = state;
    saveState(threadId);

    bool ok = publishState(threadId, false, false);
    qDebug() << "[Hub] our last message is now state" << state << (ok ? "ok" : "no item in Hub");
}

QString HubIntegration::titleFor(const QString &threadId) const
{
    QSettings s("BerryLife", "Zalo10");
    s.beginGroup("hubItems");
    s.beginGroup(threadId);
    return s.value("title").toString();
}

bool HubIntegration::isGroupThread(const QString &threadId) const
{
    QMap<QString, ThreadItemState>::const_iterator it = m_threadItemState.find(threadId);
    if (it == m_threadItemState.end()) {
        QSettings s("BerryLife", "Zalo10");
        return s.value(QString("hubItems/%1/group").arg(threadId), false).toBool();
    }
    return it.value().isGroup;
}
