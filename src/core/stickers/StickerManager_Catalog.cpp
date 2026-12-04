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

bool StickerManager::catalogLoaded() const { return m_catalogLoaded; }

QVariantList StickerManager::catalog() const
{
    QVariantList out;
    for (int i = 0; i < m_catalog.size(); ++i) {
        QVariantMap m = m_catalog.at(i).toMap();
        QString id = m.value("id").toString();
        m["installed"]  = isInstalled(id);
        m["installing"] = m_installing.contains(id);
        m["preview"]    = previewPathFor(id);
        out.append(m);
    }
    return out;
}

bool StickerManager::applyCatalogJson(const QByteArray &raw)
{
    QVariantMap root = jsonToMap(raw);
    QVariantList packs = root.value("packs").toList();
    if (packs.isEmpty()) return false;

    QVariantList cat;
    QMap<QString, QStringList> files;
    for (int i = 0; i < packs.size(); ++i) {
        QVariantMap p = packs.at(i).toMap();
        QString id = p.value("id").toString();
        if (!isSafeName(id)) continue;

        QStringList fl;
        QVariantList fv = p.value("files").toList();
        for (int j = 0; j < fv.size(); ++j) {
            QString name = fv.at(j).toString();
            if (isSafeName(name) && isImageName(name)) fl.append(name);
        }
        if (fl.isEmpty()) continue;

        QVariantMap c;
        c["id"]       = id;
        c["name"]     = p.value("name", id).toString();
        c["count"]    = fl.size();
        c["size"]     = p.value("size").toLongLong();
        c["animated"] = p.value("animated").toBool();
        cat.append(c);
        files.insert(id, fl);
    }
    if (cat.isEmpty()) return false;

    m_catalog = cat;
    m_files = files;
    m_catalogLoaded = true;
    return true;
}

void StickerManager::loadCatalogFromCache()
{
    QFile f(rootDir() + "/catalog.json");
    if (!f.open(QIODevice::ReadOnly)) return;
    QByteArray raw = f.readAll();
    f.close();
    applyCatalogJson(raw);
}

void StickerManager::fetchCatalog()
{
    for (int i = 0; i < m_queue.size(); ++i) {
        if (m_queue.at(i).kind == JobCatalog) return;   // already queued
    }
    if (m_busy && m_current.kind == JobCatalog) return;

    Job j;
    j.kind = JobCatalog;
    j.mirror = false;
    QList<Job> one;
    one.append(j);
    enqueueFront(one);
    startNext();
}

void StickerManager::queuePreviews()
{
    QDir().mkpath(previewDir());
    for (int i = 0; i < m_catalog.size(); ++i) {
        QString id = m_catalog.at(i).toMap().value("id").toString();
        if (isInstalled(id) || !previewPathFor(id).isEmpty()) continue;
        QStringList fl = m_files.value(id);
        if (fl.isEmpty()) continue;

        bool queued = false;
        for (int q = 0; q < m_queue.size(); ++q) {
            if (m_queue.at(q).kind == JobPreview && m_queue.at(q).packId == id) { queued = true; break; }
        }
        if (queued || (m_busy && m_current.kind == JobPreview && m_current.packId == id)) continue;

        Job j;
        j.kind   = JobPreview;
        j.packId = id;
        j.file   = fl.at(0);
        j.dest   = previewDir() + "/" + id + "." + extOf(fl.at(0));
        j.mirror = false;
        m_queue.append(j);
    }
    startNext();
}

// install

void StickerManager::installPack(const QString &packId)
{
    if (!isSafeName(packId) || isInstalled(packId) || m_installing.contains(packId)) return;
    if (!m_files.contains(packId)) {
        emit packFailed(packId, "Sticker list is not loaded yet. Reopen the Shop and try again.");
        return;
    }

    QString dir = packDir(packId);
    QDir().mkpath(dir);

    QStringList files = m_files.value(packId);
    QList<Job> jobs;
    int already = 0;
    for (int i = 0; i < files.size(); ++i) {
        QString dest = dir + "/" + files.at(i);
        QFileInfo fi(dest);
        if (fi.exists() && fi.size() > 0) { ++already; continue; }   // left over from an interrupted install
        Job j;
        j.kind   = JobInstall;
        j.packId = packId;
        j.file   = files.at(i);
        j.dest   = dest;
        j.mirror = false;
        jobs.append(j);
    }

    m_installing.insert(packId);
    m_installTotal[packId] = files.size();
    m_installDone[packId]  = already;
    emit packProgress(packId, already, files.size());

    if (jobs.isEmpty()) {
        QFile mark(dir + "/" + COMPLETE_MARK);
        if (mark.open(QIODevice::WriteOnly)) mark.close();
        m_installing.remove(packId);
        emit packInstalled(packId);
        emit installedChanged();
        return;
    }
    enqueueFront(jobs);
    startNext();
}

