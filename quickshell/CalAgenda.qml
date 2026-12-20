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
    property var colourOf: function (ev) { return Theme.swaAccInk }
    property string emptyTitle: qsTr("Nothing here.")
    property string emptyHint: ""
    property string tomorrowIso: ""
    property string dimBefore: ""           // rows on days before this are dimmed (search shows the past too)

    signal eventTapped(var ev)               // one click: choose it
    signal eventOpened(var ev)               // double click: open it
    property string chosenKey: ""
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
        if (ev.source === "holiday") return qsTr("Day of note");
        var n = ev.spanDays || 1;
        if (ev.allDay || !ev.start) return n > 1 ? qsTr("All day · %1/%2").arg((ev.dayIndex || 0) + 1).arg(n) : qsTr("All day");
        if (n > 1) {
            if (ev.contPrev && ev.contNext) return qsTr("All day · %1/%2").arg((ev.dayIndex || 0) + 1).arg(n);
            if (ev.contPrev) return qsTr("until %1").arg(CL.timeLabel(CL.minutesOf(ev.endTime), ag.ap));
            return qsTr("from %1").arg(CL.timeLabel(CL.minutesOf(ev.start), ag.ap));
        }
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
                                color: grp.today ? Theme.swaTextValue : Theme.swaTextSoft
                            }
                            AppCap {
                                visible: grp.today || grp.modelData.iso === ag.tomorrowIso
                                label: grp.today ? qsTr("Today") : qsTr("Tomorrow")
                                color: Theme.swaAccInk
                            }
                        }
                        Text {
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.s2
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.s2
                            renderType: Theme.textCrisp
                            readonly property int n: grp.modelData.rows.filter(function (r) { return r.source !== "holiday"; }).length
                            textFormat: Text.PlainText
                            text: n === 0 ? "" : n === 1 ? qsTr("1 event") : qsTr("%1 events").arg(n)
                            color: Theme.swaTextLabel
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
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
                            readonly property bool note: row.modelData.source === "holiday"
                            width: grp.width
                            height: row.note ? 32 : Theme.gramRowBase
                            opacity: grp.past ? (Theme.rose ? 0.74 : 0.55) : 1

                            SmoothRect { property color swaInk: row.note ? "transparent" : Theme.swaFill(Theme.swaWashInk, Theme.aFaint); SwaPool {}
                                anchors.fill: parent
                                radius: Theme.r2
                                color: Theme.mxBleed ? "transparent" : row.note ? "transparent" : Theme.soften(Theme.swaWashInk, Theme.aFaint)
                                border.width: Theme.hair
                                border.color: Theme.mxBleed ? "transparent" : row.note ? Theme.soften(Theme.swaIcePrime, 0.30) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                            }
                            HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: rh.hovered; pressed: rt.pressed }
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
                                textFormat: Text.PlainText
                                text: ag.timeText(row.modelData)
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum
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
                                    textFormat: Text.PlainText
                                    text: (row.note ? "★  " : (row.modelData.source === "reminders" ? "⏰  " : "")) + row.modelData.title
                                    color: row.note ? Theme.swaIcePrime : (row.done ? Theme.swaTextLabel : Theme.swaTextValue)
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.strikeout: row.done
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: text.length > 0
                                    width: parent.width
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: {
                                        var bits = [];
                                        if (row.modelData.location) bits.push(row.modelData.location);
                                        if (row.modelData.source === "reminders") bits.push(qsTr("Reminder"));
                                        else if (row.modelData.category && row.modelData.category !== "General"
                                                 && row.modelData.category !== row.modelData.calName) bits.push(row.modelData.category);
                                        if (row.modelData.ruleText) bits.push("↻ " + row.modelData.ruleText);
                                        else if (row.modelData.repeat && row.modelData.repeat !== "none") bits.push("↻ " + row.modelData.repeat);
                                        if (row.modelData.tz) bits.push(row.modelData.baseStart + " " + (row.modelData.tzAbbr || row.modelData.tz));
                                        return bits.join("  ·  ");
                                    }
                                    color: Theme.swaTextLabel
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
                                    textFormat: Text.PlainText
                                    text: row.modelData.calName || ""
                                    color: Theme.swaTextSoft
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption + 1
                                }
                            }
                            HoverHandler { id: rh; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: rt; onTapped: row.note ? ag.dayTapped(row.modelData.iso) : ag.eventTapped(row.modelData)
                                         onDoubleTapped: if (!row.note) ag.eventOpened(row.modelData) }
                            Rectangle { anchors.fill: parent; radius: 8; color: "transparent"; visible: !row.note && ag.chosenKey === row.modelData.id + "|" + (row.modelData.occ || row.modelData.iso)
                                        border.width: 2; border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaRingInk, Theme.aFocus)) : Theme.soften(Theme.swaRingInk, Theme.aFocus) }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (!row.note) ag.eventMenu(row.modelData) }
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
        SetGlyph { mx: Theme.mx
            anchors.horizontalCenter: parent.horizontalCenter
            name: "cal"; size: 32; color: Theme.swaTextLabel
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: ag.emptyTitle
            color: Theme.swaTextSoft
            font.family: Theme.fUi
            font.pixelSize: Theme.tHead
            font.weight: Font.DemiBold
        }
        Text {
            visible: ag.emptyHint.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: ag.emptyHint
            color: Theme.swaTextLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
        }
    }
}
