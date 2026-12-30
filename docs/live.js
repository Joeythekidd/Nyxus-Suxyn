/* The Nyxus Suxyn desktop, in the browser. Nothing here is fetched from another place and nothing is sent anywhere.
 *
 * SPDX-License-Identifier: GPL-3.0-or-later AND MIT
 * Copyright (C) 2026 Joseph Anthony - Nyxus Suxyn
 * Portions Copyright (c) 2017 Pavel Dobryakov (WebGL-Fluid-Simulation), MIT licence
 * Portions Copyright (c) 2014 David Hoskins (hash functions), MIT licence
 *
 * The shader code below is the system's own, from quickshell/shaders: headliner (the stars), swirl_* (the smoke), lockearth (the Earth).
 * Only the lines a browser writes differently are translated, by a script; the Earth's clouds come from one still picture. What feeds the smoke is Swirl.qml, in JavaScript.
 *
 * MIT licence, for the portions named above: Permission is hereby granted, free of charge, to any person obtaining a copy of this
 * software and associated documentation files (the "Software"), to deal in the Software without restriction, including without
 * limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to
 * permit persons to whom the Software is furnished to do so, subject to the following conditions: The above copyright notice and
 * this permission notice shall be included in all copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED "AS IS",
 * WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A
 * PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR
 * OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR
 * THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
(function () {
"use strict";
var doc = document, root = doc.documentElement, hero = doc.querySelector("header.open"), stage = hero && hero.querySelector(".stage"), menu = doc.querySelector("nav.top");
if (!stage) { return; }
var FS = {
  sky: `uniform float uTime;
uniform vec4 uRes;
uniform vec4 uLook;

const vec3 FIBRE = vec3(0.929412, 0.945098, 1.0);
const float REF_H = 1080.0;
float h21(vec2 p) {
vec3 p3 = fract(vec3(p.xyx) * 0.1031);
p3 += dot(p3, p3.yzx + 33.33);
return fract((p3.x + p3.y) * p3.z);
}
float pointHit(vec2 e, float d, float hard) {
float dd = dot(e, e);
if (hard > 0.5) {
float r = d - 0.5;
return step(dd, r * r);
}
float edge = 0.5 * d + 0.5;
if (dd >= edge * edge) return 0.0;
return min(edge - sqrt(dd), 1.0);
}
vec3 lattice(vec2 fc, float ca, float sa, float invCS, float cellScale,
float occ, float seed, float gauge, float t, float twinkleDepth,
float gaugeMul, float hard, float chroma) {
vec2 pr = vec2(ca * fc.x - sa * fc.y, sa * fc.x + ca * fc.y);
vec2 gi = floor(pr * invCS);
float occHash = h21(gi + seed);
if (occHash >= occ) return vec3(0.0);
vec2 j = fract(vec2(occHash * 137.13, occHash * 289.71));
vec2 cr = (gi + 0.10 + 0.80 * j) * cellScale;
vec2 cd = floor(vec2(ca * cr.x + sa * cr.y, -sa * cr.x + ca * cr.y)) + 0.5;
vec2 e = fc - cd;
float hit = pointHit(e, max(gauge * gaugeMul, 1.0), hard);
if (hit <= 0.0) return vec3(0.0);
float id = h21(gi * 7.31 + seed + 1.7);
float bri = 0.62 + 0.38 * (1.0 - id * id);
float rate = 1.60 + 3.80 * h21(gi * 1.93 + seed + 4.1);
float phase = 6.28318 * h21(gi * 3.77 + seed + 8.7);
float a = 0.5 + 0.5 * sin(t * rate + phase);
float b = 0.5 + 0.5 * sin(t * rate * 1.618034 + phase * 2.3);
float tw = 1.0 - twinkleDepth * (0.65 * a + 0.35 * b);
vec3 light = vec3(bri * tw);
if (chroma > 0.0) {
float ar = 0.5 + 0.5 * sin(t * rate + phase - chroma);
float br = 0.5 + 0.5 * sin(t * rate * 1.618034 + phase * 2.3 - chroma);
float ab = 0.5 + 0.5 * sin(t * rate + phase + chroma);
float bb = 0.5 + 0.5 * sin(t * rate * 1.618034 + phase * 2.3 + chroma);
light.r = bri * (1.0 - twinkleDepth * (0.65 * ar + 0.35 * br));
light.b = bri * (1.0 - twinkleDepth * (0.65 * ab + 0.35 * bb));
}
return light * hit;
}
float farField(vec2 fc, float ca, float sa, float invCS, float cellScale,
float occ, float seed, float gauge, float t, float twinkleDepth,
float gaugeMul, float hard, vec2 mid, float invH,
vec4 wa, vec4 wb, vec3 wp, float knot, float lo, float hi) {
vec2 pr = vec2(ca * fc.x - sa * fc.y, sa * fc.x + ca * fc.y);
vec2 gi = floor(pr * invCS);
float occHash = h21(gi + seed);
if (occHash >= occ) return 0.0;
vec2 cc = (gi + 0.5) * cellScale;
vec2 q = (vec2(ca * cc.x + sa * cc.y, -sa * cc.x + ca * cc.y) - mid) * invH;
float drift = 0.5 + 0.20 * sin(dot(q, wa.xy) + wp.x)
+ 0.17 * sin(dot(q, wa.zw) + wp.y)
+ 0.13 * sin(dot(q, wb.xy) + wp.z);
drift = clamp(drift, 0.0, 1.0);
float keep = mix(drift * drift, smoothstep(0.62, 0.86, drift), knot);
if (occHash >= occ * keep) return 0.0;
vec2 j = vec2(h21(gi * 2.71 + seed + 11.3), h21(gi * 5.13 + seed + 23.9));
vec2 cr = (gi + 0.10 + 0.80 * j) * cellScale;
vec2 cd = floor(vec2(ca * cr.x + sa * cr.y, -sa * cr.x + ca * cr.y)) + 0.5;
float hit = pointHit(fc - cd, max(gauge * gaugeMul, 1.0), hard);
if (hit <= 0.0) return 0.0;
float id = h21(gi * 7.31 + seed + 1.7);
float bri = lo + (hi - lo) * id * id;
float rate = 1.60 + 3.80 * h21(gi * 1.93 + seed + 4.1);
float phase = 6.28318 * h21(gi * 3.77 + seed + 8.7);
float a = 0.5 + 0.5 * sin(t * rate + phase);
float b = 0.5 + 0.5 * sin(t * rate * 1.618034 + phase * 2.3);
return bri * (1.0 - 0.5 * twinkleDepth * (0.65 * a + 0.35 * b)) * hit;
}
void main() {
vec2 res = uRes.xy;
vec2 fc = vec2(qt_TexCoord0.x, 1.0 - qt_TexCoord0.y) * res;
float scale = res.y / REF_H;
float gauge = max(1.0, floor(scale + 0.5)) * max(0.25, uRes.z);
float dens = clamp(uLook.y, 0.0, 2.0);
float twd = clamp(uLook.x, 0.0, 1.0);
if (uRes.w < 0.0) dens = 0.0;
float s0 = 31.0 * scale, s1 = 47.0 * scale, s2 = 71.0 * scale;
float s3 = 109.0 * scale, s4 = 157.0 * scale;
bool shipped = uLook.w >= 0.5;
float hard = (shipped || gauge < 1.5) ? 1.0 : 0.0;
float chroma = shipped ? 0.0 : 0.12;
vec3 v = vec3(0.0);
v += lattice(fc, 0.986286, 0.164990, 1.0 / s0, s0,
0.42 * dens, 907.0, gauge, uTime, twd, 0.74, hard, 0.0);
v += lattice(fc, 1.000000, 0.000000, 1.0 / s1, s1,
0.50 * dens, 3.0, gauge, uTime, twd, 0.88, hard, 0.0);
v += lattice(fc, 0.918313, 0.395856, 1.0 / s2, s2,
0.66 * dens, 61.0, gauge, uTime, twd, 1.00, hard, 0.0);
v += lattice(fc, 0.611374, 0.791341, 1.0 / s3, s3,
0.82 * dens, 137.0, gauge, uTime, twd, 1.16, hard, chroma);
v += lattice(fc, 0.325568, 0.945519, 1.0 / s4, s4,
0.90 * dens, 401.0, gauge, uTime, twd, 1.34, hard, chroma);
if (!shipped) {
float sd = 13.0 * scale, sk = 23.0 * scale;
vec2 mid = 0.5 * res;
float invH = 1.0 / res.y;
v += vec3(farField(fc, 0.615661, 0.788011, 1.0 / sd, sd,
min(0.30 * dens, 0.62), 577.0, gauge, uTime, twd, 0.50, hard, mid, invH,
vec4(3.1, 1.9, -1.7, 4.3), vec4(5.9, -2.6, 0.0, 0.0), vec3(0.7, 2.9, 4.4),
0.0, 0.07, 0.24));
v += vec3(farField(fc, -0.241922, 0.970296, 1.0 / sk, sk,
min(0.42 * dens, 0.62), 811.0, gauge, uTime, twd, 0.62, hard, mid, invH,
vec4(9.7, 5.3, -6.1, 11.9), vec4(14.3, -7.7, 0.0, 0.0), vec3(1.9, 5.1, 3.3),
1.0, 0.20, 0.52));
}
vec3 col = FIBRE * min(v, 1.0) * clamp(uLook.z, 0.0, 2.0);
fragColor = vec4(col * 1.0, 1.0);
if (uRes.w < 0.0) fragColor.a = 0.0;
}`,
  splat: `uniform float mode;
uniform float aspect;
uniform float time;
uniform vec4 sweep;
uniform vec4 sA0;
uniform vec4 sA1;
uniform vec4 sA2;
uniform vec4 sA3;
uniform vec4 sA4;
uniform vec4 sA5;
uniform vec4 sB0;
uniform vec4 sB1;
uniform vec4 sB2;
uniform vec4 sB3;
uniform vec4 sB4;
uniform vec4 sB5;
uniform vec4 sC0;
uniform vec4 sC1;
uniform vec4 sC2;
uniform vec4 sC3;
uniform vec4 sC4;
uniform vec4 sC5;
uniform vec4 dolA;
uniform vec4 dolB;
uniform vec4 pls;
uniform vec4 r0;
uniform vec4 r1;
uniform vec4 r2;
uniform vec4 r3;
uniform vec4 r4;
uniform vec4 r5;
uniform vec4 r6;
uniform vec4 tank;
uniform vec4 heat;
uniform vec4 bed;
uniform sampler2D uTarget;


vec3 sweepColor(float t) {
t = clamp(t, 0.0, 1.0) * 6.0;
if (t < 1.0) return mix(r0.rgb, r1.rgb, t);
if (t < 2.0) return mix(r1.rgb, r2.rgb, t - 1.0);
if (t < 3.0) return mix(r2.rgb, r3.rgb, t - 2.0);
if (t < 4.0) return mix(r3.rgb, r4.rgb, t - 3.0);
if (t < 5.0) return mix(r4.rgb, r5.rgb, t - 4.0);
return mix(r5.rgb, r6.rgb, t - 4.0 - 1.0);
}
vec3 mapSweep(float x, float jitter) {
float xg = pow(max(clamp(x, 0.0, 1.0), 1e-6), sweep.z);
float drift = 0.03 * sin(time * 0.13 + x * 3.0);
return sweepColor(sweep.x + (sweep.y - sweep.x) * xg + drift + jitter * 0.025);
}
float hash11(float p) {
p = fract(p * 0.1031);
p *= p + 33.33;
return fract(p * (p + p));
}
float gTexel = 1e-6;
float gauss(vec2 uv, vec2 point, float radius) {
vec2 p = uv - point;
p.x *= aspect;
float x = dot(p, p) / max(radius, gTexel);
return exp(-x) * (1.0 - smoothstep(12.0, 16.0, x));
}
vec3 stroke(vec2 uv, vec4 A, vec4 B, vec4 C) {
vec3 acc = vec3(0.0);
float n = B.x;
if (n < 0.5) return acc;
float radius = B.y;
float ds = C.x;
if (mode > 0.5 && ds <= 0.002) return acc;
int N = min(int(n), 32);
for (int i = 1; i <= N; i++) {
float t = float(i) / n;
vec2 pi = mix(A.xy, A.zw, t);
float g = gauss(uv, pi, radius);
if (mode < 0.5) {
acc += g * vec3(B.zw, 0.0);
} else {
float jit = hash11(C.y + float(i) * 7.13) - 0.5;
vec3 col = mapSweep(pi.x, jit);
acc += g * col * ds;
if (i - (i / 2) * 2 == 0 || N == 1) {
acc += gauss(uv, pi, radius * 0.20) * (col * 0.5 + 0.5) * (ds * 0.22);
}
}
}
return acc;
}
vec3 dollop(vec2 uv) {
vec3 acc = vec3(0.0);
float S = dolA.z;
if (S <= 0.001) return acc;
float R = dolB.x;
float x = dolA.x, y = dolA.y;
if (mode < 0.5) {
acc += gauss(uv, vec2(x, y), R) * vec3(dolB.yz * 5200.0 * S, 0.0);
} else {
vec3 col = mapSweep(x, hash11(dolA.w) - 0.5);
acc += gauss(uv, vec2(x, y), R * 2.6) * col * 0.7 * dolB.w;
acc += gauss(uv, vec2(x, y), R * 0.35) * vec3(0.45, 0.47, 0.5) * dolB.w;
}
for (int i = 0; i < 9; i++) {
float fi = float(i);
float a = (fi / 9.0) * 6.28318531 + hash11(dolA.w + fi) * 0.5;
if (mode < 0.5) {
float k = 1100.0 + hash11(dolA.w + fi + 31.0) * 800.0;
acc += gauss(uv, vec2(x, y), R * 1.9) * vec3(cos(a) * k * S, sin(a) * k * S, 0.0);
} else {
vec3 cc = mapSweep(x + (fi / 9.0 - 0.5) * 0.3, hash11(dolA.w + fi + 7.0) - 0.5);
acc += gauss(uv, vec2(x + cos(a) * 0.02, y + sin(a) * 0.08), R * 0.9)
* cc * 0.3 * dolB.w;
}
}
return acc;
}
vec3 pulse(vec2 uv) {
if (mode < 0.5 || pls.z <= 0.001) return vec3(0.0);
vec3 col = mapSweep(pls.x, 0.0);
return gauss(uv, pls.xy, pls.w * 1.6) * col * 0.35 * pls.z
+ gauss(uv, pls.xy, pls.w * 0.3) * vec3(0.12, 0.13, 0.14) * pls.z;
}
float laidStroke(vec2 uv, vec4 A, vec4 B, vec4 C) {
float n = B.x;
if (n < 0.5 || C.x <= 0.002) return 0.0;
float acc = 0.0;
int N = min(int(n), 32);
for (int i = 1; i <= N; i++)
acc += gauss(uv, mix(A.xy, A.zw, float(i) / n), B.y);
return acc * C.x;
}
float laid(vec2 uv) {
float a = laidStroke(uv, sA0, sB0, sC0) + laidStroke(uv, sA1, sB1, sC1)
+ laidStroke(uv, sA2, sB2, sC2) + laidStroke(uv, sA3, sB3, sC3)
+ laidStroke(uv, sA4, sB4, sC4) + laidStroke(uv, sA5, sB5, sC5);
if (dolA.z > 0.001) a += gauss(uv, dolA.xy, dolB.x * 2.6) * 0.7 * dolB.w;
if (pls.z > 0.001) a += gauss(uv, pls.xy, pls.w * 1.6) * 0.35 * pls.z;
return a;
}
void main() {
vec2 duv = qt_TexCoord0;
vec2 uv = vec2(duv.x, duv.y * tank.x - tank.y);
float gPx = max(fwidth(uv.y), 1e-5);
gTexel = gPx * gPx;
vec3 acc = vec3(0.0);
acc += stroke(uv, sA0, sB0, sC0);
acc += stroke(uv, sA1, sB1, sC1);
acc += stroke(uv, sA2, sB2, sC2);
acc += stroke(uv, sA3, sB3, sC3);
acc += stroke(uv, sA4, sB4, sC4);
acc += stroke(uv, sA5, sB5, sC5);
acc += dollop(uv);
acc += pulse(uv);
if (mode > 0.5 && heat.y > 0.0) {
float bx = uv.x * aspect * 0.9, bt = time * 0.06;
float bi = floor(bx + bt), bf = fract(bx + bt);
bf = bf * bf * (3.0 - 2.0 * bf);
float wob = mix(hash11(bi * 1.37 + 3.1), hash11((bi + 1.0) * 1.37 + 3.1), bf) - 0.5;
float top = heat.z + heat.w * wob;
acc += bed.rgb * (heat.y * smoothstep(top, top + 0.22, uv.y));
}
vec4 prev = texture(uTarget, duv);
if (any(isnan(prev)) || any(isinf(prev)) || any(greaterThan(abs(prev), vec4(30000.0))))
prev = vec4(0.0);
float a = 1.0;
if (mode > 0.5 && heat.x > 0.0) a = prev.a + (1.0 - prev.a) * clamp(laid(uv) * heat.x, 0.0, 1.0);
fragColor = vec4(prev.xyz + acc, a);
}`,
  curl: `uniform vec4 texel;
uniform sampler2D uVelocity;


void main() {
vec2 uv = qt_TexCoord0;
float L = texture(uVelocity, uv - vec2(texel.x, 0.0)).y;
float R = texture(uVelocity, uv + vec2(texel.x, 0.0)).y;
float T = texture(uVelocity, uv + vec2(0.0, texel.y)).x;
float B = texture(uVelocity, uv - vec2(0.0, texel.y)).x;
fragColor = vec4(0.5 * (R - L - T + B), 0.0, 0.0, 1.0);
}`,
  vorticity: `uniform float curl;
uniform float dt;
uniform vec4 texel;
uniform vec4 tank;
uniform vec4 lift;
uniform vec4 wind;
uniform float time;
uniform sampler2D uVelocity;
uniform sampler2D uCurl;
uniform sampler2D uDye;




float h21(vec2 p) {
vec3 p3 = fract(vec3(p.xyx) * 0.1031);
p3 += dot(p3, p3.yzx + 33.33);
return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
vec2 i = floor(p), f = fract(p);
f = f * f * (3.0 - 2.0 * f);
return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x),
mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float potential(vec2 p, float t) {
return vnoise(p + vec2(t, t * 0.37)) + 0.6 * vnoise(p * 1.9 - vec2(t * 0.71, -t * 0.53) + 17.0);
}
void main() {
vec2 uv = qt_TexCoord0;
float L = texture(uCurl, uv - vec2(texel.x, 0.0)).x;
float R = texture(uCurl, uv + vec2(texel.x, 0.0)).x;
float T = texture(uCurl, uv + vec2(0.0, texel.y)).x;
float B = texture(uCurl, uv - vec2(0.0, texel.y)).x;
float C = texture(uCurl, uv).x;
float TR = abs(texture(uCurl, uv + vec2( texel.x, texel.y)).x);
float TL = abs(texture(uCurl, uv + vec2(-texel.x, texel.y)).x);
float BR = abs(texture(uCurl, uv + vec2( texel.x, -texel.y)).x);
float BL = abs(texture(uCurl, uv - vec2( texel.x, texel.y)).x);
float aT = abs(T), aB = abs(B), aR = abs(R), aL = abs(L);
vec2 force = 0.5 * vec2(10.0 * (aT - aB) + 3.0 * ((TR - BR) + (TL - BL)),
10.0 * (aR - aL) + 3.0 * ((TR - TL) + (BR - BL))) / 16.0;
force /= length(force) + 0.0001 + 0.005 * 0.25 * (aT + aB + aR + aL);
force *= curl * C;
force.y *= -1.0;
vec2 push = force * dt;
push *= min(1.0, 500.0 / max(length(push), 1e-6));
vec2 velocity = texture(uVelocity, uv).xy + push;
if (tank.w > 0.0) {
float alt = -(uv.y * tank.x - tank.y) * tank.z;
float w = smoothstep(lift.z, max(lift.w, lift.z + 1e-3), alt);
if (w > 0.0) {
vec4 d = textureLod(uDye, uv, 1.5);
float dens = dot(d.rgb, vec3(0.299, 0.587, 0.114));
velocity.y -= (lift.x * d.a - lift.y * dens) * w * dt;
}
if (wind.x > 0.0) {
float wa = smoothstep(0.0, 36.0, alt);
if (wa > 0.0) {
vec2 p = vec2(uv.x * wind.w, uv.y * tank.x * tank.z) / max(wind.y, 1.0);
float t = time * wind.z;
const float e = 0.35;
float px1 = potential(p + vec2(e, 0.0), t), px0 = potential(p - vec2(e, 0.0), t);
float py1 = potential(p + vec2(0.0, e), t), py0 = potential(p - vec2(0.0, e), t);
velocity += vec2(py1 - py0, -(px1 - px0)) * (wind.x * wa * dt / (2.0 * e));
}
}
}
if (any(isnan(velocity)) || any(isinf(velocity))) velocity = vec2(0.0);
fragColor = vec4(clamp(velocity, -1000.0, 1000.0), 0.0, 1.0);
}`,
  divergence: `uniform vec4 texel;
uniform sampler2D uVelocity;


void main() {
vec2 uv = qt_TexCoord0;
vec2 vL = uv - vec2(texel.x, 0.0);
vec2 vR = uv + vec2(texel.x, 0.0);
vec2 vT = uv + vec2(0.0, texel.y);
vec2 vB = uv - vec2(0.0, texel.y);
float L = texture(uVelocity, vL).x;
float R = texture(uVelocity, vR).x;
float T = texture(uVelocity, vT).y;
float B = texture(uVelocity, vB).y;
vec2 C = texture(uVelocity, uv).xy;
if (vL.x < 0.0) { L = -C.x; }
if (vR.x > 1.0) { R = -C.x; }
if (vT.y > 1.0) { T = -C.y; }
if (vB.y < 0.0) { B = -C.y; }
fragColor = vec4(0.5 * (R - L + T - B), 0.0, 0.0, 1.0);
}`,
  clear: `uniform float value;
uniform sampler2D uTexture;


void main() {
vec4 p = texture(uTexture, qt_TexCoord0);
if (any(isnan(p)) || any(isinf(p)) || any(greaterThan(abs(p), vec4(30000.0))))
p = vec4(0.0);
fragColor = value * p;
}`,
  pressure: `uniform vec4 texel;
uniform sampler2D uPressure;
uniform sampler2D uDivergence;



void main() {
vec2 uv = qt_TexCoord0;
float L = texture(uPressure, uv - vec2(texel.x, 0.0)).x;
float R = texture(uPressure, uv + vec2(texel.x, 0.0)).x;
float T = texture(uPressure, uv + vec2(0.0, texel.y)).x;
float B = texture(uPressure, uv - vec2(0.0, texel.y)).x;
float divergence = texture(uDivergence, uv).x;
fragColor = vec4((L + R + B + T - divergence) * 0.25, 0.0, 0.0, 1.0);
}`,
  gradient: `uniform vec4 texel;
uniform sampler2D uPressure;
uniform sampler2D uVelocity;



void main() {
vec2 uv = qt_TexCoord0;
float L = texture(uPressure, uv - vec2(texel.x, 0.0)).x;
float R = texture(uPressure, uv + vec2(texel.x, 0.0)).x;
float T = texture(uPressure, uv + vec2(0.0, texel.y)).x;
float B = texture(uPressure, uv - vec2(0.0, texel.y)).x;
vec2 velocity = texture(uVelocity, uv).xy - vec2(R - L, T - B);
fragColor = vec4(velocity, 0.0, 1.0);
}`,
  advect: `uniform float dt;
uniform float dissipation;
uniform vec4 texel;
uniform vec4 tank;
uniform vec4 air;
uniform vec4 flow;
uniform vec4 src;
uniform sampler2D uVelocity;
uniform sampler2D uSource;



vec4 sharpened(vec2 uv, vec2 vel, vec2 coord, vec4 res, vec2 one, vec2 count) {
vec2 fwd = uv + dt * vel * texel.xy;
vec2 ret = fwd - dt * texture(uVelocity, fwd).xy * texel.xy;
vec4 hatN = texture(uSource, ret);
vec4 corr = res + 0.5 * (texture(uSource, uv) - hatN);
vec2 st = coord * count - 0.5;
vec2 c0 = (floor(st) + 0.5) * one;
vec2 c1 = c0 + one;
vec4 a = texture(uSource, c0);
vec4 b = texture(uSource, vec2(c1.x, c0.y));
vec4 c = texture(uSource, vec2(c0.x, c1.y));
vec4 d = texture(uSource, c1);
return clamp(corr, min(min(a, b), min(c, d)), max(max(a, b), max(c, d)));
}
vec4 finite(vec4 v) {
return (any(isnan(v)) || any(isinf(v))) ? vec4(0.0) : v;
}
void main() {
vec2 uv = qt_TexCoord0;
vec2 vel = texture(uVelocity, uv).xy;
vec2 coord = uv - dt * vel * texel.xy;
vec4 res = texture(uSource, coord);
if (flow.z > 0.0)
res = mix(res, sharpened(uv, vel, coord, res, src.xy, src.zw), clamp(flow.z, 0.0, 1.0));
float diss = dissipation;
float dissA = flow.y > 0.0 ? flow.y : dissipation;
if (tank.w > 0.0) {
float alt = -(uv.y * tank.x - tank.y) * tank.z;
float r = clamp(alt / max(air.y, 1.0), 0.0, 1.0);
diss *= 1.0 + air.x * (flow.x > 0.0 ? pow(r, flow.x) : r * r);
float under = uv.y * tank.x * tank.z;
diss += air.z * (1.0 - smoothstep(0.0, max(air.w, 1.0), under));
}
fragColor = finite(vec4(res.rgb / (1.0 + diss * dt), res.a / (1.0 + dissA * dt)));
}`,
  view: `uniform vec4 shadow;
uniform vec4 filament;
uniform vec4 contourTint;
uniform vec4 tank;
uniform vec4 contourTint2;
uniform sampler2D dye;
float gLod = 0.0;
float lum(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
float ign(vec2 p) {
return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}
vec3 ditherFlat(vec3 pm) {
float t = (ign(gl_FragCoord.xy) - 0.5) * 0.996;
return max(pm + (t / 255.0) * min(vec3(1.0), min(pm, 1.0 - pm) * 255.0), 0.0);
}
uniform vec2 veil;
void main() {
vec2 uv = qt_TexCoord0;
vec2 tuv = vec2(uv.x, uv.y * tank.x - tank.y);
float hC = lum(texture(dye, uv, gLod).rgb);
vec2 q = tuv * (1.0 - tuv);
if (tank.w > 0.0 && tuv.y < 0.5) q.y = mix(q.y, 0.25, tank.w);
float edge = smoothstep(0.0, 0.028, q.x) * smoothstep(0.0, 0.13, q.y);
float mask = 1.0;
if (shadow.x > 0.0) {
float hBar = lum(textureLod(dye, uv, 20.0).rgb);
float T = clamp(hC / max(shadow.z * hBar, 1e-6), 0.0, 1.5);
float g = (shadow.x / 255.0) * clamp(1.0 - shadow.y * T, 0.0, 1.0);
float contour = 0.0;
float contour2 = 0.0;
if (shadow.w > 0.0) {
float core = 1.0 - smoothstep(0.0, 0.22, abs(T - 0.6));
contour += (shadow.w / 255.0) * core * core;
}
if (filament.x > 0.0) {
float core2 = 1.0 - smoothstep(0.0, filament.z, abs(T - filament.y));
float line2 = (filament.x / 255.0) * core2 * core2 * core2;
if (contourTint2.w > 0.0) contour2 = line2; else contour += line2;
}
contour *= 0.18 + 0.82 * edge;
g *= 0.18 + 0.82 * edge;
float localD = lum(textureLod(dye, uv, 5.0 + gLod).rgb);
float halo = clamp(localD / max(shadow.z * hBar * 0.30, 1e-6), 0.0, 1.0);
float haloFloor = filament.w > 0.0 ? filament.w : 0.88;
g *= haloFloor + (1.0 - haloFloor) * halo;
vec3 lit = vec3(g) + mix(vec3(contour),
contourTint.rgb * contour * 1.35,
clamp(contourTint.w, 0.0, 1.0));
if (contourTint2.w > 0.0)
lit += contourTint2.rgb * (contour2 * (0.18 + 0.82 * edge) * 1.35 * clamp(contourTint2.w, 0.0, 1.0));
fragColor = vec4(ditherFlat(lit * mask * 1.0), 0.0);

}
float t = clamp(uv.y * veil.x / veil.y, 0.0, 1.0); float e = t * t * (3.0 - 2.0 * t);
fragColor = vec4(fragColor.rgb * (e * e * 0.40), 1.0);
}`,
  earth: `uniform vec4 uRes;
uniform vec4 uGlobe;
uniform vec4 uSun;
uniform vec4 uGeo;
uniform vec4 uBox;
uniform vec4 uOpt;
uniform sampler2D dayTex;
uniform sampler2D nightTex;
uniform sampler2D geoTex;
uniform sampler2D irTex;
uniform sampler2D radTex;






const float PI = 3.14159265359;
vec3 dirFromLatLon(float la, float lo){
return vec3(cos(la) * sin(lo), sin(la), cos(la) * cos(lo));
}
float lum(vec3 c){ return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
float satOf(vec3 c){
float mx = max(max(c.r, c.g), c.b), mn = min(min(c.r, c.g), c.b);
return mx > 0.001 ? (mx - mn) / mx : 0.0;
}
vec2 uvOf(vec3 w){
return vec2(atan(w.x, w.z) / (2.0 * PI) + 0.5,
0.5 - asin(clamp(w.y, -1.0, 1.0)) / PI);
}
float hash13(vec3 p){
p = fract(p * 0.1031);
p += dot(p, p.yzx + 33.33);
return fract((p.x + p.y) * p.z);
}
vec3 aces(vec3 x){
return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}
vec3 discUV(vec3 w, float lon0){
float lat = asin(clamp(w.y, -1.0, 1.0)), dl = atan(w.x, w.z) - lon0;
float a = 6356.752 * cos(lat), b = 6378.137 * sin(lat);
float r = 6378.137 * 6356.752 / sqrt(a * a + b * b);
vec3 sv = vec3(42164.16 - r * cos(lat) * cos(dl), -r * cos(lat) * sin(dl), r * sin(lat));
return vec3(0.5 + asin(-sv.y / length(sv)) / 0.303744, 0.5 - atan(sv.z, sv.x) / 0.303744, cos(lat) * cos(dl));
}
float gRain;
vec3 weatherAt(vec3 w, float lit, out vec4 seen){
seen = vec4(0.0); gRain = 0.0;
vec2 uv = uvOf(w);
float lat = asin(clamp(w.y, -1.0, 1.0));
float lon = atan(w.x, w.z);
float cloud = 0.0, height = 0.0, storm = 0.0;
if (uOpt.w > 0.5){
vec3 ir = texture(irTex, uv, 1.0).rgb;
float mx = max(max(ir.r, ir.g), ir.b);
float vE = dot(w, dirFromLatLon(0.0, uOpt.x));
float vW = dot(w, dirFromLatLon(0.0, -2.3911));
float vH = dot(w, dirFromLatLon(0.0, 2.4557));
float vis = 1.0;
float cov = smoothstep(0.150, 0.400, max(vE, max(vW, vH)));
if (mx > 0.02 && cov > 0.001){
float l = (ir.r + ir.g + ir.b) / 3.0;
float s = satOf(ir);
float latAdj = 0.26 * smoothstep(35.0, 72.0, abs(degrees(lat)))
+ 0.16 * (1.0 - smoothstep(0.150, 0.550, vis));
float warm = clamp((ir.r - ir.g) / max(ir.r, 0.001), 0.0, 1.0);
storm = clamp(smoothstep(0.30, 0.62, s) * smoothstep(0.10, 0.45, warm), 0.0, 1.0);
cloud = clamp(smoothstep(0.30 + latAdj, 0.72 + latAdj, l)
+ smoothstep(0.25, 0.60, s), 0.0, 1.0);
height = clamp(max(smoothstep(0.28 + latAdj, 0.85 + latAdj, l), storm), 0.0, 1.0);
cloud *= cov; height *= cov; storm *= cov;
}
}
if (uOpt.z > 0.5){
float vis = dot(w, dirFromLatLon(0.0, uOpt.x));
float e = smoothstep(0.150, 0.62, vis);
vec2 guv;
if (uBox.x > 8.0){
vec3 d = discUV(w, uOpt.x);
guv = d.xy;
e *= smoothstep(0.0, 0.03, 0.965 - guv.y);
} else {
guv = vec2((lon - uBox.x) / (uBox.y - uBox.x), (uBox.w - lat) / (uBox.w - uBox.z));
e *= smoothstep(0.0, 0.09, lon - uBox.x) * smoothstep(0.0, 0.09, uBox.y - lon)
* smoothstep(0.0, 0.09, lat - uBox.z) * smoothstep(0.0, 0.09, uBox.w - lat);
}
if (e > 0.001){
vec3 g = texture(geoTex, guv).rgb;
float mn = min(min(g.r, g.g), g.b);
float a = smoothstep(mix(0.13, 0.30, lit), mix(0.36, 0.78, lit), mn);
a *= 1.0 - smoothstep(0.22, 0.48, satOf(g));
float an = smoothstep(0.15, 0.46, g.b) * smoothstep(-0.07, -0.01, g.b - g.r);
a = mix(an, a, smoothstep(0.05, 0.60, lit));
float trust = e * smoothstep(0.30, 0.75, lit);
cloud = mix(max(cloud, a * e), a, trust);
height = max(height * mix(1.0, smoothstep(0.0, 0.5, a), trust), a * e * 0.35);
storm *= mix(1.0, smoothstep(0.0, 0.5, a), trust);
seen = vec4(g, a * e);
}
}
if (uOpt.y > 0.5){
vec2 ruv = vec2((degrees(lon) + 126.0) / 61.0, (50.0 - degrees(lat)) / 27.0);
vec2 in01 = smoothstep(vec2(0.0), vec2(0.02), ruv) * smoothstep(vec2(0.0), vec2(0.02), 1.0 - ruv);
float r = texture(radTex, ruv).r * in01.x * in01.y;
float rain = smoothstep(0.12, 0.46, r);
float heavy = smoothstep(0.50, 0.78, r);
gRain = max(rain * 0.75, heavy);
cloud = max(cloud, rain * 0.92);
height = max(height, rain * 0.45 + heavy * 0.50);
storm = max(storm, heavy);
}
return vec3(cloud, height, storm);
}
void main(){
vec2 frag = qt_TexCoord0 * uRes.xy;
vec2 p = vec2(frag.x - uRes.z, uRes.w - frag.y) / uGlobe.x;
float r2 = dot(p, p);
float T = uGlobe.y;
vec3 air = vec3(0.28, 0.55, 0.95);
float cl0 = cos(uGeo.x), sl0 = sin(uGeo.x), co0 = cos(uGeo.y), so0 = sin(uGeo.y);
vec3 sq = vec3(uSun.x * co0 - uSun.z * so0, uSun.y, uSun.x * so0 + uSun.z * co0);
vec3 sunV = vec3(sq.x, sq.y * cl0 - sq.z * sl0, sq.y * sl0 + sq.z * cl0);
vec3 col = vec3(0.0);
float a = 0.0;
if (r2 < 1.0){
float z = sqrt(1.0 - r2);
vec3 n = vec3(p, z);
float cl = cos(uGeo.x), sl = sin(uGeo.x);
vec3 q = vec3(n.x, n.y * cl + n.z * sl, n.z * cl - n.y * sl);
float co = cos(uGeo.y), so = sin(uGeo.y);
vec3 w = vec3(q.x * co + q.z * so, q.y, -q.x * so + q.z * co);
vec2 uv = uvOf(w);
vec3 day = texture(dayTex, uv).rgb;
vec3 night = texture(nightTex, uv).rgb;
float ndl = dot(w, uSun.xyz);
float lit = smoothstep(-0.10, 0.17, ndl);
float sunl = lit * (0.30 + 0.70 * pow(clamp(ndl, 0.0, 1.0), 0.70));
float dusk = smoothstep(-0.24, 0.05, ndl) * (1.0 - smoothstep(0.01, 0.33, ndl));
vec2 tx = 1.0 / vec2(textureSize(dayTex, 0));
float lon = atan(w.x, w.z);
float hL = lum(texture(dayTex, uv - vec2(tx.x, 0.0)).rgb);
float hR = lum(texture(dayTex, uv + vec2(tx.x, 0.0)).rgb);
float hD = lum(texture(dayTex, uv - vec2(0.0, tx.y)).rgb);
float hU = lum(texture(dayTex, uv + vec2(0.0, tx.y)).rgb);
vec3 east = normalize(vec3(cos(lon), 0.0, -sin(lon)));
vec3 north = cross(w, east);
vec3 bump = normalize(w - (east * (hR - hL) + north * (hU - hD)) * 2.4);
float relief = mix(1.0, clamp(dot(bump, uSun.xyz) / max(ndl, 0.06), 0.55, 1.5),
0.55 * smoothstep(0.0, 0.35, ndl));
vec3 cam = dirFromLatLon(uGeo.x, uGeo.y);
vec4 sn0, sn; vec3 wx0 = weatherAt(w, lit, sn0);
vec3 wC = normalize(w + cam * wx0.g * 0.0750);
vec3 wx = weatherAt(wC, lit, sn);
float rain = gRain;
float ch = wx.g;
float storm = wx.b;
float ice = smoothstep(0.50, 0.78, min(min(day.r, day.g), day.b));
float cloud = smoothstep(0.18, 0.66, wx.r * (1.0 - 0.85 * ice));
storm *= 1.0 - 0.90 * ice;
vec3 sTan = normalize(uSun.xyz - w * ndl);
vec3 wxS = weatherAt(normalize(wC - sTan * (0.0050 + 0.1150 * ch)
/ clamp(abs(ndl) + 0.18, 0.18, 1.0)), lit, sn0);
float shadow = 1.0 - 0.780 * wxS.r * smoothstep(0.02, 0.30, wxS.g + 0.12)
* smoothstep(-0.02, 0.28, ndl) * (1.0 - cloud * 0.55);
float puff = clamp((weatherAt(normalize(wC + sTan * 0.0100), lit, sn0).g
- weatherAt(normalize(wC - sTan * 0.0100), lit, sn0).g) * 4.80, -0.720, 0.950);
vec3 ground = mix(vec3(lum(day)) * vec3(0.60, 0.68, 0.88), day, smoothstep(0.0, 0.35, lit));
vec3 surf = ground * (0.020 + 1.22 * sunl) * relief * shadow;
surf = mix(surf, surf * vec3(1.20, 0.90, 0.72), dusk * 0.40);
float water = smoothstep(0.04, 0.16, day.b - day.r)
* (1.0 - smoothstep(0.22, 0.40, lum(day)));
surf += vec3(1.0, 0.95, 0.86)
* (0.80 * pow(max(dot(w, normalize(uSun.xyz + cam)), 0.0), 420.0)
+ 0.10 * pow(max(dot(w, normalize(uSun.xyz + cam)), 0.0), 60.0))
* water * smoothstep(0.0, 0.2, ndl) * (1.0 - cloud);
vec3 lights = max(night - vec3(0.28), vec3(0.0)) * 1.9;
float nightAmt = pow(1.0 - lit, 2.2);
surf += lights * vec3(1.0, 0.80, 0.52) * nightAmt * 2.2 * (1.0 - cloud * 0.88);
vec3 cloudCol = vec3(0.074, 0.088, 0.124) * (0.45 + 0.90 * max(ch, lum(sn.rgb) * sn.a)) * (1.0 - lit)
+ vec3(1.12 * sunl);
cloudCol *= (1.0 + puff * 0.800 * (0.25 + 0.75 * lit)) * (1.0 + 0.180 * ch);
cloudCol = mix(cloudCol, cloudCol * vec3(1.22, 0.90, 0.72), dusk * 0.55);
cloudCol += vec3(1.0, 0.80, 0.52) * lum(lights) * nightAmt * 0.9;
cloudCol *= 1.0 + storm * 0.22 * lit;
float photo = sn.a * smoothstep(0.25, 0.70, lit) * uBox.y;
cloudCol = mix(cloudCol, sn.rgb * (0.62 + 0.62 * sunl) * (1.0 + puff * 0.30), clamp(photo * 1.25, 0.0, 1.0));
cloudCol = mix(cloudCol, cloudCol * vec3(0.66, 0.72, 0.84) + vec3(0.040, 0.052, 0.082) * (1.0 - lit), rain * 0.85);
surf = mix(surf, cloudCol, clamp(cloud * mix(0.84, 0.93, lit) + rain * 0.10, 0.0, 1.0));
if (uGlobe.z > 0.5 && storm > 0.18){
vec3 cell = floor(wC * 210.0);
float seed = hash13(cell);
float rate = 0.55 + seed * 1.7;
float ph = fract(T * rate + seed * 37.0);
float fl = (exp(-ph * 26.0) + 0.55 * exp(-abs(ph - 0.07) * 60.0))
* step(0.55, hash13(cell + vec3(floor(T * rate))));
float vis = fl * storm * smoothstep(0.10, 0.42, cloud) * (1.0 - lit * 0.82);
surf += vec3(0.80, 0.88, 1.0) * vis * 2.6;
surf += vec3(0.55, 0.68, 1.0) * vis * cloud * 0.9;
}
float path = 1.0 / (z + 0.10);
surf *= exp(-vec3(0.016, 0.030, 0.058) * (path - 0.90));
float airLit = smoothstep(-0.22, 0.30, ndl);
surf += mix(air, vec3(1.0, 0.50, 0.22), dusk * 0.70) * (1.0 - exp(-0.085 * (path - 0.90))) * (0.05 + 1.05 * airLit);
col = surf;
a = 1.0;
}
float rr = sqrt(r2);
if (rr >= 1.0 && rr < 1.20){
float face = smoothstep(-0.30, 0.30, dot(normalize(vec3(p, 0.0)), sunV));
float ha = (0.85 * exp(-(rr - 1.0) * 150.0) + 0.16 * exp(-(rr - 1.0) * 26.0)) * (0.03 + 0.97 * face);
float edge = 1.0 - smoothstep(0.0, 0.42, abs(dot(normalize(vec3(p, 0.0)), sunV)));
col += mix(air, vec3(1.0, 0.55, 0.28), edge * 0.55 * step(0.0, sunV.z + 0.35)) * ha;
float glow = 0.050 * exp(-(rr - 1.0) * 120.0) * (1.0 - face);
col += vec3(0.42, 0.78, 0.62) * glow;
a = max(a, clamp(ha + glow, 0.0, 1.0));
}
col = aces(col * uGlobe.w);
col += (fract(sin(dot(frag, vec2(12.9898, 78.233)) + T) * 43758.5453) - 0.5) / 255.0;
fragColor = vec4(col * a, a) * 1.0;
}`,
  /* the horizon of the sign-in screen: its picture, the light that travels along its edge, and its curve, which scrolling takes away */
  horizon: `uniform sampler2D pic;
uniform vec4 at;      // px size x y, the edge's height in px, the picture's scale
uniform vec4 look;    // the light: its reach along the edge, its strength, the ground's strength, how flat the curve is
uniform float fade;
float bow(float x) { float d = x - 960.0; return 5340.0 - sqrt(max(5340.0 * 5340.0 - d * d, 0.0)); }
void main() {
  vec2 px = qt_TexCoord0 * at.xy;
  float x = (px.x - 0.5 * at.x) / at.w + 960.0;
  float up = (px.y - at.z) / at.w;                       // under the edge > 0
  float y = 201.0 + bow(x) * look.w + up * (up < 0.0 ? 1.0 + 3.0 * look.w : 1.0);
  float edge = y - 201.0 - bow(x);
  vec2 uv = vec2(x / 1920.0, y / 380.0);
  float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
  vec3 c = texture(pic, uv).rgb * inside * smoothstep(0.0, 26.0, y);
  float along = abs(x - 960.0) / 960.0;
  float light = look.y * (1.0 - smoothstep(look.x - 0.35, look.x, along));
  float ground = smoothstep(1.0, 9.0, edge);
  c *= light * mix(1.0, look.z, ground);
  fragColor = vec4(c, smoothstep(0.0, 1.5, edge)) * fade;
}`
};
function clamp(x, a, b) { return x < a ? a : x > b ? b : x; }
function ease(a, b, x) { x = clamp((x - a) / (b - a), 0, 1); return x * x * (3 - 2 * x); }
function mix(a, b, t) { return a + (b - a) * t; }

