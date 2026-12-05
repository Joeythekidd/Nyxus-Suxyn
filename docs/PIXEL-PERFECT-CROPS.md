# Pixel-perfect pass (Q-042): which crops show which commit

The round-2 commits did not link their before/after crops in their messages (Gate 2, D8). History is
not rewritten, so this index does it: every round-2 and round-3 commit, and the crops that show it.

`EV/` is the pass's evidence folder (`scratch/q042-1204/`), as in the log. Every sheet is
**today | after**, cut from fence captures on the target laptop (1920x1200, scale 1).

- `EV/gate2/r3-*` are cut from the final tip's runs, against the current rollout as "today".
- `EV/gate2/r2-*` hold the same sheets under the same names from round 2's tip (7a3ac1c), against the
  rollout of that time. They are kept, not replaced.

Where a commit has no capture, the reason is written. "No capture possible" means the state cannot be
produced in the sealed fence (no music player, no pictures folder, no external display, no lighting
hardware); the log's section 19 lists those states.

## Round 2 (9f2ea2e..7a3ac1c)

| Commit | What it changed | Crops |
|---|---|---|
| `d6c4784` | hinted native text for the shell | `EV/gate2/r3-final/sbs/` (full screen, real size, every surface), `EV/gate2/r3-final/real-size/` (per surface), `EV/gate2/r3-final/glance/` (200 and 300 %: `bar-left-300.png`, `bar-clock-tray-300.png`, `widget-clock-200.png`, `widget-vitals-200.png`, `start-head-200.png`, `start-tiles-300.png`, `start-foot-300.png`, `start-all-200.png`, `toast-300.png`, `settings-nav-300.png`, `settings-rows-200.png`, `settings-display-200.png`, `settings-sound-200.png`, `flyout-quick-300.png`, `flyout-lower-200.png`) |
| `574ebbf` | bar tiles grow by whole pixels | `EV/gate2/r3-hover/bar-tile-600.png`; numbers in `EV/gate2/r3-hover/whole-pixel-table.txt` |
| `79b04cf` | Start and fly-out tiles, Start chips | `EV/gate2/r3-final/states/s2-start-tile-hover.png`, `s9-flyout-tile-hover.png` (real size) |
| `fd8dd82` | Settings slider thumb and switch knob | `EV/gate2/r3-hover/slider-600.png`, `switch-600.png` |
| `2dff381` | power menu tiles | `EV/gate2/r3-hover/power-tile-400.png`, `power-glyph-600.png` |
| `f25922a` | media grid tiles, lyric lines, photo map pins | no capture possible (no player, no pictures in the fence); lint and code only |
| `72a14b8` | app cards, process rows, colour swatches | `EV/gate2/r3-hover/appcard-600.png`, `process-row-600.png`; the swatches: no capture possible (no lighting hardware in the fence) |
| `c54b011` | floor covers and doors, Start sigil, companion | `EV/gate2/r3-hover/sigil-600.png`; the Floor and the companion: no capture possible |
| `b1516cb` | lint: nothing may rest under a scale | tool only; `EV/gate1/lint-mutation-test.txt` |
| `1c8ef25` | `Theme.glassEdgeGain` (1.0, nothing changes) | `EV/gate2/r2-edge/` (the round-2 preview sheets) |
| `a1fb361` | the bar glyph's hover size is 28 px | `EV/gate2/r3-hover/bar-tile-600.png` |
| `e767331` | small glyphs drawn again for each size | `EV/gate2/r3-icons/start-footer-800.png`, `settings-nav-600.png`, `flyout-chips-800.png`, `power-menu-800.png` |
| `69d7f1a` | the bar's tray glyphs tuned for 16 px | `EV/gate2/r3-icons/tray-800.png` |
| `f8de457` | `Theme.textRoom`; Start tile and fly-out chip labels | `EV/gate2/r3-labels/start-tile-labels-300.png`, `flyout-chip-labels-300.png` |
| `05e1fd7` | Settings under hinted text | `EV/gate2/r3-labels/set-*.png` (one per fixed row), listed in `EV/gate2/r3-labels/settings-fixes.txt` |
| `4d07d56` | Media, Help and Archive lines; the Store description | `EV/gate2/r3-labels/media-sub-line-400.png`, `help-tiles-200.png`, `archive-hint-300.png` |
| `13f6ca8` | the mini calendar's centred labels | `EV/gate2/r3-labels/calendar-mini-month-title-500.png` |
| `e9ce0b5` | the edge gain also brightens the seam | `EV/gate2/r2-edge/` (the round-2 preview sheets; this is the lavender version, replaced in round 3) |
| `d7cf709` | the allowance sized to the measured widening | the same sheets as `f8de457` and `05e1fd7` |
| `f3cbf05` | lint reads Scale transforms; the context menu's reason | tool only |
| `a45e74f` | the power tile's glyph stays ring-less at 21 px | `EV/gate2/r3-hover/power-glyph-600.png` |
| `bbfd9b2` | the power tile's label and the cover titles | `EV/gate2/r3-hover/power-tile-400.png`; the cover titles: no capture possible (the Floor) |
| `4c9c4ee` | the fly-out chip label's allowance | `EV/gate2/r3-labels/flyout-chip-labels-300.png` |
| `a6529d0` | a dot stays with the line it belongs to | `EV/icons/tip-*.png` (every small glyph at every size it is used) |
| `f0ebf39` | an allowance uses at most half of the clear space | `EV/gate2/r2-labels/captions-cut-tooltip-by-use-200.png` (a tooltip shown by use on round 2's tip; `SetRow.qml` is unchanged since); numbers in `EV/overflow-final-r3/overlap.txt` |
| `7a3ac1c` | the mini month's title stays clear of its arrows | `EV/gate2/r3-labels/calendar-mini-month-title-500.png`; the three-letter fallback, tested on a stage copy with a long month name: `EV/gate2/r2-labels/calendar-mini-month-long-name-test-500.png` (round 2's tip; `CalMiniMonth.qml` is unchanged since) |

