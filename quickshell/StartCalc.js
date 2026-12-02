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

// ── arithmetic: + - * / ^ ( ) and sqrt(), pi ───────────────────────────────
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
        if (c === "x" || c === "X" || c === "×") { out.push({ t: "*" }); i++; continue; }
        if (c === "÷") { out.push({ t: "/" }); i++; continue; }
        if (s.substring(i, i + 4).toLowerCase() === "sqrt") { out.push({ t: "f" }); i += 4; continue; }
        if (s.substring(i, i + 2).toLowerCase() === "pi") { out.push({ t: "n", v: Math.PI }); i += 2; continue; }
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
        else if (t === "f") { p++; if (peek() !== "(") { bad = true; } else { p++; v = Math.sqrt(expr()); if (peek() !== ")") bad = true; else p++; } }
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
        while (peek() === "*" || peek() === "/") {
            var op = tk[p++].t, r = power();
            v = op === "*" ? v * r : v / r;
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

function answer(query) {
    var q = String(query || "").trim();
    if (q.length < 3 || q.length > 80 || !/[0-9]/.test(q))
        return null;
    var pm = /^([0-9][0-9.,]*)\s*%\s*of\s*([0-9][0-9.,]*)$/i.exec(q);
    if (pm) {
        var pv = Number(pm[1].replace(/,/g, "")) / 100 * Number(pm[2].replace(/,/g, ""));
        if (!isFinite(pv)) return null;
        return { line: pm[1] + "% of " + pm[2] + " =", text: fmt(pv), copy: fmt(pv) };
    }
    var cv = convert(q);
    if (cv) return cv;
    // a sum needs an operator between two things; a bare number or a word is not a sum
    if (!/[0-9)]\s*[-+*\/^x×÷]\s*[-+(0-9.sp]/i.test(q) && !/sqrt\s*\(/i.test(q))
        return null;
    var val = evaluate(q);
    if (val === null) return null;
    var pretty = q.replace(/\s+/g, "").replace(/\*/g, " × ").replace(/\//g, " ÷ ")
                  .replace(/\+/g, " + ").replace(/([0-9)])-/g, "$1 − ").replace(/\^/g, " ^ ");
    return { line: pretty + " =", text: fmt(val), copy: fmt(val) };
}
