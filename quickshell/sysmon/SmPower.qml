pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

// ═══ POWER ═══════════════════════════════════════════════
// T-0218: two large readings side by side, each over its own graph: how full the battery is, and what is drawn now (from
// the battery while it runs on it, else the parts that tell their own draw, named, so the figure never claims to be the
// whole machine). What feeds the machine and what limits it stands below in small print.
ColumnLayout {
    id: smRoot
    required property var win
    readonly property var bat: smRoot.win.bat
    readonly property bool running: smRoot.bat !== null && smRoot.bat.status === "Discharging"
    readonly property int grave: smRoot.running ? smRoot.win.gravity("bat", smRoot.bat.pct) : 0
    // the parts that tell what they draw, each with its own line of the graph; the reading's own line comes first
    readonly property var parts: {
        var w = smRoot.win, out = [], i, g;
        if (smRoot.bat) out.push({ key: "batW", label: qsTr("Battery"), w: w.batWatts, mine: smRoot.running });
        for (i = 0; i < w.gpus.length; i++) {
            g = w.gpus[i];
            if (w.hasNum(g.powerW) || g.vendor === "nvidia") out.push({ key: "gp:" + w.gid(g), label: g.vendor === "nvidia" ? qsTr("NVIDIA GPU") : qsTr("GPU"), short: qsTr("GPU"), w: w.numOrNull(g.powerW), mine: !smRoot.running && w.hasNum(g.powerW) });
        }
        out.push({ key: "pkgW", label: qsTr("CPU package"), short: qsTr("CPU"), w: w.numOrNull(w.power.packageW), mine: !smRoot.running && w.hasNum(w.power.packageW) });
        out.sort(function (a, b) { return (b.mine ? 1 : 0) - (a.mine ? 1 : 0); });
        return out;
    }
    readonly property var drawn: smRoot.parts.filter(function (p) { return p.mine && smRoot.win.hasNum(p.w); })
    readonly property var drawW: { if (!smRoot.drawn.length) return null; var t = 0; for (var i = 0; i < smRoot.drawn.length; i++) t += Number(smRoot.drawn[i].w); return t; }
    readonly property var spanDraw: { if (!smRoot.visible || !smRoot.drawn.length) return null; var _r = smRoot.win.histRev; return smRoot.win.spanOf(smRoot.drawn.map(function (p) { return p.key; })); }
    // the graph's lines: the reading first. When it is several parts together, that is a line of its own before theirs
    readonly property var lines: smRoot.drawn.length > 1 ? [{ key: "draw", keys: smRoot.drawn.map(function (p) { return p.key; }), label: qsTr("Total"), w: smRoot.drawW }].concat(smRoot.parts) : smRoot.parts
    // which lines those are changes far less often than what they read: the graph is only told anew when they do
    readonly property string plan: JSON.stringify(smRoot.lines.map(function (p) { return { key: p.key, keys: p.keys, label: p.label }; }))
    // the first part that is not in the reading but tells its own draw (the battery, while it is being charged)
    readonly property var other: { for (var i = 0; i < smRoot.parts.length; i++) if (!smRoot.parts[i].mine && smRoot.win.hasNum(smRoot.parts[i].w)) return smRoot.parts[i]; return null; }
    anchors.fill: parent
    visible: win.tab === "Power"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Power")
        sub: (smRoot.win.power.onAc === true ? qsTr("plugged in") : smRoot.win.power.onAc === false ? qsTr("on battery") : "—")
             + (smRoot.bat ? " · " + smRoot.win.pctInt(smRoot.bat.pct) + " · " + smRoot.bat.status : "")
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.s3
        // a machine with no battery has no card for one: what it draws has the width
        SmPanel {
            id: cell
            visible: smRoot.bat !== null
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            title: qsTr("BATTERY")
            markIcon: "battery"
            markGlyph: "battery"
            level: smRoot.grave
            note: smRoot.bat ? String(smRoot.bat.model || smRoot.bat.name || "") : ""
            SmReading {
                px: Math.max(Theme.typePx(48), Math.min(Theme.typePx(88), Math.round(Math.min(cell.height * 0.2, cell.width * 0.17))))
                text: smRoot.bat && smRoot.win.hasNum(smRoot.bat.pct) ? Number(smRoot.bat.pct).toFixed(0) : ""
                unit: "%"
                tone: smRoot.win.graveInk[smRoot.grave]
                facts: !smRoot.bat ? "" : [String(smRoot.bat.status), smRoot.win.hasNum(smRoot.bat.etaSecs) ? (smRoot.bat.status === "Charging" ? qsTr("full in %1") : qsTr("%1 left")).arg(smRoot.win.durText(smRoot.bat.etaSecs)) : ""].filter(function (x) { return x.length; }).join(" · ")
                SmStats {
                    id: cellStats
                    room: "188.8 W"
                    also: draw.visible && drawStats.tight
                    SmStat {
                        label: qsTr("Energy")
                        value: smRoot.bat && smRoot.win.hasNum(smRoot.bat.energyWh) ? smRoot.bat.energyWh + " Wh" : "—"
                        sub: smRoot.bat && smRoot.win.hasNum(smRoot.bat.fullWh) ? qsTr("of %1 Wh").arg(smRoot.bat.fullWh) : ""
                    }
                    SmStat {
                        label: qsTr("Health")
                        value: smRoot.bat && smRoot.win.hasNum(smRoot.bat.healthPct) ? Number(smRoot.bat.healthPct).toFixed(0) + "%" : "—"
                        valueColor: smRoot.bat && smRoot.win.hasNum(smRoot.bat.healthPct) && Number(smRoot.bat.healthPct) < 70 ? smRoot.win.cWarmGlow : Theme.swaText
                        sub: smRoot.bat && smRoot.win.hasNum(smRoot.bat.designWh) ? qsTr("design %1 Wh").arg(smRoot.bat.designWh) : ""
                    }
                }
            }
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "bat", color: smRoot.win.cTeal, label: qsTr("Charge") }]
            }
            Item {
                visible: Theme.mxBleed
                Layout.fillWidth: true
                Layout.preferredHeight: keyRow.height          // as tall as its neighbour's key: the two graphs end level
                MbBar { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 6; trackH: 4; meter: true; value: smRoot.bat ? Number(smRoot.bat.pct) / 100 : 0; full: smRoot.grave === 2 }
            }
        }
        SmPanel {
            id: draw
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            title: qsTr("POWER DRAW")
            capMin: cell.visible ? cell.capNow : 0          // its neighbour carries a picture in its line: the two lines stand level
            note: qsTr("last %1").arg(smRoot.win.agoText(smRoot.win.rangeSecs))
            SmReading {
                px: Math.max(Theme.typePx(48), Math.min(Theme.typePx(88), Math.round(Math.min(draw.height * 0.2, draw.width * 0.17))))
                text: smRoot.win.hasNum(smRoot.drawW) ? smRoot.drawW.toFixed(smRoot.drawW < 100 ? 1 : 0) : ""
                unit: "W"
                room: "88.8"
                facts: smRoot.running ? qsTr("from the battery") : smRoot.drawn.map(function (p) { return p.label; }).join(" + ")
                SmStats {
                    id: drawStats
                    room: "188.8 W"
                    also: cell.visible && cellStats.tight
                    SmStat {
                        label: qsTr("Peak")
                        value: smRoot.spanDraw ? smRoot.spanDraw.peak.toFixed(1) + " W" : "—"
                        sub: smRoot.spanDraw && smRoot.spanDraw.n > 1 ? qsTr("avg %1").arg(smRoot.spanDraw.avg.toFixed(1) + " W") : ""
                    }
                    SmStat {
                        visible: smRoot.other !== null || smRoot.bat !== null
                        label: smRoot.other ? smRoot.other.short || smRoot.other.label : qsTr("Battery")
                        value: smRoot.other ? Number(smRoot.other.w).toFixed(1) + " W" : "—"
                        sub: smRoot.other ? (smRoot.other.key !== "batW" ? "" : smRoot.bat && smRoot.bat.status === "Charging" ? qsTr("charging") : qsTr("drawing")) : smRoot.bat ? (smRoot.bat.wattsReason || "") : ""
                    }
                }
            }
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: JSON.parse(smRoot.plan).map(function (p, i) { return { key: p.key, keys: p.keys, color: i === 0 ? smRoot.win.cWarmGlow : smRoot.win.cLav, label: p.label, fill: i === 0 }; })
                yMax: 0; floorMax: 10
                fmt: function (v) { return Number(v).toFixed(1) + " W"; }
                emptyText: !smRoot.bat && !smRoot.drawn.length ? qsTr("No readable power draw: the CPU energy counter is root-only.")
                           : smRoot.bat && smRoot.bat.status !== "Discharging" && !smRoot.win.hasNum(smRoot.win.power.packageW)
                           ? qsTr("No readable power draw right now: the battery is %1 (no current flowing) and the CPU energy counter is root-only.").arg(String(smRoot.bat.status).toLowerCase())
                           : qsTr("gathering…")
            }
            Flow {
                id: keyRow
                Layout.fillWidth: true
                spacing: Theme.s5
                Repeater {
                    model: smRoot.lines.length
                    SmLegend {
                        required property int index
                        readonly property var part: smRoot.lines[index] || ({})
                        win: smRoot.win; label: part.label || ""; value: smRoot.win.hasNum(part.w) ? Number(part.w).toFixed(1) + " W" : ""
                        swatch: index === 0 ? smRoot.win.cWarmGlow : smRoot.win.cLav; line: index
                    }
                }
            }
        }
    }
    SmPanel {
        Layout.fillWidth: true
        title: qsTr("Supply")
        GridLayout {
            Layout.fillWidth: true
            columns: 4
            rowSpacing: Theme.s4
            columnSpacing: Theme.s5
            uniformCellWidths: true
            SmStatCell { label: qsTr("Adapter"); value: smRoot.win.power.mains && smRoot.win.power.mains.length ? smRoot.win.power.mains.filter(function (m) { return m.online; }).map(function (m) { return m.name; }).join(", ") || qsTr("offline") : "—"
                sub: smRoot.win.power.mains && smRoot.win.power.mains.length ? smRoot.win.power.mains.map(function (m) { return m.name + (m.online ? qsTr(" online") : qsTr(" offline")); }).join(", ") : "" }
            SmStatCell { label: qsTr("Profile"); value: smRoot.win.nn(smRoot.win.power.profile); sub: smRoot.win.power.platformProfile ? qsTr("firmware: %1").arg(smRoot.win.power.platformProfile) : "" }
            SmStatCell { label: qsTr("CPU package"); value: smRoot.win.hasNum(smRoot.win.power.packageW) ? Number(smRoot.win.power.packageW).toFixed(1) + " W" : qsTr("unavailable"); sub: smRoot.win.hasNum(smRoot.win.power.packageW) ? "" : qsTr("energy counter is root-only") }
            SmStatCell { label: qsTr("CPU power cap"); value: smRoot.win.hasNum(smRoot.win.power.pl1W) ? smRoot.win.power.pl1W + " W" : "—"; sub: qsTr("sustained limit (PL1)") }
            SmStatCell { visible: smRoot.bat !== null; label: qsTr("Battery maker"); value: smRoot.bat ? [smRoot.bat.mfr, smRoot.bat.model].filter(function (x) { return !!x; }).join(" ") || "—" : "—" }
            SmStatCell { visible: smRoot.bat !== null; label: qsTr("Cycles"); value: smRoot.bat && smRoot.win.hasNum(smRoot.bat.cycles) && smRoot.bat.cycles > 0 ? String(smRoot.bat.cycles) : "—"; sub: smRoot.bat && smRoot.bat.tech ? String(smRoot.bat.tech) : "" }
            SmStatCell { visible: smRoot.bat !== null; label: qsTr("Voltage"); value: smRoot.bat && smRoot.win.hasNum(smRoot.bat.voltage) ? smRoot.bat.voltage + " V" : "—" }
        }
    }
}
