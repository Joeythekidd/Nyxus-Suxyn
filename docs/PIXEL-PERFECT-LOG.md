# Pixel-perfect pass (Q-042): the log

Every tradeoff, every rejected approach, every "could not fix because". Written as the work
went, so a later session does not re-try the same dead ends.

Evidence (captures, crops, raw tool output) lives outside the repo, in the agent scratch
folder `scratch/q042-1204/` (referred to below as `EV/`). Fence captures are in
`scratch/alienware-sync-1201/fence/out/q042-*` (`FX/`).

## 1. What was measured first (Phase 1)

| Question | Answer | Raw output |
|---|---|---|
| Scale on the target laptop | 1920x1200 at 165 Hz, scale 1 | `EV/phase1/01-monitors-alienware.txt` |
| Scale on the bench laptop | 1920x1080 at 144 Hz, scale 1 | `EV/phase1/01-monitors-msi.txt` |
| Font files | Inter and Inter Display resolve to the installed Inter collection | `EV/phase1/02-fontconfig-alienware.txt` |
| Fontconfig (user) | antialias on, hinting on, hintslight, rgba rgb, lcddefault | same file |
| Compositor blur | off globally, and off again for every shell layer by rule | `EV/phase1/05-hyprland-alienware.txt` |
| XWayland | `force_zero_scaling = 1`, nearest-neighbour | same file |
| Layers / effects / scale transforms | list of every file | `EV/phase1/03-layers-effects-scale.txt` |
| Fractional geometry | 454 bindings | `EV/phase1/04-noninteger-geometry.txt`, `EV/phase1/00-pixel-lint-BASELINE.txt` |

**Scale: no change recommended.** Both machines already run at exactly 1.0, so one logical
pixel is one device pixel. There was no fractional-scale blur to remove and no tradeoff to put
in front of the owner. Every helper still multiplies by `Theme.dpr`, so the work holds if a
scale is ever chosen.

**Compositor: nothing to install.** Blur is off, the layer rule is in place and XWayland is
unscaled, both live and in the build source (the three conf files differ only by a watermark
comment line). No packaged conf or install script was needed for this part.

## 2. The rules, and the guard that keeps them

`tools/pixel-lint.sh` (gated in `scripts/check-all.sh`, step 4b) fails on:

| Code | Fails on | Baseline | Now |
|---|---|---|---|
| GEOM | a position / size / margin / spacing / stroke that can land between device pixels (fraction, division, fractional token) and is not inside a snap helper | 454 | 0 |
| LAYER | `layer.enabled` or a `ShaderEffectSource` without `textureSize: Theme.texSize(..)` | 65 | 0 |
| TYPE | Inter Display under 20 px, Inter (text) at 20 px or more | 40 | 0 |
| TEXT | a text element with no `renderType`, or on the distance-field renderer | 22 | 0 |
| ICON | an interface icon decoded at another size than the device pixels it covers | 14 | 0 |
| HEX | a colour literal outside the token modules (also inside SVG / CSS strings) | 449 lines | 0 |

Exemptions are written in the source, on the line, with a reason
(`// pixel-lint: <code> — <reason>`); an exemption with no reason is itself a failure and the
lint prints every one. There is no allowlist file. Current exemptions: see section 6. The one exception is the two owner-locked look files
(section 6, LOCKED).

The lint was mutation-tested: one bad line of each kind, injected into a copy of the tree,
fails every rule (`EV/gate1/lint-mutation-test.txt`). It also refuses to pass if it scanned too
little to mean anything.

`tools/pixel-lint.sh --list grid` reports whole-pixel spacing and stroke literals that are not
on the Theme scale (99 of 782). That is information only: see section 7.

## 3. Decisions and tradeoffs

**Snapping rounds half up.** `Theme.px()` rounds to the nearest device pixel. A value that was
exactly half way moves by half a pixel. Nothing moves by a full pixel.

**Hairline borders that were 1.2 / 1.5 / 1.6 px wide are now 1 or 2 px.** A 1.5 px rectangle
border draws as one solid row plus one half-strength row, which is the fuzzy edge this pass is
about. `Theme.strokeW()` snaps the width (at least 1 px when it is meant to show, 0 stays 0).
Sites: PhotosTile, PhotosCards, PhotosVideo, PhotosMap, ReaderFlow, ReaderPdf, MediaCrest
(1.5 to 2), ReminderFace and TaskFace (1.6 to 2; 1.2 to 1), Vitals (1.2 to 1), orrery vitals
(0.8 to 1), SmChart (1.5 to 2), two arcade cabinet bezels (scaled widths). Each is a change of
at most half a pixel.

