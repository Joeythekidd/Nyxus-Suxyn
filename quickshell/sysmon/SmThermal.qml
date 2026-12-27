pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

// ═══ THERMAL ═════════════════════════════════════════════
// T-0218: the page opens on its one large reading, the hottest thing in the machine, with the processor, the graphics
// and the alert limit beside it; the fans have a card of the same make. Below, every sensor as the system's meter with a
// mark where the limit stands: the part of the machine it belongs to first, its own name after it.
ColumnLayout {
    id: smRoot
    required property var win
    readonly property var hot: smRoot.win.hottest
    readonly property bool has: smRoot.hot !== null && smRoot.win.hasNum(smRoot.hot.c)
    readonly property bool over: smRoot.has && Number(smRoot.hot.c) >= smRoot.win.tempAlert
    readonly property var spanHot: { if (!smRoot.visible) return null; var _r = smRoot.win.histRev; return smRoot.win.spanOf("hot"); }
    readonly property var spanCpu: { if (!smRoot.visible) return null; var _r = smRoot.win.histRev; return smRoot.win.spanOf("cpuT"); }
    // the warmest graphics card that tells its heat, and the fastest fan
    readonly property var warmGpu: {
        var g = smRoot.win.gpus, best = null, i;
        for (i = 0; i < g.length; i++) if (smRoot.win.hasNum(g[i].tempC) && (!best || Number(g[i].tempC) > Number(best.tempC))) best = g[i];
        return best;
    }
    readonly property var topFan: {
        var f = smRoot.win.fanList, best = null, i;
        for (i = 0; i < f.length; i++) if (!best || Number(f[i].rpm) > Number(best.rpm)) best = f[i];
        return best;
    }
    function fanName(f) { return f.label || qsTr("Fan %1").arg(String(f.id).replace("fan", "")); }
    function fanShare(f) { return f.rpm / Math.max(1, f.maxRpm || 9000); }
    anchors.fill: parent
    visible: win.tab === "Thermal"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Thermal")
        sub: smRoot.has ? qsTr("hottest: %1 at %2").arg(smRoot.hot.name).arg(smRoot.win.tempText(smRoot.hot.c)) : (smRoot.win.temps.hottestReason || "—")   // T-0145: no sensor read says why
        subColor: smRoot.over ? smRoot.win.cHot : FaceKit.instDim
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 200
        spacing: Theme.s3
        SmPanel {
            id: temps
            Layout.fillHeight: true
            Layout.preferredWidth: 5
            title: qsTr("TEMPERATURES")
            level: smRoot.over ? 2 : 0
            trailing: [
                SmLegend { win: smRoot.win; label: qsTr("Hottest"); value: smRoot.has ? smRoot.win.tempText(smRoot.hot.c) : "—"; swatch: smRoot.win.cWarm; line: 0; brief: temps.brief },
                SmLegend { win: smRoot.win; label: qsTr("CPU"); value: smRoot.win.tempText(smRoot.win.cpuTempC); swatch: smRoot.win.cWarmGlow; line: 1; brief: temps.brief },
                SmLegend { visible: smRoot.warmGpu !== null; win: smRoot.win; label: qsTr("GPU"); value: smRoot.warmGpu ? smRoot.win.tempText(smRoot.warmGpu.tempC) : ""; swatch: smRoot.win.cLav; line: 2; brief: temps.brief }
            ]
            SmReading {
                id: heat
                px: Math.max(Theme.typePx(48), Math.min(Theme.typePx(84), Math.round(Math.min(temps.height * 0.22, temps.width * 0.14))))
                text: smRoot.has ? Number(smRoot.hot.c).toFixed(0) : ""
                unit: "°C"
                tone: smRoot.over ? smRoot.win.cHot : Theme.swaText
                facts: smRoot.has ? String(smRoot.hot.name) : (smRoot.win.temps.hottestReason || "")
                SmStats {
                    room: "88 °C"
                    SmStat {
                        label: qsTr("Peak")
                        value: smRoot.spanHot ? smRoot.win.tempText(smRoot.spanHot.peak) : "—"
                        sub: smRoot.spanHot && smRoot.spanHot.n > 1 ? qsTr("avg %1").arg(smRoot.win.tempText(smRoot.spanHot.avg)) : ""
                    }
                    SmStat {
                        label: qsTr("CPU")
                        value: smRoot.win.tempText(smRoot.win.cpuTempC)
                        sub: smRoot.spanCpu && smRoot.spanCpu.n > 1 ? qsTr("peak %1").arg(smRoot.win.tempText(smRoot.spanCpu.peak)) : ""
                    }
                    SmStat {
                        label: qsTr("Alert at")
                        value: smRoot.win.tempText(smRoot.win.tempAlert)
                        sub: smRoot.has && !smRoot.over ? qsTr("%1 below").arg(Math.max(0, Math.round(smRoot.win.tempAlert - Number(smRoot.hot.c))) + "°") : ""
                    }
                }
            }
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "hot", color: smRoot.win.cWarm, label: qsTr("Hottest") }, { key: "cpuT", color: smRoot.win.cWarmGlow, label: qsTr("CPU"), fill: false }].concat(smRoot.win.gpus.filter(function (g) { return smRoot.win.hasNum(g.tempC); }).map(function (g) { return { key: "gt:" + smRoot.win.gid(g), color: smRoot.win.cLav, label: qsTr("GPU"), fill: false }; }))
                yMax: 100
                fmt: function (v) { return Math.round(v) + " °C"; }
            }
        }
        // a machine whose fans tell nothing has no card for them: the sensors' line says so, and the heat has the width
        SmPanel {
            id: fans
            visible: smRoot.win.fanList.length > 0
            Layout.fillHeight: true
            Layout.preferredWidth: 4
            title: qsTr("FANS")
            note: qsTr("%1 tachometers").arg(smRoot.win.fanList.length)
            SmReading {
                visible: smRoot.topFan !== null
                Layout.minimumHeight: heat.implicitHeight          // the two graphs start level
                px: Math.max(Theme.typePx(40), Math.min(Theme.typePx(64), Math.round(Math.min(fans.height * 0.18, fans.width * 0.12))))
                text: smRoot.topFan ? String(Math.round(smRoot.topFan.rpm)) : ""
                unit: "rpm"
                room: "8888"
                tone: smRoot.topFan && smRoot.topFan.maxRpm && smRoot.fanShare(smRoot.topFan) >= 0.9 ? Theme.lmHot : Theme.swaText
                facts: smRoot.topFan ? smRoot.fanName(smRoot.topFan) : ""
            }
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: smRoot.win.fanList.slice(0, 4).map(function (f, i) { return { key: "fan:" + f.id, color: [smRoot.win.cWarm, smRoot.win.cWarmGlow, smRoot.win.cWarmDeep, smRoot.win.cLav][i], label: smRoot.fanName(f), fill: i === 0 }; })
                yMax: 0; floorMax: 2000
                fmt: function (v) { return v >= 10000 ? Math.round(v / 1000) + "k rpm" : Math.round(v) + " rpm"; }       // "10000 rpm" is wider than the scale beside the graph
                emptyText: smRoot.win.fans.reason || qsTr("gathering…")
            }
            Repeater {
                model: smRoot.win.fanList
                SmGauge {
                    id: fan
                    required property var modelData
                    win: smRoot.win
                    name: smRoot.fanName(fan.modelData)
                    nameW: 104
                    value: smRoot.fanShare(fan.modelData)
                    reading: fan.modelData.rpm > 0 ? fan.modelData.rpm + " rpm" : qsTr("stopped")
                    readW: 60
                    level: fan.modelData.maxRpm && smRoot.fanShare(fan.modelData) >= 0.9 ? 1 : 0
                }
            }
        }
    }
    SmPanel {
        id: sensors
        scroll: sensList
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(sensors.implicitHeight, Math.round(smRoot.height * 0.44))          // as tall as its rows; past that it scrolls
        title: qsTr("SENSORS")
        note: [smRoot.win.temps.sensors && smRoot.win.temps.sensors.length ? qsTr("%1 readings · alert at %2 °C").arg(smRoot.win.temps.sensors.length).arg(smRoot.win.tempAlert) : "",
               smRoot.win.fanList.length ? "" : smRoot.win.fans.reason || qsTr("no fan tells its speed")].filter(function (x) { return x.length; }).join(" · ")
        Text {
            visible: !smRoot.win.temps.sensors || smRoot.win.temps.sensors.length === 0
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: smRoot.win.temps.reason || qsTr("no reading")
            color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
        }
        Flickable {
            id: sensList
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: sensGrid.implicitHeight
            clip: true
            contentWidth: width
            contentHeight: sensGrid.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            GridLayout {
                id: sensGrid
                width: parent.width
                columns: 2
                rowSpacing: Theme.s4
                columnSpacing: Theme.s8
                Repeater {
                    model: smRoot.win.temps.sensors || []
                    SmGauge {
                        id: sens
                        required property var modelData
                        win: smRoot.win
                        name: smRoot.win.partOf(sens.modelData.chip, sens.modelData.label)
                        nameW: 56
                        detail: String(sens.modelData.chip) + " · " + String(sens.modelData.label)
                        detailW: Math.max(40, Math.min(Theme.typePx(130), Math.round((sensGrid.width - sensGrid.columnSpacing) / 2) - Theme.typePx(100) - 3 * Theme.s4 - 64))          // what the name, the figure and a meter of 64 leave
                        value: smRoot.win.hasNum(sens.modelData.c) ? Math.min(1, Number(sens.modelData.c) / 100) : 0
                        limit: smRoot.win.tempAlert / 100
                        reading: smRoot.win.tempText(sens.modelData.c)
                        readW: 44
                        level: !smRoot.win.hasNum(sens.modelData.c) ? 0 : Number(sens.modelData.c) >= smRoot.win.tempAlert ? 2 : Number(sens.modelData.c) >= Math.min(75, smRoot.win.tempAlert - 10) ? 1 : 0
                    }
                }
            }
        }
    }
}
