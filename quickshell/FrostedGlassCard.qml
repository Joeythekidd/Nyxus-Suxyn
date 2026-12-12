pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

Item {
    id: root

    property bool lit: false
    // PERF 2026-11-19 · hidden-window gate. An Item's `visible` stays true
    // inside a window that is closed (unmapped), so an animation keyed on
    // `visible` alone kept ticking for a surface nobody could see. True only
    // while this item AND its window are actually on screen.
    readonly property bool _shown: root.visible && root.Window.window !== null
                                   && root.Window.window.visible
    property bool chase: false
    property bool amber: false
    property color accent: root.amber ? CardsTheme.neonAmber
                         : (root.chase ? CardsTheme.neonMagenta : CardsTheme.neonCyan)
    default property alias content: inner.data

    property color rim: CardsTheme.neonCyan

    SequentialAnimation on rim {
        running: !Prefs.reducedMotion && Bus.cardsOpen
        loops: Animation.Infinite
        ColorAnimation { to: CardsTheme.neonCyan; duration: 1800 }
        ColorAnimation { to: CardsTheme.neonMagenta; duration: 1800 }
        ColorAnimation { to: CardsTheme.neonCyan; duration: 1400 }
    }

    transform: Translate {
        y: root.lit ? -5 : 0
        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    }
    scale: root.lit ? 1.022 : 1.0
    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

    Rectangle {
        id: glowSrc
        anchors.fill: parent
        radius: CardsTheme.radius
        color: "transparent"
        border.width: 3
        border.color: root.lit ? root.rim : root.accent
        visible: false
    }

    MultiEffect {
        anchors.fill: parent
        anchors.margins: -12
        source: glowSrc
        autoPaddingEnabled: false
        paddingRect: Qt.rect(12, 12, 12, 12)
        blurEnabled: true
        blurMax: 28
        blur: root.lit ? 1.0 : 0.55
        brightness: root.lit ? 0.72 : 0.22
        colorization: 1.0
        colorizationColor: root.lit ? root.rim : root.accent
        opacity: root.lit ? 0.95 : 0.28
        z: -1
        Behavior on opacity { NumberAnimation { duration: 180 } }
        Behavior on blur { NumberAnimation { duration: 180 } }
    }

    Rectangle {
        id: glass
        anchors.fill: parent
        radius: CardsTheme.radius
        color: Qt.rgba(0.05, 0.07, 0.10, 0.82)
        border.width: CardsTheme.borderW
        border.color: root.lit ? root.rim : Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.35)
        Behavior on border.color { ColorAnimation { duration: 180 } }
    }

    Rectangle {
        anchors.fill: parent
        radius: CardsTheme.radius
        color: "transparent"
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, root.lit ? 0.12 : 0.06) }
            GradientStop { position: 0.42; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.28) }
        }
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, CardsTheme.radius - 1)
        color: "transparent"
        border.width: 2
        border.color: Qt.rgba(root.rim.r, root.rim.g, root.rim.b, root.lit ? 0.65 : 0.14)
        Behavior on border.color { ColorAnimation { duration: 180 } }
    }

    Rectangle {
        anchors.fill: parent
        radius: CardsTheme.radius
        visible: root.lit
        opacity: 0.10
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: CardsTheme.neonCyan }
            GradientStop { position: 0.5; color: "transparent" }
            GradientStop { position: 1.0; color: CardsTheme.neonMagenta }
        }
        SequentialAnimation on opacity {
            running: !Prefs.reducedMotion && root.lit && root._shown
            loops: Animation.Infinite
            NumberAnimation { from: 0.06; to: 0.16; duration: 900 }
            NumberAnimation { from: 0.16; to: 0.06; duration: 900 }
        }
    }

    Item {
        id: inner
        anchors.fill: parent
        anchors.margins: 10
        clip: true
    }
}
