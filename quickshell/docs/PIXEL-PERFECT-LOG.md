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
- **The long apps run ends at the fence's memory cap.** The shell keeps roughly 40 MB for every app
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

---

# Round 2 (owner decision 42, 2026-12-04)

The owner looked at round 1 and decided: text hinted and crisp (the proposal in section 9), hover
grows sharp, a stronger glass edge as a preview only, tray and small icons redrawn per size. The bar's
square-bloom removal and the type-rule cut changes of round 1 stay.

## 12. Text: hinted, and what it does to widths

- `Theme.textCrisp` follows `Theme.textHinted`: native renderer when the shell's own font block is in
  the user's `fonts.conf` (hintfull + autohint + grey antialiasing, matched on the shell's program
  name), the curve renderer as before when it is not. The renderer must follow the block: native text
  under the desktop-wide sub-pixel setting fringes every glyph with colour (section 9, row 3).
  fontconfig is read once when the shell starts, so install and undo both need a shell restart.
- Install and undo: `EV/install/shell-fontconfig-install.sh`, `shell-fontconfig-undo.sh`. Proven in a
  scratch home only (`EV/install/proof-preview-home-r2.txt`): install, install again (no change),
  valid XML, undo restores the original byte for byte, the live file's hash is the same before and
  after. What each program then gets (`EV/install/proof-fc-match-r2.txt`): the shell hintstyle 3,
  autohint on, no sub-pixel; every other program exactly what it has today. Settings > Fonts keeps the
  block when it is there, holds it back while Hinting is off, and never adds it by itself; the undo now
  takes the block out in place (round 3, section 22; the first version of this bullet said the page
  rewrites the block on every save, and that was the defect).
- **Hinted text is wider.** Measured on the target laptop over 2,300 Inter labels drawn by both
  renderers (same build, same screens):

  | Size | Median | 9 in 10 under | Worst |
  |---|---|---|---|
  | 9 px | +2.2 % | +7.2 % | |
  | 10 px | +4.5 % | +6.9 % | +9.8 % |
  | 11 px | +5.9 % | +8.2 % | +9.6 % |
  | 12 px | +2.9 % | +6.5 % | +9.7 % |
  | 13 px | +2.4 % | +4.5 % | +8.1 % |
  | 14 px | +1.7 % | +6.1 % | |
  | 15 px | +3.3 % | +5.4 % | |
  | 17 to 20 px | -0.5 % | | |

