#include "eq.h"

#include <QLocalSocket>
#include <QStandardPaths>
#include <QFile>
#include <QDir>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QProcessEnvironment>
#include <QFileInfo>
#include <unistd.h>
#include <QtGlobal>
#include <cmath>

namespace {

// Matches EQ_FREQS in quickshell/media-io.py. Both halves of the build must
// agree about which slider is which frequency.
const double kFreqs[10] = { 31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 };

struct Preset { const char *name; double g[10]; };

// Mirrored from EQ_PRESETS in quickshell/media-io.py so the app and the shell
// offer the same curves under the same names.
const Preset kPresets[] = {
    { "Flat",         {  0,    0,    0,    0,    0,    0,    0,    0,    0,    0   } },
    { "Bass Boost",   {  6.5,  5.5,  4.0,  2.0,  0,    0,    0,    0,    0,    0   } },
    { "Bass Cut",     { -6.0, -5.0, -3.5, -1.5,  0,    0,    0,    0,    0,    0   } },
    { "Treble Boost", {  0,    0,    0,    0,    0.5,  1.5,  3.0,  5.0,  6.5,  7.0 } },
    { "Vocal",        { -2.0, -1.5,  0,    2.5,  4.0,  4.0,  2.5,  1.0,  0,   -1.0 } },
    { "Acoustic",     {  3.5,  2.5,  1.5,  0.5,  1.5,  1.0,  2.0,  3.0,  2.5,  1.5 } },
    { "Rock",         {  4.5,  3.0,  1.0, -1.0, -1.5,  0.5,  2.5,  4.0,  4.5,  4.0 } },
    { "Pop",          { -1.0,  1.5,  3.0,  3.5,  2.5,  0,   -1.0, -1.0,  0,    1.0 } },
    { "Jazz",         {  3.0,  2.0,  0.5,  1.5, -1.0, -1.0,  0,    1.0,  2.5,  3.5 } },
    { "Classical",    {  3.5,  2.5,  1.0,  0,    0,    0,   -1.0, -1.5, -1.5, -2.5 } },
    { "Electronic",   {  4.5,  3.5,  0.5, -1.5, -2.0,  1.0,  0.5,  1.5,  4.0,  4.5 } },
    { "Dance",        {  5.5,  4.0,  1.5,  0,   -1.5, -1.0,  1.0,  2.5,  4.0,  4.5 } },
    { "Hip-Hop",      {  7.0,  5.5,  1.5,  0,   -1.0,  0.5,  1.5,  2.0,  3.0,  3.5 } },
    { "Loudness",     {  5.0,  3.5,  0,   -2.0, -3.0, -2.0,  0,    2.0,  4.0,  5.0 } },
    { "Night",        { -3.0, -2.0,  0,    2.0,  3.0,  3.0,  1.5,  0,   -1.5, -3.0 } },
};

QString socketPath()
{
    QString rt = QProcessEnvironment::systemEnvironment().value("XDG_RUNTIME_DIR");
    if (rt.isEmpty()) rt = QStringLiteral("/run/user/%1").arg(::getuid());
    return rt + QStringLiteral("/EasyEffectsServer");
}

QString cfgPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::ConfigLocation)
           + QStringLiteral("/nyxus/media.json");
}

} // namespace

EqController::EqController(QObject *parent) : QObject(parent)
{
    m_persistDebounce.setSingleShot(true);
    m_persistDebounce.setInterval(600);
    connect(&m_persistDebounce, &QTimer::timeout, this, &EqController::persist);
    refresh();
}

QStringList EqController::presetNames() const
{
    QStringList out;
    for (const auto &p : kPresets) out << QString::fromLatin1(p.name);
    return out;
}

QVariantList EqController::freqs() const
{
    QVariantList out;
    for (double f : kFreqs) out.append(f);
    return out;
}

QString EqController::freqLabel(int index) const
{
    if (index < 0 || index >= kBands) return QString();
    const double f = kFreqs[index];
    if (f >= 1000.0) {
        const double k = f / 1000.0;
        return (qFuzzyCompare(k, std::round(k)) ? QString::number(int(k))
                                                : QString::number(k, 'f', 1))
               + QStringLiteral("k");
    }
    return QString::number(int(f));
}

QVariantList EqController::bands() const
{
    QVariantList out;
    for (double g : m_bands) out.append(g);
    return out;
}

QVariantList EqController::presetBands(const QString &name) const
{
    for (const auto &p : kPresets) {
        if (name == QLatin1String(p.name)) {
            QVariantList out;
            for (double g : p.g) out.append(g);
            return out;
        }
    }
    return QVariantList();
}

