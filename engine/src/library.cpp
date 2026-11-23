#include "library.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QSqlError>
#include <QSqlQuery>
#include <QSqlRecord>
#include <QVariantMap>
#include <QDebug>

#include <taglib/fileref.h>
#include <taglib/tag.h>
#include <taglib/tpropertymap.h>
#include <taglib/tfilestream.h>

static const QStringList kAudioExt = {
    "mp3","flac","ogg","oga","opus","m4a","mp4","aac","wav","wma",
    "aiff","aif","ape","wv","mpc","alac","m4b","spx",
};

// One cover per (path, mtime). Written once and reused; the UI loads it as
// an ordinary file:// URL, which is the only thing QML's Image can cache.
static QString cacheArt(const QString &artDir, const QString &path,
                        qint64 mtime, const QByteArray &data,
                        const QString &mime)
{
    if (data.isEmpty()) return {};
    const QByteArray key = QCryptographicHash::hash(
        QStringLiteral("%1:%2").arg(path).arg(mtime).toUtf8(),
        QCryptographicHash::Sha1).toHex();
    const QString suffix = mime.contains("png") ? ".png" : ".jpg";
    const QString out = artDir + "/" + QString::fromLatin1(key) + suffix;
    if (QFile::exists(out)) return out;
    QDir().mkpath(artDir);
    // Temp-then-rename: a half-written cover decodes as broken and QML
    // caches the breakage.
    const QString tmp = out + ".tmp";
    QFile f(tmp);
    if (!f.open(QIODevice::WriteOnly)) return {};
    f.write(data);
    f.close();
    QFile::remove(out);
    if (!QFile::rename(tmp, out)) { QFile::remove(tmp); return {}; }
    return out;
}

bool readTrack(const QString &path, const QString &artDir, TrackRow &out)
{
    QFileInfo fi(path);
    if (!fi.isFile()) return false;
    out.path = path;
    out.mtime = fi.lastModified().toSecsSinceEpoch();
    out.size = fi.size();
    out.title = fi.completeBaseName();

    TagLib::FileRef f(QFile::encodeName(path).constData());
    if (f.isNull()) return false;
    if (auto *t = f.tag()) {
        const QString ti = QString::fromStdString(t->title().to8Bit(true)).trimmed();
        const QString ar = QString::fromStdString(t->artist().to8Bit(true)).trimmed();
        const QString al = QString::fromStdString(t->album().to8Bit(true)).trimmed();
        const QString ge = QString::fromStdString(t->genre().to8Bit(true)).trimmed();
        if (!ti.isEmpty()) out.title = ti;
        out.artist = ar;
        out.album = al;
        out.genre = ge;
    }
    if (auto *ap = f.audioProperties()) out.duration = ap->lengthInSeconds();

    // Folder fallbacks, same convention as before: .../Artist/Album/Track
    if (out.artist.isEmpty() || out.album.isEmpty()) {
        const QStringList parts = path.split('/', Qt::SkipEmptyParts);
        if (parts.size() >= 3) {
            if (out.album.isEmpty()) out.album = parts.at(parts.size() - 2);
            if (out.artist.isEmpty()) {
                const QString a = parts.at(parts.size() - 3);
                if (a != "Music" && a != "NYXUS Keeps") out.artist = a;
            }
        }
    }

    // TagLib 2's complexProperties gives embedded art for EVERY format
    // through one call -- FLAC PICTURE, ID3 APIC, MP4 covr, Ogg alike.
    // Hand-rolling that per container is exactly what made the old layer
    // FLAC-only and left anyone else's library with blank squares.
    const auto pics = f.complexProperties("PICTURE");
    if (!pics.isEmpty()) {
        const auto &m = pics.front();
        const auto dIt = m.find("data");
        const auto mIt = m.find("mimeType");
        if (dIt != m.end()) {
            const TagLib::ByteVector bv = dIt->second.toByteVector();
            QString mime;
            if (mIt != m.end())
                mime = QString::fromStdString(mIt->second.toString().to8Bit(true));
            out.art = cacheArt(artDir, path, out.mtime,
                               QByteArray(bv.data(), int(bv.size())), mime);
        }
    }
    if (out.art.isEmpty()) {
        static const QStringList stems = {"cover","folder","front","album","albumart"};
        static const QStringList exts  = {"jpg","jpeg","png","webp"};
        const QString dir = fi.absolutePath();
        for (const auto &st : stems) {
            for (const auto &ex : exts) {
                const QString c = dir + "/" + st + "." + ex;
                if (QFile::exists(c)) { out.art = c; break; }
            }
            if (!out.art.isEmpty()) break;
        }
    }
    return true;
}

