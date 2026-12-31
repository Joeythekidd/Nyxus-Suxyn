#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus Suxyn — NYX'S EYES IN THE BAR'S SMOKE: her picture, in the bar's own smoke, and her light (T-0352).
//
// Her shaders are loaded only while she is in the bar (NyxBarEyes.qml); with her away the bar runs what it always ran.
// There is one picture of her: her eyes, and long hair running off into the bar on both sides. It is read THROUGH
// nyx_eyes_map.frag's map, so it is bent by the bar's own air; this file uses it twice (`mode`):
//
// MODE 0 · SHE IS IN THE DYE. The pass stands between the dye splat and the dye advection (Swirl.qml § A GUEST IN
// THE FLUID): what it writes is carried, folded and thinned by the same solver step as every other wisp. The bar
// shows its smoke by THICKNESS (T = luminance / (norm x the field's mean)) and lights a soft band of it
// (Theme.sbThreadWine*: brightest near T = 0.5, dark where there is no smoke and dark where it is thick). So the
// smoke along her lines is EASED (a share a step) toward the thickness the band is brightest at, and the bar's own
// display draws her, in its own colour, at its own strength.
//   · No patch is cleared round her. Only the inside of her eyes is thinned, so that her irises can be read; all
//     other smoke of the bar's is left as it is and drifts through her.
//   · Her eyes are held firmly, in air that is eased to rest (nyx_eyes_vel.frag). Her hair is held loosely, in the
//     bar's moving air, and because its place moves with that air (the map) the smoke and what holds it never part:
//     no second copy of her, no torn edges.
//   · LETTING GO: every share goes to 0 and the map is no longer drawn back. Nothing holds her: she is ordinary
//     smoke, already moving the way the bar's smoke moves.
//
// MODE 1 · THE LIGHT OF HER VOICE. A small item over her, inside the paint's own layer (so the bar's opacity and its
// dissolving ends apply to it as they do to the smoke). Light = her picture x the smoke that is there x her voice:
// clear air gets none (the bar's glass is not touched), and smoke that drifts in front of her dims her. Only the
// smoke's own colours, never white. Alpha 0, a pure add, as the display's own (swirl_view.frag, the black shadow).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float mode;      // 0 written into the dye · 1 the light of her voice
    vec4 rect;       // the part of the paint this pass covers, as shares of it: xy corner, zw size (mode 0: 0,0,1,1)
    vec4 geo;        // xy the paint item's size, px · zw the point between her eyes, px (y down, from the item's top)
    vec4 pose;       // x scale (design px -> px) · y lids, 0 shut .. 1 open · zw where she looks, -1 .. 1
    vec4 hold;       // x share taken per step along her eyes' lines · y the same for the thinning inside her eyes
                     // z the turn of her irises, radians · w how much of her brow there is
    vec4 map;        // x the thickness the display lights brightest · y the band's half-width (0 = more smoke is more
                     // light: the paint and the fog) · z the display's own normaliser
    vec4 tone;       // rgb the dye she is made of, at luminance 1 · w her lines' strength (1 = the band's peak)
    vec4 life;       // x seconds she has been here · y how uneven her lines are, 0..1 (smoke is never an even line)
    vec4 hair;       // x share taken per step along her hair · y how much of her hair there is, 0..1
                     // w her hair's strength (1 = as strong as her lids)
    // mode 1 only
    vec4 voice;      // x her light now, 0..1 (0 = nothing is added) · y her lines · z her irises: light at full voice,
                     // as shares of full white
    vec4 cLine;      // rgb her lines' light, quiet
    vec4 cLoud;      // rgb the same on a loud syllable
    vec4 cIris;      // rgb her irises' light
};
layout(binding = 1) uniform sampler2D uSource;   // mode 0: the dye, as the splat pass left it
layout(binding = 2) uniform sampler2D uMean;     // the dye on screen (last step's), mip-mapped: its top level is the field's mean
layout(binding = 3) uniform sampler2D uMap;      // how far the air has carried her, px (nyx_eyes_map.frag)

