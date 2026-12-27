.pragma library
// SetPickArt.js - touchpad-page-1212: the small drawings a setting is CHOSEN BY (SetPick.qml).
// One function per kind, in the ink it is handed (no colour of its own): a pad or a mouse as an outline, fingers
// as dots, an arrow for the way the hand moves and a second arrow for what the screen does.
// `ink` is { r, g, b } 0..1 (a Theme colour); `a` scales every stroke (a chosen tile is drawn brighter).
// T-0184: one weight with the tiles of Settings. The outline of a pad, a mouse or a page is silver and LINE wide, a
// finger and an arrow are white and bolder; nothing here is a hair line any more.
var LINE = 1.8, MARK = 2.1, SILVER = 0.5;
// a choice that is a thing: which tile of SetHeroArt.js shows it ("" = a drawing of this file)
var THING = { "out-speaker": "speaker", "out-headphones": "headphones", "out-display": "monitor" };
function thing(kind) { return Object.prototype.hasOwnProperty.call(THING, kind) ? THING[kind] : ""; }

function _c(ink, a) { return "rgba(" + Math.round(ink.r * 255) + "," + Math.round(ink.g * 255) + "," + Math.round(ink.b * 255) + "," + a + ")"; }

function _rr(g, x, y, w, h, r) {
    g.beginPath();
    g.moveTo(x + r, y); g.lineTo(x + w - r, y); g.arcTo(x + w, y, x + w, y + r, r);
    g.lineTo(x + w, y + h - r); g.arcTo(x + w, y + h, x + w - r, y + h, r);
    g.lineTo(x + r, y + h); g.arcTo(x, y + h, x, y + h - r, r);
    g.lineTo(x, y + r); g.arcTo(x, y, x + r, y, r); g.closePath();
}

function _dot(g, x, y, r) { g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fill(); }

// an arrow from (x0,y0) to (x1,y1) with a small open head
function _arrow(g, x0, y0, x1, y1, head) {
    var an = Math.atan2(y1 - y0, x1 - x0);
    g.beginPath(); g.moveTo(x0, y0); g.lineTo(x1, y1); g.stroke();
    g.beginPath();
    g.moveTo(x1 - head * Math.cos(an - 0.5), y1 - head * Math.sin(an - 0.5));
    g.lineTo(x1, y1);
    g.lineTo(x1 - head * Math.cos(an + 0.5), y1 - head * Math.sin(an + 0.5));
    g.stroke();
}

// the pad: a rounded outline filling the left two thirds
function _pad(g, w, h, ink, a) {
    var pw = Math.round(w * 0.56), ph = Math.round(h * 0.72), px = Math.round(w * 0.08), py = Math.round((h - ph) / 2);
    g.strokeStyle = _c(ink, SILVER * a); g.lineWidth = LINE;
    _rr(g, px + 0.5, py + 0.5, pw, ph, 6); g.stroke();
    return { x: px, y: py, w: pw, h: ph };
}

// the screen: a small page on the right whose lines the second arrow moves
function _page(g, w, h, ink, a, dir) {
    var sw = Math.round(w * 0.22), sh = Math.round(h * 0.68), sx = Math.round(w * 0.7), sy = Math.round((h - sh) / 2);
    g.strokeStyle = _c(ink, SILVER * a); g.lineWidth = LINE;
    _rr(g, sx + 0.5, sy + 0.5, sw, sh, 3); g.stroke();
    g.strokeStyle = _c(ink, 0.95 * a); g.lineWidth = MARK;
    var cx = sx + sw / 2;
    if (dir === "up") _arrow(g, cx, sy + sh - 7, cx, sy + 7, 5);
    else if (dir === "down") _arrow(g, cx, sy + 7, cx, sy + sh - 7, 5);
    else if (dir === "left") _arrow(g, sx + sw - 4, sy + sh / 2, sx + 4, sy + sh / 2, 5);
    else if (dir === "right") _arrow(g, sx + 4, sy + sh / 2, sx + sw - 4, sy + sh / 2, 5);
}

// the geometry of a pad drawn alone and centred (the kinds with no screen beside them)
function _wide(w, h) { var ph = Math.round(h * 0.72); return { x: Math.round(w * 0.14), y: Math.round((h - ph) / 2), w: Math.round(w * 0.72), h: ph }; }

function _fingers(g, p, n, ink, a, cy) {
    g.fillStyle = _c(ink, 0.92 * a);
    var gap = 11, x0 = p.x + p.w / 2 - (n - 1) * gap / 2;
    for (var i = 0; i < n; i++) _dot(g, x0 + i * gap, cy, 3.6);
}

function _mouse(g, w, h, ink, a) {
    var mw = Math.round(h * 0.44), mh = Math.round(h * 0.72), mx = Math.round(w * 0.3 - mw / 2), my = Math.round((h - mh) / 2);
    g.strokeStyle = _c(ink, SILVER * a); g.lineWidth = LINE;
    _rr(g, mx + 0.5, my + 0.5, mw, mh, mw / 2); g.stroke();
    return { x: mx, y: my, w: mw, h: mh };
}

