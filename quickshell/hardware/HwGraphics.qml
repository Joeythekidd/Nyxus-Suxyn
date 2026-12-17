import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── GRAPHICS ───────────────────────────────────────────────
// One panel per GPU with only what is KNOWN. A discrete GPU the kernel has put to sleep
// is not woken to be measured: it says so, with what is known without waking it.
ColumnLayout {
    id: hw
    required property var win
    anchors.fill: parent
    visible: win.view === "Graphics"
    spacing: Theme.s4
    HwPageHead {
        title: qsTr("Graphics")
        line: (win.gpus || []).length ? win.pl(win.gpus.length, qsTr("GPU"), qsTr("GPUs")) + qsTr(" · the desktop renders on %1").arg((win.inv.gpu_caps && win.inv.gpu_caps.session_vendor) ? String(win.inv.gpu_caps.session_vendor).toUpperCase() : "—") : qsTr("No GPU found")
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        spacing: Theme.s4
        Repeater {
            model: win.gpus || []
            HwPanel {
                id: gpuPanel
                required property var modelData
                readonly property var g: gpuPanel.modelData
                readonly property bool asleep: gpuPanel.g.sleeping === true
                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                kicker: (win.hasValue(gpuPanel.g.vendor) ? String(gpuPanel.g.vendor).toUpperCase() : qsTr("GPU")) + (gpuPanel.g.driver ? (" · " + gpuPanel.g.driver) : "")
                trailing: win.gpuRole(gpuPanel.g)
                pipKind: gpuPanel.asleep ? "off" : "ice"
                live: !gpuPanel.asleep && Number(gpuPanel.g.util) > 0
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: win.shortGpu(gpuPanel.g.name)
                    color: Theme.swaText
                    font.family: Theme.swaTech; font.features: Theme.swaTnum
                    font.pixelSize: Theme.instTTitle
                    font.weight: Theme.swaHeroW(Font.Bold)
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    SetPill {
                        text: gpuPanel.asleep ? qsTr("Sleeping (power saving) — wakes on use") : (gpuPanel.g.pstate ? qsTr("Active · %1").arg(gpuPanel.g.pstate) : qsTr("Active"))
                        level: gpuPanel.asleep ? -1 : 0
                    }
                    Item { Layout.fillWidth: true }
                }
                // live figures (awake)
                HwMeterRow { win: hw.win;
                    visible: !gpuPanel.asleep && win.hasValue(gpuPanel.g.util)
                    labelW: 70
                    valueW: 60
                    label: qsTr("Busy")
                    value: win.hasValue(gpuPanel.g.util) ? Number(gpuPanel.g.util).toFixed(0) + "%" : ""
                    fill: win.frac(gpuPanel.g.util, 100)
                }
                HwMeterRow { win: hw.win;
                    visible: !gpuPanel.asleep && !!gpuPanel.g.mem_total
                    labelW: 70
                    valueW: 120
                    label: qsTr("VRAM")
                    value: gpuPanel.g.mem_total ? (win.vramStr(gpuPanel.g.mem_used) + " / " + win.vramStr(gpuPanel.g.mem_total)) : ""
                    fill: win.frac(gpuPanel.g.mem_used, gpuPanel.g.mem_total)
                }
                HwMeterRow { win: hw.win;
                    visible: win.hasValue(gpuPanel.g.sclk_mhz) && win.hasValue(gpuPanel.g.sclk_max_mhz)
                    labelW: 70
                    valueW: 120
                    label: qsTr("Clock")
                    value: win.mhz(gpuPanel.g.sclk_mhz) + " / " + win.mhz(gpuPanel.g.sclk_max_mhz)
                    fill: win.frac(gpuPanel.g.sclk_mhz, gpuPanel.g.sclk_max_mhz)
                }
                Repeater {
                    model: {
                        var g = gpuPanel.g, r = [];
                        if (!gpuPanel.asleep) {
                            if (win.hasValue(g.temp)) r.push([qsTr("Temperature"), win.toDisplay(g.temp) + win.degSuffix()]);
                            if (win.hasValue(g.power_draw)) r.push([qsTr("Power"), Number(g.power_draw).toFixed(1) + " W" + (win.hasValue(g.power_limit) ? " / " + Number(g.power_limit).toFixed(0) + " W" : "")]);
                            if (win.hasValue(g.sclk_mhz) && !win.hasValue(g.sclk_max_mhz)) r.push([qsTr("Core clock"), win.mhz(g.sclk_mhz)]);
                            if (win.hasValue(g.mclk_mhz)) r.push([qsTr("Memory clock"), win.mhz(g.mclk_mhz)]);
                        } else if (g.mem_total_seen) {
                            r.push([qsTr("VRAM"), win.vramStr(g.mem_total_seen) + qsTr(" (last seen awake)")]);
                        }
                        if (g.driver) r.push([qsTr("Driver"), g.driver + (g.driver_version ? " " + g.driver_version : "")]);
                        if (g.vbios) r.push([qsTr("Video BIOS"), g.vbios]);
                        if (g.link) r.push([qsTr("PCIe link"), g.link]);
                        if (g.dstate) r.push([qsTr("Power state"), g.dstate + (g.runtime ? " · " + (g.runtime === "suspended" ? qsTr("runtime suspended") : g.runtime) : "")]);
                        if (g.vendor_id && g.device_id) r.push([qsTr("PCI ID"), String(g.vendor_id).replace("0x", "") + ":" + String(g.device_id).replace("0x", "") + (g.slot ? " · " + g.slot : "")]);
                        return r;
                    }
                    HwStatLine { win: hw.win; required property var modelData; label: modelData[0]; value: String(modelData[1]) }
                }
                Item { Layout.fillHeight: true }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    HwIceBtn {
                        text: qsTr("Show in Devices")
                        onTapped: win.openDeviceAt(gpuPanel.g.slot)
                    }
                    HwIceBtn {
                        visible: !!win.gpuDevice(gpuPanel.g) && win.firstModule(win.gpuDevice(gpuPanel.g)).length > 0
                        text: qsTr("Driver details")
                        onTapped: win.showDriver(win.firstModule(win.gpuDevice(gpuPanel.g)))
                    }
                    Item { Layout.fillWidth: true }
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 4
        spacing: Theme.s4
        HwPanel {
            id: gpuAct
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            kicker: qsTr("ACTIVITY · LAST 3 MINUTES")
            Repeater {
                model: win.gpus || []
                ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 1
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: win.shortGpu(modelData.name) + (modelData.sleeping ? qsTr(" · sleeping") : "")
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: win.hasValue(modelData.util) ? Number(modelData.util).toFixed(0) + qsTr("% busy") : (modelData.sleeping ? qsTr("0% · asleep") : "")
                            color: Theme.swaText
                            font.family: Theme.swaNum
                            font.pixelSize: Theme.tMicro
                            font.features: ({ "tnum": 1 })
                        }
                    }
                    SetSpark {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 22
                        values: win ? win.hist["gpu:" + modelData.slot] || [] : []      // (the window may be let go while this still updates)
                        lo: 0
                        hi: 100
                        visible: values.length > 1
                        on: FaceKit.instAcc
                    }
                }
            }
        }
        HwPanel {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            kicker: qsTr("APIS & OUTPUTS")
            pipKind: win.invLoaded ? "ice" : "off"
            live: !win.invLoaded
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: capCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: capCol
                    width: parent.width
                    spacing: 1
                    HwPropLine { win: hw.win; visible: !!(win.inv.gpu_caps && win.inv.gpu_caps.gl_version); label: qsTr("OpenGL"); value: (win.inv.gpu_caps) ? String(win.inv.gpu_caps.gl_version || "").replace(/\(Compatibility Profile\) /, "") : "" }
                    Repeater {
                        model: (win.inv.gpu_caps && win.inv.gpu_caps.vulkan) ? win.inv.gpu_caps.vulkan : []
                        HwPropLine { win: hw.win;
                            required property var modelData
                            label: qsTr("Vulkan %1").arg(modelData.api || "")
                            value: win.shortGpu(modelData.name).replace(/\s*\(.*\)$/, "") + (modelData.driver ? " · " + modelData.driver : "")
                        }
                    }
                    HwPropLine { win: hw.win; visible: !!(win.inv.gpu_caps && win.inv.gpu_caps.vaapi_driver); label: qsTr("Video decode"); value: (win.inv.gpu_caps && win.inv.gpu_caps.vaapi_driver) ? String(win.inv.gpu_caps.vaapi_driver).replace(/ for Intel\(R\) Gen Graphics/, "").replace(/ - .*$/, "").replace(/ \(\)$/, "") + (win.inv.gpu_caps.vaapi_profiles ? qsTr(" · %1 profiles").arg(win.inv.gpu_caps.vaapi_profiles) : "") : "" }
                    Repeater {
                        model: win.gpuOutputs.filter(function (o) { return String(o.state).indexOf("connected") === 0; })
                        HwPropLine { win: hw.win;
                            required property var modelData
                            label: modelData.name
                            value: qsTr("in use · %1").arg(modelData.gpu)
                        }
                    }
                    HwPropLine { win: hw.win;
                        readonly property var idle: win.gpuOutputs.filter(function (o) { return String(o.state).indexOf("connected") !== 0; })
                        visible: idle.length > 0
                        label: qsTr("Free outputs")
                        value: idle.map(function (o) { return o.name; }).join(", ")
                    }
                }
            }
        }
    }
}
