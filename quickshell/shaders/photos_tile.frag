#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// photos_tile.frag - one picture in the Photos grid / filmstrip / map pin: the thumbnail cropped to fill
// its cell (cover) or fitted inside it (contain), with rounded corners drawn as an anti-aliased signed
// distance - so a grid of hundreds of tiles needs no per-tile layer or mask. The picture's own colours
// are never changed (content colour); `dim` only darkens it (a pressed / selected tile).
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // the item, in px
    float radius;     // corner radius, px
    float srcAspect;  // the texture's width / height
    float dim;        // 0..1
    float fit;        // 0 = cover (crop to fill), 1 = contain
};
layout(binding = 1) uniform sampler2D source;
void main() {
    vec2 uv = qt_TexCoord0;
    float dstAspect = size.x / max(1.0, size.y);
    vec2 t = uv;
    float inside = 1.0;
    if (fit < 0.5) {
        if (srcAspect > dstAspect) t.x = 0.5 + (uv.x - 0.5) * (dstAspect / srcAspect);
        else t.y = 0.5 + (uv.y - 0.5) * (srcAspect / dstAspect);
    } else {
        if (srcAspect > dstAspect) { t.y = 0.5 + (uv.y - 0.5) * (srcAspect / dstAspect); }
        else { t.x = 0.5 + (uv.x - 0.5) * (dstAspect / srcAspect); }
        inside = step(0.0, t.x) * step(t.x, 1.0) * step(0.0, t.y) * step(t.y, 1.0);
    }
    vec4 c = texture(source, clamp(t, 0.0, 1.0)) * inside;
    vec2 p = (uv - 0.5) * size;
    vec2 q = abs(p) - (size * 0.5 - vec2(radius));
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    float a = clamp(0.5 - d, 0.0, 1.0);
    c.rgb *= (1.0 - dim);
    fragColor = c * a * qt_Opacity;
}
