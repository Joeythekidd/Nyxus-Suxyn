.pragma library
// CalcProg.js — the Calculator's PROGRAMMER maths. Pure functions: no eval(), no process, no network, no globals.
//
// Qt's JS engine has no BigInt, so a value is a 64-bit two's-complement pattern held as two unsigned 32-bit halves:
//     { h: 0..4294967295, l: 0..4294967295 }
// Every function that takes a word size `w` (64 | 32 | 16 | 8) returns a value already WRAPPED to that width: the bits above
// `w` are zero. A negative number is simply its pattern (-1 in a byte is 0xFF); the SIGNED reading is only taken where it
// matters (decimal text, signed divide / modulo, arithmetic shift right, comparisons).
//
//   evaluate(toks, 8)   [{t:"n",v:..},{t:"o",o:"ADD"},...]  ->  { ok: true, v, carry } | { ok: false, error }
//   toStr(v, 16, 64)    "FFFFFFFFFFFFFFFF"            toStr(v, 10, 8, true)  "-1"
//   parse("FF", 16, 8)  { ok: true, v }               (ok is false when the digits do not fit the word)

var TWO32 = 4294967296;

function mk(h, l) { return { h: h >>> 0, l: l >>> 0 }; }
var ZERO = { h: 0, l: 0 };
var ONE = { h: 0, l: 1 };

function mask(v, w) {
    if (w >= 64) return mk(v.h, v.l);
    if (w === 32) return mk(0, v.l);
    return mk(0, v.l & ((1 << w) - 1));          // 16 and 8
}
function isZero(v) { return v.h === 0 && v.l === 0; }
function eq(a, b) { return a.h === b.h && a.l === b.l; }
function isNeg(v, w) {
    if (w >= 64) return (v.h >>> 31) === 1;
    if (w === 32) return (v.l >>> 31) === 1;
    return ((v.l >>> (w - 1)) & 1) === 1;
}
// the pattern widened to the full 64 bits with its sign copied upward
function sext(v, w) {
    if (w >= 64 || !isNeg(v, w)) return mk(v.h, v.l);
    if (w === 32) return mk(0xFFFFFFFF, v.l);
    return mk(0xFFFFFFFF, (v.l | (~((1 << w) - 1))) >>> 0);
}
function bit(v, i) { return i >= 32 ? (v.h >>> (i - 32)) & 1 : (v.l >>> i) & 1; }
function setBit(v, i, on) {
    var h = v.h, l = v.l;
    if (i >= 32) { if (on) h = (h | (1 << (i - 32))) >>> 0; else h = (h & ~(1 << (i - 32))) >>> 0; }
    else { if (on) l = (l | (1 << i)) >>> 0; else l = (l & ~(1 << i)) >>> 0; }
    return mk(h, l);
}
function flip(v, i, w) { if (i < 0 || i >= w) return v; return setBit(v, i, bit(v, i) === 0); }

// ── bitwise ─────────────────────────────────────────────────────────────────
function and(a, b, w) { return mask(mk(a.h & b.h, a.l & b.l), w); }
function or(a, b, w) { return mask(mk(a.h | b.h, a.l | b.l), w); }
function xor(a, b, w) { return mask(mk(a.h ^ b.h, a.l ^ b.l), w); }
function not(a, w) { return mask(mk(~a.h, ~a.l), w); }
function nand(a, b, w) { return not(and(a, b, w), w); }
function nor(a, b, w) { return not(or(a, b, w), w); }

// ── arithmetic (wraps) ──────────────────────────────────────────────────────
function add(a, b, w) {
    var lo = a.l + b.l, carry = lo >= TWO32 ? 1 : 0;
    return mask(mk(a.h + b.h + carry, lo >= TWO32 ? lo - TWO32 : lo), w);
}
function neg(a, w) { return add(not(a, 64), ONE, w); }
function sub(a, b, w) { return add(a, neg(b, 64), w); }

function limbs(v) { return [v.l & 0xFFFF, v.l >>> 16, v.h & 0xFFFF, v.h >>> 16]; }
function fromLimbs(x) { return mk(((x[3] << 16) | x[2]) >>> 0, ((x[1] << 16) | x[0]) >>> 0); }
// the low 64 bits of the product (identical for signed and unsigned operands)
function mul(a, b, w) {
    var x = limbs(a), y = limbs(b), out = [0, 0, 0, 0], carry = 0;
    for (var k = 0; k < 4; k++) {
        var s = carry;
        for (var i = 0; i <= k; i++) s += x[i] * y[k - i];
        out[k] = s % 65536;
        carry = Math.floor(s / 65536);
    }
    return mask(fromLimbs(out), w);
}

