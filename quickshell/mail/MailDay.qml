// MailDay: today as one line, a point for every message of the open list at the hour it came, unread ones white, and
// where the day stands now (T-0264). Nothing is drawn that is not a message: a quiet day is a bare line.
//   rows   the open list's messages     now   ms, told by the window once a minute
pragma ComponentBehavior: Bound
import ".."
import "../MailLogic.js" as ML
import QtQuick

Item {
    id: md
    property var rows: []
    property real now: 0
    readonly property var marks: ML.dayMarks(md.rows, md.now)
    readonly property real at: ML.dayShare(md.now)
    implicitHeight: 34
    function px(v) { return Math.round(v * (md.width - 6)) + 3; }
    Rectangle { x: 0; y: 11; width: md.width; height: Theme.hair; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
    Rectangle { x: 0; y: 11; width: md.px(md.at); height: Theme.hair; color: Theme.wineGraph }
    Repeater {
        model: md.marks
        Rectangle {
            required property var modelData
            x: md.px(modelData.at) - width / 2; y: 11 - height / 2
            width: modelData.unread ? 7 : 5; height: width; radius: width / 2; antialiasing: true
            color: modelData.unread ? Theme.swaTextValue : Theme.wineGraph
        }
    }
    Rectangle { x: md.px(md.at); y: 4; width: Theme.hair; height: 14; color: Theme.swaTextValue }
    Repeater {
        model: 5
        MailText {
            required property int index
            readonly property real mid: index / 4 * md.width - implicitWidth / 2
            x: Math.max(0, Math.min(md.width - implicitWidth, mid)); y: 20
            text: Qt.formatTime(new Date(2026, 0, 1, index * 6 % 24, 0), Prefs.timeFmt.indexOf("h") >= 0 && Prefs.timeFmt.toLowerCase().indexOf("ap") >= 0 ? "h AP" : "HH")
            color: Theme.swaTextLabel; font.pixelSize: Theme.tMicro; elide: Text.ElideNone
        }
    }
}
