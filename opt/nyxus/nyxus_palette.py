# ============================================================
#  NYXUS PALETTE — single source of truth for the SUXYN GALAXY palette
#  (rev 2026-08-04 · mirrors theme/accent.json)
#
#  Every NYXUS Python app MUST import from this module instead of
#  hard-coding hex values. Every CSS file MUST @import the sibling
#  `nyxus-palette.css` and use the @define-color names.
#
#  When the visual lock changes, EDIT THIS FILE ONLY and re-publish —
#  every app picks up the new palette automatically on next launch.
#
#  The identity is a SWEEP — teal → azure → indigo → violet → plum — and
#  gold is sparks and points of light only, never a filled area (blurred
#  gold over purple turns olive). Prefer a ramp over any single stop.
#
#  Forbidden: introducing new colors here without explicit user approval.
#  Forbidden: per-app palettes anywhere else in the codebase.
#  Forbidden: the inherited GALAXY hexes — violet #7d3dff, magenta
#  #ff2dad, lime #39ff14, cyan #2bd2ff, orange #ff8a1e, yellow #ffe600.
#  Gate 13pr in iso-builder/verify-profile.sh fails the build on them.
#
#  2026-12-18 (P1-T1) — STRUCTURE FOLLOWS THE SHELL'S v1.0 LOOK. The grounds
#  (VOID / SURFACE / ELEVATED, the BLACK_* and HUD_* grounds, the swell and
#  shelf fills), the words (WHITE_OFF, the greys), the chrome ladder, the
#  rims, the seams, the card seams and the glass material constants are now
#  on the shell's "black from the glass" ladder: Onyx #050407, the plum
#  label #B9A2B6, the words #F3EEF2 (quickshell/Theme.qml swaOnyx / swaT2 /
#  swaT1). Each is the value it replaced with the hue taken out AT THE SAME
#  LUMINANCE, so the contrast figures quoted in the comments below still
#  hold on the new grounds (re-measured: hover 6.1082 -> 6.1084 on VOID and
#  5.9211 -> 5.9225 on SURFACE, focus 6.9646 -> 6.9648). No new hue enters.
#  NOT CHANGED, on purpose: the accent identity (SWEEP, RAMP_*, MARK),
#  STATE_*, ACCENT_FAMILIES, ANSI_16, FORBIDDEN. Those mirror accent.json
#  and carry rulings of their own. Some comments below still name the old
#  teal-black values where they explain a measurement; the constants are
#  what is true. tests/test_p1t1_glass_palette.py holds the structure to
#  the shell's tokens.
#
#  © 2026 Joseph Anthony · NYX-J5W-2026-ANTHONY-LOCKED
# ============================================================

# Brand lock — user-visible string everywhere chrome talks about theme.
BRAND_PALETTE     = "GALAXY"

# NYX:GEN:BEGIN palette-constants
# ── PRIMARY HEX ─────────────────────────────────────────────────────────────
# White / off-white / text ramp — the entire system reads from these 5.
WHITE_PURE        = "#ffffff"    # rim-light highlight, focused caret, hover halos
WHITE_OFF         = "#f3eef2"    # primary text (canon text)
GREY_LIGHT        = "#dacdd8"    # secondary text, light rim
GREY_MID          = "#dacdd8"    # muted text
GREY_TERTIARY     = "#bea9bb"    # dim text, ghost text
INK_FADED         = "#0b090d"    # faded matte black (rim shadow stop)
INK_BLACK         = "#000000"    # pure black (selection fg, deepest shadow)

# ── GALAXY FIXED CANON (theme/accent.json _palette_fixed) ──────────────────
VOID              = "#050407"    # deepest desktop void
ORCHID            = "#aa6ece"    # violet glow — the light end of the purple ramp
CYAN_FIXED        = "#0aa2d6"    # teal — the cool end of the sweep
RED_FIXED         = "#ff2d55"    # error / destructive (semantic)
YELLOW_FIXED      = "#9b621b"    # amber gold — warn (points of light only)
GREEN_OK          = "#2cf597"    # galaxy green — ok / success (semantic)

# ── THE SWEEP ───────────────────────────────────────────────────────────────
# teal → azure → indigo → violet → plum. This is the identity. Anything that
# fills an area runs the ramp; a single stop is a compromise, not the intent.
TEAL              = "#0aa2d6"
AZURE             = "#064f95"
INDIGO            = "#1e03ad"
VIOLET            = "#521e72"
PLUM              = "#ae206c"
GOLD              = "#9b621b"

# ── THE GLOW RUNGS ───────────────────────────────────────────────
# nyxus_glass.py has imported TEAL_GLOW and GOLD_GLOW since it was written,
# and this module has never exported them. So the `try` in nyxus_glass raised
# ImportError on EVERY app launch and the `except` branch's hardcoded hexes
# are what GLASS_CSS was actually built from — in every GTK app in the build.
# Confirmed live on the booted 2026-08-11 ISO.
#
# Two consequences, and the second is the one that matters: `nyxus accent set`
# could not reach the shared stylesheet because the live ACCENT_* were never
# read, and the build's own rule — one palette, no per-app copies — was being
# satisfied BY a copy. The values below are identical to the ones the fallback
# hardcoded, so nothing changes colour today; what changes is that they now
# come FROM theme/accent.json and move when it moves.
TEAL_GLOW         = "#5cc6ea"
GOLD_GLOW         = "#d8a464"
SWEEP             = ("#0aa2d6", "#064f95", "#1e03ad", "#521e72", "#ae206c")

# Three-tone ramps (accent.json _ramps): light → body → deep. A widget that
# can only take one value uses the MIDDLE stop, never an end.
RAMP_TEAL         = ("#5cc6ea", "#0aa2d6", "#026282")
RAMP_INDIGO       = ("#7a63f0", "#1e03ad", "#0e0153")
RAMP_PURPLE       = ("#aa6ece", "#521e72", "#ae206c")
RAMP_GOLD         = ("#50310b", "#9b621b", "#d8a464")

# Grounds (accent.json _palette_fixed).
SURFACE           = "#0b090d"
ELEVATED          = "#131015"

# ── CHROME LADDER (accent.json _chrome) ─────────────────────────────────────
# Solid chrome is the mark darkened, not a neutral. Every rung is hue-locked
# to the mark, so a headerbar, a sidebar and a selection are ONE colour at
# different depths and the eye reads depth instead of reading colours.
CHROME_DEEP       = "#0a080c"
CHROME_DARK       = "#0c0a0e"
CHROME_SHADE      = "#121014"
CHROME_BODY       = "#181419"
CHROME_EDGE       = "#383138"
CHROME_BORDER     = "#504650"
MARK              = "#ae206c"
MARK_SOFT         = "#c25891"
MARK_GLOW         = "#d765a2"
RED_SOFT          = "#ff5c7a"
RIM_LIGHT         = "#c2aec0"
RIM_DIM           = "#847483"
# NYX:GEN:END palette-constants

# ── THE TWO EDGE LADDERS (theme/accent.json _tokens.edges) ──────────────────
# ⚠ THIS BLOCK REPLACED A SINGLE FOUR-ALPHA LADDER on 2026-08-17.
# accent.json `_tokens.edges._supersedes` retired that model in as many words:
# the four steps "were never doing one job", and merging a boundary that
# DIVIDES SURFACES with a boundary that REPORTS STATE is what produced a
# ladder in which no state rung could reach the contrast floor. Do not
# re-merge them. `_tokens.edges._owed.state_edge_migration` is the item this
# block closes at the token layer.
#
# LADDER A -- SEAMS. Alpha, teal, and EXEMPT from the contrast floor.
# WCAG 1.4.11 applies to boundaries REQUIRED TO IDENTIFY a control or its
# state. A seam does neither -- it divides surfaces, carries no state, and is
# not what identifies any control (fill, label and position do that). So
# 1.0-1.3:1 IS CORRECT HERE, NOT A FAILURE. Raising a seam to 3:1 needs teal
# at alpha >= 0.593 (accent.json _findings.teal_alpha_bisection), which is a
# bright teal line drawn around everything in the build; that has been costed
# and REJECTED. Lifting these is an owner ruling, not a gate fix.
#
# ⚠ READ seams.idle._role BEFORE REASSIGNING A RESTING CONTROL EDGE. "The
# resting edge of an interactive control -- a switch, check, radio, entry or
# button that is doing nothing -- is STILL A SEAM." A control at rest is not
# in a state, so it takes SEAM_IDLE, not a STATE rung. Getting this backwards
# is what put five unpublished alphas (0.06/0.10/0.12/0.18/0.28) on resting
# control edges that all three sheets now spell as SEAM_IDLE.
SEAM_STRUCTURAL   = "rgba(165, 145, 163, 0.07)"  # 1.0593:1 on #020506 · EXEMPT
SEAM_IDLE         = "rgba(165, 145, 163, 0.22)"  # 1.3159:1 on #020506 · EXEMPT
#
# LADDER B -- STATE. SOLID palette stops, HUE-CODED, 3:1 floor, NO EXEMPTION.
# Solid removes the ground from the equation for the VALUE, which is what
# makes each stop exactly gate-checkable instead of a composite that has to be
# recomputed per surface. HUE-CODED is the accessibility requirement, not a
# preference: an alpha ladder can only make focus a BRIGHTER hover, never a
# DIFFERENT one, and rev 3 sec 3 line 169 requires keyboard focus be
# distinguishable from pointer hover -- "non-negotiable; this is the
# accessibility floor". accent.json `_why_hue_coded` records that the old
# alpha ladder "structurally could not meet" it. That is why these left alpha
# behind rather than being retuned.
#
# HOVER IS #d765a2 AND NOT #ae206c, and the reason is measured, not stylistic.
# #ae206c clears 3:1 only on a flat near-black bed (3.1384:1 on #020506,
# 3.0423:1 on #040b0e) and FAILS on every bed the glass material actually
# makes: 2.58:1 on the focused rim band, 2.97:1 unfocused, 2.72:1 on the inner
# face, 2.52:1 on the wallpaper bed. Solving the floor for the BED gives it a
# total light budget of L 0.00371, and the focused rim band's MEDIAN is
# 0.01247 -- over by 3.4x at the median, not merely in a bright corner. Owner
# ruling, and accent.json `_measured_beds.hover_fails_on_this_material...`:
# HOVER MOVES TO #d765a2, FOCUS STAYS #0aa2d6. Two hues, so the rev 3
# requirement survives structurally. NOTE WHAT IS NOT DONE -- the ground was
# not darkened and the material was not weakened to rescue the pinned stop.
STATE_HOVER       = "#d765a2"   # 6.1082:1 on #020506 · 5.9211:1 on #040b0e
STATE_ACTIVE      = "#d765a2"   # 6.1082:1 · on / checked / selected / pressed
STATE_FOCUS       = "#0aa2d6"   # 6.9646:1 · focus-visible · A DIFFERENT HUE
#
# ⚠ STATE_HOVER AND STATE_ACTIVE ARE THE SAME VALUE, AND THAT IS A KNOWN GAP
# AWAITING AN OWNER RULING -- it is recorded here rather than papered over.
# The published STATE ladder has three rungs; the bed ruling above moves hover
# onto the rung `active` already occupied, so three states now share two
# values. The states stay distinguishable by FILL (a checked control carries an
# accent fill, a hovered-unchecked one does not), which is the same argument
# seams._exemption runs on, so this is not a legibility failure -- but it does
# undo half of what splitting the ladder was for. #ffb3d9 (accent-peak,
# rose[6]) is the only plum-family stop that clears 3:1 on ALL SEVEN measured
# beds including the focused bright tail (3.67:1 where #d765a2 gives 1.81:1),
# and as a 1 px border it is inside `peak_luminance_breach.safe_as` ("a GLYPH,
# or a 1px core"). IT IS DELIBERATELY NOT APPLIED: `_derivation._roles`
# assigns accent-peak to focus-visible, and reassigning a published role is an
# owner call, not a lane's. See CHECKLIST WIP-847.
#
# DISABLED IS NOT A FOURTH STATE COLOUR. A control that cannot be operated has
# no state to report, so it falls back to being a mere boundary -- it drops to
# SEAM_STRUCTURAL and never glows. Its ~1.06:1 is therefore CORRECT BY
# CONSTRUCTION and 1.4.11-exempt like any seam; a reader measuring it against
# the 3:1 floor is measuring a seam against a state rule.
STATE_DISABLED    = SEAM_STRUCTURAL              # 1.0593:1 · EXEMPT, by rule
#
# Back-compat aliases. The EDGE_* spelling predates the two-ladder ruling and
# is imported by name elsewhere (nyxus_settings_kit.py), so the names survive
# while the VALUES move onto the ruling. EDGE_HOVER/EDGE_ACTIVE were the two
# alpha rungs doing a STATE job -- rgba(10,162,214,0.45) at 2.1558:1 and
# rgba(10,162,214,0.85) at 5.2144:1, the second of which was carrying active,
# focused AND pressed on one value.
EDGE_STRUCTURAL   = SEAM_STRUCTURAL
EDGE_IDLE         = SEAM_IDLE
EDGE_HOVER        = STATE_HOVER
EDGE_ACTIVE       = STATE_ACTIVE
EDGE_FOCUS        = STATE_FOCUS
EDGE_DISABLED     = STATE_DISABLED

