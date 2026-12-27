.pragma library
// ShotDoc — the annotation document of the Screenshot editor, as plain functions over plain objects.
// An annotation is one object; the document is an array of them (paint order = array order).
//
//   pen / hl     { type, pts:[x0,y0,x1,y1,...], color, w }
//   line / arrow { type, x1,y1,x2,y2, color, w }
//   rect/ellipse { type, x1,y1,x2,y2, color, w, fill }
//   step         { type, x,y, n, color, w }
//   text         { type, x,y, text, size, color, bg, w,h }       (w,h = measured by the editor)
//   blur / pixel { type, x1,y1,x2,y2, amount }
//
// The Photos editor's markup (PhotoEditMarkup.qml) uses the same document and adds, without changing the above:
//   ink / marker / high { type, s:[x,y,w, x,y,w, ...], color }   fitted ink: fitStroke() of what the hand drew
//                                                                 (pen: lively width; marker: one broad width; high: a
//                                                                 see-through highlighter)
//   hide         { type, x1,y1,x2,y2, rot }                      the picture under it is destroyed when saved
//   stamp        { type, x1,y1,x2,y2, name, svg, color, rot }      one of the house's own signs, as SVG
//   step may carry `r` (its own radius); text may carry `a` (0..1, a see-through watermark).
//   rect, ellipse, text, hide may carry `rot` (radians, about the middle of the box); text may carry `plate`.
// What viewer-io.py writes into the saved picture is drawn from these same numbers (PhotoEditCore.py marks()).
//
// COLOUR: PALETTE is CONTENT, not interface. These are the ink an annotation is drawn in on a picture of
// someone's screen, so they do not follow the look (grammar §9c4: one named content palette, never themed).
var PALETTE = [
    { id: "red",    name: "Red",    value: "#FF3B30" },
    { id: "orange", name: "Orange", value: "#FF9500" },
    { id: "yellow", name: "Yellow", value: "#FFD60A" },
    { id: "green",  name: "Green",  value: "#34C759" },
    { id: "cyan",   name: "Cyan",   value: "#32D4E6" },
    { id: "blue",   name: "Blue",   value: "#2F7BFF" },
    { id: "purple", name: "Purple", value: "#AF52DE" },
    { id: "pink",   name: "Pink",   value: "#FF5FA2" },
    { id: "white",  name: "White",  value: "#FFFFFF" },
    { id: "black",  name: "Black",  value: "#101114" }
];

function isBox(t) { return t === "rect" || t === "ellipse" || t === "blur" || t === "pixel" || t === "hide" || t === "stamp"; }
function isLine(t) { return t === "line" || t === "arrow"; }
function isFree(t) { return t === "pen" || t === "hl"; }
function isInk(t) { return t !== "text" && t !== "blur" && t !== "pixel" && t !== "hide" && t !== "stamp"; }
function isFit(t) { return t === "ink" || t === "marker" || t === "high"; }
function turns(t) { return t === "rect" || t === "ellipse" || t === "text" || t === "hide" || t === "stamp"; }

function luma(hex) {
    var h = String(hex).replace("#", "");
    var r = parseInt(h.substr(0, 2), 16), g = parseInt(h.substr(2, 2), 16), b = parseInt(h.substr(4, 2), 16);
    return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
}
function contrast(hex) { return luma(hex) > 0.6 ? "#101114" : "#FFFFFF"; }

function normalize(it) {
    if (!isBox(it.type)) return it;
    var a = Math.min(it.x1, it.x2), b = Math.max(it.x1, it.x2);
    var c = Math.min(it.y1, it.y2), d = Math.max(it.y1, it.y2);
    it.x1 = a; it.x2 = b; it.y1 = c; it.y2 = d;
    return it;
}

function stepRadius(it) { return it.r || 11 + it.w * 1.6; }          // the Photos editor gives a step its own radius

