#pragma once
// Smart playlists: a saved set of rules that is re-evaluated against the library
// every time it is opened, so it is always current (a heart, a play, a new file
// all change what is in it). Only Qt Core is used so a test can build it alone.
//
// Rules JSON: {"all":true,"sort":"title","limit":0,"rules":[{"f":"artist","op":"contains","v":"aur"}, ...]}
// Fields / operators:
//   artist album title genre : is  isnot  contains  notcontains  startswith
//   year                     : is  gt  lt  between ("1990-1999")
//   plays                    : is  gt  lt           (0 = never played)
//   loved                    : is  ("yes" / "no")
//   added                    : within  older        (value = days, from the file's date)
// The WHERE text only ever names columns of the track query (t., l., p.) and every
// user value is a bound parameter, never spliced into the SQL.
#include <QByteArray>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QHash>
#include <QString>
#include <QVariantList>
#include <QVector>

namespace smart {

struct Rule { QString f, op, v; };
struct Def { bool all = true; QString sort = QStringLiteral("title"); int limit = 0; QVector<Rule> rules; };
struct Built { QString where, order, error; QVariantList binds; int limit = 0; };

inline Def parse(const QByteArray &json)
{
    Def d;
    const QJsonObject o = QJsonDocument::fromJson(json).object();
    d.all = o.value("all").toBool(true);
    d.sort = o.value("sort").toString("title");
    d.limit = qBound(0, o.value("limit").toInt(0), 5000);
    for (const QJsonValue &x : o.value("rules").toArray()) {
        const QJsonObject r = x.toObject();
        d.rules.push_back({ r.value("f").toString(), r.value("op").toString(), r.value("v").toString().trimmed() });
    }
    return d;
}

inline QByteArray toJson(const Def &d)
{
    QJsonArray a;
    for (const Rule &r : d.rules) a.append(QJsonObject{ {"f", r.f}, {"op", r.op}, {"v", r.v} });
    return QJsonDocument(QJsonObject{ {"all", d.all}, {"sort", d.sort}, {"limit", d.limit}, {"rules", a} })
        .toJson(QJsonDocument::Compact);
}

inline QString likeEscape(QString s)
{
    s.replace('\\', "\\\\").replace('%', "\\%").replace('_', "\\_");
    return s;
}

inline Built build(const Def &d)
{
    Built b;
    QStringList parts;
    auto num = [](const QString &s, bool *ok) { return s.trimmed().toLongLong(ok); };
    for (const Rule &r : d.rules) {
        const QString &f = r.f, &op = r.op;
        if (f == "artist" || f == "album" || f == "title" || f == "genre") {
            const QString col = "t." + f;
            if (r.v.isEmpty()) { b.error = QStringLiteral("Fill in every rule."); return b; }
            if (op == "is")          { parts << col + " = ? COLLATE NOCASE"; b.binds << r.v; }
            else if (op == "isnot")  { parts << col + " <> ? COLLATE NOCASE"; b.binds << r.v; }
            else if (op == "contains")    { parts << col + " LIKE ? ESCAPE '\\'"; b.binds << "%" + likeEscape(r.v) + "%"; }
            else if (op == "notcontains") { parts << col + " NOT LIKE ? ESCAPE '\\'"; b.binds << "%" + likeEscape(r.v) + "%"; }
            else if (op == "startswith")  { parts << col + " LIKE ? ESCAPE '\\'"; b.binds << likeEscape(r.v) + "%"; }
            else { b.error = QStringLiteral("Unknown test for %1.").arg(f); return b; }
        } else if (f == "year") {
            bool ok = false;
            if (op == "between") {
                const QStringList ab = r.v.split('-');
                bool o1 = false, o2 = false;
                const qint64 lo = ab.size() == 2 ? num(ab[0], &o1) : 0, hi = ab.size() == 2 ? num(ab[1], &o2) : 0;
                if (!o1 || !o2 || lo > hi) { b.error = QStringLiteral("Year range looks like 1990-1999."); return b; }
                parts << "(t.year BETWEEN ? AND ?)"; b.binds << lo << hi;
            } else {
                const qint64 n = num(r.v, &ok);
                if (!ok || n < 1000 || n > 3000) { b.error = QStringLiteral("Year must be a four-digit number."); return b; }
                if (op == "is") parts << "t.year = ?"; else if (op == "gt") parts << "t.year > ?";
                else if (op == "lt") parts << "(t.year < ? AND t.year > 0)";
                else { b.error = QStringLiteral("Unknown test for year."); return b; }
                b.binds << n;
            }
        } else if (f == "plays") {
            bool ok = false; const qint64 n = num(r.v, &ok);
            if (!ok || n < 0) { b.error = QStringLiteral("Plays must be a number."); return b; }
            const QString e = "COALESCE(p.n, 0)";
            if (op == "is") parts << e + " = ?"; else if (op == "gt") parts << e + " > ?"; else if (op == "lt") parts << e + " < ?";
            else { b.error = QStringLiteral("Unknown test for plays."); return b; }
            b.binds << n;
        } else if (f == "loved") {
            const QString v = r.v.toLower();
            if (op != "is" || (v != "yes" && v != "no")) { b.error = QStringLiteral("Loved is yes or no."); return b; }
            parts << (v == "yes" ? "l.path IS NOT NULL" : "l.path IS NULL");
        } else if (f == "added") {
            bool ok = false; const qint64 n = num(r.v, &ok);
            if (!ok || n < 0 || n > 36500) { b.error = QStringLiteral("Days must be a number."); return b; }
            if (op == "within") parts << "t.mtime >= strftime('%s','now') - ? * 86400";
            else if (op == "older") parts << "t.mtime < strftime('%s','now') - ? * 86400";
            else { b.error = QStringLiteral("Unknown test for added."); return b; }
            b.binds << n;
        } else { b.error = QStringLiteral("Unknown field %1.").arg(f); return b; }
    }
    if (parts.isEmpty()) { b.error = QStringLiteral("Add at least one rule."); return b; }
    b.where = "(" + parts.join(d.all ? " AND " : " OR ") + ")";
    if (d.sort == "artist") b.order = "t.artist COLLATE NOCASE, t.album COLLATE NOCASE, t.title COLLATE NOCASE";
    else if (d.sort == "recent") b.order = "t.mtime DESC";
    else if (d.sort == "plays") b.order = "COALESCE(p.n, 0) DESC, t.title COLLATE NOCASE";
    else if (d.sort == "year") b.order = "t.year DESC, t.title COLLATE NOCASE";
    else b.order = "t.title COLLATE NOCASE";
    b.limit = d.limit;
    return b;
}

// One line for the playlists page: "Artist contains aur · Year 1990-1999 (all)".
inline QString summary(const Def &d)
{
    static const QHash<QString, QString> ops = {
        {"is", "is"}, {"isnot", "is not"}, {"contains", "contains"}, {"notcontains", "does not contain"},
        {"startswith", "starts with"}, {"gt", ">"}, {"lt", "<"}, {"between", ""}, {"within", "in the last"}, {"older", "older than"} };
    QStringList s;
    for (const Rule &r : d.rules) {
        QString f = r.f; if (!f.isEmpty()) f[0] = f[0].toUpper();
        s << (f + " " + ops.value(r.op, r.op) + " " + r.v + (r.f == "added" ? " days" : "")).simplified();
    }
    return s.join(d.all ? QStringLiteral("  ·  ") : QStringLiteral("  or  "));
}

} // namespace smart
