#!/usr/bin/env python3
"""check-pdeathsig.py [ROOT] -- Q-043: every long-running child the shell starts must die with the shell.

A QML Process that follows/monitors something (inotifywait -m, udevadm/gdbus monitor, cava, a
`while :` loop, `sleep infinity`, tail -f, a Python daemon/stream ...) is NOT killed when quickshell is killed or crashes:
it is re-parented to init and leaks. The fix is to start it through
    setpriv --pdeathsig TERM <command ...>
so the kernel sends it SIGTERM the moment the shell dies. This linter flags a long-running pattern
with no quoted `"--pdeathsig"` argument within the 220 characters before it (a comment that merely
mentions pdeathsig does not count). Opt out with a `pdeathsig-ok` comment
within 400 characters before the pattern (say why, e.g. a one-shot that really ends by itself).
Python children (Q-034c): a `python3` command is long-running when its argument list names a
long-running mode -- a subcommand word such as daemon / stream / monitor / watch / follow / listen /
serve / subscribe / agent / loop, or `-u` (unbuffered: a line stream). One-shot helpers
(`net-io.py portal open`, `... status`) are not flagged. The interpreter may be named by an absolute
path ("/usr/bin/python3"), a versioned name (python3.12) or through env.
Comments are blanked BEFORE any matching (Q-034c D7): a long-running command inside a comment is not
checked, and a "--pdeathsig" inside a comment (quoted or not) never counts as the real argument.
Exit 0 = clean, 1 = findings.
"""
import os, re, sys

root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
SKIP = ("/legacy/", "/tests/", "/node_modules/")
# (regex that identifies the long-running command, short name)
PATS = [
    (re.compile(r'"inotifywait"(?=[^\]]{0,60}"-[a-z]*m)'), "inotifywait -m"),
    (re.compile(r'"udevadm",\s*"monitor"'), "udevadm monitor"),
    (re.compile(r'"gdbus",\s*"monitor"'), "gdbus monitor"),
    (re.compile(r'"dbus-monitor"'), "dbus-monitor"),
    (re.compile(r'"cava"'), "cava"),
    (re.compile(r'"(?:pactl)",\s*"subscribe"'), "pactl subscribe"),
    (re.compile(r'"(?:tail)",\s*"-[fF]'), "tail -f"),
    (re.compile(r'"(?:journalctl)"[^\]]{0,80}"(?:-f|--follow)"'), "journalctl -f"),
    (re.compile(r'"sleep",\s*"infinity"'), "sleep infinity"),
    (re.compile(r'while\s+(?::|true)\s*;'), "unbounded while loop"),
    (re.compile(r'wl-paste[^"\]]*--watch|"--watch"'), "watch mode"),
    # a python child whose argument list (up to the closing bracket) names a long-running mode
    (re.compile(r'"(?:[^"\s]*/)?python[0-9.]*"(?=[^\]]{0,300}"(?:-u|daemon|stream|monitor|watch|follow|listen|serve|subscribe|agent|loop|--follow|--watch)")'),
     "python daemon/stream"),
]


def blank_comments(src: str) -> str:
    """The same text with every // and /* */ comment replaced by spaces (newlines kept, so offsets and
    line numbers stay). Strings ("", '', ``) and regex literals are skipped, so a "//" inside them is
    not a comment."""
    out, i, n = list(src), 0, len(src)
    prev = ""                                      # the last non-blank code character (regex vs divide)
    while i < n:
        c = src[i]
        nx = src[i + 1] if i + 1 < n else ""
        if c == "/" and nx == "/":
            j = src.find("\n", i)
            j = n if j < 0 else j
            for k in range(i, j):
                out[k] = " "
            i = j
            continue
        if c == "/" and nx == "*":
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            for k in range(i, j):
                if src[k] != "\n":
                    out[k] = " "
            i = j
            continue
        if c in "\"'`":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\\":
                    j += 1
                elif src[j] == "\n" and c != "`":
                    break
                j += 1
            i = j + 1
            prev = c
            continue
        if c == "/" and (prev == "" or prev in "(,=:[!&|?{};+-*%<>~^"):
            j, cls = i + 1, False                  # a regex literal: /.../flags
            while j < n and src[j] != "\n":
                if src[j] == "\\":
                    j += 2
                    continue
                if src[j] == "[":
                    cls = True
                elif src[j] == "]":
                    cls = False
                elif src[j] == "/" and not cls:
                    break
                j += 1
            i = j + 1
            prev = "/"
            continue
        if not c.isspace():
            prev = c
        i += 1
    return "".join(out)

bad = 0
n = 0
for dp, dn, fn in os.walk(root):
    dn[:] = [d for d in dn if not d.startswith(".")]
    if any(s in dp + "/" for s in SKIP):
        continue
    for f in fn:
        if not f.endswith((".qml", ".js")):
            continue
        p = os.path.join(dp, f)
        try:
            raw = open(p, encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        s = blank_comments(raw)                    # code only: comments can neither trip nor satisfy a rule
        for rx, name in PATS:
            if name is None:
                continue
            for m in rx.finditer(s):
                ln = s.count("\n", 0, m.start()) + 1
                n += 1
                # the real argument ("--pdeathsig" as a quoted command word in CODE), not a comment that
                # mentions it; the opt-out is a comment by design, so it is looked for in the raw text
                if '"--pdeathsig"' in s[max(0, m.start() - 220):m.start()] or "pdeathsig-ok" in raw[max(0, m.start() - 400):m.start() + 200]:
                    continue
                bad += 1
                print("FAIL  %s:%d  long-running '%s' not started via `setpriv --pdeathsig TERM`" % (os.path.relpath(p, root), ln, name))
print("   %d long-running Process commands checked, %d without a death signal" % (n, bad))
sys.exit(1 if bad else 0)