- `Theme.textRoom(w, cap)`: a fixed-width label slot gets 8 % more width while hinted text is on,
  never more than `cap` pixels, and exactly `w` otherwise. **The rule for `cap`: at most half of the
  clear space the slot has to its neighbour or edge today** (an 8 px gap gives 4), so text never comes
  to touch what is beside it. A label that needs more is cut with an ellipsis and has a tooltip, or
  wraps where its box is built for it. Never a smaller font. The seven places it is used: Start tile
  labels (4 px), fly-out chip labels (4 of the chip's 8 px padding), Settings captions (4 of the 8 px
  gap to the row's control), the Help tile line (4 of 8), the Media sub line (4 of 12), the Archive
  hint (8 px a side of about 40 clear), the Shortcuts search field (24 px wider, into free row space).
- **Text-sized layouts move by a pixel or two.** One that shows on the bar: the NYXUS wordmark
  measures 1 px narrower, the row of app tiles is anchored after it, so every tile sits 1 px further
  left (edge columns 203 to 242 instead of 204 to 243; same code under both renderers). This is why
  the colour gate's two bar-tile *edge* points read differently in round 2; edge points are reported,
  not gated, and every body, ramp and glow point passes.
- A side effect worth having: chips and pills sized by their text now land on whole pixels, because
  hinted advances are whole. At rest the probe finds 48 fractional non-text items under the curve
  renderer and 6 under the hinted one (3 of them the look-locked bar reflection and clock mirror).

## 13. The overflow, truncation and collision check

Method (`EV/tools/mkprobe.py`, `probe_diff.py`, `overlap_diff.py`): a measuring probe is added to a
stage copy of the shell (never to the branch). On request it walks every window's item tree and logs
every text: its box, its content size, its natural width, line count, whether it is truncated,
whether its ink runs past its own box or a clipping ancestor, and whether its ink lies over a
neighbouring item (a sibling of the text or of its two nearest ancestors that neither contains the
ink nor sits inside it). The same action list is run under both renderers and the two logs are
compared label by label. This sees text below the fold and inside windows that are not on screen.
Settings also runs its own page audit (`qmlsettings audit`) on every page.

The collision check was added late, after a defect of my own showed that "not truncated" is not
enough (section 20). It has a positive control: run on the commit that had the defect it reports
exactly the two captions that ran into their control, and the calendar title
(`EV/gate1/overlap-check-positive-control.txt`).

Covered: 13 shell surfaces (desktop with bar and widgets, Start home and all apps, notifications,
fly-out, pull-down, clock fly-out, launcher, power menu, task view, emoji, screenshot, welcome),
56 Settings pages (each at the top, after 9 and 18 wheel notches, and at the end), 15 apps
(Archive, Calculator, Calendar, Clock, Condition, Files, Hardware, Help, Media, Notes, Reader,
Store, System Monitor, Viewer, Weather). Not covered: the Security page (opening it runs the fence
out of its 2 GB memory cap; the same happens on the current rollout, `FX/q042-chk-sec-roll`), Photos
(the fence has no pictures folder), and the lock screen and greeter (never touched by this pass).

Results: section 19.

## 14. Hover grows sharp

Rule: no item rests under a scale. The old expression moves to `property real hv` with the old
Behavior, and the real size is `Theme.grow(base, hv)` (whole device pixels). Where the item sits in a
layout it keeps its layout size and its visual children move into an inner `<id>Face` item, so
neighbours do not move and the hit area is unchanged. Icons take the hover size as their decode size
and text takes a whole-pixel font size, so both are drawn again, never stretched.

The 24 sites of `EV/gate1/resting-scale-sites.txt`:

| | Sites |
|---|---|
| Real size now (16) | AppCard, BarInlay (tile 40 to 43, glyph 26 to 28), Companion, FloorCover, FloorHub, GlassTile, MediaGrid, MediaNow (font size), PhotosMap pin, PowerMenu tile, SetSlider thumb (16 to 18), SetSwitch knob (16 to 14 pressed), Sigil, HwProcesses row, HwRgb swatch, StCrystalChip |
| Open/close move only, exactly 1 when shown (4) | AltTab, Welcome, Station plate, the slideshow's slow zoom (content) |
| 3D model scales, not interface (2) | FloorArcade, FloorCeiling |
| Look-locked, not edited (2) | GlowingCard (pressed 0.985), FrostedGlassCard (hover 1.022) |

Also found by reading for `transform: Scale`, which the first list missed: the context menu's
open/close scale (motion only, now says so), and `Bar.qml`'s two `slot.mag` lines: the bar's mirror
image of a hovered tile is drawn under a 1.08 scale (68.04 px). Those are golden lines of a
look-locked file, so they are listed for the owner and not changed. It is a soft mirror, not an edge.

The lint's resting-scale rule now reads `scale:`, `xScale:` and `yScale:`; a scale that can rest on a
value other than 1 fails the build unless it carries a written reason
(`EV/gate1/lint-mutation-test.txt`). Round 3 found that this rule only read a scale at the start of a
line, and that four more places rest under a scale; both are in section 22.

Corrections (round 3). `Bar.qml` has four `slot.mag` lines in two blocks, not two. One block is the
mirror image described above. The other scales the dock stone itself, which is only drawn when the
bar inlay is switched off (the inlay is on by default, and then that block scales nothing visible).
And the factor is not 1.08: `slot.mag` is `Theme.magHover`, 1.26, on a 54 px item, which is the
68.04 px the probe measured (1.08 is the old factor of the inlay tile, which now grows by real size).

## 15. Glass edge: +2 strength, in today's ice-blue hue

Owner decisions 44 and 47: the edge is two steps stronger (`Theme.glassEdgeGain` 1.67; 1.0 is the edge
as it was), and it keeps today's ice-blue hue.

`Theme.seamC(alpha)` multiplies the seam's alpha by the gain and makes the seam lighter in its own hue:
same hue, same saturation, higher lightness. It never mixes toward another colour.
`Theme.edgeG(edging)` raises the glass edge layer's lip and sheen (capped at 1.5). Used at the nine
seam sites and on the bar tiles. Body, ramp and glow are not touched. At 1.0 both functions return
exactly what the callers used to write.

History, so it is not repeated. Round 2 built the gain as a preview at 1.0. Its first version raised
alpha only and was barely visible, because the lifted panes' seam is already at 0.85 alpha. Its second
version also moved the seam's colour along the look's ladder toward the pale tone (up to 60 %), which
is what made +2 read, and also what turned it lavender: the edge's hue moved by 37 degrees. The owner
chose +2 from those previews and then asked for the same strength in today's hue. The lightness step
is sized so that 1.67 is as bright as the lavender preview was.

Measured on 28 seam points of the widgets, Start, a notification, Settings and the fly-out, against
today's pixel at the same place (`EV/gate2/r3-edge/COLOUR.txt`, section 24 for the final numbers):
the hue moves by 0.2 degrees at the median and by under 2 at the most, the brightness rises by about
57 of 255 (the lavender version: about 56). Real-size side by sides and 400 % crops, today | the lavender +2 | final:
`EV/gate2/r3-edge/`. The round-2 preview sheets (today, +1, +2 lavender) stay in `EV/gate2/r2-edge/`.

## 16. Icons fitted to the pixel grid per size

`SetIcons.js` `fit(px, units, strokeWidth)`: each vertical and horizontal stem is moved onto the
pixel grid from the centre outward (a pixel centre for a stroke that rounds to an odd width, a pixel
boundary for an even one), clear gaps between stems are kept at 1 px or more, curves are re-fitted
between the snapped stems. Stroke weight is unchanged (1.40 px at 16, 1.75 at 20, 2.10 at 24). At
16 px the drawing is centred on 7.5 so a centre stem owns one pixel column. All 61 drawn glyphs fit;
none fell back to the soft drawing. The small drawn art (status marks) is fitted the same way, like
a font hinter: stems first, everything else warped between them.

**A dot stays with the line it belongs to.** A first fit rounded dots on their own, so a dot that
sits on a stem could land half a pixel beside it: the padlock's keyhole bent, the Wi-Fi dot sat off
the fan's centre, the accessibility figure's head and the rocket's window were off-centre. Now a dot
on a stem takes the stem's snapped position, a dot on the centre stays on the centre, and only a
free dot is rounded by itself. Checked by `EV/tools/symcheck.py`: of the glyphs that are symmetric
as drawn (32 hand-drawn, 227 generated), 0 lose their symmetry at 16, 20 or 24 px (12 did before
this rule). `EV/icons/dot-rule-before-after-*.png`, `EV/icons/symmetry-check.txt`.

Hand-tuned: the four tray glyphs in `Vitals.qml` (sun, Wi-Fi fan, Bluetooth, speaker).
Not fitted: the bar tile's 26/28 px etched glyph, discs above 20 px (the 20 px discs of the Settings
side list are not changed by the fit either), app icons (bitmaps, decoded at the size shown since
round 1), the battery glyph (already on the grid).

