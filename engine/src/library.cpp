#ifdef __linux__
#include <sys/syscall.h>
#include <unistd.h>
#endif
#include <QThread>
#include "library.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QSqlDriver>
#include <QSqlError>
#include <QSqlQuery>
#include <QSqlRecord>
#include <QVariantMap>
#include <QDebug>

#include <taglib/fileref.h>
#include <taglib/tag.h>
#include <taglib/tpropertymap.h>
#include <taglib/tfilestream.h>

#include <sqlite3.h>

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
    if (f.tag()) out.year = int(f.tag()->year());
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
    // Year (smart playlists, album pages). Added after the first release, so it is an
    // ALTER on an existing library; NULL = "tags not read yet" and the next scan fills
    // it in (0 = read, no year). Undo: nothing to undo, older builds ignore the column.
    q.exec("ALTER TABLE tracks ADD COLUMN year INTEGER");
    // Smart playlists: rules are stored, never the result (see smartrules.h).
    q.exec(R"(CREATE TABLE IF NOT EXISTS smart_playlists(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        rules TEXT NOT NULL,
        created_at INTEGER NOT NULL))");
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

    // What a user cover replaced (e.g. a fetched iTunes cover), so "Reset" can give it back.
    q.exec(R"(CREATE TABLE IF NOT EXISTS art_override_orig(
        akey TEXT PRIMARY KEY, artist TEXT, album TEXT,
        path TEXT, w INTEGER, h INTEGER,
        src TEXT, matched TEXT, fetched INTEGER))");

    // ── Phase B (2026-12-02): album art worked out at scan time ──────────
    //
    // The track query used to find a cover for a track without one with a
    // correlated subquery over the whole table, per row: 2.6-2.9 s for the
    // owner's 9,659 tracks, on the GUI thread, at start-up and on every sort
    // and search. These two tables hold the answer instead and are rebuilt by
    // the scanner (refreshAlbumArt), so the query is a pair of index lookups.
    //
    // Both are ADDITIVE and derived: nothing else is changed and no data lives
    // only here. Older builds simply never read them. To undo, drop them:
    //   DROP TABLE album_art; DROP TABLE art_dims;
    //
    // art_dims: pixel size of each cover file, keyed by its path. Cache paths
    // embed the track's path+mtime hash, so a changed file is a new key and a
    // row can never go stale.
    q.exec(R"(CREATE TABLE IF NOT EXISTS art_dims(
        art TEXT PRIMARY KEY, w INTEGER NOT NULL, h INTEGER NOT NULL) WITHOUT ROWID)");
    // album_art: the sharpest cover among the tracks of one (artist, album).
    q.exec(R"(CREATE TABLE IF NOT EXISTS album_art(
        artist TEXT NOT NULL, album TEXT NOT NULL, art TEXT NOT NULL, w INTEGER,
        PRIMARY KEY(artist, album)) WITHOUT ROWID)");
    // ── Phase C (2026-12-02): loudness scan (see loudness.h) ─────────────
    // One row per measured file: EBU R128 loudness + sample peak for
    // ReplayGain, and the silent lead-in / tail for automix. ADDITIVE and
    // derived (re-measurable from the music at any time); music files are
    // never written. ok=0 marks a file ffmpeg could not decode, so it is not
    // retried until it changes. Undo: DROP TABLE loudness;
    q.exec(R"(CREATE TABLE IF NOT EXISTS loudness(
        path TEXT PRIMARY KEY, mtime INTEGER, size INTEGER,
        lufs REAL, peak REAL, duration REAL, lead_end REAL, tail_start REAL,
        has_tags INTEGER, scanned_at INTEGER, ok INTEGER) WITHOUT ROWID)");
    // First open after the upgrade: fill it now (about 30 ms on 9,659 tracks)
    // so the first screen already has every cover; sizes arrive with the scan.
    if (q.exec("SELECT EXISTS(SELECT 1 FROM album_art) OR NOT EXISTS(SELECT 1 FROM tracks)")
        && q.next() && !q.value(0).toBool())
        rebuildAlbumArt(db);
}

