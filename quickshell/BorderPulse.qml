// Nyxus Suxyn — BorderPulse. Hyprland's own border, a slow glacier glow.
//
// Owner 11:29: forget music. Keep the glow around the borders. Slow fade
// lighter glacier → darker glacier. This is NOT a surface. It rewrites
// `general:col.active_border` and `decoration:shadow` through hyprctl.
//
// ── the three workload moods ─────────────────────────────────────────────
// calm  (< 35% CPU): ice — the same gradient nyxus-cometfire.conf
//                    declares, so an idle machine looks exactly like the
//                    static config and a dead shell changes nothing.
// busy  (35–75%):    the rose leaning violet — the sweep's cool middle.
// heavy (> 75%):     ember — plum pushed to coral/gold, the palette's only
//                    hot corner, which is what "working hard" should read as.
// Bands are entered with hysteresis (±5) so a load hovering at a boundary
// does not strobe the border between two moods.
//
// ── the glow ─────────────────────────────────────────────────────────────
// Owner 11:29: forget the music wiring. Keep the glow around the borders.
// Slow fade lighter glacier → darker glacier. No Beat, no angle steps, no
// 26 s borderangle orbit (`animation borderangle,0`). Rim stays 3 px.
// Light end is glacier[0]/[5] (calmStops, the cometfire contract). Dark
// end on the rim is glacier[4] `#4f7fa6` (4.41:1, legal state). Halo may
// use glacier[3] `#274b7a` (glow, not a 3:1 rim). Throttled ≥ updateMs.
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick

