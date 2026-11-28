#!/usr/bin/env python3
# mk-discart.py: turn the DRAWN disc SVGs (st-icons/, and the NYXUS-Dark house discs) into
# SetDiscArt.js: each icon's GLYPH markup only, with every colour replaced by a named slot.
# The disc's ground and ring are NOT taken from the files: SetIcons.js draws them from Theme
# tokens, so a disc follows the look (owner 2026-11-28: "Bind every icon color to Theme").
import re, sys, json, pathlib
st, house, names_drawn, names_house, out = sys.argv[1], sys.argv[2], sys.argv[3].split(","), sys.argv[4].split(","), sys.argv[5]
SLOT = {"#edf1ff": "@INK@", "#eefcff": "@INK@",
        "#5cc6ea": "@ACC@", "#52a0ea": "@ACC@", "#7fe8ff": "@ACC@", "#0b78a0": "@ACC@", "#0aa2d6": "@ACC@",
        "#040b0e": "@G0@", "#020506": "@G1@", "#141b26": "@G0@",
        "#7a63f0": "@R1@", "#aa6ece": "@R2@", "#d765a2": "@R3@", "#ae206c": "@R4@",
        "#2cf597": "@OK@", "#0a8a50": "@OK@", "#ff2d55": "@BAD@",
        # #d8a464 is the gold of a DECORATION (the star by the night moon, the sun in the pictures folder),
        # never a warning in these drawings: it takes the accent slot, which follows the look (cyan on
        # Glacier, amber on Magma). It was @WARN@, which drew an amber-brown mark on Glacier (verifier r1, 3b).
        "#d8a464": "@ACC@"}
# Grammar 9d "no fills in the system set": the filled shapes of three NYXUS-Dark discs drawn as outlines
# (a dot of 2-3 units, like the house set's D, stays). Exact text in, exact text out; checked below.
FILL_TO_LINE = {
    "preferences-desktop-wallpaper": [
        ('<circle cx="22" cy="26" r="3" fill="#edf1ff"/>',
         '<circle cx="22" cy="26" r="3.2" fill="none" stroke="#edf1ff" stroke-width="3.2"/>'),
        ('<path d="M14 40 L24 30 L34 38 L44 28 L50 34 L50 42 L14 42 Z" fill="#edf1ff" opacity="0.9"/>',
         '<path d="M14 40 L24 30 L34 38 L44 28 L50 34" fill="none" stroke="#edf1ff" stroke-width="4.2" stroke-linecap="round" stroke-linejoin="round"/>')],
    "preferences-desktop-screensaver": [
        ('<circle cx="32" cy="29" r="4" fill="#edf1ff"/>',
         '<circle cx="32" cy="29" r="4" fill="none" stroke="#edf1ff" stroke-width="3.2"/>')],
    "system-run": [
        ('<polygon points="22,16 50,32 22,48" fill="#edf1ff"/>',
         '<polygon points="24,18 48,32 24,46" fill="none" stroke="#edf1ff" stroke-width="4.2" stroke-linejoin="round"/>')],
}
# One weight per tier (verifier r1, 3c u): the airplane was drawn at 1.0 px (small) / 1.7 px (disc) against
# the family's 1.4 / 2.1. Its stroke widths are scaled to the family's.
# The NYXUS-Dark magnifier and power discs were drawn at 2.6 px against the family's 2.1 (their derived small
# glyphs came out 1.73 against 1.40): brought to the family's weight too. The two 4-square grids
# (applications-all, document-open-with) stay lighter on purpose: the dense-glyph compensation the generated
# set also makes (SetIcons SM_DENSE), so a grid of small closed shapes reads as the same weight.
WEIGHT = {("airplane-mode", "disc"): 2.1 / 1.7, ("airplane-mode", "sm"): 1.40 / 1.00,
          ("system-search", "disc"): 2.1 / 2.6, ("system-shutdown", "disc"): 2.1 / 2.6}
def reweigh(body, f):
    return re.sub(r'stroke-width="([\d.]+)"', lambda m: 'stroke-width="%.2f"' % (float(m.group(1)) * f), body)
art, skipped, left = {}, [], {}
for n, d in [(x, st) for x in names_drawn] + [(x, house) for x in names_house]:
    p = pathlib.Path(d) / (n + ".svg")
    if not p.exists(): skipped.append((n, "no file")); continue
    s = re.sub(r"<!--.*?-->", "", p.read_text(), flags=re.S)
    m = re.search(r'<circle cx="32" cy="32" r="29"[^>]*stroke="url\(#ring\)"[^>]*/>', s)
    if not m or 'viewBox="0 0 64 64"' not in s: skipped.append((n, "not a standard disc")); continue
    body = s[m.end():s.rindex("</svg>")]
    body = re.sub(r"\s*\n\s*", "", body).strip()
    for a, b in FILL_TO_LINE.get(n, []):
        if a not in body: sys.exit("FILL_TO_LINE: %s changed; redo the outline by hand" % n)
        body = body.replace(a, b)
    if (n, "disc") in WEIGHT: body = reweigh(body, WEIGHT[(n, "disc")])
    if "url(#" in body: skipped.append((n, "glyph uses its own gradient")); continue
    def rep(mm):
        c = mm.group(0).lower()
        if c in SLOT: return SLOT[c]
        left.setdefault(c, []).append(n); return mm.group(0)
    if n == "preferences-desktop-theme":
        # The palette's four paint dabs are decoration: grammar 9c3 colours decoration from the look's own
        # accent tokens, never a status colour. They were @R2@, @ACC@, a green (@OK@ on Glacier, warn-gold
        # on Magma through @DECO@) and #d8a464 (@WARN@): now four stops of the look's ring, so the four dabs
        # stay four different colours and all follow the look (lane 1 round 2, verifier 3b).
        body = body.replace('<circle cx="26" cy="38" r="3" fill="#2cf597"/>', '<circle cx="26" cy="38" r="3" fill="@R3@"/>')
        body = body.replace('<circle cx="38" cy="38" r="3" fill="#d8a464"/>', '<circle cx="38" cy="38" r="3" fill="@R1@"/>')
        if "#2cf597" in body.lower() or "#d8a464" in body.lower(): sys.exit("palette dabs changed; redo by hand")
    art[n] = re.sub(r"#[0-9a-fA-F]{6}\b", rep, body)
