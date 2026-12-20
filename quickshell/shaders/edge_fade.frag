#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus Suxyn — edge fade for the desktop widgets' edgeless scroll (ChipScroll.qml).
//
// Multiplies the scrolled content's own alpha by a soft ramp near an edge, so text
// dissolves into whatever is behind it (the widget's glass) instead of being cut on
// a line. Nothing is painted over the glass: no band, no box, no background change.
//
//   before / after   ramp length as a fraction of the item, 0 = that edge is off
//   horiz            0 = top/bottom edges (vertical list), 1 = left/right (strip)
//
// One texture read per pixel. The layer it runs on is only re-drawn when the list
// itself changes (scrolling, an item added); at rest it costs nothing.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float before;
    float after;
    float horiz;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    float t = mix(qt_TexCoord0.y, qt_TexCoord0.x, horiz);
    float a = 1.0;
    if (before > 0.0)
        a *= smoothstep(0.0, before, t);
    if (after > 0.0)
        a *= smoothstep(0.0, after, 1.0 - t);
    fragColor = texture(source, qt_TexCoord0) * a * qt_Opacity;
}
