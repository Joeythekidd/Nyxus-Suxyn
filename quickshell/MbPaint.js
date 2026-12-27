// MbPaint.js - BLACK FROM THE GLASS kit: the Canvas painters (the gauge, the live graph, the core strip, a trend).
// WHITE IS THE ONLY LIGHT and it BUILDS toward the reading: faint where the reading starts, solid white at the
// reading itself, which ends in a solid white point ringed in black. No glow, no area fill, no colour.
// Pure functions of a 2D context and a token bag `k`:
//   { trk, core, t2 (colours), arc: [a0, aMid], line: [a0, aMid], at (0.55) }
.pragma library

function css(c, a) {
    return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + (a === undefined ? c.a : Math.max(0, Math.min(1, a))) + ")";
}
function white(a) { return "rgba(255,255,255," + Math.max(0, Math.min(1, a)) + ")"; }

// The gauge, on the spec's 84 px drawing (a 76 px dish, the drawing 4 px proud of it all round) scaled to `S`:
// a 270 degree track (2.4 px, round caps), the lit arc (2 px, r 33..35) fading up along its own length from
// k.arc[0] at the start through k.arc[1] at 55 % to solid white at the reading, and the tip: a white point
// (r 3.3, a 1.5 px black ring). `hot`: the whole lit arc at full white.
// The fade is laid as layers that each start a little further on (alpha composes to the profile exactly), so the
// light builds with no joints; it is painted only when the reading changes.
function ring(g, S, p0, hot, k) {
    var u = S / 84, c = S / 2, R = 34 * u;
    var a0 = 0.75 * Math.PI, sweep = 1.5 * Math.PI;
    var p = Math.max(0, Math.min(0.9999, p0));
    g.lineCap = "round"; g.lineWidth = 2.4 * u; g.strokeStyle = css(k.trk, 1);
    g.beginPath(); g.arc(c, c, R, a0, a0 + sweep); g.stroke();
    var ae = a0 + sweep * p;
    if (p > 0.0005) {
        g.lineCap = "butt"; g.lineWidth = 2 * u;
        if (hot) {
            if (k.hot && k.blend) {
                // two-tone-1212: the white light turning the colour along its own length: white at the start (a little
                // soft, as every arc starts), blending into the hot colour, which it has fully reached by the reading.
                // Short steps, each its own colour (a canvas has no conic stroke); the white point at the tip stays white.
                var m = Math.max(10, Math.min(48, Math.ceil(p * 56))), f0 = k.blend[0], f1 = k.blend[1];
                for (var j = 0; j < m; j++) {
                    var tj = (j + 0.5) / m, s = Math.max(0, Math.min(1, (tj - f0) / (f1 - f0))); s = s * s * (3 - 2 * s);
                    var al = 0.55 + 0.45 * Math.min(1, tj / f0);
                    g.strokeStyle = "rgba(" + Math.round(255 + (k.hot.r * 255 - 255) * s) + "," + Math.round(255 + (k.hot.g * 255 - 255) * s) + "," + Math.round(255 + (k.hot.b * 255 - 255) * s) + "," + al + ")";
                    g.beginPath(); g.arc(c, c, R, a0 + sweep * p * j / m, a0 + sweep * p * Math.min(1, (j + 1.06) / m)); g.stroke();
                }
            } else {
                g.strokeStyle = k.hot ? css(k.hot, 1) : white(1); g.beginPath(); g.arc(c, c, R, a0, ae); g.stroke();   // light-meaning-1212: hot has its colour
            }
        } else {
            // target alpha along the lit length t (0..1): arc[0] -> arc[1] at `at` -> 1
            var n = Math.max(8, Math.min(40, Math.ceil(p * 48))), prev = 0;
            for (var i = 0; i < n; i++) {
                var t = i / n, tm = (i + 0.5) / n;
                var A = tm <= k.at ? k.arc[0] + (k.arc[1] - k.arc[0]) * (tm / k.at) : k.arc[1] + (1 - k.arc[1]) * ((tm - k.at) / (1 - k.at));
                var a = prev >= 0.999 ? 1 : 1 - (1 - A) / (1 - prev);
                if (a > 0.0005) { g.strokeStyle = white(a); g.beginPath(); g.arc(c, c, R, a0 + sweep * p * t, ae); g.stroke(); }
                prev = A;
            }
        }
    }
    var tx = c + R * Math.cos(ae), ty = c + R * Math.sin(ae);
    g.fillStyle = "rgb(0,0,0)"; g.beginPath(); g.arc(tx, ty, 4.05 * u, 0, 2 * Math.PI); g.fill();
    g.fillStyle = white(1); g.beginPath(); g.arc(tx, ty, 2.55 * u, 0, 2 * Math.PI); g.fill();
}