// gestures-board-1212: n fingers on a pad drawn alone, and the way they move (SetGestureBoard)
function _gesture(g, w, h, n, dir, ink, a) {
    var p = _wide(w, h), cx = p.x + p.w / 2, cy = p.y + p.h / 2, L = Math.min(p.w * 0.3, 24), ax;
    g.strokeStyle = _c(ink, SILVER * a); g.lineWidth = LINE;
    _rr(g, p.x + 0.5, p.y + 0.5, p.w, p.h, 6); g.stroke();
    g.strokeStyle = _c(ink, 0.95 * a); g.lineWidth = MARK;
    switch (dir) {
    case "horizontal": _fingers(g, p, n, ink, a, cy + 7); _arrow(g, cx - 4, cy - 8, cx - L, cy - 8, 5); _arrow(g, cx + 4, cy - 8, cx + L, cy - 8, 5); break;
    case "left":       _fingers(g, p, n, ink, a, cy + 7); _arrow(g, cx + L, cy - 8, cx - L, cy - 8, 5); break;
    case "right":      _fingers(g, p, n, ink, a, cy + 7); _arrow(g, cx - L, cy - 8, cx + L, cy - 8, 5); break;
    case "vertical": case "up": case "down":
        _fingers(g, { x: p.x - 12, y: p.y, w: p.w, h: p.h }, n, ink, a, cy);
        ax = cx - 12 + (n - 1) * 5.5 + 16;
        if (dir !== "down") _arrow(g, ax, cy - (dir === "up" ? -12 : 3), ax, cy - 14, 5);
        if (dir !== "up") _arrow(g, ax, cy + (dir === "down" ? -12 : 3), ax, cy + 14, 5);
        break;
    case "pinch": case "pinchin": case "pinchout":
        _fingers(g, p, n, ink, a, cy);
        ax = (n - 1) * 5.5 + 9;
        if (dir === "pinchin") { _arrow(g, cx - ax - 14, cy - 13, cx - ax - 3, cy - 5, 5); _arrow(g, cx + ax + 14, cy + 13, cx + ax + 3, cy + 5, 5); }
        else { _arrow(g, cx - ax - 3, cy - 5, cx - ax - 14, cy - 13, 5); _arrow(g, cx + ax + 3, cy + 5, cx + ax + 14, cy + 13, 5); }
        if (dir === "pinch") { _arrow(g, cx + ax + 14, cy - 13, cx + ax + 3, cy - 5, 5); _arrow(g, cx - ax - 14, cy + 13, cx - ax - 3, cy + 5, 5); }
        break;
    default: _fingers(g, p, n, ink, a, cy);
    }
}

