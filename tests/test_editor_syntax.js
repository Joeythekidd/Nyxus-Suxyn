// node tests/test_editor_syntax.js — EditorSyntax.js: language detection, multi-line states, tab expansion, escaping.
const fs = require("fs"), path = require("path"), vm = require("vm");
const src = fs.readFileSync(path.join(__dirname, "..", "EditorSyntax.js"), "utf8").replace(".pragma library", "");
const S = {}; vm.runInNewContext(src + "\nthis.out={LANGS,langFor,step,html,commentMark,expand,scan,blockMarks,safeMarkdown};", S);
const E = S.out; let fail = 0, n = 0;
function eq(a, b, what) { n++; if (JSON.stringify(a) !== JSON.stringify(b)) { fail++; console.log("FAIL", what, "got", JSON.stringify(a), "want", JSON.stringify(b)); } }
const pal = new Proxy({}, { get: (_, k) => "C_" + String(k) });
eq(E.langFor("/x/a.py", ""), "py", "ext py"); eq(E.langFor("/x/A.JSON", ""), "json", "ext upper");
eq(E.langFor("/x/run", "#!/usr/bin/env python3"), "py", "shebang py"); eq(E.langFor("/x/run", "#!/bin/bash"), "sh", "shebang sh");
eq(E.langFor("/x/Makefile", ""), "sh", "makefile"); eq(E.langFor("/x/notes", "hello"), "plain", "plain");
eq(E.langFor("/x/Shell.qml", ""), "js", "qml->js"); eq(E.langFor("/x/a.svg", ""), "html", "svg->html");
eq(E.step('x = """start', "py", ""), 'q3"', "py triple open"); eq(E.step('end """ + 1', "py", 'q3"'), "", "py triple close");
eq(E.step("a /* b", "c", ""), "bc", "c block open"); eq(E.step("still", "c", "bc"), "bc", "c block stays"); eq(E.step("x */ y", "c", "bc"), "", "c block close");
eq(E.step("let s = `a", "js", ""), "tpl", "js template open"); eq(E.step("b` + 1", "js", "tpl"), "", "js template close");
eq(E.step("```py", "md", ""), "fence", "md fence open"); eq(E.step("```", "md", "fence"), "", "md fence close");
eq(E.step("<!-- a", "html", ""), "hc", "html comment open"); eq(E.step("b -->", "html", "hc"), "", "html comment close");
eq(E.expand("\ta\tbc", 4), "    a   bc", "tabs expand");
const h = E.html('if x < 3: print("a&b")  # hi', "py", "", pal, 4);
eq(/C_kw">if</.test(h), true, "py kw"); eq(/&lt;/.test(h), true, "escape <"); eq(/C_str">"a&amp;b"</.test(h), true, "py str + escape &");
eq(/C_com;font-style:italic"># hi/.test(h), true, "py comment"); eq(/C_fn">greet</.test(E.html("greet(1)", "py", "", pal, 4)), true, "py fn call"); eq(/C_type">print</.test(h), true, "py builtin"); eq(/C_num">3</.test(h), true, "py num");
const j = E.html('  "name": "x", "n": 4, "ok": true', "json", "", pal, 4);
eq(/C_key">"name"</.test(j), true, "json key"); eq(/C_str">"x"</.test(j), true, "json str"); eq(/C_type">true</.test(j), true, "json literal");
const sh = E.html('echo "$HOME" ${X} # c', "sh", "", pal, 4);
eq(/C_vari">\$\{X\}</.test(sh), true, "sh var"); eq(/C_com;font-style:italic"># c</.test(sh), true, "sh comment");
eq(/C_com/.test(E.html("a#b", "sh", "", pal, 4)), false, "sh # inside a word is not a comment");
eq(/C_tag">&lt;div</.test(E.html('<div class="a">x</div>', "html", "", pal, 4)), true, "html tag");
eq(/C_attr">class</.test(E.html('<div class="a">x</div>', "html", "", pal, 4)), true, "html attr");
eq(/C_head/.test(E.html("## Title", "md", "", pal, 4)), true, "md heading");
eq(/C_add/.test(E.html("+added", "diff", "", pal, 4)), true, "diff add");
eq(/C_key">name</.test(E.html("name = value # c", "ini", "", pal, 4)), true, "ini key");
eq(/C_kw">SELECT</.test(E.html("SELECT * FROM t", "sql", "", pal, 4)), true, "sql kw upper");
eq(E.commentMark("py"), "#", "comment py"); eq(E.commentMark("js"), "//", "comment js"); eq(E.commentMark("css"), "", "css no line comment");
// every token's text joined == the line (nothing dropped or doubled) for each fixture line in every language
const lines = ['def f(a, b=2): return a+b  # x', 'const s = `x ${y}` // c', 'int main() { return 0; } /* e */', '<a href="x">y</a> &amp;', 'key: value # c', '- [x] **done** `code`', "fn main() { let x: i32 = 'a'; }", "  \t mixed\ttabs"];
for (const L of E.LANGS) for (const ln of lines) { const r = E.scan(ln, L.id, ""); eq(r.toks.map(t => t[1]).join(""), ln, "lossless " + L.id + " " + ln.slice(0, 12)); }
// Q-039f D1: the Markdown preview never passes raw HTML or a picture through (no remote fetch, no foreign markup)
const SM = E.safeMarkdown;
eq(SM('Hi <img src="http://127.0.0.1:1/x.png"> there'), 'Hi &lt;img src="http://127.0.0.1:1/x.png"> there', "md raw img tag -> text");
eq(SM("![pixel](http://127.0.0.1:1/p.png)"), "&#33;[pixel](http://127.0.0.1:1/p.png)", "md picture -> link");
eq(SM("![a][r]\n\n[r]: http://x/y.png"), "&#33;[a][r]\n\n[r]: http://x/y.png", "md reference picture -> link");
eq(SM("\\<b>bold</b>"), "\\&lt;b>bold&lt;/b>", "md backslash before < stays text");
eq(SM("<font color=red><b>RED</b></font>"), "&lt;font color=red>&lt;b>RED&lt;/b>&lt;/font>", "md font/bold tags -> text");
eq(SM("use `a<b` and ``x ` <y>`` here <i>"), "use `a<b` and ``x ` <y>`` here &lt;i>", "md code spans untouched, rest escaped");
eq(SM("```html\n<img src=x>\n```\n<img src=y>"), "```html\n<img src=x>\n```\n&lt;img src=y>", "md fenced block untouched, after it escaped");
eq(SM("~~~~\n<b>\n~~~\n<b>\n~~~~\n<i>"), "~~~~\n<b>\n~~~\n<b>\n~~~~\n&lt;i>", "md shorter closing fence does not close");
eq(SM("# Title\n\n**bold** [link](https://example.org) - item"), "# Title\n\n**bold** [link](https://example.org) - item", "md ordinary markdown unchanged");
eq(SM(""), "", "md empty");
console.log(fail ? `editor-syntax: ${fail}/${n} FAILED` : `editor-syntax: ${n} checks PASS`); process.exit(fail ? 1 : 0);
