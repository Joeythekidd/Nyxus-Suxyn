#version 440
// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Portions Copyright (c) 2014 David Hoskins (hash functions), MIT licence: see LICENSE
// Nyxus Suxyn — swirl sim, DISPLAY pass.
//
// Verbatim port of design/swirl-live.html FRAG.display: gamma bite on the
// body, three restrained bloom taps, a slowly moving light reflected off the
// paint-height field for the wet-oil sheen, hot cores drifting toward white,
// filmic shoulder, saturation lift, corner-bleed into the void.
//
// Two things here are NOT in the reference, because the reference draws onto an
// opaque canvas and this draws into a compositor:
//   · a rounded-rect SDF mask, so the paint respects the panel radius
//   · premultiplied output with rgb allowed to exceed alpha, which composites
//     as ADDED light so the paint glows over the glass instead of covering it
// `base.w` = 1 switches both off and outputs `uBase + c` exactly as the
// reference does — that is the mode the side-by-side comparison is judged in.
//
// ── WIP-880 · the BLACK SHADOW treatment (owner pick, 2026-08-18) ────────
// `shadow.x` = 0 is the shipped paint above, byte for byte: every line below
// runs exactly as it did, and the branch that reads `shadow` is dead code the
// compiler removes. THAT IS THE DEFAULT AND IT DOES NOT MOVE. Nothing here
// repaints anybody who does not ask for it.
//
// With `shadow.x` > 0 the pass stops being a light and becomes an OCCLUDER.
// The owner picked "Black shadow" off the 13-treatment variety pass
// (docs/BRIEF_AGENT_PB_2026-08-17.md, artifact specimen A): the swirl is pure
// black — no dye colour, no specular, no bloom lift reaching the eye — and a
// faint even glow sits in the bar which the paint BLOCKS. You see the swirl
// entirely by what it hides. `shadow.x` is that glow in 8-BIT LEVELS, the
// study's own parameter and unit, so 18 here is the artifact's `glow 18`.
// `shadow.y` is its `occ`, the fraction of the glow the thickest paint eats.
// 8-bit levels are the right unit and not a convenience: every value in play
// is under 10/255, which is inside sRGB's LINEAR segment, so a level here is
// proportional to the light it adds and the study's arithmetic carries over.
//
// ⚠ ONE SUBSTITUTION, NAMED. The study's thickness is
// `T = clamp(h / (2.2 × h_median), 0, 1.5)`, h being the dye's rec601
// luminance — and that is reproduced here term for term, the same `h`, the
// same 2.2 (`shadow.z`), the same 1.5 ceiling. The one thing that could not
// come across is `h_median`: it is a per-geometry statistic (0.0079 at the
// bar, 0.0745 at 16:9 — a 9.4× spread), a shader cannot compute a median,
// and a constant baked for the bar would misrender every other Swirl host by
// that factor. So the field's own MEAN stands in for its median, and it is
// free: `dyeBuf` is already `mipmap: true`, so the last mip level is the
// whole field averaged into one texel and `textureLod(dye, uv, 20.0)` reads
// it. The dye field is right-skewed, so its mean exceeds its median and this
// therefore UNDER-occludes slightly against the study. Said, not hidden.
//
// What that substitution buys, and it is the reason to prefer it over any
// baked constant: T re-derives itself per surface, per dye tier and per
// `intensity` setting, so one settings key can mean the same MATERIAL on a
// 22.9:1 bar and a 16:9 flyout instead of the same arithmetic.
//
// ── NYX_OPEN_TOP · a second build of this same file ──────────────────────
// Everything between `#ifdef NYX_OPEN_TOP` and its `#endif` is compiled ONLY
// into the `.open.frag.qsb` variant (shaders/build.sh passes the macro). The
// plain `.frag.qsb` is built from this file with the macro unset, so the
// preprocessor hands the compiler the same tokens it always did and every
// surface that has not asked for an open top loads the same shader it loaded
// before this change existed. That is deliberately stronger than "a uniform
// defaulting to zero": a runtime branch that is never taken still changes
// how a driver contracts the arithmetic around it, by one bit, and a fluid
// solver turns one bit into a different field within a few seconds
// (measured, 2026-11-27: bit-identical for 1 step, 1 half-float ulp apart on
// step 2, unrelated by step 30).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    float cornerRadius;  // px
    vec4 size;           // x,y item px · z,w DYE texel
    vec4 look;           // x exposure · y bloom · z saturation · w sheen
    vec4 audio;          // bass, mid, high, beat pulse
    vec4 base;           // rgb = swirl-live.html BASE · w = opaque mode
    vec4 shadow;         // x glow 8-bit (0 = OFF, shipped paint) · y occ
                         // z normaliser (study's 2.2) · w reserved, 0
    vec4 dissolve;       // x reach as a FRACTION of item height (0 = OFF,
                         // the shipped hard edge) · y,z,w reserved, 0
    // ── TRK-3476 · THE SECOND CONTOUR ────────────────────────────────────
    // x strength in 8-bit levels (0 = OFF, and every surface that does not
    // ask for it compiles and renders exactly as before) · y the thickness
    // T this contour rides · z its half-width in T · w THE HALO FLOOR
    // (TRK-3478; 0 = keep TRK-3475's 0.88, so every existing surface is
    // unchanged). See the halo line at the end of the shadow branch.
    vec4 filament;
    // ── TRK-3481 · LIQUID GLASS ──────────────────────────────────────────
    // x strength — thickness to absorption (0 = OFF, and every surface that
    // does not ask for it takes the branches below exactly as before)
    // y pooling — how much of the material's own colour thick glass carries
    // z caustic — the light caught at the fold
    // w reserved, 0
    vec4 liquid;
    // The glass's own pool colour, handed in from Theme so this shader
    // invents no hue. rgb used, w spare.
    vec4 liquidPool;
    // ── TRK-3497 · COLOUR, BUT ONLY THE CONTOURS, AND ONLY ON MUSIC ──────
    // rgb = the tint · w = how much of it to apply (0 = the shipped
    // monochrome swirl, so silence and every other surface are unchanged).
    vec4 contourTint;
    // ── TRK-3488 · REFRACTION THROUGH THE STARFIELD ──────────────────────
    // x amount — displacement in UV along the sheet's surface slope (0 = OFF)
    // y dispersion — how far R and B are pulled apart. Real glass separates
    //   wavelengths; this is that, not a colour effect.
    // z vScale — this band's height over the refracted surface's, so the two
    //   UV spaces line up (the bar hangs 168 px over an 84 px seam = 2.0)
    // w reserved, 0
    vec4 refractCfg;
#ifdef NYX_OPEN_TOP
    // ── THE OPEN TOP · owner 2026-11-27 ──────────────────────────────────
    // x domain height / tank height (1 = no headroom) · y that minus 1
    // z tank height, px · w RELEASE, 0..1 (0 = the shipped top edge: the
    // altitude terms are neutral and the top vignette is kept)
    vec4 tank;
    // x LIVING FOG amount (0 = OFF: the shipped paint/shadow/liquid paths)
    // y density -> optical depth · z how much density has evaporated by the
    // top of the reach (dye units) · w the reach, px above the rim
    vec4 fogA;
    // x how far the field is softened by the top of the reach (mip levels)
    // y key light gain · z ambient gain · w self-shadow strength
    vec4 fogB;
    // x detail erosion (dye units) · y detail scale, px · z how long the
    // detail rides the flow before it is renewed, s · w far-layer amount
    vec4 fogC;
    // x relief: how strongly the forms are modelled by the key (0 = flat)
    // y edge glow: thin fog, backlit · z the thin veil around the wisps
    // w how much dark dye counts as fog (0 = by luminance, 1 = by its
    //   strongest channel) — see `dens()`
    vec4 fogD;
    vec4 fogKey;         // rgb key light · w how much of the dye's own
                         // LIGHTNESS the fog keeps (0 = all fog is white
                         // fog, 1 = dark dye makes dark smoke)
    vec4 fogAmb;         // rgb ambient light · w how much of the dye's own
                         // hue the fog keeps (0 = white fog, 1 = dyed)
    // rgb the seam's under-glow · w the height, px above the screen's bottom
    // edge, over which it halves
    vec4 fogGlow;
    // xyz the direction TO the key light: x,y in the plane of the screen (y
    // is down), z toward the eye · w the shape of the evaporation ramp (see
    // main(); 0 = straight)
    vec4 fogLight;
    // ── LIGHTNING · owner 2026-11-28 ─────────────────────────────────────
    // "when the music plays we could do like how lighting looking behind
    // clouds at night but to the beat of the music."
    // Two flashes at a time, each BEHIND the fog: x across the item (0..1),
    // y in tank heights from the rim, z how bright right now (0 = none),
    // w its reach in px. `boltCol` is their colour. Swirl.qml owns their
    // timing; this pass only lights the fog with them.
    vec4 bolt0;
    vec4 bolt1;
    // x FOLDS: how many light/dark bands per doubling of fog (0 = none)
    // y how strongly they are drawn · z BILLOWS: relief at the scale of
    // the big forms (0 = none) · w spare
    vec4 fogE;
    vec4 boltCol;        // rgb the FIRST flash · w BODY: how strongly thicker
                         // and thinner fog read as lighter and darker (0 = off)
    vec4 boltCol1;       // rgb the SECOND flash (each strike has its own
                         // colour) · w spare
    // ── THINGS INSIDE THE FOG · owner 2026-11-28 ─────────────────────────
    // "can that actual song notes lyrics itself come through the actual
    // swirls not layed ontop of it? … as if say i was walking through it
    // myself." x how much of `inlay` is drawn (0 = none) · y the depth of a
    // thing that says it is at the surface (how much of each passing wisp
    // is in front of it even then) · z how much its own light spills into
    // the fog round it · w how far fog and depth SOFTEN it (mip levels)
    vec4 inlayCfg;
    // `inlay` is not a picture, it is three facts per thing, and the host
    // states them in the thing's COLOUR (premultiplied, like any layer):
    //     r   how deep it is: 0 at the surface … 1 lost in the body
    //     g,b which light it is: the share of inlayC1 and of inlayC2 in it
    //         (none of either = inlayC0)
    //     a   how much of it there is (coverage × presence)
    // Depth per THING, because the brief is a line arriving while the last
    // one leaves and a note at every stage of its rise, all at once (owner
    // direction 2026-11-28 §1, §2) — one depth for the layer cannot do that.
    vec4 inlayC0;        // rgb · w how much the fog darkens round a thing
    vec4 inlayC1;        // rgb · w EVERYTHING at least this deep (0…1): how
                         // the whole view comes out of the fog and goes back
    vec4 inlayC2;        // rgb · w spare
    // ── HEAPED CLOUD · owner 2026-11-28, against his cloud references ────
    // "it reads as a flat smeared pink band. I want puffy, billowing cloud
    // masses with visible depth: dark plum in the folds, lighter tops,
    // rounded cloud shapes, layered front to back … Main body should be deep
    // plum/aubergine and navy; the rose-pink glow should come from INSIDE
    // the lower fog only." x how much (0 = the fluid drawn as it is, 1 =
    // heaped cloud) · y the size of the nearB layer's puff tile, px · z how
    // far the puffs bulge out of the bank's edge · w the rose mist at the foot
    vec4 fogQ;
    vec4 fogQ2;          // rgb the cloud's own body colour · w how far the back layers sink into haze
    // ── THE LYRIC'S RIBBON · owner's master reference, 2026-11-28 ─────────
    // "each line flows out as a glowing ribbon of smoke streaming across the
    // bar (teal shifting to red along its length), with the lyric text woven
    // into the strands and readable while sung, then the ribbon drifts on
    // and dissolves into smoke." x, y: the stage of the line in each of the
    // two layers (as a thing's stage; < 0 = no line there) · z: the line's
    // centre, 0…1 of ONE layer's height · w: how strong (0 = no ribbons)
    vec4 ribbon;
    vec4 ribbonC0;       // rgb the ribbon's colour where it starts · w its half-height, px
    vec4 ribbonC1;       // rgb its colour where it ends · w spare
    vec4 fogQ3;          // rgb a SECOND body colour, for the cool cloud that mixes with
                         // the first while music plays (owner: "fiery red/orange clouds
                         // mixed with teal/blue-green clouds") · w how much of it (0 = none)
    vec4 inlayBox;       // x, y: where a lyric line runs from and to (0…1 of
                         // this item's width) — its letters go one after
                         // another along it · z the tank's lift, as a share of its height · w spare
    // ── SHEETS OF FOG PASSING IN FRONT · owner direction 2026-11-28 ──────
    // "Fog: 2–3 parallax layers drifting past at different speeds so it
    // feels like moving through it." x how much of them there is (0 = none)
    // · y, z how fast the two sheets slide (item widths per second) · w how
    // CALM the fog goes where `calm` says a control stands (0 = not at all)
    vec4 fogP;
    vec4 simTx;          // xy one texel of the VELOCITY buffer · z density
                         // contrast, see `dens()` · w grain: how much of the
                         // fine relief is modelled (0 = billows only)
    // ── GLOW SHAPE · owner 2026-11-28 ───────────────────────────────────
    // "it looks flat, and like something semi-transparent is laid over the
    // fog." It was: the glow was painted by HEIGHT ALONE — a smooth vertical
    // wash across the whole bar that took no notice of where the fog was, so
    // nothing in the bar was ever dark (his pictures reach true black between
    // the masses; every build of ours floored around 8% grey). Now the glow is
    // gated by how much DENSER this place is than its surroundings, so a mass
    // lights from inside and the gaps between masses go black.
    //   x  how much of that shaping (0 = exactly the old wash, 1 = full)
    //   y  px along the very foot that stay solid and lit whatever the
    //      density says — the strip the icons sit on ("solid at the very
    //      bottom where the icons sit, real dark gaps above it")
    //   z  gamma on the gate: >1 opens the darks further
    //   w  SOFT TOP (owner 2026-11-28: "the lacy crust", "sea foam"). The fog
    //      used to END: its density was cut where it crossed a level, and the
    //      fine relief then lit every filament of that cut, which is foam, not
    //      fog. This tapers the alpha over height instead of cutting it, and
    //      damps the fine relief as the fog thins, so the last of the bank is
    //      soft glowing breath that fades into the desktop. 0 = as before.
    vec4 fogR;
    // ── RAINBOW SMOKE · owner 2026-11-28, refs 51-57 ────────────────────
    // Luminous smoke on black whose HUE sweeps along the bar: magenta and red
    // at one end, through orange and yellow, to green, cyan and blue at the
    // other. It replaces the hue only — the luminance, the billows, the
    // filaments and the lighting are the fluid's, untouched — so the smoke
    // keeps its form and simply burns a different colour along its length.
    //   x  how much of it (0 = off; the music mix drives this)
    //   y  how many turns of the wheel across the bar
    //   z  where the wheel starts, and it drifts with time
    //   w  how much the hue also leans with height
    vec4 fogBow;