/* ── a small hand for WebGL2 ─────────────────────────────────────────────────────────────────────────────────────────────── */
function Glass(cv, alpha) {
  var g = cv.getContext("webgl2", { alpha: alpha, antialias: false, depth: false, stencil: false, premultipliedAlpha: true, powerPreference: "high-performance" });
  if (!g) { return null; }
  var vs = make(g.VERTEX_SHADER, "#version 300 es\nuniform vec4 part; out vec2 qt_TexCoord0;\nvoid main() { vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0); qt_TexCoord0 = part.xy + p * part.zw; }");
  function make(kind, text) {
    var s = g.createShader(kind); g.shaderSource(s, text); g.compileShader(s);
    if (!g.getShaderParameter(s, g.COMPILE_STATUS) && !g.isContextLost()) { throw new Error(g.getShaderInfoLog(s) || "shader"); }
    return s;
  }
  var me = { g: g };
  me.program = function (text) {
    var p = g.createProgram(), at = {}, n, i, u;
    g.attachShader(p, vs); g.attachShader(p, make(g.FRAGMENT_SHADER, "#version 300 es\nprecision highp float; precision highp int; precision highp sampler2D;\nin vec2 qt_TexCoord0; out vec4 fragColor;\n" + text)); g.linkProgram(p);
    if (!g.getProgramParameter(p, g.LINK_STATUS) && !g.isContextLost()) { throw new Error(g.getProgramInfoLog(p) || "program"); }
    n = g.getProgramParameter(p, g.ACTIVE_UNIFORMS) || 0;
    for (i = 0; i < n; i++) { u = g.getActiveUniform(p, i); at[u.name] = { to: g.getUniformLocation(p, u.name), kind: u.type }; }
    return function (values, target, part) {      // draws one full pass
      var unit = 0, k, v, h;
      g.useProgram(p); g.bindFramebuffer(g.FRAMEBUFFER, target ? target.f : null);
      g.viewport(0, 0, target ? target.w : cv.width, target ? target.h : cv.height);
      g.uniform4fv(at.part.to, part || (target ? [0, 0, 1, 1] : [0, 1, 1, -1]));
      for (k in values) {
        h = at[k]; if (!h) { continue; } v = values[k];
        if (h.kind === g.SAMPLER_2D) { g.activeTexture(g.TEXTURE0 + unit); g.bindTexture(g.TEXTURE_2D, v.t || v); g.uniform1i(h.to, unit++); }
        else if (h.kind === g.FLOAT) { g.uniform1f(h.to, v); }
        else if (h.kind === g.FLOAT_VEC2) { g.uniform2fv(h.to, v); }
        else { g.uniform4fv(h.to, v); }
      }
      g.drawArrays(g.TRIANGLES, 0, 3);
    };
  };
  me.field = function (w, h, levels) {
    var t = g.createTexture(), f = g.createFramebuffer(), w2 = g.LINEAR;
    g.bindTexture(g.TEXTURE_2D, t); g.texStorage2D(g.TEXTURE_2D, levels ? Math.floor(Math.log2(Math.max(w, h))) + 1 : 1, g.RGBA16F, w, h);
    g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, levels ? g.LINEAR_MIPMAP_LINEAR : w2); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MAG_FILTER, w2);
    g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE);
    g.bindFramebuffer(g.FRAMEBUFFER, f); g.framebufferTexture2D(g.FRAMEBUFFER, g.COLOR_ATTACHMENT0, g.TEXTURE_2D, t, 0);
    if (g.checkFramebufferStatus(g.FRAMEBUFFER) !== g.FRAMEBUFFER_COMPLETE) { throw new Error("no float target"); }
    g.clearColor(0, 0, 0, 0); g.clear(g.COLOR_BUFFER_BIT);
    if (levels) { g.generateMipmap(g.TEXTURE_2D); }
    return { t: t, f: f, w: w, h: h, levels: levels, free: function () { g.deleteTexture(t); g.deleteFramebuffer(f); } };
  };
  return me;
}

