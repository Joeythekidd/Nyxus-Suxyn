#pragma once
// The QML-facing face of the engine. Quickshell imports this as
// `import Nyxus.Media` and talks to one singleton.
#include <QObject>
#include <QFileSystemWatcher>
#include <QTimer>
#include <QAbstractListModel>
#include <QVariantList>
#include <QStringList>
#include <QStandardPaths>
#include <QThread>
#include <QtQml/qqmlregistration.h>
#include <QQmlParserStatus>
#include <atomic>
#include <memory>
#include "library.h"

// Tracks as a real model. The UI binds a ListView straight to this and Qt
// creates delegates only for rows on screen -- which is the entire reason
// for the move: the old path handed QML a JS array of every track in the
// library and asked it to hold all of them live.
class TrackModel : public QAbstractListModel, public QQmlParserStatus {
    Q_OBJECT
    Q_INTERFACES(QQmlParserStatus)
    QML_ELEMENT
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(QString sortKey READ sortKey WRITE setSortKey NOTIFY sortChanged)
    Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY filterChanged)
    Q_PROPERTY(QString scope READ scope WRITE setScope NOTIFY scopeChanged)
    Q_PROPERTY(QString scopeValue READ scopeValue WRITE setScopeValue NOTIFY scopeChanged)
    // True while a query is running and no rows have arrived yet, so an empty
    // list can be told apart from "still loading" (no "nothing here" flash).
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
public:
    enum Roles { PathRole = Qt::UserRole + 1, TitleRole, ArtistRole, AlbumRole,
                 GenreRole, ArtRole, DurationRole, KeptRole, LovedRole,
                 PlaysRole, LastPlayedRole };
    explicit TrackModel(QObject *parent = nullptr);
    int rowCount(const QModelIndex &p = {}) const override;
    QVariant data(const QModelIndex &i, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString sortKey() const { return m_sort; }
    void setSortKey(const QString &s);
    QString filter() const { return m_filter; }
    void setFilter(const QString &f);
    QString scope() const { return m_scope; }
    void setScope(const QString &s);
    QString scopeValue() const { return m_scopeValue; }
    void setScopeValue(const QString &v);

    bool loading() const { return m_loading; }

    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE QStringList paths() const;
    Q_INVOKABLE void reload();

    // Declarative property assignments all land before the object is ready,
    // so the single load happens here rather than once per assignment.
    void classBegin() override {}
    void componentComplete() override;
signals:
    void countChanged();
    void sortChanged();
    void filterChanged();
    void scopeChanged();
    void loadingChanged();
private:
    void applyRows(quint64 gen, QVector<TrackRow> rows);
    QVector<TrackRow> m_rows;
    QString m_sort = "title", m_filter, m_scope, m_scopeValue;
    bool m_ready = false;   // suppress loads until componentComplete()
    bool m_loading = false;
    // Generation of the newest request. Shared with the reader thread so a
    // query that has been overtaken (typing fast, sorting twice) is skipped
    // before it runs and dropped if it finishes late.
    std::shared_ptr<std::atomic<quint64>> m_latest = std::make_shared<std::atomic<quint64>>(0);
};

// The artist, album and genre pages. A real list model rather than a JS array:
// the old way handed QML 3,600 + 8,500 + genre rows as JS objects every time
// the counts changed (a heart, a scan), ~150 ms on the GUI thread each time.
// Here only the tiles on screen ever read a row. Each row is exposed whole
// as the `modelData` role, so the delegates did not have to change.
class GroupModel : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int count READ count NOTIFY countChanged)
public:
    using QAbstractListModel::QAbstractListModel;
    int count() const { return int(m_rows.size()); }
    int rowCount(const QModelIndex &p = {}) const override { return p.isValid() ? 0 : count(); }
    QVariant data(const QModelIndex &i, int role) const override
    {
        if (role != Qt::UserRole + 1 || i.row() < 0 || i.row() >= m_rows.size()) return {};
        return m_rows.at(i.row());
    }
    QHash<int, QByteArray> roleNames() const override { return {{Qt::UserRole + 1, "modelData"}}; }
    Q_INVOKABLE QVariantMap get(int row) const
    {
        return (row < 0 || row >= m_rows.size()) ? QVariantMap() : m_rows.at(row).toMap();
    }
    // Returns false (and does nothing) when the rows are what is already shown.
    bool setRows(const QVariantList &rows)
    {
        if (rows == m_rows) return false;
        const bool countMoved = rows.size() != m_rows.size();
        beginResetModel();
        m_rows = rows;
        endResetModel();
        if (countMoved) emit countChanged();
        return true;
    }
signals:
    void countChanged();
private:
    QVariantList m_rows;
};

