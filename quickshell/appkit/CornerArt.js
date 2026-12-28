.pragma library
// CornerArt (T-0317): still pictures of the night sky, in ASCII characters, for the corner of an app window.
// AppCornerArt.qml asks for a picture as a grid of characters and draws it once; nothing here moves or keeps time.
//
//   grid(o)      the picture `o.piece` on `o.cols` x `o.rows` characters of `o.cw` x `o.ch` pixels (CW x CH at one pixel a dot). The middle of the
//                piece stands at (o.cx, o.cy) pixels from the top left of the grid and `o.r` pixels is its radius.
//                Returns { cols, rows, g: [character 0..10 per cell], c: [colour 0..12 per cell] }.
//   blank(pic, rects)   takes out the cells that lie under one of `rects` ({ x, y, w, h } in pixels, same origin): what
//                stands in front of the picture (a button, a title, a card) covers it, as a thing in front does.
//   inked(pic), inkedIn(pic, rect)   how many characters the picture has, and how many under a rectangle
//   paint(g, pic, colours, u)   draws the grid on a Canvas 2D context: every character from its own 5 x 7 dots, one
//                dot `u` pixels, so no typeface is needed and the picture is the same on every machine.
//
// A piece is a function of a place (x, y) in units of its radius, y up, that returns how bright the place is (0..1),
// or -1 where the piece is solid and dark (the night side of a moon, the disc of an eclipse): no star shows through there.
// The constellation is not a function of a place: its stars and the dots between them are set into the grid one by one.
// Characters, darkest to brightest:  . : - = + * x % # @   Colours 0..10 follow them, 11 and 12 are the stars' own.

var GLYPHS = " .:-=+*x%#@";
var CW = 7, CH = 11;                                          // a character's cell, in dots: 5 x 7 and the room round it
// the characters' own dots: seven rows of five, the left dot is 16
var DOTS = [
    [0, 0, 0, 0, 0, 0, 0],
    [0, 0, 0, 0, 0, 4, 0],
    [0, 0, 4, 0, 0, 4, 0],
    [0, 0, 0, 14, 0, 0, 0],
    [0, 0, 14, 0, 14, 0, 0],
    [0, 4, 4, 31, 4, 4, 0],
    [0, 4, 21, 14, 21, 4, 0],
    [0, 0, 17, 10, 4, 10, 17],
    [24, 25, 2, 4, 8, 19, 3],
    [10, 10, 31, 10, 31, 10, 10],
    [14, 17, 23, 21, 23, 16, 14]
];
var PIECES = ["moon", "half", "crescent", "planet", "giant", "eclipse", "blackhole", "galaxy", "comet", "meteors", "constellation", "stars",
              "nebula", "binary", "pulsar", "supernova", "cluster", "asteroids", "horizon", "ringmoon", "twins", "spiral", "wormhole", "quasar",
              "pillars", "corona", "orbits", "aurora"];

function fract(v) { return v - Math.floor(v); }
function hash(x, y) { return fract(Math.sin(x * 127.1 + y * 311.7) * 43758.5453); }
function sstep(a, b, v) { var t = Math.max(0, Math.min(1, (v - a) / (b - a))); return t * t * (3 - 2 * t); }
function noise(x, y) {
    var xi = Math.floor(x), yi = Math.floor(y), xf = x - xi, yf = y - yi;
    xf = xf * xf * (3 - 2 * xf); yf = yf * yf * (3 - 2 * yf);
    var a = hash(xi, yi), b = hash(xi + 1, yi), c = hash(xi, yi + 1), d = hash(xi + 1, yi + 1);
    return a + (b - a) * xf + (c - a) * yf + (a - b - c + d) * xf * yf;
}
function fbm(x, y) { return (noise(x, y) * 0.5 + noise(x * 2.03 + 7.1, y * 2.03 + 3.3) * 0.25 + noise(x * 4.1 + 1.7, y * 4.1 + 9.2) * 0.125) / 0.875; }

// a ball lit from (sx, sy, sz): the ground `tone` (0..1) by day, a few dots by night, a thin edge all round
function ball(x, y, sx, sy, sz, tone, cellSeed) {
    var rr = x * x + y * y;
    if (rr >= 1) return 0;
    var z = Math.sqrt(1 - rr), sun = x * sx + y * sy + z * sz, day = sstep(-0.10, 0.30, sun);
    var lit = 0.34 + 0.66 * Math.min(1.15, tone) * (0.50 + 0.50 * Math.max(sun, 0));
    var v = lit * day + Math.pow(1 - z, 2.5) * 0.45 * sstep(-0.15, 0.5, sun);
    if (day < 0.12) return (z < 0.30 || cellSeed > 0.86) ? 0.13 : -1;      // the night side: solid, its edge in dots
    return Math.max(0.2, Math.min(1, v));
}
function glow(x, y, sx, sy, reach, top) {                     // a little light off the lit edge
    var r = Math.sqrt(x * x + y * y);
    if (r < 1 || r > 1 + reach) return 0;
    var g = 1 - (r - 1) / reach;
    return top * g * g * sstep(-0.2, 0.6, (x * sx + y * sy) / r);
}

