#include "mediaengine.h"
#include "smartrules.h"
#include <QImage>
#include <QSet>
#include <QDateTime>
#include <QCryptographicHash>

#include <QStandardPaths>
#include <QDir>
#include <QSqlQuery>
#include <QSqlError>
#include <QRandomGenerator>
#include <utility>
#include <QDate>
#include <QDebug>
#include <QFile>
#include <QFileInfo>
#include <QDir>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QUrl>
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QPointer>
#include <QHash>
#include <algorithm>

// Measurement only (see standalone/devhooks.cpp): how long the GUI thread
// spends taking delivery of a result.
static bool timingOn()
{
    static const bool on = qEnvironmentVariableIsSet("NYXUS_MEDIA_TIMING");
    return on;
}

// ── TrackModel ───────────────────────────────────────────────────────
TrackModel::TrackModel(QObject *parent) : QAbstractListModel(parent)
{
    // Refresh when the library changes underneath us -- a scan finishing or a
    // genre import must not leave an open view showing the old rows.
    connect(&sharedLibrary(), &Library::changed, this, &TrackModel::reload);
    connect(&sharedLibrary(), &Library::lovedChanged, this,
            [this](const QString &path, bool loved) {
        if (m_scope == "smart") { reload(); return; }     // a heart can change what the rules match
        for (int i = 0; i < m_rows.size(); ++i) {
            if (m_rows[i].path != path) continue;
            if (m_scope == "loved" && !loved) {
                beginRemoveRows({}, i, i);
                m_rows.removeAt(i);
                endRemoveRows();
                emit countChanged();
                return;
            }
            if (m_rows[i].loved == loved) return;
            m_rows[i].loved = loved;
            const QModelIndex ix = index(i);
            emit dataChanged(ix, ix, {LovedRole});
            return;
        }
        if (m_scope == "loved" && loved)
            reload();
    });
    // History views follow listening as it happens.
    connect(&sharedLibrary(), &Library::playRecorded, this, [this](const QString &) {
        if (m_scope == "recent" || m_scope == "mostplayed" || m_scope == "smart") reload();
    });
    connect(&sharedLibrary(), &Library::playlistsChanged, this, [this] {
        if (m_scope == "playlist" || m_scope == "smart") reload();
    });
}

void TrackModel::componentComplete()
{
    m_ready = true;
    reload();
}

int TrackModel::rowCount(const QModelIndex &) const { return int(m_rows.size()); }

QHash<int, QByteArray> TrackModel::roleNames() const
{
    return {{PathRole,"path"},{TitleRole,"title"},{ArtistRole,"artist"},
            {AlbumRole,"album"},{GenreRole,"genre"},{ArtRole,"art"},
            {DurationRole,"duration"},{KeptRole,"kept"},{LovedRole,"loved"},
            {PlaysRole,"plays"},{LastPlayedRole,"lastPlayed"}};
}

QVariant TrackModel::data(const QModelIndex &i, int role) const
{
    if (i.row() < 0 || i.row() >= m_rows.size()) return {};
    const TrackRow &r = m_rows.at(i.row());
    switch (role) {
    case PathRole: return r.path;
    case TitleRole: return r.title;
    case ArtistRole: return r.artist;
    case AlbumRole: return r.album;
    case GenreRole: return r.genre.isEmpty() ? QStringLiteral("Untagged") : r.genre;
    case ArtRole: return r.art;
    case DurationRole: return r.duration;
    case KeptRole: return r.kept;
    case LovedRole: return r.loved;
    case PlaysRole: return r.plays;
    case LastPlayedRole: return r.lastPlayed;
    }
    return {};
}

QVariantMap TrackModel::get(int row) const
{
    QVariantMap m;
    if (row < 0 || row >= m_rows.size()) return m;
    const TrackRow &r = m_rows.at(row);
    m["path"]=r.path; m["title"]=r.title; m["artist"]=r.artist;
    m["album"]=r.album; m["genre"]=r.genre.isEmpty()?QStringLiteral("Untagged"):r.genre;
    m["art"]=r.art; m["duration"]=r.duration; m["kept"]=r.kept; m["loved"]=r.loved;
    m["plays"]=r.plays; m["lastPlayed"]=r.lastPlayed;
    return m;
}

QStringList TrackModel::paths() const
{
    QStringList out; out.reserve(m_rows.size());
    for (const auto &r : m_rows) out << r.path;
    return out;
}

void TrackModel::setSortKey(const QString &s) { if (m_sort==s) return; m_sort=s; if (!m_ready) { emit sortChanged(); return; } emit sortChanged(); reload(); }
void TrackModel::setFilter(const QString &f) { if (m_filter==f) return; m_filter=f; if (!m_ready) { emit filterChanged(); return; } emit filterChanged(); reload(); }
void TrackModel::setScope(const QString &s) { if (m_scope==s) return; m_scope=s; if (!m_ready) { emit scopeChanged(); return; } emit scopeChanged(); reload(); }
void TrackModel::setScopeValue(const QString &v) { if (m_scopeValue==v) return; m_scopeValue=v; if (!m_ready) { emit scopeChanged(); return; } emit scopeChanged(); reload(); }

