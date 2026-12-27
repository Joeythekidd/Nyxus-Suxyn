.pragma library
// CalcGraph.js — the maths of the Calculator's Graph mode, with no drawing and no process. The formulas come
// from CalcEngine.compile (the same parser as the keypad: no eval). Tested under node/Qt's JS engine.

// a "nice" grid step (1, 2, 5 x 10^n) giving about `target` lines across `span`
function niceStep(span, target) {
    var raw = span / Math.max(1, target);
    var p = Math.pow(10, Math.floor(Math.log(raw) / Math.LN10));
    var m = raw / p;
    return (m < 1.5 ? 1 : m < 3.5 ? 2 : m < 7.5 ? 5 : 10) * p;
}

// digits after the point that a step needs
function decimals(step) {
    if (step >= 1) return 0;
    return Math.min(8, Math.ceil(-Math.log(step) / Math.LN10 - 1e-9));
}

// a number as an axis label / readout: no float noise, no needless zeros, exponent form when huge or tiny
function fmt(v, step) {
    if (!isFinite(v)) return "–";
    if (Math.abs(v) < (step || 1e-9) * 1e-6) return "0";
    var a = Math.abs(v);
    if (a >= 1e7 || (a < 1e-4 && a > 0)) return v.toExponential(2).replace(/\.?0+e/, "e").replace("e+", "e");
    var d = step ? decimals(step) : 4;
    var s = v.toFixed(Math.max(d, step ? 0 : 4));
    if (!step) s = s.replace(/\.?0+$/, "");
    return s.replace("-", "−");
}

// readout digits: 6 significant figures, trimmed
function fmtVal(v) {
    if (!isFinite(v)) return "undefined";
    var a = Math.abs(v);
    if (a < 1e-11) return "0";
    if (a !== 0 && (a >= 1e9 || a < 1e-5)) return v.toExponential(4).replace(/\.?0+e/, "e").replace("e+", "e").replace("-", "−");
    var s = String(Number(v.toPrecision(7)));
    return s.replace("-", "−");
}

// sample f at px columns `step` apart: returns the y values (NaN where undefined)
function sample(f, x0, ppu, w, step) {
    var n = Math.floor(w / step) + 1, ys = new Array(n);
    for (var i = 0; i < n; i++) {
        var y = f(x0 + (i * step) / ppu);
        ys[i] = (typeof y === "number" && isFinite(y)) ? y : NaN;
    }
    return ys;
}

// a jump between two neighbouring samples that is really an asymptote / break: no line is drawn across it
function isBreak(y0, y1, hPx, ppu) {
    if (isNaN(y0) || isNaN(y1)) return true;
    var d = Math.abs(y1 - y0) * ppu;
    if (d > hPx * 3) return true;
    return (y0 > 0) !== (y1 > 0) && d > hPx * 0.8;
}

function bisect(h, a, b) {
    var ha = h(a), hb = h(b);
    if (!isFinite(ha) || !isFinite(hb)) return NaN;
    for (var i = 0; i < 60; i++) {
        var m = (a + b) / 2, hm = h(m);
        if (!isFinite(hm)) return NaN;
        if ((hm > 0) === (ha > 0)) { a = m; ha = hm; } else { b = m; hb = hm; }
    }
    return (a + b) / 2;
}

// zeros of f (or crossings of f and g when g is given) from the samples already taken. A sign change that is
// really an asymptote (the value at the found point is not near zero) is dropped.
function crossings(f, g, ys, gs, x0, ppu, step) {
    var out = [], n = ys.length;
    function d(i) { return g ? ys[i] - gs[i] : ys[i]; }
    function h(x) { return g ? f(x) - g(x) : f(x); }
    for (var i = 0; i < n - 1; i++) {
        var a = d(i), b = d(i + 1);
        if (isNaN(a) || isNaN(b)) continue;
        var xa = x0 + (i * step) / ppu, xb = x0 + ((i + 1) * step) / ppu, r = NaN;
        if (a === 0) r = xa;
        else if ((a > 0) !== (b > 0) && b !== 0) r = bisect(h, xa, xb);
        else if (b === 0 && i === n - 2) r = xb;
        if (isNaN(r)) continue;
        var hv = h(r), scale = Math.max(1, Math.abs(f(r)));
        if (!isFinite(hv) || Math.abs(hv) > 1e-6 * scale) continue;
        if (out.length && Math.abs(r - out[out.length - 1]) < 0.5 / ppu) continue;
        out.push(r);
        if (out.length >= 24) break;
    }
    return out;
}

// the point of `list` ({x,y}) nearest the pixel (px,py) inside `rad` pixels, or null
function nearest(list, px, py, rad, toX, toY) {
    var best = null, bd = rad * rad;
    for (var i = 0; i < list.length; i++) {
        var dx = toX(list[i].x) - px, dy = toY(list[i].y) - py, dd = dx * dx + dy * dy;
        if (dd <= bd) { bd = dd; best = list[i]; }
    }
    return best;
}
