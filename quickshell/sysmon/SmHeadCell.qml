import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// Header cell of the process / services / connections tables: click to
// sort (again to reverse), right-click for the column chooser, drag the
// right edge to resize.
Item {
    id: hc
    required property var win
    property var col: ({})
    property string sortKey: ""
    property bool desc: true
    property bool resizable: true
    signal sortTapped()
    signal menuWanted()
    readonly property bool sorted: hc.sortKey === hc.col.id
    implicitHeight: 26
    RoseFace {
        plain: true; asRow: true; pressed: rfTap1.pressed; hot: hcHov.hovered
        anchors.fill: parent
        radius: Theme.r1 - 2
        color: hcHov.hovered ? Theme.soften(Theme.swaWashInk, Theme.aFaint) : "transparent"
    }
    Text {
        anchors.fill: parent
        anchors.leftMargin: 6
        anchors.rightMargin: 8
        textFormat: Text.PlainText
        text: hc.col.label + (hc.sorted ? (hc.desc ? "  ▾" : "  ▴") : "")
        color: hc.sorted ? Theme.swaText : FaceKit.instDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        font.weight: hc.sorted ? Font.DemiBold : Theme.wStrong
        horizontalAlignment: hc.col.alignRight ? Text.AlignRight : Text.AlignLeft
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        renderType: Theme.textCrisp
    }
    HoverHandler { id: hcHov; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: rfTap1; onTapped: hc.sortTapped() }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: hc.menuWanted() }
    SmToolTipLite { text: hc.col.tip || ""; shown: hcHov.hovered && (hc.col.tip || "").length > 0 }
    Rectangle {
        visible: hc.resizable && (hc.col.w || 0) > 0
        anchors.right: parent.right
        width: 5; height: parent.height
        color: rzHov.hovered || rzDrag.active ? Theme.soften(win.accentFocus, 0.6) : "transparent"
        HoverHandler { id: rzHov; cursorShape: Qt.SplitHCursor }
        DragHandler {
            id: rzDrag
            target: null
            xAxis.enabled: true; yAxis.enabled: false
            property real w0: 0
            onActiveChanged: if (active) w0 = win.colWidth(hc.col)
            onTranslationChanged: {
                var c = Object.assign({}, win.colW);
                c[hc.col.id] = Math.max(40, Math.min(360, rzDrag.w0 + translation.x));
                win.colW = c;
            }
        }
    }
}
