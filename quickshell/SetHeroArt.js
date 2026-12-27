.pragma library
// SetHeroArt.js - the thing a Settings page, a room or a device is about, DRAWN (SetHeroArt.qml shows it).
// T-0184 (the owner, 2026-12-24, of app icons on glass tiles beside bare flat drawings: "because some of these bigger icons
// are colored and the smaller ones arent ... they look unfined"): there is ONE family now, drawn in the first part of this
// file. The second part is the older house drawing, black from the glass in white light: the Magma look alone still shows it.
// Last: which drawing a page, a room and a tile opens with.

// ════════ T-0184: ONE FAMILY ═══════════════════════════════════════════════════════════════════════════════════════════
// Every picture Settings draws belongs to the set of the app icons (icons/nyxus-4k/scalable/apps, docs/ICONS-4K.md): the
// same dark glass tile (art-plate.svg, the app plate as the theme's files draw it) and on it a glyph drawn by the rules of
// those files. The app icons' own 256 grid, the glyph in the middle 130 of it around (128, 124); bodies in white, the second
// part in white at half strength, a detail cut into a white body in ink; outlines 10 wide, marks 8 to 12, round ends. (Until
// T-0185 colour was an accent, sapphire the net, emerald "good", amber "look out", rose sound and "off": see below.) A
// drawing is a list of parts, so the same list is painted on a canvas (paintTile) and written as an SVG (svg: the test
// and the contact sheet read that).
//   glyph(kind, state, { mono, accent })   the parts: { d, f | s, w, o, m } a path filled or stroked (m: turned), { t, x, y, px, wt, f } a word
//   mono     (says nothing since T-0185: every drawing is the one without colour; an accent is white, or ink on white)
//   accent   what SetThings.artInk answers for a guard: "E" whole, "A" off or partly on, "" not read yet
// `state` is what the pages always handed in: { v: 0..1, on: bool, n: count, m, wait, vol, t, d, face }.
// T-0185 (the owner, 2026-12-24: "lets go with the pure white on the dark black glass system wide", "Use pure white
// monochrome icons everywhere", colour "strictly for live status", and of this window: "removing the orange accent on
// Startup apps and the blue accent on Browser"): a drawing is WHITE. Its bodies are #FFFFFF, a second part is the same
// white at half strength (tone v), a detail on a white body is cut in the tile's black, and there is no accent colour,
// no gradient and no shadow under a part: the theme's files are drawn that way now, and this is the same family. A
// state is told by the shape (a level, a slash, a count), as it always also was. `mono` and `accent` say nothing more.
var WHITE = "#FFFFFF", HALF = 0.5;
var FLAT = { k: "#08070A", x: "#08070A" };       // cut into a white body; the glass under a badge: the tile's black
function n2(v) { return Math.round(v * 100) / 100; }
function rr(x, y, w, h, r) {
    return "M" + n2(x + r) + " " + n2(y) + "h" + n2(w - 2 * r) + "a" + r + " " + r + " 0 0 1 " + r + " " + r + "v" + n2(h - 2 * r) + "a" + r + " " + r + " 0 0 1 -" + r + " " + r
         + "h" + n2(2 * r - w) + "a" + r + " " + r + " 0 0 1 -" + r + " -" + r + "v" + n2(2 * r - h) + "a" + r + " " + r + " 0 0 1 " + r + " -" + r + "z";
}
function ci(x, y, r) { return "M" + n2(x - r) + " " + n2(y) + "a" + r + " " + r + " 0 1 1 " + n2(2 * r) + " 0a" + r + " " + r + " 0 1 1 " + n2(-2 * r) + " 0z"; }
function hole(x, y, r) { return "M" + n2(x - r) + " " + n2(y) + "a" + r + " " + r + " 0 1 0 " + n2(2 * r) + " 0a" + r + " " + r + " 0 1 0 " + n2(-2 * r) + " 0z"; }
function polar(x, y, r, deg) { var t = deg * Math.PI / 180; return n2(x + r * Math.cos(t)) + " " + n2(y + r * Math.sin(t)); }
// an open arc, clockwise from a0 to a1 in degrees (0 = east, 90 = down, 270 = up)
function arcD(x, y, r, a0, a1) {
    var sweep = Math.min(359.9, a1 - a0);
    return "M" + polar(x, y, r, a0) + "A" + r + " " + r + " 0 " + (sweep > 180 ? 1 : 0) + " 1 " + polar(x, y, r, a0 + sweep);
}
// a toothed wheel with its hole
function gearD(x, y, ro, ri, teeth, rh, turn) {
    var d = "", step = 360 / teeth, a = step * 0.31, b = step * 0.17;
    for (var i = 0; i < teeth; i++) {
        var t = (turn || 0) + i * step;
        d += (i ? "L" : "M") + polar(x, y, ri, t - a) + "L" + polar(x, y, ro, t - b) + "A" + ro + " " + ro + " 0 0 1 " + polar(x, y, ro, t + b)
           + "L" + polar(x, y, ri, t + a) + "A" + ri + " " + ri + " 0 0 1 " + polar(x, y, ri, t + step - a);
    }
    return d + "z" + hole(x, y, rh);
}
function pen(mono) {
    var L = [];
    function tone(p, m) { return "esar".indexOf(p) >= 0 ? (m || "p") : p; }      // (T-0185: an accent is white, or ink on white)
    var g = {
        L: L, mono: mono,
        // (the last argument: what an accent is without colour, where pearl would vanish into a pearl body)
        fill: function (d, p, o, m) { L.push({ d: d, f: tone(p, m), o: o === undefined ? 1 : o }); },
        line: function (d, p, w, o, m) { L.push({ d: d, s: tone(p, m), w: w, o: o === undefined ? 1 : o }); },
        word: function (t, x, y, px, p, wt, face) { L.push({ t: String(t), x: x, y: y, px: px, f: tone(p, "k"), wt: wt || 700, face: face || "Inter", o: 1 }); },
        // every part from `from` on, turned about a point and moved
        turn: function (from, deg, x, y, dx, dy) { for (var i = from; i < L.length; i++) L[i].m = [deg, x, y, x + (dx || 0), y + (dy || 0)]; },
        // not connected, not in use: the thing in quiet silver, no colour
        quiet: function () {
            for (var i = 0; i < L.length; i++) { var e = L[i], key = e.f !== undefined ? "f" : "s"; if (FLAT[e[key]] === undefined) e[key] = "v"; e.o *= 0.8; }
        },
        // switched off, muted: the sign dimmed under a slash at full strength, as the theme's status signs say it
        off: function () {
            for (var i = 0; i < L.length; i++) L[i].o *= 0.4;
            g.line("M74 70L182 178", "r", 11);
        },
        // a count on a small disc at the top right, on a ring of the tile's glass
        badge: function (count, p, ink) {
            g.fill(ci(178, 76, 29), "x"); g.fill(ci(178, 76, 23), p, 1, "p");
            g.word(count > 9 ? "9+" : count, 178, 77, count > 9 ? 24 : 30, mono ? "k" : ink);
        },
        check: function (x, y, k, p, w) { g.line("M" + n2(x - 24 * k) + " " + n2(y) + "l" + n2(18 * k) + " " + n2(18 * k) + " " + n2(32 * k) + " " + n2(-36 * k), p, w); },
        cross: function (x, y, k, p, w) { g.line("M" + n2(x - k) + " " + n2(y - k) + "l" + n2(2 * k) + " " + n2(2 * k) + "M" + n2(x + k) + " " + n2(y - k) + "l" + n2(-2 * k) + " " + n2(2 * k), p, w); },
        // a gauge on a ring: the whole ring quiet, the reading in pearl (or `p`) from the top
        gauge: function (x, y, r, v, w, p) {
            var t = Math.max(0, Math.min(1, v));
            g.line(ci(x, y, r), "v", w, 0.45);
            if (t >= 0.995) g.line(ci(x, y, r), p || "p", w); else if (t > 0.01) g.line(arcD(x, y, r, 270, 270 + 360 * t), p || "p", w);
        }
    };
    return g;
}
function lim(v, d) { return v === undefined || v === null || isNaN(v) ? d : Math.max(0, Math.min(1, Number(v))); }
var SHIELD = "M128 64l52 19v40c0 33-22 55-52 65-30-10-52-32-52-65V83z";
var CLOUD = "M93 167a26 26 0 0 1-3-51.8 34 34 0 0 1 65-7A30 30 0 0 1 163 167z";
var SCREEN = rr(60, 68, 136, 94, 14);
function stand(g) { g.line("M128 164v14M100 182h56", "p", 10); }
var GLYPH = {
    // ── screens and machines ──
    laptop: function (g, s) {
        g.line(rr(78, 74, 100, 72, 12), "p", 10); g.fill(rr(92, 88, 72, 44, 4), "v"); g.line("M60 170h136", "p", 12);
        if (s.on === false) g.quiet();
    },
    // (its glass stays dark: the Display page writes the resolution on it. As a sound output it carries the volume.)
    monitor: function (g, s) {
        g.line(SCREEN, "p", 10); g.fill(rr(72, 80, 112, 70, 5), "v", 0.2); stand(g);
        if (s.vol !== undefined) {
            var v = lim(s.vol, 0); g.line("M84 138h88", "p", 8, 0.3); if (v > 0.02) g.line("M84 138h" + n2(88 * v), "r", 8);
            if (s.on === false) g.off();
        }
    },
    tower: function (g, s) {
        g.line(rr(90, 58, 76, 132, 15), "p", 10); g.line("M110 84h36", "p", 9); g.line("M110 104h36", "v", 9); g.fill(ci(128, 158, 10), "p");
    },
    // ── sound ──
    speaker: function (g, s) {
        var mute = s.on === false;
        g.line(rr(86, 58, 84, 132, 17), "p", 10); g.fill(ci(128, 88, 10), "p");
        if (s.v !== undefined && !mute) g.gauge(128, 142, 24, s.v, 8); else g.line(ci(128, 142, 24), "p", 8);
        g.fill(ci(128, 142, 9), "r");
        if (mute) g.off();
    },
    headphones: function (g, s) {
        var band = "M76 140v-16a52 52 0 0 1 104 0v16";
        if (s.vol !== undefined && s.on !== false) {      // as the sound output: the band carries the volume, left cup to right
            var v = lim(s.vol, 0); g.line(band, "v", 10, 0.45);
            if (v > 0.02) g.line("M76 140v-16" + (v > 0.12 ? "A52 52 0 0 1 " + polar(128, 124, 52, 180 + 180 * Math.min(1, (v - 0.12) / 0.76)) : "") + (v >= 0.99 ? "v16" : ""), "p", 10);
        } else g.line(band, "p", 10);
        g.fill(rr(64, 130, 30, 50, 13), "p"); g.fill(rr(162, 130, 30, 50, 13), "p"); g.line("M79 146v18M177 146v18", "r", 7, 1, "k");
        if (s.on === false) g.quiet();
    },
    mic: function (g, s) {
        g.fill(rr(108, 56, 40, 78, 20), "p"); g.line("M118 84h20M118 100h20", "r", 7, 1, "k");
        g.line("M92 118a36 36 0 0 0 72 0", "p", 9); g.line("M128 156v26M106 184h44", "p", 9);
        if (s.on === false) g.off();
    },
    // ── wireless ──
    // the rune of the theme's own sign (docs/ICONS-4K.md), one outline; a point beside it for each thing connected
    bluetooth: function (g, s) {
        // the mark as the world knows it: the rune in white on a blue lozenge (without colour: the rune in its outline)
        g.fill(rr(84, 58, 88, 132, 44), s.on === false ? "v" : "s", 1, "x");
        if (g.mono) g.line(rr(84, 58, 88, 132, 44), "p", 8);
        g.line("M107 102L149 146L128 168V80L149 102L107 146", "p", 9);
        if (s.on === false) { g.off(); return; }
        var at = [[192, 124], [64, 124], [192, 96], [64, 152], [192, 152], [64, 96]];
        for (var i = 0; i < Math.min(6, s.n || 0); i++) g.fill(ci(at[i][0], at[i][1], 7), "p");
    },
    wifi: function (g, s) {
        var lv = s.on === false ? 0 : s.v === undefined ? 3 : Math.ceil(lim(s.v, 0) * 3), r = [30, 56, 82];
        for (var i = 0; i < 3; i++) g.line(arcD(128, 166, r[i], 225, 315), i < lv ? "s" : "p", 13, i < lv ? 1 : 0.4);
        g.fill(ci(128, 166, 11), "p", lv > 0 || s.on === false ? 1 : 0.4);
        if (s.on === false) g.off();
    },
    // one network's strength (s.n = 1..4: the point and the arcs reached)
    signal: function (g, s) {
        var r = [30, 56, 82];
        for (var i = 0; i < 3; i++) g.line(arcD(128, 166, r[i], 225, 315), "p", 13, i < (s.n || 0) - 1 ? 1 : 0.4);
        g.fill(ci(128, 166, 11), "p");
    },
    wired: function (g, s) {
        var up = s.on !== false;
        g.line("M128 104v20M86 146v-22h84v22", "p", 9); g.fill(rr(102, 64, 52, 40, 10), "p");
        g.fill(rr(62, 146, 48, 38, 10), up ? "s" : "p", up ? 1 : 0.4); g.fill(rr(146, 146, 48, 38, 10), up ? "s" : "p", up ? 1 : 0.4);
    },
    plane: function (g, s) {
        g.fill("M128 58c7 0 11 9 11 20v24l52 34v14l-52-15v25l16 12v10l-27-7-27 7v-10l16-12v-25l-52 15v-14l52-34V78c0-11 4-20 11-20z", "p");
        g.turn(0, 45, 128, 124, 7, -7);
    },
    // ── the desktop ──
    look: function (g, s) {         // how it looks: one disc, half light and half glass
        g.line(ci(128, 124, 56), "p", 10); g.fill("M128 84a40 40 0 0 1 0 80z", "p"); g.fill("M128 84a40 40 0 0 0 0 80z", "v", 0.3);
    },
    grid: function (g, s) {         // the apps, and the one that opens a kind of file
        g.fill(rr(68, 64, 52, 52, 14), "p"); g.fill(rr(136, 64, 52, 52, 14), "p"); g.fill(rr(68, 132, 52, 52, 14), "p");
        g.fill(ci(162, 158, 26), "v"); g.check(162, 158, 0.5, "k", 8);
    },
    window: function (g, s) {
        g.line(rr(64, 72, 128, 104, 16), "p", 10); g.line("M64 102h128", "p", 8); g.fill(ci(84, 88, 5), "v"); g.fill(ci(102, 88, 5), "v");
    },
    // ── people ──
    person: function (g, s) {
        if (s.t) { g.fill(ci(128, 124, 58), "p"); g.word(s.t, 128, 127, 68, "k", 600); return; }      // a person by their initial
        g.fill(ci(128, 92, 28), "p"); g.fill("M74 180c0-30 24-48 54-48s54 18 54 48a6 6 0 0 1-6 6H80a6 6 0 0 1-6-6z", "p");
    },
    // ── input ──
    mouse: function (g, s) {
        g.line(rr(90, 60, 76, 128, 38), "p", 10); g.line("M128 84v24", "v", 11);
        if (s.on === false) g.quiet();
    },
    // a handset: its glass, the ear slit over it, the bar under it
    phone: function (g, s) {
        g.line(rr(88, 56, 80, 136, 20), "p", 10); g.fill(rr(102, 82, 52, 76, 5), "v"); g.line("M118 69h20", "p", 7); g.line("M116 174h24", "p", 7);
        if (s.on === false) g.quiet();
    },
    keyboard: function (g, s) {
        g.line(rr(56, 84, 144, 82, 15), "p", 10);
        for (var i = 0; i < 10; i++) g.fill(ci(82 + (i % 5) * 23, i < 5 ? 108 : 126, 5.5), "p");
        g.line("M102 146h52", "v", 9);
        if (s.on === false) g.quiet();
    },
    // ── time, protection, power, storage ──
    clock: function (g, s) {
        g.line(ci(128, 124, 55), "p", 10); g.line("M128 78v8M128 162v8M82 124h8M166 124h8", "p", 7, 0.6); g.line("M128 94v30l22 14", "p", 10); g.fill(ci(128, 124, 8), "v");
    },
    globe: function (g, s) {
        g.fill(ci(128, 124, 56), "s", 1, "x");
        g.line("M72 124h112M128 68c-24 16-24 96 0 112M128 68c24 16 24 96 0 112M82 96c28 12 64 12 92 0M82 152c28-12 64-12 92 0", "p", 7); g.line(ci(128, 124, 56), "p", 8);
    },
    // a guard says how things stand: whole = emerald and a tick, partly = amber and how many stand, off = amber and a cross,
    // not read yet = no colour and no claim. s.n of s.m protections (or on / off).
    shield: function (g, s, o) {
        var m = s.m || 1, k = s.n === undefined ? (s.on === false ? 0 : m) : s.n, wait = s.wait === true;
        var tone = wait ? "" : o.accent ? o.accent.toLowerCase() : k >= m ? "e" : "a", mark = "p";
        if (tone === "" || g.mono) g.fill(SHIELD, "v", 0.22); else g.fill(SHIELD, tone);
        g.line(SHIELD, "p", 8);
        if (wait) { g.fill(ci(106, 124, 7), "p", 0.7); g.fill(ci(128, 124, 7), "p", 0.7); g.fill(ci(150, 124, 7), "p", 0.7); }
        else if (k >= m) g.check(128, 124, 1, mark, 12);
        else if (k <= 0) g.cross(128, 122, 17, mark, 12);
        else {
            g.word(k, 128, m <= 4 ? 114 : 124, 56, mark);
            if (m <= 4) for (var i = 0; i < m; i++) g.fill(ci(128 + (i - (m - 1) / 2) * 17, 152, 5), mark, i < k ? 1 : 0.4);
        }
    },
    wall: function (g, s, o) {
        for (var r = 0, y; r < 3; r++) {
            y = 72 + r * 38;
            if (r === 1) { g.fill(rr(64, y, 26, 28, 7), "p"); g.fill(rr(98, y, 60, 28, 7), "p"); g.fill(rr(166, y, 26, 28, 7), "p"); }
            else { g.fill(rr(64, y, 60, 28, 7), "p"); g.fill(rr(132, y, 60, 28, 7), "p"); }
        }
        if (s.wait) return;                  // not read yet: the wall stands, nothing is claimed
        var up = s.on !== false, tone = o.accent ? o.accent.toLowerCase() : up ? "e" : "a";
        g.fill(ci(166, 158, 34), "x"); g.fill(ci(166, 158, 27), tone, 1, "p");
        if (up) g.check(165, 158, 0.52, g.mono ? "k" : "p", 9); else g.cross(166, 158, 9, g.mono ? "k" : "p", 9);
    },
    battery: function (g, s) {
        var v = lim(s.v, 0), w = Math.max(10, 94 * v);
        g.line(rr(60, 88, 124, 72, 17), "p", 10); g.fill(rr(192, 110, 12, 28, 5), "p");
        if (v > 0.02) g.fill(rr(75, 103, n2(w), 42, Math.min(7, w / 2)), v <= 0.2 ? "a" : "e");
        else { g.line("M122 108v18", "r", 9); g.fill(ci(122, 141, 5.5), "r"); }
        if (s.on) { g.line("M128 100l-17 27h17l-6 21 23-29h-17z", "x", 10); g.fill("M128 100l-17 27h17l-6 21 23-29h-17z", "p"); }
    },
    disk: function (g, s) {
        var v = lim(s.v, 0);
        g.line(rr(72, 64, 112, 120, 17), "p", 10);
        if (s.v !== undefined) g.gauge(128, 112, 29, Math.max(0.03, v), 8, v >= 0.9 ? "a" : "p"); else g.line(ci(128, 112, 29), "p", 8);
        g.fill(ci(128, 112, 8), "v"); g.line("M92 164h30", "p", 8); g.fill(ci(162, 164, 6.5), "e");
    },
    // what is plugged in and can be taken out: a drive lying flat under the mark of "eject". (T-0185: Drives stood under
    // Storage's own disk, and the two could not be told apart on a small tile. Storage keeps the disk and its gauge.)
    drives: function (g, s) {
        g.fill("M128 60l46 42H82z", "p"); g.line("M128 60l46 42H82z", "p", 8); g.line("M86 122h84", "p", 13);
        g.fill(rr(60, 142, 136, 46, 15), "p"); g.line("M82 165h46", "k", 8, 0.42); g.fill(ci(170, 165, 7), "s", 1, "k");
        if (s.on === false) g.quiet();
    },
    stick: function (g, s) {
        g.line(rr(103, 58, 50, 44, 8), "p", 9); g.fill(rr(113, 72, 10, 14, 2), "p"); g.fill(rr(133, 72, 10, 14, 2), "p");
        g.fill(rr(86, 98, 84, 92, 17), "p"); g.line("M110 124h36", "k", 8, 0.42);
        if (s.on === false) g.fill(ci(128, 160, 8), "k", 0.35); else g.fill(ci(128, 160, 8), "s", 1, "k");
    },
    // ── change and safety ──
    update: function (g, s) {
        var bad = s.on === false, c = s.n || 0, mark = g.mono ? "k" : "p";
        g.fill(ci(128, 124, 53), bad ? "a" : "e"); g.line(ci(128, 124, 53), "p", 8);
        if (bad) { g.line("M128 98v30", mark, 12); g.fill(ci(128, 148, 7), mark); }
        else if (c > 0) g.line("M128 152V98M106 118l22-22 22 22", mark, 12);
        else g.check(128, 124, 1, mark, 12);
        if (c > 0 && !bad) g.badge(c, "p", "k");
    },
    vault: function (g, s) {
        g.line(rr(64, 62, 128, 118, 18), "p", 10); g.line("M88 186v8M168 186v8", "p", 10);
        g.gauge(128, 121, 30, s.v === undefined ? 1 : Math.max(0.03, lim(s.v, 1)), 8);
        g.line("M128 121v-14M128 121l12 8M128 121l-12 8", "v", 7); g.fill(ci(128, 121, 7), "p");
    },
    undo: function (g, s) {         // back to an earlier day: the arrow that turns back round a clock's hands
        g.line("M178 124a50 50 0 1 1-18-38.4", "p", 11); g.line("M166 62v28h-28", "p", 11); g.line("M128 100v26l16 10", "v", 10);
    },
    chip: function (g, s) {
        g.line("M104 62v16M128 62v16M152 62v16M104 170v16M128 170v16M152 170v16M66 100h16M66 124h16M66 148h16M174 100h16M174 124h16M174 148h16", "p", 8);
        g.fill(rr(82, 78, 92, 92, 15), "p");
        g.fill(rr(104, 100, 48, 48, 9), "k", 0.5);
        if (s.v !== undefined) { g.line(ci(128, 124, 13), "p", 6, 0.35); g.line(arcD(128, 124, 13, 270, 270 + 360 * Math.max(0.04, lim(s.v, 0))), "p", 6); }
    },
    pulse: function (g, s) {
        g.line(rr(66, 76, 124, 96, 18), "p", 10); g.line("M84 130h18l10-24 16 44 12-30 8 10h24", "e", 9);
    },
    // an eye: its iris rose while something is looking or listening
    eye: function (g, s) {
        g.line("M58 124c20-32 44-48 70-48s50 16 70 48c-20 32-44 48-70 48s-50-16-70-48z", "p", 10);
        g.fill(ci(128, 124, 25), s.on ? "r" : "v"); g.fill(ci(128, 124, 10), s.on && !g.mono ? "p" : "k");
        if (s.on) { g.fill(ci(186, 74, 20), "x"); g.fill(ci(186, 74, 13), "r"); }      // in use now: the live point
    },
    // what an app may use: the key to it (T-0185: App permissions stood under Privacy's eye). The live point as on the
    // eye: something is looking or listening now.
    key: function (g, s) {
        g.fill(ci(92, 124, 35) + hole(84, 124, 12), "p");
        g.line("M122 124H200", "p", 16); g.line("M174 124v27M198 124v20", "p", 14);
        g.turn(0, 45, 128, 124, 0, -4);
        if (s.on) { g.fill(ci(186, 74, 20), "x"); g.fill(ci(186, 74, 13), "r"); }
    },
    cloud: function (g, s) {
        g.fill(CLOUD, "p");
        if (s.n > 0) g.word(s.n > 99 ? "99+" : s.n, 126, 142, s.n > 9 ? 34 : 42, "k"); else g.line("M112 140h30M127 125v30", "k", 8, 0.5);
    },
    // the settings sheet going back to the start
    reset: function (g, s) {
        g.fill("M76 62h58l32 32v70a14 14 0 0 1-14 14H76a14 14 0 0 1-14-14V76a14 14 0 0 1 14-14z", "p"); g.fill("M134 62l32 32h-20a12 12 0 0 1-12-12z", "v");
        g.line("M80 110h40M80 132h30", "k", 8, 0.42);
        g.fill(ci(160, 156, 40), "x"); g.fill(ci(160, 156, 33), "v");
        g.line("M176 156a16 16 0 1 1-5.5-12", "k", 7); g.line("M172 134v11h-11", "k", 7);
    },
    printer: function (g, s) {
        g.line("M96 98V68h64v30", "p", 10); g.fill(rr(64, 96, 128, 62, 15), "p"); if (s.on === false) g.fill(ci(170, 116, 6.5), "k", 0.3); else g.fill(ci(170, 116, 6.5), "e", 1, "k");
        g.line("M92 140h72v38a8 8 0 0 1-8 8h-56a8 8 0 0 1-8-8z", "x", 12); g.fill("M92 140h72v38a8 8 0 0 1-8 8h-56a8 8 0 0 1-8-8z", "p");
        g.line("M106 156h44M106 170h28", s.n > 0 ? "s" : "k", 6, s.n > 0 ? 1 : 0.5, "k");
    },
    keycaps: function (g, s) {
        g.line(rr(62, 88, 60, 72, 13), "p", 10); g.line("M78 132l14-16 14 16", "p", 9);
        g.fill(rr(131, 83, 68, 82, 16), "p"); g.word("K", 165, 126, 46, "k");
    },
    share: function (g, s) {
        g.line("M88 124l76-42M88 124l76 42", "v", 9); g.fill(ci(88, 124, 21), "p"); g.fill(ci(166, 82, 19), "p"); g.fill(ci(166, 166, 19), "p");
        if (s.on === false) g.quiet();
    },
    // one window in front of another
    // a saved arrangement of windows: one tall pane and two beside it (T-0185: Session Layouts stood under Multitasking's
    // two windows)
    layout: function (g, s) {
        g.fill(rr(60, 66, 64, 116, 13), "p"); g.fill(rr(136, 66, 60, 52, 13), "p"); g.fill(rr(136, 130, 60, 52, 13), "v");
        g.line("M76 86h32", "k", 8, 0.42);
    },
    windows: function (g, s) {
        g.line(rr(96, 68, 96, 78, 14), "v", 10); g.fill(rr(58, 100, 112, 90, 16), "x");
        g.fill(rr(64, 106, 100, 78, 14), "p"); g.line("M80 126h30", "k", 8, 0.42); g.fill(ci(146, 126, 5.5), "k", 0.42);
    },
    rooms: function (g, s) {
        var k = Math.max(1, Math.min(5, s.n || 3)), w = 128 / k, gap = k > 3 ? 6 : 9, at = s.at === undefined ? Math.floor(k * k / 2) : s.at;
        for (var i = 0; i < k * k; i++) g.fill(rr(64 + (i % k) * w + gap / 2, 60 + Math.floor(i / k) * w + gap / 2, n2(w - gap), n2(w - gap), k > 3 ? 4 : 8), i === at ? "p" : "v", i === at ? 1 : 0.55);
    },
    saver: function (g, s) {
        g.line(SCREEN, "p", 10); stand(g);
        g.fill("M134 86a30 30 0 1 0 26 44a25 25 0 0 1-26-44z", "p", s.on === false ? 0.4 : 1); g.fill(ci(92, 96, 4.5), "v"); g.fill(ci(160, 92, 3.5), "v");
    },
    lock: function (g, s) {
        g.line(s.on === false ? "M98 112V94a30 30 0 0 1 60 0" : "M98 112V94a30 30 0 0 1 60 0v18", "v", 12);
        g.fill(rr(74, 108, 108, 80, 18), "p"); g.fill(ci(128, 140, 10), "k"); g.line("M128 144v18", "k", 8);
    },
    type: function (g, s) {
        g.word("Aa", 128, 108, 84, "p", 600, s.face || "Inter");
        g.line("M72 172h112", "p", 8, 0.35); g.line("M72 172h" + n2(112 * Math.max(0.1, lim(s.v, 0.5))), "p", 8);
    },
    pointer: function (g, s) {
        g.line("M88 66v98l27-24 20 42 17-8-20-41 36-3z", "p", 8); g.fill("M88 66v98l27-24 20 42 17-8-20-41 36-3z", "p");
    },
    widgets: function (g, s) {
        g.fill(rr(64, 62, 58, 58, 15), "p"); g.line("M93 78v14l10 7", "k", 7, 0.5); g.fill(rr(134, 62, 58, 58, 15), "v");
        g.fill(rr(64, 132, 128, 54, 15), "p"); g.line("M82 159h48", "k", 8, 0.42); g.fill(ci(166, 159, 8), "k", 0.42);
    },
    dock: function (g, s) {
        g.line(rr(60, 66, 136, 110, 16), "v", 9); g.fill(rr(78, 132, 100, 30, 11), "p");
        g.fill(ci(102, 147, 5.5), "k", 0.5); g.fill(ci(128, 147, 5.5), "k", 0.5); g.fill(ci(154, 147, 5.5), "k", 0.5);
    },
    rocket: function (g, s) {
        g.fill("M100 132l-22 22v24l22-12z", "v"); g.fill("M156 132l22 22v24l-22-12z", "v");
        g.fill("M114 162h28c0 16-7 28-14 36-7-8-14-20-14-36z", "a");
        g.fill("M128 50c22 18 30 46 30 72v36a6 6 0 0 1-6 6h-48a6 6 0 0 1-6-6v-36c0-26 8-54 30-72z", "p"); g.fill(ci(128, 110, 12), "k");
        g.turn(0, 45, 128, 124, 9, -9);
    },
    // ── the system's apps, as their own icons draw them (shown when the theme's file is not there, or without colour) ──
    bag: function (g, s) {
        g.line("M104 104V92a24 24 0 0 1 48 0v12", "v", 10); g.fill("M80 100h96l8 70a12 12 0 0 1-12 13H84a12 12 0 0 1-12-13z", "p"); g.line("M128 120v34M112 140l16 16 16-16", "v", 10);
    },
    find: function (g, s) {
        g.line("M150 146l34 34", "v", 15); g.fill(ci(116, 112, 42), "p", 0.14); g.line(ci(116, 112, 42), "p", 11);
        if (s.n > 0) g.word(s.n > 99 ? "99+" : s.n, 116, 114, s.n > 9 ? 30 : 40, "p");
    },
    prompt: function (g, s) {
        g.line(rr(66, 78, 124, 92, 16), "p", 10); g.line("M90 106l20 18-20 18", "v", 11); g.line("M124 144h36", "p", 11);
    },
    browser: function (g, s) { GLYPH.globe(g, s); },
    note: function (g, s) {
        g.fill("M82 70h66l32 32v64a14 14 0 0 1-14 14H82a14 14 0 0 1-14-14V84a14 14 0 0 1 14-14z", "p"); g.fill("M148 70l32 32h-20a12 12 0 0 1-12-12z", "v");
        g.line("M88 116h46M88 138h72M88 160h44", "k", 8, 0.42);
    },
    calc: function (g, s) {
        g.fill(rr(80, 66, 96, 116, 16), "p"); g.fill(rr(94, 80, 68, 28, 7), "v");
        for (var i = 0; i < 5; i++) g.fill(ci(104 + (i % 3) * 24, i < 3 ? 130 : 158, 8), "k", 0.5);
        g.fill(ci(152, 158, 9), "a", 1, "k");
    },
    play: function (g, s) {
        g.fill(rr(66, 72, 124, 82, 16), "p");
        if (s.on) g.line("M118 98v30M138 98v30", "v", 11); else g.fill("M116 95v36a4 4 0 0 0 6 3.4l30-18a4 4 0 0 0 0-6.8l-30-18a4 4 0 0 0-6 3.4z", "v");
        var v = s.v >= 0 ? lim(s.v, 0) : 0.41;
        g.line("M72 176h112", "p", 8, 0.35); g.line("M72 176h" + n2(Math.max(1, 112 * v)), "r", 8); g.fill(ci(72 + 112 * v, 176, 9), "p");
    },
    weather: function (g, s) {
        g.line("M150 60v10M186 74l-7 7M196 108h-10", "a", 8); g.fill(ci(150, 104, 27), "a");
        g.fill("M96 180a26 26 0 0 1-3-51.8 34 34 0 0 1 65-7A30 30 0 0 1 166 180z", "p");
    },
    // ── lists and dates ──
    log: function (g, s) {
        var hot = s.n > 0;
        g.fill(ci(74, 88, 8), "p"); g.line("M98 88h86", "p", 10);
        g.fill(ci(74, 124, hot ? 12 : 8), hot ? "a" : "v"); g.line(hot ? "M102 124h82" : "M98 124h62", hot ? "a" : "v", 10);     // (the line that counts: larger and longer, so it says so without colour too)
        g.fill(ci(74, 160, 8), "p"); g.line("M98 160h78", "p", 10);
    },
    // the month's sheet with today on it (s.d)
    calendar: function (g, s) {
        g.fill(rr(70, 76, 116, 104, 16), "p"); g.fill("M70 92a16 16 0 0 1 16-16h84a16 16 0 0 1 16 16v16H70z", "v"); g.line("M98 66v18M158 66v18", "p", 9);
        if (s.d) { g.word(s.d, 128, 146, 50, "k"); return; }
        for (var i = 0; i < 5; i++) g.fill(ci(98 + (i % 3) * 30, i < 3 ? 130 : 156, 6.5), "k", 0.5);
        g.fill(ci(158, 156, 8.5), "r", 1, "k");
    },
    // a package (Updates on its section): how many wait
    box: function (g, s) {
        g.fill(rr(68, 72, 120, 36, 11), "v"); g.fill("M78 108h100v58a14 14 0 0 1-14 14H92a14 14 0 0 1-14-14z", "p"); g.fill(rr(108, 124, 40, 13, 6.5), "k", 0.5);
        if (s.n > 0) g.badge(s.n, "e", "p");
    },
    cogs: function (g, s) {
        g.fill(gearD(108, 106, 46, 35, 8, 15, 0), "p"); g.fill(gearD(165, 159, 31, 23, 7, 10, 12), "v");
    },
    access: function (g, s) {
        g.fill(ci(128, 124, 58), "p"); g.fill(ci(128, 92, 10), "k"); g.line("M98 112h60M128 112v26M128 138l-17 28M128 138l17 28", "k", 10);
    },
    cast: function (g, s) {
        var on = s.on !== false;
        g.line(SCREEN, "p", 10); stand(g);
        g.fill(ci(84, 144, 7), on ? "s" : "p", on ? 1 : 0.4); g.line(arcD(82, 146, 24, 270, 360), on ? "s" : "p", 9, on ? 1 : 0.4); g.line(arcD(82, 146, 44, 270, 360), on ? "s" : "p", 9, on ? 1 : 0.4);
    },
    layers: function (g, s) {
        g.line("M66 152l62 32 62-32", "v", 10, 0.6); g.line("M66 124l62 32 62-32", "v", 10);
        g.line("M128 64l62 32-62 32-62-32z", "p", 8); g.fill("M128 64l62 32-62 32-62-32z", "p");
    },
    bell: function (g, s) {
        g.fill("M128 74a8 8 0 0 1 8 8v2.4c15.2 3.6 26 17.2 26 33.6v18l8.8 13.2a5.2 5.2 0 0 1-4.4 8H89.600a5.2 5.2 0 0 1-4.4-8L94 136v-18c0-16.4 10.8-30 26-33.6V82a8 8 0 0 1 8-8z", "p");
        g.fill("M114 163h28a14 14 0 0 1-28 0z", "v");
        if (s.on === false) g.off(); else if (s.n > 0) g.badge(s.n, "r", "p");
    }
};
// the parts of a drawing ([] for a kind nobody draws)
function glyph(kind, state, opt) {
    var f = GLYPH[kind], o = opt || {}, g = pen(true);            // T-0185: every drawing is the one without colour
    if (f && Object.prototype.hasOwnProperty.call(GLYPH, kind)) f(g, state || {}, o);
    return g.L;
}
function paintTile(c, w, h, kind, opt, state) {
    c.reset();
    var L = glyph(kind, state, opt), side = Math.min(w, h), z = side / 256;
    c.translate((w - side) / 2, (h - side) / 2); c.scale(z, z);
    c.lineCap = "round"; c.lineJoin = "round"; c.textAlign = "center"; c.textBaseline = "middle";
    for (var i = 0; i < L.length; i++) {
        var e = L[i], p = e.f !== undefined ? e.f : e.s;
        c.save();
        if (e.m) { c.translate(e.m[3], e.m[4]); c.rotate(e.m[0] * Math.PI / 180); c.translate(-e.m[1], -e.m[2]); }
        c.globalAlpha = e.o * (p === "v" ? HALF : 1);
        var paint = FLAT[p] !== undefined ? FLAT[p] : WHITE;
        if (e.t !== undefined) {
            c.font = e.wt + " " + e.px + "px Inter";                                   // (a face the canvas does not know is refused whole, size and all: Inter first)
            if (e.face !== "Inter") c.font = e.wt + " " + e.px + "px '" + String(e.face).replace(/['"\\;]/g, "") + "'";
            c.fillStyle = paint; c.fillText(e.t, e.x, e.y);
        }
        else if (e.f !== undefined) { c.path = e.d; c.fillStyle = paint; c.fill(); }
        else { c.path = e.d; c.lineWidth = e.w; c.strokeStyle = paint; c.stroke(); }
        c.restore();
    }
}
// the same drawing as an SVG on the app icons' grid (no plate: the caller puts art-plate.svg's parts under it)
function svg(kind, state, opt) {
    var L = glyph(kind, state, opt), out = "";
    function esc(t) { return String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }
    for (var i = 0; i < L.length; i++) {
        var e = L[i], p = e.f !== undefined ? e.f : e.s;
        var paint = FLAT[p] !== undefined ? FLAT[p] : WHITE, a = n2(e.o * (p === "v" ? HALF : 1));
        var tf = e.m ? ' transform="translate(' + e.m[3] + " " + e.m[4] + ") rotate(" + e.m[0] + ") translate(" + (-e.m[1]) + " " + (-e.m[2]) + ')"' : "";
        if (e.t !== undefined) out += '<text x="' + e.x + '" y="' + n2(e.y + e.px * 0.36) + '" font-family="' + esc(e.face) + '" font-weight="' + e.wt + '" font-size="' + e.px + '" text-anchor="middle" fill="' + paint + '" opacity="' + a + '"' + tf + '>' + esc(e.t) + '</text>';
        else if (e.f !== undefined) out += '<path d="' + e.d + '" fill="' + paint + '" opacity="' + a + '"' + tf + '/>';
        else out += '<path d="' + e.d + '" fill="none" stroke="' + paint + '" stroke-width="' + e.w + '" stroke-linecap="round" stroke-linejoin="round" opacity="' + a + '"' + tf + '/>';
    }
    return out;
}

// ════════ the house line drawings (settings-hub-1211), shown on the Magma look only since T-0184 ════════════════════════
// One function per kind, on a 100 x 120 board. Black from the glass: a solid is Jet falling to Onyx (the two named blacks,
// handed in as k.jet / k.onyx), told apart from the plinth by a light that fades along its edge; white is the only light
// and it builds toward the reading. `s` is the live state: { v: 0..1 reading, on: bool, n: count, hot }.
// readable-dark-1212: G lifts the faint lines (alpha ^ G; 1 = as drawn), E1 / E2 are how much of an edge's light is left
// half way round and at its far end. paint() sets all three from the palette it is handed, before anything is drawn.
var G = 1, E1 = 0.36, E2 = 0.16;
// MINW: the thinnest a stroke may be, in board units (paint() works it out so that it is about one real pixel at the size
// drawn: a small room picture scales the board down, and a 1-unit line became half a pixel, which the screen draws dim).
var MINW = 0;
function lw(w) { return w < MINW ? MINW : w; }
// the light is white (the one tone T-0175 gave a whole drawing went with T-0184: the family above carries the colour now)
function W(a) { var v = Math.max(0, Math.min(1, a)); return "rgba(255,255,255," + (G === 1 ? v : Math.pow(v, G)) + ")"; }
function P(c, x, y, w, h, r) { c.beginPath(); c.roundedRect(x, y, w, h, r, r); }
function body(c, k, x, y, w, h, r, a) {
    var g = c.createLinearGradient(0, y, 0, y + h);
    g.addColorStop(0, k.jet); g.addColorStop(1, k.foot || k.onyx);
    P(c, x, y, w, h, r); c.fillStyle = g; c.fill();
    edge(c, x, y, w, h, a); c.lineWidth = lw(1.1); c.stroke();
}
// the light along an edge: full at the top left, gone by the bottom right
function edge(c, x, y, w, h, a) {
    var t = a === undefined ? 0.5 : a, e = c.createLinearGradient(x, y, x + w * 0.45, y + h);
    e.addColorStop(0, W(t)); e.addColorStop(0.55, W(t * E1)); e.addColorStop(1, W(t * E2));
    c.strokeStyle = e;
}
function well(c, k, x, y, w, h, r) { P(c, x, y, w, h, r); c.fillStyle = k.onyx; c.fill(); }
function ln(c, x1, y1, x2, y2, a, w) { c.beginPath(); c.moveTo(x1, y1); c.lineTo(x2, y2); c.lineCap = "round"; c.lineWidth = lw(w || 1.2); c.strokeStyle = W(a); c.stroke(); }
// a line of light that builds from its start to its end
function lit(c, x1, y1, x2, y2, w) {
    var g = c.createLinearGradient(x1, y1, x2, y2);
    g.addColorStop(0, W(0.08)); g.addColorStop(0.55, W(0.45)); g.addColorStop(1, W(1));
    c.beginPath(); c.moveTo(x1, y1); c.lineTo(x2, y2); c.lineCap = "round"; c.lineWidth = lw(w || 2); c.strokeStyle = g; c.stroke();
}
function dot(c, x, y, r, a) { c.beginPath(); c.arc(x, y, r, 0, 2 * Math.PI); c.fillStyle = W(a === undefined ? 1 : a); c.fill(); }
function ring(c, x, y, r, a, w) { c.beginPath(); c.arc(x, y, r, 0, 2 * Math.PI); c.lineWidth = lw(w || 1.1); c.strokeStyle = W(a); c.stroke(); }
function arc(c, x, y, r, a0, a1, a, w) { c.beginPath(); c.arc(x, y, r, a0, a1, false); c.lineCap = "round"; c.lineWidth = lw(w || 1.2); c.strokeStyle = W(a); c.stroke(); }
// a gauge arc whose light builds from a0 to its reading (drawn as short steps: a canvas has no conic stroke)
function fade(c, x, y, r, a0, a1, w) {
    var n = 36;
    for (var i = 0; i < n; i++) {
        var t = (i + 1) / n, al = t < 0.55 ? 0.06 + (0.35 - 0.06) * t / 0.55 : 0.35 + 0.65 * (t - 0.55) / 0.45;
        c.beginPath(); c.arc(x, y, r, a0 + (a1 - a0) * i / n, a0 + (a1 - a0) * (i + 1.04) / n, false);
        c.lineCap = "butt"; c.lineWidth = lw(w || 2); c.strokeStyle = W(al); c.stroke();
    }
    dot(c, x + r * Math.cos(a1), y + r * Math.sin(a1), (w || 2) * 0.95);
}
function word(c, t, x, y, px, a, weight) {
    c.font = (weight || 400) + " " + px + "px Inter"; c.textAlign = "center"; c.textBaseline = "middle"; c.fillStyle = W(a); c.fillText(t, x, y);
}
var PI = Math.PI;

var KIND = {
    // ── screens and machines ──
    laptop: function (c, k, s) {
        body(c, k, 14, 30, 72, 48, 5, 0.6); well(c, k, 17.5, 33.5, 65, 41, 2.5);
        // a small Nyxus desktop on it: the bar, a window, the column
        ln(c, 21, 71, 79, 71, 0.2, 1); dot(c, 50, 71, 1.2, 0.9);
        body(c, k, 27, 41, 34, 22, 2, 0.42); ln(c, 30, 45, 41, 45, 0.5, 0.9); ln(c, 30, 50, 57, 50, 0.18, 0.9); ln(c, 30, 54, 52, 54, 0.18, 0.9);
        ring(c, 72, 45, 4.5, 0.4, 0.8); ln(c, 72, 45, 72, 42.2, 0.9, 0.8); ln(c, 72, 45, 74.2, 46.4, 0.9, 0.8);
        // the deck, seen from the front
        c.beginPath(); c.moveTo(8, 84); c.lineTo(92, 84); c.lineTo(88, 90); c.lineTo(12, 90); c.closePath();
        var g = c.createLinearGradient(0, 84, 0, 90); g.addColorStop(0, k.jet); g.addColorStop(1, k.foot || k.onyx); c.fillStyle = g; c.fill();
        lit(c, 92, 84, 8, 84, 1.1); ln(c, 43, 86.6, 57, 86.6, 0.3, 1);
    },
    monitor: function (c, k, s) {
        body(c, k, 8, 26, 84, 54, 4.5, 0.6); well(c, k, 11, 29, 78, 47, 2.5);
        ln(c, 50, 85, 50, 92, 0.22, 7); lit(c, 70, 95, 30, 95, 1.8);
        // sound-out-1212: given a volume (a display that is the sound output), a level line along the foot of the screen
        var mv = Math.max(0, Math.min(1, s.vol || 0));
        if (s.on !== false && mv > 0.003) lit(c, 16, 71, 16 + 68 * mv, 71, 1.6);
        else if (s.on === false && s.vol !== undefined) ln(c, 38, 40, 62, 64, 0.9, 1.6);
    },
    tower: function (c, k, s) {
        body(c, k, 30, 18, 40, 84, 5, 0.6); ring(c, 50, 78, 12, 0.3); ring(c, 50, 78, 4, 0.5); ln(c, 37, 30, 63, 30, 0.3); ln(c, 37, 36, 63, 36, 0.18); dot(c, 63, 48, 1.8);
    },
    // ── sound ──
    speaker: function (c, k, s) {
        body(c, k, 24, 14, 52, 92, 8, 0.6);
        ring(c, 50, 34, 8.5, 0.28); ring(c, 50, 34, 3.5, 0.55);
        well(c, k, 31, 53, 38, 38, 19); ring(c, 50, 72, 19, 0.14, 1); ring(c, 50, 72, 11, 0.22, 1); ring(c, 50, 72, 4, 0.5, 1);
        var v = Math.max(0, Math.min(1, s.v || 0));
        if (s.on !== false && v > 0.003) fade(c, 50, 72, 19, 0.75 * PI, 0.75 * PI + 1.5 * PI * v, 2.2);
        else if (s.on === false) { ln(c, 38, 60, 62, 84, 0.9, 1.6); }
    },
    headphones: function (c, k, s) {
        c.beginPath(); c.arc(50, 58, 32, PI * 1.02, PI * 1.98, false); c.lineWidth = lw(7); c.strokeStyle = k.jet; c.stroke();
        arc(c, 50, 58, 35.5, PI * 1.02, PI * 1.98, 0.5, 1.1); arc(c, 50, 58, 28.5, PI * 1.04, PI * 1.96, 0.14, 1);
        body(c, k, 11, 56, 17, 32, 7, 0.6); body(c, k, 72, 56, 17, 32, 7, 0.4); dot(c, 80.5, 81, 1.8, s.on === false ? 0.2 : 1);
        // sound-out-1212: given a volume, the band carries it (the light builds along the band, left cup to right)
        var hv = Math.max(0, Math.min(1, s.vol || 0));       // `vol`, not `v`: other pages pass v for "connected"
        if (s.on !== false && hv > 0.003) fade(c, 50, 58, 35.5, PI * 1.02, PI * 1.02 + PI * 0.96 * hv, 2.2);
    },
    mic: function (c, k, s) {
        body(c, k, 37, 18, 26, 50, 13, 0.6); for (var i = 0; i < 4; i++) ln(c, 43, 30 + i * 6, 57, 30 + i * 6, 0.22);
        arc(c, 50, 56, 22, 0.08 * PI, 0.92 * PI, 0.45, 1.4); ln(c, 50, 78, 50, 92, 0.4, 1.4); lit(c, 64, 94, 36, 94, 1.8);
    },
    // ── wireless ──
    bluetooth: function (c, k, s) {
        var on = s.on !== false, i;
        for (i = 0; i < 3; i++) ring(c, 50, 60, 24 + i * 11, on ? 0.3 - i * 0.09 : 0.07, 1);
        body(c, k, 33, 43, 34, 34, 17, 0.6);
        c.beginPath(); c.moveTo(43.5, 53.5); c.lineTo(56, 66); c.lineTo(50, 71.5); c.lineTo(50, 48.5); c.lineTo(56, 54); c.lineTo(43.5, 66.5);
        c.lineJoin = "round"; c.lineCap = "round"; c.lineWidth = lw(1.9); c.strokeStyle = W(on ? 1 : 0.4); c.stroke();
        // one point on the rings for each thing connected
        var n = Math.min(6, s.n || 0);
        for (i = 0; i < n; i++) { var a = -0.6 * PI + i * 2 * PI / Math.max(3, n), r = 24 + (i % 3) * 11; dot(c, 50 + r * Math.cos(a), 60 + r * Math.sin(a), 2.4); }
    },
    wifi: function (c, k, s) {
        var v = Math.max(0, Math.min(1, s.v || 0)), lv = s.on === false ? 0 : Math.ceil(v * 4), i;
        for (i = 4; i >= 1; i--) arc(c, 50, 84, 4 + i * 13, PI * 1.25, PI * 1.75, i <= lv ? 0.4 + 0.6 * (lv - i === 0 ? 1 : (i / Math.max(1, lv)) * 0.5) : 0.1, 3.2);
        dot(c, 50, 84, 4.2, lv > 0 ? 1 : 0.25);
        if (s.on === false) ln(c, 22, 30, 78, 92, 0.9, 1.8);
    },
    // one network's strength for a small disc (s.n = 1..4 arcs reached)
    signal: function (c, k, s) {
        for (var i = 3; i >= 1; i--) arc(c, 50, 86, 4 + i * 19, PI * 1.25, PI * 1.75, i <= (s.n || 0) - 1 ? 1 : 0.2, 8);
        dot(c, 50, 86, 8, 1);
    },
    wired: function (c, k, s) {
        // the jack in its socket, and the link lights
        body(c, k, 24, 34, 52, 46, 6, 0.6); well(c, k, 32, 42, 36, 26, 3);
        for (var i = 0; i < 8; i++) ln(c, 35.5 + i * 4.1, 44, 35.5 + i * 4.1, 51, 0.45, 1.2);
        dot(c, 34, 74.5, 1.9, s.on === false ? 0.16 : 1); dot(c, 66, 74.5, 1.9, s.on === false ? 0.16 : 0.55);
        ln(c, 50, 80, 50, 108, 0.2, 8); if (s.on !== false) lit(c, 50, 108, 50, 82, 1.6);
    },
    plane: function (c, k, s) {
        c.save(); c.translate(50, 60); c.rotate(0.25 * PI);
        c.beginPath(); c.moveTo(0, -38); c.lineTo(5, -14); c.lineTo(34, 6); c.lineTo(34, 13); c.lineTo(5, 5); c.lineTo(3.6, 24); c.lineTo(12, 31); c.lineTo(12, 36); c.lineTo(0, 32);
        c.lineTo(-12, 36); c.lineTo(-12, 31); c.lineTo(-3.6, 24); c.lineTo(-5, 5); c.lineTo(-34, 13); c.lineTo(-34, 6); c.lineTo(-5, -14); c.closePath();
        c.fillStyle = k.jet; c.fill(); edge(c, -34, -38, 68, 74, 0.8); c.lineWidth = lw(1.3); c.lineJoin = "round"; c.stroke(); c.restore();
    },
    // ── the desktop ──
    look: function (c, k, s) {
        body(c, k, 8, 24, 84, 62, 5, 0.6);
        body(c, k, 14, 32, 44, 34, 3.5, 0.5); ln(c, 19, 38, 33, 38, 0.8, 1.3); ln(c, 19, 45, 52, 45, 0.2); ln(c, 19, 50, 48, 50, 0.2);
        well(c, k, 19, 55, 18, 6, 3); dot(c, 33.5, 58, 2);
        body(c, k, 64, 32, 22, 22, 3.5, 0.42); fade(c, 75, 43, 6.6, 0.75 * PI, 1.95 * PI, 1.5);
        body(c, k, 64, 58, 22, 8, 2.5, 0.3); body(c, k, 14, 72, 72, 8, 3, 0.45); dot(c, 50, 76, 1.5); ln(c, 20, 76, 28, 76, 0.4); ln(c, 76, 76, 80, 76, 0.4);
    },
    grid: function (c, k, s) {
        for (var i = 0; i < 9; i++) { var x = 14 + (i % 3) * 25, y = 24 + Math.floor(i / 3) * 25; body(c, k, x, y, 21, 21, 6, 0.5 - i * 0.03); dot(c, x + 10.5, y + 10.5, 2.2, i < (s.n === undefined ? 9 : s.n) ? 1 : 0.16); }
    },
    window: function (c, k, s) {
        body(c, k, 18, 22, 66, 50, 5, 0.3); body(c, k, 8, 38, 66, 52, 5, 0.6); ln(c, 15, 46, 35, 46, 0.8, 1.4); dot(c, 67, 46, 1.6, 0.7);
        ln(c, 15, 56, 66, 56, 0.2); ln(c, 15, 62, 58, 62, 0.2); ln(c, 15, 68, 62, 68, 0.2); lit(c, 15, 80, 48, 80, 2);
    },
    // ── people and places ──
    person: function (c, k, s) {
        if (s.t) { body(c, k, 16, 26, 68, 68, 34, 0.7); word(c, s.t, 50, 62, 30, 1, 300); return; }      // a person by their initial
        body(c, k, 16, 26, 68, 68, 34, 0.6); c.save(); P(c, 17, 27, 66, 66, 33); c.clip();
        ring(c, 50, 52, 12, 0.85, 1.6); arc(c, 50, 94, 25, PI * 1.05, PI * 1.95, 0.85, 1.6); c.restore();
    },
    // ── input ──
    mouse: function (c, k, s) {
        body(c, k, 29, 22, 42, 74, 21, 0.6); ln(c, 50, 23, 50, 54, 0.2, 1); ln(c, 30, 55, 70, 55, 0.14, 1); body(c, k, 46, 33, 8, 15, 4, 0.6); lit(c, 50, 46, 50, 36, 2);
    },
    phone: function (c, k, s) {
        body(c, k, 31, 10, 38, 82, 8, 0.6); well(c, k, 35, 20, 30, 58, 3); ln(c, 46, 15, 54, 15, 0.3, 1.4); ln(c, 45, 85, 55, 85, s.on === false ? 0.2 : 0.7, 1.6);
    },
    keyboard: function (c, k, s) {
        body(c, k, 4, 38, 92, 44, 6, 0.6);
        for (var r = 0; r < 3; r++) for (var i = 0; i < 9; i++) { var a = r === 1 && i === 4; body(c, k, 8.5 + i * 9.4 + (r === 1 ? 1.5 : 0), 43 + r * 9, 7.4, 7, 2, a ? 1 : 0.28); if (a) dot(c, 8.5 + i * 9.4 + 5.2, 46.5 + 9, 1.4); }
        body(c, k, 28, 70, 44, 7, 2, 0.34);
    },
    // ── time, protection, power, storage ──
    clock: function (c, k, s) {
        body(c, k, 12, 22, 76, 76, 38, 0.6); var i, d = new Date(), h = (d.getHours() % 12 + d.getMinutes() / 60) / 12 * 2 * PI, m = d.getMinutes() / 60 * 2 * PI;
        for (i = 0; i < 12; i++) { var a = i * PI / 6, o = i % 3 === 0; ln(c, 50 + 33 * Math.sin(a), 60 - 33 * Math.cos(a), 50 + (o ? 28 : 31) * Math.sin(a), 60 - (o ? 28 : 31) * Math.cos(a), o ? 0.9 : 0.35, o ? 1.3 : 1); }
        ln(c, 50, 60, 50 + 17 * Math.sin(h), 60 - 17 * Math.cos(h), 1, 2); ln(c, 50, 60, 50 + 26 * Math.sin(m), 60 - 26 * Math.cos(m), 1, 1.4); dot(c, 50, 60, 2);
    },
    globe: function (c, k, s) {
        body(c, k, 14, 24, 72, 72, 36, 0.6); c.save(); c.beginPath(); c.arc(50, 60, 35.5, 0, 2 * PI); c.clip();
        for (var i = 0; i < 3; i++) { c.beginPath(); c.ellipse(50 - 12 * (i + 0.4), 24, 24 * (i + 0.4), 72); c.lineWidth = lw(1); c.strokeStyle = W(0.3 - i * 0.07); c.stroke(); }
        ln(c, 14, 60, 86, 60, 0.3, 1); ln(c, 18, 42, 82, 42, 0.18, 1); ln(c, 18, 78, 82, 78, 0.18, 1); c.restore(); dot(c, 62, 47, 2.6); ring(c, 62, 47, 6, 0.4, 1);
    },
    // s.n of s.m segments lit round the shield's mark (3 protections, or on / off)
    shield: function (c, k, s) {
        c.beginPath(); c.moveTo(50, 16); c.bezierCurveTo(60, 24, 72, 27, 84, 28); c.bezierCurveTo(85, 62, 76, 88, 50, 104); c.bezierCurveTo(24, 88, 15, 62, 16, 28); c.bezierCurveTo(28, 27, 40, 24, 50, 16); c.closePath();
        var g = c.createLinearGradient(0, 16, 0, 104); g.addColorStop(0, k.jet); g.addColorStop(1, k.foot || k.onyx); c.fillStyle = g; c.fill(); edge(c, 16, 16, 68, 88, 0.7); c.lineWidth = lw(1.2); c.stroke();
        var m = s.m || 1, n = s.n === undefined ? (s.on === false ? 0 : m) : s.n, i;
        for (i = 0; i < m; i++) { var w = 2 * PI / m, a0 = -PI / 2 + i * w + (m > 1 ? 0.14 : 0), a1 = -PI / 2 + (i + 1) * w - (m > 1 ? 0.14 : 0); if (i < n) fade(c, 50, 56, 20, a0, a1, 2.2); else arc(c, 50, 56, 20, a0, a1, 0.14, 2); }
        if (n >= m) { c.beginPath(); c.moveTo(42, 56); c.lineTo(48, 62); c.lineTo(59, 50); c.lineWidth = lw(2); c.lineCap = "round"; c.lineJoin = "round"; c.strokeStyle = W(1); c.stroke(); }
        else if (n === 0) { ln(c, 44, 50, 56, 62, 1, 2); ln(c, 56, 50, 44, 62, 1, 2); } else word(c, String(n), 50, 57, 17, 1, 300);
    },
    wall: function (c, k, s) {
        for (var r = 0; r < 5; r++) for (var i = 0; i < 4; i++) { var x = 10 + i * 22 - (r % 2 ? 9 : 0), x1 = Math.max(10, x), x2 = Math.min(90, x + 20); if (x2 - x1 > 4) body(c, k, x1, 24 + r * 15, x2 - x1, 13, 2.5, s.on === false ? 0.16 : 0.55 - r * 0.06); }
        if (s.wait) return;                  // not read yet: the wall stands, nothing is claimed
        if (s.on !== false) { body(c, k, 36, 46, 28, 28, 14, 0.9); c.beginPath(); c.moveTo(43.5, 60); c.lineTo(48, 64.5); c.lineTo(57, 55); c.lineWidth = lw(2); c.lineCap = "round"; c.strokeStyle = W(1); c.stroke(); }
        else { body(c, k, 36, 46, 28, 28, 14, 0.9); ln(c, 45, 55, 55, 65, 1, 2); ln(c, 55, 55, 45, 65, 1, 2); }
    },
    battery: function (c, k, s) {
        var v = Math.max(0, Math.min(1, s.v || 0)); body(c, k, 41, 14, 18, 8, 3, 0.5); body(c, k, 27, 20, 46, 86, 9, 0.6); well(c, k, 32, 25, 36, 76, 5);
        var h = 72 * v; if (h > 2) { var g = c.createLinearGradient(0, 99, 0, 99 - h); g.addColorStop(0, W(0.05)); g.addColorStop(0.6, W(0.3)); g.addColorStop(1, W(0.95)); P(c, 34, 99 - h, 32, h, 3); c.fillStyle = g; c.fill(); }
        if (s.on) { c.beginPath(); c.moveTo(53, 48); c.lineTo(43, 66); c.lineTo(50, 66); c.lineTo(47, 80); c.lineTo(58, 60); c.lineTo(51, 60); c.closePath(); c.fillStyle = k.onyx; c.fill(); c.lineWidth = lw(1.3); c.strokeStyle = W(1); c.stroke(); }
    },
    disk: function (c, k, s) {
        var v = Math.max(0, Math.min(1, s.v || 0)); body(c, k, 20, 14, 60, 92, 7, 0.6); ring(c, 50, 50, 25, 0.14); fade(c, 50, 50, 25, -PI / 2, -PI / 2 + Math.max(0.02, v) * 2 * PI, 2.6); ring(c, 50, 50, 7, 0.4);
        ln(c, 68, 88, 54, 62, 0.7, 2.2); dot(c, 69, 90, 4, 0.9); dot(c, 27, 21, 1.1, 0.4); dot(c, 73, 21, 1.1, 0.4); dot(c, 27, 99, 1.1, 0.4);
    },
    drives: function (c, k, s) {
        c.beginPath(); c.moveTo(50, 20); c.lineTo(70, 40); c.lineTo(30, 40); c.closePath(); c.lineJoin = "round"; c.strokeStyle = W(0.9); c.lineWidth = lw(1.8); c.stroke();
        ln(c, 30, 50, 70, 50, 0.9, 2.2); body(c, k, 14, 66, 72, 30, 7, 0.6); ln(c, 24, 81, 50, 81, 0.3, 1.6); dot(c, 74, 81, 2.2, s.on === false ? 0.2 : 0.9);
    },
    stick: function (c, k, s) {
        body(c, k, 37, 14, 26, 28, 3, 0.5); well(c, k, 43, 22, 5, 7, 1); well(c, k, 52, 22, 5, 7, 1); body(c, k, 30, 40, 40, 64, 8, 0.6); ring(c, 50, 90, 5, 0.3); dot(c, 50, 56, 2, s.on === false ? 0.2 : 1); ln(c, 40, 68, 60, 68, 0.18); ln(c, 40, 74, 60, 74, 0.18);
    },
    // ── change and safety ──
    update: function (c, k, s) {
        body(c, k, 16, 26, 68, 68, 34, 0.5); fade(c, 50, 60, 21, -0.35 * PI, 1.25 * PI, 2.4); var n = s.n || 0;
        if (n > 0) word(c, n > 99 ? "99+" : String(n), 50, 61, 19, 1, 300); else { c.beginPath(); c.moveTo(42, 60); c.lineTo(48, 66); c.lineTo(59, 54); c.lineWidth = lw(2); c.lineCap = "round"; c.lineJoin = "round"; c.strokeStyle = W(1); c.stroke(); }
    },
    vault: function (c, k, s) {
        body(c, k, 12, 22, 76, 76, 9, 0.6); well(c, k, 20, 30, 60, 60, 6); ring(c, 50, 60, 20, 0.16, 1.4); fade(c, 50, 60, 20, -PI / 2, -PI / 2 + 2 * PI * Math.max(0.03, s.v === undefined ? 1 : s.v), 2.4);
        for (var i = 0; i < 4; i++) { var a = i * PI / 2 + PI / 4; ln(c, 50 + 5 * Math.cos(a), 60 + 5 * Math.sin(a), 50 + 13 * Math.cos(a), 60 + 13 * Math.sin(a), 0.7, 1.6); } dot(c, 50, 60, 3); body(c, k, 24, 98, 12, 5, 2, 0.3); body(c, k, 64, 98, 12, 5, 2, 0.3);
    },
    undo: function (c, k, s) {
        for (var i = 2; i >= 0; i--) body(c, k, 14 + i * 6, 46 - i * 12, 64, 50, 6, 0.25 + (2 - i) * 0.18);
        arc(c, 46, 72, 12, -0.9 * PI, 0.6 * PI, 0.95, 2); ln(c, 34.5, 68.5, 33, 59.5, 0.95, 2); ln(c, 34.5, 68.5, 43, 67, 0.95, 2);
    },
    chip: function (c, k, s) {
        for (var i = 0; i < 6; i++) { var p = 32 + i * 7.2; ln(c, p, 20, p, 28, 0.4, 1.4); ln(c, p, 92, p, 100, 0.2, 1.4); ln(c, 10, p + 10, 18, p + 10, 0.4, 1.4); ln(c, 82, p + 10, 90, p + 10, 0.2, 1.4); }
        body(c, k, 18, 28, 64, 64, 7, 0.6); body(c, k, 32, 42, 36, 36, 4, 0.5); if (s.v !== undefined) fade(c, 50, 60, 11, 0.75 * PI, 0.75 * PI + 1.5 * PI * Math.max(0.02, Math.min(1, s.v)), 2); else dot(c, 50, 60, 3);
    },
    pulse: function (c, k, s) {
        body(c, k, 8, 28, 84, 62, 7, 0.6); var g = c.createLinearGradient(12, 0, 88, 0); g.addColorStop(0, W(0.1)); g.addColorStop(0.6, W(0.5)); g.addColorStop(1, W(1));
        c.beginPath(); c.moveTo(14, 62); c.lineTo(33, 62); c.lineTo(39, 50); c.lineTo(47, 78); c.lineTo(55, 42); c.lineTo(61, 62); c.lineTo(85, 62); c.lineJoin = "round"; c.lineCap = "round"; c.lineWidth = lw(2); c.strokeStyle = g; c.stroke(); dot(c, 85, 62, 2.6);
    },
    // a key: what an app may use. Its eye is lit while something is looking or listening.
    key: function (c, k, s) {
        ring(c, 34, 42, 15, 0.9, 2.4); dot(c, 34, 42, s.on ? 4.5 : 3, s.on ? 1 : 0.4);
        ln(c, 45, 53, 80, 88, 0.9, 2.6); ln(c, 68, 76, 60, 84, 0.9, 2.4); ln(c, 78, 86, 71, 93, 0.9, 2.4);
    },
    // an open eye: lit while something is looking or listening
    eye: function (c, k, s) {
        c.beginPath(); c.moveTo(10, 60); c.bezierCurveTo(26, 34, 74, 34, 90, 60); c.bezierCurveTo(74, 86, 26, 86, 10, 60); c.closePath();
        var g = c.createLinearGradient(0, 40, 0, 80); g.addColorStop(0, k.jet); g.addColorStop(1, k.foot || k.onyx); c.fillStyle = g; c.fill(); edge(c, 10, 40, 80, 40, 0.7); c.lineWidth = lw(1.3); c.stroke();
        well(c, k, 35, 45, 30, 30, 15); ring(c, 50, 60, 15, s.on ? 0.8 : 0.28, 1.3); ring(c, 50, 60, 9.5, 0.18, 1);
        if (s.on) { fade(c, 50, 60, 15, -0.75 * PI, 0.75 * PI, 2.2); dot(c, 50, 60, 4.5, 1); } else dot(c, 50, 60, 3, 0.4);
    },
    cloud: function (c, k, s) {
        c.beginPath(); c.moveTo(28, 82); c.bezierCurveTo(8, 82, 8, 58, 25, 56); c.bezierCurveTo(26, 34, 56, 28, 63, 48); c.bezierCurveTo(88, 46, 94, 82, 72, 82); c.closePath();
        var g = c.createLinearGradient(0, 34, 0, 82); g.addColorStop(0, k.jet); g.addColorStop(1, k.foot || k.onyx); c.fillStyle = g; c.fill(); edge(c, 12, 34, 76, 48, 0.7); c.lineWidth = lw(1.3); c.stroke();
        var n = s.n || 0; if (n > 0) word(c, String(n), 49, 66, 17, 1, 300); else { ln(c, 43, 66, 55, 66, 0.6, 1.8); ln(c, 49, 60, 49, 72, 0.6, 1.8); }
    },
    // the settings file going back to the start
    reset: function (c, k, s) {
        body(c, k, 24, 18, 52, 78, 6, 0.6); for (var i = 0; i < 5; i++) { ln(c, 33, 34 + i * 11, 56, 34 + i * 11, 0.16, 1.2); ring(c, 65, 34 + i * 11, 2.4, 0.4, 1); }
        body(c, k, 52, 66, 36, 36, 18, 0.7); arc(c, 70, 84, 9, -0.85 * PI, 0.65 * PI, 0.95, 1.9); ln(c, 61.6, 81, 60.6, 74, 0.95, 1.9); ln(c, 61.6, 81, 68, 80, 0.95, 1.9);
    },
    printer: function (c, k, s) {
        body(c, k, 28, 20, 44, 34, 3, 0.45); for (var i = 0; i < 3; i++) ln(c, 35, 29 + i * 7, 65 - i * 6, 29 + i * 7, 0.22, 1.2);
        body(c, k, 12, 48, 76, 36, 7, 0.65); well(c, k, 24, 68, 52, 6, 3); dot(c, 79, 57, 2, s.on === false ? 0.2 : 1);
        body(c, k, 28, 72, 44, 26, 3, 0.5); if (s.n > 0) { lit(c, 35, 82, 65, 82, 1.4); lit(c, 35, 89, 55, 89, 1.4); }
    },
    keycaps: function (c, k, s) {
        function cap(x, y, w, t, a) { body(c, k, x, y, w, 30, 6, a); body(c, k, x + 3.5, y + 2.5, w - 7, 22, 4.5, a * 0.6); word(c, t, x + w / 2, y + 14, 10.5, 1, 500); }
        cap(12, 26, 46, "Super", 0.6); cap(62, 26, 28, "K", 0.5); cap(12, 62, 34, "Ctrl", 0.4); cap(50, 62, 40, "Shift", 0.35);
    },
    share: function (c, k, s) {
        var on = s.on !== false; ln(c, 34, 60, 68, 38, on ? 0.55 : 0.16, 1.4); ln(c, 34, 60, 68, 84, on ? 0.55 : 0.16, 1.4);
        body(c, k, 14, 44, 34, 34, 17, 0.7); dot(c, 31, 61, 4, on ? 1 : 0.3); body(c, k, 58, 24, 28, 28, 14, 0.55); dot(c, 72, 38, 3, on ? 0.9 : 0.25); body(c, k, 58, 70, 28, 28, 14, 0.45); dot(c, 72, 84, 3, on ? 0.9 : 0.25);
    },
    // Hyprland's floor: one window in front of another
    layout: function (c, k, s) {
        body(c, k, 12, 20, 36, 76, 6, 0.6); ln(c, 19, 30, 38, 30, 0.5, 1.4); body(c, k, 54, 20, 34, 35, 6, 0.6); body(c, k, 54, 61, 34, 35, 6, 0.35);
    },
    windows: function (c, k, s) {
        body(c, k, 30, 24, 58, 44, 5, 0.35); ln(c, 37, 32, 48, 32, 0.3, 1.2); body(c, k, 12, 44, 62, 48, 5, 0.7); ln(c, 19, 53, 34, 53, 0.6, 1.2); dot(c, 67, 53, 1.8, 1);
        for (var i = 0; i < 3; i++) ln(c, 19, 64 + i * 8, 60 - i * 9, 64 + i * 8, 0.18, 1.2);
    },
    rooms: function (c, k, s) {
        var n = Math.max(1, Math.min(5, s.n || 3)), w = 72 / n, at = s.at === undefined ? Math.floor(n * n / 2) : s.at;
        for (var r = 0; r < n; r++) for (var q = 0; q < n; q++) { var x = 14 + q * w + 1.8, y = 24 + r * w + 1.8, me = r * n + q === at; body(c, k, x, y, w - 3.6, w - 3.6, 4, me ? 1 : 0.28); if (me) dot(c, x + w / 2 - 1.8, y + w / 2 - 1.8, 3.2); }
    },
    saver: function (c, k, s) {
        body(c, k, 8, 26, 84, 54, 4.5, 0.6); well(c, k, 11, 29, 78, 47, 2.5); ln(c, 50, 85, 50, 92, 0.22, 7); lit(c, 70, 95, 30, 95, 1.8);
        c.beginPath(); c.arc(50, 52, 12, 0, 2 * PI); c.fillStyle = W(s.on === false ? 0.2 : 0.95); c.fill(); c.beginPath(); c.arc(55.5, 48.5, 10.5, 0, 2 * PI); c.fillStyle = k.onyx; c.fill();
        var p = [[22, 38], [30, 64], [74, 40], [80, 62], [68, 68], [19, 55]]; for (var i = 0; i < p.length; i++) dot(c, p[i][0], p[i][1], 0.9, 0.7);
    },
    lock: function (c, k, s) {
        arc(c, 50, 50, 17, PI, 2 * PI, 0.75, 4); ln(c, 33, 50, 33, 60, 0.6, 4); ln(c, 67, 50, 67, s.on === false ? 52 : 60, 0.6, 4);
        body(c, k, 22, 58, 56, 42, 8, 0.75); dot(c, 50, 75, 4.5); ln(c, 50, 78, 50, 86, 1, 2.4);
    },
    type: function (c, k, s) {
        body(c, k, 12, 24, 76, 72, 9, 0.55); c.font = "300 44px '" + (s.face || "Inter") + "'"; c.textAlign = "center"; c.textBaseline = "middle"; c.fillStyle = W(1); c.fillText("Aa", 50, 56);
        ln(c, 22, 76, 78, 76, 0.14, 1); ln(c, 22, 86, 60, 86, 0.14, 1); lit(c, 22, 76, 22 + 56 * Math.max(0.1, Math.min(1, s.v || 0.5)), 76, 1.6);
    },
    pointer: function (c, k, s) {
        ring(c, 40, 46, 30, 0.1, 1); ring(c, 40, 46, 20, 0.2, 1);
        c.beginPath(); c.moveTo(38, 40); c.lineTo(38, 88); c.lineTo(49, 78); c.lineTo(57, 95); c.lineTo(65, 91); c.lineTo(57, 75); c.lineTo(72, 74); c.closePath();
        var g = c.createLinearGradient(0, 40, 0, 95); g.addColorStop(0, k.jet); g.addColorStop(1, k.foot || k.onyx); c.fillStyle = g; c.fill(); c.lineJoin = "round"; c.lineWidth = lw(1.8); c.strokeStyle = W(0.95); c.stroke();
    },
    widgets: function (c, k, s) {
        body(c, k, 14, 20, 34, 34, 6, 0.6); ring(c, 31, 37, 10, 0.35, 1.2); ln(c, 31, 37, 31, 30, 1, 1.3); ln(c, 31, 37, 36, 40, 1, 1.3);
        body(c, k, 54, 20, 32, 34, 6, 0.5); lit(c, 60, 46, 80, 28, 1.6); body(c, k, 14, 60, 72, 18, 6, 0.45); ln(c, 22, 69, 52, 69, 0.4, 1.3); dot(c, 78, 69, 2); body(c, k, 14, 84, 34, 18, 6, 0.35); body(c, k, 54, 84, 32, 18, 6, 0.3);
    },
    dock: function (c, k, s) {
        body(c, k, 8, 26, 84, 62, 5, 0.3); body(c, k, 10, 70, 80, 16, 5, 0.75); for (var i = 0; i < 4; i++) body(c, k, 14 + i * 12, 73.5, 9, 9, 2.5, 0.6); dot(c, 84, 78, 1.8); lit(c, 14, 87.5, 23, 87.5, 1.6);
    },
    rocket: function (c, k, s) {
        c.beginPath(); c.moveTo(50, 14); c.bezierCurveTo(66, 28, 68, 50, 62, 74); c.lineTo(38, 74); c.bezierCurveTo(32, 50, 34, 28, 50, 14); c.closePath();
        var g = c.createLinearGradient(0, 14, 0, 74); g.addColorStop(0, k.jet); g.addColorStop(1, k.foot || k.onyx); c.fillStyle = g; c.fill(); edge(c, 34, 14, 32, 60, 0.8); c.lineWidth = lw(1.3); c.stroke();
        ring(c, 50, 42, 7, 0.75, 1.5); ln(c, 37, 60, 26, 78, 0.4, 1.5); ln(c, 63, 60, 74, 78, 0.3, 1.5); lit(c, 50, 102, 50, 80, 2.6); lit(c, 43, 94, 43, 80, 1.6); lit(c, 57, 94, 57, 80, 1.6);
    },
    bag: function (c, k, s) {
        arc(c, 50, 42, 13, PI, 2 * PI, 0.65, 2.2); body(c, k, 18, 40, 64, 58, 8, 0.7); ln(c, 50, 56, 50, 80, 1, 2); ln(c, 41, 72, 50, 81, 1, 2); ln(c, 59, 72, 50, 81, 1, 2);
    },
    find: function (c, k, s) {
        body(c, k, 16, 22, 56, 56, 28, 0.75); ring(c, 44, 50, 19, 0.16, 1); lit(c, 66, 72, 86, 94, 4.5); if (s.n > 0) word(c, s.n > 99 ? "99+" : String(s.n), 44, 51, 15, 1, 300);
    },
    prompt: function (c, k, s) {
        body(c, k, 10, 26, 80, 66, 7, 0.65); ln(c, 18, 35, 30, 35, 0.35, 1.2); dot(c, 82, 35, 1.6); ln(c, 22, 50, 31, 58, 1, 2.2); ln(c, 31, 58, 22, 66, 1, 2.2); lit(c, 38, 67, 56, 67, 2.2); ln(c, 22, 80, 62, 80, 0.14, 1.3);
    },
    browser: function (c, k, s) {
        body(c, k, 10, 26, 80, 66, 7, 0.65); well(c, k, 30, 32, 52, 8, 4); dot(c, 17, 36, 1.7, 0.8); dot(c, 23, 36, 1.7, 0.35); ln(c, 12, 45, 88, 45, 0.1, 1);
        ring(c, 50, 68, 15, 0.8, 1.4); ln(c, 35, 68, 65, 68, 0.4, 1.1); c.beginPath(); c.ellipse(43.5, 53, 13, 30); c.lineWidth = lw(1.1); c.strokeStyle = W(0.4); c.stroke();
    },
    note: function (c, k, s) {
        body(c, k, 24, 16, 54, 76, 5, 0.35); body(c, k, 18, 24, 54, 76, 5, 0.7); lit(c, 26, 36, 52, 36, 2); for (var i = 0; i < 5; i++) ln(c, 26, 48 + i * 9, 64 - (i % 2) * 12, 48 + i * 9, 0.2, 1.3);
    },
    calc: function (c, k, s) {
        body(c, k, 20, 16, 60, 88, 8, 0.65); well(c, k, 26, 23, 48, 18, 3.5); c.font = "300 13px Inter"; c.textAlign = "right"; c.textBaseline = "middle"; c.fillStyle = W(1); c.fillText(s.t || "3.14", 71, 32.5);
        for (var r = 0; r < 4; r++) for (var q = 0; q < 4; q++) { var last = q === 3 && r === 3; body(c, k, 26 + q * 12.6, 47 + r * 13, 10, 10, 3, last ? 1 : 0.35); if (last) dot(c, 31 + q * 12.6, 52 + r * 13, 1.8); }
    },
    play: function (c, k, s) {
        body(c, k, 14, 24, 72, 72, 36, 0.6); ring(c, 50, 60, 24, 0.14, 1.2); if (s.v >= 0) fade(c, 50, 60, 24, -PI / 2, -PI / 2 + 2 * PI * Math.max(0.01, s.v), 2.2);
        c.beginPath(); if (s.on) { c.rect(43, 51, 4.5, 18); c.rect(52.5, 51, 4.5, 18); } else { c.moveTo(45, 50); c.lineTo(61, 60); c.lineTo(45, 70); c.closePath(); } c.fillStyle = W(1); c.fill();
    },
    weather: function (c, k, s) {
        for (var i = 0; i < 8; i++) { var a = i * PI / 4; lit(c, 62 + 17 * Math.cos(a), 42 + 17 * Math.sin(a), 62 + 24 * Math.cos(a), 42 + 24 * Math.sin(a), 1.8); } ring(c, 62, 42, 12, 0.9, 1.8);
        c.save(); c.translate(-2, 14); KIND.cloudBody(c, k); c.restore();
    },
    cloudBody: function (c, k) {
        c.beginPath(); c.moveTo(28, 82); c.bezierCurveTo(8, 82, 8, 58, 25, 56); c.bezierCurveTo(26, 34, 56, 28, 63, 48); c.bezierCurveTo(88, 46, 94, 82, 72, 82); c.closePath();
        var g = c.createLinearGradient(0, 34, 0, 82); g.addColorStop(0, k.jet); g.addColorStop(1, k.foot || k.onyx); c.fillStyle = g; c.fill(); edge(c, 12, 34, 76, 48, 0.7); c.lineWidth = lw(1.3); c.stroke();
    },
    log: function (c, k, s) {
        body(c, k, 14, 20, 72, 82, 7, 0.6); for (var i = 0; i < 7; i++) { var hot = s.n > 0 && i === 3; dot(c, 23, 32 + i * 10, hot ? 2.2 : 1.3, hot ? 1 : 0.3); if (hot) lit(c, 30, 62, 74, 62, 2); else ln(c, 30, 32 + i * 10, 76 - (i * 17) % 30, 32 + i * 10, 0.18, 1.4); }
    },
    // the month, today lit (Time & language): s.d the day, s.f the weekday the 1st falls on
    calendar: function (c, k, s) {
        body(c, k, 14, 24, 72, 74, 8, 0.65); ln(c, 32, 18, 32, 29, 0.7, 2.4); ln(c, 68, 18, 68, 29, 0.7, 2.4); ln(c, 20, 41, 80, 41, 0.2, 1);
        var d = s.d || 1, f = s.f || 0, n = s.n || 31;
        for (var i = 1; i <= n; i++) { var q = i + f - 1, x = 23 + (q % 7) * 9, y = 50 + Math.floor(q / 7) * 8.4; if (i === d) dot(c, x, y, 3.4, 1); else dot(c, x, y, 1.3, i < d ? 0.2 : 0.45); }
    },
    // a package arriving (Updates on its section): s.n of them waiting
    box: function (c, k, s) {
        body(c, k, 18, 48, 64, 50, 5, 0.6); ln(c, 18, 62, 82, 62, 0.22, 1); body(c, k, 42, 48, 16, 14, 1.5, 0.45);
        lit(c, 50, 12, 50, 38, 2.4); ln(c, 42, 31, 50, 39, 1, 2.2); ln(c, 58, 31, 50, 39, 1, 2.2); if (s.n > 0) word(c, s.n > 99 ? "99+" : String(s.n), 50, 81, 15, 1, 300); else ln(c, 28, 82, 46, 82, 0.35, 1.6);
    },
    cogs: function (c, k, s) {
        function cog(x, y, r, n, a) { for (var i = 0; i < n; i++) { var t = i * 2 * PI / n; ln(c, x + r * Math.cos(t), y + r * Math.sin(t), x + (r + 4.5) * Math.cos(t), y + (r + 4.5) * Math.sin(t), a, 4); } body(c, k, x - r, y - r, 2 * r, 2 * r, r, a); ring(c, x, y, r * 0.38, a, 1.4); }
        cog(38, 50, 19, 9, 0.7); cog(70, 80, 12, 7, 0.45); if (s.n > 0) dot(c, 38, 50, 3.4);
    },
    access: function (c, k, s) {
        body(c, k, 14, 24, 72, 72, 36, 0.65); dot(c, 50, 42, 4.6); ln(c, 34, 53, 66, 53, 0.95, 3); ln(c, 50, 53, 50, 67, 0.95, 3); ln(c, 50, 67, 41, 83, 0.95, 3); ln(c, 50, 67, 59, 83, 0.95, 3);
    },
    cast: function (c, k, s) {
        body(c, k, 8, 26, 84, 58, 5, 0.6); well(c, k, 11, 29, 78, 52, 3); var on = s.on !== false; for (var i = 1; i <= 3; i++) arc(c, 20, 73, 4 + i * 9, -PI / 2, 0, on ? 1.1 - i * 0.26 : 0.16, 2.4); dot(c, 21, 72, 3.2, on ? 1 : 0.3);
    },
    layers: function (c, k, s) {
        for (var i = 3; i >= 0; i--) { var y = 34 + i * 14; c.beginPath(); c.moveTo(50, y - 14); c.lineTo(86, y); c.lineTo(50, y + 14); c.lineTo(14, y); c.closePath(); var g = c.createLinearGradient(0, y - 14, 0, y + 14); g.addColorStop(0, k.jet); g.addColorStop(1, k.foot || k.onyx); c.fillStyle = g; c.fill(); c.lineWidth = lw(1.2); c.lineJoin = "round"; c.strokeStyle = W(0.85 - i * 0.2); c.stroke(); }
    },
    bell: function (c, k, s) {
        c.beginPath(); c.moveTo(22, 82); c.bezierCurveTo(32, 74, 30, 62, 31, 52); c.bezierCurveTo(32, 36, 41, 28, 50, 28); c.bezierCurveTo(59, 28, 68, 36, 69, 52); c.bezierCurveTo(70, 62, 68, 74, 78, 82); c.closePath();
        var g = c.createLinearGradient(0, 28, 0, 82); g.addColorStop(0, k.jet); g.addColorStop(1, k.foot || k.onyx); c.fillStyle = g; c.fill(); edge(c, 22, 28, 56, 54, 0.75); c.lineWidth = lw(1.3); c.stroke(); arc(c, 50, 84, 8, 0.08 * PI, 0.92 * PI, 0.8, 1.6); ln(c, 50, 22, 50, 28, 0.6, 1.6);
        var n = s.n || 0; if (s.on === false) ln(c, 24, 26, 78, 96, 1, 1.8); else if (n > 0) { dot(c, 71, 35, 10); c.font = "600 11px Inter"; c.textAlign = "center"; c.textBaseline = "middle"; c.fillStyle = k.onyx; c.fillText(n > 9 ? "9+" : String(n), 71, 35.5); }
    }
};
function has(kind) { return KIND[kind] !== undefined; }
function paint(c, w, h, kind, k, s) {
    c.reset();
    G = k.gamma || 1; E1 = k.e1 || 0.36; E2 = k.e2 || 0.16;
    var f = KIND[kind]; if (!f) return;
    var z = Math.min(w / 100, h / 120);
    MINW = k.minPx > 0 && z > 0 ? k.minPx / z : 0;
    c.translate((w - 100 * z) / 2, (h - 120 * z) / 2); c.scale(z, z);
    f(c, k, s || {});
}

// ════════ which drawing ═══════════════════════════════════════════════════════════════════════════════════════════════
// which drawing a page opens with, by its catalog key
var PAGE = { about: "laptop", sound: "speaker", display: "monitor", bluetooth: "bluetooth", network: "wifi", appearance: "look", wallpaper: "monitor",
    apps: "grid", account: "person", mouse: "mouse", keyboard: "keyboard", phone: "phone", hardware: "chip", notifications: "bell", power: "battery",
    storage: "disk", drives: "drives", usb: "stick", updates: "update", backup: "vault", recovery: "undo", health: "pulse", security: "shield", firewall: "wall", secboot: "shield",
    datetime: "clock", language: "globe", privacy: "eye", permissions: "key", online: "cloud", reset: "reset", printers: "printer", shortcuts: "keycaps", sharing: "share", compositor: "windows", station: "rooms", sessions: "layout", idle: "saver", screenlock: "lock", fonts: "type", cursor: "pointer", widgets: "widgets", dock: "dock", startup: "rocket",
    store: "bag", "store-search": "find", terminal: "prompt", browser: "browser", notes: "note", calculator: "calc", media: "play", weather: "weather", control: "chip", monitor: "pulse", services: "cogs", logs: "log", access: "access", screenshare: "cast", layerlab: "layers" };
// a section's hero and Home tile: never the drawing of the section's own first page, so the two do not stand one under the other
var ROOM = { system: "cogs", devices: "headphones", network: "globe", personal: "layers", apps: "windows", accounts: "person", time: "calendar", access: "access", privacy: "shield", updates: "update",
    about: "laptop", developer: "chip", condition: "pulse" };
// the same for a page whose own hero shares its section's drawing
var TILE = { security: "lock", updates: "box", about: "log" };
function forTile(key) { return TILE[key] || forPage(key); }
function forPage(key) { if (String(key).indexOf("room:") === 0) return ROOM[String(key).slice(5)] || "window"; var a = PAGE[key] || PAGE[String(key).replace(/^app-/, "").replace("_", "")]; return a && KIND[a] ? a : "window"; }
