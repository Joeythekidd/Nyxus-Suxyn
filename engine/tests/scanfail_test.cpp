// Regression tests for the two scan defects the 12-11 checker found (round 2).
//
//   A. A scan whose writes really fail (library write lock held by another
//      process for the whole scan) used to report success and never retry.
//      Now it reports scanFailed, removes nothing, and retries with backoff
//      until the lock clears.
//   B. An unreadable subfolder (chmod 000) used to look empty to the file walk,
//      and the "files that are gone" step then deleted its tracks. Now rows are
//      only dropped when their parent folder is readable and the file is gone,
//      a root whose walk had an error is left alone, and a scan that would
//      remove >20% of a root's rows in one go refuses.
//
//   nyxus-media-scanfailtest <empty scratch dir>      Exit 0 = PASS.
// Throw-away HOME only; refuses a non-empty directory. Builds against the old
// engine too (without -DHAVE_SCANFAILED), where it FAILS.
#include "mediaengine.h"

#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QGuiApplication>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QThread>

#include <cmath>
#include <cstdio>
#include <sys/stat.h>
#include <unistd.h>

static int fails = 0;
#define CHECK(cond, msg) do { if (cond) std::printf("ok   %s\n", msg); \
    else { std::printf("FAIL %s\n", msg); ++fails; } } while (0)

static bool writeWav(const QString &path, int n)
{
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly)) return false;
    const quint32 rate = 8000, frames = rate / 4, data = frames * 2;
    auto u32 = [&](quint32 v) { f.write(reinterpret_cast<const char *>(&v), 4); };
    auto u16 = [&](quint16 v) { f.write(reinterpret_cast<const char *>(&v), 2); };
    f.write("RIFF"); u32(36 + data); f.write("WAVE");
    f.write("fmt "); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16);
    f.write("data"); u32(data);
    for (quint32 i = 0; i < frames; ++i)
        u16(quint16(qint16(3000 * std::sin(2 * M_PI * (440 + n) * i / rate))));
    return true;
}


static int countRows(QSqlDatabase &db, const QString &like = QStringLiteral("%"))
{
    QSqlQuery q(db);
    q.prepare("SELECT COUNT(*) FROM tracks WHERE path LIKE ?");
    q.addBindValue(like);
    return q.exec() && q.next() ? q.value(0).toInt() : -1;
}

int main(int argc, char **argv)
{
    if (argc < 2) { std::fprintf(stderr, "usage: %s <empty scratch dir>\n", argv[0]); return 2; }
    const QString base = QDir(QString::fromLocal8Bit(argv[1])).absolutePath();
    QDir().mkpath(base);
    if (!QDir(base).isEmpty()) { std::fprintf(stderr, "refusing: %s is not empty\n", argv[1]); return 2; }
    const QString home = base + QStringLiteral("/home");
    const QString music = home + QStringLiteral("/Music");
    QDir().mkpath(music + QStringLiteral("/A"));
    QDir().mkpath(music + QStringLiteral("/B"));
    qputenv("HOME", QFile::encodeName(home));
    qputenv("XDG_DATA_HOME", QFile::encodeName(home + QStringLiteral("/.local/share")));
    qputenv("XDG_CACHE_HOME", QFile::encodeName(home + QStringLiteral("/.cache")));
    qputenv("XDG_CONFIG_HOME", QFile::encodeName(home + QStringLiteral("/.config")));
    qputenv("QT_QPA_PLATFORM", "offscreen");

    // 300 files in A (more than one 250-row batch), 60 in B.
    for (int i = 0; i < 300; ++i) writeWav(music + QStringLiteral("/A/a-%1.wav").arg(i, 3, 10, QLatin1Char('0')), i);
    for (int i = 0; i < 60; ++i)  writeWav(music + QStringLiteral("/B/b-%1.wav").arg(i, 3, 10, QLatin1Char('0')), 400 + i);

    QGuiApplication app(argc, argv);
    auto *engine = new MediaEngine;
    const QString dbPath = engine->property("dbPath").toString();
    CHECK(dbPath.startsWith(home), "library.db is inside the throw-away HOME");

    int finishedN = 0, failedN = 0; bool lastWillRetry = false;
    QObject::connect(engine, &MediaEngine::scanFinished, [&](int) { ++finishedN; });
    auto pump = [&](int ms) { QElapsedTimer t; t.start(); while (t.elapsed() < ms) { app.processEvents(); QThread::msleep(10); } };
    auto waitFor = [&](auto pred, int ms) { QElapsedTimer t; t.start(); while (!pred() && t.elapsed() < ms) { app.processEvents(); QThread::msleep(10); } return pred(); };

    // Baseline scan so the library holds all 360 rows.
    engine->scan({music});
    CHECK(waitFor([&] { return finishedN >= 1; }, 30000), "baseline scan finishes");
    pump(300);
    QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), QStringLiteral("checker"));
    db.setDatabaseName(dbPath);
    if (!db.open()) { std::fprintf(stderr, "db open failed\n"); return 2; }
    CHECK(countRows(db) == 360, "library holds 360 rows after the baseline scan");

    // ---- A: write lock held for the whole scan -------------------------------
    // Rows for files that are gone (outside the new files below), plus a changed
    // file so the scan has something to write.
    { QSqlQuery q(db); for (int i = 0; i < 3; ++i)
        q.exec(QStringLiteral("INSERT INTO tracks(path,title,mtime,size) VALUES('%1/A/gone-%2.flac','gone',1,1)").arg(music).arg(i)); }
    for (int i = 0; i < 300; ++i) {                      // touch every A file: all 300 need a re-read and a write
        QFile f(music + QStringLiteral("/A/a-%1.wav").arg(i, 3, 10, QLatin1Char('0')));
        f.open(QIODevice::Append); f.write("\0\0", 2);
    }
    QSqlQuery lock(db);
    CHECK(lock.exec(QStringLiteral("BEGIN IMMEDIATE")), "a second connection holds the write lock");
    const int before = countRows(db);
    finishedN = 0; failedN = 0;
    // The failure signal, bound by name so this file also builds against the old engine.
