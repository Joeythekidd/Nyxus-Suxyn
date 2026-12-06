// Nyxus Suxyn — the Run dialog (Super+Shift+D; `qs ipc call nyxus rundialog`; Q-037, run-dialog).
// Super+R is NOT Run on Nyxus (decision #43): it stays the clipboard history (nyxus-clip toggle).
//
// Windows' Run box, in the Nyxus look: one line, "Open:", that takes a program, a folder, a document or a web
// address. It is the ONE place a typed line is run: Start's "> command" mode and `qs ipc call nyxus run <line>`
// hand their line to it (Bus.openRun), so every way of running a line checks that the thing exists, remembers
// it, and says in a sentence what went wrong instead of doing nothing.
//
//   Enter runs it · Esc / click outside closes · Up / Down walk the history · what is typed completes from
//   history (the completed part is selected, Backspace drops it) · "Run in a terminal" keeps the output on
//   screen until Enter (in the default terminal: nyxus-default-app terminal -e …) · Browse… picks a file with
//   the system file picker.
//
// What the line means (RunLogic.js, tested in tests/test_run_logic.js): a web address opens in the browser, a
// path opens with its default app (a folder in Files) or runs if it is an executable file, anything else is a
// command line for `sh -c`. Nothing runs until the first word is known to exist.
// History: ~/.local/state/nyxus/run-history, newest first, 30 lines, shared with Start.
// No "run as administrator": that is a polkit prompt, and this shell never raises one on its own.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "RunLogic.js" as RunLogic

