.pragma library
// CalcEngine.js — the Calculator's maths. Pure functions: no eval(), no process, no network, no globals.
//
//   evaluate("2+3×4", { degrees: true, ans: 0 })  -> { ok: true,  value: 14 }
//   evaluate("1÷0")                               -> { ok: false, error: "Cannot divide by zero" }
//   format(1/3, { group: true, precision: 10 })   -> "0.3333333333"
//
// GRAMMAR (lowest to highest binding)
//   sum      :=  product (('+' | '-') product)*             "200+10%" is 200 + 10% OF 200 (see percent)
//   product  :=  unary (('*' | '/' | 'mod' | <implicit>) unary)*     2π, 3(4), (1+2)(3+4)
//   unary    :=  ('-' | '+') unary | power                  -2^2 is -(2^2), as on paper
//   power    :=  postfix ('^' unary)?                       right-associative: 2^3^2 = 2^(3^2); 2^-3 is fine
//   postfix  :=  primary ('!' | '%' | '²' | '³')*
//   primary  :=  number | constant | name '(' args ')' | '√' unary | '(' sum ')'
// A missing ")" at the end is closed for you; a stray ")" is an error.
//
// PERCENT. "200+10%" = 220 and "200-10%" = 180 (the right-hand percentage is taken of the left),
// as on a phone or a desk calculator. "50*10%" and a lone "10%" are plain hundredths (5, 0.1).
//
// NUMBERS ARE IEEE DOUBLES. To hide binary noise (0.1+0.2) every answer is rounded to 15 significant
// digits before it is shown or reused (clean()), which is the precision a double really has.

var MAX_LEN = 600;
var MAX_DEPTH = 120;

function CalcError(msg) { this.message = msg; }

// ── characters: every spelling of an operator becomes one internal token ─────
function normalise(src) {
    var s = String(src);
    var out = "";
    for (var i = 0; i < s.length; i++) {
        var c = s.charAt(i);
        switch (c) {
        case "\u00D7": case "\u00B7": case "\u22C5": case "\u2217": out += "*"; break;
        case "\u00F7": case "\u2215": case "\u2044": out += "/"; break;
        case "\u2212": case "\u2013": case "\u2014": out += "-"; break;
        case "\u03C0": out += "pi"; break;
        case "\u03C4": out += "tau"; break;
        case "\u03C6": out += "phi"; break;
        case "\u00A0": case "\u2009": case "\u202F": out += " "; break;
        default: out += c;
        }
    }
    return out;
}

function isDigit(c) { return c >= "0" && c <= "9"; }
function isAlpha(c) { return (c >= "a" && c <= "z") || (c >= "A" && c <= "Z"); }

function tokenize(src) {
    var s = normalise(src), out = [], i = 0, n = s.length;
    while (i < n) {
        var c = s.charAt(i);
        if (c === " " || c === "\t" || c === "\n") { i++; continue; }
        if (isDigit(c) || (c === "." && isDigit(s.charAt(i + 1)))) {
            var j = i;
            while (j < n && isDigit(s.charAt(j))) j++;
            if (s.charAt(j) === ".") { j++; while (j < n && isDigit(s.charAt(j))) j++; }
            // exponent entry: 1.5E3, 2e-4 (a digit run, then e/E, an optional sign, then digits)
            var ch = s.charAt(j);
            if (ch === "e" || ch === "E") {
                var k = j + 1;
                if (s.charAt(k) === "+" || s.charAt(k) === "-") k++;
                if (isDigit(s.charAt(k))) {
                    while (k < n && isDigit(s.charAt(k))) k++;
                    j = k;
                }
            }
            var v = Number(s.substring(i, j));
            if (isNaN(v)) throw new CalcError("Invalid number");
            out.push({ t: "num", v: v });
            i = j;
            continue;
        }
        if (isAlpha(c)) {
            var a = i;
            while (a < n && (isAlpha(s.charAt(a)) || (isDigit(s.charAt(a)) && a > i))) a++;
            out.push({ t: "id", v: s.substring(i, a).toLowerCase() });
            i = a;
            continue;
        }
        if ("+-*/^()!%,\u00B2\u00B3\u221A\u221B".indexOf(c) >= 0) { out.push({ t: c }); i++; continue; }
        throw new CalcError("Unexpected \u201C" + c + "\u201D");
    }
    return out;
}

