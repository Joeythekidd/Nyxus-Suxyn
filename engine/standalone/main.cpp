// Nyxus Media -- standalone host.
//
// The shell runs this same UI inside Quickshell. This binary exists to keep
// that stack honest: if the media components ever grow a dependency on the
// shell runtime, this stops building, and the "it is portable Qt" claim is
// caught the moment it stops being true.

#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QDir>
#include <QFileInfo>
#include <QQmlError>
#include <QDebug>
#include <QUrl>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QElapsedTimer>
#include "devhooks.h"
#include "coverprovider.h"
#include <QtQml/qqmlextensionplugin.h>
#include <cstdio>

// The engine (Nyxus.Media) and the UI kit (Nyxus.UI) are static QML modules
// linked into this binary, QML and all. Nothing is looked up on disk.
Q_IMPORT_QML_PLUGIN(Nyxus_MediaPlugin)
Q_IMPORT_QML_PLUGIN(Nyxus_UIPlugin)

int main(int argc, char *argv[])
{
    QElapsedTimer startClock;
    startClock.start();

    // Nyxus.UI's Theme reads ~/.config/nyxus/settings.json to follow the
    // owner's look. QML blocks XMLHttpRequest against local files unless the
    // host opts in, and it must be set before the engine is built.
    qputenv("QML_XHR_ALLOW_FILE_READ", "1");

    for (int i = 1; i < argc; ++i) {
        if (qstrcmp(argv[i], "--version") == 0) {
            std::printf("nyxus-media-app %s\n", NYXUS_MEDIA_BUILD);
            return 0;
        }
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("Nyxus Media"));
    app.setOrganizationName(QStringLiteral("Nyxus"));
    app.setApplicationVersion(QStringLiteral(NYXUS_MEDIA_BUILD));

    // Files and folders from the command line / the .desktop's %F. Anything
    // that looks like an option is left to Qt.
    QStringList openArgs;
    for (const QString &a : app.arguments().mid(1)) {
        if (a.startsWith(QLatin1Char('-'))) continue;
        const QUrl u(a);
        openArgs << (u.isLocalFile() ? u.toLocalFile() : QFileInfo(a).absoluteFilePath());
    }

    // Single instance. The running player owns the MPRIS name; a second
    // launch hands its files over and asks the first window to come forward
    // instead of starting a second engine on the same library and queue.
    const QString busName = QStringLiteral("org.mpris.MediaPlayer2.nyxus_media");
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected() && !qEnvironmentVariableIsSet("NYXUS_MEDIA_MULTI")
        && bus.interface()->isServiceRegistered(busName).value()) {
        const QString path = QStringLiteral("/org/mpris/MediaPlayer2");
        if (!openArgs.isEmpty()) {
            QDBusMessage m = QDBusMessage::createMethodCall(busName, path,
                QStringLiteral("io.nyxus.Media1"), QStringLiteral("OpenPaths"));
            m << openArgs;
            bus.call(m, QDBus::Block, 5000);
        }
        bus.call(QDBusMessage::createMethodCall(busName, path,
                     QStringLiteral("org.mpris.MediaPlayer2"), QStringLiteral("Raise")),
                 QDBus::Block, 5000);
        qInfo().noquote() << "Nyxus Media is already running; handed over"
                          << openArgs.size() << "item(s)";
        return 0;
    }

    QQmlApplicationEngine engine;

    // Covers at the size they are drawn (160 / 512 / original, cached).
    engine.addImageProvider(QStringLiteral("nyxuscover"), new CoverProvider);

    QObject::connect(&engine, &QQmlApplicationEngine::warnings,
                     &app, [](const QList<QQmlError> &errs) {
                         for (const QQmlError &e : errs)
                             qWarning().noquote() << "QML:" << e.toString();
                     });

    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed,
                     &app, []() { qFatal("Nyxus Media: QML failed to load"); },
                     Qt::QueuedConnection);

    // Compiled into the binary (qt_add_qml_module), never read from a
    // checkout. A source tree that moves on can no longer change this build.
    const QUrl mainQml(QStringLiteral("qrc:/qt/qml/Nyxus/MediaApp/main.qml"));
    qInfo().noquote() << "Nyxus Media" << NYXUS_MEDIA_BUILD;

    engine.load(mainQml);

    if (engine.rootObjects().isEmpty())
        return 1;
    installDevHooks(engine, startClock);

    // The playback core is a QML singleton; reach it through the engine so
    // this host does not have to link the plugin's backing library.
    if (QObject *pb = engine.singletonInstance<QObject *>("Nyxus.Media", "Playback")) {
        QMetaObject::invokeMethod(pb, "publishRemote");
        if (!openArgs.isEmpty())
            QMetaObject::invokeMethod(pb, "openPaths", Q_ARG(QStringList, openArgs));
    } else {
        qWarning("Nyxus Media: Playback singleton missing; remote control disabled");
    }

    return app.exec();
}
