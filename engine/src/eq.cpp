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

using eqp::kFreqs;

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
    loadUser();
    refresh();
}

QStringList EqController::presetNames() const
{
    QStringList out;
    for (const auto &p : eqp::builtins()) out << QString::fromLatin1(p.name);
    for (auto it = m_user.cbegin(); it != m_user.cend(); ++it) out << it.key();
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
    for (const auto &p : eqp::builtins()) {
        if (name == QLatin1String(p.name)) {
            QVariantList out;
            for (double g : p.g) out.append(g);
            return out;
        }
    }
    const auto u = m_user.constFind(name);
    if (u != m_user.cend()) {
        QVariantList out;
        for (double g : *u) out.append(g);
        return out;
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

void EqController::matchPreset(bool fromEdit)
{
    for (const auto &p : eqp::builtins())
        if (eqp::sameBands(m_bands.constData(), p.g)) { m_preset = QString::fromLatin1(p.name); m_base.clear(); return; }
    for (auto it = m_user.cbegin(); it != m_user.cend(); ++it)
        if (eqp::sameBands(m_bands.constData(), it->constData())) { m_preset = it.key(); m_base.clear(); return; }
    // An edit: remember what it was edited from, so the UI can say so.
    if (fromEdit && m_preset != QLatin1String("Custom")) m_base = m_preset;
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
    matchPreset(true);
    push();
    emit changed();
}

void EqController::applyPreset(const QString &name)
{
    const QVariantList b = presetBands(name);
    if (b.size() != kBands) return;
    for (int i = 0; i < kBands; ++i) m_bands[i] = b[i].toDouble();
    m_preset = name;
    m_base.clear();
    push();
    emit changed();
}

bool EqController::isLocked(const QString &name) const
{
    for (const auto &p : eqp::builtins())
        if (name == QLatin1String(p.name)) return p.locked;
    return false;
}

QString EqController::saveUserPreset(const QString &name)
{
    const std::string clean = eqp::cleanName(name.toStdString());
    if (clean.empty()) return QStringLiteral("Give the preset a name.");
    const QString n = QString::fromStdString(clean);
    if (eqp::isBuiltin(clean)) return QStringLiteral("\u201c%1\u201d is a built-in name. Pick another.").arg(n);
    if (m_user.size() >= 24 && !m_user.contains(n)) return QStringLiteral("You can keep up to 24 presets.");
    m_user.insert(n, m_bands);
    m_preset = n;
    m_base.clear();
    persist();
    emit presetsChanged();
    emit changed();
    return QString();
}

void EqController::deleteUserPreset(const QString &name)
{
    if (!m_user.remove(name)) return;
    if (m_preset == name) { m_preset = QStringLiteral("Custom"); m_base.clear(); }
    persist();
    emit presetsChanged();
    emit changed();
}

void EqController::loadUser()
{
    m_user.clear();
    QFile in(cfgPath());
    if (!in.open(QIODevice::ReadOnly)) return;
    const QJsonObject o = QJsonDocument::fromJson(in.readAll()).object().value(QStringLiteral("eq_user_presets")).toObject();
    for (auto it = o.begin(); it != o.end(); ++it) {
        const QJsonArray a = it.value().toArray();
        if (a.size() != kBands || eqp::isBuiltin(it.key().toStdString())) continue;
        QVector<double> v;
        for (const auto &x : a) v << qBound(-12.0, x.toDouble(), 12.0);
        m_user.insert(it.key(), v);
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
    QJsonObject users;
    for (auto it = m_user.cbegin(); it != m_user.cend(); ++it) {
        QJsonArray ua;
        for (double g : *it) ua.append(g);
        users[it.key()] = ua;
    }
    obj[QStringLiteral("eq_user_presets")] = users;

    QFile out(path);
    if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        out.write(QJsonDocument(obj).toJson(QJsonDocument::Indented));
        out.close();
    }
}
