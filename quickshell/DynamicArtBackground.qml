pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

Item {
    id: root
    property url source: ""
    property bool pulse: false
    property bool vignette: true
    property real artOpacity: 0.13
    property real artScale: 1.0

    Image {
        id: art
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        source: root.source
        visible: false
        cache: true
    }

    MultiEffect {
        anchors.fill: parent
        source: art
        blurEnabled: true
        blurMax: 48
        blur: 0.92
        brightness: -0.12
        opacity: art.status === Image.Ready ? root.artOpacity : 0
        scale: root.artScale
        Behavior on opacity { NumberAnimation { duration: 420 } }
    }

    SequentialAnimation on artScale {
        running: !Prefs.reducedMotion && Bus.cardsOpen && root.pulse && root.source.toString().length > 0
        loops: Animation.Infinite
        NumberAnimation { to: 1.06; duration: 2400; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1.0; duration: 2400; easing.type: Easing.InOutSine }
    }

    Rectangle {
        visible: root.vignette
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.72) }
            GradientStop { position: 0.45; color: Qt.rgba(0, 0, 0, 0.28) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.82) }
        }
    }

    Rectangle {
        visible: root.vignette
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: parent.height * 0.28
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.7) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Rectangle {
        visible: root.vignette
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: parent.height * 0.32
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.78) }
        }
    }
}
