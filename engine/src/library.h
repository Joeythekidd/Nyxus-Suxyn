#pragma once
// Nyxus Suxyn — the media engine's library: SQLite storage + a threaded
// TagLib scanner.
//
// Why this exists in C++ at all. The Python layer it replaces answered one
// command, `list`, by serialising the ENTIRE library to stdout as JSON --
// MEASURED at 3.7 MB for 2,371 tracks, which projects to ~23 MB at the
// 15,000 songs the owner is aiming for, parsed in QML's JS engine on every
// refresh, with the same tracks duplicated 5,247 extra times across the
// genres, mixes and kept arrays. That is not a rendering problem and no
// amount of QML tuning fixes it; it is a storage problem.
//
// So the library lives in SQLite and the UI asks for the rows it is about
// to draw. Sorting "alphabetical order and by artist" stops being a
// re-serialise of everything and becomes an ORDER BY.
#include <QObject>
#include <QString>
#include <QStringList>
#include <QSqlDatabase>
#include <QVariantList>
#include <QThread>
#include <QAtomicInt>
#include <QVector>
#include <functional>

class QSqlQuery;

struct TrackRow {
    QString path, title, artist, album, genre, art;
    qint64 mtime = 0, size = 0;
    int duration = 0;
    int year = 0;             // tag year, 0 = none
    bool kept = false;
    bool loved = false;
    int plays = 0;            // listens recorded in the plays table
    qint64 lastPlayed = 0;    // epoch seconds of the latest listen, 0 = never
};

// Walks the folders off the GUI thread. 15,000 files cannot be stat'd and
// tag-read on the thread that is also drawing a 60 Hz visualiser.
//
// It must also STOP when asked. run() is one long call, so the thread's event
// loop (and with it QThread::quit()) is not reached until the walk is over.
// On 12-09 the app was closed while a scan sat in SQLite's busy wait (a second
// copy of the player held the write lock); the engine waited its 3 s, then
// QObject deleted the still-running QThread and Qt aborted the process
// ("QThread: Destroyed while thread '' is still running", SIGABRT, core).
// requestCancel() is checked between files, inside the directory walk and
// inside SQLite's busy wait, so a close mid-scan returns in milliseconds.
class ScanWorker : public QObject {
    Q_OBJECT
public:
    ScanWorker(QStringList folders, QString keepsRoot, QString dbPath, QString artDir);
    // Safe from any thread. Rows already committed stay; nothing is removed
    // from the library by a scan that did not finish its walk.
    void requestCancel() { m_cancel.storeRelaxed(1); }
    bool isCancelled() const { return m_cancel.loadRelaxed() != 0; }
public slots:
    void run();
signals:
    void progress(int done, int total);
    void finished(int tracks);
    // The scan could not write its results (database locked / write error). Nothing was
    // removed from the library; the engine retries with backoff.
    void failed(const QString &reason);
private:
    QStringList m_folders;
    QString m_keeps, m_db, m_artDir;
    QAtomicInt m_cancel{0};
};

class Library : public QObject {
    Q_OBJECT
public:
    explicit Library(QObject *parent = nullptr);
    ~Library() override;

    bool open(const QString &path);
    void close();
    static void ensureSchema(QSqlDatabase &db);
    // Derived cover tables (see ensureSchema). Safe on any connection/thread
    // that owns `db`.
    static void rebuildAlbumArt(QSqlDatabase &db);
    static int refreshArtDims(QSqlDatabase &db, const QAtomicInt *cancel = nullptr);
    QVariantList query(const QString &sql, const QVariantList &binds = {});
    // The same, on any connection (the reader thread has its own).
    static QVariantList queryOn(QSqlDatabase &db, const QString &sql, const QVariantList &binds = {});
    QSqlDatabase &db() { return m_db; }
    QString dbPath() const { return m_path; }
    // Heart toggle: models update one row instead of resetting the whole grid.
    void notifyLoved(const QString &path, bool loved);

    // Hearts, owned here so every caller (the UI, the playback queue, the
    // D-Bus remote) goes through one place and every open view hears about it.
    bool isLoved(const QString &path);
    bool setLoved(const QString &path, bool loved);

    // One row per listen. A table rather than a counter column on `tracks`
    // so "recently played" has real timestamps and a rescan cannot reset it.
    void recordPlay(const QString &path);

    // Full track rows for an arbitrary list of paths, in the order given.
    // Paths the library has never scanned (a file opened from the command
    // line, a drag-and-drop from elsewhere) are read with TagLib on the spot.
    QVector<TrackRow> rowsForPaths(const QStringList &paths);

    // The column list every track query shares: the same art fallback chain
    // (hi-res override, embedded, album sibling) everywhere a track is drawn.
    static QString trackSelectSql();
    // Decodes one row of a trackSelectSql() query.
    static TrackRow rowFrom(const QSqlQuery &q);
signals:
    // Raised whenever rows change underneath open models (a scan finishing,
    // a genre import). Models listen so they never show a stale library.
    void changed();
    void lovedChanged(const QString &path, bool loved);
    void playRecorded(const QString &path);
    void playlistsChanged();
private:
    QSqlDatabase m_db;
    QString m_path, m_conn;
};

// A second, read-only connection on its own thread. The song list, the
// artist and album pages are read here so a 10,000-row query never runs on
// the thread that draws frames; results are handed back as plain values.
class LibraryReader : public QObject {
    Q_OBJECT
public:
    static LibraryReader &instance();
    // Runs fn on the reader thread with its connection. Calls run in order.
    void post(std::function<void(QSqlDatabase &)> fn);
private:
    LibraryReader();
    ~LibraryReader() override;
    void shutdown();
    QThread m_thread;
    QObject *m_ctx = nullptr;
    QString m_path;
};

// One Library per process, opened on first use.
//
// TrackModel used to reach for the connection by name and silently return zero
// rows if MediaEngine had not been constructed yet -- so a model declared next
// to its engine in QML raced the engine and lost. Construction order is not
// something QML authors should have to reason about.
Library &sharedLibrary();

// Reads tags + embedded cover for ONE file, any format TagLib understands.
// Returns false if the file is not readable as audio.
bool readTrack(const QString &path, const QString &artDir, TrackRow &out);
