# Design guide: the one look

This is the short guide. It says what the Nyxus look is and where to find each value.
The long rulebook, with behaviour rules for keyboard, right-click, drag, undo and copy, is
[`design/NYXUS-DESIGN-GUIDE.md`](design/NYXUS-DESIGN-GUIDE.md). The pixel work and its
rejected ideas are in [`../archive/ship-1211/quickshell-main-1204-only/docs/PIXEL-PERFECT-LOG.md`](../archive/ship-1211/quickshell-main-1204-only/docs/PIXEL-PERFECT-LOG.md).

**Rule for this page:** every value here comes from `quickshell/Theme.qml`, the token module.
In your own code, never type a colour or a size. Read it from `Theme`.

## 1. The one look

**v1.0 ships one look: Black from the Glass.** It is what the default settings show
(`theme_master`, `theme_bleed`, `glass_rich` and `glass_one_surface` all on, high contrast
off, which makes `Theme.mxBleed` true). Section 3a is its spec. The ice description below
is what the look falls back to when `theme_bleed` or `theme_master` is switched off. It is
kept so each step is a one-key undo. Do not build new work for it.

The fallback: **ice glass with thin copper accents**.

- Ice: deep plum, teal and glacier layers over the living galaxy wallpaper.
- Copper: a warm, thin accent. It marks what is on, what is hot, and the warm end of a
  gradient. It is never a large fill and never body text.
- The older "Magma" look is still in the code as `lookMagma ? ... : ...` choices, but it is
  parked. Do not build for it, render it or add new branches for it. Do not delete it.
- Do not add a way to switch the look.

## 2. The layered signature (do not flatten)

Five layers, from the back to the front:

1. an opaque floor,
2. translucent paint,
3. the swell ground ramp,
4. the glass edge (`GlassEdge`),
5. the glacier seam and the outer glow.

The bar, the flyout (`SidePanel.qml`), the widgets and the etched crystal tiles
(`CutRect`) wear it. A new surface wears it from the start. A flat surface is a bug.
The glass must be cheap to draw: a hidden surface must not repaint. Never trade the look
for speed.

Other fixed parts of the look:

- Edges run rose to cyan.
- A swirl is shown only when its control is latched on.
- Hierarchy is by rung: the same thing looks the same everywhere.

## 3. Colour tokens

All colour is `Theme.<name>`. Names and the ice values they hold today:

| Role | Token | Value |
|---|---|---|
| Text | `text`, `textMuted`, `textDim` | `#edf1ff`, `#c9d0e8`, `#a8aecc` (high contrast switches to white and light grey) |
| Teal | `teal` | `#06C8FF` |
| Cyan | `iceCyan` | `#33EEFF` |
| Plum | `plum`, `plumBody`, `plumGlow` | `#B935EE`, `#9A28E4`, `#F7A2FF` |
| Accent (selected, the mark) | `accent`, `accentSolid` | the plum above |
| Type on a solid accent | `accentInk` | `#ffffff` |
| Copper | `copper`, `copperGlow`, `copperDeep` | `#D96B3C`, `#F2955F`, `#7A3418` |
| OK | `ok` | `#2cf597` |
| Error | `danger` | `#ff2d55` (errors only, never focus) |
| Warning | `warn` (`gold`) | `#c0632f` |

### 3a. The v1.0 look: Black from the Glass

These are the values under the default settings. The table above is the ice fallback.