void TrackModel::reload()
{
    // ORDER BY in SQLite, not a JS sort in the UI. "alphabetical order and
    // by artist" is now an index lookup rather than re-sorting a 15,000
    // element JS array on the thread that draws frames.
    // Every column is qualified with t. -- art_override is joined in below and
    // carries its own artist/album, so a bare name is ambiguous.
    QString order = "t.title COLLATE NOCASE ASC";
    if (m_sort == "artist") order = "t.artist COLLATE NOCASE ASC, t.album COLLATE NOCASE ASC, t.title COLLATE NOCASE ASC";
    else if (m_sort == "album") order = "t.album COLLATE NOCASE ASC, t.title COLLATE NOCASE ASC";
    else if (m_sort == "recent") order = (m_scope == "loved")
        ? "l.loved_at DESC" : "t.mtime DESC";
    else if (m_sort == "genre") order = "t.genre COLLATE NOCASE ASC, t.artist COLLATE NOCASE ASC, t.title COLLATE NOCASE ASC";

    // History views mean their order: "recently played" sorted A-Z is not
    // recently played any more.
    if (m_scope == "recent") order = "p.last DESC";
    else if (m_scope == "mostplayed") order = "p.n DESC, p.last DESC";
    else if (m_scope == "playlist")
        order = "(SELECT MIN(pos) FROM playlist_items i WHERE i.playlist_id = "
                + QString::number(m_scopeValue.toLongLong()) + " AND i.path = t.path) ASC";

    QStringList where;
    QVariantList binds;
    int smartLimit = 0;
    if (m_scope == "smart") {
        // The playlist's rules, looked up fresh on every load: live by construction.
        QSqlQuery rq(sharedLibrary().db());
        rq.prepare("SELECT rules FROM smart_playlists WHERE id = ?");
        rq.addBindValue(m_scopeValue.toLongLong());
        smart::Built sb;
        if (rq.exec() && rq.next()) sb = smart::build(smart::parse(rq.value(0).toString().toUtf8()));
        if (!sb.error.isEmpty() || sb.where.isEmpty()) where << "0";
        else { where << sb.where; binds = sb.binds; order = sb.order; smartLimit = sb.limit; }
    }
    else if (m_scope == "artist" && !m_scopeValue.isEmpty()) { where << "t.artist = ?"; binds << m_scopeValue; }
    else if (m_scope == "album" && !m_scopeValue.isEmpty()) { where << "t.album = ?"; binds << m_scopeValue; }
    else if (m_scope == "genre" && !m_scopeValue.isEmpty()) {
        if (m_scopeValue == "Untagged") where << "(t.genre IS NULL OR t.genre = '')";
        else { where << "t.genre = ?"; binds << m_scopeValue; }
    } else if (m_scope == "kept") { where << "t.kept = 1"; }
    else if (m_scope == "loved") { where << "l.path IS NOT NULL"; }
    else if (m_scope == "folder" && !m_scopeValue.isEmpty()) {
        where << "t.path LIKE ?";
        binds << m_scopeValue + QStringLiteral("%");
    }
    else if (m_scope == "recent") { where << "p.last IS NOT NULL"; }
    else if (m_scope == "mostplayed") { where << "p.n IS NOT NULL"; }
    else if (m_scope == "playlist") {
        where << "t.path IN (SELECT path FROM playlist_items WHERE playlist_id = ?)";
        binds << m_scopeValue.toLongLong();
    }
    if (!m_filter.trimmed().isEmpty()) {
        where << "(t.title LIKE ? OR t.artist LIKE ? OR t.album LIKE ? OR t.genre LIKE ?)";
        const QString like = "%" + m_filter.trimmed() + "%";
        binds << like << like << like << like;
    }
    // The art fallback chain (override, embedded, album sibling) lives in
    // Library::trackSelectSql() so the queue and the remote draw the same
    // cover as this grid. Measured on this library: 79% of embedded covers
    // were 120x120 thumbnails, which is why the override table exists.
    QString sql = Library::trackSelectSql();
    if (!where.isEmpty()) sql += " WHERE " + where.join(" AND ");
    sql += " ORDER BY " + order;
    if (smartLimit > 0) sql += " LIMIT " + QString::number(smartLimit);

    // Off the GUI thread. The rows on screen stay until the new ones arrive,
    // so a re-sort or a search never blanks the grid in between.
    const quint64 gen = ++(*m_latest);
    if (!m_loading) { m_loading = true; emit loadingChanged(); }
    auto latest = m_latest;
    QPointer<TrackModel> self(this);
    LibraryReader::instance().post([sql, binds, gen, latest, self](QSqlDatabase &db) {
        if (latest->load() != gen) return;            // overtaken before it ran
        QVector<TrackRow> rows;
        QSqlQuery q(db);
        q.setForwardOnly(true);
        q.prepare(sql);
        for (const auto &b : binds) q.addBindValue(b);
        if (q.exec()) {
            while (q.next()) {
                rows.push_back(Library::rowFrom(q));
                if ((rows.size() & 1023) == 0 && latest->load() != gen) return;
            }
        } else {
            qWarning() << "TrackModel:" << q.lastError().text();
        }
        if (latest->load() != gen) return;
        QMetaObject::invokeMethod(QCoreApplication::instance(),
            [self, gen, rows = std::move(rows)]() mutable {
                if (self) self->applyRows(gen, std::move(rows));
            }, Qt::QueuedConnection);
    });
}

void TrackModel::applyRows(quint64 gen, QVector<TrackRow> rows)
{
    if (gen != m_latest->load()) return;              // a newer one is coming
    if (m_loading) { m_loading = false; emit loadingChanged(); }

    // Same songs in the same order (a rescan that found nothing new, a heart
    // elsewhere): update in place. A reset would rebuild every delegate and
    // throw the reader back to the top of the list.
    bool samePaths = rows.size() == m_rows.size();
    for (qsizetype i = 0; samePaths && i < rows.size(); ++i)
        samePaths = rows.at(i).path == m_rows.at(i).path;
    if (samePaths) {
        qsizetype first = -1, last = -1;
        for (qsizetype i = 0; i < rows.size(); ++i) {
            const TrackRow &a = rows.at(i), &b = m_rows.at(i);
            if (a.title != b.title || a.artist != b.artist || a.album != b.album
                || a.genre != b.genre || a.art != b.art || a.duration != b.duration
                || a.kept != b.kept || a.loved != b.loved || a.plays != b.plays
                || a.lastPlayed != b.lastPlayed) {
                if (first < 0) first = i;
                last = i;
            }
        }
        m_rows = std::move(rows);
        if (first >= 0) emit dataChanged(index(int(first)), index(int(last)));
        return;
    }
    QElapsedTimer t; t.start();
    beginResetModel();
    m_rows = std::move(rows);
    endResetModel();
    emit countChanged();
    if (timingOn()) qInfo().noquote() << "[timing] track list applied," << m_rows.size() << "rows," << t.elapsed() << "ms on the GUI thread";
}

// ── MediaEngine ──────────────────────────────────────────────────────
MediaEngine::MediaEngine(QObject *parent) : QObject(parent), m_lib(sharedLibrary())
{
    refreshStats();

    // Counts are refreshed when the file underneath changes, whoever changed
    // it. Debounced because a batch of genre writes lands as many small
    // touches, and only the stats are recomputed -- reloading the track model
    // here would reset the list under the reader's cursor mid-scroll.
    m_statsDebounce.setSingleShot(true);
    m_statsDebounce.setInterval(1200);
    connect(&m_statsDebounce, &QTimer::timeout, this, &MediaEngine::refreshStats);

    const QString db = m_lib.dbPath();
    // The database is in WAL mode, so a commit lands in library.db-wal and
    // leaves the .db file untouched for a long time. Watching only the .db
    // silently never fires. The directory is watched too so the -wal can be
    // picked up when SQLite creates or replaces it.
    const QFileInfo dbi(db);
    if (dbi.dir().exists()) m_watch.addPath(dbi.absolutePath());
    for (const QString &p : { db, db + QStringLiteral("-wal") })
        if (QFile::exists(p)) m_watch.addPath(p);

    // Hearts and listens can change from the queue or the D-Bus remote, not
    // only from a QML call into this object.
    connect(&m_lib, &Library::lovedChanged, this, [this] { refreshStats(); });
    connect(&m_lib, &Library::playRecorded, this, [this] { m_statsDebounce.start(); });
    connect(&m_lib, &Library::playlistsChanged, this, &MediaEngine::playlistsChanged);

    const auto rearm = [this, db] {
        for (const QString &p : { db, db + QStringLiteral("-wal") })
            if (QFile::exists(p) && !m_watch.files().contains(p)) m_watch.addPath(p);
        m_statsDebounce.start();
    };
    connect(&m_watch, &QFileSystemWatcher::fileChanged, this, rearm);
    connect(&m_watch, &QFileSystemWatcher::directoryChanged, this, rearm);
}

