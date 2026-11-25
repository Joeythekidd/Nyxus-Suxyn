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

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s3

        Row {
            spacing: Theme.s3
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 7; height: 7; radius: 3.5
                color: win.magma
            }
            Text {
                text: qsTr("CLOCK")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
            }
        }
        // Things that have gone off (alarm / timer / reminder) and are waiting
        // for you. Snooze 5/10 re-arms it; Dismiss clears it. The same list is
        // reachable with `qs ipc call reminders snooze 10` / `dismiss`.
        Repeater {
            model: win.ringing
            delegate: Rectangle {
                id: ringRow
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                radius: Theme.r1
                color: Theme.elevated
                border.width: 1
                border.color: win.magma
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    anchors.rightMargin: Theme.s3
                    spacing: Theme.s3
                    Text {
                        Layout.fillWidth: true
                        text: ringRow.modelData.text
                        color: win.magma
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        font.weight: Theme.wStrong
                        elide: Text.ElideRight
                    }
                    Ghost { mark: qsTr("Snooze 5"); onTapped: Reminders.snooze(ringRow.modelData.id, 5) }
                    Ghost { mark: qsTr("Snooze 10"); onTapped: Reminders.snooze(ringRow.modelData.id, 10) }
                    Ghost { mark: qsTr("Dismiss"); danger: true; onTapped: Reminders.dismiss(ringRow.modelData.id) }
                }
            }
        }

        Row {
            spacing: 6
            Ghost { mark: qsTr("World"); on: win.page === "world"; onTapped: win.page = "world" }
            Ghost { mark: qsTr("Alarms"); on: win.page === "alarms"; onTapped: win.page = "alarms" }
            Ghost { mark: qsTr("Stopwatch"); on: win.page === "stopwatch"; onTapped: win.page = "stopwatch" }
            Ghost { mark: qsTr("Timer"); on: win.page === "timer"; onTapped: win.page = "timer" }
        }

        // ── WORLD ──────────────────────────────────────────────────
        ColumnLayout {
            visible: win.page === "world"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 120
                radius: Theme.r2
                color: Theme.elevated
                border.width: 1
                border.color: Theme.soften(win.iceFocus, 0.75)
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 8
                    width: 10; height: 1
                    color: Theme.soften(Theme.teal, 0.38)
                }
                Column {
                    anchors.centerIn: parent
                    spacing: 2
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: win.localTime
                        color: Theme.text
                        font.family: Theme.fNum
                        font.pixelSize: Theme.typePx(42)
                        font.weight: Font.DemiBold
                        font.features: ({ "tnum": 1 })
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: win.localDate
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s3
                Repeater {
                    model: win.zoneTimes
                    Rectangle {
                        required property var modelData
                        width: 220; height: 72
                        radius: Theme.r1
                        color: Theme.elevated
                        border.width: 1
                        border.color: Theme.soften(win.iceHair, 0.45)
                        Column {
                            anchors.fill: parent
                            anchors.margins: Theme.s4
                            spacing: 2
                            Text {
                                text: modelData.city
                                color: Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                            Text {
                                text: modelData.time
                                color: Theme.text
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tHead
                                font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                            }
                            Text {
                                text: modelData.band + "  ·  " + modelData.date
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                        }
                        Text {
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            text: qsTr("×")
                            color: zHov.hovered ? win.magma : Theme.textDim
                            font.pixelSize: Theme.tCaption
                            HoverHandler { id: zHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: win.dropZone(modelData.zone) }
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    radius: Theme.r1
                    color: Theme.soften(Theme.void_, 0.62)
                    border.width: 1
                    border.color: Theme.soften(win.iceHair, 0.45)
                    TextInput {
                        id: zoneField
                        anchors.fill: parent
                        anchors.margins: 8
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        onTextChanged: win.zoneDraft = text
                        Keys.onReturnPressed: win.addZone()
                    }
                    Text {
                        anchors.fill: zoneField
                        visible: zoneField.text.length === 0 && !zoneField.activeFocus
                        text: qsTr("Add a city, e.g. Europe/Berlin")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        enabled: false
                    }
                }
                Ghost { mark: qsTr("Add"); onTapped: win.addZone() }
            }
        }

        // ── ALARMS ─────────────────────────────────────────────────
        ColumnLayout {
            visible: win.page === "alarms"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s3
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                Ghost { mark: "−"; onTapped: win.alH = (win.alH + 23) % 24 }
                Text {
                    text: win.pad(win.alH)
                    color: Theme.text
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tHead
                    font.features: ({ "tnum": 1 })
                }
                Ghost { mark: "+"; onTapped: win.alH = (win.alH + 1) % 24 }
                Text { text: ":"; color: Theme.textDim; font.pixelSize: Theme.tHead }
                Ghost { mark: "−"; onTapped: win.alM = (win.alM + 59) % 60 }
                Text {
                    text: win.pad(win.alM)
                    color: Theme.text
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tHead
                    font.features: ({ "tnum": 1 })
                }
                Ghost { mark: "+"; onTapped: win.alM = (win.alM + 1) % 60 }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    radius: Theme.r1
                    color: Theme.soften(Theme.void_, 0.62)
                    border.width: 1
                    border.color: Theme.soften(win.iceHair, 0.45)
                    TextInput {
                        id: alField
                        anchors.fill: parent
                        anchors.margins: 8
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        onTextChanged: win.alLabel = text
                    }
                    Text {
                        anchors.fill: alField
                        visible: alField.text.length === 0 && !alField.activeFocus
                        text: qsTr("Label (optional)")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        enabled: false
                    }
                }
                Ghost { mark: qsTr("Add alarm"); onTapped: win.addAlarm() }
            }
            Row {
                spacing: 4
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
            Row {
                spacing: Theme.s2
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Sound")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                }
                Ghost { mark: "‹"; onTapped: win.alSoundIdx = (win.alSoundIdx + Reminders.soundChoices.length - 1) % Reminders.soundChoices.length }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 150
                    horizontalAlignment: Text.AlignHCenter
                    text: win.soundName(win.alSoundIdx)
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                }
                Ghost { mark: "›"; onTapped: win.alSoundIdx = win.nextSound(win.alSoundIdx) }
                Ghost { mark: qsTr("Preview"); onTapped: win.previewSound(win.alSoundIdx) }
            }
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: alCol.height
                Column {
                    id: alCol
                    width: parent.width
                    spacing: 4
                    Repeater {
                        model: win.alarms
                        delegate: Item {
                            required property var modelData
                            required property int index
                            width: alCol.width
                            height: 52
                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.r1
                                color: Theme.elevated
                                border.width: 1
                                border.color: Theme.soften(win.iceHair, 0.45)
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.s5
                                text: Qt.formatTime(new Date(modelData.ts), "HH:mm")
                                color: modelData.done ? Theme.textDim : Theme.text
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tHead
                                font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 88
                                text: (modelData.text || qsTr("Alarm")) + "  ·  " + win.alarmDays(modelData)
                                      + (modelData.done ? qsTr("  ·  off") : "")
                                color: Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: toggleMark.left
                                anchors.rightMargin: Theme.s4
                                text: "♪ " + (modelData.sound && modelData.sound.length ? modelData.sound : qsTr("default"))
                                color: sndHov.hovered ? Theme.text : Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                HoverHandler { id: sndHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: win.cycleAlarmSound(modelData) }
                            }
                            Text {
                                id: toggleMark
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: delMark.left
                                anchors.rightMargin: Theme.s4
                                text: modelData.done ? qsTr("Turn on") : qsTr("Turn off")
                                color: tgHov.hovered ? Theme.text : win.iceFocus
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                font.weight: Theme.wStrong
                                HoverHandler { id: tgHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: Reminders.toggleDone(modelData.id) }
                            }
                            Text {
                                id: delMark
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.s4
                                text: qsTr("Delete")
                                color: adHov.hovered ? Theme.paintLayers.magma[0] : win.magma
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                font.weight: Theme.wStrong
                                HoverHandler { id: adHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: Reminders.remove(modelData.id) }
                            }
                        }
                    }
                    Text {
                        visible: win.alarms.length === 0
                        text: qsTr("No alarms. Add one above.")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        topPadding: Theme.s4
                    }
                }
            }
        }

        // ── STOPWATCH ──────────────────────────────────────────────
        ColumnLayout {
            visible: win.page === "stopwatch"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Item { Layout.fillHeight: true }
            Text {
                id: swLab
                Layout.alignment: Qt.AlignHCenter
                text: "00:00.0"
                color: Theme.text
                font.family: Theme.fNum
                font.pixelSize: Theme.typePx(48)
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
            }
            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: Theme.s3
                Ghost {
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
                    mark: qsTr("Reset")
                    onTapped: {
                        win.swRun = false;
                        win.swAcc = 0;
                        win.laps = [];
                        swLab.text = "00:00.0";
                    }
                }
            }
            Repeater {
                model: win.laps
                Text {
                    required property var modelData
                    required property int index
                    Layout.alignment: Qt.AlignHCenter
                    text: (index + 1) + "  ·  " + modelData
                    color: Theme.textMuted
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tBody
                    font.features: ({ "tnum": 1 })
                }
            }
            Item { Layout.fillHeight: true }
        }

        // ── TIMER ──────────────────────────────────────────────────
        ColumnLayout {
            visible: win.page === "timer"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Item { Layout.fillHeight: true }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: win.tmText()
                color: win.tmRun && win.tmLeft < 10 ? win.magma
                     : (win.tmRun && win.tmLeft < 60 ? Theme.gold : Theme.text)
                font.family: Theme.fNum
                font.pixelSize: Theme.typePx(48)
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
            }
            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: Theme.s3
                Text { text: qsTr("min"); color: Theme.textDim; font.pixelSize: Theme.tCaption; anchors.verticalCenter: parent.verticalCenter }
                Ghost { mark: "−"; onTapped: win.tmMin = Math.max(0, win.tmMin - 1) }
                Text {
                    text: String(win.tmMin)
                    color: Theme.text
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tHead
                    anchors.verticalCenter: parent.verticalCenter
                }
                Ghost { mark: "+"; onTapped: win.tmMin = Math.min(180, win.tmMin + 1) }
                Text { text: qsTr("sec"); color: Theme.textDim; font.pixelSize: Theme.tCaption; anchors.verticalCenter: parent.verticalCenter }
                Ghost { mark: "−"; onTapped: win.tmSec = Math.max(0, win.tmSec - 5) }
                Text {
                    text: String(win.tmSec)
                    color: Theme.text
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tHead
                    anchors.verticalCenter: parent.verticalCenter
                }
                Ghost { mark: "+"; onTapped: win.tmSec = Math.min(55, win.tmSec + 5) }
            }
            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: Theme.s3
                Ghost {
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
                Ghost { mark: "+1"; onTapped: win.tmMin += 1 }
                Ghost { mark: "+5"; onTapped: win.tmMin += 5 }
                Ghost { mark: "+10"; onTapped: win.tmMin += 10 }
            }
            Repeater {
                model: win.timers
                delegate: Row {
                    id: tmRow
                    required property var modelData
                    Layout.alignment: Qt.AlignHCenter
                    spacing: Theme.s3
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.remainText(tmRow.modelData.ts)
                        color: Theme.textMuted
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tBody
                        font.features: ({ "tnum": 1 })
                    }
                    Ghost { mark: qsTr("Cancel"); danger: true; onTapped: Reminders.cancelTimer(tmRow.modelData.id) }
                }
            }
            Item { Layout.fillHeight: true }
        }
    }
}