# ── TRIPLE-BLACK SURFACE STACK (rev r14 · 2026-05-09) ──────────────────────
# Three layered shades of black. Each tier is distinct but harmonious —
# together they "pop" without color, just depth. Use them by elevation:
#   smoke = base/bars/panels       (lightest, most blur shows through)
#   ink   = raised cards/pebbles   (mid)
#   void  = popovers/active/modals (deepest, maximum pop)
BLACK_SMOKE       = "rgba(19, 16, 21, 0.55)"  # accent.json elevated
BLACK_INK         = "rgba(11, 9, 13, 0.78)"     # accent.json surface
BLACK_VOID        = "rgba(5, 4, 7, 0.92)"     # accent.json void

# Backward-compat aliases — legacy names map to new tiers.
GLASS_DARK        = BLACK_SMOKE
GLASS_DEEPER      = BLACK_INK
GLASS_DEEPEST     = BLACK_VOID

# ── WHITE GLOW ACCENT (use sparingly on wordmarks/key labels) ──────────────
GLOW_SOFT         = "rgba(255, 255, 255, 0.45)"
GLOW_BRIGHT       = "rgba(255, 255, 255, 0.85)"

# ── HAIRLINE BORDERS ────────────────────────────────────────────────────────
HAIRLINE_WHITE    = "rgba(255, 255, 255, 0.10)"  # 1px white border on cards
HAIRLINE_INK      = "rgba(0, 0, 0, 0.45)"        # 1px black border on hovers

# ── THE WIDGET MATERIAL (2026-08-28) ──────────────────────────────
# The owner, 2026-08-27: "I need all the Nyxus apps to carry the same look as
# the widgets -- that exact look, those colours, how they blend, however
# they're made. I think it's from the different layers or something."
#
# He is right that it is layers, and it is written down. The face of a desktop
# widget is `shell/Widgets.qml` `WidgetChip`, whose material block records the
# recipe it inherits from Start (`shell/Launcher.qml` Pane `id: card`):
#
#   · a translucent `Theme.panelMid` PAINT at alpha 0.34
#   · a swellGround RAMP as a second layer, Top/Mid/Foot 0.84 / 0.89 / 0.93
#   · a glacier[4] `#4f7fa6` seam
#   · `GlassEdge.body` held at **0** -- turning it on is WIP-259's photographed
#     "dark box on the wallpaper", the one failure every reversal has survived
#
# TWO LAYERS, NOT ONE NUMBER, and that is the whole point: a flat fill of the
# composited result is a different object under a moving wallpaper, because it
# cannot let anything through. The pair composites to alpha 0.894 at the head
# and 0.954 at the foot -- solid near-black glass that still breathes. Every
# value below is lifted from `shell/Theme.qml`, not chosen to look like it:
#
#   swellGroundTop  Qt.rgba(0.006, 0.014, 0.020, 0.84)  -> rgba(2, 4, 5, 0.84)
#   swellGroundMid  Qt.rgba(0.005, 0.011, 0.017, 0.89)  -> rgba(1, 3, 4, 0.89)
#   swellGroundFoot Qt.rgba(0.004, 0.008, 0.014, 0.93)  -> rgba(1, 2, 4, 0.93)
#   panelMid        Qt.rgba(0.010, 0.026, 0.034, 0.34)  -> rgba(3, 7, 9, 0.34)
#   shelfDeep       Qt.rgba(0.012, 0.032, 0.040, 0.34)  -> rgba(3, 8, 10, 0.34)
#
# ⚠ Do NOT collapse these into one rgba. The construction IS the look.
SWELL_GROUND_TOP  = "rgba(2, 4, 5, 0.84)"     # Theme.swellGroundTop
SWELL_GROUND_MID  = "rgba(1, 3, 4, 0.89)"     # Theme.swellGroundMid
SWELL_GROUND_FOOT = "rgba(1, 2, 4, 0.93)"     # Theme.swellGroundFoot
PANEL_MID         = "rgba(6, 5, 8, 0.34)"      # Theme.panelMid -- the paint
SHELF_DEEP        = "rgba(7, 6, 9, 0.34)"     # Theme.shelfDeep -- meter groove

# ── THE GLACIER LADDER (theme/accent.json _paint_layers.glacier) ────────────
# Seven stops, in accent.json's own order. The app layer had been spelling
# four of these as loose literals in six files; they are named here once so a
# rung cannot move in one app and not another. `_tokens.resolved` names the
# roles, and those names are what the rest of the build should import.
GLACIER = ("#c1adbf", "#231e24", "#1d191f", "#3f373f",
           "#8b7a8a", "#e1d6df", "#f8f6f8")
GLACIER_INTERACTIVE = GLACIER[0]   # #cba0ff  accent-interactive · 14.50:1 on void
GLACIER_DEEP        = GLACIER[3]   # #3a268a  accent-deep
GLACIER_HAIRLINE    = GLACIER[4]   # #7c70e0  accent-hairline · THE SEAM
GLACIER_PRIMARY     = GLACIER[5]   # #d9d5ff  accent-primary · meter fill
GLACIER_PEAK        = GLACIER[6]   # #fbf4ff  accent-peak · catch-light, focus ring

# The seam, the rule and the glow are ALPHA on glacier[4], which makes them
# SEAMS under `_tokens.edges.seams.idle._role` and therefore exempt from the
# 3:1 mark floor -- "alpha means seam, solid means state" (audit item 23).
# CARD_RULE is `Theme.soften(glacier[4], 0.34)` exactly: Widgets.qml ChipRule.
CARD_SEAM   = "rgba(134, 117, 133, 0.55)"  # glacier[4] · the card's fine bright seam
CARD_RULE   = "rgba(134, 117, 133, 0.34)"  # glacier[4] · head/body hairline
CARD_GLOW   = "rgba(134, 117, 133, 0.14)"  # glacier[4] · the soft outer glow
CARD_SHADOW = "rgba(5, 4, 7, 0.55)"        # void · the shadow the glow sits in

# ══ THE GLASS EDGE, TRANSCRIBED ══════════════════════════════════
#
# Layer 3 of the canonical five. In QML this is ONE child item --
# `shell/GlassEdge.qml` with `body: 0` -- and it draws four cues plus the
# bleed. CSS has no child items, so the one component becomes five
# `background-image` layers here. That is a transcription, not a second
# recipe: every number below is read out of `shell/Theme.qml` or out of the
# shader the Pane runs, and gate `13us` check 4 fails the build if any of
# them drifts from the token it came from.
#
# ⚠ THE ORDER IS THE QML STACKING ORDER, REVERSED. CSS paints the
# FIRST-listed `background-image` layer on TOP, QML paints the LAST-declared
# child on top. So the crown leads here and the paint trails, which is the
# same object seen from the same side -- not a different construction.
#
#   the CROWN   `shaders/pane.frag:116` adds vec3(0.82, 0.88, 1.00) at
#               `Pane.crown` 0.42, and lifts alpha to 0.42 x 0.9. That is
#               rgb(209, 224, 255) at 0.38, one pixel tall.
#               ⚠ It was the five-stop galaxy SWEEP_UI here until TRK-3372,
#               which is a second hue family on the one edge the widgets
#               draw as plain light -- the same defect TRK-3271 took off
#               `.headrule`. Reversing it is one constant.
#   the LIP     `Theme.glassLipTint` Qt.rgba(0.010, 0.040, 0.048, 0.52),
#               3 px, starting 1 px down (`glassLipTop` / `glassLipH`).
#   the SHEEN   `Theme.text` at `Theme.glassSheenA` 0.055, 30 px
#               (`glassSheenH`), starting where the Lip ends.
#   the GLAZE   `Theme.glazeTop` / `glazeMid` / `glazeFoot`, full height.
#   the BLEED   the three off-centre pools `shaders/bleed.frag:82-87` runs,
#               centre and radii as fractions so they scale with the host.
GLASS_CROWN     = "rgba(230, 221, 228, 0.38)"   # pane.frag crown · light, never a hue
GLASS_LIP       = "rgba(10, 8, 12, 0.52)"       # Theme.glassLipTint
GLASS_LIP_OUT   = "rgba(10, 8, 12, 0.00)"       # ... falling to nothing
GLASS_SHEEN     = "rgba(243, 238, 242, 0.055)"  # Theme.text at glassSheenA
GLASS_SHEEN_OUT = "rgba(243, 238, 242, 0.000)"
GLAZE_TOP       = "rgba(218, 205, 216, 0.050)"  # Theme.glazeTop
GLAZE_MID       = "rgba(143, 125, 142, 0.012)"  # Theme.glazeMid
GLAZE_FOOT      = "rgba(11, 10, 13, 0.130)"     # Theme.glazeFoot
# 2026-12-18 (P1-T7, the owner: keep the glass, show its plum in the corners a bit more): pools 1 and 3 are the
# shell glass's own plum (Theme.glassRichPlum, hue kept) at a strength that reads on a dark ground: the lit
# corner and the foot. They fade to nothing, so the middle of a window stays its ground. Pool 2 stays the light.
# nyxus_chrome.py's window rule and both GTK sheets write the same two pools.
BLEED_A         = "rgba(85, 20, 75, 0.360)"     # bleed.frag pool 1 · the lit corner
BLEED_A_OUT     = "rgba(85, 20, 75, 0.000)"
BLEED_B         = "rgba(165, 145, 163, 0.070)"  # bleed.frag pool 2 · #0aa2d6
BLEED_B_OUT     = "rgba(165, 145, 163, 0.000)"
BLEED_C         = "rgba(85, 20, 75, 0.260)"     # bleed.frag pool 3 · the foot
BLEED_C_OUT     = "rgba(85, 20, 75, 0.000)"

