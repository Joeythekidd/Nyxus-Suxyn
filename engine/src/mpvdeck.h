#pragma once
// Nyxus Media -- one libmpv player ("deck").
//
// Sound engine v2 (2026-12-02). QMediaPlayer could not do gapless playback
// (the next file was only opened after EndOfMedia), ReplayGain, crossfade or
// output-device choice. libmpv does the first three natively and lists the
// PipeWire sinks, so Playback now drives two of these:
//
//   * gapless: the active deck holds [current, next] in its own playlist and
//     mpv's gapless-audio joins them sample-exact; prefetch-playlist opens the
//     next file early.
//   * crossfade / automix: the idle deck starts the next song while the active
//     one fades out (equal-power curve driven by Playback).
//
// The deck is deliberately thin: it converts calls into mpv commands and mpv
// events into Qt signals on the GUI thread. All queue logic stays in Playback.
#include <QObject>
#include <QString>
#include <QVariant>
#include <QVariantList>
#include <QVariantMap>
#include <QAtomicInt>

struct mpv_handle;

class MpvDeck : public QObject {
    Q_OBJECT
public:
    // mpv's end-file reasons, as delivered by endFile().
    enum EndReason { Eof = 0, Stop = 2, Quit = 3, Error = 4, Redirect = 5 };

    explicit MpvDeck(const QString &name, bool watchDevices, QObject *parent = nullptr);
    ~MpvDeck() override;

    bool ok() const { return m_mpv != nullptr; }
    QString name() const { return m_name; }

    // Replaces the deck's playlist with one file. `fileOpts` are mpv per-file
    // options (start, replaygain-fallback, ...). Returns the playlist entry
    // id, or -1 when mpv refused the command.
    qint64 load(const QString &path, bool paused, const QVariantMap &fileOpts);
    // Appends a file behind the current one (the gapless "next").
    qint64 append(const QString &path, const QVariantMap &fileOpts);
    // Removes the playlist entry with that id (no-op if it is gone).
    void removeEntry(qint64 id);
    // Removes every entry except the one playing.
    void clearQueued();
    void stop();

    void setPaused(bool p);
    bool paused() const { return m_paused; }
    bool idle() const { return m_idle; }
    bool hasFile() const { return m_hasFile; }
    qint64 currentEntry() const { return m_curEntry; }

    // Exact seek, seconds.
    void seek(double sec);
    // Last observed values (cheap; updated by mpv property events).
    double position() const { return m_pos; }
    double duration() const { return m_dur; }
    // Asks mpv now (thread-safe synchronous read) -- used by the crossfade
    // ramp, which must not lag a property event behind.
    double positionNow() const;

    // Linear amplitude 0..1 (1 = unity). mpv's volume scale is cubic, so this
    // converts: volume = 100 * cbrt(amplitude).
    void setAmplitude(double a);
    double amplitude() const { return m_amp; }

    void setOption(const char *name, const QVariant &value);
    QVariant property(const char *name) const;
    void setFileLocal(const char *name, const QVariant &value);

    QVariantList devices() const { return m_devices; }

signals:
    void startFile(qint64 entry);
    void fileLoaded(qint64 entry);
    void endFile(qint64 entry, int reason, const QString &error);
    void positionChanged(double sec);
    void durationChanged(double sec);
    void pauseChanged(bool paused);
    void idleChanged(bool idle);
    void devicesChanged();

private:
    void drain();
    qint64 command(const QVariantMap &cmd);

    QString m_name;
    mpv_handle *m_mpv = nullptr;
    QAtomicInt m_wakePending = 0;
    double m_pos = 0, m_dur = 0, m_amp = 1.0;
    bool m_paused = true, m_idle = true, m_hasFile = false;
    qint64 m_curEntry = -1;
    QVariantList m_devices;

    friend void mpvDeckWakeup(void *ctx);
};
