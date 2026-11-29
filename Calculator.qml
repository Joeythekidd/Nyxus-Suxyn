pragma ComponentBehavior: Bound
// Nyxus Suxyn — CALCULATOR. Glass app. Replaces GTK nyxus_calculator.py.
//
// Widget recipe (owner capture of the desktop chips):
//   glacier[5] #b7e6f2  pale ice FILL (meters, identity, equals wash)
//   glacier[4] #4f7fa6  1 px seam only
//   glacier[0] #7fe8ff  hover / focus / pressed ring
//   glacier[6] #eefcff  peak type (clock numerals, digit glyphs)
//   Theme.elevated      key floor    Theme.surface  aux floor
//   Theme.goldGlow      kicker pip   no magma on C
// Pad is the signature: IceKey tiles, same ladder as the GTK IceKey,
// painted in QML so the pad is one hue family at five depths.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Calculator")
    iconName: "nyxus-calculator"
    subtitleText: win.degrees ? qsTr("DEG") : qsTr("RAD")
    open: Bus.calculatorOpen
    onDismissed: Bus.calculatorOpen = false

    implicitWidth: 400
    implicitHeight: 720
    minimumSize: Qt.size(360, 560)

    property string expr: ""
    property string result: "0"
    property var tape: []
    property var baseRows: []
    property real memory: 0
    property bool awaiting: false
    property string lastRaw: ""          // the last result as a plain number (no thousands commas)

    readonly property bool degrees: SettingsStore.stringValue("app_calc_angle", "Degrees") !== "Radians"
    readonly property bool group: SettingsStore.boolValue("app_calc_thousands", true)
    readonly property int precision: Math.round(SettingsStore.numberValue("app_calc_precision", 10))
    readonly property bool copyOnEquals: SettingsStore.boolValue("app_calc_copy_on_equals", false)

    // Widget recipe only. glacier[0] #7fe8ff is the teal the owner
    // keeps catching — it is hover light on a chip rim, never a fill
    // and never a glyph. Pale identity is glacier[5]; seams are
    // glacier[4]; numerals are Theme.text, same as the clock.
    readonly property color ice: Theme.lookPale
    readonly property color iceHair: Theme.lookSeam
    readonly property color iceFocus: Theme.lookHot

    function io() {
        return (Quickshell.env("HOME") || "") + "/.config/quickshell/calc-io.py";
    }

    function toggleAngle() {
        SettingsStore.setValue("app_calc_angle", win.degrees ? "Radians" : "Degrees");
    }

    function toggleGroup() {
        SettingsStore.setValue("app_calc_thousands", !win.group);
    }

    function roleOf(k) {
        if (k === "=") return "equals";
        if (k === "C") return "clear";
        if ("÷×−+".indexOf(k) >= 0) return "op";
        if ("()%".indexOf(k) >= 0) return "aux";
        return "digit";
    }

    function press(k) {
        if (k === "C") {
            win.expr = "";
            win.result = "0";
            win.lastRaw = "";
            win.baseRows = [];
            win.awaiting = false;
            return;
        }
        if (k === "=") {
            win.evaluateNow();
            return;
        }
        if (win.awaiting) {
            // After "=": a digit starts a NEW sum; an operator carries on FROM THE RESULT
            // (2+3 = 5, then × 2 gives 10, not 2+3×2 = 8).
            if ("0123456789.".indexOf(k) >= 0) {
                win.expr = k;
                win.awaiting = false;
                return;
            }
            if ("÷×−+%^".indexOf(k) >= 0 && win.lastRaw.length) {
                win.expr = win.lastRaw + k;
                win.awaiting = false;
                return;
            }
        }
        win.awaiting = false;
        win.expr += k;
    }
    function backspace() {
        if (win.awaiting) { win.awaiting = false; }
        win.expr = win.expr.slice(0, -1);
    }
    function copyResult() {
        var t = win.lastRaw.length ? win.lastRaw : String(win.result).replace(/,/g, "");
        Quickshell.execDetached(["wl-copy", "-n", "--", t]);
    }
    function pasteNumber() {
        pasteProc.running = false;
        pasteProc.running = true;
    }
    function reuse(raw) {
        // click a history line: its result goes into the sum (a new one if "=" was just pressed)
        if (!raw || !String(raw).length) return;
        if (win.awaiting) { win.expr = ""; win.awaiting = false; }
        win.expr += String(raw);
    }

    function evaluateNow() {
        if (win.expr.length === 0)
            return;
        evalProc.command = ["python3", win.io(), JSON.stringify({
            expr: win.expr,
            degrees: win.degrees,
            group: win.group,
            precision: win.precision
        })];
        evalProc.running = false;
        evalProc.running = true;
    }

    function mem(op) {
        var n = Number(win.result);
        if (op === "MC") win.memory = 0;
        else if (op === "MR") {
            win.expr += String(win.memory);
            win.awaiting = false;
        } else if (op === "M+") {
            if (!isNaN(n)) win.memory += n;
        } else if (op === "M−" || op === "M-") {
            if (!isNaN(n)) win.memory -= n;
        }
    }

    function sci(sk) {
        win.awaiting = false;
        win.expr += sk;
    }

    onVisibleChanged: if (win.visible) padFocus.forceActiveFocus()

    IpcHandler {
        target: "calculator"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.calculatorOpen = true;
            return "calculator";
        }
        function dismiss(): string {
            Bus.calculatorOpen = false;
            return "hidden";
        }
        // test hooks
        function press(k: string): string { win.press(k); return win.expr + " | " + win.result; }
        function back(): string { win.backspace(); return win.expr; }
        function copy(): string { win.copyResult(); return "copied " + win.lastRaw; }
        function paste(): string { win.pasteNumber(); return "pasting"; }
        function reuse(raw: string): string { win.reuse(raw); return win.expr; }
        function state(): string { return win.expr + " | " + win.result + " | raw=" + win.lastRaw + " | tape=" + win.tape.length; }
    }

    Process {
        id: pasteProc
        running: false
        command: ["wl-paste", "-n"]
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                // only something that looks like a number or a sum is accepted
                if (t.length === 0 || t.length > 64 || !/^[0-9.,+\-*\/×÷−()^% eE]+$/.test(t)) return;
                t = t.replace(/,/g, "").replace(/\s+/g, "");
                if (win.awaiting) { win.expr = ""; win.awaiting = false; }
                win.expr += t;
            }
        }
    }
    Process {
        id: evalProc
        running: false
        command: ["python3", win.io(), "{\"expr\":\"\"}"]
        stdout: StdioCollector {
            onStreamFinished: {
                var j;
                try { j = JSON.parse(String(this.text)); }
                catch (e) { win.result = qsTr("Error"); return; }
                if (!j.ok) {
                    win.result = qsTr("Error");
                    win.baseRows = [];
                    return;
                }
                win.result = j.text;
                win.lastRaw = (typeof j.value === "number" && isFinite(j.value)) ? String(j.value) : String(j.text).replace(/,/g, "");
                win.baseRows = j.bases || [];
                var next = win.tape.slice();
                next.unshift({ expr: win.expr, result: j.text, raw: win.lastRaw });
                if (next.length > 24)
                    next = next.slice(0, 24);
                win.tape = next;
                win.awaiting = true;
                if (win.copyOnEquals && String(j.text).length > 0)
                    Quickshell.execDetached(["wl-copy", "-n", "--", String(j.text)]);
            }
        }
    }

    // v2 key: an etched tile (cut TL/BR 8), digits quiet, operators accent,
    // equals lit (gradient, glow). Behaviour (role, caption, tapped) unchanged.
    component IceKey: Item {
        id: key
        property string caption: ""
        property string role: "digit"
        signal tapped()

        Layout.fillWidth: true
        Layout.fillHeight: true
        implicitHeight: 48
        implicitWidth: 72

        readonly property bool prize: key.role === "equals"
        readonly property bool hot: keyHov.hovered || tap.pressed

        SetEtch {
            anchors.fill: parent
            cut: Theme.instChamfer
            gradient: key.prize
            fillTop: Theme.soften(Theme.accent, 0.55)
            fill: key.prize ? Theme.soften(Theme.accent, 0.30)
                : key.hot ? FaceKit.instWashHot
                : key.role === "aux" ? "transparent" : FaceKit.instWash
            edge: key.prize ? Theme.soften(Theme.accent, 0.90) : key.hot ? FaceKit.instLine : FaceKit.instLineSoft
        }
        Text {
            anchors.centerIn: parent
            text: key.caption
            color: key.prize ? FaceKit.instInk
                 : (key.role === "op" || key.role === "clear") ? Theme.accent
                 : key.role === "aux" ? FaceKit.instMuted : FaceKit.text
            font.family: FaceKit.fNum
            font.pixelSize: Theme.instTRead
            font.weight: Font.Bold
            renderType: Theme.textRender
        }
        HoverHandler { id: keyHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tap; onTapped: key.tapped() }
    }

    component GhostPill: SetButton {
        id: pill
        property string caption: ""
        property bool on: false
        signal tapped()
        text: pill.caption
        small: true
        ghost: !pill.on
        onClicked: pill.tapped()
    }

    Item {
        id: padFocus
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (e) {
            var t = e.text;
            var ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
            if (ctrl) {
                if (e.key === Qt.Key_C) { win.copyResult(); e.accepted = true; }
                else if (e.key === Qt.Key_V) { win.pasteNumber(); e.accepted = true; }
                else if (e.key === Qt.Key_W || e.key === Qt.Key_Q) { win.dismiss(); e.accepted = true; }
                return;
            }
            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                win.press("="); e.accepted = true;
            } else if (e.key === Qt.Key_Escape || e.key === Qt.Key_Delete) {
                win.press("C"); e.accepted = true;
            } else if (e.key === Qt.Key_Backspace) {
                win.backspace(); e.accepted = true;
            } else if (t === "x" || t === "X") { win.press("×"); e.accepted = true; }
            else if (t === "^") { win.press("^"); e.accepted = true; }
            else if (t === "*") { win.press("×"); e.accepted = true; }
            else if (t === "/") { win.press("÷"); e.accepted = true; }
            else if (t === "-") { win.press("−"); e.accepted = true; }
            else if (t === ",") { win.press("."); e.accepted = true; }
            else if (t.length === 1 && "0123456789.+%()=".indexOf(t) >= 0) {
                win.press(t); e.accepted = true;
            }
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: Theme.s4

            AppInst {
                Layout.fillWidth: true
                label: qsTr("Display")
                status: win.degrees ? qsTr("Deg") : qsTr("Rad")
                level: -1
                live: win.memory !== 0 ? qsTr("M") : ""
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 72
                    SetNum {
                        id: bigNum
                        family: FaceKit.fNum
                        anchors.right: parent.right
                        anchors.top: parent.top
                        text: win.result
                        size: win.result.length > 11 ? Theme.instTNum : Theme.instTHero
                        // too long even for 32: let the left end scroll off
                        scale: Math.min(1, parent.width / Math.max(1, implicitWidth))
                        transformOrigin: Item.TopRight
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        width: parent.width
                        text: win.expr.length > 0 ? win.expr : " "
                        color: FaceKit.instDim
                        font.family: FaceKit.fNum
                        font.pixelSize: Theme.instTCap
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideLeft
                        maximumLineCount: 1
                        wrapMode: Text.NoWrap
                        renderType: Theme.textRender
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                GhostPill { caption: "1,000"; on: win.group; onTapped: win.toggleGroup() }
                GhostPill { caption: win.degrees ? qsTr("DEG") : qsTr("RAD"); onTapped: win.toggleAngle() }
                Item { Layout.fillWidth: true }
                Repeater {
                    model: ["MC", "MR", "M+", "M−"]
                    GhostPill {
                        required property string modelData
                        caption: modelData
                        onTapped: win.mem(modelData)
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 4
                rowSpacing: Theme.s2
                columnSpacing: Theme.s2
                Repeater {
                    model: ["sqrt(", "^", "pi", "ln(", "log(", "sin(", "cos(", "tan("]
                    GhostPill {
                        required property string modelData
                        Layout.fillWidth: true
                        caption: modelData.replace("(", "")
                        onTapped: win.sci(modelData)
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: 4
                rowSpacing: Theme.s3
                columnSpacing: Theme.s3
                Repeater {
                    model: [
                        "(", ")", "%", "C",
                        "7", "8", "9", "÷",
                        "4", "5", "6", "×",
                        "1", "2", "3", "−",
                        "0", ".", "=", "+"
                    ]
                    IceKey {
                        required property string modelData
                        caption: modelData
                        role: win.roleOf(modelData)
                        onTapped: win.press(modelData)
                    }
                }
            }

            RowLayout {
                visible: win.baseRows.length > 0
                Layout.fillWidth: true
                spacing: Theme.s4
                Repeater {
                    model: win.baseRows
                    Text {
                        renderType: Theme.textCrisp
                        required property var modelData
                        Layout.fillWidth: true
                        text: modelData.k + "  " + modelData.v
                        color: Theme.textMuted
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tMicro
                        font.features: ({ "tnum": 1 })
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        wrapMode: Text.NoWrap
                        clip: true
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 96
                visible: win.tape.length > 0
                clip: true
                ColumnLayout {
                    anchors.fill: parent
                    spacing: Theme.s2
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("HISTORY  (click a line to reuse its answer)")
                            color: FaceKit.instDim
                            font.family: FaceKit.fNum
                            font.pixelSize: Theme.instTLabel
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.16 * Theme.instTLabel
                        }
                        Item { Layout.fillWidth: true }
                        SetButton { text: qsTr("Clear history"); small: true; ghost: true; onClicked: win.tape = [] }
                    }
                    ListView {
                        id: tapeList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: win.tape
                        boundsBehavior: Flickable.StopAtBounds
                        delegate: Item {
                            id: trow
                            required property var modelData
                            width: tapeList.width
                            height: 24
                            Rectangle { anchors.fill: parent; color: trowHov.hovered ? FaceKit.instWash : "transparent" }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                text: trow.modelData.expr + "  =  " + trow.modelData.result
                                color: Theme.textMuted
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                wrapMode: Text.NoWrap
                            }
                            HoverHandler { id: trowHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: { win.reuse(trow.modelData.raw || String(trow.modelData.result).replace(/,/g, "")); padFocus.forceActiveFocus(); } }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: Menu.openAtPointer([
                                    { label: qsTr("Use the answer"), action: function () { win.reuse(trow.modelData.raw || String(trow.modelData.result).replace(/,/g, "")); } },
                                    { label: qsTr("Use the sum"), action: function () { win.reuse(trow.modelData.expr); } },
                                    { label: qsTr("Copy the answer"), action: function () { Quickshell.execDetached(["wl-copy", "-n", "--", String(trow.modelData.raw || trow.modelData.result)]); } }
                                ], null, qsTr("History"), 0, 0)
                            }
                        }
                    }
                }
            }
        }
    }
}
