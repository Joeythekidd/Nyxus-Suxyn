.pragma library
// snippet window: 10 chars before the hit (cache-bust 2)
// NotesModel.js — everything the Notes app KNOWS about a note's text, as pure functions.
//
// THE STORE IS UNCHANGED. A note is still one plain text file in ~/.config/nyxus/notes, the first
// line is still its title, and nothing here ever rewrites a line it was not asked to change. Every
// feature below reads the text that is already there:
//
//   - [ ] Order thermal paste @2026-12-02 !pin     a thing to do, open; a due day; pinned
//   - [x] Re-seat the GPU fan cable                a thing done
//   - A line with no box is a plain bullet
//   #garden  #home/kitchen                         tags (in the text, so any editor shows them)
//   [[Another note]]  [[Another note|alias]]       a link to a note by its title (or file name)
//
// The to-do line format is the owner-approved one from the Sticky widget (Widgets.qml, commit
// "note as a to-do list with due days"): `- [ ]` / `- [x]`, `@YYYY-MM-DD`, `!pin`. parseLine() and
// itemText() are that code, so a sticky.txt can be pasted into a note and read back identically.
//
// No QML, no Qt types: this file is also run under node to prove the round trip.

var TASK_RE = /^(\s*)[-*]\s*\[( |x|X)\]\s*(.*)$/;
var BULLET_RE = /^(\s*)[-*+]\s+(.*)$/;
var ORDER_RE = /^(\s*)(\d+)[.)]\s+(.*)$/;
var HEAD_RE = /^(#{1,6})\s+(.*?)\s*#*\s*$/;
var HR_RE = /^\s*([-*_])(\s*\1){2,}\s*$/;
var IMG_RE = /^\s*!\[([^\]]*)\]\(([^)\s]+)\)\s*$/;
var FENCE_RE = /^\s*(```|~~~)\s*([\w+-]*)\s*$/;
var DUE_RE = /(?:^|\s)@(\d{4}-\d{2}-\d{2})(?=\s|$)/;
var PIN_RE = /(?:^|\s)!pin(?=\s|$)/;
var NAMES = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];

function pad2(n) { return (n < 10 ? "0" : "") + n; }
function iso(d) { return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate()); }
function fromIso(s) {
    var p = String(s).split("-");
    return new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10));
}
function todayIso(now) { return iso(now || new Date()); }
function daysTo(due, now) {
    var n = now || new Date();
    var t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime();
    return Math.round((fromIso(due).getTime() - t0) / 86400000);
}

// ── the to-do line: parseLine / itemText are the Sticky widget's parse() / serialize() for ONE line ──
function parseLine(ln) {
    ln = String(ln).replace(/\s+$/, "");
    var it = { text: "", done: false, due: "", pin: false, task: false };
    var m = ln.match(/^\s*[-*]\s*\[( |x|X)\]\s*(.*)$/);
    if (m) { it.task = true; it.done = m[1] !== " "; ln = m[2]; }
    else { var b = ln.match(/^\s*[-*]\s+(.*)$/); if (b) ln = b[1]; }
    var d = ln.match(DUE_RE);
    if (d) { it.due = d[1]; ln = ln.replace(d[0], " "); }
    if (PIN_RE.test(ln)) { it.pin = true; ln = ln.replace(PIN_RE, " "); }
    it.text = ln.replace(/\s+/g, " ").trim();
    return it;
}
function itemText(it) {
    return "- " + (it.task ? (it.done ? "[x] " : "[ ] ") : "") + it.text
         + (it.due ? " @" + it.due : "") + (it.pin ? " !pin" : "");
}

// Quick add, the Sticky widget's addLine(): "Call the vet @fri !" -> due next Friday, pinned.
//   @today  @tomorrow  @mon..@sun  @12/4  @2026-12-04  (and, new, @+3 = three days out)   ! or !pin
// Returns the item, or null when there is no text left.
function parseNatural(s, now) {
    var t = String(s || "").trim();
    if (t === "") return null;
    now = now || new Date();
    var it = { text: "", done: false, due: "", pin: false, task: true };
    var words = t.split(/\s+/), keep = [];
    for (var i = 0; i < words.length; i++) {
        var w = words[i], lw = w.toLowerCase();
        if (lw === "!" || lw === "!pin") { it.pin = true; continue; }
        if (lw.charAt(0) === "@" && lw.length > 1) {
            var k = lw.slice(1), dt = null, md = k.match(/^(\d{1,2})\/(\d{1,2})(?:\/(\d{4}))?$/);
            var plus = k.match(/^\+(\d{1,3})d?$/);
            if (k === "today") dt = now;
            else if (k === "tomorrow" || k === "tmrw") dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
            else if (plus) dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + parseInt(plus[1], 10));
            else if (NAMES.indexOf(k.slice(0, 3)) >= 0 && /^[a-z]+$/.test(k)) {
                var add = (NAMES.indexOf(k.slice(0, 3)) - now.getDay() + 7) % 7;
                dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + (add === 0 ? 7 : add));
            } else if (/^\d{4}-\d{2}-\d{2}$/.test(k)) dt = fromIso(k);
            else if (md) {
                dt = new Date(md[3] ? parseInt(md[3], 10) : now.getFullYear(), parseInt(md[1], 10) - 1, parseInt(md[2], 10));
                if (!md[3] && dt.getTime() < new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime())
                    dt.setFullYear(dt.getFullYear() + 1);
            }
            if (dt) { it.due = iso(dt); continue; }
        }
        keep.push(w);
    }
    it.text = keep.join(" ");
    return it.text === "" ? null : it;
}

// "Late" / "Today" / "Tomorrow" / "Fri" / "Dec 4" — the Sticky card's own labels
function dueWords(due, now) {
    var d = daysTo(due, now);
    if (d < 0) return d === -1 ? "Yesterday" : (-d) + "d late";
    if (d === 0) return "Today";
    if (d === 1) return "Tomorrow";
    var dt = fromIso(due);
    if (d < 7) return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][dt.getDay()];
    return ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][dt.getMonth()] + " " + dt.getDate();
}
// 2 late · 1 today/soon · 0 later
function dueLevel(due, now) {
    var d = daysTo(due, now);
    return d < 0 ? 2 : (d <= 1 ? 1 : 0);
}

// ── fences: lines inside ``` blocks are code, never tasks / tags / links ──
function fenceMask(lines) {
    var out = [], inF = false, mark = "";
    for (var i = 0; i < lines.length; i++) {
        var f = lines[i].match(FENCE_RE);
        if (f && (!inF || f[1] === mark)) {
            out.push(true);
            inF = !inF;
            mark = inF ? f[1] : "";
        } else out.push(inF);
    }
    return out;
}

// Every `- [ ]` / `- [x]` line of a note: { line (0-based), indent, done, text, due, pin }
function scanTasks(text) {
    var lines = String(text || "").split("\n"), mask = fenceMask(lines), out = [];
    for (var i = 0; i < lines.length; i++) {
        if (mask[i]) continue;
        var m = lines[i].match(TASK_RE);
        if (!m) continue;
        var it = parseLine(lines[i]);
        if (it.text === "") continue;
        out.push({ line: i, indent: m[1].length, done: it.done, text: it.text, due: it.due, pin: it.pin, raw: lines[i] });
    }
    return out;
}

// Flip ONE task's box and touch nothing else. `expect` is the done-state the caller saw, so a line that
// changed underneath it (another window, a sync) is refused instead of overwritten.
function toggleTask(text, line, expectDone) {
    var lines = String(text).split("\n");
    if (line < 0 || line >= lines.length) return null;
    var m = lines[line].match(/^(\s*[-*]\s*\[)( |x|X)(\].*)$/);
    if (!m) return null;
    if ((m[2] !== " ") !== !!expectDone) return null;
    lines[line] = m[1] + (m[2] === " " ? "x" : " ") + m[3];
    return lines.join("\n");
}
// Set / clear a task line's due day or pin by touching only that token; the rest of the line is byte-kept.
function setDue(raw, due) {
    var r = String(raw).replace(/\s+$/, "").replace(/\s+@\d{4}-\d{2}-\d{2}(?=\s|$)/, "");
    if (!due) return r;
    var pin = r.match(/\s!pin$/);
    return pin ? r.replace(/\s!pin$/, " @" + due + " !pin") : r + " @" + due;
}
function setPin(raw, on) {
    var r = String(raw).replace(/\s+$/, "");
    var has = /(^|\s)!pin(?=\s|$)/.test(r);
    if (on && !has) return r + " !pin";
    if (!on && has) return r.replace(/\s+!pin(?=\s|$)/, "");
    return r;
}
// the Sticky card's cycle: none -> today -> tomorrow -> a week out -> none
function nextDue(cur, now) {
    now = now || new Date();
    var t0 = iso(now), t1 = iso(new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1));
    var t7 = iso(new Date(now.getFullYear(), now.getMonth(), now.getDate() + 7));
    return cur === "" ? t0 : cur === t0 ? t1 : cur === t1 ? t7 : "";
}
// Replace ONE line wholesale (the Tasks view's due-day cycle and pin); same guard.
function replaceLine(text, line, expectRaw, next) {
    var lines = String(text).split("\n");
    if (line < 0 || line >= lines.length || lines[line] !== expectRaw) return null;
    lines[line] = next;
    return lines.join("\n");
}

