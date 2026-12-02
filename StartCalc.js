.pragma library
// StartCalc.js — r2 2026-11-27. The Start menu's search box answers a sum or a unit
// question itself. Pure arithmetic on the text typed: no eval(), no process, no network.
//
//   answer("12*7.5")        -> { line: "12 × 7.5 =", text: "90", copy: "90" }
//   answer("15% of 80")     -> { line: "15% of 80 =", text: "12", copy: "12" }
//   answer("5 ft in cm")    -> { line: "5 ft =", text: "152.4 cm", copy: "152.4" }
//   answer("72 f to c")     -> { line: "72 °F =", text: "22.22 °C", copy: "22.22" }
//   answer("settings")      -> null   (anything that is not a sum is left alone)

function fmt(v) {
    if (!isFinite(v))
        return "";
    if (v === 0)
        return "0";
    var a = Math.abs(v);
    if (a >= 1e15 || a < 1e-9)
        return v.toExponential(6).replace(/\.?0+e/, "e");
    var s = Number(v.toPrecision(10)).toString();
    if (s.indexOf("e") >= 0)
        s = Number(v.toPrecision(10)).toFixed(10);
    if (s.indexOf(".") >= 0)
        s = s.replace(/0+$/, "").replace(/\.$/, "");
    return s;
}

var FUNCS = {
    sqrt: Math.sqrt, cbrt: Math.cbrt, abs: Math.abs, sin: Math.sin, cos: Math.cos, tan: Math.tan,
    asin: Math.asin, acos: Math.acos, atan: Math.atan, ln: Math.log, log: Math.log10, log10: Math.log10,
    log2: Math.log2, exp: Math.exp, round: Math.round, floor: Math.floor, ceil: Math.ceil
};

// ── arithmetic: + - * / ^ mod ( ) and sqrt(), sin(), ln(), pi, e ───────────────────────────────
function tokens(src) {
    var out = [], i = 0, s = src;
    while (i < s.length) {
        var c = s.charAt(i);
        if (c === " ") { i++; continue; }
        if ((c >= "0" && c <= "9") || c === ".") {
            var j = i;
            while (j < s.length && ((s.charAt(j) >= "0" && s.charAt(j) <= "9") || s.charAt(j) === "." || s.charAt(j) === ","))
                j++;
            var num = Number(s.substring(i, j).replace(/,/g, ""));
            if (isNaN(num)) return null;
            out.push({ t: "n", v: num });
            i = j;
            continue;
        }
        if ("+-*/^()".indexOf(c) >= 0) { out.push({ t: c }); i++; continue; }
        if (c === "x" || c === "X" || c === "×") {
            // "x" is a times sign only on its own ("3 x 4"); "xyz" is a word, so no answer
            if (!/[a-z]/i.test(s.charAt(i + 1))) { out.push({ t: "*" }); i++; continue; }
        }
        if (c === "÷") { out.push({ t: "/" }); i++; continue; }
        if (c === "√") { out.push({ t: "f", f: "sqrt" }); i++; continue; }
        if (c === "π") { out.push({ t: "n", v: Math.PI }); i++; continue; }
        if (/[a-z]/i.test(c)) {
            var k = i;
            while (k < s.length && /[a-z]/i.test(s.charAt(k))) k++;
            var w = s.substring(i, k).toLowerCase();
            if (w === "pi") { out.push({ t: "n", v: Math.PI }); i = k; continue; }
            if (w === "e") { out.push({ t: "n", v: Math.E }); i = k; continue; }
            if (w === "mod") { out.push({ t: "m" }); i = k; continue; }
            if (FUNCS[w] !== undefined) { out.push({ t: "f", f: w }); i = k; continue; }
            return null;
        }
        return null;
    }
    return out;
}