function cmpU(a, b) {
    if (a.h !== b.h) return a.h < b.h ? -1 : 1;
    if (a.l !== b.l) return a.l < b.l ? -1 : 1;
    return 0;
}
function subRaw(a, b) { return sub(a, b, 64); }
function shl1(v) { return mk(((v.h << 1) | (v.l >>> 31)) >>> 0, (v.l << 1) >>> 0); }
// unsigned long division of full 64-bit patterns
function divU(a, b) {
    var q = ZERO, r = ZERO;
    for (var i = 63; i >= 0; i--) {
        r = shl1(r);
        if (bit(a, i)) r = mk(r.h, r.l | 1);
        if (cmpU(r, b) >= 0) { r = subRaw(r, b); q = setBit(q, i, true); }
    }
    return { q: q, r: r };
}
// signed divide / modulo, truncating toward zero (the remainder takes the dividend's sign), the way C does
function divmod(a, b, w) {
    if (isZero(b)) return null;
    var na = isNeg(a, w), nb = isNeg(b, w);
    var ua = na ? neg(sext(a, w), 64) : a, ub = nb ? neg(sext(b, w), 64) : b;
    var d = divU(ua, ub);
    return { q: mask(na !== nb ? neg(d.q, 64) : d.q, w), r: mask(na ? neg(d.r, 64) : d.r, w) };
}

// ── shifts and rotates ──────────────────────────────────────────────────────
// The count is the right-hand value as an UNSIGNED number, capped at the word size: shifting by a full word or more
// empties the word (or fills it with the sign for an arithmetic right shift). It is never taken modulo the width.
function count(b, w) { return b.h !== 0 ? w : Math.min(b.l, w); }
function shlN(a, n) {
    if (n <= 0) return a;
    if (n >= 64) return ZERO;
    if (n >= 32) return mk(a.l << (n - 32), 0);
    return mk((a.h << n) | (a.l >>> (32 - n)), a.l << n);
}
function shrN(a, n) {
    if (n <= 0) return a;
    if (n >= 64) return ZERO;
    if (n >= 32) return mk(0, a.h >>> (n - 32));
    return mk(a.h >>> n, (a.l >>> n) | (a.h << (32 - n)));
}
// a rotate count is taken MODULO the ring size (from the whole 64-bit count)
function countMod(b, m) { return ((b.h % m) * (TWO32 % m) + (b.l % m)) % m; }
function lsh(a, b, w) { return mask(shlN(a, count(b, w)), w); }
function rshL(a, b, w) { return mask(shrN(a, count(b, w)), w); }
function rshA(a, b, w) {
    var n = count(b, w);
    if (!isNeg(a, w)) return mask(shrN(a, n), w);
    return mask(not(shrN(not(sext(a, w), 64), n), 64), w);
}
function rol(a, b, w) {
    var n = countMod(b, w);
    if (n === 0) return a;
    return or(mask(shlN(a, n), w), shrN(a, w - n), w);
}
function ror(a, b, w) {
    var n = countMod(b, w);
    if (n === 0) return a;
    return or(shrN(a, n), mask(shlN(a, w - n), w), w);
}
// rotate THROUGH the carry flag: the ring is w + 1 bits wide. Returns { v, c }.
function rcl(a, b, w, c) {
    var n = countMod(b, w + 1), v = a;
    for (var i = 0; i < n; i++) {
        var out = bit(v, w - 1);
        v = mask(mk(shl1(v).h, shl1(v).l | (c ? 1 : 0)), w);
        c = out === 1;
    }
    return { v: v, c: c };
}
function rcr(a, b, w, c) {
    var n = countMod(b, w + 1), v = a;
    for (var i = 0; i < n; i++) {
        var out = bit(v, 0);
        v = shrN(v, 1);
        if (c) v = setBit(v, w - 1, true);
        c = out === 1;
    }
    return { v: v, c: c };
}

// ── text <-> value ──────────────────────────────────────────────────────────
var DIGITS = "0123456789ABCDEF";

