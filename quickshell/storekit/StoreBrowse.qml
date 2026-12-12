// StoreBrowse — a category, a source (Arch repositories / AUR / Flathub) or a
// collection, as a grid of StoreTiles. Filter (All / Not installed /
// Installed), sort (Name / Size / Installed first), and the arrow keys walk the
// grid (GridView key navigation), Enter opens, Menu opens the tile's menu.
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: br
    property var store: null
    readonly property var s: br.store
    property string filter: "all"
    property string sort: "name"
    property var more: []
    property bool moreLoading: false
    property string moreFor: ""
    spacing: Theme.s5

    // "More in the repositories": a real backend search on the category's
    // own term (catalog `search`), minus what the shelf already shows
    readonly property var cat: {
        if (!br.s || br.s.browseKind !== "category") return null;
        for (var i = 0; i < br.s.categories.length; i++) if (br.s.categories[i].id === br.s.browseId) return br.s.categories[i];
        return null;
    }
    function loadMore() {
        var term = br.cat && br.cat.search ? br.cat.search : "";
        if (!term.length || br.moreFor === term) return;
        br.moreFor = term;
        br.more = [];
        br.moreLoading = true;
        br.s.runJson(["search", term], function (j) {
            if (!br || br.moreFor !== term) return;      // closed, or another shelf since
            br.moreLoading = false;
            var out = [];
            if (j) out = (j.pacman || []).slice(0, 18).concat((j.flatpak || []).slice(0, 8)).concat((j.aur || []).slice(0, 6));
            br.more = out;
        });
    }
    onCatChanged: br.loadMore()
    Component.onCompleted: br.loadMore()

    readonly property var coll: {
        if (!br.s || br.s.browseKind !== "collection") return null;
        for (var i = 0; i < br.s.collections.length; i++) if (br.s.collections[i].id === br.s.browseId) return br.s.collections[i];
        return null;
    }
    readonly property var base: {
        if (!br.s) return [];
        var out = [], k = br.s.browseKind, id = br.s.browseId;
        if (k === "category") {
            for (var i = 0; i < br.s.categories.length; i++) if (br.s.categories[i].id === id) out = br.s.categories[i].apps.slice();
        } else if (k === "collection" && br.coll) {
            for (var c = 0; c < br.coll.apps.length; c++) { var a = br.s.appIndex[br.coll.apps[c]]; if (a) out.push(a); }
        } else if (k === "source") {
            var l = br.s.catalogList;
            for (var j = 0; j < l.length; j++) {
                var sk = br.s.srcKind(l[j]);
                if (sk === "nyxus") sk = "pacman";
                if (sk === id) { out.push(l[j]); continue; }
                for (var x = 0; x < (l[j].alt || []).length; x++) if (l[j].alt[x].source === id) { out.push(l[j]); break; }
            }
        }
        var kept = [];
        for (var t = 0; t < out.length; t++) if (br.s.sourceOk(out[t]) || k === "source") kept.push(out[t]);
        return kept;
    }
    readonly property var shown: {
        var out = [];
        for (var i = 0; i < br.base.length; i++) {
            var inst = br.s.isInstalled(br.base[i]);
            if (br.filter === "available" && inst) continue;
            if (br.filter === "installed" && !inst) continue;
            out.push(br.base[i]);
        }
        var s = br.s;
        out.sort(function (a, b) {
            if (br.sort === "size") return Number(b.instSize || 0) - Number(a.instSize || 0);
            if (br.sort === "installed") { var d = (s.isInstalled(b) ? 1 : 0) - (s.isInstalled(a) ? 1 : 0); if (d) return d; }
            return String(a.name).localeCompare(String(b.name));
        });
        return out;
    }
    readonly property int instCount: {
        var n = 0;
        for (var i = 0; i < br.base.length; i++) if (br.s.isInstalled(br.base[i])) n++;
        return n;
    }

    // what this shelf is
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s5
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.s1
            AppCap {
                label: qsTr("%1 apps · %2 installed").arg(br.base.length).arg(br.instCount)
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: text.length > 0
                text: br.coll ? br.coll.blurb
                      : br.s.browseKind === "source" && br.s.browseId === "aur" ? qsTr("Built on this computer from community recipes (PKGBUILDs). Not checked by Arch: install what you trust. Search finds every AUR package, not just these.")
                      : br.s.browseKind === "source" && br.s.browseId === "flatpak" ? qsTr("Sandboxed apps from Flathub. They bring their own libraries and update on their own schedule. Search finds all %1 Flathub apps.").arg((br.s.sources.flatpakRemotes && br.s.sources.flatpakRemotes.length) ? br.s.sources.flatpakRemotes[0].apps : "")
                      : br.s.browseKind === "source" ? qsTr("Packaged and signed by Arch Linux, and updated together with the system. Search finds every package in the repositories.")
                      : ""
                color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                wrapMode: Text.WordWrap
            }
        }
        AppSeg {
            small: true
            options: [{ value: "all", label: qsTr("All") }, { value: "available", label: qsTr("Not installed") }, { value: "installed", label: qsTr("Installed") }]
            value: br.filter
            onSelected: function (v) { br.filter = v; }
        }
        AppSeg {
            small: true
            options: [{ value: "name", label: qsTr("A–Z") }, { value: "size", label: qsTr("Size") }, { value: "installed", label: qsTr("Installed first") }]
            value: br.sort
            onSelected: function (v) { br.sort = v; }
        }
    }

    GridView {
        id: grid
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        readonly property int cols: Math.max(2, Math.floor((width - Theme.s5) / 230))
        cellWidth: Math.floor((width - Theme.s5) / grid.cols)
        cellHeight: 156 + Theme.s5
        model: br.shown
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: true
        activeFocusOnTab: true
        currentIndex: -1
        highlightFollowsCurrentItem: false
        Keys.onReturnPressed: if (grid.currentIndex >= 0) br.s.openDetail(br.shown[grid.currentIndex])
        Keys.onEnterPressed: if (grid.currentIndex >= 0) br.s.openDetail(br.shown[grid.currentIndex])
        Keys.onMenuPressed: if (grid.currentIndex >= 0) br.s.appMenu(br.shown[grid.currentIndex], "browse")
        onActiveFocusChanged: if (activeFocus && currentIndex < 0 && count > 0) currentIndex = 0
        ScrollRail { flick: grid }
        Text {
            renderType: Theme.textCrisp
            visible: br.shown.length === 0
            anchors.centerIn: parent
            text: br.filter === "installed" ? qsTr("Nothing here is installed yet.") : br.filter === "available" ? qsTr("Everything here is installed.") : qsTr("Nothing in this shelf.")
            color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tBody
        }
        footer: ColumnLayout {
            width: grid.width - Theme.s5
            spacing: Theme.s3
            visible: br.cat !== null && (br.more.length > 0 || br.moreLoading)
            height: visible ? implicitHeight + Theme.s6 : 0
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s4
                AppCap { label: br.cat ? qsTr("More for “%1” in the repositories and Flathub").arg(br.cat.search) : ""; Layout.fillWidth: true }
                SetButton { small: true; ghost: true; icon: "search"; text: qsTr("Search all")
                            onClicked: br.s.setQuery(br.cat.search) }
            }
            Text {
                renderType: Theme.textCrisp
                visible: br.moreLoading
                text: qsTr("Searching the package lists…")
                color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: Theme.s4
                rowSpacing: Theme.s3
                Repeater {
                    model: br.more
                    delegate: Item {
                        id: mr
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 52
                        RoseFace { bare: Theme.mxBleed; SwaPlate {}
                            roseRadius: Theme.rPlate; pressed: rfTap1.pressed; hot: mh.hovered
                            anchors.fill: parent; radius: Theme.r2
                            color: Theme.soften(Theme.swaVoid, mh.hovered ? 0.44 : 0.24)
                            border.width: Theme.hair
                            border.color: mh.hovered ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s4
                            spacing: Theme.s4
                            StoreIcon { size: 28; path: br.s.iconOf(mr.modelData); glyph: br.s.glyphFor(mr.modelData) }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                RowLayout {
                                    spacing: Theme.s3
                                    Text { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: mr.modelData.name; color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                                           font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.maximumWidth: 190 }
                                    StoreChip { text: br.s.srcLabel(mr.modelData); tone: br.s.srcColor(mr.modelData) }
                                }
                                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; textFormat: Text.PlainText; text: mr.modelData.summary || ""
                                       color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight }
                            }
                            StoreAction { store: br.s; app: mr.modelData; useOverride: true; installedOverride: mr.modelData.installed === true }
                        }
                        HoverHandler { id: mh; cursorShape: Qt.PointingHandCursor }
                        TapHandler { id: rfTap1; onTapped: br.s.openDetail(mr.modelData) }
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: br.s.appMenu(mr.modelData, "browse") }
                    }
                }
            }
        }
        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight
            StoreTile {
                anchors.fill: parent
                anchors.rightMargin: Theme.s5
                anchors.bottomMargin: Theme.s5
                store: br.s
                app: cell.modelData
                ctx: "browse"
                activeFocusOnTab: false
                Rectangle {
                    anchors.fill: parent; anchors.margins: -2; radius: Theme.r2 + 2
                    color: "transparent"
                    visible: grid.activeFocus && grid.currentIndex === cell.index
                    border.width: 2; border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaRingInk, Theme.aFocus)) : Theme.soften(Theme.swaRingInk, Theme.aFocus)
                }
            }
        }
    }
}