MediaEngine::~MediaEngine()
{
    stopScan();
}

// Called on the way out. This used to be quit() + wait(3000) and nothing else:
// quit() cannot interrupt ScanWorker::run(), so a scan still busy after 3 s
// (12-09: blocked on the library's write lock held by a second copy of the
// player) left a running QThread as this object's child, ~QObject deleted it,
// and Qt aborted the whole process with a core dump. Now the worker is told to
// stop (it checks between files and inside SQLite's busy wait), and a thread
// that still has not finished is never handed to ~QObject.
void MediaEngine::stopScan()
{
    if (!m_thread) return;
    QThread *t = m_thread;
    ScanWorker *w = m_worker;
    m_thread = nullptr; m_worker = nullptr; m_scanAgain = false;
    m_retryTimer.stop();
    if (w) w->requestCancel();
    t->quit();
    if (t->wait(kScanStopMs)) {
        delete w;        // its thread has finished; nothing else will touch it
        delete t;
        return;
    }
    // Only a filesystem that stopped answering mid-read gets here. Leave the
    // thread to end with the process rather than abort it: detach it so no
    // parent deletes it while it runs. Its signals went with this object.
    qWarning("MediaEngine: library scan did not stop within %d ms; leaving it to finish with the process",
             kScanStopMs);
    t->setParent(nullptr);
}

void MediaEngine::refreshStats()
{
    const auto one = [&](const QString &sql) {
        const auto rows = m_lib.query(sql);
        return rows.isEmpty() ? 0 : rows.first().toMap().value("n").toInt();
    };
    m_tracks  = one("SELECT COUNT(*) AS n FROM tracks");
    // Counted the way the Albums and Artists pages group them, so the sidebar
    // and the page header agree (they said 4,437 vs 8,547 albums before).
    m_albums  = one("SELECT COUNT(*) AS n FROM (SELECT 1 FROM tracks WHERE album <> '' "
                    "GROUP BY album COLLATE NOCASE, artist COLLATE NOCASE)");
    m_artists = one("SELECT COUNT(*) AS n FROM (SELECT 1 FROM tracks WHERE artist <> '' "
                    "GROUP BY artist COLLATE NOCASE)");
    m_genres  = one("SELECT COUNT(DISTINCT genre) AS n FROM tracks WHERE genre <> ''");
    m_loved   = one("SELECT COUNT(*) AS n FROM loved WHERE path IN (SELECT path FROM tracks)");
    m_played  = one("SELECT COUNT(DISTINCT path) AS n FROM plays WHERE path IN (SELECT path FROM tracks)");
    const auto likeCount = [&](const QString &prefix) {
        const auto rows = m_lib.query(
            "SELECT COUNT(*) AS n FROM tracks WHERE path LIKE ?",
            {prefix + QStringLiteral("%")});
        return rows.isEmpty() ? 0 : rows.first().toMap().value("n").toInt();
    };
    m_hooks = likeCount(crateDir(QStringLiteral("Hooks")) + QLatin1Char('/'));
    m_beats = likeCount(crateDir(QStringLiteral("Beats")) + QLatin1Char('/'));
    m_mixes = likeCount(crateDir(QStringLiteral("Mixes")) + QLatin1Char('/'));
    emit statsChanged();
}

QString MediaEngine::crateDir(const QString &name) const
{
    return QDir::homePath() + QStringLiteral("/Music/NYXUS ") + name;
}

void MediaEngine::scan(const QStringList &folders)
{
    if (m_scanning) return;
    // The previous scan has reported but its thread is still winding down.
    // Run this one as soon as it has ended, so there is never more than one
    // scan thread (and never a second one overwriting m_thread).
    if (m_thread) { m_scanAgain = true; m_scanAgainFolders = folders; return; }
    QStringList roots = folders;
    if (roots.isEmpty()) roots << QDir::homePath() + "/Music";
    const QString artDir = QDir::homePath() + "/.cache/nyxus/media-art";
    const QString keeps  = QDir::homePath() + "/Music/NYXUS Keeps";

    m_scanning = true; m_done = 0; m_total = 0;
    emit scanningChanged(); emit scanProgress();

    // Every handler below names ITS thread and worker (t, w), never the
    // members, so a late signal from one scan cannot act on another.
    auto *t = new QThread(this);
    auto *w = new ScanWorker(roots, keeps, m_lib.dbPath(), artDir);
    w->moveToThread(t);
    m_thread = t; m_worker = w;
    connect(t, &QThread::started, w, &ScanWorker::run);
    connect(w, &ScanWorker::progress, this, [this](int d, int total){
        m_done = d; m_total = total; emit scanProgress();
    });
    connect(w, &ScanWorker::finished, this, [this, t](int changed){
        m_scanning = false;
        emit scanningChanged();
        refreshStats();
        emit m_lib.changed();
        m_scanRetries = 0;
        emit scanFinished(changed);
        t->quit();
    });
    connect(w, &ScanWorker::failed, this, [this, t, roots](const QString &why){
        m_scanning = false;
        emit scanningChanged();
        refreshStats();
        emit m_lib.changed();
        const bool again = m_scanRetries < kScanRetryMax;
        qWarning("MediaEngine: library scan failed (%s); %s", qPrintable(why),
                 again ? "will retry" : "giving up until the next scan request");
        if (again) {
            ++m_scanRetries;
            m_retryFolders = roots;
            m_scanAgain = true;
            m_scanAgainFolders = roots;
        } else {
            m_scanRetries = 0;
        }
        emit scanFailed(why, again);
        t->quit();
    });
    connect(t, &QThread::finished, this, [this, t, w]{
        if (m_thread == t) { m_thread = nullptr; m_worker = nullptr; }
        delete w;            // t has finished, so w is idle; deleted here, not on t
        t->deleteLater();
        if (m_scanAgain) {
            m_scanAgain = false;
            const QStringList f = std::exchange(m_scanAgainFolders, {});
            if (m_scanRetries > 0) {
                // A retry after a failed scan: back off (2, 4, 8, 16 s) so a lock held by
                // another writer is given time to clear.
                m_retryTimer.setSingleShot(true);
                m_retryTimer.disconnect(this);
                connect(&m_retryTimer, &QTimer::timeout, this, [this, f]{ scan(f); });
                m_retryTimer.start(kScanRetryBaseMs << (m_scanRetries - 1));
            } else {
                scan(f);
            }
        }
    });
    t->start();
}

QVariantList MediaEngine::albums(const QString &sortKey, int limit)
{
    return albumsOn(m_lib.db(), sortKey, limit);
}

