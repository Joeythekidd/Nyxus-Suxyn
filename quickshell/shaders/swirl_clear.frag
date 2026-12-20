#version 440
// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Portions Copyright (c) 2017 Pavel Dobryakov (WebGL-Fluid-Simulation), MIT licence: see LICENSE
// Nyxus Suxyn — swirl sim, CLEAR pass.
//
// Verbatim port of design/swirl-live.html FRAG.clear. Used once per frame to
// warm-start the pressure solve from 0.8 × last frame's solution, which is
// what lets 22 Jacobi iterations converge on a field this smooth.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float value;         // reference: pressure = 0.8
#ifdef NYX_OPEN_TOP
    // bar-fog-perf 2026-12-01: never read. Swirl.qml `_kickChain` writes a step counter into z so this
    // pass is marked dirty on every solver step (the open-top chain steps by schedule, not by `live`).
    vec4 texel;
#endif
};
layout(binding = 1) uniform sampler2D uTexture;

void main() {
#ifdef NYX_OPEN_TOP
    vec4 p = texture(uTexture, qt_TexCoord0);
    // bar-live-fix 2026-11-30 · NON-FINITE GUARD (open top only). The solver's feedback textures
    // are never cleared when they are created, and `_primed` counts animation ticks, not frames the
    // GPU rendered - so on some starts the chain reads a buffer nothing ever wrote. On the MSI's
    // NVIDIA that memory can hold NaN/Inf, and one NaN spreads through advection and the pressure
    // solve and stays for the life of the process: the bar drew NO paint at all on 5 of 7 shell
    // starts (solver stepping, view compiled, a forced bed changed not one pixel). The pressure
    // warm start re-enters through here each step, so a non-finite (or half-float garbage) texel is reset to
    // empty instead.
    if (any(isnan(p)) || any(isinf(p)) || any(greaterThan(abs(p), vec4(30000.0))))
        p = vec4(0.0);
    fragColor = value * p;
#else
    fragColor = value * texture(uTexture, qt_TexCoord0);
#endif
}
