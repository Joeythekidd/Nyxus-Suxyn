.pragma library
// NotifyRules.js — per-app notification rules, as pure data (Q-038 / AUD-025). No QML, no I/O.
// The rule store is the existing `notify_apps` object: { "<app name>": { allow: bool, sound: bool } }.
// ABSENT MEANS ALLOWED. Only additive: nothing here renames or retypes a key.

function _obj(m) { return (m && typeof m === "object" && !Array.isArray(m)) ? m : {}; }

function allowed(map, app) {
    var r = _obj(map)[String(app || "")];
    return !(r && typeof r === "object" && r.allow === false);
}
function sound(map, app) {
    var r = _obj(map)[String(app || "")];
    return !(r && typeof r === "object" && r.sound === false);
}

// A copy of the map with one field of one app set. Never mutates the input.
function withRule(map, app, field, value) {
    var name = String(app || "").trim();
    var next = {};
    var src = _obj(map);
    for (var k in src) next[k] = src[k];
    if (name === "" || (field !== "allow" && field !== "sound")) return next;
    var rule = {};
    var cur = src[name];
    if (cur && typeof cur === "object") for (var f in cur) rule[f] = cur[f];
    rule[field] = !!value;
    next[name] = rule;
    return next;
}

// A copy of the map with the app's rule forgotten (back to the default: allowed, with sound).
function withoutRule(map, app) {
    var next = {};
    var src = _obj(map);
    var name = String(app || "");
    for (var k in src) if (k !== name) next[k] = src[k];
    return next;
}

// Every app to list: apps heard this session (first-seen order) then apps that only carry a rule,
// de-duplicated, case-sensitive like the notification's own appName, blanks dropped.
function apps(seen, map) {
    var out = [], mark = {};
    var s = Array.isArray(seen) ? seen : [];
    var i, n;
    for (i = 0; i < s.length; i++) {
        n = String(s[i] || "").trim();
        if (n !== "" && !mark[n]) { mark[n] = true; out.push(n); }
    }
    var m = _obj(map);
    for (var k in m) {
        n = String(k).trim();
        if (n !== "" && !mark[n]) { mark[n] = true; out.push(n); }
    }
    return out;
}

// Case-insensitive substring filter for the page's search field.
function filter(list, query) {
    var q = String(query || "").trim().toLowerCase();
    var l = Array.isArray(list) ? list : [];
    if (q === "") return l.slice();
    return l.filter(function (a) { return String(a).toLowerCase().indexOf(q) >= 0; });
}

// Counts for the card's summary line.
function summary(list, map) {
    var l = Array.isArray(list) ? list : [];
    var blocked = 0, quiet = 0;
    for (var i = 0; i < l.length; i++) {
        if (!allowed(map, l[i])) blocked++;
        else if (!sound(map, l[i])) quiet++;
    }
    return { total: l.length, blocked: blocked, quiet: quiet };
}

// Plain sentence for a row's caption.
function describe(map, app) {
    if (!allowed(map, app)) return "Blocked · no pop-ups or sound, still kept in the inbox";
    if (!sound(map, app)) return "Allowed · silent";
    return "Allowed · with sound";
}

// A name a person typed to pre-set an app: trimmed, 1..64 chars, no control characters.
function nameError(name) {
    var n = String(name || "").trim();
    if (n === "") return "Type the app's name, as it shows on its notifications.";
    if (n.length > 64) return "Keep it to 64 characters.";
    if (/[\u0000-\u001f\u007f]/.test(n)) return "Plain text only.";
    return "";
}

// Set allow for every listed app at once (Allow all / Block all).
function withAll(map, list, value) {
    var next = _obj(map), l = Array.isArray(list) ? list : [];
    for (var i = 0; i < l.length; i++) next = withRule(next, l[i], "allow", value);
    return next;
}
