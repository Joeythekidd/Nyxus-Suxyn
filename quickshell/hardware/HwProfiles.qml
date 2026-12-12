import ".."
import "../appkit"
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
ColumnLayout {
    id: profCol
    width: profFlick.width
    height: Math.max(profFlick.height, implicitHeight)
    spacing: Theme.s4
    HwPageHead {
        title: qsTr("Profiles")
        line: win.profInUse >= 0 ? qsTr("In use: %1 · double-click a card to apply it").arg(win.profiles[win.profInUse].name)
                                 : qsTr("The machine's current settings match no saved profile · double-click a card to apply it")
        HwIceBtn { text: qsTr("New profile"); onTapped: win.kick(win.refProfNew) }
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
                            font.family: Theme.swaTech; font.features: Theme.swaTnum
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
                SetPill { visible: win.editDirty; text: qsTr("unsaved changes"); level: 1 }
                Item { Layout.fillWidth: true }
                Text {
                    renderType: Theme.textCrisp
                    text: win.profiles.length ? qsTr("%1 of %2").arg(win.profIdx + 1).arg(win.profiles.length) : ""
                    color: FaceKit.instDim
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tMicro
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s8
                // left: identity
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    spacing: Theme.s2
                    AppCap { label: qsTr("Name") }
                    AppField {
                        id: nameField
                        Layout.fillWidth: true
                        hint: qsTr("Profile name")
                        onEdited: function (t) { win.editName = t; }
                    }
                    AppCap { label: qsTr("Description"); Layout.topMargin: Theme.s3 }
                    AppField {
                        id: descField
                        Layout.fillWidth: true
                        hint: qsTr("What it is for — e.g. quiet for calls")
                        onEdited: function (t) { win.editDesc = t; }
                    }
                    AppCap { label: qsTr("What applying it does"); Layout.topMargin: Theme.s3 }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: {
                            var b = [];
                            if (HardwareCaps.canSetGovernor && win.editGov) b.push(qsTr("CPU governor → %1").arg(win.editGov));
                            if (HardwareCaps.canSetEpp && win.editEpp) b.push(qsTr("Energy preference → %1").arg(win.editEpp.replace(/_/g, " ")));
                            if (win.hasBoost) b.push(qsTr("Turbo boost → %1").arg(win.editBoost ? qsTr("on") : qsTr("off")));
                            if (HardwareCaps.canSetFan) b.push(qsTr("Fans → %1").arg(win.fanLabel(win.editFan)));
                            else if (win.ecState) b.push(qsTr("Fans stay with the embedded controller (%1)").arg(win.ecState.fan_mode));
                            if (win.hasPower) b.push(qsTr("Power mode follows the profile name"));
                            return b.length ? "• " + b.join("\n• ") : qsTr("Nothing this machine can change.");
                        }
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.WordWrap
                        lineHeight: 1.25
                    }
                    Item { Layout.fillHeight: true }
                }
                // right: what it sets
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    spacing: Theme.s3
                    AppCap { label: qsTr("CPU governor") }
                    SetChoice {
                        id: editGovChoice
                        Layout.fillWidth: true
                        visible: HardwareCaps.hasGovernor
                        value: win.editGov
                        options: {
                            var out = [];
                            var ch = HardwareCaps.governor ? (HardwareCaps.governor.choices || []) : [];
                            for (var i = 0; i < ch.length; i++)
                                out.push({ value: ch[i], label: ch[i] });
                            return out;
                        }
                        onChosen: function (v) { win.editGov = v; }
                    }
                    AppCap { label: qsTr("Energy preference"); visible: HardwareCaps.hasEpp }
                    SetChoice {
                        id: editEppChoice
                        Layout.fillWidth: true
                        visible: HardwareCaps.hasEpp
                        value: win.editEpp
                        options: {
                            var out = [{ value: "", label: qsTr("leave as is") }];
                            var ch = HardwareCaps.epp ? (HardwareCaps.epp.choices || []) : [];
                            for (var i = 0; i < ch.length; i++)
                                out.push({ value: ch[i], label: String(ch[i]).replace(/_/g, " ") });
                            return out;
                        }
                        onChosen: function (v) { win.editEpp = v; }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.s2
                        AppCap { label: qsTr("Turbo boost") }
                        Item { Layout.fillWidth: true }
                        SetSwitch {
                            checked: win.editBoost
                            enabled: win.hasBoost
                            onToggled: function (v) { win.editBoost = v; }
                        }
                    }
                    AppCap { label: qsTr("Fans"); visible: HardwareCaps.canSetFan }
                    SetChoice {
                        id: editFanChoice
                        Layout.fillWidth: true
                        visible: HardwareCaps.canSetFan
                        value: win.editFan
                        options: {
                            var out = [];
                            for (var i = 0; i < HardwareCaps.fanModes.length; i++) {
                                var m = HardwareCaps.fanModes[i];
                                out.push({ value: m.value, label: win.fanLabel(m.value) });
                            }
                            return out;
                        }
                        onChosen: function (v) { win.editFan = v; }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        visible: !HardwareCaps.canSetFan
                        text: win.ecState ? qsTr("Fan speed is run by the embedded controller (mode %1); profiles do not change it on this machine.").arg(win.ecState.fan_mode)
                                          : qsTr("This machine does not let software set the fans.")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        wrapMode: Text.WordWrap
                    }
                    Item { Layout.fillHeight: true }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                HwIceBtn {
                    text: qsTr("Apply now")
                    primary: true
                    onTapped: {
                        if (win.editDirty)
                            win.saveEditor();
                        if (win.profIdx >= 0 && win.profIdx < win.profiles.length)
                            win.applyProfile({ name: win.editName, governor: win.editGov, boost: win.editBoost, epp: win.editEpp, fan_mode: win.editFan, fan_pwm_pct: win.profiles[win.profIdx].fan_pwm_pct });
                    }
                }
                HwIceBtn { text: qsTr("Save"); enabled: win.editDirty; onTapped: win.saveEditor() }
                HwIceBtn { text: qsTr("Revert"); visible: win.editDirty; onTapped: win.loadEditor(win.profIdx) }
                HwIceBtn { text: qsTr("Duplicate"); onTapped: win.dupProfile() }
                Item { Layout.fillWidth: true }
                SetButton {
                    small: true
                    ghost: true
                    danger: true
                    text: qsTr("Delete…")
                    enabled: win.profiles.length > 1
                    onClicked: win.askDeleteProfile(win.profIdx)
                }
            }
        }
    }
}
}
