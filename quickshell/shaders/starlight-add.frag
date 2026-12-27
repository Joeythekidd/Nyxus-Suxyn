#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus — STARLIGHT, ADDED. 2026-11-12.
// headliner.frag writes true black between its points (alpha 1), which is right
// on its own window but would bury a wallpaper drawn underneath. This pass takes
// that finished sky as a texture and emits it with alpha 0: under Qt Quick's
// premultiplied source-over blend that is result = sky + wallpaper, so only the
// light lands and the picture below is untouched. headliner.frag stays the ONE
// star shader; this never draws a star of its own.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};
layout(binding = 1) uniform sampler2D source;
void main() {
    vec3 c = texture(source, qt_TexCoord0).rgb;
    fragColor = vec4(c * qt_Opacity, 0.0);
}
