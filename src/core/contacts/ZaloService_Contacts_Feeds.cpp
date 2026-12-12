#include "core/contacts/FeedsCommon.hpp"
#include "core/HubIntegration.hpp"
#include <QSettings>

// Feeds: Zalo has no timeline call, so the feed is built locally. Each contact keeps a snapshot row (avatar,
// cover, bio, birthday); a slow background scan compares fresh profiles with it, and a difference becomes a
// feed event plus one "Zalo10 Feeds" Hub notification. Rate limits only slow the scan down.

using namespace feeds;

void ZaloService::feedsEnsureTables()
{
    if (!m_db) return;
    if (!m_feedTablesReady) {
        sqlite3_exec(m_db,
            "CREATE TABLE IF NOT EXISTS contact_snapshot ("
            "  uid        TEXT PRIMARY KEY,"
            "  name       TEXT,"
            "  avatarUrl  TEXT,"
            "  avatarKey  TEXT,"
            "  coverUrl   TEXT,"
            "  coverKey   TEXT,"
            "  bio        TEXT,"
            "  dob        TEXT,"
            "  checkedAt  INTEGER DEFAULT 0,"
            "  hasProfile INTEGER DEFAULT 0"
            ");", 0, 0, 0);
        sqlite3_exec(m_db,
            "CREATE TABLE IF NOT EXISTS feed_events ("
            "  id       INTEGER PRIMARY KEY AUTOINCREMENT,"
            "  uid      TEXT NOT NULL,"
            "  name     TEXT,"
            "  kind     TEXT NOT NULL,"
            "  oldValue TEXT,"
            "  newValue TEXT,"
            "  ts       INTEGER DEFAULT 0,"
            "  seen     INTEGER DEFAULT 0"
            ");", 0, 0, 0);
        sqlite3_exec(m_db, "CREATE INDEX IF NOT EXISTS idx_feed_seen ON feed_events(seen);", 0, 0, 0);
        // Added later: Zalo's own "profile last updated" time. Fails harmlessly when it already exists.
        sqlite3_exec(m_db, "ALTER TABLE contact_snapshot ADD COLUMN lastUpdate INTEGER DEFAULT 0;", 0, 0, 0);
        sqlite3_exec(m_db,
            "CREATE TABLE IF NOT EXISTS feeds_meta (k TEXT PRIMARY KEY, v TEXT);", 0, 0, 0);
        sqlite3_exec(m_db,
            "CREATE TABLE IF NOT EXISTS group_cache ("
            "  groupId TEXT PRIMARY KEY,"
            "  name    TEXT,"
            "  avatar  TEXT"
            ");", 0, 0, 0);
        m_feedTablesReady = true;
    }

    // Stored data belongs to one account: drop it when a different account logs in.
    if (m_uid.isEmpty() || property("feedsUidChecked").toString() == m_uid) return;
    QString stored;
    bool have = false;
    sqlite3_stmt *st = 0;
    if (sqlite3_prepare_v2(m_db, "SELECT v FROM feeds_meta WHERE k='uid'", -1, &st, 0) == SQLITE_OK) {
        if (sqlite3_step(st) == SQLITE_ROW) { stored = colText(st, 0); have = true; }
        sqlite3_finalize(st);
    }
    if (have && stored != m_uid) {
        sqlite3_exec(m_db, "DELETE FROM contact_snapshot;", 0, 0, 0);
        sqlite3_exec(m_db, "DELETE FROM feed_events;", 0, 0, 0);
        sqlite3_exec(m_db, "DELETE FROM group_cache;", 0, 0, 0);
    }
    if (!have || stored != m_uid) {
        sqlite3_stmt *w = 0;
        if (sqlite3_prepare_v2(m_db,
                "INSERT OR REPLACE INTO feeds_meta (k, v) VALUES ('uid', ?)", -1, &w, 0) == SQLITE_OK) {
            bindText(w, 1, m_uid);
            sqlite3_step(w);
            sqlite3_finalize(w);
        }
    }
    setProperty("feedsUidChecked", m_uid);
}

