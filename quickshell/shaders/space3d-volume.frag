#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus — SPACE, AS A VOLUME. 2026-11-13.
// Not a picture. Every pixel is a ray marched through a 3D field of gas:
//   density   fbm of 3D noise (ridged for filaments), domain-warped so it
//             curls, shaped by a handful of soft masses laid out like the
//             owner's nebula picture (cloud lower-left, cloud bottom-right, a
//             diagonal band, a dark void in the middle)
//   light     stars INSIDE the gas. Each sample of gas is lit by them with
//             inverse-square falloff and is shadowed by the gas between it
//             and the light, so billows have a lit side and a dark side and
//             thick cloud in front of a light is a true silhouette
//   emission  the gas also glows by itself where it is thin and hot
//   dust      absorbing, non-glowing matter: it only takes light away
//   storm     lights that switch on inside the cloud for a fraction of a
//             second — a real flash in a real volume, shadows and all
//   galaxy    a tilted spiral disc far behind the gas, arms turning
// Output is premultiplied: rgb = light reaching the eye, a = how much of what
// is BEHIND the gas is hidden (the composite pass uses it to put the stars
// behind the cloud). Rendered small and upscaled; the gas is soft.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uTime;
    vec4 uRes;     // x,y size of THIS pass in px
    vec4 uCam;     // x drift amount · y storm rate · z gas speed · w galaxy spin
};
layout(binding = 1) uniform sampler2D noiseTex;   // 256², R(x,y) = G(x+37, y+17)

float n3(vec3 x) {
    vec3 p = floor(x), f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    vec2 uv = (p.xy + vec2(37.0, 17.0) * p.z) + f.xy;
    vec2 rg = texture(noiseTex, (uv + 0.5) / 256.0).yx;
    return mix(rg.x, rg.y, f.z);
}
float fbm4(vec3 p) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) { s += a * n3(p); p = p * 2.02 + vec3(11.3, 7.1, 3.7); a *= 0.5; }
    return s;
}
float fbm2(vec3 p) { return 0.5 * n3(p) + 0.25 * n3(p * 2.02 + vec3(11.3, 7.1, 3.7)); }
float hash1(float n) { return fract(sin(n) * 43758.5453123); }
float hash21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }

float blob(vec3 p, vec3 c, vec3 r) { vec3 q = (p - c) / r; return exp(-dot(q, q)); }
float capsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    vec3 q = (pa - ba * h) / r;
    return exp(-dot(q, q));
}

// where the gas is allowed to be (the composition)
float envelope(vec3 p) {
    float e = blob(p, vec3(-2.25, -1.05, 4.3), vec3(1.25, 1.25, 1.5));          // lower-left cloud
    e = max(e, blob(p, vec3(1.35, -1.75, 3.9), vec3(1.75, 0.85, 1.35)));         // bottom-right cloud
    e = max(e, capsule(p, vec3(-0.9, 2.5, 6.6), vec3(3.4, -0.9, 5.6), 0.62));    // the diagonal band
    e = max(e, blob(p, vec3(-2.7, 1.75, 5.4), vec3(0.75, 0.6, 0.9)) * 0.85);     // upper-left wisp
    return e;
}

// puffy noise: |2n-1| has a sharp crease wherever the noise crosses its
// middle, so summing it gives rounded lumps with dark seams between them —
// the cauliflower look of real cloud, which plain fbm never has
float billow(vec3 p, int oct) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < oct; i++) { s += a * abs(2.0 * n3(p) - 1.0); p = p * 2.07 + vec3(5.3, 11.7, 2.9); a *= 0.5; }
    return s;
}

// gas density at a point. `detail` false = the cheap version for shadow rays.
float density(vec3 p, bool detail) {
    float e = envelope(p);
    if (e < 0.02) return 0.0;
    float t = uTime * uCam.z;
    vec3 q = p * 1.05 + vec3(t * 0.010, -t * 0.006, t * 0.004);
    vec3 w = vec3(n3(q * 0.9 + 3.1), n3(q * 0.9 + 17.7), n3(q * 0.9 + 9.4)) - 0.5;   // the curl
    q += w * 0.75;
    float d;
    if (detail) {
        float b = billow(q * 1.9, 4);                                    // the lumps
        float f = fbm4(q * 4.1 + 7.0);                                   // fine grain on them
        float ridge = 1.0 - abs(2.0 * n3(q * 6.5 + 5.0) - 1.0);          // filaments
        d = b * 0.74 + f * 0.20 + ridge * ridge * ridge * 0.10;
    } else {
        d = billow(q * 1.9, 2) * 0.80 + 0.10;
    }
    // a hard-ish edge: cloud is either there or it is not
    return smoothstep(0.0, 0.16, d - (0.50 - 0.27 * e)) * e * (0.6 + 2.2 * d) * 2.4;
}
// absorbing dust: a different field, clumpier, sits in and in front of the gas
float dust(vec3 p) {
    float e = envelope(p + vec3(0.25, 0.15, -0.55));
    if (e < 0.05) return 0.0;
    float d = fbm2(p * 1.25 + vec3(31.0, 5.0, 12.0) + uTime * uCam.z * vec3(0.004, 0.003, 0.0));
    return max(d - 0.50, 0.0) * e * 7.0;
}

