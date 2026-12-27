#pragma once
// What is playing everywhere else.
//
// The app knows about its own QMediaPlayer and nothing more, so with a browser
// playing it sat there claiming "Nothing playing". This watches the session
// bus for MPRIS players -- browsers, Spotify, mpv, the shell's own playback --
// and reports whichever one is actually making sound, with transport controls
// that go back out over the same bus.
//
// Nothing here is polled into existence: if no player is present, `present` is
// false and the UI shows nothing rather than an empty shell of a card.

#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QDBusConnection>
#include <QtQml/qqmlregistration.h>

class QProcess;

class MprisWatcher : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool present READ present NOTIFY changed)
    Q_PROPERTY(bool playing READ playing NOTIFY changed)
    Q_PROPERTY(QString identity READ identity NOTIFY changed)
    Q_PROPERTY(QString title READ title NOTIFY changed)
    Q_PROPERTY(QString artist READ artist NOTIFY changed)
    Q_PROPERTY(QString album READ album NOTIFY changed)
    Q_PROPERTY(QString artUrl READ artUrl NOTIFY changed)
    Q_PROPERTY(qint64 length READ length NOTIFY changed)
    Q_PROPERTY(qint64 position READ position NOTIFY positionChanged)
    Q_PROPERTY(bool canControl READ canControl NOTIFY changed)
    // Volume does NOT come from MPRIS. The spec has a Volume property and
    // Chromium even advertises it, but writing it is silently ignored --
    // set 0.4, read back 1.0. So the app's slider moved and nothing got
    // quieter. These reflect the player's actual PipeWire stream instead.
    Q_PROPERTY(bool hasVolume READ hasVolume NOTIFY volumeChanged)
    Q_PROPERTY(qreal volume READ volume NOTIFY volumeChanged)
    Q_PROPERTY(bool muted READ muted NOTIFY volumeChanged)

public:
    explicit MprisWatcher(QObject *parent = nullptr);

    bool present() const { return !m_service.isEmpty(); }
    bool playing() const { return m_playing; }
    QString identity() const { return m_identity; }
    QString title() const { return m_title; }
    QString artist() const { return m_artist; }
    QString album() const { return m_album; }
    QString artUrl() const { return m_artUrl; }
    qint64 length() const { return m_length; }
    qint64 position() const { return m_position; }
    bool canControl() const { return m_canControl; }
    bool hasVolume() const { return !m_streams.isEmpty(); }
    qreal volume() const { return m_volume; }
    bool muted() const { return m_muted; }

    Q_INVOKABLE void playPause();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    Q_INVOKABLE void setVolume(qreal v);
    Q_INVOKABLE void setMuted(bool m);

signals:
    void changed();
    void positionChanged();
    void volumeChanged();

private slots:
    void onNameOwnerChanged(const QString &name, const QString &oldOwner, const QString &newOwner);
    void onPropertiesChanged();

private:
    void rescan();
    void adopt(const QString &service);
    void refresh();
    void call(const QString &method);
    QVariant prop(const QString &iface, const QString &name) const;

    // The MPRIS bus name's owner is the player's MAIN process, but the
    // process that actually owns the audio stream is usually a child --
    // Chromium's is its audio service, pid 44943 under browser 37299. So a
    // stream is ours if its pid DESCENDS from the bus owner; the binary
    // name is only a fallback for players that detach their audio.
    void resolveStream();
    void readStream();
    void applyStreams(const QByteArray &json);
    bool descendsFrom(int pid, int ancestor) const;
    void pactl(const QStringList &args) const;

    QDBusConnection m_bus;
    QString m_service;
    QStringList m_known;

    bool m_playing = false;
    bool m_canControl = false;
    QString m_identity, m_title, m_artist, m_album, m_artUrl;
    qint64 m_length = 0;
    qint64 m_position = 0;

    QTimer m_poll;      // position only; everything else is signal driven

    int m_ownerPid = -1;
    // A player owns as many streams as it has sounding tabs, and they
    // all belong to one audio service process, so there is no way to
    // tell them apart -- and picking one arbitrarily made consecutive
    // key presses land on different streams. Every stream the player
    // owns is driven together.
    QList<int> m_streams;
    qreal m_volume = 1.0;
    bool m_muted = false;
    QTimer m_streamPoll;  // keeps the slider honest when volume is changed elsewhere
    QProcess *m_reader = nullptr;   // one `pactl list` in flight at a time
};
