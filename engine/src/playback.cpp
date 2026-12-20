#include "playback.h"
#include "mediaengine.h"
#include "mprisserver.h"
#include "mpvdeck.h"
#include "loudness.h"

#include <QCollator>
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QSet>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QDebug>
#include <QDateTime>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <algorithm>
#include <cmath>

namespace {
const QStringList kAudioExt = {
    "mp3","flac","ogg","oga","opus","m4a","mp4","aac","wav","wma",
    "aiff","aif","ape","wv","mpc","alac","m4b","spx",
};
const char *kBusName = "org.mpris.MediaPlayer2.nyxus_media";
const char *kObjPath = "/org/mpris/MediaPlayer2";

QVariantMap rowMap(const TrackRow &r)
{
    QVariantMap m;
    m["path"] = r.path; m["title"] = r.title; m["artist"] = r.artist;
    m["album"] = r.album;
    m["genre"] = r.genre.isEmpty() ? QStringLiteral("Untagged") : r.genre;
    m["art"] = r.art; m["duration"] = r.duration; m["kept"] = r.kept;
    m["loved"] = r.loved; m["plays"] = r.plays;
    return m;
}
} // namespace

// ── QueueModel ───────────────────────────────────────────────────────
QueueModel::QueueModel(Playback *pb) : QAbstractListModel(pb), m_pb(pb) {}

int QueueModel::rowCount(const QModelIndex &) const { return m_pb->count(); }

QHash<int, QByteArray> QueueModel::roleNames() const
{
    return {{PathRole,"path"},{TitleRole,"title"},{ArtistRole,"artist"},
            {AlbumRole,"album"},{GenreRole,"genre"},{ArtRole,"art"},
            {DurationRole,"duration"},{LovedRole,"loved"},{CurrentRole,"current"},
            {PlayedRole,"played"},{UidRole,"uid"}};
}

QVariant QueueModel::data(const QModelIndex &i, int role) const
{
    const TrackRow *r = m_pb->rowAt(i.row());
    if (!r) return {};
    switch (role) {
    case PathRole: return r->path;
    case TitleRole: return r->title;
    case ArtistRole: return r->artist;
    case AlbumRole: return r->album;
    case GenreRole: return r->genre;
    case ArtRole: return r->art;
    case DurationRole: return r->duration;
    case LovedRole: return r->loved;
    case CurrentRole: return i.row() == m_pb->currentIndex();
    case PlayedRole: return i.row() < m_pb->currentIndex();
    case UidRole: return m_pb->uidAt(i.row());
    }
    return {};
}

QVariantMap QueueModel::get(int row) const
{
    const TrackRow *r = m_pb->rowAt(row);
    if (!r) return {};
    QVariantMap m = rowMap(*r);
    m["index"] = row;
    m["current"] = row == m_pb->currentIndex();
    m["inQueue"] = true;
    return m;
}

// ── Playback ─────────────────────────────────────────────────────────
Playback::Playback(QObject *parent) : QObject(parent)
{
    m_deck[0] = new MpvDeck(QStringLiteral("A"), true, this);
    m_deck[1] = new MpvDeck(QStringLiteral("B"), false, this);
    m_model = new QueueModel(this);

    for (int d = 0; d < 2; ++d) {
        MpvDeck *deck = m_deck[d];
        connect(deck, &MpvDeck::startFile, this, [this, d](qint64 e) { onStartFile(d, e); });
        connect(deck, &MpvDeck::endFile, this, [this, d](qint64 e, int r, const QString &err) { onEndFile(d, e, r, err); });
        connect(deck, &MpvDeck::pauseChanged, this, [this, d] {
            if (m_deck[d] != active()) return;
            emit stateChanged();
            scheduleSave();
        });
        connect(deck, &MpvDeck::idleChanged, this, [this, d] {
            if (m_deck[d] == active()) emit stateChanged();
        });
        connect(deck, &MpvDeck::positionChanged, this, [this, d] {
            if (m_deck[d] != active()) return;
            emit positionChanged();
            maybeCountPlay();
            updateLyricIndex();
        });
        connect(deck, &MpvDeck::durationChanged, this, [this, d] {
            if (m_deck[d] == active()) emit durationChanged();
        });
    }
    connect(m_deck[0], &MpvDeck::devicesChanged, this, [this] {
        applyDevice();          // a remembered device may have come back
        emit devicesChanged();
    });

    m_loud = new LoudnessScanner(sharedLibrary().dbPath(), this);
    connect(m_loud, &LoudnessScanner::scanned, this, &Playback::onScanned);
    connect(m_loud, &LoudnessScanner::progressChanged, this, &Playback::loudnessProgress);

    // Crossfade / automix: a light poll of the active deck near the end of a
    // song. 25 ms keeps the fade start within one audio buffer.
    m_watch.setInterval(25);
    m_watch.setTimerType(Qt::PreciseTimer);
    connect(&m_watch, &QTimer::timeout, this, &Playback::checkTransition);
    m_watch.start();
    m_xfTick.setInterval(10);
    m_xfTick.setTimerType(Qt::PreciseTimer);
    connect(&m_xfTick, &QTimer::timeout, this, &Playback::crossfadeTick);

    // Hearts can change from the grid, the remote or another view; the queue
    // and the current track must not keep showing the old state.
    connect(&sharedLibrary(), &Library::lovedChanged, this, [this](const QString &path, bool loved) {
        bool cur = false, touched = false;
        for (auto it = m_items.begin(); it != m_items.end(); ++it) {
            if (it->path != path) continue;
            it->loved = loved;
            touched = true;
            if (it.key() == m_cur) cur = true;
            const int row = int(m_order.indexOf(it.key()));
            if (row >= 0) {
                const QModelIndex ix = m_model->index(row);
                emit m_model->dataChanged(ix, ix, {QueueModel::LovedRole});
            }
        }
        if (cur) emit currentChanged();
        if (touched) emit queueChanged();
    });

    m_sleepTimer.setSingleShot(true);
    connect(&m_sleepTimer, &QTimer::timeout, this, [this] {
        m_sleepTick.stop();
        if (!playing()) { emit sleepChanged(); return; }
        // A short fade instead of a cut: falling asleep to a hard stop is
        // exactly the jolt a sleep timer is meant to avoid.
        m_fadeGain = 1.0;
        m_fade.start();
        emit sleepChanged();
    });
    m_sleepTick.setInterval(1000);
    connect(&m_sleepTick, &QTimer::timeout, this, &Playback::sleepChanged);
    m_fade.setInterval(100);
    connect(&m_fade, &QTimer::timeout, this, [this] {
        m_fadeGain -= 0.02;               // ~5 s
        if (m_fadeGain <= 0.0) {
            m_fade.stop();
            pause();
            m_fadeGain = 1.0;
        }
        applyVolume();
    });

    m_saveDebounce.setSingleShot(true);
    m_saveDebounce.setInterval(1500);
    connect(&m_saveDebounce, &QTimer::timeout, this, &Playback::saveSession);
    m_positionSave.setInterval(10000);
    connect(&m_positionSave, &QTimer::timeout, this, [this] { if (playing()) saveSession(); });
    m_positionSave.start();

    connect(QCoreApplication::instance(), &QCoreApplication::aboutToQuit, this, &Playback::saveSession);

    if (qEnvironmentVariableIsSet("NYXUS_MEDIA_NO_NOTIFY")) m_notify = false;

    restoreSession();
    applyDeckSettings();
    applyVolume();
}

Playback::~Playback()
{
    saveSession();
    m_watch.stop();
    m_xfTick.stop();
}

// ── accessors ──
const TrackRow *Playback::rowAt(int i) const
{
    if (i < 0 || i >= m_order.size()) return nullptr;
    auto it = m_items.constFind(m_order.at(i));
    return it == m_items.constEnd() ? nullptr : &it.value();
}

int Playback::uidAt(int i) const
{
    return (i < 0 || i >= m_order.size()) ? -1 : m_order.at(i);
}