var HEX_ONLY = /^(?:[0-9a-f]{3}|[0-9a-f]{4}|[0-9a-f]{6}|[0-9a-f]{8})$/i;
function tagsOf(text) {
    var lines = String(text || "").split("\n"), mask = fenceMask(lines), seen = {}, out = [];
    for (var i = 0; i < lines.length; i++) {
        if (mask[i]) continue;
        var ln = lines[i].replace(/`[^`]*`/g, " ").replace(/\[\[[^\]]*\]\]/g, " ").replace(/https?:\/\/\S+/g, " ");
        var re = /(^|[\s(])#([A-Za-z][A-Za-z0-9_\/-]{0,39})(?![A-Za-z0-9_\/-])/g, m;
        while ((m = re.exec(ln)) !== null) {
            var t = m[2].replace(/[\/-]+$/, "").toLowerCase();
            if (t.length < 2 || HEX_ONLY.test(t) || seen[t]) continue;
            seen[t] = true;
            out.push(t);
        }
    }
    return out;
}

// [[Target]] / [[Target|alias]] -> [{ target, alias }]
function linksOf(text) {
    var lines = String(text || "").split("\n"), mask = fenceMask(lines), out = [], seen = {};
    for (var i = 0; i < lines.length; i++) {
        if (mask[i]) continue;
        var ln = lines[i].replace(/`[^`]*`/g, " ");
        var re = /\[\[([^\[\]|\n]{1,120})(?:\|([^\[\]\n]{1,120}))?\]\]/g, m;
        while ((m = re.exec(ln)) !== null) {
            var t = m[1].trim();
            if (!t.length) continue;
            var k = t.toLowerCase();
            if (seen[k]) continue;
            seen[k] = true;
            out.push({ target: t, alias: m[2] ? m[2].trim() : "" });
        }
    }
    return out;
}