#endif
    // T-0185: a colour of its own for the SECOND contour (`filament`), so one
    // field can carry two colours in separate threads: rgb the colour, w how
    // much of it. 0 (every host that does not set it) = that contour takes
    // `contourTint` with the first, exactly as before. Last in the block, so
    // no other member moves.
    vec4 contourTint2;
};
layout(binding = 1) uniform sampler2D dye;
// What the sheet bends: the REAL sky. `SkyBehind` renders HeadlinerSky
// screen-aligned inside this window so a shader can sample it — a shader
// cannot read another compositor surface, which is why transparency alone can
// never give refraction. Always bound; Swirl.qml falls back to the dye buffer.
layout(binding = 2) uniform sampler2D bg;
#ifdef NYX_OPEN_TOP
// The solved velocity, so fine detail can be carried by the same flow that
// carries the paint. Always bound; only the fog branch reads it.
layout(binding = 3) uniform sampler2D vel;
// Whatever the host wants standing in the fog — words, notes — drawn by it
// into one texture the size of this item, premultiplied. Always bound.
layout(binding = 4) uniform sampler2D inlay;
// Where the bar's controls stand (red, 0…1), the size of this item. Owner
// direction 2026-11-28: every control "on its OWN small … glass island …
// with the fog softened behind each one". Always bound.
layout(binding = 5) uniform sampler2D calm;
// The shape heaped cloud is built from (textures/cloud-puff.png, tools/
// mk-puff.py): r a puff's height, g smoke wisps. Opaque. Tiled.
layout(binding = 6) uniform sampler2D puff;
#endif

// ── T-0099 · THE GLOW AND THE RELIEF HOLD THEIR SIZE ON ANY PANEL (PRP-0192) ──
// Since T-0088 the dye grid follows the panel: on a 4K one the bar holds 3840 x
// 590 texels where it was tuned with 2304 x 354. This shader measured its glow
// and its relief in DYE TEXELS (the bloom's mip levels, the fog's slope
// offsets and its soft levels), and a texel is smaller there: the halo and the
// fog's lumps came out at 0.6 of the size they were tuned at.
//
// So every fixed mip level of the dye below is lifted by `gLod`, and every
// offset that was a count of texels is multiplied by `gGrow`:
//   gGrow  real dye texels per TUNED texel, along the item's long side. The
//          tuned grid is Swirl.qml's `_fit` at the numbers the paint was tuned
//          on (224 on the short side, the long side following the shape, 2304
//          at most), worked out here from the item's own shape. That is a
//          measure in UV: it does not know the panel, so the glow covers the
//          same part of the item on a 1920 panel, on a 4K one at scale 2 and
//          on a 3840-wide layout.
//   gLod   log2 of it: one mip level is one doubling of the texel.
// The pigment itself is NOT touched: `raw`, `dyeCrisp` and `crisp` keep the real
// texel, so a ribbon is as sharp as the finer grid holds it. Only what was a
// blur or a slope of the dye keeps its tuned reach.
//
// NOTHING MOVES ON THE TUNED GRID. There the ratio is 1 (to the rounding of
// `_fit`, under a quarter of a percent; anything up to 1% is taken as 1), so
// `gGrow` is exactly 1.0 and `gLod` exactly 0.0: every level below is the
// number it was plus zero, every offset the number it was times one. A lower
// tier (a coarser grid than the tuned one) is under 1 and is held at 1 too:
// its taps are the taps it had. The reference-exact mode (`base.w` > 0.5) is
// never touched. And nothing here can fail: a side of nothing, or a number
// that is not one, answers 1.
//
// No uniform and no sampler is added (the block and the bindings above are
// what Swirl.qml binds by name): `size` and, in the open build, `tank` already
// carry everything this reads.
float gGrow = 1.0;
float gLod = 0.0;
float dyeGrow() {
#ifdef NYX_OPEN_TOP
    float tankPx = tank.z;                   // the tank's height, px (the item less its headroom)
    float rowsUp = max(tank.x, 1.0);         // the item's rows over the tank's (Swirl.qml `_k`)
#else
    float tankPx = size.y;
    float rowsUp = 1.0;
#endif
    if (!(size.x > 0.0) || !(tankPx > 0.0) || !(size.z > 0.0) || !(size.w > 0.0)) return 1.0;
    float a = size.x / tankPx;
    float tuned = min(224.0 * max(a, 1.0 / a), 2304.0);
    float real = a >= 1.0 ? 1.0 / size.z : 1.0 / (size.w * rowsUp);
    float g = real / tuned;
    return g > 1.01 ? min(g, 4.0) : 1.0;
}

float lum(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

#ifdef NYX_OPEN_TOP
// How much FOG the paint here makes.
//
// ⚠ NOT "how much dye". The first cut measured dye by its channel max, the
// way the alpha at the foot of this file does, and the bar went flat: one
// even bright bank from end to end, twice as bright as the paint it
// replaced (mean bed 79 against 45, same field, same frame). The ramp is a
// LIGHTNESS LADDER — bright / dark / dark / dark / mid / bright / bright —
// and swirl_splat.frag's law is that the swirls come from that alternation.
// A channel max reads a dark stop at a third of a bright one, so the dark
// two thirds of the strip became fog as well and there was nothing left for
// the bright forms to be seen against.
//
// So fog density follows LUMINANCE: dark dye is thin, dim, tinted haze, and
// pale dye is the cloud. `fogD.w` leans it back toward the channel max for a
// ramp whose dark stops should still carry body (0 = luminance alone), and
// `simTx.z` is a contrast on the result (1 = linear): above 1 the dark
// stretches clear further, which is what keeps the fog to the places the
// paint is bright today instead of veiling the whole plate.
float dens(vec3 c) {
    float d = mix(lum(c), max(c.r, max(c.g, c.b)), fogD.w);
    return simTx.z == 1.0 ? d : pow(d, simTx.z);
}

// ── value noise for the fog's sub-grid detail ────────────────────────────
float fh21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float fnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(fh21(i), fh21(i + vec2(1.0, 0.0)), f.x),
               mix(fh21(i + vec2(0.0, 1.0)), fh21(i + vec2(1.0, 1.0)), f.x), f.y);
}
// Three octaves. The middle one is folded (a "billow"), which is what gives
// cloud edges their cauliflower instead of plain lumps.
float ffbm(vec2 p) {
    float a = fnoise(p);
    float b = 1.0 - abs(2.0 * fnoise(p * 2.17 + 11.3) - 1.0);
    float c = fnoise(p * 4.61 + 37.1);
    return 0.50 * a + 0.32 * b + 0.18 * c;
}
// One step of the march toward the light: density `s` px along `dir`, read
// from a mip wide enough to be a cone rather than a ray.
float shadeTap(vec2 uv, vec2 dirUv, float s, float lod, float seg) {
    return seg * dens(textureLod(dye, uv + dirUv * s, lod + gLod).rgb);
}