// where a value sits in a graph bed of height h: the spec's plot is inset 5 px top and bottom and runs v = 1 at
// 1/19 of the plot's height down to v = 0 at 37/38 of it
function gy(h, v) { var ph = h - 10; return 5 + (37 - Math.max(0, Math.min(1, v)) * 35) * ph / 38; }

// The live graph on a deep bed of w x h. The plot runs from `x0` (30: clear of the axis gutter) to w - 4.
// Each series is a smooth curve (Catmull-Rom as cubic Beziers). The first is the reading: 1.3 px, white fading up
// along x from k.line[0] at the oldest edge through k.line[1] at 55 % to solid at the newest, with NO area fill.
// A second series is 1 px of the label white, dotted (1 on, 3 off, round caps); a third the same, sparser.
// The end point (5 px white, 2 px black ring) is the caller's item, laid at `tipOf`.
function tipOf(w, h, s) {
    if (!s || !s.pts || s.pts.length < 1) return null;
    return { x: w - 4, y: gy(h, s.pts[s.pts.length - 1]) };
}
function graph(c, w, h, g, k, x0) {
    c.reset();
    if (!g || !g.series) return;
    var xl = x0 === undefined ? 30 : x0, xr = w - 4, pw = xr - xl;
    var order = g.series.slice().sort(function (a, b) { return b.tone - a.tone; });
    for (var si = 0; si < order.length; si++) {
        var s = order[si], n = s.pts ? s.pts.length : 0;
        if (n < 2) continue;
        var cap = s.cap > 1 ? s.cap : n, P = [];
        for (var i = 0; i < n; i++) P.push([xl + (cap - n + i) / (cap - 1) * pw, gy(h, s.pts[i])]);
        c.beginPath(); c.moveTo(P[0][0], P[0][1]);
        for (var q = 0; q < n - 1; q++) {
            var p0 = P[q - 1] || P[q], p1 = P[q], p2 = P[q + 1], p3 = P[q + 2] || p2;
            c.bezierCurveTo(p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6, p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6, p2[0], p2[1]);
        }
        c.lineJoin = "round";
        if (s.tone === 0) {
            var lg = c.createLinearGradient(xl, 0, xr, 0), gHot = false;
            if (k.blend && k.hot && g.legend)       // two-tone-1212: a reading that runs hot: its line turns the colour as it reaches now
                for (var li = 0; li < g.legend.length; li++) if (g.legend[li].tone === 0 && (g.legend[li].band || 0) >= 1) gHot = true;
            lg.addColorStop(0, white(k.line[0])); lg.addColorStop(k.at, white(gHot ? Math.max(k.line[1], 0.85) : k.line[1]));
            if (gHot) lg.addColorStop(0.82, white(1));      // white for most of its length: the colour arrives over the last stretch only
            lg.addColorStop(1, gHot ? css(k.hot, 1) : white(1));
            c.setLineDash([]); c.lineCap = "butt"; c.lineWidth = 1.3; c.strokeStyle = lg; c.stroke();
        } else {
            c.setLineDash(s.tone === 1 ? [1, 3] : [1, 6]); c.lineCap = "round"; c.lineWidth = 1; c.strokeStyle = css(k.t2, 1); c.stroke();
            c.setLineDash([]);
        }
    }
}

