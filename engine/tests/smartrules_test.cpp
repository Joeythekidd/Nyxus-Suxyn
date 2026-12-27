// Unit test for smart playlist rules (Qt Core only). Also runs the SQL against an in-memory SQLite.
#include "../src/smartrules.h"
#include <QCoreApplication>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QSqlError>
#include <cstdio>
static int fails = 0;
#define CHECK(c) do { if (!(c)) { std::printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); ++fails; } } while (0)

static QStringList run(QSqlDatabase &db, const smart::Def &d, QString *err = nullptr)
{
    const smart::Built b = smart::build(d);
    if (err) *err = b.error;
    if (!b.error.isEmpty()) return {};
    QSqlQuery q(db);
    QString sql = "SELECT t.title FROM tracks t LEFT JOIN loved l ON l.path=t.path "
                  "LEFT JOIN (SELECT path, COUNT(*) AS n FROM plays GROUP BY path) p ON p.path=t.path WHERE " + b.where + " ORDER BY " + b.order;
    if (b.limit) sql += " LIMIT " + QString::number(b.limit);
    q.prepare(sql);
    for (const auto &v : b.binds) q.addBindValue(v);
    if (!q.exec()) { std::printf("SQL ERROR %s\n", qPrintable(q.lastError().text())); ++fails; return {}; }
    QStringList out; while (q.next()) out << q.value(0).toString();
    return out;
}
int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QSqlDatabase db = QSqlDatabase::addDatabase("QSQLITE");
    db.setDatabaseName(":memory:"); CHECK(db.open());
    QSqlQuery q(db);
    q.exec("CREATE TABLE tracks(path TEXT PRIMARY KEY,title TEXT,artist TEXT,album TEXT,genre TEXT,year INTEGER,mtime INTEGER)");
    q.exec("CREATE TABLE loved(path TEXT PRIMARY KEY)"); q.exec("CREATE TABLE plays(path TEXT, played_at INTEGER)");
    q.exec("INSERT INTO tracks VALUES('a','Alpha','Aurora Vale','Daybreak','Ambient',1995,strftime('%s','now'))");
    q.exec("INSERT INTO tracks VALUES('b','Beta','Aurora Vale','Daybreak','Ambient',2003,strftime('%s','now')-86400*400)");
    q.exec("INSERT INTO tracks VALUES('c','Gamma','Basalt Choir','Monolith','Electronic',1999,strftime('%s','now')-86400*3)");
    q.exec("INSERT INTO tracks VALUES('d','100% Real_Deal','Cinder','Kiln','Rock',0,strftime('%s','now'))");
    q.exec("INSERT INTO loved VALUES('c')"); q.exec("INSERT INTO plays VALUES('a',1)"); q.exec("INSERT INTO plays VALUES('a',2)"); q.exec("INSERT INTO plays VALUES('c',3)");
    auto def = [](const char *json) { return smart::parse(json); };
    CHECK(run(db, def(R"({"rules":[{"f":"artist","op":"contains","v":"aur"}]})")) == QStringList({"Alpha","Beta"}));
    CHECK(run(db, def(R"({"all":false,"rules":[{"f":"genre","op":"is","v":"rock"},{"f":"loved","op":"is","v":"yes"}]})")) == QStringList({"100% Real_Deal","Gamma"}));
    CHECK(run(db, def(R"({"rules":[{"f":"year","op":"between","v":"1990-1999"}]})")) == QStringList({"Alpha","Gamma"}));
    CHECK(run(db, def(R"({"rules":[{"f":"year","op":"lt","v":"2000"}]})")) == QStringList({"Alpha","Gamma"}));   // unknown year (0) never matches
    CHECK(run(db, def(R"({"rules":[{"f":"plays","op":"gt","v":"1"}]})")) == QStringList({"Alpha"}));
    CHECK(run(db, def(R"({"rules":[{"f":"plays","op":"is","v":"0"}]})")) == QStringList({"100% Real_Deal","Beta"}));
    CHECK(run(db, def(R"({"rules":[{"f":"added","op":"within","v":"30"}]})")) == QStringList({"100% Real_Deal","Alpha","Gamma"}));
    CHECK(run(db, def(R"({"rules":[{"f":"added","op":"older","v":"365"}]})")) == QStringList({"Beta"}));
    CHECK(run(db, def(R"({"rules":[{"f":"title","op":"contains","v":"100%"}]})")) == QStringList({"100% Real_Deal"}));  // % is literal
    CHECK(run(db, def(R"({"rules":[{"f":"title","op":"contains","v":"R_al"}]})")).isEmpty());                         // _ is literal
    CHECK(run(db, def(R"({"sort":"year","limit":1,"rules":[{"f":"artist","op":"startswith","v":"a"}]})")) == QStringList({"Beta"}));
    CHECK(run(db, def(R"({"rules":[{"f":"artist","op":"is","v":"x' OR '1'='1"}]})")).isEmpty());                     // injection is just text
    QString e;
    run(db, def(R"({"rules":[]})"), &e); CHECK(!e.isEmpty());
    run(db, def(R"({"rules":[{"f":"year","op":"is","v":"abc"}]})"), &e); CHECK(!e.isEmpty());
    run(db, def(R"({"rules":[{"f":"bogus","op":"is","v":"1"}]})"), &e); CHECK(!e.isEmpty());
    run(db, def(R"({"rules":[{"f":"artist","op":"is","v":""}]})"), &e); CHECK(!e.isEmpty());
    // round trip
    const smart::Def d = def(R"({"all":false,"sort":"plays","limit":25,"rules":[{"f":"year","op":"gt","v":"1990"}]})");
    const smart::Def d2 = smart::parse(smart::toJson(d));
    CHECK(!d2.all && d2.sort == "plays" && d2.limit == 25 && d2.rules.size() == 1 && d2.rules[0].v == "1990");
    CHECK(smart::summary(d).contains("Year"));
    std::printf(fails ? "SMARTTEST FAIL (%d)\n" : "SMARTTEST PASS\n", fails);
    return fails ? 1 : 0;
}
