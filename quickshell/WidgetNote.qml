pragma ComponentBehavior: Bound
import QtQuick

// The lines of the note on the Sticky widget, for both new styles: tick a to-do, click into a line and write, add a line,
// walk the note with the keyboard. It holds no text of its own: every change goes to the host, as in Classic.
Item {
    id: nt
    property var pile: null                      // the column (WidgetPile.qml)
    property var words: null                     // the words (WidgetData.qml)
    property int rows: 4                         // how many lines are shown
    property bool adds: true                     // a free line under them to write in
    property int rowH: 34
    // the style's own drawing
    property bool ruled: false                   // a line under every row
    property bool lastRule: true
    property int textX: 28
    property int textBy: 23
    property int px: 14                          // the text of a line
    readonly property int small: nt.pile ? nt.pile.px(12) : 12       // a due day, how many more
    property int box: 16
    property real boxLine: 1.2
    property int dotX: 6
    property int plusX: 2
    property int markPx: 12
    property int fold: 0                         // px the last row keeps free at its right: the turned-up corner lies there
    property bool strike: false                  // a line that is done is struck through
    property color ink: "white"                  // a line
    property color inkSoft: "white"              // the free line, a due day
    property color inkDone: "white"              // a line that is done
    property color rule: "white"
    property color boxInk: "white"
    property color boxFill: "white"
    property color boxDoneLine: "white"
    property color mark: "black"
    property color dot: "white"
    readonly property var lines: nt.words ? nt.words.lines : []
    readonly property int shown: Math.min(nt.lines.length, nt.rows)
    readonly property int free: nt.adds ? nt.shown : nt.shown < nt.rows ? nt.shown : -1             // where the free line stands, -1 none
    readonly property int extra: nt.lines.length - nt.shown
    height: (nt.rows + (nt.adds ? 1 : 0)) * nt.rowH

    component W: Text {
        textFormat: Text.PlainText; renderType: Theme.textCrisp; elide: Text.ElideRight
        font.family: Theme.fUi; font.features: ({ "tnum": 1 }); font.pixelSize: nt.px
        property int tone: 1                     // counted among the words that must be readable on the wallpaper
        y: Math.round(nt.textBy - baselineOffset)
    }
    Repeater {
        model: nt.rows + (nt.adds ? 1 : 0)
        Item {
            id: nl
            required property int index
            readonly property var m: nl.index < nt.shown ? nt.lines[nl.index] : null
            readonly property bool add: nl.index === nt.free
            readonly property bool head: !!nl.m && nl.m.head === true
            readonly property bool task: !!nl.m && nl.m.task === true && !nl.head
            readonly property bool done: !!nl.m && nl.m.done === true
            readonly property bool edited: !!nl.m && nl.m.idx === nt.editIdx
            readonly property int by: nl.index === nt.rows - (nt.adds ? 0 : 1) ? nt.fold : 0
            y: nl.index * nt.rowH; width: nt.width; height: nt.rowH
            Rectangle { visible: nt.ruled && nl.index < nt.rows - (nt.lastRule ? 0 : 1); y: parent.height - 1; width: parent.width; height: 1; color: nt.rule }
            Rectangle {
                visible: nl.task; anchors.verticalCenter: parent.verticalCenter; width: nt.box; height: nt.box; radius: 4
                color: nl.done ? nt.boxFill : "transparent"; border.width: nt.boxLine; border.color: nl.done ? nt.boxDoneLine : nt.boxInk
                NyxIcon { visible: nl.done; anchors.centerIn: parent; name: "check"; size: nt.markPx; color: nt.mark }
            }
            Rectangle { visible: !!nl.m && !nl.task && !nl.head; x: nt.dotX; anchors.verticalCenter: parent.verticalCenter; width: 4; height: 4; radius: 2; color: nt.dot }
            NyxIcon { visible: nl.add; x: nt.plusX; anchors.verticalCenter: parent.verticalCenter; name: "plus"; size: 12; color: nt.inkSoft }
            W {
                x: nl.head ? 0 : nt.textX
                width: parent.width - nl.by - x - (due.visible ? due.width + 8 : 0) - (rest.visible ? rest.width + 12 : 0)
                visible: !nl.edited && !(nl.add && addField.text !== "")
                text: nl.m ? nl.m.text : !nl.add ? "" : addField.activeFocus ? qsTr("Type, Enter.  @fri a day,  ! pins,  # heading,  - note") : nt.lines.length === 0 ? qsTr("Click to write a note") : qsTr("Add a line")
                tone: nl.add ? 2 : 1
                font.pixelSize: nl.add && addField.activeFocus ? nt.small - 1 : nt.px
                font.weight: nl.head ? Font.DemiBold : Font.Normal
                color: nl.add ? nt.inkSoft : nl.done ? nt.inkDone : nt.ink
                font.strikeout: nt.strike && nl.done
            }
            W {
                id: due
                visible: !!nl.m && !nl.edited && text !== ""
                anchors { right: parent.right; rightMargin: nl.by } font.pixelSize: nt.small; color: nt.inkSoft; tone: 2
                text: !nl.m ? "" : nl.head ? (nl.m.secTotal > 0 ? nl.m.secDone + "/" + nl.m.secTotal : "") : nl.m.due
            }
            W {
                id: rest
                visible: nl.add && nt.extra > 0
                anchors { right: parent.right; rightMargin: nl.by } font.pixelSize: nt.small; color: nt.inkSoft; tone: 2
                text: qsTr("%1 more").arg(nt.extra)
                font.underline: restHov.hovered
                HoverHandler { id: restHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: nt.pile.open("sticky") }
            }
            MouseArea {
                visible: nl.task; x: -6; width: nt.box + 12; height: parent.height; cursorShape: Qt.PointingHandCursor
                Accessible.role: Accessible.CheckBox; Accessible.name: nl.m ? nl.m.text : ""; Accessible.checked: nl.done
                onClicked: nt.pile.call("noteToggle", nl.m.idx)
            }
        }
    }

    // ── writing ── one field for the line being edited and one for the free line, both outside the rows: the minute tick
    // that refreshes the rows cannot take the caret away
    readonly property bool writing: addField.activeFocus || lineEdit.activeFocus
    onWritingChanged: if (nt.pile) nt.pile.editing = nt.writing
    Component.onDestruction: if (nt.pile && nt.writing) { nt.endEdit(true); nt.commitDraft(); nt.pile.editing = false; }     // another style: the words are kept
    property int editIdx: -1
    property string editWas: ""
    property bool addLive: false                 // until the free line has the caret, a press on it is the piece's own
    function rowAt(idx) { for (var k = 0; k < nt.shown; k++) if (nt.lines[k].idx === idx) return k; return -1; }
    function lineAt(y) { var k = Math.floor(y / nt.rowH); return k >= 0 && k < nt.shown ? nt.lines[k] : null; }
    function commitDraft() { var t = addField.text.trim(); addField.text = ""; if (t !== "") nt.pile.call("noteAdd", t); }
    function save() { nt.endEdit(true); nt.commitDraft(); nt.pile.call("noteSaveNow"); }
    function saveKey(ev) { if (ev.key === Qt.Key_S && (ev.modifiers & Qt.ControlModifier)) { nt.save(); ev.accepted = true; } }
    function startEdit(idx, x) {
        if (nt.rowAt(idx) < 0) return;
        nt.endEdit(true);
        nt.editWas = String(nt.pile.call("noteEditText", idx));
        lineEdit.text = nt.editWas;
        nt.editIdx = idx;
        lineEdit.cursorPosition = x < 0 ? lineEdit.length : lineEdit.positionAt(Math.max(0, x - lineEdit.x), lineEdit.height / 2);
        lineEdit.forceActiveFocus();
    }
    function endEdit(keep) {
        if (nt.editIdx < 0) return;
        var i = nt.editIdx, t = lineEdit.text.trim();
        nt.editIdx = -1;
        lineEdit.focus = false;
        if (keep && t !== "" && t !== nt.editWas) nt.pile.call("noteEdit", i, t);
    }
    function focusAdd() {
        nt.endEdit(true);
        if (nt.free < 0) return false;
        nt.addLive = true;
        addField.forceActiveFocus();
        return true;
    }
    // a click in the note, in this item's own px
    function clickAt(x, y) {
        var r = nt.lineAt(y);
        if (r) nt.startEdit(r.idx, x);
        else if (!nt.focusAdd()) nt.pile.open("sticky");
    }
    function step(by) {
        var k = nt.editIdx >= 0 ? nt.rowAt(nt.editIdx) : nt.shown, to = Math.max(0, k + by);
        if (to < nt.shown) nt.startEdit(nt.lines[to].idx, -1);
        else if (!nt.focusAdd()) nt.endEdit(true);
    }
    function caretWhere() { return addField.activeFocus ? "add" : lineEdit.activeFocus ? "line:" + nt.editWas : ""; }
    // field-rest-ok: no field of the shell but a line of the note: it stands on the note's own rule beside its box or its plus, and an edge round it would be a card in the paper
    component Field: TextInput {
        x: nt.textX; width: nt.width - x
        font.family: Theme.fUi; font.features: ({ "tnum": 1 }); font.pixelSize: nt.px
        renderType: Theme.textCrisp; color: nt.ink; selectByMouse: true; clip: true
        selectionColor: Theme.soften(nt.boxInk, 0.30); selectedTextColor: nt.ink
        Keys.onPressed: function (ev) { nt.saveKey(ev); }
        Keys.onTabPressed: function (ev) { nt.step(1); ev.accepted = true; }
        Keys.onBacktabPressed: function (ev) { nt.step(-1); ev.accepted = true; }
        Keys.onDownPressed: function (ev) { nt.step(1); ev.accepted = true; }
        Keys.onUpPressed: function (ev) { nt.step(-1); ev.accepted = true; }
    }
    Field {
        id: lineEdit
        readonly property int k: nt.editIdx >= 0 ? nt.rowAt(nt.editIdx) : -1
        visible: k >= 0
        y: Math.max(0, k) * nt.rowH + Math.round(nt.textBy - baselineOffset)
        onAccepted: if (!nt.focusAdd()) nt.endEdit(true)                    // Enter: kept, on to the free line
        Keys.onEscapePressed: nt.endEdit(false)
        onActiveFocusChanged: if (!activeFocus) nt.endEdit(true)
    }
    Field {
        id: addField
        visible: nt.free >= 0
        enabled: nt.addLive
        y: Math.max(0, nt.free) * nt.rowH + Math.round(nt.textBy - baselineOffset)
        width: nt.width - nt.fold - x - (nt.extra > 0 ? 64 : 0)
        onAccepted: nt.commitDraft()
        Keys.onEscapePressed: { addField.text = ""; addField.focus = false; }
        onActiveFocusChanged: if (!activeFocus) { nt.commitDraft(); nt.addLive = false; }        // words still in the line are kept, never dropped
    }
}
