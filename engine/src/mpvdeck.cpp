#include "mpvdeck.h"

#include <mpv/client.h>
#include <QDebug>
#include <QMetaObject>
#include <clocale>
#include <cmath>
#include <deque>
#include <memory>
#include <vector>

// ── QVariant <-> mpv_node ────────────────────────────────────────────
namespace {

// Owns every allocation a built node points into, for the lifetime of one
// mpv call (mpv copies what it keeps).
class NodeBuilder {
public:
    explicit NodeBuilder(const QVariant &v) { set(&m_root, v); }
    mpv_node *node() { return &m_root; }

private:
    char *str(const QString &s)
    {
        m_strs.push_back(s.toUtf8());
        return m_strs.back().data();
    }
    void set(mpv_node *dst, const QVariant &v)
    {
        switch (v.typeId()) {
        case QMetaType::Bool:
            dst->format = MPV_FORMAT_FLAG;
            dst->u.flag = v.toBool() ? 1 : 0;
            return;
        case QMetaType::Int: case QMetaType::UInt:
        case QMetaType::LongLong: case QMetaType::ULongLong:
            dst->format = MPV_FORMAT_INT64;
            dst->u.int64 = v.toLongLong();
            return;
        case QMetaType::Double: case QMetaType::Float:
            dst->format = MPV_FORMAT_DOUBLE;
            dst->u.double_ = v.toDouble();
            return;
        case QMetaType::QVariantMap: {
            const QVariantMap m = v.toMap();
            auto *list = new mpv_node_list{};
            m_lists.emplace_back(list);
            m_arrays.emplace_back(new mpv_node[std::max<qsizetype>(1, m.size())]{});
            m_keys.emplace_back(new char *[std::max<qsizetype>(1, m.size())]{});
            list->num = int(m.size());
            list->values = m_arrays.back().get();
            list->keys = m_keys.back().get();
            int i = 0;
            for (auto it = m.cbegin(); it != m.cend(); ++it, ++i) {
                list->keys[i] = str(it.key());
                set(&list->values[i], it.value());
            }
            dst->format = MPV_FORMAT_NODE_MAP;
            dst->u.list = list;
            return;
        }
        case QMetaType::QVariantList: case QMetaType::QStringList: {
            const QVariantList l = v.toList();
            auto *list = new mpv_node_list{};
            m_lists.emplace_back(list);
            m_arrays.emplace_back(new mpv_node[std::max<qsizetype>(1, l.size())]{});
            list->num = int(l.size());
            list->values = m_arrays.back().get();
            list->keys = nullptr;
            for (int i = 0; i < l.size(); ++i) set(&list->values[i], l.at(i));
            dst->format = MPV_FORMAT_NODE_ARRAY;
            dst->u.list = list;
            return;
        }
        default:
            dst->format = MPV_FORMAT_STRING;
            dst->u.string = str(v.toString());
            return;
        }
    }

    mpv_node m_root{};
    std::deque<QByteArray> m_strs;
    std::vector<std::unique_ptr<mpv_node_list>> m_lists;
    std::vector<std::unique_ptr<mpv_node[]>> m_arrays;
    std::vector<std::unique_ptr<char *[]>> m_keys;
};

QVariant fromNode(const mpv_node *n)
{
    switch (n->format) {
    case MPV_FORMAT_STRING: return QString::fromUtf8(n->u.string);
    case MPV_FORMAT_FLAG: return bool(n->u.flag);
    case MPV_FORMAT_INT64: return qlonglong(n->u.int64);
    case MPV_FORMAT_DOUBLE: return n->u.double_;
    case MPV_FORMAT_NODE_ARRAY: {
        QVariantList l;
        for (int i = 0; i < n->u.list->num; ++i) l << fromNode(&n->u.list->values[i]);
        return l;
    }
    case MPV_FORMAT_NODE_MAP: {
        QVariantMap m;
        for (int i = 0; i < n->u.list->num; ++i)
            m.insert(QString::fromUtf8(n->u.list->keys[i]), fromNode(&n->u.list->values[i]));
        return m;
    }
    default: return {};
    }
}

enum Obs : uint64_t { ObsPos = 1, ObsDur, ObsPause, ObsIdle, ObsDevices };

} // namespace

void mpvDeckWakeup(void *ctx)
{
    // Called on an mpv thread. Coalesce: one queued drain per burst.
    auto *d = static_cast<MpvDeck *>(ctx);
    if (d->m_wakePending.testAndSetOrdered(0, 1))
        QMetaObject::invokeMethod(d, &MpvDeck::drain, Qt::QueuedConnection);
}

