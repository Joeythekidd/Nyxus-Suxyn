.pragma library
// PhotoEditMath.js - the small sums the Photos editor's Light and Colour sections share: the tone curve (the points a
// person drags, and the 16 knots the preview shader and the saved file both read), the eight colours "each colour by
// itself" works on, and the numbers for the white balance picker. No state: every function is a plain sum.

// The eight colours, at the hues the shader weighs them by (shaders/viewer_adjust.frag HUES, PhotoEditCore.HUES).
// A colour's dot in the panel is content, not interface: it is drawn AT that hue (swatch), so it shows the very
// colour its three sliders move and no colour is written down twice.
var COLOURS = [
    { key: "red", hue: 0 }, { key: "orange", hue: 30 }, { key: "yellow", hue: 60 }, { key: "green", hue: 120 },
    { key: "aqua", hue: 180 }, { key: "blue", hue: 240 }, { key: "purple", hue: 280 }, { key: "magenta", hue: 320 }
];
function swatch(hue) { return Qt.hsla((((hue % 360) + 360) % 360) / 360, 0.74, 0.56, 1); }
function zeros() { return [0, 0, 0, 0, 0, 0, 0, 0]; }
function anySet(a) { for (var i = 0; i < a.length; i++) if (a[i] !== 0) return true; return false; }
function withAt(a, i, v) { var b = a.slice(); b[i] = v; return b; }

// ── the curve: for "m" (all three), "r", "g", "b" a list of points [x, y] in 0..1, sorted by x, the first at
//    x = 0 and the last at x = 1 (those two move up and down only) ──
var CHANNELS = ["m", "r", "g", "b"];
var MAX_POINTS = 8;
function identity() { return { m: [[0, 0], [1, 1]], r: [[0, 0], [1, 1]], g: [[0, 0], [1, 1]], b: [[0, 0], [1, 1]] }; }
function straight(pts) { return pts.length === 2 && pts[0][1] === 0 && pts[1][1] === 1; }
function isIdentity(c) { return straight(c.m) && straight(c.r) && straight(c.g) && straight(c.b); }
function copy(c) { return JSON.parse(JSON.stringify(c)); }
function clamp01(v) { return v < 0 ? 0 : v > 1 ? 1 : v; }

// The curve through the points at x: a monotone cubic (Fritsch-Carlson), so it never swings past a point the way a
// plain spline does, and a curve that only rises stays rising.
function evalCurve(pts, x) {
    var n = pts.length;
    if (n < 2) return x;
    if (x <= pts[0][0]) return pts[0][1];
    if (x >= pts[n - 1][0]) return pts[n - 1][1];
    var d = [], m = [], i;
    for (i = 0; i < n - 1; i++) d.push((pts[i + 1][1] - pts[i][1]) / Math.max(1e-6, pts[i + 1][0] - pts[i][0]));
    m.push(d[0]);
    for (i = 1; i < n - 1; i++) m.push(d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2);
    m.push(d[n - 2]);
    for (i = 0; i < n - 1; i++) {
        if (d[i] === 0) { m[i] = 0; m[i + 1] = 0; continue; }
        var a = m[i] / d[i], b = m[i + 1] / d[i], s = a * a + b * b;
        if (s > 9) { var t = 3 / Math.sqrt(s); m[i] = t * a * d[i]; m[i + 1] = t * b * d[i]; }
    }
    for (i = 0; i < n - 2 && x > pts[i + 1][0]; i++) { }
    var h = Math.max(1e-6, pts[i + 1][0] - pts[i][0]), u = (x - pts[i][0]) / h, u2 = u * u, u3 = u2 * u;
    return clamp01((2 * u3 - 3 * u2 + 1) * pts[i][1] + (u3 - 2 * u2 + u) * h * m[i] + (-2 * u3 + 3 * u2) * pts[i + 1][1] + (u3 - u2) * h * m[i + 1]);
}
// What the shader and the saved file read: for red, green and blue, 16 knots at x = i / 15, each the distance of
// "that colour's curve after the curve for all three" from the straight line (so 16 zeros leave the picture alone).
function knots(c) {
    var out = { r: [], g: [], b: [] }, ch = ["r", "g", "b"];
    for (var k = 0; k < 3; k++)
        for (var i = 0; i < 16; i++) {
            var x = i / 15;
            out[ch[k]].push(Math.round((evalCurve(c[ch[k]], evalCurve(c.m, x)) - x) * 100000) / 100000);
        }
    return out;
}
// the curve as the shader draws it from 16 knots (Catmull-Rom between them): the same sum, for the picture of the
// curve in the panel and for the test that holds the three of them together
function fromKnots(d, v) {
    var t = v * 15, i = Math.min(Math.floor(t), 14), f = t - i;
    var p0 = d[Math.max(i - 1, 0)], p1 = d[i], p2 = d[i + 1], p3 = d[Math.min(i + 2, 15)];
    return clamp01(v + p1 + 0.5 * f * (p2 - p0 + f * (2 * p0 - 5 * p1 + 4 * p2 - p3 + f * (3 * (p1 - p2) + p3 - p0))));
}
// 16 numbers as the matrix the shader reads them from (knot i = m[i & 3][i >> 2] there)
function matrix(a) {
    if (!a || a.length < 16) return Qt.matrix4x4(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
    return Qt.matrix4x4(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13], a[14], a[15]);
}
// a point put on a channel's curve at (x, y); returns { curve, index } or null when the curve is full or the place
// is taken
function addPoint(c, chan, x, y) {
    var pts = c[chan];
    if (pts.length >= MAX_POINTS) return null;
    x = Math.max(0.02, Math.min(0.98, x));
    for (var i = 0; i < pts.length; i++) if (Math.abs(pts[i][0] - x) < 0.03) return null;
    var n = copy(c), at = 0;
    while (at < pts.length && pts[at][0] < x) at++;
    n[chan].splice(at, 0, [Math.round(x * 1000) / 1000, Math.round(clamp01(y) * 1000) / 1000]);
    return { curve: n, index: at };
}
function movePoint(c, chan, index, x, y) {
    var n = copy(c), pts = n[chan], last = pts.length - 1;
    if (index < 0 || index > last) return c;
    if (index === 0) x = 0;
    else if (index === last) x = 1;
    else x = Math.max(pts[index - 1][0] + 0.03, Math.min(pts[index + 1][0] - 0.03, x));
    pts[index] = [Math.round(x * 1000) / 1000, Math.round(clamp01(y) * 1000) / 1000];
    return n;
}
function removePoint(c, chan, index) {
    var n = copy(c), pts = n[chan];
    if (index <= 0 || index >= pts.length - 1) {            // an end goes back to its corner
        if (index === 0) pts[0] = [0, 0]; else if (index === pts.length - 1) pts[index] = [1, 1];
        return n;
    }
    pts.splice(index, 1);
    return n;
}
function resetChannel(c, chan) { var n = copy(c); n[chan] = [[0, 0], [1, 1]]; return n; }

