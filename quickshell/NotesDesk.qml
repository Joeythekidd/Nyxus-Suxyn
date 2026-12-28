pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "NotesModel.js" as NM

// NotesDesk (T-0264): the rest of the notebook where a page leaves room: while no note is open under the four ways to begin
// one (side by side), and in a wide window beside the open note (one under the other): the notes that share a tag with it,
// what is due next and the notes written last, each with how it begins. A press opens the note.
//   current, tags  the open note's path and its tags (stacked)
//   notes, now   the window's       age   (mtime) -> the window's own words for how long ago
//   opened       (path, line) line -1 for a note
Item {
    id: nd
    property var notes: []
    property var now: new Date()
    property var age: null
    property bool stacked: false
    property string current: ""
    property var tags: []
    signal opened(string path, int line)
    readonly property var kin: !nd.visible || !nd.tags.length ? [] : nd.latest.filter(function (n) { return !n.locked && n.tags.some(function (t) { return nd.tags.indexOf(t) >= 0; }); })
    readonly property var latest: nd.visible ? nd.notes.filter(function (n) { return n.path !== nd.current; }).sort(function (a, b) { return b.mtime - a.mtime; }) : []
    readonly property var due: nd.visible ? NM.dueNext(nd.notes).filter(function (r) { return r.note.path !== nd.current; }) : []
    readonly property int rowH: 60
    function row(n) { return { name: String(n.title || n.name), sub: n.locked ? qsTr("Locked") : NM.plainInline(n.snip || ""), end: nd.age ? nd.age(n.mtime) : "", level: 0, path: n.path, line: -1 }; }

    component Say: Text {
        textFormat: Text.PlainText; renderType: Theme.textCrisp; elide: Text.ElideRight; maximumLineCount: 1
        font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; color: Theme.swaTextSoft
    }
    component Lines: Item {
        id: ls
        property string label: ""
        property var rows: []             // [{ name, sub, end, warm, path, line }]
        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 100
        property bool last: false
        readonly property real most: cap.height + Theme.s2 + ls.rows.length * nd.rowH
        Layout.maximumHeight: nd.stacked && !ls.last ? ls.most : -1
        implicitHeight: cap.height + Theme.s2 + nd.rowH
        readonly property int fit: Math.max(1, Math.floor((ls.height - cap.height - Theme.s2) / nd.rowH))
        AppCap { id: cap; width: parent.width; ruled: true; label: ls.label }
        Column {
            y: cap.height + Theme.s2
            width: parent.width
            Repeater {
                model: ls.rows.slice(0, ls.fit)
                Item {
                    id: ln
                    required property var modelData
                    width: ls.width; height: nd.rowH
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: ln.modelData.name
                    Accessible.onPressAction: nd.opened(ln.modelData.path, ln.modelData.line)
                    Keys.onReturnPressed: nd.opened(ln.modelData.path, ln.modelData.line)
                    HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: hov.hovered || ln.activeFocus; pressed: tap.pressed }
                    FocusRing { anchors.fill: parent; radius: Theme.r2; active: ln.activeFocus }
                    Say { id: end; anchors.right: parent.right; anchors.rightMargin: Theme.s4; y: Theme.s4 + 1; text: ln.modelData.end; color: ln.modelData.level === 2 ? Theme.swaDangerMi : ln.modelData.level === 1 ? Theme.swaTextValue : Theme.swaTextSoft }
                    Say { x: Theme.s4; y: Theme.s4; width: end.x - x - Theme.s4; text: ln.modelData.name; color: Theme.swaTextValue; font.pixelSize: Theme.tBody; font.weight: Font.Medium }
                    Say { x: Theme.s4; y: Theme.s4 + 21; width: parent.width - x - Theme.s4; text: ln.modelData.sub }
                    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: tap; onTapped: nd.opened(ln.modelData.path, ln.modelData.line) }
                }
            }
        }
    }

    GridLayout {
        anchors.fill: parent
        columns: nd.stacked ? 1 : 2
        columnSpacing: Theme.s7; rowSpacing: Theme.s5
        Lines {
            Layout.row: 0; Layout.column: 0
            visible: nd.kin.length > 0
            label: qsTr("Same tags")
            rows: nd.kin.map(function (n) { return nd.row(n); })
        }
        Lines {
            Layout.row: nd.stacked ? 2 : 0; Layout.column: 0
            last: true
            label: qsTr("Written last")
            rows: (nd.stacked ? nd.latest.filter(function (n) { return nd.kin.indexOf(n) < 0; }) : nd.latest).map(function (n) { return nd.row(n); })
        }
        Lines {
            Layout.row: nd.stacked ? 1 : 0; Layout.column: nd.stacked ? 0 : 1
            visible: nd.due.length > 0
            label: qsTr("Due next")
            rows: nd.due.map(function (r) { return { name: NM.plainInline(r.task.text), sub: String(r.note.title || r.note.name), end: NM.dueWords(r.task.due, nd.now), level: NM.dueLevel(r.task.due, nd.now), path: r.note.path, line: r.task.line }; })
        }
    }
}