// Paths for a library scope, in that scope's natural order. Scopes:
// all (or ""), artist, album, genre, kept, loved, folder, recent,
// mostplayed, playlist (value = playlist id). Shared by MediaEngine.pathsFor,
// the playback queue and the D-Bus remote's PlayScope.
QStringList scopePaths(const QString &scope, const QString &value);

class MediaEngine : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int trackCount READ trackCount NOTIFY statsChanged)
    Q_PROPERTY(int albumCount READ albumCount NOTIFY statsChanged)
    Q_PROPERTY(int artistCount READ artistCount NOTIFY statsChanged)
    Q_PROPERTY(int genreCount READ genreCount NOTIFY statsChanged)
    Q_PROPERTY(int lovedCount READ lovedCount NOTIFY statsChanged)
    Q_PROPERTY(int playedCount READ playedCount NOTIFY statsChanged)
    Q_PROPERTY(int hookCount READ hookCount NOTIFY statsChanged)
    Q_PROPERTY(int beatCount READ beatCount NOTIFY statsChanged)
    Q_PROPERTY(int mixCount READ mixCount NOTIFY statsChanged)
    Q_PROPERTY(bool scanning READ scanning NOTIFY scanningChanged)
    Q_PROPERTY(int scanDone READ scanDone NOTIFY scanProgress)
    Q_PROPERTY(int scanTotal READ scanTotal NOTIFY scanProgress)
    Q_PROPERTY(QString dbPath READ dbPath CONSTANT)
    Q_PROPERTY(QString genreMapPath READ genreMapPath CONSTANT)
    Q_PROPERTY(GroupModel *artistModel READ artistModel CONSTANT)
    Q_PROPERTY(GroupModel *albumModel READ albumModel CONSTANT)
    Q_PROPERTY(GroupModel *genreModel READ genreModel CONSTANT)
    Q_PROPERTY(bool groupsLoaded READ groupsLoaded NOTIFY groupsLoadedChanged)