// one-graph-style-1212: THE SMALL GRAPH (a sparkline in a row, a tile, a card), by the live graph's own rules, so every
// graph in the build reads as the Vitals widget's: a floor hairline of the core black, ONE smooth curve (Catmull-Rom)
// whose white builds along x from k.line[0] through k.line[1] at k.at to solid at the newest reading, no area fill, no
// glow, and the reading itself: a white point ringed in black. `P` = the points in canvas pixels, oldest first;
// `d` = the device pixel ratio the caller paints at; `hot`: the whole curve at full white.
function spark(c, P, W, H, hot, k, d) {
    var n = P.length, hw = Math.max(1, Math.round(d));
    c.fillStyle = css(k.core, 1); c.fillRect(0, H - hw, W, hw);
    if (n < 2) return;
    c.beginPath(); c.moveTo(P[0][0], P[0][1]);
    for (var q = 0; q < n - 1; q++) {
        var p0 = P[q - 1] || P[q], p1 = P[q], p2 = P[q + 1], p3 = P[q + 2] || p2;
        c.bezierCurveTo(p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6, p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6, p2[0], p2[1]);
    }
    var lg = c.createLinearGradient(P[0][0], 0, P[n - 1][0], 0);
    if (hot && k.hot) {     // two-tone-1212: hot is the white line turning the colour as it reaches the newest reading
        lg.addColorStop(0, white(0.70)); lg.addColorStop(k.at, white(1)); lg.addColorStop(0.82, white(1)); lg.addColorStop(1, css(k.hot, 1));
    } else if (k.ink && !hot) {     // T-0185: a small graph with no status meaning is the wine (k.ink); the reading's point stays white
        lg.addColorStop(0, css(k.ink, Math.max(0.55, k.line[0]))); lg.addColorStop(k.at, css(k.ink, Math.max(0.85, k.line[1]))); lg.addColorStop(1, css(k.ink, 1));
    } else {
        lg.addColorStop(0, white(hot ? 1 : k.line[0])); lg.addColorStop(k.at, white(hot ? 1 : k.line[1])); lg.addColorStop(1, white(1));
    }
    c.lineJoin = "round"; c.lineCap = "butt"; c.lineWidth = 1.3 * d; c.strokeStyle = lg; c.stroke();
    var ex = P[n - 1][0], ey = P[n - 1][1];
    c.fillStyle = "#000000"; c.beginPath(); c.arc(ex, ey, 4.5 * d, 0, 2 * Math.PI); c.fill();
    c.fillStyle = white(1); c.beginPath(); c.arc(ex, ey, 2.5 * d, 0, 2 * Math.PI); c.fill();
}

// The core strip in its deep bed (the bed is the caller's pool; this paints inside its padding): one solid column per
// core, #110E11, radius 3, standing from the floor to its load. No cap line, no light, no colour.
function rrect(c, x, y, w, h, r) {
    r = Math.max(0, Math.min(r, w / 2, h / 2));
    c.beginPath(); c.moveTo(x + r, y); c.lineTo(x + w - r, y); c.arcTo(x + w, y, x + w, y + r, r);
    c.lineTo(x + w, y + h - r); c.arcTo(x + w, y + h, x + w - r, y + h, r);
    c.lineTo(x + r, y + h); c.arcTo(x, y + h, x, y + h - r, r);
    c.lineTo(x, y + r); c.arcTo(x, y, x + r, y, r); c.closePath();
}