function bbox(it) {
    var t = it.type, r;
    if (isFit(t)) {
        var ax = 1e9, ay = 1e9, bx = -1e9, by = -1e9;
        for (var j = 0; j + 2 < it.s.length; j += 3) {
            var hw = it.s[j + 2] / 2;
            ax = Math.min(ax, it.s[j] - hw); bx = Math.max(bx, it.s[j] + hw);
            ay = Math.min(ay, it.s[j + 1] - hw); by = Math.max(by, it.s[j + 1] + hw);
        }
        return { x: ax, y: ay, w: bx - ax, h: by - ay };
    }
    if (isFree(t)) {
        var minx = 1e9, miny = 1e9, maxx = -1e9, maxy = -1e9;
        for (var i = 0; i + 1 < it.pts.length; i += 2) {
            minx = Math.min(minx, it.pts[i]); maxx = Math.max(maxx, it.pts[i]);
            miny = Math.min(miny, it.pts[i + 1]); maxy = Math.max(maxy, it.pts[i + 1]);
        }
        var p = (t === "hl" ? it.w * 1.6 : it.w / 2);
        return { x: minx - p, y: miny - p, w: maxx - minx + 2 * p, h: maxy - miny + 2 * p };
    }
    if (isLine(t) || isBox(t)) {
        var x = Math.min(it.x1, it.x2), y = Math.min(it.y1, it.y2);
        var pad = isBox(t) && t !== "rect" && t !== "ellipse" ? 0 : it.w / 2 + (t === "arrow" ? it.w * 1.5 : 0);
        if (it.rot && isBox(t)) pad = 0;          // a turned box: the box itself (its frame is drawn turned)
        return { x: x - pad, y: y - pad, w: Math.abs(it.x2 - it.x1) + 2 * pad, h: Math.abs(it.y2 - it.y1) + 2 * pad };
    }
    if (t === "step") { r = stepRadius(it); return { x: it.x - r, y: it.y - r, w: 2 * r, h: 2 * r }; }
    if (t === "text") return { x: it.x, y: it.y, w: it.w || 20, h: it.h || 20 };
    return { x: 0, y: 0, w: 0, h: 0 };
}

function dist2seg(px, py, ax, ay, bx, by) {
    var dx = bx - ax, dy = by - ay, l2 = dx * dx + dy * dy;
    var t = l2 === 0 ? 0 : Math.max(0, Math.min(1, ((px - ax) * dx + (py - ay) * dy) / l2));
    var qx = ax + t * dx, qy = ay + t * dy;
    return Math.sqrt((px - qx) * (px - qx) + (py - qy) * (py - qy));
}

function hit(it, x, y, tol) {
    var t = it.type;
    if (it.rot) { var u = unturn(it, x, y); x = u.x; y = u.y; }
    if (isFit(t)) {
        if (it.s.length === 3) return Math.hypot(x - it.s[0], y - it.s[1]) <= it.s[2] / 2 + tol;
        for (var k = 0; k + 5 < it.s.length; k += 3)
            if (dist2seg(x, y, it.s[k], it.s[k + 1], it.s[k + 3], it.s[k + 4]) <= Math.max(it.s[k + 2], it.s[k + 5]) / 2 + tol) return true;
        return false;
    }
    if (isFree(t)) {
        var r = (t === "hl" ? it.w * 1.6 : it.w / 2) + tol;
        if (it.pts.length === 2) return Math.hypot(x - it.pts[0], y - it.pts[1]) <= r;
        for (var i = 0; i + 3 < it.pts.length; i += 2)
            if (dist2seg(x, y, it.pts[i], it.pts[i + 1], it.pts[i + 2], it.pts[i + 3]) <= r) return true;
        return false;
    }
    if (isLine(t)) return dist2seg(x, y, it.x1, it.y1, it.x2, it.y2) <= it.w / 2 + tol + (t === "arrow" ? 3 : 0);
    if (t === "rect") {
        var n = { x1: Math.min(it.x1, it.x2), x2: Math.max(it.x1, it.x2), y1: Math.min(it.y1, it.y2), y2: Math.max(it.y1, it.y2) };
        var inside = x >= n.x1 && x <= n.x2 && y >= n.y1 && y <= n.y2;
        if (it.fill) return inside;
        var e = it.w / 2 + tol;
        return inside && (x - n.x1 <= e || n.x2 - x <= e || y - n.y1 <= e || n.y2 - y <= e);
    }
    if (t === "ellipse") {
        var cx = (it.x1 + it.x2) / 2, cy = (it.y1 + it.y2) / 2;
        var rx = Math.abs(it.x2 - it.x1) / 2 + 0.001, ry = Math.abs(it.y2 - it.y1) / 2 + 0.001;
        var q = Math.sqrt(((x - cx) / rx) * ((x - cx) / rx) + ((y - cy) / ry) * ((y - cy) / ry));
        if (it.fill) return q <= 1 + tol / Math.min(rx, ry);
        return Math.abs(q - 1) <= (it.w / 2 + tol) / Math.min(rx, ry);
    }
    if (t === "blur" || t === "pixel" || t === "hide" || t === "stamp")
        return x >= Math.min(it.x1, it.x2) && x <= Math.max(it.x1, it.x2) && y >= Math.min(it.y1, it.y2) && y <= Math.max(it.y1, it.y2);
    if (t === "step") return Math.hypot(x - it.x, y - it.y) <= stepRadius(it) + tol;
    if (t === "text") { var b = bbox(it); return x >= b.x - tol && x <= b.x + b.w + tol && y >= b.y - tol && y <= b.y + b.h + tol; }
    return false;
}