QVariantMap Playback::current() const
{
    auto it = m_items.constFind(m_cur);
    if (it == m_items.constEnd()) return {};
    QVariantMap m = rowMap(*it);
    m["index"] = currentIndex();
    return m;
}

QString Playback::currentPath() const
{
    auto it = m_items.constFind(m_cur);
    return it == m_items.constEnd() ? QString() : it->path;
}

bool Playback::playing() const
{
    return loaded() && !active()->paused();
}

QString Playback::status() const
{
    if (playing()) return QStringLiteral("Playing");
    // A restored session sits on a cued track that has not started yet.
    // That is "paused" to anyone asking -- play resumes it where it was.
    // A real stop (Stop, or the queue running out) says so.
    return hasTrack() && !m_stopped ? QStringLiteral("Paused") : QStringLiteral("Stopped");
}

qint64 Playback::position() const
{
    if (!loaded() || !active()->hasFile()) return m_pendingSeek > 0 ? m_pendingSeek : 0;
    return qint64(active()->position() * 1000.0);
}

qint64 Playback::duration() const
{
    const qint64 d = loaded() ? qint64(active()->duration() * 1000.0) : 0;
    if (d > 0) return d;
    auto it = m_items.constFind(m_cur);
    return it == m_items.constEnd() ? 0 : qint64(it->duration) * 1000;
}

bool Playback::canNext() const
{
    if (!hasTrack()) return false;
    return currentIndex() < count() - 1 || m_loop != QLatin1String("None");
}

// ── settings ──
void Playback::applyVolume()
{
    // The slider is linear; loudness is not. Squaring makes the travel
    // match what the ear hears (same curve the QML player used).
    const qreal v = m_muted ? 0.0 : m_volume * m_volume * m_fadeGain;
    if (m_xf) { crossfadeTick(); return; }     // the ramp scales both decks
    active()->setAmplitude(v);
    other()->setAmplitude(0.0);
}

void Playback::setVolume(qreal v)
{
    v = std::clamp(v, 0.0, 1.0);
    if (qFuzzyCompare(1.0 + v, 1.0 + m_volume) && !m_muted) return;
    m_volume = v;
    m_muted = false;
    m_deviceVolume.insert(m_device, v);
    applyVolume();
    emit volumeChanged();
    scheduleSave();
}

void Playback::setMuted(bool m)
{
    if (m_muted == m) return;
    m_muted = m;
    applyVolume();
    emit volumeChanged();
    scheduleSave();
}

void Playback::setRate(qreal r)
{
    r = std::clamp(r, 0.5, 2.0);
    if (qFuzzyCompare(r, m_rate)) return;
    m_rate = r;
    for (MpvDeck *d : m_deck) d->setOption("speed", r);
    emit rateChanged();
    scheduleSave();
}

void Playback::setLoop(const QString &l)
{
    QString v = l;
    if (v != QLatin1String("Playlist") && v != QLatin1String("Track")) v = QStringLiteral("None");
    if (v == m_loop) return;
    m_loop = v;
    emit loopChanged();
    emit queueChanged();      // canNext depends on it
    refreshNext();
    scheduleSave();
}

void Playback::cycleLoop()
{
    if (m_loop == QLatin1String("None")) setLoop(QStringLiteral("Playlist"));
    else if (m_loop == QLatin1String("Playlist")) setLoop(QStringLiteral("Track"));
    else setLoop(QStringLiteral("None"));
}

QVector<int> Playback::shuffled(const QVector<int> &ids, int keepFirst) const
{
    // Fisher-Yates over everything except the track that stays current,
    // which goes first: so the order from here on visits every other track
    // exactly once before anything repeats.
    QVector<int> rest;
    rest.reserve(ids.size());
    for (int id : ids) if (id != keepFirst) rest << id;
    auto *rng = QRandomGenerator::global();
    for (int i = int(rest.size()) - 1; i > 0; --i) {
        const int j = int(rng->bounded(i + 1));
        std::swap(rest[i], rest[j]);
    }
    if (keepFirst >= 0 && ids.contains(keepFirst)) rest.prepend(keepFirst);
    return rest;
}

void Playback::setShuffle(bool on)
{
    if (m_shuffle == on) return;
    m_shuffle = on;
    resetModel([&] { m_order = on ? shuffled(m_original, m_cur) : m_original; });
    refreshNext();
    emit shuffleChanged();
    scheduleSave();
}

void Playback::setWindowActive(bool a)
{
    if (m_windowActive == a) return;
    m_windowActive = a;
    emit windowActiveChanged();
}

void Playback::setNotifications(bool n)
{
    if (m_notify == n) return;
    m_notify = n;
    emit notificationsChanged();
}

void Playback::resetModel(const std::function<void()> &mutate)
{
    // The mutation happens INSIDE begin/endResetModel. Changing the lists
    // first and then announcing a reset let a view ask for rows of the new
    // size while it still held the old one (DelegateModel "index out range").
    m_model->beginResetModel();
    mutate();
    m_model->endResetModel();
    emit m_model->countChanged();
    emit queueChanged();
    emit currentIndexChanged();
}

// ── transport ──
void Playback::play()
{
    m_stopped = false;
    if (!hasTrack()) {
        if (count() > 0) setCurrent(m_order.first(), true);
        return;
    }
    if (!loaded() || (!active()->hasFile() && active()->idle())) { m_wantPlay = true; loadSource(); return; }
    active()->setPaused(false);
    if (m_xf && m_xfOut) m_xfOut->setPaused(false);
    emit stateChanged();
}

void Playback::pause()
{
    m_wantPlay = false;
    active()->setPaused(true);
    // Mid-crossfade both songs hold; play resumes the fade where it was.
    if (m_xf && m_xfOut) m_xfOut->setPaused(true);
    emit stateChanged();
}

void Playback::playPause()
{
    if (playing()) pause(); else play();
}

void Playback::stop()
{
    m_wantPlay = false;
    m_stopped = true;
    finishCrossfade();
    m_pendingSeek = -1;
    m_curEntry = -1;
    m_preEntry = -1; m_preUid = -1; m_prePath.clear();
    active()->stop();
    emit stateChanged();
    emit positionChanged();
    emit seeked(0);
}

void Playback::setPosition(qint64 ms)
{
    if (!hasTrack()) return;
    const qint64 d = duration();
    ms = std::max<qint64>(0, d > 0 ? std::min(ms, d) : ms);
    // A seek ends a crossfade: the listener picked a point in THIS song.
    finishCrossfade();
    if (!loaded() || !active()->hasFile()) {
        m_pendingSeek = ms;
    } else {
        active()->seek(ms / 1000.0);
    }
    emit positionChanged();
    emit seeked(ms);
    updateLyricIndex();
}

void Playback::seekBy(qint64 deltaMs)
{
    setPosition(position() + deltaMs);
}

void Playback::next()
{
    advance(true);
}

void Playback::previous()
{
    if (!hasTrack()) return;
    // Standard: "previous" more than 3 s into a song restarts it.
    if (position() > 3000) { setPosition(0); return; }
    const int i = currentIndex();
    const bool wasPlaying = playing() || m_wantPlay;
    if (i > 0) setCurrent(m_order.at(i - 1), wasPlaying);
    else if (m_loop == QLatin1String("Playlist") && count() > 1) setCurrent(m_order.last(), wasPlaying);
    else setPosition(0);
}

void Playback::advance(bool userInitiated)
{
    if (!hasTrack()) { if (count() > 0) setCurrent(m_order.first(), true); return; }
    Q_UNUSED(userInitiated);
    // Skipping always lands on a playing track -- from the phone or a media
    // key, "next" while paused that stays silent reads as broken.
    const int i = currentIndex();
    if (i + 1 < count()) { setCurrent(m_order.at(i + 1), true); return; }
    // End of the queue.
    if (m_loop == QLatin1String("Playlist") || m_loop == QLatin1String("Track")) {
        if (m_shuffle && count() > 1 && m_loop == QLatin1String("Playlist")) {
            // A new lap gets a new order (already chosen by nextLap(), so a
            // preloaded join and a manual skip agree).
            const QVector<int> o = nextLap();
            resetModel([&] { m_order = o; });
            m_nextLap.clear();
        }
        setCurrent(m_order.first(), true);
        return;
    }
    // Repeat off: the queue is done. Stay on the last track, rewound.
    stop();
}

