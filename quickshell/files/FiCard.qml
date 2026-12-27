pragma ComponentBehavior: Bound
import ".."
import QtQuick

// FiCard (T-0218): one card of a Files pane: the Control Board's frame (BoardFrame), so its name stands in a thin wine line
// with a short reading at the line's far end, and NOTHING lies behind it: the window's one glass stands in every card.
//   the columns   the cards of a row stand on the pane's columns: `cols` of them, this card from `col`, `span` wide. The stage
//                 above the list and the cards under it use the same ones, so their edges run through the whole pane.
//   the body      what is put in it stands from `bodyY` down and `pad` in from the sides.
//   the note      is told whole or in fewer words, never cut: where the line has no room for `note`, the first of `shorter`
//                 that fits is told, and nothing when none does (the name comes first: BoardFrame).
// Black from the glass only: what is made of it (FiStage, FiHere) does not exist in the other looks.
Item {
    id: fc
    property string title: ""
    property string note: ""
    property var shorter: []
    readonly property string told: {
        const says = [fc.note].concat(fc.shorter);
        for (let i = 0; noteM.height > 0 && i < says.length; i++)          // `height`: measured again when the text size changes
            if (frame.fits(says[i].length ? Math.ceil(noteM.advanceWidth(says[i])) + 1 : 0)) return says[i];
        return "";
    }
    FontMetrics { id: noteM; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }
    property color noteColor: FaceKit.instMuted
    property int level: 0                       // 1 warm, 2 wrong: the line takes the state's colour
    property bool lit: false
    property int cols: 1
    property int col: 0
    property int span: 1
    default property alias body: inner.data
    readonly property int pad: Theme.s5
    readonly property int bodyY: frame.inset + Theme.s3
    readonly property int bodyH: inner.height
    readonly property real _step: fc.parent ? (fc.parent.width + Theme.s4) / Math.max(1, fc.cols) : 0

    x: Math.round(fc.col * fc._step)
    width: Math.max(0, Math.round((fc.col + fc.span) * fc._step) - Theme.s4 - fc.x)
    height: fc.parent ? fc.parent.height : 0

    HoverHandler { id: hov }
    BoardFrame {
        id: frame
        anchors.fill: parent
        title: fc.title
        note: fc.told
        noteColor: fc.noteColor
        level: fc.level
        lit: hov.hovered || fc.lit
    }
    Item {
        id: inner
        x: fc.pad
        y: fc.bodyY
        width: Math.max(0, fc.width - 2 * fc.pad)
        height: Math.max(0, fc.height - fc.bodyY - fc.pad)
    }
}