// ── LIVING FOG · owner 2026-11-27 ────────────────────────────────────────
// "make the swirls even more real and alive … more in depth, more detail …
// as if it were real clouds or fog swirling right in front of you."
//
// The shipped paint path is a PAINT renderer: it treats the dye as pigment
// on a surface — gamma, bloom, a wet specular, a filmic shoulder, and an
// alpha that saturates at 0.88 almost as soon as there is any paint at all.
// That last term is why the bar reads as flat pale sheets with torn edges:
// everything thicker than a trace is the same opacity and the same
// brightness, so the paint has an outline and no inside.
//
// This treats the same field as what it is being asked to look like — a
// PARTICIPATING MEDIUM — and does what a volume renderer does, in the plane:
//
//   · OPACITY IS BEER–LAMBERT. alpha = 1 − exp(−tau). Thin fog is
//     see-through with a long soft toe, thick fog closes, and nothing
//     saturates early. Whatever is behind a wisp is attenuated by the wisp,
//     which is what puts it IN FRONT of the picture.
//   · THE FORMS ARE MODELLED. The density is read as relief and lit across
//     by a key light, at the scale of the billows and not of the texels, so
//     each form has a lit side and a turned-away side. That gradient across
//     a form is the whole difference between a cloud and a patch.
//   · IT SHADOWS ITSELF. Each fragment marches toward the key through the
//     density — five taps, each farther and from a wider mip, i.e. a cone —
//     and what it meets darkens it. Fog behind fog is in shade.
//   · MULTIPLE SCATTERING, the two-octave approximation production cloud
//     renderers use (Wrenninge 2013; Hillaire 2016): light that pure
//     extinction says is gone has in fact bounced deeper, so a second,
//     flatter exponential carries 30% of it. Without it thick fog goes to
//     black inside; with it, it glows.
//   · THIN EDGES LIGHT UP. Fog with light behind it is brighter per unit
//     of fog where it is thin — it scatters forward, at the eye (the
//     "silver lining").
//   · AMBIENT, OCCLUDED, AND THE SEAM. A room light cut by the local mass
//     around the fragment, so cores sit darker than edges even where the
//     key does not reach; and the seam's own glow from the screen edge,
//     because this build's law is that the paint is "brightest AT the edge
//     and only fades upward" (Theme § paintH).
//   · DETAIL THE GRID CANNOT HOLD, CARRIED BY THE FLOW. Cloud edges are
//     made by eroding the shape with finer noise (Schneider 2015). Noise
//     laid on a moving fluid is a shower door unless it MOVES WITH the
//     fluid, so it is offset along the solved velocity and renewed in two
//     overlapping phases (the flow-map method, Vlachos 2010): the wisps
//     travel with the paint they are part of.
//   · DEPTH. Inside the bar a second, softer, dimmer layer is drawn BEHIND
//     the first. It is the half of the tank that hangs below the screen —
//     real fluid from the same solve that nothing has ever shown — turned
//     about the screen edge so its forms never line up with the ones in
//     front of it. It costs no simulation at all.
//
// Returns premultiplied colour with rgb never above alpha: over the
// wallpaper this is fog, not added light, so it survives a compositor that
// drops additive pixels on a transparent surface (TRK-3085).
// What colour this fog is. Two separate questions, deliberately:
//   its HUE   — `fogAmb.w`: how much of the dye's chroma survives
//   its SHADE — `fogKey.w`: how much of the dye's own lightness survives
// The second is the ladder again (see `dens()`): a dark stop has to make
// dark smoke, or every part of the strip is the same pale grey and the forms
// have nothing to turn against. Kept apart from the hue so that dark does
// not have to mean saturated — a third of the way to the dye's chroma and
// most of the way to its shade is smoke, where the same number on both is
// blue paint.
//
// ⚠ THE HUE IS FLOORED, AND IT HAS TO BE. Dividing a colour by its own
// strength is exact only while there is strength to divide by. Dye decays
// by a factor every step, the buffer is 16-bit float, and below ~6e-5 its
// channels are a handful of denormal steps each — so they reach zero at
// different moments and the last one standing is, arithmetically, a pure
// primary. On a warm ramp that is red: the first cut put a dull red wash
// and pink fringes on every stretch of bare plate (measured (34,13,21) on
// a (21,11,19) plate; the dye buffer itself held no negative, no NaN and
// nothing red). The paint path never sees it because it multiplies colour
// by amount. Adding the same small constant top and bottom leaves real
// paint's hue alone and lets vanishing paint fade to no hue at all.
vec3 fogAlbedo(vec3 dyeRgb) {
    vec3 hue = (dyeRgb + 2e-3) / (max(dyeRgb.r, max(dyeRgb.g, dyeRgb.b)) + 2e-3);
    float hl = max(lum(hue), 1e-3);
    // Up to 1 the shade is a mix toward the dye's own; past 1 it is a power,
    // which is how a bar that is ALL fog gets its pale strokes clear of its
    // dark body (the two meet at 1, so nothing set below it moves).
    return mix(vec3(1.0), hue / hl, fogAmb.w) * (fogKey.w <= 1.0 ? mix(1.0, hl, fogKey.w) : pow(hl, fogKey.w));
}
// A flash behind the fog, as much of it as reaches this fragment.
float boltAt(vec4 b, vec2 P) {
    if (b.z <= 0.0) return 0.0;
    vec2 c = vec2(b.x * size.x, (b.y + tank.y) / tank.x * size.y);
    vec2 d = (P - c) / max(b.w, 1.0);
    return b.z / (1.0 + dot(d, d));
}
vec3 fogTone(vec3 S) {
    S = 1.0 - exp(-S * look.x);
    return clamp(mix(vec3(lum(S)), S, look.z), 0.0, 1.0);
}
// A soft read of the things in the fog. One mip tap is a box, and a blurred
// word made of boxes is jagged along every diagonal; five taps of the same
// mip, spread by how soft it is, is round. At lod 0 the five are one.
vec4 inlayTap(vec2 uv, float lod) {
    vec2 o = (exp2(lod) - 1.0) * 0.85 / vec2(size.x, 2.0 * size.y);     // (the texture is two layers high)
    return 0.28 * textureLod(inlay, uv, lod)
         + 0.18 * (textureLod(inlay, uv + vec2( o.x,  o.y), lod) + textureLod(inlay, uv + vec2(-o.x,  o.y), lod)
                 + textureLod(inlay, uv + vec2( o.x, -o.y), lod) + textureLod(inlay, uv + vec2(-o.x, -o.y), lod));
}
vec3 inlayPal(vec2 p) {
    return inlayC0.rgb * max(1.0 - p.x - p.y, 0.0) + inlayC1.rgb * p.x + inlayC2.rgb * p.y;
}
// ── THINGS MADE OF SMOKE · owner brief with five references, 2026-11-28 ──
//   ARRIVE  "the line starts deep inside the fog, blurred and partly hidden
//           behind front fog"
//   FORM    "smoke wisps gather and condense into the letter shapes; the
//           text builds itself out of the fog"
//   HOLD    "the text glows (tinted to the fog palette …), with smoke
//           wrapping around and through the letters and the glow bleeding
//           into the surrounding fog. Fully readable."
//   LEAVE   "letters disintegrate into smoke trails that stream away
//           sideways, letter by letter, dissolving into the fog. Never
//           darker, never dark holes."
//   "Build it as a shader-driven effect in the fog layer (noise-based
//    condense/disperse on the text mask, plus smoke advection)."
//
// `inlay` is two layers high (so a line can leave in one while the next
// arrives in the other, through each other, without their facts mixing).
// A thing's colour is still data: r = its STAGE (0 not yet there … 0.5
// formed and held … 1 gone), g/b = which light it is, a = how much of it.
//
// One mechanism does FORM and LEAVE: the mask is read not where the
// fragment is but where its smoke CAME FROM. Forming, the smoke converges
// from all round (two scales of slow noise, and a little from below, the way
// the bank rises) and the distance shrinks to nothing; leaving, it has been
// carried sideways with the fog's own motion at that place and the distance
// grows. Along that path the mask is read three times (a trail), softer the
// further it has gone, and a finer noise eats it away as it goes — which is
// what turns an edge into wisps instead of a blur. A lyric's stage is
// staggered along its line, so its letters go one after another.
//
// Smoke that was a letter is FOG-COLOURED AND LIT: it takes the fog's own
// lit colour, brightened, with a little of the letter's tint. Nothing in
// here subtracts light from anything.
void smokeLayer(float vOff, vec2 uv, vec2 P, vec3 S, float tau, float m5, float hF, inout vec4 th, inout vec3 glow) {
    S = vec3(dot(S, vec3(0.2126, 0.7152, 0.0722)));   // 12-10: the smoke round notes + lyrics is grey, never the fog's pink
    vec2 luv = vec2(uv.x, uv.y * 0.5 + vOff);
    vec4 wn = textureLod(inlay, luv, 3.2);
    vec4 wf = textureLod(inlay, luv, 5.6);
    if (wn.a + wf.a < 0.0012) return;
    vec4 wm = wn.a > 0.001 ? wn : wf;
    float st = clamp(wm.r / wm.a, 0.0, 1.0);
    if (inlayC1.w > 0.0) st = max(st, 0.5 + 0.5 * inlayC1.w);         // the whole view told to go
    vec2 pl = clamp(wm.gb / wm.a, 0.0, 1.0);
    float note = clamp(pl.x + pl.y, 0.0, 1.0);
    // The held line must be SHARP (owner, 2026-11-29: "the font isnt correct and its looks
    // blurry the text"). A lyric is FORMED, and from then on read in focus, by the time its
    // stage reaches 0.40 (FogMusic.line holds it at 0.40…0.50 while sung) — so a lyric's `f`
    // reaches zero at 0.40, not at 0.50, and the whole HELD span is f = 0: lod 0, no warp, the
    // taps all on the sharp mip. A note still softens over its whole rise (it is smoke, never
    // read), so its `f` is unchanged.
    float fLine = clamp((0.40 - st) / 0.40, 0.0, 1.0);
    float fNote = clamp(1.0 - 2.0 * st, 0.0, 1.0);
    float f = mix(fLine, fNote, note), l = clamp(2.0 * st - 1.0, 0.0, 1.0);
    float xn = clamp((uv.x - inlayBox.x) / max(inlayBox.y - inlayBox.x, 1e-3), 0.0, 1.0) * (1.0 - note);
    float fx = clamp(f * 1.35 - 0.35 * (1.0 - xn) * (1.0 - note), 0.0, 1.0);       // the left end forms first
    float lx = clamp(l * 1.60 - 0.60 * xn, 0.0, 1.0);
    float tauT = max(fx, lx);
    float amp = mix(1.0, 0.45, note);

    vec2 v = texture(vel, uv).xy * simTx.xy * size.xy;               // the fog's motion here, px/s
    vec2 vd = v / (length(v) + 40.0);
    float tt = time * 0.30;
    vec2 q = P / 30.0;
    vec2 W1 = vec2(fnoise(q + vec2(3.1 + vOff * 9.0, tt)), fnoise(q + vec2(tt + 20.0, 9.7))) - 0.5;
    vec2 W2 = vec2(fnoise(q * 3.3 + vec2(17.0, -tt * 1.6)), fnoise(q * 3.3 + vec2(tt * 1.6, 41.0))) - 0.5;
    vec2 dForm = (W1 * 52.0 + W2 * 18.0 + vec2(0.0, 12.0)) * (fx * fx);
    vec2 dir = normalize(vec2(1.0, -0.10) + 0.7 * vd);
    vec2 dLeave = dir * (110.0 * lx * lx) + (W1 * 44.0 + W2 * 16.0) * lx;
    // THE WORDS ARE SMOKE AT EVERY STAGE (owner: "not a script font with a glow
    // behind them"). dForm and dLeave bend the letters only while they form and
    // leave; while a line is HELD this was exactly zero, so what you read was the
    // typeface. A standing warp from the same curl fields — small enough to read
    // through — keeps the strokes uneven and their edges drifting the whole time.
    // The half-formed state is the target for the WHOLE line (owner): the hold
    // warp is roughly doubled, and `lod` below never returns to zero, so the
    // shape is never sampled fully in focus and no edge is ever a clean glyph.
    // enough to keep the edges uneven and drifting; not so much that it bends the
    // letterforms themselves, which reads as blur rather than as smoke
    // The standing warp bends the sample position even while HELD; at 7.5 px on a 40 px glyph
    // that deforms the letterforms and reads as blur (owner). Gate it by tauT so it is all but
    // gone (≈0.75 px) on a held line and only returns as the line forms and leaves.
    vec2 dHold = (W1 * 7.5 + W2 * 3.4) * amp * (0.10 + 0.90 * tauT);
    vec2 D = (dForm + dLeave) * amp + dHold;
    float lod = 3.0 * tauT + 0.8 * fx;                               // sharp when held; soft as it forms and goes
    vec2 px = vec2(1.0 / size.x, 0.5 / size.y);
    // Weighted onto the sharp mip, and the two spread taps' extra blur scales with tauT so on a
    // HELD line all three collapse onto lod 0 at the same point — a single in-focus sample.
    vec4 t = 0.62 * inlayTap(luv - D * px, lod)
           + 0.24 * inlayTap(luv - D * 0.72 * px, lod + (0.45 + 0.4 * tauT) * tauT)
           + 0.14 * inlayTap(luv - D * 0.45 * px, lod + (1.0 + 0.8 * tauT) * tauT);

    // condense / disperse: a finer noise takes the mask apart as it travels
    float n3 = ffbm(P / 8.0 + vec2(tt * 2.2, -tt * 1.3) + vOff * 31.0);
    float eat = smoothstep(0.0, 0.35, tauT * 1.35 - n3);
    float rho = t.a * (1.0 - (lx > 0.0 ? 1.0 : 0.58) * eat) * inlayCfg.x * (1.0 - smoothstep(0.80, 1.0, lx));

    // ITS LIGHT. Everything in the fog glows in ONE gradient, by how high it
    // stands: the warm light low, the cool light high — the treble clef of
    // the owner's reference, orange at its foot and teal where its smoke
    // leaves ("lyrics and notes glow in the same orange-to-teal smoke
    // gradient like the treble clef"). `inlayC1` is the low light, `inlayC2`
    // the high one; a thing's g/b now only say that it is a note.
    vec3 tc = mix(inlayC1.rgb, inlayC2.rgb, smoothstep(14.0, 78.0, hF));
    vec3 smoke = clamp(S * 1.55 + tc * 0.22, 0.0, 1.0);                 // smoke: lit fog, a little of the tint
    vec3 c = mix(mix(tc, vec3(1.0), 0.42 * smoothstep(0.55, 1.0, t.a)), smoke, smoothstep(0.08, 0.75, tauT));

    // ARRIVE: deep, so the fog in front of it hides part of it. (Over and
    // above what crosses a held line; that part is the caller's.)
    float wisp = smoothstep(-0.20, 0.80, (dens(textureLod(dye, uv, 2.9 + gLod).rgb) - m5) / (m5 + 0.12));
    float depth = mix(inlayCfg.y, 0.82, pow(fx, 0.8));
    float sink = max(depth - 0.5, 0.0) * 2.0;
    float att = exp(-min(tau, (depth - inlayCfg.y) * 6.0 * wisp + 6.0 * sink * sink));

    // HOLD: smoke round and THROUGH the letters (owner, on the cut before:
    // "I want visible smoke wisps wrapping around and through the letters
    // (the FADE / Smoke references), not clean text on top"). Two sets of
    // strands from the wisp texture, drifting across the line at their own
    // speeds: round the letters they are lit smoke in the letter's light,
    // and where one crosses a letter it is IN FRONT of it.
    vec2 wq = (P + vec2(time * 21.0, -time * 8.0) + vOff * 211.0) / 175.0;
    float ws = texture(puff, wq).g;
    float ws2 = texture(puff, wq * 1.9 + vec2(0.37 - time * 0.045, 0.11)).g;
    float around = clamp(textureLod(inlay, luv, 2.5).a * 1.7 + wn.a * 1.5, 0.0, 1.0);
    float strands = around * clamp(1.10 * ws + 0.80 * ws2, 0.0, 1.0) * (1.0 - tauT) * inlayCfg.x;

    float a1 = rho * att;
    float a2 = strands * att * 0.78;
    vec3 sc2 = clamp(mix(tc, smoke, 0.40) * 1.10, 0.0, 1.0);
    // A THING IS SMOKE IN ITS OWN SHAPE (owner, with the treble-clef
    // reference: "glowing SMOKE shaped into the note, not icons: soft glowing
    // stroke, wisps trailing off, dissolving into the clouds at the ends";
    // then: "Lyrics get the same treatment as the treble clef: glowing smoke
    // letters with wisps trailing off"). So the glyph is only where the smoke
    // is densest: a thin bright core, a soft body of the same stroke round
    // it, and the smoke that has left it — the same stroke read lower down
    // and bent, three times, thinner each time and torn by the wisp texture
    // — trailing up and away. A lyric keeps more core and less trail than a
    // note: it has to be read.
    {
        float body = inlayTap(luv - D * px, lod + 2.0).a;
        float trail = 0.0;
        for (int k = 1; k <= 3; k++) {
            float fk = float(k);
            vec2 o = (vec2(W1.x * 26.0 + W2.x * 9.0, mix(11.0, 15.0, note)) * fk) * px;
            trail += (0.62 / fk) * textureLod(inlay, luv - D * px + o, 1.6 + 0.8 * fk).a;
        }
        trail *= (0.35 + 0.95 * ws) * mix(0.55, 1.0, note);
        float live = inlayCfg.x * (1.0 - smoothstep(0.80, 1.0, lx));
        // the stroke is made of wisps: eaten unevenly by the same smoke texture
        // that wraps the letters, so no edge is ever a clean outline
        // The wisp textures EAT the stroke — right for smoke as it forms and leaves, but on a
        // HELD line it makes the glyph patchy, which reads as blur. Fade the eating out with
        // tauT so a sung line keeps its full, crisp stroke and the smoke only crosses it (a2).
        float wsEat = mix(1.0, (0.58 + 0.62 * ws) * (0.78 + 0.34 * ws2), tauT);
        float core = t.a * (1.0 - (lx > 0.0 ? 1.0 : 0.58) * eat) * wsEat;
        // STRANDS OF LIGHT (master reference: "glowing strands of light and
        // smoke shaped into the note, orange-white core with teal smoke
        // wrapped around"). The shape's own outline, taken three times with
        // the shape bent a little differently each time: where a soft copy of
        // the mask is half covered is a line that follows the stroke. The
        // first is the bright one; the others, bent further and softer, are
        // the cool smoke wound round it.
        float strandHot = 0.0, strandCool = 0.0;
        for (int k = 0; k < 3; k++) {
            float fk = float(k);
            vec2 wk = (W1 * (5.0 + 7.0 * fk) + W2 * (2.0 + 4.0 * fk) + vec2(0.0, -3.0 * fk)) * px * mix(0.45, 1.0, note);
            float mk = textureLod(inlay, luv - D * px + wk, (0.25 + 0.75 * tauT) + 0.55 * fk).a;
            float ln = pow(clamp(1.0 - abs(2.0 * mk - 1.0), 0.0, 1.0), 3.0);
            if (k == 0) strandHot += ln; else strandCool += (0.75 - 0.15 * fk) * ln;
        }
        // The soft `body` (a lod+2 copy) is the glyph's halo. On a held LYRIC that halo is the
        // blur; gate it by tauT so a lyric's held alpha is just the crisp core (+ a thin strand),
        // while a NOTE keeps its smoky body as before (mix picks tauT for the lyric, 1-tauT note).
        a1 = clamp(mix(0.98, 0.46, note) * core + mix(0.62, 1.10, note) * body * (0.55 + 0.45 * n3) * mix(tauT, 1.0 - tauT, note)
                   + mix(0.18, 0.34, note) * strandHot, 0.0, 1.0) * live * att;
        a2 = clamp(trail * 1.2 + strands * 0.6 + mix(0.35, 0.80, note) * strandCool, 0.0, 1.0) * (1.0 - tauT) * live * att * 0.80;
        // the trail is the HIGH light: smoke that has risen
        vec3 hi = mix(tc, inlayC2.rgb, 0.65);
        c = mix(mix(tc, vec3(1.0), 0.72 * smoothstep(0.35, 0.95, core)), smoke, smoothstep(0.08, 0.75, tauT));
        sc2 = clamp(hi * 1.05 + S * 0.20, 0.0, 1.0);
        vec4 mine = vec4(c * a1 + sc2 * a2 * (1.0 - a1), a1 + a2 * (1.0 - a1));
        th += (1.0 - th.a) * mine;
    }
    // its glow, bleeding into the fog round it (light only)
    glow += tc * ((0.55 * wn.a + 0.60 * wf.a) * inlayCfg.z * (1.0 - tauT) * (1.0 - tauT) * inlayCfg.x);
}
// ── SOFT CLOUD ───────────────────────────────────────────────────────────
// Second cut. The first heaped the fog out of rounded cells and the owner
// called it what it was: "cracked pink stone / a coral wall … pink brain
// tissue: wrinkly folds with dark creases everywhere. Clouds are soft and
// smooth, with no creases." His terms for this one:
//   · no cellular pattern, no crack lines
//   · "soft, billowy noise … rounded masses blending into each other, with
//     soft shadow in the folds and light on the tops"
//   · "No hard top edge: the fog must thin out into wisps and fade smoothly
//     into the dark sky above"
//   · "deep plum/aubergine body, rose-pink glow from inside the lower fog only"
//
// So this decides the fog's COLOUR and nothing else. WHERE the fog is and
// how it ends is the fluid's, untouched — its own thinning top, its own
// wisps (that edge was right two versions ago and is right again). The
// colour comes from soft masses: a height made of summed blobs (textures/
// cloud-puff.png — nothing in it has an edge), read twice at slowly
// separating offsets so the masses merge and part, in three depths that
// drift at their own speeds and are laid over one another softly, by how
// much mass each has there. Each is lit as one smooth surface: a wrapped
// light from above on its tops, shade that deepens gently in its folds, and
// the rose from below, which is strongest at the foot and has faded by the
// top of the bar. The back depths sink into navy.
float cloudH(vec2 q) {
    float t = time * 0.012;
    return 0.5 * (textureLod(puff, q + vec2(t, 0.0), 1.0).r + textureLod(puff, q * 1.13 + vec2(0.41 - 0.7 * t, 0.27 + 0.5 * t), 1.0).r);
}
vec3 cumulus(vec2 P, float hF, vec3 strike, float calmM, float gShape) {
    float glowIn = exp(-hF / max(fogGlow.w, 1.0));
    float glowUp = exp(-hF / max(1.9 * fogGlow.w, 1.0));           // the rose reaching up the masses
    // the flat ambient floor the cloud used to start from: with the glow
    // shaped it would be the only thing left holding the darks up
    vec3 C = fogAmb.rgb * (0.55 * mix(1.0, 0.12, clamp(fogR.x, 0.0, 1.0)));
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float sc = fogQ.y * (i == 0 ? 1.9 : (i == 1 ? 1.35 : 1.0));
        // (masses wider than they are tall, as cloud is: read square, each one
        // spanned the bar's whole height and the glow made columns of them)
        vec2 q = (P * vec2(1.0, 1.9) + vec2(time * (i == 0 ? -4.0 : (i == 1 ? 6.0 : 11.0)) + fi * 173.0, fi * 97.0)) / sc;
        float h = cloudH(q);
        float d = 7.0 / 512.0;
        vec2 g = vec2(cloudH(q + vec2(d, 0.0)) - cloudH(q - vec2(d, 0.0)),
                      cloudH(q + vec2(0.0, d)) - cloudH(q - vec2(0.0, d))) * (4.2 * (1.0 - 0.7 * calmM));
        vec3 N = normalize(vec3(-g, 1.0));
        float sky = 0.5 + 0.5 * dot(N, normalize(vec3(0.20, -0.85, 0.50)));      // wrapped: no terminator line
        float low = 0.5 + 0.5 * dot(N, normalize(vec3(-0.30, 0.80, 0.52)));
        float fold = mix(smoothstep(0.15, 0.85, h), 0.6, 0.8 * calmM);          // 0 deep in a fold … 1 on a top
        // which cloud this is: the cool one stands further back and higher,
        // in masses of its own (a slow, large field decides where), and the
        // fire below does not reach it
        float cool = fogQ3.w * clamp((i == 0 ? 0.85 : (i == 1 ? 0.50 : 0.12))
                                     + 1.3 * (cloudH(q * 0.45 + 7.3) - 0.5) + 0.45 * (1.0 - glowUp), 0.0, 1.0);
        vec3 c = mix(fogQ2.rgb, fogQ3.rgb, cool) * (fogB.z * (0.14 + 0.86 * fold))
               + fogKey.rgb * (fogB.y * sky * sky * (0.20 + 0.80 * fold) * (0.35 + 0.65 * (fogQ3.w > 0.0 ? cool : 1.0)))
               + fogGlow.rgb * ((0.55 * glowIn + 0.45 * glowUp) * (0.30 + 0.70 * low) * (0.55 + 0.45 * fold) * (1.0 - 0.75 * cool))
               + strike * (0.45 + 0.55 * fold);
        float haze = i == 0 ? fogQ2.w : (i == 1 ? fogQ2.w * 0.42 : 0.0);
        c = mix(c, fogAmb.rgb * (0.55 + 0.30 * glowUp) + strike * 0.3,
                haze * mix(1.0, gShape, clamp(fogR.x, 0.0, 1.0)));
        // laid over what is behind by how much mass it has here — softly, all the way
        C = mix(C, c, i == 0 ? 1.0 : smoothstep(0.36, 0.68, h) * fogQ.z);
    }
    // SMOKE in the glow: fine strands of it, lit, drifting two ways — the
    // curling wisps over the bright band in his pictures. They are light,
    // added; they are not lines cut into anything.
    // (read soft and large: at the texture's own sharpness they were hairlines)
    float w1 = textureLod(puff, (P + vec2(time * 17.0, -time * 5.0)) / 560.0, 2.2).g;
    float w2 = textureLod(puff, (P * 1.6 + vec2(-time * 11.0, time * 3.0)) / 560.0 + 0.37, 2.2).g;
    C += fogGlow.rgb * ((0.55 * w1 + 0.40 * w2) * (0.30 * glowIn + 0.70 * glowUp) * 1.05 * (1.0 - 0.8 * calmM) * gShape);
    // the mist at the foot: the same glow, smooth
    float m = clamp(fogQ.w * exp(-hF / max(0.7 * fogGlow.w, 1.0)) * gShape, 0.0, 1.0);
    C = mix(C, fogGlow.rgb * 1.10 + fogKey.rgb * 0.08 + strike * 0.5, m);
    return fogTone(C);
}
// One lyric line's ribbon (see `ribbon` above). `st` its stage. Returns its
// light, premultiplied, with alpha. It is a sheaf of strands that share a
// path and wander round it; it runs out from the left as the line forms,
// lies along the whole line while it is sung, and when the line leaves it
// slides on to the right, thins and comes apart.
vec4 ribbonLight(float st, float seed, vec2 uv, vec2 P) {
    if (st < 0.0 || ribbon.w <= 0.0) return vec4(0.0);
    float f = clamp(1.0 - 2.0 * st, 0.0, 1.0), l = clamp(2.0 * st - 1.0, 0.0, 1.0);
    float x0 = inlayBox.x - 0.02, x1 = inlayBox.y + 0.05;
    float along = (uv.x - x0) / max(x1 - x0, 1e-3) - 0.22 * l * l;      // it drifts on as it goes
    if (along < -0.02 || along > 1.25) return vec4(0.0);
    float head = (1.0 - f) * 1.12;                                      // how far it has run out
    float tail = l * 1.30;
    float env = smoothstep(tail - 0.16, tail + 0.02, along) * (1.0 - smoothstep(head - 0.14, head + 0.01, along))
              * smoothstep(-0.02, 0.05, along);
    if (env <= 0.001) return vec4(0.0);
    // the path they share undulates, and each strand weaves about it at its
    // own pace — written as sums of sines so that it cannot come out flat
    // (the first cut used one slow noise and drew a strike-through)
    float yc = (ribbon.z * size.y) + 7.0 * sin(along * 6.5 + time * 0.55 + seed) + 3.0 * sin(along * 15.0 - time * 0.8);
    float H = ribbonC0.w;
    float I = 0.0, G = 0.0;
    for (int k = 0; k < 8; k++) {
        float fk = float(k);
        float y = yc + H * (0.40 + 0.075 * fk) * (0.62 * sin(along * (7.0 + 1.7 * fk) + time * (0.45 + 0.09 * fk) + fk * 2.1 + seed)
                                                   + 0.38 * sin(along * (17.0 + 2.3 * fk) - time * (0.7 + 0.05 * fk) + fk * 4.7));
        float dy = P.y - y;
        float wgt = 0.55 + 0.45 * sin(fk * 1.3 + along * 9.0 + time * 0.3);       // strands brighten and thin along their length
        I += wgt * exp(-dy * dy / 1.3);
        G += wgt * exp(-dy * dy / 36.0);
    }
    float tear = 1.0 - 0.85 * l * smoothstep(0.2, 0.8, ffbm(P / 14.0 + vec2(time * 0.9, seed)));
    float a = clamp((0.55 * I + 0.10 * G) * env * tear * ribbon.w, 0.0, 1.0);
    vec3 c = mix(ribbonC0.rgb, ribbonC1.rgb, smoothstep(0.05, 0.95, along));
    c = mix(c, vec3(1.0), 0.45 * clamp(I * 0.5, 0.0, 1.0));              // the strands' bright cores
    return vec4(c * a, a);
}
vec4 fogColor(vec2 uv, vec2 tuv, vec3 raw, float rise, float thin, float bias) {
    vec2 pxPer = size.xy;
    vec2 P = uv * pxPer;
    // BEHIND A CONTROL THE FOG GOES QUIET. Not thinner — the bar must stay
    // a bar — but out of focus: the field read soft, its relief pressed
    // flat, its folds evened out, a shade darker, and a flash behind it held
    // back. A glyph on busy fog is a glyph you have to look for; on quiet
    // fog it is simply there. Everything below reads `calmM`.
    float calmM = fogP.w > 0.0 ? clamp(textureLod(calm, uv, 2.6).r * fogP.w, 0.0, 1.0) : 0.0;
    if (calmM > 0.0) raw = mix(raw, textureLod(dye, uv, 3.8 + gLod).rgb, calmM);
    float r0 = dens(raw);

    // detail, riding the flow
    float n = 1.0;
    if (fogC.x > 0.0) {
        vec2 v = texture(vel, uv).xy * simTx.xy * pxPer;           // px / s
        float cyc = time / max(fogC.z, 0.05);
        float ph0 = fract(cyc), ph1 = fract(cyc + 0.5);
        vec2 q0 = (P - v * ((ph0 - 0.5) * fogC.z)) / fogC.y + floor(cyc) * vec2(19.7, 7.3);
        vec2 q1 = (P - v * ((ph1 - 0.5) * fogC.z)) / fogC.y + floor(cyc + 0.5) * vec2(-11.3, 23.1) + 41.0;
        n = mix(ffbm(q1), ffbm(q0), 1.0 - abs(2.0 * ph0 - 1.0));
    }
    float rN = max(r0 - fogC.x * (1.0 - n), 0.0);
    float rV = dens(textureLod(dye, uv, 3.2 + gLod).rgb) * thin;          // the veil
    // WHERE THE FOG ENDS IS A SOFTER QUESTION THAN WHAT IS IN IT. Taking the
    // SILHOUETTE from the sharp field gives a fractal edge, and lighting every
    // filament of it is what reads as sea foam. So coverage is read from a
    // softer mip while the colour, the relief and the filaments keep the sharp
    // one: thin fog becomes see-through and its edge translucent, and the detail
    // inside the bank is untouched. (`fogR.w` 0 = exactly as before.)
    float rA = rN;
    if (fogR.w > 0.0) {
        float rSoft = max(dens(textureLod(dye, uv, 2.6 + bias + gLod).rgb) - fogC.x * (1.0 - n), 0.0);
        rA = mix(rN, rSoft, 0.80 * clamp(fogR.w, 0.0, 1.0));
    }
    float tau = fogA.y * (rA + fogD.z * rV);
    float aN = 1.0 - exp(-tau);

    // relief, at two scales: the billows (a few texels of a soft mip) and
    // the grain on them (the field as sharp as it is).
    //
    // ⚠ The grain is not decoration. Where fog fills the bar from end to end
    // the billow-scale gradient is nearly nothing and Beer–Lambert has long
    // since closed, so with one scale the thickest fog — the part that
    // should look most like cloud — was one even sheet. A thick cloud is
    // readable because its SURFACE is lumpy; this is that surface.
    //
    // Divided by the square root of the local mass, not by the mass: fully
    // relative would give a faint wisp the same modelling as a bank and
    // turn noise in thin air into texture; fully absolute would leave the
    // wisps flat.
    vec2 e = size.zw * (3.0 * gGrow);
    float gx = dens(textureLod(dye, uv + vec2(e.x, 0.0), 1.7 + gLod).rgb) - dens(textureLod(dye, uv - vec2(e.x, 0.0), 1.7 + gLod).rgb);
    float gy = dens(textureLod(dye, uv + vec2(0.0, e.y), 1.7 + gLod).rgb) - dens(textureLod(dye, uv - vec2(0.0, e.y), 1.7 + gLod).rgb);
    vec2 e0 = size.zw * (1.25 * gGrow);
    float hx = dens(textureLod(dye, uv + vec2(e0.x, 0.0), 0.4 + gLod).rgb) - dens(textureLod(dye, uv - vec2(e0.x, 0.0), 0.4 + gLod).rgb);
    float hy = dens(textureLod(dye, uv + vec2(0.0, e0.y), 0.4 + gLod).rgb) - dens(textureLod(dye, uv - vec2(0.0, e0.y), 0.4 + gLod).rgb);
    float rM = dens(textureLod(dye, uv, 2.2 + gLod).rgb);
    vec2 g = (vec2(gx, gy) + simTx.w * vec2(hx, hy)) / (sqrt(rM) * 0.55 + 0.12);
    g *= 1.0 - 0.88 * calmM;
    // FOG, NOT FOAM. The fine relief is what makes a thick bank read as cloud and
    // a thin one read as lace: at the top, where almost nothing is left, modelling
    // every last filament turns the edge into sea foam. So it is damped by how much
    // fog is actually here and by how high it has climbed. The BILLOW scale is left
    // alone — the big forms are the depth, and they should survive to the last.
    if (fogR.w > 0.0) {
        float lace = smoothstep(0.012, 0.22, rM) * (1.0 - 0.74 * rise);
        g *= mix(1.0, lace, clamp(fogR.w, 0.0, 1.0));
    }
    // BILLOWS: the same relief once more, a good deal coarser — the scale
    // of the forms a hand stirs up, where the two above are the lumps and
    // the grain on them.
    if (fogE.z > 0.0) {
        vec2 e2 = size.zw * (13.0 * gGrow);
        float bx = dens(textureLod(dye, uv + vec2(e2.x, 0.0), 3.4 + gLod).rgb) - dens(textureLod(dye, uv - vec2(e2.x, 0.0), 3.4 + gLod).rgb);
        float by = dens(textureLod(dye, uv + vec2(0.0, e2.y), 3.4 + gLod).rgb) - dens(textureLod(dye, uv - vec2(0.0, e2.y), 3.4 + gLod).rgb);
        g += fogE.z * vec2(bx, by) / (sqrt(rM) * 0.55 + 0.12);
    }
    vec3 L3 = normalize(fogLight.xyz + vec3(0.10 * sin(time * 0.13), 0.0, 0.0));
    vec3 N = normalize(vec3(-g * fogD.x, 1.0));
    // Floored: a face turned fully from the key is in shade, not in ink.
    // (At 0 a steep edge drew a black line; fog has no black lines in it.)
    float form = mix(1.0, clamp(0.5 + 0.5 * dot(N, L3) / max(L3.z, 0.25), 0.38, 2.0), clamp(fogD.x, 0.0, 1.0));

    // self-shadow toward the key
    vec2 Ld = normalize(L3.xy + vec2(1e-4)) / pxPer;
    float tS = 0.0;
    tS += shadeTap(uv, Ld,  4.0, 0.8,  6.0);
    tS += shadeTap(uv, Ld, 10.0, 1.8,  8.0);
    tS += shadeTap(uv, Ld, 19.0, 2.8, 11.0);
    tS += shadeTap(uv, Ld, 32.0, 3.6, 15.0);
    tS += shadeTap(uv, Ld, 50.0, 4.4, 21.0);
    float kS = fogB.w * tS / 30.0;
    float lit = 0.70 * exp(-kS) + 0.30 * exp(-kS * 0.25);
    float m5 = dens(textureLod(dye, uv, 5.0 + gLod).rgb);
    float ao = exp(-1.4 * m5);
    // BODY. Once fog is solid its opacity has nothing left to say: a curl
    // twice as thick as its surroundings is exactly as opaque as they are,
    // and the bar read as "almost like there isn't any" swirl (owner,
    // 2026-11-28) until a pointer stirred it. So how much fog is HERE
    // against how much is AROUND here is given to the light instead —
    // denser than its neighbourhood is lighter, thinner is darker — which
    // is how a real bank shows its folds. Relative, so it survives any
    // amount of fog; bounded, so a fresh stroke cannot blow out.
    float body = 1.0 + boltCol.w * 0.55 * clamp((r0 - m5) / (m5 + 0.12), -0.9, 1.4);
    // FOLDS. swirl_view's own lesson (TRK-3476), learned on the black
    // swirl and true again here: a map from thickness to brightness cannot
    // tell a vortex from a blob, and "what shows structure in a scalar
    // field is a CONTOUR". The solver IS winding spirals into this fog; a
    // solid bank integrates every one of them away. So the fog is banded
    // along its own levels — soft light and dark strata, evenly spaced in
    // the LOGARITHM of how much fog there is so they are as close together
    // in a faint curl as in a dense one — and each fold the fluid makes
    // becomes lines that wind with it. Nothing is drawn that the field is
    // not doing: no noise, no second flow.
    //
    // Read from a slightly soft mip, and one sine with no harmonic: the
    // first cut banded the raw field with a second, finer band on top, and
    // sharp advection had left edges steep enough that the levels broke up
    // into dotted black outlines — a contour map, not fog.
    if (fogE.x > 0.0) {
        float lv = log2(dens(textureLod(dye, uv, 1.3 + gLod).rgb) + 0.04) * fogE.x;
        body *= 1.0 + fogE.y * 0.36 * sin(6.2831853 * lv);
    }
    body = mix(body, 1.0, 0.85 * calmM) * (1.0 - 0.24 * calmM);
    float edgeGlow = 1.0 + fogD.y * (1.0 - aN) * (1.0 - aN);

    // the seam: the screen's bottom edge, `hEdge` px below this fragment
    // (`inlayBox.z`: how far the host has raised the tank — the screen's edge is
    // that much further down it. Without it the foot sat 38 px above the real
    // one on the fog bar and the mist was a 38 px slab.)
    float hEdge = max((0.5 + inlayBox.z - tuv.y) * tank.z, 0.0);
    float seam = 1.0 / (1.0 + hEdge / max(fogGlow.w, 1.0));
    // ── THE GLOW'S SHAPE (see `fogR`) ───────────────────────────────────
    // How much denser this place is than the mass around it: the same
    // measure `body` below uses, and the only one that can tell a cloud's
    // core from the air between two clouds once Beer-Lambert has closed.
    float core = clamp((r0 - m5) / (m5 + 0.12), -1.0, 2.0);
    float gCore = pow(clamp(0.16 + 0.84 * (0.5 + 0.5 * core), 0.0, 1.0),
                      max(fogR.z, 0.05));
    // The foot stays lit whatever the density says, so the strip the icons
    // sit on is solid and the gaps start above it.
    float gFoot = fogR.y > 0.0 ? smoothstep(fogR.y, 0.0, hEdge) : 0.0;
    float gShape = mix(1.0, max(gCore, gFoot), clamp(fogR.x, 0.0, 1.0));

    // LIGHTNING IS BACKLIGHT, and three things make it read as lightning
    // rather than as the fog getting brighter (owner, on the first cut: "it
    // needs to be that same look as lighting at night when it strikes and
    // the clouds light up bright and with outlines of them"):
    //
    //   · THE SHAPES SHOW. Light coming THROUGH a cloud is brightest where
    //     the cloud is thin and leaves the thick lumps as dark shapes. In a
    //     bar that is full of fog "thin" cannot mean absolute density — it
    //     is all dense — so it is each lump against the mass around it: the
    //     forms-scale mip over the wide one.
    //   · THE OUTLINES SHOW. Wherever a form turns away, its edge catches
    //     the flash. That is the relief gradient already taken above, used
    //     for its length instead of its direction.
    //   · IT IS BRIGHT. Added before the tone curve and allowed to drive it
    //     to white at the core; the curve is what keeps it from clipping.
    //
    // Thin fog at the top edge is lifted further, so the silhouette of the
    // whole bank flares against the dark above it.
    float flash = boltAt(bolt0, P) + boltAt(bolt1, P);
    vec3 strike = vec3(0.0);
    if (flash > 0.0) {
        float lump = dens(textureLod(dye, uv, 2.4 + gLod).rgb);
        float mass = dens(textureLod(dye, uv, 5.5 + gLod).rgb);
        float through = clamp(1.7 - lump / (mass + 0.08), 0.12, 1.5);
        float rim = clamp(length(g) * 0.55, 0.0, 1.6);
        // each strike in its own colour, so two burning at once are two lights
        vec3 fc = (boltCol.rgb * boltAt(bolt0, P) + boltCol1.rgb * boltAt(bolt1, P)) / flash;
        strike = fc * (flash * (0.22 + 0.75 * through * through + 0.9 * rim) * (1.0 + 1.6 * (1.0 - aN)) * (1.0 - 0.6 * calmM));
    }
    vec3 S = fogTone(fogAlbedo(raw) * body * (fogKey.rgb * (fogB.y * lit * form * edgeGlow)
                             + fogAmb.rgb * (fogB.z * ao)
                             // LIT FROM BELOW (`fogE.w`; 0 = the glow is flat, as it
                             // was): the glow at the foot is a LIGHT, so a billow's
                             // underside catches it and its top does not. That rim is
                             // what turns a bank of fog into the heaped clouds of the
                             // owner's references (2026-11-28, "swirls more like this").
                             + fogGlow.rgb * seam * gShape * mix(1.0, 0.25 + 2.0 * clamp(dot(normalize(vec3(-g * (0.30 * fogD.x), 1.0)), normalize(vec3(-0.22, 0.90, 0.38))), 0.0, 1.0), clamp(fogE.w, 0.0, 1.0)))
                     + strike);
    // RAINBOW: hue by position along the bar, luminance kept exactly.
    if (fogBow.x > 0.0) {
        // 51 is warm-biased: it holds red/orange/yellow across the left two thirds
        // and only sweeps green->cyan->blue in the last third. A linear ramp reached
        // green by halfway. The exponent is read off that profile.
        float hx = pow(clamp(tuv.x, 0.0, 1.0), 1.9);
        float h = fract(hx * fogBow.y + fogBow.z + fogBow.w * (1.0 - tuv.y));
        // phases (0, 2/3, 1/3): red -> yellow -> green -> cyan -> blue as h rises.
        // (0, 1/3, 2/3) runs the wheel the other way — red -> blue -> green — which
        // is why the measured sweep came out reversed against 51.
        vec3 bow = 0.5 + 0.5 * cos(6.2831853 * (h + vec3(0.00, 0.67, 0.33)));
        bow = pow(bow, vec3(0.75));                       // keep it luminous, not muddy
        float lS = dot(S, vec3(0.2126, 0.7152, 0.0722));
        float lB = max(dot(bow, vec3(0.2126, 0.7152, 0.0722)), 1e-3);
        S = mix(S, bow * (lS / lB), clamp(fogBow.x, 0.0, 1.0));
    }
    // soft cloud takes over the fog's COLOUR; where the fog is, and how its
    // top thins away, stay the fluid's
    float thA = 0.0;
    if (fogQ.x > 0.0) {
        S = mix(S, cumulus(P, hEdge, strike, calmM, gShape), fogQ.x);
        // "No hard top edge: the fog must thin out into wisps and fade
        // smoothly into the dark sky above." The fluid's own top is sharp in
        // places (it is advected sharp, on purpose, for the swirl look). For
        // cloud it is read softer the higher it is, and taken apart by the
        // wisp texture as it goes, so the last of it is strands, not a line.
        float soft = dens(textureLod(dye, uv, 3.0 + 3.0 * rise + gLod).rgb);
        soft = max(soft - fogA.z * (fogLight.w > 0.0 ? pow(rise, fogLight.w) : rise), 0.0);
        float aSoft = 1.0 - exp(-fogA.y * soft);
        float wsp = texture(puff, (P + vec2(time * 9.0, time * 2.0)) / 260.0).g;
        // … and it stands higher where a mass is and lower between two, so the
        // outline is the masses' own, soft, and never one level line
        float mass = cloudH((P * vec2(1.0, 1.9) + vec2(time * 6.0 + 173.0, 97.0)) / (fogQ.y * 1.35));
        float fade = 1.0 - smoothstep(0.0, 0.80, rise * (2.05 - 1.55 * mass - 0.60 * wsp));
        aN = mix(aN, aSoft * fade, fogQ.x);
        tau = -log(max(1.0 - min(aN, 0.996), 0.004));
    }
    // …and the coverage leans away over the whole upper half rather than being
    // held full and then masked off at 0.70 (`env`), which is the same hard
    // ending one layer further out.
    if (fogR.w > 0.0) {
        float taper = 1.0 - smoothstep(0.26, 1.0, rise);
        taper = taper * taper * (3.0 - 2.0 * taper);
        aN *= mix(1.0, taper, clamp(fogR.w, 0.0, 1.0));
    }
    vec3 col = S * aN;
    float aOut = aN;
    // THINGS IN THE FOG (smokeLayer, above): two layers of them, then one
    // composite — the fog behind, the things, and the wisps that cross even
    // a held line (`inlayCfg.y`). Fog over a thing is fog: `S`, plus the
    // things' own glow. Never darker.
    if (inlayCfg.x > 0.0) {
        vec4 th = vec4(0.0);
        vec3 glow = vec3(0.0);
        // each lyric's ribbon first (the words are woven INTO it, so they go over it)
        vec4 rb = ribbonLight(ribbon.x, 0.0, uv, P);
        vec4 rb2 = ribbonLight(ribbon.y, 4.7, uv, P);
        rb = rb + (1.0 - rb.a) * rb2;
        smokeLayer(0.0, uv, P, S, tau, m5, hEdge, th, glow);
        smokeLayer(0.5, uv, P, S, tau, m5, hEdge, th, glow);
        th = th + (1.0 - th.a) * rb;
        glow += rb.rgb * 0.35;
        if (th.a + glow.r + glow.g + glow.b > 0.0) {
            float wF = dens(textureLod(dye, uv, 4.4 + gLod).rgb);
            float wisp = smoothstep(-0.45, 0.55, (wF - m5) / (m5 + 0.12));
            float tauF = min(tau, inlayCfg.y * 6.0 * wisp);
            float aF = 1.0 - exp(-tauF);
            float aB = 1.0 - exp(-(tau - tauF));
            vec3 Sl = clamp(S + glow, 0.0, 1.0);
            // 12-10 the owner ("music notes are still orchid"): the fog veil IN FRONT of a note / lyric is the plum fog
            // light, which turned cream notes orchid. Where a note sits the veil goes grey (same brightness);
            // the fog everywhere else keeps its plum.
            vec3 SlN = mix(Sl, vec3(dot(Sl, vec3(0.2126, 0.7152, 0.0722))), clamp(th.a * 1.6, 0.0, 1.0));
            col = SlN * aF + (1.0 - aF) * (th.rgb + (1.0 - th.a) * (Sl * aB));
            aOut = aF + (1.0 - aF) * (th.a + (1.0 - th.a) * aB);
            thA = th.a;
        }
    }
    // SHEETS PASSING IN FRONT. Two more layers of the SAME fog (the solver's
    // field, read again larger and softer — nearer things are bigger and out
    // of focus), each sliding along the bar at its own speed, in front of the
    // body and of whatever stands in it. Only their lumps are drawn (thicker
    // than their own surroundings), so they are sheets of wisps and not a
    // second bank; and only where there is fog already, so they never put
    // fog into open air. The field is finite and they never stop, so it is
    // read mirrored end to end: no seam, and soft enough that the repeat is
    // not a pattern.
    if (fogP.x > 0.0 && fogQ.x <= 0.0) {
        float sheet = 0.0;
        for (int i = 0; i < 2; i++) {
            float k = i == 0 ? 0.74 : 0.52;
            float u = (uv.x - 0.5) * k + 0.5 + time * (i == 0 ? fogP.y : fogP.z) + (i == 0 ? 0.0 : 0.37);
            u = abs(mod(u, 2.0) - 1.0);
            float v = clamp((tuv.y - 0.25) * k + 0.25, 0.0, 0.98);
            vec2 puv = vec2(u, (v + tank.y) / tank.x);
            float dp = dens(textureLod(dye, puv, (i == 0 ? 3.0 : 3.8) + gLod).rgb);
            float mp = dens(textureLod(dye, puv, 6.0 + gLod).rgb);
            sheet += (i == 0 ? 0.55 : 0.45) * smoothstep(0.05, 0.85, (dp - mp) / (mp + 0.12));
        }
        float aP = fogP.x * sheet * aN;
        col = mix(col, clamp(S * 1.22 + 0.012, 0.0, 1.0) * aOut, aP);
    }

    if (fogC.w > 0.0) {
        // none above the rim: there is nothing behind open air
        float wf = fogC.w * smoothstep(0.0, 0.20, tuv.y);
        if (wf > 0.0) {
            vec2 ft = vec2(1.0 - tuv.x, 1.0 - tuv.y);
            vec2 fuv = vec2(ft.x, (ft.y + tank.y) / tank.x);
            vec3 fr = textureLod(dye, fuv, 2.4 + gLod).rgb;
            float aF = (1.0 - exp(-fogA.y * 0.85 * dens(fr))) * wf;
            vec3 Sf = fogTone(fogAlbedo(fr)
                            * (fogKey.rgb * (fogB.y * 0.30) + fogAmb.rgb * (fogB.z * 0.9) + fogGlow.rgb * (seam * 0.7)));
            col += Sf * aF * (1.0 - aN);
            aOut = aN + aF * (1.0 - aN);
        }
    }
    // DITHER. The body is a few dozen 8-bit levels of plum from top to
    // foot and a flash decays through all of them in a quarter of a second;
    // without this both show as steps. One level of triangular noise, fixed
    // to the pixel (it does not crawl), scaled by coverage so thin air
    // stays clean. Owner direction 2026-11-28 §5: "no banding in the fog or
    // glow (dither)".
    // T-0086: it is applied by main(), after the mask and the opacity, so it
    // is one level of what is actually written (`ditherTri`).
    return vec4(max(col, 0.0), aOut);
}
#endif