// ── MpvDeck ──────────────────────────────────────────────────────────
MpvDeck::MpvDeck(const QString &name, bool watchDevices, QObject *parent)
    : QObject(parent), m_name(name)
{
    // libmpv refuses to start unless numbers parse the C way; Qt has set the
    // user's locale by now.
    std::setlocale(LC_NUMERIC, "C");
    m_mpv = mpv_create();
    if (!m_mpv) { qWarning() << "MpvDeck: mpv_create failed"; return; }

    auto opt = [this](const char *k, const char *v) {
        if (mpv_set_option_string(m_mpv, k, v) < 0) qWarning() << "MpvDeck: option rejected" << k << v;
    };
    // A sound engine, nothing else: no window, no scripts, no config, no
    // terminal, no key bindings, no resume files, no network helpers.
    opt("config", "no");
    opt("terminal", "no");
    opt("load-scripts", "no");
    opt("ytdl", "no");
    opt("vid", "no");
    opt("vo", "null");
    opt("audio-display", "no");
    opt("input-default-bindings", "no");
    opt("input-vo-keyboard", "no");
    opt("input-media-keys", "no");
    opt("resume-playback", "no");
    opt("save-position-on-quit", "no");
    opt("idle", "yes");
    opt("keep-open", "no");
    // PipeWire natively (follows the default sink), Pulse as the fallback.
    // Never raw ALSA: that would bypass the system chain (Easy Effects / Deep
    // Bass) and grab the card.
    // Tests only: NYXUS_MEDIA_AO=null plays to nowhere (silent, real clock).
    opt("ao", qEnvironmentVariableIsSet("NYXUS_MEDIA_AO") ? qEnvironmentVariable("NYXUS_MEDIA_AO").toUtf8().constData()
                                                          : "pipewire,pulse");
    opt("audio-fallback-to-null", "no");
    opt("audio-client-name", "Nyxus Media");
    // Gapless: the next playlist entry is opened ahead of time and joined
    // without reopening the output. "weak" keeps bit-exact output (no forced
    // resample) and is gapless whenever both files share a format, which a
    // tape-captured library (48 kHz / 16-bit throughout) always does.
    opt("gapless-audio", "weak");
    opt("prefetch-playlist", "yes");
    opt("replaygain", "no");
    opt("replaygain-clip", "no");
    opt("volume-max", "100");

    mpv_request_log_messages(m_mpv, "warn");
    mpv_set_wakeup_callback(m_mpv, &mpvDeckWakeup, this);
    if (mpv_initialize(m_mpv) < 0) {
        qWarning() << "MpvDeck: mpv_initialize failed";
        mpv_terminate_destroy(m_mpv);
        m_mpv = nullptr;
        return;
    }
    mpv_observe_property(m_mpv, ObsPos, "time-pos", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, ObsDur, "duration", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, ObsPause, "pause", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, ObsIdle, "idle-active", MPV_FORMAT_FLAG);
    if (watchDevices) mpv_observe_property(m_mpv, ObsDevices, "audio-device-list", MPV_FORMAT_NODE);
    setOption("pause", true);
}

MpvDeck::~MpvDeck()
{
    if (m_mpv) {
        mpv_set_wakeup_callback(m_mpv, nullptr, nullptr);
        mpv_terminate_destroy(m_mpv);
        m_mpv = nullptr;
    }
}

qint64 MpvDeck::command(const QVariantMap &cmd)
{
    if (!m_mpv) return -1;
    NodeBuilder in{QVariant(cmd)};
    mpv_node out{};
    const int rc = mpv_command_node(m_mpv, in.node(), &out);
    if (rc < 0) {
        qWarning() << "MpvDeck" << m_name << cmd.value("name").toString() << "failed:" << mpv_error_string(rc);
        return -1;
    }
    qint64 id = 0;
    const QVariant r = fromNode(&out);
    if (r.typeId() == QMetaType::QVariantMap) id = r.toMap().value("playlist_entry_id", 0).toLongLong();
    mpv_free_node_contents(&out);
    return id;
}

qint64 MpvDeck::load(const QString &path, bool paused, const QVariantMap &fileOpts)
{
    setPaused(paused);
    m_pos = fileOpts.value("start").toDouble();
    m_dur = 0;
    QVariantMap c{{"name", "loadfile"}, {"url", path}, {"flags", "replace"}};
    if (!fileOpts.isEmpty()) c.insert("options", fileOpts);
    return command(c);
}

qint64 MpvDeck::append(const QString &path, const QVariantMap &fileOpts)
{
    QVariantMap c{{"name", "loadfile"}, {"url", path}, {"flags", "append"}};
    if (!fileOpts.isEmpty()) c.insert("options", fileOpts);
    return command(c);
}

