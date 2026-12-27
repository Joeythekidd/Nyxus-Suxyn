#version 440
// Nyxus greeter — SHOOTING STARS over the starlight headliner (2026-12-02).
// Adapted from starlight.frag "SHOOTING STAR v3" (owner liked its speed): a bright white-hot HEAD that leads, a thin
// tapering tail that cools to ice-blue behind it, fade-in / fade-out envelope.  Differences from v3: the event
// (start, direction, travel, trail, depth) is chosen by QML so direction varies over the full 360 degrees, and
// everything is in DEVICE PIXELS so a FAR meteor is short/thin/faint and a CLOSE one long/bright/soft.
// Two slots (A,B) so an occasional PAIR can overlap.  Pure added light (alpha 0), like starlight.frag.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 uRes;     // x,y item size px
    vec4 uProg;    // x progress of slot A (0..1, <0 = off) · y slot B
    vec4 uA0;      // slot A: start x,y (px) · direction x,y (unit)
    vec4 uA1;      // slot A: travel px · trail px · brightness · width px
    vec4 uB0;
    vec4 uB1;
};

vec3 meteor(vec2 fc, float prog, vec4 p0, vec4 p1) {
    if (prog < 0.0 || prog > 1.0) return vec3(0.0);
    vec2 dir = p0.zw;
    float envelope = smoothstep(0.0, 0.10, prog) * (1.0 - smoothstep(0.55, 1.0, prog));
    vec2 head = p0.xy + dir * (prog * p1.x);
    float trailLen = p1.y * (0.55 + 0.45 * smoothstep(0.0, 0.35, prog));   // the tail grows out of the head
    vec2 tail = head - dir * trailLen;
    float along = clamp(dot(fc - tail, dir), 0.0, trailLen);
    float perp = length(fc - (tail + dir * along));
    float af = along / trailLen;                                           // 0 tail -> 1 head
    float sig = p1.w * mix(0.45, 1.0, af);                                 // hairline at the tip, a little wider at the head
    float streak = exp(-perp * perp / (2.0 * sig * sig)) * pow(af, 1.7);
    vec3 tailCol = mix(vec3(0.55, 0.70, 1.00), vec3(1.0, 0.98, 0.92), af);
    vec3 c = tailCol * streak * 1.4;
    float hd = length(fc - head);
    float hs = p1.w * 1.1;
    c += vec3(1.0, 0.99, 0.95) * exp(-hd * hd / (2.0 * hs * hs)) * 2.6;    // white-hot point
    c += vec3(0.80, 0.88, 1.00) * exp(-hd * hd / (2.0 * hs * hs * 22.0)) * 0.30;  // tight halo
    return c * envelope * p1.z;
}

void main() {
    vec2 fc = qt_TexCoord0 * uRes.xy;
    vec3 col = meteor(fc, uProg.x, uA0, uA1) + meteor(fc, uProg.y, uB0, uB1);
    col = min(col, vec3(9.0));
    col = 1.0 - exp(-col * 1.25);
    fragColor = vec4(col * qt_Opacity, 0.0);
}
