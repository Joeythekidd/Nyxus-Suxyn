pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "NotesModel.js" as NM

// NotesTasks — every `- [ ]` in every note, in one place.
//
// This is the owner-approved to-do format (Sticky widget: `- [ ] text @2026-12-02 !pin`) read across
// the whole notebook instead of one file. Nothing here has its own store: a row is a line of a note.
// Ticking, pinning or re-dating a row asks the window to rewrite THAT LINE ONLY (and only if it still
// reads what this view saw), so a to-do board can never damage the prose around it.
//
//   Quick add     "Call the vet @fri !"  → due next Friday, pinned (the Sticky widget's own grammar:
//                 @today @tomorrow @mon..@sun @12/4 @2026-12-04 @+3, and ! or !pin)
//   Rows          box · text · the note it lives in · pin · due chip (click to cycle none → today →
//                 tomorrow → next week → none)
//   Groups        Overdue & pinned · Today · This week · Later · Done
Item {
    id: tb

    property var groups: []
    property var notes: []          // the whole notebook, for what stands beside the list
    property bool roomy: false
    property bool showDone: false
    property var now: new Date()
    property var counts: ({ open: 0, today: 0, late: 0, week: 0, pinned: 0, done: 0, notes: 0 })
    signal toggled(string path, int line, string raw, bool done)
    signal dueCycled(string path, int line, string raw, string due)
    signal pinToggled(string path, int line, string raw, bool pinned)
    signal opened(string path, int line)
    signal added(string text)
    signal doneShown(bool on)

    readonly property int rowH: Theme.gramRowCompact + 8

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s3

        // T-0218: on the black glass what is open, what is due and how far it all is stand in the Board's cards (NotesLead.qml)
        NotesLead {
            visible: Theme.mxBleed
            Layout.fillWidth: true
            Layout.preferredHeight: implicitHeight
            readonly property var all: NM.progressOf(tb.counts.open, tb.counts.done)
            cards: [
                { title: qsTr("Open"), big: String(tb.counts.open), sub: strip.subtitle, note: tb.counts.late > 0 ? "" : strip.status, level: tb.counts.late > 0 ? 2 : 0 },
                { title: qsTr("Today"), big: String(tb.counts.today),
                  sub: qsTr("This week") + " " + tb.counts.week + "  ·  " + qsTr("Pinned") + " " + tb.counts.pinned },
                { title: qsTr("Complete"), big: all.total > 0 ? String(Math.round(100 * all.frac)) : "", unit: all.total > 0 ? "%" : "", note: all.ratio,
                  sub: qsTr("across %1 notes").arg(tb.counts.notes), meter: all.frac }
            ]
        }
        AppInst {
            id: strip
            visible: !Theme.mxBleed
            Layout.fillWidth: true
            icon: "task"
            headline: tb.counts.open > 0
                      ? qsTr("%1 to do").arg(tb.counts.open)
                      : qsTr("Nothing to do")
            subtitle: tb.counts.open > 0
                      ? (tb.counts.late > 0 ? qsTr("%1 overdue").arg(tb.counts.late)
                         : tb.counts.today > 0 ? qsTr("%1 due today").arg(tb.counts.today)
                         : qsTr("across %1 notes").arg(tb.counts.notes))
                      : qsTr("Add a line below, or write `- [ ]` in any note")
            status: tb.counts.late > 0 ? qsTr("Overdue") : (tb.counts.open > 0 ? qsTr("On track") : qsTr("Clear"))
            level: tb.counts.late > 0 ? 2 : (tb.counts.open > 0 ? 0 : -1)
            stats: tb.roomy ? [
                { label: qsTr("Open"), value: String(tb.counts.open) },
                { label: qsTr("Today"), value: String(tb.counts.today), level: tb.counts.today > 0 ? 1 : 0 },
                { label: qsTr("Overdue"), value: String(tb.counts.late), level: tb.counts.late > 0 ? 2 : 0 },
                { label: qsTr("This week"), value: String(tb.counts.week) },
                { label: qsTr("Pinned"), value: String(tb.counts.pinned) },
                { label: qsTr("Done"), value: String(tb.counts.done) },
                { label: qsTr("Notes"), value: String(tb.counts.notes) },
                { label: qsTr("Complete"), value: tb.counts.open + tb.counts.done > 0
                      ? String(Math.round(100 * tb.counts.done / (tb.counts.open + tb.counts.done))) : "", unit: "%",
                  meter: tb.counts.open + tb.counts.done > 0 ? tb.counts.done / (tb.counts.open + tb.counts.done) : -1 }
            ] : []
        }

        AppBar {
            Layout.fillWidth: true
            SetField {
                id: addField
                Layout.preferredWidth: 340
                placeholder: qsTr("Add a to-do — “Call the vet @fri !”")
                inputItem.Keys.onReturnPressed: function (e) { tb.submit(); e.accepted = true; }
                inputItem.Keys.onEnterPressed: function (e) { tb.submit(); e.accepted = true; }
            }
            AppGhost {
                icon: "plus"
                mark: qsTr("Add")
                onTapped: tb.submit()
            }
            trailing: [
                AppSeg {
                    options: [{ value: false, label: qsTr("Open") }, { value: true, label: qsTr("All") }]
                    value: tb.showDone
                    onSelected: function (v) { tb.doneShown(v); }
                }
            ]
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // T-0264: with the width for it the days ahead and each note's own list stand beside the to-dos, so a name and its
            // date are never a hand's width apart
            BoardFrame {
                id: planFrame
                visible: Theme.mxBleed && parent.width >= 720 && parent.height >= 320 && plan.lists.length > 0
                anchors.right: parent.right
                width: Math.round(parent.width * 0.4); height: parent.height
                pool: false
            }
            NotesPlan {
                id: plan
                anchors.fill: planFrame
                anchors.margins: Theme.s6
                opacity: planFrame.visible ? 1 : 0; enabled: planFrame.visible
                notes: tb.notes; now: tb.now
                onOpened: function (path, line) { tb.opened(path, line); }
            }
            BoardFrame { id: listFrame; anchors.fill: parent; anchors.rightMargin: planFrame.visible ? planFrame.width + Theme.s4 : 0; pool: false }
            Flickable {
                id: fl
                anchors.fill: listFrame
                anchors.margins: listFrame.on ? Theme.s4 : 0
                clip: true
                contentWidth: width
                contentHeight: stack.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ScrollRail { flick: fl }

                Column {
                    id: stack
                    width: fl.width - Theme.s5
                    spacing: Theme.s2

                    Repeater {
                        model: tb.groups
                        delegate: Column {
                            id: grp
                            required property var modelData
                            width: stack.width
                            spacing: Theme.s2

                            Item {
                                width: grp.width
                                height: Theme.s9
                                AppCap {
                                    ruled: true
                                    anchors.right: parent.right
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.s2
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: Theme.s2
                                    label: grp.modelData.name + "  ·  " + grp.modelData.rows.length
                                }
                            }

                            Repeater {
                                model: grp.modelData.rows
                                delegate: Item {
                                    id: row
                                    required property var modelData
                                    readonly property var t: row.modelData.task
                                    readonly property var note: row.modelData.note
                                    readonly property var prog: NM.progressOf(row.note.tasksOpen, row.note.tasksDone)
                                    readonly property int lvl: row.t.due !== "" ? NM.dueLevel(row.t.due, tb.now) : 0
                                    readonly property color chipInk: row.lvl === 2 ? Theme.swaDangerMi : (row.lvl === 1 ? (Theme.mxBleed ? Theme.swaTextValue : Theme.swaWarnMi) : Theme.swaTextSoft)
                                    readonly property bool wide: Theme.mxBleed && row.width >= 760      // the note gets a column of its own
                                    width: grp.width
                                    height: tb.rowH

                                    RoseFace {
                                        visible: !Theme.mxBleed          // T-0218: a plain row draws nothing at rest
                                        asWell: true; roseRadius: Theme.rPlate
                                        anchors.fill: parent
                                        radius: Theme.r2
                                        color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
                                        border.width: Theme.hair
                                        border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                                    }
                                    HoverWash {
                                        rose: Theme.rose
                                        anchors.fill: parent
                                        radius: Theme.r2
                                        hovered: rowHov.hovered
                                        pressed: rowTap.pressed
                                    }
                                    // late or due today: a thread of that state's ink on the row's left edge
                                    Rectangle {
                                        visible: !row.t.done && row.lvl > 0
                                        x: 2; anchors.verticalCenter: parent.verticalCenter
                                        width: 2; height: rowHov.hovered ? parent.height - 2 * Theme.s3 : parent.height - 2 * Theme.s5
                                        radius: 1
                                        Behavior on height { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                                        gradient: Gradient {
                                            GradientStop { position: 0; color: Theme.soften(row.chipInk, 0) }
                                            GradientStop { position: 0.5; color: row.chipInk }
                                            GradientStop { position: 1; color: Theme.soften(row.chipInk, 0) } }
                                    }
                                    HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { id: rowTap; onTapped: tb.opened(row.note.path, row.t.line) }

                                    RoseFace {
                                        roseRadius: 4; small: true; carved: true; rimFloor: 0.66; on: row.t.done; hot: boxHov.hovered
                                        id: box
                                        x: Theme.s6
                                        y: Math.round((parent.height - height) / 2)
                                        width: 18; height: 18
                                        radius: 6
                                        scale: boxTap.pressed ? 0.86 : boxHov.hovered ? 1.08 : 1       // the tick is felt, not only seen
                                        Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                                        color: row.t.done ? Theme.swaAccInk : Theme.soften(Theme.swaTextValue, boxHov.hovered ? Theme.aWash : Theme.aFaint)
                                        border.width: Theme.hair
                                        border.color: row.t.done ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaTextValue, Theme.aRim + 0.2)
                                        Rectangle {          // T-0218: on the black glass an open box is its outline, clear enough to aim at
                                            visible: Theme.mxBleed && !row.t.done
                                            anchors.fill: parent; radius: parent.radius; antialiasing: true; color: "transparent"
                                            border.width: Theme.hair
                                            border.color: Theme.mbA(boxHov.hovered || Theme.highContrast ? 0.9 : 0.5)
                                        }
                                        SetGlyph { mx: Theme.mx
                                            anchors.centerIn: parent
                                            visible: row.t.done
                                            name: "check"
                                            size: 12
                                            color: Theme.swaTextValue
                                        }
                                    }
                                    Item {
                                        x: Theme.s3
                                        width: Theme.s9 + Theme.s2
                                        height: parent.height
                                        HoverHandler { id: boxHov; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { id: boxTap; onTapped: tb.toggled(row.note.path, row.t.line, row.t.raw, row.t.done) }
                                    }

                                    Row {
                                        id: acts
                                        anchors.right: parent.right
                                        anchors.rightMargin: Theme.s5
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: Theme.s3
                                        Item {
                                            visible: !row.t.done
                                            width: Theme.s8; height: Theme.s8
                                            anchors.verticalCenter: parent.verticalCenter
                                            Accessible.role: Accessible.Button
                                            Accessible.name: row.t.pin ? qsTr("Unpin task") : qsTr("Pin task")
                                            Accessible.onPressAction: tb.pinToggled(row.note.path, row.t.line, row.t.raw, !row.t.pin)
                                            SetGlyph { mx: Theme.mx
                                                anchors.centerIn: parent
                                                name: "star"
                                                size: 14
                                                color: row.t.pin ? Theme.swaAccInk : Theme.swaTextLabel
                                            }
                                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                                            TapHandler { onTapped: tb.pinToggled(row.note.path, row.t.line, row.t.raw, !row.t.pin) }
                                        }
                                        SmoothRect { property color swaInk: row.t.due !== "" ? Theme.swaFill(row.chipInk, 0.14) : "transparent"; SwaPool {}
                                            visible: !row.t.done
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Math.max(64, dueText.implicitWidth + Theme.s6 * 2)
                                            height: 24
                                            radius: Theme.r1
                                            color: Theme.mxBleed ? "transparent" : row.t.due !== "" ? Theme.soften(row.chipInk, 0.14) : "transparent"
                                            border.width: Theme.hair
                                            border.color: Theme.mxBleed ? "transparent" : row.t.due !== "" ? Theme.soften(row.chipInk, 0.5) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                                            Text {
                                                id: dueText
                                                anchors.centerIn: parent
                                                textFormat: Text.PlainText
                                                text: row.t.due !== "" ? NM.dueWords(row.t.due, tb.now) : qsTr("No date")
                                                color: row.t.due !== "" ? row.chipInk : Theme.swaTextLabel
                                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                                font.pixelSize: Theme.tLabel
                                                renderType: Theme.textCrisp
                                            }
                                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                                            TapHandler { onTapped: tb.dueCycled(row.note.path, row.t.line, row.t.raw, NM.nextDue(row.t.due, tb.now)) }
                                        }
                                    }

                                    Item {
                                        id: of
                                        visible: row.wide
                                        x: Math.round(row.width * 0.5); width: Math.round(row.width * 0.28); height: parent.height
                                        Text {
                                            y: Theme.s4
                                            width: parent.width - (ofN.visible ? ofN.implicitWidth + Theme.s4 : 0)
                                            textFormat: Text.PlainText; elide: Text.ElideRight; maximumLineCount: 1; renderType: Theme.textCrisp
                                            text: String(row.note.title || row.note.name) + (row.note.book && row.note.book !== "Notes" ? "  ·  " + row.note.book : "")
                                            color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                                        }
                                        Text {
                                            id: ofN
                                            visible: row.prog.total > 1
                                            y: Theme.s4; anchors.right: parent.right
                                            textFormat: Text.PlainText; renderType: Theme.textCrisp
                                            text: row.prog.ratio
                                            color: Theme.swaTextSoft; font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel
                                        }
                                        MbBar { visible: ofN.visible; y: parent.height - Theme.s5 - 1; width: parent.width; height: 3; meter: true; trackH: 3; value: row.prog.frac }
                                    }
                                    Column {
                                        x: Theme.s6 + 18 + Theme.s5
                                        width: (row.wide ? of.x : acts.x) - x - Theme.s5
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1
                                        Text {
                                            width: parent.width
                                            textFormat: Text.PlainText
                                            text: NM.plainInline(row.t.text)
                                            color: row.t.done ? Theme.swaTextLabel : Theme.swaTextValue
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tBody
                                            font.weight: Font.Medium
                                            font.strikeout: row.t.done
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                            renderType: Theme.textCrisp
                                        }
                                        Text {
                                            width: parent.width
                                            textFormat: Text.PlainText
                                            text: row.wide ? String(row.note.snip || "") : String(row.note.title || row.note.name) + (row.note.book && row.note.book !== "Notes" ? "  ·  " + row.note.book : "")
                                                  + (row.prog.total > 1 ? "  ·  " + qsTr("%1 done").arg(row.prog.ratio) : "")
                                            color: Theme.swaTextSoft
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tCaption + 1
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                            renderType: Theme.textCrisp
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Column {
                visible: tb.groups.length === 0
                anchors.centerIn: parent
                spacing: Theme.s5
                EmptyArt { visible: Theme.mxBleed; anchors.horizontalCenter: parent.horizontalCenter; name: "check" }
                SetGlyph { mx: Theme.mx
                    visible: !Theme.mxBleed
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: "check"
                    size: 32
                    color: Theme.swaTextLabel
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: qsTr("All clear")
                    color: Theme.swaTextValue
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tHead
                    font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: qsTr("Type a to-do above, or write “- [ ] something” in any note.")
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption + 1
                    renderType: Theme.textCrisp
                }
            }
        }
    }

    function submit() {
        var t = String(addField.text || "").trim();
        if (t === "") return;
        tb.added(t);
        addField.text = "";
    }
}
