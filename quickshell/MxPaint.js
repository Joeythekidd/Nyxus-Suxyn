// MxPaint.js - THEME MASTER kit: the Canvas painters for the ONE light (the vitals gauge, the live graph, the core
// strip). Pure functions of a 2D context and a token bag, so the widget column and any other surface paint the same
// reading. `k` (the token bag): { deep, warm, L, L2, core, ember, ember2, line, glow (0..1; 0 = no halo), hot }
.pragma library

function css(c, a) {
    return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + (a === undefined ? c.a : Math.max(0, Math.min(1, a))) + ")";
}

// The gauge, on the target's 74 px drawing scaled to `S`: a deep groove track (78 % of the circle, open at the
// foot), a hairline just outside it, the reading as an arc of light (deep end at its start, full at the reading) in a
// soft glow, and a bright tip. At zero there is no arc and no tip: the groove alone.
function ring(g, S, p0, k) {
    var u = S / 74, c = S / 2, R = 30 * u, G = 0.78;
    var a0 = (90 + 360 * (1 - G) / 2) * Math.PI / 180, sweep = 2 * Math.PI * G;
    var p = Math.max(0, Math.min(1, p0));
    g.lineCap = "round";
    // the groove: deep, with the shade of its upper wall and a breath of light on the wall that faces up
    g.lineWidth = 7 * u; g.strokeStyle = css(k.deep, 1);
    g.beginPath(); g.arc(c, c, R, a0, a0 + sweep); g.stroke();
    g.lineCap = "butt";
    g.lineWidth = Math.max(0.8, 0.8 * u); g.strokeStyle = css(k.warm, 0.06);
    g.beginPath(); g.arc(c, c, R + 3.6 * u, a0, a0 + sweep); g.stroke();
    var wl = g.createLinearGradient(0, c - R, 0, c + R);
    wl.addColorStop(0, css(k.warm, 0)); wl.addColorStop(0.55, css(k.warm, 0.02)); wl.addColorStop(1, css(k.warm, 0.07));
    g.strokeStyle = wl; g.beginPath(); g.arc(c, c, R - 3.6 * u, a0, a0 + sweep); g.stroke();
    if (p <= 0.002) return;
    var ae = a0 + sweep * p;
    var hi = k.hot ? k.ember : k.L, lo = k.hot ? k.ember2 : k.L2;
    function grad(a) {
        var gr = g.createLinearGradient(c - R, c + R, c + R, c - R);
        gr.addColorStop(0, css(lo, a)); gr.addColorStop(1, css(hi, a));
        return gr;
    }
    g.lineCap = "round";
    // the glow: the arc under a 2.2 px blur, laid as widening strokes (wide and faint first)
    if (k.glow > 0) {
        var lay = [[12.4, 0.030], [10.0, 0.050], [8.0, 0.085], [6.2, 0.13], [4.8, 0.16]];
        for (var i = 0; i < lay.length; i++) {
            g.lineWidth = lay[i][0] * u; g.strokeStyle = grad(lay[i][1] * k.glow);
            g.beginPath(); g.arc(c, c, R, a0, ae); g.stroke();
        }
    }
    g.lineWidth = 3.6 * u; g.strokeStyle = grad(1);
    g.beginPath(); g.arc(c, c, R, a0, ae); g.stroke();
    // the tip
    var tx = c + R * Math.cos(ae), ty = c + R * Math.sin(ae);
    if (k.glow > 0) {
        var hg = g.createRadialGradient(tx, ty, 0, tx, ty, 7.5 * u);
        hg.addColorStop(0, css(hi, 0.75 * k.glow)); hg.addColorStop(0.35, css(hi, 0.36 * k.glow)); hg.addColorStop(0.7, css(hi, 0.09 * k.glow)); hg.addColorStop(1, css(hi, 0));
        g.fillStyle = hg; g.beginPath(); g.arc(tx, ty, 7.5 * u, 0, 2 * Math.PI); g.fill();
    }
    g.fillStyle = css(k.core, 1); g.beginPath(); g.arc(tx, ty, 2.3 * u, 0, 2 * Math.PI); g.fill();
}

// where a series' newest point sits (for a caller that wants to lay something on it): {x, y} or null
function tipOf(w, h, s) {
    if (!s || !s.pts || s.pts.length < 2) return null;
    var v = Math.max(0, Math.min(1, s.pts[s.pts.length - 1]));
    return { x: w - 2, y: h - 4 - v * (h - 10) };
}

