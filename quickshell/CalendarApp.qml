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
import QtQuick.Shapes
import QtQuick.Effects
import "./appkit"
import QtQuick.Layouts
import "CalendarLayout.js" as CL
import "CalendarAgenda.js" as CA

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
    // The size a person leaves the window at is remembered under this key. The old key held 860x603 from a
    // build that opened too small, which made every open the wrong size (checklist: 1020x640); a new key starts
    // from the right size, and from here on remembers the person's own.
    sizeKey: "nyxus-calendar-1020"

    property string view: "month"
    // ── MULTIPLE CALENDARS (calendars.json, via calendar-io.py) ──────────
    // A calendar is { id, name, colour (a palette SLOT), visible, count }. An event carries its
    // calendar's id; one with none belongs to the default calendar, so a calendar file written
    // before calendars existed shows exactly as it did.
    property var calendars: [{ id: "my", name: qsTr("My calendar"), colour: "teal", visible: true, count: null }]          // count null = not known (never read, or not readable now)
    property var prefs: ({ weekStart: "mon", colourBy: "auto", weekNums: false, dayStartHour: 7, hideDone: false,
                           tz2: "", holidays: true, defaultAlert: -1, defaultLen: 60, lastView: "month" })
    property var zone: ({ name: "", abbr: "" })     // this machine's time zone (from the helper)
    property var tz2: ({})                          // the second zone beside the hours: { name, abbr, offset, city }
    property var upcoming: []                       // what is next, from now (the day panel's list)
    property bool upRead: false                     // it has been read
    property var yearCounts: ({})                   // year view: events per day
    property int yearMax: 1
    property int yearRead: 0                 // the year yearCounts is about; 0 = none read yet
    property string yearFault: ""
    property var catOff: ({})                // categories switched off in the rail
    property var found: []                   // search results (the whole file, not the month on screen)
    property bool searching: false
    property bool searchBusy: false
    property bool searchCut: false
    property string searchFault: ""          // why the last search brought no answer
    property string loadedA: ""              // the days asked for (what the view on screen needs)
    property string loadedB: ""
    // T-0276: WHAT IS KNOWN. win.events covers readA..readB; a day outside them is unread, never free. `readFault` is why the last
    // read brought nothing ("" = it did); what was read before it stays on show.
    property string readA: ""
    property string readB: ""
    property string readFault: ""
    property double readAt: 0
    readonly property var stageDays: win.viewRange()          // the days the view on screen draws
    readonly property bool stageKnown: win.known(win.stageDays[0]) && win.known(win.stageDays[1])
    readonly property bool unread: !win.stageKnown && (win.readA === "" || win.readFault !== "" || rangeAsk.slow)
    readonly property bool dayUnread: !win.known(win.selIso)
    function known(iso) { return win.readA !== "" && iso >= win.readA && iso <= win.readB; }
    // an unread day that has to be called one: the reading of it failed, takes longer than a glance, or was never asked for.
    // (Until then an unread day draws nothing and says nothing: no 0, no "nothing on this day".)
    function lost(iso) { return win.loadedA !== "" && !win.known(iso) && (!rangeAsk.open || rangeAsk.slow); }
    function lostMonth(y, m) { return win.lost(win.iso(y, m, 1)) || win.lost(win.iso(y, m, win.daysInMonth(y, m))); }
    readonly property bool yearUnread: win.yearRead !== win.selYear
    readonly property var lostSubs: win.calendars.filter(function (c) { return !!c.unread; })          // calendars whose events are missing
    // "~/.config/nyxus/agenda.json can not be read (Permission denied)": the first sentence of a longer reason
    function reasonOf(j) {
        var t = String((j && j.error) || qsTr("The calendar helper did not answer."));
        var k = t.search(/\. [A-Z]/);
        return k > 0 ? t.substring(0, k) : t.replace(/\.$/, "");
    }
    readonly property string stageFault: win.readFault !== ""
        ? (win.stageKnown ? qsTr("Your events could not be read again. These are from %1").arg(Qt.formatTime(new Date(win.readAt), Prefs.timeFmt))
                          : qsTr("Your events could not be read, so these days are not empty")) + "  ·  " + win.readFault
        : win.lostSubs.length > 0 ? qsTr("The events of “%1” are missing here").arg(win.lostSubs[0].name) + "  ·  " + win.reasonOf({ error: win.lostSubs[0].unread }) : ""
    function readAgain() {
        if (win.readFault !== "") { win.refresh(); if (win.view === "year") win.loadYear(); }
        else for (var i = 0; i < win.lostSubs.length; i++) win.refreshSub(win.lostSubs[i].id);
    }
    property var viewBeforeSearch: ""
    // "auto" follows the locale (Qt: 1 = Monday ... 7 = Sunday, JS: 0 = Sunday); the default stays "mon"
    readonly property int weekStart: win.prefs.weekStart === "auto" ? (Qt.locale().firstDayOfWeek === 7 ? 0 : 1)
                                     : win.prefs.weekStart === "sun" ? 0 : 1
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
    property string edInvitees: ""                  // "Ana <ana@x.org>, bob@x.org, Carol": names and/or emails
    property string edTzNote: ""                    // "= 17:30 – 18:30 your time · Thu 10 Dec" for a zoned event
    property int edY: new Date().getFullYear()
    property int edM: new Date().getMonth()
    property int edD: new Date().getDate()
    property bool edAllDay: false
    property int edSH: 9
    property int edSM: 0
    property bool edHasEnd: true
    property int edEY: new Date().getFullYear()      // the day it ends (multi-day events)
    property int edEMo: 0
    property int edED: new Date().getDate()
    property int edEH: 10
    property int edEM: 0
    property string edCat: "General"
    property string edCal: "my"
    property string edRepeat: "none"
    property int edRemind: -1
    property var edAlerts: []                       // lead minutes, up to five
    property int edInterval: 1                      // every N days / weeks / months / years
    property var edWeekdays: []                     // weekly: Mon=0 .. Sun=6
    property int edMonthNth: 0                      // monthly: 0 = by date, 1..4 / -1 = "2nd Tuesday" / "last Friday"
    property string edEnds: "never"                 // never | until | count
    property string edUntil: ""
    property int edCount: 10
    property string edTz: ""                        // "" = this machine's zone
    property bool edDone: false                     // a reminder's tick
    property string edRuleSnap: ""                  // the rule as it was opened (a changed rule cannot be "this day only")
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
        case "azure":  return Theme.swaCalWork;
        case "violet": return Theme.swaCalPersonal;
        case "green":  return Theme.swaCalHealth;
        case "plum":   return Theme.swaCalBirthday;
        case "indigo": return Theme.swaCalTravel;
        case "gold":   return Theme.swaGoldGlow;
        case "accent": return Theme.swaAccInk;
        default:       return Theme.swaCalGeneral;
        }
    }
    // A calendar events can be put on: a local one, or a CalDAV account's calendar the server lets us write
    // (two-way). A plain subscribed feed (.ics address) is read-only.
    function calWritable(c) { return !!c && (!c.sub || (!!c.sub.account && !!c.sub.writable)); }
    function calOf(id) {
        for (var i = 0; i < win.calendars.length; i++) if (win.calendars[i].id === id) return win.calendars[i];
        return win.calendars.length ? win.calendars[0] : null;
    }
    readonly property color ice: Theme.swaIcePrime
    readonly property color iceHair: Theme.swaLitLook[4]
    readonly property color iceFocus: Theme.swaLitState[0]
    readonly property color magma: Theme.mxBleed ? Theme.swaW : Theme.paintLayers.magma[5]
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
        if (ev && ev.source === "holiday") return Theme.swaIcePrime;
        if (!ev || ev.source === "reminders") return Theme.swaCalGeneral;
        return win.byCalendar ? win.slotColour(ev.calColour) : Theme.swaCalCategoryColor(ev.category);
    }
    function p2(n) { return (n < 10 ? "0" : "") + n; }
    function hm(h, m) { return win.p2(h) + ":" + win.p2(m); }
    function rowTime(ev) {
        if (!ev) return "";
        var n = ev.spanDays || 1;
        if (ev.allDay) return n > 1 ? qsTr("All day · day %1 of %2").arg((ev.dayIndex || 0) + 1).arg(n) : qsTr("All day");
        if (n > 1) {
            var a = win.isoParts(ev.occStart), b = win.isoParts(ev.occEnd);
            return (ev.occStartTime || "") + " " + Qt.formatDate(new Date(a[0], a[1], a[2]), "ddd") + " – "
                 + (ev.occEndTime || "") + " " + Qt.formatDate(new Date(b[0], b[1], b[2]), "ddd");
        }
        var t = ev.start ? CL.spanLabel(CL.minutesOf(ev.start), CL.minutesOf(ev.endTime), win.use12h) : "";
        return t + (ev.tz ? "  (" + (ev.baseStart || "") + " " + (ev.tzAbbr || win.tzCity(ev.tz)) + ")" : "");
    }
    readonly property var monthShort: ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    // what the toolbar calls the span on screen, per view
    readonly property string rangeText: {
        // the year only when it is not this one (the toolbar has room for the days, not for "2026" every time)
        if (win.view === "week") return CL.rangeLabel(win.weekDays, win.monthShort).replace(" " + new Date().getFullYear(), "");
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
    property var gridAt: ({ days: null, y: -1 })      // where the week / day view was last scrolled to, and for which days
    readonly property var weekDays: CL.weekOf(win.selYear, win.selMonth, win.selDay, win.weekStart)
    readonly property var dayCols: [{ y: win.selYear, m: win.selMonth, d: win.selDay,
                                      iso: win.iso(win.selYear, win.selMonth, win.selDay),
                                      dow: new Date(win.selYear, win.selMonth, win.selDay).getDay() }]
    readonly property string todayIso: win.iso(win.now.getFullYear(), win.now.getMonth(), win.now.getDate())
    readonly property string selIso: win.iso(win.selYear, win.selMonth, win.selDay)
    readonly property int monthWeeks: CL.weeksIn(win.viewYear, win.viewMonth, win.weekStart)

    function io() { return Quickshell.shellPath("calendar-io.py"); }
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
    function dayAfter(y, m, d, n) { var x = new Date(y, m, d + n); return win.iso(x.getFullYear(), x.getMonth(), x.getDate()); }
    // The days each view DRAWS. Month (and the day panel beside the year): the 6x7 (or 5x7) grid. Agenda: three months ahead.
    function viewRange() {
        if (win.view === "week") return [win.weekDays[0].iso, win.weekDays[6].iso];
        if (win.view === "day") return [win.selIso, win.selIso];
        if (win.view === "agenda") return [win.selIso, win.dayAfter(win.selYear, win.selMonth, win.selDay, 91)];
        return win.padRange();
    }
    // The days that are READ for it: those, a week either side of a week (so paging one does not wait on the helper) and three
    // days either side of a day; and every other day the window says something about: the chosen day with its week (it can stand
    // in another month than the one on screen) and the small months' dots. What is more than a year away is left out, and is
    // then called unread.
    readonly property int farthest: 400
    function needRange() {
        var r = win.viewRange(), w = win.weekDays;
        function span(a, b) { return (new Date(b + "T12:00") - new Date(a + "T12:00")) / 86400000; }
        function add(a, b) { var x = a < r[0] ? a : r[0], y = b > r[1] ? b : r[1]; if (span(x, y) <= win.farthest) r = [x, y]; }
        if (win.view === "week") add(win.dayAfter(w[0].y, w[0].m, w[0].d, -7), win.dayAfter(w[6].y, w[6].m, w[6].d, 7));
        else if (win.view === "day") add(win.dayAfter(win.selYear, win.selMonth, win.selDay, -3), win.dayAfter(win.selYear, win.selMonth, win.selDay, 3));
        add(w[0].iso, w[6].iso);
        [mini, miniNext].forEach(function (m) { if (m === mini || m.visible) add(win.iso(m.viewYear, m.viewMonth, 1), win.iso(m.viewYear, m.viewMonth, win.daysInMonth(m.viewYear, m.viewMonth))); });
        return r;
    }
    // asked for three times in one go when the window opens (open, visible, the opener): read once, when they are all through
    // (settings-freeze-1212: it was three rounds of helpers, the first two killed or thrown away)
    function refresh() { Qt.callLater(win._refreshNow); }
    function _refreshNow() {
        var r = win.needRange();
        win.loadedA = r[0]; win.loadedB = r[1];
        rangeAsk.put(["python3", win.io(), "range", r[0], r[1]], r);
        win.loadUpcoming();
        if (win.view === "year") win.loadYear();
    }
    // what is next from now: the day panel's "Upcoming" (the next 60 days, the shown calendars)
    function loadUpcoming() {
        var a = new Date(), b = new Date(a.getFullYear(), a.getMonth(), a.getDate() + 60);
        win.job(["range", win.iso(a.getFullYear(), a.getMonth(), a.getDate()), win.iso(b.getFullYear(), b.getMonth(), b.getDate()), "visible"], function (j) {
            if (!j || !j.ok) return;
            var nowHm = win.hm(new Date().getHours(), new Date().getMinutes()), out = [], seen = {};
            for (var i = 0; i < j.events.length && out.length < 18; i++) {
                var e = j.events[i];
                if (e.iso === win.todayIso && !e.allDay && !e.banded && (e.endTime || e.start) < nowHm) continue;   // over already
                if (win.catOff[e.category || "General"] || (win.prefs.hideDone && e.done)) continue;
                var key = e.id + "|" + e.occ;
                if (seen[key]) continue;                         // a multi-day event once, on its first day here
                seen[key] = true;
                out.push(e);
            }
            win.upRead = true;
            win.upcoming = out;
        });
    }
    // the year view's heat: events per day over the whole year on screen
    function loadYear() { yearAsk.put(["python3", win.io(), "counts", win.selYear + "-01-01", win.selYear + "-12-31"], win.selYear); }
    onSelYearChanged: if (win.view === "year") win.loadYear()
    // reload only when the view has walked out of what is already loaded
    function ensureLoaded() {
        var r = win.needRange();
        if (!win.loadedA.length || win.readFault !== "" || r[0] < win.loadedA || r[1] > win.loadedB) win.refresh();
    }
    onViewChanged: {
        if (win.view !== "month") { win.viewYear = win.selYear; win.viewMonth = win.selMonth; }
        win.ensureLoaded();
        if (win.view === "year") win.loadYear();
        if (win.viewRestored && win.view !== win.prefs.lastView) win.savePrefs({ lastView: win.view });   // reopens on it
    }
    property bool viewRestored: false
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
        // spans over several days first, oldest start first, so a span keeps one row across its days;
        // then the day's all-day events, then the timed ones by time
        function rank(e) { return (e.spanDays || 1) > 1 ? 0 : (e.allDay || e.banded ? 1 : 2); }
        out.sort(function (a, b) {
            var ra = rank(a), rb = rank(b);
            if (ra !== rb) return ra - rb;
            if (ra === 0) {
                if (a.occStart !== b.occStart) return a.occStart < b.occStart ? -1 : 1;
                if (a.spanDays !== b.spanDays) return b.spanDays - a.spanDays;
                return String(a.id) < String(b.id) ? -1 : 1;
            }
            var ka = ra === 1 ? String(a.title) : (a.start || "");
            var kb = rb === 1 ? String(b.title) : (b.start || "");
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
    // events per category among the visible CALENDARS (the category filter itself must not zero its own count), on the days the
    // view draws. While those are being read the last counts stand: half of a month is no count.
    readonly property var catNow: {
        if (!win.stageKnown) return null;
        var n = {}, a = win.stageDays[0], b = win.stageDays[1];
        for (var i = 0; i < win.events.length; i++) {
            var e = win.events[i];
            if (e.calHidden || e.iso < a || e.iso > b) continue;
            var c = e.source === "reminders" ? "General" : (e.category || "General");
            n[c] = (n[c] || 0) + 1;
        }
        return n;
    }
    property var catHeld: ({})
    onCatNowChanged: if (win.catNow) win.catHeld = win.catNow
    function categoryCount(cat) { return win.catHeld[cat] || 0; }
    // hours of timed events booked on a day, e.g. "3.5" — what "how busy am I" is. Two at the same hour take that hour once.
    function bookedHours(y, m, d) {
        var min = 0, upto = 0, ev = win.eventsOn(y, m, d);
        var sp = ev.map(function (e) { return e.allDay ? null : CL.spanOf(e, 30); }).filter(function (x) { return x !== null; });
        sp.sort(function (a, b) { return a.s - b.s; });
        for (var i = 0; i < sp.length; i++) {
            min += Math.max(0, sp[i].e - Math.max(sp[i].s, upto));
            upto = Math.max(upto, sp[i].e);
        }
        return min === 0 ? "" : (Math.round(min / 6) / 10).toString();
    }
    // the holidays and days of note ahead of today, for the rail (none when they are switched off): the next three in half a year
    readonly property var notesAhead: {
        var t = win.todayIso.split("-");
        return win.prefs.holidays ? CA.notesAhead(Number(t[0]), Number(t[1]) - 1, Number(t[2]), 183, 3, Holidays.namesForDay) : [];
    }
    // what is coming, less the chosen day's own events: the rail lists those right above, and said them twice
    readonly property var upcomingElse: win.upcoming.filter(function (e) { return e.iso !== win.selIso; })
    // "5 in 7 days  ·  9 this month": the two counts the summary strip carried, beside the rail's "Upcoming"
    readonly property string aheadLine: {
        var t = win.now, bits = [];
        // counted off the days that were read: a count over days that were not would be too small
        var a = win.known(win.todayIso) && win.known(CA.isoOf(new Date(t.getFullYear(), t.getMonth(), t.getDate() + 7))) ? win.aheadCount(7) : 0;
        var m = win.known(win.iso(win.viewYear, win.viewMonth, 1)) && win.known(win.iso(win.viewYear, win.viewMonth, win.daysInMonth(win.viewYear, win.viewMonth))) ? win.monthCount() : 0;
        if (a > 0) bits.push(qsTr("%1 in 7 days").arg(a));
        if (m > 0) bits.push(qsTr("%1 this month").arg(m));
        return bits.join("  ·  ");
    }
    // T-0218: how much the view on screen holds, for the end of its frame's line
    readonly property string stageNote: {
        if (win.searching) return "";                 // the results count themselves, in words, inside
        if (win.view === "year" ? win.yearUnread : !win.stageKnown)
            return (win.view === "year" ? win.yearFault : win.readFault) !== "" ? qsTr("not read") : (win.view === "year" ? yearAsk.slow : rangeAsk.slow) ? qsTr("reading…") : "";
        var n = 0;
        if (win.view === "month") n = win.monthCount();
        else if (win.view === "year") { for (var k in win.yearCounts) n += win.yearCounts[k]; }
        else {
            var ev = win.view === "agenda" ? win.agendaEvents() : win.gridEvents(), seen = {};
            for (var i = 0; i < ev.length; i++) {
                var key = ev[i].id + "|" + (ev[i].occ || ev[i].iso);
                if (ev[i].source === "holiday" || seen[key]) continue;          // an event over several days is one event
                seen[key] = true; n++;
            }
        }
        if (n === 0) return "";
        // and the hours booked in it, where the view is a stretch of days (the year's store holds counts only)
        var hrs = 0;
        if (win.view === "month") for (var m = win.daysInMonth(win.viewYear, win.viewMonth); m > 0; m--) hrs += Number(win.bookedHours(win.viewYear, win.viewMonth, m));
        else if (win.view === "week") for (var w = 0; w < 7; w++) hrs += win.weekHours[w];
        else if (win.view === "day") hrs = Number(win.bookedHours(win.selYear, win.selMonth, win.selDay));
        return (n === 1 ? qsTr("1 event") : qsTr("%1 events").arg(n)) + (hrs > 0 ? "  ·  " + qsTr("%1 h booked").arg(Math.round(hrs * 10) / 10) : "");
    }
    // the hours booked on each day of the chosen day's week, for the drawing at the foot of the Day card
    // (null = that day was not read, which is not 0)
    readonly property var weekHours: win.weekDays.map(function (d) { return win.known(d.iso) ? Number(win.bookedHours(d.y, d.m, d.d)) : null; })
    // T-0265: how full the days on screen are, one figure a day, for the thin line in the toolbar: the month's or the week's booked
    // hours; the year's events, a month at a time (its store holds counts); the agenda's events, day by day, three months on.
    // A day that was not read has no figure (null): the line is not drawn there.
    readonly property var loadLine: {
        var out = { v: [], now: -1, sel: -1 }, i, d;
        if (win.view === "month") {
            for (i = 1; i <= win.daysInMonth(win.viewYear, win.viewMonth); i++) out.v.push(win.known(win.iso(win.viewYear, win.viewMonth, i)) ? Number(win.bookedHours(win.viewYear, win.viewMonth, i)) : null);
            if (win.now.getFullYear() === win.viewYear && win.now.getMonth() === win.viewMonth) out.now = win.now.getDate() - 1;
            if (win.selYear === win.viewYear && win.selMonth === win.viewMonth) out.sel = win.selDay - 1;
        } else if (win.view === "week") {
            for (i = 0; i < 7; i++) { out.v.push(win.weekHours[i]); if (win.weekDays[i].iso === win.todayIso) out.now = i; if (win.weekDays[i].iso === win.selIso) out.sel = i; }
        } else if (win.view === "year") {
            out.v = win.yearUnread || yearGrid.year !== win.selYear ? [] : yearGrid.months;
            if (win.now.getFullYear() === win.selYear) out.now = win.now.getMonth();
            out.sel = win.selMonth;
        } else if (win.view === "agenda") {
            var at = {};
            for (i = 0; i < 92; i++) { d = new Date(win.selYear, win.selMonth, win.selDay + i); d = win.iso(d.getFullYear(), d.getMonth(), d.getDate()); at[d] = i; out.v.push(win.known(d) ? 0 : null); }
            for (i = 0; i < win.vis.length; i++) if (at[win.vis[i].iso] !== undefined && win.known(win.vis[i].iso)) out.v[at[win.vis[i].iso]]++;
            out.now = at[win.todayIso] === undefined ? -1 : at[win.todayIso];
        }
        return out;
    }
    // the chosen day's timed events with their place in the drawing of the day: overlapping ones one over the other
    readonly property var daySpans: CL.layoutDay(CL.splitDay(win.selEvents(), win.selIso).timed, 30).map(function (r) {
        return { s: r.s, e: r.e, lane: r.col, lanes: r.cols, color: win.colourOf(r.ev), over: win.selIso < win.todayIso || CA.stateOf(r.ev, win.now.getTime()) === "past" };
    })
    // "week 52  ·  day 360": where the chosen day stands in its year, for the end of the Day card's line
    readonly property string dayPlace: qsTr("week %1").arg(win.isoWeek(win.selYear, win.selMonth, win.selDay)) + "  ·  "
        + qsTr("day %1").arg(Math.round((Date.UTC(win.selYear, win.selMonth, win.selDay) - Date.UTC(win.selYear, 0, 0)) / 86400000))
    // a length of time as figures with their small units: 92 -> 1 h 32 min
    function spanParts(mins) {
        if (mins < 60) return [{ n: mins, u: qsTr("min") }];
        if (mins < 1440) return [{ n: Math.floor(mins / 60), u: qsTr("h") }].concat(mins % 60 ? [{ n: mins % 60, u: qsTr("min") }] : []);
        var d = Math.round(mins / 1440);
        return [{ n: d, u: d === 1 ? qsTr("day") : qsTr("days") }];
    }
    // ── craft v2: what is next, against the clock ────────────────────────
    // Today and tomorrow off the store the grids draw (so a reminder counts too), and the look-ahead list for the days
    // after. CA.nextUp only reads times, so an event found in both is still one event.
    readonly property var nextEvent: {
        var t = new Date(win.now.getFullYear(), win.now.getMonth(), win.now.getDate() + 1);
        if (!win.upRead && !(win.known(win.todayIso) && win.known(win.tomorrowIso()))) return null;          // something unread may come before it
        return CA.nextUp(win.eventsOn(win.now.getFullYear(), win.now.getMonth(), win.now.getDate())
                            .concat(win.eventsOn(t.getFullYear(), t.getMonth(), t.getDate())).concat(win.upcoming), win.now.getTime());
    }
    // "42 min", "1 h 5 min", "3 days"
    function spanWords(mins) {
        if (mins < 60) return qsTr("%1 min").arg(mins);
        if (mins < 1440) return mins % 60 ? qsTr("%1 h %2 min").arg(Math.floor(mins / 60)).arg(mins % 60) : qsTr("%1 h").arg(mins / 60);
        var d = Math.round(mins / 1440);
        return d === 1 ? qsTr("1 day") : qsTr("%1 days").arg(d);
    }
    function openNext() {
        if (!win.nextEvent) return;
        win.pickIso(win.nextEvent.ev.iso);
        win.chooseEvent(win.nextEvent.ev);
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
    // the one line under the chosen day in the rail: how many, how long
    function daySummary() {
        if (win.dayUnread) return "";
        var sel = win.selEvents(), bits = [];
        bits.push(sel.length === 0 ? qsTr("Nothing on this day") : sel.length === 1 ? qsTr("1 event on this day") : qsTr("%1 events on this day").arg(sel.length));
        var hrs = win.bookedHours(win.selYear, win.selMonth, win.selDay);
        if (hrs !== "") bits.push(qsTr("%1 h booked").arg(hrs));
        return bits.join("  ·  ");                     // what is next is the clock right under this line, not a third figure here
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
            var iso = win.iso(d.getFullYear(), d.getMonth(), d.getDate());
            var notes = win.notesOn(d.getFullYear(), d.getMonth(), d.getDate());
            for (var i = 0; i < notes.length; i++)
                out.push({ id: "note-" + iso + "-" + i, title: notes[i], iso: iso, allDay: true, source: "holiday", category: "", calName: "" });
            out = out.concat(win.eventsOn(d.getFullYear(), d.getMonth(), d.getDate()));
        }
        return out;
    }
    function tomorrowIso() {
        var d = new Date(win.now.getFullYear(), win.now.getMonth(), win.now.getDate() + 1);
        return win.iso(d.getFullYear(), d.getMonth(), d.getDate());
    }
    function canMoveTimed(ev) { return win.canMove(ev) && !ev.allDay && !ev.banded && (ev.spanDays || 1) === 1 && String(ev.start || "").length > 0; }
    function shift(dir) {
        if (win.view === "week") { win.moveSel(7 * dir); return; }
        if (win.view === "day") { win.moveSel(dir); return; }
        if (win.view === "agenda") { win.moveSel(7 * dir); return; }
        if (win.view === "year") { win.moveSelMonths(12 * dir); return; }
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
    property bool keyNav: false              // the centerpiece (t0102): the day was last moved by a key, so its cell wears the focus ring until the hand comes back
    // the chosen event (one click, Tab): "id|occurrence", drawn with a ring in every view; Enter / double click opens it
    readonly property string chosenKey: {
        var d = win.selEvents();
        return win.evCur >= 0 && win.evCur < d.length ? d[win.evCur].id + "|" + (d[win.evCur].occ || d[win.evCur].iso) : "";
    }
    function chooseEvent(ev) {
        if (!ev) return;
        var iso = String(ev.iso || ev.occStart || "");
        if (iso.length === 10 && iso !== win.selIso) win.pickIso(iso);
        var d = win.selEvents();
        for (var i = 0; i < d.length; i++)
            if (d[i].id === ev.id && (d[i].occ || d[i].iso) === (ev.occ || ev.iso)) { win.evCur = i; break; }
        win.takeKeys();
    }
    function takeKeys() { keyHost.forceActiveFocus(); }
    // a sheet that just closed hands the keys back, unless they already went somewhere on purpose while it faded
    // out (Esc then Ctrl+F at once: the search field must keep them, not lose the typing to the day grid)
    function restoreKeys() {
        if (win.dlg || searchField.inputItem.activeFocus || draftField.inputItem.activeFocus) return;
        keyHost.forceActiveFocus();
    }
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
    // Anything of the calendar's own can be dragged, repeating events too (a drop then asks: this day, this
    // and the following, or all). A repeating alarm/reminder from the reminders store keeps its schedule.
    function canMove(ev) {
        return !!ev && !!ev.id && ev.source !== "holiday" && !ev.readOnly
            && (ev.source !== "reminders" || !ev.repeat || ev.repeat === "none");
    }
    // a whole-day move (the month grid, the all-day band, the day list): times and length are kept
    function moveEvent(ev, y, m, d) {
        if (!win.canMove(ev)) return false;
        var from = win.isoParts(ev.iso);
        if (!from) return false;
        var delta = win.dayDiff(new Date(from[0], from[1], from[2]), new Date(y, m, d));
        if (delta === 0) return false;
        if (ev.source === "reminders") {
            var before = win.remCopy(ev.id), t = new Date(ev.ts);
            Reminders.update(ev.id, { ts: new Date(t.getFullYear(), t.getMonth(), t.getDate() + delta, t.getHours(), t.getMinutes()).getTime() });
            if (before) win.offerUndo(qsTr("Reminder moved"), { reminder: before });
            win.refresh();
            return true;
        }
        var o = win.isoParts(ev.occ || ev.iso), nd = new Date(o[0], o[1], o[2] + delta);
        var p = { id: ev.id, date: win.iso(nd.getFullYear(), nd.getMonth(), nd.getDate()) };
        if (ev.repeat && ev.repeat !== "none")
            win.askScope(qsTr("Move a repeating event"), false, function (scope) { p.scope = scope; p.occ = ev.occ || ev.iso; win.commitSave(p, false); });
        else win.commitSave(p, false);
        return true;
    }
    // an event's length in minutes, from its occurrence's real start and end (it may cross midnight)
    function durationOf(ev) {
        var a = win.isoParts(ev.occStart || ev.iso), b = win.isoParts(ev.occEnd || ev.iso);
        var sa = String(ev.occStartTime || ev.start || "").split(":"), sb = String(ev.occEndTime || ev.endTime || "").split(":");
        if (!a || !b || sa.length !== 2 || sb.length !== 2) return 30;
        var m = (new Date(b[0], b[1], b[2], +sb[0], +sb[1]) - new Date(a[0], a[1], a[2], +sa[0], +sa[1])) / 60000;
        return m > 0 ? Math.round(m) : 30;
    }
    // a block dragged or stretched on the time grid (local times; the helper turns them into the event's zone)
    function reschedule(ev, iso, startMin, endMin) {
        if (!win.canMove(ev)) return;
        var d0 = win.isoParts(iso);
        if (!d0) return;
        var e = endMin !== undefined && endMin > startMin ? endMin : startMin + win.durationOf(ev);
        var sd = new Date(d0[0], d0[1], d0[2], 0, startMin), xd = new Date(d0[0], d0[1], d0[2], 0, e);
        if (ev.source === "reminders") {
            var before = win.remCopy(ev.id);
            Reminders.update(ev.id, { ts: sd.getTime() });
            if (before) win.offerUndo(qsTr("Reminder moved"), { reminder: before });
            win.refresh();
            return;
        }
        var p = { id: ev.id, date: iso, allDay: false, start: win.hm(sd.getHours(), sd.getMinutes()),
                  end: win.hm(xd.getHours(), xd.getMinutes()), endDate: win.iso(xd.getFullYear(), xd.getMonth(), xd.getDate()), local: true };
        if (ev.repeat && ev.repeat !== "none")
            win.askScope(qsTr("Move a repeating event"), false, function (scope) { p.scope = scope; p.occ = ev.occ || ev.iso; win.commitSave(p, false); });
        else win.commitSave(p, false);
    }
    // a copy of an event, opened in the editor on the day it was taken from; nothing is stored until Save
    function duplicateEvent(ev) {
        if (!ev || ev.source === "reminders" || ev.source === "holiday") return;
        win.openEdit(ev, true);
        win.edId = ""; win.edOccIso = ""; win.edOccRepeat = "none";
        win.edSnap = "";
    }
    function copyDetails(ev) {
        var t = String(ev.title || "") + "\n" + Qt.formatDate(new Date(ev.iso + "T00:00"), "dddd d MMMM yyyy")
              + (ev.allDay ? "" : "  " + win.rowTime(ev)) + (ev.location ? "\n" + ev.location : "") + (ev.invitees && ev.invitees.length ? "\n" + qsTr("With: %1").arg(win.inviteeNames(ev.invitees).join(", ")) : "") + (ev.notes ? "\n" + ev.notes : "");
        copyProc.command = ["wl-copy", t];
        copyProc.running = false; copyProc.running = true;
    }
    function eventMenu(ev) {
        var rows = [];
        if (!ev || ev.source === "holiday") return rows;
        rows.push({ label: ev.readOnly ? qsTr("Details") : qsTr("Open"), icon: "pen", hint: "Enter", action: function () { win.openEdit(ev); } });
        if (ev.source === "reminders") {
            rows.push({ label: ev.done ? qsTr("Mark not done") : qsTr("Mark done"), icon: "check",
                        action: function () { var b = win.remCopy(ev.id); Reminders.toggleDone(ev.id); if (b) win.offerUndo(ev.done ? qsTr("Marked not done") : qsTr("Marked done"), { reminder: b }); win.refresh(); } });
        } else {
            rows.push({ label: qsTr("Duplicate"), icon: "copy", hint: "Ctrl+D", action: function () { win.duplicateEvent(ev); } });
            rows.push({ label: qsTr("Copy details"), icon: "doc", action: function () { win.copyDetails(ev); } });
            if (!ev.readOnly)
                rows.push({ label: qsTr("Export event…"), icon: "share", action: function () { win.openExport("event", ev.id, String(ev.title || "")); } });
            // move it to another calendar: one row per OTHER calendar
            var cur = ev.calendar || "my";
            var moves = [];
            for (var i = 0; i < win.calendars.length && moves.length < 6 && !ev.readOnly; i++) {
                var c = win.calendars[i];
                if (c.id === cur || !win.calWritable(c)) continue;
                moves.push({ label: qsTr("Move to %1").arg(c.name), icon: "layers", action: (function (cid) {
                    return function () { win.moveToCalendar(ev, cid); }; })(c.id) });
            }
            if (moves.length) { rows.push({ separator: true }); rows = rows.concat(moves); }
        }
        if (ev.readOnly) return rows;                 // a subscribed calendar's event cannot be deleted or moved
        rows.push({ separator: true });
        rows.push({ label: ev.repeat && ev.repeat !== "none" ? qsTr("Delete…") : qsTr("Delete"), icon: "trash", hint: "Del", danger: true,
                    confirm: false, why: "asks-itself", action: function () { win.askRemove(ev, false); } });
        return rows;
    }
    function dayMenu(y, m, d) {
        var rows = [{ label: qsTr("New event here"), icon: "plus", hint: "Enter",
                      action: function () { win.pickDay(y, m, d); win.openNew(); } },
                    { label: qsTr("New all-day event"), icon: "sun",
                      action: function () { win.openNewAllDay(y, m, d); } },
                    { label: qsTr("New reminder here"), icon: "bell",
                      action: function () { win.pickDay(y, m, d); win.openNew(); win.edSource = "reminder"; win.edSH = 9; win.edSM = 0; win.edSnap = win.snapEd(); } },
                    { label: qsTr("Quick add…"), icon: "pen", hint: "Q", action: function () { win.pickDay(y, m, d); win.openQuick(); } }];
        rows.push({ separator: true });
        if (!win.isToday(win.selYear, win.selMonth, win.selDay) || win.viewMonth !== new Date().getMonth() || win.viewYear !== new Date().getFullYear())
            rows.push({ label: qsTr("Go to today"), icon: "cal", hint: "T", action: function () { win.goToday(); } });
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
    // the toolbar's ⋯ menu: everything that is not a view
    // ── PRINT (shared sheet): what is on screen, as a page: the month grid, the week, the day or the agenda ──
    function printDayRec(y, m, d, withLabel, inMonth) {
        var evs = win.eventsOn(y, m, d), out = [];
        if (!win.known(win.iso(y, m, d))) out.push({ time: "", title: qsTr("not read"), where: "", note: "" });          // on paper too: unread is not empty
        for (var i = 0; i < evs.length; i++) {
            var ev = evs[i];
            out.push({ time: ev.allDay ? "" : String(win.rowTime(ev)).replace(/\s+\(.*$/, ""), title: String(ev.title || ""),
                       where: String(ev.location || ""), note: String(ev.notes || "").split("\n")[0] });
        }
        var dt = new Date(y, m, d);
        return { label: withLabel === "num" ? String(d) : Qt.formatDate(dt, "dddd d MMMM"), inMonth: inMonth !== false, events: out };
    }
    function printView() {
        var v = win.view, days = [], spec = { kind: "calendar", title: win.rangeText, mode: v };
        if (v === "year") v = spec.mode = "month";
        if (v === "month") {
            spec.title = win.monthNames[win.viewMonth] + " " + win.viewYear;
            var first = (new Date(win.viewYear, win.viewMonth, 1).getDay() - win.weekStart + 7) % 7;
            var n = CL.weeksIn(win.viewYear, win.viewMonth, win.weekStart) * 7;
            var names = [];
            for (var w = 0; w < 7; w++) names.push(Qt.locale().dayName((win.weekStart + w) % 7, Locale.LongFormat));
            spec.weekdays = names;
            for (var i = 0; i < n; i++) {
                var x = new Date(win.viewYear, win.viewMonth, 1 - first + i);
                days.push(win.printDayRec(x.getFullYear(), x.getMonth(), x.getDate(), "num", x.getMonth() === win.viewMonth));
            }
        } else if (v === "week") {
            var wd = win.weekDays;
            for (var k = 0; k < wd.length; k++) days.push(win.printDayRec(wd[k].y, wd[k].m, wd[k].d, "long"));
        } else if (v === "day") {
            days.push(win.printDayRec(win.selYear, win.selMonth, win.selDay, "long"));
        } else {                                   // agenda: the next 30 days from the selected one
            spec.title = qsTr("Agenda from %1").arg(Qt.formatDate(new Date(win.selYear, win.selMonth, win.selDay), "d MMMM yyyy"));
            for (var a = 0; a < 30; a++) {
                var y2 = new Date(win.selYear, win.selMonth, win.selDay + a);
                days.push(win.printDayRec(y2.getFullYear(), y2.getMonth(), y2.getDate(), "long"));
            }
        }
        spec.days = days;
        prn.open(spec);
    }
    function moreMenu() {
        return [{ label: qsTr("Quick add…"), icon: "pen", hint: "Q", action: function () { win.openQuick(); } },
                { label: qsTr("New reminder"), icon: "bell", action: function () { win.openNew(); win.edSource = "reminder"; win.edSnap = win.snapEd(); } },
                { separator: true },
                { label: qsTr("Import .ics…"), icon: "dl", hint: "Ctrl+I", action: function () { win.openImport(""); } },
                { label: qsTr("Subscribe to a calendar…"), icon: "globe", action: function () { win.openSub(""); } },
                { label: qsTr("Add a calendar account (CalDAV)…"), icon: "user", action: function () { Bus.openSettings("online"); } },
                { label: qsTr("Export .ics…"), icon: "share", hint: "Ctrl+E", action: function () { win.openExport("visible", "", ""); } },
                { label: qsTr("Print…"), icon: "printer", hint: "Ctrl+P", action: function () { win.printView(); } },
                { separator: true },
                { label: win.prefs.holidays ? qsTr("Hide holidays") : qsTr("Show holidays"), icon: "star", action: function () { win.savePrefs({ holidays: !win.prefs.holidays }); } },
                { label: win.prefs.weekNums ? qsTr("Hide week numbers") : qsTr("Show week numbers"), icon: "list", action: function () { win.savePrefs({ weekNums: !win.prefs.weekNums }); } },
                { separator: true },
                { label: qsTr("Keyboard shortcuts"), icon: "keyboard", hint: "?", action: function () { win.keysSheet = true; } },
                { label: qsTr("Calendar settings…"), icon: "gear", action: function () { win.prefSheet = true; } }];
    }
    function newEventCalendar() {
        var only = "", n = 0;
        for (var i = 0; i < win.calendars.length; i++)
            if (win.calendars[i].visible) { n++; only = win.calendars[i].id; }
        var oc = n === 1 ? win.calOf(only) : null;
        return (n === 1 && win.calWritable(oc)) ? only : "my";
    }
    function findEvent(id, isoDay) {
        for (var i = 0; i < win.events.length; i++)
            if (String(win.events[i].id) === String(id) && (!isoDay || String(win.events[i].iso || "") === String(isoDay))) return win.events[i];
        return null;
    }
    // One place for the window's keys (not while the dialog is up, and not while a field has the keys).
    function onKey(key, mods) {
        // the editor's own keys, wherever the focus went inside the window (a click on a calendar chip left it on
        // the window, and Ctrl+Enter / Esc then did nothing, fence 12-05)
        if (win.dlg && !ask.shown && !win.sheetOpen) {
            if ((mods & Qt.ControlModifier) && (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_S)) { win.saveDialog(); return true; }
            if (key === Qt.Key_Escape) { win.closeDialog(); return true; }
            return false;
        }
        if (win.dlg || ask.shown || win.sheetOpen) return false;
        var ctrl = (mods & Qt.ControlModifier) !== 0;
        var shift = (mods & Qt.ShiftModifier) !== 0;
        if (mods & Qt.AltModifier) return false;
        var day = win.selEvents();
        var cur = win.evCur >= 0 && win.evCur < day.length ? day[win.evCur] : null;
        switch (key) {
        case Qt.Key_Left:  win.moveSel(-1); return true;
        case Qt.Key_Right: win.moveSel(1); return true;
        case Qt.Key_Up:    win.moveSel(-7); return true;
        case Qt.Key_Down:  win.moveSel(7); return true;
        case Qt.Key_PageUp:   win.view === "month" || win.view === "year" ? win.moveSelMonths(shift ? -12 : -1) : win.shift(-1); return true;
        case Qt.Key_PageDown: win.view === "month" || win.view === "year" ? win.moveSelMonths(shift ? 12 : 1) : win.shift(1); return true;
        case Qt.Key_Home:
        case Qt.Key_T:
            if (ctrl) return false;
            win.evCur = -1; win.goToday(); return true;
        case Qt.Key_Tab:
            if (!day.length) return false;
            win.evCur = (win.evCur + 1) % day.length; return true;
        case Qt.Key_Backtab:
            if (!day.length) return false;
            win.evCur = (win.evCur + day.length - 1 + (win.evCur < 0 ? 1 : 0)) % day.length; return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (cur) win.openEdit(cur); else win.openNew();
            return true;
        case Qt.Key_N:
            if (ctrl || mods === 0) { win.openNew(); return true; }
            return false;
        case Qt.Key_Q: if (mods === 0) { win.openQuick(); return true; } return false;
        // 1-4 switch views like Calendar on macOS / Windows (Day, Week, Month, Year there; here Month, Week, Day,
        // Agenda in the order of the view switch), 5 = Year
        case Qt.Key_1: if (mods === 0 || mods === Qt.KeypadModifier) { win.view = "month"; return true; } return false;
        case Qt.Key_2: if (mods === 0 || mods === Qt.KeypadModifier) { win.view = "week"; return true; } return false;
        case Qt.Key_3: if (mods === 0 || mods === Qt.KeypadModifier) { win.view = "day"; return true; } return false;
        case Qt.Key_4: if (mods === 0 || mods === Qt.KeypadModifier) { win.view = "agenda"; return true; } return false;
        case Qt.Key_5: if (mods === 0 || mods === Qt.KeypadModifier) { win.view = "year"; return true; } return false;
        case Qt.Key_M: if (mods === 0) { win.view = "month"; return true; } return false;
        case Qt.Key_W: if (mods === 0) { win.view = "week"; return true; } return false;
        case Qt.Key_D:
            if (ctrl && cur) { win.duplicateEvent(cur); return true; }
            if (mods === 0) { win.view = "day"; return true; } return false;
        case Qt.Key_A: if (mods === 0) { win.view = "agenda"; return true; } return false;
        case Qt.Key_Y: if (mods === 0) { win.view = "year"; return true; } return false;
        case Qt.Key_Z: if (ctrl && win.undoData) { win.performUndo(); return true; } return false;
        // focusField(): the TEXT input inside the field; focusing the field's frame showed the ring but the typing
        // fell through to the window's keys ("lunch" switched to Day view and opened a new event, fence 12-05)
        case Qt.Key_F: if (ctrl) { searchField.focusField(); return true; } return false;
        case Qt.Key_Slash: searchField.focusField(); return true;
        case Qt.Key_Question: win.keysSheet = true; return true;
        case Qt.Key_P: if (ctrl) { win.printView(); return true; } return false;
        case Qt.Key_E: if (ctrl) { win.openExport("visible", "", ""); return true; } return false;
        case Qt.Key_I: if (ctrl) { win.openImport(""); return true; } return false;
        case Qt.Key_Delete:
        case Qt.Key_Backspace:
            if (cur) { win.askRemove(cur, false); return true; }
            if (day.length === 1) { win.askRemove(day[0], false); return true; }
            return false;
        case Qt.Key_Menu:
            if (cur) win.openEventMenu(cur);
            else win.openDayMenu(win.selYear, win.selMonth, win.selDay);
            return true;
        }
        return false;
    }

    // ══ QUICK ADD — one line of plain words ══════════════════════════════
    // "Lunch with Sam tomorrow 12:30-1:30pm @Cafe Luna #work": the helper reads it (calendar-io parse_quick)
    // and the field says what it understood before anything is stored.
    property string quickText: ""
    property string quickPreview: ""
    property bool quickOk: false
    property bool quickOpen: false
    Timer { id: quickDebounce; interval: 180; onTriggered: win.previewQuick() }
    function setQuick(t) {
        win.quickText = t;
        if (!String(t).trim().length) { win.quickPreview = ""; win.quickOk = false; return; }
        quickDebounce.restart();
    }
    function previewQuick() {
        var t = win.quickText.trim(), mine = t;
        if (!t.length) return;
        win.job(["quick", t, win.selIso, "", JSON.stringify({ ap: win.use12h })], function (j) {
            if (win.quickText.trim() !== mine) return;
            win.quickOk = !!(j && j.ok);
            win.quickPreview = j && j.ok ? j.summary : (j && j.error) || qsTr("The calendar helper did not answer.");
        });
    }
    function commitQuick() {
        var t = win.quickText.trim();
        if (!t.length) return;
        var extra = { calendar: win.newEventCalendar(), ap: win.use12h };
        if (win.prefs.defaultAlert >= 0) extra.alerts = [win.prefs.defaultAlert];
        win.job(["quick", t, win.selIso, "save", JSON.stringify(extra)], function (j) {
            if (j && j.ok) {
                win.offerUndo(qsTr("Added: %1").arg(j.summary || j.title), { agenda: j.undo });
                win.quickText = ""; win.quickPreview = ""; win.quickOk = false;
                draftField.text = "";
                win.quickOpen = false;
                if (j.due) win.pickIso(String(j.due).substring(0, 10));
                win.refresh();
                win.syncAlerts();
            } else { win.quickOk = false; win.quickPreview = win.whyNot(j, qsTr("It may not be in your calendar.")); if (!j) win.refresh(); }
        });
    }
    function openQuick() { win.quickText = ""; win.quickPreview = ""; win.quickOpen = true; }
    function addDraft() { win.commitQuick(); }

    // Ask first (fix-apps). A repeating event asks which part to remove.
    function askRemove(ev, fromDialog) {
        if (!ev || !ev.id || ev.source === "holiday") return;
        if (ev.readOnly) { win.openEdit(ev); return; }
        var title = String(ev.title || qsTr("this item"));
        var spec = { detail: title + (ev.iso ? "  ·  " + ev.iso : ""), cancelLabel: qsTr("Keep it") };
        var rep = ev.repeat && ev.repeat !== "none";
        if (ev.source === "reminders") {
            spec.title = qsTr("Delete this reminder?");
            spec.body = rep ? qsTr("It repeats. Deleting removes every repeat of it.") : qsTr("It is removed from your list. You can undo it for a few seconds.");
            spec.choices = [{ id: "all", label: qsTr("Delete"), danger: true }];
        } else if (rep) {
            spec.title = qsTr("Delete a repeating event");
            spec.body = qsTr("This event repeats. Which ones do you want to delete?");
            spec.choices = [{ id: "one", label: qsTr("This event"), danger: true },
                            { id: "following", label: qsTr("This and following"), danger: true },
                            { id: "all", label: qsTr("All events"), danger: true }];
        } else {
            spec.title = qsTr("Delete this event?");
            spec.body = qsTr("It is removed from your calendar. You can undo it for a few seconds.");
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
        if (ev.source === "reminders") {
            var before = win.remCopy(ev.id);
            Reminders.remove(ev.id);
            if (before) win.offerUndo(qsTr("Reminder deleted"), { reminder: before });
            win.refresh();
            return;
        }
        win.job(["delete", ev.id, mode, String(ev.occ || ev.iso || "")], function (j) {
            if (j && j.ok) {
                win.offerUndo(mode === "one" ? qsTr("Deleted this day of “%1”").arg(ev.title) : qsTr("Deleted “%1”").arg(ev.title), { agenda: j.undo });
                var gone = j.removed_ids || [];
                for (var i = 0; i < gone.length; i++) Reminders.removeByRef(gone[i]);   // its alerts go with it
            } else win.tell(qsTr("Could not delete"), ((j && j.error) || qsTr("The calendar helper did not answer.")) + " " + qsTr("The event is still on your calendar."), null);
            win.refresh();
            win.syncAlerts();
        });
    }

    // ══ UNDO — the last change, for a few seconds (and Ctrl+Z) ═══════════
    property var undoData: null
    property string undoText: ""
    Timer { id: undoTimer; interval: 9000; onTriggered: { win.undoData = null; win.undoText = ""; } }
    function remCopy(id) {
        var it = Reminders.get(id);
        if (!it) return null;
        var o = {}; for (var k in it) o[k] = it[k];
        return o;
    }
    function offerUndo(text, data) {
        if (!data || (data.agenda && !(data.agenda.put || []).length && !(data.agenda.drop || []).length)) return;
        win.undoText = text; win.undoData = data; undoTimer.restart();
    }
    function performUndo() {
        var d = win.undoData, what = win.undoText;
        if (!d) return;
        win.undoData = null; win.undoText = ""; undoTimer.stop();
        if (d.agenda) {
            win.job(["restore", JSON.stringify(d.agenda)], function (j) {
                if (!j || !j.ok) {
                    win.tell(qsTr("Could not undo"), win.whyNot(j, qsTr("The change is still there.")), null);
                    if (!win.undoData) win.offerUndo(what, d);          // it can be tried again
                }
                win.refresh(); win.syncAlerts();
            });
        } else if (d.reminder) {
            var r = d.reminder;
            if (Reminders.get(r.id)) Reminders.update(r.id, { ts: r.ts, text: r.text, recur: r.recur, done: r.done, days: r.days });
            else Reminders.add(r.ts, r.text, r.kind, r.recur, { id: r.id, days: r.days, sound: r.sound, ref: r.ref, done: r.done });
            win.refresh();
        } else if (d.reminderDrop) {
            Reminders.remove(d.reminderDrop);
            win.refresh();
        }
    }

    // ══ ALERTS — kept exact in the shell's one reminder store ═════════════
    // The helper plans every alert (calendar-io alert_plan): a rule the store can repeat by itself stays ONE
    // repeating alert; anything else ("every 2 weeks", skipped days, an end date, a count, another zone) keeps
    // ONE one-off alert armed for the next time and is moved on after it fires. Existing alerts are matched by
    // the event they belong to (`ref`), so an alert that is already right is never rewritten.
    // The work is CalSync's (a headless singleton): it goes on while this window does not exist (AppSlot builds the
    // window only while it is open). While the window is open the plan is also re-checked every 15 min.
    Timer { interval: 900000; repeat: true; running: win.visible; onTriggered: win.syncAlerts() }
    function syncAlerts() { CalSync.syncAlerts(); }
    readonly property int alertChanges: CalSync.alertChanges
    // A plain message the person must see (a failed save, a damaged file).
    property var tells: []                   // a message that came while a question was open waits for its answer
    function tell(title, body, onOk) {
        if (ask.shown) { win.tells = win.tells.concat([[title, body, onOk]]); return; }
        ask.show({ title: title, body: body, choices: onOk ? [{ id: "ok", label: qsTr("Got it") }] : [],
                   defaultId: onOk ? "ok" : "", cancelLabel: onOk ? qsTr("Remind me later") : qsTr("OK") },
                 function (id) { if (id === "ok" && onOk) onOk(); });
    }
    function tellNext() {
        if (ask.shown || win.tells.length === 0) return;
        var t = win.tells[0];
        win.tells = win.tells.slice(1);
        win.tell(t[0], t[1], t[2]);
    }
    // why a change was not made: the helper's own words, or that it said nothing and what that means here
    function whyNot(j, still) { return (j && j.error) || qsTr("The calendar helper did not answer.") + " " + still; }
    // a change made in passing (a calendar shown, a preference): what is on screen goes back to what is stored, and it is said
    function notSaved(j) { win.tell(qsTr("Could not save"), win.whyNot(j, qsTr("Nothing was changed.")), null); }
    property string noticed: ""
    function showNotices(list) {
        if (!list || !list.length || ask.shown) return;
        var paths = [], txt = [];
        for (var i = 0; i < list.length; i++) { paths.push(list[i].file); txt.push(list[i].text); }
        if (win.noticed === paths.join("\n")) return;       // said already since the window was opened: not again at every read
        win.noticed = paths.join("\n");
        var closed = paths.filter(function (p) { return p.indexOf(".unreadable-") >= 0; }).length;
        win.tell(closed === 0 ? qsTr("A saved file was damaged") : closed === paths.length ? qsTr("A saved file could not be read")
                 : qsTr("Some saved files were damaged or could not be read"), txt.join("\n\n"), function () {
            win.job(["ack-notices"].concat(paths), null);
        });
    }

    // ── dialog close rules: Esc/scrim/Cancel close the DIALOG, and ask first
    // when there are unsaved edits (never the whole window).
    property string edSnap: ""
    property int jobsOn: 0
    readonly property bool unsavedWork: (win.dlg && win.snapEd() !== win.edSnap) || win.jobsOn > 0   // AppSlot: an event being written, a save on its way
    function snapEd() {
        return JSON.stringify([win.edSource, win.edTitle, win.edLocation, win.edNotes, win.edInvitees, win.edY, win.edM, win.edD,
                               win.edEY, win.edEMo, win.edED, win.edAllDay, win.edSH, win.edSM, win.edEH, win.edEM,
                               win.edCat, win.edCal, win.edRepeat, win.edAlerts, win.edInterval, win.edWeekdays,
                               win.edMonthNth, win.edEnds, win.edUntil, win.edCount, win.edTz, win.edDone]);
    }
    function ruleSnap() {
        return JSON.stringify([win.edRepeat, win.edInterval, win.edWeekdays, win.edMonthNth, win.edEnds, win.edUntil, win.edCount]);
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
            win.edSaving = false;
            win.edSnap = win.snapEd();
            win.edRuleSnap = win.ruleSnap();
            editor.forceActiveFocus();
        } else Qt.callLater(win.takeKeys);
    }

    // ── the editor's state, and the small rules it keeps ───────────────
    function edDate0() { return new Date(win.edY, win.edM, win.edD); }
    function edDate1() { return new Date(win.edEY, win.edEMo, win.edED); }
    function dayDiff(a, b) { return Math.round((new Date(b.getFullYear(), b.getMonth(), b.getDate()) - new Date(a.getFullYear(), a.getMonth(), a.getDate())) / 86400000); }
    function setEndFromDate(d) { win.edEY = d.getFullYear(); win.edEMo = d.getMonth(); win.edED = d.getDate(); }
    function edStartMs() { return new Date(win.edY, win.edM, win.edD, win.edAllDay ? 0 : win.edSH, win.edAllDay ? 0 : win.edSM).getTime(); }
    function edEndMs() { return new Date(win.edEY, win.edEMo, win.edED, win.edAllDay ? 0 : win.edEH, win.edAllDay ? 0 : win.edEM).getTime(); }
    // moving the start moves the end with it (the length stays), like every real calendar
    function setStartDate(y, m, d) {
        var span = win.dayDiff(win.edDate0(), win.edDate1());
        win.edY = y; win.edM = m; win.edD = d;
        win.setEndFromDate(new Date(y, m, d + Math.max(0, span)));
        if (win.edMonthNth !== 0) win.edMonthNth = win.nthOfStart();
        if (win.edRepeat === "weekly" && win.edWeekdays.length === 1) win.edWeekdays = [(new Date(y, m, d).getDay() + 6) % 7];
    }
    function setEndDate(y, m, d) {
        var e = new Date(y, m, d);
        if (e < win.edDate0()) { win.setStartDate(y, m, d); return; }
        win.setEndFromDate(e);
    }
    function setStartTime(h, m) {
        var len = win.edEndMs() - win.edStartMs();
        win.edSH = h; win.edSM = m;
        var e = new Date(win.edStartMs() + Math.max(15 * 60000, len));
        win.setEndFromDate(e); win.edEH = e.getHours(); win.edEM = e.getMinutes();
    }
    function setEndTime(h, m) {
        win.edEH = h; win.edEM = m;
        // an end before the start on a one-day event means "the next morning" (22:00 – 01:00)
        if (win.edEndMs() <= win.edStartMs() && win.dayDiff(win.edDate0(), win.edDate1()) === 0)
            win.setEndFromDate(new Date(win.edY, win.edM, win.edD + 1));
    }
    function edSpanBad() { return !win.edAllDay && win.edSource === "event" && win.edEndMs() <= win.edStartMs(); }
    function edSpanText() {
        if (win.edSource !== "event") return "";
        if (win.edSpanBad()) return qsTr("ends before it starts");
        var days = win.dayDiff(win.edDate0(), win.edDate1());
        if (win.edAllDay) return days === 0 ? qsTr("one day") : qsTr("%1 days").arg(days + 1);
        var min = Math.round((win.edEndMs() - win.edStartMs()) / 60000);
        var h = Math.floor(min / 60), mi = min % 60;
        if (min >= 1440) return qsTr("%1 days %2 h").arg(Math.floor(min / 1440)).arg(Math.floor((min % 1440) / 60));
        return (h ? h + " h" : "") + (h && mi ? " " : "") + (mi ? mi + " min" : "");
    }
    function setRepeat(v) {
        win.edRepeat = v;
        if (v === "weekly" && !win.edWeekdays.length) win.edWeekdays = [(win.edDate0().getDay() + 6) % 7];
        if (v !== "monthly") win.edMonthNth = 0;
    }
    function weekdayOn(d) { return win.edWeekdays.indexOf(d) >= 0; }
    function toggleWeekday(d) {
        var w = win.edWeekdays.slice(), i = w.indexOf(d);
        if (i >= 0) { if (w.length > 1) w.splice(i, 1); } else w.push(d);
        w.sort(); win.edWeekdays = w;
    }
    function nthOfStart() {
        var d = win.edDate0(), last = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 7).getMonth() !== d.getMonth();
        return last ? -1 : Math.min(4, Math.floor((d.getDate() - 1) / 7) + 1);
    }
    function nthLabel(n) {
        var w = Qt.formatDate(win.edDate0(), "dddd");
        return ({ 1: qsTr("first %1"), 2: qsTr("second %1"), 3: qsTr("third %1"), 4: qsTr("fourth %1"), "-1": qsTr("last %1") })[n].arg(w);
    }
    function unitWord(rep, n) {
        var one = { daily: qsTr("day"), weekly: qsTr("week"), monthly: qsTr("month"), yearly: qsTr("year") }[rep] || "";
        var many = { daily: qsTr("days"), weekly: qsTr("weeks"), monthly: qsTr("months"), yearly: qsTr("years") }[rep] || "";
        return n === 1 ? one : many;
    }
    function setEnds(v) {
        win.edEnds = v;
        if (v === "until" && !win.edUntil.length) {
            var d = win.edDate0(), u = new Date(d.getFullYear(), d.getMonth() + 3, d.getDate());
            win.edUntil = win.iso(u.getFullYear(), u.getMonth(), u.getDate());
        }
    }
    function untilDate() {
        var p = String(win.edUntil || "").split("-");
        if (p.length === 3) return new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10));
        var d = win.edDate0();
        return new Date(d.getFullYear(), d.getMonth() + 3, d.getDate());
    }
    readonly property var dayShort: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    // the rule in words (the helper says the same thing for stored events: calendar-io rule_text)
    function edRuleText() {
        var r = win.edRepeat, n = win.edInterval;
        if (r === "none") return "";
        var t = n === 1 ? ({ daily: qsTr("Daily"), weekly: qsTr("Weekly"), monthly: qsTr("Monthly"), yearly: qsTr("Yearly") })[r]
                        : qsTr("Every %1 %2").arg(n).arg(win.unitWord(r, n));
        if (r === "weekly") {
            var w = win.edWeekdays;
            if (JSON.stringify(w) === "[0,1,2,3,4]") t = n === 1 ? qsTr("Every weekday") : t + qsTr(" on weekdays");
            else if (JSON.stringify(w) === "[5,6]") t += qsTr(" on weekends");
            else if (w.length) t += qsTr(" on ") + w.map(function (x) { return win.dayShort[x]; }).join(", ");
        } else if (r === "monthly") {
            t += win.edMonthNth !== 0 ? qsTr(" on the %1").arg(win.nthLabel(win.edMonthNth)) : qsTr(" on day %1").arg(win.edD);
        } else if (r === "yearly") t += qsTr(" on %1").arg(Qt.formatDate(win.edDate0(), "d MMM"));
        if (win.edEnds === "count") t += win.edCount === 1 ? qsTr(", once") : qsTr(", %1 times").arg(win.edCount);
        else if (win.edEnds === "until") t += qsTr(", until %1").arg(Qt.formatDate(win.untilDate(), "d MMM yyyy"));
        return t;
    }
    function edOccLabel() {
        var p = String(win.edOccIso || "").split("-");
        return p.length === 3 ? qsTr("repeating, opened on %1").arg(Qt.formatDate(new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10)), "ddd d MMM")) : "";
    }
    // ── time zones ──
    readonly property var zones: ["UTC", "America/Los_Angeles", "America/Denver", "America/Phoenix", "America/Chicago",
        "America/New_York", "America/Toronto", "America/Mexico_City", "America/Sao_Paulo", "America/Anchorage",
        "Pacific/Honolulu", "Europe/London", "Europe/Dublin", "Europe/Paris", "Europe/Berlin", "Europe/Madrid",
        "Europe/Rome", "Europe/Athens", "Europe/Moscow", "Africa/Cairo", "Africa/Johannesburg", "Asia/Dubai",
        "Asia/Kolkata", "Asia/Bangkok", "Asia/Singapore", "Asia/Shanghai", "Asia/Tokyo", "Asia/Seoul",
        "Australia/Perth", "Australia/Sydney", "Pacific/Auckland"]
    function tzCity(z) { return String(z || "").split("/").pop().replace(/_/g, " "); }
    // ── invitees: stored on the event as [{name, email}], written in the editor as one line ──
    function inviteesText(list) {
        var o = [];
        for (var i = 0; i < (list || []).length; i++) {
            var w = list[i];
            o.push(w.email ? (w.name ? w.name + " <" + w.email + ">" : w.email) : w.name);
        }
        return o.join(", ");
    }
    function inviteeNames(list) {
        var o = [];
        for (var i = 0; i < (list || []).length; i++) o.push(list[i].name || list[i].email);
        return o;
    }
    // the chips under the field: what the helper will keep (same split as its norm_invitees)
    function inviteesParsed(text) {
        var parts = String(text || "").split(/[;,\n]+/), out = [];
        for (var i = 0; i < parts.length; i++) {
            var t = parts[i].trim();
            if (!t.length) continue;
            var m = t.match(/^(.*?)\s*<\s*([^<>\s]+@[^<>\s]+)\s*>$/);
            if (m) out.push({ label: m[1].replace(/^"|"$/g, "") || m[2], mail: true });
            else out.push({ label: t, mail: /^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(t) });
        }
        return out;
    }
    // the zoned event's time on THIS machine, asked of the helper once the fields settle
    readonly property string edTzKey: win.edTz + "|" + win.edAllDay + "|" + win.edY + "-" + win.edM + "-" + win.edD + "|" + win.edSH + ":" + win.edSM + "|" + win.edEH + ":" + win.edEM
    onEdTzKeyChanged: tzConvT.restart()
    Timer {
        id: tzConvT
        interval: 220
        onTriggered: {
            if (!win.dlg || win.edTz === "" || win.edAllDay) { win.edTzNote = ""; return; }
            win.job(["tzconv", win.edTz, win.iso(win.edY, win.edM, win.edD), win.hm(win.edSH, win.edSM), win.hm(win.edEH, win.edEM)], function (j) {
                if (!j || !j.ok) { win.edTzNote = ""; return; }
                var p = win.isoParts(j.date), d = new Date(p[0], p[1], p[2]);
                win.edTzNote = qsTr("= %1 your time (%2)  ·  %3").arg(j.start + (j.end ? " – " + j.end : "")).arg(j.abbrHere || win.zone.abbr).arg(Qt.formatDate(d, "ddd d MMM"));
            });
        }
    }
    function tzLabel(z) { return z && z !== win.zone.name ? win.tzCity(z) + qsTr(" time") : qsTr("Local time"); }
    function openTzMenu() {
        var rows = [{ label: qsTr("Local time (%1)").arg(win.tzCity(win.zone.name) || qsTr("this machine")), icon: "home",
                      action: function () { win.edTz = ""; } }, { separator: true }];
        for (var i = 0; i < win.zones.length; i++) {
            if (win.zones[i] === win.zone.name) continue;
            rows.push({ label: win.tzCity(win.zones[i]) + "  ·  " + win.zones[i].split("/")[0], icon: "globe",
                        action: (function (z) { return function () { win.edTz = z; }; })(win.zones[i]) });
        }
        rows.push({ separator: true });
        rows.push({ label: qsTr("All zones…"), icon: "search", action: function () { zoneSheet.open(); } });
        Menu.openAtPointer(rows, null, qsTr("Time zone"), 0, 0);
    }
    // ── alerts ──
    readonly property var alertChoices: [0, 5, 10, 15, 30, 60, 120, 1440, 2880, 10080]
    function alertLabel(min) {
        if (min === 0) return qsTr("At the time");
        if (min % 10080 === 0) return min === 10080 ? qsTr("1 week before") : qsTr("%1 weeks before").arg(min / 10080);
        if (min % 1440 === 0) return min === 1440 ? qsTr("1 day before") : qsTr("%1 days before").arg(min / 1440);
        if (min % 60 === 0) return min === 60 ? qsTr("1 hour before") : qsTr("%1 hours before").arg(min / 60);
        return qsTr("%1 min before").arg(min);
    }
    function removeAlert(i) { var a = win.edAlerts.slice(); a.splice(i, 1); win.edAlerts = a; }
    function addAlert(min) {
        if (win.edAlerts.indexOf(min) >= 0 || win.edAlerts.length >= 5) return;
        var a = win.edAlerts.slice(); a.push(min); a.sort(function (x, y) { return x - y; }); win.edAlerts = a;
    }
    function openAlertMenu() {
        var rows = [];
        for (var i = 0; i < win.alertChoices.length; i++) {
            var m = win.alertChoices[i];
            if (win.edAlerts.indexOf(m) >= 0) continue;
            rows.push({ label: win.alertLabel(m), icon: "bell", action: (function (x) { return function () { win.addAlert(x); }; })(m) });
        }
        Menu.openAtPointer(rows, null, qsTr("Alert"), 0, 0);
    }

    // ── open the editor ──
    function blankEditor() {
        win.edId = ""; win.edSource = "event";
        win.edTitle = ""; win.edLocation = ""; win.edNotes = ""; win.edInvitees = "";
        win.edAllDay = false; win.edCat = "General"; win.edRepeat = "none";
        win.edInterval = 1; win.edWeekdays = []; win.edMonthNth = 0; win.edEnds = "never"; win.edUntil = ""; win.edCount = 10;
        win.edTz = ""; win.edDone = false; win.edError = "";
        win.edOccIso = ""; win.edOccRepeat = "none";
        var da = win.prefs.defaultAlert === undefined ? -1 : win.prefs.defaultAlert;
        win.edAlerts = da >= 0 ? [da] : [];
        win.edRemind = da;
        win.edCal = win.newEventCalendar();
    }
    function openNew() {
        win.blankEditor();
        win.edTitle = win.draft.trim();
        win.edY = win.selYear; win.edM = win.selMonth; win.edD = win.selDay;
        var n = new Date();
        win.edSH = Math.min(23, n.getHours() + 1); win.edSM = 0;
        var e = new Date(win.edY, win.edM, win.edD, win.edSH, win.edSM + (win.prefs.defaultLen || 60));
        win.setEndFromDate(e); win.edEH = e.getHours(); win.edEM = e.getMinutes();
        win.dlg = true;
    }
    function openNewAllDay(y, m, d) {
        win.pickDay(y, m, d);
        win.openNew();
        win.edAllDay = true;
        win.edSnap = win.snapEd();
    }
    // a new event opened with a time already chosen (a double-click or a drag on the time grid)
    function openNewAt(iso, startMin, endMin) {
        win.pickIso(iso);
        win.openNew();
        win.edAllDay = false;
        win.edSH = Math.floor(startMin / 60) % 24; win.edSM = startMin % 60;
        var e = new Date(win.edY, win.edM, win.edD, 0, Math.min(1440, endMin > startMin ? endMin : startMin + (win.prefs.defaultLen || 60)));
        win.setEndFromDate(e); win.edEH = e.getHours(); win.edEM = e.getMinutes();
        win.edSnap = win.snapEd();
    }
    function isoParts(iso) {
        var p = String(iso || "").split("-");
        return p.length === 3 ? [parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10)] : null;
    }
    // an event of a subscribed calendar is shown, never edited: its details, and a way to keep a copy of your own
    function showReadOnly(ev) {
        var when = ev.allDay ? win.longDay(ev.iso) : (win.longDay(ev.iso) + "  ·  " + ev.start + (ev.endTime ? " – " + ev.endTime : ""));
        var lines = [when];
        if (ev.location) lines.push(ev.location);
        if (ev.ruleText && ev.repeat && ev.repeat !== "none") lines.push(ev.ruleText);
        if (ev.invitees && ev.invitees.length) lines.push(qsTr("With: %1").arg(win.inviteeNames(ev.invitees).join(", ")));
        if (ev.notes) lines.push("", ev.notes);
        lines.push("", qsTr("On the subscribed calendar “%1”. Subscribed calendars are read-only; choose Duplicate to keep a copy of your own.").arg(ev.calName || ""));
        win.tell(String(ev.title || qsTr("Event")), lines.join("\n"), null);
    }
    function longDay(iso) {
        var p = win.isoParts(iso);
        if (!p) return String(iso || "");
        return new Date(p[0], p[1], p[2]).toLocaleDateString(Qt.locale(), "dddd d MMMM yyyy");
    }
    function openEdit(ev, asCopy) {
        if (!ev || ev.source === "holiday") return;
        if (ev.readOnly && asCopy !== true) { win.showReadOnly(ev); return; }
        win.blankEditor();
        win.edOccIso = String(ev.occ || ev.iso || "");
        win.edOccRepeat = ev.repeat || "none";
        win.edId = ev.id;
        win.edTitle = ev.title;
        if (ev.source === "reminders") {
            var r = new Date(ev.ts);
            win.edSource = "reminder";
            win.edY = r.getFullYear(); win.edM = r.getMonth(); win.edD = r.getDate();
            win.edSH = r.getHours(); win.edSM = r.getMinutes();
            win.setEndFromDate(r); win.edEH = win.edSH; win.edEM = win.edSM;
            win.edRepeat = ev.repeat || "none"; win.edAlerts = [];
            win.edDone = !!ev.done;
        } else {
            // the editor shows THIS occurrence (its day in the event's own zone, its own times); saving a
            // series then asks whether the change is for this day, this and the following, or all
            var d0 = win.isoParts(ev.occ || ev.iso) || win.isoParts(ev.baseDate);
            win.edY = d0[0]; win.edM = d0[1]; win.edD = d0[2];
            win.edAllDay = !!ev.allDay;
            var st = String(ev.baseStart || ev.start || "09:00").split(":");
            win.edSH = parseInt(st[0], 10) || 0; win.edSM = parseInt(st[1], 10) || 0;
            var off = ev.endOffset || 0;
            win.setEndFromDate(new Date(d0[0], d0[1], d0[2] + off));
            var en = String(ev.baseEnd || ev.endTime || "").split(":");
            if (en.length === 2 && !ev.allDay) { win.edEH = parseInt(en[0], 10); win.edEM = parseInt(en[1], 10); }
            else { var e = new Date(win.edStartMs() + (win.prefs.defaultLen || 60) * 60000); if (!ev.allDay) win.setEndFromDate(e); win.edEH = e.getHours(); win.edEM = e.getMinutes(); }
            win.edCat = ev.category || "General";
            win.edCal = (ev.readOnly) ? "my" : (ev.calendar || "my");
            win.edRepeat = ev.repeat || "none";
            win.edInterval = ev.interval || 1;
            win.edWeekdays = (ev.weekdays && ev.weekdays.length) ? ev.weekdays.slice() : (win.edRepeat === "weekly" ? [(new Date(d0[0], d0[1], d0[2]).getDay() + 6) % 7] : []);
            win.edMonthNth = ev.monthNth || 0;
            win.edEnds = ev.count ? "count" : (ev.until ? "until" : "never");
            win.edCount = ev.count || 10;
            win.edUntil = ev.until || "";
            win.edAlerts = (ev.alerts && ev.alerts.length) ? ev.alerts.slice() : (ev.remind >= 0 ? [ev.remind] : []);
            win.edTz = ev.tz || "";
            win.edLocation = ev.location || ""; win.edNotes = ev.notes || "";
            win.edInvitees = win.inviteesText(ev.invitees);
        }
        win.dlg = true;
    }
    function shiftEd(days, months) {
        var d = new Date(win.edY, win.edM + months, win.edD + days);
        win.setStartDate(d.getFullYear(), d.getMonth(), d.getDate());
    }
    // the payload the helper's `save` takes, from the editor
    function edPayload() {
        var p = {
            title: win.edTitle.trim(), date: win.iso(win.edY, win.edM, win.edD), allDay: win.edAllDay,
            endDate: win.iso(win.edEY, win.edEMo, win.edED),
            start: win.hm(win.edSH, win.edSM), end: win.edAllDay ? "" : win.hm(win.edEH, win.edEM),
            category: win.edCat, calendar: win.edCal, repeat: win.edRepeat, alerts: win.edAlerts,
            interval: win.edInterval, weekdays: win.edRepeat === "weekly" ? win.edWeekdays : [],
            monthNth: win.edRepeat === "monthly" ? win.edMonthNth : 0,
            count: win.edEnds === "count" ? win.edCount : 0, until: win.edEnds === "until" ? win.edUntil : "",
            tz: win.edAllDay ? "" : win.edTz, location: win.edLocation, notes: win.edNotes,
            invitees: win.edInvitees
        };
        if (win.edId.length) p.id = win.edId;
        return p;
    }
    // one save at a time: Enter in the title AND Ctrl+Enter, or a double-click on Save, made the same event twice
    property bool edSaving: false
    function saveDialog() {
        if (win.edSaving) return;
        var t = win.edTitle.trim();
        if (!t.length) { win.edError = qsTr("Give it a title."); return; }
        if (win.edSource === "reminder") {
            var ts = new Date(win.edY, win.edM, win.edD, win.edSH, win.edSM, 0, 0).getTime();
            if (win.edId.length) {
                var before = win.remCopy(win.edId);
                Reminders.update(win.edId, { text: t, ts: ts, recur: win.edRepeat, done: win.edDone });
                if (before) win.offerUndo(qsTr("Reminder changed"), { reminder: before });
            } else {
                var it = Reminders.add(ts, t, "reminder", win.edRepeat);
                if (it) win.offerUndo(qsTr("Reminder added"), { reminderDrop: it.id });
            }
            win.dlg = false;
            win.refresh();
            return;
        }
        if (win.edSpanBad()) { win.edError = qsTr("The end is before the start."); return; }
        var p = win.edPayload();
        if (win.edId.length && win.edOccRepeat !== "none" && win.edOccIso.length) {
            // a series: which part does the change apply to?
            var ruleChanged = win.ruleSnap() !== win.edRuleSnap;
            win.askScope(qsTr("Save a repeating event"), ruleChanged, function (scope) {
                p.scope = scope; p.occ = win.edOccIso;
                win.commitSave(p, true);
            });
            return;
        }
        win.commitSave(p, true);
    }
    // the one save path: the editor, the drags, the quick add all come here
    function commitSave(p, fromDialog) {
        if (fromDialog) win.edSaving = true;
        win.job(["save", JSON.stringify(p)], function (j) {
            if (fromDialog) win.edSaving = false;
            if (j && j.ok) {
                if (fromDialog) win.dlg = false;
                win.offerUndo(p.id ? (p.scope === "one" ? qsTr("This day changed") : qsTr("Event saved")) : qsTr("Event added"), { agenda: j.undo });
                win.refresh();
                win.syncAlerts();
            } else if (fromDialog) { win.edError = win.whyNot(j, qsTr("Look whether the event is there before you save it again.")); if (!j) win.refresh(); }
            else { win.tell(qsTr("Could not save"), win.whyNot(j, qsTr("The event is as it was.")), null); win.refresh(); }
        });
    }
    // which occurrences a change to a series is for
    function askScope(title, ruleChanged, cb) {
        var choices = [];
        if (!ruleChanged) choices.push({ id: "one", label: qsTr("This event") });
        choices.push({ id: "following", label: qsTr("This and following") });
        choices.push({ id: "all", label: qsTr("All events") });
        ask.show({ title: title,
                   body: ruleChanged ? qsTr("You changed how it repeats, so it applies from this day on, or to the whole series.")
                                     : qsTr("This event repeats. Change only this one, this one and the ones after it, or all of them?"),
                   choices: choices, defaultId: ruleChanged ? "following" : "one", cancelLabel: qsTr("Cancel") },
                 function (id) { if (id !== "") cb(id); });
    }
    function deleteFromDialog() {
        win.askRemove({ id: win.edId, title: win.edTitle, iso: win.edOccIso, occ: win.edOccIso, repeat: win.edOccRepeat,
                        source: win.edSource === "reminder" ? "reminders" : "event" }, true);
    }
    function duplicateFromDialog() {
        win.edId = ""; win.edOccIso = ""; win.edOccRepeat = "none";
        win.edTitle = win.edTitle + qsTr(" (copy)");
        win.edSnap = "";
    }
    // After the helper stores the event: (re)build its alerts in the Reminders store. (Kept for the old
    // callers; every save now runs the full alert sync, which also handles rules the store cannot repeat.)
    function syncAlert(j) { win.syncAlerts(); }
    function importIcs(path) {
        var p = String(path || "").trim();
        if (!p.length) return;
        win.job(["import-ics", p], function (j) {
            win.importMsg = j && j.ok ? qsTr("Imported %1, skipped %2").arg(j.added).arg(j.skipped) : win.whyNot(j, qsTr("Look which events are there before you import it again."));
            if (!j || !j.ok) win.tell(qsTr("Could not import"), win.importMsg, null);
            win.refresh();
        });
    }

    // ══ THE HELPER, ONE CALL AT A TIME ═══════════════════════════════════
    // job(["cal-save", json], function (reply) { ... })  runs calendar-io.py and hands back its JSON
    // (null when it said nothing parseable, was not there, or did not answer in time: every job ends, T-0276).
    // One short-lived HelperAsk per call, so two calls never share a result and nothing has to be declared per command.
    property int patience: 30000             // the helper itself waits up to 10 s for a file another program is writing
    property int patienceNet: 150000         // and longer when a server has to answer
    function job(args, cb) {
        var verb = String(args[0]), net = verb === "sub-add" || verb === "sub-set" || verb === "sub-refresh"
            || (["save", "delete", "restore", "quick", "import-ics", "cal-delete"].indexOf(verb) >= 0
                && win.calendars.some(function (c) { return !!c.sub && !!c.sub.account && !!c.sub.writable; }));
        win.jobsOn++;
        (jobC.createObject(win, { limit: net ? win.patienceNet : win.patience }) as HelperAsk).put(["python3", win.io()].concat(args), cb || null);
    }
    function home() { return Quickshell.env("HOME") || ""; }

    // ══ CALENDARS ═════════════════════════════════════════════════════════
    property bool calSheet: false
    property string calEditId: ""            // "" = a new calendar
    property string calName: ""
    property string calSlot: "azure"
    property string calError: ""
    property int calEditCount: 0
    property bool calMuted: false
    function openCalEdit(id) {
        var c = id.length ? win.calOf(id) : null;
        if (c && c.sub) { win.openSub(id); return; }
        win.calEditId = c ? c.id : "";
        win.calName = c ? c.name : "";
        win.calEditCount = c && c.count ? c.count : 0;
        win.calMuted = c ? !!c.muted : false;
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
        var p = { name: nm, colour: win.calSlot, muted: win.calMuted };
        if (win.calEditId.length) p.id = win.calEditId;
        win.job(["cal-save", JSON.stringify(p)], function (j) {
            if (j && j.ok) { win.calSheet = false; win.refresh(); win.syncAlerts(); }
            else win.calError = (j && j.error) || qsTr("Could not save the calendar.");
        });
    }
    // which calendars are shown (id -> true/false; one that is not in `m` stays as it is), on screen only
    function drawShown(m) {
        win.calendars = win.calendars.map(function (c) { return m[c.id] === undefined ? c : Object.assign({}, c, { visible: m[c.id] }); });
        win.events = win.events.map(function (e) { return m[e.calendar] === undefined ? e : Object.assign({}, e, { calHidden: !m[e.calendar] }); });
    }
    function saveShown(m) {
        var was = {};
        win.calendars.forEach(function (c) { if (m[c.id] !== undefined) was[c.id] = c.visible; });
        win.drawShown(m);                    // at once; the helper's reply only confirms it
        win.job(["cal-show", JSON.stringify(m)], function (j) {
            if (!j || !j.ok) { win.drawShown(was); win.notSaved(j); }
            win.refresh();
        });
    }
    function setCalVisible(id, on) { var m = {}; m[id] = on; win.saveShown(m); }
    function showOnly(id) { var m = {}; win.calendars.forEach(function (c) { m[c.id] = c.id === id; }); win.saveShown(m); }
    function showAllCalendars() { var m = {}; win.calendars.forEach(function (c) { m[c.id] = true; }); win.saveShown(m); }
    function setMuted(id, on) {
        win.job(["cal-save", JSON.stringify({ id: id, muted: on })], function (j) {
            if (!j || !j.ok) win.notSaved(j);
            win.refresh(); win.syncAlerts();
        });
    }
    function askDeleteCalendar(id) {
        var c = win.calOf(id);
        if (!c || id === "my") return;
        var n = c.count;                     // null = not known: then it is asked as for a calendar that holds events
        ask.show({ title: qsTr("Delete the calendar “%1”?").arg(c.name),
                   body: n === 0 ? qsTr("It has no events.")
                       : n === null || n === undefined ? qsTr("How many events it holds could not be read. Keep them by moving them to My calendar, or delete them with it.")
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
                             win.syncAlerts();
                         } else win.tell(qsTr("Could not delete"), win.whyNot(j, qsTr("The calendar is still there.")), null);
                     });
                 });
    }
    // ══ SUBSCRIPTIONS ═════════════════════════════════════════════════════
    // A web calendar (webcal:// or https:// .ics: holidays, a team's fixtures, a shared calendar) kept current
    // on a timer. Its events show beside yours, read-only; offline, the last copy stays.
    property bool subSheet: false
    property string subEditId: ""
    property string subUrl: ""
    property string subName: ""
    property string subSlot: "azure"
    property int subInterval: 1440
    property string subErr: ""
    property bool subBusy: false
    property string subStatus: ""            // the last-update line of the subscription being edited
    property bool subStatusBad: false
    readonly property var subIntervals: [{ value: 15, label: qsTr("15 min") }, { value: 60, label: qsTr("Hourly") }, { value: 360, label: qsTr("6 hours") },
                                         { value: 720, label: qsTr("12 hours") }, { value: 1440, label: qsTr("Daily") },
                                         { value: 10080, label: qsTr("Weekly") }]
    function subWhen(iso) {
        var d = new Date(String(iso || ""));
        return isNaN(d.getTime()) ? "" : d.toLocaleString(Qt.locale(), ("d MMM, " + Prefs.timeFmt));
    }
    function subStatusOf(c) {
        var sb = c && c.sub ? c.sub : null;
        if (!sb) return "";
        var last = win.subWhen(sb.last);
        if (c.unread) return c.unread;
        if (sb.account && !sb.error)
            return (last ? qsTr("Synced %1").arg(last) : qsTr("Not synced yet")) + "  ·  " + (sb.writable ? qsTr("changes here go to the server") : qsTr("read-only on the server"));
        if (sb.error)
            return qsTr("Could not update: %1").arg(sb.error) + (last ? "  " + qsTr("Showing the copy from %1.").arg(last) : "");
        return last ? qsTr("Updated %1  ·  %2").arg(last).arg(sb.count === 1 ? qsTr("1 event") : qsTr("%1 events").arg(sb.count)) : qsTr("Not updated yet");
    }
    function openSub(id) {
        var c = id.length ? win.calOf(id) : null;
        if (c && !c.sub) c = null;
        win.subEditId = c ? c.id : "";
        win.subUrl = c && c.sub ? c.sub.url : "";
        win.subName = c ? c.name : "";
        win.subInterval = c && c.sub ? c.sub.interval : 1440;
        win.subErr = "";
        win.subBusy = false;
        win.subStatus = c ? win.subStatusOf(c) : "";
        win.subStatusBad = !!(c && c.sub && (c.sub.error || c.unread));
        var slot = c ? c.colour : "azure";
        if (!c) {
            for (var i = 0; i < win.slots.length; i++) {
                var used = false;
                for (var j = 0; j < win.calendars.length; j++) if (win.calendars[j].colour === win.slots[i]) used = true;
                if (!used) { slot = win.slots[i]; break; }
            }
        }
        win.subSlot = slot;
        win.subSheet = true;
    }
    function saveSub() {
        if (win.subBusy) return;
        var url = win.subUrl.trim();
        if (!win.subEditId.length && !url.length) { win.subErr = qsTr("Paste the calendar's web address."); return; }
        win.subBusy = true; win.subErr = "";
        var p = { name: win.subName.trim(), colour: win.subSlot, interval: win.subInterval };
        var op = "sub-add";
        if (win.subEditId.length) { op = "sub-set"; p.id = win.subEditId; if (url.length) p.url = url; if (!p.name.length) delete p.name; }
        else p.url = url;
        win.job([op, JSON.stringify(p)], function (j) {
            win.subBusy = false;
            if (j && j.ok) { win.subSheet = false; win.refresh(); }
            else win.subErr = win.whyNot(j, qsTr("Nothing was changed."));
        });
    }
    function refreshSub(id) {
        win.job(["sub-refresh", id], function (j) {
            win.refresh();
            var r = j && j.results && j.results.length ? j.results[0] : null;
            if (win.subSheet && r) {
                Qt.callLater(function () {
                    var c = win.calOf(win.subEditId);
                    win.subStatus = win.subStatusOf(c); win.subStatusBad = !!(c && c.sub && (c.sub.error || c.unread));
                });
            }
            if (!r) win.tell(qsTr("Could not update"), win.whyNot(j, qsTr("The last copy is still shown.")), null);
            else if (!r.ok) win.tell(qsTr("Could not update “%1”").arg(r.name), r.error + (r.kept ? "\n\n" + qsTr("The last copy is still shown.") : ""), null);
        });
    }
    function askUnsub(id) {
        var c = win.calOf(id);
        if (!c || !c.sub) return;
        var acct = !!c.sub.account;
        ask.show({ title: acct ? qsTr("Remove “%1” from this computer?").arg(c.name) : qsTr("Unsubscribe from “%1”?").arg(c.name),
                   body: acct ? qsTr("Its events stop showing here. Nothing is deleted on the server, and you can add it again from Settings › Online accounts.")
                              : qsTr("Its events leave this calendar. Your own events are not touched, and you can subscribe again with the same address."),
                   choices: [{ id: "go", label: acct ? qsTr("Remove") : qsTr("Unsubscribe"), danger: true }], cancelLabel: qsTr("Keep it") },
                 function (choice) {
                     if (choice !== "go") return;
                     win.job(["sub-remove", id], function (j) {
                         if (j && j.ok) { win.subSheet = false; win.refresh(); }
                         else win.tell(qsTr("Could not unsubscribe"), win.whyNot(j, qsTr("The calendar is still there.")), null);
                     });
                 });
    }
    // Subscribed and account calendars are refreshed when they are due, by CalSync (window open or not); an open window
    // also asks every 20 min, and shows what came in.
    Timer {
        interval: 20 * 60 * 1000; running: win.visible; repeat: true
        onTriggered: win.refreshDue()
    }
    function refreshDue() { CalSync.refreshDue(); }
    Connections {
        target: CalSync
        function onChanged() { if (win.visible) win.refresh(); }
    }

    function calendarMenu(id) {
        var c = win.calOf(id), rows = [];
        if (!c) return rows;
        rows.push({ label: c.visible ? qsTr("Hide") : qsTr("Show"), icon: "eye", action: function () { win.setCalVisible(id, !c.visible); } });
        rows.push({ label: qsTr("Show only this one"), icon: "layers", action: function () { win.showOnly(id); } });
        rows.push({ separator: true });
        if (c.sub) {
            rows.push({ label: qsTr("Refresh now"), icon: "refresh", action: function () { win.refreshSub(id); } });
            if (c.sub.account) {                      // a CalDAV account's calendar: synced both ways when the server allows
                rows.push({ label: c.muted ? qsTr("Turn alerts on") : qsTr("Mute alerts"), icon: "bell",
                            action: function () { win.setMuted(id, !c.muted); } });
                rows.push({ label: qsTr("Rename or recolour…"), icon: "pen", action: function () { win.openSub(id); } });
                rows.push({ label: qsTr("Export as .ics…"), icon: "share", action: function () { win.openExport("calendar", id, c.name); } });
                rows.push({ label: qsTr("Account settings…"), icon: "user", action: function () { Bus.openSettings("online"); } });
                rows.push({ separator: true });
                rows.push({ label: qsTr("Remove from this computer…"), icon: "trash", danger: true, confirm: false, why: "asks-itself",
                            action: function () { win.askUnsub(id); } });
                return rows;
            }
            rows.push({ label: qsTr("Subscription settings…"), icon: "pen", action: function () { win.openSub(id); } });
            rows.push({ label: qsTr("Export as .ics…"), icon: "share", action: function () { win.openExport("calendar", id, c.name); } });
            rows.push({ separator: true });
            rows.push({ label: qsTr("Unsubscribe…"), icon: "trash", danger: true, confirm: false, why: "asks-itself",
                        action: function () { win.askUnsub(id); } });
            return rows;
        }
        rows.push({ label: c.muted ? qsTr("Turn alerts on") : qsTr("Mute alerts"), icon: "bell",
                    action: function () { win.setMuted(id, !c.muted); } });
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
        var c = win.calOf(cid);
        win.job(["save", JSON.stringify({ id: ev.id, calendar: cid })], function (j) {
            if (j && j.ok) win.offerUndo(qsTr("Moved to %1").arg(c ? c.name : ""), { agenda: j.undo });
            else win.tell(qsTr("Could not move it"), win.whyNot(j, qsTr("The event is in the calendar it was in.")), null);
            win.refresh(); win.syncAlerts();
        });
    }
    // the quick-add line, opened in the full editor (to add what plain words cannot say)
    function quickToEditor() {
        var t = win.quickText.trim();
        win.job(["quick", t, win.selIso], function (j) {
            if (!j || !j.ok) { win.quickOk = false; win.quickPreview = (j && j.error) || qsTr("The calendar helper did not answer."); return; }
            var p = j.payload, d = win.isoParts(p.date);
            win.quickOpen = false;
            win.pickDay(d[0], d[1], d[2]);
            win.openNew();
            win.edTitle = p.title; win.edAllDay = !!p.allDay; win.edLocation = p.location || "";
            if (p.category) win.edCat = p.category;
            if (p.calendar) win.edCal = p.calendar;
            if (!p.allDay) {
                var s0 = p.start.split(":"), e0 = p.end.split(":");
                win.edSH = +s0[0]; win.edSM = +s0[1];
                var ed = win.isoParts(p.endDate || p.date);
                win.edEY = ed[0]; win.edEMo = ed[1]; win.edED = ed[2]; win.edEH = +e0[0]; win.edEM = +e0[1];
            } else if (p.endDate) { var ad = win.isoParts(p.endDate); win.edEY = ad[0]; win.edEMo = ad[1]; win.edED = ad[2]; }
            if (p.repeat && p.repeat !== "none") { win.edRepeat = p.repeat; win.edInterval = p.interval || 1; win.edWeekdays = p.weekdays || [(new Date(d[0], d[1], d[2]).getDay() + 6) % 7]; }
            win.quickText = ""; win.quickPreview = "";
        });
    }
    function toggleCategory(cat) {
        var o = {}; for (var k in win.catOff) o[k] = win.catOff[k];
        if (o[cat]) delete o[cat]; else o[cat] = true;
        win.catOff = o;
    }
    function catsAllOn() { for (var k in win.catOff) if (win.catOff[k]) return false; return true; }
    function savePrefs(p) {
        var was = win.prefs;
        win.prefs = Object.assign({}, was, p);
        win.job(["prefs", JSON.stringify(p)], function (j) {
            if (j && j.ok) return;
            var back = {};                   // not stored, so not shown as stored (what was changed again since stays)
            for (var k in p) if (win.prefs[k] === p[k]) back[k] = was[k];
            win.prefs = Object.assign({}, win.prefs, back);
            // the view the window reopens on is kept in passing at every change of view: said once, not each time
            if (p.lastView !== undefined) { if (win.viewTold) return; win.viewTold = true; }
            win.notSaved(j);
        });
    }
    property bool viewTold: false

    // ══ SEARCH — the whole file, not the month on screen ══════════════════
    Timer { id: searchDebounce; interval: 220; onTriggered: win.runSearch() }
    onQueryChanged: {
        var q = win.query.trim();
        win.searchFault = "";
        if (!q.length) { win.searching = false; win.found = []; win.searchBusy = false; return; }
        win.searching = true;
        win.searchBusy = true;
        searchDebounce.restart();
    }
    function runSearch() {
        var q = win.query.trim();
        if (!q.length) return;
        var mine = q;
        win.searchBusy = true; win.searchFault = "";
        win.job(["search", q], function (j) {
            if (win.query.trim() !== mine) return;           // a newer query is already on its way
            win.searchBusy = false;
            var good = !!j && j.ok && Array.isArray(j.events);
            win.searchFault = good ? "" : win.reasonOf(j);
            win.found = good ? j.events : [];                // the results of an older question are not an answer to this one
            win.searchCut = good && !!j.truncated;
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
            win.exCount = j && j.ok ? j.count : -1;
            win.exWho = j && j.ok ? (j.calendars || []).join(", ") : "";
            if (win.exCount < 0) win.exErr = win.whyNot(j, qsTr("How many events there are is not known."));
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
            else win.exErr = win.whyNot(j, qsTr("Look whether the file is there."));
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
                win.imPrev = j; win.imErr = j.count === 0 ? qsTr("No events were found in that file. Is it a calendar (.ics) file?") : "";
                if (j.calname && win.imTarget === "my") win.imTarget = "new";
            } else { win.imPrev = null; win.imErr = win.whyNot(j, qsTr("That file was not read.")); }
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
                win.syncAlerts();
            } else { win.imErr = win.whyNot(j, qsTr("Look which events are there before you import it again.")); if (!j) win.refresh(); }
        });
    }

    // ══ PREFERENCES ═══════════════════════════════════════════════════════
    property bool prefSheet: false
    property bool keysSheet: false
    readonly property bool sheetOpen: win.subSheet || win.calSheet || win.exOpen || win.imOpen || win.prefSheet || win.keysSheet || win.quickOpen

    onOpenChanged: if (open) { win.noticed = ""; win.refresh(); Qt.callLater(win.takeKeys); }
    // (The alerts are put right at start-up by CalSync, whether or not this window is ever opened.)
    onVisibleChanged: {
        if (visible) { win.refresh(); Qt.callLater(win.takeKeys); win.refreshDue(); }
        win.syncAlerts();                    // on open and on close: the alert plan is current without a clock
    }
    onSelDayChanged: win.evCur = -1

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "calendar"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.calendarOpen = true; win.refresh(); return "calendar"; }
        function dismiss(): string { Bus.calendarOpen = false; return "hidden"; }
        function importIcs(path: string): string { win.importIcs(path); return "importing"; }
        // test hooks
        function zones(): string { zoneSheet.open(); return String(zoneSheet.shown); }
        function newEvent(title: string): string { win.draft = title; win.openNew(); return String(win.dlg); }
        function setTitle(t: string): string { win.edTitle = t; return win.edTitle; }
        function esc(): string { win.closeDialog(); return "dlg=" + win.dlg + " sheet=" + (ask.shown ? ask.title : "none"); }
        function askDelete(title: string): string {
            for (var i = 0; i < win.events.length; i++)
                if (win.events[i].title === title) { win.askRemove(win.events[i], false); return ask.shown ? ask.title : "none"; }
            return "no such event";
        }
        function answer(id: string): string { ask.pick(id); return ask.shown ? ask.title : "closed"; }
        function printstate(): string { return prn.state(); }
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
        function openSubSheet(id: string): string {
            var t = id === "-" ? "" : id;
            if (id === "first") for (var i = 0; i < win.calendars.length; i++) if (win.calendars[i].sub) { t = win.calendars[i].id; break; }
            win.openSub(t); return String(win.subSheet);
        }
        function unsubFirst(): string {
            for (var i = 0; i < win.calendars.length; i++) if (win.calendars[i].sub) { win.askUnsub(win.calendars[i].id); return ask.shown ? ask.title : "none"; }
            return "none";
        }
        function refreshFirstSub(): string {
            for (var i = 0; i < win.calendars.length; i++) if (win.calendars[i].sub) { win.refreshSub(win.calendars[i].id); return win.calendars[i].id; }
            return "none";
        }
        function subState(): string { return JSON.stringify(win.calendars.filter(function (c) { return !!c.sub; })); }
        function openCalendarSheet(id: string): string { win.openCalEdit(id); return String(win.calSheet); }
        function openSettings(): string { win.prefSheet = true; return "open"; }
        function closeSheets(): string { win.subSheet = false; win.calSheet = false; win.exOpen = false; win.imOpen = false; win.prefSheet = false; return "closed"; }
        function quick(text: string): string { win.quickText = text; win.commitQuick(); return "adding"; }
        function quickPreviewOf(text: string): string { win.setQuick(text); return "previewing"; }
        function quickState(): string { return win.quickPreview; }
        function undo(): string { var t = win.undoText; win.performUndo(); return t.length ? "undone: " + t : "nothing to undo"; }
        function undoState(): string { return win.undoText; }
        function syncAlertsNow(): string { win.syncAlerts(); return "syncing"; }
        function alertState(): string {
            var o = [];
            for (var i = 0; i < Reminders.items.length; i++) {
                var it = Reminders.items[i];
                if (it && it.ref) o.push(it.text + " @" + new Date(it.ts).toISOString() + " " + it.recur + (it.lastFired ? " fired" : ""));
            }
            return "changes=" + win.alertChanges + " | " + o.join(" / ");
        }
        function ringing(): string { return JSON.stringify(Reminders.ringing); }
        function upcomingList(): string { return win.upcoming.map(function (e) { return e.iso + " " + e.title; }).join(" / "); }
        function yearState(): string { var n = 0; for (var k in win.yearCounts) n++; return "days=" + n + " max=" + win.yearMax; }
        function openEditor(title: string): string {
            for (var i = 0; i < win.events.length; i++) if (win.events[i].title === title) { win.openEdit(win.events[i]); return win.edRuleText() + " | " + win.edSpanText(); }
            return "no such event";
        }
        function calendarsList(): string {
            var o = [];
            for (var i = 0; i < win.calendars.length; i++) o.push(win.calendars[i].name + (win.calendars[i].visible ? "" : " (hidden)") + " " + win.countText(win.calendars[i].count));
            return o.join(" / ");
        }
    }

    HelperAsk {
        id: rangeAsk
        limit: win.patience
        onAnswered: function (text, about) {
            var j = null;
            try { j = JSON.parse(text); } catch (e) { j = null; }
            var good = !!j && j.ok === true && Array.isArray(j.events);
            win.readFault = good ? "" : win.reasonOf(j);
            if (good) { win.events = j.events; win.readA = about[0]; win.readB = about[1]; win.readAt = Date.now(); }
            if (!j) return;
            if (j.calendars && j.calendars.length) win.calendars = j.calendars;
            if (j.prefs) win.prefs = j.prefs;
            if (j.zone) win.zone = j.zone;
            if (good) win.tz2 = j.tz2 || ({});
            if (!win.viewRestored && j.prefs) {            // the window reopens on the view it was left on
                win.viewRestored = true;
                var lv = String(j.prefs.lastView || "month");
                if (lv !== win.view && ["month", "week", "day", "agenda", "year"].indexOf(lv) >= 0) win.view = lv;
            }
            win.showNotices(j.notices);
        }
    }
    HelperAsk {
        id: yearAsk
        limit: win.patience
        onAnswered: function (text, y) {
            if (y !== win.selYear) return;                     // another year is on screen by now
            var j = null;
            try { j = JSON.parse(text); } catch (e) { j = null; }
            win.yearFault = j && j.ok === true && j.days && typeof j.days === "object" ? "" : win.reasonOf(j);
            if (win.yearFault !== "") return;
            win.yearRead = y;
            var mx = 1;
            for (var k in j.days) mx = Math.max(mx, j.days[k]);
            win.yearCounts = j.days; win.yearMax = Math.min(mx, 6);
        }
    }
    // one short-lived helper call (see job()); `about` is who wants to know
    Component {
        id: jobC
        HelperAsk {
            id: jp
            onAnswered: function (text, cb) {
                var j = null;
                try { j = JSON.parse(text); } catch (e) { j = null; }
                win.jobsOn--;
                if (cb) cb(j);
                Qt.callLater(jp.destroy);
            }
        }
    }
    // "Copy details": the text goes to the clipboard through wl-copy (the shell's own clipboard path)
    Process { id: copyProc; running: false; command: ["true"] }

    component Ghost: AppGhost {}

    component Field: AppField { FieldMenu { target: parent.inputItem } }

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
    function countText(n) { return n === null || n === undefined ? "–" : String(n); }          // a dash is not a nought
    component CalRow: Item {
        id: cr
        required property var modelData
        readonly property color c: win.slotColour(cr.modelData.colour)
        readonly property bool on: !!cr.modelData.visible
        readonly property bool lost: !!cr.modelData.unread || (!!cr.modelData.sub && !!cr.modelData.sub.error)          // it could not be updated, or read
        Layout.fillWidth: true
        implicitHeight: 30
        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: crHov.hovered; pressed: crTap.pressed }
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
                    border.color: Theme.mxBleed ? Theme.swaRing(cr.on ? cr.c : Theme.soften(cr.c, Theme.aFocus)) : cr.on ? cr.c : Theme.soften(cr.c, Theme.aFocus)
                }
                SetGlyph { mx: Theme.mx
                    visible: cr.on
                    anchors.centerIn: parent
                    name: "check"; size: 12; color: Theme.swaVoid
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: cr.modelData.name
                color: cr.on ? Theme.swaTextValue : Theme.swaTextLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            // T-0171: a calendar you subscribe to is a calendar, and wears the calendar's picture; one that fails keeps its warning
            LookIcons.Art {
                id: crArt
                visible: crArt.drawn && !crHov.hovered
                size: 14; name: cr.modelData.sub && !cr.lost ? "nyxus-calendar" : ""
                Layout.alignment: Qt.AlignVCenter
            }
            SetGlyph { mx: Theme.mx
                visible: !!cr.modelData.sub && !crHov.hovered && !crArt.drawn
                name: cr.lost ? "warn" : "globe"; size: 12
                color: cr.lost ? Theme.swaWarnMi : Theme.swaTextLabel
                Layout.alignment: Qt.AlignVCenter
            }
            SetGlyph { mx: Theme.mx
                visible: !!cr.modelData.muted && !crHov.hovered
                name: "sound-off"; size: 12; color: Theme.swaTextLabel
                Layout.alignment: Qt.AlignVCenter
            }
            Text {
                renderType: Theme.textCrisp
                visible: !crHov.hovered
                textFormat: Text.PlainText
                text: win.countText(cr.modelData.count)
                color: Theme.swaTextSoft           // a count is read, also when it is 0: the body tier, not the label's (T-0187)
                font.family: Theme.swaNum
                font.pixelSize: Theme.tLabel
                font.features: ({ "tnum": 1 })
            }
            Item {
                visible: crHov.hovered
                implicitWidth: 20; implicitHeight: 20
                Layout.alignment: Qt.AlignVCenter
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Calendar options for %1").arg(cr.modelData.name)
                Accessible.onPressAction: win.openCalendarMenu(cr.modelData.id)
                SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "more"; size: 16; color: moreHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft }
                HoverHandler { id: moreHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: win.openCalendarMenu(cr.modelData.id) }
            }
        }
        HoverHandler { id: crHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: crTap; onTapped: win.setCalVisible(cr.modelData.id, !cr.on) }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.openCalendarMenu(cr.modelData.id) }
    }
    // one category: a chip with its colour and count; a tap switches it off/on in every view
    component CatChip: Item {
        id: kr
        required property var modelData
        readonly property bool on: !win.catOff[kr.modelData]
        readonly property color c: Theme.swaCalCategoryColor(kr.modelData)
        implicitWidth: krRow.implicitWidth + 2 * Theme.s3 + 2
        implicitHeight: 26
        SmoothRect { property color swaInk: kr.on ? Theme.swaFill(kr.c, krHov.hovered ? 0.22 : 0.14) : (krHov.hovered ? Theme.swaFill(Theme.swaWashInk, Theme.aWash) : "transparent"); SwaPool {}
            anchors.fill: parent
            radius: 13
            color: Theme.mxBleed ? "transparent" : kr.on ? Theme.soften(kr.c, krHov.hovered ? 0.22 : 0.14) : (krHov.hovered ? Theme.soften(Theme.swaWashInk, Theme.aWash) : "transparent")
            border.width: Theme.hair
            border.color: Theme.mxBleed ? "transparent" : kr.on ? Theme.soften(kr.c, Theme.aBorder) : Theme.soften(Theme.swaWashInk, Theme.aWash)
        }
        Row {
            id: krRow
            anchors.centerIn: parent
            spacing: Theme.s2
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 7; height: 7; radius: 3.5
                color: kr.on ? kr.c : "transparent"
                border.width: kr.on ? 0 : Theme.hair * 2
                border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(kr.c, Theme.aFocus)) : Theme.soften(kr.c, Theme.aFocus)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: kr.modelData
                color: kr.on ? Theme.swaTextValue : Theme.swaTextLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption + 1
                font.strikeout: !kr.on
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: win.unread ? "–" : String(win.categoryCount(kr.modelData))
                color: Theme.swaTextSoft
                font.family: Theme.swaNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
            }
        }
        HoverHandler { id: krHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: win.toggleCategory(kr.modelData) }
        TapHandler { acceptedButtons: Qt.RightButton
            onTapped: win.openCategoryMenu(kr.modelData) }
    }
    function openCategoryMenu(cat) {
        Menu.openAtPointer([{ label: qsTr("Show only %1").arg(cat), icon: "eye", action: function () {
            var o = {}; for (var i = 0; i < win.cats.length; i++) if (win.cats[i] !== cat) o[win.cats[i]] = true; win.catOff = o; } },
            { label: qsTr("Show every category"), icon: "layers", action: function () { win.catOff = ({}); } }], null, cat, 0, 0);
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
            border.color: Theme.swaTextValue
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
            Layout.preferredWidth: 170
            textFormat: Text.PlainText
            text: fr.label
            color: Theme.swaTextSoft
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
        }
        RowLayout { id: slot; Layout.fillWidth: true; spacing: Theme.s4 }
    }
    // an event as a row of the day panel: its colour spine, time, title, where/which calendar, and on hover
    // the actions (edit, delete) as quiet glyphs; it can be dragged onto a day of the month
    // THE FOOT OF A LIST THAT RUNS ON: solid, then fading out over the last `fade` px. It is the mask of a scrolling
    // column (a rail, the day's list) while there is more below; at the end of the list nothing is masked.
    component FootMask: Item {
        id: fm
        property int fade: Theme.s8
        visible: false
        layer.enabled: true
        Rectangle { width: fm.width; height: Math.max(0, fm.height - fm.fade); color: Theme.swaW }
        Rectangle {
            y: Math.max(0, fm.height - fm.fade); width: fm.width; height: Math.min(fm.fade, fm.height)
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.swaW }
                GradientStop { position: 1; color: Theme.soften(Theme.swaW, 0) }
            }
        }
    }
    component DayRow: Item {
        id: evRow
        required property var modelData
        required property int index
        property bool compact: false
        property bool showDate: false
        readonly property var ev: evRow.modelData
        width: parent ? parent.width : 200
        height: evRow.compact ? 40 : 50
        readonly property string when: CA.stateOf(evRow.ev, win.now.getTime())          // past | now | later | allday
        opacity: evRow.when === "past" && evRow.ev.iso === win.todayIso && !rowHov.hovered ? 0.62 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        RoseFace { bare: Theme.mxBleed; SwaPlate {}
            visible: !Theme.mxBleed || rowHov.hovered || (win.evCur === evRow.index && !evRow.compact)          // T-0218: a plain row draws nothing at rest
            roseRadius: Theme.rPlate; pressed: rfTap1.pressed; hot: rowHov.hovered || (win.evCur === evRow.index && !evRow.compact); litHover: 0.18
            anchors.fill: parent
            radius: Theme.r2
            color: Theme.soften(Theme.swaTextValue, rowHov.hovered ? Theme.aWash : Theme.aFaint)
            border.width: Theme.hair
            border.color: win.evCur === evRow.index && !evRow.compact ? Theme.soften(Theme.swaRingInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
        }
        // the category's strip: it reaches toward the pointer, and the one running now throws its light into the row
        Rectangle {
            visible: evRow.when === "now"
            x: Theme.s3; anchors.verticalCenter: parent.verticalCenter
            width: Math.min(120, parent.width * 0.5); height: parent.height - 2 * Theme.s2
            radius: Theme.s2
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.8) }
                GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0) } }
        }
        Rectangle {
            width: 3; height: parent.height - 2 * (rowHov.hovered || evRow.when === "now" ? Theme.s2 : Theme.s3)
            Behavior on height { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
            radius: 1.5
            x: Theme.s3
            anchors.verticalCenter: parent.verticalCenter
            color: win.colourOf(evRow.ev)
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Theme.s3 + 3 + Theme.s4
            anchors.right: acts.visible ? acts.left : parent.right
            anchors.rightMargin: Theme.s3
            spacing: 1
            Text {
                renderType: Theme.textCrisp
                width: parent.width
                textFormat: Text.PlainText
                text: evRow.ev.title
                color: evRow.ev.done ? Theme.swaTextLabel : Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: evRow.compact ? Theme.tLabel : Theme.tBody
                font.strikeout: !!evRow.ev.done
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                width: parent.width
                textFormat: Text.PlainText
                text: win.rowLine(evRow.ev, evRow.showDate)
                color: Theme.swaTextLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
            }
        }
        Row {
            id: acts
            visible: rowHov.hovered && !evRow.compact
            anchors.right: parent.right
            anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0
            Repeater {
                model: [{ g: "pen", t: "edit" }, { g: "trash", t: "del" }]
                Item {
                    id: ab
                    required property var modelData
                    width: 26; height: 26
                    RoseFace { plain: true; asRow: true; pressed: rfTap2.pressed; hot: abHov.hovered; anchors.fill: parent; radius: 7; color: abHov.hovered ? Theme.soften(ab.modelData.t === "del" ? Theme.swaDangerMi : Theme.swaTextValue, 0.14) : "transparent" }
                    SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: ab.modelData.g; size: 13
                               color: abHov.hovered ? (ab.modelData.t === "del" ? Theme.swaDangerMi : Theme.swaTextValue) : Theme.swaTextSoft }
                    HoverHandler { id: abHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap2; onTapped: ab.modelData.t === "del" ? win.askRemove(evRow.ev, false) : win.openEdit(evRow.ev) }
                }
            }
        }
        HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: rfTap1; onTapped: win.chooseEvent(evRow.ev)
                     onDoubleTapped: { if (evRow.showDate) win.pickIso(evRow.ev.iso); win.openEdit(evRow.ev); } }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: { if (!evRow.compact) win.evCur = evRow.index; win.openEventMenu(evRow.ev); } }
        DragHandler {
            id: rowDrag
            target: null
            dragThreshold: 10
            enabled: win.canMove(evRow.ev) && win.view === "month" && !evRow.compact
            onActiveChanged: rowDrag.active ? win.beginDrag(evRow.ev, rowDrag.centroid.scenePosition) : win.endDrag(rowDrag.centroid.scenePosition)
            onCentroidChanged: if (rowDrag.active) win.dragPos = rowDrag.centroid.scenePosition
        }
    }

    // the second line of an event in the month: its time, and where
    function pillLine(ev, roomy) {          // the place only where the day is wide enough for it
        var t = (ev.spanDays || 1) > 1 ? qsTr("%1 days").arg(ev.spanDays) : ev.allDay || !ev.start ? qsTr("All day") : CL.timeLabel(CL.minutesOf(ev.start), win.use12h);
        return ev.location && roomy ? t + "  ·  " + ev.location : t;
    }
    // ── what a row says under its title: time · place · calendar · rule ──
    function rowLine(ev, withDate) {
        var bits = [];
        if (withDate) bits.push(ev.iso === win.todayIso ? qsTr("Today") : ev.iso === win.tomorrowIso() ? qsTr("Tomorrow")
                                : Qt.formatDate(new Date(ev.iso + "T00:00"), "ddd d MMM"));
        var t = win.rowTime(ev);
        if (t.length) bits.push(t);
        if (ev.location) bits.push(ev.location);
        bits.push(ev.source === "reminders" ? qsTr("Reminder") : (ev.calName || qsTr("My calendar")));
        if (ev.ruleText) bits.push("↻ " + ev.ruleText);
        else if (ev.source === "reminders" && ev.repeat && ev.repeat !== "none") bits.push("↻ " + ev.repeat);
        return bits.join("  ·  ");
    }

    // ══ DRAG — an event picked up from the month or the day list, dropped on a day ══
    property var dragEv: null
    property point dragPos: Qt.point(0, 0)
    function beginDrag(ev, p) { win.dragEv = ev; win.dragPos = p; }
    function endDrag(p) {
        var ev = win.dragEv;
        win.dragEv = null;
        if (!ev) return;
        var d = win.monthDayAt(p);
        if (d) win.moveEvent(ev, d.getFullYear(), d.getMonth(), d.getDate());
    }
    // which day of the month grid a scene point is over (null when it is not over the grid)
    function monthDayAt(p) {
        if (!monthGrid.visible) return null;
        var q = monthGrid.mapFromItem(null, p.x, p.y);
        if (q.x < 0 || q.y < 0 || q.x > monthGrid.width || q.y > monthGrid.height) return null;
        var col = Math.min(6, Math.floor(q.x / (monthGrid.width / 7)));
        var row = Math.min(win.monthWeeks - 1, Math.floor(q.y / (monthGrid.height / win.monthWeeks)));
        return new Date(win.viewYear, win.viewMonth, 1 - win.firstOffset(win.viewYear, win.viewMonth) + row * 7 + col);
    }
    readonly property string dragTargetIso: {
        if (!win.dragEv) return "";
        var d = win.monthDayAt(win.dragPos);
        return d ? win.iso(d.getFullYear(), d.getMonth(), d.getDate()) : "";
    }
    // the holidays / days of note on a day (Holidays.qml, the shell's one table), when shown
    function notesOn(y, m, d) { return win.prefs.holidays ? Holidays.namesForDay(y, m, d) : []; }
    function notesOnIso(iso) { var p = win.isoParts(iso); return p ? win.notesOn(p[0], p[1], p[2]) : []; }
    // mini month: how many events a loaded day has (dots)
    function dayCount(iso) {
        var n = 0;
        for (var i = 0; i < win.vis.length; i++) if (win.vis[i].iso === iso) n++;
        return n;
    }

    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: Theme.s3
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers); if (ev.accepted) win.keyNav = true; }

        // ── no summary strip (T-0187) ────────────────────────────────────
        // A planning app's centre is its grid. The row of figures that stood over the month in a tall window (the app
        // kit's AppInst: a headline and up to eleven stat tiles) took a third of the window from it. What it said lives
        // in the rail on the right now: the chosen day and its one-line summary, the clock running toward the next
        // event, quick add, what is coming (with the counts for the week and the month) and the holidays ahead.

        // ── APP KIT · the toolbar ────────────────────────────────────────
        AppBar {
            id: planBar
            Layout.fillWidth: true
            // ROOM FOR THE MOON (T-0319): the sky behind the corner (AppWindow) shows between the views and the buttons, as it
            // does between the tools of Files. The room is what the bar has left when every word in it is whole (the month by
            // its short name); under 100 px it is no room, and there is none.
            readonly property real skyRoom: {
                if (!win.skyOn) return 0;
                const lead = goPrev.implicitWidth + goNext.implicitWidth + goToday.implicitWidth + (1 + 2 * Theme.s2) + Math.ceil(rangeLeast.advanceWidth) + 2
                             + (wkChip.visible ? wkChip.implicitWidth + Theme.s4 : 0) + (loadHost.on ? 120 + 2 * Theme.s6 + Theme.s4 : 0) + 4 * Theme.s4;
                const tail = views.implicitWidth + (1 + 2 * Theme.s2) + goMenu.implicitWidth + goNew.implicitWidth + 4 * Theme.s4;
                const left = planBar.width - 2 * Theme.s5 - Theme.s6 - lead - tail;
                return left < 100 ? 0 : Math.min(148, Math.floor(left));
            }
            TextMetrics { id: rangeLeast; font: rangeTitle.font; text: rangeTitle.text.split("\u009C").pop() }
            Ghost { id: goPrev; icon: "prev"; onTapped: win.shift(-1) }
            Ghost { id: goNext; icon: "next"; onTapped: win.shift(1) }
            Ghost { id: goToday; mark: qsTr("Today"); on: win.isToday(win.selYear, win.selMonth, win.selDay); onTapped: { win.goToday(); win.takeKeys(); } }
            AppDiv {}
            Text {
                id: rangeTitle
                renderType: Theme.textCrisp
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                Layout.maximumWidth: loadHost.on ? Math.min(300, Math.ceil(implicitWidth) + 1) : 300          // T-0265: beside the line it takes what it needs, no more
                textFormat: Text.PlainText
                text: win.view === "year" ? String(win.selYear)
                      : Theme.mxBleed && win.view === "month" ? win.rangeText + "\u009C" + Qt.locale().toString(new Date(win.viewYear, win.viewMonth, 1), "MMM yyyy")   // the short name steps in before an ellipsis would
                      : win.rangeText
                color: Theme.swaTextValue
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.tTitle
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            // which week this is (ISO), always: a calendar that cannot say the week number is missing a feature
            Rectangle { id: wkChip; property color swaInk: Theme.swaFill(Theme.swaIcePrime, 0.12); SwaPool {}
                visible: win.view === "month"
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: wkTxt.implicitWidth + 2 * Theme.s3; implicitHeight: 22; radius: 11
                color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaIcePrime, 0.12)
                border.width: Theme.hair; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaIcePrime, Theme.aBorder)
                Text {
                    id: wkTxt
                    anchors.centerIn: parent
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: qsTr("W%1").arg(win.isoWeek(win.selYear, win.selMonth, win.selDay))
                    color: Theme.swaIcePrime
                    font.family: Theme.swaNum; font.pixelSize: Theme.tCaption + 1; font.weight: Font.DemiBold
                    font.features: ({ "tnum": 1 })
                }
            }
            // T-0265: how full the days on screen are, in the room between the month's name and the views
            Item {
                id: loadHost
                readonly property bool on: Theme.mxBleed && !win.searching && win.width >= 1180 && win.loadLine.v.some(function (x) { return x > 0; })
                visible: loadHost.on
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                Layout.minimumWidth: 120
                // the bar gives its left group no more than it asks for: the window less the buttons, the title and the views (840 with their gaps)
                Layout.preferredWidth: Math.max(120, Math.min(760, win.width - 840 - (planBar.skyRoom > 0 ? planBar.skyRoom + Theme.s4 : 0) - rangeTitle.implicitWidth - (win.view === "month" ? 56 : 0)))
                Layout.maximumWidth: 760
                Layout.leftMargin: Theme.s6; Layout.rightMargin: Theme.s6
                implicitHeight: 34
                Accessible.role: Accessible.StaticText
                Accessible.name: loadCap.label
                AppCap {
                    id: loadCap
                    anchors.verticalCenter: parent.verticalCenter
                    visible: loadHost.width >= 220
                    label: win.view === "month" || win.view === "week" ? qsTr("Hours a day") : win.view === "year" ? qsTr("Events a month") : qsTr("Events a day")
                }
                CalTrend {
                    anchors.left: loadCap.visible ? loadCap.right : parent.left; anchors.leftMargin: loadCap.visible ? Theme.s5 : 0
                    anchors.right: parent.right
                    height: parent.height
                    values: win.loadLine.v; now: win.loadLine.now; sel: win.loadLine.sel
                }
            }
            trailing: [
                AppSeg {
                    id: views
                    tight: win.skyOn && win.width < 1320
                    options: [{ value: "day", label: qsTr("Day") }, { value: "week", label: qsTr("Week") },
                              { value: "month", label: qsTr("Month") }, { value: "year", label: qsTr("Year") },
                              { value: "agenda", label: qsTr("Agenda") }]
                    value: win.view
                    onSelected: function (v) { win.view = v; win.takeKeys(); }
                },
                AppDiv {},
                Item { visible: planBar.skyRoom > 0; implicitWidth: planBar.skyRoom; implicitHeight: 1 },
                Ghost { id: goMenu; icon: "menu"; onTapped: Menu.openAtPointer(win.moreMenu(), null, qsTr("Calendar"), 0, 0) },
                Ghost { id: goNew; icon: "plus"; mark: qsTr("New"); on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: win.openNew() }
            ]
        }

        RowLayout {
            id: midRow
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4

            // ── the rail: search, the mini month, calendars, categories ──
            AppRail {
                id: rail
                narrow: win.width < 1100
                // T-0265: where the rail has the height, every category is a line with its share of what is on screen
                readonly property bool catRows: Theme.mxBleed && win.height >= 780
                readonly property int catMost: rail.catRows ? Math.max(1, Math.max.apply(null, win.cats.map(win.categoryCount))) : 1
                // a rail longer than the window runs out softly at its foot instead of being cut there
                readonly property Flickable flick: rail.children.length > 0 ? rail.children[0] as Flickable : null
                readonly property bool more: rail.flick !== null && rail.flick.contentHeight - rail.flick.contentY - rail.flick.height > 1
                layer.enabled: rail.more
                layer.effect: MultiEffect { maskEnabled: true; maskSource: railMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
                Item {
                    id: searchSlot
                    // ROOM FOR THE KEYBOARD'S RING (T-0187). The ring stands 3 px clear of the field and is 1.5 px wide, and the
                    // rail clips at its own edges: 6 px on the left, the right and (the field is the rail's first item) the top.
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s3
                    Layout.topMargin: Theme.s2             // + the 2 px the field has above it in this slot
                    implicitHeight: Theme.instBtnH + Theme.s2
                    SetField {
                        id: searchField
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.s3
                        anchors.verticalCenter: parent.verticalCenter
                        FieldMenu { target: parent.inputItem }
                        placeholder: qsTr("Search all events")
                        onEdited: function (t) { win.query = t; }
                        onAccepted: { win.query = searchField.text; searchDebounce.stop(); win.runSearch(); }
                        Keys.onEscapePressed: win.clearSearch()
                    }
                    Item {
                        visible: searchField.text.length > 0
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.s4
                        anchors.verticalCenter: parent.verticalCenter
                        width: 20; height: 20
                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Clear search")
                        Accessible.onPressAction: win.clearSearch()
                        SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "x"; size: 16; color: xHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft }
                        HoverHandler { id: xHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: win.clearSearch() }
                    }
                }
                CalMiniMonth {
                    id: mini
                    host: win
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s2
                    Layout.rightMargin: Theme.s2
                    Layout.topMargin: Theme.s2
                    implicitHeight: mini.headH + mini.dowH + 6 * mini.cellH + 2
                    weekStart: win.weekStart
                    todayIso: win.todayIso
                    selIso: win.selIso
                    rangeA: win.view === "week" ? win.weekDays[0].iso : ""
                    rangeB: win.view === "week" ? win.weekDays[6].iso : ""
                    showWeeks: !!win.prefs.weekNums
                    marks: win.dayCount
                    note: win.lostMonth(mini.viewYear, mini.viewMonth) ? qsTr("not read") : ""
                    onPaged: win.ensureLoaded()
                    onPicked: function (y, m, d) { win.pickDay(y, m, d); if (win.view === "year" || win.searching) { win.clearSearch(); win.view = "month"; } win.takeKeys(); }
                    onDoublePicked: function (y, m, d) { win.pickDay(y, m, d); win.view = "day"; }
                    onTitleTapped: win.view = win.view === "year" ? "month" : "year"
                    Connections {
                        target: win
                        function onSelMonthChanged() { mini.viewYear = win.selYear; mini.viewMonth = win.selMonth; }
                        function onSelYearChanged() { mini.viewYear = win.selYear; mini.viewMonth = win.selMonth; }
                    }
                }
                // T-0265: a tall window has the room for the month after it too
                CalMiniMonth {
                    id: miniNext
                    host: win; hostRank: 3
                    visible: Theme.mxBleed && win.height >= 1020
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s2
                    Layout.rightMargin: Theme.s2
                    implicitHeight: miniNext.headH + miniNext.dowH + 6 * miniNext.cellH + 2
                    showNav: false
                    viewYear: mini.viewMonth === 11 ? mini.viewYear + 1 : mini.viewYear
                    viewMonth: (mini.viewMonth + 1) % 12
                    weekStart: win.weekStart
                    todayIso: win.todayIso
                    selIso: win.selIso
                    rangeA: mini.rangeA; rangeB: mini.rangeB
                    showWeeks: mini.showWeeks
                    marks: win.dayCount
                    note: miniNext.visible && win.lostMonth(miniNext.viewYear, miniNext.viewMonth) ? qsTr("not read") : ""
                    onVisibleChanged: if (miniNext.visible && win.loadedA !== "") win.ensureLoaded()
                    onPicked: function (y, m, d) { mini.picked(y, m, d); }
                    onDoublePicked: function (y, m, d) { mini.doublePicked(y, m, d); }
                    onTitleTapped: win.pickDay(miniNext.viewYear, miniNext.viewMonth, 1)
                }
                AppNav { cap: qsTr("My calendars") }
                Repeater { model: win.calendars; delegate: CalRow {} }
                AppNav { icon: "plus"; label: qsTr("New calendar"); onTapped: win.openCalEdit("") }
                AppNav { icon: "globe"; label: qsTr("Subscribe…"); onTapped: win.openSub("") }
                AppNav { cap: qsTr("Categories") }
                Flow {
                    visible: !rail.catRows
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s4
                    Layout.rightMargin: Theme.s2
                    spacing: Theme.s2
                    Repeater { model: rail.catRows ? [] : win.cats; delegate: CatChip {} }
                }
                Repeater { model: rail.catRows ? win.cats : []; delegate: CatRow {} }
                AppNav { visible: !win.catsAllOn(); icon: "eye"; label: qsTr("Show every category"); onTapped: win.catOff = ({}) }
            }

            // ── the centre: month grid, time grid, year, agenda / search results ──
            Item {
                id: midHost
                Layout.fillWidth: true
                Layout.fillHeight: true
                // T-0218: under the black glass the view stands in the Board's frame, its name and how much it holds in the line.
                // `padX` and `padTop` are the room the line takes; the other looks keep the whole centre
                readonly property int padX: stage.on ? Theme.s3 : 0
                readonly property int padTop: (stage.on ? stage.inset + Theme.s2 : 0) + (stageFail.visible ? stageFail.height + Theme.s3 : 0)
                BoardFrame {
                    id: stage
                    anchors.fill: parent
                    pool: false
                    title: win.searching ? qsTr("Search") : win.view === "day" ? qsTr("Day") : win.view === "week" ? qsTr("Week")
                         : win.view === "year" ? qsTr("Year") : win.view === "agenda" ? qsTr("Agenda") : qsTr("Month")
                    note: win.stageNote
                    noteColor: Theme.swaTextSoft
                }
                // T-0276: what could not be read, over the view: the days under it are unread, not empty
                SetFailStrip {
                    id: stageFail
                    visible: line !== ""
                    lines: 3
                    x: midHost.padX; y: stage.on ? stage.inset + Theme.s2 : 0
                    width: midHost.width - 2 * midHost.padX; height: implicitHeight
                    line: win.searching && win.readFault !== "" ? "" : win.view === "year" && win.yearFault !== "" && win.readFault === "" && !win.searching
                          ? qsTr("The year %1 could not be read").arg(win.selYear) + "  ·  " + win.yearFault : win.stageFault
                    busy: win.readFault !== "" && rangeAsk.open
                    onRetry: if (win.readFault === "" && win.yearFault !== "" && win.view === "year") win.loadYear(); else win.readAgain()
                }

                // MONTH
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: midHost.padX; anchors.topMargin: midHost.padTop
                    spacing: Theme.s2
                    visible: win.view === "month" && !win.searching

                    // ISO week numbers, when asked for
                    ColumnLayout {
                        visible: !!win.prefs.weekNums
                        Layout.fillHeight: true
                        Layout.preferredWidth: 26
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
                                    textFormat: Text.PlainText
                                    text: win.isoWeek(wkn.d0.getFullYear(), wkn.d0.getMonth(), wkn.d0.getDate())
                                    color: wknHov.hovered ? Theme.swaAccInk : Theme.swaTextLabel
                                    font.family: Theme.swaNum
                                    font.pixelSize: Theme.tCaption
                                    font.features: ({ "tnum": 1 })
                                }
                                HoverHandler { id: wknHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: { win.pickDay(wkn.d0.getFullYear(), wkn.d0.getMonth(), wkn.d0.getDate()); win.view = "week"; } }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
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
                            id: monthGrid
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
                            // one line of a day's name (a holiday, a day of note), measured once for the whole month
                            FontMetrics { id: noteFm; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
                            readonly property int noteLineH: Math.ceil(noteFm.lineSpacing)
                            QtObject {
                                id: dayPace
                                property int up: 0
                                property bool all: false
                                readonly property var host: win
                                readonly property int to: win.monthWeeks * 7
                                readonly property int rank: 1
                                Component.onCompleted: AppPolicy.fill(dayPace)
                            }
                            // T-0304: a day's place is there from the first frame, the day itself comes in after the window (AppPolicy.fill)
                            Repeater {
                                model: win.monthWeeks * 7
                                delegate: Loader {
                                    id: spot
                                    required property int index
                                    readonly property int seedPass: 1       // MbPool: the day stands where this Loader stands
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.preferredWidth: 10
                                    Layout.preferredHeight: 10
                                    active: dayPace.all || dayPace.up > spot.index
                                    sourceComponent: Item {
                                    id: cell
                                    readonly property int index: spot.index
                                    readonly property int off: win.firstOffset(win.viewYear, win.viewMonth)
                                    readonly property var dt: new Date(win.viewYear, win.viewMonth, 1 - cell.off + cell.index)
                                    readonly property int cy: cell.dt.getFullYear()
                                    readonly property int cm: cell.dt.getMonth()
                                    readonly property int cd: cell.dt.getDate()
                                    readonly property string ciso: win.iso(cell.cy, cell.cm, cell.cd)
                                    readonly property bool inMonth: cm === win.viewMonth && cy === win.viewYear
                                    readonly property bool isToday: cy === win.now.getFullYear()
                                        && cm === win.now.getMonth() && cd === win.now.getDate()
                                    readonly property bool isSel: cy === win.selYear && cm === win.selMonth && cd === win.selDay
                                    readonly property bool rest: cell.dt.getDay() === 0 || cell.dt.getDay() === 6
                                    readonly property bool dropHere: win.dragTargetIso === cell.ciso
                                    readonly property var dayEv: win.eventsOn(cy, cm, cd)
                                    readonly property bool lost: win.lost(cell.ciso)
                                    readonly property var notes: win.notesOn(cy, cm, cd)
                                    readonly property bool weekFirst: cell.index % 7 === 0
                                    // the day's names (a holiday, a day of note) stand on lines of their own under the number and take the
                                    // lines the events do not need; then how many one-line pills fit under them; none = just dots
                                    // (today's name starts clear of the rings round its number)
                                    readonly property real noteTop: dnum.y + dnum.height + (cell.isToday ? Theme.s2 - 1 : 0)
                                    readonly property int noteMax: cell.notes.length > 0 && cell.width >= CL.CELL.minW
                                        ? CL.noteBudget(cell.height, cell.noteTop, monthGrid.noteLineH, cell.dayEv.length) : 0
                                    readonly property int pillY: CL.pillTop(cell.noteMax > 0 ? cell.noteTop + dayNote.height : 0)
                                    readonly property int room: cell.width < CL.CELL.minW ? 0 : CL.pillRoom(cell.height, cell.pillY)
                                    readonly property int nShow: cell.dayEv.length > cell.room ? Math.max(0, cell.room - 1) : cell.dayEv.length
                                    // T-0265: a day with the room for it gives each event a second line (its time and place), so the title has the
                                    // whole width; a full day keeps one line each
                                    readonly property bool two: Theme.mxBleed && cell.dayEv.length > 0 && cell.width >= 84 && cell.nShow === cell.dayEv.length
                                        && cell.pillY + cell.dayEv.length * CL.CELL.pillH2 + CL.CELL.foot + 2 <= cell.height
                                    readonly property int step: cell.two ? CL.CELL.pillH2 : CL.CELL.pillH
                                    Accessible.role: Accessible.Button
                                    Accessible.name: Qt.locale().toString(cell.dt, "dddd d MMMM yyyy")
                                        + (cell.isToday ? ", " + qsTr("today") : "")
                                        + (cell.lost ? ", " + qsTr("not read") : cell.dayEv.length > 0 ? ", " + qsTr("%n event(s)", "", cell.dayEv.length) : "")
                                        + (cell.inMonth ? "" : ", " + qsTr("outside this month"))
                                    Accessible.focusable: true
                                    Accessible.selectable: true
                                    Accessible.selected: cell.isSel
                                    Accessible.onPressAction: win.pickDay(cell.cy, cell.cm, cell.cd)
                                    RoseFace { bare: Theme.mxBleed; SwaPlate { flat: true }
                                        // ROSE: a quiet plate per day; today carries the light, the chosen day a little of it
                                        roseRadius: Theme.rIn; spillA: 0; ignite: false; sink: false
                                        rimRest: cell.inMonth ? 0.24 : 0.10
                                        // velvet-1218: under the glass look today and the chosen day are the feathered pool below, not a held hover plate (a box)
                                        pressed: rfTap3.pressed; hot: cellHov.hovered || ((cell.isToday || cell.isSel) && !Theme.mxBleed) || cell.dropHere
                                        litHover: cell.isToday ? 0.72 : cell.dropHere ? 0.5 : cell.isSel ? 0.34 : 0.14
                                        anchors.fill: parent
                                        radius: Theme.r2
                                        color: cell.dropHere ? Theme.soften(Theme.swaAccFill, 0.22)
                                              : cell.isToday ? Theme.soften(Theme.swaAccFill, Theme.aHover)
                                              : cell.isSel ? Theme.soften(Theme.swaAccFill, 0.12)
                                              : cellHov.hovered ? Theme.soften(Theme.swaWashInk, Theme.aWash)
                                              : Theme.soften(Theme.swaTextValue, cell.inMonth ? Theme.aFaint : Theme.aFaint * 0.5)
                                        border.width: cell.dropHere ? Theme.hair * 2 : Theme.hair
                                        border.color: cell.dropHere ? Theme.soften(Theme.swaAccFill, 0.85)
                                              : cell.isToday ? Theme.soften(Theme.swaAccFill, Theme.aFocus)
                                              : cell.isSel ? Theme.soften(Theme.swaSeamInk, Theme.aFocus)
                                              : Theme.soften(Theme.swaWashInk, Theme.aWash)
                                    }
                                    // velvet-1218 (the owner, P1-T7): today, and the chosen day a little less, is a POOL of velvet plum that
                                    // fades to nothing, so there is no rectangle to see against the glass. Cycle 2: it sits BEHIND THE DATE
                                    // (its middle is the number's middle) and is a whole circle inside its own square, so nothing cuts it.
                                    // Today's date stays the bold white one and the chosen day keeps its mark (SwaMark).
                                    Shape {
                                        id: todayPool
                                        visible: Theme.mxBleed && (cell.isToday || cell.isSel)
                                        opacity: cell.isToday ? 1 : 0.6
                                        z: -1
                                        readonly property real reach: Math.round(Math.max(cell.width, cell.height) * 0.62)
                                        x: dnum.x + dnum.width / 2 - reach; y: dnum.y + dnum.height / 2 - reach
                                        width: 2 * reach; height: 2 * reach
                                        ShapePath {
                                            strokeWidth: -1
                                            strokeColor: "transparent"
                                            fillGradient: RadialGradient {
                                                centerX: todayPool.reach; centerY: todayPool.reach
                                                focalX: centerX; focalY: centerY
                                                centerRadius: todayPool.reach
                                                GradientStop { position: 0.00; color: Theme.soften(Theme.calTodayPool, 0.62) }
                                                GradientStop { position: 0.45; color: Theme.soften(Theme.calTodayPool, 0.38) }
                                                GradientStop { position: 0.78; color: Theme.soften(Theme.calTodayPool, 0.10) }
                                                GradientStop { position: 1.00; color: Theme.soften(Theme.calTodayPool, 0.0) }
                                            }
                                            startX: 0; startY: 0
                                            PathLine { x: todayPool.width; y: 0 }
                                            PathLine { x: todayPool.width; y: todayPool.height }
                                            PathLine { x: 0; y: todayPool.height }
                                            PathLine { x: 0; y: 0 }
                                        }
                                    }
                                    // T-0265: the weeks stand on hairlines, as the Board's sections do
                                    Rectangle {
                                        visible: Theme.mxBleed
                                        x: cell.weekFirst ? 0 : -monthGrid.columnSpacing; y: -Math.round(monthGrid.rowSpacing / 2); z: -1
                                        width: cell.width - x; height: 1
                                        color: Theme.soften(Theme.wineLine, Theme.highContrast ? 0.5 : 0.55)
                                    }
                                    SwaMark { on: cell.isSel; hover: cellHov.hovered; side: "top"; inset: 8 }
                                    // the centerpiece (t0102). Today wears a ring of the look's light round its date, with a fainter one
                                    // outside it: found at a glance in any month, and still a number, not a box.
                                    Rectangle {
                                        id: todayRing
                                        visible: cell.isToday
                                        z: Theme.mxBleed ? 2 : 0          // over the shade of the first event under it
                                        x: dnum.x - Theme.s3; y: dnum.y - Theme.s1
                                        width: Math.max(dnum.width + 2 * Theme.s3, height); height: dnum.height + 2 * Theme.s1
                                        radius: height / 2; antialiasing: true
                                        color: Theme.mxBleed ? Theme.swaIcePrime : "transparent"          // T-0265: the white disc of the desktop's calendar
                                        border.width: Theme.hair; border.color: Theme.swaAccInk
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: -Theme.s1 - 1
                                            radius: height / 2; antialiasing: true
                                            color: "transparent"
                                            border.width: Theme.hair; border.color: Theme.soften(Theme.swaAccInk, 0.28)
                                        }
                                    }
                                    // every day answers the hand with a quiet ring in the label's plum, and the day the keys are on wears
                                    // the focus ring: the arrows never leave you guessing where they are
                                    Rectangle {
                                        readonly property bool keyed: cell.isSel && win.keyNav && keyHost.activeFocus
                                        anchors.fill: parent
                                        radius: Theme.r2; antialiasing: true
                                        color: "transparent"
                                        opacity: keyed || cellHov.hovered ? 1 : 0
                                        Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                                        border.width: keyed ? Theme.focusW : Theme.hair
                                        border.color: keyed ? Theme.swaFocusRing : Theme.soften(Theme.swaTextLabel, 0.55)
                                    }
                                    Rectangle {
                                        visible: cell.isToday && !Theme.rose
                                        x: 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 4; height: 20; radius: 2
                                        color: Theme.swaAccInk
                                    }
                                    Text {
                                        id: dnum
                                        z: todayRing.z
                                        renderType: Theme.textCrisp
                                        x: Theme.s4; y: Theme.s3
                                        textFormat: Text.PlainText
                                        text: cell.cd === 1 ? win.monthShort[cell.cm] + " 1" : cell.cd
                                        color: cell.isToday && Theme.mxBleed ? Theme.swaVoid
                                             : cell.inMonth ? (cell.rest && !cell.isToday ? Theme.swaTextSoft : Theme.swaTextValue)
                                                            : Theme.swaTextLabel
                                        opacity: cell.inMonth ? 1 : Theme.rose ? 0.74 : 0.45
                                        font.family: Theme.swaNum
                                        font.pixelSize: Theme.tBody
                                        font.features: ({ "tnum": 1 })
                                        font.weight: cell.isToday ? Font.DemiBold : Font.Normal
                                    }
                                    // a holiday / day of note: on its own lines under the number, across the cell, so a name is read whole
                                    // wherever the day has the room for it. Several names share the lines; the last line is cut with an
                                    // ellipsis only when the cell (a small window, a large text size, a full day) has no line left
                                    Text {
                                        id: dayNote
                                        readonly property bool dayNoteLine: true      // a tag: lets a probe find these among a cell's children
                                        visible: cell.noteMax > 0
                                        z: 1                                          // over the soft edge of the first event row's pool
                                        x: dnum.x; y: cell.noteTop
                                        width: cell.width - dnum.x - Theme.s3
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: cell.notes.join("  ·  ")
                                        color: Theme.swaIcePrime
                                        opacity: cell.inMonth ? 0.9 : Theme.rose ? 0.74 : 0.5
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        wrapMode: Text.Wrap
                                        maximumLineCount: Math.max(1, cell.noteMax)
                                        elide: Text.ElideRight
                                    }
                                    // T-0276: a day that was not read is not a free one: a dash stands where its events would
                                    // (in a low cell with a day's name there is no line left: it stands beside the number)
                                    Text {
                                        id: lostDash
                                        readonly property bool under: cell.pillY + height <= cell.height
                                        visible: cell.lost && cell.dayEv.length === 0
                                        z: 1
                                        x: lostDash.under ? dnum.x : dnum.x + dnum.width + Theme.s5; y: lostDash.under ? cell.pillY : dnum.y + dnum.baselineOffset - baselineOffset
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: "–"
                                        color: Theme.swaTextLabel
                                        font.family: Theme.swaNum; font.pixelSize: Theme.tLabel
                                    }
                                    // too small for pills: the colours of the first three events, as dots
                                    Row {
                                        visible: cell.room === 0
                                        anchors.left: parent.left
                                        anchors.bottom: parent.bottom
                                        anchors.margins: 6
                                        spacing: Theme.s1
                                        Repeater {
                                            model: Math.min(3, cell.dayEv.length)
                                            // the centerpiece (t0102): each dot is its category's light on a bed of velvet plum
                                            Rectangle {
                                                id: catDot
                                                required property int index
                                                width: 8; height: 8; radius: 4; antialiasing: true
                                                color: Theme.soften(Theme.calTodayPool, 0.95)
                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    width: 4; height: 4; radius: 2; antialiasing: true
                                                    color: win.colourOf(cell.dayEv[catDot.index])
                                                }
                                            }
                                        }
                                    }
                                    // room for pills: a coloured one-liner per event; a span over several days runs edge to edge
                                    Item {
                                        visible: cell.room > 0
                                        x: 0; y: cell.pillY
                                        width: parent.width
                                        height: parent.height - cell.pillY
                                        Repeater {
                                            model: cell.nShow
                                            Item {
                                                id: pill
                                                required property int index
                                                readonly property var ev: cell.dayEv[pill.index]
                                                readonly property color c: win.colourOf(pill.ev)
                                                readonly property bool span: (pill.ev.spanDays || 1) > 1
                                                readonly property bool inL: pill.span && pill.ev.contPrev
                                                readonly property bool inR: pill.span && pill.ev.contNext
                                                readonly property bool dragged: win.dragEv && win.dragEv.id === pill.ev.id && win.dragEv.occ === pill.ev.occ
                                                Accessible.role: Accessible.Button
                                                Accessible.name: (pill.ev.allDay || !pill.ev.start ? "" : pill.ev.start + " ") + pill.ev.title
                                                Accessible.focusable: true
                                                Accessible.onPressAction: { win.pickDay(cell.cy, cell.cm, cell.cd); win.openEdit(pill.ev); }
                                                x: pill.inL ? -2 : 3
                                                y: pill.index * cell.step
                                                width: cell.width - x - (pill.inR ? -2 : 3)
                                                height: cell.step - 2
                                                opacity: pill.dragged ? 0.35 : 1
                                                // one rounded shape whose continuing ends run out past a clip: square there, no
                                                // second layer of colour (two translucent layers would mark every day boundary)
                                                Item {
                                                    anchors.fill: parent
                                                    clip: pill.inL || pill.inR
                                                    Rectangle { property color swaInk: Theme.swaFill(pill.c, pill.ev.done ? 0.10 : (pill.span || pill.ev.allDay ? 0.34 : 0.22)); SwaPool {}
                                                        x: pill.inL ? -8 : 0
                                                        width: parent.width + (pill.inL ? 8 : 0) + (pill.inR ? 8 : 0)
                                                        height: parent.height
                                                        radius: 5
                                                        color: Theme.mxBleed ? "transparent" : Theme.soften(pill.c, pill.ev.done ? 0.10 : (pill.span || pill.ev.allDay ? 0.34 : 0.22))
                                                    }
                                                }
                                                Rectangle { visible: !pill.inL; x: 0; y: 3; width: 3; height: parent.height - 6; radius: 1.5; color: pill.c }
                                                Text {
                                                    visible: cell.two && text !== ""
                                                    x: pill.inL ? 4 : 7; y: 15
                                                    width: parent.width - x - 2
                                                    renderType: Theme.textCrisp
                                                    textFormat: Text.PlainText
                                                    text: pill.inL && !cell.weekFirst ? "" : win.pillLine(pill.ev, cell.width >= 140)
                                                    color: Theme.swaTextSoft
                                                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                                                    font.pixelSize: Theme.tMicro
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    x: pill.inL ? 4 : cell.two ? 7 : 6; width: parent.width - x - 2; height: 16
                                                    verticalAlignment: Text.AlignVCenter
                                                    renderType: Theme.textCrisp
                                                    // a span says its name where it starts and at each week's start; the rest is the bar
                                                    textFormat: Text.PlainText
                                                    text: pill.inL && !cell.weekFirst ? ""
                                                        : (!cell.two && !pill.ev.allDay && !pill.ev.banded && pill.ev.start && cell.width > 100 && !pill.inL
                                                           ? (Theme.mxBleed ? CL.timeLabel(CL.minutesOf(pill.ev.start), win.use12h).replace(/:00 (AM|PM)$/, " $1") : pill.ev.start) + " " : "")
                                                          + (pill.ev.source === "reminders" ? "⏰ " : "") + pill.ev.title
                                                    color: pill.ev.done ? Theme.swaTextLabel : Theme.swaTextValue
                                                    font.family: Theme.fUi
                                                    font.pixelSize: Theme.tCaption
                                                    font.weight: pill.span || pill.ev.allDay || cell.two ? Font.DemiBold : Font.Normal
                                                    font.strikeout: !!pill.ev.done
                                                    elide: Text.ElideRight
                                                }
                                                HoverHandler { id: pillHov; cursorShape: win.canMove(pill.ev) ? Qt.OpenHandCursor : Qt.PointingHandCursor }
                                                Rectangle { anchors.fill: parent; radius: 5; color: "transparent"; border.width: pillHov.hovered ? Theme.hair : 0; border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(pill.c, Theme.aFocus)) : Theme.soften(pill.c, Theme.aFocus) }
                                                // ReleaseWithinBounds = an exclusive grab (as in CalTimeGrid): the day cell's own handlers
                                                // underneath must not also fire (a right-click showed the DAY menu over the event's)
                                                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds
                                                             onTapped: { win.pickDay(cell.cy, cell.cm, cell.cd); win.chooseEvent(pill.ev); }
                                                             onDoubleTapped: { win.pickDay(cell.cy, cell.cm, cell.cd); win.openEdit(pill.ev); } }
                                                Rectangle { anchors.fill: parent; radius: 5; color: "transparent"; visible: win.chosenKey === pill.ev.id + "|" + (pill.ev.occ || pill.ev.iso)
                                                            border.width: 2; border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaRingInk, Theme.aFocus)) : Theme.soften(Theme.swaRingInk, Theme.aFocus) }
                                                TapHandler { acceptedButtons: Qt.RightButton; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: win.openEventMenu(pill.ev) }
                                                DragHandler {
                                                    id: pillDrag
                                                    target: null
                                                    dragThreshold: 8
                                                    enabled: win.canMove(pill.ev)
                                                    onActiveChanged: pillDrag.active ? win.beginDrag(pill.ev, pillDrag.centroid.scenePosition) : win.endDrag(pillDrag.centroid.scenePosition)
                                                    onCentroidChanged: if (pillDrag.active) win.dragPos = pillDrag.centroid.scenePosition
                                                }
                                            }
                                        }
                                        // what did not fit: "+3 more" as the last row (opens the day)
                                        Text {
                                            visible: cell.dayEv.length > cell.nShow
                                            x: Theme.s3 + 2; y: cell.nShow * cell.step
                                            height: 16
                                            verticalAlignment: Text.AlignVCenter
                                            renderType: Theme.textCrisp
                                            textFormat: Text.PlainText
                                            text: qsTr("+%1 more").arg(cell.dayEv.length - cell.nShow)
                                            color: moreHov.hovered ? Theme.swaAccInk : Theme.swaTextSoft
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tCaption
                                            font.weight: Font.DemiBold
                                            HoverHandler { id: moreHov; cursorShape: Qt.PointingHandCursor }
                                            TapHandler { onTapped: { win.pickDay(cell.cy, cell.cm, cell.cd); win.view = "day"; } }
                                        }
                                    }
                                    // how full the day is, before a word of it is read: a hairline along the cell's foot, longer and
                                    // brighter in four steps. An empty day has none, so a free week is a dark row
                                    Rectangle {
                                        id: loadBar
                                        readonly property int lv: win.known(cell.ciso) ? CA.loadLevel(cell.dayEv.length) : 0
                                        visible: lv > 0 && cell.room > 0
                                        x: 6; y: cell.height - 3
                                        width: Math.round((cell.width - 12) * lv / 4); height: 2; radius: 1
                                        opacity: cell.inMonth ? 1 : 0.45
                                        gradient: Gradient { orientation: Gradient.Horizontal
                                            GradientStop { position: 0; color: Theme.wineLine }      // (the today pool's colour was too dark for a 2 px line)
                                            GradientStop { position: 1; color: Theme.soften(Theme.swaIcePrime, 0.14 + 0.14 * loadBar.lv) } }
                                    }
                                    HoverHandler { id: cellHov }
                                    TapHandler {
                                        id: rfTap3
                                        onTapped: { win.keyNav = false; win.pickDay(cell.cy, cell.cm, cell.cd); win.takeKeys(); }
                                        onDoubleTapped: { win.pickDay(cell.cy, cell.cm, cell.cd); win.openNew(); }
                                    }
                                    TapHandler { acceptedButtons: Qt.RightButton
                                        onTapped: { win.takeKeys(); win.openDayMenu(cell.cy, cell.cm, cell.cd); } }
                                } }
                            }
                        }
                    }
                }

                // WEEK and DAY
                // built when it is shown (settings-freeze-1212); the hours it was scrolled to are kept for the same days
                PageLoader {
                    seedPass: 1
                    anchors.fill: parent
                    anchors.margins: midHost.padX; anchors.topMargin: midHost.padTop
                    active: (win.view === "week" || win.view === "day") && !win.searching; visible: active
                    sourceComponent: CalTimeGrid {
                    id: timeGrid
                    Component.onCompleted: if (win.gridAt.days === timeGrid.days) timeGrid.startAt = win.gridAt.y
                    onScrollYChanged: win.gridAt = { days: timeGrid.days, y: timeGrid.scrollY }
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
                    canMoveDay: win.canMove
                    notesOf: win.notesOnIso
                    lostOf: win.lost
                    weekLabel: qsTr("W%1").arg(win.isoWeek(win.selYear, win.selMonth, win.selDay))
                    tz2Abbr: win.tz2.abbr || ""
                    tz2Offset: win.tz2.offset || 0
                    zoneAbbr: win.zone.abbr || ""
                    onEventTapped: function (ev) { win.chooseEvent(ev); }
                    onEventOpened: function (ev) { win.openEdit(ev); }
                    chosenKey: win.chosenKey
                    onEventMenu: function (ev) { win.openEventMenu(ev); }
                    onDayTapped: function (iso) { win.pickIso(iso); win.takeKeys(); }
                    onDayDoubleTapped: function (iso) { win.pickIso(iso); win.view = "day"; }
                    onCreateRequested: function (iso, s, e) { win.openNewAt(iso, s, e); }
                    onCreateAllDay: function (iso) { var p = win.isoParts(iso); win.openNewAllDay(p[0], p[1], p[2]); }
                    onSlotMenu: function (iso, min) {
                        var p = win.isoParts(iso);
                        win.pickIso(iso);
                        Menu.openAtPointer([{ label: qsTr("New event at %1").arg(CL.timeLabel(min, win.use12h)), icon: "plus",
                                              action: function () { win.openNewAt(iso, min, min + (win.prefs.defaultLen || 60)); } },
                                            { label: qsTr("New all-day event"), icon: "sun", action: function () { win.openNewAllDay(p[0], p[1], p[2]); } },
                                            { label: qsTr("Quick add…"), icon: "pen", hint: "Q", action: function () { win.openQuick(); } },
                                            { separator: true },
                                            { label: win.view === "week" ? qsTr("Day view") : qsTr("Week view"), icon: "grid",
                                              action: function () { win.view = win.view === "week" ? "day" : "week"; } }],
                                           null, Qt.formatDate(new Date(p[0], p[1], p[2]), "ddd d MMM"), 0, 0);
                    }
                    onEventMoved: function (ev, iso, s) { win.reschedule(ev, iso, s); }
                    onEventResized: function (ev, endMin) { win.reschedule(ev, ev.iso, CL.minutesOf(ev.start), endMin); }
                    onEventMovedDay: function (ev, iso) { var p = win.isoParts(iso); win.moveEvent(ev, p[0], p[1], p[2]); }
                }
                }

                // YEAR: twelve months, each day washed by how busy it is
                GridLayout {
                    id: yearGrid
                    x: midHost.padX; y: midHost.padTop
                    // as big as the centre, but only while it shows: the day panel comes and goes with the view, and each time the hidden
                    // year (500 days) was laid out again at the new size, 50 to 100 ms in one frame (settings-freeze-1212)
                    function fit() {
                        if (!yearGrid.visible) return;
                        midRow.ensurePolished();                 // the panel's place first, so the year takes its size once
                        yearGrid.width = midHost.width - 2 * midHost.padX; yearGrid.height = midHost.height - midHost.padTop - midHost.padX;
                    }
                    onVisibleChanged: { yearGrid.shown = 0; Qt.callLater(yearGrid.fit); }
                    // and drawn two months per frame: all twelve in one frame held the next one up for 80 ms each time the year came back
                    property int shown: 0
                    FrameAnimation { running: yearGrid.visible && yearGrid.shown < 12; onTriggered: yearGrid.shown += 2 }
                    Connections { target: midHost; function onWidthChanged() { Qt.callLater(yearGrid.fit); } function onHeightChanged() { Qt.callLater(yearGrid.fit); } function onPadTopChanged() { Qt.callLater(yearGrid.fit); } }
                    visible: win.view === "year" && !win.searching
                    property int built: 0
                    // what the twelve months show. It follows the calendar only while the year is on screen: hidden, every step to
                    // another year re-did all 504 days of it for nothing (settings-freeze-1212)
                    property int year: 0
                    property string day: ""
                    property var counts: ({})
                    property int most: 1
                    readonly property var months: {          // T-0265: how many events each month of it has
                        var out = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
                        for (var k in yearGrid.counts) if (k.slice(0, 5) === yearGrid.year + "-") out[Number(k.slice(5, 7)) - 1] += yearGrid.counts[k];
                        return out;
                    }
                    readonly property bool follow: yearGrid.visible
                    Binding { target: yearGrid; property: "year"; value: win.selYear; when: yearGrid.follow; restoreMode: Binding.RestoreNone }
                    Binding { target: yearGrid; property: "day"; value: win.selIso; when: yearGrid.follow; restoreMode: Binding.RestoreNone }
                    Binding { target: yearGrid; property: "counts"; value: win.yearCounts; when: yearGrid.follow; restoreMode: Binding.RestoreNone }
                    Binding { target: yearGrid; property: "most"; value: win.yearMax; when: yearGrid.follow; restoreMode: Binding.RestoreNone }
                    BuildPace { id: yearPace; on: yearGrid.visible && yearGrid.built < 12 }
                    columns: width > 900 ? 4 : 4
                    rowSpacing: Theme.s4
                    columnSpacing: Theme.s5
                    WheelHandler {
                        property real acc: 0
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: function (ev) {
                            acc += ev.angleDelta.y;
                            if (acc >= 120) { acc = 0; win.shift(-1); }
                            else if (acc <= -120) { acc = 0; win.shift(1); }
                            ev.accepted = true;
                        }
                    }
                    Repeater {
                        model: 12
                        Loader {
                            id: ymHost
                            readonly property int seedPass: 1
                            asynchronous: true
                            required property int index
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredWidth: 10
                            Layout.preferredHeight: 10
                            // one month after the other, and kept once built (settings-freeze-1212)
                            active: ymHost.index < yearGrid.built || (ymHost.index === yearGrid.built && yearGrid.visible && yearPace.up)
                            onLoaded: if (ymHost.index === yearGrid.built) yearGrid.built++
                            sourceComponent: CalMiniMonth {
                            id: ym
                            host: win; hostRank: 1
                            readonly property int index: ymHost.index
                            visible: ym.index < yearGrid.shown
                            viewYear: yearGrid.year
                            viewMonth: ym.index
                            showNav: false
                            titleBig: true
                            fill: Theme.mxBleed
                            note: win.yearUnread || yearGrid.year !== win.selYear ? (win.yearFault !== "" ? qsTr("not read") : yearAsk.slow ? qsTr("reading…") : "")
                                : Theme.mxBleed && yearGrid.months[ym.index] > 0 ? (yearGrid.months[ym.index] === 1 ? qsTr("1 event") : qsTr("%1 events").arg(yearGrid.months[ym.index])) : ""
                            weekStart: win.weekStart
                            todayIso: win.todayIso
                            selIso: yearGrid.day
                            heat: function (iso) { return yearGrid.counts[iso] || 0; }
                            heatMax: yearGrid.most
                            onPicked: function (y, m, d) { win.pickDay(y, m, d); }
                            onDoublePicked: function (y, m, d) { win.pickDay(y, m, d); win.view = "day"; }
                            onTitleTapped: { win.pickDay(win.selYear, ym.index, 1); win.view = "month"; }
                        }
                        }
                    }
                }

                // AGENDA and SEARCH RESULTS
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: midHost.padX; anchors.topMargin: midHost.padTop
                    visible: win.view === "agenda" || win.searching
                    spacing: Theme.s3
                    RowLayout {
                        visible: win.searching
                        Layout.fillWidth: true
                        Layout.leftMargin: Theme.s2
                        spacing: Theme.s4
                        AppCap {
                            Layout.fillWidth: true
                            label: win.searchFault !== "" ? qsTr("“%1” was not searched").arg(win.query.trim())
                                 : win.searchBusy ? qsTr("Searching…")
                                 : win.found.length === 1 ? qsTr("1 result for “%1”").arg(win.query.trim())
                                 : qsTr("%1 results for “%2”").arg(win.found.length).arg(win.query.trim())
                        }
                        Text {
                            visible: win.searchCut
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: qsTr("showing the first %1").arg(win.found.length)
                            color: Theme.swaTextLabel
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption + 1
                        }
                        Ghost { mark: qsTr("Clear"); onTapped: win.clearSearch() }
                    }
                    LateSheet {                     // T-0304: built when it is looked at, or once the window is there
                        place: 1
                        want: win.view === "agenda" || win.searching
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        sourceComponent: CalAgenda {
                        events: win.searching ? win.found : win.agendaEvents()
                        todayIso: win.todayIso
                        tomorrowIso: win.tomorrowIso()
                        dimBefore: win.searching ? win.todayIso : ""
                        ap: win.use12h
                        colourOf: win.colourOf
                        lostLine: win.searching || !win.lost(win.stageDays[1]) && !win.lost(win.stageDays[0]) ? ""
                                : win.lost(win.selIso) ? qsTr("These days were not read. There may be more on them.")
                                : qsTr("Read up to %1. What comes after that is not known.").arg(Qt.formatDate(new Date(win.readB + "T12:00"), "dddd d MMMM"))
                        emptyTitle: win.searching ? (win.searchBusy ? qsTr("Searching…") : win.searchFault !== "" ? qsTr("The search did not work.") : qsTr("No events match."))
                                                  : !win.stageKnown ? (win.readFault !== "" ? qsTr("Your events could not be read.") : rangeAsk.slow ? qsTr("Reading your events…") : "")
                                                  : qsTr("Nothing in the next three months.")
                        emptyHint: win.searching && win.searchFault !== "" ? win.searchFault + ". " + qsTr("Press Enter in the search field to try again.")
                                 : !win.searching && !win.stageKnown ? "" : win.searching ? qsTr("Title, place, notes, category and calendar name are searched, hidden calendars included.")
                                                 : qsTr("Press N for a new event, or Q to type one in plain words.")
                        onEventTapped: function (ev) { win.chooseEvent(ev); }
                    onEventOpened: function (ev) { win.openEdit(ev); }
                    chosenKey: win.chosenKey
                        onEventMenu: function (ev) { win.openEventMenu(ev); }
                        onDayTapped: function (iso) { win.searching ? (win.clearSearch(), win.pickIso(iso), win.view = "day") : win.pickIso(iso); }
                    }
                    }
                }
            }

            // ── the chosen day + what is next (month and year views: the other views ARE the day) ──
            Item {
                id: dayHost
                // (T-0218: under the black glass beside the day's hours and the agenda too, whose one column left half the window empty)
                visible: (win.view === "month" || win.view === "year" || (Theme.mxBleed && win.view !== "week")) && !win.searching && win.width >= 900
                readonly property int w: win.width < 1100 ? 222 : win.width < 1500 ? 272 : win.width < 1800 ? 320 : 372          // T-0265: it grows with the window
                Layout.preferredWidth: dayHost.w
                Layout.maximumWidth: dayHost.w
                Layout.fillHeight: true
                // T-0218: the chosen day is one card of the Board's, level with the view beside it
                BoardFrame {
                    id: dayFrame
                    anchors.fill: parent
                    pool: false
                    title: qsTr("Day")
                    note: win.dayPlace
                    noteColor: Theme.swaTextSoft
                }
                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: dayFrame.on ? Theme.s4 : 0
                    anchors.topMargin: dayFrame.on ? dayFrame.inset : 0
                    anchors.bottomMargin: dayFrame.on ? Theme.s4 : 0
                    anchors.rightMargin: Theme.s3 + (dayFrame.on ? Theme.s1 : 0)          // the rail ends at the window's clip: room for the ring of the quick-add field (T-0187)
                    spacing: Theme.s3
                    // the hero date (t0102): the chosen day, large, so the panel has one thing the eye goes to first. The numeral in
                    // the look's light, the weekday and the month beside it; on today, the time of day (the sun by day, the moon by
                    // night) with the clock, which follows the minute. The plum hairline under it is the one the mail stage and the
                    // notes page carry.
                    Item {
                        id: heroDate
                        Layout.fillWidth: true
                        readonly property bool big: Theme.mxBleed && win.width >= 1100          // T-0265: the one figure the window is led by
                        implicitHeight: heroDate.big ? 86 : 54
                        readonly property var day: new Date(win.selYear, win.selMonth, win.selDay)
                        readonly property bool today: win.isToday(win.selYear, win.selMonth, win.selDay)
                        readonly property bool byDay: win.now.getHours() >= 6 && win.now.getHours() < 18
                        Accessible.role: Accessible.StaticText
                        Accessible.name: Qt.locale().toString(heroDate.day, "dddd d MMMM yyyy") + (heroDate.today ? ", " + qsTr("Today") : "")
                        Text {
                            id: heroNum
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: String(win.selDay)
                            color: Theme.swaTextValue
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: heroDate.big ? Theme.tDisplay * 2 + Theme.s6 : Theme.tDisplay + Theme.s4
                            font.weight: Font.Light
                            y: heroDate.big ? -Theme.s3 : 0
                        }
                        Column {
                            anchors.left: heroNum.right; anchors.leftMargin: Theme.s4
                            anchors.right: parent.right
                            anchors.verticalCenter: heroNum.verticalCenter
                            anchors.verticalCenterOffset: heroDate.big && heroDate.today ? -Theme.s4 : 0
                            spacing: 1
                            // The weekday, and on today the clock at the panel's right edge. Every line is held to the panel's
                            // width: a long weekday, a long month or a 12-hour time is shortened, it never runs off the edge.
                            Item {
                                width: parent.width; height: heroDay.implicitHeight
                                Text {
                                    id: heroDay
                                    renderType: Theme.textCrisp
                                    width: parent.width - (heroClock.visible && !heroDate.big ? heroClock.width + Theme.s3 : 0)
                                    textFormat: Text.PlainText
                                    text: Qt.formatDate(heroDate.day, "dddd")
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUiTitle
                                    font.pixelSize: heroDate.big ? Theme.tHead + Theme.s1 : Theme.tHead
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                // beside the weekday, or (the large figure) on a line of its own under the month
                                Row {
                                    id: heroClock
                                    visible: heroDate.today
                                    x: heroDate.big ? 0 : parent.width - width
                                    y: heroDate.big ? heroDay.height + heroMonth.height + Theme.s2 : Math.round((heroDay.height - height) / 2)
                                    spacing: Theme.s2
                                    SetGlyph { mx: Theme.mx; anchors.verticalCenter: parent.verticalCenter; name: heroDate.byDay ? "sun" : "moon"; size: 12; color: Theme.swaAccInk }
                                    Text {
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: CL.timeLabel(win.now.getHours() * 60 + win.now.getMinutes(), win.use12h)
                                        color: Theme.swaAccInk
                                        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption + 1; font.weight: Font.DemiBold
                                    }
                                }
                            }
                            Row {
                                id: heroMonth
                                width: parent.width
                                spacing: Theme.s2
                                Text {
                                    renderType: Theme.textCrisp
                                    width: Math.min(implicitWidth, heroMonth.width - (heroToday.visible ? heroToday.width + heroMonth.spacing : 0))
                                    textFormat: Text.PlainText
                                    text: Qt.formatDate(heroDate.day, "MMMM yyyy")
                                    color: Theme.swaTextLabel
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                                    elide: Text.ElideRight
                                }
                                Text {
                                    id: heroToday
                                    visible: heroDate.today
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: "·  " + qsTr("Today")
                                    color: Theme.swaAccInk
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; font.weight: Font.DemiBold
                                }
                            }
                        }
                        Rectangle {
                            y: heroDate.height - 2
                            width: heroDate.width; height: 2; radius: 1
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.mxBleed ? Theme.wineLine : Theme.calTodayPool }
                                GradientStop { position: 0.45; color: Theme.mxBleed ? Theme.wineLine : Theme.swaTextLabel }
                                GradientStop { position: 1; color: Theme.soften(Theme.mxBleed ? Theme.wineLine : Theme.calTodayPool, 0) } }
                        }
                    }
                    Text {
                        visible: text.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: -Theme.s2
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: win.notesOn(win.selYear, win.selMonth, win.selDay).join("  ·  ")
                        color: Theme.swaIcePrime
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        elide: Text.ElideRight
                    }
                    // the chosen day as a drawing, midnight to midnight: what is taken, what is over, and a needle at now
                    CalStrip {
                        id: strip
                        Layout.fillWidth: true
                        readonly property var day: CA.dayStrip(win.selEvents())
                        spans: win.daySpans
                        lost: win.lost(win.selIso)
                        today: win.selIso === win.todayIso
                        at: CA.dayFrac(win.now.getTime())
                        ap: win.use12h
                        blockH: win.height >= 960 ? 40 : 26
                        Accessible.role: Accessible.StaticText
                        Accessible.name: strip.day.booked > 0 ? qsTr("%1 booked").arg(win.spanWords(strip.day.booked)) : win.dayUnread ? qsTr("not read") : qsTr("No timed events")
                    }
                    // the chosen day in one line: how many, how long (it stood under the headline of the summary strip)
                    Text {
                        id: dayLine
                        visible: win.selEvents().length > 0 && !win.dayUnread
                        Layout.fillWidth: true
                        Layout.topMargin: -Theme.s1
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: win.daySummary()
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    // next up: the one thing the clock is running toward (or that is running now), from any day on screen
                    Item {
                        id: hero
                        visible: win.nextEvent !== null
                        Layout.fillWidth: true
                        implicitHeight: Theme.mxBleed ? heroCol.implicitHeight + Theme.s5 + Theme.s3 : 46          // T-0218: the large reading, over its bar
                        readonly property bool live: win.nextEvent !== null && win.nextEvent.state === "now"
                        readonly property bool soon: win.nextEvent !== null && win.nextEvent.mins <= 60
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: heroWhen.text + ", " + heroWhat.text
                        Accessible.onPressAction: win.openNext()
                        Keys.onReturnPressed: win.openNext()
                        Keys.onEnterPressed: win.openNext()
                        Keys.onSpacePressed: win.openNext()
                        scale: heroTap.pressed ? 0.985 : 1
                        Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                        Rectangle {
                            visible: !Theme.mxBleed || heroHov.hovered || hero.activeFocus          // T-0218: no pool inside a framed card at rest
                            anchors.fill: parent; radius: Theme.mxBleed ? Theme.r1 : height / 2; antialiasing: true
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, heroHov.hovered ? 1 : hero.live || hero.soon ? 0.85 : 0.6) }
                                GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, heroHov.hovered ? 0.35 : 0.12) } }
                        }
                        FocusRing { anchors.fill: parent; radius: Theme.mxBleed ? Theme.r1 : height / 2; active: hero.activeFocus }
                        MbDot { x: Theme.mxBleed ? hero.width - width - Theme.s3 : Theme.s6; y: heroCol.y + 5; hollow: !hero.live; tone: "live" }
                        Column {
                            id: heroCol
                            anchors.left: parent.left; anchors.leftMargin: Theme.mxBleed ? 0 : Theme.s6 + 5 + Theme.s3
                            anchors.right: parent.right; anchors.rightMargin: Theme.s6
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: Theme.mxBleed ? -Theme.s2 : 0
                            spacing: 1
                            // T-0265: the time until it (or what is left of it) as the second figure of the card: large and thin, its
                            // units small beside it
                            AppCap { visible: Theme.mxBleed; width: parent.width; label: hero.live ? qsTr("Time left") : qsTr("Next in") }
                            Row {
                                id: heroFig
                                visible: Theme.mxBleed
                                spacing: Theme.s2
                                Repeater {
                                    model: win.nextEvent ? win.spanParts(win.nextEvent.mins) : []
                                    Row {
                                        id: figPart
                                        required property var modelData
                                        spacing: Theme.s1
                                        Text {
                                            id: figN
                                            renderType: Theme.textCrisp; textFormat: Text.PlainText
                                            text: String(figPart.modelData.n)
                                            color: Theme.swaTextValue
                                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.weight: Font.Light; font.pixelSize: Theme.tDisplay
                                        }
                                        Text {
                                            y: figN.baselineOffset - baselineOffset
                                            renderType: Theme.textCrisp; textFormat: Text.PlainText
                                            text: figPart.modelData.u + " "
                                            color: Theme.swaTextSoft
                                            font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                        }
                                    }
                                }
                            }
                            Text {
                                id: heroWhen
                                visible: !Theme.mxBleed
                                width: parent.width
                                textFormat: Text.PlainText
                                text: !win.nextEvent ? "" : hero.live ? qsTr("Now · %1 left").arg(win.spanWords(win.nextEvent.mins)) : qsTr("Next in %1").arg(win.spanWords(win.nextEvent.mins))
                                color: Theme.mxBleed ? Theme.swaTextValue : Theme.swaTextSoft
                                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.weight: Theme.mxBleed ? Theme.swaHeroW(Font.DemiBold) : Font.DemiBold
                                font.pixelSize: Theme.mxBleed ? Theme.tTitle : Theme.tCaption
                                fontSizeMode: Theme.mxBleed ? Text.HorizontalFit : Text.FixedSize; minimumPixelSize: Theme.tBody          // a longer word gives size, not letters
                                elide: Text.ElideRight; renderType: Theme.textCrisp
                            }
                            Text {
                                id: heroWhat
                                width: parent.width
                                textFormat: Text.PlainText
                                text: !win.nextEvent ? "" : (Theme.mxBleed ? "" : CL.timeLabel(CL.minutesOf(win.nextEvent.ev.start), win.use12h) + "  ·  ") + win.nextEvent.ev.title
                                color: Theme.swaTextValue
                                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                                elide: Text.ElideRight; renderType: Theme.textCrisp
                            }
                            Text {
                                visible: Theme.mxBleed
                                width: parent.width
                                textFormat: Text.PlainText
                                text: win.nextEvent ? win.rowLine(win.nextEvent.ev, win.nextEvent.ev.iso !== win.todayIso) : ""
                                color: Theme.swaTextSoft
                                font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight; renderType: Theme.textCrisp
                            }
                        }
                        // the last hour before it, or the part of it that is gone
                        MbBar {
                            visible: Theme.mxBleed
                            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                            anchors.leftMargin: Theme.s2; anchors.rightMargin: Theme.s2; anchors.bottomMargin: Theme.s1
                            meter: true; trackH: 3; height: 3
                            value: win.nextEvent && (hero.live || hero.soon) ? win.nextEvent.frac : 0
                        }
                        Rectangle {
                            visible: !Theme.mxBleed && width > 0 && (hero.live || hero.soon)
                            x: hero.radiusX; y: parent.height - 3
                            readonly property real room: parent.width - 2 * hero.radiusX
                            width: win.nextEvent ? Math.round(room * win.nextEvent.frac) : 0; height: 2; radius: 1
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.soften(Theme.swaIcePrime, 0.1) }
                                GradientStop { position: 1; color: Theme.swaIcePrime } }
                        }
                        readonly property real radiusX: height / 2
                        HoverHandler { id: heroHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { id: heroTap; onTapped: win.openNext() }
                    }
                    // quick add, in plain words, with what it understood under it
                    SetField {
                        id: draftField
                        Layout.fillWidth: true
                        FieldMenu { target: parent.inputItem }
                        placeholder: qsTr("Add: Lunch tomorrow 12:30 #work")
                        onEdited: function (t) { win.setQuick(t); }
                        onAccepted: win.commitQuick()
                        Keys.onEscapePressed: { draftField.text = ""; win.setQuick(""); win.takeKeys(); }
                    }
                    Text {
                        visible: draftField.text.length > 0 && win.quickPreview.length > 0 && !win.quickOpen
                        Layout.fillWidth: true
                        Layout.topMargin: -Theme.s2
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: (win.quickOk ? "→  " : "") + win.quickPreview
                        color: win.quickOk ? Theme.swaIcePrime : Theme.swaWarnMi
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Flickable {
                        id: dayFlick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: evCol.height
                        boundsBehavior: Flickable.StopAtBounds
                        // a list longer than the rail runs out softly at its foot instead of being cut there
                        readonly property bool more: dayFlick.contentHeight - dayFlick.contentY - dayFlick.height > 1
                        layer.enabled: dayFlick.more
                        layer.effect: MultiEffect { maskEnabled: true; maskSource: dayMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
                        Column {
                            id: evCol
                            width: parent.width
                            spacing: 4
                            Repeater {
                                model: win.selEvents()
                                delegate: DayRow {}
                            }
                            EmptyArt { visible: Theme.mxBleed && win.selEvents().length === 0 && !win.dayUnread; anchors.horizontalCenter: parent.horizontalCenter; name: "clock"; size: 120 }
                            Text {
                                renderType: Theme.textCrisp
                                visible: win.dayUnread ? win.lost(win.selIso) : win.selEvents().length === 0
                                width: parent.width
                                text: !win.dayUnread ? qsTr("Nothing on this day. Double-click it, press N, or type above.")
                                    : win.readFault !== "" ? qsTr("This day could not be read.") : rangeAsk.slow ? qsTr("Reading this day…") : qsTr("This day was not read. Choose it in the small month.")
                                color: Theme.swaTextLabel
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                                wrapMode: Text.WordWrap
                                topPadding: Theme.s2
                                bottomPadding: Theme.s2
                            }
                            // the holidays and days of note ahead: the name, and its day at the right. A tap goes to the day.
                            AppCap { ruled: true; visible: win.notesAhead.length > 0; label: qsTr("Upcoming holidays"); topPadding: Theme.s4; width: parent.width }
                            Repeater {
                                model: win.notesAhead
                                delegate: Item {
                                    id: noteRow
                                    required property var modelData
                                    readonly property bool noteAheadRow: true        // a tag: lets a probe find these rows
                                    readonly property var day: new Date(noteRow.modelData.y, noteRow.modelData.m, noteRow.modelData.d)
                                    width: evCol.width
                                    height: Math.max(26, noteName.height + Theme.s3)
                                    Accessible.role: Accessible.Button
                                    Accessible.name: noteRow.modelData.names.join(", ") + ", " + Qt.locale().toString(noteRow.day, "dddd d MMMM")
                                    Accessible.onPressAction: win.pickIso(noteRow.modelData.iso)
                                    Rectangle {
                                        anchors.fill: parent; radius: Theme.r1
                                        color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                                        opacity: noteHov.hovered ? 1 : 0
                                        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                                    }
                                    Text {
                                        id: noteName
                                        x: Theme.s3
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 2 * Theme.s3 - noteDay.width - Theme.s4
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: noteRow.modelData.names.join("  ·  ")
                                        color: Theme.swaIcePrime
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tLabel
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        id: noteDay
                                        anchors.right: parent.right; anchors.rightMargin: Theme.s3
                                        anchors.baseline: noteName.baseline
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: noteRow.modelData.inDays === 1 ? qsTr("Tomorrow") : Qt.locale().toString(noteRow.day, "ddd d MMM")
                                        color: Theme.swaTextSoft
                                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                                        font.pixelSize: Theme.tCaption
                                    }
                                    HoverHandler { id: noteHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: { win.pickIso(noteRow.modelData.iso); win.takeKeys(); } }
                                }
                            }
                            // what is next, from now (whatever day is chosen); beside the word, how much the week and the month hold
                            Item {
                                id: upHead
                                visible: win.upcomingElse.length > 0
                                // the counts stand beside the word where the rail is wide enough, under it where it is not
                                readonly property bool beside: width - upCap.width - Theme.s4 >= upCount.implicitWidth
                                width: parent.width; height: Theme.s4 + upCap.height + (upHead.beside || upCount.text === "" ? 0 : upCount.height)
                                AppCap { id: upCap; y: Theme.s4; label: qsTr("Upcoming"); width: Math.min(implicitWidth, parent.width) }
                                BoardRule {
                                    readonly property bool toCount: upHead.beside && upCount.text !== ""
                                    anchors.verticalCenter: upCap.verticalCenter
                                    x: upCap.width; width: Math.max(0, (toCount ? upCount.x : upHead.width) - x)
                                    fade: !toCount
                                }
                                Text {
                                    id: upCount
                                    visible: text !== ""
                                    x: upHead.beside ? parent.width - width : 0
                                    y: upHead.beside ? upCap.y + upCap.baselineOffset - baselineOffset : upCap.y + upCap.height
                                    width: Math.min(implicitWidth, parent.width)
                                    elide: Text.ElideRight
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: win.aheadLine
                                    color: Theme.swaTextSoft
                                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                                    font.pixelSize: Theme.tCaption
                                }
                            }
                            Repeater {
                                model: win.upcomingElse
                                delegate: DayRow { compact: true; showDate: true }
                            }
                        }
                    }
                    // T-0218: the chosen day in its week: how many hours each day has booked, wine into copper like every meter,
                    // the chosen day's letter bright. Drawn from the events already here; it moves only when they do
                    Item {
                        id: weekCard
                        visible: Theme.mxBleed && win.height >= 880          // lower than this the room belongs to what is coming up
                        Layout.fillWidth: true
                        implicitHeight: weekCap.height + Theme.s3 + weekCard.barH + Theme.s1 + Theme.typePx(14)
                        readonly property int barH: 40
                        readonly property real most: Math.max(1, Math.max.apply(null, win.weekHours))
                        readonly property bool known: win.known(win.weekDays[0].iso) && win.known(win.weekDays[6].iso)
                        readonly property real total: Math.round(win.weekHours.reduce(function (a, b) { return a + b; }, 0) * 10) / 10
                        Accessible.role: Accessible.StaticText
                        Accessible.name: weekCap.label + ", " + weekSum.text
                        AppCap { id: weekCap; label: qsTr("Week"); width: Math.min(implicitWidth, parent.width) }
                        BoardRule { anchors.verticalCenter: weekCap.verticalCenter; x: weekCap.width; width: Math.max(0, weekSum.x - x); fade: false }
                        Text {
                            id: weekSum
                            anchors.right: parent.right; anchors.verticalCenter: weekCap.verticalCenter
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: !weekCard.known ? (win.lost(win.weekDays[0].iso) || win.lost(win.weekDays[6].iso) ? qsTr("not read") : "") : weekCard.total > 0 ? qsTr("%1 h booked").arg(weekCard.total) : qsTr("No timed events")
                            color: Theme.swaTextSoft
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tCaption
                        }
                        Repeater {
                            model: 7
                            Item {
                                id: wkCol
                                required property int index
                                readonly property var day: win.weekDays[wkCol.index]
                                readonly property bool known: win.weekHours[wkCol.index] !== null
                                readonly property real hrs: wkCol.known ? win.weekHours[wkCol.index] : 0
                                readonly property bool sel: wkCol.day.iso === win.selIso
                                x: Math.round(wkCol.index * weekCard.width / 7); y: weekCap.height + Theme.s3
                                width: Math.round(weekCard.width / 7); height: weekCard.barH
                                Rectangle {
                                    visible: wkCol.known
                                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                                    width: Theme.s4; height: 2; radius: 1; color: Theme.mbTrk
                                }
                                Text {
                                    visible: win.lost(wkCol.day.iso)
                                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                                    text: "–"
                                    color: Theme.swaTextLabel
                                    font.family: Theme.swaNum; font.pixelSize: Theme.tLabel
                                }
                                Rectangle {
                                    visible: wkCol.hrs > 0
                                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                                    width: Theme.s4; height: Math.max(3, Math.round(parent.height * wkCol.hrs / weekCard.most)); radius: 2; antialiasing: true
                                    opacity: wkCol.sel ? 1 : 0.72
                                    gradient: Gradient {
                                        GradientStop { position: 0; color: Theme.meterCopper }
                                        GradientStop { position: 1; color: Theme.meterWine } }
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: parent.height + Theme.s1
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: Qt.locale().dayName(new Date(wkCol.day.y, wkCol.day.m, wkCol.day.d).getDay(), Locale.NarrowFormat)
                                    color: wkCol.sel ? Theme.swaTextValue : Theme.swaTextLabel
                                    font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: wkCol.sel ? Font.DemiBold : Font.Normal
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // the event being dragged, under the pointer
    Item {
        visible: !!win.dragEv
        z: 60
        readonly property point at: win.dragEv ? keyHost.mapFromItem(null, win.dragPos.x, win.dragPos.y) : Qt.point(0, 0)
        x: at.x + 10; y: at.y - 10
        width: Math.min(220, ghostTxt.implicitWidth + 24); height: 22
        SmoothRect { property color swaInk: Theme.swaFill(win.dragEv ? win.colourOf(win.dragEv) : Theme.swaAccInk, 0.55); SwaPool {}
            anchors.fill: parent; radius: 6
            color: Theme.mxBleed ? "transparent" : Theme.soften(win.dragEv ? win.colourOf(win.dragEv) : Theme.swaAccInk, 0.55)
            border.width: Theme.hair; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaTextValue, Theme.aBorder)
        }
        Text {
            id: ghostTxt
            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8
            verticalAlignment: Text.AlignVCenter
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: win.dragEv ? win.dragEv.title + (win.dragTargetIso.length ? "  →  " + Qt.formatDate(new Date(win.dragTargetIso + "T00:00"), "ddd d") : "") : ""
            color: Theme.swaTextValue
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
    }

    // the last change, with Undo (Ctrl+Z) for a few seconds
    Item {
        id: undoBar
        z: 70
        visible: opacity > 0.01
        opacity: win.undoData ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durOpen } }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s5
        width: undoRow.implicitWidth + 2 * Theme.s5
        height: 44
        SmoothRect { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
            anchors.fill: parent
            radius: 22
            color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
            border.width: Theme.hair
            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, Theme.aBorder)
        }
        RowLayout {
            id: undoRow
            anchors.centerIn: parent
            spacing: Theme.s4
            SetGlyph { mx: Theme.mx; name: "check"; size: 14; color: Theme.swaOkMi }
            Text {
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: win.undoText
                color: Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                Layout.maximumWidth: 420
                elide: Text.ElideRight
            }
            Ghost { compact: true; icon: "undo"; mark: qsTr("Undo"); onTapped: win.performUndo() }
            Item {
                implicitWidth: 20; implicitHeight: 20
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Dismiss undo")
                Accessible.onPressAction: { win.undoData = null; win.undoText = ""; }
                SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "x"; size: 12; color: ubX.hovered ? Theme.swaTextValue : Theme.swaTextSoft }
                HoverHandler { id: ubX; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: { win.undoData = null; win.undoText = ""; } }
            }
        }
    }

    // ── THE EDITOR (CalEditor.qml): every field of an event or reminder ──
    CalEditor { id: editor; app: win }
    CalZoneSheet { id: zoneSheet; app: win; onClosed: win.restoreKeys() }

    // T-0304: A SHEET IS BUILT AFTER THE WINDOW. The seven below, the agenda and their hundred buttons were built before the month could
    // be drawn, for people who open none of them. They come in once the days stand there; one that is asked for sooner is built on the
    // spot. `up` is what a sheet goes by: it turns true only when the sheet is there to see it, so it opens as it always did.
    QtObject {
        id: latePace
        property int up: 0
        property bool all: false
        readonly property var host: win
        readonly property int to: 8
        readonly property int rank: 9
        property Loader coming: null                // one sheet at a time: eight at once held the shell still for up to 0.1 s
        readonly property bool busy: latePace.coming !== null && latePace.coming.status === Loader.Loading
        Component.onCompleted: AppPolicy.fill(latePace)
    }
    component LateSheet: Loader {
        id: late
        required property int place
        required property bool want
        property bool asked: false                  // looked at once: it stays
        property bool up: false
        readonly property int seedPass: 1           // MbPool: the sheet stands where this Loader stands
        asynchronous: !late.want                    // nobody waits for it: a little per frame; asked for: now
        active: late.asked || latePace.up >= late.place
        onStatusChanged: if (late.status === Loader.Loading) latePace.coming = late
        onLoaded: late.up = late.want
        onWantChanged: { if (late.want) late.asked = true; late.up = late.want && late.item !== null; }
        Component.onCompleted: if (late.want) late.asked = true
    }
    // ══ SHEETS ═══════════════════════════════════════════════════════════
    // CALENDAR: make one, rename it, recolour it, delete it
    LateSheet { id: calSheetUiLate; place: 2; want: win.calSheet; anchors.fill: parent; z: 1000; sourceComponent: CalSheet {
        id: calSheetUi
        foot: calFoot
        shown: calSheetUiLate.up
        cardW: 440
        title: win.calEditId.length ? qsTr("Edit calendar") : qsTr("New calendar")
        subtitle: win.calEditId.length ? "" : qsTr("Keep work, family and travel apart: each has its own colour and can be shown or hidden.")
        onCancelled: win.calSheet = false
        onClosed: win.restoreKeys()
        Connections {
            target: calSheetUiLate
            function onUpChanged() {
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
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            AppCap { label: qsTr("Alerts") }
            AppSeg {
                small: true
                options: [{ value: false, label: qsTr("On") }, { value: true, label: qsTr("Muted") }]
                value: win.calMuted
                onSelected: function (v) { win.calMuted = v; }
            }
            Text {
                Layout.fillWidth: true
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: win.calMuted ? qsTr("its events stay on the calendar but never alert") : qsTr("its events alert as they are set")
                color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                elide: Text.ElideRight
            }
        }
        // what an event on it will look like
        Item {
            Layout.fillWidth: true
            implicitHeight: 28
            Rectangle { property color swaInk: Theme.swaFill(win.slotColour(win.calSlot), 0.26); SwaPool {}
                anchors.left: parent.left; anchors.right: parent.right
                height: 24; radius: 6
                color: Theme.mxBleed ? "transparent" : Theme.soften(win.slotColour(win.calSlot), 0.26)
                Rectangle { x: 0; y: 4; width: 3; height: parent.height - 8; radius: 1.5; color: win.slotColour(win.calSlot) }
                Text {
                    anchors.fill: parent; anchors.leftMargin: 10
                    verticalAlignment: Text.AlignVCenter
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: (win.calName.trim().length ? win.calName.trim() : qsTr("Calendar")) + "  ·  " + qsTr("an event looks like this")
                    color: Theme.swaTextValue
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
            textFormat: Text.PlainText
            text: win.calError
            color: Theme.swaDangerMi
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            wrapMode: Text.WordWrap
        }
        RowLayout {
            id: calFoot
            Layout.fillWidth: true
            spacing: Theme.s4
            Ghost {
                visible: win.calEditId.length > 0 && win.calEditId !== "my"
                mark: qsTr("Delete…"); danger: true
                onTapped: win.askDeleteCalendar(win.calEditId)
            }
            Item { Layout.fillWidth: true }
            Ghost { mark: qsTr("Cancel"); onTapped: win.calSheet = false }
            Ghost { mark: win.calEditId.length ? qsTr("Save") : qsTr("Create"); on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: win.saveCal() }
        }
    } }

    // SUBSCRIBE: a web calendar kept up to date; read-only here
    LateSheet { id: subUiLate; place: 3; want: win.subSheet; anchors.fill: parent; z: 1000; sourceComponent: CalSheet {
        id: subUi
        foot: subFoot
        shown: subUiLate.up
        cardW: 520
        // an account's calendar: its address belongs to the account (Settings > Online accounts), not to this sheet
        readonly property bool acct: { var c = win.subEditId.length ? win.calOf(win.subEditId) : null; return !!(c && c.sub && c.sub.account); }
        title: !win.subEditId.length ? qsTr("Subscribe to a calendar") : (acct ? qsTr("Account calendar") : qsTr("Subscription"))
        subtitle: win.subEditId.length ? "" : qsTr("Holidays, a team's fixtures, a shared calendar: paste its web address (webcal:// or https://, ending in .ics). Its events show here, read-only, and stay current.")
        onCancelled: win.subSheet = false
        onClosed: win.restoreKeys()
        Connections {
            target: subUiLate
            function onUpChanged() {
                if (win.subSheet) { subUrlField.text = win.subUrl; subNameField.text = win.subName; Qt.callLater(subUrlField.focusField); }
            }
        }
        AppCap { label: qsTr("Web address") }
        SetField {
            id: subUrlField
            Layout.fillWidth: true
            FieldMenu { target: parent.inputItem }
            placeholder: qsTr("webcal://example.com/holidays.ics")
            invalid: win.subErr.length > 0
            Component.onCompleted: inputItem.readOnly = Qt.binding(function () { return subUi.acct; })
            onEdited: function (t) { win.subUrl = t; win.subErr = ""; }
            onAccepted: win.saveSub()
        }
        AppCap { label: qsTr("Name") }
        SetField {
            id: subNameField
            Layout.fillWidth: true
            FieldMenu { target: parent.inputItem }
            placeholder: win.subEditId.length ? qsTr("Calendar name") : qsTr("Taken from the calendar if left empty")
            maximumLength: 60
            onEdited: function (t) { win.subName = t; win.subErr = ""; }
            onAccepted: win.saveSub()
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
                    chosen: win.subSlot === modelData
                    onPicked: win.subSlot = modelData
                }
            }
        }
        AppCap { label: qsTr("Refresh") }
        AppSeg {
            options: win.subIntervals
            value: win.subInterval
            onSelected: function (v) { win.subInterval = v; }
        }
        Text {
            visible: win.subStatus.length > 0
            Layout.fillWidth: true
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: win.subStatus
            color: win.subStatusBad ? Theme.swaWarnMi : Theme.swaTextSoft
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            wrapMode: Text.WordWrap
        }
        Text {
            visible: win.subErr.length > 0
            Layout.fillWidth: true
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: win.subErr
            color: Theme.swaDangerMi
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            wrapMode: Text.WordWrap
        }
        RowLayout {
            id: subFoot
            Layout.fillWidth: true
            spacing: Theme.s4
            Ghost {
                visible: win.subEditId.length > 0
                mark: subUi.acct ? qsTr("Remove…") : qsTr("Unsubscribe…"); danger: true
                onTapped: win.askUnsub(win.subEditId)
            }
            Ghost {
                visible: win.subEditId.length > 0
                mark: qsTr("Refresh now"); icon: "refresh"
                onTapped: win.refreshSub(win.subEditId)
            }
            Item { Layout.fillWidth: true }
            Ghost { mark: qsTr("Cancel"); onTapped: win.subSheet = false }
            Ghost {
                mark: win.subBusy ? qsTr("Checking…") : (win.subEditId.length ? qsTr("Save") : qsTr("Subscribe"))
                on: !Theme.mxBleed; primary: Theme.mxBleed
                enabled: !win.subBusy
                onTapped: win.saveSub()
            }
        }
    } }


    // EXPORT: an event, a calendar, the shown calendars, or everything; all dates, this month, or a range
    LateSheet { id: exSheetLate; place: 4; want: win.exOpen; anchors.fill: parent; z: 1000; sourceComponent: CalSheet {
        id: exSheet
        foot: exFoot
        shown: exSheetLate.up
        cardW: 540
        title: win.exScope === "event" ? qsTr("Export event") : qsTr("Export as .ics")
        subtitle: qsTr("A standard calendar file. Google Calendar, Apple Calendar, Outlook and Thunderbird all open it.")
        onCancelled: win.exOpen = false
        onClosed: win.restoreKeys()
        Connections {
            target: exSheetLate
            function onUpChanged() { if (win.exOpen) exPathField.text = win.exPath; }
        }
        Connections {
            target: win
            function onExPathChanged() { if (win.exOpen && exPathField.text !== win.exPath) exPathField.text = win.exPath; }
        }
        AppCap { label: qsTr("What") }
        Text {
            visible: win.exScope === "event"
            Layout.fillWidth: true
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: "“" + win.exEventTitle + "”"
            color: Theme.swaTextValue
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
            Text { renderType: Theme.textCrisp; text: "–"; color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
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
            textFormat: Text.PlainText
            text: win.exCount === 0 ? qsTr("Nothing to export for this choice.")
                : (win.exCount === 1 ? qsTr("1 event") : qsTr("%1 events").arg(win.exCount)) + (win.exWho.length ? "  ·  " + win.exWho : "")
            color: win.exCount === 0 ? Theme.swaWarnMi : Theme.swaTextSoft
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
            textFormat: Text.PlainText
            text: win.exErr.length > 0 ? win.exErr : win.exMsg
            color: win.exErr.length > 0 ? (win.exExists ? Theme.swaWarnMi : Theme.swaDangerMi) : Theme.swaOkMi
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            wrapMode: Text.WrapAnywhere
        }
        RowLayout {
            id: exFoot
            Layout.fillWidth: true
            spacing: Theme.s4
            Item { Layout.fillWidth: true }
            Ghost { mark: win.exDone ? qsTr("Close") : qsTr("Cancel"); onTapped: win.exOpen = false }
            Ghost { visible: win.exExists; mark: qsTr("Replace it"); danger: true; onTapped: win.doExport(true) }
            Ghost {
                visible: !win.exDone && !win.exExists
                mark: win.exBusy ? qsTr("Saving…") : qsTr("Export")
                on: !Theme.mxBleed; primary: Theme.mxBleed
                enabled: !win.exBusy && win.exCount !== 0 && win.exRangeOk
                onTapped: win.doExport(false)
            }
        }
    } }

    // IMPORT: a file, what is in it, and which calendar it goes into
    LateSheet { id: imSheetLate; place: 5; want: win.imOpen; anchors.fill: parent; z: 1000; sourceComponent: CalSheet {
        id: imSheet
        foot: imFoot
        shown: imSheetLate.up
        cardW: 540
        title: qsTr("Import a calendar file")
        subtitle: qsTr("Choose an .ics file, or drop one on this window. Events already imported are skipped, so importing twice is safe.")
        onCancelled: win.imOpen = false
        onClosed: win.restoreKeys()
        Connections {
            target: imSheetLate
            function onUpChanged() { if (win.imOpen) { imPathField.text = win.imPath; Qt.callLater(imPathField.focusField); } }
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
            textFormat: Text.PlainText
            text: win.imErr
            color: Theme.swaDangerMi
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
                textFormat: Text.PlainText
                text: win.imPrev ? ((win.imPrev.count === 1 ? qsTr("1 event") : qsTr("%1 events").arg(win.imPrev.count))
                      + (win.imPrev.duplicates ? "  ·  " + qsTr("%1 already here").arg(win.imPrev.duplicates) : "")
                      + (win.imPrev.repeating ? "  ·  " + qsTr("%1 repeat").arg(win.imPrev.repeating) : "")) : ""
                color: Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                font.weight: Font.DemiBold
            }
            Text {
                visible: win.imPrev && win.imPrev.sample && win.imPrev.sample.length > 0
                Layout.fillWidth: true
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: win.imPrev && win.imPrev.sample ? win.imPrev.sample.join("  ·  ") : ""
                color: Theme.swaTextSoft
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
            textFormat: Text.PlainText
            text: win.imMsg
            color: Theme.swaOkMi
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            wrapMode: Text.WordWrap
        }
        RowLayout {
            id: imFoot
            Layout.fillWidth: true
            spacing: Theme.s4
            Item { Layout.fillWidth: true }
            Ghost { mark: win.imDone ? qsTr("Close") : qsTr("Cancel"); onTapped: win.imOpen = false }
            Ghost {
                visible: !win.imDone
                mark: win.imBusy ? qsTr("Importing…") : qsTr("Import")
                on: !Theme.mxBleed; primary: Theme.mxBleed
                enabled: !!win.imPrev && win.imPrev.count > 0 && !win.imBusy
                onTapped: win.doImport()
            }
        }
    } }

    // SETTINGS: how the calendar looks and where the week begins
    LateSheet { id: prefUiLate; place: 6; want: win.prefSheet; anchors.fill: parent; z: 1000; sourceComponent: CalSheet {
        id: prefUi
        foot: prefFoot
        shown: prefUiLate.up
        cardW: Theme.mxBleed ? 620 : 520
        title: qsTr("Calendar settings")
        onCancelled: win.prefSheet = false
        onClosed: win.restoreKeys()
        FormRow {
            label: qsTr("Week starts on")
            AppSeg {
                options: [{ value: "auto", label: qsTr("Follow language") }, { value: "mon", label: qsTr("Monday") }, { value: "sun", label: qsTr("Sunday") }]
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
            label: qsTr("Days of note")
            AppSeg {
                options: [{ value: true, label: qsTr("Show") }, { value: false, label: qsTr("Hide") }]
                value: !!win.prefs.holidays
                onSelected: function (v) { win.savePrefs({ holidays: v }); }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: qsTr("holidays, clock changes, seasons")
                color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                elide: Text.ElideRight
            }
        }
        FormRow {
            label: qsTr("Second time zone")
            Ghost {
                icon: "globe"
                mark: win.prefs.tz2 ? win.tzCity(win.prefs.tz2) + (win.tz2.abbr ? "  (" + win.tz2.abbr + ")" : "") : qsTr("None")
                on: !!win.prefs.tz2
                onTapped: {
                    var rows = [{ label: qsTr("None"), icon: "x", action: function () { win.savePrefs({ tz2: "" }); } }, { separator: true }];
                    for (var i = 0; i < win.zones.length; i++) {
                        if (win.zones[i] === win.zone.name) continue;
                        rows.push({ label: win.tzCity(win.zones[i]) + "  ·  " + win.zones[i].split("/")[0], icon: "globe",
                                    action: (function (z) { return function () { win.savePrefs({ tz2: z }); }; })(win.zones[i]) });
                    }
                    Menu.openAtPointer(rows, null, qsTr("Second time zone"), 0, 0);
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: qsTr("beside the hours in Week and Day")
                color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                elide: Text.ElideRight
            }
        }
        FormRow {
            label: qsTr("New events alert")
            Ghost {
                icon: "bell"
                mark: win.prefs.defaultAlert >= 0 ? win.alertLabel(win.prefs.defaultAlert) : qsTr("No alert")
                on: win.prefs.defaultAlert >= 0
                onTapped: {
                    var rows = [{ label: qsTr("No alert"), icon: "x", action: function () { win.savePrefs({ defaultAlert: -1 }); } }];
                    for (var i = 0; i < win.alertChoices.length; i++)
                        rows.push({ label: win.alertLabel(win.alertChoices[i]), icon: "bell",
                                    action: (function (m) { return function () { win.savePrefs({ defaultAlert: m }); }; })(win.alertChoices[i]) });
                    Menu.openAtPointer(rows, null, qsTr("Default alert"), 0, 0);
                }
            }
        }
        FormRow {
            label: qsTr("New events last")
            AppSeg {
                small: true
                options: [{ value: 30, label: "30 min" }, { value: 45, label: "45 min" }, { value: 60, label: "1 h" },
                          { value: 90, label: "1½ h" }, { value: 120, label: "2 h" }]
                value: win.prefs.defaultLen
                onSelected: function (v) { win.savePrefs({ defaultLen: v }); }
            }
        }
        FormRow {
            label: qsTr("Week and day open at")
            Ghost { mark: "−"; tip: qsTr("Earlier start hour"); onTapped: win.savePrefs({ dayStartHour: (win.prefs.dayStartHour + 23) % 24 }) }
            Text {
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: CL.hourLabel(win.prefs.dayStartHour, win.use12h)
                color: Theme.swaTextValue
                font.family: Theme.swaNum
                font.pixelSize: Theme.tHead
                font.features: ({ "tnum": 1 })
            }
            Ghost { mark: "+"; tip: qsTr("Later start hour"); onTapped: win.savePrefs({ dayStartHour: (win.prefs.dayStartHour + 1) % 24 }) }
        }
        Text {
            Layout.fillWidth: true
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: qsTr("This machine's time zone: %1%2. The window reopens on the view you leave it on.")
                  .arg(win.tzCity(win.zone.name) || "?").arg(win.zone.abbr ? " (" + win.zone.abbr + ")" : "")
            color: Theme.swaTextLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            wrapMode: Text.WordWrap
        }
        RowLayout {
            id: prefFoot
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            Ghost { mark: qsTr("Done"); on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: win.prefSheet = false }
        }
    } }

    // QUICK ADD: one line of plain words, and what it will make before it is made
    LateSheet { id: quickSheetLate; place: 7; want: win.quickOpen; anchors.fill: parent; z: 1000; sourceComponent: CalSheet {
        id: quickSheet
        foot: quickFoot
        shown: quickSheetLate.up
        cardW: 560
        title: qsTr("Quick add")
        subtitle: qsTr("Type it the way you would say it: “Dentist fri 3pm @Main St #health”, “Standup every weekday 9:30”, “Ski trip jan 10-14”.")
        onCancelled: win.quickOpen = false
        onClosed: win.restoreKeys()
        Connections {
            target: quickSheetLate
            function onUpChanged() { if (win.quickOpen) { quickField.text = win.quickText; Qt.callLater(quickField.focusField); } }
        }
        Connections {
            target: win
            function onQuickTextChanged() { if (win.quickText === "") quickField.text = ""; }      // added: the line is empty again
        }
        SetField {
            id: quickField
            Layout.fillWidth: true
            FieldMenu { target: parent.inputItem }
            placeholder: qsTr("What, when, @where, #category")
            onEdited: function (t) { win.setQuick(t); }
            onAccepted: win.commitQuick()
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetGlyph { mx: Theme.mx; visible: win.quickPreview.length > 0; name: win.quickOk ? "cal" : "info"; size: 14; color: win.quickOk ? Theme.swaIcePrime : Theme.swaWarnMi }
            Text {
                Layout.fillWidth: true
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: win.quickPreview.length ? win.quickPreview : qsTr("On %1 unless you say a day.").arg(Qt.formatDate(new Date(win.selYear, win.selMonth, win.selDay), "ddd d MMM"))
                color: win.quickPreview.length ? (win.quickOk ? Theme.swaTextValue : Theme.swaWarnMi) : Theme.swaTextLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                wrapMode: Text.WordWrap
            }
        }
        RowLayout {
            id: quickFoot
            Layout.fillWidth: true
            spacing: Theme.s4
            Item { Layout.fillWidth: true }
            Ghost { mark: qsTr("Cancel"); onTapped: win.quickOpen = false }
            Ghost { mark: qsTr("Open in editor"); enabled: win.quickOk; onTapped: win.quickToEditor() }
            Ghost { mark: qsTr("Add"); on: !Theme.mxBleed; primary: Theme.mxBleed; enabled: win.quickOk; onTapped: win.commitQuick() }
        }
    } }

    // KEYBOARD SHORTCUTS (?)
    LateSheet { id: keysUiLate; place: 8; want: win.keysSheet; anchors.fill: parent; z: 1000; sourceComponent: CalSheet {
        id: keysUi
        foot: keysFoot
        shown: keysUiLate.up
        cardW: Theme.mxBleed ? 740 : 640
        title: qsTr("Keyboard shortcuts")
        onCancelled: win.keysSheet = false
        onClosed: win.restoreKeys()
        GridLayout {
            Layout.fillWidth: true
            columns: 4
            columnSpacing: Theme.s5
            rowSpacing: Theme.s3
            Repeater {
                model: [["← → ↑ ↓", qsTr("Previous / next day, week")], ["PgUp PgDn", qsTr("Month back / on (Shift: year)")],
                        ["T  Home", qsTr("Today")], ["1 2 3 4 5", qsTr("Month, Week, Day, Agenda, Year")],
                        ["D W M Y A", qsTr("Day, Week, Month, Year, Agenda")],
                        ["N  Enter", qsTr("New event / open chosen")], ["Q", qsTr("Quick add in plain words")],
                        ["Tab", qsTr("Walk the day's events")], ["Del", qsTr("Delete the chosen event")],
                        ["Ctrl+D", qsTr("Duplicate the chosen event")], ["Ctrl+Z", qsTr("Undo the last change")],
                        ["/  Ctrl+F", qsTr("Search all events")], ["Ctrl+I / E", qsTr("Import / export .ics")],
                        ["Menu", qsTr("Menu for the day or event")], ["Ctrl+Enter", qsTr("Save in the editor")],
                        ["Esc", qsTr("Close the editor or a sheet")], ["Ctrl+P", qsTr("Print the view")], ["?", qsTr("This list")]]
                delegate: RowLayout {
                    required property var modelData
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    RoseFace {
                        plain: true; asField: true
                        Layout.preferredWidth: 96
                        implicitHeight: 24; radius: 6
                        color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
                        border.width: Theme.hair; border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                        Text { anchors.centerIn: parent; renderType: Theme.textCrisp; textFormat: Text.PlainText; text: modelData[0]; color: Theme.swaTextValue
                               font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption + 1 }
                    }
                    Text { Layout.fillWidth: true; renderType: Theme.textCrisp; textFormat: Text.PlainText; text: modelData[1]; color: Theme.swaTextSoft
                           font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight }
                }
            }
        }
        RowLayout {
            id: keysFoot
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            Ghost { mark: qsTr("Done"); on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: win.keysSheet = false }
        }
    } }

    property alias askSheet: ask             // the question sheet, for the harness test (CalDeepTest)
    AskSheet { id: ask; anchors.fill: parent; z: 90
        onShownChanged: if (!ask.shown) { if (win.dlg) editor.forceActiveFocus(); if (win.tells.length > 0) Qt.callLater(win.tellNext); } }
    PrintSheet { id: prn; anchors.fill: parent; z: 91
        onPrinted: function (m) { Quickshell.execDetached(["notify-send", "-a", "Calendar", qsTr("Print"), m]); win.takeKeys(); }
        onCancelled: win.restoreKeys() }
    // the first time the window opens: the bars and the list, then the month, then the day panel, each on its own frame. They went in
    // as one piece, which was 50 ms in one go (settings-freeze-1212). Last, so nothing before them changes its place
    // the masks of the two lists that can run on below the window (never drawn themselves; written here, outside every
    // layout). Each is a child of the list it masks, so the two wait on FirstFrame's shelf and come into the window
    // together: a mask that stood in the window while its list was still on the shelf was at times never drawn, and the
    // list with it (T-0187: the left rail came up empty in about one small window in four, off-screen)
    FootMask { id: railMask; parent: rail; width: rail.width; height: rail.height }
    FootMask { id: dayMask; parent: dayFlick; width: dayFlick.width; height: dayFlick.height }
    FirstFrame { slot: midHost; open: win.open }
    FirstFrame { slot: dayHost; open: win.open }
    // T-0265: one category as a line: its dot, its name, how many events, and under them its share of the fullest one
    component CatRow: Item {
        id: ct
        required property var modelData
        readonly property bool on: !win.catOff[ct.modelData]
        readonly property int n: win.categoryCount(ct.modelData)
        Layout.fillWidth: true
        implicitHeight: 27
        Accessible.role: Accessible.CheckBox
        Accessible.name: ct.modelData + ", " + (win.unread ? qsTr("not read") : ct.n === 1 ? qsTr("1 event") : qsTr("%1 events").arg(ct.n))
        Accessible.checked: ct.on
        Accessible.onPressAction: win.toggleCategory(ct.modelData)
        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: ctHov.hovered; pressed: ctTap.pressed }
        Rectangle {
            id: ctDot
            x: Theme.s5 + 4; y: 8
            width: 7; height: 7; radius: 3.5; antialiasing: true
            color: ct.on ? Theme.swaCalCategoryColor(ct.modelData) : "transparent"
            border.width: ct.on ? 0 : Theme.hair; border.color: Theme.swaTextLabel
        }
        Text {
            anchors.left: parent.left; anchors.leftMargin: Theme.s5 + 16 + Theme.s4
            anchors.right: ctN.left; anchors.rightMargin: Theme.s3
            y: Math.round(ctDot.y + ctDot.height / 2 - height / 2)
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: ct.modelData
            color: ct.on ? Theme.swaTextValue : Theme.swaTextLabel
            font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.strikeout: !ct.on
            elide: Text.ElideRight
        }
        Text {
            id: ctN
            anchors.right: parent.right; anchors.rightMargin: Theme.s4
            y: Math.round(ctDot.y + ctDot.height / 2 - height / 2)
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: win.unread ? "–" : String(ct.n)
            color: Theme.swaTextSoft
            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel
        }
        MbBar {
            anchors.left: parent.left; anchors.leftMargin: Theme.s5 + 16 + Theme.s4
            anchors.right: parent.right; anchors.rightMargin: Theme.s4
            anchors.bottom: parent.bottom; anchors.bottomMargin: 2
            opacity: ct.on ? 1 : 0.4
            value: win.unread ? 0 : ct.n / rail.catMost
        }
        HoverHandler { id: ctHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: ctTap; onTapped: win.toggleCategory(ct.modelData) }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.openCategoryMenu(ct.modelData) }
    }
}
