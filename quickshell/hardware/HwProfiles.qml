import ".."
import "../appkit"
import "../sysmon"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── PROFILES ──────────────────────────────────────────────
// Each card is a profile by NAME; the governor / boost / EPP it sets is the small line.
// Below, a real editor: name, description, governor, energy preference, boost, fans,
// Apply / Save / Duplicate / New / Delete (Delete asks in-page).
Flickable {
    id: profFlick
    required property var win
    property alias descField: descField
    property alias editEppChoice: editEppChoice
    property alias editFanChoice: editFanChoice
    property alias editGovChoice: editGovChoice
    property alias nameField: nameField
    anchors.fill: parent
    visible: win.view === "Profiles"
    clip: true
    contentWidth: width
    contentHeight: profCol.height
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentHeight > height + 1
    // T-0246: the editor is one list, a setting on each line: its name, what the machine runs NOW, and what this profile
    // sets. It says what applying it does without saying anything twice, and the lines share the card's height (the
    // controls stood at the far right of their names, over a bare half).
    readonly property bool narrow: profFlick.width < 760
    // the widths of the list's first two columns
    readonly property var cols: [Math.round(Math.min(Theme.typePx(130), profFlick.width * (profFlick.narrow ? 0.22 : 0.13))), Math.round(Math.min(Theme.typePx(150), profFlick.width * (profFlick.narrow ? 0.2 : 0.12)))]
    readonly property real aboutW: profFlick.width >= 1300 ? Math.round(profFlick.width * 0.2) : 0      // the list's last column
    readonly property var kept: profFlick.win.kept
    readonly property bool changesAny: (HardwareCaps.canSetGovernor && profFlick.win.editGov.length > 0) || (HardwareCaps.canSetEpp && win.editEpp.length > 0)
                                       || win.hasBoost || HardwareCaps.canSetFan || !!win.ecState || win.hasPower
    function offered(cap, v) { return !!cap && (cap.choices || []).indexOf(v) >= 0; }
    component Head: Text {
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        color: FaceKit.instDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tMicro
        font.weight: Theme.wStrong
        font.letterSpacing: Theme.trackMicro
        elide: Text.ElideRight
    }
    component Word: Text {
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        color: FaceKit.instMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        elide: Text.ElideRight
    }
    // one setting: a hairline, its name, what runs now, and the control (or the word that says why there is none)
    component Line: Item {
        id: ln
        required property var cols
        property string label: ""
        property string now: ""
        property bool differs: false                  // applying the profile would change it
        property string about: ""                    // what the setting does, where the window has the room for it
        property real aboutW: 0
        default property alias ctl: ctlRow.data
        Layout.fillWidth: true
        Layout.fillHeight: true
        implicitHeight: Math.max(34, ctlRow.implicitHeight)
        Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; height: 1; color: FaceKit.instLineSoft }
        RowLayout {
            anchors.fill: parent
            spacing: Theme.s4
            Word { Layout.preferredWidth: ln.cols[0]; text: ln.label; color: Theme.swaText }
            Word { Layout.preferredWidth: ln.cols[1]; text: ln.now; color: ln.differs ? FaceKit.instMuted : FaceKit.instDim }
            RowLayout { id: ctlRow; Layout.fillWidth: true; spacing: Theme.s3 }
            Word { visible: ln.aboutW > 0; Layout.preferredWidth: ln.aboutW; Layout.maximumWidth: ln.aboutW; text: ln.about; color: FaceKit.instDim; wrapMode: Text.WordWrap; maximumLineCount: 3 }
        }
    }