// unsigned digits of the 64-bit pattern in `base` (2..16), no padding
function unsignedStr(v, base) {
    if (isZero(v)) return "0";
    var x = limbs(v), out = "";
    var nz = true;
    while (nz) {
        var rem = 0;
        nz = false;
        for (var i = 3; i >= 0; i--) {
            var cur = rem * 65536 + x[i];
            x[i] = Math.floor(cur / base);
            rem = cur % base;
            if (x[i] !== 0) nz = true;
        }
        out = DIGITS.charAt(rem) + out;
    }
    return out;
}
// text of a wrapped value. Decimal reads the word as SIGNED when `signed` is set; the other bases are the bare pattern.
function toStr(v, base, w, signed) {
    v = mask(v, w);
    if (base === 10 && signed && isNeg(v, w)) return "-" + unsignedStr(mask(neg(v, 64), w), 10);
    return unsignedStr(v, base);
}
function digitVal(ch) {
    var c = ch.toUpperCase(), i = DIGITS.indexOf(c);
    return ch.length === 1 && i >= 0 ? i : -1;
}
// digits (and, in decimal, one leading "-") -> a value. ok is false for a stray character or when the digits do not
// fit the word (unsigned for the bit bases; for decimal, anything from -(2^(w-1)) up to the unsigned maximum).
function parse(str, base, w) {
    var s = String(str), negative = false;
    if (s.charAt(0) === "-" || s.charAt(0) === "−") { negative = true; s = s.slice(1); }
    if (s.length === 0) return { ok: true, v: ZERO };
    var x = [0, 0, 0, 0];
    for (var i = 0; i < s.length; i++) {
        var d = digitVal(s.charAt(i));
        if (d < 0 || d >= base) return { ok: false, v: ZERO };
        var carry = d;
        for (var k = 0; k < 4; k++) {
            var t = x[k] * base + carry;
            x[k] = t % 65536;
            carry = Math.floor(t / 65536);
        }
        if (carry > 0) return { ok: false, v: ZERO };
    }
    var v = fromLimbs(x);
    if (!eq(mask(v, w), v)) return { ok: false, v: ZERO };
    if (negative) {
        // the magnitude of a negative decimal may be at most 2^(w-1)
        var lim = mask(shlN(ONE, w - 1), w);
        if (cmpU(v, lim) > 0) return { ok: false, v: ZERO };
        v = mask(neg(v, 64), w);
    }
    return { ok: true, v: v };
}
// a JS number (an integer, as the standard modes hold answers) -> a wrapped value; fractions are cut toward zero
function fromNumber(n, w) {
    if (typeof n !== "number" || !isFinite(n)) return ZERO;
    var t = n < 0 ? Math.ceil(n) : Math.floor(n);
    var neg_ = t < 0;
    var s = Math.abs(t).toFixed(0);
    var x = [0, 0, 0, 0];
    for (var i = 0; i < s.length; i++) {
        var carry = s.charCodeAt(i) - 48;
        for (var k = 0; k < 4; k++) {
            var u = x[k] * 10 + carry;
            x[k] = u % 65536;
            carry = Math.floor(u / 65536);
        }
    }
    var v = fromLimbs(x);
    return mask(neg_ ? neg(v, 64) : v, w);
}
// the signed reading as text, always decimal (what the standard modes can re-enter)
function signedDec(v, w) { return toStr(v, 10, w, true); }

function digitsOf(base) { return base === 16 ? 16 : base; }

// group a plain digit string: spaces every `n` from the RIGHT (decimal uses commas via the caller)
function groupRight(s, n, sep) {
    var neg_ = s.charAt(0) === "-", body = neg_ ? s.slice(1) : s, out = "";
    for (var i = 0; i < body.length; i++) {
        if (i > 0 && (body.length - i) % n === 0) out += sep;
        out += body.charAt(i);
    }
    return (neg_ ? "-" : "") + out;
}
// the text a person reads: binary in nibbles, hex in fours, octal in threes, decimal in thousands (when `group`)
function pretty(s, base, group) {
    if (base === 2) return groupRight(s, 4, " ");
    if (!group) return s;
    if (base === 16) return groupRight(s, 4, " ");
    if (base === 8) return groupRight(s, 3, " ");
    return groupRight(s, 3, ",");
}
function prefix(base) { return base === 16 ? "0x" : base === 8 ? "0o" : base === 2 ? "0b" : ""; }
function baseName(base) { return base === 16 ? "HEX" : base === 10 ? "DEC" : base === 8 ? "OCT" : "BIN"; }
function wordName(w) { return w === 64 ? "QWORD" : w === 32 ? "DWORD" : w === 16 ? "WORD" : "BYTE"; }

// a pasted / typed string -> { base?, text } : understands 0x / 0b / 0o / 0d, "h" suffix, spaces, commas, underscores
function cleanPaste(raw, base) {
    var s = String(raw).trim().replace(/[\s,_]/g, "").replace(/−/g, "-");
    var neg_ = false;
    if (s.charAt(0) === "-") { neg_ = true; s = s.slice(1); }
    var m = s.match(/^0([xXbBoOdD])(.+)$/);
    if (m) {
        var c = m[1].toLowerCase();
        base = c === "x" ? 16 : c === "b" ? 2 : c === "o" ? 8 : 10;
        s = m[2];
    } else if (/^[0-9a-fA-F]+[hH]$/.test(s)) { base = 16; s = s.slice(0, -1); }
    return { base: base, text: (neg_ ? "-" : "") + s.toUpperCase() };
}

