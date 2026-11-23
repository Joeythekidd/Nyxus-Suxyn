#include "analyzer.h"

#include <QAudioBuffer>
#include <QUrl>
#include <QDebug>
#include <cmath>
#include <complex>

namespace {

// Iterative radix-2 Cooley-Tukey. In place, N must be a power of two.
void fft(std::vector<std::complex<float>> &a)
{
    const int n = int(a.size());
    for (int i = 1, j = 0; i < n; ++i) {
        int bit = n >> 1;
        for (; j & bit; bit >>= 1) j ^= bit;
        j ^= bit;
        if (i < j) std::swap(a[i], a[j]);
    }
    for (int len = 2; len <= n; len <<= 1) {
        const float ang = -2.0f * float(M_PI) / float(len);
        const std::complex<float> wl(std::cos(ang), std::sin(ang));
        for (int i = 0; i < n; i += len) {
            std::complex<float> w(1.0f, 0.0f);
            for (int k = 0; k < len / 2; ++k) {
                const std::complex<float> u = a[i + k];
                const std::complex<float> v = a[i + k + len / 2] * w;
                a[i + k] = u + v;
                a[i + k + len / 2] = u - v;
                w *= wl;
            }
        }
    }
}

} // namespace

SpectrumAnalyzer::SpectrumAnalyzer(QObject *parent) : QObject(parent)
{
    QAudioFormat fmt;
    fmt.setSampleRate(kRate);
    fmt.setChannelCount(1);              // decode straight to mono
    fmt.setSampleFormat(QAudioFormat::Float);
    m_dec.setAudioFormat(fmt);

    connect(&m_dec, &QAudioDecoder::bufferReady, this, &SpectrumAnalyzer::onBuffer);
    connect(&m_dec, &QAudioDecoder::finished,    this, &SpectrumAnalyzer::onFinished);
    connect(&m_dec, QOverload<QAudioDecoder::Error>::of(&QAudioDecoder::error), this, &SpectrumAnalyzer::onError);

    // Hann. Without it every frame leaks across bins and the bars smear.
    m_window.resize(kFftSize);
    for (int i = 0; i < kFftSize; ++i)
        m_window[i] = 0.5f * (1.0f - std::cos(2.0f * float(M_PI) * float(i) / float(kFftSize - 1)));

    // Log-spaced bands, 30 Hz to 16 kHz. Linear bins would give three quarters
    // of the display to frequencies most music has nothing in.
    m_bandLo.resize(kBands);
    m_bandHi.resize(kBands);
    const double fMin = 30.0, fMax = 16000.0;
    const double binHz = double(kRate) / double(kFftSize);
    for (int b = 0; b < kBands; ++b) {
        const double f0 = fMin * std::pow(fMax / fMin, double(b) / kBands);
        const double f1 = fMin * std::pow(fMax / fMin, double(b + 1) / kBands);
        int lo = int(std::floor(f0 / binHz));
        int hi = int(std::ceil(f1 / binHz));
        lo = qBound(1, lo, kFftSize / 2 - 1);
        hi = qBound(lo + 1, hi, kFftSize / 2);
        m_bandLo[b] = lo;
        m_bandHi[b] = hi;
    }
}

void SpectrumAnalyzer::reset()
{
    m_dec.stop();
    m_pending.clear();
    m_frames.clear();
    m_rate = kRate;
    if (m_ready) { m_ready = false; emit readyChanged(); }
}

void SpectrumAnalyzer::analyze(const QString &path)
{
    reset();
    m_source = path;
    emit sourceChanged();
    if (path.isEmpty()) return;
    m_dec.setSource(path.startsWith("file:") ? QUrl(path) : QUrl::fromLocalFile(path));
    m_dec.start();
}

void SpectrumAnalyzer::onBuffer()
{
    while (m_dec.bufferAvailable()) {
        const QAudioBuffer buf = m_dec.read();
        if (!buf.isValid()) continue;
        pushSamples(buf);
    }
}