Item {
    id: root

    // ── palette: three moods, stops as plain hex (no alpha suffix) ──────
    // calm MUST stay byte-identical to the winning config declaration's
    // col.active_border stops. The winner is nyxus-cometfire.conf, NOT
    // nyxus-hyprland-general.conf as this comment used to say: hyprland.conf
    // sources general first and cometfire afterwards, so cometfire lands.
    // These stops are written WITHOUT a leading `#`, which is why a repo
    // scan for hardcoded `"#rrggbb"` came back clean over the whole shell
    // and still missed this file.
    //
    // ⚠ THIS FILE IS THE LAST WORD ON SCREEN. `Component.onCompleted` calls
    // write() on every shell start, and `hyprctl keyword` overrides the config.
    // So whatever is here beats all six config copies. Editing only the .conf
    // files changes nothing you can see while the shell is running — that trap
    // is exactly how the defect below survived.
    //
    // ── WIP-777 · 2026-08-17 — THE FLOOR, AND A DRIFT THIS EXPOSED ─────────
    // The byte-identity rule above was BROKEN and had been since WIP-531
    // (2026-08-12). That task took the three near-whites out of the window rim
    // on the owner's own complaint ("that pink i dont want") — it changed the
    // six config copies and MISSED this file, which kept the pre-WIP-531
    // eight-stop palette: 2e0819 ffb3d9 5c0f38 d765a2 3d0a22 ff8fc7 891955
    // ae206c. Because this file wins, the pink the owner asked to remove was
    // still on screen for five days with every gate green. Nothing gated it.
    // Gate 21 in scripts/audit.sh now derives the winning config's stops and
    // asserts calmStops equals them, so the contract is checked, not promised.
    //
    // THE CONTRAST DEFECT, measured on theme/accent.json's ground token
    // (_tokens.edges.ground = void #020506). All three moods had the identical
    // shape — FOUR of eight stops under the 3:1 state floor, because the
    // design alternates dark/bright and every dark rung in this palette fails:
    //   calm  1.13 12.37 1.54 6.11 1.23 9.74 2.27 3.14   (4 FAIL)
    //   busy  1.10 10.11 1.42 4.85 1.15 8.22 1.74 3.24   (4 FAIL)
    //   heavy 1.16 14.29 1.75 8.32 1.28 10.08 2.78 5.29  (4 FAIL)
    // A focused-window ring is STATE (_tokens.edges.state: solid, hue-coded,
    // 3:1). The floor is enforced PER STOP, not on the average, because
    // `borderangle` rotates the sweep — a single edge shows only one band at a
    // time, so a dark stop means a genuinely invisible edge some of the time.
    //
    // ⚠ LADDER GAP. There is no dark rung in accent.json that clears 3:1 in
    // ANY hue family; the darkest passing colour in the whole palette is
    // #ae206c at 3.138:1, and nothing sits between 2.991:1 (teal_deep) and it.
    // So "alternate dark/bright" and ">=3:1" are mutually exclusive — the same
    // conflict _findings.teal_alpha_bisection proved for the alpha seams. Each
    // mood therefore alternates the two BRIGHTEST legal rungs of its own ramp
    // instead of dark against bright. Every mood keeps its hue identity and
    // every value below is an existing accent.json token — nothing invented.
    // (7 of the 24 old stops — ff8fc7, all six unique busy darks/brights, and
    // c46a1f — existed in NO token, ramp or string in accent.json at all.)
    //
    // Stop count drops 8 -> 6 so calm can satisfy the byte-identity rule
    // against the six-stop config declaration; write() maps over `stops` and
    // only indexes stops[1], which is still a bright rung, so nothing else
    // depends on the length.
    //
    // calm  — ice. Owner 08-19 chrome: glacier[0] focus / glacier[5] hover.
    //   7fe8ff = glacier[0] (_tokens.resolved.accent-interactive)    14.50:1
    //   b7e6f2 = glacier[5] (_tokens.resolved.accent-primary)        15.21:1
    readonly property var calmStops:  ["7fe8ff", "b7e6f2", "7fe8ff", "b7e6f2", "7fe8ff", "b7e6f2"]
    // busy  — ice leaning violet (load). Not leftover rose: the first stop
    // is the same glacier[0] as calm; the second is purple[0].
    //   7fe8ff = glacier[0]                                          14.50:1
    //   aa6ece = _ramps.purple[0] (_palette_fixed.violet_glow)         5.678:1
    readonly property var busyStops:  ["7fe8ff", "aa6ece", "7fe8ff", "aa6ece", "7fe8ff", "aa6ece"]
    // heavy — ember. The only two rungs of _ramps.gold that clear the floor
    // (gold[0] #50310b is 1.738:1). Luminance 0.158 vs 0.421, the widest
    // legal alternation any ramp in the palette offers:
    //   9b621b = _ramps.gold[1] (_palette_fixed.gold)                  4.048:1
    //   d8a464 = _ramps.gold[2] (_palette_fixed.gold_glow/rich_gold)   9.167:1
    readonly property var heavyStops: ["9b621b", "d8a464", "9b621b", "d8a464", "9b621b", "d8a464"]

    // ══ TRK-4173 · the look-aware rim · 2026-09-15 ════════════════════════
    // Owner, on a MAGMA desktop: "i dont see the borders glowing and
    // pulsating to the music".
    //
    // TWO separate faults, and the first one hid the second.
    //
    // 1. `BorderPulse {}` was commented out in shell.qml on 2026-09-08 by an
    //    audit whose note reads "drove app-window border/shadow to ice+plum
    //    on every beat". That note is accurate. It is also a description of
    //    a PALETTE bug, and the audit fixed it by deleting the behaviour the
    //    owner actually wanted instead of fixing the colours.
    //
    // 2. The palette bug itself, which is the interesting one. `calmStops`,
    //    `busyStops` and `heavyStops` above are NOT what this file paints.
    //    They are a contract declaration — gate 21 asserts calmStops equals
    //    the winning nyxus-cometfire.conf stops — and nothing reads them at
    //    runtime. `write()` carried its own inline hex literals: 7fe8ff,
    //    b7e6f2, 4f7fa6, 274b7a, aa6ece, d765a2. Glacier and plum, always,
    //    on every look. A first attempt at this fix made the arrays
    //    look-aware, deployed it, and changed exactly nothing on screen,
    //    which is how the dead arrays were found at all.
    //
    // So the literals move here, behind the look. Ratios are vs black and
    // were computed, not guessed; the ice column is measured from the old
    // literals so the magma column can be checked against it rather than
    // against a vibe:
    //
    //   role                ice       ratio    magma     ratio
    //   light A (focus)     7fe8ff    14.89    f7a83b    10.62
    //   light B (hover)     b7e6f2    15.61    ffd27a    14.75
    //   dark end (rim)      4f7fa6     4.92    b0653a     4.77
    //   halo deep (glow)    274b7a     2.37    6b2a15     1.97
    //   strike A            aa6ece     5.83    ff7847     8.03
    //   strike B            d765a2     6.27    ff9a3c     9.94
    //
    // `dark end` is the one that matters for the WIP-777 focus-contrast
    // floor, because the slow fade lands there and parks: 4.77 vs 4.92 is
    // the closest warm rung to glacier[4] and is comfortably over 3:1.
    // `halo deep` is deliberately under 3:1 in BOTH columns — it is a
    // shadow glow, never a rim state, exactly as the glacier note above
    // already says of 274b7a.
    //
    // light A is f7a83b rather than a paler gold at 14.89 on purpose: it is
    // the same gold Prefs.applyHyprLook() already writes as the MAGMA
    // active border, and a rim that pulses away from the look's own resting
    // colour and back is the entire point. Agreeing with applyHyprLook
    // matters more here than matching glacier's ratio digit for digit.
    readonly property bool _magma: Theme.lookMagma
    // 12-12 (the owner: "make the edge match the rest of the system"): under black-from-the-glass the rim is the WIDGETS'
    // dark edge (#383739 measured on Vitals), the halo plum, and the beat strikes it white. No gold, cream or teal.
    // No gold, cream or teal. _tone = Theme.mxBleed; the other looks are unchanged.
    readonly property bool _tone: Theme.mxBleed && !Theme.lookMagma
    readonly property string cLightA:   root._tone ? "403e45" : root._magma ? "f7a83b" : root.hex6(Theme.windowRimA)
    readonly property string cLightB:   root._tone ? "38363c" : root._magma ? "ffd27a" : root.hex6(Theme.windowRimB)
    readonly property string cDarkEnd:  root._tone ? "2a282e" : root._magma ? "b0653a" : root.hex6(Theme.windowRimDark)
    // velvet-1218 (the owner, P1-T7): under Black from the Glass the focused window keeps its bright edge, in the look's own
    // velvet plum instead of a blue-purple: a soft-white glint at the lit corner (#FFFFFF, #EAD8EE as it works harder), then
    // luminous velvet plum #7B2491, deepening to #4C0C5C at the far corner. The glow round it is the same plum.
    readonly property string cVelvetLit:  "7b2491"
    readonly property string cVelvetDeep: "4c0c5c"
    readonly property string cGlintSoft:  "ead8ee"
    readonly property string cHaloDeep: root._tone ? "3a1436" : root._magma ? "6b2a15" : root.hex6(Theme.windowGlowDeep)
    // ── STRIKE COLOUR · why magma goes WHITE-HOT · TRK-4176 ──────────────
    // First pass used ff7847 / ff9a3c -- the look's own ember and gold.
    // Correct by the contrast table, and nearly invisible in motion, for a
    // reason the ice column hides: on ICE the strike jumps FAMILY, glacier
    // cyan into violet and plum, which the eye reads instantly even at low
    // amplitude. On MAGMA every stop was already orange, so the strike was
    // a small step along one hue and read as "slightly brighter orange".
    //
    // So magma strikes toward white-hot instead. It is the same thing the
    // material does physically -- dark red, orange, yellow, white as it
    // heats -- so a beat now looks like the rim flaring rather than
    // changing colour, and luminance is what carries it:
    //   resting dark end b0653a  4.77:1
    //   struck   fff3d0         18.86:1
    // a ~4x luminance jump, against ~1.7x for the old ember strike.
    //
    // This cannot threaten the WIP-777 focus floor the way a dark strike
    // could: every value on the path from b0653a to fff3d0 is BRIGHTER than
    // the resting stop, so the 3:1 state minimum is cleared by more during
    // the strike than at rest, not less.
    readonly property string cStrikeA:  root._tone ? "ffffff" : root._magma ? "fff3d0" : root.hex6(Theme.windowGlowStrike)
    readonly property string cStrikeB:  root._tone ? "ffffff" : root._magma ? "ffdfa0" : root.hex6(Theme.windowGlowStrike)
    // How far the strike is allowed to pull the rim off its resting pair.
    // ICE stays at the long-standing 0.72 -- it changes hue family, so it
    // never needed more. MAGMA is a luminance-only move toward a colour
    // with four times the contrast of the resting stop, so it can go nearly
    // all the way without risking the focus floor, and it needs to in order
    // to be visible at all.
    readonly property real strikeMix: root._magma ? 0.95 : 0.72
    // 2026-11-27 (the owner: "plum and glacier fading into each other", then 11-28: the GLOW only, keep
    // the edges): glacier look only, the outer glow drifts glacier[5] <-> Theme.plumLit. Magma unchanged.
    // 2026-12-02 (suxyn-glow-follows-look): the GLOW colours are no longer literals. They are read from
    // Theme, so every window's shadow follows the one live look and re-pushes the moment a token moves.
    // Cool end = the look's teal glow (the ice/Alien accent), warm end = burnt copper (the warm accent
    // woven into the one look), strike = the lit copper. The rim/edges below stay the original glacier
    // pair on purpose (the owner 11-28: the glow only, never the edges). Theme tokens are opaque, so
    // "#rrggbb" -> "rrggbb" is exact.
    // 2026-12-06 · ROSE (decision #97): with `material_rose` on the GLOW drifts periwinkle <-> rose. The edges stay glacier.
    readonly property bool _rose: Theme.rose && !root._magma
    function hex6(c): string { return String(c).replace("#", "").slice(-6).toLowerCase(); }
    readonly property string gCool:   root._tone ? "6a2862" : root.hex6(root._magma ? Theme.windowGlowCool : Theme.windowGlow)    // ice: glacier #b7e6f2 (approved 11-28)
    readonly property string gWarm:   root._tone ? "4a1a45" : root.hex6(root._magma ? Theme.windowGlowWarm : Theme.windowGlow)
    readonly property string gStrike: root._tone ? "8a3a80" : root.hex6(root._magma ? Theme.windowGlowWarm : Theme.windowGlowStrike)   // the beat strike lights toward the warm end, as before
    function glowAt(t: real): string { return mixHex(root.gCool, root.gWarm, t); }
    Connections { target: Theme; function onMxBleedChanged() { root.request(); } }
    onGCoolChanged: root.request()
    on_ToneChanged: root.request()
    onGWarmChanged: root.request()
    onGStrikeChanged: root.request()
    readonly property string cIce:      "7fe8ff"
    readonly property string cPlum:     "ae206c"
    readonly property string cIceGlow:  "b7e6f2"
    readonly property string cPlumGlow: "d765a2"

    // Hyprctl write rate. Was 120 ms, chosen when this file only had to
    // carry a 16 s fade and the explicit goal was to not be "the old 50 ms
    // beat writer".
    //
    // TRK-4176: 120 ms cannot render a beat. After the decay fix a strike
    // rises and falls in ~114 ms, which is SHORTER than the write interval —
    // so the writer samples the strike envelope at a slower rate than the
    // envelope itself and lands on a random phase of it, missing most peaks
    // entirely. That is classic undersampling, and on screen it looks like
    // exactly what the owner reported: a rim that is clearly lit but barely
    // seems to move.
    //
    // 45 ms gives roughly five writes across each flash — enough to draw the
    // attack and the fall rather than one arbitrary point on it. It is still
    // a batched hyprctl, one process per write, and only while audio is hot;
    // the slow fade alone would not justify it, a beat does.
    // 12-12 ~3:35 AM the owner: "dosent even go to the beat of the music like it use to". 500 ms (perf work) undersampled every
    // ~114 ms strike. Fast ONLY while music is hot; idle stays at 500 ms so idle CPU is unchanged.
    // 12-12 ~3:45 AM the owner: "no make the edge the same as the widgets take the pulsate to the beat away ... I just want the
    // edge to match everything else": under _tone the edge is STILL (no beat, no fade), only the widget colours.
    readonly property bool _beatLive: !root._tone && Beat.enabled && Beat.hot && !Prefs.reducedMotion
    readonly property int updateMs: root._beatLive ? 60 : 500
    readonly property int fadeMs: 16000     // one light↔dark glacier cycle
    property bool _dirty: false
    property real iceT: 0                   // 0 light glacier … 1 darker

    // ══ THE STRIKE · 2026-08-31, at the owner's request ═══════════════════
    // The 11:29 ruling ("forget the music, keep the glow") took the beat OFF
    // this file, and it was the right call at the time: what it removed was a
    // 50 ms writer driven by a LEVEL, which drifts with loudness and reads as
    // flicker rather than rhythm. The owner's report on 2026-08-31 -- "ive
    // played music and i never seen anything really go to the beat" -- is the
    // other half of that: with the window rim off the beat, the most visible
    // edge on the screen was the one edge that never moved.
    //
    // What is different now: `Beat.kick` is struck by a PREDICTED beat from a
    // phase-locked tracker, not by whatever crossed a threshold. It fires on
    // the beat, once per beat, hardest on the downbeat, and it FALLS -- which
    // is the part an eye reads as rhythm.
    //
    // The slow glacier fade underneath is untouched. This rides on top of it,
    // and when nothing is playing `strike` is 0 and this file behaves exactly
    // as it did before -- a still ring with a slow glow. Idle stays STILL.
    //
    // Cost is unchanged: no new writer and no new timer. The existing 120 ms
    // fade timer already calls request() ~8x/s and now simply samples a value
    // that moves. The old 50 ms beat writer is NOT coming back.
    readonly property real strike: (!root._tone && Beat.enabled && Beat.hot) ? Beat.kick : 0

    // The active window carries the beat; everything else only breathes with
    // it. Every rim on screen striking at full depth stops reading as rhythm
    // and starts reading as a strobe -- and it fights you when you are trying
    // to work in one of those windows.
    readonly property real strikeInactive: strike * 0.28

    // ── the halo's RESTING state, read from the compositor ──────────────
    // Not hardcoded on purpose. Three files in this build declare a shadow
    // range (hyprland.conf says 36, nyxus-hyprland-general.conf says 18) and
    // the live session was running a fourth value again, so any constant
    // here would be wrong for somebody and would silently redefine the
    // resting look the moment the shell started. Read it once, restore to
    // exactly it. The defaults below are only the fallback for a compositor
    // that will not answer.
    property int  _restRange:    22
    property int  _restAlpha:    0x3a
    property int  _restAlphaIn:  0x33
    // ── T-0045 · THE HALO THAT STAYS (Black from the Glass only) ────────
    // Owner, 2026-12-18 6:57 PM: he likes the soft, blurred velvet-plum glow
    // that shows round a window for a moment while focus moves, and wants the
    // focused window to KEEP it. At rest the glow was the compositor's own
    // probed alpha (0x18..0x5a, 0x12 measured on his session that night) over
    // 22 px with a cubic falloff: about a tenth of the plum, close to the
    // edge, so it was only seen while the border was fading through it.
    // Under this look the resting glow now has its own three numbers: wider,
    // fuller, and a square falloff instead of a cubic one, so it spreads
    // (fuzzy) instead of hugging the line. Still the edge's own velvet plum.
    // The other looks keep the probed values and the config's power of 3.
    // ⚠ These are taste, set without seeing his screen: a compositor shadow
    // cannot be drawn in a headless run. They are the three to turn.
    readonly property int haloRange: 30
    readonly property int haloAlpha: 0x73
    readonly property int haloPower: 2
    property string _restHex:    root.cLightB
    property string _restHexIn:  "000000"
    // Idle halo is glacier[5], not the compositor's leftover #1e03ad
    // (NYXUS purple). The slow fade mixes this toward glacier[3].

    // One hyprctl at startup, parsed in-process. `-j` gives the colour as a
    // 32-bit ARGB int, which is why this reads it rather than scraping.
    Process {
        id: shadowProbe
        running: true
        command: ["hyprctl", "-j", "getoption", "decoration:shadow:color"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(text);
                    // ── WHY THIS IS NOT JUST `.int` ───────────── TRK-4175 ──
                    // It used to be, and it had silently stopped working.
                    // Once ANYTHING writes this option as a gradient — and
                    // every writer here does, `rgba(xxxxxxxx)` included —
                    // hyprctl reports it as {"custom": "88ae206c 0deg"} with
                    // no `int` field at all. `.int` was undefined, the
                    // typeof guard rejected it, and the fallback was used on
                    // every start. The probe was decoration.
                    //
                    // Verified 2026-09-15: `hyprctl -j getoption
                    // decoration:shadow:color` returned exactly
                    // {"option": ..., "custom": "88ae206c 0deg", "set": true}.
                    // So the custom form is read first and `.int` is kept as
                    // the path for a compositor that still answers that way.
                    let a = -1;
                    if (typeof j.custom === "string") {
                        const m = j.custom.trim().match(/^([0-9a-fA-F]{8})/);
                        if (m) a = parseInt(m[1].substring(0, 2), 16);
                    } else if (typeof j.int === "number" && j.int > 0) {
                        a = (j.int >>> 24) & 0xff;
                    }
                    // Do not take the compositor's RGB — it has been
                    // #1e03ad (NYXUS purple), and more recently magenta
                    // ae206c from nyxus-pulse.sh. The rest glow is the
                    // look's own colour, via cLightB.
                    if (a > 0) root._restAlpha = Math.max(0x18, Math.min(0x5a, a));
                } catch (e) { /* keep the fallback */ }
                rangeProbe.running = true;
            }
        }
    }
    Process {
        id: rangeProbe
        command: ["hyprctl", "-j", "getoption", "decoration:shadow:range"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const v = JSON.parse(text).int;
                    // ── THE RATCHET ───────────────────────────── TRK-4175 ──
                    // This probe reads the LIVE range so the owner's own
                    // resting value is honoured instead of hardcoded. The
                    // flaw: write() inflates that same live value every
                    // 120 ms, up to restRange * (1 + 0.18 + 0.55) = 1.73x.
                    // So a probe that runs while a PREVIOUS BorderPulse is
                    // still writing reads an inflated number and adopts it
                    // as the new resting range — and the next restart reads
                    // an inflation of THAT. It ratchets.
                    //
                    // Measured on 2026-09-15: hyprland.conf declares 22, and
                    // the live range after a reload cycle was 57–69. That is
                    // the 36–51 halo the 2026-09-08 audit objected to,
                    // arriving by accident rather than by design.
                    //
                    // The clamp is the fix. 28 is above any resting value
                    // the profile declares (22) with room for a deliberate
                    // bump, and below the band that provoked the complaint.
                    // A legitimately larger user setting is capped rather
                    // than obeyed, which is the right trade against a value
                    // that otherwise grows without limit.
                    if (typeof v === "number" && v > 0)
                        root._restRange = Math.max(8, Math.min(28, v));
                } catch (e) { /* keep the fallback */ }
            }
        }
    }

    // ── P0-2c: rest while nobody can see it, or power is being saved ────
    // The fade costs one hyprctl per tick (500 ms). Behind the lock screen no window rim is on screen, and on
    // battery / the power-saver profile (Sys.ambientSaving, as Swirl, Starlight and the Headliner) the ambient
    // surfaces stand down — so the rim rests too: one write at the LIGHT end (iceT 0, the cometfire contract),
    // then nothing until the lock lifts or saving ends.
    // The lock is read from the lock process's engaged marker, read-only, the same file LockState.qml mirrors
    // (shell.qml's nyxLock is not visible from this file, and a second LockState would be a second writer of the
    // lock-notes feed). `locked` is a plain property so a test can drive it.
    FileView {
        id: lockMarker
        property string loadedText: ""
        path: {
            const rd = Quickshell.env("XDG_RUNTIME_DIR") || "";
            const wl = Quickshell.env("WAYLAND_DISPLAY") || "";
            return (rd !== "" && wl !== "") ? rd + "/nyxus-lock-engaged-" + wl : "";
        }
        watchChanges: true
        printErrors: false
        blockLoading: true
        onLoaded: lockMarker.loadedText = String(lockMarker.text()).trim()
        onLoadFailed: lockMarker.loadedText = ""
        onFileChanged: lockMarker.reload()
    }
    property bool locked: lockMarker.loadedText === "1"
    readonly property bool _rest: root.locked || Sys.ambientSaving
    on_RestChanged: {
        if (root._rest) root.iceT = 0;
        root.request();
    }
    onLockedChanged: if (!root.locked) reassert.restart()    // back from the lock: the rim is seen again

    // ── slow glacier fade (owner 11:29: keep the glow, no music) ─────────
    Timer {
        interval: root.updateMs
        repeat: true
        running: !Prefs.reducedMotion && !root._tone && !root._rest
        onTriggered: {
            root.iceT = 0.5 + 0.5 * Math.sin(Date.now() * Math.PI * 2 / root.fadeMs);
            root.request();
        }
    }
    // 12-12 ~4:05 AM: under _tone the edge is still, so nothing re-wrote it after an outside writer (nyxus-beatd's exit left a
    // brown rim). That was a 5 s timer forking hyprctl forever, payload unchanged (P0-2c: an idle shell forks nothing).
    // Now the still edge is re-asserted on EVENTS, the moments it can have been changed or is looked at again:
    //   · configreloaded — a reload puts hyprland.conf's border back (the reason the edge drifted at all),
    //   · monitoradded — a new output,
    //   · activewindowv2 — focus moved: the user is looking, so a foreign rim is fixed at the next click,
    //   · the lock lifting (onLockedChanged above).
    // A burst (a reload sends several events) settles into ONE forced write 600 ms later, as UserBinds does.
    Timer {
        id: reassert
        interval: 600
        onTriggered: root.write(true)
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const n = String(event && event.name || "");
            if (n === "configreloaded" || n === "monitoradded" || n === "activewindowv2")
                reassert.restart();
        }
    }

    // ── the writer: one hyprctl, at most every updateMs ─────────────────
    function request(): void {
        if (throttle.running) { _dirty = true; return; }
        write();
        throttle.start();
    }
    Timer {
        id: throttle
        interval: root.updateMs
        onTriggered: if (root._dirty) { root._dirty = false; root.write(); throttle.start(); }
    }

    // P0-2c: the last batch sent. write() sends nothing when the payload is byte-identical (the still edge, a
    // fade tick that rounds to the same colours, a request() with nothing new); write(true) re-asserts anyway.
    property string _lastBatch: ""
    property int writes: 0          // batches actually sent (for tests / diagnosis)

    function write(force): void {
        // Light glacier[0]/[5] → darker glacier[4] on the rim. Halo uses
        // glacier[5] → glacier[3] (glow, not a 3:1 state stop).
        const t = Math.max(0, Math.min(1, root.iceT));
        const k = Math.max(0, Math.min(1, root.strike));
        // The edge (border line) stays the original glacier pair in both looks (the owner 11-28: the glow,
        // not the edges). Only the outer glow below drifts ice <-> plum in the glacier look.
        let a = mixHex(root.cLightA, root.cDarkEnd, t);
        let b = mixHex(root.cLightB, root.cDarkEnd, t);

        // THE STRIKE, on the rim. The glacier pair is pushed toward the
        // galaxy accent -- violet_glow #aa6ece into plum_glow #d765a2 -- so a
        // beat reads as the palette's own colour arriving, not as a flash of
        // some new hue. Capped at 0.72 so the rim never fully leaves glacier:
        // the WIP-777 focus-contrast floor lives in these stops, and a rim
        // that abandons them stops saying "this window has focus" on the beat.
        if (k > 0.001) {
            a = mixHex(a, root.cStrikeA, k * root.strikeMix);
            b = mixHex(b, root.cStrikeB, k * root.strikeMix);
        }

        let parts = [];
        for (let i = 0; i < 6; i++)
            parts.push("rgba(" + (i % 2 === 0 ? a : b) + "ff)");
        // 12-11 BLACK FROM THE GLASS (sw-apps-1211): the focused window is told by the one light at its lit corner, fading
        // into Onyx (it stands a little brighter on a beat); every other window simply ends in black. No ring, no gold.
        const bleed = Theme.mxBleed && !root._magma;
        if (bleed)
            parts = ["rgba(" + mixHex("ffffff", root.cGlintSoft, t) + Math.round(255 * (0.62 + 0.14 * (1 - t) + 0.24 * k)).toString(16).padStart(2, "0") + ")",
                     "rgba(" + root.cVelvetLit + "ff)", "rgba(" + root.cVelvetLit + "ff)", "rgba(" + root.cVelvetDeep + "ff)"];

        const aHi = Math.min(0x55, Math.round(0x33 * (1 + t * 0.35))).toString(16).padStart(2, "0");
        const aLo = Math.min(0x44, Math.round(0x26 * (1 + t * 0.35))).toString(16).padStart(2, "0");
        // Unfocused windows breathe rather than strike (see strikeInactive).
        const ki = Math.max(0, Math.min(1, root.strikeInactive));
        const inParts = "rgba(" + mixHex(mixHex(root.cDarkEnd, root.cHaloDeep, t), root.cStrikeA, ki) + aHi + ") rgba("
                      + mixHex(mixHex(root.cHaloDeep, root.cDarkEnd, t), root.cStrikeA, ki) + aLo + ")";
        const inBleed = "rgba(0504078c) rgba(05040754)";

        // THE HALO BLOOM. The shadow is the widest, softest thing the rim
        // owns, so pushing its range and alpha on the beat is what makes the
        // edge look like it is breathing rather than just changing colour.
        // This is the term you see from across the room.
        // TRK-4176: the beat terms were k*0.55 on range and k*1.30 on alpha.
        // With `kick` pinned at a mean of 0.816 and never falling below
        // 0.668, those terms were effectively a constant offset rather than
        // a modulation -- the halo sat permanently near its bloom and had
        // nowhere to swell from. The decay fix gives it a real trough, and
        // these push the peak further so the swell is unmistakable: range
        // now 22 at rest to ~41 on a hit, alpha 0x3a to the 0xe0 ceiling.
        const restRange = bleed ? root.haloRange : root._restRange;    // T-0045: the halo that stays
        const restAlpha = bleed ? root.haloAlpha : root._restAlpha;
        const shRange = Math.round(restRange * (1 + t * 0.18 + k * 0.90));
        // Midnight Ink: one SOFT edge glow (the mock), so the halo is held to 55 % of the compositor's resting alpha
        const shA = Math.min(0xe0, Math.round(restAlpha * (root._rose && !bleed ? 0.55 : 1) * (1 + t * 0.55 + k * 2.10)))
                        .toString(16).padStart(2, "0");
        const shIn = Math.min(0x66, Math.round(root._restAlphaIn * (1 + t * 0.40 + ki * 0.60)))
                        .toString(16).padStart(2, "0");
        const shBase = root._magma ? mixHex(root.cLightB, root.cHaloDeep, t) : root.glowAt(t);
        const shCol = bleed ? mixHex(root.cVelvetLit, root.cGlintSoft, k * 0.35) : mixHex(shBase, root._magma ? root.cStrikeB : root.gStrike, k * 0.65);      // bleed: the glow is the edge's own velvet plum (P1-T7; it was black)
        const shColIn = bleed ? "050407" : mixHex(root.cDarkEnd, root.cHaloDeep, t);

        const batch = "keyword general:col.active_border " + parts.join(" ") + " 45deg ; "
          + "keyword general:col.inactive_border " + (bleed ? inBleed : inParts) + " 135deg ; "
          // ── border_size: 1, which is what the profile actually declares ──
          // WIP-779: this line forced 3 while `nyxus-hyprland-general.conf`
          // and `hyprland.conf` BOTH declare 1, under a comment in this file
          // claiming "both say 3". They do not. Because a `hyprctl keyword`
          // beats a config and this writer runs every `updateMs` (120 ms),
          // the 3 px rim on screen was this line overriding the profile
          // roughly eight times a second — which is also why setting the
          // value live with `hyprctl` appears to work and reads back 3.
          //
          // The 3 px had a REASON and the reason has expired: general.conf
          // records it as "the smallest width where the bands survive the
          // short edges of a tiled window", which is about the ROTATING
          // sweep. The owner turned that off on 2026-08-19 ("Idle is STILL
          // — do not fake a pulse with nothing playing"), and a still ring
          // has no bands to lose.
          //
          // ── border_size: 2, and it MUST match hyprland.conf ────────────
          // WIP-779 corrected this from 3 to 1 because the profile declared
          // 1 and this writer was overriding it eight times a second — a
          // real finding, and the note above about the rotating sweep no
          // longer needing 3 px still stands.
          //
          // TRK-4175, 2026-09-15: 1 px went too far the other way. The
          // owner asked to see the pulse working and could not, and a 1 px
          // line is not visible as a pulse from a seating distance no
          // matter how correct its contrast is. 2 px is the compromise:
          // wide enough to read as a moving rim, narrower than the 3 px
          // that WIP-779 rightly called unjustified.
          //
          // ⚠ hyprland.conf's `general { border_size = 2 }` must agree with
          // this number. If they differ, the rim visibly flickers between
          // the two widths at updateMs, because the config wins whenever
          // Hyprland reloads and this line wins 120 ms later.
          //
          // ⚠ This changes WIDTH ONLY. `col.active_border`'s stops are the
          // WIP-777 focus-contrast floor — enforced PER STOP, per look, in
          // the TRK-4173 table near the top of this file — and they are
          // untouched above.
          + "keyword general:border_size 2 ; "
          + "keyword decoration:rounding_power 2 ; "
          + (HyprCompat.lua ? "" : "keyword animation borderangle,0 ; ")
          + "keyword decoration:shadow:range " + shRange + " ; "
          + "keyword decoration:shadow:render_power " + (bleed ? root.haloPower : 3) + " ; "
          + "keyword decoration:shadow:color rgba(" + shCol + shA + ") ; "
          + "keyword decoration:shadow:color_inactive rgba(" + shColIn + shIn + ")";
        if (force !== true && batch === root._lastBatch) return;
        root._lastBatch = batch;
        root.writes += 1;
        Quickshell.execDetached(HyprCompat.batchCommand(batch));
    }

    // Mix two "rrggbb" hexes by t (0..1). Light glacier t=0; darker t=1.
    function mixHex(a: string, b: string, t: real): string {
        const u = Math.max(0, Math.min(1, t));
        const parse = h => [parseInt(h.substr(0, 2), 16), parseInt(h.substr(2, 2), 16), parseInt(h.substr(4, 2), 16)];
        const A = parse(a), B = parse(b);
        const f = i => Math.round(A[i] + (B[i] - A[i]) * u).toString(16).padStart(2, "0");
        return f(0) + f(1) + f(2);
    }

    // On shell start: paint the glacier glow once, then the fade timer
    // keeps it moving. rounding_power 2 so the rim meets at the corners.
    Component.onCompleted: {
        console.log("BorderPulse glow tokens: cool=" + root.gCool + " warm=" + root.gWarm + " strike=" + root.gStrike
            + " t0=" + root.glowAt(0) + " t.25=" + root.glowAt(0.25) + " t.5=" + root.glowAt(0.5) + " t.75=" + root.glowAt(0.75) + " t1=" + root.glowAt(1));
        write();
    }
}
