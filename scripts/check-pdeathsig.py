#!/usr/bin/env python3
"""check-pdeathsig.py [ROOT] -- Q-043: every long-running child the shell starts must die with the shell.

A QML Process that follows/monitors something (inotifywait -m, udevadm/gdbus monitor, cava, a
`while :` loop, `sleep infinity`, tail -f ...) is NOT killed when quickshell is killed or crashes:
it is re-parented to init and leaks. The fix is to start it through
    setpriv --pdeathsig TERM <command ...>
so the kernel sends it SIGTERM the moment the shell dies. This linter flags a long-running pattern
with no `pdeathsig` within the 220 characters before it. Opt out with a `pdeathsig-ok` comment
within 400 characters before the pattern (say why, e.g. a one-shot that really ends by itself).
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
    (re.compile(r'"(?:python3?)"[^\]]{0,60}"-u"'), None),  # python daemons: handled below (informational only)
]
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
            s = open(p, encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        for rx, name in PATS:
            if name is None:
                continue
            for m in rx.finditer(s):
                ln = s.count("\n", 0, m.start()) + 1
                line = s.splitlines()[ln - 1].lstrip()
                if line.startswith("//"):
                    continue
                n += 1
                if "pdeathsig" in s[max(0, m.start() - 220):m.start()] or "pdeathsig-ok" in s[max(0, m.start() - 400):m.start() + 200]:
                    continue
                bad += 1
                print("FAIL  %s:%d  long-running '%s' not started via `setpriv --pdeathsig TERM`" % (os.path.relpath(p, root), ln, name))
print("   %d long-running Process commands checked, %d without a death signal" % (n, bad))
sys.exit(1 if bad else 0)
