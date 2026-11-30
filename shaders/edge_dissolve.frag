#version 440
// Fades a layer to nothing at its TOP edge over uPx pixels (eased: a straight ramp has a visible start, and a
// visible start is a line). Premultiplied in, premultiplied out. Used by BarSeam for the glass and the paint.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uPx;
    float uH;
};
layout(binding = 1) uniform sampler2D source;
void main() {
    float y = qt_TexCoord0.y * uH;
    float t = clamp(y / max(uPx, 1.0), 0.0, 1.0);
    float e = t * t * (3.0 - 2.0 * t);
    float a = e * e;                                   // feathered start, no line
    fragColor = texture(source, qt_TexCoord0) * (a * qt_Opacity);
}
