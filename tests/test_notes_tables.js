// node tests/test_notes_tables.js — NotesModel.js table helpers
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../NotesModel.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
const eq = (a, b, m) => { if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); process.exit(1); } };
const t0 = ctx.tableNew(3, 3);
const note = "Title\n\n" + t0 + "\n\nafter";
let pos = note.indexOf("Column 2");
let t = ctx.tableFind(note, pos);
eq([t.row, t.col, t.head.length, t.rows.length], [0, 1, 3, 2], "find header cell");
eq(ctx.tableFind(note, note.indexOf("after")), null, "outside");
let r = ctx.tableApply(t, "rowBelow"); eq(r.rows.length, 3, "rowBelow"); eq(r.row, 1, "caret row");
r = ctx.tableApply(t, "colRight"); eq(r.head.length, 4, "colRight"); eq(r.col, 2, "caret col");
r = ctx.tableApply(t, "colDel"); eq(r.head, ["Column 1", "Column 3"], "colDel");
r = ctx.tableApply({ head: ["a", "b"], rows: [["1", "2"]], align: ["left", "left"], row: 1, col: 0 }, "alignRight");
let txt = ctx.tableFormat(r.head, r.rows, r.align); eq(txt.split("\n")[1], "| --: | --- |".replace("--:", "--:"), "align right sep");
let p = ctx.tableCellPos(r.head, r.rows, r.align, 1, 1);
eq(txt.substring(p.start, p.end), "2", "cellPos");
// pipes
const e = ctx.tableFormat(["x"], [["a|b"]], ["left"]); eq(e, "| x    |\n| ---- |\n| a\\|b |", "escape");
eq(ctx.tableCells("| a\\|b | c |"), ["a|b", "c"], "cells");
const blk = ctx.blocksOf("T\n\n| a | b |\n|:-:|--:|\n| 1 | 2 |\n");
eq(blk.filter(b => b.type === "table")[0].align, ["center", "right"], "block align");
// tab walk adds a row at the end
let tt = ctx.tableFind(ctx.tableFormat(["a", "b"], [["1", "2"]], ["left", "left"]), 1e6);
let s = ctx.tableStep({ head: ["a", "b"], rows: [["1", "2"]], align: ["left", "left"], row: 1, col: 1 }, 1);
eq([s.row, s.col, s.rows.length], [2, 0, 2], "tab adds row");
console.log("ok");
