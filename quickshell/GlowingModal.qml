pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

Item {
    id: root

    property bool open: false
    property int panelWidth: 600
    property int panelHeight: 780
    property url artSource: ""
    default property alias content: body.data
    signal dismissed()

    visible: open || fade.running
    opacity: open ? 1 : 0
    z: 80
    focus: open

    Behavior on opacity {
        NumberAnimation {
            id: fade
            duration: 140
            easing.type: Easing.OutCubic
        }
    }

    function close() {
        root.dismissed();
    }

    onOpenChanged: if (root.open)
        root.forceActiveFocus()

    Keys.onEscapePressed: (event) => {
        root.close();
        event.accepted = true;
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.close()

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.7)
        }
    }

    Item {
        id: panel
        width: Math.min(root.panelWidth, Math.max(320, root.width - 32))
        height: Math.min(root.panelHeight, Math.max(420, root.height - 24))
        anchors.centerIn: parent

        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        FrostedGlassCard {
            anchors.fill: parent
            lit: true

            DynamicArtBackground {
                anchors.fill: parent
                source: root.artSource
                pulse: root.open
                artOpacity: 0.15
                vignette: false
                z: 0
            }

            Item {
                id: body
                anchors.fill: parent
                clip: true
                z: 1
            }
        }
    }
}
