#include "sysspectrum.h"

#include <QDir>
#include <QFile>
#include <QStandardPaths>
#include <QRegularExpression>
#include <QDebug>

namespace {

QString firstExisting(const QStringList &paths)
{
    for (const QString &p : paths)
        if (QFile::exists(p)) return p;
    return QString();
}

} // namespace

SystemSpectrum::SystemSpectrum(QObject *parent) : QObject(parent)
{
    const QString home = QDir::homePath();
    m_confPath = firstExisting({ home + "/.config/quickshell/cava.raw.conf",
                                 home + "/Nyxus-Suxyn/quickshell/cava.raw.conf" });
    m_tapPath  = firstExisting({ home + "/.config/quickshell/nyxus-beat-tap.sh",
                                 home + "/Nyxus-Suxyn/quickshell/nyxus-beat-tap.sh" });

    QString run = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (run.isEmpty()) run = QStringLiteral("/tmp");
    m_liveConf = run + QStringLiteral("/nyxus-media-cava.conf");

    // The shell's profile emits 12 bars, which is all its rim graphs need.
    // This app draws a 48-bar visualiser, so it takes its own copy at a
    // higher resolution rather than editing the shell's file.
    //
    // It also takes its own smoothing. The shell runs noise_reduction = 45,
    // which is correct for the slow rim graphs it feeds -- but measured over
    // 253 frames of real audio it moves the bars only 5.4% of their mean from
    // one frame to the next, so a kick drum arrives as a gentle swell. That
    // reads as a lava lamp, not a beat. At 10 the same material moves ~15%
    // per frame and transients survive. framerate goes to 60 so the extra
    // detail is actually sampled instead of being aliased away at 45.
    if (!m_confPath.isEmpty()) {
        QFile in(m_confPath);
        if (in.open(QIODevice::ReadOnly | QIODevice::Text)) {
            QString conf = QString::fromUtf8(in.readAll());
            conf.replace(QRegularExpression(QStringLiteral("(?m)^\\s*bars\\s*=.*$")),
                         QStringLiteral("bars = 32"));
            conf.replace(QRegularExpression(QStringLiteral("(?m)^\\s*noise_reduction\\s*=.*$")),
                         QStringLiteral("noise_reduction = 10"));
            conf.replace(QRegularExpression(QStringLiteral("(?m)^\\s*framerate\\s*=.*$")),
                         QStringLiteral("framerate = 60"));
            const QString tmpl = run + QStringLiteral("/nyxus-media-cava.tmpl");
            QFile out(tmpl);
            if (out.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
                out.write(conf.toUtf8());
                out.close();
                m_confPath = tmpl;
            }
        }
    }

    m_available = !m_confPath.isEmpty() && !m_tapPath.isEmpty()
                  && !QStandardPaths::findExecutable(QStringLiteral("cava")).isEmpty();

    // Follow the sink: music can move from Headphones to HDMI mid-song.
    m_probe.setInterval(5000);
    connect(&m_probe, &QTimer::timeout, this, &SystemSpectrum::probeSink);

    // If cava stops emitting, fall back to flat rather than freezing the
    // last frame -- a held bar reads as motion that is not there.
    m_silence.setInterval(700);
    m_silence.setSingleShot(true);
    connect(&m_silence, &QTimer::timeout, this, [this] {
        if (m_bands.isEmpty()) return;
        m_bands.clear();
        emit bandsChanged();
    });
}

SystemSpectrum::~SystemSpectrum() { stopFeed(); }

void SystemSpectrum::setActive(bool on)
{
    if (on == m_active) return;
    m_active = on;
    emit activeChanged();

    if (m_active && m_available) {
        probeSink();
        m_probe.start();
    } else {
        m_probe.stop();
        stopFeed();
        m_peak = 0.10;
        if (!m_bands.isEmpty()) { m_bands.clear(); emit bandsChanged(); }
    }
}

