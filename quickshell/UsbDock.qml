pragma ComponentBehavior: Bound
// Nyxus Suxyn — removable drives from the bar (TRK-3192).
//
// Same job as the Windows/macOS tray eject: name what you just plugged in,
// Open it, Eject it. The list is UsbWatch.devices (lsblk + udev) — USB
// sticks and SD. An iPhone only appears after it offers a filesystem
// (Trust This Computer / Files); gvfs-afc is packaged but this surface
// does not invent a phone that lsblk cannot see.
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "NyxOpen.js" as NyxOpen
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: root
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    WlrLayershell.namespace: "nyxus-usb"
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors { bottom: true; right: true }
    margins {
        bottom: Theme.chromeH - Theme.bloomPad + Theme.s5
        right: Theme.s7
    }
    implicitWidth: 300 + Theme.bloomPad * 2
    readonly property int availH:
        (screen ? screen.height : 800) - Theme.chromeH - Theme.s5
        - Theme.bloomPad * 2
    readonly property int bodyH:
        Math.min(dockCol.implicitHeight + dockCol.anchors.topMargin + dockCol.anchors.bottomMargin, root.availH)
    readonly property bool framed: Theme.mxBleed
    implicitHeight: root.bodyH + Theme.bloomPad * 2
    visible: Bus.usbDockOpen

    mask: Region {
        x: pane.x; y: pane.y; width: pane.width; height: pane.height
    }

    HyprlandFocusGrab {
        windows: [root]
        active: Bus.usbDockOpen
        onCleared: Bus.usbDockOpen = false
    }
    Shortcut {
        sequence: "Escape"
        enabled: Bus.usbDockOpen
        onActivated: Bus.usbDockOpen = false
    }
    Connections {
        target: UsbWatch
        function onDeviceRemoved(label) {
            if (UsbWatch.devices.length === 0)
                Bus.usbDockOpen = false;
        }
    }

    // ── 0 · THE OPAQUE FLOOR ────────────────────────────────────────
    // TRK-3372. The dock is `WlrLayer.Overlay`: it opens over your
    // windows, and the Pane's own `panelMid` fill is alpha 0.34, so the
    // whole stack passed the 10.6% backdrop `SetSlab.qml` measures. Under
    // the Pane, not inside it, so the Pane's dispersive rim and bloom are
    // still drawn against the wallpaper rather than over a hard edge.
    // one-surface-1212: the pop-up fades up and rises as it appears, the same motion as the menus and dialogs (OpenRise)
    OpenRise { id: rise; open: root.visible }
    Rectangle {
        opacity: rise.t; transform: Translate { y: rise.lift }
        anchors.fill: parent
        anchors.margins: Theme.bloomPad
        radius: Theme.r3
        color: Theme.sheetInk
        antialiasing: true
    }

    // one-glass-builder-1212: stands on the one shared slab (was its own pane, swell, edge and seam)
    StartSlab {
        id: pane
        opacity: rise.t; transform: Translate { y: rise.lift }
        anchors.fill: parent
        anchors.margins: Theme.bloomPad
        cornerRadius: Theme.r3; level: 2; seam: !Theme.mxBleed
        bloomAtRest: true
        mirrorStrength: 0      // the dock never had the mirror edge

        // T-0218: what is plugged in stands in the Control Board's frame, with how many in its line; the way to the
        // settings stands under it (BoardFrame.qml)
        BoardFrame {
            x: Theme.s5; y: Theme.s5
            width: parent.width - 2 * Theme.s5
            height: Math.max(0, dockCol.y + dockFoot.y - Theme.s4 - Theme.s5)
            title: qsTr("Removable")
            note: UsbWatch.devices.length > 0 ? String(UsbWatch.devices.length) : ""
        }
        ColumnLayout {
            id: dockCol
            readonly property int side: root.framed ? Theme.s6 : 0          // the words' own margin inside the frame
            anchors.fill: parent
            anchors.leftMargin: root.framed ? Theme.s5 : Theme.s6
            anchors.rightMargin: root.framed ? Theme.s5 : Theme.s6
            anchors.topMargin: root.framed ? Theme.s5 + Theme.lhLabel + Theme.s4 : Theme.s6
            anchors.bottomMargin: root.framed ? Theme.s5 : Theme.s6
            spacing: Theme.s4

            Text {
                visible: !root.framed
                renderType: Theme.textCrisp
                text: qsTr("Removable")
                color: Theme.swBody
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.letterSpacing: 1.2
            }

            EmptyArt {
                visible: root.framed && has && UsbWatch.devices.length === 0
                Layout.alignment: Qt.AlignHCenter
                name: "box"; size: 128
            }
            Text {
                renderType: Theme.textCrisp
                visible: UsbWatch.devices.length === 0
                Layout.leftMargin: dockCol.side; Layout.rightMargin: dockCol.side
                horizontalAlignment: root.framed ? Text.AlignHCenter : Text.AlignLeft
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Nothing is plugged in. USB sticks and cards show here. A phone shows after it offers files.")
                color: Theme.swBody
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
            }

            Repeater {
                model: UsbWatch.devices
                delegate: ColumnLayout {
                    id: row
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.leftMargin: dockCol.side; Layout.rightMargin: dockCol.side
                    spacing: Theme.s2

                    Rectangle {          // the line between one drive and the next
                        visible: root.framed && row.index > 0
                        Layout.fillWidth: true; Layout.preferredHeight: Theme.hair
                        Layout.bottomMargin: Theme.s3
                        color: Theme.soften(Theme.wineLine, Theme.boardLineA)
                    }

                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: row.modelData.name
                        color: Theme.swText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        elide: Text.ElideRight
                        clip: true
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: {
                            var bits = [];
                            if (row.modelData.size)
                                bits.push(row.modelData.size);
                            if (row.modelData.mount)
                                bits.push(row.modelData.mount);
                            else
                                bits.push(qsTr("Not opened yet"));
                            return bits.join(" · ");
                        }
                        color: Theme.swBody
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        RoseAct {
                            text: row.modelData.mount !== "" ? qsTr("Open") : qsTr("Mount")
                            ink: Theme.litLook[0]; family: Theme.fUi; px: Theme.tCaption
                            onTapped: {
                                if (row.modelData.mount !== "")
                                    Quickshell.execDetached(NyxOpen.open(row.modelData.mount));
                                else
                                    UsbWatch.mount(row.modelData.path);
                            }
                        }
                        RoseAct { text: qsTr("Eject"); ink: Theme.swDanger; family: Theme.fUi; px: Theme.tCaption
                            onTapped: UsbWatch.eject(row.modelData.path) }
                        Item { Layout.fillWidth: true }
                    }
                }
            }

            RoseAct { id: dockFoot; Layout.topMargin: root.framed ? Theme.s6 : 0          // the frame's own foot, and the gap under it
                text: qsTr("USB settings"); ink: Theme.litLook[0]; family: Theme.fUi; px: Theme.tCaption
                onTapped: { Bus.usbDockOpen = false; Bus.openSettings("usb"); } }
        }
    }
}