QString EqController::talk(const QStringList &lines, bool wantReply) const
{
    const QString sock = socketPath();
    if (!QFile::exists(sock)) return QString();

    QLocalSocket s;
    s.connectToServer(sock);
    if (!s.waitForConnected(400)) return QString();

    QByteArray blob;
    for (const QString &l : lines) blob += l.toUtf8() + '\n';
    s.write(blob);
    if (!s.waitForBytesWritten(400)) return QString();

    if (!wantReply) { s.disconnectFromServer(); return QStringLiteral("ok"); }

    QByteArray data;
    while (!data.contains('\n')) {
        if (!s.waitForReadyRead(600)) break;
        data += s.readAll();
    }
    s.disconnectFromServer();
    return QString::fromUtf8(data).trimmed();
}

void EqController::refresh()
{
    const bool was = m_available;

    QString bypass = talk({ QStringLiteral("get_property:output:equalizer:0:bypass") }, true);
    if (bypass.startsWith(QLatin1String("error_"))) {
        // The equalizer is not in the current chain. Load the preset the shell
        // ships, then ask again, exactly as the Python layer does.
        talk({ QStringLiteral("load_preset:output:nyxus-media-eq") }, false);
        bypass = talk({ QStringLiteral("get_property:output:equalizer:0:bypass") }, true);
    }

    m_available = !bypass.isEmpty() && !bypass.startsWith(QLatin1String("error_"));
    if (m_available != was) emit availableChanged();
    if (!m_available) { emit changed(); return; }

    m_enabled = (bypass != QLatin1String("true"));
    m_split = talk({ QStringLiteral("get_property:output:equalizer:0:splitChannels") }, true)
              == QLatin1String("true");

    // Read the gains that are actually applied. One round trip per band is
    // fine on a local socket and means the sliders open on the truth.
    for (int i = 0; i < kBands; ++i) {
        const QString r = talk({ QStringLiteral("get_property:output:equalizer:0:left:band%1Gain").arg(i) }, true);
        bool ok = false;
        const double v = r.toDouble(&ok);
        if (ok) m_bands[i] = v;
    }

    matchPreset();
    emit changed();
}

void EqController::matchPreset()
{
    for (const auto &p : kPresets) {
        bool same = true;
        for (int i = 0; i < kBands && same; ++i)
            if (std::fabs(m_bands[i] - p.g[i]) > 0.05) same = false;
        if (same) { m_preset = QString::fromLatin1(p.name); return; }
    }
    m_preset = QStringLiteral("Custom");
}

void EqController::push()
{
    if (!m_available) return;

    QStringList cmds;
    cmds << QStringLiteral("set_property:output:equalizer:0:bypass:%1")
            .arg(m_enabled ? QStringLiteral("false") : QStringLiteral("true"));

    QStringList channels{ QStringLiteral("left") };
    if (m_split) channels << QStringLiteral("right");

    for (const QString &ch : channels)
        for (int i = 0; i < kBands; ++i)
            cmds << QStringLiteral("set_property:output:equalizer:0:%1:band%2Gain:%3")
                    .arg(ch).arg(i).arg(m_enabled ? m_bands[i] : 0.0, 0, 'f', 3);

    talk(cmds, false);
    m_persistDebounce.start();
}

void EqController::setEnabled(bool on)
{
    if (m_enabled == on) return;
    m_enabled = on;
    push();
    emit changed();
}

void EqController::setBand(int index, qreal db)
{
    if (index < 0 || index >= kBands) return;
    const double v = qBound(-12.0, double(db), 12.0);
    if (qFuzzyCompare(m_bands[index] + 100.0, v + 100.0)) return;
    m_bands[index] = v;
    matchPreset();
    push();
    emit changed();
}

void EqController::applyPreset(const QString &name)
{
    for (const auto &p : kPresets) {
        if (name != QLatin1String(p.name)) continue;
        for (int i = 0; i < kBands; ++i) m_bands[i] = p.g[i];
        m_preset = name;
        push();
        emit changed();
        return;
    }
}

void EqController::persist()
{
    // media.json is shared with the Python layer and holds much more than the
    // EQ, so it is read, amended and written back. Clobbering it would drop
    // the owner's other media settings.
    const QString path = cfgPath();
    QDir().mkpath(QFileInfo(path).absolutePath());

    QJsonObject obj;
    QFile in(path);
    if (in.open(QIODevice::ReadOnly)) {
        const auto doc = QJsonDocument::fromJson(in.readAll());
        if (doc.isObject()) obj = doc.object();
        in.close();
    }

    QJsonArray arr;
    for (double g : m_bands) arr.append(g);
    obj[QStringLiteral("eq_enabled")] = m_enabled;
    obj[QStringLiteral("eq_bands")] = arr;
    obj[QStringLiteral("eq_preset")] = m_preset;

    QFile out(path);
    if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        out.write(QJsonDocument(obj).toJson(QJsonDocument::Indented));
        out.close();
    }
}
