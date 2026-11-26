.pragma library
// WidgetPlace.js — collision-safe placement for the free (user-placed) widget
// chips. Pure function, no QML state, so it can be unit-tested under node.
//
// WHY: settings.json keeps a saved x/y per chip. When the widget style or a
// card's size changes (classic 300 wide -> instrument 336 wide and taller) the
// saved rects can overlap each other. This resolves it deterministically and
// minimally: a chip that does not collide is NEVER touched; a chip that does is
// moved to the nearest free slot in its own column (push down below the
// blocker, else up, else sideways), and a column that is too close to its right
// neighbour slides left as ONE group so the column edge stays flush.
//
// items: [{slug, x, y, w, h, fixed?}]  (already clamped on-screen by the caller;
//         fixed = an auto-column chip: an immovable obstacle, never moved)
// opts : {W, bottom, minX, minY, gutter}
// returns {slug: {x, y, moved}}
function overlaps(a, b) {
    return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
}
function cmp(a, b) {
    return (a.y - b.y) || (a.x - b.x) || (a.slug < b.slug ? -1 : a.slug > b.slug ? 1 : 0);
}
function resolve(items, opts) {
    var g = opts.gutter, out = {}, i, j;
    var cur = items.map(function (it) {
        return { slug: it.slug, x: it.x, y: it.y, w: it.w, h: it.h, ox: it.x, oy: it.y, fixed: it.fixed === true };
    });
    // ---- A. columns: cluster by x, slide a colliding cluster left as a group
    var byX = cur.slice().sort(function (a, b) { return (a.x - b.x) || cmp(a, b); });
    var clusters = [];
    byX.forEach(function (c) {
        var last = clusters[clusters.length - 1];
        if (last && Math.abs(c.x - last.x0) <= 48) last.m.push(c);
        else clusters.push({ x0: c.x, m: [c] });
    });
    for (i = clusters.length - 2; i >= 0; i--) {
        var L = clusters[i], R = clusters[i + 1], hit = false;
        for (j = 0; j < L.m.length && !hit; j++)
            for (var k = 0; k < R.m.length; k++)
                if (overlaps(L.m[j], R.m[k])) { hit = true; break; }
        if (!hit) continue;
        var limit = Math.min.apply(null, R.m.map(function (c) { return c.x; })) - g;
        var reach = Math.max.apply(null, L.m.map(function (c) { return c.x + c.w; }));
        var shift = reach - limit;
        if (shift <= 0) continue;
        var okFit = L.m.every(function (c) { return !c.fixed && c.x - shift >= opts.minX; });
        if (!okFit) continue;
        L.m.forEach(function (c) { c.x -= shift; });
    }
    // ---- B. vertical: process top-down, push colliding chips to the nearest slot
    var placed = cur.filter(function (c) { return c.fixed; });
    cur.filter(function (c) { return !c.fixed; }).sort(cmp).forEach(function (c) {
        var base = c.y, n;
        function blocker(y) {
            var t = { x: c.x, y: y, w: c.w, h: c.h };
            for (var p = 0; p < placed.length; p++) if (overlaps(t, placed[p])) return placed[p];
            return null;
        }
        var y = c.y, b;
        for (n = 0; n < 40 && (b = blocker(y)); n++) y = b.y + b.h + g;
        if (y + c.h > opts.bottom) {                       // ran off the bottom: try upward
            var yu = Math.min(c.y, opts.bottom - c.h), found = false;
            for (n = 0; n < 40 && yu >= opts.minY; n++) {
                b = blocker(yu);
                if (!b) { found = true; break; }
                yu = b.y - c.h - g;
            }
            if (found) y = yu;
            else {                                         // sideways: nearest free x
                var best = null, bd = 1e9;
                for (var x = opts.W - c.w; x >= opts.minX; x -= 24) {
                    var t = { x: x, y: base, w: c.w, h: c.h }, free = true;
                    for (var p = 0; p < placed.length; p++) if (overlaps(t, placed[p])) { free = false; break; }
                    if (free && Math.abs(x - c.x) < bd) { bd = Math.abs(x - c.x); best = x; }
                }
                if (best !== null) { c.x = best; y = base; }
                else y = Math.max(opts.minY, Math.min(base, opts.bottom - c.h));  // honest overflow
            }
        }
        c.y = y;
        placed.push(c);
    });
    cur.forEach(function (c) { out[c.slug] = { x: c.x, y: c.y, moved: c.x !== c.ox || c.y !== c.oy }; });
    return out;
}
