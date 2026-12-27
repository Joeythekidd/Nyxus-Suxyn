import ".."
import "../appkit"
import "../storekit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═══ PROCESSES ═══════════════════════════════════════════
ColumnLayout {
    id: smRoot
    required property var win
    property alias filtField: filtField
    property alias procList: procList
    anchors.fill: parent
    visible: win.tab === "Processes"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Processes")
        showRange: false
        sub: smRoot.win.everLoaded && smRoot.win.nproc !== null ? qsTr("%1 running · %2 shown").arg(smRoot.win.nproc).arg(smRoot.win.shownProcs.length)
             : smRoot.win.snapFailed ? qsTr("no reading") : qsTr("sampling…")
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        AppField {
            id: filtField
            Layout.fillWidth: true
            hint: filtField.width < Theme.typePx(300) ? qsTr("Search") + "  (Ctrl+F)" : qsTr("Search name, PID, user or command  (Ctrl+F)")
            onEdited: function (t) { win.procFilter = t; }
            input.Keys.onEscapePressed: function (e) {
                if (filtField.text.length) { filtField.text = ""; win.procFilter = ""; }
                else procList.forceActiveFocus();
                e.accepted = true;
            }
            input.Keys.onDownPressed: function (e) { procList.forceActiveFocus(); win.moveSel(1); e.accepted = true; }
            input.Keys.onReturnPressed: function (e) { procList.forceActiveFocus(); if (!win.selPid) win.moveSel(1); e.accepted = true; }
        }
        AppSeg {
            small: true
            options: [{ value: "all", label: qsTr("All") }, { value: "mine", label: qsTr("Mine") }, { value: "active", label: qsTr("Active") }]
            value: win.procScope
            onSelected: function (v) { win.procScope = v; SettingsStore.setValue("app_mon_proc_scope", v); }
        }
        AppSeg {
            small: true
            options: [{ value: "list", label: qsTr("List") }, { value: "tree", label: qsTr("Tree") }]
            value: win.procView
            onSelected: function (v) { win.procView = v; SettingsStore.setValue("app_mon_proc_view", v); win.refresh(); }
        }
        SmBtn { mark: qsTr("Columns"); icon: "list"; onTapped: win.columnsMenu() }
    }
    // table
    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        SmoothRect { property color swaInk: Theme.swaFill(Theme.swaText, Theme.aFaint * 0.7); SwaPool {}
            anchors.fill: parent
            radius: Theme.r2
            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaText, Theme.aFaint * 0.7)
            border.width: 1
            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashInk, Theme.aWash)
        }
        BoardFrame { anchors.fill: parent }          // T-0215: the table stands in the Board's frame, as the pages beside it do
        ScrollRail { flick: procList; x: parent.width - width; y: procBody.y + procList.y; height: procList.height - Theme.s3 }
        ColumnLayout {
            id: procBody
            anchors.fill: parent
            anchors.margins: Theme.s3
            spacing: 2
            RowLayout {
                id: headRow
                Layout.fillWidth: true
                spacing: 0
                Repeater {
                    model: win.visCols
                    SmHeadCell { win: smRoot.win;
                        required property var modelData
                        col: modelData
                        readonly property real wide: procList.wide[modelData.id] || 0
                        visible: wide > 0
                        Layout.preferredWidth: wide; Layout.minimumWidth: wide; Layout.maximumWidth: wide
                        sortKey: win.procSort
                        desc: win.procDesc
                        onSortTapped: win.setSort(modelData.id)
                        onMenuWanted: win.columnsMenu()
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.soften(Theme.swaWashInk, 0.08) }
            ListView {
                id: procList
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.bottomMargin: 2 - Theme.s3; bottomMargin: Theme.s3 - 2          // T-0218: the rows run on to the frame's line (SmPanel, `runOn`)
                clip: true
                spacing: 1
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: true
                cacheBuffer: 200
                focus: win.tab === "Processes"
                activeFocusOnTab: true
                // T-0218: how wide each column is now; in a small window, or with larger text, the least telling ones step aside
                readonly property var wide: smRoot.win.colWidths(smRoot.win.visCols, procBody.width, ["net", "gpu", "user", "disk", "cmd", "started", "cputime", "nice", "threads", "state", "pid"],
                                                                 smRoot.win.procSort, smRoot.win.colWidth)
                // T-0218: the busiest program and the one that holds the most memory: the hairs under those two columns are
                // told against them. A machine at rest has no busiest program worth a hair: below 10 % they stay short
                readonly property var tops: {
                    if (!smRoot.visible) return { cpu: 100, mem: 1 };
                    var _r = smRoot.win.histRev, l = smRoot.win.procs || [], c = 10, m = 1, i;
                    for (i = 0; i < l.length; i++) { c = Math.max(c, Number(l[i].cpu) || 0); m = Math.max(m, Number(l[i].rssKb) || 0); }
                    return { cpu: c, mem: m };
                }
                model: procModel
                Keys.onPressed: function (ev) {
                    var shift = ev.modifiers & Qt.ShiftModifier, ctrl = ev.modifiers & Qt.ControlModifier;
                    if (ev.key === Qt.Key_Down) { win.moveSel(1); ev.accepted = true; }
                    else if (ev.key === Qt.Key_Up) { win.moveSel(-1); ev.accepted = true; }
                    else if (ev.key === Qt.Key_PageDown) { win.moveSel(Math.max(1, Math.floor(procList.height / 31))); ev.accepted = true; }
                    else if (ev.key === Qt.Key_PageUp) { win.moveSel(-Math.max(1, Math.floor(procList.height / 31))); ev.accepted = true; }
                    else if (ev.key === Qt.Key_Home) { win.moveSel(-100000); ev.accepted = true; }
                    else if (ev.key === Qt.Key_End) { win.moveSel(100000); ev.accepted = true; }
                    else if (ev.key === Qt.Key_Delete && win.selPid > 1) { win.askAction(shift ? "kill" : "term"); ev.accepted = true; }
                    else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && win.selPid) { win.openDetail(win.selPid); ev.accepted = true; }
                    else if (ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && shift)) { if (win.selPid) win.openProcMenu(win.selPid); ev.accepted = true; }
                    else if (ctrl && ev.key === Qt.Key_C && win.selProc) { win.copy(win.rowText(win.selProc)); ev.accepted = true; }
                    else if (win.procView === "tree" && win.selPid && (ev.key === Qt.Key_Left || ev.key === Qt.Key_Right || ev.key === Qt.Key_Space)) {
                        var folded = !!win.collapsed[String(win.selPid)];
                        if (ev.key === Qt.Key_Space || (ev.key === Qt.Key_Left && !folded) || (ev.key === Qt.Key_Right && folded))
                            win.toggleCollapse(win.selPid);
                        else if (ev.key === Qt.Key_Left) { var pp = win.findProc(win.selPid); if (pp && win.findProc(pp.ppid)) win.showProcess(pp.ppid); }
                        ev.accepted = true;
                    }
                    else if (ev.key === Qt.Key_Escape && win.detailPid) { win.closeDetail(); ev.accepted = true; }
                    else if (ev.text.length === 1 && !ctrl && ev.text.trim().length) {
                        // type-ahead: jump to the next process whose name starts with it
                        var ch = ev.text.toLowerCase(), start = win.selIndex() + 1;
                        for (var k = 0; k < procModel.count; k++) {
                            var r = procModel.get((start + k) % procModel.count);
                            if (r.name.toLowerCase().indexOf(ch) === 0) { win.selPid = r.pid; procList.positionViewAtIndex((start + k) % procModel.count, ListView.Contain); break; }
                        }
                        ev.accepted = true;
                    }
                }
                delegate: Item {
                    id: pr
                    required property int pid
                    required property int ppid
                    required property string name
                    required property string cmd
                    required property string user
                    required property string state
                    required property real cpu
                    required property real rssKb
                    required property real rBps
                    required property real wBps
                    required property int threads
                    required property int nice
                    required property real cpuSecs
                    required property real startEpoch
                    required property real gpu
                    required property int net
                    required property int depth
                    required property int kids
                    required property bool folded
                    readonly property var host: smRoot.win
                    readonly property string icon: pr.host.procIconOf(pr.name, pr.cmd)
                    readonly property var list: ListView.view
                    readonly property var wide: pr.list ? pr.list.wide : ({})
                    readonly property real cpuPart: pr.list ? Math.max(0, Math.min(1, pr.cpu / pr.list.tops.cpu)) : 0
                    readonly property real memPart: pr.list ? Math.max(0, Math.min(1, pr.rssKb / pr.list.tops.mem)) : 0
                    // where a name begins: after the fold mark in the tree, at the edge in the list
                    readonly property real nameX: pr.host.procView === "tree" ? 22 + pr.depth * 14 : 12
                    required property int index
                    width: procList.width
                    height: 30
                    readonly property bool on: pr.host.selPid === pr.pid
                    SmRowBg { win: pr.host; anchors.fill: parent; on: pr.on; lit: prHov.hovered }
                    SwaMark { on: pr.on; hover: prHov.hovered; side: "left"; inset: 2; z: 2 }
                    // under the cells, so the tree's fold arrow keeps its own click
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        onClicked: {
                            win.selPid = pr.pid;
                            procList.forceActiveFocus();
                            if (win.detailPid) win.openDetail(pr.pid);
                        }
                        onDoubleClicked: win.openDetail(pr.pid)
                    }
                    Row {
                        anchors.fill: parent
                        spacing: 0
                        Repeater {
                            model: win.visCols
                            Item {
                                id: cell
                                required property var modelData
                                readonly property string cid: cell.modelData.id
                                height: pr.height
                                width: cellMark.row.wide[cell.cid] || 0
                                visible: width > 0
                                // name cell: tree indent, fold arrow, state bar
                                Rectangle {
                                    visible: cell.cid === "name" && (!Theme.mxBleed || !pr.on && !prHov.hovered && pr.state !== "S" && pr.state !== "I")     // bleed: a mark only where something is happening
                                    x: 2 + pr.depth * 14
                                    width: 3; height: pr.height - 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    radius: 1
                                    color: win.stateColor(pr.state)
                                }
                                Text {
                                    visible: cell.cid === "name" && win.procView === "tree" && pr.kids > 0
                                    x: 8 + pr.depth * 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    textFormat: Text.PlainText
                                    text: pr.folded ? "▸" : "▾"
                                    color: FaceKit.instMuted
                                    font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp
                                    TapHandler { onTapped: win.toggleCollapse(pr.pid) }
                                    readonly property int foldPid: pr.pid
                                }
                                // T-0145: the app a program belongs to, in the app's own colour (only programs that have one; every
                                // name starts after the mark's place, so the column stays one line)
                                Loader {
                                    id: cellMark
                                    readonly property var row: pr
                                    active: cell.cid === "name" && cellMark.row.icon !== ""
                                    x: cellMark.row.nameX
                                    anchors.verticalCenter: parent.verticalCenter
                                    sourceComponent: AppStage.Mark { size: 16; glow: 0.24; reach: 3; icon: cellMark.row.icon; name: cellMark.row.name }
                                }
                                // T-0218: under the processor's and the memory's figure a hair of the system's meter, wine into
                                // copper, from the same edge in every row: the column reads as a graph from top to bottom. A
                                // program that uses next to nothing has none.
                                Rectangle {
                                    readonly property real share: !Theme.mxBleed ? 0 : cell.cid === "cpu" ? cellMark.row.cpuPart : cell.cid === "mem" ? cellMark.row.memPart : 0
                                    visible: width >= 4
                                    x: 6; y: Math.round(parent.height / 2) + 8
                                    width: Math.round((parent.width - 14) * share); height: 2; radius: 1
                                    gradient: Gradient { orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: Theme.meterWine }
                                        GradientStop { position: 1; color: Theme.meterCopper } }
                                }
                                SmCellText {
                                    anchors.fill: parent
                                    anchors.leftMargin: cell.cid === "name" ? cellMark.row.nameX + 22 : 6
                                    anchors.rightMargin: 8
                                    alignRight: !!cell.modelData.alignRight
                                    mono: cell.cid !== "name" && cell.cid !== "user" && cell.cid !== "cmd" && cell.cid !== "state" && cell.cid !== "nice"
                                    dim: cell.cid === "pid" || cell.cid === "user" || cell.cid === "cmd" || cell.cid === "started" || cell.cid === "cputime"
                                    text: win.cellText(cell.cid, pr)
                                    color: cell.cid === "state" ? win.stateColor(pr.state)
                                         : (cell.cid === "cpu" && pr.cpu >= 50) ? win.cWarmGlow
                                         : (cell.cid === "pid" || cell.cid === "user" || cell.cid === "cmd" || cell.cid === "started" || cell.cid === "cputime") ? FaceKit.instMuted
                                         : Theme.swaText
                                    font.weight: cell.cid === "name" ? Font.Medium : Font.Normal
                                }
                            }
                        }
                    }
                    HoverHandler { id: prHov }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: { procList.forceActiveFocus(); win.openProcMenu(pr.pid); }
                    }
                }
                Text {
                    anchors.centerIn: parent
                    visible: procModel.count === 0
                    width: Math.min(implicitWidth, parent.width - 24)
                    wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    // T-0246: the window reopened while the readings fail — procs is empty though
                    // everLoaded stayed true; that is "no reading", never "no processes in this view"
                    text: !smRoot.win.everLoaded || smRoot.win.procs.length === 0
                          ? (smRoot.win.snapFailed ? qsTr("No reading — %1").arg(smRoot.win.snapFailText) : qsTr("sampling…"))
                          : smRoot.win.procFilter.length ? qsTr("No process matches “%1”").arg(smRoot.win.procFilter) : qsTr("No processes in this view")
                    color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }
            }
        }
        // details drawer
        Item {
            id: drawer
            visible: win.detailPid > 0
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            width: Math.min(380, parent.width * 0.48)
            z: 10
            SmoothRect { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
                anchors.fill: parent
                radius: Theme.r2
                color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
                border.width: 1
                border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(win.accentFocus, 0.45)) : Theme.soften(win.accentFocus, 0.45)
            }
            TapHandler { }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.s5
                spacing: Theme.s3
                // T-0246: only a GOOD read fills the lines; a gone or failed one must not
                // pass for a reading of "—" / "not readable" / "· 0"
                readonly property var d: smRoot.win.detail && smRoot.win.detail.ok === true && smRoot.win.detail.pid === smRoot.win.detailPid ? smRoot.win.detail : null
                readonly property var p: win.findProc(win.detailPid)
                id: dcol
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Rectangle { Layout.preferredWidth: 4; Layout.preferredHeight: 22; radius: 2; color: win.stateColor(dcol.p ? dcol.p.state : "") }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: dcol.d && dcol.d.name ? dcol.d.name : (dcol.p ? dcol.p.name : qsTr("Process %1").arg(win.detailPid))
                            color: Theme.swaText; font.family: Theme.fUiTitle; font.pixelSize: Theme.tHead + 2; font.weight: Theme.wTitle
                            elide: Text.ElideRight; renderType: Theme.textCrisp
                        }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: smRoot.win.detail && smRoot.win.detail.gone ? qsTr("PID %1 · has exited").arg(smRoot.win.detailPid)
                                  : smRoot.win.detail && smRoot.win.detail.failed ? qsTr("PID %1 · the details could not be read").arg(smRoot.win.detailPid)
                                  : qsTr("PID %1 · %2 · %3").arg(smRoot.win.detailPid).arg(dcol.d ? dcol.d.user : (dcol.p ? dcol.p.user : "?")).arg(smRoot.win.stateWord(dcol.p ? dcol.p.state : ""))
                            color: FaceKit.instMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight; renderType: Theme.textCrisp
                        }
                    }
                    SmBtn { mark: ""; icon: "x"; onTapped: win.closeDetail() }
                }
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: dInner.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    ColumnLayout {
                        id: dInner
                        width: parent.width
                        spacing: Theme.s1
                        AppCap { Layout.fillWidth: true; label: qsTr("RESOURCES") }
                        SmInfoLine { labelW: 100; label: qsTr("CPU"); value: dcol.p ? (Number(dcol.p.cpu) || 0).toFixed(1) + "%" : "—"; sub: dcol.d && win.hasNum(dcol.d.cpuSecs) ? qsTr("%1 total").arg(win.durText(dcol.d.cpuSecs)) : "" }
                        SmInfoLine { labelW: 100; label: qsTr("Memory (RSS)"); value: dcol.d ? win.sizeKb(dcol.d.rssKb) : "—"; sub: dcol.d && win.hasNum(dcol.d.peakKb) ? qsTr("peak %1").arg(win.sizeKb(dcol.d.peakKb)) : "" }
                        SmInfoLine { labelW: 100; label: qsTr("Proportional"); value: dcol.d && win.hasNum(dcol.d.pssKb) ? win.sizeKb(dcol.d.pssKb) : "—"; sub: qsTr("PSS, shared pages split") }
                        SmInfoLine { labelW: 100; label: qsTr("Virtual"); value: dcol.d ? win.sizeKb(dcol.d.vszKb) : "—"; sub: dcol.d && dcol.d.swapKb ? qsTr("swap %1").arg(win.sizeKb(dcol.d.swapKb)) : "" }
                        // T-0246: "not readable" is the kernel's answer; without one the line is unread ("—")
                        SmInfoLine { labelW: 100; label: qsTr("Disk I/O"); value: dcol.d ? (smRoot.win.hasNum(dcol.d.ioReadBytes) ? qsTr("read %1 · wrote %2").arg(smRoot.win.sizeB(dcol.d.ioReadBytes)).arg(smRoot.win.sizeB(dcol.d.ioWriteBytes)) : qsTr("not readable")) : "—"; }
                        SmInfoLine { labelW: 100; label: qsTr("GPU"); value: win.gpuByPid[String(win.detailPid)] ? (win.gpuByPid[String(win.detailPid)].pct.toFixed(1) + "%") : "—"; sub: win.gpuByPid[String(win.detailPid)] ? win.gpuByPid[String(win.detailPid)].src : "" }
                        SmInfoLine { labelW: 100; label: qsTr("Threads"); value: dcol.d ? String(dcol.d.threads) : "—"; sub: dcol.d ? qsTr("%1 / %2 switches").arg(win.kilo(dcol.d.volCtx)).arg(win.kilo(dcol.d.nonvolCtx)) : "" }
                        SmInfoLine { labelW: 100; label: qsTr("Priority"); value: dcol.d && win.hasNum(dcol.d.nice) ? qsTr("%1 (nice %2)").arg(win.niceWord(dcol.d.nice)).arg(dcol.d.nice) : "—" }
                        SmInfoLine { labelW: 100; label: qsTr("Affinity"); value: dcol.d && dcol.d.affinity ? (dcol.d.affinity.length === win.ncpu ? qsTr("all %1 processors").arg(win.ncpu) : dcol.d.affinity.join(", ")) : "—" }
                        SmInfoLine { labelW: 100; label: qsTr("OOM score"); value: dcol.d && win.hasNum(dcol.d.oomScore) ? String(dcol.d.oomScore) : "—"; sub: qsTr("higher = ended first if memory runs out") }
                        Item { Layout.preferredHeight: Theme.s3 }
                        AppCap { Layout.fillWidth: true; label: qsTr("PROGRAM") }
                        SmInfoLine { labelW: 100; label: qsTr("Executable"); value: dcol.d && dcol.d.exe ? dcol.d.exe : (dcol.d && dcol.d.reasons && dcol.d.reasons.exe ? dcol.d.reasons.exe : "—") }
                        SmInfoLine { labelW: 100; label: qsTr("Working dir"); value: dcol.d && dcol.d.cwd ? dcol.d.cwd : "—" }
                        SmInfoLine { labelW: 100; label: qsTr("Started"); value: dcol.d && dcol.d.startEpoch ? new Date(dcol.d.startEpoch * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat) : "—" }
                        SmInfoLine { labelW: 100; label: qsTr("Unit"); value: dcol.d && dcol.d.unit ? dcol.d.unit : "—" }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: dcol.d && dcol.d.cmd ? dcol.d.cmd : (dcol.p ? dcol.p.cmd : "")
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 4
                            elide: Text.ElideRight
                            color: FaceKit.instMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
                            renderType: Theme.textCrisp
                        }
                        Item { Layout.preferredHeight: Theme.s3 }
                        AppCap { Layout.fillWidth: true; label: qsTr("FAMILY") }
                        Item {
                            Layout.fillWidth: true
                            implicitHeight: 22
                            visible: !!(dcol.d && dcol.d.ppid > 0)
                            SmRowBg { win: smRoot.win; anchors.fill: parent; lit: parHov.hovered }
                            SmCellText { anchors.fill: parent; anchors.leftMargin: 6; text: qsTr("Parent: %1 (%2)").arg(dcol.d ? dcol.d.ppidName || "?" : "").arg(dcol.d ? dcol.d.ppid : ""); color: win.cTeal }
                            HoverHandler { id: parHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: if (dcol.d) { win.showProcess(dcol.d.ppid); win.openDetail(dcol.d.ppid); } }
                        }
                        Repeater {
                            model: dcol.d && dcol.d.children ? dcol.d.children.slice(0, 12) : []
                            Item {
                                id: kid
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 22
                                SmRowBg { win: smRoot.win; anchors.fill: parent; lit: kidHov.hovered }
                                SmCellText { anchors.fill: parent; anchors.leftMargin: 18; text: kid.modelData.name + "  (" + kid.modelData.pid + ")" }
                                HoverHandler { id: kidHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: { win.showProcess(kid.modelData.pid); win.openDetail(kid.modelData.pid); } }
                            }
                        }
                        Item { Layout.preferredHeight: Theme.s3 }
                        AppCap { Layout.fillWidth: true; label: qsTr("CONNECTIONS · %1").arg(dcol.d && dcol.d.sockets ? dcol.d.sockets.length : "—") }
                        Repeater {
                            model: dcol.d && dcol.d.sockets ? dcol.d.sockets.slice(0, 10) : []
                            SmCellText {
                                required property var modelData
                                Layout.fillWidth: true
                                mono: true
                                text: modelData.proto + "  " + modelData.local + (modelData.state === "LISTEN" ? qsTr("  listening") : "  → " + modelData.remote + "  " + modelData.state.toLowerCase())
                                dim: true
                            }
                        }
                        Item { Layout.preferredHeight: Theme.s3 }
                        AppCap { Layout.fillWidth: true; label: qsTr("OPEN FILES · %1").arg(dcol.d && win.hasNum(dcol.d.fdCount) ? dcol.d.fdCount : "—") }
                        Repeater {
                            model: dcol.d && dcol.d.fds ? dcol.d.fds.filter(function (f) { return f.target.indexOf("/") === 0 && f.target.indexOf("/dev/") !== 0; }).slice(0, 14) : []
                            SmCellText {
                                required property var modelData
                                Layout.fillWidth: true
                                mono: true; dim: true
                                elide: Text.ElideMiddle
                                text: modelData.target
                            }
                        }
                        Text {
                            visible: !!(dcol.d && dcol.d.reasons && dcol.d.reasons.fds)
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: dcol.d && dcol.d.reasons ? (dcol.d.reasons.fds || "") : ""
                            wrapMode: Text.WordWrap
                            color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tMicro
                            renderType: Theme.textCrisp
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    SmBtn { mark: qsTr("End task"); primary: true; visible: win.detailPid > 1; onTapped: win.askAction("term") }
                    SmBtn { mark: qsTr("Force quit"); visible: win.detailPid > 1; onTapped: win.askAction("kill") }
                    SmBtn { mark: dcol.p && dcol.p.state === "T" ? qsTr("Resume") : qsTr("Pause"); visible: win.detailPid > 1; onTapped: win.askAction(dcol.p && dcol.p.state === "T" ? "cont" : "stop") }
                    Item { Layout.fillWidth: true }
                    SmBtn { mark: ""; icon: "folder"; visible: !!(dcol.d && dcol.d.exeDir); onTapped: win.openInFiles(dcol.d.exeDir) }
                    SmBtn { mark: ""; icon: "menu"; onTapped: win.openProcMenu(win.detailPid) }
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: win.selProc
                  ? qsTr("%1 · PID %2 · %3 · started %4").arg(win.selProc.name).arg(win.selProc.pid).arg(win.niceWord(win.selProc.nice)).arg(win.startText(win.selProc.startEpoch))
                  : qsTr("Select a process. Enter shows details, Delete ends it (you are always asked first), right-click for more.")
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        SmBtn { mark: qsTr("Details"); visible: win.selPid > 0; onTapped: win.openDetail(win.selPid) }
        SmBtn { mark: qsTr("End task"); primary: true; visible: win.selPid > 1; onTapped: win.askAction("term") }
    }
}