/* ── the smoke of the bar: BarSeam.qml's settings, Swirl.qml's hand ──────────────────────────────────────────────────────── */
var RAMP = [[.7804, .7633, .7786], [.0196, .0157, .0275], [.0196, .0157, .0275], [.0196, .0157, .0275], [.0196, .0157, .0275], [.2563, .0424, .3108], [.9026, .8835, .8993]];
function Smoke(cv) {
  var G = Glass(cv, false); if (!G) { throw new Error("no webgl2"); }
  var g = G.g; if (!g.getExtension("EXT_color_buffer_float") && !g.getExtension("EXT_color_buffer_half_float")) { throw new Error("no float target"); }
  var P = {}, F = null, TANK = 168, HEAD = 126, HIGH = TANK + HEAD, k = HIGH / TANK, wide = 0, asp = 1, time = 0, slots, stir, next = 0, painted = -1e9, pulse = null, drop = null, burst = null;
  ["splat", "curl", "vorticity", "divergence", "clear", "pressure", "gradient", "advect", "view"].forEach(function (n) { P[n] = G.program(FS[n]); });
  var SPOT = .15 * .15, DYE = .8 * 1.4, FORCE = 5600, tank = [k, k - 1, TANK, 1], zero = [0, 0, 0, 0];
  function fit(short, cap) { var w = asp >= 1 ? short * asp : short, h = asp >= 1 ? short : short / asp, s = Math.min(1, cap / Math.max(w, h)); return [Math.max(8, Math.round(w * s)), Math.max(8, Math.round(Math.max(8, Math.round(h * s)) * k))]; }
  function build(w, fine) {
    if (F) { [F.v, F.v1, F.c, F.w, F.d, F.p, F.q, F.g, F.y, F.y1].forEach(function (x) { x.free(); }); }
    wide = w; asp = w / TANK; var a = fit(96, 1024), b = fit(224 * fine, 2304 * fine);
    function n() { return G.field(a[0], a[1]); }
    F = { v: n(), v1: n(), c: n(), w: n(), d: n(), p: n(), q: n(), g: n(), y: G.field(b[0], b[1], true), y1: G.field(b[0], b[1]) };
    slots = [0, 1, 2, 3, 4, 5].map(function () { return null; });
    stir = [[.110, .083], [.073, .127], [.051, .061]].map(function (f) { return { wx: f[0], wy: f[1], a: Math.random() * 6.28, b: Math.random() * 6.28, c: Math.random() * 6.28, on: false, x: 0, y: 0 }; });
    next = time + 1.6 + Math.random() * 2.4;
  }
  function stroke(i, x0, y0, x1, y1, dx, dy, strength, force, wideness) {
    var r = SPOT * (wideness || 1), far = Math.hypot((x1 - x0) * (asp >= 1 ? asp : 1), (y1 - y0) * (asp < 1 ? 1 / asp : 1)); if (far > 1.6) { slots[i] = null; return; }
    var n = clamp(Math.ceil(far / (.42 * Math.sqrt(r))), 1, 32), vs = FORCE * force / Math.sqrt(n), ds = .75 * strength * DYE / Math.pow(n, .3);
    if (asp < 1) { dx *= asp; } else { dy /= asp; }
    slots[i] = [[x0, y0, x1, y1], [n, r, dx * vs, dy * vs], [ds, Math.random() * 97, 0, 0]]; if (ds > .002) { painted = time; }
  }
  var hand = null, last = null, felt = -1e9;       // where the pointer is and was along the bar, 0 to 1
  function pointer() {      // once a step, as Swirl.qml does it: one stroke from where it was to where it is
    slots[0] = null; if (hand === null) { return; }
    if (last !== null && hand !== last) { var dx = hand - last; stroke(0, last, .32, hand, .32, dx, 0, Math.min(1.3, .5 + 5 * Math.abs(dx * asp)), 1.21); }
    last = hand;
  }
  function io(u) { return u < .5 ? 2 * u * u : 1 - Math.pow(-2 * u + 2, 2) / 2; }
  var PATHS = [[4, 0, .55, function (e) { return [.04 + .92 * io(e), .5 + .30 * Math.sin(e * 6.5)]; }], [5, .06, .62, function (e) { return [.96 - .92 * io(e), .5 - .28 * Math.sin(e * 7 + .8)]; }],
               [4, .58, 1, function (e) { return [.04 + .92 * e, .5 + .20 * Math.sin(e * 11) * (1 - .4 * e)]; }]], DROPS = [[.42, .22, .50], [.62, .52, .45], [.86, .78, .55]];
  function ambient() {
    var damp = time - painted < .6 ? .35 : 1, i, s, env, x, y;
    for (i = 0; i < 3; i++) {
      s = stir[i]; env = .3 + .7 * (.5 + .5 * Math.sin(.09 * time + s.c));
      x = .5 + .46 * (2 / Math.PI) * Math.asin(Math.sin(s.wx * time * 6.28 + s.a)); y = .5 + .32 * Math.sin(s.wy * time * 6.28 + s.b);
      if (s.on) { var vx = x - s.x, vy = y - s.y; stroke(1 + i, s.x, s.y, x, y, vx * .1 - vy * .9 + .042, vy * .1 + vx * .9 + .032, .48 * env, .86 * env * damp, 1.15); }
      s.x = x; s.y = y; s.on = true;
    }
    if (time > next) { next = time + 2.2 + Math.random() * 3.6; s = stir[Math.floor(Math.random() * 3)]; pulse = [s.x, s.y, DYE, SPOT]; }
  }
  function opening() {
    slots[4] = slots[5] = null; if (!burst) { return; }
    var t = (time - burst.at) / 3.4; if (t < 0) { return; } if (t >= 1) { burst = null; return; }
    PATHS.forEach(function (p, i) {
      if (t < p[1] || t > p[2]) { return; }
      var q = p[3]((t - p[1]) / (p[2] - p[1])), o = burst.last[i]; if (o) { stroke(p[0], o[0], o[1], q[0], q[1], q[0] - o[0], q[1] - o[1], .55, 1, .75); } burst.last[i] = q;
    });
    DROPS.forEach(function (d, i) { if (!burst.done[i] && t >= d[0]) { burst.done[i] = true; drop = [d[1], d[2], .55]; painted = time; } });
  }
  function step(real) {
    var dt = Math.min(real, 1 / 30) * .4, i, s, u, x; time += dt;                                   // 0.4: the speed the bar ships with
    pointer(); ambient(); opening();
    var tx = [1 / F.v.w, 1 / F.v.h, 0, 0];
    u = { aspect: asp, time: time, sweep: [0, 1, 1.35, 0], tank: tank, bed: zero, heat: [1, 0, -.09, .16],
          dolA: drop ? [drop[0], drop[1], drop[2], Math.random() * 97] : zero, dolB: drop ? [SPOT, 0, 0, DYE * drop[2]] : zero, pls: pulse || zero };
    for (i = 0; i < 7; i++) { u["r" + i] = RAMP[i].concat(1); }
    for (i = 0; i < 6; i++) { s = slots[i]; u["sA" + i] = s ? s[0] : zero; u["sB" + i] = s ? s[1] : zero; u["sC" + i] = s ? s[2] : zero; }
    drop = pulse = null;
    g.disable(g.BLEND);
    u.mode = 0; u.uTarget = F.v; P.splat(u, F.v1);
    P.curl({ texel: tx, uVelocity: F.v1 }, F.c);
    P.vorticity({ texel: tx, curl: 77.5, dt: dt, tank: tank, lift: [110, 220, 0, 40], wind: [26, 190, .08, wide], time: time, uVelocity: F.v1, uCurl: F.c, uDye: F.y }, F.w);
    P.divergence({ texel: tx, uVelocity: F.w }, F.d);
    P.clear({ texel: tx, value: .8, uTexture: F.p }, F.q); x = F.p; F.p = F.q; F.q = x;
    for (i = 0; i < 22; i++) { P.pressure({ texel: tx, uPressure: F.p, uDivergence: F.d }, F.q); x = F.p; F.p = F.q; F.q = x; }
    P.gradient({ texel: tx, uPressure: F.p, uVelocity: F.w }, F.g);
    P.advect({ texel: tx, dt: dt, dissipation: .12, tank: tank, air: [30, 110, 6, 30], flow: [.5, 0, 0, 0], src: [1 / F.v.w, 1 / F.v.h, F.v.w, F.v.h], uVelocity: F.g, uSource: F.g }, F.v);
    u.mode = 1; u.uTarget = F.y; P.splat(u, F.y1);
    P.advect({ texel: tx, dt: dt, dissipation: .36, tank: tank, air: [12, 110, 6, 30], flow: [1, 1.2, 1, 0], src: [1 / F.y.w, 1 / F.y.h, F.y.w, F.y.h], uVelocity: F.v, uSource: F.y1 }, F.y);
    g.bindTexture(g.TEXTURE_2D, F.y.t); g.generateMipmap(g.TEXTURE_2D);
  }
  function show() {      // the 84 lines of it that stand in the bar
    g.disable(g.BLEND);
    P.view({ dye: F.y, tank: tank, size: [wide, HIGH, 1 / F.y.w, 1 / F.y.h], shadow: [.5, .85, 1.55, 10 / (1.35 * .4)], filament: [26 / (1.35 * .4), .5, .55, .12],
             contourTint: [1, .34, .70, 1], contourTint2: [1, 24 / 112, 72 / 112, 1], veil: [HIGH, 170] }, null, [0, (HEAD + 84) / HIGH, 1, -84 / HIGH]);
  }
  return {
    size: function (w, fine) { if (Math.abs(w - wide) > 2 || fine !== this.fine) { build(w, fine); this.fine = fine; } }, fine: 1,
    light: function () { burst = { at: time + .02, last: {}, done: {} }; },
    feel: function (x) { var t = performance.now(); if (t - felt >= 80) { felt = t; hand = x; } },      // BarSeam.qml: at most every 80 ms, and always at one height
    leave: function () { hand = last = null; }, step: step, show: show, ready: function () { return !!F; }, lost: function () { return g.isContextLost(); }, finish: function () { g.finish(); }
  };
}

