// LayoutAudit.js — ALIGNMENT AND OVERFLOW, measured on what is DRAWN (lane 1, 2026-11-28).
//
// Why it exists: SetRow.layoutFaults() passed all 54 Settings pages while the owner's photo of
// Settings Home shows trailing items one row low, a caption over its card and the storage bar past
// its row. Its checks were true by construction: they tested the containers' anchoring formulas
// (a Row anchored to the row's centre "is centred", a text column sized to end before the trailing
// items "does not run under them", a one-line caption "is one line"), never where anything is painted.
//
// This module measures the painted result instead. Every VISIBLE DRAWN LEAF under the page is mapped
// into the page's coordinates with its PAINTED extent (a Text by paintedWidth / paintedHeight and its
// alignment, an Image by its painted size, a slab / disc / chip / control part by its box), cut by
// any clipping ancestor, and owned by the nearest row (SetRow, `isSetRow`) above it, or by none.
//   (a) a row's leaf must lie inside its own row's card;
//   (b) a row's leaf must not touch any other row's card;
//   (c) each trailing item (value, chip, control, chevron) must be centred on its OWN row;
//   (d) a leaf owned by no row (a section heading or summary chip, a card SetCard draws behind a
//       non-row child, an instrument face, a tip or popup) must not lie over a row's card: text and
//       pictures never, surfaces only when they are painted ABOVE the card (a background behind is fine).
// pending(): what is still arriving (placeholder text such as "Checking…" / "Measuring…", pictures and
// loaders still loading): an audit taken while anything is pending has not seen the real page; run it
// again once pending() is empty.
.pragma library

var EPS = 0.75;           // a fraction of a pixel of anti-aliasing is not a fault
var CENTRE_TOL = 1.5;     // trailing items: centre within 1.5 px of their row's centre
var _cache = { root: null, t: 0, data: null };

