#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus — LIVING SPACE. 2026-11-12.
// The galaxy wallpaper, alive on its own. Unlike starlight-add/-veil/-deep
// (which only ADD light over a still picture) this pass DRAWS the picture, so
// the picture itself can move:
//   flow    the gas drifts along a slowly evolving curl-noise field, only
//           where the picture has gas — dark sky and its stars stay put
//   spin    the spiral turns in its own tilted plane with a flat rotation
//           curve (inner arms lap the outer ones, like a real disc)
//   core    the nucleus breathes: several slow incommensurate rhythms plus a
//           faint fast shimmer, and knots of light flicker along the arms
//   show    light travels through the gas from inside — waves of magenta,
//           violet and blue-cyan
//   storm   lightning inside the clouds: ragged sheets, re-strikes, afterglow
//   under   stars buried in the clouds: slow pools of light that swell and
//           fade beneath the gas, each on its own rhythm
//   depth   far dust · the Headliner field (`source`, the one star shader) ·
//           near stars with colour and spikes · two drifting wisp layers ·
//           stars fade behind bright gas
//   shift   every layer moves a different amount — by itself on a slow
//           wander, and further with the pointer (uMouse)
//   streak  a rare shooting star
// The pointer is NOT needed for any of this (uMouse.z is its weight; 0 = ignored).
// Motion uses a two-phase flow map: two copies of the picture, each displaced
// along the velocity field for one period and cross-faded as it resets, so the
// drift is continuous and the picture never winds up or tears.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uTime;
    vec4 uRes;     // x,y surface size in px
    vec4 uMouse;   // x,y pointer 0..1 (0.5 = centre) · z pointer weight (0 = the scene moves by itself only)
    vec4 uFade;    // x fade start · y fade end (gas brightness) · z streak · w self-driven camera + polish (0 = still picture)
    vec4 uMix;     // x wisps · y dust · z near stars · w parallax in px
    vec4 uGal;     // x,y galaxy centre (0..1) · z tilt (rad) · w minor/major ratio
    vec4 uGal2;    // x disc radius (fraction of height) · y spin px/s · z core pulse · w gas flow px/s
    vec4 uBig;     // x built big stars on/off · y sharpen amount · z light show in the gas · w how often the storm strikes (1 = about one every 8 s)
};
layout(binding = 1) uniform sampler2D source;     // Headliner star field
layout(binding = 2) uniform sampler2D wall;       // small soft copy of the picture
layout(binding = 3) uniform sampler2D wallFull;   // the picture

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i), b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0)), d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
float fbm(vec2 p) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = p * 2.03 + vec2(17.1, 9.2); a *= 0.5; }
    return s;
}
float fbm3(vec2 p) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < 3; i++) { s += a * vnoise(p); p = p * 2.03 + vec2(17.1, 9.2); a *= 0.5; }
    return s;
}

vec3 starLayer(vec2 px, float cell, float prob, float size, float seed, float tw, float spike) {
    vec2 g = px / cell;
    vec2 id = floor(g);
    vec2 f = fract(g);
    if (hash21(id + seed) > prob) return vec3(0.0);
    vec2 c = vec2(hash21(id + seed + 3.1), hash21(id + seed + 7.7)) * 0.5 + 0.25;
    vec2 dv = (f - c) * cell;
    float d = length(dv);
    float m = hash21(id + seed + 11.3);
    float bright = spike > 0.0 ? 0.35 + 0.65 * m * m : pow(m, 6.0) + 0.10;
    float r = size * (0.7 + 0.5 * bright);
    float core = smoothstep(r, 0.0, d) * (0.35 + bright);
    float glow = 0.0;
    if (spike > 0.0) {
        glow = bright * exp(-d * d / (r * r * 5.0)) * 0.40;
        float len = 5.0 + 16.0 * bright;
        float sx = exp(-abs(dv.x) / len) * exp(-dv.y * dv.y * 2.2);
        float sy = exp(-abs(dv.y) / len) * exp(-dv.x * dv.x * 2.2);
        glow += (sx + sy) * bright * bright * 0.55 * spike;
    }
    float t = hash21(id + seed + 19.0);
    float twk = 1.0 - tw * vnoise(vec2(uTime * (0.25 + 0.55 * t), t * 53.0));
    float k = hash21(id + seed + 23.0);
    vec3 col = vec3(1.0);
    if (k < 0.28) col = mix(vec3(1.0), vec3(1.0, 0.78, 0.58), 1.0 - k / 0.28);
    else if (k > 0.66) col = mix(vec3(1.0), vec3(0.66, 0.79, 1.0), (k - 0.66) / 0.34);
    return col * (core + glow) * twk;
}