// ── T-0086 · SHARP AT THE PIXEL, AND NO STEPS (2026-12-21, both builds) ──
// Owner: the paint is to be "4K pixel-perfect, razor sharp, deeper, and
// silkier". Four things below, none of which adds a uniform or a sampler
// (the block and the bindings above are what Swirl.qml binds by name), and
// none of which acts in the reference-exact mode (`base.w` > 0.5): there
// every new term is skipped or multiplied by an exact 0, so it is the same
// arithmetic it was. (Measured on the GPU against the build before this
// one: equal with bloom and sheen at 0, and otherwise within ONE float
// rounding step, 1.2e-7, which is the compiler ordering the same sums its
// own way and not a term of this ticket.)
//
//   · THE DYE IS REBUILT AT ITS OWN RESOLUTION. `texture(dye, uv)` is
//     trilinear: on a 1920 screen the bar covers 1.2 dye texels a pixel, so
//     a quarter of every pixel was the HALF-size mip, and on a 3840 screen
//     (0.6 texels a pixel) it is a bilinear stretch, which draws a diagonal
//     ribbon as a staircase of soft diamonds. `dyeCrisp` is Catmull-Rom over
//     the full-size level in five taps: it passes through the texels, so a
//     ribbon is as sharp as the solver made it, at any scale. From two
//     texels a pixel up (a small preview) the mip chain is the right answer
//     again and it hands back to it.
//   · MICRO-CONTRAST, from a tap that was already being paid for (the 1.5
//     bloom level): what a texel has over its own neighbourhood is lifted
//     by 18%, what it lacks is taken off. Crests brighten a little, the
//     haze beside a ribbon darkens a little; the average does not move.
//   · A HAIRLINE ON THE SHEEN, for a host that asks for sheen (`look.w`).
//     The reference's lobe is kept as it is; over it a tight one (the same
//     half vector, a power of 200) and a grazing term that follows the
//     steep, lit side of a ribbon. `look.w` = 0 is still no sheen at all,
//     and then the three height taps are not fetched either, which is what
//     pays for the five above.
//   · DITHER AT EVERY EXIT. See `ditherTri`.
float ign(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}
// One 8-bit level of TRIANGULAR noise (the sum of two uniform ones, which is
// what removes a step instead of moving it), fixed to the screen pixel so it
// does not crawl, the same on all three channels so it has no colour, and
// never larger than the light it is added to or than the room left above it:
// nothing stays nothing, full stays full, and a pixel under one level gets
// that much less.
vec3 ditherTri(vec3 pm) {
    float u = ign(gl_FragCoord.xy) * 2.0 - 1.0;
    float t = sign(u) * (1.0 - sqrt(1.0 - abs(u)));
    return max(pm + (t / 255.0) * min(vec3(1.0), min(pm, 1.0 - pm) * 255.0), 0.0);
}
// HALF a level, uniform: for the two exits that draw a few exact levels of
// even light (the shadow glow, the liquid sheet). A value that is already an
// 8-bit level stays that level on every pixel; a slope between two levels is
// still carried across without a step.
vec3 ditherFlat(vec3 pm) {
    float t = (ign(gl_FragCoord.xy) - 0.5) * 0.996;
    return max(pm + (t / 255.0) * min(vec3(1.0), min(pm, 1.0 - pm) * 255.0), 0.0);
}
// The dye at full resolution through a Catmull-Rom kernel, in five bilinear
// taps (the four corner lobes, under 2.2% of the weight between them, are
// dropped and the rest renormalised). `w12` is 1 + f(1-f)/2, never under 1,
// and the five weights sum to more than 0.97, so neither division can fail.
// The kernel overshoots by design; what it may not do is go under nothing.
vec3 dyeCrisp(vec2 uv) {
    vec2 tx = max(size.zw, vec2(1e-6));
    vec2 st = uv / tx;
    vec2 tc = floor(st - 0.5) + 0.5;
    vec2 f = st - tc;
    vec2 f2 = f * f, f3 = f2 * f;
    vec2 w0 = f2 - 0.5 * (f3 + f);
    vec2 w1 = 1.5 * f3 - 2.5 * f2 + 1.0;
    vec2 w3 = 0.5 * (f3 - f2);
    vec2 w12 = w1 + (1.0 - w0 - w1 - w3);
    vec2 t0 = (tc - 1.0) * tx;
    vec2 t12 = (tc + (1.0 - w0 - w1 - w3) / w12) * tx;
    vec2 t3 = (tc + 2.0) * tx;
    vec4 acc = vec4(textureLod(dye, vec2(t12.x, t0.y), 0.0).rgb, 1.0) * (w12.x * w0.y)
             + vec4(textureLod(dye, vec2(t0.x, t12.y), 0.0).rgb, 1.0) * (w0.x * w12.y)
             + vec4(textureLod(dye, t12, 0.0).rgb, 1.0) * (w12.x * w12.y)
             + vec4(textureLod(dye, vec2(t3.x, t12.y), 0.0).rgb, 1.0) * (w3.x * w12.y)
             + vec4(textureLod(dye, vec2(t12.x, t3.y), 0.0).rgb, 1.0) * (w12.x * w3.y);
    return max(acc.rgb / max(acc.a, 0.5), 0.0);
}