// ── maths helpers ────────────────────────────────────────────────────────────
function clean(v) {
    if (!isFinite(v) || v === 0) return v === 0 ? 0 : v;
    return Number(v.toPrecision(15));
}

function factorial(x) {
    if (x < 0 || Math.floor(x) !== x) throw new CalcError("Factorial needs a whole number of 0 or more");
    if (x > 170) throw new CalcError("Result too large");
    var r = 1;
    for (var i = 2; i <= x; i++) r *= i;
    return r;
}

function gcd(a, b) {
    a = Math.abs(a); b = Math.abs(b);
    if (Math.floor(a) !== a || Math.floor(b) !== b) throw new CalcError("gcd needs whole numbers");
    while (b) { var t = a % b; a = b; b = t; }
    return a;
}

function needInt(x, what) {
    if (Math.floor(x) !== x || x < 0) throw new CalcError(what + " needs whole numbers of 0 or more");
    return x;
}

function ncr(n, r) {
    needInt(n, "nCr"); needInt(r, "nCr");
    if (r > n) throw new CalcError("nCr needs r \u2264 n");
    r = Math.min(r, n - r);
    var v = 1;
    for (var i = 1; i <= r; i++) v = v * (n - r + i) / i;
    return Math.round(v);
}

function npr(n, r) {
    needInt(n, "nPr"); needInt(r, "nPr");
    if (r > n) throw new CalcError("nPr needs r \u2264 n");
    var v = 1;
    for (var i = 0; i < r; i++) v *= (n - i);
    return v;
}

// trig in degrees: land exactly on 0 / ±1 for the multiples a person tries (sin 180, cos 90, tan 45)
function sinD(x) {
    var r = x % 360; if (r < 0) r += 360;
    if (r === 0 || r === 180) return 0;
    if (r === 90) return 1;
    if (r === 270) return -1;
    return Math.sin(x * Math.PI / 180);
}
function cosD(x) {
    var r = x % 360; if (r < 0) r += 360;
    if (r === 90 || r === 270) return 0;
    if (r === 0) return 1;
    if (r === 180) return -1;
    return Math.cos(x * Math.PI / 180);
}
function tanD(x) {
    var r = x % 180; if (r < 0) r += 180;
    if (r === 90) throw new CalcError("Undefined (tan of 90\u00B0)");
    if (r === 0) return 0;
    return Math.tan(x * Math.PI / 180);
}
function tinyZero(v) { return Math.abs(v) < 1e-15 ? 0 : v; }

function modChecked(a, b) {
    if (b === 0) throw new CalcError("Cannot divide by zero");
    return a % b;
}

function powChecked(a, b) {
    if (a === 0 && b < 0) throw new CalcError("Cannot divide by zero");
    if (a === 0 && b === 0) return 1;
    var r = Math.pow(a, b);
    if (isNaN(r)) throw new CalcError("Not a real number");
    return r;
}

function dom(ok, msg) { if (!ok) throw new CalcError(msg || "Not defined"); }