QVariantList MediaEngine::albumsOn(QSqlDatabase &db, const QString &sortKey, int limit)
{
    QString order = "t.album COLLATE NOCASE ASC";
    if (sortKey == "artist") order = "t.artist COLLATE NOCASE ASC, t.album COLLATE NOCASE ASC";
    else if (sortKey == "recent") order = "MAX(t.mtime) DESC";
    // Cover: the hi-res override if one was fetched, else the sharpest cover
    // any of the album's tracks carries (album_art), else whatever is there.
    QString sql = QStringLiteral(
        "SELECT t.album AS title, t.artist AS artist, COUNT(*) AS count, "
        "COALESCE(MAX(NULLIF(o.path,'')), MAX(a.art), MAX(NULLIF(t.art,'')), '') AS art, "
        "MAX(t.mtime) AS mtime FROM tracks t "
        "LEFT JOIN art_override o ON o.akey = lower(t.artist) || '|' || lower(t.album) "
        "LEFT JOIN album_art a ON a.artist = t.artist AND a.album = t.album "
        "WHERE t.album <> '' GROUP BY t.album COLLATE NOCASE, t.artist COLLATE NOCASE "
        "ORDER BY %1").arg(order);
    if (limit > 0) sql += QStringLiteral(" LIMIT %1").arg(limit);
    return Library::queryOn(db, sql);
}

QVariantList MediaEngine::artists(const QString &sortKey, int limit)
{
    return artistsOn(m_lib.db(), sortKey, limit);
}

QVariantList MediaEngine::artistsOn(QSqlDatabase &db, const QString &sortKey, int limit)
{
    QString order = "name COLLATE NOCASE ASC";
    if (sortKey == "count") order = "count DESC, name COLLATE NOCASE ASC";
    else if (sortKey == "genre") order = "genre COLLATE NOCASE ASC, name COLLATE NOCASE ASC";
    QString sql = QStringLiteral(
        "SELECT artist AS name, COUNT(*) AS count, "
        "COUNT(DISTINCT album) AS albumCount, "
        "COALESCE(NULLIF(MAX(genre),''),'Untagged') AS genre FROM tracks "
        "WHERE artist <> '' GROUP BY artist COLLATE NOCASE ORDER BY %1").arg(order);
    if (limit > 0) sql += QStringLiteral(" LIMIT %1").arg(limit);
    QVariantList rows = Library::queryOn(db, sql);

    // The picture for an artist: one of their album covers -- the SHARPEST
    // one, and among sharp ones (600 px and up count the same) the album with
    // the most songs. It used to be MAX(art): whichever cache file name sorted
    // last, which was usually a 120 px thumbnail even when a 1200 px override
    // existed for another of their albums.
    struct Best { int score = -1; qint64 n = 0; QString art; };
    QHash<QString, Best> best;
    QSqlQuery q(db);
    q.setForwardOnly(true);
    if (q.exec(QStringLiteral(
            "SELECT t.artist, COUNT(*) AS n, MAX(NULLIF(o.path,'')) AS ov, "
            "MAX(a.art) AS aa, MAX(a.w) AS aw, MAX(NULLIF(t.art,'')) AS ta, MAX(d.w) AS tw "
            "FROM tracks t "
            "LEFT JOIN art_override o ON o.akey = lower(t.artist) || '|' || lower(t.album) "
            "LEFT JOIN album_art a ON a.artist = t.artist AND a.album = t.album "
            "LEFT JOIN art_dims d ON d.art = t.art "
            "WHERE t.artist <> '' GROUP BY t.artist, t.album"))) {
        while (q.next()) {
            const QString ov = q.value(2).toString(), aa = q.value(3).toString(), ta = q.value(5).toString();
            QString art; int w = 0;
            if (!ov.isEmpty()) { art = ov; w = 1200; }
            else if (!aa.isEmpty()) { art = aa; w = q.value(4).toInt(); }
            else if (!ta.isEmpty()) { art = ta; w = q.value(6).toInt(); }
            if (art.isEmpty()) continue;
            const int score = std::min(w, 600);
            const qint64 n = q.value(1).toLongLong();
            Best &b = best[q.value(0).toString().toLower()];
            if (score > b.score || (score == b.score && (n > b.n || (n == b.n && art > b.art))))
                b = {score, n, art};
        }
    } else {
        qWarning() << "media engine: artist covers" << q.lastError().text();
    }
    for (QVariant &v : rows) {
        QVariantMap m = v.toMap();
        m.insert(QStringLiteral("art"), best.value(m.value("name").toString().toLower()).art);
        v = m;
    }
    return rows;
}

QVariantList MediaEngine::genres()
{
    return genresOn(m_lib.db());
}

QVariantList MediaEngine::genresOn(QSqlDatabase &db)
{
    return Library::queryOn(db,
        "SELECT COALESCE(NULLIF(genre,''),'Untagged') AS name, COUNT(*) AS count, "
        "COUNT(DISTINCT artist) AS artistCount, MAX(art) AS art FROM tracks "
        "GROUP BY COALESCE(NULLIF(genre,''),'Untagged') "
        "ORDER BY (name='Untagged') ASC, count DESC");
}

void MediaEngine::requestGroups()
{
    // One read in flight at a time; calls that land meanwhile ask for one
    // more afterwards, so a burst of stats changes costs two reads, not ten.
    if (m_groupsPending) { m_groupsAgain = true; return; }
    m_groupsPending = true;
    QPointer<MediaEngine> self(this);
    LibraryReader::instance().post([self](QSqlDatabase &db) {
        QVariantList ar = artistsOn(db, QStringLiteral("count"), 0);
        QVariantList al = albumsOn(db, QStringLiteral("artist"), 0);
        QVariantList ge = genresOn(db);
        QMetaObject::invokeMethod(QCoreApplication::instance(),
            [self, ar = std::move(ar), al = std::move(al), ge = std::move(ge)] {
                if (!self) return;
                self->m_groupsPending = false;
                QElapsedTimer t; t.start();
                const bool a = self->m_artistModel.setRows(ar);
                const bool b = self->m_albumModel.setRows(al);
                const bool c = self->m_genreModel.setRows(ge);
                if (!self->m_groupsLoaded) { self->m_groupsLoaded = true; emit self->groupsLoadedChanged(); }
                if (timingOn()) qInfo().noquote() << "[timing] artists/albums/genres applied (changed"
                                                  << a << b << c << ")," << t.elapsed() << "ms on the GUI thread";
                if (self->m_groupsAgain) { self->m_groupsAgain = false; self->requestGroups(); }
            }, Qt::QueuedConnection);
    });
}

QVariantList MediaEngine::artistsInGenre(const QString &genre)
{
    if (genre == "Untagged")
        return m_lib.query(
            "SELECT artist AS name, COUNT(*) AS count, MAX(art) AS art FROM tracks "
            "WHERE artist <> '' AND (genre IS NULL OR genre='') "
            "GROUP BY artist COLLATE NOCASE ORDER BY count DESC, name COLLATE NOCASE");
    return m_lib.query(
        "SELECT artist AS name, COUNT(*) AS count, MAX(art) AS art FROM tracks "
        "WHERE artist <> '' AND genre = ? GROUP BY artist COLLATE NOCASE "
        "ORDER BY count DESC, name COLLATE NOCASE", {genre});
}