# The section header the reference capture shows on every card: a small
# uppercase letterspaced title with a coloured pip at the leading edge.
# Sizes and tracking are Theme.qml's tMicro / tCaption / trackMicro.
TRACK_MICRO   = "1.4px"   # Theme.trackMicro
SIZE_MICRO    = "9px"     # Theme.tMicro
SIZE_CAPTION  = "10px"    # Theme.tCaption

# ── HYPRLAND ACTIVE-BORDER RIM-LIGHT ────────────────────────────────────────
# Used by hyprland.conf col.active_border. 5-stop gradient at 135deg.
RIM_GRADIENT_135 = (
    "rgba(ffffffff) rgba(f3eef2ee) rgba(b9a2b6cc) "
    "rgba(05040799) rgba(000000ff) 135deg"
)
RIM_GRADIENT_INACTIVE_135 = (
    "rgba(f3eef222) rgba(b9a2b611) rgba(00000044) 135deg"
)

# ── DROP SHADOW ─────────────────────────────────────────────────────────────
SHADOW_INK_ACTIVE   = "rgba(0, 0, 0, 0.65)"   # focused window
SHADOW_INK_INACTIVE = "rgba(0, 0, 0, 0.20)"   # unfocused window

# ── HYPRLAND OPACITY ────────────────────────────────────────────────────────
WIN_OPACITY_FOCUSED   = 0.92
WIN_OPACITY_UNFOCUSED = 0.78

# ── BLUR (Hyprland) ─────────────────────────────────────────────────────────
BLUR_SIZE       = 14
BLUR_PASSES     = 4
BLUR_BRIGHTNESS = 0.92
BLUR_VIBRANCY   = 0.18
BLUR_NOISE      = 0.06

# ── RADII / SPACING ─────────────────────────────────────────────────────────
RADIUS_CARD     = 14
RADIUS_PILL     = 12
RADIUS_INPUT    = 10
HAIRLINE_PX     = 1
BORDER_PX       = 2

# ── FONTS ───────────────────────────────────────────────────────────────────
FONT_UI         = "Inter"
FONT_MONO       = "JetBrains Mono"
FONT_DISPLAY    = "Inter Display"   # fallback to Inter

# ── DEFAULT WINDOW SIZE CLAMPS ──────────────────────────────────────────────
# Enforced system-wide by nyxus_chrome.py monkey-patch.
MAX_DEFAULT_W = 700
MAX_DEFAULT_H = 480

# ── LIVE ACCENT (rev 2026-08-04) ────────────────────────────────────────────
# The desktop accent is owned by ~/.config/nyxus/accent.json and applied by
# nyxus-apply-accent (which regenerates the GTK CSS). Python apps get the
# SAME source of truth here: the active preset is read at import time, so
# every launch reflects whatever `nyxus accent set <name>` last applied.
# Fallback is the canonical GALAXY preset (theme/accent.json).
_ACCENT_FALLBACK = {
    # The owner's answer to "where should the rose actually appear" was
    # "Accent chips, icons, meters" -- which is exactly what this constant
    # drives: GTK switches, checks, progress, focus rings and every .primary
    # button across the app layer. It was teal, so the accent disagreed with
    # the rose chrome around it on every surface in the build.
    #
    # Note this was already half-decided: nyxus_launcher.py's own fallback
    # has read ACCENT_PRIMARY='#ae206c' for some time, so that app rendered
    # ROSE when this import failed and TEAL when it succeeded -- two different
    # looks depending on whether a file was readable.
    "primary":   "#ae206c",   # plum -- THE mark (Theme.qml accentSolid)
    "secondary": "#521e72",   # violet
    "warn":      "#9b621b",   # gold
    "ok":        "#2cf597",   # green
}

def _load_accent() -> dict:
    import json as _json
    import os as _os
    conf = _os.path.expanduser("~/.config/nyxus/accent.json")
    try:
        with open(conf, encoding="utf-8") as fh:
            data = _json.load(fh)
        preset = data.get("presets", {}).get(data.get("active", "galaxy"), {})
        out = dict(_ACCENT_FALLBACK)
        for key in out:
            val = preset.get(key)
            if isinstance(val, str) and len(val.lstrip("#")) == 6:
                out[key] = val if val.startswith("#") else "#" + val
        return out
    except Exception:
        return dict(_ACCENT_FALLBACK)

_ACCENT = _load_accent()
ACCENT_PRIMARY   = _ACCENT["primary"]
ACCENT_SECONDARY = _ACCENT["secondary"]
ACCENT_WARN      = _ACCENT["warn"]
ACCENT_OK        = _ACCENT["ok"]

def reload_accent() -> None:
    """Re-read accent.json (call after nyxus-apply-accent) and refresh the
    module-level ACCENT_* constants + the CSS template dict."""
    global ACCENT_PRIMARY, ACCENT_SECONDARY, ACCENT_WARN, ACCENT_OK, _ACCENT
    _ACCENT = _load_accent()
    ACCENT_PRIMARY   = _ACCENT["primary"]
    ACCENT_SECONDARY = _ACCENT["secondary"]
    ACCENT_WARN      = _ACCENT["warn"]
    ACCENT_OK        = _ACCENT["ok"]
    _PALETTE_DICT.update(
        ACCENT_PRIMARY=ACCENT_PRIMARY, ACCENT_SECONDARY=ACCENT_SECONDARY,
        ACCENT_WARN=ACCENT_WARN, ACCENT_OK=ACCENT_OK,
    )

# ── HUD VISUAL LANGUAGE (rev 2026-07-09 · from nyxus-home/style.py) ─────────
# The HOME HUD is the reference surface for every NYXUS window: near-black
# cards on rgba(1, 3, 4) void, 1px neon hairlines + solid accent top rules,
# JetBrains Mono small-caps micro-labels, dim-gray mono metadata, subtle
# neon bloom. These helpers are THE shared source — apps compose their CSS
# from them instead of duplicating card blocks.
#
# The keys are CSS class suffixes (.hud-card-pink, .hud-title-gold, …) and are
# referenced by name across every app, so they are kept even where the name no
# longer describes the hue. Four of them track the live accent.json preset; the
# rest are fixed stops of the galaxy sweep, chosen so no two keys collide.
def _hud_palette() -> dict:
    return {
        "pink":   PLUM,              # warm end of the purple ramp
        "cyan":   ACCENT_PRIMARY,    # teal — live
        "gold":   ACCENT_WARN,       # live
        "purple": ACCENT_SECONDARY,  # violet — live
        "green":  ACCENT_OK,         # live
        "orange": ACCENT_WARN,
        "blue":   AZURE,
        "red":    RED_FIXED,
        "orchid": ORCHID,
        "mono":   WHITE_OFF,
    }

HUD_PALETTE = _hud_palette()
# The neon family, in sweep order, with gold and red at the end. Apps that
# colour a list of cards walk this rather than picking one hue.
HUD_NEONS = ["#0aa2d6", "#064f95", "#1e03ad", "#521e72", "#ae206c",
             "#aa6ece", "#9b621b", "#ff2d55"]
# Grounds from accent.json _emission.base: void / surface / elevated.
HUD_VOID       = "rgba(5, 4, 7, 0.97)"     # window background
HUD_CARD_BG    = "rgba(11, 9, 13, 0.93)"     # card background
HUD_CARD_HOVER = "rgba(19, 16, 21, 0.97)"
HUD_INPUT_BG   = "rgba(0, 0, 0, 0.45)"

# Graffiti type system (ships in ~/.local/share/fonts/nyxus):
#   Permanent Marker — spray-paint wordmarks / card headers
#   Caveat           — handwritten script greetings / flourishes
#   Orbitron         — chunky techno numerals (clock/gauge style)
FONT_GRAFFITI = "Permanent Marker"
FONT_SCRIPT   = "Caveat"
FONT_TECH     = "Orbitron"


def neon_flicker_css() -> str:
    """Just the neon-sign flicker keyframes + opt-in classes, for apps
    that keep their own stylesheet (e.g. nyxus_settings)."""
    return """
@keyframes nyx-neon-flicker {
    0%     { opacity: 1; }
    38.0%  { opacity: 1; }
    38.6%  { opacity: 0.42; }
    39.2%  { opacity: 0.95; }
    40.1%  { opacity: 0.30; filter: saturate(0.35) brightness(0.8); }
    40.9%  { opacity: 1;    filter: none; }
    61.0%  { opacity: 1; }
    61.5%  { opacity: 0.72; }
    62.2%  { opacity: 1; }
    85.0%  { opacity: 1; }
    85.5%  { opacity: 0.48; }
    86.2%  { opacity: 0.92; }
    87.0%  { opacity: 0.58; filter: saturate(0.45); }
    87.8%  { opacity: 1;    filter: none; }
    100%   { opacity: 1; }
}
.neon-flicker      { animation: nyx-neon-flicker 8s linear infinite; }
.neon-flicker-slow { animation: nyx-neon-flicker 13s linear infinite; }
"""


