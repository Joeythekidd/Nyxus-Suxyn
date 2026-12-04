#pragma once
// The equalizer.
//
// This does not implement DSP and does not pretend to. It drives the Easy
// Effects service that is already processing this machine's output, which is
// what makes it real: moving a band here changes the actual audio coming out
// of the speakers, for every application, exactly as the shell's EQ does.
//
// ⛔ Never spawn `easyeffects`. A second Qt instance SIGSEGVs on teardown
// (coredumps 2026-09-10 / 2026-09-12) and nyxus-crashd fires notify-send. Only
// the already-running service is talked to; if it is not there, `available`
// goes false and the UI says so rather than showing sliders that do nothing.
//
// State is mirrored into ~/.config/nyxus/media.json under the same keys the
// Python layer uses (eq_enabled / eq_bands / eq_preset) so the shell's EQ and
// this one cannot disagree about what is applied.

#include "eqpresets.h"
#include <QObject>
#include <QMap>
#include <QVariantList>
#include <QStringList>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

class EqController : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY changed)
    Q_PROPERTY(QVariantList bands READ bands NOTIFY changed)
    Q_PROPERTY(QString preset READ preset NOTIFY changed)
    Q_PROPERTY(QStringList presetNames READ presetNames NOTIFY presetsChanged)
    Q_PROPERTY(QStringList userPresetNames READ userPresetNames NOTIFY presetsChanged)
    Q_PROPERTY(QString baseLabel READ baseLabel NOTIFY changed)
    Q_PROPERTY(QVariantList freqs READ freqs CONSTANT)
    Q_PROPERTY(int bandCount READ bandCount CONSTANT)

public:
    explicit EqController(QObject *parent = nullptr);

    bool available() const { return m_available; }
    bool enabled() const { return m_enabled; }
    QVariantList bands() const;
    QString preset() const { return m_preset; }
    QStringList presetNames() const;
    QStringList userPresetNames() const { return m_user.keys(); }
    // While the state is Custom: the preset it was edited from ("" if unknown).
    QString baseLabel() const { return m_preset == QLatin1String("Custom") ? m_base : QString(); }
    QVariantList freqs() const;
    int bandCount() const { return kBands; }

    Q_INVOKABLE void setEnabled(bool on);
    Q_INVOKABLE void setBand(int index, qreal db);
    Q_INVOKABLE void applyPreset(const QString &name);
    Q_INVOKABLE QVariantList presetBands(const QString &name) const;
    // Locked = never rewritten (Deep Bass). Editing a band while on a locked or
    // built-in preset gives "Custom"; nothing here writes Easy Effects preset files.
    Q_INVOKABLE bool isLocked(const QString &name) const;
    Q_INVOKABLE bool isUser(const QString &name) const { return m_user.contains(name); }
    // Save the current bands as a USER preset. Returns "" on success, else why not.
    Q_INVOKABLE QString saveUserPreset(const QString &name);
    Q_INVOKABLE void deleteUserPreset(const QString &name);

    // Pull the live state back out of the service, so the sliders show what is
    // actually applied rather than what this app last asked for.
    Q_INVOKABLE void refresh();

    // Nicely formatted frequency label, e.g. "1k".
    Q_INVOKABLE QString freqLabel(int index) const;

signals:
    void availableChanged();
    void changed();
    void presetsChanged();

private:
    QString talk(const QStringList &lines, bool wantReply) const;
    void push();
    void persist();
    void matchPreset(bool fromEdit = false);

    static constexpr int kBands = eqp::kBands;
    QMap<QString, QVector<double>> m_user;   // name -> 10 gains
    QString m_base;
    void loadUser();

    bool m_available = false;
    bool m_enabled = true;
    QString m_preset = QStringLiteral("Flat");
    QVector<double> m_bands = QVector<double>(kBands, 0.0);
    bool m_split = false;
    QTimer m_persistDebounce;
};
