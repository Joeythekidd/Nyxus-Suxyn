.pragma library
// MenuModel.js — the context menu's entry model, as pure functions (redesign build phase, 2026-11-28).
//
// Shared by Menu.qml (refuses to open a menu with nothing in it) and MenuCard.qml (draws what is
// left). One implementation of "what is shown", so the singleton and the card can never disagree.
//
// THE ENTRY MODEL (unchanged for every existing caller; new keys are optional):
//   { label: "Copy", action: function () { … } }        // or cmd: ["prog", "arg"] / "string"
//   { separator: true }
//   { label: "Mute", check: true, … }                     // a tick in the leading slot
//   { label: "Delete", danger: true, … }                  // drawn in the danger colour
//   { label: "Paste", enabled: false }                    // NOT SHOWN (LAYOUT_GRAMMAR 9c)
//   { label: "Sort icons", items: [ …entries… ] }         // submenu; `submenu: […]` is accepted too
//   { label: "Close", trail: { glyph: "✕", tip: "…", action: … } }   // per-row second action
//   NEW { icon: "document-open-symbolic" }   a 16 px ring-less glyph (drawn small tier or NyxIcon name)
//   NEW { hint: "Ctrl+C" }                   a muted trailing hint
//   { separator: true, label: "Open with" }  T-0218: a separator may name the group under it; it is still a separator
//                                            (no row, never the keyboard's), and it may stand first
//
// GRAMMAR 9c, "no disabled rows": an action that is not available is not shown. So tidy() drops
// every `enabled: false` row, drops a submenu row whose own rows all went, and then repairs the
// separators: never first (unless it names its group), never last, never two in a row (the later one stands: the
// group the earlier one opened has nothing in it).

function isSep(e) {
    return !!e && e.separator === true;
}
// a separator that names the group under it
function isGroup(e) {
    return isSep(e) && labelOf(e).length > 0;
}

// The submenu rows of an entry, or null. `items` is the documented key (Menu.qml header);
// `submenu` is accepted as a synonym.
function kids(e) {
    if (!e || isSep(e))
        return null;
    var k = e.items !== undefined ? e.items : e.submenu;
    return (k && k.length !== undefined) ? k : null;
}

function hasKids(e) {
    var k = kids(e);
    return !!k && k.length > 0;
}

function labelOf(e) {
    return (e && e.label !== undefined && e.label !== null) ? String(e.label) : "";
}

// What is shown, in order. Returns a NEW array; entries are passed through untouched except a
// submenu row, which is shallow-copied so its `items` can carry the tidied children.
function tidy(list) {
    var out = [];
    if (!list || list.length === undefined)
        return out;
    for (var i = 0; i < list.length; i++) {
        var e = list[i];
        if (!e)
            continue;
        if (isSep(e)) {
            if (out.length > 0 && isSep(out[out.length - 1]))
                out[out.length - 1] = e;    // the group before it is empty
            else if (out.length > 0 || isGroup(e))
                out.push(e);
            if (out.length === 1 && isSep(out[0]) && !isGroup(out[0]))
                out.pop();
            continue;
        }
        if (e.enabled === false)
            continue;                       // cannot act -> not shown
        if (labelOf(e).length === 0)
            continue;                       // nothing to read -> not a row
        var k = kids(e);
        if (k) {
            var t = tidy(k);
            if (t.length === 0)
                continue;                   // a submenu with nothing in it cannot act either
            var c = {};
            for (var key in e)
                c[key] = e[key];
            c.items = t;
            c.submenu = undefined;
            out.push(c);
            continue;
        }
        out.push(e);
    }
    while (out.length > 0 && isSep(out[out.length - 1]))
        out.pop();
    return out;
}

// Number of rows a caller's list will actually show (separators excluded).
function actionable(list) {
    var t = tidy(list), n = 0;
    for (var i = 0; i < t.length; i++)
        if (!isSep(t[i]))
            n++;
    return n;
}

