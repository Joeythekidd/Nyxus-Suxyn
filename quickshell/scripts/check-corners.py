#!/usr/bin/env python3
"""check-corners.py [ROOT] [--update-baseline] [--list]

ONE CURVE PER CORNER (corners-1212, the owner 2026-12-12: "the corners show rounded AND squared"). A gate for
scripts/check-all.sh.

A rounded panel looks square-backed when a second shape shows at its corner: a soft glow or shadow that the window or
a clip cuts off flat, a floor drawn at a different radius than the pane on top of it, or a clip on a rounded box
(Qt clips to the rectangle, never to the arc). This check counts, per file, the places that can do that, and fails
when a file has MORE of them than the recorded baseline (scripts/corners-baseline.json):

  shadow   a raw `RectangularShadow {` (use DeepShadow, which never draws past the room its host has)
  bloom    `bloomAtRest: true` written by hand (an outer glow at rest: only where the window has room for it)
  raised   a `SeptPane {` / `Pane {` / `PaneFine {` at `elevation: 2` or `3` that does not set bloomAtRest or bloomPx
           (those levels glow 20 px / 34 px outward by default)
  clip     a rounded `Rectangle {` / `SmoothRect {` with `clip: true` (children show square in the corners)
  radius   a `SurfaceFloor { cornerRadius: X }` or `DeepShadow { ... radius: X }` whose X is not the radius of the
           pane / slab it sits under (two curves at one corner)

It is a RATCHET: a count may go DOWN freely; it may never go UP, and a new file starts at zero. A deliberate
exception is recorded with --update-baseline, which the reviewer sees in the diff. Not opened: Lock*.qml, greeter/
(lock-screen rule), backups, lanes/, tests/. Exit 0 = clean, 1 = a count rose, 2 = usage / missing baseline.
"""
import json
import os
import re
import sys

CATS = ("shadow", "bloom", "raised", "clip", "radius")
SKIP_DIRS = ("greeter/", "lanes/", "tests/", "scripts/", "backups/", ".git/", "node_modules/", "archive/", "faces/")   # + every dot-folder (backups)
OWN = ("DeepShadow.qml",)                      # the one place a floating shadow is drawn
PANES = ("SeptPane", "Pane", "PaneFine")
RE_OPEN = re.compile(r"(?<![\w.])([A-Z]\w*)\s*\{")
RE_RADIUS = re.compile(r"(?<![\w.])(?:radius|cornerRadius)\s*:\s*([^;\n}]+)")
RE_ZERO = re.compile(r"^(0|0\.0|Theme\.r0)$")


def strip_comments(s):
    s = re.sub(r"/\*[\s\S]*?\*/", lambda m: "\n" * m.group(0).count("\n"), s)
    return re.sub(r"(?m)(^|[^:\"'])//[^\n]*", r"\1", s)


def blocks(src):
    """every `Type {` with its span, its own text (nested blocks blanked out) and its parent's index"""
    out, stack = [], []
    opens = {m.end() - 1: m for m in RE_OPEN.finditer(src)}
    for i, ch in enumerate(src):
        if ch == "{":
            m = opens.get(i)
            stack.append((m.group(1) if m else "", m.start() if m else i, i, len(out) if m else -1))
            if m:
                out.append({"type": m.group(1), "start": m.start(), "open": i, "end": len(src), "parent": -1})
                for t in reversed(stack[:-1]):
                    if t[3] >= 0:
                        out[-1]["parent"] = t[3]
                        break
        elif ch == "}" and stack:
            t = stack.pop()
            if t[3] >= 0:
                out[t[3]]["end"] = i
    # own text: blank the direct and deeper children
    kids = {}
    for idx, b in enumerate(out):
        kids.setdefault(b["parent"], []).append(idx)
    for idx, b in enumerate(out):
        s = src[b["open"] + 1:b["end"]]
        base = b["open"] + 1
        buf = list(s)
        for k in kids.get(idx, []):
            a, z = out[k]["start"] - base, out[k]["end"] + 1 - base
            for j in range(max(a, 0), min(z, len(buf))):
                if buf[j] != "\n":
                    buf[j] = " "
        b["own"] = "".join(buf)
    return out


