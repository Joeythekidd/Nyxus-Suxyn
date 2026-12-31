pragma ComponentBehavior: Bound
// Nyxus Suxyn — SCREENSHOT. Capture hub + annotation editor + pinned pictures + the delay countdown, as ONE
// surface the shell instantiates (`Screenshot {}`). PrintScreen raises the hub; grim / slurp / wf-recorder /
// hyprpicker / tesseract stay behind the glass (screenshot-io.py).
//
//   ShotHub        the capture window                 ShotEditor    the annotation editor window
//   ShotCountdown  the on-screen countdown            ShotPin       one pinned picture (a layer surface)
//
// `qs ipc call screenshot <fn>`:  engage · region · window · screen · last · text · scroll · scrollregion · scrollstop · ocr · colour · cancel
//   delayed <mode> <secs> · annotate <path> · pin <path> · state · dismiss
//
// THE CAPTURE DECK (t0080): what stands on the hub's Capture page. T-0266: a wide window leads with the desk itself (ShotDesk):
// every screen, the windows on it and the last region in its place, with today, the week, the folder and the newest capture
// at its sides, and what happens after a capture beside the last ones at its foot. Four cards (Region, Window, Full Screen, Delay Timer), each with
// the size it takes; the small keys; the last captures as a strip you can look into. One card is the CHOSEN one, the capture made
// last: the light lies under it and Enter takes it again. The page switch, the letter keys, the text sheet and the Trash question
// stay the hub's own; the deck only calls the hub.
//   Left / Right  choose    Enter  take it    Up / Down or D  the delay    Space  look at the newest capture
//   in the look:  Left / Right  the next one    Enter  annotate    Ctrl+C  copy    Delete  to the Trash    Esc or Space  back
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import "./storekit"

