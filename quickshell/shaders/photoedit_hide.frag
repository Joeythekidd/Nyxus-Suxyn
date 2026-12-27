#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// photoedit_hide.frag - the Photos editor's "Hide" mark, as it is previewed: the picture under the box as flat
// blocks. The blocks sit on a grid fixed to the PICTURE (not to the box), `block` picture pixels a side, and each
// shows the mean of what it covers (16 samples here; PhotoEditCore.py hide() takes the true mean of every pixel
// when it writes the file, where what was under the box is gone for good).
//   c = the box's middle and sz = its size, in picture pixels; ang = its turn (radians); img = the picture's size.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 c;
    vec2 sz;
    vec2 img;
    float ang;
    float block;
};
layout(binding = 1) uniform sampler2D source;
void main() {
    vec2 d = (qt_TexCoord0 - 0.5) * sz;
    float cs = cos(ang), sn = sin(ang);
    vec2 p = c + vec2(d.x * cs - d.y * sn, d.x * sn + d.y * cs);
    vec2 cell = floor(p / block) * block;
    vec4 sum = vec4(0.0);
    for (int j = 0; j < 4; j++)
        for (int i = 0; i < 4; i++)
            sum += texture(source, clamp((cell + (vec2(float(i), float(j)) + 0.5) * block * 0.25) / img, 0.0, 1.0));
    fragColor = (sum / 16.0) * qt_Opacity;
}
