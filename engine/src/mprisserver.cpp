#include "mprisserver.h"
#include "playback.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QUrl>
#include <QDebug>

namespace {
const char *kObjPath = "/org/mpris/MediaPlayer2";
const char *kPlayerIface = "org.mpris.MediaPlayer2.Player";

QString trackObjectPath(int uid)
{
    return uid < 0 ? QStringLiteral("/org/mpris/MediaPlayer2/TrackList/NoTrack")
                   : QStringLiteral("/io/nyxus/Media/track/%1").arg(uid);
}
} // namespace

// ── org.mpris.MediaPlayer2 ───────────────────────────────────────────
MprisRootAdaptor::MprisRootAdaptor(Playback *pb, QObject *host)
    : QDBusAbstractAdaptor(host), m_pb(pb) {}

QStringList MprisRootAdaptor::supportedMimeTypes() const
{
    return {QStringLiteral("audio/mpeg"), QStringLiteral("audio/flac"),
            QStringLiteral("audio/ogg"), QStringLiteral("audio/opus"),
            QStringLiteral("audio/mp4"), QStringLiteral("audio/aac"),
            QStringLiteral("audio/x-wav"), QStringLiteral("audio/x-ms-wma"),
            QStringLiteral("audio/x-aiff"), QStringLiteral("audio/x-ape"),
            QStringLiteral("audio/x-wavpack"), QStringLiteral("audio/x-musepack"),
            QStringLiteral("audio/x-mpegurl")};
}

void MprisRootAdaptor::Raise() { m_pb->requestRaise(); }

void MprisRootAdaptor::Quit()
{
    m_pb->saveSession();
    QMetaObject::invokeMethod(QCoreApplication::instance(), &QCoreApplication::quit, Qt::QueuedConnection);
}

// ── org.mpris.MediaPlayer2.Player ────────────────────────────────────
MprisPlayerAdaptor::MprisPlayerAdaptor(Playback *pb, QObject *host)
    : QDBusAbstractAdaptor(host), m_pb(pb)
{
    // Coalesce: one track change touches metadata, status, CanGoNext and
    // more within the same event-loop turn; listeners get one signal.
    m_flush.setSingleShot(true);
    m_flush.setInterval(0);
    connect(&m_flush, &QTimer::timeout, this, &MprisPlayerAdaptor::flush);
    for (auto sig : {&Playback::currentChanged, &Playback::stateChanged, &Playback::volumeChanged,
                     &Playback::shuffleChanged, &Playback::loopChanged, &Playback::rateChanged,
                     &Playback::queueChanged, &Playback::durationChanged})
        connect(pb, sig, this, &MprisPlayerAdaptor::markDirty);
    connect(pb, &Playback::seeked, this, [this](qint64 ms) { emit Seeked(qlonglong(ms) * 1000); });
    m_last = snapshot();
}

QString MprisPlayerAdaptor::playbackStatus() const { return m_pb->status(); }
QString MprisPlayerAdaptor::loopStatus() const { return m_pb->loop(); }
void MprisPlayerAdaptor::setLoopStatus(const QString &s) { m_pb->setLoop(s); }
double MprisPlayerAdaptor::rate() const { return m_pb->rate(); }
void MprisPlayerAdaptor::setRate(double r)
{
    // Spec: a Rate of 0 should act like Pause rather than be an error.
    if (r <= 0.0) { m_pb->pause(); return; }
    m_pb->setRate(r);
}
bool MprisPlayerAdaptor::shuffle() const { return m_pb->shuffle(); }
void MprisPlayerAdaptor::setShuffle(bool s) { m_pb->setShuffle(s); }
double MprisPlayerAdaptor::volume() const { return m_pb->muted() ? 0.0 : m_pb->volume(); }
void MprisPlayerAdaptor::setVolume(double v) { m_pb->setVolume(v); }
qlonglong MprisPlayerAdaptor::position() const { return qlonglong(m_pb->position()) * 1000; }
bool MprisPlayerAdaptor::canGoNext() const { return m_pb->canNext(); }
bool MprisPlayerAdaptor::canGoPrevious() const { return m_pb->canPrevious(); }
bool MprisPlayerAdaptor::canPlay() const { return m_pb->count() > 0; }
bool MprisPlayerAdaptor::canPause() const { return m_pb->hasTrack(); }
bool MprisPlayerAdaptor::canSeek() const { return m_pb->hasTrack() && m_pb->duration() > 0; }