// Called with the full friend list after every getfriends. Only keeps the roster up to date
// (new friends get an empty snapshot, name/avatar refreshed for display); changes are detected by
// the profile scan, always from the same source, so two sources can't disagree.
void ZaloService::feedsOnFriends(const QVariantList &threads, bool complete)
{
    if (!feedsEnabled() || !m_db || threads.isEmpty()) return;
    feedsEnsureTables();

    sqlite3_stmt *ins = 0, *upd = 0;
    if (sqlite3_prepare_v2(m_db,
            "INSERT OR IGNORE INTO contact_snapshot (uid, name, avatarUrl) VALUES (?,?,?)",
            -1, &ins, 0) != SQLITE_OK) return;
    if (sqlite3_prepare_v2(m_db,
            "UPDATE contact_snapshot SET name=?, "
            "avatarUrl=CASE WHEN hasProfile=1 THEN avatarUrl ELSE ? END WHERE uid=?", -1, &upd, 0) != SQLITE_OK) {
        sqlite3_finalize(ins);
        return;
    }

    QSet<QString> current;
    sqlite3_exec(m_db, "BEGIN", 0, 0, 0);
    for (int i = 0; i < threads.size(); ++i) {
        QVariantMap t = threads[i].toMap();
        QString uid = t.value("threadId").toString();
        if (uid.isEmpty()) continue;
        QString name = t.value("name").toString();
        QString avatar = t.value("avatar").toString();
        current.insert(uid);

        bindText(ins, 1, uid); bindText(ins, 2, name); bindText(ins, 3, avatar);
        sqlite3_step(ins);
        sqlite3_reset(ins);

        bindText(upd, 1, name); bindText(upd, 2, avatar); bindText(upd, 3, uid);
        sqlite3_step(upd);
        sqlite3_reset(upd);
    }
    sqlite3_finalize(ins);
    sqlite3_finalize(upd);

    if (complete) {
        QStringList gone;
        sqlite3_stmt *all = 0;
        if (sqlite3_prepare_v2(m_db, "SELECT uid FROM contact_snapshot", -1, &all, 0) == SQLITE_OK) {
            while (sqlite3_step(all) == SQLITE_ROW) {
                QString uid = colText(all, 0);
                if (!current.contains(uid)) gone << uid;
            }
            sqlite3_finalize(all);
        }
        sqlite3_stmt *del = 0;
        if (!gone.isEmpty() && sqlite3_prepare_v2(m_db,
                "DELETE FROM contact_snapshot WHERE uid=?", -1, &del, 0) == SQLITE_OK) {
            for (int i = 0; i < gone.size(); ++i) {
                bindText(del, 1, gone[i]);
                sqlite3_step(del);
                sqlite3_reset(del);
            }
            sqlite3_finalize(del);
        }
    }
    sqlite3_exec(m_db, "COMMIT", 0, 0, 0);
}

void ZaloService::startFeedsWatch()
{
    if (m_feedWatching || !feedsEnabled()) return;
    m_feedWatching = true;
    m_feedStartAt = QDateTime::currentMSecsSinceEpoch() + FEED_START_DELAY_MS;
    m_feedTimer->start(m_feedTickMs);
    qDebug() << "[Feeds] watching contacts, batch" << m_feedBatch << "every" << m_feedTickMs << "ms";
}

bool ZaloService::feedsEnabled()
{
    QSettings s("BerryLife", "Zalo10");
    return s.value("feedsEnabled", true).toBool();
}

void ZaloService::setFeedsEnabled(bool enabled)
{
    if (enabled) {
        if (!m_uid.isEmpty()) startFeedsWatch();
        return;
    }
    m_feedWatching = false;
    m_feedTimer->stop();
    m_feedQueue.clear();
    if (m_hub) m_hub->removeThreadItem(QString::fromLatin1(HubIntegration::FEED_ITEM_ID));
}

