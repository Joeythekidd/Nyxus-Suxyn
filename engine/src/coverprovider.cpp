#include "coverprovider.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QImageWriter>
#include <QQuickTextureFactory>
#include <QRunnable>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>
#include <atomic>
#include <memory>

namespace {

// The work, on a pool thread. Kept apart from the response object (which
// the QML engine owns and deletes on the GUI thread) and talks to it only
// through a queued signal, so neither can outlive the other's use of it.
class CoverJob : public QObject, public QRunnable {
    Q_OBJECT
public:
    CoverJob(QString path, QSize req, std::shared_ptr<std::atomic<bool>> cancel)
        : m_path(std::move(path)), m_req(req), m_cancel(std::move(cancel)) {}
    void run() override
    {
        if (!m_cancel->load()) load();
        emit done(m_img, m_err);
    }
signals:
    void done(const QImage &img, const QString &err);
private:
    void load()
    {
        const QFileInfo fi(m_path);
        if (!fi.isFile()) { m_err = QStringLiteral("no such cover"); return; }

        const int edge = std::max(m_req.width(), m_req.height());
        const int tier = CoverProvider::tierFor(edge);

        QImage img;
        QString cached;
        if (tier > 0) {
            const QByteArray key = QCryptographicHash::hash(
                QStringLiteral("%1|%2|%3").arg(m_path).arg(fi.lastModified().toMSecsSinceEpoch()).arg(fi.size()).toUtf8(),
                QCryptographicHash::Sha1).toHex();
            cached = CoverProvider::cacheRoot() + QStringLiteral("/%1/").arg(tier)
                     + QString::fromLatin1(key) + QStringLiteral(".jpg");
            if (QFileInfo::exists(cached)) img.load(cached);
        }
        if (img.isNull()) {
            QImageReader r(m_path);
            r.setAutoTransform(true);
            const QSize full = r.size();
            if (tier > 0 && full.isValid() && std::min(full.width(), full.height()) > tier) {
                // Decode straight to the tier size: the short edge becomes
                // `tier`, so a square tile of up to that size is covered
                // without upscaling. JPEG decodes at a reduced DCT scale here,
                // which is most of the speed.
                QSize s = full.scaled(tier, tier, Qt::KeepAspectRatioByExpanding);
                r.setScaledSize(s);
                r.setQuality(100);   // smooth scaling, not nearest
                img = r.read();
                if (!img.isNull() && !m_cancel->load()) {
                    QDir().mkpath(QFileInfo(cached).absolutePath());
                    QSaveFile out(cached);   // temp + rename: never a half file
                    if (out.open(QIODevice::WriteOnly)) {
                        QImageWriter w(&out, "jpg");
                        w.setQuality(92);
                        w.setOptimizedWrite(true);
                        const QImage rgb = img.hasAlphaChannel()
                            ? img.convertToFormat(QImage::Format_RGB32) : img;
                        if (w.write(rgb)) out.commit(); else out.cancelWriting();
                    }
                }
            } else {
                img = r.read();       // already small enough, or original asked for
            }
            if (img.isNull()) { m_err = r.errorString(); return; }
        }
        if (m_cancel->load()) return;

        // Hand over exactly what is drawn: the short edge equal to the
        // requested size, so the tile samples the texture 1:1 instead of
        // letting the GPU shrink it with bilinear filtering.
        if (m_req.isValid() && edge > 0
            && std::min(img.width(), img.height()) > edge) {
            img = img.scaled(QSize(edge, edge), Qt::KeepAspectRatioByExpanding,
                             Qt::SmoothTransformation);
        }
        m_img = img.convertToFormat(img.hasAlphaChannel() ? QImage::Format_ARGB32_Premultiplied
                                                          : QImage::Format_RGB32);
    }

    QString m_path;
    QSize m_req;
    std::shared_ptr<std::atomic<bool>> m_cancel;
    QImage m_img;
    QString m_err;
};

class CoverResponse : public QQuickImageResponse {
public:
    CoverResponse(const QString &path, QSize req, QThreadPool *pool)
    {
        auto *job = new CoverJob(path, req, m_cancel);
        connect(job, &CoverJob::done, this, [this](const QImage &img, const QString &err) {
            m_img = img; m_err = err;
            emit finished();
        }, Qt::QueuedConnection);
        pool->start(job);
    }
    QQuickTextureFactory *textureFactory() const override
    {
        return QQuickTextureFactory::textureFactoryForImage(m_img);
    }
    QString errorString() const override { return m_err; }
    void cancel() override { m_cancel->store(true); }
private:
    std::shared_ptr<std::atomic<bool>> m_cancel = std::make_shared<std::atomic<bool>>(false);
    QImage m_img;
    QString m_err;
};

} // namespace

CoverProvider::CoverProvider()
    : QQuickAsyncImageProvider()
{
    // Three workers at low priority: enough to fill a screen of tiles quickly,
    // not enough to compete with audio decode or the render thread.
    m_pool.setMaxThreadCount(3);
    m_pool.setThreadPriority(QThread::LowPriority);
}

int CoverProvider::tierFor(int edge)
{
    if (edge <= 0) return 0;        // no size asked = original
    if (edge <= 160) return 160;
    if (edge <= 512) return 512;
    return 0;                       // original
}

QString CoverProvider::cacheRoot()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
           + QStringLiteral("/nyxus/media-art-sized");
}

QQuickImageResponse *CoverProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    // The id arrives percent-encoded (MediaArt.qml encodes the path so '#',
    // '?' and '%' in file names survive the URL).
    const QString path = QUrl::fromPercentEncoding(id.toUtf8());
    return new CoverResponse(path, requestedSize, &m_pool);
}

#include "coverprovider.moc"
