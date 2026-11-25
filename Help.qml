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

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Item {
            Layout.preferredWidth: 280
            Layout.maximumWidth: 280
            Layout.fillHeight: true
            ColumnLayout {
                anchors.fill: parent
                anchors.rightMargin: Theme.s4
                spacing: Theme.s3
                Row {
                    spacing: Theme.s3
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7; height: 7; radius: 3.5
                        color: win.magma
                    }
                    Text {
                        text: qsTr("HELP")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        font.weight: Theme.wStrong
                        font.letterSpacing: Theme.trackMicro
                    }
                }
                Text {
                    text: qsTr("Book")
                    color: Theme.text
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tDisplay
                    font.weight: Font.DemiBold
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    radius: Theme.r1
                    color: Theme.soften(Theme.void_, 0.62)
                    border.width: 1
                    border.color: Theme.soften(win.iceHair, 0.45)
                    TextInput {
                        id: qField
                        anchors.fill: parent
                        anchors.margins: 8
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        clip: true
                        onTextChanged: win.query = text
                        Keys.onEscapePressed: function (e) {
                            if (text.length) { text = ""; e.accepted = true; }
                            else e.accepted = false;     // empty: let Esc close the window
                        }
                    }
                    Text {
                        anchors.fill: qField
                        visible: qField.text.length === 0 && !qField.activeFocus
                        text: qsTr("Search the whole book")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        enabled: false
                    }
                }
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: topCol.height
                    Column {
                        id: topCol
                        width: parent.width
                        spacing: 2
                        Repeater {
                            model: win.rows
                            delegate: Item {
                                id: rowItem
                                required property var modelData
                                readonly property bool isHead: modelData.kind === "head"
                                readonly property bool isHit: modelData.kind === "hit"
                                width: topCol.width
                                height: isHead ? 30 : (isHit ? 62 : 36)
                                readonly property bool current: !isHead && modelData.slug === win.slug
                                Rectangle {
                                    visible: rowItem.current
                                    anchors.fill: parent
                                    radius: Theme.r1
                                    color: Theme.elevated
                                    border.width: 1
                                    border.color: Theme.soften(win.iceHair, 0.85)
                                }
                                Text {
                                    visible: rowItem.isHead
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.s4
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 4
                                    text: String(rowItem.modelData.title).toUpperCase()
                                    color: Theme.textDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    font.weight: Theme.wStrong
                                    font.letterSpacing: Theme.trackMicro
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: !rowItem.isHead && !rowItem.isHit
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.s4
                                    anchors.right: parent.right
                                    anchors.rightMargin: Theme.s3
                                    text: rowItem.modelData.title
                                    color: rowItem.current ? Theme.text : Theme.textMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tHead
                                    elide: Text.ElideRight
                                }
                                Column {
                                    visible: rowItem.isHit
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.s4
                                    anchors.right: parent.right
                                    anchors.rightMargin: Theme.s3
                                    spacing: 2
                                    Text {
                                        width: parent.width
                                        text: rowItem.modelData.title
                                        color: rowItem.current ? Theme.text : Theme.textMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tHead
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        width: parent.width
                                        text: rowItem.modelData.snippet
                                        color: Theme.textDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                }
                                HoverHandler { enabled: !rowItem.isHead; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    enabled: !rowItem.isHead
                                    onTapped: win.openSlug(rowItem.modelData.slug)
                                }
                            }
                        }
                    }
                }
                Text {
                    visible: win.searchOn && win.hits.length === 0
                    Layout.fillWidth: true
                    text: qsTr("Nothing in the book matches that.")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                }
            }
        }
        Rectangle {
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            color: Theme.soften(win.iceHair, 0.45)
        }
        Flickable {
            id: pageFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: pageCol.height
            Column {
                id: pageCol
                width: parent.width
                padding: Theme.s6
                spacing: Theme.s4
                Text {
                    width: parent.width - Theme.s6 * 2
                    x: Theme.s6
                    text: win.pageTitle
                    color: Theme.text
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tTitle
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                }
                Text {
                    width: parent.width - Theme.s6 * 2
                    x: Theme.s6
                    text: win.body
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    wrapMode: Text.WordWrap
                    textFormat: Text.MarkdownText
                }
            }
        }
    }
}