function cores(c, w, h, cs, k) {
    c.reset();
    if (!cs || cs.length === 0) return;
    var n = cs.length, gap = 5, cw = (w - (n - 1) * gap) / n;
    c.fillStyle = css(k.core, 1);
    if (k.meter) {                                                  // glass_tone (12-12, the owner: the strip read as smudges): a real
        // per-core meter. Every core gets the same full-height track (the plum lift, so 0..100 reads as a scale and the
        // strip is one even row, not blobs at random heights) and a white fill from the floor to its load. White = the light.
        var mr = Math.min(2, cw / 2);
        for (var m = 0; m < n; m++) {
            var mx = Math.round(m * (cw + gap)), mw = Math.max(2, Math.round(cw));
            c.fillStyle = css(k.core, 1);
            rrect(c, mx, 0, mw, h, mr); c.fill();
            var mv = Math.max(0, Math.min(1, cs[m])), mh = Math.max(2, Math.round(mv * h));
            var mg = c.createLinearGradient(0, h, 0, h - mh);
            if (k.coreHot > 0 && k.hot && mv >= k.coreHot) {
                // two-tone-1212 (the owner: "when they're used should those change color as well?"): a core that runs flat
                // out is the same white light turning the colour, foot to top; a core that is only busy stays white.
                mg.addColorStop(0, white(0.55)); mg.addColorStop(0.30, white(0.95)); mg.addColorStop(1, css(k.hot, 1));
            } else {
                mg.addColorStop(0, white(0.55)); mg.addColorStop(1, white(0.95));
            }
            c.fillStyle = mg; rrect(c, mx, h - mh, mw, mh, Math.min(mr, mh / 2)); c.fill();
        }
        return;
    }
    if (k.stem) {                                                   // the rich glass: a 2 px white line per core, fading up from its foot
        for (var s = 0; s < n; s++) {
            var sh = Math.max(2, Math.round(Math.max(0, Math.min(1, cs[s])) * h)), sx = Math.round(s * (cw + gap) + cw / 2 - 1);
            var sg = c.createLinearGradient(0, h, 0, h - sh);
            sg.addColorStop(0, white(0.12)); sg.addColorStop(1, white(0.80));
            c.fillStyle = sg; c.fillRect(sx, h - sh, 2, sh);
        }
        return;
    }
    for (var i = 0; i < n; i++) {
        var v = Math.max(0, Math.min(1, cs[i])), bh = Math.round(v * h);
        if (bh < 1) continue;
        var x = i * (cw + gap), y = h - bh, r = Math.min(3, bh / 2, cw / 2);
        c.beginPath(); c.moveTo(x + r, y); c.lineTo(x + cw - r, y); c.arcTo(x + cw, y, x + cw, y + r, r);
        c.lineTo(x + cw, y + bh - r); c.arcTo(x + cw, y + bh, x + cw - r, y + bh, r);
        c.lineTo(x + r, y + bh); c.arcTo(x, y + bh, x, y + bh - r, r);
        c.lineTo(x, y + r); c.arcTo(x, y, x + r, y, r); c.closePath(); c.fill();
    }
}

// The weather trend on its deep bed (w x h): the chance of rain as solid columns standing on the floor (the cores'
// black, radius 2), and the temperature as one smooth 1.3 px white curve. "Now" is the LEFT end, so the light is
// solid there and thins along x toward the far hours (k.line[1] at 1 - k.at, k.line[0] at the far edge). No area
// fill. The point at now: white r 2.5 in a black ring.
function trend(g, W, H, t, k) {
    var n = t.temps.length, padX = 6, top = 6, floor = H - 1, rainH = 14;
    var span = Math.max(1, t.hi - t.lo);
    function X(i) { return padX + i * (W - 2 * padX) / (n - 1); }
    function Y(v) { return top + (t.hi - v) / span * (floor - rainH - 4 - top); }
    g.fillStyle = css(k.core, 1);
    for (var i = 0; i < n; i++) {
        var p = t.pops[i] || 0;
        if (p <= 0) continue;
        var bh = Math.max(2, Math.round(p / 100 * rainH)), bx = Math.round(X(i)) - 2, by = floor - bh, r = Math.min(2, bh / 2);
        g.beginPath(); g.moveTo(bx + r, by); g.lineTo(bx + 5 - r, by); g.arcTo(bx + 5, by, bx + 5, by + r, r);
        g.lineTo(bx + 5, floor); g.lineTo(bx, floor); g.lineTo(bx, by + r); g.arcTo(bx, by, bx + r, by, r); g.closePath(); g.fill();
    }
    var P = [];
    for (var j = 0; j < n; j++) if (t.temps[j] !== null && t.temps[j] !== undefined) P.push([X(j), Y(t.temps[j])]);
    if (P.length < 2) return;
    g.beginPath(); g.moveTo(P[0][0], P[0][1]);
    for (var q = 0; q < P.length - 1; q++) {
        var p0 = P[q - 1] || P[q], p1 = P[q], p2 = P[q + 1], p3 = P[q + 2] || p2;
        g.bezierCurveTo(p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6, p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6, p2[0], p2[1]);
    }
    var lg = g.createLinearGradient(P[0][0], 0, P[P.length - 1][0], 0);
    lg.addColorStop(0, white(1)); lg.addColorStop(1 - k.at, white(k.line[1])); lg.addColorStop(1, white(k.line[0]));
    g.lineJoin = "round"; g.lineCap = "butt"; g.lineWidth = 1.3; g.strokeStyle = lg; g.stroke();
    g.fillStyle = "#000000"; g.beginPath(); g.arc(P[0][0], P[0][1], 4.5, 0, 2 * Math.PI); g.fill();
    g.fillStyle = white(1); g.beginPath(); g.arc(P[0][0], P[0][1], 2.5, 0, 2 * Math.PI); g.fill();
}

