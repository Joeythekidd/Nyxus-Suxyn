#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Fades a layer to nothing at its TOP edge over uPx pixels (eased: a straight ramp has a visible start, and a
// visible start is a line). Premultiplied in, premultiplied out. Used by BarSeam for the glass and the paint.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uPx;
    float uH;
    float uW;
    vec4 uHole;      // x0, x1, yBottom (item px), fade px
    float uHoleOn;
};
layout(binding = 1) uniform sampler2D source;
void main() {
    float y = qt_TexCoord0.y * uH;
    float t = clamp(y / max(uPx, 1.0), 0.0, 1.0);
    float e = t * t * (3.0 - 2.0 * t);
    float a = e * e;                                   // feathered start, no line
    if (uHoleOn > 0.5) {
        // a soft-edged hole in the layer (BarSeam: the widget column stands in front of the fog's air):
        // clear between x0..x1 down to yBottom, fading back over `fade` px on every open side
        float x = qt_TexCoord0.x * uW;
        float f = max(uHole.w, 1.0);
        float hx = smoothstep(uHole.x - f, uHole.x, x) * (1.0 - smoothstep(uHole.y, uHole.y + f, x));
        float hy = 1.0 - smoothstep(uHole.z, uHole.z + f, y);
        a *= 1.0 - hx * hy;
    }
    fragColor = texture(source, qt_TexCoord0) * (a * qt_Opacity);
}
