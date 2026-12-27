#!/usr/bin/env python3
"""T-0136 (PRP-0030): Super+O and Super+Shift+O never take away a colour-vision correction Settings says is on.

The real bin/nyxus-shader with a throw-away HOME and stand-in hyprctl / notify-send.
Run: python3 tests/test_t0136_colour_filter_keys.py   (exit 0 = PASS)
"""
import json, os, pathlib, subprocess, sys, tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
bad = 0


def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    bad += 0 if cond else 1


# the keys are still what the config binds
keys = (REPO / "hypr/conf.d/nyxus-signature.conf").read_text()
ok("bind = $mod, O, exec, nyxus-shader next" in keys and "bind = $mod SHIFT, O, exec, nyxus-shader off" in keys, "Super+O = next, Super+Shift+O = off")

with tempfile.TemporaryDirectory() as tmp:
    tmp = pathlib.Path(tmp)
    home, bin_, cfg = tmp / "h", tmp / "bin", tmp / "h/.config"
    (cfg / "hypr/shaders").mkdir(parents=True)
    (cfg / "nyxus").mkdir()
    bin_.mkdir()
    for name in ("ember", "night", "vignette", "crt", "noir"):
        (cfg / "hypr/shaders" / (name + ".glsl")).write_text("//\n")
    screen, said = tmp / "screen", tmp / "said"
    (bin_ / "hyprctl").write_text('#!/bin/sh\necho "$3" > "%s"\n' % screen)
    (bin_ / "notify-send").write_text('#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s"\n' % said)
    for f in bin_.iterdir():
        f.chmod(0o755)
    env = {"HOME": str(home), "XDG_CONFIG_HOME": str(cfg), "PATH": "%s:/usr/bin:/bin" % bin_, "LANG": "C.UTF-8"}

    def shader(*args, settings=None, state=None):
        if settings is not None:
            (cfg / "nyxus/settings.json").write_text(json.dumps(settings))
        if state is not None:
            (cfg / "nyxus/shader.state").write_text(state + "\n")
        said.unlink(missing_ok=True)
        screen.unlink(missing_ok=True)
        r = subprocess.run(["bash", str(REPO / "bin/nyxus-shader"), *args], env=env, capture_output=True, text=True, timeout=30)
        if r.returncode:
            raise SystemExit("nyxus-shader %s: %s" % (args, r.stderr))
        shown = screen.read_text().strip() if screen.exists() else ""
        return (cfg / "nyxus/shader.state").read_text().strip(), os.path.basename(shown), said.read_text() if said.exists() else ""

    on = {"colour_vision_filter": "deuteranopia", "colour_vision_severity": 0.8}
    want = ("colorblind:deuteranopia:0.80", "nyxus-colour-vision.glsl")
    for args in (("off",), ("next",), ("night",), ("ember",)):
        state, shown, words = shader(*args, settings=on, state="colorblind:deuteranopia:0.80")
        ok((state, shown) == want, "filter on, `%s`: the correction stays (%s, %s)" % (" ".join(args), state, shown))
        ok("colour filter is on" in words, "  and it says why nothing changed")
    glsl = cfg / "hypr/shaders/nyxus-colour-vision.glsl"
    ok(glsl.is_file() and "const float severity = 0.80;" in glsl.read_text(), "at the strength Settings says")
    state, shown, _ = shader("off", settings=on, state="noir")
    ok((state, shown) == want, "a look left on top of it: `off` brings the correction back (%s)" % state)
    state, shown, _ = shader("colorblind", "off", "0.7", settings=on)
    ok((state, shown) == ("off", "[[EMPTY]]"), "switched off by name (what the Settings page runs): it goes (%s)" % state)
    off = {"colour_vision_filter": "off"}
    state, shown, _ = shader("next", settings=off, state="off")
    ok((state, shown) == ("ember", "ember.glsl"), "filter off: `next` cycles the looks as before (%s)" % state)
    state, shown, _ = shader("off", settings=off)
    ok((state, shown) == ("off", "[[EMPTY]]"), "filter off: `off` clears the screen (%s)" % state)
    state, _, _ = shader("off", settings={}, state="colorblind:tritanopia:1.00")
    ok(state == "off", "never set in Settings (switched on by hand): `off` still clears it (%s)" % state)
    state, _, _ = shader("off", settings=dict(on, colour_vision_severity=0), state="colorblind:deuteranopia:0.80")
    ok(state == "off", "strength 0 counts as off (%s)" % state)

print("\ntest_t0136_colour_filter_keys: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
