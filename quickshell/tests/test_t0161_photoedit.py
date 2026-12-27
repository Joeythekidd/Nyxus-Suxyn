#!/usr/bin/env python3
"""T-0161: the Photos editor's tools, what the saved picture gets (PhotoEditCore.py through viewer-io.py `edit`)
and the ink the hand draws (ShotDoc.js fitStroke). Run: python3 tests/test_t0161_photoedit.py"""
import base64
import concurrent.futures
import importlib.util
import io
import json
import math
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True           # (test_repo_clean.py: no __pycache__ in the tree)
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

QS = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("PhotoEditCore", QS / "PhotoEditCore.py")
C = importlib.util.module_from_spec(spec)
spec.loader.exec_module(C)
FAILS = []


def check(name, ok, detail=""):
    ok = bool(ok)
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else " — " + str(detail)))
    if not ok:
        FAILS.append(name)
    return ok


def shotdoc(code: str):
    js = ('const fs=require("fs"),vm=require("vm");const ctx={};vm.createContext(ctx);'
          'vm.runInContext(fs.readFileSync(%s,"utf8").replace(/^\\.pragma.*$/m,""),ctx);'
          'const D=ctx;console.log(JSON.stringify((function(){%s})()));' % (json.dumps(str(QS / "ShotDoc.js")), code))
    r = subprocess.run(["node", "-e", js], capture_output=True, text=True, timeout=60)
    if r.returncode != 0:
        raise RuntimeError(r.stderr)
    return json.loads(r.stdout)


def noise_picture(w=640, h=480, seed=3):
    rng = np.random.default_rng(seed)
    return Image.fromarray(rng.integers(0, 256, (h, w, 3), dtype=np.uint8), "RGB")


def test_ink_fit():
    # a shaky slow-then-fast line: smooth, the ends where the hand put them, fuller where it was slow
    s = shotdoc('let raw=[];for(let i=0;i<80;i++){raw.push(50+i*6+((i%2)?0.9:-0.9),100+Math.sin(i/9)*40,i<40?i*20:800+(i-40)*4,-1)}'
                'return D.fitStroke(raw,10,1,"ink");')
    n = len(s) // 3
    xs, ys, ws = s[0::3], s[1::3], s[2::3]
    check("ink: starts and ends where the hand did", abs(xs[0] - 49.1) < 0.2 and abs(xs[-1] - (50 + 79 * 6 + 0.9)) < 0.2)
    turn = 0.0
    for i in range(1, n - 1):
        ax, ay, bx, by = xs[i] - xs[i - 1], ys[i] - ys[i - 1], xs[i + 1] - xs[i], ys[i + 1] - ys[i]
        la, lb = (ax * ax + ay * ay) ** 0.5, (bx * bx + by * by) ** 0.5
        if la > 0.3 and lb > 0.3:
            turn = max(turn, abs(np.arctan2(ax * by - ay * bx, ax * bx + ay * by)))
    check("ink: no kink left from a shaking hand", turn < 0.35, turn)
    slow, fast = np.mean(ws[n // 6:n // 3]), np.mean(ws[2 * n // 3:5 * n // 6])
    check("ink: fuller where the hand was slow", slow > fast * 1.25, (slow, fast))
    check("ink: the ends are drawn to a point", ws[0] < slow * 0.6 and ws[-1] < fast * 0.8, (ws[0], ws[-1]))
    m = shotdoc('let raw=[];for(let i=0;i<40;i++){raw.push(50+i*6,100,i*4,-1)}return D.fitStroke(raw,10,1,"high");')
    check("highlighter: one width", max(m[2::3]) == min(m[2::3]) == 10)
    p = shotdoc('let raw=[];for(let i=0;i<40;i++){raw.push(50+i*6,100,i*10,i<20?0.2:0.9)}return D.fitStroke(raw,10,1,"ink");')
    check("pen: pressure sets the width", np.mean(p[2::3][-10:]) > 1.6 * np.mean(p[2::3][:10]))
    h = shotdoc('const r={type:"rect",x1:10,y1:10,x2:110,y2:60,w:4,rot:Math.PI/2};'
                'return [D.hit(r,60,-14,3),D.hit(r,60,35,3),D.hit({type:"hide",x1:0,y1:0,x2:10,y2:10},5,5,0)];')
    check("a turned box is hit where it is drawn", h == [True, False, True], h)


def test_marks():
    base = noise_picture()
    a0 = np.asarray(base).copy()
    items = [{"type": "hide", "x1": 100, "y1": 100, "x2": 300, "y2": 220},
             {"type": "ink", "s": [350, 100, 12, 500, 160, 12, 560, 300, 6], "color": "#FF0000"},
             {"type": "high", "s": [60, 400, 30, 300, 400, 30], "color": "#FFFF00"},
             {"type": "rect", "x1": 400, "y1": 320, "x2": 600, "y2": 440, "color": "#0000FF", "w": 8, "rot": 0.3},
             {"type": "arrow", "x1": 60, "y1": 300, "x2": 300, "y2": 260, "color": "#00FF00", "w": 8},
             {"type": "step", "x": 320, "y": 60, "n": 3, "color": "#FF9500", "w": 5, "r": 24},
             {"type": "text", "x": 20, "y": 20, "text": "Hello", "size": 40, "color": "#FFFFFF", "plate": True, "w": 150, "h": 66}]
    out = np.asarray(C.marks(base, items, 640, 480, "Inter"))
    hid = out[104:216, 104:296].astype(int)
    blocks = len(np.unique(hid.reshape(-1, 3), axis=0))
    check("hide: only flat blocks are left under it", blocks <= 400, blocks)
    check("hide: the block means are the picture's own (mid grey for noise)", abs(hid.mean() - 127.5) < 6, hid.mean())
    # what was under it cannot come back: a different picture under the same box with the same block means
    # saves the same pixels
    src = a0.copy()
    src[100:220, 100:300] = np.asarray(noise_picture(seed=9))[100:220, 100:300]
    check("hide: the detail under it does not reach the file",
          np.abs(np.asarray(C.marks(Image.fromarray(src), items[:1], 640, 480, "")).astype(int)[110:210, 110:290]
                 - out[110:210, 110:290].astype(int)).max() < 40)
    check("ink: full colour on the line", tuple(out[160, 500]) == (255, 0, 0), out[160, 500])
    check("ink: nothing beside the line", (out[200, 400] == a0[200, 400]).all())
    yv = out[400, 180].astype(int)
    want = a0[400, 180].astype(float) * (1 - C.HIGH_ALPHA) + np.array([255.0, 255.0, 0.0]) * C.HIGH_ALPHA
    check("highlighter: the picture shows through", np.abs(yv - want).max() <= 1.5, (yv, want))
    check("arrow: the point is filled", tuple(out[262, 290]) == (0, 255, 0), out[262, 290])
    check("step: a disc of its colour", tuple(out[60, 302]) == (255, 149, 0), out[60, 302])
    check("text: a plate of its colour", tuple(out[26, 26]) == (255, 255, 255), out[26, 26])
    check("the rest of the picture is untouched", (out[460:, 600:] == a0[460:, 600:]).all())
    half = np.asarray(C.marks(base.resize((320, 240)), items, 640, 480, "Inter"))
    check("marks scale with another decode size", tuple(half[80, 250]) == (255, 0, 0), half[80, 250])


def test_edit_cli():
    with tempfile.TemporaryDirectory() as d:
        env = dict(os.environ, HOME=d, XDG_CACHE_HOME=d + "/c", XDG_CONFIG_HOME=d + "/k")
        p = Path(d) / "pic.png"
        noise_picture(200, 100).save(p)
        ops = {"marks": [{"type": "rect", "x1": 20, "y1": 20, "x2": 60, "y2": 60, "color": "#FF0000", "w": 6, "fill": True}],
               "iw": 200, "ih": 100, "rot": 90, "format": "png"}
        r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "edit", str(p), json.dumps(ops), "copy"],
                           capture_output=True, text=True, env=env, timeout=120)
        j = json.loads(r.stdout or "{}")
        check("edit: a marked picture is saved as a copy", r.returncode == 0 and j.get("ok") is True, r.stdout + r.stderr)
        if j.get("ok"):
            im = Image.open(j["out"])
            check("edit: the mark turned with the picture", im.size == (100, 200) and tuple(im.convert("RGB").getpixel((79, 40)))[0] == 255,
                  (im.size, im.convert("RGB").getpixel((79, 40))))
            check("edit: the original is untouched", p.is_file() and Path(j["out"]) != p)


# ── B · Light and Colour ─────────────────────────────────────────────────────────────────────────────────────
def mathjs(code: str):
    js = ('const fs=require("fs"),vm=require("vm");const ctx={};vm.createContext(ctx);'
          'vm.runInContext(fs.readFileSync(%s,"utf8").replace(/^\\.pragma.*$/m,""),ctx);'
          'const M=ctx;console.log(JSON.stringify((function(){%s})()));' % (json.dumps(str(QS / "PhotoEditMath.js")), code))
    r = subprocess.run(["node", "-e", js], capture_output=True, text=True, timeout=60)
    if r.returncode != 0:
        raise RuntimeError(r.stderr)
    return json.loads(r.stdout)


def shader_pixel(c, g):
    """shaders/viewer_adjust.frag main(), one pixel at a time and written out plainly: the reference the fast
    (whole-picture) sums of PhotoEditCore.grade are held against."""
    import math
    cl = lambda v: 0.0 if v < 0 else 1.0 if v > 1 else v
    luma = lambda c: 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]
    mixl = lambda c, k: [cl(luma(c) + (x - luma(c)) * k) for x in c]
    hues = [0, 30, 60, 120, 180, 240, 280, 320, 360]

    def tone(v):
        v = cl(v * 2 ** (1.5 * g["expo"]))
        v = cl(v + g["sh"] * 0.6 * 4 * v * (1 - v) * (1 - v))
        v = cl(v + g["hi"] * 0.6 * 4 * v * v * (1 - v))
        v = cl(v + g["whites"] * 0.3 * v ** 3)
        v = cl(v + g["blacks"] * 0.3 * (1 - v) ** 3)
        v = cl(v * (1 + g["bright"]))
        return cl((v - 0.5) * (1 + g["contrast"]) + 0.5)

    def curve(d, v):
        t = v * 15
        i = int(min(math.floor(t), 14))
        f = t - i
        p0, p1, p2, p3 = d[max(i - 1, 0)], d[i], d[i + 1], d[min(i + 2, 15)]
        return cl(v + p1 + 0.5 * f * (p2 - p0 + f * (2 * p0 - 5 * p1 + 4 * p2 - p3 + f * (3 * (p1 - p2) + p3 - p0))))

    def hue_of(c):
        mx, mn = max(c), min(c)
        d = mx - mn
        h = 0.0
        if d > 0.00001:
            h = ((c[1] - c[2]) / d) % 6 if mx == c[0] else (c[2] - c[0]) / d + 2 if mx == c[1] else (c[0] - c[1]) / d + 4
        return h * 60, d

    def among(t, h):
        v = t[0]
        for j in range(8):
            if hues[j] <= h < hues[j + 1]:
                f = (h - hues[j]) / (hues[j + 1] - hues[j])
                v = t[j] * (1 - f) + t[(j + 1) & 7] * f
        return v

    def smooth(a, b, x):
        t = cl((x - a) / (b - a))
        return t * t * (3 - 2 * t)

    hue_colour = lambda h: [cl(abs((h * 6 + k) % 6 - 3) - 1) for k in (0, 4, 2)]
    c = [curve(g["curve"][k], tone(c[k])) for k in range(3)]
    c = mixl(c, 1 + g["sat"])
    c = mixl(c, 1 + g["vib"] * (1 - (max(c) - min(c))))
    c = [cl(c[0] * (1 + 0.25 * g["warm"])), cl(c[1]), cl(c[2] * (1 - 0.25 * g["warm"]))]
    c = [c[0], cl(c[1] * (1 - 0.25 * g["tint"])), c[2]]
    h, d = hue_of(c)
    w = smooth(0.03, 0.18, d)
    turn, strength, light = among(g["hue"], h) * w, among(g["strength"], h) * w, among(g["light"], h) * w
    if turn != 0:
        mn = max(c) - d
        c = [mn + d * x for x in hue_colour(((h + turn * 30) % 360) / 360)]
    c = mixl(c, 1 + strength)
    c = [cl(x * (1 + 0.6 * light)) for x in c]
    if g["bw"]:
        h, d = hue_of(c)
        c = [cl(luma(c) * (1 + 0.8 * among(g["mix"], h) * smooth(0.03, 0.18, d)))] * 3
    f = g["filt"]
    if f == 1:
        c = [luma(c)] * 3
    elif f == 2:
        c = [cl(0.393 * c[0] + 0.769 * c[1] + 0.189 * c[2]), cl(0.349 * c[0] + 0.686 * c[1] + 0.168 * c[2]), cl(0.272 * c[0] + 0.534 * c[1] + 0.131 * c[2])]
    elif f == 3:
        c = [cl((x - 0.5) * 1.12 + 0.5) for x in mixl(c, 1.35)]
    elif f == 4:
        c = mixl([cl(0.08 + x * 0.84) for x in c], 0.8)
    elif f == 5:
        c = [cl(c[0] * 0.92), c[1], cl(c[2] * 1.08)]
    elif f == 6:
        c = [cl((luma(c) - 0.5) * 1.35 + 0.5)] * 3
    if g["split"] is not None:
        hs, ss, hh, hs2, bal = g["split"]
        l = cl(luma(c) + 0.5 * bal)
        ts, th = hue_colour(hs), hue_colour(hh)
        c = [cl(c[k] + (ts[k] - luma(ts)) * ss * 0.5 * (1 - l) * (1 - l) + (th[k] - luma(th)) * hs2 * 0.5 * l * l) for k in range(3)]
    return c


