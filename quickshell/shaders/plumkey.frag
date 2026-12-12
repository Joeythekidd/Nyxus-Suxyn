#version 440
// 12-11 (the owner: "show that plum look but keep it dark like how it shows on the widgets"): the desktop glass
// ground keeps every layer's light and depth, but its COLOUR is re-mapped by brightness onto the exact widget
// plum scale (#080408 > #140b13 > #2c182a > #542e50 > #8c4d85 > #cca0c6 > white), so the full-screen size can
// never surface the glass's teal pool. White stays the only light.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float lift; };
layout(binding = 1) uniform sampler2D source;
vec3 hx(float r, float g, float b) { return vec3(r, g, b) / 255.0; }
void main() {
    vec4 c = texture(source, qt_TexCoord0);
    vec3 rgb = c.a > 0.0 ? c.rgb / c.a : vec3(0.0);
    float l = max(rgb.r, max(rgb.g, rgb.b)) * 0.6 + dot(rgb, vec3(0.2126, 0.7152, 0.0722)) * 0.4;
    // `lift` (sky_glass_lift): < 1 raises the dark glass body up the plum scale, highlights barely move
    l = pow(clamp(l, 0.0, 1.0), 1.0 / max(lift, 0.2));
    vec3 p;
    if      (l < 0.031) p = mix(vec3(0.0),        hx(8,4,8),      l / 0.031);
    else if (l < 0.078) p = mix(hx(8,4,8),        hx(20,11,19),   (l - 0.031) / 0.047);
    else if (l < 0.165) p = mix(hx(20,11,19),     hx(44,24,42),   (l - 0.078) / 0.087);
    else if (l < 0.33)  p = mix(hx(44,24,42),     hx(84,46,80),   (l - 0.165) / 0.165);
    else if (l < 0.55)  p = mix(hx(84,46,80),     hx(140,77,133), (l - 0.33) / 0.22);
    else if (l < 0.80)  p = mix(hx(140,77,133),   hx(204,160,198),(l - 0.55) / 0.25);
    else                p = mix(hx(204,160,198),  vec3(1.0),      (l - 0.80) / 0.20);
    fragColor = vec4(p * c.a, c.a) * qt_Opacity;
}
