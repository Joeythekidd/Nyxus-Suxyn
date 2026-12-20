#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus Suxyn - BLACK FROM THE GLASS, worn (MbPool.qml, theme_wear 1-3).
//
// A black pool (its fill AND its feather, drawn together into one layer) wears thin in soft irregular patches, so
// the real glass behind shows through - more toward the edges and corners, like worn lacquer. Nothing is painted:
// the layer's own alpha is multiplied down, so where it wears only the glass is seen. No edge, no line, no colour.
//
//   m     = clamp(4 n - cut) * (edge + base)     n: the pre-baked fractal noise (textures/mbwear-noise.png), read at
//                                                this surface's own offset (`seed`), 1 px of noise per px of pool
//   edge  = 0 in the middle, rising from `e0` of the way out to 1 at the layer's rim (the layer is the pool plus its
//           feather margin, so the rim is the feather)
//           `rim` = 1 (a pool that holds a reading): no wear inside the pool at all but its last 4 px - the wear
//           starts there and grows outward through the feather, so white always sits on solid black
//   alpha = 1 - depth * m
//
// STATIC: no time uniform. The layer is re-drawn only when the pool itself changes (hover); at rest this is two
// texture reads per pixel of a cached layer.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float e0;
    float base;
    float cut;
    float depth;
    float rim;
    float pad;
    vec2 size;
    vec2 seed;
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D grain;   // not "noise": that name is reserved in GLSL and the compiler renames it, so the property would never bind

void main() {
    vec4 c = texture(source, qt_TexCoord0);
    float rho = length((qt_TexCoord0 - 0.5) * 2.0);
    float edge = clamp((rho - e0) / max(0.001, 1.0 - e0), 0.0, 1.0);
    vec2 px = qt_TexCoord0 * size - vec2(pad);
    vec2 over = max(-px, px - (size - vec2(2.0 * pad)));      // how far outside the pool's own box, per axis (inside: negative)
    float rimEdge = clamp((max(over.x, over.y) + 4.0) / (0.6 * pad + 4.0), 0.0, 1.0);
    edge = mix(edge, rimEdge, rim);
    float n = texture(grain, fract((qt_TexCoord0 * size + seed) / 256.0)).r;
    float m = clamp(clamp(4.0 * n - cut, 0.0, 1.0) * (edge + base), 0.0, 1.0);
    fragColor = c * (1.0 - depth * m) * qt_Opacity;
}
