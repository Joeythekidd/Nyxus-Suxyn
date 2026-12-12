#!/usr/bin/env python3
"""check-one-surface.py [ROOT] [--update-baseline] [--list]

ONE GLASS SURFACE PER PANEL (the owner 2026-12-12). A gate for scripts/check-all.sh.

The rule: a panel (a widget card, the Settings window, Start, a flyout, a menu, a dialog, an app window) is ONE sheet of
the glass. What sits inside it is printed on that glass: it draws no glass and no dark fill of its own. This check fails
when a file draws MORE of any of these than the recorded baseline allows (scripts/one-surface-baseline.json):

  glass      a glass slab instantiated (StartSlab / SetSlab / SeptSlab / WidgetGlass / GlassMaterial / MbGlass) or one of
             the glass's own layers drawn directly (SeptPane / SeptGlassEdge / SeptMirrorEdge / SeptCutRect / GlassEdge /
             GlassBody / CrystalGem)
  kept-pool  a black pool (MbPool) that still draws AT REST: `plain: false`, a conditional `plain`, or kind deep / soft
             with no `plain` (a control's own body, a chosen state, a picture's black). A pool that is a surface inside a
             panel must be plain (tile / chip / dish are plain by default) so it is not drawn on the one-surface glass.
  dark-fill  a dark-fill token used directly (Theme.mbK0/mbK1/mbK2/mbOnyx/mbJet/mbGlassFace/mbGlassFloor) instead of
             going through MbPool
  warm-hex   a hard-coded yellow / gold / cream / copper colour literal (hue 12-70 deg, saturation >= 0.18) outside the
             token module: the "old yellowish colour" must not come back through a literal

  old-ink    an OLD lettering / light token used directly where the look is not switched on the same statement
             (Theme.textValue / textLabel / textHintInk / textSoft / textMuted / text / textBase / textDim / platinum, and
             the warm lights warnMi / gold / goldGlow / teal / tealGlow / amber / amberGlow / matteWarn / matteCrit).
             Under the live look these still resolve cream / beige / gold: use the look's own token (Theme.sw* / mb*).

It is a RATCHET: a count may go DOWN freely (the baseline is the debt still to clear); it may never go UP, and a new
file starts at zero. A real new panel or control is added on purpose with `--update-baseline`, which the reviewer sees
in the diff. Not opened (lock-screen rule): Lock*.qml, greeter/. Not judged (out of this rule's scope): Bar*.qml, the
token module and the glass / pool components themselves, backups, lanes/, tests/.
Exit 0 = clean, 1 = a count rose, 2 = usage / missing baseline.
"""
import colorsys
import json
import os
import re
import sys

GLASS = ("StartSlab", "SetSlab", "SeptSlab", "WidgetGlass", "GlassMaterial", "MbGlass",
         # the glass's own layers, drawn directly (a hand-assembled slab, or an edge drawn a second time inside a panel)
         "SeptPane", "SeptGlassEdge", "SeptMirrorEdge", "SeptCutRect", "GlassEdge", "GlassBody", "CrystalGem")
DARK = ("mbK0", "mbK1", "mbK2", "mbOnyx", "mbJet", "mbGlassFace", "mbGlassFloor")
# the components that ARE the material (they may draw it) and the token module
OWN = {"Theme.qml", "StartSlab.qml", "SetSlab.qml", "SeptSlab.qml", "SeptPane.qml", "WidgetGlass.qml", "SeptGlassEdge.qml",
       "SeptMirrorEdge.qml", "SeptCutRect.qml", "GlassEdge.qml", "GlassBody.qml", "CrystalGem.qml",
       "GlassMaterial.qml", "MbPool.qml", "MbGlass.qml", "MailPalette.js", "ReaderPalette.js"}
SKIP_DIRS = ("lanes/", "tests/", "greeter/", ".setpage-bak", ".tape-bak", ".git/", ".claude/", "floor-art/", "node_modules/")
CATS = ("glass", "kept-pool", "dark-fill", "warm-hex", "old-ink")
OLD_INK = ("textValue", "textLabel", "textHintInk", "textSoft", "textMuted", "textBase", "textDim", "text", "platinum",
           "warnMi", "goldGlow", "gold", "tealGlow", "teal", "amberGlow", "amber", "matteWarn", "matteCrit")

RE_GLASS = re.compile(r"(?<![\w.])(" + "|".join(GLASS) + r")\s*\{")
RE_POOL = re.compile(r"(?<![\w.])MbPool\s*\{")
RE_DARK = re.compile(r"\bTheme\.(" + "|".join(DARK) + r")\b")
RE_HEX = re.compile(r"[\"']#([0-9a-fA-F]{8}|[0-9a-fA-F]{6})[\"']")
RE_OLD = re.compile(r"\bTheme\.(" + "|".join(sorted(OLD_INK, key=len, reverse=True)) + r")\b")
RE_SWITCHED = re.compile(r"mxBleed|oneSurface|Theme\.sw[A-Z]|Theme\.mb[A-Z]")
RE_CHILD = re.compile(r"(?<![\w.])[A-Z][A-Za-z0-9_]*\s*\{")


