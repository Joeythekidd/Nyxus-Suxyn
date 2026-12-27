// ScratchSyntax.js — the tiny highlighter + runner table behind the drop-down's
// Scratch & Scripts editor. Pure functions, no state, no QML types.
//   highlight(text, lang, pal) -> rich-text HTML (one <span> per token, newlines as <br>)
//   LANGS                      -> the languages the editor offers
//   ext(lang) / runner(lang)   -> file extension / interpreter binary (a fixed table; the
//                                 interpreter is NEVER taken from the text being edited)
.pragma library

var LANGS = [
    { value: "sh",  label: "sh",  ext: "sh",  bin: "bash"    },
    { value: "py",  label: "py",  ext: "py",  bin: "python3" },
    { value: "js",  label: "js",  ext: "js",  bin: "node"    },
    { value: "lua", label: "lua", ext: "lua", bin: "lua"     },
    { value: "txt", label: "txt", ext: "txt", bin: ""        }
];

function _l(lang) {
    for (var i = 0; i < LANGS.length; i++) if (LANGS[i].value === lang) return LANGS[i];
    return LANGS[0];
}
function ext(lang) { return _l(lang).ext; }
function runner(lang) { return _l(lang).bin; }
function langOfPath(p) {
    var m = /\.([A-Za-z0-9]+)$/.exec(String(p || ""));
    if (!m) return "";
    var e = m[1].toLowerCase();
    if (e === "bash" || e === "zsh") return "sh";
    if (e === "mjs" || e === "cjs") return "js";
    for (var i = 0; i < LANGS.length; i++) if (LANGS[i].ext === e) return LANGS[i].value;
    return "";
}

var KW = {
    sh:  "if then else elif fi for while until do done case esac in function select return exit break continue local export readonly unset set shift source alias echo cd test true false",
    py:  "and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield None True False print self",
    js:  "async await break case catch class const continue debugger default delete do else export extends finally for function if import in instanceof let new of return static super switch this throw try typeof var void while with yield null undefined true false console",
    lua: "and break do else elseif end false for function goto if in local nil not or repeat return then true until while print require"
};
var _sets = {};
function _set(lang) {
    if (_sets[lang]) return _sets[lang];
    var o = {}, w = (KW[lang] || "").split(" ");
    for (var i = 0; i < w.length; i++) if (w[i]) o[w[i]] = true;
    return (_sets[lang] = o);
}
function _esc(s) {
    return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/ /g, "&nbsp;").replace(/\t/g, "&nbsp;&nbsp;&nbsp;&nbsp;");
}
function _sp(col, s) { return '<span style="color:' + col + '">' + _esc(s) + "</span>"; }

// pal: { plain, kw, str, com, num, fn, op }
function highlight(text, lang, pal) {
    var src = String(text || ""), out = "";
    var lines = src.split("\n");
    var kws = _set(lang);
    var comRe = (lang === "js") ? /^\/\// : (lang === "lua") ? /^--/ : /^#/;
    for (var li = 0; li < lines.length; li++) {
        var ln = lines[li], i = 0, n = ln.length, row = "";
        if (li === 0 && ln.slice(0, 2) === "#!") { out += _sp(pal.com, ln); if (li < lines.length - 1) out += "<br>"; continue; }
        while (i < n) {
            var c = ln.charAt(i), rest = ln.slice(i);
            if (lang !== "txt" && comRe.test(rest)) { row += _sp(pal.com, rest); i = n; break; }
            if (lang === "sh" && c === "#" && (i === 0 || /\s/.test(ln.charAt(i - 1)))) { row += _sp(pal.com, rest); i = n; break; }
            if (lang !== "txt" && (c === '"' || c === "'" || (c === "`" && lang === "js"))) {
                var j = i + 1;
                while (j < n && ln.charAt(j) !== c) { if (ln.charAt(j) === "\\") j++; j++; }
                row += _sp(pal.str, ln.slice(i, Math.min(j + 1, n))); i = Math.min(j + 1, n); continue;
            }
            if (lang === "sh" && c === "$") {
                var m0 = /^\$(\{[^}]*\}|[A-Za-z_][A-Za-z0-9_]*|[0-9@#?!*$-])/.exec(rest);
                if (m0) { row += _sp(pal.fn, m0[0]); i += m0[0].length; continue; }
            }
            if (/[0-9]/.test(c) && (i === 0 || !/[A-Za-z_]/.test(ln.charAt(i - 1)))) {
                var m1 = /^(0x[0-9a-fA-F]+|[0-9]+(\.[0-9]+)?)/.exec(rest);
                row += _sp(pal.num, m1[0]); i += m1[0].length; continue;
            }
            if (/[A-Za-z_]/.test(c)) {
                var m2 = /^[A-Za-z_][A-Za-z0-9_]*/.exec(rest), w = m2[0];
                if (kws[w]) row += _sp(pal.kw, w);
                else if (ln.charAt(i + w.length) === "(" ) row += _sp(pal.fn, w);
                else row += _sp(pal.plain, w);
                i += w.length; continue;
            }
            if (/[=+\-*\/<>!&|%^~?:;]/.test(c)) { row += _sp(pal.op, c); i++; continue; }
            row += _sp(pal.plain, c); i++;
        }
        out += row;
        if (li < lines.length - 1) out += "<br>";
    }
    return out;
}
