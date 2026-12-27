#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus — SPACE, COMPOSED. 2026-11-13.
// Full-resolution finish for space3d-volume.frag. The volume pass is small and
// soft; everything that must be SHARP is drawn here:
//   stars    far dust, the Headliner field (`source`, the one star shader) and
//            near stars with colour and spikes — all BEHIND the gas, dimmed by
//            exactly as much gas as the volume pass found in front of them
//   glow     light from the gas bleeding a little into the dark around it
//   front    a very few bright stars between us and the nebula
//   finish   highlight roll-off (the volume is unbounded light), grain
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uTime;
    vec4 uRes;     // x,y surface size in px
    vec4 uMix;     // x exposure · y dust · z near stars · w shooting star
};
layout(binding = 1) uniform sampler2D source;   // Headliner star field
layout(binding = 2) uniform sampler2D neb;      // the volume: rgb light, a = gas in front

float hash21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i), b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0)), d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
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
    float bright = spike > 0.0 ? 0.30 + 0.70 * m * m : pow(m, 6.0) + 0.10;
    float r = size * (0.7 + 0.5 * bright);
    float core = smoothstep(r, 0.0, d) * (0.35 + bright);
    float glow = 0.0;
    vec3 sp = vec3(0.0);
    if (spike > 0.0) {
        glow = bright * exp(-d * d / (r * r * 6.0)) * 0.45 + bright * exp(-d / (9.0 * r)) * 0.05;
        vec3 len = vec3(1.13, 1.0, 0.88) * (7.0 + 20.0 * bright) * spike;
        float thin = 1.6;
        sp = (exp(-pow(vec3(abs(dv.x)) / len, vec3(1.7))) * exp(-dv.y * dv.y * thin)
            + exp(-pow(vec3(abs(dv.y)) / len, vec3(1.7))) * exp(-dv.x * dv.x * thin)) * bright * bright * 0.75;
    }
    float t = hash21(id + seed + 19.0);
    float twk = 1.0 - tw * vnoise(vec2(uTime * (0.25 + 0.55 * t), t * 53.0));
    float k = hash21(id + seed + 23.0);
    vec3 col = vec3(1.0);
    if (k < 0.28) col = mix(vec3(1.0), vec3(1.0, 0.78, 0.58), 1.0 - k / 0.28);
    else if (k > 0.66) col = mix(vec3(1.0), vec3(0.66, 0.79, 1.0), (k - 0.66) / 0.34);
    return (col * (core + glow) + sp * mix(vec3(1.0), col, 0.5)) * twk;
}

float streak(vec2 px) {
    const float PERIOD = 67.0;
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
    vec4 nb = texture(neb, uv);
    // the volume pass is jittered per pixel; a small cross of taps settles it
    vec2 e = 1.5 / uRes.xy;
    vec4 nb4 = (texture(neb, uv + vec2(e.x, 0.0)) + texture(neb, uv - vec2(e.x, 0.0))
              + texture(neb, uv + vec2(0.0, e.y)) + texture(neb, uv - vec2(0.0, e.y))) * 0.25;
    nb = mix(nb, nb4, 0.55);
    vec2 g = 14.0 / uRes.xy;
    vec3 glow = (texture(neb, uv + g).rgb + texture(neb, uv - g).rgb
               + texture(neb, uv + vec2(g.x, -g.y)).rgb + texture(neb, uv + vec2(-g.x, g.y)).rgb) * 0.25;

    float clear = 1.0 - clamp(nb.a, 0.0, 1.0);
    vec3 stars = texture(source, uv).rgb
               + starLayer(px, 8.0, 0.16, 0.75, 1.0, 0.20, 0.0) * 0.55 * uMix.y
               + starLayer(px, 205.0, 0.36, 1.20, 5.0, 0.22, 1.0) * uMix.z;
    // a star seen through gas is dimmer AND softer-coloured, not just dimmer
    vec3 col = stars * clear * clear + nb.rgb * uMix.x + max(glow - 0.10, 0.0) * 0.22 * uMix.x;
    // a very few stars this side of the nebula
    col += starLayer(px + 300.0, 430.0, 0.42, 1.45, 31.0, 0.18, 1.2) * uMix.z;
    col += vec3(0.85, 0.92, 1.0) * streak(px) * uMix.w;

    // light is unbounded in a volume: roll the top off instead of clipping it
    col = 1.0 - exp(-col * 1.35);
    col = pow(col, vec3(0.92));
    col += (hash21(px + fract(uTime) * 91.7) - 0.5) / 255.0;
    fragColor = vec4(col, 1.0) * qt_Opacity;
}
