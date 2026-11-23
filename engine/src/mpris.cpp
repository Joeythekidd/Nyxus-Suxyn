#include "mpris.h"

#include <QDBusInterface>
#include <QDBusReply>
#include <QDBusMessage>
#include <QDBusArgument>
#include <QDBusMetaType>
#include <QDBusConnectionInterface>
#include <QDebug>
#include <QProcess>
#include <QFile>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <utility>

namespace {

const char *kPrefix   = "org.mpris.MediaPlayer2.";
const char *kPath     = "/org/mpris/MediaPlayer2";
const char *kPlayer   = "org.mpris.MediaPlayer2.Player";
const char *kRoot     = "org.mpris.MediaPlayer2";
const char *kProps    = "org.freedesktop.DBus.Properties";

// Metadata arrives as a{sv} wrapped in a variant, and the values inside are
// themselves wrapped. Qt hands those back as QDBusArgument rather than plain
// types, so they have to be unwrapped by hand or every field reads as empty.
QVariant unwrap(const QVariant &v)
{
    if (!v.canConvert<QDBusArgument>()) return v;
    const QDBusArgument arg = v.value<QDBusArgument>();
    switch (arg.currentType()) {
    case QDBusArgument::ArrayType: {
        QStringList list;
        arg >> list;
        return list;
    }
    case QDBusArgument::MapType: {
        QVariantMap map;
        arg >> map;
        return map;
    }
    default:
        return v;
    }
}

QString firstString(const QVariant &v)
{
    const QVariant u = unwrap(v);
    if (u.typeId() == QMetaType::QStringList) {
        const QStringList l = u.toStringList();
        return l.isEmpty() ? QString() : l.join(QStringLiteral(", "));
    }
    return u.toString();
}

} // namespace

MprisWatcher::MprisWatcher(QObject *parent)
    : QObject(parent), m_bus(QDBusConnection::sessionBus())
{
    if (!m_bus.isConnected()) {
        qWarning() << "MprisWatcher: no session bus";
        return;
    }

    // Players appearing and disappearing.
    m_bus.connect(QStringLiteral("org.freedesktop.DBus"),
                  QStringLiteral("/org/freedesktop/DBus"),
                  QStringLiteral("org.freedesktop.DBus"),
                  QStringLiteral("NameOwnerChanged"),
                  this, SLOT(onNameOwnerChanged(QString, QString, QString)));

    m_poll.setInterval(1000);
    connect(&m_poll, &QTimer::timeout, this, [this] {
        if (m_service.isEmpty() || !m_playing) return;
        const QVariant p = prop(QLatin1String(kPlayer), QStringLiteral("Position"));
        if (p.isValid()) {
            m_position = p.toLongLong() / 1000;
            emit positionChanged();
        }
    });
    m_poll.start();

    // Volume is read back rather than assumed. The user can change it from
    // pavucontrol, the player's own UI or a media key, and a slider that
    // only ever shows what WE last wrote is a slider that lies.
    m_streamPoll.setInterval(2000);
    connect(&m_streamPoll, &QTimer::timeout, this, [this] {
        if (m_service.isEmpty()) return;
        readStream();
    });
    m_streamPoll.start();

    rescan();
}

void MprisWatcher::onNameOwnerChanged(const QString &name, const QString &, const QString &newOwner)
{
    if (!name.startsWith(QLatin1String(kPrefix))) return;
    if (newOwner.isEmpty() && name == m_service) {
        // The player we were following went away.
        m_service.clear();
        rescan();
        return;
    }
    rescan();
}

