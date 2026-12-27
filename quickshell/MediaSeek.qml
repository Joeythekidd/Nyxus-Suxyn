pragma ComponentBehavior: Bound
// MediaSeek: how far the song is (T-0258): a plain, true line. Rest the pointer on it and it says when that is, and what is
// sung there; drag it, or turn the wheel for five seconds. A song without a known length has no line to drag.
import QtQuick
import "MediaLib.js" as ML

Item {
    id: seek
    property var app
    property bool big: false                  // the one on Now Playing
    property var wordsAt: null                // function (seconds) -> the line sung there
    readonly property bool live: seek.app.lenSec > 0
    property bool dragging: false
    property real at: 0
    readonly property bool peek: seek.live && (area.containsMouse || seek.dragging)
    readonly property real atSec: seek.at * seek.app.lenSec
    readonly property string words: seek.peek && seek.wordsAt ? String(seek.wordsAt(seek.atSec) || "") : ""
    readonly property int timeW: seek.app.lenSec >= 3600 ? 62 : 46
    implicitHeight: 24
    Accessible.role: Accessible.Slider
    Accessible.name: qsTr("Position in the song")
    Accessible.description: ML.fmtTime(seek.app.posSec)

    component Time: Text {
        width: seek.timeW
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: seek.big ? Theme.tHead : Theme.tBody
        renderType: Theme.textCrisp
    }
    Time { text: ML.fmtTime(seek.dragging ? seek.atSec : seek.app.posSec); color: Theme.swaT1; horizontalAlignment: seek.big ? Text.AlignLeft : Text.AlignRight }
    Time {
        anchors.right: parent.right
        horizontalAlignment: seek.big ? Text.AlignRight : Text.AlignLeft
        text: seek.app.curTrack && seek.app.curTrack.stream ? qsTr("LIVE") : seek.live ? ML.fmtTime(seek.app.lenSec) : "–:––"
        color: Theme.swaT2
    }
    Item {
        id: line
        x: seek.timeW + (seek.big ? 0 : Theme.s5); width: parent.width - 2 * x; height: parent.height
        MbBar {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            track: Theme.soften(Theme.swaW, 0.2)
            value: seek.live ? (seek.dragging ? seek.at : seek.app.progress) : 0
            knob: seek.live
            knobD: seek.dragging ? 15 : seek.peek ? 13 : seek.big ? 11 : 9
            trackH: seek.big ? 4 : 3
        }
        Rectangle { visible: seek.peek && !seek.dragging; x: Math.round(seek.at * parent.width - 1); anchors.verticalCenter: parent.verticalCenter; width: 2; height: 12; radius: 1; color: Theme.soften(Theme.swaW, 0.85) }
        Rectangle {
            z: 20
            visible: opacity > 0
            opacity: seek.peek ? 1 : 0
            width: Math.min(line.width, tip.implicitWidth + 2 * Theme.s5); height: 28; radius: 14
            x: Math.max(0, Math.min(line.width - width, seek.at * line.width - width / 2))
            y: -height - 2
            antialiasing: true
            color: Theme.soften(Theme.swaOnyx, 0.92)
            border.width: 1; border.color: Theme.wineLine
            Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
            Row {
                id: tip
                x: Theme.s5
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s4
                Text { id: when; textFormat: Text.PlainText; text: ML.fmtTime(seek.atSec); color: Theme.swaW; font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                Text { visible: seek.words.length > 0; width: Math.min(implicitWidth, line.width - when.implicitWidth - 3 * Theme.s5); textFormat: Text.PlainText; text: seek.words; color: Theme.swaT1; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp }
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            enabled: seek.live
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            function part(mx) { return Math.max(0, Math.min(1, mx / Math.max(1, width))); }
            onPressed: function (m) { seek.at = area.part(m.x); seek.dragging = true; }
            onPositionChanged: function (m) { seek.at = area.part(m.x); }
            onReleased: function (m) { seek.dragging = false; seek.app.seekFrac(area.part(m.x)); }
            onCanceled: seek.dragging = false
            onWheel: function (w) { seek.app.seekBy(w.angleDelta.y > 0 ? 5 : -5); }
        }
    }
}
