#!/usr/bin/env python3
"""T-0327 (PRP-0573): the bar's smoke costs the GPU less and every texel of it is the one it was.

  1. words    Swirl.qml loads the `gather` pressure passes only where the context can run them and the shipped ones
              otherwise; the .qsb files are what the generator and the .frag files make.
  2. pressure swirl_pressure4/2.gather against the shipped swirl_pressure4/2, texel for texel: the bar's own field
              (1024x158) and small ones where the border is everywhere, the whole 22-iteration plan.
  3. splat    the stroke pass (plain and .open) against fixtures/t0327/swirl_splat.before.frag, the source as it was:
              the bar's own dye field with one to six strokes, dollop, pulse and bed.
  4. view     the last pass (plain and .open) against fixtures/t0327/swirl_view.before.frag, in every mode it has: the
              black smoke of the bar, light paint, fog, liquid, reference-exact. On the 8-bit layer it is drawn into
              there is no difference; for the black smoke a 16-bit one is looked at too (one rounding step at most).

2, 3 and 4 run the GLSL Qt loads here in an off-screen EGL context: no window, no shell. They need numpy, PyOpenGL and a
real GPU; without one they are SKIPPED (exit 77) after 1 has given its verdict.

  NYX_BITS_GPU=intel|amd     which GPU, where a machine has two
  NYX_BITS_GLSL=<folder>     take the GLSL from here (a machine without qsb); `--extract <folder>` writes it
  --time                     also time each pair of passes
"""
import os
import pathlib
import subprocess
import sys
import tempfile
import time

repo = pathlib.Path(__file__).resolve().parent.parent
SH = repo / "quickshell/shaders"
BEFORE = repo / "tests/fixtures/t0327"
QSB = "/usr/lib/qt6/bin/qsb"
PLAN = [4, 4, 4, 4, 4, 2]
os.environ.setdefault("LC_ALL", "C.UTF-8")
fails = []


def ok(cond, what):
    print(("ok   " if cond else "FAIL ") + what)
    if not cond:
        fails.append(what)


def run(*a):
    subprocess.run([str(x) for x in a], check=True, stdout=subprocess.DEVNULL)


def extract(out):
    """name -> GLSL, as Qt would hand it to the driver."""
    out = pathlib.Path(out)
    out.mkdir(parents=True, exist_ok=True)
    for name, ver in (("swirl_pressure", 330), ("swirl_pressure2", 330), ("swirl_pressure4", 330),
                      ("swirl_pressure2.gather", 400), ("swirl_pressure4.gather", 400),
                      ("swirl_splat", 330), ("swirl_splat.open", 330), ("swirl_view", 330), ("swirl_view.open", 330)):
        run(QSB, "-x", f"glsl,{ver}", "-o", out / f"{name}.glsl", SH / f"{name}.frag.qsb")
    with tempfile.TemporaryDirectory() as td:
        for one in ("splat", "view"):
            for name, more in ((f"{one}.before", []), (f"{one}.before.open", ["-D", "NYX_OPEN_TOP"])):
                run(QSB, "--glsl", "330", *more, "-o", f"{td}/x.qsb", BEFORE / f"swirl_{one}.before.frag")
                run(QSB, "-x", "glsl,330", "-o", out / f"{name}.glsl", f"{td}/x.qsb")


