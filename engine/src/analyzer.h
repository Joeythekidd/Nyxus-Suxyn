#pragma once
// Spectrum analyser.
//
// Quickshell gets its bars from nyxus-beat-engine, which taps the live output
// device. Nothing like that exists outside the shell, and the ruling in
// Beat.qml forbids inventing motion to cover the gap -- so instead of faking
// it, this decodes the track that is actually playing and measures it.
//
// The whole file is analysed once into a spectrogram, then the UI indexes that
// by playback position. Real numbers taken from the real audio, and at draw
// time it costs an array lookup rather than an FFT.

#include <QObject>
#include <QVariantList>
#include <QVector>
#include <QAudioDecoder>
#include <QAudioFormat>
#include <QtQml/qqmlregistration.h>

class SpectrumAnalyzer : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    Q_PROPERTY(int bandCount READ bandCount CONSTANT)
    Q_PROPERTY(QString source READ source NOTIFY sourceChanged)
    Q_PROPERTY(qint64 analyzedMs READ analyzedMs NOTIFY readyChanged)

public:
    explicit SpectrumAnalyzer(QObject *parent = nullptr);

    bool ready() const { return m_ready; }
    int bandCount() const { return kBands; }
    QString source() const { return m_source; }
    qint64 analyzedMs() const;

    // Begin analysing a file. Any previous result is dropped immediately so
    // the visualiser cannot show the last track's shape over this one.
    Q_INVOKABLE void analyze(const QString &path);

    // Bands for a playback position, as 64 values in 0..1.
    Q_INVOKABLE QVariantList at(qint64 positionMs) const;

    // A silent frame, for when nothing is playing.
    Q_INVOKABLE QVariantList rest() const;

signals:
    void readyChanged();
    void sourceChanged();

private slots:
    void onBuffer();
    void onFinished();
    void onError();

private:
    void reset();
    void pushSamples(const QAudioBuffer &buf);
    void computeFrame();

    static constexpr int kBands    = 64;
    static constexpr int kFftSize  = 2048;
    static constexpr int kHop      = 1024;   // ~23 ms at 44.1 kHz
    static constexpr int kRate     = 44100;

    QAudioDecoder m_dec;
    QString m_source;
    bool m_ready = false;

    int m_rate = kRate;                      // rate actually delivered
    QVector<float> m_pending;                // samples not yet framed
    QVector<QVector<float>> m_frames;        // [frame][band]
    QVector<float> m_window;                 // Hann
    QVector<int> m_bandLo, m_bandHi;         // bin ranges per band
};
