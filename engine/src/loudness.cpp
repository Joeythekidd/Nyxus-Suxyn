#include "loudness.h"
#include "library.h"

#include <QDateTime>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QStandardPaths>
#include <QDebug>
#include <cmath>

namespace {
const char *kConn = "nyxus-loudness";

QString tool(const char *name)
{
    return QStandardPaths::findExecutable(QString::fromLatin1(name));
}
} // namespace

// ── parsing ──────────────────────────────────────────────────────────
bool LoudnessScanner::parse(const QString &log, LoudnessInfo &out)
{
    static const QRegularExpression reI(QStringLiteral("^\\s*I:\\s+(-?[0-9.]+|-inf) LUFS"),
                                        QRegularExpression::MultilineOption);
    static const QRegularExpression rePeak(QStringLiteral("^\\s*Peak:\\s+(-?[0-9.]+|-inf) dBFS"),
                                           QRegularExpression::MultilineOption);
    static const QRegularExpression reDur(QStringLiteral("Duration: (\\d+):(\\d+):(\\d+(?:\\.\\d+)?)"));
    static const QRegularExpression reTime(QStringLiteral("time=(\\d+):(\\d+):(\\d+(?:\\.\\d+)?)"));
    static const QRegularExpression reSs(QStringLiteral("silence_start: (-?[0-9.]+)"));
    static const QRegularExpression reSe(QStringLiteral("silence_end: (-?[0-9.]+)"));
    static const QRegularExpression reTag(QStringLiteral("^\\s*REPLAYGAIN_TRACK_GAIN\\s*:"),
                                          QRegularExpression::MultilineOption | QRegularExpression::CaseInsensitiveOption);

    // The summary is the LAST "I:" (per-frame logging is off, but be safe).
    QRegularExpressionMatch mI, mP;
    for (auto it = reI.globalMatch(log); it.hasNext();) mI = it.next();
    for (auto it = rePeak.globalMatch(log); it.hasNext();) mP = it.next();
    if (!mI.hasMatch() || !mP.hasMatch()) return false;
    const QString i = mI.captured(1), p = mP.captured(1);
    out.lufs = i == QLatin1String("-inf") ? -70.0 : i.toDouble();
    out.peakDb = p == QLatin1String("-inf") ? -96.0 : p.toDouble();
    out.hasTags = reTag.match(log).hasMatch();

    auto hms = [](const QRegularExpressionMatch &m) {
        return m.captured(1).toDouble() * 3600 + m.captured(2).toDouble() * 60 + m.captured(3).toDouble();
    };
    // Decoded length: the final progress line is exact; the container's
    // Duration header is the fallback.
    double dur = 0;
    for (auto it = reTime.globalMatch(log); it.hasNext();) dur = hms(it.next());
    if (dur <= 0) { const auto m = reDur.match(log); if (m.hasMatch()) dur = hms(m); }
    out.duration = dur;

    // Silences in file order: pair each start with the end that follows.
    struct Span { double s, e; };
    QVector<Span> spans;
    const QStringList lines = log.split(QLatin1Char('\n'));
    double open = -1;
    for (const QString &l : lines) {
        const auto ms = reSs.match(l);
        if (ms.hasMatch()) { open = std::max(0.0, ms.captured(1).toDouble()); continue; }
        const auto me = reSe.match(l);
        if (me.hasMatch() && open >= 0) { spans.push_back({open, me.captured(1).toDouble()}); open = -1; }
    }
    if (open >= 0) spans.push_back({open, dur > 0 ? dur : open});

    out.leadEnd = 0;
    out.tailStart = -1;
    if (!spans.isEmpty()) {
        if (spans.first().s <= 0.05) out.leadEnd = spans.first().e;
        const Span &last = spans.last();
        if (dur > 0 && last.e >= dur - 0.15 && last.s > out.leadEnd) out.tailStart = last.s;
    }
    // A file that is silence from start to end has no music to align to.
    if (dur > 0 && out.leadEnd >= dur - 0.15) { out.leadEnd = 0; out.tailStart = -1; }
    out.valid = true;
    return true;
}