Tradeoff to know: at 20 px a 1.75 px stroke becomes a clean 2 px line at about 90 % strength. Same
ink, sharper, reads slightly bolder (clearest on the Start footer's padlock,
`EV/gate2/r2-icons/start-footer-800.png`).

## 17. Vertically centred text

Round 1 left 52 `Text.AlignVCenter` sites as "suspected, not measured". The probe now measures every
vertically centred text that exists on the checked surfaces with hinted text on: 1,063 distinct
texts (`EV/overflow-final/vcentre-count.txt`). One landed on a half pixel: the weekday letters and
day numbers of the mini month (16 px box, 13 px text). Fixed with a 1 px top padding when the
leftover height is odd (`CalMiniMonth.qml`). On the final tip: 0 on a half pixel.

Sites the fence cannot bring up, so not measured (code read only): the on-screen display card, the
context menu, the music-mode bar and fog text, the themed widget faces (`faces/instrument`, not on
screen while the widget style is classic), the PDF reader with a document open, the calendar's week
grid.

## 18. Existing faults met on the way (not from this branch, not fixed here)

- Settings > Layer Lab: 10 x `Swirl.qml: TypeError: Cannot read property 'out' of null` when the
  page opens. Same 10 lines on the current rollout (`FX/q042-chk-sec-roll`) and under both renderers.
- Settings > Security: opening the page runs the fenced shell past the 2 GB cap (out-of-memory kill),
  on the rollout as well. This page could not be checked.
- The shell holds about 40 MB more for each app window opened (S04-05). App runs are split in four.
- The power menu's tiles show a square tint outside their rounded top corners, today and after.
  It is part of the glass layers, so it was left alone and is listed for the owner.
- The calendar's mini month title never had room for "September  2026" in the 154 px side column
  (it ran over the arrows). Fixed here because hinted text made December do the same (section 19).

## 19. Results on the round-2 tip (7a3ac1c)

Kept as the record of round 2. The results on the final tip are in section 24.

All from runs of the exact final code tip (7a3ac1c; later commits are documents only), in the
Alienware sealed fence, 1920x1200. Raw list of runs with shot and error counts:
`EV/gate1/final-runs-R2.txt`.

**Labels (269,132 text measurements, 4,471 distinct labels, 253 screens and scroll stops compared
under both renderers):**

- Text running into a neighbour that did not before: **0**. (The check prints one line, the
  calendar title: with one space before the year it lies 3 px inside the arrow button's 22 px box,
  2 px clear of the arrow itself; today it lies 2.5 px inside the same box.)
