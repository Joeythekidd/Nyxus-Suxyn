pragma Singleton
// ===== NYXUS SIGNATURE LAYERED LOOK — LOCKED — DO NOT EDIT (see nyxus-look-guard) =====
// The plum/galaxy layered glass (glassFill*/glassScrim*/glassLip*/glassSheen*, plum*, iceLayer/emberLayer,
// paintLayers, glassField/Filament/Sweep/Decouple) lives in THIS file; GlassMaterial/GlassEdge/Pane/BarSeam/Bar/
// SidePanel/Widgets only read it. The owner: "it should never ever change". Run `nyxus-look-guard --check` first.
// =====================================================================================
// Nyxus Suxyn — the one palette every shell surface reads.
//
// Mirrors theme/accent.json -- and gate 13pp PROVES it still does, because this
// file hardcodes the sweep and for one commit on 2026-08-06 accent.json was
// re-anchored to the rose while this file was not, which would have shipped a
// palette change that changed nothing on screen.
// Hue-pinned to suxyn-concrete-rose.png. Was sampled from the nebula references
// (2026-08-02) and rendered in design/palette-preview.png.
//
// ⛔ THREE RULES.
//
// 1. NOTHING in the shell may write a hex literal. Add a token here instead.
//    The alien build learned this the hard way: banned colours ended up baked
//    into shipped icons because there was no single source to check against.
//
// 2. NO FLAT FILLS. Every accent is a RAMP that bleeds across whatever it
//    fills, and the whole palette is a SWEEP from teal through indigo into
//    plum. A flat fill is what makes a theme look like construction paper.
//
// 3. EMISSION, NOT PIGMENT. ⟵ new 2026-08-03, and the one that changed every
//    number below. The owner sent four nebula banners and said: "i need the
//    colors to look how these do, how they almost glow, there not dull and
//    boring." Those images were measured (all four, 197k pixels):
//
//      · grounds sit at #000000–#000007. Literally black, faintly blue.
//      · saturation in the MIDS is 0.79–0.86 — and it STAYS above 0.85 all the
//        way down into the darks. There is no such thing in them as a dull
//        dark; a shadow is a deeply saturated violet, not a grey.
//      · 14–24% of every image is above 0.72 value. They are HOT.
//      · only the last 1–3% goes near-white, and it goes there by
//        desaturating (core mean #ed99f6 at S 0.38 over a body at S 0.85).
//
//    The palette this file shipped yesterday failed that test: `indigo`
//    #6b7bff was S 0.58 at V 1.00, `purple` #9b4dca S 0.62, `plum` #a63fa1
//    S 0.62 — high value, medium saturation, which is the textbook recipe for
//    PASTEL. That is why the sweep read as dusty lavender instead of nebula.
//
//    So each accent is now a five-band EMISSION LADDER measured off those
//    images — haze / deep / body / (the accent itself) / glow — where
//    saturation RISES as value falls, and only the top band gives up chroma
//    for luminance. Contrast is what makes saturation read: do not brighten a
//    dull surface, blacken the ground under it.
//
// The single-value tokens exist because some things genuinely cannot take a
// gradient (a one-pixel border, an icon tint).
import Quickshell
import QtQuick

Singleton {
    id: theme

    // ICE vs MAGMA: two house LAYERS. MAGMA replaces glacier FILLS (the
    // 7-stop, the plum/sweep widgets wear). Outlines stay pale glacier so
    // the look is ember + ice, not one colour.
    readonly property bool lookMagma: Prefs.lookSet === "magma"
    // TRK-4210 · an override layer, not a palette rewrite. The ruled look
    // tokens below (including magmaEmber, explicitly never remapped) keep their
    // bytes when this is false. When true, only contrast-bearing surface/text
    // tokens are derived darker/brighter so Settings ▸ Accessibility stops
    // claiming a shell skin it did not own.
    readonly property bool highContrast: Prefs.highContrast
    // B7 accessibility: the keyboard focus ring is 2 px; High contrast makes it 3 px and fully opaque.
    readonly property int focusW: highContrast ? 3 : 2
    readonly property real focusA: highContrast ? 1.0 : aFocus
    // The accessible name of a control that has no label of its own (a switch, slider or choice sits
    // in a row that carries the title): the nearest ancestor's title / label / text.
    function a11yLabel(item) {
        for (var p = item ? item.parent : null, n = 0; p && n < 12; p = p.parent, n++) {
            var t = p.title;
            if (typeof t === "string" && t.length > 0) return t;
            t = p.label;
            if (typeof t === "string" && t.length > 0) return t;
        }
        return "";
    }
    // ICE glacier, never remapped. paintLayers.glacier becomes magma when
    // MAGMA is on; hairlines still read this.
    readonly property var keepIceLayer: ["#33EEFF", "#123C80", "#2B0C80", "#6A2EC8", "#2E92E8", "#F7A2FF", "#FAF6FF"]

    // TRK-4193 · THE EMBER STATE LAYER, and why it had to exist.
    //
    // Owner, handing me a written spec: "break up the current 'single-color
    // blend' look by enforcing high contrast, distinct visual zones, and a
    // clear hierarchy. Do not let the elements blend into a uniform reddish-
    // orange." And, in the same breath, the rule that forced this array:
    // "Do not use white borders for active 'ON' states. Instead, use the
    // vibrant Active Flow orange/yellow to indicate active elements."
    //
    // He was describing something real and I could measure it. Under MAGMA
    // `stateLayer` was literally `iceLayer` -- 30 files read it -- so every
    // active tab, focus ring, scroll rail and ON toggle in the ember look was
    // painting itself #F2B5FF, a PALE ICE BLUE. That is the "white border on
    // an active state" he was pointing at. It was not a stray hardcode; it
    // was the theme doing exactly what it said, and what it said was wrong
    // for this look.
    //
    // The old note here argued the ice was "a second voice where the eye
    // looks for what is live". That reasoning is preserved below rather than
    // deleted, because it was not stupid -- it just lost to the owner's
    // direct instruction, which is the tiebreaker that matters.
    //
    // Index-for-index with `iceLayer` so every one of those 30 consumers
    // keeps its luminance relationship and only the HUE moves:
    //   [0] #ff4500  Active Flow, molten neon orange -- the signature
    //   [1] #4a2318  Cooling Rock -- containers, inactive
    //   [2] #2b1109  deeper crust, the recess
    //   [3] #6b3320  Cooling Rock raised
    //   [4] #a8492a  warm mid
    //   [5] #ffa500  Active Flow, glowing lava yellow (was #F2B5FF pale ice)
    //   [6] #ffd8a8  hot cream -- highest-emphasis state text
    // [0], [5] and [6] are his two Active Flow values and a tint of them;
    // [1]-[4] are his Cooling Rock. Nothing here is invented.
    readonly property var emberLayer: ["#ff4500", "#4a2318", "#2b1109", "#6b3320", "#a8492a", "#ffa500", "#ffd8a8"]

    // ══ THE STATE LAYER ═══════════════════════════════════════ TRK-4139 ══
    // Owner, 2026-09-14: "i also feel like theres too much of the same color
    // in everything do you feel the same of is it just me".
    //
    // Not just him, and it measured worse than it looked. Bucketing the 39
    // colours on each side of every `lookMagma ?` in this file:
    //
    //   ICE     cyan 31 · blue 15 · magenta 15 · violet 13 · orange 13
    //           six families, widest bucket 31%
    //   MAGMA   red 59 · rose 21 · orange 8 · CYAN 3
    //           88% inside one red→rose arc, and ONE cool token out of 39
    //
    // On screen that came out as red+orange being 70–77% of every chromatic
    // pixel on the bar, the Start menu and Settings alike.
    //
    // The cause is one line: `paintLayers.glacier` is remapped wholesale to
    // magma (see paintLayers, below). That is correct for the PAINT — the
    // swirl should be molten. But 129 call sites across 25 files read
    // `paintLayers.glacier[n]`, and most of them are not paint. They are
    // focus rings, hover washes, active marks and peaks, and they are named
    // for what they were: `iceFocus`, `iceHover`, `icePeak`, `stateFocus`,
    // `iceInteractive`. Several still carry the ICE hex in a trailing
    // comment — SetSwitch.qml documents "focus #4DE8FF" two lines above a
    // binding that returns #ff7847 under MAGMA, and StateEdge.qml does the
    // same. A property called `iceFocus` that renders ember is not a design
    // decision, it is a remap that reached further than it was aimed.
    //
    // So state accents read THIS instead. Under ICE it is byte-identical to
    // `paintLayers.glacier` — glacier IS iceLayer when MAGMA is off — so the
    // ICE theme cannot move by even one pixel. Under MAGMA it gives back the
    // pale glacier those call sites were written against, which is also
    // already the established MAGMA counterpoint: `lookSeam` is iceLayer[5]
    // under MAGMA, and the dock shader got its glacier catch-light in
    // TRK-4127 for the same reason.
    //
    // ⚠ STATE ONLY. Body text, large fills and background washes deliberately
    // stay ember: the point is a second voice where the eye looks for "what
    // is live", not to repaint MAGMA in ICE's colours.
    readonly property var keepStateLayer: lookMagma ? emberLayer : keepIceLayer
    // Floor hub wears BOTH layers at once (ice/plum + magma). Never remapped.
    readonly property color iceTeal: rose ? "#E4E2E6" : "#06C8FF"   // 12-10 neutral in rose   // 12-09: kept original - the BAR (BarSeam fog) reads it; bar is never re-themed
    readonly property color icePlum: "#B935EE"
    readonly property color icePlumGlow: "#F7A2FF"
    readonly property color keepIceCyan: rose ? "#E4E2E6" : "#33EEFF"   // 12-10 neutral in rose   // 12-09: kept original - the BAR (BarSeam inlay/fog key) reads it
    readonly property color magmaEmber: "#ff7847"
    readonly property color magmaGold: "#f7a83b"

    // ── the emission ladders ─────────────────────────────────────────
    // (V, S) per band, straight off the references:
    //   haze .22/.95 · deep .45/.92 · body .65/.88 · accent .90/.83 · glow .98/.42
    // Hue is ours; the ladder shape is measured. `teal` and `gold` keep their
    // exact shipped hexes so nothing in Agent A's half of the build desyncs
    // over a change too small to see.
    // TRK-4147 — the MAGMA column of this table used to hand back #ff7847 for
    // `teal`, for `azure`'s glow and for `plum`, and #f7a83b for `tealGlow`,
    // `plumGlow`, `goldGlow` and `gold`. Seven named accents, two actual
    // colours. ICE spends cyan, ice-blue, deep blue, blue, magenta, pink and
    // gold across those same seven names, so every surface that colour-codes
    // by accent carries seven readings under ICE and two under MAGMA. Fire is
    // not one hue: a volcano runs crimson through rust, copper, orange, amber
    // and gold, so the lanes below are separated by hue (crimson ~8°, the
    // signature orange ~18°, amber ~33°, gold ~46°) and by lightness, while
    // every one of them stays unmistakably ember. `plum` keeps #ff7847
    // because it is MAGMA's signature the way magenta is ICE's, and moving it
    // would move the look itself rather than restore what the look erased.
    //
    // Scope, honestly: these names are spent 69 times across the QML, but NOT
    // on the Start tiles. That was checked by pixel sample before and after
    // and the gems did not move one byte -- MAGMA app icons are etched inside
    // `hardened_magma.frag`, which ignores the per-app tint QML hands it, so
    // the "twenty identical orange squares" reading has a different cause and
    // is not repaired here. What is repaired is the collapse itself, which is
    // true whichever screen you find it on: seven names must not answer with
    // two colours.
    // ── TRK-4190 · the eight slots that were on the wrong side of red ────
    // Measured against the planet's line (see the swirl ladder below): these
    // eight -- three distinct hexes -- sat at hue -16° to -29°, i.e. the
    // PURPLE side of red, in the look whose standing rule is "yes no purple".
    // The planet never goes there; its lava holds +4.8° to +24.5° at sat
    // 0.82-0.84. Each is moved onto that line AT ITS EXISTING VALUE, so only
    // the hue and a little saturation move and no contrast relationship does:
    //   #2a0a18 -> #2a0a07   hue -26.2 -> +5.1   sat .76 -> .83   V .165 held
    //   #3a0c22 -> #3a0e0a   hue -28.7 -> +5.0   sat .79 -> .83   V .227 held
    //   #6d1a30 -> #6d1a13   hue -15.9 -> +4.7   sat .76 -> .83   V .427 held
    // ⚠ `paintPaleWine` at :1014 keeps #2a0a18/#3a0c22 and is NOT part of
    //   this. It is a deliberately WINE ladder, not an ember lane, and the
    //   two only ever shared a hex by coincidence.
    readonly property color tealHaze:   lookMagma ? "#2a0a07" : "#012c3b"
    readonly property color tealDeep:   lookMagma ? "#7a1e0c" : "#026f97"
    readonly property color tealBody:   lookMagma ? "#a33214" : "#048fc5"
    // TRK-4191 · the primary accent was still wearing the OLD ladder.
    // Owner, after the planet ramp went in: "we need to add it to where you
    // see it a lot i think thats whats missing and why im not see a change
    // relly". He was right, and it measures. `teal` and `tealGlow` are the
    // primary accent -- 22 files, including Widgets, Launcher, every Settings
    // row/switch/button/choice, Calendar, Clock, Weather and Hardware -- and
    // under MAGMA they sat at hue +33.7 and +39.8. That is YELLOW-GOLD, and
    // it is inherited from the ladder that used to end #f7a83b/#ffa85e. The
    // planet's line never goes past +24.5. So the paint changed underneath
    // while the accent the eye actually lands on did not, and the two were
    // pulling against each other.
    // Both moved onto the planet's line AT THEIR EXISTING VALUE AND
    // SATURATION -- only hue moves -- so every contrast ratio these feed is
    // arithmetically unchanged, and tealGlow keeps its deliberately lower
    // 0.64 saturation (glow is specced low, see the ramp spec above).
    //   #ffa22b -> #ff822b   hue +33.7 -> +24.5   S .83 held  V 1.00 held
    //   #ffc85c -> #ff9e5c   hue +39.8 -> +24.5   S .64 held  V 1.00 held
    // ⚠ `gold`/`goldGlow` are deliberately NOT included. The owner's own
    //   brief calls this look "ember gold + crust"; gold is a named second
    //   voice, not a stray. It stays gold on purpose.
    // ⚠ ICE untouched -- these keep #20BBED / #8BE6FA.
    //
    // ⚠ THE TWO HEXES ABOVE ARE NO LONGER WHAT SHIPS, AND HAVE NOT BEEN
    //   SINCE TRK-4193. That commit applied the owner's written spec,
    //   "Active Flow: #FF4500 or #FFA500", which is correct and his call --
    //   but it left this block describing #ff822b/#ff9e5c, so the file
    //   documented one pair of values and shipped another for twelve
    //   commits. The MEASUREMENT above is still sound; only the code moved.
    //   Kept rather than deleted because the +24.5 ceiling it establishes is
    //   the reason the note below exists.
    //
    // ── TRK-4205 · why MAGMA keeps drifting gold, and why it must ───────
    // Owner, 2026-09-16, with three reference stills of lava worlds: "i
    // wanted my magma theme to be like thod". Sampled all three with the
    // filter used at :531 (v>0.45 s>0.55, red sector):
    //
    //   ref 1  P1 #7a1e22  -2.9°  ...  P6 #ec7c2b +25.0°   sat 0.80
    //   ref 3  P1 #771812  +3.3°  ...  P6 #c24419 +15.1°   sat 0.85
    //   ref 2  P1 #78230e +12.0°  ...  P6 #d74115 +13.7°   sat 0.89
    //
    // Not one goes past +25.0, and all three hold saturation 0.80-0.89.
    // `tealGlow` #ffa500 is +38.8 -- fourteen degrees above the hottest
    // pixel in any still he chose -- so the obvious move is to walk it down
    // to +24.5 the way TRK-4191 walked its predecessor down.
    //
    // I tried exactly that, measured it, and REVERTED IT. Two findings, both
    // arithmetic, recorded so the next reader does not spend the night
    // rediscovering them:
    //
    // 1. "HUE ONLY, S AND V HELD" IS NOT CONTRAST-SAFE. The claim fifteen
    //    lines up is wrong. HSV *value* is not luminance, and luminance is
    //    strongly hue-dependent (green carries 0.7152 of it). Holding S 1.00
    //    V 1.00 and moving +38.8 -> +24.5 gives #ff6800 and drops relative
    //    luminance 0.4817 -> 0.3116, contrast against the analyser ground
    //    #140f0d 9.63 -> 6.55. It also lands BELOW #ff7a2b (0.3535) while
    //    sitting AFTER it in the visualiser ramp at :883, breaking the
    //    monotonic luminance TRK-4202 solved for so the bars read as a meter
    //    and not as noise. #ffa500 is not just this token: it is also
    //    emberLayer[5] (30 consumers), that ramp, and the Hypr border
    //    gradient in Prefs.qml. Moving one and not the others would split a
    //    named colour into two values, which is the exact defect the
    //    plumBody note at :233 exists to warn about.
    //
    // 2. THE STILLS CANNOT BE MATCHED AT THE TOP OF A UI RAMP AT ALL.
    //    Solving for a colour that sits on his reference line AND preserves
    //    #ffa500's luminance returns #ffa363 -- saturation 0.61, a washed
    //    peach. At +25.0 it is #ffa361, S 0.62. The constraint is geometric:
    //    saturated red is intrinsically DARK, so "bright AND saturated AND
    //    red" has no solution, and gold is simply where the bright end of a
    //    red ramp has to live. His stills are dark planets photographed
    //    against black -- they never have to light a button.
    //
    // So the gold he keeps objecting to is load-bearing, and the honest
    // version of his note is that the stills' character lives in their CRUST
    // and MIDS, not their highlight: ref 1 spends P1-P4 between -2.9 and
    // +2.6 before it ever climbs. That is where MAGMA can actually move --
    // azure/indigo/violet bodies, lookSeam, surface -- without touching a
    // legibility floor. Not applied here: it is a wider change than one
    // token, it overrides his own written spec, and he was asleep. His
    // standing rule applies -- "i dont wanna waste any time on something i
    // wont get" -- so it waits for him rather than guessing.
    readonly property color teal:       lookMagma ? "#ff4500" : "#B8915F"
    readonly property color tealGlow:   lookMagma ? "#ffa500" : "#E6C79C"

    readonly property color azureHaze:  lookMagma ? "#3a0e0a" : "#000f1c"
    readonly property color azureDeep:  lookMagma ? "#58100f" : "#01203e"
    readonly property color azureBody:  lookMagma ? "#6d1a13" : "#03386b"
    readonly property color azure:      lookMagma ? "#d0331f" : rose ? "#8E8B92" : "#0459c0"   // 12-10 neutral in rose
    readonly property color azureGlow:  lookMagma ? "#ff5b3a" : rose ? "#CFCCD3" : "#3fa6ff"

    readonly property color indigoHaze: lookMagma ? "#2a0a07" : "#060125"
    readonly property color indigoDeep: lookMagma ? "#58100f" : "#0e0153"
    readonly property color indigoBody: lookMagma ? "#6d1a13" : "#160280"
    readonly property color indigo:     lookMagma ? "#a33214" : "#2800d6"
    readonly property color indigoGlow: lookMagma ? "#ff7847" : "#7a54ff"

    readonly property color violetHaze: lookMagma ? "#3a0e0a" : "#0f0415"
    readonly property color violetDeep: lookMagma ? "#58100f" : "#2A0C4A"
    readonly property color violetBody: lookMagma ? "#6d1a13" : "#420f66"
    readonly property color violet:     lookMagma ? "#a33214" : "#6A1FD6"
    readonly property color violetGlow: lookMagma ? "#ff7847" : "#BB63FF"

    readonly property color plumHaze:   lookMagma ? "#58100f" : "#1E0A2E"
    readonly property color plumDeep:   lookMagma ? "#7a1e0c" : "#630e3c"
    // #8A3AC8, not #891654 — corrected 2026-08-10. The 08-09 unification
    // (`accent.json._border_unified`) ruled that the resting solid and the
    // sweep's plum end were meant to be ONE colour and moved the app layer
    // onto #8A3AC8 in thirteen places; `gtk-4.0/gtk.css` now annotates that
    // hex with the words "plumBody" in its own header. This file was not
    // moved with it, so for a day the build had one NAME carrying two
    // VALUES — and since `glassBorder` is bound to it, the disagreement
    // landed on the one cue the comment below that binding says must never
    // disagree: a Quickshell panel edge against a GTK window edge. The
    // shift is 3/255 on green and 1/255 on blue; nobody would have caught
    // it by eye, which is exactly why it needed to be caught by a value.
    readonly property color plumBody:   lookMagma ? "#050203" : "#9A28E4"
    readonly property color plum:       lookMagma ? "#ff7847" : "#B935EE"
    // TRK-4147 — was #f7a83b, the same value `tealGlow` and `goldGlow` both
    // returned. Peach keeps it in the signature lane while separating it.
    readonly property color plumGlow:   lookMagma ? "#ffa07a" : "#F7A2FF"
    // the WINDOW GLOW pair (BorderPulse): glacier <-> plum glow on the ice/Alien look, exactly as the owner approved
    // it live 2026-11-28; copper belongs to Magma (his rule: "copper on Magma, glacier on Glacier").
    readonly property color windowGlowCool: lookMagma ? "#D96B3C" : "#D8D6DB"
    readonly property color windowGlowWarm: lookMagma ? "#F2955F" : rose ? "#050407" : "#D765A2"   // 12-10 no pink window glow

    // ── TRK-4213 · THE NEBULA PALETTE, WHICH WAS NEVER ACTUALLY DEFINED ──
    // 428b23d added a 7-uniform nebula palette to starlight.frag and bound
    // all seven in Starlight.qml and LockOcular.qml — `_pal(Theme.skyCloudLow)`
    // and its six siblings. It never added the tokens. `git log -S` over this
    // file returns NOTHING for skyCloudLow: Theme.qml has never, in its whole
    // history, contained one of these names.
    //
    // So every one of those bindings resolved to undefined, `_pal()` read
    // `.r/.g/.b` off it, and all seven uniforms went to the shader as zero.
    // Starlight.qml's own comment says it out loud without knowing it was
    // describing a live bug: "the shader reads unset uniforms as black, so
    // all seven bind, always." They bound. They were black. THE NEBULA HAS
    // BEEN RENDERING AS EMPTY SPACE — stars on nothing — on the lock screen
    // and on the tty1 headliner ever since.
    //
    // ⚠ THE ICE ARM IS RECOVERED, NOT INVENTED. These are the literal
    // constants the shader carried inline at 428b23d^, read back out of the
    // parent commit and converted at 8-bit:
    //     cloudCol = mix(vec3(0.039,0.635,0.839), vec3(0.478,0.388,0.941), …)
    //     cloudCol = mix(cloudCol, vec3(0.667,0.431,0.808), …)
    //     cloudCol = mix(cloudCol, vec3(0.682,0.125,0.424), …)
    //     deep     = mix(vec3(0.055,0.004,0.325), vec3(0.008,0.384,0.510), …)
    // This restores the shipped teal→violet→orchid→plum artwork EXACTLY as
    // it looked before the palette was made themeable. Two of them turn out
    // to already be named tokens — crest is violetGlow and peak is plum —
    // which is the tell that this ladder was always the theme's own.
    //
    // They are written as literal pairs rather than as `violetGlow`/`plum`
    // for one reason: both of those collapse to #ff7847 on the MAGMA side,
    // and a crest and a peak that are the same colour flatten the top of the
    // cloud gradient into a band.
    //
    // The MAGMA arm follows the roles starlight.frag's own header assigns
    // (bright ember / maroon / amber / ember / pale hot / wine dark / cooled
    // rock) and is taken from the planet ladder measured for TRK-4206 off
    // suxyn-magma-world.png — the one the owner approved — so the sky and the
    // visualiser are lit by the same fire.
    readonly property color skyCloudLow:   lookMagma ? "#e05825" : "#20BBED"
    readonly property color skyCloudMid:   lookMagma ? "#91261a" : "#7a63f0"
    readonly property color skyCloudCrest: lookMagma ? "#f88c2b" : "#B07DE6"
    readonly property color skyCloudPeak:  lookMagma ? "#c53e20" : "#AA50D0"
    // filament base. The shader mixes it toward skyCloudMid exactly as the
    // original mixed teal toward violet, so on ICE it IS skyCloudLow.
    readonly property color skyFilament:   lookMagma ? "#ffd8a8" : "#20BBED"
    readonly property color skyDeepA:      lookMagma ? "#3a0e0a" : "#0e0153"
    readonly property color skyDeepB:      lookMagma ? "#1b1514" : "#026282"

    readonly property color goldHaze:   lookMagma ? "#2a0a07" : "#2a1508"
    readonly property color goldDeep:   lookMagma ? "#7a1e0c" : "#5e3414"
    readonly property color goldBody:   lookMagma ? "#a33214" : "#8a4a24"
    // TRK-4147 — gold answering #ff7847 meant the gold family was not gold at
    // all, it was the signature orange wearing gold's name. The gold lane is
    // the top of the ember range, so it gets to actually be yellow.
    readonly property color gold:       lookMagma ? "#e8a021" : "#c0632f"
    readonly property color goldGlow:   lookMagma ? "#f5d76e" : "#e5986a"

    // ── ramps · light → dark, for gradient bodies ────────────────────
    readonly property var tealRamp:   [tealGlow, teal, tealDeep]
    readonly property var azureRamp:  [azureGlow, azure, azureDeep]
    readonly property var indigoRamp: [indigoGlow, indigo, indigoDeep]
    readonly property var violetRamp: [violetGlow, violet, violetDeep]
    readonly property var plumRamp:   [plumGlow, plum, plumDeep]
    readonly property var goldRamp:   [goldDeep, gold, goldGlow]
    // `purpleRamp` was the old name for the violet→plum half of the sweep.
    readonly property var purpleRamp: [violet, violetBody, plum]

    // THE SIGNATURE, and it is NOT the named ladder above. These are the art's
    // exact colours: the sweep is decorative light over near-black, while the
    // named bands carry foreground and are held to a contrast floor.
    // THE SIGNATURE. Panel rims, glow edges, focus, active indicators, and the
    // hue axis of the living paint. Five stops at the accent band, so the
    // whole sweep is emissive rather than one bright end and one dusty one.
    // MAGMA sweep is the ember falloff (amber → rust → dark), matching
    // sweepStops below. The pale-glacier HAIRLINE rule (lookSeam) covers
    // thin outlines only — broad area light (dock pools, ticks, glows)
    // off an ice stop read as leftover ICE on the magma floor.
    readonly property color sweep0: lookMagma ? "#ff7847" : rose ? "#2C2C31" : "#20BBED"
    readonly property color sweep1: lookMagma ? "#a33214" : rose ? "#35353B" : "#064f95"
    readonly property color sweep2: lookMagma ? "#4a100c" : rose ? "#3E4249" : "#1e03ad"
    readonly property color sweep3: lookMagma ? "#1a0806" : rose ? "#484A50" : "#5F2EA8"
    readonly property color sweep4: lookMagma ? "#050203" : rose ? "#55575D" : "#8A3AC8"
    readonly property var sweepColors: [sweep0, sweep1, sweep2, sweep3, sweep4]
    readonly property var sweepStops: lookMagma
        ? ["#ff7847", "#a33214", "#4a100c", "#1a0806", "#050203"]
        : ["#20BBED", "#064f95", "#1e03ad", "#5F2EA8", "#8A3AC8"]

    // ══ THE DRIFT · the paint never wears the same colour twice ═════════
    // Owner ruling, 2026-08-09, watching the live shell:
    //   "I want the swirls to change through the theme colours, so as the
    //    swirls move the colours change — never the same when they change,
    //    always random at all times."
    //
    // Every painted surface used to hold a FIXED slice of the sweep: the
    // Start Menu the teal end, the Flyout the plum end, the bar the rose end.
    // That was HORIZON §2.2 — hue as a coordinate system, so you could tell
    // where a surface lived from the colour of its light. This ruling
    // supersedes the fixed part of that rule, and it is worth writing down
    // that it was a deliberate trade and not an oversight: the build gives up
    // "colour tells you WHERE" to get "colour is never twice the same".
    // §2.2's other half survives, because the surfaces still differ from each
    // OTHER at any instant — see `driftCenter`'s offset.
    //
    // One drift for the whole shell, in the palette's own file, because six
    // surfaces each running their own random walk is six things to get out of
    // step and no single place to tune it.
    readonly property real paintSpan: 0.30      // width of the slice, of the ramp
    property real paintCenter: 0.86
    property int  _driftMs: 15000
    readonly property bool stillMotion: Prefs.reducedMotion

    // Rec.709 luma of paintGlacierHorizon, stop for stop, sRGB-linearised
    // (the same ruler as the 08-20 10:03 table). Ice bright/peak stay
    // 0.694 / 0.950 so drift cannot park a 0.30 window in the dusk trough
    // (TRK-914). Purple stops are one hue (H≈261) at rising Y.
    readonly property var _rampLight: [0.694, 0.017, 0.006, 0.022, 0.092, 0.119, 0.950]
    // Admits ice peak / ice bright. Refuses a window that only covers the
    // sampled dusk trough (lin Y 0.009–0.062).
    readonly property real paintLightFloor: 0.30

    function _lightAt(t) {
        var n = _rampLight.length - 1;
        var x = Math.max(0, Math.min(1, t)) * n;
        var i = Math.floor(x);
        if (i >= n)
            return _rampLight[n];
        return _rampLight[i] + (_rampLight[i + 1] - _rampLight[i]) * (x - i);
    }

    // The BRIGHTEST point in the window, not the mean: a filament needs one
    // lit stop to be drawn in, and averaging would let a window that is dark
    // everywhere except one bright edge score the same as a uniformly dim one.
    function _windowLight(centre) {
        var best = 0;
        for (var k = 0; k <= 6; k++) {
            var v = _lightAt(centre - paintSpan / 2 + paintSpan * k / 6);
            if (v > best)
                best = v;
        }
        return best;
    }

    // The window travels to a new random centre, takes the whole interval to
    // get there, and is retargeted the moment it arrives — so the colour is
    // ALWAYS in motion rather than changing in steps. The duration and the
    // interval are the same number for exactly that reason.
    //
    // TRK-2501 (CHIEF, 2026-08-22): this WAS a `Behavior on paintCenter` with a
    // NumberAnimation, and it was the single largest cost in the whole shell.
    // A QML animation that never finishes holds Qt's GLOBAL animation driver at
    // the display rate for the entire process lifetime, and every tick
    // re-evaluates everything downstream of `paintCenter` — driftCenter,
    // driftLo, driftHi, GlassMaterial.filamentColor — in every surface holding
    // one, mapped or not. Measured by the SHELLPERF lane: 103.3% of a core with
    // it running, 4.3% with this one value frozen and nothing else changed. The
    // owner's live shell had burned 4h25m of CPU in 4h09m of uptime, and it was
    // breaking up his audio.
    //
    // The motion is a colour wander across a 0.30-wide window over 11–24
    // SECONDS. Sampling that at the display rate buys nothing an eye can see,
    // so it is stepped instead — same curve, same duration, same endpoints,
    // computed rather than animated. `Easing.InOutSine` is exactly
    // -(cos(pi*t)-1)/2, so the shape is identical, not an approximation.
    //
    // A Timer does NOT hold the animation driver open; that is the whole point,
    // and it is why this is not simply a slower Behavior.
    readonly property int _driftStepMs: 250      // 4 Hz; ~0.005 of ramp per step. 2 Hz measured only 3.8 points cheaper — not worth the coarser motion.
    property real   _driftFrom:  paintCenter
    property real   _driftTo:    paintCenter
    property double _driftStart: 0

    // proc-isolation (2026-12-05, carried to live 12-12): the lock screen's own Quickshell instance
    // (lock-shell.qml, NYXUS_SHELL_ROLE=lock) loads Theme too. There the 4 Hz colour wander is held whenever its
    // lock surface is down (`lockHostIdle`, set by Lock.qml), so an unlocked lock process does no periodic work,
    // and the lock screen still wanders exactly as before while it is up. Carried on from where it stopped (the
    // held time is added to _driftStart, so the curve does not jump). Always false in the main shell.
    readonly property bool _lockRole: Quickshell.env("NYXUS_SHELL_ROLE") === "lock"
    property bool lockHostIdle: true
    readonly property bool _lockHold: theme._lockRole && theme.lockHostIdle
    property double _lockHeldAt: 0
    on_LockHoldChanged: {
        if (theme._lockHold) { theme._lockHeldAt = Date.now(); return; }
        if (theme._lockHeldAt > 0) theme._driftStart += Date.now() - theme._lockHeldAt;
        theme._lockHeldAt = 0;
    }
    Timer {
        id: driftStep
        interval: theme._driftStepMs
        running: !theme.stillMotion && !theme._lockHold && theme._driftTo !== theme._driftFrom
        repeat: true
        onTriggered: {
            var span = Math.max(1, theme._driftMs);
            var t = Math.min(1.0, (Date.now() - theme._driftStart) / span);
            // Easing.InOutSine, written out
            var e = -(Math.cos(Math.PI * t) - 1) / 2;
            theme.paintCenter = theme._driftFrom + (theme._driftTo - theme._driftFrom) * e;
            if (t >= 1.0)
                theme._driftFrom = theme._driftTo;   // settles, and stops this Timer
        }
    }

    Timer {
        interval: theme._driftMs
        running: !theme.stillMotion && !theme._lockHold
        repeat: true
        onTriggered: {
            // Re-rolled every hop, so the rhythm never becomes a pattern
            // either — a fixed period reads as a loop however random the hue.
            theme._driftMs = 11000 + Math.random() * 13000;
            var lo = theme.paintSpan / 2;
            var hi = 1.0 - theme.paintSpan / 2;
            var next = theme.paintCenter;
            // Two constraints, and the second one cost a live regression.
            //
            // "Never the same": reject a target close enough to where we
            // already are that the hop would not read as a colour change.
            //
            // "Never invisible": reject a target whose window has no light in
            // it. swirl_splat.frag's ramp is NOT uniform in lightness — its
            // own stop table says so in words: teal BRIGHT, azure dark,
            // indigo dark, violet dark, plum mid, rose bright, pale BRIGHT.
            // The first cut of this drift walked the window anywhere in
            // [0.15, 0.85], so sooner or later it parked across
            // azure→indigo→violet, every stop of which is dark, and the paint
            // went out. The owner, watching it happen: "swirls aren't working
            // in the start menu now." They were working perfectly; they were
            // being drawn in near-black. Bar.qml's own ramp note had already
            // written this down — "slicing the OLD five-stop ramp here would
            // have left nothing but darks" — and I walked into it anyway.
            //
            // Bounded tries rather than a bare do/while: a random walk that
            // cannot satisfy its own constraints must not spin the UI thread.
            for (var i = 0; i < 24; i++) {
                var c = lo + Math.random() * (hi - lo);
                if (Math.abs(c - theme.paintCenter) < 0.18)
                    continue;
                if (theme._windowLight(c) < theme.paintLightFloor)
                    continue;
                next = c;
                break;
            }
            // Hand the hop to the stepper rather than assigning through a
            // Behavior (TRK-2501). Endpoints and duration are unchanged; only
            // the sampling rate is.
            theme._driftFrom  = theme.paintCenter;
            theme._driftTo    = next;
            theme._driftStart = Date.now();
        }
    }

    // Each surface reads the drift through its own offset, so the Start Menu
    // and the Flyout are never showing the same colour as each other even
    // though both are always moving. Wrapped inside the legal range rather
    // than clamped: clamping would squash the window against the ends of the
    // ramp and park two surfaces on the same colour there.
    function driftCenter(off) {
        var lo = paintSpan / 2;
        var hi = 1.0 - paintSpan / 2;
        var span = hi - lo;
        var t = (paintCenter + off - lo) % span;
        if (t < 0)
            t += span;
        return lo + t;
    }
    function driftLo(off) { return driftCenter(off) - paintSpan / 2; }
    function driftHi(off) { return driftCenter(off) + paintSpan / 2; }

    // ══ THE COLOR LAYERS (WIP-619) · one identity, many colours ═════════
    // The owner ruled 2026-08-14: the bar keeps ONE identity — the liquid
    // swirls — and the variety ships as selectable LAYERS of the seven-stop
    // ramp. Every layer keeps the ramp's proven LIGHTNESS LADDER
    // (BRIGHT / dark / dark / dark / mid / bright / BRIGHT — "swirls come
    // from alternating lightness, not more hues", swirl_splat.frag's own
    // law) and re-hues the stops inside the build's family:
    //   rose    — the signature: teal→indigo→plum→rose (unchanged defaults)
    //   magma   — his "hot colors" ember sweep from the bar-scene sessions
    //   glacier — the blizzard FEELING as a layer: ice over dark steel
    //             (bright stops lean on the teal core token #d8fffb family)
    //   violet  — violet_glow + the plum tokens' orchid family
    //             (mid stop is the plum mid token #a63fa1; bright is its
    //             core #ed9bf7)
    // Selection is a Settings key (Prefs.swirlLayer); unknown values fall
    // back to glacier so a hand-edited settings.json cannot blank the paint.
    //
    // ⚠ SOURCE OF TRUTH MOVED, 2026-08-17 (WIP-744).
    //   `theme/accent.json` → `_paint_layers` now OWNS these stops. This block
    //   is a MIRROR of it, not the definition, and gate `13q42` fails the bake
    //   if the two disagree.
    //
    //   Why the values still sit here as literals: QML needs them at load and
    //   there is no generator yet. Task 0's `build-theme.sh` will emit this
    //   block from `accent.json`; until then the gate does by assertion what
    //   the generator will do by construction.
    //
    //   Why the move mattered at all: `13q11` validates every colour in the
    //   shipped tree against `accent.json` and CANNOT SEE `shell/`. So while
    //   these 28 stops lived only here, the palette document asserted
    //   authority over a palette it did not contain — and rose[6] `#ffb3d9`,
    //   the owner's own colour, scanned as unnamed residue.
    //
    //   ⛔ Editing a stop here recolours the paint. The owner's standing rule
    //   is that the swirls are never touched. Change `accent.json` if a stop
    //   ever legitimately moves, and expect the gate to make you do both.
    readonly property var paintLayers: {
        var ice = theme.keepIceLayer;
        // MAGMA house: magma in one corner, black in the other, they bleed.
        // Same BRIGHT/dark/dark/dark/mid/bright/BRIGHT ladder as glacier.
        //
        // ── TRK-4138 · why stop 6 is not #ffb080 any more ────────────────
        // Owner, 2026-09-14: "The swirls do you think thats the correcte
        // pallete for the swirls on this theme".
        //
        // Measured before answering, the same way the dock icons were:
        // sampled the brightest 8% of the Start menu's swirl core and got
        // RGB 135/100/64 — G/R 0.74, B/R 0.48. That is not the ember stop
        // (G/R 0.47) and it is not the gold stop (B/R 0.24). It is stop 6,
        // #ffb080, almost exactly (G/R 0.69, B/R 0.50), carried down to a
        // third of its brightness by the fluid.
        //
        // And that is the whole problem: #ffb080 is a PALE PEACH, and pale
        // peach dimmed is tan. The blue is what does it — at B/R 0.50 the
        // shadows lift toward grey, so the densest part of the paint, the
        // part the eye actually reads, came out dusty khaki on a theme
        // whose entire idea is molten rock.
        //
        // #ffa85e keeps stop 6 the brightest stop in the ladder (185 vs
        // gold's 179 and ember's 155, so BRIGHT/…/mid/bright/BRIGHT still
        // holds by construction) while dropping B/R to 0.37 and G/R to
        // 0.66. It cannot be made more orange AND stay as bright — red is
        // already at 255 — so the ~9 points of luminance are the price,
        // and the ladder is what says how much of that is affordable.
        // ── TRK-4190 · the planet's own ladder, by owner override ────────
        // Owner, 2026-09-15: "try to get those exact colors from the lava
        // planet those colors wouldnt look to bad as the theme they link
        // togther better then the ones we have right now", and, when the
        // standing veto above was quoted back to him: "over ride that old
        // ruling we need to make sure this theme is done correctly and looks
        // great".
        //
        // ⚠ THAT OVERRIDES THE VERBATIM VETO RECORDED AT :1181 ("SWIRLS DONT
        //   GET TOUCHED THEY ALWAYS STAY") AND THE STANDING RULE AT :415. It
        //   is his call, made explicitly, and it is written here rather than
        //   quietly applied so the next reader sees the veto was lifted and
        //   not forgotten.
        //
        // He is right that they link together better, and there is a
        // measurable reason. Sampled every pixel of hypr/walls/
        // suxyn-magma-world.png with v>0.45 s>0.55 in the red sector --
        // 106,797 px, 4.64% of the image -- and bucketed by value, the lava
        // is a SINGLE COHERENT LINE: saturation pinned 0.82-0.84 across the
        // whole range while hue climbs with brightness, +4.8° at the dark end
        // to +24.5° at the core. That is what real molten rock does, and it
        // is why the six bands read as one material.
        //
        //   P1 #781d15  +4.8°  P2 #8b2318  +5.7°  P3 #a52d1c  +7.4°
        //   P4 #be3a1f +10.2°  P5 #d84e22 +14.5°  P6 #f47d2b +24.5°
        //
        // The ladder it replaced did not sit on that line. Stop 0 was gold at
        // +34.8° and stop 6 peach at +27.6° s0.63, both ABOVE the lava's hue
        // range and under its saturation, while stop 2 was at -20° -- the
        // PURPLE side of red, in a theme whose whole rule is no purple.
        //
        // Stops 0, 5 and 6 are now literal measured planet hexes. The three
        // dark stops and the mid have no counterpart in the sample (the
        // planet has no pixels that dark that are still lava) so they are
        // extended DOWN THE SAME LINE -- hue 3.5-4.2°, sat 0.83 -- at each
        // stop's EXISTING value, so the ladder's shape moves not at all and
        // only its hue does.
        //
        // The BRIGHT/dark/dark/dark/mid/bright/BRIGHT shape is preserved and
        // was checked by number, because TRK-4138 below paid for that lesson:
        //   stop 6 is still strictly the brightest — 144.4 vs stop 0's 104.2
        //   and stop 5's 84.1, against mid 34.1 and darks 10.1/3.7/1.9.
        // The whole ladder is dimmer than it was (peak 144.4, was 181.2).
        // That is the price of the planet's saturation — at s0.83 the green
        // channel simply is not there to carry luminance — and it is the same
        // trade TRK-4138 describes one paragraph down, taken further on
        // purpose this time.
        //
        // This is also the answer to "but i want them by layered glass":
        // NOTHING IN THE GLASS MATERIAL NEEDED EDITING. `glassFilament` at
        // :1215 says it outright -- "THERE IS NO FILAMENT COLOUR HERE, ON
        // PURPOSE. The filament's colour is the field's colour at the sampled
        // point -- `rampAt()` of whichever paint layer is active". The glass
        // reads this array, so the layered glass wears the planet by
        // construction, and so do the sweep and the wallpaper field.
        // ⚠ INDEX ORDER IS LOAD-BEARING AND IS NOT FREE TO PERMUTE. Owner:
        //   "i dont want to lose the plum look unless we can do it without
        //   losing the plum theme". `magma[0]` and `magma[5]` -- and ONLY
        //   those two -- are read 46 times across 31 files that run under
        //   BOTH looks, because of the thesis at :511: glacier for what
        //   things ARE, magma for what MATTERS. So those two slots get the
        //   planet's BRIGHTEST exact stops, P6 and P5. A first pass put the
        //   dimmer P5/P4 there and drove `magma[5]` to 3.16:1 on the magma
        //   ground -- 0.16 above the floor SetButton.qml:89 sets. Measured
        //   again after the reorder: magma[0] 6.47:1 MAGMA / 7.56:1 ICE,
        //   magma[5] 4.17:1 / 4.87:1.
        //   Stop 6 is paint-only, so it is the one value here that is NOT a
        //   literal sample: the planet's line extrapolated to full value, to
        //   keep "stop 6 is strictly brightest" true (154.1 vs 144.4).
        //
        // THE PLUM LOOK IS NOT IN THIS ARRAY AND DOES NOT MOVE. Plum is
        // painted by `plum`/`plumGlow`/`plumBody`/`plumDeep`/`plumHaze` and
        // `iceLayer`, none of which this touches; the `rose` ladder has zero
        // consumers in the tree and is not what paints it either. What DOES
        // change under ICE is the HOT accent, which was already orange
        // (#f7a83b/#ff7847) and is now the planet's orange. Verified by
        // pixel diff, both looks, and recorded in the commit.
        var mag = ["#f47d2b", "#0a0202", "#050101", "#1a0604", "#58140f", "#d84e22", "#ff872e"];
        return {
            "rose":    ["#20BBED", "#064f95", "#1e03ad", "#5F2EA8", "#8A3AC8", "#F0B4FF", "#ffb3d9"],
            "magma":   mag,
            "glacier": theme.lookMagma ? mag : ice,
            "violet":  ["#b06cff", "#2a1157", "#3b0f6e", "#55127a", "#a63fa1", "#ed9bf7", "#f3d1ff"]
        };
    }

    // ── THE ANALYSER'S COLOUR — TRK-3717 ────────────────────────────────
    // ⚠ THIS BLOCK HELD A FULL 13-STOP RAINBOW AND THE OWNER WITHDREW IT.
    // He asked for it, saw it built at 384 columns, and moved off it
    // (2026-09-02):
    //
    //   "the one that worked can you make it that pal color and do the tips
    //    magna"
    //
    // The rainbow is NOT kept behind a setting. It was one instruction, it
    // was answered, and it was replaced by another — a switch would be this
    // file carrying a ruling that is no longer the ruling, which is the
    // shape that turns a token into a lock (AGENTS.md, `13vd`).
    //
    // ══ WHAT THIS IS, AND WHY IT IS THE BUILD'S OWN THESIS ══════════════
    // The rainbow was the exception. This is the rule: **glacier for what
    // things ARE, magma for what MATTERS**. On a spectrum the column is what
    // the music IS and the TIP is what matters — the reach of the hit — so
    // the thesis maps onto this surface with no interpretation needed.
    //
    // ⚠ AND IT IS A HUE AND TEMPERATURE CONTRAST, NOT A LUMINANCE ONE.
    // Said explicitly because the rainbow's first draft solved every hue for
    // the SAME luminance, measured 4.00–4.04:1 straight across, and looked
    // like mud. Do not equalise these: `#ff7847` is L 0.3515 against a body
    // at L 0.7307–0.9502, and that gap is the point. Ice reads cold and
    // recessive, the tip reads hot and forward, and neither is doing the
    // other's job.
    //
    // ══ THE BODY · PALE GLACIER ═════════════════════════════════════════
    // The light end of the ramp, and the same pale the showcase page and the
    // lock card use: `glacier[5]` → `glacier[6]`, interpolated across the
    // frequency axis so the field has depth without having a hue. The
    // deeper pale sits at the KICK and the near-white at the AIR — the low
    // columns are the tall ones, so this is also what gives the magma tip
    // its strongest ground.
    //
    // Measured on the bar's real bed (`shelfDeep` α0.34 over the darkest
    // 32×8 tile of the 38 shipped wallpapers, rgb(1,3,3), L 0.000782):
    //
    //   #F2B5FF  glacier[5]  L 0.7307  15.37:1   the kick
    //   #FAF6FF  glacier[6]  L 0.9502  19.70:1   the air
    //
    // ══ THE TIP · MAGMA ═════════════════════════════════════════════════
    // `magma[5]`, the hot rung. 7.91:1 on the same bed — but the bed is NOT
    // the composite that matters for this one, because a tip sits ON the
    // column rather than on the wallpaper. Against its own ground it is a
    // 1.94:1 luminance step at the kick and 2.53:1 at the air, which is
    // deliberately LOW: a tip that out-contrasted its body on luminance as
    // well as hue would read as a separate object floating over the field
    // instead of as the end of the column. The temperature does the work.
    //
    // ⚠ AND THE ACCENT RULE IS CHECKED, NOT ASSUMED. "The accent appears in
    // at most two places on a surface" is what this build runs on, and 384
    // tips is a lot of places. What stops it reading as a band is that a tip
    // is 2 px of a column whose mean drawn height is ~44 px: measured share
    // of lit area is in measure-spectrum-colour.py and reported in the
    // ledger. If that number ever climbs, the tip height is the lever.
    // TRK-4194: the air was "#FAF6FF", a near-white ICE. Under the owner's
    // spec the top of the analyser is Core Text cream, not glacier.
    readonly property var spectrumBody: mxBleed ? [sbWhite, sbWhite] : lookMagma ? [
        // TRK-4202: was #58100f, contrast 1.36 against the bar's deepest
        // ground -- the same defect as the ramp floor below, on the token
        // that colours the KICK. The loudest moment in the field was its
        // least visible one. Lifted to the ramp's new floor family so the
        // two agree; 2.40 against the ground, and it is still unmistakably
        // the dark end of the body against the cream at the other stop.
        "#913114",  // magma dark, lifted — the kick
        "#fff8f5"   // Core Text cream — the air
    ] : [
        // polish-1207 M: glacier[5] is #F2B5FF — an ORCHID PINK, and it colours the KICK, so the loudest
        // moment of the visualiser was the pinkest thing on the bar. Moved onto the ice ladder at the same
        // lightness, so the kick keeps its weight against the air stop and the TRK-4202 contrast floor holds.
        "#B8B5BC",  // 12-10 9:42: pearl — the kick
        "#EDE3D1"   // 12-10 9:42: the theme cream — the air
    ]
    // ICE: magma tip on glacier body. MAGMA: ice tip on gold body, so the
    // analyser does not melt into the ember bar.
    readonly property color spectrumTip: mxBleed ? sbWhite : lookMagma ? "#fff8f5" : "#F4F1EC"   // 12-10: the struck beat = apricot (heat)   // polish-1207: was #ff7847 orange - the one warm thing left in the visualiser

    // ── THE FREQUENCY RAMP — TRK-3778 ───────────────────────────────────
    // ⚠ THIS SUPERSEDES THE BODY GRADIENT ABOVE FOR THE FIELD'S HUE, and it
    // is the SECOND time the rainbow has come and gone, so the reasoning is
    // written out rather than assumed.
    //
    // Owner, 2026-09-06, with five reference images: a 31-band 3-D EQ, a
    // segmented LED meter, a perspective dot matrix, a thin-line field with
    // a floor reflection, and a mirrored waveform. EVERY ONE OF THEM ramps
    // its colour across the frequency axis. ⚠ He then said plainly how to
    // read them — *"i was sending those to try and give you a visual of what
    // i was thinking ... just to go off"* — so they are DIRECTION, not
    // specification, and the rainbow in them is direction too. What is
    // adopted is the QUALITY: a rich multi-coloured spread across the
    // frequency axis, in HIS palette, not a literal red-to-violet rainbow. The standing 2026-09-02 ruling
    // ("that pal color and do the tips magna") is NOT deleted and NOT
    // hidden behind a setting — it is SUPERSEDED at the body and KEPT at
    // the tip: the peak markers are still `spectrumTip`, magma, and the
    // pale glacier he approved is still what the top of this ramp is made
    // of (`teal_glow` → `glacier[0]`). What changed is that the other 70%
    // of the field now carries frequency instead of carrying nothing.
    //
    // ══ THE MEASUREMENT THAT DECIDES THE STOPS ══════════════════════════
    // The palette walks a near-continuous hue sweep and it is tempting to
    // ramp straight across it. IT IS NOT CONTINUOUS. Measured over every
    // saturated mid-lightness colour in `theme/accent.json`:
    //
    //   H 33 gold_glow · 16 magma[5] · 349 red_soft · 328 plum_glow ·
    //   293 plum core  · 277 violet_glow · 268 violet[0]
    //        ── 59° HOLE ──
    //   H 209 azure_glow · 195 teal_glow · 191 glacier[0]
    //
    // The only colours this build owns inside that hole are H 226 text_muted,
    // 227 rim_light, 233 bright.blue and 250 indigo_glow — and that interval
    // IS PERIWINKLE, which carries the owner's standing rejection ("yes no
    // purple", TRK-1750). So a full 200° sweep cannot be built from his
    // palette without shipping periwinkle. The sweep is therefore TWO ARCS
    // — 33°→268° warm-to-violet and 209°→191° azure-to-ice, 143° of hue in
    // total — joined by a HARD STEP with no blended stop between them.
    //
    // ⚠ THE HARD STEP IS THE WHOLE POINT AND IT IS MEASURED, NOT ASSERTED.
    // Interpolating azure→violet would put a column at H≈238 — periwinkle —
    // on the screen. With the step width at 0.0002 of the axis, NO column
    // centre can land inside it. And a hard colour boundary is not a defect
    // on this form: a segmented meter is the one instrument that has always
    // had them (the green/amber/red zones of every VU meter ever built), so
    // the step reads as a zone edge rather than as an artefact. Measured: checked at 128, 240, 300 and 384 columns,
    // periwinkle-band (H 222–262) column count is 0 in every case. The
    // checker is `scripts/measure-spectrum-ramp.py` and audit item 31 runs
    // it. If a future stop widens that step, the gate goes red.
    //
    // Every adjacent pair is also inside rule 8's 40° mixing limit
    // (DESIGN_DEPTH_2026-09-06 § 8) — max 34.4°, gold→magma 17.1°,
    // plum→plum-core 34.4° — so every blended column is a legal mix of two
    // neighbours rather than mud. No colour here is invented: all ten stops
    // are existing `accent.json` entries.
    //
    // LOW frequency is WARM and HIGH frequency is COLD, which is the
    // direction all five references use (17 and 20 most plainly), and it
    // puts the pale glacier he approved on the air where it always was.
    // ⚠ REBUILT ON THE GLACIER LADDER, 2026-09-07. The owner put the bar and a
    // widget side by side and said "they dont look anything alike", then chose
    // "match exactly". This ramp was the loudest half of that: a full rainbow
    // — gold, magma, red, plum, violet, azure, teal — painted across a strip
    // that sits directly under a column of near-black glacier widgets.
    //
    // It also carried #B07DE6 and #b06cff, the VIOLET family, which is a
    // rejected colour everywhere else in this build (TRK-1750). The analyser
    // was the last place it survived.
    //
    // One family now, dark at the sub-bass and bright at the air, so the
    // spectrum reads as the same material as everything above it. The struck
    // beat is still `spectrumTip` = magma[5]: magma stays for what MATTERS,
    // which is exactly the one thing on this strip that does.
    //
    // ⚠ ONE REVERT AWAY. The old ten stops are quoted above in the history of
    // this file; nothing else reads this token (only BarSpectrum.qml), so
    // putting the sweep back is a single edit here.
    // ⚠ BRIGHTENED, 2026-09-07. Owner: "we need brighter colors on the
    // visulizer now so youy can see it better" — and he is right, this is a
    // consequence of two changes made minutes earlier. The first pass put the
    // ramp on the glacier ladder starting at glacier[2] #27175F, and the bar
    // then became genuinely see-through, so the bass end was dark paint on a
    // dark sky and simply vanished.
    //
    // Still one family — this stays glacier from end to end, so it reads as
    // the same material as the widgets above it. What changed is that the
    // floor of the ramp is lifted off the ground: the quietest column is now
    // a visible seam colour rather than near-void.
    readonly property var spectrumRamp: mxBleed ? sbWhiteRamp : lookMagma ? [
        // ⚠ THE LOW FOUR ARE LIFTED CLEAR OF THE GROUND ─── owner, TRK-4202 ──
        // "the music visulizer needs to be updated its hard to see we need to
        //  be able to see it perfect and clearly as well"
        //
        // He was describing a measurable fact, not a preference. These four
        // stops used to be #1a0806 / #58100f / #7a1e0c / #a33214, and against
        // the bar's own deepest ground (#140f0d) their WCAG contrast ratios
        // were:
        //
        //     1.02   1.36   1.83   2.74
        //
        // 1.02 is the ratio of a colour to itself. The sub-bass column was
        // being painted in the bar's own material, and the band above it was
        // near enough to make no odds. Bass and low-mid is where nearly all
        // of a track's energy sits, so the majority of the analyser -- the
        // part that moves most -- was drawing at roughly 1:1 against its
        // backdrop. That is the whole of "hard to see".
        //
        // THE ICE RAMP NEVER HAD THIS BUG, and said so out loud: its floor
        // carries the comment "the sub-bass -- lifted clear of the ground",
        // and it sits at 3.37 / 4.46 / 6.50 / 9.71. The instruction was
        // already written down in this file; MAGMA simply never got it. When
        // I de-iced this ramp in TRK-4194 I replaced the top three stops and
        // left the bottom four alone, so the lift was exactly the property
        // that got dropped in translation.
        //
        // This is also the same shape as TRK-4198 one surface over: warm data
        // drawn on warm ground of the same luminance is one colour with a
        // texture. There the fix was to cool the ground; here the ground is
        // the bar itself and must not move, so the DATA lifts instead.
        //
        // Solved rather than eyeballed. Hue walks 14 -> 20 degrees so the low
        // end still reads as heat climbing toward the flow rather than as a
        // separate colour, and each value was searched for the luminance that
        // hits a target ratio, with the constraint that the ladder stay
        // monotonic INTO #ff4500. Achieved: 2.40 / 3.15 / 4.00 / 4.85, versus
        // 5.53 for the Active Flow stop above them.
        //
        // ⚠ #ff4500, #ffa500 and #fff8f5 ARE NOT TOUCHED. They are the
        // owner's named Active Flow and Core Text; the floor was the defect,
        // not the ceiling.
        // ── TRK-4205 · THE HUE ARC WIDENED — "bad ass to the core" ──────────
        // Owner sent five reference images of neon visualisers and asked,
        // plainly: "id love this instead of what we got now ... i only wanna
        // do any of these if we can achivive one of these looks because
        // again i dont wanna waste any time on something i wont get".
        //
        // I told him honestly that three of the five (a 3D wave mesh, peaks
        // reflected on piano keys, a volumetric particle cloud) are AI art
        // and NOT achievable in an 84 px strip — perspective depth cannot
        // read at that height and I will not promise it. What every one of
        // the five DOES share, and what is entirely achievable here, is a
        // field of DISTINCT COLOUR ZONES rather than one hue getting
        // brighter. That is this change, and it needed no new shader: the
        // ramp was always frequency-indexed across ten stops, so the
        // mechanism for a full hue arc has been sitting here unused.
        //
        // It is also the SAME note he gave for the MAGMA theme as a whole:
        // "break up the current 'single-color blend' look by enforcing high
        // contrast, distinct visual zones, and a clear hierarchy. Do not let
        // the elements blend into a uniform reddish-orange." The old arm did
        // exactly what he objected to — #913114 → #fff8f5 was one ember
        // getting hotter for all ten stops.
        //
        // ⚠ TRK-4202'S LEGIBILITY WORK IS PRESERVED, AND MEASURED, NOT HOPED.
        // Every stop below was checked against the bar's own ground #140f0d
        // and clears the 2.40 contrast floor that TRK-4202 established, with
        // luminance still MONOTONIC so the field continues to read as a
        // meter rather than as noise.
        //
        // ── TRK-4206 · THE BASS VIOLET IS OUT. IT WAS NEVER OURS TO ADD ────
        // TRK-4205 (above) widened the arc by running the bass end through
        // plum #8d286e (hue 318 degrees) and #9c2352 (337 degrees). The owner
        // looked at the result on his own bar and said the visualiser "dosent
        // go right with it". He is right, and the reason was already written
        // down in this file at the `amber` block: asked directly on
        // 2026-08-22 whether to keep a purple key accent, he answered "yes no
        // purple", and that entry closes with DO NOT RE-ADD THEM WITHOUT A
        // NEWER RULING. TRK-4205 had no newer ruling. It had an inference —
        // that "distinct colour zones" licensed any hue that made zones — and
        // it spent that inference on the one hue the build had already ruled
        // out. A standing rule is not a default to be argued past.
        //
        // WHAT REPLACES IT IS NOT INVENTED EITHER. In the same breath the
        // owner pointed at the restored lava planet — the MAGMA wallpaper
        // `suxyn-magma-world.png` — and said "those are the colors i wanted
        // through this theme". So the bass end is now MEASURED OFF THAT
        // PLANET, using this file's own documented sampler (the `v>0.45
        // s>0.55` red-sector filter at ~:525, bucketed by value). Its ladder:
        //
        //     P1 #7b1e15   5.3 deg   P4 #c53e20  11.2 deg
        //     P2 #91261a   6.4 deg   P5 #e05825  16.5 deg
        //     P3 #a9301e   8.0 deg   P6 #f88c2b  28.6 deg
        //
        // Saturation is locked at 0.83 the whole way up and the hue WALKS.
        // That is the proof TRK-4205 needed and never had: the owner's own
        // reference art makes "distinct visual zones" out of a 33-degree arc
        // INSIDE the red sector. Purple was never required to satisfy his
        // note — the planet does it with heat alone.
        //
        // The join is the part worth keeping: planet P5 measures 16.5 degrees
        // and his named #ff4500 is 16.2. The wallpaper's own ladder runs
        // STRAIGHT INTO the Active Flow token. The bass end and the flow stop
        // are the same fire at different depths, which is what the old
        // violet-to-orange arm could never claim.
        //
        // Solved, not picked. P1 lands at 1.87 contrast — under the floor —
        // so stops 1-4 hold the planet's hue and saturation while VALUE is
        // searched for a geometric luminance spread from the 2.40 floor up to
        // #ff4500's 0.2552 (ratio 1.325). Deriving each stop from the
        // planet's own value instead was tried first and REJECTED: it pinned
        // stops 1 and 2 both at the floor, putting luminance backwards
        // (0.0833 then 0.0824) and breaking the meter.
        //
        // His own named MAGMA tokens survive untouched and in their roles:
        // #ff4500 "Active Flow — molten neon orange", #ffa500 "glowing lava
        // yellow", #fff8f5 "Core Text cream".
        "#9a261a",  // sub-bass — planet P1 crust.  5.6 deg  contrast 2.42
        "#ae2e1f",  //            planet P2         6.3 deg  contrast 2.91
        "#c23823",  //            planet P3         7.9 deg  contrast 3.52
        "#d94523",  //            planet P4        11.2 deg  contrast 4.37
        "#ff4500",  // Active Flow — molten neon orange       contrast 5.53
        "#ff7a2b",
        "#ffa500",  // Active Flow — glowing lava yellow
        "#ffc46b",
        "#ffd8a8",  // hot cream
        "#fff8f5"   // Core Text cream — catch-light
    ] : [
        // TRK-4205 — the same widening, in ICE's own vocabulary. ICE is
        // "glacier cyan + plum", and the plum half has never appeared on
        // this surface: the old arm ran #3a6b95 → #FAF6FF, ten stops of one
        // blue getting paler. The bass end now carries the theme's OWN plum
        // and arcs violet → indigo → blue → glacier → mint → air.
        // Same measurement gate as the magma arm: every stop >= 2.40
        // against #140f0d, luminance monotonic. glacier[0] #4DE8FF keeps its
        // seat at stop 6.
        //
        // ── TRK-4206 · IT SAID PLUM AND IT SHIPPED INDIGO ───────────────────
        // The paragraph above is right about the INTENT and wrong about the
        // COLOUR, and the gap went unread for a whole release. "The bass end
        // now carries the theme's OWN plum" — but what it shipped was
        // #5e3aa9 / #5e37b4 / #5646c8, measuring 259.5, 258.7 and 247.4
        // degrees. That is indigo. This theme's plum is defined forty lines
        // up and sits at 327.9 degrees (`plum` #AA50D0, `plumBody` #8A3AC8,
        // `plumDeep` #630e3c). The ramp missed its own token by sixty-eight
        // degrees while naming it in the comment.
        //
        // That is the same class of defect the `plumBody` note at ~:233
        // warns about — a named colour that means one thing in the palette
        // and another on the surface — and it is why the MAGMA arm of this
        // same commit had to be rebuilt too: the owner looked at that one on
        // his bar and said it "dosent go right with it".
        //
        // So the bass now uses the ACTUAL tokens. #961d64 is `plumBody`
        // solved upward: plumBody itself measures 2.11 against #140f0d and
        // fails TRK-4202's floor, so value was raised at FIXED HUE until it
        // cleared, landing at 324.8 degrees — plum's own hue, kept. From
        // there the arc opens through magenta and violet into the existing
        // glacier blues, which were correct and are untouched.
        //
        // The two halves named in the theme's own description now both
        // appear, in the right order, at the right hues: plum at the floor,
        // glacier at the ceiling.
        "#2A2830",  // sub-bass — plumBody, solved to the floor  contrast 2.41
        "#3A373F",  //            plum opening toward violet     contrast 2.82
        "#4E4B53",  //            violet, the bridge to blue     contrast 3.37
        "#6A666E",  //                                        contrast 4.06
        "#8E8B92",  //                                        contrast 6.48
        "#B8B5BC",  //                                        contrast 10.33
        "#CFCCD3",  // glacier[0]   accent-interactive        contrast 13.49
        "#E4E2E6",  //                                        contrast 14.95
        "#EDE3D1",  //                                        contrast 16.56
        "#F4F1EC"   // 12-10 theme: plum -> mauve -> graphite -> platinum -> off-white -> cream (was teal/cyan) · accent-peak, the catch-light · the air contrast 18.23
    ]
    // Positions on the frequency axis, 0 = lowest band, 1 = highest. The
    // 0.7300 → 0.7302 pair IS the step; do not widen it (see above).
    readonly property var spectrumRampU: [
        0.0000, 0.1400, 0.2900, 0.4400, 0.5700,
        0.6900, 0.7300, 0.7302, 0.8700, 1.0000
    ]

    // ── THE LED CELL — TRK-3778, reference 18 ───────────────────────────
    // The segmented meter is the one reference form that survives an 84 px
    // bar (the 31-band plinth needs a label row, the dot matrix needs a
    // perspective floor, and both spend height this surface does not have).
    // Pitch and ink are PIXELS, not fractions, so the cell keeps its size
    // if `chromeH` ever moves: 6 px of pitch with 4.2 px lit leaves a 1.8 px
    // dark seam, which is the reference's own ~2:1 ink:gap at this scale,
    // and gives 7 cells above the spine and 6 below at chromeH 84.
    readonly property real spectrumCellPx: 6.0
    // TRK-4202: 0.70 → 0.80. The vertical half of the legibility fix; see
    // the long note on `cfg.z` in BarSpectrum.qml for the arithmetic. At 6 px
    // pitch this moves the lit cell from 4.2 px to 4.8 px and leaves a 1.2 px
    // dark seam, which is still a visible seam at this scale — the segmented
    // reading survives, it is simply no longer mostly air.
    readonly property real spectrumCellInk: 0.80   // of the pitch
    // The lower half is a REFLECTION, not a second meter: dimmer, and it
    // fades with distance from the seam (references 18, 19 and 20 all do
    // this; 21 does not, and 21 is the one that reads as a graph).
    readonly property real spectrumReflect: 0.42

    // ── HOW MUCH OF THE COLUMN THE TIP OWNS — TRK-3717, round 2 ────────
    // ⚠ THIS WAS A FLAT 2 px AND THE OWNER OVERRULED IT LIVE, watching real
    // audio on his own machine (2026-09-02):
    //
    //   "add more orang at the tip and each pilliar different lengths or the
    //    orange or magma i mena"
    //
    // Two things, and the second is the one that matters: MORE magma, and a
    // DIFFERENT amount of it per column. A constant cap draws a uniform
    // stripe across the top of the field, which reads as printed rather than
    // as played.
    //
    // ⚠ AND IT OVERRULES THE ACCENT RULE FOR THIS COMPONENT. "At most two
    // places on a surface" is what this build runs on; he has seen the 4.54%
    // this produced at 2 px and asked for more. The share is still MEASURED
    // and reported (measure-spectrum-colour.py) — it is no longer a ceiling.
    //
    // The tip is a FRACTION OF THE COLUMN'S OWN HEIGHT, so a loud column
    // gets a long hot cap and a quiet one barely any. That is the variation
    // he asked for AND it encodes something true about the audio, which a
    // random length would not. A small deterministic per-column jitter sits
    // on top so no two neighbours land identical; it is computed ONCE when
    // the column count changes, never per frame.
    readonly property real spectrumTipFrac: 0.34   // of the column's height
    readonly property real spectrumTipJitter: 0.40 // ±, deterministic per column
    readonly property int spectrumTipMinH: 2       // a floor-height column still caps

    // The body of a column. ⚠ NOT a gradient. The first attempt gave every
    // bar a three-stop vertical glaze, which was the right call at a 20.4 px
    // bar and is invisible at 3 px — and a Gradient is a texture per
    // delegate, which is the single most expensive thing you can give 384 of
    // them. Flat fill, one magma cap. See BarSpectrum.qml § THE MATERIAL.
    readonly property real spectrumBaseAlpha: 1.0

    // ── THE CONTROL FAMILY'S SWIRL RAMP — ONE TOKEN, EVERY HOST ─────────
    // `SwirlChip` runs inside TogglePill, SetSwitch, SetChoice, SetButton and
    // SetIceFace. Every one of them binds THIS, and none of them names a ramp
    // of its own.
    //
    // ⚠ THE INDIRECTION IS THE POINT, and it is not ceremony. The drift this
    // project has already paid for is "the bar is rose and the flyout is
    // glacier" — five surfaces that each picked their own paint because each
    // binding named a layer directly. With one token, a control cannot drift
    // from its siblings by editing one file, and re-pointing the whole family
    // is one line rather than five.
    //
    // It also makes the palette decision REVERSIBLE AS A UNIT, which matters
    // while the galaxy-tp ruling is fresh: the swirl MECHANICS and the swirl
    // COLOUR are separate commits precisely so the colour can be backed out
    // without taking the paint out of the controls with it.
    // TRK-3380: repointed at `paintRamp`. It used to name `paintLayers.glacier`
    // directly, which was the exact drift this token was created to prevent —
    // a control binding it would have worn ice while the Line wore plum. No
    // host binds it today (SwirlChip defaults to PaintMood.ramp, TRK-2999), so
    // this is a live token with no live reader; it is kept, and made correct,
    // rather than deleted, because deleting it invites the next control author
    // to name a layer directly and reintroduce "the bar is rose and the flyout
    // is glacier" for the third time.
    readonly property var controlSwirlRamp: theme.paintRamp
    // ── TRK-960 · one ice hue + one purple hue (owner 11:24) ────────────
    // Chrome stays paintLayers.glacier [0]/[5] (`#4DE8FF` / `#F2B5FF`).
    // paintLayers itself is unmoved (13q42 / unread-DND / destroy).
    //
    // What they SEE on tty1 (sky_mode=headliner): Starlight /
    // headliner-still.png — 0% purple, 0% ice, 0% teal (mean Rec.709 0.0003).
    // Session wallpaper file (swaybg / preview wallpaper.json):
    // suxyn-glacier-altitude.png — ice H≈211, **0% purple**, 0% teal.
    // Ice-orchid-horizon is NOT the live wall and is NOT in preview
    // favorites. 11:18 mixed that PNG's orchid into glacier navy, so the
    // filament walked H 214→248→260→268 (stages of different purples).
    //
    // Purple that IS in this session's picker: suxyn-violet-twilight.png
    // (preview favorites, 63.1% purple, cluster H=260.4±8.5). Orchid-horizon
    // cluster mean is H=261.0 — same family, not on screen. Locked H=261
    // (±1° on the 8-bit snaps). Lightness stages only; navy #0c1930 /
    // #213754 no longer sit between purple stops. Teal not added.
    // Ice [0]/[6] kept (owner liked glacier brightness). [1] is glacier
    // ice (brightest-10% of the live wall's ice family), not a purple.
    //
    // Palette violet (H 294 magenta-pink) — retired:
    //   #4DE8FF #18366A #2a1157 #55127a #a63fa1 #ed9bf7 #FAF6FF
    // 11:18 (navy mixed with orchid; H 214/248/260/268):
    //   #4DE8FF #0c1930 #213754 #0e0b21 #1d1233 #644982 #FAF6FF
    // 11:26 (ice + purple H=261 stages):
    //   #4DE8FF #14243c #160d26 #311e53 #624599 #6f50a8 #FAF6FF
    // Pale glacier for the bar / power seam. glacier[5] and [6] are the
    // bright anchors (the pale ice the owner named). glacier[0] teal is
    // not in this ramp — it stays hover light, never dye.
    // ── the ROSE living-paint dye (12-06) · same BRIGHT/dark/dark/dark/mid/bright/BRIGHT ladder as glacier,
    // built from the rose ramp: deep indigo/plum darks so the swirls sit IN the glass, an indigo seam,
    // magenta filaments and a blush peak, so the paint reads as the rose light, not white.
    readonly property var paintRoseLight: [
        keepRosePink,    // BRIGHT: rose #FF4F9E (the owner 3:50 PM "to white or bright": no pale stop anywhere)
        "#170D16",   // dark: plum black    (12-09 the owner: no teal; was #0E2A32 deep ice)
        "#20121C",   // dark: deep plum   (12-09: was #13303A deep ice-teal)
        keepRoseIndigo,  // mid:  cobalt #2F5F9E
        keepRoseCobalt,  // seam: deep cobalt #1E3A5F
        "#C9774A",   // filament: copper glint (12-09: copper fades into cobalt, like the widgets; was roseMagenta)
        iceHi        // peak: ice (was #FF6FAE hot pink at 100 % saturation - the one neon left in the system)
    ]

    // ── the BAR's rose dye (the owner 12-06 ~5 PM: the bar swirls still read "too white") · measured on the live bar:
    // where the full-strength rose dye piles up, the display's exposure curve tops out red and blue and lifts green, so the
    // dense bed came out near-white and, at the bar's 0.40 paint opacity, flat grey (median 90,92,95). The same hues at about
    // half the light: dense paint now saturates to rose/violet instead of white. Bar only; Start and the power menu keep
    // paintRoseLight.
    // polish-1207 G (the owner 12-07: "my swirls' colours don't match the rest of the system ... without changing
    // anything but those colours"). He is right, and this array is why: NOT ONE of its seven stops was ever
    // converted. While the shell moved to Midnight Ink, the bar's dye stayed the pre-Ink rose — #B0306E rose,
    // #260A5E / #521A84 violet, #8E2C9E magenta, #C23A7C rose — at 64 to 100 % saturation, in hues (272, 334)
    // that exist nowhere else in the system any more. It was the last high-chroma thing on the screen.
    // WHAT MOVES: hue and chroma only. The LADDER SHAPE is untouched — bright / dark / dark / mid / seam /
    // filament / peak, and the deliberately lowered lightness from 12-06 5 PM (dense paint piles up and the
    // display's exposure curve tops out near-white, so the bar dye runs darker than paintRoseLight). The swirl
    // physics, density and opacity do not move; only what colour the light is.
    // WHERE THE HUES COME FROM: the same 186-322 arc as the app identity wheel and the glass's own iceLayer —
    // teal into indigo into violet into orchid, ending on ice. So the bar now reads as the same light that is
    // inside the glass and the app tiles, just larger and moving.
    // The owner, 12-07, looking at the first pass: make them ICE — "really clean and crisp so it goes with
    // everything, just the colour, nothing else". So the dye is now the system's OWN ice ladder end to end
    // (the same roseCobalt -> roseIndigo -> roseViolet -> roseMagenta -> rosePink stops Theme.qml already
    // uses everywhere else), not a hue sweep. It also settles the division cleanly: AMBIENT light is ice,
    // app IDENTITY is the hue wheel — so the bar never competes with an app for meaning.
    // Still ladder-shape only: bright / dark / dark / mid / seam / filament / peak, at the lowered lightness
    // the bar needs because dense paint piles up and the display's exposure curve tops out near-white.
    readonly property var paintRoseBar: [
        "#6A4430",   // BRIGHT: bronze, held dark for dense paint   (12-09 the owner: recolour the bar, no teal)
        "#120A10",   // dark:   plum black
        "#1A0E16",   // dark:   deep plum
        "#4A2E22",   // mid:    bronze
        "#2A1A16",   // seam:   deep bronze
        "#B0663E",   // filament: copper thread
        "#D8BE98"    // peak:   champagne
    ]

    readonly property var paintPaleGlacier: [
        paintLayers.glacier[5],  // #F2B5FF pale BRIGHT
        paintLayers.glacier[1],  // dark
        paintLayers.glacier[2],  // dark
        paintLayers.glacier[3],  // dark
        paintLayers.glacier[4],  // mid steel seam
        paintLayers.glacier[5],  // pale filament
        paintLayers.glacier[6]   // #FAF6FF peak
    ]

    // ── the MAGMA living-paint dye · owner: "make it stand out" ─────────
    // paintRamp used to hand the living paint `theme.lookLayer` under MAGMA,
    // and lookLayer IS the raw magma layer whose middle four stops are
    // #0a0202 · #050101 · #1a0604 · #58140f — three of them near-black, a hair
    // off the MAGMA ground itself (voidBase #0d0b0a), the tank the swirl sits
    // in. The dye body had
    // nothing to read against: only the two bright ember ends showed and
    // everything between them sank into the tank, which is exactly the
    // "magma's swirls are too close to the surrounding colour and don't stand
    // out" the owner reported.
    //
    // ICE never had this problem because paintPaleGlacier's dark stops are
    // iceLayer's navies (#18366A · #27175F · #5A3AA0) — dark but CHROMATIC,
    // so the pale-ice body still separates from black. This is that same
    // construction, index for index, over `emberLayer` instead: its middle is
    // the Cooling Rock ladder (#4a2318 · #2b1109 · #6b3320 · #a8492a), warm
    // and clearly lit against the void, and its anchors are the two Active
    // Flow values (#ffa500 lava, #ffd8a8 hot cream) that carry the highlights.
    // Every hex here is emberLayer's — the owner's own molten palette — so
    // nothing is invented and the ember accent tokens do not move; only the
    // swirl dye does, on the Start menu, the bar and the power page alike.
    readonly property var paintEmberGlow: [
        emberLayer[5],  // #ffa500 glowing lava — the bright core
        emberLayer[1],  // #4a2318 cooling rock
        emberLayer[2],  // #2b1109 deeper crust
        emberLayer[3],  // #6b3320 cooling rock raised
        emberLayer[4],  // #a8492a warm mid seam
        emberLayer[5],  // #ffa500 lava filament
        emberLayer[6]   // #ffd8a8 hot cream peak
    ]

    // ── TRK-4161 · the same ladder, for things that must not follow ─────
    // Identical to paintPaleGlacier under ICE and deliberately UNCHANGED
    // under MAGMA, because it is built from iceLayer, which is never
    // remapped (paintLayers.glacier is — Theme.qml:450).
    //
    // paintPaleGlacier is right for the LIVING PAINT: when MAGMA is on the
    // swirls should be molten, and the remap is how that happens. It is
    // wrong for anything that has to depict glacier rather than wear it.
    // Layer lab has a card headed "Glacier — House ice" whose swatch strip
    // read paintPaleGlacier, so under MAGMA it drew seven ember stops:
    // the one control on the page whose job is to show you what glacier
    // looks like, showing you what magma looks like, sitting next to the
    // real Magma card with an identical strip.
    //
    // The hex comments above are the tell, and they are the same tell
    // TRK-4139 found across 25 files — a value named and annotated for the
    // colour it used to be. Those comments are accurate for THIS array.
    readonly property var paintPaleIce: [
        keepIceLayer[5],  // #F2B5FF pale BRIGHT
        keepIceLayer[1],
        keepIceLayer[2],
        keepIceLayer[3],
        keepIceLayer[4],  // mid steel seam
        keepIceLayer[5],  // pale filament
        keepIceLayer[6]   // #FAF6FF peak
    ]

    readonly property var paintGlacierHorizon: [
        paintLayers.glacier[0],  // #4DE8FF ice BRIGHT — TRK-914 floor, H 191
        "#14243c",               // glacier-altitude ice brightest-10% (H 216, lin 0.017)
        "#160d26",               // purple BODY, H 262, lin 0.006 (violet-twilight / orchid mean H 261)
        "#311e53",               // purple MID,  H 262, lin 0.022
        "#624599",               // purple HI,   H 261, lin 0.092
        "#6f50a8",               // purple HI+,  H 261, lin 0.119 (same hue, brighter filament)
        paintLayers.glacier[6]   // #FAF6FF ice peak, H 191
    ]
    // ── TRK-3380 · GLACIER + PLUM, the owner's ruling 2026-08-28 ────────
    // He pointed at the colour on his widget corners and asked for the bar to
    // wear it. It was already in this file: `plumBody` #8A3AC8 IS
    // `glassBorder`, the token that draws that corner. Nothing was invented —
    // this ramp is SEVEN SHIPPED TOKENS and not one new hex.
    //
    // WHY THE H 261 RAMP ABOVE COULD NEVER GET THERE, measured 2026-08-28
    // against six references he supplied (a plum swatch, a colour photo, a
    // fabric panel, matte nails, a carnation, plum silk):
    //   his references   H 306 – 337, clustering 312 – 328
    //   paintGlacierHorizon's purple stops   H 261 – 262, flat
    // A 61° miss at the far end. 261 is blue-violet — periwinkle — and no
    // exposure, bloom or opacity change moves a hue, which is why several
    // passes at "make the swirls plum" all came back reading blue or pink.
    //
    // ICE STAYS, and it works here in a way it did not before. At H 261 the
    // purple sat only 70° off glacier's H 191: too close to read as two
    // colours, so the field integrated toward one blue smear — the same
    // mechanism swirl_splat.frag documents for lightness, arriving through
    // hue. Plum at H 328 is 137° from ice: a genuine complement. Ice is the
    // highlight, plum is the body, and they separate instead of muddying.
    // It also matches this build's own division of labour — accent.json's
    // `_generated._authority` records the owner's 2026-08-19 ruling that
    // chrome is glacier, and plum is what the accent tokens already are
    // (`tokenAccentPinned`, `accentSolidHalo`).
    //
    // ⚠ ICE TAKES ONE BRIGHT ANCHOR, NOT BOTH, and that is the whole
    // correction. `paintGlacierHorizon` puts ice at [0] AND [6] — the two
    // top rungs of the ladder — so the brightest thing in the field was
    // always ice, and the brightest thing is what the eye names the whole
    // surface. That is why the bar read as ice-on-dark whatever the middle
    // stops did. Here [6] is `plumGlow`, so both colours own a bright rung.
    //
    // CANONICALITY, and this is strictly an improvement: every stop below is
    // a hex `theme/accent.json` already contains, so 13q11 sees no new
    // colour. The ramp it replaces carries FIVE Theme-only literals
    // (#14243c #160d26 #311e53 #624599 #6f50a8) that appear nowhere in the
    // palette document — the palette has been asserting authority over a
    // ramp it does not contain since 08-21.
    //
    // The ladder law holds — BRIGHT / dark / dark / dark / mid / bright /
    // BRIGHT — in LINEAR luminance:
    //   0.694 · 0.040 · 0.008 · 0.033 · 0.067 · 0.111 · 0.264
    //
    // `paintGlacierHorizon` is left defined directly above, untouched, so
    // this is one line to revert.
    // ── TRK-3397 · THE PURPLE JOINS THE PLUM · owner 2026-08-28 ─────────
    // He sent a purple-hair reference with "need to be what we got but with
    // this colour as well", plus a plum satin dress. Measured:
    //     satin dress   H 325  S 57%  L 14%   → already the plum family
    //     purple hair   H 293  S 35%  L 19%   → NOT in the plum family
    //
    // H 293 sits between this build's `violet` tokens (H 277) and its `plum`
    // tokens (H 328), and the honest reading of "as well" is that he wants
    // both present rather than a third hue splitting the difference. A ramp
    // is the one place where that is free: the fluid ADVECTS the stops into
    // each other, so violet folded through plum produces the intermediate
    // purples continuously — including his 293 — without any stop having to
    // BE 293. Picking a single midpoint hex would have given one flat purple
    // and lost both parents.
    //
    // So the two families INTERLEAVE through the dark rungs: violet, plum,
    // violet, then plum carries the mid and bright. That ordering is
    // deliberate — adjacent stops are what the sweep blends between, so
    // alternating them puts a violet↔plum transition at every segment
    // boundary rather than one seam in the middle.
    //
    // Still not one invented hex: `violetDeep` and `violet` are shipped
    // tokens, same as the plum family and the glacier anchor.
    //
    // Ladder in linear luminance — BRIGHT / dark / dark / dark / mid /
    // bright / BRIGHT still holds, and rungs 3→6 stay monotonic:
    //   0.694 · 0.010 · 0.008 · 0.039 · 0.067 · 0.111 · 0.264
    //
    // `glacier[1]` came out to make room. It was the second ice stop, and
    // with ice already holding [0] the field did not need a second cold rung
    // competing with the purples for the dark end.
    readonly property var paintPlumHorizon: [
        paintLayers.glacier[0],  // #4DE8FF ice BRIGHT  — H 191, lin 0.694
        violetDeep,              // #2A0C4A violet dark — H 277, lin 0.010
        plumHaze,                // #1E0A2E plum BODY   — H 328, lin 0.008
        violet,                  // #5F2EA8 violet dark — H 277, lin 0.039
        plumBody,                // #8A3AC8 plum MID    — H 328, lin 0.067 · = glassBorder
        plum,                    // #AA50D0 plum brt    — H 328, lin 0.111 · = tokenAccentPinned
        plumGlow                 // #F0B4FF plum BRIGHT — H 328, lin 0.264 · = accentSolidHalo
    ]
    // Magma analogue of paintPlumHorizon. Same 7-stop ladder: BRIGHT /
    // dark / dark / dark / mid / bright / BRIGHT. Warm end is magma[4]
    // #a33214 (lookWidgetBorder) then magma[5] #ff7847. No plum.
    readonly property var paintMagmaHorizon: [
        "#f7a83b",
        "#0a0404",
        "#050203",
        "#1a0806",
        "#58100f",
        "#ff7847",
        "#ffb080"
    ]
    // ── TWO VIOLET STOPS, AND THE TARGET IS MEASURED OFF THE BAR ────────
    // ⚠ THIS WAS CUT TO ONE VIOLET STOP AND PUT BACK. The reason is worth
    // recording, because the mistake was a judgement made without a number.
    //
    // The two-violet ramp rendered a field measuring H 293 with the hue
    // split 71% violet to 29% plum. That was read as "the purple has taken
    // over the surface it was meant to visit" and cut back to one stop — on
    // taste, against no target.
    //
    // Then the owner said the colour he wants is the one already in the
    // BOTTOM BAR'S CORNERS, visible where the paint fades out. Measured off
    // his live screen, 2026-08-28:
    //
    //     far left corner    H 287  S 35%  L 6%   ~#130a15
    //     far right corner   H 302  S 45%  L 7%   ~#190a19
    //     left 140 px        H 305  S 43%  L 5%
    //     → the chrome's own purple, H ~293, S ~40%, L ~6%
    //
    // Which is the same colour measured hours earlier off his widget
    // corners (H 290 S 37% L 7%) and the same as the purple-hair reference
    // (H 293). Three independent sources, one answer — and the ramp that
    // hit it was the two-violet one that got cut for looking wrong.
    //
    // So it is back, and the earlier reasoning is left below as the record
    // of why it was removed, because that reasoning is not wrong about the
    // MECHANISM — it is wrong about the target:
    //
    //   "Both violet stops (L 14% and L 28%) are LIGHTER than plumHaze
    //    (L 10%), so they carry more of the field's light, and light is
    //    what the eye counts. Two of them also put a violet on both sides
    //    of the plum body, so every blend runs through violet on the way in
    //    and on the way out."
    //
    // All true. It is exactly how the ramp reaches H 293 instead of H 321,
    // and H 293 is the colour his own chrome draws. The lesson is the one
    // this whole lane keeps re-learning: measure the thing being matched
    // before deciding the render is wrong.
    //
    // Owner 2026-09-10: "the swirls need to be pale glacier". PAINT dye
    // only — shadow modes still read Prefs.swirlMode. glacier[0] #4DE8FF
    // stays banned as dye; paintPaleGlacier already omits it.
    //
    // swirl_preview is a LOOK, not a shipped layer. paintLayers stays four
    // (13q37). Furniture (glass, glacier[0] caustic) does not follow this.
    function paleFromLayer(name) {
        var L = paintLayers[name];
        if (!L || L.length < 7)
            return paintPaleGlacier;
        return [L[5], L[1], L[2], L[3], L[4], L[5], L[6]];
    }
    readonly property var paintPaleWine: [
        "#e8b8c8",
        "#2a0a18",
        "#3a0c22",
        "#5c1838",
        "#8a3060",
        "#e8b8c8",
        "#fceef4"
    ]
    // lookMagma is declared at the top of this file. glacier IS the magma
    // 7-stop when MAGMA is on, so lookLayer is always paintLayers.glacier.
    readonly property var lookLayer: paintLayers.glacier
    // MAGMA hairline is pale glacier (#F2B5FF), not magma[4]. Fills stay ember.
    // 12-09: the edge of app / popup surfaces. lookSeam is glacier[4] (#2E92E8, blue) and showed as a blue rim on
    // panels, menus and controls; in rose those take a graphite-platinum seam measured to the widget cards' edge.
    // (Glass recipe, bar, lock/greeter and the floor scenes keep lookSeam.)
    readonly property color keepUiSeam: rose && !highContrast ? "#3E4249" : lookSeam
    // 12-10 the owner "get rid of that purple/teal ... its everywhere": in rose the seam is graphite. The lock + greeter keep
    // today's exact colour through lockSeam (login/lock are never changed without his OK).
    readonly property color lockSeam: highContrast ? (lookMagma ? "#c98a7a" : "#C8C8C8") : (lookMagma ? "#501f1a" : lookLayer[4])
    readonly property color lookSeam: highContrast ? (lookMagma ? "#c98a7a" : "#C8C8C8") : (lookMagma ? "#501f1a" : (rose ? "#3E4249" : lookLayer[4]))
    // ICE stays 1 px. MAGMA needs 2 or the glacier line vanishes into ember.
    readonly property int lookOutlineW: lookMagma ? 2 : 1
    readonly property color keepLookPale: lookLayer[5]
    readonly property color keepLookPeak: lookLayer[6]
    readonly property color keepLookHot:  rose ? "#E4E2E6" : lookLayer[0]   // 12-09: not cyan
    readonly property color lookDark: lookLayer[1]
    readonly property color lookWidgetBorder: lookMagma ? "#4a2318" : plumBody
    readonly property color lookIce: keepLookHot
    // 12-10 9 AM the owner: "on the bottom bar the edges are a different colour ... too light for this system": in rose the
    // sweep (bar hairlines, pools, rails, sweepAt/driftAt) is DARK plum-orchid instead of teal -> azure -> indigo.
    readonly property var lookSweep: rose ? ["#2C2C31", "#35353B", "#3E4249", "#484A50", "#55575D"]   // 12-10 9:40: neutral graphite - the owner: "get rid of that purple" on edges/lines
                                                          : [sweep0, sweep1, sweep2, sweep3, sweep4]
    readonly property var lookRimSweep: lookMagma ? paintMagmaHorizon : paintPlumHorizon
    function lookStop(i) {
        var s = lookSweep[i];
        var c = (s && s.r !== undefined) ? s : Qt.color(s);
        return Qt.vector4d(c.r, c.g, c.b, 1.0);
    }
    readonly property var paintRamp: {
        // MAGMA dyes the living paint with paintEmberGlow, not the raw
        // lookLayer: the layer's near-black middle stops made the swirls sink
        // into the tank (see paintEmberGlow's header). Every other MAGMA token
        // still reads lookLayer, so only the dye brightens, not the accents.
        if (lookMagma)
            return theme.paintEmberGlow;
        // ROSE (decision #97/#99, the owner 12-06 3:40 PM "make the swirls colors match our theme"):
        // the living paint wears the rose ramp while the Rose material is on. Off = the glacier ladder below.
        if (theme.rose)
            return theme.paintRoseLight;
        var k = Prefs.swirlPreview;
        if (k === "wine")
            return theme.paintPaleWine;
        if (k === "rose" || k === "magma" || k === "violet")
            return theme.paleFromLayer(k);
        return theme.paintPaleGlacier;
    }

    // ══ THE EMBER ANCHOR (WIP-700) · what "warmer" means, once ══════════
    // The owner asked for a paint that runs "warmer under cpu load cooler
    // when idle". `PaintMood.qml` leans the selected layer toward THIS ramp
    // by up to 30% as the machine's load average climbs; at rest the layer
    // is untouched, so idle is simply the layer as shipped.
    //
    // It is NOT a fifth selectable layer and must never appear in
    // `paintLayers` — nothing offers it to the user and gate 13q37 checks
    // that the layer count stays four.
    //
    // Every hex here is already in this build: it is `BorderPulse.qml`'s
    // `heavyStops` — the owner-approved "this machine is working hard"
    // colour that his window borders and pane edges have worn since
    // 2026-08-09 — re-laid on the seven-stop LIGHTNESS LADDER this ramp's
    // law demands (BRIGHT / dark / dark / dark / mid / bright / BRIGHT).
    // Reusing the border's family rather than inventing a hot palette is
    // the point: under load the borders, the pane edges and the paint all
    // move toward the same colour, so the machine reads as one system
    // saying one thing.
    //
    // ⚠ Its shape is load-bearing. The blend is stop-for-stop, so this must
    // stay seven entries and must keep the ladder — a bright stop opposite
    // a dark one would drag the layer's contrast out from under it, which
    // is the "swirls come from alternating lightness" failure
    // swirl_splat.frag documents at length.
    readonly property var paintEmber: [
        "#ff9e6b",   // BRIGHT — heavy's lit coral
        "#5c2a0f",   // dark
        "#3d1608",   // dark
        "#2e0f08",   // dark — heavy's deepest stop
        "#894216",   // mid
        "#e6923f",   // bright — heavy's amber
        "#ffcf9e"    // BRIGHT — heavy's cream highlight
    ]

    // ══ THE SWIRL QUALITY LADDER (WIP-768) ══════════════════════════════
    // Degrade the material, never disable it: every rung still runs the
    // ported solver, the seven-stop ramp and the display pass, so every
    // rung reads as the SAME material.
    //
    // ⚠ SOURCE OF TRUTH is `theme/accent.json` → `_swirl_tiers`. This block
    //   is a MIRROR, exactly as `paintLayers` above is a mirror of
    //   `_paint_layers`, and for the same reason: QML needs the values at
    //   load and there is no generator yet. Gate `13q44` fails the bake if
    //   the two disagree — it does by assertion what task 0's
    //   `build-theme.sh` will later do by construction.
    //
    // Two things are deliberately NOT knobs here, and accent.json records
    // the measurements that ruled them out:
    //   · vorticity confinement and pressure_iterations — dropping them
    //     measured 1.10× cheaper and cost the ramp travel, i.e. the
    //     lightness ladder, i.e. the identity
    //   · a rim sample mask — measured 1.64× where the area said 10×,
    //     because a masked full quad still writes every interior pixel
    //
    // `full` is today's shipped behaviour exactly (60 Hz, dye 224/2304), so
    // installing the ladder changes no surface until something selects
    // another rung.
    readonly property var swirlTiers: ({
        "full":   ({ "step_hz": 60, "dye_short": 224, "dye_cap": 2304, "freeze": false }),
        "high":   ({ "step_hz": 30, "dye_short": 224, "dye_cap": 2304, "freeze": false }),
        "medium": ({ "step_hz": 30, "dye_short": 160, "dye_cap": 1536, "freeze": false }),
        "low":    ({ "step_hz": 15, "dye_short": 112, "dye_cap": 1024, "freeze": false }),
        "floor":  ({ "step_hz": 15, "dye_short": 112, "dye_cap": 1024, "freeze": true })
    })
    readonly property var swirlTierOrder: ["full", "high", "medium", "low", "floor"]
    readonly property string swirlTierDefault: qualityCfg.swirl

    // ══ QUALITY TIERS (other-machines-1212, 2026-12-12) ═════════════════
    // One switch for a slower computer: Prefs.qualityTier (settings `quality_tier`). `full` is every number the
    // shell shipped with, so the tier that a computer without the key gets changes nothing. A tier only changes
    // how often a moving part is drawn and how fine the fog's dye is. Glass, colours, sizes, text and which
    // surfaces exist are the same in all three; nothing here may grow a key that breaks that.
    //   swirl    the rung of `swirlTiers` every Swirl on "auto" starts from (battery still steps down from it)
    //   bar_hz   solver steps a second for the bar's fog; on its vsync cadence a 60 Hz panel gives 60 / 30 / 30
    //   sky_hz   star twinkle redraws a second, a full-screen pass each; 0 = the same stars, still
    //   viz_ms   the music view's clock
    //   sweep    the slow light across the clock crystal
    readonly property var qualityTiers: ({
        "full":     ({ "swirl": "full",   "bar_hz": 72, "sky_hz": 25, "viz_ms": 13, "sweep": true }),
        "balanced": ({ "swirl": "medium", "bar_hz": 40, "sky_hz": 12, "viz_ms": 20, "sweep": true }),
        "light":    ({ "swirl": "low",    "bar_hz": 30, "sky_hz": 0,  "viz_ms": 33, "sweep": false })
    })
    readonly property var qualityCfg: qualityTiers[Prefs.qualityTier]
    // On battery the ladder steps DOWN one rung — the same direction
    // Swirl.qml's `_saving` already moves `alwaysAlive`, not a second
    // policy — which lands on `high` at 30 Hz, COMPLETION_SPEC §3.3's
    // "30 on Saver profile" number exactly.
    readonly property int swirlTierBatteryStepDown: 1

    // ══ THE SURFACE-DENSITY LADDER (requirement 5, 2026-08-24) ══════════
    // How VISIBLE the paint is, graded by what sits on top of it.
    //
    // ⚠ THIS IS NOT `swirlTiers`, AND IT MUST NEVER BE FOLDED INTO IT.
    //   `swirlTiers` above is a COST ladder — step rate, dye resolution,
    //   freeze — and `theme/accent.json`'s `_swirl_tiers._levers_that_work`
    //   is explicit that it is built NOT to cost visibility: "a
    //   half-resolution dye field still renders the full ramp travel, the
    //   near-black ground and the filament silhouettes." A machine that is
    //   short of GPU and a panel that is dense with type are two different
    //   problems and they want two different knobs. Repurposing the cost
    //   ladder for visibility would make a slow laptop's Start menu dimmer,
    //   which is not a thing anybody asked for.
    //
    // ⚠ NOT A MIRROR. Unlike `paintLayers`, `swirlTiers` and `glassField`,
    //   this block has NO counterpart in `theme/accent.json` and must not
    //   grow one by accident — there is nothing for `13q42`/`13q44` to
    //   compare it against. Its source of truth is the four hand-tuned
    //   `Swirl` instances already shipping in this tree, named beside every
    //   rung below. That is deliberate: these are not palette tokens, they
    //   are the settled result of somebody sitting in front of the surface
    //   and turning the knob until it read right. If a rung ever needs a
    //   value that no shipped surface carries, it stops being derived and
    //   the number belongs in `accent.json` first.
    //
    // ⚠ THIS BLOCK DRAWS NOTHING TODAY. It is the definition; applying it
    //   to host surfaces is a separate pass and every existing instance is
    //   deliberately untouched. Every number below is COPIED OUT of a
    //   surface that already carries it, so adopting a rung on the surface
    //   it was derived from is a NUMERICAL no-op — every value it would
    //   assign is either the one that surface already assigns or the
    //   component default it already inherits. That is the check that the
    //   ladder describes this build rather than redesigning it.
    //
    // The axis is CONTENT DENSITY: how much readable material the eye has
    // to pull off the paint. It runs monotonically in `exposure`, which is
    // the gain term in the display pass (`1 - exp(-c * exposure)`), and the
    // shipped surfaces already sort themselves along it cleanly:
    //
    //   content 0.92 → panel 1.75 → channel 2.35 → shelf 4.35
    //
    //   · content — a grid or list of readable items sits ON the paint, so
    //     the paint is a ground and must not compete with type.
    //     Anchor: Launcher.qml's app-grid swirl.
    //   · panel   — large controls, little running text. The paint is a
    //     mood, read past rather than read through.
    //     Anchor: PowerMenu.qml's seam swirl.
    //   · channel — a thin decorative band with nothing on it. Only one
    //     slice of the field is visible, so it needs more punch to read as
    //     light rather than as a tinted edge.
    //     Anchor: Frame.qml's window channel.
    //   · shelf   — a near-transparent chrome surface where the paint IS
    //     the surface and there is no ground behind it at all.
    //     Anchor: Bar.qml's shelf swirl.
    //
    // A value marked "default" is one the anchor does NOT set. It is held
    // at `Swirl.qml`'s component default rather than interpolated, because
    // an invented number is exactly what this ladder exists to stop. Two
    // consequences worth stating so nobody "fixes" them:
    //   · `restOpacity` is NOT monotone. Only `channel` moves it, to 0.78,
    //     for the reason Frame.qml writes out at that line — "a frame that
    //     fades to a whisper stops being a frame" — and it is free, because
    //     the sim has already stopped and the buffers hold a static image.
    //   · `ambientDye` moves only at `shelf` (0.36, Bar.qml, owner 08-20).
    //     It is the resting glow the surface keeps with nothing behind it.
    //
    // DELIBERATELY NOT ON THIS LADDER:
    //   · `sweepLo`/`sweepHi` — the slice of the signature sweep a surface
    //     paints is a function of its SCREEN POSITION, not its density, and
    //     Launcher.qml's is a call to `driftLo()`/`driftHi()` rather than a
    //     constant. Wrong axis; stays per-host.
    //   · `intensity` — the user's Living-paint dial. A host binds it to
    //     `Prefs.swirlIntensity` and the ladder does not get a vote.
    //   · `saturation` and the hue stops — colour is the ramp's business.
    //     No rung here touches a hue. Chrome remains the single glacier
    //     ramp (standing rulings 1 and 2; `TRK-2818` disposition C).
    readonly property var swirlDensity: ({
        "content": ({ "opacity": 0.85, "exposure": 0.92, "bloom": 0.80,
                      "sheen": 0.35, "ambientDye": 0.14, "restOpacity": 0.62 }),
        "panel":   ({ "opacity": 0.90, "exposure": 1.75, "bloom": 1.00,
                      "sheen": 0.35, "ambientDye": 0.14, "restOpacity": 0.62 }),
        "channel": ({ "opacity": 1.00, "exposure": 2.35, "bloom": 1.35,
                      "sheen": 0.35, "ambientDye": 0.14, "restOpacity": 0.78 }),
        "shelf":   ({ "opacity": 1.00, "exposure": 4.35, "bloom": 1.50,
                      "sheen": 0.35, "ambientDye": 0.36, "restOpacity": 0.62 })
    })
    // Sparsest LAST, so the list reads the way the exposure ramp climbs.
    readonly property var swirlDensityOrder: ["content", "panel", "channel", "shelf"]
    // Which surface each rung was read off, so a reader can go and check.
    // A rung whose anchor stops carrying its numbers has stopped being
    // derived and is due a re-read.
    readonly property var swirlDensityAnchor: ({
        "content": "Launcher.qml", "panel":   "PowerMenu.qml",
        "channel": "Frame.qml",    "shelf":   "Bar.qml"
    })
    // A surface with no stated density is a `panel` — the middle rung, and
    // the one whose `bloom`, `sheen`, `ambientDye` and `restOpacity` are
    // all the component defaults, so naming it changes nothing.
    readonly property string swirlDensityDefault: "panel"
    // Look-up helper, so a host writes `Theme.swirlDense("channel").exposure`
    // rather than reaching into the map and getting `undefined` on a typo.
    // An unknown name falls back to the default rung rather than returning
    // nothing — a swirl that renders at the middle rung is a mistake you can
    // see and fix; one that renders with `undefined` gain is a black box.
    function swirlDense(role) {
        const r = swirlDensity[role];
        return r !== undefined ? r : swirlDensity[swirlDensityDefault];
    }

    // ══ THE GLASS MATERIAL — filament + focus sweep (2026-08-17) ═════════
    // The glass direction the owner approved, brought into the build as DATA:
    //   · layer 1, the FILAMENT material — grazing streak, ridge extraction
    //   · layer 2, the FOCUS SWEEP — an intensity-desaturated highlight,
    //     offset by the pane's screen position
    //   · the DECOUPLE — what an unfocused pane keeps
    //
    // ⚠ SOURCE OF TRUTH is `theme/accent.json` → `_glass_material`. This block
    //   is a MIRROR, exactly as `swirlTiers` above mirrors `_swirl_tiers` and
    //   `paintLayers` mirrors `_paint_layers`, and for the same reason: QML
    //   needs the values at load and there is no generator yet. Gate `13q45`
    //   fails the bake if the two disagree.
    //
    // ⚠ THIS BLOCK DRAWS NOTHING. It is the definition; the consuming
    //   surfaces — bar, flyouts, Start menu, buttons, toggles, scrollbars —
    //   are a separate pass and are deliberately untouched. Landing these
    //   numbers changes no pixel, and a reader who sets one and sees nothing
    //   move is seeing the intended behaviour. `Theme.qml` has nine confirmed
    //   instances of a value that was present in the file and had no effect at
    //   runtime, so being explicit about which of the two this is matters.
    //
    // ⚠ NOT ONE SWIRL VALUE MOVES FOR THIS. "SWIRLS DONT GET TOUCHED THEY
    //   ALWAYS STAY" — owner, verbatim, standing veto. `glassField` below does
    //   not redefine the paint; it records the settings at which the EXISTING
    //   field is EVALUATED by a second consumer, so the material and the
    //   wallpaper agree about where the light is. No `_paint_layers` stop, no
    //   `_swirl.mid`/`core` value and no `_swirl._emission` rung changes.
    //
    // The field is EVALUATED FROM SCREEN POSITION, never sampled: Quickshell
    // cannot read the pixels behind a window and every nyxus-* layer has blur
    // off by mandate, so anything needing what is underneath is dead on
    // arrival. Two levels of domain warp is what makes it read as liquid —
    // deleting the second level is what made it stop, once already.
    readonly property var glassField: ({
        "flow": 0.130, "activity": 0.55, "bias": 1.55,
        "crush_floor": 0.022, "crush_lo": 0.30, "crush_hi": 0.92,
        "warp_levels": 2
    })
    // Layer 1. The rim band is PIXELS, not a fraction of the pane — a rim is a
    // physical width, and a fractional band made the expensive call run over
    // the whole face while still being described as rim-only.
    //
    // `ridge` is the extraction and RIDGE ALWAYS, by owner ruling: filaments
    // are where the field CROSSES a level, not where it exceeds one. Plateau
    // fills with colour and buries text, so it is not an equal choice — if it
    // is ever exposed in Settings it sits behind an advanced disclosure. Note
    // the vocabulary trap: the level 0.56 is sometimes called the filament
    // FLOOR and `band_centre` IS that 0.56, but naming the level a floor does
    // not make the extraction one. A floor is the plateau failure; the ridge is
    // a band centred on the same number.
    //
    // THERE IS NO FILAMENT COLOUR HERE, ON PURPOSE. The filament's colour is
    // the field's colour at the sampled point — `rampAt()` of whichever paint
    // layer is active — so it follows rose, magma, glacier and violet with no
    // material edit. If an implementation finds itself picking a filament
    // colour, it has taken a wrong turn.
    readonly property var glassFilament: ({
        "rim_px": 46, "strength": 0.74, "falloff_pow": 2.4,
        "band_centre": 0.56, "band_sigma": 0.055,
        "shoulder_lo": 0.50, "shoulder_hi": 0.17,
        "tangent_compress": 0.34, "pointer_offset": 0.18,
        "early_out": 0.02, "extraction": "ridge"
    })
    // Layer 2. Oscillation, NOT a loop — a unidirectional repeating wipe is
    // the skeleton-loading idiom and would say "busy", not "focused". The
    // screen-position offset is what makes it one light source in the room
    // rather than a decal stamped on every pane: derived from local UV alone,
    // every window catches the highlight in the identical place.
    readonly property var glassSweep: ({
        "motion": "oscillation", "period_ms": 6200, "transition_ms": 150,
        "amp_focused": 0.46, "amp_unfocused": 0.17,
        "band_width": 0.21, "glint_frac": 0.26,
        "screen_offset_local": 0.62, "screen_offset_pane": 1.35,
        "desat_pow": 1.35, "desat_max": 0.78,
        "peak_luminance_clamp": 0.45, "modulates": "seam"
    })
    // THE SWEEP MAY BRIGHTEN A SEAM AND MAY NOT TOUCH A STATE RIM. Ladder A
    // (seams, alpha teal, 1.4.11-exempt) is in the sweep's reach — including
    // `seams.idle`, because a resting interactive control's edge is STILL a
    // seam. Ladder B (state: hover, active, focus-visible — solid, hue-coded,
    // 3:1 floor) is not, or "is this hovered?" becomes a question about the
    // wallpaper.
    readonly property string glassSweepModulates: "seam"

    // ── the highlight · the material's one colour, in one place ──────────
    // The sweep's highlight, as a SINGLE named constant: the highlight is the
    // only colour decision this material contains, so it gets exactly one seam
    // where it is defined rather than a hex repeated into a shader. Everything
    // else derives — the filament is the active swirl layer's own ramp, the
    // seam is the sweep's own value — and gate `13q45` asserts the material
    // declares exactly one colour and that it is this one.
    //
    // `tealGlow` #8BE6FA is the canonical highlight and what the approved
    // mockups render. Measured: 10.4398:1 over the ground #020506, HSV
    // saturation 0.6068 — which clears the 0.18 floor OUTRIGHT, so it needs no
    // exemption and no precedent argument, and there is nothing here for a
    // later reader to re-open.
    //
    // ⚠ ITS LUMINANCE IS THE REAL CONSTRAINT: 0.4860, which is 8.0% OVER
    //   `_tokens.ambient.peak_luminance_max` 0.45, and the intensity
    //   desaturation drives the rendered core further up toward white — so the
    //   rendered peak is far over even though the token is only a little over.
    //   Same class as the #ffb3d9 finding already on record: safe as a glyph or
    //   a 1 px core, unsafe as a bloom colour or any filled area. So the glint
    //   stays a narrow core inside a broad band, and THE CLAMP IS APPLIED IN
    //   THE MATERIAL'S OWN SHADER; the token is not trusted for it, because
    //   `_tokens.ambient._enforcement` records that this number is enforced
    //   nowhere in the tree.
    //
    // ⚠ THE CLAMP IS THIS MATERIAL'S, NOT THE SWIRLS'. The swirl rules require
    //   the field's top 1–3% to go near-white (~0.9), which collides with 0.45
    //   only if you read the clamp as covering the paint. It does not: it
    //   covers the material. The swirls stay untouched under the standing veto.
    //
    // A paler cool highlight was proposed as the study's option C, justified as
    // the colour the build already drew every Crown hairline in. It was not:
    // the Crown is `driftAt()` slices of the live sweep (`Bar.qml`, the
    // `crownLine` stops), so the Crown has no single colour, and the value was
    // in no file in this tree. It was ruled in and then revoked on exactly that
    // ground, so no stop was added — see the note in `accent.json`.
    readonly property color glassSweepHighlight: tealGlow

    // ── the decouple · what an unfocused pane keeps ──────────────────────
    // Unfocused is the MAJORITY state — one window is focused, everything else
    // is not — so it is tuned FIRST and judged ALONE, on its own merits, with
    // the sweep as what focus ADDS rather than what unfocus is missing.
    //
    // These are TWO NAMED STATES, not two points on one axis: `material_kept`
    // is how much of the filament material an unfocused pane retains, `smoke`
    // is the absorption laid over it. 0.78 / 0.84 is the owner's ruling and is
    // settled. (GLASS-SPEC §6 carried smoke at 0.90, having moved it off 0.84
    // once the field was corrected; the owner has since ruled 0.84, so §6 is
    // stale on that one figure. `material_kept` was never in dispute.)
    //
    // `smoke` is absorption by focus — the distinction Hyprland already draws
    // at active/inactive opacity. It is NOT a fourth fill rung.
    readonly property var glassDecouple: ({
        "material_kept": 0.78, "smoke": 0.84
    })

    // The drift as a COLOUR, for the things that cannot take a ramp slice —
    // the bar's Seam and Crown hairlines, which are one pixel of gradient and
    // have to be handed finished colours. Without this they stayed a frozen
    // teal→plum rainbow while every painted surface around them moved, and a
    // static stripe next to a drifting one does not read as restraint; it
    // reads as the thing the owner called "faint colours in the bars".
    function driftAt(off) { return sweepAt(driftCenter(off)); }

    // ── legacy names, repointed ──────────────────────────────────────
    // Kept so nothing breaks mid-refactor. Retire as files are converted.
    readonly property color purple:     violet
    readonly property color purpleGlow: violetGlow
    // ── KEY ACCENT · WITHDRAWN 2026-08-22 (TRK-1463) ────────────────────
    // THE HISTORY, KEPT BECAUSE AN UNEXPLAINED ABSENCE IS WORSE THAN A
    // SUPERSEDED RULE. On 2026-08-22 at 01:30 the owner ruled: "Add some of
    // that purple on key items throughout the build — not heavy, just enough
    // to complete it." Glacier stayed the base and purple marked STATE only —
    // switches/sliders/toggles ON, the chosen option, the checked ground —
    // through `keyAccent: violetGlow` and `keyAccentDeep: violetBody`, which
    // the 08-20 ISO overlay 50c78c60 implements and gate 13s90 asserted.
    //
    // SUPERSEDED THE SAME DAY. Asked directly whether to keep the 01:30
    // state-only key accent or ship the palette of the last baked ISO
    // (87da09fe), the owner answered: "yes no purple." The two tokens are
    // gone, the four ON/chosen sites are back on the bake's own glacier[5],
    // and 13s90 was re-cut in the same commit to assert their ABSENCE
    // instead of their presence. Do not re-add them without a NEWER ruling
    // than 2026-08-22 — and if one comes, migrate 13s90 and 13t80 with it.
    readonly property color amber:      gold
    readonly property color amberGlow:  goldGlow
    readonly property color amberDeep:  goldDeep

    // ── base · deep space ────────────────────────────────────────────
    // The references' ground is #000000–#000007. Ours is a hair off black so
    // the desktop is not a dead void, and no darker than it has to be —
    // every bit of black under an accent is what makes the accent read as
    // emitted rather than painted.
    // ONE GROUND STACK, 2026-08-09 (WIP-239). These three were the pre-rose
    // galaxy grounds (#03040c / #07091a / #0b102a, hue ~233) while every app
    // window sat on _palette_fixed's rose-pinned stack (hue ~197) — so the
    // Start menu and the window under it were two different near-blacks,
    // touching each other on screen all day. Measured CIE76: void ΔE 2.93,
    // surface 8.83, elevated **16.25** — the last is plainly a different
    // colour, and `elevated` is the hover state on BOTH sides, which is the
    // worst possible place for a mismatch.
    //
    // Cause is the one this whole session kept finding: _palette_fixed was
    // hue-pinned to the rose on 2026-08-06 and _swirl._emission.base was not.
    // `_swirl` is Agent B's block and is deliberately NOT edited here — the
    // emission model keeps its own record. What changed is which stack the
    // SHELL reads, and nothing else in shell/ spells these hexes out, so
    // these three lines are the whole fix.
    //
    // The old note on `elevated` still applies to why it is not grey: it was
    // #141a30, a blue-GREY at S 0.58 and the muddiest colour in the build,
    // sitting behind every hover state. Same darkness, real chroma — now the
    // same real chroma as the apps.
    // ══ WARM LIGHT, COOL SHADOW ═══════════════════════════════ TRK-4140 ══
    // Owner, 2026-09-15: "what do you think would make the theme better
    // looking using these layers".
    //
    // The elevation ladder was warm at every rung. Measured R:B under MAGMA:
    //
    //   void_     #0a0404   R10 B4    R/B 2.5   ← deepest
    //   surface   #120605   R18 B5    R/B 3.6
    //   elevated  #1a0806   R26 B6    R/B 4.3   ← raised
    //
    // The instinct was already right — warmth climbs with elevation — but it
    // climbs from warm to warmer, so the ember at the top has nothing to be
    // warm AGAINST. No painter puts a warm shadow under a warm light, and
    // fire in particular lights a cold room: the lava glows, the rock around
    // it stays blue-black night. Warm-on-warm is what integrates to the
    // "too much of the same color" the owner called out.
    //
    // So the bottom rung goes cold and the top two stay lit. void_ is 112
    // uses and elevated is 120, so this is a genuine two-pole system rather
    // than a tint: every recess now reads cool and every raised face reads
    // hot, and the ember gets hotter by simultaneous contrast WITHOUT one
    // more orange pixel on screen.
    //
    // Luminance is held so blacks do not lift: #0a0404 is lum 5.8, #05060b is
    // lum 6.3 — a rounding error to the eye, but B/R goes 0.4 → 2.2.
    //
    // ⚠ ICE is untouched. It is a cold theme end to end; its shadow is
    // already cool and giving it a second cool would flatten it the same way.
    // High contrast rides above the two looks rather than becoming a third
    // look. The base tokens are byte-for-byte the ruled ICE/MAGMA values; the
    // opt-in skin only tightens the foreground/background separation.
    readonly property color voidBase:  lookMagma ? "#0d0b0a" : "#020506"
    readonly property color keepVoid_:     highContrast ? "#000000" : voidBase
    // ── TRK-4206 · THE CRUST SITS ON THE PLANET'S HUE ──────────────────
    // Owner, pointing at the restored `suxyn-magma-world.png` wallpaper:
    // "those are the colors i wanted through this theme". Sampled with this
    // file's own documented filter, the planet's crust band P1 is 5.3 deg.
    // These two grounds were sitting at 17.1 and 16.4 — brown-orange, a full
    // dozen degrees off the art they sit behind, which is exactly the
    // "uniform reddish-orange" blend he has objected to twice.
    //
    // Hue only, and hue is the ONLY thing that moved: saturation is held and
    // value was SEARCHED for equal relative luminance, because this file has
    // already been burned once (see the note at ~:233) by assuming HSV value
    // is luminance. Measured result — surface 0.00803 -> 0.00820, elevated
    // 0.01276 -> 0.01317. Text #fff8f5 keeps 17.18 and 15.83; textDim
    // #9e9592 keeps 6.16 and 5.67. Every AA floor still clears with room.
    // 8-bit quantisation at this darkness is why they land at 8.6 and 10.0
    // rather than exactly 5.3; that is the encoding, not a compromise.
    readonly property color surfaceBase:   lookMagma ? "#1b1514" : "#040b0e"
    readonly property color elevatedBase:  lookMagma ? "#261c1a" : "#08050A"   // 12-10: plum-black (was teal-black #040B0F)   // 12-09 (the owner): a shade darker glass (was #071318), less teal in the ground
    readonly property color keepSurface:       highContrast ? "#030303" : surfaceBase
    readonly property color keepElevated:      highContrast ? "#070707" : elevatedBase

    // ── text ─────────────────────────────────────────────────────────
    //
    // ══ THE TYPE CARRIED ICE INTO MAGMA ══════════════════ TRK-4154 · 09-15 ══
    // Owner, across most of a session: "the layers didnt change everything
    // like it should have ... this still has the plum in widegets flyoputs
    // apps", and later, of the whole build, "its missing something i feel
    // like i just cant name it".
    //
    // These three were absolute constants. Not `lookMagma ? a : b` — flat
    // hexes, read by every label, heading, sentence and note in the build,
    // and all three lean BLUE: #edf1ff is B255 against R237, #a8aecc is
    // frankly blue-violet. Sampled off his own Settings window with MAGMA
    // on: headings #A4ADC8, notes #9DA7C6, title #EDF1FF. Cool, cool, cool.
    //
    // Type is the most abundant thing on any screen in this build. An accent
    // is a few hundred pixels; the text is tens of thousands. So MAGMA was
    // being asked to read as molten while every glyph on it carried a violet
    // cast — which is exactly the "plum that is still everywhere" he kept
    // reporting and no palette change could fix, because nobody had looked
    // at the type. It is not in the widgets. It is in the words.
    //
    // ⚠ LUMINANCE IS HELD EXACTLY, and that is what makes this safe. The
    // MAGMA values were solved for, not picked: same relative luminance to
    // one decimal (241.2 / 208.2 / 174.9), with the blue cast MIRRORED
    // rather than merely removed — R−B goes −18/−31/−36 to +18/+31/+36. So
    // every contrast ratio in the build is unchanged, no accessibility
    // check can move, and nothing can turn out to be unreadable on a surface
    // this was not tested against.
    //
    // ⚠ ICE KEEPS ITS EXACT SHIPPED HEXES. It is a cold theme end to end and
    // its cool type is correct; this is the counterpart it never had.
    readonly property color keepTextBase:      lookMagma ? "#fff8f5" : "#F4EFE8"
    readonly property color textMutedBase: lookMagma ? "#c9c0bc" : "#D3CCC2"
    readonly property color textDimBase:   lookMagma ? "#9e9592" : "#B0A89D"
    readonly property color keepText:          highContrast ? "#ffffff" : keepTextBase
    readonly property color textMuted:     highContrast ? "#f0f0f0" : textMutedBase
    readonly property color keepTextDim:       highContrast ? "#d8d8d8" : textDimBase

    // ── signal ───────────────────────────────────────────────────────
    readonly property color ok:        "#2cf597"
    readonly property color warn:      gold
    readonly property color danger:    "#ff2d55"   // errors ONLY, never focus

    // ── copper (owner-approved weave, 2026-11-30) ────────────────────
    // The one warm THIN accent of the ice look: rims of what is on, the warm end of a
    // gradient or hairline, and heat (GPU, fans, temperatures, a filling disk). Teal and
    // plum stay the structure. Never a fill, never text, never content or scene art.
    readonly property color copper:     rose ? "#8E8B92" : "#D96B3C"   // 12-10 rose: no copper - graphite   // burnt copper: rims, pips, hairline ends
    readonly property color copperGlow: rose ? "#CFCCD3" : "#F2955F"   // the lit end: slider/meter tips, the GPU arc, the power glyph
    readonly property color copperDeep: rose ? "#1A171D" : "#7A3418"   // the cool start of a copper meter fill

    // Calendar category colours (Calendar app, step 3). Look-aware tokens in
    // place of the seven hex literals CalendarApp/calendar-io.py used to carry.
    // Glacier spreads across the cool palette; magma has only a warm palette to
    // draw on, so it separates the categories by lightness and a green/gold
    // outlier rather than by hue alone. Colour is a dot or spine, never a fill.
    readonly property color calGeneral:  tealGlow
    readonly property color calWork:     lookMagma ? "#ff5b3a" : azureGlow
    readonly property color calPersonal: lookMagma ? "#ffa07a" : violetGlow
    readonly property color calHealth:   ok
    readonly property color calBirthday: lookMagma ? "#ff7ab0" : plumGlow
    readonly property color calTravel:   lookMagma ? "#f5d76e" : indigoGlow
    readonly property color calUrgent:   danger
    function calCategoryColor(id) {
        switch (String(id)) {
        case "Work":     return calWork;
        case "Personal": return calPersonal;
        case "Health":   return calHealth;
        case "Birthday": return calBirthday;
        case "Travel":   return calTravel;
        case "Urgent":   return calUrgent;
        default:         return calGeneral;
        }
    }
    // #ff4d6d was the first pick and is on nyxus_palette.FORBIDDEN — the alien
    // build banned it as an off-brand red. Suxyn will want its own palette
    // contract eventually; until then the sanctioned constant is the right
    // answer, and fighting a working drift-guard is not worth the churn.
    // ══ THE SUCCESS FAMILY (TRK-2930) · the build's fourth colour ═══════
    // Owner ruling 2026-08-24: he asked for "one other color as well to mix
    // up with the build" and chose a SUCCESS role — "connected, secure,
    // backed up, done" — FUNCTIONALLY SCOPED LIKE `danger`, not decorative.
    //
    // ⚠ SOURCE OF TRUTH is `theme/accent.json` → `_success`. This block is a
    //   MIRROR, exactly as `paintLayers` mirrors `_paint_layers` and
    //   `swirlTiers` mirrors `_swirl_tiers`, and for the same reason: QML
    //   needs the values at load and there is no generator yet. Keep the two
    //   byte-identical. The full derivation, the role text, the scope and
    //   every contrast ratio live in `accent.json`; they are not duplicated
    //   here, because a second copy of a rule is how rules drift.
    //
    // DERIVED, NOT PICKED. There is no green anywhere in `_paint_layers`, so
    // picking one would have been an invented hue. The build already owns
    // exactly one green and it is canonical, measured and hue-locked: the
    // `_terminal` green COLUMN (WIP-243, 2026-08-09). These three rungs ARE
    // that column, verbatim — `dim.green` / `normal.green` / `bright.green`.
    // No new hex exists anywhere in this change. Same move `paintEmber` made
    // when it took BorderPulse's heavyStops instead of inventing a hot
    // palette, and it means the terminal and the interface say "ok" in
    // literally the same colour. `ok` above is already `stops.body`.
    //
    // MEASURED against `elevated` #071318 (the plate a state mark sits on),
    // floor 3:1 for a non-text UI mark:
    //     dim    #09c36c   H 151.9    8.10:1
    //     body   #2cf597   H 151.9   13.10:1   ← THE MARK
    //     bright #77f9bc   H 151.8   14.40:1
    // Hue spread 0.1°. No collision: magma H 1–35 (gold H 29.8), glacier
    // H 191–227, violet H 261–303. H 152 is unoccupied in this palette.
    //
    // ⚠ A GREEN FILL TAKES DARK TEXT. `text` #edf1ff on `body` is 1.27:1 and
    //   unreadable; `void_` #020506 on `body` is 14.23:1. This is the trap
    //   #8A3AC8 fell into — a rung used in the one role it is wrong for.
    //
    // ⚠ NOT A FIFTH PAINT LAYER. It must never appear in `paintLayers`;
    //   gate 13q37 asserts the layer count stays four. The paint has no
    //   opinion about whether a backup finished.
    //
    // ⚠ THE ROLE IS DEFINED, NOT APPLIED. Nothing in the shell renders
    //   differently because this property exists. Wiring it into controls is
    //   a separate pass and a separate row.
    readonly property var success: ({
        "dim":    "#09c36c",   // resting confirmation — true, but not news
        "body":   "#2cf597",   // THE MARK — connected / secure / done
        "bright": "#77f9bc"    // momentary: the flash into success, and hover
    })


    // ── frosted glass / corner-bleed material ────────────────────────
    // Panel bodies are translucent so Hyprland's layer blur shows through.
    // The blur region itself is rectangular (a layer surface always is), so
    // rounded corners can leave a faint square of blurred wallpaper at each
    // corner. `ignore_alpha = 0.2` in the layerblur shard suppresses it —
    // docs/SHELL_FRAMEWORK_EVALUATION_2026-08-02.md §14.
    //
    // The fill stays dark on purpose. Colour lives in the border and the glow,
    // never behind text — that rule is what will let the reactive paint move
    // under a panel without making labels unreadable.
    // 2026-08-05: retinted to the same cool green-teal as the Shelf, and
    // lightened. A Swell stays MUCH more solid than the bar and that is
    // deliberate, not an inconsistency — the bar is a single thin pane of
    // clear glass, a Swell is a deep volume of it, and deep glass frosts.
    // (The layerblur shard says the same thing from the compositor's side:
    // blur on for the panels, off for `nyxus-bar`.) Both are the same
    // material seen at two thicknesses, which is why they read as related
    // without being the same colour.
    // Dropped again so the Swells read as the SAME material as the bar rather
    // than as dark cards near it — the owner's instruction was that the
    // flyout and the Start menu have to match the bottom bar. They stay a
    // little heavier than the bar's 0.34 for one honest reason: the bar is a
    // thin strip with six labels on it and a Swell is a page of dense text,
    // so the panel is a thicker piece of the same glass. Below about 0.5 with
    // the blur off, body text over a busy desktop stops being readable, which
    // is a worse failure than not matching exactly.
    // 0.44 was tried and reverted, with the screenshot to prove it: a
    // page-sized panel at that alpha with the blur off let you read the text
    // of the editor behind it through the app grid — WIP-19's exact defect,
    // reached from the other direction. These sit as light as they can go
    // while a Swell still covers what is under it.
    // ── TRK-4192 · the brown was the WALLPAPER, not the paint ──────────
    // Owner: "those colors in layers and sections so it evens out the theme
    // not like how it is now all brown do like that black and brown then
    // that red ish orange ect", and before that "or its the brown look".
    //
    // He was right that it reads brown, and the paint ladder could not fix
    // it. FIVE different mag[] ladders were built, applied live and
    // re-measured; whole-screen brown (V .10-.45, S .5-.9) sat at 31.6-33.5%
    // in every single one. The ladder moves it by +-2%. It is not the lever.
    //
    // Bisected the real source by flagging tokens a pure colour and measuring
    // coverage on a live capture: elevated paints 0.3% of the screen, void_
    // 3.0%, surface 0.0%. NONE of them paint the panel bodies. The panels are
    // translucent, so more than half of what reads as "panel" is the blurred
    // wallpaper behind it -- and blurring a black-crust-plus-orange-lava image
    // averages to exactly one colour: brown. A bare desktop with nothing open
    // measures 72.5% black / 16.4% brown and looks strong. The brown only
    // appears where a panel lies OVER the lit planet.
    //
    // So the lever is transmission. Measured inside the launcher panel
    // interior, every capture gated on BOTH the launcher layer existing and
    // the layered wallpaper's -fg.png having actually rendered (an earlier
    // pass was invalidated by exactly that async load and is not counted):
    //     alpha 0.46   brown 64.0%   black 29.2%   mean #22110d
    //     alpha 0.62   brown 58.1%   black 33.9%   mean #21100d
    //     alpha 0.76   brown 52.1%   black 39.1%   mean #1f0f0d
    // A darker tint at 0.62 was also tried (brown 56.4%) and is NOT used --
    // it costs tint identity for less than raising alpha gives.
    //
    // ⚠ This raises alpha, which is the SAFE direction for the tuning the old
    //   comment below records. That tuning was about the LOWER bound: 0.44 was
    //   tried and reverted because body text over a busy desktop stopped being
    //   readable. Going more opaque cannot reproduce that failure. The panel
    //   still reads as glass -- the wallpaper's glow is still visible through
    //   it at the top and edges -- it just no longer reads as a brown wash.
    // ⚠ glassFillStrong is raised with it. If it were left at 0.66 it would
    //   become WEAKER than the base fill and the name would be a lie. 0.85
    //   keeps the same share of the remaining headroom it had before.
    // ⚠ ICE is untouched, both values. This is a MAGMA-only complaint and a
    //   MAGMA-only fix.
    // TRK-4193 raises these again and RE-TINTS them. The owner's rule is
    // "Panel Inversion: The main background panes must be dark (Base Crust).
    // Buttons and text must sit on top of this dark backdrop so they pop out
    // dynamically." At 0.76 over a near-pure-red tint the pane was still more
    // than a fifth wallpaper, and the wallpaper is a lava planet, so the pane
    // kept sampling orange and reading as part of the same wash. The tint is
    // now his Base Crust #0d0b0a (0.051, 0.043, 0.039) -- a CHARCOAL, not a
    // red -- and the alpha is high enough that a pane is a pane.
    readonly property color glassFillBase:   lookMagma
        ? Qt.rgba(0.051, 0.043, 0.039, 0.92)
        : Qt.rgba(0.010, 0.026, 0.040, 0.46)
    readonly property color glassFill:       highContrast
        ? Qt.rgba(0.0, 0.0, 0.0, 0.97)
        : solidify(glassFillBase)           // M-10: Reduce transparency lifts the glass fill too
    readonly property color glassFillStrongBase: lookMagma
        ? Qt.rgba(0.030, 0.025, 0.023, 0.96)
        : Qt.rgba(0.010, 0.026, 0.040, 0.66)
    readonly property color glassFillStrong: highContrast
        ? Qt.rgba(0.0, 0.0, 0.0, 0.99)
        : solidify(glassFillStrongBase)
    // TRK-4196 · THE PANE WASH, and why both of his screenshots were right.
    //
    // Owner, with two shots side by side: "try to use both these looks
    // togrther". The first was the widget column -- warm, a soft amber
    // gradient down the card body. The second was the media card -- crisp,
    // near-black, vivid orange. He wanted the warmth of the first INSIDE the
    // crispness of the second, and the reason they differed was not taste:
    //
    //   MediaCrest.qml:264-266 hardcoded its own three-stop ground as
    //   Qt.rgba(0.006, 0.014, 0.020) -> a COLD BLUE-BLACK, with no `lookMagma`
    //   anywhere near it. I grepped the whole tree for that shape and this was
    //   the only file doing it, which is why only that one card read cold.
    //
    // So the wash becomes a token, and the token knows the look. MAGMA walks
    // smoky obsidian #1a1513 at the head down to Base Crust #0d0b0a at the
    // foot -- warm all the way, but still crust, so the orange on top keeps
    // the pop his second shot has. ICE keeps the exact three values that were
    // hardcoded, to the digit, so nothing about that look moves.
    readonly property color paneTop:  solidify(lookMagma
        ? Qt.rgba(0.102, 0.082, 0.075, 0.94)
        : Qt.rgba(0.006, 0.014, 0.020, 0.94))
    readonly property color paneMid:  solidify(lookMagma
        ? Qt.rgba(0.075, 0.059, 0.053, 0.965)
        : Qt.rgba(0.005, 0.011, 0.017, 0.965))
    readonly property color paneFoot: solidify(lookMagma
        ? Qt.rgba(0.051, 0.043, 0.039, 0.985)
        : Qt.rgba(0.004, 0.008, 0.014, 0.985))

    readonly property color glassScrimBase:  lookMagma
        ? Qt.rgba(0.051, 0.043, 0.039, 0.88)
        : Qt.rgba(0.006, 0.008, 0.035, 0.72)
    readonly property color glassScrim:      highContrast
        ? Qt.rgba(0.0, 0.0, 0.0, 0.95)
        : scrimSolid(glassScrimBase)        // M-10: a scrim stays a dim, but stops showing the windows through it
    // ── THE BORDER IS SOLID, AND IT IS ROSE ──────────────────────────
    // Owner: "the border of whatever were solid then the inside were glass",
    // and separately, the standing rule in § THE RATION below: glass carries,
    // solid signals. A border is not a surface -- it is the line that says
    // where the surface stops -- so it is exactly the thing that should be
    // solid colour.
    //
    // This was `soften(indigo, 0.50)`: indigo at half alpha. Two problems, and
    // the second is the one that shows. It was TRANSLUCENT, so on a dark
    // wallpaper the border faded into whatever was behind it and the pane had
    // no defined edge at all -- the opposite of the reference he described.
    // And it was INDIGO, a generation behind the rose chrome that gtk.css now
    // carries, so a Quickshell panel and a GTK window disagreed about what
    // colour the build is on the one cue you look at first.
    //
    // #8A3AC8 is plumBody, the same hex gtk.css uses for `borders`,
    // `headerbar_border_color` and every divider in the app layer. One rule
    // colour across the whole build.
    //
    // (Said #891654 until 2026-08-12. That was the PRE-correction value; the
    // property at line 96 has read #8A3AC8 since 2026-08-10, and this comment
    // and the one on accentSolidLow were simply never moved with it. A stale
    // comment beside a correct value is how WIP-117 shipped — every later
    // reader had a written reason not to check the one thing that was wrong.)
    readonly property color glassBorder:     mxBleed && !lookMagma ? Qt.rgba(0.23, 0.23, 0.25, 1) : lookWidgetBorder   // T-0185: the widgets' dark edge, not the plum (#9A28E4)
    readonly property color glassGlow:       soften(tealGlow, 0.44)
    readonly property color glassGlowViolet: soften(plumGlow, 0.40)

    readonly property int radius:      18
    readonly property int radiusSm:    12
    readonly property int glowBlur:     30

    // ═════════════════════════════════════════════════════════════════
    //  HORIZON — the design language.
    //  docs/DESIGN_LANGUAGE_HORIZON_2026-08-03.md is the reasoning; this
    //  block is the contract. Nothing in the shell writes its own duration,
    //  easing curve, font size, radius or spacing value. Add a token here.
    // ═════════════════════════════════════════════════════════════════

    // ── the shelf ────────────────────────────────────────────────────
    // The bottom of the screen darkens into this so unboxed content stays
    // legible over any wallpaper. It is a gradient, not a panel: no border,
    // no corners, nothing to see.
    // 2026-08-05 · GLASS. These were 0.97 and 0.74 — effectively opaque — and
    // that is the whole reason the bar never looked like glass. It was not a
    // blur problem: Hyprland's blur is on (size 14, passes 4), the layerblur
    // shard IS loaded, and the surface IS named `nyxus-bar` so the
    // `^(nyxus.*)$` rule matches it. The compositor was dutifully blurring the
    // wallpaper behind a black wall.
    //
    // Blur frosts a TRANSLUCENT surface. This is the same lesson `WIP-19`
    // learned from the opposite end, where the GTK apps set the root window to
    // `transparent` and got a hole instead of frost: alpha 0 is absent, alpha
    // 1 is a wall, and glass lives in between.
    //
    // Kept above the shard's `ignore_alpha 0.2` floor, or the compositor skips
    // the pixel and the frost stops exactly where the bar gets thin.
    //
    // ── revised the same day, to the owner's actual reference ────────────
    // "like looking inside an empty fish tank". That is CLEAR glass, not
    // frosted, and it is a different material: frost hides what is behind it
    // and announces itself by being milky, clear glass hides nothing and
    // announces itself entirely at its EDGES. So the body drops again, and
    // the work moves to the rim — see § GLASS EDGES below and the stack in
    // Bar.qml.
    //
    // The tint is cool and slightly green on purpose. Real glass is green in
    // section — it is why the cut edge of a fish tank, a mirror or a window
    // pane reads teal — and that happens to be where this palette starts, so
    // the material and the sweep agree without being made to.
    readonly property color shelfDeep: lookMagma
        ? Qt.rgba(0.050, 0.016, 0.010, 0.34)
        : Qt.rgba(0.012, 0.032, 0.040, 0.34)
    readonly property color shelfMid:  lookMagma
        ? Qt.rgba(0.042, 0.014, 0.008, 0.20)
        : Qt.rgba(0.010, 0.026, 0.034, 0.20)
    readonly property color shelfNone: lookMagma
        ? Qt.rgba(0.035, 0.010, 0.008, 0.0)
        : Qt.rgba(0.006, 0.008, 0.028, 0.0)
    // The top of the pane, and the reason it needed a token of its own: with
    // the old top-heavy veil removed, the Shelf's own top stop was
    // `shelfNone` — alpha 0 — so the upper third of the bar had NO BODY AT
    // ALL and the wallpaper ran through it at full contrast. Photographed,
    // that does not read as clear glass; it reads as a coloured line drawn on
    // a photograph, which is the exact failure the Lip exists to prevent.
    // A pane of glass is glass all the way up. It is nearly the same tint as
    // `shelfMid`, so the body is close to uniform and the gradient only leans
    // very slightly heavier where it meets the floor.
    // ── THE PAINT GROUND ─────────────────────────────────────────────
    // Added 2026-08-10 (WIP-265), and it exists because of a backdrop, not
    // because of the paint.
    //
    // The bar's Swirl is tuned on the stated principle in Bar.qml's own
    // brightness note: *"opacity lets the dark glass show through between
    // the strands, so the structure has a ground … a uniformly lit field
    // has no filaments however bright it is; contrast is the whole
    // mechanism."* That ground used to be a dark wallpaper seen through
    // clear glass. `LiveWall` put a BRIGHT galaxy there instead, and the
    // paint — unchanged, still running, still at opacity 0.85 — lost the
    // dark it was being bright against. Proved by toggling
    // `livingWallpaper` off for six seconds: the ribbons come straight
    // back, full width, with not one swirl value touched.
    //
    // So the fix is the ground, not the paint. This is a bar-local darkener
    // UNDER the Swirl and OVER the wallpaper. It is deliberately NOT the
    // shared `shelf*` ladder — those are read by six files, and darkening
    // them to solve a bar problem would dim every panel in the build to fix
    // one strip. Transparent at the top so nothing above the paint band
    // changes; it only deepens where the ribbons actually live.
    //
    // ⚠ If `LiveWall` is ever turned off again, this can come back down —
    // it is compensation for a specific backdrop, and it says so here so
    // that the next person does not read it as a taste decision.
    // ── THE SWELL GROUND ─────────────────────────────────────────────
    // The panel-sized twin of the paint ground below, and the reason it has
    // its own numbers rather than reusing § THE SWELL BODY: once the
    // darkening moved UNDER the living paint (WIP-265), it stopped sharing
    // the job with anything. WIP-259's 0.68/0.76/0.82 were measured as a
    // veil lying OVER the paint, where the paint's own dye added to the
    // cover; underneath, it is the only thing between you and the window,
    // so at those values a browser's text still read straight through — I
    // watched it do exactly that, in the flyout, after the move.
    //
    // Denser, and deliberately still short of a wall: the standing rule is
    // that alpha 1 is a wall and a glass value at either end is a bug on
    // sight. These sit where the window is gone but the surface is still
    // something light passes into.
    // ══ THE GROUND WAS THE LEVER, NOT THE LADDER ═════════ TRK-4177 · 09-15 ══
    // Owner, pointing at hypr/walls/suxyn-magma-world.png: "you know the lava
    // planet cant we use like those colors there like a red or darker ornag
    // it all looked good togther".
    //
    // He was right about the destination and wrong about the road, and it took
    // three live preview-and-revert rounds to find that out. Writing down all
    // three so nobody drives down them again:
    //
    //   1 · Respread the MAGMA paint ladder. The planet's biggest luminance
    //       step is 9.6; magma's is 39.8, between mag[4] L20 and mag[0] L60.
    //       Closing that to 14.5 was achievable inside the seven slots. It
    //       changed NOTHING. A pixel diff said 8.37% of the screen moved; the
    //       heatmap showed every one of those pixels was content -- scrolled
    //       terminal text, the clock ticking, lyrics, the beat-reactive border.
    //       Card grounds: #110a08 -> #110a08. Not one value moved.
    //   2 · Lift void_/surface/elevated (L1.7/2.4/3.7). Also nothing. Those
    //       three are not what paints a panel either.
    //   3 · Halve the panel scrim alphas 0.27/0.34/0.48. Moved the cards by
    //       +-2 L* in INCONSISTENT directions -- noise, not signal, because
    //       `panelMid` is covered by the gradient laid over it. BarSeam.qml:290
    //       already says this in as many words -- "THIS gradient was the bar's
    //       real ground, not `panelMid`" -- and Widgets.qml:579 then :596 does
    //       exactly the same thing. I read that comment only after paying for
    //       the lesson a second time.
    //
    // So the ground is HERE, and it is these three stops at alpha 0.84/0.89/
    // 0.93 -- near opaque, which is why nothing upstream of them could ever
    // show through. Measured behind the widget column, the wallpaper only ever
    // contributed 7-16% of what you actually see. 89% of that wallpaper is
    // below L*5 anyway.
    //
    // The fix is therefore the one thing none of the three attempts touched:
    // the scrim's own COLOUR. #0e0403 (L2.5) -> the planet's crust #2a1412
    // (L9.3), carrying its warmth down through mid and foot on the same ramp.
    //
    // ⚠ EVERY ALPHA IS BYTE-FOR-BYTE UNCHANGED, and that is deliberate. The
    // note above records why they are dense -- "at those values a browser's
    // text still read straight through -- I watched it do exactly that". That
    // legibility contract is load-bearing and this change does not touch it.
    //
    // VERIFIED, by looking, on this machine:
    //   · 5 widget surfaces move together, L3.2-3.6 -> L7.4-8.1 (+4 consistent,
    //     against a capture noise floor measured at exactly 0).
    //   · Contrast holds. Worst mark on the new ground is mag[5] #ff7847 at
    //     6.85:1, still more than double the 3:1 floor SetButton.qml:89 sets.
    //     Gold 9.06:1, mag[6] 9.39:1, stateLayer[5] 13.31:1, body type 12.61:1.
    //   · Settings hub, Quick flyout and the widget column opened and eyeballed.
    //   · ICE is PROVABLY untouched -- clock/calendar/weather/note all
    //     byte-identical repo vs edit, both captured after a `house reload`.
    //     (My first ICE run showed a diff. That was the reload itself, not this
    //     edit. Isolating the variable is what turned a false positive honest.)
    //
    // NOT verified: Lock, Greeter, Store, Calculator, TaskView, UsbDock,
    // Station, EmojiPicker and the rest of the 31 files that read this token.
    // They share it, so they move with it, but I did not open them.
    //
    // No stop in the paint ladder was edited, so the swirls are untouched and
    // the standing rule at § the ladder still holds. Same hue family, one
    // ladder, no new accent, no purple.
    // ── TRK-4198 · THE SECOND VOICE: cooled basalt ──────────────────────
    // Owner, sending the widget column back one more time: "i like this
    // color or whatever but i just cant have it all that thats the issue
    // were having we also need more of another color to break it up from
    // lookiing like one color."
    //
    // He is right and this token is why. 31 files draw their card ground
    // from swellGround*, and under MAGMA all three stops were warm browns
    // (#2a1412 -> #1d0f0e), so EVERY card in the build was the same hue as
    // the ember accents printed on top of it. Warm data on a warm ground is
    // one colour with a texture, which is exactly what he keeps seeing.
    //
    // Note what he did NOT ask for: he likes the colour. So the ember is not
    // being reduced anywhere -- the accents, the bars, the active states and
    // the panel glass all stay exactly as they are. What changes is the
    // GROUND UNDERNEATH THEM, and it goes to the other half of his own
    // wallpaper: the lava planet is molten orange sitting in COOLED BASALT,
    // and basalt is a blue-grey. The second colour was already in the
    // picture he picked; it just was not in the theme.
    //
    // This also restores, on purpose this time, the structure the old
    // `void_` note called a "two-pole system": cold recess, hot face, so the
    // ember reads hotter by simultaneous contrast without being touched.
    // TRK-4193 flattened that when it warmed the crust to follow the written
    // spec. The spec said BACKGROUNDS are crust; it did not say every layer
    // had to be, and this is the layer that should not be.
    //
    // Luminance is held to within 0.01 of the old stops at every position,
    // so nothing that passed a contrast check against this ground can fail
    // one now. Only the hue moves: ~8° red -> ~213° basalt.
    readonly property color swellGroundTop:  lookMagma
        ? Qt.rgba(0.075, 0.086, 0.102, 0.84)
        : Qt.rgba(0.016, 0.008, 0.018, 0.84)   // 12-10 plum-black
    readonly property color swellGroundMid:  lookMagma
        ? Qt.rgba(0.059, 0.067, 0.082, 0.89)
        : Qt.rgba(0.013, 0.006, 0.015, 0.89)   // 12-10 plum-black
    readonly property color swellGroundFoot: lookMagma
        ? Qt.rgba(0.043, 0.051, 0.063, 0.93)
        : Qt.rgba(0.010, 0.005, 0.012, 0.93)   // 12-10 plum-black

    readonly property color paintGroundTop:  lookMagma
        ? Qt.rgba(0.040, 0.012, 0.008, 0.00)
        : Qt.rgba(0.004, 0.010, 0.016, 0.00)
    readonly property color paintGroundMid:  lookMagma
        ? Qt.rgba(0.040, 0.012, 0.008, 0.78)
        : Qt.rgba(0.004, 0.010, 0.016, 0.78)
    readonly property color paintGroundFoot: lookMagma
        ? Qt.rgba(0.030, 0.008, 0.006, 0.93)
        : Qt.rgba(0.003, 0.006, 0.012, 0.93)

    readonly property color shelfTop:  lookMagma
        ? Qt.rgba(0.050, 0.016, 0.010, 0.15)
        : Qt.rgba(0.012, 0.032, 0.040, 0.15)

    // ══ THE MATERIAL FORMULA (2026-08-08, owner-directed) ═══════════════
    // The owner, after the first full hardware boot of the rose build:
    //   "I can't have all these different styles going on all at once, it
    //    looks like shit... the glass for the theme needs to mimic the glass
    //    on the bottom bar."
    //
    // He was diagnosing something real and specific. The bar is a GRADIENT
    // running 0.15 → 0.20 → 0.34. The start menu and the side panel were a
    // FLAT 0.66 — double the density and no depth at all. `GlassEdge.qml`
    // already wrote down why that fails, three files away from the surfaces
    // still doing it: "the bar reads as glass at alpha 0.15 while a Swell at
    // 0.66 read as a black rectangle with a rim on it." The recipe was right
    // and the surfaces were never moved onto it. The widgets were worse — a
    // flat fill with no GlassEdge at all, which is why they photographed as
    // plain dark boxes.
    //
    // So there is now ONE body for every floating surface in the build, and
    // it is the bar's. Anything that hovers over the wallpaper — bar, start
    // menu, side panel, widgets, launcher, power menu, toasts, task view,
    // context menus, and the GTK apps' own chrome — uses `surfaceTop/Mid/Deep`
    // in a vertical gradient plus a `GlassEdge`. Nothing gets its own tuning.
    // A surface that looks wrong is fixed HERE, so it stays one object.
    //
    // These are deliberately aliases of the shelf tokens rather than copies.
    // A second copy of a value is how the styles drifted apart in the first
    // place, and the bar must never be able to disagree with the build.
    readonly property color surfaceTop:  shelfTop    // 0.15 — the upper face
    readonly property color surfaceMid:  shelfMid    // 0.20 — through the body
    readonly property color surfaceDeep: shelfDeep   // 0.34 — where it meets its floor

    // ── TRK-1812 · the PANEL glass, darker than the shelf ────────────────
    // Owner 2026-08-22: "we need to darken the see through glass a little".
    //
    // He means the panels — Start menu, side panel, Lintel. It could NOT be
    // done by darkening surfaceTop/Mid/Deep, because those are ALIASES of
    // shelfTop/Mid/Deep and Bar.qml draws its own glass with the same tokens.
    // The bottom bar is explicitly not being touched (owner, same day), so
    // changing them would have altered the one surface he ruled out.
    //
    // These are therefore NEW stops rather than edits: identical hue, higher
    // alpha. 0.15 → 0.27, 0.20 → 0.34, 0.34 → 0.48. Used by the three panels
    // and by nothing else, so the bar cannot move when these do.
    // ── TRK-4197 · the widget chips join the same object ────────────────
    // Owner sent the widget column and the media card together: "try to use
    // both these looks togrther". TRK-4196 fixed the media card's hardcoded
    // cold ground, and afterwards I measured the two surfaces against each
    // other rather than eyeballing them:
    //
    //   widget column   median hue 10.4°   dark ground 27.2%
    //   media card      median hue 29.3°   dark ground 65.9%
    //
    // Same family, but the chips were WASHED. The cause is below, and it is
    // not a colour: `panelMid` under MAGMA was a near-pure red tint carried
    // at 0.34 alpha, so roughly two thirds of every widget chip was blurred
    // wallpaper -- and the wallpaper is a lava planet on black crust, which
    // averages to the brown he has complained about three separate times.
    // This is the same finding as TRK-4192, in the one family of surfaces
    // that fix did not reach, because chips take `fill: Theme.panelMid`
    // while the panels take `glassFill` and I had only moved the latter.
    //
    // His rule: "Panel Inversion: The main background panes must be dark
    // (Base Crust). Buttons and text must sit on top of this dark backdrop
    // so they pop out dynamically."
    //
    // So these become the SAME LADDER as paneTop/paneMid/paneFoot -- smoky
    // obsidian #1a1513 at the upper face down to Base Crust #0d0b0a at the
    // floor -- which is what makes a chip and the media card read as two
    // pieces of one object instead of two designs.
    //
    // ⚠ 25 files read panelMid, including the Start menu, the side panel and
    //   Lintel. That breadth is the POINT (one object, one ground), but it
    //   also means this is the widest-reach value in the whole MAGMA pass.
    // ⚠ ICE keeps its original six values and its original three alphas.
    readonly property color panelTopBase:  lookMagma
        ? Qt.rgba(0.102, 0.082, 0.075, 0.86)
        : Qt.rgba(0.012, 0.032, 0.040, 0.27)
    readonly property color panelTop:      highContrast
        ? Qt.rgba(0.0, 0.0, 0.0, 0.92)
        : solidify(panelTopBase)
    readonly property color panelMidBase:  lookMagma
        ? Qt.rgba(0.075, 0.059, 0.053, 0.90)
        : Qt.rgba(0.020, 0.010, 0.022, 0.93)   // 12-10: plum-black (was teal-black 0.008, 0.016, 0.021)
    // ── REDUCE TRANSPARENCY (polish-1207, decisions #43) ─────────────────
    // Opt-in, off by default. It lifts the ALPHA of the three panel fills and nothing else: every layer of the
    // glass (the rim sweep, the swell, GlassEdge, MirrorEdge, the seam) still draws, so the system keeps its
    // own face instead of turning into flat boxes — it simply stops showing the wallpaper and the windows
    // through itself. High contrast still wins where both are on, because that one is a legibility floor.
    readonly property real solidA: reducedTransparency ? 0.985 : 0
    function solidify(c) { return theme.solidA > 0 ? Qt.rgba(c.r, c.g, c.b, Math.max(c.a, theme.solidA)) : c; }
    // a scrim is meant to dim, not to be a wall: it only stops being see-through (floor 0.94)
    function scrimSolid(c) { return theme.solidA > 0 ? Qt.rgba(c.r, c.g, c.b, Math.max(c.a, 0.94)) : c; }
    readonly property bool reducedTransparency: Prefs.reducedTransparency
    readonly property color panelMid:      highContrast
        ? Qt.rgba(0.0, 0.0, 0.0, 0.95)
        : solidify(panelMidBase)
    readonly property color panelDeepBase: lookMagma
        ? Qt.rgba(0.051, 0.043, 0.039, 0.94)
        : Qt.rgba(0.009, 0.018, 0.024, 0.95)
    readonly property color panelDeep:     highContrast
        ? Qt.rgba(0.0, 0.0, 0.0, 0.98)
        : solidify(panelDeepBase)

    // ── TRK-1784 · tokenAccentGround — the SELECTED ground ───────────────
    // ICEPLATE measured the selected fill at 2.10:1 against the ice plate,
    // under the 3:1 floor that COMPLETION_SPEC sets for UI components, and the
    // next stop up (glacier[4]) is reserved by Theme's own rule for 1 px
    // dividers and may not be taken. SUP authorised exactly one new stop
    // between them.
    //
    // MEASURED here rather than asserted, against Theme.elevated #071318 which
    // is the plate body a selected fill actually sits on:
    //
    //     glacier[3]  #5A3AA0   2.13:1   today, under the floor
    //     THIS STOP   #3b6590   3.09:1   clears it, L = 0.1225
    //     glacier[4]  #3F86C2   4.41:1   reserved, not available
    //
    // It is mix(glacier[3], glacier[4], 0.50) — a stop BETWEEN two existing
    // stops rather than a new colour, and the first such mix that clears 3:1.
    // ICEPLATE proposed L ~ 0.117; this lands at 0.1225. It stays 1.43:1 away
    // from glacier[4], so a selected ground and a divider are still telling
    // apart.
    // DERIVED, not pinned. Gate 13x80 requires the ground to come off
    // `Theme.paintLayers`, and it is right to: a hand-written hex is exactly
    // how a second hue arrives, which is the door the purple came through.
    // Pinning #3b6590 passed my own measurement and still failed that gate,
    // correctly — the number was right and the PROVENANCE was not.
    //
    // ⚠ `paintLayers.glacier[n]` entries are hex STRINGS. Reading `.r` off one
    // yields NaN and paints BLACK; that bug once hid a palette cut for an hour.
    // Qt.color() first, always.
    function groundFrom(layer) {
        var a = Qt.color(layer[3]);   // glacier[3] #5A3AA0 — 2.13:1, too dark
        var b = Qt.color(layer[4]);   // glacier[4] #3F86C2 — reserved, dividers
        return Qt.rgba((a.r + b.r) / 2, (a.g + b.g) / 2, (a.b + b.b) / 2, 1.0);
    }
    readonly property color keepTokenAccentGround: groundFrom(paintLayers.glacier)

    // ── THE RATION: how much glass, how much solid ──────────────────
    // The other half of the owner's brief: "so much solid, so much glass, we
    // need to mix it all and get the correct formula", and the colour must
    // "actually show" — "don't do glass or transparent, nothing, just the
    // colour".
    //
    // The rule this build now follows, and the reason it is a rule and not a
    // taste: **glass carries, solid signals.** A surface is glass. Anything
    // that reports STATE or invites an ACTION is solid, opaque colour with no
    // alpha and no gradient — meter fills, the active/selected row, a toggle
    // that is on, an active icon, a badge, the focused window's border.
    //
    // Roughly nine parts glass to one part solid. The ration is the point: at
    // 50/50 the accent stops meaning anything and the build looks like a toy.
    // Rose is scarce here so that when it appears, it reads as the system
    // telling you something — which is also why the accent must never be used
    // for decoration on a resting surface.
    //
    // Solid, in this palette, means the BODY rung — not the haze (invisible on
    // dark) and not the glow (which is the light coming off it, used for the
    // halo around a solid mark, never as the mark itself).
    readonly property color accentSolid:     plum        // #AA50D0 — the mark
    readonly property color accentSolidLow:  plumBody    // #8A3AC8 — its resting state
    readonly property color accentSolidHalo: plumGlow    // #F0B4FF — light off it
    // Full-strength, no alpha. If you find yourself reaching for `soften()` on
    // one of these, you want a glass surface instead — that is the whole tell.
    readonly property color accentInk:       "#ffffff"   // type ON a solid accent

    // ── TRK-4213 · `accent`, the name three call sites already use ──────
    // SetCard.qml:136/137/141 reads `Theme.soften(Theme.accent, …)` for the
    // note-expander pip — its fill, its hover fill and its border. `accent`
    // was never defined, so all three fed `undefined` into soften() and the
    // pip lost its fill and its edge.
    //
    // It resolves to accentSolid, which is what the name means everywhere
    // else in this file: the BODY rung, not the haze and not the glow. It is
    // an alias on purpose rather than a fourth literal — one more hand-typed
    // #AA50D0 is one more thing to miss when the accent moves.
    readonly property color keepAccent:          rose ? keepAccentIce : accentSolid   // 12-09: ON state = cobalt (was plum #AA50D0)

    // ── GLASS EDGES ──────────────────────────────────────────────────
    // What actually says "this is a thick pane" in a flat interface:
    //   · a bright specular line along the top face          (crown, above)
    //   · a thin DARK band immediately under it — the pane seen edge-on,
    //     which is the single cue that gives it thickness rather than
    //     making it a sheet of cellophane
    //   · a broad, very faint sheen on the top third, light lying on glass
    //   · light collecting at the base, which the Line already does
    readonly property int   glassLipH:    3
    readonly property real  glassLipA:    0.42
    // ⟵ and the Lip is TINTED, not black. Photographed at 5× over the owner's
    // wallpaper, a band of `void_` at 0.30 was invisible: the wallpaper under
    // the bar is already near-black, so darkening it darkens nothing, and the
    // Crown read as a coloured hairline drawn on a photograph with no slab
    // under it. §3.5's rule says the same thing from the palette's side —
    // there is no such thing here as a dull dark; a shadow is a deeply
    // saturated colour, never a grey.
    //
    // Physically it is also the truer answer. A cut glass edge reads teal
    // BECAUSE you are looking through more glass, so the pane seen in section
    // is simply the body tint at several times the concentration. Same hue as
    // `shelfTop`, roughly four times the density: it darkens a bright backdrop
    // and tints a dark one, so the edge exists over any wallpaper.
    readonly property color glassLipTint: lookMagma
        ? Qt.rgba(0.048, 0.016, 0.010, 0.52)
        : Qt.rgba(0.010, 0.040, 0.048, 0.52)

    // ── the Glaze · light standing INSIDE the pane ───────────────────
    // The bar reads as glass at a body alpha of 0.15 and a Swell read as a
    // black rectangle with a rim at 0.66, and the difference is not the
    // number — it is that the Swell's body was a FLAT fill. Real glass is
    // brighter where the light enters it, near the top, and it deepens as you
    // look through more of it toward the foot. That gradient is most of what
    // says "slab" rather than "card", and it costs one rectangle.
    //
    // The foot deepens toward the body's own green-teal rather than toward
    // black, because §3.5's rule is that this palette has no dull darks: a
    // shadow here is a saturated colour. `GlassEdge.qml` draws all three.
    readonly property color glazeTop:  lookMagma
        ? Qt.rgba(0.97, 0.66, 0.23, 0.050)
        : Qt.rgba(0.60, 0.86, 0.92, 0.050)
    readonly property color glazeMid:  lookMagma
        ? Qt.rgba(0.63, 0.29, 0.16, 0.012)
        : Qt.rgba(0.30, 0.55, 0.60, 0.012)
    readonly property color glazeFoot: lookMagma
        ? Qt.rgba(0.039, 0.016, 0.016, 0.130)
        : Qt.rgba(0.010, 0.048, 0.056, 0.130)

    // ══ THE SWELL BODY — the second thickness (WIP-259, 2026-08-10) ═════
    // The owner has reported the Start menu's labels as too dim THREE times.
    // WIP-232 and WIP-250 both answered by lifting the text ladder, and both
    // measured the lift against `void_`. That was the wrong backdrop, and it
    // is why neither fix held:
    //
    //   · blur is OFF for every nyxus-* layer, by mandate
    //     (`nyxus-hyprland-layerblur.conf:33`, the clear-glass rule), and
    //   · a Swell is a layer ABOVE WINDOWS, so what is actually behind those
    //     labels is not the wallpaper and never was — it is whatever window
    //     you had open.
    //
    // Measured on the live screen, in the Launcher's own rectangle
    // (`hyprctl layers` → nyxus-launcher 0 236 1064 784), against the real
    // backdrop rather than the void, with the body at `surfaceMid` (0.20):
    //
    //     backdrop            text    textMuted   textDim
    //     median (dark wall)  17.6:1    12.9:1      9.1:1   ← fine, always was
    //     bright decile        9.6:1     7.1:1      5.0:1
    //     brightest 1%         2.5:1     1.9:1      1.3:1   ← INVISIBLE
    //
    // At 1.3:1 there is no text colour that works, which is the whole reason
    // two lifts of the ladder changed nothing he could see. The screenshot
    // that settles it: with a terminal behind it you can read the terminal's
    // diff — "Added 5 lines, removed 1 line", the red and green rows — THROUGH
    // the Start menu, competing with the app labels. That is `WIP-19`'s
    // window-shaped hole at panel size.
    //
    // ── why this is not a retreat from the clear-glass mandate ──────────
    // The 2026-08-09 mandate collapsed the bar and the Swells onto ONE
    // thickness. The mandate's own file anticipated this exact moment and
    // wrote down the remedy: legibility comes from "the panels' own darkening
    // falloffs and local shading UNDER the type (they all still carry them)",
    // and "if read-through turns out to bother the owner on hardware, that is
    // his call to make looking at a screen". He has now made that call three
    // times — and the parenthesis was simply not true: `Bar.qml` carries a
    // content scrim and its Hazes, and NO other surface carries anything.
    // Grep `scrim` across shell/: one file.
    //
    // So the Swells get their body back — as a GRADIENT, never a flat fill.
    // That distinction is the whole of the original complaint, which was not
    // that the old Swell was dense but that it was FLAT: "the bar reads as
    // glass at alpha 0.15 while a Swell at 0.66 read as a black rectangle
    // with a rim on it" — 0.66, no depth, and that is what he photographed
    // and rejected. Here the tint is the bar's own, it runs top-to-foot, the
    // Crown, Lip, Sheen, Bleed and dispersive rim all still sit on top of it,
    // and the wallpaper still comes through. It is the SAME material seen
    // through more glass, which is exactly what `Theme § GLASS` said a Swell
    // was before the two thicknesses were collapsed into one.
    //
    // Composited over `surfaceMid`, these give 0.54 → 0.63 → 0.70 coverage,
    // which puts textDim at 7.7:1 over the bright decile and 4.7:1 over a
    // white window — above the WCAG AA floor in the worst case this desktop
    // can produce, instead of a third of it.
    //
    // The bar does NOT get this (it has the Shelf, and `body: 0` is the
    // default). Inline chips do not get it either — a chip is a chip of the
    // same glass, not another slab, and stacking a second body inside a Swell
    // is how you get a black card on a grey card.
    readonly property color swellTop:  lookMagma
        ? Qt.rgba(0.040, 0.016, 0.010, 0.68)
        : Qt.rgba(0.010, 0.030, 0.040, 0.68)
    readonly property color swellMid:  lookMagma
        ? Qt.rgba(0.030, 0.012, 0.008, 0.76)
        : Qt.rgba(0.008, 0.022, 0.030, 0.76)
    readonly property color swellFoot: lookMagma
        ? Qt.rgba(0.024, 0.008, 0.006, 0.82)
        : Qt.rgba(0.006, 0.016, 0.024, 0.82)

    // There is deliberately no inline-card body token. The cards inside a
    // Swell (the vitals block, Now Playing, Quick) already carry their own
    // `soften(void_, 0.46)` fill, which on top of the body above lands near
    // 0.89 — measured on screen, they are the most covered thing in the
    // panel. A second token here would be a knob nothing turns.
    readonly property int   glassSheenH: 30
    readonly property real  glassSheenA:  0.10
    // How far below the specular line the Lip starts. One pixel, everywhere:
    // the dark band has to touch the highlight or the two read as two separate
    // decorations instead of as one edge seen in section. `Bar.qml` asked for
    // a `crownH` that was never defined, so its Lip and Sheen were anchored to
    // `undefined` and both collapsed to the top of the pane — the panels were
    // already using a literal 1 for the same thing. One token, one number.
    readonly property int   glassLipTop:  1
    // The Crown's whole height: the specular line plus its falloff. A token
    // because the Lip, the Sheen and the Crown itself all have to agree about
    // where the top edge stops being an edge and starts being a face.
    readonly property int   crownH:      16

    // ── chrome metrics ───────────────────────────────────────────────
    // 84, was 72. Every consumer derives from this token — the Launcher, the
    // Flyout, Toasts and TaskView all sit at `chromeH - bloomPad` and the bar
    // takes it as both its height and its exclusive zone — so the whole
    // horizon moves together and nothing needed a second edit. The extra
    // 12 px is what buys the Row a reflection and the hover caption a line to
    // live on; at 72 the dock had to choose between them, which is why the
    // icons were 24 px dots.
    readonly property int chromeH:     84   // the whole horizon zone, and the
                                            // exclusive zone: windows stop here
    readonly property int seamH:        3   // the resting hairline at the edge
    // 168, was 116. The owner: "it doesn't go all the way to the top either."
    // It did not: at 116 with half the item hanging off the bottom edge, the
    // paint occupied the lower 58 px of an 84 px bar and the top third was
    // always dead glass. Now the visible half is exactly `chromeH`, so the
    // seam fills the pane it lives in. The vignette still puts the brightest
    // part at the screen edge — that is the half hanging below, and it is
    // unchanged.
    readonly property int paintH:     168   // the Swirl item; half hangs below
                                            // the screen so the paint is
                                            // brightest AT the edge and only
                                            // fades upward

    // ── spacing · a 4px grid ─────────────────────────────────────────
    readonly property int s1:   2
    readonly property int s2:   4
    readonly property int s3:   6
    readonly property int s4:   8
    readonly property int s5:  12
    readonly property int s6:  16
    readonly property int s7:  20
    readonly property int s8:  24
    readonly property int s9:  32
    readonly property int s10: 40

    // ── radii ────────────────────────────────────────────────────────
    // A surface is rounded only where it is FREE. Where it meets the
    // horizon (or a screen edge) it is flush: r0.
    readonly property int r0:   0
    readonly property int r1:   8
    readonly property int r2:  14
    readonly property int r3:  22
    readonly property int rFull: 999
    readonly property int rTick: 3   // glyph-sized marks (a 14 px check box): r1 would turn them round

    // ── INSTRUMENT FAMILY (redesign 2026-11-25, Phase 0) ──────────────
    // Geometry shared by Settings pages, apps and widgets. COLOURS for the
    // same family live in FaceKit ("instrument roles") because FaceKit reads
    // Theme: a Theme that read FaceKit back would close a singleton cycle.
    // Both looks (magma / glacier) come from FaceKit, never from here.
    // ── v2 (2026-11-25): the DEVICE-PIXEL GRID ──────────────────────────
    // Every edge of an instrument part is exactly 1 DEVICE pixel (`hair`), and
    // every length/position snaps to whole device pixels (`px()`), so a part
    // looks the same on a 1.0x and a 1.25x screen. Instrument parts use only
    // multiples of 4 (4 8 12 16 24 32 48): whole device px at 1x and 1.25x.
    // `dpr` is the desktop screen's ratio (the shell runs one ratio per
    // machine; HeadlinerSky reads its own per window). P1-T5: the desktop
    // screen is Prefs.deskScreen, the first that is not the TV. It was
    // `Quickshell.screens[0]`: with a TV that enumerated first, every hairline
    // and every text on the laptop was sized for the TV.
    readonly property var _deskScr: Prefs.deskScreen
    readonly property real dpr: dprFor(_deskScr)
    // settings-freeze-1212: the primary screen's LOGICAL dpi (what `Screen.logicalPixelDensity * 25.4` gave each
    // MbT). Read once here: a `Screen.` attachment on every text made each page teardown walk every QScreen
    // connection per item (QObject::disconnect), seconds of frozen shell per Settings page switch.
    readonly property real fontDpi: (_deskScr && _deskScr.logicalPixelDensity > 0)
                                    ? _deskScr.logicalPixelDensity * 25.4 : 96
    readonly property real hair: 1 / dpr
    function px(v) { return Math.round(v * dpr) / dpr; }
    // ── P1-T5: the same grid for ONE window's own screen ─────────────────
    // A window on a second monitor with another ratio (a 1.0x monitor beside a
    // 1.25x laptop panel, a 2x 4K) takes its hairline and its snapping from the
    // screen it is on. `scr` is that window's screen; with none, the answers
    // are the desktop screen's, the ones above.
    //
    // ⚠ settings-freeze-1212: resolve these ONCE PER TOP-LEVEL WINDOW (one
    // property on the window, read by its children). Never per label, and
    // never through a `Screen.` attachment on an MbT: that is what froze the
    // shell on every Settings page switch.
    function dprFor(scr) {
        const r = scr ? scr.devicePixelRatio : 0;
        return (Number.isFinite(r) && r > 0) ? r : (scr === _deskScr ? 1.0 : dpr);     // no ratio, 0, NaN, Infinity: not a ratio
    }
    function hairFor(scr) { return 1 / dprFor(scr); }
    function pxFor(v, scr) { const r = dprFor(scr); return Math.round(v * r) / r; }
    // How big this screen is beside the one the shell was drawn on (1920x1200
    // logical), held to 0.80..1.35: 1366x768 -> 0.80, 1080p -> 0.90,
    // 1920x1200 -> 1.00, a 4K at 1x -> 1.35 (at 2x it is 1920x1080 -> 0.90).
    // The rule BarSpectrum already lays its columns out by, here by name.
    function screenScale(scr) {
        const s = scr || _deskScr;
        if (!s || !(s.width > 0) || !(s.height > 0)) return 1.0;
        return Math.max(0.80, Math.min(1.35, Math.min(s.width / 1920, s.height / 1200)));
    }
    function up4(v) { return Math.ceil(v / 4 - 0.001) * 4; }     // control widths
    readonly property int s12: 48

    readonly property int instChamfer:     8    // etched button corner cut (TL/BR)
    readonly property int instChamferSm:   4    // small button
    readonly property int instChamferTile: 12   // tiles
    readonly property int instChamferChip: 16   // widget chips
    readonly property int instBtnH:        32    // button / detent height
    readonly property int instBtnHSm:      24
    readonly property real instPipW:       px(3) // 3 device px at 1x, 4 at 1.25x
    readonly property real instPipGap:     px(2)
    readonly property int instPipH:        8     // regular; tall/slider 16, mini 4
    readonly property int instPipHTall:    16
    readonly property int instPipHMini:    4
    readonly property int instRingStroke:  6     // ring sizes >= 88; below use instRingStrokeSm
    readonly property int instRingStrokeSm: 4
    readonly property var instRingSizes:   [64, 72, 96, 112, 128]
    readonly property int instRowH:        64    // setting row (40 = log/mono row)
    readonly property int instRowHMono:    40
    readonly property int instTitleH:      56    // window title bar
    readonly property int instSideW:       232   // sidebar
    readonly property int instHeadH:       28    // instrument head
    readonly property int instHeadHW:      20    // widget head
    readonly property int instPillH:       20
    readonly property int instSwitchW:     44
    readonly property int instSwitchH:     24
    readonly property int instFocusGap:    2     // in hairs
    readonly property int instFocusRing:   2     // in hairs
    readonly property int instTipH:        28
    // type (instrument parts only; the shell-wide t* scale is untouched)
    readonly property int instTHero:  48   // /48  fTech 600
    readonly property int instTNum:   32   // /32  fTech 600
    readonly property int instTRead:  20   // /24  fTech 700
    readonly property int instTTitle: 16   // /24  fTech 700 +0.02em
    readonly property int instTBody:  14   // /20  fUi
    readonly property int instTCap:   12   // /16  fUi / fNum 500
    readonly property int instTLabel: 10   // /16  fNum 600 caps +0.16em

    // ─────────────────────────────────────────────────────────────────────
    // REDESIGN GRAMMAR TOKENS — REDESIGN/LAYOUT_GRAMMAR.md is the spec.
    // Added 2026-11-28 as the shared basis for the full-surface redesign.
    // Rule: nothing below invents a proportion the system already has. Where
    // a live value exists it is ALIASED, not replaced, so no surface shifts.
    // ─────────────────────────────────────────────────────────────────────

    // Widths (grammar s3). wFlyout/wWidget/wMenu are the measured live values.
    readonly property int wColumn:  680   // the one-column content measure (owner-approved)
    readonly property int wContent: 960   // the area a wColumn centres inside (680 + 2x140)
    readonly property int wFlyout:  400   // == live nyxus-side
    readonly property int wWidget:  348   // == every live widget
    readonly property int wMenu:    260   // == live menu clamp
    readonly property int wDialog:  440
    readonly property int wNav:     240   // Settings section index

    // Row heights (grammar s4). ALIASED to the live instrument rows: the
    // grammar's proposed rowBase 44 was measured against the live SetRow and
    // did NOT match - instRowH is 64, used by 51 of 56 Settings pages. Taking
    // 44 would have shrunk every settings row by 20px. Decided for review.
    readonly property int rowCompact: instRowHMono   // 40, the live dense/mono row
    readonly property int rowBase:    instRowH       // 64, the live settings row
    readonly property int rowRoomy:   76             // a row carrying a subtitle
    readonly property int rowHero:    96             // the one row a surface leads with

    // The alpha ladder (grammar s6c). Every tint alpha comes from here.
    readonly property real aClear:  0.004  // a gradient's clear end (CutRect needs non-zero)
    readonly property real aFaint:  0.07   // resting wash fill
    readonly property real aWash:   0.10   // hover fill
    readonly property real aRim:    0.22   // fade mid-stop, quiet rim
    readonly property real aHover:  0.35   // hover border
    readonly property real aRule:   0.45   // dividers
    readonly property real aBorder: 0.55   // tile, card and field borders
    readonly property real aStrong: 0.70   // avatar border, accent tint
    readonly property real aFocus:  0.85   // focused field border, accent rule peak
    readonly property real aInactive: 0.62 // an unfocused window's title-bar title and glyphs (WinBars)
    readonly property real aLogo:   0.85   // brand logo on an app plate

    // The GROUND family (grammar 6c, owner-approved 2026-11-28). The a* ladder
    // is for TINTS on borders, washes and dividers. A ground is the fill a
    // control SITS ON - an input well, a sunken panel, a swatch. Mapping a
    // well's 0.35 to aHover would be numerically exact and semantically wrong,
    // so grounds get their own rungs.
    readonly property real gVeil:     0.14  // a faint veil over text
    readonly property real gWell:     0.35  // input well / field ground
    readonly property real gSunk:     0.42  // sunken panel
    readonly property real gDeep:     0.50  // the deepest ground
    readonly property real gSwatch:   0.58  // a swatch at rest
    readonly property real gSwatchOn: 0.62  // the picked swatch

    // Named values that were raw numbers (grammar s6c).
    readonly property real trackLabel: 1.6  // small-caps label letter-spacing
    readonly property int  rPlate:     10   // app-plate radius, off the NYXUS-Dark icons
    readonly property int  hStart:     672  // Start card height
    readonly property int  lhBody:     20   // body line height (the caret uses this)

    // ══ ROSE (decision #97, the owner 12-06 ~9:40 AM; spec scratch/blend-1206/live/PORT.md, css/rose4.css) ══════════
    // ONE light, the rose wallpaper's: cobalt from the lower left, rose from the upper right, violet where they meet.
    // At rest it only catches the EDGE (a 1 px rim on a dark body); ON it comes up from underneath (RimLight.qml).
    // Lives inside the widget column + the tray flyout only; the StartSlab glass, the bar, lock and greeter are
    // untouched. `material_rose` (Prefs.materialRose, default ON) switches it; OFF = today's look exactly (every
    // call site reads `Theme.rose ? rose : today`). Copper stays a signature accent (decision #99): the
    // crown of what is ON, focus, "now", what is chosen, and heat. Azure = water only.
    readonly property bool  rose: Prefs.materialRose
    // 1.1 the palette
    readonly property color keepRoseCobalt:   "#0B0A0D"
    readonly property color keepRoseIndigo:   "#2A2630"
    readonly property color keepRoseViolet:   "#8E8B92"
    readonly property color keepRoseMagenta:  "#EDE3D1"
    readonly property color keepRosePink:     "#ECEAEE"   // PORT.md calls it `rose`; that name is the switch here
    readonly property color keepRoseBlush:    "#F6F4F7"
    readonly property color roseAzure:    "#B8B5BC"   // water data only
    readonly property color roseAzureText: "#D8D6DB"  // water, as text
    readonly property color keepRoseInk:      "#0A080C"
    readonly property color keepRoseTrack:    "#0E0D16"
    readonly property color keepRoseEdgeCool: Qt.rgba(214/255, 218/255, 224/255, 0.12)
    readonly property color keepRoseLavender: Qt.rgba(214/255, 218/255, 224/255, 1)        // the cool edge hue (soften() it)
    readonly property color keepRoseLilac:    Qt.rgba(214/255, 218/255, 224/255, 1)        // the scroll thumb hue
    readonly property color roseScale:    Qt.rgba(163/255, 167/255, 184/255, 0.86)     // a graph's scale figures
    readonly property color keepRosePearl:    "#C7CBD8"   // a lit knob / thumb, foot
    readonly property color keepRoseKnobTop:  "#C7CBD8"   // an off knob, top
    readonly property color keepRoseKnobFoot: "#8E92A4"   // an off knob, foot
    readonly property color keepRoseCalBlue:  "#B8B5BC"   // a calendar event mark
    readonly property color roseHeatDeep: "#1A171D"   // the heat ramp (the power key): deep, copper, glow
    readonly property color roseHeatMid:  "#6A666E"
    readonly property color roseHeatHi:   "#CFCCD3"
    readonly property color roseHeatHot:  "#FFFFFF"   // the power glyph on hover
    readonly property color roseShadowInk: Qt.rgba(0/255, 0/255, 0/255, 0.6)         // text on a lit plate: 0 1px 2px
    readonly property color roseBadgeInk: Qt.rgba(8/255, 6/255, 10/255, 0.7)           // a badge's body
    readonly property color roseGroove:   Qt.rgba(10/255, 10/255, 18/255, 0.8)           // a meter / slider groove
    readonly property color roseRainFoot: Qt.rgba(142/255, 139/255, 146/255, 0.42)      // rain bars, foot
    readonly property color roseRainTip:  Qt.rgba(228/255, 226/255, 230/255, 0.95)      // rain bars, tip
    readonly property color roseRainCap:  Qt.rgba(246/255, 244/255, 247/255, 0.95)     // rain bars, the 3 x 1 lit cap
    readonly property color rosePool:     Qt.rgba(236/255, 234/255, 240/255, 0.04)      // the violet pool on a well's floor
    readonly property color roseWaterPool: Qt.rgba(220/255, 218/255, 224/255, 0.08)     // the pool on a water well
    readonly property color keepRoseWhite:    "#ffffff"   // lit text, ticks, the "now" point
    readonly property color roseNowGlow:  orchidAccent ? Qt.rgba(196/255, 139/255, 190/255, 0.30) : Qt.rgba(220/255, 218/255, 224/255, 0.3)      // a hero floor's glow under "now"
    readonly property color roseTipGlow:  Qt.rgba(244/255, 241/255, 236/255, 0.45)     // the glow round a graph line's tip
    readonly property color roseDimLine:  Qt.rgba(163/255, 167/255, 184/255, 0.75)     // a graph's quiet third line
    // ONE ramp (stops 0, .24, .50, .76, 1) for rim, sheet, lip and meters
    // 12-09 (the owner, head): the ONE data-viz ramp = copper -> neutral -> cobalt blue (was all-teal cobalt/violet/
    // magenta/pink). Drives every gauge arc, meter, sparkline, trend via roseAt(). Literal values so the rose*
    // tokens (wallpaper light etc.) are untouched. No teal.
    readonly property var   roseRamp:     [Qt.color("#1A171D"), Qt.color("#3A363E"), Qt.color("#7E7A80"), Qt.color("#D6CFC4"), Qt.color("#EDE3D1")]   // colour OBJECTS: canvas cssOf() reads .r/.g/.b
    readonly property var   roseRampAt:   [0, 0.24, 0.50, 0.76, 1]
    // the lip: the ramp lifted 42 % toward white
    readonly property var   roseLip:      ["#1A171D", "#4A464E", "#8E8B92", "#CFCCD3", "#F6F4F7"]
    // 1.2 NEW in round 4
    readonly property real  rimRest:      0.46
    readonly property real  litHover:     0.28
    readonly property color keepInkTop:       threeBlacks ? keepTbBodyTop : Qt.rgba(24/255, 19/255, 28/255, 0.70)   // 12-11 three blacks (was Qt.rgba(24/255, 19/255, 28/255, 0.70))
    readonly property color inkFoot:      threeBlacks ? keepTbBodyFoot : Qt.rgba(8/255, 6/255, 10/255, 0.84)   // 12-11 three blacks (was Qt.rgba(8/255, 6/255, 10/255, 0.84))
    readonly property color keepWellTop:      threeBlacks ? keepTbDeepTop : Qt.rgba(8/255, 6/255, 10/255, 0.86)   // 12-11 three blacks (was Qt.rgba(8/255, 6/255, 10/255, 0.86))
    readonly property color keepWellFoot:     threeBlacks ? keepTbDeepFoot : Qt.rgba(12/255, 9/255, 14/255, 0.8)   // 12-11 three blacks (was Qt.rgba(12/255, 9/255, 14/255, 0.8))
    readonly property int   rIn:          6
    // the rose ramp at t (0..1), piecewise-linear through the five stops (JS of the page's roseAt)
    function roseAt(t) {
        t = Math.max(0, Math.min(1, t));
        const s = roseRampAt, c = roseRamp;
        for (let i = 1; i < s.length; i++) if (t <= s[i]) {
            const k = (t - s[i - 1]) / (s[i] - s[i - 1]), a = Qt.color(c[i - 1]), b = Qt.color(c[i]);
            return Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, 1);
        }
        return Qt.color(c[c.length - 1]);
    }
    // the heat ramp at t (copper deep -> copper -> glow): fans, temperatures
    function heatAt(t) {
        // 12-10: a READING's colour by its value (Vitals graphs, dials, cores, temperature/fan meters)
        t = Math.max(0, Math.min(1, t));
        const at = [0, 0.30, 0.55, 0.72, 0.86, 1.0];
        const st = ["#3A363E", "#8E8B92", "#F4F1EC", "#EDE1CC", "#E6A27C", "#D9664A"];
        for (let i = 1; i < at.length; i++) if (t <= at[i]) {
            const k = (t - at[i - 1]) / (at[i] - at[i - 1]), a = Qt.color(st[i - 1]), b = Qt.color(st[i]);
            return Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, 1);
        }
        return Qt.color(st[st.length - 1]);
    }

    // ── ROSE, SYSTEM-WIDE (rose-wide-1206; additive, after builder 1's block) ─────────────────────────────────────
    // The words the apps, Settings, Start, toasts and menus use where they used plum or ice as an ACCENT. Each
    // is today's token when `material_rose` is off, so off = today by construction. `weave*` is copper in both looks
    // (decision #99); water keeps its azure.
    readonly property color keepAccFill:    rose ? keepRoseViolet : keepAccent                    // a fill or an edge that means "lit" (soften() it)
    readonly property color keepAccInk:     rose ? "#D4D7DC" : keepAccent                     // the accent as a glyph, a word, a thin line (cobalt 12-09)
    readonly property color keepIceInk:     rose ? "#D4D7DC" : keepTokenAccentInteractive     // the ice accent as ink (cobalt 12-09)
    readonly property color keepIcePrime:   rose ? "#F1EDE6" : keepTokenAccentPrimary         // the pale accent as a bar, a value, a series
    readonly property color keepIcePeak:    rose ? "#F6F4F7" : keepTokenAccentPeak            // the brightest rung
    readonly property color keepTealInk:    rose ? "#E4E2E6" : tealGlow                   // "playing / on / this one" -> copper glow (12-09)
    readonly property color waterInk:   rose ? roseAzureText : tealGlow               // teal that means water (rain, snow, humidity)
    readonly property color keepPaleInk:    rose ? "#E4E6EA" : keepLookPale
    readonly property color waterFill:  rose ? roseAzure : teal                       // rain, snow and humidity bars
    readonly property color keepPlumFill:   rose ? keepRoseViolet : plum                      // plum as a second series or a mark
    // 12-09 (the owner, head): copper is the 'now/active/chosen' mark in BOTH looks (the documented ice+copper).
    // rose used to flip this to ice-teal -> that was the 'teal everywhere'. Copper now, fading to blue in the fills.
    readonly property color keepWeave:      rose ? (orchidAccent ? orchidMid : "#4A464E") : copper                                         // the warm mark of what is chosen, new or "now"
    readonly property color keepWeaveGlow:  rose ? (orchidAccent ? orchidLit : "#EDE3D1") : copperGlow                                     // the same as ink, or a lit end
    readonly property color weaveDeep:  rose && orchidAccent ? orchidDeep : copperDeep                                     // the cool start of a fill
    readonly property color keepSeamInk:    rose ? (highContrast ? "#F8EFE4" : "#8E939B") : lookSeam                   // a hairline inside a surface (soften() it)
    // the small status lamp, for call sites outside the lock screen (StatusPip itself is shared with it): "live" is lavender
    // in rose, so it stays apart from the amber "waiting" and the warm "armed"
    function pipInk(kind) { return kind === "magma" ? paintLayers.magma[5] : kind === "amber" ? goldGlow : rose ? keepAccInk : keepTokenAccentInteractive; }
    readonly property color keepRingInk:    threeBlacks ? keepTbFocusRim : rose ? keepAccentIce : keepTokenAccentInteractive   // 12-11 three blacks (was rose ? accentIce : tokenAccentInteractive)
    readonly property color keepSheetInk:   rose && !highContrast ? keepRoseInk : keepElevated    // the opaque ground of a sheet or a popover
    readonly property color keepWashInk:    rose ? keepRoseLavender : keepText                    // a quiet ground that used to be a grey wash of text
    readonly property color keepWashDim:    rose ? keepRoseLavender : keepTextDim                 // the same, of textDim
    // the seven-rung ladder (bright, dark x3, hairline, pale, peak) for the surfaces that index a layer: same slots, rose light
    readonly property var   roseLadder: [Qt.color("#E8E9EC"), Qt.color("#0E0B10"), Qt.color("#171219"), Qt.color("#8E8B92"), Qt.color("#8E939B"), Qt.color("#D4D7DC"), Qt.color("#F6F4F7")]
    readonly property var   keepLitState:   rose ? roseLadder : keepStateLayer
    readonly property var   keepLitLook:    rose ? roseLadder : lookLayer
    readonly property var   keepLitIce:     rose ? roseLadder : keepIceLayer

    // The floor (grammar s1c). ONE rule, two cases - not two materials.
    // Desktop-level surfaces (widgets) keep the canonical no-floor. Floating
    // surfaces sit over app windows and need a floor or the window reads
    // through. 0.90 chosen by measurement over a busy window, 2026-11-28.
    // 0.95 since 2026-11-28 (owner): 0.90 still ghosted. Direction A floor
    // mode "token" = Theme.elevated, NO sky crop. A floating surface that
    // keeps SkyBehind is on floor mode "b" (the sky IS the floor) and will
    // show the wallpaper brushing through - that is what this replaces.

    // ── ICON TIERS (grammar 9d), lane 1 2026-11-28. Read only by the redesign's icon
    // components (SetGlyph, SetAppIcon); nothing the bar or the lock screen loads reads them.
    readonly property int  iconSmallMax: 20    // <= this: the glyph alone; above it: the disc (ground, ring, glyph)
    readonly property int  iconMenu:     16    // a menu row, a compact row, a flyout control
    readonly property int  iconRow:      32    // a Settings row disc
    readonly property int  iconIndex:    22    // a Settings index entry disc
    readonly property real aGlyphFaint:  0.35  // the unreached part of a level glyph (Wi-Fi, volume) and
                                               // the drawing under an "off" slash
    readonly property real aSparkFill:   0.25  // the top of a spark chart's area fill (SetSpark; it was a bare 0.25)
    readonly property real aNone:        0.0   // fully clear: the clear end of a fade a painter draws at 0 (a Canvas
                                               // gradient, a Rectangle gradient); CutRect needs aClear instead
    readonly property real aSolid:       1.0   // fully opaque: a fill at full strength (the hovered ON switch)
    // the palette glyph's FOURTH dot (round 4; SetGlyph / SetDisc @DECO@): its other three are violetGlow, tealGlow,
    // plumGlow. indigoGlow on Glacier; on Magma indigoGlow = violetGlow = plum (#ff7847), so azureGlow (#ff5b3a)
    // keeps the four dots four colours. Read only by the icon components.
    readonly property color iconPaletteDot4: lookMagma ? azureGlow : indigoGlow

    // ── THE GLASS EDGE'S THREE COLOUR POOLS (GlassEdgeFine, the approved glass). They were literal
    // per-look vectors in GlassEdgeFine.qml; now tokens with the same values (to 1/255): Glacier plum /
    // teal / plum, Magma gold / the look seam / near-black. Read only by GlassEdgeFine. Lane 1.
    // Written as the exact floats the shader was given (a hex rounds to 1/255 and moved the dither).
    // vector3d, NOT color: a QColor keeps 16-bit channels (0.969 -> 0.968994), which moved the shader input and
    // flipped the glass dither by one level on every glass panel (verifier lane1 round 2, R2). Floats keep
    // the shader input exactly what the literal vectors gave it.
    // ── POOL DEPTH TINT (owner 2026-12-06: "make the plum/teal corner pools more visible") ──────────────
    // Peak alpha of the two corner pools GlassEdgeFine's bleed.frag draws (plum = poolA, teal = poolB). Were literals .100 / .070.
    readonly property real glassPoolPlumA:   0.100
    readonly property real glassPoolTealA:   glassWorn ? 0 : 0.070   // 12-12: no teal shows through the worn spots (the owner: no teal anywhere)
    // The third (bottom, plum-body) pool keeps its old alpha.
    readonly property real glassPoolBodyA:   0.085
    // Pool radii multiplier (1.0 = the old reach): +18 %. Shared by bleed.frag and swell.frag (they must agree).
    readonly property real glassPoolReach:   1.0
    // The swell (ground ramp, .84/.89/.93 alpha) thins to this alpha over the pools only; the body keeps its own.
    readonly property real glassPoolSwellA:  0
    // The seam (1 px outline) takes the pool colour near the pools: how far (0..1) and its alpha at full pick-up.
    readonly property real glassSeamPick:    0
    readonly property real glassSeamPickA:   0.65
    // ── SEPT GLASS (exact port of the Sep-06 widget glass: SeptPane / SeptGlassEdge / SeptMirrorEdge / SeptCutRect) ──
    // The VALUES those files read that differ from today's tokens, copied from quickshell-20260906/Theme.qml (1737-1745 rim/bloom
    // per elevation, 1447 sheen alpha). Everything else the port reads (panelMid, swellGround*, glaze*, glassLip*, reflect*, r0/r2/r3,
    // rimDisp*) has the same ice value as the Sep-06 file, so the port uses those tokens directly.
    readonly property real septE0Rim: 0.38;  readonly property real septE0Bloom:  0
    readonly property real septE1Rim: 0.58;  readonly property real septE1Bloom:  0
    readonly property real septE2Rim: 0.88;  readonly property real septE2Bloom: 20
    readonly property real septE3Rim: 1.10;  readonly property real septE3Bloom: 34
    readonly property real septGlassSheenA: 0.055
    readonly property vector3d glassPoolA: lookMagma ? Qt.vector3d(0.969, 0.659, 0.231) : Qt.vector3d(0.753, 0.376, 0.910)
    readonly property vector3d glassPoolB: lookMagma ? Qt.vector3d(lookSeam.r, lookSeam.g, lookSeam.b) : Qt.vector3d(0.251, 0.839, 0.969)
    readonly property vector3d glassPoolC: lookMagma ? Qt.vector3d(0.020, 0.008, 0.012) : Qt.vector3d(0.541, 0.227, 0.784)

    // ── INSTRUMENT ROLES (Lane 5 request, 2026-11-28: lanes/lane5/TOKEN_REQUESTS_FACEKIT.md). ──────────
    // The per-look literals FaceKit.qml carried, as named tokens with EXACTLY the same two values, so the
    // instrument faces render pixel-identical when FaceKit reads these (the lead's rule: a value already
    // right in both looks keeps both values). Read by FaceKit and the instrument parts only; nothing the
    // bar or the lock screen loads reads them.
    // NAME TRAP: Theme.instWarn is the ORANGE warn rung (FaceKit's `warn`); FaceKit.instWarn is the
    // instrument's warn as shown (gold on Magma). Theme.instHot is the hot shown with the gold warn.
    // Lane 5's first request file used other names for three of these: warnRung = instWarn,
    // hotRung = instHotRung, textFaint = instFaint.
    readonly property color instShelf:     lookMagma ? "#0d0403" : "#03080a"   // the ground under the cards
    readonly property color instSeam:      lookMagma ? "#6a2a1f" : "#3F86C2"   // seam / rim
    readonly property color instWarn:      lookMagma ? "#ff872e" : "#e68a45"   // the orange warn rung
    readonly property color instHotRung:   lookMagma ? "#f5d76e" : "#d96b3c"   // the hot rung
    readonly property color instGold:      lookMagma ? "#e8a021" : "#b07a2a"   // the gold rung
    readonly property color instPipHot:    rose ? "#E4E2E6" : "#d84e22"                           // a lit pip (one value, both looks)
    readonly property color instHot:       lookMagma ? "#ff5a36" : instHotRung // hot, beside the gold warn
    readonly property color instEdgeTop:   lookMagma ? Qt.rgba(1.000, 0.769, 0.627, 0.30) : Qt.rgba(0.839, 0.957, 1.000, 0.46) // bright top edge
    readonly property color instEdgeSide:  lookMagma ? Qt.rgba(0.745, 0.314, 0.173, 0.36) : Qt.rgba(0.431, 0.667, 0.843, 0.32) // side edge
    readonly property color instEdgeBot:   lookMagma ? Qt.rgba(1.000, 0.502, 0.204, 0.46) : Qt.rgba(0.157, 0.314, 0.471, 0.40) // foot edge
    readonly property color instLip:       lookMagma ? Qt.rgba(1.000, 0.471, 0.188, 0.14) : "transparent"                    // one-hair lip (Magma: heat rises)
    readonly property color instHi:        lookMagma ? Qt.rgba(1.000, 0.863, 0.784, 0.05) : Qt.rgba(0.933, 0.988, 1.000, 0.09) // highlight
    readonly property color instSheen:     lookMagma ? Qt.rgba(1.000, 0.627, 0.431, 0.03) : soften(Qt.color(lookLayer[5]), 0.055) // sheen
    readonly property color instLine:      lookMagma ? Qt.rgba(0.690, 0.298, 0.165, 0.40) : soften(Qt.color(lookLayer[4]), 0.40)  // instrument rule
    readonly property color instLineSoft:  lookMagma ? Qt.rgba(0.690, 0.298, 0.165, 0.24) : soften(Qt.color(lookLayer[4]), 0.24)  // separators
    readonly property color instPipOff:    lookMagma ? Qt.rgba(0.588, 0.227, 0.133, 0.42) : soften(Qt.color(lookLayer[4]), 0.32)  // an unlit pip
    readonly property color instLit:       lookMagma ? "#ffb27a" : Qt.color(lookLayer[6])                                        // the peak of a lit part
    readonly property color instGlow:      lookMagma ? Qt.rgba(1.0, 0.471, 0.157, 0.36) : soften(Qt.color(lookLayer[0]), 0.34)    // glow off a lit part
    readonly property color instScroll:    lookMagma ? Qt.rgba(1.0, 0.529, 0.180, 0.26) : Qt.rgba(0.902, 0.800, 0.660, 0.26)     // scrollbar thumb
    readonly property color instScrollHot: lookMagma ? Qt.rgba(1.0, 0.529, 0.180, 0.50) : Qt.rgba(0.902, 0.800, 0.660, 0.48)     // scrollbar thumb, hot
    readonly property color instFocus:     lookMagma ? "#ffb27a" : Qt.color(lookLayer[0])                                        // focus ring
    readonly property color instMuted:     lookMagma ? "#dacdc6" : textMuted   // tinted muted text
    readonly property color instDim:       lookMagma ? "#b49f95" : keepTextDim     // tinted dim text
    readonly property color instFaint:     lookMagma ? "#8c776d" : "#7d88aa"   // the faintest label, below dim

    // ── RESTORED 2026-11-28, verbatim from ff0dbbf ──────────────────────
    // Lost when a stale Theme.qml was pushed over live in be8bddb. My first
    // restore took only the FIRST line of each declaration, which truncated
    // three two-line ternaries (plateTop/plateMid/plateEdge) and stopped the
    // file parsing - three reloads failed silently while the old generation
    // stayed on screen. Taken verbatim this time.
    // ── THE START CARD'S OWN MEASURES ────────────────────────────────────
    // The approved Start render (.preview-home/shots/StartCanon*.png) was
    // drawn with the grammar's ORIGINAL numbers: a 560 column and the s4
    // row ladder 36/44/56/72. Measured off the render: the card is exactly
    // 608 x 672 (560 + 2 x s8). `wColumn` was later raised to 680 for the
    // Settings window and `rowCompact..rowHero` are aliased to the live
    // settings rows (40/64/76/96), so using THOSE here would build a card
    // 120 px wider than the one that was approved. These carry the render's
    // values without moving anything Settings reads.
    readonly property int wStart:        560  // Start content column (card = wStart + 2*s8 = 608)
    readonly property int gramRowCompact: 36  // grammar s4: dense lists, search results
    readonly property int gramRowBase:    44  // grammar s4: the default list row
    readonly property int gramRowRoomy:   56  // grammar s4: a row with a subtitle; the hero search field
    readonly property int gramRowHero:    72  // grammar s4: the one row a surface leads with

    // The script hero and the line-height ladder (grammar s6b). Every line
    // height sits on the 4 px grid.
    readonly property real heroScriptMul: 1.6
    readonly property int  tHero: Math.round(tDisplay * scriptScale * heroScriptMul)   // 64: the Start greeting only
    readonly property int  opticalScript: s2   // Caveat's capital overshoot: an optical nudge, never layout
    readonly property int  lhHero:    56
    readonly property int  lhDisplay: 40
    readonly property int  lhTitle:   28
    readonly property int  lhHead:    24
    readonly property int  lhLabel:   16

    // The app plate (grammar s6c / 9c2). FOLLOWS THE LOOK (owner 2026-11-28: "Icons must follow
    // the active theme... On Magma they must use the Magma accent tokens; on Glacier, glacier").
    // It was derived from the ICE ramp in both looks, on the belief that the house app icons were
    // fixed teal; they are not: Magma has its own app icons (the NYXUS-Magma overlay, ground
    // #261c1a -> #0d0b0a), which the Start menu now shows on Magma (LookIcons.qml). A plate drawn
    // here for a bare logo sits beside those, so on Magma it is their ground, from the Magma
    // surface tokens; on Glacier it is unchanged.
    // MAGMA, second pass (2026-11-28, both-looks verifier on All apps and search): a plate that was
    // only the dark surface could not be told from the card, so an outside app's icon read as a bare
    // disc. The Magma app icons light their plate from the top with the look's glow (their SVG: a
    // 0.30 bloom of #ffa500 over the ground, and a 0.22 edge of the same). The drawn plate does the
    // same from the same token (tealGlow is that amber on Magma).
    // ── MIDNIGHT INK palette (the mock: scratch/midnight-ink-1207/page/css/theme.css) ─────────────────────────────────────────
    readonly property color textSoft:       "#D4CDC3"          // --inkSoft (the body tier between value and label)
    readonly property color matteWarn:      "#F0A33C"          // --warn: muted amber, the only warm
    readonly property color matteWarnGlow:  "#ECC489"
    readonly property color matteWarnDeep:  "#5A4018"
    readonly property color matteCrit:      "#E0A05A"          // --crit
    readonly property color iceHi:          "#F6F4F7"          // --iceHi
    readonly property color iceDeep:        "#1A171D"
    readonly property color iceHaze:        "#0B1A1C"
    readonly property color duskInk:        "#B8B5BC"          // --dusk
    readonly property color selWash:        Qt.rgba(220/255, 218/255, 224/255, 0.12)
    readonly property color selRing:        Qt.rgba(236/255, 234/255, 238/255, 0.34)
    readonly property color hoverWashMi:    Qt.rgba(226/255, 229/255, 234/255, 0.045)
    readonly property color pressWashMi:    Qt.rgba(226/255, 229/255, 234/255, 0.08)
    // ── CONTENT COLOUR vs INTERFACE COLOUR (polish-1207 C2, the owner 12-07 ~04:40) ──────────────────────────────
    // His report: "everything blends together because there is too much gray and single-tone cyan ... metrics,
    // graphs, icons and active states have no clear visual contrast." Measured, he is right, and the cause is
    // here: `miCats` below WAS six shades of one cool grey-blue (#BFEFF4 #7FC4CC #9DB2D8 #6E8FA8 #B8C6D6
    // #8FA8C4), and `plumLit`/`violetLit`/`indigoLit` were all remapped into that same family — so three named
    // HUES and six CATEGORIES all came out as the same colour. A pie chart of six greys is not a pie chart.
    //
    // THE RULE THIS KEEPS (theme-blend-with-glass, 12-06: he rejected "Patina" as "all like a green color" and
    // set "no single dominant accent hue ... nothing jumps out of the glass's colour family"):
    //   INTERFACE colour — buttons, toggles, focus, selection, nav — stays the ONE ice accent. Untouched.
    //   CONTENT colour — series, categories, metrics, thresholds — may separate, because telling two lines
    //   apart is INFORMATION, not decoration. This is his own content-vs-interface principle.
    // Every stop below is taken from `iceLayer` (the glass's own 7 stops: #33EEFF #123C80 #2B0C80 #6A2EC8
    // #2E92E8 #F7A2FF #FAF6FF) lifted to read on a near-black card, plus `copper` — which rule 43 names as the
    // system's second accent ("ice/Glacier + copper") and which the Ink pass had switched off
    // (`weave: rose ? accentIce : copper`). Nothing is invented; it squints back into the glass.
    // WARM IS NOT A CATEGORY. Measured 12-07: copper #E08A52 is 10 deg of hue from statusWarn #E0B072 and 7 deg
    // from statusDanger #E0A05A. A copper "category 5" next to an amber "this is a real warning" is the same
    // colour to the eye, and an ambiguous palette is WORSE than a flat one. So warm gets exactly one job in
    // this system — "this matters" (thresholds, and the single live/now mark) — and never means "series 5".
    // The categories are therefore a COOL HUE LADDER, 21 to 42 deg apart and 5.8:1 to 13:1 on the card:
    readonly property var   miCats:         ["#E4E2E6", "#A8A4AC", "#A4AAB2", "#7A767E", "#D4D7DC", "#F2F0F3"]
    //                                        cyan 186   azure 207  violet 259 orchid 301 steel 213  pale
    // the same six as a DIM pair for fills / grounds that sit under their own line
    readonly property var   miCatsDim:      ["#4A484E", "#3E3C42", "#3E4148", "#36343A", "#4A4D54", "#56545A"]
    // ── THRESHOLD SCALE ──────────────────────────────────────────────────────────────────────────────────────
    // A reading that is fine is COOL; amber appears only once a number genuinely matters, which is the owner's
    // 12-07 1:30 AM rule ("amber ONLY for real warnings") expressed as a scale instead of a single colour.
    //   < 60 %  ice-dim      the normal state
    //   < 80 %  cool steel   climbing, worth a glance, still not a warning
    //   < 92 %  amber        a real warning
    //   >= 92 % deep amber   critical
    function inkThresh(f) {
        return f < 0.60 ? theme.keepAccentIceDim
             : f < 0.80 ? theme.miCats[5]
             : f < 0.92 ? theme.statusWarn
                        : theme.statusDanger;
    }
    // the second accent, named so a caller can ask for it on purpose. INTERFACE use stays sparing (the "now"
    // mark, a second series, a header rule) — never a button, never a focus ring; those are ice.
    readonly property color accentWarm:     "#B8B5BC"
    readonly property color accentWarmDim:  "#3A363E"
    // ── PINNED: the plate behind an outside app's bare logo ──────────────────────────────────────────────────
    // `AppIconRule` is reachable from `Bar.qml`, so this is one of the few places a theme token escapes onto
    // the BAR. When plumLit got its orchid stop back, a pixel diff of the bar strip caught the Chromium
    // launcher icon turning from blue-grey to pink. The owner, 12-06 ~02:00: "bar is fine for now, it is getting
    // redesigned anyways ... no bar changes until the redesign." So this holds plumLit's 12-07 a7ab95b4 value
    // and is read by BOTH AppIconRule and SetAppIcon, so the icon is the same colour everywhere it is drawn.
    // When the bar redesign lands, point it back at plumLit.
    readonly property color iconPlateChromium: "#8E939B"

    // ══ APP IDENTITY (polish-1207 D, the owner 12-07 ~05:00) ════════════════════════════════════════════════════
    // "break it all up so it's separate but flows as one ... it's almost all one colour ... not alive ... plain
    // ... seems like it was just thrown together."
    //
    // THE CAUSE, found in one line: `FaceKit.instAcc` is `Theme.rose ? Theme.accInk : ...` — ONE colour, read at
    // 30 sites in 24 files. Every app already HAS an identity on its icon (the per-app strip in `matteHues`,
    // and `Launcher.tileCore` maps ~20 apps to their own tone) — and then the moment you open the app that
    // identity vanishes and every window's "active" colour is the same ice. So the desktop looks varied and the
    // system looks monotone, which is exactly what he is describing.
    //
    // THE SHAPE: identity in the ACCENT, unity in the MATERIAL.
    //   separate — each app's marker, selected row, focus ring and primary series take ITS hue
    //   one      — glass, wells, tiles, shadows, hairlines, type and spacing stay byte-identical everywhere
    // That is how a system reads as alive without reading as a box of crayons, and it changes nothing about
    // the materials the owner has already approved.
    //
    // THE WHEEL: 11 stops, 186 to 322 deg — the glass's OWN arc (iceLayer spans #33EEFF 187 -> #2E92E8 207 ->
    // #6A2EC8 262 -> #F7A2FF 292). Generated at a held lightness and chroma, not hand-picked, so no stop jumps
    // out: 5.9:1 to 12.7:1 on the card. NO GREEN (he rejected "Patina" for being "all like a green color" and
    // said it again on 12-07) and NO WARM — warm stays reserved for "this matters" (see inkThresh), because
    // copper measures 7-10 deg from the warning ambers.
    readonly property var appHue: ["#E4E6EA", "#DADDE1", "#D0D3D8", "#C6CACF", "#BCC0C6", "#B2B7BD",
                                   "#A8ADB4", "#9EA4AB", "#949AA2", "#8A9099", "#808790"]
    readonly property var appHueDim: ["#4A4D54", "#46494F", "#42454B", "#3E4147", "#3A3D43", "#36393F",
                                      "#33363B", "#303338", "#2D3035", "#2A2D32", "#272A2F"]
    //          0 cyan  1 sky  2 azure  3 steel  4 indigo  5 blue-violet  6 violet  7 purple  8 orchid  9 magenta  10 pink
    // Related apps sit on neighbouring stops so the family still reads as a family: time/sky together, storage
    // together, writing together, media together.
    readonly property var appHueIndex: ({
        "nyxus-clock": 0, "nyxus-weather": 1, "nyxus-condition": 1,
        "nyxus-files": 2, "nyxus-archive": 2,
        "nyxus-sysmon-gtk": 3, "computer": 3, "nyxus-hardware": 3,
        "nyxus-store": 4, "nyxus-help": 4,
        "nyxus-calculator": 5, "nyxus-editor": 5,
        "nyxus-notes": 6, "nyxus-reader": 6,
        "nyxus-calendar": 7, "nyxus-clipboard": 7,
        "nyxus-brain": 8, "nyxus-screenshot": 8,
        "nyxus-media": 9, "nyxus-viewer": 9,
        "nyxus-mail": 10, "nyxus-cards": 10
    })
    function appAccent(key) {
        var i = theme.appHueIndex[String(key)];
        return i === undefined ? theme.keepAccentIce : theme.appHue[i];
    }
    // ── SETTINGS SECTIONS (polish-1207 K) ────────────────────────────────────────────────────────────────
    // Settings is the largest surface in the system — twelve sections, ~70 pages — and it had no identity at
    // all: every page, every nav row and every marker was the same ice. Each section now takes a stop from
    // the SAME wheel the apps use, so moving from Network to Personalization actually looks like moving
    // somewhere. Related sections sit on neighbouring stops; the materials do not change at all.
    readonly property var settingsHueIndex: ({
        "time": 0, "network": 1, "condition": 1, "devices": 2,
        "system": 3, "developer": 3, "apps": 4, "privacy": 5,
        "access": 6, "personal": 7, "updates": 8, "about": 9, "accounts": 10
    })
    function settingsAccent(id) {
        var i = theme.settingsHueIndex[String(id)];
        return i === undefined ? theme.keepAccentIce : theme.appHue[i];
    }

    function appAccentDim(key) {
        var i = theme.appHueIndex[String(key)];
        return i === undefined ? theme.keepAccentIceDim : theme.appHueDim[i];
    }
    // 12-09 (the owner, head): glacier-white ramp, was teal #244B51->#5FA6AF->#BFEFF4. Meter fills / graph fills /
    // dial arcs read as cool silver->glacier white on the dark glass, no neon teal. statusOk (dots, 'ok', bars) too.
    // 12-09 (the owner, head): copper -> blue. Meter/arc/graph fills rise from copper through to cobalt blue.
    readonly property var   miFillRamp:     ["#1A171D", "#6A666E", "#CFCCD3"]
    readonly property color statusOk:       "#D4D7DC"
    readonly property color statusWarn:     "#F0A33C"
    readonly property color statusDanger:   "#E2525C"
    readonly property color windowGlow:       "#050407"
    readonly property color keepWindowGlowStrike: "#CFCCD3"
    readonly property color windowGlowDeep:   "#050407"
    readonly property color keepWindowRimA:       "#BDBAC2"   // 12-09 the owner "go ahead": the focus ring is metal - champagne
    readonly property color keepWindowRimB:       "#5A5660"   //   ... sweeping into bronze (was teal #5E9299/#46747B)
    readonly property color keepWindowRimDark:    "#1A171D"
    // ── THE THREE NAMED HUES, GIVEN THEIR NAMES BACK (polish-1207 C2) ────────────────────────────────────────
    // These three are what actually paint the icon ramps (GlyphIcon, SetDisc, Launcher app tones), the graph
    // palettes (CalcGraph), the Hardware categories and the editor's syntax colours — about 20 call sites.
    // The Ink pass mapped all three into one cool family: plum #9DB2D8 (blue-grey), violet #7FC4CC (teal),
    // indigo #6E8FA8 (blue-grey). Three HUES rendering as one colour is the whole of "too much gray and
    // single-tone cyan": an icon ramp that should sweep cyan->violet swept grey->grey.
    // They now take their own stop from the glass's ladder (iceLayer #2E92E8 azure, #6A2EC8 violet, #F7A2FF
    // orchid), lifted to read on a near-black card. 21 to 42 deg apart, so a ramp is a ramp again, and every
    // one of them is a colour the glass itself is made of.
    readonly property color keepIndigoLit:      rose ? "#B8B5BC" : indigoGlow     // azure  207
    readonly property color keepVioletLit:      rose ? "#B8B5BC" : violetGlow   // 12-10 pearl (was pewter-lavender #ABA4C2)     // 12-09: pewter-lavender (was #9B7BE0)
    readonly property color keepPlumLit:        rose ? "#C8B6C6" : plumGlow       // 12-09: platinum with a whisper of the glass plum (was orchid #D98FD8)
    readonly property color keepVioletFill:     rose ? "#1A171D" : violet   // 12-10 smoke (was violet #43356B)         // the violet ground under its own line
    readonly property color keepVioletDark:     rose ? "#241C3E" : violetDeep
    readonly property color keepOkMi:           rose ? statusOk : ok
    readonly property color warnMi:         rose ? statusWarn : warn
    readonly property color dangerMi:       rose ? statusDanger : danger

    // ── THE THREE MATERIALS: tokens (the owner brief 3, 12-06 11:55 PM; the fixed set, plus the grain strength) ────────────────────────
    // Glass shell (untouched) > MatteTile (raised) > MatteWell (recessed). One accent: ice. Three text tiers.
    readonly property color matteWellDeep:     "#070609"
    readonly property color matteWell:         "#0C0A0E"
    readonly property color keepMatteControl:      threeBlacks ? keepTbRaisedTop : "#17141B"   // 12-11 three blacks (was "#17141B")
    readonly property color keepMatteControlHover: threeBlacks ? keepTbRaisedTop : "#211D25"   // 12-11 three blacks (was "#211D25")
    // 12-10 GLASS WELLS (owner 8 AM: "these colours stop me seeing the glass look ... I wanted that glass look on some of this
    // stuff"): every MatteWell/RoseWell (clock face, world tiles, graph beds, weather plates, app wells) is CLEAR GLASS over the
    // card - see-through fill, glaze, lit top edge, dark foot lip - instead of an opaque matte fill. false = the matte wells back.
    readonly property bool glassWells: true
    // 12-10 ORCHID (the owner: "lets do 2 and 3"): ONE lit colour, a brighter cousin of the plum glass, ONLY for what is on, now,
    // selected, today, playing, due or chosen (the old copper "weave" meaning). Everything else stays pearl + blacks.
    // false = the pearl/black accents back.
    readonly property bool orchidAccent: false   // 12-10 9:41 the owner: "its everywhere get rid of it asap" - orchid OFF; accents back to pearl/black
    // 12-10 THE ONE LIGHT (the owner "lets do 2 and 3"): every glass surface lit from the top-left (pearl edge + glow), its
    // bottom-right edges in plum, and one soft sheen across it when it appears (none with Reduce motion). false = off.
    readonly property bool glassLight: true
    readonly property color orchidLit:   "#C48BBE"   // text / glyph / lit end on dark (7:1 on the wells)
    readonly property color orchidMid:   "#8E4C86"   // rings, borders, marks
    readonly property color orchidDeep:  "#3A1A37"   // the start of a fill
    // 12-10 (the owner 8:10 AM "darken the main glass more so that plum looking colour in the corner is darker"): the Bleed's
    // colour pools (plum #ae206c top-left, teal, plum foot) at half strength on every glass surface. The bar opts out
    // (BarSeam bleedScale 1) so its layered plum is unchanged. 1.0 = as before.
    // 12-10 8:15 AM the owner: "it lost that plum look, it went back to that teal look" -> keep the plum, make it DEEPER:
    // plum pools near full, the teal pool cut, and the glass ground moved from teal-black to plum-black.
    readonly property real glassBleedDim: 0.85
    readonly property real glassTealCut: 0.8
    // richglass-1212: the ONE switch and the ONE colour of the rich dark plum glass (every SeptGlassEdge body). The
    // lock screen and the greeter draw GlassEdge, not SeptGlassEdge, so they read neither; the bar opts out (BarFiveLayer). Undo: `glass_rich` false.
    readonly property bool  glassRich: mxBleed && (highContrast || Prefs.glassRich)
    // the darker plum COLOUR only (the glass body), shapes untouched: on with glass_rich or with glass_tone alone
    readonly property bool  glassTone: mxBleed && (Prefs.glassRich || Prefs.glassTone)
    // the ORIGINAL glass + a worn black glass over it (SeptGlassEdge veil); wins over the dark tone body
    readonly property bool  glassWorn: mxBleed && Prefs.glassWorn && !Prefs.glassRich
    // corners-1218 (the owner, P1-T7 cycle 2: "keep the current glass theme ... have that color in the corners show just a bit
    // more"). The glass is the one on his machine: the middle stays true black and the plum stays in the corner pools. Two small
    // lifts, colour and reach, nothing else:
    //   glassRichPlum    the pools' peak colour, the SAME plum a quarter brighter (it was 16.5, 4.4, 15.3 = #11040F; hue kept)
    //   glassCornerGain  how far a card's / panel's pools reach toward their peak (StartSlab.richGain; it was 1). The pools'
    //                    shapes are untouched, so where the glass was black it is still exactly black.
    // Undo: put 16.5, 4.4, 15.3 and 1 back.
    // T-0181 (the owner, 12-23 11:00 PM: "get my layed glass color back"): both are back at the owner's pick of 12-12, the
    // layered glass as the bar and the glass planet wear it (16.5, 4.4, 15.3 = #11040F and a reach of 1). The lift above
    // (20.6, 5.5, 19.1 and 1.3, 12-18) read as purple on a whole desktop of glass.
    readonly property color glassRichPlum: highContrast ? "#000000" : Qt.rgba(16.5/255, 4.4/255, 15.3/255, 1)
    readonly property real  glassCornerGain: 1.0
    // a lit day in the Calendar is a feathered pool of velvet plum #4C0C5C behind its date (never a box)
    // T-0185 (the owner, 2026-12-24: "theres purple in my system as well that all needs to go too system wide", "i wanted
    // it how how it looked not that long ago before the purple"): that velvet plum #4C0C5C had become every app's fill
    // for its own chosen thing (a key of the Calculator, the chosen note, a crest, a disc), a purple slab ON the glass.
    // The owner then picked the Control Board's wine from pictures as the ONE accent ("no i wanna keep our layered look
    // not change it but add that same color throught the system wherre ever it would look best"; of the picture with
    // it: "this is the winner"). So in the black-from-the-glass look a pool is that wine, 52,14,40: small things lying
    // on the glass carry it (today's glow, the operator keys and "=", the chosen note's and an empty page's disc, a
    // crest), and the glass itself is not touched. Two more values of the same wine: wineLine for a hairline or an
    // edge, wineGraph for a small graph, meter or progress line that has no status meaning. Never a window ground, a
    // big fill, an icon, body text or a status colour. The plum keeps its own name for the bar's threads (sbPlum), and
    // the older looks keep their pool. Undo: calTodayPool: velvetPlum.
    readonly property color velvetPlum:   Qt.rgba(76/255, 12/255, 92/255, 1)
    readonly property color poolGlass:    highContrast ? "#1A1A1A" : Qt.rgba(52/255, 14/255, 40/255, 1)
    readonly property color wineLine:     highContrast ? "#C8C8C8" : Qt.rgba(112/255, 24/255, 72/255, 1)
    readonly property color wineGraph:    highContrast ? "#C8C8C8" : Qt.rgba(157/255, 58/255, 111/255, 1)
    // T-0215 THE BOARD'S FRAME ON THE GLASS (the owner, 2026-12-24, of the Control Board: "i though this with my layed
    // glass look would have went really well togther"). A card of an app is the Board's card: a hairline of wineLine
    // with the card's name set into it (BoardFrame.qml). These are its strengths, measured on the Board: the line at
    // rest and under the pointer. The owner, the same day, with the glass ball in hand: "i want this exact look of the
    // layed glass ... then we can add where ever that color form the control hub would fit". So the glass comes first:
    // at rest a card is the LINE ONLY, and the window's one black glass, its corner light and the pool at its foot
    // stand untouched inside it. Only the card under the pointer takes a breath of poolGlass under its name
    // (boardPoolLitA, gone within boardPoolReach). High contrast: the line is the plain grey wineLine already is,
    // and the breath is left out.
    readonly property real  boardLineA:     0.80
    readonly property real  boardLineLitA:  1.0
    readonly property real  boardPoolLitA:  highContrast ? 0 : 0.34
    readonly property int   boardPoolReach: 150      // px: how far down a card the breath runs before it is gone
    // The ONE fill of a meter that says how much of something is used or done (a drive, memory, the processor, a
    // download): the wine at its root running into copper at the reading, and the figure beside it in that copper.
    // The owner, 2026-12-24, of Files' foot bar, which ran so when a drive was getting full: "i still want that color on
    // things like that or whatever i love that color". The copper is that bar's (mxEmber #E2733F). Copper alone is
    // never a warning any more: a reading that is really wrong (a drive nearly full) ends in lmBad and says so in words.
    // Sliders, a player's position and a battery's level are not such meters and stay white. MbBar { meter: true }.
    readonly property color meterWine:    highContrast ? "#8A8A8A" : poolGlass
    readonly property color meterCopper:  highContrast ? mbW : mxEmber
    readonly property color calTodayPool: mxBleed ? poolGlass : velvetPlum
    // The light that falls from the hairline over the head card of Settings (Home, a room, a page's own stage): how
    // much of swaPlumLit it is at the card's top; it is gone by the card's foot. It was 0.085, which stood on the glass
    // as a grey sheen: 24,21,26 at the card's top where the window's own glass is 13,10,16 (the owner, 2026-12-24, of
    // Settings Home: "looks a little little then what you showed me"). Now the card reads as the same black glass, one
    // step over it at its top; the pale hairline along its top edge is as it was. Undo: 0.085.
    readonly property real  stageLightA:  0.006
    // one-surface-1212 (the owner 12-12): ONE glass surface per panel. The panel's glass is the only surface; a section, a row,
    // a tile, a reading's bed, a dish or a glyph's disc inside it draws NOTHING at rest (MbPool `plain`), so the panel reads as
    // the blank widget card with its content printed on it. The glass, its colours and every content token are untouched.
    // What still draws: the pool under the pointer / on a press, a chosen state, and a control's own body (a button, a field,
    // a switch). Undo: settings `glass_one_surface` false.
    readonly property bool  oneSurface: mxBleed && (highContrast || Prefs.glassOneSurface)
    // The mark on the chosen item (MbMark): a bar of white light, solid at its foot and fading up. Undo: settings `chosen_mark` "point".
    readonly property bool  chosenBar:   mxBleed && Prefs.chosenMark !== "point"
    readonly property int   mbMarkW:     3        // the bar's thickness
    readonly property int   mbMarkInset: 7        // how far it stops short of the row's ends
    readonly property real  mbMarkFade:  highContrast ? 0.60 : 0.12     // its light where it thins out
    // White app icons (IconWhiten): other programs' coloured icons drawn without their colour. Settings `icons_white`, off by default.
    readonly property bool  whiteIcons:         mxBleed && Prefs.iconsWhite
    readonly property real  iconWhitenLift:     0.22     // lifted towards white
    readonly property real  iconWhitenContrast: 0.30
    readonly property color glassWellTop:      Qt.rgba(246/255, 244/255, 247/255, 0.045)
    readonly property color glassWellMid:      Qt.rgba(20/255, 14/255, 24/255, 0.16)
    readonly property color glassWellFoot:     Qt.rgba(4/255, 3/255, 6/255, 0.42)
    readonly property color glassWellRim:      Qt.rgba(214/255, 218/255, 224/255, 0.13)
    readonly property color glassWellEdgeLit:  Qt.rgba(246/255, 244/255, 247/255, 0.34)
    readonly property color glassWellGlaze:    Qt.rgba(246/255, 244/255, 247/255, 0.065)
    readonly property color glassWellLip:      Qt.rgba(0, 0, 0, 0.55)
    readonly property color keepMatteHairline:     Qt.rgba(214/255, 218/255, 224/255, 0.07)
    readonly property color matteShadowInner:  Qt.rgba(0, 0, 0, 0.45)
    readonly property real  matteGrainA:       0.03                 // monochrome noise, 2 to 3 % (textures/matte-grain.png)
    // ── polish-1207 P1 · THE SECOND HAIRLINE ────────────────────────────────────────────────────────────────────────
    // The mock has TWO, and the difference is what tells a CONTROL from a CONTENT WELL:
    //   --hair       rgba(200,220,255,.07)  the big wells that hold data (a list, a page, a graph, a grouped section)
    //   --hairStrong rgba(200,220,255,.12)  the control-sized surfaces (.tg track, .cb, .radio, .field, .btn.second,
    //                                       the chosen .seg button, .pill)
    // Only the first was ported on 12-07, so every control went out wearing the big-well hairline and read washed
    // out: a switch you cannot find in a row (P2), a Filter box that looks like empty space, a seg with no track.
    // A control is small, so its edge carries proportionally less ink — it needs the heavier line to read at all.
    readonly property color keepMatteHairStrong:   Qt.rgba(214/255, 218/255, 224/255, 0.12)
    readonly property color matteSheen:        Qt.rgba(226/255, 229/255, 234/255, 0.06)   // --sheen:   a raised control's 1 px top line
    readonly property color keepMatteSheenHi:      Qt.rgba(226/255, 229/255, 234/255, 0.10)   // --sheenHi: the same, hovered / on a knob
    // ── polish-1207 P2 · THE SWITCH ─────────────────────────────────────────────────────────────────────────────────
    // Rendered 12-07 04:00 (fence polish-a, Settings > Sound): OFF was a flat matteControl knob on a matteWell track
    // (~1.1:1 — the row looked like it had no switch), and ON was a BLACK knob punched out of a flat ice slab. The
    // mock's `.tg` is the opposite way round: the knob is the lit part when it is on.
    readonly property color matteKnobTop:      "#2E2A36"   // .tg::after              rest knob, 180deg to foot
    readonly property color matteKnobFoot:     "#17151D"
    readonly property color matteKnobOnTop:    "#F8F4ED"   // .tg[aria-checked]::after on knob — near-white, not a hole
    readonly property color matteKnobOnFoot:   "#E3D8C5"
    readonly property color matteTrackOnFoot:  orchidAccent ? "#5A2A54" : "#050407"   // .tg[aria-checked] track  90deg from this to accentIceDim
    readonly property color matteThumbTop:     "#F8F4ED"   // .sl .th                 the slider pearl, 180deg to foot
    readonly property color matteThumbFoot:    "#DFD4C1"
    readonly property color matteThumbRing:    Qt.rgba(5/255, 4/255, 7/255, 0.7)    // the dark 1 px collar that seats it
    // ── polish-1207 P3 · THE TRACK ──────────────────────────────────────────────────────────────────────────────────
    // --trackOff: the groove a slider, a meter or a progress bar runs in. The sliders and the Monitor / Files / Vitals
    // meters were drawing a bare hairline, so a value at 20 % was indistinguishable from a value at 0.
    readonly property color matteTrackOff:     threeBlacks ? keepTbDeepFoot : Qt.rgba(226/255, 229/255, 234/255, 0.07)   // 12-11 three blacks (was Qt.rgba(226/255, 229/255, 234/255, 0.07))
    // 12-09 (owner, head): glacier white, not neon teal. These drive weave/icePrime (dial arcs, graph lines,
    // 'now' marks, active states). He wants luxury eye-candy that reads with the dark glass — the refined ice of
    // the flyout, not the bright #BFEFF4 cyan. accentIce = the glacier highlight, accentIceDim = cool silver.
    // 12-09 (the owner, head): cobalt blue = the cool data accent (arcs, series, meters, 'ok'); pairs with copper weave.
    // 12-09 TWO-TONE (the owner: "too much of the same colour"): PLATINUM is the second metal - edges, icons, rest, ok.
    // Copper / champagne only for what is live, selected, hot or an amount.
    // 12-10 THREE BLACKS: onyx (recess: wells, tracks), jet (controls), smoke (raised / on / selected).
    readonly property color blackOnyx:        "#050407"
    readonly property color blackJet:         "#0E0C11"
    readonly property color blackSmoke:       "#1A171D"
    // ── 12-11 THE THREE BLACKS (owner 12-11 ~2:00 AM, three-blacks-1211) ─────────────────────────────────────────────────
    // The plum glass stays exactly as it is; everything that SITS ON it is one of three near-blacks, neutral (no plum
    // cast on the controls), slightly see-through so the glass shows, told apart by lightness: rendered over the glass they are OKLCH
    // Deep L .13 / Body L .19 / Raised L .25 (hover .28), chroma <= .003 (neutral, a breath warm; never brown, navy or
    // plum), even steps of .06. Each is a MATERIAL (MatteWell role): Deep is inset (inner top shadow, lit foot lip),
    // Body has a quiet top highlight, Raised a top highlight + foot shade + a short soft shadow onto what it sits on.
    //   DEEP    wells and sunken things: search / text fields, slider + meter grooves, data beds, a switch track when off
    //   BODY    cards and tiles on the glass: Settings cards / rows, quick tiles, widget inner tiles
    //   RAISED  what you touch: buttons, a hovered row, the selected tab / item, a switch track when on
    // ON / selected / focus = LIGHT, not colour: a cream (#EDE3D1) rim and a soft inner glow on the Raised black.
    // 12-11 ~2:30 AM (owner, on the live screen: "still those tiles need to be BLACK ... and glass over them"): the steps
    // read as charcoal grey next to the near-black glass. The whole scale moved to MODE blacks - rendered Deep ~4,
    // Body ~10, Raised ~15, hover ~17 sRGB, nothing above ~17 - and the SEPARATION now comes from edges + glass:
    // hairline rims (a touch stronger), Deep's inset lip, Raised's drop shadow, and CrystalCover over the key blacks.
    // Hover = the rim and sheen brighten, not a grey fill. (The OKLCH L figures above were the first, lighter scale.)
    // threeBlacks false = the 12-10 surfaces back (one-step rollback).
    readonly property bool  threeBlacks:      true
    readonly property color keepTbDeepTop:        solidify(Qt.rgba(4/255, 4/255, 4/255, 0.94))   // 12-11 2:30 AM MODE blacks (was 7,6,6 .92)
    readonly property color keepTbDeepFoot:       solidify(Qt.rgba(4/255, 4/255, 4/255, 0.94))   // (was 8,8,7 .92)
    readonly property color keepTbBodyTop:        solidify(Qt.rgba(10/255, 10/255, 10/255, 0.94))   // (was 23,22,21 .90)
    readonly property color keepTbBodyFoot:       solidify(Qt.rgba(9/255, 9/255, 9/255, 0.94))   // (was 20,20,19 .90)
    readonly property color keepTbRaisedTop:      solidify(Qt.rgba(16/255, 16/255, 16/255, 0.94))   // (was 38,37,36 .92)
    readonly property color keepTbRaisedFoot:     solidify(Qt.rgba(14/255, 14/255, 14/255, 0.94))   // (was 34,34,33 .92)
    readonly property color keepTbRaisedHotTop:   solidify(Qt.rgba(17/255, 17/255, 17/255, 0.94))   // Raised under the pointer: one hair up - the rim + sheen do the rest (Gate 2: 18 -> 17 so a hovered crystal button stays <= 17; was 45,45,44 .93)
    readonly property color keepTbRaisedHotFoot:  solidify(Qt.rgba(16/255, 16/255, 16/255, 0.94))   // (Gate 2: 17 -> 16; was 42,41,40 .93)
    readonly property color tbShade:          Qt.rgba(0, 0, 0, 0.55)                  // Deep: the 1 px inner shadow under its top edge (+ a short fall)
    // graphite hairlines (thin, cool-neutral grey; never a glow)
    readonly property color keepTbEdgeDeep:       Qt.rgba(178/255, 174/255, 168/255, 0.18)   // 12-11 2:30 AM: edges carry the separation now (was .14)
    readonly property color keepTbEdgeBody:       Qt.rgba(178/255, 174/255, 168/255, 0.16)   // (was .12)
    readonly property color keepTbEdgeRaised:     Qt.rgba(184/255, 180/255, 174/255, 0.21)   // (was .17)
    readonly property color keepTbEdgeHot:        Qt.rgba(206/255, 202/255, 196/255, 0.36)   // (was .30)
    readonly property color keepTbSheen:          Qt.rgba(244/255, 240/255, 234/255, 0.08)  // Raised: 1 px top highlight (6-9 % pearl); Body uses it at 0.6
    readonly property color keepTbSheenHot:       Qt.rgba(244/255, 240/255, 234/255, 0.16)   // hover: the sheen brightens (was .12)
    readonly property color tbFootShade:      Qt.rgba(0, 0, 0, 0.32)                     // Raised: 1 px bottom shade (its thickness)
    // 12-11 Gate 2: on the MODE blacks a Deep groove (slider / meter / range) vanished - it is a recessed CHANNEL now:
    // a hairline round its mouth and a lit lip along its floor
    readonly property color keepTbGrooveRim:      Qt.rgba(214/255, 208/255, 198/255, 0.16)
    readonly property color keepTbGrooveLip:      Qt.rgba(244/255, 240/255, 234/255, 0.16)
    readonly property color keepTbDeepLip:        Qt.rgba(244/255, 240/255, 234/255, 0.05)   // Deep: the faint lit lip along its foot
    readonly property color tbDrop:           Qt.rgba(0, 0, 0, 0.34)                     // Raised casts a soft short shadow onto Body:
    readonly property color tbDropSoft:       Qt.rgba(0, 0, 0, 0.14)                     //   1 px tight + 3 px soft, down-right (light top-left)
    // the light: cream rim + glow for ON / selected / focus
    readonly property color keepTbOnRim:          Qt.rgba(237/255, 227/255, 209/255, 0.62)
    readonly property color keepTbOnRimHot:       Qt.rgba(237/255, 227/255, 209/255, 0.80)
    readonly property color keepTbOnGlow:         Qt.rgba(237/255, 227/255, 209/255, 0.14)   // inner glow, rising from the foot
    readonly property color keepTbOnMark:         Qt.rgba(237/255, 227/255, 209/255, 0.85)   // a selected row's thin marker
    readonly property color keepTbFocusRim:       Qt.rgba(237/255, 227/255, 209/255, 0.90)   // keyboard focus
    // ── 12-11 WATCH DIAL (clock-dial-1211; owner 3:50 AM: "an old-school round clock with really, really nice detail") ──
    // The Clock widget's face as a round analog watch: a black sunburst dial under the sapphire crystal (WatchDial.qml,
    // WatchFace.qml). analogClock false = the digital face only, exactly as before (one-step rollback). The owner picks
    // Analog / Digital per taste in the Clock's right-click menu or Settings > Desktop widgets (`widget_clock_face`).
    // One light, top-left: every facet (bezel, applied indices, dauphine hands) is shaded by how its normal faces it.
    readonly property bool  analogClock:      true
    readonly property int   watchSweepHz:     24                                         // seconds-hand steps per second while it sweeps (under half a pixel a step: it reads as a glide); 0 = every frame
    readonly property int   watchBeatHz:      8                                          // "Mechanical beat": 8 steps a second, a 28,800 vph movement
    readonly property color watchDialDeep:    "#040404"                                  // the dial ground between the sunburst's lit lobes (Deep)
    readonly property color watchDialLift:    "#100F0E"                                  // the lobes' peak: stays under 20 sRGB, a breath warm, never grey
    readonly property color watchTrack:       "#030303"                                  // the minute track's flat ground
    readonly property color watchWheel:       "#090909"                                  // the date wheel seen through its window
    readonly property color watchPrint:       "#EDE3D1"                                  // printed ticks, numerals and the signature (cream)
    readonly property color watchSteelDark:   "#060606"                                  // polished bezel: what faces away from the light
    readonly property color watchSteelMid:    "#2B2926"
    readonly property color watchSteelLit:    "#F2E8D4"                                  // ... and the streak that faces it
    readonly property color watchFacetLit:    "#FCF6EA"                                  // a polished facet facing the light
    readonly property color watchFacetDark:   "#B4AB9A"                                  // ... and facing away (still >= 7:1 on the dial, so the hands read at any angle)
    readonly property color watchLume:        "#E4D8BE"                                  // the lume inlay by day: matte, a shade under the polished facets
    readonly property color watchLumeGlow:    "#FFE7B0"                                  // ... and charged, after sunset: a warm cream-gold glow
    readonly property color watchSecond:      "#E3B672"                                  // the seconds hand and the day arc: warm gold
    readonly property color watchSecondDark:  "#8C6A3A"
    readonly property color watchShadow:      Qt.rgba(0, 0, 0, 0.46)                     // what a hand or an index casts on the dial (down-right)
    readonly property color watchMoon:        "#EDE4D0"
    readonly property color watchMoonMare:    "#B7AD98"
    readonly property color watchMoonShade:   "#1D1B18"                                  // the moon's unlit part (earthshine)
    // ── 12-11 CRYSTAL (owner ~2:05 AM): the SMALL controls only (switch knobs, slider thumbs, Raised buttons) are clear
    // sapphire crystal: no fill colour, a crisp bevelled pearl rim (brightest top-left, the one light), one specular arc
    // across the top, a faint shade at the foot for thickness. ON = the crystal catches the cream light.
    // Reduce transparency makes it a solid pearl (crystalSolid*).
    readonly property color keepCrystalRimLit:    Qt.rgba(246/255, 243/255, 238/255, 0.95)   // top-left of the bevel
    readonly property color keepCrystalRimMid:    Qt.rgba(236/255, 232/255, 238/255, 0.46)
    readonly property color keepCrystalRimFoot:   Qt.rgba(214/255, 210/255, 220/255, 0.22)   // bottom-right
    readonly property color keepCrystalOnLit:     Qt.rgba(244/255, 236/255, 222/255, 1.0)    // the same, ON: cream
    readonly property color keepCrystalOnMid:     Qt.rgba(237/255, 227/255, 209/255, 0.72)
    readonly property color keepCrystalOnFoot:    Qt.rgba(237/255, 227/255, 209/255, 0.40)
    readonly property color crystalFaceTop:   Qt.rgba(1, 1, 1, 0.24)                     // the clear face: light caught at the top ...
    readonly property color crystalFaceFoot:  Qt.rgba(0, 0, 0, 0.26)                     // ... to a shade at the foot (its thickness)
    readonly property color keepCrystalOnFace:    Qt.rgba(237/255, 227/255, 209/255, 0.20)   // ON: cream caught inside the crystal
    readonly property color crystalPlateFace:   Qt.rgba(1, 1, 1, 0.005)                  // 12-11 Gate 2: the same on a PLATE (Raised button): a breath only,
    readonly property color keepCrystalPlateOnFace: Qt.rgba(237/255, 227/255, 209/255, 0.006) //   so the button's black stays <= 17 sRGB
    readonly property color crystalSpec:      Qt.rgba(1, 1, 1, 0.92)                     // the specular arc / line
    readonly property color crystalFootLine:  Qt.rgba(0, 0, 0, 0.38)                     // the inner shade along the foot
    readonly property color crystalSolidTop:  "#F4F0EA"                                  // Reduce transparency: an opaque pearl
    readonly property color crystalSolidFoot: "#D9CFBF"
    // ── 12-11 CRYSTAL OVER (owner ~2:40 AM: "they have to be black - and layer real glass over some of that stuff"):
    // a watch's black dial under its sapphire crystal. CrystalCover lies OVER a few Body/Raised blacks (the Weather
    // hero, its Right Now tiles, the hour that is now, the picked city, the Clock's face, a chosen segment). The crystal
    // is fully clear - no fog, no tint, no gloss arc - and reads as glass only through its light: a LIT 1 px rim
    // (LitRim: peak top-left, a hairline round the far sides, a counter-catch bottom-right), the BLOOM (light entering
    // through the lit edge, gone within ~8 px so the face stays black), a hair bevel just inside the rim, one cream
    // hair line in its foot and a tiny warm prism glint beside the lit corner.
    // Reduce transparency: the rim alone. false = no crystal over anything (one-step rollback).
    readonly property bool  crystalCover:      true
    readonly property bool  crystalCoverClock: true                                       // the Clock face joins in (its plate turns Body black)
    readonly property bool  crystalCoverSeg:   true                                       // the chosen segment of a segmented control: a crystal pill in its Deep track
    // owner refs 12-11 (dark glass menu, cosmic design system): the rim is a hairline that runs ALL the way round, lit
    // warm cream-gold (never white-blue), brightest top-left - drawn by LitRim (litRim* below)
    // the cut edge's dispersion: one tiny prismatic glint where the light hits the rim top-left (warm half of the
    // spectrum only - copper, amber, straw; no blue/teal/pink), as on a real cut crystal edge
    readonly property color coverPrismCopper: Qt.rgba(232/255, 150/255, 96/255, 0.60)    // (was a rose, hue 353: too near pink for the owner's rule)
    readonly property color coverPrismAmber:  Qt.rgba(240/255, 190/255, 120/255, 0.55)
    readonly property color coverPrismStraw:  Qt.rgba(236/255, 230/255, 170/255, 0.40)
    readonly property color coverBevelDark:   Qt.rgba(0, 0, 0, 0.34)                     // the hair bevel inside the rim: shade top-left ...
    readonly property color coverBevelLit:    Qt.rgba(246/255, 243/255, 238/255, 0.07)   // ... a light catch bottom-right
    // 12-11 Gate 2: the foot reflection is a NEUTRAL-WARM light (hue ~32, s <= 25 %), not the plum pool - plum/magenta
    // on the controls is against the owner's rule (it measured hue 325-330, s 51-58 %, as #ae206c)
    readonly property color coverFoot:        Qt.rgba(237/255, 227/255, 209/255, 0.07)   // the room's light caught in the foot: one cream hair line (was a 2 px 160,145,128 strip: it read brown)
    // ── 12-11 THE KIT'S EDGE + LIGHT (LitRim, CrystalCover): edges are LIT, not outlined. One light, top-left.
    // The alpha of each ink is its PEAK (the lit corner); LitRim's profile takes it down round the far sides.
    readonly property color litRim:           Qt.rgba(248/255, 238/255, 218/255, 0.78)   // a crystal's rim at rest
    readonly property color litRimHot:        Qt.rgba(250/255, 242/255, 226/255, 0.95)   // ... under the pointer
    readonly property color keepLitRimOn:         Qt.rgba(246/255, 232/255, 206/255, 0.96)   // ON / chosen / now: cream, with a floor all round
    readonly property color keepLitRimOnHot:      Qt.rgba(250/255, 240/255, 220/255, 1.0)
    readonly property real  tbEdgeUnderCrystal: 0.40                                     // a black under a CrystalCover keeps this much of its own hairline (the crystal's lit rim is its edge)
    readonly property bool  litRims:          true                                       // false = the flat cream outlines back (one-step rollback of the lit ON rims)
    readonly property color tbOnFlat:         litRims ? "transparent" : keepTbOnRim           // the flat ON outline: gone while LitRim draws the rim
    readonly property color tbOnFlatHot:      litRims ? "transparent" : keepTbOnRimHot
    readonly property color litRimInset:      Qt.rgba(244/255, 236/255, 220/255, 0.34)   // a recess: the far lip catches the light
    readonly property color coverBloom:       Qt.rgba(248/255, 236/255, 214/255, 0.115)  // light entering through the lit edge (dies within a few px)
    readonly property color keepCoverBloomOn:     Qt.rgba(248/255, 230/255, 200/255, 0.150)
    // ── 12-11 BLACK VALUES (owner ~3:45 AM, on the live screen: "the rest that's cream - do blacks"): a READING is a
    // black construction too. Light is a LINE or a POINT, never an area: the value's body is a Raised black riding in
    // its Deep channel, and what you read is its lit edge (a warm cream hairline that brightens toward the value) and
    // the point of light at the value itself. In an instrument, light means the reading and nothing else - no
    // decorative specular competes with it. Gauges, meters, sliders, range bars, graphs, core strips, the day band.
    // Heat keeps its meaning: a reading in its top quarter turns copper, then ember - as light, on black.
    // false = the cream / pearl fills back (one-step rollback).
    readonly property bool  blackValues:      true
    readonly property color keepBvLight:          Qt.rgba(246/255, 232/255, 206/255, 1)       // the light itself: warm cream-gold (litRimOn's ink)
    readonly property color bvCopper:         Qt.rgba(230/255, 162/255, 124/255, 1)       // a hot reading (heatAt's copper)
    readonly property color bvEmber:          Qt.rgba(217/255, 102/255, 74/255, 1)        // ... at its limit (heatAt's ember)
    readonly property real  bvEdgeRoot:       0.38                                        // the lit edge where the value starts ...
    readonly property real  bvEdgeTip:        0.96                                        // ... and where it ends (the reading)
    readonly property real  bvBloom:          0.42                                        // the point of light's halo (peak; gone in ~7 px)
    readonly property real  bvUnderGlow:      0.11                                        // a graph line's glow (a wide soft stroke under the hairline)
    readonly property real  bvSecond:         0.56                                        // a second series / the unlit remainder of a lit rail
    readonly property real  bvThird:          0.34                                        // a third series
    readonly property color bvRail:           Qt.rgba(206/255, 200/255, 190/255, 0.15)    // a hairline rail (a 2 px bar's track, a graph's grid, a day band's unlit part)
    readonly property color bvBandEdge:       Qt.rgba(196/255, 190/255, 180/255, 0.28)    // the value band's own hairline, so the Raised black reads on the Deep channel
    readonly property color bvChannelShade:   Qt.rgba(0, 0, 0, 0.60)                      // a round channel's lit-side wall (in shade)
    readonly property real  bvEdgeSecond:     0.50                                        // the lit edge's second row (the edge is 2 px on a band 4 px or taller: it carries at arm's length)
    readonly property real  bvBodyGlow:       0.10                                        // the edge's light falling into the band, along the whole filled length (filled reads against the empty channel)
    readonly property real  bvRest:           0.50                                        // a reading at zero: its point of light at rest at the root (dim, no halo)
    readonly property real  bvHeld:           0.50                                        // a slider's lit edge where it starts (a control reads from further off than a meter)
    readonly property color bvChannelLip:     Qt.rgba(244/255, 240/255, 234/255, 0.15)    // ... and its far wall (catches the light)
    // the light's colour for a reading at v (0..1): cream up to .72, copper by .86, ember at the limit
    function keepBvAt(v) {
        v = Math.max(0, Math.min(1, v));
        if (v <= 0.72) return keepBvLight;
        const a = v <= 0.86 ? keepBvLight : bvCopper, b = v <= 0.86 ? bvCopper : bvEmber;
        const k = v <= 0.86 ? (v - 0.72) / 0.14 : (v - 0.86) / 0.14;
        return Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, 1);
    }
    // ══ 12-11 THEME MASTER (theme-master-1211; the head's pixel target, scratch/head-1211/theme-target) ═══════════════
    // BLACK ON BLACK ON BLACK for the widget column: three blacks as real MATERIALS and ONE light.
    //   Deep    a sunken well   (flat #030304, inner shadow from the top, a faint lit lip under its foot)
    //   Body    a card / tile   (top-lit gradient, a 1 px rim bright at the top and fading down, a soft drop shadow,
    //                            a faint warm sheen from above)
    //   Raised  a control       (a brighter top inset line, a small shadow)
    // No surface is brighter than ~sRGB 20: the layers separate by edge light and shadow, never by grey fills.
    // The ONE light (gold; cream by Settings > Appearance > Light) carries every reading: ring arcs, bars, graph tips,
    // lamps, the seconds. A reading that runs hot turns ember. Text is soft white (t1 / t2 / t3); the only words in
    // the light are a live state's own (the seconds, "now", "Playing", a due day).
    // Read by WidgetColumn.qml (gated `col.mx`), the Mx* kit files and the parts handed `mx: true`
    // (MatteWell, RoseWell, RoseGroove, RoseEmpty, WatchFace). The plum glass reads none of it.
    // ONE-STEP ROLLBACK: the settings key `theme_master` (default true). false = the column exactly as it was before
    // this look, at once, with no restart: every Mx part is behind this one flag.
    readonly property bool  mx:            Prefs.themeMaster || highContrast
    readonly property bool  mxCream:       Prefs.lightTone === "cream"
    // the three blacks
    readonly property color mxDeep:        "#030304"
    // THE CAP: the target's CSS as written peaks at sRGB 28-30 on a tile's top (its #141315 plus a .075 sheen) and 29
    // on a Raised control (#1D1B1E) - over its own "at or below ~20" rule, and grey is what failed three times. So the
    // fills are set so that fill + sheen PEAKS at the target's hex: Body is #111012 -> #0A0A0B and the sheen lifts
    // its top centre to ~#151415 (21); Raised tops out at 21. The lit look comes from the rim, the sheen's shape and
    // the shadow. (To get the page's literal CSS back: mxBodyTop #141315, mxSheenA .075, mxRaisedTop #1D1B1E.)
    readonly property color mxBodyTop:     "#111012"
    readonly property color mxBodyBot:     "#0A0A0B"
    readonly property color mxRaisedTop:   "#151416"
    readonly property color mxRaisedBot:   "#0E0D0F"
    readonly property color mxRaisedHotTop: "#171618"                               // Raised under the pointer / chosen: one hair up; its line does the rest
    readonly property color mxRaisedHotBot: "#100F11"
    // P1-T1 (2026-12-18): under black from the glass this is the look's own white (mbW), the same way phInk and the app
    // tier already spell a hairline's ink. Every shared wash, edge and hairline below (washInk, roseLavender, hoverWash,
    // matteHairline, tbEdge* ...) is this at an alpha, and until now they were still the Theme Master's CREAM under the
    // default look, on every surface that reads the shared names (Settings, the menus, toasts). theme_bleed off = cream.
    readonly property color mxWarm:        mxBleed ? mbW : Qt.rgba(1, 236/255, 210/255, 1)            // the room's warm white: every edge light is this at an alpha
    readonly property color mxRimTop:      Qt.rgba(1, 232/255, 196/255, 0.22)         // Body's rim: bright where it faces the light ...
    readonly property color mxRimMid:      Qt.rgba(1, 232/255, 196/255, 0.035)        // ... all but gone down the sides (at 55 %) ...
    readonly property color mxRimBot:      Qt.rgba(1, 232/255, 196/255, 0.07)         // ... a breath of return light along the foot
    readonly property real  mxSheenA:      0.025                                      // Body: the top sheen's peak (a radial from above); see THE CAP
    readonly property real  mxSheen:       reducedTransparency ? 0 : mxSheenA
    readonly property real  mxLip:         0.05                                       // Deep: the lit lip under its foot
    readonly property real  mxRaisedLine:  0.16                                       // Raised: the top inset line
    readonly property real  mxRaisedLineHot: 0.26
    // text: soft white. t3 is LIFTED from the target's #6F695F: that value is 3.9:1 on pure black and 3.5:1 on a Body
    // tile, so it cannot meet the brief's own 4.5:1 floor on any surface. #8A8378 is the darkest warm grey that
    // passes on all three blacks and on the glass (5.0:1 on Body's lit top) and still sits a clear step under t2.
    // P1-T1 (2026-12-18): under black from the glass the three tiers are the look's own words (swaT1 / swaT2 / swaT3:
    // soft white, the plum-tinted label, the hint), exactly what the app tier's twins already resolve to (swaTextValue,
    // swaMxT2 ...). Before this the shared names (textValue, text, textLabel, textDim ... in the remap below) still read
    // the Theme Master's WARM tiers under the default look, so Settings and the menus wore cream and warm grey beside
    // apps that wore soft white and plum. Each new value is brighter than the one it replaces, so no contrast is lost
    // (measured on the lightest ground of the look, mbTrk #1B0D19: t1 16.4:1 was 16.3:1, t2 8.0:1 was 7.0:1,
    // t3 6.0:1 was 5.0:1; higher on Onyx, Jet and the plum glass). theme_bleed off = the warm tiers as they were.
    readonly property color mxT1w:         "#F3EEE6"                                  // the Theme Master's own warm t1, whatever the look
    readonly property color mxT1:          mxBleed ? swaT1 : mxT1w
    readonly property color mxT2:          mxBleed ? swaT2 : "#A59D92"
    readonly property color mxT3:          mxBleed ? swaT3 : "#8A8378"
    // the ONE light
    // 12-12 ~3:20 AM the owner: "still show yellow ... make sure that isnt anywhere": under black-from-the-glass the ONE light is white,
    // its deep end plum (LOCKED rule: white is the only light, no gold/cream). Other looks unchanged.
    readonly property color mxL:           mxBleed ? "#FFFFFF" : mxCream ? "#F2E8D6" : "#ECC47E"            // the light
    readonly property color mxL2:          mxBleed ? wineLine : mxCream ? "#B9AD98" : "#B4843F"            // its deep end (a bar's root, an arc's start)
    readonly property color mxLcore:       mxBleed ? "#FFFFFF" : mxCream ? "#FFFFFF" : "#FFF2D6"            // its core (a tip, a lamp)
    readonly property real  mxGlowA:       reducedTransparency ? 0 : (mxCream ? 0.45 : 0.55)   // the glow's strength (Reduce transparency: the light alone, no halo)
    readonly property real  mxFillA:       mxCream ? 0.14 : 0.20                      // a graph's faint light area (peak)
    readonly property color mxEmber:       "#E2733F"                                  // the copper (a meter's full end, meterCopper)
    // T-0185: a WARNING is the icons' amber (LookIcons.strong.A, the same value: tests/test_t0185_meters.py holds the two
    // together), so the copper means only "how full". It was the copper for both, and a nearly full meter and a hot
    // reading could not be told apart. Undo: mxHot: mxEmber.
    readonly property color mxAmber:       Qt.rgba(255/255, 187/255, 18/255, 1)
    readonly property color mxHot:         mxAmber                                    // a reading that runs hot
    readonly property color mxEmber2:      highContrast ? "#C8C8C8" : "#9C4520"
    readonly property real  mxHotAt:       0.80                                       // a share / load at or over this is hot
    readonly property color mxLine:        highContrast ? mbW : Qt.rgba(243/255, 238/255, 230/255, 0.90)   // a graph's line: soft white, never the light
    readonly property color mxShade:       "#000000"                                  // shadow and shade (always at an alpha)
    // large numerals: soft white, top to bottom
    readonly property color mxDigitTop:    "#FFFBF4"
    readonly property color mxDigitMid:    "#EDE5D8"
    readonly property color mxDigitBot:    "#C9BEAD"
    // the clock crystal: how clear glass handles the light
    readonly property color mxBevel:       Qt.rgba(1, 240/255, 220/255, 0.28)         // the top bevel hairline (its middle)
    readonly property color mxGlintA:      Qt.rgba(1, 214/255, 190/255, 0.06)         // the corner glint: at the corner ...
    readonly property color mxGlintB:      Qt.rgba(1, 226/255, 170/255, 0.03)         // ... and 45 % out
    readonly property color mxSweepA:      Qt.rgba(1, 244/255, 228/255, 0.055)        // the sweep band: its leading light ...
    readonly property color mxSweepB:      Qt.rgba(1, 232/255, 200/255, 0.02)         // ... and its tail
    // the token bag the Canvas painters take (MxPaint.js)
    function mxBag(hot) {
        return { deep: mxDeep, warm: mxWarm, L: mxL, L2: mxL2, core: mxLcore, ember: mxEmber, ember2: mxEmber2, line: mxLine,
                 glow: mxGlowA > 0 ? mxGlowA / 0.55 : 0, hot: hot === true };
    }
    // motion: one slow sweep of light across the clock crystal every `mxSweepEvery` ms, and the day tip answers with
    // one breath. Stepped at `mxSweepFps` (a wide, faint band: it needs no more), so the column draws ~4 extra frames
    // a second on average instead of 60. Off under Reduce motion and Reduce transparency; paused hidden / locked.
    readonly property bool  mxSweep:       !stillMotion && !reducedTransparency && qualityCfg.sweep
    readonly property int   mxSweepEvery:  11000
    readonly property int   mxSweepMs:     3300
    readonly property int   mxSweepFps:    20
    // a reading eases to a new value in this many frames, this far apart (MxEase), instead of on every display frame
    readonly property int   mxEaseSteps:   8
    readonly property int   mxEaseMs:      50
    function mxA(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }
    // the light of a reading at v (0..1): the light, ember once it is hot
    function mxAt(v) { return v >= mxHotAt ? mxHot : mxL; }
    // ══ 12-11 BLACK FROM THE GLASS (bleed-1211; the owner's locked look, spec = scratch/lux-theme-1211/page/index.html) ══
    // The widget column, phase 1 of the system-wide look. Inside the plum glass EVERYTHING is black and the black has
    // NO EDGES: each shape is a solid fill plus a soft feather of the SAME colour outward, so it reads as a pool of
    // black bleeding out of the glass (MbPool). Pools sit inside pools: a tile pool (#030203) holds a deep pool (#000).
    // WHITE IS THE ONLY LIGHT, and it BUILDS from faint to solid toward the reading (gauge arcs, graph lines, bars).
    // No rim, lip, sheen, glint, sweep, grain, crystal or glow; no gold, cream, ember or purple. Hot is told by a
    // full-strength arc and a small white HOT tag, never by colour. The glass layers read none of this.
    // ONE-STEP UNDO: the settings key `theme_bleed` (default true). false = the column exactly as the Theme Master
    // drew it, at once, with no restart: every Mb part is behind this one flag (WidgetColumn `col.bleed`).
    //
    // ── v1.0: THIS IS THE ONE ACTIVE LOOK, and where each tier of this file stands (P1-T1, 2026-12-18) ──────────────────
    // The shipped defaults (theme_master, theme_bleed, glass_rich, glass_one_surface: all true; high contrast off) make
    // `mxBleed` true, so what a fresh install shows is THIS block and the tiers that hang off it:
    //   ACTIVE    mxBleed (the blacks, the one light, the words: mb* / sw* / swa* below) · glassRich · oneSurface ·
    //             rd (readable dark) · lm (light meaning). New work reads these, through the shared names where one
    //             exists (text, textLabel, textDim, washInk, matteHairline ...: they resolve to this tier under mxBleed).
    //   FROZEN    keep* (114 declarations) = the bottom bar, the lock and the greeter, exactly as approved on 12-13. They do
    //             not follow any look flag. Nothing in a look change may alter a keep* value.
    //   FALLBACK  what a flag being OFF falls back to, kept so each step stays a one-key undo, never built for:
    //             mx* (Theme Master, warm; theme_bleed off) · the rose material (theme_master off) · the ICE layer
    //             ramps (material_rose off) · MAGMA (look_set "magma", parked) · high contrast (its own white on black).
    // The same tokens are spelled OUTSIDE the shell in three places that cannot read this file, and
    // tests/test_p1t1_glass_palette.py holds each to the values here: Prefs.applyHyprLook()'s glass arm (GTK accent and
    // the window edge), the NYXUS-GLASS-LAYER in gtk-3.0/gtk.css and gtk-4.0/gtk.css, and the structural constants of
    // opt/nyxus/nyxus_palette.py. Change a token here and that test names every place that has to follow.
    // T-0209 (the owner, 2026-12-24: "nothing old should come up"): HIGH CONTRAST IS THIS LOOK, made stronger. It used to switch
    // black from the glass OFF, and everything under it came back: gold readings, cream words, tan bar swirls, blue seams. Now
    // it stays on (whatever the undo keys say) and each token that carries contrast has a high-contrast value beside its own
    // (`highContrast ? ... : ...`, all of them black, white and strong greys): words white, blacks black, no wine in the glass,
    // tracks and lines a grey of 3:1 or more, and an outline round every tile and control (MbPool). Off = nothing changes.
    readonly property bool  mxBleed:       mx && (highContrast || Prefs.themeBleed)
    readonly property color hcEdge:        "#9A9A9A"      // high contrast: the outline of a control (7:1 on black)
    readonly property color hcLine:        "#767676"      // high contrast: the outline of a tile, a divider (4.6:1 on black)
    // the blacks
    // Under BLACK GLASS (mbGlass, in the bleed-1211 token block below) the blacks are the owner's two named ones and nothing
    // else: Onyx (the deepest) and Jet (the body). Off = the flat pools and their blacks as they were.
    readonly property color mbK0:          mbGlass ? mbOnyx : "#000000"               // the deep pool (clock face, graph bed, gauge dish)
    readonly property color mbK1:          mbGlass ? mbJet : "#030203"                // a tile pool
    readonly property color mbK2:          mbGlass ? mbJet : "#060506"                // a soft pool (a small quiet chip)
    readonly property color mbTrk:         highContrast ? "#5C5C5C" : mbGlass ? (glassRich ? "#1B0D19" : glassTone ? "#1A0C18" : mbJet) : "#151215"                // a track (a gauge's, a bar's) and its marks. Black glass: Jet - a track lies in an Onyx bed or on the card's dark glass, where Onyx could not be seen
    readonly property color mbCore:        highContrast ? "#5C5C5C" : mbGlass ? (glassRich ? "#1B0D19" : glassTone ? "#1A0C18" : mbJet) : "#110E11"                // a solid column in a deep bed (the cores)
    // the light and the words: white, then three warm off-white tiers (never grey)
    readonly property color mbW:           "#FFFFFF"                                  // values, large digits, the light itself
    readonly property color mbT1:          highContrast ? "#FFFFFF" : "#F5F2F4"                                  // body
    readonly property color mbT2:          highContrast ? "#F0F0F0" : "#E2DCE0"                                  // labels
    readonly property color mbT3:          highContrast ? "#E0E0E0" : rd ? "#D4CDD2" : "#C6BEC3"                                  // hints
    // a pool's feather, as the spec's CSS box-shadow `0 0 <B>px <S>px <colour at A>`: [B, S, A]
    readonly property var   mbTile:        [14, 6, 0.90]
    readonly property var   mbDeepF:       [18, 8, 0.92]
    readonly property var   mbDish:        [12, 5, 1.00]
    readonly property var   mbSoft:        [10, 4, 0.85]
    readonly property var   mbChip:        [6, 2, 1.00]
    readonly property var   mbHover:       [20, 10, 0.95]                             // under the pointer: the pool goes to #000 and spreads
    // a RectangularShadow's `blur` for a CSS blur radius B (calibrated against the spec page's render, bleed-1211 notes)
    readonly property var   mbRow:         [8, 3, 1.00]                               // a pool in a tight list (a row, a chip, a day): the feather kept short of its neighbours' words
    // WORN (theme_wear 1-3; 0 = solid): the black thins in soft patches so the real glass shows through, more toward
    // the edges and corners. Per level: how much of the black a worn patch gives up, where the noise is cut, the wear
    // every part of a surface may take, and how far out from the middle the edge wear starts. A pool that holds a
    // reading (a deep bed, a dish) wears only from its last 4 px outward through its feather, with no base, so white always sits on solid black.
    readonly property int   mbWear:        mxBleed && !highContrast && !Prefs.reducedTransparency ? Math.max(0, Math.min(3, Prefs.themeWear)) : 0   // Reduce transparency: no wear
    readonly property var   mbWearDepth:   [0, 0.42, 0.56, 0.70]
    readonly property var   mbWearCut:     [9, 2.05, 1.85, 1.65]
    readonly property var   mbWearBase:    [0, 0.05, 0.15, 0.32]
    readonly property var   mbWearEdge:    [1, 0.50, 0.42, 0.32]
    readonly property int   mbWearPad:     30                                         // the feather margin the worn layer carries round a pool
    readonly property real  mbBlurK:       1.1
    readonly property real  mbSpreadK:     0.09                                       // ... and what to add to its spread, per px of B (same calibration: within 2-3 % alpha of the CSS profile)
    readonly property int   mbHoverMs:     stillMotion ? 0 : 300                      // Reduce motion: the pool changes at once
    // the light builds toward the reading: alpha at the start, at 55 % of the lit length, and 1 at the reading
    readonly property var   mbArcFade:     highContrast ? [0.55, 0.75] : [0.06, 0.35]                               // a gauge arc
    readonly property var   mbLineFade:    highContrast ? [0.70, 0.85] : [0.12, 0.50]                               // a graph line (oldest -> newest)
    readonly property var   mbBarFade:     highContrast ? [0.55, 0.75] : [0.08, 0.45]                               // a bar (the day, a share, a slider)
    readonly property real  mbFadeAt:      0.55
    function mbA(a) { return Qt.rgba(1, 1, 1, !highContrast ? a : a < 0.1 ? 2 * a : Math.sqrt(a)); }      // high contrast: a faint white is a clear one
    // FIELD RIM (field-rest-edge-1212, the owner 12-12 10:15 AM: "if i dont click into it its very hard to see"): a text-entry
    // field is a CONTROL, not a surface, so it keeps a hairline rim at rest, in white at three alphas (FieldRim.qml draws it).
    // rest: >= 3:1 against the dark glass at every width (measured in the fence, see the job's contact sheet); hover: between;
    // focus: the white ring the fields already draw (1.0). White only: no grey, no cream, no second hue.
    readonly property real  fieldRimW:     1
    readonly property real  fieldRimRest:  highContrast ? 0.75 : 0.42
    readonly property real  fieldRimHover: highContrast ? 0.90 : 0.66
    readonly property real  fieldRimFocus: 1.0
    function fieldRimInk(hot, focused) { return Qt.rgba(1, 1, 1, focused ? fieldRimFocus : hot ? fieldRimHover : fieldRimRest); }
    // == sw-bar tokens ==
    // The bar's CONTENT (swirls, visualizer, notes, lyrics) under theme_bleed: white is the only light, it fades up, no hue.
    // The bar's glass is not touched. theme_bleed=false reads none of this.
    readonly property color sbWhite:       "#F3EEF2"
    readonly property color sbOnyx:        "#050407"
    readonly property var   sbWhiteRamp:   [sbWhite, sbWhite, sbWhite, sbWhite, sbWhite, sbWhite, sbWhite, sbWhite, sbWhite, sbWhite]
    // a dye ramp -> the same light/dark ladder with no hue: each stop becomes Onyx..white at its own lightness,
    // so the swirls keep every fold and contour of today's ladder and carry no colour
    function sbMono(r) {
        var o = [];
        for (var i = 0; i < r.length; i++) {
            var s = r[i], c = (s && s.x !== undefined) ? {r: s.x, g: s.y, b: s.z} : Qt.color(s);
            var l = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
            var u = Math.max(0, Math.min(1, (l - 0.65) / 0.35));
            l = 0.85 * u * u * (3 - 2 * u);   // Onyx exactly below 0.65: only the brightest filaments rise, quickly, to soft white
            o.push(Qt.rgba(0.0196 + (0.953 - 0.0196) * l, 0.0157 + (0.933 - 0.0157) * l, 0.0275 + (0.949 - 0.0275) * l, 1));
        }
        return o;
    }
    // T-0057 (the owner 12-19 9:53 AM, PRP-0096: the bar's swirls could not be seen; "fix it also add a small amount of the plum
    // color of our theme in the swirl - not too much, just a little to show itself ... on top of what was already there").
    // The BAR's dye under theme_bleed. The white threads are sbMono's, stop for stop, untouched. sbMono sends every stop under
    // 0.65 lightness to Onyx; of those, the ones that carried the old ramp's lit thread (lightness 0.30 .. 0.65: the
    // "filament" stop) now carry the theme's velvet plum instead, sbPlumAmt of the way from Onyx. The dark stops stay Onyx.
    //   sbPlum       the plum: velvetPlum #4C0C5C (it was the Calendar's lit-day pool), the one velvet plum the look already has
    //   sbPlumAmt    how much of it a thread carries (0 = the ladder before, no plum)
    //   sbPaintGain  the paint's display gain in the bar under theme_bleed. It was 0.22, and with the paint drawn at 0.45
    //                opacity nothing of it reached the eye. At 4.5 (sealed-session frames, T-0057) the smoke is grey, its
    //                brightest thread stays near a third of white, and the clock and the tiles read as before.
    // Undo: sbPlumAmt 0 and sbPaintGain 0.22.
    readonly property color sbPlum:        velvetPlum
    readonly property real  sbPlumAmt:     0.85
    readonly property real  sbPaintGain:   4.5
    function sbMonoPlum(r) {
        var o = sbMono(r);
        if (!(sbPlumAmt > 0)) return o;
        for (var i = 0; i < r.length; i++) {
            var s = r[i], c = (s && s.x !== undefined) ? {r: s.x, g: s.y, b: s.z} : Qt.color(s);
            var l = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
            if (l >= 0.65) continue;                                   // a white thread: sbMono's, as it was
            var u = Math.max(0, Math.min(1, (l - 0.30) / 0.20));
            var k = sbPlumAmt * u * u * (3 - 2 * u);                   // 0 under 0.30 (the dark folds stay Onyx), all of it from 0.50
            if (k > 0) o[i] = Qt.rgba(sbOnyx.r + (sbPlum.r - sbOnyx.r) * k, sbOnyx.g + (sbPlum.g - sbOnyx.g) * k, sbOnyx.b + (sbPlum.b - sbOnyx.b) * k, 1);
        }
        return o;
    }
    // T-0185 (the owner, 2026-12-24: "can we take the purple out the swirls in the bar and add a little of the layered glass
    // color and controll hub color so it has both not a ton just a little of each", "instead of them being all grey or
    // white can we do mostly black then with the other two colors added", "more black with little of ther other two
    // colors"). Under theme_bleed the BAR shows its smoke as BLACK, and two thin contours of the smoke's own thickness are
    // lit: one in the Control Board's wine, one in the layered glass's plum, each a thread of its own.
    // Why contours and not coloured dye: dye is shown through a tone curve, and the more dye there is the paler it gets.
    // The bar holds a great deal of dye after a few minutes, so white dye stood on it as grey over most of its length and
    // wine dye as pink. A contour is drawn where the smoke is a given share of its average thickness, so thick smoke and
    // bare bar are both black however much dye there is. (The display's own "black shadow" branch, which the bar ran until
    // TRK-4177; the second contour was given a colour of its own for this, Swirl.contourColor2.)
    //   sbThreadGlow     the even light under the smoke, in levels. Under one level: nothing to see. Not 0: that switches
    //                    the branch off.
    //   sbThreadWine     the wine thread's colour: the Control Board's line (wineLine), at full strength for the contour
    //   sbThreadWineLv   its brightest level on the screen (red channel; the line itself is 112)
    //   sbThreadWineT    where it runs: at this share of the smoke's thickness (T-0215: the middle of its body)
    //   sbThreadWineW    how wide, in the same measure (T-0215: wide and soft: a body of colour, not a lit line)
    //   sbThreadPlum     the plum thread's colour: the hue of the glass at its foot (13,4,10), red ahead of blue
    //   sbThreadPlumLv   its brightest level on the screen. Dim: it is the smoke's body round the wine, not a second light.
    // Neither rides the beat. The visualizer, the notes, the lyrics and the power menu keep sbMono; the dye and its ramp
    // (sbMonoPlum) and the movement are untouched.
    // Undo: BarSeam `threads: false` (the bar is grey smoke with a plum thread again).
    // T-0215 MATTE, NOT SILK (the owner, 2026-12-24: "the bar swirls they look shinny or like silk almost i dont really
    // care for that look"). The shine was the wine itself: a line 0.07 wide at the smoke's inner edge and 96 levels
    // bright is a lit thread, and a lit thread along a fold is what silk does. The wine is now the smoke's own body:
    // a soft band over the middle of its thickness (0.50), eight times as wide, at a quarter of the light (26), and
    // the plum round it comes down with it (22 to 10) so no edge of the smoke is brighter than its body. Together
    // they peak near 48 levels: dark wine, matte. Same colours, same movement, no lit edge.
    // Undo: sbThreadWineLv 96, sbThreadWineT 0.92, sbThreadWineW 0.07, sbThreadPlumLv 22.
    readonly property real  sbThreadGlow:   0.5
    readonly property color sbThreadWine:   Qt.rgba(1, wineLine.g / wineLine.r, wineLine.b / wineLine.r, 1)
    readonly property real  sbThreadWineLv: 26
    readonly property real  sbThreadWineT:  0.50
    readonly property real  sbThreadWineW:  0.55
    readonly property color sbThreadPlum:   Qt.rgba(1, 0.34, 0.70, 1)
    readonly property real  sbThreadPlumLv: 10
    // == end sw-bar ==
    // == sw-shell-1211 tokens ==
    // the shell surfaces' words under bleed: white, then the three warm off-white tiers; theme_bleed false = today's token
    // ══ 12-12 MEANING IN THE LIGHT (light-meaning-1212) ══════════════════════════════════════════════════════════════
    // the owner 12-12 12:55 PM ("give meaning back to it", his call over the white-only rule of 12-11): under black from the
    // glass white did every job (words, readings, on, chosen, playing, warnings), so nothing stood out. White STAYS the
    // light of every reading and every word. Three things get a colour back, and nothing else does:
    //   live   the ONE accent, with ONE job: this is on / chosen / playing / connected / now
    //          (Settings > Appearance > Accent: wine, or white = no accent). T-0209: ice, orchid and copper are gone; a wine
    //          accent lies on marks, dots and switches only, and every word stays white
    //   hot    a reading that runs hot, a warning
    //   bad    an error, a destructive action
    // Never a wash, never a surface, never a word that is not itself the state. No yellow anywhere.
    // ONE-STEP UNDO: the settings key `light_meaning` (default true). false = white for all three, exactly as before.
    // == readable-dark-1212 (the owner 12-12 7:45 PM: "too dark ... dark places with dark stuff in it", "even though its off it
    // still looks like an unfinished piece") ==  ONE-STEP UNDO: the settings key `readable_dark` (default true); false = as before.
    // COLOUR and strength only, every shape stays. Measured on his screenshots: Settings' content sat out in the true-black middle of
    // its glass while a widget's sits over its plum pool; the room pictures were black solids on that black (1.9:1); an OFF switch was a black track on black.
    //   rdGlassGain  a large panel (Settings) lets the glass's own plum pools reach further: the same peak colour, never
    //              brighter (rich.frag). Measured: its ground colour is not the lever, the rich body covers it at 98.5%.
    //   rdArt*     a drawn picture: its solids are plum glass (not Jet on black), its edge light holds all the way round,
    //              and every faint line is lifted (alpha ^ gamma: nothing stays nothing, full stays full, the middle rises)
    //   swOff*     an OFF switch is a finished control: a visible rim, a faint glass track, a soft white knob. ON stays brighter.
    readonly property bool  rd:           mxBleed && Prefs.readableDark
    // two-tone-1212 (the owner 12-12 8:30 PM: "two tone where it looks like white fades and blends in to the orange or copper ...
    // the little things need just as much love"): a state colour is never a flat block. White is the light, and a hot or
    // failing reading is that light TURNING the colour: an arc or bar starts white and arrives at the colour at the reading;
    // a tag is white words on glass that blends from white into the colour, with the colour for its rim. One signal per
    // fact: the Vitals card keeps the tag on the hot gauge and drops its repeats. Off with `readable_dark` or `light_meaning`.
    readonly property bool  lmTwoTone:    lm && rd
    readonly property real  lmBlendFrom:  0.12          // along a lit arc or bar: still white up to here ...
    readonly property real  lmBlendTo:    0.70          // ... and fully the colour from here
    readonly property real  lmTagFrom:    0.24          // a tag's glass: this much white at its start ...
    readonly property real  lmTagTo:      0.74          // ... blending into this much of the colour at its end
    readonly property real  rdGlassGain:  rd ? 2.4 : 1
    readonly property real  rdArtGamma:   rd ? 0.55 : 1
    readonly property color rdArtFace:    highContrast ? "#262626" : rd ? "#3A2638" : mbGlassFace
    readonly property color rdArtFloor:   highContrast ? "#101010" : rd ? "#1C101B" : mbGlassFloor
    readonly property real  rdArtEdgeMid: rd ? 0.62 : 0.36
    readonly property real  rdArtEdgeEnd: rd ? 0.42 : 0.16
    readonly property real  rdArtMinPx:   rd ? 1.15 : 0                     // no stroke of a picture thinner than this many real pixels
    readonly property color swOffFill:    highContrast ? "#000000" : rd ? mbA(0.07) : "#1A0C18"
    readonly property color swOffFillHot: highContrast ? "#262626" : rd ? mbA(0.12) : "#24101F"
    readonly property real  swOffRimA:    highContrast ? 0.80 : rd ? 0.38 : 0.16
    readonly property real  swOffRimHotA: highContrast ? 1.0 : rd ? 0.56 : 0.26
    readonly property color swOffKnob:    highContrast ? "#E0E0E0" : rd ? mbA(0.62) : "transparent"
    readonly property real  swOffKnobRim: rd ? 0 : 1.3
    readonly property bool   lm:         mxBleed && Prefs.lightMeaning
    readonly property string lmTone:     lm && !highContrast ? Prefs.accentTone : "white"      // high contrast: what is on is told in white
    readonly property color  lmLive:     lmTone === "wine" ? wineGraph : mbW
    readonly property color  lmInk:      lmHue ? mbW : mbK0       // a word or number lying ON the accent (today's date on its disc)
    readonly property color  lmBad:      lm ? "#FF5C7A" : mbW
    readonly property color  lmHot:      lm ? mxHot : mbW
    function lmA(a) { return Qt.rgba(lmLive.r, lmLive.g, lmLive.b, a); }
    readonly property bool   lmHue:      lm && lmTone !== "white"                 // an accent with a colour is chosen
    readonly property color swText:   mxBleed ? mbW  : textValue    // a title / the value
    readonly property color swBody:   mxBleed ? mbT1 : textSoft     // body
    readonly property color swLabel:  mxBleed ? mbT2 : textLabel    // a label
    readonly property color swHint:   mxBleed ? mbT3 : textHintInk      // a hint / placeholder
    readonly property var   swRowPress: [11, 5, 1.00]   // a pressed row: the pool deepens and spreads a little past hover
    readonly property color swPrime:  mxBleed ? mbW  : icePrime
    readonly property color swGoldGlow: mxBleed ? mbW : goldGlow
    readonly property color swTealGlow: mxBleed ? mbW : tealGlow
    readonly property color swVioletLit: mxBleed ? mbW : violetLit
    readonly property color swBase:   mxBleed ? mbW  : textBase      // the base ink (icons, close marks)
    readonly property color swDim:    mxBleed ? mbT2 : textDim
    readonly property color swPlat:   mxBleed ? mbW  : platinum
    readonly property color swInkTop: mxBleed ? mbW  : inkTop
    readonly property color swLight:  mxBleed ? mbW  : weaveGlow    // the one light: white (was the gold / copper)
    readonly property color swWeave:  mxBleed ? mbT2 : weave             // was the copper weave (a quiet mark)
    readonly property color swAccent: mxBleed ? mbW  : accent            // was the gold accent
    readonly property color swAccInk: mxBleed ? mbW  : accInk
    readonly property color swDanger: mxBleed ? lmBad  : dangerMi          // danger is told by a white tag / full white, never by colour
    readonly property color swOk:     mxBleed ? mbW  : okMi
    readonly property color swWarn:   mxBleed ? lmHot  : warnMi
    readonly property color swLit0:   mxBleed ? mbW  : litState[0]
    readonly property color swLit5:   mxBleed ? mbT1 : litState[5]
    readonly property color swLit6:   mxBleed ? mbW  : litState[6]
    // a tint of a colour as a fill / edge: under bleed there is no tint (no edges, no coloured wash): the pool is drawn instead
    function swSoft(c, a) { return highContrast ? soften(c, a > 0.30 ? Math.max(a, 0.6) : a) : mxBleed ? Qt.rgba(0, 0, 0, 0) : soften(c, a); }      // high contrast draws its edges
    readonly property color swMuted:  mxBleed ? mbT2 : textMuted
    readonly property color swTx:     mxBleed ? mbW  : text
    // one-surface-1212 (the owner's OK 12-12 for the bar and the login screen): the bar, lock and greeter read the keepX inks
    // directly, so the remap never reached them and their lettering stayed cream. These are the same inks under the one look.
    readonly property color swKeep:    mxBleed ? mbW  : keepText        // #F4EFE8 -> white
    readonly property color swKeepDim: mxBleed ? mbT3 : keepTextDim     // #B0A89D -> the quiet white
    readonly property color swKeepIce: mxBleed ? lmLive  : keepAccentIce
    readonly property color swAmber:   mxBleed ? lmHot  : amberGlow       // an alert is told by full white, never by colour
    readonly property color swKeepDanger: mxBleed ? lmBad : danger
    readonly property color swTeal:   mxBleed ? mbK1 : teal
    // == end sw-shell-1211 ==
    // == sw-apps-1211 tokens == (generated by scratch/sw-apps-1211/tools/swagen.py; edit the table there)
    // THE APP TIER of "black from the glass" (systemwide brief 12-11 7:00 PM). Every app window (Files, Store, Notes,
    // Weather, Clock, Calculator, Photos, Calendar, Media, Mail, Reader, Editor, Archive, Hardware, Monitor, Help,
    // Clipboard, Condition, Screenshot) reads these twins instead of the shared tokens. Each twin is
    // `mxBleed ? <black-from-the-glass value> : <the shared token>`, so theme_bleed false reads EXACTLY today.
    // Blacks are ONLY Onyx and Jet (no Smoke, nothing lifted); white is the only light; labels are plum-tinted.
    readonly property color swaW:      mbW                                          // the light, values, the current item
    readonly property color swaT1:     highContrast ? "#FFFFFF" : "#F3EEF2"                                     // words
    // T-0185 (the owner, 2026-12-24: no purple anywhere; "brighten faint secondary labels"): the three tiers under the
    // words were plum-tinted (#D8CBD5, #B9A2B6, #A08B9D), which stood on the black glass as mauve text. They are neutral
    // now and a step brighter each; the faint lean they keep is sbWhite's own. Undo: those three values.
    readonly property color swaT15:    highContrast ? "#F5F5F5" : "#DAD7DB"                                     // body tier between words and labels
    readonly property color swaT2:     highContrast ? "#F0F0F0" : "#C2BEC3"                                     // labels
    readonly property color swaT3:     highContrast ? "#E0E0E0" : "#A9A5AA"                                     // hints, quiet marks (8:1 on Onyx)
    readonly property color swaOnyx:   "#050407"                                     // ONYX: wells, tracks, reading beds
    readonly property color swaJet:    "#0E0C11"                                     // JET: body (sheets, tiles, controls)
    readonly property color swaLow:    highContrast ? "#C8C8C8" : Qt.rgba(194/255, 190/255, 195/255, 0.60)  // the deep end of the light / a 2nd series: the plum label tone, low (white at part strength reads grey)
    readonly property color swaWater:  highContrast ? "#C8C8C8" : Qt.rgba(1, 1, 1, 0.62)                         // rain / humidity: white, part strength
    readonly property color swaRoot:   highContrast ? Qt.rgba(1, 1, 1, 0.30) : Qt.rgba(1, 1, 1, 0.08)                         // the root of a fill
    readonly property color swaShade:  "#000000"                                    // a wash deepens: black at the caller's alpha
    readonly property color swaHair:   highContrast ? hcLine : Qt.rgba(194/255, 190/255, 195/255, 0.10)           // a divider: faded plum, faint
    readonly property color swaClear:  "transparent"
    readonly property color swaFkWash:    Qt.rgba(0, 0, 0, 0.3)                    // FaceKit instWash: the pool deepens
    readonly property color swaFkWashHot: Qt.rgba(0, 0, 0, 0.5)
    readonly property color swaDisabled: highContrast ? "#A0A0A0" : Qt.rgba(1, 1, 1, 0.42)                       // disabled: lower white, never a grey hex
    readonly property var   swaLadder: [swaW, swaOnyx, swaJet, swaLow, swaT3, swaT1, swaW]   // the rung ladder (lit, deep, body, deep end, quiet, text, peak)
    // a FILL under bleed is never a tint: a light tint (chosen / hover) is the deepest pool, a dark wash is Jet going to
    // Onyx as it deepens; nothing under 2 %. SwaPool draws it (feathered MbPool); a solid light stays light.
    // a ring survives only where it marks focus or the chosen thing: solid white, else nothing
    function swaRing(c) { return c.a > 0.5 ? swaW : highContrast && c.a > 0.02 ? hcEdge : swaClear; }
    function swaFill(c, a) {
        if (!mxBleed) return soften(c, a);
        if (a < 0.02) return Qt.rgba(0, 0, 0, 0);
        if (highContrast && a < 0.35) { var g = 0.04 + 0.06 * Math.min(1, a / 0.14); return Qt.rgba(g, g, g, 1); }      // a chosen or hovered fill can be seen
        var light = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b > 0.35;
        if (light && a >= 0.35) return Qt.rgba(c.r, c.g, c.b, a * c.a);   // a mark, a badge, a bar: it stays the light it is
        var t = Math.min(1, a / (light ? 0.14 : 0.30));
        return Qt.rgba(swaJet.r + (swaOnyx.r - swaJet.r) * t, swaJet.g + (swaOnyx.g - swaJet.g) * t, swaJet.b + (swaOnyx.b - swaJet.b) * t, 1);
    }
    // a seam (a 1 px divider or a drag grip): nothing at rest, a low white only while the hand is on it
    function swaSeam(a) { return highContrast ? hcLine : !mxBleed ? soften(swaSeamInk, a) : a > 0.7 ? Qt.rgba(1, 1, 1, 0.35) : swaClear; }
    // ONE typeface at every size: numbers are the UI sans with tabular figures, never the monospace face (code stays mono)
    readonly property string swaNum:  mxBleed ? fUi : fNum
    readonly property string swaTech: mxBleed ? fUi : fTech
    readonly property var    swaTnum: mxBleed ? ({ "tnum": 1 }) : ({})
    function swaHeroW(w) { return mxBleed ? Font.Light : w; }              // the one large reading of a surface: Inter Light
    // the twins
    readonly property color swaTextValue: mxBleed ? swaT1 : textValue
    readonly property color swaText: mxBleed ? swaT1 : text
    readonly property color swaTextBase: mxBleed ? swaT1 : textBase
    readonly property color swaPaleInk: mxBleed ? swaT1 : paleInk
    readonly property color swaPlatinum: mxBleed ? swaT1 : platinum
    readonly property color swaLookPale: mxBleed ? swaT1 : lookPale
    readonly property color swaIceInk: mxBleed ? swaT1 : iceInk
    readonly property color swaAccInk: mxBleed ? swaT1 : accInk
    readonly property color swaTextSoft: mxBleed ? swaT15 : textSoft
    readonly property color swaTextLabel: mxBleed ? swaT2 : textLabel
    readonly property color swaTextDim: mxBleed ? swaT2 : textDim
    readonly property color swaVioletLit: mxBleed ? swaT2 : violetLit
    readonly property color swaPlumLit: mxBleed ? swaT2 : plumLit
    readonly property color swaIndigoLit: mxBleed ? swaT2 : indigoLit
    readonly property color swaTextMuted: mxBleed ? swaT2 : textMuted
    readonly property color swaRoseCalBlue: mxBleed ? swaT2 : roseCalBlue
    readonly property color swaMxT2: mxBleed ? swaT2 : mxT2
    readonly property color swaTextHintInk: mxBleed ? swaT3 : textHintInk
    readonly property color swaSeamInk: mxBleed ? swaT3 : seamInk
    readonly property color swaWeave: mxBleed ? swaT3 : weave
    readonly property color swaAccent: mxBleed ? swaW : accent
    readonly property color swaAccentIce: mxBleed ? lmLive : accentIce
    readonly property color swaIcePrime: mxBleed ? swaW : icePrime
    readonly property color swaTealInk: mxBleed ? mbW : tealInk
    readonly property color swaTokenAccentInteractive: mxBleed ? lmLive : tokenAccentInteractive
    readonly property color swaAccFill: mxBleed ? swaW : accFill
    readonly property color swaOkMi: mxBleed ? mbW : okMi
    readonly property color swaWeaveGlow: mxBleed ? swaW : weaveGlow
    readonly property color swaIceCyan: mxBleed ? swaW : iceCyan
    readonly property color swaRoseMagenta: mxBleed ? swaW : roseMagenta
    readonly property color swaGold: mxBleed ? swaW : gold
    readonly property color swaGoldGlow: mxBleed ? swaW : goldGlow
    readonly property color swaAzure: mxBleed ? swaW : azure
    readonly property color swaAzureGlow: mxBleed ? swaW : azureGlow
    readonly property color swaTealGlow: mxBleed ? swaW : tealGlow
    readonly property color swaAmberGlow: mxBleed ? lmHot : amberGlow
    readonly property color swaPlum: mxBleed ? swaW : plum
    readonly property color swaTeal: mxBleed ? swaW : teal
    readonly property color swaCopper: mxBleed ? swaW : copper
    readonly property color swaRosePink: mxBleed ? swaW : rosePink
    readonly property color swaLookHot: mxBleed ? swaW : lookHot
    readonly property color swaIcePeak: mxBleed ? swaW : icePeak
    readonly property color swaRoseWhite: mxBleed ? swaW : roseWhite
    readonly property color swaRoseBlush: mxBleed ? swaW : roseBlush
    readonly property color swaLookPeak: mxBleed ? swaW : lookPeak
    readonly property color swaTokenAccentPrimary: mxBleed ? swaW : tokenAccentPrimary
    readonly property color swaTokenAccentPeak: mxBleed ? swaW : tokenAccentPeak
    readonly property color swaWarnMi: mxBleed ? lmHot : warnMi
    readonly property color swaDangerMi: mxBleed ? lmBad : dangerMi
    readonly property color swaStatusWarn: mxBleed ? lmHot : statusWarn
    readonly property color swaStatusDanger: mxBleed ? lmBad : statusDanger
    readonly property color swaWaterInk: mxBleed ? swaW : waterInk
    readonly property color swaCalGeneral: mxBleed ? swaW : calGeneral
    readonly property color swaCalWork: mxBleed ? swaW : calWork
    readonly property color swaCalTravel: mxBleed ? swaW : calTravel
    readonly property color swaCalPersonal: mxBleed ? swaW : calPersonal
    readonly property color swaCalHealth: mxBleed ? swaW : calHealth
    readonly property color swaCalBirthday: mxBleed ? swaW : calBirthday
    readonly property color swaRingInk: mxBleed ? swaW : ringInk
    readonly property color swaFocusRing: mxBleed ? swaW : focusRing
    readonly property color swaTbOnMark: mxBleed ? lmLive : tbOnMark
    readonly property color swaAccentInk: mxBleed ? swaOnyx : accentInk
    readonly property color swaAccentIceDim: mxBleed ? swaLow : accentIceDim
    readonly property color swaPlumFill: mxBleed ? swaLow : plumFill
    readonly property color swaRoseViolet: mxBleed ? swaLow : roseViolet
    readonly property color swaTokenAccentDeep: mxBleed ? swaLow : tokenAccentDeep
    readonly property color swaWaterFill: mxBleed ? swaWater : waterFill
    readonly property color swaWeaveDeep: mxBleed ? swaRoot : weaveDeep
    readonly property color swaVoid: mxBleed ? swaOnyx : void_
    readonly property color swaSurface: mxBleed ? swaOnyx : surface
    readonly property color swaVoidBase: mxBleed ? swaOnyx : voidBase
    readonly property color swaShelfDeep: mxBleed ? swaOnyx : shelfDeep
    readonly property color swaMatteTrackOff: mxBleed ? swaOnyx : matteTrackOff
    readonly property color swaElevated: mxBleed ? swaJet : elevated
    readonly property color swaSheetInk: mxBleed ? swaJet : sheetInk
    readonly property color swaInkTop: mxBleed ? swaJet : inkTop
    readonly property color swaTbRaisedTop: mxBleed ? swaJet : tbRaisedTop
    readonly property color swaVioletFill: mxBleed ? swaJet : violetFill
    readonly property color swaMatteControlHover: mxBleed ? swaJet : matteControlHover
    readonly property color swaTokenAccentGround: mxBleed ? swaJet : tokenAccentGround
    readonly property color swaShelfNone: mxBleed ? swaJet : shelfNone
    readonly property color swaWashInk: mxBleed ? swaShade : washInk
    readonly property color swaWashDim: mxBleed ? swaShade : washDim
    readonly property color swaRoseLavender: mxBleed ? swaShade : roseLavender
    readonly property color swaMxWarm: mxBleed ? swaShade : mxWarm
    readonly property color swaUiSeam: mxBleed ? swaHair : uiSeam
    readonly property color swaMatteHairline: mxBleed ? swaHair : matteHairline
    readonly property color swaTbEdgeRaised: mxBleed ? swaClear : tbEdgeRaised
    readonly property color swaTbOnFlat: mxBleed ? swaClear : tbOnFlat
    readonly property var swaLitLook: mxBleed ? swaLadder : litLook
    readonly property var swaLitIce: mxBleed ? swaLadder : litIce
    readonly property var swaLitState: mxBleed ? swaLadder : litState
    readonly property var swaStateLayer: mxBleed ? swaLadder : stateLayer
    readonly property var swaIceLayer: mxBleed ? swaLadder : iceLayer
    function swaCalCategoryColor(x) { return mxBleed ? swaT1 : calCategoryColor(x); }
    function swaInkThresh(x) { return mxBleed ? swaW : inkThresh(x); }
    function swaPipInk(x) { return mxBleed ? swaW : pipInk(x); }
    function swaRoseAt(t) { return mxBleed ? mbA(0.08 + 0.92 * Math.max(0, Math.min(1, t))) : roseAt(t); }   // white fades up toward the reading
    // == end sw-apps-1211 ==
    // == bleed-1211 tokens ==
    // BLACK GLASS (settings theme_black_glass, default on). the owner 12-11: "we should have built the black paint in glass"
    // and "i like the onyx jet but the smoke part is almost grey ... keep it all that dark black". Every MbPool is a body
    // of black glass (MbGlass.qml, shaders/mbglass.frag; the body copied from KCALB 7c86b93) made of his two named
    // blacks and nothing else: ONYX, the deepest (wells, reading beds), and JET, the body (tiles, controls, tracks).
    // No pixel of a pool is over Jet or under Onyx. Raised / chosen / under the pointer = a deeper Onyx pool and a
    // white point, never a lighter fill. theme_black_glass=false = the flat pools and their blacks as before.
    readonly property bool  mbGlass:       mxBleed && (highContrast || Prefs.themeBlackGlass)
    readonly property color mbOnyx:        "#050407"
    readonly property color mbJet:         "#0E0C11"
    readonly property real  mbGlassLip:    16                                         // px: the curved lip at a body's rim (KCALB bedLip)
    readonly property real  mbGlassThick:  13                                         // px: how thick the glass is (KCALB: the rear face's inset)
    readonly property real  mbGlassVeil:   0.40                                       // a body's core against its Jet face (KCALB's reading veil is .55 of a taller range)
    readonly property real  mbGlassRecess: 0.40                                       // a recess's wall against Jet (KCALB: a recess = its body x .4); its core is Onyx itself
    readonly property real  mbGlassMelt:   3                                          // px over which a body's own edge gives way to its feather (0.5 = the CSS step)
    // richglass-1212 (the owner 12-12: "the black is showing stuff in it, outlines, shapes"): on the rich glass a box that only
    // stands behind a reading is not drawn at all; what the hand needs (the pointer's place, a button, a field, a choice) is
    // one soft plum lift, because black on black cannot be seen. MbPool decides which. mbJet / mbOnyx stay (the bar's fog reads them).
    readonly property color mbLift:        highContrast ? "#141414" : Qt.rgba(20/255, 7/255, 18.5/255, 1)
    // glass_tone (12-12 1:20 AM, the owner: "stuff coming through the blacks like faint grey ... shapes"): COLOUR only, every
    // shape stays. Jet #0E0C11 is blue-grey and showed as grey boxes on the darker plum glass: the pool face takes the
    // plum's own hue at its darkest, the floor true black. mbJet / mbOnyx themselves stay (the bar's fog reads them).
    readonly property color mbGlassFace:   glassRich ? mbLift : glassTone ? "#080207" : mbJet
    readonly property color mbGlassFloor:  glassRich ? mbLift : glassTone ? "#000000" : mbOnyx                // what the glass absorbs toward: the deepest any pool pixel goes
    readonly property vector2d mbGlassShift: Qt.vector2d(-3, 0)                       // px: the rear face seen a little from the side (the column stands at the screen's right)
    // == end bleed-1211 ==
    // == phone-hub-1211 tokens ==
    // the phone hub's own marks: the Theme Master's under theme_bleed=false, black and white under bleed (no gold, no ember)
    readonly property color phLight:     mxBleed ? mbW  : mxL          // the one light
    readonly property color phLight2:    mxBleed ? mbA(mbBarFade[1]) : mxL2      // its root
    readonly property color phWarn:      mxBleed ? lmHot  : mxHot      // told by its words, never by a colour
    readonly property color phT1:        mxBleed ? mbW  : mxT1
    readonly property color phT2:        mxBleed ? mbT2 : mxT2
    readonly property color phT3:        mxBleed ? mbT3 : mxT3
    readonly property color phDeep:      mxBleed ? mbK0 : mxDeep
    readonly property color phInk:       mxBleed ? mbW  : mxWarm       // a hairline's ink, at an alpha
    readonly property color phBodyTop:   mxBleed ? mbCore : mxBodyTop  // the drawn phone's screen
    readonly property color phBodyBot:   mxBleed ? mbK2 : mxBodyBot
    readonly property color phRaisedTop: mxBleed ? mbTrk : mxRaisedTop // the alert on it
    // == end phone-hub-1211 ==
    // ══ 12-11 THEME REMAP (theme-rollout-1211) — generated by remapgen.py; edit the table there, not here ══
    // THE CENTRAL REMAP. While `mx` (settings theme_master, default true) is on, the shared interface tokens below
    // resolve to the theme master (three blacks, t1/t2/t3, the gold or cream light, ember for danger), so every
    // surface follows at once. Each keepX is today's definition, untouched; theme_master false = keepX = today.
    // The bar, the lock and the greeter read keepX directly (remapgen.py), so they never see the remap.
    readonly property color textValue: mx ? mxT1 : keepTextValue   // value text
    readonly property color text: mx ? mxT1 : keepText   // body text
    readonly property color textBase: mx ? mxT1 : keepTextBase
    readonly property color paleInk: mx ? mxT1 : keepPaleInk   // was cool #E4E6EA
    readonly property color platinum: mx ? mxT1 : keepPlatinum   // was cool #D4D7DC
    readonly property color textLabel: mx ? mxT2 : keepTextLabel   // label text
    readonly property color textDim: mx ? mxT2 : keepTextDim
    readonly property color violetLit: mx ? mxT2 : keepVioletLit   // was #B8B5BC
    readonly property color plumLit: mx ? mxT2 : keepPlumLit   // was #C8B6C6
    readonly property color indigoLit: mx ? mxT2 : keepIndigoLit
    readonly property color roseCalBlue: mx ? mxT2 : keepRoseCalBlue   // an event mark
    readonly property color textHintInk: mx ? mxT3 : keepTextHintInk   // hint text
    readonly property color seamInk: mx ? mxT3 : keepSeamInk   // a hairline inside a surface (softened)
    readonly property color accent: mx ? mxL : keepAccent
    readonly property color accentIce: mx ? mxL : keepAccentIce   // ON fill
    readonly property color icePrime: mx ? mxL : keepIcePrime   // the pale accent as a bar / value / series
    readonly property color accInk: mx ? mxT1 : keepAccInk   // the accent as glyph / word / line: under rose it was platinum text, so soft white (words are never in the light)
    readonly property color iceInk: mx ? mxT1 : keepIceInk
    readonly property color tealInk: mx ? mxL : keepTealInk   // playing / on / this one
    readonly property color tokenAccentInteractive: mx ? mxL : keepTokenAccentInteractive
    readonly property color lookHot: mx ? mxL : keepLookHot
    readonly property color rosePink: mx ? mxL : keepRosePink   // PORT.md "rose": the light
    readonly property color roseMagenta: mx ? mxL : keepRoseMagenta
    readonly property color weaveGlow: mx ? mxL : keepWeaveGlow   // a lit end
    readonly property color bvLight: mx ? mxL : keepBvLight   // a reading
    readonly property color cream: mx ? mxL : keepCream
    readonly property color iceCyan: mx ? mxL : keepIceCyan
    readonly property color tokenAccentPrimary: mx ? mxL : keepTokenAccentPrimary
    readonly property color tokenAccentPeak: mx ? mxLcore : keepTokenAccentPeak
    readonly property color lookPeak: mx ? mxLcore : keepLookPeak
    readonly property color lookPale: mx ? mxT1w : keepLookPale
    // ^ P1-T1: lookPale stays on the warm t1 under every look. greeter/Greeter.qml reads it (one gradient stop), and the login
    //   screen is not to change with this ticket; its other readers are the signature-look parts (CrystalGem, GlassMaterial).
    readonly property color tokenAccentGround: mx ? mxRaisedTop : keepTokenAccentGround   // was blue #3b6590
    readonly property color accFill: mx ? mxL : keepAccFill   // a fill / edge that means lit (softened)
    readonly property color okMi: mx ? mxL : keepOkMi   // ok / connected = on
    readonly property color litRimOn: mx ? mxA(mxL, 0.96) : keepLitRimOn
    readonly property color litRimOnHot: mx ? mxA(mxL, 1.0) : keepLitRimOnHot
    readonly property color accentIceDim: mx ? mxL2 : keepAccentIceDim   // the light, deep end
    readonly property color plumFill: mx ? mxL2 : keepPlumFill   // a second series
    readonly property color roseViolet: mx ? mxL2 : keepRoseViolet
    readonly property color weave: mx ? mxT3 : keepWeave   // was graphite #4A464E: a quiet mark (hover edge, done, picked) - a warm graphite, not the light
    readonly property color rosePearl: mx ? mxL : keepRosePearl   // a lit knob foot
    readonly property color roseWhite: mx ? mxLcore : keepRoseWhite   // lit text, ticks, the now point
    readonly property color roseBlush: mx ? mxLcore : keepRoseBlush
    readonly property color icePeak: mx ? mxLcore : keepIcePeak   // the brightest rung
    readonly property color ringInk: mx ? mxA(mxL, 0.9) : keepRingInk   // keyboard focus
    readonly property color tbFocusRim: mx ? mxA(mxL, 0.9) : keepTbFocusRim   // keyboard focus
    readonly property color tbOnRim: mx ? mxA(mxL, 0.62) : keepTbOnRim
    readonly property color tbOnRimHot: mx ? mxA(mxL, 0.8) : keepTbOnRimHot
    readonly property color tbOnGlow: mx ? mxA(mxL, 0.14) : keepTbOnGlow
    readonly property color tbOnMark: mx ? mxA(mxL, 0.85) : keepTbOnMark   // a chosen row marker
    readonly property color focusRing: mx ? soften(mxL, focusRingA) : keepFocusRing   // was plum
    readonly property color coverBloomOn: mx ? mxA(mxL, 0.15) : keepCoverBloomOn
    readonly property color crystalOnLit: mx ? mxLcore : keepCrystalOnLit   // the crystal ON: catches the light
    readonly property color crystalOnMid: mx ? mxA(mxL, 0.72) : keepCrystalOnMid
    readonly property color crystalOnFoot: mx ? mxA(mxL, 0.4) : keepCrystalOnFoot
    readonly property color crystalOnFace: mx ? mxA(mxL, 0.2) : keepCrystalOnFace
    readonly property color crystalPlateOnFace: mx ? mxA(mxL, 0.006) : keepCrystalPlateOnFace
    readonly property color roseLavender: mx ? mxWarm : keepRoseLavender   // the edge hue (softened)
    readonly property color washInk: mx ? mxWarm : keepWashInk   // a quiet wash (softened)
    readonly property color washDim: mx ? mxWarm : keepWashDim
    readonly property color roseLilac: mx ? mxWarm : keepRoseLilac   // the scroll thumb hue
    readonly property color roseEdgeCool: mx ? highContrast ? hcLine : mxA(mxWarm, 0.12) : keepRoseEdgeCool
    readonly property color hoverSheen: mx ? soften(mxT1, hoverSheenA) : keepHoverSheen
    readonly property color hoverWash: mx ? soften(mxWarm, hoverWashA) : keepHoverWash   // was plum
    readonly property color matteHairline: mx ? highContrast ? hcLine : mxA(mxWarm, 0.07) : keepMatteHairline
    readonly property color matteHairStrong: mx ? highContrast ? hcEdge : mxA(mxWarm, 0.12) : keepMatteHairStrong
    readonly property color matteSheenHi: mx ? mxA(mxWarm, 0.1) : keepMatteSheenHi
    readonly property color uiSeam: mx ? highContrast ? hcEdge : "#3B3731" : keepUiSeam   // was cool #3E4249
    readonly property color tbEdgeDeep: mx ? highContrast ? hcLine : mxA(mxWarm, 0.13) : keepTbEdgeDeep
    readonly property color tbEdgeBody: mx ? highContrast ? hcLine : mxA(mxWarm, 0.11) : keepTbEdgeBody
    readonly property color tbEdgeRaised: mx ? highContrast ? hcEdge : mxA(mxWarm, 0.15) : keepTbEdgeRaised
    readonly property color tbEdgeHot: mx ? highContrast ? hcEdge : mxA(mxWarm, 0.27) : keepTbEdgeHot
    readonly property color tbSheen: mx ? mxA(mxWarm, 0.08) : keepTbSheen
    readonly property color tbSheenHot: mx ? mxA(mxWarm, 0.16) : keepTbSheenHot
    readonly property color tbGrooveRim: mx ? highContrast ? hcLine : mxA(mxWarm, 0.11) : keepTbGrooveRim
    readonly property color tbGrooveLip: mx ? mxA(mxWarm, 0.12) : keepTbGrooveLip
    readonly property color tbDeepLip: mx ? mxA(mxWarm, mxLip) : keepTbDeepLip
    readonly property color crystalRimLit: mx ? mxA(mxWarm, 0.95) : keepCrystalRimLit
    readonly property color crystalRimMid: mx ? mxA(mxWarm, 0.46) : keepCrystalRimMid   // was lilac-cool
    readonly property color crystalRimFoot: mx ? mxA(mxWarm, 0.22) : keepCrystalRimFoot   // was cool
    readonly property color roseKnobTop: mx ? "#E9E2D6" : keepRoseKnobTop   // an off knob (was blue-grey #C7CBD8)
    readonly property color roseKnobFoot: mx ? "#A39B8E" : keepRoseKnobFoot   // (was #8E92A4)
    readonly property color tbDeepTop: mx ? mxDeep : keepTbDeepTop
    readonly property color tbDeepFoot: mx ? mxDeep : keepTbDeepFoot
    readonly property color wellTop: mx ? mxDeep : keepWellTop
    readonly property color wellFoot: mx ? mxDeep : keepWellFoot
    readonly property color tbBodyTop: mx ? mxBodyTop : keepTbBodyTop
    readonly property color tbBodyFoot: mx ? mxBodyBot : keepTbBodyFoot
    readonly property color inkTop: mx ? mxBodyTop : keepInkTop
    readonly property color tbRaisedTop: mx ? mxRaisedTop : keepTbRaisedTop
    readonly property color tbRaisedFoot: mx ? mxRaisedBot : keepTbRaisedFoot
    readonly property color tbRaisedHotTop: mx ? mxRaisedHotTop : keepTbRaisedHotTop
    readonly property color tbRaisedHotFoot: mx ? mxRaisedHotBot : keepTbRaisedHotFoot
    readonly property color matteControl: mx ? mxRaisedTop : keepMatteControl
    readonly property color matteControlHover: mx ? mxRaisedHotTop : keepMatteControlHover
    readonly property color violetFill: mx ? mxRaisedTop : keepVioletFill   // was smoke
    readonly property color violetDark: mx ? mxRaisedTop : keepVioletDark   // was purple #241C3E
    readonly property color roseIndigo: mx ? "#211F1C" : keepRoseIndigo   // was #2A2630
    readonly property color roseTrack: mx ? mxDeep : keepRoseTrack   // was blue-black #0E0D16
    readonly property color roseCobalt: mx ? mxBodyBot : keepRoseCobalt
    readonly property color roseInk: mx ? mxBodyBot : keepRoseInk   // was plum-black
    readonly property color sheetInk: mx ? mxBodyBot : keepSheetInk   // the opaque ground of a sheet / popover
    readonly property color elevated: mx ? mxBodyBot : keepElevated   // was plum-black
    readonly property color surface: mx ? mxDeep : keepSurface   // was teal-black #040b0e
    readonly property color void_: mx ? mxDeep : keepVoid_   // was teal-black #020506 (shadows: softened)
    readonly property var litState: mx ? [mxL, mxDeep, mxBodyTop, mxL2, mxT3, mxT1, mxLcore] : keepLitState   // the rung ladder
    readonly property var litLook: mx ? [mxL, mxDeep, mxBodyTop, mxL2, mxT3, mxT1, mxLcore] : keepLitLook
    readonly property var litIce: mx ? [mxL, mxDeep, mxBodyTop, mxL2, mxT3, mxT1, mxLcore] : keepLitIce
    readonly property var stateLayer: mx ? [mxL, mxDeep, mxBodyTop, mxL2, mxT3, mxT1, mxLcore] : keepStateLayer   // was the ice ladder (#33EEFF cyan ... #F7A2FF) even under rose
    readonly property var iceLayer: mx ? [mxL, mxDeep, mxBodyTop, mxL2, mxT3, mxT1, mxLcore] : keepIceLayer   // was cyan / navy / violet
    function bvAt(v) { return mx ? (v >= mxHotAt ? mxHot : mxL) : keepBvAt(v); }
    readonly property color windowRimA: mx ? mxL : keepWindowRimA   // the focused window ring: the light (was champagne metal #BDBAC2)
    readonly property color windowRimB: mx ? mxL2 : keepWindowRimB   // ... sweeping into its deep end (was #5A5660)
    readonly property color windowRimDark: mx ? "#1A1814" : keepWindowRimDark   // unfocused ring end: warm near-black (was #1A171D)
    readonly property color windowGlowStrike: mx ? mxLcore : keepWindowGlowStrike   // the beat strike: the light's core (was #CFCCD3)
    // ══ end THEME REMAP ══
    function mxAt2(v) { return v >= mxHotAt ? mxEmber2 : mxL2; }
    // ══ end THEME MASTER ═════════════════════════════════════════════════════════════════════════════════════════
    // 12-10 OFF-WHITE + CREAM (the owner: "lets try off white and cream ... wherever it looks best"): the warm light on
    // the three blacks - knobs, thumbs, slider ends, "on" glow, the accent ink. Never a fill colour of its own.
    readonly property color offWhite:         "#F4F1EC"
    readonly property color keepCream:            "#EDE3D1"
    readonly property color creamDeep:        "#B9AD9A"
    readonly property color keepPlatinum:         "#D4D7DC"
    readonly property color platinumDim:      "#8E939B"
    readonly property color keepAccentIce:         "#F1EDE6"   // 12-10: pearl (was champagne)
    readonly property color keepAccentIceDim:      "#9A948B"
    readonly property color keepTextValue:         "#F2EDE5"   // 12-09: IVORY (the owner: off-white / cream) - was cool #ECEEF5
    readonly property color keepTextLabel:         "#B2AA9F"   // 12-09: warm greige, brighter for small type - was blue-grey #A3A7B8
    readonly property color keepTextHintInk:       threeBlacks ? "#A0978C" : "#7C7469"   // (named textHintInk: Theme.textHint is already the font-hinting enum); 12-11 lifted: 4.5:1 on every one of the three blacks (was 3.1 on Raised)

    // ── MATTE TILE (matte-tile-1206; the owner 11:45 PM: reuse the Start app-icon tile, extracted, not approximated) ─────
    // The NYXUS-Dark app plate (/usr/share/icons/NYXUS-Dark/scalable/apps/nyxus-*.svg, Sept 8), same template on a 512 box.
    // The Start tile of shell 69d8ca9 (the 4:53 AM Dec 6 capture) is this plate + a contact shadow. MatteTile.qml draws the plate
    // from these tokens; the per-app strip colour is a (hue, deep) pair from matteHues. Plain values, not look-dependent.
    readonly property color matteGroundA:  "#1C1A22"          // the plate ground, diagonal, top-left
    readonly property color matteGroundB:  "#08070B"          //   ... to bottom-right
    readonly property real  matteBloomA:   0.07               // the bloom's peak alpha (a radial pool at the top)
    readonly property real  matteEdgeA:    0.16               // the 2 px edge's alpha (in the hue)
    readonly property var   matteHues: [["#D4D7DC", "#5A5F67"], ["#D4D7DC", "#5A5F67"], ["#D4D7DC", "#5A5F67"], ["#D4D7DC", "#5A5F67"], ["#D4D7DC", "#5A5F67"]]
                                       // 0 files/weather/account...  1 settings/terminal/clock  2 store/notes/calendar  3 media  4 calculator
    readonly property var   matteInks:  ["#E4E6EA", "#F0F1F3", "#F4F5F7", "#e0ada9", "#071318", "#cd5e56"]   // the glyph strokes of the app SVGs
    readonly property var   matteIceHue: ["#D4D7DC", "#5A5F67"]   // the default strip for everything that is not an app (ice / white)
    // the plate a MatteTile draws for an outside app's bare logo (chromium, thunderbird): the 69d8ca9 glacier values, fixed
    readonly property color matteOutTop:  Qt.color("#24222A")
    readonly property color matteOutMid:  Qt.color("#121016")
    readonly property color matteOutFoot: Qt.color("#060509")
    readonly property color matteOutEdge: soften(Qt.color("#D4D7DC"), 0.12)
    readonly property color matteOutRule: Qt.color("#D4D7DC")  // the top rule of a plain outside plate (the glacier lookLayer[0])
    readonly property color matteOutRuleChromium: "#D4D7DC"    // 12-09: platinum (was pink #F7A2FF)
    readonly property color plateTop:  lookMagma ? Qt.tint(Qt.lighter(surfaceBase, 1.4), Qt.rgba(tealGlow.r, tealGlow.g, tealGlow.b, 0.22))
                                                 : Qt.darker(Qt.color(keepIceLayer[4]), 2.2)
    readonly property color plateMid:  lookMagma ? Qt.tint(surfaceBase, Qt.rgba(tealGlow.r, tealGlow.g, tealGlow.b, 0.07))
                                                 : Qt.darker(Qt.color(keepIceLayer[1]), 3.4)
    readonly property color plateFoot: lookMagma ? voidBase                     : Qt.darker(Qt.color(keepIceLayer[1]), 14)
    // The plate's hairline edge: the look's glow at the same faint strength in both looks. (It was
    // 0.22 on Magma for one commit, copied from the Magma icons, whose edge is 2 units on a 512 box:
    // a twentieth of a pixel at this size. As a 1 px border on a 28 px plate that was a bright ring
    // all the way round; the approved plate has only a soft top light.)
    readonly property color plateEdge: lookMagma ? soften(tealGlow, aWash)
                                                 : soften(Qt.color(keepIceLayer[4]), aWash)

    // THE FLAT PLATE (owner 12-06: "different tints ... I like the way those look, system wide"). Every value below is
    // read off the NYXUS icon-set plate (NYXUS-Dark/scalable/apps/nyxus-archive.svg, viewBox 512, plate 460 at rx 116),
    // so a drawn plate (FlatInset / IconChip) and the house art are the same material. They do not follow the look.
    // ROSE (decision #97, PORT.md 1.3): with Theme.rose the plate takes the rose tint (ground, bloom, arc, ring, ink);
    // the recipe itself (FlatInset / IconChip) is untouched. rose off = the ice values exactly.
    readonly property color chipGroundTop:  rose ? "#100b26" : "#071318"                 // icon plate ground, diagonal start (top-left)
    readonly property color chipGroundFoot: rose ? "#05030f" : "#020506"                 // icon plate ground, diagonal end (bottom-right)
    readonly property color chipBloom:      rose ? Qt.rgba(100/255, 80/255, 255/255, 0.36)
                                                 : Qt.rgba(0x52/255, 0xa0/255, 0xea/255, 0.30)  // top bloom: #52a0ea 0.30 -> 0, radial at (0.5, 0.16), r 0.7
    readonly property color chipArcA:       rose ? "#8E8B92" : "#52a0ea"   // 12-10 graphite (was blue #6f8bff)                 // the top arc line, left end
    readonly property color chipArcB:       rose ? "#CFCCD3" : "#064f95"   // 12-10 pearl (was pink #ff4f9e)                 // the top arc line, right end
    readonly property color chipRing:       rose ? Qt.rgba(130/255, 120/255, 255/255, 0.30)
                                                 : Qt.rgba(0x52/255, 0xa0/255, 0xea/255, 0.22)  // the edge ring: #52a0ea at 0.22
    readonly property color chipInk:        rose ? "#E4E2E6" : "#b7e6f2"   // 12-10 neutral pearl                 // the glyph ink of the icon art
    // MIDNIGHT INK plate (the mock's --chipTop/--chipFoot/--chipPool/--chipRing/--chipArc/--chipInk). The BAR keeps the chip* values above
    // (it must stay pixel-identical); every other IconChip / FlatInset user sets `matte: true` and reads these.
    readonly property color chipMiGroundTop:  threeBlacks ? keepTbBodyTop : Qt.rgba(24/255, 19/255, 28/255, 0.62)   // 12-11 three blacks (was Qt.rgba(24/255, 19/255, 28/255, 0.62))
    readonly property color chipMiGroundFoot: threeBlacks ? keepTbBodyFoot : Qt.rgba(8/255, 6/255, 10/255, 0.82)   // 12-11 three blacks (was Qt.rgba(8/255, 6/255, 10/255, 0.82))
    readonly property color chipMiBloom:      threeBlacks ? Qt.rgba(248/255, 236/255, 214/255, 0.030) : Qt.rgba(220/255, 218/255, 224/255, 0.06)   // 12-11 the kit: an icon chip's top light stays under 17 sRGB (it rendered 20-21) and is the same warm light as the crystal's bloom
    readonly property color chipMiArcA:       "#D4D7DC"
    readonly property color chipMiArcB:       "#8E939B"
    readonly property color chipMiRing:       threeBlacks ? keepTbEdgeBody : Qt.rgba(214/255, 218/255, 224/255, 0.10)   // 12-11 three blacks (was Qt.rgba(214/255, 218/255, 224/255, 0.10))
    readonly property color chipMiInk:        "#E4E6EA"
    // the mock's .chip states (Midnight Ink): sheen, hover ring / arc, the ON ice tile
    readonly property color chipMiSheen:      threeBlacks ? keepTbSheen : Qt.rgba(226/255, 229/255, 234/255, 0.14)   // 12-11 three blacks (was Qt.rgba(226/255, 229/255, 234/255, 0.14))
    readonly property color chipMiHotRing:    threeBlacks ? keepTbEdgeHot : Qt.rgba(214/255, 218/255, 224/255, 0.20)   // 12-11 three blacks (was Qt.rgba(214/255, 218/255, 224/255, 0.20))
    readonly property color chipMiHotArc:     threeBlacks ? keepTbSheenHot : Qt.rgba(226/255, 229/255, 234/255, 0.22)   // 12-11 three blacks (was Qt.rgba(226/255, 229/255, 234/255, 0.22))
    readonly property color chipMiOnTop:      threeBlacks ? keepTbRaisedTop : orchidAccent ? "#4A2246" : "#1A171D"   // 12-11 three blacks (was orchidAccent ? "#4A2246" : "#1A171D")
    readonly property color chipMiOnFoot:     threeBlacks ? keepTbRaisedFoot : orchidAccent ? "#200D1D" : "#050407"   // 12-11 three blacks (was orchidAccent ? "#200D1D" : "#050407")
    readonly property color chipMiOnArc:      threeBlacks ? keepTbOnRimHot : orchidAccent ? Qt.rgba(214/255, 170/255, 208/255, 0.70) : Qt.rgba(226/255, 229/255, 234/255, 0.50)   // 12-11 three blacks (was orchidAccent ? Qt.rgba(214/255, 170/255, 208/255, 0.70) : Qt.rgba(226/255, 229/255, 234/255, 0.50))
    readonly property color chipMiOnRing:     threeBlacks ? keepTbOnRim : orchidAccent ? Qt.rgba(196/255, 139/255, 190/255, 0.55) : Qt.rgba(237/255, 227/255, 209/255, 0.34)   // 12-11 three blacks (was orchidAccent ? Qt.rgba(196/255, 139/255, 190/255, 0.55) : Qt.rgba(237/255, 227/255, 209/255, 0.34))
    readonly property color chipMiDrop:       Qt.rgba(0, 0, 0, 0.35)
    readonly property real  chipRadiusK:    0.25                      // plate radius / plate size (116 / 460)
    readonly property real  chipArcInsetK:  0.117                     // arc inset from the plate side / plate width (54 / 460)
    readonly property real  chipArcYK:      0.074                     // arc centre below the plate top / plate height (34 / 460)
    readonly property real  chipArcWK:      0.030                     // arc stroke / plate size (14 / 460)
    readonly property int   chipSmall:      16                        // below this height a plate is ground + ring only (no bloom, no arc)

    // The floor (grammar s1c). ONE rule, two cases - not two materials.
    // Desktop-level surfaces (widgets) keep the canonical no-floor. Floating
    // surfaces sit over app windows and need a floor or the window reads
    // through. 0.90 chosen by measurement over a busy window, 2026-11-28.


    readonly property real floorAlpha: 0.98

    // The z ladder (grammar s8). Within a surface, then between surfaces.
    readonly property int zFloor:   0
    readonly property int zPaint:   1
    readonly property int zSwell:   2
    readonly property int zEdge:    3
    readonly property int zSeam:    4
    readonly property int zContent: 10
    readonly property int zScrim:   50
    readonly property int zDesktop: 0
    readonly property int zWidgets: 10
    readonly property int zPanels:  20
    readonly property int zMenus:   30
    readonly property int zDialogs: 40
    readonly property int zToasts:  50
    readonly property int zOsd:     60

    // The chamfer is NOT a Theme token. It is a setting, and it lives in
    // Prefs.panelChamfer — Prefs reads Theme, so a Theme that read Prefs
    // back would close a singleton cycle. Surfaces take it from there.

    // ── type ─────────────────────────────────────────────────────────
    // Seven sizes. Not eight. The old shell had twelve, most of them one
    // pixel apart, none of them chosen.
    //
    // SIX FACES, and the shell may not invent a seventh. The app layer has
    // carried six since the graffiti set landed (`nyxus_palette.py`:
    // FONT_GRAFFITI / FONT_SCRIPT / FONT_TECH alongside Inter, Inter Display
    // and JetBrainsMono) while this file knew only four — and of those four it
    // used two: measured 2026-08-10, `fUi` 129 sites to `fUiTitle` 10, against
    // an app layer that runs Inter Display 59 to Inter 14. Same palette, and
    // the shell still did not sound like the apps, because a build's voice is
    // its type as much as its colour. These are the SAME six the apps use, in
    // the same roles, so a headerbar and a bar label are one system.
    //
    // ⛔ Every family below is RESOLVED against what is actually installed.
    // A family Qt cannot find is not an error — it silently falls back to
    // whatever the platform picks, which is how a display face becomes
    // DejaVu on one machine and nobody notices until a photograph. `fIcon`
    // has been resolved since the Font Awesome major moved under it and
    // turned every status glyph into an empty box; the other five now get
    // the same treatment, each with a sibling to degrade to rather than a
    // guess. `fam()` returns the first installed candidate, and the last
    // candidate in every list is a face the base system is certain to have.
    function fam(want) {
        const have = Qt.fontFamilies();
        for (let i = 0; i < want.length; ++i)
            if (have.indexOf(want[i]) >= 0) return want[i];
        return want[want.length - 1];
    }
    function withPreferred(primary, want) {
        var out = [];
        var p = String(primary || "").trim();
        if (p !== "")
            out.push(p);
        for (var i = 0; i < want.length; ++i)
            if (out.indexOf(want[i]) < 0)
                out.push(want[i]);
        return out;
    }

    // TRK-4210 · Fonts used to stop at GTK/Qt/fontconfig. The shell now
    // resolves the same settings, defensively: the default Inter path remains
    // byte-for-byte the old title/body split, but a non-default family or mono
    // face is tried first. Type size is the app point size normalised to the
    // shipped 11 pt, then multiplied by Accessibility's font_scale.
    readonly property real typeScale: Math.max(0.65, Math.min(2.0,
        (Prefs.uiFontSize / 11.0) * Prefs.textScale))
    function typePx(px) { return Math.max(1, Math.round(px * typeScale)); }

    // The workhorse. Every label, every menu row, every body string.
    readonly property string fUi:      fam(withPreferred(Prefs.uiFontFamily,
                                            ["Inter", "Inter Variable",
                                             "Adwaita Sans", "Cantarell", "sans-serif"]))
    // Titles, headers and anything the eye lands on FIRST. Inter Display is
    // Inter's tight-tracked optical sibling — at 20px and up it is visibly
    // less loose, which is the whole reason the apps lead with it.
    readonly property string fUiTitle: fam(withPreferred(
                                            Prefs.uiFontFamily === "Inter" ? "" : Prefs.uiFontFamily,
                                            ["Inter Display", "Inter",
                                             "Adwaita Sans", "sans-serif"]))
    // Numerals and anything that must not reflow as its value changes:
    // clocks, meters, percentages, byte counts. Tabular by construction.
    readonly property string fNum:     fam(withPreferred(Prefs.uiFontMono,
                                            ["JetBrainsMono Nerd Font", "JetBrainsMono NF",
                                             "JetBrainsMono Nerd Font Mono", "Adwaita Mono",
                                             "monospace"]))
    // Status glyphs. The ISO and the machine you preview on do not always
    // carry the same Font Awesome major, and a family that is not there
    // renders EVERY status glyph as an empty box — a bar that looks broken
    // for a packaging reason.
    //
    // ⛔ THE FACE, NOT JUST THE FAMILY (TRK-2823, measured 2026-08-24).
    //   Font Awesome Free ships its regular and its solid weights as TWO
    //   SEPARATE FILES, and fontconfig gives the solid file TWO family
    //   names. On this host and on the ISO (`otf-font-awesome`, currently
    //   the 7 series) `fc-list` reports exactly:
    //       fa-regular-400.woff2: Font Awesome 7 Free:style=Regular
    //       fa-solid-900.woff2:   Font Awesome 7 Free,
    //                             Font Awesome 7 Free Solid:style=Solid,Regular
    //   So "Font Awesome 7 Free" is ONE family holding TWO FACES, and a
    //   `Text` at DEFAULT WEIGHT resolves the REGULAR one — 362 glyphs
    //   against solid's 2009. It is a STYLE miss, not a missing family,
    //   which is why it was invisible to every check: the family really was
    //   installed and really did resolve.
    //   Every solid-only code point then falls through Qt's per-glyph
    //   fallback and lands on JetBrainsMono Nerd Font, whose PUA blocks are
    //   (derived here with fontTools `getBestCmap()`, not quoted):
    //       fa      ed00–f2ff   1475 glyphs   (U+F2FF = fa-magento)
    //       linux   f300–f381    130 glyphs
    //       oct     f400–f533    308 glyphs   (U+F533 = oct-bookmark_slash)
    //     and NOTHING above U+F533.
    //   That map predicts the two different symptoms exactly, and the
    //   render before this change matched it:
    //     · `f519` is inside the OCTICON block — `oct-sort_asc` — so it
    //       drew a confident WRONG MARK, an ascending-sort glyph where a
    //       Font Awesome mark belonged. A wrong mark, not a box, is the
    //       dangerous half: nothing looks broken.
    //     · `e06c` `f8cc` `f7c2` `f53f` `f3ed` `f625` `f390` are absent
    //       from that font at any code point, so they drew TOFU.
    //   Meanwhile `fc-query` reported every one of them present in
    //   fa-solid-900. **fontconfig said yes and the screen said no**,
    //   because fontconfig was answering about the FILE and Qt was
    //   answering about the FACE it picked out of the family.
    //   The unambiguous "… Free Solid" name — the second family fontconfig
    //   puts on the solid file, and the one that selects that face with no
    //   weight involved — was already in the list, dead last, where it
    //   could never be reached.
    //
    //   So: SOLID NAMES FIRST, newest major first (the ISO tracks Arch's
    //   `otf-font-awesome`, which is the 7 series today). The bare family
    //   names are kept BELOW them as a degrade path for a host that ships
    //   only the regular file; drawing the regular face is still better
    //   than drawing nothing. `FontAwesome` is the FA4 single-file name,
    //   which is solid by construction and needs no suffix.
    //
    //   ⚠ A FAMILY NAME, NOT A WEIGHT TOKEN, AND THAT WAS MEASURED.
    //   The obvious alternative fix is to pair `fIcon` with a weight, since
    //   the call sites that already set `font.weight: Font.Black`
    //   (TogglePill.qml, SliderRow.qml) were never broken. That is NOT
    //   needed and would be worse — it would put the burden on ~30 call
    //   sites and break the next one that forgets. Measured instead:
    //   `Qt.fontFamilies()` on this host returns "Font Awesome 7 Free
    //   Solid" as its OWN entry among 564 families, and a `Text` in that
    //   family at DEFAULT WEIGHT — no `font.weight` set at all — draws all
    //   eight of the code points above as their correct marks, where the
    //   bare family at the same default weight draws one wrong mark and
    //   six boxes. The family name alone selects the face, so no call site
    //   has to know anything.
    //   Proof: docs/proof/theme-tokens-0824/ — `family-glyph-ab.png` is
    //   that side-by-side, and `look-row-before-after.png` is the live
    //   Settings › About "Look" row (`f53f`, palette) going from a crossed
    //   box to a palette with nothing changed but this list.
    readonly property string fIcon:    fam(["Font Awesome 7 Free Solid",
                                            "Font Awesome 6 Free Solid",
                                            "Font Awesome 5 Free Solid",
                                            "Font Awesome 7 Free",
                                            "Font Awesome 6 Free",
                                            "Font Awesome 5 Free",
                                            "FontAwesome"])
    // ── the three character faces ────────────────────────────────────
    // These ship in the profile at usr/share/fonts/nyxus/ and are the
    // build's accent voices. They are RARE BY RULE: a character face used
    // twice on one surface stops being character and becomes noise. One per
    // surface, maximum, and never on anything the user has to read at speed.
    //
    // Spray-paint wordmark. The product's own name and nothing else —
    // this is a signature, not a heading style.
    readonly property string fMark:    fam(["Permanent Marker", "Inter Display",
                                            "Inter", "sans-serif"])
    // Handwriting. Greetings and human flourishes — a welcome line, a
    // sticky note. Never a control, never a value, never a system string.
    readonly property string fScript:  fam(["Caveat", "Inter Display",
                                            "Inter", "sans-serif"])
    // Chunky techno numerals. The BIG readouts only — a lock-screen clock,
    // a gauge centre. Its lowercase is weak and its digits are wide, so it
    // earns its place at display size and nowhere below it.
    // The colour-emoji face. A TOKEN and not a literal, because 13q21's rule
    // is that nothing in the shell writes a font family — the first cut of
    // EmojiPicker.qml did, twice, and the gate caught it. `noto-fonts-emoji`
    // is in BOTH package tiers, so the first name always resolves on a real
    // install; the fallbacks are for a dev host that has a different emoji
    // font, and the last resort is fUi, which will draw the code point in
    // whatever monochrome face covers it rather than drawing tofu.
    readonly property string fEmoji:   fam(["Noto Color Emoji", "Noto Emoji",
                                            "Apple Color Emoji", "Segoe UI Emoji",
                                            "sans-serif"])

    readonly property string fTech:    fam(["Orbitron", "JetBrainsMono Nerd Font",
                                            "Adwaita Mono", "monospace"])

    // What actually resolved, for the gate and for anyone reading a log.
    // A missing face is a packaging bug that is invisible on screen — it
    // just looks slightly wrong — so it gets printed rather than guessed at.
    readonly property var fResolved: ({
        ui: fUi, title: fUiTitle, num: fNum, icon: fIcon,
        mark: fMark, script: fScript, tech: fTech
    })

    // One rung ABOVE display, and it has exactly one tenant: the desk
    // clock chip, which is read across a room rather than at the screen.
    // It was a bare `64` in Widgets.qml — the only size in the shell that
    // had escaped this ladder, which is how a ladder quietly stops being
    // one. Nothing else may take it without a reason written here.
    readonly property int tJumbo:   typePx(64)
    readonly property int tDisplay: typePx(30)
    readonly property int tTitle:   typePx(20)
    readonly property int tHead:    typePx(15)
    readonly property int tBody:    typePx(13)
    readonly property int tLabel:   typePx(12)
    readonly property int tCaption: typePx(11)   // 12-09: 10 read soft on glass
    readonly property int tMicro:   typePx(10)
    // 1× panel: FreeType native glyphs, not Qt's distance-field raster.
    // Fractional scale would prefer QtRendering; this machine is scale 1.
    readonly property int textRender: Text.NativeRendering
    readonly property int textHint: Font.PreferFullHinting
    // CRISP PASS (p27): the shell-wide text pipeline. CurveRendering draws the glyph outlines
    // straight from the font: same shapes, widths and weight as the default (QtRendering), but
    // with harder stem edges (measured +15..20% edge, no wider layout, no colour fringes), and it
    // stays sharp under scale and rotation. Change this ONE line to Text.QtRendering to undo the
    // whole pass. (textRender above stays as it was for the apps that already chose it.)
    readonly property int textCrisp: Text.NativeRendering   // 12-09: hinted FreeType - small type was soft under CurveRendering (the owner "blurry")

    // ── weight ───────────────────────────────────────────────────────
    // Four weights, named by their job rather than their number, because
    // "600" at the call site tells you nothing about why. Inter ships the
    // whole range; the fallbacks synthesise, which is another reason the
    // resolution above matters.
    readonly property int wBody:   Font.Normal     // 400 — running text
    readonly property int wLabel:  Font.Medium     // 500 — labels, menu rows
    readonly property int wStrong: Font.DemiBold   // 600 — headers, active tab
    readonly property int wTitle:  Font.Bold       // 700 — titles, wordmarks

    // The system's own voice: uppercase, wide-tracked, quiet. Used for
    // anything the system says ABOUT ITSELF, never for user content.
    readonly property real trackMicro:  1.4
    readonly property real trackTitle: -0.4
    // Display type is set LOOSER than title type on purpose: at 30px the
    // negative tracking that tightens a 20px title starts closing counters.
    readonly property real trackDisplay: -0.2
    // The character faces are drawn, not fitted, and tracking them like a
    // UI face is what makes a display font look like a mistake. Marker and
    // script want air; Orbitron is already wide and wants none.
    readonly property real trackMark:    0.6
    readonly property real trackTech:    0.0
    // A script face must NEVER take the negative tracking that tightens a
    // UI title — the letters are joined, and pulling them together closes
    // the joins into a smear.
    readonly property real trackScript:  0.0

    // Caveat's x-height is roughly three-quarters of Inter's at the same
    // pixel size, so a greeting set at `tDisplay` next to a clock set at
    // `tDisplay` reads a size and a half smaller than it measures. Script
    // sites multiply by this instead of hardcoding a bigger number, so the
    // relationship survives a change to the size ladder.
    readonly property real scriptScale: 1.34

    // ── motion ───────────────────────────────────────────────────────
    // One physical system. Exits are faster than entrances on purpose:
    // an entrance is information being delivered, an exit is latency.
    readonly property real motionScale: Prefs.reducedMotion ? 0.0 : 1.0
    function motionMs(ms) { return Math.max(0, Math.round(ms * motionScale)); }
    readonly property int durInstant:  motionMs(90)
    readonly property int durQuick:    motionMs(150)
    readonly property int durBase:     motionMs(260)
    readonly property int durRise:     motionMs(340)
    readonly property int durSink:     motionMs(200)
    readonly property int durSettle:   motionMs(640)
    readonly property int durCeremony: motionMs(900)

    // Cubic-bézier control points for `easing.bezierCurve`.
    readonly property var curveRise: [0.16, 1.00, 0.30, 1.00, 1, 1]
    readonly property var curveSink: [0.55, 0.00, 0.85, 0.15, 1, 1]
    readonly property var curveMove: [0.62, 0.00, 0.20, 1.00, 1, 1]
    // 4% overshoot. CONFIRMATIONS ONLY — a toggle committing, a value
    // landing. Never on anything the user did not just cause.
    readonly property var curveSnap: [0.30, 1.42, 0.55, 1.00, 1, 1]

    readonly property int riseDist: 14   // how far small things travel up

    // ══ POLISH PRIMITIVES (owner's polish spec, 2026-11-28) ══════════════
    // Surfaces READ these; nobody invents their own. Components that use
    // them: SmoothRect (crisp edge), CanonEdge (the ONE canonical edge),
    // HoverWash (hover/press), Presence (open/close), FocusRing, GreetingGlow.
    // Named durations the owner asked for (motionMs zeroes them under
    // Prefs.reducedMotion):
    readonly property int durHover:  motionMs(120)   // hover wash / sheen in+out
    readonly property int durOpen:   motionMs(160)   // open/close fade and rise, no bounce
    // ONE OPEN / CLOSE MOTION (one-surface-1212). Two sizes, the same curves:
    //   a pop (menu, dialog, sheet, switcher, toast)     openMs(open)        durOpen both ways
    //   a panel that travels (Start, task view, pull-down, power)  openMs(open, true)  durRise up, durSink down
    //   curve: openCurve(open) = curveRise opening, curveSink closing. Use with easing.type: Easing.BezierSpline.
    function openMs(open, travels) { return travels ? (open ? durRise : durSink) : durOpen; }
    function openCurve(open) { return open ? curveRise : curveSink; }
    readonly property int openRiseBy: 10      // px a pop-up rises as it appears (OpenRise)
    // the Start mark (StartMark / MbPaint.eclipse): how far round the light has come at rest and under the pointer
    // (1 = all the way: Start is open), and the quiet white of the unlit limb
    readonly property real startArcRest: 0.34
    readonly property real startArcHover: 0.62
    readonly property real startLimbA: 0.14
    // a switch that is ON (glass_tone pill): white light rising toward the knob, and a brighter rim. the owner 12-12 5:40 AM
    // on the decide sheet: ON was the one place a colour (plum) still marked a state; white is the only light.
    // corners-1212: the pale glow DeepShadow used to lay around floating panels. Off under the look: every host cut it
    // into a square (see DeepShadow.qml). One number brings it back.
    readonly property real dsGlowA: mxBleed ? 0 : 0.10
    // light-meaning-1212: with an accent the ON track is the accent itself (the knob stays the white light)
    readonly property color swOnFoot: lmHue ? lmA(0.46) : mbA(0.05)
    readonly property color swOnHead: lmHue ? lmA(0.92) : mbA(0.30)
    readonly property color swOnRim:  lmHue ? lmA(0.90) : mbA(swOnRimA)
    readonly property real swOnRimA: highContrast ? 1.0 : rd ? 0.66 : 0.40
    // the Start tile when it carries the mark: larger than the app tiles (40) so it reads as the button it is, inside the
    // bar's 52; and how far it stands off from the rail and the first app, on each side
    readonly property int startTile: 48
    readonly property int startGap: s5
    // LoginCurtain (login -> desktop as one flow): how young the session must be to show it, how long the shell gets to
    // draw after its settings arrive, how long to wait for the desktop icons, and the hard limit after which it lifts anyway
    readonly property int loginCurtainFreshS: 25
    readonly property int loginCurtainSettleMs: 500     // 12-13: was 900. The sky now reports its own first frame (Bus.skyPainted), so this is only the bar/widgets' moment to draw
    readonly property int loginCurtainIconsMs: 2600
    readonly property int loginCurtainCapMs: 7000
    readonly property int openRisePx: 6              // how far an opening surface rises
    // Hover = soft lit wash + faint sheen; press = slight dim. Alphas are
    // multipliers of the ladder, not new colours.
    readonly property real hoverWashA:  aWash        // 0.10 lit wash
    readonly property real hoverSheenA: 0.14         // 1 px top sheen, peak
    readonly property real pressDimA:   0.32         // slight dim under a press (round 2: 0.16 read the same as hover)
    // Search focus ring: thin and lit, never a second outline colour.
    readonly property real focusRingW:     1        // logical px, snapped to device px
    readonly property int  focusRingGap:   2        // gap outside the field
    readonly property real focusRingA:     aFocus
    readonly property real focusRingHaloA: aRim
    // Greeting: very soft glow in the theme colour, barely there.
    readonly property real greetGlowA: 0.13
    // THE canonical edge = the live widgets' `classic` face (Widgets.qml
    // 733-888). Read by CanonEdge.qml; surfaces that look dull used
    // glaze 0.42 / bleed 0.55 instead.
    readonly property real edgePaintMid:      0.34
    readonly property real edgeGlaze:         1.0
    readonly property real edgeBleed:         1.0
    readonly property real edgeEdging:        0.85
    readonly property int  edgeMirrorDepth:   10
    readonly property real edgeMirrorStrength: 0.46
    readonly property real edgeSeamA:         0.45   // seam = soften(lookSeam, edgeSeamA)
    readonly property real edgeSeamHoverA:    0.85
    readonly property color edgeSeam:         soften(lookSeam, edgeSeamA)
    readonly property color pressDim:         soften(swellGroundFoot, pressDimA)
    readonly property color keepHoverWash:        soften(plumGlow, hoverWashA)
    readonly property color keepHoverSheen:       soften(keepText, hoverSheenA)
    // T-0185: under theme_bleed the ring, its halo and the greeting's glow were the orchid plumGlow (#F7A2FF). The ring and
    // the halo are white now, the glow behind Start's greeting is the Control Board's wine. Undo: plumGlow in all three.
    readonly property color keepFocusRing:        soften(mxBleed ? mbW : plumGlow, focusRingA)
    readonly property color focusRingHalo:    soften(mxBleed ? mbW : plumGlow, focusRingHaloA)
    readonly property color greetGlow:        soften(mxBleed ? wineLine : plumGlow, greetGlowA)


    // ── elevation · light, never shadow ──────────────────────────────
    // On a near-black desktop a drop shadow is invisible, and faking one
    // gives a dirty smudge. Things nearer to you EMIT MORE LIGHT.
    // Read by Pane.qml as (rim intensity, bloom radius in px).
    readonly property real e0Rim: 0.38;  readonly property real e0Bloom:  0
    readonly property real e1Rim: 0.72;  readonly property real e1Bloom:  10
    readonly property real e2Rim: 1.05;  readonly property real e2Bloom: 30
    readonly property real e3Rim: 1.35;  readonly property real e3Bloom: 48

    // ── the rim as a STATE CUE · dispersion gain (TRK-3546) ──────────
    // The elevation ladder above says how BRIGHT a surface's rim is. This
    // says how WIDELY that surface splits the one sweep — its refractive
    // index, not its colour. See shaders/pane.frag's header for why the
    // gain and never a hue bias: a bias gives every pane its own lamp and
    // breaks MirrorEdge.qml's one-light rule; a gain keeps one lamp and
    // changes only how good a prism each surface is.
    //
    // rimDisp0 is 1.0 and must stay 1.0 — it IS the shipped rim, and every
    // resting surface in the build sits exactly there. Only the two deltas
    // are the owner's dial:
    //
    //   rimDispGain  how far attention (focus, or a `live` surface) pushes
    //                the spread toward the sweep's ends.
    //   rimDispDrop  how far dormancy pulls the spread toward the middle.
    //                Held smaller than the gain on purpose: a sleeping
    //                surface should recede, and a receding cue that shouts
    //                is a contradiction.
    //
    // ⚠ BOTH SHIP AT ZERO, AND THAT IS DELIBERATE. The owner rules on look,
    // so this lands as a mechanism and a comparison, not as a change to his
    // desktop. At 0.00 / 0.00 the rim is byte-identical to before TRK-3546 —
    // measured, not assumed: docs/proof/rim-0831 frame A has LIVE and DORMANT
    // differing from RESTING by max 0 of 255 across the whole card.
    //
    // docs/proof/rim-0831/SHEET-rim-states.png is the ruling sheet. Measured
    // on its bare row, LIVE against RESTING (the pure cue — `live` moves only
    // the spread, where focus also moves brightness):
    //
    //     0.00 / 0.00   max delta   0 of 255      the shipped rim
    //     0.30 / 0.18   max delta  12 of 255      RIM's recommendation
    //     0.75 / 0.45   max delta  30 of 255      pushed
    //
    // Reach at 0.30 (left edge, n = (-1, 0)): resting sweep position 0.146
    // (teal into azure), attended 0.079, dormant 0.221. None of the three
    // leaves the five shipped stops, at any setting, because the gain only
    // ever samples the sweep.
    readonly property real rimDisp0:    1.00
    readonly property real rimDispGain: 0.00
    readonly property real rimDispDrop: 0.00

    // A Pane's bloom is drawn OUTSIDE its rectangle, so every window that
    // hosts a blooming surface has to be bigger than the surface or the glow
    // gets sliced off at the window edge — which is what made the flyout look
    // like it was tucked under the taskbar. Windows pad by this on every free
    // side and mask their input back to the surface.
    readonly property int bloomPad: 24

    // ── THE OSD'S GAP FROM THE SCREEN EDGE ──────────────────── TRK-4133 ──
    // The volume/brightness card now pins to a screen edge instead of dead
    // centre. This is the gap from that edge to the CARD, not to the window:
    // the window is the card plus `bloomPad` on every free side, so the
    // margin below is measured on top of that padding and the card's own
    // glass lands `osdEdgeGap` in from the bezel.
    //
    // 20 rather than a token like s6 because this is a bezel offset, not
    // layout rhythm — it wants to read as "just off the edge", close enough
    // to feel anchored to the side of the screen rather than floating in the
    // left third of it.
    readonly property int osdEdgeGap: 20

    // ── reactive swirl (AUDIT-PLAN item 5's living light) ────────────
    // The liquid paint inside panels is Swirl.qml; its user-facing knobs
    // (enable / intensity / music pulse) are REAL settings in the control
    // center, bridged live through Prefs.qml — not theme tokens, so they
    // deliberately do not live here.

    // ── metrics ──────────────────────────────────────────────────────
    readonly property int barHeight:    52
    readonly property int barMargin:    10
    readonly property int iconSize:     26
    readonly property int gap:          10

    // ═════════════════════════════════════════════════════════════════
    //  THE DECK — added 2026-08-05, appended rather than woven in so the
    //  block above stays diffable while other agents are in this file.
    //
    //  The owner's report was that the chrome reads "too plain, too bla,
    //  like there's not a lot happening". Photographed at 2× against a
    //  wallpaper, the reason is specific and it is not the colour: the
    //  horizon zone had no TOP. The Shelf fades from transparent to black
    //  with nothing marking where it begins, the icons are 24 px at 0.70
    //  opacity, and the only chroma in 72 px of screen is a 3 px hairline at
    //  the very bottom. There is no surface — which is why it reads as an
    //  unfinished area of desktop rather than as a designed object.
    //
    //  The Deck is the answer, and it is still not a panel: no rectangle, no
    //  border, no corners. It is a top EDGE made of light (the Crown), a
    //  little more body under it, and enough room for the Row to have
    //  presence. HORIZON §2's "objects resting on a shelf" only works if you
    //  can tell there is a shelf.
    // ═════════════════════════════════════════════════════════════════

    // The Crown: the chrome's top edge. One hairline of the sweep plus a
    // short falloff under it. This is the single change that turns the zone
    // from a fade into a surface, and it costs two rectangles.
    // Built the same way the seam is — stacked hairlines of the sweep, each
    // wider and fainter than the last — so the zone is bracketed top and
    // bottom by the same construction. The first attempt put a DARK band
    // under the crown instead, on the theory that the edge needed body; over
    // a wallpaper that read as a hard grey step across the screen, which is
    // the one thing §2 says this chrome does not have. Elevation is light:
    // the lip glows, it does not darken.
    readonly property real crownRest:    0.30   // idle
    readonly property real crownLive:    0.62   // pointer in the zone

    // ── the Row · the Prism Dock ─────────────────────────────────────
    // Icons were 24 px and dimmed to 0.70 when idle, which is what "dots"
    // meant. A dock icon is the thing you aim at; it is allowed to be the
    // biggest thing in the chrome after the clock.
    readonly property int  dockIcon:      30
    // TRK-3557 — 54 -> 48. The SLOT tightens; `dockIcon` stays 30 on purpose.
    // Theme.qml § THE DECK records 24 px icons being called "dots" and "too
    // plain, too bla" (owner, 08-05), so shrinking the icon is a road already
    // walked and rejected. Closing the gap around it groups the dock without
    // making anything smaller.
    readonly property int  dockSlot:      64
    readonly property real dockIdle:      0.86
    // The Reflection: each icon's own light falling into the seam below it.
    // Kept well under half the icon's height — a full mirror reads as a
    // gimmick, a third of one reads as a lit floor.
    readonly property real reflectH:      0.46
    readonly property real reflectAlpha:  0.30
    // Magnification, the one piece of vocabulary borrowed outright from the
    // macOS dock, because it is the correct solution to "which one am I
    // about to hit" and nobody has beaten it in twenty five years. Restrained
    // on purpose: the reference bounces to 2×, which on a 30 px icon in a
    // 72 px zone would have nowhere to go.
    readonly property real magHover:      1.26
    readonly property real magNeighbour:  1.10
    readonly property int  dockLift:      5

    // ── motion · legacy names ────────────────────────────────────────
    // Kept so nothing breaks mid-refactor; they now point at the Horizon
    // scale. Use dur* in new code and retire these as files are converted.
    readonly property int animFast:    durQuick
    readonly property int animMed:     durBase
    readonly property int animSlow:    durRise

    // ══ NYXUS-THEME-GENERATED-BEGIN ══ scripts/build-theme.sh ══════════
    // GENERATED by scripts/build-theme.sh from theme/accent.json `_tokens`.
    // DO NOT HAND-EDIT between the markers — the next run overwrites it. Edit
    // `_tokens` (or the `_paint_layers` stops it derives from) and re-run.
    //
    // SCOPE OF THE BYTE-IDENTITY CLAIM. The generator owns the theme VALUES in
    // its own target list and NOTHING ELSE. It writes both trees for every
    // twinned target and asserts they match. It does not read, write or verify
    // the other ~328 hand-maintained files under
    // artifacts/api-server/nyxus-scripts/. A green build-theme.sh means the
    // GENERATOR'S OWN outputs agree — it does NOT mean the two trees agree, and
    // it does not lift the two-copy rule.
    //
    // NOT EMITTED, deliberately, so that no surface is silently skipped:
    // AGS/Astal SCSS (no such surface — the bar is Quickshell) · a Kvantum theme
    // (packaged, but a 9-patch SVG cannot be authored blind — OWED) ·
    // shell/shaders/*.frag (they take uniforms from Theme.qml).
    // Names are `token*` on purpose: the hand-written accent
    // properties above (accentSolid, glassBorder, …) still carry
    // HORIZON reasoning and their retrofit onto these tokens is
    // task 11, not task 0.

    // accent roles — glacier[i], rev 3 §1.2
    readonly property color keepTokenAccentInteractive:  rose ? keepAccentIce : lookLayer[0]   // 12-09: focus = cobalt, not cyan #33EEFF
    readonly property color tokenAccentDeep:         lookLayer[3]
    readonly property color tokenAccentHairline:     rose ? keepUiSeam : lookLayer[4]   // 12-10 the owner: Start edge turned teal on open (pearl mixed with glacier blue) -> graphite
    readonly property color keepTokenAccentPrimary:      lookLayer[5]
    readonly property color keepTokenAccentPeak:         lookLayer[6]
    readonly property color tokenAccentPinned:       plum

    // ambient clamp — COMPLETION_SPEC §3, owner Ruling 2. NOT void.
    // peak_luminance_max is enforced NOWHERE today: swirl_view.frag
    // clamps saturation and alpha but not luminance. Carrying the
    // number is not enforcing it.
    readonly property color tokenAmbientScrim:       Qt.rgba(0.0196, 0.0235, 0.0392, 0.55)   // rgba(5, 6, 10, 0.55)
    readonly property real  tokenPeakLuminanceMax:   0.45
    readonly property real  tokenSaturationMax:      0.7
    readonly property real  tokenFocusDeferOpacity:  0.4

    // the follow hook — PRESENT, NOT WIRED. Reading it changes
    // nothing today; it exists so enabling follow later is a switch
    // and not a rewrite. Owner 2026-08-19: the interface derives from
    // glacier and is LOCKED; selecting a layer repaints the PAINT only.
    readonly property bool  tokenFollowEnabled:      false
    readonly property string tokenFollowSource:      "static"
    readonly property string tokenFollowLayer:       "glacier"
    readonly property int   tokenFollowDebounceMs:   400
    // ══ NYXUS-THEME-GENERATED-END ══

    // ── helpers ──────────────────────────────────────────────────────
    // `sweep(item)` and `rampOf(stops, item)` return a Gradient suitable for
    // a Rectangle's `gradient` property. Use these instead of a flat `color`
    // anywhere the shape is bigger than a few pixels.
    function gradientStops(stops) {
        var out = [];
        for (var i = 0; i < stops.length; ++i)
            out.push({ position: i / (stops.length - 1), color: stops[i] });
        return out;
    }

    // Fade a ramp toward transparent — for glows and corner-bleed.
    function soften(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }

    // Blend two colours, `t` 0 → a, 1 → b. Alpha travels with them, so this
    // is safe on softened values. Added for `Pool.coreTone`, where a pool's
    // broad wash and its hot core can be two different hues and the bands
    // between them have to be the mixture rather than a hard step. With the
    // two arguments equal it is the identity, which is what keeps every
    // existing Pool caller byte-for-byte what it was.
    function mix(a, b, t) {
        var u = Math.max(0, Math.min(1, t));
        return Qt.rgba(a.r + (b.r - a.r) * u,
                       a.g + (b.g - a.g) * u,
                       a.b + (b.b - a.b) * u,
                       a.a + (b.a - a.a) * u);
    }

    // HORIZON's coordinate system: hue is a function of HORIZONTAL POSITION.
    // The paint shader already works this way (swirl_paint.frag: hue = x/aspect
    // + jitter), so anything drawn in the chrome that wants to agree with the
    // light under it asks here. Left of screen is teal, right is plum, at every
    // scale, on every surface — which is why you can tell where something
    // happened from its colour.
    function sweepAt(f) {
        var stops = lookSweep;
        var n = stops.length - 1;
        var x = Math.max(0, Math.min(1, f)) * n;
        var i = Math.floor(x);
        if (i >= n) return stops[n];
        var t = x - i;
        var a = (stops[i].r !== undefined) ? stops[i] : Qt.color(stops[i]);
        var b = (stops[i + 1].r !== undefined) ? stops[i + 1] : Qt.color(stops[i + 1]);
        return Qt.rgba(a.r + (b.r - a.r) * t,
                       a.g + (b.g - a.g) * t,
                       a.b + (b.b - a.b) * t, 1.0);
    }

    // ══ TRK-4215 · THE EMBER LANE WALK, for runs that are too short ══════
    // Owner, 2026-09-16, looking at his dock: *"do you think the icons need
    // something i feel like there to much of the same colros ands i feel like
    // we should add that redish orange in the theme as well"*.
    //
    // He is describing the reading TRK-4147 named and deliberately did NOT
    // repair — "twenty identical orange squares" — and which it correctly
    // said had "a different cause". This is that cause, and it is not the
    // gems: `CrystalGem` honours its tint (TRK-4148 landed on both sides,
    // QML and `hardened_magma.frag:277`), and the bar has always handed each
    // pin a real per-app colour. The colour it hands over is the problem.
    //
    // `sweepAt` is right and stays. "Hue is a function of horizontal
    // position" is a standing rule of this build and nothing here overturns
    // it. But the sweep is normalised to the WHOLE SCREEN, and the dock is
    // not the whole screen — it is the left fifth of it. MEASURED on his bar
    // at 1920 wide, pin centres x=224/289/355/421/487:
    //
    //   #d4572f  hue 14.6  V .83      the five pins span
    //   #c74d28  hue 14.1  V .78      >>> 2.07 DEGREES OF HUE <<<
    //   #ba4421  hue 13.6  V .73      and separate only by
    //   #ae3a1a  hue 13.1  V .68      getting darker.
    //   #a13113  hue 12.5  V .63
    //
    // Five icons, one colour, five brightnesses. Under ICE the same code
    // reads across 132.6 of hue because ICE's sweep spends cyan → blue →
    // indigo → violet → magenta; MAGMA's spends orange → black, so a short
    // run of it is a LIGHTNESS ramp with no hue in it at all. That is the
    // TRK-4147 collapse again, in the one place that ticket left alone.
    //
    // Rewriting `lookSweep` is the wrong fix: it is read by Bar, Pool, Rail,
    // Lock, Pane, SetSlider, SetChoice, MonthCalendar and Widgets, and the
    // fade to #050203 is load-bearing — it is why the right end of the bar is
    // dark. So the sweep keeps its job and a SHORT RUN gets its own walk.
    //
    // The lanes are not invented. TRK-4147 separated MAGMA's accents by hue
    // on purpose — "a volcano runs crimson through rust, copper, orange,
    // amber and gold" — and these are three of those existing tokens, in
    // hue order, nothing new:
    //
    //   azure  #d0331f  hue  6.8   <- the reddish orange he is asking for
    //   teal   #ff4500  hue 16.2      (already in the build, never reached
    //   gold   #e8a021  hue 38.3       by anything the dock could sample)
    //
    // Walking five pins along that gives 6.8 / 12.5 / 16.2 / 25.9 / 38.3 —
    // 31.5 of hue where there were 2.07, every stop at V .82-1.00 so they
    // separate by COLOUR and not by fading out, every stop inside the magma
    // gate (<=45), and not one of them anywhere near purple.
    //
    // ⚠ MAGMA ONLY, and the call site enforces it. ICE never lost this — its
    // sweep already carries the hue — and TRK-4147's "ICE is untouched" holds
    // here too. Anything with a long run across the screen should still call
    // `sweepAt`; this is for a cluster that samples a slice too narrow to
    // carry a hue difference.
    readonly property var emberLanes: [azure, teal, gold]
    function emberLaneAt(f) {
        var stops = emberLanes;
        var n = stops.length - 1;
        var x = Math.max(0, Math.min(1, f)) * n;
        var i = Math.floor(x);
        if (i >= n) return stops[n];
        var t = x - i;
        var a = (stops[i].r !== undefined) ? stops[i] : Qt.color(stops[i]);
        var b = (stops[i + 1].r !== undefined) ? stops[i + 1] : Qt.color(stops[i + 1]);
        return Qt.rgba(a.r + (b.r - a.r) * t,
                       a.g + (b.g - a.g) * t,
                       a.b + (b.b - a.b) * t, 1.0);
    }

    // CONTENT colours, never themed: a QR code only scans as dark modules on a light ground,
    // in either look (Q-034, Settings > Network > Hotspot).
    readonly property color qrInk: "#0B0A10"
    readonly property color qrPaper: "#FFFFFF"
}