function topHit(items, x, y, tol) {
    for (var i = items.length - 1; i >= 0; i--) if (hit(items[i], x, y, tol)) return i;
    return -1;
}

function moveBy(it, dx, dy) {
    var t = it.type;
    if (isFit(t)) { for (var j = 0; j < it.s.length; j += 3) { it.s[j] += dx; it.s[j + 1] += dy; } return; }
    if (isFree(t)) { for (var i = 0; i < it.pts.length; i += 2) { it.pts[i] += dx; it.pts[i + 1] += dy; } }
    else if (isLine(t) || isBox(t)) { it.x1 += dx; it.x2 += dx; it.y1 += dy; it.y2 += dy; }
    else { it.x += dx; it.y += dy; }
}

// Drag handles of a selected annotation, in document coordinates.
function handles(it) {
    var t = it.type;
    if (isLine(t)) return [{ id: "p1", x: it.x1, y: it.y1 }, { id: "p2", x: it.x2, y: it.y2 }];
    if (isBox(t)) {
        var x1 = Math.min(it.x1, it.x2), x2 = Math.max(it.x1, it.x2), y1 = Math.min(it.y1, it.y2), y2 = Math.max(it.y1, it.y2);
        var mx = (x1 + x2) / 2, my = (y1 + y2) / 2;
        return [{ id: "nw", x: x1, y: y1 }, { id: "n", x: mx, y: y1 }, { id: "ne", x: x2, y: y1 },
                { id: "e", x: x2, y: my }, { id: "se", x: x2, y: y2 }, { id: "s", x: mx, y: y2 },
                { id: "sw", x: x1, y: y2 }, { id: "w", x: x1, y: my }];
    }
    return [];
}

function dragHandle(it, id, x, y) {
    if (id === "p1") { it.x1 = x; it.y1 = y; return; }
    if (id === "p2") { it.x2 = x; it.y2 = y; return; }
    normalize(it);
    if (id.indexOf("n") >= 0) it.y1 = y;
    if (id.indexOf("s") >= 0) it.y2 = y;
    if (id.indexOf("w") >= 0) it.x1 = x;
    if (id.indexOf("e") >= 0) it.x2 = x;
}

function handleCursor(id) {
    if (id === "p1" || id === "p2") return "cross";
    if (id === "n" || id === "s") return "ns";
    if (id === "e" || id === "w") return "ew";
    if (id === "nw" || id === "se") return "nwse";
    return "nesw";
}

// Shift: lines and arrows snap to 15 degrees, boxes become squares.
function constrainLine(x1, y1, x2, y2) {
    var dx = x2 - x1, dy = y2 - y1, len = Math.hypot(dx, dy);
    var a = Math.round(Math.atan2(dy, dx) / (Math.PI / 12)) * (Math.PI / 12);
    return { x: x1 + Math.cos(a) * len, y: y1 + Math.sin(a) * len };
}
function constrainBox(x1, y1, x2, y2) {
    var dx = x2 - x1, dy = y2 - y1, s = Math.max(Math.abs(dx), Math.abs(dy));
    return { x: x1 + (dx < 0 ? -s : s), y: y1 + (dy < 0 ? -s : s) };
}

