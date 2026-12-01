#ifndef ZALO10_MEDIA_CACHE_HPP
#define ZALO10_MEDIA_CACHE_HPP

#include <QByteArray>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QString>

// Persistent cache for downloaded photos, GIFs, stickers and link thumbnails.
//
// Files used to live in the literal "/tmp", which is not guaranteed to survive a device restart
// (and was the reason photos came back as grey boxes and had to be downloaded again). They now live
// in the app's data folder (QDir::homePath() + "/media"), the same private, persistent place as the
// message database: it survives restart, logout and login, and is shared by the UI, the headless
// service and the Hub reply card (all three use the same home folder).
//
// Old "/tmp" files are still found and are copied here the first time they are needed, so images
// downloaded by earlier versions are not lost either. Only "Clear cache" (Settings) removes them.
namespace MediaCache {

inline QString dirPath()
{
    static QString cached;
    if (cached.isEmpty()) {
        QString p = QDir::homePath() + "/media";
        QDir().mkpath(p);
        // Last resort when the data folder is not writable: keep the old behaviour.
        cached = QDir(p).exists() ? p : QString("/tmp");
    }
    return cached;
}

inline QString pathFor(const QString &fileName)
{
    return dirPath() + "/" + fileName;
}

inline QString stripScheme(const QString &p)
{
    return p.startsWith("file://") ? p.mid(7) : p;
}

inline bool fileHasData(const QString &fsPath)
{
    QFileInfo fi(fsPath);
    return fi.exists() && fi.isFile() && fi.size() > 0;
}

// Copies a legacy "/tmp" file into the persistent folder. Returns the new path, or an empty string
// when the copy was not possible (the caller can keep using the old path then).
inline QString adoptLegacyFile(const QString &legacyFsPath)
{
    const QString base = QFileInfo(legacyFsPath).fileName();
    if (base.isEmpty()) return QString();
    const QString dest = pathFor(base);
    if (dest == legacyFsPath) return QString();
    if (fileHasData(dest)) return dest;
    if (QFile::copy(legacyFsPath, dest)) return dest;
    return QString();
}

// Turns a stored image path (with or without "file://") into one that exists on disk now:
//  - the file is still there: returned as is (a legacy "/tmp" file is moved into the cache first);
//  - the file is gone but the same name exists in the cache or in "/tmp": that one is returned;
//  - otherwise an empty string, so the caller downloads the picture again.
// The result keeps the "file://" prefix style of the input.
inline QString resolve(const QString &stored)
{
    if (stored.isEmpty()) return QString();
    const bool hadScheme = stored.startsWith("file://");
    const QString fs = stripScheme(stored);
    if (fs.isEmpty()) return QString();

    QString out;
    if (fileHasData(fs)) {
        out = fs;
        if (fs.startsWith("/tmp/")) {
            const QString moved = adoptLegacyFile(fs);
            if (!moved.isEmpty()) out = moved;
        }
    } else {
        const QString base = QFileInfo(fs).fileName();
        if (!base.isEmpty()) {
            const QString inCache = pathFor(base);
            const QString inTmp   = "/tmp/" + base;
            if (fileHasData(inCache)) {
                out = inCache;
            } else if (fileHasData(inTmp)) {
                const QString moved = adoptLegacyFile(inTmp);
                out = moved.isEmpty() ? inTmp : moved;
            }
        }
    }
    if (out.isEmpty()) return QString();
    return hadScheme ? ("file://" + out) : out;
}

// Cached sticker picture (png or gif) for a sticker id, or an empty string.
inline QString findSticker(qint64 stickerId)
{
    const QString name = QString("sticker_%1").arg(stickerId);
    static const char *exts[] = { ".png", ".gif", 0 };
    for (int i = 0; exts[i]; ++i) {
        const QString p = pathFor(name + QString::fromLatin1(exts[i]));
        if (fileHasData(p)) return p;
    }
    for (int i = 0; exts[i]; ++i) {
        const QString legacy = "/tmp/" + name + QString::fromLatin1(exts[i]);
        if (fileHasData(legacy)) {
            const QString moved = adoptLegacyFile(legacy);
            return moved.isEmpty() ? legacy : moved;
        }
    }
    return QString();
}

// True when the bytes start like a picture Qt/Cascades can show (JPEG, PNG, GIF, WebP, BMP).
// Used to refuse saving an HTML/JSON error body as if it were a photo.
inline bool looksLikeImage(const QByteArray &d)
{
    if (d.size() < 4) return false;
    const unsigned char c0 = (unsigned char)d[0];
    const unsigned char c1 = (unsigned char)d[1];
    const unsigned char c2 = (unsigned char)d[2];
    const unsigned char c3 = (unsigned char)d[3];
    if (c0 == 0xFF && c1 == 0xD8) return true;                              // JPEG
    if (c0 == 0x89 && c1 == 'P' && c2 == 'N' && c3 == 'G') return true;     // PNG
    if (c0 == 'G' && c1 == 'I' && c2 == 'F') return true;                   // GIF
    if (c0 == 'B' && c1 == 'M') return true;                                // BMP
    if (c0 == 'R' && c1 == 'I' && c2 == 'F' && c3 == 'F'
        && d.size() >= 12 && d.mid(8, 4) == "WEBP") return true;            // WebP
    return false;
}

} // namespace MediaCache

#endif // ZALO10_MEDIA_CACHE_HPP