def own_radius(b):
    m = RE_RADIUS.search(b["own"])
    return m.group(1).strip() if m else None


def scan_file(path):
    src = strip_comments(open(path, errors="replace").read())
    found = {c: [] for c in CATS}
    line = lambda pos: src.count("\n", 0, pos) + 1
    bl = blocks(src)
    for idx, b in enumerate(bl):
        t, own = b["type"], b["own"]
        if t == "RectangularShadow":
            found["shadow"].append((line(b["start"]), "RectangularShadow {"))
        for m in re.finditer(r"\bbloomAtRest\s*:\s*true\b", own):
            found["bloom"].append((line(b["open"] + 1 + m.start()), "bloomAtRest: true"))
        if t in PANES and re.search(r"\belevation\s*:\s*[23]\b", own) and not re.search(r"\bbloom(AtRest|Px)\s*:", own):
            found["raised"].append((line(b["start"]), "%s at elevation 2/3 with the default outer glow" % t))
        if t in ("Rectangle", "SmoothRect") and re.search(r"\bclip\s*:\s*true\b", own):
            r = own_radius(b)
            if r and not RE_ZERO.match(r) or re.search(r"\b(top|bottom)(Left|Right)Radius\s*:", own):
                found["clip"].append((line(b["start"]), "%s { radius: %s; clip: true }" % (t, r)))
        if t in ("SurfaceFloor", "DeepShadow"):
            mine = own_radius(b)
            if t == "SurfaceFloor" and b["parent"] >= 0:
                host = own_radius(bl[b["parent"]])
            else:                                   # DeepShadow: the next sibling block that states a radius
                host = None
                for c in bl[idx + 1:]:
                    if c["parent"] == b["parent"] and c["start"] > b["end"]:
                        host = own_radius(c)
                        if host:
                            break
            if mine and host and mine != host:
                found["radius"].append((line(b["start"]), "%s radius %s under a %s shape" % (t, mine, host)))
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
    base_path = os.path.join(root, "scripts", "corners-baseline.json")
    res = scan(root)
    counts = {f: {c: len(v[c]) for c in CATS if v[c]} for f, v in sorted(res.items())}
    totals = {c: sum(n.get(c, 0) for n in counts.values()) for c in CATS}
    if "--list" in sys.argv:
        for f, v in sorted(res.items()):
            for c in CATS:
                for ln, what in v[c]:
                    print("%-6s %s:%d  %s" % (c, f, ln, what))
    if "--update-baseline" in sys.argv:
        json.dump({"_note": "check-corners.py ratchet: counts may only go down. Regenerate on purpose with --update-baseline.",
                   "_totals": totals, "files": counts}, open(base_path, "w"), indent=1, sort_keys=True)
        print("corners baseline written: " + ", ".join("%s %d" % (c, totals[c]) for c in CATS) + " in %d files" % len(counts))
        return 0
    if not os.path.isfile(base_path):
        print("CORNERS  no baseline (scripts/corners-baseline.json): run with --update-baseline once")
        return 2
    base = json.load(open(base_path)).get("files", {})
    bad = 0
    for f, n in counts.items():
        for c in CATS:
            have, allowed = n.get(c, 0), base.get(f, {}).get(c, 0)
            if have > allowed:
                bad += 1
                print("CORNERS  %s: %s %d > %d allowed" % (f, c, have, allowed))
                for ln, what in res[f][c][-max(1, have - allowed) - 2:]:
                    print("           line %d  %s   (one curve per corner: see scripts/check-corners.py)" % (ln, what))
    btot = {c: sum(v.get(c, 0) for v in base.values()) for c in CATS}
    print("   corners: " + ", ".join("%s %d (baseline %d)" % (c, totals[c], btot[c]) for c in CATS))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