function funcs(deg) {
    var fromRad = function (x) { return deg ? x * 180 / Math.PI : x; };
    return {
        sin: [1, function (x) { return deg ? sinD(x) : tinyZero(Math.sin(x)); }],
        cos: [1, function (x) { return deg ? cosD(x) : tinyZero(Math.cos(x)); }],
        tan: [1, function (x) {
            if (deg) return tanD(x);
            dom(Math.abs(Math.cos(x)) > 1e-15, "Undefined (tan of \u03C0/2)");
            return tinyZero(Math.tan(x));
        }],
        sec: [1, function (x) { var c = deg ? cosD(x) : Math.cos(x); dom(Math.abs(c) > 1e-15, "Undefined"); return 1 / c; }],
        csc: [1, function (x) { var c = deg ? sinD(x) : Math.sin(x); dom(Math.abs(c) > 1e-15, "Undefined"); return 1 / c; }],
        cot: [1, function (x) {
            var s = deg ? sinD(x) : Math.sin(x), c = deg ? cosD(x) : Math.cos(x);
            dom(Math.abs(s) > 1e-15, "Undefined"); return c / s;
        }],
        asin: [1, function (x) { dom(x >= -1 && x <= 1, "asin needs a value from -1 to 1"); return fromRad(Math.asin(x)); }],
        acos: [1, function (x) { dom(x >= -1 && x <= 1, "acos needs a value from -1 to 1"); return fromRad(Math.acos(x)); }],
        atan: [1, function (x) { return fromRad(Math.atan(x)); }],
        atan2: [2, function (y, x) { return fromRad(Math.atan2(y, x)); }],
        sinh: [1, Math.sinh], cosh: [1, Math.cosh], tanh: [1, Math.tanh],
        asinh: [1, Math.asinh],
        acosh: [1, function (x) { dom(x >= 1, "acosh needs a value of 1 or more"); return Math.acosh(x); }],
        atanh: [1, function (x) { dom(x > -1 && x < 1, "atanh needs a value between -1 and 1"); return Math.atanh(x); }],
        log: [1, function (x) { dom(x > 0, "log needs a positive number"); return Math.log10(x); }],
        lg: [1, function (x) { dom(x > 0, "log needs a positive number"); return Math.log10(x); }],
        ln: [1, function (x) { dom(x > 0, "ln needs a positive number"); return Math.log(x); }],
        log2: [1, function (x) { dom(x > 0, "log needs a positive number"); return Math.log2(x); }],
        exp: [1, Math.exp],
        sqrt: [1, function (x) { dom(x >= 0, "Square root of a negative number"); return Math.sqrt(x); }],
        cbrt: [1, Math.cbrt],
        root: [2, function (x, n) {
            dom(n !== 0, "Zeroth root");
            if (x < 0) { dom(Math.floor(n) === n && Math.abs(n % 2) === 1, "Even root of a negative number"); return -Math.pow(-x, 1 / n); }
            return Math.pow(x, 1 / n);
        }],
        pow: [2, function (x, y) { return powChecked(x, y); }],
        abs: [1, Math.abs],
        sign: [1, Math.sign],
        floor: [1, Math.floor], ceil: [1, Math.ceil], trunc: [1, Math.trunc],
        round: [-1, function (x, d) {
            if (d === undefined) return Math.round(x);
            var m = Math.pow(10, d); return Math.round(x * m) / m;
        }],
        fact: [1, factorial],
        ncr: [2, ncr], npr: [2, npr],
        gcd: [2, gcd],
        lcm: [2, function (a, b) { var g = gcd(a, b); return g === 0 ? 0 : Math.abs(a / g * b); }],
        mod: [2, modChecked],
        hypot: [2, Math.hypot],
        min: [-2, function () { return Math.min.apply(null, arguments); }],
        max: [-2, function () { return Math.max.apply(null, arguments); }],
        rad: [1, function (x) { return x * Math.PI / 180; }],
        deg: [1, function (x) { return x * 180 / Math.PI; }]
    };
}

var CONSTS = { pi: Math.PI, e: Math.E, tau: 2 * Math.PI, phi: (1 + Math.sqrt(5)) / 2 };