QStringList MediaEngine::pathsFor(const QString &scope, const QString &value)
{
    return scopePaths(scope, value);
}

QStringList scopePaths(const QString &scope, const QString &value)
{
    Library &lib = sharedLibrary();
    QString sql = "SELECT path FROM tracks";
    QVariantList binds;
    if (scope == "artist") { sql += " WHERE artist = ? ORDER BY album COLLATE NOCASE, title COLLATE NOCASE"; binds << value; }
    else if (scope == "album") { sql += " WHERE album = ? ORDER BY title COLLATE NOCASE"; binds << value; }
    else if (scope == "genre") {
        if (value == "Untagged") sql += " WHERE genre IS NULL OR genre='' ORDER BY title COLLATE NOCASE";
        else { sql += " WHERE genre = ? ORDER BY artist COLLATE NOCASE, title COLLATE NOCASE"; binds << value; }
    } else if (scope == "kept") sql += " WHERE kept = 1 ORDER BY mtime DESC";
    else if (scope == "loved") sql += " WHERE path IN (SELECT path FROM loved) ORDER BY title COLLATE NOCASE";
    else if (scope == "folder") {
        sql += " WHERE path LIKE ? ORDER BY mtime DESC, title COLLATE NOCASE";
        binds << value + QStringLiteral("%");
    }
    else if (scope == "recent")
        sql = "SELECT p.path AS path FROM plays p JOIN tracks t ON t.path = p.path "
              "GROUP BY p.path ORDER BY MAX(p.played_at) DESC";
    else if (scope == "mostplayed")
        sql = "SELECT p.path AS path FROM plays p JOIN tracks t ON t.path = p.path "
              "GROUP BY p.path ORDER BY COUNT(*) DESC, MAX(p.played_at) DESC";
    else if (scope == "smart") {
        QSqlQuery rq(lib.db());
        rq.prepare("SELECT rules FROM smart_playlists WHERE id = ?");
        rq.addBindValue(value.toLongLong());
        smart::Built sb;
        if (rq.exec() && rq.next()) sb = smart::build(smart::parse(rq.value(0).toString().toUtf8()));
        if (!sb.error.isEmpty() || sb.where.isEmpty()) return {};
        sql = Library::trackSelectSql() + " WHERE " + sb.where + " ORDER BY " + sb.order;
        if (sb.limit > 0) sql += " LIMIT " + QString::number(sb.limit);
        binds = sb.binds;
    }
    else if (scope == "playlist") {
        // Playlist order, and entries outside the library still play.
        sql = "SELECT path FROM playlist_items WHERE playlist_id = ? ORDER BY pos";
        binds << value.toLongLong();
    }
    else sql += " ORDER BY title COLLATE NOCASE";
    QStringList out;
    for (const auto &r : lib.query(sql, binds)) out << r.toMap().value("path").toString();
    return out;
}

QVariantList MediaEngine::mix(const QString &kind, const QString &value, int n)
{
    // Seeded on the date: a mix is stable for the day and genuinely
    // different tomorrow, rather than reshuffling under you mid-song.
    const QString seed = QDate::currentDate().toString(Qt::ISODate) + kind + value;
    // Same album-sibling art fallback as the track model, so a mix does not
    // show a blank tile for a song the library page draws with a cover, and
    // the same hi-res override in front of it.
    QString sql =
        "SELECT t.path, t.title, t.artist, t.album, t.genre, "
        "COALESCE(NULLIF(o.path,''), NULLIF(t.art,''), a.art, '') AS art, "
        "t.duration FROM tracks t "
        "LEFT JOIN art_override o "
        "  ON o.akey = lower(t.artist) || '|' || lower(t.album) "
        "LEFT JOIN album_art a ON a.artist = t.artist AND a.album = t.album";
    QVariantList binds;
    // Every column below is qualified with t. -- art_override carries its own
    // artist/album columns, so a bare name is ambiguous once it is joined.
    if (kind == "genre") {
        if (value == "Untagged") sql += " WHERE t.genre IS NULL OR t.genre=''";
        else { sql += " WHERE t.genre = ?"; binds << value; }
    } else if (kind == "artist") { sql += " WHERE t.artist = ?"; binds << value; }
    else if (kind == "kept") sql += " WHERE t.kept = 1";
    else if (kind == "recent") sql += " ORDER BY t.mtime DESC";
    if (kind != "recent") sql += QStringLiteral(" ORDER BY substr(t.path,-8)");
    if (n > 0) sql += QStringLiteral(" LIMIT %1").arg(n * 4);
    auto rows = m_lib.query(sql, binds);
    if (kind != "recent") {
        quint32 h = qHash(seed);
        for (int i = rows.size() - 1; i > 0; --i) {
            h = h * 1664525u + 1013904223u;
            const int j = int(h % quint32(i + 1));
            rows.swapItemsAt(i, j);
        }
    }
    if (n > 0 && rows.size() > n) rows = rows.mid(0, n);
    return rows;
}

bool MediaEngine::setGenreForArtist(const QString &artist, const QString &genre)
{
    QSqlQuery q(m_lib.db());
    q.prepare("UPDATE tracks SET genre = ? WHERE artist = ? AND (genre IS NULL OR genre = '')");
    q.addBindValue(genre);
    q.addBindValue(artist);
    const bool ok = q.exec();
    if (ok) refreshStats();
    return ok;
}

QVariantList MediaEngine::untaggedArtists(int limit)
{
    QString sql = "SELECT artist AS name, COUNT(*) AS count FROM tracks "
                  "WHERE artist <> '' AND (genre IS NULL OR genre = '') "
                  "GROUP BY artist COLLATE NOCASE ORDER BY count DESC";
    if (limit > 0) sql += QStringLiteral(" LIMIT %1").arg(limit);
    return m_lib.query(sql);
}