// Queue order: people you chat with most recently first, then everybody else, least recently
// checked first (never checked = 0 sorts first, which is how the first baseline is built).
void ZaloService::feedsBuildQueue()
{
    m_feedQueue.clear();
    if (!m_db) return;

    QSet<QString> known;
    QStringList byAge;
    sqlite3_stmt *st = 0;
    if (sqlite3_prepare_v2(m_db, "SELECT uid FROM contact_snapshot ORDER BY checkedAt ASC", -1, &st, 0) == SQLITE_OK) {
        while (sqlite3_step(st) == SQLITE_ROW) {
            QString uid = colText(st, 0);
            known.insert(uid);
            byAge << uid;
        }
        sqlite3_finalize(st);
    }

    QSet<QString> used;
    if (sqlite3_prepare_v2(m_db,
            "SELECT threadId FROM messages WHERE isGroup=0 GROUP BY threadId "
            "ORDER BY MAX(CAST(ts AS INTEGER)) DESC LIMIT ?", -1, &st, 0) == SQLITE_OK) {
        sqlite3_bind_int(st, 1, FEED_PRIORITY_CHATS);
        while (sqlite3_step(st) == SQLITE_ROW) {
            QString uid = colText(st, 0);
            if (known.contains(uid) && !used.contains(uid)) {
                m_feedQueue << uid;
                used.insert(uid);
            }
        }
        sqlite3_finalize(st);
    }
    for (int i = 0; i < byAge.size(); ++i)
        if (!used.contains(byAge[i])) m_feedQueue << byAge[i];
}

void ZaloService::feedsBackoff(bool rateLimited)
{
    m_feedOkStreak = 0;
    if (m_feedBackoffStep < 5) m_feedBackoffStep++;
    qint64 ms = 60000LL << m_feedBackoffStep;          // 2, 4, 8, 16, 32 minutes
    if (ms > 3600000LL) ms = 3600000LL;
    m_feedBackoffUntil = QDateTime::currentMSecsSinceEpoch() + ms;
    if (rateLimited) {
        // "Limit it down": smaller batches, slower ticks.
        if (m_feedBatch > FEED_BATCH_MIN) m_feedBatch = qMax(FEED_BATCH_MIN, m_feedBatch / 2);
        m_feedTickMs = qMin(FEED_TICK_MS_MAX, m_feedTickMs * 2);
        m_feedTimer->setInterval(m_feedTickMs);
    }
    qWarning() << "[Feeds] backing off for" << ms / 1000 << "s, batch" << m_feedBatch
               << "tick" << m_feedTickMs << "ms, rateLimited=" << rateLimited;
}

void ZaloService::onFeedScanTick()
{
    if (!m_loggedIn || !m_db || m_feedBusy || m_secretKey.isEmpty()) return;
    qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (now < m_feedStartAt || now < m_feedBackoffUntil) return;

    feedsEnsureTables();
    if (m_feedQueue.isEmpty()) {
        if (m_feedCycleStart > 0 && now - m_feedCycleStart < FEED_CYCLE_MS) return;
        feedsBuildQueue();
        m_feedCycleStart = now;
        if (m_feedQueue.isEmpty()) return;
    }

    QStringList batch;
    while (batch.size() < m_feedBatch && !m_feedQueue.isEmpty())
        batch << m_feedQueue.takeFirst();

    QVariantList verMap;
    for (int i = 0; i < batch.size(); ++i) verMap.append(batch[i] + "_0");
    QVariantMap p;
    p["phonebook_version"]   = 0;
    p["friend_pversion_map"] = verMap;
    p["avatar_size"]         = 120;
    p["language"]            = "vi";
    p["show_online_status"]  = 1;

    QNetworkReply *reply = sendProfileApi("/api/social/friend/getprofiles/v2", true, p);
    reply->setProperty("feedUids", batch);
    m_feedReply = reply;
    m_feedBusy = true;
    connect(reply, SIGNAL(finished()), this, SLOT(onFeedProfilesDone()));
    m_feedWatchdog->start(30000);
}

