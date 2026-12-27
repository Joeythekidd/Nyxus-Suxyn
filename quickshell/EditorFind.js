// EditorFind.js: the Editor's search with a regular expression, run by a WorkerScript (F15). A pattern somebody typed
// can take minutes on one long line, and in the shell's own thread that froze the whole desktop.
//
// In : { id, text, src, flags, limit, ms, rep }     rep: a string = also make the replaced text, null = only find
// Out: { id, at: [start, end, start, end, ...], more, a, b, span }
//      more = stopped early (limit or time); span = what text[a, b) becomes
//
// Between two matches the clock is read. INSIDE one match nothing can be stopped, so the text is given to the pattern
// in pieces of whole lines, where that cannot change what is found.

// Can this pattern see past the end of a line? `.`, \w, \d, \S, \b, ^ and $ (with the m flag) cannot.
function crossesLines(src) {
    var plain = src.replace(/\\\\/g, "");
    return /\\(?![bBdwS1-9])[a-zA-Z0-9]|\[\^|[\x00-\x1f]|\(\?<[=!]|\(\?[a-z-]*s/.test(plain);
}
// Whole lines, at least `size` characters where the text has them. The line break at the end is left out.
function pieceEnd(text, from, size) {
    var e = from + size >= text.length ? -1 : text.indexOf("\n", from + size);
    return e < 0 ? text.length : e;
}
function scan(m, now) {
    var re = new RegExp(m.src, m.flags), text = m.text, at = [], t0 = now(), more = false;
    var whole = crossesLines(m.src), from = 0, r;
    var made = typeof m.rep === "string" ? [] : null;
    for (;;) {
        var end = whole ? text.length : pieceEnd(text, from, 4096);
        var piece = whole ? text : text.substring(from, end);
        re.lastIndex = 0;
        while (!more && (r = re.exec(piece)) !== null) {
            if (r[0].length === 0) re.lastIndex++;
            else {
                at.push(from + r.index, from + r.index + r[0].length);
                if (made) made.push(expand(m.rep, r));
            }
            more = at.length >= 2 * m.limit || now() - t0 > m.ms;
        }
        if (more || end >= text.length) break;
        from = end + 1;
        more = now() - t0 > m.ms;
        if (more) break;
    }
    return { at: at, more: more, made: made };
}
// What String.replace would put for this one match ($1, $&, $<name>, $$), made from the match itself: matched again on
// its own, "a(?=b)" would no longer see the b.
function expand(rep, r) {
    return rep.replace(/\$(?:(\$)|(&)|(\d\d?)|<([^>]*)>)/g, function (all, dollar, whole, num, name) {
        if (dollar) return "$";
        if (whole) return r[0];
        if (name !== undefined) return !r.groups ? all : r.groups[name] === undefined ? "" : r.groups[name];
        var n = Number(num), rest = "";
        if (num.length === 2 && (n >= r.length || n < 1)) { n = Number(num[0]); rest = num[1]; }   // $12 with one group
        return n < 1 || n >= r.length ? all : (r[n] === undefined ? "" : r[n]) + rest;
    });
}
function answer(m, now) {
    var r = scan(m, now), n = r.at.length;
    var out = { id: m.id, at: r.at, more: r.more, a: 0, b: 0, span: null };
    if (r.made && n) {
        var parts = [], last = r.at[0];
        for (var i = 0; i < n; i += 2) {
            parts.push(m.text.substring(last, r.at[i]), r.made[i / 2]);
            last = r.at[i + 1];
        }
        out.a = r.at[0]; out.b = last; out.span = parts.join("");
    }
    return out;
}
if (typeof WorkerScript !== "undefined")
    WorkerScript.onMessage = function (m) {
        var r;
        try { r = answer(m, Date.now); }
        catch (e) { r = { id: m.id, at: [], more: false, a: 0, b: 0, span: null }; }
        WorkerScript.sendMessage(r);
    };
