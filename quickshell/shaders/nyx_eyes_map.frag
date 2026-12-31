#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus Suxyn — NYX'S EYES IN THE BAR'S SMOKE: how far the air has carried her (T-0352).
//
// There is ONE picture of her, and the bar's air bends it (the first builder's finding, in a browser: "she can never
// appear twice"). This small map holds, for each place, how far the smoke that is there now has come since it was
// part of her picture: D'(x) = D(x - v dt) - v dt, with the fluid's own velocity. nyx_eyes.frag reads her picture at
// x + D(x), so what it holds the smoke to moves WITH the smoke instead of standing against it.
//
// While she speaks the map is drawn back toward "not carried at all": firmly at her eyes (they hold still), weakly
// in her hair (it drifts and waves with the bar). When she stops, nothing draws it back: the same air that moves the
// smoke takes her, at the smoke's own speed. When she arrives it starts as a swirl and settles.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 geo;        // xy the paint item's size, px · zw the point between her eyes, px
    vec4 pose;       // x scale (design px -> px)
    vec4 flow;       // x the fluid's time step, s · y share drawn back per step at her eyes · z the same in her hair
                     // w > 0: start over, as a swirl of this many design px
    vec4 texel;      // xy one velocity cell, as a share of the grid
};
layout(binding = 1) uniform sampler2D uVelocity;
layout(binding = 2) uniform sampler2D uMap;      // this pass's own last result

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
    vec2 uv = qt_TexCoord0;
    vec2 p = (uv * geo.xy - geo.zw) / max(pose.x, 1e-3);
    vec2 q = vec2(abs(p.x) - EYE_X, p.y);
    if (flow.w > 0.0) {
        // arriving: each side a slow swirl about its eye, wider further out, which then settles into her
        float s = p.x < 0.0 ? -1.0 : 1.0;
        float r = length(q);
        float turn = 0.55 * exp(-r / 60.0) + 0.25;
        vec2 sw = vec2(-q.y * s, q.x) * turn + vec2(s * 0.10 * max(q.x, 0.0), 0.35 * q.y);
        fragColor = vec4(clamp(sw * flow.w / 10.0, -60.0, 60.0) * pose.x, 0.0, 1.0);
        return;
    }
    vec2 step = flow.x * texture(uVelocity, uv).xy * texel.xy;
    vec2 D = texture(uMap, uv - step).xy - step * geo.xy;
    D *= 1.0 - clamp(mix(flow.z, flow.y, nearEyes(q)), 0.0, 1.0);
    fragColor = vec4(clamp(D, vec2(-90.0), vec2(90.0)), 0.0, 1.0);
}