void Playback::onEndOfMedia()
{
    if (!m_counted && hasTrack()) {
        m_counted = true;
        sharedLibrary().recordPlay(currentPath());
    }
    if (m_sleepEndOfTrack) {
        // "Stop after this track": land on the next one, ready but silent,
        // so pressing play in the morning carries on.
        m_sleepEndOfTrack = false;
        emit sleepChanged();
        const int i = currentIndex();
        if (i + 1 < count()) setCurrent(m_order.at(i + 1), false);
        else stop();
        return;
    }
    if (m_loop == QLatin1String("Track")) {
        setCurrent(m_cur, true);
        emit seeked(0);
        return;
    }
    advance(false);
}

void Playback::setCurrent(int uid, bool autoplay, qint64 startMs)
{
    if (!m_items.contains(uid)) return;
    const int oldRow = currentIndex();
    m_cur = uid;
    m_counted = false;
    m_stopped = false;
    m_pendingSeek = startMs > 0 ? startMs : -1;
    m_wantPlay = autoplay;
    if (autoplay) {
        loadSource();
    } else {
        // Cued, not loaded: nothing opens the sound device until play. A
        // restored session or "stop after this track" waits here silently.
        finishCrossfade();
        if (loaded() || active()->hasFile()) active()->stop();
        m_curEntry = -1;
        m_preEntry = -1; m_preUid = -1; m_prePath.clear();
        emit stateChanged();
        emit durationChanged();
        emit positionChanged();
    }
    const int newRow = currentIndex();
    // current/played roles move with the cursor.
    if (count() > 0 && newRow >= 0) {
        const int a = oldRow < 0 ? 0 : std::min(oldRow, newRow);
        const int b = std::min(count() - 1, std::max(oldRow, newRow));
        emit m_model->dataChanged(m_model->index(a), m_model->index(b),
                                  {QueueModel::CurrentRole, QueueModel::PlayedRole});
    }
    emit currentIndexChanged();
    emit currentChanged();
    emit queueChanged();
    loadLyrics();
    if (autoplay) {
        emit trackStarted(currentPath());
        notifyTrack();
    }
    m_loud->prioritize({currentPath(), pathOf(followingUid())});
    scheduleSave();
}

void Playback::loadSource()
{
    finishCrossfade();
    const QString p = currentPath();
    m_preEntry = -1; m_preUid = -1; m_prePath.clear();
    if (p.isEmpty()) { active()->stop(); m_curEntry = -1; return; }
    double gain = 0; QString src;
    QVariantMap opts = fileOptions(p, &gain, &src);
    if (m_pendingSeek > 0) opts.insert(QStringLiteral("start"), QString::number(m_pendingSeek / 1000.0, 'f', 3));
    const qint64 at = m_pendingSeek > 0 ? m_pendingSeek : 0;
    m_pendingSeek = -1;
    const bool paused = !m_wantPlay;
    m_wantPlay = false;
    applyVolume();
    m_curEntry = active()->load(p, paused, opts);
    if (m_curEntry <= 0) {
        // mpv refused outright (no engine): behave like an unplayable file.
        m_curEntry = -1;
        qWarning() << "Playback: cannot play" << p;
        return;
    }
    setCurrentGain(gain, src);
    emit durationChanged();
    emit stateChanged();
    emit seeked(at);
    refreshNext();
}

void Playback::maybeCountPlay()
{
    // A listen counts once half the song (or four minutes) has actually
    // played -- the usual scrobbling rule, so skipping through a playlist
    // does not fill "most played" with songs that were never heard.
    if (m_counted || !hasTrack() || !playing()) return;
    const qint64 d = duration();
    if (d <= 0) return;
    const qint64 need = std::min<qint64>(d / 2, 240000);
    if (position() >= need) {
        m_counted = true;
        sharedLibrary().recordPlay(currentPath());
    }
}

// ── queue editing ──
int Playback::addItem(const TrackRow &r)
{
    const int id = m_nextUid++;
    m_items.insert(id, r);
    return id;
}

void Playback::playPaths(const QStringList &paths, int start)
{
    const QVector<TrackRow> rows = sharedLibrary().rowsForPaths(paths);
    // rowsForPaths drops unreadable files, so map the start by position
    // among the survivors that share the requested path.
    const QString startPath = (start >= 0 && start < paths.size()) ? paths.at(start) : QString();
    int startOccurrence = 0;
    for (int i = 0; i < start && i < paths.size(); ++i) if (paths.at(i) == startPath) ++startOccurrence;
    int startUid = -1;
    resetModel([&] {
        m_items.clear();
        m_original.clear();
        int seen = 0;
        for (const TrackRow &r : rows) {
            const int id = addItem(r);
            m_original << id;
            if (startUid < 0 && r.path == startPath) {
                if (seen == startOccurrence) startUid = id;
                ++seen;
            }
        }
        if (startUid < 0 && !m_original.isEmpty()) startUid = m_original.first();
        m_order = m_shuffle ? shuffled(m_original, startUid) : m_original;
        m_cur = -1;
    });
    if (startUid >= 0) setCurrent(startUid, true);
    else { stop(); loadLyrics(); emit currentChanged(); }
    scheduleSave();
}

void Playback::playPathsShuffled(const QStringList &paths)
{
    if (paths.isEmpty()) return;
    const bool was = m_shuffle;
    m_shuffle = true;
    playPaths(paths, int(QRandomGenerator::global()->bounded(int(paths.size()))));
    if (!was) emit shuffleChanged();
}

void Playback::playScope(const QString &scope, const QString &value, bool shuffledPlay)
{
    const QStringList paths = scopePaths(scope == QLatin1String("all") ? QString() : scope, value);
    if (paths.isEmpty()) return;
    if (shuffledPlay) { playPathsShuffled(paths); return; }
    // An explicit in-order play means in order.
    if (m_shuffle) { m_shuffle = false; emit shuffleChanged(); }
    playPaths(paths, 0);
}

void Playback::enqueue(const QStringList &paths, bool playNext)
{
    const QVector<TrackRow> rows = sharedLibrary().rowsForPaths(paths);
    if (rows.isEmpty()) return;
    const bool wasEmpty = !hasTrack();
    QVector<int> ids;
    for (const TrackRow &r : rows) ids << addItem(r);

    if (playNext && hasTrack()) {
        // Right after the current track in play order, and right after it
        // in the unshuffled order too, so turning shuffle off keeps it next.
        const int at = currentIndex() + 1;
        const int oat = int(m_original.indexOf(m_cur)) + 1;
        m_model->beginInsertRows({}, at, at + int(ids.size()) - 1);
        for (int k = 0; k < ids.size(); ++k) {
            m_order.insert(at + k, ids.at(k));
            if (m_shuffle) m_original.insert(oat + k, ids.at(k));
        }
        if (!m_shuffle) m_original = m_order;
        m_model->endInsertRows();
    } else {
        const int at = count();
        m_model->beginInsertRows({}, at, at + int(ids.size()) - 1);
        m_order += ids;
        m_original += ids;
        if (!m_shuffle) m_original = m_order;
        m_model->endInsertRows();
    }
    emit m_model->countChanged();
    emit queueChanged();
    emit currentIndexChanged();
    // Adding to an empty queue cues the first song without blasting it.
    if (wasEmpty) setCurrent(ids.first(), false);
    else refreshNext();
    scheduleSave();
}

void Playback::playIndex(int i)
{
    if (i < 0 || i >= count()) return;
    setCurrent(m_order.at(i), true);
}

