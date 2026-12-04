#include "core/contacts/ContactsCommon.hpp"

// Add Contact (zca-js findUser, getFriendRequestStatus, sendFriendRequest, undoFriendRequest).
// All four answer through onAddContactReplyDone(); the reply's "op" property tells which one.

// Digits only. A number written with "+" is already international; a leading 0 becomes 84 when the
// account language is Vietnamese (the same rule as zca-js findUser).
static QString addContactPhone(const QString &in, const QString &language)
{
    QString p;
    for (int i = 0; i < in.size(); ++i)
        if (in.at(i).isDigit()) p += in.at(i);
    if (in.trimmed().startsWith(QLatin1Char('+'))) return p;
    if (p.startsWith(QLatin1Char('0')) && language == QLatin1String("vi")) p = QString("84") + p.mid(1);
    return p;
}

void ZaloService::findUserByPhone(const QString &phoneNumber)
{
    if (!m_loggedIn || m_friendServiceUrl.isEmpty()) {
        emit addContactFound(phoneNumber, false, QVariantMap(), -1, "Not connected to Zalo");
        return;
    }
    QString phone = addContactPhone(phoneNumber, m_language);
    if (phone.isEmpty()) {
        emit addContactFound(phoneNumber, false, QVariantMap(), -1, "Enter a phone number");
        return;
    }

    QVariantMap params;
    params["phone"]       = phone;
    params["avatar_size"] = 240;             // AvatarSize.Large
    params["language"]    = m_language;
    params["imei"]        = m_imei;
    params["reqSrc"]      = 40;
    QString encParams = aesEncryptBase64(m_secretKey, QString::fromUtf8(mapToJson(params)));

    QString urlStr = m_friendServiceUrl + "/api/friend/profile/get"
                   + "?zpw_ver=" + QString::number(API_VERSION)
                   + "&zpw_type=" + QString::number(API_TYPE)
                   + "&params=" + QUrl::toPercentEncoding(encParams);

    QNetworkReply *reply = m_manager->get(buildRequest(urlStr, "https://chat.zalo.me/"));
    reply->setProperty("op", "find");
    reply->setProperty("key", phoneNumber);
    connect(reply, SIGNAL(finished()), this, SLOT(onAddContactReplyDone()));
}

void ZaloService::fetchFriendRequestStatus(const QString &userId)
{
    if (!m_loggedIn || m_friendServiceUrl.isEmpty() || userId.isEmpty()) {
        emit friendStatusReady(userId, false, false, false, false);
        return;
    }

    QVariantMap params;
    params["fid"]  = userId;
    params["imei"] = m_imei;
    QString encParams = aesEncryptBase64(m_secretKey, QString::fromUtf8(mapToJson(params)));

    QString urlStr = m_friendServiceUrl + "/api/friend/reqstatus"
                   + "?zpw_ver=" + QString::number(API_VERSION)
                   + "&zpw_type=" + QString::number(API_TYPE)
                   + "&params=" + QUrl::toPercentEncoding(encParams);

    QNetworkReply *reply = m_manager->get(buildRequest(urlStr, "https://chat.zalo.me/"));
    reply->setProperty("op", "status");
    reply->setProperty("key", userId);
    connect(reply, SIGNAL(finished()), this, SLOT(onAddContactReplyDone()));
}

void ZaloService::sendFriendRequest(const QString &userId, const QString &message)
{
    if (!m_loggedIn || m_friendServiceUrl.isEmpty() || userId.isEmpty()) {
        emit friendRequestSent(userId, false, -1, "Not connected to Zalo");
        return;
    }

    QVariantMap params;
    params["toid"]      = userId;
    params["msg"]       = message;
    params["reqsrc"]    = 30;
    params["imei"]      = m_imei;
    params["language"]  = m_language;
    params["srcParams"] = QString("{\"uidTo\":\"") + userId + "\"}";   // a JSON string, like zca-js
    QString encParams = aesEncryptBase64(m_secretKey, QString::fromUtf8(mapToJson(params)));
    QByteArray body   = "params=" + QUrl::toPercentEncoding(encParams);

    QString urlStr = m_friendServiceUrl + "/api/friend/sendreq"
                   + "?zpw_ver=" + QString::number(API_VERSION)
                   + "&zpw_type=" + QString::number(API_TYPE);

    QNetworkRequest req = buildRequest(urlStr, "https://chat.zalo.me/");
    req.setHeader(QNetworkRequest::ContentTypeHeader, "application/x-www-form-urlencoded");

    QNetworkReply *reply = m_manager->post(req, body);
    reply->setProperty("op", "send");
    reply->setProperty("key", userId);
    connect(reply, SIGNAL(finished()), this, SLOT(onAddContactReplyDone()));
}

