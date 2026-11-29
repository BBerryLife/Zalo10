#include "core/contacts/ContactsCommon.hpp"

void ZaloService::fetchConversations(){
    if (!m_loggedIn) return;
    if (m_isFetchingConversations) {
        return;
    }
    qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (m_lastFetchConvoTime > 0 && (now - m_lastFetchConvoTime) < FETCH_COOLDOWN_MS) {
        return;
    }
    m_isFetchingConversations = true;

    QVariantMap qp;
    qp["zpw_ver"]  = QString::number(API_VERSION);
    qp["zpw_type"] = QString::number(API_TYPE);

    QString urlStr = buildRawUrl(m_groupServiceUrl + "/api/group/getlg/v4", qp);
    QNetworkReply *reply = m_manager->get(buildRequest(urlStr, "https://chat.zalo.me/"));
    connect(reply, SIGNAL(finished()), this, SLOT(onFetchConvoDone()));

}

void ZaloService::onFetchConvoDone()
{
    QNetworkReply *reply = qobject_cast<QNetworkReply*>(sender());
    if (!reply) return;

    if (reply->error() != QNetworkReply::NoError) {
        qWarning() << "[Contacts] fetchConversations Network Error:" << reply->errorString();
    }

    QByteArray raw = reply->readAll();
    reply->deleteLater();

    if (raw.isEmpty()) {
        emit conversationsReady(QVariantList());
        m_isFetchingConversations = false;
        return;
    }

    // HTTP 429 (rate limit): the body is HTML, not JSON.
    if (raw.contains("429 Too Many Requests") || raw.contains("<html")) {
        qWarning() << "[Contacts] fetchConversations: got 429, backing off for" << (FETCH_COOLDOWN_MS * 3) << "ms";
        m_isFetchingConversations = false;
        m_lastFetchConvoTime = QDateTime::currentMSecsSinceEpoch() + (FETCH_COOLDOWN_MS * 2);
        emit conversationsReady(QVariantList());
        return;
    }

    QVariantMap root = jsonToMap(raw);
    int ec = root["error_code"].toInt();
    if (ec != 0) {
        qWarning() << "[Contacts] fetchConvo error_code:" << ec << root["error_message"].toString();
        m_isFetchingConversations = false;
        // ec=600: zpw_sek expired, session cookies invalid; re-login required.
        if (ec == 600) {
            qWarning() << "[Contacts] fetchConvo: session expired (600), emitting sessionExpired";
            m_loggedIn = false;
            emit loggedInChanged();
            emit sessionExpired();
            return;
        }
        emit conversationsReady(QVariantList());
        return;
    }
    m_lastFetchConvoTime = QDateTime::currentMSecsSinceEpoch();

    QVariantList threads;
    QString dec = aesDecryptBase64(m_secretKey, root["data"].toString());

    QVariantMap outer = jsonToMap(dec.toUtf8());
    QVariantMap inner;
    if (outer.contains("data") && outer["data"].type() == QVariant::Map)
        inner = outer["data"].toMap();
    else
        inner = outer;

    QVariantMap gridVerMap = inner["gridVerMap"].toMap();

    QStringList groupIds = gridVerMap.keys();

    if (!groupIds.isEmpty()) {
        fetchGroupDetails(groupIds);
    } else {
        emit conversationsReady(QVariantList());
    }
}

// Groups are read in chunks of GROUP_CHUNK ids (most recently active first), one request at a time
// with a short pause, so a 3000-group account never sends one giant request. The list is shown
// from the DB cache straight away (cachedConversations) and replaced when the last chunk arrives.
static const int GROUP_CHUNK = 50;