void SystemSpectrum::probeSink()
{
    if (!m_available || m_tap) return;

    m_tap = new QProcess(this);
    connect(m_tap, &QProcess::finished, this, [this](int, QProcess::ExitStatus) {
        const QStringList lines =
            QString::fromUtf8(m_tap->readAllStandardOutput()).trimmed().split('\n');
        m_tap->deleteLater();
        m_tap = nullptr;
        if (lines.isEmpty()) return;

        const QString sink = lines.value(0).trimmed();
        const bool routeActive = lines.value(1).trimmed() == QLatin1String("1");

        if (!routeActive) { stopFeed(); return; }
        if (sink != m_sink) { m_sink = sink; stopFeed(); }
        if (!m_cava) startFeed();
    });
    m_tap->start(QStringLiteral("bash"), { m_tapPath, m_confPath, m_liveConf });
}

void SystemSpectrum::startFeed()
{
    if (m_cava || !m_available) return;
    if (!QFile::exists(m_liveConf)) return;

    m_cava = new QProcess(this);
    m_cava->setProcessChannelMode(QProcess::SeparateChannels);
    connect(m_cava, &QProcess::readyReadStandardOutput, this, &SystemSpectrum::readFrames);
    m_cava->start(QStringLiteral("cava"), { QStringLiteral("-p"), m_liveConf });
}

void SystemSpectrum::stopFeed()
{
    m_buf.clear();
    if (!m_cava) return;
    m_cava->disconnect(this);
    m_cava->terminate();
    if (!m_cava->waitForFinished(400)) m_cava->kill();
    m_cava->deleteLater();
    m_cava = nullptr;
}

void SystemSpectrum::readFrames()
{
    if (!m_cava) return;
    m_buf += m_cava->readAllStandardOutput();

    // cava streams "0;12;340;...;\n". Only the newest complete frame matters;
    // anything older is already stale by the time it is drawn.
    int cut = m_buf.lastIndexOf('\n');
    if (cut < 0) return;
    QByteArray chunk = m_buf.left(cut);
    m_buf.remove(0, cut + 1);

    int start = chunk.lastIndexOf('\n');
    const QByteArray frame = (start < 0) ? chunk : chunk.mid(start + 1);
    if (frame.isEmpty()) return;

    QVariantList out;
    double loudest = 0.0;
    const QList<QByteArray> parts = frame.split(';');
    for (const QByteArray &p : parts) {
        if (p.isEmpty()) continue;
        bool ok = false;
        const int v = p.toInt(&ok);
        if (!ok) continue;
        const double norm = qBound(0.0, v / 1000.0, 1.0);
        loudest = qMax(loudest, norm);
        out.append(norm);
    }
    if (out.isEmpty()) return;

    // cava.raw.conf runs with autosens off (deliberately -- it stops a silent
    // device being pumped into a fake beat), so a real track only reaches
    // about 0.08-0.13 of full scale and would draw as a flat line. Normalise
    // against a running loud level instead: the shape stays exactly as
    // measured, only the gain is fitted.
    //
    // The reference deliberately does NOT follow the current frame. Taking
    // qMax(loudest, ...) made every transient define the scale on the frame
    // it landed, so each one mapped to exactly 1.0 and every kick drew the
    // same height as the last -- the opposite of following a beat. Rising
    // over ~0.2 s and falling over ~4 s holds the scale steady across a
    // phrase, so a hit genuinely rises above the body of the track.
    const double rate = (loudest > m_peak) ? 0.08 : 0.004;
    m_peak += (loudest - m_peak) * rate;
    // Headroom: the running level sits at 0.85 of the widget, leaving the top
    // of the range for the peaks that actually exceed it.
    const double ref = qMax(m_peak, 0.10) * 0.85;

    bool anyLoud = false;
    for (int i = 0; i < out.size(); ++i) {
        const double g = qBound(0.0, out.at(i).toDouble() / ref, 1.0);
        if (g > 0.03) anyLoud = true;
        out[i] = g;
    }

    m_silence.start();
    // Silence stays empty rather than a row of zero-height bars, so consumers
    // that check spectrum.length see "nothing to draw".
    if (loudest < 0.012) { anyLoud = false; m_peak = qMax(m_peak * 0.9, 0.10); }
    m_bands = anyLoud ? out : QVariantList();
    emit bandsChanged();
}
