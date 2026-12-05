import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell.Wayland
import Quickshell.Hyprland


Item {
    Accessible.role: Accessible.Button
    Accessible.name: chip.label
    Accessible.focusable: true
    Accessible.onPressAction: chip.tapped()
    id: chip
    required property var root
    property string glyph: ""
    property string label: ""
    property bool on: false
    property bool danger: false
    property bool floatName: false
    property int gemPx: 52
    signal tapped()

    implicitWidth: chip.label.length ? Math.max(chip.gemPx + 8, 56) : chip.gemPx
    implicitHeight: chip.label.length ? chip.gemPx + 22 : chip.gemPx
    Layout.fillWidth: true
    Layout.minimumWidth: chip.gemPx
    Layout.minimumHeight: implicitHeight

    readonly property bool hot: chipHov.hovered || chip.on
    readonly property color seam: chip.danger && chipHov.hovered
                                  ? root.magmaInteractive
                                  : (chip.hot ? Theme.plumGlow : root.iceHairline)
    property real lookX: 0
    property real lookY: 0
    HoverHandler {
        id: chipHov
        cursorShape: Qt.PointingHandCursor
        onHoveredChanged: {
            if (!chip.floatName || chip.label.length === 0)
                return;
            if (hovered)
                root.holdCaption(chip.label, cab, "chip:" + chip.label);
            else
                root.releaseCaption("chip:" + chip.label);
        }
    }
    TapHandler { onTapped: chip.tapped() }
    Behavior on lookX { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutQuint } }
    Behavior on lookY { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutQuint } }

    Item {
        id: cab
        // hover grows sharp: the gem's real size in whole pixels, about its centre
        property real hv: chipHov.hovered ? 1.06 : 1.0
        Behavior on hv {
            NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
        }
        width: Theme.grow(chip.gemPx, hv)
        height: Theme.grow(chip.gemPx, hv)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: -Math.floor((height - chip.gemPx) / 2)

        HoverHandler {
            onPointChanged: {
                if (!hovered || cab.width < 1)
                    return;
                chip.lookX = (point.position.x / cab.width) * 2 - 1;
                chip.lookY = (point.position.y / cab.height) * 2 - 1;
            }
            onHoveredChanged: {
                if (!hovered) {
                    chip.lookX = 0;
                    chip.lookY = 0;
                }
            }
        }
        CrystalGem {
            anchors.fill: parent
            hot: chipHov.hovered
            on: chip.on
            danger: chip.danger && chipHov.hovered
            tint: chip.seam
            lookX: chip.lookX
            lookY: chip.lookY
        }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            text: chip.glyph
            font.family: Theme.fIcon
            font.pixelSize: Theme.tLabel
            color: chip.danger && chipHov.hovered ? root.magmaInteractive
                 : (chip.hot ? Theme.text : Theme.textMuted)
        }
    }
    Text {
        renderType: Theme.textCrisp
        visible: chip.label.length > 0 && !chip.floatName
        anchors.top: cab.bottom
        anchors.topMargin: 4
        anchors.left: parent.left
        anchors.right: parent.right
        text: chip.label
        color: chip.hot ? Theme.text : Theme.textMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tMicro
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        clip: true
    }
}
