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

    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color iceFocus: Theme.stateLayer[0]
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property var monthNames: ["January", "February", "March", "April",
                                       "May", "June", "July", "August",
                                       "September", "October", "November", "December"]
    // Names only: the colours are Theme tokens (Theme.calCategoryColor).
    readonly property var cats: ["General", "Work", "Personal", "Health", "Birthday", "Travel", "Urgent"]
    function colourOf(ev) {
        return ev && ev.source !== "reminders" ? Theme.calCategoryColor(ev.category) : Theme.calGeneral;
    }
    function p2(n) { return (n < 10 ? "0" : "") + n; }
    function hm(h, m) { return win.p2(h) + ":" + win.p2(m); }
    function rowTime(ev) {
        if (!ev) return "";
        if (ev.allDay) return qsTr("All day");
        return ev.start ? ev.start + (ev.endTime ? "–" + ev.endTime : "") : "";
    }
    readonly property string rangeText: win.monthNames[win.viewMonth] + " " + win.viewYear
    readonly property var now: new Date()

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/calendar-io.py"; }
    function daysInMonth(y, m) { return new Date(y, m + 1, 0).getDate(); }
    function firstOffset(y, m) { return (new Date(y, m, 1).getDay() + 6) % 7; }
    function iso(y, m, d) {
        var mm = (m + 1) < 10 ? "0" + (m + 1) : String(m + 1);
        var dd = d < 10 ? "0" + d : String(d);
        return y + "-" + mm + "-" + dd;
    }
    function padRange() {
        var off = win.firstOffset(win.viewYear, win.viewMonth);
        var start = new Date(win.viewYear, win.viewMonth, 1 - off);
        var end = new Date(start.getFullYear(), start.getMonth(), start.getDate() + 41);
        return [win.iso(start.getFullYear(), start.getMonth(), start.getDate()),
                win.iso(end.getFullYear(), end.getMonth(), end.getDate())];
    }
    function refresh() {
        var r = win.padRange();
        rangeProc.command = ["python3", win.io(), "range", r[0], r[1]];
        rangeProc.running = false;
        rangeProc.running = true;
    }
    function eventsOn(y, m, d) {
        var key = win.iso(y, m, d);
        var q = win.query.trim().toLowerCase();
        var out = [];
        for (var i = 0; i < win.events.length; i++) {
            if (win.events[i].iso !== key) continue;
            if (q.length && String(win.events[i].title).toLowerCase().indexOf(q) < 0)
                continue;
            out.push(win.events[i]);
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
            if (q.length && t.toLowerCase().indexOf(q) < 0) continue;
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
        for (var i = 0; i < win.events.length; i++)
            if (String(win.events[i].iso).substring(0, 7) === pre) n++;
        return n;
    }
    function aheadCount(days) {
        var from = new Date(win.now.getFullYear(), win.now.getMonth(), win.now.getDate());
        var to = new Date(from.getFullYear(), from.getMonth(), from.getDate() + days);
        var a = win.iso(from.getFullYear(), from.getMonth(), from.getDate());
        var b = win.iso(to.getFullYear(), to.getMonth(), to.getDate());
        var n = 0;
        for (var i = 0; i < win.events.length; i++) {
            var k = String(win.events[i].iso);
            if (k >= a && k <= b) n++;
        }
        return n;
    }
    function allDayCount() {
        var n = 0;
        for (var i = 0; i < win.events.length; i++) if (win.events[i].allDay) n++;
        return n;
    }
    function timedCount() { return win.events.length - win.allDayCount(); }
    function categoryCount(cat) {
        var n = 0;
        for (var i = 0; i < win.events.length; i++) {
            var e = win.events[i];
            var c = e.source === "reminders" ? "General" : (e.category || "General");
            if (c === cat) n++;
        }
        return n;
    }
    function sourceCount(src) {
        var n = 0;
        for (var i = 0; i < win.events.length; i++)
            if (String(win.events[i].source || "") === src) n++;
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
    function shift(dir) {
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
        }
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
        if (ev.source !== "reminders")
            rows.push({ label: qsTr("Duplicate"), icon: "card", action: function () { win.duplicateEvent(ev); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Delete"), icon: "trash", hint: "Del", danger: true, confirm: false, why: "asks-itself", action: function () { win.askRemove(ev, false); } });
        return rows;
    }
    function dayMenu(y, m, d) {
        var rows = [{ label: qsTr("New event here"), icon: "plus", hint: "Enter",
                      action: function () { win.pickDay(y, m, d); win.openNew(); } }];
        if (!win.isToday(win.selYear, win.selMonth, win.selDay) || win.viewMonth !== new Date().getMonth() || win.viewYear !== new Date().getFullYear())
            rows.push({ label: qsTr("Go to today"), icon: "cal", hint: "Home", action: function () { win.goToday(); } });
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
        if (win.dlg || ask.shown) return false;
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
                               win.edCat, win.edRepeat, win.edRemind]);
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
        win.edError = "";
        win.edOccIso = ""; win.edOccRepeat = "none";
        win.dlg = true;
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
            category: win.edCat, repeat: win.edRepeat, remind: win.edRemind,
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
                    win.showNotices(j.notices);
                } catch (e) { }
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
            win.importIcs(decodeURIComponent(u.substring(7)));
            drop.accept(Qt.CopyAction);
        }
    }
    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: Theme.s3
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers); }

        // ── APP KIT · the summary ────────────────────────────────────────
        // Was: an AppInst hero card carrying THREE read-outs, whose values
        // drew through SetNum/Orbitron — so TODAY 0, SELECTED 0 and LOADED 0
        // rendered as three empty rounded squares (AppStat.qml explains why).
        // Now: the shell's row, then every figure this app actually knows as
        // crystal tiles. Eight, not three, because the strip wraps and the
        // card did not.
        AppInst {
            Layout.fillWidth: true
            readonly property var todayEv: win.eventsOn(win.now.getFullYear(), win.now.getMonth(), win.now.getDate())
            readonly property var selEv: win.eventsOn(win.selYear, win.selMonth, win.selDay)
            icon: "cal"
            label: qsTr("Calendar")
            headline: Qt.formatDate(new Date(win.selYear, win.selMonth, win.selDay), "dddd d MMMM yyyy")
            subtitle: selEv.length === 0 ? qsTr("Nothing on this day")
                    : selEv.length === 1 ? qsTr("1 event on this day")
                    : qsTr("%1 events on this day").arg(selEv.length)
            status: todayEv.length === 1 ? qsTr("1 today") : qsTr("%1 today").arg(todayEv.length)
            level: todayEv.length > 0 ? 0 : -1
            stats: [{ label: qsTr("Today"), value: String(todayEv.length),
                      lit: win.isToday(win.selYear, win.selMonth, win.selDay) },
                    { label: qsTr("Selected"), value: String(selEv.length) },
                    { label: qsTr("This month"), value: String(win.monthCount()) },
                    { label: qsTr("Next 7 days"), value: String(win.aheadCount(7)) },
                    { label: qsTr("Timed"), value: String(win.timedCount()) },
                    { label: qsTr("All day"), value: String(win.allDayCount()) },
                    { label: qsTr("Reminders"), value: String(win.sourceCount("reminders")) },
                    { label: qsTr("Loaded"), value: String(win.events.length) },
                    { label: qsTr("Week"), value: String(win.isoWeek(win.selYear, win.selMonth, win.selDay)) },
                    { label: qsTr("Categories"), value: String(win.cats.length) }]
            showEmpty: true
        }

        // ── APP KIT · the toolbar ────────────────────────────────────────
        // Was: ten identical 24 px pills in one RowLayout, four of which were
        // really ONE choice (Month / Week / Day / Agenda), plus the month
        // heading in the wide display face. Now: one AppBar row card, the
        // groups divided by hairlines, the view choice as the shell's
        // segmented control, and the heading in the one title face.
        AppBar {
            Layout.fillWidth: true
            Ghost { icon: "prev"; onTapped: win.shift(-1) }
            Ghost { icon: "next"; onTapped: win.shift(1) }
            Ghost { mark: qsTr("Today"); onTapped: win.goToday() }
            AppDiv {}
            Text {
                renderType: Theme.textCrisp
                Layout.alignment: Qt.AlignVCenter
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
                    onSelected: function (v) { win.view = v; }
                },
                AppDiv {},
                SetField {
                    FieldMenu { target: parent.inputItem }
                    id: searchField
                    Layout.preferredWidth: 180
                    placeholder: qsTr("Search events")
                    onEdited: function (t) { win.query = t; }
                },
                Ghost { icon: "plus"; mark: qsTr("New event"); on: true; onTapped: win.openNew() }
            ]
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 4
                visible: win.view === "month"
                RowLayout {
                    Layout.fillWidth: true
                    // the weekday header is a section label like any other: one
                    // caps style in the whole system (AppCap), not fUi at
                    // tCaption with trackMicro, which was a fourth one
                    Repeater {
                        model: ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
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
                        model: 42
                        delegate: Item {
                            id: cell
                            required property int index
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            readonly property int off: win.firstOffset(win.viewYear, win.viewMonth)
                            readonly property int cy: {
                                var s = new Date(win.viewYear, win.viewMonth, 1 - cell.off + cell.index);
                                return s.getFullYear();
                            }
                            readonly property int cm: {
                                var s = new Date(win.viewYear, win.viewMonth, 1 - cell.off + cell.index);
                                return s.getMonth();
                            }
                            readonly property int cd: {
                                var s = new Date(win.viewYear, win.viewMonth, 1 - cell.off + cell.index);
                                return s.getDate();
                            }
                            readonly property bool inMonth: cm === win.viewMonth && cy === win.viewYear
                            readonly property bool isToday: cy === win.now.getFullYear()
                                && cm === win.now.getMonth() && cd === win.now.getDate()
                            readonly property bool isSel: cy === win.selYear && cm === win.selMonth && cd === win.selDay
                            readonly property bool rest: {
                                var s = new Date(cell.cy, cell.cm, cell.cd);
                                return s.getDay() === 0 || s.getDay() === 6;
                            }
                            readonly property var dayEv: win.eventsOn(cy, cm, cd)
                            // ── APP KIT · the day cell, on Theme tokens ──
                            // OFF-PALETTE, FIXED. TODAY was a GRADIENT from
                            // FaceKit.instLit (= Theme.paintLayers.glacier[6],
                            // which the Nyxus Alien ice palette sets to
                            // #FAF6FF, near-white) down to FaceKit.instAcc
                            // (= glacier[5] = #F2B5FF, pink). FaceKit's
                            // instrument rungs are the PAINT ladder, not the
                            // interface accent, so the one loudest cell in the
                            // app was the one thing on screen that did not
                            // follow the look — a pink-to-white block in a
                            // near-black window.
                            // TODAY is now the shell's own "this is the chosen
                            // one" paint, the same two tokens SetIndexRow's
                            // current entry and SetChoice's chosen segment
                            // take: Theme.accent as the ground, Theme.accent
                            // at aFocus as the edge. SELECTED stays the quiet
                            // wash, so the two states are still told apart.
                            SmoothRect {
                                anchors.fill: parent
                                radius: Theme.r2
                                color: cell.isToday ? Theme.soften(Theme.accent, Theme.aHover)
                                      : cell.isSel ? Theme.soften(Theme.accent, 0.12)
                                      : cellHov.hovered ? Theme.soften(Theme.text, Theme.aWash)
                                      : Theme.soften(Theme.text, Theme.aFaint)
                                border.width: cell.isToday || cell.isSel ? 1 : 1
                                border.color: cell.isToday ? Theme.soften(Theme.accent, Theme.aFocus)
                                      : cell.isSel ? Theme.soften(Theme.lookSeam, Theme.aFocus)
                                      : Theme.soften(Theme.text, Theme.aWash)
                            }
                            // TODAY also keeps a tick on its left edge, the
                            // one SetIndexRow's current row carries, so the
                            // state survives for anyone who cannot separate
                            // the two fills by colour alone.
                            Rectangle {
                                visible: cell.isToday
                                x: 0
                                anchors.verticalCenter: parent.verticalCenter
                                width: 4; height: 20; radius: 2
                                color: Theme.accent
                            }
                            Text {
                                renderType: Theme.textCrisp
                                x: Theme.s4; y: Theme.s4
                                text: cell.cd
                                color: cell.inMonth ? (cell.rest && !cell.isToday ? Theme.textMuted : Theme.text)
                                                    : Theme.textDim
                                opacity: cell.inMonth ? 1 : 0.4
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tBody
                                font.features: ({ "tnum": 1 })
                                font.weight: cell.isToday ? Font.DemiBold : Font.Normal
                            }
                            Row {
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
                                color: Theme.soften(Theme.accent, 0.18); border.width: 1; border.color: Theme.soften(Theme.accent, 0.8)
                            }
                        }
                    }
                }
            }

            Flickable {
                visible: win.view !== "month"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: listCol.height
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: listCol
                    width: parent.width
                    spacing: 4
                    Repeater {
                        model: {
                            if (win.view === "day") return win.selEvents();
                            var out = [];
                            var seen = {};
                            for (var i = 0; i < win.events.length; i++) {
                                var e = win.events[i];
                                if (win.query.trim().length
                                    && String(e.title).toLowerCase().indexOf(win.query.trim().toLowerCase()) < 0)
                                    continue;
                                if (win.view === "week") {
                                    var dt = new Date(win.selYear, win.selMonth, win.selDay);
                                    var ws = new Date(dt);
                                    ws.setDate(dt.getDate() - ((dt.getDay() + 6) % 7));
                                    var we = new Date(ws);
                                    we.setDate(ws.getDate() + 6);
                                    var ed = new Date(e.iso + "T00:00:00");
                                    if (ed < ws || ed > we) continue;
                                }
                                out.push(e);
                            }
                            return out;
                        }
                        delegate: Item {
                            required property var modelData
                            width: listCol.width
                            height: Theme.gramRowBase
                            // the shell's row card (SetRow's own ground), not
                            // the instrument's chamfered etched plate
                            SmoothRect {
                                anchors.fill: parent
                                radius: Theme.r2
                                color: Theme.soften(Theme.text, Theme.aFaint)
                                border.width: 1
                                border.color: Theme.soften(Theme.text, Theme.aWash)
                            }
                            Rectangle {
                                width: 4; height: parent.height - 12
                                radius: 1
                                anchors.verticalCenter: parent.verticalCenter
                                x: 8
                                color: win.colourOf(modelData)
                            }
                            Text {
                                renderType: Theme.textCrisp
                                id: rowWhen
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 20
                                width: 118
                                text: Qt.formatDate(new Date(modelData.iso + "T00:00:00"), "ddd d MMM") + "  " + win.rowTime(modelData)
                                color: Theme.textMuted
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tCaption
                                font.features: ({ "tnum": 1 })
                                elide: Text.ElideRight
                            }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: rowWhen.right
                                anchors.leftMargin: Theme.s3
                                anchors.right: parent.right
                                text: modelData.title
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                elide: Text.ElideRight
                            }
                            TapHandler { onTapped: win.openEdit(modelData) }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.openEventMenu(modelData) }
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: listCol.children.length <= 1
                        text: qsTr("Nothing in this span.")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        leftPadding: Theme.s4
                        topPadding: Theme.s5
                    }
                }
            }

            Item {
                Layout.preferredWidth: 258
                Layout.maximumWidth: 258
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
                                    height: 48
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
                                        border.width: 1
                                        border.color: Theme.soften(Theme.text, Theme.aWash)
                                    }
                                    Rectangle {
                                        width: 3; height: parent.height - 12
                                        radius: 1
                                        x: 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: win.colourOf(modelData)
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 18
                                        anchors.right: editMark.left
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
                                            text: win.rowTime(modelData)
                                                  + (win.rowTime(modelData).length ? "  ·  " : "")
                                                  + (modelData.source === "reminders" ? qsTr("Reminder") : modelData.category || qsTr("General"))
                                                  + (modelData.repeat && modelData.repeat !== "none" ? "  ·  " + modelData.repeat : "")
                                            color: Theme.textDim
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tCaption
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
                                        anchors.rightMargin: Theme.s3
                                        text: qsTr("Delete")
                                        color: delHov.hovered ? Theme.paintLayers.magma[0] : win.magma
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
                    // ── APP KIT · a real section, not a legend ───────────
                    // It was a caps line in a fourth label style over seven
                    // colour dots that said nothing. It is now the kit's one
                    // caps label over seven rows that CARRY something: how
                    // many events each category holds, in the tabular face,
                    // and a tap filters the view to it.
                    AppCap { Layout.fillWidth: true; label: qsTr("Categories") }
                    Repeater {
                        model: win.cats
                        RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                width: 8; height: 8; radius: 4
                                color: Theme.calCategoryColor(modelData)
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: modelData
                                color: Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                elide: Text.ElideRight
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: String(win.categoryCount(modelData))
                                color: Theme.textDim
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tLabel
                                font.features: ({ "tnum": 1 })
                            }
                        }
                    }
                    // Optional ICS import: a path to a .ics file. Events already
                    // imported (same UID) are skipped, so re-importing is safe.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        SetField {
                            FieldMenu { target: parent.inputItem }
                            id: icsField
                            placeholder: qsTr("Import .ics file path")
                            onEdited: function (t) { win.importPath = t; }
                            onAccepted: win.importIcs(icsField.text)
                        }
                        Ghost { mark: qsTr("Import"); onTapped: win.importIcs(win.importPath) }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: win.importMsg.length > 0
                        text: win.importMsg
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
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
            width: Math.min(parent.width - 2 * Theme.s5, 520)
            height: Math.min(parent.height - 2 * Theme.s4, form.implicitHeight + 2 * Theme.s5)
            radius: 0
            color: "transparent"
            SetEtch {
                anchors.fill: parent
                cut: Theme.instChamfer
                fill: Theme.elevated
                edge: Theme.soften(Theme.lookSeam, Theme.aBorder)
            }
            MouseArea { anchors.fill: parent }       // keep clicks off the scrim
            Flickable {
                anchors.fill: parent
                anchors.margins: Theme.s5
                clip: true
                contentWidth: width
                contentHeight: form.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: form
                    width: parent.width
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: win.edId.length ? qsTr("EDIT EVENT") : qsTr("NEW EVENT")
                        color: Theme.textDim
                        font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                        font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro
                    }
                    Field {
                        Layout.fillWidth: true
                        hint: qsTr("Title")
                        text: win.edTitle
                        onTextChanged: if (dialogLayer.visible) win.edTitle = text
                        onAccepted: win.saveDialog()
                    }
                    // date
                    RowLayout {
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
                    }
                    RowLayout {
                        spacing: Theme.s2
                        visible: win.edSource === "event"
                        Ghost { mark: qsTr("All day"); on: win.edAllDay; onTapped: win.edAllDay = !win.edAllDay }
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
                    // repeat
                    AppCap { label: qsTr("Repeat") }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: win.repeats
                            Ghost {
                                required property var modelData
                                mark: modelData.label
                                on: win.edRepeat === modelData.id
                                onTapped: win.edRepeat = modelData.id
                            }
                        }
                    }
                    ColumnLayout {
                        visible: win.edSource === "event"
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        AppCap { label: qsTr("Remind me") }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: win.reminds
                                Ghost {
                                    required property var modelData
                                    mark: modelData.label
                                    on: win.edRemind === modelData.min
                                    onTapped: win.edRemind = modelData.min
                                }
                            }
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
                        color: win.magma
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

    AskSheet { id: ask; anchors.fill: parent; z: 90
        onShownChanged: if (!ask.shown && win.dlg) dialogLayer.forceActiveFocus() }
}