def hud_base_css(window_selector: str = "window") -> str:
    """Void background + generic HUD label classes shared by all apps."""
    return f"""
{window_selector} {{
    background: {HUD_VOID};
    color: {WHITE_OFF};
    font-family: "Inter Display", "{FONT_MONO}", sans-serif;
}}
.hud-tag {{
    font-family: "{FONT_MONO}", monospace;
    font-size: 9px;
    color: alpha({WHITE_OFF}, 0.66);
    letter-spacing: 0.28em;
}}
.hud-stamp {{
    font-family: "{FONT_MONO}", monospace;
    font-size: 8px;
    color: {GREY_TERTIARY};
    letter-spacing: 0.22em;
}}
.hud-dim {{
    font-family: "{FONT_MONO}", monospace;
    font-size: 9px;
    color: {GREY_MID};
    letter-spacing: 0.12em;
}}
.hud-value {{
    font-family: "{FONT_MONO}", monospace;
    font-weight: 700;
    color: {WHITE_OFF};
    text-shadow: 0 0 8px alpha({WHITE_OFF}, 0.35);
}}
scrollbar, scrollbar trough {{ background: transparent; }}
scrollbar slider {{
    background: alpha({WHITE_OFF}, 0.18);
    border-radius: 999px;
    min-width: 5px;
}}
/* graffiti voice — spray wordmarks, script flourishes, techno numerals */
.hud-script {{
    font-family: "{FONT_SCRIPT}", cursive;
    font-size: 26px;
    color: {WHITE_OFF};
    text-shadow: 0 0 14px alpha({WHITE_OFF}, 0.40),
                 0 0 28px alpha({WHITE_OFF}, 0.20);
}}
.hud-tech {{
    font-family: "{FONT_TECH}", "{FONT_MONO}", monospace;
    font-weight: 700;
    color: {WHITE_OFF};
    text-shadow: 0 0 14px alpha({WHITE_OFF}, 0.55),
                 0 0 28px alpha({WHITE_OFF}, 0.27);
}}
""" + neon_flicker_css()


def hud_header_css(name: str, color: str) -> str:
    """Neon section-header trio (glyph + small-caps title + laser rule),
    identical to the HUD ghost cards. Includes a spray-paint wordmark
    variant (.hud-spray-{name}) in the graffiti Permanent Marker voice."""
    return f"""
.hud-spray-{name} {{
    font-family: "{FONT_GRAFFITI}", cursive;
    font-size: 22px;
    color: {color};
    text-shadow: 0 0 10px alpha({color}, 0.70),
                 0 0 26px alpha({color}, 0.40),
                 0 0 48px alpha({color}, 0.20);
    letter-spacing: 0.03em;
}}
.hud-script-{name} {{
    font-family: "{FONT_SCRIPT}", cursive;
    font-size: 24px;
    color: {color};
    text-shadow: 0 0 12px alpha({color}, 0.55);
}}
.hud-glyph-{name} {{
    color: {color};
    font-size: 16px;
    text-shadow: 0 0 10px {color}, 0 0 18px alpha({color}, 0.55);
}}
.hud-title-{name} {{
    font-family: "{FONT_MONO}", monospace;
    font-size: 12px;
    font-weight: 700;
    color: {color};
    letter-spacing: 0.30em;
    text-shadow: 0 0 8px alpha({color}, 0.45);
}}
.hud-rule-{name} {{
    background: linear-gradient(to right,
        {color}, alpha({color}, 0.35), transparent);
    min-height: 1px;
}}
"""


def hud_card_css(name: str, color: str) -> str:
    """Near-black HUD card + button/input family in one neon hue —
    ported verbatim from nyxus-home style.py so every app matches."""
    return f"""
.hud-card-{name} {{
    background: {HUD_CARD_BG};
    border: 1px dashed alpha({color}, 0.75);
    border-top: 2px solid {color};
    border-radius: 8px;
    padding: 12px 14px;
    box-shadow: 0 0 18px alpha({color}, 0.34),
                0 6px 22px rgba(0,0,0,0.55),
                inset 0 0 24px rgba(0,0,0,0.18);
    transition: box-shadow 320ms ease, border-color 320ms ease;
}}
.hud-card-{name}:hover {{
    background: {HUD_CARD_HOVER};
    border-color: alpha({color}, 0.95);
    box-shadow: 0 0 30px alpha({color}, 0.55),
                0 10px 34px rgba(0,0,0,0.65),
                inset 0 0 24px rgba(0,0,0,0.18);
}}
.hud-htitle-{name} {{
    font-family: "Inter Display", cursive;
    font-size: 24px;
    font-weight: 700;
    color: {color};
    text-shadow: 0 0 8px alpha({color}, 0.40);
    letter-spacing: 0.02em;
}}
.hud-btn-{name} {{
    background: transparent;
    border: 1px solid alpha({color}, 0.34);
    color: {color};
    font-family: "{FONT_MONO}", monospace;
    font-size: 9px;
    letter-spacing: 0.18em;
    padding: 4px 9px;
    border-radius: 2px;
}}
.hud-btn-{name}:hover {{
    background: alpha({color}, 0.13);
    border-color: {color};
}}
.hud-btn-primary-{name} {{
    background: alpha({color}, 0.13);
    border: 1px solid {color};
    color: {color};
    font-family: "{FONT_MONO}", monospace;
    font-size: 10px;
    letter-spacing: 0.18em;
    font-weight: 700;
    padding: 6px 11px;
    border-radius: 3px;
    text-shadow: 0 0 6px alpha({color}, 0.55);
}}
.hud-btn-primary-{name}:hover {{
    background: alpha({color}, 0.25);
    box-shadow: 0 0 14px alpha({color}, 0.55);
}}
.hud-input-{name} {{
    background: {HUD_INPUT_BG};
    border: 1px dashed alpha({color}, 0.34);
    border-radius: 3px;
    color: {WHITE_OFF};
    padding: 5px 8px;
    font-family: "{FONT_MONO}", monospace;
    font-size: 11px;
}}
.hud-input-{name}:focus, .hud-input-{name}:focus-within {{
    border-color: {color};
    border-style: solid;
    box-shadow: 0 0 12px alpha({color}, 0.40);
}}
""" + hud_header_css(name, color)


def hud_css_bundle(window_selector: str = "window",
                   hues: tuple = ()) -> str:
    """Base + one card family per requested hue name (default: all)."""
    pal = _hud_palette()
    names = hues or tuple(pal.keys())
    css = hud_base_css(window_selector)
    for n in names:
        if n in pal:
            css += hud_card_css(n, pal[n])
    return css


def install_hud_css(css: str) -> bool:
    """Install app CSS at PRIORITY_USER + 1 so it outranks the universal
    nyxus_chrome glass layer (which loads at PRIORITY_USER and would
    otherwise silently flatten every HUD card back to monochrome —
    exactly how nyxus-home/style.py wins the cascade)."""
    try:
        import gi
        gi.require_version("Gtk", "4.0")
        from gi.repository import Gtk, Gdk
        display = Gdk.Display.get_default()
        if display is None:
            return False
        prov = Gtk.CssProvider()
        prov.load_from_data(css.encode("utf-8"))
        Gtk.StyleContext.add_provider_for_display(
            display, prov, Gtk.STYLE_PROVIDER_PRIORITY_USER + 1)
        return True
    except Exception:
        return False


# ── GRADIENT BUILDERS (restored 2026-08-12) ─────────────────────────────────
# nyxus_clock.py has imported `sweep_css` and `ramp_css` from this module since
# it was written, and this module has never defined them. So the `try` in
# nyxus_clock raised ImportError on EVERY Clock launch and the `except` branch's
# hardcoded copies are what actually rendered — the same failure mode as
# TEAL_GLOW / GOLD_GLOW in nyxus_glass.py (WIP-309, above), and the same fix.
#
# The bodies below are deliberately NOT the ones that fallback carried. That
# copy had drifted: its sweep was down to three stops (teal → indigo → plum),
# having lost azure and violet, so the one window rule the Clock draws was a
# different gradient from the identical rule every other app draws. These
# follow this module's own idiom instead — identical in form to
# nyxus_glass._grad() and nyxus_media._sweep_css(), the two places the build
# already builds a gradient out of these constants.
#
# No flat fills: an accent is a RAMP and the identity is the SWEEP. Both
# helpers emit opaque palette stops only — no `transparent` terminator, because
# a colour at alpha 0 reads as a grey hole on a near-black ground.
def ramp_css(stops, angle: str = "135deg") -> str:
    """An accent ramp as a CSS gradient.

    `stops` is any ramp tuple this module exports (RAMP_TEAL, RAMP_INDIGO,
    RAMP_PURPLE, RAMP_GOLD) or the SWEEP itself. The default angle is
    nyxus_glass._grad()'s, so a ramp built here and one built there land on
    the same diagonal instead of disagreeing by 45 degrees.

        ramp_css(RAMP_TEAL)
        -> 'linear-gradient(135deg, #5cc6ea, #0aa2d6, #026282)'
    """
    return f"linear-gradient({angle}, " + ", ".join(stops) + ")"


def sweep_css(angle: str = "135deg", stops=None) -> str:
    """The signature sweep — teal → azure → indigo → violet → plum.

    Defaults to this module's SWEEP. `stops` overrides it for a caller that
    needs a re-weighted sweep (nyxus_glass.SWEEP_UI drops teal, which the live
    paint measures at 0.2%), so that decision stays at the call site instead of
    forking this function.

        sweep_css("90deg")
        -> 'linear-gradient(90deg, #0aa2d6, #064f95, #1e03ad, #521e72, #ae206c)'
    """
    return ramp_css(SWEEP if stops is None else stops, angle)


# ── HELPERS ─────────────────────────────────────────────────────────────────
def hex_to_rgba_tuple(h: str, a: float = 1.0):
    """'#edf1ff' -> (0.93, 0.95, 1.0, 1.0). For Cairo / Gdk.RGBA fields."""
    h = h.lstrip("#")
    if len(h) == 6:
        return (int(h[0:2], 16) / 255.0,
                int(h[2:4], 16) / 255.0,
                int(h[4:6], 16) / 255.0,
                a)
    raise ValueError(f"bad hex: {h}")

