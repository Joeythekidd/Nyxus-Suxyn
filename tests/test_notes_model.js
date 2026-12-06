// node tests/test_notes_model.js — NotesModel.js logic: tags, links, stats (word count), checklists, search, markdown blocks
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../NotesModel.js", "utf8").replace(/^\.pragma library/m, "");
const c = {}; vm.createContext(c); vm.runInContext(src, c);
let fails = 0;
const eq = (a, b, m) => { const ok = JSON.stringify(a) === JSON.stringify(b); console.log((ok ? "PASS " : "FAIL ") + m + (ok ? "" : "  got " + JSON.stringify(a) + " want " + JSON.stringify(b))); if (!ok) fails++; };
// tags
eq(c.tagsOf("# T\n#work and #Ideas/kites\n`#code`\n```\n#fenced\n```\nurl http://x/#frag #ff00aa"), ["work", "ideas/kites"], "tags: skips code, fences, urls, hex colours");
// links
eq(c.linksOf("see [[Beta]] and [[Gamma|g]]").map(l => l.target), ["Beta", "Gamma"], "wiki links");
// word count
const st = c.statsOf("# Title here\n\n- [ ] one two\n- [x] three\n> quote four\n");
eq([st.words, st.tasksOpen, st.tasksDone, st.lines], [7, 1, 1, 6], "stats: markers are not words, tasks counted");
eq(c.statsOf("").words, 0, "empty note = 0 words");
// checklist toggle: byte-exact + stale refusal
const t = "a\n- [ ] x\n- [x] y\n";
eq(c.toggleTask(t, 1, false), "a\n- [x] x\n- [x] y\n", "toggle open -> done changes only that line");
eq(c.toggleTask(t, 1, true), null, "toggle refuses when the line is not in the expected state");
eq(c.toggleTask(t, 0, false), null, "toggle refuses a non-task line");
eq(c.toggleTask(t, 9, false), null, "toggle refuses an out-of-range line");
// search
const mk = (name, body, extra) => c.enrich(Object.assign({ name, title: name, body, book: "Notes", mtime: 1, pinned: false, locked: false }, extra || {}));
const ns = [mk("Alpha", "kites #hobby\n- [ ] buy string"), mk("Beta", "taxes #money\n- [x] done", { book: "Work", pinned: true }), mk("Gamma", "kites and taxes")];
eq(c.search(ns, "kites").map(r => r.note.name).sort(), ["Alpha", "Gamma"], "search words");
eq(c.search(ns, "kites taxes").map(r => r.note.name), ["Gamma"], "search ANDs words");
eq(c.search(ns, "#hobby").map(r => r.note.name), ["Alpha"], "search by tag");
eq(c.search(ns, "in:work").map(r => r.note.name), ["Beta"], "search by folder");
eq(c.search(ns, "is:pinned").map(r => r.note.name), ["Beta"], "search pinned");
eq(c.search(ns, "is:open").map(r => r.note.name), ["Alpha"], "search open tasks");
eq(c.search(ns, "is:done").map(r => r.note.name), ["Beta"], "search all-done");
eq(c.search(ns, "\"and taxes\"").map(r => r.note.name), ["Gamma"], "search phrase");
eq(c.search(ns, "nothing-here").length, 0, "search no hit");
// markdown blocks exist for headings/lists/code
const b = c.blocksOf("# H\n\ntext **b**\n\n```\ncode\n```\n- a\n- b\n");
eq(b.length >= 4, true, "markdown -> blocks (" + b.length + ")");
eq(c.inlineHtml("<b>&", {}).indexOf("<b>"), -1, "inline html escapes raw tags");
process.exit(fails ? 1 : 0);