def random_ops(rng, full=True):
    u = lambda: round(float(rng.uniform(-1, 1)), 3)
    ops = {k: u() for k in ("expo", "sh", "hi", "whites", "blacks", "bright", "contrast", "sat", "vib", "warm", "tint")}
    ops["curve"] = {k: [round(float(x), 4) for x in rng.uniform(-0.15, 0.15, 16)] for k in ("r", "g", "b")}
    ops["hsl"] = {k: [u() for _ in range(8)] for k in ("h", "s", "l")}
    ops["filter"] = ["none", "mono", "sepia", "vivid", "fade", "cool", "noir"][int(rng.integers(0, 7))]
    if full and rng.random() < 0.4:
        ops["bw"] = {"mix": [u() for _ in range(8)]}
    if rng.random() < 0.7:
        ops["split"] = [float(rng.uniform(0, 360)), float(rng.uniform(0, 1)), float(rng.uniform(0, 360)), float(rng.uniform(0, 1)), u()]
    return ops


def test_grade_is_the_shader():
    rng = np.random.default_rng(11)
    worst = 0.0
    for n in range(40):
        ops = random_ops(rng) if n else {"hsl": {"h": [1, -1, 1, -1, 1, -1, 1, -1], "s": [0] * 8, "l": [0] * 8}}     # the first: hue turns alone
        px = rng.integers(0, 256, (1, 60, 3), dtype=np.uint8)
        px[0, :8] = [[255, 0, 0], [0, 255, 0], [0, 0, 255], [128, 128, 128], [0, 0, 0], [255, 255, 255], [255, 255, 0], [200, 100, 100]]
        got = np.asarray(C.grade(Image.fromarray(px), ops)).astype(float)[0]
        g = C.grade_plan(ops)
        g = dict(g, curve=[list(map(float, k)) for k in g["curve"]], hue=list(map(float, g["hue"])), strength=list(map(float, g["strength"])),
                 light=list(map(float, g["light"])), mix=list(map(float, g["mix"])))
        for i in range(60):
            want = shader_pixel([v / 255.0 for v in px[0, i]], g)
            worst = max(worst, max(abs(got[i][k] - want[k] * 255.0) for k in range(3)))
    check("grade: the whole-picture sums are the shader's sums, pixel for pixel (2400 pixels, 40 random edits)", worst <= 1.01, "worst difference %.2f of 255" % worst)


def test_grade_each_thing():
    base = noise_picture(64, 48)
    a0 = np.asarray(base)
    check("grade: nothing set changes nothing", np.array_equal(np.asarray(C.grade(base, {})), a0))
    one = lambda rgb, ops: tuple(int(v) for v in np.asarray(C.grade(Image.new("RGB", (4, 4), rgb), ops))[1, 1])
    check("whites lifts the bright end and leaves the dark end", one((230, 230, 230), {"whites": 1})[0] > 250 and one((20, 20, 20), {"whites": 1})[0] <= 21)
    check("blacks crushes the dark end and leaves the bright end", one((20, 20, 20), {"blacks": -1})[0] < 5 and one((235, 235, 235), {"blacks": -1})[0] >= 234)
    dull, strong = one((140, 120, 110), {"vib": 1}), one((250, 20, 20), {"vib": 1})
    check("vibrance moves a dull colour more than a strong one", (dull[0] - dull[2]) - 30 > (strong[0] - strong[2]) - 230 and dull[0] - dull[2] > 45, (dull, strong))
    check("tint moves green alone", one((120, 120, 120), {"tint": 1}) == (120, 90, 120) and one((120, 120, 120), {"tint": -1}) == (120, 150, 120))
    red_off = {"hsl": {"h": [0] * 8, "s": [-1, 0, 0, 0, 0, 0, 0, 0], "l": [0] * 8}}
    r, b, g = one((220, 40, 40), red_off), one((40, 40, 220), red_off), one((128, 128, 128), red_off)
    check("each colour by itself: red taken out leaves blue and grey alone", r[0] == r[1] == r[2] and b == (40, 40, 220) and g == (128, 128, 128), (r, b, g))
    turned = one((220, 40, 40), {"hsl": {"h": [1, 0, 0, 0, 0, 0, 0, 0], "s": [0] * 8, "l": [0] * 8}})
    check("each colour by itself: red turned a step is orange", turned[0] == 220 and 120 <= turned[1] <= 140 and turned[2] == 40, turned)
    plain, lifted = one((40, 40, 220), {"bw": {"mix": [0] * 8}}), one((40, 40, 220), {"bw": {"mix": [0, 0, 0, 0, 0, 1, 0, 0]}})
    check("black and white is grey, and the mix makes a colour come out lighter", plain[0] == plain[1] == plain[2] and lifted[0] == lifted[2] and lifted[0] > plain[0] + 30, (plain, lifted))
    dark, light = one((30, 30, 30), {"split": [240, 1, 60, 0, 0]}), one((230, 230, 230), {"split": [240, 1, 60, 0, 0]})
    check("split toning: a blue put in the shadows is in the shadows", dark[2] > dark[0] + 20 and abs(light[2] - light[0]) <= 2, (dark, light))
    s_curve = mathjs('var c=M.identity(); c=M.addPoint(c,"m",0.25,0.15).curve; c=M.addPoint(c,"m",0.75,0.85).curve; return M.knots(c);')
    lo, mid, hi = (one((v, v, v), {"curve": s_curve})[0] for v in (64, 128, 191))
    check("the curve: an S makes the darks darker and the lights lighter", lo < 50 and abs(mid - 128) <= 2 and hi > 205, (lo, mid, hi))
    rgba = Image.new("RGBA", (8, 8), (200, 50, 50, 77))
    check("the see-through part of a picture is kept", np.asarray(C.grade(rgba, {"vib": 1, "whites": .5}))[..., 3].tolist() == [[77] * 8] * 8)
    bad = {"whites": "x", "blacks": float("nan"), "vib": 9, "tint": None, "curve": {"r": [1] * 3, "g": "no", "b": [float("inf")] * 16},
           "hsl": {"h": ["a"] * 8, "s": [9] * 20, "l": 3}, "bw": {"mix": None}, "split": [1, 2, "x", 4, 5], "filter": "nope"}
    try:
        out = np.asarray(C.grade(base, bad))
        check("numbers that are no numbers do no harm", out.shape == a0.shape)
    except Exception as e:  # noqa: BLE001
        check("numbers that are no numbers do no harm", False, repr(e))


def test_curve_three_ways():
    r = mathjs("""var c=M.identity(); c=M.addPoint(c,"m",0.3,0.2).curve; c=M.addPoint(c,"m",0.7,0.9).curve; c=M.addPoint(c,"b",0.5,0.35).curve;
        var k=M.knots(c), xs=[], pts=[], kn=[], full=M.identity(), n=0;
        for (var i=0;i<=50;i++){ xs.push(i/50); pts.push(M.evalCurve(c.m,i/50)); kn.push(M.fromKnots(k.r,i/50)); }
        while (M.addPoint(full,"r",0.05+n*0.1,0.5)) { full=M.addPoint(full,"r",0.05+n*0.1,0.5).curve; n++; }
        var moved=M.movePoint(c,"m",1,0.99,2), gone=M.removePoint(c,"m",1), end=M.removePoint(M.movePoint(c,"m",0,0.4,0.3),"m",0);
        return {k:k, xs:xs, pts:pts, kn:kn, ident:M.knots(M.identity()), isId:[M.isIdentity(M.identity()),M.isIdentity(c)], full:full.r.length,
                moved:moved.m, gone:gone.m.length, end:end.m[0], flat:M.evalCurve([[0,0.5],[1,0.5]],0.3)};""")
    check("curve: a straight curve is 16 zeros a channel", r["ident"] == {"r": [0] * 16, "g": [0] * 16, "b": [0] * 16} and r["isId"] == [True, False])
    check("curve: the knots draw the dragged curve (within 1.5 %)", max(abs(a - b) for a, b in zip(r["pts"], r["kn"])) < 0.015, max(abs(a - b) for a, b in zip(r["pts"], r["kn"])))
    check("curve: it never swings past its points", all(0.0 <= v <= 1.0 for v in r["pts"]) and all(b >= a - 1e-9 for a, b in zip(r["pts"], r["pts"][1:])))
    py = C._curve(np.array(r["k"]["r"], np.float32), np.array(r["xs"], np.float32))
    check("curve: the panel's sum and the saved file's sum agree", float(np.abs(py - np.array(r["kn"], np.float32)).max()) < 1e-5)
    check("curve: blue has its own bend on top of the one for all", r["k"]["b"] != r["k"]["r"] and r["k"]["g"] == r["k"]["r"])
    check("curve: at most eight points, a point stays between its neighbours, an end goes back to its corner",
          r["full"] == 8 and r["moved"][1][0] <= r["moved"][2][0] - 0.03 + 1e-9 and r["moved"][1][1] == 1 and r["gone"] == 3 and r["end"] == [0, 0] and r["flat"] == 0.5, r)


def test_grey_picker():
    cast = Image.new("RGB", (200, 160), (176, 150, 128))
    r = C.wb_pick(cast, {}, 0.5, 0.5)
    after = np.asarray(C.grade(cast, {"warm": r.get("warm", 0), "tint": r.get("tint", 0)}))[80, 100].astype(int)
    check("grey picker: the place pressed on comes out grey", r["ok"] and r["exact"] and int(after.max() - after.min()) <= 2, (r, after))
    ops = {"expo": 0.1, "contrast": 0.15, "sat": 0.4, "blacks": 0.2}
    r2 = C.wb_pick(cast, ops, 0.5, 0.5)
    after2 = np.asarray(C.grade(cast, dict(ops, warm=r2.get("warm", 0), tint=r2.get("tint", 0))))[80, 100].astype(int)
    check("grey picker: also with the light and saturation of the edit as it stands", r2["ok"] and int(after2.max() - after2.min()) <= 3, (r2, after2))
    check("grey picker: a burnt-out or black place has no cast to read", C.wb_pick(Image.new("RGB", (50, 50), (255, 255, 255)), {}, .5, .5) == {"ok": False, "why": "bright"}
          and C.wb_pick(Image.new("RGB", (50, 50), (2, 2, 2)), {}, .5, .5) == {"ok": False, "why": "dark"})
    strong = C.wb_pick(Image.new("RGB", (50, 50), (240, 120, 40)), {}, 0.5, 0.5)
    check("grey picker: a cast past the sliders' reach says so", strong["ok"] and strong["exact"] is False and strong["warm"] == -1.0, strong)
    half = Image.new("RGB", (100, 100), (90, 90, 90))
    half.paste((176, 150, 128), (0, 0, 50, 100))
    check("grey picker: it reads where it was pressed", C.wb_pick(half, {}, 0.9, 0.5)["warm"] == 0.0 and C.wb_pick(half, {}, 0.1, 0.5)["warm"] < -0.5)


def test_light_colour_cli():
    with tempfile.TemporaryDirectory() as d:
        env = dict(os.environ, HOME=d, XDG_CACHE_HOME=d + "/c", XDG_CONFIG_HOME=d + "/k")
        p = Path(d) / "pic.png"
        src = noise_picture(200, 100)
        src.save(p)
        ops = {"expo": 0.2, "sat": 0.3, "whites": 0.4, "vib": 0.5, "tint": -0.2, "hsl": {"h": [0.5] + [0] * 7, "s": [0] * 8, "l": [0] * 8},
               "split": [220, 0.5, 40, 0.4, 0.1], "filter": "fade", "format": "png"}
        r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "edit", str(p), json.dumps(ops), "copy"], capture_output=True, text=True, env=env, timeout=120)
        j = json.loads(r.stdout or "{}")
        check("edit: the rest of Light and Colour is saved", r.returncode == 0 and j.get("ok") is True, r.stdout + r.stderr)
        if j.get("ok"):
            check("edit: the saved file is grade() of the picture", np.array_equal(np.asarray(Image.open(j["out"]).convert("RGB")), np.asarray(C.grade(src, ops))))
        old = {"expo": 0.2, "sat": 0.3, "warm": 0.2, "filter": "vivid", "format": "png"}
        r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "edit", str(p), json.dumps(old), "copy"], capture_output=True, text=True, env=env, timeout=120)
        j = json.loads(r.stdout or "{}")
        if j.get("ok"):
            diff = np.abs(np.asarray(Image.open(j["out"]).convert("RGB")).astype(int) - np.asarray(C.grade(src, old)).astype(int))
            check("edit: an edit with the first sliders alone is made as before (8-bit steps), and the two ways agree within 5 of 255", int(diff.max()) <= 5, int(diff.max()))
        r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "wb", str(p), json.dumps(ops), "0.5", "0.5"], capture_output=True, text=True, env=env, timeout=120)
        j = json.loads(r.stdout or "{}")
        check("wb: the picker answers with a warmth and a tint", r.returncode == 0 and j.get("path") == str(p) and ("warm" in j or j.get("ok") is False), r.stdout + r.stderr)
        r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "wb", str(Path(d) / "none.png"), "{", "x", "y"], capture_output=True, text=True, env=env, timeout=120)
        check("wb: a picture that is not there is an answer, not a crash", r.returncode == 0 and json.loads(r.stdout or "{}").get("ok") is False, r.stdout + r.stderr)