bool LoudnessScanner::measure(const QString &path, LoudnessInfo &out, const QAtomicInt *stop)
{
    const QString ffmpeg = tool("ffmpeg");
    if (ffmpeg.isEmpty()) return false;
    QStringList args{QStringLiteral("-nostdin"), QStringLiteral("-hide_banner"),
                     QStringLiteral("-i"), path, QStringLiteral("-map"), QStringLiteral("0:a:0"),
                     QStringLiteral("-af"),
                     QStringLiteral("ebur128=peak=sample:framelog=quiet,silencedetect=noise=-50dB:d=0.4"),
                     QStringLiteral("-f"), QStringLiteral("null"), QStringLiteral("-")};
    // Background work: lowest CPU priority and idle-class disk I/O, so a scan
    // never competes with the music, the shell or a game.
    QString prog = ffmpeg;
    const QString nice = tool("nice"), ionice = tool("ionice");
    if (!ionice.isEmpty()) { args.prepend(prog); args.prepend(QStringLiteral("-c3")); prog = ionice; }
    if (!nice.isEmpty()) { args.prepend(prog); args.prepend(QStringLiteral("19")); args.prepend(QStringLiteral("-n")); prog = nice; }

    QProcess p;
    p.setProcessChannelMode(QProcess::MergedChannels);
    p.start(prog, args, QIODevice::ReadOnly);
    if (!p.waitForStarted(5000)) return false;
    QByteArray log;
    // A three-hour mix decodes in about a minute; anything past ten is stuck.
    QDeadlineTimer dl(10 * 60 * 1000);
    while (p.state() != QProcess::NotRunning && !dl.hasExpired()) {
        // The app is closing: a long mix can take a minute to decode, far
        // past the 15 s the scanner's destructor waits for this thread.
        if (stop && stop->loadRelaxed()) { p.kill(); p.waitForFinished(2000); return false; }
        p.waitForReadyRead(500);
        log += p.readAll();
        if (log.size() > 4 * 1024 * 1024) log = log.right(1024 * 1024);
    }
    if (p.state() != QProcess::NotRunning) { p.kill(); p.waitForFinished(2000); return false; }
    log += p.readAll();
    if (p.exitStatus() != QProcess::NormalExit || p.exitCode() != 0) return false;
    return parse(QString::fromUtf8(log), out);
}

// ── scanner (GUI side) ───────────────────────────────────────────────
LoudnessScanner::LoudnessScanner(const QString &dbPath, QObject *parent)
    : QObject(parent), m_dbPath(dbPath)
{
    m_available = !tool("ffmpeg").isEmpty() && !dbPath.isEmpty();
    if (!m_available) { qWarning() << "LoudnessScanner: ffmpeg not found, ReplayGain scan disabled"; return; }
    m_background = !qEnvironmentVariableIsSet("NYXUS_MEDIA_NO_LOUDNESS_SCAN");
    m_worker = new LoudnessWorker(this, dbPath);
    m_worker->setBackground(m_background);
    connect(m_worker, &LoudnessWorker::scanned, this, [this](const QString &path) {
        // Album figures of the file's siblings move too; the cache is cheap.
        m_cache.clear();
        emit scanned(path);
    }, Qt::QueuedConnection);
    connect(m_worker, &LoudnessWorker::progress, this, &LoudnessScanner::progressChanged, Qt::QueuedConnection);
    m_worker->start(QThread::IdlePriority);
}

LoudnessScanner::~LoudnessScanner()
{
    if (m_worker) {
        m_worker->shutdown();
        // Deleting a QThread that is still running aborts the process (the
        // 12-09 Media core dump, from the library scan). An ffmpeg measure
        // that outlives the wait is left to end with the process instead.
        if (m_worker->wait(15000)) {
            delete m_worker;
        } else {
            qWarning("LoudnessScanner: worker still busy after 15 s; leaving it to finish with the process");
            m_worker->setParent(nullptr);
        }
        m_worker = nullptr;
    }
}