void ZaloService::fetchGroupDetails(const QStringList &groupIds)
{
    if (groupIds.isEmpty()) return;
    feedsEnsureTables();

    QSet<QString> want;
    for (int i = 0; i < groupIds.size(); ++i) want.insert(groupIds[i]);
    QStringList ordered;
    QSet<QString> used;
    sqlite3_stmt *st = 0;
    if (m_db && sqlite3_prepare_v2(m_db,
            "SELECT threadId FROM messages WHERE isGroup=1 GROUP BY threadId "
            "ORDER BY MAX(CAST(ts AS INTEGER)) DESC", -1, &st, 0) == SQLITE_OK) {
        while (sqlite3_step(st) == SQLITE_ROW) {
            const unsigned char *t = sqlite3_column_text(st, 0);
            QString id = t ? QString::fromUtf8(reinterpret_cast<const char*>(t)) : QString();
            if (want.contains(id) && !used.contains(id)) { ordered << id; used.insert(id); }
        }
        sqlite3_finalize(st);
    }
    for (int i = 0; i < groupIds.size(); ++i)
        if (!used.contains(groupIds[i])) ordered << groupIds[i];

    m_groupHadCache = false;
    if (m_db && sqlite3_prepare_v2(m_db, "SELECT COUNT(*) FROM group_cache", -1, &st, 0) == SQLITE_OK) {
        if (sqlite3_step(st) == SQLITE_ROW) m_groupHadCache = sqlite3_column_int(st, 0) > 0;
        sqlite3_finalize(st);
    }

    m_groupQueue = ordered;
    m_groupPos = 0;
    m_groupRetry = 0;
    m_groupAccum.clear();
    m_groupPartialSent = false;
    requestGroupChunk();
}

void ZaloService::onGroupChunkNext()
{
    requestGroupChunk();
}

void ZaloService::requestGroupChunk()
{
    if (m_groupPos >= m_groupQueue.size()) { finishGroups(true); return; }

    QVariantMap gridVerMapObj;
    int end = qMin(m_groupQueue.size(), m_groupPos + GROUP_CHUNK);
    for (int i = m_groupPos; i < end; ++i)
        gridVerMapObj[m_groupQueue[i]] = 0;
    QString gridVerMapStr = QString::fromUtf8(mapToJson(gridVerMapObj));

    QVariantMap inner;
    inner["gridVerMap"] = gridVerMapStr;

    QString encParams = aesEncryptBase64(m_secretKey, QString::fromUtf8(mapToJson(inner)));

    QString urlStr = m_groupServiceUrl + "/api/group/getmg-v2"
        + "?zpw_ver=" + QString::number(API_VERSION)
        + "&zpw_type=" + QString::number(API_TYPE);

    QNetworkRequest req = buildRequest(urlStr, "https://chat.zalo.me/");
    req.setHeader(QNetworkRequest::ContentTypeHeader, "application/x-www-form-urlencoded");
    req.setRawHeader("Origin",  "https://chat.zalo.me");
    req.setRawHeader("Referer", "https://chat.zalo.me/");

    QByteArray body = "params=" + QUrl::toPercentEncoding(encParams);

    QNetworkReply *reply = m_manager->post(req, body);
    connect(reply, SIGNAL(finished()), this, SLOT(onGroupDetailsDone()));
}

// The group list as saved by the last complete fetch (empty before the first one).
QVariantList ZaloService::cachedConversations()
{
    QVariantList out;
    if (!m_db) return out;
    feedsEnsureTables();
    sqlite3_stmt *st = 0;
    if (sqlite3_prepare_v2(m_db, "SELECT groupId, name, avatar FROM group_cache ORDER BY name COLLATE NOCASE",
                           -1, &st, 0) != SQLITE_OK) return out;
    while (sqlite3_step(st) == SQLITE_ROW) {
        const unsigned char *a = sqlite3_column_text(st, 0);
        const unsigned char *b = sqlite3_column_text(st, 1);
        const unsigned char *c = sqlite3_column_text(st, 2);
        QVariantMap t;
        t["threadId"] = a ? QString::fromUtf8(reinterpret_cast<const char*>(a)) : QString();
        t["name"]     = b ? QString::fromUtf8(reinterpret_cast<const char*>(b)) : QString();
        t["isGroup"]  = true;
        t["avatar"]   = c ? QString::fromUtf8(reinterpret_cast<const char*>(c)) : QString();
        t["unread"]   = 0;
        out.append(t);
    }
    sqlite3_finalize(st);
    return out;
}