int MediaEngine::importArtistGenres(const QString &jsonPath)
{
    QFile f(jsonPath);
    if (!f.open(QIODevice::ReadOnly)) return 0;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    f.close();
    if (o.isEmpty()) return 0;

    // Same rule as before -- an artist with no genre takes the map's genre,
    // matched case-insensitively the way SQLite's LOWER() does (ASCII only) --
    // but driven from the other side. The old loop ran one UPDATE per map
    // entry, each a full table scan on LOWER(artist): 878 scans of 9,659 rows,
    // 1.6 s on the GUI thread at every start, to change nothing. Now: one
    // read of the untagged artists, then an UPDATE only where the map has an
    // answer.
    const auto asciiLower = [](QString s) {
        for (QChar &c : s)
            if (c >= QLatin1Char('A') && c <= QLatin1Char('Z')) c = QChar(c.unicode() + 32);
        return s;
    };
    QStringList artists;
    {
        QSqlQuery sel(m_lib.db());
        sel.setForwardOnly(true);
        if (sel.exec("SELECT DISTINCT artist FROM tracks "
                     "WHERE artist <> '' AND (genre IS NULL OR genre = '')"))
            while (sel.next()) artists << sel.value(0).toString();
    }
    int n = 0;
    QSqlQuery q(m_lib.db());
    bool began = false;
    for (const QString &artist : std::as_const(artists)) {
        const QString g = o.value(asciiLower(artist)).toString();
        if (g.isEmpty()) continue;   // no entry, or a cached miss: not an answer
        if (!began) { began = m_lib.db().transaction(); q.prepare(
            "UPDATE tracks SET genre = ? WHERE artist = ? AND (genre IS NULL OR genre = '')"); }
        q.addBindValue(g);
        q.addBindValue(artist);
        if (q.exec()) n += q.numRowsAffected();
    }
    if (began) m_lib.db().commit();
    // Nothing changed = nothing to redraw. (It used to re-read every open
    // list regardless, which at start-up meant the 2.6 s song query twice.)
    if (n > 0) {
        refreshStats();
        emit m_lib.changed();
    }
    return n;
}

bool MediaEngine::isLoved(const QString &path)
{
    return m_lib.isLoved(path);
}

bool MediaEngine::toggleLoved(const QString &path)
{
    if (path.isEmpty()) return false;
    return m_lib.setLoved(path, !m_lib.isLoved(path));
}

// ── playlists ────────────────────────────────────────────────────────
QVariantList MediaEngine::playlists()
{
    return m_lib.query(
        "SELECT p.id AS id, p.name AS name, COUNT(i.path) AS count, "
        "(SELECT t.art FROM playlist_items j JOIN tracks t ON t.path = j.path "
        "  WHERE j.playlist_id = p.id AND t.art <> '' ORDER BY j.pos LIMIT 1) AS art "
        "FROM playlists p LEFT JOIN playlist_items i ON i.playlist_id = p.id "
        "GROUP BY p.id ORDER BY p.name COLLATE NOCASE");
}

int MediaEngine::createPlaylist(const QString &name)
{
    const QString n = name.trimmed().isEmpty() ? QStringLiteral("New playlist") : name.trimmed();
    QSqlQuery q(m_lib.db());
    q.prepare("INSERT INTO playlists(name, created_at) VALUES(?, strftime('%s','now'))");
    q.addBindValue(n);
    if (!q.exec()) { qWarning() << "playlist create" << q.lastError().text(); return -1; }
    const int id = q.lastInsertId().toInt();
    emit m_lib.playlistsChanged();
    return id;
}

bool MediaEngine::renamePlaylist(int id, const QString &name)
{
    if (name.trimmed().isEmpty()) return false;
    QSqlQuery q(m_lib.db());
    q.prepare("UPDATE playlists SET name = ? WHERE id = ?");
    q.addBindValue(name.trimmed()); q.addBindValue(id);
    const bool ok = q.exec() && q.numRowsAffected() > 0;
    if (ok) emit m_lib.playlistsChanged();
    return ok;
}

bool MediaEngine::deletePlaylist(int id)
{
    // Only the list goes; the songs on it are never touched.
    QSqlQuery q(m_lib.db());
    m_lib.db().transaction();
    q.prepare("DELETE FROM playlist_items WHERE playlist_id = ?");
    q.addBindValue(id); q.exec();
    q.prepare("DELETE FROM playlists WHERE id = ?");
    q.addBindValue(id);
    const bool ok = q.exec();
    m_lib.db().commit();
    if (ok) emit m_lib.playlistsChanged();
    return ok;
}

int MediaEngine::addToPlaylist(int id, const QStringList &paths)
{
    if (paths.isEmpty()) return 0;
    QSqlQuery q(m_lib.db());
    q.prepare("SELECT COALESCE(MAX(pos), -1) FROM playlist_items WHERE playlist_id = ?");
    q.addBindValue(id);
    int pos = (q.exec() && q.next()) ? q.value(0).toInt() + 1 : 0;
    m_lib.db().transaction();
    QSqlQuery ins(m_lib.db());
    ins.prepare("INSERT INTO playlist_items(playlist_id, pos, path) VALUES(?,?,?)");
    int n = 0;
    for (const QString &p : paths) {
        if (p.isEmpty()) continue;
        ins.addBindValue(id); ins.addBindValue(pos++); ins.addBindValue(p);
        if (ins.exec()) ++n;
    }
    m_lib.db().commit();
    if (n) emit m_lib.playlistsChanged();
    return n;
}

bool MediaEngine::removeFromPlaylist(int id, const QString &path)
{
    QSqlQuery q(m_lib.db());
    q.prepare("DELETE FROM playlist_items WHERE playlist_id = ? AND path = ?");
    q.addBindValue(id); q.addBindValue(path);
    const bool ok = q.exec() && q.numRowsAffected() > 0;
    if (ok) emit m_lib.playlistsChanged();
    return ok;
}

QString MediaEngine::playlistDir() const
{
    return QDir::homePath() + QStringLiteral("/Music/Playlists");
}

QStringList MediaEngine::playlistFiles() const
{
    QStringList out;
    for (const QString &dir : {playlistDir(), QDir::homePath() + QStringLiteral("/Music")}) {
        const QDir d(dir);
        for (const QFileInfo &fi : d.entryInfoList({QStringLiteral("*.m3u"), QStringLiteral("*.m3u8")},
                                                   QDir::Files, QDir::Name | QDir::IgnoreCase))
            out << fi.absoluteFilePath();
    }
    return out;
}

QString MediaEngine::exportPlaylist(int id, const QString &filePath)
{
    QString name;
    {
        const auto rows = m_lib.query("SELECT name FROM playlists WHERE id = ?", {id});
        if (rows.isEmpty()) return {};
        name = rows.first().toMap().value("name").toString();
    }
    QString out = filePath;
    if (out.isEmpty()) {
        QString safe = name;
        safe.replace(QRegularExpression(QStringLiteral("[/\\\\:*?\"<>|]")), QStringLiteral("_"));
        QDir().mkpath(playlistDir());
        out = playlistDir() + QLatin1Char('/') + safe + QStringLiteral(".m3u8");
    }
    const QStringList paths = scopePaths(QStringLiteral("playlist"), QString::number(id));
    const QVector<TrackRow> rows = m_lib.rowsForPaths(paths);
    QHash<QString, TrackRow> byPath;
    for (const auto &r : rows) byPath.insert(r.path, r);
    QSaveFile f(out);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Text)) return {};
    QByteArray buf = "#EXTM3U\n#PLAYLIST:" + name.toUtf8() + "\n";
    for (const QString &p : paths) {
        const auto it = byPath.constFind(p);
        if (it != byPath.constEnd())
            buf += "#EXTINF:" + QByteArray::number(it->duration) + ","
                   + (it->artist.isEmpty() ? QByteArray() : it->artist.toUtf8() + " - ")
                   + it->title.toUtf8() + "\n";
        buf += p.toUtf8() + "\n";
    }
    f.write(buf);
    return f.commit() ? out : QString();
}