void LoudnessScanner::setBackground(bool on)
{
    m_background = on;
    if (m_worker) m_worker->setBackground(on);
}

void LoudnessScanner::prioritize(const QStringList &paths)
{
    if (!m_worker) return;
    QStringList need;
    for (const QString &p : paths) if (!p.isEmpty() && !info(p).valid) need << p;
    if (!need.isEmpty()) m_worker->prioritize(need);
}

LoudnessInfo LoudnessScanner::info(const QString &path)
{
    if (path.isEmpty()) return {};
    auto it = m_cache.constFind(path);
    if (it != m_cache.constEnd()) return *it;
    LoudnessInfo li;
    QSqlDatabase &db = sharedLibrary().db();
    if (db.isOpen()) {
        const QFileInfo fi(path);
        QSqlQuery q(db);
        q.prepare("SELECT lufs, peak, duration, lead_end, tail_start, has_tags, mtime, size, ok "
                  "FROM loudness WHERE path=?");
        q.addBindValue(path);
        if (q.exec() && q.next() && q.value(8).toInt() == 1
            && q.value(6).toLongLong() == fi.lastModified().toSecsSinceEpoch()
            && q.value(7).toLongLong() == fi.size()) {
            li.valid = true;
            li.lufs = q.value(0).toDouble();
            li.peakDb = q.value(1).toDouble();
            li.duration = q.value(2).toDouble();
            li.leadEnd = q.value(3).toDouble();
            li.tailStart = q.value(4).toDouble();
            li.hasTags = q.value(5).toBool();
            // Album: duration-weighted mean ENERGY of the album's measured
            // tracks (the same thing a whole-album R128 pass converges to).
            QSqlQuery a(db);
            a.prepare("SELECT l.lufs, l.duration, l.peak FROM tracks t "
                      "JOIN tracks s ON s.album = t.album COLLATE NOCASE AND s.artist = t.artist COLLATE NOCASE "
                      "JOIN loudness l ON l.path = s.path AND l.ok = 1 "
                      "WHERE t.path = ? AND TRIM(COALESCE(t.album,'')) <> '' "
                      "AND LOWER(t.album) NOT IN ('unknown album','unknown')");
            a.addBindValue(path);
            double e = 0, w = 0, pk = -96;
            int n = 0;
            if (a.exec()) {
                while (a.next()) {
                    const double d = std::max(1.0, a.value(1).toDouble());
                    e += d * std::pow(10.0, a.value(0).toDouble() / 10.0);
                    w += d;
                    pk = std::max(pk, a.value(2).toDouble());
                    ++n;
                }
            }
            if (n >= 2 && w > 0) {
                li.album = true;
                li.albumLufs = 10.0 * std::log10(e / w);
                li.albumPeakDb = pk;
            }
        }
    }
    m_cache.insert(path, li);
    return li;
}

// ── worker ───────────────────────────────────────────────────────────
LoudnessWorker::LoudnessWorker(LoudnessScanner *owner, QString dbPath)
    : m_owner(owner), m_dbPath(std::move(dbPath)) {}

void LoudnessWorker::prioritize(const QStringList &paths)
{
    QMutexLocker l(&m_mx);
    for (auto it = paths.crbegin(); it != paths.crend(); ++it) {
        m_priority.removeAll(*it);
        m_priority.prepend(*it);
    }
    m_wake.wakeAll();
}

void LoudnessWorker::setBackground(bool on)
{
    QMutexLocker l(&m_mx);
    m_background = on;
    m_dirty = true;
    m_wake.wakeAll();
}

void LoudnessWorker::shutdown()
{
    m_stop.storeRelaxed(1);
    QMutexLocker l(&m_mx);
    m_quit = true;
    m_wake.wakeAll();
}

