.pragma library
// Q-023: merge the layout-switch shortcut into the compositor's EXISTING kb_options. Every option that
// is not a `grp:*` toggle (caps:escape, compose:ralt, ...) is kept exactly as it is; only the grp:
// toggle is added, replaced or removed. "" / unknown toggle = no grp: option.
var TOGGLES = ["alt_shift_toggle", "ctrl_shift_toggle", "caps_toggle", "ralt_toggle", "alt_space_toggle"];
function keepOthers(current) {
    var p = _parts(current);
    return p === null ? null : p.filter(function (x) { return x.indexOf("grp:") !== 0; });
}
// XKB option names are letters, digits, _ : + . - only. A live value with anything else (a ';' would
// end the hyprctl --batch command and start another) is never echoed back: the caller gets null and
// sends no kb_options at all.
var SAFE = /^[A-Za-z0-9_:+.-]+$/;
function _parts(current) {
    var s = String(current === undefined || current === null ? "" : current).trim();
    if (s === "[[EMPTY]]") s = "";
    var p = s.split(",").map(function (x) { return x.trim(); }).filter(function (x) { return x !== ""; });
    for (var i = 0; i < p.length; ++i)
        if (!SAFE.test(p[i])) return null;
    return p;
}
function isToggle(toggle) { return TOGGLES.indexOf(toggle) !== -1; }
// Reset: take out ONLY the grp: toggle this shell added; every other option (another grp: included) stays.
function without(current, toggle) {
    var p = _parts(current);
    if (p === null) return null;
    return p.filter(function (x) { return x !== "grp:" + toggle; }).join(",");
}
function merge(current, toggle) {
    var parts = keepOthers(current);
    if (parts === null) return null;
    if (TOGGLES.indexOf(toggle) !== -1) parts.push("grp:" + toggle);
    return parts.join(",");
}
