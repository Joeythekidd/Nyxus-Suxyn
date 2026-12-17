pragma ComponentBehavior: Bound
// Nyxus Suxyn — BRAIN. GTK chat that knows this machine, widget glass.
// You = coral. Machine = ice. Nothing leaves the laptop.
//
// ── DEEP (2026-12-01) ─────────────────────────────────────────────────────
// A chat app keeps its conversations. Each one is saved on this machine as it
// goes (brain-io.py chats: one JSON file each under ~/.local/share/nyxus/brain),
// listed on the left, searchable, pinnable, renamable, reopenable; "Delete"
// moves it to a trash folder beside them. Answers are drawn as the formatted
// text the engine writes (bold, lists, code). An empty conversation offers
// questions the engine really answers. "Re-read this machine" rebuilds the
// engine's index. Still local only: the engine, the index and the saved
// conversations are files on this laptop and nothing here touches the network.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "./appkit"
import "EditorSyntax.js" as Syn

AppWindow {
    id: win

    titleText: qsTr("Brain")
    iconName: "nyxus-brain"
    subtitleText: win.status
    open: Bus.brainOpen
    onDismissed: Bus.brainOpen = false
    implicitWidth: 1080
    implicitHeight: 720
    minimumSize: Qt.size(760, 520)

    property var messages: []
    property string draft: ""
    property bool busy: false
    readonly property bool unsavedWork: win.draft.length > 0        // AppSlot: a typed, unsent question is kept
    property string status: qsTr("Ask this machine.")
    readonly property color ice: Theme.swaIcePrime
    readonly property color iceHair: Theme.swaLitLook[4]
    readonly property color magma: Theme.mxBleed ? Theme.swaW : Theme.paintLayers.magma[5]
    readonly property color coral: Theme.swaWeaveGlow     // was a literal "#e07a5f" (Theme-token rule)

    // ── conversations ──────────────────────────────────────────────────────
    property var chats: []
    property string chatId: ""               // "" = not saved yet (nothing asked)
    property string chatTitle: ""
    property string chatQuery: ""
    property bool renaming: false
    readonly property var chatRows: {
        var q = win.chatQuery.trim().toLowerCase();
        return q.length ? win.chats.filter(function (c) { return String(c.title).toLowerCase().indexOf(q) >= 0 || String(c.text || "").indexOf(q) >= 0; }) : win.chats;
    }
    function when(t) {
        var d = new Date(Number(t) * 1000);
        if (isNaN(d.getTime()))
            return "";
        var now = new Date();
        if (d.toDateString() === now.toDateString()) return Qt.formatTime(d, Prefs.timeFmt);
        if (now - d < 6 * 86400000) return Qt.formatDate(d, "ddd");
        return Qt.formatDate(d, "d MMM");
    }
    function loadChats() { listProc.running = false; listProc.running = true; }
    function openChat(id) {
        if (win.busy)
            win.stop();
        loadProc.command = ["python3", win.io(), "chats", "load", id];
        loadProc.running = false;
        loadProc.running = true;
    }
    function persist() {
        if (!win.messages.length)
            return;
        var first = "";
        for (var i = 0; i < win.messages.length; i++)
            if (win.messages[i].who === "you") { first = win.messages[i].text; break; }
        if (!win.chatTitle.length)
            win.chatTitle = first.length > 60 ? first.slice(0, 57) + "…" : (first || qsTr("Conversation"));
        // keep the hand-over small enough for an environment variable: the last 80 turns, 12k characters each
        var msgs = win.messages.slice(-80).map(function (m) { return { who: m.who, text: String(m.text).slice(0, 12000) }; });
        storeProc.environment = ({ BRAIN_DOC: JSON.stringify({ title: win.chatTitle, messages: msgs }) });
        storeProc.command = ["python3", win.io(), "chats", "save", win.chatId];
        storeProc.running = false;
        storeProc.running = true;
    }
    function chatOp(op, id, extra) {
        opProc.command = ["python3", win.io(), "chats", op, id].concat(extra || []);
        opProc.running = false;
        opProc.running = true;
    }
    function deleteChat(c) {
        ask.show({ title: qsTr("Remove “%1”?").arg(c.title), body: qsTr("The conversation leaves the list and is moved to Brain's trash folder on this machine."),
                   choices: [{ id: "go", label: qsTr("Remove"), danger: true }] },
                 function (r) {
                     if (r !== "go")
                         return;
                     if (c.id === win.chatId)
                         win.newTopic();
                     win.chatOp("delete", c.id);
                 });
    }
    function startRename() { if (!win.chatId.length) return; win.renaming = true; renameField.text = win.chatTitle; renameField.inputItem.forceActiveFocus(); renameField.inputItem.selectAll(); }
    function chatMenu(c) {
        Menu.openAtPointer([
            { label: qsTr("Open"), icon: "next", action: function () { win.openChat(c.id); } },
            { label: c.pinned ? qsTr("Unpin") : qsTr("Pin to the top"), icon: "star", action: function () { win.chatOp("pin", c.id); } },
            { label: qsTr("Rename"), icon: "list", action: function () { if (c.id !== win.chatId) win.openChat(c.id); win._renameAfterLoad = (c.id !== win.chatId); if (c.id === win.chatId) win.startRename(); } },
            { separator: true },
            { label: qsTr("Copy the title"), icon: "clip", action: function () { win.copy(c.title); } },
            { separator: true },
            { label: qsTr("Remove…"), icon: "x", action: function () { win.deleteChat(c); } }
        ], null, c.title, 0, 0);
    }
    property bool _renameAfterLoad: false

    // questions the engine really answers (each was asked of it before it was put here)
    readonly property var starters: [
        { q: qsTr("How full is my disk?"), icon: "folder" },
        { q: qsTr("What is using the most memory?"), icon: "apps" },
        { q: qsTr("How is my battery?"), icon: "heart" },
        { q: qsTr("Is anything failing?"), icon: "warn" },
        { q: qsTr("What changed in the last update?"), icon: "dl" },
        { q: qsTr("How do I take a screenshot?"), icon: "key" },
        { q: qsTr("How hot is the CPU?"), icon: "info" },
        { q: qsTr("What is my IP address?"), icon: "lock" }
    ]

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

    onOpenChanged: if (open) {
        win.loadChats();
        if (win.messages.length === 0)
            win.status = qsTr("Ask this machine.");
    }

    // ── Phase 10: a chat you can work with ───────────────────────────────
    // answers are selectable and copyable, each bubble has a right-click menu (Copy · Copy the conversation ·
    // Ask again · Ask this instead), Up in an empty box brings back what you asked, Stop ends a slow answer,
    // Ctrl+L / Ctrl+N starts a new topic, Ctrl+S saves the conversation as Markdown in ~/Documents.
    property int recall: -1
    property bool _stopped: false
    readonly property var asked: win.messages.filter(function (m) { return m.who === "you"; }).map(function (m) { return m.text; })
    function copy(s) { Run.copy(s, function () { win.status = qsTr("Copied."); }, function (why) { win.status = qsTr("Couldn't copy — %1").arg(why); }); }
    function transcript() {
        return win.messages.map(function (m) { return (m.who === "you" ? "**You:** " : "**Brain:** ") + m.text; }).join("\n\n");
    }
    function newTopic() {
        if (win.busy) win.stop();
        win.messages = [];
        win.chatId = "";
        win.chatTitle = "";
        win.renaming = false;
        win.recall = -1;
        win.status = qsTr("New conversation.");
        askField.inputItem.forceActiveFocus();
    }
    function stop() {
        if (!win.busy) return;
        win._stopped = true;
        askProc.running = false;
        win.busy = false;
        win.messages = win.messages.concat([{ who: "brain", text: qsTr("(stopped)") }]);
        win.status = qsTr("Stopped.");
        win.persist();
    }
    function askAgain(q) { if (win.busy) return; win.draft = q; askField.text = q; win.send(); }
    function save() {
        if (!win.messages.length) return;
        var name = "Brain " + Qt.formatDateTime(new Date(), "yyyy-MM-dd HHmm") + ".md";
        saveProc.environment = ({ D: (Quickshell.env("HOME") || "") + "/Documents", N: name, T: "# " + (win.chatTitle || "Brain") + " — " + Qt.formatDateTime(new Date(), ("d MMMM yyyy, " + Prefs.timeFmt)) + "\n\n" + win.transcript() + "\n" });
        saveProc.running = false;
        saveProc.running = true;
        win.status = qsTr("Saved to Documents/%1").arg(name);
    }
    Process { id: saveProc; command: ["sh", "-c", 'mkdir -p "$D" && printf %s "$T" > "$D/$N"'] }
    function bubbleMenu(m, edit) {
        var rows = [];
        if (edit && edit.selectedText.length) rows.push({ label: qsTr("Copy selection"), icon: "clip", hint: "Ctrl+C", action: function () { edit.copy(); } });
        rows.push({ label: m.who === "you" ? qsTr("Copy question") : qsTr("Copy answer"), icon: "clip", action: function () { win.copy(m.text); } },
                  { label: qsTr("Copy the conversation"), icon: "clip", hint: "Ctrl+Shift+C", action: function () { win.copy(win.transcript()); } });
        if (m.who === "you") rows.push({ separator: true },
                  { label: qsTr("Ask again"), icon: "refresh", action: function () { win.askAgain(m.text); } },
                  { label: qsTr("Edit and ask"), icon: "list", action: function () { askField.text = m.text; win.draft = m.text; askField.inputItem.forceActiveFocus(); } });
        rows.push({ separator: true },
                  { label: qsTr("Save to Documents"), icon: "dl", hint: "Ctrl+S", action: function () { win.save(); } },
                  { label: qsTr("New conversation"), icon: "plus", hint: "Ctrl+N", action: function () { win.newTopic(); } });
        Menu.openAtPointer(rows, null, m.who === "you" ? qsTr("You") : qsTr("Brain"), 0, 0);
    }
    Shortcut { sequences: ["Ctrl+L", "Ctrl+N"]; enabled: win.visible; onActivated: win.newTopic() }
    Shortcut { sequences: ["Ctrl+S"]; enabled: win.visible; onActivated: win.save() }
    Shortcut { sequences: ["Ctrl+F"]; enabled: win.visible; onActivated: { chatSearch.inputItem.forceActiveFocus(); chatSearch.inputItem.selectAll(); } }
    Shortcut { sequences: ["Ctrl+Shift+C"]; enabled: win.visible && win.messages.length > 0; onActivated: win.copy(win.transcript()) }
    Shortcut { sequences: ["F2"]; enabled: win.visible && win.chatId.length > 0; onActivated: win.startRename() }
    Shortcut { sequences: ["Escape"]; enabled: win.visible && (win.busy || win.renaming) && !ask.shown; onActivated: { if (win.renaming) win.renaming = false; else win.stop(); } }

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "brain"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.brainOpen = true; return "brain"; }
        function dismiss(): string { Bus.brainOpen = false; return "hidden"; }
        function ask(q: string): string { Bus.brainOpen = true; win.draft = q; win.send(); return "asked"; }
        function fresh(): string { win.newTopic(); return "new"; }
        function state(): string {
            return JSON.stringify({ open: win.visible, busy: win.busy, messages: win.messages.length, chats: win.chats.length,
                                    chatId: win.chatId, title: win.chatTitle, status: win.status });
        }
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
                win.persist();
            }
        }
    }
    Process {
        id: listProc
        running: false
        command: ["python3", win.io(), "chats", "list"]
        stdout: StdioCollector {
            onStreamFinished: { try { win.chats = JSON.parse(String(this.text)).chats || []; } catch (e) { win.chats = []; } }
        }
    }
    Process {
        id: loadProc
        running: false
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (!j.ok) { win.status = qsTr("That conversation is gone."); win.loadChats(); return; }
                    win.messages = j.messages || [];
                    win.chatId = j.id;
                    win.chatTitle = j.title || "";
                    win.recall = -1;
                    win.renaming = false;
                    win.status = qsTr("Opened “%1”.").arg(win.chatTitle);
                    if (win._renameAfterLoad) { win._renameAfterLoad = false; win.startRename(); }
                } catch (e) { win.status = qsTr("That conversation could not be read."); }
            }
        }
    }
    Process {
        id: storeProc
        running: false
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { var j = JSON.parse(String(this.text)); if (j.ok && j.id) win.chatId = j.id; } catch (e) { }
                win.loadChats();
            }
        }
    }
    Process {
        id: opProc
        running: false
        command: ["true"]
        stdout: StdioCollector { onStreamFinished: win.loadChats() }
    }
    Process {
        id: reindexProc
        running: false
        command: ["python3", win.io(), "reindex"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { var j = JSON.parse(String(this.text)); win.status = j.ok ? qsTr("This machine was read again.") : qsTr("Could not re-read this machine."); }
                catch (e) { win.status = qsTr("Could not re-read this machine."); }
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: Theme.s5

        // ── conversations ──
        ColumnLayout {
            Layout.preferredWidth: 248
            Layout.maximumWidth: 248
            Layout.fillHeight: true
            spacing: Theme.s3
            SetButton { Layout.fillWidth: true; small: true; primary: true; icon: "plus"; text: qsTr("New conversation"); onClicked: win.newTopic() }
            SetField {
                id: chatSearch
                Layout.fillWidth: true
                placeholder: qsTr("Search conversations  (Ctrl+F)")
                onEdited: function (t) { win.chatQuery = t; }
                inputItem.Keys.onEscapePressed: function (e) {
                    if (chatSearch.text.length) { chatSearch.text = ""; win.chatQuery = ""; e.accepted = true; }
                    else e.accepted = false;
                }
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Flickable {
                    id: chatsFlick
                    anchors.fill: parent
                    anchors.rightMargin: Theme.s4
                    clip: true
                    contentWidth: width
                    contentHeight: chatsCol.height
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: chatsCol
                        width: parent.width
                        Repeater {
                            model: win.chatRows
                            AppRow {
                                required property var modelData
                                required property int index
                                width: chatsCol.width
                                icon: modelData.pinned ? "star" : "list"
                                title: modelData.title
                                sub: win.when(modelData.updated) + "  ·  " + (Math.ceil(modelData.count / 2) === 1 ? qsTr("1 question") : qsTr("%1 questions").arg(Math.ceil(modelData.count / 2)))
                                selected: modelData.id === win.chatId
                                last: index === win.chatRows.length - 1
                                onTapped: win.openChat(modelData.id)
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.chatMenu(parent.modelData) }
                            }
                        }
                    }
                }
                ScrollRail { flick: chatsFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                Text {
                    renderType: Theme.textCrisp
                    anchors.centerIn: parent
                    width: parent.width - Theme.s6
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: win.chatRows.length === 0
                    text: win.chatQuery.length ? qsTr("No conversation matches.") : qsTr("Conversations are kept here as you have them — on this machine only.")
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                }
            }
            SetButton { Layout.fillWidth: true; small: true; ghost: true; icon: "refresh"; text: reindexProc.running ? qsTr("Reading this machine…") : qsTr("Re-read this machine"); busy: reindexProc.running; enabled: !reindexProc.running; onClicked: { reindexProc.running = false; reindexProc.running = true; win.status = qsTr("Reading this machine again…"); } }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4

            AppInst {
                Layout.fillWidth: true
                label: win.chatTitle.length ? win.chatTitle : qsTr("Agent")
                status: win.busy ? qsTr("Thinking") : qsTr("Ready")
                level: win.busy ? 1 : 0
                live: qsTr("local only")
                readouts: [{ label: qsTr("Asked"), value: String(win.messages.filter(function (m) { return m.who === "you"; }).length) },
                           { label: qsTr("Answered"), value: String(win.messages.filter(function (m) { return m.who !== "you"; }).length) },
                           { label: qsTr("Where"), value: qsTr("this machine") }]
            }
            RowLayout {
                Layout.fillWidth: true
                visible: win.renaming
                spacing: Theme.s3
                SetField {
                    id: renameField
                    Layout.fillWidth: true
                    placeholder: qsTr("Name this conversation")
                    onAccepted: { var t = renameField.text.trim(); if (t.length && win.chatId.length) { win.chatTitle = t; win.chatOp("rename", win.chatId, [t]); } win.renaming = false; askField.inputItem.forceActiveFocus(); }
                }
                SetButton { small: true; text: qsTr("Save name"); onClicked: renameField.accepted() }
                SetButton { small: true; ghost: true; icon: "x"; onClicked: win.renaming = false }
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
                                width: Math.min(chatCol.width - 8, 680)
                                height: Theme.up4(msg.implicitHeight + 2 * Theme.s4)
                                x: mine ? Math.max(0, chatCol.width - width) : 0
                                SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
                                    anchors.fill: parent
                                    cut: Theme.instChamfer
                                    edge: bub.mine ? FaceKit.instLine : FaceKit.instLineSoft
                                    fill: bub.mine ? FaceKit.instWash : FaceKit.a(Theme.swaVoid, 0.34)
                                }
                                TextEdit {
                                    id: msg
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: Theme.s4
                                    text: bub.mine ? bub.modelData.text : Syn.safeMarkdown(bub.modelData.text)   // the engine may repeat a mail it read: no raw HTML, no pictures (Q-039f D1)
                                    // the engine writes Markdown (bold, lists, code); what the person typed stays as typed
                                    textFormat: bub.mine ? TextEdit.PlainText : TextEdit.MarkdownText
                                    readOnly: true
                                    selectByMouse: true
                                    color: FaceKit.text
                                    selectionColor: Theme.soften(Theme.swaAccFill, 0.40)
                                    selectedTextColor: Theme.swaTextValue
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.instTBody
                                    font.hintingPreference: Theme.textHint
                                    renderType: Theme.textRender
                                    wrapMode: TextEdit.Wrap
                                    onLinkActivated: function (link) { Qt.openUrlExternally(link); }
                                }
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.bubbleMenu(bub.modelData, msg) }
                            }
                        }
                    }
                    onContentHeightChanged: contentY = Math.max(0, contentHeight - height)
                }
                // an empty conversation: questions this machine can answer
                ColumnLayout {
                    visible: win.messages.length === 0
                    anchors.centerIn: parent
                    width: Math.min(parent.width - Theme.s8, 620)
                    spacing: Theme.s4
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Ask this machine")
                        color: Theme.swaTextValue
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tTitle
                        font.weight: Font.DemiBold
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: qsTr("Nothing leaves this laptop. Ask about the disk, heat, updates, the desktop or how to do something — or start with one of these.")
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                    }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: width > 480 ? 2 : 1
                        columnSpacing: Theme.s3
                        rowSpacing: Theme.s3
                        Repeater {
                            model: win.starters
                            Item {
                                id: chip
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                implicitHeight: 40
                                HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: win.askAgain(chip.modelData.q) }
                                SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
                                    anchors.fill: parent
                                    cut: Theme.instChamfer
                                    edge: chipHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
                                    fill: chipHov.hovered ? FaceKit.instWash : FaceKit.a(Theme.swaVoid, 0.34)
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s4
                                    anchors.rightMargin: Theme.s4
                                    spacing: Theme.s3
                                    GlyphIcon { name: chip.modelData.icon; size: 14; color: win.ice }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: chip.modelData.q
                                        color: Theme.swaTextValue
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tLabel
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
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
                    FieldMenu { target: parent.inputItem }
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
                SetButton { text: win.busy ? qsTr("Thinking…") : qsTr("Ask"); primary: true; icon: "next"
                    busy: win.busy; enabled: !win.busy; onClicked: win.send() }
                SetButton { visible: win.busy; text: qsTr("Stop"); ghost: true; icon: "x"; onClicked: win.stop() }
                SetButton { visible: !win.busy && win.messages.length > 0; ghost: true; icon: "dl"; onClicked: win.save() }
                SetButton { visible: !win.busy && win.chatId.length > 0; ghost: true; icon: "list"; onClicked: win.startRename() }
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

    AskSheet { id: ask; anchors.fill: parent; z: 90 }
}
