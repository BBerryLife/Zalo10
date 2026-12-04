#include "core/stickers/StickerManager.hpp"

#include <QScriptEngine>
#include <QScriptValue>
#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QSslConfiguration>
#include <QSslSocket>
#include <QSettings>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QUrl>
#include <QDateTime>
#include <QDebug>

#include "utils/json/ZaloMessageJson.hpp"
#include "utils/ZaloNetworkManager.hpp"
#include "core/stickers/StickerManagerInternal.hpp"

using namespace stickerutil;

StickerManager::StickerManager(QObject *parent)
    : QObject(parent), m_net(new ZaloNetworkAccessManager(this)), m_reply(0), m_busy(false),
      m_catalogLoaded(false)
{
    m_current.kind = JobCatalog;
    m_current.mirror = false;
    loadCatalogFromCache();
}

// paths

QString StickerManager::rootDir()    { return QDir::homePath() + "/stickers"; }
QString StickerManager::previewDir() { return rootDir() + "/_preview"; }
QString StickerManager::packDir(const QString &packId) { return rootDir() + "/" + packId; }
QString StickerManager::browseDir(const QString &packId) { return previewDir() + "/pk_" + packId; }

// Names come from the downloaded manifest: never let them leave the sticker folder.
bool StickerManager::isSafeName(const QString &name)
{
    if (name.isEmpty() || name.length() > 120) return false;
    if (name.contains('/') || name.contains('\\') || name.contains(':')) return false;
    if (name.startsWith('.') || name.startsWith('_')) return false;
    return true;
}

bool StickerManager::isGifName(const QString &name) { return extOf(name) == "gif"; }

QString StickerManager::urlFor(const QString &relPath, bool mirror)
{
    return QString::fromLatin1(mirror ? FALLBACK_BASE : PRIMARY_BASE) + relPath;
}

void StickerManager::removeDirRecursive(const QString &path)
{
    QDir d(path);
    if (!d.exists()) return;
    QFileInfoList entries = d.entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot | QDir::Hidden);
    for (int i = 0; i < entries.size(); ++i) {
        if (entries.at(i).isDir()) removeDirRecursive(entries.at(i).absoluteFilePath());
        else QFile::remove(entries.at(i).absoluteFilePath());
    }
    QDir().rmdir(path);
}

// installed packs

QStringList StickerManager::installedIds() const
{
    QStringList out;
    QDir root(rootDir());
    QStringList dirs = root.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (int i = 0; i < dirs.size(); ++i) {
        if (!isSafeName(dirs.at(i))) continue;   // also skips "_preview"
        if (QFile::exists(packDir(dirs.at(i)) + "/" + COMPLETE_MARK)) out.append(dirs.at(i));
    }
    return out;
}

QStringList StickerManager::orderedInstalledIds() const
{
    QStringList installed = installedIds();
    QSettings s("BerryLife", "Zalo10");
    QStringList saved = s.value("stickers/order").toStringList();

    QStringList out;
    for (int i = 0; i < saved.size(); ++i) {
        if (installed.contains(saved.at(i)) && !out.contains(saved.at(i))) out.append(saved.at(i));
    }
    // Packs installed after the order was last saved go at the end, A-Z.
    QMap<QString, QString> rest;
    for (int i = 0; i < installed.size(); ++i) {
        if (!out.contains(installed.at(i))) rest.insert(installed.at(i).toLower(), installed.at(i));
    }
    for (QMap<QString, QString>::const_iterator it = rest.constBegin(); it != rest.constEnd(); ++it)
        out.append(it.value());
    return out;
}

bool StickerManager::isInstalled(const QString &packId) const
{
    return isSafeName(packId) && QFile::exists(packDir(packId) + "/" + COMPLETE_MARK);
}

bool StickerManager::isInstalling(const QString &packId) const
{
    return m_installing.contains(packId);
}

QVariantList StickerManager::stickersOf(const QString &packId) const
{
    QVariantList out;
    if (!isSafeName(packId)) return out;
    QString dir = packDir(packId);

    QStringList names;
    if (m_files.contains(packId)) {
        QStringList listed = m_files.value(packId);
        for (int i = 0; i < listed.size(); ++i) {
            if (QFile::exists(dir + "/" + listed.at(i))) names.append(listed.at(i));
        }
    } else {
        QStringList all = QDir(dir).entryList(QDir::Files, QDir::Name);
        for (int i = 0; i < all.size(); ++i) {
            if (isImageName(all.at(i))) names.append(all.at(i));
        }
    }
    for (int i = 0; i < names.size(); ++i) {
        QVariantMap m;
        QString path = dir + "/" + names.at(i);
        m["path"]  = path;
        m["url"]   = "file://" + path;
        m["file"]  = names.at(i);
        m["isGif"] = isGifName(names.at(i));
        out.append(m);
    }
    return out;
}

