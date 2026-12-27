// WatchFace.qml - the Clock card's analog stage (clock-dial-1211): the round watch (WatchDial) with everything the
// digital face said, set round it so nothing is lost:
//   the four corners the round dial leaves free   week / day of the year (top), sunrise / sunset (foot)
//   under the dial                                the long date in spaced caps (as the digital plate had it), then
//                                                 the place, how much of today has gone, the days left this year
// On the dial itself: the date (window at 3), AM / PM and the daylight (the 24 h sub-dial at 9), the moon (at 6).
// The host hands in strings it already makes; this file reads no singleton but Theme and starts nothing.
pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: wf
    property int sz: 1                         // 0 small, 1 medium, 2 large
    property string dateLong: ""               // "FRIDAY 11 DECEMBER"
    property string timeText: ""               // for assistive tech: "3:43 AM"
    property string place: ""
    property var yearFacts: []                 // [{ label: "Week", value: "50" }, { "Day", "345" }, { "Days left", "20" }]
    property real dayFrac: 0
    property var daylight: null                // { rise: "Sunrise 7:53 AM", set: "Sunset 5:00 PM", riseMin, setMin }
    property alias running: dial.running
    property alias idle: dial.idle
    property alias seconds: dial.seconds
    property alias freezeMs: dial.freezeMs
    property bool mx: false                    // THEME MASTER: the text rungs are soft white (t2 / t3)

    readonly property int dia: wf.sz === 2 ? 276 : (wf.sz === 0 ? 196 : 236)
    readonly property string caption: {
        var bits = [];
        if (wf.place !== "") bits.push(wf.place);
        bits.push(qsTr("%1% of today").arg(Math.round(wf.dayFrac * 100)));
        if (wf.yearFacts.length > 2) bits.push(wf.yearFacts[2].value + " " + String(wf.yearFacts[2].label).toLowerCase());
        return bits.join("  ·  ");
    }
    implicitHeight: wf.dia + 10 + 14 + 4 + 16
    Accessible.role: Accessible.Clock
    Accessible.name: [wf.timeText, wf.dateLong].filter(function (s) { return s !== ""; }).join(", ")

    component Corner: Text {
        textFormat: Text.PlainText
        renderType: Theme.textCrisp
        color: wf.mx ? Theme.mxT2 : Theme.textLabel
        font.family: Theme.fUi; font.pixelSize: Theme.tCaption
        lineHeightMode: Text.FixedHeight; lineHeight: 14
    }
    Corner { x: 0; y: 0; visible: wf.yearFacts.length > 0; text: wf.yearFacts.length > 0 ? wf.yearFacts[0].label + " " + wf.yearFacts[0].value : "" }
    Corner { x: wf.width - width; y: 0; visible: wf.yearFacts.length > 1; text: wf.yearFacts.length > 1 ? wf.yearFacts[1].label + " " + wf.yearFacts[1].value : "" }
    Corner { x: 0; y: wf.dia - 14; visible: wf.daylight !== null; text: wf.daylight ? wf.daylight.rise : "" }
    Corner { x: wf.width - width; y: wf.dia - 14; visible: wf.daylight !== null; text: wf.daylight ? wf.daylight.set : "" }

    WatchDial {
        id: dial
        mx: wf.mx
        x: Math.round((wf.width - wf.dia) / 2); y: 0
        width: wf.dia; height: wf.dia
        daylight: wf.daylight
    }

    Text {
        id: dateLine
        x: Math.round((wf.width - width) / 2); y: wf.dia + 10
        textFormat: Text.PlainText; renderType: Theme.textCrisp
        text: wf.dateLong.toUpperCase().replace(/ (\d+) /, "  ·  $1 ")
        color: wf.mx ? Theme.mxT2 : Theme.platinum; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold
        font.letterSpacing: 2.6; lineHeightMode: Text.FixedHeight; lineHeight: 14
    }
    Text {
        x: Math.round((wf.width - width) / 2); y: dateLine.y + 14 + 4
        width: Math.min(implicitWidth, wf.width); elide: Text.ElideRight
        textFormat: Text.PlainText; renderType: Theme.textCrisp
        text: wf.caption
        color: wf.mx ? Theme.mxT3 : Theme.textLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
        lineHeightMode: Text.FixedHeight; lineHeight: 16
    }
}
