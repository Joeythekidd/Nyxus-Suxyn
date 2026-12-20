#!/usr/bin/env python3
"""swirl_pressure2/4 against 22 single swirl_pressure links, texel for texel, on the real AMD GPU (Q-002).

Runs the SHIPPED .qsb files' GLSL 330 (what Qt loads here) in an off-screen EGL context: no window, no shell.
Each field is also solved on the CPU in strict fp32 + round-toward-zero fp16, so a miss says which side moved.
Needs python-opengl, numpy, qt6-shadertools and an AMD render node. Exit 0 = identical, 1 = not, 77 = no such GPU.
"""
import os
import subprocess
import sys
import tempfile

import numpy as np

os.environ["PYOPENGL_PLATFORM"] = "egl"
from OpenGL import EGL  # noqa: E402
from OpenGL.EGL.EXT.device_base import egl_get_devices  # noqa: E402
from OpenGL.EGL.EXT.platform_base import eglGetPlatformDisplayEXT  # noqa: E402
from OpenGL.EGL.EXT.platform_device import EGL_PLATFORM_DEVICE_EXT  # noqa: E402
from OpenGL.GL import *  # noqa: E402,F401,F403

SHADERS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "shaders")
QSB = "/usr/lib/qt6/bin/qsb"
PLAN = [4, 4, 4, 4, 4, 2]        # Swirl.qml _pPlan for 22 iterations
VERT = """#version 330
out vec2 qt_TexCoord0;
void main() { vec2 p = vec2((gl_VertexID & 1) * 2, gl_VertexID & 2); qt_TexCoord0 = p; gl_Position = vec4(p * 2. - 1., 0, 1); }"""


def context():
    for dev in egl_get_devices():
        dpy = eglGetPlatformDisplayEXT(EGL_PLATFORM_DEVICE_EXT, dev, None)
        try:
            if not EGL.eglInitialize(dpy, None, None):
                continue
        except Exception:
            continue
        EGL.eglBindAPI(EGL.EGL_OPENGL_API)
        want = (EGL.EGLint * 5)(EGL.EGL_SURFACE_TYPE, EGL.EGL_PBUFFER_BIT, EGL.EGL_RENDERABLE_TYPE, EGL.EGL_OPENGL_BIT, EGL.EGL_NONE)
        cfg, n = (EGL.EGLConfig * 1)(), EGL.EGLint()
        EGL.eglChooseConfig(dpy, want, cfg, 1, n)
        if not n.value:
            continue
        ctx = EGL.eglCreateContext(dpy, cfg[0], EGL.EGL_NO_CONTEXT, (EGL.EGLint * 5)(0x3098, 3, 0x30FB, 3, EGL.EGL_NONE))
        if EGL.eglMakeCurrent(dpy, EGL.EGL_NO_SURFACE, EGL.EGL_NO_SURFACE, ctx):
            name = glGetString(GL_RENDERER).decode()
            if "AMD" in name and "llvmpipe" not in name:
                return name
    return None


def program(k):
    f = os.path.join(SHADERS, f"swirl_pressure{k if k > 1 else ''}.frag.qsb")
    with tempfile.NamedTemporaryFile("r", suffix=".glsl") as out:
        subprocess.run([QSB, "-x", "glsl,330", "-o", out.name, f], check=True, stdout=subprocess.DEVNULL)
        frag = open(out.name).read()
    p = glCreateProgram()
    for kind, src in ((GL_VERTEX_SHADER, VERT), (GL_FRAGMENT_SHADER, frag)):
        s = glCreateShader(kind)
        glShaderSource(s, src)
        glCompileShader(s)
        if not glGetShaderiv(s, GL_COMPILE_STATUS):
            sys.exit(f"{f}: {glGetShaderInfoLog(s)}")
        glAttachShader(p, s)
    glLinkProgram(p)
    return p


def texture(w, h, data=None):
    t = glGenTextures(1)
    glBindTexture(GL_TEXTURE_2D, t)
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA16F, w, h, 0, GL_RGBA, GL_HALF_FLOAT, data)
    for key, v in ((GL_TEXTURE_MIN_FILTER, GL_NEAREST), (GL_TEXTURE_MAG_FILTER, GL_NEAREST),
                   (GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE), (GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)):
        glTexParameteri(GL_TEXTURE_2D, key, v)
    return t


