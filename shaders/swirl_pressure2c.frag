#version 440
// Nyxus Suxyn — swirl sim, WARM START + the FIRST two Jacobi iterations in one pass (Q-002d, 2026-12-04).
//
// swirl_clear.frag was its own layer: 0.8 x last step's pressure (with the open top's non-finite guard),
// stored RGBA16F, read by the first Jacobi link at the four clamp-to-edge nearest neighbours of each of its
// first-iteration texels. Here that read is the clear itself — same guard, same product, the same
// round-toward-zero fp16 store (f16q) — so the first link gets the SAME bits and the solver one fewer layer
// pass per step. Built twice like the clear (NYX_OPEN_TOP = the guard, exactly where swirl_clear.frag has it).
// Bit-identity is proved by scratch/q002d-1204/harness. The rest is swirl_pressure2.frag verbatim.
//
// --- swirl_pressure2.frag's own header follows ---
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
    float value;         // the warm start factor (swirl_clear.frag `value`, reference 0.8)
};
layout(binding = 1) uniform sampler2D uPressure;   // LAST step's pressure (what swirl_clear.frag read)
layout(binding = 2) uniform sampler2D uDivergence;

// fp32 -> fp16 -> fp32 as the RGBA16F store does it, ROUND TOWARD ZERO (GLSL 330: bit ops, no packHalf2x16)
float f16q(float x) {
    float a = min(abs(x), 65504.0);
    float q = a < 6.103515625e-05 ? trunc(a * 16777216.0) * 5.9604644775390625e-08
                                  : uintBitsToFloat(floatBitsToUint(a) & 0xFFFFE000u);
    return x < 0.0 ? -q : q;
}
// swirl_clear.frag's output at the texel a sample at `uv` reads, as the clear layer stored it (.x)
float cleared(vec2 uv) {
    vec4 p = texture(uPressure, uv);
#ifdef NYX_OPEN_TOP
    if (any(isnan(p)) || any(isinf(p)) || any(greaterThan(abs(p), vec4(30000.0))))
        p = vec4(0.0);
#endif
    return f16q((value * p).x);
}
float jacobi1(vec2 uv) {
    float L = cleared(uv - vec2(texel.x, 0.0));
    float R = cleared(uv + vec2(texel.x, 0.0));
    float T = cleared(uv + vec2(0.0, texel.y));
    float B = cleared(uv - vec2(0.0, texel.y));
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
