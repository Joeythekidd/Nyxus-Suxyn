#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// viewer_adjust.frag - the editor's live preview. The SAME arithmetic as the saved file's (_adjust() in viewer-io.py
// for the first sliders, grade() in PhotoEditCore.py for all of it), stage for stage, so the picture saved is the
// picture shown. Every uniform at 0 leaves the picture alone, and every stage is clamped to 0..1:
//   per channel: exposure (x 2^(1.5 e)) -> shadows (+0.6 s * 4v(1-v)^2) -> highlights (+0.6 h * 4v^2(1-v))
//                -> whites (+0.3 w v^3) -> blacks (+0.3 b (1-v)^3) -> brightness (x 1+b) -> contrast about mid-grey
//                -> the curve (16 knots a channel, as distances from the straight line, Catmull-Rom between them)
//   then saturation (mix with 601 luma) -> vibrance (the same, less the more colour there already is)
//   -> warmth (red up / blue down) -> tint (green down / up)
//   -> each colour by itself (eight hues: turn, strength, lightness) -> black and white with its colour mix
//   -> filter (0 none, 1 mono, 2 sepia, 3 vivid, 4 fade, 5 cool, 6 noir)
//   -> split toning (a hue into the shadows, one into the highlights)
//   `warn` is the preview's own: it paints what is burnt out red and what is crushed blue, and is never saved.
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
    float whites;
    float blacks;
    float vib;
    float tint;
    float bwOn;
    float splitBal;
    float warn;
    vec4 split;        // shadows hue 0..1, shadows strength, highlights hue 0..1, highlights strength
    mat4 curR;         // the curve's 16 knots for red, as distances from the straight line (knot i = m[i & 3][i >> 2])
    mat4 curG;
    mat4 curB;
    mat4 hslHS;        // knots 0..7 the eight colours' hue turns, 8..15 their strengths
    mat4 hslLM;        // knots 0..7 their lightness, 8..15 their weight in black and white
};
layout(binding = 1) uniform sampler2D source;
const vec3 L601 = vec3(0.299, 0.587, 0.114);
const float HUES[9] = float[9](0.0, 30.0, 60.0, 120.0, 180.0, 240.0, 280.0, 320.0, 360.0);

float tone(float v) {
    v = clamp(v * exp2(1.5 * expo), 0.0, 1.0);
    v = clamp(v + sh * 0.6 * 4.0 * v * (1.0 - v) * (1.0 - v), 0.0, 1.0);
    v = clamp(v + hi * 0.6 * 4.0 * v * v * (1.0 - v), 0.0, 1.0);
    v = clamp(v + whites * 0.3 * v * v * v, 0.0, 1.0);
    v = clamp(v + blacks * 0.3 * (1.0 - v) * (1.0 - v) * (1.0 - v), 0.0, 1.0);
    v = clamp(v * (1.0 + bright), 0.0, 1.0);
    v = clamp((v - 0.5) * (1.0 + contrast) + 0.5, 0.0, 1.0);
    return v;
}
float knot(mat4 m, int i) { return m[i & 3][i >> 2]; }
float curve(mat4 m, float v) {
    float t = v * 15.0;
    int i = int(min(floor(t), 14.0));
    float f = t - float(i);
    float p0 = knot(m, max(i - 1, 0)), p1 = knot(m, i), p2 = knot(m, i + 1), p3 = knot(m, min(i + 2, 15));
    float d = p1 + 0.5 * f * (p2 - p0 + f * (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3 + f * (3.0 * (p1 - p2) + p3 - p0)));
    return clamp(v + d, 0.0, 1.0);
}
// where a colour stands among the eight: x = the hue in degrees, y = how much colour it has (0 for grey)
vec2 hueOf(vec3 c) {
    float mx = max(c.r, max(c.g, c.b)), mn = min(c.r, min(c.g, c.b)), d = mx - mn;
    float h = 0.0;
    if (d > 0.00001) {
        if (mx == c.r) h = mod((c.g - c.b) / d, 6.0);
        else if (mx == c.g) h = (c.b - c.r) / d + 2.0;
        else h = (c.r - c.g) / d + 4.0;
    }
    return vec2(h * 60.0, d);
}
// one of the eight-colour tables read at a hue: straight between the two colours the hue lies between
float among(mat4 m, int from, float h) {
    float v = knot(m, from);
    for (int j = 0; j < 8; j++) {
        if (h >= HUES[j] && h < HUES[j + 1]) {
            float f = (h - HUES[j]) / (HUES[j + 1] - HUES[j]);
            v = mix(knot(m, from + j), knot(m, from + ((j + 1) & 7)), f);
        }
    }
    return v;
}
vec3 hueColour(float h) {      // the full colour of a hue, h in 0..1
    return clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
}
void main() {
    vec4 t = texture(source, qt_TexCoord0);
    vec3 c = t.a > 0.0 ? t.rgb / t.a : vec3(0.0);
    c = vec3(tone(c.r), tone(c.g), tone(c.b));
    c = vec3(curve(curR, c.r), curve(curG, c.g), curve(curB, c.b));
    float yLuma = dot(c, L601);
    c = clamp(mix(vec3(yLuma), c, 1.0 + sat), 0.0, 1.0);
    float chroma = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
    c = clamp(mix(vec3(dot(c, L601)), c, 1.0 + vib * (1.0 - chroma)), 0.0, 1.0);
    c = clamp(c * vec3(1.0 + 0.25 * warm, 1.0, 1.0 - 0.25 * warm), 0.0, 1.0);
    c = clamp(c * vec3(1.0, 1.0 - 0.25 * tint, 1.0), 0.0, 1.0);
    // each colour by itself
    vec2 hc = hueOf(c);
    float w = smoothstep(0.03, 0.18, hc.y);
    float turn = among(hslHS, 0, hc.x) * w, strength = among(hslHS, 8, hc.x) * w, light = among(hslLM, 0, hc.x) * w;
    if (turn != 0.0) {
        float mx = max(c.r, max(c.g, c.b)), mn = mx - hc.y;
        c = mn + hc.y * hueColour(mod(hc.x + turn * 30.0, 360.0) / 360.0);
    }
    c = clamp(mix(vec3(dot(c, L601)), c, 1.0 + strength), 0.0, 1.0);
    c = clamp(c * (1.0 + 0.6 * light), 0.0, 1.0);
    if (bwOn > 0.5) {
        vec2 hb = hueOf(c);
        float g = dot(c, L601) * (1.0 + 0.8 * among(hslLM, 8, hb.x) * smoothstep(0.03, 0.18, hb.y));
        c = vec3(clamp(g, 0.0, 1.0));
    }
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
    if (split.y > 0.0 || split.w > 0.0) {
        float l = clamp(dot(c, L601) + 0.5 * splitBal, 0.0, 1.0);
        vec3 ts = hueColour(split.x), th = hueColour(split.z);
        c = clamp(c + (ts - dot(ts, L601)) * split.y * 0.5 * (1.0 - l) * (1.0 - l)
                    + (th - dot(th, L601)) * split.w * 0.5 * l * l, 0.0, 1.0);
    }
    if (warn > 0.5) {
        float mx = max(c.r, max(c.g, c.b)), mn = min(c.r, min(c.g, c.b));
        if (mx >= 0.998) c = vec3(1.0, 0.16, 0.22);
        else if (mn <= 0.002 && mx <= 0.02) c = vec3(0.14, 0.42, 1.0);
    }
    fragColor = vec4(c * t.a, t.a) * qt_Opacity;
}
