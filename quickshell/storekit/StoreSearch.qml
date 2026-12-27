// StoreSearch — the catalog (instant, friendly names) AND every package backend
// (pacman -Ss, the AUR helper, flatpak search; run together, a slow one never
// blocks the rest). Filter by source and by installed state, sort by best
// match / name / popularity. Up / Down walk the results, Enter opens, Menu or
// right-click opens the row's menu.
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: sp
    property var store: null
    readonly property var s: sp.store
    property string src: "all"
    property string inst: "all"
    property string sort: "best"
    spacing: Theme.s5

    readonly property var r: sp.s ? sp.s.srch : ({})
    readonly property bool fresh: sp.s && sp.s.srchFor === sp.s.query.trim()
    function keep(a) {
        var i = sp.s.isInstalled(a) || a.installed === true;
        if (sp.inst === "installed" && !i) return false;
        if (sp.inst === "available" && i) return false;
        return true;
    }
    function sorted(list) {
        var out = list.slice(), q = sp.s.query.trim().toLowerCase();
        if (sp.sort === "name") out.sort(function (a, b) { return String(a.name).localeCompare(String(b.name)); });
        else if (sp.sort === "popular") out.sort(function (a, b) { return Number(b.popularity || b.votes || 0) - Number(a.popularity || a.votes || 0); });
        return out;
    }
    readonly property var groups: {
        if (!sp.s) return [];
        var g = [];
        var cat = sp.s.catalogHits.filter(sp.keep);
        if ((sp.src === "all" || sp.src === "catalog") && cat.length) g.push({ id: "catalog", label: qsTr("Apps in the Store"), rows: sp.sorted(cat), total: cat.length });
        if (sp.fresh) {
            var p = (sp.r.pacman || []).filter(sp.keep), a = (sp.r.aur || []).filter(sp.keep), f = (sp.r.flatpak || []).filter(sp.keep);
            if ((sp.src === "all" || sp.src === "pacman") && p.length) g.push({ id: "pacman", label: qsTr("Arch repositories"), rows: sp.sorted(p), total: sp.r.pacmanTotal || p.length });
            if ((sp.src === "all" || sp.src === "aur") && a.length) g.push({ id: "aur", label: qsTr("AUR (community)"), rows: sp.sorted(a), total: sp.r.aurTotal || a.length });
            if ((sp.src === "all" || sp.src === "flatpak") && f.length) g.push({ id: "flatpak", label: qsTr("Flathub"), rows: sp.sorted(f), total: sp.r.flatpakTotal || f.length });
        }
        return g;
    }
    readonly property var flat: {
        var out = [];
        for (var i = 0; i < sp.groups.length; i++) {
            var gr = sp.groups[i];
            out.push({ kind: "cap", label: gr.label, n: gr.rows.length, total: gr.total, gid: gr.id });
            for (var j = 0; j < gr.rows.length; j++) out.push({ kind: "row", app: gr.rows[j], gid: gr.id });
        }
        return out;
    }
    readonly property int hits: {
        var n = 0;
        for (var i = 0; i < sp.groups.length; i++) n += sp.groups[i].rows.length;
        return n;
    }
    // every match, also the ones past the shown cap ("Show more" brings them in)
    readonly property int allHits: {
        var n = 0;
        for (var i = 0; i < sp.groups.length; i++) n += Math.max(sp.groups[i].total || 0, sp.groups[i].rows.length);
        return n;
    }
    function count(id) {
        if (id === "catalog") return sp.s.catalogHits.length;
        if (!sp.fresh) return 0;
        return id === "pacman" ? (sp.r.pacmanTotal || 0) : id === "aur" ? (sp.r.aurTotal || 0) : (sp.r.flatpakTotal || 0);
    }
    function onRow() { var r = sp.flat[lv.currentIndex]; return !!r && r.kind === "row"; }
    // a group heading with more results behind it: the keyboard stops there too (Enter = Show more)
    function hasMore(r) { return !!r && r.kind === "cap" && r.total > r.n && r.gid !== "catalog" && !!sp.s && sp.s.searchLimit < 5000; }
    function stop(i) { var r = sp.flat[i]; return !!r && (r.kind === "row" || sp.hasMore(r)); }
    function step(d) {
        var i = lv.currentIndex;
        do { i += d; } while (i >= 0 && i < sp.flat.length && !sp.stop(i));
        if (i >= 0 && i < sp.flat.length) { lv.currentIndex = i; lv.positionViewAtIndex(i, ListView.Contain); }
    }

    AppCap {
        ruled: true
        Layout.fillWidth: true
        label: sp.s && sp.s.searching ? qsTr("Searching every source for “%1”…").arg(sp.s.query.trim())
                   : sp.allHits > sp.hits ? qsTr("%1 results for “%2” · %3 shown").arg(sp.allHits).arg(sp.s ? sp.s.query.trim() : "").arg(sp.hits)
                   : qsTr("%1 results for “%2”").arg(sp.hits).arg(sp.s ? sp.s.query.trim() : "")
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s4
        AppSeg {
            small: true
            options: {
                var o = [{ value: "all", label: qsTr("All") }, { value: "catalog", label: qsTr("Store %1").arg(sp.count("catalog")) },
                         { value: "pacman", label: qsTr("Arch %1").arg(sp.count("pacman")) }];
                if (sp.s && sp.s.hasAurHelper && sp.s.includeAur) o.push({ value: "aur", label: qsTr("AUR %1").arg(sp.count("aur")) });
                if (sp.s && sp.s.hasFlatpak && sp.s.includeFlatpak) o.push({ value: "flatpak", label: qsTr("Flathub %1").arg(sp.count("flatpak")) });
                return o;
            }
            value: sp.src
            onSelected: function (v) { sp.src = v; }
        }
        AppSeg {
            small: true
            options: [{ value: "all", label: qsTr("Any") }, { value: "available", label: qsTr("Not installed") }, { value: "installed", label: qsTr("Installed") }]
            value: sp.inst
            onSelected: function (v) { sp.inst = v; }
        }
        AppSeg {
            small: true
            options: [{ value: "best", label: qsTr("Best match") }, { value: "name", label: qsTr("A–Z") }, { value: "popular", label: qsTr("Popular") }]
            value: sp.sort
            onSelected: function (v) { sp.sort = v; }
        }
    }

    // Flathub search without Flathub's catalog finds names only: offer it
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 40
        visible: sp.fresh && sp.r.flathubCatalog === false
        SmoothRect { property color swaInk: Theme.swaFill(Qt.color(Theme.swaLitIce[5]), 0.08); SwaPool {} anchors.fill: parent; radius: Theme.r2; color: Theme.mxBleed ? "transparent" : Theme.soften(Qt.color(Theme.swaLitIce[5]), 0.08); border.width: Theme.hair; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Qt.color(Theme.swaLitIce[5]), 0.45) }
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s4
            spacing: Theme.s4
            SetGlyph { mx: Theme.mx; name: "layers"; size: 14; color: Qt.color(Theme.swaLitIce[5]) }
            Text { renderType: Theme.textCrisp; Layout.fillWidth: true
                   text: qsTr("Flathub results show package names only until Flathub's app catalog is downloaded.")
                   color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight }
            SetButton { small: true; icon: "dl"; text: qsTr("Download catalog"); onClicked: sp.s.askFlathubCatalog() }
        }
    }
    Repeater {
        model: sp.fresh ? (sp.r.notes || []) : []
        delegate: Text {
            required property string modelData
            renderType: Theme.textCrisp
            text: qsTr("Not searched: %1").arg(modelData)
            color: Theme.swaWarnMi; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
        }
    }

    ListView {
        id: lv
        objectName: "sf-search-list"
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: sp.flat
        spacing: Theme.s2
        boundsBehavior: Flickable.StopAtBounds
        activeFocusOnTab: true
        currentIndex: -1
        Keys.onDownPressed: sp.step(1)
        Keys.onUpPressed: sp.step(-1)
        Keys.onReturnPressed: {
            if (sp.hasMore(sp.flat[lv.currentIndex])) { sp.s.showMoreResults(); return; }
            if (!sp.onRow()) { lv.currentIndex = -1; sp.step(1); }
            if (sp.onRow()) sp.s.openDetail(sp.flat[lv.currentIndex].app);
        }
        Keys.onEnterPressed: {
            if (sp.hasMore(sp.flat[lv.currentIndex])) { sp.s.showMoreResults(); return; }
            if (!sp.onRow()) { lv.currentIndex = -1; sp.step(1); }
            if (sp.onRow()) sp.s.openDetail(sp.flat[lv.currentIndex].app);
        }
        Keys.onMenuPressed: if (sp.onRow()) sp.s.appMenu(sp.flat[lv.currentIndex].app, "search")
        onActiveFocusChanged: if (activeFocus && !sp.onRow()) { lv.currentIndex = -1; sp.step(1); }
        // results from the slower sources arrive after the first ones and rebuild the list (the view then jumps to
        // index 0, a heading): keep the app the keyboard was on, or the first app
        property string keepId: ""
        onCurrentIndexChanged: if (sp.onRow()) keepId = String(sp.flat[currentIndex].app.id || "")
        onModelChanged: Qt.callLater(function () {
            if (!lv.activeFocus) return;
            for (var i = 0; i < sp.flat.length; i++)
                if (sp.flat[i].kind === "row" && String(sp.flat[i].app.id || "") === lv.keepId) { lv.currentIndex = i; return; }
            lv.currentIndex = -1; sp.step(1);
        })
        Connections { target: sp.s; function onResultsFocusRequested() { lv.forceActiveFocus(); } }
        ScrollRail { flick: lv }

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool isCap: row.modelData.kind === "cap"
            readonly property var a: row.modelData.app
            readonly property bool cur: lv.currentIndex === row.index && lv.activeFocus
            readonly property var st: sp ? sp.s : null
            width: lv.width - Theme.s5
            height: row.isCap ? 34 : 58

            RowLayout {
                visible: row.isCap
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.leftMargin: Theme.s3; anchors.bottomMargin: Theme.s2
                AppCap { label: row.isCap ? row.modelData.label : "" }
                Text {
                    renderType: Theme.textCrisp
                    text: row.isCap ? (row.modelData.total > row.modelData.n ? qsTr("showing %1 of %2").arg(row.modelData.n).arg(row.modelData.total) : String(row.modelData.n)) : ""
                    color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                }
                // more than one page of results: bring the next ones in (or type more to narrow it)
                SetButton {
                    id: moreBtn
                    visible: row.isCap && !!row.st && row.modelData.total > row.modelData.n && row.modelData.gid !== "catalog" && row.st.searchLimit < 5000
                    small: true; ghost: true; icon: "down"
                    text: qsTr("Show %1 more").arg(Math.min(240, row.modelData.total - row.modelData.n))
                    onClicked: row.st.showMoreResults()
                    // the keyboard is on this heading: Enter shows more
                    Rectangle {
                        visible: row.cur && row.isCap
                        anchors.fill: parent; anchors.margins: -3; radius: Theme.r2
                        color: "transparent"; border.width: 2; border.color: Theme.soften(Theme.swaRingInk, Theme.aFocus)
                    }
                }
            }

            Item {
                visible: !row.isCap
                anchors.fill: parent
                RoseFace { bare: Theme.mxBleed; SwaPlate {}
                    roseRadius: Theme.rPlate; pressed: rfTap1.pressed; hot: rh.hovered || row.cur; litHover: row.cur ? 0.45 : 0.18; rimRest: 0.28
                    anchors.fill: parent; radius: Theme.r2
                    color: row.cur ? Theme.soften(Theme.swaAccFill, 0.16) : Theme.soften(Theme.swaVoid, rh.hovered ? 0.46 : 0.26)
                    border.width: Theme.hair
                    border.color: row.cur ? Theme.soften(Theme.swaSeamInk, 0.8) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                }
                Rectangle { visible: row.cur; anchors.verticalCenter: parent.verticalCenter; width: 4; height: 20; radius: 2; color: Theme.swaAccInk }
                HoverWash { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: rh.hovered && !row.cur }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s5
                    anchors.rightMargin: Theme.s5
                    spacing: Theme.s5
                    StoreIcon { size: 34; path: row.isCap || !row.st ? "" : row.st.iconOf(row.a); glyph: row.isCap || !row.st ? "box" : row.st.glyphFor(row.a) }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.minimumWidth: 0
                        spacing: 1
                        RowLayout {
                            spacing: Theme.s3
                            Text {
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: row.isCap ? "" : (row.a.name || row.a.id)
                                color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                Layout.maximumWidth: 260
                            }
                            Text {
                                renderType: Theme.textCrisp
                                visible: !row.isCap && row.a.id !== row.a.name && row.modelData.gid !== "catalog"
                                text: row.isCap ? "" : row.a.id
                                color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                                Layout.maximumWidth: 220
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: row.isCap ? "" : (row.a.version || row.a.availVersion || "")
                                color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                            }
                            StoreChip { visible: !row.isCap && row.a.outOfDate === true; text: qsTr("Out of date"); tone: Theme.swaWarnMi }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: row.isCap ? "" : (row.a.summary || "")
                            color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: !row.isCap && (row.a.votes || 0) > 0
                        text: row.isCap ? "" : qsTr("%1 votes").arg(row.a.votes)
                        color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                    }
                    StoreChip { text: row.isCap || !row.st ? "" : row.st.srcLabel(row.a); tone: row.isCap || !row.st ? Theme.swaAccInk : row.st.srcColor(row.a) }
                    StoreAction {
                        store: row.st
                        app: row.isCap ? null : row.a
                        useOverride: !row.isCap && row.modelData.gid !== "catalog"
                        installedOverride: !row.isCap && row.a.installed === true
                    }
                }
                HoverHandler { id: rh; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: rfTap1; onTapped: { lv.forceActiveFocus(); lv.currentIndex = row.index; sp.s.openDetail(row.a); } }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { lv.forceActiveFocus(); lv.currentIndex = row.index; sp.s.appMenu(row.a, "search"); } }
            }
        }

        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            visible: sp.flat.length === 0
            text: sp.s && sp.s.searching ? qsTr("Searching…") : qsTr("Nothing found. Try another word, or fewer words.")
            color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tBody
        }
    }
}
