import ".."
import "../appkit"
import "../sysmon"
import QtQuick
import QtQuick.Layouts

// ── MEMORY ─────────────────────────────────────────────────
// T-0246: the page opens on what is in use and three minutes of it; beside it what the whole is made of, below it the
// modules themselves as the firmware names them (the page used to say that could not be known without privileges: the
// device catalogue has read them all along) and the swap, and the small facts in one even row at the foot.
HwSheet {
    id: hw
    page: "Memory"
    readonly property var kept: hw.win.kept
    readonly property var mem: hw.win.mem
    readonly property var swap: hw.mem.swap || ({})
    readonly property var modules: (hw.win.memMods.modules || []).filter(function (m) { return Number(m.size) > 0; })
    readonly property var zram: (hw.swap.devices || []).filter(function (d) { return d.kind === "zram"; })[0] || null
    readonly property var dimm: hw.win.findTemp(["spd5118", "dimm"])
    // "none" only once the snapshot has really answered
    readonly property string none: hw.win.snapLoaded ? qsTr("none") : hw.win.snapFailed ? qsTr("could not be read") : "—"
    readonly property var span: { if (!hw.visible) return null; var r = hw.kept.histRev; return hw.kept.spanOf("mem"); }
    function part(v) { return hw.mem.total ? hw.win.gib(v) : "—"; }
    function pct(v) { return Number(v).toFixed(0) + "%"; }

    HwPageHead {
        title: qsTr("Memory")
        line: hw.modules.length || hw.mem.total ? hw.win.memLine : hw.win.snapFailed ? qsTr("The memory could not be read.") : qsTr("Reading the memory…")
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 6
        Layout.minimumHeight: 206
        spacing: Theme.s4
        HwPanel {
            id: use
            Layout.fillHeight: true
            Layout.preferredWidth: 5
            kicker: qsTr("IN USE")
            trailing: qsTr("last 3 min")
            pipKind: !hw.mem.total ? "off" : hw.win.stepOf("fill", hw.mem.pct) > 0 ? "magma" : "ice"
            SmReading {
                crown: Theme.s2
                px: Math.max(Theme.typePx(40), Math.min(Theme.typePx(84), Math.round(Math.min(use.height * 0.22, use.width * 0.12))))
                text: hw.mem.total ? hw.win.gib(hw.mem.used).replace(" GiB", "") : ""
                unit: "GiB"
                room: "188.8"
                facts: hw.mem.total ? qsTr("of %1").arg(hw.win.gib(hw.mem.total)) + " · " + qsTr("total − available") : hw.win.snapFailed ? qsTr("could not be read") : ""
                SmStats {
                    room: "188%"
                    SmStat { label: qsTr("Highest"); value: hw.span ? hw.pct(hw.span.hi) : "—" }
                    SmStat { label: qsTr("Mean"); value: hw.span ? hw.pct(hw.span.avg) : "—" }
                    SmStat { label: qsTr("Lowest"); value: hw.span ? hw.pct(hw.span.lo) : "—" }
                }
            }
            SmChart {
                win: hw.kept
                emptyText: hw.win.snapFailed && !hw.win.snapLoaded ? qsTr("could not be read") : qsTr("gathering…")
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 56
                Layout.topMargin: Theme.s2
                series: [{ key: "mem", color: hw.kept.cTeal, label: qsTr("In use") }, { key: "cache", color: hw.kept.cIce, label: qsTr("Cache"), fill: false }, { key: "swap", color: hw.kept.cIce, label: qsTr("Swap"), fill: false }]
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            kicker: qsTr("COMPOSITION")
            pipKind: hw.mem.total ? "ice" : "off"
            HwStackBar {
                Layout.topMargin: Theme.s2
                implicitHeight: 20
                segments: hw.win.mem.total ? [
                    { frac: hw.win.frac(hw.win.mem.used, hw.win.mem.total), color: Theme.mxBleed ? Theme.meterCopper : Theme.swaIcePrime },
                    { frac: hw.win.frac(Math.min(hw.win.mem.cached || 0, hw.win.mem.available || 0), hw.win.mem.total), color: Theme.mxBleed ? Theme.wineGraph : Theme.soften(Theme.swaIcePrime, 0.45) }
                ] : []
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s1
                spacing: Theme.s4
                RowLayout {
                    spacing: Theme.s2
                    Rectangle { implicitWidth: 10; implicitHeight: 10; radius: 2; color: Theme.mxBleed ? Theme.meterCopper : Theme.swaIcePrime; Layout.alignment: Qt.AlignVCenter }
                    Text { renderType: Theme.textCrisp; text: qsTr("In use"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro }
                }
                RowLayout {
                    spacing: Theme.s2
                    Rectangle { implicitWidth: 10; implicitHeight: 10; radius: 2; color: Theme.mxBleed ? Theme.wineGraph : Theme.soften(Theme.swaIcePrime, 0.45); Layout.alignment: Qt.AlignVCenter }
                    Text { renderType: Theme.textCrisp; text: qsTr("Cache"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro }
                }
                RowLayout {
                    spacing: Theme.s2
                    Rectangle { implicitWidth: 10; implicitHeight: 10; radius: 2; color: Theme.soften(Theme.swaIcePrime, 0.10); border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(hw.win.iceHairline, 0.45); Layout.alignment: Qt.AlignVCenter }
                    Text { renderType: Theme.textCrisp; text: qsTr("Free"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro }
                }
                Item { Layout.fillWidth: true }
            }
            HwRows {
                HwMeterRow { win: hw.win; shares: true; labelW: 58; valueW: 96; label: qsTr("In use"); value: hw.mem.total ? hw.pct(hw.mem.pct) : "—"; step: hw.win.stepOf("fill", hw.mem.pct)
                    fill: win.frac(win.mem.used, win.mem.total); usage: true }
                HwMeterRow { win: hw.win; shares: true; labelW: 58; valueW: 96; label: qsTr("Available"); value: hw.part(hw.mem.available)
                    fill: win.frac(win.mem.available, win.mem.total) }
                HwMeterRow { win: hw.win; shares: true; labelW: 58; valueW: 96; label: qsTr("Cache"); value: hw.part(hw.mem.cached)
                    fill: win.frac(win.mem.cached, win.mem.total); usage: true }
                HwMeterRow { win: hw.win; shares: true; labelW: 58; valueW: 96; label: qsTr("Swap"); value: hw.swap.total ? hw.pct(hw.swap.pct) : hw.none; step: hw.win.stepOf("fill", hw.swap.pct)
                    fill: (win.mem.swap && win.mem.swap.total) ? win.frac(win.mem.swap.used, win.mem.swap.total) : 0; usage: true }
                HwStatLine { win: hw.win; shares: true; near: false; label: qsTr("Buffers"); value: hw.part(hw.mem.buffers) }
                HwStatLine { win: hw.win; shares: true; near: false; label: qsTr("Shared"); value: hw.part(hw.mem.shmem) }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        Layout.minimumHeight: Math.max(170, Math.min(230, modPanel.needH))
        spacing: Theme.s4
        HwPanel {
            id: modPanel
            bare: hw.modules.length === 0
            Layout.fillHeight: true
            Layout.preferredWidth: 5
            kicker: qsTr("MODULES")
            trailing: hw.modules.length ? qsTr("%1 of %2 slots").arg(hw.modules.length).arg(hw.win.memMods.slots || hw.modules.length)
                                        : hw.win.devsLoaded ? "" : hw.win.devsFailed ? qsTr("could not be read") : qsTr("reading…")
            pipKind: hw.modules.length ? "ice" : hw.win.devsFailed && !hw.win.devsLoaded ? "amber" : "off"
            live: !hw.win.devsLoaded && !hw.win.devsFailed
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: hw.modules.length > 0
                spacing: Theme.s7
                Repeater {
                    model: hw.modules
                    ColumnLayout {
                        id: mod
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        spacing: Theme.s2
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            Text {
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: Math.round(mod.modelData.size / 1073741824) + " GB"
                                color: Theme.swaText
                                font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
                                font.pixelSize: Theme.tTitle; font.weight: Theme.swaHeroW(Font.DemiBold)
                            }
                            Text {
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignBaseline
                                text: [mod.modelData.type || "", mod.modelData.form_factor || ""].filter(function (x) { return x.length; }).join(" · ")
                                color: FaceKit.instMuted
                                font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                            }
                        }
                        // its facts, and beside them the module itself, where the card is wide enough for both
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: Theme.s5
                            HwRows {
                                most: 48
                                Layout.preferredWidth: mod.width >= 400 ? 272 : 1
                                Layout.fillWidth: mod.width < 400
                                HwStatLine { win: hw.win; label: qsTr("Slot"); value: [mod.modelData.locator || "", mod.modelData.bank || ""].filter(function (x) { return x.length; }).join(" · ") }
                                HwStatLine { win: hw.win; label: qsTr("Runs at"); value: mod.modelData.configured_speed ? mod.modelData.configured_speed + " MT/s" : "—"; strong: true }
                                HwStatLine { win: hw.win; label: qsTr("Rated for"); value: mod.modelData.speed ? mod.modelData.speed + " MT/s" : "—" }
                                HwStatLine { win: hw.win; label: qsTr("Part number"); value: mod.modelData.part || "—" }
                                HwStatLine { win: hw.win; label: qsTr("Ranks · width"); value: (mod.modelData.rank || "—") + " · " + (mod.modelData.data_width ? mod.modelData.data_width + " bit" : "—") }
                            }
                            HwPartDraw { kind: "stick"; visible: mod.width >= 400; most: 100 }
                        }
                    }
                }
            }
            // the four honest answers: still reading, could not be read, read and none named
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: hw.modules.length === 0
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: hw.win.devsLoaded ? qsTr("The firmware does not name this machine's memory modules without elevated access, which this app does not take.")
                                            : hw.win.devsFailed ? qsTr("The memory modules could not be read.") : qsTr("Reading the memory modules…")
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                }
                HwIceBtn { visible: hw.win.devsFailed && !hw.win.devsLoaded; text: qsTr("Retry"); onTapped: hw.win.rescan() }
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            kicker: qsTr("SWAP & COMPRESSION")
            pipKind: !hw.mem.total ? "off" : hw.win.stepOf("fill", hw.swap.pct) > 0 ? "magma" : "ice"
            bodySpacing: Theme.s3
            Repeater {
                model: hw.swap.devices || []
                HwMeterRow {
                    required property var modelData
                    win: hw.win
                    labelW: 66
                    valueW: 112
                    label: (modelData.kind === "zram" ? "zram" : String(modelData.name).split("/").pop())
                    value: hw.win.gib(modelData.used).replace(" GiB", "") + " / " + hw.win.gib(modelData.total)
                    fill: hw.win.frac(modelData.used, modelData.total)
                    usage: true
                }
            }
            SmTrend {
                win: hw.kept
                Layout.fillHeight: true
                label: qsTr("Swap in use")
                value: hw.swap.total ? hw.win.gib(hw.swap.used) : hw.none
                sub: hw.swap.total ? qsTr("of %1").arg(hw.win.gib(hw.swap.total)) : ""
                series: [{ key: "swap", color: hw.kept.cTeal, label: qsTr("Swap") }]
                yMax: 0
                floorMax: 10
                fmt: function (v) { return Number(v).toFixed(1) + "%"; }
            }
        }
    }
    HwPanel {
        Layout.fillWidth: true
        Layout.preferredHeight: snugH
        Layout.minimumHeight: snugH
        kicker: qsTr("DETAILS")
        GridLayout {
            id: foot
            Layout.fillWidth: true
            columns: foot.width >= 48 * Theme.tMicro ? 5 : 3
            uniformCellWidths: true
            rowSpacing: Theme.s4
            columnSpacing: Theme.s5
            HwFace { win: hw.win; label: qsTr("zram codec"); value: hw.zram ? hw.win.n(hw.zram.comp) : hw.none; sub: hw.zram ? qsTr("size %1").arg(hw.win.gib(hw.zram.total)) : "" }
            HwFace { win: hw.win; label: qsTr("DIMM sensor"); value: hw.dimm ? hw.win.tempText(hw.dimm.c) : hw.none }
            HwFace { win: hw.win; label: qsTr("Most it takes"); value: hw.win.memMods.max_capacity ? Math.round(hw.win.memMods.max_capacity / 1073741824) + " GB" : "—" }
            HwFace { win: hw.win; label: qsTr("Error correction"); value: hw.win.memMods.ecc ? String(hw.win.memMods.ecc) : hw.win.devsLoaded ? qsTr("not reported") : "—" }
            HwFace { win: hw.win; label: qsTr("Swap free"); value: hw.swap.total ? hw.win.gib(hw.swap.free) : hw.none }
        }
    }
}