def rgba_str(h: str, a: float = 1.0) -> str:
    """'#edf1ff', 0.5 -> 'rgba(237, 241, 255, 0.5)'. For CSS strings."""
    h = h.lstrip("#")
    return (f"rgba({int(h[0:2], 16)}, "
            f"{int(h[2:4], 16)}, "
            f"{int(h[4:6], 16)}, {a})")

# ── FORBIDDEN EVERYWHERE (sanity check helper) ──────────────────────────────
# Apps may call assert_no_forbidden(text) at import time on their CSS to
# fail loudly if they accidentally reintroduce a banned color.
# Banned leftovers (DARK MIRROR gold/cream, off-brand neons) AND the inherited
# GALAXY canon. The alien hexes used to be exempt here because this list
# was written while they *were* the identity; leaving them exempt after the
# fork is how they survived in ~140 files. Gate 13pr enforces the same set
# statically at bake time — this tuple is the runtime half of the same rule.
#
# ── SCOPE: THIS LIST GOVERNS CHROME, NOT TEXT (ruled 2026-08-17) ─────────────
# FORBIDDEN exists to keep a superseded palette out of the CHROME — surfaces,
# borders, fills. It is NOT the governing rule for a text coloriser. Anything
# that renders a glyph is governed by NYXUS_GLASS §1.3's contrast floors
# instead, and where the two disagree the contrast floor wins, because an
# unreadable label is a worse defect than an off-palette one.
#
# That is not hypothetical. Measured against the terminal ground, three of the
# replacements this list prescribes FAIL the 4.5:1 text floor while the value
# shipping today PASSES it: magenta 6.07:1 -> 3.14:1, orange 8.67:1 -> 4.05:1,
# yellow 16.14:1 -> 4.05:1. Orange and yellow are also prescribed the SAME
# replacement, so an eight-colour scatter would have collapsed to seven.
#
# usr/local/bin/nyxus-glow is the worked example and carries its own note: its
# emit() sets a 24-bit FOREGROUND on glyphs a person reads, so it colours text
# and is not a chrome surface. Do not "fix" it to match this list.
#
# Colours are named by role and slot in this paragraph on purpose — gate 13pm
# scans colour-writing files for alien literals and does not exempt comments,
# so documenting a banned value in prose is itself a way to trip a gate.
FORBIDDEN = (
    # GALAXY — the identity this product forked away from.
    "#7d3dff",   # prism violet   -> VIOLET       #521e72
    "#ff2dad",   # hot magenta    -> PLUM         #ae206c
    "#2bd2ff",   # cyan           -> CYAN_FIXED   #0aa2d6
    "#39ff14",   # alien lime     -> GREEN_OK     #2cf597 / AZURE #064f95
    "#ff8a1e",   # orange         -> YELLOW_FIXED #9b621b / INDIGO #1e03ad
    "#ff8c28", "#ff5a14",         # the other alien oranges
    "#ffe600",   # yellow         -> YELLOW_FIXED #9b621b
    "#e367ff",   # orchid         -> ORCHID       #aa6ece
    "#fff4d6",   # cream hot core -> teal glow    #5cc6ea
    "#ffc450",   # amber corona   -> CYAN_FIXED / YELLOW_FIXED
    "#eef2fa",   # alien text     -> WHITE_OFF    #edf1ff
    "#05060a",   # alien void     -> VOID         #020506
    "#ff5500", "#ff00ff", "#cc44ff", "#22d3ee", "#d4a73a", "#ec4899",
    "#f0e8fa", "#a855f7", "#ffff00", "#0088ff", "#8800ff",
    "#cc00ff", "#ff3344", "#ff4d6d", "#ffd700", "#6fffb0", "#00aaff",
    "#bf5cff", "#f5f3ef", "#fbfaf6",
    "#d4b87a", "#f4ead5", "#a06bff",
    # Added 2026-08-01. docs/DESIGN_CONTRACT.md §4 has banned these since the
    # July relock, but they were never in this tuple, so assert_no_forbidden()
    # could not catch them — and they were still live in the icon and cursor
    # generators (which bake straight into the shipped icon theme), the
    # wallpaper generator, and the GRUB theme generator.
    "#e8edf5",   # DARK MIRROR off-white   -> WHITE_OFF   #edf1ff
    "#82ffd2",   # off-brand mint          -> ACCENT_OK   #2cf597
    "#ffb45e",   # off-brand amber         -> ACCENT_WARN #9b621b
    "#3ad8ff",   # old cyan                -> CYAN_FIXED  #0aa2d6
    "#4d9fff",   # drift cyan              -> CYAN_FIXED  #0aa2d6
    "#ff7849", "#ff4d6b", "#6dffcf",       # off-brand neons
    "#0a0a14", "#050308",                  # cream-era voids
    "#1caef2", "#6526ff", "#7949f2",       # wallpaper-drift set
    "#ff2667", "#ffb026", "#26ffb7",
    "#ebe8e2", "#ddd9d3",                  # cream paper surfaces
    "#1a1816", "#58524c", "#9e948a",       # cream paper ink
)

def assert_no_forbidden(text: str, source: str = "<inline>") -> None:
    low = text.lower()
    bad = [c for c in FORBIDDEN if c in low]
    if bad:
        raise RuntimeError(
            f"NYXUS palette violation in {source}: forbidden colors "
            f"{bad} — use nyxus_palette constants instead."
        )

# ── CSS TEMPLATE FORMATTER ──────────────────────────────────────────────────
# Apps that embed CSS as a Python string can use placeholders instead of
# hex literals. CSS braces must be doubled ({{ }}) inside the template.
#
#   CSS = format_css("""
#     window {{ background: {GLASS_DARK}; color: {WHITE_OFF}; }}
#     entry  {{ border: 1px solid {HAIRLINE_WHITE}; }}
#   """)
#
# Future palette changes propagate automatically — apps never need to be
# touched again.
_PALETTE_DICT = {
    "WHITE_PURE": WHITE_PURE, "WHITE_OFF": WHITE_OFF,
    "GREY_LIGHT": GREY_LIGHT, "GREY_MID": GREY_MID,
    "GREY_TERTIARY": GREY_TERTIARY,
    "INK_FADED": INK_FADED, "INK_BLACK": INK_BLACK,
    "VOID": VOID, "ORCHID": ORCHID, "GREEN_OK": GREEN_OK,
    "CYAN_FIXED": CYAN_FIXED, "RED_FIXED": RED_FIXED,
    "YELLOW_FIXED": YELLOW_FIXED,
    "TEAL": TEAL, "AZURE": AZURE, "INDIGO": INDIGO,
    "VIOLET": VIOLET, "PLUM": PLUM, "GOLD": GOLD,
    "SURFACE": SURFACE, "ELEVATED": ELEVATED,
    "BLACK_SMOKE": BLACK_SMOKE, "BLACK_INK": BLACK_INK, "BLACK_VOID": BLACK_VOID,
    "GLOW_SOFT": GLOW_SOFT, "GLOW_BRIGHT": GLOW_BRIGHT,
    "GLASS_DARK": GLASS_DARK, "GLASS_DEEPER": GLASS_DEEPER,
    "GLASS_DEEPEST": GLASS_DEEPEST,
    "HAIRLINE_WHITE": HAIRLINE_WHITE, "HAIRLINE_INK": HAIRLINE_INK,
    # The two edge ladders, exported 2026-08-17 so a sheet that
    # needs a state edge interpolates the published rung instead of typing an
    # alpha. Both spellings resolve; see the ladder block for why EDGE_*
    # survives as an alias.
    "SEAM_STRUCTURAL": SEAM_STRUCTURAL, "SEAM_IDLE": SEAM_IDLE,
    "STATE_HOVER": STATE_HOVER, "STATE_ACTIVE": STATE_ACTIVE,
    "STATE_FOCUS": STATE_FOCUS, "STATE_DISABLED": STATE_DISABLED,
    "EDGE_STRUCTURAL": EDGE_STRUCTURAL, "EDGE_IDLE": EDGE_IDLE,
    "EDGE_HOVER": EDGE_HOVER, "EDGE_ACTIVE": EDGE_ACTIVE,
    "EDGE_FOCUS": EDGE_FOCUS, "EDGE_DISABLED": EDGE_DISABLED,
    "SHADOW_INK_ACTIVE": SHADOW_INK_ACTIVE,
    "SHADOW_INK_INACTIVE": SHADOW_INK_INACTIVE,
    "RADIUS_CARD": RADIUS_CARD, "RADIUS_PILL": RADIUS_PILL,
    "RADIUS_INPUT": RADIUS_INPUT,
    "HAIRLINE_PX": HAIRLINE_PX, "BORDER_PX": BORDER_PX,
    "FONT_UI": FONT_UI, "FONT_MONO": FONT_MONO, "FONT_DISPLAY": FONT_DISPLAY,
    "ACCENT_PRIMARY": ACCENT_PRIMARY, "ACCENT_SECONDARY": ACCENT_SECONDARY,
    "ACCENT_WARN": ACCENT_WARN, "ACCENT_OK": ACCENT_OK,
    "BRAND_PALETTE": BRAND_PALETTE, "HUD_VOID": HUD_VOID,
}

def format_css(tpl: str) -> str:
    """Substitute {WHITE_OFF}, {GLASS_DARK}, etc. with palette values.

    CSS literal braces must be doubled in the template ({{ }})."""
    return tpl.format_map(_PALETTE_DICT)