void Playback::removeAt(int i)
{
    if (i < 0 || i >= count()) return;
    const int uid = m_order.at(i);
    const bool wasCurrent = uid == m_cur;
    const bool wasPlaying = playing() || m_wantPlay;
    m_model->beginRemoveRows({}, i, i);
    m_order.removeAt(i);
    m_original.removeAll(uid);
    m_items.remove(uid);
    m_model->endRemoveRows();
    emit m_model->countChanged();
    if (wasCurrent) {
        m_cur = -1;
        if (i < count()) setCurrent(m_order.at(i), wasPlaying);
        else if (count() > 0 && m_loop != QLatin1String("None")) setCurrent(m_order.first(), wasPlaying);
        else if (count() > 0) setCurrent(m_order.last(), false);
        else {
            stop();
            loadLyrics();
            emit currentChanged();
        }
    } else if (i < currentIndex() + 1) {
        // Rows above the cursor shifted it up.
        const int c = currentIndex();
        if (c >= 0) emit m_model->dataChanged(m_model->index(0), m_model->index(c),
                                              {QueueModel::CurrentRole, QueueModel::PlayedRole});
    }
    emit queueChanged();
    emit currentIndexChanged();
    refreshNext();
    scheduleSave();
}

void Playback::moveItem(int from, int to)
{
    if (from < 0 || from >= count() || to < 0 || to >= count() || from == to) return;
    // Qt's move API wants the destination as "insert before" in the OLD
    // numbering, hence the +1 when moving down.
    m_model->beginMoveRows({}, from, from, {}, to > from ? to + 1 : to);
    m_order.move(from, to);
    if (!m_shuffle) m_original = m_order;
    m_model->endMoveRows();
    const int a = std::min(from, to), b = std::max(from, to);
    emit m_model->dataChanged(m_model->index(a), m_model->index(b),
                              {QueueModel::CurrentRole, QueueModel::PlayedRole});
    emit queueChanged();
    emit currentIndexChanged();
    refreshNext();
    scheduleSave();
}

QStringList Playback::queuePaths() const
{
    QStringList out;
    out.reserve(m_order.size());
    for (int id : m_order) out << m_items.value(id).path;
    return out;
}

void Playback::clearQueue()
{
    // The playing song stays: clearing the queue is not "stop the music".
    // With nothing loaded, everything goes.
    QHash<int, TrackRow> keep;
    if (hasTrack()) keep.insert(m_cur, m_items.value(m_cur));
    resetModel([&] {
        m_items = keep;
        m_original.clear();
        if (!keep.isEmpty()) m_original << m_cur;
        m_order = m_original;
    });
    emit currentChanged();
    refreshNext();
    scheduleSave();
}

QStringList Playback::expandPaths(const QStringList &in) const
{
    QStringList out;
    QCollator coll;
    coll.setNumericMode(true);
    coll.setCaseSensitivity(Qt::CaseInsensitive);
    for (QString p : in) {
        if (p.startsWith(QLatin1String("file:"))) p = QUrl(p).toLocalFile();
        if (p.isEmpty()) continue;
        const QFileInfo fi(p);
        if (fi.isDir()) {
            QStringList files;
            QDirIterator it(fi.absoluteFilePath(), QDir::Files | QDir::NoDotAndDotDot,
                            QDirIterator::Subdirectories | QDirIterator::FollowSymlinks);
            while (it.hasNext()) {
                const QString f = it.next();
                if (kAudioExt.contains(QFileInfo(f).suffix().toLower())) files << f;
            }
            std::sort(files.begin(), files.end(),
                      [&coll](const QString &a, const QString &b) { return coll.compare(a, b) < 0; });
            out += files;
        } else if (fi.isFile()) {
            const QString suf = fi.suffix().toLower();
            if (suf == QLatin1String("m3u") || suf == QLatin1String("m3u8"))
                out += MediaEngine::readM3u(fi.absoluteFilePath());
            else
                out << fi.absoluteFilePath();
        }
    }
    return out;
}

void Playback::openPaths(const QStringList &pathsOrUrls)
{
    const QStringList files = expandPaths(pathsOrUrls);
    if (files.isEmpty()) return;
    playPaths(files, 0);
}

void Playback::openUrls(const QList<QUrl> &urls)
{
    QStringList ps;
    for (const QUrl &u : urls) if (u.isLocalFile()) ps << u.toLocalFile();
    openPaths(ps);
}

void Playback::playNow(const QString &pathOrUrl)
{
    const QStringList files = expandPaths({pathOrUrl});
    if (files.isEmpty()) return;
    if (!hasTrack()) { playPaths(files, 0); return; }
    enqueue(files, true);
    playIndex(currentIndex() + 1);
}

// ── loved ──
QString Playback::lovePath(const QString &path) const
{
    return path.isEmpty() ? currentPath() : path;
}

bool Playback::toggleLoved(const QString &path)
{
    const QString p = lovePath(path);
    if (p.isEmpty()) return false;
    Library &lib = sharedLibrary();
    return lib.setLoved(p, !lib.isLoved(p));
}

bool Playback::isLoved(const QString &path)
{
    return sharedLibrary().isLoved(lovePath(path));
}

// ── sleep ──
void Playback::setSleepTimer(int minutes)
{
    m_fade.stop();
    if (m_fadeGain != 1.0) { m_fadeGain = 1.0; applyVolume(); }
    m_sleepTimer.stop();
    m_sleepTick.stop();
    m_sleepEndOfTrack = false;
    if (minutes > 0) {
        m_sleepTimer.start(minutes * 60 * 1000);
        m_sleepTick.start();
    } else if (minutes < 0) {
        m_sleepEndOfTrack = true;
        m_sleepTick.start();      // remaining follows the song
    }
    refreshNext();                // "stop after this track" must not run on
    emit sleepChanged();
}

int Playback::sleepRemaining() const
{
    if (m_sleepTimer.isActive()) return (m_sleepTimer.remainingTime() + 500) / 1000;
    if (m_sleepEndOfTrack && hasTrack()) {
        const qint64 left = duration() - position();
        return left > 0 ? int((left + 999) / 1000) : 0;
    }
    return 0;
}

// ── lyrics ──
void Playback::loadLyrics()
{
    // Sidecar .lrc next to the audio file (same base name). Synced lines
    // ([mm:ss.xx]) drive the highlight; a file without stamps shows as text.
    m_lyrics.clear();
    m_lyricTimes.clear();
    m_lyricsSynced = false;
    const int oldIdx = m_lyricIndex;
    m_lyricIndex = -1;
    const QString p = currentPath();
    if (!p.isEmpty()) {
        const QFileInfo fi(p);
        QString lrc;
        for (const QString &ext : {QStringLiteral("lrc"), QStringLiteral("LRC")}) {
            const QString c = fi.absolutePath() + QLatin1Char('/') + fi.completeBaseName() + QLatin1Char('.') + ext;
            if (QFile::exists(c)) { lrc = c; break; }
        }
        QFile f(lrc);
        if (!lrc.isEmpty() && f.size() < 512 * 1024 && f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            static const QRegularExpression stamp(QStringLiteral("\\[(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]"));
            static const QRegularExpression offsetRe(QStringLiteral("^\\[offset:\\s*([+-]?\\d+)\\]"),
                                                     QRegularExpression::CaseInsensitiveOption);
            static const QRegularExpression tagRe(QStringLiteral("^\\[[a-zA-Z]+:.*\\]$"));
            qint64 offset = 0;
            QVector<QPair<qint64, QString>> timed;
            QStringList plain;
            const QStringList lines = QString::fromUtf8(f.readAll()).split(QLatin1Char('\n'));
            for (QString line : lines) {
                line = line.trimmed();
                if (line.isEmpty()) continue;
                const auto om = offsetRe.match(line);
                if (om.hasMatch()) { offset = om.captured(1).toLongLong(); continue; }
                QVector<qint64> times;
                int pos = 0;
                auto m = stamp.match(line, pos);
                while (m.hasMatch() && m.capturedStart() == pos) {
                    const qint64 mm = m.captured(1).toLongLong();
                    const qint64 ss = m.captured(2).toLongLong();
                    QString frac = m.captured(3);
                    qint64 ms = 0;
                    if (!frac.isEmpty()) {
                        while (frac.size() < 3) frac += QLatin1Char('0');
                        ms = frac.left(3).toLongLong();
                    }
                    times << (mm * 60 + ss) * 1000 + ms;
                    pos = int(m.capturedEnd());
                    m = stamp.match(line, pos);
                }
                const QString text = line.mid(pos).trimmed();
                if (!times.isEmpty()) {
                    for (qint64 t : times) timed.append({t, text});
                } else if (!tagRe.match(line).hasMatch()) {
                    plain << line;
                }
            }
            if (!timed.isEmpty()) {
                std::stable_sort(timed.begin(), timed.end(),
                                 [](const auto &a, const auto &b) { return a.first < b.first; });
                m_lyricsSynced = true;
                for (const auto &t : timed) {
                    // LRC offset: positive means lyrics come EARLIER.
                    const qint64 at = std::max<qint64>(0, t.first - offset);
                    m_lyricTimes << at;
                    m_lyrics << QVariantMap{{"time", at}, {"text", t.second}};
                }
            } else {
                for (const QString &l : plain) m_lyrics << QVariantMap{{"time", -1}, {"text", l}};
            }
        }
    }
    emit lyricsChanged();
    updateLyricIndex();
    if (oldIdx != m_lyricIndex) emit lyricIndexChanged();
}

