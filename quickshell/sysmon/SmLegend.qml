pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// A legend row for a chart: swatch · label · live value.
RowLayout {
    id: lg
    required property var win
    property string label: ""
    property string value: ""
    property color swatch: win.cTeal
    // T-0218: which line of the graph it names, 0 the reading (solid), 1 dotted, 2 and 3 sparser; below 0 the name
    // belongs to a share of a bar (SmSign draws it)
    property int line: -1
    // T-0218: short of room it is the sign and the name, and the figure is left to the card; `whole` is its width with it
    property bool brief: false
    readonly property real whole: sign.implicitWidth + lg.spacing + word.implicitWidth + (lg.value.length > 0 ? lg.spacing + fig.implicitWidth : 0)
    spacing: Theme.s2
    SmSign { id: sign; Layout.alignment: Qt.AlignVCenter; line: lg.line; swatch: lg.swatch }
    Text {
        id: word
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        text: lg.label
        color: FaceKit.instMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
    }
    Text {
        id: fig
        renderType: Theme.textCrisp
        visible: lg.value.length > 0 && !lg.brief
        textFormat: Text.PlainText
        text: lg.value
        color: Theme.swaText
        font.family: Theme.swaNum
        font.pixelSize: Theme.tCaption
        font.features: ({ "tnum": 1 })
    }
}