function moonGround(x, y) {
    var seas = fbm(x * 2.2 + 5.0, y * 2.2 + 1.0), pits = noise(x * 6.0 + 3.0, y * 6.0 + 8.0);
    return 0.86 - 0.40 * sstep(0.45, 0.70, seas) - 0.16 * sstep(0.62, 0.82, pits);
}
function pieceMoon(x, y, seed) {
    var v = ball(x, y, -0.45, 0.35, 0.82, moonGround(x, y), seed);
    return v !== 0 ? v : glow(x, y, -0.45, 0.35, 0.14, 0.26);
}
function pieceHalf(x, y, seed) {                              // a half moon: the light comes from the side
    var v = ball(x, y, -0.93, 0.26, 0.26, moonGround(x, y), seed);
    return v !== 0 ? v : glow(x, y, -0.93, 0.26, 0.14, 0.26);
}
function pieceCrescent(x, y, seed) {                          // a thin moon: the light comes from behind it
    var v = ball(x, y, -0.80, 0.25, -0.54, moonGround(x, y) + 0.25, seed);
    return v !== 0 ? v : glow(x, y, -0.80, 0.25, 0.16, 0.30);
}

// a banded planet with a storm; the storm winds the ground around its eye
function giantGround(bx, by, bz) {
    var ex = 0.5515, ey = -0.3810, ez = 0.7420;               // the eye of the storm
    var dot = bx * ex + by * ey + bz * ez, d = Math.acos(Math.max(-1, Math.min(1, dot)));
    var w = 2.6 * Math.exp(-d * d / 0.045), cw = Math.cos(w), sw = Math.sin(w);
    var cx = ey * bz - ez * by, cy = ez * bx - ex * bz, cz = ex * by - ey * bx;
    var gx = bx * cw + cx * sw + ex * dot * (1 - cw), gy = by * cw + cy * sw + ey * dot * (1 - cw);
    var turb = fbm(gx * 2.6 + 3.7, gy * 2.6 + 1.9);
    var tone = 0.60 + 0.28 * Math.sin((gy * 5.5 + (turb - 0.5) * 1.5) * Math.PI) + 0.30 * (fbm(gx * 6.0, gy * 6.0 + 4.0) - 0.5);
    tone *= 0.25 + 0.75 * sstep(0.02, 0.11, d);
    return tone + 0.30 * Math.exp(-Math.pow((d - 0.17) / 0.05, 2));
}
// the planet's axes as seen from the front: tipped `tilt` towards the viewer, rolled `roll` (negative: right side lower)
function axes(tilt, roll) {
    var ct = Math.cos(tilt), st = Math.sin(tilt), cr = Math.cos(roll), sr = Math.sin(roll);
    return { x: [cr, sr, 0], y: [-sr * ct, cr * ct, st], z: [sr * st, -cr * st, ct] };
}
var GIANT = axes(0.24, -0.28), RINGED = axes(0.36, -0.30);
var SUN = [-0.45038, 0.35030, 0.82124];
function ringDensity(r) {                                     // one broad ring with the one dark gap in it
    return sstep(1.30, 1.40, r) * (1 - sstep(2.06, 2.16, r)) * (1 - 0.85 * sstep(1.80, 1.84, r) * (1 - sstep(1.88, 1.92, r)));
}
function pieceGiant(x, y, seed) {
    var rr = x * x + y * y, A = GIANT;
    if (rr >= 1) return glow(x, y, SUN[0], SUN[1], 0.10, 0.30);
    var z = Math.sqrt(1 - rr);
    var bx = x * A.x[0] + y * A.x[1], by = x * A.y[0] + y * A.y[1] + z * A.y[2], bz = x * A.z[0] + y * A.z[1] + z * A.z[2];
    return ball(x, y, SUN[0], SUN[1], SUN[2], giantGround(bx, by, bz), seed);
}
function piecePlanet(x, y, seed) {
    // the ring: where this line of sight meets the plane of the planet's equator
    var A = RINGED, tz = -(x * A.y[0] + y * A.y[1]) / A.y[2];
    var px = x * A.x[0] + y * A.x[1], pz = x * A.z[0] + y * A.z[1] + tz * A.z[2];
    var rad = Math.sqrt(px * px + pz * pz), dens = ringDensity(rad), ring = 0;
    if (dens > 0) {
        var dp = x * SUN[0] + y * SUN[1] + tz * SUN[2];
        var ox = x - SUN[0] * dp, oy = y - SUN[1] * dp, oz = tz - SUN[2] * dp;
        var dark = dp < 0 && ox * ox + oy * oy + oz * oz < 1;            // the planet's shadow on the ring
        ring = dens * (0.86 + 0.14 * Math.sin(rad * 14.0)) * (dark ? 0.24 : 1) * 0.58;
    }
    var rr = x * x + y * y;
    if (rr < 1) {
        if (tz > 0 && ring > 0.12) return ring;                          // the near half of the ring, in front of the planet
        var z = Math.sqrt(1 - rr);
        var bx = x * A.x[0] + y * A.x[1], by = x * A.y[0] + y * A.y[1] + z * A.y[2], bz = x * A.z[0] + y * A.z[1] + z * A.z[2];
        var v = ball(x, y, SUN[0], SUN[1], SUN[2], giantGround(bx, by, bz), seed);
        var lby = SUN[0] * A.y[0] + SUN[1] * A.y[1] + SUN[2] * A.y[2], ts = -by / lby;      // the ring's shadow on the planet
        if (v > 0 && ts > 0) {
            var lbx = SUN[0] * A.x[0] + SUN[1] * A.x[1], lbz = SUN[0] * A.z[0] + SUN[1] * A.z[1] + SUN[2] * A.z[2];
            var hx = bx + ts * lbx, hz = bz + ts * lbz;
            v = Math.max(0.2, v * (1 - 0.50 * ringDensity(Math.sqrt(hx * hx + hz * hz))));
        }
        return v;
    }
    return ring > 0.09 ? ring : glow(x, y, SUN[0], SUN[1], 0.10, 0.30);
}