__all__ = [
    "BRAND_PALETTE",
    "WHITE_PURE", "WHITE_OFF", "GREY_LIGHT", "GREY_MID", "GREY_TERTIARY",
    "INK_FADED", "INK_BLACK",
    "VOID", "ORCHID", "GREEN_OK", "CYAN_FIXED", "RED_FIXED", "YELLOW_FIXED",
    "TEAL", "AZURE", "INDIGO", "VIOLET", "PLUM", "GOLD", "SWEEP",
    "RAMP_TEAL", "RAMP_INDIGO", "RAMP_PURPLE", "RAMP_GOLD",
    "SURFACE", "ELEVATED",
    # The chrome ladder (accent.json _chrome), exported 2026-08-09 so an app
    # that needs a solid surface takes the mark darkened rather than inventing
    # a near-black of its own — which is how five different "elevated" darks
    # got into the build in the first place.
    "CHROME_DEEP", "CHROME_DARK", "CHROME_SHADE", "CHROME_BODY",
    "CHROME_EDGE", "CHROME_BORDER",
    "MARK", "MARK_SOFT", "MARK_GLOW", "RED_SOFT", "RIM_LIGHT", "RIM_DIM",
    "BLACK_SMOKE", "BLACK_INK", "BLACK_VOID",
    "GLOW_SOFT", "GLOW_BRIGHT",
    "GLASS_DARK", "GLASS_DEEPER", "GLASS_DEEPEST",
    "HAIRLINE_WHITE", "HAIRLINE_INK",
    # The widget material -- the two layers, the ladder it is
    # seamed with, and the type tokens its section header is set in.
    "SWELL_GROUND_TOP", "SWELL_GROUND_MID", "SWELL_GROUND_FOOT",
    "PANEL_MID", "SHELF_DEEP",
    "GLACIER", "GLACIER_INTERACTIVE", "GLACIER_DEEP", "GLACIER_HAIRLINE",
    "GLACIER_PRIMARY", "GLACIER_PEAK",
    "CARD_SEAM", "CARD_RULE", "CARD_GLOW", "CARD_SHADOW",
    "GLASS_CROWN", "GLASS_LIP", "GLASS_LIP_OUT",
    "GLASS_SHEEN", "GLASS_SHEEN_OUT",
    "GLAZE_TOP", "GLAZE_MID", "GLAZE_FOOT",
    "BLEED_A", "BLEED_A_OUT", "BLEED_B", "BLEED_B_OUT",
    "BLEED_C", "BLEED_C_OUT",
    "TRACK_MICRO", "SIZE_MICRO", "SIZE_CAPTION",
    # The two edge ladders (accent.json _tokens.edges). SEAM_* is alpha and
    # 1.4.11-exempt; STATE_* is solid, hue-coded and held to 3:1.
    "SEAM_STRUCTURAL", "SEAM_IDLE",
    "STATE_HOVER", "STATE_ACTIVE", "STATE_FOCUS", "STATE_DISABLED",
    "EDGE_STRUCTURAL", "EDGE_IDLE", "EDGE_HOVER", "EDGE_ACTIVE",
    "EDGE_FOCUS", "EDGE_DISABLED",
    "RIM_GRADIENT_135", "RIM_GRADIENT_INACTIVE_135",
    "SHADOW_INK_ACTIVE", "SHADOW_INK_INACTIVE",
    "WIN_OPACITY_FOCUSED", "WIN_OPACITY_UNFOCUSED",
    "BLUR_SIZE", "BLUR_PASSES", "BLUR_BRIGHTNESS", "BLUR_VIBRANCY", "BLUR_NOISE",
    "RADIUS_CARD", "RADIUS_PILL", "RADIUS_INPUT", "HAIRLINE_PX", "BORDER_PX",
    "FONT_UI", "FONT_MONO", "FONT_DISPLAY",
    "ACCENT_PRIMARY", "ACCENT_SECONDARY", "ACCENT_WARN", "ACCENT_OK",
    "reload_accent",
    "MAX_DEFAULT_W", "MAX_DEFAULT_H",
    "hex_to_rgba_tuple", "rgba_str", "assert_no_forbidden",
    "ramp_css", "sweep_css",
    "format_css", "FORBIDDEN",
    "HUD_PALETTE", "HUD_NEONS", "HUD_VOID", "HUD_CARD_BG",
    "HUD_CARD_HOVER", "HUD_INPUT_BG",
    "FONT_GRAFFITI", "FONT_SCRIPT", "FONT_TECH",
    "hud_base_css", "hud_header_css", "hud_card_css", "hud_css_bundle",
    "install_hud_css", "neon_flicker_css",
]


# ---------------------------------------------------------------------------
# APP ACCENTS — one identity per app, drawn from the palette already shipped
# ---------------------------------------------------------------------------
# Owner, 2026-09-06: "the apps theme i want to make sure it has more feature
# more of a real look and meaning not plain and bla stuck to a single color".
#
# THE PROBLEM THIS SOLVES. Every app in this build hand-writes its own glacier
# CSS, so every app looks like every other app. `hud_header_css(name, color)`
# has always taken a colour and only nyxus_launcher.py ever passed a varying
# one — the machinery was here, unused.
#
# ⚠ A FAMILY IS A RAMP, NOT A TINT, and that is the whole difference between
# this and dipping each window in a colour. Every app gets THREE stops and uses
# all of them at different depths: `deep` under the header where it should
# barely register, `base` for the thing that says which app this is, `glow` for
# the one lit edge. An app painted in a single flat hue is exactly the "plain
# and bla" being complained about; an app with a ramp has somewhere to go.
#
# ⚠ THE SEMANTICS ARE NOT PART OF THIS AND NEVER MOVE. Red stays error, green
# stays ok, magma stays destroy-and-record — in every app, whatever its accent.
# That is the rule that decides the magma question: if Files wore magma as its
# identity, a real error in Files would vanish into its own furniture. Magma
# gets exactly one app, Capture, because capture already MEANS "this matters",
# which is what magma means everywhere else.
#
# Every hex below is an existing member of accent.json's _palette_fixed or
# Theme.qml's paintLayers. Nothing here is a new colour, so nothing here needs
# a new ruling — and `assert_accents_clean()` proves it against FORBIDDEN.
ACCENT_FAMILIES = {
    #            deep        base        glow
    "teal":   ("#026282", "#0aa2d6", "#5cc6ea"),
    "azure":  ("#01203e", "#064f95", "#52a0ea"),
    "indigo": ("#0e0153", "#1e03ad", "#7a63f0"),
    "violet": ("#280c3a", "#521e72", "#aa6ece"),
    "plum":   ("#630e3c", "#ae206c", "#d765a2"),
    "coral":  ("#a03028", "#cd5e56", "#e0ada9"),
    "gold":   ("#50310b", "#9b621b", "#d8a464"),
    "magma":  ("#58100f", "#a33214", "#ff7847"),
    # The eight above leave a 176-degree hole in the wheel between gold (70)
    # and teal (246) -- the entire green range, measured, not guessed. These
    # two fill it and are placed 43 degrees apart so rule 8 reads them as two
    # families rather than one: the splits come out 64 / 43 / 69.
    #   fern  leaf green, 134 -- something living and looked after
    #   jade  sea green,  177 -- the healthy end of a gauge
    # Both glows clear 10.8:1 on VOID, alongside teal (10.4) and coral (10.4).
    "fern":   ("#16380f", "#3d8526", "#86cf63"),
    "jade":   ("#04322b", "#0a9078", "#46d2b7"),
}

# ⚠ MAGMA'S TWO WORKING STOPS, NAMED — because the SEMANTIC use of magma is
# not the same thing as the app-accent use, and only one app (Capture) is
# allowed the accent. The ruling above says it plainly: "magma stays
# destroy-and-record -- in every app, whatever its accent". Every app
# therefore needs to reach these two stops for a destructive button or an
# over-threshold reading, and reaching into ACCENT_FAMILIES["magma"][2] at a
# call site would be exactly the retyping this module exists to prevent.
#
# Derived from the tuple above rather than restated, so there is still ONE
# declaration of the colour and a rename cannot leave these dangling.
MAGMA_DEEP, MAGMA_BASE, MAGMA_GLOW = ACCENT_FAMILIES["magma"]

# ── the widgets' load ladder, which GTK could not previously reach ──────
#
# Measured out of shell/CellMeter.qml:75-87 and shell/CellSpark.qml:66-68.
# A widget meter is not one colour: it counts value in capsules and CHANGES
# HUE with load. The GTK meter paints GLACIER_PRIMARY at every value, so a
# meter at 8% and one at 96% render identically -- the "everything looks the
# same" complaint, in one function.
#
# ⚠ MAGMA_PEAK IS NOT ACCENT_FAMILIES["magma"][0]. The QML paint layer has a
# magma[0] of #f7a83b -- a warm catch-light, lighter than the family's own
# deep #58100f -- and it had no Python name at all, so a GTK meter could not
# reach the warm end of the ladder even by hand.
MAGMA_PEAK        = "#f7a83b"    # hot catch-light, the head of a lit capsule
GREEN_DIM         = "#09c36c"    # Theme.success.dim -- the resting green on
                                 # the network name; GREEN_OK is the BRIGHT
                                 # one and reads as an alert at rest

LOAD_CALM         = GLACIER_PRIMARY   # pct < 60
LOAD_BUSY         = "#d8a464"         # 60 <= pct < 85  (gold glow)
LOAD_HOT          = MAGMA_GLOW        # pct >= 85
LOAD_CALM_PEAK    = GLACIER_PEAK      # each band's catch-light
LOAD_BUSY_PEAK    = MAGMA_PEAK
LOAD_HOT_PEAK     = MAGMA_PEAK
LOAD_BUSY_AT      = 60
LOAD_HOT_AT       = 85


def load_band(pct: float, *, banded: bool = True, hot: bool = False):
    """The widgets' three-band ladder, as (fill, catch_light).

    `banded=False` is the widgets' own override for an inverted scale such as
    battery, where a LOW reading is the bad one -- there the caller decides
    with `hot` rather than the value deciding for itself.
    """
    if not banded:
        return (LOAD_HOT, LOAD_HOT_PEAK) if hot else (LOAD_CALM,
                                                      LOAD_CALM_PEAK)
    if hot or pct >= LOAD_HOT_AT:
        return LOAD_HOT, LOAD_HOT_PEAK
    if pct >= LOAD_BUSY_AT:
        return LOAD_BUSY, LOAD_BUSY_PEAK
    return LOAD_CALM, LOAD_CALM_PEAK

