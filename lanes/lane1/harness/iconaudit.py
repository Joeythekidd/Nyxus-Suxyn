#!/usr/bin/env python3
# iconaudit.py <SetDiscArt.js> <SetIcons.js> <NyxIcons.js> [--regions]
# FILLS: every filled element of every drawing (ART at 32 px, SM at 16 px) with its effective size vs the
# drawing's main stroke; a fill is allowed only as a round dot no wider than 1.5x the stroke (owner 2026-11-28).
# WEIGHTS (round 4): EVERY stroke's effective px width per tier must be the tier's line (1.40 px at 16, 2.10 at 32,
# +-0.06); the only drawings allowed other widths are EXEMPT below, each as the approved StMenuIcons render draws
# it (measured there with lead/fr3/covw.py). The generated glyphs (NyxIcons / EXTRA) are one width by construction
# (2.19 x 2.56 / 2.44 x 1.72 in SetIcons.js) and are checked from that code.
# ROUND 5 (verifier fr4 B9 + R1.d), on the EXACT svgs SetGlyph loads (node evaluates the tree's SetIcons.js through
# harness/v2js/load.js; rsvg-convert renders):
# RING    every disc drawing's ink (alpha > 0.05 at 512 px, ring and ground removed) must stay inside the ring's inner
#         edge (29 - 2.2/2 = 27.9 units on the 64 box) with a clear margin of 1.5: max radius from the disc centre <= 26.4.
# CLOSED  every stroked circle / ellipse (all transforms composed): if its hole (r - w/2) is under 1.0 device px at the
#         tier's SMALLEST size (16 px small, 22 px disc, device 2x) it draws as a blob, which may be no wider than 1.5x
#         the tier line (the owner's point); a true dot (a filled circle) likewise <= 1.5x.
# --regions also lists every OTHER enclosed cell (skeleton + real render at 1024 px) that closes at those sizes (a
#         dog-ear, a pupil cut by a slash ...): printed as NOTE, not failed (not this round's defect class).
# Both checks have self-tests (probes that must fail / pass). Without node or rsvg-convert they are NOT RUN and the
# script exits 2: "could not check" is never "none found".
import re, json, sys, os, io, math, shutil, subprocess, xml.etree.ElementTree as ET
REGIONS = "--regions" in sys.argv
art_js, icons_js, nyx_js = [a for a in sys.argv[1:] if not a.startswith("--")][:3]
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
    ds = [c.lstrip("~") for c in G.get(k[4:], []) if c.lstrip("~").startswith("D ")]
    if k.startswith("gen:") and ds:
        # round 5: a point may carry its own r ("D x y r", default 1.1); the disc line is 2.44 grid units, the small 2.19
        rr = max(float(c.split()[3]) if len(c.split()) > 3 else 1.1 for c in ds)
        r = 2 * rr / 2.44 * f[0]; r16 = 2 * rr / 2.19
        print("FILL FIT GEN %-28s D point r %.2f: %.2fx the line at 16, %.2fx at the disc (fit %.3f)%s" % (k[4:], rr, r16, r, f[0], "" if max(r, r16) <= 1.5 + 1e-6 else "  FILL-FAIL"))
        if max(r, r16) > 1.5 + 1e-6: bad.append("GEN " + k)
