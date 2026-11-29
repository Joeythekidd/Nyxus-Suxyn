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
# Round 4 (Settings Home verifier): the round-3 cog (teeth to r 16.7, body r 11.5, hub r 5) read as a FILLED gear with a
# hub hole at 22-28 px: at the tier line its body ring between hub and teeth was 2.3 units wide, so the strokes merged.
# Redrawn open: six teeth (tip r 20.5, body r 15), the hub r 5: 5.8 units of clear ring at the tier line. Still a cog
# (one closed toothed outline), not the sun (a ring and separate rays).
COG = ('<path d="M27.12 17.82 L28.09 11.88 L35.91 11.88 L36.88 17.82 L41.84 20.68 L47.47 18.55 L51.38 25.33 L46.72 29.14 '
       'L46.72 34.86 L51.38 38.67 L47.47 45.45 L41.84 43.32 L36.88 46.18 L35.91 52.12 L28.09 52.12 L27.12 46.18 L22.16 43.32 '
       'L16.53 45.45 L12.62 38.67 L17.28 34.86 L17.28 29.14 L12.62 25.33 L16.53 18.55 L22.16 20.68 Z" fill="none" '
       'stroke="#edf1ff" stroke-width="4.2" stroke-linejoin="round"/><circle cx="32" cy="32" r="5" fill="none" stroke="#edf1ff" stroke-width="4.2"/>')
# Round 4 (Settings Home verifier): the Time & language GLOBE read FILLED (a white disc with dark meridians cut out):
# its circle r 16 with a meridian rx 8 left lens gaps that closed at the tier line. Redrawn open, the mockup's globe
# (circle, one meridian, the equator) larger: circle r 19, meridian rx 7.5, equator; 7.3 units clear at the equator.
GLOBE = ('<circle cx="32" cy="32" r="19" fill="none" stroke="#edf1ff" stroke-width="4.2"/><ellipse cx="32" cy="32" rx="7.5" ry="19" '
         'fill="none" stroke="#edf1ff" stroke-width="4.2"/><path d="M13 32 H51" fill="none" stroke="#edf1ff" stroke-width="4.2" '
         'stroke-linecap="round"/>')