function _smooth(ctx, pts) {
    ctx.beginPath();
    if (pts.length === 2) { ctx.arc(pts[0], pts[1], 0.01, 0, Math.PI * 2); return; }
    ctx.moveTo(pts[0], pts[1]);
    var i = 2;
    for (; i + 3 < pts.length; i += 2) {
        var mx = (pts[i] + pts[i + 2]) / 2, my = (pts[i + 1] + pts[i + 3]) / 2;
        ctx.quadraticCurveTo(pts[i], pts[i + 1], mx, my);
    }
    ctx.lineTo(pts[pts.length - 2], pts[pts.length - 1]);
}

function paint(ctx, it, fontFamily) {
    var t = it.type;
    ctx.save();
    ctx.strokeStyle = it.color;
    ctx.fillStyle = it.color;
    ctx.lineJoin = "round";
    ctx.lineCap = "round";
    if (it.rot) { var mid = middle(it); ctx.translate(mid.x, mid.y); ctx.rotate(it.rot); ctx.translate(-mid.x, -mid.y); }
    if (isFit(t)) {
        if (t === "high") ctx.globalAlpha = HIGH_ALPHA;
        inkPath(ctx, it.s);
        ctx.fill();
    } else if (isFree(t)) {
        if (t === "hl") { ctx.globalAlpha = 0.38; ctx.lineWidth = it.w * 3.2; ctx.lineCap = "square"; }
        else ctx.lineWidth = it.w;
        _smooth(ctx, it.pts);
        ctx.stroke();
    } else if (t === "line") {
        ctx.lineWidth = it.w;
        ctx.beginPath(); ctx.moveTo(it.x1, it.y1); ctx.lineTo(it.x2, it.y2); ctx.stroke();
    } else if (t === "arrow") {
        var dx = it.x2 - it.x1, dy = it.y2 - it.y1, len = Math.hypot(dx, dy);
        if (len > 0.5) {
            var ux = dx / len, uy = dy / len;
            var hl = Math.min(Math.max(14, it.w * 4.2), len * 0.9), hw = hl * 0.52;
            ctx.lineWidth = it.w;
            ctx.beginPath(); ctx.moveTo(it.x1, it.y1);
            ctx.lineTo(it.x2 - ux * hl * 0.7, it.y2 - uy * hl * 0.7); ctx.stroke();
            ctx.beginPath(); ctx.moveTo(it.x2, it.y2);
            ctx.lineTo(it.x2 - ux * hl + uy * hw, it.y2 - uy * hl - ux * hw);
            ctx.lineTo(it.x2 - ux * hl - uy * hw, it.y2 - uy * hl + ux * hw);
            ctx.closePath(); ctx.fill();
        }
    } else if (t === "rect") {
        var x = Math.min(it.x1, it.x2), y = Math.min(it.y1, it.y2), w = Math.abs(it.x2 - it.x1), h = Math.abs(it.y2 - it.y1);
        if (it.fill) { ctx.globalAlpha = 0.28; ctx.fillRect(x, y, w, h); ctx.globalAlpha = 1; }
        ctx.lineWidth = it.w; ctx.lineJoin = "miter"; ctx.miterLimit = 4;
        ctx.strokeRect(x, y, w, h);
    } else if (t === "ellipse") {
        var cx = (it.x1 + it.x2) / 2, cy = (it.y1 + it.y2) / 2;
        var rx = Math.max(0.5, Math.abs(it.x2 - it.x1) / 2), ry = Math.max(0.5, Math.abs(it.y2 - it.y1) / 2);
        ctx.beginPath();
        ctx.save(); ctx.translate(cx, cy); ctx.scale(rx, ry); ctx.arc(0, 0, 1, 0, Math.PI * 2, false); ctx.restore();
        if (it.fill) { ctx.globalAlpha = 0.28; ctx.fill(); ctx.globalAlpha = 1; }
        ctx.lineWidth = it.w; ctx.stroke();
    } else if (t === "step") {
        var r = stepRadius(it), ink = contrast(it.color);
        ctx.beginPath(); ctx.arc(it.x, it.y, r, 0, Math.PI * 2, false); ctx.fill();
        ctx.lineWidth = Math.max(1.5, it.w * 0.45); ctx.strokeStyle = ink; ctx.globalAlpha = 0.9;
        ctx.beginPath(); ctx.arc(it.x, it.y, r - ctx.lineWidth * 0.5, 0, Math.PI * 2, false); ctx.stroke();
        ctx.globalAlpha = 1;
        ctx.fillStyle = ink;
        ctx.font = "700 " + Math.round(r * 1.1) + "px " + (fontFamily || "sans-serif");
        ctx.textAlign = "center"; ctx.textBaseline = "middle";
        ctx.fillText(String(it.n), it.x, it.y + r * 0.04);
    }
    ctx.restore();
}