// ── expression evaluation ───────────────────────────────────────────────────
// tokens: { t:"n", v } | { t:"o", o } | { t:"(" } | { t:")" }
// o: OR NOR XOR AND NAND LSH RSH RSHL ROL ROR RCL RCR ADD SUB MUL DIV MOD     (low binding -> high)
var PREC = { OR: 1, NOR: 1, XOR: 2, AND: 3, NAND: 3,
             LSH: 4, RSH: 4, RSHL: 4, ROL: 4, ROR: 4, RCL: 4, RCR: 4,
             ADD: 5, SUB: 5, MUL: 6, DIV: 6, MOD: 6 };

function apply(o, a, b, w, st) {
    switch (o) {
    case "OR": return or(a, b, w);
    case "NOR": return nor(a, b, w);
    case "XOR": return xor(a, b, w);
    case "AND": return and(a, b, w);
    case "NAND": return nand(a, b, w);
    case "LSH": return lsh(a, b, w);
    case "RSH": return rshA(a, b, w);
    case "RSHL": return rshL(a, b, w);
    case "ROL": return rol(a, b, w);
    case "ROR": return ror(a, b, w);
    case "RCL": { var l = rcl(a, b, w, st.carry); st.carry = l.c; return l.v; }
    case "RCR": { var r = rcr(a, b, w, st.carry); st.carry = r.c; return r.v; }
    case "ADD": return add(a, b, w);
    case "SUB": return sub(a, b, w);
    case "MUL": return mul(a, b, w);
    case "DIV": case "MOD": {
        var d = divmod(a, b, w);
        if (d === null) return null;
        return o === "DIV" ? d.q : d.r;
    }
    }
    return a;
}

function evaluate(toks, w, carry) {
    var vals = [], ops = [], st = { carry: carry === true };
    function reduce() {
        var op = ops.pop(), b = vals.pop(), a = vals.pop();
        if (a === undefined || b === undefined) return false;
        var r = apply(op, a, b, w, st);
        if (r === null) return "div0";
        vals.push(r);
        return true;
    }
    for (var i = 0; i < toks.length; i++) {
        var t = toks[i];
        if (t.t === "n") vals.push(mask(t.v, w));
        else if (t.t === "(") ops.push("(");
        else if (t.t === ")") {
            while (ops.length && ops[ops.length - 1] !== "(") {
                var rr = reduce();
                if (rr === "div0") return { ok: false, error: "Cannot divide by zero" };
                if (rr !== true) return { ok: false, error: "Invalid input" };
            }
            if (!ops.length) return { ok: false, error: "Invalid input" };
            ops.pop();
        } else {
            while (ops.length && ops[ops.length - 1] !== "(" && PREC[ops[ops.length - 1]] >= PREC[t.o]) {
                var r2 = reduce();
                if (r2 === "div0") return { ok: false, error: "Cannot divide by zero" };
                if (r2 !== true) return { ok: false, error: "Invalid input" };
            }
            ops.push(t.o);
        }
    }
    while (ops.length) {
        if (ops[ops.length - 1] === "(") { ops.pop(); continue; }
        var r3 = reduce();
        if (r3 === "div0") return { ok: false, error: "Cannot divide by zero" };
        if (r3 !== true) return { ok: false, error: "Invalid input" };
    }
    if (vals.length !== 1) return { ok: false, error: "Invalid input" };
    return { ok: true, v: vals[0], carry: st.carry };
}

var OPS = {
    OR: "OR", NOR: "NOR", XOR: "XOR", AND: "AND", NAND: "NAND",
    LSH: "<<", RSH: ">>", RSHL: ">>>", ROL: "RoL", ROR: "RoR", RCL: "RCL", RCR: "RCR",
    ADD: "+", SUB: "−", MUL: "×", DIV: "÷", MOD: "MOD"
};
function opText(o) { return OPS[o] || o; }

// the expression as one line of text, every number written in `base`
function render(toks, base, w, group) {
    var out = [];
    for (var i = 0; i < toks.length; i++) {
        var t = toks[i];
        if (t.t === "n") out.push(base === 10 ? pretty(toStr(t.v, base, w, true), base, group) : toStr(t.v, base, w, true));
        else if (t.t === "o") out.push(opText(t.o));
        else out.push(t.t);
    }
    return out.join(" ").replace(/\( /g, "(").replace(/ \)/g, ")");
}
// the same tokens as plain JSON-safe data (and back), for the history tape
function pack(toks) {
    return toks.map(function (t) { return t.t === "n" ? { t: "n", h: t.v.h, l: t.v.l } : t.t === "o" ? { t: "o", o: t.o } : { t: t.t }; });
}
function unpack(arr, w) {
    var out = [];
    for (var i = 0; i < arr.length; i++) {
        var t = arr[i];
        if (t.t === "n") out.push({ t: "n", v: mask(mk(Number(t.h), Number(t.l)), w) });
        else if (t.t === "o" && PREC[t.o] !== undefined) out.push({ t: "o", o: t.o });
        else if (t.t === "(" || t.t === ")") out.push({ t: t.t });
    }
    return out;
}
