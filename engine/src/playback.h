#pragma once
// Nyxus Media -- playback, queue and session.
//
// Why this moved out of QML. The queue used to BE the library grid: next()
// walked whatever TrackModel happened to be on screen, so opening another
// artist, typing in search or switching to Loved silently changed what played
// next (and nowIndex pointed at a different song in the new list). A queue
// has to be its own list, owned by something that outlives the page you are
// looking at -- and the D-Bus remote, the media keys and the phone all need
// to reach that same list without a window in between. So it lives here,
// next to the QMediaPlayer it drives.
//
// Model:
//   m_items     id -> track row (ids are unique per queue entry, so the same
//               song can sit in the queue twice)
//   m_original  ids in the order they were added ("unshuffled")
//   m_order     ids in PLAY order. Equal to m_original when shuffle is off;
//               a Fisher-Yates permutation with the current track first when
//               it is on. Everything public (indices, the model, the remote)
//               speaks play order.
#include <QObject>
#include <QAbstractListModel>
#include <QHash>
#include <QVector>
#include <QTimer>
#include <QElapsedTimer>
#include <QVariantMap>
#include <QStringList>
#include <QUrl>
#include <QtQml/qqmlregistration.h>
#include <functional>
#include "library.h"

class QMediaPlayer;
class QAudioOutput;
class Playback;

// The queue as a list model, rows in play order. A real model rather than a
// JS array so a 6,000-track queue costs delegates only for the visible rows,
// and a move or remove animates one row instead of rebuilding the list.
class QueueModel : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
public:
    enum Roles { PathRole = Qt::UserRole + 1, TitleRole, ArtistRole, AlbumRole,
                 GenreRole, ArtRole, DurationRole, LovedRole, CurrentRole,
                 PlayedRole, UidRole };
    explicit QueueModel(Playback *pb);
    int rowCount(const QModelIndex &p = {}) const override;
    QVariant data(const QModelIndex &i, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    Q_INVOKABLE QVariantMap get(int row) const;
signals:
    void countChanged();
private:
    friend class Playback;
    Playback *m_pb;
};

class Playback : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QueueModel *queue READ queue CONSTANT)
    Q_PROPERTY(int count READ count NOTIFY queueChanged)
    Q_PROPERTY(int currentIndex READ currentIndex NOTIFY currentIndexChanged)
    Q_PROPERTY(QVariantMap current READ current NOTIFY currentChanged)
    Q_PROPERTY(QString currentPath READ currentPath NOTIFY currentChanged)
    Q_PROPERTY(bool hasTrack READ hasTrack NOTIFY currentChanged)
    Q_PROPERTY(bool playing READ playing NOTIFY stateChanged)
    Q_PROPERTY(QString status READ status NOTIFY stateChanged)          // Playing | Paused | Stopped
    Q_PROPERTY(qint64 position READ position NOTIFY positionChanged)    // ms
    Q_PROPERTY(qint64 duration READ duration NOTIFY durationChanged)    // ms
    Q_PROPERTY(qreal volume READ volume WRITE setVolume NOTIFY volumeChanged)   // slider 0..1
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY volumeChanged)
    Q_PROPERTY(bool shuffle READ shuffle WRITE setShuffle NOTIFY shuffleChanged)
    Q_PROPERTY(QString loop READ loop WRITE setLoop NOTIFY loopChanged)  // None | Playlist | Track
    Q_PROPERTY(qreal rate READ rate WRITE setRate NOTIFY rateChanged)
    Q_PROPERTY(bool canNext READ canNext NOTIFY queueChanged)
    Q_PROPERTY(bool canPrevious READ canPrevious NOTIFY queueChanged)
    Q_PROPERTY(bool sleepActive READ sleepActive NOTIFY sleepChanged)
    Q_PROPERTY(bool sleepEndOfTrack READ sleepEndOfTrack NOTIFY sleepChanged)
    Q_PROPERTY(int sleepRemaining READ sleepRemaining NOTIFY sleepChanged)   // seconds
    Q_PROPERTY(QVariantList lyrics READ lyrics NOTIFY lyricsChanged)        // [{time: ms|-1, text}]
    Q_PROPERTY(bool lyricsSynced READ lyricsSynced NOTIFY lyricsChanged)
    Q_PROPERTY(int lyricIndex READ lyricIndex NOTIFY lyricIndexChanged)
    Q_PROPERTY(bool windowActive READ windowActive WRITE setWindowActive NOTIFY windowActiveChanged)
    Q_PROPERTY(bool notifications READ notifications WRITE setNotifications NOTIFY notificationsChanged)
    Q_PROPERTY(bool remotePublished READ remotePublished NOTIFY remotePublishedChanged)

