// INSTRUMENT · Clock — the v2 widget face (redesign 2026-11-25). A caps head,
// 48 px tabular time, the date, a 60-pip minute bar and the next reminder.
// A VIEW: reads the clock chip's `now` / `nextUp`; no poller, no animation.
// Everything below is minute-level, so it repaints once a minute.
import QtQuick
import QtQuick.Layouts
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: wi.implicitHeight

    readonly property date now: host ? host.now : new Date()
    readonly property int hh: now.getHours()
    readonly property int mm: now.getMinutes()
    readonly property bool h24: Prefs.clock24h
    readonly property string hhmm: Qt.formatTime(new Date(2000, 0, 1, hh, mm), h24 ? "HH:mm" : "h:mm")
    readonly property string ampm: h24 ? "" : (hh < 12 ? "AM" : "PM")
    readonly property string dateLine: Qt.formatDate(now, "dddd · d MMMM")
    readonly property var nextUp: host ? host.nextUp : null

    WidgetInst {
        id: wi
        anchors.fill: parent
        head: qsTr("Clock")
        Row {
            spacing: Theme.s4
            Layout.fillWidth: true
            SetNum { text: face.hhmm; size: 48; lineHeight: 48 }
            Text {
                renderType: Theme.textCrisp
                visible: face.ampm !== ""
                text: face.ampm
                anchors.baseline: parent.children[0].bottom
                anchors.baselineOffset: -6
                font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(12); font.weight: Font.DemiBold
                color: FaceKit.instDim
            }
        }
        Text {
            renderType: Theme.textCrisp
            text: face.dateLine.toUpperCase()
            font.family: FaceKit.fNum; font.pixelSize: Theme.instTLabel; font.weight: Font.DemiBold
            font.letterSpacing: 1.6
            color: FaceKit.instMuted
        }
        SetPips { Layout.fillWidth: true; count: 60; frac: (face.mm + 1) / 60; ticks: true }
        InstNext {
            Layout.fillWidth: true
            visible: face.nextUp !== null
            icon: "cal"; caption: qsTr("Next")
            title: face.nextUp ? face.nextUp.text : ""
            value: face.nextUp ? Qt.formatTime(new Date(face.nextUp.ts), Prefs.timeFmt) : ""
        }
    }
}
