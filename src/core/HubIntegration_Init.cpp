#include "core/HubIntegration.hpp"

#include <bb/pim/unified/unified_data_source.h>

#include <QDebug>
#include <QByteArray>
#include <QLatin1String>
#include <QDir>
#include <QStringList>
#include <QSettings>
#include <QDateTime>
#include <bb/platform/Notification>
#include "core/HubIntegrationInternal.hpp"

void HubIntegration::dropConnection()
{
    if (m_udsHandle) {
        uds_context_t h = static_cast<uds_context_t>(m_udsHandle);
        uds_close(&h);
        m_udsHandle = 0;
    }
    m_ready = false;
    m_feedsReady = false;
    m_accountUnread = false;   // init() pushes the normal account icon again
}

// The account is always removed before it is added on startup; caching the asset path or updating in place
// did not fix the blank icon.

bool HubIntegration::init()
{
    if (m_disabled) return false;
    if (m_ready) return true;
    // Used to be one-shot: a single failure (UDS not up yet right after boot, Hub restarted) left this process
    // without a Hub until the next reboot. Retry, at most every 15 s.
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (m_initAttempted && nowMs - m_lastInitAttemptMs < 15000) return false;
    m_initAttempted = true;
    m_lastInitAttemptMs = nowMs;
    dropConnection();   // a handle left over from a failed attempt

    uds_context_t handle = 0;
    int rc = uds_init(&handle, false );
    if (rc != UDS_SUCCESS || !handle) {
        qWarning() << "[Hub] init failed, rc=" << rc << "(using plain notifications)";
        return false;
    }
    m_udsHandle = handle;

    QString assetPath = publicAssetPath();

    rc = uds_register_client(m_udsHandle, HUB_SERVICE_URL, "" ,
                              assetPath.toUtf8().constData());
    if (rc != UDS_SUCCESS) {
        qWarning() << "[Hub] register client failed, rc=" << rc;
        uds_context_t h = static_cast<uds_context_t>(m_udsHandle);
        uds_close(&h);
        m_udsHandle = 0;
        return false;
    }

    int regStatus = uds_get_service_status(m_udsHandle);
    int serviceId = uds_get_service_id(m_udsHandle);
    qDebug() << "[Hub] service status=" << regStatus << "serviceId=" << serviceId << "target=" << HUB_SERVICE_TARGET;
    // Compare serviceId/status across runs: if register_client always returns NEW with a changing
    // serviceId, Hub treats every build as a new service (see ACCOUNT_ID in the header).

    // Keep the 72x72 icons: the 81x81 recommended in the UDS header looked off-size on device.

    // Hub keeps its own database across an uninstall: the account, its categories and its items stay behind, and
    // so does the service registration. A reinstall therefore met one of two states and got a different log each
    // time: "account update rc=0" (the old account was still there, so it was reused with its stale items, icon
    // and categories) or "rc=501" (it was gone, so it was added). That is why a reinstall was sometimes clean
    // and sometimes not. A clean start is now forced when it matters:
    //  - fresh install: the schema marker below lives in the app's settings, which an uninstall deletes;
    //  - the registration is NEW: Hub dropped its data (OS update, restore), nothing of ours exists any more.
    // In both cases every Zalo10 account id ever used is removed (that drops its categories and items too, even
    // the ones whose ids were changed in older builds) and the account is added from scratch. An upgrade (marker
    // missing, but saved item state present) is NOT wiped: that would delete the user's Hub items.
    bool freshInstall = false;
    {
        QSettings marker("BerryLife", "Zalo10");
        marker.sync();
        const bool hasItemState = marker.childGroups().contains(QLatin1String("hubItems"));
        freshInstall = (marker.value("hubSchema", 0).toInt() != HUB_SCHEMA) && !hasItemState;
    }
    const bool wipe = freshInstall || regStatus == HUB_REGISTRATION_NEW;

    int oldRemoved = 0, oldNotRemoved = 0;
    const long long lastOldId = wipe ? ACCOUNT_ID : ACCOUNT_ID - 1;   // a wipe also removes the current id
    for (long long oldId = 424242001LL; oldId <= lastOldId; ++oldId) {
        // 505 = timeout: ask again. Any other failure = the account does not exist (nothing to remove).
        for (int attempt = 0; attempt < 3; ++attempt) {
            const int removeRc = uds_account_removed(m_udsHandle, oldId);
            if (removeRc == UDS_SUCCESS) { ++oldRemoved; break; }
            if (removeRc != HUB_ERROR_TIMEOUT) { ++oldNotRemoved; break; }
        }
    }
    qDebug() << "[Hub] clean start=" << wipe << "(fresh install=" << freshInstall << "registration=" << regStatus
             << ") old accounts removed=" << oldRemoved << "not removable=" << oldNotRemoved;
    if (wipe) {
        // Banners and inbox entries a previous install left behind belong to items that no longer exist.
        bb::platform::Notification leftovers;
        leftovers.clearEffectsForAll();
        leftovers.deleteAllFromInbox();
        QSettings stale("BerryLife", "Zalo10");
        stale.remove("hubItems");   // the items it describes were just deleted from the Hub
        stale.sync();
    }

    uds_account_data_t *account = uds_account_data_create();
    uds_account_data_set_id(account, ACCOUNT_ID);
    uds_account_data_set_name(account, "Zalo10");
    QSettings labelStore("BerryLife", "Zalo10");
    labelStore.sync();
    const QByteArray label = labelStore.value("hubAccountLabel").toString().toUtf8();
    uds_account_data_set_description(account, label.constData());
    uds_account_data_set_icon(account, HUB_ICON_FILE);
    uds_account_data_set_target_name(account, HUB_INVOKE_TARGET);   // per the setup note at the top: the invoke-target id
    uds_account_data_set_supports_compose(account, false);
    // Tried UDS_ACCOUNT_TYPE_TEXT_MESSAGE: it did not fix tapping and changed the Hub sort order,
    // so IM is kept.
    uds_account_data_set_type(account, UDS_ACCOUNT_TYPE_IM);

    bool accountCreated = false;
    if (wipe) {
        // Nothing exists now: add. (Update first would "succeed" on nothing and leave no account.)
        for (int attempt = 0; attempt < 3; ++attempt) {
            rc = uds_account_added(m_udsHandle, account);
            qDebug() << "[Hub] account add rc=" << rc << "attempt" << attempt + 1;
            if (rc != HUB_ERROR_TIMEOUT) break;
        }
        if (rc == UDS_SUCCESS) accountCreated = true;
        else {
            rc = uds_account_updated(m_udsHandle, account);   // it somehow still exists: keep it rather than lose the tab
            qDebug() << "[Hub] account update rc=" << rc << "(add failed)";
        }
    } else {
        // Update the existing account and never delete it because the update failed: deleting wipes the alert
        // settings and every item. Order: update, add, and only after repeated failures remove + add.
        rc = uds_account_updated(m_udsHandle, account);
        qDebug() << "[Hub] account update rc=" << rc;
        if (rc != UDS_SUCCESS) {
            rc = uds_account_added(m_udsHandle, account);
            qDebug() << "[Hub] account add rc=" << rc;
            if (rc == UDS_SUCCESS) accountCreated = true;
        }
        if (rc != UDS_SUCCESS && ++m_initFailures >= 3) {
            int removeRc = uds_account_removed(m_udsHandle, ACCOUNT_ID);
            rc = uds_account_added(m_udsHandle, account);
            qDebug() << "[Hub] account re-created after" << m_initFailures << "failures, remove rc=" << removeRc << "add rc=" << rc;
            if (rc == UDS_SUCCESS) accountCreated = true;
        }
    }
    uds_account_data_destroy(account);

    if (rc != UDS_SUCCESS) {
        qWarning() << "[Hub] account setup failed, rc=" << rc << "(will retry)";
        dropConnection();
        return false;
    }
    m_initFailures = 0;
    {
        // Written only now that the account exists: a failed clean start is repeated on the next attempt.
        QSettings marker("BerryLife", "Zalo10");
        if (marker.value("hubSchema", 0).toInt() != HUB_SCHEMA) { marker.setValue("hubSchema", HUB_SCHEMA); marker.sync(); }
    }

    qDebug() << "[Hub] account registered";
    m_ready = true;

    // Only a newly created account starts without items: its saved item state is dropped so a stale "unread"
    // cannot keep the unread icon. After a plain update the items still exist, so their state is kept.
    if (accountCreated) {
        QSettings stale("BerryLife", "Zalo10");
        stale.remove("hubItems");
    } else if (anyUnread()) {
        setAccountUnread(true);   // init() just pushed the normal icon; unread items from an earlier run still exist
    }

    // uds_category_added() must run after account_added() and before any uds_item_added() that
    // uses this category_id.
    {
        uds_category_data_t *category = uds_category_data_create();
        uds_category_data_set_id(category, HUB_CATEGORY_ID);
        uds_category_data_set_account_id(category, ACCOUNT_ID);
        uds_category_data_set_name(category, "Zalo10");
        int categoryRc = uds_category_added(m_udsHandle, category);
        if (categoryRc != UDS_SUCCESS) categoryRc = uds_category_updated(m_udsHandle, category);
        qDebug() << "[Hub] category 1 rc=" << categoryRc;
        uds_category_data_destroy(category);
    }

    // "Reply" item context action (long-press), registered once per account; mime type, placement and target
    // follow HubIntegrationInternal.hpp. "Open in Zalo10" is omitted: a short tap opens the chat.
    int replyRc = registerItemAction(m_udsHandle, ACCOUNT_ID, ACTION_REPLY, HUB_REPLY_TARGET,
                                     HUB_ICON_REPLY_FILE, "Reply",
                                     HUB_CONTEXT_STATE_READ | HUB_CONTEXT_STATE_UNREAD, UDS_PLACEMENT_DEFAULT);
    qDebug() << "[Hub] reply card action rc=" << replyRc;

    registerItemAction(m_udsHandle, ACCOUNT_ID, ACTION_MARK_READ, HUB_SERVICE_TARGET,
                       HUB_ICON_MARK_OPENED_FILE, "Mark Read",
                       HUB_CONTEXT_STATE_UNREAD, UDS_PLACEMENT_DEFAULT);
    registerItemAction(m_udsHandle, ACCOUNT_ID, ACTION_MARK_UNREAD, HUB_SERVICE_TARGET,
                       HUB_ICON_MARK_UNOPENED_FILE, "Mark Unread",
                       HUB_CONTEXT_STATE_READ, UDS_PLACEMENT_DEFAULT);

    // Never fatal: a problem here must not take the chat account down with it.
    initFeedsAccount();

    return true;
}

// Feed notifications live in the same Hub account as chats, in their own category. The item
// context actions registered for the account (Reply, Mark Read/Unread) apply to them too.
bool HubIntegration::initFeedsAccount()
{
    if (m_feedsReady) return true;
    if (!m_udsHandle) return false;

    uds_category_data_t *category = uds_category_data_create();
    uds_category_data_set_id(category, HUB_CATEGORY_FEEDS_ID);
    uds_category_data_set_account_id(category, ACCOUNT_ID);
    uds_category_data_set_name(category, "Zalo10 Feeds");
    int rc = uds_category_added(m_udsHandle, category);
    if (rc != UDS_SUCCESS) rc = uds_category_updated(m_udsHandle, category);
    uds_category_data_destroy(category);
    qDebug() << "[Hub] feeds category rc=" << rc;
    if (rc != UDS_SUCCESS) qWarning() << "[Hub] feeds category failed, rc=" << rc;

    m_feedsReady = true;
    return true;
}