void ZaloService::saveGroupCache(const QVariantList &threads)
{
    if (!m_db || threads.isEmpty()) return;
    feedsEnsureTables();
    sqlite3_stmt *ins = 0;
    if (sqlite3_prepare_v2(m_db, "INSERT OR REPLACE INTO group_cache (groupId, name, avatar) VALUES (?,?,?)",
                           -1, &ins, 0) != SQLITE_OK) return;
    sqlite3_exec(m_db, "BEGIN", 0, 0, 0);
    sqlite3_exec(m_db, "DELETE FROM group_cache;", 0, 0, 0);
    for (int i = 0; i < threads.size(); ++i) {
        QVariantMap t = threads[i].toMap();
        QByteArray id = t["threadId"].toString().toUtf8();
        QByteArray nm = t["name"].toString().toUtf8();
        QByteArray av = t["avatar"].toString().toUtf8();
        sqlite3_bind_text(ins, 1, id.constData(), id.size(), SQLITE_TRANSIENT);
        sqlite3_bind_text(ins, 2, nm.constData(), nm.size(), SQLITE_TRANSIENT);
        sqlite3_bind_text(ins, 3, av.constData(), av.size(), SQLITE_TRANSIENT);
        sqlite3_step(ins);
        sqlite3_reset(ins);
    }
    sqlite3_finalize(ins);
    sqlite3_exec(m_db, "COMMIT", 0, 0, 0);
}

// complete=false: a chunk kept failing. Whatever was read is merged with the cached list so a bad
// network never makes groups vanish from the screen.
void ZaloService::finishGroups(bool complete)
{
    m_isFetchingConversations = false;
    QVariantList threads = m_groupAccum;
    m_groupAccum.clear();
    m_groupQueue.clear();
    m_groupPos = 0;

    if (!complete) {
        QSet<QString> have;
        for (int i = 0; i < threads.size(); ++i) have.insert(threads[i].toMap()["threadId"].toString());
        QVariantList cached = cachedConversations();
        for (int i = 0; i < cached.size(); ++i)
            if (!have.contains(cached[i].toMap()["threadId"].toString())) threads.append(cached[i]);
    }

    if (threads.isEmpty()) {
        emit conversationsReady(QVariantList());
        return;
    }
    if (complete) saveGroupCache(threads);
    emit conversationsReady(threads);
    startGroupSync();
}

void ZaloService::onGroupDetailsDone()
{
    QNetworkReply *reply = qobject_cast<QNetworkReply*>(sender());
    if (!reply) return;
    QByteArray raw = reply->readAll();
    reply->deleteLater();

    // 429 (HTML body) or an error: wait and retry the same chunk a few times, then give up.
    bool failed = false;
    QVariantMap root;
    QVariantMap outer;
    if (raw.contains("429 Too Many Requests") || raw.contains("<html")) {
        qWarning() << "[Contacts] groupDetails: got 429";
        failed = true;
    } else {
        root = jsonToMap(raw);
        int ec = root["error_code"].toInt();
        if (ec != 0) {
            qWarning() << "[Contacts] groupDetails outer error:" << ec << root["error_message"].toString();
            failed = true;
        } else {
            QString dec = aesDecryptBase64(m_secretKey, root["data"].toString());
            outer = jsonToMap(dec.toUtf8());
            int ec2 = outer["error_code"].toInt();
            if (ec2 != 0) {
                qWarning() << "[Contacts] groupDetails inner error:" << ec2 << outer["error_message"].toString();
                failed = true;
            }
        }
    }
    if (failed) {
        if (m_groupRetry < 3) {
            ++m_groupRetry;
            QTimer::singleShot(5000 * m_groupRetry, this, SLOT(onGroupChunkNext()));
            return;
        }
        m_lastFetchConvoTime = QDateTime::currentMSecsSinceEpoch() + (FETCH_COOLDOWN_MS * 2);
        finishGroups(false);
        return;
    }
    m_groupRetry = 0;

    QVariantMap inner;
    if (outer.contains("data") && outer["data"].type() == QVariant::Map)
        inner = outer["data"].toMap();
    else
        inner = outer;

    QVariantList threads;

    QVariantMap gridInfoMap = inner["gridInfoMap"].toMap();
    if (!gridInfoMap.isEmpty()) {
        QStringList keys = gridInfoMap.keys();
        for (int i = 0; i < keys.size(); ++i) {
            QVariantMap g = gridInfoMap[keys[i]].toMap();
            QVariantMap t;
            QString gname = g["name"].toString();
            if (gname.isEmpty()) gname = "Nhom " + g["groupId"].toString().right(6);
            QString gid = g["groupId"].toString();
            t["threadId"] = gid;
            t["name"]     = gname;
            t["isGroup"]  = true;
            t["avatar"]   = g["avt"].toString();
            t["unread"]   = 0;
            threads.append(t);
            m_groupNames[gid] = gname;

            QVariantList mems = g["currentMems"].toList();
            for (int j = 0; j < mems.size(); ++j) {
                QVariantMap mem = mems[j].toMap();
                QString memId = mem["id"].toString();
                QString memName = mem["dName"].toString();
                if (memName.isEmpty()) memName = mem["zaloName"].toString();
                if (!memId.isEmpty() && !memName.isEmpty()) {
                    rememberMemberName(memId, memName);
                }
            }
        }
    } else {
        QVariantList grids = inner["gridInfos"].toList();
        for (int i = 0; i < grids.size(); ++i) {
            QVariantMap g = grids[i].toMap();
            QVariantMap t;
            QString gid = g["groupId"].toString();
            t["threadId"] = gid;
            t["name"]     = g["name"].toString();
            t["isGroup"]  = true;
            t["avatar"]   = g["avt"].toString();
            t["unread"]   = 0;
            threads.append(t);
            m_groupNames[gid] = g["name"].toString();

            QVariantList mems = g["currentMems"].toList();
            for (int j = 0; j < mems.size(); ++j) {
                QVariantMap mem = mems[j].toMap();
                QString memId = mem["id"].toString();
                QString memName = mem["dName"].toString();
                if (memName.isEmpty()) memName = mem["zaloName"].toString();
                if (!memId.isEmpty() && !memName.isEmpty()) {
                    rememberMemberName(memId, memName);
                }
            }
        }
    }

    for (int i = 0; i < threads.size(); ++i) m_groupAccum.append(threads[i]);
    m_groupPos += GROUP_CHUNK;

    // No cache yet (first run): show the first chunk at once instead of waiting for all of them.
    if (!m_groupPartialSent && !m_groupHadCache && m_groupPos < m_groupQueue.size() && !m_groupAccum.isEmpty()) {
        m_groupPartialSent = true;
        emit conversationsReady(m_groupAccum);
    }

    if (m_groupPos >= m_groupQueue.size()) {
        finishGroups(true);
        return;
    }
    QTimer::singleShot(400, this, SLOT(onGroupChunkNext()));
}


