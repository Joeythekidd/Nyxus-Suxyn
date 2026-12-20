#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus — STARLIGHT, DEEP. 2026-11-12.
// The depth pass for the galaxy wallpaper. Everything here is ADDED LIGHT
// (output alpha 0 under premultiplied source-over), so the wallpaper below is
// never darkened or replaced:
//   far    star dust: many, tiny, almost still
//   mid    `source` = the Headliner field (headliner.frag, the one star shader)
//   near   a few bright stars with colour temperature and a soft glow
//   gas    two fbm wisp layers drifting at different speeds, only where the
//          picture already has gas, tinted from the picture's own colour
//   veil   stars behind bright gas are faded by it (uFade)
//   shift  each layer moves a different amount with the pointer (uMouse)
//   streak a rare shooting star
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uTime;
    vec4 uRes;     // x,y surface size in px
    vec4 uMouse;   // x,y pointer 0..1 (0.5 = centre)
    vec4 uFade;    // x fade start · y fade end (gas brightness) · z streak on/off
    vec4 uMix;     // x gas · y dust · z near stars · w parallax in px
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D wall;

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
    for (int i = 0; i < 5; i++) {
        s += a * vnoise(p);
        p = p * 2.03 + vec2(17.1, 9.2);
        a *= 0.5;
    }
    return s;
}

// One star per grid cell with probability `prob`. `spike` > 0 gives the bright
// ones a tight glow and fine cross-spikes (the near layer); 0 keeps them as
// crisp pin-points (the far dust). Colour runs warm..white..cold.
vec3 starLayer(vec2 px, float cell, float prob, float size, float seed, float tw, float spike) {
    vec2 g = px / cell;
    vec2 id = floor(g);
    vec2 f = fract(g);
    if (hash21(id + seed) > prob) return vec3(0.0);
    vec2 c = vec2(hash21(id + seed + 3.1), hash21(id + seed + 7.7)) * 0.5 + 0.25;
    vec2 dv = (f - c) * cell;
    float d = length(dv);
    float m = hash21(id + seed + 11.3);
    // far dust: many faint, few bright. near: every one is a real star.
    float bright = spike > 0.0 ? 0.35 + 0.65 * m * m : pow(m, 6.0) + 0.10;
    float r = size * (0.7 + 0.5 * bright);
    float core = smoothstep(r, 0.0, d) * (0.35 + bright);
    float glow = 0.0;
    if (spike > 0.0) {
        glow = bright * exp(-d * d / (r * r * 5.0)) * 0.40;
        float len = 5.0 + 16.0 * bright;                    // spike reach in px
        float xSpike = exp(-abs(dv.x) / len) * exp(-dv.y * dv.y * 2.2);
        float ySpike = exp(-abs(dv.y) / len) * exp(-dv.x * dv.x * 2.2);
        glow += (xSpike + ySpike) * bright * bright * 0.55 * spike;
    }
    float t = hash21(id + seed + 19.0);
    float twk = 1.0 - tw * (0.5 + 0.5 * sin(uTime * (0.6 + 2.2 * t) + t * 40.0));
    float k = hash21(id + seed + 23.0);
    vec3 col = vec3(1.0);
    if (k < 0.28) col = mix(vec3(1.0), vec3(1.0, 0.78, 0.58), 1.0 - k / 0.28);
    else if (k > 0.66) col = mix(vec3(1.0), vec3(0.66, 0.79, 1.0), (k - 0.66) / 0.34);
    return col * (core + glow) * twk;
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

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 px = uv * uRes.xy;
    vec2 par = (uMouse.xy - 0.5) * uMix.w;          // px of travel at "1.0 depth"

    vec3 w = texture(wall, uv).rgb;
    float lum = dot(w, LUMA);
    float keep = 1.0 - smoothstep(uFade.x, uFade.y, lum);

    vec3 mid = texture(source, uv + par * 0.5 / uRes.xy).rgb;
    vec3 far = starLayer(px + par * 0.15, 8.0, 0.16, 0.75, 1.0, 0.20, 0.0) * 0.55;
    vec3 near = starLayer(px + par * 1.5, 190.0, 0.50, 1.25, 5.0, 0.30, 1.0);

    // gas: two depths, slow, warped by a third so it curls rather than slides
    float t = uTime;
    vec2 q = (px + par * 0.9) / uRes.y;
    float curl = fbm(q * 1.3 - vec2(t * 0.004, 0.0));
    float n1 = fbm(q * 2.2 + vec2(t * 0.008, -t * 0.005) + curl * 1.6);
    float n2 = fbm((px + par * 2.2) / uRes.y * 4.6 + vec2(-t * 0.013, t * 0.009));
    float wisps = smoothstep(0.42, 0.82, n1) * 0.65 + smoothstep(0.50, 0.88, n2) * 0.35;
    float pres = smoothstep(0.015, 0.20, lum);           // only where gas already is
    vec3 hue = clamp(w / (lum + 0.04), 0.0, 2.6);        // the picture's own colour
    vec3 tint = mix(vec3(0.46, 0.26, 0.92), hue * 0.55, 0.75);
    float breathe = 0.82 + 0.18 * sin(t * 0.11 + n1 * 6.0);
    vec3 gas = tint * wisps * pres * breathe * 0.22 * uMix.x;

    vec3 col = (mid + far * uMix.y + near * uMix.z) * keep + gas;
    col += vec3(0.85, 0.92, 1.0) * streak(px) * uFade.z;

    fragColor = vec4(col * qt_Opacity, 0.0);
}