function evaluate(src) {
    var tk = tokens(src);
    if (!tk || tk.length < 2)
        return null;
    var p = 0, bad = false, depth = 0;
    function peek() { return p < tk.length ? tk[p].t : ""; }
    function primary() {
        if (++depth > 64) { bad = true; return 0; }
        var t = peek(), v = 0;
        if (t === "n") { v = tk[p++].v; }
        else if (t === "(") { p++; v = expr(); if (peek() !== ")") bad = true; else p++; }
        else if (t === "f") {
            var fn = FUNCS[tk[p].f]; p++;
            if (peek() === "n" || peek() === "-") { v = fn(primary()); } else if (peek() !== "(") { bad = true; } else { p++; v = fn(expr()); if (peek() !== ")") bad = true; else p++; }
        }
        else if (t === "-") { p++; v = -primary(); }
        else if (t === "+") { p++; v = primary(); }
        else { bad = true; }
        depth--;
        return v;
    }
    function power() {
        var b = primary();
        if (peek() === "^") { p++; return Math.pow(b, power()); }
        return b;
    }
    function term() {
        var v = power();
        while (peek() === "*" || peek() === "/" || peek() === "m") {
            var op = tk[p++].t, r = power();
            v = op === "*" ? v * r : (op === "/" ? v / r : v % r);
        }
        return v;
    }
    function expr() {
        var v = term();
        while (peek() === "+" || peek() === "-") {
            var op = tk[p++].t, r = term();
            v = op === "+" ? v + r : v - r;
        }
        return v;
    }
    var out = expr();
    if (bad || p !== tk.length || !isFinite(out))
        return null;
    return out;
}

// ── units ───────────────────────────────────────────────────────────────────
// each table: unit -> how many of the base unit it is
var LENGTH = { mm: 0.001, cm: 0.01, m: 1, km: 1000, "in": 0.0254, ft: 0.3048, yd: 0.9144, mi: 1609.344 };
var MASS = { mg: 0.001, g: 1, kg: 1000, oz: 28.349523125, lb: 453.59237, st: 6350.29318 };
var VOLUME = { ml: 1, l: 1000, tsp: 4.92892159375, tbsp: 14.78676478125, "fl oz": 29.5735295625, cup: 236.5882365,
               pt: 473.176473, qt: 946.352946, gal: 3785.411784 };
var DATA = { b: 1, kb: 1024, mb: 1048576, gb: 1073741824, tb: 1099511627776 };
var TIME = { ms: 0.001, s: 1, min: 60, h: 3600, day: 86400, week: 604800 };
var SPEED = { "m/s": 1, "km/h": 1 / 3.6, mph: 0.44704, kn: 0.514444 };
var TABLES = [LENGTH, MASS, VOLUME, DATA, TIME, SPEED];
var ALIAS = {
    millimeter: "mm", millimeters: "mm", millimetre: "mm", millimetres: "mm",
    centimeter: "cm", centimeters: "cm", centimetre: "cm", centimetres: "cm",
    meter: "m", meters: "m", metre: "m", metres: "m",
    kilometer: "km", kilometers: "km", kilometre: "km", kilometres: "km",
    inch: "in", inches: "in", "\"": "in", foot: "ft", feet: "ft", "'": "ft",
    yard: "yd", yards: "yd", mile: "mi", miles: "mi",
    gram: "g", grams: "g", kilogram: "kg", kilograms: "kg", kilo: "kg", kilos: "kg",
    ounce: "oz", ounces: "oz", lbs: "lb", pound: "lb", pounds: "lb", stone: "st",
    milliliter: "ml", milliliters: "ml", millilitre: "ml", millilitres: "ml",
    liter: "l", liters: "l", litre: "l", litres: "l", teaspoon: "tsp", teaspoons: "tsp",
    tablespoon: "tbsp", tablespoons: "tbsp", floz: "fl oz", cups: "cup", pint: "pt", pints: "pt",
    quart: "qt", quarts: "qt", gallon: "gal", gallons: "gal",
    byte: "b", bytes: "b", kib: "kb", mib: "mb", gib: "gb", tib: "tb",
    sec: "s", secs: "s", second: "s", seconds: "s", mins: "min", minute: "min", minutes: "min",
    hr: "h", hrs: "h", hour: "h", hours: "h", days: "day", weeks: "week",
    kph: "km/h", kmh: "km/h", knot: "kn", knots: "kn", kt: "kn"
};
var TEMP = { c: "C", celsius: "C", "°c": "C", f: "F", fahrenheit: "F", "°f": "F", k: "K", kelvin: "K" };
var SHOW = { b: "B", kb: "KB", mb: "MB", gb: "GB", tb: "TB", l: "L", ml: "mL" };