// ---- Group info page: getGroupInfo / getGroupMembersInfo / getGroupLinkDetail (zca-js) ----

static QString giStrip0(const QString &id)
{
    return id.endsWith("_0") ? id.left(id.size() - 2) : id;
}

// Decrypts a reply of the group/profile services. Returns false (with err) on a network, HTTP or Zalo error;
// on success `data` holds the inner "data" map (or the whole inner object when there is none).
bool ZaloService::decodeGroupReply(QNetworkReply *reply, QVariantMap &data, QString &err)
{
    const bool netOk = (reply->error() == QNetworkReply::NoError);
    const QString netErr = reply->errorString();
    const QByteArray raw = reply->readAll();
    if (!netOk) { err = netErr; return false; }
    if (raw.isEmpty() || raw.contains("<html")) { err = "Zalo is busy, try again in a moment"; return false; }
    QVariantMap root = jsonToMap(raw);
    if (!root.contains("error_code")) { err = "Unexpected reply from Zalo"; return false; }
    if (root["error_code"].toInt() != 0) {
        err = root["error_message"].toString();
        if (err.isEmpty()) err = "Zalo refused the request (" + QString::number(root["error_code"].toInt()) + ")";
        return false;
    }
    QString dec = aesDecryptBase64(m_secretKey, root["data"].toString());
    QVariantMap inner = dec.isEmpty() ? QVariantMap() : jsonToMap(dec.toUtf8());
    if (inner.contains("error_code") && inner["error_code"].toInt() != 0) {
        err = inner["error_message"].toString();
        if (err.isEmpty()) err = "Zalo refused the request (" + QString::number(inner["error_code"].toInt()) + ")";
        return false;
    }
    data = (inner.contains("data") && inner["data"].type() == QVariant::Map) ? inner["data"].toMap() : inner;
    return true;
}

