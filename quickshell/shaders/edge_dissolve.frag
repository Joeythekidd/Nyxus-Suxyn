#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Fades a layer to nothing at its TOP edge over uPx pixels (eased: a straight ramp has a visible start, and a
// visible start is a line). Premultiplied in, premultiplied out. Used by BarSeam for the glass and the paint.
//
// T-0088 (PRP-0170): this is the bar paint's LAST write, and it is the one that lands on the 8-bit screen. The
// layer it reads is already dithered by one level (swirl_view, T-0086), but it is multiplied here by the fade and
// by the layer's opacity, so that noise arrives as a fraction of a level and the write rounds in steps again:
// a slow ramp under a fade is exactly where a step is widest. So the noise is put back at full size HERE, after
// the multiply: one 8-bit level of triangular noise on the colour (the same `ign` and the same shape as
// swirl_view's `ditherTri`), fixed to the screen pixel so it does not crawl, the same on all three channels so
// it has no colour, and never larger than the light it is added to or than the room left above it. Nothing
// stays exactly nothing (a clear pixel, pure black), full stays exactly full. Alpha is not touched: the screen
// value is colour + behind * (1 - alpha), and noise on the colour alone is noise on that sum. No new uniform.
// ONLY WHERE THIS PASS HAS SCALED THE LAYER: a texel shown at full strength (no fade, no hole, opacity 1) is
// already an exact 8-bit level and leaves here as the same level, bit for bit, so a layer that is not being
// faded (the glass body, the paint below its dissolve band at opacity 1) is the picture it was.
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
float ign(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}
vec3 ditherTri(vec3 pm) {
    float u = ign(gl_FragCoord.xy) * 2.0 - 1.0;
    float t = sign(u) * (1.0 - sqrt(1.0 - abs(u)));
    return max(pm + (t / 255.0) * min(vec3(1.0), min(pm, 1.0 - pm) * 255.0), 0.0);
}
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
    float m = a * qt_Opacity;
    vec4 c = texture(source, qt_TexCoord0) * m;
    float scaled = clamp((1.0 - m) * 255.0, 0.0, 1.0);     // 0 at full strength, 1 once the multiply is a level deep
    fragColor = vec4(mix(c.rgb, ditherTri(c.rgb), scaled), c.a);
}
