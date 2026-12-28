pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "NotesModel.js" as NM

// NotesPlan (T-0264): what stands beside the to-dos where the window has the width: the next seven days on one thin line, a
// day a step with the to-dos due on it, and under it how far each note's own list is. Everything in it is read out of the
// notes the window already holds; a press opens the note at that line.
//   notes    the window's notes          now   the window's clock
//   opened   (path, line) a to-do or a note was pressed; line -1 for a note
Item {
    id: np
    property var notes: []
    property var now: new Date()
    signal opened(string path, int line)

    readonly property var days: np.visible ? NM.daysAhead(np.notes, np.now, 7) : []
    readonly property var lists: np.visible ? NM.listsOf(np.notes) : []
    readonly property int listH: 40
    // the notes take what they need, the days share the rest; a day is never lower than one line and tells as many as it holds
    readonly property int perDay: Math.max(1, Math.min(4, Math.floor((np.dayH - 8) / 19)))
    readonly property int fitLists: Math.max(1, Math.min(np.lists.length, Math.floor((np.height * 0.42 - listCap.height) / np.listH)))
    readonly property int listsH: np.lists.length ? listCap.height + Theme.s3 + np.fitLists * np.listH : 0
    readonly property real dayH: Math.max(30, Math.min(np.height, (np.height - np.listsH - dayCap.height - 2 * Theme.s5) / 7))

    component Say: Text {
        textFormat: Text.PlainText; renderType: Theme.textCrisp; elide: Text.ElideRight; maximumLineCount: 1
        font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; color: Theme.swaTextSoft
    }

    AppCap { id: dayCap; width: parent.width; ruled: true; label: qsTr("The next seven days") }
    Item {
        id: line
        y: dayCap.height + Theme.s3
        width: parent.width
        height: np.dayH * 7
        readonly property int lineX: 76
        Rectangle { x: line.lineX; y: np.dayH / 2; width: 1; height: np.dayH * 6; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
        Repeater {
            model: np.days
            Item {
                id: day
                required property var modelData
                required property int index
                readonly property int told: Math.min(np.perDay, day.modelData.rows.length)
                y: day.index * np.dayH
                width: line.width; height: np.dayH
                Say {
                    anchors.verticalCenter: parent.verticalCenter
                    width: line.lineX - Theme.s5
                    text: day.index === 0 ? qsTr("Today") : Qt.formatDate(day.modelData.date, "ddd d")
                    color: day.index === 0 || day.modelData.rows.length ? Theme.swaTextValue : Theme.swaTextSoft
                }
                Rectangle {
                    x: line.lineX - width / 2 + 0.5
                    anchors.verticalCenter: parent.verticalCenter
                    width: day.modelData.rows.length ? 7 : 3; height: width; radius: width / 2; antialiasing: true
                    color: day.index === 0 ? Theme.swaTextValue : day.modelData.rows.length ? Theme.wineGraph : Theme.soften(Theme.wineLine, Theme.boardLineA)
                }
                Column {
                    x: line.lineX + Theme.s6
                    width: parent.width - x
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Repeater {
                        model: day.modelData.rows.slice(0, day.told)
                        Item {
                            id: due
                            required property var modelData
                            required property int index
                            readonly property int hidden: due.index === day.told - 1 ? day.modelData.rows.length - due.index - 1 : 0
                            width: parent ? parent.width : 0; height: 18
                            Say {
                                width: parent.width - (rest.visible ? rest.implicitWidth + Theme.s4 : 0)
                                anchors.verticalCenter: parent.verticalCenter
                                text: NM.plainInline(due.modelData.task.text)
                                color: Theme.swaTextValue
                                font.underline: dueHov.hovered
                            }
                            Say { id: rest; visible: due.hidden > 0; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: qsTr("+%1").arg(due.hidden) }
                            HoverHandler { id: dueHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: np.opened(due.modelData.note.path, due.modelData.task.line) }
                        }
                    }
                }
            }
        }
    }

    AppCap { id: listCap; visible: np.lists.length > 0; width: parent.width; y: np.height - np.listsH; ruled: true; label: qsTr("Note by note") }
    Repeater {
        model: np.lists.slice(0, np.fitLists)
        Item {
            id: li
            required property var modelData
            required property int index
            readonly property var prog: NM.progressOf(li.modelData.tasksOpen, li.modelData.tasksDone)
            y: np.height - np.listsH + listCap.height + Theme.s3 + li.index * np.listH
            width: np.width; height: np.listH
            Say {
                y: Theme.s3
                width: parent.width - ratio.implicitWidth - Theme.s5
                text: String(li.modelData.title || li.modelData.name)
                color: Theme.swaTextValue
                font.underline: liHov.hovered
            }
            Say { id: ratio; y: Theme.s3; anchors.right: parent.right; text: qsTr("%1 done").arg(li.prog.ratio) }
            MbBar { y: Theme.s3 + 21; width: parent.width; height: 3; meter: true; trackH: 3; value: li.prog.frac }
            HoverHandler { id: liHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: np.opened(li.modelData.path, -1) }
        }
    }
}
