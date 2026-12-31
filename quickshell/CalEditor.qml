pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "./appkit"

// ── CALENDAR · THE EVENT EDITOR ─────────────────────────────────────────────
// The full editor, as a sheet over the window: what it is (an event, or a plain
// reminder), when it starts and ends (any days, any times, all day, any zone),
// how it repeats (every N days / weeks on chosen weekdays / months by date or by
// "2nd Tuesday" / years; ending never, on a date or after N times), its alerts
// (up to five), which calendar and category it is on, where, and notes.
//
// All the state is the window's (`app.ed*`); this file only draws it and calls
// the window's functions, so the keyboard, the menus, the drags and this editor
// all go through the same save path. Two columns so the whole editor fits the
// window's own 1020x640 without scrolling.
FocusScope {
    id: ed
    required property var app
    anchors.fill: parent
    visible: ed.app.dlg
    z: 50

    readonly property bool isEvent: ed.app.edSource === "event"
    readonly property bool repeating: ed.app.edRepeat !== "none"
    property string pickWhich: ""             // "" | start | end | until
    property point pickAt: Qt.point(0, 0)

    function openPick(which, btn) {
        var p = btn.mapToItem(card, 0, btn.height + 4);
        ed.pickAt = Qt.point(Math.max(Theme.s4, Math.min(card.width - picker.width - Theme.s4, p.x)),
                             Math.max(Theme.s4, Math.min(card.height - picker.height - Theme.s4, p.y)));
        var d = which === "end" ? new Date(ed.app.edEY, ed.app.edEMo, ed.app.edED)
              : which === "until" ? ed.app.untilDate() : new Date(ed.app.edY, ed.app.edM, ed.app.edD);
        pickMonth.viewYear = d.getFullYear(); pickMonth.viewMonth = d.getMonth();
        ed.pickWhich = which;
    }
    function picked(y, m, d) {
        if (ed.pickWhich === "start") ed.app.setStartDate(y, m, d);
        else if (ed.pickWhich === "end") ed.app.setEndDate(y, m, d);
        else if (ed.pickWhich === "until") { ed.app.edUntil = ed.app.iso(y, m, d); ed.app.edEnds = "until"; }
        ed.pickWhich = "";
    }

    Keys.onEscapePressed: function (ev) {
        if (ed.pickWhich.length) ed.pickWhich = ""; else ed.app.closeDialog();
        ev.accepted = true;
    }
    Keys.onPressed: function (ev) {
        var ctrl = (ev.modifiers & Qt.ControlModifier) !== 0;
        if (ctrl && (ev.key === Qt.Key_S || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter)) { ed.app.saveDialog(); ev.accepted = true; }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.soften(Theme.swaVoid, 0.72)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons
                    onClicked: function (m) { if (m.button === Qt.LeftButton) ed.app.closeDialog(); }
                    onWheel: function (w) { w.accepted = true; } }   // the month behind must not scroll while the editor is up
    }

    // ── small parts ──
    component Lbl: Text {
        textFormat: Text.PlainText
        renderType: Theme.textCrisp
        color: Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tLabel
        Layout.alignment: Qt.AlignVCenter
    }
    component DateBtn: AppGhost {
        property int y0: 2026
        property int m0: 0
        property int d0: 1
        icon: "cal"
        mark: Qt.formatDate(new Date(y0, m0, d0), "ddd d MMM yyyy")
    }
    // HH:MM, typed (09:30, 9.30, 930, 9:30pm) or stepped 15 min with − + / the wheel / ↑ ↓
    component TimeField: RowLayout {
        id: tf
        property int h: 9
        property int m: 0
        signal changed(int h, int m)
        spacing: 2
        function stepBy(n) {
            var t = ((tf.h * 60 + tf.m + n) % 1440 + 1440) % 1440;
            tf.changed(Math.floor(t / 60), t % 60);
            tfield.text = ed.app.hm(Math.floor(t / 60), t % 60); tfield.invalid = false;
        }
        function sync() { if (!tfield.editing) { tfield.text = ed.app.hm(tf.h, tf.m); tfield.invalid = false; } }
        onHChanged: tf.sync()
        onMChanged: tf.sync()
        AppGhost { compact: true; mark: "−"; tip: qsTr("15 minutes earlier"); onTapped: tf.stepBy(-15) }
        SetField {
            id: tfield
            Layout.fillWidth: false
            Layout.preferredWidth: 78
            Layout.maximumWidth: 78
            numeric: true
            text: ed.app.hm(tf.h, tf.m)
            invalid: false
            FieldMenu { target: parent.inputItem }
            onEdited: function (t) {
                var x = /^\s*(\d{1,2})(?:[:.]?(\d{2}))?\s*([ap])?\.?m?\.?\s*$/i.exec(t);
                if (!x) { tfield.invalid = true; return; }
                var hh = parseInt(x[1], 10), mi = x[2] ? parseInt(x[2], 10) : 0;
                if (x[3]) { hh = hh % 12 + (x[3].toLowerCase() === "p" ? 12 : 0); }
                tfield.invalid = !(hh < 24 && mi < 60);
                if (!tfield.invalid) tf.changed(hh, mi);
            }
            onAccepted: tfield.text = ed.app.hm(tf.h, tf.m)
            onEditingChanged: if (!tfield.editing) tf.sync()
            Keys.onUpPressed: tf.stepBy(15)
            Keys.onDownPressed: tf.stepBy(-15)
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: function (ev) { tf.stepBy(ev.angleDelta.y > 0 ? 15 : -15); ev.accepted = true; }
            }
        }
        AppGhost { compact: true; mark: "+"; tip: qsTr("15 minutes later"); onTapped: tf.stepBy(15) }
    }
    // a chip with a colour dot: calendars and categories
    component DotChip: Item {
        id: dc
        property string text: ""
        property color dot: Theme.swaAccInk
        property bool on: false
        signal tapped()
        implicitWidth: dcBtn.implicitWidth; implicitHeight: 32
        AppGhost { id: dcBtn; mark: "    " + dc.text; on: dc.on; onTapped: dc.tapped() }
        Rectangle { x: 11; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: dc.dot }
    }

    Item {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.s5, 900)
        height: Math.min(parent.height - 2 * Theme.s4, form.implicitHeight + 2 * card.edge)
        // T-0218: under the black glass what is being written stands in the Board's frame, and the answers under it
        readonly property int edge: whole.on ? Theme.s5 : Theme.s6
        readonly property int side: whole.on ? Theme.s6 : 0
        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }
        MouseArea { anchors.fill: parent; onClicked: ed.pickWhich = "" }

        Flickable {
            id: fl
            anchors.fill: parent
            anchors.margins: Theme.mxBleed ? card.edge - 6 : Theme.s6      // 6 px inside the clip for the focus rings
            clip: true
            contentWidth: width
            contentHeight: form.implicitHeight + 2 * form.x
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            BoardFrame {
                id: whole
                x: form.x; y: form.y
                width: form.width
                height: Math.max(0, foot.y - Theme.s4)
                pool: false
                title: what.label0
                capH: Math.max(Theme.lhLabel, kindSeg.visible ? Math.ceil(kindSeg.height) : 0)
                gapRight: kindSeg.visible ? Math.ceil(kindSeg.width) : 0
            }
            ColumnLayout {
                id: form
                x: Theme.mxBleed ? 6 : 0; y: x
                width: fl.width - 2 * x
                spacing: Theme.s4

                // ── what it is ──
                RowLayout {
                    id: what
                    readonly property string label0: whatCap.label
                    Layout.fillWidth: true
                    Layout.preferredHeight: whole.on ? whole.capH : -1
                    Layout.rightMargin: whole.on ? whole.lead : 0          // the switch stands in the line's far end
                    spacing: Theme.s4
                    AppCap {
                        id: whatCap
                        opacity: whole.on ? 0 : 1          // the frame prints it; this holds its place
                        label: ed.app.edSource === "reminder" ? (ed.app.edId.length ? qsTr("Edit reminder") : qsTr("New reminder"))
                             : !ed.app.edId.length ? qsTr("New event")
                             : ed.app.edOccRepeat !== "none" ? qsTr("Edit event  ·  %1").arg(ed.app.edOccLabel())
                             : qsTr("Edit event")
                    }
                    Item { Layout.fillWidth: true }
                    AppSeg {
                        id: kindSeg
                        visible: !ed.app.edId.length
                        small: true
                        options: [{ value: "event", label: qsTr("Event") }, { value: "reminder", label: qsTr("Reminder") }]
                        value: ed.app.edSource
                        onSelected: function (v) { ed.app.edSource = v; }
                    }
                }
                SetField {
                    id: titleField
                    Layout.fillWidth: true
                    Layout.leftMargin: card.side; Layout.rightMargin: card.side
                    placeholder: ed.isEvent ? qsTr("Title") : qsTr("Remind me to…")
                    text: ed.app.edTitle
                    invalid: ed.app.edError.length > 0 && !ed.app.edTitle.trim().length
                    FieldMenu { target: parent.inputItem }
                    onEdited: function (t) { ed.app.edTitle = t; ed.app.edError = ""; }
                    onAccepted: ed.app.saveDialog()
                    Connections {
                        target: ed.app
                        function onDlgChanged() {
                            if (ed.app.dlg) { titleField.text = ed.app.edTitle; Qt.callLater(titleField.focusField); }
                            else ed.pickWhich = "";
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: card.side; Layout.rightMargin: card.side
                    spacing: Theme.s7
                    // ═══ LEFT: when ═══
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: Theme.s3
                        RowLayout {
                            spacing: Theme.s3
                            Lbl { text: ed.isEvent ? qsTr("Starts") : qsTr("When"); Layout.preferredWidth: 52 }
                            DateBtn { id: startBtn; y0: ed.app.edY; m0: ed.app.edM; d0: ed.app.edD; on: ed.pickWhich === "start"
                                      onTapped: ed.pickWhich === "start" ? ed.pickWhich = "" : ed.openPick("start", startBtn) }
                            TimeField { visible: !ed.app.edAllDay || !ed.isEvent; h: ed.app.edSH; m: ed.app.edSM
                                        onChanged: function (h, m) { ed.app.setStartTime(h, m); } }
                        }
                        RowLayout {
                            visible: ed.isEvent
                            spacing: Theme.s3
                            Lbl { text: qsTr("Ends"); Layout.preferredWidth: 52 }
                            DateBtn { id: endBtn; y0: ed.app.edEY; m0: ed.app.edEMo; d0: ed.app.edED; on: ed.pickWhich === "end"
                                      onTapped: ed.pickWhich === "end" ? ed.pickWhich = "" : ed.openPick("end", endBtn) }
                            TimeField { visible: !ed.app.edAllDay; h: ed.app.edEH; m: ed.app.edEM
                                        onChanged: function (h, m) { ed.app.setEndTime(h, m); } }
                        }
                        RowLayout {
                            visible: ed.isEvent
                            spacing: Theme.s3
                            Item { Layout.preferredWidth: 52; implicitHeight: 1 }
                            AppGhost { mark: qsTr("All day"); icon: "sun"; on: ed.app.edAllDay; onTapped: ed.app.edAllDay = !ed.app.edAllDay }
                            AppGhost {
                                visible: !ed.app.edAllDay
                                icon: "globe"
                                mark: ed.app.tzLabel(ed.app.edTz)
                                on: ed.app.edTz.length > 0
                                onTapped: ed.app.openTzMenu()
                            }
                            Text {
                                Layout.fillWidth: true
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: ed.app.edSpanText()
                                color: ed.app.edSpanBad() ? Theme.swaDangerMi : Theme.swaTextLabel
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption + 1
                                elide: Text.ElideRight
                            }
                        }

                        // the zoned event, on THIS machine's clock
                        RowLayout {
                            visible: ed.isEvent && !ed.app.edAllDay && ed.app.edTz.length > 0 && ed.app.edTzNote.length > 0
                            spacing: Theme.s3
                            Item { Layout.preferredWidth: 52; implicitHeight: 1 }
                            Text {
                                objectName: "tzNote"
                                Layout.fillWidth: true
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: ed.app.edTzNote
                                color: Theme.swaWeave
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption + 1
                                elide: Text.ElideRight
                            }
                        }

                        // ── repeat ──
                        RowLayout {
                            Layout.topMargin: Theme.s3
                            spacing: Theme.s4
                            Lbl { text: qsTr("Repeat"); Layout.preferredWidth: 52 }
                            AppSeg {
                                small: true
                                options: [{ value: "none", label: qsTr("Never") }, { value: "daily", label: qsTr("Daily") },
                                          { value: "weekly", label: qsTr("Weekly") }, { value: "monthly", label: qsTr("Monthly") },
                                          { value: "yearly", label: qsTr("Yearly") }]
                                value: ed.app.edRepeat
                                onSelected: function (v) { ed.app.setRepeat(v); }
                            }
                        }
                        RowLayout {
                            visible: ed.repeating && ed.isEvent
                            spacing: Theme.s3
                            Item { Layout.preferredWidth: 52; implicitHeight: 1 }
                            Lbl { text: qsTr("Every") }
                            AppGhost { compact: true; mark: "−"; tip: qsTr("Decrease repeat interval"); enabled: ed.app.edInterval > 1; onTapped: ed.app.edInterval = Math.max(1, ed.app.edInterval - 1) }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.preferredWidth: 22
                                horizontalAlignment: Text.AlignHCenter
                                textFormat: Text.PlainText
                                text: ed.app.edInterval
                                color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                            }
                            AppGhost { compact: true; mark: "+"; tip: qsTr("Increase repeat interval"); enabled: ed.app.edInterval < 99; onTapped: ed.app.edInterval = Math.min(99, ed.app.edInterval + 1) }
                            Lbl { text: ed.app.unitWord(ed.app.edRepeat, ed.app.edInterval) }
                        }
                        // weekly: which days
                        Row {
                            visible: ed.repeating && ed.isEvent && ed.app.edRepeat === "weekly"
                            Layout.leftMargin: 52 + Theme.s3
                            spacing: 4
                            Repeater {
                                model: 7
                                Item {
                                    id: wd
                                    required property int index
                                    readonly property int day: (wd.index + (ed.app.weekStart === 0 ? 6 : 0)) % 7      // Mon=0
                                    readonly property bool on: ed.app.weekdayOn(wd.day)
                                    width: 30; height: 30
                                    RoseFace { bare: Theme.mxBleed; SwaPlate {}
                                        plain: true; roseRadius: height / 2; small: true; on: wd.on; pressed: rfTap1.pressed; hot: wdHov.hovered
                                        anchors.fill: parent; radius: 15
                                        color: wd.on ? Theme.soften(Theme.swaAccFill, Theme.aFocus) : (wdHov.hovered ? Theme.soften(Theme.swaWashInk, Theme.aWash) : Theme.soften(Theme.swaWashInk, Theme.aFaint))
                                        border.width: Theme.hair
                                        border.color: wd.on ? Theme.swaAccInk : Theme.soften(Theme.swaWashInk, Theme.aWash)
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: ["M", "T", "W", "T", "F", "S", "S"][wd.day]
                                        color: wd.on ? Theme.swaTextValue : Theme.swaTextSoft
                                        font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
                                    }
                                    HoverHandler { id: wdHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { id: rfTap1; onTapped: ed.app.toggleWeekday(wd.day) }
                                }
                            }
                        }
                        // monthly: by date or by weekday
                        AppSeg {
                            visible: ed.repeating && ed.isEvent && ed.app.edRepeat === "monthly"
                            Layout.leftMargin: 52 + Theme.s3
                            small: true
                            options: [{ value: 0, label: qsTr("On day %1").arg(ed.app.edD) },
                                      { value: ed.app.nthOfStart(), label: qsTr("On the %1").arg(ed.app.nthLabel(ed.app.nthOfStart())) }]
                            value: ed.app.edMonthNth === 0 ? 0 : ed.app.nthOfStart()
                            onSelected: function (v) { ed.app.edMonthNth = v; }
                        }
                        RowLayout {
                            visible: ed.repeating && ed.isEvent
                            spacing: Theme.s3
                            Lbl { text: qsTr("Stops"); Layout.preferredWidth: 52 }
                            AppSeg {
                                small: true
                                options: [{ value: "never", label: qsTr("Never") }, { value: "until", label: qsTr("On a date") }, { value: "count", label: qsTr("After") }]
                                value: ed.app.edEnds
                                onSelected: function (v) { ed.app.setEnds(v); }
                            }
                            DateBtn {
                                id: untilBtn
                                visible: ed.app.edEnds === "until"
                                readonly property var ud: ed.app.untilDate()
                                y0: untilBtn.ud.getFullYear(); m0: untilBtn.ud.getMonth(); d0: untilBtn.ud.getDate()
                                on: ed.pickWhich === "until"
                                onTapped: ed.pickWhich === "until" ? ed.pickWhich = "" : ed.openPick("until", untilBtn)
                            }
                            AppGhost { visible: ed.app.edEnds === "count"; compact: true; mark: "−"; tip: qsTr("Fewer occurrences"); enabled: ed.app.edCount > 1; onTapped: ed.app.edCount = Math.max(1, ed.app.edCount - 1) }
                            Text {
                                visible: ed.app.edEnds === "count"
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: ed.app.edCount === 1 ? qsTr("1 time") : qsTr("%1 times").arg(ed.app.edCount)
                                color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                            }
                            AppGhost { visible: ed.app.edEnds === "count"; compact: true; mark: "+"; tip: qsTr("More occurrences"); enabled: ed.app.edCount < 999; onTapped: ed.app.edCount = Math.min(999, ed.app.edCount + 1) }
                        }
                        Text {
                            visible: ed.repeating
                            Layout.leftMargin: 52 + Theme.s3
                            Layout.fillWidth: true
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: "↻  " + ed.app.edRuleText()
                            color: Theme.swaIcePrime
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            elide: Text.ElideRight
                        }
                        RowLayout {
                            visible: !ed.isEvent && ed.app.edId.length > 0
                            spacing: Theme.s3
                            Item { Layout.preferredWidth: 52; implicitHeight: 1 }
                            AppGhost { icon: "check"; mark: ed.app.edDone ? qsTr("Done") : qsTr("Mark done"); on: ed.app.edDone; onTapped: ed.app.edDone = !ed.app.edDone }
                        }
                        // where, and anything else to remember (the left column has the room)
                        Item { implicitHeight: Theme.s2; visible: ed.isEvent }
                        SetField {
                            id: locField
                            Layout.fillWidth: true
                            visible: ed.isEvent
                            placeholder: qsTr("Location")
                            text: ed.app.edLocation
                            FieldMenu { target: parent.inputItem }
                            onEdited: function (t) { ed.app.edLocation = t; }
                            Connections { target: ed.app; function onDlgChanged() { if (ed.app.dlg) locField.text = ed.app.edLocation; } }
                        }
                        SetField {
                            id: invField
                            objectName: "inviteesField"
                            Layout.fillWidth: true
                            visible: ed.isEvent
                            placeholder: qsTr("Invitees: names or emails, separated by commas")
                            text: ed.app.edInvitees
                            FieldMenu { target: parent.inputItem }
                            onEdited: function (t) { ed.app.edInvitees = t; }
                            Connections { target: ed.app; function onDlgChanged() { if (ed.app.dlg) invField.text = ed.app.edInvitees; } }
                        }
                        Flow {
                            visible: ed.isEvent && ed.app.inviteesParsed(ed.app.edInvitees).length > 0
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            Repeater {
                                model: ed.app.inviteesParsed(ed.app.edInvitees)
                                delegate: Rectangle { property color swaInk: Theme.swaFill(modelData.mail ? Theme.swaAccInk : Theme.swaTextValue, modelData.mail ? 0.18 : 0.08); SwaPool {}
                                    required property var modelData
                                    width: chipT.implicitWidth + 2 * Theme.s4
                                    height: 22
                                    radius: 11
                                    color: Theme.mxBleed ? "transparent" : Theme.soften(modelData.mail ? Theme.swaAccInk : Theme.swaTextValue, modelData.mail ? 0.18 : 0.08)
                                    border.width: Theme.hair
                                    border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashInk, Theme.aWash)
                                    Text {
                                        id: chipT
                                        anchors.centerIn: parent
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: modelData.label
                                        color: Theme.swaTextValue
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption + 1
                                    }
                                }
                            }
                        }
                        SetField {
                            id: notesField
                            Layout.fillWidth: true
                            visible: ed.isEvent
                            placeholder: qsTr("Notes")
                            text: ed.app.edNotes
                            FieldMenu { target: parent.inputItem }
                            onEdited: function (t) { ed.app.edNotes = t; }
                            Connections { target: ed.app; function onDlgChanged() { if (ed.app.dlg) notesField.text = ed.app.edNotes; } }
                        }
                    }

                    // ═══ RIGHT: where it lives, how it tells you ═══
                    ColumnLayout {
                        visible: ed.isEvent
                        Layout.preferredWidth: Math.min(340, card.width * 0.42)
                        Layout.maximumWidth: Math.min(340, card.width * 0.42)
                        Layout.alignment: Qt.AlignTop
                        spacing: Theme.s3
                        AppCap { ruled: true; Layout.fillWidth: true; visible: ed.app.calendars.length > 1; label: qsTr("Calendar") }
                        Flow {
                            visible: ed.app.calendars.length > 1
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: ed.app.calendars
                                DotChip {
                                    required property var modelData
                                    visible: ed.app.calWritable(modelData)   // a subscribed feed is read-only: nothing can be put on it
                                    text: modelData.name
                                    dot: ed.app.slotColour(modelData.colour)
                                    on: ed.app.edCal === modelData.id
                                    onTapped: ed.app.edCal = modelData.id
                                }
                            }
                        }
                        AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Category") }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: ed.app.cats
                                DotChip {
                                    required property var modelData
                                    text: modelData
                                    dot: Theme.swaCalCategoryColor(modelData)
                                    on: ed.app.edCat === modelData
                                    onTapped: ed.app.edCat = modelData
                                }
                            }
                        }
                        AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Alerts") }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: ed.app.edAlerts
                                Item {
                                    id: al
                                    required property var modelData
                                    required property int index
                                    implicitWidth: alBtn.implicitWidth; implicitHeight: 32
                                    width: implicitWidth; height: 32
                                    AppGhost { id: alBtn; icon: "bell"; mark: ed.app.alertLabel(al.modelData) + "      "; on: true
                                               onTapped: ed.app.removeAlert(al.index) }
                                    SetGlyph { mx: Theme.mx; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                                               name: "x"; size: 12; color: Theme.swaTextSoft }
                                }
                            }
                            AppGhost {
                                visible: ed.app.edAlerts.length < 5
                                icon: "plus"
                                mark: ed.app.edAlerts.length ? qsTr("Add") : qsTr("Add an alert")
                                onTapped: ed.app.openAlertMenu()
                            }
                        }
                    }
                }

                Text {
                    visible: ed.app.edError.length > 0
                    Layout.fillWidth: true
                    Layout.leftMargin: card.side; Layout.rightMargin: card.side
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: ed.app.edError
                    color: Theme.swaDangerMi
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    wrapMode: Text.WordWrap
                }
                RowLayout {
                    id: foot
                    Layout.fillWidth: true
                    Layout.topMargin: whole.on ? Theme.s5 : Theme.s2          // the frame's own foot, and the gap under it
                    spacing: Theme.s3
                    AppGhost {
                        visible: ed.app.edId.length > 0
                        icon: "trash"; mark: qsTr("Delete"); danger: true
                        onTapped: ed.app.deleteFromDialog()
                    }
                    AppGhost {
                        visible: ed.app.edId.length > 0 && ed.isEvent
                        icon: "copy"; mark: qsTr("Duplicate")
                        onTapped: ed.app.duplicateFromDialog()
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Ctrl+Enter saves")
                        color: Theme.swaTextLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                    }
                    AppGhost { mark: qsTr("Cancel"); onTapped: ed.app.closeDialog() }
                    AppGhost { mark: qsTr("Save"); on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: ed.app.saveDialog() }
                }
            }
        }

        // ── the date picker ──
        Item {
            id: picker
            visible: ed.pickWhich.length > 0
            x: ed.pickAt.x; y: ed.pickAt.y
            z: 10
            width: 232; height: pickMonth.implicitHeight + 2 * Theme.s4
            SmoothRect { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
                anchors.fill: parent
                radius: Theme.r2
                color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
                border.width: Theme.hair
                border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, Theme.aBorder)
            }
            BoardFrame { anchors.fill: parent; radius: Theme.r2; pool: false }
            MouseArea { anchors.fill: parent }
            CalMiniMonth {
                id: pickMonth
                host: ed.app; hostRank: 8          // T-0304: the date picker of a closed editor: last
                x: Theme.s4; y: Theme.s4
                width: parent.width - 2 * Theme.s4
                weekStart: ed.app.weekStart
                todayIso: ed.app.todayIso
                selIso: ed.pickWhich === "end" ? ed.app.iso(ed.app.edEY, ed.app.edEMo, ed.app.edED)
                      : ed.pickWhich === "until" ? ed.app.edUntil : ed.app.iso(ed.app.edY, ed.app.edM, ed.app.edD)
                rangeA: ed.isEvent ? ed.app.iso(ed.app.edY, ed.app.edM, ed.app.edD) : ""
                rangeB: ed.isEvent ? ed.app.iso(ed.app.edEY, ed.app.edEMo, ed.app.edED) : ""
                onPicked: function (y, m, d) { ed.picked(y, m, d); }
            }
        }
    }
}