void Library::rebuildAlbumArt(QSqlDatabase &db)
{
    // Same matching rule as the old per-row subquery (exact artist + album,
    // never the '' / 'Unknown album' bucket), but the sharpest cover wins
    // instead of whichever cache file name sorted last.
    QSqlQuery q(db);
    const bool own = db.transaction();
    q.exec("DELETE FROM album_art");
    if (!q.exec(R"(INSERT INTO album_art(artist, album, art, w)
        SELECT artist, album, art, w FROM (
          SELECT t.artist AS artist, t.album AS album, t.art AS art, COALESCE(d.w, 0) AS w,
                 ROW_NUMBER() OVER (PARTITION BY t.artist, t.album
                                    ORDER BY COALESCE(d.w, 0) DESC, t.art DESC) AS rn
          FROM tracks t LEFT JOIN art_dims d ON d.art = t.art
          WHERE t.album <> '' AND t.album <> 'Unknown album'
            AND t.artist IS NOT NULL AND t.art IS NOT NULL AND t.art <> '')
        WHERE rn = 1)"))
        qWarning() << "media engine: album_art rebuild failed" << q.lastError().text();
    if (own) db.commit();
}

int Library::refreshArtDims(QSqlDatabase &db, const QAtomicInt *cancel)
{
    // Header reads only (QImageReader::size does not decode), and only for
    // covers never measured before, so a normal rescan touches nothing here.
    QStringList todo;
    {
        QSqlQuery q(db);
        q.exec(R"(SELECT DISTINCT art FROM (
                    SELECT art FROM tracks WHERE art IS NOT NULL AND art <> ''
                    UNION SELECT path FROM art_override WHERE path IS NOT NULL AND path <> '')
                  WHERE art NOT IN (SELECT art FROM art_dims))");
        while (q.next()) todo << q.value(0).toString();
    }
    if (todo.isEmpty()) return 0;
    // Header reads can be slow on a cold disk: commit in small batches so the write lock is
    // never held across a long stretch of file reads.
    bool own = db.transaction();
    QSqlQuery ins(db);
    ins.prepare("INSERT OR REPLACE INTO art_dims(art, w, h) VALUES(?, ?, ?)");
    int n = 0, inBatch = 0;
    for (const QString &a : std::as_const(todo)) {
        if (cancel && cancel->loadRelaxed()) break;
        if (own && inBatch >= 50) { db.commit(); own = db.transaction(); inBatch = 0; }
        ++inBatch;
        QImageReader r(a);
        const QSize sz = r.size();
        // A missing file is NOT recorded: if it comes back (a cache rebuild)
        // it gets measured then.
        if (!sz.isValid()) continue;
        ins.addBindValue(a); ins.addBindValue(sz.width()); ins.addBindValue(sz.height());
        ins.exec();
        ++n;
    }
    if (own) db.commit();
    // Rows for covers no track or override uses any more (a re-tagged or
    // re-muxed file gets a new cache name) are derived data; drop them so the
    // table tracks the library instead of growing forever.
    QSqlQuery prune(db);
    prune.exec(R"(DELETE FROM art_dims WHERE art NOT IN (
                    SELECT art FROM tracks WHERE art IS NOT NULL
                    UNION SELECT path FROM art_override WHERE path IS NOT NULL))");
    return n;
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
    // Cover for a track, best first:
    //   1. art_override -- a hi-res cover fetched for the album
    //   2. the album's sharpest cover (album_art), when the track has none of
    //      its own, or its own is a thumbnail and the album has one at least
    //      twice as big and 300 px or more
    //   3. the track's own embedded cover
    // Every column is qualified with t. -- art_override carries its own
    // artist/album, so a bare name is ambiguous once it is joined.
    return QStringLiteral(
        "SELECT t.path, t.title, t.artist, t.album, t.genre, "
        "COALESCE(NULLIF(o.path,''), "
        "  CASE WHEN NULLIF(t.art,'') IS NULL THEN a.art "
        "       WHEN d.w IS NOT NULL AND a.w >= 300 AND a.w >= 2 * d.w THEN a.art "
        "       ELSE t.art END, '') AS art, "
        "t.duration, t.kept, CASE WHEN l.path IS NULL THEN 0 ELSE 1 END AS loved, "
        "COALESCE(p.n, 0) AS plays, COALESCE(p.last, 0) AS last_played "
        "FROM tracks t "
        "LEFT JOIN art_override o "
        "  ON o.akey = lower(t.artist) || '|' || lower(t.album) "
        "LEFT JOIN album_art a ON a.artist = t.artist AND a.album = t.album "
        "LEFT JOIN art_dims d ON d.art = t.art "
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
    return queryOn(m_db, sql, binds);
}