Scope {
    id: root

    // the two windows, for scripting and tests
    property alias hubWindow: hub
    readonly property var editorWindow: editorSlot.item      // null until a picture is annotated

    property var pins: []
    property int pinSeq: 0
    // AppSlot: pinned pictures, a countdown, a capture or the editor keep this built
    readonly property bool keepAlive: root.pins.length > 0 || root.editing || hub.busy || hub.counting || hub.scrolling || hub.saving

    readonly property bool editing: root.editorWindow !== null && (root.editorWindow.shown || root.editorWindow.dirty)
    function annotate(path) {
        Bus.screenshotOpen = false;
        editorSlot.run(function (ed) { ed.load(path); });
    }
    function pin(path) {
        var n = root.pins.slice();
        n.push({ id: root.pinSeq, path: path, x: 96 + 28 * (root.pinSeq % 8), y: 96 + 28 * (root.pinSeq % 8) });
        root.pinSeq++;
        root.pins = n;
    }
    function unpin(id) {
        var n = [];
        for (var i = 0; i < root.pins.length; i++) if (root.pins[i].id !== id) n.push(root.pins[i]);
        root.pins = n;
    }

    // ── the capture deck: what it knows ─────────────────────────────
    readonly property var modes: ["region", "window", "fullscreen"]
    readonly property var delays: [0, 3, 5, 10]
    property string _pick: ""
    readonly property string pick: root._pick !== "" ? root._pick : root.modes.indexOf(hub.pref("mode")) >= 0 ? hub.pref("mode") : "region"
    property int lastDelay: 3                // what the card's own click turns on again
    function movePick(d) { root._pick = root.modes[(root.modes.indexOf(root.pick) + d + root.modes.length) % root.modes.length]; }
    function stepDelay(d, round) {
        var n = root.delays.length, i = root.delays.indexOf(hub.delay) + d;
        hub.setPref("delay", root.delays[round ? (i + n) % n : Math.max(0, Math.min(n - 1, i))]);
    }
    // A picture is counted in the screen's own pixels, not in the desktop's units: how many of them one unit is on the finest
    // screen, which is what grim draws at.
    readonly property real pxPer: {
        var k = 0, s = Quickshell.screens;
        for (var i = 0; i < s.length; i++) {
            var m = Hyprland.monitorFor(s[i]), w = m ? ((m.width > m.height) === (s[i].width > s[i].height) ? m.width : m.height) : 0;
            k = Math.max(k, w > 0 && s[i].width > 0 ? w / s[i].width : s[i].devicePixelRatio || 1);
        }
        return k > 0 ? k : 1;
    }
    // Full Screen is the whole desk: every screen in one picture
    readonly property string deskSize: {
        var s = Quickshell.screens, x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
        for (var i = 0; i < s.length; i++) {
            x0 = Math.min(x0, s[i].x); y0 = Math.min(y0, s[i].y);
            x1 = Math.max(x1, s[i].x + s[i].width); y1 = Math.max(y1, s[i].y + s[i].height);
        }
        return s.length > 0 ? root.sizeText(x1 - x0, y1 - y0, root.pxPer) : "";
    }
    // how many captures stand side by side: the fewest (so the biggest) that still show a dozen, or all there are
    function stripCols(w, h, gap, n) {
        var most = Math.max(3, Math.min(8, Math.floor((w + gap) / (92 + gap))));
        for (var a = 3; a < most; a++)
            if (a * Math.floor((h + gap) / (((w + gap) / a - gap) * 0.625 + gap)) >= Math.min(n, 12)) return a;
        return most;
    }
    // where a key goes among them: sideways one by one, up and down by rows; -1 = the key is not for them
    function stripStep(at, k, across, n) {
        if (k === Qt.Key_Right) return Math.min(at + 1, n - 1);
        if (k === Qt.Key_Left) return Math.max(at - 1, 0);
        if (k === Qt.Key_Home) return 0;
        if (k === Qt.Key_End) return n - 1;
        if (n <= across || (k !== Qt.Key_Down && k !== Qt.Key_Up)) return -1;
        if (k === Qt.Key_Up) return at < across ? at : at - across;
        return Math.floor(at / across) < Math.floor((n - 1) / across) ? Math.min(at + across, n - 1) : at;      // a short last row: its last one
    }
    readonly property string lastSize: root.regionSize(hub.pref("lastRegion"), root.pxPer)      // "" until a region has been taken
    function sizeText(w, h, k) { return Math.round(w * k) + " × " + Math.round(h * k); }
    function regionSize(geom, k) {                                                              // "x,y wxh", as slurp writes it
        var m = /(\d+)x(\d+)\s*$/.exec(String(geom || ""));
        return m ? root.sizeText(Number(m[1]), Number(m[2]), k) : "";
    }
    // the question about the Trash had the keys: they go back to the page, and to the strip if it was asked from there
    property Item asker: null
    function keysBack() {
        var a = root.asker;
        root.asker = null;
        if (hub.askTrash !== "") return;
        hub.takeKeys();
        if (a && a.visible && a.enabled && a.activeFocusOnTab) a.forceActiveFocus(Qt.TabFocusReason);
    }

    ShotHub {
        id: hub
        captureFace: Component { CaptureDeck {} }
        onAnnotateRequested: function (path) { root.annotate(path); }
        onPinRequested: function (path) { root.pin(path); }
        onViewerRequested: function (path) { Quickshell.execDetached(["qs", "ipc", "call", "viewer", "at", path]); }
        onDelayChanged: if (hub.delay > 0) root.lastDelay = hub.delay
        onTrashClosed: Qt.callLater(root.keysBack)
        // however a capture was started (a card, a letter, a hotkey), it is the one Enter takes next
        onPendingChanged: {
            if (root.modes.indexOf(hub.pending) < 0) return;
            root._pick = hub.pending;
            if (hub.pref("mode") !== hub.pending) hub.setPref("mode", hub.pending);
        }
    }
    // The editor (a window of its own, some 4,000 objects) is there only while a picture is being annotated (perf-memory-1212).
    AppSlot {
        id: editorSlot
        target: "screenshot editor"
        ShotEditor {
            onSaved: hub.refresh()
            onPinRequested: function (path) { root.pin(path); }
            onViewerRequested: function (path) { Quickshell.execDetached(["qs", "ipc", "call", "viewer", "at", path]); }
            onRevealRequested: function (path) { hub.reveal(path); }
        }
    }
    ShotScroll {
        shown: hub.scrolling
        frames: hub.scrollInfo.frames || 0
        height_: hub.scrollInfo.height || 0
        atTop: { var m = /,(\d+) /.exec(hub.scrollGeom || ""); return !m || Number(m[1]) > 160; }
        onStopRequested: hub.scrollStop()
    }
    ShotCountdown {
        shown: hub.counting
        seconds: hub.remaining
        total: hub.total
        label: qsTr("%1 capture").arg(hub.modeNames[hub.pending] || "")
        onCancelled: hub.cancelPending()
    }
    Variants {
        model: root.pins
        delegate: ShotPin {
            id: pn
            required property var modelData
            path: pn.modelData.path
            startX: pn.modelData.x
            startY: pn.modelData.y
            onUnpinned: root.unpin(pn.modelData.id)
            onAnnotate: function (path) { root.annotate(path); }
            onCopyRequested: function (path) { hub.copyShot({ path: path, name: path.replace(/^.*\//, "") }); }
        }
    }

    // ── the capture deck: its parts ─────────────────────────────────
    // one capture: its picture, its name and the size it takes. The light under the chosen one is the row's (`beam`), not the card's.
    component DeckMode: Item {
        id: dm
        property string mode: ""
        property string glyph: ""
        property string label: ""
        property string sub: ""
        property string letter: ""
        property string tip: ""
        readonly property bool on: root.pick === dm.mode
        height: parent ? parent.height : 0
        opacity: hub.busy ? 0.5 : 1
        Accessible.role: Accessible.RadioButton
        Accessible.name: dm.label
        Accessible.description: dm.sub
        Accessible.checkable: true
        Accessible.checked: dm.on
        Accessible.onPressAction: hub.shoot(dm.mode)
        property bool low: false
        property bool inLine: false                                                      // T-0218: the four names fit in the Board's line
        readonly property real nameW: dmFrame.wide
        DeckFrame { id: dmFrame; label: dm.label; letter: dm.letter; inLine: dm.inLine; lit: dm.on || dmHov.hovered }
        MbPool { visible: !Theme.mxBleed; anchors.fill: parent; kind: "none"; radius: Theme.r2; wear: false; feather: Theme.mbRow; hover: dmHov.hovered && !dm.on; pressed: dmTap.pressed }
        DeckFace { inLine: dm.inLine; low: dm.low; name: dm.glyph; label: dm.label; sub: dm.sub; letter: dm.letter; on: dm.on; lit: dmHov.hovered; down: dmTap.pressed }
        HoverHandler { id: dmHov; enabled: !hub.busy; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: dmTap; enabled: !hub.busy; onTapped: hub.shoot(dm.mode) }
        KitTip { mx: Theme.mx; hovered: dmHov.hovered; text: dm.tip }
    }
    // T-0218: a card is told by the Board's wine line, with its name set into it and its letter at the line's far end; the
    // chosen one's line is lit. In a window too narrow for one of the four names, all four stand in the cards instead.
    component DeckFrame: BoardFrame {
        id: dfr
        property string label: ""
        property string letter: ""
        property bool inLine: false
        readonly property real wide: Math.ceil(dfrM.advanceWidth) + 1 + 2 * dfr.lead
        TextMetrics { id: dfrM; text: dfr.label; font.family: Theme.swaNum; font.pixelSize: Theme.tLabel; font.capitalization: Font.AllUppercase
            font.letterSpacing: Theme.trackLabel; font.weight: Font.DemiBold }
        anchors.fill: parent
        title: dfr.inLine ? dfr.label : ""
        note: dfr.inLine ? dfr.letter : ""
    }
    // what a card shows. Under a press the whole of it gives and springs back; the chosen one's picture has its own light behind it.
    component DeckFace: Item {
        id: df
        property string name: ""
        property string label: ""
        property string sub: ""
        property string letter: ""
        property string figure: ""             // seconds, in the picture's place
        property bool on: false
        property bool lit: false
        property bool down: false
        property bool inLine: false            // the name and the letter stand in the card's line
        property bool low: false               // a low card: a smaller picture at the left, the words beside it
        readonly property int wordsX: Theme.s3 + 24 + Theme.s4
        anchors.fill: parent
        scale: df.down ? 0.955 : 1
        Behavior on scale { NumberAnimation { duration: df.down ? Theme.durInstant : Theme.durBase; easing.type: Easing.Bezier; easing.bezierCurve: df.down ? Theme.curveMove : Theme.curveSnap } }
        MbT { x: Theme.s4; y: Theme.s2; px: 10; tone: df.lit || df.on ? 2 : 3; visible: !df.inLine && !df.low; text: df.letter }
        Item {
            id: dfPic
            x: df.low ? Theme.s3 : Math.round((parent.width - width) / 2)
            y: df.low ? Math.round((parent.height - height) / 2) : df.inLine ? Theme.lhLabel + Theme.s3 : Theme.s5
            width: df.low ? 24 : 30; height: width
            MultiEffect {
                anchors.fill: parent
                source: dfGlyph
                visible: opacity > 0
                opacity: Theme.mxBleed || df.figure !== "" ? 0 : df.on ? 0.7 : df.lit ? 0.4 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                blurEnabled: true; blur: 1; blurMax: 28; brightness: 0.2
            }
            SetGlyph { id: dfGlyph; plain: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; name: df.name; size: dfPic.width; visible: df.figure === "" }
            Row {
                visible: df.figure !== ""
                anchors.centerIn: parent
                spacing: Theme.s1
                Text {
                    id: dfNum
                    textFormat: Text.PlainText
                    text: df.figure
                    color: Theme.swaText
                    font.family: Theme.fUiTitle; font.features: Theme.swaTnum
                    font.pixelSize: df.low ? Theme.tTitle : Theme.tDisplay
                    font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
                MbT { px: 12; tone: 2; text: qsTr("s"); anchors.baseline: dfNum.baseline }
            }
        }
        Text {
            x: df.low ? df.wordsX : Math.round((parent.width - width) / 2)
            y: df.low ? Theme.s4 - 1 : dfPic.y + dfPic.height + Theme.s2
            visible: !df.inLine
            width: Math.min(Math.ceil(implicitWidth), parent.width - (df.low ? df.wordsX + Theme.s3 : Theme.s4))
            textFormat: Text.PlainText
            text: df.label
            elide: Text.ElideRight
            color: df.on || df.lit ? Theme.swaText : Theme.swaTextValue
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            font.weight: Font.Medium
            renderType: Theme.textCrisp
        }
        MbT {
            x: df.low ? df.wordsX : Math.round((parent.width - width) / 2)
            y: df.low ? 27 : dfPic.y + dfPic.height + (df.inLine ? Theme.s3 : Theme.s2 + Theme.s6 + Theme.s2)
            width: Math.min(Math.ceil(implicitWidth), df.width - (df.low ? df.wordsX + Theme.s2 : Theme.s2))
            visible: df.sub !== ""
            px: 11; tone: df.on || df.lit ? 1 : 2
            text: df.sub
            elide: Text.ElideRight
        }
    }
    // the delay: a click turns it on and off, the four figures under it say how long
    component DeckDelay: Item {
        id: dd
        readonly property bool set: hub.delay > 0
        readonly property string off: ddOff.implicitWidth + ddFigs.implicitWidth + root.delays.length * Theme.s5 <= dd.width ? ddOff.text : "0"      // the word is long in some languages
        MbT { id: ddOff; visible: false; px: 11; font.weight: Font.DemiBold; text: qsTr("Off") }
        MbT { id: ddFigs; visible: false; px: 11; font.weight: Font.DemiBold; text: root.delays.slice(1).join("") }
        height: parent ? parent.height : 0
        opacity: hub.busy ? 0.5 : 1
        property bool inLine: false
        property bool low: false
        readonly property real nameW: ddFrame.wide
        DeckFrame { id: ddFrame; label: qsTr("Delay Timer"); letter: "D"; inLine: dd.inLine; lit: ddHov.hovered || dd.set }
        MbPool { visible: !Theme.mxBleed; anchors.fill: parent; kind: "none"; radius: Theme.r2; wear: false; feather: Theme.mbRow; hover: ddHov.hovered || dd.set; pressed: ddTap.pressed }
        DeckFace { inLine: dd.inLine; low: dd.low; name: "clock"; label: qsTr("Delay Timer"); letter: "D"; figure: dd.set ? String(hub.delay) : ""; lit: ddHov.hovered || dd.set; down: ddTap.pressed }
        HoverHandler { id: ddHov; enabled: !hub.busy; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: ddTap; enabled: !hub.busy; onTapped: hub.setPref("delay", dd.set ? 0 : root.lastDelay) }
        Row {
            x: dd.low ? Theme.s3 + 24 + Theme.s2 : Math.round((parent.width - width) / 2)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.s1
            Repeater {
                model: root.delays
                delegate: Item {
                    id: sec
                    required property int modelData
                    readonly property bool on: hub.delay === sec.modelData
                    width: secT.width + (dd.low ? Theme.s4 : Theme.s5); height: 22
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: sec.modelData === 0 ? qsTr("Off") : sec.modelData + " s"
                    Accessible.checkable: true
                    Accessible.checked: sec.on
                    Accessible.onPressAction: hub.setPref("delay", sec.modelData)
                    MbT { id: secT; anchors.centerIn: parent; px: 11; tone: sec.on ? 0 : secHov.hovered ? 1 : 3; font.weight: sec.on ? Font.DemiBold : Font.Normal; text: sec.modelData === 0 ? dd.off : String(sec.modelData) }
                    Rectangle { visible: sec.on; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 3; width: secT.width; height: Theme.hair; color: Theme.mbW }
                    HoverHandler { id: secHov; enabled: !hub.busy; cursorShape: Qt.PointingHandCursor }
                    TapHandler { enabled: !hub.busy; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: hub.setPref("delay", sec.modelData) }
                }
            }
        }
    }
    // the small keys: the captures that need no card
    component DeckKey: Item {
        id: dk
        property string mode: ""
        property string glyph: ""
        property string label: ""
        property string letter: ""
        property string tip: ""
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.preferredHeight: Theme.instBtnH
        opacity: hub.busy ? 0.5 : 1
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: dk.label
        Accessible.onPressAction: hub.shoot(dk.mode)
        Keys.onPressed: function (ev) { if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) { hub.shoot(dk.mode); ev.accepted = true; } }
        RoseFace { bare: Theme.mxBleed; SwaPlate {}
            pressed: dkTap.pressed; hot: dkHov.hovered
            anchors.fill: parent
            radius: Theme.r1
            color: Theme.soften(Theme.swaTextLabel, dkHov.hovered ? Theme.aRim : Theme.aFaint)
            border.width: Theme.hair
            border.color: Theme.soften(Theme.swaSeamInk, dkHov.hovered ? Theme.aFocus : Theme.aBorder)
        }
        Row {
            anchors.centerIn: parent
            spacing: Theme.s3
            SetGlyph { mx: Theme.mx; anchors.verticalCenter: parent.verticalCenter; name: dk.glyph; size: 16; color: dkHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, dk.width - 16 - Theme.s3 - Theme.s4)
                textFormat: Text.PlainText
                text: dk.label
                elide: Text.ElideRight
                color: Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                font.weight: Font.Medium
                renderType: Theme.textCrisp
            }
        }
        HoverHandler { id: dkHov; enabled: !hub.busy; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: dkTap; enabled: !hub.busy; onTapped: hub.shoot(dk.mode) }
        FocusRing { anchors.fill: parent; anchors.margins: Theme.s1; radius: Theme.r1; active: dk.activeFocus }      // inside the key: the page cuts at its edge
        KitTip { mx: Theme.mx; hovered: dkHov.hovered; text: dk.tip; kbd: dk.letter }
    }
    // a small round key on a picture
    component DeckAct: Item {
        id: da
        property string glyph: ""
        property string tip: ""
        signal hit()
        width: 26; height: 26
        Accessible.role: Accessible.Button
        Accessible.name: da.tip
        Accessible.onPressAction: da.hit()
        Rectangle { anchors.fill: parent; radius: width / 2; antialiasing: true; color: Theme.mbA(daTap.pressed ? 0.32 : daHov.hovered ? 0.22 : 0) }
        SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: da.glyph; size: 15; color: Theme.mbW }
        HoverHandler { id: daHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: daTap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: da.hit() }
        KitTip { mx: Theme.mx; side: "above"; hovered: daHov.hovered; text: da.tip }
    }
    // a picture with round corners (an asynchronous Image under a layer effect is caught half loaded: ToastCard)
    component DeckPic: Item {
        id: dp
        property alias source: dpImg.source
        property alias sourceSize: dpImg.sourceSize
        property alias fillMode: dpImg.fillMode
        property real zoom: 1
        property alias image: dpImg
        readonly property bool there: dpImg.status === Image.Ready
        Item {
            id: dpSrc
            anchors.fill: parent
            visible: false
            clip: true
            Image { id: dpImg; anchors.fill: parent; asynchronous: true; retainWhileLoading: true; smooth: true; fillMode: Image.PreserveAspectCrop; scale: dp.zoom }
        }
        // The mask is a ShaderEffectSource and never a layer: the effect looks its mask up once and keeps the answer, and a layer is no
        // texture before its item is complete. The deck is built in slices, so a frame in between would lose the picture for good (PRP-0141).
        Item { id: dpMask; anchors.fill: parent; visible: false
            Rectangle { anchors.fill: parent; radius: Theme.r1; antialiasing: true; color: "black" } }
        ShaderEffectSource { id: dpTex; sourceItem: dpMask }
        MultiEffect { anchors.fill: parent; source: dpSrc; visible: dp.there; maskEnabled: true; maskSource: dpTex; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
    }
    // one of the last captures: its size on its foot; the pointer brings up what you do most with it; a click looks into it
    component DeckShot: Item {
        id: ds
        property var s: null
        readonly property bool up: dsHov.hovered || ds.current
        property bool current: false
        property bool newest: false        // the capture made last: it stands in the viewfinder's corners
        signal looked()
        visible: ds.s !== null
        Accessible.role: Accessible.Button
        Accessible.name: ds.s ? ds.s.name : ""
        Accessible.description: ds.s ? hub.info(ds.s) : ""
        Accessible.onPressAction: ds.looked()
        // T-0145: a capture carries its OWN colour. It is read from the picture that is already on show here (never the
        // file a second time) and lies under the print as a soft light on the table; under the pointer it comes nearer.
        AppStage.Own { id: dsOwn; source: ds.s ? hub.fileUri(ds.s.path) : ""; picture: dsPic.image }
        AppStage.Light {
            visible: dsOwn.known && !Theme.mxBleed      // T-0218: nothing is laid over the owner's glass, a picture's light neither
            anchors.centerIn: parent
            width: Math.round(ds.width * 1.5); height: Math.round(ds.height * 1.9)
            tone: dsOwn.tint
            level: ds.up ? 0.58 : 0.44
        }
        // the newest one stands in the viewfinder: four corners of the white light
        Repeater {
            model: ds.newest ? 4 : 0
            delegate: Item {
                id: vf
                required property int index
                readonly property bool east: vf.index % 2 === 1
                readonly property bool south: vf.index >= 2
                x: vf.east ? ds.width + 3 - width : -3
                y: vf.south ? ds.height + 3 - height : -3
                width: 9; height: 9
                opacity: ds.up ? 1 : 0.7
                Rectangle { x: 0; y: vf.south ? parent.height - 1 : 0; width: parent.width; height: 1; color: Theme.swaW }
                Rectangle { x: vf.east ? parent.width - 1 : 0; y: 0; width: 1; height: parent.height; color: Theme.swaW }
            }
        }
        Rectangle { anchors.fill: parent; radius: Theme.r1; antialiasing: true; color: Theme.swaVoid }
        DeckPic {
            id: dsPic
            anchors.fill: parent
            source: ds.s ? hub.fileUri(ds.s.path) : ""
            sourceSize: ds.width > 160 ? Qt.size(960, 600) : Qt.size(320, 200)
            zoom: ds.up ? 1.05 : 1
            Behavior on zoom { NumberAnimation { duration: Theme.durBase; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
        }
        // the shade the words stand on: the foot at rest, the whole picture under the pointer
        Rectangle {
            anchors.fill: parent; radius: Theme.r1; antialiasing: true
            gradient: Gradient {
                GradientStop { position: 0.45; color: Theme.soften(Theme.swaVoid, 0) }
                GradientStop { position: 1; color: Theme.soften(Theme.swaVoid, 0.82) }
            }
        }
        Rectangle {
            anchors.fill: parent; radius: Theme.r1; antialiasing: true; color: Theme.swaVoid
            opacity: dsHov.hovered ? 0.5 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
        }
        MbT { visible: dsPic.image.status === Image.Error; anchors.centerIn: parent; width: Math.min(Math.ceil(implicitWidth), ds.width - Theme.s4); elide: Text.ElideRight; px: 11; tone: 2; text: qsTr("Cannot be shown") }
        MbT {
            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s2
            x: Theme.s3
            px: 10; tone: 0
            text: ds.s ? hub.dims(ds.s) : ""
        }
        HoverHandler { id: dsHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: ds.looked() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: Menu.openAtPointer(hub.shotEntries(ds.s), null, ds.s.name, 0, 0) }
        // drag the picture out, as on the Recents page
        Item {
            id: dsDrag
            width: 1; height: 1
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction
            Drag.proposedAction: Qt.CopyAction
            Drag.active: dsDragH.active
            Drag.imageSource: ds.s ? hub.fileUri(ds.s.path) : ""
            Drag.mimeData: ({ "text/uri-list": ds.s ? hub.fileUri(ds.s.path) + "\r\n" : "" })
            Drag.onDragFinished: { dsDrag.x = 0; dsDrag.y = 0; }
        }
        DragHandler { id: dsDragH; target: dsDrag; dragThreshold: 10 }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.s2
            visible: opacity > 0
            opacity: dsHov.hovered ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
            DeckAct { glyph: "pen"; tip: qsTr("Annotate"); onHit: hub.annotateRequested(ds.s.path) }
            DeckAct { glyph: "copy"; tip: qsTr("Copy"); onHit: hub.copyShot(ds.s) }
            DeckAct { glyph: "shot-pin"; tip: qsTr("Pin to screen"); onHit: hub.pinRequested(ds.s.path) }
        }
        FocusRing { anchors.fill: parent; anchors.margins: Theme.s1; radius: Theme.r1; active: ds.current }
        property alias hovered: dsHov.hovered
    }

    // T-0218: one large reading in a card of the Board, and one line about it. T-0266: its unit small beside it, a dash while
    // nothing is known, and room at the card's foot for the line that goes with it.
    component TallyCard: BoardFrame {
        id: tc
        property string figure: ""
        property string told: ""
        property bool known: hub.libKnown
        property int px: Theme.tDisplay
        property int keep: 0                          // px at the right edge that belong to a picture
        default property alias more: tcMore.data
        readonly property int cutAt: tc.known ? tc.figure.lastIndexOf(" ") : -1
        readonly property string said: tc.known ? tc.told : ""
        Accessible.ignored: false
        Accessible.role: Accessible.StaticText
        Accessible.name: tc.title + ": " + (tc.known ? tc.figure + ", " : "") + tc.said
        readonly property real figRoom: tc.width - 2 * tc.lead - tc.keep - (tcUnit.visible ? Math.ceil(tcUnit.implicitWidth) + Theme.s2 : 0)
        Text { id: tcWide; visible: false; textFormat: Text.PlainText; text: tcFig.text; font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: tc.px; font.weight: Theme.swaHeroW(Font.DemiBold) }
        Text {
            id: tcFig
            x: tc.lead; y: tc.inset + (tc.height > 116 ? Theme.s4 : Theme.s2)
            width: Math.min(Math.ceil(implicitWidth), tc.figRoom)
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: !tc.known ? "–" : tc.cutAt > 0 ? tc.figure.slice(0, tc.cutAt) : tc.figure
            color: Theme.swaText
            font.family: Theme.swaNum
            font.features: ({ "tnum": 1 })
            font.pixelSize: tcWide.implicitWidth + 2 <= tc.figRoom ? tc.px : Math.max(Theme.tHead, Math.floor(tc.px * tc.figRoom / (tcWide.implicitWidth + 2)))
            font.weight: Theme.swaHeroW(Font.DemiBold)
            renderType: Theme.textCrisp
        }
        MbT { id: tcUnit; visible: tc.cutAt > 0; anchors.left: tcFig.right; anchors.leftMargin: Theme.s2; anchors.baseline: tcFig.baseline; px: 13; tone: 2; text: tc.cutAt > 0 ? tc.figure.slice(tc.cutAt + 1) : "" }
        MbT { id: tcTold; x: tc.lead; anchors.top: tcFig.bottom; anchors.topMargin: Theme.s1; width: tc.width - 2 * tc.lead - tc.keep; elide: Text.ElideRight; px: 11; tone: 2; text: tc.said }
        Item { id: tcMore; x: tc.lead; width: tc.width - 2 * tc.lead; y: tcTold.y + tcTold.height + Theme.s2; height: Math.max(0, tc.height - y - Theme.s4) }
    }
    // seven days of captures, today at the right
    component WeekCard: BoardFrame {
        id: weekCard
        property var week: []
        readonly property bool whole: weekCard.week.length > 0 && weekCard.week.every(function (d) { return d.known; })
        readonly property int sum: weekCard.week.reduce(function (a, d) { return a + d.n; }, 0)
        readonly property int most: weekCard.week.reduce(function (a, d) { return Math.max(a, d.n); }, 1)
        title: qsTr("7 days")
        note: weekCard.whole ? qsTr("%1 shots").arg(weekCard.sum) : ""
        Accessible.ignored: false
        Accessible.role: Accessible.StaticText
        Accessible.name: weekCard.title + ": " + weekCard.week.map(function (d) { return d.name + " " + (d.known ? d.n : "–"); }).join(", ")
        Repeater {
            model: weekCard.week
            delegate: Item {
                id: day
                required property int index
                required property var modelData
                readonly property real w: (weekCard.width - 2 * weekCard.lead) / 7
                readonly property int room: height - Theme.lhLabel - dayN.height - Theme.s2       // what the tallest bar has
                x: Math.round(weekCard.lead + day.index * day.w); width: Math.round(day.w)
                y: weekCard.inset + Theme.s1; height: weekCard.height - y - Theme.s3
                Rectangle {
                    id: dayBar
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(28, day.width - Theme.s4)
                    height: day.modelData.n > 0 ? Math.max(2, Math.round(day.room * day.modelData.n / weekCard.most)) : Theme.hair
                    y: day.height - Theme.lhLabel - height
                    radius: Math.min(2, height / 2)
                    color: day.modelData.n === 0 ? Theme.soften(Theme.wineLine, Theme.boardLineA) : day.index === 6 ? Theme.meterCopper : Theme.wineGraph
                }
                MbT { id: dayN; anchors.horizontalCenter: parent.horizontalCenter; y: dayBar.y - height; px: 11; tone: 0; text: !day.modelData.known ? "–" : day.modelData.n > 0 ? String(day.modelData.n) : "" }
                MbT { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; px: 11; tone: day.index === 6 ? 0 : 2; text: day.width >= 26 ? day.modelData.name : day.modelData.name.charAt(0) }
            }
        }
    }
    // today from midnight to midnight: a stroke for every capture, a point of light where it is now
    component DayLine: Item {
        id: dl
        visible: height >= 12
        readonly property real frac: { var t = new Date(hub.now); return (t.getHours() * 60 + t.getMinutes()) / 1440; }
        readonly property var marks: hub.shots.filter(function (s) { return s.day === hub.todayKey; }).map(function (s) { var t = new Date(s.mtime * 1000); return (t.getHours() * 60 + t.getMinutes()) / 1440; })
        readonly property int base: height - 4
        Rectangle { y: dl.base; width: parent.width; height: 1; color: Theme.soften(Theme.mbW, Theme.swOffRimA) }
        Rectangle { y: dl.base; width: Math.round(parent.width * dl.frac); height: 1; color: Theme.wineGraph }
        Repeater { model: 5; delegate: Rectangle { required property int index; x: Math.round((dl.width - 1) * index / 4); y: dl.base - 3; width: 1; height: 3; color: Theme.soften(Theme.mbW, 0.30) } }
        Repeater { model: dl.marks; delegate: Rectangle { required property var modelData; x: Math.round((dl.width - 1) * modelData); y: dl.base - height; width: 1; height: Math.min(20, dl.base); color: Theme.soften(Theme.mbW, 0.85) } }
        MbDot { x: Math.round(dl.width * dl.frac) - 2; y: dl.base - 2 }
    }

    // ── the capture deck: the page itself ───────────────────────────
    component CaptureDeck: Item {
        id: face
        enabled: hub.askTrash === ""       // a click on the question must not reach what lies under it: a sheet does not stop a TapHandler
        property string look: ""           // the capture being looked at; "" = the deck
        // the hub lists the newest captures, not always all: a day is told only when all of it is in the list
        readonly property var week: {
            if (!hub.libKnown) return [];
            var n = {}, k, out = [], t = new Date(hub.now), s = hub.shots;
            for (k = 0; k < s.length; k++) n[s[k].day] = (n[s[k].day] || 0) + 1;
            var last = s.length < hub.libCount && s.length > 0 ? s[s.length - 1].day : "";
            for (k = 6; k >= 0; k--) {
                var d = new Date(t.getFullYear(), t.getMonth(), t.getDate() - k), key = Qt.formatDate(d, "yyyy-MM-dd");
                out.push({ name: Qt.formatDate(d, "ddd"), n: n[key] || 0, known: key > last });
            }
            return out;
        }
        // what the folder weighed at the end of each of the last fourteen days, counting what is still in it; only from a whole list
        readonly property var growth: {
            var s = hub.shots, t = new Date(hub.now), out = [];
            if (s.length === 0 || s.length < hub.libCount) return out;
            for (var k = 13; k >= 0; k--) {
                var key = Qt.formatDate(new Date(t.getFullYear(), t.getMonth(), t.getDate() - k), "yyyy-MM-dd"), b = 0;
                for (var i = 0; i < s.length; i++) if (s[i].day <= key) b += s[i].bytes;
                out.push(b);
            }
            return out;
        }
        readonly property var seen: {
            for (var i = 0; i < hub.shots.length; i++) if (hub.shots[i].path === face.look) return hub.shots[i];
            return null;
        }
        readonly property int seenAt: hub.shots.indexOf(face.seen)
        function trash(s) { root.asker = strip.activeFocus ? strip : null; hub.askTrash = s.path; }
        function step(d) { var n = face.seenAt + d; if (n >= 0 && n < hub.shots.length) face.look = hub.shots[n].path; }
        function key(ev) {
            var k = ev.key, ctrl = ev.modifiers & Qt.ControlModifier, enter = k === Qt.Key_Return || k === Qt.Key_Enter;
            if (face.look !== "") {
                var s = face.seen;
                if (k === Qt.Key_Escape || k === Qt.Key_Space || !s) face.look = "";
                else if (k === Qt.Key_Left || k === Qt.Key_Right) face.step(k === Qt.Key_Right ? 1 : -1);
                else if (enter) hub.annotateRequested(s.path);
                else if (ctrl && k === Qt.Key_C) { if (ev.modifiers & Qt.ShiftModifier) hub.copyPath(s); else hub.copyShot(s); }
                else if (k === Qt.Key_Delete) face.trash(s);
                else if (k === Qt.Key_Menu || (k === Qt.Key_F10 && ev.modifiers & Qt.ShiftModifier)) Menu.openAtPointer(hub.shotEntries(s), null, s.name, 0, 0);
                else return !ctrl && /^[a-z]$/i.test(ev.text);        // no capture starts by a letter while you look at one
                return true;
            }
            if (hub.busy || ctrl) return false;
            if (k === Qt.Key_Left || k === Qt.Key_Right) root.movePick(k === Qt.Key_Right ? 1 : -1);
            else if (k === Qt.Key_Up || k === Qt.Key_Down) root.stepDelay(k === Qt.Key_Up ? 1 : -1, false);
            else if (String(ev.text).toUpperCase() === "D") root.stepDelay(1, true);
            else if (enter) hub.shoot(root.pick);
            else if (k === Qt.Key_Space && hub.latest) face.look = hub.latest.path;
            else return false;
            return true;
        }
        onSeenChanged: if (face.look !== "" && !face.seen) face.look = ""        // it went to the Trash
        Connections {
            target: hub
            function onOpenChanged() { if (!hub.open) face.look = ""; }
            function onPageChanged() { face.look = ""; }
        }

        Flickable {
            id: deckFlick
            anchors.fill: parent
            anchors.rightMargin: deckRail.visible ? Theme.s4 : 0
            clip: true
            contentWidth: width
            contentHeight: deckCol.height
            boundsBehavior: Flickable.StopAtBounds
            visible: opacity > 0
            opacity: face.look === "" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: face.look === "" ? Theme.durBase : Theme.durInstant; easing.type: Easing.InQuad } }
            ColumnLayout {
                id: deckCol
                width: deckFlick.width
                height: Math.max(deckFlick.height, implicitHeight)
                spacing: Theme.s4

                // T-0266: the desk leads, at every size; what the folder tells stands at its sides, on the cards' own columns.
                // The small window has one card at each side, a bigger one two.
                Loader {
                    id: hero
                    readonly property bool two: Layout.preferredHeight >= 208
                    readonly property int spare: deckFlick.height - 52 - Theme.instBtnH - 58 - 4 * Theme.s4      // what the cards, the keys and the last captures leave
                    active: hero.spare >= 96
                    visible: active
                    Layout.fillWidth: true
                    Layout.preferredHeight: tray.slim ? Math.min(200, hero.spare) : Math.round(Math.max(120, Math.min(380, deckFlick.height * 0.34, deckFlick.height - 92 - Theme.instBtnH - 3 * Theme.s4 - deckSide.core)))
                    sourceComponent: Item {
                        id: stage
                        readonly property int low: hero.two ? Math.floor((height - Theme.s4) / 2) : height
                        readonly property int big: Theme.typePx(!hub.wide ? 30 : stage.low > 130 ? 44 : 34)
                        TallyCard { x: cards.colX(0); width: cards.colW(0); height: stage.low; title: qsTr("Today"); px: stage.big
                            figure: String(hub.libToday); told: hub.libToday === 0 || !hub.latest ? qsTr("None yet") : hub.wide ? qsTr("Latest  ·  %1").arg(hub.ago(hub.latest.mtime)) : hub.ago(hub.latest.mtime)
                            DayLine { anchors.fill: parent } }
                        WeekCard { visible: hero.two; x: cards.colX(0); y: stage.low + Theme.s4; width: cards.colW(0); height: stage.height - y; week: face.week }
                        ShotDesk {
                            x: cards.colX(1); width: cards.colX(2) + cards.colW(2) - x; height: parent.height
                            pick: root.pick
                            region: String(hub.pref("lastRegion") || ""); regionText: root.lastSize
                            footX: { var i = root.modes.indexOf(root.pick); return cards.colX(i) + cards.colW(i) / 2 - x; }
                            drop: deckCol.spacing + (cards.inLine ? Math.round(Theme.lhLabel / 2) : 0)
                        }
                        TallyCard { x: cards.colX(3); width: cards.colW(3); height: stage.low; title: qsTr("Folder"); px: stage.big
                            figure: hub.human(hub.libBytes); told: qsTr("%1 shots").arg(hub.libCount) + (hub.wide ? "  ·  " + hub.libDir.replace(hub.home, "~") : "")
                            SetSpark { visible: face.growth.length > 1 && height >= 12; anchors.fill: parent; values: face.growth; lo: 0 } }
                        TallyCard {
                            id: newest
                            readonly property var s: hub.latest
                            readonly property bool pic: newest.s !== null && width > 230
                            visible: hero.two
                            x: cards.colX(3); y: stage.low + Theme.s4; width: cards.colW(3); height: stage.height - y; title: qsTr("Newest"); px: Theme.typePx(!hub.wide ? 22 : stage.low > 130 ? 34 : 28)
                            keep: newest.pic ? newPic.width + Theme.s5 : 0
                            figure: !newest.s ? "–" : newest.s.day === hub.todayKey ? Qt.formatTime(new Date(newest.s.mtime * 1000), Prefs.timeFmt) : hub.dayLabel(newest.s.day)
                            told: newest.s ? [hub.dims(newest.s), hub.human(newest.s.bytes)].filter(String).join("  ·  ") : qsTr("No shots yet")
                            DeckPic {
                                id: newPic
                                visible: newest.pic
                                parent: newest
                                y: newest.inset + Theme.s3; height: newest.height - y - Theme.s4
                                width: Math.min(Math.round(height * 1.6), Math.round(newest.width * 0.42)); x: newest.width - Theme.s4 - width
                                source: newest.s ? hub.fileUri(newest.s.path) : ""
                                sourceSize: Qt.size(480, 300)
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: if (newest.s) face.look = newest.s.path }
                            }
                        }
                    }
                }

                Item {
                    id: cards
                    readonly property real pitch: (width + Theme.s4) / 4
                    function colX(i) { return Math.round(i * cards.pitch); }                    // whole pixels, and the last card ends on the edge
                    function colW(i) { return cards.colX(i + 1) - Theme.s4 - cards.colX(i); }
                    readonly property bool inLine: Theme.mxBleed && !cards.low && [cardR, cardW, cardS, cardD].every(function (c) { return c.nameW <= c.width; })
                    Layout.fillWidth: true
                    readonly property bool low: tray.slim && hero.active        // the small window: the picture beside the words, the height is the desk's
                    Layout.preferredHeight: cards.low ? 52 : 92
                    activeFocusOnTab: true
                    // the light under the chosen card. It goes there; it does not go out here and on there.
                    Item {
                        id: beam
                        property real at: root.modes.indexOf(root.pick)
                        Behavior on at { NumberAnimation { duration: Theme.durBase; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
                        x: cards.colX(beam.at)
                        width: cards.colW(Math.round(beam.at)); height: parent.height
                        opacity: hub.busy ? 0.5 : 1
                        MbPool { visible: !Theme.mxBleed; anchors.fill: parent; kind: "none"; hover: true; wear: false; radius: Theme.r2; feather: Theme.mbRow }     // chosen: the pool's own word for it, and the white point
                        MbDot { x: parent.width - 13; y: cards.inLine ? Theme.lhLabel + Theme.s2 : cards.low ? 6 : Theme.s4 }
                        FocusRing { anchors.fill: parent; anchors.margins: Theme.s1; radius: Theme.r2; active: cards.activeFocus }
                    }
                    Item {
                        anchors.fill: parent
                        DeckMode { id: cardR; inLine: cards.inLine; low: cards.low; x: cards.colX(0); width: cards.colW(0); mode: "region"; glyph: "shot-region"; label: qsTr("Region"); letter: "R"; sub: root.lastSize === "" ? qsTr("Drag to select") : cards.low ? root.lastSize : qsTr("Last %1").arg(root.lastSize) }
                        DeckMode { id: cardW; inLine: cards.inLine; low: cards.low; x: cards.colX(1); width: cards.colW(1); mode: "window"; glyph: "win"; label: qsTr("Window"); letter: "W"; sub: qsTr("Pick a window") }
                        DeckMode { id: cardS; inLine: cards.inLine; low: cards.low; x: cards.colX(2); width: cards.colW(2); mode: "fullscreen"; glyph: "display"; label: qsTr("Full Screen"); letter: "S"; sub: root.deskSize; tip: Quickshell.screens.length > 1 ? qsTr("Every screen in one picture") : "" }
                        DeckDelay { id: cardD; inLine: cards.inLine; low: cards.low; x: cards.colX(3); width: cards.colW(3) }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    DeckKey { mode: "lastregion"; glyph: "shot-lastregion"; label: qsTr("Last region"); letter: "L"; tip: root.lastSize !== "" ? qsTr("%1 again").arg(root.lastSize) : qsTr("No region yet") }
                    DeckKey { mode: "text"; glyph: "shot-ocr"; label: qsTr("Copy text"); letter: "T"; tip: qsTr("Read the words in a region") }
                    DeckKey { mode: "scroll"; glyph: "shot-scroll"; label: qsTr("Scrolling"); letter: "P"; tip: qsTr("A whole page in one picture") }
                    DeckKey { mode: "eyedrop"; glyph: "brush"; label: qsTr("Colour"); letter: "C"; tip: qsTr("Pick a colour off the screen") }
                }

                // the last captures: one row of them, and in a bigger window bigger ones, as big as still shows a dozen
                // T-0218: they stand in one card of the Board: how many there are and what they weigh at its line's far end
                RowLayout {
                  Layout.fillWidth: true
                  Layout.fillHeight: true
                  spacing: Theme.s4
                Item {
                    id: tray
                    readonly property bool slim: deckFlick.height < 420        // the hub at its own small size: the line alone, so Record stays on the page
                    readonly property int pad: !trayFrame.on ? 0 : tray.slim ? Theme.s2 : Theme.s4
                    readonly property int above: trayFrame.on && !tray.slim ? trayFrame.inset + Theme.s3 : tray.pad
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: (trayFrame.on && tray.slim ? 52 : 60) + tray.above + tray.pad
                    implicitHeight: Layout.minimumHeight
                    BoardFrame {
                        id: trayFrame
                        anchors.fill: parent
                        title: tray.slim ? "" : qsTr("Recents")
                        note: !tray.slim && !hub.wide && deckFlick.height < 520 && hub.libCount > 0 ? hub.libCount + "  ·  " + hub.human(hub.libBytes) : ""
                        lit: tableHov.hovered || strip.activeFocus
                    }
                    Item {
                        id: strip
                        readonly property int gap: Theme.s4
                        readonly property int across: root.stripCols(width, height, strip.gap, hub.shots.length)
                        readonly property real pitch: (width + strip.gap) / strip.across
                        function colX(i) { return Math.round(i * strip.pitch); }
                        function colW(i) { return strip.colX(i + 1) - strip.gap - strip.colX(i); }
                        readonly property int want: Math.round((strip.pitch - strip.gap) * 0.625)
                        readonly property int down: Math.max(1, Math.min(4, Math.floor((height + strip.gap) / (strip.want + strip.gap))))
                        readonly property int ch: Math.min(Math.round(strip.want * 1.4), Math.floor((height - (strip.down - 1) * strip.gap) / strip.down))
                        property int at: 0
                        property real newest: 0
                        readonly property var first: hub.latest
                        onFirstChanged: {
                            var t = strip.first ? strip.first.mtime : 0;
                            if (strip.newest > 0 && t > strip.newest) { strip.at = 0; if (!Theme.stillMotion) flash.restart(); }
                            if (t > 0) strip.newest = t;
                        }
                        anchors.fill: parent
                        anchors.margins: tray.pad
                        anchors.topMargin: tray.above
                        activeFocusOnTab: hub.shots.length > 0
                        // the place is kept: after the Trash question, and after a look it is where the look ended
                        Connections { target: face; function onSeenAtChanged() { if (face.seenAt >= 0) strip.at = Math.min(face.seenAt, shotsRep.count - 1); } }
                        Keys.onPressed: function (ev) {
                            var k = ev.key, s = hub.shots[strip.at], ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier;
                            if (face.look !== "" || !s) return;
                            var to = ctrl ? -1 : root.stripStep(strip.at, k, strip.across, shotsRep.count);
                            if (to >= 0) strip.at = to;
                            else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) face.look = s.path;
                            else if (ctrl && k === Qt.Key_C) { if (shift) hub.copyPath(s); else hub.copyShot(s); }
                            else if (k === Qt.Key_Delete) face.trash(s);
                            else if (k === Qt.Key_Menu || (k === Qt.Key_F10 && shift)) Menu.openAtPointer(hub.shotEntries(s), null, s.name, 0, 0);
                            else return;
                            ev.accepted = true;
                        }
                        // THE LIGHT TABLE (T-0145): the captures lie on one sheet of the window's glass, a step deeper, with the
                        // light along its top edge; each throws its own colour on it.
                        HoverHandler { id: tableHov }
                        AppStage.Plate {
                            visible: !Theme.mxBleed
                            x: -Theme.s4; y: -Theme.s4
                            width: parent.width + 2 * Theme.s4; height: parent.height + 2 * Theme.s4
                            depth: 0.26
                            lit: tableHov.hovered || strip.activeFocus
                        }
                        Repeater {
                            id: shotsRep
                            model: Math.min(strip.across * strip.down, hub.shots.length)
                            onCountChanged: if (strip.at >= shotsRep.count) strip.at = Math.max(0, shotsRep.count - 1)
                            delegate: DeckShot {
                                id: cell
                                required property int index
                                x: strip.colX(cell.index % strip.across)
                                y: Math.floor(cell.index / strip.across) * (strip.ch + strip.gap)
                                width: strip.colW(cell.index % strip.across); height: strip.ch
                                s: hub.shots[cell.index] || null
                                newest: cell.index === 0
                                current: strip.activeFocus && strip.at === cell.index
                                onLooked: if (cell.s) face.look = cell.s.path
                                onHoveredChanged: { if (cell.hovered) hub.peek = cell.s; else if (hub.peek === cell.s) hub.peek = null; }
                            }
                        }
                        // the shutter: a new capture lands in the first place with a flash that goes out
                        Rectangle { id: flashOn; width: strip.colW(0); height: strip.ch; radius: Theme.r1; antialiasing: true; color: Theme.mbW; opacity: 0 }
                        NumberAnimation { id: flash; target: flashOn; property: "opacity"; from: 0.85; to: 0; duration: Theme.durSettle; easing.type: Easing.OutCubic }
                        // nothing taken yet: an empty viewfinder waits where the first capture will stand
                        Item {
                            id: emptyFinder
                            visible: !Theme.mxBleed && hub.libEmpty && strip.height >= 56
                            x: 0; y: Math.round((strip.height - height) / 2)
                            width: Math.min(strip.colW(0), 112); height: Math.min(strip.height, Math.round(width * 0.625))
                            Repeater {
                                model: 4
                                delegate: Item {
                                    id: ef
                                    required property int index
                                    readonly property bool east: ef.index % 2 === 1
                                    readonly property bool south: ef.index >= 2
                                    x: ef.east ? emptyFinder.width - width : 0
                                    y: ef.south ? emptyFinder.height - height : 0
                                    width: 10; height: 10
                                    Rectangle { x: 0; y: ef.south ? parent.height - 1 : 0; width: parent.width; height: 1; color: Theme.mbA(0.55) }
                                    Rectangle { x: ef.east ? parent.width - 1 : 0; y: 0; width: 1; height: parent.height; color: Theme.mbA(0.55) }
                                }
                            }
                            Rectangle { anchors.centerIn: parent; width: 3; height: 3; radius: 1.5; color: Theme.mbA(0.55) }
                        }
                        // T-0218: black from the glass: the empty view is the kit's picture, on the wine line
                        Loader {
                            id: stripArt
                            active: Theme.mxBleed && hub.libEmpty && strip.height >= 112
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: Math.round((strip.height - height - Theme.s4 - Theme.lhLabel) / 2)
                            sourceComponent: EmptyArt { name: "cam"; size: Math.min(200, Math.floor((strip.height - Theme.s4 - Theme.lhLabel) / 0.6)) }
                        }
                        Column {
                            visible: hub.libFault !== "" && hub.shots.length === 0
                            anchors.centerIn: parent
                            width: Math.min(420, parent.width - 2 * Theme.s4)
                            spacing: Theme.s3
                            MbT { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; px: 13; tone: 1; text: qsTr("The captures could not be read") }
                            AppGhost { anchors.horizontalCenter: parent.horizontalCenter; text: qsTr("Try again"); onClicked: hub.refresh() }
                        }
                        Row {
                            visible: hub.libEmpty
                            anchors.verticalCenterOffset: stripArt.active ? Math.round((stripArt.height + Theme.s4) / 2) : 0
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: emptyFinder.visible ? Math.round(emptyFinder.width / 2) : 0
                            spacing: Theme.s4
                            SetGlyph { visible: !stripArt.active; mx: Theme.mx; anchors.verticalCenter: parent.verticalCenter; name: "cam"; size: 16; color: Theme.swaTextMuted }
                            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: qsTr("Your last captures stand here"); color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                        }
                    }
                }
                  // T-0266: beside them, on the last card's column, what happens after a capture, and the recorder
                  Loader {
                    id: deckSide
                    property real core: 0                    // the height its two standing panels need
                    active: hub.wide
                    visible: active
                    Layout.fillHeight: true
                    Layout.preferredWidth: cards.colW(3)
                    sourceComponent: ColumnLayout {
                        id: sideCol
                        Binding { target: deckSide; property: "core"; value: afterPan.implicitHeight + recPan.implicitHeight + sideCol.spacing }
                        spacing: Theme.s4
                        ShotPanel {
                            id: afterPan
                            Layout.fillWidth: true; Layout.fillHeight: true
                            Layout.maximumHeight: nextPan.visible ? 4 * 56 + over + Theme.s5 : 1e6
                            title: qsTr("After a capture")
                            need: afterCol.implicitHeight
                            ColumnLayout {
                                id: afterCol
                                anchors.fill: parent
                                spacing: 0
                                ShotOpt { implicitHeight: 34; name: qsTr("Copy it"); SetSwitch { checked: hub.pref("copy"); onToggled: function (v) { hub.setPref("copy", v); } } }
                                ShotOpt { implicitHeight: 34; name: qsTr("Open the editor"); SetSwitch { checked: hub.pref("edit"); onToggled: function (v) { hub.setPref("edit", v); } } }
                                ShotOpt { implicitHeight: 34; name: qsTr("Include the pointer"); SetSwitch { checked: hub.pref("cursor"); onToggled: function (v) { hub.setPref("cursor", v); } } }
                                ShotOpt { implicitHeight: 34; last: true; name: qsTr("Shutter sound"); SetSwitch { checked: hub.pref("sound"); onToggled: function (v) { hub.setPref("sound", v); } } }
                            }
                        }
                        // a tall window has room to say what the next capture will be
                        ShotPanel {
                            id: nextPan
                            visible: tray.height >= 440
                            Layout.fillWidth: true; Layout.fillHeight: true
                            title: qsTr("Next capture")
                            need: 96
                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 0
                                Repeater {
                                    model: [[qsTr("Name"), hub.nextName()], [qsTr("In"), hub.pref("folder").replace(hub.home, "~")], [qsTr("Wait"), hub.delay > 0 ? qsTr("%1 seconds").arg(hub.delay) : qsTr("None")], [qsTr("Takes"), root.pick === "window" ? qsTr("Window") : root.pick === "fullscreen" ? qsTr("Full Screen") : qsTr("Region")]]
                                    delegate: Item {
                                        id: nx
                                        required property var modelData
                                        Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 22
                                        MbT { anchors.verticalCenter: parent.verticalCenter; px: 12; tone: 2; text: nx.modelData[0] }
                                        MbT { x: 64; width: nx.width - x; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle; px: 12; tone: 0; text: nx.modelData[1] }
                                    }
                                }
                            }
                        }
                        ShotPanel {
                            id: recPan
                            Layout.fillWidth: true
                            title: qsTr("Record")
                            note: RecordWatch.active ? qsTr("Recording") : ""
                            level: RecordWatch.active ? 1 : 0
                            need: Theme.instBtnH
                            RowLayout {
                                anchors.fill: parent
                                spacing: Theme.s2
                                AppGhost { visible: !RecordWatch.active; Layout.fillWidth: true; text: qsTr("Region"); ghost: true; onClicked: hub.rec("region") }
                                AppGhost { visible: !RecordWatch.active; Layout.fillWidth: true; text: qsTr("Window"); ghost: true; onClicked: hub.rec("window") }
                                AppGhost { visible: !RecordWatch.active; Layout.fillWidth: true; text: qsTr("Screen"); ghost: true; onClicked: hub.rec("fullscreen") }
                                AppGhost { visible: RecordWatch.active; Layout.fillWidth: true; text: qsTr("Stop"); icon: "pause"; danger: true; onClicked: hub.rec("stop") }
                            }
                        }
                    }
                  }
                }

                Column {
                    visible: !hub.wide
                    Layout.fillWidth: true
                    BoardRule { visible: Theme.mxBleed && !Theme.highContrast && !tray.slim; width: parent.width; height: Theme.s4; fade: false }
                    SetRow {
                        title: qsTr("After a capture")
                        icon: "img"
                        AppSeg {
                            options: [{ value: false, label: qsTr("Save and copy") }, { value: true, label: qsTr("Open editor") }]
                            value: hub.pref("edit")
                            onSelected: function (v) { hub.setPref("edit", v); }
                        }
                    }
                    SetRow {
                        title: qsTr("Record")
                        icon: "play"
                        Row {
                            spacing: hub.narrow ? Theme.s1 : Theme.s3
                            AppGhost { text: qsTr("Region"); ghost: true; onClicked: hub.rec("region") }
                            AppGhost { text: qsTr("Window"); ghost: true; onClicked: hub.rec("window") }
                            AppGhost { text: qsTr("Screen"); ghost: true; onClicked: hub.rec("fullscreen") }
                            AppGhost { text: hub.narrow ? "" : qsTr("Stop"); tip: qsTr("Stop"); icon: "pause"; danger: true; enabled: RecordWatch.active; onClicked: hub.rec("stop") }
                        }
                    }
                }
            }
        }
        ScrollRail {
            id: deckRail
            flick: deckFlick
            visible: deckFlick.visible && deckCol.implicitHeight > deckFlick.height + 1
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
        }

        // THE LOOK: one capture, as big as the page, printed on the same glass in the deck's place
        ColumnLayout {
            id: lookIn
            property var s: null               // the last one looked at, kept while the look fades out
            Connections { target: face; function onSeenChanged() { if (face.seen) lookIn.s = face.seen; } }
            anchors.fill: parent
            spacing: Theme.s4
            visible: opacity > 0
            opacity: face.look !== "" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: face.look !== "" ? Theme.durBase : Theme.durInstant; easing.type: Easing.InQuad } }      // it waits for the deck to go, and the other way round
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                spacing: Theme.s4
                Column {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1               // the words give way, never the keys beside them
                    Layout.leftMargin: Theme.s4
                    spacing: Theme.s1
                    Text { width: parent.width; textFormat: Text.PlainText; elide: Text.ElideMiddle; text: lookIn.s ? lookIn.s.name : ""; color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.Medium; renderType: Theme.textCrisp }
                    Text { width: parent.width; textFormat: Text.PlainText; elide: Text.ElideRight; text: !lookIn.s ? "" : hub.status !== "" && !hub.busy && lookIn.told ? hub.status : hub.info(lookIn.s); color: Theme.swaTextMuted; font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                }
                MbT { tone: 2; px: 11; text: qsTr("%1 of %2").arg(face.seenAt + 1).arg(hub.shots.length) }
                AppGhost { icon: "chevl"; tip: qsTr("Newer"); ghost: true; enabled: face.seenAt > 0; onClicked: face.step(-1) }
                AppGhost { icon: "chev"; tip: qsTr("Older"); ghost: true; enabled: face.seenAt < hub.shots.length - 1; onClicked: face.step(1) }
                AppGhost { icon: "x"; tip: qsTr("Close"); ghost: true; onClicked: face.look = "" }
            }
            // what was just done to it ("Copied …") is said in the line under its name until the next one is looked at
            property bool told: false
            onSChanged: lookIn.told = false
            Connections { target: hub; function onStatusChanged() { if (face.look !== "") lookIn.told = true; } }
            Item {
                id: easel
                Layout.fillWidth: true
                Layout.fillHeight: true
                readonly property real k: lookIn.s && lookIn.s.w > 0 ? Math.min(width / lookIn.s.w, height / lookIn.s.h, 1) : 0        // never bigger than it was taken
                DeckPic {
                    id: big
                    anchors.centerIn: parent
                    width: easel.k > 0 ? Math.max(1, Math.round(lookIn.s.w * easel.k)) : parent.width
                    height: easel.k > 0 ? Math.max(1, Math.round(lookIn.s.h * easel.k)) : parent.height
                    source: lookIn.s ? hub.fileUri(lookIn.s.path) : ""
                    sourceSize: Qt.size(Math.round(easel.width * Theme.dpr), Math.round(easel.height * Theme.dpr))
                    fillMode: Image.PreserveAspectFit
                    scale: face.look !== "" ? 1 : 0.96
                    Behavior on scale { NumberAnimation { duration: Theme.durBase; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveRise } }
                    TapHandler { onDoubleTapped: hub.annotateRequested(lookIn.s.path) }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: Menu.openAtPointer(hub.shotEntries(lookIn.s), null, lookIn.s.name, 0, 0) }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                AppGhost { text: qsTr("Annotate"); icon: "pen"; primary: true; onClicked: hub.annotateRequested(lookIn.s.path) }
                AppGhost { text: hub.narrow ? "" : qsTr("Copy"); tip: hub.narrow ? qsTr("Copy") : ""; icon: "copy"; ghost: true; onClicked: hub.copyShot(lookIn.s) }
                AppGhost { text: hub.narrow ? "" : qsTr("Pin"); tip: hub.narrow ? qsTr("Pin") : ""; icon: "shot-pin"; ghost: true; onClicked: hub.pinRequested(lookIn.s.path) }
                AppGhost { text: hub.narrow ? "" : qsTr("Share"); tip: hub.narrow ? qsTr("Share") : ""; icon: "share"; ghost: true; onClicked: hub.shareShot(lookIn.s) }
                Item { Layout.fillWidth: true }
                AppGhost { icon: "more"; tip: qsTr("More"); ghost: true; onClicked: Menu.openAtPointer(hub.shotEntries(lookIn.s), null, lookIn.s.name, 0, 0) }
            }
        }
    }

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "screenshot"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.screenshotOpen = true; hub.refresh(); return "screenshot"; }
        function region(): string { hub.shoot("region", 0); return "region"; }
        function window(): string { hub.shoot("window", 0); return "window"; }
        function screen(): string { hub.shoot("fullscreen", 0); return "screen"; }
        function last(): string { hub.shoot("lastregion", 0); return "last region"; }
        function text(): string { hub.shoot("text", 0); return "text"; }
        function scroll(): string { hub.shoot("scroll", 0); return "scrolling capture"; }
        function scrollregion(geom: string): string { hub.scrollRegion = geom; hub.shoot("scroll", 0); return "scrolling capture of " + geom; }
        function scrollstop(): string { hub.scrollStop(); return "stopping"; }
        function ocr(path: string): string { hub.ocrOpen(path); return path; }
        function colour(): string { hub.shoot("eyedrop", 0); return "colour"; }
        function delayed(mode: string, secs: int): string { hub.shoot(mode, secs); return mode + " in " + secs; }
        function cancel(): string { hub.cancelPending(); return "cancelled"; }
        function annotate(path: string): string { root.annotate(path); return path; }
        function pin(path: string): string { root.pin(path); return path; }
        function dismiss(): string { Bus.screenshotOpen = false; return "hidden"; }
        function state(): string {
            return JSON.stringify({ open: Bus.screenshotOpen, page: hub.page, pending: hub.pending, counting: hub.counting,
                                    shots: hub.shots.length, pins: root.pins.length, editing: root.editorWindow !== null && root.editorWindow.shown,
                                    marks: root.editorWindow ? root.editorWindow.items.length : 0, tool: root.editorWindow ? root.editorWindow.tool : "pen" });
        }
    }
}
