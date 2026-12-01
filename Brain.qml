pragma ComponentBehavior: Bound
// Nyxus Suxyn — BRAIN. GTK chat that knows this machine, widget glass.
// You = coral. Machine = ice. Nothing leaves the laptop.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Brain")
    iconName: "nyxus-brain"
    subtitleText: win.status
    open: Bus.brainOpen
    onDismissed: Bus.brainOpen = false
    implicitWidth: 920
    implicitHeight: 680
    minimumSize: Qt.size(640, 480)

    property var messages: []
    property string draft: ""
    property bool busy: false
    property string status: qsTr("Ask this machine.")
    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property color coral: Theme.copperGlow     // was a literal "#e07a5f" (Theme-token rule)

    function io() { return Quickshell.shellPath("brain-io.py"); }  // the running tree, wherever it is installed
    function send() {
        var q = win.draft.trim();
        if (!q.length || win.busy) return;
        win.recall = -1;
        win._stopped = false;
        win.messages = win.messages.concat([{ who: "you", text: q }]);
        win.draft = "";
        askField.text = "";
        win.busy = true;
        win.status = qsTr("Thinking…");
        askProc.command = ["python3", win.io(), "ask", q];
        askProc.running = false;
        askProc.running = true;
    }

    onOpenChanged: if (open && win.messages.length === 0)
        win.status = qsTr("Ask this machine.")

    // ── Phase 10: a chat you can work with ───────────────────────────────
    // answers are selectable and copyable, each bubble has a right-click menu (Copy · Copy the conversation ·
    // Ask again · Ask this instead), Up in an empty box brings back what you asked, Stop ends a slow answer,
    // Ctrl+L / Ctrl+N starts a new topic, Ctrl+S saves the conversation as Markdown in ~/Documents.
    property int recall: -1
    property bool _stopped: false
    readonly property var asked: win.messages.filter(function (m) { return m.who === "you"; }).map(function (m) { return m.text; })
    function copy(s) { Quickshell.execDetached(["wl-copy", "-n", "--", String(s)]); win.status = qsTr("Copied."); }
    function transcript() {
        return win.messages.map(function (m) { return (m.who === "you" ? "**You:** " : "**Brain:** ") + m.text; }).join("\n\n");
    }
    function newTopic() { if (win.busy) win.stop(); win.messages = []; win.recall = -1; win.status = qsTr("New topic."); askField.inputItem.forceActiveFocus(); }
    function stop() {
        if (!win.busy) return;
        win._stopped = true;
        askProc.running = false;
        win.busy = false;
        win.messages = win.messages.concat([{ who: "brain", text: qsTr("(stopped)") }]);
        win.status = qsTr("Stopped.");
    }
    function askAgain(q) { if (win.busy) return; win.draft = q; askField.text = q; win.send(); }
    function save() {
        if (!win.messages.length) return;
        var name = "Brain " + Qt.formatDateTime(new Date(), "yyyy-MM-dd HHmm") + ".md";
        saveProc.environment = ({ D: (Quickshell.env("HOME") || "") + "/Documents", N: name, T: "# Brain — " + Qt.formatDateTime(new Date(), "d MMMM yyyy, HH:mm") + "\n\n" + win.transcript() + "\n" });
        saveProc.running = false;
        saveProc.running = true;
        win.status = qsTr("Saved to Documents/%1").arg(name);
    }
    Process { id: saveProc; command: ["sh", "-c", 'mkdir -p "$D" && printf %s "$T" > "$D/$N"'] }
    function bubbleMenu(m, edit) {
        var rows = [];
        if (edit && edit.selectedText.length) rows.push({ label: qsTr("Copy selection"), icon: "copy", hint: "Ctrl+C", action: function () { edit.copy(); } });
        rows.push({ label: m.who === "you" ? qsTr("Copy question") : qsTr("Copy answer"), icon: "copy", action: function () { win.copy(m.text); } },
                  { label: qsTr("Copy the conversation"), icon: "clip", action: function () { win.copy(win.transcript()); } });
        if (m.who === "you") rows.push({ separator: true },
                  { label: qsTr("Ask again"), icon: "refresh", action: function () { win.askAgain(m.text); } },
                  { label: qsTr("Edit and ask"), icon: "pen", action: function () { askField.text = m.text; win.draft = m.text; askField.inputItem.forceActiveFocus(); } });
        rows.push({ separator: true },
                  { label: qsTr("Save conversation"), icon: "save", hint: "Ctrl+S", action: function () { win.save(); } },
                  { label: qsTr("New topic"), icon: "plus", hint: "Ctrl+L", action: function () { win.newTopic(); } });
        Menu.openAtPointer(rows, null, m.who === "you" ? qsTr("You") : qsTr("Brain"), 0, 0);
    }
    Shortcut { sequences: ["Ctrl+L", "Ctrl+N"]; enabled: win.visible; onActivated: win.newTopic() }
    Shortcut { sequences: ["Ctrl+S"]; enabled: win.visible; onActivated: win.save() }

    IpcHandler {
        target: "brain"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.brainOpen = true; return "brain"; }
        function dismiss(): string { Bus.brainOpen = false; return "hidden"; }
    }

    Process {
        id: askProc
        running: false
        command: ["python3", win.io(), "ask", "ping"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (win._stopped) return;          // Stop already answered for it
                win.busy = false;
                try {
                    var j = JSON.parse(String(this.text));
                    win.messages = win.messages.concat([{ who: "brain", text: j.text || "No answer." }]);
                    win.status = j.ok ? qsTr("Ready.") : qsTr("Could not answer.");
                } catch (e) {
                    win.messages = win.messages.concat([{ who: "brain", text: String(this.text).trim() || "No answer." }]);
                    win.status = qsTr("Ready.");
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s4

        AppInst {
            Layout.fillWidth: true
            label: qsTr("Agent")
            status: win.busy ? qsTr("Thinking") : qsTr("Ready")
            level: win.busy ? 1 : 0
            live: qsTr("local only")
            readouts: [{ label: qsTr("Asked"), value: String(win.messages.filter(function (m) { return m.who === "you"; }).length) },
                       { label: qsTr("Answered"), value: String(win.messages.filter(function (m) { return m.who !== "you"; }).length) },
                       { label: qsTr("Where"), value: qsTr("this machine") }]
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Flickable {
                id: chatFlick
                anchors.fill: parent
                anchors.rightMargin: Theme.s4
                clip: true
                contentWidth: width
                contentHeight: chatCol.height
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: chatCol
                    width: parent.width
                    spacing: Theme.s3
                    Repeater {
                        model: win.messages
                        Item {
                            id: bub
                            required property var modelData
                            readonly property bool mine: modelData.who === "you"
                            width: Math.min(chatCol.width - 8, 640)
                            height: Theme.up4(msg.implicitHeight + 2 * Theme.s4)
                            x: mine ? Math.max(0, chatCol.width - width) : 0
                            SetEtch {
                                anchors.fill: parent
                                cut: Theme.instChamfer
                                edge: bub.mine ? FaceKit.instLine : FaceKit.instLineSoft
                                fill: bub.mine ? FaceKit.instWash : FaceKit.a(Theme.void_, 0.34)
                            }
                            TextEdit {
                                id: msg
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins: Theme.s4
                                text: bub.modelData.text
                                readOnly: true
                                selectByMouse: true
                                color: FaceKit.text
                                selectionColor: Theme.soften(Theme.accent, 0.40)
                                selectedTextColor: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.instTBody
                                font.hintingPreference: Theme.textHint
                                renderType: Theme.textRender
                                wrapMode: TextEdit.Wrap
                            }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.bubbleMenu(bub.modelData, msg) }
                        }
                    }
                }
                onContentHeightChanged: contentY = Math.max(0, contentHeight - height)
            }
            SetEmpty {
                visible: win.messages.length === 0
                anchors.fill: parent
                icon: "brain"
                title: qsTr("Ask this machine")
                text: qsTr("Nothing leaves this laptop. Ask about disk, heat, Hyprland, or the build.")
            }
            ScrollRail {
                flick: chatFlick
                visible: win.messages.length > 0
                anchors.right: parent.right
                anchors.top: parent.top; anchors.bottom: parent.bottom
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetField {
                id: askField
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.instBtnH
                placeholder: qsTr("Ask this machine…")
                onEdited: function (t) { win.draft = t; }
                onAccepted: win.send()
                inputItem.Keys.onUpPressed: function (e) {
                    if (win.asked.length === 0 || (askField.text.length && win.recall < 0)) { e.accepted = false; return; }
                    win.recall = win.recall < 0 ? win.asked.length - 1 : Math.max(0, win.recall - 1);
                    askField.text = win.asked[win.recall]; win.draft = askField.text; e.accepted = true;
                }
                inputItem.Keys.onDownPressed: function (e) {
                    if (win.recall < 0) { e.accepted = false; return; }
                    win.recall = win.recall + 1 < win.asked.length ? win.recall + 1 : -1;
                    askField.text = win.recall < 0 ? "" : win.asked[win.recall]; win.draft = askField.text; e.accepted = true;
                }
            }
            SetButton { text: win.busy ? qsTr("Thinking…") : qsTr("Ask"); primary: true; icon: "up"
                busy: win.busy; enabled: !win.busy; onClicked: win.send() }
            SetButton { visible: win.busy; text: qsTr("Stop"); ghost: true; icon: "x"; onClicked: win.stop() }
            SetButton { visible: !win.busy && win.messages.length > 0; ghost: true; icon: "save"; onClicked: win.save() }
            SetButton { text: qsTr("New topic"); ghost: true; icon: "plus"
                enabled: win.messages.length > 0
                onClicked: win.newTopic() }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: win.status
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.instTCap
            elide: Text.ElideRight
        }
    }
}
