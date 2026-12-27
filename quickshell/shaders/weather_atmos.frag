#version 440
// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Portions Copyright (c) 2014 David Hoskins (hash functions), MIT licence: see LICENSE
// Nyxus Suxyn — THE WEATHER APP'S ATMOSPHERE. What it is doing outside, behind the forecast.
//
// One fragment pass over the app window's glass (Weather.qml `Atmos`), and the preview on Settings > Weather.
// Eight regimes, chosen by `u_condition`:
//
//   0 clear day      light falling in beams from above the frame, drifting motes
//   1 clear night    three depths of stars, the moon's halo (and its disc, in tonight's phase)
//   2 partly cloudy  the same sky with broken cloud over it
//   3 overcast       three cloud decks at different depths and speeds
//   4 rain           three depths of slanted streaks, rings and mist along the foot
//   5 heavy storm    a dark turbulent deck, heavier rain, sheet lightning inside the cloud
//   6 snow           four depths of soft flakes that sway, a cold shimmer
//   7 fog            slow strata of ground mist
//
// The order is WeatherModel.js `ATMOS` (tests/test_weather_v2.py checks the two against each other).
//
// HOW A REGIME CHANGES. Nothing below asks "is it raining": each regime is a row of layer amounts (skyMix / wetMix)
// and the picture is drawn from amounts. `u_blend` runs 0 -> 1 from the row of `u_from` to the row of `u_condition`,
// so a change of weather is one pass that crossfades, never two skies drawn at once.
//
// WHAT IS NOT DECIDED HERE. Time (`u_time`), how far the wind has carried the cloud (`u_drift`) and the lightning
// (`u_flash`) are uniforms. The host stops the clock and the picture stops costing anything; a strike can be asked for
// and photographed; and a change of wind never makes the cloud jump, as `time * wind` would.
//
// LEGIBILITY. White text is printed straight on this. The light is rolled off under CEIL, the reading side of the
// frame is held darker (`u_quiet`), and the picture thins towards the foot (`u_foot`) and feathers out at the frame's
// edges (`u_feather`), so it has no edge of its own on the window's glass.
//
// Rebuild: shaders/build.sh, or
//   LC_ALL=C.UTF-8 /usr/lib/qt6/bin/qsb --glsl "300 es,330" -o weather_atmos.frag.qsb weather_atmos.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float u_condition;   // 0..7, the regime on show
    float u_from;        // 0..7, the regime it is leaving
    float u_blend;       // 0..1, from `u_from` to `u_condition`
    float u_time;        // seconds
    float u_drift;       // the wind, summed over time: how far the cloud has gone
    float u_wind;        // -1..1, across the screen (+ is to the right)
    float u_precip;      // 0..1, how hard it is coming down
    float u_temp_norm;   // 0 bitter cold .. 1 very hot
    float u_is_night;    // 0 day .. 1 night, a ramp
    float u_golden;      // 0..1, how close to sunrise or sunset
    float u_moon;        // 0 new .. 0.5 full .. 1 new
    float u_disc;        // 1 draws the moon's disc, 0 its halo only (the host draws its own disc)
    float u_flash;       // 0..1, the strike
    float u_seed;        // which part of the cloud the strike is in
    float u_strength;    // 0..1, the person's own setting
    float u_foot;        // 0..1, how much is left of it at the foot of the frame
    float u_quiet;       // 0..1, how much the reading side is held back
    float u_feather;     // px, the soft edge of the frame
    vec2 u_res;          // px
    vec2 u_body;         // 0..1, where the moon stands
};

// ── the scene's own colours ─────────────────────────────────────────────────────────────────────────────────
// Scene art, not interface colour: these do not follow the look. Light is white, turned only a little by what makes
// it: the low sun to rose, ice and moon to blue. The dark is the plum-black of the glass.
const vec3 C_LIGHT  = vec3(1.000, 0.975, 0.965);
const vec3 C_GOLDEN = vec3(1.000, 0.780, 0.700);
const vec3 C_MOON   = vec3(0.830, 0.890, 1.000);
const vec3 C_ICE    = vec3(0.780, 0.900, 1.000);
const vec3 C_WATER  = vec3(0.720, 0.850, 0.970);
const vec3 C_CLOUD  = vec3(0.640, 0.680, 0.780);
const vec3 C_BELLY  = vec3(0.100, 0.085, 0.135);
const vec3 C_STORM  = vec3(0.340, 0.350, 0.460);
const vec3 C_MIST   = vec3(0.700, 0.730, 0.800);
const vec3 C_DARK   = vec3(0.016, 0.008, 0.024);