void ZaloService::onFeedRequestTimeout()
{
    if (m_feedReply && m_feedReply->isRunning()) m_feedReply->abort();
}

void ZaloService::onFeedProfilesDone()
{
    QNetworkReply *reply = qobject_cast<QNetworkReply*>(sender());
    if (!reply) return;
    m_feedWatchdog->stop();
    m_feedReply = 0;
    m_feedBusy = false;
    QStringList uids = reply->property("feedUids").toStringList();
    QByteArray raw = reply->readAll();
    reply->deleteLater();

    // 429 comes back as an HTML page. Network failures are put back in the queue and retried later.
    if (raw.isEmpty() || raw.contains("429 Too Many Requests") || raw.contains("<html")) {
        feedsBackoff(raw.contains("429"));
        for (int i = uids.size() - 1; i >= 0; --i) m_feedQueue.prepend(uids[i]);
        return;
    }

    QVariantMap root = jsonToMap(raw);
    int ec = root["error_code"].toInt();
    QVariantMap outer;
    if (ec == 0) {
        outer = jsonToMap(aesDecryptBase64(m_secretKey, root["data"].toString()).toUtf8());
        if (outer.contains("error_code")) ec = outer["error_code"].toInt();
    }
    if (ec != 0) {
        // Not retried: a bad uid would otherwise block the queue. Only mark them as tried.
        qWarning() << "[Feeds] getprofiles error_code" << ec;
        feedsApplyProfiles(uids, QMap<QString, QVariantMap>(), true);
        feedsBackoff(false);
        return;
    }

    QMap<QString, QVariantMap> profs;
    collectProfiles(QVariant(outer), profs, 0);

    if (m_feedBatchProbe) {
        m_feedBatchProbe = false;
        QString fields;
        if (!profs.isEmpty()) {
            const QVariantMap &f = profs.constBegin().value();
            for (QVariantMap::const_iterator it = f.constBegin(); it != f.constEnd(); ++it)
                fields += it.key() + " ";
        }
        qDebug() << "[Feeds] first batch: asked" << uids.size() << "got" << profs.size()
                 << "profile fields:" << fields;
        if (uids.size() > 1 && profs.size() < (uids.size() + 1) / 2) {
            m_feedBatch = 1;
            setProperty("feedBatchFixed", true);
            qWarning() << "[Feeds] batch lookup returned too few profiles, going one by one";
        }
    }

    int events = feedsApplyProfiles(uids, profs, true);
    if (events > 0) qDebug() << "[Feeds] new events:" << events;

    setProperty("feedPassScanned", property("feedPassScanned").toInt() + uids.size());
    setProperty("feedPassEvents",  property("feedPassEvents").toInt() + events);
    if (m_feedQueue.isEmpty()) {
        qDebug() << "[Feeds] pass complete: checked" << property("feedPassScanned").toInt()
                 << "contacts," << property("feedPassEvents").toInt() << "changes";
        setProperty("feedPassScanned", 0);
        setProperty("feedPassEvents", 0);
    }

    m_feedBackoffStep = 0;
    if (++m_feedOkStreak >= 10) {
        m_feedOkStreak = 0;
        if (m_feedTickMs > FEED_TICK_MS_DEFAULT) {
            m_feedTickMs = qMax(FEED_TICK_MS_DEFAULT, m_feedTickMs / 2);
            m_feedTimer->setInterval(m_feedTickMs);
        }
        if (m_feedBatch < FEED_BATCH_DEFAULT && !property("feedBatchFixed").toBool())
            m_feedBatch = qMin(FEED_BATCH_DEFAULT, m_feedBatch + 2);
    }
}