// the sun behind the moon: a black disc, the corona with its streamers, one bead of light on the edge
function pieceEclipse(x, y) {
    var r = Math.sqrt(x * x + y * y), th = Math.atan2(y, x);
    var bead = Math.exp(-(Math.pow(x - 0.74, 2) + Math.pow(y - 0.70, 2)) / 0.012);
    if (r < 1) return bead > 0.5 ? 1 : -1;
    var rays = 0.62 + 0.38 * Math.pow(Math.abs(Math.sin(th * 3.0 + 0.6)), 1.6) + 0.20 * (noise(th * 5.0 + 2.0, 3.0) - 0.5);
    var v = 1.10 * Math.exp(-(r - 1) * (6.2 - 3.6 * rays)) * (0.50 + 0.50 * rays);
    v = Math.max(v, bead);
    return v > 0.09 ? Math.min(1, v) : 0;
}

// a black hole: the shadow, the thin ring of light around it, and the disc of gas that is bent over its top
function pieceBlackhole(x, y) {
    var r = Math.sqrt(x * x + y * y);
    // the disc of gas, seen almost from the side (tipped 0.17), rolled a little
    var c = 0.9950, s = -0.0998, ax = x * c - y * s, ay = x * s + y * c;
    var tz = -ay / 0.1692, rad = Math.sqrt(ax * ax + tz * tz), disc = 0;
    if (rad > 1.55 && rad < 4.4) {
        var fall = Math.pow(1.55 / rad, 1.15) * sstep(4.4, 3.5, rad) * sstep(1.55, 1.75, rad);
        var lanes = 0.72 + 0.28 * Math.sin(rad * 9.0 + 1.2 * Math.sin(Math.atan2(ax, tz) * 3.0));
        disc = fall * lanes * (1 - 0.42 * ax / rad);                     // the side that comes towards us is brighter
    }
    if (r < 1) return (tz > 0 && disc > 0.12) ? Math.min(1, disc) : -1;
    var side = 1 - 0.30 * x / r;
    var ring = 0.95 * Math.exp(-Math.pow((r - 1.07) / 0.085, 2)) * side;                 // the ring of light
    var bent = 0.62 * Math.exp(-Math.pow((r - 1.42) / 0.26, 2)) * Math.pow(Math.abs(y) / r, 1.5) * side * (y > 0 ? 1 : 0.55);   // the far disc, bent over
    var v = Math.max(disc, Math.max(ring, bent));
    return v > 0.09 ? Math.min(1, v) : 0;
}

// a galaxy seen at a slant: two arms and a bright middle, after the Nyxus swirl
function pieceGalaxy(x, y, seed) {
    var gx = x * 0.8776 + y * 0.4794, gy = (-x * 0.4794 + y * 0.8776) / 0.50;
    var r = Math.sqrt(gx * gx + gy * gy), th = Math.atan2(gy, gx);
    var arms = 0.5 + 0.5 * Math.cos(2.0 * (th + 2.4 * Math.log(r + 0.04)));
    var v = Math.exp(-r * r * 1.5) * (0.16 + 0.95 * arms * arms) + 0.85 * Math.exp(-r * r * 26.0);
    v *= 0.74 + 0.46 * seed;
    return v > 0.09 ? Math.min(1, v) : 0;
}

// a comet: the head at the middle, the tail fanning out to the upper right
function pieceComet(x, y) {
    var dx = 0.9063, dy = 0.4226, along = x * dx + y * dy, across = Math.abs(x * dy - y * dx);
    var head = Math.exp(-(x * x + y * y) / 0.030);
    if (along <= 0) return head > 0.09 ? head : 0;
    var wide = 0.07 + 0.20 * along, tail = Math.exp(-Math.pow(across / wide, 2)) / (1 + 1.5 * along) * sstep(3.4, 2.2, along);
    tail *= 0.74 + 0.26 * noise(along * 7.0, across * 26.0 + 4.0);
    var v = Math.max(head * 1.2, tail * 1.25);
    return v > 0.09 ? Math.min(1, v) : 0;
}

// three shooting stars, caught still: each a bright head and a thinning tail
var METEORS = [[-0.20, 0.10, 2.2], [1.55, 0.62, 1.5], [-1.90, 0.78, 1.2]];      // head x, head y, length
function pieceMeteors(x, y) {
    var dx = 0.9063, dy = 0.4226, best = 0;
    for (var i = 0; i < METEORS.length; i++) {
        var px = x - METEORS[i][0], py = y - METEORS[i][1], along = px * dx + py * dy, across = Math.abs(px * dy - py * dx);
        if (along < -0.05 || along > METEORS[i][2]) continue;
        var v = Math.max(0, 1 - across / 0.085) * Math.pow(1 - Math.max(0, along) / METEORS[i][2], 1.3) * 1.25;
        if (v > best) best = v;
    }
    return best > 0.10 ? Math.min(1, best) : 0;
}
// ---- T-0319: sixteen more, so that every window, room and page can have its own -------------------------------------
function gauss(d, w) { return Math.exp(-(d * d) / (w * w)); }
function shown(v) { return v > 0.09 ? Math.min(1, v) : 0; }
// a small star with a short cross of light: a cluster's stars, a hot core
function sparkle(x, y, size) {
    var d2 = (x * x + y * y) / (size * size);
    return 1.15 * Math.exp(-d2 * 2.2) + 0.50 * Math.exp(-Math.abs(x) / (size * 1.5) - y * y / (size * size * 0.10))
         + 0.50 * Math.exp(-Math.abs(y) / (size * 1.5) - x * x / (size * size * 0.10));
}
// how near (x, y) is to the ellipse a : b turned by (c, s), measured across the line; `at` gets the angle on it
function ellipseGap(x, y, a, b, c, s) {
    var u = (x * c + y * s) / a, w = (-x * s + y * c) / b, r = Math.sqrt(u * u + w * w) || 1e-6;
    var gx = u / a, gy = w / b, slope = Math.sqrt(gx * gx + gy * gy) / r || 1e-6;
    return { gap: Math.abs(r - 1) / slope, th: Math.atan2(w, u) };
}

