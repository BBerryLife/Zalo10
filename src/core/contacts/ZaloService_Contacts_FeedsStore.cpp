#include "core/contacts/FeedsCommon.hpp"
#include "core/HubIntegration.hpp"

using namespace feeds;

QVariantList ZaloService::getFeedEvents(int limit)
{
    QVariantList out;
    if (!m_db) return out;
    feedsEnsureTables();
    if (limit <= 0 || limit > FEED_MAX_EVENTS) limit = FEED_MAX_EVENTS;

    sqlite3_stmt *st = 0;
    if (sqlite3_prepare_v2(m_db,
            "SELECT e.id, e.uid, e.name, e.kind, e.oldValue, e.newValue, e.ts, e.seen, s.avatarUrl "
            "FROM feed_events e LEFT JOIN contact_snapshot s ON s.uid=e.uid "
            "ORDER BY e.id DESC LIMIT ?", -1, &st, 0) != SQLITE_OK) return out;
    sqlite3_bind_int(st, 1, limit);
    while (sqlite3_step(st) == SQLITE_ROW) {
        QVariantMap m;
        m["id"]       = QString::number(sqlite3_column_int64(st, 0));
        m["uid"]      = colText(st, 1);
        m["name"]     = colText(st, 2);
        m["kind"]     = colText(st, 3);
        m["oldValue"] = colText(st, 4);
        m["newValue"] = colText(st, 5);
        m["ts"]       = QString::number(sqlite3_column_int64(st, 6));
        m["seen"]     = sqlite3_column_int(st, 7) != 0;
        m["avatar"]   = colText(st, 8);
        // A profile-picture event carries the picture of that moment; the stored link may be newer.
        if (m["kind"].toString() == "avatar") m["avatar"] = m["newValue"];
        out.append(m);
    }
    sqlite3_finalize(st);
    return out;
}

int ZaloService::unseenFeedCount()
{
    if (!m_db) return 0;
    feedsEnsureTables();
    int n = 0;
    sqlite3_stmt *st = 0;
    if (sqlite3_prepare_v2(m_db, "SELECT COUNT(*) FROM feed_events WHERE seen=0", -1, &st, 0) == SQLITE_OK) {
        if (sqlite3_step(st) == SQLITE_ROW) n = sqlite3_column_int(st, 0);
        sqlite3_finalize(st);
    }
    return n;
}

void ZaloService::markFeedsSeen()
{
    if (m_db) {
        feedsEnsureTables();
        sqlite3_exec(m_db, "UPDATE feed_events SET seen=1 WHERE seen=0;", 0, 0, 0);
    }
    if (m_hub) m_hub->markThreadRead(QString::fromLatin1(HubIntegration::FEED_ITEM_ID));
    emit feedEventsChanged(0);
}

void ZaloService::clearFeedEvents()
{
    if (m_db) {
        feedsEnsureTables();
        sqlite3_exec(m_db, "DELETE FROM feed_events;", 0, 0, 0);
    }
    if (m_hub) m_hub->removeThreadItem(QString::fromLatin1(HubIntegration::FEED_ITEM_ID));
    emit feedEventsChanged(0);
}

bool ZaloService::hubSheetEnabled() const
{
    QSettings s("BerryLife", "Zalo10");
    return s.value("hubChatSheet", true).toBool();
}

void ZaloService::setHubSheetEnabled(bool enabled)
{
    QSettings s("BerryLife", "Zalo10");
    s.setValue("hubChatSheet", enabled);
}

bool ZaloService::feedsNotifyEnabled() const
{
    QSettings s("BerryLife", "Zalo10");
    return s.value("feedsNotify", true).toBool();
}

void ZaloService::setFeedsNotifyEnabled(bool enabled)
{
    QSettings s("BerryLife", "Zalo10");
    s.setValue("feedsNotify", enabled);
    if (!enabled && m_hub) m_hub->removeThreadItem(QString::fromLatin1(HubIntegration::FEED_ITEM_ID));
}

void ZaloService::setFeedsViewing(bool viewing)
{
    m_feedsViewing = viewing;
    if (viewing) markFeedsSeen();
}
