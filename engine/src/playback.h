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
// next to the sound engine it drives.
//
// Sound engine v2 (2026-12-02): two libmpv decks (mpvdeck.h) instead of
// QMediaPlayer. Gapless: the active deck holds [current, next] and mpv joins
// them sample-exact. Crossfade / automix: the other deck starts the next song
// while this one fades (equal-power). ReplayGain from tags or the background
// loudness scan (loudness.h). Output device: any PipeWire sink, or "auto"
// which follows the system default.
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

class MpvDeck;
class LoudnessScanner;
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
    // Plain-words reason the last song could not play ("" when all is well). Cleared when a song starts.
    Q_PROPERTY(QString problem READ problem NOTIFY problemChanged)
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
    // ── sound engine v2 ──
    Q_PROPERTY(QString engine READ engine CONSTANT)                          // "mpv" | "none"
    Q_PROPERTY(QString replayGain READ replayGain WRITE setReplayGain NOTIFY soundChanged)   // off | track | album
    Q_PROPERTY(qreal replayGainPreamp READ replayGainPreamp WRITE setReplayGainPreamp NOTIFY soundChanged) // dB
    Q_PROPERTY(qreal crossfade READ crossfade WRITE setCrossfade NOTIFY soundChanged)        // seconds 0..12
    Q_PROPERTY(bool automix READ automix WRITE setAutomix NOTIFY soundChanged)
    Q_PROPERTY(bool crossfadeAlbums READ crossfadeAlbums WRITE setCrossfadeAlbums NOTIFY soundChanged)
    Q_PROPERTY(QString outputDevice READ outputDevice WRITE setOutputDevice NOTIFY soundChanged)
    Q_PROPERTY(QVariantList outputDevices READ outputDevices NOTIFY devicesChanged)          // [{id, name, present}]
    Q_PROPERTY(bool loudnessScan READ loudnessScan WRITE setLoudnessScan NOTIFY soundChanged)
    // False when the background scan is switched off from outside (environment), whatever the setting says.
    Q_PROPERTY(bool loudnessScanAvailable READ loudnessScanAvailable CONSTANT)
    Q_PROPERTY(int loudnessMeasured READ loudnessMeasured NOTIFY loudnessProgress)
    Q_PROPERTY(int loudnessTotal READ loudnessTotal NOTIFY loudnessProgress)
    Q_PROPERTY(qreal currentGain READ currentGain NOTIFY gainChanged)                        // dB applied now
    Q_PROPERTY(QString currentGainSource READ currentGainSource NOTIFY gainChanged)          // tags | scan | estimate | off
    Q_PROPERTY(bool crossfading READ crossfading NOTIFY crossfadingChanged)

public:
    explicit Playback(QObject *parent = nullptr);
    ~Playback() override;

    QueueModel *queue() { return m_model; }
    int count() const { return int(m_order.size()); }
    int currentIndex() const { return m_cur < 0 ? -1 : int(m_order.indexOf(m_cur)); }
    QVariantMap current() const;
    QString currentPath() const;
    QString problem() const { return m_problem; }
    Q_INVOKABLE void dismissProblem() { setProblem(QString()); }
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

    QString engine() const;
    QString replayGain() const { return m_rgMode; }
    void setReplayGain(const QString &mode);
    qreal replayGainPreamp() const { return m_rgPreamp; }
    void setReplayGainPreamp(qreal db);
    qreal crossfade() const { return m_crossfade; }
    void setCrossfade(qreal sec);
    bool automix() const { return m_automix; }
    void setAutomix(bool on);
    bool crossfadeAlbums() const { return m_xfAlbums; }
    void setCrossfadeAlbums(bool on);
    QString outputDevice() const { return m_device; }
    bool loudnessScanAvailable() const { return !qEnvironmentVariableIsSet("NYXUS_MEDIA_NO_LOUDNESS_SCAN"); }
    void setOutputDevice(const QString &id);
    QVariantList outputDevices() const;
    bool loudnessScan() const { return m_loudScan; }
    void setLoudnessScan(bool on);
    int loudnessMeasured() const;
    int loudnessTotal() const;
    qreal currentGain() const { return m_curGain; }
    QString currentGainSource() const { return m_curGainSrc; }
    bool crossfading() const { return m_xf; }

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
    // The queue's file paths in play order (for Save as playlist).
    Q_INVOKABLE QStringList queuePaths() const;
    // What will play when the current song ends by itself ("" when nothing).
    Q_INVOKABLE QString nextUpPath() const { return pathOf(followingUid()); }
    // True while the next song is already loaded behind this one (gapless join).
    Q_INVOKABLE bool nextPreloaded() const { return m_preEntry > 0; }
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

    // ── loudness ──
    // Measure these files now (ahead of the background pass).
    Q_INVOKABLE void analyze(const QStringList &paths);
    // {measured, lufs, peak, gain, albumGain, leadIn, tail, tags} for one file.
    Q_INVOKABLE QVariantMap loudnessInfo(const QString &path = QString());