void MprisWatcher::rescan()
{
    const QDBusReply<QStringList> reply =
        QDBusConnection::sessionBus().interface()->registeredServiceNames();
    if (!reply.isValid()) return;

    // Our own MPRIS service is not "another player". Since the standalone app
    // publishes itself, without this the bar would report our own track as
    // EXTERNAL whenever playback paused.
    QDBusConnectionInterface *iface = QDBusConnection::sessionBus().interface();
    const QString self = QDBusConnection::sessionBus().baseService();
    QStringList players;
    for (const QString &n : reply.value())
        if (n.startsWith(QLatin1String(kPrefix)) && iface->serviceOwner(n).value() != self)
            players << n;

    // Prefer a player that is actually playing; otherwise keep the current
    // one, otherwise take the first. Without the preference the card would
    // flip to whichever paused tab happened to sort first.
    QString best;
    for (const QString &n : players) {
        const QString save = m_service;
        const_cast<MprisWatcher *>(this)->m_service = n;
        const QVariant st = prop(QLatin1String(kPlayer), QStringLiteral("PlaybackStatus"));
        m_service = save;
        if (st.toString() == QLatin1String("Playing")) { best = n; break; }
    }
    if (best.isEmpty() && players.contains(m_service)) best = m_service;
    if (best.isEmpty() && !players.isEmpty()) best = players.first();

    adopt(best);
}

void MprisWatcher::adopt(const QString &service)
{
    if (service == m_service) { refresh(); return; }

    if (!m_service.isEmpty())
        m_bus.disconnect(m_service, QLatin1String(kPath), QLatin1String(kProps),
                         QStringLiteral("PropertiesChanged"),
                         this, SLOT(onPropertiesChanged()));

    m_service = service;
    m_ownerPid = -1;
    m_streams.clear();

    if (m_service.isEmpty()) {
        m_playing = false;
        m_canControl = false;
        m_identity.clear(); m_title.clear(); m_artist.clear();
        m_album.clear(); m_artUrl.clear();
        m_length = m_position = 0;
        emit changed();
        emit volumeChanged();
        return;
    }

    m_bus.connect(m_service, QLatin1String(kPath), QLatin1String(kProps),
                  QStringLiteral("PropertiesChanged"),
                  this, SLOT(onPropertiesChanged()));

    if (auto *iface = m_bus.interface()) {
        const QDBusReply<uint> pid = iface->servicePid(m_service);
        if (pid.isValid()) m_ownerPid = int(pid.value());
    }
    readStream();
    refresh();
}

void MprisWatcher::onPropertiesChanged()
{
    // A player that stopped may no longer be the interesting one.
    const QVariant st = prop(QLatin1String(kPlayer), QStringLiteral("PlaybackStatus"));
    if (st.toString() != QLatin1String("Playing")) rescan();
    else refresh();
}

QVariant MprisWatcher::prop(const QString &iface, const QString &name) const
{
    if (m_service.isEmpty()) return QVariant();
    QDBusMessage msg = QDBusMessage::createMethodCall(
        m_service, QLatin1String(kPath), QLatin1String(kProps), QStringLiteral("Get"));
    msg << iface << name;
    const QDBusMessage reply =
        QDBusConnection::sessionBus().call(msg, QDBus::Block, 400);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty())
        return QVariant();
    return reply.arguments().first().value<QDBusVariant>().variant();
}

void MprisWatcher::refresh()
{
    if (m_service.isEmpty()) return;

    m_identity = prop(QLatin1String(kRoot), QStringLiteral("Identity")).toString();
    if (m_identity.isEmpty())
        m_identity = m_service.mid(int(strlen(kPrefix)));

    m_playing = prop(QLatin1String(kPlayer), QStringLiteral("PlaybackStatus")).toString()
                == QLatin1String("Playing");
    m_canControl = prop(QLatin1String(kPlayer), QStringLiteral("CanControl")).toBool();

    const QVariantMap meta =
        unwrap(prop(QLatin1String(kPlayer), QStringLiteral("Metadata"))).toMap();

    m_title  = firstString(meta.value(QStringLiteral("xesam:title")));
    m_artist = firstString(meta.value(QStringLiteral("xesam:artist")));
    m_album  = firstString(meta.value(QStringLiteral("xesam:album")));
    m_artUrl = firstString(meta.value(QStringLiteral("mpris:artUrl")));
    m_length = unwrap(meta.value(QStringLiteral("mpris:length"))).toLongLong() / 1000;

    const QVariant p = prop(QLatin1String(kPlayer), QStringLiteral("Position"));
    if (p.isValid()) m_position = p.toLongLong() / 1000;

    emit changed();
    emit positionChanged();
}

