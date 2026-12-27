#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// 12-11 (the owner: "show that plum look but keep it dark like how it shows on the widgets"): the desktop glass
// ground keeps every layer's light and depth, but its COLOUR is re-mapped by brightness onto one plum scale, so the
// full-screen size can never surface the glass's teal pool. White stays the only light.
//
// 12-18 (the owner's velvet reference: deep purple-plum and pure white, no grey): the scale is the VELVET one.
// The old scale (#080408 > #140b13 > #2c182a > #542e50 > #8c4d85 > #cca0c6) carried green at half of red and had
// red above blue, which is what read as muddy. Every stop below keeps the old stop's BRIGHTNESS (its strongest
// channel is the same number, so each layer of the glass is as light or as dark as it was) and changes only the
// hue: blue a little above red, green close to nothing. The four stops in the middle are the reference's own,
// measured: #19011f, #1c0122, #210127, #25072d, then #4c0c5c and #7b2491 on the way up to white.
//
// T-0190 (12-24, the owner: "no purple anywhere", "more black with little of the other two colors"): the velvet
// scale had blue above red at every stop, and on the desktop that is the violet glow in the corner of the starry
// sky. The scale is the 2.0 look's plum and wine now: red level with or ahead of blue at every stop, the wine
// 112,24,72 where #7b2491 stood, and no stop brighter than the velvet stop it replaced (each is about three
// quarters of it), so black leads. Positions, the lift, the toe and the dither are the numbers they were.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float lift; };
layout(binding = 1) uniform sampler2D source;
vec3 hx(float r, float g, float b) { return vec3(r, g, b) / 255.0; }
// T-0099 (PRP-0158 / PRP-0191): THE GROUND FADES INTO THE BLACK WITHOUT A STEP. Three parts.
//
// 1. Headliner.qml: the layer this reads is 16 bits a channel now. On an 8-bit layer the smallest light above black
//    is 1/255, and the lift below turns that one step into red 7 / blue 9: nothing between black and there could
//    exist, so the glow stopped at a cliff. With half floats the lift has every brightness in between to work on.
//
// 2. THE BLACK STAYS WHERE IT WAS (`toe` in main). The 8-bit layer did a second thing nobody had asked it for: it
//    rounded everything under half a level to nothing, and that is what made 31% of the Owner's sky EXACT black.
//    The glass is not nothing there (measured on a sealed render: with the 16-bit layer alone that whole area came
//    out at blue 2 to 3 and not one pixel of the frame was black any more). So the rounding is kept, as a slope and
//    not as a cliff: under half a level of the layer the ground is exactly black, as it was; from one whole level
//    up it is the lift's own curve, untouched; and across the half level in between it rises on a smoothstep. That
//    half level is where the missing levels 1 to 8 now are. On an 8-bit source (0 or a whole level, never between)
//    the toe is exactly 0 or exactly 1: the picture this shader always drew.
//
// 3. The last write. The screen is 8-bit, and a smooth slope written straight to it lands in steps again. So the
//    result leaves through one 8-bit level of TRIANGULAR noise (the sum of two uniform ones, which removes a step
//    instead of moving it), the pair T-0086 gave the paint (swirl_view.frag `ign` / `ditherTri`): fixed to the
//    screen pixel, so it does not crawl; the same on all three channels, so it has no colour; and never larger
//    than the light it is added to or than the room left above it, so exact black stays exact black, full stays
//    full, and a pixel under one level gets that much less. The noise is zero-mean: the plum scale, the lift and
//    every layer's brightness are the numbers they were.
//
// A 16-bit layer can also hold what an 8-bit one could not: more than full, less than nothing, or no number at
// all. Those are put back to what the 8-bit layer would have stored before anything is worked out from them.
// No uniform and no sampler is added: the block and the binding above are what Qt binds by name.
float ign(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}
vec3 ditherTri(vec3 pm) {
    float u = ign(gl_FragCoord.xy) * 2.0 - 1.0;
    float t = sign(u) * (1.0 - sqrt(1.0 - abs(u)));
    return max(pm + (t / 255.0) * min(vec3(1.0), min(pm, 1.0 - pm) * 255.0), 0.0);
}
void main() {
    vec4 c = texture(source, qt_TexCoord0);
    if (any(isnan(c)) || any(isinf(c))) c = vec4(0.0);
    c = clamp(c, 0.0, 1.0);
    vec3 rgb = c.a > 0.0 ? c.rgb / c.a : vec3(0.0);
    float l = max(rgb.r, max(rgb.g, rgb.b)) * 0.6 + dot(rgb, vec3(0.2126, 0.7152, 0.0722)) * 0.4;
    // `lift` (sky_glass_lift): above 1 raises the dark glass body up the scale, highlights barely move; 1 = as measured
    l = pow(clamp(l, 0.0, 1.0), 1.0 / max(lift, 0.2));
    vec3 p;
    if      (l < 0.031) p = mix(vec3(0.0),        hx(6,2,5),      l / 0.031);
    else if (l < 0.078) p = mix(hx(6,2,5),        hx(15,6,13),    (l - 0.031) / 0.047);
    else if (l < 0.122) p = mix(hx(15,6,13),      hx(23,8,19),    (l - 0.078) / 0.044);
    else if (l < 0.133) p = mix(hx(23,8,19),      hx(26,9,21),    (l - 0.122) / 0.011);
    else if (l < 0.153) p = mix(hx(26,9,21),      hx(29,10,24),    (l - 0.133) / 0.020);
    else if (l < 0.176) p = mix(hx(29,10,24),      hx(34,10,27),    (l - 0.153) / 0.023);
    else if (l < 0.361) p = mix(hx(34,10,27),      hx(70,16,46),   (l - 0.176) / 0.185);
    else if (l < 0.569) p = mix(hx(70,16,46),     hx(112,24,72), (l - 0.361) / 0.208);
    else if (l < 0.80)  p = mix(hx(112,24,72),   hx(202,122,160),(l - 0.569) / 0.231);
    else                p = mix(hx(202,122,160),  vec3(1.0),      (l - 0.80) / 0.20);
    // T-0099: black under half a level of the layer (what the 8-bit layer rounded to nothing), the lift's own curve
    // from one whole level up, a smoothstep between. Measured on what the layer stores (premultiplied), as the
    // rounding was.
    float toe = smoothstep(0.5 / 255.0, 1.0 / 255.0, max(c.r, max(c.g, c.b)));
    // dithered at the write, after the opacity (a ground shown at 40% must still get its whole level of noise, not
    // 0.4 of one). Alpha is not touched.
    vec4 o = vec4(p * (c.a * toe), c.a) * qt_Opacity;
    fragColor = vec4(ditherTri(o.rgb), o.a);
}
