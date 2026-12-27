// SetTileField.qml - settings-hub-1211 (head follow-up 12-12): the tiles of a section, laid across the whole width with no
// hole in the last row (4 on three columns stand 2 + 2, 7 stand 3 + 2 + 2). `rowH` is the height the landing can spare for
// each row: a row is that tall, or as tall as its fullest tile needs, and never taller than the height at which its tiles
// show everything they have (`full`, T-0185: a room of one or two pages has tiles like any other room, not tiles blown
// up to fill the window). With `fill` the `full` cap is off: every row takes the dealt rowH, so the field uses the whole
// window evenly (T-0242 fault 7, the owner's law for Home — a tall window kept a dead field below the rooms; the landings
// keep the T-0185 cap). Arrows walk the tiles.
import QtQuick
import QtQuick.Layouts

Item {
    id: f
    property var pages: []
    property var live: null
    property int rowH: 0
    property bool fill: false
    property int gap: 14
    property int most: Math.max(1, Math.floor((f.width + f.gap) / (262 * Theme.typeScale + f.gap)))
    signal openKey(string key)
    readonly property int n: f.pages.length
    readonly property int rows: f.rowsFor(f.n)
    function rowsFor(n) { return Math.max(1, Math.ceil(n / Math.max(1, f.most))); }
    readonly property var deal: { var a = [], left = f.n; for (var r = f.rows; r > 0; r--) { var c = Math.ceil(left / r); a.push(c); left -= c; } return a; }     // tiles in each row
    function at(i) { var r = 0, k = i; while (r < f.deal.length - 1 && k >= f.deal[r]) { k -= f.deal[r]; r++; } return { r: r, c: k, of: f.deal[r] || 1 }; }
    // settings-freeze-1212: `made` = tiles standing so far. A page built in the background says how many tiles there will be before
    // they exist (itemAt() is null until then, and nothing tells a binding when it stops being null)
    property int made: 0
    readonly property var need: { var a = [], m = f.made; for (var i = 0; i < rep.count; i++) { var it = rep.itemAt(i), r = f.at(i).r; if (it) a[r] = Math.max(a[r] || 0, it.implicitHeight); } return a; }
    readonly property int needed: { var h = 0; for (var i = 0; i < f.rows; i++) h += (f.need[i] || 0) + (i > 0 ? f.gap : 0); return h; }
    readonly property var full: { var a = [], m = f.made, i, it, r; for (i = 0; i < rep.count; i++) { it = rep.itemAt(i) as SetRoomTile; r = f.at(i).r; if (it) a[r] = Math.max(a[r] || 0, it.fullH); } return a; }
    function rh(r) { return Math.max(f.need[r] || 0, f.fill ? f.rowH : Math.min(f.rowH, f.full[r] || 0)); }
    function ry(r) { var y = 0; for (var i = 0; i < r; i++) y += f.rh(i) + f.gap; return y; }
    Layout.fillWidth: true
    implicitHeight: f.ry(f.rows) - f.gap
    function walk(t, key) {
        var i = t.slot, p = f.at(i), to = -1;
        if (key === Qt.Key_Left) to = i - 1; else if (key === Qt.Key_Right) to = i + 1;
        else if (key === Qt.Key_Up && p.r > 0) to = i - p.c - f.deal[p.r - 1] + Math.min(p.c, f.deal[p.r - 1] - 1);
        else if (key === Qt.Key_Down && p.r < f.rows - 1) to = i - p.c + p.of + Math.min(p.c, f.deal[p.r + 1] - 1);
        if (to < 0 || to >= f.n) return false;
        rep.itemAt(to).forceActiveFocus(Qt.TabFocusReason); return true;
    }
    Repeater {
        id: rep
        model: f.pages
        onItemAdded: f.made++
        onItemRemoved: f.made++
        delegate: SetRoomTile {
            id: tile
            required property var modelData
            required property int index
            readonly property int slot: tile.index
            readonly property var p: f.at(tile.index)
            readonly property int w: Math.floor((f.width - (tile.p.of - 1) * f.gap) / tile.p.of)
            x: tile.p.c * (tile.w + f.gap); y: f.ry(tile.p.r)
            width: tile.p.c === tile.p.of - 1 ? f.width - x : tile.w
            height: f.rh(tile.p.r)
            field: f; live: f.live
            pageKey: tile.modelData.key; title: tile.modelData.title; blurb: tile.modelData.blurb
            onActivated: f.openKey(tile.modelData.key)
            onOpenKey: function (k) { f.openKey(k); }
        }
    }
}
