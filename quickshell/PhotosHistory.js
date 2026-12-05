.pragma library
// Pure logic of the Photos editor history and albums (no QML objects), so it can be tested with node.
// A history is { undo: [sig], redo: [sig], settled: sig }; a sig is a string (the whole edit session).

function fresh(sig) { return { undo: [], redo: [], settled: sig || "" }; }

// the session settled at `sig`: one new undo step (a no-op when nothing changed)
function commit(h, sig, limit) {
    if (sig === h.settled) return h;
    var u = h.undo.slice();
    u.push(h.settled);
    if (u.length > (limit || 100)) u.shift();
    return { undo: u, redo: [], settled: sig };
}

// returns { h: history, apply: sig to show | null }; `sig` is the current session (committed first)
function undo(h, sig) {
    h = commit(h, sig);
    if (!h.undo.length) return { h: h, apply: null };
    var u = h.undo.slice(), prev = u.pop(), r = h.redo.slice();
    r.push(h.settled);
    return { h: { undo: u, redo: r, settled: prev }, apply: prev };
}
function redo(h, sig) {
    h = commit(h, sig);
    if (!h.redo.length) return { h: h, apply: null };
    var r = h.redo.slice(), next = r.pop(), u = h.undo.slice();
    u.push(h.settled);
    return { h: { undo: u, redo: r, settled: next }, apply: next };
}
function canUndo(h, sig) { return h.undo.length > 0 || sig !== h.settled; }
function canRedo(h) { return h.redo.length > 0; }

// a free album name: "Trip" -> "Trip 2" -> "Trip 3" (case-insensitive, as the backend's NOCASE listing)
function uniqueAlbumName(base, existing) {
    var name = String(base || "").trim() || "Untitled album", k = 2, seen = {};
    for (var i = 0; i < existing.length; i++) seen[String(existing[i]).toLowerCase()] = 1;
    var root = name;
    while (seen[name.toLowerCase()]) { name = root + " " + k; k++; }
    return name;
}

// an album's picture list with the chosen cover first (and only if it is in the album)
function coverFirst(paths, cover) {
    if (!cover || paths.indexOf(cover) < 0) return paths.slice();
    return [cover].concat(paths.filter(function (p) { return p !== cover; }));
}

// a person may be merged into another unless that is themselves or someone already merged into them
function canMerge(pid, target, mergedInto) {
    if (pid === target) return false;
    var t = target, guard = 0;
    while (mergedInto[t] !== undefined && guard++ < 100) { t = mergedInto[t]; if (t === pid) return false; }
    return true;
}