public:
    explicit MediaEngine(QObject *parent = nullptr);
    ~MediaEngine() override;

    int trackCount() const { return m_tracks; }
    int albumCount() const { return m_albums; }
    int artistCount() const { return m_artists; }
    int genreCount() const { return m_genres; }
    int lovedCount() const { return m_loved; }
    int playedCount() const { return m_played; }
    int hookCount() const { return m_hooks; }
    int beatCount() const { return m_beats; }
    int mixCount() const { return m_mixes; }
    bool scanning() const { return m_scanning; }
    int scanDone() const { return m_done; }
    int scanTotal() const { return m_total; }
    QString dbPath() const { return m_lib.dbPath(); }
    GroupModel *artistModel() { return &m_artistModel; }
    GroupModel *albumModel() { return &m_albumModel; }
    GroupModel *genreModel() { return &m_genreModel; }
    bool groupsLoaded() const { return m_groupsLoaded; }

    // The engine owns storage locations, so it also names the artist->genre
    // map the Python fetcher writes. Keeps the path out of every QML caller.
    QString genreMapPath() const
    {
        return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
               + QStringLiteral("/nyxus/media-artist-genre.json");
    }

    Q_INVOKABLE void scan(const QStringList &folders);
    Q_INVOKABLE void refreshStats();
    Q_INVOKABLE QVariantList albums(const QString &sortKey = "title", int limit = 0);
    Q_INVOKABLE QVariantList artists(const QString &sortKey = "name", int limit = 0);
    Q_INVOKABLE QVariantList genres();
    // Artists ("count" order), albums ("artist" order) and genres, read on the
    // reader thread into artistModel / albumModel / genreModel. Several calls
    // in a row collapse into one read; unchanged results change nothing.
    Q_INVOKABLE void requestGroups();
    // Thread-agnostic bodies of artists()/albums()/genres().
    static QVariantList artistsOn(QSqlDatabase &db, const QString &sortKey, int limit);
    static QVariantList albumsOn(QSqlDatabase &db, const QString &sortKey, int limit);
    static QVariantList genresOn(QSqlDatabase &db);
    Q_INVOKABLE QVariantList artistsInGenre(const QString &genre);
    Q_INVOKABLE QStringList pathsFor(const QString &scope, const QString &value);
    Q_INVOKABLE QVariantList mix(const QString &kind, const QString &value, int n);
    Q_INVOKABLE bool setGenreForArtist(const QString &artist, const QString &genre);
    Q_INVOKABLE QVariantList untaggedArtists(int limit);
    // Bridge for the artist->genre map the Python side fetches from
    // MusicBrainz and Apple. Network I/O stays over there where it is
    // already written and is purely I/O bound; STORAGE lives here.
    Q_INVOKABLE int importArtistGenres(const QString &jsonPath);
    Q_INVOKABLE bool isLoved(const QString &path);
    // Returns the new state. Empty path is a no-op.
    Q_INVOKABLE bool toggleLoved(const QString &path);
    // On-disk crates under ~/Music: "Hooks", "Beats", "Mixes".
    Q_INVOKABLE QString crateDir(const QString &name) const;

    // Saved playlists (SQLite tables playlists / playlist_items).
    Q_INVOKABLE QVariantList playlists();
    Q_INVOKABLE int createPlaylist(const QString &name);
    Q_INVOKABLE bool renamePlaylist(int id, const QString &name);
    Q_INVOKABLE bool deletePlaylist(int id);
    Q_INVOKABLE int addToPlaylist(int id, const QStringList &paths);
    Q_INVOKABLE bool removeFromPlaylist(int id, const QString &path);
    // Writes an extended .m3u8; empty filePath means ~/Music/Playlists/<name>.m3u8.
    // Returns the file written, or "" on failure.
    Q_INVOKABLE QString exportPlaylist(int id, const QString &filePath = QString());
    // Returns the new playlist id, or -1 if the file held no playable entries.
    Q_INVOKABLE int importPlaylist(const QString &filePath);
    Q_INVOKABLE QString playlistDir() const;
    // .m3u/.m3u8 files in ~/Music/Playlists and the top of ~/Music.
    Q_INVOKABLE QStringList playlistFiles() const;
    static QStringList readM3u(const QString &filePath, QString *nameOut = nullptr);

    // Smart playlists (table smart_playlists; rules in smartrules.h). The rules are stored,
    // the songs are looked up every time, so a smart playlist is always current.
    Q_INVOKABLE QVariantList smartPlaylists();                       // [{id,name,count,summary,rules}]
    Q_INVOKABLE QString validateSmart(const QString &rulesJson);    // "" = ok, else why not
    Q_INVOKABLE int smartCount(const QString &rulesJson);           // songs matching right now (-1 = invalid)
    Q_INVOKABLE int createSmartPlaylist(const QString &name, const QString &rulesJson);   // -1 = invalid
    Q_INVOKABLE bool updateSmartPlaylist(int id, const QString &name, const QString &rulesJson);
    Q_INVOKABLE bool deleteSmartPlaylist(int id);
    // Save a list of songs (e.g. the play queue) as a new playlist; returns its id.
    Q_INVOKABLE int savePathsAsPlaylist(const QString &name, const QStringList &paths);

    // Album / artist pages.
    Q_INVOKABLE QVariantMap albumInfo(const QString &artist, const QString &album);
    Q_INVOKABLE QVariantMap artistInfo(const QString &artist);
    Q_INVOKABLE QVariantList artistAlbums(const QString &artist);    // discography, oldest first
    // Cover editor. Covers go to the app's own cache (~/.cache/nyxus/media-art) and the
    // art_override table; the audio files are never written. Returns "" or why not.
    Q_INVOKABLE QString setAlbumArt(const QString &artist, const QString &album, const QString &fileOrUrl);
    Q_INVOKABLE bool clearAlbumArt(const QString &artist, const QString &album);   // back to the default cover
signals:
    void playlistsChanged();
    void statsChanged();
    void scanningChanged();
    void scanProgress();
    void scanFinished(int changed);
    // A scan could not write to the library (it was locked, or the disk refused). Nothing
    // was removed; the engine retries with backoff, `willRetry` says whether it will.
    void scanFailed(const QString &reason, bool willRetry);
    void groupsLoadedChanged();
private:
    GroupModel m_artistModel, m_albumModel, m_genreModel;
    bool m_groupsLoaded = false;
    bool m_groupsPending = false;
    bool m_groupsAgain = false;
    Library &m_lib;
    // The running library scan, if any (see stopScan()).
    void stopScan();
    static constexpr int kScanStopMs = 10000;
    QThread *m_thread = nullptr;
    ScanWorker *m_worker = nullptr;
    bool m_scanAgain = false;
    int m_scanRetries = 0;               // consecutive failed scans (reset by a good one)
    QTimer m_retryTimer;                 // backoff before the next retry
    QStringList m_retryFolders;
    static constexpr int kScanRetryMax = 4;
    static constexpr int kScanRetryBaseMs = 2000;
    QStringList m_scanAgainFolders;
    bool m_scanning = false;
    int m_tracks = 0, m_albums = 0, m_artists = 0, m_genres = 0, m_loved = 0, m_played = 0;
    int m_hooks = 0, m_beats = 0, m_mixes = 0;
    int m_done = 0, m_total = 0;

    // The library file is not ours alone -- the Python genre fetcher writes to
    // it while the app is open. Without this the sidebar keeps showing the
    // counts from launch and quietly disagrees with the pages.
    QFileSystemWatcher m_watch;
    QTimer m_statsDebounce;
};