// ── THE BIG STARS, BUILT ─────────────────────────────────────────────────────
// The large cross-spiked stars painted into suxyn-nebula-veil.png, rebuilt as
// layers of light and drawn EXACTLY over the painted ones, in the picture's own
// coordinates (so they travel with it): a white-hot core, a coloured bloom, a
// wide soft atmosphere, diffraction spikes whose red reaches a little further
// than their blue (the glass), a faint diagonal pair on the largest, and a thin
// ring — all of it scintillating. Lifting the painted stars OUT of the picture
// first was tried and left a soft patch where each had been; drawing over them
// leaves nothing to find. x,y are px in the 1920x1200 picture · z size · w a
// per-star phase.
const int NBIG = 22;
const vec4 BIG[NBIG] = vec4[NBIG](
    vec4(217.0, 801.0, 1.35, 0.088),
    vec4(111.0, 307.0, 1.12, 0.872),
    vec4(349.0, 109.0, 1.12, 0.320),
    vec4(1129.0, 860.0, 1.29, 0.242),
    vec4(107.0, 485.0, 1.06, 0.396),
    vec4(1363.0, 731.0, 0.88, 0.576),
    vec4(1405.0, 1129.0, 0.88, 0.568),
    vec4(1037.0, 147.0, 0.88, 0.020),
    vec4(1497.0, 1066.0, 1.60, 0.358),
    vec4(510.0, 67.0, 0.76, 0.774),
    vec4(333.0, 267.0, 1.24, 0.788),
    vec4(1912.0, 151.0, 0.71, 0.298),
    vec4(328.0, 969.0, 0.82, 0.862),
    vec4(245.0, 3.0, 1.24, 0.556),
    vec4(65.0, 1091.0, 0.82, 0.932),
    vec4(1785.0, 625.0, 0.82, 0.880),
    vec4(105.0, 589.0, 0.76, 0.888),
    vec4(1175.0, 428.0, 1.00, 0.646),
    vec4(1676.0, 1133.0, 0.71, 0.574),
    vec4(1459.0, 1093.0, 0.71, 0.188),
    vec4(17.0, 238.0, 0.82, 0.422),
    vec4(1183.0, 431.0, 1.00, 0.736)
);
const vec3 BIGCOL[NBIG] = vec3[NBIG](
    vec3(0.647, 0.391, 1.000),
    vec3(1.000, 0.534, 0.976),
    vec3(0.527, 0.403, 1.000),
    vec3(1.000, 0.507, 0.968),
    vec3(0.528, 0.359, 1.000),
    vec3(0.565, 0.398, 1.000),
    vec3(1.000, 0.337, 0.813),
    vec3(0.803, 0.351, 1.000),
    vec3(1.000, 0.444, 0.953),
    vec3(0.518, 0.416, 1.000),
    vec3(0.809, 0.488, 1.000),
    vec3(0.381, 0.354, 1.000),
    vec3(0.523, 0.326, 1.000),
    vec3(1.000, 0.301, 0.799),
    vec3(0.456, 0.361, 1.000),
    vec3(0.561, 0.364, 1.000),
    vec3(0.620, 0.364, 1.000),
    vec3(1.000, 0.387, 0.957),
    vec3(0.931, 0.510, 1.000),
    vec3(1.000, 0.337, 0.822),
    vec3(0.774, 0.391, 1.000),
    vec3(1.000, 0.334, 0.951)
);
vec3 bigStars(vec2 px, vec2 shift) {
    vec2 sc = uRes.xy / vec2(1920.0, 1200.0);
    vec3 acc = vec3(0.0);
    for (int i = 0; i < NBIG; i++) {
        vec4 b = BIG[i];
        vec2 p = (px - (b.xy * sc + shift)) / sc.y;
        float s = b.z;
        if (dot(p, p) > 22500.0 * s * s) continue;
        float d = length(p);
        float h = b.w;
        float sci = 1.0 + 0.10 * sin(uTime * (1.3 + 2.0 * h) + h * 31.0)
                        + 0.05 * sin(uTime * (4.1 + 3.0 * h) + h * 57.0);
        float sci2 = 1.0 + 0.16 * sin(uTime * (0.7 + 1.1 * h) + h * 13.0);
        vec3 c = BIGCOL[i];
        float core = exp(-d * d / (2.6 * s * s)) * 1.7;
        float bloom = exp(-d * d / (46.0 * s * s)) * 0.55;
        float atmo = exp(-d / (24.0 * s)) * 0.085;
        float ring = exp(-(d - 9.5 * s) * (d - 9.5 * s) / 2.4) * 0.05;
        // spikes: thin, long, chromatic
        // The reach is a FINITE length: the arm follows exp(-(x/len)^1.7), so
        // it is bright near the star and is gone a little past `len`, the way
        // the painted ones were (20-40 px) — a plain exp() left a faint line
        // right across the sky.
        vec3 len = vec3(1.13, 1.0, 0.88) * 17.0 * s * sci2;
        float thin = 1.0 / (0.50 + 0.22 * s);
        vec3 xArm = exp(-pow(vec3(abs(p.x)) / len, vec3(1.7))) * exp(-p.y * p.y * thin);
        vec3 yArm = exp(-pow(vec3(abs(p.y)) / len, vec3(1.7))) * exp(-p.x * p.x * thin);
        vec3 spikes = (xArm + yArm) * 0.80;
        if (s > 1.0) {
            vec2 r = vec2(p.x + p.y, p.x - p.y) * 0.7071;
            vec3 l2 = len * 0.42;
            spikes += (exp(-pow(vec3(abs(r.x)) / l2, vec3(1.7))) * exp(-r.y * r.y * thin * 1.6)
                     + exp(-pow(vec3(abs(r.y)) / l2, vec3(1.7))) * exp(-r.x * r.x * thin * 1.6)) * 0.20;
        }
        acc += (vec3(1.0) * core + c * (bloom + atmo + ring)
                + spikes * mix(vec3(1.0), c, 0.45)) * sci;
    }
    return acc;
}