/* ── the sky: the stars of the desktop, and before them the horizon of the sign-in screen ────────────────────────────────── */
function Sky(cv) {
  var G = Glass(cv, false); if (!G) { throw new Error("no webgl2"); }
  var g = G.g, stars = G.program(FS.sky), horizon = G.program(FS.horizon), pic = g.createTexture(), has = false, t = 0, dens = 1.65, size = 1;
  g.bindTexture(g.TEXTURE_2D, pic); g.texImage2D(g.TEXTURE_2D, 0, g.RGBA, 1, 1, 0, g.RGBA, g.UNSIGNED_BYTE, new Uint8Array([0, 0, 0, 255]));
  g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, g.LINEAR); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MAG_FILTER, g.LINEAR);
  g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE);
  return {
    put: function (src) { g.bindTexture(g.TEXTURE_2D, pic); g.texImage2D(g.TEXTURE_2D, 0, g.RGB, g.RGB, g.UNSIGNED_BYTE, src); has = true; },
    has: function () { return has; },
    draw: function (dt, bright, hz) {
      var s = [cv.width, cv.height, size, 0]; t = (t + dt) % 3600;
      g.disable(g.BLEND); stars({ uTime: t, uRes: s, uLook: [.45, dens, 1.6 * bright, 0] }, null);
      g.enable(g.BLEND);
      if (hz) { g.blendFunc(g.ONE, g.ONE_MINUS_SRC_ALPHA); horizon({ pic: pic, at: [cv.width, cv.height, hz.y, hz.s], look: [hz.reach, hz.light, hz.ground, hz.flat], fade: hz.fade }, null); }
    },
    few: function (d, s) { dens = d; size = s; },
    find: function (pts, far) {      // the stars that are there: for each place the best bright one close to it, none twice
      var x0 = 1e9, y0 = 1e9, x1 = 0, y1 = 0, w, h, px, used = {};
      pts.forEach(function (p) { x0 = Math.min(x0, p[0]); x1 = Math.max(x1, p[0]); y0 = Math.min(y0, p[1]); y1 = Math.max(y1, p[1]); });
      x0 = Math.max(0, Math.floor(x0 - far)); y0 = Math.max(0, Math.floor(y0 - far)); w = Math.min(cv.width, Math.ceil(x1 + far)) - x0; h = Math.min(cv.height, Math.ceil(y1 + far)) - y0;
      if (w < 1 || h < 1) { return pts; } px = new Uint8Array(w * h * 4);
      g.disable(g.BLEND); stars({ uTime: 0, uRes: [cv.width, cv.height, size, 0], uLook: [0, dens, 1, 0] }, null);
      g.readPixels(x0, cv.height - y0 - h, w, h, g.RGBA, g.UNSIGNED_BYTE, px);
      return pts.map(function (p) {
        var best = null, top = -1, x, y, a = Math.max(0, Math.floor(p[0] - far) - x0), b = Math.min(w - 1, Math.ceil(p[0] + far) - x0), c = Math.max(0, Math.floor(p[1] - far) - y0), d = Math.min(h - 1, Math.ceil(p[1] + far) - y0);
        for (y = c; y <= d; y++) { for (x = a; x <= b; x++) {
          var l = px[((h - 1 - y) * w + x) * 4 + 2], q = Math.hypot(x + x0 - p[0], y + y0 - p[1]) / far; if (l < 140 || q > 1 || used[(x >> 2) + " " + (y >> 2)]) { continue; }
          if (l / 255 - .8 * q > top) { top = l / 255 - .8 * q; best = [x, y]; }
        } }
        if (!best) { return null; } used[(best[0] >> 2) + " " + (best[1] >> 2)] = true; return [best[0] + x0 + .5, best[1] + y0 + .5];
      }).filter(Boolean);
    },
    lost: function () { return g.isContextLost(); }
  };
}

