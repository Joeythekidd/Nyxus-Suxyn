#version 440
// viewer_adjust.frag - the Viewer's live preview of its basic edits. The SAME arithmetic as _adjust() in
// viewer-io.py (which writes the saved file), stage for stage, so the picture saved is the picture shown:
//   brightness (x 1+b) -> contrast about mid-grey -> saturation (mix with 601 luma)
//   -> warmth (red up / blue down) -> filter (0 none, 1 mono, 2 sepia); every stage clamped to 0..1.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float bright;
    float contrast;
    float sat;
    float warm;
    float filt;
};
layout(binding = 1) uniform sampler2D source;
void main() {
    vec4 t = texture(source, qt_TexCoord0);
    vec3 c = t.a > 0.0 ? t.rgb / t.a : vec3(0.0);
    c = clamp(c * (1.0 + bright), 0.0, 1.0);
    c = clamp((c - 0.5) * (1.0 + contrast) + 0.5, 0.0, 1.0);
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    c = clamp(mix(vec3(l), c, 1.0 + sat), 0.0, 1.0);
    c = clamp(c * vec3(1.0 + 0.25 * warm, 1.0, 1.0 - 0.25 * warm), 0.0, 1.0);
    if (filt > 0.5 && filt < 1.5) {
        c = vec3(dot(c, vec3(0.299, 0.587, 0.114)));
    } else if (filt >= 1.5) {
        c = clamp(vec3(dot(c, vec3(0.393, 0.769, 0.189)),
                       dot(c, vec3(0.349, 0.686, 0.168)),
                       dot(c, vec3(0.272, 0.534, 0.131))), 0.0, 1.0);
    }
    fragColor = vec4(c * t.a, t.a) * qt_Opacity;
}
