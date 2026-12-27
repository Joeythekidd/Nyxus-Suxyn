#pragma once

// Nyxus Suxyn -- spectrum for audio this app is NOT playing.
//
// The built-in SpectrumAnalyzer decodes our own file, so it has nothing to
// say about a browser tab. Rather than leave the visualiser dead (or, worse,
// fake a pulse -- Beat.qml's 2026-08-19 ruling forbids that), this taps the
// same real source the shell's beat feed uses: cava on the sink selected by
// nyxus-beat-tap.sh. The tap names a route candidate; the spectrum itself is
// still the proof that audio exists.
//
// It only runs while there is an external route candidate, so closed-player
// idle costs nothing.

#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantList>
#include <QtQmlIntegration>

class SystemSpectrum : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(QVariantList bands READ bands NOTIFY bandsChanged)
    QML_ELEMENT

public:
    explicit SystemSpectrum(QObject *parent = nullptr);
    ~SystemSpectrum() override;

    bool active() const { return m_active; }
    void setActive(bool on);
    bool available() const { return m_available; }
    QVariantList bands() const { return m_bands; }

signals:
    void activeChanged();
    void availableChanged();
    void bandsChanged();

private:
    void startFeed();
    void stopFeed();
    void probeSink();
    void readFrames();

    bool m_active = false;
    bool m_available = false;
    QString m_confPath;
    QString m_tapPath;
    QString m_liveConf;
    QString m_sink;
    QProcess *m_cava = nullptr;
    QProcess *m_tap = nullptr;
    QTimer m_probe;
    QTimer m_silence;
    QByteArray m_buf;
    QVariantList m_bands;
    double m_peak = 0.10;
};