void LoudnessWorker::run()
{
    {
        QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), QLatin1String(kConn));
        db.setDatabaseName(m_dbPath);
        db.setConnectOptions(QStringLiteral("QSQLITE_BUSY_TIMEOUT=5000"));
        if (!db.open()) { qWarning() << "LoudnessWorker: cannot open" << m_dbPath; return; }
        Library::ensureSchema(db);

        auto counts = [&] {
            QSqlQuery c(db);
            if (c.exec("SELECT (SELECT COUNT(*) FROM tracks), "
                       "(SELECT COUNT(*) FROM loudness l JOIN tracks t ON t.path = l.path)") && c.next()) {
                m_owner->m_total.storeRelaxed(c.value(0).toInt());
                m_owner->m_measured.storeRelaxed(c.value(1).toInt());
                emit progress();
            }
        };
        counts();

        QStringList pending;
        for (;;) {
            QString path;
            bool fromPriority = false;
            {
                QMutexLocker l(&m_mx);
                for (;;) {
                    if (m_quit) break;
                    if (!m_priority.isEmpty()) { path = m_priority.takeFirst(); fromPriority = true; break; }
                    if (m_background) {
                        if (m_dirty || pending.isEmpty()) {
                            m_dirty = false;
                            l.unlock();
                            pending.clear();
                            QSqlQuery q(db);
                            q.exec("SELECT t.path FROM tracks t LEFT JOIN loudness l ON l.path = t.path "
                                   "WHERE l.path IS NULL OR l.mtime IS NOT t.mtime OR l.size IS NOT t.size "
                                   "LIMIT 256");
                            while (q.next()) pending << q.value(0).toString();
                            l.relock();
                            if (m_quit) break;
                            if (!m_priority.isEmpty()) continue;
                        }
                        if (!pending.isEmpty()) { path = pending.takeFirst(); break; }
                    }
                    // Nothing to do: sleep until asked (or re-check hourly
                    // for files a library rescan added).
                    if (!m_wake.wait(&m_mx, 3600 * 1000)) m_dirty = true;
                }
                if (m_quit) break;
            }

            const QFileInfo fi(path);
            if (!fi.isFile()) continue;
            const qint64 mtime = fi.lastModified().toSecsSinceEpoch(), size = fi.size();
            if (fromPriority) {
                QSqlQuery chk(db);
                chk.prepare("SELECT 1 FROM loudness WHERE path=? AND mtime=? AND size=?");
                chk.addBindValue(path); chk.addBindValue(mtime); chk.addBindValue(size);
                if (chk.exec() && chk.next()) continue;      // already measured
            }
            m_owner->m_busy.storeRelaxed(1);
            LoudnessInfo li;
            const bool ok = LoudnessScanner::measure(path, li, &m_stop);
            m_owner->m_busy.storeRelaxed(0);
            if (m_stop.loadRelaxed()) break;   // cut short, not failed: never record it as ok=0
            QSqlQuery ins(db);
            ins.prepare("INSERT OR REPLACE INTO loudness(path, mtime, size, lufs, peak, duration, lead_end, "
                        "tail_start, has_tags, scanned_at, ok) VALUES(?,?,?,?,?,?,?,?,?,?,?)");
            ins.addBindValue(path); ins.addBindValue(mtime); ins.addBindValue(size);
            ins.addBindValue(li.lufs); ins.addBindValue(li.peakDb); ins.addBindValue(li.duration);
            ins.addBindValue(li.leadEnd); ins.addBindValue(li.tailStart); ins.addBindValue(li.hasTags ? 1 : 0);
            ins.addBindValue(QDateTime::currentSecsSinceEpoch()); ins.addBindValue(ok ? 1 : 0);
            if (!ins.exec()) qWarning() << "LoudnessWorker: write failed" << ins.lastError().text();
            m_owner->m_measured.fetchAndAddRelaxed(1);
            emit scanned(path);
            emit progress();
        }
    }
    QSqlDatabase::removeDatabase(QLatin1String(kConn));
}