// a veil of gas, drifting to the right, with two young stars in it
function pieceNebula(x, y, seed) {
    var bend = y - 0.16 * Math.sin(x * 1.7 + 0.4), wx = x + 0.55 * fbm(x * 1.3 + 2.0, y * 1.3 + 7.0), wy = bend + 0.55 * fbm(x * 1.3 + 9.0, y * 1.3 + 4.0);
    var body = Math.exp(-(x * x) / 2.3 - (bend * bend) / 0.40), gas = fbm(wx * 1.9 + 3.0, wy * 2.6 + 5.0);
    var folds = 1 - Math.abs(2 * fbm(wx * 1.5 + 11.0, wy * 2.4 + 2.0) - 1);
    var v = body * (1.55 * sstep(0.34, 0.78, gas) + 0.60 * Math.pow(folds, 5)) * (0.80 + 0.30 * seed);
    v = Math.max(v * 0.86, sparkle(x + 0.42, y - 0.12, 0.085), 0.8 * sparkle(x - 0.55, y + 0.20, 0.065));
    return shown(v);
}
// two suns round one middle, the small one on its way past the large one, and the path they share in dots
function pieceBinary(x, y, seed) {
    var ax = x + 0.50, ay = y + 0.10, bx = x - 0.92, by = y - 0.34;
    var a = ball(ax / 0.56, ay / 0.56, 0.62, 0.20, 0.75, 0.80 + 0.35 * fbm(ax * 5.0 + 2.0, ay * 5.0), seed);
    if (a !== 0) return a;
    var b = ball(bx / 0.29, by / 0.29, -0.70, -0.16, 0.70, 1.05, seed);
    if (b !== 0) return b;
    var v = Math.max(glow(ax / 0.56, ay / 0.56, 0.62, 0.20, 0.34, 0.34), glow(bx / 0.29, by / 0.29, -0.70, -0.16, 0.55, 0.34));
    var e = ellipseGap(x - 0.12, y - 0.10, 1.38, 0.52, 0.9553, 0.2955);
    if (e.gap < 0.055 && fract(e.th * 5.1) < 0.46) v = Math.max(v, 0.15);
    return shown(v);
}
// a neutron star: a point of light, its two jets, and the lines of its field
function piecePulsar(x, y) {
    var c = 0.8988, s = 0.4384, u = x * c - y * s, w = x * s + y * c;        // w runs along the jets
    var r = Math.sqrt(x * x + y * y), al = Math.abs(w), wide = 0.050 + 0.150 * al;
    var jet = gauss(u, wide) * 1.05 * Math.exp(-al * 0.72) * sstep(1.30, 0.80, al) * (0.78 + 0.40 * noise(w * 8.0, 4.0));
    var v = Math.max(jet, 1.35 * Math.exp(-r * r / 0.026));
    // the field: a line leaves the star near one pole and comes back at the other (r = L sin^2)
    var sin2 = r > 0 ? (u * u) / (r * r) : 0;
    if (r > 0.24 && Math.abs(r - 0.78 * sin2) < 0.060) v = Math.max(v, 0.33);
    if (r > 0.60 && Math.abs(r - 1.42 * sin2) < 0.050) v = Math.max(v, 0.14);
    return shown(v);
}
// a star that has burst: the shell, torn and thicker on one side, the threads in it, and what is left in the middle
function pieceSupernova(x, y, seed) {
    var r = Math.sqrt(x * x + y * y), th = Math.atan2(y, x), cx = Math.cos(th), cy = Math.sin(th);
    var edge = 0.78 + 0.26 * (fbm(cx * 2.0 + 5.0, cy * 2.0 + 3.0) - 0.5), side = 0.80 + 0.20 * (-cx * 0.8 + cy * 0.6);
    var shell = gauss(r - edge, r > edge ? 0.080 : 0.13) * side * (0.74 + 0.46 * noise(cx * 5.0 + 4.0, cy * 5.0 + 8.0));
    var ray = Math.pow(0.5 + 0.5 * Math.cos(th * 11.0 + 2.2 * noise(cx * 3.0, cy * 3.0 + 6.0)), 3.0);
    var inner = r < edge ? 0.34 * ray * sstep(0.16, 0.42, r) : 0, thrown = r > edge ? 0.66 * ray * Math.exp(-(r - edge) * 5.0) : 0;
    return shown(Math.max(shell * (0.90 + 0.2 * seed), inner, thrown, 1.3 * Math.exp(-r * r / 0.012), 0.34 * Math.exp(-r * r / 0.05)));
}
// the seven sisters: seven stars of different size in the haze they light
var SISTERS = [[-0.62, 0.06, 0.150], [0.02, 0.42, 0.120], [0.16, -0.10, 0.130], [0.70, 0.16, 0.105], [0.62, -0.42, 0.115], [-0.12, -0.52, 0.090], [1.16, -0.16, 0.085]];
function pieceCluster(x, y) {
    var v = 0, haze = 0;
    for (var i = 0; i < SISTERS.length; i++) {
        var dx = x - SISTERS[i][0], dy = y - SISTERS[i][1], z = SISTERS[i][2];
        v = Math.max(v, sparkle(dx, dy, z));
        haze += z * 2.6 * Math.exp(-(dx * dx + dy * dy) / 0.085);
    }
    var threads = fbm(x * 1.6 + 0.9 * y + 2.0, (y - 0.7 * x) * 5.0 + 6.0);
    return shown(Math.max(v, haze * 0.95 * sstep(0.36, 0.72, threads)));
}
// a belt of stones: a broad arc seen at a slant, thick in its middle, with a few larger ones
var STONES = [[-0.98, 0.17, 0.11], [-0.33, -0.20, 0.15], [0.48, -0.30, 0.12], [1.12, 0.00, 0.17], [1.60, 0.42, 0.09]];
function pieceAsteroids(x, y, seed) {
    for (var i = 0; i < STONES.length; i++) {
        var dx = (x - STONES[i][0]) / STONES[i][2], dy = (y - STONES[i][1]) / (STONES[i][2] * 0.86);
        var rough = 1 + 0.30 * (noise(dx * 1.7 + i * 3.0, dy * 1.7 + 4.0) - 0.5), d = (dx * dx + dy * dy) / (rough * rough);
        if (d < 1) return Math.max(0.22, Math.min(1, 0.62 - 0.40 * dx + 0.34 * dy));
    }
    var arc = 0.21 * (x - 0.20) * (x - 0.20) - 0.24 + 0.16 * x, off = y - arc, wide = 0.23 * Math.exp(-(x * x) / 2.6) + 0.035;
    var there = Math.exp(-(off * off) / (wide * wide)) * sstep(2.3, 1.5, Math.abs(x));
    return seed < there * 0.62 ? 0.12 + 0.52 * fract(seed * 57.3) * (0.35 + there * 0.65) : 0;
}
// the edge of a world from close by: its lit line of air, and the ground falling away into its night
function pieceHorizon(x, y, seed) {
    var R = 2.15, dx = x - 0.35, dy = y + 1.62, r = Math.sqrt(dx * dx + dy * dy), sun = (-0.50 * dx + 0.866 * dy) / r, lit = sstep(0.42, 0.98, sun);
    if (r >= R) return shown(0.62 * lit * Math.exp(-(r - R) / 0.075));
    var deep = R - r, ground = 0.55 + 0.75 * (fbm(x * 3.4 + 2.0, y * 5.2 + 6.0) - 0.5);
    var v = lit * (1.05 * Math.exp(-deep / 0.085) + 0.78 * ground * Math.exp(-deep / 0.40)) * sstep(1.10, 0.62, deep);
    return v > 0.09 ? Math.min(1, v * (0.92 + 0.16 * seed)) : -1;
}
// a small moon in one thin ring, rolled the other way from the great planet's
var SMALL = axes(0.30, 0.42);
function pieceRingmoon(x, y, seed) {
    var A = SMALL, tz = -(x * A.y[0] + y * A.y[1]) / A.y[2], px = x * A.x[0] + y * A.x[1], pz = x * A.z[0] + y * A.z[1] + tz * A.z[2];
    var rad = Math.sqrt(px * px + pz * pz), ring = 0.60 * sstep(1.02, 1.08, rad) * (1 - sstep(1.32, 1.38, rad));
    var qx = x / 0.60, qy = y / 0.60;
    if (qx * qx + qy * qy < 1 && !(tz > 0 && ring > 0.12)) return ball(qx, qy, -0.55, 0.42, 0.72, moonGround(qx, qy) + 0.08, seed);
    if (ring > 0.09) return ring * (tz > 0 ? 1.0 : 0.62) * (0.86 - 0.22 * px / rad);
    return glow(qx, qy, -0.55, 0.42, 0.16, 0.26);
}
// a thin moon and its small companion, lit by the same sun
function pieceTwins(x, y, seed) {
    var ax = (x + 0.22) / 0.92, ay = (y + 0.04) / 0.92, v = ball(ax, ay, -0.84, 0.20, -0.50, moonGround(ax, ay) + 0.25, seed);
    if (v !== 0) return v;
    var bx = (x - 1.08) / 0.27, by = (y - 0.46) / 0.27, w = ball(bx, by, -0.80, 0.30, 0.10, 1.05, seed);
    return w !== 0 ? w : Math.max(glow(ax, ay, -0.84, 0.20, 0.16, 0.30), glow(bx, by, -0.80, 0.30, 0.40, 0.24));
}
// a barred spiral, seen almost from above: a straight bar, and an arm from each of its ends
function pieceSpiral(x, y, seed) {
    var gx = x * 0.9397 - y * 0.3420, gy = (x * 0.3420 + y * 0.9397) / 0.72, r = Math.sqrt(gx * gx + gy * gy), th = Math.atan2(gy, gx);
    var bar = 0.92 * gauss(gy, 0.105) * sstep(0.56, 0.40, Math.abs(gx)), core = 1.1 * Math.exp(-r * r / 0.030), v = Math.max(bar, core);
    if (r > 0.36 && r < 1.35) {
        var want = 2.05 * Math.log(r / 0.44), off = Math.abs(fract((th + want) / Math.PI + 0.5) - 0.5) * Math.PI;     // two arms, half a turn apart
        v = Math.max(v, 0.92 * gauss(off * r, 0.115 + 0.03 * r) * sstep(1.32, 0.62, r) * (0.62 + 0.60 * seed));
        v = Math.max(v, 0.16 * Math.exp(-r * r * 1.4) * (seed > 0.55 ? 1 : 0));
    }
    return shown(v);
}
// a throat in space: rings that sink away to one side, each smaller and nearer the next, the far ones the brighter
function pieceWormhole(x, y) {
    var best = 0;
    for (var k = 0; k < 6; k++) {
        var z = Math.pow(0.70, k), cx = 0.42 * (1 - z), cy = -0.34 * (1 - z), e = ellipseGap(x - cx, y - cy, 1.28 * z, 0.92 * z, 0.9689, 0.2474);
        var light = (0.24 + 0.115 * k) * (0.72 + 0.28 * Math.cos(e.th - 2.4 + 0.35 * k));
        best = Math.max(best, light * gauss(e.gap, 0.050 + 0.006 * (5 - k)));
    }
    var dx = x - 0.40, dy = y + 0.32;
    best = Math.max(best, 1.1 * Math.exp(-(dx * dx + dy * dy) / 0.010));
    return best > 0.11 ? Math.min(1, best) : 0;
}
// a quasar: a burning middle in a wide thin disc, and one long flare from each of its poles
function pieceQuasar(x, y, seed) {
    var c = 0.9511, s = 0.3090, u = x * c + y * s, w = -x * s + y * c, r2 = u * u + w * w;
    var rad = Math.sqrt(u * u + (w / 0.27) * (w / 0.27)), disc = 0;
    if (rad < 1.55) disc = (0.20 + 0.90 * Math.exp(-rad * 1.7)) * sstep(1.55, 1.15, rad) * (0.80 + 0.20 * Math.cos(rad * 13.0)) * (1.05 - 0.25 * u);
    var al = Math.abs(w), flare = gauss(u, 0.046 + 0.030 * al) * 1.10 * Math.exp(-al * 0.80) * sstep(0.98, 0.66, al);
    return shown(Math.max(disc * (0.86 + 0.24 * seed), flare, 1.40 * Math.exp(-r2 / 0.034), 0.40 * Math.exp(-r2 / 0.10)));
}
// three pillars of dust: dark within, lit along the side and the crown that face the light
var PILLARS = [[-0.62, 0.82, 0.25, 0.10], [0.06, 0.38, 0.20, 0.05], [0.60, 0.02, 0.16, -0.02]];      // foot x, crown y, half width, lean
function piecePillars(x, y, seed) {
    var foot = sstep(-1.00, -0.50, y), best = 0;
    for (var i = 0; i < PILLARS.length; i++) {
        var P = PILLARS[i], along = P[1] - y, mid = P[0] + P[3] * (y + 1) + 0.10 * (noise(y * 2.6 + i * 5.0, 2.0 + i) - 0.5) * 2;
        var wide = P[2] * (0.72 + 0.28 * sstep(0, 0.30, along) + 0.34 * sstep(0.5, 1.7, along)) * (0.86 + 0.30 * noise(y * 4.0 + i * 7.0, x > mid ? 3.0 : 8.0));
        if (along <= 0) { best = Math.max(best, 0.30 * Math.exp(along * 10.0) * gauss(x - mid, wide)); continue; }
        var top = along < wide ? Math.sqrt(Math.max(0, 1 - Math.pow(1 - along / wide, 2))) : 1, d = (x - mid) / (wide * top || 1e-6);
        if (Math.abs(d) < 1) {
            var body = 0.17 + 0.34 * sstep(0.35, 0.75, fbm(x * 4.0 + 3.0, y * 3.0 + 1.0)), rim = 0.95 * Math.exp(-(1 + d) * 1.9) + 0.80 * Math.exp(-along / 0.16);
            best = Math.max(best, Math.min(1, Math.max(body, rim)) * foot);
        } else if (d < 0) best = Math.max(best, 0.22 * Math.exp(-(-d - 1) * wide * 9.0) * foot);
    }
    return shown(best * (0.90 + 0.18 * seed));
}
// a dark sun: a small black disc, and its air drawn out in long wisps, longest along its waist
function pieceCorona(x, y, seed) {
    var r = Math.sqrt(x * x + y * y) / 0.50, th = Math.atan2(y, x);
    if (r < 1) return -1;
    var turn = th + 0.32 * Math.log(r), c = Math.cos(turn), s = Math.sin(turn);
    var wisp = Math.pow(noise(c * 5.5 + 3.0, s * 5.5 + 7.0), 1.5) * 1.35, waist = 0.42 + 0.58 * Math.pow(Math.abs(Math.cos(th - 0.35)), 1.6);
    var reach = 0.18 + 1.55 * wisp * waist;
    var v = 0.92 * Math.exp(-(r - 1) / 0.10) + 0.62 * Math.exp(-(r - 1) / reach) * (0.52 + 0.55 * wisp);
    return shown(v * (0.90 + 0.16 * seed) - 0.03);
}
// a small sun and four paths round it, in fine dots, each with its own body on it
var PATHS = [[0.40, 0.9, 0.050, 0.70], [0.74, 3.7, 0.075, 0.85], [1.14, 5.75, 0.100, 0.78], [1.58, 2.55, 0.120, 0.92]];     // half width, where the body is, its size, its light
function pieceOrbits(x, y) {
    var c = 0.9689, s = 0.2474, flat = 0.42, v = 1.3 * Math.exp(-(x * x + y * y) / 0.012), i;
    for (i = 0; i < PATHS.length; i++) {
        var P = PATHS[i], bu = P[0] * Math.cos(P[1]), bw = P[0] * flat * Math.sin(P[1]), dx = x - (bu * c - bw * s), dy = y - (bu * s + bw * c);
        var d = Math.sqrt(dx * dx + dy * dy) / P[2];
        if (d < 1) return Math.max(0.30, Math.min(1, P[3] * (0.85 - 0.45 * (dx - dy) / P[2])));
        if (d < 1.7) continue;
        var e = ellipseGap(x, y, P[0], P[0] * flat, c, s);
        if (e.gap < 0.047 && fract(e.th * (3.2 + 5.4 * P[0]) / Math.PI) < 0.60) v = Math.max(v, i < 2 ? 0.30 : 0.20);
    }
    return shown(v);
}
// curtains of light: three bands that wave across, bright along the foot and thinning upwards
function pieceAurora(x, y, seed) {
    var best = 0;
    for (var k = 0; k < 2; k++) {
        var foot = -0.74 + 0.78 * k + 0.24 * Math.sin(x * (1.9 - 0.3 * k) + 0.6 + 2.4 * k), up = y - foot, middle = 0.10 - 0.35 * k;
        var ends = Math.exp(-Math.pow((x - middle) / (1.45 - 0.35 * k), 4)), ray = 0.5 + 0.5 * Math.cos(x * 11.0 + 2.6 * Math.sin(x * 2.3 + k));
        var tall = (0.16 + 0.34 * ray) * (1 - 0.25 * k), v = up < 0 ? Math.exp(up / 0.040) : 0.30 * Math.exp(-up / tall) * (0.5 + 0.8 * ray) + 0.85 * Math.exp(-up / 0.085);
        best = Math.max(best, v * ends * (0.96 - 0.22 * k));
    }
    return shown(best * (0.88 + 0.18 * seed));
}

