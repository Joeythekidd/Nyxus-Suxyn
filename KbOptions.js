.pragma library
// Q-023: merge the layout-switch shortcut into the compositor's EXISTING kb_options. Every option that
// is not a `grp:*` toggle (caps:escape, compose:ralt, ...) is kept exactly as it is; only the grp:
// toggle is added, replaced or removed. "" / unknown toggle = no grp: option.
var TOGGLES = ["alt_shift_toggle", "ctrl_shift_toggle", "caps_toggle", "ralt_toggle", "alt_space_toggle"];
function keepOthers(current) {
    var s = String(current === undefined || current === null ? "" : current).trim();
    if (s === "[[EMPTY]]") s = "";
    return s.split(",").map(function (x) { return x.trim(); })
            .filter(function (x) { return x !== "" && x.indexOf("grp:") !== 0; });
}
function merge(current, toggle) {
    var parts = keepOthers(current);
    if (TOGGLES.indexOf(toggle) !== -1) parts.push("grp:" + toggle);
    return parts.join(",");
}
