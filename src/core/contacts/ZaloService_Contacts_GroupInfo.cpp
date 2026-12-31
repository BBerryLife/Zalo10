#include "core/HubIntegration.hpp"
#include "core/contacts/ContactsCommon.hpp"

// Group info page: getGroupInfo / getGroupMembersInfo / getGroupLinkDetail (zca-js).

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
    m_hubNameAsked.remove(gid);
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
    if (!g["name"].toString().isEmpty()) {
        m_groupNames[gid] = g["name"].toString();
        saveGroupCacheOne(gid, g["name"].toString(), av);   // so the Chats row keeps its name / picture next start
        if (m_hub) m_hub->retitleThread(gid, g["name"].toString());
    }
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