void Library::ensureSchema(QSqlDatabase &db)
{
    QSqlQuery q(db);
    q.exec("PRAGMA journal_mode=WAL");
    q.exec("PRAGMA synchronous=NORMAL");
    q.exec(R"(CREATE TABLE IF NOT EXISTS tracks(
        path TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT,
        genre TEXT, art TEXT, duration INTEGER, mtime INTEGER,
        size INTEGER, kept INTEGER DEFAULT 0))");
    // Every sort and grouping the UI asks for is one of these. Without the
    // indexes an ORDER BY over 15,000 rows is a full scan per view.
    q.exec("CREATE INDEX IF NOT EXISTS ix_title  ON tracks(title COLLATE NOCASE)");
    q.exec("CREATE INDEX IF NOT EXISTS ix_artist ON tracks(artist COLLATE NOCASE)");
    q.exec("CREATE INDEX IF NOT EXISTS ix_album  ON tracks(album COLLATE NOCASE)");
    q.exec("CREATE INDEX IF NOT EXISTS ix_genre  ON tracks(genre COLLATE NOCASE)");
    q.exec("CREATE INDEX IF NOT EXISTS ix_mtime  ON tracks(mtime)");
    // Hearts live in their own table so a rescan cannot wipe them. Paths that
    // leave the library simply stop matching the JOIN.
    q.exec(R"(CREATE TABLE IF NOT EXISTS loved(
        path TEXT PRIMARY KEY,
        loved_at INTEGER NOT NULL))");
    q.exec("CREATE INDEX IF NOT EXISTS ix_loved_at ON loved(loved_at DESC)");

    // Listening history. Same reasoning as `loved`: its own table, keyed on
    // path, so a rescan never touches it.
    q.exec(R"(CREATE TABLE IF NOT EXISTS plays(
        path TEXT NOT NULL,
        played_at INTEGER NOT NULL))");
    q.exec("CREATE INDEX IF NOT EXISTS ix_plays_path ON plays(path)");
    q.exec("CREATE INDEX IF NOT EXISTS ix_plays_at ON plays(played_at DESC)");

    // Saved playlists. Items reference paths, not track rowids, for the same
    // rescan-proof reason; a path that leaves the library just stops matching.
    q.exec(R"(CREATE TABLE IF NOT EXISTS playlists(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        created_at INTEGER NOT NULL))");
    q.exec(R"(CREATE TABLE IF NOT EXISTS playlist_items(
        playlist_id INTEGER NOT NULL,
        pos INTEGER NOT NULL,
        path TEXT NOT NULL))");
    q.exec("CREATE INDEX IF NOT EXISTS ix_pli ON playlist_items(playlist_id, pos)");

    // Higher-resolution covers fetched for albums whose embedded art is a
    // thumbnail (see quickshell/nyxus-art-fetch.py). Created here, not only
    // by the fetcher, because the track queries LEFT JOIN it -- on a machine
    // where the fetcher has never run, a missing table would fail every
    // query and the library would come up empty.
    q.exec(R"(CREATE TABLE IF NOT EXISTS art_override(
        akey TEXT PRIMARY KEY, artist TEXT, album TEXT,
        path TEXT, w INTEGER, h INTEGER,
        src TEXT, matched TEXT, fetched INTEGER))");
}

Library::Library(QObject *parent) : QObject(parent) {}
Library::~Library()
{
    close();
}

void Library::close()
{
    // The shared Library is a function-local static, destroyed after
    // QCoreApplication; QtSql refuses (and warns) once the app is gone, so
    // the connection is released at aboutToQuit and this is a no-op later.
    if (m_conn.isEmpty() || !QCoreApplication::instance()) return;
    if (m_db.isOpen()) m_db.close();
    m_db = QSqlDatabase();
    QSqlDatabase::removeDatabase(m_conn);
    m_conn.clear();
}

bool Library::open(const QString &path)
{
    m_path = path;
    QDir().mkpath(QFileInfo(path).absolutePath());
    m_conn = QStringLiteral("nyxusmedia-main");
    m_db = QSqlDatabase::addDatabase("QSQLITE", m_conn);
    m_db.setDatabaseName(path);
    if (!m_db.open()) { qWarning() << "media engine: db open failed" << m_db.lastError().text(); return false; }
    ensureSchema(m_db);
    return true;
}

void Library::notifyLoved(const QString &path, bool loved)
{
    emit lovedChanged(path, loved);
}

bool Library::isLoved(const QString &path)
{
    if (path.isEmpty() || !m_db.isOpen()) return false;
    QSqlQuery q(m_db);
    q.prepare("SELECT 1 FROM loved WHERE path = ? LIMIT 1");
    q.addBindValue(path);
    return q.exec() && q.next();
}

