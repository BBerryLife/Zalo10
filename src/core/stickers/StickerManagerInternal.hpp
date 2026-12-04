#ifndef ZALO10_STICKER_MANAGER_INTERNAL_HPP
#define ZALO10_STICKER_MANAGER_INTERNAL_HPP

// Download locations and file helpers shared by StickerManager.cpp and StickerManager_Catalog.cpp.

#include <QString>
#include <QUrl>
#include <QFile>
#include <QByteArray>
#include <QNetworkRequest>
#include <QSslConfiguration>
#include <QSslSocket>

namespace stickerutil {

// GitHub raw first, over the app's OpenSSL path (ZaloNetworkAccessManager; Qt's own TLS fails the
// handshake with it). jsDelivr is only the fallback: it answers 403 for files it has not cached yet
// because the whole repo is over its size limit.
static const char *PRIMARY_BASE  = "https://raw.githubusercontent.com/BBerryLife/BBerryLife.github.io/main/Data/";
static const char *FALLBACK_BASE = "https://cdn.jsdelivr.net/gh/BBerryLife/BBerryLife.github.io@main/Data/";
static const char *CATALOG_REL  = "Zalo10-stickers.json";
static const char *COMPLETE_MARK = ".complete";

inline QString enc(const QString &s)
{
    return QString::fromLatin1(QUrl::toPercentEncoding(s));
}

// Same TLS setup as the update check (ApplicationUI_Update.cpp): the bundled OpenSSL is too old
// for GitHub's CDN with the default protocol, so negotiate whatever both sides support.
inline QNetworkRequest makeRequest(const QString &encodedUrl)
{
    QNetworkRequest req(QUrl::fromEncoded(encodedUrl.toLatin1()));
    QSslConfiguration ssl = req.sslConfiguration();
    ssl.setPeerVerifyMode(QSslSocket::VerifyNone);
    ssl.setProtocol(QSsl::AnyProtocol);
    req.setSslConfiguration(ssl);
    req.setRawHeader("User-Agent", "Zalo10-BB10");
    req.setRawHeader("Accept", "*/*");
    return req;
}

inline bool writeFileAtomic(const QString &path, const QByteArray &data)
{
    QString tmp = path + ".part";
    QFile f(tmp);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) return false;
    if (f.write(data) != data.size()) { f.close(); QFile::remove(tmp); return false; }
    f.close();
    if (QFile::exists(path)) QFile::remove(path);
    return QFile::rename(tmp, path);
}

inline QString extOf(const QString &name)
{
    int dot = name.lastIndexOf('.');
    return dot < 0 ? QString() : name.mid(dot + 1).toLower();
}

inline bool isImageName(const QString &name)
{
    QString e = extOf(name);
    return e == "png" || e == "gif" || e == "jpg" || e == "jpeg" || e == "webp";
}

} // namespace stickerutil

#endif