void main() {
    vec2 uv = qt_TexCoord0;
    // T-0086: dye texels under one screen pixel, and with it how much of the
    // full-resolution rebuild this pixel takes (all of it up to 1.25)
    vec2 perPx = fwidth(uv) / max(size.zw, vec2(1e-6));
    float crisp = 1.0 - smoothstep(1.25, 2.0, max(perPx.x, perPx.y));
    // T-0099: how much finer than its tuned grid the dye is here (exactly 1 on
    // the tuned grid and in the reference-exact mode), and the mip lift that
    // goes with it (exactly 0 then). See `dyeGrow`.
    gGrow = base.w > 0.5 ? 1.0 : dyeGrow();
    gLod = gGrow > 1.0 ? log2(gGrow) : 0.0;
    // T-0327: the shadow glow (the bar's black smoke) is made of three taps, the height here, near and over the whole
    // field. The paint in full light, `c` below, is thrown away there: eleven more taps and four powers, on every pixel.
    bool dark = shadow.x > 0.0 && liquid.x <= 0.0 && base.w <= 0.5;

#ifndef NYX_OPEN_TOP
    float fine = step(base.w, 0.5);          // (never in the reference-exact mode)
    if (dark) fine = 0.0;
    vec3 raw = texture(dye, uv).rgb;
    if (fine * crisp > 0.0) raw = mix(raw, dyeCrisp(uv), fine * crisp);
    vec3 lin = raw;
    vec3 body = pow(max(raw, 0.0), vec3(1.12));   // thin haze dies, ribbons stay
#else
    // ── THE OPEN TOP · where this fragment is, measured from the rim ─────
    // `tuv` is this fragment in the TANK — the rectangle the item used to
    // be, and still is on every host that sets no headroom ((1, 0) makes
    // `tuv` equal `uv`). `alt` is px above the bar's top edge.
    //
    // Four numbers describe what height does to fog, and every one of them
    // is neutral at `tank.w` = 0 — `rise` 0, `thin` 1, `bias` 0, `env` 1 —
    // so the shipped paths below read the same texels and multiply by one.
    //
    //   rise  0 at the rim, 1 at the top of the reach
    //   bias  a mip bias: fog DIFFUSES as it climbs, so what was a filament
    //         at the rim is a soft breath higher up. Sharp detail hanging
    //         in mid-air is what makes a fade read as a mask.
    //   thin  what survives of the wide soft terms (the bloom taps), which
    //         are blurs of the bar itself and would otherwise stand above
    //         it as an even glow — a ceiling made of light
    //   env   a last-resort envelope across the top 30% of the reach, so a
    //         plume thrown high by a beat cannot be cut by the item's edge.
    //         The field is tuned to be gone before it; it is a guarantee,
    //         not the mechanism.
    vec2 tuv = vec2(uv.x, uv.y * tank.x - tank.y);
    float alt = -tuv.y * tank.z;
    float rise = 0.0, thin = 1.0, bias = 0.0, env = 1.0;
    if (tank.w > 0.0) {
        rise = clamp(alt / max(fogA.w, 1.0), 0.0, 1.0);
        thin = (1.0 - rise) * (1.0 - rise);
        bias = fogB.x * rise;
        env = 1.0 - smoothstep(0.70, 1.0, rise);
    }

    // T-0086: never in the reference-exact mode, never for the fog (it has
    // its own renderer and its own softness, and is handed the texel it
    // always was), and less the higher the paint has climbed: `bias` is the
    // host asking for it to diffuse up there.
    float fine = (base.w > 0.5 || fogA.x > 0.0) ? 0.0 : 1.0 - clamp(bias, 0.0, 1.0);
    if (dark) fine = 0.0;
    vec3 raw = texture(dye, uv, bias).rgb;
    if (fine * crisp > 0.0) raw = mix(raw, dyeCrisp(uv), fine * crisp);
    vec3 lin = raw;                          // (the paint before it evaporates)
    float evap = 1.0;
    // EVAPORATION. Fog does not get evenly fainter with height — its
    // thinnest parts stop existing. A threshold that climbs with altitude
    // is subtracted from the density, hue kept, so a thick billow pokes
    // higher than a thin veil and the top of the fog is a ragged, moving
    // outline drawn by the fluid. A multiply would dim everything by the
    // same factor along every row, and a row is a line.
    //
    // How fast the threshold climbs is `fogLight.w` (the power of `rise`;
    // 0 = 1, a straight ramp). It is what makes the fade SLOW: under a
    // straight ramp fog loses a little of itself with every pixel it
    // climbs, from the rim on, so a bank is visibly thinner a third of the
    // way up and a wisp by two thirds. The first tuning squared it, which
    // spends almost none of the threshold low down — the fog stood at full
    // density for 50 px and then stopped, and a fog bank with a definite
    // top is the ceiling again, 50 px higher.
    if (rise > 0.0 && fogA.z > 0.0) {
        float h0 = max(raw.r, max(raw.g, raw.b));
        float ev = fogA.z * (fogLight.w > 0.0 ? pow(rise, fogLight.w) : rise);
        float k = max(1.0 - ev / max(h0, 1e-5), 0.0);
        // Smoothstepped, so there is no level at which the fog stops existing:
        // it leans out of being instead of being clipped out of it.
        evap = mix(k, k * k * (3.0 - 2.0 * k), clamp(fogR.w, 0.0, 1.0));
        raw *= evap;
    }
    vec3 body = pow(max(raw, 0.0), vec3(1.12));   // thin haze dies, ribbons stay

    // LIVING FOG — its own renderer, and it returns here, so none of the
    // paint chain below is paid for when it is on. `fogA.x` = 0 is OFF.
    if (fogA.x > 0.0 && base.w < 0.5) {
        // the same four edges and the same panel mask the paint has
        vec2 fq = tuv * (1.0 - tuv);
        if (tank.w > 0.0 && tuv.y < 0.5) fq.y = mix(fq.y, 0.25, tank.w);
        // The two ENDS keep their dimming above the rim too. Letting them go
        // was tried: the solver still has a wall at each end of the strip,
        // fog climbs it, and without the dimming that shows as a bright
        // upright line down each side of the screen.
        // `dissolve.y` (spare until now, 0 on every host that does not set
        // it) lets the two ENDS and the foot go as well. A bar that IS the
        // fog cannot thin to 18% at its ends: there is no plate under it
        // there to be the bar instead.
        float fEdge = mix(smoothstep(0.0, 0.028, fq.x) * smoothstep(0.0, 0.13, fq.y), 1.0,
                          clamp(dissolve.y, 0.0, 1.0) * step(alt, 0.0));
        vec2 fpx = uv * size.xy;
        vec2 fhalf = size.xy * 0.5;
        vec2 fd = abs(fpx - fhalf) - (fhalf - vec2(cornerRadius));
        float fMask = clamp(0.5 - (length(max(fd, vec2(0.0))) + min(max(fd.x, fd.y), 0.0) - cornerRadius), 0.0, 1.0);
        if (dissolve.x > 0.0) {
            float fu = clamp(uv.y / dissolve.x, 0.0, 1.0);
            fMask *= fu * fu * fu;
        }
        float m3 = fMask * env * (0.18 + 0.82 * fEdge) * clamp(fogA.x, 0.0, 1.0);
        // T-0086: the fog's one level of dither is added HERE, to what is
        // written, and not inside fogColor() before the mask and the opacity
        // scaled it down with the fog (a bar at 40% was getting 0.4 of a
        // level, which leaves the steps in).
        vec4 fogOut = fogColor(uv, tuv, raw, rise, thin, bias) * (m3 * qt_Opacity);
        fragColor = vec4(ditherTri(fogOut.rgb), fogOut.a);
        return;
    }
#endif

    // Three taps at the reference's weights (0.10 / 0.14 / 0.12). The audio
    // term is 1.0 whenever nothing is playing, so a silent panel is the
    // reference's bloom exactly.
    float bloomG = look.y * (1.0 + 0.45 * audio.x + 0.60 * audio.w);
    vec3 c = body;
    if (!dark) {
    vec3 nearB = textureLod(dye, uv, 1.5 + gLod).rgb;
#ifndef NYX_OPEN_TOP
    c += 0.10 * bloomG * nearB;
    c += 0.14 * bloomG * textureLod(dye, uv, 3.0 + gLod).rgb;
    c += 0.12 * bloomG * textureLod(dye, uv, 5.0 + gLod).rgb;
    // T-0086 micro-contrast: the texel against its own neighbourhood
    if (fine > 0.0) c = max(c + 0.18 * fine * (lin - nearB), 0.0);
#else
    c += 0.10 * bloomG * thin * nearB;
    c += 0.14 * bloomG * thin * textureLod(dye, uv, 3.0 + gLod).rgb;
    c += 0.12 * bloomG * thin * textureLod(dye, uv, 5.0 + gLod).rgb;
    // T-0086 micro-contrast: the texel against its own neighbourhood. It
    // thins and evaporates with the paint it belongs to.
    if (fine > 0.0) c = max(c + 0.18 * fine * thin * evap * (lin - nearB), 0.0);
#endif
    }

    // wet sheen: pseudo-normal from paint height, light drifts with time
    // T-0086: the three height taps are fetched only for a host that uses
    // them (the sheen here, the liquid sheet and the shadow glow below). With
    // all three off, which is the bar's own paint, they were three taps and a
    // lobe multiplied by nothing.
    float hC = 0.0, hX = 0.0, hY = 0.0;
    if (dark) hC = lum(texture(dye, uv, gLod).rgb);
    else if (look.w > 0.0 || liquid.x > 0.0 || shadow.x > 0.0 || base.w > 0.5) {
        // T-0099: the slope is taken over the tuned distance, from the level a
        // tuned texel is (times one and plus nothing on the tuned grid)
        hC = lum(texture(dye, uv, gLod).rgb);
        hX = lum(texture(dye, uv + vec2(size.z * (1.5 * gGrow), 0.0), gLod).rgb);
        hY = lum(texture(dye, uv + vec2(0.0, size.w * (1.5 * gGrow)), gLod).rgb);
    }
    if (!dark) {
    if (look.w > 0.0 || base.w > 0.5) {      // (the reference mode walks the reference's own path)
        vec3 n = normalize(vec3((hC - hX) * 4.5, (hC - hY) * 4.5, 1.0));
        vec3 Ld = normalize(vec3(0.4 * sin(time * 0.23), 0.55, 0.75));
        float ndh = max(dot(n, normalize(Ld + vec3(0.0, 0.0, 1.0))), 0.0);
        float spec = pow(ndh, 26.0);
        // T-0086 the hairline: a tight lobe on the same half vector, and a
        // grazing term (0 on the flat, rising with the slope) on the lit side
        float graze = clamp(1.0 - n.z, 0.0, 1.0);
        spec += fine * (0.55 * pow(ndh, 200.0) + 0.30 * graze * graze * graze * max(dot(n, Ld), 0.0));
        c += spec * look.w * smoothstep(0.05, 0.8, hC) * vec3(0.9, 0.95, 1.0);
    }

    // hot cores toward white, never toward more saturation
    float m = max(c.r, max(c.g, c.b));
    c = mix(c, vec3(m), smoothstep(1.4, 3.2, m) * 0.45);

    c = 1.0 - exp(-c * look.x);
    c = pow(c, vec3(0.90));
    float l2 = lum(c);
    c = clamp(mix(vec3(l2), c, look.z), 0.0, 1.0);
    }

    // corner-bleed: paint dims into the panel corners (the signature)
#ifndef NYX_OPEN_TOP
    vec2 q = uv * (1.0 - uv);
#else
    // Measured in the TANK, so a host with headroom dims into the same four
    // edges it always has. And the top one is the edge the open top exists
    // to remove: this term is what paints the dark band across the top of
    // the bar (the paint is down to 18% at the rim and not back to full for
    // 26 px), which hid the wall the fluid was hitting and is the "top of
    // the bar is darker" the owner reported on 08-28. `tank.w` releases the
    // top side only; the foot and both ends are untouched.
    vec2 q = tuv * (1.0 - tuv);
    if (tank.w > 0.0 && tuv.y < 0.5) q.y = mix(q.y, 0.25, tank.w);
#endif
    float edge = smoothstep(0.0, 0.028, q.x) * smoothstep(0.0, 0.13, q.y);
    c *= 0.18 + 0.82 * edge;

    if (base.w > 0.5) {                      // reference-exact output
        fragColor = vec4(base.rgb + c, 1.0);
        return;
    }

    // rounded-rect mask, 1px antialiased
    vec2 px = uv * size.xy;
    vec2 half_ = size.xy * 0.5;
    vec2 b = half_ - vec2(cornerRadius);
    vec2 d2 = abs(px - half_) - b;
    float dist = length(max(d2, vec2(0.0))) + min(max(d2.x, d2.y), 0.0) - cornerRadius;
    float mask = clamp(0.5 - dist, 0.0, 1.0);

    // ── the TOP-EDGE DISSOLVE ────────────────────────────────────────────
    // `dissolve.x` = 0 is the shipped hard edge and every host that does
    // not ask for a dissolve gets exactly the picture it got before.
    //
    // Stated precisely, because the convenient phrasing here is false: this
    // is a RUNTIME branch, not one the compiler removes — `dissolve` is a
    // uniform, so no compiler can prove it zero. What IS true is checkable,
    // and was checked: `qsb --dump` of this file against HEAD differs by
    // the uniform declaration, the block growing 160 -> 176 bytes, and
    // these four lines — in both the `330` and the `300 es` targets, and
    // in nothing else. The cost when off is one scalar compare per
    // fragment; the paint path's arithmetic is untouched.
    //
    // FOLDED INTO `mask`, DELIBERATELY, AND NOT APPLIED AT EACH RETURN.
    // There are two shell exits below — the paint path and WIP-878's
    // black-shadow path — and both already multiply by `mask`. Writing the
    // dissolve as a multiply at each exit instead would be correct today
    // and wrong the day somebody adds a third, which is exactly how a
    // treatment ends up silently absent under one setting and present
    // under another. Folding it here makes "every exit is covered" a
    // property of the structure rather than a thing to remember. It also
    // means the black-shadow path's ADDITIVE glow is removed by the same
    // term that removes the paint: at mask 0 that exit emits
    // `vec4(vec3(g)*0, 0.0)` — rgb zero AND alpha zero, no added light.
    //
    // The reference-exact path (`base.w > 0.5`) returns ABOVE this and is
    // deliberately left alone: it exists to be diffed against
    // swirl-live.html, and a dissolve the reference does not have would
    // break the one thing that mode is for.
    if (dissolve.x > 0.0) {
        // u = 0 at the top of the reach, 1 at the bar's old top edge.
        float u = clamp(uv.y / dissolve.x, 0.0, 1.0);
        // Cubic, and the exponent is the owner's brief read as arithmetic:
        // "full material at the top edge, dropping quickly through the
        // first third of the reach, then trailing to zero". One third of
        // the way up is u = 2/3, where u³ = 0.296 — dropped to under a
        // third. A linear ramp sits at 0.667 there and leaves an upper
        // terminus the eye finds; smoothstep is slower still at 0.741.
        //
        // And it reaches EXACTLY zero: u*u*u at u = 0 is 0, with no floor,
        // no epsilon and no smoothstep tail. That matters because the
        // field arriving here is NOT zero at the item's top row — the
        // corner-bleed above floors it at 0.18 — so the ramp is the only
        // thing between 18% of the paint and nothing at all.
        mask *= u * u * u;
    }
#ifdef NYX_OPEN_TOP
    // The open top's envelope, folded into `mask` for the reason the
    // dissolve above is: every exit below already multiplies by it.
    mask *= env;

    // (The living fog, when a host asks for it, has already returned: it is
    // drawn from `fogColor()` at the top of main(), before the paint chain.)
#endif

    // ── WIP-880 · black shadow. Everything above ran; none of it is shown.
    // ── TRK-3481 · LIQUID GLASS · owner 2026-08-30 ───────────────────────
    // "what if we made like a liquid glass as the swirls instead — would that
    // then use the same materials as what it's made of, and turn that into
    // the swirls but using the glass materials instead?"
    //
    // Yes, and it is the only version of this that can ever match the
    // widgets, for a reason worth stating precisely because three nights of
    // dial-turning went at it from the wrong end.
    //
    // EVERY treatment before this one is ADDITIVE LIGHT. WIP-880's shadow
    // branch below ends `vec4(vec3(g), 0.0)` — premultiplied with alpha 0,
    // which is a pure ADD over whatever the glass painted. Light laid ON the
    // material. So the bar is the widget material PLUS something, and no
    // amount of tuning makes "plus something" equal "nothing": the bar sat
    // +17 levels above a widget's ground, then +8.5, then +5.0 with the paint
    // switched off entirely, and the surplus only ever shrank.
    //
    // This branch does not add light. It modulates the MATERIAL:
    //
    //   · ALPHA IS THE LEVER. Premultiplied source-over resolves to
    //     `out = src.rgb + dst * (1 - src.a)`, so alpha is the only way this
    //     pass can DARKEN, and darkening is exactly what thick glass does.
    //     Thickness T drives alpha, so where the fluid piles up the glass
    //     reads thicker and drinks more light.
    //   · AT T = 0 THE OUTPUT IS (0,0,0,0). Not "close to the glass" —
    //     literally the glass, untouched, byte for byte. That is the whole
    //     point: the bar's background cannot differ from a widget's, because
    //     on bare ground this pass writes nothing at all. The match stops
    //     being something to tune and becomes a property of the algebra.
    //   · THE COLOUR IS THE GLASS'S OWN. `liquidPool` is handed in from
    //     Theme (the same pool family GlassEdge's bleed already uses), so
    //     thickening pools the material's colour rather than introducing a
    //     dye. No hue is invented in this shader.
    //   · THE FOLD CATCHES LIGHT. A real liquid sheet is brightest where its
    //     thickness changes fastest — a caustic, not a rim. `grad` is that
    //     rate, reusing the finite difference the sheen above already took,
    //     so it costs no extra texture fetch.
    //
    // The solver is untouched: this reads the same advected dye field every
    // other treatment reads. It is a display stage, and only a display stage.
    if (liquid.x > 0.0) {
        float hBarL = lum(textureLod(dye, uv, 20.0).rgb);
        // An ABSOLUTE floor, not merely a divide-by-zero guard. On a field
        // that has genuinely decayed away, hC/(k*hBar) is 0/0 and an epsilon
        // denominator makes it EXPLODE rather than vanish — every ratio
        // saturates and the sheet floods the bar instead of disappearing.
        if (hBarL < 1e-5) { fragColor = vec4(0.0); return; }
        float denom = shadow.z * hBarL;
        float T = clamp(hC / denom, 0.0, 1.5);

        // ── THE AMBIENT BASELINE, and the correction that needed ─────────
        // T is thickness relative to the field's MEAN, so T ~ 1 is the
        // resting haze — NOT bare ground. The bar is stirred continuously
        // (BarSeam's `ambientDye`), so dye covers all of it and there is no
        // zero-thickness region anywhere on the strip.
        //
        // The first cut read T linearly, which therefore tinted the ENTIRE
        // bar and pushed its ground to +12.19 of a widget — worse than the
        // additive treatment it was meant to replace, and plum-cast with it
        // (measured rgb 18.91, 11.76, 22.46). Said plainly because it is the
        // opposite of what this branch exists to do.
        //
        // So a stroke is thickness ABOVE the ambient mean, and the baseline
        // itself resolves to nothing. That is what makes the bar's
        // background the untouched glass: not that the dye is absent, but
        // that ordinary dye is defined as "no sheet".
        float S = smoothstep(liquid.w > 0.0 ? liquid.w : 0.95, 1.45, T);

        // thickness -> absorption
        float a = clamp(liquid.x * S, 0.0, 0.92);

        // thickness -> the material's own pooling
        vec3 tint = liquid.y * S * liquidPool.rgb;

        // the fold, where the sheet turns and catches the light. Gated on S
        // too, so the haze's own gradients cannot draw caustics on ground
        // the sheet is not on.
        float grad = length(vec2(hC - hX, hC - hY)) / denom;
        float caustic = liquid.z * smoothstep(0.25, 1.10, grad) * S;
        vec3 lip = caustic * liquidPool.rgb;

        // the corner-bleed, kept: the sheet thins into the bar's ends the
        // same way the paint always has.
        float m2 = mask * (0.18 + 0.82 * edge);

        // ── TRK-3488 · THE SHEET BENDS THE STARS ─────────────────────────
        // Glass bends what is behind it by its SURFACE SLOPE. Stars are POINT
        // sources, which is the whole reason this can work where TRK-3482
        // could not: displacing a point is instantly legible — it smears, it
        // splits, it flares where the surface focuses — whereas the smooth
        // gradient that attempt bent looked identical displaced.
        //
        // ⚠ THE DIRECTION IS NORMALISED, and that is not cosmetic. The raw
        // gradient's LENGTH carries the dye field's density, so scaling by it
        // makes the displacement depend on how much paint happens to be
        // present — thin haze barely bends, thick paint bends wildly, and the
        // amount dial then does not mean anything stable. Taking the unit
        // direction and scaling it by `refractCfg.x` in UV makes the bend a
        // property of the sheet's SHAPE, which is what optics says it is.
        //
        // DISPERSION costs two extra reads: R is sampled further along the
        // slope than B, because glass separates wavelengths. Without it the
        // refraction reads as a smear; with it, as glass.
        if (refractCfg.x > 0.0) {
            vec2 g2 = vec2(hC - hX, hC - hY);
            vec2 dir = g2 / max(length(g2), 1e-7);
            float bend = smoothstep(0.0, 0.35, length(g2) / denom);
            vec2 off = dir * bend * refractCfg.x * vec2(1.0, refractCfg.z);
            vec2 dsp = off * refractCfg.y;
            // ⚠ INSET. Without it the displaced sample walks off the plate at
            // the frame edges, clamps, and paints bright noisy bands down the
            // left and right of the bar — visible in the 01:56 capture.
            vec2 base2 = vec2((uv.x - 0.5) * 0.94 + 0.5, uv.y * refractCfg.z);
            vec3 refr;
            refr.r = texture(bg, clamp(base2 + off + dsp, vec2(0.001), vec2(0.999))).r;
            refr.g = texture(bg, clamp(base2 + off,       vec2(0.001), vec2(0.999))).g;
            refr.b = texture(bg, clamp(base2 + off - dsp, vec2(0.001), vec2(0.999))).b;

            // The sheet REPLACES the straight copy the sky painted beneath —
            // both together would composite bent over straight and read as a
            // double exposure rather than depth. Outside the sheet S is 0 and
            // this writes nothing, so the bar is the untouched sky there.
            vec3 col = refr * (1.0 - a) + tint + lip;
            float cov = clamp(S, 0.0, 1.0) * m2;
            fragColor = vec4(ditherFlat(col * cov * qt_Opacity), cov * qt_Opacity);
            return;
        }

        fragColor = vec4(ditherFlat((tint + lip) * m2 * qt_Opacity), a * m2 * qt_Opacity);
        return;
    }

    if (shadow.x > 0.0) {
        // `hC` is already `lum(texture(dye, uv).rgb)` — the study's own `h`,
        // computed above for the sheen, so the default path pays nothing for
        // it. `hBar` is that same luminance averaged over the whole field by
        // the mip chain; the floor keeps a fully-decayed field (h and hBar
        // both → 0) resolving to T = 0, i.e. NO paint and an even glow,
        // which is the truthful picture of an empty field rather than NaN.
        float hBar = lum(textureLod(dye, uv, 20.0).rgb);
        float T = clamp(hC / max(shadow.z * hBar, 1e-6), 0.0, 1.5);
        float g = (shadow.x / 255.0) * clamp(1.0 - shadow.y * T, 0.0, 1.0);
        // TRK-3466 (owner, live: "a real thin line of glow that flows
        // through it") — a lit filament INSIDE the black paint, drawn on
        // the T~0.6 ISOLINE of the same thickness field the occluder
        // reads, so it rides the strokes as they advect. `shadow.w` is its
        // strength in 8-bit levels; 0 (every non-bar surface) leaves this
        // branch byte-identical to the shipped treatment. core^2 thins the
        // band to a line.
        // TRK-3497 — the contour light is accumulated SEPARATELY from the
        // base glow, because only the contours get colour. Tinting the whole
        // output would wash the bar; tinting the filigree makes the lines
        // themselves glow while the ground stays the material's own dark.
        float contour = 0.0;
        float contour2 = 0.0;                // T-0185: the second contour, when it has a colour of its own
        if (shadow.w > 0.0) {
            float core = 1.0 - smoothstep(0.0, 0.22, abs(T - 0.6));
            contour += (shadow.w / 255.0) * core * core;
        }
        // ── TRK-3476 · THE SECOND CONTOUR · owner 2026-08-30 ─────────────
        // "the swirl doesn't read as swirling enough — more visible motion
        // and turbulence, not a static tint or wash."
        //
        // WHY THE WASH READING HAPPENS, stated as the mechanism rather than
        // as a preference, because it decides what the fix has to be. In
        // this branch the paint is shown by OCCLUSION: `g` is a monotonic
        // function of the thickness T and of nothing else. A monotonic map
        // from thickness to darkness cannot distinguish a vortex from a
        // smooth blob of the same thickness profile — both integrate to the
        // same soft gradient. The solver underneath IS producing spirals
        // (vorticity confinement, `swirl_vorticity.frag`); the display stage
        // is throwing their structure away. So the honest fix is not more
        // force, more curl or more dye — those change a field that is
        // already right — it is to make the display SHOW the structure the
        // field already has.
        //
        // What shows structure in a scalar field is a CONTOUR. `shadow.w`
        // above is already exactly that: one isoline at T = 0.6, and it is
        // the single most legible thing on the bar. One contour, though, is
        // one outline — it traces a stroke's edge and reads as a rim. Folded
        // paint reads as folded because you see SEVERAL nested edges across
        // the fold, which is what banding a ribbon into contours gives you.
        //
        // So: a second isoline, at its own T and its own width, riding the
        // same advected thickness field as the first. Same technique, one
        // more band of it — not a noise layer, not a second flow field, and
        // nothing that could animate independently of the fluid. Because it
        // reads the T already computed above it costs no texture fetch: four
        // ALU ops and one compare per fragment.
        //
        // `core*core*core` and not `core*core`: the cube is the narrower
        // profile, so this contour reads as a LINE inside the stroke while
        // `shadow.w`'s square stays the broader lit band. Two contours of
        // the same width would read as one thick one.
        if (filament.x > 0.0) {
            float core2 = 1.0 - smoothstep(0.0, filament.z, abs(T - filament.y));
            float line2 = (filament.x / 255.0) * core2 * core2 * core2;
            if (contourTint2.w > 0.0) contour2 = line2; else contour += line2;
        }
        contour *= 0.18 + 0.82 * edge;       // contours die into the ends too
        g *= 0.18 + 0.82 * edge;             // the corner-bleed, kept: the
                                             // glow dies into the panel ends
                                             // exactly where the paint does
        // TRK-3466 (owner: "the bar's background looks different than the
        // widgets") — the even wash was lifting the whole bar above the
        // widget band. The glow now LIVES WITH THE PAINT: a wide-mip local
        // density gates it, so empty ground falls to 10% (back inside the
        // widget material's own darkness) and each swirl carries its own
        // halo of light for the black to cut through.
        float localD = lum(textureLod(dye, uv, 5.0 + gLod).rgb);
        float halo = clamp(localD / max(shadow.z * hBar * 0.30, 1e-6), 0.0, 1.0);
        // TRK-3475: floor 0.10 -> 0.88. At 0.10 the ground collapsed to a
        // tenth of the wash whenever the music paused and the dye field
        // decayed — the dull<->correct flip the owner watched for a night.
        // At 0.88 the ground holds still and the halo breathes its 12%
        // with the strokes. Everything else in this branch is his tuned
        // 4cfda079. ⚠ shader edits render only after a shell RESTART —
        // reloads never flush compiled pipelines (the 08-29 lesson).
        // ── TRK-3478 · THE FLOOR IS THE BACKGROUND · owner 2026-08-30 ──
        // "the bottom bar, the background or the layers don't look like that
        // of the widgets."
        //
        // Measured, swirl fully off (Swirl.opacity 0 — note that zeroing
        // `shadow.x` does NOT turn the paint off, it drops through to the
        // COLOUR path): the bar's GLASS ground is 5.63 against a widget's
        // 2.94, +2.69 levels. The glass matches. With the paint on, mid-bar
        // ground measures 21–26. So what separates the bar from the widgets
        // is this line: a floor of 0.88 puts 88% of the glow on ground that
        // has NO paint on it, an even wash ~21 levels bright that no widget
        // carries.
        //
        // The floor was raised to 0.88 by TRK-3475 for a real reason — at
        // 0.10 the whole ground tracked the dye and the owner watched it
        // flip dull<->correct with the music. What has changed since is
        // that the swirl's visibility no longer DEPENDS on this wash: the
        // two contours above (`shadow.w` and `filament.x`) are gated on T,
        // so they light the paint and leave bare ground alone. The glow can
        // therefore come down and the floor with it, and the strokes still
        // read — which is the only reason this is safe to move now and was
        // not before.
        //
        // 0 keeps 0.88 exactly, so every surface that does not set it is
        // byte-identical.
        float haloFloor = filament.w > 0.0 ? filament.w : 0.88;
        g *= haloFloor + (1.0 - haloFloor) * halo;
        // ALPHA 0, ON PURPOSE. Premultiplied source-over with a = 0 is a pure
        // ADD: the glass under the bar is untouched and this lays one faint
        // even light over it, which is the thing the paint is blocking. Any
        // alpha above 0 would make the swirl COVER the glass instead, and the
        // treatment would stop being an occlusion.
        // Base glow stays neutral; the contours carry the colour. At
        // contourTint.w = 0 this is exactly vec3(g + contour), i.e. the
        // shipped monochrome swirl, so silence is byte-for-byte unchanged.
        vec3 lit = vec3(g) + mix(vec3(contour),
                                 contourTint.rgb * contour * 1.35,
                                 clamp(contourTint.w, 0.0, 1.0));
        // T-0185: the second contour in its own colour, dying into the ends
        // as the first does. Not taken at contourTint2.w = 0.
        if (contourTint2.w > 0.0)
            lit += contourTint2.rgb * (contour2 * (0.18 + 0.82 * edge) * 1.35 * clamp(contourTint2.w, 0.0, 1.0));
        // T-0086: half a level of dither. `g` on bare glass is an exact 8-bit
        // level and stays one on every pixel; the slope the paint casts into
        // it no longer lands in steps.
        fragColor = vec4(ditherFlat(lit * mask * qt_Opacity), 0.0);
        return;
    }

    // Alpha blends toward the channel MAX, not luminance: lum() weights blue at
    // 0.114, so a deep violet ribbon at full strength was handed an alpha of
    // ~0.2 and simply did not appear. Grounds still go to zero, so black stays
    // black.
    float vis = max(c.r, max(c.g, c.b));
    float a = clamp(mix(lum(c), vis, 0.75) * 1.75, 0.0, 0.88);
    // T-0086: one level of triangular dither on what is written (the paint
    // is a slow ramp through a few dozen levels under a layer drawn at 40%)
    fragColor = vec4(ditherTri(c * mask * qt_Opacity), a * mask * qt_Opacity);
}
