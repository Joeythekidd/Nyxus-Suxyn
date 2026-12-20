// MediaLib.js — pure helpers for the Media app (app/media 2026-11-30).
// No QML types, no state: formatting, sorting, search and the smart-playlist
// rule preview (the same rules media-io.py evaluates, so the editor's live
// count matches what the saved playlist will hold).
.pragma library

function fmtTime(sec) {
    var s = Math.max(0, Math.floor(Number(sec) || 0));
    var h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60;
    if (h > 0)
        return h + ":" + (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r;
    return m + ":" + (r < 10 ? "0" : "") + r;
}

// "3 h 12 min", "47 min", "52 s"
function fmtLong(sec) {
    var s = Math.max(0, Math.round(Number(sec) || 0));
    if (s < 60) return s + " s";
    var m = Math.round(s / 60);
    if (m < 60) return m + " min";
    var h = Math.floor(m / 60), r = m % 60;
    if (h < 24) return r ? (h + " h " + r + " min") : (h + " h");
    var d = Math.floor(h / 24), hh = h % 24;
    return hh ? (d + " d " + hh + " h") : (d + " d");
}

function ago(ts, now) {
    if (!ts) return "";
    var d = Math.max(0, (now || Math.floor(Date.now() / 1000)) - ts);
    if (d < 60) return "just now";
    if (d < 3600) return Math.floor(d / 60) + " min ago";
    if (d < 86400) return Math.floor(d / 3600) + " h ago";
    var days = Math.floor(d / 86400);
    if (days === 1) return "yesterday";
    if (days < 7) return days + " days ago";
    if (days < 60) return Math.floor(days / 7) + " wk ago";
    if (days < 730) return Math.floor(days / 30) + " mo ago";
    return Math.floor(days / 365) + " yr ago";
}

function dateStr(ts) {
    if (!ts) return "";
    var d = new Date(ts * 1000);
    var mo = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][d.getMonth()];
    return d.getDate() + " " + mo + " " + d.getFullYear();
}

function bytes(n) {
    n = Number(n) || 0;
    if (n < 1024) return n + " B";
    var u = ["KB", "MB", "GB", "TB"], i = -1;
    do { n /= 1024; i++; } while (n >= 1024 && i < u.length - 1);
    return (n >= 100 ? Math.round(n) : n.toFixed(1)) + " " + u[i];
}

function fold(s) {
    return String(s || "").toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "");
}

// Sort keys a column header can ask for. Ties fall back to album order, then
// title, so a sort by artist still reads album by album, track by track.
function cmp(a, b, key) {
    function txt(x) { return fold(x); }
    var r = 0;
    switch (key) {
    case "title": r = txt(a.title).localeCompare(txt(b.title)); break;
    case "artist": r = txt(a.artist).localeCompare(txt(b.artist)); break;
    case "album": r = txt(a.album).localeCompare(txt(b.album)); break;
    case "genre": r = txt(a.genre).localeCompare(txt(b.genre)); break;
    case "year": r = (a.year || 0) - (b.year || 0); break;
    case "plays": r = (a.plays || 0) - (b.plays || 0); break;
    case "rating": r = (a.rating || 0) - (b.rating || 0); break;
    case "added": r = (a.added || 0) - (b.added || 0); break;
    case "last": r = (a.last || 0) - (b.last || 0); break;
    case "duration": r = (a.duration || 0) - (b.duration || 0); break;
    case "loved": r = (a.loved ? 1 : 0) - (b.loved ? 1 : 0); break;
    case "format": r = txt(a.format).localeCompare(txt(b.format)); break;
    case "track": r = ((a.disc || 1) * 1000 + (a.track || 999)) - ((b.disc || 1) * 1000 + (b.track || 999)); break;
    }
    if (r !== 0) return r;
    if (key !== "title") {
        r = txt(a.album).localeCompare(txt(b.album));
        if (r !== 0) return r;
        r = ((a.disc || 1) * 1000 + (a.track || 999)) - ((b.disc || 1) * 1000 + (b.track || 999));
        if (r !== 0) return r;
    }
    return txt(a.title).localeCompare(txt(b.title));
}

function sorted(rows, key, desc) {
    if (!key || key === "none") return rows;
    var out = rows.slice();
    out.sort(function (a, b) { var r = cmp(a, b, key); return desc ? -r : r; });
    return out;
}

// Every word must hit one of the fields: "harbor rain" finds "Slow Rain on
// Glass" by Neon Harbor.
function matches(t, q) {
    var words = fold(q).split(/\s+/).filter(function (w) { return w.length; });
    if (!words.length) return true;
    var hay = fold([t.title, t.artist, t.album, t.albumArtist, t.genre, t.year || ""].join(" "));
    for (var i = 0; i < words.length; i++)
        if (hay.indexOf(words[i]) < 0) return false;
    return true;
}

function matchText(s, q) {
    var words = fold(q).split(/\s+/).filter(function (w) { return w.length; });
    var hay = fold(s);
    for (var i = 0; i < words.length; i++)
        if (hay.indexOf(words[i]) < 0) return false;
    return words.length > 0;
}