const int NL = 4;
// the stars inside the gas: position (xyz) and power (w)
vec4 lightPos(int i) {
    if (i == 0) return vec4(-2.05, -0.80, 4.75, 0.50);
    if (i == 1) return vec4(1.10, -1.55, 4.25, 0.55);
    if (i == 2) return vec4(1.55, 0.55, 5.95, 0.42);
    return vec4(-2.60, 1.65, 5.65, 0.30);
}
vec3 lightCol(int i) {
    if (i == 0) return vec3(0.62, 0.50, 1.00);
    if (i == 1) return vec3(1.00, 0.42, 0.80);
    if (i == 2) return vec3(1.00, 0.62, 0.92);
    return vec3(0.95, 0.45, 0.85);
}

// the storm: up to two strikes alive at once, each a point light that lives
// for a couple of seconds. Slot k keeps its own irregular schedule.
vec4 strike(int k, out vec3 col) {
    float per = (k == 0 ? 9.0 : 13.0) / max(uCam.y, 0.05);
    float st = uTime / per + float(k) * 0.37;
    float slot = floor(st);
    float h = hash1(slot * 12.9898 + float(k) * 78.233);
    float age = (fract(st) - 0.15 - 0.5 * hash1(slot * 3.71 + float(k))) * per;
    col = h < 0.5 ? vec3(0.80, 0.80, 1.0) : (h < 0.8 ? vec3(1.0, 0.75, 0.95) : vec3(0.70, 0.92, 1.0));
    if (age < 0.0 || age > 3.0 || hash1(slot * 7.13 + float(k) * 3.3) > 0.75) return vec4(0.0);
    float j1 = 0.07 + 0.06 * hash1(slot * 1.7);
    float j2 = j1 + 0.09 + 0.10 * hash1(slot * 2.9);
    float j3 = j2 + 0.12 + 0.16 * hash1(slot * 4.3);
    float env = exp(-age * 15.0) + 0.70 * step(j1, age) * exp(-(age - j1) * 17.0)
              + 0.50 * step(j2, age) * exp(-(age - j2) * 13.0)
              + 0.32 * step(j3, age) * exp(-(age - j3) * 10.0) + 0.10 * exp(-age * 2.0);
    // somewhere inside one of the cloud masses
    vec3 c = h < 0.45 ? vec3(-2.25, -1.05, 4.3) : (h < 0.85 ? vec3(1.35, -1.75, 3.9) : vec3(1.2, 0.6, 5.6));
    c += (vec3(hash1(slot * 5.1), hash1(slot * 6.7), hash1(slot * 8.3)) - 0.5) * vec3(1.3, 0.9, 1.1);
    return vec4(c, env * 9.0);
}

// the galaxy: a tilted disc far behind the gas
vec3 galaxy(vec3 ro, vec3 rd) {
    const vec3 C = vec3(5.55, 3.05, 11.5);
    vec3 nrm = normalize(vec3(0.38, 0.62, -0.69));                 // the disc's axis
    vec3 ax = normalize(cross(nrm, vec3(0.0, 0.0, 1.0)));
    vec3 ay = cross(nrm, ax);
    vec3 acc = vec3(0.0);
    for (int s = 0; s < 3; s++) {                                   // three sheets = thickness
        float off = (float(s) - 1.0) * 0.07;
        float den = dot(rd, nrm);
        float tt = (dot(C + nrm * off - ro, nrm)) / den;
        if (tt < 0.0) continue;
        vec3 h = ro + rd * tt - C;
        vec2 q = vec2(dot(h, ax), dot(h, ay));
        float r = length(q);
        if (r > 2.6) continue;
        float th = atan(q.y, q.x);
        float spin = uTime * uCam.w * 0.020;
        // two logarithmic arms, sharpened; the pattern turns
        float arm = cos(2.0 * (th - 2.3 * log(r + 0.12) - spin));
        arm = pow(0.5 + 0.5 * arm, 2.2);
        float nz = 0.6 * n3(vec3(q * 5.5, spin * 2.0 + float(s))) + 0.4 * n3(vec3(q * 2.3, 4.0));
        float nz2 = n3(vec3(q * 15.0, 3.0));
        float disc = exp(-r / 0.78) * (0.20 + 1.55 * arm * (0.55 + 0.9 * nz));
        float lanes = 1.0 - 0.75 * smoothstep(0.45, 0.75, nz2) * arm * smoothstep(0.15, 0.7, r);  // dust lanes
        float bulge = exp(-r * r / 0.020) * 2.2 + exp(-r * r / 0.11) * 0.55;
        float knots = pow(max(n3(vec3(q * 26.0, 9.0 + spin)) - 0.62, 0.0) * 2.6, 2.0) * arm * exp(-r / 0.9);
        vec3 armCol = mix(vec3(0.62, 0.38, 1.0), vec3(0.95, 0.42, 0.90), nz);
        float breathe = 1.0 + 0.10 * (n3(vec3(uTime * 0.16, 3.1, 7.7)) - 0.5) * 2.0;
        // the disc thins out to nothing; it never ends at an edge
        float fadeOut = smoothstep(2.6, 1.3, r);
        acc += (armCol * disc * lanes + vec3(1.0, 0.88, 0.94) * bulge * breathe
                + vec3(1.0, 0.70, 0.90) * knots * 2.2) * fadeOut * (s == 1 ? 0.5 : 0.25);
    }
    return acc * 2.3;
}

