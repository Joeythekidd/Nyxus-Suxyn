#include "probe.h"
#include <QVariantMap>
#include <taglib/fileref.h>
#include <taglib/tag.h>
#include <taglib/tpropertymap.h>

EngineProbe::EngineProbe(QObject *parent) : QObject(parent) {}

QString EngineProbe::banner() const {
    return QStringLiteral("nyxus media engine: C++ plugin loaded, TagLib %1.%2")
        .arg(TAGLIB_MAJOR_VERSION).arg(TAGLIB_MINOR_VERSION);
}

QVariantMap EngineProbe::readTags(const QString &path) const {
    QVariantMap out;
    TagLib::FileRef f(path.toUtf8().constData());
    if (f.isNull() || !f.tag()) { out["ok"] = false; return out; }
    auto *t = f.tag();
    out["ok"] = true;
    out["title"]  = QString::fromStdString(t->title().to8Bit(true));
    out["artist"] = QString::fromStdString(t->artist().to8Bit(true));
    out["album"]  = QString::fromStdString(t->album().to8Bit(true));
    out["genre"]  = QString::fromStdString(t->genre().to8Bit(true));
    if (f.audioProperties()) out["seconds"] = f.audioProperties()->lengthInSeconds();
    return out;
}
