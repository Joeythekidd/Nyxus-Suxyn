// StickyModel - the Sticky widget's note document: parse, write, edit. Pure functions, no QML, no I/O,
// so the widget host (Widgets.qml), the off-screen harness and a node test all run the very same code.
//
// THE FILE (~/.local/state/nyxus/sticky.txt) is the plain text file the owner already has, unchanged:
//     - [ ] Order thermal paste @2026-12-02 !pin     a thing to do, open        (`- [x]` = done)
//     - A line with no box is a plain note
//     @YYYY-MM-DD  a due day (the calendar marks it)      !pin  pinned, stays at the top
// Anything not in that shape is kept as a plain row. Nothing is dropped on load.
//
// TWO ADDITIVE LINE TYPES (new 2026-11-29; a file that has neither is read and written byte-for-byte as
// before):
//     ## Work         starts another note ("page"). Lines before the first ## belong to the first note.
//     ### Fan fixes   a heading inside a note: groups the lines under it and counts its boxes.
// A reader that does not know them (the pre-2026-11-29 host) shows them as ordinary plain rows and loses
// nothing; this reader also accepts them behind a "- " bullet, which is what that older host writes back.
//
// DOCUMENT: { pages: [name, ...], items: [{ text, done, due, pin, task, head, page }, ...] }
// pages[0] may be "" (the unnamed first note, written with no header). `items` stays grouped by page.
.pragma library

var DEFAULT_NAME = "Sticky";
var NAME_MAX = 24;

function pad(n) { return (n < 10 ? "0" : "") + n; }
function iso(d) { return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()); }
function fromIso(s) { var p = s.split("-"); return new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10)); }
function day0(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()); }
function daysTo(due, now) { return Math.round((fromIso(due).getTime() - day0(now).getTime()) / 86400000); }

function mk(text, o) {
    o = o || {};
    return { text: text, done: o.done === true, due: o.due || "", pin: o.pin === true, task: o.task === true,
             head: o.head === true, page: o.page || 0 };
}
function clone(it) { return { text: it.text, done: it.done, due: it.due, pin: it.pin, task: it.task, head: it.head, page: it.page }; }
function copy(doc) { return { pages: doc.pages.slice(), items: doc.items.map(clone) }; }
function empty() { return { pages: [""], items: [] }; }

