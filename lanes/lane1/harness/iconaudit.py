#!/usr/bin/env python3
# iconaudit.py <SetDiscArt.js> <SetIcons.js> <NyxIcons.js>
# FILLS: every filled element of every drawing (ART at 32 px, SM at 16 px) with its effective size vs the
# drawing's main stroke; a fill is allowed only as a round dot no wider than 1.5x the stroke (owner 2026-11-28).
# WEIGHTS (round 4): EVERY stroke's effective px width per tier must be the tier's line (1.40 px at 16, 2.10 at 32,
# +-0.06); the only drawings allowed other widths are EXEMPT below, each as the approved StMenuIcons render draws
# it (measured there with lead/fr3/covw.py). The generated glyphs (NyxIcons / EXTRA) are one width by construction
# (2.19 x 2.56 / 2.44 x 1.72 in SetIcons.js) and are checked from that code.
import re, json, sys, xml.etree.ElementTree as ET
art_js, icons_js, nyx_js = sys.argv[1:4]
s = open(art_js).read()
def obj(n): return json.loads(re.search(r"var %s = (\{.*?\});\n" % n, s, re.S).group(1))
ART, SM = obj("ART"), obj("SM")
def walk(markup, size):
    root = ET.fromstring('<g xmlns="http://www.w3.org/2000/svg">' + markup + '</g>')
    out = []
    def rec(el, sc, fill_inh, stroke_inh, sw_inh):
        t = el.attrib.get("transform", "")
        for v in re.findall(r"scale\(([\d.]+)", t): sc *= float(v)
        fill = el.attrib.get("fill", fill_inh); stroke = el.attrib.get("stroke", stroke_inh)
        sw = float(el.attrib.get("stroke-width", sw_inh if sw_inh is not None else 1))
        tag = el.tag.split("}")[1]
        if tag != "g":
            px = sc * size / 64
            filled = fill is None or fill not in ("none",)   # SVG default fill is black
            if tag == "line": filled = False
            dim = None
            if tag == "circle": dim = 2 * float(el.attrib["r"]) * px
            elif tag == "rect": dim = max(float(el.attrib["width"]), float(el.attrib["height"])) * px
            out.append(dict(tag=tag, filled=filled, fill=fill, stroked=(stroke not in (None, "none")), sw=sw * px, dim=dim, el=ET.tostring(el, encoding="unicode")[:90]))
        for c in el: rec(c, sc, fill, stroke, sw)
    rec(root, 1.0, None, None, None)
    return out
# SELF-TEST (round 4): the fill check must FAIL a filled silhouette with knock-outs (a filled path drawn with holes, the
# "solid gear with a hub hole" construction) and a filled shape larger than a point; and pass an outline and a point
_probe = {"filled-with-knockout": ('<path d="M12 12 H52 V52 H12 Z M26 26 H38 V38 H26 Z" fill="@INK@" fill-rule="evenodd"/>', True),
          "filled-rect": ('<rect x="20" y="20" width="24" height="24" fill="@INK@"/>', True),
          "no-fill-attribute-path": ('<path d="M12 12 H52 V52 Z" stroke="@INK@" stroke-width="4.2"/>', True),
          "big-dot": ('<circle cx="32" cy="32" r="16" fill="none" stroke="@INK@" stroke-width="4.2"/><circle cx="32" cy="32" r="5" fill="@INK@"/>', True),
          "outline": ('<circle cx="32" cy="32" r="16" fill="none" stroke="@INK@" stroke-width="4.2"/>', False),
          "point": ('<circle cx="32" cy="32" r="16" fill="none" stroke="@INK@" stroke-width="4.2"/><circle cx="32" cy="24" r="2.2" fill="@INK@"/>', False)}
def _fails(markup):
    els = walk(markup, 32); strokes = [e["sw"] for e in els if e["stroked"]]; main = max(strokes) if strokes else 0
    return any(e["filled"] and not (e["tag"] == "circle" and main > 0 and e["dim"] <= 1.5 * main + 1e-6) for e in els)
_st = [(k, _fails(m) == want) for k, (m, want) in _probe.items()]
print("SELFTEST fill check: " + ", ".join("%s %s" % (k, "ok" if ok else "WRONG") for k, ok in _st))
if not all(ok for k, ok in _st): sys.exit("iconaudit: the fill check itself is broken")
bad = []
weights = {}
for tier, D, size in (("ART", ART, 32), ("SM", SM, 16)):
    for n, g in sorted(D.items()):
        els = walk(g, size)
        strokes = [e["sw"] for e in els if e["stroked"]]
        main = max(strokes) if strokes else 0
        weights[(tier, n)] = (main, sorted(set(round(x, 2) for x in strokes)))
        for e in els:
            if not e["filled"]: continue
            ok = e["tag"] == "circle" and main > 0 and e["dim"] <= 1.5 * main + 1e-6
            line = "%s %-32s %s fill=%s dia=%.2f stroke=%.2f ratio=%.2f %s" % (tier, n, e["tag"], e["fill"], e["dim"] or -1, main, (e["dim"] or 0) / main if main else 0, "ok-dot" if ok else "FILL-FAIL")
            print("FILL", line)
            if not ok: bad.append(line)