# Assigned from what each app IS, not from what was left over.
APP_ACCENTS = {
    "settings": "teal",     # it IS the system, so it keeps the system colour
    "files":    "azure",    # structure and navigation; lets thumbnails carry colour
    "terminal": "gold",     # the machine talking back
    "store":    "violet",   # browsing and choosing
    "media":    "plum",     # the wallpaper's own hue; the player inherits it
    "monitor":  "indigo",   # instruments and readouts
    "hardware": "indigo",
    "security": "coral",    # warm enough to sit up for, without taking error red
    "capture":  "magma",    # the one app that earns magma
    # 2026-09-06 — NYXUS Brain, the local assistant.
    #
    # ⚠ CORAL IS THE ONLY WARM FAMILY WITH NO VISIBLE NEIGHBOUR, and that
    # is why it is here rather than a second teal. Brain lands in the Start
    # menu's `system` category beside Settings (teal), Hardware (indigo),
    # System Monitor (indigo) and Help; a cold accent there would make it
    # the fifth blue panel in a column of blue panels, which is the "one
    # solid color" complaint that opened DESIGN_DEPTH_2026-09-06.md.
    #
    # `security` also names coral and has no roster tile of its own, so
    # nothing on screen wears it today. If a Security app is ever built,
    # these two are the pair to re-check — not because sharing a family is
    # wrong (indigo already serves Monitor and Hardware) but because they
    # would then be neighbours, which is the property that matters.
    #
    # ⚠ NOT MAGMA. Brain answers questions; it destroys nothing. Magma
    # means "this matters" everywhere in this build and Capture owns it,
    # so a chat window wearing it would spend the one alarm colour on the
    # calmest app in the roster.
    "brain":    "coral",    # warm, so it is not the fifth blue system panel

    # ══ 2026-09-07 · THE REST OF THE ROSTER ═══════════════════════════════
    # Owner: "we still need to add color to all the apps and everything else".
    # Measured first: only SIX of thirty-six windowed apps called app_accent().
    # The map existed and thirty apps ignored it, which is most of why the
    # build reads as one blue.
    #
    # ⚠ ASSIGNED BY FUNCTION, SO NEIGHBOURS RELATE. The Start menu groups
    # apps into rows, and the property that matters is what sits BESIDE what
    # (the reasoning already recorded for brain/coral above). Apps that do the
    # same KIND of work share a family; apps that sit together in a row do
    # not repeat one.
    #
    # ⚠ MAGMA IS NOT ASSIGNED HERE. Capture owns it, and it means "this
    # matters" everywhere in this build. Spending it on a roster tile would
    # cost the one alarm colour the whole palette has.

    # ── time: reading a number off a face ────────────────────────────────
    # ⚠ NOT "glacier" — that is a Theme ladder, not an ACCENT_FAMILIES key,
    # and assert_accents_clean() rejected it on the first run. Teal's glow
    # stop IS glacier (#5cc6ea), so teal is how an app wears that colour.
    "clock":      "teal",      # the plainest instrument; pale, quiet, legible
    "calendar":   "teal",      # same job at a different scale
    "reminders":  "teal",

    # ── the file family: structure and navigation, thumbnails carry colour
    "archive":    "azure",     # Files' sibling — it IS a folder you unpack
    "backup":     "azure",
    "drop":       "azure",

    # ── writing: the page is the subject, so the chrome stays warm and low
    "notes":      "gold",      # Terminal's family: text you made, on a page
    "notepad":    "gold",
    "stickies":   "gold",

    # ── looking at things: Media's family, so the player and its viewers relate
    "viewer":     "plum",
    "reader":     "plum",
    "weather":    "violet",    # a picture of the sky; Store's family, not Media's

    # ── the system tray of small utilities: Settings' own teal
    "account":    "teal",
    "battery":      "jade",   # a charge gauge; green IS its healthy end
    "netusage":     "jade",   # the same gauge measuring a different flow
    "updater":    "teal",
    "parental":     "fern",   # something living, looked after
    "clipboard":  "teal",
    "welcome":      "fern",   # the first thing a fresh install shows

    # ── instruments, beside Monitor and Hardware
    "control":    "indigo",

    # ── the calculator is a keypad: gold, with Terminal and the writing tools
    "calculator": "gold",

    # ⚠ powermenu takes NO accent and that is deliberate: PowerMenu.qml
    # carries the 2026-08-19 ruling "ice for rest chrome; magma for
    # destructive. One family per control" — it already assigns colour by
    # what each button DOES, and an app-wide wash would flatten exactly the
    # distinction that ruling exists to protect.
    #
    # ⚠ help / wallpaper_studio / screensaver / launcher / settings pages
    # are also deliberately absent: Help's leaves and the wallpaper surfaces
    # ARE the content, and a wash over them competes with the thing being
    # shown.
}

# The alphas the rest of this build already washes with, so an accent surface
# sits at the same depth as the glacier one it replaces.
ACCENT_ALPHA_FLOOR = 0.18   # under a header — present, not announced
ACCENT_ALPHA_WASH = 0.10    # a selected row
ACCENT_ALPHA_EDGE = 0.55    # the lit edge / focus ring

DEFAULT_ACCENT = "teal"


def accent_family(name: str) -> tuple:
    """(deep, base, glow) for a family name; the system teal if unknown.

    Unknown falls back rather than raising: a typo in one app's id must not be
    the thing that stops that app from starting.
    """
    return ACCENT_FAMILIES.get(name, ACCENT_FAMILIES[DEFAULT_ACCENT])


def app_accent(app_id: str) -> dict:
    """Everything one app needs to wear its identity.

    Returns the three stops plus the washes derived at this build's own alphas,
    so a call site never hand-mixes an rgba and never has to know the numbers.
    """
    fam = APP_ACCENTS.get(app_id, DEFAULT_ACCENT)
    deep, base, glow = accent_family(fam)
    return {
        "family": fam,
        "deep": deep,
        "base": base,
        "glow": glow,
        "floor": rgba_str(deep, ACCENT_ALPHA_FLOOR),
        "wash": rgba_str(base, ACCENT_ALPHA_WASH),
        "edge": rgba_str(glow, ACCENT_ALPHA_EDGE),
    }


def assert_accents_clean() -> None:
    """No accent may be a banned colour, and every family must be a full ramp.

    Runs at import. A forbidden hex reaching a shipped app through the accent
    table would be exactly the drift FORBIDDEN exists to stop, and it would
    arrive in EVERY app at once rather than one stylesheet.
    """
    for fam, stops in ACCENT_FAMILIES.items():
        if len(stops) != 3:
            raise RuntimeError("accent family %r is not a 3-stop ramp" % fam)
        for h in stops:
            if not (isinstance(h, str) and h.startswith("#") and len(h) == 7):
                raise RuntimeError("accent %r has a malformed stop %r" % (fam, h))
        assert_no_forbidden(" ".join(stops), "ACCENT_FAMILIES[%r]" % fam)
    for app, fam in APP_ACCENTS.items():
        if fam not in ACCENT_FAMILIES:
            raise RuntimeError("app %r asks for unknown accent %r" % (app, fam))


assert_accents_clean()


# ---------------------------------------------------------------------------
# DERIVED RUNGS — new colours made FROM the accent families, hue-locked
# ---------------------------------------------------------------------------
# Owner, 2026-09-07: "we can make new color with those colors and the hue so
# lets use them so everything can get brought to life more the hierichy
# everything needs in depths features with different colors at different
# levels and depths".
#
# ⚠ WHAT THIS IS FOR, AND WHY A THREE-STOP RAMP WAS NOT ENOUGH. `app_accent()`
# hands an app `deep` / `base` / `glow`. That answers WHICH APP. It does not
# answer WHICH LEVEL: a panel, a card standing on that panel, the card you
# have chosen and the card the keyboard is on are FOUR depths, and three
# stops cannot separate four things without one of them doing double duty.
# Every app in this build that tried anyway ended up with a card and a panel
# one point of RGB apart — the defect DESIGN_DEPTH_2026-09-06.md was opened
# to remove.
#
# ⚠ RULE 8 IS NOT LIFTED AND THIS IS WHY THE DERIVATION IS HUE-LOCKED.
# `derive()` moves LIGHTNESS and SATURATION only; the hue it is handed is the
# hue it returns, to the precision HLS round-tripping allows. So a derived
# rung can never be a second hue, can never be 40 deg from its parent, and
# `assert_derived_hue_locked()` proves it at import for every rung shipped
# below. Mixing ACROSS families is still the thing that produces putty:
# gold over glacier measured hue 76 deg at saturation 0.09 (162 deg apart,
# 74% of the chroma gone). Nothing here mixes across a family.
#
# ⚠ AND A DERIVED COLOUR MUST EARN A NAME AND A REASON. That is the whole
# difference between a palette and a pile of hexes: every rung below is
# named, has a sentence saying what it is FOR, and is reachable only through
# `accent_depth()`. An app that wants a one-off writes a rung here or does
# without.

import colorsys as _colorsys


def hex_to_hls(h: str) -> tuple:
    """'#9b621b' -> (hue, lightness, saturation), each 0..1."""
    h = h.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    return _colorsys.rgb_to_hls(r, g, b)


def hls_to_hex(hue: float, light: float, sat: float) -> str:
    """The inverse, clamped. Never returns a malformed hex."""
    light = min(1.0, max(0.0, light))
    sat = min(1.0, max(0.0, sat))
    r, g, b = _colorsys.hls_to_rgb(hue % 1.0, light, sat)
    return "#%02x%02x%02x" % (int(round(r * 255)),
                              int(round(g * 255)),
                              int(round(b * 255)))


def hue_degrees(h: str) -> float:
    """Hue of a hex in degrees, 0..360. The unit rule 8 is written in."""
    return hex_to_hls(h)[0] * 360.0


def hue_delta(a: str, b: str) -> float:
    """The SHORT way round the wheel between two hexes, in degrees, 0..180.

    This is the number rule 8 puts a 40 deg ceiling on. It is a function
    rather than a comment because a comment cannot fail a build.
    """
    d = abs(hue_degrees(a) - hue_degrees(b)) % 360.0
    return 360.0 - d if d > 180.0 else d


HUE_MIX_MAX_DEG = 40.0   # rule 8's ceiling, in one place


def assert_mixable(a: str, b: str, source: str = "<inline>") -> None:
    """Refuse a cross-wheel mix before it becomes putty on someone's screen.

    ⚠ Call this at the point of LAYERING, not only of blending: compositing
    two washes through `glass_stack(over=...)` IS mixing them, and the lane
    that shipped olive gold-over-glacier on 2026-09-07 did it that way.
    """
    d = hue_delta(a, b)
    if d > HUE_MIX_MAX_DEG:
        raise RuntimeError(
            "NYXUS rule 8 violation in %s: %s and %s are %.1f deg apart "
            "(ceiling %.1f). A mix this wide loses most of its chroma and "
            "lands on grey putty - derive WITHIN a family instead."
            % (source, a, b, d, HUE_MIX_MAX_DEG))


def derive(base_hex: str, light: float = 0.0, sat: float = 0.0) -> str:
    """A new colour from an old one, with the HUE HELD FIXED.

    `light` and `sat` are additive offsets in HLS space, so +0.10 lightness
    is "one notch up the same ramp" rather than "a different colour". This
    is the ONLY sanctioned way to make a new hex in this build, and holding
    the hue is what makes it safe: a derived rung is by construction 0 deg
    from its parent, so it can never be the second hue rule 8 bans.
    """
    hu, li, sa = hex_to_hls(base_hex)
    return hls_to_hex(hu, li + light, sa + sat)