/* ── the way down the page. Every picture comes the way the horizon came: a line of light, then the picture out of the dark, bound to
      scrolling. In System Monitor and Hardware the picture goes close, as a camera would. Without this file the page simply stands still ── */
function Scenes() {
  if (window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches) { return null; }
  var things = [], y = window.pageYOffset, want = y, H = 1, W = 1, end = 1, on = false, last = 0, NAV = 60, bar = doc.querySelector("nav.top");
  function top(el) { var t = 0; while (el) { t += el.offsetTop; el = el.offsetParent; } return t; }
  function all(q, el) { return Array.prototype.slice.call((el || doc).querySelectorAll(q)); }
  function range(a, b) { b = Math.min(b, end); return function (x) { return ease(Math.min(a, b - 1), b, x); }; }
  /* a picture. It is only moved and lit, never made larger or smaller: so it is drawn once and stays sharp */
  function picture(el) {
    var line = doc.createElement("i"), t, h, e = -1, near = false, asked = false, inside = el.firstElementChild, pic = el.querySelector("img"); line.className = "edge"; line.setAttribute("aria-hidden", "true"); el.appendChild(line);
    return { measure: function () { t = top(el); h = el.offsetHeight; var r = clamp(el.offsetLeft / W, 0, 1) * H * .10; this.run = range(t - H * .98 + r, t - H * .42 + r); },
      draw: function () {
        var q = this.run(y), n = t < y + H * 1.7 && t + h > y - H * .5;
        if (n !== near) { near = n; el.style.willChange = inside.style.willChange = n ? "transform, opacity" : ""; if (n && !asked && pic && pic.decode) { asked = true; pic.loading = "eager"; pic.decode().catch(function () {}); } }
        if (q === e) { return; } e = q; el.style.transform = q >= 1 ? "" : "translate3d(0," + ((1 - q) * H * .13).toFixed(1) + "px,0)";
        inside.style.opacity = q >= 1 ? "" : ease(.12, .95, q).toFixed(3); line.style.transform = "scaleX(" + ease(0, .55, q).toFixed(4) + ")"; line.style.opacity = (ease(0, .15, q) * (1 - ease(.6, 1, q))).toFixed(3);
      } };
  }
  /* words */
  function words(el, i) {
    var t, e = -1;
    return { measure: function () { t = top(el); this.run = range(t - H * (.99 - i * .04), t - H * (.66 - i * .04)); },
      draw: function () { var q = this.run(y); if (q === e) { return; } e = q; el.style.opacity = q >= 1 ? "" : q.toFixed(3); el.style.transform = q >= 1 ? "" : "translate3d(0," + ((1 - q) * H * .07).toFixed(1) + "px,0)"; } };
  }
  /* a column that is longer than its frame goes past in it */
  function column(el) {
    var t, h, far, e = -1;
    return { measure: function () { var box = el.closest(".frame"); t = top(box); h = box.clientHeight; far = el.offsetHeight - h; var a = t - H * .50, b = t - NAV + H * .01; this.run = function (x) { return clamp((x - a) / (Math.min(b, end) - a), 0, 1); }; },
      draw: function () { var q = this.run(y); if (q === e) { return; } e = q; el.style.transform = "translate3d(0," + (-q * far).toFixed(1) + "px,0)"; } };
  }
  /* the camera: first the whole window, then one part of it after the other, each filmed at twice the pixels */
  function camera(sec) {
    var hold = sec.querySelector(".hold"), say = sec.querySelector(".say"), whole = sec.querySelector(".whole"), near = all(".near", sec), notes = doc.createElement("div"), t, stops, box, e = -1, vw = whole.querySelector("video"), live = false;
    notes.className = "notes"; hold.appendChild(notes);
    var N = near.map(function (f) {
      var n = doc.createElement("p"), sheet = f.getAttribute("data-page"), page = sheet ? whole.querySelector('[data-page="' + sheet + '"]') : null; n.innerHTML = f.querySelector("figcaption").innerHTML; notes.appendChild(n);
      return { f: f, n: n, v: f.querySelector("video"), page: page, at: f.getAttribute("data-at").split(" ").map(Number), small: (f.getAttribute("data-small") || f.getAttribute("data-at")).split(" ").map(Number), on: false, ok: false, full: false, since: 0, next: 0 };
    });
    /* A close-up is seen only while it shows the very second the window under it shows: two readings never lie over each other. The window's clip runs
       as long as the section is in view; a close-up that starts late runs faster until it has caught up. Where a page of its own lies under a close-up
       (a still), the close-up waits on that still's moment and runs once it stands alone. */
    var STILL = .6;
    function run(v, play) { if (play) { if (v.paused) { var q = v.play(); if (q && q.catch) { q.catch(function () {}); } } } else if (!v.paused) { v.pause(); } }
    function apart(n) { var d = n.v.duration || 1; return n.page ? (n.v.currentTime ? STILL - n.v.currentTime : 0) : ((vw.currentTime - n.v.currentTime + d * 1.5) % d) - d / 2; }
    function same(n) {
      var v = n.v;
      if (n.page) { return !v.seeking && Math.abs(apart(n)) < .05; }
      if (vw.paused && v.paused) { return !vw.currentTime && !v.currentTime; }      // a browser that plays nothing: both show the still of one moment
      return !v.paused && !v.seeking && v.readyState > 1 && Math.abs(apart(n)) < (n.ok ? .15 : .06);
    }
    function follow(n) {      // from the moment it is wanted until it is no longer
      if (!n.on) { return; }
      var v = n.v, ok, off;
      if (n.page) { if (n.full) { run(v, true); } else { run(v, false); if (v.duration && v.currentTime && !v.seeking && Math.abs(apart(n)) >= .05) { v.currentTime = STILL; } } }
      else if (!vw.paused) {
        if (v.paused) { if (v.duration) { v.currentTime = vw.currentTime; } run(v, true); }
        off = apart(n); v.playbackRate = Math.abs(off) < .05 ? 1 : Math.max(.25, Math.min(4, 1 + off / .3));
      }
      ok = n.full && (n.ok || performance.now() - n.since > 900) || same(n);        // alone it may stand as it is: nothing lies under it
      if (ok !== n.ok) { n.ok = ok; e = -1; go(); }
      window.clearTimeout(n.next); n.next = window.setTimeout(function () { follow(n); }, 60);
    }
    function part(n) { return W < 800 ? n.small : n.at; }
    return { measure: function () {
        t = top(sec); H = hold.offsetHeight; var foot = W < 800 ? 0 : 96, head = say.offsetTop + say.offsetHeight + (W < 800 ? 22 : 26), pad = (W - say.offsetWidth) / 2, w = say.offsetWidth, h = H - head - (W < 800 ? 120 : 30);
        w = Math.round(Math.min(w, h * 1500 / 860)); box = { w: w, h: w * 860 / 1500, x: Math.round((W - w) / 2), y: Math.round(W < 800 ? head + (H - head - 90 - w * 860 / 1500) * .38 : head + (h - w * 860 / 1500) / 2) };      // whole pixels: a browser rounds a picture's place before it magnifies it
        whole.style.width = w + "px"; whole.style.left = box.x + "px"; whole.style.top = box.y + "px";
        N.forEach(function (n) {
          var a = part(n), k = Math.min((W - pad * 2) / a[2], (H - NAV - foot - 40) / a[3], W < 800 ? 9 : 1.92); k = Math.round(a[2] * k) / a[2]; n.w = a[2] * k; n.h = a[3] * k; n.x = Math.round((W - n.w) / 2); n.y = Math.round(W < 800 ? head + Math.max(0, (H - head - 90 - n.h) * .38) : NAV + (H - NAV - foot - n.h) / 2 + 8); n.k = k;
          var o = n.at, z = n.v; n.f.style.width = n.w + "px"; n.f.style.height = n.h + "px"; n.f.style.left = n.x + "px"; n.f.style.top = n.y + "px";
          z.style.width = o[2] * k + "px"; z.style.height = o[3] * k + "px"; z.style.left = (o[0] - a[0]) * k - 1 + "px"; z.style.top = (o[1] - a[1]) * k - 1 + "px";      // the frame's edge is one pixel
          n.n.style.top = W < 800 ? n.y + n.h + 18 + "px" : n.y + n.h + 22 + "px"; n.n.style.left = W < 800 ? pad + "px" : n.x + "px";
        });
        var len = sec.offsetHeight - H; stops = N.map(function (n, i) { var one = len / (N.length - .03); return [t + one * (i + .12), t + one * (i + .62), one * .11]; }); e = -1; this.t = t; this.b = t + sec.offsetHeight;
      },
      draw: function () {
        var see = y > t - H * 1.3 && y < this.b + H * .3; if (see !== live) { live = see; if (see) { all("video", sec).forEach(function (v) { v.preload = "auto"; }); } else { all("video", sec).forEach(function (v) { run(v, false); }); N.forEach(function (n) { n.on = n.ok = n.full = false; }); } }
        if (!see || y === e) { return; } e = y;
        var come = ease(t - H * .85, t - H * .08, y), s = box.w / 1500, cur = { cx: 750, cy: 430, k: s, x: box.x + box.w / 2, y: box.y + box.h / 2 }, i, q, a, g, z, u, m, any = 0, page = null, first = ease(stops[0][0], stops[0][1], y);
        for (i = 0; i < N.length; i++) {
          q = ease(stops[i][0], stops[i][1], y); if (q <= 0) { break; } a = part(N[i]); g = { cx: a[0] + a[2] / 2, cy: a[1] + a[3] / 2, k: N[i].k, x: N[i].x + N[i].w / 2, y: N[i].y + N[i].h / 2 };
          // one straight move: the scale goes by equal steps, the middle follows it
          z = Math.exp(mix(Math.log(cur.k), Math.log(g.k), q)); if (i) { z *= 1 - .30 * Math.sin(Math.PI * q); }
          u = i || Math.abs(g.k / cur.k - 1) < .05 ? q : (1 / z - 1 / cur.k) / (1 / g.k - 1 / cur.k);
          m = { k: z, cx: mix(cur.cx, g.cx, u), cy: mix(cur.cy, g.cy, u), x: mix(cur.x, g.x, q), y: mix(cur.y, g.y, q) }; if (q < 1) { cur = m; break; } cur = g;
        }
        var X = cur.x - cur.cx * cur.k, Y = cur.y - cur.cy * cur.k, r = cur.k / s;                          // where the window's corner lies now
        whole.style.transform = "translate3d(" + (X - box.x).toFixed(2) + "px," + (Y - box.y + (1 - come) * H * .06).toFixed(2) + "px,0) scale(" + (r * (.94 + .06 * come)).toFixed(5) + ")";
        N.forEach(function (n, j) {
          var into = ease(mix(stops[j][0], stops[j][1], .55), stops[j][1], y), out = stops[j + 1] ? ease(stops[j + 1][0], mix(stops[j + 1][0], stops[j + 1][1], .35), y) : 0, w = into * (1 - out), b = part(n), kk = cur.k / n.k, want = w > 0 || y > stops[j][0] - H * .5 && y < stops[j][1];
          if (want !== n.on || w > .985 !== n.full) { n.full = w > .985; if (want !== n.on) { n.on = want; n.ok = false; n.since = performance.now(); if (!want) { run(n.v, false); } } follow(n); }
          if (!n.ok) { w = 0; }
          n.f.style.opacity = w.toFixed(3); n.f.style.visibility = w > 0 ? "visible" : "hidden"; // the words come when the picture stands, and are gone before it moves on
          n.n.style.opacity = (ease(stops[j][1] - stops[j][2] * .2, stops[j][1] + stops[j][2], y) * (stops[j + 1] ? 1 - ease(stops[j + 1][0] - stops[j][2], stops[j + 1][0], y) : 1)).toFixed(3);
          if (w > 0) { n.f.style.transform = "translate3d(" + (X + b[0] * cur.k - n.x).toFixed(2) + "px," + (Y + b[1] * cur.k - n.y).toFixed(2) + "px,0) scale(" + kk.toFixed(5) + ")"; }
          any = Math.max(any, w);
          if (n.page && y > mix(stops[j][0], stops[j][1], .08)) { page = n; }
        });
        N.forEach(function (n, j) { if (n.page) { n.page.style.opacity = page && N.indexOf(page) >= j ? ease(mix(stops[j][0], stops[j][1], .04), mix(stops[j][0], stops[j][1], .30), y).toFixed(3) : 0; } });
        whole.style.opacity = (ease(0, .8, come) * (1 - (any > .985 ? 1 : ease(.7, .985, any)))).toFixed(3); if (vw) { run(vw, come > 0 && !(first >= 1 && N[0].page)); }
        if (W >= 800) { say.style.opacity = (come * (1 - ease(0, .45, first))).toFixed(3); say.style.transform = "translate3d(0," + ((1 - come) * H * .06 - first * H * .10).toFixed(1) + "px,0)"; } else { say.style.opacity = come.toFixed(3); }
      } };
  }
  root.classList.add("moves");
  all("section.tour").forEach(function (s) { things.push(camera(s)); });
  all("section .frame").forEach(function (f) { if (!f.closest(".tour")) { things.push(picture(f)); } });
  all("section .say, section .marks, section .nums li, section .steps li, section .note, section .folds, .links2 li, section .words").forEach(function (el, i) { if (!el.closest(".tour")) { var n = el.tagName === "LI" ? Array.prototype.indexOf.call(el.parentNode.children, el) % 4 : 0; things.push(words(el, n * .5)); } });
  all("[data-slide]").forEach(function (el) { things.push(column(el)); });
  function measure() { if (bar) { bar.classList.add("past"); NAV = bar.firstElementChild.offsetHeight; past(); } W = doc.documentElement.clientWidth; H = window.innerHeight; end = Math.max(1, doc.documentElement.scrollHeight - H - 2); things.forEach(function (x) { x.measure(); }); }
  function tick(ms) {
    var dt = last ? Math.min((ms - last) / 1000, .1) : 1 / 60; last = ms; y += (want - y) * (1 - Math.exp(-dt * 11)); if (Math.abs(want - y) < .3) { y = want; }
    things.forEach(function (x) { x.draw(); }); if (y !== want) { window.requestAnimationFrame(tick); } else { on = false; last = 0; }
  }
  function past() { bar.classList.toggle("past", window.pageYOffset > 40); }
  function go() { want = window.pageYOffset; if (bar) { past(); } if (!on) { on = true; last = 0; window.requestAnimationFrame(tick); } }
  var me = { add: function (x) { things.push(x); x.measure(); }, top: top, y: function () { return y; }, size: function () { return [W, H, end]; } };
  var again = 0; function later() { window.cancelAnimationFrame(again); again = window.requestAnimationFrame(function () { measure(); things.forEach(function (x) { x.draw(); }); go(); }); }
  measure(); things.forEach(function (x) { x.draw(); }); window.addEventListener("scroll", go, { passive: true }); window.addEventListener("resize", later); window.addEventListener("load", later);
  if (window.ResizeObserver) { new ResizeObserver(later).observe(doc.body); } if (doc.fonts && doc.fonts.ready) { doc.fonts.ready.then(later); }
  return me;
}
var S = Scenes();