void Playback::updateLyricIndex()
{
    if (!m_lyricsSynced) return;
    const qint64 pos = position();
    const auto it = std::upper_bound(m_lyricTimes.cbegin(), m_lyricTimes.cend(), pos);
    const int idx = int(it - m_lyricTimes.cbegin()) - 1;
    if (idx != m_lyricIndex) { m_lyricIndex = idx; emit lyricIndexChanged(); }
}

// ── desktop notification ──
void Playback::notifyTrack()
{
    if (!m_notify || m_windowActive || m_restoring || !hasTrack()) return;
    const TrackRow r = m_items.value(m_cur);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.Notifications"),
        QStringLiteral("/org/freedesktop/Notifications"),
        QStringLiteral("org.freedesktop.Notifications"),
        QStringLiteral("Notify"));
    QString body = r.artist;
    if (!r.album.isEmpty()) body += (body.isEmpty() ? QString() : QStringLiteral(" — ")) + r.album;
    QVariantMap hints;
    hints.insert(QStringLiteral("desktop-entry"), QStringLiteral("nyxus-media"));
    hints.insert(QStringLiteral("category"), QStringLiteral("x-gnome.music"));
    hints.insert(QStringLiteral("transient"), true);
    if (!r.art.isEmpty()) hints.insert(QStringLiteral("image-path"), QUrl::fromLocalFile(r.art).toString());
    msg << QStringLiteral("Nyxus Media") << m_notifyId
        << (r.art.isEmpty() ? QStringLiteral("audio-x-generic") : r.art)
        << r.title << body.toHtmlEscaped() << QStringList() << hints << int(5000);
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        QDBusPendingReply<uint> rep = *call;
        // One notification that updates in place, not a stack of them.
        if (rep.isValid()) m_notifyId = rep.value();
        call->deleteLater();
    });
}

// ── D-Bus ──
bool Playback::publishRemote()
{
    if (m_published) return true;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) { qWarning() << "Playback: no session bus, remote disabled"; return false; }
    m_dbusHost = new QObject(this);
    new MprisRootAdaptor(this, m_dbusHost);
    new MprisPlayerAdaptor(this, m_dbusHost);
    new NyxusRemoteAdaptor(this, m_dbusHost);
    if (!bus.registerObject(QLatin1String(kObjPath), m_dbusHost, QDBusConnection::ExportAdaptors)) {
        qWarning() << "Playback: could not export" << kObjPath;
        return false;
    }
    if (!bus.registerService(QLatin1String(kBusName))) {
        qWarning() << "Playback: bus name taken:" << kBusName << bus.lastError().message();
        return false;
    }
    m_published = true;
    emit remotePublishedChanged();
    return true;
}

QString Playback::queueJson() const
{
    QJsonArray items;
    for (int i = 0; i < m_order.size(); ++i) {
        const TrackRow *r = rowAt(i);
        if (!r) continue;
        items.append(QJsonObject{
            {"path", r->path}, {"title", r->title}, {"artist", r->artist},
            {"album", r->album}, {"duration", r->duration}, {"loved", r->loved}});
    }
    QJsonObject o{{"index", currentIndex()}, {"shuffle", m_shuffle},
                  {"loop", m_loop}, {"items", items}};
    return QString::fromUtf8(QJsonDocument(o).toJson(QJsonDocument::Compact));
}

// ── session ──
QString Playback::sessionPath() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation)
           + QStringLiteral("/nyxus/media-session.json");
}

void Playback::scheduleSave()
{
    if (m_restoring) return;
    m_saveDebounce.start();
}

void Playback::saveSession()
{
    if (m_restoring) return;
    m_saveDebounce.stop();
    QJsonArray paths, order;
    QHash<int, int> pos;
    for (int i = 0; i < m_original.size(); ++i) {
        pos.insert(m_original.at(i), i);
        paths.append(m_items.value(m_original.at(i)).path);
    }
    if (m_shuffle)
        for (int id : m_order) order.append(pos.value(id, -1));
    QJsonObject o{
        {"version", 1},
        {"paths", paths},
        {"order", order},
        {"current", hasTrack() ? pos.value(m_cur, -1) : -1},
        {"position", double(hasTrack() ? position() : 0)},
        {"shuffle", m_shuffle},
        {"loop", m_loop},
        {"volume", m_volume},
        {"deviceVolumes", [this] { QJsonObject d; for (auto it = m_deviceVolume.cbegin(); it != m_deviceVolume.cend(); ++it) d.insert(it.key(), it.value()); return d; }()},
        {"muted", m_muted},
        {"rate", m_rate},
        {"notifications", m_notify},
        {"replayGain", m_rgMode},
        {"replayGainPreamp", m_rgPreamp},
        {"crossfade", m_crossfade},
        {"automix", m_automix},
        {"crossfadeAlbums", m_xfAlbums},
        {"outputDevice", m_device},
        {"loudnessScan", m_loudScan},
    };
    const QString path = sessionPath();
    QDir().mkpath(QFileInfo(path).absolutePath());
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly)) return;
    f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
    f.commit();
}