def words():
    qml = (repo / "quickshell/Swirl.qml").read_text()
    ok(all(f'(root._gl4 ? "shaders/swirl_pressure{k}.gather.frag.qsb" : "shaders/swirl_pressure{k}.frag.qsb")' in qml for k in (2, 4)),
       "Swirl.qml: the 2 and 4 links take the gather build when there is one")
    ok("GraphicsInfo.majorVersion >= 4" in qml and "GraphicsInfo.renderableType === GraphicsInfo.SurfaceFormatOpenGL" in qml
       and "GraphicsInfo.api === GraphicsInfo.OpenGL" in qml, "Swirl.qml: only on a desktop OpenGL 4 context")
    if not os.path.exists(QSB):
        print("     (no qsb here: the compiled files were not rebuilt)")
        return
    with tempfile.TemporaryDirectory() as td:
        def same(built, shipped):
            for v in ("400",) if "gather" in shipped else ("330", "300 es"):
                texts = []
                for f in (built, SH / shipped):
                    run(QSB, "-x", f"glsl,{v}", "-o", f"{td}/o.glsl", f)
                    texts.append(open(f"{td}/o.glsl").read())
                if texts[0] != texts[1]:
                    return False
            return True
        for k in (2, 4):
            run(sys.executable, SH / "gen-swirl-pressure.py", k, "gather", "-o", f"{td}/g.qsb")
            ok(same(f"{td}/g.qsb", f"swirl_pressure{k}.gather.frag.qsb"), f"swirl_pressure{k}.gather is what the generator makes")
            plain = subprocess.run([sys.executable, SH / "gen-swirl-pressure.py", str(k)], capture_output=True, text=True, check=True)
            ok(plain.stdout == (SH / f"swirl_pressure{k}.frag").read_text(), f"swirl_pressure{k}.frag is what the generator makes")
        for one in ("swirl_splat", "swirl_view"):
            for name, more in ((one, []), (one + ".open", ["-D", "NYX_OPEN_TOP"])):
                run(QSB, "--glsl", "300 es,330", *more, "-o", f"{td}/s.qsb", SH / f"{one}.frag")
                ok(same(f"{td}/s.qsb", f"{name}.frag.qsb"), f"{name}.frag.qsb is what {one}.frag makes")


VERT = """#version 330
out vec2 qt_TexCoord0;
void main() { vec2 p = vec2((gl_VertexID & 1) * 2, gl_VertexID & 2); qt_TexCoord0 = p; gl_Position = vec4(p * 2. - 1., 0, 1); }"""