public:
    explicit Playback(QObject *parent = nullptr);
    ~Playback() override;

    QueueModel *queue() { return m_model; }
    int count() const { return int(m_order.size()); }
    int currentIndex() const { return m_cur < 0 ? -1 : int(m_order.indexOf(m_cur)); }
    QVariantMap current() const;
    QString currentPath() const;
    bool hasTrack() const { return m_cur >= 0 && m_items.contains(m_cur); }
    bool playing() const;
    QString status() const;
    qint64 position() const;
    qint64 duration() const;
    qreal volume() const { return m_volume; }
    void setVolume(qreal v);
    bool muted() const { return m_muted; }
    void setMuted(bool m);
    bool shuffle() const { return m_shuffle; }
    void setShuffle(bool on);
    QString loop() const { return m_loop; }
    void setLoop(const QString &l);
    qreal rate() const { return m_rate; }
    void setRate(qreal r);
    bool canNext() const;
    bool canPrevious() const { return hasTrack(); }
    bool sleepActive() const { return m_sleepEndOfTrack || m_sleepTimer.isActive(); }
    bool sleepEndOfTrack() const { return m_sleepEndOfTrack; }
    int sleepRemaining() const;
    QVariantList lyrics() const { return m_lyrics; }
    bool lyricsSynced() const { return m_lyricsSynced; }
    int lyricIndex() const { return m_lyricIndex; }
    bool windowActive() const { return m_windowActive; }
    void setWindowActive(bool a);
    bool notifications() const { return m_notify; }
    void setNotifications(bool n);
    bool remotePublished() const { return m_published; }

    // Used by QueueModel and the D-Bus adaptors.
    const TrackRow *rowAt(int playIndex) const;
    int uidAt(int playIndex) const;
    int currentUid() const { return m_cur; }
    QString queueJson() const;

    // ── transport ──
    Q_INVOKABLE void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void playPause();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    Q_INVOKABLE void setPosition(qint64 ms);
    Q_INVOKABLE void seekBy(qint64 deltaMs);
    Q_INVOKABLE void cycleLoop();          // None -> Playlist -> Track -> None
    Q_INVOKABLE void toggleShuffle() { setShuffle(!m_shuffle); }
    Q_INVOKABLE void toggleMute() { setMuted(!m_muted); }

    // ── queue ──
    // Replace the queue with `paths`, starting at `start` (index into paths).
    Q_INVOKABLE void playPaths(const QStringList &paths, int start = 0);
    // Same, but shuffle is switched on and the first track is random.
    Q_INVOKABLE void playPathsShuffled(const QStringList &paths);
    Q_INVOKABLE void playScope(const QString &scope, const QString &value, bool shuffled);
    Q_INVOKABLE void enqueue(const QStringList &paths, bool playNext);
    Q_INVOKABLE void playIndex(int i);
    Q_INVOKABLE void removeAt(int i);
    Q_INVOKABLE void moveItem(int from, int to);
    Q_INVOKABLE void clearQueue();
    // Files, folders (recursed), .m3u/.m3u8 playlists or file:// URLs, as
    // handed over by the command line, a second launch or a drop. Replaces
    // the queue and starts playing.
    Q_INVOKABLE void openPaths(const QStringList &pathsOrUrls);
    Q_INVOKABLE void openUrls(const QList<QUrl> &urls);
    // Insert one file right after the current track and play it now. This
    // is MPRIS OpenUri: it should not throw away the listener's queue.
    Q_INVOKABLE void playNow(const QString &pathOrUrl);

    // ── loved ── (empty path = current track)
    Q_INVOKABLE bool toggleLoved(const QString &path = QString());
    Q_INVOKABLE bool isLoved(const QString &path = QString());

    // ── sleep ── minutes > 0 counts down, -1 = stop at end of this track, 0 cancels
    Q_INVOKABLE void setSleepTimer(int minutes);

    // ── remote ──
    // Claims org.mpris.MediaPlayer2.nyxus_media on the session bus. Called
    // by the standalone host only, so importing Nyxus.Media somewhere else
    // (the shell) never makes that process pose as the player.
    Q_INVOKABLE bool publishRemote();
    Q_INVOKABLE void requestRaise() { emit raiseRequested(); }

    Q_INVOKABLE void saveSession();

