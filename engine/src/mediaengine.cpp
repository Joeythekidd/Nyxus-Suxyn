#include "mediaengine.h"

#include <QStandardPaths>
#include <QDir>
#include <QSqlQuery>
#include <QSqlError>
#include <QRandomGenerator>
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

// ── TrackModel ───────────────────────────────────────────────────────
TrackModel::TrackModel(QObject *parent) : QAbstractListModel(parent)
{
    // Refresh when the library changes underneath us -- a scan finishing or a
    // genre import must not leave an open view showing the old rows.
    connect(&sharedLibrary(), &Library::changed, this, &TrackModel::reload);
    connect(&sharedLibrary(), &Library::lovedChanged, this,
            [this](const QString &path, bool loved) {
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
        if (m_scope == "recent" || m_scope == "mostplayed") reload();
    });
    connect(&sharedLibrary(), &Library::playlistsChanged, this, [this] {
        if (m_scope == "playlist") reload();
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
    if (m_scope == "artist" && !m_scopeValue.isEmpty()) { where << "t.artist = ?"; binds << m_scopeValue; }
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

    beginResetModel();
    m_rows.clear();
    QSqlDatabase db = sharedLibrary().db();
    if (db.isOpen()) {
        QSqlQuery q(db);
        q.prepare(sql);
        for (const auto &b : binds) q.addBindValue(b);
        if (q.exec()) {
            while (q.next())
                m_rows.push_back(Library::rowFrom(q));
        } else qWarning() << "TrackModel:" << q.lastError().text();
    }
    endResetModel();
    emit countChanged();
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
    if (m_thread) { m_thread->quit(); m_thread->wait(3000); }
}

void MediaEngine::refreshStats()
{
    const auto one = [&](const QString &sql) {
        const auto rows = m_lib.query(sql);
        return rows.isEmpty() ? 0 : rows.first().toMap().value("n").toInt();
    };
    m_tracks  = one("SELECT COUNT(*) AS n FROM tracks");
    m_albums  = one("SELECT COUNT(DISTINCT album) AS n FROM tracks WHERE album <> ''");
    m_artists = one("SELECT COUNT(DISTINCT artist) AS n FROM tracks WHERE artist <> ''");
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
    QStringList roots = folders;
    if (roots.isEmpty()) roots << QDir::homePath() + "/Music";
    const QString artDir = QDir::homePath() + "/.cache/nyxus/media-art";
    const QString keeps  = QDir::homePath() + "/Music/NYXUS Keeps";

    m_scanning = true; m_done = 0; m_total = 0;
    emit scanningChanged(); emit scanProgress();

    m_thread = new QThread(this);
    auto *w = new ScanWorker(roots, keeps, m_lib.dbPath(), artDir);
    w->moveToThread(m_thread);
    connect(m_thread, &QThread::started, w, &ScanWorker::run);
    connect(w, &ScanWorker::progress, this, [this](int d, int t){
        m_done = d; m_total = t; emit scanProgress();
    });
    connect(w, &ScanWorker::finished, this, [this, w](int changed){
        m_scanning = false;
        emit scanningChanged();
        refreshStats();
        emit m_lib.changed();
        emit scanFinished(changed);
        m_thread->quit();
        w->deleteLater();
    });
    connect(m_thread, &QThread::finished, this, [this]{
        m_thread->deleteLater(); m_thread = nullptr;
    });
    m_thread->start();
}

QVariantList MediaEngine::albums(const QString &sortKey, int limit)
{
    QString order = "album COLLATE NOCASE ASC";
    if (sortKey == "artist") order = "artist COLLATE NOCASE ASC, album COLLATE NOCASE ASC";
    else if (sortKey == "recent") order = "MAX(mtime) DESC";
    QString sql = QStringLiteral(
        "SELECT album AS title, artist, COUNT(*) AS count, "
        "MAX(art) AS art, MAX(mtime) AS mtime FROM tracks "
        "WHERE album <> '' GROUP BY album COLLATE NOCASE, artist COLLATE NOCASE "
        "ORDER BY %1").arg(order);
    if (limit > 0) sql += QStringLiteral(" LIMIT %1").arg(limit);
    return m_lib.query(sql);
}

QVariantList MediaEngine::artists(const QString &sortKey, int limit)
{
    QString order = "name COLLATE NOCASE ASC";
    if (sortKey == "count") order = "count DESC, name COLLATE NOCASE ASC";
    else if (sortKey == "genre") order = "genre COLLATE NOCASE ASC, name COLLATE NOCASE ASC";
    QString sql = QStringLiteral(
        "SELECT artist AS name, COUNT(*) AS count, MAX(art) AS art, "
        "COUNT(DISTINCT album) AS albumCount, "
        "COALESCE(NULLIF(MAX(genre),''),'Untagged') AS genre FROM tracks "
        "WHERE artist <> '' GROUP BY artist COLLATE NOCASE ORDER BY %1").arg(order);
    if (limit > 0) sql += QStringLiteral(" LIMIT %1").arg(limit);
    return m_lib.query(sql);
}

QVariantList MediaEngine::genres()
{
    return m_lib.query(
        "SELECT COALESCE(NULLIF(genre,''),'Untagged') AS name, COUNT(*) AS count, "
        "COUNT(DISTINCT artist) AS artistCount, MAX(art) AS art FROM tracks "
        "GROUP BY COALESCE(NULLIF(genre,''),'Untagged') "
        "ORDER BY (name='Untagged') ASC, count DESC");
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
        "COALESCE(NULLIF(o.path,''), NULLIF(t.art,''), ("
        "  SELECT MAX(s.art) FROM tracks s"
        "  WHERE s.album = t.album AND s.artist = t.artist"
        "    AND s.album <> '' AND s.album <> 'Unknown album'"
        "    AND s.art IS NOT NULL AND s.art <> ''"
        "), '') AS art, "
        "t.duration FROM tracks t "
        "LEFT JOIN art_override o "
        "  ON o.akey = lower(t.artist) || '|' || lower(t.album)";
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

    // Case-insensitive on the artist, because the map is keyed on a
    // casefolded name and the library stores whatever the tag said.
    QSqlQuery q(m_lib.db());
    m_lib.db().transaction();
    q.prepare("UPDATE tracks SET genre = ? "
              "WHERE artist <> '' AND LOWER(artist) = ? AND (genre IS NULL OR genre = '')");
    int n = 0;
    for (auto it = o.constBegin(); it != o.constEnd(); ++it) {
        const QString g = it.value().toString();
        if (g.isEmpty()) continue;   // a cached miss is not an answer
        q.addBindValue(g);
        q.addBindValue(it.key());
        if (q.exec()) n += q.numRowsAffected();
    }
    m_lib.db().commit();
    refreshStats();
    emit m_lib.changed();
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
