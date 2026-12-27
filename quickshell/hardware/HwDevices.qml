import ".."
import "../appkit"
import "../sysmon"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── DEVICES ───────────────────────────────────────────────
// Device Manager: every device once, grouped by what it does, folding
// groups, problem devices flagged; the right pane is the selected
// device's full property sheet. Enter / double-click = Properties.
ColumnLayout {
    id: hw
    required property var win
    property alias devField: devField
    property alias devList: devList
    anchors.fill: parent
    visible: win.view === "Devices"
    spacing: Theme.s4
    // T-0246: while nothing is picked the right side tells the machine as a whole, and under it who made its parts (it was
    // an empty card that said "Pick a device")
    readonly property bool whole: !hw.win.selDev && hw.win.devKey.indexOf("head:") !== 0
    readonly property var faulty: hw.win.devs.filter(function (d) { return !!d.problem; })
    readonly property int kinds: { var n = 0; for (var i = 0; i < hw.win.cats.length; i++) if (hw.win.catCount(hw.win.cats[i].id, false) > 0) n++; return n; }
    // how many each name stands for, the most first
    function counted(names, most) {
        var m = {}, o = [];
        for (var i = 0; i < names.length; i++)
            if (names[i].length)
                m[names[i]] = (m[names[i]] || 0) + 1;
        for (var k in m)
            o.push({ l: k, n: m[k], v: String(m[k]) });
        o.sort(function (a, b) { return b.n - a.n || (a.l < b.l ? -1 : 1); });
        return o.slice(0, most);
    }
    // who made them, by the name people know; a bare number code, and the kernel naming itself on its own hubs, is no maker
    readonly property var makers: hw.counted(hw.win.devs.map(function (d) {
        var v = String(d.vendor || "").replace(/\s*[\[(].*$/, "").replace(/,?\s*(Inc\.?|Corp(oration)?\.?|Co\.?,? ?Ltd\.?|Ltd\.?|GmbH)\s*$/i, "").replace(/,\s*$/, "").trim();
        return /^Linux\b/.test(v) || /^(0x)?[0-9A-F]{4,}$/i.test(v) ? "" : v;
    }), 8)
    readonly property var buses: hw.counted(hw.win.devs.map(function (d) { return String(d.bus || ""); }), 8)
    HwPageHead {
        title: qsTr("Devices")
        line: !hw.win.devsLoaded ? (hw.win.devsFailed ? qsTr("The devices could not be read.") : qsTr("Reading every device…"))
              : hw.win.pl(hw.win.devs.length, qsTr("device"), qsTr("devices")) + (hw.win.problems > 0 ? " · " + hw.win.pl(hw.win.problems, qsTr("needs attention"), qsTr("need attention")) : qsTr(" · every device has a driver"))
        HwIceBtn { visible: hw.win.devsFailed; text: qsTr("Retry"); onTapped: hw.win.kick(hw.win.refDevSnap) }
        AppSeg {
            small: true
            options: [{ value: "", label: qsTr("All") }, { value: "problems", label: qsTr("Need attention") }]
            value: win.devCat === "problems" ? "problems" : ""
            onSelected: function (v) { win.devCat = v; }
        }
        HwIceBtn {
            text: qsTr("Expand all")
            visible: Object.keys(win.devFold).length > 0
            onTapped: win.devFold = ({})
        }
        HwIceBtn {
            text: qsTr("Collapse all")
            visible: Object.keys(win.devFold).length === 0
            onTapped: { var f = {}; for (var i = 0; i < win.cats.length; i++) f[win.cats[i].id] = true; win.devFold = f; }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.s4
        Item {
            Layout.fillHeight: true
            Layout.preferredWidth: 400
            Layout.minimumWidth: 300
            Layout.fillWidth: true
            SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.s3
                spacing: Theme.s2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    AppField {
                        id: devField
                        Layout.fillWidth: true
                        hint: qsTr("Filter by name, vendor, driver or ID")
                        onEdited: function (t) { win.devQuery = t; }
                        input.Keys.onEscapePressed: function (e) { if (devField.text.length) { devField.text = ""; win.devQuery = ""; } else devList.forceActiveFocus(); e.accepted = true; }
                        input.Keys.onDownPressed: function (e) { devList.forceActiveFocus(); win.moveDev(1); e.accepted = true; }
                        input.Keys.onReturnPressed: function (e) { devList.forceActiveFocus(); if (!win.selDev) win.moveDev(1); e.accepted = true; }
                    }
                    Item {
                        visible: win.devCat.length > 0 && win.devCat !== "problems"
                        implicitWidth: catChip.implicitWidth + Theme.s6 + 14
                        implicitHeight: 26
                        HoverHandler { id: ccHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { id: rfTap1; onTapped: win.devCat = "" }
                        RoseFace { bare: Theme.mxBleed; SwaPlate {} plain: true; roseRadius: height / 2; small: true; pressed: rfTap1.pressed; hot: ccHov.hovered; anchors.fill: parent; radius: 13; color: ccHov.hovered ? FaceKit.instWashHot : FaceKit.instWash; border.width: 1; border.color: FaceKit.instLine }
                        Row {
                            anchors.centerIn: parent
                            spacing: Theme.s2
                            Text { renderType: Theme.textCrisp; id: catChip; textFormat: Text.PlainText; text: win.catOf(win.devCat).label; color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; anchors.verticalCenter: parent.verticalCenter }
                            GlyphIcon { size: 10; name: "x"; color: FaceKit.instMuted; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                }
                HwStay { list: devList; rows: function () { return win.devRows; }; shown: win.devCat + "|" + win.devQuery }
                ListView {
                    id: devList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    focus: true
                    activeFocusOnTab: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: win.devRows
                    currentIndex: win.rowIndex(win.devRows, win.devKey)
                    highlightFollowsCurrentItem: false
                    onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                    Keys.onPressed: function (ev) {
                        var ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier;
                        var r = win.devRows[win.rowIndex(win.devRows, win.devKey)];
                        var page = Math.max(1, Math.floor(devList.height / 36));
                        if (ev.key === Qt.Key_Down) win.moveDev(1);
                        else if (ev.key === Qt.Key_Up) win.moveDev(-1);
                        else if (ev.key === Qt.Key_PageDown) win.moveDev(page);
                        else if (ev.key === Qt.Key_PageUp) win.moveDev(-page);
                        else if (ev.key === Qt.Key_Home) win.moveDev(-100000);
                        else if (ev.key === Qt.Key_End) win.moveDev(100000);
                        else if (ev.key === Qt.Key_Left && r) { if (r.head) win.foldCat(r.cat, true); else win.devKey = "head:" + r.cat; }
                        else if (ev.key === Qt.Key_Right && r && r.head) win.foldCat(r.cat, false);
                        else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) && r) { if (r.head) win.foldCat(r.cat, !r.folded); else win.openProps(); }
                        else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && shift)) && r && !r.head) win.devMenu(r.d);
                        else if (ctrl && ev.key === Qt.Key_C && r && !r.head) { hw.win.copyText(hw.win.devText(r.d), qsTr("Copied %1").arg(r.d.name)); }
                        else if (ev.text.length === 1 && !ctrl && ev.text.trim().length) {
                            var ch = ev.text.toLowerCase(), rows = win.devRows, start = win.rowIndex(rows, win.devKey) + 1;
                            for (var k = 0; k < rows.length; k++) {
                                var rr = rows[(start + k) % rows.length];
                                if (!rr.head && rr.d.name.toLowerCase().indexOf(ch) === 0) { win.devKey = rr.key; break; }
                            }
                        } else return;
                        ev.accepted = true;
                    }
                    delegate: HwListLine { win: hw.win;
                        id: dl
                        required property var modelData
                        required property int index
                        width: devList.width - Theme.s4
                        head: modelData.head
                        folded: modelData.head && modelData.folded
                        icon: modelData.head ? modelData.icon : ""
                        own: modelData.head ? modelData.cat : ""
                        indent: modelData.head ? 0 : 20
                        title: modelData.head ? modelData.label.toUpperCase() : modelData.d.name
                        sub: modelData.head ? "" : ([modelData.d.vendor && modelData.d.name.indexOf(modelData.d.vendor) < 0 ? modelData.d.vendor : "", modelData.d.kind, modelData.d.driver ? qsTr("driver %1").arg(modelData.d.driver) : (modelData.d.problem ? qsTr("no driver") : "")].filter(function (x) { return x && x.length; }).join(" · "))
                        value: modelData.head ? String(modelData.n) : modelData.d.addr
                        badge: modelData.head ? (modelData.bad ? win.pl(modelData.bad, qsTr("needs attention"), qsTr("need attention")) : "") : (modelData.d.problem ? qsTr("needs attention") : "")
                        warn: modelData.head ? modelData.bad > 0 : !!modelData.d.problem
                        selected: win.devKey === modelData.key
                        onClicked: function (mods) { devList.forceActiveFocus(); win.devKey = modelData.key; if (modelData.head) win.foldCat(modelData.cat, !modelData.folded); }
                        onDoubleClicked: { if (!modelData.head) { win.devKey = modelData.key; win.openProps(); } }
                        onMenu: { win.devKey = modelData.key; if (!modelData.head) win.devMenu(modelData.d); else Menu.openAtPointer([
                            { label: modelData.folded ? qsTr("Expand") : qsTr("Collapse"), icon: "chevd", action: function () { win.foldCat(modelData.cat, !modelData.folded); } },
                            { label: qsTr("Show only %1").arg(modelData.label), icon: "filter", action: function () { win.devCat = modelData.cat; } }
                        ], null, modelData.label, 0, 0); }
                        // drag a device out as text (its full property sheet) — into a chat, a note, a bug report
                        Item {
                            id: devDrag
                            width: 1
                            height: 1
                            Drag.dragType: Drag.Automatic
                            Drag.supportedActions: Qt.CopyAction
                            Drag.proposedAction: Qt.CopyAction
                            Drag.active: devDragH.active
                            Drag.mimeData: ({ "text/plain": dl.modelData.head ? dl.modelData.label : win.devText(dl.modelData.d) })
                            Drag.onDragFinished: { devDrag.x = 0; devDrag.y = 0; }
                        }
                        DragHandler { id: devDragH; target: devDrag; dragThreshold: 12; enabled: !dl.modelData.head }
                    }
                }
            }
            ScrollRail { flick: devList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: 44; anchors.bottomMargin: Theme.s3 }
            Text {
                renderType: Theme.textCrisp
                anchors.centerIn: parent
                width: parent.width - Theme.s8
                visible: !win.devsLoaded || win.devRows.length === 0
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: !win.devsLoaded ? (win.devsFailed ? qsTr("The devices could not be read.") : qsTr("Reading every device…")) : win.devCat === "problems" && !win.devQuery.length ? qsTr("Every device has a driver in use.") : qsTr("No device matches “%1”.").arg(win.devQuery)
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
            }
        }
        ColumnLayout {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 520
            spacing: Theme.s4
            HwPanel {
                id: detail
                bare: hw.whole && !hw.win.devsLoaded
                Layout.fillHeight: !hw.whole || !hw.win.devsLoaded
                Layout.fillWidth: true
                Layout.preferredHeight: hw.whole ? Math.ceil(detail.snugH) : 3
                Layout.minimumHeight: hw.whole ? Math.min(Math.ceil(detail.snugH), hw.height * 0.6) : 0
                kicker: win.selDev ? win.catOf(win.selDev.cat).label.toUpperCase() : qsTr("DETAILS")
                trailing: win.selDev ? (win.selDev.bus + (win.selDev.addr ? " · " + win.selDev.addr : "")) : ""
                pipKind: win.selDev ? (win.selDev.problem ? "amber" : "ice") : "off"
                // nothing picked: the machine in one figure, and what needs attention, a press away
                SmReading {
                    visible: hw.whole
                    crown: Theme.s2
                    px: Theme.typePx(52)
                    room: "188"
                    text: hw.win.devsLoaded ? String(hw.win.devs.length) : ""
                    unit: qsTr("devices")
                    word: hw.win.devsLoaded ? "" : hw.win.devsFailed ? qsTr("could not be read") : qsTr("reading…")
                    facts: hw.win.devsLoaded ? qsTr("pick one for everything it tells") : ""
                    SmStats {
                        visible: hw.win.devsLoaded && detail.width >= 330          // narrower, their names would be cut; the list says the same
                        room: "188"
                        SmStat { label: qsTr("Driver"); value: String(hw.win.devs.length - hw.win.problems) }
                        SmStat { label: qsTr("No driver"); value: String(hw.win.problems) }
                        SmStat { label: qsTr("Kinds"); value: String(hw.kinds) }
                    }
                }
                Item { visible: hw.whole && !hw.win.devsLoaded; Layout.fillHeight: true }
                HwRows {
                    visible: hw.whole && hw.win.devsLoaded
                    most: 44
                    Repeater {
                        model: hw.faulty
                        HwPropLine {
                            id: fault
                            required property var modelData
                            win: hw.win
                            Layout.fillHeight: true
                            label: String(fault.modelData.kind || fault.modelData.bus)
                            value: fault.modelData.name + "\n" + fault.modelData.problem
                            warn: true
                            TapHandler { onTapped: hw.win.devKey = hw.win.devKeyOf(fault.modelData) }
                        }
                    }
                    HwPropLine { win: hw.win; visible: hw.faulty.length === 0; label: qsTr("Drivers"); value: qsTr("Every device has a driver in use.") }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: !hw.whole
                    textFormat: Text.PlainText
                    text: win.selDev ? win.selDev.name : (win.devKey.indexOf("head:") === 0 ? win.catOf(win.devKey.slice(5)).label : qsTr("Pick a device"))
                    color: Theme.swaText
                    font.family: Theme.fUiTitle; font.features: Theme.swaTnum
                    font.pixelSize: Theme.instTTitle
                    font.weight: Font.Bold
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: !!win.selDev && !!win.selDev.vendor
                    text: win.selDev ? win.selDev.vendor + (win.selDev.kind ? " · " + win.selDev.kind : "") : ""
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                }
                Item {
                    Layout.fillWidth: true
                    visible: !!win.selDev && !!win.selDev.problem
                    implicitHeight: probText.implicitHeight + Theme.s4
                    Rectangle { property color swaInk: Theme.swaFill(win.heat, 0.14); SwaPool {} anchors.fill: parent; radius: 6; color: Theme.mxBleed ? "transparent" : Theme.soften(win.heat, 0.14); border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(win.heat, 0.5) }
                    Text {
                        renderType: Theme.textCrisp
                        id: probText
                        anchors.fill: parent
                        anchors.margins: Theme.s2
                        anchors.leftMargin: Theme.s4
                        text: win.selDev ? win.selDev.problem : ""
                        color: win.heatGlow
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.Wrap
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                // a group header selected: what is in it
                HwRows {
                    visible: !win.selDev && win.devKey.indexOf("head:") === 0
                    gap: 1
                    Repeater {
                        model: {
                            var o = [], c = win.devKey.slice(5);
                            for (var i = 0; i < win.devs.length; i++)
                                if (win.devs[i].cat === c)
                                    o.push(win.devs[i]);
                            return o;
                        }
                        HwPropLine { win: hw.win;
                            required property var modelData
                            Layout.fillHeight: true
                            label: modelData.kind || modelData.bus
                            value: modelData.name + (modelData.driver ? "  ·  " + modelData.driver : "")
                            warn: !!modelData.problem
                        }
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: !!win.selDev
                Flickable {
                    id: propFlick
                    anchors.fill: parent
                    clip: true
                    contentWidth: width
                    contentHeight: propCol.height
                    boundsBehavior: Flickable.StopAtBounds
                    ColumnLayout {
                        id: propCol
                        width: parent.width - Theme.s4
                        height: Math.max(implicitHeight, Math.min(propFlick.height, propRep.count * 38))          // the lines share the card
                        spacing: 1
                        Repeater {
                            id: propRep
                            model: win.selDev ? win.selDev.props : []
                            HwPropLine { win: hw.win;
                                Layout.fillHeight: true
                                required property var modelData
                                label: modelData[0]
                                value: String(modelData[1])
                                warn: modelData[0] === "Driver" && modelData[1] === "none"
                            }
                        }
                    }
                }
                ScrollRail { flick: propFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: !!win.selDev
                    spacing: Theme.s2
                    HwIceBtn { text: qsTr("Properties"); primary: true; onTapped: win.openProps() }
                    HwIceBtn { text: qsTr("Copy all"); onTapped: hw.win.copyText(hw.win.devText(hw.win.selDev), qsTr("Copied %1").arg(hw.win.selDev.name)) }
                    HwIceBtn {
                        visible: win.selDev ? win.firstModule(win.selDev).length > 0 : false
                        text: qsTr("Show driver")
                        onTapped: win.showDriver(win.firstModule(win.selDev))
                    }
                    Item { Layout.fillWidth: true }
                }
            }
            HwTally {
                win: hw.win
                visible: hw.whole && hw.makers.length > 1
                Layout.fillHeight: true
                Layout.preferredHeight: hw.makers.length + 1
                kicker: qsTr("WHO MADE THEM")
                trailing: qsTr("devices")
                valueW: Theme.typePx(28)
                lines: hw.makers
                onPicked: function (line) { hw.win.devCat = ""; hw.win.devQuery = line.l; devField.text = line.l; }
            }
            HwTally {
                win: hw.win
                visible: hw.whole && hw.height >= 620 && hw.buses.length > 1
                leads: false
                Layout.fillHeight: true
                Layout.preferredHeight: hw.buses.length + 1
                kicker: qsTr("HOW THEY ARE CONNECTED")
                trailing: qsTr("devices")
                valueW: Theme.typePx(28)
                lines: hw.buses
            }
        }
    }
}
