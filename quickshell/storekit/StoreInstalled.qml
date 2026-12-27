// StoreInstalled — what is on this computer: every app (and, one click away,
// every package), with version, source, size on disk and the date it came.
// View: Apps / All packages / Added by you / Dependencies / Unneeded.
// Sort: Name / Size / Newest. Type to filter. Click selects, Ctrl+click and
// Shift+click select more, Ctrl+A all; Space toggles; Delete removes (after the
// plan and a question); Enter opens details; double-click opens the app.
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: ip
    property var store: null
    readonly property var s: ip.store
    readonly property bool orphErr: ip.view === "orphans" && !!ip.s && ip.s.instOrphError !== ""
    readonly property bool loadFailed: !!ip.s && !ip.s.instLoaded && !ip.s.instLoading && ip.s.instLoadError !== ""
    property string view: "apps"
    property string sort: "name"
    property string filt: ""
    property var sel: ({})
    property int anchorAt: -1
    spacing: Theme.s5

    readonly property var rows: {
        if (!ip.s) return [];
        var out = [], f = ip.filt.trim().toLowerCase(), all = ip.s.installed;
        for (var i = 0; i < all.length; i++) {
            var r = all[i];
            if (!ip.s.sourceOk(r) && r.source !== "aur") continue;
            if (ip.view === "apps" && !r.isApp) continue;
            if (ip.view === "explicit" && r.reason !== "explicit") continue;
            if (ip.view === "deps" && r.reason !== "dependency") continue;
            if (ip.view === "orphans" && !r.orphan) continue;
            if (f.length && (r.name + " " + r.id + " " + (r.summary || "")).toLowerCase().indexOf(f) < 0) continue;
            out.push(r);
        }
        out.sort(function (a, b) {
            if (ip.sort === "size") return Number(b.size || 0) - Number(a.size || 0);
            if (ip.sort === "date") return Number(b.date || 0) - Number(a.date || 0);
            return String(a.name).toLowerCase().localeCompare(String(b.name).toLowerCase());
        });
        return out;
    }
    readonly property var tally: {
        var t = { apps: 0, pkgs: 0, bytes: 0, aur: 0, fp: 0, orphans: 0, explicit: 0 };
        if (!ip.s) return t;
        for (var i = 0; i < ip.s.installed.length; i++) {
            var r = ip.s.installed[i];
            t.pkgs++; t.bytes += Number(r.size || 0);
            if (r.isApp) t.apps++;
            if (r.source === "aur") t.aur++;
            if (r.source === "flatpak") t.fp++;
            if (r.orphan) t.orphans++;
            if (r.reason === "explicit") t.explicit++;
        }
        return t;
    }
    readonly property var selRows: {
        var out = [];
        for (var i = 0; i < ip.rows.length; i++) if (ip.sel[ip.rows[i].id]) out.push(ip.rows[i]);
        return out;
    }
    readonly property real selBytes: {
        var b = 0;
        for (var i = 0; i < ip.selRows.length; i++) b += Number(ip.selRows[i].size || 0);
        return b;
    }
    onViewChanged: { ip.sel = {}; lv.currentIndex = -1; }

    function pick(i, mods) {
        var r = ip.rows[i];
        if (!r) return;
        var m = (mods & Qt.ShiftModifier) && ip.anchorAt >= 0 ? {} : ((mods & Qt.ControlModifier) ? Object.assign({}, ip.sel) : {});
        if ((mods & Qt.ShiftModifier) && ip.anchorAt >= 0) {
            var lo = Math.min(ip.anchorAt, i), hi = Math.max(ip.anchorAt, i);
            for (var k = lo; k <= hi; k++) m[ip.rows[k].id] = true;
        } else if (mods & Qt.ControlModifier) {
            if (m[r.id]) delete m[r.id]; else m[r.id] = true;
            ip.anchorAt = i;
        } else {
            m[r.id] = true;
            ip.anchorAt = i;
        }
        ip.sel = m;
        lv.currentIndex = i;
    }
    function selectAll() { var m = {}; for (var i = 0; i < ip.rows.length; i++) m[ip.rows[i].id] = true; ip.sel = m; }
    function removeNow() {
        var list = ip.selRows.length ? ip.selRows : (lv.currentIndex >= 0 ? [ip.rows[lv.currentIndex]] : []);
        if (list.length === 1) ip.s.request(list[0], "remove");
        else if (list.length > 1) ip.s.askRemoveMany(list);
    }

    AppStats {
        Layout.fillWidth: true
        model: ip.s && ip.s.instLoaded ? [
            { label: qsTr("Apps"), value: String(ip.tally.apps), tappable: true, lit: ip.view === "apps" },
            { label: qsTr("Packages"), value: String(ip.tally.pkgs), tappable: true, lit: ip.view === "all" },
            { label: qsTr("By you"), value: String(ip.tally.explicit), tappable: true, lit: ip.view === "explicit" },
            { label: qsTr("Disk"), value: ip.s.fmtBytes(ip.tally.bytes) },
            { label: qsTr("AUR"), value: String(ip.tally.aur) },
            { label: qsTr("Flatpak"), value: String(ip.tally.fp) },
            { label: qsTr("Unneeded"), value: ip.s.instOrphError ? "—" : String(ip.tally.orphans), level: ip.tally.orphans > 0 ? 1 : 0, tappable: true, lit: ip.view === "orphans" }
        ] : []
        onTapped: function (i) { ip.view = ["apps", "all", "explicit", "", "", "", "orphans"][i] || ip.view; }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s4
        AppSeg {
            small: true
            options: [{ value: "apps", label: qsTr("Apps") }, { value: "all", label: qsTr("All packages") }, { value: "explicit", label: qsTr("Added by you") },
                      { value: "deps", label: qsTr("Dependencies") }, { value: "orphans", label: qsTr("Unneeded") }]
            value: ip.view
            onSelected: function (v) { ip.view = v; }
        }
        AppSeg {
            small: true
            options: [{ value: "name", label: qsTr("A–Z") }, { value: "size", label: qsTr("Largest") }, { value: "date", label: qsTr("Newest") }]
            value: ip.sort
            onSelected: function (v) { ip.sort = v; }
        }
        Item { Layout.fillWidth: true }
        SetField {
            id: ff
            Layout.preferredWidth: 220
            placeholder: qsTr("Filter installed")
            onEdited: function (t) { ip.filt = t; }
            inputItem.Keys.onDownPressed: function (e) { lv.forceActiveFocus(); if (lv.currentIndex < 0) ip.pick(0, 0); e.accepted = true; }
            FieldMenu { target: ff.inputItem }
        }
    }

    // selection bar
    RowLayout {
        Layout.fillWidth: true
        visible: ip.selRows.length > 1
        spacing: Theme.s4
        Text {
            renderType: Theme.textCrisp
            text: qsTr("%1 selected · %2").arg(ip.selRows.length).arg(ip.s ? ip.s.fmtBytes(ip.selBytes) : "")
            color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
        }
        Item { Layout.fillWidth: true }
        SetButton { small: true; ghost: true; text: qsTr("Clear"); onClicked: ip.sel = {} }
        SetButton { small: true; icon: "trash"; text: qsTr("Uninstall %1…").arg(ip.selRows.length); onClicked: ip.removeNow() }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: ip.view === "orphans" && ip.tally.orphans > 0
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: qsTr("These came in as dependencies, and nothing installed needs them now.")
            color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
        }
        SetButton { small: true; icon: "trash"; text: qsTr("Uninstall all unneeded…"); onClicked: ip.s.askOrphans() }
    }

    ListView {
        id: lv
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: ip.rows
        spacing: Theme.s1
        boundsBehavior: Flickable.StopAtBounds
        activeFocusOnTab: true
        currentIndex: -1
        reuseItems: true
        ScrollRail { flick: lv }
        Keys.onPressed: function (e) {
            var ctrl = e.modifiers & Qt.ControlModifier, shift = e.modifiers & Qt.ShiftModifier;
            if (e.key === Qt.Key_Down || e.key === Qt.Key_Up) {
                var n = Math.max(0, Math.min(ip.rows.length - 1, lv.currentIndex + (e.key === Qt.Key_Down ? 1 : -1)));
                ip.pick(n, shift ? Qt.ShiftModifier : 0);
                lv.positionViewAtIndex(n, ListView.Contain);
                e.accepted = true;
            } else if (e.key === Qt.Key_Space) {
                if (lv.currentIndex >= 0) ip.pick(lv.currentIndex, Qt.ControlModifier);
                e.accepted = true;
            } else if (ctrl && e.key === Qt.Key_A) {
                ip.selectAll(); e.accepted = true;
            } else if (e.key === Qt.Key_Delete) {
                ip.removeNow(); e.accepted = true;
            } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                if (lv.currentIndex >= 0) ip.s.openDetail(ip.rows[lv.currentIndex]);
                e.accepted = true;
            } else if (e.key === Qt.Key_Menu) {
                if (lv.currentIndex >= 0) ip.s.appMenu(ip.rows[lv.currentIndex], "installed");
                e.accepted = true;
            }
        }

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool picked: !!ip.sel[row.modelData.id]
            readonly property bool cur: lv.currentIndex === row.index && lv.activeFocus
            readonly property string js: ip.s.jobState(row.modelData)
            width: lv.width - Theme.s5
            height: 52

            RoseFace { bare: Theme.mxBleed; SwaPlate {}
                roseRadius: Theme.rPlate; pressed: rfTap1.pressed; hot: rh.hovered || row.picked; litHover: row.picked ? 0.5 : 0.18; rimRest: 0.28
                anchors.fill: parent; radius: Theme.r2
                color: row.picked ? Theme.soften(Theme.swaAccFill, 0.18) : Theme.soften(Theme.swaVoid, rh.hovered ? 0.44 : 0.24)
                border.width: Theme.hair
                border.color: row.picked || row.cur ? Theme.soften(Theme.swaSeamInk, 0.8) : Theme.soften(Theme.swaWashInk, Theme.aWash)
            }
            Rectangle { visible: !Theme.rose && (row.picked); anchors.verticalCenter: parent.verticalCenter; width: 4; height: 20; radius: 2; color: Theme.swaAccInk }
            Rectangle {
                anchors.fill: parent; radius: Theme.r2; color: "transparent"; visible: row.cur
                border.width: 2; border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaRingInk, Theme.aFocus)) : Theme.soften(Theme.swaRingInk, Theme.aFocus)
            }
            HoverWash { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: rh.hovered && !row.picked }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.s5
                anchors.rightMargin: Theme.s5
                spacing: Theme.s5
                StoreIcon { size: 32; path: row.modelData.icon || ""; glyph: row.modelData.source === "flatpak" ? "layers" : (row.modelData.isApp ? "apps" : "box") }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 0
                    spacing: 0
                    RowLayout {
                        spacing: Theme.s3
                        Layout.fillWidth: true
                        Text {
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: row.modelData.name
                            color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.maximumWidth: 260
                            Layout.minimumWidth: 0
                        }
                        Text {
                            renderType: Theme.textCrisp
                            visible: row.modelData.name !== row.modelData.id
                            text: row.modelData.id
                            color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: 1
                        }
                        StoreChip { visible: ip.s.updateIndex[row.modelData.id] !== undefined; text: qsTr("Update"); tone: Theme.swaWeave }
                        StoreChip { visible: row.modelData.protected === true; text: qsTr("Needed"); tone: Theme.swaTextDim }
                        StoreChip { visible: row.modelData.orphan === true; text: qsTr("Unneeded"); tone: Theme.swaWarnMi }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: row.modelData.summary || ""
                        color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.preferredWidth: 120
                    text: row.modelData.version
                    color: Theme.swaTextMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                }
                Item {
                    Layout.preferredWidth: 104
                    Layout.preferredHeight: 20
                    StoreChip { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: ip.s.srcLabel(row.modelData); tone: ip.s.srcColor(row.modelData) }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.preferredWidth: 64
                    horizontalAlignment: Text.AlignRight
                    text: ip.s.fmtBytes(row.modelData.size)
                    color: Theme.swaText; font.family: Theme.swaNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 })
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.preferredWidth: 78
                    horizontalAlignment: Text.AlignRight
                    text: ip.s.fmtDate(row.modelData.date)
                    color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                }
                RowLayout {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 120
                    Layout.maximumWidth: 120
                    layoutDirection: Qt.RightToLeft
                    spacing: Theme.s2
                    AppGhost { visible: row.js === "" && row.modelData.protected !== true; compact: true; icon: "trash"; onTapped: ip.s.request(row.modelData, "remove") }
                    AppGhost { visible: row.js === "" && !!row.modelData.desktop; compact: true; icon: "play"; onTapped: ip.s.launch(row.modelData) }
                    SetButton { visible: row.js !== ""; small: true; busy: row.js === "working"; ghost: row.js === "queued"; text: row.js === "queued" ? qsTr("Queued") : qsTr("Working…") }
                }
            }
            HoverHandler { id: rh }
            TapHandler {
                id: rfTap1
                acceptedButtons: Qt.LeftButton
                onTapped: function (ev) { lv.forceActiveFocus(); ip.pick(row.index, ev.modifiers); }
                onDoubleTapped: { if (row.modelData.desktop) ip.s.launch(row.modelData); else ip.s.openDetail(row.modelData); }
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: { lv.forceActiveFocus(); if (!row.picked) ip.pick(row.index, 0); ip.s.appMenu(row.modelData, "installed"); }
            }
        }

        SetEmpty {
            visible: ip.loadFailed
            anchors.fill: parent
            error: true
            icon: "warn"
            title: qsTr("Couldn't read what is installed")
            text: ip.s ? qsTr("%1. Nothing was changed.").arg(ip.s.instLoadError) : ""
            SetButton { small: true; icon: "refresh"; objectName: "sf-installed-retry"; text: qsTr("Try again"); Layout.alignment: Qt.AlignHCenter; onClicked: ip.s.loadInstalled() }
        }
        SetEmpty {
            visible: Theme.mxBleed && ip.rows.length === 0 && !ip.loadFailed
            anchors.fill: parent
            icon: ip.s && !ip.s.instLoaded ? "clock" : ip.filt.length ? "search" : "box"
            title: ip.s && !ip.s.instLoaded ? qsTr("Reading what is installed…") : ip.orphErr ? qsTr("Couldn't check for unneeded packages") : ip.filt.length ? qsTr("Nothing installed matches “%1”").arg(ip.filt) : qsTr("Nothing to show here")
            text: ip.s && !ip.s.instLoaded ? "" : ip.orphErr ? qsTr("%1. Nothing was changed.").arg(ip.s.instOrphError) : ip.filt.length ? qsTr("Try fewer letters, or another list above.") : qsTr("Nothing on this computer is in this list. Pick another one above, or find something on Home.")
        }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            visible: !Theme.mxBleed && ip.rows.length === 0 && !ip.loadFailed
            text: ip.s && !ip.s.instLoaded ? qsTr("Reading what is installed…") : ip.orphErr ? qsTr("Could not be checked.") : ip.filt.length ? qsTr("Nothing installed matches “%1”.").arg(ip.filt) : qsTr("Nothing to show here.")
            color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tBody
        }
    }
}