ColumnLayout {
    id: profCol
    width: profFlick.width
    height: Math.max(profFlick.height, implicitHeight)
    spacing: Theme.s4
    HwPageHead {
        title: qsTr("Profiles")
        // an unreadable file is said with its reason — the old page dropped the error and showed nothing
        line: profFlick.win.profFailed ? (qsTr("The profiles could not be read: %1").arg(profFlick.win.profError.length ? profFlick.win.profError : qsTr("unknown error"))
                                          + (profFlick.win.profLoaded ? " · " + qsTr("showing the last good list") : ""))
              : (profFlick.win.profInUse >= 0 ? qsTr("In use: %1 · double-click a card to apply it").arg(profFlick.win.profiles[profFlick.win.profInUse].name)
                                              : qsTr("The machine's current settings match no saved profile · double-click a card to apply it"))
        HwIceBtn { visible: profFlick.win.profFailed; text: qsTr("Retry"); onTapped: profFlick.win.kick(profFlick.win.refProfList) }
        HwIceBtn { text: qsTr("New profile"); onTapped: profFlick.win.kick(profFlick.win.refProfNew) }
    }
    GridLayout {
        id: profileGrid
        Layout.fillWidth: true
        columns: Math.max(1, Math.min(win.profiles.length, win.gridColumns(4, 140, width)))
        rowSpacing: Theme.s3
        columnSpacing: Theme.s3
        Repeater {
            model: win.profiles
            Item {
                id: pcard
                required property var modelData
                required property int index
                readonly property bool sel: pcard.index === win.profIdx
                readonly property bool used: pcard.index === win.profInUse
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(104, pcBody.implicitHeight + Theme.s4 * 2)
                HoverHandler { id: pcHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: win.loadEditor(pcard.index); onDoubleTapped: win.applyProfile(pcard.modelData) }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { win.loadEditor(pcard.index); win.profMenu(pcard.index); } }
                SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
                    anchors.fill: parent
                    cut: Theme.instChamfer
                    edge: pcard.sel ? win.iceFocus : (pcHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft)
                    fill: pcard.sel ? FaceKit.instWashHot : (pcHov.hovered ? FaceKit.instWash : FaceKit.a(Theme.swaVoid, 0.34))
                }
                ColumnLayout {
                    id: pcBody
                    anchors.fill: parent
                    anchors.margins: Theme.s4
                    anchors.leftMargin: Theme.s5
                    spacing: Theme.s1
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: String(pcard.modelData.name || qsTr("Profile"))
                            color: Theme.swaText
                            font.family: Theme.fUiTitle; font.features: Theme.swaTnum
                            font.pixelSize: Theme.instTRead
                            font.weight: Theme.swaHeroW(Font.Bold)
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: Theme.instTTitle
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                        }
                        SetPill { visible: pcard.used; text: qsTr("in use"); level: 0 }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: String(pcard.modelData.description || "")
                        visible: text.length > 0
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.WordWrap
                        maximumLineCount: 3
                    }
                    Item { Layout.fillHeight: true }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: win.profLine(pcard.modelData)
                        color: FaceKit.instDim
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.tMicro
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                    }
                }
            }
        }
    }
    // ── the editor ──
    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: edCol.implicitHeight + Theme.s6 * 2
        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
        ColumnLayout {
            id: edCol
            anchors.fill: parent
            anchors.margins: Theme.s6
            spacing: Theme.s4
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("EDIT PROFILE")
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackMicro
                }
                SetPill { visible: profFlick.win.editDirty; text: qsTr("unsaved changes"); level: 1 }
                Item { Layout.fillWidth: true }
                Text {
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: profFlick.win.profiles.length ? qsTr("%1 of %2").arg(profFlick.win.profIdx + 1).arg(profFlick.win.profiles.length) : ""
                    color: FaceKit.instDim
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tMicro
                }
            }
            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: profFlick.narrow ? 1 : 2
                columnSpacing: Theme.s8
                rowSpacing: Theme.s5
                // left: what it is called, and how the machine goes while you try it
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: !profFlick.narrow
                    Layout.preferredWidth: 2
                    spacing: Theme.s2
                    AppCap { label: qsTr("Name") }
                    AppField {
                        id: nameField
                        Layout.fillWidth: true
                        hint: qsTr("Profile name")
                        onEdited: function (t) { profFlick.win.editName = t; }
                    }
                    AppCap { label: qsTr("Description"); Layout.topMargin: Theme.s3 }
                    AppField {
                        id: descField
                        Layout.fillWidth: true
                        hint: qsTr("What it is for — e.g. quiet for calls")
                        onEdited: function (t) { profFlick.win.editDesc = t; }
                    }
                    AppCap { label: qsTr("The machine, last 3 min"); Layout.topMargin: Theme.s4 }
                    SmTrend {
                        win: profFlick.kept
                        Layout.fillHeight: true
                        Layout.minimumHeight: 52
                        Layout.preferredHeight: 76
                        label: qsTr("Processor heat")
                        value: profFlick.win.cpuTemp ? profFlick.win.tempText(profFlick.win.cpuTemp.c) : (profFlick.win.sensFailed && !profFlick.win.sensLoaded ? qsTr("could not be read") : qsTr("not reported"))
                        valueColor: profFlick.win.toneOf("heat", profFlick.win.cpuTemp ? profFlick.win.cpuTemp.c : null)
                        series: [{ key: "die", color: profFlick.kept.cTeal, label: qsTr("Processor heat") }]
                        yMax: 110
                        fmt: function (v) { return profFlick.win.tempText(v); }
                    }
                    SmTrend {
                        win: profFlick.kept
                        Layout.fillHeight: true
                        Layout.minimumHeight: 52
                        Layout.preferredHeight: 76
                        label: qsTr("Processor clock")
                        value: profFlick.win.cpu.freq ? profFlick.win.mhz(profFlick.win.cpu.freq.avg) : (profFlick.win.snapFailed && !profFlick.win.snapLoaded ? qsTr("could not be read") : qsTr("not reported"))
                        series: [{ key: "freq", color: profFlick.kept.cTeal, label: qsTr("Processor clock") }]
                        yMax: { var most = profFlick.win.hasValue(profFlick.win.cpu.hw_max_mhz) ? Number(profFlick.win.cpu.hw_max_mhz) : 0; return profFlick.visible ? profFlick.kept.topOf("freq", most) : most; }
                        floorMax: 1000
                        fmt: function (v) { return profFlick.win.mhz(v); }
                    }
                }
                // right: what it sets, beside what runs now
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 3
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.bottomMargin: Theme.s2
                        spacing: Theme.s4
                        Head { Layout.preferredWidth: profFlick.cols[0]; text: qsTr("SETTING") }
                        Head { Layout.preferredWidth: profFlick.cols[1]; text: qsTr("NOW") }
                        // "Nothing this machine can change" is the probe's answer, not a dead probe's
                        Head { Layout.fillWidth: true; text: profFlick.changesAny ? qsTr("THIS PROFILE SETS") : (profFlick.win.capsKnown ? qsTr("Nothing this machine can change.") : profFlick.win.capsUnknownText()) }
                        Head { visible: profFlick.aboutW > 0; Layout.preferredWidth: profFlick.aboutW; Layout.maximumWidth: profFlick.aboutW; text: qsTr("WHAT IT DOES") }
                    }
                    Line {
                        cols: profFlick.cols
                        label: qsTr("CPU governor")
                        aboutW: profFlick.aboutW
                        about: qsTr("The rule the processor picks its clock by.")
                        now: HardwareCaps.governor && HardwareCaps.governor.value ? String(HardwareCaps.governor.value) : "—"
                        differs: HardwareCaps.canSetGovernor && profFlick.win.editGov.length > 0 && profFlick.win.editGov !== now
                        SetChoice {
                            id: editGovChoice
                            visible: HardwareCaps.hasGovernor
                            value: profFlick.win.editGov
                            options: {
                                var out = [];
                                var ch = HardwareCaps.governor ? (HardwareCaps.governor.choices || []) : [];
                                for (var i = 0; i < ch.length; i++)
                                    out.push({ value: ch[i], label: ch[i] });
                                return out;
                            }
                            onChosen: function (v) { profFlick.win.editGov = v; }
                        }
                        Word {
                            Layout.fillWidth: true
                            text: !HardwareCaps.hasGovernor ? (profFlick.win.capsKnown ? qsTr("This machine has no cpufreq governor.") : profFlick.win.capsUnknownText())
                                  : profFlick.win.editGov.length && !profFlick.offered(HardwareCaps.governor, profFlick.win.editGov) ? qsTr("%1: not offered by this machine").arg(profFlick.win.editGov) : ""
                        }
                    }
                    Line {
                        cols: profFlick.cols
                        visible: HardwareCaps.hasEpp
                        label: qsTr("Energy preference")
                        aboutW: profFlick.aboutW
                        about: qsTr("How readily the processor gives up speed to save power.")
                        now: HardwareCaps.epp && HardwareCaps.epp.value ? String(HardwareCaps.epp.value).replace(/_/g, " ") : "—"
                        differs: HardwareCaps.canSetEpp && profFlick.win.editEpp.length > 0 && !!HardwareCaps.epp && profFlick.win.editEpp !== HardwareCaps.epp.value
                        SetChoice {
                            id: editEppChoice
                            segmentLimit: 2
                            value: profFlick.win.editEpp
                            options: {
                                var out = [{ value: "", label: qsTr("leave as is") }];
                                var ch = HardwareCaps.epp ? (HardwareCaps.epp.choices || []) : [];
                                for (var i = 0; i < ch.length; i++)
                                    out.push({ value: ch[i], label: String(ch[i]).replace(/_/g, " ") });
                                return out;
                            }
                            onChosen: function (v) { profFlick.win.editEpp = v; }
                        }
                        Item { Layout.fillWidth: true }
                    }
                    Line {
                        cols: profFlick.cols
                        label: qsTr("Turbo boost")
                        aboutW: profFlick.aboutW
                        about: qsTr("Lets the processor go over its base clock while heat and power allow it.")
                        now: profFlick.win.boost === true ? qsTr("on") : profFlick.win.boost === false ? qsTr("off") : "—"
                        differs: profFlick.win.hasBoost && profFlick.win.editBoost !== profFlick.win.boost
                        SetSwitch {
                            checked: profFlick.win.editBoost
                            enabled: profFlick.win.hasBoost
                            onToggled: function (v) { profFlick.win.editBoost = v; }
                        }
                        Item { Layout.fillWidth: true }
                    }
                    Line {
                        cols: profFlick.cols
                        label: qsTr("Fans")
                        aboutW: profFlick.aboutW
                        about: qsTr("The step the fans run at. Automatic hands them back to the firmware.")
                        now: HardwareCaps.canSetFan && String(HardwareCaps.fanMode).length ? profFlick.win.fanLabel(HardwareCaps.fanMode) : profFlick.win.ecState && profFlick.win.ecState.fan_mode ? String(profFlick.win.ecState.fan_mode) : "—"
                        differs: HardwareCaps.canSetFan && profFlick.win.editFan.length > 0 && profFlick.win.editFan !== HardwareCaps.fanMode
                        SetChoice {
                            id: editFanChoice
                            visible: HardwareCaps.canSetFan
                            value: profFlick.win.editFan
                            options: {
                                var out = [];
                                for (var i = 0; i < HardwareCaps.fanModes.length; i++) {
                                    var m = HardwareCaps.fanModes[i];
                                    out.push({ value: m.value, label: profFlick.win.fanLabel(m.value) });
                                }
                                return out;
                            }
                            onChosen: function (v) { profFlick.win.editFan = v; }
                        }
                        Word {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            maximumLineCount: 3
                            text: HardwareCaps.canSetFan ? ""
                                  : profFlick.win.ecState ? qsTr("Fan speed is run by the embedded controller (mode %1); profiles do not change it on this machine.").arg(profFlick.win.ecState.fan_mode)
                                  : (profFlick.win.capsKnown ? qsTr("This machine does not let software set the fans.") : profFlick.win.capsUnknownText())
                        }
                    }
                    Line {
                        cols: profFlick.cols
                        visible: profFlick.win.hasPower
                        label: qsTr("Power mode")
                        aboutW: profFlick.aboutW
                        about: qsTr("The mode of the whole system, as on the Power page.")
                        now: profFlick.win.profile.length ? profFlick.win.powerLabel(profFlick.win.profile) : "—"
                        Word { Layout.fillWidth: true; text: qsTr("Power mode follows the profile name") }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                HwIceBtn {
                    text: qsTr("Apply now")
                    primary: true
                    onTapped: {
                        if (profFlick.win.editDirty)
                            profFlick.win.saveEditor();
                        if (profFlick.win.profIdx >= 0 && profFlick.win.profIdx < profFlick.win.profiles.length)
                            profFlick.win.applyProfile({ name: profFlick.win.editName, governor: profFlick.win.editGov, boost: profFlick.win.editBoost, epp: profFlick.win.editEpp, fan_mode: profFlick.win.editFan, fan_pwm_pct: profFlick.win.profiles[profFlick.win.profIdx].fan_pwm_pct });
                    }
                }
                HwIceBtn { text: qsTr("Save"); enabled: profFlick.win.editDirty; onTapped: profFlick.win.saveEditor() }
                HwIceBtn { text: qsTr("Revert"); visible: profFlick.win.editDirty; onTapped: profFlick.win.loadEditor(profFlick.win.profIdx) }
                HwIceBtn { text: qsTr("Duplicate"); onTapped: profFlick.win.dupProfile() }
                Item { Layout.fillWidth: true }
                SetButton {
                    small: true
                    ghost: true
                    danger: true
                    text: qsTr("Delete…")
                    enabled: profFlick.win.profiles.length > 1
                    onClicked: profFlick.win.askDeleteProfile(profFlick.win.profIdx)
                }
            }
        }
    }
}
}