def gpu(folder, timing):
    want = os.environ.get("NYX_BITS_GPU", "").lower()
    try:
        import numpy as np
        os.environ["PYOPENGL_PLATFORM"] = "egl"
        from OpenGL import EGL, GL as G
        from OpenGL.EGL.EXT.device_base import egl_get_devices
        from OpenGL.EGL.EXT.platform_base import eglGetPlatformDisplayEXT
        from OpenGL.EGL.EXT.platform_device import EGL_PLATFORM_DEVICE_EXT
    except ImportError as e:
        print(f"SKIP the texels: {e}")
        return False
    name = None
    for dev in egl_get_devices():
        try:
            dpy = eglGetPlatformDisplayEXT(EGL_PLATFORM_DEVICE_EXT, dev, None)
            if not EGL.eglInitialize(dpy, None, None):
                continue
            EGL.eglBindAPI(EGL.EGL_OPENGL_API)
            att = (EGL.EGLint * 5)(EGL.EGL_SURFACE_TYPE, EGL.EGL_PBUFFER_BIT, EGL.EGL_RENDERABLE_TYPE, EGL.EGL_OPENGL_BIT, EGL.EGL_NONE)
            cfg, n = (EGL.EGLConfig * 1)(), EGL.EGLint()
            EGL.eglChooseConfig(dpy, att, cfg, 1, n)
            ctx = EGL.eglCreateContext(dpy, cfg[0], EGL.EGL_NO_CONTEXT, (EGL.EGLint * 5)(0x3098, 4, 0x30FB, 0, EGL.EGL_NONE))
            if not EGL.eglMakeCurrent(dpy, EGL.EGL_NO_SURFACE, EGL.EGL_NO_SURFACE, ctx):
                continue
            r = G.glGetString(G.GL_RENDERER).decode()
        except Exception:
            continue
        if "llvmpipe" not in r and "softpipe" not in r and want in r.lower():
            name = r
            break
    if not name:
        print("SKIP the texels: no such GPU here")
        return False
    print("GPU  " + name)

    def program(which):
        p = G.glCreateProgram()
        for kind, src in ((G.GL_VERTEX_SHADER, VERT), (G.GL_FRAGMENT_SHADER, open(f"{folder}/{which}.glsl").read())):
            s = G.glCreateShader(kind)
            G.glShaderSource(s, src)
            G.glCompileShader(s)
            if not G.glGetShaderiv(s, G.GL_COMPILE_STATUS):
                sys.exit(f"{which}: {G.glGetShaderInfoLog(s)}")
            G.glAttachShader(p, s)
        G.glLinkProgram(p)
        return p

    def texture(w, h, data=None, fmt=G.GL_RGBA16F):
        t = G.glGenTextures(1)
        G.glBindTexture(G.GL_TEXTURE_2D, t)
        G.glTexImage2D(G.GL_TEXTURE_2D, 0, fmt, w, h, 0, G.GL_RGBA, G.GL_HALF_FLOAT, data)
        for key, v in ((G.GL_TEXTURE_MIN_FILTER, G.GL_NEAREST), (G.GL_TEXTURE_MAG_FILTER, G.GL_NEAREST),
                       (G.GL_TEXTURE_WRAP_S, G.GL_CLAMP_TO_EDGE), (G.GL_TEXTURE_WRAP_T, G.GL_CLAMP_TO_EDGE)):
            G.glTexParameteri(G.GL_TEXTURE_2D, key, v)
        return t

    def draw(p, out, w, h, tex, uni, times=1):
        G.glViewport(0, 0, w, h)
        G.glUseProgram(p)
        G.glFramebufferTexture2D(G.GL_FRAMEBUFFER, G.GL_COLOR_ATTACHMENT0, G.GL_TEXTURE_2D, out, 0)
        for unit, (nm, t) in enumerate(tex.items()):
            G.glActiveTexture(G.GL_TEXTURE0 + unit)
            G.glBindTexture(G.GL_TEXTURE_2D, t)
            G.glUniform1i(G.glGetUniformLocation(p, nm), unit)
        for i in range(G.glGetProgramiv(p, G.GL_ACTIVE_UNIFORMS)):
            nm = G.glGetActiveUniform(p, i)[0]
            nm = nm.decode() if isinstance(nm, bytes) else nm
            v = uni.get(nm.split(".")[-1])
            if v is None:
                continue
            loc = G.glGetUniformLocation(p, nm)
            if isinstance(v, (int, float)):
                G.glUniform1f(loc, v)
            else:
                G.glUniform4f(loc, *[float(x) for x in v])
        for _ in range(times):
            G.glDrawArrays(G.GL_TRIANGLES, 0, 3)

    def read(w, h):
        return np.frombuffer(G.glReadPixels(0, 0, w, h, G.GL_RGBA, G.GL_HALF_FLOAT), np.uint16).reshape(h, w, 4).copy()

    def cost(p, out, w, h, tex, uni):
        best = []
        draw(p, out, w, h, tex, uni)
        G.glFinish()
        t0 = time.monotonic()
        draw(p, out, w, h, tex, uni, 3)
        G.glFinish()
        # about 20 ms in one go, never more: a small GPU that is kept busy too long is reset by its driver
        times = max(1, min(200, int(0.020 / max(1e-5, (time.monotonic() - t0) / 3))))
        for _ in range(9):
            q = G.glGenQueries(1)
            q = int(q[0]) if hasattr(q, "__len__") else int(q)
            G.glBeginQuery(G.GL_TIME_ELAPSED, q)
            draw(p, out, w, h, tex, uni, times)
            G.glEndQuery(G.GL_TIME_ELAPSED)
            best.append(int(G.glGetQueryObjectuiv(q, G.GL_QUERY_RESULT)) / (times * 1000.0))
            G.glFinish()
        return min(best)

    G.glBindFramebuffer(G.GL_FRAMEBUFFER, G.glGenFramebuffers(1))
    G.glBindVertexArray(G.glGenVertexArrays(1))
    G.glDisable(G.GL_DITHER)
    rng = np.random.default_rng(327)

    # ── pressure ──
    P = {k: program(k) for k in ("swirl_pressure", "swirl_pressure2", "swirl_pressure4", "swirl_pressure2.gather", "swirl_pressure4.gather")}

    def solve(w, h, tp, td, ping, links, sfx):
        cur = tp
        for i, k in enumerate(links):
            draw(P[f"swirl_pressure{k if k > 1 else ''}{sfx if k > 1 else ''}"], ping[i & 1], w, h, {"uPressure": cur, "uDivergence": td}, {"texel": (1 / w, 1 / h, 0, 0)})
            cur = ping[i & 1]
        return read(w, h)[..., 0]

    n = bad = signs = singles = caught = 0
    for w, h in ((1024, 158), (1024, 96), (627, 96), (173, 41), (9, 9), (5, 3), (2, 2)):
        ping = [texture(w, h), texture(w, h)]
        yy, xx = np.mgrid[0:h, 0:w]
        wide = lambda: np.clip(rng.normal(0, 1, (h, w)) * 10 ** rng.uniform(-8, 4, (h, w)), -65000, 65000)  # noqa: E731
        pairs = [(rng.normal(0, s, (h, w)), rng.normal(0, s, (h, w))) for s in (1, 5000, 3e-6)]
        pairs += [(200 * np.sin(xx / 17) * np.cos(yy / 9), 80 * np.cos(xx / 31 + yy / 7)), (0 * xx, 0 * xx), (0 * xx, -1e-7 * (xx % 3))]
        pairs += [(wide(), wide()) for _ in range(14)]
        for p, d in pairs:
            tp, td = (texture(w, h, np.dstack([a, 0 * xx, 0 * xx, 0 * xx + 1]).astype(np.float16).tobytes()) for a in (p, d))
            old, new = solve(w, h, tp, td, ping, PLAN, ""), solve(w, h, tp, td, ping, PLAN, ".gather")
            same_value = old.view(np.float16) == new.view(np.float16)
            n, bad, signs = n + 1, bad + int((~same_value).sum()), signs + int((same_value & (old != new)).sum())
            singles += int((solve(w, h, tp, td, ping, [1] * 22, "") != old).sum())
            caught += int((solve(w, h, tp, td, ping, [4, 4, 4, 4, 4, 1], ".gather") != old).any())
            G.glDeleteTextures([tp, td])
    ok(bad == 0, f"pressure: {n} fields, {bad} texels with another value (and {signs} zeros with the other sign)")
    ok(caught > n // 2, f"pressure control: one iteration too few is noticed in {caught} of {n}")
    print(f"     (the shipped 4+4+4+4+4+2 against 22 single links on this GPU: {singles} texels differ)")
    if timing:
        w, h = 1024, 158
        tp, td, out = texture(w, h), texture(w, h), texture(w, h)
        for k in (4, 2):
            a, b = (cost(P[f"swirl_pressure{k}{s}"], out, w, h, {"uPressure": tp, "uDivergence": td}, {"texel": (1 / w, 1 / h, 0, 0)}) for s in ("", ".gather"))
            print(f"time pressure{k}: {a:.1f} -> {b:.1f} us ({100 * (b / a - 1):+.0f} %)")

    # ── splat ──
    ramp = {f"r{i}": (*rng.uniform(0, 1, 3), 1) for i in range(7)}
    n = bad = 0
    caught = 0
    for sfx in (".open", ""):
        S = [program("splat.before" + sfx), program("swirl_splat" + sfx)]
        for w, h in ((2304, 354), (1024, 158), (300, 224)):
            out = texture(w, h)
            field = rng.gamma(0.4, 0.3, (h, w, 4))
            tt = texture(w, h, field.astype(np.float16).tobytes())
            for case in range(24):
                asp = w / h * 1.4
                u = dict(ramp, mode=float(case % 4 != 3), aspect=asp, time=float(rng.uniform(0, 900)), sweep=(0.05, 0.95, 1.2, 0),
                         tank=(1.4, 0.4, 210, 1), heat=(0.8 * (case % 3 > 0), 0.01 * (case % 2), 0.7, 0.1), bed=(0.02, 0.01, 0.02, 0))
                for i in range(6):
                    on = i <= case % 6
                    x, y = rng.uniform(0, 1), rng.uniform(-0.3, 1)
                    cnt = int(rng.integers(1, 33 if case > 11 else 5))
                    u[f"sA{i}"] = (x, y, x + rng.normal(0, 0.03), y + rng.normal(0, 0.1))
                    u[f"sB{i}"] = (cnt * on, 10 ** rng.uniform(-4, -1.3), rng.normal(0, 900), rng.normal(0, 900))
                    u[f"sC{i}"] = (rng.uniform(0, 0.6) * (rng.random() > 0.15), rng.uniform(0, 97), 0, 0)
                u["dolA"] = (rng.uniform(0, 1), rng.uniform(0, 1), float(case % 5 == 4), rng.uniform(0, 97))
                u["dolB"] = (0.004, 0.3, -0.8, 0.9)
                u["pls"] = (rng.uniform(0, 1), rng.uniform(0, 1), 0.4 * (case % 3 == 1), 0.004)
                got = []
                for p in S:
                    draw(p, out, w, h, {"uTarget": tt}, u)
                    got.append(read(w, h))
                off = np.argwhere(got[0] != got[1])
                n, bad = n + 1, bad + len({tuple(o[:2]) for o in off})
                for y, x, c in off[:0 if bad > 100 and n > 9 else 3]:
                    print(f"     {w}x{h}{sfx} case {case} at {x},{y} channel {c}: {got[0][y, x, c]:#06x} -> {got[1][y, x, c]:#06x}")
                caught += int((got[0] != field.astype(np.float16).view(np.uint16)).any())
            if timing and w == 2304:
                a, b = (cost(p, out, w, h, {"uTarget": tt}, dict(u, mode=1.0)) for p in S)
                print(f"time splat{sfx}, six long strokes: {a:.1f} -> {b:.1f} us ({100 * (b / a - 1):+.0f} %)")
                for i in range(6):
                    u[f"sB{i}"] = (1.0, 0.004, 9, 9)
                a, b = (cost(p, out, w, h, {"uTarget": tt}, dict(u, mode=1.0, dolA=(0, 0, 0, 0))) for p in S)
                print(f"time splat{sfx}, six short strokes: {a:.1f} -> {b:.1f} us ({100 * (b / a - 1):+.0f} %)")
    ok(bad == 0, f"splat: {n} pictures, {bad} texels differ")
    ok(caught == n, f"splat control: the pass draws something in {caught} of {n}")

    # ── view ──
    w, h, dw, dh = 1920, 210, 2304, 354
    yy, xx = np.mgrid[0:dh, 0:dw]
    n = bad = drawn = fine = finest = 0
    fields = []
    for k in range(3):     # smoke-like: soft bands with fine grain, empty at the top
        f = sum(np.maximum(0, np.sin(xx / a + 3 * np.sin(yy / b + k) + k * c)) ** 6 for a, b, c in ((61, 23, 1), (17, 41, 2), (190, 60, 3)))
        f = f[..., None] * rng.uniform(0.05, 0.5, 4) * np.clip((yy / dh - 0.3) * 3, 0, 1)[..., None]
        t = texture(dw, dh, (f * rng.uniform(0.9, 1.1, (dh, dw, 1))).astype(np.float16).tobytes())
        G.glGenerateMipmap(G.GL_TEXTURE_2D)
        G.glTexParameteri(G.GL_TEXTURE_2D, G.GL_TEXTURE_MIN_FILTER, G.GL_LINEAR_MIPMAP_LINEAR)
        G.glTexParameteri(G.GL_TEXTURE_2D, G.GL_TEXTURE_MAG_FILTER, G.GL_LINEAR)
        fields.append(t)
    modes = {"black": dict(shadow=(18, 0.9, 1.55, 40)), "light": {}, "fog": dict(fogA=(1, 6.2, 1.2, 140)), "black+fog": dict(shadow=(18, 0.9, 1.55, 40), fogA=(1, 6.2, 1.2, 140)),
             "liquid": dict(liquid=(0.8, 0.05, 3.6, 0.3), shadow=(18, 0.9, 1.55, 40)), "opaque": dict(base=(0.014, 0.018, 0.048, 1), shadow=(18, 0.9, 1.55, 40))}
    for sfx in (".open", ""):
        S = [program("view.before" + sfx), program("swirl_view" + sfx)]
        for mode, more in modes.items():
            for k, t in enumerate(fields):
                u = dict(qt_Opacity=0.45 if k else 1.0, time=33.7 * (k + 1), cornerRadius=14.0 * k, size=(w, 294, 1 / dw, 1 / dh), look=(1.1, 0.4, 1.05, 0.12 * (k % 2)), audio=(0.2 * k, 0, 0, 0.1 * k),
                         base=(0.014, 0.018, 0.048, 0), dissolve=(0.1 * (k == 2), 1, 0, 0), filament=(30, 0.3, 0.08, 0.12), liquidPool=(0.8, 0.8, 0.9, 1), contourTint=(0.4, 0.05, 0.3, 1), refractCfg=(0, 0, 0, 0),
                         contourTint2=(0.35, 0.05, 0.12, 1.0 * (k > 0)), tank=(1.4, 0.4, 210, 1), fogB=(1.8, 1.05, 0.34, 1), fogC=(0.2, 90, 4, 0.3), fogD=(0.9, 1.2, 0.2, 0), fogKey=(0.9, 0.9, 0.9, 0.85),
                         fogAmb=(0.1, 0.05, 0.1, 0.35), fogGlow=(0.2, 0.1, 0.2, 70), fogLight=(-0.4, 0.7, 0.6, 1), bolt0=(0, 0, 0, 1), bolt1=(0, 0, 0, 1), simTx=(1 / 1024, 1 / 158, 1.8, 1), shadow=(0, 0, 0, 0), liquid=(0, 0, 0, 0))
                u.update(more)
                for fmt in (G.GL_RGBA8, G.GL_RGBA16F) if mode == "black" else (G.GL_RGBA8,):
                    out, got = texture(w, h, None, fmt), []
                    for p in S:
                        draw(p, out, w, h, {"dye": t, "vel": t, "bg": t}, u)
                        got.append(read(w, h))
                    off = int((got[0] != got[1]).any(axis=2).sum())
                    if fmt != G.GL_RGBA8:       # far finer than what is drawn into: how close is it there?
                        step = int(np.abs(got[0].astype(int) - got[1].astype(int)).max())
                        fine, finest = fine + off, max(finest, step)
                        continue
                    n, bad, drawn = n + 1, bad + off, drawn + int(got[0].any())
                    if off:
                        print(f"     view{sfx} {mode} {k}: {off} pixels differ")
            if timing and mode == "black":
                a, b = (cost(p, out, w, h, {"dye": t, "vel": t, "bg": t}, u) for p in S)
                print(f"time view{sfx}, black smoke: {a:.1f} -> {b:.1f} us ({100 * (b / a - 1):+.0f} %)")
    ok(bad == 0, f"view: {n} pictures in {len(modes)} modes, {bad} pixels differ")
    ok(finest <= 1 and fine <= 20, f"view, black smoke on a 16-bit layer: {fine} of {6 * w * h} pixels differ, by {finest} step of the 16-bit number at most")
    ok(drawn == n, f"view control: the pass draws something in {drawn} of {n}")
    return True


def main():
    if sys.argv[1:2] == ["--extract"]:
        return extract(sys.argv[2])
    given = os.environ.get("NYX_BITS_GLSL")
    if not given:
        words()
    ran = False
    with tempfile.TemporaryDirectory() as td:
        if given or os.path.exists(QSB):
            if not given:
                extract(td)
            ran = gpu(given or td, "--time" in sys.argv)
        else:
            print("SKIP the texels: no qsb here")
    print("FAILED" if fails else "passed" if ran else "passed the words only")
    return 1 if fails else 0 if ran else 77


if __name__ == "__main__":
    sys.exit(main())
