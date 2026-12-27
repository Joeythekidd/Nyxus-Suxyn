pragma ComponentBehavior: Bound
import QtQuick

// T-0215 THE BOARD'S RULE: the Control Board's wine line for a section that stands OPEN on the glass.
//
// A card wears the line all the way round with its name set into it (BoardFrame.qml). A section with no card round it
// (a shelf, a list under a heading) carries the same hairline after its name instead, so an open section and a framed
// card are told by one line and the eye reads one system. It draws only under the black glass; the other looks keep
// their bare captions. It is a hairline and nothing else: no light, no fill, nothing laid over the glass.
//
//   RowLayout { AppCap { label: "…" }  BoardRule { Layout.fillWidth: true } }            the line dissolves into the glass
//   RowLayout { AppCap { … }  BoardRule { Layout.fillWidth: true; fade: false }  Text { … } }   the line runs to the word
//
// AppCap { ruled: true } places one after its own label when the label is given more width than its words.
Item {
    id: rule
    property bool fade: true          // false: a word (a count, a link) stands at the far end and the line runs to it whole
    readonly property color ink: Theme.soften(Theme.wineLine, Theme.boardLineA)
    implicitHeight: Theme.lhLabel
    Loader {
        active: Theme.mxBleed && rule.width >= Theme.s7
        x: Theme.s3
        y: Math.round(rule.height / 2)
        width: Math.max(0, rule.width - Theme.s3 - (rule.fade ? 0 : Theme.s3))
        height: Theme.hair
        sourceComponent: Rectangle {
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: rule.ink }
                GradientStop { position: rule.fade ? 0.5 : 1; color: rule.ink }
                GradientStop { position: 1; color: rule.fade ? Theme.soften(Theme.wineLine, 0) : rule.ink }
            }
        }
    }
}
