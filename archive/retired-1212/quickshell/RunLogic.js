.pragma library
// RunLogic — what the Run dialog (Super+Shift+D) does with the line that was typed. Pure functions, no I/O:
// RunDialog.qml feeds them and does the probing / launching; tests/test_run_logic.js checks every rule.
//
// Windows' Run box takes a program, a folder, a document or a web address; so does this one:
//   - a web address        (https://…, mailto:…, www.example.org, example.org/path)  -> xdg-open
//   - a path               (/etc, ~/Documents, ./notes.txt, $HOME/bin)               -> run it if it is an
//                              executable file, otherwise open it with the default app (folder -> Files)
//   - anything else        a command line, handed to `sh -c` so pipes, quotes and VAR=value prefixes work
// Nothing is run until the first word is known to exist, so a typo gets a plain sentence instead of silence.

function trim(s) { return String(s === undefined || s === null ? "" : s).replace(/^\s+|\s+$/g, ""); }

// ~ and $HOME / ${HOME} at the start of a word
function expandHome(p, home) {
    p = String(p);
    home = String(home || "");
    if (p === "~") return home;
    if (p.indexOf("~/") === 0) return home + p.substring(1);
    if (p.indexOf("$HOME/") === 0) return home + p.substring(5);
    if (p === "$HOME") return home;
    if (p.indexOf("${HOME}/") === 0) return home + p.substring(7);
    if (p === "${HOME}") return home;
    return p;
}

// The first word of a command line, honouring quotes and skipping leading VAR=value assignments.
function firstWord(line) {
    var s = trim(line), i = 0, n = s.length;
    for (;;) {
        while (i < n && /\s/.test(s.charAt(i))) i++;
        var start = i, word = "", q = "";
        while (i < n) {
            var c = s.charAt(i);
            if (q) { if (c === q) q = ""; else word += c; }
            else if (c === "'" || c === '"') q = c;
            else if (c === "\\" && i + 1 < n) { i++; word += s.charAt(i); }
            else if (/\s/.test(c)) break;
            else word += c;
            i++;
        }
        if (/^[A-Za-z_][A-Za-z0-9_]*=/.test(word) && i < n) continue;   // FOO=bar cmd
        return word;
    }
}

var SCHEME = /^[A-Za-z][A-Za-z0-9+.-]*:\/\/\S+$/;
var MAILTEL = /^(mailto|tel|sms|magnet):\S+$/i;
var DOMAIN = /^(www\.)?([A-Za-z0-9-]+\.)+[A-Za-z]{2,}(:\d+)?(\/\S*)?$/;

// a name that ends in a file extension is not a web address (setup.sh, notes.txt, report.pdf)
var FILE_EXT = /\.(txt|md|sh|py|pl|rb|js|ts|json|ya?ml|toml|ini|log|conf|cfg|desktop|service|pdf|odt|ods|docx?|xlsx?|pptx?|csv|png|jpe?g|gif|webp|svg|zip|tar|gz|xz|bz2|zst|iso|deb|rpm|mp3|mp4|mkv|flac|wav|ogg|qml|rs|go|cc|cpp|appimage|exe|bin|out|so|bak|tmp|lock)$/i;
function isUrl(text) {
    var t = trim(text);
    if (!t.length || /\s/.test(t)) return false;
    if (SCHEME.test(t) || MAILTEL.test(t)) return true;
    if (!DOMAIN.test(t)) return false;
    var host = t.replace(/[\/:].*$/, "");
    return /^www\./i.test(t) || !FILE_EXT.test(host);
}
function urlOf(text) {
    var t = trim(text);
    return (SCHEME.test(t) || MAILTEL.test(t)) ? t : "https://" + t;
}

function isPathLike(text) {
    var t = trim(text);
    return /^(\/|~(\/|$)|\.\.?(\/|$)|\$HOME(\/|$)|\$\{HOME\}(\/|$))/.test(t);
}