def test_shader_and_python_name_the_same_numbers():
    frag = (QS / "shaders" / "viewer_adjust.frag").read_text()
    check("the shader and the saved file weigh the eight colours at the same hues",
          "float[9](0.0, 30.0, 60.0, 120.0, 180.0, 240.0, 280.0, 320.0, 360.0)" in frag and C.HUES.tolist() == [0, 30, 60, 120, 180, 240, 280, 320, 360])
    hues = mathjs("return M.COLOURS.map(function (c) { return c.hue; });")
    check("and the panel's eight dots stand at those hues", hues == [0, 30, 60, 120, 180, 240, 280, 320])
    st = (QS / "ViewerEditState.qml").read_text()
    keys = [k for k in C.GRADE_KEYS if ("o.%s = " % k) not in st]
    check("every part of it that is saved is told to the helper by the name it reads", not keys, keys)
    vio = (QS / "viewer-io.py").read_text()
    check("and the helper sends an edit that uses any of them through grade()", all(('"%s"' % k) in vio for k in C.GRADE_KEYS))


def test_24mp_grade_time():
    import time
    rng = np.random.default_rng(5)
    big = Image.fromarray(rng.integers(0, 256, (4000, 6000, 3), dtype=np.uint8))
    t = time.time()
    C.grade(big, random_ops(np.random.default_rng(2)))
    took = time.time() - t
    print("     24 MP through all of Light and Colour: %.1f s" % took)
    check("grade: a 24 MP photograph is done in well under a minute", took < 45, took)


# ── C · Detail ───────────────────────────────────────────────────────────────────────────────────────────────
def _det(arr, ops):
    return np.asarray(C.detail(Image.fromarray(arr), ops)).astype(float)


