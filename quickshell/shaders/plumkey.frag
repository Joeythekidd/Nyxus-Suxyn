#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// 12-11 (the owner: "show that plum look but keep it dark like how it shows on the widgets"): the desktop glass
// ground keeps every layer's light and depth, but its COLOUR is re-mapped by brightness onto one plum scale, so the
// full-screen size can never surface the glass's teal pool. White stays the only light.
//
// 12-18 (the owner's velvet reference: deep purple-plum and pure white, no grey): the scale is the VELVET one.
// The old scale (#080408 > #140b13 > #2c182a > #542e50 > #8c4d85 > #cca0c6) carried green at half of red and had
// red above blue, which is what read as muddy. Every stop below keeps the old stop's BRIGHTNESS (its strongest
// channel is the same number, so each layer of the glass is as light or as dark as it was) and changes only the
// hue: blue a little above red, green close to nothing. The four stops in the middle are the reference's own,
// measured: #19011f, #1c0122, #210127, #25072d, then #4c0c5c and #7b2491 on the way up to white.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float lift; };
layout(binding = 1) uniform sampler2D source;
vec3 hx(float r, float g, float b) { return vec3(r, g, b) / 255.0; }
void main() {
    vec4 c = texture(source, qt_TexCoord0);
    vec3 rgb = c.a > 0.0 ? c.rgb / c.a : vec3(0.0);
    float l = max(rgb.r, max(rgb.g, rgb.b)) * 0.6 + dot(rgb, vec3(0.2126, 0.7152, 0.0722)) * 0.4;
    // `lift` (sky_glass_lift): above 1 raises the dark glass body up the scale, highlights barely move; 1 = as measured
    l = pow(clamp(l, 0.0, 1.0), 1.0 / max(lift, 0.2));
    vec3 p;
    if      (l < 0.031) p = mix(vec3(0.0),        hx(6,0,8),      l / 0.031);
    else if (l < 0.078) p = mix(hx(6,0,8),        hx(16,1,20),    (l - 0.031) / 0.047);
    else if (l < 0.122) p = mix(hx(16,1,20),      hx(25,1,31),    (l - 0.078) / 0.044);
    else if (l < 0.133) p = mix(hx(25,1,31),      hx(28,1,34),    (l - 0.122) / 0.011);
    else if (l < 0.153) p = mix(hx(28,1,34),      hx(33,1,39),    (l - 0.133) / 0.020);
    else if (l < 0.176) p = mix(hx(33,1,39),      hx(37,7,45),    (l - 0.153) / 0.023);
    else if (l < 0.361) p = mix(hx(37,7,45),      hx(76,12,92),   (l - 0.176) / 0.185);
    else if (l < 0.569) p = mix(hx(76,12,92),     hx(123,36,145), (l - 0.361) / 0.208);
    else if (l < 0.80)  p = mix(hx(123,36,145),   hx(190,143,204),(l - 0.569) / 0.231);
    else                p = mix(hx(190,143,204),  vec3(1.0),      (l - 0.80) / 0.20);
    fragColor = vec4(p * c.a, c.a) * qt_Opacity;
}
