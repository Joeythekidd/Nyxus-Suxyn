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
    function removeEvent(ev) {
        if (!ev || !ev.id) return;
        if (ev.source === "reminders")
            Reminders.remove(ev.id);
        else {
            Reminders.removeByRef(ev.id);        // its lead-time alert goes with it
            delProc.command = ["python3", win.io(), "delete", ev.id];
            delProc.running = false;
            delProc.running = true;
        }
        win.refresh();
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
        win.dlg = true;
    }
    function openEdit(ev) {
        if (!ev) return;
        win.edError = "";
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

    onOpenChanged: if (open) win.refresh()
    onVisibleChanged: if (visible) win.refresh()

    IpcHandler {
        target: "calendar"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.calendarOpen = true; win.refresh(); return "calendar"; }
        function dismiss(): string { Bus.calendarOpen = false; return "hidden"; }
        function importIcs(path: string): string { win.importIcs(path); return "importing"; }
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
    Process { id: delProc; running: false; command: ["python3", win.io(), "range", "2026-01-01", "2026-01-31"]
        stdout: StdioCollector { onStreamFinished: win.refresh() } }

    component Ghost: Item {
        id: g
        property string mark: ""
        property bool on: false
        property bool danger: false
        signal tapped()
        implicitWidth: Math.max(36, lab.implicitWidth + 18)
        implicitHeight: 32
        width: implicitWidth; height: 32
        scale: gtap.pressed ? 0.985 : (gh.hovered ? 1.012 : 1.0)
        Behavior on scale {
            NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
        }
        Rectangle {
            anchors.fill: parent
            radius: Theme.r1
            color: g.on ? Theme.elevated : "transparent"
            border.width: 1
            border.color: Theme.soften(g.danger ? win.magma : win.iceHair,
                                       g.on || gh.hovered ? 0.85 : 0.45)
        }
        Text {
            id: lab
            anchors.centerIn: parent
            text: g.mark
            color: g.danger ? win.magma : Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            font.weight: Theme.wStrong
        }
        HoverHandler { id: gh; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: gtap; onTapped: g.tapped() }
    }

    component Field: Rectangle {
        id: fld
        property alias text: inp.text
        property string hint: ""
        signal accepted()
        implicitHeight: 32
        radius: Theme.r1
        color: Theme.soften(Theme.void_, 0.62)
        border.width: 1
        border.color: Theme.soften(win.iceHair, inp.activeFocus ? 0.9 : 0.45)
        TextInput {
            id: inp
            anchors.fill: parent
            anchors.margins: 8
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            clip: true
            selectByMouse: true
            Keys.onReturnPressed: fld.accepted()
        }
        Text {
            anchors.fill: inp
            visible: inp.text.length === 0 && !inp.activeFocus
            text: fld.hint
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            enabled: false
        }
    }

    // Time stepper: − HH + : − MM +
    component TimeStep: Row {
        id: ts
        property int h: 9
        property int m: 0
        signal changed(int h, int m)
        spacing: Theme.s2
        Ghost { mark: "−"; onTapped: ts.changed((ts.h + 23) % 24, ts.m) }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: win.p2(ts.h)
            color: Theme.text; font.family: Theme.fNum; font.pixelSize: Theme.tHead
            font.features: ({ "tnum": 1 })
        }
        Ghost { mark: "+"; onTapped: ts.changed((ts.h + 1) % 24, ts.m) }
        Text { anchors.verticalCenter: parent.verticalCenter; text: ":"; color: Theme.textDim; font.pixelSize: Theme.tHead }
        Ghost { mark: "−"; onTapped: ts.changed(ts.h, (ts.m + 55) % 60) }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: win.p2(ts.m)
            color: Theme.text; font.family: Theme.fNum; font.pixelSize: Theme.tHead
            font.features: ({ "tnum": 1 })
        }
        Ghost { mark: "+"; onTapped: ts.changed(ts.h, (ts.m + 5) % 60) }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s3

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            Row {
                spacing: Theme.s3
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7; height: 7; radius: 3.5
                    color: win.magma
                }
                Text {
                    text: qsTr("CALENDAR")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackMicro
                }
            }
            Ghost { mark: "‹"; onTapped: win.shift(-1) }
            Ghost { mark: "›"; onTapped: win.shift(1) }
            Ghost { mark: qsTr("Today"); onTapped: win.goToday() }
            Text {
                Layout.fillWidth: true
                text: win.rangeText
                color: Theme.text
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.tHead
                font.weight: Font.DemiBold
            }
            Ghost { mark: qsTr("Month"); on: win.view === "month"; onTapped: win.view = "month" }
            Ghost { mark: qsTr("Week"); on: win.view === "week"; onTapped: win.view = "week" }
            Ghost { mark: qsTr("Day"); on: win.view === "day"; onTapped: win.view = "day" }
            Ghost { mark: qsTr("Agenda"); on: win.view === "agenda"; onTapped: win.view = "agenda" }
            Rectangle {
                Layout.preferredWidth: 160
                Layout.preferredHeight: 32
                radius: Theme.r1
                color: Theme.soften(Theme.void_, 0.62)
                border.width: 1
                border.color: Theme.soften(win.iceHair, 0.45)
                TextInput {
                    id: searchField
                    anchors.fill: parent
                    anchors.margins: 8
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    clip: true
                    onTextChanged: win.query = text
                }
                Text {
                    anchors.fill: searchField
                    visible: searchField.text.length === 0 && !searchField.activeFocus
                    text: qsTr("Search events")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    enabled: false
                }
            }
            Ghost { mark: qsTr("＋ New event"); onTapped: win.openNew() }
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
                    Repeater {
                        model: ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
                        Text {
                            required property var modelData
                            Layout.fillWidth: true
                            text: modelData
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            font.weight: Theme.wStrong
                            font.letterSpacing: Theme.trackMicro
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: 7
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
                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.r1
                                color: cell.isToday ? Theme.elevated
                                     : (cellHov.hovered ? Theme.soften(Theme.elevated, 0.55) : "transparent")
                                border.width: (cell.isToday || cell.isSel || cellHov.hovered) ? 1 : 0
                                border.color: cell.isToday ? win.iceFocus
                                              : (cell.isSel ? Theme.soften(win.iceHair, 0.85)
                                                 : Theme.soften(win.ice, 0.55))
                            }
                            Rectangle {
                                visible: cell.isToday
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 4
                                width: 8; height: 1; radius: 0.5
                                color: Theme.soften(Theme.teal, 0.38)
                            }
                            Text {
                                x: Theme.s3; y: 6
                                text: cell.cd
                                color: cell.isToday ? Theme.teal
                                     : (cell.inMonth ? (cell.rest ? Theme.textDim : Theme.text) : Theme.textDim)
                                opacity: cell.inMonth ? 1 : 0.4
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tBody
                                font.weight: cell.isToday ? Font.DemiBold : Font.Normal
                                font.features: ({ "tnum": 1 })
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
                            TapHandler { onTapped: win.pickDay(cell.cy, cell.cm, cell.cd) }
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
                            height: 44
                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.r1
                                color: Theme.elevated
                                border.width: 1
                                border.color: Theme.soften(win.iceHair, 0.45)
                            }
                            Rectangle {
                                width: 3; height: parent.height - 10
                                radius: 1
                                anchors.verticalCenter: parent.verticalCenter
                                x: 8
                                color: win.colourOf(modelData)
                            }
                            Text {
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
                        }
                    }
                    Text {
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
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            radius: Theme.r1
                            color: Theme.soften(Theme.void_, 0.62)
                            border.width: 1
                            border.color: Theme.soften(win.iceHair, 0.45)
                            TextInput {
                                id: draftField
                                anchors.fill: parent
                                anchors.margins: 8
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                clip: true
                                onTextChanged: win.draft = text
                                Keys.onReturnPressed: win.addDraft()
                            }
                            Text {
                                anchors.fill: draftField
                                visible: draftField.text.length === 0 && !draftField.activeFocus
                                text: qsTr("Quick add an event…")
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                enabled: false
                            }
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
                                    required property var modelData
                                    width: evCol.width
                                    height: 48
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: Theme.r1
                                        color: Theme.elevated
                                        border.width: 1
                                        border.color: Theme.soften(win.iceHair, 0.45)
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
                                            width: parent.width
                                            text: modelData.title
                                            color: Theme.text
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tBody
                                            elide: Text.ElideRight
                                        }
                                        Text {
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
                                        TapHandler { onTapped: win.removeEvent(modelData) }
                                    }
                                }
                            }
                            Text {
                                visible: win.selEvents().length === 0
                                text: qsTr("Nothing on this day.")
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                topPadding: Theme.s4
                            }
                        }
                    }
                    Text {
                        text: qsTr("CATEGORIES")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        font.weight: Theme.wStrong
                        font.letterSpacing: Theme.trackMicro
                    }
                    Repeater {
                        model: win.cats
                        Row {
                            required property var modelData
                            spacing: 8
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 8; height: 8; radius: 4
                                color: Theme.calCategoryColor(modelData)
                            }
                            Text {
                                text: modelData
                                color: Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                        }
                    }
                    // Optional ICS import: a path to a .ics file. Events already
                    // imported (same UID) are skipped, so re-importing is safe.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            radius: Theme.r1
                            color: Theme.soften(Theme.void_, 0.62)
                            border.width: 1
                            border.color: Theme.soften(win.iceHair, 0.45)
                            TextInput {
                                id: icsField
                                anchors.fill: parent
                                anchors.margins: 6
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                clip: true
                                onTextChanged: win.importPath = text
                                Keys.onReturnPressed: win.importIcs(text)
                            }
                            Text {
                                anchors.fill: icsField
                                visible: icsField.text.length === 0 && !icsField.activeFocus
                                text: qsTr("Import .ics file path")
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                enabled: false
                            }
                        }
                        Ghost { mark: qsTr("Import"); onTapped: win.importIcs(win.importPath) }
                    }
                    Text {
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
    Item {
        id: dialogLayer
        anchors.fill: parent
        visible: win.dlg
        z: 50
        Rectangle {
            anchors.fill: parent
            color: Theme.soften(Theme.void_, 0.72)
            MouseArea { anchors.fill: parent; onClicked: win.dlg = false }
        }
        Rectangle {
            id: card
            anchors.centerIn: parent
            width: Math.min(parent.width - 2 * Theme.s5, 520)
            height: Math.min(parent.height - 2 * Theme.s4, form.implicitHeight + 2 * Theme.s5)
            radius: Theme.r2
            color: Theme.elevated
            border.width: 1
            border.color: Theme.soften(win.iceFocus, 0.75)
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
                            Layout.preferredWidth: 190
                            horizontalAlignment: Text.AlignHCenter
                            text: Qt.formatDate(new Date(win.edY, win.edM, win.edD), "ddd d MMM yyyy")
                            color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                            font.weight: Theme.wStrong
                        }
                        Ghost { mark: "›"; onTapped: win.shiftEd(1, 0) }
                        Ghost { mark: "››"; onTapped: win.shiftEd(0, 1) }
                        Text {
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
                        Text { text: qsTr("Start"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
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
                    Text { text: qsTr("REPEAT"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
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
                        Text { text: qsTr("REMIND ME"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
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
                        Text { text: qsTr("CATEGORY"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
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
                            onTapped: { win.removeEvent({ id: win.edId, source: win.edSource === "reminder" ? "reminders" : "event" }); win.dlg = false; }
                        }
                        Item { Layout.fillWidth: true }
                        Ghost { mark: qsTr("Cancel"); onTapped: win.dlg = false }
                        Ghost { mark: qsTr("Save"); on: true; onTapped: win.saveDialog() }
                    }
                }
            }
        }
    }
}