// ── parser/evaluator (precedence climbing; evaluates as it parses) ────────────
function evaluate(src, opts) {
    opts = opts || {};
    var deg = opts.degrees !== false;
    var ans = opts.ans === undefined ? 0 : Number(opts.ans);
    var text = String(src === undefined || src === null ? "" : src);
    if (text.length > MAX_LEN) return { ok: false, error: "Too long" };
    var F = opts.F || funcs(deg);
    var vars = opts.vars || null;
    var tk, p = 0, depth = 0;

    function peek() { return p < tk.length ? tk[p] : null; }
    function peekT() { return p < tk.length ? tk[p].t : ""; }
    function next() { return tk[p++]; }
    function enter() { if (++depth > MAX_DEPTH) throw new CalcError("Too deeply nested"); }
    function leave() { depth--; }
    function fin(v, what) {
        if (isNaN(v)) throw new CalcError(what || "Not a number");
        if (!isFinite(v)) throw new CalcError("Result too large");
        return v;
    }

    // a term can start a primary (so it may follow another operand: implicit multiplication)
    function startsPrimary() {
        var t = peek();
        if (!t) return false;
        if (t.t === "num" || t.t === "(" || t.t === "\u221A" || t.t === "\u221B") return true;
        if (t.t === "id") return t.v !== "mod";
        return false;
    }

    function sum() {
        enter();
        var l = product();
        while (true) {
            var t = peekT();
            if (t !== "+" && t !== "-") break;
            next();
            var r = product();
            // r.pct is set only when the whole right operand is a bare percentage ("10%")
            var rv = r.pct !== undefined ? l.v * r.pct / 100 : r.v;
            l = { v: fin(t === "+" ? l.v + rv : l.v - rv) };
        }
        leave();
        return l;
    }

    function product() {
        var l = unary();
        while (true) {
            var t = peekT();
            var op = null;
            if (t === "*" || t === "/") { next(); op = t; }
            else if (t === "id" && peek().v === "mod") { next(); op = "mod"; }
            else if (startsPrimary()) op = "*";
            else break;
            var r = unary();
            var lv = l.v, rv = r.v, v;
            if (op === "*") v = lv * rv;
            else if (op === "/") {
                if (rv === 0) throw new CalcError(lv === 0 ? "Result is undefined" : "Cannot divide by zero");
                v = lv / rv;
            } else v = modChecked(lv, rv);
            l = { v: fin(v) };
        }
        return l;
    }

    function unary() {
        var t = peekT();
        if (t === "-") { next(); enter(); var u = unary(); leave(); return { v: -u.v }; }
        if (t === "+") { next(); enter(); var w = unary(); leave(); return { v: w.v }; }
        return power();
    }

    function power() {
        var base = postfix();
        if (peekT() === "^") {
            next();
            enter();
            var ex = unary();
            leave();
            return { v: fin(powChecked(base.v, ex.v), "Not a real number") };
        }
        return base;
    }

    function postfix() {
        var x = primary();
        while (true) {
            var t = peekT();
            if (t === "!") { next(); x = { v: fin(factorial(x.v)) }; }
            else if (t === "%") { next(); x = { v: x.v / 100, pct: x.v }; }
            else if (t === "\u00B2") { next(); x = { v: fin(x.v * x.v) }; }
            else if (t === "\u00B3") { next(); x = { v: fin(x.v * x.v * x.v) }; }
            else break;
        }
        return x;
    }

    function args() {
        // after "(" — a list of sums up to ")" (a missing ")" at the very end is closed)
        var list = [];
        if (peekT() === ")") { next(); return list; }
        if (p >= tk.length) return list;
        while (true) {
            list.push(sum().v);
            var t = peekT();
            if (t === ",") { next(); continue; }
            if (t === ")") { next(); break; }
            if (p >= tk.length) break;
            throw new CalcError("Unexpected \u201C" + t + "\u201D");
        }
        return list;
    }

    function primary() {
        var t = peek();
        if (!t) throw new CalcError("Incomplete expression");
        if (t.t === "num") { next(); return { v: t.v }; }
        if (t.t === "(") {
            next(); enter();
            if (p >= tk.length) throw new CalcError("Incomplete expression");
            var inner = sum();
            leave();
            if (peekT() === ")") next();
            else if (p < tk.length) throw new CalcError("Unexpected \u201C" + peekT() + "\u201D");
            return { v: inner.v };
        }
        if (t.t === "\u221A" || t.t === "\u221B") {
            next(); enter();
            var arg = unary();
            leave();
            return { v: t.t === "\u221A" ? F.sqrt[1](arg.v) : Math.cbrt(arg.v) };
        }
        if (t.t === "id") {
            next();
            var name = t.v;
            if (peekT() === "(") {
                var f = F[name];
                if (!f) throw new CalcError("Unknown function \u201C" + name + "\u201D");
                next(); enter();
                var a = args();
                leave();
                var need = f[0];
                if (need >= 0 && a.length !== need)
                    throw new CalcError(name + " needs " + need + (need === 1 ? " value" : " values"));
                if (name === "round") {
                    if (a.length < 1 || a.length > 2) throw new CalcError("round needs 1 or 2 values");
                } else if (need < 0 && a.length < -need) {
                    throw new CalcError(name + " needs at least " + (-need) + " values");
                }
                return { v: fin(f[1].apply(null, a)) };
            }
            if (vars && vars[name] !== undefined) return { v: vars[name] };
            if (name === "ans") return { v: ans };
            if (CONSTS[name] !== undefined) return { v: CONSTS[name] };
            if (F[name]) throw new CalcError(name + " needs ( )");
            throw new CalcError("Unknown name \u201C" + name + "\u201D");
        }
        throw new CalcError("Unexpected \u201C" + t.t + "\u201D");
    }

    try {
        tk = opts.tokens || tokenize(text);
        if (tk.length === 0) return { ok: true, value: 0, empty: true };
        var r = sum();
        if (p < tk.length) {
            if (tk[p].t === ")") throw new CalcError("Unmatched )");
            throw new CalcError("Unexpected \u201C" + tk[p].t + "\u201D");
        }
        if (!isFinite(r.v)) throw new CalcError("Result too large");
        return { ok: true, value: clean(r.v) };
    } catch (e) {
        if (e instanceof CalcError) return { ok: false, error: e.message };
        return { ok: false, error: "Invalid input" };
    }
}