// A note's name: one line, no leading #, trimmed, shortened. "" stays "".
function cleanName(s) {
    var t = String(s || "").replace(/\s+/g, " ").replace(/^[#\s]+/, "").trim();
    return t.length > NAME_MAX ? t.slice(0, NAME_MAX).replace(/\s+$/, "") : t;
}
function nameAt(doc, p) { var n = doc.pages[p]; return (n === undefined || n === "") ? DEFAULT_NAME : n; }
function pageIndex(doc, name) {
    for (var i = 0; i < doc.pages.length; i++)
        if (doc.pages[i].toLowerCase() === String(name).toLowerCase()) return i;
    return -1;
}
// a name nobody else has: "Work" -> "Work 2" -> "Work 3"
function uniqueName(doc, name, except) {
    var base = cleanName(name) || DEFAULT_NAME, n = base, k = 2;
    for (;;) {
        var at = -1;
        for (var i = 0; i < doc.pages.length; i++)
            if (i !== except && nameAt(doc, i).toLowerCase() === n.toLowerCase()) { at = i; break; }
        if (at < 0) return n;
        n = base.slice(0, NAME_MAX - String(k).length - 1) + " " + k; k++;
    }
}
// text typed into a note line must never read back as a note or heading marker
function cleanText(t) { return String(t || "").replace(/\s+/g, " ").replace(/^#{2,}\s+/, "").trim(); }

var RE_PAGE = /^\s*(?:[-*]\s+)?##(?!#)\s+(\S.*?)\s*$/;
var RE_HEAD = /^\s*(?:[-*]\s+)?###\s+(\S.*?)\s*$/;

function parse(text) {
    var doc = empty(), cur = 0, lines = String(text || "").split("\n");
    for (var i = 0; i < lines.length; i++) {
        var ln = lines[i].replace(/\s+$/, "");
        if (ln.trim() === "") continue;
        var hp = ln.match(RE_PAGE);
        if (hp) {
            var nm = cleanName(hp[1]);
            if (nm !== "") {
                var at = pageIndex(doc, nm);
                if (at >= 0) cur = at;                       // same name again: the same note, nothing lost
                else if (doc.pages.length === 1 && doc.pages[0] === "" && doc.items.length === 0) { doc.pages[0] = nm; cur = 0; }
                else { doc.pages.push(nm); cur = doc.pages.length - 1; }
                continue;
            }
        }
        var hh = ln.match(RE_HEAD);
        if (hh) { var ht = cleanText(hh[1]); if (ht !== "") { doc.items.push(mk(ht, { head: true, page: cur })); continue; } }
        var it = mk("", { page: cur });
        var m = ln.match(/^\s*[-*]\s*\[( |x|X)\]\s*(.*)$/);
        if (m) { it.task = true; it.done = m[1] !== " "; ln = m[2]; }
        else { var b = ln.match(/^\s*[-*]\s+(.*)$/); if (b) ln = b[1]; }
        var d = ln.match(/(?:^|\s)@(\d{4}-\d{2}-\d{2})(?=\s|$)/);
        if (d) { it.due = d[1]; ln = ln.replace(d[0], " "); }
        if (/(?:^|\s)!pin(?=\s|$)/.test(ln)) { it.pin = true; ln = ln.replace(/(?:^|\s)!pin(?=\s|$)/, " "); }
        it.text = ln.replace(/\s+/g, " ").trim();
        if (it.text !== "") doc.items.push(it);
    }
    return normalize(doc);
}

// stable group by page; an empty unnamed first note beside others gets its name so the file keeps it
function normalize(doc) {
    var out = { pages: doc.pages.slice(), items: [] };
    for (var p = 0; p < out.pages.length; p++)
        for (var i = 0; i < doc.items.length; i++) if (doc.items[i].page === p) out.items.push(clone(doc.items[i]));
    for (var q = 1; q < out.pages.length; q++) if (out.pages[q] === "") out.pages[q] = uniqueName(out, DEFAULT_NAME, q);   // "" is only legal first
    if (out.pages.length > 1 && out.pages[0] === "") {
        var used = false;
        for (var k = 0; k < out.items.length; k++) if (out.items[k].page === 0) { used = true; break; }
        if (!used) out.pages[0] = uniqueName(out, DEFAULT_NAME, 0);
    }
    return out;
}

function lineOf(it) {
    if (it.head) return "### " + it.text + "\n";
    return "- " + (it.task ? (it.done ? "[x] " : "[ ] ") : "") + it.text
         + (it.due ? " @" + it.due : "") + (it.pin ? " !pin" : "") + "\n";
}
function serialize(doc) {
    var d = normalize(doc), s = "";
    for (var p = 0; p < d.pages.length; p++) {
        if (d.pages[p] !== "") s += "## " + d.pages[p] + "\n";
        for (var i = 0; i < d.items.length; i++) if (d.items[i].page === p) s += lineOf(d.items[i]);
    }
    return s;
}

// ── quick add: "Call the vet @fri !"  /  "# Fan fixes"  /  "- a plain note" ───────────────────────────
//   @today @tomorrow @mon..@sun @12/4 @2026-12-04      ! or !pin
// returns null for nothing to add
function quick(s, now, page) {
    var t = String(s || "").trim();
    if (t === "") return null;
    var hd = t.match(/^#+\s*(.*)$/);
    if (hd) { var h = cleanText(hd[1]); return h === "" ? null : mk(h, { head: true, page: page }); }
    var it = mk("", { task: true, page: page });
    var pl = t.match(/^[-*]\s+(.*)$/);
    if (pl) { it.task = false; t = pl[1]; }
    var words = t.split(/\s+/), keep = [];
    var names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];
    for (var i = 0; i < words.length; i++) {
        var w = words[i], lw = w.toLowerCase();
        if (lw === "!" || lw === "!pin") { it.pin = true; continue; }
        if (lw.charAt(0) === "@" && lw.length > 1) {
            var k = lw.slice(1), dt = null, md = k.match(/^(\d{1,2})\/(\d{1,2})(?:\/(\d{4}))?$/);
            if (k === "today") dt = now;
            else if (k === "tomorrow" || k === "tmrw") dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
            else if (names.indexOf(k.slice(0, 3)) >= 0) {
                var add = (names.indexOf(k.slice(0, 3)) - now.getDay() + 7) % 7;
                dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + (add === 0 ? 7 : add));
            } else if (/^\d{4}-\d{2}-\d{2}$/.test(k)) dt = fromIso(k);
            else if (md) {
                dt = new Date(md[3] ? parseInt(md[3], 10) : now.getFullYear(), parseInt(md[1], 10) - 1, parseInt(md[2], 10));
                if (!md[3] && dt.getTime() < day0(now).getTime()) dt.setFullYear(dt.getFullYear() + 1);
            }
            if (dt && !isNaN(dt.getTime())) { it.due = iso(dt); continue; }
        }
        keep.push(w);
    }
    it.text = cleanText(keep.join(" "));
    return it.text === "" ? null : it;
}
// the text an edit box starts with: the line as you would type it, so what you see is what is kept
function editText(it) {
    if (it.head) return "# " + it.text;
    return (it.task ? "" : "- ") + it.text + (it.due ? " @" + it.due : "") + (it.pin ? " !pin" : "");
}

// ── operations: each returns a NEW document ───────────────────────────────────────────────────────────
function add(doc, it) {
    var d = copy(doc), last = -1;
    for (var i = 0; i < d.items.length; i++) if (d.items[i].page === it.page) last = i;
    d.items.splice(last + 1, 0, clone(it));
    return normalize(d);
}
function patch(doc, i, f) {
    if (i < 0 || i >= doc.items.length) return doc;
    var d = copy(doc); f(d.items[i]); return normalize(d);
}
function toggle(doc, i) { return patch(doc, i, function (it) { if (!it.head) { it.task = true; it.done = !it.done; } }); }
function togglePin(doc, i) { return patch(doc, i, function (it) { if (!it.head) it.pin = !it.pin; }); }
function setTask(doc, i, task) { return patch(doc, i, function (it) { if (!it.head) { it.task = task; if (!task) it.done = false; } }); }
// none -> today -> tomorrow -> a week out -> none
function cycleDue(doc, i, now) {
    var t0 = iso(now), t1 = iso(new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1));
    var t7 = iso(new Date(now.getFullYear(), now.getMonth(), now.getDate() + 7));
    return patch(doc, i, function (it) { if (!it.head) it.due = it.due === "" ? t0 : it.due === t0 ? t1 : it.due === t1 ? t7 : ""; });
}
function setDue(doc, i, due) { return patch(doc, i, function (it) { if (!it.head) it.due = due; }); }
// replace a line with what was typed (text, @day and ! parsed the same way as a new line)
function edit(doc, i, s, now) {
    if (i < 0 || i >= doc.items.length) return doc;
    var old = doc.items[i], q = quick(old.head ? "# " + s.replace(/^#+\s*/, "") : s, now, old.page);
    if (!q) return doc;
    return patch(doc, i, function (it) {
        it.text = q.text;
        if (!it.head) { it.due = q.due; it.pin = q.pin; if (/^\s*[-*]\s+/.test(s)) { it.task = false; it.done = false; } else if (!it.task) { it.task = true; } }
    });
}
function remove(doc, i) {
    if (i < 0 || i >= doc.items.length) return doc;
    var d = copy(doc); d.items.splice(i, 1); return normalize(d);
}
function clearDone(doc, page) {
    var d = copy(doc), keep = [];
    for (var i = 0; i < d.items.length; i++) { var it = d.items[i]; if (!(it.done && (page < 0 || it.page === page))) keep.push(it); }
    d.items = keep; return normalize(d);
}
function moveToPage(doc, i, page) {
    if (i < 0 || i >= doc.items.length || page < 0 || page >= doc.pages.length) return doc;
    var d = copy(doc), it = d.items.splice(i, 1)[0];
    it.page = page; d.items.push(it);
    return normalize(d);
}

// notes (pages)
function pageAdd(doc, name) {
    var d = copy(doc);
    d.pages.push(uniqueName(d, name || newName(d)));
    return { doc: normalize(d), page: d.pages.length - 1 };
}
function newName(doc) { return "Note " + (doc.pages.length + 1); }
function pageRename(doc, p, name) {
    var nm = cleanName(name);
    if (p < 0 || p >= doc.pages.length || nm === "") return doc;
    var d = copy(doc); d.pages[p] = uniqueName(d, nm, p); return normalize(d);
}
// deleting the only note empties it instead
function pageRemove(doc, p) {
    if (p < 0 || p >= doc.pages.length) return { doc: doc, page: 0 };
    if (doc.pages.length === 1) {
        var e = copy(doc); e.items = []; return { doc: e, page: 0 };
    }
    var d = copy(doc), keep = [];
    for (var i = 0; i < d.items.length; i++) {
        var it = d.items[i];
        if (it.page === p) continue;
        if (it.page > p) it.page--;
        keep.push(it);
    }
    d.items = keep; d.pages.splice(p, 1);
    return { doc: normalize(d), page: Math.min(p, d.pages.length - 1) };
}
function pageMove(doc, p, delta) {
    var q = p + delta;
    if (p < 0 || q < 0 || p >= doc.pages.length || q >= doc.pages.length) return { doc: doc, page: p };
    var d = copy(doc), nm = d.pages[p];
    d.pages[p] = d.pages[q]; d.pages[q] = nm;
    for (var i = 0; i < d.items.length; i++) { if (d.items[i].page === p) d.items[i].page = q; else if (d.items[i].page === q) d.items[i].page = p; }
    return { doc: normalize(d), page: q };
}

// ── what a note shows ─────────────────────────────────────────────────────────────────────────────────
// Rows of one note: a heading starts a section; inside a section pinned first, then open (dated first,
// soonest first), then done; ties keep the order the file has. Each row carries `idx` (its place in
// doc.items), and canUp/canDown: whether a line of the same kind sits above/below it to swap with.
function rank(it) { return it.done ? 2 : (it.pin ? 0 : 1); }
function rows(doc, page, showDone) {
    var its = doc.items, secs = [{ head: -1, idx: [] }];
    for (var i = 0; i < its.length; i++) {
        if (its[i].page !== page) continue;
        if (its[i].head) { secs.push({ head: i, idx: [] }); continue; }
        if (showDone || !its[i].done) secs[secs.length - 1].idx.push(i);
    }
    var out = [];
    for (var s = 0; s < secs.length; s++) {
        var sec = secs[s], tot = 0, dn = 0;
        // a section's own count is over every line in it, whether or not finished ones are hidden
        var j = sec.head >= 0 ? sec.head + 1 : -1;
        if (sec.head < 0) j = firstOfPage(its, page);
        for (; j >= 0 && j < its.length && its[j].page === page && !its[j].head; j++) if (its[j].task) { tot++; if (its[j].done) dn++; }
        sec.idx.sort(function (a, b) {
            var ra = rank(its[a]), rb = rank(its[b]);
            if (ra !== rb) return ra - rb;
            var da = its[a].due || "9999", db = its[b].due || "9999";
            if (da !== db) return da < db ? -1 : 1;
            return a - b;
        });
        if (sec.head >= 0) out.push({ idx: sec.head, head: true, text: its[sec.head].text, secTotal: tot, secDone: dn });
        for (var k = 0; k < sec.idx.length; k++) {
            var it = its[sec.idx[k]];
            var prev = k > 0 ? its[sec.idx[k - 1]] : null, next = k + 1 < sec.idx.length ? its[sec.idx[k + 1]] : null;
            out.push({ idx: sec.idx[k], head: false, text: it.text, done: it.done, task: it.task, pin: it.pin, due: it.due,
                       canUp: sameGroup(prev, it), canDown: sameGroup(next, it), sec: s });
        }
    }
    return out;
}
function sameGroup(o, it) { return o !== null && rank(o) === rank(it) && (o.due || "") === (it.due || ""); }
function firstOfPage(its, page) {
    for (var i = 0; i < its.length; i++) if (its[i].page === page) return its[i].head ? -1 : i;
    return -1;
}
// swap a line with its neighbour of the same kind (what the row order can show) in file order
function shift(doc, i, delta, showDone) {
    if (i < 0 || i >= doc.items.length) return doc;
    var pg = doc.items[i].page, r = rows(doc, pg, true), at = -1;
    for (var k = 0; k < r.length; k++) if (r[k].idx === i) { at = k; break; }
    var nb = at + delta;
    if (at < 0 || nb < 0 || nb >= r.length || r[nb].head) return doc;
    var a = doc.items[i], b = doc.items[r[nb].idx];
    if (rank(a) !== rank(b) || (a.due || "") !== (b.due || "")) return doc;
    var d = copy(doc), j = r[nb].idx, t = d.items[i];
    d.items[i] = d.items[j]; d.items[j] = t;
    return normalize(d);
}
function pageCounts(doc, p) {
    var open = 0, done = 0, tasks = 0, lines = 0;
    for (var i = 0; i < doc.items.length; i++) {
        var it = doc.items[i];
        if (it.page !== p || it.head) continue;
        lines++;
        if (it.done) done++; else open++;
        if (it.task) tasks++;
    }
    return { open: open, done: done, tasks: tasks, lines: lines };
}
// every task (done or not) of a note, for the progress bar
function progress(doc, p) {
    var t = 0, d = 0;
    for (var i = 0; i < doc.items.length; i++) { var it = doc.items[i]; if (it.page === p && it.task) { t++; if (it.done) d++; } }
    return { total: t, done: d };
}
// what "Copy note" puts on the clipboard: this note as the file would have it, without the header
function noteText(doc, p) {
    var s = "";
    for (var i = 0; i < doc.items.length; i++) if (doc.items[i].page === p) s += lineOf(doc.items[i]);
    return s.trim();
}
