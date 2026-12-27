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
    s = String(s || "").toLowerCase();
    return /[^\x00-\x7f]/.test(s) ? s.normalize("NFD").replace(/[̀-ͯ]/g, "") : s;      // plain letters have no accents to take off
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

// ── search ──
// It goes over the songs, albums, artists and lists in slices of a few ms (MediaFinder.qml), so 30,000 songs never hold a letter up.
// `idx` is an empty list the caller keeps beside each `rows`: the words of a row are folded once per reading of the library, not
// at each letter. A row read anew (a heart, a new listing) is folded again when it is met.
var LETTERS = { "ø": "o", "ł": "l", "đ": "d", "ð": "d", "þ": "th", "ß": "ss", "æ": "ae", "œ": "oe", "ı": "i" };     // no accent to take off, typed plain all the same
var BREAK = /[\s\-\u2010-\u2015()\[\]\/"“”.,:;!?&+_]+/;
function plain(s) {                         // "Don't Stop (Live)" is "dont stop live"
    s = fold(s);
    if (!/[^a-z0-9 ]/.test(s)) return s;
    return s.replace(/['’]/g, "").replace(/[øłđðþßæœı]/g, function (c) { return LETTERS[c]; }).split(BREAK).join(" ").trim();
}
function wordsOf(s) { return plain(s).split(" ").filter(function (w) { return w.length; }); }
function _entry(idx, rows, i) {
    var t = rows[i], e = idx[i];
    if (e && e.t === t) return e;
    var list = t.path === undefined;           // an album, an artist, a playlist or a genre
    e = { t: t, title: plain(t.title !== undefined && t.title !== null ? t.title : t.name), artist: plain(t.artist), album: list ? "" : plain(t.album), rest: "" };
    e.rest = [e.title, e.artist, e.album, plain(t.albumArtist), plain(t.genre), t.year || ""].join(" ");
    idx[i] = e;
    return e;
}
// Fold what is not folded yet, from `from` on, for `ms`: where to go on, or -1 at the end.
function foldSome(idx, rows, from, ms) {
    var until = Date.now() + ms;
    for (var i = from; i < rows.length; i++) { if (i % 64 === 0 && i > from && Date.now() >= until) return i; _entry(idx, rows, i); }
    return -1;
}
function _wordAt(s, q) {                   // q stands at the start of a word of s
    for (var i = s.indexOf(q); i >= 0; i = s.indexOf(q, i + 1)) if (i === 0 || s.charAt(i - 1) === " ") return true;
    return false;
}
function _letters(w) { for (var m = 0, i = 0; i < w.length; i++) m |= 1 << (w.charCodeAt(i) & 31); return m; }
function _bits(m) { for (var n = 0; m; n++) m &= m - 1; return n; }
// How many letters are wrong, missing, too many or swapped with the next one; more than `most` is said as most + 1.
function slips(a, b, most) {
    if (Math.abs(a.length - b.length) > most) return most + 1;
    var ma = _letters(a), mb = _letters(b);        // a slip brings in one new letter at most: most words are out here, without counting
    if (_bits(ma & ~mb) > most || _bits(mb & ~ma) > most) return most + 1;
    var old = [], row = [], next, i, k, low, v;
    for (k = 0; k <= b.length; k++) row.push(k);
    for (i = 1; i <= a.length; i++) {
        next = [i]; low = i;
        for (k = 1; k <= b.length; k++) {
            v = Math.min(row[k] + 1, next[k - 1] + 1, row[k - 1] + (a.charAt(i - 1) === b.charAt(k - 1) ? 0 : 1));
            if (i > 1 && k > 1 && a.charAt(i - 1) === b.charAt(k - 2) && a.charAt(i - 2) === b.charAt(k - 1)) v = Math.min(v, old[k - 2] + 1);
            next.push(v); if (v < low) low = v;
        }
        if (low > most) return most + 1;
        old = row; row = next;
    }
    return Math.min(row[b.length], most + 1);
}
function allowed(word) { return word.length >= 8 ? 2 : word.length >= 4 ? 1 : 0; }

// parts: [{ rows, idx, most, few }]. With fewer exact hits than `few`, a part is looked through again for near ones.
function begin(parts, q) {
    var words = wordsOf(q);
    return { words: words, whole: words.join(" "), near: false, done: !words.length, at: 0, part: 0, memo: words.map(function () { return Object.create(null); }),
             forgiving: words.some(function (w) { return allowed(w) > 0; }),
             parts: parts.map(function (p) { p.idx.length = Math.min(p.idx.length, p.rows.length); return { rows: p.rows, idx: p.idx, most: p.most, few: p.few, bins: [[], [], [], [], [], [], []], close: [[], [], [], [], [], [], [], [], []], hits: [], near: [] }; }) };
}
function _exact(s, p, e) {
    var w = s.words, k;
    for (k = 0; k < w.length; k++) if (e.rest.indexOf(w[k]) < 0) return;
    // the title itself, a title that begins so, the artist, a word of the title, of the artist, of the album, then all others
    k = e.title === s.whole ? 0 : e.title.indexOf(s.whole) === 0 ? 1 : e.artist === s.whole ? 2 : _wordAt(e.title, s.whole) ? 3
      : _wordAt(e.artist, s.whole) ? 4 : _wordAt(e.album, s.whole) ? 5 : 6;
    if (p.bins[k].length < p.most) p.bins[k].push(e.t);
}
function _near(s, p, e) {
    var has = null, sum = 0, place = 0, k, n, w, m, best, lim, v, at;
    for (k = 0; k < s.words.length; k++) {
        w = s.words[k];
        if (e.rest.indexOf(w) >= 0) continue;
        lim = allowed(w); best = lim + 1; m = s.memo[k]; at = 0;
        if (!lim) return;
        if (!has) has = e.rest.split(" ");
        for (n = 0; n < has.length && best > 1; n++) {
            if (!has[n].length) continue;
            v = m[has[n]];                      // a library says the same words over and over: each is measured once
            if (v === undefined) v = m[has[n]] = slips(w, has[n], lim);
            if (v < best) { best = v; at = n; }
        }
        if (best > lim) return;
        sum += best;
        n = e.title.split(" ").length;            // the words stand in this order: title, artist, album, all else
        place = Math.max(place, at < n ? 0 : at < n + e.artist.split(" ").length ? 1 : 2);
    }
    if (!sum) return;                           // an exact hit: it stands above already
    k = (Math.min(sum, 3) - 1) * 3 + place;      // fewest slips first, and then the title before the artist before the rest
    if (p.close[k].length < 50) p.close[k].push(e.t);
}
// Go on for `ms`. True when something new is ready to be shown: first the exact hits, then (s.done) the near ones.
function step(s, ms) {
    var until = Date.now() + ms, p, e, n = 0;
    while (!s.done) {
        p = s.parts[s.part];
        if (!p) {
            s.part = 0; s.at = 0;
            if (s.near || !s.forgiving) s.done = true;
            else s.near = true;
            return true;
        }
        if (s.at >= p.rows.length || (s.near && p.hits.length >= p.few)) {
            if (s.near) p.near = [].concat.apply([], p.close).slice(0, 50);
            else p.hits = [].concat.apply([], p.bins).slice(0, p.most);
            s.part++; s.at = 0;
            continue;
        }
        e = _entry(p.idx, p.rows, s.at++);
        if (s.near) _near(s, p, e); else _exact(s, p, e);
        if (++n % 32 === 0 && Date.now() >= until) return false;
    }
    return true;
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

// The address of a cover for an Image: a path, or what a player hands over (file:, http(s):, data:). In a path `%`, `#` and
// `?` are plain letters; left bare they cut the name short and the cover never loads. MediaArt._url says the same.
function coverUrl(p) {
    p = p ? String(p) : "";
    if (p.charAt(0) === "/") return "file://" + p.replace(/[%#?]/g, encodeURIComponent);
    if (/^file:/i.test(p)) return p.replace(/#/g, "%23").replace(/\?(?=.*\/)/g, "%3F");
    return p;
}

// a file as other programs take it, and as uriPath() reads it back: # and ? are part of a name, not of the address
function fileUrl(p) { return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F"); }
// 30042 -> "30,042"
function count(n) {
    return String(Math.max(0, Math.round(Number(n) || 0))).replace(/\B(?=(\d{3})+(?!\d))/g, ",");
}

// ── THE DRAWN SLEEVE (T-0258) ───────────────────────────────────────────────
// Most songs carry no cover. Each of those gets a sleeve of its own: a few fine lines on dark plum, drawn from the words on
// it, so the same song looks the same everywhere and its neighbour does not. It is a small SVG in the address of an Image:
// drawn off the main thread, and kept by Qt like any other picture. The title is set over it as real text (MediaCover).
function hashOf(s) {
    var h = 5381;
    s = String(s || "");
    for (var i = 0; i < s.length; i++) h = ((h << 5) + h + s.charCodeAt(i)) | 0;
    h ^= h >>> 13;
    h = Math.imul(h, 0x5bd1e995);
    return (h ^ (h >>> 15)) >>> 0;
}
// #rrggbb: the SVG reader knows no hsl()
function hex(hue, sat, light) {
    function ch(n) {
        var k = (n + hue / 30) % 12, a = sat * Math.min(light, 1 - light);
        return ("0" + Math.round(255 * (light - a * Math.max(-1, Math.min(k - 3, 9 - k, 1)))).toString(16)).slice(-2);
    }
    return "#" + ch(0) + ch(8) + ch(4);
}
function sleeveSvg(seed) {
    var h = hashOf(seed), kind = h % 6;
    function part(shift, n) { return ((h >>> shift) % n) / n; }                // 0..1, a different slice of the same number
    var cx = 60 + 120 * part(3, 31), cy = 28 + 74 * part(7, 29), step = 7 + 6 * part(11, 13), hue = Math.round(296 + 44 * part(5, 23)), lines = "", i, r, y;
    function line(shape, i, n) { return shape + ' stroke-opacity="' + (0.52 * (1 - i / (n + 2))).toFixed(3) + '"/>'; }
    var n = 11 + h % 7;
    for (i = 0; i < n; i++) {
        r = 9 + i * step;
        if (kind === 0) lines += line('<circle cx="' + cx.toFixed(1) + '" cy="' + cy.toFixed(1) + '" r="' + r.toFixed(1) + '"', i, n);
        else if (kind === 1) lines += line('<ellipse cx="' + cx.toFixed(1) + '" cy="' + cy.toFixed(1) + '" rx="' + (r * 1.35).toFixed(1) + '" ry="' + (r * 0.5).toFixed(1) + '"', i, n);
        else if (kind === 2) {
            y = 18 + i * step * 1.1;
            lines += line('<path d="M-10 ' + y.toFixed(1) + ' C' + (cx * 0.5).toFixed(1) + " " + (y - 46 * part(9, 17) - 8).toFixed(1) + " " + cx.toFixed(1) + " " + (y + 52 * part(13, 19) + 8).toFixed(1)
                          + " 210 " + (y - 14).toFixed(1) + '"', i, n);
        }
        else if (kind === 3) lines += line('<path d="M' + (cx - r).toFixed(1) + " 210 V" + (cy + r * 0.7).toFixed(1) + " A" + r.toFixed(1) + " " + r.toFixed(1) + " 0 0 1 " + (cx + r).toFixed(1) + " " + (cy + r * 0.7).toFixed(1) + ' V210"', i, n);
        else if (kind === 4) lines += line('<path d="M' + (i * step * 1.9 - 20).toFixed(1) + " 210 L" + cx.toFixed(1) + " " + (cy * 0.5).toFixed(1) + '"', (i * 5) % n, n);
        else lines += line('<rect x="' + (cx - r).toFixed(1) + '" y="' + (cy - r).toFixed(1) + '" width="' + (2 * r).toFixed(1) + '" height="' + (2 * r).toFixed(1) + '" transform="rotate(' + (i * (3 + h % 6)) + " " + cx.toFixed(1) + " " + cy.toFixed(1) + ')"', i, n);
    }
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200"><defs><linearGradient id="g" x1="0" y1="0" x2="0.5" y2="1"><stop offset="0" stop-color="' + hex(hue, 0.42, 0.17) + '"/>'
         + '<stop offset="1" stop-color="' + hex(hue, 0.36, 0.05) + '"/></linearGradient></defs><rect width="200" height="200" fill="url(#g)"/>'
         + '<g fill="none" stroke="' + hex(hue, 0.52, 0.82) + '" stroke-width="0.9">' + lines + '</g></svg>';
}
function sleeveUrl(seed) { return "data:image/svg+xml;utf8," + encodeURIComponent(sleeveSvg(seed)); }

// ── THE WALL ────────────────────────────────────────────────────────────────
// How many covers stand beside each other in `width`, and how large each is: nine on the full screen, six in a small window,
// always from edge to edge.
function wallFit(width, least, gap) {
    var n = Math.max(2, Math.floor((width + gap) / (least + gap)));
    return { cols: n, tile: Math.floor((width - (n - 1) * gap) / n) };
}

// "1 song", "8 songs": both already in the reader's language
function many(n, one, more) { return n === 1 ? one : more.arg(count(n || 0)); }

// The name a person reads: the mixes made here carry "Auto · " in their file name only.
function shownName(it, kind) { return kind === "album" ? String(it.title || "") : String(it.name || "").replace(/^Auto · /, ""); }

// What is chosen after a click on row `i`: plain takes that one, Ctrl adds or takes away, Shift reaches from the last one.
function choose(sel, anchor, paths, i, shift, ctrl) {
    var s = {}, k;
    if (ctrl) for (k in sel) if (sel[k]) s[k] = true;
    if (shift && anchor >= 0 && anchor < paths.length) {
        for (k = Math.min(anchor, i); k <= Math.max(anchor, i); k++) s[paths[k]] = true;
        return { sel: s, anchor: anchor };
    }
    if (ctrl && s[paths[i]]) delete s[paths[i]];
    else s[paths[i]] = true;
    return { sel: s, anchor: i };
}

// Is the song in this folder, or in one below it? "/a/Mix" does not hold "/a/Mixed/x".
function inFolder(path, dir) {
    dir = String(dir || "").replace(/\/+$/, "");
    return dir.length > 0 && String(path).indexOf(dir + "/") === 0;
}
function lastPart(dir) { return String(dir || "").replace(/\/+$/, "").split("/").pop(); }