void ZaloService::fetchGroupInfo(const QString &groupId)
{
    if (!m_loggedIn || groupId.isEmpty()) return;
    QVariantMap gridVerMapObj;
    gridVerMapObj[groupId] = 0;
    QVariantMap inner;
    inner["gridVerMap"] = QString::fromUtf8(mapToJson(gridVerMapObj));
    QString encParams = aesEncryptBase64(m_secretKey, QString::fromUtf8(mapToJson(inner)));
    QString urlStr = m_groupServiceUrl + "/api/group/getmg-v2"
        + "?zpw_ver=" + QString::number(API_VERSION)
        + "&zpw_type=" + QString::number(API_TYPE);
    QNetworkRequest req = buildRequest(urlStr, "https://chat.zalo.me/");
    req.setHeader(QNetworkRequest::ContentTypeHeader, "application/x-www-form-urlencoded");
    req.setRawHeader("Origin",  "https://chat.zalo.me");
    req.setRawHeader("Referer", "https://chat.zalo.me/");
    QNetworkReply *reply = m_manager->post(req, "params=" + QUrl::toPercentEncoding(encParams));
    reply->setProperty("groupId", groupId);
    connect(reply, SIGNAL(finished()), this, SLOT(onGroupInfoDone()));
}

void ZaloService::onGroupInfoDone()
{
    QNetworkReply *reply = qobject_cast<QNetworkReply*>(sender());
    if (!reply) return;
    const QString gid = reply->property("groupId").toString();
    QVariantMap data;
    QString err;
    const bool ok = decodeGroupReply(reply, data, err);
    reply->deleteLater();
    if (!ok) { emit groupInfoReady(gid, QVariantMap(), err); return; }

    QVariantMap gmap = data["gridInfoMap"].toMap();
    QVariantMap g = gmap.contains(gid) ? gmap[gid].toMap()
                  : (gmap.isEmpty() ? QVariantMap() : gmap[gmap.keys().first()].toMap());
    if (g.isEmpty()) { emit groupInfoReady(gid, QVariantMap(), "Group not found"); return; }

    const QString creator = giStrip0(g["creatorId"].toString());
    QStringList adminIds;
    QVariantList adminsRaw = g["adminIds"].toList();
    for (int i = 0; i < adminsRaw.size(); ++i) {
        QString a = giStrip0(adminsRaw[i].toString());
        if (!a.isEmpty() && a != creator && !adminIds.contains(a)) adminIds << a;
    }

    // Names and pictures Zalo sent along (currentMems), by id.
    QMap<QString, QString> nameOf, avatarOf;
    QVariantList cur = g["currentMems"].toList();
    for (int i = 0; i < cur.size(); ++i) {
        QVariantMap m = cur[i].toMap();
        QString id = giStrip0(m["id"].toString());
        if (id.isEmpty()) continue;
        QString nm = m["dName"].toString();
        if (nm.isEmpty()) nm = m["zaloName"].toString();
        if (!nm.isEmpty()) { nameOf[id] = nm; rememberMemberName(id, nm, false); }
        QString av = m["avatar"].toString();
        if (!av.isEmpty()) avatarOf[id] = av;
    }

    // Everyone, ordered: owner, admins, then the rest in Zalo's order (capped: a 1000-member group is a lot of rows).
    QStringList ordered;
    if (!creator.isEmpty()) ordered << creator;
    for (int i = 0; i < adminIds.size(); ++i) ordered << adminIds[i];
    QVariantList idsRaw = g["memberIds"].toList();
    QStringList allIds;
    for (int i = 0; i < idsRaw.size(); ++i) allIds << giStrip0(idsRaw[i].toString());
    if (allIds.isEmpty()) for (int i = 0; i < cur.size(); ++i) allIds << giStrip0(cur[i].toMap()["id"].toString());
    const int CAP = 300;
    for (int i = 0; i < allIds.size() && ordered.size() < CAP; ++i)
        if (!allIds[i].isEmpty() && !ordered.contains(allIds[i])) ordered << allIds[i];

    QVariantList members;
    for (int i = 0; i < ordered.size(); ++i) {
        const QString id = ordered[i];
        QVariantMap row;
        row["id"] = id;
        QString nm = nameOf.value(id);
        if (nm.isEmpty()) {
            if (!m_memberDbLoaded && m_db) loadMemberNamesFromDb();
            nm = m_memberNames.value(id);   // cached names only: no lookup per member
        }
        row["name"]   = nm;
        row["avatar"] = avatarOf.value(id);
        row["role"]   = (id == creator) ? "owner" : (adminIds.contains(id) ? "admin" : "member");
        members.append(row);
    }

    QVariantMap info;
    info["groupId"]     = gid;
    info["name"]        = g["name"].toString();
    info["desc"]        = g["desc"].toString();
    info["creatorId"]   = creator;
    QString av = g["fullAvt"].toString();
    if (av.isEmpty()) av = g["avt"].toString();
    info["avatar"]      = av;
    int total = g["totalMember"].toInt();
    if (total <= 0) total = allIds.size();
    info["totalMember"] = total;
    info["maxMember"]   = g["maxMember"].toInt();
    info["createdTime"] = g["createdTime"].toLongLong();
    info["adminIds"]    = QVariant(adminIds);
    info["setting"]     = g["setting"].toMap();
    info["members"]     = members;
    if (!g["name"].toString().isEmpty()) m_groupNames[gid] = g["name"].toString();
    emit groupInfoReady(gid, info, QString());
}

