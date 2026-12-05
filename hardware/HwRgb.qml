import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── RGB ───────────────────────────────────────────────────
ColumnLayout {
    id: hw
    required property var win
    anchors.fill: parent
    visible: win.view === "RGB"
    spacing: Theme.s4
    Text {
        renderType: Theme.textCrisp
        Layout.fillWidth: true
        text: qsTr("RGB")
        color: Theme.text
        font.family: Theme.fUiTitle
        font.pixelSize: Theme.tDisplay
        font.weight: Font.DemiBold
        elide: Text.ElideRight
        clip: true
    }
    Text {
        renderType: Theme.textCrisp
        Layout.fillWidth: true
        text: win.rgb.n ? qsTr("OpenRGB — %1 device(s) ready").arg(win.rgb.n)
                        : qsTr("OpenRGB — no devices reported")
        color: FaceKit.instMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        elide: Text.ElideRight
        clip: true
    }
    Flow {
        Layout.fillWidth: true
        spacing: Theme.s4
        Repeater {
            model: win.rgbNames
            Item {
                id: rgbSwatch
                required property var modelData
                width: 72
                height: 96
                // hover grows sharp (owner 12-04): this item keeps its layout size; `rgbSwatchFace` below is its real, whole-pixel size
                property real hv: swTap.pressed ? 0.985 : (swHov.hovered ? 1.012 : 1.0)
                Behavior on hv {
                    NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
                }
                Item {
                    id: rgbSwatchFace
                    anchors.centerIn: parent
                    width: Theme.grow(parent.width, rgbSwatch.hv); height: Theme.grow(parent.height, rgbSwatch.hv)
                    Rectangle {
                        id: well
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 8
                        width: Theme.grow(44, rgbSwatch.hv)
                        height: width
                        radius: width / 2
                        color: Theme.soften(Theme.void_, 0.85)
                        Rectangle {
                            anchors.centerIn: parent
                            width: 36
                            height: 36
                            radius: 18
                            color: win.swatchColor(String(rgbSwatch.modelData))
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: Theme.shelfNone
                            border.width: (win.rgbName === rgbSwatch.modelData || swHov.hovered) ? 1 : 0
                            border.color: win.iceFocus
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: well.bottom
                        anchors.topMargin: 6
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: String(rgbSwatch.modelData)
                        color: win.rgbName === rgbSwatch.modelData ? Theme.text : FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: win.rgbName === rgbSwatch.modelData ? Theme.wStrong : Font.Normal
                        elide: Text.ElideRight
                        clip: true
                    }
                }
                HoverHandler { id: swHov; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    id: swTap
                    onTapped: {
                        win.rgbName = String(rgbSwatch.modelData);
                        win.refRgbSet.want = String(rgbSwatch.modelData);
                        win.kick(win.refRgbSet);
                    }
                }
            }
        }
    }
    Row {
        spacing: Theme.s3
        Repeater {
            model: [
                { id: "static", label: qsTr("Static") },
                { id: "rainbow", label: qsTr("Rainbow") },
                { id: "breathing", label: qsTr("Breathing") },
                { id: "off", label: qsTr("All off") }
            ]
            HwIceBtn {
                required property var modelData
                text: modelData.label
                onTapped: {
                    if (modelData.id === "static") {
                        win.refRgbSet.want = win.rgbName;
                        win.kick(win.refRgbSet);
                    } else {
                        win.refRgbMode.want = modelData.id;
                        win.kick(win.refRgbMode);
                    }
                }
            }
        }
    }
    HwPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        kicker: qsTr("DEVICES")
        trailing: win.rgb.n ? qsTr("%1 controller(s)").arg(win.rgb.n) : ""
        Repeater {
            model: win.rgb.devices || []
            HwStatLine { win: hw.win;
                required property var modelData
                label: "#" + modelData.id
                value: String(modelData.name || qsTr("unnamed device"))
            }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            visible: !win.rgb.devices || win.rgb.devices.length === 0
            text: qsTr("OpenRGB is installed, but this scan did not return a controllable device.")
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            wrapMode: Text.WordWrap
        }
        Item { Layout.fillHeight: true }
    }
}