#ifdef HAVE_SCANFAILED
    QObject::connect(engine, &MediaEngine::scanFailed, [&](const QString &, bool w) { ++failedN; lastWillRetry = w; });
#endif
    engine->scan({music});
    QElapsedTimer total; total.start();
    waitFor([&] { return finishedN > 0 || failedN > 0; }, 12000);
    const qint64 firstReport = total.elapsed();
    std::printf("     first report after %lld ms (finished=%d failed=%d)\n", static_cast<long long>(firstReport), finishedN, failedN);
    CHECK(finishedN == 0, "a scan that could not write does NOT report success while the lock is held");
    CHECK(failedN >= 1, "the failed scan reports a failure (scanFailed)");
    CHECK(firstReport < 9000, "the scan gives up after one busy timeout, not one per batch");
    CHECK(countRows(db) == before, "no rows were lost while the scan was failing");
    CHECK(lastWillRetry, "the failure says it will retry");

    // Release the lock: the backoff retry must now finish the job and clear the gone rows.
    lock.exec(QStringLiteral("ROLLBACK"));
    CHECK(waitFor([&] { return finishedN > 0; }, 45000), "after the lock clears the retry completes the scan");
    pump(300);
    CHECK(countRows(db, QStringLiteral("%/gone-%")) == 0, "...and removes the rows whose files are gone");
    CHECK(countRows(db) == 360, "...leaving all 360 real rows");

    // ---- B: unreadable subfolder ----------------------------------------------
    pump(2500);   // let any pending retry timer / scan thread settle
    finishedN = 0;
    const QString bdir = music + QStringLiteral("/B");
    CHECK(::chmod(bdir.toLocal8Bit().constData(), 0000) == 0, "B/ is now chmod 000");
    const bool isRoot = (::geteuid() == 0);
    engine->scan({music});
    CHECK(waitFor([&] { return finishedN > 0; }, 30000), "scan with an unreadable subfolder finishes");
    pump(300);
    const int bRows = countRows(db, QStringLiteral("%/B/%"));
    std::printf("     rows under B/ after the scan: %d (was 60)%s\n", bRows, isRoot ? " [running as root: chmod has no effect]" : "");
    CHECK(bRows == 60, "tracks in the unreadable folder were NOT deleted");
    CHECK(countRows(db) == 360, "total row count unchanged");
    ::chmod(bdir.toLocal8Bit().constData(), 0755);

    // ---- C: the >20% guard, and a genuine small clean-out still works ----------
    pump(300);
    finishedN = 0;
    for (int i = 0; i < 3; ++i) QFile::remove(music + QStringLiteral("/B/b-%1.wav").arg(i, 3, 10, QLatin1Char('0')));
    engine->scan({music});
    CHECK(waitFor([&] { return finishedN > 0; }, 30000), "scan after deleting 3 files finishes");
    pump(300);
    CHECK(countRows(db) == 357, "3 genuinely deleted files (<20%) are removed from the library");
    pump(300);
    finishedN = 0;
    for (int i = 0; i < 150; ++i) QFile::remove(music + QStringLiteral("/A/a-%1.wav").arg(i, 3, 10, QLatin1Char('0')));
    engine->scan({music});
    CHECK(waitFor([&] { return finishedN > 0; }, 30000), "scan after deleting 150 files finishes");
    pump(300);
    CHECK(countRows(db) == 357, "a scan that would remove >20% of a root's rows refuses (rows kept)");

    pump(300);
    delete engine;
    db.close();
    std::printf(fails ? "FAIL (%d)\n" : "PASS\n", fails);
    return fails ? 1 : 0;
}