function unitKey(u) {
    var k = String(u).trim().toLowerCase().replace(/\s+/g, " ").replace(/\.$/, "");
    if (ALIAS[k] !== undefined) return ALIAS[k];
    return k;
}
function tableOf(k) {
    for (var i = 0; i < TABLES.length; i++)
        if (TABLES[i][k] !== undefined) return TABLES[i];
    return null;
}
function show(k) { return SHOW[k] !== undefined ? SHOW[k] : k; }

function convert(q) {
    var m = /^(-?[0-9][0-9.,]*)\s*(.+?)\s+(?:in|to|as|into)\s+(.+)$/i.exec(q);
    if (!m) return null;
    var v = Number(m[1].replace(/,/g, ""));
    if (isNaN(v)) return null;
    var fromRaw = m[2].trim().toLowerCase(), toRaw = m[3].trim().toLowerCase();
    if (TEMP[fromRaw] !== undefined && TEMP[toRaw] !== undefined) {
        var a = TEMP[fromRaw], b = TEMP[toRaw];
        var c = a === "C" ? v : (a === "F" ? (v - 32) * 5 / 9 : v - 273.15);
        var r = b === "C" ? c : (b === "F" ? c * 9 / 5 + 32 : c + 273.15);
        var deg = function (x) { return x === "K" ? "K" : "°" + x; };
        var rt = fmt(Number(r.toFixed(2)));
        return { line: fmt(v) + " " + deg(a) + " =", text: rt + " " + deg(b), copy: rt };
    }
    var f = unitKey(fromRaw), t = unitKey(toRaw);
    var tab = tableOf(f);
    if (!tab || tab[t] === undefined) return null;
    var res = v * tab[f] / tab[t];
    var txt = fmt(Number(res.toPrecision(7)));
    return { line: fmt(v) + " " + show(f) + " =", text: txt + " " + show(t), copy: txt };
}

function num(x) { return Number(String(x).replace(/,/g, "")); }

