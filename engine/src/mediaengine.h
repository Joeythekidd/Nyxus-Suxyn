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
private:
    QVector<TrackRow> m_rows;
    QString m_sort = "title", m_filter, m_scope, m_scopeValue;
    bool m_ready = false;   // suppress loads until componentComplete()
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
signals:
    void playlistsChanged();
    void statsChanged();
    void scanningChanged();
    void scanProgress();
    void scanFinished(int changed);
private:
    Library &m_lib;
    QThread *m_thread = nullptr;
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