void SpectrumAnalyzer::pushSamples(const QAudioBuffer &buf)
{
    const QAudioFormat fmt = buf.format();
    if (fmt.sampleFormat() != QAudioFormat::Float) return;

    // Trust what the decoder actually handed back rather than what was asked
    // for. Getting this wrong does not fail loudly -- the bars just drift out
    // of sync with the music, further the longer the track runs.
    if (fmt.sampleRate() > 0) m_rate = fmt.sampleRate();

    const int ch = qMax(1, fmt.channelCount());
    const float *data = buf.constData<float>();
    const int frames = buf.sampleCount() / ch;
    if (!data || frames <= 0) return;

    const int start = m_pending.size();
    m_pending.resize(start + frames);
    if (ch == 1) {
        std::memcpy(m_pending.data() + start, data, size_t(frames) * sizeof(float));
    } else {
        for (int i = 0; i < frames; ++i) {
            float sum = 0.0f;
            for (int c = 0; c < ch; ++c) sum += data[i * ch + c];
            m_pending[start + i] = sum / float(ch);
        }
    }

    while (m_pending.size() >= kFftSize)
        computeFrame();
}

qint64 SpectrumAnalyzer::analyzedMs() const
{
    if (m_frames.isEmpty()) return 0;
    return qint64(double(m_frames.size()) * double(kHop) * 1000.0 / double(m_rate));
}

void SpectrumAnalyzer::computeFrame()
{
    std::vector<std::complex<float>> buf(kFftSize);
    for (int i = 0; i < kFftSize; ++i)
        buf[i] = std::complex<float>(m_pending[i] * m_window[i], 0.0f);

    fft(buf);

    QVector<float> bands(kBands);
    for (int b = 0; b < kBands; ++b) {
        float peak = 0.0f;
        for (int k = m_bandLo[b]; k < m_bandHi[b]; ++k)
            peak = std::max(peak, std::abs(buf[k]));
        // Normalised against the window, then dB. -62 dB reads as silence.
        const float mag = peak / (float(kFftSize) * 0.25f);
        const float db = 20.0f * std::log10(std::max(mag, 1e-7f));
        float v = (db + 62.0f) / 62.0f;
        // Gentle tilt: high bands carry far less energy, so without it the
        // right-hand side of the display is permanently flat.
        v *= 0.80f + 0.45f * (float(b) / float(kBands));
        bands[b] = qBound(0.0f, v, 1.0f);
    }
    m_frames.append(bands);

    m_pending.remove(0, kHop);
}

void SpectrumAnalyzer::onFinished()
{
    m_pending.clear();
    m_ready = !m_frames.isEmpty();
    emit readyChanged();
}

void SpectrumAnalyzer::onError()
{
    qWarning() << "SpectrumAnalyzer:" << m_dec.errorString() << m_source;
    m_pending.clear();
    m_frames.clear();
    if (m_ready) { m_ready = false; emit readyChanged(); }
}

QVariantList SpectrumAnalyzer::rest() const
{
    QVariantList out;
    out.reserve(kBands);
    for (int i = 0; i < kBands; ++i) out.append(0.0);
    return out;
}

QVariantList SpectrumAnalyzer::at(qint64 positionMs) const
{
    if (m_frames.isEmpty()) return rest();
    const double framesPerMs = double(m_rate) / double(kHop) / 1000.0;
    const int idx = int(double(positionMs) * framesPerMs);

    // Decoding runs roughly two orders of magnitude faster than playback, so
    // frames for the current position are ready long before the track reaches
    // them and there is no need to wait for the whole file. If the position
    // somehow outruns the decoder, go flat rather than holding the last frame:
    // a frozen bar pattern would misrepresent the audio.
    if (idx < 0 || idx >= m_frames.size()) return rest();

    const QVector<float> &f = m_frames.at(idx);
    QVariantList out;
    out.reserve(kBands);
    for (int i = 0; i < kBands; ++i) out.append(double(f[i]));
    return out;
}