// The START mark: a world with the light coming round its edge (the lock screen's Earth and every gauge, as one sign).
// On a drawing of side S: the whole limb as a hairline of quiet white (k.limb), and over it an arc of light that ends
// at the upper right. It is laid exactly as the gauge's arc is: faint where it starts (k.arc[0]), k.arc[1] at k.at of
// its length, solid white at its tip, and the tip is one white point. p 0..1 = how far round the light has come
// (a third at rest, further under the pointer, all the way while Start is open, when the fade is taken off as well).
function eclipse(g, S, p0, k) {
    g.reset();
    var c = S / 2, R = S * 0.27, lw = Math.max(1.5, S * 0.05);
    var p = Math.max(0, Math.min(1, p0));
    g.lineCap = "butt"; g.lineWidth = Math.max(1, lw * 0.6); g.strokeStyle = white(k.limb);
    g.beginPath(); g.arc(c, c, R, 0, 2 * Math.PI); g.stroke();
    var tip = -Math.PI * 0.25, sweep = 2 * Math.PI * p, a0 = tip - sweep;
    var full = Math.max(0, (p - 0.80) / 0.20);                    // the last fifth of the way: the fade lifts to solid
    if (p > 0.002) {
        g.lineWidth = lw;
        var n = Math.max(10, Math.min(48, Math.ceil(p * 56))), prev = 0;
        for (var i = 0; i < n; i++) {
            var t = i / n, tm = (i + 0.5) / n;
            var A = tm <= k.at ? k.arc[0] + (k.arc[1] - k.arc[0]) * (tm / k.at) : k.arc[1] + (1 - k.arc[1]) * ((tm - k.at) / (1 - k.at));
            A = A + (1 - A) * full;
            var a = prev >= 0.999 ? 1 : 1 - (1 - A) / (1 - prev);
            if (a > 0.0005) { g.strokeStyle = white(a); g.beginPath(); g.arc(c, c, R, a0 + sweep * t, tip); g.stroke(); }
            prev = A;
        }
    }
    var tx = c + R * Math.cos(tip), ty = c + R * Math.sin(tip);
    g.fillStyle = white(0.16 * (1 - full)); g.beginPath(); g.arc(tx, ty, lw * 2.1, 0, 2 * Math.PI); g.fill();
    g.fillStyle = white(1); g.beginPath(); g.arc(tx, ty, lw * (1.05 - 0.55 * full), 0, 2 * Math.PI); g.fill();
}

