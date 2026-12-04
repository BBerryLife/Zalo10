#ifndef ZALO10_FEEDS_COMMON_HPP
#define ZALO10_FEEDS_COMMON_HPP

// Constants and helpers shared by the Feeds scan, the snapshot diff, the event store and the
// group-member name lookup (all four read profiles through the same getprofiles reply).

#include "core/contacts/ContactsCommon.hpp"

namespace feeds {

const int    FEED_TICK_MS_DEFAULT = 15000;
const int    FEED_TICK_MS_MAX     = 120000;
const int    FEED_BATCH_DEFAULT   = 15;
const int    FEED_BATCH_MIN       = 3;
// Minimum time between two passes. One pass of ~100 contacts already takes about as long, so in
// practice the scan runs continuously at the paced rate (one batch per tick) and a change is
// seen within about two minutes; a big list simply takes longer per pass.
const qint64 FEED_CYCLE_MS        = 60LL * 1000;
const qint64 FEED_START_DELAY_MS  = 45000;
const qint64 FEED_RECHECK_MS      = 5LL * 60 * 1000;
const int    FEED_MAX_EVENTS      = 300;
const int    FEED_PRIORITY_CHATS  = 150;

struct FeedEvent {
    QString uid, name, kind, oldValue, newValue;
};

inline QString stripUid0(const QString &s)
{
    return s.endsWith("_0") ? s.left(s.size() - 2) : s;
}

inline bool allDigits(const QString &s)
{
    if (s.isEmpty()) return false;
    for (int i = 0; i < s.size(); ++i) if (!s[i].isDigit()) return false;
    return true;
}

inline bool looksLikeProfile(const QVariantMap &m)
{
    return m.contains("userId") || m.contains("displayName") || m.contains("zaloName")
        || m.contains("username") || m.contains("avatar");
}

// Same search as findProfileMap() in Contacts_Profile.cpp, but collects every profile of a batch
// reply (keyed "<uid>_0", possibly inside JSON strings) instead of looking for one uid.
inline void collectProfiles(const QVariant &v, QMap<QString, QVariantMap> &out, int depth)
{
    if (depth > 8) return;
    if (v.type() == QVariant::Map) {
        QVariantMap m = v.toMap();
        if (m.contains("userId") && looksLikeProfile(m)) {
            QString uid = stripUid0(m.value("userId").toString());
            if (!uid.isEmpty() && !out.contains(uid)) out.insert(uid, m);
            return;
        }
        for (QVariantMap::const_iterator it = m.constBegin(); it != m.constEnd(); ++it) {
            if (it.value().type() == QVariant::Map) {
                QVariantMap c = it.value().toMap();
                QString k = stripUid0(it.key());
                if (!c.contains("userId") && allDigits(k) && looksLikeProfile(c)) {
                    if (!out.contains(k)) out.insert(k, c);
                    continue;
                }
            }
            collectProfiles(it.value(), out, depth + 1);
        }
    } else if (v.type() == QVariant::String) {
        QString str = v.toString().trimmed();
        if (str.startsWith("{") && str.size() > 2) {
            QVariantMap inner = jsonToMap(str.toUtf8());
            if (!inner.isEmpty()) collectProfiles(QVariant(inner), out, depth + 1);
        }
    } else if (v.type() == QVariant::List) {
        QVariantList l = v.toList();
        for (int i = 0; i < l.size(); ++i) collectProfiles(l[i], out, depth + 1);
    }
}

inline void bindText(sqlite3_stmt *st, int i, const QString &s)
{
    QByteArray b = s.toUtf8();
    sqlite3_bind_text(st, i, b.constData(), b.size(), SQLITE_TRANSIENT);
}

// known=false stores NULL: "never seen this field", so a field that was missing from an earlier
// reply can never produce a fake change later.
inline void bindMaybe(sqlite3_stmt *st, int i, bool known, const QString &s)
{
    if (known) bindText(st, i, s); else sqlite3_bind_null(st, i);
}

inline QString colText(sqlite3_stmt *st, int i)
{
    const unsigned char *t = sqlite3_column_text(st, i);
    return t ? QString::fromUtf8(reinterpret_cast<const char*>(t)) : QString();
}

inline bool colKnown(sqlite3_stmt *st, int i)
{
    return sqlite3_column_type(st, i) != SQLITE_NULL;
}

// Compare avatars/covers by path only: host, scheme and query can change without the image changing.
inline QString urlKey(const QString &url)
{
    QString u = url;
    int q = u.indexOf('?');
    if (q >= 0) u = u.left(q);
    int s = u.indexOf("://");
    if (s >= 0) {
        u = u.mid(s + 3);
        int slash = u.indexOf('/');
        u = (slash >= 0) ? u.mid(slash) : QString();
    }
    return u;
}

inline QString kindPhrase(const QString &kind)
{
    if (kind == "avatar") return "changed their profile picture";
    if (kind == "cover")  return "changed their cover photo";
    if (kind == "bio")    return "updated their bio";
    if (kind == "dob")    return "updated their birthday";
    return "updated their profile";
}


} // namespace feeds

#endif