/* ── the desktop itself: the bar with its clock, and the widgets in their three styles. One em is ten of the desktop's own pixels ─ */
var A = hero.getAttribute("data-assets") || "live/", FIXED = hero.getAttribute("data-now"), LANG = "en-US";
function now() { return FIXED ? new Date(+FIXED) : new Date(); }
function two(n) { return (n < 10 ? "0" : "") + n; }
function clock12(d) { return { t: (d.getHours() % 12 || 12) + ":" + two(d.getMinutes()), ap: d.getHours() < 12 ? "AM" : "PM" }; }
function week(d) { var t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate())), day = t.getUTCDay() || 7; t.setUTCDate(t.getUTCDate() + 4 - day); return Math.ceil(((t - Date.UTC(t.getUTCFullYear(), 0, 1)) / 864e5 + 1) / 7); }
function dayOf(d) { return Math.round((Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) - Date.UTC(d.getFullYear(), 0, 1)) / 864e5) + 1; }
function left(d) { var n = Math.round((Date.UTC(d.getFullYear(), 11, 31) - Date.UTC(d.getFullYear(), d.getMonth(), d.getDate())) / 864e5); return n + (n === 1 ? " day left" : " days left"); }
function word(d, o) { return new Intl.DateTimeFormat(LANG, o).format(d); }
var DAY = { weekday: "long" }, MONTH = { month: "long" };
function zone(d) {
  var m = -d.getTimezoneOffset(), a = Math.abs(m), off = "UTC" + (m === 0 ? "" : (m < 0 ? "\u2212" : "+") + Math.floor(a / 60) + (a % 60 ? ":" + two(a % 60) : "")), n = "";
  try { n = new Intl.DateTimeFormat(LANG, { timeZoneName: "short" }).formatToParts(d).filter(function (p) { return p.type === "timeZoneName"; })[0].value; } catch (e) { n = ""; }
  return !n || /^(GMT|UTC)/.test(n) ? off : n + " \u00b7 " + off;
}
function there(d, tz) {        // the same moment somewhere else, and how far ahead of here it is
  var p = {}; new Intl.DateTimeFormat("en-US", { timeZone: tz, hour12: false, year: "numeric", month: "numeric", day: "numeric", hour: "numeric", minute: "numeric" }).formatToParts(d).forEach(function (x) { p[x.type] = +x.value; });
  var h = p.hour % 24, diff = Math.round((Date.UTC(p.year, p.month - 1, p.day, h, p.minute) - Date.UTC(d.getFullYear(), d.getMonth(), d.getDate(), d.getHours(), d.getMinutes())) / 6e4), a = Math.abs(diff);
  return { t: (h % 12 || 12) + ":" + two(p.minute), ap: h < 12 ? "AM" : "PM", h: h, off: diff === 0 ? "same time" : (diff < 0 ? "\u2212" : "+") + Math.floor(a / 60) + "h" + (a % 60 ? " " + a % 60 + "m" : ""),
           day: p.day === d.getDate() ? "" : (diff > 0 ? "Tomorrow" : "Yesterday") + " \u00b7 " };
}
function esc(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;"); }
// text at its baseline, as the desktop sets it: size, weight, tracking in em, ink
function T(x, y, size, text, o) { o = o || {}; return "<text x=\"" + x + "\" y=\"" + y + "\" font-size=\"" + size + "\" font-weight=\"" + (o.w || 400) + "\" fill=\"" + (o.c || "#E2DCE0") + "\"" + (o.t ? " letter-spacing=\"" + (o.t * size).toFixed(3) + "\"" : "") + (o.a ? " text-anchor=\"" + o.a + "\"" : "") + (o.f ? " font-family=\"" + o.f + "\"" : "") + (o.id ? " id=\"" + o.id + "\"" : "") + ">" + esc(text) + "</text>"; }
var THIN = "'Page Digits','Inter Page',Inter,sans-serif", WHITE = "#FFFFFF", HINT = "#C6BEC3", TEXT = "#F5F2F4";
var SUN = "<g fill=\"none\" stroke=\"#FFB90F\" stroke-width=\"1.1\" stroke-linecap=\"round\"><circle r=\"2.35\" fill=\"#FFB90F\" stroke=\"none\"/><path d=\"M0-5.2V-4M0 5.2V4M-5.2 0H-4M5.2 0H4M-3.7-3.7-2.85-2.85M3.7 3.7 2.85 2.85M-3.7 3.7-2.85 2.85M3.7-3.7 2.85-2.85\"/></g>",
    MOON = "<path d=\"M1.2-4.6A4.7 4.7 0 1 0 4.6 1.6 3.9 3.9 0 0 1 1.2-4.6Z\" fill=\"#E2DCE0\"/>";
function dial(d) {
  var i, s = "", R = 94, m = d.getMinutes(), a, r0, hour, u, al;
  for (i = 0; i < 60; i++) {
    hour = i % 5 === 0; a = i * 6 * Math.PI / 180; r0 = R - (hour ? 9 : 4); u = m > 0 ? i / m : 1; al = u < .72 ? .10 + .28 * u / .72 : .38 + .62 * (u - .72) / .28;
    s += "<path d=\"M" + (r0 * Math.sin(a)).toFixed(2) + " " + (-r0 * Math.cos(a)).toFixed(2) + "L" + (R * Math.sin(a)).toFixed(2) + " " + (-R * Math.cos(a)).toFixed(2) + "\" stroke=\"" + (hour ? "#E2DCE0" : i <= m ? "rgba(255,255,255," + al.toFixed(3) + ")" : "#1C1119") + "\" stroke-width=\"" + (hour ? 1.3 : 1) + "\"/>";
  }
  var syn = 29.530588853, age = ((Math.floor(d / 36e5) * 36e5 - Date.UTC(2000, 0, 6, 18, 14)) / 864e5) % syn, t = Math.round(age / syn * 240) / 240, lit = (1 - Math.cos(2 * Math.PI * t)) / 2, hd = ((d.getHours() % 12) + m / 60) * 30, md = m * 6;
  function near(x, at) { return Math.abs(((x - at) % 360 + 540) % 360 - 180) < 18; }
  var at = !(near(hd, 90) || near(md, 90)) ? 3 : !(near(hd, 0) || near(md, 0)) ? 12 : 0;
  s = "<g stroke-linecap=\"round\" fill=\"none\">" + s + "</g>";
  s += T(at === 12 ? 0 : 52.6, at === 12 ? -48.6 : 4, 11, d.getDate(), { a: "middle", c: at ? WHITE : "rgba(255,255,255,.3)" }) + T(-52, 4, 8.5, d.getHours() < 12 ? "AM" : "PM", { a: "middle", t: .2, w: 500 });
  s += "<clipPath id=\"mn\"><circle cy=\"49\" r=\"5.1\"/></clipPath><g clip-path=\"url(#mn)\"><circle cy=\"49\" r=\"5\" fill=\"#fff\"/><circle cx=\"" + ((t < .5 ? -1 : 1) * lit * 11.2).toFixed(2) + "\" cy=\"49\" r=\"5.6\" fill=\"#050305\"/></g>";
  function handle(id, len, tail, w, c) { return "<g id=\"" + id + "\"><rect x=\"" + -w / 2 + "\" y=\"" + -len + "\" width=\"" + w + "\" height=\"" + (len + tail) + "\" rx=\"" + w / 2 + "\" fill=\"" + c + "\"/></g>"; }
  return "<g transform=\"translate(174 150)\">" + s + handle("hh", 48.9, 0, 2.4, WHITE) + handle("hm", 80.8, 0, 1.3, WHITE) + handle("hs", 86.5, 14, 1, "#E2DCE0") + "<circle r=\"4.5\" fill=\"#000\"/><circle r=\"2.5\" fill=\"#fff\"/></g>";
}
function when(d, h, m, tomorrow) {  // the demo reminders, always the next one from here
  var e = new Date(d.getFullYear(), d.getMonth(), d.getDate() + (tomorrow ? 1 : 0), h, m), n; if (e <= d) { e.setDate(e.getDate() + 1); } n = Math.round((e - d) / 6e4);
  var day = e.getDate() === d.getDate() ? "Today " : "Tomorrow ", c = clock12(e); return { at: day + c.t + " " + c.ap, in: "in " + (n >= 60 ? Math.floor(n / 60) + " h " : "") + (n % 60) + " min", n: n };
}
var FACES = {
  classic: function (d) {
    var s = "", a = when(d, 18, 30, false), b = when(d, 8, 15, true), first = [["Charge the camera", a, CAL], ["Ferry day", b, BELL]], c = clock12(d);
    s += FRAME(348, 578, "CLOCK", zone(d));
    s += T(15, 41.6, 10, "Week " + week(d)) + T(333, 41.6, 10, "Day " + dayOf(d), { a: "end" }) + dial(d);
    s += T(174 + 1.8, 286.7, 9.5, word(d, DAY).toUpperCase() + "\u2002\u2002\u00b7\u2002\u2002" + d.getDate() + " " + word(d, MONTH).toUpperCase(), { a: "middle", t: .38, w: 500 });
    s += T(174, 305.4, 10, Math.round((d.getHours() * 60 + d.getMinutes()) / 14.4) + "% of today\u2002\u00b7\u2002" + left(d), { a: "middle", c: HINT });
    s += T(19, 339.7, 9, "WORLD CLOCK", { t: .3, w: 500, c: HINT }) + T(329, 339.7, 10, "+2 more in Clock", { a: "end", c: HINT, t: .02 });
    [["LOS ANGELES", "America/Los_Angeles", .06, 26, 312 - 110 * 2], ["SAO PAULO", "America/Sao_Paulo", .06, 136, 0], ["LONDON", "Europe/London", .24, 246, 0]].forEach(function (z, i) {
      var w = there(d, z[1]), x = z[3]; s += T(x, 368.7, i === 0 ? 8.25 : 8.5, z[0], { t: z[2], w: 500 }) + "<g transform=\"translate(" + (x + 70.4) + " 366.5)\">" + (w.h >= 6 && w.h < 18 ? SUN : MOON) + "</g>";
      s += "<text x=\"" + x + "\" y=\"399.7\" fill=\"#fff\" font-family=\"" + THIN + "\" font-size=\"24\" font-weight=\"200\" letter-spacing=\"-.24\">" + w.t + "<tspan font-family=\"'Inter Page',Inter,sans-serif\" font-size=\"8.5\" font-weight=\"500\" letter-spacing=\"1.19\" fill=\"#E2DCE0\" dx=\"3.4\">" + w.ap + "</tspan></text>";
      s += T(x, 414.7, 9.5, w.day + w.off, { c: HINT });
    });
    s += T(19, 454.7, 9, "NEXT", { t: .3, w: 500, c: HINT }) + T(329, 454.7, 10, "+1 more in Clock", { a: "end", c: HINT, t: .02 });
    first.sort(function (x, y) { return x[1].n - y[1].n; }).forEach(function (r, i) { var y = i * 54; s += "<g transform=\"translate(37 " + (486 + y) + ")\">" + r[2] + "</g>" + T(60, 482.7 + y, 11, r[0], { c: TEXT }) + T(60, 497 + y, 9.5, r[1].at, { c: HINT }) + T(322, 489.7 + y, 10, r[1].in, { a: "end", c: HINT }); });
    return s;
  }
};
var CAL = "<rect x=\"-9\" y=\"-9\" width=\"18\" height=\"18\" rx=\"4\" fill=\"#0B090B\"/><path d=\"M-5-1.6H5V3.6a1.4 1.4 0 0 1-1.4 1.4H-3.6A1.4 1.4 0 0 1-5 3.6ZM-5-2.4A1.5 1.5 0 0 1-3.6-3.8H3.6A1.5 1.5 0 0 1 5-2.4ZM-3.2-5.2h1v1.6h-1ZM2.2-5.2h1v1.6h-1Z\" fill=\"#fff\"/><path d=\"M-3 .3h1.2M-.6.3H.6M1.8.3H3M-3 2.6h1.2M-.6 2.6H.6M1.8 2.6H3\" stroke=\"#0B090B\" stroke-width=\"1.2\"/>",
    BELL = "<path d=\"M0-5.2a.8.8 0 0 1 .8.8v.3A3.3 3.3 0 0 1 3.4-.8V1.6L4.6 3.3a.5.5 0 0 1-.4.8H-4.2a.5.5 0 0 1-.4-.8L-3.4 1.6V-.8A3.3 3.3 0 0 1-.8-4.1V-4.4A.8.8 0 0 1 0-5.2Z\" fill=\"#fff\"/><path d=\"M-1.6 4.6H1.6A1.7 1.7 0 0 1-1.6 4.6Z\" fill=\"#9b959a\"/>";
// the wine line round a card, open where its name and its note stand
function FRAME(w, h, name, note) {
  var y = 10.5, x0 = 4.5, x1 = w - 4.5, y1 = h - 4.5, r = 12, n0 = 15, n1 = 78, m1 = w - 15, m0 = w - 100;
  return "<path d=\"M" + n1 + " " + y + "H" + m0 + "M" + m1 + " " + y + "H" + (x1 - r) + "A" + r + " " + r + " 0 0 1 " + x1 + " " + (y + r) + "V" + (y1 - r) + "A" + r + " " + r + " 0 0 1 " + (x1 - r) + " " + y1 + "H" + (x0 + r) + "A" + r + " " + r + " 0 0 1 " + x0 + " " + (y1 - r) + "V" + (y + r) + "A" + r + " " + r + " 0 0 1 " + (x0 + r) + " " + y + "H" + n0 + "\" fill=\"none\" stroke=\"#701848\" stroke-opacity=\".85\"/>"
    + T(22, 15, 12, name, { w: 600, t: .16, c: "#E9E4E8" }) + T(324, 14.7, 10.5, note, { a: "end", c: HINT, t: .04 });
}
FACES.open = function (d) {   // WidgetOpen.qml: a thin wine line on the left, the words straight on the sky
  var c = clock12(d);
  return "<path d=\"M.5 0V138\" stroke=\"#9D3A6F\" stroke-opacity=\".72\"/><path d=\"M0 39.5H9\" stroke=\"#9D3A6F\"/>"
    + "<text x=\"20\" y=\"71\" fill=\"#fff\" font-family=\"" + THIN + "\" font-size=\"94\" font-weight=\"300\" letter-spacing=\"-2.5\">" + c.t + "<tspan font-family=\"'Inter Page',Inter,sans-serif\" font-size=\"17\" font-weight=\"400\" letter-spacing=\"0\" fill=\"#E2DCE0\" dx=\"8\">" + c.ap + "</tspan></text>"
    + T(24, 110, 19, word(d, DAY) + ", " + d.getDate() + " " + word(d, MONTH), { c: TEXT }) + T(24, 133, 12, "Week " + week(d)) + T(24 + 10 + 7.3 * ("Week " + week(d)).length, 133, 12, left(d) + " this year");
};
FACES.board = function (d) {  // WidgetBoard.qml: the time, and under a wine line the day and the week
  var c = clock12(d), four = c.t.length < 5, px = four ? 124 : 100, y = 134 - (four ? 24 : 31), ink = " stroke=\"#701848\" stroke-opacity=\".85\"/>";
  return "<text x=\"" + (24 - Math.round(px * .05)) + "\" y=\"" + y + "\" fill=\"#fff\" font-family=\"" + THIN + "\" font-size=\"" + px + "\" font-weight=\"300\" letter-spacing=\"" + -px * .025 + "\">" + c.t + "<tspan font-family=\"'Inter Page',Inter,sans-serif\" font-size=\"17\" font-weight=\"400\" letter-spacing=\"0\" fill=\"#C2BEC3\" dx=\"6\">" + c.ap + "</tspan></text>"
    + "<path fill=\"none\" d=\"M16.5 5.5H331.5A11 11 0 0 1 342.5 16.5V177.5A11 11 0 0 1 331.5 188.5H16.5A11 11 0 0 1 5.5 177.5V16.5A11 11 0 0 1 16.5 5.5Z\"" + ink + "<path d=\"M5.5 134.5H342.5M174.5 135V188\"" + ink + T(24, 159, 15, word(d, DAY), { c: TEXT }) + T(24, 177, 12, d.getDate() + " " + word(d, MONTH), { c: "#C2BEC3" }) + T(190, 159, 15, "Week " + week(d), { c: TEXT }) + T(190, 177, 12, left(d) + " this year", { c: "#C2BEC3" });
};
var CARDS = {
  classic: [{ face: 1, glass: "clock-classic.webp", x: 0, y: 40, w: 348, h: 578 }, { pic: "photos-classic.webp", x: 0, y: 634, w: 348, h: 239, big: 1 }],
  open: [{ face: 1, x: 0, y: 32, w: 348, h: 138 }, { pic: "sticky-open.webp", x: 0, y: 204, w: 348, h: 260 }, { pic: "photos-open.webp", x: 0, y: 498, w: 348, h: 230, big: 1 }],
  board: [{ face: 1, glass: "clock-board.webp", x: 0, y: 24, w: 348, h: 194 }, { pic: "sticky-board.webp", x: 0, y: 235, w: 348, h: 241 }, { pic: "photos-board.webp", x: 0, y: 496, w: 348, h: 248, big: 1 }]
};
function Desk() {
  var el = doc.createElement("div"); el.className = "desk"; el.setAttribute("role", "group"); el.setAttribute("aria-label", "The desktop of Nyxus Suxyn, running in this page: the clock and other widgets over small stars, and the bar with smoke in its glass");
  el.innerHTML = "<div class=\"col\" aria-hidden=\"true\"></div><div class=\"bar\" aria-hidden=\"true\"><i class=\"glass\"></i><canvas></canvas><img class=\"l\" alt=\"\" data-src=\"" + A + "bar-left.webp\"><img class=\"r\" alt=\"\" data-src=\"" + A + "bar-right.webp\"><div class=\"clk\"><b></b><span></span><span class=\"re\"></span></div></div>"
    + "<div class=\"tell\"><p>This one runs in your browser. <span>Move your mouse through the bar.</span></p><small>Stars and smoke run the system\u2019s own shader code.<span class=\"who\"> And two are hiding in the stars.</span></small><div class=\"pick\" role=\"group\" aria-label=\"Style of the widgets\"></div></div>";
  var col = el.querySelector(".col"), bar = el.querySelector(".bar"), clk = el.querySelector(".clk"), tell = el.querySelector(".tell"), pick = el.querySelector(".pick"), style = "classic", cols = {}, shown = "", hands = null;
  if (window.matchMedia && window.matchMedia("(hover: none)").matches) { tell.querySelector("span").textContent = "Draw a finger through the bar."; }
  Object.keys(CARDS).forEach(function (k) {
    var c = cols[k] = doc.createElement("div"); c.className = "w " + k; c.innerHTML = CARDS[k].map(function (w) {
      var box = "style=\"left:" + w.x / 10 + "em;top:" + w.y / 10 + "em;width:" + w.w / 10 + "em;height:" + w.h / 10 + "em\"";
      return w.face ? "<div class=\"card clock\" " + box + ">" + (w.glass ? "<img alt=\"\" data-src=\"" + A + w.glass + "\">" : "") + "<svg viewBox=\"0 0 " + w.w + " " + w.h + "\"></svg></div>" : "<div class=\"card" + (w.big ? " big" : "") + "\" " + box + "><img alt=\"\" data-src=\"" + A + w.pic + "\"></div>";
    }).join(""); col.appendChild(c);
    var b = doc.createElement("button"); b.type = "button"; b.textContent = k.charAt(0).toUpperCase() + k.slice(1); b.addEventListener("click", function () { choose(k); }); pick.appendChild(b); c.button = b;
  });
  function choose(k) { style = k; Object.keys(cols).forEach(function (n) { cols[n].classList.toggle("on", n === k); cols[n].button.setAttribute("aria-pressed", n === k ? "true" : "false"); }); draw(true); }
  function draw(all) {
    var d = now(), key = style + d.getHours() + ":" + d.getMinutes() + zone(d), c = clock12(d), svg;
    if (all || key !== shown) {
      shown = key; clk.firstChild.textContent = c.t + " " + c.ap; var t = (word(d, { weekday: "short" }) + " " + d.getDate() + " " + word(d, { month: "short" })).toUpperCase(); clk.children[1].textContent = clk.children[2].textContent = t;
      svg = cols[style].querySelector("svg"); if (svg) { svg.innerHTML = FACES[style](d); hands = [svg.querySelector("#hh"), svg.querySelector("#hm"), svg.querySelector("#hs")]; }
    }
    if (hands && hands[0]) {
      hands[0].setAttribute("transform", "rotate(" + ((d.getHours() % 12) + d.getMinutes() / 60) * 30 + ")"); hands[1].setAttribute("transform", "rotate(" + (d.getMinutes() + d.getSeconds() / 60) * 6 + ")"); hands[2].setAttribute("transform", "rotate(" + d.getSeconds() * 6 + ")");
    }
  }
  (function tick() { if (!doc.hidden) { draw(false); } window.setTimeout(tick, 1000 - Date.now() % 1000 + 4); }());
  choose("classic");
  return {
    el: el, cv: bar.querySelector("canvas"), choose: choose,
    load: function () { el.querySelectorAll("img[data-src]").forEach(function (i) { i.src = i.getAttribute("data-src"); i.removeAttribute("data-src"); }); el.classList.add("ready"); },
    size: function (w, h, u) { el.style.fontSize = 10 * u + "px"; el.classList.toggle("narrow", w < 700); },
    pose: function (p, lift) {
      bar.style.opacity = ease(.22, .42, p).toFixed(3); bar.style.transform = "translate3d(0," + lift.toFixed(2) + "px,0)";
      var i = 0; cols[style].childNodes.forEach(function (c) { var q = ease(.36 + i * .07, .66 + i * .07, p); i++; c.style.opacity = q.toFixed(3); c.style.transform = q >= 1 ? "none" : "translate3d(" + ((1 - q) * 9).toFixed(2) + "em,0,0)"; });
      var q = ease(.58, .8, p); tell.style.opacity = q.toFixed(3); tell.style.transform = "translate3d(0," + ((1 - q) * 2.4).toFixed(2) + "em,0)"; el.style.pointerEvents = p > .6 ? "auto" : "none"; tell.style.visibility = q > 0 ? "visible" : "hidden";
    }
  };
}

/* ── the Earth of the lock screen: LockEarth.qml's sun, lockearth.frag's globe. It turns; the light on it is this minute's ─────── */
function Earth() {
  var box = doc.querySelector("[data-earth]"); if (!box) { return; } var hold = box.querySelector(".hold"), wrap = box.querySelector(".wrap"), T = 0, L = 1, q = 1, foot = 0, late = [];
  var time = box.querySelector(".time"), date = box.querySelector(".date"), turn = -now().getTimezoneOffset() / 4, cv, G, g, globe, stars, tex = {}, need = 3, on = false, begun = false, at = 0, spin = 22, seconds = 0, cost = [], every = 0, W = 0, H = 0, D = 1, quiet = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  function words() { var d = now(), c = clock12(d); if (time) { time.innerHTML = c.t + "<small>" + c.ap + "</small>"; date.textContent = word(d, DAY) + ", " + d.getDate() + " " + word(d, MONTH); } }
  function sun(d) {
    var doy = Math.floor((Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()) - Date.UTC(d.getUTCFullYear(), 0, 0)) / 864e5), decl = -23.44 * Math.PI / 180 * Math.cos(2 * Math.PI * (doy + 10) / 365.24),
      sub = (180 - (d.getUTCHours() + d.getUTCMinutes() / 60 + d.getUTCSeconds() / 3600) * 15) * Math.PI / 180;
    return [Math.cos(decl) * Math.sin(sub), Math.sin(decl), Math.cos(decl) * Math.cos(sub), 0];
  }
  function fetchAll() {
    begun = true;
    try {
      cv = doc.createElement("canvas"); cv.setAttribute("aria-hidden", "true"); G = Glass(cv, false); if (!G) { box.classList.remove("far"); return; } g = G.g; globe = G.program(FS.earth); stars = G.program(FS.sky);
    } catch (e) { box.classList.remove("far"); return; }
    ["earth-day.webp", "earth-night.webp", "earth-cloud.webp"].forEach(function (f) {
      var n = f.slice(6, -5);
      var i = new Image(); i.onload = function () {
        var t = tex[n] = g.createTexture(); g.bindTexture(g.TEXTURE_2D, t); g.texImage2D(g.TEXTURE_2D, 0, g.RGB, g.RGB, g.UNSIGNED_BYTE, i); g.generateMipmap(g.TEXTURE_2D);
        g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, g.LINEAR_MIPMAP_LINEAR); g.texParameterf(g.TEXTURE_2D, g.TEXTURE_MAX_LOD, 2); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_S, g.REPEAT); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE);
        if (!--need) { hold.insertBefore(cv, hold.firstChild); box.classList.add("alive"); size(); draw(0); if (on) { window.requestAnimationFrame(frame); } }
      }; i.src = A + f;
    });
    cv.addEventListener("webglcontextlost", function () { on = false; box.classList.remove("alive", "far"); late.forEach(function (x) { x.style.opacity = x.style.transform = ""; }); });
  }
  function size() { W = hold.offsetWidth; H = hold.offsetHeight; T = S ? S.top(box) : 0; L = Math.max(1, box.offsetHeight - H); foot = wrap.offsetTop + wrap.offsetHeight; D = every ? 1 : 1.5; cv.width = Math.round(W * D); cv.height = Math.round(H * D); }
  function draw(dt) {
    var narrow = W < 800, rad = narrow ? Math.min(W * .56, (H - foot) / 1.52) : Math.min(H * .43, W * .30), x = narrow ? W * .5 : W * .69, y = narrow ? H - rad * .62 : H * .5, lon = (turn + spin) * Math.PI / 180, la = 18 * Math.PI / 180;
    if (S && box.classList.contains("far")) {      // from close by, its edge a horizon; then further and further away, until the whole of it hangs there
      q = clamp((S.y() - T) / L, 0, 1); var u = ease(.04, .72, q), big = narrow ? H * .62 : Math.max(W * .62, H * .95), r = Math.exp(mix(Math.log(big), Math.log(rad), u)), w = (r - big) / (rad - big);
      x = mix(W * .5, x, w); y = mix(H * (narrow ? .80 : .74) + big, y, w); la = mix(-22, 18, u) * Math.PI / 180; rad = r;
      late.forEach(function (el, i) { var a = ease(.46 + i * .05, .70 + i * .05, q); el.style.opacity = a.toFixed(3); el.style.transform = "translate3d(0," + ((1 - a) * H * .05).toFixed(1) + "px,0)"; });
    }
    seconds += dt; g.disable(g.BLEND); stars({ uTime: seconds, uRes: [cv.width, cv.height, 1, 0], uLook: [.45, 1.65, 1.6, 0] }, null);
    g.enable(g.BLEND); g.blendFunc(g.ONE, g.ONE_MINUS_SRC_ALPHA);
    globe({ uRes: [cv.width, cv.height, x * D, y * D], uGlobe: [rad * D, seconds, 0, 1.04], uSun: sun(now()), uGeo: [la, lon, la, lon], uBox: [9, 1, 0, 0], uOpt: [-75.2 * Math.PI / 180, 0, 0, 1], dayTex: tex.day, nightTex: tex.night, irTex: tex.cloud, geoTex: tex.cloud, radTex: tex.cloud }, null);
  }
  function frame(ms) {
    if (!on || need) { at = 0; return; } if (quiet) { return; } window.requestAnimationFrame(frame);
    if (at && ms - at < every) { return; } var dt = at ? Math.min((ms - at) / 1000, .1) : 0; at = ms; spin = (spin - dt * 1.5) % 360; draw(dt);
    if (dt) { cost.push(dt); if (cost.length > 60) { cost.sort(function (a, b) { return a - b; }); if (cost[30] > .026 && !every) { every = 60; D = 1; cv.width = Math.round(W); cv.height = Math.round(H); } cost = []; } }
  }
  words(); window.setInterval(function () { if (!doc.hidden) { words(); if (quiet && on && !need) { draw(0); } } }, 5000);
  window.addEventListener("resize", function () { if (!need) { size(); draw(0); } });
  function see(v) { v = v && !doc.hidden; if (v && !on) { on = true; at = 0; if (!need) { window.requestAnimationFrame(frame); } } else if (!v) { on = false; } }
  if (!window.IntersectionObserver) { return; }
  if (S && window.WebGL2RenderingContext) { box.classList.add("far"); late = Array.prototype.slice.call(wrap.children, 1); }
  var inView = false; new IntersectionObserver(function (e) { if (e[e.length - 1].isIntersecting && !begun) { fetchAll(); } }, { rootMargin: "900px 0px" }).observe(box);
  new IntersectionObserver(function (e) { inView = e[e.length - 1].isIntersecting; see(inView); }).observe(box); doc.addEventListener("visibilitychange", function () { see(inView); });
}
Earth();