const float CEIL = 0.46;      // the brightest anything gets: white text on it keeps 4.5:1

float isC(float v, float k) { return step(abs(v - k), 0.5); }

// one row per regime: x sun beams · y stars and moon · z cloud · w how much the sky darkens the glass
vec4 skyMix(float c) {
    return isC(c, 0.0) * vec4(1.00, 0.00, 0.10, 0.10)
         + isC(c, 1.0) * vec4(0.00, 1.00, 0.05, 0.46)
         + isC(c, 2.0) * vec4(0.85, 0.75, 0.54, 0.20)
         + isC(c, 3.0) * vec4(0.00, 0.00, 1.00, 0.34)
         + isC(c, 4.0) * vec4(0.00, 0.00, 0.74, 0.46)
         + isC(c, 5.0) * vec4(0.00, 0.00, 1.00, 0.68)
         + isC(c, 6.0) * vec4(0.00, 0.00, 0.58, 0.34)
         + isC(c, 7.0) * vec4(0.00, 0.00, 0.26, 0.28);
}
// x rain · y storm · z snow · w fog
vec4 wetMix(float c) {
    return isC(c, 4.0) * vec4(1.00, 0.00, 0.00, 0.14)
         + isC(c, 5.0) * vec4(1.00, 1.00, 0.00, 0.10)
         + isC(c, 6.0) * vec4(0.00, 0.00, 1.00, 0.16)
         + isC(c, 7.0) * vec4(0.00, 0.00, 0.00, 1.00);
}

// ── noise ───────────────────────────────────────────────────────────────────────────────────────────────────
float hash11(float p) { p = fract(p * 0.1031); p *= p + 33.33; p *= p + p; return fract(p); }
float hash21(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
vec2 hash22(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.xx + q.yz) * q.zy);
}
float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
               mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
// four octaves, each turned against the last so the lattice never lines up with itself
const mat2 TURN = mat2(1.62, 1.18, -1.18, 1.62);
float fbm(vec2 p) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) { s += a * vnoise(p); p = TURN * p + 7.3; a *= 0.5; }
    return s;
}

// ── sun ─────────────────────────────────────────────────────────────────────────────────────────────────────
// It stands above the frame, so what is seen is its light: a wide glow and shafts that open out from it.
vec3 sunlight(vec2 p, float aspect, float amount, vec3 tint) {
    vec2 s = vec2(aspect * 0.66, -0.16);
    vec2 d = p - s;
    float r = length(d), a = atan(d.x, d.y);
    float glow = exp(-r * 1.9) * 0.95 + exp(-r * 5.0) * 0.55;
    float shaft = vnoise(vec2(a * 4.2 + u_time * 0.030, 3.0)) * 0.62 + vnoise(vec2(a * 9.0 - u_time * 0.045, 11.0)) * 0.38;
    shaft = smoothstep(0.22, 0.95, shaft);
    shaft *= shaft * exp(-r * 1.05) * smoothstep(0.02, 0.55, r);
    return tint * (glow * 0.74 + shaft * 1.05) * amount;
}
// dust in the beam: a few soft points at two depths, slower than anything else here
float motes(vec2 p, float amount) {
    float acc = 0.0;
    for (int i = 0; i < 2; i++) {
        float fi = float(i);
        vec2 g = p * (5.0 + fi * 4.0) + vec2(u_drift * 0.30 + fi * 3.7, u_time * (0.020 + fi * 0.012));
        vec2 id = floor(g), h = hash22(id + fi * 19.0);
        vec2 c = 0.5 + 0.28 * vec2(sin(u_time * (0.16 + h.x * 0.2) + h.y * 6.28), cos(u_time * (0.13 + h.y * 0.2) + h.x * 6.28));
        float d = length(fract(g) - c);
        float rad = 0.030 + 0.050 * h.x;
        acc += smoothstep(rad, 0.0, d) * step(0.45, h.y) * (0.45 + 0.55 * sin(u_time * 0.5 + h.x * 40.0) * 0.5 + 0.25);
    }
    return acc * amount;
}

