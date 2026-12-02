import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═══ THERMAL ═════════════════════════════════════════════
ColumnLayout {
    id: smRoot
    required property var win
    anchors.fill: parent
    visible: win.tab === "Thermal"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Thermal")
        sub: win.hottest ? qsTr("hottest: %1 at %2").arg(win.hottest.name).arg(win.tempText(win.hottest.c)) : "—"
        subColor: win.hottest && Number(win.hottest.c) >= win.tempAlert ? win.cHot : FaceKit.instDim
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        spacing: Theme.s3
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            title: qsTr("TEMPERATURES")
            trailing: [
                SmLegend { win: smRoot.win; label: qsTr("CPU"); value: win.tempText(win.cpuTempC); swatch: win.cWarmGlow },
                SmLegend { win: smRoot.win; label: qsTr("Hottest"); value: win.hottest ? win.tempText(win.hottest.c) : "—"; swatch: win.cWarm }
            ]
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "cpuT", color: win.cWarmGlow, label: qsTr("CPU") }, { key: "hot", color: win.cWarm, label: qsTr("Hottest"), fill: false }].concat(win.gpus.filter(function (g) { return win.hasNum(g.tempC); }).map(function (g) { return { key: "gt:" + win.gid(g), color: win.cLav, label: qsTr("GPU"), fill: false }; }))
                yMax: 100
                fmt: function (v) { return Math.round(v) + " °C"; }
            }
        }
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            title: qsTr("FANS")
            note: win.fanList.length ? qsTr("%1 tachometers").arg(win.fanList.length) : qsTr("none readable")
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: win.fanList.slice(0, 4).map(function (f, i) { return { key: "fan:" + f.id, color: [win.cWarm, win.cWarmGlow, win.cWarmDeep, win.cLav][i], label: f.label || qsTr("Fan %1").arg(String(f.id).replace("fan", "")), fill: i === 0 }; })
                yMax: 0; floorMax: 2000
                fmt: function (v) { return Math.round(v) + " rpm"; }
                emptyText: win.fans.reason || qsTr("gathering…")
            }
            Repeater {
                model: win.fanList
                SmMeter {
                    required property var modelData
                    label: modelData.label || qsTr("Fan %1").arg(String(modelData.id).replace("fan", ""))
                    value: modelData.rpm / Math.max(1, modelData.maxRpm || 9000)
                    readout: modelData.rpm > 0 ? modelData.rpm + " rpm" : qsTr("stopped")
                    labelW: 70
                    useOverride: true
                    overrideColor: modelData.maxRpm && modelData.rpm / modelData.maxRpm >= 0.9 ? win.cHot : win.cWarm
                }
            }
        }
    }
    SmPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 4
        title: qsTr("SENSORS")
        note: win.temps.sensors ? qsTr("%1 readings · alert at %2 °C").arg(win.temps.sensors.length).arg(win.tempAlert) : "—"
        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: sensGrid.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            GridLayout {
                id: sensGrid
                width: parent.width
                columns: 2
                rowSpacing: Theme.s2
                columnSpacing: Theme.s7
                Repeater {
                    model: win.temps.sensors || []
                    SmMeter {
                        required property var modelData
                        label: String(modelData.chip) + " · " + String(modelData.label)
                        value: win.hasNum(modelData.c) ? Math.min(1, Number(modelData.c) / 100) : 0
                        readout: win.tempText(modelData.c)
                        labelW: 170
                        readW: 60
                        useOverride: true
                        overrideColor: win.tempColor(modelData.c)
                    }
                }
            }
        }
    }
}