// What to do with the typed line.
//   { kind: "empty" }
//   { kind: "url",     url }
//   { kind: "path",    path }             (shell decides: executable file runs, anything else opens)
//   { kind: "command", line, word }       (word = what must be on PATH)
// opts.home: the home folder.  opts.terminal: true wraps a command in a terminal.
function stripQuotes(t) {
    var q = t.charAt(0);
    if ((q === "'" || q === '"') && t.length > 1 && t.charAt(t.length - 1) === q && t.indexOf(q, 1) === t.length - 1)
        return t.substring(1, t.length - 1);
    return t;
}
function classify(text, opts) {
    var t = trim(text), home = (opts && opts.home) || "";
    if (!t.length) return { kind: "empty" };
    if (isUrl(t)) return { kind: "url", url: urlOf(t) };
    // one path, bare or wholly quoted ("Browse" quotes a path that has spaces in it)
    var core = stripQuotes(t), quoted = core !== t;
    if (isPathLike(core) && !/[|&;<>`]/.test(core) && (quoted ? true : !/(^|[^\\])\s/.test(core)))
        return { kind: "path", path: expandHome(core.replace(/\\ /g, " "), home) };
    var w = firstWord(t);
    return { kind: "command", line: t, word: expandHome(w, home) };
}

// The sentence for a thing that cannot be found.
function missingText(c, typed) {
    var t = trim(typed);
    if (c && c.kind === "path")
        return "Nyxus can't find " + "‘" + t + "’. Check that the path is right and try again.";
    var w = c && c.word ? c.word : firstWord(t);
    return "Nyxus can't find " + "‘" + w + "’. Check the name and try again.";
}

// The shell program that probes what is typed. $1 = kind (path|command), $2 = path or word. Prints one of
//   exec  - runs as a program      open  - opens with the default app (file or folder)
//   none  - not there              (for a command word: exec when `command -v` finds it)
var PROBE = 'case "$1" in path) if [ -d "$2" ]; then echo open; elif [ -x "$2" ] && [ -f "$2" ]; then echo exec; '
          + 'elif [ -e "$2" ]; then echo open; else echo none; fi;; '
          + '*) if command -v -- "$2" >/dev/null 2>&1; then echo exec; else echo none; fi;; esac';

// The argv that starts it. how = "exec" | "open" (from the probe). Detached by the caller.
function launchArgv(c, how, opts) {
    var terminal = !!(opts && opts.terminal);
    if (c.kind === "url") return ["xdg-open", c.url];
    if (c.kind === "path") {
        if (how === "open") return ["xdg-open", c.path];
        return terminalWrap(shq(c.path), terminal);
    }
    return terminalWrap(c.line, terminal);
}
function shq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
// A command that should stay visible: the DEFAULT terminal (Settings > Apps & defaults, through nyxus-default-app;
// Ghostty when that helper is missing) runs it and waits for Enter once it is done. The line travels as ONE
// separate argument ("$@" = sh -c LINE), never spliced into the launcher's own shell text.
var TERM_SH = 'command -v nyxus-default-app >/dev/null 2>&1 && exec nyxus-default-app terminal -e "$@"; exec ghostty -e "$@"';
function terminalWrap(line, terminal) {
    if (!terminal) return ["setsid", "-f", "sh", "-c", line];
    return ["setsid", "-f", "sh", "-c", TERM_SH, "nyxus-run-term", "sh", "-c",
            line + '; printf "\\n[ done - press Enter to close ]"; read _'];
}

// ── history ──────────────────────────────────────────────────────────────────
// History is newest first, no repeats, capped.
function pushHistory(list, line, cap) {
    var t = trim(line), out = [];
    if (!t.length) return list.slice(0, cap || 30);
    out.push(t);
    for (var i = 0; i < list.length; i++)
        if (list[i] !== t) out.push(list[i]);
    return out.slice(0, cap || 30);
}
// Inline completion, as Windows does it: the newest history line that starts with what was typed
// (case-insensitive), or "" when there is none or the line already is that whole line.
function complete(list, typed) {
    var t = String(typed || "");
    if (!t.length) return "";
    var lo = t.toLowerCase();
    for (var i = 0; i < list.length; i++)
        if (list[i].length > t.length && list[i].toLowerCase().indexOf(lo) === 0)
            return list[i];
    return "";
}
// The drop-down list: history that contains the typed text (all of it when nothing is typed).
function matches(list, typed) {
    var t = String(typed || "").toLowerCase(), out = [];
    for (var i = 0; i < list.length; i++)
        if (!t.length || list[i].toLowerCase().indexOf(t) >= 0) out.push(list[i]);
    return out;
}