function pieceStars() { return 0; }                           // the sky alone: only the stars of grid()

// A constellation of our own, as on a star map: the Nyxus swirl. Two arms wind out of one middle, half a turn apart, each
// drawn as a line of fine dots that brightens towards the middle; nine stars stand on the first and four on the second.
// `flat` leans it: 1 lies low and wide, 2.4 is seen from straight above. Its outermost star stands at one radius.
var ARM_IN = 0.10, ARM_OUT = 0.98, ARM_TURN = 8.4;            // where an arm begins and ends, and how far it winds (radians)
function armAt(t, half) {                                     // t: 0 the middle .. 1 the end of the arm
    var th = 0.55 + ARM_TURN * Math.pow(t, 0.80) + (half ? Math.PI : 0), rad = ARM_IN + (ARM_OUT - ARM_IN) * t * (half ? 0.94 : 1);
    var x = rad * Math.cos(th), y = rad * Math.sin(th) * 0.42;
    return [x * 0.9801 + y * 0.1987, -x * 0.1987 + y * 0.9801];
}
// how far along its arm a star stands, and what it is: 3 the brightest (a pale #), 2 a pale *, 1 a copper +, 0 a dimmer +
var ARM_STARS = [[[0.00, 3], [0.14, 1], [0.27, 2], [0.40, 1], [0.52, 3], [0.64, 1], [0.76, 2], [0.88, 1], [1.00, 3]], [[0.22, 1], [0.46, 2], [0.70, 1], [0.94, 2]]];
function stampConstellation(pic, o) {
    var flat = o.flat || 1, dot = 0;
    if (!(o.r > 0 && o.r < 4000 && flat < 100)) return;       // no place to draw it in yet (a window that is not laid out)
    function cell(p) {
        var col = Math.floor((o.cx + p[0] * o.r) / o.cw), row = Math.floor((o.cy - p[1] * o.r * flat) / o.ch);
        return col < 0 || row < 0 || col >= pic.cols || row >= pic.rows ? -1 : row * pic.cols + col;
    }
    for (var half = 0; half < 2; half++) {
        var last = -1;
        for (var k = 0; k <= 400; k++) {
            var t = k / 400, i = cell(armAt(t, half));
            if (i < 0 || i === last) continue;
            last = i; dot++;
            if (half && dot % 2) continue;                    // the second arm is the thinner one
            var lvl = t < 0.35 ? 3 : t < 0.72 ? 2 : 1;
            pic.g[i] = half ? Math.max(1, lvl - 1) : lvl;
            pic.c[i] = half ? 3 : t < 0.35 ? 6 : t < 0.72 ? 5 : 4;
        }
    }
    for (half = 1; half >= 0; half--) {
        for (var n = 0; n < ARM_STARS[half].length; n++) {
            i = cell(armAt(ARM_STARS[half][n][0], half));
            if (i < 0) continue;
            var b = ARM_STARS[half][n][1];
            pic.g[i] = b === 3 ? 9 : b === 2 ? 6 : 5;
            pic.c[i] = b >= 2 ? 10 : (b === 1 ? 8 : 6);
        }
    }
}