/* ── Nyx and Erebus, hidden among the stars. Nothing is added to the sky: thirteen of the stars that the shader has drawn, the ones nearest to
      the edge of our crescent moon, are joined by a line, as on a star map: Nyx. Beside her nine more, in a ring: Erebus, the darkness, a moon
      without its light. On the desktop above the lines show only while a hand is near ── */
function Nyx(sky) {
  var el = doc.createElement("div"), pts = [], ring = [], EX = 1.62, EY = -.5, ER = .6, x = 0, y = 0, r = 0, near = false, i;
  function at(cx, cy, rad, deg) { pts.push([(cx - 193 + rad * Math.cos(deg * Math.PI / 180)) / 139, (cy - 203 + rad * Math.sin(deg * Math.PI / 180)) / 139]); }
  for (i = 0; i < 9; i++) { at(193, 203, 139, -78.5 - 35.86 * i); }          // the outer edge, from tip to tip
  for (i = 1; i < 5; i++) { at(216.6, 182.9, 113.2, 3.6 + 52.88 * i); }      // and back along the inner one
  for (i = 0; i < 9; i++) { ring.push([EX + ER * Math.cos(i * .698 + .2), EY + ER * Math.sin(i * .698 + .2)]); }
  function join(want, far, dpr) {
    var s = sky.find(want.map(function (q) { return [(x + q[0] * r) * dpr, (y + q[1] * r) * dpr]; }), r * far * dpr).map(function (q) { return [q[0] / dpr, q[1] / dpr]; }), d = "";
    s.forEach(function (a, n) { var b = s[(n + 1) % s.length], l = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1, u = (b[0] - a[0]) / l * 5, v = (b[1] - a[1]) / l * 5; if (l > 12) { d += "M" + (a[0] + u).toFixed(1) + " " + (a[1] + v).toFixed(1) + "L" + (b[0] - u).toFixed(1) + " " + (b[1] - v).toFixed(1); } });
    return "<path d=\"" + d + "\"/>";
  }
  el.className = "nyx"; el.setAttribute("aria-hidden", "true");
  return { el: el,
    place: function (W, H, cx, cy, rad, dpr) {
      r = rad; x = cx; y = cy; el.textContent = ""; if (!r) { return; }
      el.innerHTML = "<svg width=\"" + W + "\" height=\"" + H + "\">" + join(pts, .15, dpr) + join(ring, .2, dpr) + "</svg>";
    },
    hand: function (hx, hy) { var on = r > 0 && (Math.hypot(hx - x, hy - y) < r * 1.25 || Math.hypot(hx - x - EX * r, hy - y - EY * r) < r * .85); if (on !== near) { near = on; el.classList.toggle("found", on); } }
  };
}

