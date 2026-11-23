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

int main(int argc, char *argv[])
{
    // Nyxus.UI's Theme reads ~/.config/nyxus/settings.json to follow the
    // owner's look. QML blocks XMLHttpRequest against local files unless the
    // host opts in, and it must be set before the engine is built.
    qputenv("QML_XHR_ALLOW_FILE_READ", "1");

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("Nyxus Media"));
    app.setOrganizationName(QStringLiteral("Nyxus"));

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

    // Built-in paths first, then anything the caller adds, so a developer can
    // point at a working tree without reinstalling.
    engine.addImportPath(QStringLiteral(NYXUS_ENGINE_QML));
    engine.addImportPath(QStringLiteral(NYXUS_STANDALONE_QML));
    if (qEnvironmentVariableIsSet("NYXUS_QML_PATH"))
        for (const QString &p : qEnvironmentVariable("NYXUS_QML_PATH").split(':', Qt::SkipEmptyParts))
            engine.addImportPath(p);

    QObject::connect(&engine, &QQmlApplicationEngine::warnings,
                     &app, [](const QList<QQmlError> &errs) {
                         for (const QQmlError &e : errs)
                             qWarning().noquote() << "QML:" << e.toString();
                     });

    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed,
                     &app, []() { qFatal("Nyxus Media: QML failed to load"); },
                     Qt::QueuedConnection);

    const QString mainQml =
        QStringLiteral(NYXUS_STANDALONE_QML) + QStringLiteral("/main.qml");
    qInfo().noquote() << "loading" << mainQml;
    qInfo().noquote() << "import paths" << engine.importPathList().join(QLatin1Char(' '));

    engine.load(QUrl::fromLocalFile(mainQml));

    if (engine.rootObjects().isEmpty())
        return 1;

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
