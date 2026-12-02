// INSTRUMENT · Weather — hinted sky icon, 48 px temperature, condition, H/L,
// readouts (feels, sunrise, sunset). A VIEW over the weather chip's cache read.
import QtQuick
import QtQuick.Layouts
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: wi.implicitHeight

    readonly property bool hasData: host ? host.hasData === true : false
    readonly property real temp: host ? FaceKit.wxTemp(host.big) : NaN
    readonly property string sky: host ? FaceKit.wxSky(host.cond) : "clear"
    readonly property string sub: host ? host.sub : ""
    readonly property real hi: FaceKit.wxHi(sub)
    readonly property real lo: FaceKit.wxLo(sub)
    readonly property real feels: FaceKit.wxFeels(sub)
    readonly property string place: FaceKit.wxPlace(sub)
    readonly property bool hasSun: host ? host.hasSun === true : false
    readonly property string iconName: sky === "cloudy" ? "cloud" : sky
    function sunRo(label, mins) {
        var t = host.hhmm(mins);
        var m = t.match(/^(.*?)\s*(AM|PM)$/i);
        return m ? { label: label, value: m[1], unit: m[2].toUpperCase() } : { label: label, value: t };
    }
    readonly property var ro: {
        var r = [];
        if (!isNaN(feels)) r.push({ label: qsTr("Feels"), value: String(feels), unit: "°" });
        if (hasSun) {
            r.push(sunRo(qsTr("Rise"), host.sunriseMin));
            r.push(sunRo(qsTr("Set"), host.sunsetMin));
        }
        return r;
    }

    WidgetInst {
        id: wi
        anchors.fill: parent
        head: qsTr("Weather")
        pill: face.hasData ? (face.place !== "" ? face.place : qsTr("Live")) : qsTr("No data")
        level: face.hasData ? 0 : -1

        RowLayout {
            Layout.fillWidth: true
            visible: face.hasData
            spacing: Theme.s5
            NyxIcon { name: face.iconName; size: 24; color: FaceKit.instAcc }
            SetNum { text: isNaN(face.temp) ? "—" : face.temp + "°"; size: 48; lineHeight: 48 }
            Item { Layout.fillWidth: true; implicitHeight: 1 }
            ColumnLayout {
                spacing: Theme.s4
                Text { renderType: Theme.textCrisp; Layout.alignment: Qt.AlignRight
                    text: face.host ? FaceKit.wxWord(face.host.cond).toUpperCase() : ""
                    font.family: FaceKit.fNum; font.pixelSize: Theme.instTLabel; font.weight: Font.DemiBold
                    font.letterSpacing: 1.6; color: FaceKit.instMuted }
                Text { renderType: Theme.textCrisp; Layout.alignment: Qt.AlignRight
                    visible: !isNaN(face.hi) && !isNaN(face.lo)
                    text: "H " + face.hi + " · L " + face.lo
                    font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(12); color: FaceKit.instMuted }
            }
        }
        Flow {
            Layout.fillWidth: true
            visible: face.hasData && face.ro.length > 0
            spacing: Theme.s6
            Repeater {
                model: face.ro
                delegate: SetReadout {
                    required property var modelData
                    label: modelData.label; value: modelData.value
                    unit: modelData.unit === undefined ? "" : modelData.unit
                }
            }
        }
        Text {
            renderType: Theme.textCrisp
            visible: !face.hasData
            text: qsTr("No weather yet. It appears once the lock-screen weather cache has been written.")
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.family: FaceKit.fUi; font.pixelSize: Theme.typePx(12); color: FaceKit.instDim
        }
    }
}
