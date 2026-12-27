#version 440
// One cover, cropped to fill its tile (PreserveAspectCrop) and cut to a
// rounded rectangle, in a single pass straight from the image texture.
// Replaces the per-tile layer + MultiEffect mask (two offscreen passes per
// tile). The corner edge is anti-aliased over one device pixel.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;            // tile size in pixels
    float radius;             // corner radius in pixels
    vec4 crop;                // xy = uv offset, zw = uv scale (aspect crop)
};
layout(binding = 1) uniform sampler2D source;

void main()
{
    vec2 p = qt_TexCoord0 * itemSize;
    vec2 h = itemSize * 0.5;
    float r = min(radius, min(h.x, h.y));
    vec2 q = abs(p - h) - (h - vec2(r));
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float a = clamp(0.5 - d, 0.0, 1.0);
    vec2 uv = crop.xy + qt_TexCoord0 * crop.zw;
    vec4 c = texture(source, uv);
    fragColor = c * (a * qt_Opacity);
}