void MpvDeck::removeEntry(qint64 id)
{
    if (!m_mpv || id <= 0) return;
    const QVariantList pl = property("playlist").toList();
    for (int i = 0; i < pl.size(); ++i) {
        const QVariantMap e = pl.at(i).toMap();
        // Never pull the entry that is sounding right now (mpv may have
        // reached it a moment before its start-file event arrives here).
        if (e.value("id").toLongLong() == id && !e.value("current").toBool()) {
            command({{"name", "playlist-remove"}, {"index", i}});
            return;
        }
    }
}

void MpvDeck::clearQueued()
{
    command({{"name", "playlist-clear"}});
}

void MpvDeck::stop()
{
    command({{"name", "stop"}});
    m_hasFile = false;
}

void MpvDeck::setPaused(bool p)
{
    setOption("pause", p);
    m_paused = p;
}

void MpvDeck::seek(double sec)
{
    command({{"name", "seek"}, {"target", std::max(0.0, sec)}, {"flags", "absolute+exact"}});
    m_pos = std::max(0.0, sec);
}

double MpvDeck::positionNow() const
{
    if (!m_mpv) return 0;
    double v = 0;
    if (mpv_get_property(m_mpv, "time-pos", MPV_FORMAT_DOUBLE, &v) < 0) return m_pos;
    return v;
}

void MpvDeck::setAmplitude(double a)
{
    a = std::clamp(a, 0.0, 1.0);
    m_amp = a;
    setOption("volume", 100.0 * std::cbrt(a));
}

void MpvDeck::setOption(const char *name, const QVariant &value)
{
    if (!m_mpv) return;
    NodeBuilder in{value};
    const int rc = mpv_set_property(m_mpv, name, MPV_FORMAT_NODE, in.node());
    if (rc < 0) qWarning() << "MpvDeck" << m_name << "set" << name << value << "failed:" << mpv_error_string(rc);
}

void MpvDeck::setFileLocal(const char *name, const QVariant &value)
{
    setOption(QByteArray("file-local-options/").append(name).constData(), value);
}

QVariant MpvDeck::property(const char *name) const
{
    if (!m_mpv) return {};
    mpv_node out{};
    if (mpv_get_property(m_mpv, name, MPV_FORMAT_NODE, &out) < 0) return {};
    const QVariant v = fromNode(&out);
    mpv_free_node_contents(&out);
    return v;
}

void MpvDeck::drain()
{
    m_wakePending.storeRelease(0);
    if (!m_mpv) return;
    for (;;) {
        mpv_event *ev = mpv_wait_event(m_mpv, 0);
        if (!ev || ev->event_id == MPV_EVENT_NONE) break;
        switch (ev->event_id) {
        case MPV_EVENT_START_FILE: {
            const auto *s = static_cast<mpv_event_start_file *>(ev->data);
            m_curEntry = s->playlist_entry_id;
            m_hasFile = true;
            emit startFile(m_curEntry);
            break;
        }
        case MPV_EVENT_FILE_LOADED:
            emit fileLoaded(m_curEntry);
            break;
        case MPV_EVENT_END_FILE: {
            const auto *e = static_cast<mpv_event_end_file *>(ev->data);
            if (e->playlist_entry_id == m_curEntry) m_hasFile = false;
            const QString err = e->reason == MPV_END_FILE_REASON_ERROR
                                    ? QString::fromUtf8(mpv_error_string(e->error)) : QString();
            emit endFile(e->playlist_entry_id, int(e->reason), err);
            break;
        }
        case MPV_EVENT_PROPERTY_CHANGE: {
            const auto *p = static_cast<mpv_event_property *>(ev->data);
            switch (ev->reply_userdata) {
            case ObsPos:
                m_pos = p->format == MPV_FORMAT_DOUBLE ? *static_cast<double *>(p->data) : 0.0;
                emit positionChanged(m_pos);
                break;
            case ObsDur:
                m_dur = p->format == MPV_FORMAT_DOUBLE ? *static_cast<double *>(p->data) : 0.0;
                emit durationChanged(m_dur);
                break;
            case ObsPause:
                if (p->format == MPV_FORMAT_FLAG) {
                    m_paused = *static_cast<int *>(p->data) != 0;
                    emit pauseChanged(m_paused);
                }
                break;
            case ObsIdle:
                if (p->format == MPV_FORMAT_FLAG) {
                    m_idle = *static_cast<int *>(p->data) != 0;
                    emit idleChanged(m_idle);
                }
                break;
            case ObsDevices:
                if (p->format == MPV_FORMAT_NODE) {
                    m_devices = fromNode(static_cast<mpv_node *>(p->data)).toList();
                    emit devicesChanged();
                }
                break;
            }
            break;
        }
        case MPV_EVENT_LOG_MESSAGE: {
            const auto *m = static_cast<mpv_event_log_message *>(ev->data);
            qWarning().noquote() << "mpv[" + m_name + "]" << m->prefix << QString::fromUtf8(m->text).trimmed();
            break;
        }
        default:
            break;
        }
    }
}