void Playback::restoreSession()
{
    QFile f(sessionPath());
    if (!f.open(QIODevice::ReadOnly)) return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    if (o.isEmpty()) return;
    m_restoring = true;
    m_volume = std::clamp(o.value("volume").toDouble(0.8), 0.0, 1.0);
    {
        const QJsonObject dv = o.value("deviceVolumes").toObject();
        for (auto it = dv.begin(); it != dv.end(); ++it) m_deviceVolume.insert(it.key(), std::clamp(it.value().toDouble(m_volume), 0.0, 1.0));
    }
    m_muted = o.value("muted").toBool(false);
    m_rate = std::clamp(o.value("rate").toDouble(1.0), 0.5, 2.0);
    m_loop = o.value("loop").toString("None");
    if (m_loop != QLatin1String("Playlist") && m_loop != QLatin1String("Track")) m_loop = QStringLiteral("None");
    m_shuffle = o.value("shuffle").toBool(false);
    if (!qEnvironmentVariableIsSet("NYXUS_MEDIA_NO_NOTIFY"))
        m_notify = o.value("notifications").toBool(true);
    m_rgMode = o.value("replayGain").toString(m_rgMode);
    if (m_rgMode != QLatin1String("track") && m_rgMode != QLatin1String("album")) m_rgMode = QStringLiteral("off");
    m_rgPreamp = std::clamp(o.value("replayGainPreamp").toDouble(0.0), -15.0, 15.0);
    m_crossfade = std::clamp(o.value("crossfade").toDouble(0.0), 0.0, 12.0);
    m_automix = o.value("automix").toBool(false);
    m_xfAlbums = o.value("crossfadeAlbums").toBool(false);
    m_device = o.value("outputDevice").toString(QStringLiteral("auto"));
    if (m_device.isEmpty()) m_device = QStringLiteral("auto");
    m_loudScan = o.value("loudnessScan").toBool(true);
    if (m_loud) m_loud->setBackground(m_loudScan && !qEnvironmentVariableIsSet("NYXUS_MEDIA_NO_LOUDNESS_SCAN"));

    QStringList paths;
    for (const auto &v : o.value("paths").toArray()) paths << v.toString();
    QStringList unique = paths;
    unique.removeDuplicates();
    QHash<QString, TrackRow> rows;
    for (const TrackRow &r : sharedLibrary().rowsForPaths(unique)) rows.insert(r.path, r);

    QVector<int> idAt(paths.size(), -1);
    for (int i = 0; i < paths.size(); ++i) {
        auto it = rows.constFind(paths.at(i));
        if (it == rows.constEnd()) continue;      // file gone since last time
        idAt[i] = addItem(*it);
        m_original << idAt[i];
    }
    if (m_shuffle) {
        for (const auto &v : o.value("order").toArray()) {
            const int i = v.toInt(-1);
            if (i >= 0 && i < idAt.size() && idAt[i] >= 0 && !m_order.contains(idAt[i])) m_order << idAt[i];
        }
        // Anything the saved order missed goes at the end rather than vanishing.
        for (int id : std::as_const(m_original)) if (!m_order.contains(id)) m_order << id;
    } else {
        m_order = m_original;
    }
    const int ci = o.value("current").toInt(-1);
    int cur = (ci >= 0 && ci < idAt.size()) ? idAt[ci] : -1;
    if (cur < 0 && !m_order.isEmpty()) cur = m_order.first();
    for (MpvDeck *d : m_deck) d->setOption("speed", m_rate);
    if (cur >= 0) {
        // Cued, not playing: reopening the app must never start sound by itself.
        setCurrent(cur, false, qint64(o.value("position").toDouble(0)));
    }
    m_restoring = false;
}

// ══ Sound engine v2 ═══════════════════════════════════════════════════
QString Playback::engine() const
{
    return m_deck[0] && m_deck[0]->ok() ? QStringLiteral("mpv") : QStringLiteral("none");
}

QString Playback::pathOf(int uid) const
{
    auto it = m_items.constFind(uid);
    return it == m_items.constEnd() ? QString() : it->path;
}

const QVector<int> &Playback::nextLap() const
{
    // Valid while it still holds exactly the queue's songs and does not open on the song now playing.
    bool ok = m_nextLap.size() == m_original.size() && !m_nextLap.isEmpty() && m_nextLap.first() != m_cur;
    if (ok) ok = QSet<int>(m_nextLap.cbegin(), m_nextLap.cend()) == QSet<int>(m_original.cbegin(), m_original.cend());
    if (!ok) {
        QVector<int> o = shuffled(m_original, -1);
        if (o.size() > 1 && o.first() == m_cur)
            std::swap(o[0], o[1 + int(QRandomGenerator::global()->bounded(int(o.size()) - 1))]);
        m_nextLap = o;
    }
    return m_nextLap;
}

int Playback::followingUid() const
{
    // What plays when this song ends by itself -- the same rules advance()
    // follows. A shuffled lap wrap is left to advance(), which reshuffles.
    if (!hasTrack() || m_sleepEndOfTrack) return -1;
    if (m_loop == QLatin1String("Track")) return m_cur;
    const int i = currentIndex();
    if (i + 1 < count()) return m_order.at(i + 1);
    if (m_loop == QLatin1String("Playlist") && count() > 0) {
        if (!m_shuffle) return m_order.first();
        if (count() > 1) return nextLap().first();
    }
    return -1;
}

bool Playback::gaplessBetween(int a, int b) const
{
    if (a == b) return true;                                   // repeat one: a seamless loop
    if (m_crossfade <= 0.0 && !m_automix) return true;
    if (!m_xfAlbums) {
        // Songs of one album run into each other (live sets, DJ mixes,
        // concept albums): those stay gapless even with crossfade on.
        const TrackRow x = m_items.value(a), y = m_items.value(b);
        const QString al = x.album.trimmed();
        if (!al.isEmpty() && al.compare(QLatin1String("Unknown album"), Qt::CaseInsensitive) != 0
            && al.compare(y.album.trimmed(), Qt::CaseInsensitive) == 0
            && x.artist.compare(y.artist, Qt::CaseInsensitive) == 0)
            return true;
    }
    return false;
}

double Playback::fallbackGain()
{
    // Typical gain of the measured library, used for a song the scan has
    // not reached yet: closer to right than 0 dB, so when its own figure
    // arrives the level barely moves.
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    if (now - m_fallbackAt < 60) return m_fallbackGain;
    m_fallbackAt = now;
    QSqlDatabase &db = sharedLibrary().db();
    if (!db.isOpen()) return m_fallbackGain;
    QSqlQuery q(db);
    if (q.exec("SELECT lufs FROM loudness WHERE ok = 1 ORDER BY lufs "
               "LIMIT 1 OFFSET (SELECT COUNT(*) FROM loudness WHERE ok = 1) / 2") && q.next())
        m_fallbackGain = std::min(0.0, LoudnessScanner::kReference - q.value(0).toDouble());
    return m_fallbackGain;
}

QVariantMap Playback::fileOptions(const QString &path, double *gainOut, QString *srcOut)
{
    QVariantMap o;
    double g = 0;
    QString src = QStringLiteral("off");
    if (m_rgMode != QLatin1String("off") && !path.isEmpty()) {
        const LoudnessInfo li = m_loud->info(path);
        if (li.valid && li.hasTags) {
            src = QStringLiteral("tags");         // mpv applies the file's own tags (+ preamp)
        } else {
            if (li.valid) {
                const bool alb = m_rgMode == QLatin1String("album") && li.album;
                g = LoudnessScanner::kReference - (alb ? li.albumLufs : li.lufs) + m_rgPreamp;
                // Never push the loudest sample past full scale.
                g = std::min(g, -(alb ? li.albumPeakDb : li.peakDb));
                src = alb ? QStringLiteral("album") : QStringLiteral("track");
            } else {
                g = std::min(0.0, fallbackGain() + m_rgPreamp);
                src = QStringLiteral("estimate");
            }
            g = std::clamp(g, -60.0, 24.0);
            o.insert(QStringLiteral("replaygain-fallback"), QString::number(g, 'f', 2));
        }
    }
    if (gainOut) *gainOut = g;
    if (srcOut) *srcOut = src;
    return o;
}

void Playback::setCurrentGain(double db, const QString &src)
{
    if (qFuzzyCompare(1000.0 + db, 1000.0 + m_curGain) && src == m_curGainSrc) return;
    m_curGain = db;
    m_curGainSrc = src;
    emit gainChanged();
}

void Playback::adoptCurrent(int uid, qint64 entry)
{
    // The engine moved on by itself (gapless join or crossfade): make that
    // song current without reloading anything.
    const int oldRow = currentIndex();
    m_cur = uid;
    m_curEntry = entry;
    m_counted = false;
    m_stopped = false;
    m_pendingSeek = -1;
    m_wantPlay = false;
    const int newRow = currentIndex();
    if (count() > 0 && newRow >= 0) {
        const int a = oldRow < 0 ? 0 : std::min(oldRow, newRow);
        const int b = std::min(count() - 1, std::max(oldRow, newRow));
        emit m_model->dataChanged(m_model->index(a), m_model->index(b),
                                  {QueueModel::CurrentRole, QueueModel::PlayedRole});
    }
    double g = 0; QString src;
    fileOptions(currentPath(), &g, &src);
    setCurrentGain(g, src);
    emit currentIndexChanged();
    emit currentChanged();
    emit queueChanged();
    emit durationChanged();
    emit positionChanged();
    emit stateChanged();
    emit seeked(qint64(active()->position() * 1000.0));
    loadLyrics();
    emit trackStarted(currentPath());
    notifyTrack();
    refreshNext();
    scheduleSave();
}