def solve(progs, w, h, start, div, links, ping):
    glViewport(0, 0, w, h)
    cur = start
    for i, k in enumerate(links):
        p, out = progs[k], ping[i & 1]
        glUseProgram(p)
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, out, 0)
        for unit, (name, t) in enumerate((("uPressure", cur), ("uDivergence", div))):
            glActiveTexture(GL_TEXTURE0 + unit)
            glBindTexture(GL_TEXTURE_2D, t)
            glUniform1i(glGetUniformLocation(p, name), unit)
        for n in range(glGetProgramiv(p, GL_ACTIVE_UNIFORMS)):
            name = glGetActiveUniform(p, n)[0]
            name = name.decode() if isinstance(name, bytes) else name
            if name.endswith("texel"):
                glUniform4f(glGetUniformLocation(p, name), 1 / w, 1 / h, 0, 0)
        glDrawArrays(GL_TRIANGLES, 0, 3)
        cur = out
    return np.frombuffer(glReadPixels(0, 0, w, h, GL_RGBA, GL_HALF_FLOAT), np.uint16).reshape(h, w, 4)[..., 0].copy()


def rtz(x):
    half = x.astype(np.float16)
    bits = half.view(np.uint16).copy()
    bits[np.abs(half.astype(np.float32)) > np.abs(x)] -= 1
    return bits.view(np.float16)


def cpu(p, d, n):
    p, d = p.astype(np.float32), d.astype(np.float32)
    for _ in range(n):
        q = np.pad(p, 1, mode="edge")
        p = rtz(((((q[1:-1, :-2] + q[1:-1, 2:]) + q[:-2, 1:-1]) + q[2:, 1:-1]) - d) * np.float32(0.25)).astype(np.float32)
    return p.astype(np.float16).view(np.uint16)


def main():
    gpu = context()
    if not gpu:
        print("swirl_pressure_bits: SKIP, no AMD renderer here")
        return 77
    print(gpu)
    progs = {k: program(k) for k in (1, 2, 4)}
    glBindFramebuffer(GL_FRAMEBUFFER, glGenFramebuffers(1))
    glBindVertexArray(glGenVertexArrays(1))
    rng, bad, n = np.random.default_rng(7), 0, 0
    for w, h in ((627, 96), (1024, 96), (173, 41), (5, 3)):
        ping = [texture(w, h), texture(w, h)]
        yy, xx = np.mgrid[0:h, 0:w]
        wide = lambda: np.clip(rng.normal(0, 1, (h, w)) * 10 ** rng.uniform(-6, 4, (h, w)), -65000, 65000)  # noqa: E731
        pairs = [(rng.normal(0, s, (h, w)), rng.normal(0, s, (h, w))) for s in (1, 5000, 3e-6)]
        pairs += [(200 * np.sin(xx / 17) * np.cos(yy / 9), 80 * np.cos(xx / 31 + yy / 7)),
                  (rng.uniform(-65000, 65000, (h, w)), rng.uniform(-65000, 65000, (h, w)))]
        pairs += [(wide(), wide()) for _ in range(12)]
        for p, d in pairs:
            rgba = [np.zeros((h, w, 4), np.float16), np.zeros((h, w, 4), np.float16)]
            rgba[0][..., 0], rgba[1][..., 0] = np.clip(p, -65000, 65000), np.clip(d, -65000, 65000)
            tp, td = (texture(w, h, a.tobytes()) for a in rgba)
            ref = solve(progs, w, h, tp, td, [1] * 22, ping)
            new = solve(progs, w, h, tp, td, PLAN, ping)
            strict = cpu(rgba[0][..., 0], rgba[1][..., 0], 22)
            off = int((new != ref).sum())
            n, bad = n + 1, bad + (off > 0)
            if off or (strict != ref).any():
                print(f"{w}x{h}: {off} texels differ; from the CPU: single {int((strict != ref).sum())}, fused {int((strict != new).sum())}")
            if w > 100 and not (solve(progs, w, h, tp, td, [1] * 21, ping) != ref).any():
                sys.exit("control failed: 21 links gave the 22-link answer, this test proves nothing")
            glDeleteTextures([tp, td])
    print(f"swirl_pressure_bits: {n - bad} of {n} fields identical")
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main())