function stemOf(name) { return String(name || "").replace(/\.[^.]*$/, ""); }
// the note a link points at: by title, then by file name (without the extension). Case does not matter.
function resolveLink(notes, target) {
    var k = String(target).toLowerCase().trim();
    for (var i = 0; i < notes.length; i++)
        if (String(notes[i].title || "").toLowerCase() === k) return notes[i];
    for (var j = 0; j < notes.length; j++)
        if (stemOf(notes[j].name).toLowerCase() === k) return notes[j];
    return null;
}
function backlinksOf(notes, note) {
    if (!note) return [];
    var keys = {};
    keys[String(note.title || "").toLowerCase().trim()] = 1;
    keys[stemOf(note.name).toLowerCase()] = 1;
    var out = [];
    for (var i = 0; i < notes.length; i++) {
        var n = notes[i];
        if (n.path === note.path || n.locked || !n.links) continue;
        for (var j = 0; j < n.links.length; j++)
            if (keys[String(n.links[j].target).toLowerCase()]) { out.push(n); break; }
    }
    return out;
}

// ── counts ──
function statsOf(text) {
    var s = String(text || "");
    // markers (`- `, `- [ ] `, `## `, `> `) are not words
    var t = s.replace(/^[ \t]*(?:[-*+][ \t]+(?:\[[ xX]\][ \t]*)?|\d+[.)][ \t]+|#{1,6}[ \t]+|>[ \t]*)/gm, "").trim();
    var words = t.length ? t.split(/\s+/).length : 0;
    var lines = s.length ? s.split("\n").length : 0;
    var tk = scanTasks(s), open = 0, done = 0;
    for (var i = 0; i < tk.length; i++) { if (tk[i].done) done++; else open++; }
    return { words: words, chars: s.length, lines: lines,
             readMin: words === 0 ? 0 : Math.max(1, Math.round(words / 220)),
             tasksOpen: open, tasksDone: done };
}

// inline markup removed, for a line shown as plain text (a to-do row, a snippet)
function plainInline(s) {
    return String(s).replace(/`([^`]*)`/g, "$1").replace(/\*\*([^*]+)\*\*/g, "$1").replace(/__([^_]+)__/g, "$1")
        .replace(/(^|\s)\*([^*\s][^*]*)\*/g, "$1$2").replace(/~~([^~]+)~~/g, "$1")
        .replace(/\[\[([^\]|]+)\|([^\]]+)\]\]/g, "$2").replace(/\[\[([^\]]+)\]\]/g, "$1")
        .replace(/\[([^\]]+)\]\([^)]+\)/g, "$1");
}

// One line of what a note says, for the list: the first prose after the title, markers and markup removed
function snippetOf(body) {
    var lines = String(body || "").split("\n"), mask = fenceMask(lines), out = [], seenTitle = false, len = 0;
    for (var i = 0; i < lines.length && len < 140; i++) {
        var ln = lines[i].trim();
        if (ln === "" || mask[i]) continue;
        if (!seenTitle) { seenTitle = true; continue; }
        if (HR_RE.test(ln) || /^\|/.test(ln) || /^#{1,6}\s/.test(ln)) continue;
        ln = ln.replace(/!\[([^\]]*)\]\([^)]*\)/g, function (_, a) { return "\u25a3 " + (a || "picture"); })
               .replace(/^[-*+]\s+(\[[ xX]\]\s*)?/, "").replace(/^\d+[.)]\s+/, "").replace(/^>\s?/, "")
               .replace(/(^|\s)(@\d{4}-\d{2}-\d{2}|!pin)(?=\s|$)/g, " ")
               .replace(/\[\[([^\]|]+)\|([^\]]+)\]\]/g, "$2").replace(/\[\[([^\]]+)\]\]/g, "$1")
               .replace(/\[([^\]]+)\]\([^)]+\)/g, "$1").replace(/[`*_~]+/g, "").replace(/\|/g, " ").replace(/\s+/g, " ").trim();
        if (ln === "") continue;
        out.push(ln);
        len += ln.length;
    }
    return out.join(" ").substring(0, 140);
}