void Playback::refreshNext()
{
    if (!m_deck[0]) return;
    const int want = followingUid();
    const bool gap = want >= 0 && gaplessBetween(m_cur, want);
    const int wantPre = gap ? want : -1;
    const QString wantPath = pathOf(wantPre);
    if (m_preEntry > 0 && (wantPre != m_preUid || wantPath != m_prePath)) {
        active()->removeEntry(m_preEntry);
        m_preEntry = -1; m_preUid = -1; m_prePath.clear();
    }
    if (wantPre >= 0 && m_preEntry < 0 && loaded()) {
        const qint64 e = active()->append(wantPath, fileOptions(wantPath));
        if (e > 0) { m_preEntry = e; m_preUid = wantPre; m_prePath = wantPath; }
    }
    m_fadeUid = gap ? -1 : want;
    if (hasTrack() && m_loud) m_loud->prioritize({currentPath(), pathOf(want)});
}

void Playback::checkTransition()
{
    static const bool dbg = qEnvironmentVariableIsSet("NYXUS_MEDIA_DEBUG_XF");
    if (dbg) {
        static int n = 0;
        if (++n % 40 == 0)
            qWarning() << "xf-check fadeUid" << m_fadeUid << "playing" << playing() << "xf" << m_xf
                    << "crossfade" << m_crossfade << "dur" << active()->duration() << "pos" << active()->positionNow()
                    << "hasFile" << active()->hasFile() << "preEntry" << m_preEntry << "cur" << m_cur;
    }
    if (m_xf || m_fadeUid < 0 || !playing() || !m_items.contains(m_fadeUid)) return;
    if (m_crossfade <= 0.0 && !m_automix) return;
    MpvDeck *d = active();
    const double dur = d->duration();
    if (dur <= 0 || !d->hasFile()) return;
    const double pos = d->positionNow();
    // Where this song's music ends: the file's end, or with automix the
    // start of its silent tail.
    double end = dur;
    const LoudnessInfo cur = m_loud->info(currentPath());
    if (m_automix && cur.valid && cur.tailStart > 0 && cur.tailStart < dur - 0.2) end = cur.tailStart;
    // Where the next one's music begins (automix skips a silent lead-in).
    double inStart = 0;
    const QString nextPath = pathOf(m_fadeUid);
    if (m_automix) {
        const LoudnessInfo nx = m_loud->info(nextPath);
        if (nx.valid) inStart = nx.leadEnd;
    }
    const double nextDur = m_items.value(m_fadeUid).duration;
    double len = std::min<double>(m_crossfade, end * 0.5);
    if (nextDur > 0) len = std::min(len, std::max(0.0, (nextDur - inStart) * 0.5));
    if (pos < end - len - 0.005) return;
    beginCrossfade(m_fadeUid, len, inStart);
}

void Playback::beginCrossfade(int uid, double len, double inStart)
{
    MpvDeck *out = active();
    MpvDeck *in = other();
    if (!m_counted && hasTrack()) { m_counted = true; sharedLibrary().recordPlay(currentPath()); }
    if (m_preEntry > 0) { out->removeEntry(m_preEntry); m_preEntry = -1; m_preUid = -1; m_prePath.clear(); }
    const QString path = pathOf(uid);
    QVariantMap opts = fileOptions(path);
    if (inStart > 0.01) opts.insert(QStringLiteral("start"), QString::number(inStart, 'f', 3));
    in->setAmplitude(0.0);
    in->setOption("speed", m_rate);
    const qint64 e = in->load(path, false, opts);
    m_fadeUid = -1;
    if (e <= 0) return;           // the plain end-of-file advance takes over
    m_xfOut = out;
    m_xfLen = len;
    m_xfInStart = inStart;
    m_xf = len > 0.0;
    m_active = 1 - m_active;
    if (!m_xf) {
        // Automix without overlap: cut at the end of the music, straight
        // into the next song's first note.
        out->stop();
        m_xfOut = nullptr;
        applyVolume();
    } else {
        emit crossfadingChanged();
        crossfadeTick();
        m_xfTick.start();
    }
    adoptCurrent(uid, e);
}

void Playback::crossfadeTick()
{
    if (!m_xf) return;
    const double base = m_muted ? 0.0 : m_volume * m_volume * m_fadeGain;
    MpvDeck *in = active();
    double t = 0;
    if (in->hasFile()) t = (in->positionNow() - m_xfInStart) / m_xfLen;
    t = std::clamp(t, 0.0, 1.0);
    // Equal power: sin^2 + cos^2 = 1, so two unrelated songs keep a steady
    // loudness through the blend instead of dipping in the middle.
    in->setAmplitude(base * std::sin(t * M_PI_2));
    if (m_xfOut) m_xfOut->setAmplitude(base * std::cos(t * M_PI_2));
    if (t >= 1.0) finishCrossfade();
}

void Playback::finishCrossfade()
{
    if (!m_xf) return;
    m_xfTick.stop();
    m_xf = false;
    if (m_xfOut) m_xfOut->stop();
    m_xfOut = nullptr;
    applyVolume();
    emit crossfadingChanged();
}

void Playback::onStartFile(int d, qint64 entry)
{
    if (m_deck[d] != active()) return;
    if (entry == m_curEntry) {
        // A song that starts right after a failed one leaves the notice up (the banner times out itself).
        if (m_errorRun == 0) setProblem(QString());
        m_errorRun = 0; emit stateChanged(); return;
    }
    if (entry != m_preEntry) return;
    // Gapless join: mpv is already playing the next entry.
    const qint64 old = m_curEntry;
    const int uid = m_preUid;
    m_preEntry = -1; m_preUid = -1; m_prePath.clear();
    if (!m_items.contains(uid)) {
        // Removed from the queue in the instant mpv reached it.
        m_curEntry = entry;
        advance(false);
        return;
    }
    // Joining the next shuffled lap: the queue's order becomes that lap.
    if (m_shuffle && m_loop == QLatin1String("Playlist") && count() > 1 && currentIndex() == count() - 1
        && !m_nextLap.isEmpty() && m_nextLap.first() == uid) {
        const QVector<int> o = m_nextLap;
        m_nextLap.clear();
        resetModel([&] { m_order = o; });
    }
    adoptCurrent(uid, entry);
    active()->removeEntry(old);
}

void Playback::onEndFile(int d, qint64 entry, int reason, const QString &err)
{
    if (m_deck[d] != active()) return;     // the outgoing deck of a crossfade
    if (entry != m_curEntry) return;       // replaced or removed by us
    if (reason == MpvDeck::Eof) {
        if (!m_counted && hasTrack()) { m_counted = true; sharedLibrary().recordPlay(currentPath()); }
        if (m_preEntry > 0) return;        // gapless: onStartFile adopts the next one
        m_curEntry = -1;
        QTimer::singleShot(0, this, &Playback::onEndOfMedia);
        return;
    }
    if (reason == MpvDeck::Error) {
        // A file that vanished or will not decode is skipped, not allowed
        // to stall the queue -- but never more than one lap.
        qWarning() << "Playback: cannot play" << currentPath() << err;
        {
            const TrackRow bad = m_items.value(m_cur);
            const QString nm = bad.title.isEmpty() ? QFileInfo(bad.path).fileName() : bad.title;
            setProblem(QFileInfo::exists(bad.path)
                ? QStringLiteral("Couldn\u2019t play \u201c%1\u201d \u2014 the file is damaged or in a format this player can\u2019t read.").arg(nm)
                : QStringLiteral("Couldn\u2019t play \u201c%1\u201d \u2014 the file is missing. It may have been moved or deleted, or its drive isn\u2019t connected.").arg(nm));
        }
        // Always move on ourselves, even when the next song is already preloaded: if mpv
        // was left to advance and THAT entry is also bad, its error arrives for an entry we
        // no longer track as current and the queue stalls on the first bad song.
        m_curEntry = -1;
        m_preEntry = -1; m_preUid = -1; m_prePath.clear();
        if (++m_errorRun < count()) QTimer::singleShot(0, this, [this] { advance(false); });
        else {
            m_stopped = true;
            setProblem(count() > 1 ? QStringLiteral("None of the songs in the queue could be played.") : m_problem);
            emit stateChanged();
        }
    }
}