QVariantMap MprisPlayerAdaptor::metadata() const
{
    QVariantMap m;
    m.insert(QStringLiteral("mpris:trackid"),
             QVariant::fromValue(QDBusObjectPath(trackObjectPath(m_pb->hasTrack() ? m_pb->currentUid() : -1))));
    if (!m_pb->hasTrack()) return m;
    const QVariantMap c = m_pb->current();
    const QString path = c.value("path").toString();
    m.insert(QStringLiteral("xesam:title"), c.value("title").toString());
    const QString artist = c.value("artist").toString();
    m.insert(QStringLiteral("xesam:artist"), artist.isEmpty() ? QStringList() : QStringList{artist});
    m.insert(QStringLiteral("xesam:album"), c.value("album").toString());
    const QString genre = c.value("genre").toString();
    if (!genre.isEmpty() && genre != QLatin1String("Untagged"))
        m.insert(QStringLiteral("xesam:genre"), QStringList{genre});
    m.insert(QStringLiteral("mpris:length"), qlonglong(m_pb->duration()) * 1000);
    const QString art = c.value("art").toString();
    if (!art.isEmpty()) m.insert(QStringLiteral("mpris:artUrl"), QUrl::fromLocalFile(art).toString(QUrl::FullyEncoded));
    m.insert(QStringLiteral("xesam:url"), QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded));
    m.insert(QStringLiteral("xesam:useCount"), c.value("plays").toInt());
    // The xesam rating convention: 1.0 for a heart, so bars that read it
    // can show the same loved state as the app.
    m.insert(QStringLiteral("xesam:userRating"), c.value("loved").toBool() ? 1.0 : 0.0);
    return m;
}

QVariantMap MprisPlayerAdaptor::snapshot() const
{
    QVariantMap s;
    s.insert("PlaybackStatus", playbackStatus());
    s.insert("LoopStatus", loopStatus());
    s.insert("Rate", rate());
    s.insert("Shuffle", shuffle());
    s.insert("Metadata", metadata());
    s.insert("Volume", volume());
    s.insert("CanGoNext", canGoNext());
    s.insert("CanGoPrevious", canGoPrevious());
    s.insert("CanPlay", canPlay());
    s.insert("CanPause", canPause());
    s.insert("CanSeek", canSeek());
    return s;
}

static QString metaKey(const QVariantMap &m)
{
    QStringList parts;
    for (auto it = m.cbegin(); it != m.cend(); ++it) {
        const QVariant &v = it.value();
        QString val;
        if (v.canConvert<QDBusObjectPath>() && v.userType() == qMetaTypeId<QDBusObjectPath>())
            val = v.value<QDBusObjectPath>().path();
        else if (v.userType() == QMetaType::QStringList)
            val = v.toStringList().join(QChar(0x1f));
        else
            val = v.toString();
        parts << it.key() + QLatin1Char('=') + val;
    }
    return parts.join(QChar(0x1e));
}

void MprisPlayerAdaptor::markDirty() { m_flush.start(); }