**Curved and diagonal strokes keep their weight.** A `Shape` path or a canvas curve with
`strokeWidth: 1.5` is a line weight, not a grid edge: every pixel along a curve is partly
covered whatever the width. The first automatic pass snapped these too (1.5 to 2), which made
rings and arcs visibly heavier. That was reverted; the 30 sites carry a `vector` exemption.

**Things that never stop moving are not snapped.** Falling rain and snow, drifting mist, a bobbing
mote and the notes flying through the bar fog were first wrapped in the snap helper like everything
else. That makes a slow drift step a whole pixel at a time, which reads as a stutter. Lock-in rule 3
allows softness mid-motion, so these six sites are back to sub-pixel steps and carry a `motion`
exemption. Everything that comes to rest still rests on a whole pixel.

**Equal cells telescope.** `width / n` columns (calendar cells, forecast columns, table
columns) now use `Theme.pxCell(i, n, total, gap)`: each cell is a whole number of pixels and the
row still adds up to the total, so some cells are one pixel wider than their neighbours instead
of every cell starting on a fraction.

**Layers.** Qt already allocates a layer at the item's size times the device ratio; what goes
wrong is an item with a fractional size or position. Geometry is snapped, and every
sharp-content layer now also states `layer.textureSize: Theme.texSize(width, height)` so the
texture can never be allocated smaller than the pixels it covers. 42 sites.

**Glow and blur stay beneath content.** Audited: 24 effect items in the shell, 9 of them blur
or glow, all 9 are separate items fed by `source:` and drawn under the sharp content; none is
a `layer.effect` on content (`EV/gate1/glow-blur-siblings.txt`). The 13 `layer.effect` uses are
masks, edge dissolves and photo adjustments.

**Inter below 20 px, Inter Display from 20 px.** 40 text sites were on the wrong side and were
switched. Sizes that are computed (a zoom, a fit-to-height) use `Theme.uiFont(size)`, which
picks the family from the size at run time. This is a design-level change (letter shapes and
spacing differ slightly between the two cuts) and has its own commit.

**Icons are decoded at the size they are shown.** App icons in Alt-Tab, the window overview,
the "open with" sheet, the session-end list and the Store were decoded at 2x and scaled down by
the GPU; the bar mark and the bar's lit glyphs were drawn at 128 px / 104 px and mipmapped down
to 36 px / 26 px. They are now drawn from the vector at exactly the device pixels they cover.
The hidden glow source of the bar mark stays at 128 px so the glow is unchanged.

**One home for colour literals.** Interface literals moved to Theme tokens with the same
value. Content colours (Floor and arcade scene art, bar fog, skin tones, paper white, star
tints, screenshot ink) moved to `ContentPalette.qml`, the one content-colour file the layout
grammar asks for. The constants are strings, byte-for-byte the literal they replace, so they
behave the same in bindings and in JavaScript. Names are generated from hue and tone
(`cyanNeon1`, `violetDeep2`); they can be renamed by hand later without touching a value.

## 4. Rejected approaches

- **Snapping every stroke width** (see curved strokes above): changed the weight of rings and
  arcs. Reverted.
- **Wrapping by pattern alone.** The first automatic wrap also hit two `x:` keys inside a
  JavaScript object in the swirl emitter table and broke the file. The bench load test caught
  it; a parse check of every changed file (`EV/tools/syn.sh`) now runs before any capture.
- **Adding a render type to every element named `Label`.** Three files define their own inline
  `Label` component (one of them an `Item`); the element inherits its render type where the
  component is declared. Reverted for those 47 lines; the lint now knows a local `Label`.
- **A fontconfig drop-in in `conf.d/`.** The user's `fonts.conf` is read after `conf.d/` and
  assigns hint style and sub-pixel order itself, so a drop-in cannot change either.
- **Switching the shell's text renderer.** Measured on the target laptop, see section 9. No
  renderer beat the one already in use without a change to letter spacing, so the renderer stays.
- **Editing the owner-locked look files** (`CrystalGem.qml`, `FaceSlab.qml`). The first cut added an
  exemption comment to one and a snap to the other. Both files are byte-identical to the owner's look
  lock, so both edits were taken back. See section 6, LOCKED.
- **Single-shader glass (one shader for all five layers).** Not adopted, as instructed. See
  section 8.

## 5. Mistakes made during the pass (so they are not repeated)