// What the index adds to a record Python returned ({ title, body, ... }). Cheap: one pass per note.
function enrich(rec) {
    var body = rec.locked ? "" : String(rec.body || "");
    var st = statsOf(body);
    var tk = scanTasks(body), nextDue = "";
    for (var i = 0; i < tk.length; i++)
        if (!tk[i].done && tk[i].due && (nextDue === "" || tk[i].due < nextDue)) nextDue = tk[i].due;
    rec.snip = rec.locked ? "" : snippetOf(body);
    rec.tags = rec.locked ? [] : tagsOf(body);
    rec.links = rec.locked ? [] : linksOf(body);
    rec.tasks = tk;
    rec.tasksOpen = st.tasksOpen;
    rec.tasksDone = st.tasksDone;
    rec.nextDue = nextDue;
    rec.words = rec.locked ? 0 : st.words;
    rec.lower = (String(rec.title || "") + "\n" + body + "\n" + String(rec.name || "")).toLowerCase();
    return rec;
}

// ── search ──
// Words are ANDed. Operators:  #tag  tag:x   in:Folder  is:pinned|task|open|done|due|locked|linked
// and "a phrase".  Returns [{ note, score, snippet }] best first; snippet is HTML-safe (hits in <b>).
function parseQuery(q) {
    var out = { words: [], tags: [], book: "", flags: [] };
    var re = /"([^"]+)"|(\S+)/g, m;
    var s = String(q || "");
    while ((m = re.exec(s)) !== null) {
        var w = m[1] !== undefined ? m[1] : m[2];
        var lw = w.toLowerCase();
        if (m[1] === undefined) {
            if (lw.charAt(0) === "#" && lw.length > 1) { out.tags.push(lw.slice(1)); continue; }
            if (lw.indexOf("tag:") === 0 && lw.length > 4) { out.tags.push(lw.slice(4)); continue; }
            if (lw.indexOf("in:") === 0 || lw.indexOf("book:") === 0) { out.book = w.slice(w.indexOf(":") + 1).toLowerCase(); continue; }
            if (lw.indexOf("is:") === 0) { out.flags.push(lw.slice(3)); continue; }
        }
        if (lw.length) out.words.push(lw);
    }
    return out;
}
function esc(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }
function snippetFor(rec, words) {
    var body = String(rec.body || "");
    if (!body.length || !words.length) return "";
    var lb = body.toLowerCase(), at = -1;
    for (var i = 0; i < words.length; i++) {
        var j = lb.indexOf(words[i]);
        if (j >= 0 && (at < 0 || j < at)) at = j;
    }
    if (at < 0) return "";
    var a = Math.max(0, at - 10), b = Math.min(body.length, at + 90);
    var piece = body.substring(a, b).replace(/(^|\n)\s*(#{1,6}\s+|[-*+]\s+(\[[ xX]\]\s*)?|>\s?)/g, "$1").replace(/\[\[|\]\]|[`*~]+/g, "").replace(/\s+/g, " ");
    var low = piece.toLowerCase(), marks = [];
    for (var k = 0; k < words.length; k++) {
        var p = 0, w = words[k];
        while (w.length && (p = low.indexOf(w, p)) >= 0) { marks.push([p, p + w.length]); p += w.length; }
    }
    marks.sort(function (x, y) { return x[0] - y[0]; });
    var html = "", pos = 0;
    for (var n = 0; n < marks.length; n++) {
        if (marks[n][0] < pos) continue;
        html += esc(piece.substring(pos, marks[n][0])) + "<b>" + esc(piece.substring(marks[n][0], marks[n][1])) + "</b>";
        pos = marks[n][1];
    }
    html += esc(piece.substring(pos));
    return (a > 0 ? "…" : "") + html + (b < body.length ? "…" : "");
}
function search(notes, q) {
    var pq = parseQuery(q), out = [];
    for (var i = 0; i < notes.length; i++) {
        var n = notes[i], ok = true, score = 0;
        if (pq.book && String(n.book || "Notes").toLowerCase() !== pq.book) continue;
        for (var t = 0; t < pq.tags.length && ok; t++) {
            var hit = false;
            for (var u = 0; u < n.tags.length; u++)
                if (n.tags[u] === pq.tags[t] || n.tags[u].indexOf(pq.tags[t] + "/") === 0) hit = true;
            if (!hit) ok = false; else score += 6;
        }
        for (var f = 0; f < pq.flags.length && ok; f++) {
            var fl = pq.flags[f];
            if (fl === "pinned") ok = !!n.pinned;
            else if (fl === "locked") ok = !!n.locked;
            else if (fl === "task" || fl === "tasks") ok = n.tasks.length > 0;
            else if (fl === "open") ok = n.tasksOpen > 0;
            else if (fl === "done") ok = n.tasksDone > 0 && n.tasksOpen === 0;
            else if (fl === "due") ok = n.nextDue !== "";
            else if (fl === "linked") ok = n.links.length > 0;
            else ok = false;
        }
        if (!ok) continue;
        var title = String(n.title || "").toLowerCase();
        for (var w = 0; w < pq.words.length && ok; w++) {
            var x = pq.words[w];
            if (n.lower.indexOf(x) < 0) { ok = false; break; }
            if (title.indexOf(x) >= 0) score += title.indexOf(x) === 0 ? 14 : 10;
            else score += 2;
        }
        if (!ok) continue;
        if (n.pinned) score += 1;
        out.push({ note: n, score: score, snippet: snippetFor(n, pq.words) });
    }
    out.sort(function (a, b) { return b.score - a.score || b.note.mtime - a.note.mtime; });
    return out;
}

// ── markdown -> blocks (the renderer draws these; every block carries its source line) ──
function blocksOf(text) {
    var lines = String(text || "").replace(/\r/g, "").split("\n"), out = [], i = 0;
    var firstSeen = false;
    function isSpecial(l, nx) {
        return IMG_RE.test(l) || HEAD_RE.test(l) || HR_RE.test(l) || FENCE_RE.test(l) || /^\s*>/.test(l) || TASK_RE.test(l)
            || BULLET_RE.test(l) || ORDER_RE.test(l) || (l.indexOf("|") >= 0 && nx !== undefined && /^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$/.test(nx));
    }
    while (i < lines.length) {
        var l = lines[i], m;
        if (l.trim() === "") { i++; continue; }
        if ((m = l.match(IMG_RE))) { out.push({ type: "image", alt: m[1], src: m[2], line: i }); i++; continue; }
        var isTitle = !firstSeen;
        firstSeen = true;
        if ((m = l.match(FENCE_RE))) {
            var body = [], j = i + 1;
            while (j < lines.length && !(lines[j].match(FENCE_RE) && lines[j].match(FENCE_RE)[1] === m[1])) { body.push(lines[j]); j++; }
            out.push({ type: "code", lang: m[2] || "", text: body.join("\n"), line: i });
            i = j + 1; continue;
        }
        if ((m = l.match(HEAD_RE))) {
            out.push({ type: "h", level: isTitle ? 1 : m[1].length, text: m[2], line: i, title: isTitle });
            i++; continue;
        }
        if (isTitle) { out.push({ type: "h", level: 1, text: l.trim(), line: i, title: true }); i++; continue; }
        if (HR_RE.test(l) && !/^\s*[-*]\s+\S/.test(l)) { out.push({ type: "hr", line: i }); i++; continue; }
        if (/^\s*>/.test(l)) {
            var q = [], j2 = i;
            while (j2 < lines.length && /^\s*>/.test(lines[j2])) { q.push(lines[j2].replace(/^\s*>\s?/, "")); j2++; }
            out.push({ type: "quote", text: q.join("\n"), line: i });
            i = j2; continue;
        }
        if ((m = l.match(TASK_RE))) {
            var it = parseLine(l);
            out.push({ type: "task", done: it.done, text: it.text, due: it.due, pin: it.pin, indent: Math.floor(m[1].length / 2), line: i });
            i++; continue;
        }
        if ((m = l.match(BULLET_RE))) {
            out.push({ type: "li", ordered: false, num: 0, text: m[2], indent: Math.floor(m[1].length / 2), line: i });
            i++; continue;
        }
        if ((m = l.match(ORDER_RE))) {
            out.push({ type: "li", ordered: true, num: parseInt(m[2], 10), text: m[3], indent: Math.floor(m[1].length / 2), line: i });
            i++; continue;
        }
        if (l.indexOf("|") >= 0 && i + 1 < lines.length && /^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$/.test(lines[i + 1])) {
            var cells = function (r) { return r.trim().replace(/^\|/, "").replace(/\|$/, "").split("|").map(function (c) { return c.trim(); }); };
            var head = cells(l), rows = [], j3 = i + 2;
            while (j3 < lines.length && lines[j3].indexOf("|") >= 0 && lines[j3].trim() !== "") { rows.push(cells(lines[j3])); j3++; }
            out.push({ type: "table", head: head, rows: rows, line: i });
            i = j3; continue;
        }
        var para = [l.trim()], j4 = i + 1;
        while (j4 < lines.length && lines[j4].trim() !== "" && !isSpecial(lines[j4], lines[j4 + 1])) { para.push(lines[j4].trim()); j4++; }
        out.push({ type: "p", text: para.join("\n"), line: i });
        i = j4;
    }
    return out;
}

// Inline markdown -> the small HTML Qt's Text { textFormat: RichText } draws. `pal` carries colours
// as strings so this file never touches a Theme: { code, codeBg, due, dim }.
function inlineHtml(s, pal) {
    pal = pal || {};
    var keep = [];
    function A(href, label) {
        return '<a href="' + href + '"' + (pal.link ? ' style="color:' + pal.link + '; text-decoration:none;"' : "") + ">"
             + (pal.link ? '<font color="' + pal.link + '">' + label + "</font>" : label) + "</a>";
    }
    var t = String(s);
    t = t.replace(/`([^`\n]+)`/g, function (_, c) { keep.push(c); return "\u0001" + (keep.length - 1) + "\u0002"; });
    t = esc(t);
    t = t.replace(/\[\[([^\[\]|\n]{1,120})(?:\|([^\[\]\n]{1,120}))?\]\]/g, function (_, a, b) {
        return A("wiki:" + encodeURIComponent(a.trim()), b ? b.trim() : a.trim());
    });
    t = t.replace(/\[([^\]\n]+)\]\((https?:\/\/[^)\s]+)\)/g, function (_, l, u) { return A(u, l); });
    t = t.replace(/(^|[\s(>])(https?:\/\/[^\s<)]+)/g, function (_, pre, u) { return pre + A(u, u); });
    t = t.replace(/\*\*([^*\n]+?)\*\*/g, "<b>$1</b>").replace(/(^|[\s(>])__([^_\n]+?)__(?=[\s).,;:!?<]|$)/g, "$1<b>$2</b>");
    t = t.replace(/(^|[\s(>])\*([^*\s][^*\n]*?)\*(?=[\s).,;:!?<]|$)/g, "$1<i>$2</i>").replace(/(^|[\s(>])_([^_\s][^_\n]*?)_(?=[\s).,;:!?<]|$)/g, "$1<i>$2</i>");
    t = t.replace(/~~([^~\n]+?)~~/g, "<s>$1</s>");
    t = t.replace(/(^|[\s(>])#([A-Za-z][A-Za-z0-9_\/-]{0,39})(?![A-Za-z0-9_\/-])/g, function (all, pre, tag) {
        var k = tag.replace(/[\/-]+$/, "").toLowerCase();
        if (k.length < 2 || HEX_ONLY.test(k)) return all;
        return pre + A("tag:" + encodeURIComponent(k), "#" + tag);
    });
    if (pal.due) t = t.replace(/(^|[\s(>])(@\d{4}-\d{2}-\d{2})(?=[\s).,;:!?<]|$)/g, '$1<font color="' + pal.due + '">$2</font>');
    t = t.replace(/\u0001(\d+)\u0002/g, function (_, n) {
        return '<span style="font-family:\'' + (pal.mono || "monospace") + '\'; background-color:' + (pal.codeBg || "#222") + '; color:' + (pal.code || "#ddd") + ';">&nbsp;' + esc(keep[parseInt(n, 10)]) + "&nbsp;</span>";
    });
    return t.replace(/\n/g, "<br>");
}

// Markdown stripped to the plain words (the .txt export, and Copy as plain text)
function plainOf(text) {
    var bl = blocksOf(text), out = [];
    function strip(s) {
        return String(s).replace(/`([^`]+)`/g, "$1").replace(/\*\*([^*]+)\*\*/g, "$1").replace(/__([^_]+)__/g, "$1")
            .replace(/(^|\s)\*([^*\s][^*]*)\*/g, "$1$2").replace(/~~([^~]+)~~/g, "$1")
            .replace(/\[\[([^\]|]+)\|([^\]]+)\]\]/g, "$2").replace(/\[\[([^\]]+)\]\]/g, "$1")
            .replace(/\[([^\]]+)\]\(([^)]+)\)/g, "$1 ($2)");
    }
    for (var i = 0; i < bl.length; i++) {
        var b = bl[i];
        if (b.type === "h") out.push((out.length ? "\n" : "") + strip(b.text));
        else if (b.type === "p") out.push(strip(b.text));
        else if (b.type === "quote") out.push(strip(b.text).replace(/^/gm, "  | "));
        else if (b.type === "code") out.push(b.text.replace(/^/gm, "    "));
        else if (b.type === "hr") out.push("----------------------------------------");
        else if (b.type === "task") out.push(new Array(b.indent + 1).join("  ") + (b.done ? "[x] " : "[ ] ") + strip(b.text) + (b.due ? "  (due " + b.due + ")" : ""));
        else if (b.type === "li") out.push(new Array(b.indent + 1).join("  ") + (b.ordered ? b.num + ". " : "- ") + strip(b.text));
        else if (b.type === "image") out.push("[picture: " + (b.alt || b.src.split("/").pop()) + "]");
        else if (b.type === "table") out.push([b.head.join(" | ")].concat(b.rows.map(function (r) { return r.join(" | "); })).join("\n"));
    }
    return out.join("\n") + "\n";
}

