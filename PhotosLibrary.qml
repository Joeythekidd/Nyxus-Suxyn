pragma ComponentBehavior: Bound
import Quickshell
import QtQuick
import QtQuick.Layouts

// PHOTOS · the library. A rail of sections on the left (Library, Favourites, Recently Added, Videos,
// Screenshots, Panoramas, Edited · People, Places · Albums · Folders · Duplicates, Hidden, Recently
// Deleted), and on the right the section itself: the timeline grid (Years · Months · Days · All Photos),
// album / folder / people cards, the map, or Recently Deleted. A selection floats a capsule of verbs at
// the foot; every picture has a right-click menu; pictures drag out to other apps and onto albums;
// files dropped on the window are imported.
Item {
    id: L

    required property var lib
    required property var win                 // the Photos window (menus are placed against it)
    signal openPaths(var paths, int index)
    signal slideshow(var paths, int index)
    signal comparePair(var paths)
    signal editPath(var paths, int index)

    readonly property var grid: gridLoader.item
    function focusGrid() { if (L.grid) L.grid.forceActiveFocus(); else L.forceActiveFocus(); }
    function say(t) { L.lib.notice(t); }

    // ── menus ──
    function menuAt(entries, title, x, y) { Menu.openAtPointer(entries, null, title, L.win.x + x, L.win.y + y); }
    function menuUnder(item, entries, title) {
        var p = item.mapToItem(null, 0, item.height + 4);
        L.menuAt(entries, title, p.x, p.y);
    }
    function albumEntries(paths) {
        var rows = [{ label: qsTr("New album…"), icon: "plus", action: function () { L.askName("new", paths); } }];
        if (L.lib.albums.length) rows.push({ separator: true });
        for (var i = 0; i < L.lib.albums.length; i++) {
            var a = L.lib.albums[i];
            rows.push({ label: a.name, icon: "layers", hint: String(a.n),
                        action: (function (id, nm) { return function () { L.lib.addToAlbum(id, nm, paths); }; })(a.id, a.name) });
        }
        return rows;
    }
    function exportEntries(paths) {
        return [{ label: qsTr("Originals…"), icon: "dl", action: function () { L.lib.exportTo(paths, "original", 0); } },
                { label: qsTr("JPEG, full size…"), icon: "img", action: function () { L.lib.exportTo(paths, "jpeg", 0); } },
                { label: qsTr("JPEG, 2048 px…"), icon: "img", action: function () { L.lib.exportTo(paths, "jpeg", 2048); } },
                { label: qsTr("JPEG, 1080 px (for sharing)…"), icon: "img", action: function () { L.lib.exportTo(paths, "jpeg", 1080); } }];
    }
    function verbsFor(paths, index) {
        var one = paths.length === 1, p = paths[0], rows = [];
        var it = L.lib.itemOf(p), video = it && it[4] === "video";
        if (L.lib.section === "trash") {
            var ids = L.trashIds(paths);
            rows.push({ label: one ? qsTr("Put back") : qsTr("Put back %1").arg(paths.length), icon: "undo", action: function () { L.lib.restore(ids); } });
            rows.push({ separator: true });
            rows.push({ label: one ? qsTr("Delete permanently…") : qsTr("Delete %1 permanently…").arg(paths.length), icon: "trash", danger: true,
                        why: "asks-itself", action: function () { L.askPurge(ids); } });
            return rows;
        }
        rows.push({ label: one ? qsTr("Open") : qsTr("Open %1").arg(paths.length), icon: "img", hint: "Enter",
                    action: function () { L.openSelection(index); } });
        if (one && !video) rows.push({ label: qsTr("Edit"), icon: "pen", hint: "E", action: function () { L.editPath(L.lib.paths(), index); } });
        if (paths.length === 2) rows.push({ label: qsTr("Compare the two"), icon: "compare", action: function () { L.comparePair(paths); } });
        rows.push({ label: qsTr("Slideshow"), icon: "play", action: function () { L.slideshow(paths.length > 1 ? paths : L.lib.paths(), paths.length > 1 ? 0 : index); } });
        rows.push({ separator: true });
        var fav = L.lib.allFav(paths);
        rows.push({ label: fav ? qsTr("Remove from Favourites") : qsTr("Add to Favourites"), icon: "heart", hint: "F",
                    action: function () { L.lib.favourite(paths, !fav); } });
        rows.push({ label: qsTr("Add to album"), icon: "layers", items: L.albumEntries(paths) });
        if (L.lib.section === "album")
            rows.push({ label: qsTr("Remove from this album"), icon: "minus", action: function () { L.lib.removeFromAlbum(paths); } });
        rows.push({ separator: true });
        rows.push({ label: one ? (video ? qsTr("Copy") : qsTr("Copy picture")) : qsTr("Copy %1 files").arg(paths.length), icon: "copy", hint: "Ctrl+C",
                    action: function () { L.lib.share(paths); } });
        if (one) rows.push({ label: qsTr("Copy path"), icon: "code", cmd: ["nyxus-context-menu.sh", "act", "copy-path", p] });
        rows.push({ label: qsTr("Export"), icon: "dl", items: L.exportEntries(paths) });
        if (one && !video) rows.push({ label: qsTr("Set as wallpaper"), icon: "screen", action: function () { L.lib.wallpaper(p); } });
        if (one) rows.push({ label: qsTr("Show in Files"), icon: "folder", hint: "Ctrl+R", cmd: ["nyxus-context-menu.sh", "act", "open-folder", p] });
        rows.push({ separator: true });
        rows.push({ label: L.lib.section === "hidden" ? qsTr("Unhide") : qsTr("Hide"), icon: "eye-off",
                    action: function () { L.lib.hide(paths, L.lib.section !== "hidden"); } });
        rows.push({ label: one ? qsTr("Move to Recently Deleted") : qsTr("Move %1 to Recently Deleted").arg(paths.length), icon: "trash", hint: "Del", danger: true,
                    why: "asks-itself", action: function () { L.askTrash(paths); } });
        return rows;
    }
    function openSelection(index) {
        var sel = L.lib.selected();
        if (sel.length > 1) { L.openPaths(sel, Math.max(0, sel.indexOf(L.lib.items[index] ? L.lib.items[index][0] : ""))); return; }
        L.openPaths(L.lib.paths(), index);
    }
    function trashIds(paths) {
        var ids = [];
        for (var i = 0; i < paths.length; i++) { var it = L.lib.itemOf(paths[i]); if (it && it[13]) ids.push(it[13]); }
        return ids;
    }
    function backgroundEntries() {
        var rows = [];
        if (L.lib.items.length) rows.push({ label: qsTr("Select all"), icon: "check", hint: "Ctrl+A", action: function () { L.lib.selectAll(); } });
        rows.push({ label: qsTr("Import…"), icon: "dl", hint: "Ctrl+I", action: function () { L.lib.pickAndImport(); } });
        rows.push({ label: qsTr("New album…"), icon: "plus", action: function () { L.askName("new", []); } });
        if (L.lib.timeline) {
            rows.push({ separator: true });
            var z = [["years", qsTr("Years")], ["months", qsTr("Months")], ["days", qsTr("Days")], ["all", qsTr("All Photos")]];
            for (var i = 0; i < z.length; i++)
                rows.push({ label: z[i][1], icon: "grid", check: L.lib.zoom === z[i][0], hint: "Ctrl+" + (i + 1),
                            action: (function (v) { return function () { L.setZoom(v); }; })(z[i][0]) });
        }
        rows.push({ separator: true });
        rows.push({ label: qsTr("Bigger thumbnails"), icon: "zoom", hint: "+", action: function () { L.tileZoom(1); } });
        rows.push({ label: qsTr("Smaller thumbnails"), icon: "zoom", hint: "−", action: function () { L.tileZoom(-1); } });
        rows.push({ label: qsTr("Look for new pictures"), icon: "refresh", hint: "F5", action: function () { L.lib.scan(); } });
        return rows;
    }
    function moreEntries() {
        var rows = [];
        if (L.lib.items.length && L.lib.gridSection) rows.push({ label: qsTr("Slideshow"), icon: "play", action: function () { L.slideshow(L.lib.paths(), 0); } });
        rows.push({ label: qsTr("Look for new pictures"), icon: "refresh", hint: "F5", action: function () { L.lib.scan(); } });
        rows.push({ label: qsTr("Library folders"), icon: "folder", items: L.rootEntries() });
        rows.push({ label: L.railOn ? qsTr("Hide the sidebar") : qsTr("Show the sidebar"), icon: "menu", hint: "Ctrl+B", action: function () { L.railOn = !L.railOn; } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Keyboard shortcuts"), icon: "kb", hint: "?", action: function () { L.win.helpOn = true; } });
        return rows;
    }
    function rootEntries() {
        var rows = [], roots = (L.lib.counts.roots || []);
        for (var i = 0; i < roots.length; i++)
            rows.push({ label: roots[i].replace(L.lib.home, "~"), icon: "folder",
                        items: [{ label: qsTr("Show in Files"), icon: "folder", cmd: ["nyxus-context-menu.sh", "act", "open-folder", roots[i]] },
                                { label: qsTr("Stop showing this folder"), icon: "minus",
                                  action: (function (r) { return function () { L.lib.removeRoot(r); }; })(roots[i]) }] });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Add a folder…"), icon: "plus", action: function () { L.lib.addRoot(); } });
        return rows;
    }
    function importEntries() {
        var rows = [{ label: qsTr("From a folder…"), icon: "folder", action: function () { L.lib.pickAndImport(); } }];
        for (var i = 0; i < L.lib.sources.length; i++) {
            var s = L.lib.sources[i];
            rows.push({ label: qsTr("From %1").arg(s.name), icon: "phone", action: (function (p) { return function () { L.lib.importFrom(p); }; })(s.path) });
        }
        if (!L.lib.sources.length) rows.push({ label: qsTr("No camera or phone connected"), icon: "phone", hint: "", action: function () { L.lib.findSources(); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Look for new pictures in the library"), icon: "refresh", action: function () { L.lib.scan(); } });
        return rows;
    }
    function albumMenu(a) {
        return [{ label: qsTr("Open"), icon: "layers", action: function () { L.lib.open("album", { album: a.id, name: a.name }); } },
                { label: qsTr("Slideshow"), icon: "play", action: function () { if (a.n) { L.lib.call(["list", JSON.stringify({ section: "album", album: a.id })], function (j) { if (j && j.items) L.slideshow(j.items.map(function (x) { return x[0]; }), 0); }); } } },
                { label: qsTr("Rename…"), icon: "pen", action: function () { L.askName("rename", [], a); } },
                { separator: true },
                { label: qsTr("Delete album…"), icon: "trash", danger: true, why: "asks-itself", action: function () { L.askDelAlbum(a); } }];
    }

    // ── sheets ──
    property string nameMode: ""          // new | rename
    property var namePaths: []
    property var nameAlbum: null
    function askName(mode, paths, album) {
        L.nameMode = mode; L.namePaths = paths || []; L.nameAlbum = album || null;
        nameSheet.shown = true;
        Qt.callLater(function () {
            nameSheet.passwordBox.inputItem.echoMode = TextInput.Normal;
            nameSheet.passwordBox.text = mode === "rename" && album ? album.name : "";
            nameSheet.passwordBox.inputItem.selectAll();
        });
    }
    property var trashAsk: []
    function askTrash(paths) { if (paths.length) { L.trashAsk = paths; trashSheet.shown = true; } }
    property var purgeAsk: []
    function askPurge(ids) { if (ids.length) { L.purgeAsk = ids; purgeSheet.shown = true; } }
    property var delAlbum: null
    function askDelAlbum(a) { L.delAlbum = a; delAlbumSheet.shown = true; }

    // ── view state ──
    property bool railOn: true
    function setZoom(z) { L.lib.zoom = z; L.lib.reload(); }
    function tileZoom(d) {
        var steps = [96, 120, 150, 190, 240, 300];
        var i = 0;
        while (i < steps.length - 1 && steps[i] < L.lib.tile) i++;
        L.lib.tile = steps[Math.max(0, Math.min(steps.length - 1, i + d))];
    }
    readonly property string gridMode: {
        if (L.lib.section === "trash" || L.lib.section === "album" || L.lib.section === "dupes") return "plain";
        if (L.lib.timeline) return L.lib.zoom;
        return "days";
    }

    // extra keys for the grid (it does arrows / Enter / Space / Ctrl+A / Esc itself)
    function key(k, mods) {
        var ctrl = (mods & Qt.ControlModifier) !== 0, shift = (mods & Qt.ShiftModifier) !== 0;
        var sel = L.lib.selected();
        if (!sel.length && L.grid && L.grid.cursor >= 0 && L.lib.items[L.grid.cursor]) sel = [L.lib.items[L.grid.cursor][0]];
        if (ctrl && k >= Qt.Key_1 && k <= Qt.Key_4 && L.lib.timeline) { L.setZoom(["years", "months", "days", "all"][k - Qt.Key_1]); return true; }
        if (ctrl && k === Qt.Key_F || k === Qt.Key_Slash) { search.input.forceActiveFocus(); return true; }
        if (ctrl && k === Qt.Key_I) { L.lib.pickAndImport(); return true; }
        if (ctrl && k === Qt.Key_B) { L.railOn = !L.railOn; return true; }
        if (ctrl && k === Qt.Key_C) { L.lib.share(sel); return true; }
        if (ctrl && k === Qt.Key_N) { L.askName("new", L.lib.selected()); return true; }
        if (ctrl && k === Qt.Key_R && sel.length === 1) { Quickshell.execDetached(["nyxus-context-menu.sh", "act", "open-folder", sel[0]]); return true; }
        if (k === Qt.Key_F5) { L.lib.scan(); return true; }
        if (k === Qt.Key_Plus || k === Qt.Key_Equal) { L.tileZoom(1); return true; }
        if (k === Qt.Key_Minus) { L.tileZoom(-1); return true; }
        if (k === Qt.Key_Question) { L.win.helpOn = true; return true; }
        if (!sel.length) return false;
        if (k === Qt.Key_Delete || k === Qt.Key_Backspace) {
            if (L.lib.section === "trash") { if (shift) L.askPurge(L.trashIds(sel)); else L.lib.restore(L.trashIds(sel)); }
            else L.askTrash(sel);
            return true;
        }
        if (k === Qt.Key_F && !ctrl && L.lib.section !== "trash") { L.lib.favourite(sel, !L.lib.allFav(sel)); return true; }
        if (k === Qt.Key_Period && L.lib.section !== "trash") { L.lib.favourite(sel, !L.lib.allFav(sel)); return true; }
        if (k === Qt.Key_E && sel.length === 1 && L.lib.section !== "trash") { L.editPath(L.lib.paths(), L.lib.indexOf(sel[0])); return true; }
        if (k === Qt.Key_H && ctrl) { L.lib.hide(sel, L.lib.section !== "hidden"); return true; }
        if (k === Qt.Key_Menu) {
            var i = L.grid ? L.grid.cursor : -1;
            L.menuAt(L.verbsFor(sel, Math.max(0, i)), sel.length === 1 ? sel[0].split("/").pop() : qsTr("%1 selected").arg(sel.length), L.width / 2, L.height / 2);
            return true;
        }
        return false;
    }

    RowLayout {
        anchors.fill: parent
        spacing: Theme.s5

        // ═════════════ the rail ═════════════
        AppRail {
            id: rail
            visible: L.railOn
            Layout.fillHeight: true
            narrow: L.width < 980

            AppNav { cap: qsTr("Library") }
            PhotosNav { lib: L.lib; sec: "all"; icon: "img"; label: qsTr("Library"); n: L.lib.counts.all }
            PhotosNav { lib: L.lib; sec: "fav"; icon: "heart"; label: qsTr("Favourites"); n: L.lib.counts.fav }
            PhotosNav { lib: L.lib; sec: "recent"; icon: "history"; label: qsTr("Recently Added"); n: L.lib.counts.recent }
            PhotosNav { lib: L.lib; sec: "videos"; icon: "video"; label: qsTr("Videos"); n: L.lib.counts.videos; hideEmpty: true }
            PhotosNav { lib: L.lib; sec: "screens"; icon: "screen"; label: qsTr("Screenshots"); n: L.lib.counts.screens; hideEmpty: true }
            PhotosNav { lib: L.lib; sec: "pano"; icon: "swipe"; label: qsTr("Panoramas"); n: L.lib.counts.pano; hideEmpty: true }
            PhotosNav { lib: L.lib; sec: "edited"; icon: "adjust"; label: qsTr("Edited"); n: L.lib.counts.edited; hideEmpty: true }

            AppNav { cap: qsTr("People & Places") }
            PhotosNav { lib: L.lib; sec: "people"; icon: "user"; label: qsTr("People"); n: L.lib.counts.people ? -1 : 0; hideEmpty: true }
            PhotosNav { lib: L.lib; sec: "places"; icon: "globe"; label: qsTr("Places"); n: L.lib.counts.placeNames }

            AppNav { cap: qsTr("Albums") }
            PhotosNav { lib: L.lib; sec: "albums"; icon: "grid"; label: qsTr("All albums"); n: L.lib.counts.albums }
            Repeater {
                model: L.lib.albums
                delegate: PhotosNav {
                    id: an
                    required property var modelData
                    lib: L.lib
                    sec: "album"
                    argKey: "album"
                    argVal: an.modelData.id
                    argName: an.modelData.name
                    icon: "layers"
                    label: an.modelData.name
                    n: an.modelData.n
                    dropOk: true
                    onDroppedPaths: function (ps) { L.lib.addToAlbum(an.modelData.id, an.modelData.name, ps); }
                    onContext: function (x, y) { L.menuAt(L.albumMenu(an.modelData), an.modelData.name, x, y); }
                }
            }
            AppNav { icon: "plus"; label: qsTr("New album…"); onTapped: L.askName("new", L.lib.selected()) }

            AppNav { cap: qsTr("More") }
            PhotosNav { lib: L.lib; sec: "folders"; icon: "folder"; label: qsTr("Folders"); n: -1 }
            PhotosNav { lib: L.lib; sec: "dupes"; icon: "copy"; label: qsTr("Duplicates"); n: L.lib.counts.dupes; hideEmpty: true }
            PhotosNav { lib: L.lib; sec: "hidden"; icon: "eye-off"; label: qsTr("Hidden"); n: L.lib.counts.hidden; hideEmpty: true }
            PhotosNav { lib: L.lib; sec: "trash"; icon: "trash"; label: qsTr("Recently Deleted"); n: L.lib.counts.trash }

            // the library at a glance
            Item { Layout.preferredHeight: Theme.s5 }
            Text {
                Layout.fillWidth: true
                Layout.leftMargin: Theme.s5
                Layout.rightMargin: Theme.s4
                wrapMode: Text.WordWrap
                text: {
                    var c = L.lib.counts;
                    if (!c.ok) return "";
                    var gb = (c.size || 0) / 1073741824;
                    var span = c.first && c.last ? new Date(c.first * 1000).getFullYear() + " – " + new Date(c.last * 1000).getFullYear() : "";
                    return qsTr("%1 photos · %2 videos").arg(c.photos).arg(c.videos) + "\n"
                         + (gb >= 1 ? gb.toFixed(1) + " GB" : Math.round((c.size || 0) / 1048576) + " MB") + (span.length ? "  ·  " + span : "");
                }
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                lineHeight: 1.25
                renderType: Theme.textCrisp
            }
        }

        // ═════════════ the section ═════════════
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.fill: parent
                spacing: Theme.s3

                // ── title row: the section, what is in it; search, import, more ──
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    AppGhost {
                        visible: ["album", "folder", "person", "place"].indexOf(L.lib.section) >= 0
                        icon: "chevl"
                        onTapped: L.lib.open(L.lib.section === "album" ? "albums" : L.lib.section === "folder" ? "folders"
                                             : L.lib.section === "person" ? "people" : "places")
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            text: L.lib.title
                            elide: Text.ElideRight
                            color: Theme.text
                            font.family: Theme.fUiTitle
                            font.pixelSize: Theme.tDisplay
                            font.weight: Font.Bold
                            renderType: Theme.textCrisp
                        }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: L.subtitle
                            color: Theme.textMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            renderType: Theme.textCrisp
                        }
                    }
                    AppField {
                        id: search
                        Layout.preferredWidth: Math.min(300, Math.max(180, L.width * 0.24))
                        hint: qsTr("Search places, dates, people, names")
                        onEdited: searchTimer.restart()
                        onAccepted: { searchTimer.stop(); L.lib.search(search.text); L.focusGrid(); }
                        Keys.onEscapePressed: function (e) { search.text = ""; L.lib.search(""); L.focusGrid(); e.accepted = true; }
                        Keys.onDownPressed: function (e) { L.focusGrid(); e.accepted = true; }
                        Timer { id: searchTimer; interval: 260; onTriggered: L.lib.search(search.text) }
                    }
                    AppGhost {
                        id: importBtn
                        icon: "dl"
                        mark: qsTr("Import")
                        onTapped: { L.lib.findSources(); importMenuT.restart(); }
                        Timer { id: importMenuT; interval: 180; onTriggered: L.menuUnder(importBtn, L.importEntries(), qsTr("Import")) }
                    }
                    AppGhost { id: moreBtn; icon: "more"; onTapped: L.menuUnder(moreBtn, L.moreEntries(), qsTr("Photos")) }
                }

                // ── view row: Years / Months / Days / All, size, Select; section verbs ──
                RowLayout {
                    Layout.fillWidth: true
                    visible: L.lib.gridSection || L.lib.section === "trash" || L.lib.section === "albums"
                    spacing: Theme.s3
                    AppSeg {
                        visible: L.lib.timeline
                        options: [{ value: "years", label: qsTr("Years") }, { value: "months", label: qsTr("Months") },
                                  { value: "days", label: qsTr("Days") }, { value: "all", label: qsTr("All Photos") }]
                        value: L.lib.zoom
                        onSelected: function (v) { L.setZoom(v); }
                    }
                    // the section's own verbs
                    AppGhost { visible: L.lib.section === "album"; icon: "pen"; mark: qsTr("Rename"); onTapped: L.askName("rename", [], { id: L.lib.arg.album, name: L.lib.arg.name }) }
                    AppGhost { visible: L.lib.section === "album"; icon: "trash"; mark: qsTr("Delete album"); onTapped: L.askDelAlbum({ id: L.lib.arg.album, name: L.lib.arg.name }) }
                    AppGhost { visible: L.lib.section === "albums"; icon: "plus"; mark: qsTr("New album"); onTapped: L.askName("new", []) }
                    AppGhost {
                        visible: L.lib.section === "trash" && L.lib.items.length > 0
                        icon: "undo"; mark: qsTr("Put all back")
                        onTapped: L.lib.restore(L.lib.items.map(function (x) { return x[13]; }))
                    }
                    AppGhost {
                        visible: L.lib.section === "trash" && L.lib.items.length > 0
                        icon: "trash"; mark: qsTr("Delete all…")
                        onTapped: L.askPurge(L.lib.items.map(function (x) { return x[13]; }))
                    }
                    Text {
                        visible: L.lib.section === "trash"
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: qsTr("Pictures moved to the Trash. They stay until you delete them here or empty the Trash in Files.")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        renderType: Theme.textCrisp
                    }
                    Item { Layout.fillWidth: true; visible: L.lib.section !== "trash" }
                    AppGhost {
                        visible: L.lib.gridSection && L.lib.items.length > 0
                        icon: "play"
                        mark: qsTr("Slideshow")
                        onTapped: L.slideshow(L.lib.selCount > 1 ? L.lib.selected() : L.lib.paths(), 0)
                    }
                    AppGhost { visible: L.lib.gridSection || L.lib.section === "trash"; icon: "zoom"; mark: "−"; compact: true; onTapped: L.tileZoom(-1) }
                    AppGhost { visible: L.lib.gridSection || L.lib.section === "trash"; icon: "zoom"; mark: "+"; compact: true; onTapped: L.tileZoom(1) }
                    AppGhost {
                        visible: (L.lib.gridSection || L.lib.section === "trash") && L.lib.items.length > 0 && L.gridMode !== "years" && L.gridMode !== "months"
                        icon: "check"
                        mark: L.lib.selecting ? qsTr("Done") : qsTr("Select")
                        on: L.lib.selecting
                        onTapped: { L.lib.selecting = !L.lib.selecting; if (!L.lib.selecting) L.lib.clearSel(); L.focusGrid(); }
                    }
                }

                // ── the section's content ──
                Item {
                    id: stage
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Loader {
                        id: gridLoader
                        anchors.fill: parent
                        active: L.lib.gridSection || L.lib.section === "trash"
                        visible: active
                        sourceComponent: PhotosGrid {
                            lib: L.lib
                            mode: L.gridMode
                            tile: L.lib.tile
                            extraKey: function (k, m) { return L.key(k, m); }
                            onOpenIndex: function (i) { L.openSelection(i); }
                            onContext: function (i, x, y) {
                                var sel = L.lib.selected();
                                L.menuAt(L.verbsFor(sel.length ? sel : [L.lib.items[i][0]], i),
                                         sel.length > 1 ? qsTr("%1 selected").arg(sel.length) : String(L.lib.items[i][0]).split("/").pop(), x, y);
                            }
                            onBackgroundContext: function (x, y) { L.menuAt(L.backgroundEntries(), L.lib.title, x, y); }
                            onMonthPicked: function (ym) { L.lib.zoom = "days"; L.lib.reload(); L.pendingMonth = ym; }
                            onYearPicked: function (y) { L.lib.zoom = "months"; L.lib.reload(); L.pendingYear = y; }
                            onMemoryPicked: function (k) {
                                var m = L.lib.onThisDay[k];
                                if (m) L.openPaths(m.items.map(function (x) { return x[0]; }), 0);
                            }
                            onTileZoom: function (d) { L.tileZoom(d); }
                        }
                    }
                    Loader {
                        anchors.fill: parent
                        active: L.lib.section === "albums" || L.lib.section === "folders" || L.lib.section === "people"
                        visible: active
                        sourceComponent: PhotosCards {
                            lib: L.lib
                            onPicked: function (c) {
                                if (L.lib.section === "albums") L.lib.open("album", { album: c.id, name: c.name });
                                else if (L.lib.section === "folders") L.lib.open("folder", { folder: c.folder, name: c.name });
                                else L.lib.open("person", { person: c.id, name: c.name });
                            }
                            onCreate: L.askName("new", [])
                            onContext: function (c, x, y) {
                                if (L.lib.section === "albums") L.menuAt(L.albumMenu(c), c.name, x, y);
                                else if (L.lib.section === "folders")
                                    L.menuAt([{ label: qsTr("Open"), icon: "folder", action: function () { L.lib.open("folder", { folder: c.folder, name: c.name }); } },
                                              { label: qsTr("Show in Files"), icon: "folder", cmd: ["nyxus-context-menu.sh", "act", "open-folder", c.folder] },
                                              { label: qsTr("Copy path"), icon: "code", cmd: ["nyxus-context-menu.sh", "act", "copy-path", c.folder] }], c.name, x, y);
                                else L.menuAt([{ label: qsTr("Show their pictures"), icon: "user", action: function () { L.lib.open("person", { person: c.id, name: c.name }); } }], c.name, x, y);
                            }
                            onDroppedOn: function (c, paths) { if (L.lib.section === "albums") L.lib.addToAlbum(c.id, c.name, paths); }
                        }
                    }
                    Loader {
                        anchors.fill: parent
                        active: L.lib.section === "places"
                        visible: active
                        sourceComponent: PhotosMap {
                            lib: L.lib
                            onPicked: function (pl) { L.lib.open("place", { place: pl.place, country: pl.country }); }
                            onCountryPicked: function (c) { L.lib.open("place", { country: c }); }
                        }
                    }

                    // empty / loading / searched-for-nothing
                    SetEmpty {
                        visible: L.lib.loaded && !L.lib.loading && (L.lib.gridSection || L.lib.section === "trash") && L.lib.items.length === 0
                        anchors.centerIn: parent
                        width: Math.min(440, parent.width - 48)
                        icon: L.lib.query.length ? "search" : (L.lib.section === "trash" ? "trash" : L.lib.section === "fav" ? "heart" : "img")
                        title: L.emptyTitle
                        text: L.emptyText
                        SetButton {
                            visible: L.lib.section === "all" && !L.lib.query.length
                            text: qsTr("Import pictures"); primary: true; icon: "dl"
                            onClicked: L.lib.pickAndImport()
                        }
                        SetButton {
                            visible: L.lib.query.length > 0
                            text: qsTr("Clear the search"); icon: "x"
                            onClicked: { search.text = ""; L.lib.search(""); }
                        }
                    }

                    // files dropped from Files / a browser: imported into the library (copied, never moved)
                    DropArea {
                        anchors.fill: parent
                        keys: ["text/uri-list"]
                        enabled: L.lib.section !== "trash"
                        onEntered: function (d) { dropHint.visible = !L.ownDrag; }
                        onExited: dropHint.visible = false
                        onDropped: function (drop) {
                            dropHint.visible = false;
                            if (L.ownDrag) return;
                            var urls = drop.urls || [];
                            for (var i = 0; i < urls.length; i++) {
                                var u = String(urls[i]);
                                if (u.indexOf("file://") === 0) L.lib.importFrom(decodeURIComponent(u.substring(7)));
                            }
                            drop.accept(Qt.CopyAction);
                        }
                    }
                    SmoothRect {
                        id: dropHint
                        visible: false
                        anchors.fill: parent
                        radius: Theme.r3
                        color: Theme.soften(Theme.accent, 0.08)
                        border.width: 2
                        border.color: Theme.soften(Theme.accent, 0.7)
                        Text {
                            anchors.centerIn: parent
                            text: qsTr("Drop to import into the library")
                            color: Theme.text
                            font.family: Theme.fUiTitle
                            font.pixelSize: Theme.tHead
                            font.weight: Font.DemiBold
                            renderType: Theme.textCrisp
                        }
                    }
                }
            }

            // ── the selection capsule ──
            PhotosGlass {
                id: selBar
                visible: L.lib.selCount > 0 && (L.lib.gridSection || L.lib.section === "trash")
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.s4
                height: 48
                width: selRow.implicitWidth + 2 * Theme.s4
                RowLayout {
                    id: selRow
                    anchors.centerIn: parent
                    spacing: Theme.s2
                    Text {
                        Layout.leftMargin: Theme.s3
                        Layout.rightMargin: Theme.s3
                        text: L.lib.selCount === 1 ? qsTr("1 selected") : qsTr("%1 selected").arg(L.lib.selCount)
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        font.weight: Font.DemiBold
                        renderType: Theme.textCrisp
                    }
                    // Recently Deleted
                    AppGhost { visible: L.lib.section === "trash"; icon: "undo"; mark: qsTr("Put back"); onTapped: L.lib.restore(L.trashIds(L.lib.selected())) }
                    AppGhost { visible: L.lib.section === "trash"; icon: "trash"; mark: qsTr("Delete…"); onTapped: L.askPurge(L.trashIds(L.lib.selected())) }
                    // everything else
                    PhotosBtn { visible: L.lib.section !== "trash"; icon: "heart"; on: L.lib.allFav(L.lib.selected()); tip: qsTr("Favourite (F)"); onTapped: { var s = L.lib.selected(); L.lib.favourite(s, !L.lib.allFav(s)); } }
                    PhotosBtn { id: albBtn; visible: L.lib.section !== "trash"; icon: "layers"; tip: qsTr("Add to album"); onTapped: L.menuUnder(albBtn, L.albumEntries(L.lib.selected()), qsTr("Add to album")) }
                    PhotosBtn { visible: L.lib.section !== "trash"; icon: "copy"; tip: qsTr("Copy (Ctrl+C)"); onTapped: L.lib.share(L.lib.selected()) }
                    PhotosBtn { visible: L.lib.section !== "trash"; icon: "play"; tip: qsTr("Slideshow"); onTapped: L.slideshow(L.lib.selected(), 0) }
                    PhotosBtn { visible: L.lib.section !== "trash" && L.lib.selCount === 2; icon: "compare"; tip: qsTr("Compare the two"); onTapped: L.comparePair(L.lib.selected()) }
                    PhotosBtn { id: expBtn; visible: L.lib.section !== "trash"; icon: "dl"; tip: qsTr("Export"); onTapped: L.menuUnder(expBtn, L.exportEntries(L.lib.selected()), qsTr("Export")) }
                    PhotosBtn { visible: L.lib.section === "album"; icon: "minus"; tip: qsTr("Remove from album"); onTapped: L.lib.removeFromAlbum(L.lib.selected()) }
                    PhotosBtn { visible: L.lib.section !== "trash"; icon: "eye-off"; tip: L.lib.section === "hidden" ? qsTr("Unhide") : qsTr("Hide"); onTapped: L.lib.hide(L.lib.selected(), L.lib.section !== "hidden") }
                    PhotosBtn { visible: L.lib.section !== "trash"; icon: "trash"; tip: qsTr("Move to Recently Deleted (Del)"); onTapped: L.askTrash(L.lib.selected()) }
                    AppDiv {}
                    PhotosBtn { icon: "x"; tip: qsTr("Clear the selection (Esc)"); onTapped: { L.lib.clearSel(); L.lib.selecting = false; } }
                }
            }

            // ── work in progress: a scan, an import ──
            PhotosGlass {
                visible: L.lib.scanning && L.lib.scanTotal > 40 || L.lib.importing
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Theme.s4
                anchors.bottomMargin: selBar.visible ? 48 + Theme.s6 : Theme.s4
                width: 280
                height: 54
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.s4
                    spacing: Theme.s2
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideMiddle
                        text: L.lib.importing ? qsTr("Importing %1 of %2 · %3").arg(L.lib.importDone).arg(L.lib.importTotal).arg(L.lib.importName)
                                              : qsTr("Reading the library · %1 of %2").arg(L.lib.scanDone).arg(L.lib.scanTotal)
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        renderType: Theme.textCrisp
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        height: 4; radius: 2
                        color: Theme.soften(Theme.text, 0.1)
                        Rectangle {
                            height: parent.height; radius: 2
                            width: parent.width * (L.lib.importing ? (L.lib.importTotal ? L.lib.importDone / L.lib.importTotal : 0)
                                                                   : (L.lib.scanTotal ? L.lib.scanDone / L.lib.scanTotal : 0))
                            color: Theme.accent
                        }
                    }
                }
            }
        }
    }

    // a drag that started in our own grid is not an import
    readonly property bool ownDrag: L.grid ? L.grid.dragging : false

    property string pendingMonth: ""
    property string pendingYear: ""
    Connections {
        target: L.lib
        function onItemsChanged() {
            if (L.pendingMonth.length && L.grid) { var m = L.pendingMonth; L.pendingMonth = ""; Qt.callLater(function () { L.grid.rebuild(); L.grid.scrollToMonth(m); }); }
        }
        function onMonthsChanged() {
            if (L.pendingYear.length && L.grid) { var y = L.pendingYear; L.pendingYear = ""; Qt.callLater(function () { L.grid.rebuild(); L.grid.scrollToYear(y); }); }
        }
    }

    readonly property string subtitle: {
        var n = L.lib.items.length, c = L.lib.counts;
        if (L.lib.section === "albums") return L.lib.albums.length === 1 ? qsTr("1 album") : qsTr("%1 albums").arg(L.lib.albums.length);
        if (L.lib.section === "folders") return L.lib.folders.length === 1 ? qsTr("1 folder") : qsTr("%1 folders").arg(L.lib.folders.length);
        if (L.lib.section === "people") return L.lib.peopleAvailable ? qsTr("%1 people from your phone's Photos").arg(L.lib.people.length) : qsTr("No face data on this computer");
        if (L.lib.section === "places") return qsTr("%1 places · %2 located pictures").arg(L.lib.places.length).arg(c.places || 0);
        if (L.lib.section === "place" && L.lib.arg.place) return L.lib.arg.country ? L.lib.arg.country + "  ·  " + L.countLine(n) : L.countLine(n);
        if (!L.lib.loaded) return qsTr("Looking…");
        if (L.lib.query.length) return qsTr("%1 for “%2”").arg(L.countLine(n)).arg(L.lib.query);
        if (L.lib.section === "trash") return L.countLine(n);
        if (n && L.lib.items[n - 1][1] && L.lib.items[0][1]) {
            var a = new Date(Math.min(L.lib.items[0][1], L.lib.items[n - 1][1]) * 1000), b = new Date(Math.max(L.lib.items[0][1], L.lib.items[n - 1][1]) * 1000);
            var mn = [qsTr("Jan"), qsTr("Feb"), qsTr("Mar"), qsTr("Apr"), qsTr("May"), qsTr("Jun"), qsTr("Jul"), qsTr("Aug"), qsTr("Sep"), qsTr("Oct"), qsTr("Nov"), qsTr("Dec")];
            var span = (a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth()) ? mn[b.getMonth()] + " " + b.getFullYear()
                     : mn[a.getMonth()] + " " + a.getFullYear() + " – " + mn[b.getMonth()] + " " + b.getFullYear();
            return L.countLine(n) + "  ·  " + span;
        }
        return L.countLine(n);
    }
    function countLine(n) {
        var v = 0;
        for (var i = 0; i < L.lib.items.length; i++) if (L.lib.items[i][4] === "video") v++;
        var p = n - v, a = [];
        if (p || !v) a.push(p === 1 ? qsTr("1 photo") : qsTr("%1 photos").arg(p));
        if (v) a.push(v === 1 ? qsTr("1 video") : qsTr("%1 videos").arg(v));
        return a.join(", ");
    }
    readonly property string emptyTitle: L.lib.query.length ? qsTr("Nothing matches “%1”").arg(L.lib.query)
        : ({ all: qsTr("No pictures yet"), fav: qsTr("No favourites yet"), recent: qsTr("Nothing added lately"), videos: qsTr("No videos"),
             trash: qsTr("Recently Deleted is empty"), album: qsTr("This album is empty"), hidden: qsTr("Nothing is hidden"),
             dupes: qsTr("No duplicates"), screens: qsTr("No screenshots"), edited: qsTr("No edited pictures") })[L.lib.section] || qsTr("Nothing here")
    readonly property string emptyText: L.lib.query.length
        ? qsTr("Try a town (Lisbon), a country, a month (november), a year (2025), a weekday, a person's name, a file name, or a kind: video, favourite, panorama, screenshot.")
        : ({ all: qsTr("Pictures in %1 show up here by the day they were taken. Import from a folder, a camera or a phone, or drop pictures on this window.").arg((L.lib.counts.roots || ["~/Pictures"])[0].replace(L.lib.home, "~")),
             fav: qsTr("Press F (or the heart) on any picture to keep it here."),
             album: qsTr("Drag pictures onto the album in the sidebar, or choose Add to album on any picture."),
             trash: qsTr("Pictures you delete wait here so you can put them back.") })[L.lib.section] || ""

    AppSheet {
        id: nameSheet
        title: L.nameMode === "rename" ? qsTr("Rename the album") : (L.namePaths.length ? qsTr("New album with %1").arg(L.namePaths.length === 1 ? qsTr("1 picture") : qsTr("%1 pictures").arg(L.namePaths.length)) : qsTr("New album"))
        password: true
        passwordLabel: qsTr("Album name")
        primaryText: L.nameMode === "rename" ? qsTr("Rename") : qsTr("Make album")
        onPrimary: {
            var nm = String(nameSheet.value).trim();
            nameSheet.shown = false;
            if (!nm.length) return;
            if (L.nameMode === "rename" && L.nameAlbum) L.lib.renameAlbum(L.nameAlbum.id, nm);
            else L.lib.newAlbum(nm, L.namePaths, function (j) { if (L.namePaths.length) L.lib.clearSel(); });
        }
        onCancelled: nameSheet.shown = false
        onClosed: L.focusGrid()
    }
    AppSheet {
        id: trashSheet
        title: L.trashAsk.length === 1 ? qsTr("Move this to Recently Deleted?") : qsTr("Move %1 items to Recently Deleted?").arg(L.trashAsk.length)
        body: qsTr("They go to the Trash. You can put them back from Recently Deleted.")
        primaryText: qsTr("Move")
        onPrimary: { trashSheet.shown = false; L.lib.trashPaths(L.trashAsk); }
        onCancelled: trashSheet.shown = false
        onClosed: L.focusGrid()
    }
    AppSheet {
        id: purgeSheet
        title: L.purgeAsk.length === 1 ? qsTr("Delete this for good?") : qsTr("Delete %1 items for good?").arg(L.purgeAsk.length)
        body: qsTr("This cannot be undone. The files are removed from the Trash and from this computer.")
        primaryText: qsTr("Delete permanently")
        primaryDanger: true
        onPrimary: { purgeSheet.shown = false; L.lib.purge(L.purgeAsk); }
        onCancelled: purgeSheet.shown = false
        onClosed: L.focusGrid()
    }
    AppSheet {
        id: delAlbumSheet
        title: L.delAlbum ? qsTr("Delete the album “%1”?").arg(L.delAlbum.name) : ""
        body: qsTr("Only the album goes. Its pictures stay in your library.")
        primaryText: qsTr("Delete album")
        primaryDanger: true
        onPrimary: { delAlbumSheet.shown = false; if (L.delAlbum) L.lib.deleteAlbum(L.delAlbum.id, L.delAlbum.name); }
        onCancelled: delAlbumSheet.shown = false
        onClosed: L.focusGrid()
    }
}