// ── smart playlists (mirror of media-io.py _smart_match / _smart_eval) ──────
var FIELDS = [
    { value: "genre", label: "Genre", kind: "text" },
    { value: "artist", label: "Artist", kind: "text" },
    { value: "album", label: "Album", kind: "text" },
    { value: "title", label: "Title", kind: "text" },
    { value: "year", label: "Year", kind: "num" },
    { value: "plays", label: "Plays", kind: "num" },
    { value: "rating", label: "Rating", kind: "num" },
    { value: "duration", label: "Length (s)", kind: "num" },
    { value: "loved", label: "Loved", kind: "bool" },
    { value: "added", label: "Added", kind: "date" },
    { value: "last", label: "Last played", kind: "date" },
    { value: "skips", label: "Skips", kind: "num" },
    { value: "format", label: "Format", kind: "text" },
    { value: "kept", label: "Kept", kind: "bool" }
];
var OPS = {
    text: [{ value: "contains", label: "contains" }, { value: "is", label: "is" },
           { value: "isnot", label: "is not" }, { value: "notcontains", label: "does not contain" },
           { value: "starts", label: "starts with" }],
    num: [{ value: "gt", label: "is more than" }, { value: "lt", label: "is less than" },
          { value: "is", label: "is" }, { value: "gte", label: "is at least" }, { value: "lte", label: "is at most" }],
    bool: [{ value: "is", label: "is" }, { value: "isnot", label: "is not" }],
    date: [{ value: "within", label: "in the last (days)" }, { value: "notwithin", label: "not in the last (days)" }]
};

function fieldKind(f) {
    for (var i = 0; i < FIELDS.length; i++) if (FIELDS[i].value === f) return FIELDS[i].kind;
    return "text";
}

function ruleMatch(t, r, now) {
    var f = r.field, op = r.op, v = r.value, x = t[f];
    var k = fieldKind(f);
    if (k === "date") {
        var days = Math.max(0, parseFloat(v) || 0);
        var inside = !!x && (now - (x || 0)) <= days * 86400;
        return op === "within" ? inside : (op === "notwithin" ? !inside : false);
    }
    if (k === "bool") {
        var want = ["0", "false", "no", ""].indexOf(String(v).toLowerCase()) < 0;
        return op === "isnot" ? (!!x !== want) : (!!x === want);
    }
    if (k === "num") {
        var xv = Number(x || 0), vv = Number(v) || 0;
        return ({ gt: xv > vv, lt: xv < vv, is: xv === vv, isnot: xv !== vv, gte: xv >= vv, lte: xv <= vv })[op] === true;
    }
    var xs = fold(x), vs = fold(v);
    return ({ is: xs === vs, isnot: xs !== vs, contains: xs.indexOf(vs) >= 0,
              notcontains: xs.indexOf(vs) < 0, starts: xs.indexOf(vs) === 0 })[op] === true;
}

function smartCount(tracks, rule) {
    var now = Math.floor(Date.now() / 1000);
    var rules = (rule.rules || []).filter(function (r) { return r && r.field; });
    var n = 0;
    for (var i = 0; i < tracks.length; i++) {
        var t = tracks[i], ok = true;
        if (rules.length) {
            if (rule.match === "any") {
                ok = false;
                for (var j = 0; j < rules.length; j++) if (ruleMatch(t, rules[j], now)) { ok = true; break; }
            } else {
                for (var k = 0; k < rules.length; k++) if (!ruleMatch(t, rules[k], now)) { ok = false; break; }
            }
        }
        if (ok) n++;
    }
    var lim = Number(rule.limit) || 0;
    return lim > 0 ? Math.min(lim, n) : n;
}

function ruleText(r) {
    var f = "", o = "";
    for (var i = 0; i < FIELDS.length; i++) if (FIELDS[i].value === r.field) f = FIELDS[i].label;
    var ops = OPS[fieldKind(r.field)] || [];
    for (var j = 0; j < ops.length; j++) if (ops[j].value === r.op) o = ops[j].label;
    var v = fieldKind(r.field) === "bool" ? (["0", "false", "no", ""].indexOf(String(r.value).toLowerCase()) < 0 ? "yes" : "no") : r.value;
    return f + " " + o + " " + v;
}

function artUrl(p) {
    if (!p || !String(p).length) return "";
    p = String(p);
    if (p.indexOf("file:") === 0 || p.indexOf("http") === 0) return p;
    return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F");
}

// Art for a tile: a path, a list of paths (a mix's four covers), or a Qt
// sequence (a list that came through a ListView model is NOT a JS Array, so
// Array.isArray() says false and the list would be stringified). Always an Array.
function arts(x) {
    if (x === undefined || x === null) return [];
    if (typeof x === "string") return x.length ? [x] : [];
    var out = [];
    if (typeof x.length === "number")
        for (var i = 0; i < x.length; i++) if (x[i] && typeof x[i] === "string") out.push(x[i]);
    return out;
}
