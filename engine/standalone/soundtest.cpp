// Nyxus Media -- headless sound-engine test driver (not installed).
//
// Drives the real Playback core (two libmpv decks, loudness scan, device
// picker) without a window, printing timestamped events, so gapless joins,
// crossfade curves, ReplayGain levels and device switches can be MEASURED on
// a recording of the output.
//
// Run it ONLY inside a private PipeWire (own XDG_RUNTIME_DIR, ALSA/Bluetooth
// monitors disabled, null sinks) and a sealed HOME: it plays sound.
//
//   nyxus-media-soundtest [--xf SEC] [--automix] [--xf-albums] [--rg off|track|album]
//       [--preamp DB] [--device ID] [--switch AT:ID ...] [--analyze] [--exit-after SEC]
//       [--list-devices] FILE...
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QTimer>
#include <QFileInfo>
#include <QTextStream>
#include <cstdio>
#include "playback.h"

int main(int argc, char **argv)
{
    qputenv("NYXUS_MEDIA_NO_NOTIFY", "1");
    QCoreApplication app(argc, argv);
    QStringList files;
    double xf = 0, preamp = 0, exitAfter = 0;
    bool automix = false, xfAlbums = false, analyzeFirst = false, listDevices = false;
    QString rg = QStringLiteral("track"), device;
    QList<QPair<double, QString>> switches;
    const QStringList a = app.arguments();
    for (int i = 1; i < a.size(); ++i) {
        const QString &s = a.at(i);
        auto val = [&] { return i + 1 < a.size() ? a.at(++i) : QString(); };
        if (s == "--xf") xf = val().toDouble();
        else if (s == "--automix") automix = true;
        else if (s == "--xf-albums") xfAlbums = true;
        else if (s == "--rg") rg = val();
        else if (s == "--preamp") preamp = val().toDouble();
        else if (s == "--device") device = val();
        else if (s == "--switch") { const QString v = val(); switches.append({v.section(':', 0, 0).toDouble(), v.section(':', 1)}); }
        else if (s == "--analyze") analyzeFirst = true;
        else if (s == "--exit-after") exitAfter = val().toDouble();
        else if (s == "--list-devices") listDevices = true;
        else files << QFileInfo(s).absoluteFilePath();
    }

    QElapsedTimer clock;
    clock.start();
    auto say = [&](const QString &msg) {
        std::printf("%8.3f %s\n", clock.nsecsElapsed() / 1e9, qPrintable(msg));
        std::fflush(stdout);
    };

    Playback pb;
    say(QStringLiteral("engine %1").arg(pb.engine()));
    pb.setReplayGain(rg);
    pb.setReplayGainPreamp(preamp);
    pb.setCrossfade(xf);
    pb.setAutomix(automix);
    pb.setCrossfadeAlbums(xfAlbums);
    pb.setOutputDevice(device.isEmpty() ? QStringLiteral("auto") : device);
    pb.setVolume(1.0);
    pb.setMuted(false);
    pb.setRate(1.0);
    pb.setShuffle(false);
    pb.setLoop(QStringLiteral("None"));

    QObject::connect(&pb, &Playback::trackStarted, [&](const QString &p) {
        say(QStringLiteral("start %1 gain=%2 src=%3").arg(QFileInfo(p).fileName())
                .arg(pb.currentGain(), 0, 'f', 2).arg(pb.currentGainSource()));
    });
    QObject::connect(&pb, &Playback::gainChanged, [&] {
        say(QStringLiteral("gain %1 src=%2").arg(pb.currentGain(), 0, 'f', 2).arg(pb.currentGainSource()));
    });
    QObject::connect(&pb, &Playback::crossfadingChanged, [&] { say(QStringLiteral("crossfading %1").arg(pb.crossfading())); });
    QObject::connect(&pb, &Playback::stateChanged, [&] {
        static QString last;
        if (pb.status() != last) { last = pb.status(); say(QStringLiteral("status %1").arg(last)); }
    });
    QObject::connect(&pb, &Playback::devicesChanged, [&] {
        if (!listDevices) return;
        for (const QVariant &v : pb.outputDevices()) {
            const QVariantMap m = v.toMap();
            say(QStringLiteral("device %1 | %2").arg(m.value("id").toString(), m.value("name").toString()));
        }
    });

    bool started = false;
    auto go = [&] {
        say(QStringLiteral("play %1 file(s)").arg(files.size()));
        for (const QString &f : files) {
            const QVariantMap li = pb.loudnessInfo(f);
            if (li.value("measured").toBool())
                say(QStringLiteral("loudness %1 lufs=%2 peak=%3 gain=%4 leadIn=%5 tail=%6")
                        .arg(QFileInfo(f).fileName()).arg(li.value("lufs").toDouble(), 0, 'f', 2)
                        .arg(li.value("peak").toDouble(), 0, 'f', 2).arg(li.value("gain").toDouble(), 0, 'f', 2)
                        .arg(li.value("leadIn").toDouble(), 0, 'f', 3).arg(li.value("tail").toDouble(), 0, 'f', 3));
        }
        pb.playPaths(files, 0);
        started = true;
        for (const auto &sw : switches) {
            QTimer::singleShot(int(sw.first * 1000), [&, id = sw.second] {
                say(QStringLiteral("switch device -> %1").arg(id));
                pb.setOutputDevice(id);
            });
        }
    };

    QObject::connect(&pb, &Playback::stateChanged, [&] {
        if (started && pb.status() == QLatin1String("Stopped")) {
            say(QStringLiteral("queue finished"));
            QTimer::singleShot(300, &app, &QCoreApplication::quit);
        }
    });
    if (exitAfter > 0) QTimer::singleShot(int(exitAfter * 1000), &app, [&] { say("exit-after"); app.quit(); });

    if (files.isEmpty()) {
        // No files: just let the background loudness pass run (--exit-after).
        if (exitAfter <= 0) QTimer::singleShot(1500, &app, &QCoreApplication::quit);
    } else if (analyzeFirst) {
        pb.analyze(files);
        auto *poll = new QTimer(&app);
        QObject::connect(poll, &QTimer::timeout, [&, poll] {
            for (const QString &f : files) if (!pb.loudnessInfo(f).value("measured").toBool()) return;
            poll->stop();
            say(QStringLiteral("analyzed"));
            go();
        });
        poll->start(100);
    } else {
        QTimer::singleShot(300, go);
    }
    return app.exec();
}
