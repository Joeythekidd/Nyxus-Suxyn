pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

// ── SYSTEM ─────────────────────────────────────────────────
// T-0246: what the machine is, its screens drawn beside each other in their true proportions, and the lists of what is
// built in and plugged in. Every list shares its card's height, and a device's kind stands beside its name.
HwSheet {
    id: hw
    page: "System"
    readonly property var fw: hw.win.inv.firmware || null
    readonly property int lean: hw.width < 1250 ? 4 : 3        // the lists' share beside the screens' 5
    readonly property var screens: hw.win.inv.displays || []
    readonly property var usb: hw.win.inv.usb || []
    readonly property var inputs: hw.win.inv.inputs || []
    readonly property string waiting: hw.win.invLoaded ? "" : hw.win.invFailed ? qsTr("could not be read") : qsTr("reading…")
    readonly property string pip: hw.win.invLoaded ? "ice" : hw.win.invFailed ? "amber" : "off"
    function of(key) { return hw.fw ? hw.win.n(hw.fw[key]) : "—"; }
    // the monitor of the device list that hangs on a connector ("card1-eDP-1" is eDP-1's), for its size and its name
    function monitorAt(name) {
        for (var i = 0; i < hw.win.monitors.length; i++)
            if (String(hw.win.monitors[i].addr).slice(-String(name).length - 1) === "-" + name)
                return hw.win.monitors[i];
        return null;
    }
    // its width and height in centimetres, where the monitor says them
    function cm(d) {
        var m = hw.monitorAt(d.name), t = m ? /^(\d+)\s*×\s*(\d+)\s*cm/.exec(String(hw.win.prop(m, "Size"))) : null;
        return t && Number(t[1]) > 0 && Number(t[2]) > 0 ? { w: Number(t[1]), h: Number(t[2]) } : null;
    }

    HwPageHead {
        title: qsTr("System")
        line: hw.fw ? [hw.fw.product ? String(hw.fw.product) : "", hw.win.kern.os || "", hw.win.uptime && hw.win.uptime.text ? qsTr("up %1").arg(hw.win.uptime.text) : ""].filter(function (x) { return x.length > 0; }).join(" · ")
                    : hw.win.invFailed ? qsTr("The inventory could not be read.") : qsTr("Reading the inventory…")
        HwIceBtn {
            text: hw.win.invLoaded || hw.win.invFailed ? qsTr("Re-scan") : qsTr("Scanning…")
            onTapped: hw.win.kick(hw.win.refInvSnap)
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 4
        Layout.minimumHeight: Math.ceil(plat.snugH)
        spacing: Theme.s4
        HwPanel {
            id: plat
            Layout.fillHeight: true
            Layout.preferredWidth: hw.lean
            kicker: qsTr("FIRMWARE & PLATFORM")
            trailing: hw.waiting
            pipKind: hw.pip
            live: !hw.win.invLoaded && !hw.win.invFailed
            HwRows {
                HwStatLine { win: hw.win; label: qsTr("Vendor"); value: hw.of("vendor") }
                HwStatLine { win: hw.win; label: qsTr("Product"); value: hw.of("product"); strong: true }
                HwStatLine { win: hw.win; label: qsTr("Board"); value: hw.of("board") }
                HwStatLine { win: hw.win; label: qsTr("Chassis"); value: hw.of("chassis") }
                HwStatLine { win: hw.win; label: qsTr("BIOS"); value: hw.fw ? (hw.win.n(hw.fw.bios_version) + (hw.fw.bios_date ? (" · " + hw.fw.bios_date) : "")) : "—" }
                HwStatLine { win: hw.win; label: qsTr("Boot mode"); value: hw.of("boot_mode") }
                HwStatLine { win: hw.win
                    label: qsTr("Secure Boot")
                    value: !hw.fw ? "—" : hw.fw.secure_boot === true ? qsTr("enabled") : hw.fw.secure_boot === false ? qsTr("disabled") : qsTr("unavailable")
                    tone: hw.fw && hw.fw.secure_boot === true ? Theme.swaOkMi : Theme.swaText
                }
                HwStatLine { win: hw.win
                    label: qsTr("TPM")
                    value: hw.fw && hw.fw.tpm && hw.fw.tpm.present ? (qsTr("present") + (hw.fw.tpm.version ? (" · v" + hw.fw.tpm.version) : "")) : (hw.fw ? qsTr("absent") : "—")
                    tone: hw.fw && hw.fw.tpm && hw.fw.tpm.present ? Theme.swaOkMi : Theme.swaText
                }
                HwStatLine { win: hw.win; label: qsTr("Kernel"); value: hw.of("kernel") }
                HwStatLine { win: hw.win; label: qsTr("Architecture"); value: hw.of("arch") }
            }
        }
        // the screens, drawn as wide and as high beside each other as they are on the desk (by their centimetres where every
        // one of them tells its size, else by their pixels)
        HwPanel {
            id: scr
            Layout.fillHeight: true
            Layout.preferredWidth: 5
            kicker: qsTr("DISPLAYS")
            trailing: hw.waiting.length ? hw.waiting : String(hw.screens.length)
            pipKind: hw.pip
            live: !hw.win.invLoaded && !hw.win.invFailed
            Item {
                id: desk
                readonly property bool real: hw.screens.length > 0 && hw.screens.every(function (d) { return hw.cm(d) !== null; })
                readonly property var dims: hw.screens.map(function (d) { var c = desk.real ? hw.cm(d) : null; return c ? c : { w: Math.max(1, Number(d.width) || 16), h: Math.max(1, Number(d.height) || 9) }; })
                readonly property real sumW: desk.dims.reduce(function (n, d) { return n + d.w; }, 0)
                readonly property real topH: desk.dims.reduce(function (n, d) { return Math.max(n, d.h); }, 0)
                readonly property real wordsH: 3 * Theme.tMicro + Theme.s6
                readonly property real k: Math.max(0.01, Math.min((desk.width - (hw.screens.length - 1) * Theme.s7) / Math.max(1, desk.sumW), (desk.height - desk.wordsH - Theme.s2) / Math.max(1, desk.topH)))
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 110
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Math.max(0, Math.round((desk.height - height) / 2))
                    spacing: Theme.s7
                    Repeater {
                        model: hw.screens
                        Item {
                            id: one
                            required property var modelData
                            required property int index
                            readonly property var dim: desk.dims[one.index] || ({ w: 1, h: 1 })
                            readonly property string size: { var m = hw.monitorAt(one.modelData.name); return m ? String(hw.win.prop(m, "Size")).replace(/^.*· /, "") : ""; }
                            width: Math.max(96, Math.round(one.dim.w * desk.k))
                            height: Math.round(desk.topH * desk.k) + desk.wordsH
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: hw.win.copyMenu(one.modelData.name, hw.win.displayMode(one.modelData)) }
                            Rectangle {
                                id: glass
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.round(one.dim.w * desk.k); height: Math.round(one.dim.h * desk.k)
                                y: Math.round(desk.topH * desk.k) - height
                                radius: Theme.s2
                                color: Theme.mbA(one.modelData.focused ? 0.09 : 0.04)
                                border.width: 1
                                border.color: Theme.mbA(one.modelData.focused ? 0.55 : 0.30)
                                Column {
                                    anchors.centerIn: parent
                                    visible: glass.width >= mode.implicitWidth + Theme.s4 && glass.height >= height + Theme.s2
                                    Text {
                                        id: mode
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        renderType: Theme.textCrisp; textFormat: Text.PlainText
                                        text: hw.win.hasValue(one.modelData.width) && hw.win.hasValue(one.modelData.height) ? one.modelData.width + " × " + one.modelData.height : qsTr("not reported")
                                        color: Theme.swaText
                                        font.family: Theme.fUi; font.features: Theme.swaTnum
                                        font.pixelSize: Math.max(Theme.tCaption, Math.min(Theme.instTRead + 2, Math.round(glass.width / 10)))
                                        font.weight: Theme.swaHeroW(Font.DemiBold)
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        renderType: Theme.textCrisp; textFormat: Text.PlainText
                                        text: [hw.win.hasValue(one.modelData.refresh) ? Number(one.modelData.refresh).toFixed(0) + " Hz" : "", one.size].filter(function (x) { return x.length > 0; }).join(" · ")
                                        color: FaceKit.instMuted
                                        font.family: Theme.fUi; font.features: Theme.swaTnum
                                        font.pixelSize: Theme.tMicro
                                    }
                                }
                            }
                            Text {
                                id: port
                                anchors.top: glass.bottom
                                anchors.topMargin: Theme.s3
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: hw.win.n(one.modelData.name) + (one.modelData.focused ? qsTr(" (focused)") : "")
                                color: Theme.swaText
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                            }
                            Text {
                                anchors.top: port.bottom
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: hw.win.displayDesc(one.modelData)
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
                Text {
                    anchors.left: parent.left; anchors.right: parent.right
                    visible: hw.screens.length === 0
                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                    text: hw.win.invLoaded ? qsTr("The desktop names no display.") : hw.win.invFailed ? qsTr("The displays could not be read.") : qsTr("Reading the displays…")
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 6
        Layout.minimumHeight: 200
        spacing: Theme.s4
        HwPanel {
            id: pciPanel
            Layout.fillHeight: true
            Layout.preferredWidth: hw.lean
            kicker: qsTr("PCI DEVICES")
            trailing: hw.waiting.length ? hw.waiting : String((hw.win.inv.pci || []).length)
            pipKind: hw.pip
            live: !hw.win.invLoaded && !hw.win.invFailed
            HwRows {
                gap: 1
                most: 26
                Repeater {
                    model: hw.win.inv.pci || []
                    RowLayout {
                        id: pciRow
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.maximumHeight: Number.POSITIVE_INFINITY
                        spacing: Theme.s4
                        TapHandler { onDoubleTapped: hw.win.openDeviceAt(pciRow.modelData.slot) }
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: Menu.openAtPointer([
                                { label: qsTr("Open in Devices"), icon: "box", hint: qsTr("Double-click"), action: function () { hw.win.openDeviceAt(pciRow.modelData.slot); } },
                                { label: qsTr("Copy"), icon: "clip", action: function () { hw.win.copyText(pciRow.modelData.slot + "  " + pciRow.modelData.device + "  (" + pciRow.modelData.cls + ")"); } }
                            ], null, String(pciRow.modelData.device), 0, 0)
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.preferredWidth: Theme.typePx(48)
                            textFormat: Text.PlainText
                            text: pciRow.modelData.slot
                            color: FaceKit.instDim
                            font.family: Theme.swaNum
                            font.pixelSize: Theme.tMicro
                            font.features: ({ "tnum": 1 })
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.preferredWidth: Math.min(Theme.typePx(122), Math.round(pciPanel.width * 0.2))
                            textFormat: Text.PlainText
                            text: String(pciRow.modelData.cls)
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: String(pciRow.modelData.device)
                            color: Theme.swaText
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
        ColumnLayout {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 5
            spacing: Theme.s4
            HwPanel {
                id: usbPanel
                Layout.fillHeight: true
                // each as high as its list is long, so neither is bare beside a full one
                Layout.preferredHeight: 34 + 24 * hw.usb.length
                Layout.minimumHeight: Math.min(Math.ceil(usbPanel.snugH), 120)
                kicker: qsTr("USB DEVICES")
                trailing: hw.waiting.length ? hw.waiting : String(hw.usb.length)
                pipKind: hw.pip
                live: !hw.win.invLoaded && !hw.win.invFailed
                HwRows {
                    visible: hw.usb.length > 0
                    Repeater {
                        model: hw.usb
                        HwStatLine { win: hw.win
                            required property var modelData
                            nameW: Math.min(Theme.typePx(220), usbPanel.width * 0.5)
                            label: String(modelData.product).replace(/_/g, " ")
                            value: hw.win.usbSpeed(modelData.speed_mbps)
                        }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: hw.win.invLoaded && hw.usb.length === 0
                    text: qsTr("No USB devices enumerated, or lsusb is unavailable.")
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    wrapMode: Text.WordWrap
                }
                Item { visible: hw.usb.length === 0; Layout.fillHeight: true }
            }
            HwPanel {
                id: inPanel
                Layout.fillHeight: true
                Layout.preferredHeight: 34 + 24 * Math.ceil(hw.inputs.length / inGrid.cols)
                Layout.minimumHeight: Math.max(90, Math.min(Math.ceil(inPanel.snugH), 180))
                kicker: qsTr("INPUT DEVICES")
                trailing: hw.waiting.length ? hw.waiting : String(hw.inputs.length)
                pipKind: hw.pip
                live: !hw.win.invLoaded && !hw.win.invFailed
                HwRows {
                    most: 30 * Math.max(1, Math.ceil(hw.inputs.length / inGrid.cols))
                    GridLayout {
                        id: inGrid
                        readonly property int cols: inPanel.width >= 460 ? 2 : 1
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        columns: inGrid.cols
                        columnSpacing: Theme.s5
                        rowSpacing: 1
                        Repeater {
                            model: hw.inputs
                            Text {
                                renderType: Theme.textCrisp
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1
                                verticalAlignment: Text.AlignVCenter
                                textFormat: Text.PlainText
                                text: String(modelData)
                                color: Theme.swaText
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