- Text spilling out of its own box or cut by a clipping ancestor that was not before: **0**.
- Vertically centred text on a half pixel: **0**.
- Settings' own page audit: 56 pages asked, 56 answers, no fault on any (`EV/gate1/settings-audit-R2.txt`).
- Labels cut short that were whole before: **6, each with its full text in a tooltip.**
  Five are Settings captions, which are one line by the approved design and sit 8 px from the row's
  control; the hinted text is 6 to 30 px wider than the line. The sixth is a Store description.

  | Where | Label | Needs | Has |
  |---|---|---|---|
  | Settings > About, "Welcome and tour" | "Run the first-run welcome again, or take the guided tour of the desktop" | 392 px | 382 |
  | Settings > Accessibility, "Colour filter" | "Off · the screen colours are not changed" | 226 | 220 |
  | Settings > Hardware, footnote row | "Everything above is read from this computer, …" | 530 | 500 |
  | Settings > Sound, briefing row | "A short spoken briefing the first time you are a…" | 579 | 556 |
  | Settings > Startup, a command line (its length depends on the entry) | "sh -c 'command -v nyxus-clipboard …" | 459 | 441 |
  | Store, one app's description (comes from the catalogue) | "Messaging with big groups, channels and large fi…" | 296 | 293 |

  Tooltips proven by use on two of them: `EV/gate2/r2-labels/captions-cut-tooltip-by-use-200.png`.
- Labels that wrap differently: **1.** Help, the tile "The first ten minutes: the bar, Start,
  windows a…": needs 333 px, the line has 328, so its last word moves to a second line. The tile's
  text box holds four lines; nothing is cut.
- 43 labels are cut the same way under both renderers (long names and paths; unchanged).

**Labels that were cut or wrapped by hinted text and are fixed** (before/after crops in
`EV/gate2/r2-labels/`):

| Where | What happened with hinted text | Fix |
|---|---|---|
| Start, app tile labels ("Web Browser") | wrapped to two lines | 4 px allowance, centred |
| Fly-out chips ("Night Light") | wrapped to two lines | 4 px allowance; "Keep Awake" keeps its two lines as today |
| Settings > Shortcuts, search field hint | cut | field 24 px wider |
| Settings > Fonts and Idle, slider readouts ("11 pt", "10 min") | cut | readout slot as wide as its widest real value |
| Settings > Sound, "2 to 3 an hour" caption | cut | 4 px allowance |
| Media, "Add a music folder to begin" | cut | 4 px allowance |
| Archive, the two-line hint | wrapped to three lines | 8 px a side |
| Store, a cut description | no way to read it | tooltip |
| Calendar, mini month weekday letters and day numbers | started on a half pixel | 1 px top padding when the leftover height is odd |
| Calendar, mini month title | its last digit met the arrow | one space before the year when two do not fit; the month's first three letters when that does not fit either (tested with a long name: `calendar-mini-month-long-name-test-500.png`) |

**Hover (`EV/gate2/r2-hover/whole-pixel-table.txt`, 15 states: 5 resting, 10 hover, pressed or dragged):** 0 painting items under a scale in
any state. Items on a fractional size that are not so at rest: the soft glow pools under a hovered
bar tile and under the sigil (blurred light, no edge), and the bar's mirror image of the hovered tile
(68.04 px, look-locked, section 14). Everything else that grows lands on whole pixels after the
animation ends.

**Colour (`EV/gate2/r2-edge/COLOUR.txt`):** PASS. Against the baseline of the current rollout, on
the 95 body, ramp and glow points: the branch as built reads at most dE00 0.815; the +1 edge step
0.815; the +2 edge step 1.846 (the glow just under a Settings row; the limit is 2). The 32 edge
points, which are reported and not gated, move by a median of 0.00, 9.18 and 23.36. So only the edge
moves in the previews. (These are the round-2 numbers, when the branch shipped the edge at 1.0. The
branch now ships +2 in the ice-blue hue; the numbers for that are in section 24.)

**Errors:** 0 QML error lines (case-insensitive) in every final run except the 10 Layer Lab lines of
section 18 in the Settings chunk that opens that page, the same 10 under both renderers and on the
rollout. Bench machine cold load: 11 captures, 0 errors (`FX/q042-msi-r2final`).

**States shown on the final tip** (`EV/gate2/r2-final/states/`, `swirls/`): resting, hover and
pressed for the bar tiles; tray hover; Start tile hover and keyboard focus; notification hover;
Settings row hover, pressed and keyboard focus; widget hover; fly-out tile hover; power tile hover
and pressed; switch pressed; slider dragged; app card hover and pressed; process row hover. With the
real settings (swirls on): the same list of screens, today against round 2.