# ── THE DEPTH LADDER, one family, five levels ──────────────────────────────
# The offsets, and the reason each exists. These are DELTAS off the family's
# own stops, so every family gets the same ladder in its own hue and no
# family needs a table of its own.
#
#   ground   the window behind everything. Almost the void, barely tinted:
#            you should not be able to name its colour, only notice that the
#            app is warm or cool.
#   panel    a region OF the window — a sidebar, a deck, a toolbar band.
#   card     an object standing ON a panel. This is the rung an app reaches
#            for most, and it is `deep` itself: unmodified, so the ladder
#            has an anchor that is a real palette member.
#   chosen   the one you picked. A STANDING CHOICE, not keyboard focus —
#            Files' drop-target lesson: one ring must not answer two
#            questions.
#   lit      the edge / crown / wordmark. The only rung allowed to be bright.
#
# ⚠ THE STEPS ARE NOT EVEN AND THAT IS DELIBERATE. Dark ends of a ramp
# compress: the eye separates (2,4,5) from (7,19,24) far less easily than it
# separates two rungs of the same size up at mid-lightness. The low steps are
# therefore bigger in lightness and SMALLER in saturation, which is also what
# keeps `ground` from reading as a coloured window.
_DEPTH_OFFSETS = {
    "ground": ("deep", -0.045, -0.30),
    "panel":  ("deep", -0.022, -0.16),
    "card":   ("deep",  0.000,  0.00),
    "chosen": ("base",  0.000,  0.00),
    "lit":    ("glow",  0.000,  0.00),
}

DEPTH_LEVELS = tuple(_DEPTH_OFFSETS)


def accent_depth(app_id: str) -> dict:
    """The five-level ladder for one app, in that app's own family.

    Returns a dict of level -> hex plus the alpha washes the build already
    uses, so a call site never hand-mixes an rgba and never invents a rung.
    An app gets DIFFERENT COLOURS AT DIFFERENT DEPTHS from one call, which is
    the thing the owner asked for and the thing three stops could not give.
    """
    acc = app_accent(app_id)
    stops = {"deep": acc["deep"], "base": acc["base"], "glow": acc["glow"]}
    out = {"family": acc["family"]}
    for level, (stop, dl, ds) in _DEPTH_OFFSETS.items():
        out[level] = derive(stops[stop], dl, ds) if (dl or ds) else stops[stop]
    out["floor"] = rgba_str(out["panel"], ACCENT_ALPHA_FLOOR)
    out["wash"] = rgba_str(out["chosen"], ACCENT_ALPHA_WASH)
    out["edge"] = rgba_str(out["lit"], ACCENT_ALPHA_EDGE)
    return out


# ── THE NAMED RUNGS, and the one that exists to settle a collision ─────────
#
# ⚠ GOLD_IDENT — NOTES / NOTEPAD's IDENTITY GOLD, WHICH IS NOT THEIR STATE
# GOLD. This rung exists for one measured reason. `nyxus_notes.py` already
# spends gold on MEANING: PINNED is a solid GOLD_DEEP plate with GOLD_LIT
# type, and `.dirty` (unsaved work) is GOLD_LIT type. Notes' assigned accent
# family is ALSO gold. Rule 4 outranks identity — PINNED means something and
# an app's name does not — so the identity is what has to move.
#
# It moves SIDEWAYS ALONG ITS OWN RAMP: same hue (33 deg, gold, 0.39 deg off
# its parent and computed rather than asserted), a tenth less saturation, a
# notch LIGHTER. The alternative — a second hue for Notes — is the thing
# rule 8 and TRK-3271 both exist to prevent.
#
# ⚠ AND THE FIRST VERSION OF THIS RUNG WAS WRONG IN A WAY WORTH RECORDING,
# BECAUSE IT WAS WRONG IN THE FLATTERING DIRECTION. It was
# `derive(RAMP_GOLD[0], -0.030, -0.30)` — darker than PINNED and
# at a third of the chroma, chosen so that it could not possibly be confused
# with the state gold. It could not. It also could not be SEEN: the capture
# measured the Notes tool band moving from HLS saturation 0.161 to 0.076,
# i.e. the band came out LESS colourful than the glacier glaze it replaced,
# while the row would have said the app now wears gold. That is the WIP-618
# shape exactly — a change recorded as an improvement while regressing the
# property it names — and the only reason it was caught is that the band was
# photographed and sampled instead of read.
#
# ⚠ THE SEPARATION FROM PINNED WAS NEVER CARRIED BY DARKNESS ANYWAY, which
# is what made the first version a cost with no benefit. It is carried by
# KIND (this rung only ever appears at alpha, spread across a band; PINNED
# is a solid plate with a lit border and lit type) and by PLACE (chrome
# versus the note list). Those two do all the work, so the rung is free to
# be the value that actually reads.
#
# Measured, over the ground the Notes tool band actually composites onto
# (4, 12, 17): at alpha 0.50 this lands at (46, 34, 18), hue 35.8, HLS
# saturation 0.449, lightness 0.125 — a colour you can name, still dark
# enough to be furniture. PINNED's plate is solid (80, 49, 11) with a
# #d8a464 rim. Nobody is confusing those.
GOLD_IDENT = derive(RAMP_GOLD[0], 0.030, -0.10)   # off RAMP_GOLD[0]
#
# ⚠ AND THE OTHER HALF OF THAT RULING IS NOT A COLOUR AT ALL. In the two
# apps where gold already means something, the identity gold is worn only as
# a GROUND AT ALPHA and never as type or as a solid fill — the build's own
# `alpha means seam, solid means state` discriminator (audit item 23),
# applied to a hue instead of to an edge. So the two golds differ in KIND,
# not merely in rung, and no capture can confuse them.

DERIVED_RUNGS = {
    "gold_ident": (GOLD_IDENT, RAMP_GOLD[0]),
}


def assert_derived_hue_locked() -> None:
    """Every derived rung is 0 deg from its parent, and legal.

    ⚠ This gate COMPUTES the property it asserts rather than stating it
    beside the value. A comment saying "same hue" cannot notice the day
    someone edits the offsets to take a shortcut.
    """
    for name, (child, parent) in DERIVED_RUNGS.items():
        d = hue_delta(child, parent)
        if d > 1.0:
            raise RuntimeError(
                "derived rung %r is %.2f deg off its parent %s - derive() "
                "must hold the hue" % (name, d, parent))
        assert_no_forbidden(child, "DERIVED_RUNGS[%r]" % name)
    for app in APP_ACCENTS:
        lad = accent_depth(app)
        rungs = [lad[l] for l in DEPTH_LEVELS]
        for r in rungs:
            assert_no_forbidden(r, "accent_depth(%r)" % app)
        for i in range(len(rungs) - 1):
            d = hue_delta(rungs[i], rungs[i + 1])
            if d > HUE_MIX_MAX_DEG:
                raise RuntimeError(
                    "accent_depth(%r) rungs %s and %s are %.1f deg apart"
                    % (app, rungs[i], rungs[i + 1], d))


assert_derived_hue_locked()

__all__ += [
    "ACCENT_FAMILIES", "APP_ACCENTS", "DEFAULT_ACCENT",
    "ACCENT_ALPHA_FLOOR", "ACCENT_ALPHA_WASH", "ACCENT_ALPHA_EDGE",
    "accent_family", "app_accent", "accent_depth", "DEPTH_LEVELS",
    "hex_to_hls", "hls_to_hex", "hue_degrees", "hue_delta",
    "assert_mixable", "derive", "HUE_MIX_MAX_DEG",
    "GOLD_IDENT", "DERIVED_RUNGS",
]


# ══ THE 16-COLOUR ANSI CELL TABLE (TRK-3927, 2026-09-07) ═══════════════
#
# ⚠ THIS IS NOT CHROME AND IT MUST NEVER BE SWEPT INTO GLACIER. These are
# the sixteen colours a shell writes CELLS in: `git diff`'s red and green,
# `ls --color`'s directory blue, a compiler's error red, every TUI's
# accents. Recolouring them toward the theme's own hue would not make the
# terminal match the widgets, it would make `git diff` unreadable — the
# 2026-08-11 defect this table was built to fix, when a "pure monochrome
# ramp, no neon" mapped red, green, blue, magenta and cyan onto the same
# two greys and took the SEMANTICS with the neon.
#
# ⚠ SO WHY IS IT IN THE PALETTE AT ALL, IF IT IS EXEMPT FROM THE THEME?
# Because it was sixteen hand-typed hexes inside nyxus_terminal.py, and
# that is the difference between "a colour this build owns" and "a colour
# somebody typed". Every value below is one theme/accent.json already
# names — the ladders' `body` stops for the normal slots, their `glow`
# stops for the bright ones — so the table has always BEEN theme data
# living in an app file, unreachable by anything that wanted to move it.
# Naming it here makes it movable and the exemption explicit and
# reviewable, instead of a count of hexes an audit has to guess about.
#
# Slot order is the ANSI order and is not negotiable; the comment on each
# line is the accent.json ladder and stop it comes from.
ANSI_16 = (
    "#03040c",   # 0  black           base.void
    "#a61e14",   # 1  red             coral.body
    "#09c36c",   # 2  green           green ladder, dark   (= GREEN_DIM)
    "#a66514",   # 3  yellow          gold.body
    "#145ea6",   # 4  blue            azure.body
    "#a61462",   # 5  magenta         plum.body
    "#0aa2d6",   # 6  cyan            teal.accent          (= TEAL)
    "#a9b3d9",   # 7  white           text.muted           (= RIM_LIGHT)
    "#0b102a",   # 8  bright black    base.elevated
    "#cd5e56",   # 9  bright red      coral.accent
    "#2cf597",   # 10 bright green    green ladder, mid    (= GREEN_OK)
    "#d8a464",   # 11 bright yellow   gold.glow            (= GOLD_GLOW)
    "#52a0ea",   # 12 bright blue     azure.glow
    "#d765a2",   # 13 bright magenta  plum.glow            (= MARK_GLOW)
    "#5cc6ea",   # 14 bright cyan     teal.glow            (= TEAL_GLOW)
    "#edf1ff",   # 15 bright white    text.text            (= WHITE_OFF)
)

# ⚠ AND THE EXEMPTION IS COMPUTED, NOT ASSERTED. `assert_no_forbidden` is
# what every other colour in this file is checked against, and running it
# here would fail: several ANSI slots are deliberately outside the chrome
# canon, which is the whole point of the table. What IS checked is the
# thing that would actually break a terminal — a duplicate slot, which is
# exactly how the 2026-08-11 monochrome ramp destroyed `git diff`'s red
# and green by mapping them to one value.
if len(set(c.lower() for c in ANSI_16)) != 16:
    raise RuntimeError(
        "ANSI_16 has duplicate slots — a shell cannot distinguish two "
        "colours that render identically, which is how `git diff` lost "
        "its red and green in 2026-08.")

__all__ += ["ANSI_16"]