QStringList MediaEngine::readM3u(const QString &filePath, QString *nameOut)
{
    QStringList out;
    QFile f(filePath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) return out;
    const QDir base = QFileInfo(filePath).absoluteDir();
    if (nameOut) *nameOut = QFileInfo(filePath).completeBaseName();
    while (!f.atEnd()) {
        QString line = QString::fromUtf8(f.readLine()).trimmed();
        if (line.isEmpty()) continue;
        if (line.startsWith(QLatin1Char('#'))) {
            if (nameOut && line.startsWith(QLatin1String("#PLAYLIST:")))
                *nameOut = line.mid(10).trimmed();
            continue;
        }
        if (line.startsWith(QLatin1String("file://"))) line = QUrl(line).toLocalFile();
        else if (line.contains(QLatin1String("://"))) continue;   // streams: not ours
        const QString abs = QDir::isAbsolutePath(line) ? line : base.absoluteFilePath(line);
        if (QFileInfo(abs).isFile()) out << QDir::cleanPath(abs);
    }
    return out;
}

int MediaEngine::importPlaylist(const QString &filePath)
{
    QString name;
    const QStringList paths = readM3u(filePath, &name);
    if (paths.isEmpty()) return -1;
    const int id = createPlaylist(name);
    if (id >= 0) addToPlaylist(id, paths);
    return id;
}

// ── smart playlists ──────────────────────────────────────────────────
QString MediaEngine::validateSmart(const QString &rulesJson)
{
    return smart::build(smart::parse(rulesJson.toUtf8())).error;
}

int MediaEngine::smartCount(const QString &rulesJson)
{
    const smart::Built b = smart::build(smart::parse(rulesJson.toUtf8()));
    if (!b.error.isEmpty()) return -1;
    QSqlQuery c(m_lib.db());
    c.prepare("SELECT COUNT(*) FROM (" + Library::trackSelectSql() + " WHERE " + b.where
              + (b.limit > 0 ? " ORDER BY " + b.order + " LIMIT " + QString::number(b.limit) : QString()) + ")");
    for (const auto &v : b.binds) c.addBindValue(v);
    return (c.exec() && c.next()) ? c.value(0).toInt() : -1;
}

QVariantList MediaEngine::smartPlaylists()
{
    QVariantList out;
    QSqlQuery q(m_lib.db());
    if (!q.exec("SELECT id, name, rules FROM smart_playlists ORDER BY name COLLATE NOCASE")) return out;
    while (q.next()) {
        const smart::Def d = smart::parse(q.value(2).toString().toUtf8());
        const smart::Built b = smart::build(d);
        int count = 0;
        if (b.error.isEmpty()) {
            QSqlQuery c(m_lib.db());
            c.prepare("SELECT COUNT(*) FROM (" + Library::trackSelectSql() + " WHERE " + b.where
                      + (b.limit > 0 ? " ORDER BY " + b.order + " LIMIT " + QString::number(b.limit) : QString()) + ")");
            for (const auto &v : b.binds) c.addBindValue(v);
            if (c.exec() && c.next()) count = c.value(0).toInt();
        }
        out << QVariantMap{ {"id", q.value(0).toInt()}, {"name", q.value(1).toString()}, {"count", count},
                            {"summary", smart::summary(d)}, {"rules", q.value(2).toString()},
                            {"broken", !b.error.isEmpty()}, {"smart", true} };
    }
    return out;
}

int MediaEngine::createSmartPlaylist(const QString &name, const QString &rulesJson)
{
    const QString n = name.trimmed().isEmpty() ? QStringLiteral("Smart playlist") : name.trimmed();
    const smart::Def d = smart::parse(rulesJson.toUtf8());
    if (!smart::build(d).error.isEmpty()) return -1;
    QSqlQuery q(m_lib.db());
    q.prepare("INSERT INTO smart_playlists(name, rules, created_at) VALUES(?,?,strftime('%s','now'))");
    q.addBindValue(n); q.addBindValue(QString::fromUtf8(smart::toJson(d)));
    if (!q.exec()) { qWarning() << "smart create" << q.lastError().text(); return -1; }
    const int id = q.lastInsertId().toInt();
    emit m_lib.playlistsChanged();
    return id;
}

bool MediaEngine::updateSmartPlaylist(int id, const QString &name, const QString &rulesJson)
{
    const smart::Def d = smart::parse(rulesJson.toUtf8());
    if (name.trimmed().isEmpty() || !smart::build(d).error.isEmpty()) return false;
    QSqlQuery q(m_lib.db());
    q.prepare("UPDATE smart_playlists SET name = ?, rules = ? WHERE id = ?");
    q.addBindValue(name.trimmed()); q.addBindValue(QString::fromUtf8(smart::toJson(d))); q.addBindValue(id);
    const bool ok = q.exec() && q.numRowsAffected() > 0;
    if (ok) { emit m_lib.playlistsChanged(); emit m_lib.changed(); }   // open page reloads with the new rules
    return ok;
}

bool MediaEngine::deleteSmartPlaylist(int id)
{
    QSqlQuery q(m_lib.db());
    q.prepare("DELETE FROM smart_playlists WHERE id = ?");
    q.addBindValue(id);
    const bool ok = q.exec() && q.numRowsAffected() > 0;
    if (ok) emit m_lib.playlistsChanged();
    return ok;
}

int MediaEngine::savePathsAsPlaylist(const QString &name, const QStringList &paths)
{
    if (paths.isEmpty()) return -1;
    const int id = createPlaylist(name);
    if (id >= 0) addToPlaylist(id, paths);
    return id;
}

// ── album / artist pages ─────────────────────────────────────────────
static QString userArtKey(const QString &artist, const QString &album)
{
    return artist.toLower() + QLatin1Char('|') + album.toLower();
}