FILL_TO_LINE = {
    # round 3 (verifier r2, R1.e): the NYXUS-Dark "Settings" mark was a ring with eight rays, the same picture
    # as the sun at 16 px. Redrawn as a cog: six square teeth on one closed outline and a hub, at the family weight.
    "preferences-system": "REPLACE:" + COG,
    "preferences-desktop-locale": "REPLACE:" + GLOBE,
    # round 3 (verifier r2, R1.d, 9d "no fills"): the "i" stem as a line; the disk's LED as a short slit in the
    # ink (it was a green status dot: decoration); the USB stick's two contacts as two short lines. The "i" and
    # "?" dots stay points (owner 2026-11-28: a round dot no wider than 1.5x the line is allowed).
    # round 4 (lead, Settings Home vs the Direction A mockup, zoomed): the palette is the mockup's drawing, an
    # outline circle in the ink with a 2x2 cluster of small FILLED dots in four colours. Each dot is the source's
    # own r 3: 6 units across against the 4.2 line = 1.43x, inside the owner's 1.5x. The colours are Theme
    # tokens, so they follow the look (9c3): violetGlow, tealGlow, plumGlow (@R2@ @ACC@ @R3@) and the fourth
    # @DECO@ = Theme.iconPaletteDot4 (indigoGlow on Glacier; on Magma indigoGlow = violetGlow = #ff7847, so
    # azureGlow #ff5b3a keeps four different dots). Never a status colour (the source's green and gold dots).
    "preferences-desktop-theme": [
        ('<circle cx="26" cy="26" r="3" fill="#aa6ece"/>', '<circle cx="26" cy="26" r="3" fill="#aa6ece"/>'),
        ('<circle cx="38" cy="26" r="3" fill="#5cc6ea"/>', '<circle cx="38" cy="26" r="3" fill="#5cc6ea"/>'),
        ('<circle cx="26" cy="38" r="3" fill="#2cf597"/>', '<circle cx="26" cy="38" r="3" fill="@R3@"/>'),
        ('<circle cx="38" cy="38" r="3" fill="#d8a464"/>', '<circle cx="38" cy="38" r="3" fill="@DECO@"/>')],
    "dialog-information": [
        ('<rect x="30" y="28" width="4" height="14" rx="1" fill="#5cc6ea"/>',
         '<path d="M32 30 V40" fill="none" stroke="#5cc6ea" stroke-width="4.2" stroke-linecap="round"/>')],
    "drive-harddisk": [
        ('<circle cx="42" cy="32" r="2" fill="#2cf597"/>',
         '<path d="M40 32 H44" fill="none" stroke="#edf1ff" stroke-width="2.6" stroke-linecap="round"/>')],
    "drive-removable-media": [
        ('<rect x="28" y="16" width="3" height="4" fill="#edf1ff"/>', '<path d="M29.5 16.8 V19.2" fill="none" stroke="#edf1ff" stroke-width="2.4" stroke-linecap="round"/>'),
        ('<rect x="33" y="16" width="3" height="4" fill="#edf1ff"/>', '<path d="M34.5 16.8 V19.2" fill="none" stroke="#edf1ff" stroke-width="2.4" stroke-linecap="round"/>')],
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
    # round 3: the power stem is a straight path with no fill attribute (SVG's default is a black fill; a line
    # has no area, so it drew nothing): written fill="none" so no drawing in the set carries a fill it does
    # not mean. 0 px change.
    "system-shutdown": [
        ('<path d="M32 14 L32 30" stroke="#edf1ff"', '<path d="M32 14 L32 30" fill="none" stroke="#edf1ff"')],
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
# Round 3: NYXUS-Dark discs NOT taken. "preferences-desktop" is a ring with eight rays: the sun's picture, the
# same collapse the old "Settings" mark was (verifier r2, R1.e); since round 2 every disc also gives the small
# glyph, so it drew a sun for "Desktop" at 16 px too. SetIcons.ALIAS sends the name to the house "win" glyph.
DROP = {"preferences-desktop"}
art, skipped, left = {}, [], {}
for n, d in [(x, st) for x in names_drawn] + [(x, house) for x in names_house]:
    if n in DROP: skipped.append((n, "dropped: draws the sun")); continue
    p = pathlib.Path(d) / (n + ".svg")
    if not p.exists(): skipped.append((n, "no file")); continue
    s = re.sub(r"<!--.*?-->", "", p.read_text(), flags=re.S)
    m = re.search(r'<circle cx="32" cy="32" r="29"[^>]*stroke="url\(#ring\)"[^>]*/>', s)
    if not m or 'viewBox="0 0 64 64"' not in s: skipped.append((n, "not a standard disc")); continue
    body = s[m.end():s.rindex("</svg>")]
    body = re.sub(r"\s*\n\s*", "", body).strip()
    fix = FILL_TO_LINE.get(n, [])
    if isinstance(fix, str) and fix.startswith("REPLACE:"):
        body = fix[len("REPLACE:"):]
    else:
        for a, b in fix:
            if a not in body: sys.exit("FILL_TO_LINE: %s changed; redo the outline by hand" % n)
            body = body.replace(a, b)
    if (n, "disc") in WEIGHT: body = reweigh(body, WEIGHT[(n, "disc")])
    if "url(#" in body: skipped.append((n, "glyph uses its own gradient")); continue
    def rep(mm):
        c = mm.group(0).lower()
        if c in SLOT: return SLOT[c]
        left.setdefault(c, []).append(n); return mm.group(0)
    art[n] = re.sub(r"#[0-9a-fA-F]{6}\b", rep, body)
# Round 4 (lead, for Settings Home): the two other shield STATES, drawn from security-high's own shield (the
# same path, line and colour) with the tick replaced, outline only:
#   security-medium  the shield and an alert mark: a stem (a line) and its point (a dot 4.2 across = 1.0x the
#                    line, the owner's allowed point)
#   security-low     the shield and a cross (two lines)
if "security-high" in art:
    sh = art["security-high"]
    tick = re.search(r'<polyline points="24,32 30,38 42,26"[^>]*/>', sh)
    if not tick: sys.exit("security-high changed; redo the shield states by hand")
    shield = sh[:tick.start()] + sh[tick.end():]
    art["security-medium"] = shield + ('<path d="M32 22 V33" fill="none" stroke="@INK@" stroke-width="4.2" stroke-linecap="round"/>'
                                       '<circle cx="32" cy="41" r="2.1" fill="@INK@"/>')
    art["security-low"] = shield + ('<path d="M26.5 25.5 L37.5 36.5 M37.5 25.5 L26.5 36.5" fill="none" stroke="@INK@" '
                                    'stroke-width="4.2" stroke-linecap="round"/>')
# ROUND 5 (verifier fr4 B11: "still-filled discs"): the drawn VPN globe and the unplugged Ethernet port read as FILLS at
# the tier line: the VPN's half-globe (circle, half meridian, half equator under a 0.82 scale) closed into a white disc
# with slits, its padlock into a green block; the port's three pins 7 units apart closed into a white band, its cable
# tab into a bar, and the red badge (a ring of r 9.2 round an X) into a red disc. Both are redrawn here as OUTLINES at
# the tier line (4.2), every enclosed cell open (>= 1.0 device px at 22 px after the disc fit; measured with
# lead/suxyn-foundation-r5/b11/probe.py), and every small glyph is derived from the disc (FORCE_DERIVE below).
#   network-vpn                 the globe at full size (circle r 17, meridian rx 6.5, equator), its strokes cut back
#                               2.6 units clear of the padlock (shackle and body, outline, @OK@) at the lower right
#   network-wired-disconnected  the port: ONE closed outline with the cable tab as a notch (no sliver), three pins 7
#                               apart from the top edge; the badge is a red X alone (@BAD@), no ring
#   network-wired               the same port centred, no badge (was derived by regex from the unplugged drawing)
import math as _m
_W = 'stroke-width="4.2" stroke-linecap="round" stroke-linejoin="round"'
def _lin(a, b, n): return [a + (b - a) * i / (n - 1) for i in range(n)]
def _lock_pts(lx, ly, lw, lh, sh, sw):
    sx0 = lx + (lw - sw) / 2; sx1 = sx0 + sw; pts = []
    for t in _lin(0, 1, 40): pts += [(sx0, ly - t * sh), (sx1, ly - t * sh)]
    for t in _lin(_m.pi, 2 * _m.pi, 60): pts.append(((sx0 + sx1) / 2 + sw / 2 * _m.cos(t), ly - sh + sw / 2 * _m.sin(t)))
    return pts
def _lock_dist(p, rect, pts):
    lx, ly, lw, lh = rect
    dx = max(lx - p[0], 0, p[0] - (lx + lw)); dy = max(ly - p[1], 0, p[1] - (ly + lh))
    return min(_m.hypot(dx, dy), min(_m.hypot(q[0] - p[0], q[1] - p[1]) for q in pts))
def vpn_art(gc=(29, 29), gr=17, mrx=6.5, lx=36, ly=40, lw=15, lh=11, sh=5.5, sw=9, gap=2.6):
    pts = _lock_pts(lx, ly, lw, lh, sh, sw); rect = (lx, ly, lw, lh); keep = 4.2 + gap; out = []
    def path(run): return 'M' + ' L'.join('%.2f %.2f' % q for q in run)
    def add(samples, closed):
        ok = [_lock_dist(q, rect, pts) >= keep for q in samples]
        if closed and all(ok): out.append('<path d="%sZ" fill="none" stroke="@INK@" %s/>' % (path(samples), _W)); return
        if closed and ok[0] and ok[-1]:
            k = ok.index(False); samples = samples[k:] + samples[:k]; ok = ok[k:] + ok[:k]
        cur = []
        for q, good in list(zip(samples, ok)) + [(None, False)]:
            if good: cur.append(q)
            else:
                if len(cur) > 1: out.append('<path d="%s" fill="none" stroke="@INK@" %s/>' % (path(cur), _W))
                cur = []
    cx, cy = gc
    add([(cx + gr * _m.cos(t), cy + gr * _m.sin(t)) for t in _lin(0, 2 * _m.pi, 241)[:-1]], True)
    add([(cx + mrx * _m.cos(t), cy + gr * _m.sin(t)) for t in _lin(0, 2 * _m.pi, 241)[:-1]], True)
    add([(x, cy) for x in _lin(cx - gr, cx + gr, 121)], False)
    sx0 = lx + (lw - sw) / 2; sx1 = sx0 + sw
    out.append('<path d="M%g %g V%g Q%g %g %g %g Q%g %g %g %g V%g" fill="none" stroke="@OK@" %s/>' % (
        sx0, ly, ly - sh, sx0, ly - sh - sw / 2, (sx0 + sx1) / 2, ly - sh - sw / 2, sx1, ly - sh - sw / 2, sx1, ly - sh, ly, _W))
    out.append('<rect x="%g" y="%g" width="%g" height="%g" rx="2" fill="none" stroke="@OK@" %s/>' % (lx, ly, lw, lh, _W))
    return "".join(out)
def port_art(x0, y0, w=30, h=22, tab=12, tabh=5, pins=(8, 15, 22), pinh=6, r=3):
    x1, y1 = x0 + w, y0 + h; tx0 = x0 + (w - tab) / 2; tx1 = tx0 + tab
    d = ('M%g %g H%g Q%g %g %g %g V%g Q%g %g %g %g H%g V%g H%g V%g H%g Q%g %g %g %g V%g Q%g %g %g %gZ'
         % (x0 + r, y0, x1 - r, x1, y0, x1, y0 + r, y1 - r, x1, y1, x1 - r, y1, tx1, y1 + tabh, tx0, y1, x0 + r, x0, y1, x0, y1 - r,
            y0 + r, x0, y0, x0 + r, y0))
    out = '<path d="%s" fill="none" stroke="@INK@" %s/>' % (d, _W)
    for px in pins: out += '<path d="M%g %g V%g" fill="none" stroke="@INK@" %s/>' % (x0 + px, y0, y0 + pinh, _W)
    return out
def badge_x(cx, cy, a=4.5):
    return '<path d="M%g %g L%g %g M%g %g L%g %g" fill="none" stroke="@BAD@" %s/>' % (cx - a, cy - a, cx + a, cy + a, cx + a, cy - a, cx - a, cy + a, _W)
if "network-vpn" not in art or "network-wired-disconnected" not in art: sys.exit("round 5: the VPN / Ethernet discs are missing")
art["network-vpn"] = vpn_art()
art["network-wired-disconnected"] = port_art(12, 12) + badge_x(46, 46)
art["network-wired"] = port_art(17, 18.5)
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
# Round 3 (verifier r2, R1.c): two hand-drawn small files were NOT the disc drawing (Wi-Fi with a lock: 2 arcs
# small, 3 on the disc; Ethernet unplugged: the plug body missing small, its X red small and white on the
# disc). Their small glyph is DERIVED from the disc like the others, so it is the same drawing.
FORCE_DERIVE = {"network-wireless-encrypted", "network-wired-disconnected", "network-vpn"}   # round 5: + the VPN (B11)
for n in FORCE_DERIVE:
    if n in sm: del sm[n]
# Round 3 (verifier r2, R1.b, R1.d): the Wi-Fi LEVELS are the hand-drawn network-wireless itself (the ring and
# three arcs: no filled dot), with the parts the signal does not reach drawn faint (@FAINT@ = Theme.aGlyphFaint):
#   wifi-0 all faint · wifi-1 the ring · wifi-2 + the first arc · wifi-3 + the second · wifi-4 = network-wireless
# and wifi-off = network-wireless with one slash. So on, off and every level are ONE drawing, both tiers.
def wifi_family(markup):
    parts = re.findall(r"<(?:circle|path)\b[^>]*/>", markup)
    if len(parts) != 4: sys.exit("network-wireless changed (%d parts); redo the Wi-Fi family by hand" % len(parts))
    head = markup[:markup.index(parts[0])]; tail = markup[markup.rindex(parts[3]) + len(parts[3]):]
    def faint(el): return el.replace("/>", ' opacity="@FAINT@"/>', 1)
    out = {}
    for lv in range(5):
        out["wifi-%d" % lv] = head + "".join(p if i < lv else faint(p) for i, p in enumerate(parts)) + tail
    w = re.search(r'stroke-width="([\d.]+)"', parts[1]).group(1)
    slash = '<path d="M14 12 L50 52" fill="none" stroke="@INK@" stroke-width="%s" stroke-linecap="round"/>' % w
    out["wifi-off"] = head + "".join(parts) + slash + tail
    return out
art.update(wifi_family(art["network-wireless"]))
sm.update(wifi_family(sm["network-wireless"]))
for n in ("st-netusage-b", "st-netusage-c"):   # rejected candidates (the owner chose A = nyxus-netusage); unused
    art.pop(n, None); sm.pop(n, None)
# ONE WEIGHT FOR EVERY STROKE (round 4, verifier fr3 N1, owner: "glyphs under weight" is a defect). EVERY stroke of
# every drawing is set to the tier's line: 2.10 px on a 32 px disc (4.2 units after every scale() on the way) and
# 1.40 px on a 16 px small glyph (5.6 units); a derived small glyph (the disc drawing x 4/3) comes out at 5.6 by
# itself. The secondary marks that were finer (the disk's LED and slot, the USB contacts, the port's pins, the
# locks, the night star, the Pictures sun, the magnifier's lens, the keyhole, the bug, the screensaver, the locale
# globe, the Wi-Fi base ...) are at the tier weight now.
# EXEMPT, each as the APPROVED StMenuIcons render draws it (lead/fr3 covw.py on .preview-home/shots/StMenuIcons.png,
# 2x render, coverage summed across the stroke; frame / folder lines there measure 1.40 px at 16, 1.30-1.40 at 22):
#   applications-all, document-open-with-symbolic  the 4-square grids: 1.20 px at 16 (round 2 / verifier r2)
#   list-add-symbolic                               the plus: 1.55 px at 16 (heavier, as approved)
#   utilities-terminal-symbolic                     the prompt and underscore: underscore 1.00 px at 16, ~1.1 at 22
#   edit-paste-symbolic                             the clipboard's text lines: 1.20 px at 16, 1.0-1.1 at 22
EXEMPT = {"applications-all", "document-open-with-symbolic", "list-add-symbolic", "utilities-terminal-symbolic",
          "edit-paste-symbolic"}
TIER_UNITS = {"ART": 4.2, "SM": 5.6}
def one_weight(markup, units):
    out, last, stack = [], 0, [1.0]
    for m in re.finditer(r"<(/?)([A-Za-z]+)([^>]*?)(/?)>", markup):
        closing, tag, attrs, selfclose = m.groups()
        if closing:
            if tag == "g" and len(stack) > 1: stack.pop()
            continue
        sc = stack[-1]
        t = re.search(r'transform="([^"]*)"', attrs)
        if t:
            for v in re.findall(r"scale\(([\d.]+)", t.group(1)): sc *= float(v)
        if 'stroke-width="' in attrs:
            new = re.sub(r'stroke-width="[\d.]+"', 'stroke-width="%.2f"' % (units / sc), attrs)
            out.append(markup[last:m.start(3)]); out.append(new); last = m.end(3)
        if tag == "g" and not selfclose: stack.append(sc)
    out.append(markup[last:])
    return "".join(out)
for n in list(art):
    if n not in EXEMPT: art[n] = one_weight(art[n], TIER_UNITS["ART"])
for n in list(sm):
    if n not in EXEMPT: sm[n] = one_weight(sm[n], TIER_UNITS["SM"])
# Round 4 (flyout verifier F): the NIGHT LIGHT (weather-clear-night; moon, night, night-light-symbolic) is a plain
# outline crescent, ink only, at BOTH tiers. Its accent sparkle read as a filled star at 20 px, and at the tier line
# it closes into a filled star at 32 too: the Direction A Display mockup draws a small FILLED gold sparkle there,
# which the no-fill rule does not allow, so it goes at both tiers (one drawing per name). The small glyph's moon is
# re-centred by the family rule (70 % bbox + 30 % centroid, measured with rsvg-convert: centre was 30.01, 32.51);
# the disc is centred by SetIcons.DISC_FIT like every disc.
STAR = r'<path d="M46 14\.5 L47\.3 18\.7[^>]*/>'
for D in (art, sm):
    if not re.search(STAR, D["weather-clear-night"]): sys.exit("weather-clear-night changed; remove the star by hand")
    D["weather-clear-night"] = re.sub(STAR, "", D["weather-clear-night"])
sm["weather-clear-night"] = '<g transform="translate(1.99 -0.51)">' + sm["weather-clear-night"] + "</g>"
# Round 5 (verifier fr4: "stroked rings that close into solid dots larger than 1.5x the line"). ONE WEIGHT above put
# every small ring at the tier line, and a small ring at that line closes: the Wi-Fi base (1.88x at 16), the Pictures
# sun (1.90x), the keyhole (1.68x / 2.03x), the encrypted Wi-Fi base (2.09x), the wallpaper sun (2.42x / 2.52x) drew
# as solid blobs wider than the owner's point (a round dot no wider than 1.5x the line). Each is now one of:
#   a TRUE DOT  the ring becomes a filled circle (same centre, same colour slot, same opacity) DOT_RATIO x the line
#               across, at both tiers (a derived small glyph is the disc drawing x 4/3, so it keeps the ratio);
#   OPEN        the ring stays a ring and grows until its hole stays >= 1.0 device px at the tier's SMALLEST size
#               (the disc at 22 px): only the accessibility head at the disc tier (it read as a ring there, 1.12
#               device px at 32 but 0.77 at 22; at 16 it closed, so the small glyph's head is a true dot).
# Measured on the exact svgs after the disc fit (lead/suxyn-foundation-r5/tools/measure.py; iconaudit.py CLOSED).
DOT_RATIO = 1.45
DOTS = {"network-wireless": (32, 47), "network-wireless-encrypted": (21, 46), "folder-pictures-symbolic": (24, 26.5),
        "system-lock-screen": (32, 37.5), "preferences-desktop-wallpaper": (22, 26),
        "wifi-0": (32, 47), "wifi-1": (32, 47), "wifi-2": (32, 47), "wifi-3": (32, 47), "wifi-4": (32, 47), "wifi-off": (32, 47)}
SM_DOTS = {"accessibility": (32, 17)}
OPEN_RINGS = {"accessibility": (32, 17, 3.45)}       # disc only: cx, cy, the new r (was 2.92)
def ring_at(markup, cx, cy):
    pat = r'<circle cx="%s" cy="%s" r="[\d.]+" fill="none" stroke="(@[A-Z0-9]+@)" stroke-width="([\d.]+)"([^>]*)/>' % (
        re.escape(("%g" % cx)), re.escape(("%g" % cy)))
    ms = list(re.finditer(pat, markup))
    if len(ms) != 1: sys.exit("round 5 dots: ring at %g,%g not found once (%d); redo by hand" % (cx, cy, len(ms)))
    return ms[0]
def to_dot(markup, cx, cy):
    m = ring_at(markup, cx, cy)
    slot, w, rest = m.group(1), float(m.group(2)), m.group(3)   # w is the line in the circle's own units
    dot = '<circle cx="%g" cy="%g" r="%.2f" fill="%s"%s/>' % (cx, cy, DOT_RATIO * w / 2, slot, rest)
    return markup[:m.start()] + dot + markup[m.end():]
def open_ring(markup, cx, cy, r):
    m = ring_at(markup, cx, cy)
    return markup[:m.start()] + re.sub(r'r="[\d.]+"', 'r="%.2f"' % r, m.group(0), count=1) + markup[m.end():]
for n, (cx, cy) in DOTS.items():
    art[n] = to_dot(art[n], cx, cy)
    if n in sm: sm[n] = to_dot(sm[n], cx, cy)
for n, (cx, cy) in SM_DOTS.items(): sm[n] = to_dot(sm[n], cx, cy)
for n, (cx, cy, r) in OPEN_RINGS.items(): art[n] = open_ring(art[n], cx, cy, r)
# Round 5 (B11 re-scan, the same padlock as the VPN's): the encrypted Wi-Fi's padlock shackle closed at the tier line
# (its cell 0.82 device px at 22 px: the padlock read as a green block). The shackle is wider and taller (legs 11 apart,
# was 8.9; top 27.4, was 29.2), cell 1.33 device px at 22; the body, the arcs and the dot are unchanged.
SHACKLE_OLD = 'M36.36 37 V34.00 Q36.36 29.20 40.80 29.20 Q45.24 29.20 45.24 34.00 V37'
SHACKLE_NEW = 'M35.30 37 V33.00 Q35.30 27.40 40.80 27.40 Q46.30 27.40 46.30 33.00 V37'
if art["network-wireless-encrypted"].count(SHACKLE_OLD) != 1: sys.exit("network-wireless-encrypted: the shackle changed; redo by hand")
art["network-wireless-encrypted"] = art["network-wireless-encrypted"].replace(SHACKLE_OLD, SHACKLE_NEW)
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
      "// Glyph markup only; colours are slots (@INK@ @ACC@ @R1@..@R4@ @G0@ @G1@ @OK@ @BAD@ @WARN@ @DECO@) filled from Theme by SetIcons.js; @FAINT@ is the faint alpha (Theme.aGlyphFaint).",
      ".pragma library", "var ART = " + json.dumps(art, indent=0, sort_keys=True) + ";",
      "var SM = " + json.dumps(sm, indent=0, sort_keys=True) + ";",
      "// small glyphs derived from the disc drawing (no hand-drawn small file): " + ", ".join(derived),
      "var SM_DERIVED = " + json.dumps(derived) + ";"]
pathlib.Path(out).write_text("\n".join(js) + "\n")
print("art for", len(art), "discs,", len(sm), "small glyphs (" + str(len(derived)) + " derived);", "skipped:", skipped)
print("literal colours left in glyphs:", {k: sorted(set(v)) for k, v in left.items()})