var FN = { "moon": pieceMoon, "half": pieceHalf, "crescent": pieceCrescent, "planet": piecePlanet, "giant": pieceGiant,
           "eclipse": pieceEclipse, "blackhole": pieceBlackhole, "galaxy": pieceGalaxy, "comet": pieceComet,
           "meteors": pieceMeteors, "constellation": pieceStars, "stars": pieceStars,
           "nebula": pieceNebula, "binary": pieceBinary, "pulsar": piecePulsar, "supernova": pieceSupernova, "cluster": pieceCluster,
           "asteroids": pieceAsteroids, "horizon": pieceHorizon, "ringmoon": pieceRingmoon, "twins": pieceTwins, "spiral": pieceSpiral,
           "wormhole": pieceWormhole, "quasar": pieceQuasar, "pillars": piecePillars, "corona": pieceCorona, "orbits": pieceOrbits, "aurora": pieceAurora };

// How a piece stands in an upper right corner (T-0319): the size of the moon in Files, whole, on a ground FIT_W x FIT_H.
//   x   the middle of the piece from the ground's RIGHT edge, y from its top, r its radius: all in pixels
// One table for every place: a window, a room or a page names its piece and this says where it goes.
var FIT_W = 420, FIT_H = 190;                                // (a picture this large and no larger: it is a corner, not a poster)
var FIT = {
    "moon": [-128, 95, 78], "half": [-128, 95, 78], "crescent": [-112, 95, 84], "planet": [-142, 95, 60], "giant": [-128, 95, 80], "eclipse": [-134, 95, 50],
    "blackhole": [-176, 97, 48], "galaxy": [-140, 92, 118], "comet": [-216, 128, 78], "meteors": [-196, 96, 74], "constellation": [-140, 95, 116], "stars": [0, 0, 1],
    "nebula": [-150, 95, 80], "binary": [-138, 98, 96], "pulsar": [-134, 95, 84], "supernova": [-124, 95, 88], "cluster": [-164, 95, 112], "asteroids": [-176, 86, 98],
    "horizon": [-142, 106, 92], "ringmoon": [-134, 95, 100], "twins": [-142, 95, 86], "spiral": [-134, 95, 100], "wormhole": [-138, 95, 92], "quasar": [-160, 95, 98],
    "pillars": [-124, 98, 92], "corona": [-138, 95, 86], "orbits": [-168, 95, 100], "aurora": [-160, 98, 100]
};
function fit(piece) { var f = FIT[piece] || FIT["stars"]; return { x: f[0], y: f[1], r: f[2], flat: piece === "constellation" ? 1.6 : 1 }; }

