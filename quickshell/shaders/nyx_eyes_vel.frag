#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus Suxyn — NYX'S EYES IN THE BAR'S SMOKE: the air at her eyes (T-0352).
//
// Between the velocity splat and the curl (Swirl.qml § A GUEST IN THE FLUID), only while she is in the bar. What it
// writes goes through the same vorticity, pressure and advection as the rest of the step.
//   · the air at her eyes is eased toward rest (a share a step, never set), so that her eyes hold still. Only there:
//     her hair is in the bar's own moving air, and is carried by it (nyx_eyes_map.frag).
//   · each iris turns slowly, the two opposite ways, as a face's two sides do.
//   · a louder syllable is a soft breath outward from her temples, into her hair. Soft: the other builder found that
//     a hard push near her eyes smears them.
// With `air` at 0 this pass writes what it read.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 geo;        // xy the paint item's size, px · zw the point between her eyes, px
    vec4 pose;       // x scale (design px -> px) · y lids · zw where she looks
    vec4 air;        // x calm: the share taken per step toward rest · y iris turn, grid cells per second near its rim
                     // z breath: outward push this step, cells per second
};
layout(binding = 1) uniform sampler2D uVelocity;

// ── HER PLACE (the same text in all of her shaders: tests/test_nyx_bar_eyes_t0352.py holds them equal) ──
// Design px, y down, 0,0 the point between her eyes; `q` is one eye's own frame, +x toward the temple.
const float EYE_X = 43.0;     // each eye's centre from the middle
const float EYE_A = 27.0;     // half its width
const float IRIS_R = 9.7;
const float IRIS_Y = -1.3;    // the iris sits a little above the line through the corners
const float HAIR_X = 30.0;    // her hair starts this far out from an eye's centre,
const float HAIR_L = 205.0;   // and runs this far on into the bar
// 1 at an eye and its brow, 0 well clear of them: where her picture is held still and the air is calmed
float nearEyes(vec2 q) {
    return 1.0 - smoothstep(0.60, 1.20, length(vec2(q.x - 2.0, q.y + 6.5) / vec2(EYE_A + 12.0, 25.0)));
}
// ── end of her place ──

void main() {
    vec4 v = texture(uVelocity, qt_TexCoord0);
    fragColor = v;
    if (air.x <= 0.0 && air.z <= 0.0) return;
    vec2 p = (qt_TexCoord0 * geo.xy - geo.zw) / max(pose.x, 1e-3);
    if (abs(p.x) > EYE_X + HAIR_X + HAIR_L + 10.0 || abs(p.y + 5.0) > 64.0) return;
    float s = p.x < 0.0 ? -1.0 : 1.0;
    vec2 q = vec2(abs(p.x) - EYE_X, p.y);
    vec2 vel = v.xy;
    vec2 d = q - vec2(s * pose.z * 3.0, IRIS_Y + pose.w * 1.4);
    float r = length(d) / IRIS_R;
    float spin = air.y * r * exp(1.0 - r * r) * (1.0 - smoothstep(1.6, 2.6, r));
    vec2 tang = vec2(-d.y, d.x) / max(length(d), 1e-3);
    vel = mix(vel, vec2(tang.x * s, tang.y) * spin, clamp(air.x, 0.0, 1.0) * nearEyes(q));
    // her hair: the bar's air is slowed there, not stopped, so the strands wave instead of being torn
    float hx = q.x - HAIR_X;
    float inHair = smoothstep(-6.0, 14.0, hx) * (1.0 - smoothstep(HAIR_L * 0.55, HAIR_L, hx)) * (1.0 - smoothstep(24.0, 38.0, abs(q.y + 5.0)));
    vel *= 1.0 - clamp(air.x, 0.0, 1.0) * 0.88 * inHair * (1.0 - nearEyes(q));
    if (air.z > 0.0) {
        vec2 c = q - vec2(HAIR_X + 16.0, -5.0);
        vel += vec2(s * 0.95, -0.20) * (air.z * exp(-dot(c, c) / 520.0));
    }
    fragColor = vec4(vel, v.zw);
}