function paintAll(ctx, items, draft, W, H, fontFamily) {
    ctx.clearRect(0, 0, W, H);
    for (var i = 0; i < items.length; i++) if (isInk(items[i].type)) paint(ctx, items[i], fontFamily);
    if (draft && isInk(draft.type)) paint(ctx, draft, fontFamily);
}

// ── fitted ink (the Photos editor): what the hand drew becomes a smooth line whose width follows the hand ──────
var HIGH_ALPHA = 0.42;

// the middle of an item's own (unturned) box: what `rot` turns about
function middle(it) { var b = bbox(it); return { x: b.x + b.w / 2, y: b.y + b.h / 2 }; }
// a point of the picture, in the item's own unturned space
function unturn(it, x, y) {
    if (!it.rot) return { x: x, y: y };
    var m = middle(it), c = Math.cos(-it.rot), s = Math.sin(-it.rot), dx = x - m.x, dy = y - m.y;
    return { x: m.x + dx * c - dy * s, y: m.y + dx * s + dy * c };
}
function turn(it, x, y) {
    if (!it.rot) return { x: x, y: y };
    var m = middle(it), c = Math.cos(it.rot), s = Math.sin(it.rot), dx = x - m.x, dy = y - m.y;
    return { x: m.x + dx * c - dy * s, y: m.y + dx * s + dy * c };
}

