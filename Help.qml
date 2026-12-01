pragma ComponentBehavior: Bound
// Nyxus Suxyn — HELP. GTK open-book (contents + page), widget glass.
// Same nyxus_help_content.py. Magma pip on HELP. Tape untouched.
//
// 2026-11-21 (apps step 5): the contents are grouped under their category
// names; the search box searches the WHOLE book through help-io.py (titles,
// summaries, keywords and page text, with a snippet) instead of filtering
// titles; each app's "?" button lands here at its page (Bus.openHelpAt);
// Esc clears the search box first, then closes (AppWindow's Esc).
import Quickshell
import Quickshell.Io
import QtQuick
import "./appkit"
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Help")
    iconName: "nyxus-help"
    subtitleText: win.pageTitle.length ? win.pageTitle : qsTr("The book")
    open: Bus.helpOpen
    onDismissed: Bus.helpOpen = false
    implicitWidth: 1020
    implicitHeight: 720
    minimumSize: Qt.size(720, 480)

    property var categories: []
    property var topics: []
    property string query: ""
    property string slug: ""
    property string pageTitle: ""
    property string body: ""
    property var hits: []
    readonly property bool searchOn: win.query.trim().length > 0

    // ── Phase 10: a book you can move around in like any help viewer ─────
    // history (Alt+Left / Alt+Right, the mouse's back/forward buttons, the toolbar arrows), the topic list
    // from the keyboard (Up/Down, Enter in the search box opens the first hit), the page selectable and
    // copyable with its own right-click menu, text size (Ctrl+= / Ctrl+- / Ctrl+0), the previous and next
    // topic at the foot of the page, and "Open <app>" on a page that is about an app.
    property var hist: []
    property int histAt: -1
    property real zoom: 1.0
    readonly property bool canBack: win.histAt > 0
    readonly property bool canFwd: win.histAt >= 0 && win.histAt < win.hist.length - 1
    function go(s) {                       // a topic chosen by the person: recorded in the history
        if (!s || s === win.slug) { if (s) win.openSlug(s); return; }
        var h = win.hist.slice(0, win.histAt + 1);
        h.push(s);
        win.hist = h.slice(-100);
        win.histAt = win.hist.length - 1;
        win.openSlug(s);
    }
    function back() { if (win.canBack) { win.histAt--; win.openSlug(win.hist[win.histAt]); } }
    function forward() { if (win.canFwd) { win.histAt++; win.openSlug(win.hist[win.histAt]); } }
    // the topics in book order (search hits while searching), for Up/Down and previous/next
    readonly property var order: win.rows.filter(function (r) { return r.kind !== "head"; }).map(function (r) { return r.slug; })
    readonly property int at: win.order.indexOf(win.slug)
    function step(d) { var i = win.at < 0 ? (d > 0 ? 0 : win.order.length - 1) : win.at + d; if (i >= 0 && i < win.order.length) win.go(win.order[i]); }
    function titleOf(s) { for (var i = 0; i < win.topics.length; i++) if (win.topics[i].slug === s) return win.topics[i].title; return s; }
    // a page about an app can open that app
    readonly property var appFor: ({
        "files-app": ["Files", function () { Bus.openFiles(); }], "media-app": ["Media", function () { Bus.openMedia(); }],
        "calendar-app": ["Calendar", function () { Bus.openCalendar(); }], "calculator-app": ["Calculator", function () { Bus.openCalculator(); }],
        "notes-app": ["Notes", function () { Bus.openNotes(); }], "reader-app": ["Reader", function () { Bus.openReader(); }],
        "clock-alarms": ["Clock", function () { Bus.openClockApp(); }], "screenshots": ["Screenshot", function () { Bus.openScreenshot(); }],
        "monitor-app": ["Monitor", function () { Bus.openSysmon(); }], "hardware-app": ["Hardware", function () { Bus.openHardware(); }],
        "brain-app": ["Brain", function () { Bus.openBrain(); }], "installing-apps": ["Store", function () { Bus.openStore(); }],
        "clipboard-app": ["Clipboard", function () { Quickshell.execDetached(["nyxus-clipboard", "app"]); }]
    })
    readonly property var pageApp: win.appFor[win.slug] || null
    function copy(s) { Quickshell.execDetached(["wl-copy", "-n", "--", String(s)]); }
    function pageMenu() {
        var rows = [];
        if (pageText.selectedText.length) rows.push({ label: qsTr("Copy"), icon: "copy", hint: "Ctrl+C", action: function () { pageText.copy(); } });
        rows.push({ label: qsTr("Copy the whole page"), icon: "clip", action: function () { win.copy(win.pageTitle + "\n\n" + pageText.getText(0, pageText.length)); } },
                  { label: qsTr("Select all"), icon: "list", hint: "Ctrl+A", action: function () { pageText.selectAll(); } },
                  { separator: true });
        if (win.canBack) rows.push({ label: qsTr("Back"), icon: "prev", hint: "Alt+Left", action: function () { win.back(); } });
        if (win.canFwd) rows.push({ label: qsTr("Forward"), icon: "next", hint: "Alt+Right", action: function () { win.forward(); } });
        if (win.pageApp) rows.push({ label: qsTr("Open %1").arg(win.pageApp[0]), icon: "apps", action: function () { win.pageApp[1](); } });
        rows.push({ label: qsTr("Bigger text"), icon: "plus", hint: "Ctrl+=", action: function () { win.zoom = Math.min(1.8, win.zoom + 0.1); } },
                  { label: qsTr("Smaller text"), icon: "minus", hint: "Ctrl+-", action: function () { win.zoom = Math.max(0.8, win.zoom - 0.1); } });
        Menu.openAtPointer(rows, null, win.pageTitle || qsTr("Help"), 0, 0);
    }
    function onKey(ev) {
        var k = ev.key, ctrl = ev.modifiers & Qt.ControlModifier, alt = ev.modifiers & Qt.AltModifier;
        if ((alt && k === Qt.Key_Left) || k === Qt.Key_Back) { win.back(); return true; }
        if ((alt && k === Qt.Key_Right) || k === Qt.Key_Forward) { win.forward(); return true; }
        if ((ctrl && k === Qt.Key_F) || k === Qt.Key_Slash) { qField.inputItem.forceActiveFocus(); qField.inputItem.selectAll(); return true; }
        if (ctrl && (k === Qt.Key_Equal || k === Qt.Key_Plus)) { win.zoom = Math.min(1.8, win.zoom + 0.1); return true; }
        if (ctrl && k === Qt.Key_Minus) { win.zoom = Math.max(0.8, win.zoom - 0.1); return true; }
        if (ctrl && k === Qt.Key_0) { win.zoom = 1.0; return true; }
        if (ctrl && k === Qt.Key_C) { if (pageText.selectedText.length) pageText.copy(); else win.copy(pageText.getText(0, pageText.length)); return true; }
        if (ctrl && k === Qt.Key_A) { pageText.selectAll(); return true; }
        if (k === Qt.Key_Up) { win.step(-1); return true; }
        if (k === Qt.Key_Down) { win.step(1); return true; }
        if (k === Qt.Key_PageDown || k === Qt.Key_Space) { pageFlick.contentY = Math.min(Math.max(0, pageFlick.contentHeight - pageFlick.height), pageFlick.contentY + pageFlick.height * 0.9); return true; }
        if (k === Qt.Key_PageUp) { pageFlick.contentY = Math.max(0, pageFlick.contentY - pageFlick.height * 0.9); return true; }
        if (k === Qt.Key_Home) { pageFlick.contentY = 0; return true; }
        if (k === Qt.Key_End) { pageFlick.contentY = Math.max(0, pageFlick.contentHeight - pageFlick.height); return true; }
        if (k === Qt.Key_Menu || (k === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) { win.pageMenu(); return true; }
        return false;
    }

    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color magma: Theme.paintLayers.magma[5]
    // What the sidebar draws: category headers + topics, or search hits.
    readonly property var rows: {
        var out = [];
        if (win.searchOn) {
            for (var h = 0; h < win.hits.length; h++)
                out.push({ kind: "hit", slug: win.hits[h].slug, title: win.hits[h].title,
                           snippet: win.hits[h].snippet || "", category: win.hits[h].category });
            return out;
        }
        var last = "";
        for (var i = 0; i < win.topics.length; i++) {
            var t = win.topics[i];
            if (t.category !== last) {
                out.push({ kind: "head", slug: "", title: t.category, snippet: "", category: t.category });
                last = t.category;
            }
            out.push({ kind: "topic", slug: t.slug, title: t.title, snippet: "", category: t.category });
        }
        return out;
    }

    function io() { return Quickshell.shellPath("help-io.py"); }   // the running tree, wherever it is installed
    function refresh() {
        listProc.running = false;
        listProc.running = true;
    }
    function openSlug(s) {
        win.slug = s;
        pageProc.command = ["python3", win.io(), "page", s];
        pageProc.running = false;
        pageProc.running = true;
    }

    // An app's "?" button: Bus.helpTopic carries the page to open at.
    function goTopic(s) {
        if (!s || !s.length) return;
        win.query = "";
        qField.text = "";
        win.slug = s;
        if (win.topics.length) win.go(s);
        else win.refresh();               // the list handler opens win.slug
    }
    function takeTopic() {
        if (Bus.helpTopic.length) {
            var t = Bus.helpTopic;
            Bus.helpTopic = "";
            win.goTopic(t);
        }
    }
    Connections {
        target: Bus
        function onHelpTopicChanged() { if (win.open) win.takeTopic(); }
    }
    Timer {
        id: searchDebounce
        interval: 180
        onTriggered: win.runSearch()
    }
    function runSearch() {
        searchProc.running = false;
        var q = win.query.trim();
        if (!q.length) { win.hits = []; return; }
        searchProc.command = ["python3", win.io(), "search", q];
        searchProc.running = true;
    }
    onQueryChanged: searchDebounce.restart()

    onOpenChanged: if (open) { win.refresh(); win.takeTopic(); }

    IpcHandler {
        target: "help"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.helpOpen = true; win.refresh(); return "help"; }
        function at(slug: string): string {
            Bus.helpOpen = true;
            win.refresh();
            if (slug && slug.length) win.go(slug);
            return slug || "help";
        }
        function dismiss(): string { Bus.helpOpen = false; return "hidden"; }
    }

    Process {
        id: listProc
        running: false
        command: ["python3", win.io(), "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.categories = j.categories || [];
                    win.topics = j.topics || [];
                    if (win.slug.length > 0 && win.topics.length)
                        win.openSlug(win.slug);          // reload the page we are on / asked for
                    else if (win.topics.length)
                        win.go(win.topics[0].slug);
                } catch (e) { }
            }
        }
    }
    Process {
        id: searchProc
        running: false
        command: ["python3", win.io(), "search", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    // ignore an answer to a question that has since changed
                    if (j.query === win.query.trim()) win.hits = j.hits || [];
                } catch (e) { }
            }
        }
    }
    Process {
        id: pageProc
        running: false
        command: ["python3", win.io(), "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.pageTitle = j.title || "";
                    win.body = j.body || "";
                    pageFlick.contentY = 0;
                } catch (e) { }
            }
        }
    }

    readonly property string pageCat: {
        for (var i = 0; i < win.topics.length; i++)
            if (win.topics[i].slug === win.slug) return win.topics[i].category || "";
        return "";
    }

    Item {
        id: keyHost
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev); }
        // the mouse's own back / forward buttons, anywhere in the window
        TapHandler { acceptedButtons: Qt.BackButton | Qt.ForwardButton; onTapped: function (ep) { if (ep.button === Qt.BackButton) win.back(); else win.forward(); } }
    RowLayout {
        anchors.fill: parent
        spacing: Theme.s5

        ColumnLayout {
            Layout.preferredWidth: 280
            Layout.maximumWidth: 280
            Layout.fillHeight: true
            spacing: Theme.s3
            SetField {
                FieldMenu { target: parent.inputItem }
                id: qField
                placeholder: qsTr("Search the whole book")
                onEdited: function (t) { win.query = t; }
                onAccepted: { if (win.hits.length) { win.go(win.hits[0].slug); keyHost.forceActiveFocus(); } }
                inputItem.Keys.onDownPressed: function (e) { keyHost.forceActiveFocus(); win.step(1); e.accepted = true; }
                inputItem.Keys.onEscapePressed: function (e) {
                    if (qField.text.length) { qField.text = ""; win.query = ""; e.accepted = true; }
                    else e.accepted = false;     // empty: let Esc close the window
                }
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Flickable {
                    id: topFlick
                    anchors.fill: parent
                    anchors.rightMargin: Theme.s4
                    clip: true
                    contentWidth: width
                    contentHeight: topCol.height
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: topCol
                        width: parent.width
                        spacing: 0
                        Repeater {
                            model: win.rows
                            delegate: Loader {
                                id: rowItem
                                required property var modelData
                                width: topCol.width
                                sourceComponent: modelData.kind === "head" ? headC
                                               : modelData.kind === "hit" ? hitC : topicC
                                Component {
                                    id: headC
                                    AppNav { cap: rowItem.modelData.title }
                                }
                                Component {
                                    id: topicC
                                    AppNav {
                                        icon: "book"
                                        label: rowItem.modelData.title
                                        current: rowItem.modelData.slug === win.slug
                                        onTapped: { win.go(rowItem.modelData.slug); keyHost.forceActiveFocus(); }
                                    }
                                }
                                Component {
                                    id: hitC
                                    AppRow {
                                        icon: "search"
                                        title: rowItem.modelData.title
                                        sub: rowItem.modelData.snippet
                                        selected: rowItem.modelData.slug === win.slug
                                        onTapped: win.go(rowItem.modelData.slug)
                                    }
                                }
                            }
                        }
                    }
                }
                ScrollRail {
                    flick: topFlick
                    anchors.right: parent.right
                    anchors.top: parent.top; anchors.bottom: parent.bottom
                }
                SetEmpty {
                    visible: win.searchOn && win.hits.length === 0
                    anchors.fill: parent
                    icon: "search"
                    title: qsTr("Nothing in the book matches")
                    text: qsTr("Try fewer words, or the name of the app.")
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4
            AppBar {
                Layout.fillWidth: true
                SetButton { small: true; ghost: true; icon: "prev"; enabled: win.canBack; onClicked: win.back() }
                SetButton { small: true; ghost: true; icon: "next"; enabled: win.canFwd; onClicked: win.forward() }
                AppDiv {}
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideRight
                        text: win.pageTitle; color: Theme.text
                        font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
                    }
                    Text {
                        renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideRight
                        text: (win.pageCat.length ? win.pageCat : qsTr("Help")) + (win.at >= 0 ? qsTr("  ·  topic %1 of %2").arg(win.at + 1).arg(win.order.length) : "")
                        color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                    }
                }
                trailing: [
                    SetButton { visible: win.pageApp !== null; small: true; icon: "apps"; text: win.pageApp ? qsTr("Open %1").arg(win.pageApp[0]) : ""; onClicked: win.pageApp[1]() },
                    SetButton { small: true; ghost: true; icon: "minus"; onClicked: win.zoom = Math.max(0.8, win.zoom - 0.1) },
                    SetButton { small: true; ghost: true; icon: "plus"; onClicked: win.zoom = Math.min(1.8, win.zoom + 0.1) },
                    SetButton { small: true; ghost: true; icon: "copy"; onClicked: win.copy(win.pageTitle + "\n\n" + pageText.getText(0, pageText.length)) }
                ]
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Flickable {
                    id: pageFlick
                    anchors.fill: parent
                    anchors.rightMargin: Theme.s4
                    clip: true
                    contentWidth: width
                    contentHeight: pageCol.height
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: pageCol
                        width: parent.width
                        spacing: Theme.s6
                        // selectable, copyable, its own right-click menu (Phase 10; it was a plain Text)
                        TextEdit {
                            id: pageText
                            width: parent.width
                            readOnly: true
                            selectByMouse: true
                            persistentSelection: true
                            text: win.body
                            color: FaceKit.text
                            selectionColor: Theme.soften(Theme.accent, 0.40)
                            selectedTextColor: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: Math.round(Theme.instTBody * win.zoom)
                            font.hintingPreference: Theme.textHint
                            renderType: Theme.textRender
                            wrapMode: TextEdit.WordWrap
                            textFormat: TextEdit.MarkdownText
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.pageMenu() }
                        }
                        // previous / next topic
                        RowLayout {
                            width: parent.width
                            visible: win.order.length > 1
                            SetButton {
                                visible: win.at > 0
                                ghost: true; small: true; icon: "prev"
                                text: win.at > 0 ? win.titleOf(win.order[win.at - 1]) : ""
                                onClicked: win.step(-1)
                            }
                            Item { Layout.fillWidth: true }
                            SetButton {
                                visible: win.at >= 0 && win.at < win.order.length - 1
                                ghost: true; small: true; icon: "next"
                                text: win.at >= 0 && win.at < win.order.length - 1 ? win.titleOf(win.order[win.at + 1]) : ""
                                onClicked: win.step(1)
                            }
                        }
                    }
                }
                ScrollRail {
                    flick: pageFlick
                    anchors.right: parent.right
                    anchors.top: parent.top; anchors.bottom: parent.bottom
                }
            }
        }
    }
    }
}