# DERIVED: the Ethernet port on a live link = the unplugged drawing without its badge (the red ring
# and the cross in it). The unplugged port is drawn small and up-left to leave room for the badge;
# without it the same port is centred and drawn at the family's size, its strokes rescaled so the
# line weight stays the family's 4.2 (5.41 x 0.776 = 4.62 x 0.91).
if "network-wired-disconnected" in art:
    g = art["network-wired-disconnected"]
    g = re.sub(r'<circle\b[^>]*stroke="@BAD@"[^>]*/>', "", g)
    g = re.sub(r'<path d="M41\.1 41\.1 L47\.9 47\.9 M47\.9 41\.1 L41\.1 47\.9"[^>]*/>', "", g)
    old_t = 'translate(1.30 1.15) translate(32 32) scale(0.7760) translate(-32 -32)'
    if old_t not in g or "@BAD@" in g or "M41.1 41.1" in g: sys.exit("network-wired: the unplugged drawing changed; derive by hand")
    g = g.replace(old_t, 'translate(9.15 7.80) translate(32 32) scale(0.9100) translate(-32 -32)')
    g = g.replace('stroke-width="5.41"', 'stroke-width="4.62"').replace('stroke-width="2.71"', 'stroke-width="2.31"')
    art["network-wired"] = g
# the ring-less SMALL glyphs (<= 20 px tier, grammar 9d): st-icons/<name>-sm.svg, whole drawing
sm = {}
for p2 in sorted(pathlib.Path(st).glob("*-sm.svg")):
    t = re.sub(r"<!--.*?-->", "", p2.read_text(), flags=re.S)
    body = t[t.index(">", t.index("<svg")) + 1:t.rindex("</svg>")]
    body = re.sub(r"\s*\n\s*", "", body).strip()
    if (p2.name[:-7], "sm") in WEIGHT: body = reweigh(body, WEIGHT[(p2.name[:-7], "sm")])
    if "url(#" in body: skipped.append((p2.name, "small glyph uses a gradient")); continue
    sm[p2.name[:-7]] = re.sub(r"#[0-9a-fA-F]{6}\b", rep_sm := (lambda mm: SLOT.get(mm.group(0).lower(), mm.group(0))), body)
    for c in re.findall(r"#[0-9a-fA-F]{6}\b", sm[p2.name[:-7]]): left.setdefault(c, []).append(p2.name)
# ONE NAME, ONE DRAWING AT BOTH TIERS (grammar 9d: "the small tier is the same drawing with the disc and
# ring removed"; verifier r1, 3c f-k). A disc drawing with no hand-drawn small file gets its small glyph
# DERIVED from the same markup: scaled by 4/3 about the centre, which is the ratio of the hand-drawn pairs
# (folder-projects 1.3952 / 1.0523 = 1.326; go-home 1.395 / 1.141 = 1.22; most near 1.33) and brings the
# family's 2.1 px disc line (4.2 units) to the small tier's 1.4 px (5.6 units) without touching a width.
derived = []
for n, g in sorted(art.items()):
    if n in sm: continue
    sm[n] = '<g transform="translate(32 32) scale(1.3333) translate(-32 -32)">' + g + '</g>'
    derived.append(n)
js = ["// SetDiscArt.js: GENERATED by work/icons/mk-discart.py from the drawn disc SVGs. Do not edit by hand.",
      "// Glyph markup only; colours are slots (@INK@ @ACC@ @R1@..@R4@ @G0@ @G1@ @OK@ @BAD@ @WARN@ @DECO@) filled from Theme by SetIcons.js.",
      ".pragma library", "var ART = " + json.dumps(art, indent=0, sort_keys=True) + ";",
      "var SM = " + json.dumps(sm, indent=0, sort_keys=True) + ";",
      "// small glyphs derived from the disc drawing (no hand-drawn small file): " + ", ".join(derived),
      "var SM_DERIVED = " + json.dumps(derived) + ";"]
pathlib.Path(out).write_text("\n".join(js) + "\n")
print("art for", len(art), "discs,", len(sm), "small glyphs (" + str(len(derived)) + " derived);", "skipped:", skipped)
print("literal colours left in glyphs:", {k: sorted(set(v)) for k, v in left.items()})
