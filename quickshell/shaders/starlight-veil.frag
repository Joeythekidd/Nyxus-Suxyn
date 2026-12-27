#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus — STARLIGHT, BEHIND THE GAS. 2026-11-12.
// starlight-add.frag with one more idea: a star behind bright nebula gas is
// washed out by it. `wall` is a small, soft copy of the wallpaper; where it is
// bright the star light is faded, where it is dark sky the star is untouched.
// Output alpha stays 0, so under Qt Quick's premultiplied source-over blend
// this still only ADDS light — the picture underneath is never darkened.
// headliner.frag remains the one star shader; this draws no star of its own.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 uFade;   // x = gas brightness where fading starts · y = where the star is gone
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D wall;
void main() {
    vec3 c = texture(source, qt_TexCoord0).rgb;
    float lum = dot(texture(wall, qt_TexCoord0).rgb, vec3(0.2126, 0.7152, 0.0722));
    float keep = 1.0 - smoothstep(uFade.x, uFade.y, lum);
    fragColor = vec4(c * keep * qt_Opacity, 0.0);
}
