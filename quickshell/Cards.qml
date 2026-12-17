pragma ComponentBehavior: Bound
// Nyxus Suxyn — CARDS. A native, READ-ONLY view of a card binder.
//
// 2026-12-01 rebuild. This window used to be a front for the old cardtracker
// server on 127.0.0.1:8787, which was switched off on 2026-11-09 — so it opened
// onto nothing. The binder is ~/.local/share/nyxus/cards/cards.json, and
// its rules are the rules here (pricing/PRICING_METHOD.md):
//   · prices are REAL SOLD LISTINGS only — a tier with no sales says "No sales",
//     it is never estimated, averaged in, or guessed;
//   · "if graded" is a ballpark from PSA 9 / PSA 10 sales, and is only summed
//     over the cards that HAVE such sales (the count is shown beside the sum);
//   · this app never writes to the binder. cards-io.py reads data/cards.json.
// What it does: the whole collection as a sortable, searchable list; by set;
// the cards whose details still need checking; totals for whatever is shown;
// a card's full price ladder with how many sales and the last sale date; the
// notes; its source pages (opened in the browser); copy, right-click, drag a
// card's line out as text, keyboard throughout, export to CSV in Downloads.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "./appkit"

AppWindow {
    id: win

    titleText: qsTr("Cards")
    subtitleText: !win.loaded ? qsTr("Reading the binder…")
                  : (win.error.length ? qsTr("Binder not found") : qsTr("%1 cards · %2 raw").arg(win.totals.qty || 0).arg(win.money(win.totals.raw)))
    iconName: "nyxus-cards"
    open: Bus.cardsOpen
    onDismissed: Bus.cardsOpen = false
    implicitWidth: 1280
    implicitHeight: 820
    minimumSize: Qt.size(920, 600)

    readonly property color ice: Theme.swaIcePrime
    readonly property color heat: Theme.swaWeave

    property var cards: []
    property var totals: ({})
    property var sets: []
    property string updated: ""
    property string newestSale: ""
    property string sourcePath: ""
    property string error: ""
    property bool loaded: false
    property string note: ""
    property string lastExport: ""

    property string query: ""
    property string filter: "all"            // all | needs | set:<name>
    property string sortKey: "name"          // name | set | raw | psa9 | psa10 | qty
    property bool sortDesc: false
    property int sel: 0
    readonly property var tiers: [
        { k: "raw", name: qsTr("Raw (ungraded)") }, { k: "psa8", name: "PSA 8" }, { k: "psa9", name: "PSA 9" }, { k: "psa10", name: "PSA 10" },
        { k: "cgc8", name: "CGC 8" }, { k: "cgc9", name: "CGC 9" }, { k: "cgc10", name: "CGC 10" }
    ]

    function io() { return Quickshell.shellPath("cards-io.py"); }
    function copyText(s) { Quickshell.execDetached(["wl-copy", "-n", "--", String(s)]); }
    function money(v) {
        if (v === null || v === undefined || v === "" || isNaN(Number(v)))
            return qsTr("No sales");
        return "$" + Number(v).toLocaleString(Qt.locale("en_US"), "f", 2);
    }
    function day(s) {
        if (!s)
            return "";
        var d = new Date(String(s).length <= 10 ? s + "T12:00:00" : s);
        return isNaN(d.getTime()) ? String(s) : Qt.formatDate(d, "d MMM yyyy");
    }
    function host(u) { var m = /^https?:\/\/(?:www\.)?([^\/]+)/.exec(String(u)); return m ? m[1] : String(u); }
    function refresh() { listProc.running = false; listProc.running = true; }
    function setSort(k) {
        if (win.sortKey === k) win.sortDesc = !win.sortDesc;
        else { win.sortKey = k; win.sortDesc = (k !== "name" && k !== "set"); }
        win.sel = 0;
    }

    // ── what is shown ──────────────────────────────────────────────────────
    readonly property var rows: {
        var q = win.query.trim().toLowerCase(), f = win.filter, k = win.sortKey, desc = win.sortDesc;
        var a = win.cards.filter(function (c) {
            if (f === "needs" && c.status === "ok") return false;
            if (f.indexOf("set:") === 0 && c.set !== f.slice(4)) return false;
            if (q.length && (c.name + " " + c.set + " " + c.code + " " + c.variant + " " + c.statusText).toLowerCase().indexOf(q) < 0) return false;
            return true;
        });
        a.sort(function (x, y) {
            var r;
            if (k === "name" || k === "set") {
                r = String(x[k]).localeCompare(String(y[k])) || String(x.name).localeCompare(String(y.name));
                return desc ? -r : r;
            }
            // numbers: a card with no sales always sorts last, whichever way the order runs
            var xv = x[k], yv = y[k];
            if (xv === null && yv === null) return String(x.name).localeCompare(String(y.name));
            if (xv === null) return 1;
            if (yv === null) return -1;
            r = xv - yv;
            return desc ? -r : r;
        });
        return a;
    }
    readonly property var card: win.rows[win.sel] || null
    // totals of what is shown (so a set, or a search, has its own sums)
    readonly property var shown: {
        var t = { rows: win.rows.length, qty: 0, raw: 0, psa9: 0, psa9n: 0, psa10: 0, psa10n: 0, needs: 0 };
        for (var i = 0; i < win.rows.length; i++) {
            var c = win.rows[i];
            t.qty += c.qty;
            if (c.raw !== null) t.raw += c.raw * c.qty;
            if (c.psa9 !== null) { t.psa9 += c.psa9 * c.qty; t.psa9n++; }
            if (c.psa10 !== null) { t.psa10 += c.psa10 * c.qty; t.psa10n++; }
            if (c.status !== "ok") t.needs++;
        }
        return t;
    }
    readonly property string filterName: win.filter === "all" ? qsTr("All cards") : (win.filter === "needs" ? qsTr("Needs checking") : win.filter.slice(4))

    function cardLine(c) { return c.name + " — " + c.set + " " + c.code + (c.variant ? " (" + c.variant + ")" : "") + " ×" + c.qty + " — " + qsTr("raw %1").arg(win.money(c.raw)); }
    function cardText(c) {
        var t = [c.name, c.set + " · " + c.code + (c.variant ? " · " + c.variant : ""), qsTr("Quantity: %1").arg(c.qty), ""];
        for (var i = 0; i < win.tiers.length; i++) {
            var k = win.tiers[i].k, m = c.m[k] || {};
            t.push(win.tiers[i].name + ": " + win.money(c[k]) + (c[k] !== null && m.n ? qsTr("  (%1 sales, last %2)").arg(m.n).arg(win.day(m.last)) : ""));
        }
        if (c.statusText) t.push("", qsTr("Status: %1").arg(c.statusText));
        if (c.note) t.push("", c.note);
        if (c.src.length) t.push("", c.src.join("\n"));
        return t.join("\n");
    }
    function openUrl(u) { if (u) Qt.openUrlExternally(u); }
    function cardMenu(c) {
        if (!c)
            return;
        var rows = [];
        for (var i = 0; i < c.src.length; i++)
            (function (u) { rows.push({ label: qsTr("Open %1").arg(win.host(u)), icon: "next", action: function () { win.openUrl(u); } }); })(c.src[i]);
        if (rows.length)
            rows.push({ separator: true });
        rows.push({ label: qsTr("Copy name"), icon: "clip", action: function () { win.copyText(c.name); } },
                  { label: qsTr("Copy name, set and number"), icon: "clip", action: function () { win.copyText(c.name + " — " + c.set + " " + c.code); } },
                  { label: qsTr("Copy the prices"), icon: "clip", action: function () { win.copyText(win.cardText(c)); win.note = qsTr("Card details copied"); } },
                  { separator: true },
                  { label: qsTr("Show only %1").arg(c.set), icon: "list", action: function () { win.filter = "set:" + c.set; win.sel = 0; } });
        if (win.filter !== "all")
            rows.push({ label: qsTr("Show all cards"), icon: "apps", action: function () { win.filter = "all"; win.sel = 0; } });
        Menu.openAtPointer(rows, null, c.name, 0, 0);
    }
    function exportCsv() { exportProc.running = false; exportProc.running = true; }

    onOpenChanged: if (open) win.refresh()
    Timer { id: noteClear; interval: 7000; onTriggered: win.note = "" }
    onNoteChanged: if (win.note.length) noteClear.restart()

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "cards"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.cardsOpen = true; win.refresh(); return "cards"; }
        function dismiss(): string { Bus.cardsOpen = false; return "hidden"; }
        function closeCard(): string { return "ok"; }
        function wall(): string { win.filter = "all"; return "all"; }
        function hot(): string { win.setSort("psa10"); win.sortDesc = true; return "by psa10"; }
        function catalog(): string { win.filter = "all"; return "all"; }
        function needs(): string { win.filter = "needs"; return "needs"; }
        function search(q: string): string { win.query = q; searchField.text = q; win.sel = 0; return String(win.rows.length); }
        function inspect(key: string): string {
            for (var i = 0; i < win.rows.length; i++)
                if (win.rows[i].key === key || win.rows[i].name.toLowerCase() === String(key).toLowerCase()) { win.sel = i; return win.rows[i].name; }
            return "not found";
        }
        function state(): string {
            return JSON.stringify({ open: win.visible, loaded: win.loaded, error: win.error, cards: win.cards.length, shown: win.rows.length,
                                    sets: win.sets.length, filter: win.filter, sort: win.sortKey, raw: win.shown.raw, selected: win.card ? win.card.name : "" });
        }
    }

    Process {
        id: listProc
        running: false
        command: ["python3", win.io(), "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, error: qsTr("The binder gave no answer.") }; }
                win.error = j.ok ? "" : (j.error || qsTr("The binder could not be read."));
                win.cards = j.cards || [];
                win.totals = j.totals || ({});
                win.sets = j.sets || [];
                win.updated = j.updated || "";
                win.newestSale = j.newest_sale || "";
                win.sourcePath = j.source || "";
                win.loaded = true;
                if (win.sel >= win.rows.length) win.sel = 0;
            }
        }
    }
    Process {
        id: exportProc
        running: false
        command: ["python3", win.io(), "export"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok) { win.lastExport = j.path; win.note = qsTr("Saved %1 cards to Downloads: %2").arg(j.rows).arg(String(j.path).replace(/^.*\//, "")); }
                    else win.note = j.error || qsTr("Could not save the list.");
                } catch (e) { win.note = qsTr("Could not save the list."); }
            }
        }
    }

    Shortcut { sequences: ["Ctrl+F"]; enabled: win.visible; onActivated: { searchField.inputItem.forceActiveFocus(); searchField.inputItem.selectAll(); } }
    Shortcut { sequences: ["F5", "Ctrl+R"]; enabled: win.visible; onActivated: win.refresh() }
    Shortcut { sequences: ["Ctrl+E", "Ctrl+S"]; enabled: win.visible && win.cards.length > 0; onActivated: win.exportCsv() }

    component ColHead: Item {
        id: ch
        property string label: ""
        property string key: ""
        property bool alignRight: false
        implicitHeight: 26
        HoverHandler { id: chHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: win.setSort(ch.key) }
        Text {
            renderType: Theme.textCrisp
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: ch.alignRight ? undefined : parent.left
            anchors.right: ch.alignRight ? parent.right : undefined
            textFormat: Text.PlainText
            text: ch.label + (win.sortKey === ch.key ? (win.sortDesc ? " ↓" : " ↑") : "")
            color: win.sortKey === ch.key ? Theme.swaTextValue : (chHov.hovered ? FaceKit.instMuted : FaceKit.instDim)
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.instTLabel
            font.weight: Font.DemiBold
            font.letterSpacing: 0.10 * Theme.instTLabel
        }
    }
    component Cell: Text {
        renderType: Theme.textCrisp
        horizontalAlignment: Text.AlignRight
        verticalAlignment: Text.AlignVCenter
        font.family: Theme.swaNum; font.features: Theme.swaTnum
        font.pixelSize: Theme.tCaption
        elide: Text.ElideRight
    }

    RowLayout {
        anchors.fill: parent
        spacing: Theme.s5

        // ── rail: all / needs checking / sets ──
        ColumnLayout {
            Layout.preferredWidth: 228
            Layout.maximumWidth: 228
            Layout.fillHeight: true
            spacing: Theme.s2
            AppNav { cap: qsTr("Binder") }
            AppNav { Layout.fillWidth: true; icon: "apps"; label: qsTr("All cards"); count: win.loaded ? String(win.cards.length) : ""; current: win.filter === "all"; onTapped: { win.filter = "all"; win.sel = 0; } }
            AppNav { Layout.fillWidth: true; icon: "warn"; label: qsTr("Needs checking"); count: win.totals.needs ? String(win.totals.needs) : ""; current: win.filter === "needs"; onTapped: { win.filter = "needs"; win.sel = 0; } }
            AppNav { cap: qsTr("Sets · %1").arg(win.sets.length) }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Flickable {
                    id: setFlick
                    anchors.fill: parent
                    anchors.rightMargin: Theme.s4
                    clip: true
                    contentWidth: width
                    contentHeight: setCol.height
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: setCol
                        width: parent.width
                        Repeater {
                            model: win.sets
                            AppNav {
                                required property var modelData
                                width: setCol.width
                                icon: "folder"
                                label: modelData.name
                                count: String(modelData.count)
                                current: win.filter === "set:" + modelData.name
                                onTapped: { win.filter = "set:" + modelData.name; win.sel = 0; }
                            }
                        }
                    }
                }
                ScrollRail { flick: setFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s3

            AppBar {
                Layout.fillWidth: true
                SetField {
                    id: searchField
                    Layout.fillWidth: true
                    implicitWidth: 1400            // AppBar gives the leading row min(implicit, free): take all of it
                    FieldMenu { target: parent.inputItem }
                    placeholder: qsTr("Search %1 — name, set, number or variant  (Ctrl+F)").arg(win.filterName.toLowerCase())
                    onEdited: function (t) { win.query = t; win.sel = 0; }
                    inputItem.Keys.onDownPressed: function (e) { cardList.forceActiveFocus(); e.accepted = true; }
                    inputItem.Keys.onEscapePressed: function (e) {
                        if (searchField.text.length) { searchField.text = ""; win.query = ""; e.accepted = true; }
                        else e.accepted = false;
                    }
                }
                trailing: [
                    SetButton { small: true; ghost: true; icon: "refresh"; onClicked: win.refresh() },
                    SetButton { small: true; icon: "dl"; text: qsTr("Export CSV"); enabled: win.cards.length > 0; onClicked: win.exportCsv() }
                ]
            }

            // totals of what is shown
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                AppStat { Layout.fillWidth: true; Layout.preferredWidth: 1; label: win.filterName.toUpperCase(); value: String(win.shown.rows); unit: win.shown.qty !== win.shown.rows ? qsTr("cards · %1 owned").arg(win.shown.qty) : qsTr("cards") }
                AppStat { Layout.fillWidth: true; Layout.preferredWidth: 1; label: qsTr("RAW VALUE · UNGRADED"); value: win.money(win.shown.raw); unit: "" }
                AppStat { Layout.fillWidth: true; Layout.preferredWidth: 1; label: qsTr("IF GRADED PSA 9"); value: win.shown.psa9n ? win.money(win.shown.psa9) : qsTr("No sales"); unit: qsTr("%1 of %2 sold").arg(win.shown.psa9n).arg(win.shown.rows); level: -1 }
                AppStat { Layout.fillWidth: true; Layout.preferredWidth: 1; label: qsTr("IF GRADED PSA 10"); value: win.shown.psa10n ? win.money(win.shown.psa10) : qsTr("No sales"); unit: qsTr("%1 of %2 sold").arg(win.shown.psa10n).arg(win.shown.rows); level: -1 }
            }

            RowLayout {
                Layout.fillWidth: true
                visible: win.note.length > 0
                spacing: Theme.s3
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: win.note
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                }
                SetButton {
                    visible: win.lastExport.length > 0 && win.note.indexOf(qsTr("Saved")) === 0
                    small: true; ghost: true
                    text: qsTr("Show in Files")
                    onClicked: Quickshell.execDetached(["qs", "ipc", "call", "files", "at", win.lastExport.replace(/\/[^\/]*$/, "")])
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s4

                // ── the list ──
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.s3
                        spacing: 0
                        RowLayout {
                            opacity: Theme.mxBleed && win.rows.length === 0 ? 0 : 1      // no rows: no column heads behind the empty state
                            Layout.fillWidth: true
                            Layout.leftMargin: Theme.s3 + 18
                            Layout.rightMargin: Theme.s4 + Theme.s3
                            spacing: Theme.s4
                            ColHead { Layout.fillWidth: true; Layout.preferredWidth: 5; label: qsTr("CARD"); key: "name" }
                            ColHead { Layout.fillWidth: true; Layout.preferredWidth: 3; label: qsTr("SET · NUMBER"); key: "set" }
                            ColHead { Layout.preferredWidth: 34; label: qsTr("QTY"); key: "qty"; alignRight: true }
                            ColHead { Layout.preferredWidth: 78; label: qsTr("RAW"); key: "raw"; alignRight: true }
                            ColHead { Layout.preferredWidth: 78; label: qsTr("PSA 9"); key: "psa9"; alignRight: true }
                            ColHead { Layout.preferredWidth: 84; label: qsTr("PSA 10"); key: "psa10"; alignRight: true }
                        }
                        ListView {
                            id: cardList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            activeFocusOnTab: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.rows
                            currentIndex: win.sel
                            onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                            Keys.onPressed: function (ev) {
                                var n = win.rows.length, c = win.card;
                                if (ev.key === Qt.Key_Down) win.sel = Math.min(n - 1, win.sel + 1);
                                else if (ev.key === Qt.Key_Up) win.sel = Math.max(0, win.sel - 1);
                                else if (ev.key === Qt.Key_PageDown) win.sel = Math.min(n - 1, win.sel + 10);
                                else if (ev.key === Qt.Key_PageUp) win.sel = Math.max(0, win.sel - 10);
                                else if (ev.key === Qt.Key_Home) win.sel = 0;
                                else if (ev.key === Qt.Key_End) win.sel = n - 1;
                                else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && c && c.src.length) win.openUrl(c.src[0]);
                                else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && c) { win.copyText(win.cardLine(c)); win.note = qsTr("Copied"); }
                                else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && c) win.cardMenu(c);
                                else return;
                                ev.accepted = true;
                            }
                            delegate: Item {
                                id: row
                                required property var modelData
                                required property int index
                                width: cardList.width - Theme.s4
                                height: 44
                                HoverHandler { id: rowHov }
                                TapHandler { id: rfTap1; onTapped: { cardList.forceActiveFocus(); win.sel = row.index; } onDoubleTapped: if (row.modelData.src.length) win.openUrl(row.modelData.src[0]) }
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { win.sel = row.index; win.cardMenu(row.modelData); } }
                                // drag a card's line out as text (into Notes, a message, a spreadsheet)
                                DragHandler { target: null; onActiveChanged: row.Drag.active = active }
                                Drag.dragType: Drag.Automatic
                                Drag.supportedActions: Qt.CopyAction
                                Drag.mimeData: ({ "text/plain": win.cardLine(row.modelData) })
                                RoseFace {
                                    plain: true; asRow: true; on: win.sel === row.index; pressed: rfTap1.pressed; hot: rowHov.hovered; rowLit: cardList.activeFocus ? 0.5 : 0.28
                                    anchors.fill: parent
                                    anchors.topMargin: 1
                                    anchors.bottomMargin: 1
                                    radius: 5
                                    color: win.sel === row.index ? FaceKit.instWashHot : (rowHov.hovered ? FaceKit.instWash : "transparent")
                                    border.width: win.sel === row.index && cardList.activeFocus ? 1 : 0
                                    border.color: Theme.swaIceInk
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s3
                                    anchors.rightMargin: Theme.s3
                                    spacing: Theme.s4
                                    Rectangle {
                                        Layout.preferredWidth: 6; Layout.preferredHeight: 6; radius: 3
                                        color: row.modelData.status === "ok" ? Theme.soften(win.ice, 0.7) : win.heat
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 5
                                        spacing: 0
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            textFormat: Text.PlainText
                                            text: row.modelData.name
                                            color: Theme.swaTextValue
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tLabel
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            text: row.modelData.variant
                                            color: FaceKit.instDim
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tMicro
                                            elide: Text.ElideRight
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 3
                                        spacing: 0
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            text: row.modelData.set
                                            color: FaceKit.instMuted
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tCaption
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            text: row.modelData.code
                                            color: FaceKit.instDim
                                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                                            font.pixelSize: Theme.tMicro
                                            elide: Text.ElideRight
                                        }
                                    }
                                    Cell { Layout.preferredWidth: 34; text: String(row.modelData.qty); color: row.modelData.qty > 1 ? Theme.swaTextValue : FaceKit.instDim }
                                    Cell { Layout.preferredWidth: 78; text: win.money(row.modelData.raw); color: row.modelData.raw === null ? FaceKit.instDim : Theme.swaTextValue }
                                    Cell { Layout.preferredWidth: 78; text: win.money(row.modelData.psa9); color: row.modelData.psa9 === null ? FaceKit.instDim : FaceKit.instMuted }
                                    Cell { Layout.preferredWidth: 84; text: win.money(row.modelData.psa10); color: row.modelData.psa10 === null ? FaceKit.instDim : win.ice }
                                }
                            }
                        }
                    }
                    ScrollRail { flick: cardList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: 30 }
                    SetEmpty {
                        visible: win.loaded && win.rows.length === 0
                        anchors.fill: parent
                        icon: win.error.length ? "warn" : "search"
                        error: win.error.length > 0
                        title: win.error.length ? qsTr("The binder is not here") : qsTr("No card matches")
                        text: win.error.length ? win.error : (win.query.length ? qsTr("Nothing in %1 matches “%2”.").arg(win.filterName).arg(win.query) : qsTr("Nothing in this list yet."))
                    }
                }

                // ── the selected card ──
                Item {
                    Layout.preferredWidth: 344
                    Layout.maximumWidth: 344
                    Layout.fillHeight: true
                    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
                    SetEmpty {
                        visible: win.card === null
                        anchors.fill: parent
                        icon: "info"
                        title: qsTr("Pick a card")
                        text: qsTr("Its sold prices, how many sales stand behind each, the notes and its source pages show here.")
                    }
                    Flickable {
                        id: detFlick
                        anchors.fill: parent
                        anchors.margins: Theme.s4
                        visible: win.card !== null
                        clip: true
                        contentWidth: width
                        contentHeight: detCol.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        ColumnLayout {
                            id: detCol
                            width: parent.width - Theme.s3
                            spacing: Theme.s3
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: win.card ? win.card.name : ""
                                color: Theme.swaTextValue
                                font.family: Theme.fUiTitle
                                font.pixelSize: Theme.tTitle
                                font.weight: Font.DemiBold
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: win.card ? (win.card.set + "  ·  " + win.card.code + (win.card.variant ? "\n" + win.card.variant : "") + (win.card.qty > 1 ? qsTr("\n%1 owned").arg(win.card.qty) : "")) : ""
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                wrapMode: Text.WordWrap
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                Rectangle { Layout.preferredWidth: 7; Layout.preferredHeight: 7; radius: 4; color: win.card && win.card.status === "ok" ? win.ice : win.heat }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: win.card ? (win.card.statusText || (win.card.status === "ok" ? qsTr("Verified") : qsTr("Needs checking"))) : ""
                                    color: win.card && win.card.status === "ok" ? FaceKit.instMuted : Theme.swaWeaveGlow
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    wrapMode: Text.WordWrap
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.s2
                                text: qsTr("SOLD PRICES")
                                color: FaceKit.instDim
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.instTLabel
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.14 * Theme.instTLabel
                            }
                            Repeater {
                                model: win.tiers
                                RowLayout {
                                    id: tierRow
                                    required property var modelData
                                    readonly property var price: win.card ? win.card[tierRow.modelData.k] : null
                                    readonly property var meta: win.card ? (win.card.m[tierRow.modelData.k] || ({})) : ({})
                                    Layout.fillWidth: true
                                    spacing: Theme.s3
                                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (tierRow.price !== null) Menu.openAtPointer([{ label: qsTr("Copy %1").arg(win.money(tierRow.price)), icon: "clip", action: function () { win.copyText(win.money(tierRow.price)); } }], null, tierRow.modelData.name, 0, 0) }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.preferredWidth: 104
                                        textFormat: Text.PlainText
                                        text: tierRow.modelData.name
                                        color: FaceKit.instMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: tierRow.price !== null && tierRow.meta.n ? qsTr("%1 sales · %2").arg(tierRow.meta.n).arg(win.day(tierRow.meta.last)) : ""
                                        color: FaceKit.instDim
                                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                                        font.pixelSize: Theme.tMicro
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        text: win.money(tierRow.price)
                                        color: tierRow.price === null ? FaceKit.instDim : (tierRow.modelData.k === "raw" ? Theme.swaTextValue : win.ice)
                                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                                        font.pixelSize: Theme.tLabel
                                        font.weight: tierRow.price === null ? Font.Normal : Font.DemiBold
                                    }
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                visible: !!win.card && win.card.qty > 1 && win.card.raw !== null
                                text: win.card ? qsTr("As owned (×%1): %2 raw").arg(win.card.qty).arg(win.money(win.card.raw * win.card.qty)) : ""
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.s2
                                visible: !!win.card && win.card.note.length > 0
                                text: qsTr("NOTES")
                                color: FaceKit.instDim
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.instTLabel
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.14 * Theme.instTLabel
                            }
                            TextEdit {
                                renderType: Theme.textCrisp
                                id: noteText
                                Layout.fillWidth: true
                                visible: !!win.card && win.card.note.length > 0
                                readOnly: true
                                selectByMouse: true
                                text: win.card ? win.card.note : ""
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                wrapMode: TextEdit.WordWrap
                                FieldMenu { target: noteText }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.s2
                                visible: !!win.card && win.card.src.length > 0
                                text: qsTr("WHERE THE PRICES COME FROM")
                                color: FaceKit.instDim
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.instTLabel
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.14 * Theme.instTLabel
                            }
                            Repeater {
                                model: win.card ? win.card.src : []
                                SetButton {
                                    required property string modelData
                                    Layout.fillWidth: true
                                    small: true; ghost: true
                                    icon: "next"
                                    text: qsTr("Open %1").arg(win.host(modelData))
                                    onClicked: win.openUrl(modelData)
                                }
                            }
                            SetButton {
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.s2
                                small: true
                                icon: "clip"
                                text: qsTr("Copy this card's details")
                                onClicked: { if (win.card) { win.copyText(win.cardText(win.card)); win.note = qsTr("Card details copied"); } }
                            }
                        }
                    }
                    ScrollRail { visible: win.card !== null; flick: detFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                }
            }

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: win.loaded && !win.error.length
                      ? qsTr("Real sold listings only — a tier with no sales says so, nothing is estimated.  ·  %1  ·  list updated %2%3").arg(win.sourcePath).arg(win.day(win.updated)).arg(win.newestSale ? qsTr("  ·  newest sale %1").arg(win.day(win.newestSale)) : "")
                      : ""
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                elide: Text.ElideRight
            }
        }
    }
}
