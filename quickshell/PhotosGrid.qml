pragma ComponentBehavior: Bound
import Quickshell
import QtQuick

// The Photos grid: the timeline (Years · Months · Days · All Photos) and every plain grid (an album, a
// person, a place, a search, Duplicates, Recently Deleted).
//
//   Days    one header per day (Today / Yesterday / Saturday 29 November · the towns · the count), the
//           pictures in JUSTIFIED rows (each keeps its own shape, every row runs edge to edge)
//   All     square tiles, a slim header per month
//   Months  one card per month (its best picture, the towns, the count), grouped under the year
//   Years   one big card per year
//   plain   square tiles, no headers (albums keep their own order)
//
// Rows are laid out here, in JS, with their exact y, so ONE mouse layer over the list can answer every
// pointer question by geometry: hover, click / Ctrl+click / Shift+click, double-click to open, right-click,
// drag a picture out (or the selection), sweep to select in Select mode, and a rubber band from empty space.
// The tiles themselves only draw.
Item {
    id: g

    required property var lib
    property string mode: "days"          // days | all | months | years | plain
    property int tile: 150
    property int cursor: -1               // the keyboard's picture (index into lib.items)
    property int hoverIndex: -1
    readonly property bool dragging: dragProxy.Drag.active
    readonly property int gap: 4
    readonly property int headH: g.mode === "all" ? 40 : 54
    readonly property int scrubW: g.rows.length > 30 ? 46 : 0
    readonly property real contentW: Math.max(120, g.width - g.scrubW - 4)

    signal openIndex(int index)
    signal context(int index, real x, real y)          // window coordinates
    signal backgroundContext(real x, real y)
    signal monthPicked(string ym)
    signal yearPicked(string y)
    signal memoryPicked(int which)

    property var rows: []
    property var marks: []
    property var blocks: []
    property real totalH: 0
    property var rowOf: []                // item index -> row index

    // ── dates ──
    readonly property var dayNames: [qsTr("Sunday"), qsTr("Monday"), qsTr("Tuesday"), qsTr("Wednesday"), qsTr("Thursday"), qsTr("Friday"), qsTr("Saturday")]
    readonly property var monthNames: [qsTr("January"), qsTr("February"), qsTr("March"), qsTr("April"), qsTr("May"), qsTr("June"),
                                       qsTr("July"), qsTr("August"), qsTr("September"), qsTr("October"), qsTr("November"), qsTr("December")]
    function dayKey(t) { var d = new Date(t * 1000); return d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate(); }
    function monthKey(t) { var d = new Date(t * 1000); return d.getFullYear() * 100 + d.getMonth() + 1; }
    // an item's local day (YYYYMMDD): photos-io.py sends it as [13]; computed only for items that lack it
    function dayOf(it) { return it[13] > 19000000 ? it[13] : g.dayKey(it[1]); }
    function dayTitle(t) {
        var d = new Date(t * 1000), now = new Date();
        var today = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
        var that = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
        var diff = Math.round((today - that) / 86400000);
        if (diff === 0) return qsTr("Today");
        if (diff === 1) return qsTr("Yesterday");
        var s = g.dayNames[d.getDay()] + " " + d.getDate() + " " + g.monthNames[d.getMonth()];
        return d.getFullYear() === now.getFullYear() ? s : s + " " + d.getFullYear();
    }
    function monthTitle(t) { var d = new Date(t * 1000); return g.monthNames[d.getMonth()] + " " + d.getFullYear(); }
    function ymTitle(ym) { var p = String(ym).split("-"); return g.monthNames[parseInt(p[1], 10) - 1] + " " + p[0]; }
    function countText(nPhotos, nVideos) {
        var a = [];
        if (nPhotos) a.push(nPhotos === 1 ? qsTr("1 photo") : qsTr("%1 photos").arg(nPhotos));
        if (nVideos) a.push(nVideos === 1 ? qsTr("1 video") : qsTr("%1 videos").arg(nVideos));
        return a.join(", ");
    }

    // ── layout ──
    function rebuild() {
        var W = g.contentW, gap = g.gap, out = [], y = 0, rowOf = [];
        var items = g.lib.items || [];
        g.job = null;
        function push(r) { r.y = y; y += r.h; out.push(r); return out.length - 1; }
        if (g.mode === "years" || g.mode === "months") {
            var months = g.lib.months || [];
            if (g.mode === "months") {
                var cols = W >= 1050 ? 4 : (W >= 760 ? 3 : 2);
                var cw = (W - gap * 3 * (cols - 1)) / cols, ch = Math.round(cw * 0.78);
                var year = "", cells = [];
                function flushCards() {
                    if (!cells.length) return;
                    push({ t: "c", h: ch + gap * 3, cells: cells });
                    cells = [];
                }
                for (var i = 0; i < months.length; i++) {
                    var m = months[i], yy = String(m.ym).substring(0, 4);
                    if (yy !== year) {
                        flushCards();
                        year = yy;
                        var n = 0;
                        for (var k = i; k < months.length && String(months[k].ym).substring(0, 4) === yy; k++) n += months[k].n;
                        push({ t: "h", h: 58, title: yy, sub: n === 1 ? qsTr("1 item") : qsTr("%1 items").arg(n), big: true });
                    }
                    cells.push({ k: "month", m: m, x: cells.length * (cw + gap * 3), w: cw, h: ch });
                    if (cells.length === cols) flushCards();
                }
                flushCards();
            } else {
                var years = [], byY = ({});
                for (var j = 0; j < months.length; j++) {
                    var mm = months[j], yk = String(mm.ym).substring(0, 4);
                    if (!byY[yk]) { byY[yk] = { y: yk, n: 0, videos: 0, months: [], cover: [], places: [] }; years.push(byY[yk]); }
                    var Y = byY[yk];
                    Y.n += mm.n; Y.videos += mm.videos; Y.months.push(mm);
                    for (var c = 0; c < mm.cover.length && Y.cover.length < 5; c++) Y.cover.push(mm.cover[c]);
                    for (var pl = 0; pl < mm.places.length; pl++) if (Y.places.indexOf(mm.places[pl]) < 0 && Y.places.length < 4) Y.places.push(mm.places[pl]);
                }
                var ycols = W >= 900 ? 2 : 1, ycw = (W - gap * 4 * (ycols - 1)) / ycols, ych = Math.round(Math.min(330, ycw * 0.56));
                var ycells = [];
                for (var q = 0; q < years.length; q++) {
                    ycells.push({ k: "year", yr: years[q], x: ycells.length * (ycw + gap * 4), w: ycw, h: ych });
                    if (ycells.length === ycols || q === years.length - 1) { push({ t: "c", h: ych + gap * 4, cells: ycells }); ycells = []; }
                }
            }
            g.commit(out, y, [], g.lib.items || []);
            return;
        }
        // the pictures: laid out a slice at a time (a 60 000-picture library never blocks the window); the rows
        // on screen stay until the new layout is complete, then both swap at once
        var J = { items: items, W: W, out: out, y: 0, rowOf: rowOf, gi: 0, mode: g.mode, tile: g.tile,
                  dupes: g.lib.section === "dupes",
                  headers: g.mode === "days" || g.mode === "all" || (g.mode === "plain" && g.lib.section === "dupes") };
        var mem = g.lib.onThisDay || [];
        if (g.mode === "days" && g.lib.section === "all" && !g.lib.query.length && mem.length) {
            J.out.push({ t: "m", h: 214, y: 0 });
            J.y = 214;
        }
        g.job = J;
        g.layoutStep();
    }
    property var job: null
    readonly property bool laying: g.job !== null
    function layoutStep() {
        var J = g.job;
        if (!J) return;
        var t0 = Date.now(), items = J.items, W = J.W, gap = g.gap, out = J.out, rowOf = J.rowOf;
        function push(r) { r.y = J.y; J.y += r.h; out.push(r); return out.length - 1; }
        function keyAt(i) {
            var it = items[i];
            return J.mode === "days" ? g.dayOf(it) : J.mode === "all" ? Math.floor(g.dayOf(it) / 100)
                 : J.dupes ? it[12] + "x" + it[2] + "x" + it[3] : 0;      // (a verified set shares size + shape)
        }
        if (g.lib.prof && J.gi === 0) J.tStart = t0;
        while (J.gi < items.length) {
            // one group: a day, a month, a duplicate set, or everything (plain)
            var start = J.gi, key = keyAt(start), ge = start + 1;
            while (ge < items.length && keyAt(ge) === key) ge++;
            if (J.headers) {
                var nv = 0, places = [];
                for (var a = start; a < ge; a++) {
                    if (items[a][4] === "video") nv++;
                    var town = items[a][8];
                    if (town && places.length < 3 && places.indexOf(town) < 0) places.push(town);
                }
                var title = J.mode === "days" ? g.dayTitle(items[start][1])
                          : J.mode === "all" ? g.monthTitle(items[start][1])
                          : qsTr("%1 identical copies").arg(ge - start);
                push({ t: "h", h: g.headH, title: title, sub: places.join(" · "), count: g.countText(ge - start - nv, nv),
                       from: start, to: ge });
            }
            if (J.mode === "days") {
                // justified rows: each picture keeps its shape, every full row runs edge to edge
                var target = J.tile, rs = start, sum = 0;
                for (var b = start; b < ge; b++) {
                    var iw = items[b][2], ih = items[b][3];
                    sum += (iw > 0 && ih > 0) ? Math.max(0.5, Math.min(2.6, iw / ih)) : 1;
                    var n = b - rs + 1, last = b === ge - 1;
                    if (sum * target + gap * (n - 1) >= W || last) {
                        var full = sum * target + gap * (n - 1) >= W;
                        var h = full ? Math.min(target * 1.6, (W - gap * (n - 1)) / sum) : target;
                        var x = 0, cells2 = [];
                        for (var r = rs; r <= b; r++) {
                            var jw = items[r][2], jh = items[r][3];
                            var ar = (jw > 0 && jh > 0) ? Math.max(0.5, Math.min(2.6, jw / jh)) : 1;
                            var w = (r === b && full) ? W - x : Math.round(ar * h);
                            cells2.push({ i: r, x: x, w: w });
                            rowOf[r] = out.length;
                            x += w + gap;
                        }
                        push({ t: "r", h: Math.round(h) + gap, ch: Math.round(h), cells: cells2 });
                        rs = b + 1; sum = 0;
                    }
                }
            } else {
                var cols2 = Math.max(2, Math.round((W + gap) / (J.tile + gap)));
                var cell = (W - gap * (cols2 - 1)) / cols2;
                for (var s = start; s < ge; s += cols2) {
                    var cs = [];
                    for (var z = 0; z < cols2 && s + z < ge; z++) {
                        cs.push({ i: s + z, x: z * (cell + gap), w: cell });
                        rowOf[s + z] = out.length;
                    }
                    push({ t: "r", h: Math.round(cell) + gap, ch: Math.round(cell), cells: cs });
                }
            }
            J.gi = ge;
            if (Date.now() - t0 > 10 && J.gi < items.length) { layoutT.restart(); return; }    // the rest next turn
        }
        if (g.lib.prof) console.log("[Photos] layout slices done, last slice " + (Date.now() - t0) + " ms, all " + (Date.now() - (J.tStart || t0)) + " ms");
        g.job = null;
        g.commit(out, J.y, rowOf, items);
    }
    Timer { id: layoutT; interval: 0; onTriggered: g.layoutStep() }
    // the finished layout goes up in one piece; the view keeps its place and the keyboard keeps its picture
    function commit(out, y, rowOf, items) {
        var tc = Date.now();
        var keepY = list.contentY;
        var curPath = (g.cursor >= 0 && g.items[g.cursor]) ? g.items[g.cursor][0] : "";
        g.items = items;
        var ta = Date.now();
        // the scrubber's year marks, worked out here once (not by a binding that walks every row each change)
        var marks = [], last = "";
        for (var mi = 0; mi < out.length && y > 0; mi++) {
            var r = out[mi], label = "";
            if (r.t === "h" && r.from !== undefined && items[r.from]) label = String(Math.floor(g.dayOf(items[r.from]) / 10000));
            else if (r.t === "h" && r.big) label = r.title;
            else if (r.t === "c" && r.cells.length && r.cells[0].k === "year") label = r.cells[0].yr.y;
            if (label.length && label !== last) { marks.push({ label: label, f: r.y / y }); last = label; }
        }
        g.totalH = y;
        g.rowOf = rowOf;
        g.marks = marks;
        var blocks = [], bf = 0;
        for (var bi = 0; bi < out.length; bi++) {
            var bh = out[bi].y + out[bi].h - out[bf].y;
            if (bh >= 420 || bi === out.length - 1) { blocks.push({ from: bf, to: bi + 1, y: out[bf].y, h: bh }); bf = bi + 1; }
        }
        g.rows = out;
        g.blocks = blocks;
        var tb = Date.now();
        if (g.lib.prof) console.log("[Photos] commit: items " + (ta - tc) + " ms, rows/model " + (tb - ta) + " ms, totalH " + (Date.now() - tb) + " ms");
        if (curPath.length) {
            var ci = -1;
            if (items[g.cursor] && items[g.cursor][0] === curPath) ci = g.cursor;
            else for (var i = 0; i < items.length; i++) if (items[i][0] === curPath) { ci = i; break; }
            g.cursor = ci;
        }
        // a refresh (the indexer adding pictures) must not throw the view back to the top
        if (keepY > 0) Qt.callLater(function () { list.contentY = Math.max(0, Math.min(keepY, g.maxY())); });
        if (g.lib.prof) console.log("[Photos] layout commit " + (Date.now() - tc) + " ms (" + out.length + " rows)");
    }
    // the grid's own snapshot of the pictures its rows were laid out for
    property var items: []
    // a grid index as an index into the library's list (the same array, except for a moment while a newer one
    // is being laid out)
    function libIndex(i) {
        if (g.items === g.lib.items) return i;
        var p = g.items[i] ? g.items[i][0] : "";
        return p.length ? g.lib.indexOf(p) : -1;
    }
    Timer { id: relayout; interval: 16; onTriggered: g.rebuild() }
    function later() { relayout.restart(); }
    onContentWChanged: g.later()
    onModeChanged: { list.contentY = 0; g.later(); }
    onTileChanged: g.later()
    Connections {
        target: g.lib
        function onItemsChanged() { g.later(); }
        function onMonthsChanged() { g.later(); }
        function onOnThisDayChanged() { g.later(); }
    }
    Component.onCompleted: g.rebuild()

    // ── hit testing (content coordinates) ──
    function rowAtY(cy) {
        var lo = 0, hi = g.rows.length - 1;
        while (lo <= hi) {
            var mid = (lo + hi) >> 1, r = g.rows[mid];
            if (cy < r.y) hi = mid - 1;
            else if (cy >= r.y + r.h) lo = mid + 1;
            else return mid;
        }
        return -1;
    }
    // -> { kind: "tile"|"card"|"head"|"memory"|"none", index, row, cell }
    function hit(x, cy) {
        var ri = g.rowAtY(cy);
        if (ri < 0) return { kind: "none", row: -1 };
        var r = g.rows[ri];
        if (r.t === "h") return { kind: "head", row: ri, select: x > g.contentW - 120 };
        if (r.t === "m") {
            var mi = Math.floor(x / 312);
            return (mi >= 0 && mi < (g.lib.onThisDay || []).length && (x % 312) < 300) ? { kind: "memory", row: ri, index: mi } : { kind: "none", row: ri };
        }
        for (var c = 0; c < r.cells.length; c++) {
            var cl = r.cells[c];
            var h = r.t === "c" ? cl.h : r.ch;
            if (x >= cl.x && x < cl.x + cl.w && cy - r.y < h)
                return r.t === "c" ? { kind: "card", row: ri, cell: cl } : { kind: "tile", row: ri, index: cl.i };
        }
        return { kind: "none", row: ri };
    }
    function indexesIn(x0, y0, x1, y1) {
        var lx = Math.min(x0, x1), rx = Math.max(x0, x1), ty = Math.min(y0, y1), by = Math.max(y0, y1), res = [];
        var ri = Math.max(0, g.rowAtY(ty));
        for (; ri < g.rows.length && g.rows[ri].y <= by; ri++) {
            var r = g.rows[ri];
            if (r.t !== "r") continue;
            for (var c = 0; c < r.cells.length; c++) {
                var cl = r.cells[c];
                if (cl.x + cl.w >= lx && cl.x <= rx && r.y + r.ch >= ty && r.y <= by) res.push(cl.i);
            }
        }
        return res;
    }

    // ── keyboard: arrows move the cursor (Shift extends the selection), Enter opens, Space ticks ──
    function moveCursor(dir, extend) {
        var n = (g.items || []).length;
        if (!n) return;
        var cur = g.cursor < 0 ? 0 : g.cursor, next = cur;
        if (dir === "left") next = Math.max(0, cur - 1);
        else if (dir === "right") next = Math.min(n - 1, cur + 1);
        else if (dir === "home") next = 0;
        else if (dir === "end") next = n - 1;
        else {
            var ri = g.rowOf[cur];
            if (ri === undefined) { next = cur; }
            else {
                var r = g.rows[ri], cx = 0;
                for (var c = 0; c < r.cells.length; c++) if (r.cells[c].i === cur) cx = r.cells[c].x + r.cells[c].w / 2;
                var step = dir === "up" || dir === "pgup" ? -1 : 1, hops = dir === "pgup" || dir === "pgdn" ? Math.max(1, Math.floor(list.height / (g.tile + g.gap))) : 1;
                var k = ri;
                while (hops > 0) {
                    k += step;
                    while (k >= 0 && k < g.rows.length && g.rows[k].t !== "r") k += step;
                    if (k < 0 || k >= g.rows.length) { k -= step; while (k >= 0 && k < g.rows.length && g.rows[k].t !== "r") k -= step; break; }
                    hops--;
                }
                var best = -1, bd = 1e9, rr = g.rows[k];
                if (rr && rr.t === "r") for (var d = 0; d < rr.cells.length; d++) {
                    var dd = Math.abs(rr.cells[d].x + rr.cells[d].w / 2 - cx);
                    if (dd < bd) { bd = dd; best = rr.cells[d].i; }
                }
                if (best >= 0) next = best;
            }
        }
        if (extend) {
            if (!g.lib.anchorPath.length) g.lib.anchorPath = g.items[cur][0];
            var a = g.lib.indexOf(g.lib.anchorPath), lo = Math.min(a, next), hi = Math.max(a, next), ps = [];
            for (var i = lo; i <= hi; i++) ps.push(g.items[i][0]);
            g.lib.sel = ({}); g.lib.selCount = 0; g.lib.setSel(ps, true);
        }
        g.cursor = next;
        g.reveal(next);
    }
    function reveal(i) {
        var ri = g.rowOf[i];
        if (ri === undefined) return;
        var r = g.rows[ri];
        if (r.y < list.contentY) list.contentY = Math.max(0, r.y - (ri > 0 && g.rows[ri - 1].t === "h" ? g.rows[ri - 1].h : 0));
        else if (r.y + r.h > list.contentY + list.height) list.contentY = Math.min(g.maxY(), r.y + r.h - list.height);
    }
    function maxY() { return Math.max(0, g.totalH - list.height); }
    function scrollBy(dy) { list.contentY = Math.max(0, Math.min(g.maxY(), list.contentY + dy)); }
    function scrollToMonth(ym) {
        // the first day header of that month (Days / All)
        for (var i = 0; i < g.rows.length; i++) {
            var r = g.rows[i];
            if (r.t === "h" && r.from !== undefined) {
                var d = new Date(g.items[r.from][1] * 1000);
                var k = d.getFullYear() + "-" + (d.getMonth() < 9 ? "0" : "") + (d.getMonth() + 1);
                if (k <= ym) { list.contentY = Math.min(g.maxY(), r.y); return; }
            }
        }
    }
    function scrollToYear(y) {
        for (var i = 0; i < g.rows.length; i++) if (g.rows[i].t === "h" && String(g.rows[i].title) === String(y)) { list.contentY = Math.min(g.maxY(), g.rows[i].y); return; }
    }
    readonly property alias contentY: list.contentY

    ListView {
        id: list
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: g.contentW
        interactive: false            // the mouse layer scrolls (wheel / touchpad / scrubber); a drag selects
        model: g.blocks
        cacheBuffer: 320
        reuseItems: false
        boundsBehavior: Flickable.StopAtBounds
        // the list holds BLOCKS of rows (about a screen each), not single rows: a 60 000-picture library is
        // ~16 000 rows, and handing the list that many entries cost ~100 ms on every refresh; ~1 600 blocks do not
        delegate: Item {
            id: blockItem
            required property var modelData
            width: list.width
            height: blockItem.modelData.h
            Repeater {
                model: g.rows.slice(blockItem.modelData.from, blockItem.modelData.to)
                delegate: Item {
                    id: rowItem
                    required property var modelData
                    required property int index
                    y: rowItem.modelData.y - blockItem.modelData.y
                    width: list.width
                    height: rowItem.modelData.h

                    // ── a header: the day, its towns, its count, and "Select" for the whole day ──
                    Item {
                        visible: rowItem.modelData.t === "h"
                        anchors.fill: parent
                        Row {
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.s3 + 2
                            spacing: Theme.s4
                            Text {
                                textFormat: Text.PlainText
                                text: rowItem.modelData.title || ""
                                color: Theme.swaTextValue
                                font.family: Theme.fUiTitle
                                font.pixelSize: rowItem.modelData.big ? Theme.tDisplay : (g.mode === "all" ? Theme.tHead : Theme.tTitle)
                                font.weight: Font.DemiBold
                                renderType: Theme.textCrisp
                            }
                            Text {
                                anchors.baseline: parent.children[0].baseline
                                textFormat: Text.PlainText
                                text: rowItem.modelData.sub || ""
                                color: Theme.swaTextSoft
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                renderType: Theme.textCrisp
                            }
                        }
                        Row {
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.s3 + 2
                            spacing: Theme.s4
                            Text {
                                text: rowItem.modelData.count || ""
                                color: Theme.swaTextLabel
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tLabel
                                renderType: Theme.textCrisp
                            }
                            Text {
                                visible: rowItem.modelData.from !== undefined && (g.lib.selecting || g.lib.selCount > 0 || headHover.containsMouse)
                                readonly property bool all: {
                                    if (rowItem.modelData.from === undefined || !g.lib.selCount) return false;
                                    for (var i = rowItem.modelData.from; i < rowItem.modelData.to; i++)
                                        if (!g.items[i] || g.lib.sel[g.items[i][0]] !== true) return false;
                                    return true;
                                }
                                text: all ? qsTr("Deselect") : qsTr("Select")
                                color: Theme.swaAccInk
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                font.weight: Font.DemiBold
                                renderType: Theme.textCrisp
                            }
                        }
                        MouseArea { id: headHover; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                    }

                    // ── "On this day" ──
                    Row {
                        visible: rowItem.modelData.t === "m"
                        y: Theme.s3
                        spacing: 12
                        Repeater {
                            model: rowItem.modelData.t === "m" ? (g.lib.onThisDay || []).slice(0, Math.max(1, Math.floor(list.width / 312))) : []
                            delegate: Item {
                                id: memo
                                required property var modelData
                                required property int index
                                width: 300; height: 196
                                readonly property var cover: memo.modelData.items[0]
                                Component.onCompleted: if (!g.lib.thumb(memo.cover).length) g.lib.need(memo.cover[0])
                                PhotosTile {
                                    anchors.fill: parent
                                    src: g.lib.thumb(memo.cover)
                                    radius: Theme.r3
                                    showMarks: false
                                    hovered: g.hoverMemory === memo.index
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: Theme.r3
                                    gradient: Gradient {
                                        GradientStop { position: 0.45; color: "transparent" }
                                        GradientStop { position: 1.0; color: Theme.soften(Theme.swaVoid, 0.82) }
                                    }
                                }
                                Column {
                                    anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: Theme.s5
                                    spacing: 2
                                    Text {
                                        text: qsTr("ON THIS DAY")
                                        color: Theme.soften(Theme.swaTextValue, 0.8)
                                        font.family: Theme.fUi; font.pixelSize: Theme.tMicro + 1; font.weight: Font.DemiBold
                                        font.letterSpacing: 1.4
                                        renderType: Theme.textCrisp
                                    }
                                    Text {
                                        text: memo.modelData.ago === 1 ? qsTr("1 year ago") : qsTr("%1 years ago").arg(memo.modelData.ago)
                                        color: Theme.swaTextValue
                                        font.family: Theme.fUiTitle; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
                                        renderType: Theme.textCrisp
                                    }
                                    Text {
                                        text: g.dayTitle(memo.cover[1]) + "  ·  " + g.countText(memo.modelData.items.length, 0)
                                        color: Theme.soften(Theme.swaTextValue, 0.82)
                                        font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                                        renderType: Theme.textCrisp
                                    }
                                }
                            }
                        }
                    }

                    // ── a row of pictures ──
                    Repeater {
                        model: rowItem.modelData.t === "r" ? rowItem.modelData.cells : []
                        delegate: PhotosTile {
                            id: tileD
                            required property var modelData
                            readonly property var it: g.items[tileD.modelData.i] || []
                            x: tileD.modelData.x
                            width: tileD.modelData.w
                            height: rowItem.modelData.ch
                            radius: g.mode === "days" ? Theme.r2 : Theme.r1
                            src: tileD.it.length ? g.lib.thumb(tileD.it) : ""
                            label: tileD.it.length ? String(tileD.it[0]).split("/").pop() : ""
                            video: tileD.it[4] === "video"
                            duration: tileD.it[5] || 0
                            fav: tileD.it[7] === 1
                            selected: tileD.it.length > 0 && g.lib.sel[tileD.it[0]] === true
                            hovered: g.hoverIndex === tileD.modelData.i
                            cursor: g.cursor === tileD.modelData.i && g.activeFocus
                            selecting: g.lib.selecting
                            Component.onCompleted: if (tileD.it.length && !tileD.src.length) g.lib.need(tileD.it[0])
                            onSrcChanged: if (tileD.it.length && !tileD.src.length) g.lib.need(tileD.it[0])
                        }
                    }

                    // ── a row of cards (Months / Years) ──
                    Repeater {
                        model: rowItem.modelData.t === "c" ? rowItem.modelData.cells : []
                        delegate: Item {
                            id: card
                            required property var modelData
                            readonly property bool isYear: card.modelData.k === "year"
                            readonly property var obj: card.isYear ? card.modelData.yr : card.modelData.m
                            readonly property var cover: (card.obj.cover && card.obj.cover.length) ? card.obj.cover[0] : null
                            x: card.modelData.x
                            width: card.modelData.w
                            height: card.modelData.h
                            Component.onCompleted: if (card.cover && !g.lib.thumb(card.cover).length) g.lib.need(card.cover[0])
                            PhotosTile {
                                anchors.fill: parent
                                src: card.cover ? g.lib.thumb(card.cover) : ""
                                radius: Theme.r3
                                showMarks: false
                                hovered: g.hoverCard === card.obj
                            }
                            // a second and third picture of the month along the right edge (Months only)
                            Column {
                                visible: !card.isYear && card.obj.cover.length > 2 && card.width > 220
                                anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Theme.s3
                                spacing: Theme.s2
                                Repeater {
                                    model: !card.isYear ? card.obj.cover.slice(1, 3) : []
                                    delegate: PhotosTile {
                                        required property var modelData
                                        width: Math.round(card.width * 0.24); height: width
                                        src: g.lib.thumb(modelData)
                                        radius: Theme.r1
                                        showMarks: false
                                        Component.onCompleted: if (!src.length) g.lib.need(modelData[0])
                                    }
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.r3
                                gradient: Gradient {
                                    GradientStop { position: 0.4; color: "transparent" }
                                    GradientStop { position: 1.0; color: Theme.soften(Theme.swaVoid, 0.85) }
                                }
                            }
                            Column {
                                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                anchors.margins: Theme.s5
                                spacing: 2
                                Text {
                                    text: card.isYear ? card.obj.y : g.ymTitle(card.obj.ym)
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUiTitle
                                    font.pixelSize: card.isYear ? Theme.tJumbo : Theme.tHead
                                    font.weight: Font.Bold
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: (card.obj.places && card.obj.places.length ? card.obj.places.join(" · ") + "   " : "")
                                          + g.countText(card.obj.n - (card.obj.videos || 0), card.obj.videos || 0)
                                    color: Theme.soften(Theme.swaTextValue, 0.82)
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption + 1
                                    renderType: Theme.textCrisp
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── the one mouse layer ──
    property var hoverCard: null
    property int hoverMemory: -1
    property real bandX0: 0
    property real bandY0: 0
    property real bandX1: 0
    property real bandY1: 0
    property bool banding: false
    property var bandBase: ({})
    property int pressIndex: -1
    property bool pressMoved: false
    property bool sweeping: false
    property bool sweepOn: true
    Item {
        id: dragProxy
        width: 1; height: 1
        property var paths: []
        Drag.active: false
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction
        Drag.mimeData: ({ "text/uri-list": dragProxy.paths.map(function (p) { return "file://" + encodeURI(p); }).join("\r\n") + "\r\n" })
    }
    MouseArea {
        id: ma
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: g.contentW
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        preventStealing: true
        cursorShape: g.hoverIndex >= 0 || g.hoverCard !== null || g.hoverMemory >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
        property real px: 0
        property real py: 0

        onPositionChanged: function (m) {
            var cy = m.y + list.contentY, h = g.hit(m.x, cy);
            g.hoverIndex = h.kind === "tile" ? h.index : -1;
            g.hoverCard = h.kind === "card" ? (h.cell.k === "year" ? h.cell.yr : h.cell.m) : null;
            g.hoverMemory = h.kind === "memory" ? h.index : -1;
            if (!(m.buttons & Qt.LeftButton)) return;
            var far = Math.abs(m.x - ma.px) + Math.abs(m.y - ma.py) > 8;
            if (!far && !g.banding && !g.sweeping) return;
            g.pressMoved = true;
            if (g.banding) {
                g.bandX1 = m.x; g.bandY1 = cy;
                if (m.y < 30) g.scrollBy(-18); else if (m.y > ma.height - 30) g.scrollBy(18);
                var ids = g.indexesIn(g.bandX0, g.bandY0, g.bandX1, g.bandY1), set = Object.assign({}, g.bandBase), n = 0;
                for (var i = 0; i < ids.length; i++) set[g.items[ids[i]][0]] = true;
                for (var k in set) n++;
                g.lib.sel = set; g.lib.selCount = n;
                return;
            }
            if (g.sweeping) {
                if (h.kind === "tile") g.lib.setSel([g.items[h.index][0]], g.sweepOn);
                if (m.y < 30) g.scrollBy(-18); else if (m.y > ma.height - 30) g.scrollBy(18);
                return;
            }
            if (g.pressIndex >= 0 && !dragProxy.Drag.active) {
                // drag the picture out (with the rest of the selection when it is part of one)
                var p = g.items[g.pressIndex][0];
                dragProxy.paths = g.lib.isSel(p) ? g.lib.selected() : [p];
                dragProxy.Drag.active = true;
            }
        }
        onExited: { g.hoverIndex = -1; g.hoverCard = null; g.hoverMemory = -1; }
        onPressed: function (m) {
            g.forceActiveFocus();
            ma.px = m.x; ma.py = m.y;
            g.pressMoved = false;
            var cy = m.y + list.contentY, h = g.hit(m.x, cy);
            if (m.button === Qt.RightButton) {
                var wp = ma.mapToItem(null, m.x, m.y);
                if (h.kind === "tile") {
                    if (!g.lib.isSel(g.items[h.index][0])) { g.lib.onlySel(g.items[h.index][0]); }
                    g.cursor = h.index;
                    g.context(g.libIndex(h.index), wp.x, wp.y);
                } else g.backgroundContext(wp.x, wp.y);
                return;
            }
            g.pressIndex = h.kind === "tile" ? h.index : -1;
            if (h.kind === "tile" && g.lib.selecting && !(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) {
                g.sweeping = true;
                g.sweepOn = !g.lib.isSel(g.items[h.index][0]);
                g.lib.setSel([g.items[h.index][0]], g.sweepOn);
                g.lib.anchorPath = g.items[h.index][0];
                g.cursor = h.index;
            } else if (h.kind === "none") {
                g.banding = true;
                g.bandX0 = g.bandX1 = m.x; g.bandY0 = g.bandY1 = cy;
                g.bandBase = (m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) ? Object.assign({}, g.lib.sel) : ({});
                if (!(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) g.lib.clearSel();
            }
        }
        onReleased: function (m) {
            dragProxy.Drag.active = false;
            var wasBand = g.banding, wasSweep = g.sweeping;
            g.banding = false; g.sweeping = false;
            if (m.button !== Qt.LeftButton || g.pressMoved || wasBand || wasSweep) return;
            var cy = m.y + list.contentY, h = g.hit(m.x, cy);
            if (h.kind === "tile") {
                var p = g.items[h.index][0];
                g.cursor = h.index;
                if (m.modifiers & Qt.ShiftModifier) g.lib.rangeTo(p);
                else if (m.modifiers & Qt.ControlModifier) g.lib.toggleSel(p);
                else if (!g.lib.selecting) g.lib.onlySel(p);      // a click selects; a double click (or Enter) opens
            } else if (h.kind === "card") {
                if (h.cell.k === "year") g.yearPicked(h.cell.yr.y); else g.monthPicked(h.cell.m.ym);
            } else if (h.kind === "memory") {
                g.memoryPicked(h.index);
            } else if (h.kind === "head" && h.select && g.rows[h.row].from !== undefined) {
                var ps = [], all = true;
                for (var q = g.rows[h.row].from; q < g.rows[h.row].to; q++) ps.push(g.items[q][0]);
                for (var i = 0; i < ps.length; i++) if (!g.lib.isSel(ps[i])) all = false;
                g.lib.setSel(ps, !all);
            }
        }
        onDoubleClicked: function (m) {
            var h = g.hit(m.x, m.y + list.contentY);
            if (h.kind === "tile" && !g.lib.selecting && !(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) g.openIndex(g.libIndex(h.index));
        }
        onWheel: function (w) {
            if (w.modifiers & Qt.ControlModifier) {
                g.tileZoom(w.angleDelta.y > 0 ? 1 : -1);
                return;
            }
            var dy = w.pixelDelta.y !== 0 ? -w.pixelDelta.y : -w.angleDelta.y * 0.9;
            g.scrollBy(dy);
        }
    }
    signal tileZoom(int dir)

    // ── keys ── (the library adds its own through `extraKey`: Delete, F, Ctrl+C …)
    property var extraKey: function (key, mods) { return false; }
    focus: true
    Keys.onPressed: function (e) { e.accepted = g.onKey(e.key, e.modifiers) || g.extraKey(e.key, e.modifiers); }
    function onKey(key, mods) {
        var shift = (mods & Qt.ShiftModifier) !== 0, ctrl = (mods & Qt.ControlModifier) !== 0;
        var n = (g.items || []).length;
        switch (key) {
        case Qt.Key_Left: g.moveCursor("left", shift); return true;
        case Qt.Key_Right: g.moveCursor("right", shift); return true;
        case Qt.Key_Up: g.moveCursor("up", shift); return true;
        case Qt.Key_Down: g.moveCursor("down", shift); return true;
        case Qt.Key_PageUp: g.moveCursor("pgup", shift); return true;
        case Qt.Key_PageDown: g.moveCursor("pgdn", shift); return true;
        case Qt.Key_Home: if (ctrl || !n) { list.contentY = 0; return true; } g.moveCursor("home", shift); return true;
        case Qt.Key_End: if (ctrl || !n) { list.contentY = g.maxY(); return true; } g.moveCursor("end", shift); return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (g.cursor >= 0 && g.cursor < n) { g.openIndex(g.libIndex(g.cursor)); return true; }
            return false;
        case Qt.Key_Space:
            if (g.cursor >= 0 && g.cursor < n) {
                if (g.lib.selecting || ctrl) g.lib.toggleSel(g.items[g.cursor][0]);
                else g.openIndex(g.libIndex(g.cursor));      // Space previews, as Quick Look does
                return true;
            }
            return false;
        case Qt.Key_A:
            if (ctrl) { g.lib.selectAll(); return true; }
            return false;
        case Qt.Key_Escape:
            if (g.lib.selCount > 0 || g.lib.selecting) { g.lib.clearSel(); g.lib.selecting = false; return true; }
            return false;
        }
        return false;
    }

    // the rubber band
    Rectangle {
        visible: g.banding && (Math.abs(g.bandX1 - g.bandX0) > 3 || Math.abs(g.bandY1 - g.bandY0) > 3)
        x: Math.min(g.bandX0, g.bandX1)
        y: Math.min(g.bandY0, g.bandY1) - list.contentY
        width: Math.abs(g.bandX1 - g.bandX0)
        height: Math.abs(g.bandY1 - g.bandY0)
        color: Theme.soften(Theme.swaAccFill, 0.14)
        border.width: 1
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.8)
        radius: 2
    }

    // ── the timeline scrubber: years down the right edge; drag or click to jump ──
    Item {
        id: scrub
        visible: g.scrubW > 0
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: g.scrubW
        readonly property var marks: g.marks
        readonly property real thumbF: g.totalH > list.height ? list.contentY / g.totalH : 0
        readonly property real thumbH: g.totalH > 0 ? Math.max(28, scrub.height * list.height / g.totalH) : scrub.height
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top; anchors.bottom: parent.bottom
            width: 1
            color: Theme.swaSeam(Theme.aRule)
        }
        Repeater {
            model: scrub.marks
            delegate: Text {
                required property var modelData
                required property int index
                // drop a label that would sit on the one above it
                visible: index === 0 || (modelData.f - scrub.marks[index - 1].f) * scrub.height > 16
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.min(scrub.height - height, modelData.f * scrub.height)
                textFormat: Text.PlainText
                text: modelData.label
                color: Theme.swaTextSoft
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tMicro + 1
                renderType: Theme.textCrisp
                Rectangle { anchors.fill: parent; anchors.margins: -2; z: -1; radius: 3; color: Theme.soften(Theme.swaVoid, 0.5) }
            }
        }
        SmoothRect {
            x: (scrub.width - width) / 2
            y: scrub.thumbF * scrub.height
            width: 6; height: scrub.thumbH
            radius: 3
            color: Theme.soften(Theme.swaAccFill, scrubMa.containsMouse || scrubMa.pressed ? 0.85 : 0.45)
        }
        // the month under the pointer, while hovering or dragging
        Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.88); SwaPool {}
            visible: scrubMa.containsMouse || scrubMa.pressed
            x: -width - Theme.s2
            y: Math.max(0, Math.min(scrub.height - height, scrubMa.mouseY - height / 2))
            width: tipText.implicitWidth + 2 * Theme.s4
            height: tipText.implicitHeight + 2 * Theme.s2
            radius: Theme.r1
            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.88)
            border.width: Theme.hair
            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.7)
            Text {
                id: tipText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: {
                    var cy = scrubMa.mouseY / Math.max(1, scrub.height) * g.totalH, ri = g.rowAtY(cy);
                    for (var i = ri; i >= 0; i--) {
                        var r = g.rows[i];
                        if (r && r.t === "r" && r.cells.length && g.items[r.cells[0].i]) return g.monthTitle(g.items[r.cells[0].i][1]);
                        if (r && r.t === "h") return r.title;
                    }
                    return "";
                }
                color: Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption + 1
                renderType: Theme.textCrisp
            }
        }
        MouseArea {
            id: scrubMa
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            function jump(my) { list.contentY = Math.max(0, Math.min(g.maxY(), my / Math.max(1, scrub.height) * g.totalH - list.height / 2)); }
            onPressed: function (m) { jump(m.y); }
            onPositionChanged: function (m) { if (pressed) jump(m.y); }
            onWheel: function (w) { g.scrollBy(w.pixelDelta.y !== 0 ? -w.pixelDelta.y : -w.angleDelta.y * 0.9); }
        }
    }
}