void MprisPlayerAdaptor::flush()
{
    const QVariantMap now = snapshot();
    QVariantMap changed;
    for (auto it = now.cbegin(); it != now.cend(); ++it) {
        const QVariant old = m_last.value(it.key());
        const bool same = it.key() == QLatin1String("Metadata")
            ? metaKey(old.toMap()) == metaKey(it.value().toMap())
            : old == it.value();
        if (!same) changed.insert(it.key(), it.value());
    }
    m_last = now;
    if (changed.isEmpty()) return;
    QDBusMessage sig = QDBusMessage::createSignal(QLatin1String(kObjPath),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"));
    sig << QLatin1String(kPlayerIface) << changed << QStringList();
    QDBusConnection::sessionBus().send(sig);
}

void MprisPlayerAdaptor::Next() { m_pb->next(); }
void MprisPlayerAdaptor::Previous() { m_pb->previous(); }
void MprisPlayerAdaptor::Pause() { m_pb->pause(); }
void MprisPlayerAdaptor::PlayPause() { m_pb->playPause(); }
void MprisPlayerAdaptor::Stop() { m_pb->stop(); }
void MprisPlayerAdaptor::Play() { m_pb->play(); }

void MprisPlayerAdaptor::Seek(qlonglong offset)
{
    if (!m_pb->hasTrack()) return;
    const qint64 target = m_pb->position() + offset / 1000;
    // Spec: past the end means Next; before the start means 0.
    if (m_pb->duration() > 0 && target >= m_pb->duration()) { m_pb->next(); return; }
    m_pb->setPosition(std::max<qint64>(0, target));
}

void MprisPlayerAdaptor::SetPosition(const QDBusObjectPath &trackId, qlonglong position)
{
    // Spec: ignore a stale track id (the song changed under the caller) and
    // positions outside the track.
    if (!m_pb->hasTrack() || trackId.path() != trackObjectPath(m_pb->currentUid())) return;
    const qint64 ms = position / 1000;
    if (ms < 0 || (m_pb->duration() > 0 && ms > m_pb->duration())) return;
    m_pb->setPosition(ms);
}

void MprisPlayerAdaptor::OpenUri(const QString &uri) { m_pb->playNow(uri); }

// ── io.nyxus.Media1 ──────────────────────────────────────────────────
NyxusRemoteAdaptor::NyxusRemoteAdaptor(Playback *pb, QObject *host)
    : QDBusAbstractAdaptor(host), m_pb(pb)
{
    // Debounced so a burst (a 50-track Enqueue, a shuffle reorder) is one
    // signal and one QueueJson round trip for the phone, not fifty.
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(60);
    connect(&m_debounce, &QTimer::timeout, this, &NyxusRemoteAdaptor::QueueChanged);
    for (auto sig : {&Playback::queueChanged, &Playback::currentIndexChanged,
                     &Playback::shuffleChanged, &Playback::loopChanged})
        connect(pb, sig, &m_debounce, qOverload<>(&QTimer::start));
}

void NyxusRemoteAdaptor::PlayPaths(const QStringList &paths, int startIndex) { m_pb->playPaths(paths, startIndex); }
void NyxusRemoteAdaptor::Enqueue(const QStringList &paths, bool playNext) { m_pb->enqueue(paths, playNext); }
QString NyxusRemoteAdaptor::QueueJson() { return m_pb->queueJson(); }
void NyxusRemoteAdaptor::PlayIndex(int index) { m_pb->playIndex(index); }
void NyxusRemoteAdaptor::RemoveAt(int index) { m_pb->removeAt(index); }
void NyxusRemoteAdaptor::MoveItem(int from, int to) { m_pb->moveItem(from, to); }
void NyxusRemoteAdaptor::ClearQueue() { m_pb->clearQueue(); }
void NyxusRemoteAdaptor::PlayScope(const QString &scope, const QString &value, bool shuffle)
{
    m_pb->playScope(scope, value, shuffle);
}
bool NyxusRemoteAdaptor::ToggleLoved(const QString &path) { return m_pb->toggleLoved(path); }
bool NyxusRemoteAdaptor::IsLoved(const QString &path) { return m_pb->isLoved(path); }
void NyxusRemoteAdaptor::SetSleepTimer(int minutes) { m_pb->setSleepTimer(minutes); }
int NyxusRemoteAdaptor::SleepTimerRemaining() { return m_pb->sleepRemaining(); }
void NyxusRemoteAdaptor::OpenPaths(const QStringList &paths) { m_pb->openPaths(paths); }