/* ── the opening, bound to scrolling ─────────────────────────────────────────────────────────────────────────────────────── */
var calm = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
if (calm) { root.classList.add("calm"); return; }
var skyCv = doc.createElement("canvas"), sky, smoke, desk, nyx;
try { skyCv.className = "sky"; sky = Sky(skyCv); desk = Desk(); smoke = Smoke(desk.cv); nyx = Nyx(sky); }
catch (e) { root.classList.add("calm"); if (window.console) { console.info("Nyxus Suxyn: this browser shows the still pictures (" + e.message + ")"); } return; }
stage.insertBefore(nyx.el, stage.firstChild); stage.insertBefore(skyCv, nyx.el); stage.appendChild(desk.el); root.classList.add("live");
var copy = stage.querySelector(".copy"), film = null, W = 0, H = 0, U = 1, DPR = 1, p = 0, want = 0, born = 0, last = 0, starAt = 0, smokeAt = 0, lit = false, seen = true, cost = [], level = 0, landed = false, filmAt = -1, calmAt = 0;
var pic = new Image(); pic.onload = function () { if (!sky.has()) { sky.put(pic); } born = born || performance.now(); }; pic.onerror = function () { born = born || performance.now(); };
pic.src = hero.getAttribute("data-horizon");
window.setTimeout(function () { born = born || performance.now(); }, 700);              // a slow line: the name does not wait for the picture
function measure() {
  var r = stage.getBoundingClientRect(); W = Math.round(r.width); H = Math.round(r.height); DPR = Math.min(window.devicePixelRatio || 1, level > 0 ? 1 : 2);
  var w = Math.round(W * DPR), h = Math.round(H * DPR); if (skyCv.width !== w || skyCv.height !== h) { skyCv.width = w; skyCv.height = h; }
  U = W < 700 ? clamp(Math.min((H - 140) / 688, W / 372), .56, 1.4) : clamp(Math.min(H / 985, W / 1060), .6, 2.4); desk.size(W, H, U); if (nyx.at !== [W, H, DPR].join()) { nyx.at = [W, H, DPR].join(); nyx.place(W, H, W * .36, H * .36, W < 700 ? 0 : Math.min(H * .25, W * .17), DPR); }
  var c = desk.cv; w = Math.round(W * DPR); h = Math.round(84 * U * DPR); if (c.width !== w || c.height !== h) { c.width = w; c.height = h; }
  smoke.size(W / U, level > 0 ? .5 : 1); if (smoke.ready() && landed) { smoke.show(); }
}
function scrolled() { var r = hero.getBoundingClientRect(); want = clamp(-r.top / Math.max(1, (r.height - H) * .82), 0, 1); if (menu) { menu.classList.toggle("away", r.top < -24 && r.bottom > H * .55); } }
function moveFilm() {
  film = doc.createElement("video"); film.muted = true; film.loop = true; film.playsInline = true; film.setAttribute("playsinline", ""); film.setAttribute("muted", ""); film.preload = "auto"; film.src = hero.getAttribute("data-moving");
  var q = film.play(); if (q && q.catch) { q.catch(function () { film.dead = true; }); }
}
function frame(now) {
  if (!seen) { last = 0; return; }
  window.requestAnimationFrame(frame);
  var dt = last ? Math.min((now - last) / 1000, .1) : 1 / 60; last = now;
  p += (want - p) * (1 - Math.exp(-dt * 11)); if (Math.abs(want - p) < .0004) { p = want; }
  var t = born ? (now - born) / 1000 : 0, fall = ease(.08, .46, p), bar = 84 * U, s = Math.max(W / 1920, H * .2 / 179), start = H - 179 * s, line = mix(start, H - bar, fall);
  // the light: first a thin line in the middle, then along the whole edge, then the ground under it
  var hz = p < .56 && t > 0 ? { y: line * DPR, s: s * DPR, reach: .06 + 1.65 * ease(.1, 1.5, t), light: ease(.05, .5, t) * (1 + .35 * ease(.3, .8, t) * (1 - ease(.8, 1.9, t))), ground: ease(.8, 2.1, t) * (1 - .75 * fall), flat: fall, fade: 1 - ease(.40, .56, p) } : null;
  var busy = t < 2.4 || p !== want || (hz && film && !film.dead);
  if (hz && film && film.readyState >= 2 && film.currentTime !== filmAt) { filmAt = film.currentTime; sky.put(film); }
  if ((t > 1.2 || p > 0) && !film) { desk.load(); moveFilm(); }
  if (film && !film.dead) { if (hz && film.paused) { film.play().catch(function () { film.dead = true; }); } else if (!hz && !film.paused) { film.pause(); } }
  if (busy ? now - starAt > 15 : now - starAt > 39) { sky.draw(starAt ? Math.min((now - starAt) / 1000, .1) : .016, ease(.5, 2, t), hz); starAt = now; }
  copy.style.opacity = (1 - ease(.03, .26, p)).toFixed(3); copy.style.transform = "translate3d(0," + (-p * H * .42).toFixed(1) + "px,0)"; copy.style.visibility = p > .27 ? "hidden" : "visible";
  desk.pose(p, line - (H - bar)); nyx.el.style.opacity = ease(.5, .75, p).toFixed(3);
  if (p > .26 && !lit) { lit = true; smoke.light(); } else if (p < .02) { lit = false; }
  landed = p > .22;
  if (landed && now - smokeAt > (level > 1 ? 30 : 10.5)) {      // 72 steps a second on a fast screen, 30 on the light setting, as in the bar
    var a = performance.now(); smoke.step(smokeAt ? Math.min((now - smokeAt) / 1000, 1 / 30) : 1 / 60); smoke.show(); smokeAt = now;
    if (p !== want) { calmAt = now; } if (now - calmAt > 1500) { cost.push(dt); if (cost.length === 90) { judge(); } }
  }
}
// not smooth here: first fewer points, then the bar's own light setting, 30 steps a second. Never while the page loads or scrolls, and it goes back up,
// once, when there is room again. It stands still only where a picture takes longer than an eighth of a second: a computer without a graphics chip.
var still = false, back = true;
function judge() {
  var s = cost.slice().sort(function (a, b) { return a - b; }), mid = s[45], was = level; cost = [];
  if (mid > .125 && level > 1) { still = true; }
  else if (mid > .024 && level < 2) { level++; }
  else if (mid < .0175 && level > 0 && back) { back = false; level = 0; }
  if (level !== was) { measure(); }
  root.setAttribute("data-pace", (1 / mid).toFixed(0) + " " + level);
}
var stepReal = smoke.step; smoke.step = function (x) { if (!still) { stepReal(x); } };
function wake() { if (!seen) { seen = true; } calmAt = performance.now(); cost = []; last = 0; starAt = smokeAt = 0; window.requestAnimationFrame(frame); }
if (window.IntersectionObserver) {
  new IntersectionObserver(function (e) { var on = e[e.length - 1].isIntersecting && !doc.hidden; if (on && !seen) { wake(); } else if (!on) { seen = false; if (film) { film.pause(); } } }).observe(stage);
}
doc.addEventListener("visibilitychange", function () { var r = stage.getBoundingClientRect(); if (doc.hidden) { seen = false; if (film) { film.pause(); } } else if (!seen && r.bottom > 0 && r.top < innerHeight) { wake(); } });
window.addEventListener("scroll", scrolled, { passive: true });
window.addEventListener("resize", function () { measure(); scrolled(); starAt = 0; });
function hand(e) {      // a mouse stirs only on the bar itself, a finger may be a little beside it
  if (p < .3) { return; } var o = stage.getBoundingClientRect(); nyx.hand(e.clientX - o.left, e.clientY - o.top); var r = desk.cv.getBoundingClientRect(), y = (e.clientY - r.top) / r.height, near = e.pointerType === "mouse" ? 0 : .35; if (y < -near || y > 1 + near) { return; }
  smoke.feel(clamp((e.clientX - r.left) / r.width, 0, 1));
}
stage.addEventListener("pointermove", hand, { passive: true }); stage.addEventListener("pointerdown", function (e) { if (e.pointerType !== "mouse") { smoke.leave(); } hand(e); }, { passive: true });
["pointerleave", "pointercancel", "pointerup"].forEach(function (n) { stage.addEventListener(n, function (e) { if (e.pointerType !== "mouse") { smoke.leave(); } }); });
[skyCv, desk.cv].forEach(function (c) { c.addEventListener("webglcontextlost", function () { seen = false; root.classList.remove("live"); root.classList.add("calm"); }); });
/* ── her map beside the story of the name: a small sky of its own, the same shader with fewer and larger points ─────────────────────────────── */
(function Map() {
  var box = doc.querySelector("#name .map"), cv, sky3, her, on = false, at = 0, w = 0; if (!box || !window.IntersectionObserver) { return; }
  function fit() { var d = Math.min(window.devicePixelRatio || 1, 2), n = box.offsetWidth, h = box.offsetHeight; if (n === w || !n) { return; } w = n; cv.width = Math.round(w * d); cv.height = Math.round(h * d); sky3.few(.32, 3); her.place(w, h, w * .325, h * .56, w * .27, d); }
  function tick(ms) { if (!on) { at = 0; return; } window.requestAnimationFrame(tick); if (at && ms - at < 39) { return; } sky3.draw(at ? Math.min((ms - at) / 1000, .1) : .016, 1, null); at = ms; }
  new IntersectionObserver(function (e) {
    var now = e[e.length - 1].isIntersecting; if (now && !cv) { try { cv = doc.createElement("canvas"); cv.setAttribute("aria-hidden", "true"); sky3 = Sky(cv); her = Nyx(sky3); box.textContent = ""; box.appendChild(cv); box.appendChild(her.el); her.el.classList.add("found"); fit(); } catch (x) { return; } }
    if (now && !on && sky3) { on = true; window.requestAnimationFrame(tick); } else if (!now) { on = false; }
  }, { rootMargin: "200px" }).observe(box);
  window.addEventListener("resize", function () { if (sky3) { fit(); } });
})();
/* ── the close: the horizon once more, and the name ──────────────────────────────────────────────────────────────────────── */
(function Close() {
  var box = doc.querySelector(".finale"), cv, sky2, on = false, T = 0, w = 0, h = 0, copy2, at = 0, drawn = 0, here = false; if (!box || !S || !window.IntersectionObserver) { return; } copy2 = Array.prototype.slice.call(box.querySelector(".copy").children);
  function fit() { w = box.offsetWidth; h = box.offsetHeight; T = S.top(box); if (cv) { var d = Math.min(window.devicePixelRatio || 1, level > 0 ? 1 : 2); cv.width = Math.round(w * d); cv.height = Math.round(h * d); cv.d = d; } }
  function tick(ms) {
    if (!on) { at = 0; return; } window.requestAnimationFrame(tick); var dt = at ? Math.min((ms - at) / 1000, .1) : 1 / 60; at = ms;
    var z = S.size(), a = T - h * .62, b = Math.min(T + h * .04, z[2]), q = clamp((S.y() - a) / (b - a), 0, 1), s = Math.max(w / 1920, h * .2 / 179), move = q !== drawn || (film && !film.dead); drawn = q;
    if (film && !film.dead && film.paused) { film.play().catch(function () { film.dead = true; }); }
    if (film && film.readyState >= 2) { sky2.put(film); }
    if (move) { sky2.draw(dt, ease(0, .5, q), { y: (h - 179 * s) * cv.d, s: s * cv.d, reach: .06 + 1.65 * ease(.12, .8, q), light: ease(0, .2, q) * (1 + .35 * ease(.2, .5, q) * (1 - ease(.55, .95, q))), ground: ease(.45, 1, q), flat: 0, fade: 1 }); }
    copy2.forEach(function (el, i) { var c = ease(.30 + i * .12, .70 + i * .12, q); el.style.opacity = c.toFixed(3); el.style.transform = "translate3d(0," + ((1 - c) * h * .05).toFixed(1) + "px,0)"; });
  }
  new IntersectionObserver(function (e) {
    if (!e[e.length - 1].isIntersecting || cv) { return; }
    try { cv = doc.createElement("canvas"); cv.className = "sky"; sky2 = Sky(cv); } catch (x) { cv = null; return; }
    if (pic.naturalWidth) { sky2.put(pic); } if (!film) { moveFilm(); } box.insertBefore(cv, box.firstChild); box.classList.add("alive"); see();
    cv.addEventListener("webglcontextlost", function () { on = false; box.classList.remove("alive"); copy2.forEach(function (el) { el.style.opacity = el.style.transform = ""; }); });
  }, { rootMargin: "1000px 0px" }).observe(box);
  function see() { if (here && !on && sky2) { on = true; fit(); drawn = -1; at = 0; window.requestAnimationFrame(tick); } else if (!here) { on = false; if (film && !seen) { film.pause(); } } }
  new IntersectionObserver(function (e) { here = e[e.length - 1].isIntersecting; see(); }).observe(box);
  window.addEventListener("resize", function () { fit(); drawn = -1; });
}());

measure(); scrolled(); p = want; window.requestAnimationFrame(frame);
}());
