pragma ComponentBehavior: Bound
// Nyxus Suxyn — CALENDAR. GTK layout (month grid + day rail), widget
// glass. Same agenda.json as GTK, plus Reminders so the widget calendar
// stays tied. Magma is Delete only. Today is the widget stone (elevated
// + glacier[0] ring). Category colour is a spine/dot, never a fill.
//
// APPS STEP 3. Events have a time of day (start, optional end) or are all-day;
// there is an edit dialog; every event has a stable uuid and the merge with
// the Reminders store is by id/ref, never by title. A reminder lead time
// (at time / 10 min / 1 h / 1 day) is a Reminders-store item carrying
// ref = the event id, so it fires from the shell-wide singleton (window
// closed or open) and is not shown a second time here. Repeat: daily,
// weekly, monthly, yearly (edits apply to the whole series). Category colours
// are Theme tokens (Theme.calCategoryColor), per look.
import Quickshell
import Quickshell.Io
import QtQuick
import "./appkit"
import QtQuick.Layouts
import "CalendarLayout.js" as CL

AppWindow {
    id: win

    titleText: qsTr("Calendar")
    iconName: "nyxus-calendar"
    subtitleText: win.rangeText
    open: Bus.calendarOpen
    onDismissed: Bus.calendarOpen = false
    implicitWidth: 1020
    implicitHeight: 640
    minimumSize: Qt.size(860, 520)

    property string view: "month"
    // ── MULTIPLE CALENDARS (calendars.json, via calendar-io.py) ──────────
    // A calendar is { id, name, colour (a palette SLOT), visible, count }. An event carries its
    // calendar's id; one with none belongs to the default calendar, so a calendar file written
    // before calendars existed shows exactly as it did.
    property var calendars: [{ id: "my", name: qsTr("My calendar"), colour: "teal", visible: true, count: 0 }]
    property var prefs: ({ weekStart: "mon", colourBy: "auto", weekNums: false, dayStartHour: 7, hideDone: false })
    property var catOff: ({})                // categories switched off in the rail
    property var found: []                   // search results (the whole file, not the month on screen)
    property bool searching: false
    property bool searchBusy: false
    property bool searchCut: false
    property string loadedA: ""              // the days win.events covers
    property string loadedB: ""
    property var viewBeforeSearch: ""
    readonly property int weekStart: win.prefs.weekStart === "sun" ? 0 : 1
    readonly property bool wideWin: win.width >= 1100
    readonly property bool tallWin: win.height >= 700
    property int viewYear: new Date().getFullYear()
    property int viewMonth: new Date().getMonth()
    property int selYear: new Date().getFullYear()
    property int selMonth: new Date().getMonth()
    property int selDay: new Date().getDate()
    property var events: []
    property string query: ""
    property string draft: ""

    // ── edit dialog state ────────────────────────────────────────────
    property bool dlg: false
    property string edId: ""
    property string edSource: "event"       // "event" (agenda.json) | "reminder" (Reminders store)
    property string edTitle: ""
    property string edLocation: ""
    property string edNotes: ""
    property int edY: new Date().getFullYear()
    property int edM: new Date().getMonth()
    property int edD: new Date().getDate()
    property bool edAllDay: false
    property int edSH: 9
    property int edSM: 0
    property bool edHasEnd: false
    property int edEH: 10
    property int edEM: 0
    property string edCat: "General"
    property string edCal: "my"
    property string edRepeat: "none"
    property int edRemind: -1
    property string edError: ""
    property string edOccIso: ""
    property string edOccRepeat: "none"
    property string importPath: ""
    property string importMsg: ""
    readonly property var repeats: [
        { id: "none", label: qsTr("Never") }, { id: "daily", label: qsTr("Daily") },
        { id: "weekly", label: qsTr("Weekly") }, { id: "monthly", label: qsTr("Monthly") },
        { id: "yearly", label: qsTr("Yearly") }
    ]
    readonly property var reminds: [
        { min: -1, label: qsTr("None") }, { min: 0, label: qsTr("At time") },
        { min: 10, label: qsTr("10 min") }, { min: 60, label: qsTr("1 hour") },
        { min: 1440, label: qsTr("1 day") }
    ]

    // ── calendar colour SLOTS → Theme tokens (never a hex): the file stores the slot, the look decides the colour
    readonly property var slots: ["teal", "azure", "violet", "green", "plum", "indigo", "gold", "accent"]
    function slotColour(slot) {
        switch (String(slot)) {
        case "azure":  return Theme.calWork;
        case "violet": return Theme.calPersonal;
        case "green":  return Theme.calHealth;
        case "plum":   return Theme.calBirthday;
        case "indigo": return Theme.calTravel;
        case "gold":   return Theme.goldGlow;
        case "accent": return Theme.accent;
        default:       return Theme.calGeneral;
        }
    }
    function calOf(id) {
        for (var i = 0; i < win.calendars.length; i++) if (win.calendars[i].id === id) return win.calendars[i];
        return win.calendars.length ? win.calendars[0] : null;
    }
    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color iceFocus: Theme.stateLayer[0]
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property var monthNames: ["January", "February", "March", "April",
                                       "May", "June", "July", "August",
                                       "September", "October", "November", "December"]
    // Names only: the colours are Theme tokens (Theme.calCategoryColor).
    readonly property var cats: ["General", "Work", "Personal", "Health", "Birthday", "Travel", "Urgent"]
    // The colour of an event: its calendar's, or its category's (Settings in the toolbar's gear).
    // An alarm from the Reminders store belongs to no calendar and no category.
    // "auto" colours by category until there is a second calendar to tell apart, then by calendar: a
    // file that has only ever had one calendar keeps the category colours it always showed
    readonly property bool byCalendar: win.prefs.colourBy === "calendar" || (win.prefs.colourBy !== "category" && win.calendars.length > 1)
    function colourOf(ev) {
        if (!ev || ev.source === "reminders") return Theme.calGeneral;
        return win.byCalendar ? win.slotColour(ev.calColour) : Theme.calCategoryColor(ev.category);
    }
    function p2(n) { return (n < 10 ? "0" : "") + n; }
    function hm(h, m) { return win.p2(h) + ":" + win.p2(m); }
    function rowTime(ev) {
        if (!ev) return "";
        if (ev.allDay) return qsTr("All day");
        return ev.start ? ev.start + (ev.endTime ? "–" + ev.endTime : "") : "";
    }
    readonly property var monthShort: ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    // what the toolbar calls the span on screen, per view
    readonly property string rangeText: {
        if (win.view === "week") return CL.rangeLabel(win.weekDays, win.monthShort);
        if (win.view === "day") return Qt.formatDate(new Date(win.selYear, win.selMonth, win.selDay), "ddd d MMM yyyy");
        if (win.view === "agenda") return qsTr("From %1").arg(Qt.formatDate(new Date(win.selYear, win.selMonth, win.selDay), "d MMM yyyy"));
        return win.monthNames[win.viewMonth] + " " + win.viewYear;
    }
    // the clock the grids and the TODAY marks follow (it used to be read once, at load)
    property var now: new Date()
    Timer {
        interval: 30000; repeat: true; running: win.visible
        onTriggered: {
            var n = new Date();
            if (n.getDate() !== win.now.getDate()) win.refresh();
            win.now = n;
        }
    }
    readonly property bool use12h: Prefs.timeFmt.indexOf("AP") >= 0 || Prefs.timeFmt.indexOf("ap") >= 0
    readonly property var weekDays: CL.weekOf(win.selYear, win.selMonth, win.selDay, win.weekStart)
    readonly property var dayCols: [{ y: win.selYear, m: win.selMonth, d: win.selDay,
                                      iso: win.iso(win.selYear, win.selMonth, win.selDay),
                                      dow: new Date(win.selYear, win.selMonth, win.selDay).getDay() }]
    readonly property string todayIso: win.iso(win.now.getFullYear(), win.now.getMonth(), win.now.getDate())
    readonly property string selIso: win.iso(win.selYear, win.selMonth, win.selDay)
    readonly property int monthWeeks: CL.weeksIn(win.viewYear, win.viewMonth, win.weekStart)

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/calendar-io.py"; }
    function daysInMonth(y, m) { return new Date(y, m + 1, 0).getDate(); }
    function firstOffset(y, m) { return (new Date(y, m, 1).getDay() - win.weekStart + 7) % 7; }
    function iso(y, m, d) {
        var mm = (m + 1) < 10 ? "0" + (m + 1) : String(m + 1);
        var dd = d < 10 ? "0" + d : String(d);
        return y + "-" + mm + "-" + dd;
    }
    function padRange() {
        var off = win.firstOffset(win.viewYear, win.viewMonth);
        var start = new Date(win.viewYear, win.viewMonth, 1 - off);
        var end = new Date(start.getFullYear(), start.getMonth(), start.getDate() + win.monthWeeks * 7 - 1);
        return [win.iso(start.getFullYear(), start.getMonth(), start.getDate()),
                win.iso(end.getFullYear(), end.getMonth(), end.getDate())];
    }
    // The days each view needs. Month: the 6x7 (or 5x7) grid. Week: its days and a week either side, so
    // paging a week does not wait on the helper. Day: three days. Agenda: three months ahead.
    function needRange() {
        function addDays(y, m, d, n) { var x = new Date(y, m, d + n); return win.iso(x.getFullYear(), x.getMonth(), x.getDate()); }
        if (win.view === "week") {
            var w = win.weekDays;
            return [addDays(w[0].y, w[0].m, w[0].d, -7), addDays(w[6].y, w[6].m, w[6].d, 7)];
        }
        if (win.view === "day") return [addDays(win.selYear, win.selMonth, win.selDay, -3), addDays(win.selYear, win.selMonth, win.selDay, 3)];
        if (win.view === "agenda") return [addDays(win.selYear, win.selMonth, win.selDay, -1), addDays(win.selYear, win.selMonth, win.selDay, 92)];
        return win.padRange();
    }
    function refresh() {
        var r = win.needRange();
        win.loadedA = r[0]; win.loadedB = r[1];
        rangeProc.command = ["python3", win.io(), "range", r[0], r[1]];
        rangeProc.running = false;
        rangeProc.running = true;
    }
    // reload only when the view has walked out of what is already loaded
    function ensureLoaded() {
        var r = win.needRange();
        if (!win.loadedA.length || r[0] < win.loadedA || r[1] > win.loadedB) win.refresh();
    }
    onViewChanged: { if (win.view !== "month") { win.viewYear = win.selYear; win.viewMonth = win.selMonth; } win.ensureLoaded(); }
    onWeekStartChanged: win.refresh()

    // Does an event survive the rail's filters? (A calendar switched off, a category switched off,
    // completed alarms hidden.) The grids, the counts and the stat tiles all go through this one gate.
    function passes(ev) {
        if (!ev) return false;
        if (ev.calHidden) return false;
        if (ev.source !== "reminders" && win.catOff[ev.category || "General"]) return false;
        if (win.prefs.hideDone && ev.done) return false;
        return true;
    }
    readonly property var vis: {
        var out = [];
        for (var i = 0; i < win.events.length; i++) if (win.passes(win.events[i])) out.push(win.events[i]);
        return out;
    }
    function eventsOn(y, m, d) {
        var key = win.iso(y, m, d);
        var out = [];
        for (var i = 0; i < win.vis.length; i++) {
            if (win.vis[i].iso !== key) continue;
            out.push(win.vis[i]);
        }
        // De-duplicate by ID, never by title: two events called "Standup" on one
        // day are two events. A Reminders item with a `ref` is the ALERT for an
        // agenda event (its lead-time reminder), not an entry of its own, so it
        // is never listed here; anything else in the store is listed once.
        var seen = {};
        for (var s0 = 0; s0 < out.length; s0++)
            if (out[s0].id) seen[out[s0].id] = true;
        var rem = Reminders.forDay(y, m, d);
        for (var j = 0; j < rem.length; j++) {
            var r = rem[j];
            if (r.ref || seen[r.id]) continue;
            var t = r.text || "";
            if (win.prefs.hideDone && r.done) continue;
            seen[r.id] = true;
            var rt = new Date(r.ts);
            out.push({
                id: r.id, title: t, category: "General", iso: key, allDay: false,
                start: win.hm(rt.getHours(), rt.getMinutes()), endTime: "", end: "",
                repeat: r.recur || "none", remind: -1,
                done: !!r.done, kind: r.kind || "reminder", source: "reminders", ts: r.ts
            });
        }
        out.sort(function (a, b) {
            var ka = a.allDay ? "" : (a.start || "");
            var kb = b.allDay ? "" : (b.start || "");
            return ka < kb ? -1 : (ka > kb ? 1 : 0);
        });
        return out;
    }
    function selEvents() { return win.eventsOn(win.selYear, win.selMonth, win.selDay); }

    // ── APP KIT · the figures the summary strip carries ──────────────────
    // They are counted off `win.events`, the store the month grid already
    // draws from, so nothing here is a second source of truth and nothing is
    // a placeholder. Owner 2026-11-29: an app says everything it knows.
    function monthCount() {
        var pre = win.iso(win.viewYear, win.viewMonth, 1).substring(0, 7), n = 0;
        for (var i = 0; i < win.vis.length; i++)
            if (String(win.vis[i].iso).substring(0, 7) === pre) n++;
        return n;
    }
    function aheadCount(days) {
        var from = new Date(win.now.getFullYear(), win.now.getMonth(), win.now.getDate());
        var to = new Date(from.getFullYear(), from.getMonth(), from.getDate() + days);
        var a = win.iso(from.getFullYear(), from.getMonth(), from.getDate());
        var b = win.iso(to.getFullYear(), to.getMonth(), to.getDate());
        var n = 0;
        for (var i = 0; i < win.vis.length; i++) {
            var k = String(win.vis[i].iso);
            if (k >= a && k <= b) n++;
        }
        return n;
    }
    function allDayCount() {
        var n = 0;
        for (var i = 0; i < win.vis.length; i++) if (win.vis[i].allDay) n++;
        return n;
    }
    function timedCount() { return win.vis.length - win.allDayCount(); }
    // events per category among the visible CALENDARS (the category filter itself must not zero its own count)
    function categoryCount(cat) {
        var n = 0;
        for (var i = 0; i < win.events.length; i++) {
            var e = win.events[i];
            if (e.calHidden) continue;
            var c = e.source === "reminders" ? "General" : (e.category || "General");
            if (c === cat) n++;
        }
        return n;
    }
    function visibleCalendars() {
        var n = 0;
        for (var i = 0; i < win.calendars.length; i++) if (win.calendars[i].visible) n++;
        return n;
    }
    // hours of timed events booked on a day, e.g. "3.5" — what "how busy am I" is
    function bookedHours(y, m, d) {
        var min = 0, ev = win.eventsOn(y, m, d);
        for (var i = 0; i < ev.length; i++) {
            if (ev[i].allDay) continue;
            var sp = CL.spanOf(ev[i], 30);
            if (sp) min += sp.e - sp.s;
        }
        return min === 0 ? "" : (Math.round(min / 6) / 10).toString();
    }
    // the next timed event still ahead today: "16:00" (empty when none)
    function nextToday() {
        var ev = win.eventsOn(win.now.getFullYear(), win.now.getMonth(), win.now.getDate());
        var nm = win.now.getHours() * 60 + win.now.getMinutes();
        for (var i = 0; i < ev.length; i++) {
            var s = CL.minutesOf(ev[i].start);
            if (!ev[i].allDay && s >= nm) return CL.timeLabel(s, win.use12h);
        }
        return "";
    }
    function sourceCount(src) {
        var n = 0;
        for (var i = 0; i < win.vis.length; i++)
            if (String(win.vis[i].source || "") === src) n++;
        return n;
    }
    // ISO-8601 week number of a date. A calendar that cannot say which week
    // you are looking at is missing a feature, not just a label.
    function isoWeek(y, m, d) {
        var t = new Date(Date.UTC(y, m, d));
        var day = (t.getUTCDay() + 6) % 7;              // Monday = 0
        t.setUTCDate(t.getUTCDate() - day + 3);         // the week's Thursday
        var first = new Date(Date.UTC(t.getUTCFullYear(), 0, 4));
        var fday = (first.getUTCDay() + 6) % 7;
        first.setUTCDate(first.getUTCDate() - fday + 3);
        return 1 + Math.round((t - first) / 604800000);
    }
    // the figures on the summary strip: everything the window knows, empty ones dropped, held to one
    // row (seven) unless the window is wide enough for the lot
    function statList() {
        var n = win.now, t = win.eventsOn(n.getFullYear(), n.getMonth(), n.getDate()), sel = win.selEvents();
        var all = [{ label: qsTr("Today"), value: String(t.length), lit: win.isToday(win.selYear, win.selMonth, win.selDay) },
                   { label: qsTr("Selected"), value: String(sel.length) },
                   { label: qsTr("This month"), value: String(win.monthCount()) },
                   { label: qsTr("Next 7 days"), value: String(win.aheadCount(7)) },
                   { label: qsTr("Booked today"), value: win.bookedHours(n.getFullYear(), n.getMonth(), n.getDate()), unit: "h" },
                   { label: qsTr("Next up"), value: win.nextToday() },
                   { label: qsTr("Calendars"), value: win.calendars.length > 1 ? win.visibleCalendars() + "/" + win.calendars.length : "" },
                   { label: qsTr("Timed"), value: String(win.timedCount()) },
                   { label: qsTr("All day"), value: String(win.allDayCount()) },
                   { label: qsTr("Week"), value: String(win.isoWeek(win.selYear, win.selMonth, win.selDay)) },
                   { label: qsTr("Reminders"), value: String(win.sourceCount("reminders")) }];
        var out = [];
        for (var i = 0; i < all.length; i++) if (all[i].value !== "") out.push(all[i]);
        if (win.tallWin === false) return [];             // a short window gives the room to the grid (the row says it)
        return win.wideWin ? out : out.slice(0, 7);
    }
    // the one line under the day on the summary row: how many, how long, what is next
    function daySummary() {
        var sel = win.selEvents(), bits = [];
        bits.push(sel.length === 0 ? qsTr("Nothing on this day") : sel.length === 1 ? qsTr("1 event on this day") : qsTr("%1 events on this day").arg(sel.length));
        var hrs = win.bookedHours(win.selYear, win.selMonth, win.selDay);
        if (hrs !== "") bits.push(qsTr("%1 h booked").arg(hrs));
        if (win.isToday(win.selYear, win.selMonth, win.selDay)) {
            var nx = win.nextToday();
            if (nx !== "") bits.push(qsTr("next at %1").arg(nx));
        }
        return bits.join("  ·  ");
    }
    // every event on the days the week/day grid shows
    function gridEvents() {
        var days = win.view === "week" ? win.weekDays : win.dayCols, out = [];
        for (var i = 0; i < days.length; i++) out = out.concat(win.eventsOn(days[i].y, days[i].m, days[i].d));
        return out;
    }
    // what is coming: from the chosen day, three months on
    function agendaEvents() {
        var out = [];
        for (var k = 0; k < 92; k++) {
            var d = new Date(win.selYear, win.selMonth, win.selDay + k);
            out = out.concat(win.eventsOn(d.getFullYear(), d.getMonth(), d.getDate()));
        }
        return out;
    }
    function tomorrowIso() {
        var d = new Date(win.now.getFullYear(), win.now.getMonth(), win.now.getDate() + 1);
        return win.iso(d.getFullYear(), d.getMonth(), d.getDate());
    }
    function canMoveTimed(ev) { return win.canMove(ev) && !ev.allDay && String(ev.start || "").length > 0; }
    function shift(dir) {
        if (win.view === "week") { win.moveSel(7 * dir); return; }
        if (win.view === "day") { win.moveSel(dir); return; }
        if (win.view === "agenda") { win.moveSel(7 * dir); return; }
        var m = win.viewMonth + dir;
        var y = win.viewYear;
        if (m < 0) { m = 11; y--; }
        if (m > 11) { m = 0; y++; }
        win.viewMonth = m;
        win.viewYear = y;
        win.refresh();
    }
    function goToday() {
        var n = new Date();
        win.viewYear = n.getFullYear();
        win.viewMonth = n.getMonth();
        win.selYear = n.getFullYear();
        win.selMonth = n.getMonth();
        win.selDay = n.getDate();
        win.refresh();
    }
    function pickDay(y, m, d) {
        win.selYear = y; win.selMonth = m; win.selDay = d;
        if (m !== win.viewMonth || y !== win.viewYear) {
            win.viewYear = y; win.viewMonth = m;
            win.refresh();
        } else {
            win.ensureLoaded();
        }
    }
    function pickIso(iso) {
        var p = String(iso).split("-");
        if (p.length === 3) win.pickDay(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10));
    }
    // ── Redesign build phase, INTERACTION_GAPS §6: the keyboard moves through days and months, a
    // double-click on a day starts an event there, right-click opens a menu on a day or an event,
    // Delete removes the event the keyboard is on, the wheel turns the months, an event can be
    // dragged to another day, and an .ics file dropped on the window is imported. ──
    property int evCur: -1                   // the keyboard's row among the chosen day's events
    function takeKeys() { keyHost.forceActiveFocus(); }
    function moveSel(days) {
        var d = new Date(win.selYear, win.selMonth, win.selDay + days);
        win.evCur = -1;
        win.pickDay(d.getFullYear(), d.getMonth(), d.getDate());
    }
    function moveSelMonths(n) {
        var d = new Date(win.selYear, win.selMonth + n, 1);
        var last = win.daysInMonth(d.getFullYear(), d.getMonth());
        win.evCur = -1;
        win.pickDay(d.getFullYear(), d.getMonth(), Math.min(win.selDay, last));
    }
    function isToday(y, m, d) { var n = new Date(); return y === n.getFullYear() && m === n.getMonth() && d === n.getDate(); }
    // a one-off event of the calendar's own can be moved by dragging; a repeating one and an alarm
    // from the reminders store cannot (moving one occurrence is a different question), so they are
    // not offered the drag at all
    function canMove(ev) { return !!ev && !!ev.id && ev.source !== "reminders" && (!ev.repeat || ev.repeat === "none"); }
    function moveEvent(ev, y, m, d) {
        if (!win.canMove(ev)) return false;
        if (win.iso(y, m, d) === String(ev.iso || "")) return false;
        win.openEdit(ev);
        win.dlg = false;
        win.edY = y; win.edM = m; win.edD = d;
        win.saveDialog();
        return true;
    }
    // a copy of an event, opened in the dialog on the day it was taken from; nothing is stored until Save
    function duplicateEvent(ev) {
        if (!ev || ev.source === "reminders") return;
        win.openEdit(ev);
        win.edId = "";
        var parts = String(ev.iso || "").split("-");
        if (parts.length === 3) { win.edY = parseInt(parts[0], 10); win.edM = parseInt(parts[1], 10) - 1; win.edD = parseInt(parts[2], 10); }
        win.edOccIso = ""; win.edOccRepeat = "none";
    }
    function eventMenu(ev) {
        var rows = [];
        if (!ev) return rows;
        rows.push({ label: qsTr("Edit"), icon: "pen", action: function () { win.openEdit(ev); } });
        if (ev.source !== "reminders") {
            rows.push({ label: qsTr("Duplicate"), icon: "card", action: function () { win.duplicateEvent(ev); } });
            rows.push({ label: qsTr("Export event…"), icon: "share", action: function () { win.openExport("event", ev.id, String(ev.title || "")); } });
            // move it to another calendar: one row per OTHER calendar
            var cur = ev.calendar || "my";
            var moves = [];
            for (var i = 0; i < win.calendars.length && moves.length < 6; i++) {
                var c = win.calendars[i];
                if (c.id === cur) continue;
                moves.push({ label: qsTr("Move to %1").arg(c.name), icon: "layers", action: (function (cid) {
                    return function () { win.moveToCalendar(ev, cid); }; })(c.id) });
            }
            if (moves.length) { rows.push({ separator: true }); rows = rows.concat(moves); }
        }
        rows.push({ separator: true });
        rows.push({ label: qsTr("Delete"), icon: "trash", hint: "Del", danger: true, confirm: false, why: "asks-itself", action: function () { win.askRemove(ev, false); } });
        return rows;
    }
    function dayMenu(y, m, d) {
        var rows = [{ label: qsTr("New event here"), icon: "plus", hint: "Enter",
                      action: function () { win.pickDay(y, m, d); win.openNew(); } }];
        if (!win.isToday(win.selYear, win.selMonth, win.selDay) || win.viewMonth !== new Date().getMonth() || win.viewYear !== new Date().getFullYear())
            rows.push({ label: qsTr("Go to today"), icon: "cal", hint: "Home", action: function () { win.goToday(); } });
        rows.push({ label: qsTr("Week view"), icon: "grid", hint: "W", action: function () { win.pickDay(y, m, d); win.view = "week"; } });
        rows.push({ label: qsTr("Day view"), icon: "clock", hint: "D", action: function () { win.pickDay(y, m, d); win.view = "day"; } });
        return rows;
    }
    function openEventMenu(ev) {
        var r = win.eventMenu(ev);
        if (r.length) Menu.openAtPointer(r, null, String(ev.title || qsTr("Event")), 0, 0);
    }
    function openDayMenu(y, m, d) {
        win.pickDay(y, m, d);
        Menu.openAtPointer(win.dayMenu(y, m, d), null, d + " " + win.monthNames[m] + " " + y, 0, 0);
    }
    function findEvent(id, isoDay) {
        for (var i = 0; i < win.events.length; i++)
            if (String(win.events[i].id) === String(id) && (!isoDay || String(win.events[i].iso || "") === String(isoDay))) return win.events[i];
        return null;
    }
    // One place for the window's keys (not while the dialog is up, and not while a field has the keys).
    function onKey(key, mods) {
        if (win.dlg || ask.shown || win.sheetOpen) return false;
        var ctrl = (mods & Qt.ControlModifier) !== 0;
        var shift = (mods & Qt.ShiftModifier) !== 0;
        if (mods & Qt.AltModifier) return false;
        var day = win.selEvents();
        switch (key) {
        case Qt.Key_Left:  win.moveSel(-1); return true;
        case Qt.Key_Right: win.moveSel(1); return true;
        case Qt.Key_Up:    win.moveSel(-7); return true;
        case Qt.Key_Down:  win.moveSel(7); return true;
        case Qt.Key_PageUp:   win.moveSelMonths(shift ? -12 : -1); return true;
        case Qt.Key_PageDown: win.moveSelMonths(shift ? 12 : 1); return true;
        case Qt.Key_Home:
        case Qt.Key_T:
            win.evCur = -1; win.goToday(); return true;
        case Qt.Key_Tab:
            if (!day.length) return false;
            win.evCur = (win.evCur + 1) % day.length; return true;
        case Qt.Key_Backtab:
            if (!day.length) return false;
            win.evCur = (win.evCur + day.length - 1 + (win.evCur < 0 ? 1 : 0)) % day.length; return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (win.evCur >= 0 && win.evCur < day.length) win.openEdit(day[win.evCur]);
            else win.openNew();
            return true;
        case Qt.Key_N:
            if (ctrl || mods === 0) { win.openNew(); return true; }
            return false;
        case Qt.Key_M: if (mods === 0) { win.view = "month"; return true; } return false;
        case Qt.Key_W: if (mods === 0) { win.view = "week"; return true; } return false;
        case Qt.Key_D: if (mods === 0) { win.view = "day"; return true; } return false;
        case Qt.Key_A: if (mods === 0) { win.view = "agenda"; return true; } return false;
        case Qt.Key_Slash: searchField.forceActiveFocus(); return true;
        case Qt.Key_E: if (ctrl) { win.openExport("visible", "", ""); return true; } return false;
        case Qt.Key_I: if (ctrl) { win.openImport(""); return true; } return false;
        case Qt.Key_Delete:
            if (win.evCur >= 0 && win.evCur < day.length) { win.askRemove(day[win.evCur], false); return true; }
            if (day.length === 1) { win.askRemove(day[0], false); return true; }
            return false;
        case Qt.Key_Menu:
            if (win.evCur >= 0 && win.evCur < day.length) win.openEventMenu(day[win.evCur]);
            else win.openDayMenu(win.selYear, win.selMonth, win.selDay);
            return true;
        }
        return false;
    }
    // Quick add: an ALL-DAY event on the selected day, no alert. (It used to
    // be forced to 09:00 and filed twice; use the dialog for a time or an alert.)
    function addDraft() {
        var t = win.draft.trim();
        if (!t.length) return;
        var day = win.iso(win.selYear, win.selMonth, win.selDay);
        addProc.command = ["python3", win.io(), "add", t, day];
        addProc.running = false;
        addProc.running = true;
        win.draft = "";
        draftField.text = "";
    }
    // Ask first (fix-apps). A repeating event asks which part to remove.
    function askRemove(ev, fromDialog) {
        if (!ev || !ev.id) return;
        var title = String(ev.title || qsTr("this item"));
        var spec = { detail: title + (ev.iso ? "  ·  " + ev.iso : ""), cancelLabel: qsTr("Keep it") };
        var rep = ev.repeat && ev.repeat !== "none";
        if (ev.source === "reminders") {
            spec.title = qsTr("Delete this reminder?");
            spec.body = rep ? qsTr("It repeats. Deleting removes every repeat of it.") : qsTr("It is removed from your list.");
            spec.choices = [{ id: "all", label: qsTr("Delete"), danger: true }];
        } else if (rep) {
            spec.title = qsTr("Delete a repeating event");
            spec.body = qsTr("This event repeats. Which ones do you want to delete?");
            spec.choices = [{ id: "one", label: qsTr("This event"), danger: true },
                            { id: "following", label: qsTr("This and following"), danger: true },
                            { id: "all", label: qsTr("All events"), danger: true }];
        } else {
            spec.title = qsTr("Delete this event?");
            spec.body = qsTr("It is removed from your calendar.");
            spec.choices = [{ id: "all", label: qsTr("Delete"), danger: true }];
        }
        ask.show(spec, function (id) {
            if (id === "") return;
            win.removeEvent(ev, id);
            if (fromDialog) win.dlg = false;
        });
    }
    function removeEvent(ev, mode) {
        if (!ev || !ev.id) return;
        mode = mode || "all";
        if (ev.source === "reminders")
            Reminders.remove(ev.id);
        else {
            if (mode === "all")
                Reminders.removeByRef(ev.id);        // its lead-time alert goes with it
            delProc.command = ["python3", win.io(), "delete", ev.id, mode, String(ev.iso || "")];
            delProc.running = false;
            delProc.running = true;
        }
        win.refresh();
    }
    // A plain message the person must see (a failed save, a damaged file).
    function tell(title, body, onOk) {
        ask.show({ title: title, body: body, choices: onOk ? [{ id: "ok", label: qsTr("Got it") }] : [],
                   defaultId: onOk ? "ok" : "", cancelLabel: onOk ? qsTr("Remind me later") : qsTr("OK") },
                 function (id) { if (id === "ok" && onOk) onOk(); });
    }
    function showNotices(list) {
        if (!list || !list.length || ask.shown) return;
        var paths = [], txt = [];
        for (var i = 0; i < list.length; i++) { paths.push(list[i].file); txt.push(list[i].text); }
        win.tell(qsTr("A saved file was damaged"), txt.join("\n\n"), function () {
            ackProc.command = ["python3", win.io(), "ack-notices"].concat(paths);
            ackProc.running = false;
            ackProc.running = true;
        });
    }

    // ── dialog close rules: Esc/scrim/Cancel close the DIALOG, and ask first
    // when there are unsaved edits (never the whole window).
    property string edSnap: ""
    function snapEd() {
        return JSON.stringify([win.edTitle, win.edLocation, win.edNotes, win.edY, win.edM, win.edD,
                               win.edAllDay, win.edSH, win.edSM, win.edHasEnd, win.edEH, win.edEM,
                               win.edCat, win.edCal, win.edRepeat, win.edRemind]);
    }
    function closeDialog() {
        if (!win.dlg) return;
        if (win.snapEd() === win.edSnap) { win.dlg = false; return; }
        ask.show({ title: qsTr("Discard your changes?"),
                   body: qsTr("You changed this event but have not saved it."),
                   choices: [{ id: "discard", label: qsTr("Discard changes"), danger: true }],
                   defaultId: "", cancelLabel: qsTr("Keep editing") },
                 function (id) { if (id === "discard") win.dlg = false; });
    }
    onDlgChanged: {
        if (win.dlg) {
            win.edSnap = win.snapEd();
            dialogLayer.forceActiveFocus();
        }
    }

    // ── dialog ───────────────────────────────────────────────────────
    function openNew() {
        win.edId = "";
        win.edSource = "event";
        win.edTitle = win.draft.trim();
        win.edLocation = ""; win.edNotes = "";
        win.edY = win.selYear; win.edM = win.selMonth; win.edD = win.selDay;
        win.edAllDay = false;
        var n = new Date();
        win.edSH = Math.min(23, n.getHours() + 1); win.edSM = 0;
        win.edHasEnd = false; win.edEH = Math.min(23, win.edSH + 1); win.edEM = 0;
        win.edCat = "General"; win.edRepeat = "none"; win.edRemind = -1;
        win.edCal = win.newEventCalendar();
        win.edError = "";
        win.edOccIso = ""; win.edOccRepeat = "none";
        win.dlg = true;
    }
    // a new event goes on the calendar you are looking at: the only one showing, else the default
    function newEventCalendar() {
        var only = "", n = 0;
        for (var i = 0; i < win.calendars.length; i++)
            if (win.calendars[i].visible) { n++; only = win.calendars[i].id; }
        return n === 1 ? only : "my";
    }
    // a new event opened with a time already chosen (a double-click or a drag on the time grid)
    function openNewAt(iso, startMin, endMin) {
        win.pickIso(iso);
        win.openNew();
        win.edAllDay = false;
        win.edSH = Math.floor(startMin / 60) % 24; win.edSM = startMin % 60;
        var e = Math.min(1439, endMin > startMin ? endMin : startMin + 60);
        win.edHasEnd = true; win.edEH = Math.floor(e / 60); win.edEM = e % 60;
        win.edSnap = win.snapEd();
    }
    function openEdit(ev) {
        if (!ev) return;
        win.edError = "";
        win.edOccIso = String(ev.iso || "");
        win.edOccRepeat = ev.repeat || "none";
        win.edId = ev.id;
        win.edTitle = ev.title;
        if (ev.source === "reminders") {
            var r = new Date(ev.ts);
            win.edSource = "reminder";
            win.edY = r.getFullYear(); win.edM = r.getMonth(); win.edD = r.getDate();
            win.edAllDay = false; win.edSH = r.getHours(); win.edSM = r.getMinutes();
            win.edHasEnd = false; win.edCat = "General";
            win.edRepeat = ev.repeat || "none"; win.edRemind = -1;
            win.edLocation = ""; win.edNotes = "";
        } else {
            win.edSource = "event";
            var bd = String(ev.baseDate || ev.iso).split("-");    // a series is edited from its start
            win.edY = parseInt(bd[0], 10); win.edM = parseInt(bd[1], 10) - 1; win.edD = parseInt(bd[2], 10);
            win.edAllDay = !!ev.allDay;
            var st = String(ev.start || "09:00").split(":");
            win.edSH = parseInt(st[0], 10); win.edSM = parseInt(st[1], 10);
            win.edHasEnd = !!ev.endTime;
            var en = String(ev.endTime || "10:00").split(":");
            win.edEH = parseInt(en[0], 10); win.edEM = parseInt(en[1], 10);
            win.edCat = ev.category || "General";
            win.edCal = ev.calendar || "my";
            win.edRepeat = ev.repeat || "none";
            win.edRemind = ev.remind === undefined ? -1 : ev.remind;
            win.edLocation = ev.location || ""; win.edNotes = ev.notes || "";
        }
        win.dlg = true;
    }
    function shiftEd(days, months) {
        var d = new Date(win.edY, win.edM + months, win.edD + days);
        win.edY = d.getFullYear(); win.edM = d.getMonth(); win.edD = d.getDate();
    }
    function saveDialog() {
        var t = win.edTitle.trim();
        if (!t.length) { win.edError = qsTr("Give it a title."); return; }
        if (win.edSource === "reminder") {
            var ts = new Date(win.edY, win.edM, win.edD, win.edSH, win.edSM, 0, 0).getTime();
            Reminders.update(win.edId, { text: t, ts: ts, recur: win.edRepeat });
            win.dlg = false;
            win.refresh();
            return;
        }
        var p = {
            title: t, date: win.iso(win.edY, win.edM, win.edD), allDay: win.edAllDay,
            start: win.hm(win.edSH, win.edSM),
            end: (!win.edAllDay && win.edHasEnd) ? win.hm(win.edEH, win.edEM) : "",
            category: win.edCat, calendar: win.edCal, repeat: win.edRepeat, remind: win.edRemind,
            location: win.edLocation, notes: win.edNotes
        };
        if (win.edId.length) p.id = win.edId;
        saveProc.command = ["python3", win.io(), "save", JSON.stringify(p)];
        saveProc.running = false;
        saveProc.running = true;
    }
    // After the helper stores the event: (re)build its alert in the Reminders
    // store. Alert time = event time (09:00 for all-day) minus the lead.
    function syncAlert(j) {
        Reminders.removeByRef(j.id);
        if (j.remind >= 0) {
            var base = new Date(j.due).getTime();
            Reminders.add(base - j.remind * 60000, j.title, "event", j.repeat || "none", { ref: j.id });
        }
    }
    function importIcs(path) {
        var p = String(path || "").trim();
        if (!p.length) return;
        icsProc.command = ["python3", win.io(), "import-ics", p];
        icsProc.running = false;
        icsProc.running = true;
    }

    // ══ THE HELPER, ONE CALL AT A TIME ═══════════════════════════════════
    // job(["cal-save", json], function (reply) { ... })  runs calendar-io.py and hands back its JSON
    // (null when it said nothing parseable). One short-lived Process per call, so two calls never
    // share a result and nothing has to be declared per command.
    function job(args, cb) {
        var p = jobC.createObject(win, { command: ["python3", win.io()].concat(args), cb: cb || null });
        p.running = true;
    }
    function home() { return Quickshell.env("HOME") || ""; }

    // ══ CALENDARS ═════════════════════════════════════════════════════════
    property bool calSheet: false
    property string calEditId: ""            // "" = a new calendar
    property string calName: ""
    property string calSlot: "azure"
    property string calError: ""
    property int calEditCount: 0
    function openCalEdit(id) {
        var c = id.length ? win.calOf(id) : null;
        win.calEditId = c ? c.id : "";
        win.calName = c ? c.name : "";
        win.calEditCount = c ? c.count : 0;
        // a new calendar starts on the first colour no calendar uses yet
        var slot = c ? c.colour : "azure";
        if (!c) {
            for (var i = 0; i < win.slots.length; i++) {
                var used = false;
                for (var j = 0; j < win.calendars.length; j++) if (win.calendars[j].colour === win.slots[i]) used = true;
                if (!used) { slot = win.slots[i]; break; }
            }
        }
        win.calSlot = slot;
        win.calError = "";
        win.calSheet = true;
    }
    function saveCal() {
        var nm = win.calName.trim();
        if (!nm.length) { win.calError = qsTr("Give the calendar a name."); return; }
        var p = { name: nm, colour: win.calSlot };
        if (win.calEditId.length) p.id = win.calEditId;
        win.job(["cal-save", JSON.stringify(p)], function (j) {
            if (j && j.ok) { win.calSheet = false; win.refresh(); }
            else win.calError = (j && j.error) || qsTr("Could not save the calendar.");
        });
    }
    function setCalVisible(id, on) {
        var m = {}; m[id] = on;
        win.job(["cal-show", JSON.stringify(m)], function () { win.refresh(); });
        // answer at once; the helper's reply only confirms it
        var next = [];
        for (var i = 0; i < win.calendars.length; i++) {
            var c = win.calendars[i];
            next.push({ id: c.id, name: c.name, colour: c.colour, count: c.count, visible: c.id === id ? on : c.visible });
        }
        win.calendars = next;
        win.events = win.events.map(function (e) {
            if (e.calendar !== id) return e;
            var o = {}; for (var k in e) o[k] = e[k]; o.calHidden = !on; return o;
        });
    }
    function showOnly(id) {
        var m = {};
        for (var i = 0; i < win.calendars.length; i++) m[win.calendars[i].id] = win.calendars[i].id === id;
        win.job(["cal-show", JSON.stringify(m)], function () { win.refresh(); });
    }
    function showAllCalendars() {
        var m = {};
        for (var i = 0; i < win.calendars.length; i++) m[win.calendars[i].id] = true;
        win.job(["cal-show", JSON.stringify(m)], function () { win.refresh(); });
    }
    function askDeleteCalendar(id) {
        var c = win.calOf(id);
        if (!c || id === "my") return;
        var n = c.count;
        ask.show({ title: qsTr("Delete the calendar “%1”?").arg(c.name),
                   body: n === 0 ? qsTr("It has no events.")
                       : qsTr("It holds %1. Keep them by moving them to My calendar, or delete them with it.").arg(n === 1 ? qsTr("1 event") : qsTr("%1 events").arg(n)),
                   choices: n === 0 ? [{ id: "move", label: qsTr("Delete the calendar"), danger: true }]
                          : [{ id: "move", label: qsTr("Move events to My calendar, then delete"), danger: false },
                             { id: "delete", label: qsTr("Delete the calendar and its events"), danger: true }],
                   cancelLabel: qsTr("Keep it") },
                 function (choice) {
                     if (choice === "") return;
                     win.job(["cal-delete", id, choice === "delete" ? "delete" : "move", "my"], function (j) {
                         if (j && j.ok) {
                             var ids = j.removed_ids || [];
                             for (var i = 0; i < ids.length; i++) Reminders.removeByRef(ids[i]);   // their alerts go with them
                             win.calSheet = false;
                             win.refresh();
                         } else win.tell(qsTr("Could not delete"), (j && j.error) || qsTr("The calendar is still there."), null);
                     });
                 });
    }
    function calendarMenu(id) {
        var c = win.calOf(id), rows = [];
        if (!c) return rows;
        rows.push({ label: c.visible ? qsTr("Hide") : qsTr("Show"), icon: "eye", action: function () { win.setCalVisible(id, !c.visible); } });
        rows.push({ label: qsTr("Show only this one"), icon: "layers", action: function () { win.showOnly(id); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Rename or recolour…"), icon: "pen", action: function () { win.openCalEdit(id); } });
        rows.push({ label: qsTr("Export as .ics…"), icon: "share", action: function () { win.openExport("calendar", id, c.name); } });
        if (id !== "my") {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Delete…"), icon: "trash", danger: true, confirm: false, why: "asks-itself",
                        action: function () { win.askDeleteCalendar(id); } });
        }
        return rows;
    }
    function openCalendarMenu(id) {
        var c = win.calOf(id);
        Menu.openAtPointer(win.calendarMenu(id), null, c ? c.name : qsTr("Calendar"), 0, 0);
    }
    function moveToCalendar(ev, cid) {
        if (!ev || !ev.id || ev.source === "reminders") return;
        win.job(["set-calendar", String(ev.id), cid], function () { win.refresh(); });
    }
    function toggleCategory(cat) {
        var o = {}; for (var k in win.catOff) o[k] = win.catOff[k];
        if (o[cat]) delete o[cat]; else o[cat] = true;
        win.catOff = o;
    }
    function catsAllOn() { for (var k in win.catOff) if (win.catOff[k]) return false; return true; }
    function savePrefs(p) {
        var o = {}; for (var k in win.prefs) o[k] = win.prefs[k];
        for (var q in p) o[q] = p[q];
        win.prefs = o;
        win.job(["prefs", JSON.stringify(p)], null);
    }

    // a block dragged or stretched on the time grid
    function reschedule(ev, iso, startMin, endMin) {
        if (!win.canMove(ev)) return;
        var dur = CL.minutesOf(ev.endTime) > CL.minutesOf(ev.start) ? CL.minutesOf(ev.endTime) - CL.minutesOf(ev.start) : 30;
        var p = { id: ev.id, date: iso, allDay: false, start: CL.hhmm(startMin),
                  end: CL.hhmm(endMin !== undefined && endMin > startMin ? endMin : Math.min(1439, startMin + dur)) };
        win.job(["save", JSON.stringify(p)], function (j) {
            if (j && j.ok) win.syncAlert(j);
            else win.tell(qsTr("Could not move it"), (j && j.error) || qsTr("The event is where it was."), null);
            win.refresh();
        });
    }

    // ══ SEARCH — the whole file, not the month on screen ══════════════════
    Timer { id: searchDebounce; interval: 220; onTriggered: win.runSearch() }
    onQueryChanged: {
        var q = win.query.trim();
        if (!q.length) { win.searching = false; win.found = []; win.searchBusy = false; return; }
        win.searching = true;
        win.searchBusy = true;
        searchDebounce.restart();
    }
    function runSearch() {
        var q = win.query.trim();
        if (!q.length) return;
        var mine = q;
        win.job(["search", q], function (j) {
            if (win.query.trim() !== mine) return;           // a newer query is already on its way
            win.searchBusy = false;
            if (j && j.ok) { win.found = j.events || []; win.searchCut = !!j.truncated; }
        });
    }
    function clearSearch() { searchField.text = ""; win.query = ""; win.takeKeys(); }

    // ══ EXPORT (.ics) ═════════════════════════════════════════════════════
    property bool exOpen: false
    property string exScope: "visible"       // event | calendar | visible | all
    property string exCalId: "my"
    property string exEventId: ""
    property string exEventTitle: ""
    property string exRange: "all"           // all | month | custom
    property string exFrom: ""
    property string exTo: ""
    property string exPath: ""
    property bool exPathTouched: false
    property string exMsg: ""
    property string exErr: ""
    property bool exExists: false
    property bool exDone: false
    property bool exBusy: false
    property int exCount: -1
    property string exWho: ""
    property bool exSkipPreview: false
    readonly property bool exRangeOk: win.exRange !== "custom" || (/^\d{4}-\d{2}-\d{2}$/.test(win.exFrom) && /^\d{4}-\d{2}-\d{2}$/.test(win.exTo) && win.exFrom <= win.exTo)
    function safeName(n) {
        var s = String(n || "").replace(/[^A-Za-z0-9 _\-\.]+/g, "").trim().replace(/ +/g, "-");
        return (s.length ? s : "calendar").substring(0, 60);
    }
    function exLabel() {
        if (win.exScope === "event") return win.exEventTitle || qsTr("event");
        if (win.exScope === "calendar") { var c = win.calOf(win.exCalId); return c ? c.name : qsTr("calendar"); }
        return win.exScope === "all" ? qsTr("Nyxus calendar") : qsTr("Visible calendars");
    }
    function exOpts() {
        var o = {};
        if (win.exScope === "event") o.event = win.exEventId;
        else if (win.exScope === "calendar") o.calendar = win.exCalId;
        else if (win.exScope === "all") o.all = true;
        if (win.exScope !== "event") {
            if (win.exRange === "month") {
                o.from = win.iso(win.viewYear, win.viewMonth, 1);
                o.to = win.iso(win.viewYear, win.viewMonth, win.daysInMonth(win.viewYear, win.viewMonth));
            } else if (win.exRange === "custom" && win.exRangeOk) { o.from = win.exFrom; o.to = win.exTo; }
        }
        return o;
    }
    function exDefaultPath() { return win.home() + "/Downloads/" + win.safeName(win.exLabel()) + ".ics"; }
    function openExport(scope, id, title) {
        win.exScope = scope;
        win.exEventId = scope === "event" ? id : "";
        win.exEventTitle = scope === "event" ? title : "";
        win.exCalId = scope === "calendar" ? id : (win.calendars.length ? win.calendars[0].id : "my");
        win.exRange = "all"; win.exFrom = win.selIso; win.exTo = win.selIso;
        win.exPathTouched = false;
        win.exPath = win.exDefaultPath();
        win.exMsg = ""; win.exErr = ""; win.exExists = false; win.exDone = false; win.exBusy = false; win.exCount = -1;
        win.exOpen = true;
        win.exPreview();
    }
    function exTouched() {      // scope / calendar / range changed: refresh the default name and the count
        if (!win.exPathTouched) win.exPath = win.exDefaultPath();
        win.exExists = false; win.exErr = ""; win.exDone = false; win.exMsg = "";
        win.exPreview();
    }
    function exPreview() {
        if (!win.exRangeOk) { win.exCount = -1; return; }
        var mine = JSON.stringify(win.exOpts());
        win.job(["export-preview", mine], function (j) {
            if (mine !== JSON.stringify(win.exOpts())) return;
            if (j && j.ok) { win.exCount = j.count; win.exWho = (j.calendars || []).join(", "); }
        });
    }
    function doExport(overwrite) {
        if (!win.exPath.trim().length) { win.exErr = qsTr("Choose where to save the file."); return; }
        if (!win.exRangeOk) { win.exErr = qsTr("Dates must read YYYY-MM-DD, and the first cannot be after the last."); return; }
        var o = win.exOpts();
        if (overwrite) o.overwrite = true;
        win.exBusy = true; win.exErr = ""; win.exExists = false;
        win.job(["export-ics", win.exPath.trim(), JSON.stringify(o)], function (j) {
            win.exBusy = false;
            if (j && j.ok) {
                win.exDone = true;
                win.exPath = j.path;
                win.exMsg = j.count === 1 ? qsTr("Saved 1 event to %1").arg(j.path) : qsTr("Saved %1 events to %2").arg(j.count).arg(j.path);
            } else if (j && j.exists) { win.exExists = true; win.exErr = qsTr("%1 is already there.").arg(String(j.path || "").split("/").pop()); }
            else win.exErr = (j && j.error) || qsTr("Could not save the file.");
        });
    }

    // ══ IMPORT (.ics) ═════════════════════════════════════════════════════
    property bool imOpen: false
    property string imPath: ""
    property string imTarget: "my"           // a calendar id, or "new"
    property var imPrev: null
    property string imErr: ""
    property string imMsg: ""
    property bool imDone: false
    property bool imBusy: false
    function openImport(path) {
        win.imPath = path || "";
        win.imTarget = "my";
        win.imPrev = null; win.imErr = ""; win.imMsg = ""; win.imDone = false; win.imBusy = false;
        win.imOpen = true;
        if (win.imPath.length) win.imPreview();
    }
    Timer { id: imDebounce; interval: 300; onTriggered: win.imPreview() }
    function imPreview() {
        var p = win.imPath.trim();
        if (!p.length) { win.imPrev = null; win.imErr = ""; return; }
        win.job(["import-preview", p], function (j) {
            if (p !== win.imPath.trim()) return;
            if (j && j.ok) {
                win.imPrev = j; win.imErr = "";
                if (j.calname && win.imTarget === "my") win.imTarget = "new";
            } else { win.imPrev = null; win.imErr = (j && j.error) || qsTr("That file could not be read."); }
        });
    }
    function doImport() {
        if (!win.imPrev || win.imPrev.count === 0) return;
        win.imBusy = true;
        win.job(["import-ics", win.imPath.trim(), win.imTarget], function (j) {
            win.imBusy = false;
            if (j && j.ok) {
                win.imDone = true;
                win.imMsg = j.added === 0 ? qsTr("Nothing new: all %1 were already in your calendar.").arg(j.skipped)
                          : qsTr("Imported %1%2.").arg(j.added === 1 ? qsTr("1 event") : qsTr("%1 events").arg(j.added))
                            .arg(j.skipped ? qsTr(", skipped %1 already there").arg(j.skipped) : "")
                            + (j.created ? "  " + qsTr("New calendar: %1.").arg(j.created) : "");
                win.refresh();
            } else win.imErr = (j && j.error) || qsTr("Import failed.");
        });
    }

    // ══ PREFERENCES ═══════════════════════════════════════════════════════
    property bool prefSheet: false
    readonly property bool sheetOpen: win.calSheet || win.exOpen || win.imOpen || win.prefSheet

    onOpenChanged: if (open) { win.refresh(); Qt.callLater(win.takeKeys); }
    onVisibleChanged: if (visible) { win.refresh(); Qt.callLater(win.takeKeys); }
    onSelDayChanged: win.evCur = -1

    IpcHandler {
        target: "calendar"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.calendarOpen = true; win.refresh(); return "calendar"; }
        function dismiss(): string { Bus.calendarOpen = false; return "hidden"; }
        function importIcs(path: string): string { win.importIcs(path); return "importing"; }
        // test hooks
        function newEvent(title: string): string { win.draft = title; win.openNew(); return String(win.dlg); }
        function setTitle(t: string): string { win.edTitle = t; return win.edTitle; }
        function esc(): string { win.closeDialog(); return "dlg=" + win.dlg + " sheet=" + (ask.shown ? ask.title : "none"); }
        function askDelete(title: string): string {
            for (var i = 0; i < win.events.length; i++)
                if (win.events[i].title === title) { win.askRemove(win.events[i], false); return ask.shown ? ask.title : "none"; }
            return "no such event";
        }
        function answer(id: string): string { ask.pick(id); return ask.shown ? ask.title : "closed"; }
        function state(): string { return "dlg=" + win.dlg + " sheet=" + (ask.shown ? ask.title : "none") + " events=" + win.events.length; }

        // ── scripting doors (redesign build phase): where the calendar is, its keys by name, and
        // the menus' rows, so it can be checked without injecting input. They call the same functions
        // the keys and the pointer call.
        function where(): string {
            var day = win.selEvents(), titles = [];
            for (var i = 0; i < day.length; i++) titles.push(String(day[i].title));
            return JSON.stringify({ open: Bus.calendarOpen, view: win.view, month: win.viewYear + "-" + win.p2(win.viewMonth + 1),
                                    sel: win.iso(win.selYear, win.selMonth, win.selDay), evCur: win.evCur, dayEvents: titles,
                                    dlg: win.dlg, edTitle: win.edTitle, edDate: win.iso(win.edY, win.edM, win.edD), edId: win.edId });
        }
        function key(name: string, mods: string): string {
            var map = { "Left": Qt.Key_Left, "Right": Qt.Key_Right, "Up": Qt.Key_Up, "Down": Qt.Key_Down, "PageUp": Qt.Key_PageUp,
                        "PageDown": Qt.Key_PageDown, "Home": Qt.Key_Home, "Tab": Qt.Key_Tab, "Enter": Qt.Key_Return, "N": Qt.Key_N };
            if (map[name] === undefined) return "unknown key";
            var m = 0;
            if (mods.indexOf("shift") >= 0) m |= Qt.ShiftModifier;
            if (mods.indexOf("ctrl") >= 0) m |= Qt.ControlModifier;
            return win.onKey(map[name], m) ? "handled" : "not handled";
        }
        function wheel(steps: int): string { win.shift(steps > 0 ? 1 : -1); return win.viewYear + "-" + win.p2(win.viewMonth + 1); }
        function dayMenuRows(): string {
            var r = win.dayMenu(win.selYear, win.selMonth, win.selDay), out = [];
            for (var i = 0; i < r.length; i++) out.push(r[i].separator ? "|" : String(r[i].label));
            return out.join(" / ");
        }
        function eventMenuRows(i: int): string {
            var day = win.selEvents();
            if (i < 0 || i >= day.length) return "no such event on the chosen day";
            var r = win.eventMenu(day[i]), out = [];
            for (var k = 0; k < r.length; k++) out.push(r[k].separator ? "|" : String(r[k].label));
            return out.join(" / ") + "   (movable by drag: " + win.canMove(day[i]) + ")";
        }
        function dblclick(): string { win.openNew(); return "dlg=" + win.dlg; }
        function setView(v: string): string { win.view = v; return win.view; }
        function openExportSheet(scope: string, id: string): string { win.openExport(scope, id, ""); return String(win.exOpen); }
        function openImportSheet(path: string): string { win.openImport(path); return String(win.imOpen); }
        function openCalendarSheet(id: string): string { win.openCalEdit(id); return String(win.calSheet); }
        function openSettings(): string { win.prefSheet = true; return "open"; }
        function closeSheets(): string { win.calSheet = false; win.exOpen = false; win.imOpen = false; win.prefSheet = false; return "closed"; }
        function calendarsList(): string {
            var o = [];
            for (var i = 0; i < win.calendars.length; i++) o.push(win.calendars[i].name + (win.calendars[i].visible ? "" : " (hidden)") + " " + win.calendars[i].count);
            return o.join(" / ");
        }
    }

    Process {
        id: rangeProc
        running: false
        command: ["python3", win.io(), "range", "2026-01-01", "2026-01-31"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.events = j.events || [];
                    if (j.calendars && j.calendars.length) win.calendars = j.calendars;
                    if (j.prefs) win.prefs = j.prefs;
                    win.showNotices(j.notices);
                } catch (e) { }
            }
        }
    }
    // one short-lived helper call (see job())
    Component {
        id: jobC
        Process {
            id: jp
            property var cb: null
            stdout: StdioCollector {
                onStreamFinished: {
                    var j = null;
                    try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                    var f = jp.cb;
                    jp.cb = null;
                    if (f) f(j);
                    Qt.callLater(jp.destroy);
                }
            }
        }
    }
    Process {
        id: saveProc
        running: false
        command: ["python3", win.io(), "range", "2026-01-01", "2026-01-31"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok) {
                        win.syncAlert(j);
                        win.dlg = false;
                        win.refresh();
                    } else {
                        win.edError = j.error || qsTr("Could not save.");
                    }
                } catch (e) { win.edError = qsTr("Could not save."); }
            }
        }
    }
    Process {
        id: icsProc
        running: false
        command: ["python3", win.io(), "range", "2026-01-01", "2026-01-31"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.importMsg = j.ok ? qsTr("Imported %1, skipped %2").arg(j.added).arg(j.skipped)
                                         : (j.error || qsTr("Import failed."));
                } catch (e) { win.importMsg = qsTr("Import failed."); }
                win.refresh();
            }
        }
    }
    Process { id: addProc; running: false; command: ["python3", win.io(), "range", "2026-01-01", "2026-01-31"]
        stdout: StdioCollector { onStreamFinished: win.refresh() } }
    Process { id: ackProc; running: false; command: ["python3", win.io(), "range", "2026-01-01", "2026-01-31"] }
    Process { id: delProc; running: false; command: ["python3", win.io(), "range", "2026-01-01", "2026-01-31"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (!j.ok) win.tell(qsTr("Could not delete"), (j.error || qsTr("The change was not saved.")) + " " + qsTr("The event is still on your calendar."), null);
                } catch (e) { win.tell(qsTr("Could not delete"), qsTr("No answer from the calendar helper. The event may still be on your calendar."), null); }
                win.refresh();
            }
        } }

    component Ghost: AppGhost {}

    component Field: AppField { FieldMenu { target: parent.inputItem } }

    // Time stepper: − HH + : − MM +
    component TimeStep: Row {
        id: ts
        property int h: 9
        property int m: 0
        signal changed(int h, int m)
        spacing: Theme.s2
        Ghost { mark: "−"; onTapped: ts.changed((ts.h + 23) % 24, ts.m) }
        Text {
            renderType: Theme.textCrisp
            anchors.verticalCenter: parent.verticalCenter
            text: win.p2(ts.h)
            color: Theme.text; font.family: Theme.fNum; font.pixelSize: Theme.tHead
            font.features: ({ "tnum": 1 })
        }
        Ghost { mark: "+"; onTapped: ts.changed((ts.h + 1) % 24, ts.m) }
        Text { renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter; text: ":"; color: Theme.textDim; font.pixelSize: Theme.tHead }
        Ghost { mark: "−"; onTapped: ts.changed(ts.h, (ts.m + 55) % 60) }
        Text {
            renderType: Theme.textCrisp
            anchors.verticalCenter: parent.verticalCenter
            text: win.p2(ts.m)
            color: Theme.text; font.family: Theme.fNum; font.pixelSize: Theme.tHead
            font.features: ({ "tnum": 1 })
        }
        Ghost { mark: "+"; onTapped: ts.changed(ts.h, (ts.m + 5) % 60) }
    }

    // an .ics file dropped anywhere on the window is imported (it took a typed path only)
    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: function (drop) {
            var u = drop.urls && drop.urls.length ? String(drop.urls[0]) : "";
            if (u.indexOf("file://") !== 0 || !/\.ics$/i.test(u)) return;
            win.openImport(decodeURIComponent(u.substring(7)));
            drop.accept(Qt.CopyAction);
        }
    }
    // ── the rail's rows ─────────────────────────────────────────────────
    // one calendar: a colour box that is also its show/hide switch, its name, how many events it holds, and
    // a "more" mark on hover (the same menu a right-click opens)
    component CalRow: Item {
        id: cr
        required property var modelData
        readonly property color c: win.slotColour(cr.modelData.colour)
        readonly property bool on: !!cr.modelData.visible
        Layout.fillWidth: true
        implicitHeight: Theme.gramRowCompact
        HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: crHov.hovered; pressed: crTap.pressed }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s5
            anchors.rightMargin: Theme.s4
            spacing: Theme.s4
            Item {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 16; implicitHeight: 16
                SmoothRect {
                    anchors.fill: parent
                    radius: 5
                    color: cr.on ? cr.c : "transparent"
                    border.width: Theme.hair * 2
                    border.color: cr.on ? cr.c : Theme.soften(cr.c, Theme.aFocus)
                }
                SetGlyph {
                    visible: cr.on
                    anchors.centerIn: parent
                    name: "check"; size: 12; color: Theme.void_
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: cr.modelData.name
                color: cr.on ? Theme.text : Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Text {
                renderType: Theme.textCrisp
                visible: !crHov.hovered
                text: String(cr.modelData.count)
                color: Theme.textDim
                font.family: Theme.fNum
                font.pixelSize: Theme.tLabel
                font.features: ({ "tnum": 1 })
            }
            Item {
                visible: crHov.hovered
                implicitWidth: 20; implicitHeight: 20
                Layout.alignment: Qt.AlignVCenter
                SetGlyph { anchors.centerIn: parent; name: "more"; size: 16; color: moreHov.hovered ? Theme.text : Theme.textMuted }
                HoverHandler { id: moreHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: win.openCalendarMenu(cr.modelData.id) }
            }
        }
        HoverHandler { id: crHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: crTap; onTapped: win.setCalVisible(cr.modelData.id, !cr.on) }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.openCalendarMenu(cr.modelData.id) }
    }
    // one category: its colour, its name, how many events it holds; a tap switches it off/on in every view
    component CatRow: Item {
        id: kr
        required property var modelData
        readonly property bool on: !win.catOff[kr.modelData]
        Layout.fillWidth: true
        implicitHeight: 32
        HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: krHov.hovered; pressed: krTap.pressed }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s5
            anchors.rightMargin: Theme.s5
            spacing: Theme.s4
            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 8; implicitHeight: 8; radius: 4
                color: kr.on ? Theme.calCategoryColor(kr.modelData) : "transparent"
                border.width: kr.on ? 0 : Theme.hair * 2
                border.color: Theme.soften(Theme.calCategoryColor(kr.modelData), Theme.aFocus)
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: kr.modelData
                color: kr.on ? Theme.textMuted : Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                font.strikeout: !kr.on
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                text: String(win.categoryCount(kr.modelData))
                color: Theme.textDim
                font.family: Theme.fNum
                font.pixelSize: Theme.tLabel
                font.features: ({ "tnum": 1 })
            }
        }
        HoverHandler { id: krHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: krTap; onTapped: win.toggleCategory(kr.modelData) }
    }
    // a colour slot, as a swatch you can choose
    component Swatch: Item {
        id: sw
        required property string slot
        property bool chosen: false
        signal picked()
        implicitWidth: 28; implicitHeight: 28
        Rectangle {
            anchors.fill: parent
            radius: 14
            color: "transparent"
            border.width: sw.chosen ? Theme.hair * 4 : 0
            border.color: Theme.text
        }
        Rectangle {
            anchors.centerIn: parent
            width: sw.chosen ? 16 : 20; height: width; radius: width / 2
            color: win.slotColour(sw.slot)
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: sw.picked() }
    }
    // a one-line "label ......... control" row inside a sheet
    component FormRow: RowLayout {
        id: fr
        property string label: ""
        default property alias controls: slot.data
        Layout.fillWidth: true
        spacing: Theme.s5
        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: 140
            text: fr.label
            color: Theme.textMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
        }
        RowLayout { id: slot; Layout.fillWidth: true; spacing: Theme.s4 }
    }

    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: Theme.s3
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers); }

        // ── APP KIT · the summary ────────────────────────────────────────
        // The shell's row, then the figures this app knows as crystal tiles. At the window's own size
        // (1020) the strip is held to ONE row so the grid keeps the room; a wide window gets them all.
        AppInst {
            Layout.fillWidth: true
            // on a short window the week and day grids take the summary's room: the toolbar already names the span
            visible: win.tallWin || win.view === "month" || win.view === "agenda" || win.searching
            readonly property var todayEv: win.eventsOn(win.now.getFullYear(), win.now.getMonth(), win.now.getDate())
            readonly property var selEv: win.eventsOn(win.selYear, win.selMonth, win.selDay)
            icon: "cal"
            label: qsTr("Calendar")
            headline: Qt.formatDate(new Date(win.selYear, win.selMonth, win.selDay), "dddd d MMMM yyyy")
            subtitle: win.daySummary()
            status: todayEv.length === 1 ? qsTr("1 today") : qsTr("%1 today").arg(todayEv.length)
            level: todayEv.length > 0 ? 0 : -1
            stats: win.statList()
        }

        // ── APP KIT · the toolbar ────────────────────────────────────────
        AppBar {
            Layout.fillWidth: true
            Ghost { icon: "prev"; onTapped: win.shift(-1) }
            Ghost { icon: "next"; onTapped: win.shift(1) }
            Ghost { mark: qsTr("Today"); onTapped: win.goToday() }
            AppDiv {}
            Text {
                renderType: Theme.textCrisp
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                Layout.maximumWidth: 320
                text: win.rangeText
                color: Theme.text
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.tTitle
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            trailing: [
                AppSeg {
                    options: [{ value: "month", label: qsTr("Month") },
                              { value: "week", label: qsTr("Week") },
                              { value: "day", label: qsTr("Day") },
                              { value: "agenda", label: qsTr("Agenda") }]
                    value: win.view
                    onSelected: function (v) { win.view = v; win.takeKeys(); }
                },
                AppDiv {},
                Ghost { icon: "gear"; onTapped: win.prefSheet = true },
                Ghost { icon: "plus"; mark: qsTr("New event"); on: true; onTapped: win.openNew() }
            ]
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4

            // ── the rail: calendars, categories, transfer ────────────────
            AppRail {
                id: rail
                narrow: win.width < 1000
                Item {
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s2
                    implicitHeight: Theme.instBtnH + Theme.s2
                    SetField {
                        id: searchField
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        FieldMenu { target: parent.inputItem }
                        placeholder: qsTr("Search all events")
                        onEdited: function (t) { win.query = t; }
                        onAccepted: { win.query = searchField.text; searchDebounce.stop(); win.runSearch(); }
                    }
                    Item {
                        visible: searchField.text.length > 0
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.s4
                        anchors.verticalCenter: parent.verticalCenter
                        width: 20; height: 20
                        SetGlyph { anchors.centerIn: parent; name: "x"; size: 16; color: xHov.hovered ? Theme.text : Theme.textMuted }
                        HoverHandler { id: xHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: win.clearSearch() }
                    }
                }
                AppNav { cap: qsTr("My calendars") }
                Repeater { model: win.calendars; delegate: CalRow {} }
                AppNav { icon: "plus"; label: qsTr("New calendar"); onTapped: win.openCalEdit("") }
                AppNav { cap: qsTr("Transfer") }
                AppNav { icon: "dl"; label: qsTr("Import .ics…"); onTapped: win.openImport("") }
                AppNav { icon: "share"; label: qsTr("Export .ics…"); onTapped: win.openExport("visible", "", "") }
                AppNav { cap: qsTr("Categories") }
                Repeater { model: win.cats; delegate: CatRow {} }
                AppNav { visible: !win.catsAllOn(); icon: "eye"; label: qsTr("Show every category"); onTapped: win.catOff = ({}) }
            }

            // ── the centre: month grid, time grid, agenda / search results ──
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // MONTH
                RowLayout {
                    anchors.fill: parent
                    spacing: Theme.s2
                    visible: win.view === "month" && !win.searching

                    // ISO week numbers, when asked for
                    ColumnLayout {
                        visible: !!win.prefs.weekNums
                        Layout.fillHeight: true
                        Layout.preferredWidth: 30
                        spacing: 4
                        AppCap { Layout.fillWidth: true; label: qsTr("Wk"); horizontalAlignment: Text.AlignHCenter; font.pixelSize: Theme.tCaption }
                        Repeater {
                            model: win.monthWeeks
                            Item {
                                id: wkn
                                required property int index
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                readonly property var d0: new Date(win.viewYear, win.viewMonth, 1 - win.firstOffset(win.viewYear, win.viewMonth) + wkn.index * 7 + (win.weekStart === 0 ? 1 : 0))
                                Text {
                                    anchors.centerIn: parent
                                    renderType: Theme.textCrisp
                                    text: win.isoWeek(wkn.d0.getFullYear(), wkn.d0.getMonth(), wkn.d0.getDate())
                                    color: Theme.textDim
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tCaption
                                    font.features: ({ "tnum": 1 })
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            // the weekday header is a section label like any other: one caps style
                            // in the whole system (AppCap)
                            Repeater {
                                model: win.weekStart === 0 ? ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
                                                           : ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
                                AppCap {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    label: modelData
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            columns: 7
                            WheelHandler {
                                id: monthWheel
                                property real acc: 0
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                onWheel: function (ev) {
                                    monthWheel.acc += ev.angleDelta.y;
                                    if (monthWheel.acc >= 120) { monthWheel.acc = 0; win.shift(-1); }
                                    else if (monthWheel.acc <= -120) { monthWheel.acc = 0; win.shift(1); }
                                    ev.accepted = true;
                                }
                            }
                            rowSpacing: 4
                            columnSpacing: 4
                            Repeater {
                                model: win.monthWeeks * 7
                                delegate: Item {
                                    id: cell
                                    required property int index
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    // the three of these used to build a Date each; one now
                                    readonly property int off: win.firstOffset(win.viewYear, win.viewMonth)
                                    readonly property var dt: new Date(win.viewYear, win.viewMonth, 1 - cell.off + cell.index)
                                    readonly property int cy: cell.dt.getFullYear()
                                    readonly property int cm: cell.dt.getMonth()
                                    readonly property int cd: cell.dt.getDate()
                                    readonly property bool inMonth: cm === win.viewMonth && cy === win.viewYear
                                    readonly property bool isToday: cy === win.now.getFullYear()
                                        && cm === win.now.getMonth() && cd === win.now.getDate()
                                    readonly property bool isSel: cy === win.selYear && cm === win.selMonth && cd === win.selDay
                                    readonly property bool rest: cell.dt.getDay() === 0 || cell.dt.getDay() === 6
                                    readonly property var dayEv: win.eventsOn(cy, cm, cd)
                                    // how many one-line pills fit under the day number; none = just dots
                                    readonly property int room: cell.width < 56 ? 0 : Math.max(0, Math.floor((cell.height - 26) / 18))
                                    readonly property int nShow: Math.min(cell.dayEv.length, cell.room)
                                    // TODAY is the shell's own "this is the chosen one" paint (Theme.accent ground, accent edge),
                                    // with a 4 px tick so the state does not rest on colour alone. SELECTED is the quieter wash.
                                    SmoothRect {
                                        anchors.fill: parent
                                        radius: Theme.r2
                                        color: cell.isToday ? Theme.soften(Theme.accent, Theme.aHover)
                                              : cell.isSel ? Theme.soften(Theme.accent, 0.12)
                                              : cellHov.hovered ? Theme.soften(Theme.text, Theme.aWash)
                                              : Theme.soften(Theme.text, Theme.aFaint)
                                        border.width: Theme.hair
                                        border.color: cell.isToday ? Theme.soften(Theme.accent, Theme.aFocus)
                                              : cell.isSel ? Theme.soften(Theme.lookSeam, Theme.aFocus)
                                              : Theme.soften(Theme.text, Theme.aWash)
                                    }
                                    Rectangle {
                                        visible: cell.isToday
                                        x: 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 4; height: 20; radius: 2
                                        color: Theme.accent
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        x: Theme.s4; y: Theme.s3
                                        text: cell.cd
                                        color: cell.inMonth ? (cell.rest && !cell.isToday ? Theme.textMuted : Theme.text)
                                                            : Theme.textDim
                                        opacity: cell.inMonth ? 1 : 0.4
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.tBody
                                        font.features: ({ "tnum": 1 })
                                        font.weight: cell.isToday ? Font.DemiBold : Font.Normal
                                    }
                                    // too small for pills: the colours of the first three events, as dots
                                    Row {
                                        visible: cell.room === 0
                                        anchors.left: parent.left
                                        anchors.bottom: parent.bottom
                                        anchors.margins: 6
                                        spacing: 3
                                        Repeater {
                                            model: Math.min(3, cell.dayEv.length)
                                            Rectangle {
                                                required property int index
                                                width: 6; height: 6; radius: 3
                                                color: win.colourOf(cell.dayEv[index])
                                            }
                                        }
                                    }
                                    // room for pills: a coloured one-liner per event, then "+N more"
                                    Column {
                                        visible: cell.room > 0
                                        x: Theme.s3; y: 24
                                        width: parent.width - 2 * Theme.s3
                                        spacing: 2
                                        Repeater {
                                            model: cell.nShow
                                            Rectangle {
                                                id: pill
                                                required property int index
                                                readonly property var ev: cell.dayEv[pill.index]
                                                readonly property color c: win.colourOf(pill.ev)
                                                width: cell.width - 2 * Theme.s3; height: 16; radius: 5
                                                color: Theme.soften(pill.c, pill.ev.done ? 0.10 : 0.26)
                                                Rectangle { x: 0; y: 3; width: 3; height: parent.height - 6; radius: 1.5; color: pill.c }
                                                Text {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 7; anchors.rightMargin: 3
                                                    verticalAlignment: Text.AlignVCenter
                                                    renderType: Theme.textCrisp
                                                    text: (!pill.ev.allDay && pill.ev.start && cell.width > 112 ? pill.ev.start + "  " : "") + pill.ev.title
                                                    color: pill.ev.done ? Theme.textDim : Theme.text
                                                    font.family: Theme.fUi
                                                    font.pixelSize: Theme.tCaption
                                                    font.strikeout: !!pill.ev.done
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }
                                    }
                                    // what did not fit: "+3", on the date's row
                                    Text {
                                        visible: cell.room > 0 && cell.dayEv.length > cell.nShow
                                        anchors.right: parent.right
                                        anchors.rightMargin: Theme.s4
                                        y: Theme.s3 + 1
                                        renderType: Theme.textCrisp
                                        text: "+" + (cell.dayEv.length - cell.nShow)
                                        color: Theme.textMuted
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.tCaption
                                        font.features: ({ "tnum": 1 })
                                    }
                                    HoverHandler { id: cellHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler {
                                        onTapped: { win.pickDay(cell.cy, cell.cm, cell.cd); win.takeKeys(); }
                                        onDoubleTapped: { win.pickDay(cell.cy, cell.cm, cell.cd); win.openNew(); }
                                    }
                                    TapHandler { acceptedButtons: Qt.RightButton
                                        onTapped: { win.takeKeys(); win.openDayMenu(cell.cy, cell.cm, cell.cd); } }
                                    // an event dragged from the day's list lands on this day
                                    DropArea {
                                        id: cellDrop
                                        anchors.fill: parent
                                        keys: ["application/x-nyxus-event"]
                                        onDropped: function (drop) {
                                            var raw = String(drop.getDataAsString("application/x-nyxus-event") || "").split("|");
                                            var ev = win.findEvent(raw[0], raw[1]);
                                            if (ev && win.moveEvent(ev, cell.cy, cell.cm, cell.cd)) drop.accept(Qt.MoveAction);
                                        }
                                    }
                                    Rectangle {
                                        anchors.fill: parent; radius: Theme.r1; visible: cellDrop.containsDrag
                                        color: Theme.soften(Theme.accent, 0.18); border.width: Theme.hair; border.color: Theme.soften(Theme.accent, 0.8)
                                    }
                                }
                            }
                        }
                    }
                }

                // WEEK and DAY
                CalTimeGrid {
                    id: timeGrid
                    anchors.fill: parent
                    visible: (win.view === "week" || win.view === "day") && !win.searching
                    days: win.view === "week" ? win.weekDays : win.dayCols
                    events: win.gridEvents()
                    todayIso: win.todayIso
                    selIso: win.selIso
                    clock: win.now
                    hourH: win.tallWin ? 56 : 44
                    ap: win.use12h
                    openHour: win.prefs.dayStartHour
                    colourOf: win.colourOf
                    canMove: win.canMoveTimed
                    onEventTapped: function (ev) { win.openEdit(ev); }
                    onEventMenu: function (ev) { win.openEventMenu(ev); }
                    onDayTapped: function (iso) { win.pickIso(iso); win.takeKeys(); }
                    onCreateRequested: function (iso, s, e) { win.openNewAt(iso, s, e); }
                    onEventMoved: function (ev, iso, s) { win.reschedule(ev, iso, s); }
                    onEventResized: function (ev, endMin) { win.reschedule(ev, ev.iso, CL.minutesOf(ev.start), endMin); }
                }

                // AGENDA and SEARCH RESULTS
                ColumnLayout {
                    anchors.fill: parent
                    visible: win.view === "agenda" || win.searching
                    spacing: Theme.s3
                    RowLayout {
                        visible: win.searching
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        AppCap {
                            Layout.fillWidth: true
                            label: win.searchBusy && win.found.length === 0 ? qsTr("Searching…")
                                 : win.found.length === 1 ? qsTr("1 result for “%1”").arg(win.query.trim())
                                 : qsTr("%1 results for “%2”").arg(win.found.length).arg(win.query.trim())
                        }
                        Text {
                            visible: win.searchCut
                            renderType: Theme.textCrisp
                            text: qsTr("showing the first %1").arg(win.found.length)
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption + 1
                        }
                        Ghost { mark: qsTr("Clear"); onTapped: win.clearSearch() }
                    }
                    CalAgenda {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        events: win.searching ? win.found : win.agendaEvents()
                        todayIso: win.todayIso
                        tomorrowIso: win.tomorrowIso()
                        dimBefore: win.searching ? win.todayIso : ""
                        ap: win.use12h
                        colourOf: win.colourOf
                        emptyTitle: win.searching ? (win.searchBusy ? qsTr("Searching…") : qsTr("No events match."))
                                                  : qsTr("Nothing in the next three months.")
                        emptyHint: win.searching ? qsTr("Title, place, notes, category and calendar name are searched, hidden calendars included.")
                                                 : qsTr("Press N to add an event.")
                        onEventTapped: function (ev) { win.openEdit(ev); }
                        onEventMenu: function (ev) { win.openEventMenu(ev); }
                        onDayTapped: function (iso) { win.searching ? (win.clearSearch(), win.pickIso(iso), win.view = "day") : win.pickIso(iso); }
                    }
                }
            }

            // ── the chosen day (month view only: the other views ARE the day) ──
            Item {
                visible: win.view === "month" && !win.searching && win.width >= 900
                Layout.preferredWidth: 240
                Layout.maximumWidth: 240
                Layout.fillHeight: true
                ColumnLayout {
                    anchors.fill: parent
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: Qt.formatDate(new Date(win.selYear, win.selMonth, win.selDay), "dddd d MMMM")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tHead
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        SetField {
                            FieldMenu { target: parent.inputItem }
                            id: draftField
                            placeholder: qsTr("Quick add an event…")
                            onEdited: function (t) { win.draft = t; }
                            onAccepted: win.addDraft()
                        }
                        Ghost { mark: qsTr("Add"); onTapped: win.addDraft() }
                    }
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: evCol.height
                        boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: evCol
                            width: parent.width
                            spacing: 4
                            Repeater {
                                model: win.selEvents()
                                delegate: Item {
                                    id: evRow
                                    required property var modelData
                                    required property int index
                                    width: evCol.width
                                    height: 52
                                    // the keyboard's row (Tab walks the day's events)
                                    Rectangle {
                                        anchors.fill: parent; z: 5; radius: Theme.r1; color: "transparent"
                                        visible: win.evCur === evRow.index
                                        border.width: 2; border.color: Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus)
                                    }
                                    TapHandler { acceptedButtons: Qt.RightButton
                                        onTapped: { win.evCur = evRow.index; win.openEventMenu(evRow.modelData); } }
                                    // drag a one-off event onto a day of the month to move it there
                                    Item {
                                        id: evProxy
                                        width: 1; height: 1
                                        Drag.active: evDrag.active
                                        Drag.dragType: Drag.Automatic
                                        Drag.supportedActions: Qt.MoveAction
                                        Drag.mimeData: ({ "application/x-nyxus-event": String(evRow.modelData.id) + "|" + String(evRow.modelData.iso || "") })
                                    }
                                    DragHandler { id: evDrag; target: null; dragThreshold: 10
                                        enabled: win.canMove(evRow.modelData) && win.view === "month" }
                                    SmoothRect {
                                        anchors.fill: parent
                                        radius: Theme.r2
                                        color: Theme.soften(Theme.text, Theme.aFaint)
                                        border.width: Theme.hair
                                        border.color: Theme.soften(Theme.text, Theme.aWash)
                                    }
                                    Rectangle {
                                        width: 4; height: parent.height - 2 * Theme.s4
                                        radius: 2
                                        x: Theme.s4
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: win.colourOf(modelData)
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: Theme.s4 + 4 + Theme.s4
                                        anchors.right: editMark.left
                                        anchors.rightMargin: Theme.s3
                                        spacing: 2
                                        Text {
                                            renderType: Theme.textCrisp
                                            width: parent.width
                                            text: modelData.title
                                            color: Theme.text
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tBody
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            width: parent.width
                                            text: win.rowTime(modelData)
                                                  + (win.rowTime(modelData).length ? "  ·  " : "")
                                                  + (modelData.source === "reminders" ? qsTr("Reminder") : (modelData.calName || qsTr("My calendar")))
                                                  + (modelData.repeat && modelData.repeat !== "none" ? "  ·  " + modelData.repeat : "")
                                            color: Theme.textDim
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tCaption
                                            elide: Text.ElideRight
                                        }
                                    }
                                    TapHandler { onTapped: win.openEdit(modelData) }
                                    Text {
                                        renderType: Theme.textCrisp
                                        id: editMark
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.right: delMark.left
                                        anchors.rightMargin: Theme.s3
                                        text: qsTr("Edit")
                                        color: edHov.hovered ? Theme.text : win.iceFocus
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        font.weight: Theme.wStrong
                                        HoverHandler { id: edHov; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: win.openEdit(modelData) }
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        id: delMark
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.right: parent.right
                                        anchors.rightMargin: Theme.s4
                                        text: qsTr("Delete")
                                        color: delHov.hovered ? Theme.text : Theme.danger
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        font.weight: Theme.wStrong
                                        HoverHandler { id: delHov; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: win.askRemove(modelData, false) }
                                    }
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                visible: win.selEvents().length === 0
                                text: qsTr("Nothing on this day.")
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                topPadding: Theme.s4
                            }
                        }
                    }
                }
            }
        }
    }

    // ── EDIT DIALOG ────────────────────────────────────────────────────
    FocusScope {
        id: dialogLayer
        anchors.fill: parent
        visible: win.dlg
        z: 50
        Keys.onEscapePressed: function (ev) { win.closeDialog(); ev.accepted = true; }
        Rectangle {
            anchors.fill: parent
            color: Theme.soften(Theme.void_, 0.72)
            MouseArea { anchors.fill: parent; onClicked: win.closeDialog() }
        }
        Rectangle {
            id: card
            anchors.centerIn: parent
            width: Math.min(parent.width - 2 * Theme.s5, 560)
            height: Math.min(parent.height - 2 * Theme.s4, form.implicitHeight + 2 * Theme.s6)
            radius: 0
            color: "transparent"
            // the card is the sheets' own glass (it was the instrument's chamfered etched plate)
            StartSlab {
                anchors.fill: parent
                cornerRadius: Theme.r3
                floorOn: true
                floorAlpha: Theme.floorAlpha
                seam: true
            }
            MouseArea { anchors.fill: parent }       // keep clicks off the scrim
            Flickable {
                anchors.fill: parent
                anchors.margins: Theme.s6
                clip: true
                contentWidth: width
                contentHeight: form.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: form
                    width: parent.width
                    spacing: Theme.s3
                    AppCap { label: win.edId.length ? qsTr("Edit event") : qsTr("New event") }
                    Field {
                        Layout.fillWidth: true
                        hint: qsTr("Title")
                        text: win.edTitle
                        onTextChanged: if (dialogLayer.visible) win.edTitle = text
                        onAccepted: win.saveDialog()
                    }
                    // date
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        Ghost { mark: "‹‹"; onTapped: win.shiftEd(0, -1) }
                        Ghost { mark: "‹"; onTapped: win.shiftEd(-1, 0) }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.preferredWidth: 190
                            horizontalAlignment: Text.AlignHCenter
                            text: Qt.formatDate(new Date(win.edY, win.edM, win.edD), "ddd d MMM yyyy")
                            color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                            font.weight: Theme.wStrong
                        }
                        Ghost { mark: "›"; onTapped: win.shiftEd(1, 0) }
                        Ghost { mark: "››"; onTapped: win.shiftEd(0, 1) }
                        Text {
                            renderType: Theme.textCrisp
                            visible: win.edId.length > 0 && win.edRepeat !== "none"
                            text: qsTr("series start")
                            color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                        }
                        Item { Layout.fillWidth: true }
                        Ghost {
                            visible: win.edSource === "event"
                            mark: qsTr("All day"); on: win.edAllDay; onTapped: win.edAllDay = !win.edAllDay
                        }
                    }
                    RowLayout {
                        spacing: Theme.s3
                        visible: !win.edAllDay
                        Text { renderType: Theme.textCrisp; text: qsTr("Start"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
                        TimeStep { h: win.edSH; m: win.edSM; onChanged: function (h, m) { win.edSH = h; win.edSM = m; } }
                    }
                    RowLayout {
                        spacing: Theme.s3
                        visible: !win.edAllDay && win.edSource === "event"
                        Ghost { mark: win.edHasEnd ? qsTr("End  ✓") : qsTr("End"); on: win.edHasEnd; onTapped: win.edHasEnd = !win.edHasEnd }
                        TimeStep {
                            visible: win.edHasEnd
                            h: win.edEH; m: win.edEM
                            onChanged: function (h, m) { win.edEH = h; win.edEM = m; }
                        }
                    }
                    // which calendar it lives on
                    ColumnLayout {
                        visible: win.edSource === "event" && win.calendars.length > 1
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        AppCap { label: qsTr("Calendar") }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: win.calendars
                                Item {
                                    required property var modelData
                                    width: calChip.width; height: 32
                                    Ghost { id: calChip; mark: "    " + modelData.name; on: win.edCal === modelData.id; onTapped: win.edCal = modelData.id }
                                    Rectangle {
                                        x: 10; anchors.verticalCenter: parent.verticalCenter
                                        width: 8; height: 8; radius: 4
                                        color: win.slotColour(modelData.colour)
                                    }
                                }
                            }
                        }
                    }
                    // repeat
                    AppCap { label: qsTr("Repeat") }
                    AppSeg {
                        options: win.repeats.map(function (r) { return { value: r.id, label: r.label }; })
                        value: win.edRepeat
                        onSelected: function (v) { win.edRepeat = v; }
                    }
                    ColumnLayout {
                        visible: win.edSource === "event"
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        AppCap { label: qsTr("Remind me") }
                        AppSeg {
                            options: win.reminds.map(function (r) { return { value: r.min, label: r.label }; })
                            value: win.edRemind
                            onSelected: function (v) { win.edRemind = v; }
                        }
                        AppCap { label: qsTr("Category") }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: win.cats
                                Item {
                                    required property var modelData
                                    width: catChip.width; height: 32
                                    Ghost { id: catChip; mark: "      " + modelData; on: win.edCat === modelData; onTapped: win.edCat = modelData }
                                    Rectangle {
                                        x: 10; anchors.verticalCenter: parent.verticalCenter
                                        width: 8; height: 8; radius: 4
                                        color: Theme.calCategoryColor(modelData)
                                    }
                                }
                            }
                        }
                        Field {
                            Layout.fillWidth: true
                            hint: qsTr("Location (optional)")
                            text: win.edLocation
                            onTextChanged: if (dialogLayer.visible) win.edLocation = text
                        }
                        Field {
                            Layout.fillWidth: true
                            hint: qsTr("Notes (optional)")
                            text: win.edNotes
                            onTextChanged: if (dialogLayer.visible) win.edNotes = text
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: win.edError.length > 0
                        text: win.edError
                        color: Theme.danger
                        font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        Ghost {
                            visible: win.edId.length > 0
                            mark: qsTr("Delete"); danger: true
                            onTapped: win.askRemove({ id: win.edId, title: win.edTitle, iso: win.edOccIso, repeat: win.edOccRepeat, source: win.edSource === "reminder" ? "reminders" : "event" }, true)
                        }
                        Item { Layout.fillWidth: true }
                        Ghost { mark: qsTr("Cancel"); onTapped: win.closeDialog() }
                        Ghost { mark: qsTr("Save"); on: true; onTapped: win.saveDialog() }
                    }
                }
            }
        }
    }

    // ══ SHEETS ═══════════════════════════════════════════════════════════
    // CALENDAR: make one, rename it, recolour it, delete it
    CalSheet {
        id: calSheetUi
        shown: win.calSheet
        cardW: 440
        title: win.calEditId.length ? qsTr("Edit calendar") : qsTr("New calendar")
        subtitle: win.calEditId.length ? "" : qsTr("Keep work, family and travel apart: each has its own colour and can be shown or hidden.")
        onCancelled: win.calSheet = false
        onClosed: win.takeKeys()
        Connections {
            target: win
            function onCalSheetChanged() {
                if (win.calSheet) { calNameField.text = win.calName; Qt.callLater(calNameField.focusField); }
            }
        }
        SetField {
            id: calNameField
            Layout.fillWidth: true
            FieldMenu { target: parent.inputItem }
            placeholder: qsTr("Calendar name")
            maximumLength: 60
            invalid: win.calError.length > 0
            onEdited: function (t) { win.calName = t; win.calError = ""; }
            onAccepted: win.saveCal()
        }
        AppCap { label: qsTr("Colour") }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.s3
            Repeater {
                model: win.slots
                Swatch {
                    required property var modelData
                    slot: modelData
                    chosen: win.calSlot === modelData
                    onPicked: win.calSlot = modelData
                }
            }
        }
        // what an event on it will look like
        Item {
            Layout.fillWidth: true
            implicitHeight: 28
            Rectangle {
                anchors.left: parent.left; anchors.right: parent.right
                height: 24; radius: 6
                color: Theme.soften(win.slotColour(win.calSlot), 0.26)
                Rectangle { x: 0; y: 4; width: 3; height: parent.height - 8; radius: 1.5; color: win.slotColour(win.calSlot) }
                Text {
                    anchors.fill: parent; anchors.leftMargin: 10
                    verticalAlignment: Text.AlignVCenter
                    renderType: Theme.textCrisp
                    text: (win.calName.trim().length ? win.calName.trim() : qsTr("Calendar")) + "  ·  " + qsTr("an event looks like this")
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption + 1
                    elide: Text.ElideRight
                }
            }
        }
        Text {
            renderType: Theme.textCrisp
            visible: win.calError.length > 0
            Layout.fillWidth: true
            text: win.calError
            color: Theme.danger
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            wrapMode: Text.WordWrap
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            Ghost {
                visible: win.calEditId.length > 0 && win.calEditId !== "my"
                mark: qsTr("Delete…"); danger: true
                onTapped: win.askDeleteCalendar(win.calEditId)
            }
            Item { Layout.fillWidth: true }
            Ghost { mark: qsTr("Cancel"); onTapped: win.calSheet = false }
            Ghost { mark: win.calEditId.length ? qsTr("Save") : qsTr("Create"); on: true; onTapped: win.saveCal() }
        }
    }

    // EXPORT: an event, a calendar, the shown calendars, or everything; all dates, this month, or a range
    CalSheet {
        id: exSheet
        shown: win.exOpen
        cardW: 540
        title: win.exScope === "event" ? qsTr("Export event") : qsTr("Export as .ics")
        subtitle: qsTr("A standard calendar file. Google Calendar, Apple Calendar, Outlook and Thunderbird all open it.")
        onCancelled: win.exOpen = false
        onClosed: win.takeKeys()
        Connections {
            target: win
            function onExOpenChanged() { if (win.exOpen) exPathField.text = win.exPath; }
            function onExPathChanged() { if (win.exOpen && exPathField.text !== win.exPath) exPathField.text = win.exPath; }
        }
        AppCap { label: qsTr("What") }
        Text {
            visible: win.exScope === "event"
            Layout.fillWidth: true
            renderType: Theme.textCrisp
            text: "“" + win.exEventTitle + "”"
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            elide: Text.ElideRight
        }
        AppSeg {
            visible: win.exScope !== "event"
            options: [{ value: "calendar", label: qsTr("One calendar") },
                      { value: "visible", label: qsTr("Shown calendars") },
                      { value: "all", label: qsTr("Everything") }]
            value: win.exScope
            onSelected: function (v) { win.exScope = v; win.exTouched(); }
        }
        Flow {
            visible: win.exScope === "calendar"
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: win.calendars
                Item {
                    required property var modelData
                    width: exChip.width; height: 32
                    Ghost { id: exChip; mark: "    " + modelData.name; on: win.exCalId === modelData.id
                            onTapped: { win.exCalId = modelData.id; win.exTouched(); } }
                    Rectangle {
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        width: 8; height: 8; radius: 4
                        color: win.slotColour(modelData.colour)
                    }
                }
            }
        }
        AppCap { visible: win.exScope !== "event"; label: qsTr("When") }
        AppSeg {
            visible: win.exScope !== "event"
            options: [{ value: "all", label: qsTr("All dates") },
                      { value: "month", label: win.monthNames[win.viewMonth] + " " + win.viewYear },
                      { value: "custom", label: qsTr("Choose dates") }]
            value: win.exRange
            onSelected: function (v) { win.exRange = v; win.exTouched(); }
        }
        RowLayout {
            visible: win.exScope !== "event" && win.exRange === "custom"
            Layout.fillWidth: true
            spacing: Theme.s4
            SetField {
                Layout.fillWidth: true
                numeric: true
                placeholder: qsTr("From  YYYY-MM-DD")
                text: win.exFrom
                invalid: win.exFrom.length > 0 && !/^\d{4}-\d{2}-\d{2}$/.test(win.exFrom)
                onEdited: function (t) { win.exFrom = t.trim(); win.exTouched(); }
            }
            Text { renderType: Theme.textCrisp; text: "–"; color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
            SetField {
                Layout.fillWidth: true
                numeric: true
                placeholder: qsTr("To  YYYY-MM-DD")
                text: win.exTo
                invalid: win.exTo.length > 0 && !/^\d{4}-\d{2}-\d{2}$/.test(win.exTo)
                onEdited: function (t) { win.exTo = t.trim(); win.exTouched(); }
            }
        }
        Text {
            Layout.fillWidth: true
            renderType: Theme.textCrisp
            visible: win.exCount >= 0
            text: win.exCount === 0 ? qsTr("Nothing to export for this choice.")
                : (win.exCount === 1 ? qsTr("1 event") : qsTr("%1 events").arg(win.exCount)) + (win.exWho.length ? "  ·  " + win.exWho : "")
            color: win.exCount === 0 ? Theme.warn : Theme.textMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            elide: Text.ElideRight
        }
        AppCap { label: qsTr("Save to") }
        SetField {
            id: exPathField
            Layout.fillWidth: true
            FieldMenu { target: parent.inputItem }
            placeholder: qsTr("~/Downloads/calendar.ics")
            onEdited: function (t) { win.exPath = t; win.exPathTouched = true; win.exExists = false; win.exErr = ""; win.exDone = false; win.exMsg = ""; }
            onAccepted: win.doExport(false)
        }
        Text {
            visible: win.exErr.length > 0 || win.exMsg.length > 0
            Layout.fillWidth: true
            renderType: Theme.textCrisp
            text: win.exErr.length > 0 ? win.exErr : win.exMsg
            color: win.exErr.length > 0 ? (win.exExists ? Theme.warn : Theme.danger) : Theme.ok
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            wrapMode: Text.WrapAnywhere
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            Item { Layout.fillWidth: true }
            Ghost { mark: win.exDone ? qsTr("Close") : qsTr("Cancel"); onTapped: win.exOpen = false }
            Ghost { visible: win.exExists; mark: qsTr("Replace it"); danger: true; onTapped: win.doExport(true) }
            Ghost {
                visible: !win.exDone && !win.exExists
                mark: win.exBusy ? qsTr("Saving…") : qsTr("Export")
                on: true
                enabled: !win.exBusy && win.exCount !== 0 && win.exRangeOk
                onTapped: win.doExport(false)
            }
        }
    }

    // IMPORT: a file, what is in it, and which calendar it goes into
    CalSheet {
        id: imSheet
        shown: win.imOpen
        cardW: 540
        title: qsTr("Import a calendar file")
        subtitle: qsTr("Choose an .ics file, or drop one on this window. Events already imported are skipped, so importing twice is safe.")
        onCancelled: win.imOpen = false
        onClosed: win.takeKeys()
        Connections {
            target: win
            function onImOpenChanged() { if (win.imOpen) { imPathField.text = win.imPath; Qt.callLater(imPathField.focusField); } }
        }
        AppCap { label: qsTr("File") }
        SetField {
            id: imPathField
            Layout.fillWidth: true
            FieldMenu { target: parent.inputItem }
            placeholder: qsTr("~/Downloads/holidays.ics")
            invalid: win.imErr.length > 0
            onEdited: function (t) { win.imPath = t; win.imDone = false; win.imMsg = ""; imDebounce.restart(); }
            onAccepted: win.imPreview()
        }
        Text {
            visible: win.imErr.length > 0
            Layout.fillWidth: true
            renderType: Theme.textCrisp
            text: win.imErr
            color: Theme.danger
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            wrapMode: Text.WrapAnywhere
        }
        ColumnLayout {
            visible: !!win.imPrev
            Layout.fillWidth: true
            spacing: Theme.s2
            Text {
                Layout.fillWidth: true
                renderType: Theme.textCrisp
                text: win.imPrev ? ((win.imPrev.count === 1 ? qsTr("1 event") : qsTr("%1 events").arg(win.imPrev.count))
                      + (win.imPrev.duplicates ? "  ·  " + qsTr("%1 already here").arg(win.imPrev.duplicates) : "")
                      + (win.imPrev.repeating ? "  ·  " + qsTr("%1 repeat").arg(win.imPrev.repeating) : "")) : ""
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                font.weight: Font.DemiBold
            }
            Text {
                visible: win.imPrev && win.imPrev.sample && win.imPrev.sample.length > 0
                Layout.fillWidth: true
                renderType: Theme.textCrisp
                text: win.imPrev && win.imPrev.sample ? win.imPrev.sample.join("  ·  ") : ""
                color: Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption + 1
                elide: Text.ElideRight
            }
        }
        AppCap { visible: !!win.imPrev; label: qsTr("Add them to") }
        Flow {
            visible: !!win.imPrev
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: win.calendars
                Item {
                    required property var modelData
                    width: imChip.width; height: 32
                    Ghost { id: imChip; mark: "    " + modelData.name; on: win.imTarget === modelData.id; onTapped: win.imTarget = modelData.id }
                    Rectangle {
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        width: 8; height: 8; radius: 4
                        color: win.slotColour(modelData.colour)
                    }
                }
            }
            Ghost {
                mark: win.imPrev && win.imPrev.calname ? qsTr("New: %1").arg(win.imPrev.calname) : qsTr("A new calendar")
                icon: "plus"
                on: win.imTarget === "new"
                onTapped: win.imTarget = "new"
            }
        }
        Text {
            visible: win.imMsg.length > 0
            Layout.fillWidth: true
            renderType: Theme.textCrisp
            text: win.imMsg
            color: Theme.ok
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            wrapMode: Text.WordWrap
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            Item { Layout.fillWidth: true }
            Ghost { mark: win.imDone ? qsTr("Close") : qsTr("Cancel"); onTapped: win.imOpen = false }
            Ghost {
                visible: !win.imDone
                mark: win.imBusy ? qsTr("Importing…") : qsTr("Import")
                on: true
                enabled: !!win.imPrev && win.imPrev.count > 0 && !win.imBusy
                onTapped: win.doImport()
            }
        }
    }

    // SETTINGS: how the calendar looks and where the week begins
    CalSheet {
        id: prefUi
        shown: win.prefSheet
        cardW: 520
        title: qsTr("Calendar settings")
        onCancelled: win.prefSheet = false
        onClosed: win.takeKeys()
        FormRow {
            label: qsTr("Week starts on")
            AppSeg {
                options: [{ value: "mon", label: qsTr("Monday") }, { value: "sun", label: qsTr("Sunday") }]
                value: win.prefs.weekStart
                onSelected: function (v) { win.savePrefs({ weekStart: v }); }
            }
        }
        FormRow {
            label: qsTr("Colour events by")
            AppSeg {
                options: [{ value: "auto", label: qsTr("Automatic") }, { value: "calendar", label: qsTr("Calendar") }, { value: "category", label: qsTr("Category") }]
                value: win.prefs.colourBy
                onSelected: function (v) { win.savePrefs({ colourBy: v }); }
            }
        }
        FormRow {
            label: qsTr("Week numbers")
            AppSeg {
                options: [{ value: true, label: qsTr("Show") }, { value: false, label: qsTr("Hide") }]
                value: !!win.prefs.weekNums
                onSelected: function (v) { win.savePrefs({ weekNums: v }); }
            }
        }
        FormRow {
            label: qsTr("Completed reminders")
            AppSeg {
                options: [{ value: false, label: qsTr("Show") }, { value: true, label: qsTr("Hide") }]
                value: !!win.prefs.hideDone
                onSelected: function (v) { win.savePrefs({ hideDone: v }); }
            }
        }
        FormRow {
            label: qsTr("Week and day open at")
            Ghost { mark: "−"; onTapped: win.savePrefs({ dayStartHour: (win.prefs.dayStartHour + 23) % 24 }) }
            Text {
                renderType: Theme.textCrisp
                text: CL.hourLabel(win.prefs.dayStartHour, win.use12h)
                color: Theme.text
                font.family: Theme.fNum
                font.pixelSize: Theme.tHead
                font.features: ({ "tnum": 1 })
            }
            Ghost { mark: "+"; onTapped: win.savePrefs({ dayStartHour: (win.prefs.dayStartHour + 1) % 24 }) }
        }
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            Ghost { mark: qsTr("Done"); on: true; onTapped: win.prefSheet = false }
        }
    }

    AskSheet { id: ask; anchors.fill: parent; z: 90
        onShownChanged: if (!ask.shown && win.dlg) dialogLayer.forceActiveFocus() }
}
