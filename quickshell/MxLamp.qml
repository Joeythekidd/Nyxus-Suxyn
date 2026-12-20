// MxLamp.qml - THEME MASTER kit: a status lamp / legend dot. The ONE light as a point: a 5 px core, a faint ring and
// a small glow. `hot` = ember (something measured runs hot). `quiet` 1 / 2 = a second / third series: the same light,
// smaller and dimmer, no glow (2 = a ring of it). Static. No layer, no shader.
import QtQuick

Item {
    id: lp
    property bool hot: false
    property int quiet: 0
    property real strength: 1
    readonly property color tone: lp.hot ? Theme.mxEmber : Theme.mxL
    width: 9; height: 9
    MxGlow { visible: lp.quiet === 0; x: -4; y: -4; width: 17; height: 17; tone: lp.tone; strength: 0.62 * lp.strength }
    Rectangle { visible: lp.quiet === 0; anchors.fill: parent; radius: width / 2; antialiasing: true; color: Theme.mxA(lp.tone, 0.18) }
    Rectangle { visible: lp.quiet === 0; anchors.centerIn: parent; width: 5; height: 5; radius: 2.5; antialiasing: true
        color: lp.hot ? Qt.lighter(lp.tone, 1.5) : Theme.mxLcore }
    Rectangle { visible: lp.quiet === 1; anchors.centerIn: parent; width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.mxA(lp.tone, 0.62) }
    Rectangle { visible: lp.quiet >= 2; anchors.centerIn: parent; width: 5; height: 5; radius: 2.5; antialiasing: true; color: "transparent"
        border.width: 1; border.color: Theme.mxA(lp.tone, 0.62) }
}
