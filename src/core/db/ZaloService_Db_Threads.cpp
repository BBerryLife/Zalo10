#include "core/db/DbCommon.hpp"
#include "core/MediaCache.hpp"

QVariantList ZaloService::dbLoadAllMessages() const
{
    QVariantList result;
    if (!m_db) return result;

    const char *sql =
        "SELECT msgId,threadId,content,senderId,dName,ts,isMine,isGroup,msgType,"
        "localImage,imgWidth,imgHeight,recalledOriginalContent "
        "FROM messages ORDER BY threadId, CAST(ts AS INTEGER) ASC;";
    sqlite3_stmt *stmt = 0;
    if (sqlite3_prepare_v2(m_db, sql, -1, &stmt, 0) != SQLITE_OK) return result;
    while (sqlite3_step(stmt) == SQLITE_ROW) {
        QVariantMap m;
        m["msgId"]      = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 0));
        m["threadId"]   = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 1));
        m["content"]    = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 2));
        m["senderId"]   = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 3));
        m["dName"]      = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 4));
        m["ts"]         = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 5));
        m["isMine"]     = (sqlite3_column_int(stmt, 6) == 1);
        m["isGroup"]    = (sqlite3_column_int(stmt, 7) == 1);
        m["msgType"]    = sqlite3_column_int(stmt, 8);
        m["localImage"] = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 9));
        m["imgWidth"]   = sqlite3_column_int(stmt, 10);
        m["imgHeight"]  = sqlite3_column_int(stmt, 11);
        m["recalledOriginalContent"] = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 12));
        result.append(m);
    }
    sqlite3_finalize(stmt);
    return result;
}

QVariantMap ZaloService::getThreadLastMessages() const
{
    QVariantMap result;
    if (!m_db) return result;

    const char *sql =
        "SELECT threadId, content, dName, isMine, msgType, recalledOriginalContent, "
        "MAX(CAST(ts AS INTEGER)) AS maxTs, msgId "
        "FROM messages GROUP BY threadId;";
    sqlite3_stmt *stmt = 0;
    if (sqlite3_prepare_v2(m_db, sql, -1, &stmt, 0) != SQLITE_OK) return result;
    while (sqlite3_step(stmt) == SQLITE_ROW) {
        QString threadId = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 0));
        if (threadId.isEmpty()) continue;
        QVariantMap m;
        m["content"]                 = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 1));
        m["dName"]                   = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 2));
        m["isMine"]                  = (sqlite3_column_int(stmt, 3) == 1);
        m["msgType"]                 = sqlite3_column_int(stmt, 4);
        m["recalledOriginalContent"] = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 5));
        m["ts"]                      = QString::number((qint64)sqlite3_column_int64(stmt, 6));
        QString lastMsgId = QString::fromUtf8((const char*)sqlite3_column_text(stmt, 7));
        m["msgId"] = lastMsgId;
        int state = 1;
        if (m["isMine"].toBool() && !lastMsgId.isEmpty()) {
            sqlite3_stmt *st = 0;
            if (sqlite3_prepare_v2(m_db, "SELECT state FROM message_states WHERE msgId=?;", -1, &st, 0) == SQLITE_OK) {
                sqlite3_bind_text(st, 1, lastMsgId.toUtf8().constData(), -1, SQLITE_TRANSIENT);
                if (sqlite3_step(st) == SQLITE_ROW) state = sqlite3_column_int(st, 0);
                sqlite3_finalize(st);
            }
        }
        m["state"] = state;
        result[threadId] = m;
    }
    sqlite3_finalize(stmt);
    return result;
}

static QString dbColText(sqlite3_stmt *st, int i)
{
    const unsigned char *t = sqlite3_column_text(st, i);
    return t ? QString::fromUtf8(reinterpret_cast<const char*>(t)) : QString();
}

// Chats tab source: every 1-1 thread with a stored message. Name: member names, then the contact snapshot,
// then the sender name of the last incoming message. Avatar link from the snapshot, picture from avatar_meta.
QVariantList ZaloService::cachedChatThreads()
{
    QVariantList out;
    if (!m_db) return out;
    if (!m_memberDbLoaded) loadMemberNamesFromDb();
    feedsEnsureTables();

    const char *sql =
        "SELECT m.threadId, "
        "  (SELECT x.dName FROM messages x WHERE x.threadId=m.threadId AND x.isMine=0 "
        "     AND x.dName IS NOT NULL AND x.dName<>'' ORDER BY CAST(x.ts AS INTEGER) DESC LIMIT 1), "
        "  cs.name, cs.avatarUrl, am.localPath "
        "FROM messages m "
        "LEFT JOIN contact_snapshot cs ON cs.uid = m.threadId "
        "LEFT JOIN avatar_meta am ON am.threadId = m.threadId "
        "GROUP BY m.threadId HAVING MAX(m.isGroup) = 0;";
    sqlite3_stmt *st = 0;
    if (sqlite3_prepare_v2(m_db, sql, -1, &st, 0) != SQLITE_OK) return out;
    while (sqlite3_step(st) == SQLITE_ROW) {
        QString tid = dbColText(st, 0);
        if (tid.isEmpty() || tid == m_uid) continue;

        QString name = m_memberNames.value(tid);
        if (name.isEmpty()) name = dbColText(st, 2);
        if (name.isEmpty()) name = dbColText(st, 1);

        QString localAvatar = dbColText(st, 4);
        QString fsPath = localAvatar.startsWith("file://") ? localAvatar.mid(7) : localAvatar;
        if (fsPath.isEmpty() || !QFile::exists(fsPath)) localAvatar.clear();

        QVariantMap t;
        t["threadId"]    = tid;
        t["name"]        = name;
        t["isGroup"]     = false;
        t["avatar"]      = dbColText(st, 3);
        t["localAvatar"] = localAvatar;
        out.append(t);
    }
    sqlite3_finalize(st);
    return out;
}
