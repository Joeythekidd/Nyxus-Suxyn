pragma ComponentBehavior: Bound
// Nyxus Suxyn — READER · the PDF stage.
//
// Pages are pictures poppler draws (reader-io.py renderset), shown in a ListView so a 900-page
// document only ever holds the pages near the view. Three layouts, as Evince / Preview have them:
//   scroll   one continuous column of pages
//   single   one page at a time; the wheel past its edge turns the page
//   spread   two pages side by side (the cover alone first, as a printed book opens)
// The page picture is drawn at the screen's real pixel density (Theme.dpr) so text is sharp.
//
// TEXT ON A PICTURE. pdftotext -bbox-layout gives every word's box, so the page can be selected
// word by word (drag, double-click a word), copied, highlighted and searched with the matches
// drawn where they are. Boxes are kept 0..1 of the UNROTATED page; `disp()` turns them with the
// page and `undisp()` turns a pointer back.
import Quickshell
import Quickshell.Io
import QtQuick
import "ReaderPalette.js" as Pal

Item {
    id: pv

    // ── inputs (Reader.qml owns the state) ─────────────────────────────────────────────────
    property string io: ""
    property string path: ""
    property string pw: ""              // a protected PDF's password (environment, never argv)
    property int pages: 0
    property real baseW: 612
    property real baseH: 792
    property var sizes: []              // per-page [w, h] in points, or [] when every page is baseW x baseH
    property int rot: 0
    property string zoom: "width"       // width | page | custom
    property real zoomMul: 1.0          // custom: times the fit-width size
    property string layout: "scroll"    // scroll | single | spread
    property bool spreadCover: true
    property string tone: "none"        // none | sepia | night (the backend filters the picture)
    property var highlights: []
    property int hlRev: 0
    property var hits: []               // find: [{page, rects}]
    property int hitAt: -1
    property int page: 1
    property var formFields: []         // fillable AcroForm fields (reader-io forms)
    property var formVals: ({})         // id -> the value typed so far
    property bool formMode: false
    signal formEdit(var f, var v)

    signal pageSeen(int n)
    signal contextAt(int n, real gx, real gy, var info)
    signal highlightTapped(var h, real gx, real gy)
    signal wantFullscreen()
    signal zoomRequest(real mul)        // pinch / Ctrl+wheel: a new custom zoom (times fit width)
    signal flipRequest(int dir)         // single layout: the wheel went past the page's edge

    // ── geometry ─────────────────────────────────────────────────────────────────────────────
    readonly property int gap: pv.layout === "spread" ? Theme.s3 : Theme.s6
    readonly property int margin: Theme.s6
    function rawSize(n) {
        return (pv.sizes && pv.sizes.length >= n && pv.sizes[n - 1]) ? pv.sizes[n - 1] : [pv.baseW, pv.baseH];
    }
    function ptW(n) { var s = pv.rawSize(n); return (pv.rot % 180) ? s[1] : s[0]; }
    function ptH(n) { var s = pv.rawSize(n); return (pv.rot % 180) ? s[0] : s[1]; }
    readonly property var rows: {
        var r = [], n = pv.pages, i = 1;
        if (pv.layout === "spread") {
            if (pv.spreadCover && n > 0) { r.push([1]); i = 2; }
            for (; i <= n; i += 2) r.push(i + 1 <= n ? [i, i + 1] : [i]);
        } else {
            for (i = 1; i <= n; i++) r.push([i]);
        }
        return r;
    }
    function rowOf(n) {
        if (pv.layout !== "spread") return Math.max(0, n - 1);
        if (pv.spreadCover) return n <= 1 ? 0 : Math.floor(n / 2);
        return Math.floor((n - 1) / 2);
    }
    // the widest row and the tallest page, in points: what "fit" fits
    readonly property var ref: {
        var w = 0, h = 0, per = pv.layout === "spread" ? 2 : 1;
        var lim = Math.min(pv.pages, 400);          // a mixed 5000-page file does not stall the UI
        for (var i = 1; i <= lim; i++) { w = Math.max(w, pv.ptW(i)); h = Math.max(h, pv.ptH(i)); }
        if (lim === 0) { w = pv.baseW; h = pv.baseH; }
        return { w: w * per, h: h, per: per };
    }
    readonly property real fitWidthScale: Math.max(0.05,
        (Math.max(120, lv.width - 2 * pv.margin) - pv.gap * (pv.ref.per - 1)) / Math.max(1, pv.ref.w))
    readonly property real fitPageScale: Math.min(pv.fitWidthScale,
        Math.max(120, lv.height - 2 * pv.margin) / Math.max(1, pv.ref.h))
    readonly property real scale: {
        var s = pv.zoom === "page" ? pv.fitPageScale
              : pv.zoom === "custom" ? pv.fitWidthScale * pv.zoomMul : pv.fitWidthScale;
        return Math.max(0.25, Math.min(s, 6));
    }
    readonly property real zoomPct: pv.scale * 100            // 100 % = 72 dpi = the page's real size
    // the picture is drawn for the screen's pixels; rounded so a resize does not re-render each pixel
    readonly property int wantDpi: Math.max(48, Math.min(432, Math.round(72 * pv.scale * Theme.dpr / 12) * 12))
    property int dpi: 0
    Timer { id: settle; interval: 160; onTriggered: pv.dpi = pv.wantDpi }
    onWantDpiChanged: if (pv.dpi === 0) pv.dpi = pv.wantDpi; else settle.restart()
    readonly property string renderKey: pv.path + "|" + pv.dpi + "|" + pv.rot + "|" + pv.tone
    onRenderKeyChanged: { pv.want = ({}); pv.flight = ({}); pv.rev++; }
    readonly property color paperColor: Pal.pagePaper[pv.tone] || Pal.pagePaper.none

    // ── page pictures ───────────────────────────────────────────────────────────────────────────
    property var ready: ({})            // renderKey/n -> file
    property var last: ({})             // n -> the latest picture of any size (shown while a sharper one is made)
    property var want: ({})
    property var flight: ({})
    property int rev: 0
    function src(n, rv) {
        var k = pv.renderKey + "/" + n;
        if (pv.ready[k]) return "file://" + pv.ready[k];
        var l = pv.last[pv.path + "|" + pv.rot + "|" + pv.tone + "/" + n];
        return l ? "file://" + l : "";
    }
    function need(n) {
        if (!pv.path.length || n < 1 || n > pv.pages || pv.dpi <= 0) return;
        var k = pv.renderKey + "/" + n;
        if (pv.ready[k] || pv.flight[n]) return;
        pv.want[n] = true;
        kick.restart();
    }
    Timer { id: kick; interval: 20; onTriggered: pv.flush() }
    function flush() {
        if (renderProc.running) return;
        var list = Object.keys(pv.want).map(Number);
        if (!list.length) return;
        var cur = pv.page;
        list.sort(function (a, b) { return Math.abs(a - cur) - Math.abs(b - cur); });
        list = list.slice(0, 3);
        for (var i = 0; i < list.length; i++) { delete pv.want[list[i]]; pv.flight[list[i]] = true; }
        renderProc.key = pv.renderKey;
        renderProc.command = ["python3", pv.io, "renderset", pv.path, String(pv.dpi), String(pv.rot), pv.tone, list.join(",")];
        renderProc.running = true;
    }
    Process {
        id: renderProc
        property string key: ""
        environment: ({ READER_PW: pv.pw })
        stdout: StdioCollector {
            onStreamFinished: {
                var j = {};
                try { j = JSON.parse(String(this.text)); } catch (e) { j = {}; }
                if (renderProc.key === pv.renderKey) {
                    var r = pv.ready, l = pv.last, got = j.pages || [];
                    for (var i = 0; i < got.length; i++) {
                        var f = j.dir + "/p" + got[i] + ".png";
                        r[pv.renderKey + "/" + got[i]] = f;
                        l[pv.path + "|" + pv.rot + "|" + pv.tone + "/" + got[i]] = f;
                        delete pv.flight[got[i]];
                    }
                    pv.flight = ({});
                    pv.rev++;
                }
                Qt.callLater(pv.flush);
            }
        }
    }

    // ── words: selecting, copying, highlighting ────────────────────────────────────────────────
    property var words: ({})            // n -> [[x, y, w, h, text, line], ...]
    property var wordsWant: []
    property int wordsRev: 0
    function needWords(n) {
        if (pv.words[n] !== undefined || pv.wordsWant.indexOf(n) >= 0) return;
        pv.wordsWant.push(n);
        Qt.callLater(pv.wordsNext);
    }
    function wordsNext() {
        if (wordsProc.running || !pv.wordsWant.length) return;
        var n = pv.wordsWant.shift();
        wordsProc.n = n;
        wordsProc.command = ["python3", pv.io, "words", pv.path, String(n)];
        wordsProc.running = true;
    }
    Process {
        id: wordsProc
        property int n: 0
        environment: ({ READER_PW: pv.pw })
        stdout: StdioCollector {
            onStreamFinished: {
                var w = [];
                try { w = JSON.parse(String(this.text)).words || []; } catch (e) { w = []; }
                pv.words[wordsProc.n] = w;
                pv.wordsRev++;
                if (pv.sel.page === wordsProc.n && pv.pendingPress) pv.pressResolve();
                Qt.callLater(pv.wordsNext);
            }
        }
    }
    onPathChanged: { pv.words = ({}); pv.wordsWant = []; pv.ready = ({}); pv.last = ({}); pv.clearSel(); }

    // display <-> page coordinates (0..1), for the four turns
    function disp(r) {
        var x = r[0], y = r[1], w = r[2], h = r[3];
        switch (pv.rot) {
        case 90: return [1 - (y + h), x, h, w];
        case 180: return [1 - (x + w), 1 - (y + h), w, h];
        case 270: return [y, 1 - (x + w), h, w];
        }
        return [x, y, w, h];
    }
    function undisp(u, v) {
        switch (pv.rot) {
        case 90: return [v, 1 - u];
        case 180: return [1 - u, 1 - v];
        case 270: return [1 - v, u];
        }
        return [u, v];
    }
    function wordAt(n, x, y, strict) {
        var ws = pv.words[n];
        if (!ws || !ws.length) return -1;
        var best = -1, bd = 1e9;
        for (var i = 0; i < ws.length; i++) {
            var w = ws[i];
            var dx = Math.max(0, w[0] - x, x - (w[0] + w[2]));
            var dy = Math.max(0, w[1] - y, y - (w[1] + w[3]));
            if (dx === 0 && dy === 0) return i;
            var d = dy * 6 + dx;
            if (d < bd) { bd = d; best = i; }
        }
        return strict ? -1 : best;
    }
    function rectsOf(n, a, b) {
        var ws = pv.words[n] || [], out = [], line = -1;
        for (var i = Math.max(0, a); i <= Math.min(b, ws.length - 1); i++) {
            var w = ws[i];
            if (out.length && w[5] === line) {
                var r = out[out.length - 1];
                var x1 = Math.max(r[0] + r[2], w[0] + w[2]), y1 = Math.max(r[1] + r[3], w[1] + w[3]);
                r[0] = Math.min(r[0], w[0]); r[1] = Math.min(r[1], w[1]);
                r[2] = x1 - r[0]; r[3] = y1 - r[1];
            } else {
                out.push([w[0], w[1], w[2], w[3]]);
                line = w[5];
            }
        }
        return out;
    }
    function textOf(n, a, b) {
        var ws = pv.words[n] || [], s = "", line = -1;
        for (var i = Math.max(0, a); i <= Math.min(b, ws.length - 1); i++) {
            if (s.length) s += (ws[i][5] === line) ? " " : "\n";
            s += ws[i][4];
            line = ws[i][5];
        }
        return s.replace(/-\n(?=[a-z])/g, "");
    }

    // ── selection ───────────────────────────────────────────────────────────────────────────────
    property var sel: ({ page: 0, a: -1, b: -1 })
    property bool pendingPress: false
    property real pressX: 0
    property real pressY: 0
    readonly property bool hasSel: pv.sel.page > 0 && pv.sel.a >= 0
    readonly property var selRange: pv.hasSel ? [Math.min(pv.sel.a, pv.sel.b), Math.max(pv.sel.a, pv.sel.b)] : [-1, -1]
    readonly property string selText: pv.hasSel ? pv.textOf(pv.sel.page, pv.selRange[0], pv.selRange[1]) : ""
    function clearSel() { pv.sel = ({ page: 0, a: -1, b: -1 }); }
    function pressResolve() {
        pv.pendingPress = false;
        var i = pv.wordAt(pv.sel.page, pv.pressX, pv.pressY, false);
        pv.sel = ({ page: pv.sel.page, a: i, b: i, live: false });
    }
    function selectWord(n, x, y) {
        var i = pv.wordAt(n, x, y, true);
        if (i < 0) return false;
        pv.sel = ({ page: n, a: i, b: i, live: true });
        return true;
    }
    function selectPage(n) {
        var ws = pv.words[n] || [];
        if (!ws.length) { pv.needWords(n); return false; }
        pv.sel = ({ page: n, a: 0, b: ws.length - 1, live: true });
        return true;
    }
    function highlightAt(n, x, y) {
        for (var i = pv.highlights.length - 1; i >= 0; i--) {
            var h = pv.highlights[i];
            if (h.page !== n || !h.rects) continue;
            for (var j = 0; j < h.rects.length; j++) {
                var r = h.rects[j];
                if (x >= r[0] - 0.003 && x <= r[0] + r[2] + 0.003 && y >= r[1] - 0.003 && y <= r[1] + r[3] + 0.003)
                    return h;
            }
        }
        return null;
    }

    // ── moving around ───────────────────────────────────────────────────────────────────────────
    property int curRow: 0                   // single layout: the row on show
    property bool quiet: false               // a move we made ourselves: do not report it back
    function rowTopY(row) {
        // every row's height is known, so the position is arithmetic (works before delegates exist)
        var y = 0;
        for (var i = 0; i < row && i < pv.rows.length; i++) y += pv.rowH(i) + pv.gap;
        return y;
    }
    function rowH(row) {
        var r = pv.rows[row] || [], h = 0;
        for (var i = 0; i < r.length; i++) h = Math.max(h, pv.ptH(r[i]) * pv.scale);
        return h;
    }
    function rowW(row) {
        var r = pv.rows[row] || [], w = 0;
        for (var i = 0; i < r.length; i++) w += pv.ptW(r[i]) * pv.scale;
        return w + pv.gap * Math.max(0, r.length - 1);
    }
    readonly property real widestRow: {
        var w = 0;
        for (var i = 0; i < Math.min(pv.rows.length, 400); i++) w = Math.max(w, pv.rowW(i));
        return w;
    }
    function show(n, fracY) {
        if (pv.pages <= 0) return;
        var row = pv.rowOf(Math.max(1, Math.min(n, pv.pages)));
        pv.quiet = true;
        if (pv.layout === "single") {
            pv.curRow = row;
            lv.contentY = -lv.topMargin;
        } else {
            var y = pv.rowTopY(row) - lv.topMargin;
            if (fracY !== undefined && fracY > 0) y += fracY * pv.rowH(row) - lv.height * 0.3;
            lv.contentY = Math.max(-lv.topMargin, Math.min(y, Math.max(-lv.topMargin, lv.contentHeight - lv.height + lv.bottomMargin)));
        }
        Qt.callLater(function () { pv.quiet = false; });
    }
    // bring a box (find match, highlight) into view
    function reveal(n, r) {
        var d = pv.disp(r);
        if (pv.layout === "single") {
            pv.curRow = pv.rowOf(n);
            Qt.callLater(function () {
                var y = d[1] * pv.ptH(n) * pv.scale - lv.height * 0.35;
                lv.contentY = Math.max(-lv.topMargin, Math.min(y, lv.contentHeight - lv.height + lv.bottomMargin));
            });
        } else {
            pv.show(n, d[1]);
        }
    }
    function scrollBy(dy) {
        var top = -lv.topMargin, bottom = Math.max(top, lv.contentHeight - lv.height + lv.bottomMargin);
        if (pv.layout === "single") {
            if (dy > 0 && lv.contentY >= bottom - 1) { pv.flipRequest(1); return; }
            if (dy < 0 && lv.contentY <= top + 1) { pv.flipRequest(-1); return; }
        }
        lv.contentY = Math.max(top, Math.min(bottom, lv.contentY + dy));
    }
    function landAtBottom() {
        Qt.callLater(function () { lv.contentY = Math.max(-lv.topMargin, lv.contentHeight - lv.height + lv.bottomMargin); });
    }
    function trackPage() {
        if (pv.quiet || pv.layout === "single" || !pv.rows.length) return;
        var y = lv.contentY + lv.topMargin + lv.height * 0.3, acc = 0;
        for (var i = 0; i < pv.rows.length; i++) {
            acc += pv.rowH(i) + pv.gap;
            if (acc > y) {
                var r = pv.rows[i];
                var n = (pv.page >= r[0] && pv.page <= r[r.length - 1]) ? pv.page : r[0];
                if (n !== pv.page) pv.pageSeen(n);
                return;
            }
        }
    }
    // zoom keeps the reading position: the same fraction of the document stays at the top
    property real keepFrac: -1
    onScaleChanged: {
        if (pv.keepFrac >= 0) {
            var f = pv.keepFrac;
            Qt.callLater(function () { lv.contentY = f * lv.contentHeight - lv.topMargin; });
        }
    }
    function noteFrac() { pv.keepFrac = lv.contentHeight > 0 ? (lv.contentY + lv.topMargin) / lv.contentHeight : -1; }
    onZoomChanged: pv.noteFrac()
    onZoomMulChanged: pv.noteFrac()

    // ── the desk ────────────────────────────────────────────────────────────────────────────────
    ListView {
        id: lv
        anchors.fill: parent
        clip: true
        model: pv.layout === "single" ? (pv.pages > 0 ? 1 : 0) : pv.rows.length
        spacing: pv.gap
        topMargin: pv.margin
        bottomMargin: pv.margin
        cacheBuffer: Math.max(400, height * 1.5)
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalAndVerticalFlick
        contentWidth: Math.max(width, pv.widestRow + 2 * pv.margin)
        reuseItems: false
        onContentYChanged: Qt.callLater(pv.trackPage)
        onWidthChanged: if (contentX > contentWidth - width) contentX = Math.max(0, contentWidth - width)
        delegate: Item {
            id: rowItem
            required property int index
            readonly property int row: pv.layout === "single" ? pv.curRow : rowItem.index
            readonly property var inRow: pv.rows[rowItem.row] || []
            width: lv.contentWidth
            height: pv.rowH(rowItem.row)
            Row {
                x: Math.max(pv.margin, (lv.contentWidth - pv.rowW(rowItem.row)) / 2)
                spacing: pv.gap
                Repeater {
                    model: rowItem.inRow
                    delegate: PdfPage { }
                }
            }
        }
    }
    ScrollRail {
        flick: lv
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
    }
    // wheel: Ctrl zooms; in the single layout, past the page's edge the page turns.
    // Back / forward mouse buttons are the Reader's history (it gets them through `flipRequest(0)`).
    MouseArea {
        anchors.fill: lv
        acceptedButtons: Qt.NoButton
        onWheel: function (e) {
            if (e.modifiers & Qt.ControlModifier) {
                var cur = pv.scale / Math.max(0.01, pv.fitWidthScale);
                pv.zoomRequest(cur * Math.pow(1.0015, e.angleDelta.y));
                e.accepted = true;
                return;
            }
            if (pv.layout === "single") {
                var top = -lv.topMargin, bottom = Math.max(top, lv.contentHeight - lv.height + lv.bottomMargin);
                var down = e.angleDelta.y < 0;
                if (!flipGuard.running && ((down && lv.contentY >= bottom - 1) || (!down && lv.contentY <= top + 1))) {
                    pv.flipRequest(down ? 1 : -1);
                    flipGuard.restart();
                    e.accepted = true;
                    return;
                }
            }
            e.accepted = false;
        }
    }
    Timer { id: flipGuard; interval: 380 }
    PinchHandler {
        target: null
        property real base: 1
        onActiveChanged: if (active) base = pv.scale / Math.max(0.01, pv.fitWidthScale)
        onActiveScaleChanged: if (active) pv.zoomRequest(base * activeScale)
    }

    // ── one page ────────────────────────────────────────────────────────────────────────────────
    component PdfPage: Item {
        id: pg
        required property int modelData
        readonly property int n: pg.modelData
        width: pv.ptW(pg.n) * pv.scale
        height: pv.ptH(pg.n) * pv.scale
        Component.onCompleted: pv.need(pg.n)
        Connections {
            target: pv
            function onRenderKeyChanged() { pv.need(pg.n); }
        }
        // contact shadow + paper
        Rectangle {
            anchors.fill: parent
            anchors.margins: -2
            anchors.topMargin: -1
            anchors.bottomMargin: -4
            radius: 3
            color: Pal.paperShadow
            opacity: 0.45
        }
        Rectangle { anchors.fill: parent; color: pv.paperColor }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            visible: pic.status !== Image.Ready
            textFormat: Text.PlainText
            text: String(pg.n)
            color: pv.tone === "night" ? Pal.pageNum.dark : Pal.pageNum.light
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Math.max(12, Math.min(40, pg.width / 10))
        }
        Image {
            id: pic
            anchors.fill: parent
            source: pv.src(pg.n, pv.rev)
            asynchronous: true
            cache: false
            smooth: true
            mipmap: true
            retainWhileLoading: true
        }
        // highlights
        Repeater {
            model: { pv.hlRev; return pv.highlights.filter(function (h) { return h.page === pg.n && h.rects; }); }
            delegate: Item {
                id: hl
                required property var modelData
                anchors.fill: parent
                Repeater {
                    model: hl.modelData.rects
                    delegate: Rectangle {
                        required property var modelData
                        readonly property var d: pv.disp(modelData)
                        x: d[0] * pg.width - 1; y: d[1] * pg.height - 1
                        width: d[2] * pg.width + 2; height: d[3] * pg.height + 2
                        radius: 2
                        color: (Pal.marks[hl.modelData.color] || Pal.marks.yellow).fill
                        opacity: pv.tone === "night" ? 0.36 : 0.42
                    }
                }
                // a note on a highlight shows a small mark in the margin
                Rectangle {
                    visible: !!(hl.modelData.note && hl.modelData.note.length) && hl.modelData.rects.length > 0
                    readonly property var d: pv.disp(hl.modelData.rects[0] || [0, 0, 0, 0])
                    x: Math.max(3, Math.min(10, d[0] * pg.width - 14)); y: d[1] * pg.height + d[3] * pg.height / 2 - 4
                    width: 8; height: 8; radius: 4
                    color: (Pal.marks[hl.modelData.color] || Pal.marks.yellow).fill
                    border.width: 1
                    border.color: Theme.mxBleed ? "transparent" : Pal.paperShadow
                }
            }
        }
        // find matches: all in teal, the current one in copper
        Repeater {
            model: pv.hits.length ? pv.hitsOn(pg.n) : []
            delegate: Rectangle {
                required property var modelData
                readonly property var d: pv.disp(modelData.r)
                x: d[0] * pg.width - 2; y: d[1] * pg.height - 1
                width: d[2] * pg.width + 4; height: d[3] * pg.height + 2
                radius: 2
                color: modelData.now ? Pal.findNow : Pal.findAll
                opacity: modelData.now ? 0.45 : 0.25
                border.width: modelData.now ? 1.5 : 0
                border.color: Theme.mxBleed ? "transparent" : Pal.findNow
            }
        }
        // the selection
        Repeater {
            model: (pv.hasSel && pv.sel.page === pg.n) ? pv.rectsOf(pg.n, pv.selRange[0], pv.selRange[1]) : []
            delegate: Rectangle {
                required property var modelData
                readonly property var d: pv.disp(modelData)
                x: d[0] * pg.width - 1; y: d[1] * pg.height - 1
                width: d[2] * pg.width + 2; height: d[3] * pg.height + 2
                color: Theme.swaIcePrime
                opacity: 0.32
            }
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            preventStealing: true
            hoverEnabled: true
            property bool moved: false
            property real mx: 0
            property real my: 0
            property real cx: 0
            property real cy: 0
            cursorShape: pressedButtons & Qt.MiddleButton ? Qt.ClosedHandCursor
                       : (overWord ? Qt.IBeamCursor : Qt.ArrowCursor)
            property bool overWord: false
            function norm(px, py) { return pv.undisp(px / pg.width, py / pg.height); }
            onPositionChanged: function (e) {
                if (pressedButtons & Qt.MiddleButton) {
                    lv.contentX = Math.max(0, Math.min(lv.contentWidth - lv.width, cx - (e.x - mx)));
                    lv.contentY = Math.max(-lv.topMargin, Math.min(lv.contentHeight - lv.height + lv.bottomMargin, cy - (e.y - my)));
                    return;
                }
                var p = norm(e.x, e.y);
                if (!pressed) {
                    if (pv.words[pg.n] === undefined) pv.needWords(pg.n);
                    overWord = pv.wordAt(pg.n, p[0], p[1], true) >= 0;
                    return;
                }
                if (!(pressedButtons & Qt.LeftButton)) return;
                if (Math.abs(e.x - mx) + Math.abs(e.y - my) > 4) moved = true;
                if (!moved || pv.sel.page !== pg.n) return;
                var i = pv.wordAt(pg.n, p[0], p[1], false);
                if (i >= 0) pv.sel = ({ page: pg.n, a: pv.sel.a < 0 ? i : pv.sel.a, b: i, live: true });
                // drag past the edge: scroll the desk
                var gy = mapToItem(lv, e.x, e.y).y;
                if (gy > lv.height - 24) edgeScroll.dir = 1;
                else if (gy < 24) edgeScroll.dir = -1;
                else edgeScroll.dir = 0;
            }
            onPressed: function (e) {
                mx = e.x; my = e.y; moved = false;
                cx = lv.contentX; cy = lv.contentY;
                if (e.button !== Qt.LeftButton) return;
                pv.takeFocus();
                var p = norm(e.x, e.y);
                pv.pressX = p[0]; pv.pressY = p[1];
                if (e.modifiers & Qt.ShiftModifier && pv.hasSel && pv.sel.page === pg.n) {
                    var k = pv.wordAt(pg.n, p[0], p[1], false);
                    if (k >= 0) pv.sel = ({ page: pg.n, a: pv.sel.a, b: k, live: true });
                    moved = true;
                    return;
                }
                pv.sel = ({ page: pg.n, a: -1, b: -1 });
                if (pv.words[pg.n] === undefined) { pv.pendingPress = true; pv.needWords(pg.n); }
                else pv.pressResolve();
            }
            onReleased: function (e) {
                edgeScroll.dir = 0;
                if (e.button === Qt.LeftButton && !moved) {
                    var p = norm(e.x, e.y);
                    pv.clearSel();
                    var h = pv.highlightAt(pg.n, p[0], p[1]);
                    if (h) {
                        var g = mapToItem(null, e.x, e.y);
                        pv.highlightTapped(h, g.x, g.y);
                    }
                }
            }
            onDoubleClicked: function (e) {
                if (e.button !== Qt.LeftButton) return;
                var p = norm(e.x, e.y);
                if (!pv.selectWord(pg.n, p[0], p[1])) pv.wantFullscreen();
                moved = true;
            }
            onClicked: function (e) {
                if (e.button !== Qt.RightButton) return;
                var p = norm(e.x, e.y);
                var g = mapToItem(null, e.x, e.y);
                pv.contextAt(pg.n, g.x, g.y, {
                    word: pv.wordAt(pg.n, p[0], p[1], true),
                    highlight: pv.highlightAt(pg.n, p[0], p[1]),
                    inSel: pv.hasSel && pv.sel.page === pg.n
                });
            }
        }
        // fillable form fields: drawn over the page, editable while form mode is on
        Repeater {
            model: pv.formFields.length ? pv.formFields.filter(function (f) { return f.page === pg.n; }) : []
            delegate: Item {
                id: ff
                required property var modelData
                readonly property var f: ff.modelData
                readonly property var d: pv.disp(ff.f.rect)
                readonly property var val: { var v = pv.formVals[ff.f.id]; return v === undefined ? ff.f.value : v; }
                readonly property bool live: pv.formMode && !ff.f.ro
                x: d[0] * pg.width; y: d[1] * pg.height
                width: d[2] * pg.width; height: d[3] * pg.height
                property bool open: false
                // the page picture already shows the saved values; only a field being filled (or changed and
                // not yet saved) is drawn over it, on an opaque ground so the old value does not show through
                readonly property bool edited: pv.formVals[ff.f.id] !== undefined
                visible: ff.live || ff.edited
                Rectangle {
                    anchors.fill: parent
                    radius: 2
                    color: Qt.tint(pv.paperColor, Qt.alpha(Theme.swaIcePrime, inp.activeFocus ? 0.28 : 0.16))
                    border.width: ff.live ? 1 : 0
                    border.color: Theme.mxBleed ? Theme.swaRing(inp.activeFocus ? Theme.swaIcePrime : Qt.alpha(Theme.swaIcePrime, 0.6)) : inp.activeFocus ? Theme.swaIcePrime : Qt.alpha(Theme.swaIcePrime, 0.6)
                }
                // text
                // field-rest-ok: a PDF form field is drawn ON the page: it carries its own 1 px ring (border.width: ff.live) and is a document control, not a shell field
                TextInput {
                    renderType: Theme.textCrisp
                    id: inp
                    visible: ff.f.type === "text"
                    anchors.fill: parent
                    anchors.leftMargin: 3; anchors.rightMargin: 3
                    verticalAlignment: ff.f.multi ? TextInput.AlignTop : TextInput.AlignVCenter
                    readOnly: !ff.live
                    enabled: ff.live
                    text: ff.f.type === "text" ? String(ff.val) : ""
                    echoMode: ff.f.password ? TextInput.Password : TextInput.Normal
                    maximumLength: ff.f.maxlen > 0 ? ff.f.maxlen : 32767
                    color: pv.tone === "night" ? Pal.formInk.dark : Pal.formInk.light
                    selectionColor: Theme.swaIcePrime
                    font.family: Theme.fUi
                    font.pixelSize: Math.max(8, Math.min(ff.height * 0.62, 28))
                    clip: true
                    onTextEdited: pv.formEdit(ff.f, inp.text)
                    onActiveFocusChanged: if (!activeFocus && !pv.formMode) pv.focusWanted()
                }
                // check / radio
                Item {
                    visible: ff.f.type === "check" || ff.f.type === "radio"
                    anchors.fill: parent
                    Rectangle {
                        visible: ff.val === true
                        anchors.centerIn: parent
                        width: ff.f.type === "radio" ? Math.min(parent.width, parent.height) * 0.5 : Math.min(parent.width, parent.height) * 0.7
                        height: width
                        radius: ff.f.type === "radio" ? width / 2 : 2
                        color: Theme.swaIcePrime
                    }
                    TapHandler {
                        enabled: ff.live
                        onTapped: pv.formEdit(ff.f, ff.f.type === "radio" ? true : !(ff.val === true))
                    }
                }
                // combo / list: shows the value; a tap opens the choices
                Item {
                    visible: ff.f.type === "combo" || ff.f.type === "list"
                    anchors.fill: parent
                    Text {
                        anchors.fill: parent; anchors.leftMargin: 4; anchors.rightMargin: 14
                        verticalAlignment: Text.AlignVCenter
                        textFormat: Text.PlainText
                        text: String(ff.val)
                        elide: Text.ElideRight
                        color: pv.tone === "night" ? Pal.formInk.dark : Pal.formInk.light
                        font.family: Theme.fUi
                        font.pixelSize: Math.max(8, Math.min(ff.height * 0.62, 28))
                        renderType: Theme.textCrisp
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: ff.live
                        anchors.right: parent.right; anchors.rightMargin: 3; anchors.verticalCenter: parent.verticalCenter
                        text: "\u25BE"
                        color: Theme.swaIcePrime
                        font.pixelSize: Math.max(8, ff.height * 0.5)
                    }
                    TapHandler { enabled: ff.live; onTapped: ff.open = !ff.open }
                }
                Rectangle {
                    visible: ff.open && ff.live
                    z: 50
                    y: ff.height + 2
                    width: Math.max(ff.width, 120)
                    height: ch.implicitHeight + 8
                    radius: 4
                    color: Theme.swaTokenAccentDeep
                    border.width: 1
                    border.color: Theme.mxBleed ? "transparent" : Theme.swaIcePrime
                    Column {
                        id: ch
                        x: 4; y: 4; width: parent.width - 8
                        Repeater {
                            model: ff.f.items || []
                            delegate: Rectangle {
                                id: opt
                                required property string modelData
                                width: ch.width; height: 24; radius: 3
                                color: oh.hovered ? Qt.alpha(Theme.swaIcePrime, 0.25) : "transparent"
                                Text {
                                    x: 6; anchors.verticalCenter: parent.verticalCenter
                                    textFormat: Text.PlainText
                                    text: opt.modelData
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                                    renderType: Theme.textCrisp
                                }
                                HoverHandler { id: oh }
                                TapHandler { onTapped: { pv.formEdit(ff.f, opt.modelData); ff.open = false; } }
                            }
                        }
                    }
                }
            }
        }
    }
    Timer {
        id: edgeScroll
        property int dir: 0
        interval: 30
        repeat: true
        running: dir !== 0
        onTriggered: lv.contentY = Math.max(-lv.topMargin, Math.min(lv.contentHeight - lv.height + lv.bottomMargin, lv.contentY + dir * 18))
    }
    signal focusWanted()
    function takeFocus() { pv.focusWanted(); }
    // the hits on one page, with which one is current
    function hitsOn(n) {
        var out = [];
        for (var i = 0; i < pv.hits.length; i++) {
            var h = pv.hits[i];
            if (h.page !== n) continue;
            for (var j = 0; j < (h.rects || []).length; j++) out.push({ r: h.rects[j], now: i === pv.hitAt });
        }
        return out;
    }
    // what the status line and the sidebar need
    readonly property real atFrac: lv.contentHeight > lv.height ? Math.max(0, Math.min(1, (lv.contentY + lv.topMargin) / Math.max(1, lv.contentHeight - lv.height))) : 0
}
