// node tests/test_files_match.js — files/FiMatch.js: what "Select matching…" (Ctrl+S) selects (app-files deep 12-05)
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../files/FiMatch.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0, n = 0;
const eq = (a, b, m) => { n++; if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };
const names = ["alpha.txt", "Beta.TXT", "photo 1.jpg", "photo 2.JPG", "notes.md", "Q3 report.pdf", "a.b.c",
               "two\nlines.txt", "x(1).txt", "[draft].doc", "readme", ".hidden.txt"];
const pick = (p) => Array.from(ctx.matchIndexes(names, p)).map((i) => names[i]);
eq(pick("*.txt"), ["alpha.txt", "Beta.TXT", "two\nlines.txt", "x(1).txt", ".hidden.txt"], "*.txt, case ignored, newline name");
eq(pick("*.jpg; *.md"), ["photo 1.jpg", "photo 2.JPG", "notes.md"], "two patterns, semicolon");
eq(pick("*.jpg,*.md"), ["photo 1.jpg", "photo 2.JPG", "notes.md"], "two patterns, comma");
eq(pick("photo ?.jpg"), ["photo 1.jpg", "photo 2.JPG"], "a space is part of the name");
eq(pick("photo?? .jpg").length >= 0, true, "never throws");
eq(pick("report"), ["Q3 report.pdf"], "no wildcard = contains");
eq(pick("a.b.c"), ["a.b.c"], "dots are literal");
eq(pick("a?b?c"), ["a.b.c"], "? one char");
eq(pick("x(1).txt"), ["x(1).txt"], "parens literal");
eq(pick("[[]draft].doc"), ["[draft].doc"], "bracket class with [");
eq(pick("[ab]*"), ["alpha.txt", "Beta.TXT", "a.b.c"], "class");
eq(pick("[!ab]*.txt"), ["two\nlines.txt", "x(1).txt", ".hidden.txt"], "negated class");
eq(pick("["), [], "lone [ is literal, no crash");
eq(pick(".*"), [".hidden.txt"], "regex text is literal: .* = starts with a dot");
eq(pick("^a|b$"), [], "regex syntax never runs");
eq(pick(""), [], "empty selects nothing");
eq(pick("   "), [], "blank selects nothing");
eq(pick("*"), names, "* everything");
console.log(fails ? `${fails} of ${n} FAILED` : `PASS ${n}`);
process.exit(fails ? 1 : 0);
