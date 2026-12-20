// Nyxus Media -- measurement hooks for the sealed test fence.
//
// Every hook is OFF unless its environment variable is set, so the installed
// player behaves exactly as without this file. They exist so "faster" is a
// number taken the same way before and after a change, not an impression:
//
//   NYXUS_MEDIA_TIMING=1   log first frame + every UI-thread stall over 40 ms
//   NYXUS_MEDIA_BENCH=1    after start-up settles: re-sort and search the song
//                          list, log how long each took and the longest freeze
//   NYXUS_MEDIA_SHOTS=dir  then save the Songs / Artists / Albums views as PNG
//                          (NYXUS_MEDIA_SHOT_VIEWS=eq,songs picks other views)
//                          (window grab, 1:1) and quit
#include "devhooks.h"

#include <QCoreApplication>
#include <QAbstractItemModel>
#include <QElapsedTimer>
#include <QQuickWindow>
#include <QImage>
#include <QTimer>
#include <QDir>
#include <QDebug>
#include <functional>
#include <memory>
#include <QFile>
#include <QQmlExpression>
#include <QQmlEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QMouseEvent>
#include <QKeyEvent>
#include <QCursor>
#ifdef NYXUS_MEDIA_QPA_INPUT
#include <qpa/qwindowsysteminterface.h>
#endif

namespace {

struct Heartbeat {
    QElapsedTimer clock;     // since process start (set by caller)
    qint64 last = 0;
    qint64 worst = 0;        // longest gap since the last reset
    QTimer timer;
};

void say(const QElapsedTimer &t, const QString &what)
{
    qInfo().noquote() << QStringLiteral("[timing] %1 ms %2").arg(t.elapsed(), 6).arg(what);
}

} // namespace


