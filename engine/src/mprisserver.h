#pragma once
// Nyxus Media on the session bus.
//
// mpris.h is the CLIENT side (showing other players). This is the server:
// the app publishing itself as org.mpris.MediaPlayer2.nyxus_media so media
// keys, the Quickshell bar, playerctl and the phone panel can drive it.
// Three adaptors share one object path, /org/mpris/MediaPlayer2:
//
//   org.mpris.MediaPlayer2          identity, Raise, Quit
//   org.mpris.MediaPlayer2.Player   transport, metadata, volume, loop, shuffle
//   io.nyxus.Media1                 the queue and library remote (REMOTE-API.md)
#include <QDBusAbstractAdaptor>
#include <QDBusObjectPath>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>

class Playback;

class MprisRootAdaptor : public QDBusAbstractAdaptor {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2")
    Q_PROPERTY(bool CanQuit READ canQuit)
    Q_PROPERTY(bool CanRaise READ canRaise)
    Q_PROPERTY(bool CanSetFullscreen READ canSetFullscreen)
    Q_PROPERTY(bool Fullscreen READ fullscreen)
    Q_PROPERTY(bool HasTrackList READ hasTrackList)
    Q_PROPERTY(QString Identity READ identity)
    Q_PROPERTY(QString DesktopEntry READ desktopEntry)
    Q_PROPERTY(QStringList SupportedUriSchemes READ supportedUriSchemes)
    Q_PROPERTY(QStringList SupportedMimeTypes READ supportedMimeTypes)
public:
    MprisRootAdaptor(Playback *pb, QObject *host);
    bool canQuit() const { return true; }
    bool canRaise() const { return true; }
    bool canSetFullscreen() const { return false; }
    bool fullscreen() const { return false; }
    bool hasTrackList() const { return false; }
    QString identity() const { return QStringLiteral("Nyxus Media"); }
    QString desktopEntry() const { return QStringLiteral("nyxus-media"); }
    QStringList supportedUriSchemes() const { return {QStringLiteral("file")}; }
    QStringList supportedMimeTypes() const;
public slots:
    void Raise();
    void Quit();
private:
    Playback *m_pb;
};

class MprisPlayerAdaptor : public QDBusAbstractAdaptor {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2.Player")
    Q_PROPERTY(QString PlaybackStatus READ playbackStatus)
    Q_PROPERTY(QString LoopStatus READ loopStatus WRITE setLoopStatus)
    Q_PROPERTY(double Rate READ rate WRITE setRate)
    Q_PROPERTY(bool Shuffle READ shuffle WRITE setShuffle)
    Q_PROPERTY(QVariantMap Metadata READ metadata)
    Q_PROPERTY(double Volume READ volume WRITE setVolume)
    Q_PROPERTY(qlonglong Position READ position)
    Q_PROPERTY(double MinimumRate READ minimumRate)
    Q_PROPERTY(double MaximumRate READ maximumRate)
    Q_PROPERTY(bool CanGoNext READ canGoNext)
    Q_PROPERTY(bool CanGoPrevious READ canGoPrevious)
    Q_PROPERTY(bool CanPlay READ canPlay)
    Q_PROPERTY(bool CanPause READ canPause)
    Q_PROPERTY(bool CanSeek READ canSeek)
    Q_PROPERTY(bool CanControl READ canControl)
public:
    MprisPlayerAdaptor(Playback *pb, QObject *host);
    QString playbackStatus() const;
    QString loopStatus() const;
    void setLoopStatus(const QString &s);
    double rate() const;
    void setRate(double r);
    bool shuffle() const;
    void setShuffle(bool s);
    QVariantMap metadata() const;
    double volume() const;
    void setVolume(double v);
    qlonglong position() const;
    double minimumRate() const { return 0.5; }
    double maximumRate() const { return 2.0; }
    bool canGoNext() const;
    bool canGoPrevious() const;
    bool canPlay() const;
    bool canPause() const;
    bool canSeek() const;
    bool canControl() const { return true; }
public slots:
    void Next();
    void Previous();
    void Pause();
    void PlayPause();
    void Stop();
    void Play();
    void Seek(qlonglong offset);
    void SetPosition(const QDBusObjectPath &trackId, qlonglong position);
    void OpenUri(const QString &uri);
signals:
    void Seeked(qlonglong position);
private:
    void markDirty();
    void flush();
    QVariantMap snapshot() const;
    Playback *m_pb;
    QVariantMap m_last;
    QTimer m_flush;
};

class NyxusRemoteAdaptor : public QDBusAbstractAdaptor {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "io.nyxus.Media1")
public:
    NyxusRemoteAdaptor(Playback *pb, QObject *host);
public slots:
    void PlayPaths(const QStringList &paths, int startIndex);
    void Enqueue(const QStringList &paths, bool playNext);
    QString QueueJson();
    void PlayIndex(int index);
    void RemoveAt(int index);
    void MoveItem(int from, int to);
    void ClearQueue();
    void PlayScope(const QString &scope, const QString &value, bool shuffle);
    bool ToggleLoved(const QString &path);
    bool IsLoved(const QString &path);
    void SetSleepTimer(int minutes);
    int SleepTimerRemaining();
    // Not in the phone contract: what a second launch uses to hand over
    // files/folders/playlists (replaces the queue, like "Open with").
    void OpenPaths(const QStringList &paths);
signals:
    void QueueChanged();
private:
    Playback *m_pb;
    QTimer m_debounce;
};