float streak(vec2 px) {
    const float PERIOD = 41.0;
    float slot = floor(uTime / PERIOD);
    float ph = uTime - slot * PERIOD;
    if (ph > 1.1) return 0.0;
    vec2 a = vec2(hash21(vec2(slot, 1.7)), hash21(vec2(slot, 5.3)) * 0.55) * uRes.xy;
    float ang = mix(0.35, 0.95, hash21(vec2(slot, 9.1)));
    vec2 dir = vec2(cos(ang), sin(ang));
    float len = 0.34 * uRes.y;
    float head = ph / 1.1;
    vec2 p0 = a + dir * len * max(0.0, head - 0.35);
    vec2 p1 = a + dir * len * head;
    vec2 pa = px - p0, ba = p1 - p0;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-3), 0.0, 1.0);
    float d = length(pa - ba * h);
    return exp(-d * d / 2.2) * h * sin(3.14159 * head) * 0.9;
}

// Where a layer at `depth` sits this frame. Two self-driven camera moves and
// nothing else: `pan` slides near layers further than far ones, and `push`
// (a very slow dolly) scales near layers more than far ones about the centre.
// Together they are the parallax — no pointer involved.
vec2 layerPx(vec2 px, float depth, vec2 pan, float push) {
    vec2 c = uRes.xy * 0.5;
    return (px - c) * (1.0 - depth * 0.011 * push) + c + pan * depth;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 px = uv * uRes.xy;
    float t = uTime;

    // ── the camera, by itself ────────────────────────────────────────────
    // slow enough that you notice it has moved, not that it is moving
    vec2 wander = (vec2(vnoise(vec2(t * 0.011, 1.7)), vnoise(vec2(t * 0.009, 8.3))) - 0.5) * 2.0
                + (vec2(vnoise(vec2(t * 0.031, 4.1)), vnoise(vec2(t * 0.027, 6.9))) - 0.5) * 0.5;
    vec2 pan = (wander * uFade.w + (uMouse.xy - 0.5) * uMouse.z) * uMix.w;
    float push = vnoise(vec2(t * 0.012, 2.9)) * uFade.w;

    // picture depth 0.45 · everything about the picture is read at this point
    vec2 pic = layerPx(px, 0.45, pan, push) + (uRes.xy * 0.5 - px) * 0.012 * uFade.w;
    vec2 puv = pic / uRes.xy;

    vec3 lowc = texture(wall, puv).rgb;
    float lumLow = dot(lowc, LUMA);
    float gasMask = smoothstep(0.03, 0.22, lumLow);

    // ── velocity field, px per second ────────────────────────────────────
    vec2 q = pic / uRes.y * 2.6 + vec2(t * 0.010, -t * 0.006);
    const float E = 0.02;
    float n0 = fbm3(q), nx = fbm3(q + vec2(E, 0.0)), ny = fbm3(q + vec2(0.0, E));
    vec2 vgas = vec2(ny - n0, -(nx - n0)) / E * 0.55 * uGal2.w * gasMask;

    vec2 gp = pic - uGal.xy * uRes.xy;
    vec2 A = vec2(cos(uGal.z), sin(uGal.z));
    vec2 B = vec2(-A.y, A.x);
    vec2 d = vec2(dot(gp, A), dot(gp, B) / uGal.w);
    float r = length(d);
    float R = uGal2.x * uRes.y;
    float gm = smoothstep(R, R * 0.45, r);
    vec2 tang = vec2(-d.y, d.x) / max(r, 1.0);
    vec2 vq = tang * uGal2.y * (r / (r + 50.0)) * gm;      // flat rotation curve
    vec2 vgal = A * vq.x + B * (vq.y * uGal.w);
    vec2 v = vgas * (1.0 - 0.75 * gm) + vgal;

    // ── the picture, flowing (two-phase flow map) ────────────────────────
    // A shorter period (smaller displacement) and a blend that HOLDS each copy
    // for most of its life: the two copies are only on screen together for the
    // brief hand-over, so the arms are not a double exposure. Then local
    // contrast is put back against the soft copy, in the gas only.
    const float P = 11.0;
    float ph0 = fract(t / P), ph1 = fract(t / P + 0.5);
    vec2 u0 = (pic - v * (ph0 - 0.5) * P) / uRes.xy;
    vec2 u1 = (pic - v * (ph1 - 0.5) * P) / uRes.xy;
    float bl = smoothstep(0.20, 0.80, abs(2.0 * ph0 - 1.0));
    vec3 w = mix(texture(wallFull, u0).rgb, texture(wallFull, u1).rgb, bl);
    // The camera drift draws the picture at fractional pixel positions, and
    // bilinear filtering there costs fine detail (measured: ~18% of the edge
    // contrast). Put it back with a one-pixel unsharp mask on the copy that
    // is currently showing, then a wider "clarity" lift against the soft copy
    // in the gas.
    vec2 us = bl < 0.5 ? u0 : u1;
    vec2 e1 = 1.0 / uRes.xy;
    vec3 nb = (texture(wallFull, us + vec2(e1.x, 0.0)).rgb + texture(wallFull, us - vec2(e1.x, 0.0)).rgb
             + texture(wallFull, us + vec2(0.0, e1.y)).rgb + texture(wallFull, us - vec2(0.0, e1.y)).rgb) * 0.25;
    w = max(w + (w - nb) * uBig.y * uFade.w, 0.0);
    vec3 soft = texture(wall, mix(u0, u1, bl)).rgb;
    w = max(w + (w - soft) * 0.30 * gasMask * uFade.w, 0.0);
    // the small stars PAINTED into the picture twinkle too: whatever stands
    // above the soft copy is a point of light, and a slow drifting noise
    // swells and dims it — everywhere, including through the gas
    float tws = vnoise(pic / 5.0 + vec2(t * 0.21, -t * 0.17));
    w += max(w - soft - 0.05, 0.0) * (tws - 0.5) * 1.15 * uFade.w;

    // ── BACKLIGHT ────────────────────────────────────────────────────────
    // Every light below is INSIDE or BEHIND the gas, so it is applied the way
    // backlight behaves and not as "the picture, brighter":
    //   haze   the soft copy of the picture stands for the thin, diffuse gas —
    //          that is what glows, and it glows softly (light under the cloud)
    //   thin   where the sharp picture is darker than its surroundings there
    //          is thick cloud in FRONT of the light: it stays dark and becomes
    //          a silhouette against the glow. Where it is brighter (a ridge
    //          seen edge-on) it catches a rim of light.
    float baseL = dot(w, LUMA);
    float softL = dot(soft, LUMA);
    float thin = clamp(baseL / (softL + 0.02), 0.12, 1.30);
    vec3 haze = soft * (0.55 + 0.45 * thin);

    // ── FORM ─────────────────────────────────────────────────────────────
    // The gas has shape, so a light must fall on it from somewhere. Treat the
    // soft copy's brightness as the cloud's relief and take its slope: `nrm`
    // tilts toward whatever a billow faces. Each light below then brightens
    // the side of a billow that faces it and leaves the far side in shade —
    // the one cue that turns a lit picture into lit cloud.
    vec2 tx = vec2(1.6 / 480.0, 1.6 / 300.0);
    float hL = dot(texture(wall, puv - vec2(tx.x, 0.0)).rgb, LUMA);
    float hR = dot(texture(wall, puv + vec2(tx.x, 0.0)).rgb, LUMA);
    float hD = dot(texture(wall, puv - vec2(0.0, tx.y)).rgb, LUMA);
    float hU = dot(texture(wall, puv + vec2(0.0, tx.y)).rgb, LUMA);
    vec2 nrm = -vec2(hR - hL, hU - hD) * 11.0;

    // ── THE LIGHT SHOW: the gas glows from inside ────────────────────────
    // Emission nebulae are lit from within. Two fields of light travel through
    // the gas at different scales and speeds; where one passes, the structure
    // brightens and a soft glow (from the blurred copy, so it reads as light
    // UNDER the filaments) wells up, and between them the gas falls back a
    // little, which is what makes it look like light and not a brighter
    // picture. A third, slower field chooses the colour passing through:
    // magenta, violet or blue-cyan, always leaning on the gas's own hue.
    float show = uBig.z;
    vec2 ql = pic / uRes.y;
    float l1 = fbm3(ql * 1.5 + vec2(t * 0.019, -t * 0.011));
    float l2 = fbm3(ql * 3.4 + vec2(-t * 0.027, t * 0.017) + l1 * 1.3);
    float wave = smoothstep(0.38, 0.72, l1) * 0.6 + smoothstep(0.45, 0.80, l2) * 0.4;
    float sel = fbm3(ql * 0.9 + vec2(t * 0.013, 7.3));
    vec3 accent = sel < 0.48 ? mix(vec3(1.0, 0.32, 0.82), vec3(0.56, 0.40, 1.0), sel / 0.48)
                             : mix(vec3(0.56, 0.40, 1.0), vec3(0.30, 0.82, 1.0), (sel - 0.48) / 0.52);
    vec3 own = clamp(lowc / (lumLow + 0.05), 0.0, 2.4) * 0.5;
    // The colour of an emission nebula is the colour of its gas; the accent
    // only leans it, it never repaints it.
    vec3 lit = mix(own, accent, 0.20);
    // the wave arrives from one side of each billow (its own gradient)
    float waveRel = clamp(1.0 + dot(nrm, normalize(vec2(l1 - 0.5, l2 - 0.5) + 1e-3)) * 0.8, 0.45, 1.7);
    w *= 1.0 + (wave - 0.36) * 0.22 * gasMask * show;
    w += (lit * (0.06 + softL) * 0.30 * thin + haze * 0.24) * wave * waveRel * gasMask * show;
    // ── LIGHTS UNDER THE GAS ─────────────────────────────────────────────
    // Stars buried in the clouds. You do not see the star, you see what it
    // does to the gas over it: a soft pool of light that scatters outward in
    // the gas's own colour and picks out the filaments above it, swelling and
    // fading on a slow rhythm of its own (several seconds), each one out of
    // step with the rest — here and there, never all at once. 3x3 cells are
    // visited so a pool is never cut off at a cell edge.
    vec3 under = vec3(0.0);
    float underLit = 0.0;
    vec2 underDir = vec2(0.0);
    vec2 ucell = floor(pic / 120.0);
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 id = ucell + vec2(float(i), float(j));
            if (hash21(id + 41.0) > 0.52) continue;
            vec2 c = (id + 0.15 + 0.70 * vec2(hash21(id + 43.3), hash21(id + 47.9))) * 120.0;
            float dd = length(pic - c);
            float ph = hash21(id + 53.0);
            // irregular, not a sine: each light follows its own slow noise
            float slow = smoothstep(0.30, 0.85, vnoise(vec2(t * (0.07 + 0.06 * ph), ph * 91.0)));
            float tw = slow * (0.85 + 0.15 * vnoise(vec2(t * 0.6, ph * 17.0)));
            float size = 0.6 + 0.9 * hash21(id + 59.0);
            float pool = exp(-dd * dd / (900.0 * size * size));
            float reach = exp(-dd / (46.0 * size));
            float pin = exp(-dd * dd / 3.0);
            float k = hash21(id + 61.0);
            vec3 lc = k < 0.40 ? vec3(1.0, 0.72, 0.92)
                    : (k < 0.75 ? vec3(0.74, 0.70, 1.0) : vec3(0.62, 0.90, 1.0));
            under += lc * (pool * 0.55 + reach * 0.16 + pin * 0.45) * tw;
            underLit += (pool * 0.7 + reach * 0.3) * tw;
            underDir += (c - pic) / (dd + 6.0) * (pool * 0.7 + reach * 0.3) * tw;
        }
    }
    float inGas = smoothstep(0.05, 0.26, lumLow);
    float underRel = clamp(1.0 + dot(nrm, underDir / (underLit + 0.02)) * 1.1, 0.35, 1.9);
    w *= 1.0 + underLit * 0.25 * inGas * show;
    w += (under * mix(vec3(1.0), own * 1.6, 0.55) * 0.42 * thin + haze * underLit * 0.75) * underRel * inGas * show;

    // ── THE SPIRAL TURNS, IN LIGHT ───────────────────────────────────────
    // Sliding the sharp picture far enough to SEE it turn costs its sharpness
    // (two displaced copies on screen at once), so the picture itself only
    // drifts by about a pixel, and the turning is carried by light instead:
    // lanes of brightness in the disc's own plane, sheared by a flat rotation
    // curve (inner lanes lap the outer ones). The lanes are a SMOOTH field, so
    // the same two-phase trick that blurred the picture is invisible here.
    const float P2 = 70.0;
    float qa = fract(t / P2), qb = fract(t / P2 + 0.5);
    float om = uGal.w > 0.0 ? 0.050 * 60.0 / (r + 60.0) : 0.0;     // rad/s
    float a0 = om * (qa - 0.5) * P2, a1 = om * (qb - 0.5) * P2;
    vec2 d0 = vec2(d.x * cos(a0) - d.y * sin(a0), d.x * sin(a0) + d.y * cos(a0));
    vec2 d1 = vec2(d.x * cos(a1) - d.y * sin(a1), d.x * sin(a1) + d.y * cos(a1));
    float lanes = mix(fbm3(d0 / 80.0 + 3.7), fbm3(d1 / 80.0 + 3.7), abs(2.0 * qa - 1.0));
    w *= 1.0 + (lanes - 0.5) * 0.60 * gm * show;
    w += vec3(1.0, 0.80, 0.96) * (0.05 + lumLow) * max(lanes - 0.52, 0.0) * 0.50 * gm * show;

    // ── THE STORM UNDER THE CLOUDS ───────────────────────────────────────
    // Lightning INSIDE cloud, the way it looks from above: you never see a
    // bolt, you see the cloud lit from within.
    //   shape   not a disc — the distance to the strike is warped by noise, so
    //           the sheet of light is ragged and follows the cloud
    //   time    a strike is a burst: a hard first flash, then two to four
    //           re-strikes inside half a second, each weaker, then an
    //           afterglow that takes a second or so to die
    //   reveal  the light does not sit on top of the cloud, it MULTIPLIES the
    //           structure already there (thin gas flares, thick gas stays a
    //           silhouette), with only a small hot heart added at the source
    //   where   only under gas; every cell keeps its own irregular schedule,
    //           so it is here and there and never the whole sky at once
    vec2 wv = (vec2(vnoise(pic / 85.0 + 3.1), vnoise(pic / 85.0 + 9.7)) - 0.5) * 120.0
            + (vec2(vnoise(pic / 23.0 + 5.3), vnoise(pic / 23.0 + 1.9)) - 0.5) * 34.0;
    vec2 scell = floor(pic / 260.0);
    float stormLit = 0.0;
    vec3 stormAdd = vec3(0.0);
    vec2 stormDir = vec2(0.0);
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 id = scell + vec2(float(i), float(j));
            float per = 7.0 + 6.0 * hash21(id + 71.0);            // seconds between chances
            float st = t / per + hash21(id + 73.0) * 9.0;
            float slot = floor(st);
            // RARE: about one strike every eight seconds over the whole sky, so
            // each one is an event. (uBig.w scales how often; 1.0 = this rate.)
            if (hash21(id + slot * 1.37 + 79.0) > 0.07 * uBig.w) continue;
            float age = (fract(st) - 0.08 - 0.5 * hash21(id + slot * 2.11)) * per;   // s since the strike
            if (age < 0.0 || age > 3.0) continue;
            float j1 = 0.07 + 0.06 * hash21(id + slot * 3.3);
            float j2 = j1 + 0.09 + 0.10 * hash21(id + slot * 4.7);
            float j3 = j2 + 0.12 + 0.16 * hash21(id + slot * 5.9);
            float env = exp(-age * 15.0)
                      + 0.70 * step(j1, age) * exp(-(age - j1) * 17.0)
                      + 0.50 * step(j2, age) * exp(-(age - j2) * 13.0)
                      + 0.32 * step(j3, age) * exp(-(age - j3) * 10.0)
                      + 0.16 * exp(-age * 2.1);                    // afterglow
            vec2 c = (id + 0.2 + 0.6 * vec2(hash21(id + slot * 6.1 + 83.0),
                                            hash21(id + slot * 7.3 + 89.0))) * 260.0;
            float rad = 70.0 + 80.0 * hash21(id + slot * 8.9);
            float dd = length(pic - c + wv);
            float sheet = exp(-dd * dd / (rad * rad));
            float heart = exp(-dd * dd / (rad * rad * 0.05));
            // the light a strike throws into the gas around it: wide and faint
            float spill = exp(-dd / (rad * 1.9)) * 0.16;
            // and it SPREADS: a moment later the cloud next door answers, weaker
            float sa = age - (0.16 + 0.14 * hash21(id + slot * 10.9));
            float an = 6.2832 * hash21(id + slot * 11.3);
            float d2 = length(pic - c - vec2(cos(an), sin(an)) * rad * 1.35 + wv * 1.3);
            float echo = sa > 0.0 ? exp(-d2 * d2 / (rad * rad * 0.55))
                                    * (exp(-sa * 13.0) + 0.6 * step(0.11, sa) * exp(-(sa - 0.11) * 11.0)
                                       + 0.12 * exp(-sa * 2.4)) * 0.55
                                  : 0.0;
            float k = hash21(id + slot * 9.7);
            vec3 lc = k < 0.5 ? vec3(0.86, 0.84, 1.0) : (k < 0.8 ? vec3(1.0, 0.80, 0.96) : vec3(0.72, 0.92, 1.0));
            stormLit += (sheet + spill) * env + echo;
            stormDir += (c - pic - wv) / (dd + 10.0) * (sheet + spill) * env;
            stormAdd += lc * ((sheet * 0.20 + heart * 0.55) * env + echo * 0.14);
        }
    }
    float stormGas = smoothstep(0.07, 0.30, lumLow) * show;
    // backlit: a modest lift of what is there, a strong glow in the haze, the
    // strike's own colour on the thin gas, and thick cloud left dark in front
    float stormRel = clamp(1.0 + dot(nrm, stormDir / (stormLit + 0.02)) * 1.3, 0.25, 2.1);
    w *= 1.0 + stormLit * 0.70 * stormGas * thin * stormRel;
    w += (haze * stormLit * 2.0 + stormAdd * (0.10 + softL * 1.5) * 2.1 * thin) * stormRel * stormGas;

    // ── the nucleus breathes ─────────────────────────────────────────────
    // no sine anywhere in it: two noises, a slow swell and a faint shimmer
    float pz = (vnoise(vec2(t * 0.16, 3.1)) - 0.5) * 0.62
             + (vnoise(vec2(t * 0.85, 7.7)) - 0.5) * 0.14;
    float core = exp(-r * r / (70.0 * 70.0));
    float halo = exp(-r * r / (200.0 * 200.0));
    w *= 1.0 + uGal2.z * (0.16 * core + 0.07 * halo) * pz * 2.0 - uGal2.z * 0.06 * core;
    w += vec3(1.0, 0.86, 0.95) * (core * 0.035 + halo * 0.016) * (0.55 + pz) * uGal2.z;

    // the nucleus is the brightest thing in the sky: the gas within reach of
    // it is lit on the side that faces it, always, and a touch more as it swells
    vec2 toCore = -gp / (length(gp) + 40.0);
    float coreReach = exp(-length(gp) / (uGal2.x * uRes.y * 1.5)) * uGal2.z;
    w *= 1.0 + clamp(dot(nrm, toCore), -0.6, 1.0) * 0.55 * coreReach * (1.0 + pz) * gasMask;

    float ang = t * uGal2.y * 0.004;
    vec2 dr = vec2(d.x * cos(ang) - d.y * sin(ang), d.x * sin(ang) + d.y * cos(ang));
    vec3 knots = starLayer(dr + 900.0, 30.0, 0.30, 1.1, 9.0, 0.92, 0.0);
    w += knots * vec3(1.0, 0.82, 0.95) * gm * smoothstep(0.10, 0.45, lumLow) * 0.55 * uGal2.z;

    // bloom: the soft copy of the picture, added back where it is bright, so
    // the nebula's hot ridges and the nucleus glow into the dark around them
    w += max(lowc - 0.26, 0.0) * 0.30 * uFade.w;

    // ── depth: stars and gas at their own distances ──────────────────────
    float keep = 1.0 - smoothstep(uFade.x, uFade.y, lumLow);
    vec2 farPx = layerPx(px, 0.12, pan, push);
    vec2 midPx = layerPx(px, 0.60, pan, push);
    vec2 nearPx = layerPx(px, 1.55, pan, push);
    vec3 far = starLayer(farPx, 8.0, 0.16, 0.75, 1.0, 0.20, 0.0) * 0.55;
    vec3 mid = texture(source, midPx / uRes.xy).rgb;
    vec3 near = starLayer(nearPx, 210.0, 0.34, 1.20, 5.0, 0.22, 1.0);

    vec2 qg = layerPx(px, 0.95, pan, push) / uRes.y;
    float curl = fbm(qg * 1.3 - vec2(t * 0.004, 0.0));
    float n1 = fbm(qg * 2.2 + vec2(t * 0.008, -t * 0.005) + curl * 1.6);
    vec2 qn = layerPx(px, 2.3, pan, push) / uRes.y;
    float n2 = fbm(qn * 4.6 + vec2(-t * 0.013, t * 0.009));
    float wisps = smoothstep(0.42, 0.82, n1) * 0.65 + smoothstep(0.50, 0.88, n2) * 0.35;
    float pres = smoothstep(0.015, 0.20, lumLow);
    vec3 hue = clamp(w / (dot(w, LUMA) + 0.04), 0.0, 2.6);
    vec3 tint = mix(vec3(0.46, 0.26, 0.92), hue * 0.55, 0.75);
    float breathe = 0.82 + 0.18 * sin(t * 0.11 + n1 * 6.0);
    vec3 gas = tint * wisps * pres * breathe * 0.20 * uMix.x;

    vec3 col = w + (mid + far * uMix.y + near * uMix.z) * keep + gas;

    // dark dust in the foreground: the nearest thing in the scene, so it moves
    // the most, and the only layer that takes light away
    vec2 qd = layerPx(px, 3.0, pan, push) / uRes.y;
    float dust = smoothstep(0.52, 0.80, fbm(qd * 1.7 + vec2(t * 0.012, t * 0.004) + curl * 0.8));
    col *= 1.0 - dust * 0.20 * uMix.x * (0.45 + 0.55 * pres);

    col += bigStars(pic, vec2(0.0)) * uBig.x;
    col += vec3(0.85, 0.92, 1.0) * streak(px) * uFade.z;

    // ── finish ───────────────────────────────────────────────────────────
    // highlights roll off instead of clipping (untouched below 0.82)
    vec3 over = max(col - 0.82, 0.0);
    col = min(col, 0.82) + 0.18 * (1.0 - exp(-over / 0.18));
    // a breath of grain so the dark gradients never band
    col += (hash21(px + fract(t) * 91.7) - 0.5) / 255.0;

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
