.pragma library
// TaskViewModel — which desktops Task View shows (Q-037, taskview). Windows' Task View lists the desktops
// that exist plus a "+ New desktop" tile; this does the same on Hyprland's numbered workspaces 1..cap.
//   shown     the desktops that have windows, the one you are on, and desktop 1 (so a fresh session has a home)
//   new       one more, the lowest number not in use, so "+" always leads somewhere
// Removing a desktop moves its windows to a neighbour (the one before it, else the one after it), as Windows does.
// Pure functions; tests/test_taskview_model.js.

// workspaces: [{ id, windows }] straight from `hyprctl workspaces -j` (any ids; only 1..cap are desktops)
function desktopList(workspaces, activeId, cap) {
    cap = cap || 10;
    var count = {}, i;
    for (i = 0; i < workspaces.length; i++) {
        var w = workspaces[i], id = w ? w.id : 0;
        if (typeof id !== "number" || id < 1 || id > cap) continue;
        count[id] = (count[id] || 0) + (w.windows || 0);
        if (count[id] === 0) count[id] = 0;
    }
    var keep = {};
    for (var k in count) if (count[k] > 0) keep[k] = true;
    if (activeId >= 1 && activeId <= cap) keep[activeId] = true;
    keep[1] = true;
    var out = [];
    for (i = 1; i <= cap; i++)
        if (keep[i]) out.push({ id: i, windows: count[i] || 0, name: String(i), isNew: false });
    for (i = 1; i <= cap; i++)
        if (!keep[i]) { out.push({ id: i, windows: 0, name: "+", isNew: true }); break; }
    return out;
}

// The desktop that takes the windows of `id` when it is removed; 0 when `id` is the only desktop.
function removeTarget(desktops, id) {
    var ids = [];
    for (var i = 0; i < desktops.length; i++) if (!desktops[i].isNew) ids.push(desktops[i].id);
    var at = ids.indexOf(id);
    if (at < 0 || ids.length < 2) return 0;
    return at > 0 ? ids[at - 1] : ids[at + 1];
}

// "3 windows", "1 window", "empty"
function countWord(n) { return n === 0 ? "empty" : (n + (n === 1 ? " window" : " windows")); }
