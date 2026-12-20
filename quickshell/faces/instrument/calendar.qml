// INSTRUMENT · Calendar — a Monday-first month strip: seven caps weekday
// heads, the current and next week, a lit chamfered cell on today, a 4 px
// bar under days with reminders, and the next agenda line. A VIEW; static.
import QtQuick
import QtQuick.Layouts
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: wi.implicitHeight

    readonly property date today: host ? host.today : new Date()
    readonly property var agenda: host && host.agenda ? host.agenda : []
    readonly property string holidays: host && host.holidayNames ? host.holidayNames : ""
    readonly property int yr: today.getFullYear()
    readonly property int mo: today.getMonth()
    readonly property int td: today.getDate()
    // Monday of this week, then 14 days (two weeks) at 24 px a row
    readonly property date start: new Date(yr, mo, td - ((today.getDay() + 6) % 7))
    readonly property int todayIdx: Math.round((new Date(yr, mo, td) - start) / 86400000)
    readonly property var days: {
        var a = [];
        for (var i = 0; i < 14; ++i) {
            var d = new Date(start.getFullYear(), start.getMonth(), start.getDate() + i);
            a.push({ n: d.getDate(), y: d.getFullYear(), m: d.getMonth(), we: i % 7 > 4, today: i === todayIdx });
        }
        return a;
    }

    WidgetInst {
        id: wi
        anchors.fill: parent
        head: qsTr("Calendar")
        pill: Qt.formatDate(face.today, "MMM")
        level: -1

        GridLayout {
            Layout.fillWidth: true
            columns: 7
            columnSpacing: 0
            rowSpacing: Theme.s2
            Repeater {
                model: [qsTr("M"), qsTr("T"), qsTr("W"), qsTr("T"), qsTr("F"), qsTr("S"), qsTr("S")]
                Text {
                    renderType: Theme.textCrisp
                    required property string modelData
                    Layout.fillWidth: true; Layout.preferredHeight: 16
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    textFormat: Text.PlainText
                    text: modelData
                    font.family: FaceKit.fNum; font.pixelSize: Theme.instTLabel; font.weight: Font.DemiBold
                    font.letterSpacing: 1.6; color: FaceKit.instFaint
                }
            }
            Repeater {
                model: face.days
                Item {
                    id: cell
                    required property var modelData
                    Layout.fillWidth: true; Layout.preferredHeight: 24
                    readonly property int marks: face.host && face.host.countForDay
                        ? face.host.countForDay(modelData.y, modelData.m, modelData.n) : 0
                    SetEtchCell {
                        visible: cell.modelData.today
                        anchors.centerIn: parent
                        width: 28; height: parent.height
                    }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        textFormat: Text.PlainText
                        text: cell.modelData.n
                        font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(12)
                        font.weight: cell.modelData.today ? Font.Bold : Font.Medium
                        color: cell.modelData.today ? FaceKit.instInk : cell.modelData.we ? FaceKit.instDim : FaceKit.instMuted
                    }
                    Rectangle {
                        visible: cell.marks > 0
                        x: Math.round(parent.width / 2) - 2; y: parent.height - 2
                        width: 4; height: 2 * Theme.hair
                        color: cell.modelData.today ? FaceKit.instInk : FaceKit.instAcc
                    }
                }
            }
        }
        InstNext {
            Layout.fillWidth: true
            visible: face.agenda.length > 0
            icon: "clock"
            title: face.agenda.length > 0 ? face.agenda[0].text : ""
            value: face.agenda.length > 0 ? Qt.formatTime(new Date(face.agenda[0].ts), Prefs.timeFmt) : ""
        }
        Text {
            renderType: Theme.textCrisp
            visible: face.holidays !== ""
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: face.holidays
            elide: Text.ElideRight
            font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(12); color: FaceKit.instMuted
        }
    }
}
