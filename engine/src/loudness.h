#pragma once
// Nyxus Media -- loudness (ReplayGain) and silence scan.
//
// The owner's library has no ReplayGain tags (tape captures). Rather than
// rewrite 9,600 music files, the engine measures each one ONCE in the
// background -- EBU R128 integrated loudness + sample peak via ffmpeg's
// ebur128 filter, and the silent lead-in / tail via silencedetect -- and keeps
// the result in library.db (table `loudness`, additive; undo = DROP TABLE
// loudness). Music files are only ever read.
//
// Playback uses it for:
//   * ReplayGain: gain = -18 LUFS (RG2 reference) - measured loudness, capped
//     so the peak never goes over 0 dBFS. Album mode uses the duration-
//     weighted energy mean of the album's tracks. Files that DO carry tags
//     keep them (mpv reads tags itself; the scan is only the fallback).
//   * automix: fade out where the music actually stops (tailStart), start
//     the next song where its music begins (leadEnd).
//
// One file at a time, ffmpeg under nice 19 / idle I/O. Current and next
// tracks jump the line, so a song that is about to play is measured first.
#include <QObject>
#include <QString>
#include <QStringList>
#include <QThread>
#include <QMutex>
#include <QWaitCondition>
#include <QHash>
#include <QAtomicInt>

struct LoudnessInfo {
    bool valid = false;       // measured
    bool hasTags = false;     // the file carries its own REPLAYGAIN tags
    double lufs = 0;          // integrated loudness, LUFS
    double peakDb = 0;        // sample peak, dBFS
    double duration = 0;      // seconds (as decoded)
    double leadEnd = 0;       // music starts here (s); 0 = no silent lead-in
    double tailStart = -1;    // music ends here (s); -1 = no silent tail
    double albumLufs = 0;     // album loudness, if the album has >= 2 measured tracks
    double albumPeakDb = 0;
    bool album = false;
};

class LoudnessWorker;

class LoudnessScanner : public QObject {
    Q_OBJECT
public:
    static constexpr double kReference = -18.0;   // ReplayGain 2.0 reference, LUFS

    explicit LoudnessScanner(const QString &dbPath, QObject *parent = nullptr);
    ~LoudnessScanner() override;

    bool available() const { return m_available; }
    // Background pass over the whole library (also re-checks after a rescan).
    void setBackground(bool on);
    bool background() const { return m_background; }
    // These files next, ahead of the background pass.
    void prioritize(const QStringList &paths);
    // From the DB (cached). Cheap; safe to call per transition.
    LoudnessInfo info(const QString &path);
    // Total / measured counts for the UI.
    int measured() const { return m_measured.loadRelaxed(); }
    int total() const { return m_total.loadRelaxed(); }
    bool busy() const { return m_busy.loadRelaxed() != 0; }

    // Parses one ffmpeg run (exposed for tests).
    static bool parse(const QString &ffmpegLog, LoudnessInfo &out);
    // Measures one file synchronously (worker thread / tests).
    // stop: checked while ffmpeg runs; when set, ffmpeg is killed and false returned.
    static bool measure(const QString &path, LoudnessInfo &out, const QAtomicInt *stop = nullptr);

signals:
    void scanned(const QString &path);
    void progressChanged();

private:
    friend class LoudnessWorker;
    QString m_dbPath;
    bool m_available = false;
    bool m_background = true;
    LoudnessWorker *m_worker = nullptr;
    QHash<QString, LoudnessInfo> m_cache;
    QAtomicInt m_measured = 0, m_total = 0, m_busy = 0;
};

class LoudnessWorker : public QThread {
    Q_OBJECT
public:
    LoudnessWorker(LoudnessScanner *owner, QString dbPath);
    void prioritize(const QStringList &paths);
    void setBackground(bool on);
    void shutdown();
signals:
    void scanned(const QString &path);
    void progress();
protected:
    void run() override;
private:
    LoudnessScanner *m_owner;
    QString m_dbPath;
    QMutex m_mx;
    QWaitCondition m_wake;
    QStringList m_priority;
    bool m_background = true;
    bool m_quit = false;
    QAtomicInt m_stop{0};    // m_quit for the ffmpeg wait, which runs without m_mx
    bool m_dirty = true;     // re-query the pending list
};
