#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// T-0194 (the owner, 12-24, looking at the glass planet on his desktop: "i dont like that i can see an outline
// around the whole things we shouldnt see that"): THE BALL HAS NO EDGE. PlanetSky.qml's ball is a round card of the
// shell's glass, and a card ends on a line: its seam and rim light stood at 53 of 255 on the last pixel, the glass
// at 13 inside it and the sky at 0 outside (measured on a sealed 1920x1200 render). This pass is the ball's last
// write and takes the whole card, glass and swirls together, to nothing towards its edge.
//
//   limb   how far in the fade reaches, as the height of the ball's face over its edge (0 on the edge, 1 at the
//          centre: sqrt(1 - r*r), the way a real ball turns away from the eye). The card is whole where that
//          height is over `limb` and gone where it is 0. 0.5: whole inside 0.87 of the radius, half at 0.95,
//          a three-hundredth on the last pixel of a ball 732 px across.
//   show   0 = nothing is written, 1 = the ball. PlanetSky brings the ball in with it once its swirls are formed.
//
// Nothing is painted over the sky: the card's own light and its own alpha are multiplied, so what is behind the
// ball (stars, a ground, a backdrop) shows through the faded part as it is. Premultiplied in, premultiplied out.
//
// The fade is a slow ramp on very dark glass, and that is where an 8-bit screen writes rings (one level every few
// pixels, each ring a faint outline again). So where this pass has scaled the card the colour leaves through one
// 8-bit level of triangular noise: edge_dissolve.frag's own `ign` / `ditherTri` (T-0088), fixed to the screen
// pixel so it does not crawl, the same on all three channels so it has no colour, never larger than the light it
// is added to. Exact black stays exact black; the unfaded middle is the picture it was, bit for bit.
//
// One texture read a pixel. The layer it reads is drawn again only when the swirls step.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float limb;
    float show;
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
    vec2 p = qt_TexCoord0 * 2.0 - 1.0;
    float face = sqrt(max(1.0 - dot(p, p), 0.0));          // 1 at the centre, 0 on the edge and outside it
    float t = clamp(face / max(limb, 1e-4), 0.0, 1.0);
    float s = t * t * (3.0 - 2.0 * t);
    // eased twice: a ramp that leaves the edge on a slope has a visible start, and a visible start is a line
    // (the rim light's 53 would still stand a level over the sky on the last pixel)
    float e = limb > 0.0 ? s * s : step(dot(p, p), 1.0);
    float m = e * clamp(show, 0.0, 1.0) * qt_Opacity;
    vec4 c = texture(source, qt_TexCoord0) * m;
    float scaled = clamp((1.0 - m) * 255.0, 0.0, 1.0);     // 0 at full strength, 1 once the multiply is a level deep
    fragColor = vec4(mix(c.rgb, ditherTri(c.rgb), scaled), c.a);
}