QVariantList Library::queryOn(QSqlDatabase &db, const QString &sql, const QVariantList &binds)
{
    QVariantList rows;
    QSqlQuery q(db);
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

// SQLite's busy wait for the scan connection, made cancellable. The core of
// 12-09 sat in exactly this wait (sqlite3_step -> nanosleep) while the window
// was gone. Same 5 s ceiling QSQLITE uses by default, but in 20 ms steps that
// each look at the cancel flag first.
static constexpr int kScanBusyStepMs = 20;
static constexpr int kScanBusySteps  = 5000 / kScanBusyStepMs;
static int scanBusyWait(void *flag, int attempt)
{
    if (static_cast<QAtomicInt *>(flag)->loadRelaxed()) return 0;   // stop asked: give up now
    if (attempt >= kScanBusySteps) return 0;
    QThread::msleep(kScanBusyStepMs);
    return 1;
}

// The QSQLITE plugin and this program share the system libsqlite3 (the plugin
// is linked against it; see CMakeLists), so the driver's handle is a real
// sqlite3* for the functions linked here.
static void installCancellableBusyWait(QSqlDatabase &db, QAtomicInt *flag)
{
    const QVariant h = db.driver() ? db.driver()->handle() : QVariant();
    if (!h.isValid() || qstrcmp(h.typeName(), "sqlite3*") != 0) return;
    if (sqlite3 *raw = *static_cast<sqlite3 *const *>(h.constData()))
        sqlite3_busy_handler(raw, scanBusyWait, flag);
}

void ScanWorker::run()
{
    QStringList files;
    // Roots whose walk hit a directory it could not read (or a root that is
    // missing). QDirIterator skips those silently; we must know, because the
    // "files that are gone" step below would otherwise delete every track in them.
    QSet<QString> walkErrors;
    auto dirReadable = [](const QString &d) {
        const QFileInfo di(d);
        return di.isDir() && di.isReadable() && di.isExecutable();
    };
    for (const QString &root : m_folders) {
        QStringList stack{root};
        while (!stack.isEmpty() && !isCancelled()) {
            const QString d = stack.takeLast();
            if (!dirReadable(d)) { walkErrors.insert(root); continue; }
            const QDir dir(d);
            const QFileInfoList ents = dir.entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot);
            // A readable directory that lists nothing but really holds entries (raw listing
            // failed midway) shows up as an error through the raw check below.
            for (const QFileInfo &fi : ents) {
                if (fi.isDir()) { if (!fi.isSymLink()) stack << fi.absoluteFilePath(); continue; }
                if (kAudioExt.contains(fi.suffix().toLower())) files << fi.absoluteFilePath();
            }
        }
    }
    // A half-walked tree must never reach the "files that are gone" step
    // below: it would drop every track the walk had not reached yet.
    if (isCancelled()) { emit finished(0); return; }
    const int total = files.size();
    emit progress(0, total);

    const QString conn = QStringLiteral("nyxusmedia-scan");
    QString failReason;
    int kept = 0;
    {
        QSqlDatabase db = QSqlDatabase::addDatabase("QSQLITE", conn);
        db.setDatabaseName(m_db);
        if (!db.open()) { emit failed(db.lastError().text()); return; }
        installCancellableBusyWait(db, &m_cancel);
        Library::ensureSchema(db);

        // What we already know, so an unchanged file costs one map lookup
        // instead of a tag read. This is what makes a rescan of 15,000
        // files cheap enough to run on every open.
        struct Known { qint64 mtime, size; QString art; bool hasYear; };
        QHash<QString, Known> known;
        {
            QSqlQuery q(db);
            q.exec("SELECT path, mtime, size, art, year IS NOT NULL FROM tracks");
            while (q.next())
                known.insert(q.value(0).toString(),
                             {q.value(1).toLongLong(), q.value(2).toLongLong(), q.value(3).toString(), q.value(4).toBool()});
        }

        // Be a polite neighbour: this thread yields CPU and disk to everything else, and
        // commits every kBatch rows so other writers (curator, hearts, plays) never wait
        // for the whole scan. (A single scan-long transaction held the write lock ~20 s.)
        QThread::currentThread()->setPriority(QThread::LowestPriority);
#ifdef __linux__
        syscall(SYS_ioprio_set, 1 /*IOPRIO_WHO_PROCESS*/, long(syscall(SYS_gettid)), (3 << 13) /*IDLE class*/);
#endif
        // Tags are read OUTSIDE any transaction (that is the slow part, and slower still on a
        // cold disk); rows are buffered and written in one short transaction per kBatch rows,
        // so the write lock is held for milliseconds, not for the reads.
        constexpr int kBatch = 250;
        QVector<QPair<QString, int>> yearBuf;
        QVector<TrackRow> rowBuf;
        QSqlQuery yearUp(db);
        yearUp.prepare("UPDATE tracks SET year=? WHERE path=? AND year IS NULL");
        QSqlQuery ins(db);
        ins.prepare(R"(INSERT INTO tracks(path,title,artist,album,genre,art,duration,mtime,size,kept,year)
                       VALUES(?,?,?,?,?,?,?,?,?,?,?)
                       ON CONFLICT(path) DO UPDATE SET
                         title=excluded.title, artist=excluded.artist,
                         album=excluded.album, genre=excluded.genre,
                         art=excluded.art, duration=excluded.duration,
                         mtime=excluded.mtime, size=excluded.size,
                         kept=excluded.kept, year=excluded.year)");
        // Returns false when the batch could not be written (write lock held past the busy
        // timeout, disk error). The batch is then dropped and the scan gives up: waiting 5 s
        // per remaining batch would only stall the library, and a failed scan must not
        // go on to remove rows.
        bool flushFailed = false;
        QString flushError;
        auto flush = [&]() -> bool {
            if (yearBuf.isEmpty() && rowBuf.isEmpty()) return true;
            bool ok = db.transaction();
            if (!ok) flushError = db.lastError().text();
            if (ok) {
                for (const auto &yb : std::as_const(yearBuf)) {
                    yearUp.addBindValue(yb.second); yearUp.addBindValue(yb.first);
                    if (!yearUp.exec()) { ok = false; flushError = yearUp.lastError().text(); break; }
                }
            }
            if (ok) {
                for (const TrackRow &r : std::as_const(rowBuf)) {
                    ins.addBindValue(r.path); ins.addBindValue(r.title);
                    ins.addBindValue(r.artist); ins.addBindValue(r.album);
                    ins.addBindValue(r.genre); ins.addBindValue(r.art);
                    ins.addBindValue(r.duration); ins.addBindValue(r.mtime);
                    ins.addBindValue(r.size); ins.addBindValue(r.kept ? 1 : 0); ins.addBindValue(r.year);
                    if (!ins.exec()) { ok = false; flushError = ins.lastError().text(); break; }
                }
            }
            if (ok && !db.commit()) { ok = false; flushError = db.lastError().text(); }
            if (!ok) { db.rollback(); flushFailed = true; }
            yearBuf.clear(); rowBuf.clear();
            return ok;
        };
        auto bufFull = [&] { return yearBuf.size() + rowBuf.size() >= kBatch; };
        int done = 0;
        for (const QString &p : std::as_const(files)) {
            if (isCancelled() || flushFailed) break;
            ++done;
            QFileInfo fi(p);
            const auto hit = known.constFind(p);
            // Unchanged file = one map lookup, as before -- unless the cover
            // the row points at has gone from the cache. That happened on
            // 11-21 (6,716 covers vanished and nothing rebuilt them), so a
            // missing cache file now counts as a change and is re-extracted.
            if (hit != known.constEnd()
                && hit->mtime == fi.lastModified().toSecsSinceEpoch()
                && hit->size == fi.size()
                && (hit->art.isEmpty() || !hit->art.startsWith(m_artDir)
                    || QFileInfo::exists(hit->art))) {
                if (!hit->hasYear) {
                    // Unchanged except the new year column: read the tag and set ONLY year.
                    // Never the full upsert -- that would overwrite DB-only edits (genres etc.).
                    TagLib::FileRef yf(QFile::encodeName(p).constData(), false);
                    int y = 0;
                    if (!yf.isNull() && yf.tag()) y = int(yf.tag()->year());
                    yearBuf.append({p, y});
                    if (bufFull() && !flush()) break;
                }
                if ((done % 250) == 0) emit progress(done, total);
                continue;
            }
            TrackRow r;
            if (!readTrack(p, m_artDir, r)) continue;
            r.kept = !m_keeps.isEmpty() && p.startsWith(m_keeps);
            rowBuf.append(r);
            if (bufFull() && !flush()) break;
            ++kept;
            if ((done % 100) == 0) { emit progress(done, total); }
        }
        // Files that are gone leave the library; otherwise a deleted track
        // stays in every list and every mix until the db is thrown away.
        flush();   // keeps the tags already read, also when stopping
        if (flushFailed) {
            // Nothing was removed and the covers were not touched: report the failure so
            // the engine can try again later instead of showing a false "done".
            failReason = flushError.isEmpty() ? QStringLiteral("library write failed") : flushError;
        }
        if (failReason.isEmpty() && !files.isEmpty() && !isCancelled()) {
            QSet<QString> live(files.begin(), files.end());
            // Which scanned root a path belongs to ("" = outside every root).
            auto rootOf = [&](const QString &p) {
                for (const QString &r : m_folders) {
                    const QString pre = r.endsWith('/') ? r : r + '/';
                    if (p.startsWith(pre)) return r;
                }
                return QString();
            };
            QHash<QString, int> rowsPer;
            QHash<QString, QStringList> deadPer;
            QSqlQuery q(db);
            q.exec("SELECT path FROM tracks");
            while (q.next()) {
                const QString p = q.value(0).toString();
                const QString r = rootOf(p);
                rowsPer[r] += 1;
                if (live.contains(p)) continue;
                if (!r.isEmpty() && walkErrors.contains(r)) continue;   // the walk of that root was incomplete
                // Only drop a row when the file is truly gone: its parent directory must be
                // readable (an unreadable folder looks empty) and the file must not exist.
                if (QFileInfo::exists(p)) continue;
                if (!dirReadable(QFileInfo(p).absolutePath())) continue;
                deadPer[r] << p;
            }
            int total = 0; for (auto it = rowsPer.cbegin(); it != rowsPer.cend(); ++it) total += it.value();
            QStringList dead;
            for (auto it = deadPer.cbegin(); it != deadPer.cend(); ++it) {
                const int rows = it.key().isEmpty() ? total : rowsPer.value(it.key());
                // A scan that wants to remove more than a fifth of a root's rows at once is
                // far more likely to be a half-visible disk than a real clean-out.
                if (it.value().size() > 5 && it.value().size() * 5 > rows) {
                    qWarning("ScanWorker: refusing to remove %lld of %d rows under '%s' in one scan (>20%%)",
                             static_cast<long long>(it.value().size()), rows, qPrintable(it.key()));
                    continue;
                }
                dead << it.value();
            }
            if (!dead.isEmpty()) {
                db.transaction();
                QSqlQuery d(db); d.prepare("DELETE FROM tracks WHERE path=?");
                for (const QString &p : std::as_const(dead)) { d.addBindValue(p); d.exec(); }
                db.commit();
            }
        }
        // Cover sizes for anything new, then the per-album best cover. Cheap
        // when nothing changed (no new covers = no reads; the rebuild is one
        // ~30 ms statement), and it runs here on the scan thread.
        if (failReason.isEmpty() && !isCancelled()) {
            Library::refreshArtDims(db, &m_cancel);
            if (!isCancelled()) Library::rebuildAlbumArt(db);
        }
        db.close();
        if (failReason.isEmpty() && !isCancelled()) emit progress(total, total);
    }
    QSqlDatabase::removeDatabase(conn);
    if (!failReason.isEmpty()) emit failed(failReason); else emit finished(kept);
}