void MprisWatcher::call(const QString &method)
{
    if (m_service.isEmpty()) return;
    QDBusMessage msg = QDBusMessage::createMethodCall(
        m_service, QLatin1String(kPath), QLatin1String(kPlayer), method);
    QDBusConnection::sessionBus().asyncCall(msg);
}

void MprisWatcher::playPause() { call(QStringLiteral("PlayPause")); }
void MprisWatcher::next()      { call(QStringLiteral("Next")); }
void MprisWatcher::previous()  { call(QStringLiteral("Previous")); }

// ── the player's audio stream ────────────────────────────────────────────
//
// TRK-4223. The owner: "mute and volume dosent work i just tried both as my
// music is playing nothing happen but i can skip a song and pause it".
//
// Exactly right, and the split is the giveaway: transport was routed to MPRIS
// when an external player was showing, but volume and mute were still only
// bound to our own QMediaPlayer, which in that situation is playing silence.
// The slider moved, the icon changed, and nothing got quieter.
//
// MPRIS is not the fix. The spec does define a Volume property and Chromium
// advertises it, but writing it is silently dropped -- measured: set 0.4,
// read back 1.0. So the volume has to be applied where it actually lives,
// on the player's PipeWire stream.

bool MprisWatcher::descendsFrom(int pid, int ancestor) const
{
    if (pid <= 0 || ancestor <= 0) return false;
    // Ten hops is far more than any real player nests and guarantees we can
    // never spin on a malformed /proc.
    for (int hop = 0; hop < 10 && pid > 1; ++hop) {
        if (pid == ancestor) return true;
        QFile f(QStringLiteral("/proc/%1/stat").arg(pid));
        if (!f.open(QIODevice::ReadOnly)) return false;
        const QByteArray stat = f.readLine();
        // comm is field 2 and may itself contain spaces and parentheses, so
        // splitting on whitespace from the left gets the wrong field. The
        // last ')' is the only reliable anchor.
        const int close = stat.lastIndexOf(')');
        if (close < 0) return false;
        const QList<QByteArray> rest =
            stat.mid(close + 2).split(' ');           // state, ppid, ...
        if (rest.size() < 2) return false;
        bool ok = false;
        const int ppid = rest.at(1).toInt(&ok);
        if (!ok) return false;
        pid = ppid;
    }
    return false;
}

void MprisWatcher::pactl(const QStringList &args) const
{
    // Fire and forget. Waiting here would stall the GUI thread on every
    // frame of a volume drag, which is dozens of processes a second.
    QProcess::startDetached(QStringLiteral("pactl"), args);
}

void MprisWatcher::readStream()
{
    if (m_reader) return;   // one in flight is enough

    m_reader = new QProcess(this);
    connect(m_reader, &QProcess::finished, this,
            [this](int, QProcess::ExitStatus) {
        QProcess *done = m_reader;
        m_reader = nullptr;
        const QByteArray out = done->readAllStandardOutput();
        done->deleteLater();
        applyStreams(out);
    });
    m_reader->start(QStringLiteral("pactl"),
                    { QStringLiteral("-f"), QStringLiteral("json"),
                      QStringLiteral("list"), QStringLiteral("sink-inputs") });
}