function _isText(it) { return it.lineCount !== undefined && it.elide !== undefined && it.paintedWidth !== undefined; }
function _isInput(it) { return it.cursorPosition !== undefined && it.contentWidth !== undefined; }
function _isImage(it) { return it.sourceSize !== undefined && it.fillMode !== undefined && it.paintedWidth !== undefined; }
function _isSlab(it) { return it.floorOn !== undefined && it.cornerRadius !== undefined; }
function _isLoader(it) { return it.sourceComponent !== undefined && it.status !== undefined && it.item !== undefined; }
function _isRow(it) { return it.isSetRow === true; }
function _drawsSelf(it) {
    // a Rectangle draws when it has a colour, a gradient or a border
    // (Qt's border pen is "width 1, black" by default and is NOT drawn until it is set; a pen left at that
    // default is not counted: round-3 verifier F4.2, a transparent Rectangle reported as drawn. QML cannot read
    // whether the pen was set, so a border SET to exactly 1 px of opaque black would be missed too: a known
    // limit of this check)
    if (it.border !== undefined && it.radius !== undefined && it.color !== undefined) {
        var b = it.border, defaultPen = b.width === 1 && b.color.r === 0 && b.color.g === 0 && b.color.b === 0 && b.color.a === 1;
        return (it.color.a > 0.004) || (b.width > 0 && b.color.a > 0.004 && !defaultPen) || (it.gradient !== undefined && it.gradient !== null);
    }
    if (it.fragmentShader !== undefined) return true;          // ShaderEffect
    if (it.renderTarget !== undefined) return true;            // Canvas
    if (it.containsMode !== undefined) return true;            // Shape
    return false;
}
function _kids(it) {
    var out = [], k = it.children;
    if (k) for (var i = 0; i < k.length; i++) out.push(k[i]);
    if (it.contentItem && it.contentItem !== it && out.indexOf(it.contentItem) < 0) out.push(it.contentItem);
    return out;
}
// the painted box of one item, in its own coordinates
function _paintBox(it) {
    if (_isText(it)) {
        var pw = it.paintedWidth, ph = it.paintedHeight;
        var ha = it.effectiveHorizontalAlignment !== undefined ? it.effectiveHorizontalAlignment : it.horizontalAlignment;
        var va = it.verticalAlignment;
        var x = (ha & 2) ? it.width - pw : ((ha & 4) ? (it.width - pw) / 2 : 0);
        var y = (va & 64) ? it.height - ph : ((va & 128) ? (it.height - ph) / 2 : 0);
        var tb = { x: x, y: y, w: pw, h: ph };
        // a Text with clip: true is cut at its own box by Qt (round-3 verifier F4.1)
        if (it.clip) tb = _inter(tb, { x: 0, y: 0, w: it.width, h: it.height }) || { x: 0, y: 0, w: 0, h: 0 };
        return tb;
    }
    if (it.containsMode !== undefined && it.boundingRect !== undefined && it.boundingRect !== null && it.boundingRect.width !== undefined) {
        // a Shape draws its paths, which can run far past its own box (round-3 verifier F4.3)
        var br = it.boundingRect, sb = (br.width > 0 || br.height > 0) ? { x: br.x, y: br.y, w: br.width, h: br.height }
                                                                     : { x: 0, y: 0, w: it.width, h: it.height };
        return it.clip ? (_inter(sb, { x: 0, y: 0, w: it.width, h: it.height }) || { x: 0, y: 0, w: 0, h: 0 }) : sb;
    }
    if (_isImage(it) && it.paintedWidth > 0)
        return { x: (it.width - it.paintedWidth) / 2, y: (it.height - it.paintedHeight) / 2, w: it.paintedWidth, h: it.paintedHeight };
    if (_isInput(it) && typeof it.positionToRectangle === "function") {
        // a TextInput / TextEdit paints its TEXT where the first and last characters are (a TextInput
        // scrolls its text sideways, a TextEdit wraps or runs on), not inside its own box (verifier r1, E1/E2)
        var n = String(it.text).length, a = it.positionToRectangle(0), b = it.positionToRectangle(n);
        var x0 = Math.min(a.x, b.x), x1 = Math.max(a.x + a.width, b.x + b.width);
        var y0 = Math.min(a.y, b.y), y1 = Math.max(a.y + a.height, b.y + b.height);
        if (it.contentWidth !== undefined) x1 = Math.max(x1, x0 + it.contentWidth);
        if (it.contentHeight !== undefined) y1 = Math.max(y1, y0 + it.contentHeight);
        var t = { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
        if (it.clip) t = _inter(t, { x: 0, y: 0, w: it.width, h: it.height }) || { x: 0, y: 0, w: 0, h: 0 };
        return t;
    }
    return { x: 0, y: 0, w: it.width, h: it.height };
}
// a box of `it` (in its own coordinates) mapped into `root` through EVERY transform on the way (scale,
// rotation, Scale / Translate transforms): the bounding box of its four mapped corners (verifier r1, E5)
function _mapBox(it, root, b) {
    var p = [it.mapToItem(root, b.x, b.y), it.mapToItem(root, b.x + b.w, b.y),
             it.mapToItem(root, b.x, b.y + b.h), it.mapToItem(root, b.x + b.w, b.y + b.h)];
    var x0 = Math.min(p[0].x, p[1].x, p[2].x, p[3].x), x1 = Math.max(p[0].x, p[1].x, p[2].x, p[3].x);
    var y0 = Math.min(p[0].y, p[1].y, p[2].y, p[3].y), y1 = Math.max(p[0].y, p[1].y, p[2].y, p[3].y);
    return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
}
function _desc(it) {
    if (_isText(it)) return "text '" + String(it.text).substring(0, 32) + "'";
    if (_isImage(it)) return "picture";
    if (_isSlab(it)) return "card";
    var s = String(it), k = s.indexOf("(");
    return (k > 0 ? s.substring(0, k) : s).replace(/_QMLTYPE_\d+/, "").replace(/_QML_\d+/, "").replace(/^QQuick/, "");
}
function _inter(a, b) {
    var x0 = Math.max(a.x, b.x), y0 = Math.max(a.y, b.y), x1 = Math.min(a.x + a.w, b.x + b.w), y1 = Math.min(a.y + a.h, b.y + b.h);
    return (x1 - x0 > EPS && y1 - y0 > EPS) ? { x: x0, y: y0, w: x1 - x0, h: y1 - y0 } : null;
}
function _outside(a, card) {
    return a.x < card.x - EPS || a.y < card.y - EPS || a.x + a.w > card.x + card.w + EPS || a.y + a.h > card.y + card.h + EPS;
}
// does item a paint above item b? (Qt paints siblings by z, then in child order)
function _chain(it) { var c = []; while (it) { c.unshift(it); it = it.parent; } return c; }
function _above(a, b) {
    var A = _chain(a), B = _chain(b), i = 0;
    while (i < A.length && i < B.length && A[i] === B[i]) i++;
    if (i >= A.length) return false;           // a is an ancestor of b: drawn below it
    if (i >= B.length) return true;            // b is an ancestor of a: a is drawn on it
    var ca = A[i], cb = B[i];
    if (ca.z !== cb.z) return ca.z > cb.z;
    var k = ca.parent ? ca.parent.children : [];
    for (var j = 0; j < k.length; j++) { if (k[j] === ca) return false; if (k[j] === cb) return true; }
    return false;
}
function _r(v) { return Math.round(v); }
function _box(b) { return _r(b.x) + "," + _r(b.y) + " " + _r(b.w) + "x" + _r(b.h); }

// Walk the page once: rows (their cards, clipped) and drawn leaves (painted boxes, clipped, owner row)
function collect(root) {
    var now = Date.now();
    if (_cache.root === root && now - _cache.t < 300 && _cache.data) return _cache.data;
    var rows = [], leaves = [], pend = [], seen = new Set();
    function walk(it, clip, owner, depth) {
        if (!it || depth > 60 || !it.visible || it.opacity <= 0.004 || seen.has(it)) return;
        seen.add(it);
        if (it.width <= 0 && it.height <= 0 && _kids(it).length === 0) return;
        var me = _mapBox(it, root, { x: 0, y: 0, w: it.width, h: it.height });
        if (_isRow(it)) {                         // a row of 0 px still owns what it draws (a height that did not resolve)
            var card = clip ? _inter(me, clip) : me;
            owner = { item: it, card: me, vis: card, title: String(it.title || "(untitled)") };
            rows.push(owner);
        }
        if (_isLoader(it) && it.status === 2) pend.push({ owner: owner, what: "a part still loading" });
        if (_isImage(it) && it.status === 2) pend.push({ owner: owner, what: "a picture still loading" });
        // an open row tooltip: pending for the row it belongs to (it lives on the window layer, under no row)
        if (it.ownerRow !== undefined && it.ownerRow !== null && it.shown === true)
            pend.push({ owner: owner, row: it.ownerRow, what: "a tooltip is open (take the audit with the pointer away)" });
        if (_isText(it) && /^\s*(…|\.\.\.)\s*$|^(Checking|Measuring|Loading|Scanning|Reading|Looking|Searching|Waiting|Probing|Counting)\b/.test(String(it.text)))
            pend.push({ owner: owner, what: "placeholder '" + String(it.text).substring(0, 32) + "'" });
        var kids = _kids(it);
        var leaf = _isText(it) || _isInput(it) || _isImage(it) || _isSlab(it);
        if (leaf || (_drawsSelf(it) && it.width > 0 && it.height > 0)) {
            var raw = _mapBox(it, root, _paintBox(it));
            var b = clip ? _inter(raw, clip) : raw;
            // `box` is what is visible (cut by clipping ancestors); `raw` the whole painted extent, which the
            // centring test uses against the whole card, so a row cut by the viewport is judged on one extent
            if (b && b.w > 0 && b.h > 0)
                leaves.push({ item: it, box: b, raw: raw, owner: owner, content: _isText(it) || _isInput(it) || _isImage(it), desc: _desc(it) });
        }
        var c = clip;
        if (_isSlab(it)) {
            // a slab is ONE surface (its glow, rim and seam are its own and drawn by design past nothing
            // a row owns); what was put IN it (`content`, the default property) is walked like any child
            var con = it.content, ci;
            if (it.clip) c = c ? _inter(c, me) : me;
            if (con) for (ci = 0; ci < con.length; ci++) if (con[ci] && con[ci].visible !== undefined) walk(con[ci], c, owner, depth + 1);
            return;
        }
        if (it.clip) c = c ? _inter(c, me) : me;
        if (it.clip && !c) return;                // clipped away entirely
        for (var i = 0; i < kids.length; i++) walk(kids[i], c, owner, depth + 1);
    }
    walk(root, null, null, 0);
    _cache = { root: root, t: now, data: { rows: rows, leaves: leaves, pending: pend } };
    return _cache.data;
}
function pageRoot(it) { var r = it; while (r && r.parent) r = r.parent; return r; }

// faults of ONE row (a), (b), (c) and the (d) faults that land on it; tail = the row's trailing Row
function rowFaults(row, tail, root) {
    var D = collect(root || pageRoot(row)), f = [], me = null, i, j;
    for (i = 0; i < D.rows.length; i++) if (D.rows[i].item === row) { me = D.rows[i]; break; }
    if (!me) return "";
    var card = me.card, told = [];
    if (card.h < 1) {
        var parts = 0;
        for (i = 0; i < D.leaves.length; i++) if (D.leaves[i].owner === me && D.leaves[i].item !== row) parts++;
        if (parts > 0) f.push("this row is " + _r(card.h) + " px high (its height did not resolve) and draws " + parts + " parts");
    }
    function under(it) { for (var p = it.parent; p; p = p.parent) if (told.indexOf(p) >= 0) return true; return false; }
    for (i = 0; i < D.leaves.length; i++) {
        var L = D.leaves[i];
        if (under(L.item)) continue;      // a part of something already reported (a chip's dot and word)
        if (L.owner === me) {
            var bad = false;
            if (_outside(L.box, card)) { f.push(L.desc + " is drawn outside its row's card (" + _box(L.box) + " vs card " + _box(card) + ")"); bad = true; }
            for (j = 0; j < D.rows.length; j++) {
                var R = D.rows[j];
                if (R === me || !R.vis) continue;
                if (_inter(L.box, R.vis)) { f.push(L.desc + " lies over the card of '" + R.title + "'"); bad = true; }
            }
            if (bad) told.push(L.item);
        } else if (L.owner !== me && me.vis) {
            if (L.owner !== null && L.owner !== undefined) {
                // another row's part over THIS card: said here too, so the fault is seen even when the
                // row that draws it is never audited itself (Settings' audit skips rows of 0 px)
                if (me.vis.h > 0.5 && _inter(L.box, me.vis)) {
                    f.push(L.desc + " of the row '" + L.owner.title + "' lies over this row's card");
                    told.push(L.item);
                }
                continue;
            }
            if (!_inter(L.box, me.vis)) continue;
            // painted ABOVE the card it covers (a heading, a chip, a popup, a face), or a TEXT hidden under
            // it; a surface or a picture behind the card (the page ground, the wallpaper) is not a fault
            var up = _above(L.item, row);
            if (up || _isText(L.item)) {
                f.push(L.desc + " (not part of any row) lies " + (up ? "over" : "hidden under") + " this row's card at " + _box(_inter(L.box, me.vis)));
                told.push(L.item);
            }
        }
    }
    // (c) each trailing item, by what it draws, centred on THIS row
    if (tail && tail.visible) {
        var mid = card.y + card.h / 2, kids = tail.children;
        for (i = 0; i < kids.length; i++) {
            var k = kids[i];
            if (!k.visible || k.width <= 0) continue;
            var u = null;
            for (j = 0; j < D.leaves.length; j++) {
                var it = D.leaves[j].item, p = it, under = false;
                if (it.castShadow === true) continue;     // a cast shadow falls off-centre by design (RosePearl)
                while (p) { if (p === k) { under = true; break; } p = p.parent; }
                if (!under) continue;
                var b = D.leaves[j].raw;        // the unclipped extent, as the card (verifier r1: cut rows)
                u = u ? { x: Math.min(u.x, b.x), y: Math.min(u.y, b.y), w: Math.max(u.x + u.w, b.x + b.w) - Math.min(u.x, b.x),
                          h: Math.max(u.y + u.h, b.y + b.h) - Math.min(u.y, b.y) } : { x: b.x, y: b.y, w: b.w, h: b.h };
            }
            if (u && Math.abs((u.y + u.h / 2) - mid) > CENTRE_TOL)
                f.push("trailing " + _desc(k) + " is centred at " + _r(u.y + u.h / 2 - card.y) + ", its row's centre is " + _r(card.h / 2));
        }
    }
    // one fault per wording (a text painted outside the card is also over the next card: both are said)
    return f.filter(function (v, n) { return f.indexOf(v) === n; }).join("; ");
}
// what is still arriving in one row, or on the whole page (row = null)
function pending(root, row) {
    var D = collect(root), out = [];
    for (var i = 0; i < D.pending.length; i++) {
        var P = D.pending[i], of = P.row ? P.row : (P.owner ? P.owner.item : null);
        if (row && of !== row) continue;
        out.push((P.row ? String(P.row.title || "(untitled)") + ": " : P.owner ? P.owner.title + ": " : "") + P.what);
    }
    return out;
}
// THE PAGE: every row's faults, plus what no row owns (headings, summary chips, the cards SetCard draws
// behind non-row children, instrument faces, popups) over any row, plus what is pending.
function page(root) {
    _cache.root = null;   // a fresh walk
    var D = collect(root), faults = [], i, j;
    for (i = 0; i < D.rows.length; i++) {
        var r = D.rows[i], own = rowFaults(r.item, r.item.layoutTail !== undefined ? r.item.layoutTail : null, root);
        if (own !== "") faults.push(r.title + ": " + own);
    }
    for (i = 0; i < D.rows.length; i++)
        for (j = i + 1; j < D.rows.length; j++) {
            var A = D.rows[i], B = D.rows[j];
            if (A.vis && B.vis && _inter(A.vis, B.vis)) faults.push(A.title + " overlaps " + B.title);
        }
    return { rows: D.rows.length, leaves: D.leaves.length, faults: faults, pending: pending(root, null) };
}
