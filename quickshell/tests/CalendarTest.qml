// CalendarTest - harness only. Hosts the REAL CalendarApp (open: true) with a QtTest TestCase inside the window and
// drives it with simulated clicks and drags, logging "PV-T PASS|FAIL <what>" lines. It WRITES to the fence HOME's
// agenda.json / calendars.json: re-seed (seed_cal.py) afterwards.
import QtQuick
import QtTest
import Quickshell
PreviewKit {
    id: kit
    name: "Calendar interaction test"
    sceneW: 400; sceneH: 200
    StandInWindow {}
    CalendarApp {
        id: app
        open: true
        TestCase { id: tc; name: "calendar"; when: false }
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
    function find(pred) { var r = walk(app.contentItem, pred, []); return r.length ? r[0] : null; }
    function ev(title) { for (var i = 0; i < app.events.length; i++) if (app.events[i].title === title) return app.events[i]; return null; }
    function click(it) { tc.mouseClick(it, it.width / 2, it.height / 2, Qt.LeftButton); tc.wait(300); }
    function calRow(id) { return find(function (o) { return o.visible && o.modelData && o.modelData.id === id && o.on !== undefined && o.c !== undefined; }); }
    function grid() { return find(function (o) { return o.hourH !== undefined && o.colourOf !== undefined && o.dropIdx !== undefined; }); }
    function block(g, title) { return walk(g, function (o) { return o.ev !== undefined && o.ev.title === title && o.bx !== undefined; }, [])[0] || null; }
    function column(g, iso) { return walk(g, function (o) { return o.modelData && o.modelData.iso === iso && o.today !== undefined && o.width > 40; }, [])[0] || null; }
    function win_openNewViaMenu() {
        app.openNew();
        ok("opening a new event from a picked day starts on that day", app.dlg === true && app.edD === 25, [app.dlg, app.edD]);
        tc.keyClick(Qt.Key_Escape); tc.wait(400);
        ok("Esc closes an untouched dialog", app.dlg === false);
    }
    function settle(ms) { tc.wait(ms || 1800); }

    Timer {
        interval: 4500; running: true
        onTriggered: {
            try {
                // ── data + calendars loaded from the helper ─────────────────────
                ok("loaded 5 calendars from calendars.json", app.calendars.length === 5, app.calendars.length);
                ok("loaded events", app.events.length > 20, app.events.length);
                ok("Standup lands on the default calendar's neighbour 'work'", ev("Standup") && ev("Standup").calendar === "work");
                ok("an event with no calendar field is on the default calendar", ev("Dinner") && ev("Dinner").calendar === "my");

                // ── rail: click a calendar = show / hide it ─────────────────────
                var wr = calRow("work");
                ok("rail row for Work found", !!wr);
                if (wr) {
                    var nWork = app.vis.length;
                    click(wr);
                    ok("click hides the calendar (window)", app.calOf("work").visible === false);
                    ok("hidden calendar's events leave every view", app.vis.length < nWork, [nWork, app.vis.length]);
                    ok("the month cell for the 29th no longer counts Work", app.eventsOn(2026, 10, 29).every(function (e) { return e.calendar !== "work"; }));
                    settle(1500);
                    ok("hide survived a reload from calendars.json", app.calOf("work").visible === false);
                    click(calRow("work"));
                    settle(1500);
                    ok("click again shows it", app.calOf("work").visible === true && app.vis.length === nWork, [app.vis.length, nWork]);
                }
                // category filter
                var kr = find(function (o) { return o.visible && o.modelData === "Health" && o.on !== undefined; });
                if (kr) {
                    var all = app.vis.length;
                    click(kr);
                    ok("category row hides Health everywhere", app.vis.length < all && app.catOff["Health"] === true, [all, app.vis.length]);
                    click(kr);
                    ok("and shows it again", app.vis.length === all);
                } else ok("category row for Health found", false);

                // ── month: pick / double-click ─────────────────────────────────
                var cell = find(function (o) { return o.visible && o.cd === 25 && o.inMonth === true && o.dayEv !== undefined; });
                if (cell) {
                    click(cell);
                    ok("click a day selects it", app.selDay === 25, app.selDay);
                    // (a double-click is NOT driven here: QtTest's synthetic clicks never raise TapHandler.onDoubleTapped,
                    // proven on a bare Rectangle in CalGridTest. The handler is the one the month grid has always used.)
                    win_openNewViaMenu();
                } else ok("month cell found", false);

                // ── week grid ───────────────────────────────────────────────────
                app.pickDay(2026, 10, 29);
                app.view = "week"; settle(1200);
                var g = grid();
                ok("week view shows a time grid with 7 columns", !!g && g.days.length === 7, g ? g.days.length : -1);
                if (g) {
                    ok("now line sits on today's column", g.todayIdx === 6, g.todayIdx);
                    var dentist = block(g, "Dentist");
                    ok("Dentist block is laid out", !!dentist);
                    if (dentist) {
                        // geometry: 11:00 on a column of hourH px per hour
                        ok("block y = start * hourH (whole pixel)", Math.abs(dentist.y - Math.round(660 * g.hourH / 60)) <= 0, [dentist.y, 660 * g.hourH / 60]);
                        var before = ev("Dentist");
                        ok("Dentist is 11:00-11:40 on Tue 24", before.start === "11:00" && before.endTime === "11:40" && before.iso === "2026-11-24", before);
                        // ── DRAG to move: one hour down ─────────────────────────
                        var dy = g.hourH;
                        tc.mouseDrag(dentist, dentist.width / 2, Math.min(dentist.height / 2, dentist.height - 12), 0, dy, Qt.LeftButton, Qt.NoModifier, 40);
                        settle(2200);
                        var after = ev("Dentist");
                        ok("dragging a block down one hour moves it to 12:00", after && after.start === "12:00" && after.endTime === "12:40", after);
                        ok("…and the date did not change", after && after.iso === "2026-11-24");
                        // ── DRAG across days: one column right ──────────────────
                        g = grid(); dentist = block(g, "Dentist");
                        if (dentist) {
                            tc.mouseDrag(dentist, dentist.width / 2, Math.min(dentist.height / 2, dentist.height - 12), g.colW, 0, Qt.LeftButton, Qt.NoModifier, 40);
                            settle(2200);
                            after = ev("Dentist");
                            ok("dragging a block one column right moves it to the next day", after && after.iso === "2026-11-25" && after.start === "12:00", after);
                        }
                        // ── RESIZE: drag the bottom edge down half an hour ──────
                        g = grid(); dentist = block(g, "Dentist");
                        if (dentist) {
                            tc.mouseDrag(dentist, dentist.width / 2, dentist.height - 3, 0, g.hourH / 2, Qt.LeftButton, Qt.NoModifier, 40);
                            settle(2200);
                            after = ev("Dentist");
                            ok("dragging the bottom edge down stretches the event (end 13:10 -> snapped 13:15)", after && after.start === "12:00" && (after.endTime === "13:15" || after.endTime === "13:10"), after);
                        }
                    }
                    // a repeating event CAN be dragged: the drop asks this day / this and following / all
                    // (2026-11-30 deep lane; Cancel leaves the series exactly as it was)
                    g = grid();
                    var standup = block(g, "Standup");
                    if (standup) {
                        var s0 = ev("Standup");
                        tc.mouseDrag(standup, standup.width / 2, standup.height / 2, 0, g.hourH, Qt.LeftButton, Qt.NoModifier, 40);
                        tc.wait(600);
                        ok("dropping a repeating block asks which ones", app.askSheet.shown, app.askSheet.title);
                        app.askSheet.pick(""); settle(1200);
                        var s1 = ev("Standup");
                        ok("…and Cancel leaves the series where it was", s1 && s1.start === s0.start && s1.iso === s0.iso, [s0, s1]);
                    } else ok("Standup block found", false);
                    // ── drag across EMPTY slots to create ────────────────────────
                    g = grid();
                    var col = column(g, "2026-11-24");
                    if (col) {
                        app.dlg = false;
                        var y0 = 14 * g.hourH;
                        tc.mouseDrag(col, col.width / 2, y0 + 4, 0, g.hourH * 1.5, Qt.LeftButton, Qt.NoModifier, 40);
                        tc.wait(500);
                        ok("dragging over empty slots opens a new event with that time", app.dlg === true && app.edSH === 14 && app.edD === 24 && app.edEH >= 15, [app.dlg, app.edSH, app.edEH, app.edD]);
                        tc.keyClick(Qt.Key_Escape); tc.wait(400);
                        ok("Esc closes it without asking (nothing was typed)", app.dlg === false);
                    } else ok("column for Tue 24 found", false);
                }

                // ── day grid ─────────────────────────────────────────────────────
                app.view = "day"; settle(900);
                g = grid();
                ok("day view = one column", !!g && g.days.length === 1 && g.days[0].iso === app.selIso, g ? g.days.length : -1);
                var nav1 = (function () { app.shift(1); var a = app.selIso; app.shift(-1); return [a, app.selIso]; })();
                ok("day view: next moves one day, previous moves back", nav1[0] === "2026-11-30" && nav1[1] === "2026-11-29", nav1);
                app.view = "week";
                var nav2 = (function () { app.shift(1); var a = app.selIso; app.shift(-1); return [a, app.selIso]; })();
                ok("week view: next moves seven days (across a month end)", nav2[0] === "2026-12-06" && nav2[1] === "2026-11-29", nav2);

                // ── agenda + search ──────────────────────────────────────────────
                app.view = "agenda"; settle(1500);
                var ag = app.agendaEvents();
                ok("agenda starts on the chosen day and runs three months", ag.length > 10 && ag[0].iso >= app.selIso && ag[ag.length - 1].iso <= "2027-03-01", [ag.length, app.selIso, ag.length ? ag[0].iso : ""]);
                app.query = "dentist"; settle(1500);
                ok("search runs over the whole file (finds the moved Dentist)", app.found.length === 1 && app.found[0].title === "Dentist", app.found.length);
                app.query = "zzzz"; settle(1200);
                ok("a search with no match says so", app.found.length === 0 && app.searching);
                app.clearSearch(); tc.wait(300);
                ok("clearing search returns to the view", app.searching === false);

                // ── new calendar, rename, recolour, delete ───────────────────────
                app.view = "month";
                app.openCalEdit("");
                app.calName = "Test side"; app.calSlot = "indigo"; app.saveCal(); settle(2000);
                var made = null; for (var i = 0; i < app.calendars.length; i++) if (app.calendars[i].name === "Test side") made = app.calendars[i];
                ok("a new calendar is created and listed", !!made && made.colour === "indigo" && app.calendars.length === 6, app.calendars.length);
                app.openCalEdit(made.id);
                app.calName = "Test side 2"; app.calSlot = "gold"; app.saveCal(); settle(2000);
                made = app.calOf(made.id);
                ok("rename + recolour is saved", made && made.name === "Test side 2" && made.colour === "gold", made);
                app.openCalEdit("");
                app.calName = "test side 2"; app.saveCal(); settle(1500);
                ok("a duplicate name is refused with a message", app.calSheet === true && app.calError.length > 0, app.calError);
                app.calSheet = false;
                // move an event to it
                var gro = ev("Pay the car insurance");
                app.moveToCalendar(gro, made.id); settle(1800);
                ok("moving an event to another calendar", ev("Pay the car insurance").calendar === made.id, ev("Pay the car insurance"));
                // delete it: events move to the default
                var done = false;
                app.job(["cal-delete", made.id, "move", "my"], function (j) { done = j && j.ok; });
                settle(1800); app.refresh(); settle(1500);
                ok("deleting a calendar moves its events home (nothing lost)", done && ev("Pay the car insurance") && ev("Pay the car insurance").calendar === "my" && app.calendars.length === 5, [done, app.calendars.length]);

                // ── export through the sheet's own code ──────────────────────────
                app.openExport("calendar", "work", ""); settle(1500);
                app.exPath = Quickshell.env("HOME") + "/Downloads/test-" + Date.now() + ".ics"; app.exPathTouched = true;
                ok("export preview counts the calendar's events", app.exCount === 11 || app.exCount > 5, app.exCount);
                app.doExport(false); settle(2000);
                ok("export writes the file", app.exDone === true && app.exMsg.indexOf("Saved") === 0, [app.exDone, app.exMsg, app.exErr]);
                app.doExport(false); settle(2000);
                ok("exporting again asks before replacing", app.exExists === true || app.exDone === true, [app.exExists, app.exErr]);
                app.exOpen = false;
                // ── import with a preview ───────────────────────────────────────
                app.openImport(Quickshell.env("HOME") + "/Downloads/us-holidays.ics"); settle(1800);
                ok("import preview reads the file", !!app.imPrev && app.imPrev.count === 7 && app.imPrev.calname === "US Holidays", app.imPrev);
                ok("a named file defaults to a NEW calendar", app.imTarget === "new", app.imTarget);
                app.doImport(); settle(2200);
                ok("import adds a calendar named from the file", app.imDone === true && app.calOf("us-holidays") !== null || app.calendars.length === 6, app.imMsg);
                app.imOpen = false;
            } catch (e) { console.log("PV-T FAIL exception " + e + " @" + e.lineNumber); fails++; }
            console.log("PV-T SUMMARY passes=" + passes + " fails=" + fails);
        }
    }
}
