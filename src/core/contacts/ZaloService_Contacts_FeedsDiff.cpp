#include "core/contacts/FeedsCommon.hpp"
#include "core/HubIntegration.hpp"

using namespace feeds;

// Compares each profile with its snapshot row and stores the new values. Returns how many events
// were added. A missing profile only refreshes checkedAt.
int ZaloService::feedsApplyProfiles(const QStringList &uids, const QMap<QString, QVariantMap> &profiles, bool force)
{
    if (!m_db || uids.isEmpty()) return 0;
    feedsEnsureTables();
    const qint64 now = QDateTime::currentMSecsSinceEpoch();

    sqlite3_stmt *sel = 0, *upd = 0, *touch = 0, *ins = 0, *dup = 0;
    bool ok =
        sqlite3_prepare_v2(m_db,
            "SELECT name, avatarKey, coverKey, bio, dob, checkedAt, hasProfile, avatarUrl, coverUrl, lastUpdate "
            "FROM contact_snapshot WHERE uid=?", -1, &sel, 0) == SQLITE_OK
        && sqlite3_prepare_v2(m_db,
            "UPDATE contact_snapshot SET name=?, avatarUrl=?, avatarKey=?, coverUrl=?, coverKey=?, "
            "bio=?, dob=?, checkedAt=?, lastUpdate=?, hasProfile=1 WHERE uid=?", -1, &upd, 0) == SQLITE_OK
        && sqlite3_prepare_v2(m_db,
            "UPDATE contact_snapshot SET checkedAt=? WHERE uid=?", -1, &touch, 0) == SQLITE_OK
        && sqlite3_prepare_v2(m_db,
            "INSERT INTO feed_events (uid, name, kind, oldValue, newValue, ts, seen) "
            "VALUES (?,?,?,?,?,?,0)", -1, &ins, 0) == SQLITE_OK
        && sqlite3_prepare_v2(m_db,
            "SELECT 1 FROM feed_events WHERE uid=? AND kind=? AND newValue=? AND ts>? LIMIT 1",
            -1, &dup, 0) == SQLITE_OK;
    if (!ok) {
        if (sel)   sqlite3_finalize(sel);
        if (upd)   sqlite3_finalize(upd);
        if (touch) sqlite3_finalize(touch);
        if (ins)   sqlite3_finalize(ins);
        if (dup)   sqlite3_finalize(dup);
        return 0;
    }

    QList<FeedEvent> events;
    sqlite3_exec(m_db, "BEGIN", 0, 0, 0);

    for (int i = 0; i < uids.size(); ++i) {
        const QString uid = uids[i];

        bindText(sel, 1, uid);
        if (sqlite3_step(sel) != SQLITE_ROW) { sqlite3_reset(sel); continue; }   // not a contact (any more)
        QString name0       = colText(sel, 0);
        bool    avatarKnown = colKnown(sel, 1);
        QString avatarKey0  = colText(sel, 1);
        bool    coverKnown  = colKnown(sel, 2);
        QString coverKey0   = colText(sel, 2);
        bool    bioKnown    = colKnown(sel, 3);
        QString bio0        = colText(sel, 3);
        bool    dobKnown    = colKnown(sel, 4);
        QString dob0        = colText(sel, 4);
        qint64  checkedAt   = sqlite3_column_int64(sel, 5);
        bool    hasProfile  = sqlite3_column_int(sel, 6) != 0;
        QString avatarUrl0  = colText(sel, 7);
        QString coverUrl0   = colText(sel, 8);
        qint64  lastUpdate0 = sqlite3_column_int64(sel, 9);
        sqlite3_reset(sel);

        if (!force && checkedAt > 0 && now - checkedAt < FEED_RECHECK_MS) continue;

        QMap<QString, QVariantMap>::const_iterator pit = profiles.constFind(uid);
        if (pit == profiles.constEnd()) {
            sqlite3_bind_int64(touch, 1, now);
            bindText(touch, 2, uid);
            sqlite3_step(touch);
            sqlite3_reset(touch);
            continue;
        }
        const QVariantMap &p = pit.value();

        QString name = p.value("displayName").toString();
        if (name.isEmpty()) name = p.value("zaloName").toString();
        if (name.isEmpty()) name = name0;

        // Each field is only taken from the reply when it is there; otherwise the old value stays.
        bool    nAvatarKnown = avatarKnown;
        QString nAvatarUrl   = avatarUrl0;
        QString nAvatarKey   = avatarKey0;
        if (p.contains("avatar") && !p.value("avatar").toString().isEmpty()) {
            nAvatarUrl   = p.value("avatar").toString();
            nAvatarKey   = urlKey(nAvatarUrl);
            nAvatarKnown = true;
        }
        bool    nCoverKnown = coverKnown;
        QString nCoverUrl   = coverUrl0;
        QString nCoverKey   = coverKey0;
        if (p.contains("cover") || p.contains("bgavatar")) {
            QString c = p.value("cover").toString();
            if (c.isEmpty()) c = p.value("bgavatar").toString();
            // A cover that disappears is not reported; only a new/changed one is.
            if (!c.isEmpty() || !coverKnown) {
                nCoverUrl   = c;
                nCoverKey   = urlKey(c);
                nCoverKnown = true;
            }
        }
        bool    nBioKnown = bioKnown;
        QString nBio      = bio0;
        if (p.contains("status")) {
            nBio = p.value("status").toString().trimmed();
            if (nBio.size() > 500) nBio = nBio.left(500);
            nBioKnown = true;
        }
        bool    nDobKnown = dobKnown;
        QString nDob      = dob0;
        if (p.contains("sdob")) {
            QString d = p.value("sdob").toString().trimmed();
            // A birthday that gets hidden is not reported.
            if (!d.isEmpty() || !dobKnown) { nDob = d; nDobKnown = true; }
        }

        qint64 nLastUpdate = p.value("lastUpdateTime").toLongLong();
        if (nLastUpdate <= 0) nLastUpdate = lastUpdate0;

        if (hasProfile) {
            const bool bumped = (lastUpdate0 > 0 && nLastUpdate > lastUpdate0);
            const bool avatarPath = avatarKnown && nAvatarKnown && !avatarKey0.isEmpty() && nAvatarKey != avatarKey0;
            const bool avatarFull = nAvatarKnown && !avatarUrl0.isEmpty() && nAvatarUrl != avatarUrl0;
            const bool coverPath  = coverKnown && nCoverKnown && !nCoverKey.isEmpty() && nCoverKey != coverKey0;
            const bool bioDiff    = bioKnown && nBioKnown && nBio != bio0;
            const bool dobDiff    = dobKnown && nDobKnown && !nDob.isEmpty() && nDob != dob0;

            // The picture's link may keep its path and change only a trailing part, so the path
            // compare can miss it. When Zalo says the profile was updated (lastUpdateTime went up)
            // and nothing else explains it, a different full link counts as a new picture.
            const bool avatarChanged = avatarPath
                || (bumped && avatarFull && !coverPath && !bioDiff && !dobDiff);

            if (bumped)
                qDebug() << "[Feeds] profile updated by Zalo:" << "avatarPath" << avatarPath
                         << "avatarFullLink" << avatarFull << "cover" << coverPath
                         << "bio" << bioDiff << "dob" << dobDiff;

            FeedEvent e;
            e.uid = uid; e.name = name;
            if (avatarChanged) {
                e.kind = "avatar"; e.oldValue = avatarUrl0; e.newValue = nAvatarUrl;
                events.append(e);
            }
            if (coverPath) {
                e.kind = "cover"; e.oldValue = coverUrl0; e.newValue = nCoverUrl;
                events.append(e);
            }
            if (bioDiff) {
                e.kind = "bio"; e.oldValue = bio0; e.newValue = nBio;
                events.append(e);
            }
            if (dobDiff) {
                e.kind = "dob"; e.oldValue = dob0; e.newValue = nDob;
                events.append(e);
            }
        }

        bindText(upd, 1, name);
        bindText(upd, 2, nAvatarUrl);
        bindMaybe(upd, 3, nAvatarKnown, nAvatarKey);
        bindText(upd, 4, nCoverUrl);
        bindMaybe(upd, 5, nCoverKnown, nCoverKey);
        bindMaybe(upd, 6, nBioKnown, nBio);
        bindMaybe(upd, 7, nDobKnown, nDob);
        sqlite3_bind_int64(upd, 8, now);
        sqlite3_bind_int64(upd, 9, nLastUpdate);
        bindText(upd, 10, uid);
        int urc = sqlite3_step(upd);
        if (urc != SQLITE_DONE)
            qWarning() << "[Feeds] snapshot write failed:" << urc << sqlite3_errmsg(m_db);
        sqlite3_reset(upd);
    }

    // If most of a batch "changed avatar" at once, the CDN link format changed, not the pictures.
    int avatarEvents = 0;
    for (int i = 0; i < events.size(); ++i) if (events[i].kind == "avatar") ++avatarEvents;
    if (avatarEvents >= 8 && avatarEvents * 10 >= uids.size() * 6) {
        qWarning() << "[Feeds] ignoring" << avatarEvents << "avatar changes in one batch (link format change?)";
        QList<FeedEvent> kept;
        for (int i = 0; i < events.size(); ++i) if (events[i].kind != "avatar") kept.append(events[i]);
        events = kept;
    }

    int added = 0;
    QList<FeedEvent> addedEvents;
    for (int i = 0; i < events.size(); ++i) {
        const FeedEvent &e = events[i];
        bindText(dup, 1, e.uid); bindText(dup, 2, e.kind); bindText(dup, 3, e.newValue);
        sqlite3_bind_int64(dup, 4, now - 10 * 60 * 1000);   // same change seen twice within minutes
        bool exists = (sqlite3_step(dup) == SQLITE_ROW);
        sqlite3_reset(dup);
        if (exists) continue;
        bindText(ins, 1, e.uid); bindText(ins, 2, e.name); bindText(ins, 3, e.kind);
        bindText(ins, 4, e.oldValue); bindText(ins, 5, e.newValue);
        sqlite3_bind_int64(ins, 6, now);
        sqlite3_step(ins);
        sqlite3_reset(ins);
        addedEvents.append(e);
        ++added;
    }
    if (added > 0) {
        char sql[160];
        qsnprintf(sql, sizeof(sql),
                  "DELETE FROM feed_events WHERE id NOT IN (SELECT id FROM feed_events ORDER BY id DESC LIMIT %d);",
                  FEED_MAX_EVENTS);
        sqlite3_exec(m_db, sql, 0, 0, 0);
    }
    sqlite3_exec(m_db, "COMMIT", 0, 0, 0);

    sqlite3_finalize(sel);
    sqlite3_finalize(upd);
    sqlite3_finalize(touch);
    sqlite3_finalize(ins);
    sqlite3_finalize(dup);

    if (added == 0) return 0;

    // The feed shows the new picture, so the Chats and Contacts lists must show it too: re-download
    // it now. avatarReady(uid, newPath) then updates every row of that person.
    for (int i = 0; i < addedEvents.size(); ++i) {
        if (addedEvents[i].kind == "avatar" && !addedEvents[i].newValue.isEmpty())
            refreshAvatar(addedEvents[i].uid, addedEvents[i].newValue);
    }

    if (m_feedsViewing) {
        markFeedsSeen();
        return added;
    }

    QStringList distinct;
    for (int i = 0; i < addedEvents.size(); ++i)
        if (!distinct.contains(addedEvents[i].uid)) distinct << addedEvents[i].uid;
    const FeedEvent &first = addedEvents[0];
    QString who = first.name.isEmpty() ? QString("A contact") : first.name;
    QString preview;
    if (distinct.size() == 1) {
        preview = (addedEvents.size() == 1)
            ? who + " " + kindPhrase(first.kind)
            : who + " updated their profile";
    } else {
        int others = distinct.size() - 1;
        preview = who + " and " + QString::number(others)
                + (others == 1 ? " other updated their profiles" : " others updated their profiles");
    }

    emit feedEventsChanged(unseenFeedCount());
    if (m_hub && feedsEnabled() && feedsNotifyEnabled()) m_hub->upsertFeedItem(preview, now, added);
    return added;
}
