#version 440
// Nyxus Suxyn — swirl sim, PRESSURE (Jacobi) pass, TWO iterations per pass (Q-002, 2026-12-04).
//
// Exactly two links of swirl_pressure.frag in one layer. The four first-iteration values this fragment's
// second iteration reads are recomputed here — same expression, same clamp-to-edge nearest neighbours — and
// each is put through the same fp32 -> RGBA16F store the layer between two links used to do, so 22
// iterations cost 11 layer passes instead of 22 and give the SAME bits. A layer pass is mostly CPU (render
// pass, batch renderer, driver submit); the bar's fog steps ~82 times a second, so this is ~900 fewer
// passes a second. Per pass the GPU reads 4 x 5 + 1 texels instead of 5 (a 627 x 96 field: nothing).
//
// THE STORE ROUNDS TOWARD ZERO. Proved on this machine's renderer (AMD Radeon iGPU, Mesa radeonsi, the GPU
// the shell draws on) by scratch/cpu-1204/l1jab: 11 fused links vs 22 single links from the same RGBA16F
// inputs, four seed sets including the fp16 subnormal range, every texel compared exactly: RTZ 0 of
// 4 x 60192 differ; round-to-nearest-even (what packHalf2x16 does) differs on ~90 %. packHalf2x16 is also
// not in GLSL 330, the variant Qt picks here (it failed to compile), so the rounding is done with
// floatBitsToUint, which is. On a GPU whose fp16 store rounds to nearest, this solve differs from the
// 22-link one by fp16 rounding of the intermediate (one fp16 ulp, inside the solve) — re-run the harness
// there before calling it identical.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 texel;          // xy = velocity texel size
};
layout(binding = 1) uniform sampler2D uPressure;
layout(binding = 2) uniform sampler2D uDivergence;

// fp32 -> fp16 -> fp32 as the RGBA16F store does it, ROUND TOWARD ZERO (GLSL 330: bit ops, no packHalf2x16)
float f16q(float x) {
    float a = min(abs(x), 65504.0);
    float q = a < 6.103515625e-05 ? trunc(a * 16777216.0) * 5.9604644775390625e-08
                                  : uintBitsToFloat(floatBitsToUint(a) & 0xFFFFE000u);
    return x < 0.0 ? -q : q;
}
float jacobi1(vec2 uv) {
    float L = texture(uPressure, uv - vec2(texel.x, 0.0)).x;
    float R = texture(uPressure, uv + vec2(texel.x, 0.0)).x;
    float T = texture(uPressure, uv + vec2(0.0, texel.y)).x;
    float B = texture(uPressure, uv - vec2(0.0, texel.y)).x;
    float divergence = texture(uDivergence, uv).x;
    float p = (L + R + B + T - divergence) * 0.25;
    return f16q(p);   // the RGBA16F store between the two links
}
// the texel a clamp-to-edge nearest sample at `uv` reads, as its centre
vec2 edge(vec2 uv) { return clamp(uv, 0.5 * texel.xy, vec2(1.0) - 0.5 * texel.xy); }

void main() {
    vec2 uv = qt_TexCoord0;
    float L = jacobi1(edge(uv - vec2(texel.x, 0.0)));
    float R = jacobi1(edge(uv + vec2(texel.x, 0.0)));
    float T = jacobi1(edge(uv + vec2(0.0, texel.y)));
    float B = jacobi1(edge(uv - vec2(0.0, texel.y)));
    float divergence = texture(uDivergence, uv).x;
    fragColor = vec4((L + R + B + T - divergence) * 0.25, 0.0, 0.0, 1.0);
}