signals:
    void queueChanged();              // structure of the play order changed
    void currentIndexChanged();
    void currentChanged();
    void stateChanged();
    void positionChanged();
    void durationChanged();
    void volumeChanged();
    void shuffleChanged();
    void loopChanged();
    void rateChanged();
    void sleepChanged();
    void lyricsChanged();
    void lyricIndexChanged();
    void windowActiveChanged();
    void notificationsChanged();
    void remotePublishedChanged();
    void seeked(qint64 positionMs);   // explicit jumps only (MPRIS Seeked)
    void raiseRequested();
    void trackStarted(const QString &path);

private:
    friend class QueueModel;
    int addItem(const TrackRow &r);
    QVector<int> shuffled(const QVector<int> &ids, int keepFirst) const;
    void setCurrent(int uid, bool autoplay, qint64 startMs = 0);
    void loadSource();
    void advance(bool userInitiated);
    void onEndOfMedia();
    void resetModel(const std::function<void()> &mutate);
    void applyVolume();
    void scheduleSave();
    void restoreSession();
    void loadLyrics();
    void updateLyricIndex();
    void notifyTrack();
    void maybeCountPlay();
    QStringList expandPaths(const QStringList &in) const;
    QString sessionPath() const;
    QString lovePath(const QString &path) const;

    QMediaPlayer *m_player = nullptr;
    QAudioOutput *m_audio = nullptr;
    QueueModel *m_model = nullptr;

    QHash<int, TrackRow> m_items;
    QVector<int> m_original, m_order;
    int m_cur = -1;
    int m_nextUid = 1;

    qreal m_volume = 0.8;
    bool m_muted = false;
    bool m_shuffle = false;
    QString m_loop = QStringLiteral("None");
    qreal m_rate = 1.0;

    bool m_wantPlay = false;          // play once the source has loaded
    bool m_stopped = false;           // explicitly stopped / ran off the end of the queue
    qint64 m_pendingSeek = -1;        // applied once the source has loaded
    bool m_counted = false;           // this listen already written to `plays`
    int m_errorRun = 0;               // consecutive unplayable files

    QTimer m_sleepTimer;              // single shot, the whole countdown
    QTimer m_sleepTick;               // 1 Hz, for the UI and the remote
    bool m_sleepEndOfTrack = false;
    QTimer m_fade;                    // sleep fade-out
    qreal m_fadeGain = 1.0;

    QVariantList m_lyrics;
    QVector<qint64> m_lyricTimes;
    bool m_lyricsSynced = false;
    int m_lyricIndex = -1;

    bool m_windowActive = false;
    bool m_notify = true;
    uint m_notifyId = 0;
    bool m_restoring = false;

    QTimer m_saveDebounce;
    QTimer m_positionSave;
    bool m_published = false;
    QObject *m_dbusHost = nullptr;
};