// raw = [x, y, t (ms), pressure (0..1, or -1 when the device has none), ...]; base = the chosen width; px = one
// screen pixel in document units (so the smoothing is the same at any zoom); kind "ink" | "marker" | "high".
// Returns [x, y, w, ...]: jitter removed, the corners the hand meant kept, a point about every two screen pixels.
// Width: a pen's pressure where it gives one; otherwise the speed of the hand (slow = full, fast = fine), eased
// along the line, with the two ends drawn to a point. A marker and a highlighter keep one width.
function fitStroke(raw, base, px, kind) {
    var n = Math.floor(raw.length / 4), i, P = [];
    if (n < 1) return [];
    // 1. drop points closer than a third of a screen pixel to the one before (a resting hand)
    for (i = 0; i < n; i++) {
        var x = raw[4 * i], y = raw[4 * i + 1];
        if (P.length && Math.hypot(x - P[P.length - 1].x, y - P[P.length - 1].y) < 0.34 * px && i < n - 1) continue;
        P.push({ x: x, y: y, t: raw[4 * i + 2], p: raw[4 * i + 3] });
    }
    n = P.length;
    if (n === 1) return [r1(P[0].x), r1(P[0].y), r1(base)];
    // 2. width before the positions are smoothed (speed is read from the real samples)
    var pen = false;
    for (i = 0; i < n; i++) if (P[i].p > 0 && P[i].p < 0.999) { pen = true; break; }
    var W = [];
    for (i = 0; i < n; i++) {
        if (kind !== "ink") { W.push(1); continue; }
        if (pen) { W.push(0.3 + 1.0 * Math.pow(Math.max(0, Math.min(1, P[i].p)), 0.75)); continue; }
        var a = P[Math.max(0, i - 1)], b = P[Math.min(n - 1, i + 1)];
        var v = Math.hypot(b.x - a.x, b.y - a.y) / px / Math.max(1, b.t - a.t);      // screen px per ms
        W.push(1.16 - 0.62 * (1 - Math.exp(-v / 1.6)));
    }
    var k;
    for (k = 0; k < 2; k++) {                                   // ease the width both ways along the line
        for (i = 1; i < n; i++) W[i] = W[i - 1] + (W[i] - W[i - 1]) * 0.34;
        for (i = n - 2; i >= 0; i--) W[i] = W[i + 1] + (W[i] - W[i + 1]) * 0.34;
    }
    // 3. positions: two passes of a 1-2-1 average; the ends stay where the hand put them, and a real corner
    //    (the line turns by more than 55 degrees at a point) is kept sharp
    for (k = 0; k < 2; k++) {
        var Q = [P[0]];
        for (i = 1; i < n - 1; i++) {
            var ux = P[i].x - P[i - 1].x, uy = P[i].y - P[i - 1].y, vx = P[i + 1].x - P[i].x, vy = P[i + 1].y - P[i].y;
            var lu = Math.hypot(ux, uy), lv = Math.hypot(vx, vy);
            var corner = lu > 2 * px && lv > 2 * px && (ux * vx + uy * vy) / (lu * lv) < 0.57;
            Q.push(corner ? P[i] : { x: (P[i - 1].x + 2 * P[i].x + P[i + 1].x) / 4, y: (P[i - 1].y + 2 * P[i].y + P[i + 1].y) / 4 });
        }
        Q.push(P[n - 1]);
        P = Q;
    }
    // 4. a Catmull-Rom curve through them, a point about every two screen pixels
    var out = [], total = 0, L = [0];
    for (i = 1; i < n; i++) { total += Math.hypot(P[i].x - P[i - 1].x, P[i].y - P[i - 1].y); L.push(total); }
    var taper = kind !== "ink" || pen ? 0 : Math.min(total * 0.35, Math.max(6 * px, base * 2.2));
    function put(x, y, w, at) {
        var e = taper > 0 ? Math.min(1, Math.min(at, total - at) / taper) : 1;
        out.push(r1(x), r1(y), r1(Math.max(base * 0.16, base * w * (0.34 + 0.66 * Math.sqrt(e)))));
    }
    put(P[0].x, P[0].y, W[0], 0);
    for (i = 0; i < n - 1; i++) {
        var p0 = P[Math.max(0, i - 1)], p1 = P[i], p2 = P[i + 1], p3 = P[Math.min(n - 1, i + 2)];
        var seg = L[i + 1] - L[i], m = Math.max(1, Math.ceil(seg / (2 * px)));
        for (var j = 1; j <= m; j++) {
            var t = j / m, t2 = t * t, t3 = t2 * t;
            put(0.5 * (2 * p1.x + (p2.x - p0.x) * t + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 + (3 * p1.x - p0.x - 3 * p2.x + p3.x) * t3),
                0.5 * (2 * p1.y + (p2.y - p0.y) * t + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 + (3 * p1.y - p0.y - 3 * p2.y + p3.y) * t3),
                W[i] + (W[i + 1] - W[i]) * t, L[i] + seg * t);
        }
    }
    return out;
}
function r1(v) { return Math.round(v * 10) / 10; }

// The outline of fitted ink as ONE path: a disc at every point and the four-cornered piece between each pair, all
// wound the same way, so one fill covers their union exactly once (a see-through marker never doubles on itself).
// PhotoEditCore.py draws the same discs and pieces into the saved picture.
function inkPath(ctx, s) {
    ctx.beginPath();
    for (var i = 0; i + 2 < s.length; i += 3) {
        var x = s[i], y = s[i + 1], r = s[i + 2] / 2;
        ctx.moveTo(x + r, y);
        ctx.arc(x, y, r, 0, Math.PI * 2, true);
        ctx.closePath();
        if (i + 5 < s.length) {
            var x2 = s[i + 3], y2 = s[i + 4], r2 = s[i + 5] / 2, dx = x2 - x, dy = y2 - y, l = Math.hypot(dx, dy);
            if (l < 1e-6) continue;
            var nx = -dy / l, ny = dx / l;
            ctx.moveTo(x + nx * r, y + ny * r);
            ctx.lineTo(x2 + nx * r2, y2 + ny * r2);
            ctx.lineTo(x2 - nx * r2, y2 - ny * r2);
            ctx.lineTo(x - nx * r, y - ny * r);
            ctx.closePath();
        }
    }
}

