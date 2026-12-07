// Mimir — the chat box. Tiling chat over the REAL Nyxus widget glass.
//
// ⚠ THIS FILE IS DEPLOYED INTO ~/.config/quickshell/ (beside Theme.qml,
// Pane.qml, GlassMaterial.qml, shaders/). That is deliberate and is what lets
// Mimir use the ACTUAL widget material — `Pane {}` and the `Theme` singleton —
// instead of a hand-faked approximation the owner (rightly) kept rejecting.
// Quickshell auto-discovers the `pragma Singleton` Theme and resolves the
// sibling components; the pane shader loads by its relative path.
//
// It is STILL a separate process: launched with `qs -p mimir.qml`, its own
// window, never merged into the running shell. shell.qml does not reference it,
// so the live desktop never loads it. A bad edit breaks Mimir, not the desktop.
//
// The owner's flow: opens as one chat; '+ split' to up to four; click a grid
// panel to focus it full; back to the grid. Draggable by the header. Magma
// frame outside, pale glacier seams inside, genuine glass throughout.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Layouts

ShellRoot {
    id: root

    readonly property string lib: Quickshell.env("HOME") + "/Projects/librarian"
    readonly property string py: "python3"

    readonly property color magma: "#ff7847"                     // Theme.spectrumTip
    readonly property color pale:  "#b7e6f2"                     // glacier[5] ice PALE

    property string mode: "single"      // single | grid | focus
    property int focusIdx: 0
    property int count: 1
    property real dragX: 0
    property real dragY: 0
    property var histText: ({})
    property var pending: ({})
    property var _procs: ({})

    function addPanel() { if (root.count < 4) { root.count += 1; root.mode = "grid"; } }
    function focus(i) { root.focusIdx = i; root.mode = "focus"; }
    function toGrid() { root.mode = root.count > 1 ? "grid" : "single"; }

    function ask(idx, q) {
        console.log("MIMIR-DBG ask called idx=" + idx + " q=[" + q + "]");
        if (!q || q.length === 0) { console.log("MIMIR-DBG empty, skip"); return; }
        var h = Object.assign({}, root.histText);
        h[idx] = (h[idx] === undefined ? "" : h[idx]) + "\n\nyou: " + q;
        root.histText = h;
        var p = Object.assign({}, root.pending); p[idx] = true; root.pending = p;
        var proc = root._procs[idx];
        console.log("MIMIR-DBG proc lookup idx=" + idx + " found=" + (proc ? "yes" : "NO"));
        if (proc) {
            proc.command = [root.py, root.lib + "/chat.py", q];
            proc.running = true;
            console.log("MIMIR-DBG proc.running set true");
        }
    }

    function _reply(slot, txt) {
        var body = String(txt).trim();
        if (body.length === 0) body = "(no answer came back \u2014 is Ollama running?)";
        console.log("MIMIR-DBG reply slot=" + slot + " text=[" + body.substring(0, 40) + "]");
        var h = Object.assign({}, root.histText);
        h[slot] = (h[slot] || "") + "\n\nMimir: " + body;
        root.histText = h;
        var p = Object.assign({}, root.pending); p[slot] = false; root.pending = p;
    }

    // ⚠ THE ACTUAL KEYBOARD FIX. On this Hyprland a layer surface does not get
    // keyboard from keyboardFocus alone — the shell's own Launcher proves it and
    // uses this: a HyprlandFocusGrab captures keyboard (and pointer) to the
    // window while open, which is what finally lets the TextInput receive keys.
    // Bonus: clicking outside the grab clears it, so click-away-to-close is back
    // for free. `windows: [win]` binds the grab to Mimir's PanelWindow.
    HyprlandFocusGrab {
        id: grab
        active: true
        windows: [win]
        onCleared: Qt.quit()
        onActiveChanged: {
            console.log("MIMIR-DBG grab active=" + active);
            // The Launcher's lesson (Launcher.qml:763): focus:true does NOT
            // become activeFocus until the grab lands. Force it one tick after.
            if (active) focusSoon.restart();
        }
    }
    // the currently-active big input registers itself here so the timer can
    // focus the right one across single/focus modes.
    property var activeInput: null
    Timer {
        id: focusSoon
        interval: 60
        onTriggered: {
            if (root.activeInput) {
                root.activeInput.forceActiveFocus();
                console.log("MIMIR-DBG forced focus on active input");
            } else {
                console.log("MIMIR-DBG no active input to focus");
            }
        }
    }

    PanelWindow {
        id: win
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        WlrLayershell.layer: WlrLayershell.Overlay
        WlrLayershell.namespace: "nyxus-mimir"   // earns the shell's blur rule
        // Exclusive: pointer already works (the ✕ closes it), but OnDemand
        // never granted the keyboard, so typing did nothing. Exclusive gives the
        // surface the keyboard while it is open. The mask below is what makes
        // the pointer work, so both are needed together.
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        exclusiveZone: 0

        // ⚠ THE INPUT REGION. Without this a full-screen layer surface takes no
        // pointer OR keyboard input — which is exactly why typing and dragging
        // were both dead. The shell's own Launcher/SidePanel declare the same
        // mask (see Launcher.qml:860). Input is accepted only over the panel
        // rect; everywhere else is click-through to the desktop, so the dim
        // scrim below stays purely visual. x/y/width/height, not `item:` — the
        // Launcher's note warns `item:` maps through the panel's transforms.
        mask: Region {
            x: panel.x
            y: panel.y
            width: panel.width
            height: panel.height
        }

        // visual-only dim behind the box (no MouseArea — the mask above makes
        // this area click-through; close with ✕ or the hotkey).
        Rectangle {
            anchors.fill: parent
            color: Theme.glassScrim
        }

        Item {
            id: panel
            width: root.mode === "single" ? 620 : 900
            height: root.mode === "single" ? 440 : 560
            x: Math.max(8, Math.min(win.width - width - 8, (win.width - width) / 2 + root.dragX))
            y: Math.max(8, Math.min(win.height - height - 8, (win.height - height) / 2 + root.dragY))
            Behavior on width  { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            // THE REAL GLASS — the widget's own Pane, elevation 2 for the box.
            Pane {
                anchors.fill: parent
                elevation: 2
                radius: Theme.r3
            }
            // magma outer frame — a ring just inside the Pane's edge
            Rectangle {
                anchors.fill: parent
                radius: Theme.r3
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(root.magma.r, root.magma.g, root.magma.b, 0.55)
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                // header is a solid strip: a DragHandler covers it (moves the
                // box), and the button row sits ABOVE the handler so the buttons
                // still click. A handler on a bare RowLayout missed the empty
                // gaps and felt dead — this grabs the whole strip.
                Item {
                    id: header
                    Layout.fillWidth: true
                    implicitHeight: 30

                    DragHandler {
                        id: dh
                        target: null
                        property real sx: 0
                        property real sy: 0
                        onActiveChanged: if (active) { sx = root.dragX; sy = root.dragY; }
                        // activeTranslation, not translation — the plain name is
                        // deprecated in this Qt6 and returned nothing, so the box
                        // never moved. activeTranslation is the live drag delta.
                        onActiveTranslationChanged: {
                            root.dragX = sx + activeTranslation.x;
                            root.dragY = sy + activeTranslation.y;
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        spacing: 10
                        HeaderBtn { visible: root.mode === "focus"; label: "‹ back"; onTap: root.toGrid() }
                    Text {
                        renderType: Theme.textCrisp
                        text: root.mode === "focus" ? "Mimir · chat " + (root.focusIdx + 1) : "Mimir"
                        color: Theme.textValue; font.pixelSize: 17; font.weight: Font.Medium
                    }
                    Item { Layout.fillWidth: true }
                        HeaderBtn {
                            visible: root.mode !== "focus" && root.count < 4
                            label: root.count === 1 ? "+ split" : "+ panel"
                            onTap: root.addPanel()
                        }
                        HeaderBtn { label: "✕"; onTap: Qt.quit() }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ChatPanel { anchors.fill: parent; visible: root.mode === "single"; idx: 0; big: true }
                    ChatPanel { anchors.fill: parent; visible: root.mode === "focus"; idx: root.focusIdx; big: true }

                    GridLayout {
                        anchors.fill: parent
                        visible: root.mode === "grid"
                        columns: 2
                        rowSpacing: 12
                        columnSpacing: 12
                        Repeater {
                            model: root.count
                            ChatPanel {
                                required property int index
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                idx: index
                                big: false
                                clickToFocus: true
                            }
                        }
                    }
                }
            }
        }
    }

    component HeaderBtn: Rectangle {
        property string label: ""
        signal tap()
        implicitWidth: t.implicitWidth + 20
        implicitHeight: 28
        radius: 8
        color: ma.containsMouse ? Theme.glassFill : "transparent"
        border.color: Qt.rgba(root.pale.r, root.pale.g, root.pale.b, ma.containsMouse ? 0.45 : 0)
        border.width: 1
        Text { renderType: Theme.textCrisp; id: t; anchors.centerIn: parent; textFormat: Text.PlainText; text: parent.label; color: Theme.textLabel; font.pixelSize: 13 }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor; onClicked: parent.tap() }
    }

    component ChatPanel: Item {
        id: cp
        property int idx: 0
        property bool big: false
        property bool clickToFocus: false

        // each tile is ALSO a real Pane — the genuine widget glass, elevation 1
        Pane { anchors.fill: parent; elevation: 1; radius: Theme.r2 }
        // pale glacier inner seam, brighter on hover
        Rectangle {
            anchors.fill: parent
            radius: Theme.r2
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(root.pale.r, root.pale.g, root.pale.b, hov.hovered ? 0.45 : 0.20)
        }

        readonly property string transcript:
            (root.histText[cp.idx] !== undefined) ? root.histText[cp.idx]
            : "How can I help? Ask me to find a file, check the machine, or\nwhat came in."

        HoverHandler { id: hov }
        TapHandler { enabled: cp.clickToFocus; onTapped: root.focus(cp.idx) }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: cp.big ? 16 : 12
            spacing: 8
            Flickable {
                id: scroller
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: body.implicitHeight
                clip: true
                Text {
                    renderType: Theme.textCrisp
                    id: body
                    width: parent.width
                    text: cp.transcript
                    color: Theme.textValue
                    font.pixelSize: cp.big ? 14 : 12
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                }
            }
            Rectangle {
                Layout.fillWidth: true
                height: cp.big ? 44 : 34
                radius: 10
                color: Theme.glassFill
                border.color: Qt.rgba(root.pale.r, root.pale.g, root.pale.b, 0.22)
                border.width: 1
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    TextInput {
                        renderType: Theme.textCrisp
                        id: input
                        Layout.fillWidth: true
                        color: Theme.textValue
                        font.pixelSize: cp.big ? 15 : 12
                        clip: true
                        focus: cp.big
                        activeFocusOnTab: true
                        // register the big input so the post-grab focus timer
                        // targets it; also self-focus on click.
                        Component.onCompleted: if (cp.big) root.activeInput = input
                        onVisibleChanged: if (visible && cp.big) root.activeInput = input
                        MouseArea {
                            anchors.fill: parent
                            onClicked: { root.activeInput = input; input.forceActiveFocus(); }
                        }
                        onActiveFocusChanged: console.log("MIMIR-DBG input activeFocus=" + activeFocus + " big=" + cp.big)
                        onAccepted: { root.ask(cp.idx, text); text = ""; }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.verticalCenter: parent.verticalCenter
                            text: cp.big ? "Ask Mimir…" : "Ask…"
                            color: Theme.textLabel
                            font.pixelSize: cp.big ? 15 : 12
                            visible: input.text.length === 0
                        }
                    }
                    Text { renderType: Theme.textCrisp; text: (root.pending[cp.idx] === true) ? "…" : "⏎"
                           color: Theme.textLabel; font.pixelSize: 14 }
                }
            }
        }
    }

    // THE BUG THAT MADE MIMIR DO NOTHING AT ALL, and it was never the
    // engine. This was a `Repeater { model: 4; Item { Process {} } }` sitting
    // directly under ShellRoot. A Repeater is a QQuickItem and instantiates
    // its delegates into a VISUAL PARENT -- ShellRoot is not one -- so the four
    // delegates were never created, `root._procs` stayed an empty object, and
    // every question hit the `if (proc)` guard in ask() and fell through
    // silently. The debug lines from his machine, verbatim:
    //
    //     MIMIR-DBG ask called idx=0 q=[how much disk space do I have...]
    //     MIMIR-DBG proc lookup idx=0 found=NO
    //
    // So Mimir accepted the question, printed "you: ..." in the transcript and
    // then sat there -- indistinguishable from a slow or misconfigured model,
    // which is exactly why the model kept getting the blame. chat.py was never
    // invoked ONCE.
    //
    // Four plain Process objects. They are not in a layout and need no visual
    // parent, so they exist the moment the component completes. No Repeater,
    // no Instantiator, nothing that can silently instantiate zero.
    Process {
        id: proc0
        property int slot: 0
        stdout: StdioCollector {
            onStreamFinished: root._reply(proc0.slot, this.text)
        }
    }
    Process {
        id: proc1
        property int slot: 1
        stdout: StdioCollector {
            onStreamFinished: root._reply(proc1.slot, this.text)
        }
    }
    Process {
        id: proc2
        property int slot: 2
        stdout: StdioCollector {
            onStreamFinished: root._reply(proc2.slot, this.text)
        }
    }
    Process {
        id: proc3
        property int slot: 3
        stdout: StdioCollector {
            onStreamFinished: root._reply(proc3.slot, this.text)
        }
    }

    // Registered explicitly rather than from a delegate's Component.onCompleted,
    // so a missing slot is a startup error instead of a dead Enter key.
    Component.onCompleted: {
        root._procs = { 0: proc0, 1: proc1, 2: proc2, 3: proc3 };
        console.log("MIMIR-DBG registered procs=" + Object.keys(root._procs).length);
    }
}