// ── night ───────────────────────────────────────────────────────────────────────────────────────────────────
float stars(vec2 px, float unit) {
    float acc = 0.0;
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float cell = (13.0 + fi * 15.0) * unit;
        vec2 g = px / cell + fi * 31.0, id = floor(g), h = hash22(id);
        float keep = step(hash21(id + 5.1), 0.40 - fi * 0.07);
        float d = length((fract(g) - (0.2 + 0.6 * h)) * cell);
        float mag = 0.25 + 0.75 * h.x * h.x;
        float tw = 0.70 + 0.30 * sin(u_time * (0.7 + 1.9 * h.y) + h.x * 50.0);
        float core = smoothstep((0.75 + 0.45 * fi) * unit, 0.0, d);
        float halo = exp(-d / ((1.1 + fi) * unit)) * 0.22 * fi;
        acc += (core * 1.25 + halo) * mag * tw * keep * (0.55 + 0.30 * fi);
    }
    return acc * 1.35;
}
// the moon in its own phase: lit from the right while it grows, from the left while it shrinks
vec3 moonlight(vec2 p, float aspect, float amount, out vec3 disc) {
    disc = vec3(0.0);
    vec2 d = p - vec2(u_body.x * aspect, u_body.y);
    float r = length(d);
    float lit = 0.5 - 0.5 * cos(6.2831853 * u_moon);
    float halo = (exp(-r * 6.5) * 0.62 + exp(-r * 2.2) * 0.20) * (0.22 + 0.78 * lit);
    vec3 col = C_MOON * halo;
    if (u_disc > 0.0) {
        const float R = 0.105;
        float rim = smoothstep(R, R - 0.008, r);
        float hw = sqrt(max(0.0, R * R - d.y * d.y));
        float side = u_moon < 0.5 ? 1.0 : -1.0;
        float term = cos(6.2831853 * u_moon) * hw;           // where the dark side ends on this line
        float face = smoothstep(-0.008, 0.008, side * d.x - term);
        float seas = 0.80 + 0.32 * fbm(d * 24.0 + 3.0);
        disc = C_MOON * rim * (0.06 + face * seas * 0.80) * u_disc * amount;
    }
    return col * amount;
}

// ── cloud ───────────────────────────────────────────────────────────────────────────────────────────────────
// Three decks. The far one is small and slow, the near one large and quick; each hides some of the one behind it.
vec3 cloud(vec2 p, vec2 uv, float amount, float storm, vec3 tint, out float cover, out float body) {
    cover = 0.0; body = 0.0;
    vec3 col = vec3(0.0);
    if (amount <= 0.002) return col;
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        vec2 q = vec2(p.x * (2.7 - fi * 0.65) - u_drift * (0.45 + fi * 0.55), p.y * (4.6 - fi * 1.0));
        q += fi * 17.3;
        q += storm * 0.55 * vec2(vnoise(q * 0.8 + u_time * 0.07), vnoise(q * 0.8 - u_time * 0.06));   // a storm boils
        float n = fbm(q + vec2(0.0, u_time * 0.006));
        float edge = mix(0.60, 0.29, amount);
        float f = smoothstep(edge, edge + 0.36, n) * mix(1.0, 0.55, uv.y);
        float lit = clamp(0.52 + (n - fbm(q + vec2(-0.12, -0.30))) * 3.0, 0.0, 1.0);                    // light from above
        vec3 deck = mix(C_BELLY, tint, 0.10 + 0.90 * lit * lit) * (0.52 + 0.20 * fi);
        float a = f * (0.42 + 0.12 * fi) * min(1.0, amount * 1.25);
        col = mix(col, deck, a);
        cover = cover + a * (1.0 - cover);
        body = max(body, f * (0.4 + 0.6 * lit));
    }
    return col;                                              // already weighed by its own cover
}