function answer(query) {
    var q = String(query || "").trim();
    q = q.replace(/^(?:what(?:'s| is)\s+|calc(?:ulate)?\s+)/i, "").replace(/\s*=\s*\??$/, "").trim();
    if (q.length < 3 || q.length > 80 || !/[0-9πe]/i.test(q))
        return null;
    var pm = /^([0-9][0-9.,]*)\s*(?:%|percent)\s*of\s*([0-9][0-9.,]*)$/i.exec(q);
    if (pm) {
        var pv = num(pm[1]) / 100 * num(pm[2]);
        if (!isFinite(pv)) return null;
        return { line: pm[1] + "% of " + pm[2] + " =", text: fmt(pv), copy: fmt(pv) };
    }
    // "20% off 80", "80 + 15%", "80 - 15%": a price with a percentage taken or added
    pm = /^([0-9][0-9.,]*)\s*(?:%|percent)\s*off\s*([0-9][0-9.,]*)$/i.exec(q);
    if (pm) { var a1 = num(pm[2]) * (1 - num(pm[1]) / 100);
        return isFinite(a1) ? { line: pm[1] + "% off " + pm[2] + " =", text: fmt(a1), copy: fmt(a1) } : null; }
    pm = /^([0-9][0-9.,]*)\s*([-+])\s*([0-9][0-9.,]*)\s*%$/.exec(q);
    if (pm) { var a2 = num(pm[1]) * (1 + (pm[2] === "+" ? 1 : -1) * num(pm[3]) / 100);
        return isFinite(a2) ? { line: pm[1] + " " + (pm[2] === "+" ? "+" : "−") + " " + pm[3] + "% =", text: fmt(a2), copy: fmt(a2) } : null; }
    // "30 is what % of 120"
    pm = /^([0-9][0-9.,]*)\s*(?:is\s+)?what\s*(?:%|percent)\s*of\s*([0-9][0-9.,]*)$/i.exec(q);
    if (pm) { var a3 = num(pm[1]) / num(pm[2]) * 100;
        return isFinite(a3) ? { line: pm[1] + " of " + pm[2] + " =", text: fmt(a3) + "%", copy: fmt(a3) } : null; }
    var cv = convert(q);
    if (cv) return cv;
    // a sum needs an operator between two things; a bare number or a word is not a sum
    if (!/([0-9)πe]|pi)\s*([-+*\/^x×÷]|mod)\s*[-+(0-9.a-z√π]/i.test(q) && !/(^|[^a-z])(sqrt|cbrt|abs|sin|cos|tan|asin|acos|atan|ln|log|log2|log10|exp|round|floor|ceil)\s*(\(|[0-9])|^√/i.test(q))
        return null;
    var val = evaluate(q);
    if (val === null) return null;
    var pretty = q.replace(/\s+/g, "").replace(/([a-z])([0-9])/g, "$1 $2").replace(/\*/g, " × ").replace(/([0-9)])\s*x\s*([0-9(])/gi, "$1 × $2").replace(/\//g, " ÷ ")
                  .replace(/\+/g, " + ").replace(/([0-9)])-/g, "$1 − ").replace(/\^/g, " ^ ").replace(/mod/gi, " mod ");
    return { line: pretty + " =", text: fmt(val), copy: fmt(val) };
}

// "time in Tokyo", "what time is it in new york", "Paris time": the place named, or "" when it is not that kind of question.
// The zone itself is looked up by clock-io.py `where` (the tz database; QML has none).
function tzQuery(query) {
    var q = String(query || "").trim().toLowerCase().replace(/[?.!]+$/, "");
    if (q.length < 6 || q.length > 48) return "";
    var m = /^(?:what(?:'s| is)?\s+)?(?:the\s+)?(?:current\s+|local\s+)?time\s+(?:is\s+it\s+)?(?:in|at|for)\s+([a-z][a-z .'_-]*)$/.exec(q)
         || /^(?:what(?:'s| is)?\s+)?(?:the\s+)?time\s+([a-z][a-z .'_-]*)$/.exec(q)
         || /^([a-z][a-z .'_-]*?)\s+(?:current\s+|local\s+)?time$/.exec(q);
    if (!m) return "";
    var place = m[1].trim().replace(/^the\s+/, "");
    return place.length >= 2 ? place : "";
}

// the clock-io.py `where` answer -> the same shape answer() returns
function tzAnswer(j, fmt, words) {
    if (!j || !j.ok) return null;
    var h = j.h, m = j.m;
    var t = /ap/i.test(fmt || "") ? ((h % 12) === 0 ? 12 : h % 12) + ":" + (m < 10 ? "0" : "") + m + " " + (h < 12 ? "AM" : "PM")
                                  : (h < 10 ? "0" : "") + h + ":" + (m < 10 ? "0" : "") + m;
    var d = Math.abs(j.diff), dh = Math.floor(d / 60), dm = d % 60;
    var off = j.diff === 0 ? words.same : (dh + (dm ? ":" + (dm < 10 ? "0" : "") + dm : "") + " h " + (j.diff > 0 ? words.ahead : words.behind));
    var day = j.day === 0 ? words.today : (j.day > 0 ? words.tomorrow : words.yesterday);
    return { line: j.city + (j.abbr ? " · " + j.abbr : "") + " · " + day + " · " + off, text: t, copy: t + " " + j.city };
}

// "define serendipity", "meaning of x", "what does x mean", "x definition": a dictionary question. There is no
// dictionary installed (no stardict / dict / wordnet), so Start says so instead of pretending to search for a word.
function isDefineQuery(query) {
    return /^(?:define|definition of|meaning of|what(?:'s| is| does)\s+(?:the\s+)?meaning of)\s+\S+/i.test(String(query || "").trim())
        || /^what does\s+\S+.*\s+mean\??$/i.test(String(query || "").trim())
        || /^\S+\s+(?:definition|meaning)$/i.test(String(query || "").trim());
}
