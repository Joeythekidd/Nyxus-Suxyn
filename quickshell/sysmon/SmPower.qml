import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═══ POWER ═══════════════════════════════════════════════
ColumnLayout {
    id: smRoot
    required property var win
    anchors.fill: parent
    visible: win.tab === "Power"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Power")
        sub: (win.power.onAc === true ? qsTr("plugged in") : win.power.onAc === false ? qsTr("on battery") : "—")
             + (win.bat ? " · " + win.pctInt(win.bat.pct) + " · " + win.bat.status : "")
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        spacing: Theme.s3
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            title: qsTr("BATTERY")
            note: win.bat ? (win.bat.model ? win.bat.model : win.bat.name) : qsTr("no battery")
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s6
                visible: !!win.bat
                Text {
                    text: win.bat ? win.pctInt(win.bat.pct) : "—"
                    color: win.bat && Number(win.bat.pct) <= win.battAlert && win.bat.status === "Discharging" ? win.cHot : Theme.swaText
                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tDisplay + 6; font.weight: Theme.swaHeroW(Font.DemiBold)
                    renderType: Theme.textCrisp
                }
                ColumnLayout {
                    spacing: 2
                    Text { text: win.bat ? win.bat.status : ""; color: win.cTeal; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                    Text {
                        text: win.bat && win.hasNum(win.bat.etaSecs) ? (win.bat.status === "Charging" ? qsTr("full in %1") : qsTr("%1 left")).arg(win.durText(win.bat.etaSecs))
                              : win.bat ? (win.bat.wattsReason || "") : ""
                        color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                    }
                }
                Item { Layout.fillWidth: true }
            }
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "bat", color: win.cTeal, label: qsTr("Charge") }]
                emptyText: win.bat ? qsTr("gathering…") : qsTr("no battery in this machine")
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 4
                rowSpacing: Theme.s3
                columnSpacing: Theme.s4
                visible: !!win.bat
                SmStatCell { label: qsTr("Rate"); value: win.hasNum(win.batWatts) ? win.batWatts.toFixed(1) + " W" : "—"; sub: win.bat && !win.hasNum(win.batWatts) ? (win.bat.wattsReason || "") : (win.bat && win.bat.status === "Charging" ? qsTr("charging") : qsTr("drawing")); valueColor: win.cWarmGlow }
                SmStatCell { label: qsTr("Energy"); value: win.bat && win.hasNum(win.bat.energyWh) ? win.bat.energyWh + " Wh" : "—"; sub: win.bat && win.hasNum(win.bat.fullWh) ? qsTr("of %1 Wh").arg(win.bat.fullWh) : "" }
                SmStatCell { label: qsTr("Health"); value: win.bat && win.hasNum(win.bat.healthPct) ? win.bat.healthPct + "%" : "—"; sub: win.bat && win.hasNum(win.bat.designWh) ? qsTr("design %1 Wh").arg(win.bat.designWh) : ""; valueColor: win.bat && Number(win.bat.healthPct) < 70 ? win.cWarmGlow : Theme.swaText }
                SmStatCell { label: qsTr("Cycles"); value: win.bat && win.hasNum(win.bat.cycles) && win.bat.cycles > 0 ? String(win.bat.cycles) : "—"; sub: win.bat && win.bat.tech ? win.bat.tech + (win.hasNum(win.bat.voltage) ? " · " + win.bat.voltage + " V" : "") : "" }
            }
        }
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 2
            title: qsTr("POWER DRAW")
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "batW", color: win.cWarmGlow, label: qsTr("Battery") }].concat(win.gpus.filter(function (g) { return g.vendor === "nvidia"; }).map(function (g) { return { key: "gp:" + win.gid(g), color: win.cLav, label: qsTr("NVIDIA GPU"), fill: false }; }))
                        .concat([{ key: "pkgW", color: win.cWarm, label: qsTr("CPU package"), fill: false }])
                yMax: 0; floorMax: 10
                fmt: function (v) { return Number(v).toFixed(1) + " W"; }
                emptyText: win.bat && win.bat.status !== "Discharging" && !win.hasNum(win.power.packageW)
                           ? qsTr("No readable power draw right now: the battery is %1 (no current flowing) and the CPU energy counter is root-only.").arg(String(win.bat.status).toLowerCase())
                           : qsTr("gathering…")
            }
            SmInfoLine { label: qsTr("Adapter"); value: win.power.mains && win.power.mains.length ? win.power.mains.map(function (m) { return m.name + (m.online ? qsTr(" online") : qsTr(" offline")); }).join(", ") : "—" }
            SmInfoLine { label: qsTr("Profile"); value: win.nn(win.power.profile); sub: win.power.platformProfile ? qsTr("firmware: %1").arg(win.power.platformProfile) : "" }
            SmInfoLine { label: qsTr("CPU power cap"); value: win.hasNum(win.power.pl1W) ? win.power.pl1W + " W" : "—"; sub: qsTr("sustained limit (PL1)") }
            SmInfoLine { label: qsTr("CPU package"); value: win.hasNum(win.power.packageW) ? Number(win.power.packageW).toFixed(1) + " W" : qsTr("unavailable"); sub: win.hasNum(win.power.packageW) ? "" : qsTr("energy counter is root-only") }
            SmInfoLine { label: qsTr("Battery maker"); value: win.bat ? [win.bat.mfr, win.bat.model].filter(function (x) { return !!x; }).join(" ") || "—" : "—" }
        }
    }
}