**Could not be shown in the fence** (checked by the lint and by reading the code only): music mode
(no sound server or player in the fence), the Security page (memory cap), and these hover sites:
GlassTile (nothing uses it), the legacy Start chip, the media grid tiles (empty library), the lyric
lines (nothing playing), photo map pins (no photos), the Floor covers and doors, the companion, the
RGB swatch (no such hardware).

## 20. Mistakes made in round 2 (so they are not repeated)

- **My first caption allowance ran text into the control beside it.** I gave Settings captions up
  to 16 px, reading the row's layout as "24 px of gap". The gap is 8 px; the other 16 are the
  control group's own right margin. Two captions ended against their button. The truncation check
  passed it, because nothing was truncated. I found it in my own before/after crops, not in a
  number. Fixes: one rule for every allowance (half the clear space, section 12), and a new check
  that looks for exactly this (section 13) with a positive control. The first set of "final" runs
  was thrown away and every final run was made again on the corrected tip.
- A first helper centred the bar glyph inside a rounded box and produced 29 px (0.92 px over
  today's 28.08): replaced by `Theme.grow(26, hv)` = 28.
- The power tile's 20 px glyph, drawn again at 21 px, crossed into the disc tier and came back
  with a ring and without the hover colour: `SetGlyph.bare` keeps it the glyph alone.
- One commit message (bbfd9b2) says the power label goes 13 to 14 px. The label is 12 px and stays
  12 (12.48 under today's scale). The code is right; the message cannot be changed without
  rewriting history.
- The first fly-out chip allowance (6 px) put "Keep Awake" on one line, where today it has two.
  Changed so both two-word labels wrap as they do today.
- The first icon fit bent the padlock's keyhole and moved four dots off their line (section 16).
- The install proof's "what the shell would get" lines printed blank at first: the check set a font
  config file with no font folders. Replaced by `proof-fc-match-r2.txt`.
- The colour gate once read FAIL on one Start point. The greeting line there changes wording with
  the clock ("Good afternoon, …" / "Afternoon, …"), and a letter landed on the sample point. A run
  at another minute passes. Not a colour change; the gate's Start sample should move off the text.
- I edited my own run helper while four runs were using it; their summary lines broke (the runs
  themselves finished and were read from their logs). Helpers are now only changed between runs.

## 21. For the owner (round 2), and what he decided

Written up with pictures in `EV/proposals/OWNER-DECISIONS-R2.md`. Status after decisions 44 and 47:

1. Glass edge strength: **decided.** +2 steps (decision 44), in today's ice-blue hue (decision 47).
   Built: section 15.
2. The six captions that are now cut (tooltip) and the Help line that wraps: keep, or shorten the
   wording, or let captions use two lines. Still open.
3. Look-locked scale sites: GlowingCard pressed, FrostedGlassCard hover, the bar's mirror of a
   hovered tile. Still open; the full list is now in section 22.
4. 20 px icons read slightly bolder (a clean 2 px line in place of a soft 1.75). Still open.
5. The dock row sits 1 px left with hinted text. Still open.
6. The power tiles' square corner tint (existing). Still open.
7. The mini month's short month name: **decided** (decision 47): a short month name only when the
   full one does not fit, with or without hinted text. That is what the branch does: section 23.

---

# Round 3 (Gate 2 findings and owner decision 47, 2026-12-04)

Gate 2 failed round 2 on two blocking defects and listed six smaller ones (D1 to D8). The owner
answered the open questions in decision 47. This part is what changed because of both.

## 22. What Gate 2 found, and the fix for each

**D1. Settings > Fonts wrote the shell's font block on every save.** So the undo did not stick, a
first save switched hinted text on without the installer, and switching Hinting off left the shell
hinted. That was my own change in round 2.

- The rule now: **the block's presence in `fonts.conf` is the choice.** The installer is the only
  thing that puts it there. The Fonts page keeps it when it finds it, writes one comment line in its
  place while Hinting is off (so the choice is remembered and comes back with Hinting on), and never
  adds it by itself. The undo takes the block and that comment line out in place and keeps a dated
  copy of the file; it no longer depends on the install's backup.
- No new setting and no new row: a row would change the Fonts page's layout, and the question
  "hinted shell text or not" is answered by running the installer or the undo.
- With no block, the page writes byte for byte what today's page writes.
- Proof, in a scratch home with the page's exact save script and a stand-in for the desktop settings
  tool (`EV/install/proof-d1-fonts-save-r3.txt`): install, save (stays), Hinting off (held back),
  Hinting on (returns), **undo, three saves, the block stays gone** and the file is identical to the
  file straight after the undo. Install then undo returns the file byte for byte, from a file the page
  wrote and from a copy of this laptop's own file. The live file was only read; its hash is the same
  before and after.
- Not shown in the fence: a save from the real page. The fence gives the shell its font folder
  read-only, so a save there cannot write. The proof runs the page's script as text taken from
  `SetPageFonts.qml`, with the same arguments the page passes.

**D2. The lint's resting-scale rule had a hole.** It read `scale:`, `xScale:` and `yScale:` only at
the start of a line with the value on it. Three forms passed that should fail: a one-line
`transform: Scale { xScale: … }`, a `Scale { id: s; xScale: …; }` inside a transform list, and a scale
read through a property (`property real grown: hot ? 1.05 : 1` and later `scale: grown`).

- The rule now reads the three keys wherever a binding can stand (line start, after `{` or `;`),
  follows one step through a property of the same file, also when that property's value starts on the
  next line, counts Theme's numbers (`Theme.magHover`), and reads a PathView attached value against
  its PathAttribute values.
- The geometry rule takes the same one step (`property real w: 10.5` and later `width: w`). The
  verifier noted that form as passing too.
- A scale **set from JavaScript** (`item.scale = 1.05` in a handler) is a separate check: no binding
  shows where it can rest, so it always needs a written reason. One place in the tree does it:
  `FogMusic.qml` (2 lines) sizes the in-fog lyric line and notes. That item is never drawn directly;
  it is the mask the fog shader reads, and it says so now.
- An **animation that ends a scale step on a number other than 1** (`NumberAnimation on scale
  { to: 1.05 }`, `property: "scale"; to: 1.1`, a ScaleAnimator) is the third check. One place has such
  a step: `GlyphTrack.qml`'s arrival overshoots to 1.14 and the next step of the same sequence ends at
  exactly 1.0; it says so now.
- Mutation test, 37 cases, 0 wrong (`EV/gate1/lint-mutation-test-R3.txt`): the verifier's three exact
  forms and eighteen more fail; a mirror, `scale: 1`, the real-size way, a JS object key, a 3D scale,
  a local variable called scale, a comparison, a string, an arrival that ends at 1, a Behavior, a
  written reason and a property that only sounds like a scale pass.
- What it still cannot see: a scale that comes through a property of another file, or through more
  than one step of properties. A static check of one file at a time cannot follow those.

**D3. Sites the round-2 list missed.** The wider rule found them; each now carries a written
exemption that the lint prints, and `EV/gate1/resting-scale-sites.txt` lists them.

| Site | What it is | Done |
|---|---|---|
| `FloorPageMusic.qml` cover flow | the side covers rest at 0.58 of the centre cover, with their border and initial | exempted with the reason, listed for the owner |
| `ArcadeWheel.qml` wheel | the side cabinets rest at 0.66 and 0.48 | the same |
| `PhotosMap.qml`, `PhotosInfo.qml` | the map's own zoom | exempted as content, like a picture viewer's zoom |
| `Bar.qml` dock stone and its mirror (4 lines) | `Theme.magHover` 1.26 on hover, 1.10 on the neighbours | golden lines of a look-locked file: a `locked` exemption on a new comment line above each, no golden line changed; listed for the owner |
| `MediaViz.qml` bars | not a scale: each bar's slot was width / count, used as x and width | fixed: slots start and end on whole pixels |
| `FogMusic.qml` (2 lines) | the in-fog lyric line and notes, sized from JavaScript; a mask the fog shader reads, never drawn directly | exempted with the reason |
| `GlyphTrack.qml` arrival | overshoots to 1.14 inside one sequence that ends at exactly 1.0 | motion, says so |

The two wheels were exempted, not rebuilt, and that is a choice to say plainly: the Floor and arcade
mode cannot be captured in the fence (they need an external display or arcade mode), the side
covers are by design the same picture shown smaller, and a rebuild to real sizes would change how
the wheel moves without anyone being able to look at it. It is on the owner list (section 26).

**D4. The lint's look-lock pin for FrostedGlassCard.** The lint called its pins "the owner's locked
copy", but FrostedGlassCard's pin was the rollout's copy, which is one line off the owner's locked
copy (`border.width` 1.5 to 2, changed on the rollout before this pass). Chosen: **re-pin with a
note**, not an edit. The file is under the look lock and decision 47 opened only BarSeam, BarSpectrum
and four Bar.qml lines, so its 1.022 hover is not rebuilt here. The lint now says which copy each pin
is and why, and the section references are right. Nothing creates this card today.

**D5. Look-locked files this branch edits.** Listed line by line in `EV/gate1/look-lock-R3.txt`,
against the current rollout and the owner's locked copy:

- `BarSeam.qml` (strict): 13 lines altered, 3 added. 10 are colour literals moved to named constants
  with the same value, 1 is a lint comment on an existing line, 1 is a whole-pixel snap of a margin,
  1 is the bar floor colour moved to a token, 3 are new `layer.textureSize` lines.
- `BarSpectrum.qml` (strict): 3 lines altered. 2 lint comments on existing lines, and the fog note's
  font family written through the type rule (same face at that size).
- `Bar.qml` (append): 4 golden lines altered (the bar floor colour moved to tokens; three whole-pixel
  snaps), and 4 comment lines added in round 3.
- `Theme.qml` (append): lines added, and one line of the rollout altered that is not a golden line
  (`textCrisp`, which now follows the font block).
- `Prefs.qml`, `shell.qml` (append): lines added only.

All from round 1 except the four comment lines. Decision 47 allows them and the head re-locks at
landing. The owner's guard already reports the same files as drifted on today's rollout.

**D6.** The mini month: section 23. **D7.** Stale text: the Theme comment and sections 12, 14, 15, 19
and 21 of this log are corrected in place, each saying what it said before. **D8.** Crops for the
round-2 commits: `docs/PIXEL-PERFECT-CROPS.md` maps every round-2 and round-3 commit to its crops.

## 23. Owner decisions logged in round 3

- **Decision 44: glass edge +2 steps.** Set by the head (`glassEdgeGain` 1.67).
- **Decision 47, 1: the edge keeps today's ice-blue hue.** Only brightness rises. Section 15.
- **Decision 47, 2: the look lock.** The value-neutral snap edits in `BarSeam.qml`, `BarSpectrum.qml`
  and the four golden lines of `Bar.qml` are allowed; the head re-locks at landing. Section 22, D5.
- **Decision 47, 3: the mini month's title.** A short month name only when the full one does not
  fit, with or without hinted text. That is what `CalMiniMonth.qml` does since round 2: the title
  shows the full name with the usual spacing if it fits beside the arrows, the full name with one
  space if that fits, and the first three letters of the month otherwise. It was applied in round 2
  before the owner was asked, which Gate 2 rightly flagged (D6); it stands because he has now said
  yes. Crops: `EV/gate2/r3-labels/calendar-mini-month-title-500.png` (December, the final tip) and
  `EV/gate2/r2-labels/calendar-mini-month-long-name-test-500.png` (the three-letter fallback, tested in
  round 2 on a stage copy with a long month name; the file is unchanged since).

## 24. Results on the final tip

Every run below is on the code as merged with the current rollout (`0cd0baa`; the rollout had moved
17 commits, section 25). "Today" is the current rollout, staged from git. The commits after `0cd0baa`
change the lint, these documents and three comment lines in two QML files; a run of a git archive of
the final tip is compared with the staged tip in `EV/gate1/tip-check-R3.txt` (0 pixels differ on the
still surfaces; the live ones differ as two runs of the same tree do).

**Runs (`EV/gate1/final-runs-R3.txt`):** 18 overflow runs (9 chunks, hinted text and curve text),
12 state, wallpaper and colour runs, the bench machine's cold load (11 captures, 0 errors). Every
capture asked for was taken, every probe dump completed, no run was ended by the memory cap.

**Overflow, truncation, collision (`EV/overflow-final-r3/`):** the same result as round 2, line for
line: 6 labels cut with an ellipsis and a tooltip, 1 Help line that wraps, 0 labels starting on a half
pixel, 0 overlaps that grew, and the one box overlap of section 19 (the mini month's title lies 3 px
inside the arrow button's box, clear of the arrow). Settings' own audit: 56 pages asked, 56 replies,
56 with no fault (`EV/gate1/settings-audit-R3.txt`).

**Hover (`EV/gate2/r3-hover/whole-pixel-table.txt`):** 0 painting items under a scale other than 1
in all 15 states. The fractional sizes that remain are the ones named before: the blurred light
pools under a hovered bar tile and the sigil, and the bar's mirror image of the hovered tile.

**Colour (`EV/gate2/r3-edge/COLOUR.txt`):** PASS on all three: the final tip with hinted text, the
final tip without the font block, and today's rollout (which reads at most dE00 0.315 against the
baseline, so the baseline still stands for today). On the 95 body, ramp and glow points the final
tip reads at most 1.846 (the glow just under a Settings row; limit 2), then 0.815.

**The edge (same file).** On 28 seam points, against today's pixel at the same place:

| | Hue shift, median (range) | Brightness rise, median, of 255 |
|---|---|---|
| Today's rollout | 0.0 deg (0.0 to +0.3) | 0.0 |
| The first +2 design (lavender, not built) | +36.9 deg (+19.1 to +38.4) | +55.9 |
| Final: +2 in the ice-blue hue | -0.2 deg (-1.9 to +0.6) | +56.7 |

A widget's top edge: today (38, 89, 135), lavender (133, 128, 198), final (86, 143, 193).

**Errors:** 0 QML error lines (case-insensitive) in every final run except the 10 Layer Lab lines of
section 18 in the Settings chunk that opens that page, the same 10 under both renderers. The same
10 on today's rollout (`FX/q042-m-chk-sec-today`).

**Lint and checks:** check-all PASS, PIXEL-LINT PASS, 0 exemptions without a reason; mutation test
37 cases, 0 wrong.

**Real size, today beside final, one sheet per surface:** `EV/gate2/r3-final/real-size/`. Full
screens: `EV/gate2/r3-final/sbs/`. States: `EV/gate2/r3-final/states/`. With the real settings
(swirls on): `EV/gate2/r3-final/swirls/`.

**Could not be shown in the fence,** as in round 2 (section 19): music mode, the Security page, the
hover sites that need a player, pictures, lighting hardware or an external display. New in round 3:
a save from the real Fonts page (the fence's font folder is read-only; section 22, D1), the
visualiser's bars (no audio), the Floor's cover flow and the arcade wheel.

## 25. Mistakes made in round 3 (so they are not repeated)

- **The round-2 Fonts change was tested for "the block is written", not for "the block is not written
  when it should not be".** An install proof that never runs the undo and then the next ordinary action
  proves half. The proof now ends with: undo, then the user's next three saves.
- **The first resting-scale list came from one grep** (`scale:` at the start of a line with a literal
  on it), and the lint rule was written from the same pattern, so the list and its guard had the same
  blind spot. A guard is tested with forms the list did not use: other positions on the line, a
  property in between, an attached value, JavaScript, an animation.
- **I wrote the mirror's factor as 1.08** from the tile beside it. It is 1.26 (section 14). A number in
  the log is read from the code or the probe, not carried over from the neighbouring site.
- **The lint's comment said "the owner's locked copy"** for a pin that was the rollout's copy. A hash
  is compared with the thing it is said to be before the sentence is written.
- **A staging slip** put the edge-hue lines into the Fonts commit. It was taken back out in a
  follow-up commit (`ce3b1cb`) and committed on its own, with no history rewritten. Stage by file or by
  patch, then read `git diff --cached --stat` before the commit.
- **The rollout moved 17 commits** while round 3 was being built, and the first queue of final runs
  was started before checking. The branch was merged with the rollout and the runs were started
  again. The check for "is the rollout still an ancestor" comes before staging the final runs, not at
  Gate 1.
- **Two queued runs could not be withdrawn** by ending their waiting process; both went on to take a
  lane and ran on a tip that was no longer final (they are not evidence: `q042-k-*`). A queued run is
  withdrawn through the wrapper's own skip list, before the wrapper starts.
- **I first wrote that no scale is set from JavaScript** and then searched: one place does
  (`FogMusic.qml`). The sentence was corrected before it was committed, and the lint got the check.

## 26. For the owner (after round 3)

With pictures in `EV/proposals/OWNER-DECISIONS-R3.md`. Nothing was changed for any of these.

1. Six captions are cut with an ellipsis and show in full on hover, and one Help line wraps: keep,
   shorten the wording, or let captions use two lines.
2. Things that still rest under a stretch, and why they were left:
   GlowingCard pressed and FrostedGlassCard hover (look-locked; nothing creates these cards today);
   the bar's dock stone and its mirror image on hover (golden lines of the look-locked bar; with the
   inlay on, only the soft mirror image); the Floor's album cover flow and the arcade wheel (the side
   items are the same picture shown smaller by design, and neither scene can be captured in the
   fence, so they were not rebuilt unseen).
3. 20 px icons read slightly bolder (a clean 2 px line in place of a soft 1.75).
4. The dock row sits 1 px left with hinted text.
5. The power tiles' square corner tint (there today as well).
6. For information: with the +2 edge, the colour gate's closest point is the glow just under a
   Settings row, 1.846 against a limit of 2.

**Refresh (Q-042r, 2026-12-05).** `docs/color-baseline.json` was re-sampled on the rollout after the pixel pass landed (4b33c44): two identical frozen runs, worst run-to-run noise 2.35 (a live-data point; gated only where the two runs agree), gate PASS on a third run. Edge points moved about +50 per channel (the approved +2 edge strength) with the hue unchanged (207-211 degrees before and after).