// Sections for the Tasks view: every open task across every note, by when it is due.
function groupTasks(notes, now, showDone) {
    var rows = [], i, j;
    for (i = 0; i < notes.length; i++) {
        var n = notes[i];
        if (n.locked) continue;
        for (j = 0; j < n.tasks.length; j++) {
            var t = n.tasks[j];
            if (t.done && !showDone) continue;
            rows.push({ note: n, task: t, key: n.path + ":" + t.line });
        }
    }
    function rank(r) {
        var t = r.task;
        if (t.done) return 4;
        if (!t.due) return t.pin ? 0 : 3;
        var d = daysTo(t.due, now);
        return d < 0 ? 0 : (d === 0 ? 1 : (d <= 7 ? 2 : 3));
    }
    rows.sort(function (a, b) {
        var ra = rank(a), rb = rank(b);
        if (ra !== rb) return ra - rb;
        if (a.task.pin !== b.task.pin) return a.task.pin ? -1 : 1;
        var da = a.task.due || "9999", db = b.task.due || "9999";
        if (da !== db) return da < db ? -1 : 1;
        return b.note.mtime - a.note.mtime || a.task.line - b.task.line;
    });
    var names = ["Overdue & pinned", "Today", "This week", "Later", "Done"], groups = [];
    for (i = 0; i < rows.length; i++) {
        var r = rank(rows[i]);
        if (!groups.length || groups[groups.length - 1].rank !== r) groups.push({ rank: r, name: names[r], rows: [] });
        groups[groups.length - 1].rows.push(rows[i]);
    }
    return groups;
}
