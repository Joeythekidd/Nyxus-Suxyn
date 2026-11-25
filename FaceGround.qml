// Nyxus Suxyn — the ground of a themed widget card, glass-aware (widgets-merge,
// 2026-11-22). With FaceKit.glass (default) the card's ground IS the signature
// layered glass drawn by Widgets.qml, so this draws nothing and the face art
// sits on the plum depth. With glass off it is the old FaceSlab, unchanged.
// Same `r` / `cut` interface as FaceSlab.
import QtQuick

Item {
    id: ground
    property real r: 8
    property real cut: 0
    anchors.fill: parent
    Loader {
        anchors.fill: parent
        active: !FaceKit.glass
        sourceComponent: FaceSlab { r: ground.r; cut: ground.cut }
    }
}