| Role | Token | Value |
|---|---|---|
| The one light | `swaW` / `mbW` | `#FFFFFF` |
| Words | `swaT1` (also `text`, `textValue`) | `#F3EEF2` |
| Labels | `swaT2` (also `textLabel`, `textDim`) | `#B9A2B6` |
| Hints | `swaT3` (also `textHintInk`) | `#A08B9D` |
| Black | `swaOnyx` / `mbOnyx` | `#050407` |
| Raised black | `swaJet` / `mbJet` | `#0E0C11` |
| The plum glass (the corner pools' peak) | `glassRichPlum` | `#150613` |
| Hairline | `swaHair` | the label colour at 0.10 |
| Error | `lmBad` | `#FF5C7A` |
| Warning (GTK apps) | `warning_color` in `gtk.css` | `#d8a464` |

- White is the only light. A warning and an error are meanings, not light: they keep their colour.
- The only blacks are Onyx and Jet. No gold, cream, ember, purple,
  teal or cyan, and no rim, sheen or glow.
- Hot or selected is told by a stronger white and a word, never by a hue.
- The bottom bar, the lock screen and the greeter are frozen. They read the `keep*` tokens
  and do not follow this look. Do not change a `keep*` value.

The same values are written in three places that cannot read `Theme.qml`:

| Where | What it paints |
|---|---|
| `quickshell/Prefs.qml`, `applyHyprLook()`, the glass arm | the GTK accent in `look-override.css` and the window edge |
| `gtk-3.0/gtk.css` and `gtk-4.0/gtk.css`, the `NYXUS-GLASS-LAYER` block | GTK 3 and GTK 4 apps |
| `opt/nyxus/nyxus_palette.py`, the grounds, words, chrome and seams | the Python apps |

`tests/test_p1t1_glass_palette.py` checks all three against `Theme.qml`. If you change a
token, run it. It names each place that has to follow.

Rules:

- **Interface colour** (backgrounds, text, edges, controls, icon ink) comes from `Theme`
  and follows the look. **Content colour** (scene art, brand logos, true black behind
  video, wallpaper) lives in the one content file, `quickshell/ContentPalette.qml`, and
  does not follow the look.
- A hover or press is a **multiplier of the ladder**, not a new colour: `aWash` (0.10),
  `aRim` (0.22), `aFocus` (0.85), `pressDimA` (0.32).
- Colour never carries meaning alone. Pair it with a word, a shape or an icon.
- Copper from `Theme` only. On the plum layered surfaces, a copper accent must leave the
  plum base (glass, tint, frost) untouched.

## 4. Spacing, radius, strokes

A 4 px grid. All of these are `Theme` tokens:

| Token | s1 | s2 | s3 | s4 | s5 | s6 | s7 | s8 | s9 | s10 | s12 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| px | 2 | 4 | 6 | 8 | 12 | 16 | 20 | 24 | 32 | 40 | 48 |

- Radius: `r0` 0, `r1` 8, `r2` 14, `r3` 22, `rFull` 999. A surface is rounded only where it
  is free. Where it meets the bar or a screen edge it is flush (`r0`).
- Strokes: `strokeHair` (exactly one device pixel) for rules and borders, `strokeBold` (two)
  for focus rings and selection. Nothing is thinner.
- Chrome: the bar zone is `chromeH` (84 px) and its seam is `seamH` (3 px).
- Pixel grid: every position and size goes through `Theme.px()`, `pxUp`, `pxDown`,
  `pxMid` or `pxCell`, so an edge lands on a whole device pixel at 1.0x and at 1.25x.
  Strokes go through `strokeW()`. Layer and effect textures use `Theme.texSize()`.
- Hover that grows a tile changes its real size with `Theme.grow(base, f)`. Do not use a
  scale transform that rests on screen: it is soft for as long as the pointer stays.
- Window size and minimum size are the app's own (`implicitWidth`, `minimumSize`). Fill the
  window; avoid scrolling where the content can fit; no clutter.

## 5. Type

| Use | Font token | Notes |
|---|---|---|
| Text, menus, labels | `fUi` | Inter |
| Titles, 20 px and up | `fUiTitle` | Inter Display (tighter at large size) |
| Numbers that change | `fNum` | mono, so digits do not move |
| Icons, special | `fIcon`, `fMark`, `fScript`, `fTech`, `fEmoji` | named uses only |

Never use Inter Display under 20 px, or Inter for text at 20 px or more.

Size scale (`typePx()` scales it with the Appearance size and Accessibility text scale):

| Token | tJumbo | tDisplay | tTitle | tHead | tBody | tLabel | tCaption | tMicro |
|---|---|---|---|---|---|---|---|---|
| px | 64 | 30 | 20 | 15 | 13 | 12 | 10 | 9 |

Draw text with `Theme.textCrisp` so it stays sharp. Wrap every string in `qsTr()`.

## 6. Icons

- Sizes: `iconXs` 12, `iconSm` 16, `iconMd` 20, `iconLg` 24, `iconXl` 32. Draw an icon at one
  of these, never a scaled bitmap of another size. 16, 20 and 24 have their own
  pixel-fitted drawings.
- Tiers: a glyph alone up to `iconSmallMax` (20); above that, the disc (ground, ring, glyph).
  `iconMenu` 16 for rows, `iconRow` 32 for a Settings row, `iconIndex` 22 for an index entry.
- Use the shared `NyxIcon` and its set (`NyxIcons.js`). Icon ink follows the look.
- Every icon-only button has a tooltip (`KitTip`) and an accessible name.

## 7. Motion

One system. Exits are faster than entrances, on purpose.

| Token | Time (ms) | Use |
|---|---|---|
| `durInstant` | 90 | immediate feedback |
| `durHover` | 120 | hover wash in and out |
| `durQuick` | 150 | small changes |
| `durOpen` | 160 | open and close, no bounce |
| `durSink` | 200 | exits |
| `durBase` | 260 | the default |
| `durRise` | 340 | entrances |
| `durSettle` | 640 | slow settle |
| `durCeremony` | 900 | rare, large moments |

- Curves: `curveRise`, `curveSink`, `curveMove`. `curveSnap` overshoots by 4 percent and is
  for confirmations only (a toggle committing, a value landing).
- Open surfaces rise by `openRisePx` (6). Small things travel `riseDist` (14).
- Every duration goes through `motionMs()`, which returns 0 when **Reduce motion** is on.
- **Reduce motion** (`reduced_motion`) and **High contrast** (`high_contrast`) are
  switches in Settings, off by default. **Reduce transparency** is approved as an opt-in
  switch, but it is **planned**: there is no such setting in this tree yet.

## 8. Focus, hover, press

- Focus: `FocusRing`, thin and lit, `focusRingGap` (2 px) outside the field. One focus colour,
  never a second outline colour. Error red is never used for focus.
- Hover: `HoverWash` (a soft lit wash). Press: a slight dim.
- Open and close: `Presence`. Edges: `GlassEdge`, `CanonEdge`, `SmoothRect`.

## 9. Before you call a surface done

- No colour literal and no raw size outside `Theme` (and `ContentPalette` for content).
- It wears the layered glass. All states are drawn: empty, loading, error.
- Keyboard, right-click and drag work where a person would try them.
- A destructive action asks first.
- Reduce motion and High contrast are respected.
- Run `bash scripts/check-all.sh`, cold-load it in the fence, and compare screenshots at
  real size.

## 10. Known gaps in this tree

- `tools/pixel-lint.sh`, the check that rejects fractional geometry and stray colour
  literals, is described in `archive/ship-1211/quickshell-main-1204-only/docs/PIXEL-PERFECT-LOG.md` but is **not in the
  build source yet**. It exists in the live shell tree. Until it lands here,
  `scripts/check-all.sh` does not run it.
- `Theme.qml` is a locked file (see its header). Change it only with the owner's approval.
- Black from the Glass does not reach these yet (2026-12-18):
  - The accent, state and terminal colours in `opt/nyxus/nyxus_palette.py` (`SWEEP`,
    `RAMP_*`, `STATE_*`, `ACCENT_FAMILIES`, `ANSI_16`) are still the teal-to-plum set. They
    mirror `accent.json` and carry their own rulings, so they need an owner decision.
  - `skel/nyxus/nyxus_palette.py` is an older copy of the palette and was not changed.
  - The shipped `gtk-*/look-override.css` placeholder still holds the ice accent, because
    `scripts/check-theme-switch.py` requires it. The shell rewrites that file when it starts.
  - A few shared tokens in `Theme.qml` are still warm or cold under the default look
    (`tealGlow`, `teal`, the `sky*` and `chip*` sets). Some are read by the lock screen and
    the greeter, which are frozen.
