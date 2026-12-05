// EditorSyntax.js — the Text Editor's highlighter (Q-039a, 2026-12-04). Pure functions, no QML types.
//
//   LANGS                          the languages the editor knows (id, label, extensions, comment marks)
//   langFor(path, firstLine)       a language id from the file name, then the #! line, else "plain"
//   step(line, lang, state)        the state at the END of a line, from the state at its start
//                                  (block comments, triple-quoted strings, template strings, fences)
//   html(line, lang, state, pal, tabW)
//                                  one line as rich text: one <span> per token, tabs expanded to the
//                                  next tab stop with spaces (the editor sets the same tab stops, so
//                                  the coloured copy sits exactly under the text being edited)
//   commentMark(lang)              what Ctrl+/ puts at the start of a line ("" = no line comments)
//   expand(line, tabW)             the line with tabs expanded (columns as shown)
//
// pal is { plain, kw, type, str, num, com, fn, op, tag, attr, key, head, emph, add, del, meta, vari }
// — the editor fills it from Theme tokens, so the code colours follow the one look.
.pragma library

var LANGS = [
    { id: "plain", label: "Plain text", exts: ["txt", "text", "log", "nfo", ""] },
    { id: "py", label: "Python", exts: ["py", "pyw", "pyi"], line: "#", sheb: /python/ },
    { id: "js", label: "JavaScript", exts: ["js", "mjs", "cjs", "jsx", "ts", "tsx", "qml"], line: "//", block: ["/*", "*/"] },
    { id: "json", label: "JSON", exts: ["json", "jsonc", "geojson", "webmanifest"] },
    { id: "sh", label: "Shell", exts: ["sh", "bash", "zsh", "ksh", "bashrc", "profile", "zshrc"], line: "#", sheb: /\b(ba|z|k|da)?sh\b/ },
    { id: "c", label: "C / C++", exts: ["c", "h", "cc", "cpp", "cxx", "hpp", "hh", "ino", "java", "cs", "glsl", "frag", "vert"], line: "//", block: ["/*", "*/"] },
    { id: "rust", label: "Rust", exts: ["rs"], line: "//", block: ["/*", "*/"] },
    { id: "go", label: "Go", exts: ["go"], line: "//", block: ["/*", "*/"] },
    { id: "css", label: "CSS", exts: ["css", "scss", "less", "qss"], block: ["/*", "*/"] },
    { id: "html", label: "HTML / XML", exts: ["html", "htm", "xhtml", "xml", "svg", "ui", "plist", "opf", "ncx", "qrc"], block: ["<!--", "-->"] },
    { id: "md", label: "Markdown", exts: ["md", "markdown", "mdown", "mkd"] },
    { id: "ini", label: "INI / TOML / Config", exts: ["ini", "conf", "cfg", "toml", "desktop", "service", "timer", "socket", "properties", "env"], line: "#" },
    { id: "yaml", label: "YAML", exts: ["yaml", "yml"], line: "#" },
    { id: "lua", label: "Lua", exts: ["lua"], line: "--", sheb: /lua/ },
    { id: "sql", label: "SQL", exts: ["sql"], line: "--", block: ["/*", "*/"] },
    { id: "diff", label: "Diff / Patch", exts: ["diff", "patch"] }
];