PanelWindow {
    id: rd

    // `quiet`: a line handed in to run at once shows no card unless it fails
    property bool quiet: false
    property string errorText: ""
    property bool busy: false
    property bool inTerm: false
    property bool picking: false
    property var history: []
    property int histAt: -1
    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string histFile: rd.home + "/.local/state/nyxus/run-history"
    readonly property bool shown: Bus.runOpen && !rd.quiet && !rd.picking

    visible: rd.shown || lingerT.running
    Timer { id: lingerT; interval: Theme.durSink + 80 }
    Connections {
        target: Bus
        function onRunOpenChanged() {
            if (!Bus.runOpen) { lingerT.restart(); rd.picking = false; rd.quiet = false; }
        }
        function onRunSeqChanged() { if (Bus.runOpen) rd.begin(); }
        // D5: any other surface that takes the keyboard closes the Run card (the Bus toggles do it too; this
        // also catches a surface opened by setting its flag directly)
        function onLauncherOpenChanged() { if (Bus.launcherOpen) Bus.runOpen = false; }
        function onFlyoutOpenChanged() { if (Bus.flyoutOpen) Bus.runOpen = false; }
        function onTaskViewOpenChanged() { if (Bus.taskViewOpen) Bus.runOpen = false; }
        function onPowerOpenChanged() { if (Bus.powerOpen) Bus.runOpen = false; }
        function onSecurityOpenChanged() { if (Bus.securityOpen) Bus.runOpen = false; }
        function onEmojiOpenChanged() { if (Bus.emojiOpen) Bus.runOpen = false; }
        function onClockOpenChanged() { if (Bus.clockOpen) Bus.runOpen = false; }
    }
    mask: Region { width: rd.shown ? rd.width : 0; height: rd.shown ? rd.height : 0 }

    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: rd.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "nyxus-run"

    property real _p: rd.shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: rd.shown ? Theme.curveRise : Theme.curveSink } }

    // ── the run ───────────────────────────────────────────────────────────
    function begin() {
        rd.errorText = ""; rd.busy = false; rd.histAt = -1; rd.inTerm = false
        rd.history = []
        histProc.running = false; histProc.running = true
        field.text = Bus.runPrefill
        rd.quiet = Bus.runGo && Bus.runPrefill.length > 0
        if (rd.quiet) rd.go(Bus.runPrefill)
        else focusSoon.restart()
    }
    Timer { id: focusSoon; interval: 60; onTriggered: { field.focusField(); field.inputItem.selectAll(); } }

    function go(line) {
        var c = RunLogic.classify(line, { home: rd.home })
        if (c.kind === "empty") return
        rd.errorText = ""
        rd.pending = c
        rd.pendingLine = String(line).trim()
        if (c.kind === "url") { rd.launchNow("exec"); return }
        rd.busy = true
        probe.command = ["sh", "-c", RunLogic.PROBE, "p", c.kind === "path" ? "path" : "command",
                         c.kind === "path" ? c.path : c.word]
        probe.running = false
        probe.running = true
    }
    property var pending: null
    property string pendingLine: ""
    Process {
        id: probe
        stdout: StdioCollector {
            onStreamFinished: {
                rd.busy = false
                var how = String(this.text).trim()
                if (how === "exec" || how === "open") rd.launchNow(how)
                else rd.fail(RunLogic.missingText(rd.pending, rd.pendingLine))
            }
        }
    }
    function launchNow(how) {
        var argv = RunLogic.launchArgv(rd.pending, how, { terminal: rd.inTerm })
        WinCtl.spawn(argv, rd.pendingLine)              // Q-033: the window it opens is the user's (focus guard)
        Quickshell.execDetached(["sh", "-c",
            "f=\"$2\"; mkdir -p \"$(dirname \"$f\")\"; { printf '%s\\n' \"$1\"; grep -vxF -- \"$1\" \"$f\" 2>/dev/null; } | head -30 > \"$f.new\" && mv \"$f.new\" \"$f\"",
            "h", rd.pendingLine, rd.histFile])
        Bus.runOpen = false
        Bus.appLaunched()
    }
    function fail(why) {
        rd.errorText = why
        rd.quiet = false
        errShake.restart()
        Qt.callLater(function () { field.focusField(); })
    }
    Process {
        id: histProc
        command: ["sh", "-c", "head -30 \"$1\" 2>/dev/null", "h", rd.histFile]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = String(this.text).split("\n"), a = []
                for (var i = 0; i < l.length; i++) if (l[i].trim().length) a.push(l[i].trim())
                rd.history = a
            }
        }
    }

    // ── Browse… : the system file picker (Files in pick mode), the same call Notes uses ──
    function browse() {
        var out = (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/nyxus-run-pick-" + Date.now()
        var spec = JSON.stringify({ kind: "open", title: qsTr("Browse"), accept: qsTr("Open") })
        rd.picking = true
        pickProc.command = ["sh", "-c",
            'out="$1"; rm -f "$out"; r=$(qs ipc call files pickx "$out" "$2"); case "$r" in "pick open") ;; *) echo "__ERR__ $r"; exit 0;; esac; '
            + 'n=0; while [ ! -s "$out" ] && [ $n -lt 4500 ]; do sleep 0.2; n=$((n+1)); done; cat "$out"; rm -f "$out"', "sh", out, spec]
        pickProc.running = false
        pickProc.running = true
    }
    Process {
        id: pickProc
        stdout: StdioCollector {
            onStreamFinished: {
                rd.picking = false
                var t = String(this.text).trim()
                if (t.indexOf("__ERR__") === 0) { rd.errorText = qsTr("The file picker is busy. Close it and try again."); }
                else if (t.length && t !== "__CANCEL__") {
                    var l = t.split("\n")[0]
                    if (l.length && l.charAt(0) !== "#")
                        field.text = /\s/.test(l) ? "'" + l.replace(/'/g, "'\\''") + "'" : l
                }
                focusSoon.restart()
            }
        }
    }

    // ── typing: inline completion + history walk ───────────────────────────
    property int _prevLen: 0
    function onTyped(t) {
        rd.errorText = ""
        rd.histAt = -1
        var deleting = t.length < rd._prevLen      // Backspace / Delete: do not put the completion straight back
        rd._prevLen = t.length
        if (deleting) return
        var full = RunLogic.complete(rd.history, t)
        if (full.length) {
            var n = t.length
            field.text = full
            rd._prevLen = full.length
            field.inputItem.select(n, full.length)
        }
    }
    function walk(d) {
        var list = rd.history
        if (!list.length) return
        var at = rd.histAt + d
        if (at < -1) at = list.length - 1
        if (at >= list.length) at = -1
        rd.histAt = at
        field.text = at < 0 ? "" : list[at]
        rd._prevLen = field.text.length
        field.inputItem.cursorPosition = field.text.length
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.soften(Theme.void_, 0.78)
        opacity: rd._p
    }
    // a click outside the card closes it
    MouseArea { anchors.fill: parent; onClicked: Bus.runOpen = false }

    FocusScope {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -Theme.s10 + (1 - rd._p) * Theme.openRisePx
        opacity: rd._p
        width: 540
        height: col.implicitHeight + 2 * Theme.s7
        focus: true
        Accessible.role: Accessible.Dialog
        Accessible.name: qsTr("Run")
        Accessible.description: qsTr("Type the name of a program, folder, document or web address.")

        Keys.onEscapePressed: function (ev) { Bus.runOpen = false; ev.accepted = true }
        // a one-line field leaves Up / Down alone, so they arrive here: walk the history
        Keys.onUpPressed: function (ev) { rd.walk(1); ev.accepted = true }
        Keys.onDownPressed: function (ev) { rd.walk(-1); ev.accepted = true }

        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }
        MouseArea { anchors.fill: parent; onPressed: card.forceActiveFocus() }

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s7 }
            spacing: Theme.s5

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                SetGlyph { Layout.alignment: Qt.AlignTop; name: "term"; size: Theme.iconRow; color: Theme.textBase }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("RUN")
                        font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro * 2
                        color: Theme.copper
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Open a program, folder or web address")
                        font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle
                        font.letterSpacing: Theme.trackTitle
                        color: Theme.text
                    }
                    Text {
                        Layout.fillWidth: true
                        renderType: Theme.textCrisp
                        wrapMode: Text.WordWrap
                        text: qsTr("Type its name, a path such as ~/Documents, or an address. Nyxus opens it for you.")
                        font.family: Theme.fUi; font.pixelSize: Theme.tBody
                        color: Theme.textMuted
                    }
                }
            }

            SetField {
                id: field
                Layout.fillWidth: true
                placeholder: qsTr("Open:")
                invalid: rd.errorText.length > 0
                transform: Translate { x: rd._shake }
                onEdited: function (t) { rd.onTyped(t) }
                onAccepted: rd.go(field.text)
                Accessible.name: qsTr("Open")
            }

            // what went wrong, in a sentence
            RowLayout {
                Layout.fillWidth: true
                visible: rd.errorText.length > 0
                spacing: Theme.s4
                SetGlyph { Layout.alignment: Qt.AlignTop; name: "warn"; size: Theme.iconMenu; color: Theme.warn }
                Text {
                    Layout.fillWidth: true
                    renderType: Theme.textCrisp
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText         // a typed line is never markup
                    text: rd.errorText
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody
                    color: Theme.warn
                    Accessible.role: Accessible.AlertMessage
                    Accessible.name: text
                }
            }

            // recent lines: click one to fill the box, double-click to run it
            ColumnLayout {
                Layout.fillWidth: true
                visible: rd.history.length > 0
                spacing: Theme.s1
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("RECENT")
                    font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Font.Medium
                    font.letterSpacing: Theme.trackMicro * 2
                    color: Theme.textDim
                }
                Repeater {
                    model: rd.history.slice(0, 5)
                    Item {
                        id: hr
                        required property string modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.s9
                        readonly property bool cur: rd.histAt === hr.index
                        HoverWash { anchors.fill: parent; radius: Theme.r1; hovered: hh.hovered || hr.cur; pressed: ht.pressed }
                        SetGlyph { x: Theme.s4; anchors.verticalCenter: parent.verticalCenter; name: "history"; size: Theme.iconSmallMax; color: Theme.textDim }
                        Text {
                            x: Theme.s4 + Theme.iconSmallMax + Theme.s4
                            width: parent.width - x - Theme.s4
                            anchors.verticalCenter: parent.verticalCenter
                            renderType: Theme.textCrisp
                            elide: Text.ElideRight
                            textFormat: Text.PlainText     // history is typed text: never markup
                            text: hr.modelData
                            font.family: Theme.fUi; font.pixelSize: Theme.tBody
                            color: Theme.text
                        }
                        HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            id: ht
                            onTapped: { field.text = hr.modelData; rd._prevLen = field.text.length; field.focusField(); rd.histAt = hr.index }
                            onDoubleTapped: { field.text = hr.modelData; rd.go(hr.modelData) }
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: hr.modelData
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s4
                SetButton {
                    text: qsTr("Run in a terminal")
                    icon: "term"
                    ghost: true
                    checked: rd.inTerm
                    onClicked: rd.inTerm = !rd.inTerm
                }
                Item { Layout.fillWidth: true }
                SetButton { text: qsTr("Browse…"); onClicked: rd.browse() }
                SetButton { text: qsTr("Cancel"); onClicked: Bus.runOpen = false }
                SetButton {
                    id: okBtn
                    text: qsTr("Open")
                    primary: true
                    busy: rd.busy
                    busyText: qsTr("Checking…")
                    enabled: field.text.trim().length > 0
                    onClicked: rd.go(field.text)
                }
            }
        }
    }

    // a refused line shakes the box once (a short, quiet nudge; Reduce motion turns it into nothing)
    property real _shake: 0
    SequentialAnimation {
        id: errShake
        NumberAnimation { target: rd; property: "_shake"; to: Theme.stillMotion ? 0 : -6; duration: 45 }
        NumberAnimation { target: rd; property: "_shake"; to: Theme.stillMotion ? 0 : 6; duration: 70 }
        NumberAnimation { target: rd; property: "_shake"; to: 0; duration: 45 }
    }
}