float lum(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

// ── HER PLACE (the same text in all of her shaders: tests/test_nyx_bar_eyes_t0352.py holds them equal) ──
// Design px, y down, 0,0 the point between her eyes; `q` is one eye's own frame, +x toward the temple.
const float EYE_X = 43.0;     // each eye's centre from the middle
const float EYE_A = 27.0;     // half its width
const float IRIS_R = 9.7;
const float IRIS_Y = -1.3;    // the iris sits a little above the line through the corners
const float HAIR_X = 30.0;    // her hair starts this far out from an eye's centre,
const float HAIR_L = 205.0;   // and runs this far on into the bar
// 1 at an eye and its brow, 0 well clear of them: where her picture is held still and the air is calmed
float nearEyes(vec2 q) {
    return 1.0 - smoothstep(0.60, 1.20, length(vec2(q.x - 2.0, q.y + 6.5) / vec2(EYE_A + 12.0, 25.0)));
}
// ── end of her place ──

const float LID_UP = 9.7;     // the upper lid's rise at its highest, open: it rests over the top of the iris
const float LID_LO = 6.3;     // the lower lid's fall
const float PUPIL_R = 3.9;

float lidBase(float t) { return mix(3.6, -4.2, t); }                    // inner corner low, outer corner high
float lidUp(float x, float open) {
    float t = clamp((x + EYE_A) / (2.0 * EYE_A), 0.0, 1.0);
    float u = pow(t, 0.86);                                              // its highest point a little toward the nose
    return lidBase(t) - open * LID_UP * pow(4.0 * u * (1.0 - u), 0.72);
}
float lidLo(float x, float open) {
    float t = clamp((x + EYE_A) / (2.0 * EYE_A), 0.0, 1.0);
    float u = pow(t, 1.22);                                              // its lowest point a little toward the temple
    return lidBase(t) + (0.30 + 0.70 * open) * LID_LO * pow(4.0 * u * (1.0 - u), 0.90);
}
// a soft line of half-width w along y = f(x): the distance is taken across the line, not straight down
float along(float d, float slope, float w) {
    float x = d / (w * sqrt(1.0 + min(slope * slope, 9.0)));
    return exp(-x * x);
}
float seg(vec2 p, vec2 a, vec2 b, float w0, float w1) {                 // a stroke from a to b, thinning from w0 to w1
    vec2 ab = b - a;
    float h = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
    float x = length(p - a - ab * h) / mix(w0, w1, h);
    return exp(-x * x);
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

vec4 eyes(vec2 p, float open, vec2 gaze, float turn, float brow) {
    float inside = 0.0;
    float s = p.x < 0.0 ? -1.0 : 1.0;
    vec2 q = vec2(abs(p.x) - EYE_X, p.y);
    if (q.x < -EYE_A - 8.0 || q.x > EYE_A + 16.0 || q.y < -30.0 || q.y > 14.0) return vec4(0.0);

    float t = clamp((q.x + EYE_A) / (2.0 * EYE_A), 0.0, 1.0);
    float inX = smoothstep(-EYE_A - 1.0, -EYE_A + 2.5, q.x) * (1.0 - smoothstep(EYE_A - 0.5, EYE_A + 1.5, q.x));
    float yu = lidUp(q.x, open), yl = lidLo(q.x, open);
    float su = lidUp(q.x + 0.5, open) - lidUp(q.x - 0.5, open);
    float sl = lidLo(q.x + 0.5, open) - lidLo(q.x - 0.5, open);

    // the upper lid: the heaviest line she has, heavier toward the outer corner, and a short wing past it
    float light = along(q.y - yu, su, mix(0.95, 2.05, smoothstep(0.08, 0.92, t))) * inX;
    vec2 corner = vec2(EYE_A, lidBase(1.0));
    light = max(light, 0.94 * seg(q, corner - vec2(1.5, -0.5), corner + vec2(11.0, -6.2), 1.85, 0.40));
    // the lower lid: a fine one, from a little way out
    light = max(light, 0.42 * along(q.y - yl, sl, 0.85) * inX * smoothstep(0.16, 0.46, t));
    // the fold above the lid, only once the eye is open
    float yc = yu - (3.0 + 2.4 * sin(3.14159 * t));
    light = max(light, 0.24 * along(q.y - yc, su, 0.90) * smoothstep(0.14, 0.40, t) * (1.0 - smoothstep(0.78, 1.0, t))
                            * smoothstep(0.45, 1.0, open));
    // lashes, on the outer half: short, leaning further out the further out they stand
    for (int i = 0; i < 5; i++) {
        float k = float(i) / 4.0;
        float lx = (0.50 + 0.105 * float(i)) * 2.0 * EYE_A - EYE_A;
        vec2 root = vec2(lx, lidUp(lx, open) - 0.6);
        float lean = mix(0.18, 1.02, k);
        vec2 tip = root + vec2(sin(lean), -cos(lean)) * mix(4.0, 7.4, k) * (0.35 + 0.65 * open);
        light = max(light, 0.66 * seg(q, root, tip, 0.85, 0.40));
    }
    // her brow: one soft stroke, thinning to its outer end
    if (brow > 0.0) {
        float bt = clamp((q.x + EYE_A + 2.0) / (2.0 * EYE_A + 11.0), 0.0, 1.0);
        float by = -17.5 - 5.2 * sin(3.14159 * pow(bt, 0.74)) + 1.5 * bt;
        float bs = (-5.2 * 3.14159 * cos(3.14159 * pow(bt, 0.74)) * 0.74 * pow(max(bt, 0.02), -0.26) + 1.5) / (2.0 * EYE_A + 11.0);
        float bin = smoothstep(-EYE_A - 3.0, -EYE_A + 3.0, q.x) * (1.0 - smoothstep(EYE_A + 3.0, EYE_A + 9.5, q.x));
        light = max(light, 0.80 * brow * along(q.y - by, bs, mix(2.0, 0.75, bt)) * bin);
    }

    // inside the lids: the iris, its pupil and one small light
    inside = smoothstep(-0.9, 0.9, q.y - yu) * smoothstep(-0.9, 0.9, yl - q.y) * inX;
    float thick = 0.0, inIris = 0.0;
    if (inside > 0.0) {
        vec2 ci = vec2(s * gaze.x * 3.0, IRIS_Y + gaze.y * 1.4);
        vec2 d = q - ci;
        float r = length(d);
        float iris = 0.0;
        if (r < IRIS_R + 3.5) {
            // the rim of the iris, and its fibres: they turn slowly, as the smoke in them does (nyx_eyes_vel.frag)
            float x = (r - IRIS_R) / 1.10;
            iris = 0.86 * exp(-x * x);
            float th = atan(d.y, d.x) - turn;
            float fib = 0.5 + 0.5 * sin(th * 13.0 + 2.3 * sin(th * 3.0 - 0.5 * turn) + r * 0.55);
            float body = mix(0.30, 0.72, smoothstep(PUPIL_R, IRIS_R, r)) * (0.66 + 0.34 * fib);
            iris = max(iris, body * (1.0 - smoothstep(IRIS_R - 0.6, IRIS_R + 0.4, r)) * smoothstep(PUPIL_R - 0.5, PUPIL_R + 1.2, r));
            thick = 1.0 - smoothstep(PUPIL_R - 0.9, PUPIL_R + 0.5, r);
            vec2 c = d - vec2(-3.0 * s, -3.4);
            float spark = exp(-dot(c, c) / (1.25 * 1.25));
            iris = max(iris, 0.95 * spark);
            thick *= 1.0 - spark;
            inIris = (1.0 - smoothstep(IRIS_R + 0.5, IRIS_R + 2.5, r)) * inside;
        }
        light = max(light, iris * inside);
        thick *= inside;
    }
    return vec4(clamp(light, 0.0, 1.0), inside, thick, inIris);
}


// ── HER HAIR ──────────────────────────────────────────────────────────────────────────────────────────────────────
// Long strands from her temples out into the bar, both sides (the mirror again). The owner, of the first builder's
// drawings: the one he liked best was the one whose long hair ran off into the smoke. Fine lines, of uneven weight,
// thinning out as they go: they are what joins her to the bar, and they are the part of her the air may carry.
//   returns  light 0..1 (before `hair.w`)
float hairAt(vec2 q, float t) {
    float x = q.x - HAIR_X;
    if (x < -4.0 || x > HAIR_L || abs(q.y + 4.0) > 34.0) return 0.0;
    float grow = smoothstep(0.0, 26.0, x);
    float thin = 1.0 - smoothstep(HAIR_L * 0.45, HAIR_L, x);
    float a = 0.0;
    for (int i = 0; i < 7; i++) {
        float k = float(i);
        float h1 = hash(vec2(k, 7.3)), h2 = hash(vec2(k, 19.1)), h3 = hash(vec2(k, 31.7));
        // each strand leaves her temple at its own height, gathers a little as it goes, and waves on its own
        float y0 = mix(-26.0, 16.0, (k + 0.5) / 7.0);
        float fx = 0.024 + 0.020 * h1, ph = 6.2832 * h2, am = 3.4 + 4.6 * h3;
        float squeeze = 0.78 + 0.22 * exp(-x / 85.0);
        float y = y0 * squeeze - 5.0 * (1.0 - exp(-x / 30.0)) * (0.3 + h1) + am * grow * sin(x * fx + ph + 0.35 * sin(x * 0.011 + k));
        float dy = y0 * (-0.22 / 85.0) * exp(-x / 85.0) - (5.0 / 30.0) * exp(-x / 30.0) * (0.3 + h1)
                 + am * grow * fx * cos(x * fx + ph + 0.35 * sin(x * 0.011 + k));
        // its weight comes and goes along it, and it ends at its own length
        float wt = (0.62 + 0.38 * h2) * (0.55 + 0.45 * noise(vec2(x * 0.045 + 13.0 * k, k * 3.1 + t * 0.05)));
        float len = 1.0 - smoothstep(HAIR_L * (0.50 + 0.45 * h3), HAIR_L * (0.62 + 0.45 * h3), x);
        a = max(a, wt * len * along(q.y - y, dy, 1.25));
    }
    return a * smoothstep(-4.0, 10.0, x) * mix(1.0, 0.55, 1.0 - thin);
}

// The display's band, backwards: the thickness at which it shows `b` of its light. The band is
// (1 - smoothstep(0, half, |T - at|))^3 (swirl_view.frag, the second contour); only its thin side is used, so that
// "no light" is "no smoke".
float thickFor(float b) {
    if (map.y <= 0.0) return b * map.x;                                  // more smoke, more light
    float c = 1.0 - pow(clamp(b, 0.0, 1.0), 1.0 / 3.0);
    float x = 0.5 - sin(asin(clamp(1.0 - 2.0 * c, -1.0, 1.0)) / 3.0);    // smoothstep, backwards
    return max(map.x - map.y * x, 0.0);
}

float dither(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453) - 0.5; }

void main() {
    vec2 uv = rect.xy + qt_TexCoord0 * rect.zw;
    vec2 p = (uv * geo.xy - geo.zw) / max(pose.x, 1e-3);
    bool far = abs(p.x) > EYE_X + HAIR_X + HAIR_L + 24.0 || abs(p.y + 6.0) > 44.0;
    // her picture is read where the air has carried it from
    if (!far) p += texture(uMap, uv).xy / max(pose.x, 1e-3);
    vec2 q = vec2(abs(p.x) - EYE_X, p.y);

    if (mode > 0.5) {
        // ── the light of her voice ──
        fragColor = vec4(0.0);
        if (voice.x <= 0.0 || far) return;
        float hBar = lum(textureLod(uMean, uv, 20.0).rgb);
        float T = clamp(lum(texture(uMean, uv).rgb) / max(map.z * hBar, 1e-6), 0.0, 1.5);
        float smoke = smoothstep(0.03, 0.28, T) * (1.0 - smoothstep(0.80, 1.25, T));   // there, and not thick
        float v = clamp(voice.x, 0.0, 1.0);
        vec4 e = eyes(p, pose.y, pose.zw, hold.z, hold.w);
        float h = hairAt(q, life.x) * hair.y * hair.w;
        vec3 lit = mix(mix(cLine.rgb, cLoud.rgb, v * v) * voice.y, cIris.rgb * voice.z, e.w) * (max(e.x, 0.85 * h) * smoke * v * qt_Opacity);
        lit += dither(gl_FragCoord.xy) / 255.0 * step(0.5 / 255.0, max(lit.r, max(lit.g, lit.b)));
        fragColor = vec4(max(lit, 0.0), 0.0);
        return;
    }

    // ── she is in the dye ──
    vec4 prev = texture(uSource, qt_TexCoord0);
    fragColor = prev;
    if ((hold.x <= 0.0 && hold.y <= 0.0 && hair.x <= 0.0) || far) return;
    float mean = lum(textureLod(uMean, vec2(0.5), 20.0).rgb);
    if (!(mean > 1e-5)) return;                                          // an empty field has no thickness to speak of
    float unit = map.z * mean;                                           // dye luminance per unit of thickness
    vec4 e = eyes(p, pose.y, pose.zw, hold.z, hold.w);
    float h = hairAt(q, life.x) * hair.y * hair.w;

    // Smoke is never an even line: its weight wanders along her lines, slowly, and so does how firmly it is held.
    float n1 = noise(p * 0.21 + vec2(life.x * 0.23, -life.x * 0.11));
    float n2 = noise(p * 0.085 + vec2(-life.x * 0.09, life.x * 0.16) + 17.0);
    vec3 c = prev.rgb;
    float lineness = clamp(e.x * 1.6, 0.0, 1.0);
    // inside her lids the smoke is thinned (not where a line of hers runs), all of it in her pupils
    c *= 1.0 - clamp(max(hold.y * e.y * (1.0 - lineness), hold.x * e.z), 0.0, 1.0);
    // her eyes' lines, held firmly
    float T = thickFor(e.x * (1.0 - life.y * 0.24 * n1) * tone.w);
    c = mix(c, tone.rgb * (T * unit), clamp(hold.x * (1.0 - life.y * 0.45 * n2) * lineness * (1.0 - e.z), 0.0, 1.0));
    // her hair: brought to its thickness from either side, so it shows in clear air and through thick smoke alike
    float Th = thickFor(clamp(h * 1.45, 0.0, 1.0) * (1.0 - life.y * 0.30 * n1));
    c = mix(c, tone.rgb * (Th * unit), clamp(hair.x * clamp(h * 2.2, 0.0, 1.0) * (1.0 - lineness), 0.0, 1.0));
    fragColor = vec4(c, prev.a);
}