QVariantList StickerManager::packStickers(const QString &packId) const
{
    if (!isSafeName(packId)) return QVariantList();
    if (isInstalled(packId)) return stickersOf(packId);

    QVariantList out;
    QStringList names = m_files.value(packId);
    QString dir = browseDir(packId);
    for (int i = 0; i < names.size(); ++i) {
        QString path = dir + "/" + names.at(i);
        QFileInfo fi(path);
        bool have = fi.exists() && fi.size() > 0;
        QVariantMap m;
        m["path"]  = have ? path : QString();
        m["url"]   = have ? QString("file://" + path) : QString();
        m["file"]  = names.at(i);
        m["isGif"] = isGifName(names.at(i));
        out.append(m);
    }
    return out;
}

void StickerManager::browsePack(const QString &packId)
{
    if (!isSafeName(packId) || isInstalled(packId) || !m_files.contains(packId)) return;
    cancelBrowse(packId);   // never queue a file twice

    QString dir = browseDir(packId);
    QDir().mkpath(dir);
    QStringList names = m_files.value(packId);
    QList<Job> jobs;
    for (int i = 0; i < names.size(); ++i) {
        QString dest = dir + "/" + names.at(i);
        QFileInfo fi(dest);
        if (fi.exists() && fi.size() > 0) continue;
        if (m_busy && m_current.kind == JobBrowse && m_current.packId == packId && m_current.file == names.at(i)) continue;
        Job j;
        j.kind   = JobBrowse;
        j.packId = packId;
        j.file   = names.at(i);
        j.dest   = dest;
        j.mirror = false;
        jobs.append(j);
    }
    if (jobs.isEmpty()) return;
    enqueueFront(jobs);
    startNext();
}

void StickerManager::cancelBrowse(const QString &packId)
{
    QList<Job> keep;
    for (int i = 0; i < m_queue.size(); ++i) {
        if (!(m_queue.at(i).kind == JobBrowse && m_queue.at(i).packId == packId)) keep.append(m_queue.at(i));
    }
    m_queue = keep;
}

QString StickerManager::firstStickerPath(const QString &packId) const
{
    QVariantList l = stickersOf(packId);
    if (l.isEmpty()) return QString();
    return l.at(0).toMap().value("url").toString();
}

QVariantList StickerManager::installedPacks() const
{
    QVariantList out;
    QSettings s("BerryLife", "Zalo10");
    QStringList disabled = s.value("stickers/disabled").toStringList();
    QStringList ids = orderedInstalledIds();
    for (int i = 0; i < ids.size(); ++i) {
        QVariantMap m;
        m["id"]      = ids.at(i);
        m["name"]    = ids.at(i);
        m["enabled"] = !disabled.contains(ids.at(i));
        m["thumb"]   = firstStickerPath(ids.at(i));
        m["count"]   = stickersOf(ids.at(i)).size();
        out.append(m);
    }
    return out;
}

QVariantList StickerManager::enabledPacks() const
{
    QVariantList all = installedPacks();
    QVariantList out;
    for (int i = 0; i < all.size(); ++i) {
        if (all.at(i).toMap().value("enabled").toBool()) out.append(all.at(i));
    }
    return out;
}

void StickerManager::setPackEnabled(const QString &packId, bool enabled)
{
    if (!isInstalled(packId)) return;
    QSettings s("BerryLife", "Zalo10");
    QStringList disabled = s.value("stickers/disabled").toStringList();
    if (enabled) disabled.removeAll(packId);
    else if (!disabled.contains(packId)) disabled.append(packId);
    s.setValue("stickers/disabled", disabled);
    s.sync();
    emit installedChanged();
}

void StickerManager::savePackOrder(const QVariantList &orderedIds)
{
    QStringList installed = installedIds();
    QStringList order;
    for (int i = 0; i < orderedIds.size(); ++i) {
        QString id = orderedIds.at(i).toString();
        if (installed.contains(id) && !order.contains(id)) order.append(id);
    }
    QSettings s("BerryLife", "Zalo10");
    s.setValue("stickers/order", order);
    s.sync();
    emit installedChanged();
}

void StickerManager::removePack(const QString &packId)
{
    if (!isSafeName(packId) || m_installing.contains(packId)) return;
    removeDirRecursive(packDir(packId));

    QSettings s("BerryLife", "Zalo10");
    QStringList order = s.value("stickers/order").toStringList();
    QStringList disabled = s.value("stickers/disabled").toStringList();
    order.removeAll(packId);
    disabled.removeAll(packId);
    s.setValue("stickers/order", order);
    s.setValue("stickers/disabled", disabled);
    s.sync();

    emit packRemoved(packId);
    emit installedChanged();
    queuePreviews();   // the Shop card needs its preview again
}

// catalog

QString StickerManager::previewPathFor(const QString &packId) const
{
    if (isInstalled(packId)) {
        QString p = firstStickerPath(packId);
        if (!p.isEmpty()) return p;
    }
    const char *exts[] = { "png", "gif", "jpg", "jpeg", "webp" };
    for (int i = 0; i < 5; ++i) {
        QString p = previewDir() + "/" + packId + "." + exts[i];
        if (QFileInfo(p).exists() && QFileInfo(p).size() > 0) return "file://" + p;
    }
    return QString();
}
