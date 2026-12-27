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
        color: Theme.swaText
        font.family: Theme.fUiTitle
        font.pixelSize: Theme.tDisplay
        font.weight: Font.DemiBold
        elide: Text.ElideRight
        clip: true
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            // a failed re-scan is said here (with Retry) instead of silently dropping the tab
            text: hw.win.rgbFailed ? qsTr("OpenRGB could not be read.")
                                   + (hw.win.rgb.n ? " " + qsTr("Showing the last scan — %1.").arg(hw.win.pl(hw.win.rgb.n, qsTr("device"), qsTr("devices"))) : "")
                  : (hw.win.rgb.n ? qsTr("OpenRGB — %1 ready").arg(hw.win.pl(hw.win.rgb.n, qsTr("device"), qsTr("devices")))
                                  : qsTr("OpenRGB — no devices reported"))
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            clip: true
        }
        HwIceBtn { visible: hw.win.rgbFailed; text: qsTr("Retry"); onTapped: hw.win.kick(hw.win.refRgbList) }
    }
    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.s4
        HwPanel {
            Layout.fillWidth: true
            Layout.fillHeight: true
            kicker: qsTr("COLOUR")
            GridLayout {
                id: wells
                // the colours share the card: two even rows, each colour as large as its place allows
                readonly property int cols: Math.max(2, Math.min(Math.ceil(hw.win.rgbNames.length / 2), Math.floor(wells.width / 84)))
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: wells.cols
                columnSpacing: 0
                rowSpacing: 0
                Repeater {
                    model: win.rgbNames
                    Item {
                        id: rgbSwatch
                        required property var modelData
                        // T-0052 (Head #722): modelData is the name the keyboard tool is given, so it stays. Only the word
                        // under the swatch changes: no old look name (Ice, Magma) is shown.
                        readonly property string shown: modelData === "Ice" ? "Cyan" : modelData === "Magma" ? "Ember" : String(modelData)
                        readonly property int d: Math.max(36, Math.min(190, Math.round(Math.min(rgbSwatch.width * 0.62, rgbSwatch.height - 44))))
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        implicitWidth: 72
                        implicitHeight: 88
                        scale: swTap.pressed ? 0.985 : (swHov.hovered ? 1.012 : 1.0)
                        Behavior on scale {
                            NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
                        }
                        Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.85); SwaPool {}
                            id: well
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: Math.max(4, Math.round((rgbSwatch.height - rgbSwatch.d - 24) / 2))
                            width: rgbSwatch.d
                            height: rgbSwatch.d
                            radius: rgbSwatch.d / 2
                            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.85)
                            Rectangle {
                                anchors.centerIn: parent
                                width: rgbSwatch.d - 8
                                height: width
                                radius: width / 2
                                antialiasing: true
                                // the colour the lamp is given, by the tool that gives it; without its answer no colour is shown
                                readonly property string lamp: String((hw.win.rgb.colors || {})[rgbSwatch.modelData] || "")
                                visible: lamp.length > 0
                                color: lamp.length > 0 ? lamp : Theme.swaVoid
                            }
                            // the ring of the one in use: nothing but its line (the pool it had lay over the colour and hid it)
                            Rectangle {
                                anchors.fill: parent
                                radius: rgbSwatch.d / 2
                                antialiasing: true
                                color: "transparent"
                                border.width: (win.rgbName === rgbSwatch.modelData || swHov.hovered) ? 1 : 0
                                border.color: Theme.mxBleed ? Theme.swaRing(win.iceFocus) : win.iceFocus
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: well.bottom
                            anchors.topMargin: 6
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: rgbSwatch.shown
                            color: win.rgbName === rgbSwatch.modelData ? Theme.swaText : FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.weight: win.rgbName === rgbSwatch.modelData ? Theme.wStrong : Font.Normal
                            elide: Text.ElideRight
                            clip: true
                        }
                        HoverHandler { id: swHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            id: swTap
                            onTapped: {
                                // the shown swatch (win.rgbName) is set from the ANSWER in Hardware.qml's rgbSet,
                                // not here: marking it at the tap claimed a write that may never land
                                hw.win.refRgbSet.want = String(rgbSwatch.modelData);
                                hw.win.kick(hw.win.refRgbSet);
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
        }
        HwPanel {
            id: found
            Layout.fillWidth: true
            Layout.preferredHeight: Math.ceil(found.snugH)
            Layout.minimumHeight: Math.ceil(found.snugH)
            kicker: qsTr("DEVICES")
            trailing: win.rgb.n ? win.pl(win.rgb.n, qsTr("controller"), qsTr("controllers")) : ""
            GridLayout {
                id: list
                readonly property int n: (hw.win.rgb.devices || []).length
                visible: list.n > 0
                Layout.fillWidth: true
                columns: Math.max(1, Math.min(list.n, Math.floor(list.width / 200)))
                uniformCellWidths: true
                columnSpacing: Theme.s5
                rowSpacing: Theme.s3
                Repeater {
                    model: hw.win.rgb.devices || []
                    HwStatLine { win: hw.win;
                        required property var modelData
                        nameW: Theme.typePx(28)
                        label: "#" + modelData.id
                        value: String(modelData.name || qsTr("unnamed device"))
                    }
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: !win.rgb.devices || win.rgb.devices.length === 0
                text: hw.win.rgbFailed ? qsTr("OpenRGB could not be read. Retry is above.")
                                       : qsTr("OpenRGB is installed, but this scan did not return a controllable device.")
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
            }
        }
    }
}
