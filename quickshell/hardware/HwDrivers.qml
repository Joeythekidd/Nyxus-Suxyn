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
    // T-0246: under the picked driver, the ones that take the most memory
    readonly property var largest: (hw.win.drv.modules || []).slice().sort(function (a, b) { return (b.size || 0) - (a.size || 0); }).slice(0, 7)
                                   .map(function (m) { return { l: m.name, n: m.size || 0, v: hw.win.mib(m.size || 0) }; })
    HwPageHead {
        title: qsTr("Drivers")
        line: !hw.win.drvLoaded ? (hw.win.drvFailed ? qsTr("The drivers could not be read.") : qsTr("Reading the kernel's drivers…"))
              : hw.win.pl((hw.win.drv.modules || []).length, qsTr("module loaded"), qsTr("modules loaded")) + " · " + ((hw.win.drv.total_size || 0) / 1e6).toFixed(1) + " MB · "
                + hw.win.pl((hw.win.drv.builtin || []).length, qsTr("built-in driver in use"), qsTr("built-in drivers in use"))
        HwIceBtn { visible: hw.win.drvFailed; text: qsTr("Retry"); onTapped: hw.win.kick(hw.win.refDrvSnap) }
        AppSeg {
            small: true
            options: [{ value: "loaded", label: qsTr("Modules") }, { value: "hardware", label: qsTr("Driving hardware") }, { value: "builtin", label: qsTr("Built-in") }]
            value: win.drvShow
            onSelected: function (v) { win.drvShow = v; win.drvSel = ""; }
        }
    }
    // kernel strip: running kernel, restart pending, taint. A kernel that carries several flags has more chips than
    // a narrow window is wide (four flags at 860 px pushed the last one out): they go on to a second line.
    Flow {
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
                HwStay { list: modList; by: "name"; rows: function () { return win.drvRows; }; shown: win.drvShow + "|" + win.drvSort + "|" + win.drvQuery }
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
                        else if (ctrl && ev.key === Qt.Key_C && win.selMod) { hw.win.copyText(hw.win.modText(hw.win.selMod), qsTr("Copied %1").arg(hw.win.selMod.name)); }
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
            HwWait {
                anchors.fill: parent
                visible: !hw.win.drvLoaded
                text: hw.win.drvFailed ? qsTr("The drivers could not be read.") : qsTr("Reading the kernel's drivers…")
            }
            Text {
                renderType: Theme.textCrisp
                anchors.centerIn: parent
                width: parent.width - Theme.s8
                visible: win.drvLoaded && win.drvRows.length === 0
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: qsTr("No driver matches “%1”.").arg(win.drvQuery)
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
            }
        }
        ColumnLayout {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 500
            spacing: Theme.s4
            HwPanel {
                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredHeight: 3
                kicker: win.selMod ? (win.selMod.builtin ? qsTr("BUILT-IN DRIVER") : qsTr("KERNEL MODULE")) : qsTr("DETAILS")
                trailing: (win.modInfo && win.modInfo.source && win.selMod && win.modInfo.name === win.selMod.name) ? qsTr("from %1").arg(win.modInfo.source) : ""
                pipKind: win.selMod ? "ice" : "off"
                live: !!(win.modInfo && win.modInfo.loading)
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: win.selMod ? win.selMod.name : win.drvLoaded ? qsTr("Pick a driver") : win.drvFailed ? qsTr("could not be read") : qsTr("reading…")
                    color: Theme.swaText
                    font.family: Theme.fUiTitle; font.features: Theme.swaTnum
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
                    textFormat: Text.PlainText
                    text: desc
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.Wrap
                }
                // a module read that failed says so and can be asked again (the sheet used to spin forever)
                RowLayout {
                    Layout.fillWidth: true
                    visible: !!(hw.win.modInfo && hw.win.modInfo.failed === true && hw.win.selMod && hw.win.modInfo.name === hw.win.selMod.name)
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: qsTr("The module's details could not be read.")
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.Wrap
                    }
                    HwIceBtn { text: qsTr("Retry"); onTapped: hw.win.fetchModule(hw.win.selMod.name) }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Flickable {
                        id: modFlick
                        anchors.fill: parent
                        clip: true
                        contentWidth: width
                        contentHeight: modCol.height
                        boundsBehavior: Flickable.StopAtBounds
                        ColumnLayout {
                            id: modCol
                            width: parent.width - Theme.s4
                            readonly property int n: { var k = 0; for (var i = 0; i < modCol.children.length; i++) if (modCol.children[i].visible && modCol.children[i].implicitHeight > 0) k++; return k; }
                            height: Math.max(implicitHeight, Math.min(modFlick.height, modCol.n * 36))          // the lines share the card
                            spacing: 1
                            HwPropLine { win: hw.win; Layout.fillHeight: true; visible: !!win.selMod && !win.selMod.builtin; label: qsTr("Size"); value: win.selMod ? Math.round((win.selMod.size || 0) / 1024) + " KB" : "" }
                            HwPropLine { win: hw.win; Layout.fillHeight: true; visible: !!win.selMod && win.selMod.builtin === true; label: qsTr("Bus"); value: win.selMod ? String(win.selMod.bus || "") : "" }
                            HwPropLine { win: hw.win; Layout.fillHeight: true; visible: !!win.selMod && !win.selMod.builtin; label: qsTr("State"); value: win.selMod ? String(win.selMod.state || "") : "" }
                            HwPropLine { win: hw.win; Layout.fillHeight: true; visible: !!win.selMod && (win.selMod.devices || []).length > 0; label: qsTr("Drives"); value: win.selMod ? (win.selMod.devices || []).join("\n") : "" }
                            HwPropLine { win: hw.win; Layout.fillHeight: true; visible: !!win.selMod && (win.selMod.drivers || []).length > 0; label: qsTr("Registers drivers"); value: win.selMod ? (win.selMod.drivers || []).join(", ") : "" }
                            HwPropLine { win: hw.win; Layout.fillHeight: true; visible: !!win.selMod && (win.selMod.used_by || []).length > 0; label: qsTr("Used by"); value: win.selMod ? (win.selMod.used_by || []).join(", ") : "" }
                            Repeater {
                                model: (win.modInfo && win.selMod && win.modInfo.name === win.selMod.name) ? (win.modInfo.fields || []).filter(function (f) { return ["description", "size in memory", "used by"].indexOf(String(f[0]).toLowerCase()) < 0; }) : []          // the last two stand above
                                HwPropLine { win: hw.win;
                                    Layout.fillHeight: true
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
                                textFormat: Text.PlainText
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
                                        textFormat: Text.PlainText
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
                    HwIceBtn { text: qsTr("Copy details"); onTapped: hw.win.copyText(hw.win.modText(hw.win.selMod), qsTr("Copied %1").arg(hw.win.selMod.name)) }
                    HwIceBtn {
                        visible: !!win.selMod && (win.selMod.devices || []).length > 0
                        text: qsTr("Show devices")
                        onTapped: { win.devCat = ""; win.devQuery = win.selMod.name; win.tab = "Devices"; }
                    }
                    Item { Layout.fillWidth: true }
                }
            }
            HwTally {
                win: hw.win
                visible: hw.height >= 560 && hw.largest.length > 1
                Layout.fillHeight: true
                Layout.preferredHeight: 2
                kicker: qsTr("LARGEST MODULES")
                trailing: qsTr("in memory")
                lines: hw.largest
                onPicked: function (line) { hw.win.drvShow = "loaded"; hw.win.drvQuery = ""; hw.win.drvSel = line.l; }
            }
        }
    }
}