signals:
    void queueChanged();              // structure of the play order changed
    void currentIndexChanged();
    void currentChanged();
    void stateChanged();
    void problemChanged();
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
    void soundChanged();
    void devicesChanged();
    void loudnessProgress();
    void gainChanged();
    void crossfadingChanged();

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

    // ── engine v2 ──
    MpvDeck *active() const { return m_deck[m_active]; }
    MpvDeck *other() const { return m_deck[1 - m_active]; }
    bool loaded() const { return m_curEntry > 0; }
    QString pathOf(int uid) const;
    int followingUid() const;
    bool gaplessBetween(int a, int b) const;
    QVariantMap fileOptions(const QString &path, double *gainOut = nullptr, QString *srcOut = nullptr);
    void adoptCurrent(int uid, qint64 entry);
    void refreshNext();
    void checkTransition();
    void beginCrossfade(int uid, double len, double inStart);
    void crossfadeTick();
    void finishCrossfade();
    void applyDeckSettings();
    void applyDevice();
    void onStartFile(int deck, qint64 entry);
    void onEndFile(int deck, qint64 entry, int reason, const QString &err);
    void onScanned(const QString &path);
    void setCurrentGain(double db, const QString &src);
    double fallbackGain();

    MpvDeck *m_deck[2] = {nullptr, nullptr};
    int m_active = 0;
    LoudnessScanner *m_loud = nullptr;
    QueueModel *m_model = nullptr;

    qint64 m_curEntry = -1;           // active deck's entry for m_cur (-1 = cued, not loaded)
    qint64 m_preEntry = -1;           // gapless "next" appended to the active deck
    int m_preUid = -1;
    QString m_prePath;
    int m_fadeUid = -1;               // next song, reached by crossfade/automix instead
    QTimer m_watch;                   // 40 Hz: is it time to start the crossfade?

    bool m_xf = false;                // crossfade in progress
    MpvDeck *m_xfOut = nullptr;
    double m_xfLen = 0, m_xfInStart = 0;
    QTimer m_xfTick;

    // Off until the listener turns it on: his library sits around -9 LUFS,
    // so leveling to the -18 LUFS reference makes everything ~9 dB quieter
    // than the level he approved -- a change he should choose, not discover.
    QString m_rgMode = QStringLiteral("off");
    qreal m_rgPreamp = 0.0;
    qreal m_crossfade = 0.0;
    bool m_automix = false;
    bool m_xfAlbums = false;
    QString m_device = QStringLiteral("auto");
    QString m_deviceApplied;
    bool m_loudScan = true;
    qreal m_curGain = 0.0;
    QString m_curGainSrc = QStringLiteral("off");
    double m_fallbackGain = 0.0;      // typical library gain, for not-yet-measured files
    qint64 m_fallbackAt = 0;

    QHash<int, TrackRow> m_items;
    QVector<int> m_original, m_order;
    int m_cur = -1;
    int m_nextUid = 1;

    qreal m_volume = 0.8;
    QHash<QString, qreal> m_deviceVolume;   // output device id -> the volume it was last left at
    bool m_muted = false;
    bool m_shuffle = false;
    QString m_loop = QStringLiteral("None");
    qreal m_rate = 1.0;

    bool m_wantPlay = false;          // play once the source has loaded
    bool m_stopped = false;           // explicitly stopped / ran off the end of the queue
    qint64 m_pendingSeek = -1;        // applied once the source has loaded
    bool m_counted = false;           // this listen already written to `plays`
    // Shuffle + repeat-all: the order of the NEXT lap, fixed ahead of time so the
    // last song of this lap can join it gaplessly (and advance() uses the same one).
    mutable QVector<int> m_nextLap;
    const QVector<int> &nextLap() const;
    QString m_problem;
    void setProblem(const QString &p) { if (p != m_problem) { m_problem = p; emit problemChanged(); } }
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
