#!/usr/bin/env python3
"""check-scale.py [ROOT] [--update-baseline] [--list]

ONE SPACING, TYPE AND TIMING SCALE (one-surface-1212, the owner 2026-12-12). A gate for scripts/check-all.sh.

The build has one scale (Theme.qml): gaps s1..s12 = 2 4 6 8 12 16 20 24 32 40 48, text tMicro..tJumbo
= 10 11 12 13 15 20 30 64, times durInstant..durCeremony. This check counts, per file, the places that still set
one of those by hand and fails when a file has MORE of them than the recorded baseline (scripts/scale-baseline.json):

  gap    a spacing / margin / padding given as a number that is not on the gap scale (0 and 1 are a hairline and pass)
  type   a text size given as a number (font.pixelSize / pixelSize) instead of a Theme.t* token
  time   a state transition (a `Behavior on ...`) whose duration is a number instead of a Theme.dur* token

It is a RATCHET: a count may go DOWN freely; it may never go UP, and a new file starts at zero. A deliberate
exception is recorded with --update-baseline, which the reviewer sees in the diff. Scene art and its timing
(loops, sequences) are not judged. Not opened: Lock*.qml, greeter/ (lock-screen rule), backups, lanes/, tests/.
Exit 0 = clean, 1 = a count rose, 2 = usage / missing baseline.
"""
import json
import os
import re
import sys

CATS = ("gap", "type", "time")
GAP_SCALE = {0, 1, 2, 4, 6, 8, 12, 16, 20, 24, 32, 40, 48}
RE_GAP = re.compile(r"(?<![\w.])(?:anchors\.)?(spacing|rowSpacing|columnSpacing|margins|(?:left|right|top|bottom)Margin|"
                    r"padding|(?:left|right|top|bottom|horizontal|vertical)Padding)\s*:\s*(\d+)\s*(?=[;}\n]|$)", re.M)
RE_TYPE = re.compile(r"(?<![\w])(?:font\.)?pixelSize\s*:\s*(\d+)\s*(?=[;}\n]|$)", re.M)
RE_TIME = re.compile(r"\bduration\s*:\s*(\d+)\b")
SKIP_DIRS = ("greeter/", "lanes/", "tests/", "scripts/", "backups/", ".git/", "node_modules/", "archive/", "faces/")   # + every dot-folder (backups)
OWN = ("Theme.qml",)


def strip_comments(s):
    s = re.sub(r"/\*[\s\S]*?\*/", lambda m: "\n" * m.group(0).count("\n"), s)
    return re.sub(r"(?m)(^|[^:\"'])//[^\n]*", r"\1", s)


def scan_file(path):
    src = strip_comments(open(path, errors="replace").read())
    found = {c: [] for c in CATS}
    line = lambda pos: src.count("\n", 0, pos) + 1
    for m in RE_GAP.finditer(src):
        if int(m.group(2)) not in GAP_SCALE:
            found["gap"].append((line(m.start()), "%s: %s" % (m.group(1), m.group(2))))
    for m in RE_TYPE.finditer(src):
        found["type"].append((line(m.start()), "pixelSize: " + m.group(1)))
    for i, ln in enumerate(src.split("\n")):
        if "Behavior on" in ln and not re.search(r"loops|SequentialAnimation|PauseAnimation", ln):
            for m in RE_TIME.finditer(ln):
                found["time"].append((i + 1, "duration: " + m.group(1)))
    return found


def scan(root):
    res = {}
    for dp, dn, fn in os.walk(root):
        rel = os.path.relpath(dp, root).replace(os.sep, "/") + "/"
        rel = "" if rel == "./" else rel
        if any(rel.startswith(s) or ("/" + s) in ("/" + rel) for s in SKIP_DIRS) or any(p.startswith(".") for p in rel.split("/") if p):
            dn[:] = []
            continue
        for f in fn:
            if not f.endswith(".qml") or f in OWN or f.startswith("Lock") or ".bak" in f:
                continue
            found = scan_file(os.path.join(dp, f))
            if any(found[c] for c in CATS):
                res[rel + f] = found
    return res


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.abspath(args[0]) if args else os.path.dirname(here)
    if not os.path.isfile(os.path.join(root, "shell.qml")) and os.path.isfile(os.path.join(root, "quickshell", "shell.qml")):
        root = os.path.join(root, "quickshell")
    base_path = os.path.join(root, "scripts", "scale-baseline.json")
    res = scan(root)
    counts = {f: {c: len(v[c]) for c in CATS if v[c]} for f, v in sorted(res.items())}
    totals = {c: sum(n.get(c, 0) for n in counts.values()) for c in CATS}
    if "--list" in sys.argv:
        for f, v in sorted(res.items()):
            for c in CATS:
                for ln, what in v[c]:
                    print("%-5s %s:%d  %s" % (c, f, ln, what))
    if "--update-baseline" in sys.argv:
        json.dump({"_note": "check-scale.py ratchet: counts may only go down. Regenerate on purpose with --update-baseline.",
                   "_totals": totals, "files": counts}, open(base_path, "w"), indent=1, sort_keys=True)
        print("scale baseline written: " + ", ".join("%s %d" % (c, totals[c]) for c in CATS) + " in %d files" % len(counts))
        return 0
    if not os.path.isfile(base_path):
        print("SCALE  no baseline (scripts/scale-baseline.json): run with --update-baseline once")
        return 2
    base = json.load(open(base_path)).get("files", {})
    bad = 0
    for f, n in counts.items():
        for c in CATS:
            have, allowed = n.get(c, 0), base.get(f, {}).get(c, 0)
            if have > allowed:
                bad += 1
                print("SCALE  %s: %s %d > %d allowed" % (f, c, have, allowed))
                for ln, what in res[f][c][-max(1, have - allowed) - 2:]:
                    print("         line %d  %s   (use the Theme token: s1..s12 / t* / dur*)" % (ln, what))
    btot = {c: sum(v.get(c, 0) for v in base.values()) for c in CATS}
    print("   scale: " + ", ".join("%s %d (baseline %d)" % (c, totals[c], btot[c]) for c in CATS))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