bool Library::setLoved(const QString &path, bool loved)
{
    if (path.isEmpty() || !m_db.isOpen()) return false;
    if (isLoved(path) == loved) return loved;
    QSqlQuery q(m_db);
    if (loved) {
        q.prepare("INSERT OR REPLACE INTO loved(path, loved_at) VALUES(?, strftime('%s','now'))");
    } else {
        q.prepare("DELETE FROM loved WHERE path = ?");
    }
    q.addBindValue(path);
    if (!q.exec()) {
        qWarning() << "media engine: loved write failed" << q.lastError().text();
        return !loved;
    }
    notifyLoved(path, loved);
    return loved;
}

void Library::recordPlay(const QString &path)
{
    if (path.isEmpty() || !m_db.isOpen()) return;
    QSqlQuery q(m_db);
    q.prepare("INSERT INTO plays(path, played_at) VALUES(?, strftime('%s','now'))");
    q.addBindValue(path);
    if (!q.exec()) {
        qWarning() << "media engine: play record failed" << q.lastError().text();
        return;
    }
    emit playRecorded(path);
}

QString Library::trackSelectSql()
{
    // A track with no art of its own borrows a sibling's from the same album;
    // art_override (hi-res covers from nyxus-art-fetch.py) wins over both.
    // Every column is qualified with t. -- art_override carries its own
    // artist/album, so a bare name is ambiguous once it is joined.
    return QStringLiteral(
        "SELECT t.path, t.title, t.artist, t.album, t.genre, "
        "COALESCE(NULLIF(o.path,''), NULLIF(t.art,''), ("
        "  SELECT MAX(s.art) FROM tracks s"
        "  WHERE s.album = t.album AND s.artist = t.artist"
        "    AND s.album <> '' AND s.album <> 'Unknown album'"
        "    AND s.art IS NOT NULL AND s.art <> ''"
        "), '') AS art, "
        "t.duration, t.kept, CASE WHEN l.path IS NULL THEN 0 ELSE 1 END AS loved, "
        "COALESCE(p.n, 0) AS plays, COALESCE(p.last, 0) AS last_played "
        "FROM tracks t "
        "LEFT JOIN art_override o "
        "  ON o.akey = lower(t.artist) || '|' || lower(t.album) "
        "LEFT JOIN loved l ON l.path = t.path "
        "LEFT JOIN (SELECT path, COUNT(*) AS n, MAX(played_at) AS last "
        "           FROM plays GROUP BY path) p ON p.path = t.path");
}

static TrackRow rowFromQuery(const QSqlQuery &q)
{
    TrackRow r;
    r.path = q.value(0).toString(); r.title = q.value(1).toString();
    r.artist = q.value(2).toString(); r.album = q.value(3).toString();
    r.genre = q.value(4).toString(); r.art = q.value(5).toString();
    r.duration = q.value(6).toInt(); r.kept = q.value(7).toInt() != 0;
    r.loved = q.value(8).toInt() != 0;
    r.plays = q.value(9).toInt(); r.lastPlayed = q.value(10).toLongLong();
    return r;
}

TrackRow Library::rowFrom(const QSqlQuery &q) { return rowFromQuery(q); }

QVector<TrackRow> Library::rowsForPaths(const QStringList &paths)
{
    QHash<QString, TrackRow> found;
    if (m_db.isOpen()) {
        // Chunked IN lists: SQLite caps bound parameters per statement.
        const int chunk = 400;
        for (int i = 0; i < paths.size(); i += chunk) {
            const QStringList part = paths.mid(i, chunk);
            QStringList marks;
            for (int k = 0; k < part.size(); ++k) marks << QStringLiteral("?");
            QSqlQuery q(m_db);
            q.prepare(trackSelectSql() + " WHERE t.path IN (" + marks.join(',') + ")");
            for (const QString &p : part) q.addBindValue(p);
            if (!q.exec()) { qWarning() << "media engine: rowsForPaths" << q.lastError().text(); continue; }
            while (q.next()) { TrackRow r = rowFromQuery(q); found.insert(r.path, r); }
        }
    }
    QVector<TrackRow> out;
    out.reserve(paths.size());
    const QString artDir = QDir::homePath() + QStringLiteral("/.cache/nyxus/media-art");
    for (const QString &p : paths) {
        auto it = found.constFind(p);
        if (it != found.constEnd()) { out << *it; continue; }
        TrackRow r;
        if (readTrack(p, artDir, r)) {
            r.loved = isLoved(p);
            out << r;
        }
    }
    return out;
}

