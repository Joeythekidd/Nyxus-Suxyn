// MbButton.qml - BLACK FROM THE GLASS kit (sw-shell-1211): a button. Secondary = a black pool that deepens and
// spreads on hover; primary = THE one solid-white object with black text. Press = a 1 px inset settle; focus = a
// 1.5 px white ring; disabled = lower white, never grey. Every ease is Theme.mbHoverMs (0 under Reduce motion).
import QtQuick

Item {
    id: b
    property string text: ""
    property bool primary: false
    property bool enabled2: true
    property bool focused: false
    property real px: 11
    property real pad: 12
    readonly property bool hovered: ma.containsMouse
    readonly property bool pressed: ma.pressed
    signal clicked()
    implicitWidth: Math.ceil(lbl.implicitWidth) + 2 * b.pad
    implicitHeight: 28
    opacity: b.enabled2 ? 1 : 0.45
    Behavior on opacity { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs } }
    MbPool { visible: !b.primary; anchors.fill: parent; kind: "soft"; radius: 8; hover: b.hovered || b.pressed; focused: b.focused; strength: b.pressed ? 1 : 0.9
        feather: Theme.mbRow }
    Rectangle { id: solid; visible: b.primary; anchors.fill: parent; radius: 8; antialiasing: true
        color: b.pressed ? Theme.mbT2 : b.hovered ? Theme.mbT1 : Theme.mbW
        Behavior on color { enabled: Theme.mbHoverMs > 0; ColorAnimation { duration: Theme.mbHoverMs } } }
    Rectangle { visible: b.primary && b.focused; anchors.fill: parent; anchors.margins: -4.5; radius: 12.5; color: "transparent"; border.width: 1.5; border.color: Theme.mbW }
    MbT { id: lbl; anchors.centerIn: parent; anchors.verticalCenterOffset: b.pressed ? 1 : 0; text: b.text; px: b.px; tone: b.primary ? 0 : 0
        color: b.primary ? Theme.mbK0 : Theme.mbW; font.weight: Font.Medium; elide: Text.ElideRight; width: Math.min(implicitWidth, b.width - 2 * b.pad) }
    MouseArea { id: ma; anchors.fill: parent; enabled: b.enabled2; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton
        onClicked: b.clicked() }
}