QVariantMap MediaEngine::albumInfo(const QString &artist, const QString &album)
{
    QVariantMap m;
    const QVariantList rows = m_lib.query(
        "SELECT COUNT(*) AS n, COALESCE(SUM(duration),0) AS secs, COALESCE(MAX(NULLIF(year,0)),0) AS year, "
        "COALESCE(MAX(genre),'') AS genre FROM tracks WHERE album = ? COLLATE NOCASE AND artist = ? COLLATE NOCASE",
        {album, artist});
    if (!rows.isEmpty()) m = rows.first().toMap();
    m["title"] = album; m["artist"] = artist;
    const QVariantList cov = m_lib.query(
        "SELECT COALESCE(NULLIF(o.path,''), MAX(a.art), MAX(NULLIF(t.art,'')), '') AS art, MAX(o.src) AS osrc "
        "FROM tracks t LEFT JOIN art_override o ON o.akey = lower(t.artist) || '|' || lower(t.album) "
        "LEFT JOIN album_art a ON a.artist = t.artist AND a.album = t.album "
        "WHERE t.album = ? COLLATE NOCASE AND t.artist = ? COLLATE NOCASE", {album, artist});
    if (!cov.isEmpty()) { m["art"] = cov.first().toMap().value("art"); m["customArt"] = cov.first().toMap().value("osrc").toString() == QLatin1String("user"); }
    // The covers the files themselves carry, for "use the embedded one".
    QVariantList emb;
    QSet<QByteArray> seen;
    const QString cache = QDir::homePath() + QStringLiteral("/.cache/nyxus/media-art/");
    for (const QVariant &r : m_lib.query(
             "SELECT DISTINCT art FROM tracks WHERE album = ? COLLATE NOCASE AND artist = ? COLLATE NOCASE AND art <> '' LIMIT 8",
             {album, artist})) {
        // Each song caches its own copy; show a picture once however many songs carry it.
        QFile f(r.toMap().value("art").toString());
        if (!f.open(QIODevice::ReadOnly)) continue;
        const QByteArray h = QCryptographicHash::hash(f.readAll(), QCryptographicHash::Sha1);
        if (seen.contains(h)) continue;
        seen.insert(h);
        emb << r.toMap().value("art");
    }
    m["embedded"] = emb;
    m["cacheDir"] = cache;
    return m;
}

QVariantMap MediaEngine::artistInfo(const QString &artist)
{
    QVariantMap m;
    const QVariantList rows = m_lib.query(
        "SELECT COUNT(*) AS n, COUNT(DISTINCT album) AS albums, COALESCE(SUM(duration),0) AS secs, "
        "COALESCE(MIN(NULLIF(year,0)),0) AS y0, COALESCE(MAX(NULLIF(year,0)),0) AS y1, COALESCE(MAX(genre),'') AS genre "
        "FROM tracks WHERE artist = ? COLLATE NOCASE", {artist});
    if (!rows.isEmpty()) m = rows.first().toMap();
    m["name"] = artist;
    for (const QVariant &a : artistAlbums(artist)) {
        const QString art = a.toMap().value("art").toString();
        if (!art.isEmpty()) { m["art"] = art; break; }
    }
    return m;
}

QVariantList MediaEngine::artistAlbums(const QString &artist)
{
    return m_lib.query(
        "SELECT t.album AS title, t.artist AS artist, COUNT(*) AS count, COALESCE(SUM(t.duration),0) AS secs, "
        "COALESCE(MAX(NULLIF(t.year,0)),0) AS year, "
        "COALESCE(MAX(NULLIF(o.path,'')), MAX(a.art), MAX(NULLIF(t.art,'')), '') AS art "
        "FROM tracks t LEFT JOIN art_override o ON o.akey = lower(t.artist) || '|' || lower(t.album) "
        "LEFT JOIN album_art a ON a.artist = t.artist AND a.album = t.album "
        "WHERE t.artist = ? COLLATE NOCASE AND t.album <> '' GROUP BY t.album COLLATE NOCASE "
        "ORDER BY (year = 0), year, t.album COLLATE NOCASE", {artist});
}

QString MediaEngine::setAlbumArt(const QString &artist, const QString &album, const QString &fileOrUrl)
{
    if (artist.isEmpty() || album.isEmpty()) return QStringLiteral("Open an album first.");
    QString src = fileOrUrl.trimmed();
    if (src.startsWith(QLatin1String("file://"))) src = QUrl(src).toLocalFile();
    if (src.startsWith(QLatin1String("~/"))) src = QDir::homePath() + src.mid(1);
    if (!QFileInfo(src).isFile()) return QStringLiteral("That file is not there.");
    QImage img(src);
    if (img.isNull()) return QStringLiteral("That file is not a picture Media can read.");
    if (img.width() < 100 || img.height() < 100) return QStringLiteral("That picture is too small to be a cover (100 px or more).");
    if (std::max(img.width(), img.height()) > 1400)
        img = img.scaled(1400, 1400, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    const QString dir = QDir::homePath() + QStringLiteral("/.cache/nyxus/media-art");
    QDir().mkpath(dir);
    // A new file name each time, so a replaced cover is not served from the image cache.
    const QString key = userArtKey(artist, album);
    const QString out = dir + QStringLiteral("/user-")
        + QString::fromLatin1(QCryptographicHash::hash(key.toUtf8(), QCryptographicHash::Sha1).toHex().left(16))
        + QLatin1Char('-') + QString::number(QDateTime::currentMSecsSinceEpoch()) + QStringLiteral(".jpg");
    if (!img.save(out + QStringLiteral(".tmp"), "JPEG", 92) || !QFile::rename(out + QStringLiteral(".tmp"), out)) {
        QFile::remove(out + QStringLiteral(".tmp"));
        return QStringLiteral("Could not save the cover in the cache folder.");
    }
    QSqlQuery q(m_lib.db());
    // Keep the cover this replaces (a fetched one) so Reset can restore it. Only the first time:
    // a second replace must not overwrite the saved original with our own user row.
    {
        QSqlQuery sv(m_lib.db());
        sv.prepare("INSERT OR IGNORE INTO art_override_orig(akey, artist, album, path, w, h, src, matched, fetched) "
                   "SELECT akey, artist, album, path, w, h, src, matched, fetched FROM art_override "
                   "WHERE akey = ? AND src <> 'user'");
        sv.addBindValue(key);
        sv.exec();
    }
    q.prepare("INSERT OR REPLACE INTO art_override(akey, artist, album, path, w, h, src, matched, fetched) "
              "VALUES(?,?,?,?,?,?,'user','user',strftime('%s','now'))");
    q.addBindValue(key); q.addBindValue(artist); q.addBindValue(album); q.addBindValue(out);
    q.addBindValue(img.width()); q.addBindValue(img.height());
    if (!q.exec()) return QStringLiteral("Could not remember the cover: ") + q.lastError().text();
    emit m_lib.changed();
    requestGroups();
    return QString();
}

bool MediaEngine::clearAlbumArt(const QString &artist, const QString &album)
{
    QSqlQuery q(m_lib.db());
    const QString key = userArtKey(artist, album);
    q.prepare("DELETE FROM art_override WHERE akey = ? AND src = 'user'");
    q.addBindValue(key);
    const bool ok = q.exec() && q.numRowsAffected() > 0;
    if (ok) {
        // Give back the fetched cover this one replaced, if there was one.
        QSqlQuery rs(m_lib.db());
        rs.prepare("INSERT OR IGNORE INTO art_override(akey, artist, album, path, w, h, src, matched, fetched) "
                   "SELECT akey, artist, album, path, w, h, src, matched, fetched FROM art_override_orig WHERE akey = ?");
        rs.addBindValue(key); rs.exec();
        QSqlQuery rm(m_lib.db());
        rm.prepare("DELETE FROM art_override_orig WHERE akey = ?");
        rm.addBindValue(key); rm.exec();
    }
    if (ok) { emit m_lib.changed(); requestGroups(); }
    return ok;
}