- Phase 1 reported "63 text elements with no render type". 47 of those were the local `Label`
  components above and were fine. The real count was 16, plus 6 on the distance-field renderer.
- A Phase 1 search over the compositor config folder matched a few lines of the lock screen's
  own config file, and a wildcard search printed one line of a lock-screen QML file. Both are
  files this pass must never read. Nothing was edited; the lines were removed from the saved
  capture. All later searches use an explicit file list that leaves those files out.

- **A regression this pass introduced, caught late.** The type-rule change wrote
  `font.family: Theme.uiFont(font.pixelSize)` in five places. Family and size are one `font` property,
  so that binding re-triggers itself; the Notes heading logged "Binding loop detected" in the fenced
  apps run. It was missed at first because the error search was case-sensitive (`binding loop`) and Qt
  writes a capital B. Fixed in its own commit (both bindings read one named size), the lint now fails
  on it, and the error searches in the run helpers ignore case. All earlier runs were searched again
  without case: no other hit outside the hand-built golden sample page (scratch, not in the branch).
- A wildcard search over the shader folder (looking for other glows cut off by their quad) printed
  six comment lines from the lock screen's own shader files. Nothing was opened further or edited.
  Searches over shaders now name their files, as the QML searches already did.
- The "before" stage folder was re-pointed from commit 69d8ca9 to the current rollout 1af3225 three
  seconds after one queued capture run (`FX/q042-base-apps2`) had started reading it. That run loaded
  with no errors, but ten shell files changed under it, so it may be a mix of the two commits. The
  files of the apps it captured (reader, viewer, archive, emoji, welcome, pull-down, clock fly-out,
  screenshot, launcher, three Settings pages) are identical in both commits. It is used only as the
  "before" of those app crops and never for the colour gate. Rule kept since: a stage folder is only
  written while no run that reads it holds a lane.
- An early "after" run (`FX/q042-after-p1`) captured the tree as it was at 12:10, before the rebase
  onto the current rollout. It is a preview and is not used as evidence. The evidence run is
  `FX/q042-fin-p1`.

## 6. Exemptions (each is also printed by the lint)

- LOCKED (3 hits in 2 files, no in-source comment): `CrystalGem.qml` and `FaceSlab.qml` are still
  byte-identical to the owner's look lock (`~/.nyxus/look-lock`), so the guard may not add a comment
  to them. The lint pins each by its hash, prints its hits under LOCKED with the reason and does not
  fail on them. If either file is edited the hash no longer matches, the lock lapses, and its hits
  fail like any other. CrystalGem: one hidden shader texture, nothing to fix. FaceSlab: a real
  half-pixel rim, see section 7.
- `vector` (30): curved or diagonal strokes drawn by `Shape` or a canvas; the width is a weight.
- `soft` (24): textures that are soft on purpose or never shown 1:1: the fluid-simulation
  buffers of the swirl and fog (14), the living-wallpaper solver and capture (2), the bar's sky
  and spectrum data textures (3), the mirror reflection, the screenshot editor's blur and
  pixelate tools, a photo filter swatch, the bar mark's hidden glow source.
- `type` (8): screenshot annotation text (content, must match the canvas painter); the neon
  lyric line and note glyphs inside the bar fog (glow sources in motion).
- `content` (4): CSS text written into GTK's own theme files for other toolkits' apps.
- `motion` (6): the weather sky's cloud, mist, rain and snow, the cryo vitals mote, and the notes
  flying through the bar fog (continuous motion; sub-pixel steps keep it smooth).

## 7. Could not fix, or left for the owner

- **Spacing literals off the scale** (99 whole-pixel values such as 3, 5, 10, 14, 18): they are
  already whole pixels, so they are not a sharpness problem. Moving them onto the scale changes
  the design's spacing; that is the owner's decision, not a snap. Listed by
  `tools/pixel-lint.sh --list grid`.
- **1 px edge contrast.** Not applied. A trial that raised the divider, border and seam alphas changed
  no pixel on Settings or the fly-out: the edges that matter are drawn by the glass edge layer, so
  raising them is a change to the glass. Written up for the owner (`EV/proposals/OWNER-DECISIONS.md`, 4).
- **Hover states rest on a stretched size.** 24 places grow on hover with a scale transform, so their
  content is soft while the pointer rests there. Fixing it changes the hover look or size. Listed for
  the owner (`EV/gate1/resting-scale-sites.txt`, `EV/proposals/OWNER-DECISIONS.md`, 2).
- **The bar tile rim** is a lit edge about 1.5 px wide by design (two rows). Narrowing it to one row
  changes the approved tile. Listed for the owner (same file, 3).