void MprisWatcher::applyStreams(const QByteArray &json)
{
    const QJsonDocument doc = QJsonDocument::fromJson(json);
    if (!doc.isArray()) return;

    // The bus name carries the player's own name: strip the MPRIS prefix and
    // the ".instance<pid>" suffix some players append.
    QString tag = m_service;
    if (tag.startsWith(QLatin1String(kPrefix)))
        tag = tag.mid(int(qstrlen(kPrefix)));
    const int dot = tag.indexOf(QLatin1Char('.'));
    if (dot > 0) tag = tag.left(dot);

    QList<int> strong, weak;
    qreal strongVol = 0.0, weakVol = 0.0;
    bool strongAllMuted = true, weakAllMuted = true;

    const QJsonArray arr = doc.array();
    for (const QJsonValue &v : arr) {
        const QJsonObject o = v.toObject();
        const QJsonObject props = o.value(QStringLiteral("properties")).toObject();

        const int spid = props.value(QStringLiteral("application.process.id"))
                              .toString().toInt();
        const QString binary  = props.value(QStringLiteral("application.process.binary")).toString();
        const QString appName = props.value(QStringLiteral("application.name")).toString();

        const bool isStrong = descendsFrom(spid, m_ownerPid);
        const bool isWeak   = (!tag.isEmpty()
                               && (binary.compare(tag, Qt::CaseInsensitive) == 0
                                   || appName.compare(tag, Qt::CaseInsensitive) == 0
                                   || (!m_identity.isEmpty()
                                       && appName.compare(m_identity, Qt::CaseInsensitive) == 0)));
        if (!isStrong && !isWeak) continue;

        const int index = o.value(QStringLiteral("index")).toInt(-1);
        if (index < 0) continue;

        qreal loudest = 0.0;
        const QJsonObject vol = o.value(QStringLiteral("volume")).toObject();
        const QStringList chans = vol.keys();
        for (const QString &ch : chans) {
            const qreal raw = vol.value(ch).toObject()
                                 .value(QStringLiteral("value")).toDouble();
            loudest = qMax(loudest, raw / 65536.0);
        }
        const bool m = o.value(QStringLiteral("mute")).toBool();

        if (isStrong) {
            strong.append(index);
            strongVol = qMax(strongVol, loudest);
            if (!m) strongAllMuted = false;
        } else {
            weak.append(index);
            weakVol = qMax(weakVol, loudest);
            if (!m) weakAllMuted = false;
        }
    }

    // A pid match is proof, a name match is a guess, and the two are never
    // mixed: if we know which streams are the player's, a lookalike must not
    // get muted along with them.
    const bool useStrong = !strong.isEmpty();
    const QList<int> found = useStrong ? strong : weak;
    const qreal foundVol   = qBound(0.0, useStrong ? strongVol : weakVol, 1.0);
    // Muted only when everything it owns is muted, so one silent background
    // tab cannot make the whole player read as muted.
    const bool foundMuted  = !found.isEmpty()
                             && (useStrong ? strongAllMuted : weakAllMuted);

    if (found == m_streams
        && (found.isEmpty()
            || (qFuzzyCompare(foundVol + 1.0, m_volume + 1.0) && foundMuted == m_muted)))
        return;

    m_streams = found;
    if (!found.isEmpty()) { m_volume = foundVol; m_muted = foundMuted; }
    emit volumeChanged();
}

void MprisWatcher::resolveStream() { readStream(); }

void MprisWatcher::setVolume(qreal v)
{
    v = qBound(0.0, v, 1.0);
    // The stream is resolved on adopt and re-read every two seconds, so an
    // unknown index here means the player genuinely is not producing audio.
    // Ask again for next time rather than blocking on an answer now.
    if (m_streams.isEmpty()) { readStream(); return; }

    for (int idx : std::as_const(m_streams))
        pactl({ QStringLiteral("set-sink-input-volume"),
                QString::number(idx),
                QStringLiteral("%1%").arg(qRound(v * 100.0)) });

    m_volume = v;
    emit volumeChanged();
}

void MprisWatcher::setMuted(bool m)
{
    if (m_streams.isEmpty()) { readStream(); return; }

    for (int idx : std::as_const(m_streams))
        pactl({ QStringLiteral("set-sink-input-mute"),
                QString::number(idx),
                m ? QStringLiteral("1") : QStringLiteral("0") });

    m_muted = m;
    emit volumeChanged();
}