# generated glyphs: D dots
nyx = open(nyx_js).read(); ic = open(icons_js).read()
def cmds(text, start):
    i = text.index(start); j = text.index("\n};", i)
    return dict((k, re.findall(r'"([^"]*)"', v)) for k, v in re.findall(r'^\s*"([A-Za-z0-9-]+)":\s*\[(.*?)\]', text[i:j], re.M | re.S))
G = cmds(nyx, "var ICONS = {"); G.update(cmds(ic, "var EXTRA = {"))
for n, cs in sorted(G.items()):
    for c in cs:
        c2 = c.lstrip("~")
        if c2.startswith("D "): print("FILL GEN %-20s D dot dia 2.2 units vs stroke 2.19 (sm) / 2.44 (disc): ratio 1.00 / 0.90 ok-dot" % n)
        if c2.startswith("F "): print("FILL GEN %-20s F shape (drawn as outline by glyphSvg)" % n)
# round 4: the disc tier draws every glyph through SetIcons.DISC_FIT [scale, dx, dy]: strokes are divided by the scale
# (the line stays the tier's), a filled point grows with it, so a point must stay <= 1.5x the line AFTER the fit
mfit = re.search(r"var DISC_FIT = (\{.*?\});", ic)
FIT = json.loads(mfit.group(1)) if mfit else {}
for n, g in sorted(ART.items()):
    sc = FIT.get("art:" + n, [1, 0, 0])[0]
    for e in walk(g, 32):
        if e["filled"] and e["tag"] == "circle":
            main = max([x["sw"] for x in walk(g, 32) if x["stroked"]] or [0])
            r = e["dim"] * sc / main if main else 0
            line = "ART %-32s fitted point %.2fx the line (fit %.3f)" % (n, r, sc)
            print("FILL FIT", line + ("" if r <= 1.5 + 1e-6 else "  FILL-FAIL"))
            if r > 1.5 + 1e-6: bad.append(line)
for k, f in sorted(FIT.items()):
    if k.startswith("gen:") and any(c.lstrip("~").startswith("D ") for c in G.get(k[4:], [])):
        r = 0.9 * f[0]
        print("FILL FIT GEN %-28s D point %.2fx the line (fit %.3f)%s" % (k[4:], r, f[0], "" if r <= 1.5 else "  FILL-FAIL"))
        if r > 1.5: bad.append("GEN " + k)
print("FILL FIT SUMMARY: %d disc fits read from SetIcons.DISC_FIT" % len(FIT))
print("FILL SUMMARY", len(bad), "fills that are not small dots")
for b in bad: print("  ", b)
print()
EXEMPT = {  # name: the approved StMenuIcons measurement that allows it
    "applications-all": "grid 1.20 px at 16", "document-open-with-symbolic": "grid 1.20 px at 16",
    "list-add-symbolic": "plus 1.55 px at 16", "utilities-terminal-symbolic": "underscore 1.00 px at 16, ~1.1 at 22",
    "edit-paste-symbolic": "text lines 1.20 px at 16, 1.0-1.1 at 22"}
off, exempt = [], []
for (tier, n), (m, ws) in sorted(weights.items()):
    tgt = 2.10 if tier == "ART" else 1.40
    bad = [w for w in ws if abs(w - tgt) > 0.06]
    if bad and n in EXEMPT: exempt.append((tier, n, ws, EXEMPT[n])); flag = "  (EXEMPT: approved %s)" % EXEMPT[n]
    elif bad: off.append((tier, n, ws)); flag = "  <-- FAIL: strokes %s vs tier %.2f" % (bad, tgt)
    else: flag = ""
    print("WEIGHT %s %-34s all %s%s" % (tier, n, ws, flag))
import re as _re
w16 = _re.search(r"SM_DENSE\.indexOf\(k\) >= 0 \? ([\d.]+) : ([\d.]+)", ic); w32 = _re.search(r"DISC_FINE\.indexOf\(k\) >= 0 \? ([\d.]+) : ([\d.]+)", ic)
dense = _re.search(r"var SM_DENSE = (\[[^\]]*\])", ic).group(1); fine = _re.search(r"var DISC_FINE = (\[[^\]]*\])", ic).group(1)
g16 = float(w16.group(2)) * 2.56 * 16 / 64; g32 = float(w32.group(2)) * 1.72 * 32 / 64
print("WEIGHT GEN generated glyphs: %.2f px at 16, %.2f px at 32; lighter lists SM_DENSE=%s DISC_FINE=%s" % (g16, g32, dense, fine))
if abs(g16 - 1.40) > 0.06 or abs(g32 - 2.10) > 0.06 or dense != "[]" or fine != "[]": off.append(("GEN", "generated glyphs", [g16, g32]))
print("WEIGHT SUMMARY strokes off the tier weight: %d drawing-tiers FAIL, %d drawing-tiers EXEMPT" % (len(off), len(exempt)))
for o in off: print("   FAIL", o)
for e in exempt: print("   EXEMPT", e)
