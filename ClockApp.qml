pragma ComponentBehavior: Bound
// Nyxus Suxyn — CLOCK APP. GTK layout (World / Alarms / Stopwatch / Timer),
// widget glass. Bar clock overlay (Clock.qml) is untouched.
// Magma: firing alarm / Delete. Ice face for the time.
//
// APPS STEP 2: alarms and timers live in the Reminders singleton, not here.
// This window only DISPLAYS and edits them; firing (notification, sound,
// Do Not Disturb) happens in Reminders whether this window is open or not.
// clock.json keeps just the world-clock zone list. World times are computed
// here in QML (Intl), so there is no background process polling them.
import Quickshell
import Quickshell.Io
import QtQuick
import "./appkit"
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Clock")
    iconName: "nyxus-clock"
    subtitleText: win.localTime
    open: Bus.clockAppOpen
    onDismissed: Bus.clockAppOpen = false
    implicitWidth: 760
    implicitHeight: 600
    minimumSize: Qt.size(560, 480)

    property string page: "world"
    property var zones: ["UTC", "America/New_York", "Europe/London", "Asia/Tokyo"]
    property var zoneTimes: []
    property var zoneBase: []       // [{zone, city, utc}] from clock-io.py
    property int pollMinute: 0
    // Reads Reminders.items so the list refreshes on any change to the store
    // (an alarm added from the bar clock appears here too).
    readonly property var alarms: (Reminders.items, Reminders.alarmList())
    readonly property var timers: (Reminders.items, Reminders.timerList())
    readonly property var ringing: Reminders.ringing
    property double nowMs: Date.now()
    property int lastMinute: -1
    property string localTime: ""
    property string localDate: ""
    property string zoneDraft: ""
    property int alH: 7
    property int alM: 0
    property string alLabel: ""
    property var alDays: []
    property int alSoundIdx: 0

    property bool swRun: false
    property double swBase: 0
    property double swAcc: 0
    property var laps: []

    property int tmMin: 5
    property int tmSec: 0

    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color iceFocus: Theme.stateLayer[0]
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property var dayNames: ["M", "T", "W", "T", "F", "S", "S"]

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/clock-io.py"; }
    function persist() {
        // zones only; alarms are in the Reminders store now
        var doc = { zones: win.zones };
        saveProc.command = ["python3", win.io(), "save", JSON.stringify(doc)];
        saveProc.running = false;
        saveProc.running = true;
    }
    function load() {
        loadProc.running = false;
        loadProc.running = true;     // zones; world times follow only if the window is open
    }
    // World times. The zone UTC offsets come from clock-io.py (`times`), once
    // when the window opens or the zone list changes and then every 10
    // minutes, only while the window is open. QML itself has no timezone
    // database (the JS Intl object does not exist in this engine), so the
    // ticking HH:MM is derived here from those offsets and the system clock.
    function refreshTimes() {
        var cmd = ["python3", win.io(), "times"];
        for (var i = 0; i < win.zones.length; i++)
            cmd.push(win.zones[i]);
        timesProc.command = cmd;
        timesProc.running = false;
        timesProc.running = true;
    }
    function rebuildTimes() {
        var now = Date.now();
        var days = [qsTr("Sun"), qsTr("Mon"), qsTr("Tue"), qsTr("Wed"), qsTr("Thu"), qsTr("Fri"), qsTr("Sat")];
        var months = [qsTr("Jan"), qsTr("Feb"), qsTr("Mar"), qsTr("Apr"), qsTr("May"), qsTr("Jun"),
                      qsTr("Jul"), qsTr("Aug"), qsTr("Sep"), qsTr("Oct"), qsTr("Nov"), qsTr("Dec")];
        var localOff = -new Date(now).getTimezoneOffset();
        var out = [];
        for (var i = 0; i < win.zoneBase.length; i++) {
            var z = win.zoneBase[i];
            var d = new Date(now + z.utc * 60000);      // read with the UTC getters
            var h = d.getUTCHours();
            out.push({
                zone: z.zone, city: z.city,
                time: win.pad(h) + ":" + win.pad(d.getUTCMinutes()),
                date: days[d.getUTCDay()] + " " + d.getUTCDate() + " " + months[d.getUTCMonth()],
                offset: z.utc - localOff,
                band: (h >= 9 && h < 18) ? "day" : (h >= 6 && h < 9) ? "dawn"
                    : (h >= 18 && h < 22) ? "dusk" : "night"
            });
        }
        win.zoneTimes = out;
    }
    function pad(n) { return (n < 10 ? "0" : "") + n; }
    function swMs() {
        var acc = win.swAcc;
        if (win.swRun) acc += Date.now() - win.swBase;
        return acc;
    }
    function swText() {
        var ms = win.swMs();
        var t = Math.floor(ms / 100);
        var tenths = t % 10;
        var secs = Math.floor(t / 10) % 60;
        var mins = Math.floor(t / 600);
        return win.pad(mins) + ":" + win.pad(secs) + "." + tenths;
    }
    // The soonest running timer, if any (all of them are listed below the face).
    readonly property bool tmRun: win.timers.length > 0
    readonly property int tmLeft: win.tmRun
        ? Math.max(0, Math.ceil((win.timers[0].ts - win.nowMs) / 1000)) : 0
    function remainText(ts) {
        var s = Math.max(0, Math.ceil((ts - win.nowMs) / 1000));
        return win.pad(Math.floor(s / 60)) + ":" + win.pad(s % 60);
    }
    function tmText() {
        var s = win.tmRun ? win.tmLeft : win.tmMin * 60 + win.tmSec;
        return win.pad(Math.floor(s / 60)) + ":" + win.pad(s % 60);
    }
    function soundName(i) {
        var k = Reminders.soundChoices[i];
        return k && k.length ? k : qsTr("default");
    }
    function nextSound(i) { return (i + 1) % Reminders.soundChoices.length; }
    function previewSound(i) {
        // user-pressed only: plays one chime through the normal UI-sound path
        var k = Reminders.soundChoices[i];
        Sys.playSound(k && k.length ? k : "alert");
    }
    function alarmDays(a) {
        var d = a.days || [];
        if (!d.length)
            return a.recur === "weekly" ? qsTr("Weekly") : (a.recur === "none" ? qsTr("Once") : qsTr("Every day"));
        if (d.length === 7) return qsTr("Every day");
        var out = [];
        var names = [qsTr("Mon"), qsTr("Tue"), qsTr("Wed"), qsTr("Thu"), qsTr("Fri"), qsTr("Sat"), qsTr("Sun")];
        for (var i = 0; i < d.length; i++) out.push(names[d[i]]);
        return out.join(" ");
    }
    // First h:m after now (on one of the chosen weekdays, Mon=0).
    function nextAlarmTs(h, m, days) {
        var now = new Date();
        for (var i = 0; i < 9; i++) {
            var c = new Date(now.getFullYear(), now.getMonth(), now.getDate() + i, h, m, 0, 0);
            if (c.getTime() <= now.getTime()) continue;
            if (days.length && days.indexOf((c.getDay() + 6) % 7) < 0) continue;
            return c.getTime();
        }
        return new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, h, m, 0, 0).getTime();
    }
    function addAlarm() {
        var days = win.alDays.slice().sort();
        var ts = win.nextAlarmTs(win.alH, win.alM, days);
        Reminders.add(ts, win.alLabel.trim().length ? win.alLabel : qsTr("Alarm"), "alarm",
                      days.length ? "weekly" : "daily",
                      { days: days, sound: Reminders.soundChoices[win.alSoundIdx] });
        win.alLabel = "";
        alField.text = "";
    }
    function cycleAlarmSound(a) {
        var i = Reminders.soundChoices.indexOf(a.sound || "");
        Reminders.update(a.id, { sound: Reminders.soundChoices[win.nextSound(i < 0 ? 0 : i)] });
    }
    function addZone() {
        var z = win.zoneDraft.trim();
        if (!z.length) return;
        var next = win.zones.slice();
        if (next.indexOf(z) < 0) next.push(z);
        win.zones = next;
        win.zoneDraft = "";
        zoneField.text = "";
        win.persist();
        win.refreshTimes();
    }
    function dropZone(z) {
        var next = [];
        for (var i = 0; i < win.zones.length; i++)
            if (win.zones[i] !== z) next.push(win.zones[i]);
        win.zones = next;
        win.persist();
        win.refreshTimes();
    }

    onOpenChanged: if (open) win.load()
    Component.onCompleted: win.load()

    IpcHandler {
        target: "clockapp"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.clockAppOpen = true; win.load(); return "clock"; }
        function dismiss(): string { Bus.clockAppOpen = false; return "hidden"; }
    }

    // Display clock. Runs ONLY while the window is open, and does no firing:
    // alarms/timers are fired by the Reminders singleton.
    Timer {
        interval: 200
        running: Bus.clockAppOpen
        triggeredOnStart: true
        repeat: true
        onTriggered: {
            var n = new Date();
            win.nowMs = n.getTime();
            win.localTime = win.pad(n.getHours()) + ":" + win.pad(n.getMinutes()) + ":" + win.pad(n.getSeconds());
            win.localDate = Qt.formatDate(n, "dddd d MMMM");
            if (win.swRun)
                swLab.text = win.swText();
            if (n.getMinutes() !== win.lastMinute) {
                win.lastMinute = n.getMinutes();
                win.rebuildTimes();      // once a minute, in-process
                win.pollMinute++;
                if (win.pollMinute >= 10) {      // DST can only change on a long horizon
                    win.pollMinute = 0;
                    win.refreshTimes();
                }
            }
        }
    }

    Process {
        id: loadProc
        running: false
        command: ["python3", win.io(), "load"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.zones && j.zones.length) win.zones = j.zones;
                    if (Bus.clockAppOpen) win.refreshTimes();
                } catch (e) { }
            }
        }
    }
    Process {
        id: timesProc
        running: false
        command: ["python3", win.io(), "times"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.zoneBase = j.times || [];
                    win.rebuildTimes();
                } catch (e) { }
            }
        }
    }
    Process { id: saveProc; running: false; command: ["python3", win.io(), "load"] }

    component Ghost: SetButton {
        id: g
        property string mark: ""
        property bool on: false
        signal tapped()
        text: g.mark
        small: true
        ghost: !g.on
        onClicked: g.tapped()
    }
    // Dismiss / Cancel are plain ghost buttons on purpose: a ringing alarm
    // must stop on ONE click (SetButton `danger` would ask to confirm).
    component Cap: Text {
        color: FaceKit.instDim
        font.family: FaceKit.fNum
        font.pixelSize: Theme.instTLabel
        font.weight: Font.DemiBold
        font.letterSpacing: 0.16 * Theme.instTLabel
        renderType: Theme.textRender
    }
    readonly property var nextAlarm: {
        var best = null;
        for (var i = 0; i < win.alarms.length; i++) {
            var a = win.alarms[i];
            if (!a.done && (best === null || a.ts < best.ts)) best = a;
        }
        return best;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s4

        // Things that have gone off (alarm / timer / reminder) and are waiting
        // for you. Snooze 5/10 re-arms it; Dismiss clears it. The same list is
        // reachable with `qs ipc call reminders snooze 10` / `dismiss`.
        Repeater {
            model: win.ringing
            delegate: Item {
                id: ringRow
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 48
                SetEtch {
                    anchors.fill: parent
                    cut: Theme.instChamfer
                    edge: FaceKit.instWarn
                    fill: FaceKit.a(FaceKit.instWarn, 0.08)
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    anchors.rightMargin: Theme.s3
                    spacing: Theme.s3
                    NyxIcon { name: "bell"; size: 16; color: FaceKit.instWarn }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: ringRow.modelData.text
                        color: FaceKit.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.instTBody
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Ghost { mark: qsTr("Snooze 5"); onTapped: Reminders.snooze(ringRow.modelData.id, 5) }
                    Ghost { mark: qsTr("Snooze 10"); onTapped: Reminders.snooze(ringRow.modelData.id, 10) }
                    Ghost { mark: qsTr("Dismiss"); on: true; onTapped: Reminders.dismiss(ringRow.modelData.id) }
                }
            }
        }

        SetChoice {
            options: [{ value: "world", label: qsTr("World") }, { value: "alarms", label: qsTr("Alarms") },
                      { value: "stopwatch", label: qsTr("Stopwatch") }, { value: "timer", label: qsTr("Timer") }]
            value: win.page
            onChosen: function (v) { win.page = v; }
        }

        // ── WORLD ──────────────────────────────────────────────────
        ColumnLayout {
            visible: win.page === "world"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4
            AppInst {
                Layout.fillWidth: true
                label: qsTr("Local time")
                status: qsTr("Live")
                live: win.localDate
                SetNum { text: win.localTime; size: Theme.instTHero }
            }
            Flickable {
                id: zoneFlick
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: zoneFlow.height
                boundsBehavior: Flickable.StopAtBounds
                Flow {
                    id: zoneFlow
                    width: parent.width
                    spacing: Theme.s3
                    Repeater {
                        model: win.zoneTimes
                        Item {
                            id: zc
                            required property var modelData
                            width: 224; height: 80
                            SetEtch {
                                anchors.fill: parent
                                cut: Theme.instChamferTile
                                edge: FaceKit.instLineSoft
                                fill: FaceKit.instWash
                            }
                            Column {
                                anchors.fill: parent
                                anchors.margins: Theme.s4
                                spacing: Theme.s1
                                Cap { text: zc.modelData.city.toUpperCase(); width: parent.width - 24; elide: Text.ElideRight }
                                SetNum { text: zc.modelData.time; size: Theme.instTRead; weight: Font.Bold; lineHeight: 24 }
                                Text {
                                    renderType: Theme.textCrisp
                                    text: zc.modelData.band + "  ·  " + zc.modelData.date
                                    color: FaceKit.instDim
                                    font.family: FaceKit.fNum
                                    font.pixelSize: Theme.instTCap
                                }
                            }
                            Item {
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: Theme.s2
                                width: 24; height: 24
                                NyxIcon { anchors.centerIn: parent; name: "x"; size: 12; color: zHov.hovered ? FaceKit.instHot : FaceKit.instDim }
                                HoverHandler { id: zHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: win.dropZone(zc.modelData.zone) }
                            }
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                SetField {
                    FieldMenu { target: parent.inputItem }
                    id: zoneField
                    Layout.fillWidth: true
                    placeholder: qsTr("Add a city, e.g. Europe/Berlin")
                    onEdited: function (t) { win.zoneDraft = t; }
                    onAccepted: win.addZone()
                }
                Ghost { icon: "plus"; mark: qsTr("Add"); onTapped: win.addZone() }
            }
        }

        // ── ALARMS ─────────────────────────────────────────────────
        ColumnLayout {
            visible: win.page === "alarms"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s3
            AppInst {
                Layout.fillWidth: true
                label: qsTr("Alarms")
                status: win.nextAlarm ? qsTr("Armed") : qsTr("None set")
                level: win.nextAlarm ? 0 : -1
                readouts: [{ label: qsTr("Next"), value: win.nextAlarm ? Qt.formatTime(new Date(win.nextAlarm.ts), "HH:mm") : "—" },
                           { label: qsTr("Set"), value: String(win.alarms.length) },
                           { label: qsTr("On"), value: String(win.alarms.filter(function (a) { return !a.done; }).length) }]
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                Ghost { icon: "minus"; onTapped: win.alH = (win.alH + 23) % 24 }
                SetNum { text: win.pad(win.alH); size: Theme.instTRead; weight: Font.Bold; lineHeight: 24 }
                Ghost { icon: "plus"; onTapped: win.alH = (win.alH + 1) % 24 }
                Text { renderType: Theme.textCrisp; text: ":"; color: FaceKit.instDim; font.family: FaceKit.fTech; font.pixelSize: Theme.instTRead }
                Ghost { icon: "minus"; onTapped: win.alM = (win.alM + 59) % 60 }
                SetNum { text: win.pad(win.alM); size: Theme.instTRead; weight: Font.Bold; lineHeight: 24 }
                Ghost { icon: "plus"; onTapped: win.alM = (win.alM + 1) % 60 }
                SetField {
                    FieldMenu { target: parent.inputItem }
                    id: alField
                    Layout.fillWidth: true
                    placeholder: qsTr("Label (optional)")
                    onEdited: function (t) { win.alLabel = t; }
                }
                Ghost { icon: "plus"; mark: qsTr("Add alarm"); on: true; onTapped: win.addAlarm() }
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s2
                Repeater {
                    model: 7
                    Ghost {
                        required property int index
                        mark: win.dayNames[index]
                        on: win.alDays.indexOf(index) >= 0
                        onTapped: {
                            var d = win.alDays.slice();
                            var i = d.indexOf(index);
                            if (i >= 0) d.splice(i, 1);
                            else d.push(index);
                            win.alDays = d;
                        }
                    }
                }
                Ghost { mark: qsTr("Weekdays"); onTapped: win.alDays = [0, 1, 2, 3, 4] }
                Ghost { mark: qsTr("Weekend"); onTapped: win.alDays = [5, 6] }
                Ghost { mark: qsTr("Every day"); onTapped: win.alDays = [] }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                Cap { text: qsTr("SOUND") }
                Ghost { icon: "prev"; onTapped: win.alSoundIdx = (win.alSoundIdx + Reminders.soundChoices.length - 1) % Reminders.soundChoices.length }
                Text {
                    renderType: Theme.textCrisp
                    Layout.preferredWidth: 150
                    horizontalAlignment: Text.AlignHCenter
                    text: win.soundName(win.alSoundIdx)
                    color: FaceKit.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.instTBody
                    elide: Text.ElideRight
                }
                Ghost { icon: "next"; onTapped: win.alSoundIdx = win.nextSound(win.alSoundIdx) }
                Ghost { icon: "play"; mark: qsTr("Preview"); onTapped: win.previewSound(win.alSoundIdx) }
                Item { Layout.fillWidth: true }
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Flickable {
                    id: alFlick
                    anchors.fill: parent
                    anchors.rightMargin: Theme.s4
                    clip: true
                    contentWidth: width
                    contentHeight: alPlate.height
                    boundsBehavior: Flickable.StopAtBounds
                    AppPlate {
                        id: alPlate
                        width: parent.width
                        visible: win.alarms.length > 0
                        Repeater {
                            model: win.alarms
                            delegate: AppRow {
                                id: ar
                                required property var modelData
                                required property int index
                                icon: "clock"
                                tappable: false
                                last: ar.index === win.alarms.length - 1
                                title: Qt.formatTime(new Date(ar.modelData.ts), "HH:mm") + "  " + (ar.modelData.text || qsTr("Alarm"))
                                sub: win.alarmDays(ar.modelData) + (ar.modelData.done ? qsTr("  ·  off") : "")
                                SetButton {
                                    small: true; ghost: true; icon: "sound"
                                    text: ar.modelData.sound && ar.modelData.sound.length ? ar.modelData.sound : qsTr("default")
                                    onClicked: win.cycleAlarmSound(ar.modelData)
                                }
                                SetSwitch {
                                    checked: !ar.modelData.done
                                    onToggled: Reminders.toggleDone(ar.modelData.id)
                                }
                                SetButton {
                                    small: true; ghost: true; icon: "trash"
                                    onClicked: Reminders.remove(ar.modelData.id)
                                }
                            }
                        }
                    }
                }
                SetEmpty {
                    visible: win.alarms.length === 0
                    anchors.fill: parent
                    icon: "clock"
                    title: qsTr("No alarms")
                    text: qsTr("Set a time above and press Add alarm.")
                }
                ScrollRail {
                    flick: alFlick
                    visible: win.alarms.length > 0
                    anchors.right: parent.right
                    anchors.top: parent.top; anchors.bottom: parent.bottom
                }
            }
        }

        // ── STOPWATCH ──────────────────────────────────────────────
        ColumnLayout {
            visible: win.page === "stopwatch"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4
            AppInst {
                Layout.fillWidth: true
                label: qsTr("Stopwatch")
                status: win.swRun ? qsTr("Running") : qsTr("Stopped")
                level: win.swRun ? 0 : -1
                readouts: [{ label: qsTr("Laps"), value: String(win.laps.length) }]
                SetNum { id: swLab; text: "00:00.0"; size: Theme.instTHero }
            }
            RowLayout {
                spacing: Theme.s3
                Ghost {
                    icon: win.swRun ? "pause" : "play"
                    mark: win.swRun ? qsTr("Stop") : qsTr("Start")
                    on: true
                    onTapped: {
                        if (win.swRun) {
                            win.swAcc += Date.now() - win.swBase;
                            win.swRun = false;
                            swLab.text = win.swText();
                        } else {
                            win.swBase = Date.now();
                            win.swRun = true;
                        }
                    }
                }
                Ghost {
                    mark: qsTr("Lap")
                    onTapped: {
                        var t = win.swText();
                        win.laps = [t].concat(win.laps);
                    }
                }
                Ghost {
                    icon: "refresh"
                    mark: qsTr("Reset")
                    onTapped: {
                        win.swRun = false;
                        win.swAcc = 0;
                        win.laps = [];
                        swLab.text = "00:00.0";
                    }
                }
            }
            AppPlate {
                visible: win.laps.length > 0
                Repeater {
                    model: win.laps.slice(0, 6)
                    delegate: AppRow {
                        required property var modelData
                        required property int index
                        tappable: false
                        last: index === Math.min(5, win.laps.length - 1)
                        title: qsTr("Lap %1").arg(win.laps.length - index)
                        value: modelData
                    }
                }
            }
            Item { Layout.fillHeight: true }
        }

        // ── TIMER ──────────────────────────────────────────────────
        ColumnLayout {
            visible: win.page === "timer"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4
            AppInst {
                Layout.fillWidth: true
                label: qsTr("Timer")
                status: win.tmRun ? qsTr("Running") : qsTr("Idle")
                level: win.tmRun ? (win.tmLeft < 10 ? 2 : win.tmLeft < 60 ? 1 : 0) : -1
                readouts: [{ label: qsTr("Set"), value: win.pad(win.tmMin) + ":" + win.pad(win.tmSec) },
                           { label: qsTr("Running"), value: String(win.timers.length) }]
                SetNum {
                    text: win.tmText()
                    size: Theme.instTHero
                    color: win.tmRun && win.tmLeft < 10 ? FaceKit.instHot
                         : (win.tmRun && win.tmLeft < 60 ? FaceKit.instWarn : FaceKit.text)
                }
            }
            RowLayout {
                spacing: Theme.s2
                Cap { text: qsTr("MIN") }
                Ghost { icon: "minus"; onTapped: win.tmMin = Math.max(0, win.tmMin - 1) }
                SetNum { text: String(win.tmMin); size: Theme.instTRead; weight: Font.Bold; lineHeight: 24 }
                Ghost { icon: "plus"; onTapped: win.tmMin = Math.min(180, win.tmMin + 1) }
                Item { Layout.preferredWidth: Theme.s4 }
                Cap { text: qsTr("SEC") }
                Ghost { icon: "minus"; onTapped: win.tmSec = Math.max(0, win.tmSec - 5) }
                SetNum { text: String(win.tmSec); size: Theme.instTRead; weight: Font.Bold; lineHeight: 24 }
                Ghost { icon: "plus"; onTapped: win.tmSec = Math.min(55, win.tmSec + 5) }
            }
            RowLayout {
                spacing: Theme.s3
                Ghost {
                    icon: "play"
                    mark: win.tmRun ? qsTr("Add another") : qsTr("Start")
                    on: true
                    onTapped: {
                        var sec = win.tmMin * 60 + win.tmSec;
                        if (sec <= 0) sec = 60;
                        // Reminders owns the countdown, so it still rings with
                        // this window closed.
                        Reminders.startTimer(sec, qsTr("Timer"));
                    }
                }
                Ghost { mark: "+1"; onTapped: win.tmMin = Math.min(180, win.tmMin + 1) }
                Ghost { mark: "+5"; onTapped: win.tmMin = Math.min(180, win.tmMin + 5) }
                Ghost { mark: "+10"; onTapped: win.tmMin = Math.min(180, win.tmMin + 10) }
            }
            AppPlate {
                visible: win.timers.length > 0
                Repeater {
                    model: win.timers
                    delegate: AppRow {
                        id: tmRow
                        required property var modelData
                        required property int index
                        icon: "clock"
                        tappable: false
                        last: tmRow.index === win.timers.length - 1
                        title: win.remainText(tmRow.modelData.ts)
                        sub: tmRow.modelData.text || qsTr("Timer")
                        Ghost { mark: qsTr("Cancel"); onTapped: Reminders.cancelTimer(tmRow.modelData.id) }
                    }
                }
            }
            Item { Layout.fillHeight: true }
        }
    }
}
