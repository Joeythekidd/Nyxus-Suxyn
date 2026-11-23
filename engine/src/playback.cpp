#include "playback.h"
#include "mediaengine.h"
#include "mprisserver.h"

#include <QAudioOutput>
#include <QMediaPlayer>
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
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QDebug>
#include <algorithm>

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
    m_player = new QMediaPlayer(this);
    m_audio = new QAudioOutput(this);
    m_player->setAudioOutput(m_audio);
    m_model = new QueueModel(this);

    connect(m_player, &QMediaPlayer::playbackStateChanged, this, [this] {
        emit stateChanged();
        scheduleSave();
    });
    connect(m_player, &QMediaPlayer::positionChanged, this, [this] {
        emit positionChanged();
        maybeCountPlay();
        updateLyricIndex();
    });
    connect(m_player, &QMediaPlayer::durationChanged, this, &Playback::durationChanged);
    connect(m_player, &QMediaPlayer::mediaStatusChanged, this, [this](QMediaPlayer::MediaStatus st) {
        if (st == QMediaPlayer::LoadedMedia || st == QMediaPlayer::BufferedMedia) {
            // stop() on the outgoing file reports LoadedMedia for THAT file;
            // the pending play and seek belong to the incoming one.
            if (m_player->source() != QUrl::fromLocalFile(currentPath())) return;
            m_errorRun = 0;
            if (m_pendingSeek > 0) {
                const qint64 p = m_pendingSeek;
                m_pendingSeek = -1;
                m_player->setPosition(p);
            }
            if (m_wantPlay) { m_wantPlay = false; m_player->play(); }
        } else if (st == QMediaPlayer::EndOfMedia) {
            // Deferred: swapping the source from inside the backend's own
            // end-of-media notification left the FFmpeg backend reporting
            // "Playing" on the next file while its clock sat at 0.
            QTimer::singleShot(0, this, &Playback::onEndOfMedia);
        } else if (st == QMediaPlayer::InvalidMedia) {
            // A file that vanished or will not decode is skipped, not
            // allowed to stall the queue -- but never more than one lap.
            qWarning() << "Playback: cannot play" << currentPath();
            const bool wasWanted = m_wantPlay;
            m_wantPlay = false;
            if (wasWanted && ++m_errorRun < count()) advance(false);
        }
    });
    connect(m_player, &QMediaPlayer::playbackRateChanged, this, &Playback::rateChanged);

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
            m_player->pause();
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
    applyVolume();
}

Playback::~Playback()
{
    saveSession();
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
    return m_player->playbackState() == QMediaPlayer::PlayingState;
}

QString Playback::status() const
{
    switch (m_player->playbackState()) {
    case QMediaPlayer::PlayingState: return QStringLiteral("Playing");
    case QMediaPlayer::PausedState: return QStringLiteral("Paused");
    default: break;
    }
    // A restored session sits on a cued track that has not started yet.
    // That is "paused" to anyone asking -- play resumes it where it was.
    // A real stop (Stop, or the queue running out) says so.
    return hasTrack() && !m_stopped ? QStringLiteral("Paused") : QStringLiteral("Stopped");
}

qint64 Playback::position() const
{
    if (m_pendingSeek > 0) return m_pendingSeek;
    return m_player->position();
}

qint64 Playback::duration() const
{
    const qint64 d = m_player->duration();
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
    m_audio->setVolume(float(v));
}

void Playback::setVolume(qreal v)
{
    v = std::clamp(v, 0.0, 1.0);
    if (qFuzzyCompare(1.0 + v, 1.0 + m_volume) && !m_muted) return;
    m_volume = v;
    m_muted = false;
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
    m_player->setPlaybackRate(r);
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
    if (m_player->source().isEmpty()) { m_wantPlay = true; loadSource(); return; }
    if (m_player->mediaStatus() == QMediaPlayer::EndOfMedia) m_player->setPosition(0);
    m_player->play();
}

void Playback::pause()
{
    m_wantPlay = false;
    m_player->pause();
}

void Playback::playPause()
{
    if (playing()) pause(); else play();
}

void Playback::stop()
{
    m_wantPlay = false;
    m_stopped = true;
    m_player->stop();
    emit seeked(0);
}

void Playback::setPosition(qint64 ms)
{
    if (!hasTrack()) return;
    const qint64 d = duration();
    ms = std::max<qint64>(0, d > 0 ? std::min(ms, d) : ms);
    if (m_player->mediaStatus() == QMediaPlayer::LoadingMedia || m_player->source().isEmpty()) {
        m_pendingSeek = ms;
    } else {
        m_player->setPosition(ms);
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
        if (m_shuffle && count() > 1) {
            // A new lap gets a new order, and it must not open on the song
            // that just finished.
            const int last = m_cur;
            QVector<int> o = shuffled(m_original, -1);
            if (o.first() == last) std::swap(o[0], o[1 + int(QRandomGenerator::global()->bounded(int(o.size()) - 1))]);
            resetModel([&] { m_order = o; });
        }
        setCurrent(m_order.first(), true);
        return;
    }
    // Repeat off: the queue is done. Stay on the last track, rewound.
    m_wantPlay = false;
    m_stopped = true;
    m_player->stop();
    emit stateChanged();
    emit seeked(0);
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
        else { m_player->stop(); }
        return;
    }
    if (m_loop == QLatin1String("Track")) {
        m_counted = false;
        m_player->setPosition(0);
        m_player->play();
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
    loadSource();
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
    scheduleSave();
}

void Playback::loadSource()
{
    const QString p = currentPath();
    if (p.isEmpty()) { m_player->setSource(QUrl()); return; }
    const QUrl u = QUrl::fromLocalFile(p);
    if (m_player->source() == u) {
        // Same file again (repeat, or replaying the current entry): rewind
        // instead of reloading, which would drop the analyser's work.
        m_player->setPosition(m_pendingSeek > 0 ? m_pendingSeek : 0);
        m_pendingSeek = -1;
        if (m_wantPlay) { m_wantPlay = false; m_player->play(); }
        emit seeked(m_player->position());
        return;
    }
    // Stop first. Swapping the source under a running FFmpeg pipeline when
    // the next file has a different sample rate (44.1 -> 48 kHz) left the
    // new track "playing" with its clock stuck at 0 and no sound.
    m_player->stop();
    m_player->setSource(u);
    m_player->setPlaybackRate(m_rate);
    emit durationChanged();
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
    if (m_player->position() >= need) {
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
    else { m_player->stop(); m_player->setSource(QUrl()); loadLyrics(); emit currentChanged(); }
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
            m_wantPlay = false;
            m_player->stop();
            m_player->setSource(QUrl());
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
    scheduleSave();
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
        {"muted", m_muted},
        {"rate", m_rate},
        {"notifications", m_notify},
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
    m_muted = o.value("muted").toBool(false);
    m_rate = std::clamp(o.value("rate").toDouble(1.0), 0.5, 2.0);
    m_loop = o.value("loop").toString("None");
    if (m_loop != QLatin1String("Playlist") && m_loop != QLatin1String("Track")) m_loop = QStringLiteral("None");
    m_shuffle = o.value("shuffle").toBool(false);
    if (!qEnvironmentVariableIsSet("NYXUS_MEDIA_NO_NOTIFY"))
        m_notify = o.value("notifications").toBool(true);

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
    m_player->setPlaybackRate(m_rate);
    if (cur >= 0) {
        // Cued, not playing: reopening the app must never start sound by itself.
        setCurrent(cur, false, qint64(o.value("position").toDouble(0)));
    }
    m_restoring = false;
}
