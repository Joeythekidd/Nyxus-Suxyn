.pragma library
// A line made of parts, "8 cores · 16 threads" (T-0218): as many of them as fit into `room` pixels, the first ones first,
// so a line short of room ends with a whole word or figure and not in the middle of one. `fm` is a FontMetrics of the
// line's own font; its height is read so that a new text size is reckoned anew.
function parts(all, room, fm) {
    var p = String(all).split(" · "), out = p[0], i;
    for (i = 1; i < p.length && fm.height > 0 && fm.advanceWidth(out + " · " + p[i]) + 1 <= room; i++) out += " · " + p[i];
    return out;
}
// the same, and nothing when not even the first part fits: for a word that must not be cut
function whole(all, room, fm) {
    var out = parts(all, room, fm);
    return fm.advanceWidth(out) + 1 <= room ? out : "";
}
