pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: card

    property bool hoverable: true
    property bool hot: false
    property bool chase: false
    property bool amber: false
    property color accent: card.amber ? CardsTheme.neonAmber
                         : (card.chase ? CardsTheme.neonMagenta : CardsTheme.neonCyan)
    default property alias content: frost.content
    signal activated()

    implicitWidth: 220
    implicitHeight: 320

    readonly property bool hovered: hov.hovered
    readonly property bool lit: card.hot || (hov.hovered && card.hoverable)

    HoverHandler {
        id: hov
        enabled: card.hoverable
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        id: tap
        onTapped: card.activated()
    }

    scale: tap.pressed ? 0.985 : 1.0
    Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }

    FrostedGlassCard {
        id: frost
        anchors.fill: parent
        lit: card.lit
        chase: card.chase
        amber: card.amber
    }
}