QVariantList Library::query(const QString &sql, const QVariantList &binds)
{
    QVariantList rows;
    QSqlQuery q(m_db);
    q.prepare(sql);
    for (const auto &b : binds) q.addBindValue(b);
    if (!q.exec()) { qWarning() << "media engine: query failed" << q.lastError().text() << sql; return rows; }
    const QSqlRecord rec = q.record();
    while (q.next()) {
        QVariantMap m;
        for (int i = 0; i < rec.count(); ++i) m.insert(rec.fieldName(i), q.value(i));
        rows.append(m);
    }
    return rows;
}

ScanWorker::ScanWorker(QStringList folders, QString keepsRoot, QString dbPath, QString artDir)
    : m_folders(std::move(folders)), m_keeps(std::move(keepsRoot)),
      m_db(std::move(dbPath)), m_artDir(std::move(artDir)) {}

void ScanWorker::run()
{
    QStringList files;
    for (const QString &root : m_folders) {
        QDirIterator it(root, QDir::Files | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString p = it.next();
            if (kAudioExt.contains(QFileInfo(p).suffix().toLower()))
                files << p;
        }
    }
    const int total = files.size();
    emit progress(0, total);

    const QString conn = QStringLiteral("nyxusmedia-scan");
    {
        QSqlDatabase db = QSqlDatabase::addDatabase("QSQLITE", conn);
        db.setDatabaseName(m_db);
        if (!db.open()) { emit finished(0); return; }
        Library::ensureSchema(db);

        // What we already know, so an unchanged file costs one map lookup
        // instead of a tag read. This is what makes a rescan of 15,000
        // files cheap enough to run on every open.
        QHash<QString, QPair<qint64, qint64>> known;
        {
            QSqlQuery q(db);
            q.exec("SELECT path, mtime, size FROM tracks");
            while (q.next())
                known.insert(q.value(0).toString(), {q.value(1).toLongLong(), q.value(2).toLongLong()});
        }

        db.transaction();
        QSqlQuery ins(db);
        ins.prepare(R"(INSERT INTO tracks(path,title,artist,album,genre,art,duration,mtime,size,kept)
                       VALUES(?,?,?,?,?,?,?,?,?,?)
                       ON CONFLICT(path) DO UPDATE SET
                         title=excluded.title, artist=excluded.artist,
                         album=excluded.album, genre=excluded.genre,
                         art=excluded.art, duration=excluded.duration,
                         mtime=excluded.mtime, size=excluded.size,
                         kept=excluded.kept)");
        int done = 0, kept = 0;
        for (const QString &p : std::as_const(files)) {
            ++done;
            QFileInfo fi(p);
            const auto hit = known.constFind(p);
            if (hit != known.constEnd()
                && hit->first == fi.lastModified().toSecsSinceEpoch()
                && hit->second == fi.size()) {
                if ((done % 250) == 0) emit progress(done, total);
                continue;
            }
            TrackRow r;
            if (!readTrack(p, m_artDir, r)) continue;
            r.kept = !m_keeps.isEmpty() && p.startsWith(m_keeps);
            ins.addBindValue(r.path); ins.addBindValue(r.title);
            ins.addBindValue(r.artist); ins.addBindValue(r.album);
            ins.addBindValue(r.genre); ins.addBindValue(r.art);
            ins.addBindValue(r.duration); ins.addBindValue(r.mtime);
            ins.addBindValue(r.size); ins.addBindValue(r.kept ? 1 : 0);
            ins.exec();
            ++kept;
            if ((done % 100) == 0) { emit progress(done, total); }
        }
        // Files that are gone leave the library; otherwise a deleted track
        // stays in every list and every mix until the db is thrown away.
        if (!files.isEmpty()) {
            QSet<QString> live(files.begin(), files.end());
            QStringList dead;
            QSqlQuery q(db);
            q.exec("SELECT path FROM tracks");
            while (q.next()) { const QString p = q.value(0).toString(); if (!live.contains(p)) dead << p; }
            for (const QString &p : std::as_const(dead)) {
                QSqlQuery d(db); d.prepare("DELETE FROM tracks WHERE path=?"); d.addBindValue(p); d.exec();
            }
        }
        db.commit();
        db.close();
        emit progress(total, total);
        emit finished(kept);
    }
    QSqlDatabase::removeDatabase(conn);
}

Library &sharedLibrary()
{
    static Library lib;
    static bool opened = false;
    if (!opened) {
        opened = true;
        lib.open(QDir::homePath() + "/.local/share/nyxus/media/library.db");
        if (auto *app = QCoreApplication::instance())
            QObject::connect(app, &QCoreApplication::aboutToQuit, &lib, &Library::close);
    }
    return lib;
}