var KW = {
    py: "and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield match case",
    pyT: "None True False self cls int str float bool list dict set tuple bytes object print len range open super isinstance Exception",
    js: "async await break case catch class const continue debugger default delete do else export extends finally for function if import in instanceof let new of return static super switch this throw try typeof var void while with yield from as get set interface type enum implements readonly property signal alias required pragma",
    jsT: "null undefined true false NaN Infinity console Math JSON Object Array String Number Promise Map Set Date RegExp Error window document Qt parent",
    sh: "if then else elif fi for while until do done case esac in function select return exit break continue local export readonly unset set shift source alias declare typeset trap eval exec",
    shT: "echo printf cd test read true false grep sed awk find xargs cat mkdir rm cp mv ls chmod chown sudo kill sleep wait",
    c: "auto break case char const continue default do double else enum extern float for goto if inline int long register restrict return short signed sizeof static struct switch typedef union unsigned void volatile while class namespace template typename public private protected virtual override new delete using try catch throw this operator friend constexpr nullptr bool true false import package extends implements final abstract interface",
    cT: "size_t uint8_t uint16_t uint32_t uint64_t int8_t int16_t int32_t int64_t std string vector map NULL String Integer Object System printf malloc free",
    rust: "as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait type unsafe use where while",
    rustT: "true false Some None Ok Err Option Result Vec String Box i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f32 f64 bool char str println",
    go: "break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var",
    goT: "true false nil iota int int8 int16 int32 int64 uint uint8 uint16 uint32 uint64 float32 float64 string bool byte rune error make new len cap append panic recover fmt",
    lua: "and break do else elseif end for function goto if in local not or repeat return then until while",
    luaT: "nil true false self print require pairs ipairs table string math",
    sql: "select from where and or not insert into values update set delete create table index view drop alter add primary key foreign references join left right inner outer on group by order having limit offset as distinct union all case when then else end begin commit rollback null is in like between exists",
    sqlT: "integer int text varchar char real float double boolean date timestamp blob count sum avg min max",
    css: "important media import keyframes font-face supports charset",
    json: "",
    jsonT: "true false null",
    yamlT: "true false null yes no on off ~",
    iniT: "true false yes no on off"
};
var _sets = {};
function _set(name) {
    if (_sets[name]) return _sets[name];
    var o = {}, w = (KW[name] || "").split(" ");
    for (var i = 0; i < w.length; i++) if (w[i]) o[w[i]] = true;
    return (_sets[name] = o);
}