// ── rain ────────────────────────────────────────────────────────────────────────────────────────────────────
float rain(vec2 p, float amount, float hard) {
    if (amount <= 0.002) return 0.0;
    float acc = 0.0;
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float cols = 62.0 - fi * 19.0;                       // near drops are fewer, longer, quicker and brighter
        float slant = u_wind * (0.34 + 0.08 * fi) + 0.03;
        vec2 g = vec2((p.x - p.y * slant) * cols + fi * 9.7, p.y * (3.4 - fi * 0.7));
        float col = floor(g.x), h = hash11(col + fi * 71.0);
        g.y -= u_time * (2.1 + 0.9 * fi) * (0.85 + 0.30 * h) + h * 23.0;
        vec2 id = vec2(col, floor(g.y)), k = hash22(id + fi * 13.0);
        float keep = step(k.x, mix(0.12, 0.66, hard));
        float x = abs(fract(g.x) - (0.25 + 0.5 * k.y));
        float y = fract(g.y);
        float len = 0.20 + 0.16 * h;
        float head = 0.62;
        float body = smoothstep(head - len, head, y) * smoothstep(head + 0.012, head, y);   // a tail above, a hard head
        float wide = max(0.075 + 0.02 * fi, 1.1 * cols / max(u_res.y, 1.0));                // never thinner than a pixel can show
        acc += smoothstep(wide, 0.0, x) * body * keep * (0.34 + 0.22 * fi);
    }
    return acc * amount;
}
// where it lands: rings that open on the foot of the frame, and the mist they throw up
float splash(vec2 p, vec2 uv, float amount, float hard) {
    float low = smoothstep(0.84, 0.99, uv.y);
    if (low <= 0.0 || amount <= 0.002) return 0.0;
    float acc = 0.0;
    for (int i = 0; i < 2; i++) {
        float fi = float(i);
        vec2 g = vec2(p.x * (11.0 + 5.0 * fi) + fi * 4.3, uv.y * (26.0 + 9.0 * fi));
        vec2 id = floor(g);
        float h = hash21(id + fi * 7.0), life = fract(u_time * (0.75 + 0.35 * h) + h * 9.0);
        vec2 d = (fract(g) - 0.5) * vec2(1.0, 1.25);
        float ring = smoothstep(0.055, 0.0, abs(length(d) - life * 0.46)) * (1.0 - life) * (1.0 - life);
        acc += ring * step(h, 0.30 + 0.45 * hard);
    }
    float mist = fbm(vec2(p.x * 2.6 - u_drift * 1.6, uv.y * 7.0 - u_time * 0.05));
    return (acc * 0.42 + smoothstep(0.30, 0.80, mist) * 0.20 * (0.5 + hard)) * low * amount;
}

// ── snow ────────────────────────────────────────────────────────────────────────────────────────────────────
float snow(vec2 p, float amount, float hard) {
    if (amount <= 0.002) return 0.0;
    float acc = 0.0;
    for (int i = 0; i < 4; i++) {
        float fi = float(i);
        float dens = 17.0 - fi * 3.4;
        vec2 g = p * dens;
        g.x -= u_drift * (1.6 + fi * 0.9) + sin(u_time * 0.35 + fi * 1.9 + p.y * 2.0) * 0.30;
        float col = floor(g.x), h = hash11(col + fi * 37.0);
        g.y -= u_time * (0.55 + 0.20 * fi) * (0.80 + 0.40 * h) + h * 17.0;
        vec2 id = vec2(col, floor(g.y)), k = hash22(id + fi * 23.0);
        vec2 c = vec2(0.5 + 0.22 * sin(u_time * (0.6 + k.x) + k.y * 6.28), 0.30 + 0.40 * k.y);
        float d = length(fract(g) - c);
        float rad = 0.050 + 0.050 * k.x + 0.012 * fi;
        float soft = fi > 2.5 ? 1.5 : 1.0;                   // the nearest are out of focus
        float flake = smoothstep(rad * soft, rad * 0.15, d) / soft;
        float keep = step(k.x, mix(0.34, 0.82, hard) * (fi > 2.5 ? 0.45 : 1.0));
        acc += flake * keep * (0.44 + 0.13 * fi);
    }
    return acc * amount;
}

// ── fog ─────────────────────────────────────────────────────────────────────────────────────────────────────
// Bands, not a wall: pulled wide in x, rising out of the foot, each deck sliding the other way over the last.
float fog(vec2 p, vec2 uv, float amount) {
    if (amount <= 0.002) return 0.0;
    float acc = 0.0;
    for (int i = 0; i < 3; i++) {
        float fi = float(i), way = i == 1 ? -0.55 : 1.0;
        vec2 q = vec2(p.x * (0.75 + 0.35 * fi) - (u_drift * 0.5 + u_time * 0.018) * way, uv.y * (4.2 + 2.1 * fi) + fi * 9.1);
        q.y += 0.35 * vnoise(vec2(p.x * 1.7 + u_time * 0.03, fi * 5.0));
        float n = smoothstep(0.26, 0.66, fbm(q));
        acc += n * smoothstep(-0.05 + 0.17 * fi, 0.80, uv.y) * (0.74 - 0.08 * fi);
    }
    return acc * amount;
}

