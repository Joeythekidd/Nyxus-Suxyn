#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// viewer_adjust.frag - the editor's live preview. The SAME arithmetic as _adjust() in viewer-io.py (which
// writes the saved file), stage for stage, so the picture saved is the picture shown:
//   per channel: exposure (x 2^(1.5 e)) -> shadows (+0.6 s * 4v(1-v)^2) -> highlights (+0.6 h * 4v^2(1-v))
//                -> brightness (x 1+b) -> contrast about mid-grey
//   then saturation (mix with 601 luma) -> warmth (red up / blue down) -> filter
//   (0 none, 1 mono, 2 sepia, 3 vivid, 4 fade, 5 cool, 6 noir); every stage clamped to 0..1.
// (The vignette is a separate overlay over the crop: photos_vignette.frag.)
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float bright;
    float contrast;
    float sat;
    float warm;
    float filt;
    float expo;
    float hi;
    float sh;
};
layout(binding = 1) uniform sampler2D source;
const vec3 L601 = vec3(0.299, 0.587, 0.114);
vec3 tone(vec3 v) {
    v = clamp(v * exp2(1.5 * expo), 0.0, 1.0);
    v = clamp(v + sh * 0.6 * 4.0 * v * (1.0 - v) * (1.0 - v), 0.0, 1.0);
    v = clamp(v + hi * 0.6 * 4.0 * v * v * (1.0 - v), 0.0, 1.0);
    v = clamp(v * (1.0 + bright), 0.0, 1.0);
    v = clamp((v - 0.5) * (1.0 + contrast) + 0.5, 0.0, 1.0);
    return v;
}
void main() {
    vec4 t = texture(source, qt_TexCoord0);
    vec3 c = t.a > 0.0 ? t.rgb / t.a : vec3(0.0);
    c = tone(c);
    float yLuma = dot(c, L601);
    c = clamp(mix(vec3(yLuma), c, 1.0 + sat), 0.0, 1.0);
    c = clamp(c * vec3(1.0 + 0.25 * warm, 1.0, 1.0 - 0.25 * warm), 0.0, 1.0);
    if (filt > 0.5 && filt < 1.5) {
        c = vec3(dot(c, L601));
    } else if (filt >= 1.5 && filt < 2.5) {
        c = clamp(vec3(dot(c, vec3(0.393, 0.769, 0.189)),
                       dot(c, vec3(0.349, 0.686, 0.168)),
                       dot(c, vec3(0.272, 0.534, 0.131))), 0.0, 1.0);
    } else if (filt >= 2.5 && filt < 3.5) {          // vivid
        c = clamp(mix(vec3(dot(c, L601)), c, 1.35), 0.0, 1.0);
        c = clamp((c - 0.5) * 1.12 + 0.5, 0.0, 1.0);
    } else if (filt >= 3.5 && filt < 4.5) {          // fade
        c = clamp(0.08 + c * 0.84, 0.0, 1.0);
        c = clamp(mix(vec3(dot(c, L601)), c, 0.8), 0.0, 1.0);
    } else if (filt >= 4.5 && filt < 5.5) {          // cool
        c = clamp(c * vec3(0.92, 1.0, 1.08), 0.0, 1.0);
    } else if (filt >= 5.5) {                        // noir
        float n = clamp((dot(c, L601) - 0.5) * 1.35 + 0.5, 0.0, 1.0);
        c = vec3(n);
    }
    fragColor = vec4(c * t.a, t.a) * qt_Opacity;
}
