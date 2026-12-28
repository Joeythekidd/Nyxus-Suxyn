pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "CalendarLayout.js" as CL

// ── CALENDAR · THE TIME GRID ────────────────────────────────────────────────
// Week (7 columns) and Day (1 column) are the same control: an hour gutter on
// the left, one column per day, an all-day band above, events placed by their
// time and sized by their length, overlapping events side by side, and a line
// for "now" on today's column.
//
//   days         [{ y, m, d, iso, dow }]  the columns, in order
//   events       the loaded events (the window has already applied search,
//                calendar visibility and the category filter)
//   colourOf(ev) the colour of an event's block (a Theme token; the window
//                decides calendar-vs-category)
//   canMove(ev)  one-off timed events can be dragged and resized; a repeating
//                one cannot (moving ONE occurrence of a series is a different
//                question, the same rule the month grid already has)
//
// What it DOES with the pointer, so the window needs no maths of its own:
//   tap an event            eventTapped(ev) (choose), double-tap: eventOpened(ev)   right-click: eventMenu(ev)
//   tap an empty slot       dayTapped(iso)
//   double-click a slot     createRequested(iso, start, start + 60)
//   drag across empty slots createRequested(iso, start, end)   (15 min steps)
//   drag an event           eventMoved(ev, iso, startMin)      (15 min, any day)
//   drag its bottom edge    eventResized(ev, endMin)
//
// Geometry is CalendarLayout.js (tested under node). Every position and size
// is rounded to a whole pixel: a bare "/ 2" or a fractional hour lands on half a
// pixel and draws soft (brief §5).
Item {
    id: tg

    property var days: []
    property var events: []
    property string todayIso: ""
    property string selIso: ""
    property date clock: new Date()
    property bool ap: false
    property int openHour: 7
    property real hourH: 48
    property var colourOf: function (ev) { return Theme.swaAccInk }
    property var canMove: function (ev) { return false }
    property var canMoveDay: function (ev) { return false }      // all-day / multi-day bars: whole-day moves
    property var notesOf: function (iso) { return [] }           // holidays / days of note, per day
    property var lostOf: function (iso) { return false }         // T-0276: a day that was not read says so: its empty hours are not free
    property string weekLabel: ""                                // "W49" in the corner
    property string zoneAbbr: ""                                 // this machine's zone, over the hours
    property string tz2Abbr: ""                                  // a second zone beside the hours ("" = none)
    property int tz2Offset: 0                                    // minutes it is ahead of this machine

    signal eventTapped(var ev)               // one click: choose it
    signal eventOpened(var ev)               // double click: open it
    property string chosenKey: ""            // "id|occurrence" of the chosen event (drawn with a focus ring)
    signal eventMenu(var ev)
    signal dayTapped(string iso)
    signal dayDoubleTapped(string iso)
    signal createRequested(string iso, int startMin, int endMin)
    signal createAllDay(string iso)
    signal slotMenu(string iso, int minute)
    signal eventMoved(var ev, string iso, int startMin)
    signal eventResized(var ev, int endMin)
    signal eventMovedDay(var ev, string iso)

    readonly property bool twoZones: tg.tz2Abbr.length > 0
    readonly property int gutterW: tg.twoZones ? 96 : 56
    readonly property bool anyNotes: {
        for (var i = 0; i < tg.days.length; i++) if (tg.notesOf(tg.days[i].iso).length) return true;
        return false;
    }
    readonly property int numH: Theme.mxBleed ? 34 : 28          // T-0265: the days' numbers lead the columns
    // T-0218: a day's note stands clear of the line under it. T-0229: as clear as the day's name is of the top (Theme.s3): at 74
    // the note's descenders stood on the line, which under High contrast is white and heavy.
    readonly property int headH: (tg.anyNotes ? 80 : 52) + tg.numH - 28
    readonly property int colCount: Math.max(1, tg.days.length)
    readonly property real colW: Math.floor((tg.width - tg.gutterW) / tg.colCount)
    readonly property real contentH: 24 * tg.hourH
    readonly property int nowMin: tg.clock.getHours() * 60 + tg.clock.getMinutes()
    readonly property int todayIdx: {
        for (var i = 0; i < tg.days.length; i++) if (tg.days[i].iso === tg.todayIso) return i;
        return -1;
    }

    // per-day split + overlap layout, recomputed only when the events or the days change
    readonly property var split: {
        var out = [];
        for (var i = 0; i < tg.days.length; i++) {
            var s = CL.splitDay(tg.events, tg.days[i].iso);
            out.push({ allDay: s.allDay, rows: CL.layoutDay(s.timed, 30) });
        }
        return out;
    }
    readonly property int allDayMax: {
        var n = 0;
        for (var i = 0; i < tg.split.length; i++) n = Math.max(n, tg.split[i].allDay.length);
        return n;
    }
    readonly property int bandRows: Math.min(3, tg.allDayMax)
    readonly property int bandH: tg.allDayMax === 0 ? 0 : tg.bandRows * 22 + Theme.s3 * 2 + (tg.allDayMax > 3 ? 0 : 0)

    // ── scrolling: our own, so no Flickable competes with the drag handlers ──
    property real scrollY: 0
    readonly property real viewH: Math.max(0, tg.height - tg.headH - tg.bandH)
    readonly property real maxScroll: Math.max(0, tg.contentH - tg.viewH)
    function setScroll(v) { tg.scrollY = Math.max(0, Math.min(tg.maxScroll, Math.round(v))); }
    // Open at the person's hour (7 by default) so the morning is in view; if today is on screen and the
    // line for now would fall below the fold from there, open on now instead (an hour and a half above it).
    property real startAt: -1        // the hours it was left at, when the window builds it again for the same day (once)
    function scrollToDefault() {
        if (tg.startAt >= 0) { var was = tg.startAt; tg.startAt = -1; tg.setScroll(was); return; }
        // T-0229: the first hour's label is centred on its line, so a view that opens exactly on the line showed half of it
        // under the header ("7 AM" cut through the middle); it opens a label's height above the line instead
        var start = Math.max(0, tg.openHour * tg.hourH - Theme.tCaption - Theme.s1);
        if (tg.todayIdx >= 0 && tg.nowMin * tg.hourH / 60 > start + tg.viewH - tg.hourH)
            start = Math.max(0, tg.nowMin / 60 - 1.5) * tg.hourH;
        tg.setScroll(start);
    }
    onMaxScrollChanged: tg.setScroll(tg.scrollY)
    onDaysChanged: Qt.callLater(tg.scrollToDefault)
    Component.onCompleted: Qt.callLater(tg.scrollToDefault)

    // which column a drag is hovering (-1 = none), for the highlight
    property int dropIdx: -1

    clip: true

    // ── the day headers ──────────────────────────────────────────────────
    Item {
        id: head
        x: tg.gutterW; width: tg.width - tg.gutterW; height: tg.headH
        Repeater {
            model: tg.days
            Item {
                id: hd
                required property var modelData
                required property int index
                readonly property bool today: hd.modelData.iso === tg.todayIso
                readonly property bool sel: hd.modelData.iso === tg.selIso
                x: hd.index * tg.colW; width: tg.colW; height: tg.headH
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Theme.s3
                    spacing: Theme.s1
                    AppCap {
                        anchors.horizontalCenter: parent.horizontalCenter
                        label: Qt.formatDate(new Date(hd.modelData.y, hd.modelData.m, hd.modelData.d), tg.colCount === 1 ? "dddd" : "ddd")
                        color: hd.today ? Theme.swaTextValue : Theme.swaTextSoft
                    }
                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: tg.numH; height: tg.numH
                        // T-0218: under the black glass today wears the month's two rings, and its number can be read (it was white on white)
                        Rectangle {
                            visible: Theme.mxBleed && hd.today
                            anchors.fill: parent; anchors.margins: 1; radius: height / 2; antialiasing: true
                            color: Theme.swaIcePrime          // T-0265: the white disc of the desktop's calendar, its number in the dark
                            Rectangle { anchors.fill: parent; anchors.margins: -Theme.s1 - 1; radius: height / 2; antialiasing: true
                                color: "transparent"; border.width: Theme.hair; border.color: Theme.soften(Theme.swaAccInk, 0.28) }
                        }
                        Rectangle { property color swaInk: hd.today && !Theme.mxBleed ? Theme.swaFill(Theme.swaAccFill, Theme.aFocus) : "transparent"; SwaPool {}
                            anchors.fill: parent
                            radius: height / 2
                            color: Theme.mxBleed ? "transparent" : hd.today ? Theme.soften(Theme.swaAccFill, Theme.aFocus) : "transparent"
                            border.width: hd.sel && !hd.today ? Theme.hair * 2 : 0
                            border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaAccFill, Theme.aFocus)) : Theme.soften(Theme.swaAccFill, Theme.aFocus)
                        }
                        Text {
                            anchors.centerIn: parent
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: hd.modelData.d
                            color: hd.today && Theme.mxBleed ? Theme.swaVoid : hd.today || hd.sel ? Theme.swaTextValue : Theme.swaTextSoft
                            font.family: Theme.swaNum
                            font.pixelSize: Theme.mxBleed ? Theme.tTitle : Theme.tBody
                            font.weight: hd.today ? Font.DemiBold : Theme.mxBleed ? Font.Light : Font.Normal
                            font.features: ({ "tnum": 1 })
                        }
                    }
                    Text {
                        visible: hd.notes.length > 0
                        width: tg.colW - 2 * Theme.s2
                        horizontalAlignment: Text.AlignHCenter
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: hd.notes.join(" · ")
                        color: Theme.swaIcePrime
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                    }
                }
                readonly property var notes: tg.notesOf(hd.modelData.iso)
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: tg.dayTapped(hd.modelData.iso)
                             onDoubleTapped: tg.dayDoubleTapped(hd.modelData.iso) }
            }
        }
    }
    Column {
        x: 0; width: tg.gutterW - Theme.s3
        anchors.bottom: head.bottom; anchors.bottomMargin: Theme.s3
        spacing: 2
        Text {
            visible: tg.weekLabel.length > 0
            width: parent.width
            horizontalAlignment: Text.AlignRight
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: tg.weekLabel
            color: Theme.swaIcePrime
            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold
        }
        Row {
            visible: tg.twoZones
            anchors.right: parent.right
            spacing: Theme.s3
            Text { renderType: Theme.textCrisp; width: 34; horizontalAlignment: Text.AlignRight; textFormat: Text.PlainText; text: tg.tz2Abbr; color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption - 1; elide: Text.ElideRight }
            Text { renderType: Theme.textCrisp; width: 40; horizontalAlignment: Text.AlignRight; textFormat: Text.PlainText; text: tg.zoneAbbr; color: Theme.swaTextSoft; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption - 1; elide: Text.ElideRight }
        }
    }
    Rectangle {
        x: 0; y: tg.headH - Theme.hair; width: tg.width; height: Theme.hair
        color: Theme.swaSeam(Theme.aRule)
    }

    // ── the all-day band ─────────────────────────────────────────────────
    Item {
        id: band
        y: tg.headH; width: tg.width; height: tg.bandH
        visible: tg.bandH > 0
        Text {
            x: 0; width: tg.gutterW - Theme.s4
            y: Theme.s3 + 4
            horizontalAlignment: Text.AlignRight
            renderType: Theme.textCrisp
            text: qsTr("all-day")
            color: Theme.swaTextLabel
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tCaption
        }
        Repeater {
            model: tg.split
            Item {
                id: bc
                required property var modelData
                required property int index
                x: tg.gutterW + bc.index * tg.colW; width: tg.colW; height: tg.bandH
                TapHandler { onDoubleTapped: tg.createAllDay(tg.days[bc.index].iso) }
                Column {
                    x: Theme.s2; y: Theme.s3; width: bc.width - 2 * Theme.s2
                    spacing: 2
                    Repeater {
                        model: Math.min(tg.allDayMax > 3 ? 2 : 3, bc.modelData.allDay.length)
                        Item {
                            id: pill
                            required property int index
                            readonly property var ev: bc.modelData.allDay[pill.index]
                            readonly property color c: tg.colourOf(pill.ev)
                            readonly property bool inL: (pill.ev.spanDays || 1) > 1 && !!pill.ev.contPrev
                            readonly property bool inR: (pill.ev.spanDays || 1) > 1 && !!pill.ev.contNext
                            property real dx: 0
                            x: pill.inL ? -Theme.s2 : 0
                            width: bc.width - 2 * Theme.s2 + (pill.inL ? Theme.s2 : 0) + (pill.inR ? Theme.s2 : 0); height: 20
                            transform: Translate { x: pill.dx }
                            z: bandDrag.active ? 20 : 1
                            Item {
                                anchors.fill: parent
                                clip: pill.inL || pill.inR
                                Rectangle { property color swaInk: Theme.swaFill(pill.c, pill.ev.done ? 0.10 : 0.32); SwaPool {}
                                    x: pill.inL ? -8 : 0
                                    width: parent.width + (pill.inL ? 8 : 0) + (pill.inR ? 8 : 0)
                                    height: parent.height
                                    radius: 6
                                    color: Theme.mxBleed ? "transparent" : Theme.soften(pill.c, pill.ev.done ? 0.10 : 0.32)
                                }
                            }
                            Rectangle { visible: !pill.inL; x: 0; y: 3; width: 3; height: parent.height - 6; radius: 1.5; color: pill.c }
                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: Theme.s3; anchors.rightMargin: Theme.s3
                                verticalAlignment: Text.AlignVCenter
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: pill.inL && bc.index > 0 ? "" : (pill.ev.banded && !pill.inL ? pill.ev.start + "  " : "") + pill.ev.title
                                color: pill.ev.done ? Theme.swaTextLabel : Theme.swaTextValue
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption + 1
                                font.weight: Font.DemiBold
                                font.strikeout: !!pill.ev.done
                                elide: Text.ElideRight
                            }
                            HoverHandler { cursorShape: tg.canMoveDay(pill.ev) ? Qt.OpenHandCursor : Qt.PointingHandCursor }
                            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: tg.eventTapped(pill.ev); onDoubleTapped: tg.eventOpened(pill.ev) }
                            Rectangle { anchors.fill: parent; radius: 5; color: "transparent"; visible: tg.chosenKey === pill.ev.id + "|" + (pill.ev.occ || pill.ev.iso)
                                        border.width: 2; border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaRingInk, Theme.aFocus)) : Theme.soften(Theme.swaRingInk, Theme.aFocus) }
                            TapHandler { acceptedButtons: Qt.RightButton; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: tg.eventMenu(pill.ev) }
                            // drag a bar sideways onto another day (whole days; the times and the length stay)
                            DragHandler {
                                id: bandDrag
                                target: null
                                yAxis.enabled: false
                                dragThreshold: 8
                                enabled: tg.canMoveDay(pill.ev)
                                onTranslationChanged: {
                                    pill.dx = bandDrag.translation.x;
                                    tg.dropIdx = Math.max(0, Math.min(tg.days.length - 1, bc.index + Math.round(bandDrag.translation.x / tg.colW)));
                                }
                                onActiveChanged: {
                                    if (bandDrag.active) return;
                                    var idx = tg.dropIdx;
                                    tg.dropIdx = -1;
                                    pill.dx = 0;
                                    if (idx >= 0 && idx !== bc.index) tg.eventMovedDay(pill.ev, tg.days[idx].iso);
                                }
                            }
                        }
                    }
                    Text {
                        visible: bc.modelData.allDay.length > (tg.allDayMax > 3 ? 2 : 3)
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: qsTr("+%1 more").arg(bc.modelData.allDay.length - (tg.allDayMax > 3 ? 2 : 3))
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        leftPadding: Theme.s2
                    }
                }
            }
        }
        Rectangle {
            y: tg.bandH - Theme.hair; width: tg.width; height: Theme.hair
            color: Theme.swaSeam(Theme.aRule)
        }
    }

    // ── the hours ────────────────────────────────────────────────────────
    Item {
        id: body
        y: tg.headH + tg.bandH
        width: tg.width; height: tg.viewH
        clip: true

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: function (ev) {
                var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 2;
                tg.setScroll(tg.scrollY - dy);
                ev.accepted = true;
            }
        }

        Item {
            id: content
            y: -tg.scrollY
            width: body.width; height: tg.contentH

            // the day columns: wash, separators, and the slots that take taps and drags
            Repeater {
                model: tg.days
                Item {
                    id: col
                    required property var modelData
                    required property int index
                    readonly property bool today: col.modelData.iso === tg.todayIso
                    x: tg.gutterW + col.index * tg.colW; width: tg.colW; height: tg.contentH

                    Rectangle { property color swaInk: col.today ? Theme.swaFill(Theme.swaAccFill, 0.06) : tg.dropIdx === col.index ? Theme.swaFill(Theme.swaAccFill, 0.10) : "transparent"; SwaPool {}
                        anchors.fill: parent
                        color: Theme.mxBleed ? "transparent" : col.today ? Theme.soften(Theme.swaAccFill, 0.06)
                             : tg.dropIdx === col.index ? Theme.soften(Theme.swaAccFill, 0.10) : "transparent"
                    }
                    Rectangle {
                        visible: col.index > 0
                        x: 0; width: Theme.hair; height: parent.height
                        color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
                    }

                    // tap / double-tap / drag-to-create on the empty slots
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: function (ep) { tg.slotMenu(col.modelData.iso, Math.max(0, Math.min(1410, CL.snap(ep.position.y * 60 / tg.hourH - 15, 30)))); }
                    }
                    TapHandler {
                        onTapped: tg.dayTapped(col.modelData.iso)
                        onDoubleTapped: function (ep, btn) {
                            var s = Math.max(0, Math.min(23 * 60, CL.snap(ep.position.y * 60 / tg.hourH - 30, 30)));
                            tg.createRequested(col.modelData.iso, s, Math.min(1440, s + 60));
                        }
                    }
                    DragHandler {
                        id: createDh
                        target: null
                        xAxis.enabled: false
                        dragThreshold: 8
                        readonly property real y0: createDh.centroid.pressPosition.y
                        readonly property real y1: createDh.centroid.position.y
                        readonly property int s: Math.max(0, Math.min(1425, CL.snap(Math.min(y0, y1) * 60 / tg.hourH, 15)))
                        readonly property int e: Math.max(createDh.s + 15, Math.min(1440, CL.snap(Math.max(y0, y1) * 60 / tg.hourH, 15)))
                        onActiveChanged: if (!active) {
                            tg.createRequested(col.modelData.iso, createDh.s, createDh.e);
                        }
                    }
                    // the block being sketched
                    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaAccFill, 0.20); SwaPool {}
                        visible: createDh.active
                        x: 2; width: col.width - 4
                        y: Math.round(createDh.s * tg.hourH / 60)
                        height: Math.round((createDh.e - createDh.s) * tg.hourH / 60)
                        radius: Theme.r1
                        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.20)
                        border.width: Theme.hair * 2
                        border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaAccFill, Theme.aFocus)) : Theme.soften(Theme.swaAccFill, Theme.aFocus)
                        Text {
                            x: Theme.s3; y: Theme.s2
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: CL.spanLabel(createDh.s, createDh.e, tg.ap)
                            color: Theme.swaTextValue
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tCaption
                        }
                    }
                }
            }

            // hour rules and labels
            Repeater {
                model: 24
                Item {
                    id: hr
                    required property int index
                    y: Math.round(hr.index * tg.hourH); width: content.width; height: 1
                    Text {
                        visible: hr.index > 0 && tg.twoZones
                        x: 0; width: 34 + Theme.s2
                        y: -Math.round(height / 2)
                        horizontalAlignment: Text.AlignRight
                        renderType: Theme.textCrisp
                        readonly property int t2: (((hr.index * 60 + tg.tz2Offset) % 1440) + 1440) % 1440
                        textFormat: Text.PlainText
                        text: t2 % 60 === 0 ? CL.hourLabel(t2 / 60, tg.ap) : CL.timeLabel(t2, tg.ap)
                        color: Theme.swaTextLabel
                        opacity: 0.7
                        font.family: Theme.swaNum
                        font.pixelSize: Theme.tCaption - 1
                        font.features: ({ "tnum": 1 })
                    }
                    Text {
                        // T-0218: the hour under the clock's own label steps aside for it
                        visible: hr.index > 0 && !(tg.todayIdx >= 0 && Math.abs(hr.index * 60 - tg.nowMin) * tg.hourH / 60 < 9 + height / 2)
                        x: 0; width: tg.gutterW - Theme.s4
                        y: -Math.round(height / 2)
                        horizontalAlignment: Text.AlignRight
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: CL.hourLabel(hr.index, tg.ap)
                        color: Theme.swaTextLabel
                        font.family: Theme.swaNum
                        font.pixelSize: Theme.tCaption
                        font.features: ({ "tnum": 1 })
                    }
                    Rectangle {
                        x: tg.gutterW - Theme.s3; width: content.width - tg.gutterW + Theme.s3; height: Theme.hair
                        visible: hr.index > 0
                        color: Theme.mxBleed ? Theme.soften(Theme.wineLine, Theme.highContrast ? 0.35 : 0.5) : Theme.soften(Theme.swaWashInk, 0.12)
                    }
                    Rectangle {
                        x: tg.gutterW; width: content.width - tg.gutterW
                        y: Math.round(tg.hourH / 2); height: Theme.hair
                        color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
                    }
                }
            }

            // the events
            Repeater {
                model: tg.split
                Item {
                    id: lane
                    required property var modelData
                    required property int index
                    x: tg.gutterW + lane.index * tg.colW; width: tg.colW; height: tg.contentH
                    Repeater {
                        model: lane.modelData.rows
                        Item {
                            id: blk
                            required property var modelData
                            readonly property var ev: blk.modelData.ev
                            readonly property var bx: CL.box(blk.modelData, lane.width, tg.hourH, 2, 20)
                            readonly property color c: tg.colourOf(blk.ev)
                            readonly property bool movable: tg.canMove(blk.ev)
                            readonly property bool done: !!blk.ev.done
                            property real dx: 0
                            property real dy: 0
                            property real grow: 0
                            readonly property int snapStart: Math.max(0, Math.min(1440 - (blk.modelData.e - blk.modelData.s),
                                CL.snap(blk.modelData.s + blk.dy * 60 / tg.hourH, 15)))
                            readonly property int snapEnd: Math.max(blk.modelData.s + 15, Math.min(1440,
                                CL.snap(blk.modelData.e + blk.grow * 60 / tg.hourH, 15)))
                            readonly property bool moving: mv.active && blk.movable
                            readonly property bool busy: blk.moving || rz.active
                            readonly property bool wide: Theme.mxBleed && blk.width >= 380 && blk.height >= 22
                            readonly property int shownS: blk.moving ? blk.snapStart : blk.modelData.s
                            readonly property int shownE: blk.moving ? blk.snapStart + (blk.modelData.e - blk.modelData.s)
                                                        : rz.active ? blk.snapEnd : blk.modelData.e

                            x: blk.bx.x + (blk.moving ? blk.dx : 0)
                            y: blk.moving ? Math.round(blk.snapStart * tg.hourH / 60) : blk.bx.y
                            width: blk.bx.w
                            height: rz.active ? Math.max(20, Math.round((blk.snapEnd - blk.modelData.s) * tg.hourH / 60) - 1) : blk.bx.h
                            z: blk.busy ? 30 : 2
                            opacity: blk.moving ? 0.86 : 1

                            SmoothRect { property color swaInk: Theme.swaFill(blk.c, blk.done ? 0.10 : 0.24); SwaPool {}
                                anchors.fill: parent
                                radius: Theme.r1
                                color: Theme.mxBleed ? "transparent" : Theme.soften(blk.c, blk.done ? 0.10 : 0.24)
                                border.width: Theme.hair
                                border.color: Theme.mxBleed ? (blk.busy ? Theme.swaRing(Theme.soften(blk.c, Theme.aFocus)) : Theme.soften(Theme.wineLine, Theme.boardLineA)) : Theme.soften(blk.c, blk.busy ? Theme.aFocus : Theme.aBorder)
                            }
                            HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: bh.hovered && !blk.busy; pressed: false }
                            Rectangle {
                                x: Theme.s3; y: Theme.s3; width: 3; height: Math.max(0, blk.height - 2 * Theme.s3)
                                radius: 1.5
                                color: blk.c
                            }
                            Column {
                                x: Theme.s3 + 3 + Theme.s3
                                y: blk.height < 34 ? Math.round((blk.height - implicitHeight) / 2) : Theme.s3
                                width: blk.width - x - Theme.s3 - (blk.wide ? Math.round(blk.width * 0.42) + Theme.s5 : 0)
                                spacing: 1
                                Text {
                                    width: parent.width
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: blk.ev.title + (blk.height < 34 && blk.width > 150
                                          ? "   " + CL.timeLabel(blk.shownS, tg.ap) : "")
                                    color: blk.done ? Theme.swaTextLabel : Theme.swaTextValue
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    font.weight: Font.DemiBold
                                    font.strikeout: blk.done
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                                Text {
                                    visible: blk.height >= 34 || blk.busy
                                    width: parent.width
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: blk.width < (tg.ap ? 142 : 118) ? CL.timeLabel(blk.shownS, tg.ap)
                                                                          : CL.spanLabel(blk.shownS, blk.shownE, tg.ap)
                                    color: Theme.swaTextSoft
                                    font.family: Theme.swaNum
                                    font.pixelSize: Theme.tCaption
                                    font.features: ({ "tnum": 1 })
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                                Text {
                                    visible: blk.height >= 62 && String(blk.ev.location || "").length > 0
                                    width: parent.width
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: blk.ev.location || ""
                                    color: Theme.swaTextLabel
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                            }
                            // T-0265: a wide block (one day across the window) says the rest of the event at its right: calendar and
                            // category, how it repeats, its notes
                            Column {
                                visible: blk.wide
                                anchors.right: parent.right; anchors.rightMargin: Theme.s5
                                y: blk.height < 34 ? Math.round((blk.height - implicitHeight) / 2) : Theme.s3
                                width: Math.round(blk.width * 0.42)
                                spacing: 1
                                Repeater {
                                    model: [[blk.height < 62 ? blk.ev.location || "" : "", blk.ev.source === "reminders" ? qsTr("Reminder") : blk.ev.calName || "", blk.ev.category !== "General" && blk.ev.category !== blk.ev.calName ? blk.ev.category : ""].filter(Boolean).join("  ·  "),
                                            blk.ev.ruleText || "", String(blk.ev.notes || "").split("\n")[0]].filter(Boolean).slice(0, Math.max(1, Math.floor((blk.height - 6) / 16)))
                                    Text {
                                        required property var modelData
                                        required property int index
                                        width: parent ? parent.width : 0
                                        horizontalAlignment: Text.AlignRight
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: modelData
                                        color: index === 0 ? Theme.swaTextSoft : Theme.swaTextLabel
                                        font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                            HoverHandler { id: bh; cursorShape: blk.movable ? Qt.OpenHandCursor : Qt.PointingHandCursor }
                            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: tg.eventTapped(blk.ev); onDoubleTapped: tg.eventOpened(blk.ev) }
                            Rectangle { anchors.fill: parent; radius: 6; color: "transparent"; visible: tg.chosenKey === blk.ev.id + "|" + (blk.ev.occ || blk.ev.iso)
                                        border.width: 2; border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaRingInk, Theme.aFocus)) : Theme.soften(Theme.swaRingInk, Theme.aFocus) }
                            TapHandler { acceptedButtons: Qt.RightButton; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: tg.eventMenu(blk.ev) }

                            // the move zone: the whole block but its bottom edge, which is the resize grip. Two handlers on
                            // two SIBLING zones cannot argue about who goes first (a parent's DragHandler is offered the press
                            // before its child's, so on one item the grip never won).
                            Item {
                                id: moveZone
                                anchors.fill: parent
                                anchors.bottomMargin: blk.movable ? Math.min(8, Math.round(blk.height / 3)) : 0
                                DragHandler {
                                    id: mv
                                    target: null
                                    // ALWAYS on: a block that cannot move (a repeating event) must still swallow the drag, or the
                                    // column beneath would start sketching a new event under it. It only ACTS when movable.
                                    dragThreshold: 6
                                    // a block sits ON TOP of the column's create-by-drag handler; by default a DragHandler
                                    // approves being taken over by anything, so the column's drag stole the block's
                                    grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
                                                     | PointerHandler.ApprovesCancellation
                                    onTranslationChanged: {
                                        if (!blk.movable) return;
                                        blk.dx = mv.translation.x;
                                        blk.dy = mv.translation.y;
                                        var cx = lane.x + blk.bx.x + blk.bx.w / 2 + mv.translation.x;
                                        tg.dropIdx = Math.max(0, Math.min(tg.days.length - 1, Math.floor((cx - tg.gutterW) / tg.colW)));
                                    }
                                    onActiveChanged: {
                                        if (mv.active || !blk.movable) return;
                                        var idx = tg.dropIdx;
                                        tg.dropIdx = -1;
                                        var s = blk.snapStart;
                                        var iso = idx >= 0 ? tg.days[idx].iso : blk.ev.iso;
                                        var moved = Math.abs(blk.dx) > 6 || Math.abs(blk.dy) > 6;
                                        blk.dx = 0; blk.dy = 0;
                                        if (moved && (iso !== blk.ev.iso || s !== blk.modelData.s))
                                            tg.eventMoved(blk.ev, iso, s);
                                    }
                                }
                            }
                            // the bottom edge resizes
                            Item {
                                visible: blk.movable
                                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                height: Math.min(8, Math.round(blk.height / 3))
                                HoverHandler { cursorShape: Qt.SizeVerCursor }
                                DragHandler {
                                    id: rz
                                    target: null
                                    xAxis.enabled: false
                                    dragThreshold: 3
                                    grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
                                                     | PointerHandler.ApprovesCancellation
                                    onTranslationChanged: blk.grow = rz.translation.y
                                    onActiveChanged: {
                                        if (rz.active) return;
                                        var e = blk.snapEnd;
                                        var changed = Math.abs(blk.grow) > 3 && e !== blk.modelData.e;
                                        blk.grow = 0;
                                        if (changed) tg.eventResized(blk.ev, e);
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // NOW
            Item {
                visible: tg.todayIdx >= 0
                x: tg.gutterW + Math.max(0, tg.todayIdx) * tg.colW
                y: Math.round(tg.nowMin * tg.hourH / 60)
                width: tg.colW; height: 0
                z: 40
                // NOW is the one live, moving thing on the grid: copper (warm/active), the system's accent for it
                Rectangle {
                    x: 0; y: -1; width: parent.width; height: 2
                    color: Theme.swaWeave
                }
                Rectangle {
                    x: -4; y: -4; width: 8; height: 8; radius: 4
                    color: Theme.swaWeaveGlow
                }
                // the time, in the gutter, on the line
                Rectangle {
                    x: -tg.colW * Math.max(0, tg.todayIdx) - tg.gutterW + Theme.s2
                    y: -9
                    width: tg.gutterW - Theme.s4 - Theme.s2 + 2; height: 18; radius: 5
                    color: Theme.swaWeave
                    Text {
                        anchors.centerIn: parent
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: CL.timeLabel(tg.nowMin, tg.ap).replace(/ (AM|PM)$/, "")
                        color: Theme.swaVoid
                        font.family: Theme.swaNum
                        font.pixelSize: Theme.tCaption
                        font.weight: Font.DemiBold
                        font.features: ({ "tnum": 1 })
                    }
                }
            }
        }

        Repeater {
            model: tg.days
            Rectangle {
                id: lostTag
                required property var modelData
                required property int index
                visible: tg.lostOf(lostTag.modelData.iso)
                x: tg.gutterW + lostTag.index * tg.colW + Math.round((tg.colW - width) / 2); y: Theme.s4; z: 45
                width: lostT.implicitWidth + 2 * Theme.s3; height: lostT.implicitHeight + 2 * Theme.s1; radius: Theme.r1
                color: Theme.swaVoid          // the hour lines do not run through the words
                Text {
                    id: lostT
                    anchors.centerIn: parent
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: qsTr("not read")
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                }
            }
        }

        // a thin scroll mark, only when there is more than the view
        Rectangle {
            visible: tg.maxScroll > 0
            x: body.width - 5; width: 3; radius: 1.5
            y: Math.round(tg.maxScroll > 0 ? tg.scrollY / tg.contentH * body.height : 0)
            height: Math.max(24, Math.round(body.height * body.height / tg.contentH))
            color: Theme.soften(Theme.swaWashInk, 0.22)
        }
    }
}
