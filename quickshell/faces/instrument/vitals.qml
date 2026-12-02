// INSTRUMENT · Vitals — two load rings (CPU, RAM), GPU / disk readouts and
// temperature + network pips. A VIEW over host.sys; nothing animates.
import QtQuick
import QtQuick.Layouts
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: wi.implicitHeight

    readonly property var sy: host ? host.sys : null
    readonly property int cpu: sy ? sy.cpuPercent : 0
    readonly property int mem: sy ? sy.memPercent : 0
    readonly property int gpu: sy ? sy.gpuPercent : 0
    readonly property int disk: sy ? sy.diskPercent : 0
    readonly property bool hasGpu: sy ? sy.hasGpu === true : false
    readonly property bool hasTemp: sy ? sy.hasTemp === true : false
    readonly property int tempC: sy ? sy.tempC : 0
    readonly property real netK: sy ? FaceKit.netKBps(sy.netText) : 0
    readonly property bool band: sy ? FaceKit.inBand(sy) : true
    readonly property bool hasBat: sy ? sy.hasBattery === true : false
    readonly property var ro: {
        var r = [];
        if (hasGpu) r.push({ label: qsTr("GPU"), value: String(gpu), unit: "%", level: FaceKit.lvLoad(gpu) });
        r.push({ label: qsTr("Disk"), value: String(disk), unit: "%", level: FaceKit.lvLoad(disk) });
        if (hasBat) r.push({ label: qsTr("Batt"), value: String(sy.batteryPercent), unit: "%",
                             level: FaceKit.lvBat(sy.batteryPercent, sy.batteryCharging) });
        return r;
    }

    WidgetInst {
        id: wi
        anchors.fill: parent
        head: qsTr("Vitals")
        pill: face.band ? qsTr("Live") : qsTr("Check")
        level: face.band ? 0 : 1

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s6
            SetRing { Layout.preferredWidth: size; Layout.preferredHeight: size; size: 72
                frac: face.cpu / 100; hot: face.cpu >= 90; value: String(face.cpu); unit: "CPU" }
            SetRing { Layout.preferredWidth: size; Layout.preferredHeight: size; size: 72
                frac: face.mem / 100; hot: face.mem >= 90; value: String(face.mem); unit: "RAM" }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s6
                Repeater {
                    model: face.ro
                    delegate: SetReadout {
                        required property var modelData
                        label: modelData.label; value: modelData.value
                        unit: modelData.unit; level: modelData.level
                    }
                }
            }
        }
        Repeater {
            model: face.hasTemp ? [{ k: qsTr("Temp"), f: face.tempC / 100, t: face.tempC + " °C", h: face.tempC >= 85 }]
                                : []
            delegate: Item {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 24
                Text { renderType: Theme.textCrisp; text: modelData.k.toUpperCase(); width: 48; height: 24; verticalAlignment: Text.AlignVCenter
                    font.family: FaceKit.fNum; font.pixelSize: Theme.instTLabel; font.weight: Font.DemiBold
                    font.letterSpacing: 1.6; color: FaceKit.instDim }
                SetPips { x: 56; width: parent.width - 56 - 64; anchors.verticalCenter: parent.verticalCenter
                    frac: modelData.f; hot: modelData.h }
                Text { renderType: Theme.textCrisp; anchors.right: parent.right; width: 56; height: 24; horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter; text: modelData.t
                    font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(12); color: FaceKit.text }
            }
        }
        Item {
            Layout.fillWidth: true
            implicitHeight: 24
            Text { renderType: Theme.textCrisp; text: qsTr("NET"); width: 48; height: 24; verticalAlignment: Text.AlignVCenter
                font.family: FaceKit.fNum; font.pixelSize: Theme.instTLabel; font.weight: Font.DemiBold
                font.letterSpacing: 1.6; color: FaceKit.instDim }
            SetPips { x: 56; width: parent.width - 56 - 64; anchors.verticalCenter: parent.verticalCenter
                frac: face.sy ? face.sy.netPercent / 100 : 0 }
            Text { renderType: Theme.textCrisp; anchors.right: parent.right; width: 56; height: 24; horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignVCenter; text: face.sy ? face.sy.netText : "—"
                font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(12); color: FaceKit.text }
        }
    }
}
