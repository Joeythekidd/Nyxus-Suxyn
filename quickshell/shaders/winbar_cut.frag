#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus Suxyn — the CUT-OUT for a window title bar (WinBars.qml).
// Where another window lies over a title-bar plate, the plate must not be drawn. This item is rendered with
// blending OFF, so it is an opaque node: it writes fully transparent pixels and its depth, and the plate
// behind it (lower in z) fails the depth test there. Whatever is ABOVE it in z still draws. The shape is the
// covering window's own rounded rectangle, so the plate shows again inside that window's rounded corners.
//   rect   the covering rectangle in this item's coordinates: x, y, w, h
//   look   corner radius, unused …
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 size;      // this item: w, h
    vec4 rect;
    vec4 look;
};
void main() {
    vec2 p = qt_TexCoord0 * size.xy;
    vec2 half_ = rect.zw * 0.5;
    float r = min(look.x, min(half_.x, half_.y));
    vec2 q = abs(p - (rect.xy + half_)) - (half_ - vec2(r));
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    if (d > 0.0)
        discard;
    fragColor = vec4(0.0);
}
