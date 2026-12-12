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
    id: lv

    required property var lib
    required property var win                 // the Photos window (menus are placed against it)
    signal openPaths(var paths, int index)
    signal slideshow(var paths, int index)
    signal comparePair(var paths)
    signal editPath(var paths, int index)

    readonly property var grid: gridLoader.item
    function focusGrid() { if (lv.grid) lv.grid.forceActiveFocus(); else lv.forceActiveFocus(); }
    function say(t) { lv.lib.notice(t); }

    // ── menus ──
    function menuAt(entries, title, x, y) { Menu.openAtPointer(entries, null, title, lv.win.x + x, lv.win.y + y); }
    function menuUnder(item, entries, title) {
        var p = item.mapToItem(null, 0, item.height + 4);
        lv.menuAt(entries, title, p.x, p.y);
    }
    function albumEntries(paths) {
        var rows = [{ label: qsTr("New album…"), icon: "plus", action: function () { lv.askName("new", paths); } }];
        if (lv.lib.albums.length) rows.push({ separator: true });
        for (var i = 0; i < lv.lib.albums.length; i++) {
            var a = lv.lib.albums[i];
            rows.push({ label: a.name, icon: "layers", hint: String(a.n),
                        action: (function (id, nm) { return function () { lv.lib.addToAlbum(id, nm, paths); }; })(a.id, a.name) });
        }
        return rows;
    }
    function exportEntries(paths) {
        return [{ label: qsTr("Originals…"), icon: "dl", action: function () { lv.lib.exportTo(paths, "original", 0); } },
                { label: qsTr("JPEG, full size…"), icon: "img", action: function () { lv.lib.exportTo(paths, "jpeg", 0); } },
                { label: qsTr("JPEG, 2048 px…"), icon: "img", action: function () { lv.lib.exportTo(paths, "jpeg", 2048); } },
                { label: qsTr("JPEG, 1080 px (for sharing)…"), icon: "img", action: function () { lv.lib.exportTo(paths, "jpeg", 1080); } }];
    }
    function shareEntries(paths) {
        var one = paths.length === 1, p = paths[0], rows = [];
        rows.push({ label: one ? qsTr("Copy") : qsTr("Copy %1 files").arg(paths.length), icon: "copy", hint: "Ctrl+C", action: function () { lv.lib.share(paths); } });
        if (one) rows.push({ label: qsTr("Open with…"), icon: "apps", cmd: ["nyxus-context-menu.sh", "act", "open-with", p] });
        if (one) rows.push({ label: qsTr("Show in Files"), icon: "folder", hint: "Ctrl+R", cmd: ["nyxus-context-menu.sh", "act", "open-folder", p] });
        rows.push({ separator: true });
        var ph = lv.lib.phones || [];
        for (var i = 0; i < ph.length; i++)
            rows.push({ label: qsTr("Send to %1").arg(ph[i].name), icon: "phone",
                        action: (function (d) { return function () { lv.lib.sendToPhone(d.id, d.name, paths); }; })(ph[i]) });
        if (!ph.length && !SettingsStore.boolValue("phone_link_enabled", false))
            rows.push({ label: qsTr("Turn on Phone link"), icon: "phone", action: function () { Bus.openSettings("phone"); } });
        else if (!ph.length)
            rows.push({ label: lv.lib.phonesOffline ? qsTr("Phone out of reach: try again") : qsTr("Pair a phone in Settings"),
                        icon: "phone", action: function () { lv.lib.loadPhones(); lv.lib.notice(qsTr("Looking for your phone…")); } });
        return rows;
    }
    function verbsFor(paths, index) {
        lv.lib.loadPhones();
        var one = paths.length === 1, p = paths[0], rows = [];
        var it = lv.lib.itemOf(p), video = it && it[4] === "video";
        if (lv.lib.section === "trash") {
            var ids = lv.trashIds(paths);
            rows.push({ label: one ? qsTr("Put back") : qsTr("Put back %1").arg(paths.length), icon: "undo", action: function () { lv.lib.restore(ids); } });
            rows.push({ separator: true });
            rows.push({ label: one ? qsTr("Delete permanently…") : qsTr("Delete %1 permanently…").arg(paths.length), icon: "trash", danger: true,
                        why: "asks-itself", action: function () { lv.askPurge(ids); } });
            return rows;
        }
        rows.push({ label: one ? qsTr("Open") : qsTr("Open %1").arg(paths.length), icon: "img", hint: "Enter",
                    action: function () { lv.openSelection(index); } });
        if (one && !video) rows.push({ label: qsTr("Edit"), icon: "pen", hint: "E", action: function () { lv.editPath(lv.lib.paths(), index); } });
        if (paths.length === 2) rows.push({ label: qsTr("Compare the two"), icon: "compare", action: function () { lv.comparePair(paths); } });
        rows.push({ label: qsTr("Slideshow"), icon: "play", action: function () { lv.slideshow(paths.length > 1 ? paths : lv.lib.paths(), paths.length > 1 ? 0 : index); } });
        rows.push({ separator: true });
        var fav = lv.lib.allFav(paths);
        rows.push({ label: fav ? qsTr("Remove from Favourites") : qsTr("Add to Favourites"), icon: "heart", hint: "F",
                    action: function () { lv.lib.favourite(paths, !fav); } });
        rows.push({ label: qsTr("Add to album"), icon: "layers", items: lv.albumEntries(paths) });
        if (lv.lib.section === "album") {
            if (one) rows.push({ label: qsTr("Make album cover"), icon: "img", action: function () { lv.lib.setAlbumCover(lv.lib.arg.album, paths[0]); } });
            rows.push({ label: qsTr("Remove from this album"), icon: "minus", action: function () { lv.lib.removeFromAlbum(paths); } });
        }
        rows.push({ separator: true });
        rows.push({ label: qsTr("Share"), icon: "share", items: lv.shareEntries(paths) });
        rows.push({ label: one ? (video ? qsTr("Copy") : qsTr("Copy picture")) : qsTr("Copy %1 files").arg(paths.length), icon: "copy", hint: "Ctrl+C",
                    action: function () { lv.lib.share(paths); } });
        if (one) rows.push({ label: qsTr("Copy path"), icon: "code", cmd: ["nyxus-context-menu.sh", "act", "copy-path", p] });
        rows.push({ label: qsTr("Export"), icon: "dl", items: lv.exportEntries(paths) });
        var stills = paths.filter(function (x) { var t = lv.lib.itemOf(x); return !(t && t[4] === "video"); });
        if (stills.length) rows.push({ label: stills.length === 1 ? qsTr("Print…") : qsTr("Print %1 pictures…").arg(stills.length), icon: "printer", hint: "Ctrl+P",
                                       action: function () { lv.win.printPaths(stills); } });
        if (one && !video) rows.push({ label: qsTr("Set as wallpaper"), icon: "screen", action: function () { lv.lib.wallpaper(p); } });
        if (one) rows.push({ label: qsTr("Show in Files"), icon: "folder", hint: "Ctrl+R", cmd: ["nyxus-context-menu.sh", "act", "open-folder", p] });
        rows.push({ separator: true });
        rows.push({ label: lv.lib.section === "hidden" ? qsTr("Unhide") : qsTr("Hide"), icon: "eye-off",
                    action: function () { lv.lib.hide(paths, lv.lib.section !== "hidden"); } });
        rows.push({ label: one ? qsTr("Move to Recently Deleted") : qsTr("Move %1 to Recently Deleted").arg(paths.length), icon: "trash", hint: "Del", danger: true,
                    why: "asks-itself", action: function () { lv.askTrash(paths); } });
        return rows;
    }
    function openSelection(index) {
        var sel = lv.lib.selected();
        if (sel.length > 1) { lv.openPaths(sel, Math.max(0, sel.indexOf(lv.lib.items[index] ? lv.lib.items[index][0] : ""))); return; }
        lv.openPaths(lv.lib.paths(), index);
    }
    function trashIds(paths) {
        var ids = [];
        for (var i = 0; i < paths.length; i++) { var it = lv.lib.itemOf(paths[i]); if (it && it[17]) ids.push(it[17]); }
        return ids;
    }
    function backgroundEntries() {
        var rows = [];
        if (lv.lib.items.length) rows.push({ label: qsTr("Select all"), icon: "check", hint: "Ctrl+A", action: function () { lv.lib.selectAll(); } });
        rows.push({ label: qsTr("Import…"), icon: "dl", hint: "Ctrl+I", action: function () { lv.lib.pickAndImport(); } });
        rows.push({ label: qsTr("New album…"), icon: "plus", action: function () { lv.askName("new", []); } });
        if (lv.lib.timeline) {
            rows.push({ separator: true });
            var z = [["years", qsTr("Years")], ["months", qsTr("Months")], ["days", qsTr("Days")], ["all", qsTr("All Photos")]];
            for (var i = 0; i < z.length; i++)
                rows.push({ label: z[i][1], icon: "grid", check: lv.lib.zoom === z[i][0], hint: "Ctrl+" + (i + 1),
                            action: (function (v) { return function () { lv.setZoom(v); }; })(z[i][0]) });
        }
        rows.push({ separator: true });
        rows.push({ label: qsTr("Bigger thumbnails"), icon: "zoom", hint: "+", action: function () { lv.tileZoom(1); } });
        rows.push({ label: qsTr("Smaller thumbnails"), icon: "zoom", hint: "−", action: function () { lv.tileZoom(-1); } });
        rows.push({ label: qsTr("Rescan library"), icon: "refresh", hint: "F5", action: function () { lv.lib.scan(); } });
        return rows;
    }
    function moreEntries() {
        var rows = [];
        if (lv.lib.section === "people") {
            rows.push({ label: lv.lib.showHiddenPeople ? qsTr("Back to People") : qsTr("Hidden people"), icon: lv.lib.showHiddenPeople ? "user" : "eye-off",
                        action: function () { lv.lib.showHiddenPeople = !lv.lib.showHiddenPeople; lv.lib.loadPeople(); } });
            rows.push({ separator: true });
        }
        if (lv.lib.items.length && lv.lib.gridSection) rows.push({ label: qsTr("Slideshow"), icon: "play", action: function () { lv.slideshow(lv.lib.paths(), 0); } });
        rows.push({ label: qsTr("Rescan library"), icon: "refresh", hint: "F5", action: function () { lv.lib.scan(); } });
        rows.push({ label: qsTr("Library folders"), icon: "folder", items: lv.rootEntries() });
        rows.push({ label: lv.railOn ? qsTr("Hide the sidebar") : qsTr("Show the sidebar"), icon: "menu", hint: "Ctrl+B", action: function () { lv.railOn = !lv.railOn; } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Keyboard shortcuts"), icon: "kb", hint: "?", action: function () { lv.win.helpOn = true; } });
        return rows;
    }
    function rootEntries() {
        var rows = [], roots = (lv.lib.counts.roots || []);
        for (var i = 0; i < roots.length; i++)
            rows.push({ label: roots[i].replace(lv.lib.home, "~"), icon: "folder",
                        items: [{ label: qsTr("Show in Files"), icon: "folder", cmd: ["nyxus-context-menu.sh", "act", "open-folder", roots[i]] },
                                { label: qsTr("Stop showing this folder"), icon: "minus",
                                  action: (function (r) { return function () { lv.lib.removeRoot(r); }; })(roots[i]) }] });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Add a folder…"), icon: "plus", action: function () { lv.lib.addRoot(); } });
        return rows;
    }
    function importEntries() {
        var rows = [{ label: qsTr("From a folder…"), icon: "folder", action: function () { lv.lib.pickAndImport(); } }];
        for (var i = 0; i < lv.lib.sources.length; i++) {
            var s = lv.lib.sources[i];
            rows.push({ label: qsTr("From %1").arg(s.name), icon: "phone", action: (function (p) { return function () { lv.lib.importFrom(p); }; })(s.path) });
        }
        if (!lv.lib.sources.length) rows.push({ label: qsTr("No camera or phone connected"), icon: "phone", hint: "", action: function () { lv.lib.findSources(); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Rescan library"), icon: "refresh", action: function () { lv.lib.scan(); } });
        return rows;
    }
    function personMenu(c) {
        var rows = [{ label: qsTr("Show their pictures"), icon: "user", action: function () { lv.lib.open("person", { person: c.id, name: c.name }); } },
                    { label: qsTr("Rename…"), icon: "pen", action: function () { lv.askName("person", [], c); } }];
        if (c.hidden) rows.push({ label: qsTr("Show in People again"), icon: "eye", action: function () { lv.lib.personPref(c.id, "unhide", undefined, qsTr("“%1” is back in People.").arg(c.name)); } });
        else rows.push({ label: qsTr("Hide from People"), icon: "eye-off", action: function () { lv.lib.personPref(c.id, "hide", undefined, qsTr("“%1” is hidden. Hidden people are under More ▸ Hidden people.").arg(c.name)); } });
        var merged = c.merged || [];
        if (merged.length) {
            rows.push({ separator: true });
            for (var m = 0; m < merged.length; m++)
                rows.push({ label: qsTr("Separate %1").arg(merged[m].name), icon: "user",
                            action: (function (o) { return function () { lv.lib.personPref(o.id, "unmerge", undefined, qsTr("“%1” is a person of their own again.").arg(o.name)); if (lv.lib.section === "person") lv.lib.reload(); }; })(merged[m]) });
        }
        var others = lv.lib.people.filter(function (o) { return o.id !== c.id; }).slice(0, 8);
        if (others.length && !c.hidden) {
            rows.push({ separator: true });
            for (var i = 0; i < others.length; i++)
                rows.push({ label: qsTr("Merge into %1").arg(others[i].name), icon: "user",
                            action: (function (o) { return function () { lv.lib.personPref(c.id, "merge", o.id, qsTr("“%1” merged into “%2”. Their pictures are together now.").arg(c.name).arg(o.name)); }; })(others[i]) });
        }
        return rows;
    }
    function albumMenu(a) {
        return [{ label: qsTr("Open"), icon: "layers", action: function () { lv.lib.open("album", { album: a.id, name: a.name }); } },
                { label: qsTr("Slideshow"), icon: "play", action: function () { if (a.n) { lv.lib.call(["list", JSON.stringify({ section: "album", album: a.id })], function (j) { if (j && j.items) lv.slideshow(j.items.map(function (x) { return x[0]; }), 0); }); } } },
                { label: qsTr("Rename…"), icon: "pen", action: function () { lv.askName("rename", [], a); } },
                { separator: true },
                { label: qsTr("Delete album…"), icon: "trash", danger: true, why: "asks-itself", action: function () { lv.askDelAlbum(a); } }];
    }

    // ── sheets ──
    property string nameMode: ""          // new | rename
    property var namePaths: []
    property var nameAlbum: null
    function askName(mode, paths, album) {
        lv.nameMode = mode; lv.namePaths = paths || []; lv.nameAlbum = album || null;
        nameSheet.shown = true;
        Qt.callLater(function () {
            nameSheet.passwordBox.inputItem.echoMode = TextInput.Normal;
            nameSheet.passwordBox.text = (mode === "rename" || mode === "person") && album ? album.name : "";
            nameSheet.passwordBox.inputItem.selectAll();
        });
    }
    property var trashAsk: []
    function askTrash(paths) { if (paths.length) { lv.trashAsk = paths; trashSheet.shown = true; } }
    property var purgeAsk: []
    function askPurge(ids) { if (ids.length) { lv.purgeAsk = ids; purgeSheet.shown = true; } }
    property var delAlbum: null
    function askDelAlbum(a) { lv.delAlbum = a; delAlbumSheet.shown = true; }

    // ── view state ──
    property bool railOn: true
    function setZoom(z) { lv.lib.zoom = z; lv.lib.reload(); }
    function tileZoom(d) {
        var steps = [96, 120, 150, 190, 240, 300];
        var i = 0;
        while (i < steps.length - 1 && steps[i] < lv.lib.tile) i++;
        lv.lib.tile = steps[Math.max(0, Math.min(steps.length - 1, i + d))];
    }
    readonly property string gridMode: {
        if (lv.lib.section === "trash" || lv.lib.section === "album" || lv.lib.section === "dupes") return "plain";
        if (lv.lib.timeline) return lv.lib.zoom;
        return "days";
    }

    // extra keys for the grid (it does arrows / Enter / Space / Ctrl+A / Esc itself)
    function key(k, mods) {
        var ctrl = (mods & Qt.ControlModifier) !== 0, shift = (mods & Qt.ShiftModifier) !== 0;
        var sel = lv.lib.selected();
        if (!sel.length && lv.grid && lv.grid.cursor >= 0 && lv.grid.items[lv.grid.cursor]) sel = [lv.grid.items[lv.grid.cursor][0]];
        if (ctrl && k >= Qt.Key_1 && k <= Qt.Key_4 && lv.lib.timeline) { lv.setZoom(["years", "months", "days", "all"][k - Qt.Key_1]); return true; }
        if (ctrl && k === Qt.Key_F || k === Qt.Key_Slash) { search.input.forceActiveFocus(); return true; }
        if (ctrl && k === Qt.Key_I) { lv.lib.pickAndImport(); return true; }
        if (ctrl && k === Qt.Key_B) { lv.railOn = !lv.railOn; return true; }
        if (ctrl && k === Qt.Key_C) { lv.lib.share(sel); return true; }
        if (ctrl && k === Qt.Key_N) { lv.askName("new", lv.lib.selected()); return true; }
        if (ctrl && k === Qt.Key_R && sel.length === 1) { Quickshell.execDetached(["nyxus-context-menu.sh", "act", "open-folder", sel[0]]); return true; }
        if (k === Qt.Key_F5) { lv.lib.scan(); return true; }
        if (k === Qt.Key_Plus || k === Qt.Key_Equal) { lv.tileZoom(1); return true; }
        if (k === Qt.Key_Minus) { lv.tileZoom(-1); return true; }
        if (k === Qt.Key_Question) { lv.win.helpOn = true; return true; }
        if (!sel.length) return false;
        if (k === Qt.Key_Delete || k === Qt.Key_Backspace) {
            if (lv.lib.section === "trash") { if (shift) lv.askPurge(lv.trashIds(sel)); else lv.lib.restore(lv.trashIds(sel)); }
            else lv.askTrash(sel);
            return true;
        }
        if (k === Qt.Key_F && !ctrl && lv.lib.section !== "trash") { lv.lib.favourite(sel, !lv.lib.allFav(sel)); return true; }
        if (k === Qt.Key_Period && lv.lib.section !== "trash") { lv.lib.favourite(sel, !lv.lib.allFav(sel)); return true; }
        if (k === Qt.Key_E && sel.length === 1 && lv.lib.section !== "trash") { lv.editPath(lv.lib.paths(), lv.lib.indexOf(sel[0])); return true; }
        if (k === Qt.Key_H && ctrl) { lv.lib.hide(sel, lv.lib.section !== "hidden"); return true; }
        if (k === Qt.Key_Menu) {
            var i = lv.grid ? lv.grid.cursor : -1;
            lv.menuAt(lv.verbsFor(sel, Math.max(0, i)), sel.length === 1 ? sel[0].split("/").pop() : qsTr("%1 selected").arg(sel.length), lv.width / 2, lv.height / 2);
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
            visible: lv.railOn
            Layout.fillHeight: true
            narrow: lv.width < 980

            AppNav { cap: qsTr("Library") }
            PhotosNav { lib: lv.lib; sec: "all"; icon: "img"; label: qsTr("Library"); n: lv.lib.counts.all }
            PhotosNav { lib: lv.lib; sec: "fav"; icon: "heart"; label: qsTr("Favourites"); n: lv.lib.counts.fav }
            PhotosNav { lib: lv.lib; sec: "recent"; icon: "history"; label: qsTr("Recently Added"); n: lv.lib.counts.recent }
            PhotosNav { lib: lv.lib; sec: "videos"; icon: "video"; label: qsTr("Videos"); n: lv.lib.counts.videos; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "screens"; icon: "screen"; label: qsTr("Screenshots"); n: lv.lib.counts.screens; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "pano"; icon: "swipe"; label: qsTr("Panoramas"); n: lv.lib.counts.pano; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "edited"; icon: "adjust"; label: qsTr("Edited"); n: lv.lib.counts.edited; hideEmpty: true }

            AppNav { cap: qsTr("People & Places") }
            PhotosNav { lib: lv.lib; sec: "people"; icon: "user"; label: qsTr("People"); n: lv.lib.counts.people ? -1 : 0; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "places"; icon: "globe"; label: qsTr("Places"); n: lv.lib.counts.placeNames }

            AppNav { cap: qsTr("Albums") }
            PhotosNav { lib: lv.lib; sec: "albums"; icon: "grid"; label: qsTr("All albums"); n: lv.lib.counts.albums }
            Repeater {
                model: lv.lib.albums
                delegate: PhotosNav {
                    id: an
                    required property var modelData
                    lib: lv.lib
                    sec: "album"
                    argKey: "album"
                    argVal: an.modelData.id
                    argName: an.modelData.name
                    icon: "layers"
                    label: an.modelData.name
                    n: an.modelData.n
                    dropOk: true
                    onDroppedPaths: function (ps) { lv.lib.addToAlbum(an.modelData.id, an.modelData.name, ps); }
                    onContext: function (x, y) { lv.menuAt(lv.albumMenu(an.modelData), an.modelData.name, x, y); }
                }
            }
            AppNav { icon: "plus"; label: qsTr("New album…"); onTapped: lv.askName("new", lv.lib.selected()) }

            AppNav { cap: qsTr("More") }
            PhotosNav { lib: lv.lib; sec: "folders"; icon: "folder"; label: qsTr("Folders"); n: -1 }
            PhotosNav { lib: lv.lib; sec: "dupes"; icon: "copy"; label: qsTr("Duplicates"); n: lv.lib.counts.dupes; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "hidden"; icon: "eye-off"; label: qsTr("Hidden"); n: lv.lib.counts.hidden; hideEmpty: true }
            PhotosNav { lib: lv.lib; sec: "trash"; icon: "trash"; label: qsTr("Recently Deleted"); n: lv.lib.counts.trash }

            // the library at a glance
            Item { Layout.preferredHeight: Theme.s5 }
            Text {
                Layout.fillWidth: true
                Layout.leftMargin: Theme.s5
                Layout.rightMargin: Theme.s4
                wrapMode: Text.WordWrap
                text: {
                    var c = lv.lib.counts;
                    if (!c.ok) return "";
                    var gb = (c.size || 0) / 1073741824;
                    var span = c.first && c.last ? new Date(c.first * 1000).getFullYear() + " – " + new Date(c.last * 1000).getFullYear() : "";
                    return qsTr("%1 photos · %2 videos").arg(c.photos).arg(c.videos) + "\n"
                         + (gb >= 1 ? gb.toFixed(1) + " GB" : Math.round((c.size || 0) / 1048576) + " MB") + (span.length ? "  ·  " + span : "");
                }
                color: Theme.swaTextLabel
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
                        visible: ["album", "folder", "person", "place"].indexOf(lv.lib.section) >= 0
                        icon: "chevl"
                        onTapped: lv.lib.open(lv.lib.section === "album" ? "albums" : lv.lib.section === "folder" ? "folders"
                                             : lv.lib.section === "person" ? "people" : "places")
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: lv.lib.title
                            elide: Text.ElideRight
                            color: Theme.swaTextValue
                            font.family: Theme.fUiTitle
                            font.pixelSize: Theme.tDisplay
                            font.weight: Font.Bold
                            renderType: Theme.textCrisp
                        }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: lv.subtitle
                            color: Theme.swaTextSoft
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            renderType: Theme.textCrisp
                        }
                    }
                    AppField {
                        id: search
                        Layout.preferredWidth: Math.min(300, Math.max(180, lv.width * 0.24))
                        hint: qsTr("Search places, dates, people, names")
                        onEdited: searchTimer.restart()
                        onAccepted: { searchTimer.stop(); lv.lib.search(search.text); lv.focusGrid(); }
                        Keys.onEscapePressed: function (e) { search.text = ""; lv.lib.search(""); lv.focusGrid(); e.accepted = true; }
                        Keys.onDownPressed: function (e) { lv.focusGrid(); e.accepted = true; }
                        Timer { id: searchTimer; interval: 260; onTriggered: lv.lib.search(search.text) }
                    }
                    AppGhost {
                        id: importBtn
                        icon: "dl"
                        mark: qsTr("Import")
                        onTapped: { lv.lib.findSources(); importMenuT.restart(); }
                        Timer { id: importMenuT; interval: 180; onTriggered: lv.menuUnder(importBtn, lv.importEntries(), qsTr("Import")) }
                    }
                    AppGhost { id: moreBtn; icon: "more"; onTapped: lv.menuUnder(moreBtn, lv.moreEntries(), qsTr("Photos")) }
                }

                // ── view row: Years / Months / Days / All, size, Select; section verbs ──
                RowLayout {
                    Layout.fillWidth: true
                    visible: lv.lib.gridSection || lv.lib.section === "trash" || lv.lib.section === "albums"
                    spacing: Theme.s3
                    AppSeg {
                        visible: lv.lib.timeline
                        options: [{ value: "years", label: qsTr("Years") }, { value: "months", label: qsTr("Months") },
                                  { value: "days", label: qsTr("Days") }, { value: "all", label: qsTr("All Photos") }]
                        value: lv.lib.zoom
                        onSelected: function (v) { lv.setZoom(v); }
                    }
                    // the section's own verbs
                    AppGhost { visible: lv.lib.section === "album"; icon: "pen"; mark: qsTr("Rename"); onTapped: lv.askName("rename", [], { id: lv.lib.arg.album, name: lv.lib.arg.name }) }
                    AppGhost { visible: lv.lib.section === "album"; icon: "trash"; mark: qsTr("Delete album"); onTapped: lv.askDelAlbum({ id: lv.lib.arg.album, name: lv.lib.arg.name }) }
                    AppGhost { visible: lv.lib.section === "albums"; icon: "plus"; mark: qsTr("New album"); onTapped: lv.askName("new", []) }
                    AppGhost {
                        visible: lv.lib.section === "trash" && lv.lib.items.length > 0
                        icon: "undo"; mark: qsTr("Put all back")
                        onTapped: lv.lib.restore(lv.lib.items.map(function (x) { return x[17]; }))
                    }
                    AppGhost {
                        visible: lv.lib.section === "trash" && lv.lib.items.length > 0
                        icon: "trash"; mark: qsTr("Delete all…")
                        onTapped: lv.askPurge(lv.lib.items.map(function (x) { return x[17]; }))
                    }
                    Text {
                        visible: lv.lib.section === "trash"
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: qsTr("Pictures moved to the Trash. They stay until you delete them here or empty the Trash in Files.")
                        color: Theme.swaTextLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        renderType: Theme.textCrisp
                    }
                    Item { Layout.fillWidth: true; visible: lv.lib.section !== "trash" }
                    AppGhost {
                        visible: lv.lib.gridSection && lv.lib.items.length > 0
                        icon: "play"
                        mark: qsTr("Slideshow")
                        onTapped: lv.slideshow(lv.lib.selCount > 1 ? lv.lib.selected() : lv.lib.paths(), 0)
                    }
                    AppGhost { visible: lv.lib.gridSection || lv.lib.section === "trash"; icon: "minus"; compact: true; onTapped: lv.tileZoom(-1) }
                    AppGhost { visible: lv.lib.gridSection || lv.lib.section === "trash"; icon: "plus"; compact: true; onTapped: lv.tileZoom(1) }
                    AppGhost {
                        visible: (lv.lib.gridSection || lv.lib.section === "trash") && lv.lib.items.length > 0 && lv.gridMode !== "years" && lv.gridMode !== "months"
                        icon: "check"
                        mark: lv.lib.selecting ? qsTr("Done") : qsTr("Select")
                        on: lv.lib.selecting
                        onTapped: { lv.lib.selecting = !lv.lib.selecting; if (!lv.lib.selecting) lv.lib.clearSel(); lv.focusGrid(); }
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
                        active: lv.lib.gridSection || lv.lib.section === "trash"
                        visible: active
                        sourceComponent: PhotosGrid {
                            lib: lv.lib
                            mode: lv.gridMode
                            tile: lv.lib.tile
                            extraKey: function (k, m) { return lv.key(k, m); }
                            onOpenIndex: function (i) { lv.openSelection(i); }
                            onContext: function (i, x, y) {
                                var sel = lv.lib.selected();
                                lv.menuAt(lv.verbsFor(sel.length ? sel : [lv.lib.items[i][0]], i),
                                         sel.length > 1 ? qsTr("%1 selected").arg(sel.length) : String(lv.lib.items[i][0]).split("/").pop(), x, y);
                            }
                            onBackgroundContext: function (x, y) { lv.menuAt(lv.backgroundEntries(), lv.lib.title, x, y); }
                            onMonthPicked: function (ym) { lv.lib.zoom = "days"; lv.lib.reload(); lv.pendingMonth = ym; }
                            onYearPicked: function (y) { lv.lib.zoom = "months"; lv.lib.reload(); lv.pendingYear = y; }
                            onMemoryPicked: function (k) {
                                var m = lv.lib.onThisDay[k];
                                if (m) lv.openPaths(m.items.map(function (x) { return x[0]; }), 0);
                            }
                            onTileZoom: function (d) { lv.tileZoom(d); }
                        }
                    }
                    Loader {
                        anchors.fill: parent
                        active: lv.lib.section === "albums" || lv.lib.section === "folders" || lv.lib.section === "people"
                        visible: active
                        sourceComponent: PhotosCards {
                            lib: lv.lib
                            onPicked: function (c) {
                                if (lv.lib.section === "albums" && c.smart) lv.lib.open(c.smart);
                                else if (lv.lib.section === "albums") lv.lib.open("album", { album: c.id, name: c.name });
                                else if (lv.lib.section === "folders") lv.lib.open("folder", { folder: c.folder, name: c.name });
                                else lv.lib.open("person", { person: c.id, name: c.name });
                            }
                            onCreate: lv.askName("new", [])
                            onContext: function (c, x, y) {
                                if (lv.lib.section === "albums" && c.smart) lv.menuAt([{ label: qsTr("Open"), icon: "grid", action: function () { lv.lib.open(c.smart); } }], c.name, x, y);
                                else if (lv.lib.section === "albums") lv.menuAt(lv.albumMenu(c), c.name, x, y);
                                else if (lv.lib.section === "folders")
                                    lv.menuAt([{ label: qsTr("Open"), icon: "folder", action: function () { lv.lib.open("folder", { folder: c.folder, name: c.name }); } },
                                              { label: qsTr("Show in Files"), icon: "folder", cmd: ["nyxus-context-menu.sh", "act", "open-folder", c.folder] },
                                              { label: qsTr("Copy path"), icon: "code", cmd: ["nyxus-context-menu.sh", "act", "copy-path", c.folder] }], c.name, x, y);
                                else lv.menuAt(lv.personMenu(c), c.name, x, y);
                            }
                            onDroppedOn: function (c, paths) { if (lv.lib.section === "albums") lv.lib.addToAlbum(c.id, c.name, paths); }
                        }
                    }
                    Loader {
                        anchors.fill: parent
                        active: lv.lib.section === "places"
                        visible: active
                        sourceComponent: PhotosMap {
                            lib: lv.lib
                            onPicked: function (pl) { lv.lib.open("place", { place: pl.place, country: pl.country }); }
                            onCountryPicked: function (c) { lv.lib.open("place", { country: c }); }
                        }
                    }

                    // empty / loading / searched-for-nothing
                    SetEmpty {
                        visible: lv.lib.loaded && !lv.lib.loading && (lv.lib.gridSection || lv.lib.section === "trash") && lv.lib.items.length === 0
                        anchors.centerIn: parent
                        width: Math.min(440, parent.width - 48)
                        icon: lv.lib.query.length ? "search" : (lv.lib.section === "trash" ? "trash" : lv.lib.section === "fav" ? "heart" : "img")
                        title: lv.emptyTitle
                        text: lv.emptyText
                        SetButton {
                            visible: lv.lib.section === "all" && !lv.lib.query.length
                            text: qsTr("Import pictures"); primary: true; icon: "dl"
                            onClicked: lv.lib.pickAndImport()
                        }
                        SetButton {
                            visible: lv.lib.query.length > 0
                            text: qsTr("Clear the search"); icon: "x"
                            onClicked: { search.text = ""; lv.lib.search(""); }
                        }
                    }

                    // files dropped from Files / a browser: imported into the library (copied, never moved)
                    DropArea {
                        anchors.fill: parent
                        keys: ["text/uri-list"]
                        enabled: lv.lib.section !== "trash"
                        onEntered: function (d) { dropHint.visible = !lv.ownDrag; }
                        onExited: dropHint.visible = false
                        onDropped: function (drop) {
                            dropHint.visible = false;
                            if (lv.ownDrag) return;
                            var urls = drop.urls || [];
                            for (var i = 0; i < urls.length; i++) {
                                var u = String(urls[i]);
                                if (u.indexOf("file://") === 0) lv.lib.importFrom(decodeURIComponent(u.substring(7)));
                            }
                            drop.accept(Qt.CopyAction);
                        }
                    }
                    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaAccFill, 0.08); SwaPool {}
                        id: dropHint
                        visible: false
                        anchors.fill: parent
                        radius: Theme.r3
                        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.08)
                        border.width: 2
                        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.7)
                        Text {
                            anchors.centerIn: parent
                            text: qsTr("Drop to import into the library")
                            color: Theme.swaTextValue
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
                visible: lv.lib.selCount > 0 && (lv.lib.gridSection || lv.lib.section === "trash")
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
                        text: lv.lib.selCount === 1 ? qsTr("1 selected") : qsTr("%1 selected").arg(lv.lib.selCount)
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        font.weight: Font.DemiBold
                        renderType: Theme.textCrisp
                    }
                    // Recently Deleted
                    AppGhost { visible: lv.lib.section === "trash"; icon: "undo"; mark: qsTr("Put back"); onTapped: lv.lib.restore(lv.trashIds(lv.lib.selected())) }
                    AppGhost { visible: lv.lib.section === "trash"; icon: "trash"; mark: qsTr("Delete…"); onTapped: lv.askPurge(lv.trashIds(lv.lib.selected())) }
                    // everything else
                    PhotosBtn { visible: lv.lib.section !== "trash"; icon: "heart"; on: lv.lib.allFav(lv.lib.selected()); tip: qsTr("Favourite (F)"); onTapped: { var s = lv.lib.selected(); lv.lib.favourite(s, !lv.lib.allFav(s)); } }
                    PhotosBtn { id: albBtn; visible: lv.lib.section !== "trash"; icon: "layers"; tip: qsTr("Add to album"); onTapped: lv.menuUnder(albBtn, lv.albumEntries(lv.lib.selected()), qsTr("Add to album")) }
                    PhotosBtn { visible: lv.lib.section !== "trash"; icon: "copy"; tip: qsTr("Copy (Ctrl+C)"); onTapped: lv.lib.share(lv.lib.selected()) }
                    PhotosBtn { visible: lv.lib.section !== "trash"; icon: "play"; tip: qsTr("Slideshow"); onTapped: lv.slideshow(lv.lib.selected(), 0) }
                    PhotosBtn { visible: lv.lib.section !== "trash" && lv.lib.selCount === 2; icon: "compare"; tip: qsTr("Compare the two"); onTapped: lv.comparePair(lv.lib.selected()) }
                    PhotosBtn { id: expBtn; visible: lv.lib.section !== "trash"; icon: "dl"; tip: qsTr("Export"); onTapped: lv.menuUnder(expBtn, lv.exportEntries(lv.lib.selected()), qsTr("Export")) }
                    PhotosBtn { visible: lv.lib.section === "album"; icon: "minus"; tip: qsTr("Remove from album"); onTapped: lv.lib.removeFromAlbum(lv.lib.selected()) }
                    PhotosBtn { visible: lv.lib.section !== "trash"; icon: "eye-off"; tip: lv.lib.section === "hidden" ? qsTr("Unhide") : qsTr("Hide"); onTapped: lv.lib.hide(lv.lib.selected(), lv.lib.section !== "hidden") }
                    PhotosBtn { visible: lv.lib.section !== "trash"; icon: "trash"; tip: qsTr("Move to Recently Deleted (Del)"); onTapped: lv.askTrash(lv.lib.selected()) }
                    AppDiv {}
                    PhotosBtn { icon: "x"; tip: qsTr("Clear the selection (Esc)"); onTapped: { lv.lib.clearSel(); lv.lib.selecting = false; } }
                }
            }

            // ── work in progress: a calm pill at the foot (a long scan, an import), never a card in the way ──
            PhotosGlass {
                id: workPill
                readonly property bool importing: lv.lib.importing
                readonly property real frac: importing ? (lv.lib.importTotal ? lv.lib.importDone / lv.lib.importTotal : 0)
                                                       : (lv.lib.scanTotal ? lv.lib.scanDone / lv.lib.scanTotal : 0)
                visible: lv.lib.scanShown || importing
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.leftMargin: Theme.s4
                anchors.bottomMargin: selBar.visible ? 48 + Theme.s6 : Theme.s4
                height: 34
                width: workRow.implicitWidth + 2 * Theme.s4
                strength: 0.78
                Row {
                    id: workRow
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -1
                    spacing: Theme.s3
                    // a slow breathing dot while working; still while paused
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7; height: 7; radius: 3.5
                        color: lv.lib.scanPaused ? Theme.swaTextLabel : Theme.swaAccInk
                        SequentialAnimation on opacity {
                            running: !Prefs.reducedMotion && workPill.visible && !lv.lib.scanPaused
                            loops: Animation.Infinite
                            NumberAnimation { from: 1; to: 0.35; duration: 1400; easing.type: Easing.InOutSine }
                            NumberAnimation { from: 0.35; to: 1; duration: 1400; easing.type: Easing.InOutSine }
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: workPill.importing
                              ? qsTr("Importing %1 of %2").arg(lv.num(lv.lib.importDone)).arg(lv.num(lv.lib.importTotal))
                              : (lv.lib.scanTotal === 0 ? qsTr("Looking for pictures…")
                                 : (lv.lib.scanPaused ? qsTr("Adding paused · %1 of %2") : qsTr("Adding %1 of %2…"))
                                    .arg(lv.num(lv.lib.scanDone)).arg(lv.num(lv.lib.scanTotal)))
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        renderType: Theme.textCrisp
                    }
                }
                // the progress, as a hairline along the pill's foot
                Rectangle {
                    anchors.left: parent.left; anchors.bottom: parent.bottom
                    anchors.leftMargin: workPill.height / 2; anchors.bottomMargin: 4
                    width: (parent.width - workPill.height) * workPill.frac
                    height: 2; radius: 1
                    color: Theme.soften(Theme.swaAccFill, 0.7)
                }
            }
        }
    }

    // a drag that started in our own grid is not an import
    readonly property bool ownDrag: lv.grid ? lv.grid.dragging : false

    property string pendingMonth: ""
    property string pendingYear: ""
    Connections {
        target: lv.lib
        function onItemsChanged() {
            if (lv.pendingMonth.length && lv.grid) { var m = lv.pendingMonth; lv.pendingMonth = ""; Qt.callLater(function () { lv.grid.rebuild(); lv.grid.scrollToMonth(m); }); }
        }
        function onMonthsChanged() {
            if (lv.pendingYear.length && lv.grid) { var y = lv.pendingYear; lv.pendingYear = ""; Qt.callLater(function () { lv.grid.rebuild(); lv.grid.scrollToYear(y); }); }
        }
    }

    function num(n) { return Number(n || 0).toLocaleString(Qt.locale(), "f", 0); }
    readonly property string subtitle: {
        var n = lv.lib.items.length, c = lv.lib.counts;
        if (lv.lib.section === "albums") return lv.lib.albums.length === 1 ? qsTr("1 album") : qsTr("%1 albums").arg(lv.lib.albums.length);
        if (lv.lib.section === "folders") return lv.lib.folders.length === 1 ? qsTr("1 folder") : qsTr("%1 folders").arg(lv.lib.folders.length);
        if (lv.lib.section === "people") return lv.lib.peopleAvailable ? qsTr("%1 people from your phone's Photos").arg(lv.lib.people.length) : qsTr("No face data on this computer");
        if (lv.lib.section === "places") return qsTr("%1 places · %2 located pictures").arg(lv.lib.places.length).arg(c.places || 0);
        if (lv.lib.section === "place" && lv.lib.arg.place) return lv.lib.arg.country ? lv.lib.arg.country + "  ·  " + lv.countLine(n) : lv.countLine(n);
        if (!lv.lib.loaded) return qsTr("Looking…");
        if (lv.lib.query.length) return qsTr("%1 for “%2”").arg(lv.countLine(n)).arg(lv.lib.query);
        if (lv.lib.section === "trash") return lv.countLine(n);
        if (n && lv.lib.items[n - 1][1] && lv.lib.items[0][1]) {
            var a = new Date(Math.min(lv.lib.items[0][1], lv.lib.items[n - 1][1]) * 1000), b = new Date(Math.max(lv.lib.items[0][1], lv.lib.items[n - 1][1]) * 1000);
            var mn = [qsTr("Jan"), qsTr("Feb"), qsTr("Mar"), qsTr("Apr"), qsTr("May"), qsTr("Jun"), qsTr("Jul"), qsTr("Aug"), qsTr("Sep"), qsTr("Oct"), qsTr("Nov"), qsTr("Dec")];
            var span = (a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth()) ? mn[b.getMonth()] + " " + b.getFullYear()
                     : mn[a.getMonth()] + " " + a.getFullYear() + " – " + mn[b.getMonth()] + " " + b.getFullYear();
            return lv.countLine(n) + "  ·  " + span;
        }
        return lv.countLine(n);
    }
    function countLine(n) {
        var v = Math.min(n, lv.lib.listVideos);         // counted by photos-io.py, not by a loop over 60 000 items
        var p = n - v, a = [];
        if (p || !v) a.push(p === 1 ? qsTr("1 photo") : qsTr("%1 photos").arg(p));
        if (v) a.push(v === 1 ? qsTr("1 video") : qsTr("%1 videos").arg(v));
        return a.join(", ");
    }
    readonly property string emptyTitle: lv.lib.query.length ? qsTr("Nothing matches “%1”").arg(lv.lib.query)
        : ({ all: qsTr("No pictures yet"), fav: qsTr("No favourites yet"), recent: qsTr("Nothing added lately"), videos: qsTr("No videos"),
             trash: qsTr("Recently Deleted is empty"), album: qsTr("This album is empty"), hidden: qsTr("Nothing is hidden"),
             dupes: qsTr("No duplicates"), screens: qsTr("No screenshots"), edited: qsTr("No edited pictures") })[lv.lib.section] || qsTr("Nothing here")
    readonly property string emptyText: lv.lib.query.length
        ? qsTr("Try a town (Lisbon), a country, a month (november), a year (2025), a weekday, a person's name, a file name, or a kind: video, favourite, panorama, screenshot.")
        : ({ all: qsTr("Pictures in %1 show up here by the day they were taken. Import from a folder, a camera or a phone, or drop pictures on this window.").arg((lv.lib.counts.roots || ["~/Pictures"])[0].replace(lv.lib.home, "~")),
             fav: qsTr("Press F (or the heart) on any picture to keep it here."),
             album: qsTr("Drag pictures onto the album in the sidebar, or choose Add to album on any picture."),
             trash: qsTr("Pictures you delete wait here so you can put them back.") })[lv.lib.section] || ""

    AppSheet {
        id: nameSheet
        title: lv.nameMode === "person" ? qsTr("Rename this person") : lv.nameMode === "rename" ? qsTr("Rename the album") : (lv.namePaths.length ? qsTr("New album with %1").arg(lv.namePaths.length === 1 ? qsTr("1 picture") : qsTr("%1 pictures").arg(lv.namePaths.length)) : qsTr("New album"))
        password: true
        passwordLabel: lv.nameMode === "person" ? qsTr("Name") : qsTr("Album name")
        primaryText: lv.nameMode === "rename" || lv.nameMode === "person" ? qsTr("Rename") : qsTr("Make album")
        onPrimary: {
            var nm = String(nameSheet.value).trim();
            nameSheet.shown = false;
            if (!nm.length) return;
            if (lv.nameMode === "person" && lv.nameAlbum) lv.lib.personPref(lv.nameAlbum.id, "rename", nm);
            else if (lv.nameMode === "rename" && lv.nameAlbum) lv.lib.renameAlbum(lv.nameAlbum.id, nm);
            else lv.lib.newAlbum(nm, lv.namePaths, function (j) { if (lv.namePaths.length) lv.lib.clearSel(); });
        }
        onCancelled: nameSheet.shown = false
        onClosed: lv.focusGrid()
    }
    // the window's short message, over the library too (it used to show only on the picture)
    PhotosNotice {
        z: 40
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s6
        text: lv.win ? lv.win.notice : ""
        canUndo: !!(lv.win && lv.win.noticeRun)
        onUndo: lv.win.runNoticeUndo()
        onHeld: lv.win.holdNotice()
    }
    AppSheet {
        id: trashSheet
        title: lv.trashAsk.length === 1 ? qsTr("Move this to Recently Deleted?") : qsTr("Move %1 items to Recently Deleted?").arg(lv.trashAsk.length)
        body: qsTr("They go to the Trash. You can put them back from Recently Deleted.")
        primaryText: qsTr("Move")
        onPrimary: { trashSheet.shown = false; lv.lib.trashPaths(lv.trashAsk); }
        onCancelled: trashSheet.shown = false
        onClosed: lv.focusGrid()
    }
    AppSheet {
        id: purgeSheet
        title: lv.purgeAsk.length === 1 ? qsTr("Delete this for good?") : qsTr("Delete %1 items for good?").arg(lv.purgeAsk.length)
        body: qsTr("This cannot be undone. The files are removed from the Trash and from this computer.")
        primaryText: qsTr("Delete permanently")
        primaryDanger: true
        onPrimary: { purgeSheet.shown = false; lv.lib.purge(lv.purgeAsk); }
        onCancelled: purgeSheet.shown = false
        onClosed: lv.focusGrid()
    }
    AppSheet {
        id: delAlbumSheet
        title: lv.delAlbum ? qsTr("Delete the album “%1”?").arg(lv.delAlbum.name) : ""
        body: qsTr("Only the album goes. Its pictures stay in your library.")
        primaryText: qsTr("Delete album")
        primaryDanger: true
        onPrimary: { delAlbumSheet.shown = false; if (lv.delAlbum) lv.lib.deleteAlbum(lv.delAlbum.id, lv.delAlbum.name); }
        onCancelled: delAlbumSheet.shown = false
        onClosed: lv.focusGrid()
    }
}