- **`FaceSlab.qml`** (themed widget faces, not on screen while the widget style is classic): a 1 px rim
  on a half pixel, drawn as two half-strength rows. The file is under the owner's look lock. The
  two-line fix is ready as a patch (`EV/proposals/faceslab-rim.patch`).
- **Single-shader glass prototype.** Not built in this pass.
- **The Start sigil PNG** (`Sigil.qml`, used when the bar inlay is off) is a 112 px bitmap
  shown smaller. A bitmap cannot be redrawn per size; it needs the owner's vector mark.
- **Text** is still the softest thing on screen. See section 9: it needs the owner's choice.
- **Animations and every state.** Captured after the animation settled: resting, hover, pressed and
  keyboard focus for the bar, Start, notifications, Settings, a widget and the fly-out. Not captured:
  swirls active (the frozen capture mode turns them off), drags, and the states of the apps.
- **Vertically centred text inside a taller box** (52 places use `verticalAlignment: Text.AlignVCenter`,
  2 of them on the main surfaces) may sit on a half pixel with the curve renderer when the box and the
  line differ by an odd number of pixels. Suspected from reading the code, not measured. Not changed.
- **The long apps run ends at the fence's memory cap.** The shell keeps roughly 35 MB for every app
  it has opened, so a run that opens ten apps in a row sits at the fence's 2 GB cap. On this branch the
  run was ended there twice, at the Store step; on the current rollout the same run got through with
  its memory peak at the cap. A rollout-against-branch memory test on the bench machine read the same
  figure at every step (within 10 MB, the branch lower) and ended at the eleventh app on both. So this
  is not caused by the pass; it is reported to the head as an existing fault. The Store, Help,
  Hardware, the power menu and the task view were captured in separate short runs, before and after.
- **I first wrote here that the Store step failed on the rollout as well.** That was from the bench
  machine only and was wrong for the target laptop; the entry above is the checked version.
- **Photos** is not captured: the fence has no pictures folder.
- **Music mode ON** cannot be produced in the sealed fence (no session bus, so no player).
  The bar's music-mode text and fog lyrics were checked by lint and code only, not by capture.
- **The Floor lobby and arcade scenes** need an external display or arcade mode and were not
  captured. Their changes are byte-exact literal moves and whole-pixel snaps, checked by the
  lint, the parse check and a reference check (every palette name used exists).
- Photos (avatars, album art, thumbnails) are content and keep their decode sizes.

## 8. Glass

All five layers of `WidgetGlass` (floor pane, swell ramp, glass edge, mirror edge, seam outline) are
anchored to one parent rectangle with one radius, so they share one snapped rectangle and their
corners are concentric by construction; none of them sits in a layer or behind an effect.

Measured on the captures (`tools/glass_check.py`, raw output `EV/gate2/glass/glasscheck-before.txt`
and `-after.txt`, corner crops `EV/gate2/glass/CONTACT-corners-before-after.png`):

- **Edges.** On the clock and vitals widgets, Start, a notification, Settings, a Settings row and the
  fly-out the outer edge is one solid row of pixels on every side, before and after. Where the tool
  reports 2 or 3 rows (Start bottom, notification left, Settings bottom, row left and bottom) the
  extra rows are the outer glow next to the edge, which is soft on purpose.
- **Corners.** Four corners of each of those surfaces at 400 %: one continuous 1 px arc, no step, no
  second arc. Identical before and after.
- **Banding.** No bands: in the body's centre column and row the longest flat run that ends in a step
  of two levels or more is 2 to 4 px (a band would be tens of pixels). What is there is a fine grain
  of up to 5 to 7 levels from pixel to pixel: the glass's own frost, the same on every surface. It is
  an even dither, which is what the banding rule asks for, so it was left alone.
- **One real defect, fixed: the bar tiles.** The rim-light shader of the bar tiles added "a hair of
  bloom just outside" the rim. Its quad is exactly the tile, so the bloom could only show in the four
  corner pockets and was cut off along a square: a faint box around every tile and around the bar mark
  (`EV/gate2/bar/rim-box-chip.png`, `rim-box-sigil.png`, 800 %). The term is removed in its own commit;
  rim, inner glow and specular are untouched; the colour gate passes for the bar tile.

## 9. Text pipeline (measured on the target laptop)

One page of the same strings in Inter 10 to 20 px, Inter Display 15 to 30 px and the number and tech
faces, drawn by each renderer, captured under five font settings (`FX/q042-text*`,
`EV/gate2/text/text-variants-numbers.txt`, sheets `EV/gate2/text/*.png`). Mean over 20 rows:

