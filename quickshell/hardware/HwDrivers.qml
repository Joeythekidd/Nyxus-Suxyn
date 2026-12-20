import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── DRIVERS ───────────────────────────────────────────────
// Every loaded kernel module and every built-in driver: what it drives,
// its size, who uses it, its version and its live parameters. The
// kernel line says whether a restart is pending and why it is tainted.
ColumnLayout {
    id: hw
    required property var win
    property alias drvField: drvField
    property alias modList: modList
    anchors.fill: parent
    visible: win.view === "Drivers"
    spacing: Theme.s4
    HwPageHead {
        title: qsTr("Drivers")
        line: !win.drvLoaded ? qsTr("Reading the kernel's drivers…")
              : win.pl((win.drv.modules || []).length, qsTr("module loaded"), qsTr("modules loaded")) + " · " + ((win.drv.total_size || 0) / 1e6).toFixed(1) + " MB · "
                + win.pl((win.drv.builtin || []).length, qsTr("built-in driver in use"), qsTr("built-in drivers in use"))
        AppSeg {
            small: true
            options: [{ value: "loaded", label: qsTr("Modules") }, { value: "hardware", label: qsTr("Driving hardware") }, { value: "builtin", label: qsTr("Built-in") }]
            value: win.drvShow
            onSelected: function (v) { win.drvShow = v; win.drvSel = ""; }
        }
    }
    // kernel strip: running kernel, restart pending, taint
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        HwChipTag { text: qsTr("Kernel %1").arg(win.kern.running || "—"); on: true }
        HwChipTag {
            visible: !!win.kern.pending
            text: qsTr("Restart to use %1").arg(win.kern.pending || "")
            accent: true
        }
        Repeater {
            model: win.kern.taint || []
            HwChipTag {
                required property var modelData
                text: modelData.flag + " · " + modelData.what
                on: ("POE").indexOf(modelData.flag) < 0
            }
        }
        HwChipTag { visible: (win.kern.taint || []).length === 0 && win.drvLoaded; text: qsTr("Kernel not tainted"); on: true }
        Item { Layout.fillWidth: true }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.s4
        Item {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 420
            Layout.minimumWidth: 300
            SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.s3
                spacing: Theme.s2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    AppField {
                        id: drvField
                        Layout.fillWidth: true
                        hint: qsTr("Filter modules or the devices they drive")
                        onEdited: function (t) { win.drvQuery = t; }
                        input.Keys.onEscapePressed: function (e) { if (drvField.text.length) { drvField.text = ""; win.drvQuery = ""; } else modList.forceActiveFocus(); e.accepted = true; }
                        input.Keys.onDownPressed: function (e) { modList.forceActiveFocus(); win.moveMod(1); e.accepted = true; }
                        input.Keys.onReturnPressed: function (e) { modList.forceActiveFocus(); if (!win.selMod) win.moveMod(1); e.accepted = true; }
                    }
                    AppSeg {
                        small: true
                        options: [{ value: "name", label: qsTr("A–Z") }, { value: "size", label: qsTr("Size") }, { value: "refs", label: qsTr("Use") }]
                        value: win.drvSort
                        onSelected: function (v) { win.drvSort = v; }
                    }
                }
                ListView {
                    id: modList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    activeFocusOnTab: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: win.drvRows
                    currentIndex: {
                        for (var i = 0; i < win.drvRows.length; i++)
                            if (win.drvRows[i].name === win.drvSel)
                                return i;
                        return -1;
                    }
                    highlightFollowsCurrentItem: false
                    onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                    Keys.onPressed: function (ev) {
                        var ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier;
                        var page = Math.max(1, Math.floor(modList.height / 40));
                        if (ev.key === Qt.Key_Down) win.moveMod(1);
                        else if (ev.key === Qt.Key_Up) win.moveMod(-1);
                        else if (ev.key === Qt.Key_PageDown) win.moveMod(page);
                        else if (ev.key === Qt.Key_PageUp) win.moveMod(-page);
                        else if (ev.key === Qt.Key_Home) win.moveMod(-100000);
                        else if (ev.key === Qt.Key_End) win.moveMod(100000);
                        else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && win.selMod && (win.selMod.devices || []).length) { win.devCat = ""; win.devQuery = win.selMod.name; win.tab = "Devices"; }
                        else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && shift)) && win.selMod) win.modMenu(win.selMod);
                        else if (ctrl && ev.key === Qt.Key_C && win.selMod) { win.copyText(win.modText(win.selMod)); win.note = qsTr("Copied %1").arg(win.selMod.name); }
                        else if (ev.text.length === 1 && !ctrl && ev.text.trim().length) {
                            var ch = ev.text.toLowerCase(), rows = win.drvRows, start = modList.currentIndex + 1;
                            for (var k = 0; k < rows.length; k++) {
                                var rr = rows[(start + k) % rows.length];
                                if (rr.name.toLowerCase().indexOf(ch) === 0) { win.drvSel = rr.name; break; }
                            }
                        } else return;
                        ev.accepted = true;
                    }
                    delegate: HwListLine { win: hw.win;
                        required property var modelData
                        width: modList.width - Theme.s4
                        icon: modelData.builtin ? "chip" : ((modelData.devices || []).length ? "box" : "code")
                        title: modelData.name
                        sub: (modelData.devices || []).length ? modelData.devices.slice(0, 2).join(" · ") + (modelData.devices.length > 2 ? qsTr(" +%1").arg(modelData.devices.length - 2) : "")
                             : (modelData.builtin ? qsTr("built-in · %1 bus · %2").arg(modelData.bus).arg(win.pl(modelData.refs, qsTr("device"), qsTr("devices")))
                                : ((modelData.used_by || []).length ? qsTr("used by %1").arg(modelData.used_by.slice(0, 3).join(", ")) : ""))
                        value: modelData.builtin ? "" : (Math.round((modelData.size || 0) / 1024) + " KB")
                        badge: modelData.taint ? modelData.taint : ""
                        selected: win.drvSel === modelData.name
                        onClicked: function (mods) { modList.forceActiveFocus(); win.drvSel = modelData.name; }
                        onDoubleClicked: { if ((modelData.devices || []).length) { win.devCat = ""; win.devQuery = modelData.name; win.tab = "Devices"; } }
                        onMenu: { win.drvSel = modelData.name; win.modMenu(modelData); }
                    }
                }
            }
            ScrollRail { flick: modList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: 44; anchors.bottomMargin: Theme.s3 }
            Text {
                renderType: Theme.textCrisp
                anchors.centerIn: parent
                width: parent.width - Theme.s8
                visible: win.drvLoaded && win.drvRows.length === 0
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: qsTr("No driver matches “%1”.").arg(win.drvQuery)
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 500
            kicker: win.selMod ? (win.selMod.builtin ? qsTr("BUILT-IN DRIVER") : qsTr("KERNEL MODULE")) : qsTr("DETAILS")
            trailing: (win.modInfo && win.modInfo.source && win.selMod && win.modInfo.name === win.selMod.name) ? qsTr("from %1").arg(win.modInfo.source) : ""
            pipKind: win.selMod ? "ice" : "off"
            live: !!(win.modInfo && win.modInfo.loading)
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: win.selMod ? win.selMod.name : qsTr("Pick a driver")
                color: Theme.swaText
                font.family: Theme.swaTech; font.features: Theme.swaTnum
                font.pixelSize: Theme.instTTitle
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                readonly property string desc: {
                    var f = (win.modInfo && win.selMod && win.modInfo.name === win.selMod.name) ? (win.modInfo.fields || []) : [];
                    for (var i = 0; i < f.length; i++)
                        if (f[i][0] === "description")
                            return f[i][1];
                    return "";
                }
                visible: desc.length > 0
                text: desc
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.Wrap
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Flickable {
                    id: modFlick
                    anchors.fill: parent
                    clip: true
                    contentWidth: width
                    contentHeight: modCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    ColumnLayout {
                        id: modCol
                        width: parent.width - Theme.s4
                        spacing: 1
                        HwPropLine { win: hw.win; visible: !!win.selMod && !win.selMod.builtin; label: qsTr("Size"); value: win.selMod ? Math.round((win.selMod.size || 0) / 1024) + " KB" : "" }
                        HwPropLine { win: hw.win; visible: !!win.selMod && win.selMod.builtin === true; label: qsTr("Bus"); value: win.selMod ? String(win.selMod.bus || "") : "" }
                        HwPropLine { win: hw.win; visible: !!win.selMod && !win.selMod.builtin; label: qsTr("State"); value: win.selMod ? String(win.selMod.state || "") : "" }
                        HwPropLine { win: hw.win; visible: !!win.selMod && (win.selMod.devices || []).length > 0; label: qsTr("Drives"); value: win.selMod ? (win.selMod.devices || []).join("\n") : "" }
                        HwPropLine { win: hw.win; visible: !!win.selMod && (win.selMod.drivers || []).length > 0; label: qsTr("Registers drivers"); value: win.selMod ? (win.selMod.drivers || []).join(", ") : "" }
                        HwPropLine { win: hw.win; visible: !!win.selMod && (win.selMod.used_by || []).length > 0; label: qsTr("Used by"); value: win.selMod ? (win.selMod.used_by || []).join(", ") : "" }
                        Repeater {
                            model: (win.modInfo && win.selMod && win.modInfo.name === win.selMod.name) ? (win.modInfo.fields || []).filter(function (f) { return f[0] !== "description"; }) : []
                            HwPropLine { win: hw.win;
                                required property var modelData
                                label: String(modelData[0]).charAt(0).toUpperCase() + String(modelData[0]).slice(1)
                                value: String(modelData[1])
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.s3
                            visible: !!(win.modInfo && win.modInfo.note && win.selMod && win.modInfo.name === win.selMod.name)
                            textFormat: Text.PlainText
                            text: win.modInfo.note || ""
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            wrapMode: Text.Wrap
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.topMargin: Theme.s4
                            visible: paramRep.count > 0
                            text: qsTr("PARAMETERS (%1)").arg(paramRep.count)
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            font.weight: Theme.wStrong
                            font.letterSpacing: Theme.trackMicro
                        }
                        Repeater {
                            id: paramRep
                            model: (win.modInfo && win.selMod && win.modInfo.name === win.selMod.name) ? (win.modInfo.params || []) : []
                            ColumnLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 0
                                HwPropLine { win: hw.win; label: String(modelData[0]); value: String(modelData[1]) }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    Layout.leftMargin: Theme.s3
                                    visible: String(modelData[2]).length > 0
                                    text: String(modelData[2])
                                    color: FaceKit.instDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
                ScrollRail { flick: modFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
            }
            RowLayout {
                Layout.fillWidth: true
                visible: !!win.selMod
                spacing: Theme.s2
                HwIceBtn { text: qsTr("Copy details"); onTapped: { win.copyText(win.modText(win.selMod)); win.note = qsTr("Copied %1").arg(win.selMod.name); } }
                HwIceBtn {
                    visible: !!win.selMod && (win.selMod.devices || []).length > 0
                    text: qsTr("Show devices")
                    onTapped: { win.devCat = ""; win.devQuery = win.selMod.name; win.tab = "Devices"; }
                }
                Item { Layout.fillWidth: true }
            }
        }
    }
}
