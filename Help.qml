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

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/help-io.py"; }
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
        if (win.topics.length) win.openSlug(s);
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
            if (slug && slug.length) win.openSlug(slug);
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
                        win.openSlug(win.topics[0].slug);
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
                                        onTapped: win.openSlug(rowItem.modelData.slug)
                                    }
                                }
                                Component {
                                    id: hitC
                                    AppRow {
                                        icon: "search"
                                        title: rowItem.modelData.title
                                        sub: rowItem.modelData.snippet
                                        selected: rowItem.modelData.slug === win.slug
                                        onTapped: win.openSlug(rowItem.modelData.slug)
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
            AppInst {
                Layout.fillWidth: true
                label: win.pageCat.length ? win.pageCat : qsTr("Help")
                live: win.slug
                level: -1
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
                        Text {
                            width: parent.width
                            text: win.body
                            color: FaceKit.text
                            font.family: Theme.fUi
                            font.pixelSize: Theme.instTBody
                            font.hintingPreference: Theme.textHint
                            renderType: Theme.textRender
                            wrapMode: Text.WordWrap
                            textFormat: Text.MarkdownText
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
