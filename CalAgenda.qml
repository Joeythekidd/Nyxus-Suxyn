pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "CalendarLayout.js" as CL

// ── CALENDAR · THE AGENDA LIST ──────────────────────────────────────────────
// What is coming, day by day: a caps day header (with "Today" / "Tomorrow" and
// how many), then one row per event — the time, a spine in the event's colour,
// the title over its place, its calendar and its category. Used for the Agenda
// view and for search results, which are the same thing: a list of events.
//
//   events        sorted by day then time; each { id, title, iso, allDay, start, endTime, location,
//                 category, repeat, done, calName, calColour, source }
//   colourOf(ev)  the spine colour
//   emptyTitle / emptyHint   what to say when there is nothing
//
// Nothing in here reads a file or runs a process: the window hands it events.
Item {
    id: ag

    property var events: []
    property string todayIso: ""
    property bool ap: false
    property var colourOf: function (ev) { return Theme.accent }
    property string emptyTitle: qsTr("Nothing here.")
    property string emptyHint: ""
    property string tomorrowIso: ""
    property string dimBefore: ""           // rows on days before this are dimmed (search shows the past too)

    signal eventTapped(var ev)
    signal eventMenu(var ev)
    signal dayTapped(string iso)

    readonly property var groups: {
        var out = [], cur = null, ev = ag.events || [];
        for (var i = 0; i < ev.length; i++) {
            if (!cur || cur.iso !== ev[i].iso) {
                var p = String(ev[i].iso).split("-");
                cur = { iso: ev[i].iso, date: new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10)), rows: [] };
                out.push(cur);
            }
            cur.rows.push(ev[i]);
        }
        return out;
    }

    function timeText(ev) {
        if (ev.allDay || !ev.start) return qsTr("All day");
        return CL.spanLabel(CL.minutesOf(ev.start), CL.minutesOf(ev.endTime), ag.ap);
    }

    Flickable {
        id: fl
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: col.implicitHeight + Theme.s6
        boundsBehavior: Flickable.StopAtBounds
        visible: ag.groups.length > 0

        Column {
            id: col
            width: fl.width
            spacing: Theme.s2

            Repeater {
                model: ag.groups
                Column {
                    id: grp
                    required property var modelData
                    width: col.width
                    spacing: Theme.s2
                    readonly property bool today: grp.modelData.iso === ag.todayIso
                    readonly property bool past: ag.dimBefore.length > 0 && grp.modelData.iso < ag.dimBefore

                    Item {
                        width: parent.width; height: 28
                        Row {
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.s2
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.s2
                            spacing: Theme.s4
                            AppCap {
                                label: Qt.formatDate(grp.modelData.date, "dddd d MMMM")
                                color: grp.today ? Theme.text : Theme.textMuted
                            }
                            AppCap {
                                visible: grp.today || grp.modelData.iso === ag.tomorrowIso
                                label: grp.today ? qsTr("Today") : qsTr("Tomorrow")
                                color: Theme.accent
                            }
                        }
                        Text {
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.s2
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.s2
                            renderType: Theme.textCrisp
                            text: grp.modelData.rows.length === 1 ? qsTr("1 event") : qsTr("%1 events").arg(grp.modelData.rows.length)
                            color: Theme.textDim
                            font.family: Theme.fNum
                            font.pixelSize: Theme.tLabel
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: ag.dayTapped(grp.modelData.iso) }
                    }

                    Repeater {
                        model: grp.modelData.rows
                        Item {
                            id: row
                            required property var modelData
                            readonly property color c: ag.colourOf(row.modelData)
                            readonly property bool done: !!row.modelData.done
                            width: grp.width
                            height: Theme.gramRowBase
                            opacity: grp.past ? 0.55 : 1

                            SmoothRect {
                                anchors.fill: parent
                                radius: Theme.r2
                                color: Theme.soften(Theme.text, Theme.aFaint)
                                border.width: Theme.hair
                                border.color: Theme.soften(Theme.text, Theme.aWash)
                            }
                            HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: rh.hovered; pressed: rt.pressed }
                            Rectangle {
                                x: Theme.s4; width: 4; height: parent.height - 2 * Theme.s4
                                anchors.verticalCenter: parent.verticalCenter
                                radius: 2
                                color: row.c
                            }
                            Text {
                                id: when
                                x: Theme.s4 + 4 + Theme.s4
                                width: 132
                                anchors.verticalCenter: parent.verticalCenter
                                renderType: Theme.textCrisp
                                text: ag.timeText(row.modelData)
                                color: Theme.textMuted
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tLabel
                                font.features: ({ "tnum": 1 })
                                elide: Text.ElideRight
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                x: when.x + when.width + Theme.s4
                                width: parent.width - x - tag.width - 2 * Theme.s5
                                spacing: 1
                                Text {
                                    width: parent.width
                                    renderType: Theme.textCrisp
                                    text: row.modelData.title
                                    color: row.done ? Theme.textDim : Theme.text
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.strikeout: row.done
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: text.length > 0
                                    width: parent.width
                                    renderType: Theme.textCrisp
                                    text: {
                                        var bits = [];
                                        if (row.modelData.location) bits.push(row.modelData.location);
                                        if (row.modelData.source === "reminders") bits.push(qsTr("Reminder"));
                                        else if (row.modelData.category && row.modelData.category !== "General"
                                                 && row.modelData.category !== row.modelData.calName) bits.push(row.modelData.category);
                                        if (row.modelData.repeat && row.modelData.repeat !== "none") bits.push(row.modelData.repeat);
                                        return bits.join("  ·  ");
                                    }
                                    color: Theme.textDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption + 1
                                    elide: Text.ElideRight
                                }
                            }
                            Row {
                                id: tag
                                visible: !!row.modelData.calName
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.s3
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 8; height: 8; radius: 4
                                    color: row.c
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    renderType: Theme.textCrisp
                                    text: row.modelData.calName || ""
                                    color: Theme.textMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption + 1
                                }
                            }
                            HoverHandler { id: rh; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: rt; onTapped: ag.eventTapped(row.modelData) }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: ag.eventMenu(row.modelData) }
                        }
                    }
                }
            }
        }
    }

    // nothing to list
    Column {
        visible: ag.groups.length === 0
        anchors.centerIn: parent
        spacing: Theme.s4
        SetGlyph {
            anchors.horizontalCenter: parent.horizontalCenter
            name: "cal"; size: 32; color: Theme.textDim
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            renderType: Theme.textCrisp
            text: ag.emptyTitle
            color: Theme.textMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tHead
            font.weight: Font.DemiBold
        }
        Text {
            visible: ag.emptyHint.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            renderType: Theme.textCrisp
            text: ag.emptyHint
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
        }
    }
}