function info(id) {
    for (var i = 0; i < LANGS.length; i++) if (LANGS[i].id === id) return LANGS[i];
    return LANGS[0];
}
function langFor(path, firstLine) {
    var name = String(path || "").split("/").pop();
    var low = name.toLowerCase();
    if (low === "makefile" || low === "dockerfile" || low === "pkgbuild" || low === ".bashrc" || low === ".zshrc" || low === ".profile") return "sh";
    var m = /\.([A-Za-z0-9_+-]+)$/.exec(name);
    var e = m ? m[1].toLowerCase() : "";
    if (e.length) for (var i = 0; i < LANGS.length; i++) if (LANGS[i].exts.indexOf(e) >= 0) return LANGS[i].id;
    var f = String(firstLine || "");
    if (f.slice(0, 2) === "#!") {
        for (var j = 0; j < LANGS.length; j++) if (LANGS[j].sheb && LANGS[j].sheb.test(f)) return LANGS[j].id;
        return "sh";
    }
    if (/^\s*[\{\[]/.test(f) && e === "") return "plain";
    if (/^\s*<\?xml|^\s*<!DOCTYPE|^\s*<html/i.test(f)) return "html";
    return "plain";
}
function commentMark(lang) { return info(lang).line || ""; }
function blockMarks(lang) { return info(lang).block || null; }

function expand(line, tabW) {
    if (line.indexOf("\t") < 0) return line;
    var out = "", col = 0;
    for (var i = 0; i < line.length; i++) {
        var c = line.charAt(i);
        if (c === "\t") { var n = tabW - (col % tabW); for (var k = 0; k < n; k++) out += " "; col += n; }
        else { out += c; col++; }
    }
    return out;
}
function _esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }

// ── the scanner: returns [[kind, text], ...] and the state at the end ──
// states: "" | "bc" (block comment) | "q3'" / 'q3"' (Python triple quotes) | "tpl" (JS template string)
//         | "fence" (Markdown code fence) | "hc" (HTML comment)
function scan(line, lang, state) {
    var toks = [], i = 0, n = line.length, st = state || "";
    function push(k, t) { if (t.length) toks.push([k, t]); }
    if (lang === "plain") { push("plain", line); return { toks: toks, state: "" }; }
    if (lang === "diff") {
        var k0 = /^(\+\+\+|---)/.test(line) ? "meta" : line.charAt(0) === "+" ? "add" : line.charAt(0) === "-" ? "del" : line.slice(0, 2) === "@@" ? "fn" : /^(diff|index) /.test(line) ? "meta" : "plain";
        push(k0, line); return { toks: toks, state: "" };
    }
    if (lang === "md") {
        if (st === "fence") { if (/^\s*(```|~~~)/.test(line)) { push("meta", line); return { toks: toks, state: "" }; } push("str", line); return { toks: toks, state: "fence" }; }
        if (/^\s*(```|~~~)/.test(line)) { push("meta", line); return { toks: toks, state: "fence" }; }
        if (/^#{1,6}\s/.test(line)) { push("head", line); return { toks: toks, state: "" }; }
        if (/^\s*>/.test(line)) { push("com", line); return { toks: toks, state: "" }; }
        var lm = /^(\s*)([-*+]|\d+[.)])(\s+)(\[[ xX]\])?/.exec(line);
        if (lm) { push("plain", lm[1]); push("kw", lm[2]); push("plain", lm[3]); if (lm[4]) push("type", lm[4]); i = lm[0].length; }
        while (i < n) {
            var rest = line.slice(i), mm;
            if ((mm = /^`[^`]*`/.exec(rest))) { push("str", mm[0]); i += mm[0].length; continue; }
            if ((mm = /^(\*\*|__)[^*_]+\1/.exec(rest))) { push("head", mm[0]); i += mm[0].length; continue; }
            if ((mm = /^(\*|_)[^*_\s][^*_]*\1/.exec(rest))) { push("emph", mm[0]); i += mm[0].length; continue; }
            if ((mm = /^!?\[[^\]]*\]\([^)]*\)/.exec(rest))) { push("fn", mm[0]); i += mm[0].length; continue; }
            push("plain", line.charAt(i)); i++;
        }
        return { toks: toks, state: "" };
    }
    if (lang === "html") {
        while (i < n) {
            if (st === "hc") {
                var e1 = line.indexOf("-->", i);
                if (e1 < 0) { push("com", line.slice(i)); return { toks: toks, state: "hc" }; }
                push("com", line.slice(i, e1 + 3)); i = e1 + 3; st = ""; continue;
            }
            var r = line.slice(i), m;
            if (r.slice(0, 4) === "<!--") { st = "hc"; continue; }
            if ((m = /^<\/?[A-Za-z][\w:.-]*/.exec(r)) || (m = /^<[!?][\w-]*/.exec(r))) {
                push("tag", m[0]); i += m[0].length;
                while (i < n) {
                    var r2 = line.slice(i), m2;
                    if ((m2 = /^\/?\?*>/.exec(r2))) { push("tag", m2[0]); i += m2[0].length; break; }
                    if ((m2 = /^[\w:.-]+(?==)/.exec(r2))) { push("attr", m2[0]); i += m2[0].length; continue; }
                    if ((m2 = /^("[^"]*"?|'[^']*'?)/.exec(r2))) { push("str", m2[0]); i += m2[0].length; continue; }
                    push("plain", line.charAt(i)); i++;
                }
                continue;
            }
            if ((m = /^&[#\w]+;/.exec(r))) { push("num", m[0]); i += m[0].length; continue; }
            push("plain", line.charAt(i)); i++;
        }
        return { toks: toks, state: st === "hc" ? "hc" : "" };
    }
    if (lang === "ini" || lang === "yaml") {
        var cm = /^\s*[#;]/.exec(line);
        if (cm) { push("com", line); return { toks: toks, state: "" }; }
        var sec = /^\s*\[[^\]]*\]\s*$/.exec(line);
        if (sec) { push("head", line); return { toks: toks, state: "" }; }
        var kv = lang === "ini" ? /^(\s*)([^=:\s][^=:]*?)(\s*[=:]\s*)(.*)$/.exec(line) : /^(\s*-?\s*)([^:#\s][^:#]*?)(\s*:\s+|\s*:$)(.*)$/.exec(line);
        if (kv) {
            push("plain", kv[1]); push("key", kv[2]); push("op", kv[3]);
            var v = kv[4], hash = v.search(/\s#/);
            var val = hash >= 0 ? v.slice(0, hash) : v, com = hash >= 0 ? v.slice(hash) : "";
            var vt = /^\s*("[^"]*"|'[^']*')\s*$/.test(val) ? "str" : /^\s*-?[0-9][0-9_.eE+-]*\s*$/.test(val) ? "num" : _set(lang === "ini" ? "iniT" : "yamlT")[val.trim().toLowerCase()] ? "type" : "plain";
            push(vt, val); push("com", com);
            return { toks: toks, state: "" };
        }
        if (lang === "yaml") { var li = /^(\s*-\s)(.*)$/.exec(line); if (li) { push("op", li[1]); push("plain", li[2]); return { toks: toks, state: "" }; } }
        push("plain", line); return { toks: toks, state: "" };
    }
    // ── the C-like / script family: py js json sh c rust go css lua sql ──
    var L = info(lang), kws = _set(lang), tys = _set(lang + "T");
    var lineCom = L.line || "", blk = L.block || null;
    if (lang === "json") { lineCom = "//"; blk = ["/*", "*/"]; }
    var first = true;
    while (i < n) {
        var c = line.charAt(i), rest2 = line.slice(i), mt;
        if (st === "bc") {
            var e2 = line.indexOf(blk ? blk[1] : "*/", i);
            if (e2 < 0) { push("com", rest2); return { toks: toks, state: "bc" }; }
            var el = (blk ? blk[1] : "*/").length;
            push("com", line.slice(i, e2 + el)); i = e2 + el; st = ""; continue;
        }
        if (st === "q3'" || st === 'q3"') {
            var q = st.charAt(2) + st.charAt(2) + st.charAt(2), e3 = line.indexOf(q, i);
            if (e3 < 0) { push("str", rest2); return { toks: toks, state: st }; }
            push("str", line.slice(i, e3 + 3)); i = e3 + 3; st = ""; continue;
        }
        if (st === "tpl") {
            var j0 = i;
            while (j0 < n && line.charAt(j0) !== "`") { if (line.charAt(j0) === "\\") j0++; j0++; }
            if (j0 >= n) { push("str", rest2); return { toks: toks, state: "tpl" }; }
            push("str", line.slice(i, j0 + 1)); i = j0 + 1; st = ""; continue;
        }
        if (first && i === 0 && rest2.slice(0, 2) === "#!") { push("meta", rest2); break; }
        first = false;
        if (lineCom && rest2.slice(0, lineCom.length) === lineCom && !(lang === "sh" && i > 0 && !/\s/.test(line.charAt(i - 1)))) { push("com", rest2); break; }
        if (blk && rest2.slice(0, blk[0].length) === blk[0]) { st = "bc"; continue; }
        if (lang === "c" && /^\s*#\s*\w+/.test(rest2) && line.slice(0, i).trim() === "") { var pm = /^\s*#\s*\w+/.exec(rest2)[0]; push("meta", pm); i += pm.length; continue; }
        if (lang === "py" && (rest2.slice(0, 3) === "'''" || rest2.slice(0, 3) === '"""')) { st = "q3" + c; push("str", c + c + c); i += 3; continue; }
        if (lang === "py" && c === "@" && line.slice(0, i).trim() === "") { var dm = /^@[\w.]+/.exec(rest2); if (dm) { push("meta", dm[0]); i += dm[0].length; continue; } }
        if (lang === "js" && c === "`") { st = "tpl"; push("str", "`"); i++; continue; }
        if (c === '"' || c === "'" || (lang === "go" && c === "`")) {
            if (lang === "rust" && c === "'" && /^'[A-Za-z_]\w*(?!')/.test(rest2) && !/^'.'/.test(rest2)) { var lt = /^'[A-Za-z_]\w*/.exec(rest2)[0]; push("type", lt); i += lt.length; continue; }
            var j = i + 1;
            while (j < n && line.charAt(j) !== c) { if (line.charAt(j) === "\\" && lang !== "sql") j++; j++; }
            var s = line.slice(i, Math.min(j + 1, n));
            // a JSON key is the string before a colon
            push(lang === "json" && /^\s*:/.test(line.slice(j + 1)) ? "key" : "str", s);
            i = Math.min(j + 1, n); continue;
        }
        if (lang === "sh" && c === "$") {
            if ((mt = /^\$(\{[^}]*\}|\([^)]*\)|[A-Za-z_][A-Za-z0-9_]*|[0-9@#?!*$-])/.exec(rest2))) { push("vari", mt[0]); i += mt[0].length; continue; }
        }
        if (lang === "css") {
            if ((mt = /^#[0-9a-fA-F]{3,8}\b/.exec(rest2))) { push("num", mt[0]); i += mt[0].length; continue; }
            if ((mt = /^[.#]?-?[A-Za-z_][\w-]*(?=\s*[{,:]?)/.exec(rest2))) {
                var after = line.slice(i + mt[0].length);
                var kind = /^\s*:(?!:)/.test(after) && /\{/.test(line.slice(0, i)) ? "key" : /^\s*:/.test(after) && !/\{/.test(line.slice(0, i)) ? "tag" : /\{|,\s*$/.test(after) || /^\s*\{/.test(after) ? "tag" : "plain";
                if (line.slice(0, i).indexOf("{") >= 0 || /^\s/.test(line)) kind = /^\s*:/.test(after) ? "key" : "plain";
                push(kind, mt[0]); i += mt[0].length; continue;
            }
            if (c === "@") { var at = /^@[\w-]+/.exec(rest2); if (at) { push("kw", at[0]); i += at[0].length; continue; } }
        }
        if (/[0-9]/.test(c) && (i === 0 || !/[A-Za-z_$]/.test(line.charAt(i - 1)))) {
            mt = /^(0[xX][0-9a-fA-F_]+|0[bB][01_]+|0[oO][0-7_]+|[0-9][0-9_]*(\.[0-9_]+)?([eE][+-]?[0-9]+)?)([A-Za-z%]*)/.exec(rest2);
            push("num", mt[0]); i += mt[0].length; continue;
        }
        if (/[A-Za-z_$]/.test(c) || (lang === "css" && c === "-")) {
            mt = /^[A-Za-z_$][A-Za-z0-9_$]*/.exec(rest2) || [c];
            var w = mt[0], wl = lang === "sql" ? w.toLowerCase() : w;
            if (kws[wl]) push("kw", w);
            else if (tys[wl]) push("type", w);
            else if (/^\s*\(/.test(line.slice(i + w.length)) || (lang === "rust" && line.charAt(i + w.length) === "!")) push("fn", w);
            else if (/^[A-Z][A-Za-z0-9]*$/.test(w) && w.length > 1 && lang !== "sql") push("type", w);
            else push("plain", w);
            i += w.length; continue;
        }
        if (/[=+\-*\/<>!&|%^~?:;,.{}\[\]()]/.test(c)) { push(/[{}\[\]()]/.test(c) ? "plain" : "op", c); i++; continue; }
        push("plain", c); i++;
    }
    return { toks: toks, state: st };
}

// Markdown preview of a file that may come from anyone (a mail attachment, a download). Qt's Markdown
// renderer passes raw HTML through and loads pictures, so `<img src=http://…>` or `![](http://…)` in a file
// would fetch from the internet the moment the preview opens (a read receipt) and draw foreign markup.
// Outside fenced code and `code spans`: every "<" becomes the entity (shown as text, never a tag) and a
// picture "![" becomes "!" + an ordinary link (the user can still click it to open it in the browser).
function safeMarkdown(md) {
    var lines = String(md || "").split("\n"), out = [], fence = "";
    for (var i = 0; i < lines.length; i++) {
        var ln = lines[i], m = /^ {0,3}(`{3,}|~{3,})/.exec(ln);
        if (fence) {
            if (m && m[1].charAt(0) === fence.charAt(0) && m[1].length >= fence.length && /^ {0,3}(`+|~+)\s*$/.test(ln)) fence = "";
            out.push(ln); continue;
        }
        if (m) { fence = m[1]; out.push(ln); continue; }
        out.push(_mdInlineSafe(ln));
    }
    return out.join("\n");
}
function _mdInlineSafe(ln) {
    var res = "", re = /(`+)(?:(?!\1)[\s\S])*?\1(?!`)/g, at = 0, m;
    while ((m = re.exec(ln)) !== null) {
        res += _mdTextSafe(ln.substring(at, m.index)) + m[0];
        at = m.index + m[0].length;
    }
    return res + _mdTextSafe(ln.substring(at));
}
function _mdTextSafe(t) { return t.replace(/</g, "&lt;").replace(/!\[/g, "&#33;["); }

function step(line, lang, state) { return scan(line, lang, state).state; }

function html(line, lang, state, pal, tabW) {
    var r = scan(line, lang, state), out = "", col = 0;
    for (var t = 0; t < r.toks.length; t++) {
        var k = r.toks[t][0], s = r.toks[t][1], ex = "";
        for (var i = 0; i < s.length; i++) {
            var c = s.charAt(i);
            if (c === "\t") { var nsp = tabW - (col % tabW); for (var q = 0; q < nsp; q++) ex += " "; col += nsp; }
            else { ex += c; col++; }
        }
        var colr = pal[k] || pal.plain;
        var style = "color:" + colr + (k === "com" || k === "emph" ? ";font-style:italic" : "") + (k === "head" || k === "kw" && lang === "md" ? ";font-weight:600" : "");
        out += '<span style="' + style + '">' + _esc(ex) + "</span>";
    }
    return out;
}
