// Regression test for the 12-09 Media core dump (M-16).
//
// What happened: the app was closed while its library scan was blocked in
// SQLite's busy wait (a second copy of the player held the library's write
// lock). ~MediaEngine waited 3 s, then ~QObject deleted the still-running scan
// QThread and Qt aborted: "QThread: Destroyed while thread '' is still
// running", SIGABRT, core dump.
//
// This test rebuilds exactly that state with the real MediaEngine and a real
// library.db, in a throw-away HOME:
//   1. a Music folder of new WAV files, so the scan has rows to write;
//   2. a second connection that holds the write lock (BEGIN IMMEDIATE), as the
//      other player did, so the scan's first batch blocks in the busy wait;
//   3. delete the engine while the scan is blocked.
// Before the fix the process aborts in step 3 (exit 134). After it, the engine
// stops the scan in well under a second, nothing is removed from the library,
// and the process carries on.
//
//   nyxus-media-scanstoptest <empty scratch dir>
// Exit 0 = PASS. Never touches the real HOME; refuses a non-empty directory.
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

static int fails = 0;
#define CHECK(cond, msg) do { if (cond) std::printf("ok   %s\n", msg); \
    else { std::printf("FAIL %s\n", msg); ++fails; } } while (0)

// 0.25 s of 440 Hz, 16-bit mono 8 kHz: a real file TagLib reads (duration,
// audio properties), small enough to write 300 of in a blink.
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

int main(int argc, char **argv)
{
    if (argc < 2) { std::fprintf(stderr, "usage: %s <empty scratch dir>\n", argv[0]); return 2; }
    const QString base = QDir(QString::fromLocal8Bit(argv[1])).absolutePath();
    QDir().mkpath(base);
    if (!QDir(base).isEmpty()) { std::fprintf(stderr, "refusing: %s is not empty\n", argv[1]); return 2; }
    const QString home = base + QStringLiteral("/home");
    QDir().mkpath(home + QStringLiteral("/Music/Album"));
    // Everything the engine resolves goes under the throw-away HOME.
    qputenv("HOME", QFile::encodeName(home));
    qputenv("XDG_DATA_HOME", QFile::encodeName(home + QStringLiteral("/.local/share")));
    qputenv("XDG_CACHE_HOME", QFile::encodeName(home + QStringLiteral("/.cache")));
    qputenv("XDG_CONFIG_HOME", QFile::encodeName(home + QStringLiteral("/.config")));
    qputenv("QT_QPA_PLATFORM", "offscreen");

    for (int i = 0; i < 300; ++i)
        if (!writeWav(home + QStringLiteral("/Music/Album/tone-%1.wav").arg(i, 3, 10, QLatin1Char('0')), i)) {
            std::fprintf(stderr, "cannot write test audio\n"); return 2;
        }

    QGuiApplication app(argc, argv);
    auto *engine = new MediaEngine;
    const QString db = engine->property("dbPath").toString();
    CHECK(db.startsWith(home), "library.db is inside the throw-away HOME");

    // Rows the library already holds for files that are not on disk. A scan
    // that completes removes them; a scan that is stopped must not.
    QSqlDatabase blocker = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), QStringLiteral("blocker"));
    blocker.setDatabaseName(db);
    if (!blocker.open()) { std::fprintf(stderr, "blocker open: %s\n", qPrintable(blocker.lastError().text())); return 2; }
    {
        QSqlQuery q(blocker);
        for (int i = 0; i < 5; ++i)
            q.exec(QStringLiteral("INSERT INTO tracks(path,title,mtime,size) VALUES('%1/gone-%2.flac','gone',1,1)")
                       .arg(home).arg(i));
    }
    // Hold the write lock, as the second copy of the player did on 12-09.
    QSqlQuery lock(blocker);
    CHECK(lock.exec(QStringLiteral("BEGIN IMMEDIATE")), "second connection holds the library write lock");

    engine->scan({home + QStringLiteral("/Music")});
    // The scan reads 250 new files' tags, then blocks on its first write.
    QElapsedTimer t; t.start();
    while (t.elapsed() < 2500) { app.processEvents(); QThread::msleep(20); }
    CHECK(engine->property("scanning").toBool(), "scan is running (blocked in the busy wait) when the app closes");

    // The close. Before the fix: SIGABRT here, about 3 s in.
    QElapsedTimer stop; stop.start();
    delete engine;
    const qint64 ms = stop.elapsed();
    std::printf("     engine deleted in %lld ms\n", static_cast<long long>(ms));
    CHECK(ms < 1500, "a scan stuck on the write lock stops within 1.5 s of the close");

    lock.exec(QStringLiteral("ROLLBACK"));
    {
        QSqlQuery q(blocker);
        q.exec(QStringLiteral("SELECT COUNT(*) FROM tracks WHERE title='gone'"));
        const int gone = q.next() ? q.value(0).toInt() : -1;
        CHECK(gone == 5, "the stopped scan removed nothing from the library");
        q.exec(QStringLiteral("PRAGMA integrity_check"));
        CHECK(q.next() && q.value(0).toString() == QLatin1String("ok"), "library.db integrity_check = ok");
    }

    // The same engine code, unblocked, still scans to the end (no regression).
    auto *again = new MediaEngine;
    bool finished = false; int changed = -1;
    QObject::connect(again, &MediaEngine::scanFinished, [&](int c) { finished = true; changed = c; });
    again->scan({home + QStringLiteral("/Music")});
    t.restart();
    while (!finished && t.elapsed() < 20000) { app.processEvents(); QThread::msleep(10); }
    CHECK(finished && changed == 300, "unblocked rescan reads all 300 files");
    {
        QSqlQuery q(blocker);
        q.exec(QStringLiteral("SELECT COUNT(*) FROM tracks WHERE title='gone'"));
        CHECK(q.next() && q.value(0).toInt() == 0, "a completed scan still drops tracks whose files are gone");
    }
    // Let the finished scan thread wind down, then close normally.
    t.restart();
    while (t.elapsed() < 300) { app.processEvents(); QThread::msleep(10); }
    delete again;
    blocker.close();

    std::printf(fails ? "FAIL (%d)\n" : "PASS\n", fails);
    return fails ? 1 : 0;
}
