import QtQuick

// SetNum — TABULAR numerals for the instrument family (v2, 2026-11-25).
// Each digit stands in a fixed cell as wide as the face's own zero, and `: . ,`
// in a narrow one, so a live number does not jitter as digits change, also in a
// font of the user's choice that has no tabular figures. Any other character
// (unit letters, %, space, minus) keeps its natural width.
//   text      the string to show        size    pixel size (Theme.instT*)
//   weight    Font.DemiBold (600) default; Font.Bold (700) for readouts
//   family    Theme.fUi                 color   text colour
//   T-0253: the system's face, as everywhere. It was Orbitron, with a letter O
//   drawn for every 0; a 0 is a 0 now.
//   lineHeight  px; default = size (the 48/32 hero rows are 1:1; 20 -> 24)
Item {
    id: nm
    property string text: ""
    property real size: Theme.instTNum
    property int weight: Font.DemiBold
    property string family: Theme.fUi
    property color color: FaceKit.text
    property real lineHeight: size
    property real letterSpacing: 0

    readonly property real cellW: Theme.px(Math.max(size * 0.64, zero.advanceWidth))
    readonly property real sepW: Theme.px(size * 0.3)
    readonly property var _chars: String(text).split("")

    TextMetrics {
        id: zero
        text: "0"
        font.family: nm.family
        font.pixelSize: nm.size
        font.weight: nm.weight
        font.features: ({ "tnum": 1 })
    }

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
                    text: cell.modelData
                    font.family: nm.family
                    font.pixelSize: nm.size
                    font.weight: nm.weight
                    font.features: cell.isDigit ? ({ "tnum": 1 }) : ({})      // a tabular minus is as wide as a digit
                    font.letterSpacing: nm.letterSpacing
                    color: nm.color
                }
            }
        }
    }
}