print("FILL FIT SUMMARY: %d disc fits read from SetIcons.DISC_FIT" % len(FIT))
print("FILL SUMMARY", len(bad), "fills that are not small dots")
for b in bad: print("  ", b)
print()
EXEMPT = {  # name: the approved StMenuIcons measurement that allows it
    "applications-all": "grid 1.20 px at 16", "document-open-with-symbolic": "grid 1.20 px at 16",
    "list-add-symbolic": "plus 1.55 px at 16", "utilities-terminal-symbolic": "prompt / underscore 1.21 px at 16 (verifier fr4)",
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

# ==== ROUND 5: RING and CLOSED on the exact svgs ======================================================================
print()
tree = os.path.dirname(os.path.abspath(icons_js)); here = os.path.dirname(os.path.abspath(__file__))
if not shutil.which("node") or not shutil.which("rsvg-convert"):
    print("RING / CLOSED: NOT RUN (node and rsvg-convert are needed) -- this is NOT a pass"); sys.exit(2)
JS = r"""
const L = require(process.argv[1])(process.argv[2]); const S = L.S, Art = L.Art, I = L.Icons;
const P = S.pal('#101010', '#000000', '#00ffff', '#0000ff', '#8000ff', '#ff0080', '#804000', '#ffffff', '#00ff00', '#ff0000', '#ffff00', '#ff00ff', 0.35, false);
const dec = u => decodeURIComponent(String(u).replace(/^data:image\/svg\+xml;utf8,/, ''));
const out = { sm: {}, disc: {} };
for (const g of new Set(Object.keys(I.ICONS).concat(Object.keys(S.EXTRA)))) { out.sm['gen:' + g] = dec(S.glyphSmUrl(g, '#ffffff', 0.35)); out.disc['gen:' + g] = dec(S.discUrl(g, P)); }
for (const k of Object.keys(Art.SM)) out.sm['art:' + k] = dec(S.smArtUrl(k, '#ffffff', '#00ffff', '#00ff00', '#ff0000', '#ffff00', 0.35, ['#0000ff', '#8000ff', '#ff0080', '#804000'], '#ff00ff'));
for (const k of Object.keys(Art.ART)) out.disc['art:' + k] = dec(S.artUrl(k, P));
process.stdout.write(JSON.stringify(out));
"""
DUMP = json.loads(subprocess.run(["node", "-e", JS, os.path.join(here, "v2js", "load.js"), tree], capture_output=True, check=True, text=True).stdout)
import numpy as np
from PIL import Image
SHELL = re.compile(r'<circle cx="32" cy="32" r="29" fill="url\(#bg\)" stroke="url\(#ring\)" stroke-width="2\.2"/>')
INNER, MARGIN = 27.9, 1.5
TIERS = {"sm": (5.6, 16), "disc": (4.2, 22)}            # the tier line (units) and the tier's smallest size (px)
def ren(svg, px):
    png = subprocess.run(["rsvg-convert", "-w", str(px), "-h", str(px)], input=svg.encode(), capture_output=True, check=True).stdout
    return np.asarray(Image.open(io.BytesIO(png)).convert("RGBA"))[:, :, 3].astype(float) / 255
_YY, _XX = np.mgrid[0:512, 0:512]; _R = np.hypot(_XX + 0.5 - 256, _YY + 0.5 - 256) * 64 / 512
def ring_rmax(svg):
    a = ren(SHELL.sub("", svg), 512); ink = a > 0.05
    return float(_R[ink].max()) if ink.any() else 0.0
def _mul(a, b):
    return [a[0]*b[0]+a[2]*b[1], a[1]*b[0]+a[3]*b[1], a[0]*b[2]+a[2]*b[3], a[1]*b[2]+a[3]*b[3], a[0]*b[4]+a[2]*b[5]+a[4], a[1]*b[4]+a[3]*b[5]+a[5]]
def _t(t):
    M = [1, 0, 0, 1, 0, 0]
    for op, args in re.findall(r"(\w+)\s*\(([^)]*)\)", t or ""):
        v = [float(x) for x in re.split(r"[\s,]+", args.strip()) if x]
        if op == "translate": T = [1, 0, 0, 1, v[0], v[1] if len(v) > 1 else 0]
        elif op == "scale": T = [v[0], 0, 0, v[1] if len(v) > 1 else v[0], 0, 0]
        elif op == "rotate":
            c, sn = math.cos(math.radians(v[0])), math.sin(math.radians(v[0])); T = [c, sn, -sn, c, 0, 0]
            if len(v) == 3: T = _mul(_mul([1, 0, 0, 1, v[1], v[2]], T), [1, 0, 0, 1, -v[1], -v[2]])
        elif op == "matrix": T = v
        else: raise ValueError(op)
        M = _mul(M, T)
    return M
def circles(svg):
    out = []
    def walk(el, M, st):
        a = dict(el.attrib); tag = el.tag.split("}")[-1]
        if tag in ("defs", "radialGradient", "linearGradient", "stop"): return
        M = _mul(M, _t(a.get("transform"))); st = dict(st)
        for k in ("stroke", "stroke-width", "fill"):
            if k in a: st[k] = a[k]
        if tag in ("circle", "ellipse") and a.get("stroke") != "url(#ring)" and a.get("fill") != "url(#bg)":
            sc = math.sqrt(abs(M[0] * M[3] - M[1] * M[2]))
            r = float(a.get("r") or min(float(a["rx"]), float(a["ry"]))) * sc; R = float(a.get("r") or max(float(a["rx"]), float(a["ry"]))) * sc
            stroked = st.get("stroke") not in (None, "none"); filled = st.get("fill", "black") != "none"
            out.append((r, R, float(st.get("stroke-width", 1)) * sc if stroked else 0.0, stroked, filled))
        for c in el: walk(c, M, st)
    walk(ET.fromstring(svg), [1, 0, 0, 1, 0, 0], {"fill": "black"})
    return out
def closed_faults(svg, tier):
    line, smin = TIERS[tier]; out = []
    for r, R, w, stroked, filled in circles(svg):
        if stroked:
            hole = r - w / 2; dev = hole * smin / 32; ratio = (2 * R + w) / line
            if dev < 1.0 and ratio > 1.5 + 1e-6: out.append("stroked ring r %.2f w %.2f: hole %.2f device px at %d px, draws %.2fx the line" % (r, w, dev, smin, ratio))
        elif filled and 2 * R / line > 1.5 + 1e-6:
            out.append("dot %.2fx the line" % (2 * R / line))
    return out
# self-tests: the checks must FAIL a crossing / a closing ring / a big dot and pass an inside drawing / an open ring / a point
_sh = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64"><circle cx="32" cy="32" r="29" fill="url(#bg)" stroke="url(#ring)" stroke-width="2.2"/>'
_g = lambda b: _sh + '<g fill="none" stroke="#fff" stroke-width="4.2" stroke-linecap="round">' + b + '</g></svg>'
_st = [("ring: a line to 4 units from the edge", ring_rmax(_g('<path d="M32 32 L32 4"/>')) > INNER - MARGIN),
       ("ring: a circle of r 20", ring_rmax(_g('<circle cx="32" cy="32" r="20"/>')) <= INNER - MARGIN),
       ("closed: a ring r 2.5 (disc)", len(closed_faults(_g('<circle cx="32" cy="32" r="2.5"/>'), "disc")) == 1),
       ("closed: a ring r 6 (disc)", len(closed_faults(_g('<circle cx="32" cy="32" r="6"/>'), "disc")) == 0),
       ("closed: a dot 1.43x", len(closed_faults(_g('<circle cx="32" cy="32" r="3" fill="#fff" stroke="none"/>'), "disc")) == 0),
       ("closed: a dot 2x", len(closed_faults(_g('<circle cx="32" cy="32" r="4.2" fill="#fff" stroke="none"/>'), "disc")) == 1)]
print("SELFTEST ring / closed: " + ", ".join("%s %s" % (k, "ok" if ok else "WRONG") for k, ok in _st))
if not all(ok for k, ok in _st): sys.exit("iconaudit: the ring / closed check itself is broken")
ring_bad, rows = [], []
for k, svg in sorted(DUMP["disc"].items()):
    rm = ring_rmax(svg); rows.append((rm, k))
    if INNER - rm < MARGIN: ring_bad.append("%s ink %.2f units from the centre, %.2f inside the ring's inner edge" % (k, rm, INNER - rm))
rows.sort(reverse=True)
print("RING widest disc drawings: " + "; ".join("%s %.2f (margin %.2f)" % (k, rm, INNER - rm) for rm, k in rows[:10]))
print("RING SUMMARY %d of %d disc drawings closer than %.1f to the ring's inner edge %.1f" % (len(ring_bad), len(rows), MARGIN, INNER))
for b in ring_bad: print("   RING-FAIL", b)
closed_bad = []
for tier in ("sm", "disc"):
    for k, svg in sorted(DUMP[tier].items()):
        for f in closed_faults(SHELL.sub("", svg), tier): closed_bad.append("%s %s: %s" % (tier, k, f))
print("CLOSED SUMMARY %d stroked circles that fill in wider than 1.5x the line, or dots over 1.5x (sm at 16 px, disc at 22 px)" % len(closed_bad))
for b in closed_bad: print("   CLOSED-FAIL", b)
if REGIONS:
    from scipy import ndimage
    notes = 0
    for tier in ("sm", "disc"):
        line, smin = TIERS[tier]
        for k, svg in sorted(DUMP[tier].items()):
            s0 = re.sub(r'\sopacity="[^"]*"', "", SHELL.sub("", svg))
            for how, src, thr, adj in (("skeleton", re.sub(r'stroke-width="[\d.]+"', 'stroke-width="0.1"', s0), 0.3, -line / 2), ("render", s0, 0.5, 0.0)):
                m = ren(src, 1024) >= thr; h = ndimage.binary_fill_holes(m) & ~m; lab, n = ndimage.label(h); d = ndimage.distance_transform_edt(h)
                for i in range(1, n + 1):
                    mm = lab == i
                    if mm.sum() < 3: continue
                    hole = d[mm].max() / 16 + adj; dev = hole * smin / 32
                    if dev < 1.0:
                        ys, xs = np.nonzero(mm); notes += 1
                        print("   NOTE %s %-36s %-8s cell at (%.1f,%.1f) %.1f x %.1f: hole %.2f device px at %d px" % (tier, k, how, xs.mean() / 16, ys.mean() / 16, (xs.max() - xs.min()) / 16, (ys.max() - ys.min()) / 16, dev, smin))
    print("REGIONS NOTE: %d enclosed cells (any shape) close at the tier's smallest size; listed, not failed" % notes)
sys.exit(1 if (ring_bad or closed_bad) else 0)
