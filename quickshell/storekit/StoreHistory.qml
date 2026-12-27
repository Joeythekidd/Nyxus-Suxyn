// StoreHistory — everything that was installed, updated, downgraded or removed
// (pacman.log + flatpak history), newest first, grouped by day. Filter by kind
// and period, type to find a package, right-click a row for its details or to
// copy it, and undo the last system update.
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: hp
    property var store: null
    readonly property var s: hp.store
    readonly property bool loadFailed: !!hp.s && !hp.s.histLoaded && !hp.s.histLoading && hp.s.histLoadError !== ""
    property string kind: "all"
    property string period: "30"
    property string filt: ""
    spacing: Theme.s5

    readonly property real now: Date.now() / 1000
    readonly property var events: {
        if (!hp.s) return [];
        var out = [], f = hp.filt.trim().toLowerCase(), lim = hp.period === "all" ? 0 : hp.now - Number(hp.period) * 86400;
        for (var i = 0; i < hp.s.history.length; i++) {
            var e = hp.s.history[i];
            if (lim && e.ts < lim) continue;
            if (hp.kind === "installed" && e.kind !== "installed" && e.kind !== "reinstalled") continue;
            if (hp.kind === "upgraded" && e.kind !== "upgraded" && e.kind !== "downgraded") continue;
            if (hp.kind === "removed" && e.kind !== "removed") continue;
            if (f.length && String(e.name).toLowerCase().indexOf(f) < 0) continue;
            out.push(e);
        }
        return out;
    }
    readonly property var flat: {
        var out = [], day = "";
        for (var i = 0; i < hp.events.length; i++) {
            var e = hp.events[i], d = Qt.formatDate(new Date(e.ts * 1000), "yyyy-MM-dd");
            if (d !== day) {
                day = d;
                var age = Math.floor((new Date().setHours(0, 0, 0, 0) / 1000 - new Date(e.ts * 1000).setHours(0, 0, 0, 0) / 1000) / 86400);
                out.push({ cap: true, label: age === 0 ? qsTr("Today") : age === 1 ? qsTr("Yesterday") : Qt.formatDate(new Date(e.ts * 1000), "dddd d MMMM yyyy") });
            }
            out.push({ cap: false, e: e });
        }
        return out;
    }
    readonly property var tally: {
        var t = { installed: 0, upgraded: 0, removed: 0, days: {} };
        var lim = hp.now - 30 * 86400;
        if (!hp.s) return t;
        for (var i = 0; i < hp.s.history.length; i++) {
            var e = hp.s.history[i];
            if (e.ts < lim) continue;
            if (e.kind === "installed") t.installed++;
            else if (e.kind === "upgraded" || e.kind === "downgraded") t.upgraded++;
            else if (e.kind === "removed") t.removed++;
            t.days[Qt.formatDate(new Date(e.ts * 1000), "yyyyMMdd")] = true;
        }
        return t;
    }
    function tone(k) { return k === "installed" || k === "reinstalled" ? Theme.swaOkMi : k === "removed" ? Theme.swaDangerMi : k === "downgraded" ? Theme.swaWarnMi : Theme.swaAccInk; }
    function glyph(k) { return k === "installed" || k === "reinstalled" ? "plus" : k === "removed" ? "minus" : k === "downgraded" ? "down" : "up"; }
    function word(k) { return k === "installed" ? qsTr("Installed") : k === "reinstalled" ? qsTr("Reinstalled") : k === "removed" ? qsTr("Uninstalled") : k === "downgraded" ? qsTr("Downgraded") : qsTr("Updated"); }
    function rowMenu(e) {
        var a = hp.s.appIndex[e.name] || { id: e.name, name: e.name, pkgs: [e.name], source: e.source };
        var rows = [
            { label: qsTr("Details"), icon: "info", action: function () { hp.s.openDetail(a); } },
            { label: qsTr("Copy"), icon: "clip", action: function () { hp.s.copyText(e.name + " " + (e.from ? e.from + " -> " : "") + e.to); } },
            { label: qsTr("Show only %1").arg(e.name), icon: "filter", action: function () { ff.text = e.name; hp.filt = e.name; hp.period = "all"; } }
        ];
        Menu.openAtPointer(rows, null, e.name, 0, 0);
    }

    AppStats {
        Layout.fillWidth: true
        model: hp.s && hp.s.histLoaded ? [
            { label: qsTr("Installed · 30 d"), value: String(hp.tally.installed) },
            { label: qsTr("Updated · 30 d"), value: String(hp.tally.upgraded) },
            { label: qsTr("Uninstalled · 30 d"), value: String(hp.tally.removed) },
            { label: qsTr("Days with changes"), value: String(Object.keys(hp.tally.days).length) },
            { label: qsTr("Last full update"), value: hp.s.lastFullUpgrade ? hp.s.fmtAgo(hp.s.lastFullUpgrade) : "" }
        ] : []
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s4
        AppSeg {
            small: true
            options: [{ value: "all", label: qsTr("Everything") }, { value: "installed", label: qsTr("Installed") }, { value: "upgraded", label: qsTr("Updated") }, { value: "removed", label: qsTr("Uninstalled") }]
            value: hp.kind
            onSelected: function (v) { hp.kind = v; }
        }
        AppSeg {
            small: true
            options: [{ value: "7", label: qsTr("7 days") }, { value: "30", label: qsTr("30 days") }, { value: "all", label: qsTr("All") }]
            value: hp.period
            onSelected: function (v) { hp.period = v; }
        }
        Item { Layout.fillWidth: true }
        SetField {
            id: ff
            Layout.preferredWidth: 200
            placeholder: qsTr("Find a package")
            onEdited: function (t) { hp.filt = t; }
            FieldMenu { target: ff.inputItem }
        }
        SetButton { small: true; ghost: true; icon: "clock"; text: qsTr("Undo last update…"); onClicked: hp.s.askRollback() }
    }

    ListView {
        id: lv
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: hp.flat
        boundsBehavior: Flickable.StopAtBounds
        activeFocusOnTab: true
        reuseItems: true
        ScrollRail { flick: lv }
        Keys.onDownPressed: { var i = lv.currentIndex; do { i++; } while (i < hp.flat.length && hp.flat[i].cap); if (i < hp.flat.length) lv.currentIndex = i; }
        Keys.onUpPressed: { var i = lv.currentIndex; do { i--; } while (i >= 0 && hp.flat[i].cap); if (i >= 0) lv.currentIndex = i; }
        Keys.onMenuPressed: if (lv.currentIndex >= 0 && !hp.flat[lv.currentIndex].cap) hp.rowMenu(hp.flat[lv.currentIndex].e)
        Keys.onReturnPressed: if (lv.currentIndex >= 0 && !hp.flat[lv.currentIndex].cap) hp.s.openDetail(hp.s.appIndex[hp.flat[lv.currentIndex].e.name] || { id: hp.flat[lv.currentIndex].e.name, name: hp.flat[lv.currentIndex].e.name, pkgs: [hp.flat[lv.currentIndex].e.name], source: hp.flat[lv.currentIndex].e.source })

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool cur: lv.currentIndex === row.index && lv.activeFocus
            width: lv.width - Theme.s5
            height: row.modelData.cap ? 34 : 34

            AppCap {
                visible: row.modelData.cap
                ruled: true
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.leftMargin: Theme.s3; anchors.bottomMargin: Theme.s2
                label: row.modelData.cap ? row.modelData.label : ""
            }
            Item {
                visible: !row.modelData.cap
                anchors.fill: parent
                RoseFace {
                    asRow: true; on: row.cur; pressed: rfTap1.pressed; hot: rh.hovered
                    anchors.fill: parent; radius: Theme.r1
                    color: row.cur ? Theme.soften(Theme.swaAccFill, 0.14) : (rh.hovered ? Theme.soften(Theme.swaVoid, 0.40) : "transparent")
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s5
                    spacing: Theme.s5
                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 44; text: row.modelData.cap ? "" : hp.s.fmtTime(row.modelData.e.ts)
                           color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }
                    Rectangle { property color swaInk: row.modelData.cap ? "transparent" : Theme.swaFill(hp.tone(row.modelData.e.kind), 0.16); SwaPool {}
                        width: 20; height: 20; radius: 10
                        color: Theme.mxBleed ? "transparent" : row.modelData.cap ? "transparent" : Theme.soften(hp.tone(row.modelData.e.kind), 0.16)
                        SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: row.modelData.cap ? "box" : hp.glyph(row.modelData.e.kind); size: 11
                                   color: row.modelData.cap ? Theme.swaTextDim : hp.tone(row.modelData.e.kind) }
                    }
                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 92; text: row.modelData.cap ? "" : hp.word(row.modelData.e.kind)
                           color: row.modelData.cap ? Theme.swaTextDim : hp.tone(row.modelData.e.kind); font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 260; textFormat: Text.PlainText; text: row.modelData.cap ? "" : row.modelData.e.name
                           color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; elide: Text.ElideRight }
                    Text {
                        renderType: Theme.textCrisp; Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: row.modelData.cap ? "" : (row.modelData.e.from ? row.modelData.e.from + "  →  " + row.modelData.e.to : row.modelData.e.to)
                        color: Theme.swaTextMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; elide: Text.ElideRight
                    }
                    StoreChip { text: row.modelData.cap ? "" : (row.modelData.e.source === "flatpak" ? qsTr("Flathub") : qsTr("pacman"))
                                tone: row.modelData.cap ? Theme.swaAccInk : (row.modelData.e.source === "flatpak" ? Qt.color(Theme.swaLitIce[5]) : Theme.swaAccInk) }
                }
                HoverHandler { id: rh }
                TapHandler { id: rfTap1; onTapped: { lv.forceActiveFocus(); lv.currentIndex = row.index; } }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { lv.currentIndex = row.index; hp.rowMenu(row.modelData.e); } }
            }
        }
        SetEmpty {
            visible: hp.loadFailed
            anchors.fill: parent
            error: true
            icon: "warn"
            title: qsTr("Couldn't read the package log")
            text: hp.s ? qsTr("%1. Nothing was changed.").arg(hp.s.histLoadError) : ""
            SetButton { small: true; icon: "refresh"; objectName: "sf-history-retry"; text: qsTr("Try again"); Layout.alignment: Qt.AlignHCenter; onClicked: hp.s.loadHistory() }
        }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            visible: hp.flat.length === 0 && !hp.loadFailed
            text: hp.s && !hp.s.histLoaded ? qsTr("Reading the package log…") : qsTr("No changes in this period.")
            color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tBody
        }
    }
}