## Round 3 (7a3ac1c..tip)

| Commit | What it changed | Crops |
|---|---|---|
| `9114a00` (head) | edge strength +2 (`glassEdgeGain` 1.67) | `EV/gate2/r3-edge/` (with `5ffc03e`) |
| `4921c9a` | Settings > Fonts never writes the shell's font block by itself | no visible change; proof `EV/install/proof-d1-fonts-save-r3.txt` |
| `38d4359` | the visualiser's bar slots on whole pixels | no capture possible (no audio in the fence); lint and code only |
| `c40150b` | lint: the resting-scale rule reads every place a scale can be written | tool only; `EV/gate1/lint-mutation-test-R3.txt` |
| `ce3b1cb` | housekeeping (a staging slip taken back out) | none |
| `5ffc03e` | the stronger edge keeps today's ice-blue hue | `EV/gate2/r3-edge/*-real.png` (real size), `*-corner-400.png`, `*-top-400.png`: today, the first +2 design (lavender), final; numbers in `EV/gate2/r3-edge/COLOUR.txt` |
| `0cd0baa` | merge of the current rollout | none |
| `be4c9db` | lint: a scale set from JavaScript needs a reason | tool only; `EV/gate1/lint-mutation-test-R3.txt` |
| `63c0e50` | lint: an animation that ends a scale step off 1 needs a reason | tool only; `EV/gate1/lint-mutation-test-R3.txt` |

## The whole pass at a glance

Real size, today beside the final tip, one sheet per surface: `EV/gate2/r3-final/real-size/`
(`bar-real.png`, `bar-left-real.png`, `bar-right-real.png`, `start-real.png`,
`start-all-apps-real.png`, `settings-real.png`, `settings-display-real.png`,
`settings-sound-real.png`, `widgets-real.png`, `flyout-real.png`, `toast-real.png`).
