#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// rimlight.frag - the ROSE plate in ONE pass (decision #97; PORT.md section 2; port of the draft in
// scratch/blend-1206/live/port, proven in the fence by rose-build-1206).
//   body   the dark ink body, top to foot
//   rim    the 1 px edge: the rose ramp laid corner to corner (cobalt bottom-left, rose top-right)
//   sheet  the light that rises from the foot when `lit` > 0
//   lip    the Charging line: the foot of the rim lifted toward white, fading as it climbs the sides
//   crown  the copper weave (decision #99): the upper edge of a thing that is ON is burnt copper, the foot stays rose
//   spill  the same ramp glowing on the glass under the plate
// Two numbers drive it: rim (0 rest, 1 hover / on) and lit (0 rest, litHover on hover, 1 on). `gain` is the
// brightness (on + hover 1.10, press .90), `ign` the one-shot ignite (1 -> 0 when a thing turns on).
// Same conventions as smooth.frag: analytic rounded rect, ONE device pixel of AA (fwidth), premultiplied output.
// The item is the plate grown by `margin` px on every side, so the spill has room.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // item px (plate + 2 * margin)
    float margin;     // px
    float radius;     // px
    float rim;        // 0..1
    float lit;        // 0..1
    float rimRest;    // Theme.rimRest (.46)
    float body;       // 1 = draw the ink body, 0 = light only (the caller keeps its own face)
    float small;      // 1 = chip / tab / check box profile (the light fills the whole small plate); 2 = the round play key
    float spill;      // 0..1 the spill's strength (0 = none)
    float gain;       // brightness of the light (1 = as drawn)
    float ign;        // ignite 0..1: the sheet's box starts low and bright, then climbs
    float well;       // 1 = the body is a well (wellTop -> wellFoot + inset shade), not a plate
    vec4 c0;          // ramp 0    cobalt   (heat: copper deep)
    vec4 c1;          // ramp .24  indigo
    vec4 c2;          // ramp .50  violet   (heat: copper)
    vec4 c3;          // ramp .76  magenta
    vec4 c4;          // ramp 1    rose     (heat: copper glow)
    vec4 inkTop;      // premultiplied by Qt
    vec4 inkFoot;
    float crown;      // 0..1 the copper weave on the upper rim (a thing that is ON)
    float cutTL;      // px, the etched plate's 45 degree cut, top left (0 = none)
    float cutBR;      // px, the same, bottom right
    float radiusL;    // px, the left corners when they differ (the avatar's hover plate), -1 = `radius`
    vec4 w0;          // the weave, left: copper
    vec4 w1;          // the weave, right: copper glow
};

vec3 ramp(float t) {
    t = clamp(t, 0.0, 1.0);
    if (t < 0.24) return mix(c0.rgb, c1.rgb, t / 0.24);
    if (t < 0.50) return mix(c1.rgb, c2.rgb, (t - 0.24) / 0.26);
    if (t < 0.76) return mix(c2.rgb, c3.rgb, (t - 0.50) / 0.26);
    return mix(c3.rgb, c4.rgb, (t - 0.76) / 0.24);
}
float sdBox(vec2 p, vec2 hs, float r) {
    hs = max(hs, vec2(0.5));
    r = clamp(r, 0.0, min(hs.x, hs.y));
    vec2 q = abs(p) - hs + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;   // < 0 inside
}
// the plate itself: the rounded box, less the two etched corners
float sdPlate(vec2 p, vec2 hs, float r) {
    float d = sdBox(p, hs, radiusL >= 0.0 && p.x < 0.0 ? radiusL : r);
    if (cutTL > 0.0) d = max(d, (cutTL - (p.x + hs.x) - (p.y + hs.y)) * 0.70710678);
    if (cutBR > 0.0) d = max(d, (cutBR - (hs.x - p.x) - (hs.y - p.y)) * 0.70710678);
    return d;
}
// piecewise-linear profile through four points (x ascending)
float prof(float x, vec2 a, vec2 b, vec2 c, vec2 d) {
    if (x <= a.x) return a.y;
    if (x < b.x) return mix(a.y, b.y, (x - a.x) / max(b.x - a.x, 1e-4));
    if (x < c.x) return mix(b.y, c.y, (x - b.x) / max(c.x - b.x, 1e-4));
    if (x < d.x) return mix(c.y, d.y, (x - c.x) / max(d.x - c.x, 1e-4));
    return d.y;
}