void main() {
    vec2 uv = (qt_TexCoord0 - 0.5) * vec2(uRes.x / uRes.y, -1.0);
    float t = uTime;
    // the camera drifts by itself, slowly, on no fixed beat
    vec3 ro = vec3((n3(vec3(t * 0.011, 1.7, 0.0)) - 0.5) * 0.55,
                   (n3(vec3(t * 0.009, 8.3, 0.0)) - 0.5) * 0.36,
                   (n3(vec3(t * 0.007, 4.4, 0.0)) - 0.5) * 0.50) * uCam.x;
    vec3 rd = normalize(vec3(uv * 1.08, 1.0));
    float yaw = (n3(vec3(t * 0.008, 2.2, 5.0)) - 0.5) * 0.030 * uCam.x;
    rd.xz = mat2(cos(yaw), -sin(yaw), sin(yaw), cos(yaw)) * rd.xz;

    vec3 sc0, sc1;
    vec4 s0 = strike(0, sc0), s1 = strike(1, sc1);

    const int STEPS = 58;
    const float T0 = 2.2, T1 = 8.2;
    float ds = (T1 - T0) / float(STEPS);
    float jit = hash21(gl_FragCoord.xy + fract(t) * 17.0);
    vec3 col = vec3(0.0);
    float T = 1.0;
    for (int i = 0; i < STEPS; i++) {
        if (T < 0.02) break;
        vec3 p = ro + rd * (T0 + (float(i) + jit) * ds);
        float d = density(p, true);
        float du = dust(p);
        if (d + du < 0.002) continue;
        // light arriving at this bit of gas
        vec3 L = vec3(0.030, 0.020, 0.052);                         // faint light from everywhere
        for (int k = 0; k < NL; k++) {
            vec4 lp = lightPos(k);
            vec3 to = lp.xyz - p;
            float r2 = dot(to, to);
            // shadow: how much gas lies between here and the light (2 samples)
            float sh = density(p + to * 0.30, false) + density(p + to * 0.65, false)
                     + dust(p + to * 0.5) * 1.5;
            L += lightCol(k) * lp.w * exp(-sh * 0.95 * sqrt(r2)) / (0.14 + r2);
        }
        if (s0.w > 0.0) { vec3 to = s0.xyz - p; float r2 = dot(to, to);
            L += sc0 * s0.w * exp(-density(p + to * 0.5, false) * 0.9 * sqrt(r2)) / (0.06 + r2); }
        if (s1.w > 0.0) { vec3 to = s1.xyz - p; float r2 = dot(to, to);
            L += sc1 * s1.w * exp(-density(p + to * 0.5, false) * 0.9 * sqrt(r2)) / (0.06 + r2); }
        // what the gas is made of: violet to magenta, by its own slow field
        float kk = n3(p * 0.55 + vec3(4.0, 9.0, 2.0));
        vec3 gasCol = mix(vec3(0.42, 0.26, 1.00), vec3(1.00, 0.24, 0.72), smoothstep(0.35, 0.70, kk));
        gasCol = mix(gasCol, vec3(0.36, 0.62, 1.00), smoothstep(0.72, 0.92, n3(p * 0.4 + 30.0)) * 0.6);
        // scattered light + its own faint glow where it is thin
        vec3 lit = gasCol * L * 1.9 + gasCol * 0.06 * exp(-d * 2.0);
        float sig = (d * 1.75 + du * 2.8) * ds;
        float a = 1.0 - exp(-sig);
        col += T * lit * (d / (d + du * 2.3 + 1e-4)) * a;
        T *= 1.0 - a;
    }
    col += T * galaxy(ro, rd);
    fragColor = vec4(col, 1.0 - T) * qt_Opacity;
}