void Playback::onScanned(const QString &path)
{
    if (m_rgMode == QLatin1String("off")) return;
    if (path == currentPath() && loaded() && position() < 4000) {
        // Measured just after it started: correct the level now, while a
        // change is still unnoticeable. Later in the song a jump would be
        // worse than the estimate; the next play uses the real figure.
        double g = 0; QString src;
        const QVariantMap o = fileOptions(path, &g, &src);
        if (o.contains(QStringLiteral("replaygain-fallback")))
            active()->setFileLocal("replaygain-fallback", o.value(QStringLiteral("replaygain-fallback")));
        setCurrentGain(g, src);
    }
    if (path == m_prePath && m_preEntry > 0) {
        active()->removeEntry(m_preEntry);
        m_preEntry = -1; m_preUid = -1; m_prePath.clear();
        refreshNext();
    }
}

void Playback::applyDeckSettings()
{
    const QString rg = m_rgMode == QLatin1String("off") ? QStringLiteral("no") : m_rgMode;
    for (MpvDeck *d : m_deck) {
        d->setOption("replaygain", rg);
        d->setOption("replaygain-preamp", m_rgPreamp);
        d->setOption("speed", m_rate);
    }
    applyDevice();
}

void Playback::applyDevice()
{
    // A remembered device that is not connected right now (headphones off,
    // the soundbar asleep) falls back to the system default, and comes back
    // by itself when it reappears.
    QString want = m_device;
    if (want != QLatin1String("auto")) {
        bool present = false;
        for (const QVariant &v : m_deck[0]->devices())
            if (v.toMap().value(QStringLiteral("name")).toString() == want) { present = true; break; }
        if (!present) want = QStringLiteral("auto");
    }
    if (want == m_deviceApplied) return;
    m_deviceApplied = want;
    for (MpvDeck *d : m_deck) d->setOption("audio-device", want);
}

QVariantList Playback::outputDevices() const
{
    QVariantList out;
    out << QVariantMap{{"id", "auto"}, {"name", "System default"}, {"present", true}};
    const QVariantList devs = m_deck[0]->devices();
    // mpv lists every audio output it knows; show the native PipeWire ones
    // (Pulse only when PipeWire is not there).
    QString prefix = QStringLiteral("pulse/");
    for (const QVariant &v : devs)
        if (v.toMap().value(QStringLiteral("name")).toString().startsWith(QLatin1String("pipewire/"))) {
            prefix = QStringLiteral("pipewire/");
            break;
        }
    bool seen = m_device == QLatin1String("auto");
    for (const QVariant &v : devs) {
        const QVariantMap m = v.toMap();
        const QString id = m.value(QStringLiteral("name")).toString();
        if (!id.startsWith(prefix)) continue;
        QString name = m.value(QStringLiteral("description")).toString();
        if (name.isEmpty()) name = id.mid(prefix.size());
        out << QVariantMap{{"id", id}, {"name", name}, {"present", true}};
        if (id == m_device) seen = true;
    }
    if (!seen) out << QVariantMap{{"id", m_device}, {"name", m_device.section(QLatin1Char('/'), 1) + QStringLiteral(" (not connected)")}, {"present", false}};
    return out;
}

void Playback::setReplayGain(const QString &mode)
{
    QString m = mode.toLower();
    if (m != QLatin1String("off") && m != QLatin1String("album")) m = QStringLiteral("track");
    if (m == m_rgMode) return;
    m_rgMode = m;
    applyDeckSettings();
    if (loaded()) {
        double g = 0; QString src;
        const QVariantMap o = fileOptions(currentPath(), &g, &src);
        active()->setFileLocal("replaygain-fallback", o.value(QStringLiteral("replaygain-fallback"), QStringLiteral("0")));
        setCurrentGain(g, src);
    } else {
        setCurrentGain(0, QStringLiteral("off"));
    }
    if (m_preEntry > 0) { active()->removeEntry(m_preEntry); m_preEntry = -1; m_preUid = -1; m_prePath.clear(); }
    refreshNext();
    emit soundChanged();
    scheduleSave();
}

void Playback::setReplayGainPreamp(qreal db)
{
    db = std::clamp(db, -15.0, 15.0);
    if (qFuzzyCompare(100.0 + db, 100.0 + m_rgPreamp)) return;
    m_rgPreamp = db;
    applyDeckSettings();
    if (loaded() && m_rgMode != QLatin1String("off")) {
        double g = 0; QString src;
        const QVariantMap o = fileOptions(currentPath(), &g, &src);
        if (o.contains(QStringLiteral("replaygain-fallback")))
            active()->setFileLocal("replaygain-fallback", o.value(QStringLiteral("replaygain-fallback")));
        setCurrentGain(g, src);
    }
    if (m_preEntry > 0) { active()->removeEntry(m_preEntry); m_preEntry = -1; m_preUid = -1; m_prePath.clear(); }
    refreshNext();
    emit soundChanged();
    scheduleSave();
}

void Playback::setCrossfade(qreal sec)
{
    sec = std::clamp(std::round(sec * 2.0) / 2.0, 0.0, 12.0);    // half-second steps
    if (qFuzzyCompare(1.0 + sec, 1.0 + m_crossfade)) return;
    m_crossfade = sec;
    refreshNext();
    emit soundChanged();
    scheduleSave();
}

void Playback::setAutomix(bool on)
{
    if (m_automix == on) return;
    m_automix = on;
    refreshNext();
    emit soundChanged();
    scheduleSave();
}

void Playback::setCrossfadeAlbums(bool on)
{
    if (m_xfAlbums == on) return;
    m_xfAlbums = on;
    refreshNext();
    emit soundChanged();
    scheduleSave();
}

void Playback::setOutputDevice(const QString &id)
{
    const QString v = id.isEmpty() ? QStringLiteral("auto") : id;
    if (v == m_device) return;
    m_device = v;
    // Each output keeps the level it was left at (speakers and headphones rarely want the same).
    const auto dv = m_deviceVolume.constFind(v);
    if (dv != m_deviceVolume.constEnd() && !qFuzzyCompare(1.0 + *dv, 1.0 + m_volume)) {
        m_volume = *dv;
        m_muted = false;
        applyVolume();
        emit volumeChanged();
    } else {
        m_deviceVolume.insert(v, m_volume);
    }
    applyDevice();
    emit soundChanged();
    emit devicesChanged();
    scheduleSave();
}

void Playback::setLoudnessScan(bool on)
{
    if (m_loudScan == on) return;
    m_loudScan = on;
    if (m_loud) m_loud->setBackground(on && !qEnvironmentVariableIsSet("NYXUS_MEDIA_NO_LOUDNESS_SCAN"));
    emit soundChanged();
    scheduleSave();
}

int Playback::loudnessMeasured() const { return m_loud ? m_loud->measured() : 0; }
int Playback::loudnessTotal() const { return m_loud ? m_loud->total() : 0; }

void Playback::analyze(const QStringList &paths)
{
    if (m_loud) m_loud->prioritize(paths);
}

QVariantMap Playback::loudnessInfo(const QString &path)
{
    const QString p = path.isEmpty() ? currentPath() : path;
    const LoudnessInfo li = m_loud ? m_loud->info(p) : LoudnessInfo{};
    QVariantMap m{{"measured", li.valid}, {"tags", li.hasTags}};
    if (!li.valid) return m;
    m["lufs"] = li.lufs;
    m["peak"] = li.peakDb;
    m["duration"] = li.duration;
    m["gain"] = std::min(LoudnessScanner::kReference - li.lufs, -li.peakDb);
    if (li.album) m["albumGain"] = std::min(LoudnessScanner::kReference - li.albumLufs, -li.albumPeakDb);
    m["leadIn"] = li.leadEnd;
    m["tail"] = li.tailStart;
    return m;
}