void StickerManager::failPack(const QString &packId, const QString &error)
{
    QList<Job> keep;
    for (int i = 0; i < m_queue.size(); ++i) {
        if (!(m_queue.at(i).kind == JobInstall && m_queue.at(i).packId == packId)) keep.append(m_queue.at(i));
    }
    m_queue = keep;
    m_installing.remove(packId);
    emit packFailed(packId, error);
}

// queue

void StickerManager::enqueueFront(const QList<Job> &jobs)
{
    m_queue = jobs + m_queue;
}

void StickerManager::startNext()
{
    if (m_busy || m_queue.isEmpty()) return;
    Job j = m_queue.takeFirst();
    startJob(j);
}

void StickerManager::startJob(const Job &job)
{
    m_current = job;
    m_busy = true;

    QString rel;
    if (job.kind == JobCatalog) {
        rel = QString::fromLatin1(CATALOG_REL) + "?t=" + QString::number(QDateTime::currentMSecsSinceEpoch());
    } else {
        rel = "Zalo10/" + enc(job.packId) + "/" + enc(job.file);
    }
    m_reply = m_net->get(makeRequest(urlFor(rel, job.mirror)));
    connect(m_reply, SIGNAL(sslErrors(QList<QSslError>)), this, SLOT(onSslErrors(QList<QSslError>)));
    connect(m_reply, SIGNAL(finished()), this, SLOT(onJobFinished()));
}

void StickerManager::onSslErrors(const QList<QSslError> &errors)
{
    Q_UNUSED(errors);
    QNetworkReply *r = qobject_cast<QNetworkReply*>(sender());
    if (r) r->ignoreSslErrors();
}

void StickerManager::onJobFinished()
{
    QNetworkReply *r = qobject_cast<QNetworkReply*>(sender());
    if (!r) return;
    if (r != m_reply) { r->deleteLater(); return; }
    m_reply = 0;

    int status = r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    bool ok = (r->error() == QNetworkReply::NoError) && (status == 0 || status == 200);
    QByteArray data = r->readAll();
    QString err = r->errorString();
    r->deleteLater();
    if (ok && data.isEmpty()) { ok = false; err = "Empty response"; }

    if (!ok && !m_current.mirror) {
        qWarning() << "[Stickers] download failed on GitHub raw, retrying via jsDelivr:" << m_current.file << err;
        Job retry = m_current;
        retry.mirror = true;
        startJob(retry);
        return;
    }
    finishCurrent(ok, data, err);
}

void StickerManager::finishCurrent(bool ok, const QByteArray &data, const QString &error)
{
    Job job = m_current;
    m_busy = false;

    if (job.kind == JobCatalog) {
        if (ok && applyCatalogJson(data)) {
            QDir().mkpath(rootDir());
            writeFileAtomic(rootDir() + "/catalog.json", data);
            emit catalogReady();
            queuePreviews();
        } else {
            emit catalogFailed(ok ? QString("The sticker list is invalid.") : error);
        }
    } else if (job.kind == JobPreview) {
        if (ok && writeFileAtomic(job.dest, data)) emit previewReady(job.packId, "file://" + job.dest);
    } else if (job.kind == JobBrowse) {
        if (ok && writeFileAtomic(job.dest, data)) emit browseReady(job.packId, job.file, "file://" + job.dest);
    } else if (m_installing.contains(job.packId)) {
        if (!ok) {
            failPack(job.packId, error);
        } else if (!writeFileAtomic(job.dest, data)) {
            failPack(job.packId, "Could not save the sticker to storage.");
        } else {
            int done = m_installDone.value(job.packId) + 1;
            int total = m_installTotal.value(job.packId);
            m_installDone[job.packId] = done;
            emit packProgress(job.packId, done, total);
            if (done >= total) {
                QFile mark(packDir(job.packId) + "/" + COMPLETE_MARK);
                if (mark.open(QIODevice::WriteOnly)) mark.close();
                m_installing.remove(job.packId);
                removeDirRecursive(browseDir(job.packId));
                emit packInstalled(job.packId);
                emit installedChanged();
            }
        }
    }
    startNext();
}