function grid(o) {
    var fn = FN[o.piece] || pieceStars, cols = Math.max(0, Math.floor(o.cols)), rows = Math.max(0, Math.floor(o.rows));
    var g = new Array(cols * rows), c = new Array(cols * rows), salt = o.seed || 0;
    var gate = o.gate !== undefined && o.gate > 0 ? o.gate : o.piece === "stars" ? 0.955 : (o.stars === undefined ? (o.piece === "constellation" ? 0.990 : 0.975) : o.stars);
    for (var row = 0; row < rows; row++) {
        for (var col = 0; col < cols; col++) {
            var x = ((col + 0.5) * o.cw - o.cx) / o.r, seed = hash(col + salt, row + 2 * salt), v = 0, solid = false;
            for (var k = 0; k < 3; k++) {                     // three heights of the cell, so a thin ring keeps in one piece
                var s = fn(x, -((row + (k + 0.5) / 3) * o.ch - o.cy) / o.r, seed);
                if (s < 0) solid = true; else if (s > v) v = s;
            }
            var i = row * cols + col, lvl = Math.min(10, Math.floor(v * 10.999));
            if (lvl > 0) { g[i] = lvl; c[i] = lvl; continue; }
            g[i] = 0; c[i] = 0;
            if (solid) continue;
            var st = hash(col * 1.7 + salt, row * 2.3 + 9 * salt);
            if (st > gate) {
                var big = fract(st * 173.3);
                g[i] = big > 0.90 ? 6 : (big > 0.68 ? 5 : 1);            // * + .
                c[i] = big > 0.68 ? 12 : 11;
            }
        }
    }
    var pic = { cols: cols, rows: rows, cw: o.cw, ch: o.ch, g: g, c: c };
    if (o.piece === "constellation") stampConstellation(pic, o);
    return pic;
}

