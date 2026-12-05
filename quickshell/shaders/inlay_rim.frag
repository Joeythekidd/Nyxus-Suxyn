#version 440
// Rim light for a glass tile: a bright thin edge that runs COOL (top/left) to WARM (bottom/right), a soft inner
// glow under it, and a small specular on the top-left corner. Nothing is drawn outside the rounded rim. Additive (alpha 0). Used by InlayTile.qml.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 uSize;
    vec3 uCool;
    vec3 uWarm;
    float uRadius;
    float uHot;
};
float sdRound(vec2 p, vec2 h, float r) { vec2 q = abs(p) - h + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = (uv - 0.5) * uSize;
    float d = sdRound(p, uSize * 0.5, uRadius);
    float inside = smoothstep(0.5, -0.5, d);
    float t = smoothstep(0.05, 0.95, uv.y * 0.72 + uv.x * 0.28);
    vec3 col = mix(uCool, uWarm, t);
    float rim = exp(-pow(max(-d - 0.6, 0.0) / 1.15, 2.0));          // the lit edge, ~1.5 px
    float inner = exp(max(d, -40.0) / 5.5) * 0.30;                   // glow bleeding inward
    // No bloom outside the rim here (Q-042). This quad is exactly the tile, so "outside" only exists in the four
    // corner pockets between the rounded rim and the quad's square corners: the bloom was cut off along a square
    // and showed as a faint box around every tile. The straight edges never had it. Glow outside the tile belongs
    // to a larger sibling beneath it, not to this quad.
    float spec = exp(-length((uv - vec2(0.2, 0.14)) * uSize) / 5.0) * 0.55;
    float k = (rim * (0.95 + 0.5 * uHot) + inner * (1.0 + 0.8 * uHot)) * inside;
    vec3 c = col * k + vec3(1.0, 0.95, 1.0) * spec * inside * 0.6;
    fragColor = vec4(c, 0.0) * qt_Opacity;
}