void main() {
    vec2 plate = size - 2.0 * margin;
    vec2 p = (qt_TexCoord0 - 0.5) * size;            // centre origin, px
    vec2 uv = p / plate + 0.5;                       // 0..1 across the plate (y down)
    float upPx = (0.5 * plate.y - p.y);                // px above the plate's foot

    float d = sdPlate(p, 0.5 * plate, radius);
    float w = max(fwidth(d), 1e-4);
    float outer = clamp(0.5 - d / w, 0.0, 1.0);
    float inner = clamp(0.5 - (d + 1.0) / w, 0.0, 1.0);
    float ring = outer - inner;

    // spill: soft light under the plate (cobalt left, violet middle, rose right), only outside it
    // (CSS: -6px 12px 12px -12px cobalt, 6px 12px 12px -12px rose, 0 10px 16px -10px violet x .92)
    float sA = 1.0 - smoothstep(-6.0, 6.0, sdBox(p - vec2(0.0, 12.0), 0.5 * plate - 12.0, max(radius - 12.0, 0.0)));
    float sM = 1.0 - smoothstep(-8.0, 8.0, sdBox(p - vec2(0.0, 10.0), 0.5 * plate - 10.0, max(radius - 10.0, 0.0)));
    vec3 spillCol = ramp(uv.x);
    float spillA = clamp(max(sA, 0.92 * sM), 0.0, 1.0) * lit * spill * (1.0 - outer);
    // contact shadow: 0 1px 2px rgba(0,0,0,.60)
    float shA = (1.0 - smoothstep(-2.0, 2.0, sdPlate(p - vec2(0.0, 1.0), 0.5 * plate, radius))) * 0.60 * (1.0 - outer) * body * (1.0 - well);

    // body: a plate (ink, top to foot) or a well (the caller's well colours + the inset shade 0 1px 2px)
    vec4 ink = mix(inkTop, inkFoot, clamp(uv.y, 0.0, 1.0)) * outer * body;
    if (well > 0.5) {
        float shade = (1.0 - smoothstep(0.0, 3.0, -sdPlate(p - vec2(0.0, 1.0), 0.5 * plate, radius))) * 0.85;
        ink = vec4(ink.rgb * (1.0 - shade * inner), ink.a + (1.0 - ink.a) * shade * inner * body) * 1.0;
    }

    // sheet: the ramp left to right, fading upward; it grows taller as it comes on (ignite: starts at 8 %)
    float hBox = plate.y * mix(0.56 + 0.44 * lit, 0.08, ign);
    float sheetA = small > 1.5
        ? prof(upPx, vec2(0.0, 0.95), vec2(0.26 * plate.y, 0.62), vec2(0.62 * plate.y, 0.28), vec2(plate.y, 0.06))
        : small > 0.5
        ? prof(upPx, vec2(0.0, 0.92), vec2(3.0, 0.50), vec2(0.52 * plate.y, 0.30), vec2(plate.y, 0.10))
        : (upPx < 0.60 * hBox ? prof(upPx, vec2(0.0, 0.98), vec2(8.0, 0.66), vec2(0.34 * hBox, 0.44), vec2(0.60 * hBox, 0.19))
                            : 0.19 * (1.0 - clamp((upPx - 0.60 * hBox) / (0.28 * hBox), 0.0, 1.0)));
    sheetA = clamp(sheetA, 0.0, 1.0) * lit * inner;
    float g = gain * (1.0 + 0.7 * ign);
    vec3 sheetCol = min(ramp(uv.x) * g, vec3(1.0));

    // rim: the ramp corner to corner (CSS `to top right`), rimRest at rest, full when rim = 1
    float rimA = ring * (rimRest + (1.0 - rimRest) * rim);
    float along = clamp(0.5 * (uv.x + 1.0 - uv.y), 0.0, 1.0);
    // crown: from a quarter of the way up the edge turns copper; whole at three quarters (the Charging line keeps the foot)
    float crownK = crown * smoothstep(0.25, 0.75, upPx / plate.y);
    vec3 rimCol = min(mix(ramp(along), mix(w0.rgb, w1.rgb, along), crownK) * gain, vec3(1.0));

    // lip: the foot of the ring, lifted 42 % toward white, fading as it climbs the sides
    float lipFade = small > 0.5 && small < 1.5
        ? prof(upPx / plate.y, vec2(0.0, 1.0), vec2(0.50, 0.80), vec2(0.96, 0.0), vec2(1.0, 0.0))
        : prof(upPx / plate.y, vec2(0.0, 1.0), vec2(0.30, 0.82), vec2(0.62, 0.0), vec2(1.0, 0.0));
    float lipA = ring * lipFade * lit * (1.0 - crownK);
    vec3 lipCol = min(mix(ramp(uv.x), vec3(1.0), 0.42) * g, vec3(1.0));

    // composite, premultiplied: shadow, spill, body, sheet, rim, lip
    vec4 o = vec4(0.0, 0.0, 0.0, shA);
    o = vec4(spillCol * spillA, spillA) + o * (1.0 - spillA);
    o = ink + o * (1.0 - ink.a);
    o = vec4(sheetCol * sheetA, sheetA) + o * (1.0 - sheetA);
    o = vec4(rimCol * rimA, rimA) + o * (1.0 - rimA);
    o = vec4(lipCol * lipA, lipA) + o * (1.0 - lipA);
    fragColor = o * qt_Opacity;
}