// The live graph on a Deep bed: a faint mid rail, then each series (quietest first) as a smoothed line. The first is
// SOFT WHITE (never the light) over a faint area of the light that dies by three quarters of the way down, and ends in
// a glowing tip of the light; a second and third series are the same white, quieter, with a small plain end.
// A series' points sit at the right edge and fill leftward (`cap` = how many make a full width).
function graph(c, w, h, g, k) {
    c.reset();
    c.strokeStyle = css(k.warm, 0.035); c.lineWidth = 1;
    var my = Math.round(h / 2) + 0.5; c.beginPath(); c.moveTo(0, my); c.lineTo(w, my); c.stroke();
    if (!g || !g.series) return;
    var order = g.series.slice().sort(function (a, b) { return b.tone - a.tone; });
    for (var si = 0; si < order.length; si++) {
        var s = order[si], n = s.pts ? s.pts.length : 0;
        if (n < 2) continue;
        var cap = s.cap > 1 ? s.cap : n, xs = [], ys = [], top = h;
        for (var i = 0; i < n; i++) {
            xs.push((cap - n + i) / (cap - 1) * w);
            var y = h - 4 - Math.max(0, Math.min(1, s.pts[i])) * (h - 10);
            ys.push(y); if (y < top) top = y;
        }
        function trace() {
            c.beginPath(); c.moveTo(xs[0], ys[0]);
            for (var q = 1; q < n; q++) c.quadraticCurveTo(xs[q - 1], ys[q - 1], (xs[q - 1] + xs[q]) / 2, (ys[q - 1] + ys[q]) / 2);
            c.lineTo(xs[n - 1], ys[n - 1]);
        }
        c.lineJoin = "round"; c.lineCap = "round";
        if (s.tone === 0) {
            var ar = c.createLinearGradient(0, top, 0, h);
            ar.addColorStop(0, css(k.L, 0.17)); ar.addColorStop(0.75, css(k.L, 0)); ar.addColorStop(1, css(k.L, 0));
            trace(); c.lineTo(xs[n - 1], h); c.lineTo(xs[0], h); c.closePath(); c.fillStyle = ar; c.fill();
        }
        trace();
        c.strokeStyle = css(k.line, s.tone === 0 ? k.line.a : (s.tone === 1 ? 0.40 : 0.24));
        c.lineWidth = s.tone === 0 ? 1.25 : 1; c.stroke();
        var tx = xs[n - 1] - 2, ty = ys[n - 1];
        if (s.tone === 0) {
            var hi = k.hot ? k.ember : k.L;
            if (k.glow > 0) {
                var hg = c.createRadialGradient(tx, ty, 0, tx, ty, 8);
                hg.addColorStop(0, css(hi, 0.75 * k.glow)); hg.addColorStop(0.35, css(hi, 0.36 * k.glow)); hg.addColorStop(0.7, css(hi, 0.09 * k.glow)); hg.addColorStop(1, css(hi, 0));
                c.fillStyle = hg; c.beginPath(); c.arc(tx, ty, 8, 0, 2 * Math.PI); c.fill();
            }
            c.fillStyle = css(k.core, 1); c.beginPath(); c.arc(tx, ty, 2.4, 0, 2 * Math.PI); c.fill();
        } else {
            c.fillStyle = css(k.line, s.tone === 1 ? 0.62 : 0.40); c.beginPath(); c.arc(tx + 0.5, ty, 1.5, 0, 2 * Math.PI); c.fill();
        }
    }
}

// The core strip: each core a slot in the bed (a faint foot), lit from the floor up to its load by the light (deep
// end at the foot); a core that runs hot is ember.
function cores(c, w, h, cs, k, hotAt) {
    c.reset();
    if (!cs || cs.length === 0) return;
    var n = cs.length, gap = 2, pitch = (w + gap) / n;
    for (var i = 0; i < n; i++) {
        var x0 = Math.round(i * pitch), x1 = Math.round((i + 1) * pitch - gap), bw = Math.max(1, x1 - x0);
        var v = Math.max(0, Math.min(1, cs[i])), bh = Math.max(1, Math.round(v * h));
        c.fillStyle = css(k.warm, 0.07); c.fillRect(x0, h - 1, bw, 1);
        if (v <= 0.01) continue;
        var hot = v >= hotAt, gr = c.createLinearGradient(0, h, 0, h - bh);
        gr.addColorStop(0, css(hot ? k.ember2 : k.L2, 0.55)); gr.addColorStop(1, css(hot ? k.ember : k.L, 0.55 + 0.45 * v));
        c.fillStyle = gr; c.fillRect(x0, h - bh, bw, bh);
        c.fillStyle = css(hot ? k.ember : k.L, 1); c.fillRect(x0, h - bh, bw, 1);
    }
}