function paint(g, w, h, kind, ink, on) {
    g.reset();
    var a = on ? 1 : 0.62, p, cy;
    g.lineCap = "round"; g.lineJoin = "round";
    if (kind.indexOf("gest-") === 0) { var q = kind.split("-"); _gesture(g, w, h, parseInt(q[1], 10) || 3, q[2] || "", ink, a); return; }
    switch (kind) {
    case "scroll-natural": case "scroll-classic":          // two fingers move up; the page goes with them, or against
        p = _pad(g, w, h, ink, a); cy = p.y + p.h * 0.62;
        _fingers(g, p, 2, ink, a, cy);
        g.strokeStyle = _c(ink, 0.95 * a); g.lineWidth = MARK;
        _arrow(g, p.x + p.w / 2, cy - 8, p.x + p.w / 2, p.y + 8, 5);
        _page(g, w, h, ink, a, kind === "scroll-natural" ? "up" : "down");
        break;
    case "wheel-natural": case "wheel-classic":            // the wheel rolls up; the page goes with it, or against
        p = _mouse(g, w, h, ink, a);
        g.strokeStyle = _c(ink, 0.95 * a); g.lineWidth = MARK;
        _arrow(g, p.x + p.w / 2, p.y + p.h * 0.46, p.x + p.w / 2, p.y + 7, 5);
        _page(g, w, h, ink, a, kind === "wheel-natural" ? "up" : "down");
        break;
    case "tap-on":                                          // a light touch: one finger and its rings
        p = _wide(w, h);
        g.strokeStyle = _c(ink, SILVER * a); g.lineWidth = LINE; _rr(g, w * 0.14 + 0.5, p.y + 0.5, w * 0.72, p.h, 6); g.stroke();
        g.fillStyle = _c(ink, 0.92 * a); _dot(g, w / 2, h / 2, 3.6);
        g.strokeStyle = _c(ink, 0.7 * a); g.beginPath(); g.arc(w / 2, h / 2, 8.5, 0, Math.PI * 2); g.stroke();
        g.strokeStyle = _c(ink, 0.36 * a); g.beginPath(); g.arc(w / 2, h / 2, 14, 0, Math.PI * 2); g.stroke();
        break;
    case "tap-off":                                         // a press: the pad goes down under the finger
        p = _wide(w, h);
        g.strokeStyle = _c(ink, SILVER * a); g.lineWidth = LINE; _rr(g, w * 0.14 + 0.5, p.y + 0.5, w * 0.72, p.h, 6); g.stroke();
        g.fillStyle = _c(ink, 0.92 * a); _dot(g, w / 2, h / 2 - 2, 3.6);
        g.strokeStyle = _c(ink, 0.95 * a); g.lineWidth = MARK;
        _arrow(g, w / 2, h / 2 + 4, w / 2, h / 2 + 15, 5);
        break;
    case "rc-two":                                          // right click: two fingers anywhere
        p = _wide(w, h);
        g.strokeStyle = _c(ink, SILVER * a); g.lineWidth = LINE; _rr(g, w * 0.14 + 0.5, p.y + 0.5, w * 0.72, p.h, 6); g.stroke();
        g.fillStyle = _c(ink, 0.92 * a); _dot(g, w / 2 - 6, h / 2, 3.6); _dot(g, w / 2 + 6, h / 2, 3.6);
        break;
    case "rc-corner":                                       // right click: the bottom right corner of the pad
        p = _wide(w, h);
        var bx = w * 0.14, bw = w * 0.72;
        g.strokeStyle = _c(ink, SILVER * a); g.lineWidth = LINE; _rr(g, bx + 0.5, p.y + 0.5, bw, p.h, 6); g.stroke();
        g.fillStyle = _c(ink, 0.2 * a); _rr(g, bx + bw * 0.58, p.y + p.h * 0.58, bw * 0.42 - 2, p.h * 0.42 - 2, 4); g.fill();
        g.fillStyle = _c(ink, 0.92 * a); _dot(g, bx + bw * 0.79, p.y + p.h * 0.78, 3.6);
        break;
    case "swipe-follow": case "swipe-opposite":             // three fingers slide left; the desktop slides with them, or against
        p = _pad(g, w, h, ink, a); cy = p.y + p.h * 0.5;
        _fingers(g, p, 3, ink, a, cy + 7);
        g.strokeStyle = _c(ink, 0.95 * a); g.lineWidth = MARK;
        _arrow(g, p.x + p.w - 8, cy - 7, p.x + 8, cy - 7, 5);
        _page(g, w, h, ink, a, kind === "swipe-follow" ? "left" : "right");
        break;
    // sound-out-1212: where the sound comes out, chosen by what the thing is (since T-0184 the Magma look's only: elsewhere
    // SetPick shows the thing's tile, see THING)
    case "out-speaker": {                                   // a cabinet: tweeter over woofer, and its sound when chosen
        var sx = Math.round(w / 2) - 13, sy = Math.round(h / 2) - 20;
        g.strokeStyle = _c(ink, 0.8 * a); g.lineWidth = LINE;
        _rr(g, sx + 0.5, sy + 0.5, 26, 40, 5); g.stroke();
        g.beginPath(); g.arc(sx + 13.5, sy + 10.5, 3, 0, Math.PI * 2); g.stroke();
        g.beginPath(); g.arc(sx + 13.5, sy + 26.5, 8, 0, Math.PI * 2); g.stroke();
        g.fillStyle = _c(ink, 0.9 * a); _dot(g, sx + 13.5, sy + 26.5, 1.8);
        if (on) { g.strokeStyle = _c(ink, 0.5); g.lineWidth = 1.5;
            g.beginPath(); g.arc(sx + 13.5, sy + 20.5, 24, -0.55, 0.55); g.stroke();
            g.beginPath(); g.arc(sx + 13.5, sy + 20.5, 31, -0.45, 0.45); g.stroke(); }
        break; }
    case "out-headphones": {                                // a band over two cups
        var hx = Math.round(w / 2) + 0.5, hy = Math.round(h / 2) + 3.5;
        g.strokeStyle = _c(ink, 0.8 * a); g.lineWidth = MARK;
        g.beginPath(); g.arc(hx, hy, 17, Math.PI, Math.PI * 2); g.stroke();
        g.lineWidth = LINE;
        _rr(g, hx - 21.5, hy - 1, 9, 17, 4); g.stroke();
        _rr(g, hx + 12.5, hy - 1, 9, 17, 4); g.stroke();
        if (on) { g.fillStyle = _c(ink, 0.9); _dot(g, hx - 17, hy + 11, 1.4); _dot(g, hx + 17, hy + 11, 1.4); }
        break; }
    case "out-display": {                                   // a screen on its foot, with a line of sound along the bottom when chosen
        var dx = Math.round(w / 2) - 24, dy = Math.round(h / 2) - 19;
        g.strokeStyle = _c(ink, 0.8 * a); g.lineWidth = LINE;
        _rr(g, dx + 0.5, dy + 0.5, 48, 29, 3.5); g.stroke();
        g.beginPath(); g.moveTo(dx + 24.5, dy + 30); g.lineTo(dx + 24.5, dy + 36); g.stroke();
        g.beginPath(); g.moveTo(dx + 15, dy + 36.5); g.lineTo(dx + 34, dy + 36.5); g.stroke();
        if (on) { g.strokeStyle = _c(ink, 0.9); g.lineWidth = MARK; g.beginPath(); g.moveTo(dx + 8, dy + 23.5); g.lineTo(dx + 40, dy + 23.5); g.stroke(); }
        break; }
    default:
        _pad(g, w, h, ink, a);
    }
}