void main() {
    vec2 uv = qt_TexCoord0;                                  // y runs down
    float aspect = u_res.x / max(u_res.y, 1.0);
    vec2 p = vec2(uv.x * aspect, uv.y);
    float unit = clamp(u_res.y / 620.0, 0.55, 1.6);          // a star is a point of light, not a share of the frame

    float k = clamp(u_blend, 0.0, 1.0);
    vec4 sky = mix(skyMix(u_from), skyMix(u_condition), k);
    vec4 wet = mix(wetMix(u_from), wetMix(u_condition), k);
    float night = clamp(u_is_night, 0.0, 1.0), day = 1.0 - night;
    float hard = clamp(u_precip, 0.0, 1.0);

    // the light the whole scene stands in: rose near the horizon hours, bluer in the cold and at night
    vec3 light = mix(C_LIGHT, C_GOLDEN, clamp(u_golden * 0.85 + max(0.0, u_temp_norm - 0.7) * 0.5, 0.0, 1.0));
    light = mix(light, C_ICE, smoothstep(0.35, 0.05, u_temp_norm) * 0.45);
    light = mix(light, C_MOON, night);
    vec3 deckTint = mix(C_CLOUD, C_STORM, wet.y) * mix(vec3(1.0), light, 0.55) * mix(1.0, 0.58, night);

    // the ground of the sky: it only ever darkens the glass
    float a = sky.w * mix(0.80, 1.0, night) * mix(1.0, 0.55, uv.y);
    vec3 col = C_DARK * a;

    // light first: the cloud then covers it
    col += sunlight(p, aspect, sky.x * day, light);
    col += C_LIGHT * motes(p, sky.x * day) * 0.55;
    float skyOpen = smoothstep(1.0, 0.25, uv.y);
    col += mix(C_MOON, vec3(1.0), 0.5) * stars(uv * u_res, unit) * sky.y * night * skyOpen;
    vec3 disc;
    col += moonlight(p, aspect, sky.y * night, disc);

    float cover, body;
    vec3 deck = cloud(p, uv, sky.z, wet.y, deckTint, cover, body);
    col = col * (1.0 - cover * 0.88) + deck;
    a = a + cover * 0.72 * (1.0 - a);

    // the strike lights the cloud from inside, brightest round one place in it, and never as a white screen
    vec2 at = vec2((0.18 + 0.64 * hash11(u_seed + 1.7)) * aspect, 0.05 + 0.22 * hash11(u_seed + 8.3));
    float bolt = exp(-length((p - at) * vec2(0.9, 1.5)) * 2.1);
    col += mix(C_MOON, vec3(1.0), 0.4) * u_flash * wet.y * (0.10 + 0.90 * bolt) * (0.25 + 0.75 * body) * 1.15;

    // what falls, in front of everything
    float wetness = rain(p, wet.x, hard) + splash(p, uv, wet.x, hard);
    col += C_WATER * wetness * mix(1.0, 0.78, night);
    float flakes = snow(p, wet.z, hard);
    col += mix(vec3(1.0), C_ICE, 0.45) * flakes * mix(0.95, 0.74, night);
    float shimmer = vnoise(vec2(p.x * 3.0 - u_drift, uv.y * 3.0 + u_time * 0.10));
    col += C_ICE * wet.z * (0.035 + 0.075 * shimmer) * smoothstep(0.30, 1.0, uv.y);

    float mist = fog(p, uv, wet.w);
    col = mix(col, C_MIST * mix(vec3(1.0), light, 0.5) * mix(0.58, 0.34, night), clamp(mist * 0.80, 0.0, 0.88));
    a = max(a, clamp(mist * 0.60, 0.0, 0.70));

    // roll the light off under the ceiling (a curve, so nothing clips to a flat patch); only the moon's own face, where
    // no words stand, is let above it
    col = CEIL * (1.0 - exp(-max(col, 0.0) / CEIL));
    col = max(col, disc * (1.0 - cover * 0.8));

    // how much of it is left here: the reading side, the foot, the soft frame, the person's own setting
    float foot = mix(u_foot, 1.0, max(wet.w * 0.75, max(wet.x, wet.z) * 0.30));                 // fog lies on the ground: it keeps its foot
    float share = u_strength * mix(1.0, foot, smoothstep(0.22, 0.95, uv.y));
    share *= 1.0 - u_quiet * smoothstep(0.66, 0.24, uv.x);
    if (u_feather > 0.0) {
        vec2 e = min(uv, 1.0 - uv) * u_res / u_feather;
        share *= smoothstep(0.0, 1.0, e.x) * smoothstep(0.0, 1.0, e.y);
    }

    // half a step of noise keeps the long dark gradients from banding
    float grain = (hash21(uv * u_res + fract(u_time) * 61.0) - 0.5) / 255.0;
    vec3 outc = max(col * share + grain * share, 0.0);

    // premultiplied. The light may exceed its own cover on purpose: it adds to the glass, the dark covers it.
    float alpha = clamp(max(a * share, max(outc.r, max(outc.g, outc.b))), 0.0, 1.0);
    fragColor = vec4(outc, alpha) * qt_Opacity;
}