// clock-dial-1212: THE DIAL - a full watch face on `S` px, in two layers so that a running clock repaints little.
// dialBezel: the minute ticks (the majors longer and brighter) and the thin track. The ticks the light has passed
//   are lit, so the face reads even at a glance. o = { frac, ticks (60), majors (12), dim, marks: [fractions] };
//   a mark is a short stroke outside the track (a lap, an alarm).
// dialArc: the lit arc, clockwise from 12 o'clock for o.frac of the circle, built as every arc in this kit is
//   built (faint where it starts, solid white at the reading, a white point ringed in black at the tip). With
//   o.tone "hot" or "bad" and k.blend, the white turns the colour along its own length (two-tone-1212).
//   k = { trk, hot, bad (colours), blend: [from, to] | null, arc: [a0, aMid], at }
function dialR(S) { return S / 2 - 13 * (S / 240) - 2; }
function dialBezel(g, S, o, k) {
    var c = S / 2, u = S / 240, R = dialR(S), a0 = -Math.PI / 2, T = 2 * Math.PI, i, a;
    var p = Math.max(0, Math.min(1, o.frac || 0)), dimA = o.dim ? 0.6 : 1;
    var n = o.ticks || 60, per = Math.max(1, Math.round(n / (o.majors || 12)));
    g.lineCap = "butt";
    for (i = 0; i < n; i++) {
        var major = (i % per) === 0, lit = p > 0 && i / n <= p + 1e-6;
        a = a0 + T * i / n;
        var r0 = R - (major ? 15 : 11) * u, r1 = R - 6 * u;
        g.lineWidth = Math.max(1, (major ? 1.6 : 1) * u);
        g.strokeStyle = white((major ? (lit ? 0.92 : 0.44) : (lit ? 0.56 : 0.20)) * dimA);
        g.beginPath(); g.moveTo(c + r0 * Math.cos(a), c + r0 * Math.sin(a)); g.lineTo(c + r1 * Math.cos(a), c + r1 * Math.sin(a)); g.stroke();
    }
    g.lineWidth = 2.4 * u; g.strokeStyle = css(k.trk, 1); g.beginPath(); g.arc(c, c, R, 0, T); g.stroke();
    var ms = o.marks || [];
    g.lineCap = "round"; g.lineWidth = Math.max(1.5, 1.8 * u); g.strokeStyle = white(0.9 * dimA);
    for (i = 0; i < ms.length; i++) {
        a = a0 + T * ms[i];
        g.beginPath(); g.moveTo(c + (R + 5 * u) * Math.cos(a), c + (R + 5 * u) * Math.sin(a)); g.lineTo(c + (R + 10 * u) * Math.cos(a), c + (R + 10 * u) * Math.sin(a)); g.stroke();
    }
}
function dialArc(g, S, o, k) {
    var c = S / 2, u = S / 240, R = dialR(S), a0 = -Math.PI / 2, T = 2 * Math.PI;
    var p = Math.max(0, Math.min(1, o.frac || 0)), dimA = o.dim ? 0.6 : 1, ae = a0 + T * p;
    var col = o.tone === "bad" ? k.bad : o.tone === "hot" ? k.hot : null;
    if (p > 0.0005) {
        g.lineCap = "butt"; g.lineWidth = 3 * u;
        var n = Math.max(10, Math.min(56, Math.ceil(p * 72))), i;
        if (col && k.blend) {
            var f0 = k.blend[0], f1 = k.blend[1];
            for (i = 0; i < n; i++) {
                var tj = (i + 0.5) / n, s = Math.max(0, Math.min(1, (tj - f0) / (f1 - f0))); s = s * s * (3 - 2 * s);
                var al = (0.55 + 0.45 * Math.min(1, tj / f0)) * dimA;
                g.strokeStyle = "rgba(" + Math.round(255 + (col.r * 255 - 255) * s) + "," + Math.round(255 + (col.g * 255 - 255) * s) + "," + Math.round(255 + (col.b * 255 - 255) * s) + "," + al + ")";
                g.beginPath(); g.arc(c, c, R, a0 + T * p * i / n, a0 + T * p * Math.min(1, (i + 1.06) / n)); g.stroke();
            }
        } else if (col) {
            g.strokeStyle = css(col, dimA); g.beginPath(); g.arc(c, c, R, a0, ae); g.stroke();
        } else {
            var prev = 0;
            for (i = 0; i < n; i++) {
                var t = i / n, tm = (i + 0.5) / n;
                var A = (tm <= k.at ? k.arc[0] + (k.arc[1] - k.arc[0]) * (tm / k.at) : k.arc[1] + (1 - k.arc[1]) * ((tm - k.at) / (1 - k.at))) * dimA;
                var al2 = prev >= 0.999 ? 1 : 1 - (1 - A) / (1 - prev);
                if (al2 > 0.0005) { g.strokeStyle = white(al2); g.beginPath(); g.arc(c, c, R, a0 + T * p * t, ae); g.stroke(); }
                prev = A;
            }
        }
    }
    if (p > 0.0005 || o.tip) {
        var tx = c + R * Math.cos(ae), ty = c + R * Math.sin(ae);
        g.fillStyle = "rgb(0,0,0)"; g.beginPath(); g.arc(tx, ty, 6.2 * u, 0, T); g.fill();
        g.fillStyle = white(o.dim ? 0.75 : 1); g.beginPath(); g.arc(tx, ty, 4 * u, 0, T); g.fill();
    }
}
