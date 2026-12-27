pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import "../sysmon"
import QtQuick
import QtQuick.Layouts

// ── GRAPHICS ───────────────────────────────────────────────
// One panel per GPU with only what is KNOWN. A discrete GPU the kernel has put to sleep
// is not woken to be measured: it says so, with what is known without waking it.
// T-0246: each card draws its own three minutes (busy, heat, power, clock: what that card tells) beside its facts, and
// the facts share the card's height. What the machine's graphics can do, and where the screens hang, stands under them.
HwSheet {
    id: hw
    page: "Graphics"
    // cards beside each other stand their figures the same way: in lines as soon as one of them has to
    // (asked again for every card that comes or goes: the first time there is none yet)
    property int turn: 0
    readonly property bool tight: hw.turn > 0 && Array.from({ length: cards.count }, function (_, i) { return cards.itemAt(i); }).some(function (c) { return !!c && c.tight; })
    readonly property var kept: hw.win.kept
    readonly property var caps: hw.win.inv.gpu_caps || null
    readonly property var used: hw.win.gpuOutputs.filter(function (o) { return String(o.state).indexOf("connected") === 0; })
    readonly property var idle: hw.win.gpuOutputs.filter(function (o) { return String(o.state).indexOf("connected") !== 0; })
    readonly property var apis: {
        var o = [], c = hw.caps, i;
        if (!c)
            return o;
        if (c.gl_version)
            o.push([qsTr("OpenGL"), String(c.gl_version).replace(/\(Compatibility Profile\) /, "")]);
        for (i = 0; i < (c.vulkan || []).length; i++)
            o.push([qsTr("Vulkan %1").arg(c.vulkan[i].api || ""), hw.win.shortGpu(c.vulkan[i].name).replace(/\s*\(.*\)$/, "") + (c.vulkan[i].driver ? " · " + c.vulkan[i].driver : "")]);
        if (c.vaapi_driver)
            o.push([qsTr("Video decode"), String(c.vaapi_driver).replace(/ for Intel\(R\) Gen Graphics/, "").replace(/ - .*$/, "").replace(/ \(\)$/, "") + (c.vaapi_profiles ? qsTr(" · %1 profiles").arg(c.vaapi_profiles) : "")]);
        return o;
    }
    // the readings one card has a history of, the ones it does not tell left out
    function traces(g) {
        var w = hw.win, asleep = g.sleeping === true, o = [];
        if (asleep || w.hasValue(g.util))
            o.push({ l: qsTr("Busy"), v: asleep ? qsTr("asleep") : Number(g.util).toFixed(0) + "%", k: "gpu:" + g.slot, top: 100, kind: "pct" });
        if (asleep)
            return o;
        if (w.hasValue(g.temp))
            o.push({ l: qsTr("Temperature"), v: w.tempText(g.temp), k: "gput:" + g.slot, top: 110, kind: "temp" });
        if (w.hasValue(g.power_draw))
            o.push({ l: qsTr("Power"), v: Number(g.power_draw).toFixed(1) + " W", s: w.hasValue(g.power_limit) ? qsTr("of %1 W").arg(Number(g.power_limit).toFixed(0)) : "", k: "gpuw:" + g.slot, top: w.hasValue(g.power_limit) ? Number(g.power_limit) : 0, kind: "watt" });
        if (w.hasValue(g.sclk_mhz))
            o.push({ l: qsTr("Core clock"), v: w.mhz(g.sclk_mhz), s: w.hasValue(g.sclk_max_mhz) ? qsTr("of %1").arg(w.mhz(g.sclk_max_mhz)) : "", k: "clk:" + g.slot, top: w.hasValue(g.sclk_max_mhz) ? Number(g.sclk_max_mhz) : 0, kind: "mhz" });
        return o.slice(0, 4);
    }
    function said(kind, v) {
        return kind === "temp" ? hw.win.tempText(v) : kind === "watt" ? Number(v).toFixed(1) + " W" : kind === "mhz" ? hw.win.mhz(v) : Math.round(v) + "%";
    }
    // `drawn` names the readings that have a graph of their own in this card: they are not said a second time here
    function facts(g, drawn) {
        var w = hw.win, r = [];
        function told(k) { return drawn.some(function (t) { return t.k.indexOf(k + ":") === 0; }); }
        if (g.sleeping !== true) {
            if (w.hasValue(g.temp) && !told("gput")) r.push([qsTr("Temperature"), w.toDisplay(g.temp) + w.degSuffix()]);
            if (w.hasValue(g.power_draw) && !told("gpuw")) r.push([qsTr("Power"), Number(g.power_draw).toFixed(1) + " W" + (w.hasValue(g.power_limit) ? " / " + Number(g.power_limit).toFixed(0) + " W" : "")]);
            if (w.hasValue(g.sclk_mhz) && !told("clk")) r.push([qsTr("Core clock"), w.mhz(g.sclk_mhz) + (w.hasValue(g.sclk_max_mhz) ? " / " + w.mhz(g.sclk_max_mhz) : "")]);
            if (w.hasValue(g.mclk_mhz)) r.push([qsTr("Memory clock"), w.mhz(g.mclk_mhz)]);
        } else if (g.mem_total_seen) {
            r.push([qsTr("VRAM"), w.vramStr(g.mem_total_seen) + qsTr(" (last seen awake)")]);
        }
        if (g.driver) r.push([qsTr("Driver"), g.driver + (g.driver_version ? " " + g.driver_version : "")]);
        if (g.vbios) r.push([qsTr("Video BIOS"), g.vbios]);
        if (g.link) r.push([qsTr("PCIe link"), g.link]);
        if (g.dstate) r.push([qsTr("Power state"), g.dstate + (g.runtime ? " · " + (g.runtime === "suspended" ? qsTr("runtime suspended") : g.runtime) : "")]);
        if (g.vendor_id && g.device_id) r.push([qsTr("PCI ID"), String(g.vendor_id).replace("0x", "") + ":" + String(g.device_id).replace("0x", "") + (g.slot ? " · " + g.slot : "")]);
        return r;
    }

    HwPageHead {
        title: qsTr("Graphics")
        // "No GPU found" is the snapshot's answer — a snapshot that never arrived may not say it
        line: (hw.win.gpus || []).length ? hw.win.pl(hw.win.gpus.length, qsTr("GPU"), qsTr("GPUs")) + (hw.caps && hw.caps.session_vendor ? qsTr(" · the desktop renders on %1").arg(String(hw.caps.session_vendor).toUpperCase()) : "")
             : (hw.win.snapLoaded ? qsTr("No GPU found") : (hw.win.snapFailed ? qsTr("The graphics readings could not be read.") : qsTr("Reading…")))
    }
    RowLayout {
        id: cardRow
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: (hw.win.gpus || []).length > 0
        spacing: Theme.s4
        Repeater {
            id: cards
            onItemAdded: hw.turn++
            onItemRemoved: hw.turn++
            model: (hw.win.gpus || []).length          // by number: a new reading keeps the card and its graphs
            HwPanel {
                id: gpuPanel
                required property int index
                readonly property var g: (hw.win.gpus || [])[gpuPanel.index] || ({})
                readonly property bool asleep: gpuPanel.g.sleeping === true
                readonly property bool told: hw.win.hasValue(gpuPanel.g.util)
                readonly property string title: hw.win.gpuNameAt(gpuPanel.g.slot) || hw.win.shortGpu(gpuPanel.g.name)
                // built into the processor or with memory of its own: only the drawing differs
                readonly property bool own: hw.win.gpuOwnMemory(gpuPanel.g)
                readonly property bool wide: gpuPanel.width >= 640
                readonly property bool tight: stats.visible && stats.tight
                // heat, power and clock: a graph each where the card has the room, figures beside the load where it has not
                readonly property var others: hw.traces(gpuPanel.g).filter(function (t) { return t.k.indexOf("gpu:") !== 0; })
                readonly property bool graphs: gpuPanel.wide && gpuPanel.height >= 440 && gpuPanel.others.length > 0
                readonly property var span: { if (!hw.visible) return null; var r = hw.kept.histRev; return hw.kept.spanOf("gpu:" + gpuPanel.g.slot); }
                readonly property var side: gpuPanel.graphs ? [{ l: qsTr("Highest"), v: gpuPanel.span ? gpuPanel.span.hi.toFixed(0) + "%" : "—" },
                                                               { l: qsTr("Mean"), v: gpuPanel.span ? gpuPanel.span.avg.toFixed(0) + "%" : "—" },
                                                               { l: qsTr("Lowest"), v: gpuPanel.span ? gpuPanel.span.lo.toFixed(0) + "%" : "—" }] : gpuPanel.others
                function at(i) { return gpuPanel.side[i] || ({ l: "", v: "" }); }
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                Layout.minimumHeight: Math.ceil(gpuPanel.snugH)
                kicker: gpuPanel.title.toUpperCase()
                trailing: [hw.win.hasValue(gpuPanel.g.vendor) ? String(gpuPanel.g.vendor).toUpperCase() : "", hw.win.gpuRole(gpuPanel.g)].filter(function (x) { return x.length > 0; }).join(" · ")
                pipKind: gpuPanel.asleep ? "off" : "ice"
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    spacing: Theme.s5
                    HwPartDraw {
                        kind: "gpu"
                        visible: gpuPanel.width >= 340          // narrower, the names of the figures need its place
                        own: gpuPanel.own
                        busy: gpuPanel.asleep || !gpuPanel.told ? 0 : Number(gpuPanel.g.util) / 100
                        Layout.fillWidth: false
                        Layout.fillHeight: false
                        Layout.topMargin: Theme.s2
                        Layout.preferredHeight: Math.round(lead.px * 1.1)
                        Layout.preferredWidth: Math.round(lead.px * 1.43)
                        Layout.alignment: Qt.AlignTop
                    }
                    SmReading {
                        id: lead
                        crown: Theme.s2
                        px: Math.max(Theme.typePx(40), Math.min(Theme.typePx(76), Math.round(Math.min(gpuPanel.height * 0.13, gpuPanel.width * 0.1))))
                        text: gpuPanel.told && !gpuPanel.asleep ? Number(gpuPanel.g.util).toFixed(0) : ""
                        unit: "%"
                        word: gpuPanel.asleep ? qsTr("asleep") : gpuPanel.told ? "" : qsTr("load not reported")
                        facts: gpuPanel.asleep ? qsTr("Sleeping (power saving) — wakes on use") : gpuPanel.g.pstate ? qsTr("Active · %1").arg(gpuPanel.g.pstate) : qsTr("Active")
                        SmStats {
                            id: stats
                            also: hw.tight
                            visible: !gpuPanel.asleep && gpuPanel.side.length > 0
                            room: gpuPanel.graphs ? "188%" : "18.88 GHz"
                            SmStat { visible: gpuPanel.side.length > 0; label: gpuPanel.at(0).l; value: gpuPanel.at(0).v; valueColor: gpuPanel.at(0).kind === "temp" ? hw.win.toneOf("heat", gpuPanel.g.temp) : Theme.swaText }
                            SmStat { visible: gpuPanel.side.length > 1; label: gpuPanel.at(1).l; value: gpuPanel.at(1).v }
                            SmStat { visible: gpuPanel.side.length > 2; label: gpuPanel.at(2).l; value: gpuPanel.at(2).v }
                        }
                    }
                }
                // what is full, as a bar
                HwMeterRow {
                    win: hw.win
                    Layout.fillHeight: false
                    visible: !gpuPanel.asleep && !!gpuPanel.g.mem_total
                    labelW: 46
                    valueW: 112
                    label: qsTr("VRAM")
                    value: gpuPanel.g.mem_total ? (hw.win.vramStr(gpuPanel.g.mem_used) + " / " + hw.win.vramStr(gpuPanel.g.mem_total)) : ""
                    fill: hw.win.frac(gpuPanel.g.mem_used, gpuPanel.g.mem_total)
                    usage: true
                }
                // the last three minutes: a sleeping card keeps what it did before it slept
                SmChart {
                    win: hw.kept
                    emptyText: hw.win.snapFailed && !hw.win.snapLoaded ? qsTr("could not be read") : qsTr("gathering…")
                    visible: gpuPanel.told || gpuPanel.asleep
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 76
                    Layout.minimumHeight: 56
                    series: [{ key: "gpu:" + gpuPanel.g.slot, color: hw.kept.cTeal, label: qsTr("Busy") }]
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 60
                    Layout.topMargin: Theme.s2
                    visible: gpuPanel.graphs
                    spacing: Theme.s5
                    Repeater {
                        model: gpuPanel.others.length
                        SmTrend {
                            id: tr
                            required property int index
                            readonly property var it: gpuPanel.others[tr.index] || ({ l: "", v: "", k: "none", top: 0, kind: "pct" })
                            Layout.fillHeight: true
                            win: hw.kept
                            label: tr.it.l
                            value: tr.it.v
                            valueColor: tr.it.kind === "temp" ? hw.win.toneOf("heat", gpuPanel.g.temp) : Theme.swaText
                            sub: tr.it.s || ""
                            yMax: tr.it.top
                            floorMax: tr.it.kind === "mhz" ? 1000 : 10
                            series: [{ key: tr.it.k, color: hw.kept.cTeal, label: tr.it.l }]
                            fmt: function (v) { return hw.said(tr.it.kind, v); }
                        }
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: !gpuPanel.told && !gpuPanel.asleep && !gpuPanel.graphs
                    Layout.topMargin: Theme.s1
                    columns: gpuPanel.wide ? 2 : 1
                    columnSpacing: Theme.s6
                    rowSpacing: gpuPanel.graphs ? Theme.s3 : Theme.s1
                    Repeater {
                        model: hw.facts(gpuPanel.g, hw.traces(gpuPanel.g))
                        HwStatLine { required property var modelData; win: hw.win; nameW: Theme.typePx(96); Layout.preferredWidth: 1; label: modelData[0]; value: String(modelData[1]) }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    spacing: Theme.s2
                    HwIceBtn {
                        text: qsTr("Show in Devices")
                        onTapped: hw.win.openDeviceAt(gpuPanel.g.slot)
                    }
                    HwIceBtn {
                        visible: !!hw.win.gpuDevice(gpuPanel.g) && hw.win.firstModule(hw.win.gpuDevice(gpuPanel.g)).length > 0
                        text: qsTr("Driver details")
                        onTapped: hw.win.showDriver(hw.win.firstModule(hw.win.gpuDevice(gpuPanel.g)))
                    }
                    Item { Layout.fillWidth: true }
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: !cardRow.visible
        spacing: Theme.s4
        HwPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            Layout.minimumHeight: Math.ceil(snugH)
            kicker: qsTr("APIS")
            trailing: hw.win.invLoaded ? "" : (hw.win.invFailed ? qsTr("could not be read") : qsTr("reading…"))
            pipKind: hw.win.invLoaded ? "ice" : (hw.win.invFailed ? "amber" : "off")
            live: !hw.win.invLoaded && !hw.win.invFailed
            bodySpacing: 1
            Repeater {
                model: hw.apis
                HwPropLine { required property var modelData; win: hw.win; label: modelData[0]; value: modelData[1] }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: hw.apis.length === 0
                text: hw.win.invLoaded ? qsTr("No graphics interface answered.") : hw.win.invFailed ? qsTr("The graphics interfaces could not be read.") : qsTr("Reading the graphics interfaces…")
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 2
            Layout.minimumHeight: Math.ceil(snugH)
            kicker: qsTr("OUTPUTS")
            trailing: hw.win.devsLoaded ? (hw.win.gpuOutputs.length ? qsTr("%1 of %2 in use").arg(hw.used.length).arg(hw.win.gpuOutputs.length) : "") : (hw.win.devsFailed ? qsTr("could not be read") : qsTr("reading…"))
            pipKind: hw.win.devsLoaded ? "ice" : (hw.win.devsFailed ? "amber" : "off")
            live: !hw.win.devsLoaded && !hw.win.devsFailed
            bodySpacing: 1
            Repeater {
                model: hw.used
                HwPropLine { required property var modelData; win: hw.win; label: modelData.name; value: qsTr("in use · %1").arg(modelData.gpu) }
            }
            HwPropLine {
                win: hw.win
                visible: hw.idle.length > 0
                label: qsTr("Free outputs")
                value: hw.idle.map(function (o) { return o.name; }).join(", ")
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: hw.win.gpuOutputs.length === 0
                text: hw.win.devsLoaded ? qsTr("No output is named by a graphics driver.") : hw.win.devsFailed ? qsTr("The outputs could not be read.") : qsTr("Reading the outputs…")
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
            }
        }
    }
}
