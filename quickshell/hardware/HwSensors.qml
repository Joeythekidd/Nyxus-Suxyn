import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── SENSORS (tab id "Thermal" kept: Settings › Hardware "Opens on" uses it) ──
// Every hwmon channel — temperature, fan, voltage, current, power, energy —
// plus the GPU, the firmware thermal zones with their trip points and the
// kernel's cooling devices. Each row: a three-minute trace, the reading,
// the lowest and highest seen since this window opened, and the limit.
ColumnLayout {
    id: hw
    required property var win
    property alias sensList: sensList
    anchors.fill: parent
    visible: win.view === "Thermal"
    spacing: Theme.s4
    // T-0246: the names' column; the three minutes take the width that is left (they stood in 150 px at the far right of
    // an empty half)
    readonly property int nameW: Math.round(Math.max(130, Math.min(Theme.typePx(280), hw.width * 0.24)))
    HwPageHead {
        title: qsTr("Sensors")
        // never-loaded says whether the read failed; good-then-fail marks the frozen readings as the last
        // ones instead of claiming "updates every N s" over numbers that stopped moving
        line: !hw.win.sensLoaded ? (hw.win.sensFailed ? qsTr("The sensors could not be read.") : qsTr("Reading every sensor…"))
              : qsTr("%1 chips · %2 readings · warn above %3%4 · %5")
                    .arg((hw.win.sens.chips || []).length).arg(hw.win.sensRows.filter(function (r) { return !r.head; }).length)
                    .arg(hw.win.toDisplay(hw.win.warnTemp)).arg(hw.win.degSuffix())
                    .arg(hw.win.sensFailed ? qsTr("readings stopped — showing the last ones")
                                           : qsTr("updates every %1 s").arg(Math.round(hw.win.pollMs / 1000)))
        HwIceBtn { visible: hw.win.sensFailed; text: qsTr("Retry"); onTapped: hw.win.kick(hw.win.refSensSnap) }
        AppSeg {
            small: true
            options: win.sensKinds
            value: win.sensKind
            onSelected: function (v) { win.sensKind = v; }
        }
        HwIceBtn { text: qsTr("Reset min/max"); onTapped: win.resetMinMax() }
    }
    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
        // column header
        RowLayout {
            id: sensHead
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.s3
            anchors.leftMargin: Theme.s5
            anchors.rightMargin: Theme.s7
            height: 22
            spacing: Theme.s4
            Repeater {
                model: [{ t: qsTr("SENSOR"), w: -1 }, { t: qsTr("LAST 3 MIN"), w: 0 }, { t: qsTr("NOW"), w: 92 }, { t: qsTr("MIN"), w: 78 }, { t: qsTr("MAX"), w: 78 }, { t: qsTr("LIMIT"), w: 84 }]
                Text {
                    required property var modelData
                    renderType: Theme.textCrisp
                    Layout.fillWidth: modelData.w === 0
                    Layout.preferredWidth: modelData.w < 0 ? hw.nameW : modelData.w
                    horizontalAlignment: modelData.w <= 0 ? Text.AlignLeft : Text.AlignRight
                    text: modelData.t
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackMicro
                }
            }
        }
        HwStay { list: sensList; rows: function () { return win.sensRows; }; shown: win.sensKind }
        ListView {
            id: sensList
            anchors.fill: parent
            anchors.topMargin: sensHead.height + Theme.s4
            anchors.margins: Theme.s3
            clip: true
            activeFocusOnTab: true
            boundsBehavior: Flickable.StopAtBounds
            // by their keys: a new reading changes the words in the lines there are, and the list stands still under the hand
            model: ScriptModel { values: win.sensRows; objectProp: "key" }
            currentIndex: win.rowIndex(win.sensRows, win.sensSel)
            highlightFollowsCurrentItem: false
            onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
            Keys.onPressed: function (ev) {
                var ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier;
                var r = win.sensRows[win.rowIndex(win.sensRows, win.sensSel)];
                var page = Math.max(1, Math.floor(sensList.height / 30));
                if (ev.key === Qt.Key_Down) win.moveSens(1);
                else if (ev.key === Qt.Key_Up) win.moveSens(-1);
                else if (ev.key === Qt.Key_PageDown) win.moveSens(page);
                else if (ev.key === Qt.Key_PageUp) win.moveSens(-page);
                else if (ev.key === Qt.Key_Home) win.moveSens(-100000);
                else if (ev.key === Qt.Key_End) win.moveSens(100000);
                else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && shift)) && r) win.sensMenu(r);
                else if (ctrl && ev.key === Qt.Key_C && r) { hw.win.copyText(hw.win.sensLine(r), qsTr("Reading copied")); }
                else return;
                ev.accepted = true;
            }
            delegate: Item {
                id: sr
                required property var modelData
                readonly property var ch: modelData.head ? null : modelData.ch
                readonly property int step: modelData.head ? 0 : hw.win.sensStep(sr.ch)
                readonly property bool hot: sr.step > 0
                width: sensList.width - Theme.s4
                height: modelData.head ? 32 : ((modelData.ch && (modelData.ch.note || (modelData.ch.raw && modelData.ch.raw !== modelData.ch.label))) ? 36 : 28)
                HoverHandler { id: srHov }
                TapHandler { id: rfTap1; onTapped: { sensList.forceActiveFocus(); win.sensSel = sr.modelData.key; } }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { win.sensSel = sr.modelData.key; win.sensMenu(sr.modelData); } }
                RoseFace {
                    plain: true; asRow: true; on: win.sensSel === sr.modelData.key; pressed: rfTap1.pressed; hot: srHov.hovered; rowLit: sensList.activeFocus ? 0.5 : 0.28
                    anchors.fill: parent
                    anchors.topMargin: 1
                    anchors.bottomMargin: 1
                    radius: 5
                    visible: !sr.modelData.head
                    color: win.sensSel === sr.modelData.key ? FaceKit.instWashHot : (srHov.hovered ? FaceKit.instWash : "transparent")
                    border.width: win.sensSel === sr.modelData.key && sensList.activeFocus ? 1 : 0
                    border.color: win.iceFocus
                }
                // chip / group header
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s2
                    anchors.topMargin: Theme.s3
                    visible: sr.modelData.head
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: sr.modelData.head ? String(sr.modelData.label).toUpperCase() : ""
                        color: FaceKit.instAcc
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        font.weight: Theme.wStrong
                        font.letterSpacing: Theme.trackMicro
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: sr.modelData.head ? sr.modelData.sub : ""
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        elide: Text.ElideRight
                    }
                }
                // a reading
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    anchors.rightMargin: Theme.s3
                    visible: !sr.modelData.head
                    spacing: Theme.s4
                    ColumnLayout {
                        Layout.fillWidth: false
                        Layout.preferredWidth: hw.nameW - 1
                        spacing: 0
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: sr.ch ? sr.ch.label : ""
                            color: Theme.swaText
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            visible: !!(sr.ch && (sr.ch.note || (sr.ch.raw && sr.ch.raw !== sr.ch.label)))
                            textFormat: Text.PlainText
                            text: sr.ch ? (sr.ch.note ? sr.ch.note : (sr.ch.raw && sr.ch.raw !== sr.ch.label ? sr.ch.raw : "")) : ""
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            elide: Text.ElideRight
                        }
                    }
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: 4
                        Layout.bottomMargin: 4
                        SetSpark {
                            anchors.fill: parent
                            readonly property var series: sr.ch ? (win.sensHist[sr.ch.id] || []) : []
                            visible: series.length > 1
                            values: series
                            hot: sr.hot
                            lineWidth: 1.2
                            on: sr.hot ? win.heat : FaceKit.instAcc
                        }
                        SetPips {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: 6
                            visible: !!sr.ch && sr.ch.kind === "cool"
                            frac: sr.ch && sr.ch.max ? Number(sr.ch.value) / Number(sr.ch.max) : 0
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.preferredWidth: 92
                        horizontalAlignment: Text.AlignRight
                        text: !sr.ch ? "" : (sr.ch.kind === "cool" ? (sr.ch.value + " / " + sr.ch.max) : win.fmtSens(sr.ch.kind, sr.ch.value))
                        color: sr.step === 2 ? Theme.swaDangerMi : sr.step === 1 ? Theme.swaWarnMi : Theme.swaText
                        font.family: Theme.swaNum
                        font.pixelSize: Theme.tLabel
                        font.weight: Theme.wStrong
                        font.features: ({ "tnum": 1 })
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.preferredWidth: 78
                        horizontalAlignment: Text.AlignRight
                        text: sr.ch && sr.ch.kind !== "cool" && win.sensLo[sr.ch.id] !== undefined ? win.fmtSens(sr.ch.kind, win.sensLo[sr.ch.id]) : "—"
                        color: FaceKit.instMuted
                        font.family: Theme.swaNum
                        font.pixelSize: Theme.tCaption
                        font.features: ({ "tnum": 1 })
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.preferredWidth: 78
                        horizontalAlignment: Text.AlignRight
                        text: sr.ch && sr.ch.kind !== "cool" && win.sensHi[sr.ch.id] !== undefined ? win.fmtSens(sr.ch.kind, win.sensHi[sr.ch.id]) : "—"
                        color: FaceKit.instMuted
                        font.family: Theme.swaNum
                        font.pixelSize: Theme.tCaption
                        font.features: ({ "tnum": 1 })
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.preferredWidth: 84
                        horizontalAlignment: Text.AlignRight
                        text: {
                            if (!sr.ch || sr.ch.kind === "cool")
                                return "";
                            if (sr.ch.crit !== null && sr.ch.crit !== undefined)
                                return qsTr("crit %1").arg(win.fmtSens(sr.ch.kind, sr.ch.crit));
                            if (sr.ch.max !== null && sr.ch.max !== undefined)
                                return qsTr("max %1").arg(win.fmtSens(sr.ch.kind, sr.ch.max));
                            return "—";
                        }
                        color: FaceKit.instDim
                        font.family: Theme.swaNum
                        font.pixelSize: Theme.tMicro
                        font.features: ({ "tnum": 1 })
                        elide: Text.ElideRight
                    }
                }
            }
        }
        ScrollRail { flick: sensList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: sensHead.height + Theme.s4 }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            visible: win.sensLoaded && win.sensRows.length === 0
            text: qsTr("No %1 sensors on this machine.").arg(win.sensKind === "in" ? qsTr("voltage") : (win.sensKind === "curr" ? qsTr("current") : (win.sensKind === "power" ? qsTr("power") : win.sensKind)))
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
        }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            visible: !hw.win.sensLoaded && hw.win.sensFailed
            text: qsTr("The sensors could not be read. Retry is in the header.")
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
        }
    }
}