| Renderer, font setting | Solid ink | Soft ink | Colour fringe (0 = none) |
|---|---|---|---|
| Curve, today's setting (slight hinting, sub-pixel) = **today** | 59.0 % | 24.4 % | 14 (none) |
| Distance field (`QtRendering`), today's setting | 41.5 % | 26.3 % | 77 |
| Native, today's setting | 42.0 % | 24.4 % | 83 |
| Native, grey, slight hinting | 57.0 % | 20.7 % | 14 |
| Native, grey, full hinting | 59.1 % | 19.3 % | 15 |
| Curve, full hinting | 63.6 % | 21.2 % | 15 |
| Native, grey, full hinting + auto-hinter | 70.7 % | 15.9 % | 15 |

Decisions:

- **The renderer stays the curve renderer.** With the font settings the machine has, it is the only
  one without colour fringes and it has the most solid ink. The 16 text elements with no renderer set
  and the 6 on the distance-field renderer were moved onto it; the lint keeps them there.
- **Hinting is not switched on.** Every hinted variant changes the width of text (up to 4 %), which is
  a spacing change. The auto-hinted native variant is clearly the sharpest (every stem one solid
  column) and is put to the owner with real-size captures (`EV/proposals/OWNER-DECISIONS.md`, 1).
- **A `conf.d` drop-in cannot do it**; a block inside the user's `fonts.conf`, matched on the shell's
  program name, can, and leaves every other app alone. Install and undo scripts are in `EV/install/`,
  proven in a scratch home only.

## 10. Colour gate

`docs/color-baseline.json`: 127 fixed points on 9 surfaces (body centre, near each edge, on the ramp,
in the glow, on the edge), sampled in two identical frozen runs of the current rollout
(`FX/q042-base-p1`, `-p2`; frozen = fence mode "planned", swirls off). Worst run-to-run difference
between the two baseline runs: 4.3 (a live-data point), so a point is gated only where the two
baseline runs agree.

After (`FX/q042-fin-p1`, the branch tip): **PASS. 0 body, ramp or glow points moved by 2 or more.**
125 of 127 points are bit-identical; the other two differ by 0.75 (one edge point, one bar body point
inside the bar's moving fog). Raw table: `EV/color/check-fin-p1.txt`. Tools: `tools/color_points.py` (places the points), `tools/color_gate.py` (baseline and check; exits 1 if a body, ramp or glow point moved by 2 or more).

## 11. What actually changed on screen (plainly)

Both laptops run at scale 1.0 and the shell's main surfaces were already drawn on whole pixels. On
the target laptop, at rest, these crops are **bit-identical before and after**: Start tiles, Start
footer, Settings navigation, Settings rows, the Settings pill, the fly-out header and tiles, the
notification's lower corner (`EV/gate2/pairs-rest/numbers.txt`). The other crops differ only where
the clock, the vitals or the bar fog moved between the two runs, plus the changes below.

Visible changes from this pass:

- the bar mark and the bar tiles: no square box around them, and the mark is drawn from the vector at
  its real size instead of a 128 px picture scaled down (`EV/gate2/bar/rim-box-*.png`);
- the bar's lit glyphs: drawn at their real size instead of a 104 px picture scaled down;
- app icons in Alt-Tab, the window overview, "open with", the session-end list and the Store: decoded
  at the size shown instead of twice the size;
- hairlines that were 1.2 / 1.5 / 1.6 px wide in Photos, Reader, Media, the reminder and task faces,
  the vitals and the monitor charts: now 1 or 2 px;
- the type rule: 90 text sites changed cut (19 to Inter Display, 21 to Inter, 50 pick by size at run
  time; list `EV/gate1/type-rule-face-changes.txt`). On the main surfaces the one place it shows is
  the chevron at the end of a Settings row, a 20 px text glyph: it is now the Display cut, 1 px shorter
  with a solid tip (`EV/gate2/settings/row-chevron-800.png`). It is one line in `SetRow.qml` if the
  old chevron is preferred;
- sliders with tick marks in Settings: ticks sit on whole-pixel cells, so some moved by 1 px;
- 22 text elements that were on a fuzzier renderer;
- calendar, forecast and table columns: whole-pixel cells.

So the pass is mostly a guard: 454 places that could land between pixels can no longer do so, and the
lint fails the build if one comes back. It is not, by itself, the big visible jump in sharpness that was
asked for. The lever for that is the text (section 9), and it needs the owner's choice.
