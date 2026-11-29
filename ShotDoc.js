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

function isBox(t) { return t === "rect" || t === "ellipse" || t === "blur" || t === "pixel"; }
function isLine(t) { return t === "line" || t === "arrow"; }
function isFree(t) { return t === "pen" || t === "hl"; }
function isInk(t) { return t !== "text" && t !== "blur" && t !== "pixel"; }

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

function stepRadius(it) { return 11 + it.w * 1.6; }

function bbox(it) {
    var t = it.type, r;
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
    if (t === "blur" || t === "pixel")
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
    if (isFree(t)) {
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
