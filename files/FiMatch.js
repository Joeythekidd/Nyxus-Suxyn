.pragma library
// Select matching (app-files deep 12-05): the pattern a person types in "Select matching…" (Ctrl+S) -> the names
// it selects. Glob as in Explorer / Nautilus: * any text, ? one character, [abc] one of; several patterns
// separated by commas or semicolons (a space is part of the name: "photo ?.jpg"); case is ignored; a pattern with no wildcard matches inside the
// name ("report" selects "Q3 report.pdf"). Every other character is literal (a regex can never be typed in).

function parts(text) {
    return String(text || "").split(/[,;]/).map(function (p) { return p.trim(); }).filter(function (p) { return p.length > 0; });
}

function globRe(pat) {
    var out = "", i = 0, wild = /[*?\[]/.test(pat);
    for (; i < pat.length; i++) {
        var c = pat.charAt(i);
        if (c === "*") out += "[\\s\\S]*";            // any text, a line break too
        else if (c === "?") out += "[\\s\\S]";
        else if (c === "[") {
            var j = pat.indexOf("]", i + 2);
            if (j < 0) { out += "\\["; continue; }
            var body = pat.substring(i + 1, j).replace(/[\\\]^]/g, function (m) { return "\\" + m; });
            if (body.charAt(0) === "!") body = "^" + body.substring(1);
            out += "[" + body + "]";
            i = j;
        } else out += c.replace(/[.+^${}()|\\\/\]]/g, "\\$&");
    }
    return new RegExp(wild ? "^" + out + "$" : out, "i");
}

// names: array of strings; returns the indexes that match any pattern ([] for an empty pattern)
function matchIndexes(names, text) {
    var ps = parts(text).map(globRe), hit = [];
    if (!ps.length) return hit;
    for (var i = 0; i < names.length; i++) {
        for (var k = 0; k < ps.length; k++) if (ps[k].test(String(names[i]))) { hit.push(i); break; }
    }
    return hit;
}