// size an item about a fixed point (fx, fy) by (kx, ky); fitted ink and text keep their shape (one factor)
function scaleBy(it, fx, fy, kx, ky) {
    var t = it.type, j;
    if (isFit(t)) {
        var k = Math.sqrt(Math.abs(kx * ky));
        for (j = 0; j < it.s.length; j += 3) { it.s[j] = r1(fx + (it.s[j] - fx) * kx); it.s[j + 1] = r1(fy + (it.s[j + 1] - fy) * ky); it.s[j + 2] = r1(Math.max(0.5, it.s[j + 2] * k)); }
    } else if (isLine(t) || isBox(t)) {
        it.x1 = fx + (it.x1 - fx) * kx; it.x2 = fx + (it.x2 - fx) * kx;
        it.y1 = fy + (it.y1 - fy) * ky; it.y2 = fy + (it.y2 - fy) * ky;
    } else if (t === "text") {
        it.x = fx + (it.x - fx) * kx; it.y = fy + (it.y - fy) * kx;
        it.size = Math.max(6, it.size * kx); it.w = (it.w || 0) * kx; it.h = (it.h || 0) * kx;
    } else if (t === "step") {
        var r0 = stepRadius(it), nr = Math.max(4, r0 * Math.abs(kx));
        // the fixed point is a corner of the disc's box: the middle follows it
        it.x = fx + (it.x - fx) * kx; it.y = fy + (it.y - fy) * kx; it.r = nr;
    }
}
// turn fitted ink, a line or an arrow about (cx, cy): their points move; a box, text or a hidden area keeps `rot`
function turnBy(it, cx, cy, da) {
    var t = it.type, c = Math.cos(da), s = Math.sin(da), j, dx, dy;
    if (isFit(t)) {
        for (j = 0; j < it.s.length; j += 3) { dx = it.s[j] - cx; dy = it.s[j + 1] - cy; it.s[j] = r1(cx + dx * c - dy * s); it.s[j + 1] = r1(cy + dx * s + dy * c); }
    } else if (isLine(t)) {
        dx = it.x1 - cx; dy = it.y1 - cy; it.x1 = cx + dx * c - dy * s; it.y1 = cy + dx * s + dy * c;
        dx = it.x2 - cx; dy = it.y2 - cy; it.x2 = cx + dx * c - dy * s; it.y2 = cy + dx * s + dy * c;
    } else {
        it.rot = (it.rot || 0) + da;
    }
}

function nextStep(items) {
    var m = 0;
    for (var i = 0; i < items.length; i++) if (items[i].type === "step") m = Math.max(m, items[i].n);
    return m + 1;
}

function clone(o) { return JSON.parse(JSON.stringify(o)); }

function count(items) { return items.length; }

// Local mirror of strftime for the filename-template preview (the real name is made by screenshot-io.py).
function fmtTemplate(tpl, d, mode, n) {
    function p(v, l) { var s = String(v); while (s.length < (l || 2)) s = "0" + s; return s; }
    var out = String(tpl).replace(/%([YmdHMSyjeb%])/g, function (m, c) {
        switch (c) {
        case "Y": return d.getFullYear();
        case "y": return p(d.getFullYear() % 100);
        case "m": return p(d.getMonth() + 1);
        case "d": return p(d.getDate());
        case "e": return String(d.getDate());
        case "H": return p(d.getHours());
        case "M": return p(d.getMinutes());
        case "S": return p(d.getSeconds());
        case "b": return ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][d.getMonth()];
        case "j": return "000";
        case "%": return "%";
        }
        return m;
    });
    return out.replace("{mode}", mode).replace("{n}", String(n));
}