void ZaloService::fetchGroupMemberProfiles(const QString &groupId, const QStringList &memberIds)
{
    if (!m_loggedIn || memberIds.isEmpty()) return;
    QVariantList verMap;
    for (int i = 0; i < memberIds.size() && i < 60; ++i)
        verMap.append(memberIds[i].endsWith("_0") ? memberIds[i] : memberIds[i] + "_0");
    QVariantMap p;
    p["friend_pversion_map"] = verMap;
    QNetworkReply *reply = sendProfileApi("/api/social/group/members", false, p);
    reply->setProperty("groupId", groupId);
    connect(reply, SIGNAL(finished()), this, SLOT(onGroupMembersDone()));
}

void ZaloService::onGroupMembersDone()
{
    QNetworkReply *reply = qobject_cast<QNetworkReply*>(sender());
    if (!reply) return;
    const QString gid = reply->property("groupId").toString();
    QVariantMap data;
    QString err;
    const bool ok = decodeGroupReply(reply, data, err);
    reply->deleteLater();
    if (!ok) { qWarning() << "[Group] members:" << err; return; }

    QVariantMap profiles = data["profiles"].toMap();
    QVariantList out;
    QStringList keys = profiles.keys();
    for (int i = 0; i < keys.size(); ++i) {
        QVariantMap pr = profiles[keys[i]].toMap();
        const QString id = giStrip0(pr["id"].toString().isEmpty() ? keys[i] : pr["id"].toString());
        QString nm = pr["displayName"].toString();
        if (nm.isEmpty()) nm = pr["zaloName"].toString();
        if (!nm.isEmpty()) rememberMemberName(id, nm, false);
        QVariantMap row;
        row["id"]     = id;
        row["name"]   = nm;
        row["avatar"] = pr["avatar"].toString();
        out.append(row);
    }
    emit groupMembersReady(gid, out);
}

void ZaloService::fetchGroupLink(const QString &groupId)
{
    if (!m_loggedIn || groupId.isEmpty()) return;
    QVariantMap p;
    p["grid"] = groupId;
    p["imei"] = m_imei;
    QString encParams = aesEncryptBase64(m_secretKey, QString::fromUtf8(variantToJsonCompact(p)));
    QString urlStr = m_groupServiceUrl + "/api/group/link/detail"
        + "?zpw_ver=" + QString::number(API_VERSION)
        + "&zpw_type=" + QString::number(API_TYPE)
        + "&params=" + QUrl::toPercentEncoding(encParams);
    QNetworkReply *reply = m_manager->get(buildRequest(urlStr, "https://chat.zalo.me/"));
    reply->setProperty("groupId", groupId);
    connect(reply, SIGNAL(finished()), this, SLOT(onGroupLinkDone()));
}

void ZaloService::onGroupLinkDone()
{
    QNetworkReply *reply = qobject_cast<QNetworkReply*>(sender());
    if (!reply) return;
    const QString gid = reply->property("groupId").toString();
    QVariantMap data;
    QString err;
    const bool ok = decodeGroupReply(reply, data, err);
    reply->deleteLater();
    if (!ok) { emit groupLinkReady(gid, QString(), false, err); return; }
    emit groupLinkReady(gid, data["link"].toString(), data["enabled"].toInt() == 1, QString());
}
