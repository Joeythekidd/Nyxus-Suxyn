import QtQuick

// SetNum — TABULAR numerals for the instrument family (v2, 2026-11-25).
// Orbitron has no `tnum` feature (aalt, salt, smcp, ss01-03 only; digit
// advances 391-834), so a live number would jitter as digits change. SetNum
// lays each digit in a fixed cell of 0.8 em and `: . ,` in 0.34 em cells; any
// other character (unit letters, %, space, minus) keeps its natural width.
//   text      the string to show        size    pixel size (Theme.instT*)
//   weight    Font.DemiBold (600) default; Font.Bold (700) for readouts
//   family    FaceKit.fTech             color   text colour
//   Orbitron draws its zero with a slash; the mockup's numerals are clean ovals,
//   so with Orbitron the digit 0 is drawn with the font's own letter O (same
//   rounded rectangle, no slash), still in a fixed digit cell.
//   lineHeight  px; default = size (the 48/32 hero rows are 1:1; 20 -> 24)
Item {
    id: nm
    property string text: ""
    property real size: Theme.instTNum
    property int weight: Font.DemiBold
    property string family: FaceKit.fTech
    property color color: FaceKit.text
    property real lineHeight: size
    property real letterSpacing: 0

    readonly property bool _ui: nm.family === Theme.fUi      // the UI sans has narrower figures than Orbitron
    readonly property real cellW: Theme.px(size * (nm._ui ? 0.64 : 0.8))
    readonly property real sepW: Theme.px(size * 0.34)
    readonly property bool _plainZero: String(family).toLowerCase().indexOf("orbitron") >= 0
    readonly property var _chars: String(text).split("")

    implicitWidth: row.implicitWidth
    implicitHeight: Math.ceil(lineHeight)

    Row {
        id: row
        Repeater {
            model: nm._chars
            delegate: Item {
                id: cell
                required property string modelData
                readonly property bool isDigit: modelData >= "0" && modelData <= "9"
                readonly property bool isSep: modelData === ":" || modelData === "." || modelData === ","
                width: isDigit ? nm.cellW : isSep ? nm.sepW : glyph.implicitWidth
                height: nm.implicitHeight
                Text {
                    renderType: Theme.textCrisp
                    id: glyph
                    anchors.horizontalCenter: cell.isDigit || cell.isSep ? parent.horizontalCenter : undefined
                    anchors.verticalCenter: parent.verticalCenter
                    text: (cell.modelData === "0" && nm._plainZero) ? "O" : cell.modelData
                    font.family: nm.family
                    font.pixelSize: nm.size
                    font.weight: nm.weight
                    font.letterSpacing: nm.letterSpacing
                    color: nm.color
                }
            }
        }
    }
}