// ── perspective (group D): the same corners and the same matrix as PhotoEditCore.pers_corners / square_to_quad ──
var PERS_MAX = 0.35;
function persCorners(v, h) {
    v = Math.max(-1, Math.min(1, v)) * PERS_MAX; h = Math.max(-1, Math.min(1, h)) * PERS_MAX;
    var p = [[0, 0], [1, 0], [1, 1], [0, 1]];
    if (v > 0) { p[0][0] -= v / 2; p[1][0] += v / 2; } else if (v < 0) { p[3][0] += v / 2; p[2][0] -= v / 2; }
    if (h > 0) { p[0][1] -= h / 2; p[3][1] += h / 2; } else if (h < 0) { p[1][1] += h / 2; p[2][1] -= h / 2; }
    return p;
}
function squareToQuad(p) {
    var x0 = p[0][0], y0 = p[0][1], x1 = p[1][0], y1 = p[1][1], x2 = p[2][0], y2 = p[2][1], x3 = p[3][0], y3 = p[3][1];
    var dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3, dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3;
    var den = dx1 * dy2 - dx2 * dy1;
    var g = den ? (dx3 * dy2 - dx2 * dy3) / den : 0, h = den ? (dx1 * dy3 - dx3 * dy1) / den : 0;
    return [x1 - x0 + g * x1, x3 - x0 + h * x3, x0, y1 - y0 + g * y1, y3 - y0 + h * y3, y0, g, h, 1];
}
function mul3(a, b) {
    var o = [];
    for (var r = 0; r < 3; r++) for (var c = 0; c < 3; c++) o.push(a[r * 3] * b[c] + a[r * 3 + 1] * b[3 + c] + a[r * 3 + 2] * b[6 + c]);
    return o;
}
function inv3(m) {
    var a = m[0], b = m[1], c = m[2], d = m[3], e = m[4], f = m[5], g = m[6], h = m[7], i = m[8];
    var det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
    return [(e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det, (f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det,
            (d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det];
}
// the perspective of a frame fw x fh (pixels), as a 3 x 3 over the frame's own pixels
function persFrame(v, h, fw, fh) {
    return mul3(mul3([fw, 0, 0, 0, fh, 0, 0, 0, 1], squareToQuad(persCorners(v, h))), [1 / fw, 0, 0, 0, 1 / fh, 0, 0, 0, 1]);
}
// ... and as the 3 x 3 for an item iw x ih that sits centred in that frame, turned by deg about its centre: the
// perspective comes AFTER the turn (it is the frame's), an item's own transform comes before it, so it is carried in
function persItem3(v, h, fw, fh, iw, ih, deg) {
    var t = deg * Math.PI / 180, cs = Math.cos(t), sn = Math.sin(t), cx = iw / 2, cy = ih / 2;
    var place = [cs, -sn, fw / 2 - cs * cx + sn * cy, sn, cs, fh / 2 - sn * cx - cs * cy, 0, 0, 1];      // item -> frame
    return mul3(mul3(inv3(place), persFrame(v, h, fw, fh)), place);
}
function persItem(v, h, fw, fh, iw, ih, deg) {
    if ((!v && !h) || !(fw > 0) || !(fh > 0) || !(iw > 0) || !(ih > 0)) return Qt.matrix4x4(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1);
    var m = persItem3(v, h, fw, fh, iw, ih, deg);
    return Qt.matrix4x4(m[0], m[1], 0, m[2], m[3], m[4], 0, m[5], 0, 0, 1, 0, m[6], m[7], 0, m[8]);
}

// ── the saved picture's size (group D): PhotoEditCore.finish_size and viewer-io's _resize_factor, for the bar ──
var MAT_MAX = 0.12;
var CANVAS = { "1:1": 1, "4:5": 0.8, "5:4": 1.25, "3:2": 1.5, "2:3": 2 / 3, "16:9": 16 / 9, "9:16": 9 / 16, "4:3": 4 / 3, "3:4": 0.75 };
function finalSize(w, h, border, canvas, resize, pct) {
    var b = Math.round(border * MAT_MAX * Math.min(w, h)), W = w + 2 * b, H = h + 2 * b, r = CANVAS[canvas] || 0;
    if (r) { if (W / H < r) W = Math.round(H * r); else H = Math.round(W / r); }
    var k = resize > 0 ? (Math.max(W, H) > resize ? resize / Math.max(W, H) : 1) : (pct >= 5 && pct <= 200 && Math.abs(pct - 100) > 0.01 ? pct / 100 : 1);
    return { w: Math.max(1, Math.round(W * k)), h: Math.max(1, Math.round(H * k)) };
}

// ── four corners for a photographed page (group D): the page's quad is brought onto a rectangle of its own shape ──
// quad: [x0, y0, ... x3, y3] (top-left, top-right, bottom-right, bottom-left, shares of the frame); fa: the frame's w / h
function quadRect(quad, fa) {
    function d(i, j) { var dx = (quad[2 * i] - quad[2 * j]) * fa, dy = quad[2 * i + 1] - quad[2 * j + 1]; return Math.sqrt(dx * dx + dy * dy); }
    var pw = (d(0, 1) + d(3, 2)) / 2, ph = (d(0, 3) + d(1, 2)) / 2;
    if (!(pw > 1e-4) || !(ph > 1e-4)) return [0, 0, 1, 1];
    var r = pw / ph, w = r > fa ? 1 : r / fa, h = r > fa ? fa / r : 1;
    return [(1 - w) / 2, (1 - h) / 2, w, h];
}
function quadMatrix(quad, to) {
    var src = [[quad[0], quad[1]], [quad[2], quad[3]], [quad[4], quad[5]], [quad[6], quad[7]]];
    var dst = [[to[0], to[1]], [to[0] + to[2], to[1]], [to[0] + to[2], to[1] + to[3]], [to[0], to[1] + to[3]]];
    return mul3(squareToQuad(dst), inv3(squareToQuad(src)));
}
// the frame's perspective for an edit: the page's corners when they are set, the two sliders otherwise
function editFrame3(v, h, quad, to, fw, fh) {
    var m = quad && quad.length === 8 && to && to.length === 4 ? quadMatrix(quad, to) : squareToQuad(persCorners(v, h));
    return mul3(mul3([fw, 0, 0, 0, fh, 0, 0, 0, 1], m), [1 / fw, 0, 0, 0, 1 / fh, 0, 0, 0, 1]);
}
function editItem(v, h, quad, to, fw, fh, iw, ih, deg) {
    var page = quad && quad.length === 8 && to && to.length === 4;
    if ((!v && !h && !page) || !(fw > 0) || !(fh > 0) || !(iw > 0) || !(ih > 0)) return Qt.matrix4x4(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1);
    var t = deg * Math.PI / 180, cs = Math.cos(t), sn = Math.sin(t), cx = iw / 2, cy = ih / 2;
    var place = [cs, -sn, fw / 2 - cs * cx + sn * cy, sn, cs, fh / 2 - sn * cx - cs * cy, 0, 0, 1];
    var m = mul3(mul3(inv3(place), editFrame3(v, h, quad, to, fw, fh)), place);
    return Qt.matrix4x4(m[0], m[1], 0, m[2], m[3], m[4], 0, m[5], 0, 0, 1, 0, m[6], m[7], 0, m[8]);
}