def _edge(w=240, h=120, lo=77, hi=178):
    a = np.full((h, w, 3), lo, np.uint8)
    a[:, w // 2:] = hi
    return a


def test_detail_each_thing():
    rng = np.random.default_rng(4)
    base = np.asarray(noise_picture(200, 160))
    check("detail: nothing set changes nothing", C.detail(Image.fromarray(base), {}) is not None and np.array_equal(_det(base, {}), base))
    # sharpen: an edge gets steeper and gets no bright or dark line beside it
    e = _edge()
    soft = np.asarray(Image.fromarray(e).filter(__import__("PIL.ImageFilter", fromlist=["x"]).GaussianBlur(0.9)))
    out = _det(soft, {"sharp": 1})[60, :, 0]
    before = soft[60, :, 0].astype(float)
    check("sharpen: a soft edge gets steeper", np.abs(np.diff(out)).max() > 1.25 * np.abs(np.diff(before)).max(), (np.abs(np.diff(out)).max(), np.abs(np.diff(before)).max()))
    check("sharpen: no halo, nothing goes more than 6 of 255 past the two sides", out.max() <= 178 + 6 and out.min() >= 77 - 6, (out.min(), out.max()))
    flat = np.clip(128 + rng.normal(0, 1.0, (160, 200, 1)).repeat(3, 2), 0, 255).astype(np.uint8)
    check("sharpen: the faint noise of a flat place is not made louder by half", _det(flat, {"sharp": 1})[..., 0].std() < 1.5 * flat[..., 0].std(),
          (_det(flat, {"sharp": 1})[..., 0].std(), flat[..., 0].std()))
    # noise: grain goes, an edge stays
    noisy = np.clip(_edge(lo=90, hi=170).astype(float) + rng.normal(0, 7, (120, 240, 1)), 0, 255).astype(np.uint8)
    out = _det(noisy, {"noise": 0.8})
    check("noise: the grain of a flat place is more than halved", out[:, 20:100, 0].std() < 0.5 * noisy[:, 20:100, 0].std(), (out[:, 20:100, 0].std(), noisy[:, 20:100, 0].std()))
    step = lambda a: a[:, 122:126, 0].mean() - a[:, 114:118, 0].mean()
    check("noise: the edge is as tall as it was (within 5 %)", abs(step(out) - step(noisy.astype(float))) < 0.05 * 80, (step(out), step(noisy.astype(float))))
    col = np.clip(128 + rng.normal(0, 10, (160, 200, 3)), 0, 255).astype(np.uint8)
    out = _det(col, {"cnoise": 1})
    chroma = lambda a: (a[..., 0] - a[..., 2]).std()
    luma = lambda a: a[..., 0] * .299 + a[..., 1] * .587 + a[..., 2] * .114
    check("colour noise: the colour speckle is more than halved and the brightness is left alone",
          chroma(out) < 0.5 * chroma(col.astype(float)) and np.abs(luma(out) - luma(col.astype(float))).mean() < 1.0, (chroma(out), chroma(col.astype(float))))
    # haze
    scene = np.kron(rng.integers(10, 200, (8, 10, 3)), np.ones((20, 20, 1))).astype(float)
    hazy = (scene * 0.55 + 235 * 0.45).astype(np.uint8)
    off, on = _det(hazy, {"dehaze": 0.9}), _det(hazy, {"dehaze": -0.8})
    check("haze off: the contrast the haze took comes back; turned the other way it goes", off.std() > 1.25 * hazy.std() and on.std() < 0.8 * hazy.std(), (off.std(), hazy.std(), on.std()))
    # clarity: the middle sizes get contrast, a hard edge gets no glow
    blobs = np.asarray(Image.fromarray(rng.integers(90, 170, (16, 20), dtype=np.uint8)).resize((1000, 800), Image.BICUBIC).convert("RGB"))
    check("clarity: the middle sizes gain contrast, and lose it turned down", _det(blobs, {"clarity": 1}).std() > 1.1 * blobs.std() > 1.1 * _det(blobs, {"clarity": -1}).std())
    big = _edge(1200, 300, 64, 191)
    out = _det(big, {"clarity": 1})[150, :, 0]
    check("clarity: no glow beside a hard edge (within 8 of 255 of the two sides)", out.max() <= 191 + 8 and out.min() >= 64 - 8, (out.min(), out.max()))
    # texture down smooths its band and keeps the finest structure
    fine = np.indices((300, 400)).sum(axis=0) % 2 * 24 + 110
    mid = np.asarray(Image.fromarray(rng.integers(0, 40, (30, 40), dtype=np.uint8)).resize((400, 300), Image.BICUBIC)).astype(float)
    pic = np.clip(fine + mid, 0, 255).astype(np.uint8)[..., None].repeat(3, 2)
    out = _det(pic, {"texture": -1})[..., 0]
    checker = lambda a: np.abs(a[:, 1:] - a[:, :-1]).mean()
    check("texture down: the finest structure (one pixel) keeps 90 % of itself", checker(out) > 0.9 * checker(pic[..., 0].astype(float)), (checker(out), checker(pic[..., 0].astype(float))))
    # grain
    grey = np.full((300, 400, 3), 128, np.uint8)
    g1, g2 = _det(grey, {"grain": 0.6}), _det(grey, {"grain": 0.6})
    check("grain: the same field every time, as bright as before on the whole, and it is grain", np.array_equal(g1, g2) and abs(g1.mean() - 128) < 1 and g1.std() > 3
          and np.array_equal(g1[..., 0], g1[..., 1]), (g1.mean(), g1.std()))
    check("grain: coarser when Size is up", np.abs(np.diff(_det(grey, {"grain": .6, "gsize": 1})[..., 0], axis=1)).mean() < np.abs(np.diff(_det(grey, {"grain": .6, "gsize": 0})[..., 0], axis=1)).mean())
    rgba = Image.new("RGBA", (64, 64), (200, 50, 50, 77))
    check("detail: the see-through part of a picture is kept", np.asarray(C.detail(rgba, {"sharp": 1, "grain": .5}))[..., 3].tolist() == [[77] * 64] * 64)
    bad = {"sharp": "x", "clarity": float("nan"), "texture": 9, "dehaze": None, "noise": float("inf"), "grain": -4, "gsize": "big"}
    try:
        check("detail: numbers that are no numbers do no harm", _det(base, bad).shape == base.shape)
    except Exception as e:  # noqa: BLE001
        check("detail: numbers that are no numbers do no harm", False, repr(e))


def _photo(w=1800, h=1200, seed=9):
    """A made picture with every size of structure: smooth light, shapes, fine grain."""
    rng = np.random.default_rng(seed)
    low = np.asarray(Image.fromarray(rng.integers(40, 215, (6, 9, 3), dtype=np.uint8)).resize((w, h), Image.BICUBIC)).astype(float)
    mid = np.asarray(Image.fromarray(rng.integers(0, 60, (60, 90, 3), dtype=np.uint8)).resize((w, h), Image.BICUBIC)).astype(float) - 30
    return np.clip(low + mid + rng.normal(0, 4, (h, w, 3)), 0, 255).astype(np.uint8)


ALL_DETAIL = {"sharp": 0.6, "clarity": 0.5, "texture": 0.4, "dehaze": 0.4, "noise": 0.5, "cnoise": 0.3, "grain": 0.3}


def test_detail_preview_loupe_and_file_agree():
    import cv2
    rgb = _photo()
    h, w = rgb.shape[:2]
    g, ctx = C.detail_plan(ALL_DETAIL), C.detail_context(rgb)
    whole = C.detail_apply(rgb, g, ctx, (w, h))
    x0, y0, pad = 700, 500, C.detail_reach((w, h))
    piece = C.detail_apply(np.ascontiguousarray(rgb[y0 - pad:y0 + 200 + pad, x0 - pad:x0 + 300 + pad]), g, ctx, (w, h), (x0 - pad, y0 - pad, x0 + 300 + pad, y0 + 200 + pad))[pad:-pad, pad:-pad]
    d = np.abs(piece.astype(int) - whole[y0:y0 + 200, x0:x0 + 300].astype(int))
    check("detail: the 100 % loupe is the saved file's pixels (within 1 of 255)", int(d.max()) <= 1, int(d.max()))
    small = cv2.resize(rgb, (w // 2, h // 2), interpolation=cv2.INTER_AREA)
    a = C.detail_apply(small, g, C.detail_context(small), (w, h)).astype(int)
    b = cv2.resize(whole, (w // 2, h // 2), interpolation=cv2.INTER_AREA).astype(int)
    print("     preview copy against the saved file made small: mean %.2f, 99th %d of 255" % (np.abs(a - b).mean(), np.percentile(np.abs(a - b), 99)))
    check("detail: the preview's smaller copy is the saved file made small (mean within 2.5 of 255)", np.abs(a - b).mean() < 2.5, np.abs(a - b).mean())


def test_detail_cli_and_helper():
    with tempfile.TemporaryDirectory() as d:
        env = dict(os.environ, HOME=d, XDG_CACHE_HOME=d + "/c", XDG_CONFIG_HOME=d + "/k")
        p = Path(d) / "pic.png"
        src = Image.fromarray(_photo(900, 600))
        src.save(p)
        ops = dict(ALL_DETAIL, format="png")
        r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "edit", str(p), json.dumps(ops), "copy"], capture_output=True, text=True, env=env, timeout=120)
        j = json.loads(r.stdout or "{}")
        check("edit: Detail is saved, and the file is detail() of the picture", r.returncode == 0 and j.get("ok") is True
              and np.array_equal(np.asarray(Image.open(j["out"]).convert("RGB")), np.asarray(C.detail(src, ops))), r.stdout + r.stderr)
        both = dict(ops, expo=0.2, vib=0.4, rot=90)
        r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "edit", str(p), json.dumps(both), "copy"], capture_output=True, text=True, env=env, timeout=120)
        j = json.loads(r.stdout or "{}")
        want = C.grade(C.detail(src, ops).transpose(Image.Transpose.ROTATE_270), both)
        check("edit: Detail comes first, then the turn, then light and colour", j.get("ok") is True and np.array_equal(np.asarray(Image.open(j["out"]).convert("RGB")), np.asarray(want)), r.stdout + r.stderr)
        scratch = Path(d) / "scratch"
        asks = [{"id": 1, "path": str(p), "ops": ALL_DETAIL, "side": 450, "at": [0.5, 0.5], "loupe": [120, 80], "dir": str(scratch)},
                {"id": 2, "path": str(p), "ops": {}, "side": 450, "at": [0.0, 1.0], "loupe": [120, 80], "dir": str(scratch)},
                {"id": 3, "path": str(Path(d) / "none.png"), "ops": ALL_DETAIL, "side": 450, "dir": str(scratch)}]
        pr = subprocess.Popen([sys.executable, str(QS / "viewer-io.py"), "detail-serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env)
        got = []
        for a in asks:
            pr.stdin.write(json.dumps(a) + "\n")
            pr.stdin.flush()
            got.append(json.loads(pr.stdout.readline()))
        full = np.asarray(C.detail(src, ALL_DETAIL))
        lp = np.asarray(Image.open(got[0]["loupe"]).convert("RGB")).astype(int)
        check("helper: its loupe is the saved file's pixels round the place asked for", got[0]["ok"] and lp.shape == (80, 120, 3)
              and int(np.abs(lp - full[260:340, 390:510].astype(int)).max()) <= 1, got[0])
        main = Image.open(got[0]["main"])
        check("helper: its copy of the whole picture is no longer than asked", main.size == (450, 300), main.size)
        check("helper: with nothing set there is no copy to show, and the loupe is the picture itself, held inside the picture at a corner",
              got[1]["ok"] and got[1]["main"] == "" and got[1]["loupe"] == got[1]["plain"]
              and np.array_equal(np.asarray(Image.open(got[1]["plain"]).convert("RGB")), np.asarray(src)[520:600, 0:120]), got[1])
        check("helper: a picture that is not there is an answer, not the end of the helper", got[2]["ok"] is False and got[2]["id"] == 3, got[2])
        pr.stdin.write(json.dumps({"quit": True}) + "\n")
        pr.stdin.close()
        rc = pr.wait(timeout=30)
        left = [f for f in scratch.iterdir()] if scratch.exists() else []
        check("helper: asked to go, it goes and takes its scratch pictures with it", rc == 0 and not left and p.is_file(), (rc, left))


def test_24mp_detail_time():
    import time
    big = _photo(6000, 4000, 1)
    t = time.time()
    C.detail(Image.fromarray(big), ALL_DETAIL)
    took = time.time() - t
    print("     24 MP through all of Detail: %.1f s" % took)
    check("detail: a 24 MP photograph is done in well under a minute", took < 45, took)


# ── D · Crop, complete ───────────────────────────────────────────────────────────────────────────────────────
def test_perspective():
    js = mathjs("""var out = [];
        [[0,0],[0.6,0],[-0.6,0],[0,0.8],[0,-0.8],[1,-1],[-0.4,0.3]].forEach(function (c) {
            out.push({ c: M.persCorners(c[0], c[1]), m: M.squareToQuad(M.persCorners(c[0], c[1])), f: M.persFrame(c[0], c[1], 800, 500),
                       same: M.persItem3(c[0], c[1], 800, 500, 800, 500, 0), turned: M.persItem3(c[0], c[1], 500, 800, 800, 500, 90) }); });
        return out;""")
    worst = 0.0
    for (v, h), r in zip([[0, 0], [0.6, 0], [-0.6, 0], [0, 0.8], [0, -0.8], [1, -1], [-0.4, 0.3]], js):
        pc = C.pers_corners(v, h)
        m = C.square_to_quad(pc)
        worst = max(worst, float(np.abs(np.array(r["c"]) - np.array(pc)).max()), float(np.abs(np.array(r["m"]).reshape(3, 3) - m).max()))
        same = np.array(r["same"]).reshape(3, 3)
        worst = max(worst, float(np.abs(same / same[2, 2] - np.array(r["f"]).reshape(3, 3)).max()))
        inv = np.linalg.inv(m)
        for cx, cy in ((0, 0), (1, 0), (1, 1), (0, 1)):                        # where each corner of the frame is read from
            q = inv @ np.array([cx, cy, 1.0])
            worst = max(worst, max(0.0, -q[0] / q[2], q[0] / q[2] - 1, -q[1] / q[2], q[1] / q[2] - 1))
        # a turned picture: the item's own matrix, followed by its place in the frame, is the frame's perspective
        place = np.array([[0, -1, 250 + 250], [1, 0, 400 - 400], [0, 0, 1.0]])
        full = place @ np.array(r["turned"]).reshape(3, 3)
        want = (np.diag([500, 800, 1.0]) @ m @ np.diag([1 / 500, 1 / 800, 1.0])) @ place
        worst = max(worst, float(np.abs(full / full[2, 2] - want / want[2, 2]).max()))
    check("perspective: the editor and the saved file use one matrix, the frame stays full, and a turned picture carries it rightly", worst < 1e-6, worst)
    check("perspective: nothing set is no change", mathjs("return M.squareToQuad(M.persCorners(0, 0));") == [1, 0, 0, 0, 1, 0, 0, 0, 1]
          and C.perspective(Image.new("RGB", (40, 30)), {}).size == (40, 30))
    dot = Image.new("RGB", (800, 500), (0, 0, 0))
    dot.paste((255, 255, 255), (198, 98, 203, 103))
    out = np.asarray(C.perspective(dot, {"persV": 0.6, "persH": -0.4}))[..., 0].astype(float)
    ys, xs = np.nonzero(out > 60)
    m = np.diag([800, 500, 1.0]) @ C.square_to_quad(C.pers_corners(0.6, -0.4)) @ np.diag([1 / 800, 1 / 500, 1.0])
    q = m @ np.array([200.5, 100.5, 1.0])
    check("perspective: a point of the picture goes where the matrix says (within a pixel)",
          len(xs) > 0 and abs(xs.mean() + 0.5 - q[0] / q[2]) < 1.0 and abs(ys.mean() + 0.5 - q[1] / q[2]) < 1.0, (xs.mean() if len(xs) else None, q[0] / q[2]))
    tall = Image.new("RGB", (400, 600), (0, 0, 0))
    for x in (100, 300):                                                        # two lines that lean together toward the top, as a tall building's do
        for y in range(600):
            xx = int(round(x + (200 - x) * 0.25 * (1 - y / 599.0)))
            tall.putpixel((xx, y), (255, 255, 255))
    out = np.asarray(C.perspective(tall, {"persV": 0.6}))[..., 0]
    gap = lambda row: np.nonzero(row > 90)[0].max() - np.nonzero(row > 90)[0].min()
    check("perspective: Upright brings leaning lines apart again at the top", gap(out[30]) > gap(np.asarray(tall)[30, :, 0]) + 15 and abs(gap(out[570]) - gap(np.asarray(tall)[570, :, 0])) <= 4,
          (gap(out[30]), gap(np.asarray(tall)[30, :, 0])))


def test_page_corners():
    quad = [0.22, 0.18, 0.74, 0.10, 0.86, 0.80, 0.14, 0.92]
    fa = 900 / 600.0
    js = mathjs("var q = %s, to = M.quadRect(q, %r); return { to: to, m: M.quadMatrix(q, to), f: M.editFrame3(0.5, 0.5, q, to, 900, 600) };" % (json.dumps(quad), fa))
    to = js["to"]
    m = C.quad_matrix(quad, to)
    check("page corners: the editor and the saved file use one matrix", m is not None and float(np.abs(np.array(js["m"]).reshape(3, 3) / js["m"][8] - m / m[2, 2]).max()) < 1e-9)
    worst = 0.0
    for (x, y), (u, v) in zip([(quad[0], quad[1]), (quad[2], quad[3]), (quad[4], quad[5]), (quad[6], quad[7])],
                              [(to[0], to[1]), (to[0] + to[2], to[1]), (to[0] + to[2], to[1] + to[3]), (to[0], to[1] + to[3])]):
        q = m @ np.array([x, y, 1.0])
        worst = max(worst, abs(q[0] / q[2] - u), abs(q[1] / q[2] - v))
    check("page corners: each corner of the page lands on a corner of the rectangle, which lies inside the frame and is centred",
          worst < 1e-9 and to[0] >= 0 and to[1] >= 0 and abs(to[0] * 2 + to[2] - 1) < 1e-9 and abs(to[1] * 2 + to[3] - 1) < 1e-9 and (abs(to[2] - 1) < 1e-9 or abs(to[3] - 1) < 1e-9), (worst, to))
    from PIL import ImageDraw
    pic = Image.new("RGB", (900, 600), (20, 20, 20))
    ImageDraw.Draw(pic).polygon([(quad[i] * 900, quad[i + 1] * 600) for i in (0, 2, 4, 6)], fill=(240, 240, 240))
    flat = C.perspective(pic, {"quad": quad, "quadTo": to, "persV": 0.9})
    box = (round(to[0] * 900) + 3, round(to[1] * 600) + 3, round((to[0] + to[2]) * 900) - 3, round((to[1] + to[3]) * 600) - 3)
    inside = np.asarray(flat.crop(box)).astype(float)
    check("page corners: the photographed page fills its rectangle, flat (and the sliders stand back while it is set)", inside.mean() > 236 and inside.min() > 150, (inside.mean(), inside.min()))
    check("page corners: corners that are not there, or not sound, change nothing", C.quad_matrix(None, None) is None and C.quad_matrix([0, 0, 1, 0, 1, 1], to) is None
          and C.quad_matrix([0, 0, 0, 0, 0, 0, 0, 0], to) is None and C.quad_matrix(["a"] * 8, to) is None and C.perspective(pic, {"quad": [1, 2]}) is pic)
    st = (QS / "ViewerEditState.qml").read_text()
    check("page corners: they are part of undo, of reset and of what a save is told", "quad: JSON.stringify(ed.quad)" in st and "o.quad = ed.quad; o.quadTo = ed.quadTo" in st and "ed.quad = []; ed.quadTo = [];" in st)


def test_finish_and_size():
    pic = Image.fromarray(_photo(600, 400))
    a0 = np.asarray(pic)
    check("finish: nothing set is the picture itself", C.finish(pic, {}) is pic)
    mat = C.finish(pic, {"border": 0.5, "fill": "#000000"})
    b = round(0.5 * C.MAT_MAX * 400)
    check("border: the same mat on every side, the picture untouched inside it", mat.size == (600 + 2 * b, 400 + 2 * b)
          and np.array_equal(np.asarray(mat)[b:b + 400, b:b + 600], a0) and tuple(np.asarray(mat)[2, 2]) == (0, 0, 0), mat.size)
    sq = C.finish(pic, {"canvas": "1:1", "fill": "#ffffff"})
    check("canvas: the shape asked for, the picture whole and in the middle", sq.size == (600, 600) and np.array_equal(np.asarray(sq)[100:500], a0)
          and tuple(np.asarray(sq)[10, 300]) == (255, 255, 255), sq.size)
    tall = C.finish(pic, {"canvas": "9:16", "fill": "blur", "border": 0.3})
    check("canvas: 9:16 round a wide picture, filled with the picture itself, blurred", abs(tall.width / tall.height - 9 / 16) < 0.002
          and np.asarray(tall)[20:80].std() > 1 and np.abs(np.diff(np.asarray(tall)[40, :, 0].astype(int))).mean() < 3, tall.size)
    rc = C.finish(pic, {"corners": 0.5})
    al = np.asarray(rc)[..., 3]
    check("round corners alone: the corners are see-through, the middle is whole", rc.mode == "RGBA" and al[0, 0] == 0 and al[200, 300] == 255 and al[0, 300] == 255
          and 0 < al[30, 30] <= 255 and np.array_equal(np.asarray(rc)[150:250, 200:400, :3], a0[150:250, 200:400]))
    both = C.finish(pic, {"corners": 0.5, "border": 0.5, "fill": "#ff0000"})
    check("round corners on a mat: the mat shows in the corners", both.mode == "RGB" and tuple(np.asarray(both)[b + 1, b + 1]) == (255, 0, 0))
    f = sys.modules.get("vio") or importlib.util.module_from_spec(importlib.util.spec_from_file_location("vio", QS / "viewer-io.py"))
    if "vio" not in sys.modules:
        sys.modules["vio"] = f
        f.__spec__.loader.exec_module(f)
    rf = f._resize_factor
    check("saved size: a long edge only makes smaller, a percentage goes both ways, the long edge goes first",
          rf((4000, 3000), {"resize": 2000}) == 0.5 and rf((1000, 800), {"resize": 2000}) == 1.0 and rf((1000, 800), {"pct": 50}) == 0.5
          and rf((1000, 800), {"pct": 200}) == 2.0 and rf((4000, 3000), {"resize": 2000, "pct": 150}) == 0.5 and rf((10, 10), {"pct": "x"}) == 1.0
          and rf((10, 10), {"pct": 1000}) == 1.0)


def test_bar_says_the_saved_size():
    cases = [(600, 400, 0, "none", 0, 100), (600, 400, 0.5, "none", 0, 100), (600, 400, 0.3, "9:16", 0, 100), (600, 400, 0, "1:1", 0, 50),
             (4000, 3000, 1, "16:9", 2000, 150), (800, 1200, 0.2, "4:5", 0, 200), (300, 200, 0, "none", 1000, 100)]
    got = mathjs("return %s.map(function (c) { var s = M.finalSize(c[0], c[1], c[2], c[3], c[4], c[5]); return [s.w, s.h]; });" % json.dumps(cases))
    bad = []
    for (w, h, border, canvas, resize, pct), g in zip(cases, got):
        ops = {"border": border, "canvas": canvas, "resize": resize, "pct": pct, "fill": "#ffffff"}
        fin = C.finish(Image.new("RGB", (w, h)), ops)
        k = sys.modules["vio"]._resize_factor(fin.size, ops) if "vio" in sys.modules else None
        if k is None:
            test_finish_and_size()
            k = sys.modules["vio"]._resize_factor(fin.size, ops)
        want = [max(1, round(fin.width * k)), max(1, round(fin.height * k))]
        if abs(want[0] - g[0]) > 1 or abs(want[1] - g[1]) > 1:
            bad.append((w, h, ops, want, g))
    check("the bar's size is the saved picture's size (crop, mat, canvas, saved size), within a pixel", not bad, bad)


def test_crop_complete_cli_and_result():
    with tempfile.TemporaryDirectory() as d:
        env = dict(os.environ, HOME=d, XDG_CACHE_HOME=d + "/c", XDG_CONFIG_HOME=d + "/k")
        p = Path(d) / "pic.png"
        src = Image.fromarray(_photo(1200, 800))
        src.save(p)
        ops = {"persV": 0.5, "crop": [0.1, 0.1, 0.8, 0.8], "expo": 0.1, "vib": 0.2, "border": 0.5, "canvas": "1:1", "fill": "blur", "corners": 0.2, "pct": 50, "format": "png"}
        r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "edit", str(p), json.dumps(ops), "copy"], capture_output=True, text=True, env=env, timeout=120)
        j = json.loads(r.stdout or "{}")
        ok = r.returncode == 0 and j.get("ok") is True
        saved = Image.open(j["out"]) if ok else None
        step = C.grade(C.perspective(src, ops).crop((120, 80, 1080, 720)), ops)
        want = C.finish(step, ops)
        want = want.resize((round(want.width * 0.5), round(want.height * 0.5)), Image.LANCZOS)
        check("edit: perspective, then the crop, then light and colour, then the finish, then the size", ok and saved.size == want.size
              and np.array_equal(np.asarray(saved.convert("RGB")), np.asarray(want.convert("RGB"))), (r.stdout + r.stderr)[-300:])
        pr = subprocess.Popen([sys.executable, str(QS / "viewer-io.py"), "detail-serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env)
        pr.stdin.write(json.dumps({"id": 1, "path": str(p), "ops": {}, "result": ops, "rside": 200, "dir": str(Path(d) / "s")}) + "\n")
        pr.stdin.flush()
        a = json.loads(pr.stdout.readline())
        small = Image.open(a["result"]) if a.get("result") else None
        check("helper: the small picture of the result has the saved picture's shape, and says the saved picture's size", a.get("ok") and small is not None
              and max(small.size) == 200 and abs(small.width / small.height - saved.width / saved.height) < 0.02 and abs(a["rw"] - saved.width) <= 2 and abs(a["rh"] - saved.height) <= 2,
              (a, saved.size if saved else None))
        if small is not None:
            diff = np.abs(np.asarray(small.convert("RGB")).astype(int) - np.asarray(saved.convert("RGB").resize(small.size, Image.BILINEAR)).astype(int)).mean()
            print("     the small result picture against the saved file made small: mean %.2f of 255" % diff)
            check("helper: ... and looks like it (mean within 4 of 255)", diff < 4, diff)
        pr.stdin.write(json.dumps({"quit": True}) + "\n")
        pr.stdin.close()
        pr.wait(timeout=30)


# ── E · Retouch ──────────────────────────────────────────────────────────────────────────────────────────────
def _ground(w=900, h=600, seed=4):
    """A made ground with texture of every size (grass, bark, cloth): what a spot is removed from."""
    import cv2
    rng = np.random.default_rng(seed)
    out = np.zeros((h, w, 3), np.float32)
    for sigma, gain in ((40, 40.0), (9, 26.0), (2.2, 22.0), (0.0, 9.0)):
        n = rng.standard_normal((h, w, 3)).astype(np.float32)
        if sigma:
            n = cv2.GaussianBlur(n, (0, 0), sigma)
            n /= max(1e-6, float(n.std()))
        out += n * gain * np.array([1.0, 0.9, 0.7], np.float32)
    return np.clip(out + np.array([118, 132, 96], np.float32), 0, 255).astype(np.uint8)


def test_retouch_spot_removal():
    import cv2
    clean = _ground()
    h, w = clean.shape[:2]
    dirty = clean.copy()
    cv2.circle(dirty, (450, 300), 13, (15, 15, 18), -1, cv2.LINE_AA)                       # a spot
    cv2.line(dirty, (150, 140), (760, 190), (20, 18, 16), 4, cv2.LINE_AA)                  # a wire
    cv2.putText(dirty, "23 12 2026", (560, 560), cv2.FONT_HERSHEY_SIMPLEX, 1.0, (250, 170, 40), 3, cv2.LINE_AA)   # a date stamp
    steps = [{"t": "heal", "pts": [450, 300], "r": 20},
             {"t": "heal", "pts": [150, 140, 455, 165, 760, 190], "r": 9},
             {"t": "heal", "pts": [565, 548, 745, 548], "r": 22}]
    out = C.retouch(dirty.copy(), steps)
    spot = (slice(287, 313), slice(437, 463))
    check("spot removal: the spot is gone (as light as the ground round it again)",
          abs(float(out[spot].mean()) - float(clean[spot].mean())) < 14 and float(dirty[spot].mean()) < float(clean[spot].mean()) - 40,
          (float(dirty[spot].mean()), float(out[spot].mean()), float(clean[spot].mean())))
    # patch based, not a smear: the fine texture inside the healed place is as strong as the ground's own
    def fine(a):
        g = a.astype(np.float32).mean(axis=2)
        return float(np.abs(g - cv2.GaussianBlur(g, (0, 0), 1.5)).mean())
    check("spot removal: filled with the picture's own texture, not a smear", fine(out[spot]) > 0.8 * fine(clean[spot]), (fine(out[spot]), fine(clean[spot])))
    wire = np.zeros((h, w), np.uint8)
    cv2.line(wire, (150, 140), (760, 190), 255, 6)
    stamp = np.zeros((h, w), np.uint8)
    cv2.putText(stamp, "23 12 2026", (560, 560), cv2.FONT_HERSHEY_SIMPLEX, 1.0, 255, 3)
    for name, m in (("wire", wire > 0), ("date stamp", stamp > 0)):
        before = float(np.abs(dirty[m].astype(int) - clean[m].astype(int)).mean())
        after = float(np.abs(out[m].astype(int) - clean[m].astype(int)).mean())
        typical = float(np.abs(np.roll(clean, 37, axis=1)[m].astype(int) - clean[m].astype(int)).mean())    # ground against other ground
        check("spot removal: the %s is gone, and what is there now differs from the true ground no more than ground does from ground" % name,
              after < 1.15 * typical and before > 2 * after, (before, after, typical))
    # the seam: across the edge of the healed spot the picture steps no more than it does anywhere else
    yy, xx = np.indices((h, w))
    ring = np.abs(np.hypot(xx - 450, yy - 300) - 21) < 1.5
    g = out.astype(np.float32).mean(axis=2)
    gc = clean.astype(np.float32).mean(axis=2)
    step = lambda a: float(np.hypot(*np.gradient(cv2.GaussianBlur(a, (0, 0), 1.0)))[ring].mean())
    check("spot removal: no seam at 100 % (the step across the edge is the ground's own)", step(g) < 1.25 * step(gc), (step(g), step(gc)))
    far = np.ones((h, w), bool)
    for st in steps:
        box, _m = C._stroke(st["pts"], st["r"], w, h, int(max(6, round(1.1 * st["r"]))) + 2, soft=False)
        far[box[1]:box[3], box[0]:box[2]] = False
    check("spot removal: nothing away from the strokes is touched", np.array_equal(out[far], dirty[far]))
    check("retouch: steps that are not sound are passed over, and none at all is the picture itself",
          np.array_equal(C.retouch(clean.copy(), [{"t": "heal"}, {"t": "x", "pts": [1, 2], "r": 3}, {"t": "clone", "pts": [5, 5], "r": 4}, None, {"t": "skin", "pts": ["a", 2], "r": 3},
                                                  {"t": "heal", "pts": [float("nan"), 3], "r": 4}, {"t": "heal", "pts": [-500, -500], "r": 4}]), clean)
          and C.retouch_image(Image.fromarray(clean), []).tobytes() == Image.fromarray(clean).tobytes())


def test_retouch_clone_and_red_eye():
    pic = _ground(600, 400, 6)
    out = C.retouch(pic.copy(), [{"t": "clone", "pts": [150, 200, 220, 200], "r": 24, "s": 1.0, "src": [400, 120]}])
    check("clone: under the middle of the brush lie the pixels from the place pointed at",
          int(np.abs(out[196:205, 165:206].astype(int) - pic[116:125, 415:456].astype(int)).max()) <= 3)
    half = C.retouch(pic.copy(), [{"t": "clone", "pts": [150, 200, 220, 200], "r": 24, "s": 0.5, "src": [400, 120]}])
    mid = (pic[196:205, 165:206].astype(float) + pic[116:125, 415:456]) / 2
    check("clone: at half strength it is half the copy", float(np.abs(half[196:205, 165:206] - mid).max()) <= 2.5)
    check("clone: the brush has a soft edge and ends where it ends", np.array_equal(out[:160], pic[:160]) and np.array_equal(out[240:], pic[240:])
          and 0 < float(np.abs(out[200, 232:240].astype(int) - pic[200, 232:240]).mean()) < float(np.abs(pic[120, 482:490].astype(int) - pic[200, 232:240]).mean()))
    edge = C.retouch(pic.copy(), [{"t": "clone", "pts": [150, 200], "r": 24, "s": 1.0, "src": [-900, 120]}, {"t": "clone", "pts": [10, 10], "r": 30, "s": 1.0, "src": [590, 395]}])
    check("clone: a source off the picture copies nothing from nowhere", np.array_equal(edge[150:250, 100:200], pic[150:250, 100:200]))
    # an eye: skin, white, a brown iris, a red pupil with a glint
    import cv2
    eye = np.full((200, 300, 3), (222, 172, 142), np.uint8)
    cv2.ellipse(eye, (150, 100), (70, 38), 0, 0, 360, (236, 232, 226), -1, cv2.LINE_AA)
    cv2.circle(eye, (150, 100), 34, (122, 82, 52), -1, cv2.LINE_AA)
    cv2.circle(eye, (150, 100), 15, (228, 34, 28), -1, cv2.LINE_AA)
    cv2.circle(eye, (156, 94), 4, (255, 255, 255), -1, cv2.LINE_AA)
    fixed = C.retouch(eye.copy(), [{"t": "redeye", "pts": [152, 101], "r": 45}])
    pupil = fixed[100:108, 142:150].astype(int)
    check("red eye: the pupil is dark and no longer red", int(pupil.max()) < 70 and float((pupil[..., 0] - pupil[..., 1:].max(axis=2)).mean()) < 12, pupil.mean(axis=(0, 1)))
    check("red eye: the glint stays", int(np.abs(fixed[93:96, 155:158].astype(int) - eye[93:96, 155:158]).max()) <= 3)
    keep = np.ones((200, 300), bool)
    keep[77:124, 127:174] = False                                           # the pupil and its soft rim
    check("red eye: only the pupil changes (skin, the white and the iris are as they were)", int(np.abs(fixed.astype(int) - eye)[keep].max()) <= 2,
          int(np.abs(fixed.astype(int) - eye)[keep].max()))


def test_retouch_face_brushes():
    import cv2
    rng = np.random.default_rng(12)
    h, w = 800, 1200
    blot = cv2.GaussianBlur(rng.standard_normal((h, w)).astype(np.float32), (0, 0), 5.0)
    blot /= float(blot.std())
    pores = rng.standard_normal((h, w)).astype(np.float32)
    skin = np.clip(np.array([214, 168, 140], np.float32) + blot[..., None] * 9 + pores[..., None] * 5, 0, 255).astype(np.uint8)
    pts = [200, 400, 1000, 400]
    band = lambda a: cv2.GaussianBlur(a.astype(np.float32).mean(axis=2), (0, 0), 2.0) - cv2.GaussianBlur(a.astype(np.float32).mean(axis=2), (0, 0), 12.0)
    finest = lambda a: a.astype(np.float32).mean(axis=2) - cv2.GaussianBlur(a.astype(np.float32).mean(axis=2), (0, 0), 0.8)
    mid = (slice(330, 470), slice(260, 940))
    res = {}
    for s_ in (0.5, 1.0):
        out = C.retouch(skin.copy(), [{"t": "skin", "pts": pts, "r": 110, "s": s_}])
        res[s_] = (float(band(out)[mid].std() / band(skin)[mid].std()), float(finest(out)[mid].std() / finest(skin)[mid].std()),
                   float(np.abs(out[mid].astype(float).mean(axis=(0, 1)) - skin[mid].astype(float).mean(axis=(0, 1))).max()))
    check("skin: blotches soften, more with more strength, and the colour of the skin stays", res[1.0][0] < res[0.5][0] < 0.85 and res[1.0][0] < 0.6 and res[0.5][2] < 1.0, res)
    check("skin: pores stay (nothing plastic): the finest structure keeps its strength even at full", res[1.0][1] > 0.85 and res[0.5][1] > 0.92, res)
    out = C.retouch(skin.copy(), [{"t": "skin", "pts": pts, "r": 110, "s": 0.5}])
    check("skin: only under the brush", np.array_equal(out[:150], skin[:150]) and np.array_equal(out[650:], skin[650:]))
    # eyes: brighter and crisper; teeth: less yellow and lighter; lips and gums left alone
    face = np.zeros((200, 400, 3), np.uint8)
    face[:, :100] = (232, 214, 158)             # teeth, yellowed
    face[:, 100:200] = (178, 62, 74)            # lips
    face[:, 200:300] = (204, 112, 122)          # gums
    face[:, 300:] = (96, 70, 52)                # an iris
    face = np.clip(face.astype(np.float32) + np.random.default_rng(3).standard_normal((200, 400, 1)) * 4, 0, 255).astype(np.uint8)
    t = C.retouch(face.copy(), [{"t": "teeth", "pts": [20, 100, 280, 100], "r": 60, "s": 0.6}])
    was, now = face[70:130, 30:70].astype(float).mean(axis=(0, 1)), t[70:130, 30:70].astype(float).mean(axis=(0, 1))
    check("teeth: less yellow and a little lighter", (now[0] - now[2]) < 0.75 * (was[0] - was[2]) and now.mean() > was.mean() and now.max() < 250, (was, now))
    check("teeth: lips and gums are left alone", int(np.abs(t[:, 110:290].astype(int) - face[:, 110:290]).max()) <= 2, int(np.abs(t[:, 110:290].astype(int) - face[:, 110:290]).max()))
    e = C.retouch(face.copy(), [{"t": "eyes", "pts": [350, 100], "r": 40, "s": 0.6}])
    was, now = face[85:115, 335:365].astype(float), e[85:115, 335:365].astype(float)
    check("eyes: a little brighter and crisper, not blown out", 1.08 < now.mean() / was.mean() < 1.6 and now.std() > was.std() and now.max() < 250, (was.mean(), now.mean()))
    none = C.retouch(face.copy(), [{"t": "eyes", "pts": [350, 100], "r": 40, "s": 0.0}, {"t": "teeth", "pts": [50, 100], "r": 40, "s": 0.0}, {"t": "skin", "pts": [50, 100], "r": 40, "s": 0.0}])
    check("face brushes: at no strength nothing changes", np.array_equal(none, face))


def test_retouch_cli_and_helper():
    import cv2
    with tempfile.TemporaryDirectory() as d:
        env = dict(os.environ, HOME=d, XDG_CACHE_HOME=d + "/c", XDG_CONFIG_HOME=d + "/k")
        p = Path(d) / "pic.png"
        src = Image.fromarray(_ground(900, 600, 8))
        src.save(p)
        steps = [{"t": "heal", "pts": [300, 200, 380, 230], "r": 14}, {"t": "clone", "pts": [600, 400, 640, 380], "r": 30, "s": 0.8, "src": [200, 450]},
                 {"t": "skin", "pts": [700, 150, 780, 170], "r": 50, "s": 0.5}]
        ops = {"retouch": steps, "sharp": 0.5, "expo": 0.2, "rot": 90, "format": "png"}
        r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "edit", str(p), json.dumps(ops), "copy"], capture_output=True, text=True, env=env, timeout=120)
        j = json.loads(r.stdout or "{}")
        want = C.grade(C.detail(C.retouch_image(src, steps), ops).transpose(Image.Transpose.ROTATE_270), ops)
        check("edit: Retouch is first of all (then Detail, the turn, light and colour), and the original is not written to",
              r.returncode == 0 and j.get("ok") is True and np.array_equal(np.asarray(Image.open(j["out"]).convert("RGB")), np.asarray(want))
              and np.array_equal(np.asarray(Image.open(p)), np.asarray(src)), r.stdout + r.stderr)
        scratch = Path(d) / "scratch"
        base = {"path": str(p), "ops": {}, "side": 450, "at": [0.35, 0.35], "loupe": [200, 140], "dir": str(scratch)}
        asks = [dict(base, id=1, retouch=steps[:1]), dict(base, id=2, retouch=steps), dict(base, id=3, retouch=steps[:2]), dict(base, id=4),
                dict(base, id=5, retouch=steps, ops={"sharp": 0.5}), dict(base, id=6, retouch=steps, result=dict(ops, border=0.5), rside=300)]
        pr = subprocess.Popen([sys.executable, str(QS / "viewer-io.py"), "detail-serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env)
        got, pics = [], []
        for a in asks:
            pr.stdin.write(json.dumps(a) + "\n")
            pr.stdin.flush()
            g = json.loads(pr.stdout.readline())
            got.append(g)
            pics.append({k: np.asarray(Image.open(g[k]).convert("RGB")) for k in ("main", "loupe") if g.get(k)})
        small = lambda im: cv2.resize(np.asarray(im), (450, 300), interpolation=cv2.INTER_AREA)
        full = [np.asarray(C.retouch_image(src, steps[:n])) for n in (1, 3, 2)]
        x0, y0 = round(0.35 * 900 - 100), round(0.35 * 600 - 70)
        check("helper: the editor's picture is the retouched picture (the same function as the saved file), also a stroke at a time and after one is taken back",
              all(g["ok"] for g in got) and all(np.array_equal(pics[i]["main"], small(full[i])) for i in range(3)), [g.get("ok") for g in got])
        check("helper: its 100 % loupe shows the retouched pixels themselves", all(np.array_equal(pics[i]["loupe"], full[i][y0:y0 + 140, x0:x0 + 200]) for i in range(3)))
        check("helper: with every stroke taken back the picture itself is shown again", got[3]["main"] == "" and np.array_equal(pics[3]["loupe"], np.asarray(src)[y0:y0 + 140, x0:x0 + 200]), got[3])
        both = np.asarray(C.detail(C.retouch_image(src, steps), {"sharp": 0.5}))
        check("helper: Retouch and Detail together are the saved file's pixels in the loupe", int(np.abs(pics[4]["loupe"].astype(int) - both[y0:y0 + 140, x0:x0 + 200]).max()) <= 1)
        res = Image.open(got[5]["result"]).convert("RGB")
        r2 = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "edit", str(p), json.dumps(dict(ops, border=0.5)), "copy"], capture_output=True, text=True, env=env, timeout=120)
        saved = Image.open(json.loads(r2.stdout)["out"]).convert("RGB")
        diff = float(np.abs(np.asarray(saved.resize(res.size, Image.BILINEAR)).astype(float) - np.asarray(res)).mean())
        check("helper: the small result picture has the retouch in it once, and says the saved size", diff < 2.5 and abs(got[5]["rw"] - saved.width) <= 2 and abs(got[5]["rh"] - saved.height) <= 2,
              (diff, got[5].get("rw"), got[5].get("rh"), saved.size))
        pr.stdin.write(json.dumps({"quit": True}) + "\n")
        pr.stdin.close()
        pr.wait(timeout=30)
    st = (QS / "ViewerEditState.qml").read_text()
    check("retouch: the strokes are part of undo, of reset, of 'changed' and of what a save is told",
          "retouch: JSON.stringify(ed.retouch)" in st and "if (ed.retouched) o.retouch = ed.retouch;" in st and "|| ed.retouched" in st and 'else if (s === "retouch") ed.clearRetouch();' in st)
    vw, pn = (QS / "Viewer.qml").read_text(), (QS / "ViewerEdit.qml").read_text()
    check("retouch: it is the seventh section, with its brushes on the stage and its loupe", '{ v: "retouch", icon: "brush"' in pn and "PhotoEditRetouch {" in vw
          and 'wantLoupe: win.ed.page === "detail" || win.ed.page === "retouch"' in vw)


def test_24mp_retouch_time():
    import time
    big = _photo(6000, 4000, 2)
    steps = [{"t": "heal", "pts": [3000, 2000, 3400, 2100], "r": 60}, {"t": "heal", "pts": [1000, 900], "r": 90},
             {"t": "clone", "pts": [2000, 2000, 2300, 2100], "r": 80, "s": 1, "src": [2600, 2000]}, {"t": "skin", "pts": [1000, 3000, 1800, 3200], "r": 200, "s": 0.5},
             {"t": "eyes", "pts": [4000, 1500], "r": 60, "s": 0.6}, {"t": "teeth", "pts": [4200, 1700, 4300, 1700], "r": 40, "s": 0.6}, {"t": "redeye", "pts": [4500, 1500], "r": 40}]
    t = time.time()
    C.retouch(big, steps)
    took = time.time() - t
    print("     24 MP, seven strokes of every brush: %.2f s" % took)
    check("retouch: strokes on a 24 MP photograph take a moment each, not the picture's whole size", took < 6, took)


# ── the head's look at the pictures (Dec 23): six things put right ───────────────────────────────────────────
def test_head_look_fixes():
    vw, pn, row = (QS / "Viewer.qml").read_text(), (QS / "ViewerEdit.qml").read_text(), (QS / "PhotosSliderRow.qml").read_text()
    stage = vw[vw.index("id: editStage"):vw.index("id: eframe")]
    check("the picture's place starts below the bar while editing, and is sized by that place", "anchors.topMargin: Theme.s4 + 52 - 16" in stage
          and "(editStage.height - 2 * editStage.avail)" in stage and "(stage.height - 2 * editStage.avail)" not in stage)
    check("the panel's text stays clear of its left edge", pn.count("x: panel.pad") == 3 and "width: parent.width - panel.pad" in pn)
    check("names of sliders have room at large text", "84 * Math.max(1, Theme.typeScale)" in row and "84) * Math.max(1, Theme.typeScale)" in pn)
    unit = 2.0
    line = {"type": "hide", "x1": 100, "y1": 100, "x2": 420, "y2": 136}
    check("hide: a box over a line of text has blocks as high as the box", C.hide_block(line, unit) == 36.0
          and C.hide_block(dict(line, y2=104), unit) == 10 * unit and C.hide_block(dict(line, x2=900, y2=900), unit) == 64 * unit)
    js = (QS / "PhotoEditInk.qml").read_text()
    check("hide: the editor shows the same blocks, and a solid cover where that is chosen", "Math.min(64 * ink.ed.unit, Math.min(Math.abs(g.x2 - g.x1), Math.abs(g.y2 - g.y1)))" in js and "hd.g.solid" in js)
    # figures under a hide box: what is saved holds one number a block, and under "Solid" nothing of the picture at all
    from PIL import ImageDraw
    card = Image.new("RGB", (800, 200), (245, 245, 245))
    ImageDraw.Draw(card).text((60, 80), "4111 1111 1111 1111", fill=(20, 20, 20))
    big = card.resize((1600, 400), Image.NEAREST)
    box = {"type": "hide", "x1": 100, "y1": 150, "x2": 700, "y2": 190}
    for solid in (False, True):
        out = np.asarray(C.marks(big.copy(), [dict(box, solid=True) if solid else box], 1600, 400, "")).astype(int)
        inside = out[152:188, 102:698]
        b = int(C.hide_block(box, max(1.0, 1600 / 1280.0)))
        runs = max(len(np.unique(inside[r].reshape(-1, 3), axis=0)) for r in range(0, inside.shape[0], 5))
        if solid:
            check("hide, solid: the box is one flat black cover", int(inside.max()) == 0)
        else:
            check("hide: no more different values along a row than there are blocks (one number a block)", runs <= math.ceil(600 / b) + 2 and b >= 36, (runs, b))
    st = (QS / "ViewerEditState.qml").read_text()
    check("hide: Solid is a choice of the tool and of a picked hide box", "function setHideSolid(v)" in st and 'label: qsTr("Solid")' in pn and "if (ed.hideSolid) d.solid = true" in (QS / "PhotoEditMarkup.qml").read_text())


# ── the second round (Dec 23): what a saved picture may not carry, saves that end, and what is being typed ────
def _jpeg(im, q=60):
    b = io.BytesIO()
    im.save(b, "JPEG", quality=q)
    return b.getvalue()


def _tiff_ifd(entries, base, nxt=0):
    """One TIFF directory at `base`, little endian; values longer than four bytes behind it."""
    out, data, at = struct.pack("<H", len(entries)), b"", base + 2 + 12 * len(entries) + 4
    for tag, typ, n, val in entries:
        if isinstance(val, bytes) and len(val) > 4:
            out += struct.pack("<HHII", tag, typ, n, at + len(data))
            data += val + b"\0" * (len(val) % 2)
        else:
            out += struct.pack("<HHI", tag, typ, n) + (val if isinstance(val, bytes) else struct.pack("<I", val)).ljust(4, b"\0")
    return out + struct.pack("<I", nxt) + data


def _camera_block(small):
    """Camera data as a Nikon writes it: a preview picture in the maker's own block, another as the thumbnail, and one more
    in a field no list knows; beside them what should stay."""
    i0 = _tiff_ifd([(1, 7, 4, b"0210"), (0x11, 4, 1, 0)], 8)
    at = 8 + len(i0)
    i0 = _tiff_ifd([(1, 7, 4, b"0210"), (0x11, 4, 1, at)], 8)
    pre = _tiff_ifd([(0x103, 3, 1, 6), (0x201, 4, 1, 0), (0x202, 4, 1, len(small))], at)
    pre = _tiff_ifd([(0x103, 3, 1, 6), (0x201, 4, 1, at + len(pre)), (0x202, 4, 1, len(small))], at)
    maker = b"Nikon\0\x02\x10\0\0II*\0" + struct.pack("<I", 8) + i0 + pre + small
    rat = lambda *v: b"".join(struct.pack("<II", int(round(x * 1000)), 1000) for x in v)      # noqa: E731

    def build(o_shot, o_gps, o_1, o_small):
        main = _tiff_ifd([(0x10F, 2, 6, b"NIKON\0"), (0x110, 2, 5, b"D850\0"), (0x112, 3, 1, 1), (0x132, 2, 20, b"2025:01:02 03:04:05\0"),
                          (0x8769, 4, 1, o_shot), (0x8825, 4, 1, o_gps), (0xC4A5, 7, len(small), small)], 8, o_1)
        shot = _tiff_ifd([(0x829A, 5, 1, rat(0.004)), (0x829D, 5, 1, rat(2.8)), (0x8827, 3, 1, 400), (0x9003, 2, 20, b"2025:01:02 03:04:05\0"),
                          (0x920A, 5, 1, rat(50)), (0x927C, 7, len(maker), maker), (0x9286, 7, len(small) + 8, b"ASCII\0\0\0" + small),
                          (0xA434, 2, 12, b"NIKKOR 50mm\0")], o_shot)
        gps = _tiff_ifd([(0, 1, 4, b"\2\3\0\0"), (1, 2, 2, b"N\0"), (2, 5, 3, rat(47, 36, 12)), (3, 2, 2, b"W\0"), (4, 5, 3, rat(122, 19, 58)),
                         (0x1B, 7, len(small), small)], o_gps)
        one = _tiff_ifd([(0x103, 3, 1, 6), (0x201, 4, 1, o_small), (0x202, 4, 1, len(small))], o_1)
        return main, shot, gps, one
    parts = build(0, 0, 0, 0)
    at = [8]
    for x in parts:
        at.append(at[-1] + len(x))
    return b"II*\0" + struct.pack("<I", 8) + b"".join(build(*at[1:])) + small


def _profile(small):
    """An sRGB profile with a maker's own part in it that holds a picture."""
    from PIL import ImageCms
    icc = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()
    n = struct.unpack(">I", icc[128:132])[0]
    rows = [struct.unpack(">4sII", icc[132 + 12 * i:144 + 12 * i]) for i in range(n)]
    table = b"".join(struct.pack(">4sII", a, b + 12, c) for a, b, c in rows) + struct.pack(">4sII", b"prvw", len(icc) + 12, len(small) + 8)
    body = icc[132 + 12 * n:] + b"data\0\0\0\0" + small
    return struct.pack(">I", 132 + len(table) + len(body)) + icc[4:128] + struct.pack(">I", n + 1) + table + body


def _seg(mark, data):
    return b"\xff" + bytes([mark]) + struct.pack(">H", len(data) + 2) + data


def _pictures_in(data):
    """Every place in a file's bytes where a picture can be opened (raw, and inside base64 text), as sizes: the file
    itself is the first."""
    found = []

    def look(blob, skip):
        for sign in (b"\xff\xd8\xff", b"\x89PNG\r\n\x1a\n", b"RIFF", b"II*\0", b"MM\0*", b"GIF8", b"BM"):
            at = blob.find(sign, skip)
            while at >= 0:
                try:
                    with Image.open(io.BytesIO(blob[at:])) as im:
                        size = im.size
                        im.load()
                    if min(size) > 8:
                        found.append((sign[:4], at, size))
                except Exception:  # noqa: BLE001  (bytes that only look like the start of one)
                    pass
                at = blob.find(sign, at + 1)
    look(data, 1)
    for m in re.finditer(rb"[A-Za-z0-9+/=\s]{400,}", data):
        try:
            look(base64.b64decode(re.sub(rb"\s", b"", m.group(0))[:len(re.sub(rb"\s", b"", m.group(0))) // 4 * 4]), 0)
        except ValueError:
            pass
    return found


def _run_edit(p, ops, mode="copy", stdin=True, home=None, **more):
    env = dict(os.environ, HOME=str(home or p.parent), XDG_CACHE_HOME=str((home or p.parent) / ".c"), XDG_DATA_HOME=str((home or p.parent) / ".d"), **{k: str(v) for k, v in more.items() if k.isupper()})
    line = json.dumps(ops)
    r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "edit", str(p), "-" if stdin else line, mode], input=line + "\n" if stdin else "",
                       capture_output=True, text=True, timeout=120, env=env, preexec_fn=more.get("limit"))
    try:
        return json.loads(r.stdout)
    except ValueError:
        return {"ok": False, "error": "no answer", "rc": r.returncode, "err": r.stderr[-400:]}


def test_saved_file_carries_no_old_picture():
    from PIL import PngImagePlugin
    with tempfile.TemporaryDirectory() as d:
        d = Path(d)
        im = noise_picture(900, 600).resize((900, 600), Image.BICUBIC).filter(ImageFilter.GaussianBlur(3))
        ImageDraw.Draw(im).rectangle((200, 200, 700, 320), fill="white")
        small = im.copy()
        small.thumbnail((240, 240))
        small = _jpeg(small)
        cam, icc = _camera_block(small), _profile(small)
        xmp = b'<x:xmpmeta xmlns:x="adobe:ns:meta/"><xmpGImg:image>' + base64.b64encode(small) + b"</xmpGImg:image></x:xmpmeta>"
        shop = b"Photoshop 3.0\x008BIM" + struct.pack(">HHI", 1036, 0, len(small) + 28) + b"\0" * 28 + small
        whole = _jpeg(im, 95)
        multi = b"MPF\0II*\0" + struct.pack("<I", 8) + _tiff_ifd([(0xB000, 7, 4, b"0100"), (0xB001, 4, 1, 2)], 8)
        jpg = (whole[:2] + _seg(0xE1, b"Exif\0\0" + cam) + _seg(0xE1, b"http://ns.adobe.com/xap/1.0/\0" + xmp) + _seg(0xE2, b"ICC_PROFILE\0\1\1" + icc)
               + _seg(0xE2, multi) + _seg(0xED, shop) + _seg(0xFE, b"note " + base64.b64encode(small)) + whole[2:] + small)
        (d / "card.jpg").write_bytes(jpg)
        info = PngImagePlugin.PngInfo()
        info.add_itxt("XML:com.adobe.xmp", xmp.decode())
        info.add_text("Raw profile type 8bim", base64.b64encode(shop).decode())
        im.save(d / "card.png", "PNG", pnginfo=info, exif=b"Exif\0\0" + cam, icc_profile=icc)
        im.save(d / "card.webp", "WEBP", quality=95, exif=cam, xmp=xmp, icc_profile=icc)
        im.save(d / "card.tif", "TIFF", icc_profile=icc, tiffinfo={700: xmp, 34377: shop[14:], 0x927C: cam})
        im.save(d / "card.bmp", "BMP")
        for n in ("card.jpg", "card.png", "card.webp", "card.tif"):
            check("saved %s: the search does find the old pictures in the source" % n[5:], len(_pictures_in((d / n).read_bytes())) >= 2, _pictures_in((d / n).read_bytes()))
        ops = {"marks": [{"type": "hide", "x1": 190, "y1": 190, "x2": 710, "y2": 330, "solid": True}], "iw": 900, "ih": 600}
        jobs = [(n, dict(ops, format=f)) for n in ("card.jpg", "card.png", "card.webp", "card.tif", "card.bmp") for f in ("same", "jpg", "png", "webp", "tif", "bmp")]
        jobs += [("card.jpg", {"bright": 0.1}), ("card.jpg", {"crop": [0, 0, 0.2, 0.2]})]
        bad, made = [], {}
        for n, o in jobs:
            was = (d / n).read_bytes()
            r = _run_edit(d / n, o)
            data = Path(r["out"]).read_bytes() if r.get("ok") else b""
            hits = _pictures_in(data) if data else ["nothing saved"]
            if hits or small[600:640] in data or (d / n).read_bytes() != was:
                bad.append((n, o.get("format"), hits[:3], r.get("error")))
            made[n, o.get("format", "")] = r.get("out")
        check("no saved file, whatever it was and is saved as, holds a picture of the old state (%d saves searched)" % len(jobs), not bad, bad)
        for n, f in (("card.jpg", "same"), ("card.jpg", "png"), ("card.png", "webp"), ("card.webp", "jpg")):
            with Image.open(made[n, f]) as q:
                e = q.getexif()
                shot, gps = e.get_ifd(0x8769), e.get_ifd(0x8825)
                check("%s as %s: date, camera, lens, exposure, place and colour profile are kept" % (n, f),
                      (e.get(0x10F), e.get(0x110), e.get(0x112), e.get(0x132)) == ("NIKON", "D850", 1, "2025:01:02 03:04:05") and shot.get(0x9003) == "2025:01:02 03:04:05"
                      and shot.get(0xA434) == "NIKKOR 50mm" and abs(float(shot.get(0x829A, 0)) - 0.004) < 1e-6 and shot.get(0x8827) == 400
                      and [round(float(v)) for v in gps.get(2, ())] == [47, 36, 12] and gps.get(3) == "W" and bool(q.info.get("icc_profile")), (dict(e), dict(shot), dict(gps)))
                check("%s as %s: and nothing that is not on the list" % (n, f), not set(e) - {0x10F, 0x110, 0x112, 0x132, 0x8769, 0x8825}
                      and not {0x927C, 0x9286} & set(shot) and 0x1B not in gps and not e.get_ifd(1) and b"prvw" not in q.info["icc_profile"], (list(e), list(shot), list(gps)))


def test_long_edits_and_a_time_limit():
    with tempfile.TemporaryDirectory() as d:
        d = Path(d)
        noise_picture(640, 400).save(d / "a.png")
        long = {"marks": [{"type": "ink", "s": [round(20 + (i % 500) * 1.1, 3) if i % 3 == 0 else 200.125 if i % 3 == 1 else 5.5 for i in range(60000)], "color": "#ff0000"}], "iw": 640, "ih": 400}
        size = len(json.dumps(long))
        r = _run_edit(d / "a.png", long)
        check("edits of %d KB (a command may carry 128) are saved" % (size // 1024), size > 300000 and r.get("ok") and Image.open(r["out"]).getpixel((200, 200)) == (255, 0, 0), str(r)[:300])
        was = {p.name for p in d.iterdir()}
        noise_picture(3000, 2000).save(d / "big.png", compress_level=1)
        r = _run_edit(d / "big.png", {"sharp": 1, "clarity": 1, "noise": 1, "texture": 1, "dehaze": 0.5}, NYXUS_PHOTOS_SAVE_LIMIT=0.4)
        check("a save that takes too long is stopped, says so, and leaves nothing half-made", r.get("ok") is False and "too long" in r.get("error", "")
              and {p.name for p in d.iterdir() if p.name[0] != "."} - was == {"big.png"} and not list(d.glob(".viewer-edit*")), str(r)[:300])
        r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "edit", str(d / "a.png"), "-", "copy"], input='{"marks": [{"type"', capture_output=True, text=True, env=dict(os.environ, HOME=str(d)))
        check("edits that arrive cut off: no unedited copy under the word Saved", json.loads(r.stdout).get("ok") is False and len(list(d.glob("a (edited*"))) == 1, r.stdout[:200])
        r = subprocess.run([sys.executable, str(QS / "viewer-io.py"), "wb", str(d / "a.png"), "-", "0.5", "0.5"], input=json.dumps(long) + "\n", capture_output=True, text=True, env=dict(os.environ, HOME=str(d)))
        check("the grey picker takes long edits too", json.loads(r.stdout or "{}").get("path") == str(d / "a.png"), r.stdout[:200] + r.stderr[-200:])


def test_a_cut_off_file_is_never_saved():
    import resource
    with tempfile.TemporaryDirectory() as d:
        d = Path(d)
        noise_picture(500, 400).filter(ImageFilter.GaussianBlur(2)).save(d / "a.jpg", quality=95)
        noise_picture(500, 400).save(d / "a.png")
        r = _run_edit(d / "a.png", {"format": "jpg"})
        check("a grainy picture, more than a byte a pixel as a JPEG, saves", r.get("ok"), r)
        for n, f in (("a.jpg", "jpg"), ("a.png", "png"), ("a.png", "webp"), ("a.png", "tif"), ("a.png", "bmp")):
            whole = _run_edit(d / n, {"format": f, "bright": 0.1})
            if not check("%s: saves on a disk with room" % f, whole.get("ok"), whole):
                continue
            size = Path(whole["out"]).stat().st_size
            was = {p.name: p.read_bytes() for p in d.iterdir() if p.is_file()}
            # the disk is "full" a little before the end of the file
            r = _run_edit(d / n, {"format": f, "bright": 0.1}, limit=lambda: resource.setrlimit(resource.RLIMIT_FSIZE, (size - 700, size - 700)))
            now = {p.name: p.read_bytes() for p in d.iterdir() if p.is_file()}
            check("%s: a file the disk cut off is not called saved, and is not left behind" % f, r.get("ok") is False and now == was, (str(r)[:200], sorted(set(now) - set(was))))


def test_sixteen_bit_pictures():
    ramp = np.linspace(0, 65535, 256 * 40).reshape(40, 256).astype(np.uint16)
    with tempfile.TemporaryDirectory() as d:
        d = Path(d)
        for n in ("g.png", "g.tif"):
            Image.fromarray(ramp).save(d / n)
            for o in ({}, {"bright": 0.0001}):
                r = _run_edit(d / n, dict(o, format="png"))
                got = np.asarray(Image.open(r["out"]).convert("L")).astype(float) if r.get("ok") else np.zeros((40, 256))
                check("a 16-bit %s saves at its own brightness" % n[2:], np.abs(got - ramp / 257.0).max() <= 1.5, (np.abs(got - ramp / 257.0).max(), str(r)[:100]))


def test_replace_is_not_turned_twice():
    with tempfile.TemporaryDirectory() as d:
        d = Path(d)
        (d / ".config/nyxus").mkdir(parents=True)
        noise_picture(300, 200).save(d / "a.png")
        conf = d / ".config/nyxus/viewer.json"
        conf.write_text(json.dumps({"rotations": {str(d / "a.png"): 90, "/x/other.png": 180}, "flips": {str(d / "a.png"): "h"}}))
        V = importlib.util.spec_from_file_location("viewer_io_t", QS / "viewer-io.py")
        vio = importlib.util.module_from_spec(V)
        V.loader.exec_module(vio)
        vio.CONFIG = conf
        vio._to_trash = lambda p: (os.rename(p, d / "in-the-trash.png"), ("", "x"))[1]
        r = vio._edit_one(d / "a.png", {"rot": 90}, "replace")
        now = json.loads(conf.read_text())
        check("replace: the turn that is in the picture now is not remembered beside it", r.get("ok") and Image.open(d / "a.png").size == (200, 300)
              and now["rotations"] == {"/x/other.png": 180} and now["flips"] == {}, (str(r)[:200], now))


def test_no_bytecode_beside_the_shell():
    with tempfile.TemporaryDirectory() as d:
        d = Path(d)
        (d / "qs").mkdir()
        for f in QS.glob("*.py"):
            shutil.copy(f, d / "qs" / f.name)
        noise_picture(200, 100).save(d / "a.png")
        env = {k: v for k, v in os.environ.items() if k != "PYTHONDONTWRITEBYTECODE"}
        r = subprocess.run([sys.executable, str(d / "qs/viewer-io.py"), "edit", str(d / "a.png"), json.dumps({"sharp": 0.5, "whites": 0.2}), "copy"], capture_output=True, text=True, env=dict(env, HOME=str(d)))
        check("the helper leaves no __pycache__ in the shell's folder", json.loads(r.stdout or "{}").get("ok") and not (d / "qs/__pycache__").exists(), [p.name for p in (d / "qs").glob("__pycache__/*")] or r.stderr[-300:])


def test_histogram_is_counted_by_the_window():
    # the crash: a picture grabbed of an item in the panel, and the panel taken away (a save) while it was being drawn
    vw, scope = (QS / "Viewer.qml").read_text(), (QS / "PhotoEditScope.qml").read_text()
    count = (QS / "PhotoEditCount.qml").read_text() if (QS / "PhotoEditCount.qml").exists() else ""
    side = vw[vw.index("id: editPanel"):]
    check("the histogram's pictures are taken of an item the window keeps, never of one in the panel", "grabToImage" not in re.sub(r"//.*", "", scope)
          and count.count("rig.grabToImage(") == 1 and "PhotoEditCount {" in vw[:vw.index("id: editStage")] and "PhotoEditCount" not in side
          and not [f.name for f in QS.glob("*.qml") if f.name not in ("PhotoEditCount.qml", "ShotEditor.qml") and "grabToImage(" in re.sub(r"//.*", "", f.read_text())])


WINDOW = r"""
    property var keys: null
    Viewer { id: pg; Component.onCompleted: Bus.viewerOpen = true }
    function find(test) { var hit = null; (function walk(o, d) { if (!o || hit || d > 70) return; if (test(o)) { hit = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(pg, 0); return hit; }
    property var hand: null                      // PhotoEditMarkup
    property var field: null                     // the text box on the picture
    function hands() { root.hand = root.find(function (o) { return typeof o.finishText === "function"; });
                       root.field = root.find(function (o) { return o.cursorDelegate !== undefined && o.renderType !== undefined && o.selectByMouse !== undefined && o.readOnly === false && root.within(o, root.hand); }); }
    function within(o, top) { for (var p = o; p; p = p.parent) if (p === top) return true; return false; }
    property string pics: Quickshell.env("HOME") + "/Pictures/"
    function type(words) { root.hand.beginText(40, 40, -1); root.hand.editColor = "#ffffff"; root.field.text = words; }
    function now(more) { var o = { busy: pg.editBusy, mode: pg.mode, marks: pg.ed.marks.length, dirty: pg.editDirty, asks: pg.discardOn, notice: pg.notice, name: pg.currentName, shown: pg.shown,
                                   w: pg.imgW, error: pg.loadError, rot: pg.rot, sheet: pg.saveSheetOn };
                         for (var k in (more || {})) o[k] = more[k]; return o; }
    function shows(name) { return function () { return pg.currentName === name && pg.imgW > 0 && pg.viewLoaded; }; }
    function edit(page) { pg.setMode("edit"); pg.ed.page = page; }
    function saved() { return !pg.editBusy; }
    function pen(n) { var s = []; for (var i = 0; i < n; i++) s.push(20 + (i % 500) * 0.731, 30 + Math.floor(i / 500) * 3.117 + (i % 7) * 0.37, 3.25); return { type: "ink", s: s, color: "#ff0000" }; }
    Process { id: sh; property bool done: false; onExited: sh.done = true }
    function shell(line) { sh.done = false; sh.command = ["sh", "-c", line]; sh.running = true; }
    property string pixel: ""
    function look() { root.pixel = ""; var p = root.find(function (o) { return o.paintedWidth !== undefined && o.autoTransform === true && decodeURIComponent(String(o.source)) === decodeURIComponent(pg.shown) && o.visible; });
                      if (!p || !p.grabToImage(function (r) { r.saveToFile(Quickshell.env("T90_OUT") + "/look.png"); root.pixel = "there"; }, Qt.size(40, 40))) root.pixel = "none"; }
    property var plan: [
"""


def _window(A, steps, secs):
    """One run of the real Photos window, off-screen, with its real helper. -> readings, the pictures it saved."""
    with A.room("t161") as w:
        A.link(w, "python3")
        real = (w / "bin/python3").resolve()
        (w / "bin/python3").unlink()
        (w / "bin/python3").write_text('#!/bin/bash\n[ "$2" = edit ] && [ -e "$HOME/die" ] && exit 3\nexec %s "$@"\n' % real)
        (w / "bin/python3").chmod(0o755)
        pics = w / "h/Pictures"
        pics.mkdir()
        for n in ("a.png", "we #1, 50% ok?.png"):
            Image.new("RGB", (640, 400), (200, 40, 40)).save(pics / n)
        name = "t161_%d" % id(steps)
        rows, log = A.qml(w, name, WINDOW + ",\n".join("        " + s for s in steps) + ",\n        [50, function () { Qt.quit(); }]\n    ]\n", secs=secs)
        out = {p.name: np.asarray(Image.open(p).convert("RGB")).copy() for p in pics.iterdir() if p.suffix == ".png"}
        look = w / "out/look.png"
        return rows, log, out, np.asarray(Image.open(look).convert("RGB")).copy() if look.exists() else None


def test_the_window():
    """Typed text, long drawings, saves that fail, Replace and odd names in the real window (skipped where the
    repository's own rooms or Quickshell are not there: the live shell's folder has no tests/ beside it)."""
    rooms = QS.parent / "tests"
    if not (rooms / "test_audit_pack_data_safety.py").exists():
        print("     skipped: the real window (no ../tests beside this folder)")
        return
    sys.path.insert(0, str(rooms))
    import test_audit_pack_data_safety as A
    A.TREE["qs"] = A.real("qs")
    if not A.TREE["qs"]:
        print("     skipped: the real window (no Quickshell here)")
        return
    up = '[400, function () { root.hands(); pg.openPath(root.pics + "a.png"); }]'
    ready = '[root.shows("a.png"), function () { root.edit("markup"); }, 3]'
    again = '[300, function () { pg.openPath(root.pics + "a.png"); }]'
    one = [up, ready,
           '[400, function () { root.type("words"); root.say("typing", root.now()); pg.onKey(Qt.Key_S, Qt.ControlModifier); }]',
           '[root.saved, function () { root.say("typed", root.now()); }, 3]', again, ready,
           '[300, function () { root.type("more"); pg.ed.page = "light"; root.say("section", root.now()); pg.ed.reset(); pg.ed.page = "markup"; }]',
           '[300, function () { root.type("words"); pg.dismissed(); root.say("close", root.now()); pg.discardOn = false; pg.ed.reset(); pg.ed.page = "markup"; }]',
           '[300, function () { root.type("words"); pg.onKey(Qt.Key_S, Qt.ControlModifier | Qt.ShiftModifier); root.say("saveas", root.now()); pg.saveSheetOn = false; pg.ed.reset(); pg.ed.page = "markup"; }]',
           '[300, function () { root.type("words"); pg.step(1); root.say("next", root.now()); pg.discardOn = false; pg.ed.reset(); pg.setMode("view"); pg.openPath(root.pics + "we #1, 50% ok?.png"); }]',
           '[root.shows("we #1, 50% ok?.png"), function () { }, 2]',
           '[600, function () { root.say("name", root.now()); pg.openPath(root.pics + "a.png"); }]',
           '[root.shows("a.png"), function () { pg.rotate(90); root.edit("filters"); pg.ed.filter = "mono"; }, 3]',
           '[500, function () { pg.saveEdit("replace", ""); }]',
           '[root.saved, function () { }, 3]',
           '[1200, function () { root.say("replaced", root.now({ h: pg.imgH })); root.look(); }]',
           '[function () { return root.pixel !== ""; }, function () { root.say("pixel", { got: root.pixel }); }]']
    two = [up, ready,
           '[300, function () { pg.ed.addMark(root.pen(9000)); pg.saveEdit("copy", ""); }]',
           '[root.saved, function () { root.say("long", root.now()); }, 3]', again,
           '[root.shows("a.png"), function () { root.edit("light"); pg.ed.expo = 0.3; root.shell(": > $HOME/die"); }, 3]',
           '[function () { return sh.done; }, function () { pg.saveEdit("copy", ""); }]',
           '[root.saved, function () { root.say("died", root.now({ expo: pg.ed.expo })); root.shell("rm $HOME/die; mv ${PATH%%:*}/python3 $HOME/py"); }, 3]',
           '[function () { return sh.done; }, function () { pg.saveEdit("copy", ""); }]',
           '[root.saved, function () { root.say("nostart", root.now({ expo: pg.ed.expo })); root.shell("mv $HOME/py ${PATH%%:*}/python3"); }, 3]',
           '[function () { return sh.done; }, function () { pg.saveEdit("copy", ""); }]',
           '[root.saved, function () { root.say("after", root.now()); }, 3]']
    with tempfile.TemporaryDirectory(prefix="t161-tree-") as work, concurrent.futures.ThreadPoolExecutor(2) as ex:
        A.TREE["dir"] = Path(work) / "quickshell"
        shutil.copytree(QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        (r1, l1, p1, look), (r2, l2, p2, _x) = ex.map(lambda s: _window(A, s, 100), (one, two))
    g = lambda r, k: r.get(k) or {}                                             # noqa: E731
    check("window: every reading came back", len(r1) == 9 and len(r2) == 4, (sorted(r1), sorted(r2), l1[-500:], l2[-500:]))
    drawn = p1.get("a (edited).png")
    check("typing: text in the box counts as a change", g(r1, "typing").get("dirty") is True, g(r1, "typing"))
    check("typing: Ctrl+S saves the words with it", drawn is not None and (np.abs(drawn.astype(int) - [200, 40, 40]).max(axis=2) > 60).sum() > 50, g(r1, "typed"))
    check("typing: another section keeps the words", g(r1, "section").get("marks") == 1, g(r1, "section"))
    check("typing: closing keeps the words and asks", g(r1, "close").get("marks") == 1 and g(r1, "close").get("asks") is True, g(r1, "close"))
    check("typing: Save as takes the words", g(r1, "saveas").get("marks") == 1 and g(r1, "saveas").get("sheet") is True, g(r1, "saveas"))
    check("typing: going to the next picture keeps the words and asks", g(r1, "next").get("marks") == 1 and g(r1, "next").get("asks") is True and g(r1, "next").get("name") == "a.png", g(r1, "next"))
    check("names with # % , ? open", g(r1, "name").get("error") == "" and g(r1, "name").get("w") == 640, g(r1, "name"))
    grey = p1.get("a.png")
    check("replace: the picture on the disk is the new one", grey is not None and grey.shape[:2] == (640, 400) and int(np.ptp(grey[300, 200].astype(int))) < 3, None if grey is None else (grey.shape, grey[300, 200]))
    check("replace: the window shows the new one, upright", look is not None and int(np.ptp(look[20, 20].astype(int))) < 6 and (g(r1, "replaced").get("w"), g(r1, "replaced").get("h"), g(r1, "replaced").get("rot")) == (400, 640, 0),
          (None if look is None else look[20, 20], g(r1, "replaced"), g(r1, "pixel")))
    check("a long drawing is saved, and saving ends", g(r2, "long").get("busy") is False and "Saved" in str(g(r2, "long").get("notice")), g(r2, "long"))
    for k, what in (("died", "a helper that dies"), ("nostart", "a helper that cannot be started")):
        check("%s: it is said, the edits are kept, and saving is free again" % what, g(r2, k).get("busy") is False and g(r2, k).get("mode") == "edit" and g(r2, k).get("expo") == 0.3
              and "could not be saved" in str(g(r2, k).get("notice")), g(r2, k))
    check("... and the next save works", "Saved" in str(g(r2, "after").get("notice")) and len([n for n in p2 if "edited" in n]) == 2, (g(r2, "after"), sorted(p2)))


if __name__ == "__main__":
    for name, fn in sorted(globals().items()):
        if name.startswith("test_") and callable(fn) and (len(sys.argv) < 2 or name in sys.argv[1:]):
            fn()
    print("FAILED: %d" % len(FAILS) if FAILS else "all passed")
    sys.exit(1 if FAILS else 0)
