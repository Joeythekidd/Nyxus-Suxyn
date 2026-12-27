import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── Device Properties sheet (Enter / double-click on a device) ────────
// Device Manager's Properties: the device on the left, its driver on the
// right — module description, version, licence, file, parameters.
Item {
    id: propsSheet
    required property var win
    anchors.fill: parent
    visible: win.propsOpen && !!win.selDev
    z: 50
    onVisibleChanged: if (visible) psFocus.forceActiveFocus()
    Rectangle {
        anchors.fill: parent
        color: FaceKit.a(Theme.swaVoid, 0.86)
        TapHandler { onTapped: win.propsOpen = false }
    }
    Item {
        id: psFocus
        focus: true
        Keys.onEscapePressed: function (e) { win.propsOpen = false; win.focusContent(); e.accepted = true; }
        Keys.onPressed: function (e) {
            if ((e.modifiers & Qt.ControlModifier) && e.key === Qt.Key_C) { win.copyText(win.devText(win.selDev)); win.note = qsTr("Copied %1").arg(win.selDev.name); e.accepted = true; }
        }
    }
    Item {
        id: psCard
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.s10 * 2, 900)
        height: Math.min(parent.height - Theme.s10 * 2, 560)
        TapHandler { }   // swallow taps so the scrim does not close it
        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer * 2; edge: FaceKit.instLine; fill: FaceKit.a(Theme.swaVoid, 0.94) }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s7
            spacing: Theme.s4
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                HwOwnMark {
                    size: 22
                    name: propsSheet.win.selDev ? propsSheet.win.catOf(propsSheet.win.selDev.cat).icon : "chip"
                    mark: propsSheet.win.selDev ? propsSheet.win.ownMark(propsSheet.win.selDev.cat) : FaceKit.instAcc
                    light: propsSheet.win.selDev ? propsSheet.win.ownLight(propsSheet.win.selDev.cat) : "transparent"
                    wrong: !!(propsSheet.win.selDev && propsSheet.win.selDev.problem)
                    wrongColor: propsSheet.win.heat
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: win.selDev ? win.selDev.name : ""
                        color: Theme.swaText
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tTitle
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: win.selDev ? [win.catOf(win.selDev.cat).label, win.selDev.vendor, win.selDev.bus + (win.selDev.addr ? " " + win.selDev.addr : "")].filter(function (x) { return x && x.length; }).join(" · ") : ""
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                    }
                }
                SetPill {
                    text: win.selDev && win.selDev.problem ? qsTr("needs attention") : qsTr("working")
                    level: win.selDev && win.selDev.problem ? 1 : 0
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: !!win.selDev && !!win.selDev.problem
                text: win.selDev ? win.selDev.problem : ""
                color: win.heatGlow
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s6
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    spacing: Theme.s2
                    AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Device") }
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Flickable {
                            id: psDevFlick
                            anchors.fill: parent
                            clip: true
                            contentWidth: width
                            contentHeight: psDevCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: psDevCol
                                width: parent.width - Theme.s4
                                spacing: 1
                                Repeater {
                                    model: win.selDev ? win.selDev.props : []
                                    HwPropLine { win: propsSheet.win; required property var modelData; label: modelData[0]; value: String(modelData[1]) }
                                }
                            }
                        }
                        ScrollRail { flick: psDevFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    spacing: Theme.s2
                    readonly property string mod: win.selDev ? win.firstModule(win.selDev) : ""
                    AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Driver") }
                    HwPropLine { win: propsSheet.win; label: qsTr("Driver"); value: win.selDev ? (win.selDev.driver || qsTr("none")) : ""; warn: !!win.selDev && !win.selDev.driver }
                    HwPropLine { win: propsSheet.win; label: qsTr("Kernel module"); value: win.selDev ? (win.selDev.module || "—") : "" }
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Flickable {
                            id: psDrvFlick
                            anchors.fill: parent
                            clip: true
                            contentWidth: width
                            contentHeight: psDrvCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: psDrvCol
                                width: parent.width - Theme.s4
                                spacing: 1
                                Repeater {
                                    model: (win.selDev && win.modInfo && win.modInfo.name === win.firstModule(win.selDev)) ? (win.modInfo.fields || []) : []
                                    HwPropLine { win: propsSheet.win;
                                        required property var modelData
                                        label: String(modelData[0]).charAt(0).toUpperCase() + String(modelData[0]).slice(1)
                                        value: String(modelData[1])
                                    }
                                }
                                HwPropLine { win: propsSheet.win;
                                    visible: !!(win.selDev && win.modInfo && win.modInfo.name === win.firstModule(win.selDev) && (win.modInfo.params || []).length)
                                    label: qsTr("Parameters")
                                    value: (win.modInfo && win.modInfo.params) ? win.modInfo.params.map(function (p) { return p[0] + " = " + p[1]; }).join("\n") : ""
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    visible: !!win.selDev && win.firstModule(win.selDev).length === 0
                                    text: win.selDev && win.selDev.module === "built-in" ? qsTr("This driver is built into the kernel, so there is no module file to describe.")
                                          : qsTr("No kernel driver is attached to this device.")
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    wrapMode: Text.Wrap
                                }
                            }
                        }
                        ScrollRail { flick: psDrvFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                HwIceBtn { text: qsTr("Copy all"); onTapped: { win.copyText(win.devText(win.selDev)); win.note = qsTr("Copied %1").arg(win.selDev.name); } }
                HwIceBtn {
                    visible: !!win.selDev && win.firstModule(win.selDev).length > 0
                    text: qsTr("Open in Drivers")
                    onTapped: { var m = win.firstModule(win.selDev); win.propsOpen = false; win.showDriver(m); }
                }
                Item { Layout.fillWidth: true }
                HwIceBtn { text: qsTr("Close"); primary: true; onTapped: { win.propsOpen = false; win.focusContent(); } }
            }
        }
    }
}
