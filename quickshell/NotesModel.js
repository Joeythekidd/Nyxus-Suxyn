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
// an attached file: a link line into the notes' own folder  [Report.pdf](_media/files/x.pdf)
var FILE_RE = /^\s*\[([^\]]+)\]\((_media\/[^)\s]+)\)\s*$/;
// a picture's display size rides on its name (Obsidian-style):  ![name|small](...)  small | medium | full
var SIZE_RE = /\|(small|medium|full)\s*$/;
function picAlt(a) { return String(a || "").replace(SIZE_RE, ""); }
function picSize(a) { var m = String(a || "").match(SIZE_RE); return m ? m[1] : ""; }
// the same picture line with another display size ("" = the default); null when LINE is not a picture line
function picWithSize(line, size) {
    var m = String(line || "").match(/^(\s*)!\[([^\]]*)\]\(([^)\s]+)\)(\s*)$/);
    if (!m) return null;
    var alt = picAlt(m[2]);
    return m[1] + "![" + alt + (size && size !== "medium" ? "|" + size : "") + "](" + m[3] + ")" + m[4];
}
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

// ── the telemetry line (craft v2): the figures under a note, ready to print ──
// 12480 -> "12,480"
function grouped(n) { return String(Math.max(0, Math.round(Number(n) || 0))).replace(/\B(?=(\d{3})+(?!\d))/g, ","); }
// how long a note takes to read; the same rounding as statsOf().readMin, so two places never disagree
function readText(words) {
    var w = Number(words) || 0, m = w <= 0 ? 0 : Math.max(1, Math.round(w / 220));
    if (m < 60) return m + " min";
    return Math.floor(m / 60) + " h" + (m % 60 ? " " + (m % 60) + " min" : "");
}
// a checklist's progress: { done, total, frac 0..1, complete, ratio "3/5" }; total 0 = the note has no checklist
function progressOf(open, done) {
    var o = Math.max(0, Number(open) || 0), d = Math.max(0, Number(done) || 0), t = o + d;
    return { done: d, total: t, frac: t > 0 ? d / t : 0, complete: t > 0 && o === 0, ratio: t > 0 ? d + "/" + t : "" };
}
// how long ago, as a unit and a count, so the window can say it in its own language:
// { k: "now" | "m" | "h" | "d" | "date", n }. A clock that runs behind the file's never says a negative age.
function agoOf(mtime, nowMs) {
    var s = Math.max(0, (nowMs === undefined ? Date.now() : nowMs) / 1000 - (Number(mtime) || 0));
    if (s < 60) return { k: "now", n: 0 };
    if (s < 3600) return { k: "m", n: Math.floor(s / 60) };
    if (s < 86400) return { k: "h", n: Math.floor(s / 3600) };
    if (s < 7 * 86400) return { k: "d", n: Math.floor(s / 86400) };
    return { k: "date", n: 0 };
}
// what the caret's line is, for the format keys that light up: "h" | "task" | "li" | "quote" | "hr" | "code" | ""
function lineKindOf(line) {
    var l = String(line || "");
    if (FENCE_RE.test(l)) return "code";
    if (HR_RE.test(l)) return "hr";
    if (HEAD_RE.test(l)) return "h";
    if (/^\s*>/.test(l)) return "quote";
    if (TASK_RE.test(l)) return "task";
    if (BULLET_RE.test(l) || ORDER_RE.test(l)) return "li";
    return "";
}
// A divider after the line the caret is on (in place of it when that line is blank): { at, remove, insert, caret }.
// It always stands between blank lines, so it can never turn the line above it into a heading or a table.
function dividerAt(text, pos) {
    var t = String(text || ""), p = Math.max(0, Math.min(t.length, pos)), a = t.lastIndexOf("\n", p - 1) + 1, b = t.indexOf("\n", p);
    if (p === 0) a = 0;
    if (b < 0) b = t.length;
    var blank = t.substring(a, b).trim() === "", at = blank ? a : b, before = t.substring(0, at), after = t.substring(b);
    var lead = before === "" ? "" : /\n\s*\n$/.test(before) || (blank && /^\s*$/.test(before)) ? "" : blank ? "\n" : "\n\n";
    var tail = /^\n[ \t]*\n/.test(after) ? "" : after.charAt(0) === "\n" ? "\n" : "\n\n";
    var ins = lead + "---" + tail;
    return { at: at, remove: blank ? b - a : 0, insert: ins, caret: Math.min(at + ins.length + (tail === "\n\n" ? 0 : tail === "\n" ? 1 : 2), t.length - (blank ? b - a : 0) + ins.length) };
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
        ln = ln.replace(/!\[([^\]]*)\]\([^)]*\)/g, function (_, a) { return "\u25a3 " + (picAlt(a) || "picture"); })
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
        return IMG_RE.test(l) || FILE_RE.test(l) || HEAD_RE.test(l) || HR_RE.test(l) || FENCE_RE.test(l) || /^\s*>/.test(l) || TASK_RE.test(l)
            || BULLET_RE.test(l) || ORDER_RE.test(l) || (l.indexOf("|") >= 0 && nx !== undefined && /^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$/.test(nx));
    }
    while (i < lines.length) {
        var l = lines[i], m;
        if (l.trim() === "") { i++; continue; }
        if ((m = l.match(IMG_RE))) { out.push({ type: "image", alt: picAlt(m[1]), size: picSize(m[1]), src: m[2], line: i }); i++; continue; }
        if (firstSeen && (m = l.match(FILE_RE)) && !/\.\.(\/|$)/.test(m[2])) { out.push({ type: "file", name: m[1], src: m[2], line: i }); i++; continue; }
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
        if (l.indexOf("|") >= 0 && i + 1 < lines.length && /^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$/.test(lines[i + 1])) {
            var head = tableCells(l), rows = [], j3 = i + 2;
            while (j3 < lines.length && lines[j3].indexOf("|") >= 0 && lines[j3].trim() !== "") { rows.push(tableCells(lines[j3])); j3++; }
            out.push({ type: "table", head: head, rows: rows, align: tableAligns(lines[i + 1], head.length), line: i, endLine: j3 - 1 });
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
        else if (b.type === "file") out.push("[attachment: " + b.name + "]");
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

// T-0264: the days from today on, each with the open to-dos due on it: [{ iso, date, rows: [{ note, task }] }]
function daysAhead(notes, now, n) {
    var t = now || new Date(), out = [], at = {}, i, j;
    for (i = 0; i < n; i++) {
        var dt = new Date(t.getFullYear(), t.getMonth(), t.getDate() + i), k = iso(dt);
        at[k] = { iso: k, date: dt, rows: [] };
        out.push(at[k]);
    }
    for (i = 0; i < notes.length; i++) {
        if (notes[i].locked) continue;
        for (j = 0; j < notes[i].tasks.length; j++) {
            var tk = notes[i].tasks[j];
            if (!tk.done && tk.due && at[tk.due]) at[tk.due].rows.push({ note: notes[i], task: tk });
        }
    }
    return out;
}
// the notes that still have something open, the one with most to do first
function listsOf(notes) {
    return notes.filter(function (n) { return !n.locked && n.tasksOpen > 0; })
                .sort(function (a, b) { return b.tasksOpen - a.tasksOpen || b.mtime - a.mtime; });
}

// every open to-do that has a day, the nearest day first
function dueNext(notes) {
    var out = [];
    notes.forEach(function (n) { if (!n.locked) n.tasks.forEach(function (t) { if (!t.done && t.due) out.push({ note: n, task: t }); }); });
    return out.sort(function (a, b) { return a.task.due < b.task.due ? -1 : a.task.due > b.task.due ? 1 : b.note.mtime - a.note.mtime; });
}


// ══ TABLES ═══════════════════════════════════════════════════════════════════════════════════════
// A table is a Markdown pipe table in the note's text (header row, `|---|:-:|--:|` rule, body rows), so any
// editor shows it. These functions find the table the caret is in and rebuild it after a structural edit
// (add / delete a row or column, align a column, tidy). `\|` is a literal pipe inside a cell.

var TABLE_SEP_RE = /^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$/;

function tableCells(row) {
    var r = String(row).trim();
    if (r.charAt(0) === "|") r = r.substring(1);
    if (r.length && r.charAt(r.length - 1) === "|" && r.charAt(r.length - 2) !== "\\") r = r.substring(0, r.length - 1);
    var out = [], cur = "";
    for (var i = 0; i < r.length; i++) {
        var ch = r.charAt(i);
        if (ch === "\\" && r.charAt(i + 1) === "|") { cur += "|"; i++; }
        else if (ch === "|") { out.push(cur.trim()); cur = ""; }
        else cur += ch;
    }
    out.push(cur.trim());
    return out;
}
function tableAligns(sep, n) {
    var cs = tableCells(sep), out = [];
    for (var i = 0; i < n; i++) {
        var c = (cs[i] || "").trim();
        out.push(c.charAt(0) === ":" && c.charAt(c.length - 1) === ":" && c.length > 1 ? "center" : c.charAt(c.length - 1) === ":" ? "right" : "left");
    }
    return out;
}
function tableEsc(c) { return String(c).replace(/\|/g, "\\|"); }

// the table the caret (a character offset) is in: { a, b (char range, b exclusive of the final newline),
// head, rows, align, row (0 = header, k = body row k), col, ok }  — or null
function tableFind(text, pos) {
    var lines = String(text).split("\n"), offs = [], o = 0, i;
    for (i = 0; i < lines.length; i++) { offs.push(o); o += lines[i].length + 1; }
    var L = 0;
    for (i = 0; i < lines.length; i++) if (offs[i] <= pos) L = i;
    var s = -1;
    for (i = L; i >= 0 && i >= L - 400; i--) {
        if (lines[i].indexOf("|") < 0 || lines[i].trim() === "") break;
        if (i + 1 < lines.length && lines[i].indexOf("|") >= 0 && TABLE_SEP_RE.test(lines[i + 1]) && L >= i) s = i;
    }
    if (s < 0) return null;
    var e = s + 1;
    while (e + 1 < lines.length && lines[e + 1].indexOf("|") >= 0 && lines[e + 1].trim() !== "") e++;
    if (L > e) return null;
    var head = tableCells(lines[s]), n = head.length, rows = [];
    for (i = s + 2; i <= e; i++) { var c = tableCells(lines[i]); while (c.length < n) c.push(""); rows.push(c.slice(0, n)); }
    var row = L <= s + 1 ? 0 : L - s - 1;
    var lineStart = offs[L], seg = lines[L].substring(0, Math.max(0, pos - lineStart)), col = 0;
    var t = seg.replace(/\\\|/g, "  ");
    if (t.trim().charAt(0) === "|") t = t.replace(/^\s*\|/, "");
    col = Math.min(n - 1, (t.match(/\|/g) || []).length);
    return { a: offs[s], b: offs[e] + lines[e].length, head: head, rows: rows, align: tableAligns(lines[s + 1], n), row: row, col: col, startLine: s, endLine: e };
}

// the table as aligned Markdown (columns padded to their widest cell, so it also reads well as plain text)
function tableFormat(head, rows, align) {
    var n = head.length, wid = [], i, r;
    for (i = 0; i < n; i++) {
        var w = Math.max(3, tableEsc(head[i]).length);
        for (r = 0; r < rows.length; r++) w = Math.max(w, tableEsc(rows[r][i] || "").length);
        wid.push(w);
    }
    function pad(v, k) {
        v = tableEsc(v);
        var a = align[k] || "left", gap = wid[k] - v.length;
        if (a === "right") return new Array(gap + 1).join(" ") + v;
        if (a === "center") { var l = Math.floor(gap / 2); return new Array(l + 1).join(" ") + v + new Array(gap - l + 1).join(" "); }
        return v + new Array(gap + 1).join(" ");
    }
    function line(cs) { var o = []; for (var k = 0; k < n; k++) o.push(pad(cs[k] || "", k)); return "| " + o.join(" | ") + " |"; }
    var sep = [];
    for (i = 0; i < n; i++) {
        var a = align[i] || "left", d = new Array(wid[i] + 1).join("-");
        sep.push(a === "center" ? ":" + d.substring(2) + ":" : a === "right" ? d.substring(1) + ":" : d);
    }
    var out = [line(head), "| " + sep.join(" | ") + " |"];
    for (r = 0; r < rows.length; r++) out.push(line(rows[r]));
    return out.join("\n");
}
function tableNew(nr, nc) {
    var head = [], rows = [], al = [], i, r;
    for (i = 0; i < nc; i++) { head.push(qsTrCol(i)); al.push("left"); }
    for (r = 0; r < nr - 1; r++) { var row = []; for (i = 0; i < nc; i++) row.push(""); rows.push(row); }
    return tableFormat(head, rows, al);
}
function qsTrCol(i) { return "Column " + (i + 1); }

// the char offset of a cell's text inside tableFormat()'s output
function tableCellPos(head, rows, align, row, col) {
    var txt = tableFormat(head, rows, align).split("\n"), li = row === 0 ? 0 : row + 1;
    var off = 0, i;
    for (i = 0; i < li; i++) off += txt[i].length + 1;
    var line = txt[li], k = 0, at = 0;
    for (i = 0; i < line.length; i++) {
        if (line.charAt(i) === "|" && line.charAt(i - 1) !== "\\") { if (k === col + 1) { at = i; break; } k++; }
        else if (i === line.length - 1) at = i;
    }
    // at = the pipe closing this cell; start of the cell text = the pipe before it + 2
    var start = line.lastIndexOf("|", Math.max(0, at - 1)) + 2;
    var cell = line.substring(start, at).replace(/\s+$/, "");
    return { start: off + start, end: off + start + cell.length };
}

// the structural edits. Returns { head, rows, align, row, col } (the caret's new cell) or null when it cannot
function tableApply(t, op) {
    var head = t.head.slice(), rows = t.rows.map(function (r) { return r.slice(); }), al = t.align.slice();
    var row = t.row, col = t.col, n = head.length, i, empty;
    function blank() { var r = []; for (var k = 0; k < head.length; k++) r.push(""); return r; }
    switch (op) {
    case "rowBelow": rows.splice(row === 0 ? 0 : row, 0, blank()); row = row + 1; break;
    case "rowAbove": if (row === 0) { rows.splice(0, 0, blank()); row = 1; } else { rows.splice(row - 1, 0, blank()); } break;
    case "rowDel": if (row === 0 || rows.length < 1) return null; rows.splice(row - 1, 1); row = Math.min(row, rows.length); break;
    case "colRight": head.splice(col + 1, 0, "Column " + (n + 1)); al.splice(col + 1, 0, "left"); rows.forEach(function (r) { r.splice(col + 1, 0, ""); }); col = col + 1; break;
    case "colLeft": head.splice(col, 0, "Column " + (n + 1)); al.splice(col, 0, "left"); rows.forEach(function (r) { r.splice(col, 0, ""); }); break;
    case "colDel": if (n < 2) return null; head.splice(col, 1); al.splice(col, 1); rows.forEach(function (r) { r.splice(col, 1); }); col = Math.min(col, head.length - 1); break;
    case "alignLeft": al[col] = "left"; break;
    case "alignCenter": al[col] = "center"; break;
    case "alignRight": al[col] = "right"; break;
    case "moveColLeft": if (col < 1) return null; [head, al].concat(rows).forEach(function (r) { var x = r[col]; r[col] = r[col - 1]; r[col - 1] = x; }); col--; break;
    case "moveColRight": if (col > n - 2) return null; [head, al].concat(rows).forEach(function (r) { var x = r[col]; r[col] = r[col + 1]; r[col + 1] = x; }); col++; break;
    case "moveRowUp": if (row < 2) return null; var u = rows[row - 1]; rows[row - 1] = rows[row - 2]; rows[row - 2] = u; row--; break;
    case "moveRowDown": if (row < 1 || row > rows.length - 1) return null; var d = rows[row - 1]; rows[row - 1] = rows[row]; rows[row] = d; row++; break;
    case "tidy": break;
    default: return null;
    }
    return { head: head, rows: rows, align: al, row: row, col: col };
}
// Tab / Shift+Tab: the next / previous cell; Tab past the last cell adds a row
function tableStep(t, dir) {
    var n = t.head.length, row = t.row, col = t.col + dir;
    var res = { head: t.head, rows: t.rows.map(function (r) { return r.slice(); }), align: t.align };
    if (col >= n) { col = 0; row++; }
    if (col < 0) { col = n - 1; row--; }
    if (row < 0) { row = 0; col = 0; }
    if (row > t.rows.length) { res.rows.push(t.head.map(function () { return ""; })); }
    res.row = row; res.col = col;
    return res;
}