function blank(pic, rects, pad) {
    var m = pad || 0;
    for (var n = 0; n < rects.length; n++) {
        var q = rects[n];
        if (!q || q.w <= 0 || q.h <= 0) continue;
        var c0 = Math.max(0, Math.floor((q.x - m) / pic.cw)), c1 = Math.min(pic.cols - 1, Math.ceil((q.x + q.w + m) / pic.cw) - 1);
        var r0 = Math.max(0, Math.floor((q.y - m) / pic.ch)), r1 = Math.min(pic.rows - 1, Math.ceil((q.y + q.h + m) / pic.ch) - 1);
        for (var row = r0; row <= r1; row++)
            for (var col = c0; col <= c1; col++) pic.g[row * pic.cols + col] = 0;
    }
    return pic;
}

function inked(pic) { var n = 0; for (var i = 0; i < pic.g.length; i++) if (pic.g[i] > 0) n++; return n; }
// how many characters stand under the rectangle `q` (for tests: under something in front there must be none)
function inkedIn(pic, q) {
    var n = 0;
    var c0 = Math.max(0, Math.floor(q.x / pic.cw)), c1 = Math.min(pic.cols - 1, Math.ceil((q.x + q.w) / pic.cw) - 1);
    var r0 = Math.max(0, Math.floor(q.y / pic.ch)), r1 = Math.min(pic.rows - 1, Math.ceil((q.y + q.h) / pic.ch) - 1);
    for (var row = r0; row <= r1; row++)
        for (var col = c0; col <= c1; col++) if (pic.g[row * pic.cols + col] > 0) n++;
    return n;
}

// One colour at a time, and the dots that lie side by side in a row as one stroke.
function paint(g, pic, colours, u) {
    var ox = (pic.cw - 5 * u) / 2, oy = (pic.ch - 7 * u) / 2;
    for (var k = 1; k < colours.length; k++) {
        var any = false;
        for (var i = 0; i < pic.g.length; i++) {
            if (pic.g[i] <= 0 || pic.c[i] !== k) continue;
            if (!any) { g.fillStyle = colours[k]; any = true; }
            var d = DOTS[pic.g[i]], x0 = (i % pic.cols) * pic.cw + ox, y0 = Math.floor(i / pic.cols) * pic.ch + oy;
            for (var r = 0; r < 7; r++) {
                var bits = d[r];
                if (!bits) continue;
                for (var b = 0; b < 5; b++) {
                    if (!(bits & (16 >> b))) continue;
                    var e = b;
                    while (e + 1 < 5 && (bits & (16 >> (e + 1)))) e++;
                    g.fillRect(x0 + b * u, y0 + r * u, (e - b + 1) * u, u);
                    b = e;
                }
            }
        }
    }
}
