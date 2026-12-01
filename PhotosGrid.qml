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
    property real totalH: 0
    property var rowOf: []                // item index -> row index

    // ── dates ──
    readonly property var dayNames: [qsTr("Sunday"), qsTr("Monday"), qsTr("Tuesday"), qsTr("Wednesday"), qsTr("Thursday"), qsTr("Friday"), qsTr("Saturday")]
    readonly property var monthNames: [qsTr("January"), qsTr("February"), qsTr("March"), qsTr("April"), qsTr("May"), qsTr("June"),
                                       qsTr("July"), qsTr("August"), qsTr("September"), qsTr("October"), qsTr("November"), qsTr("December")]
    function dayKey(t) { var d = new Date(t * 1000); return d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate(); }
    function monthKey(t) { var d = new Date(t * 1000); return d.getFullYear() * 100 + d.getMonth() + 1; }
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
        } else {
            // the memories strip ("On this day") leads the library's Days view
            var mem = g.lib.onThisDay || [];
            if (g.mode === "days" && g.lib.section === "all" && !g.lib.query.length && mem.length)
                push({ t: "m", h: 214 });
            var headers = g.mode === "days" || g.mode === "all";
            if (g.mode === "plain" && g.lib.section === "dupes") headers = true;
            var gi = 0;
            while (gi < items.length) {
                // one group: a day, a month, a duplicate set, or everything (plain)
                var start = gi, key;
                if (g.mode === "days") key = g.dayKey(items[gi][1]);
                else if (g.mode === "all") key = g.monthKey(items[gi][1]);
                else if (g.lib.section === "dupes") key = items[gi][12] + "x" + items[gi][2] + "x" + items[gi][3];
                else key = 0;
                var ge = gi + 1;
                while (ge < items.length) {
                    var k2 = g.mode === "days" ? g.dayKey(items[ge][1]) : g.mode === "all" ? g.monthKey(items[ge][1])
                           : g.lib.section === "dupes" ? items[ge][12] + "x" + items[ge][2] + "x" + items[ge][3] : 0;
                    if (k2 !== key) break;
                    ge++;
                }
                if (headers) {
                    var nv = 0, places = [], paths = [];
                    for (var a = start; a < ge; a++) {
                        if (items[a][4] === "video") nv++;
                        var town = items[a][8];
                        if (town && places.indexOf(town) < 0 && places.length < 3) places.push(town);
                        paths.push(items[a][0]);
                    }
                    var title = g.mode === "days" ? g.dayTitle(items[start][1])
                              : g.mode === "all" ? g.monthTitle(items[start][1])
                              : qsTr("%1 identical copies").arg(ge - start);
                    push({ t: "h", h: g.headH, title: title, sub: places.join(" · "), count: g.countText(ge - start - nv, nv),
                           from: start, to: ge, paths: paths });
                }
                if (g.mode === "days") {
                    // justified rows
                    var target = g.tile, row = [], sum = 0;
                    function emit(h, last) {
                        var x = 0, cells2 = [];
                        for (var r = 0; r < row.length; r++) {
                            var w = (r === row.length - 1 && !last) ? W - x : Math.round(row[r].ar * h);
                            cells2.push({ i: row[r].i, x: x, w: w });
                            rowOf[row[r].i] = out.length;
                            x += w + gap;
                        }
                        push({ t: "r", h: Math.round(h) + gap, ch: Math.round(h), cells: cells2 });
                        row = []; sum = 0;
                    }
                    for (var b = start; b < ge; b++) {
                        var iw = items[b][2], ih = items[b][3];
                        var ar = (iw > 0 && ih > 0) ? Math.max(0.5, Math.min(2.6, iw / ih)) : 1;
                        row.push({ i: b, ar: ar });
                        sum += ar;
                        var need = sum * target + gap * (row.length - 1);
                        if (need >= W) emit(Math.min(target * 1.6, (W - gap * (row.length - 1)) / sum), false);
                    }
                    if (row.length) emit(target, true);
                } else {
                    var cols2 = Math.max(2, Math.round((W + gap) / (g.tile + gap)));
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
                gi = ge;
            }
        }
        g.rowOf = rowOf;
        g.rows = out;
        g.totalH = y;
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
        var n = (g.lib.items || []).length;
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
            if (!g.lib.anchorPath.length) g.lib.anchorPath = g.lib.items[cur][0];
            var a = g.lib.indexOf(g.lib.anchorPath), lo = Math.min(a, next), hi = Math.max(a, next), ps = [];
            for (var i = lo; i <= hi; i++) ps.push(g.lib.items[i][0]);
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
                var d = new Date(g.lib.items[r.from][1] * 1000);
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
        model: g.rows
        cacheBuffer: 900
        reuseItems: false
        boundsBehavior: Flickable.StopAtBounds
        delegate: Item {
            id: rowItem
            required property var modelData
            required property int index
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
                        text: rowItem.modelData.title || ""
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: rowItem.modelData.big ? Theme.tDisplay : (g.mode === "all" ? Theme.tHead : Theme.tTitle)
                        font.weight: Font.DemiBold
                        renderType: Theme.textCrisp
                    }
                    Text {
                        anchors.baseline: parent.children[0].baseline
                        text: rowItem.modelData.sub || ""
                        color: Theme.textMuted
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
                        color: Theme.textDim
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tLabel
                        renderType: Theme.textCrisp
                    }
                    Text {
                        visible: rowItem.modelData.paths !== undefined && (g.lib.selecting || g.lib.selCount > 0 || headHover.containsMouse)
                        readonly property bool all: {
                            var ps = rowItem.modelData.paths || [];
                            for (var i = 0; i < ps.length; i++) if (g.lib.sel[ps[i]] !== true) return false;
                            return ps.length > 0;
                        }
                        text: all ? qsTr("Deselect") : qsTr("Select")
                        color: Theme.accent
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
                                GradientStop { position: 1.0; color: Theme.soften(Theme.void_, 0.82) }
                            }
                        }
                        Column {
                            anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: Theme.s5
                            spacing: 2
                            Text {
                                text: qsTr("ON THIS DAY")
                                color: Theme.soften(Theme.text, 0.8)
                                font.family: Theme.fUi; font.pixelSize: Theme.tMicro + 1; font.weight: Font.DemiBold
                                font.letterSpacing: 1.4
                                renderType: Theme.textCrisp
                            }
                            Text {
                                text: memo.modelData.ago === 1 ? qsTr("1 year ago") : qsTr("%1 years ago").arg(memo.modelData.ago)
                                color: Theme.text
                                font.family: Theme.fUiTitle; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
                                renderType: Theme.textCrisp
                            }
                            Text {
                                text: g.dayTitle(memo.cover[1]) + "  ·  " + g.countText(memo.modelData.items.length, 0)
                                color: Theme.soften(Theme.text, 0.82)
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
                    readonly property var it: g.lib.items[tileD.modelData.i] || []
                    x: tileD.modelData.x
                    width: tileD.modelData.w
                    height: rowItem.modelData.ch
                    radius: g.mode === "days" ? Theme.r2 : Theme.r1
                    src: tileD.it.length ? g.lib.thumb(tileD.it) : ""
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
                            GradientStop { position: 1.0; color: Theme.soften(Theme.void_, 0.85) }
                        }
                    }
                    Column {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        anchors.margins: Theme.s5
                        spacing: 2
                        Text {
                            text: card.isYear ? card.obj.y : g.ymTitle(card.obj.ym)
                            color: Theme.text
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
                            color: Theme.soften(Theme.text, 0.82)
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption + 1
                            renderType: Theme.textCrisp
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
                for (var i = 0; i < ids.length; i++) set[g.lib.items[ids[i]][0]] = true;
                for (var k in set) n++;
                g.lib.sel = set; g.lib.selCount = n;
                return;
            }
            if (g.sweeping) {
                if (h.kind === "tile") g.lib.setSel([g.lib.items[h.index][0]], g.sweepOn);
                if (m.y < 30) g.scrollBy(-18); else if (m.y > ma.height - 30) g.scrollBy(18);
                return;
            }
            if (g.pressIndex >= 0 && !dragProxy.Drag.active) {
                // drag the picture out (with the rest of the selection when it is part of one)
                var p = g.lib.items[g.pressIndex][0];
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
                    if (!g.lib.isSel(g.lib.items[h.index][0])) { g.lib.onlySel(g.lib.items[h.index][0]); }
                    g.cursor = h.index;
                    g.context(h.index, wp.x, wp.y);
                } else g.backgroundContext(wp.x, wp.y);
                return;
            }
            g.pressIndex = h.kind === "tile" ? h.index : -1;
            if (h.kind === "tile" && g.lib.selecting && !(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) {
                g.sweeping = true;
                g.sweepOn = !g.lib.isSel(g.lib.items[h.index][0]);
                g.lib.setSel([g.lib.items[h.index][0]], g.sweepOn);
                g.lib.anchorPath = g.lib.items[h.index][0];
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
                var p = g.lib.items[h.index][0];
                g.cursor = h.index;
                if (m.modifiers & Qt.ShiftModifier) g.lib.rangeTo(p);
                else if (m.modifiers & Qt.ControlModifier) g.lib.toggleSel(p);
                else if (!g.lib.selecting) g.lib.onlySel(p);      // a click selects; a double click (or Enter) opens
            } else if (h.kind === "card") {
                if (h.cell.k === "year") g.yearPicked(h.cell.yr.y); else g.monthPicked(h.cell.m.ym);
            } else if (h.kind === "memory") {
                g.memoryPicked(h.index);
            } else if (h.kind === "head" && h.select && g.rows[h.row].paths) {
                var ps = g.rows[h.row].paths, all = true;
                for (var i = 0; i < ps.length; i++) if (!g.lib.isSel(ps[i])) all = false;
                g.lib.setSel(ps, !all);
            }
        }
        onDoubleClicked: function (m) {
            var h = g.hit(m.x, m.y + list.contentY);
            if (h.kind === "tile" && !g.lib.selecting && !(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) g.openIndex(h.index);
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
        var n = (g.lib.items || []).length;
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
            if (g.cursor >= 0 && g.cursor < n) { g.openIndex(g.cursor); return true; }
            return false;
        case Qt.Key_Space:
            if (g.cursor >= 0 && g.cursor < n) {
                if (g.lib.selecting || ctrl) g.lib.toggleSel(g.lib.items[g.cursor][0]);
                else g.openIndex(g.cursor);              // Space previews, as Quick Look does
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
        color: Theme.soften(Theme.accent, 0.14)
        border.width: 1
        border.color: Theme.soften(Theme.accent, 0.8)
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
        readonly property var marks: {
            var out = [], last = "";
            if (g.totalH <= 0) return out;
            for (var i = 0; i < g.rows.length; i++) {
                var r = g.rows[i], label = "";
                if (r.t === "h" && r.from !== undefined && g.lib.items[r.from]) label = String(new Date(g.lib.items[r.from][1] * 1000).getFullYear());
                else if (r.t === "h" && r.big) label = r.title;
                else if (r.t === "c" && r.cells.length && r.cells[0].k === "year") label = r.cells[0].yr.y;
                if (label.length && label !== last) { out.push({ label: label, f: r.y / g.totalH }); last = label; }
            }
            return out;
        }
        readonly property real thumbF: g.totalH > list.height ? list.contentY / g.totalH : 0
        readonly property real thumbH: g.totalH > 0 ? Math.max(28, scrub.height * list.height / g.totalH) : scrub.height
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top; anchors.bottom: parent.bottom
            width: 1
            color: Theme.soften(Theme.lookSeam, Theme.aRule)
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
                text: modelData.label
                color: Theme.textMuted
                font.family: Theme.fNum
                font.pixelSize: Theme.tMicro + 1
                renderType: Theme.textCrisp
                Rectangle { anchors.fill: parent; anchors.margins: -2; z: -1; radius: 3; color: Theme.soften(Theme.void_, 0.5) }
            }
        }
        SmoothRect {
            x: (scrub.width - width) / 2
            y: scrub.thumbF * scrub.height
            width: 6; height: scrub.thumbH
            radius: 3
            color: Theme.soften(Theme.accent, scrubMa.containsMouse || scrubMa.pressed ? 0.85 : 0.45)
        }
        // the month under the pointer, while hovering or dragging
        Rectangle {
            visible: scrubMa.containsMouse || scrubMa.pressed
            x: -width - Theme.s2
            y: Math.max(0, Math.min(scrub.height - height, scrubMa.mouseY - height / 2))
            width: tipText.implicitWidth + 2 * Theme.s4
            height: tipText.implicitHeight + 2 * Theme.s2
            radius: Theme.r1
            color: Theme.soften(Theme.void_, 0.88)
            border.width: Theme.hair
            border.color: Theme.soften(Theme.lookSeam, 0.7)
            Text {
                id: tipText
                anchors.centerIn: parent
                text: {
                    var cy = scrubMa.mouseY / Math.max(1, scrub.height) * g.totalH, ri = g.rowAtY(cy);
                    for (var i = ri; i >= 0; i--) {
                        var r = g.rows[i];
                        if (r && r.t === "r" && r.cells.length && g.lib.items[r.cells[0].i]) return g.monthTitle(g.lib.items[r.cells[0].i][1]);
                        if (r && r.t === "h") return r.title;
                    }
                    return "";
                }
                color: Theme.text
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