// ── live preview: forgive an unfinished expression ───────────────────────────
// "2+" previews as 2, "2×(3+" as 2×3. Returns null when nothing sensible can be shown.
function preview(src, opts) {
    var s = String(src);
    for (var i = 0; i < 6; i++) {
        var r = evaluate(s, opts);
        if (r.ok) return r.empty ? null : r;
        var t = s.replace(/\s+$/, "");
        var cut = t.replace(/(?:[+\-*\/^\u00D7\u00F7\u2212(,]|\b(?:mod|[a-z]+\d*)\()$/, "");
        if (cut === t) cut = t.replace(/[a-zA-Z\u221A]+$/, "");
        if (cut === t) return null;
        s = cut;
    }
    return null;
}

// ── showing numbers ──────────────────────────────────────────────────────────
function groupInt(digits) {
    return digits.replace(/\B(?=(\d{3})+(?!\d))/g, ",");
}

function format(v, opts) {
    opts = opts || {};
    var group = opts.group !== false;
    var p = Math.max(2, Math.min(15, Math.round(opts.precision === undefined ? 10 : opts.precision)));
    if (typeof v !== "number") v = Number(v);
    if (isNaN(v)) return "Not a number";
    if (!isFinite(v)) return v < 0 ? "\u2212Infinity" : "Infinity";
    v = clean(v);
    if (v === 0) return "0";
    var neg = v < 0, a = Math.abs(v), s;
    if (a >= 1e15 || a < 1e-6) {
        var m = a.toExponential(p - 1).split("e");     // d.ddddE+n
        var mant = m[0].indexOf(".") >= 0 ? m[0].replace(/0+$/, "").replace(/\.$/, "") : m[0];
        s = mant + "E" + (Number(m[1]) < 0 ? "\u2212" : "") + Math.abs(Number(m[1]));
        return (neg ? "\u2212" : "") + s;
    }
    if (Math.floor(a) === a) s = String(a);                 // a whole number keeps every digit (< 1e15)
    else {
        s = Number(a.toPrecision(p)).toString();
        if (s.indexOf("e") >= 0) s = a.toFixed(Math.min(20, p + 6)).replace(/0+$/, "");
    }
    if (group) {
        var parts = s.split(".");
        s = groupInt(parts[0]) + (parts.length > 1 ? "." + parts[1] : "");
    }
    return (neg ? "\u2212" : "") + s;
}

// the same answer as a plain re-enterable string (no commas, ASCII minus, parseable by evaluate)
function raw(v) {
    v = clean(v);
    if (v === 0) return "0";
    return String(v).replace("e+", "E").replace("e-", "E-");
}

// ── showing an expression ────────────────────────────────────────────────────
// internal expression text -> what the display draws: × ÷ − √ π, thousands grouped
function pretty(expr, group) {
    var s = String(expr);
    s = s.replace(/\*/g, "\u00D7").replace(/\//g, "\u00F7");
    s = s.replace(/-/g, "\u2212");
    s = s.replace(/sqrt\(/g, "\u221A(").replace(/cbrt\(/g, "\u221B(");
    s = s.replace(/\bpi\b/g, "\u03C0").replace(/\btau\b/g, "\u03C4").replace(/\bphi\b/g, "\u03C6");
    if (group !== false)
        s = s.replace(/(\d+)(\.\d*)?/g, function (m, ip, fp, off, whole) {
            var before = off > 0 ? whole.charAt(off - 1) : "";
            if (before === "E" || before === "e" || before === "." || isAlpha(before)) return m;
            return groupInt(ip) + (fp || "");
        });
    return s;
}

// ── integer bases for a whole-number answer ─────────────────────────────────
function bases(v) {
    if (typeof v !== "number" || !isFinite(v) || Math.floor(v) !== v || Math.abs(v) > 9007199254740991) return [];
    var sign = v < 0 ? "\u2212" : "", a = Math.abs(v);
    return [
        { k: "HEX", v: sign + a.toString(16).toUpperCase() },
        { k: "DEC", v: sign + groupInt(String(a)) },
        { k: "OCT", v: sign + a.toString(8) },
        { k: "BIN", v: sign + a.toString(2) }
    ];
}

function openParens(expr) {
    var n = 0, s = String(expr);
    for (var i = 0; i < s.length; i++) {
        if (s.charAt(i) === "(") n++;
        else if (s.charAt(i) === ")" && n > 0) n--;
    }
    return n;
}

// one press of backspace removes a whole word token: "sin(" -> "", "2+π" -> "2+", "9×" -> "9"
function backspace(expr) {
    var s = String(expr);
    var m = s.match(/(?:[a-z]+\d*\(|[a-z]+|\u221A\(?|\u221B\(?)$/);
    if (m) return s.slice(0, s.length - m[0].length);
    return s.slice(0, -1);
}

// ── plotting: parse a formula in x ONCE, then evaluate it many times (the Graph mode) ─────────────────
// compile("sin(x)/x", {degrees:false}) -> { ok, error, f(x) -> number or NaN }. No eval: this is the same
// parser, fed the token list it already has and a variable x. "y=" / "f(x)=" prefixes are accepted.
function compile(src, opts) {
    var text = String(src === undefined || src === null ? "" : src).replace(/^\s*(?:y|f\s*\(\s*x\s*\))\s*=/i, "");
    if (text.length > MAX_LEN) return { ok: false, error: "Too long" };
    if (/^\s*$/.test(text)) return { ok: false, error: "", empty: true };
    var tk;
    try { tk = tokenize(text); } catch (e) { return { ok: false, error: e instanceof CalcError ? e.message : "Invalid input" }; }
    var base = {};
    for (var k in (opts || {})) base[k] = opts[k];
    base.tokens = tk;
    base.F = funcs((opts || {}).degrees !== false);
    base.vars = { x: 0 };
    var probe = evaluate(text, base);
    // a formula that fails for the probe value 0 may still be fine elsewhere (1/x): only syntax-level errors stop it
    if (!probe.ok && /^(Unexpected|Unknown|Unmatched|Incomplete|Invalid|Too |\w+ needs (?:\d|at least|\())/.test(probe.error))
        return { ok: false, error: probe.error };
    return {
        ok: true, error: "",
        f: function (x) {
            base.vars.x = x;
            var r = evaluate("", base);
            return r.ok && !r.empty ? r.value : NaN;
        }
    };
}