// Type-to-find. Index of the next row (after `from`, wrapping) whose label starts with `prefix`,
// ignoring case and any leading non-letter/digit. -1 when none.
function findPrefix(rows, prefix, from) {
    var p = String(prefix || "").toLowerCase();
    if (!rows || p.length === 0)
        return -1;
    var n = rows.length;
    for (var s = 1; s <= n; s++) {
        var i = ((from + s) % n + n) % n;
        var e = rows[i];
        if (isSep(e))
            continue;
        var l = labelOf(e).toLowerCase().replace(/^[^0-9a-zÀ-￿]+/, "");
        if (l.indexOf(p) === 0)
            return i;
    }
    return -1;
}

// Destructive rows confirm from a STRUCTURED flag on the entry, never from the words of the label
// (a word list missed "Uninstall", "Format", "Reset", "Sign out", and broke under any translation).
//   danger: true       the row destroys: drawn in the danger colour AND asks first (first press
//                      arms, a second, separate press inside confirmMs() acts). ANY truthy value
//                      counts ("true", 1, …): a mistyped flag errs towards asking, never towards
//                      one press. tools/gate-menu-confirm.sh fails the build on a non-boolean.
//   confirm: true      asks first even without danger (any truthy value counts the same way).
//   confirm: false     on a danger row, act on ONE press - honoured ONLY with a `why` from SKIP_WHY,
//                      and the gate also requires the row on its reviewed allowlist
//                      (tools/menu-confirm-allow.txt). Any other confirm:false (no why, an unknown
//                      why, the string "false") still asks.
// What is dangerous (the lead's definition for the owner, popups-safety 2026-11-28): an action that
// irreversibly loses user data, settings or session state, or changes power state. NOT dangerous:
// lock, sleep, close a window, move to Trash, remove from a sidebar/queue, hide.
var SKIP_WHY = {
    "recoverable": 1,      // nothing is lost: it goes to the Trash
    "reference": 1,        // removes a pointer (sidebar bookmark, queue entry), not the thing
    "closes-window": 1,    // closes a window; the app asks about its own unsaved work
    "asks-itself": 1       // the row only opens its own question (a sheet or a second menu)
};
function isDanger(e) {
    return !!e && !isSep(e) && !!e.danger;
}
function skipAllowed(e) {
    return !!e && e.confirm === false && typeof e.why === "string"
        && Object.prototype.hasOwnProperty.call(SKIP_WHY, e.why) && SKIP_WHY[e.why] === 1;
}
function needsConfirm(e) {
    if (!e || isSep(e))
        return false;
    if (isDanger(e))
        return !skipAllowed(e);
    return e.confirm !== false && !!e.confirm;
}

// ── THE TWO-PRESS CONFIRM, one rule for every surface that asks before it destroys ──────────
// (popups-safety 2026-11-28; MenuCard rows, PowerMenu tiles and the app keys that reach the same
// actions all call this, so no surface can drift from it.)
//   * the first press ARMS the thing. `key` names it by IDENTITY (a row of one open menu, a power
//     action's id, an entry id), never by a position that can shift under the pointer;
//   * a press on the SAME key acts only when at least `dbl` ms (the platform double-click interval,
//     floor 400) have passed since the PREVIOUS press on it. A quicker press is refused and restarts
//     that wait, so one double-click, a triple-click or any burst of presses never acts;
//   * a press on a different key arms that one instead;
//   * auto-repeated key events never get here: every caller drops event.isAutoRepeat first;
//   * the caller disarms after confirmMs() and whenever the selection or the pointer moves away.
// Returns { verdict: "arm" | "wait" | "act", key: <armed key after the press>, at: <its time> }.
function confirmStep(armedKey, lastAt, key, now, dbl) {
    var k = String(key);
    if (armedKey !== k)
        return { verdict: "arm", key: k, at: now };
    if (!(now - lastAt >= dbl))             // also refuses when a time is missing (NaN)
        return { verdict: "wait", key: k, at: now };
    return { verdict: "act", key: "", at: 0 };
}
// How long an armed thing waits for its second press.
function confirmMs() {
    return 4000;
}
// The double-click interval to refuse confirming presses inside: the platform's (Qt.styleHints),
// never below 400 ms, so a system set to a very short interval cannot let a fast double-click act.
function dblMs(hints) {
    var v = hints ? Number(hints.mouseDoubleClickInterval) : 0;
    return (v > 400) ? v : 400;
}