def strip_comments(s):
    """Drop // and /* */ comments but keep line numbers and string contents."""
    out = []
    i, n = 0, len(s)
    while i < n:
        c = s[i]
        if c in "\"'":
            j = i + 1
            while j < n and s[j] != c and s[j] != "\n":
                j += 2 if s[j] == "\\" else 1
            out.append(s[i:j + 1]); i = j + 1
        elif s.startswith("//", i):
            j = s.find("\n", i); j = n if j < 0 else j
            i = j
        elif s.startswith("/*", i):
            j = s.find("*/", i); j = n - 2 if j < 0 else j
            out.append("\n" * s.count("\n", i, j + 2)); i = j + 2
        else:
            out.append(c); i += 1
    return "".join(out)


def warm(hexs):
    h = hexs[-6:]
    r, g, b = (int(h[k:k + 2], 16) / 255.0 for k in (0, 2, 4))
    hue, sat, val = colorsys.rgb_to_hsv(r, g, b)
    return 12 <= hue * 360 <= 70 and sat >= 0.18 and val >= 0.22


def pool_verdict(body):
    """What one MbPool does AT REST: 'bare' (not drawn / pointer only) or 'kept'."""
    m = RE_CHILD.search(body)
    own = body[:m.start()] if m else body
    km = re.search(r"\bkind:\s*([^;\n]+)", own)
    pm = re.search(r"\bplain:\s*([^;\n]+)", own)
    kinds = re.findall(r"\"([a-z]+)\"", km.group(1)) if km else ["tile"]
    rest = kinds[-1] if kinds else "?"
    if pm:
        return "bare" if pm.group(1).strip() == "true" else "kept"
    if rest in ("none", "tile", "chip", "dish"):
        return "bare"
    return "kept"


def scan_file(path):
    src = strip_comments(open(path, errors="replace").read())
    found = {c: [] for c in CATS}
    line = lambda pos: src.count("\n", 0, pos) + 1
    for m in RE_GLASS.finditer(src):
        found["glass"].append((line(m.start()), m.group(1)))
    for m in RE_POOL.finditer(src):
        i = m.end(); d = 1; j = i
        while j < len(src) and d > 0:
            d += (src[j] == "{") - (src[j] == "}"); j += 1
        if pool_verdict(src[i:j - 1]) == "kept":
            found["kept-pool"].append((line(m.start()), " ".join(src[m.start():m.start() + 110].split())))
    for m in RE_DARK.finditer(src):
        found["dark-fill"].append((line(m.start()), "Theme." + m.group(1)))
    for m in RE_HEX.finditer(src):
        if warm(m.group(1)):
            found["warm-hex"].append((line(m.start()), "#" + m.group(1)))
    lines = src.split("\n")
    for i, ln in enumerate(lines):
        if RE_OLD.search(ln) and not RE_SWITCHED.search(" ".join(lines[max(0, i - 2):i + 1])):
            for m in RE_OLD.finditer(ln):
                found["old-ink"].append((i + 1, "Theme." + m.group(1)))
    return found


def scan(root):
    res = {}
    for dp, dn, fn in os.walk(root):
        rel = os.path.relpath(dp, root).replace(os.sep, "/") + "/"
        rel = "" if rel == "./" else rel
        if any(rel.startswith(s) or ("/" + s) in ("/" + rel) for s in SKIP_DIRS):
            dn[:] = []; continue
        for f in fn:
            if not f.endswith((".qml", ".js")) or f in OWN:
                continue
            if f.startswith("Lock") or f.startswith("Bar") or ".bak" in f:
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
    base_path = os.path.join(root, "scripts", "one-surface-baseline.json")
    res = scan(root)
    counts = {f: {c: len(v[c]) for c in CATS if v[c]} for f, v in sorted(res.items())}
    totals = {c: sum(n.get(c, 0) for n in counts.values()) for c in CATS}
    if "--update-baseline" in sys.argv:
        json.dump({"_note": "check-one-surface.py ratchet: counts may only go down. Regenerate on purpose with --update-baseline.",
                   "_totals": totals, "files": counts}, open(base_path, "w"), indent=1, sort_keys=True)
        print("one-surface baseline written: " + ", ".join("%s %d" % (c, totals[c]) for c in CATS) + " in %d files" % len(counts))
        return 0
    if "--list" in sys.argv:
        for f, v in sorted(res.items()):
            for c in CATS:
                for ln, what in v[c]:
                    print("%-9s %s:%d  %s" % (c, f, ln, what))
        return 0
    if not os.path.isfile(base_path):
        print("check-one-surface: no baseline (%s); run with --update-baseline" % base_path); return 2
    base = json.load(open(base_path)).get("files", {})
    bad = 0
    for f, n in counts.items():
        for c, k in n.items():
            allowed = base.get(f, {}).get(c, 0)
            if k > allowed:
                bad += 1
                print("ONE-SURFACE  %s: %s %d > %d allowed" % (f, c, k, allowed))
                for ln, what in res[f][c]:
                    print("             %s:%d  %s" % (f, ln, what))
    btot = json.load(open(base_path)).get("_totals", {})
    print("   one-surface: " + ", ".join("%s %d (baseline %s)" % (c, totals[c], btot.get(c, "?")) for c in CATS))
    if bad:
        print("   a panel is ONE glass surface: content inside it draws no glass and no dark fill of its own, and no warm"
              " colour literal. Make the pool `plain`, use the panel's glass, use a Theme token; or, for a real new panel /"
              " control, re-record on purpose: scripts/check-one-surface.py --update-baseline")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