void ZaloService::undoFriendRequest(const QString &userId)
{
    if (!m_loggedIn || m_friendServiceUrl.isEmpty() || userId.isEmpty()) {
        emit friendRequestUndone(userId, false, "Not connected to Zalo");
        return;
    }

    QVariantMap params;
    params["fid"] = userId;
    QString encParams = aesEncryptBase64(m_secretKey, QString::fromUtf8(mapToJson(params)));
    QByteArray body   = "params=" + QUrl::toPercentEncoding(encParams);

    QString urlStr = m_friendServiceUrl + "/api/friend/undo"
                   + "?zpw_ver=" + QString::number(API_VERSION)
                   + "&zpw_type=" + QString::number(API_TYPE);

    QNetworkRequest req = buildRequest(urlStr, "https://chat.zalo.me/");
    req.setHeader(QNetworkRequest::ContentTypeHeader, "application/x-www-form-urlencoded");

    QNetworkReply *reply = m_manager->post(req, body);
    reply->setProperty("op", "undo");
    reply->setProperty("key", userId);
    connect(reply, SIGNAL(finished()), this, SLOT(onAddContactReplyDone()));
}

void ZaloService::onAddContactReplyDone()
{
    QNetworkReply *reply = qobject_cast<QNetworkReply*>(sender());
    if (!reply) return;
    const QString op  = reply->property("op").toString();
    const QString key = reply->property("key").toString();   // the phone (find) or the user id
    const bool netOk  = (reply->error() == QNetworkReply::NoError);
    const QByteArray raw = reply->readAll();
    reply->deleteLater();

    // Zalo reports a refusal either in the outer answer or inside the decrypted one.
    bool ok = false;
    int code = 0;
    QString err;
    QVariantMap data;
    QVariantMap root = jsonToMap(raw);
    if (root.isEmpty()) {
        code = -1;
        err = netOk ? QString("Unexpected answer from Zalo") : QString("Network error");
    } else if (root["error_code"].toInt() != 0) {
        code = root["error_code"].toInt();
        err  = root["error_message"].toString();
    } else {
        const QString enc = root["data"].toString();
        if (enc.isEmpty()) {
            ok = true;
        } else {
            QVariantMap inner = jsonToMap(aesDecryptBase64(m_secretKey, enc).toUtf8());
            if (inner["error_code"].toInt() != 0) {
                code = inner["error_code"].toInt();
                err  = inner["error_message"].toString();
            } else {
                ok = true;
                data = inner["data"].toMap();
            }
        }
    }
    if (!ok) qWarning() << "[AddContact] op" << op << "failed:" << code << err;

    if (op == "find") {
        QString uid = data["uid"].toString();
        if (ok && uid.isEmpty()) { ok = false; code = 216; }   // answered, but nobody there
        QVariantMap user;
        if (ok) {
            QString name = data["display_name"].toString();
            if (name.isEmpty()) name = data["zalo_name"].toString();
            user["uid"]      = uid;
            user["name"]     = name.isEmpty() ? uid : name;
            user["zaloName"] = data["zalo_name"].toString();
            user["avatar"]   = data["avatar"].toString();
            user["cover"]    = data["cover"].toString();
            user["status"]   = data["status"].toString();
            user["gender"]   = data["gender"].toInt();
            user["sdob"]     = data["sdob"].toString();
            user["globalId"] = data["globalId"].toString();
        }
        emit addContactFound(key, ok, user, ok ? 0 : code, err);
    } else if (op == "status") {
        emit friendStatusReady(key, ok,
                               data["is_friend"].toInt() != 0,
                               data["is_requested"].toInt() != 0,
                               data["is_requesting"].toInt() != 0);
    } else if (op == "send") {
        emit friendRequestSent(key, ok, code, err);
    } else if (op == "undo") {
        emit friendRequestUndone(key, ok, err);
    }
}