// ── LibraryReader ───────────────────────────────────────────────────
LibraryReader &LibraryReader::instance()
{
    static LibraryReader *r = new LibraryReader;   // lives to aboutToQuit
    return *r;
}

LibraryReader::LibraryReader()
{
    m_path = sharedLibrary().dbPath();
    m_thread.setObjectName(QStringLiteral("nyxus-media-reader"));
    m_ctx = new QObject;
    m_ctx->moveToThread(&m_thread);
    m_thread.start(QThread::LowPriority);
    if (auto *app = QCoreApplication::instance())
        QObject::connect(app, &QCoreApplication::aboutToQuit, this, &LibraryReader::shutdown);
}

LibraryReader::~LibraryReader() { shutdown(); }

static const QString kReaderConn = QStringLiteral("nyxusmedia-reader");

void LibraryReader::post(std::function<void(QSqlDatabase &)> fn)
{
    if (!m_thread.isRunning()) return;
    const QString path = m_path;
    QMetaObject::invokeMethod(m_ctx, [fn = std::move(fn), path] {
        QSqlDatabase db = QSqlDatabase::database(kReaderConn, false);
        if (!db.isValid()) {
            db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), kReaderConn);
            db.setDatabaseName(path);
            // Read-only: this connection can never write the owner's library.
            db.setConnectOptions(QStringLiteral("QSQLITE_OPEN_READONLY;QSQLITE_BUSY_TIMEOUT=3000"));
        }
        if (!db.isOpen() && !db.open()) {
            qWarning() << "media engine: reader open failed" << db.lastError().text();
            return;
        }
        fn(db);
    }, Qt::QueuedConnection);
}

void LibraryReader::shutdown()
{
    if (!m_thread.isRunning()) return;
    QMetaObject::invokeMethod(m_ctx, [] {
        {
            QSqlDatabase db = QSqlDatabase::database(kReaderConn, false);
            if (db.isOpen()) db.close();
        }
        QSqlDatabase::removeDatabase(kReaderConn);
    }, Qt::BlockingQueuedConnection);
    m_thread.quit();
    m_thread.wait(3000);
    delete m_ctx;            // its thread has finished; safe from here
    m_ctx = nullptr;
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