namespace {
// NYXUS_MEDIA_SCRIPT=file drives the window from INSIDE this process (tests only; off unless set).
// Verbs: wait MS | view NAME | shot NAME | click X Y | move X Y | down X Y | up X Y
//        clickobj OBJ | moveobj OBJ | key Return|Escape|Tab|Down|Up | type TEXT | prop OBJ NAME | mark TEXT
// Events go to this process's own window only, never to the desktop.
QQuickItem *findObj(QQuickWindow *w, const QString &n)
{
    std::function<QQuickItem *(QQuickItem *)> walk = [&](QQuickItem *it) -> QQuickItem * {
        if (it->objectName() == n) return it;
        for (QQuickItem *c : it->childItems()) if (QQuickItem *r = walk(c)) return r;
        return nullptr;
    };
    return walk(w->contentItem());
}
void mouse(QQuickWindow *w, QEvent::Type t, QPointF p, Qt::MouseButton b, Qt::MouseButtons bs)
{
#ifdef NYXUS_MEDIA_QPA_INPUT
    // Through the window-system layer, like a real pointer: drag handlers need the event point to
    // remember where it was pressed, which a hand-built QMouseEvent does not carry.
    QWindowSystemInterface::handleMouseEvent<QWindowSystemInterface::SynchronousDelivery>(
        w, p, w->mapToGlobal(p), bs, b, t, Qt::NoModifier);
#else
    QMouseEvent e(t, p, w->mapToGlobal(p), b, bs, Qt::NoModifier);
    QCoreApplication::sendEvent(w, &e);
#endif
}
void runScript(QQuickWindow *win, const QString &file, const QString &shots)
{
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly)) { qWarning() << "[script] cannot open" << file; QCoreApplication::quit(); return; }
    auto lines = std::make_shared<QStringList>(QString::fromUtf8(f.readAll()).split(u'\n'));
    auto step = std::make_shared<std::function<void(int)>>();
    *step = [=](int i) {
        while (i < lines->size() && (lines->at(i).trimmed().isEmpty() || lines->at(i).startsWith(u'#'))) ++i;
        if (i >= lines->size()) { qWarning() << "[script] end"; QCoreApplication::quit(); return; }
        const QString line = lines->at(i).trimmed();
        const QStringList a = line.split(u' ', Qt::SkipEmptyParts);
        const QString v = a.value(0);
        int delay = 150;
        auto pos = [&](int k) { return QPointF(a.value(k).toDouble(), a.value(k + 1).toDouble()); };
        auto centre = [&](QQuickItem *it) { return it ? it->mapToScene(QPointF(it->width() / 2, it->height() / 2)) : QPointF(); };
        if (v == "wait") delay = a.value(1).toInt();
        else if (v == "view") win->setProperty("view", a.value(1));
        else if (v == "shot") {
            delay = 400;
            QTimer::singleShot(250, win, [=] {
                const QImage img = win->grabWindow();
                const QString o = shots + u'/' + a.value(1) + u".png";
                qWarning().noquote() << "[script] shot" << o << img.size() << (img.save(o) ? "saved" : "FAILED");
            });
        }
        else if (v == "move") mouse(win, QEvent::MouseMove, pos(1), Qt::NoButton, Qt::NoButton);
        else if (v == "down") mouse(win, QEvent::MouseButtonPress, pos(1), Qt::LeftButton, Qt::LeftButton);
        else if (v == "up") mouse(win, QEvent::MouseButtonRelease, pos(1), Qt::LeftButton, Qt::NoButton);
        else if (v == "click") {
            const QPointF pp = pos(1);
            mouse(win, QEvent::MouseMove, pp, Qt::NoButton, Qt::NoButton);
            mouse(win, QEvent::MouseButtonPress, pp, Qt::LeftButton, Qt::LeftButton);
            QTimer::singleShot(60, win, [=] { mouse(win, QEvent::MouseButtonRelease, pp, Qt::LeftButton, Qt::NoButton); });
        }
        else if (v == "dclick") {
            const QPointF pp = pos(1);
            mouse(win, QEvent::MouseMove, pp, Qt::NoButton, Qt::NoButton);
            for (int k = 0; k < 2; ++k) {
                QTimer::singleShot(k * 130, win, [=] { mouse(win, QEvent::MouseButtonPress, pp, Qt::LeftButton, Qt::LeftButton); });
                QTimer::singleShot(k * 130 + 50, win, [=] { mouse(win, QEvent::MouseButtonRelease, pp, Qt::LeftButton, Qt::NoButton); });
            }
        }
        else if (v == "dclickobj") {
            QQuickItem *it = findObj(win, a.value(1));
            if (!it) qWarning().noquote() << "[script] NOT FOUND" << a.value(1);
            else {
                const QPointF c = centre(it);
                mouse(win, QEvent::MouseMove, c, Qt::NoButton, Qt::NoButton);
                for (int k = 0; k < 2; ++k) {
                    QTimer::singleShot(k * 130, win, [=] { mouse(win, QEvent::MouseButtonPress, c, Qt::LeftButton, Qt::LeftButton); });
                    QTimer::singleShot(k * 130 + 50, win, [=] { mouse(win, QEvent::MouseButtonRelease, c, Qt::LeftButton, Qt::NoButton); });
                }
            }
        }
        else if (v == "dragobj") {   // dragobj OBJ DY [STEPS]: press on the object, move DY px down in steps, release
            QQuickItem *it = findObj(win, a.value(1));
            if (!it) qWarning().noquote() << "[script] NOT FOUND" << a.value(1);
            else {
                const QPointF c = centre(it);
                const double dy = a.value(2).toDouble();
                const int n = std::max(4, a.value(3).toInt());
                mouse(win, QEvent::MouseMove, c, Qt::NoButton, Qt::NoButton);
                QTimer::singleShot(80, win, [=] { mouse(win, QEvent::MouseButtonPress, c, Qt::LeftButton, Qt::LeftButton); });
                for (int k = 1; k <= n; ++k)
                    QTimer::singleShot(120 + k * 50, win, [=] { mouse(win, QEvent::MouseMove, c + QPointF(0, dy * k / n), Qt::NoButton, Qt::LeftButton); });
                if (a.value(4) != u"hold")   // "hold": leave the button down so the next lines can inspect and `up` it
                    QTimer::singleShot(120 + (n + 2) * 50, win, [=] { mouse(win, QEvent::MouseButtonRelease, c + QPointF(0, dy), Qt::LeftButton, Qt::NoButton); });
                delay = 200 + (n + 3) * 50;
            }
        }
        else if (v == "moveobj" || v == "clickobj" || v == "downobj" || v == "upobj") {
            QQuickItem *it = findObj(win, a.value(1));
            if (!it) qWarning().noquote() << "[script] NOT FOUND" << a.value(1);
            else {
                const QPointF c = centre(it);
                if (v == "moveobj") mouse(win, QEvent::MouseMove, c, Qt::NoButton, Qt::NoButton);
                if (v == "downobj") { mouse(win, QEvent::MouseMove, c, Qt::NoButton, Qt::NoButton); mouse(win, QEvent::MouseButtonPress, c, Qt::LeftButton, Qt::LeftButton); }
                if (v == "upobj") mouse(win, QEvent::MouseButtonRelease, c, Qt::LeftButton, Qt::NoButton);
                if (v == "clickobj") {
                    mouse(win, QEvent::MouseMove, c, Qt::NoButton, Qt::NoButton);
                    mouse(win, QEvent::MouseButtonPress, c, Qt::LeftButton, Qt::LeftButton);
                    QTimer::singleShot(60, win, [=] { mouse(win, QEvent::MouseButtonRelease, c, Qt::LeftButton, Qt::NoButton); });
                }
            }
        }
        else if (v == "key") {
            static const QHash<QString, int> K{{"Return", Qt::Key_Return}, {"Escape", Qt::Key_Escape}, {"Tab", Qt::Key_Tab},
                                               {"Down", Qt::Key_Down}, {"Up", Qt::Key_Up}, {"Space", Qt::Key_Space}};
            const QString kn = a.value(1);
            const int kc = kn.size() == 1 && kn[0].isLetter() ? int(Qt::Key_A) + (kn[0].toUpper().unicode() - u'A') : K.value(kn, 0);
            const QString kt = kn.size() == 1 ? kn.toLower() : QString();
            QKeyEvent p(QEvent::KeyPress, kc, Qt::NoModifier, kt), r(QEvent::KeyRelease, kc, Qt::NoModifier, kt);
            QCoreApplication::sendEvent(win, &p); QCoreApplication::sendEvent(win, &r);
        }
        else if (v == "type") {
            const QString t = line.mid(5);
            for (const QChar c : t) {
                QKeyEvent p(QEvent::KeyPress, 0, Qt::NoModifier, QString(c)), r(QEvent::KeyRelease, 0, Qt::NoModifier, QString(c));
                QCoreApplication::sendEvent(win, &p); QCoreApplication::sendEvent(win, &r);
            }
        }
        else if (v == "prop") {
            QObject *o = a.value(1) == u"win" ? static_cast<QObject *>(win) : static_cast<QObject *>(findObj(win, a.value(1)));
            if (!o) o = win->findChild<QObject *>(a.value(1));
            qWarning().noquote() << "[script] prop" << a.value(1) << a.value(2) << "=" << (o ? o->property(a.value(2).toUtf8()).toString() : QStringLiteral("<no object>"));
        }
        else if (v == "js") {   // evaluate in the window's QML scope (ids like win, smartEd, Playback are visible)
            QQmlExpression ex(QQmlEngine::contextForObject(win), win, line.mid(3));
            bool bad = false;
            const QVariant r = ex.evaluate(&bad);
            qWarning().noquote() << "[script] js" << line.mid(3) << "=>" << (ex.hasError() ? "ERROR " + ex.error().toString() : r.toString());
        }
        else if (v == "mark") qWarning().noquote() << "[script] mark" << line.mid(5);
        else qWarning().noquote() << "[script] unknown verb" << line;
        QTimer::singleShot(delay, win, [=] { (*step)(i + 1); });
    };
    QTimer::singleShot(qEnvironmentVariable("NYXUS_MEDIA_SCRIPT_START").toInt() > 0 ? qEnvironmentVariable("NYXUS_MEDIA_SCRIPT_START").toInt() : 4000, win, [=] { (*step)(0); });
}
} // namespace

