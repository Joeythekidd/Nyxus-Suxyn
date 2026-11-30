// CalDeepTest - harness only. Hosts the REAL CalendarApp (open) with a QtTest TestCase and drives the deep
// features the way a person would (keys, quick add, the editor's series question, drag a pill, delete + undo),
// then checks the alerts reached the shell's ONE reminder store and that one really FIRES and moves on.
// Logs "PV-T PASS|FAIL <what>". It WRITES to the fence HOME (scratch); the runner snapshots and restores it.
import QtQuick
import QtTest
import Quickshell
PreviewKit {
    id: kit
    name: "Calendar deep test"
    sceneW: 400; sceneH: 200
    StandInWindow {}
    CalendarApp {
        id: app
        open: true
        TestCase { id: tc; name: "caldeep"; when: false }
    }
    property int fails: 0
    property int passes: 0
    function ok(what, cond, extra) {
        if (cond) passes++; else fails++;
        console.log("PV-T " + (cond ? "PASS " : "FAIL ") + what + (cond ? "" : "   " + (extra === undefined ? "" : JSON.stringify(extra))));
    }
    function walk(it, pred, out) {
        if (!it) return out;
        if (pred(it)) out.push(it);
        var ch = it.children || [];
        for (var i = 0; i < ch.length; i++) walk(ch[i], pred, out);
        return out;
    }
    function ev(title, iso) {
        for (var i = 0; i < app.events.length; i++)
            if (app.events[i].title === title && (!iso || app.events[i].iso === iso)) return app.events[i];
        return null;
    }
    function pill(title, iso) {
        return walk(app.contentItem, function (o) { return o.visible && o.ev !== undefined && o.span !== undefined && o.ev && o.ev.title === title && (!iso || o.ev.iso === iso); }, [])[0] || null;
    }
    function settle(ms) { tc.wait(ms || 1800); }
    function key(k, mods) { tc.keyClick(k, mods || Qt.NoModifier); tc.wait(250); }
    function pad(n) { return (n < 10 ? "0" : "") + n; }
    function alertsFor(id) { return Reminders.items.filter(function (r) { return r && r.ref === id; }); }

    Timer {
        interval: 5000; running: true
        onTriggered: {
            try {
                // ── arm an alert that must FIRE within the run (checked at the end) ──
                var n = new Date(), d = new Date(n.getFullYear(), n.getMonth(), n.getDate(), n.getHours(), n.getMinutes() + 2);
                var fid = "";
                app.job(["save", JSON.stringify({ title: "Fire test", date: app.iso(d.getFullYear(), d.getMonth(), d.getDate()),
                                                 start: pad(d.getHours()) + ":" + pad(d.getMinutes()), repeat: "daily", interval: 2, alerts: [1] })],
                        function (j) { fid = j && j.ok ? j.id : ""; });
                settle(2000);
                app.syncAlerts(); settle(2500);
                var fa = alertsFor(fid);
                var want = d.getTime() - 60000;
                ok("the alert is armed 1 minute before the start", fa.length === 1 && fa[0].ts === want, [fa, want]);
                app.view = "month"; app.pickDay(2026, 11, 2); app.takeKeys(); settle(1500);
                // ── keyboard ────────────────────────────────────────────────────
                key(Qt.Key_Right);
                ok("→ moves to the next day", app.selIso === "2026-12-03", app.selIso);
                key(Qt.Key_Down);
                ok("↓ moves a week", app.selIso === "2026-12-10", app.selIso);
                key(Qt.Key_PageDown);
                ok("PgDn moves a month in month view", app.selIso === "2027-01-10", app.selIso);
                key(Qt.Key_Y);
                ok("Y opens the year view", app.view === "year");
                settle(1500);
                ok("…which counts events per day for the year", Object.keys(app.yearCounts).length >= 0 && app.yearMax >= 1, app.yearMax);
                key(Qt.Key_PageUp);
                ok("PgUp in the year view goes back a year", app.selYear === 2026, app.selYear);
                key(Qt.Key_M);
                key(Qt.Key_T);
                ok("T goes to today", app.selIso === app.todayIso, app.selIso);
                key(Qt.Key_Question);
                ok("? opens the shortcuts list", app.keysSheet === true);
                app.keysSheet = false; tc.wait(400); app.takeKeys();
                key(Qt.Key_Q);
                ok("Q opens quick add", app.quickOpen === true);
                app.quickOpen = false; tc.wait(400); app.takeKeys();

                // ── quick add + undo ────────────────────────────────────────────
                app.pickDay(2026, 11, 2); settle(800);
                app.setQuick("Pottery class fri 6pm @Studio 4 #personal"); settle(1200);
                ok("quick add previews what it understood", app.quickOk && app.quickPreview.indexOf("18:00") >= 0 && app.quickPreview.indexOf("Studio 4") >= 0, app.quickPreview);
                app.commitQuick(); settle(2200);
                var pc = null;
                app.pickDay(2026, 11, 4); settle(1500);
                pc = ev("Pottery class");
                ok("quick add stores it on that Friday, at 18:00, with its place + category",
                   pc && pc.iso.substring(0, 8) === "2026-12-" && pc.start === "18:00" && pc.location === "Studio 4" && pc.category === "Personal", pc);
                ok("…and offers Undo", app.undoText.indexOf("Added") === 0, app.undoText);
                app.performUndo(); settle(2000);
                ok("Undo removes it again", ev("Pottery class") === null);

                // ── editing ONE day of a series ─────────────────────────────────
                app.pickDay(2026, 11, 1); settle(1500);
                var sr = ev("Sprint review", "2026-12-01");
                ok("Sprint review is on Tue 1 Dec (every 2 weeks)", !!sr && sr.interval === 2, sr);
                app.openEdit(sr);
                ok("the editor opens the occurrence with its rule", app.dlg && app.edRepeat === "weekly" && app.edInterval === 2 && app.edD === 1, [app.edRepeat, app.edInterval, app.edD]);
                app.setStartTime(16, 0);
                ok("moving the start keeps the length", app.edEH === 17 && app.edEM === 0, [app.edEH, app.edEM]);
                app.saveDialog(); tc.wait(500);
                ok("saving a series asks which ones", app.askSheet.shown && app.askSheet.title.indexOf("repeating") >= 0, app.askSheet.title);
                app.askSheet.pick("one"); settle(2500);
                app.pickDay(2026, 11, 1); settle(1200);
                var one = ev("Sprint review", "2026-12-01");
                app.pickDay(2026, 11, 15); settle(1200);
                var other = ev("Sprint review", "2026-12-15");
                ok("'this event' moves only that day (16:00) ...", one && one.start === "16:00" && one.repeat === "none", one);
                ok("... the series keeps its time on the 15th", other && other.start === "14:00" && other.interval === 2, other);
                ok("the change can be undone", app.undoText.length > 0, app.undoText);
                app.performUndo(); settle(2200);
                app.pickDay(2026, 11, 1); settle(1200);
                one = ev("Sprint review", "2026-12-01");
                ok("undo puts the day back into the series", one && one.start === "14:00" && one.interval === 2, one);

                // ── delete + undo ───────────────────────────────────────────────
                app.pickDay(2026, 11, 9); settle(1200);
                var cs = ev("Car service", "2026-12-09");
                ok("Car service on 9 Dec", !!cs);
                app.askRemove(cs, false); tc.wait(400);
                ok("delete asks first", app.askSheet.shown);
                app.askSheet.pick("all"); settle(2200);
                ok("…then it is gone", ev("Car service") === null);
                app.takeKeys();
                key(Qt.Key_Z, Qt.ControlModifier); settle(2200);
                ok("Ctrl+Z brings it back", ev("Car service", "2026-12-09") !== null);

                // ── drag a pill to another day ──────────────────────────────────
                app.view = "month"; app.pickDay(2026, 11, 9); settle(1500);
                var p = pill("Car service", "2026-12-09");
                ok("the Car service pill is in the month grid", !!p);
                if (p) {
                    var cellW = (p.parent.width) + 4;
                    tc.mouseDrag(p, p.width / 2, p.height / 2, cellW, 0, Qt.LeftButton, Qt.NoModifier, 60);
                    settle(2500);
                    ok("dragging it one column right moves it to 10 Dec, same time", ev("Car service", "2026-12-10") && ev("Car service", "2026-12-10").start === "08:30" && ev("Car service", "2026-12-09") === null, ev("Car service"));
                }
                // a repeating pill: the drop asks
                app.pickDay(2026, 11, 8); settle(1200);
                var bp = pill("Book club", "2026-12-08");
                if (bp) {
                    tc.mouseDrag(bp, bp.width / 2, bp.height / 2, bp.parent.width + 4, 0, Qt.LeftButton, Qt.NoModifier, 60);
                    tc.wait(600);
                    ok("dropping a repeating event asks this / following / all", app.askSheet.shown && app.askSheet.title.indexOf("repeating") >= 0, app.askSheet.title);
                    app.askSheet.pick(""); tc.wait(300);
                } else ok("Book club pill found", false);

                // ── alerts reach the shell's one reminder store ─────────────────
                app.syncAlerts(); settle(2500);
                var sprint = ev("Sprint review") || sr;
                var sa = alertsFor(sprint.id);
                ok("an 'every 2 weeks' event keeps ONE armed one-off alert (the store cannot repeat it)", sa.length === 1 && sa[0].recur === "none" && sa[0].kind === "event", sa);
                var bc = null; for (var i = 0; i < app.events.length; i++) if (app.events[i].title === "Book club") bc = app.events[i];
                var ba = bc ? alertsFor(bc.id) : [];
                ok("two alerts on Book club = two armed alerts", ba.length === 2, ba);
                var before = Reminders.items.length;
                app.syncAlerts(); settle(2500);
                ok("a second sync changes nothing (no duplicates, nothing rewritten)", app.alertChanges === 0 && Reminders.items.length === before, [app.alertChanges, before, Reminders.items.length]);

                // ── …and now it must have fired, and the series moved it on ──
                var waited = 0;
                while (waited < 75000 && !Reminders.ringing.some(function (r) { return String(r.text).indexOf("Fire test") === 0; })) { tc.wait(1000); waited += 1000; }
                ok("it FIRES on time (in the ringing list, toast sent)", Reminders.ringing.some(function (r) { return String(r.text).indexOf("Fire test") === 0; }), Reminders.ringing);
                settle(4500);
                fa = alertsFor(fid);
                ok("after firing, the 'every 2 days' alert moves on to the next one (+2 days)", fa.length === 1 && fa[0].ts === want + 2 * 86400000, [fa.length ? new Date(fa[0].ts).toString() : "none", new Date(want + 2 * 86400000).toString()]);

                // ── search ──────────────────────────────────────────────────────
                app.query = "hackathon"; settle(1600);
                ok("search finds the 3-day Hackathon once", app.found.length === 1 && app.found[0].title === "Hackathon", app.found.length);
                app.clearSearch(); tc.wait(300);
            } catch (e) { console.log("PV-T FAIL exception " + e + " @" + e.lineNumber); fails++; }
            console.log("PV-T SUMMARY passes=" + passes + " fails=" + fails);
        }
    }
}