void installDevHooks(QQmlApplicationEngine &engine, const QElapsedTimer &start)
{
    if (qEnvironmentVariableIsSet("NYXUS_MEDIA_SCRIPT") && !engine.rootObjects().isEmpty())
        if (auto *w = qobject_cast<QQuickWindow *>(engine.rootObjects().first())) {
            QDir().mkpath(qEnvironmentVariable("NYXUS_MEDIA_SHOTS"));
            runScript(w, qEnvironmentVariable("NYXUS_MEDIA_SCRIPT"), qEnvironmentVariable("NYXUS_MEDIA_SHOTS"));
            return;
        }
    const bool timing = qEnvironmentVariableIsSet("NYXUS_MEDIA_TIMING");
    const bool bench  = qEnvironmentVariableIsSet("NYXUS_MEDIA_BENCH");
    const QString shots = qEnvironmentVariable("NYXUS_MEDIA_SHOTS");
    if (!timing && !bench && shots.isEmpty()) return;
    if (engine.rootObjects().isEmpty()) return;

    auto *win = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (!win) return;
    const QElapsedTimer t0 = start;
    say(t0, QStringLiteral("QML loaded"));

    // UI-thread heartbeat: a 4 ms timer that cannot fire while the thread is
    // busy, so the gap between two ticks IS the freeze the owner would feel.
    auto hb = std::make_shared<Heartbeat>();
    hb->clock = start;
    hb->last = start.elapsed();
    hb->timer.setInterval(4);
    QObject::connect(&hb->timer, &QTimer::timeout, win, [hb, t0] {
        const qint64 now = hb->clock.elapsed();
        const qint64 gap = now - hb->last;
        hb->last = now;
        if (gap > hb->worst) hb->worst = gap;
        if (gap > 40)
            qInfo().noquote() << QStringLiteral("[timing] %1 ms stall %2 ms").arg(now - gap, 6).arg(gap);
    });
    hb->timer.start();

    auto firstFrame = std::make_shared<bool>(false);
    QObject::connect(win, &QQuickWindow::frameSwapped, win, [firstFrame, t0] {
        if (*firstFrame) return;
        *firstFrame = true;
        say(t0, QStringLiteral("first frame"));
    });

    if (!bench && shots.isEmpty()) return;

    auto *tracks = win->findChild<QAbstractItemModel *>(QStringLiteral("tracks"));
    if (!tracks) { qWarning("[bench] no model named 'tracks'"); return; }

    // Settled = the start-up scan finished and nothing reset the model for 2 s.
    struct Step { const char *prop; QString value; };
    auto steps = std::make_shared<QList<Step>>();
    if (bench) {
        *steps << Step{"sortKey", "title"} << Step{"sortKey", "album"}
               << Step{"sortKey", "artist"} << Step{"filter", "the"}
               << Step{"filter", "love"} << Step{"filter", ""};
    }
    auto runShots = std::make_shared<std::function<void()>>();
    auto runStep = std::make_shared<std::function<void(int)>>();

    // Typing in the real search box, one letter every 45 ms, as a person
    // would: counts how many times the list is re-queried and how long after
    // the last key the results are on screen.
    auto runTyping = std::make_shared<std::function<void()>>();
    *runTyping = [=] {
        QObject *search = win->findChild<QObject *>(QStringLiteral("search"));
        if (!bench || !search) { QTimer::singleShot(200, win, *runShots); return; }
        auto resets = std::make_shared<int>(0);
        auto sinceLast = std::make_shared<QElapsedTimer>();
        auto conn = std::make_shared<QMetaObject::Connection>();
        *conn = QObject::connect(tracks, &QAbstractItemModel::modelReset, win, [=] {
            ++*resets;
            qInfo().noquote() << QStringLiteral("[bench] typing: list updated %1 ms after the last key, rows %2")
                                 .arg(sinceLast->isValid() ? sinceLast->elapsed() : -1).arg(tracks->rowCount());
        });
        const QStringList keys{QStringLiteral("l"), QStringLiteral("lo"), QStringLiteral("lov"), QStringLiteral("love")};
        hb->worst = 0;
        for (int k = 0; k < keys.size(); ++k)
            QTimer::singleShot(45 * k, win, [=] {
                search->setProperty("text", keys.at(k));
                if (k == keys.size() - 1) sinceLast->start();
            });
        QTimer::singleShot(45 * keys.size() + 1500, win, [=] {
            QObject::disconnect(*conn);
            qInfo().noquote() << QStringLiteral("[bench] typing \"love\" (4 keys): %1 list re-query(s), longest UI freeze %2 ms")
                                 .arg(*resets).arg(hb->worst);
            search->setProperty("text", QString());
            QTimer::singleShot(1500, win, *runShots);
        });
    };

    *runStep = [=](int i) {
        if (i >= steps->size()) { QTimer::singleShot(200, win, *runTyping); return; }
        const Step s = steps->at(i);
        auto t = std::make_shared<QElapsedTimer>();
        auto done = std::make_shared<bool>(false);
        auto conn = std::make_shared<QMetaObject::Connection>();
        *conn = QObject::connect(tracks, &QAbstractItemModel::modelReset, win, [=] {
            if (*done) return;
            *done = true;
            QObject::disconnect(*conn);
            const qint64 ms = t->elapsed();
            // Give the delegates a frame to rebuild before reading the worst
            // stall, so delegate creation is counted too.
            QTimer::singleShot(600, win, [=] {
                qInfo().noquote() << QStringLiteral("[bench] %1=\"%2\": model ready %3 ms, rows %4, longest UI freeze %5 ms")
                                     .arg(QString::fromLatin1(s.prop), s.value).arg(ms)
                                     .arg(tracks->rowCount()).arg(hb->worst);
                QTimer::singleShot(900, win, [=] { (*runStep)(i + 1); });
            });
        });
        hb->worst = 0;
        hb->last = hb->clock.elapsed();
        t->start();
        tracks->setProperty(s.prop, s.value);
    };

    *runShots = [=] {
        if (shots.isEmpty()) { if (qEnvironmentVariableIsSet("NYXUS_MEDIA_EXIT_AFTER")) QCoreApplication::quit(); return; }
        QDir().mkpath(shots);
        QStringList want = qEnvironmentVariable("NYXUS_MEDIA_SHOT_VIEWS").split(QLatin1Char(','), Qt::SkipEmptyParts);
        if (want.isEmpty()) want = QStringList{"songs", "artists", "albums"};
        auto views = std::make_shared<QStringList>(want);
        auto shoot = std::make_shared<std::function<void(int)>>();
        *shoot = [=](int i) {
            if (i >= views->size()) { QCoreApplication::quit(); return; }
            win->setProperty("view", views->at(i));
            // Covers load asynchronously; give them time to arrive.
            const int wait = qEnvironmentVariable("NYXUS_MEDIA_SHOT_WAIT").toInt();
            QTimer::singleShot(wait > 0 ? wait : 5000, win, [=] {
                const QImage img = win->grabWindow();
                const QString f = shots + QLatin1Char('/') + views->at(i) + QStringLiteral(".png");
                qInfo().noquote() << "[shots]" << f << img.size() << (img.save(f) ? "saved" : "FAILED");
                (*shoot)(i + 1);
            });
        };
        (*shoot)(0);
    };

    auto quiet = std::make_shared<QTimer>();
    quiet->setSingleShot(true);
    quiet->setInterval(2500);
    QObject::connect(tracks, &QAbstractItemModel::modelReset, quiet.get(), [quiet] { quiet->start(); });
    QObject::connect(quiet.get(), &QTimer::timeout, win, [=] {
        if (*firstFrame == false) { quiet->start(); return; }
        say(t0, QStringLiteral("settled, rows %1").arg(tracks->rowCount()));
        QObject::disconnect(quiet.get(), nullptr, win, nullptr);
        (*runStep)(0);
    });
    // The lambdas above hold `quiet` themselves, so it lives as long as the
    // process does; nothing else needs to own it.
    quiet->start();
}
