#!/usr/bin/env python3
"""T-0317: the scene behind the text of the terminal (ghostty/nyxus-scene.glsl), and Settings > Apps > Terminal > Scene.

1. The four shader files are one picture: they differ in the lines `#define SHOOTING` and `#define HEADER` alone. The
   still ones do not depend on the time at all, so Ghostty draws them only when the text changes. All compile. The
   scene only ever ADDS light to what the terminal drew and keeps away from text: it cannot change a character, and it
   is not text itself. The -pinned ones also draw the NYXUS header in a band above the text; its three tables are the
   header script's own characters.
2. The shipped config names the scene, for the window that has the keyboard only, and user.conf is still read last.
3. terminal-io.py: Shooting stars / Still / Off write the right ghostty lines, write none where the config already says
   the same (a user.conf of before stays the same text), keep out where the account has a shader of its own, and never
   name a file that is not there. Ghostty itself, when it is installed, ends with the scene that was chosen.
4. A user.conf somebody wrote by hand is not thrown away when Settings writes: the whole file is copied beside it
   (user.conf.by-hand), and what Settings does not decide is kept in own.conf, which is read last. A shader of their
   own is such a thing: its lines are carried over as written, Settings keeps out of the shader, and Ghostty ends with
   the same shader as before. Their own.conf is only ever added to.
5. Settings > Apps > Terminal > Header: At the start / Pinned at the top / Off. Pinned writes its three lines together
   (the -pinned scene, the padding above the text, the word for the header script) or none of them.
6. In a real Ghostty in a headless cage (when cage, grim and wlr-randr are there): the scene is drawn, and around a line
   of text there is none of it; pinned, the name and the swirl stand in the band and forty lines of output stay under it.
   A window that has the pinned scene without the room for it (it was open before, and a later change in Settings made it
   read its settings again) shows its first lines as they are, and no header over them.

    python3 tests/test_t0317_terminal_scene.py          (scripts/run-tests.sh -k t0317)
"""
import contextlib
import importlib.util
import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import types
import unittest

sys.dont_write_bytecode = True
# For the whole run, not only while the engine is read: terminal-io.py asks for these two when it APPLIES, and without
# them every apply here would send SIGUSR2 (a config reload) to the terminals that are really open on this desktop.
os.environ["NYXUS_TERM_NO_RELOAD"] = "1"
os.environ["NYXUS_TERM_NO_VALIDATE"] = "1"
REPO = pathlib.Path(__file__).resolve().parent.parent
GH = REPO / "ghostty"
STARS, STILL = GH / "nyxus-scene.glsl", GH / "nyxus-scene-still.glsl"
PIN, STILL_PIN = GH / "nyxus-scene-pinned.glsl", GH / "nyxus-scene-still-pinned.glsl"
FILES = {STARS: (1, 0), STILL: (0, 0), PIN: (1, 1), STILL_PIN: (0, 1)}          # file: (SHOOTING, HEADER)
HEADER = REPO / "bin/nyxus-terminal-header"
IO = REPO / "quickshell/terminal-io.py"
HAVE_GHOSTTY = shutil.which("ghostty") is not None


def code(text):
    """The shader without its comments."""
    return re.sub(r"//[^\n]*", "", text)


def chosen(text, shooting, header=False):
    """The lines the compiler keeps for SHOOTING and HEADER 1 or 0 (the file uses #if X / #else / #endif, never nested)."""
    out, keep = [], True
    for line in text.splitlines():
        w = line.strip()
        if w in ("#if SHOOTING", "#if HEADER"):
            keep = shooting if w == "#if SHOOTING" else header
        elif w == "#else":
            keep = not keep
        elif w == "#endif":
            keep = True
        elif keep:
            out.append(line)
    return "\n".join(out)


class Shader(unittest.TestCase):
    def test_one_picture_in_four_files(self):
        a = STARS.read_text().splitlines()
        for f, (shooting, header) in FILES.items():
            b = f.read_text().splitlines()
            self.assertEqual(len(a), len(b), f.name)
            diff = [(x, y) for x, y in zip(a, b) if x != y]
            self.assertEqual(len(diff), (shooting != 1) + (header != 0), (f.name, diff))
            self.assertEqual(len(re.findall(r"(?m)^#define SHOOTING   %d " % shooting, f.read_text())), 1, f.name)
            self.assertEqual(len(re.findall(r"(?m)^#define HEADER     %d " % header, f.read_text())), 1, f.name)
            for x, y in diff:
                self.assertRegex(x, r"^#define (SHOOTING   1|HEADER     0) ", f.name)
                self.assertRegex(y, r"^#define (SHOOTING   0|HEADER     1) ", f.name)

    def test_the_still_one_does_not_know_the_time(self):
        for f, header in ((STILL, False), (STILL_PIN, True)):
            still = code(chosen(f.read_text(), False, header))
            # not once: nothing of a still picture names the time, a frame count, the date, the pointer or the focus
            self.assertNotRegex(still, r"\b(iTime\w*|iFrame\w*|iDate|iMouse|iFocus)\b", f.name)
            self.assertIn("float ts = POSE;", still, f.name)
        stars = code(chosen(STARS.read_text(), True))
        self.assertIn("float t = iTime;", stars)
        self.assertIn("for (int n = 0; n < 3; n++)", stars, "three shooting stars")

    def test_the_text_always_wins(self):
        for f in FILES:
            src = code(f.read_text())
            # where the scene has no character, the pixel is the terminal's own, untouched
            self.assertIn("if (ink <= 0.0) { fragColor = term; return; }", src)
            # everywhere else light is only added, and the terminal's own alpha stands. The first two are the pinned
            # header's band: no header at all where the terminal wrote anything in it, and else it gives way around a sign
            self.assertIn("if (h.a <= 0.0 || textInBand(ivec2(res))) { fragColor = term; return; }", src)
            self.assertEqual(re.findall(r"fragColor\s*=\s*([^;]+);", src),
                             ["term", "vec4(term.rgb + pow(h.rgb, vec3(2.2)) * h.a * (1.0 - smoothstep(0.012, 0.05, lit)), term.a)",
                              "term", "vec4(term.rgb + art, term.a)"])
            # the scene is taken away in a cell that has a character, beside one, and thinned around one
            for rule in ("float free = 1.0 - smoothstep(0.012, 0.05, max(own, next));", "free *= 1.0 - 0.65 * smoothstep(0.012, 0.05, far);",
                         "free *= 1.0 - 0.50 * smoothstep(0.012, 0.05, wide);", "free *= 1.0 - smoothstep(0.010, 0.06, luma(term.rgb));"):
                self.assertIn(rule, src)
            self.assertRegex(src, r"art \*= STRENGTH \* free")
            self.assertRegex(src, r"#define STRENGTH\s+0\.\d+")

    def test_the_pinned_header_is_the_scripts(self):
        """The swirl and the name the shader draws are the characters bin/nyxus-terminal-header prints, one number each."""
        src = HEADER.read_text(encoding="utf-8")
        i = src.index("mark=1 lead=23 w=68 swirl=(")
        lines = re.findall(r"\$'((?:[^'\\]|\\.)*)'", src[i:src.index(")\n", i)])
        masks, cols = [], []
        for line in lines[:5]:
            cur = (0, 0, 0)
            for esc, ch in re.findall(r"\\e\[([0-9;]*)m|(.)", line):
                if esc:
                    part = esc.split(";")
                    if part[:2] == ["38", "2"]:
                        cur = tuple(int(v) for v in part[2:5])
                else:
                    dots = ord(ch) - 0x2800 if 0x2800 < ord(ch) <= 0x28ff else 0
                    masks.append(dots)
                    cols.append(cur if dots else (0, 0, 0))
        self.assertEqual(len(masks), 90)
        self.assertGreater(sum(1 for m in masks if m), 50)
        j = src.index("w=46 art=(")
        art = re.findall(r"'([^']*)'", src[j:src.index(")\n", j)])
        self.assertEqual([len(a) for a in art], [44] * 6)
        number = {" ": 0, "█": 1, "║": 2, "═": 3, "╗": 4, "╔": 5, "╝": 6, "╚": 7}
        letters = [number[c] for row in art for c in row]
        glsl = PIN.read_text()

        def table(name, kind):
            body = re.search(r"const %s %s\[\d+\] = %s\[\d+\]\((.*?)\);" % (kind, name, kind), glsl, re.S).group(1)
            if kind == "int":
                return [int(v) for v in re.findall(r"-?\d+", body)]
            return [tuple(int(v) for v in m) for m in re.findall(r"ivec3\((\d+),(\d+),(\d+)\)", body)]
        self.assertEqual(table("LET", "int"), letters, "the name: make the tables again from the script")
        self.assertEqual(table("SWM", "int"), masks, "the swirl's dots")
        self.assertEqual(table("SWC", "ivec3"), cols, "the swirl's colours")
        # the band and where the text starts under it belong together with the padding Settings writes
        head = code(chosen(glsl, True, True))
        self.assertRegex(head, r"#define BAND\s+160\.0\b")
        self.assertRegex(head, r"#define PAD\s+vec2\(21\.0, 164\.0\)")
        self.assertEqual(engine(pathlib.Path(tempfile.gettempdir())).BAND_PT, 123, "123 pt = 164 px at 96 dpi")

    @unittest.skipUnless(shutil.which("glslangValidator"), "glslangValidator is not installed")
    def test_all_compile(self):
        head = ("#version 430 core\nlayout(binding = 0) uniform Globals { vec3 iResolution; float iTime; };\n"
                "layout(binding = 1) uniform sampler2D iChannel0;\nlayout(location = 0) out vec4 _o;\n")
        with tempfile.TemporaryDirectory() as d:
            for f in FILES:
                p = pathlib.Path(d) / (f.stem + ".frag")
                p.write_text(head + f.read_text() + "\nvoid main() { mainImage(_o, gl_FragCoord.xy); }\n")
                r = subprocess.run(["glslangValidator", "-G", "-o", str(p) + ".spv", str(p)], capture_output=True, text=True, timeout=60)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)


class Config(unittest.TestCase):
    def test_the_shipped_config_names_the_scene(self):
        lines = [l.strip() for l in (GH / "config").read_text().splitlines() if l.strip() and not l.startswith("#")]
        self.assertEqual([l for l in lines if l.startswith("custom-shader")], ["custom-shader = nyxus-scene.glsl", "custom-shader-animation = true"])
        self.assertTrue(all(f.is_file() for f in FILES))
        # the header is not pinned by the shipped config: its three lines belong together, and Settings writes them
        self.assertIn("window-padding-y = 12", lines)
        self.assertEqual([l for l in lines if l.startswith("env")], [])
        self.assertEqual([l for l in lines if l.startswith("config-file")][-1], "config-file = ?~/.config/nyxus/terminal/user.conf")
        self.assertLess(lines.index("custom-shader = nyxus-scene.glsl"), lines.index("config-file = ?~/.config/nyxus/terminal/user.conf"),
                        "what Settings writes is read after it")


def engine(home):
    """terminal-io.py as a module that believes `home` is the account."""
    old = {k: os.environ.get(k) for k in ("HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME")}
    os.environ.update(HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"), XDG_DATA_HOME=str(home / ".local/share"))
    try:
        spec = importlib.util.spec_from_file_location("terminal_io_t0317", IO)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
    finally:
        for k, v in old.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v
    return mod


class Settings(unittest.TestCase):
    def home(self, config="shipped", files=True):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        home = pathlib.Path(d.name)
        g = home / ".config/ghostty"
        g.mkdir(parents=True)
        if config == "shipped":
            shutil.copy(GH / "config", g / "config")
        elif config is not None:
            (g / "config").write_text(config)
        if files:
            for f in FILES:
                shutil.copy(f, g)
        return home

    def shader_lines(self, io, scene, header="start"):
        return [l for l in io.render_user_conf({"term_scene": scene, "term_header": header}).splitlines() if l.startswith("custom-shader")]

    def pinned_lines(self, io, scene, header, **more):
        """-> (the scene file named last or None, the padding above the text, the words for the header script)"""
        text = io.render_user_conf(dict({"term_scene": scene, "term_header": header}, **more)).splitlines()
        shader = [l.split(" = ", 1)[1] for l in text if l.startswith("custom-shader = ")]
        pad = [l.split(" = ", 1)[1] for l in text if l.startswith("window-padding-y")]
        self.assertEqual(len(pad), 1)
        return (os.path.basename(shader[-1]) if shader else None), pad[0], [l for l in text if l.startswith("env")]

    def test_the_header(self):
        home = self.home()
        io = engine(home)
        self.assertEqual(io.normalise({})["term_header"], "start")
        self.assertEqual(io.normalise({"term_header": "glued"})["term_header"], "start")
        self.assertEqual(self.pinned_lines(io, "stars", "start"), (None, "12", []))
        self.assertEqual(self.pinned_lines(io, "stars", "off"), (None, "12", ["env = NYXUS_BANNER=0"]))
        self.assertEqual(self.pinned_lines(io, "stars", "pinned"), ("nyxus-scene-pinned.glsl", "123,12", ["env = NYXUS_HEADER=pinned"]))
        self.assertEqual(self.pinned_lines(io, "still", "pinned"), ("nyxus-scene-still-pinned.glsl", "123,12", ["env = NYXUS_HEADER=pinned"]))
        self.assertEqual(self.pinned_lines(io, "stars", "pinned", term_padding=24), ("nyxus-scene-pinned.glsl", "123,18", ["env = NYXUS_HEADER=pinned"]))
        self.assertEqual(self.shader_lines(io, "stars", "pinned"), ["custom-shader =", "custom-shader = %s/.config/ghostty/nyxus-scene-pinned.glsl" % home,
                                                                    "custom-shader-animation = true"])
        self.assertEqual(self.shader_lines(io, "still", "pinned")[-1], "custom-shader-animation = false")
        self.assertTrue(io.state()["ok"])
        # it is the scene's own picture: without a scene the header is printed at the start, as before
        self.assertEqual(self.pinned_lines(io, "off", "pinned"), (None, "12", []))
        self.assertEqual(self.shader_lines(io, "off", "pinned"), ["custom-shader ="])

    def test_open_windows_are_left_alone_when_the_header_moves(self):
        """Ghostty changes the padding above the text for new windows only: an open one told to reload would get the
        band's picture without the room for it. So that one change does not reload them."""
        io = engine(self.home())
        self.assertFalse(io.apply_settings({"term_font_size": 13})["waits"])
        self.assertTrue(io.apply_settings({"term_font_size": 13, "term_header": "pinned"})["waits"], "into the band")
        self.assertFalse(io.apply_settings({"term_font_size": 13, "term_header": "pinned"})["waits"], "nothing changed")
        self.assertFalse(io.apply_settings({"term_font_size": 14, "term_header": "pinned"})["waits"], "another setting, still pinned")
        self.assertFalse(io.apply_settings({"term_font_size": 14, "term_header": "pinned", "term_scene": "still"})["waits"])
        self.assertTrue(io.apply_settings({"term_font_size": 14, "term_header": "pinned", "term_scene": "off"})["waits"], "no scene: out of the band")
        self.assertFalse(io.apply_settings({"term_font_size": 14, "term_header": "off", "term_scene": "off"})["waits"])
        self.assertTrue(io.apply_settings({"term_font_size": 14, "term_header": "pinned", "term_scene": "stars"})["waits"])
        self.assertTrue(io.apply_settings({"term_font_size": 14, "term_header": "start", "term_scene": "stars"})["waits"], "out of the band")

    def test_the_three_lines_of_a_pinned_header_come_together_or_not_at_all(self):
        for config in ("shipped", "font-size = 13\n", "custom-shader = ~/shaders/crt.glsl\n", None):
            for files in (True, False):
                home = self.home(config=config, files=files)
                if files and config == "shipped":
                    os.remove(home / ".config/ghostty/nyxus-scene-still-pinned.glsl")      # one of the four is not there
                io = engine(home)
                for scene in ("stars", "still", "off"):
                    for header in ("start", "pinned", "off"):
                        shader, pad, env = self.pinned_lines(io, scene, header)
                        told = "env = NYXUS_HEADER=pinned" in env
                        where = (config, files, scene, header, shader, pad, env)
                        self.assertEqual("," in pad, told, where)
                        self.assertEqual(bool(shader) and shader.endswith("-pinned.glsl"), told, where)
                        if told:
                            self.assertEqual((header, pad), ("pinned", "123,12"), where)
                            self.assertTrue((home / ".config/ghostty" / shader).is_file(), where)
                            self.assertTrue(io.header_pinned(io.normalise({"term_scene": scene, "term_header": header})), where)
        home = self.home()
        io = engine(home)
        os.remove(home / ".config/ghostty/nyxus-scene-still-pinned.glsl")
        self.assertEqual(self.pinned_lines(io, "still", "pinned"), ("nyxus-scene-still.glsl", "12", []))
        self.assertEqual(self.pinned_lines(io, "stars", "pinned")[1], "123,12")

    def test_a_new_account(self):
        home = self.home()
        io = engine(home)
        g = str(home / ".config/ghostty")
        self.assertEqual(io.normalise({})["term_scene"], "stars")
        self.assertEqual(io.normalise({"term_scene": "disco"})["term_scene"], "stars")
        self.assertEqual(self.shader_lines(io, "stars"), [], "the config says it already: user.conf is the text it was")
        self.assertEqual(self.shader_lines(io, "still"), ["custom-shader =", "custom-shader = %s/nyxus-scene-still.glsl" % g, "custom-shader-animation = false"])
        self.assertEqual(self.shader_lines(io, "off"), ["custom-shader ="])
        self.assertEqual(io.state()["scene"], "ready")

    def test_an_account_whose_config_is_its_own(self):
        home = self.home(config="font-size = 13\n")
        io = engine(home)
        g = str(home / ".config/ghostty")
        self.assertEqual(self.shader_lines(io, "stars"), ["custom-shader = %s/nyxus-scene.glsl" % g, "custom-shader-animation = true"])
        self.assertEqual(self.shader_lines(io, "still"), ["custom-shader = %s/nyxus-scene-still.glsl" % g, "custom-shader-animation = false"])
        self.assertEqual(self.shader_lines(io, "off"), [])

    def test_a_shader_of_their_own_is_left_alone(self):
        home = self.home(config="custom-shader = ~/shaders/crt.glsl\ncustom-shader = nyxus-scene.glsl\n")
        io = engine(home)
        for scene in ("stars", "still", "off"):
            self.assertEqual(self.shader_lines(io, scene), [], scene)
        self.assertEqual(io.state()["scene"], "own")

    def test_never_a_file_that_is_not_there(self):
        for config in ("shipped", "font-size = 13\n", None):
            home = self.home(config=config, files=False)
            io = engine(home)
            for scene in ("stars", "still", "off"):
                for line in self.shader_lines(io, scene):
                    self.assertEqual(line, "custom-shader =", (config, scene))
            self.assertEqual(io.state()["scene"], "missing")

    def test_apply_writes_it_and_an_unchanged_apply_writes_nothing(self):
        home = self.home()
        io = engine(home)
        self.assertEqual(io.reload_running(), [], "a test never signals the terminals that are really open")
        r = io.apply_settings({"term_scene": "still"})
        text = pathlib.Path(io.USER_CONF).read_text()
        self.assertTrue(r["changed"] and text.startswith(io.GENERATED))
        self.assertIn("custom-shader-animation = false\n", text)
        before = os.stat(io.USER_CONF).st_ino
        self.assertFalse(io.apply_settings({"term_scene": "still"})["changed"])
        self.assertEqual(os.stat(io.USER_CONF).st_ino, before)

    @unittest.skipUnless(HAVE_GHOSTTY, "ghostty is not installed")
    def test_ghostty_ends_with_the_scene_that_was_chosen(self):
        for config in ("shipped", "font-size = 13\n"):
            home = self.home(config=config)
            if config != "shipped":         # this account's config reads user.conf too, as every config of ours does
                with open(home / ".config/ghostty/config", "a") as f:
                    f.write("config-file = ?~/.config/nyxus/terminal/user.conf\n")
            io = engine(home)
            env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"))
            for scene, header, want, anim in (("stars", "start", "nyxus-scene.glsl", "true"), ("still", "start", "nyxus-scene-still.glsl", "false"),
                                              ("off", "start", None, None), ("stars", "pinned", "nyxus-scene-pinned.glsl", "true"),
                                              ("still", "pinned", "nyxus-scene-still-pinned.glsl", "false"), ("off", "pinned", None, None),
                                              ("stars", "off", "nyxus-scene.glsl", "true"), ("stars", "start", "nyxus-scene.glsl", "true")):
                io.apply_settings({"term_scene": scene, "term_header": header})
                r = subprocess.run(["ghostty", "+show-config"], capture_output=True, text=True, env=env, timeout=30)
                shaders = re.findall(r"^custom-shader = (.+)$", r.stdout, re.M)
                self.assertEqual([os.path.basename(s) for s in shaders], [want] if want else [], (config, scene, r.stderr[-300:]))
                # `true` is Ghostty's own value and +show-config leaves those out: only `false` is ever printed
                said = re.findall(r"^custom-shader-animation = (\w+)$", r.stdout, re.M)
                if anim:
                    self.assertEqual(said, ["false"] if anim == "false" else [], (config, scene))
                pinned = bool(want) and header == "pinned"
                self.assertEqual(re.findall(r"^window-padding-y = (.+)$", r.stdout, re.M), ["123,12" if pinned else "12"], (config, scene, header))
                self.assertEqual(re.findall(r"^env = (.+)$", r.stdout, re.M),
                                 ["NYXUS_HEADER=pinned"] if pinned else (["NYXUS_BANNER=0"] if header == "off" else []), (config, scene, header))
                v = subprocess.run(["ghostty", "+validate-config"], capture_output=True, text=True, env=env, timeout=30)
                self.assertEqual(v.returncode, 0, (config, scene, v.stdout + v.stderr))


HAND = """# pitch black, by hand
background = #000000
palette = 4=#8a7fd8
font-size = 15
  cursor-style = bar
keybind = ctrl+shift+y=copy_to_clipboard
"""
CRT = "custom-shader = ~/shaders/crt.glsl\ncustom-shader-animation = always\n"
# what the owner's own terminal had before T-0317 landed: his colours, and the preview of the scene in a marked block
PREVIEW = """background = #000000
palette = 2=#6fd08c

# >>> nyxus terminal scene (preview) >>>
custom-shader = %s/.config/nyxus/terminal/scene-pinned.glsl
custom-shader-animation = true
window-padding-y = 123,12
env = NYXUS_HEADER=pinned
# <<< nyxus terminal scene <<<
"""


class Own(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.home = pathlib.Path(d.name)
        g = self.home / ".config/ghostty"
        g.mkdir(parents=True)
        shutil.copy(GH / "config", g / "config")
        for f in FILES:
            shutil.copy(f, g)
        self.io = engine(self.home)
        pathlib.Path(self.io.TDIR).mkdir(parents=True)

    def shaders(self):
        """What Ghostty itself ends with: (the shaders, by name, and the animation line if it prints one)."""
        env = dict(os.environ, HOME=str(self.home), XDG_CONFIG_HOME=str(self.home / ".config"))
        r = subprocess.run(["ghostty", "+show-config"], capture_output=True, text=True, env=env, timeout=30)
        self.assertEqual(r.returncode, 0, r.stderr)
        return ([os.path.basename(v) for v in re.findall(r"^custom-shader = (.+)$", r.stdout, re.M)],
                re.findall(r"^custom-shader-animation = (.+)$", r.stdout, re.M), r.stdout)

    def test_a_hand_written_user_conf_is_kept(self):
        io = self.io
        pathlib.Path(io.USER_CONF).write_text(HAND + "custom-shader = %s\n" % (self.home / ".config/ghostty/nyxus-scene-still.glsl"))
        r = io.apply_settings({})
        self.assertEqual(r["kept"], io.OWN_CONF)
        own = pathlib.Path(io.OWN_CONF).read_text()
        for kept in ("# pitch black, by hand", "background = #000000", "palette = 4=#8a7fd8", "keybind = ctrl+shift+y=copy_to_clipboard"):
            self.assertIn(kept + "\n", own)
        # Settings decides these from now on. Naming OUR scene by hand is no shader of their own: the row decides it
        for settings_decides in ("font-size", "cursor-style", "custom-shader"):
            self.assertNotRegex(own, r"(?m)^\s*%s\s*=" % settings_decides)
        self.assertEqual(io.state()["scene"], "ready")
        text = pathlib.Path(io.USER_CONF).read_text()
        self.assertTrue(text.startswith(io.GENERATED))
        self.assertEqual(text.splitlines()[-1], "config-file = ?own.conf")
        # and the whole file as it was lies beside it, whatever was left out of own.conf
        self.assertIn("font-size = 15\n", pathlib.Path(io.USER_CONF + ".by-hand").read_text())
        # the file that is theirs now: Settings never changes a line of it, whatever they put into it
        pathlib.Path(io.OWN_CONF).write_text("background = #010101\n")
        self.assertFalse(io.apply_settings({})["changed"])
        self.assertEqual(io.apply_settings({"term_font_size": 14})["kept"], "")
        self.assertEqual(pathlib.Path(io.OWN_CONF).read_text(), "background = #010101\n")

    def test_a_shader_of_their_own_in_it_is_carried_over(self):
        """The verifier's finding on cycle 1: opening the page (an apply with nothing changed) dropped this line."""
        io = self.io
        pathlib.Path(io.USER_CONF).write_text(HAND + CRT)
        self.assertEqual(io.state()["scene"], "own", "seen before anything is written")
        io.apply_settings({})
        own = pathlib.Path(io.OWN_CONF).read_text()
        self.assertIn(CRT, own, "both lines, as they were written")
        self.assertNotRegex(own, r"(?m)^\s*(font-size|cursor-style)\s*=")
        self.assertEqual(pathlib.Path(io.USER_CONF + ".by-hand").read_text(), HAND + CRT, "and the whole file beside it")
        self.assertEqual(io.state()["scene"], "own")
        for scene in ("stars", "still", "off"):
            text = io.render_user_conf({"term_scene": scene})
            self.assertNotIn("custom-shader", text, "Settings keeps out of the shader: " + scene)
            io.apply_settings({"term_scene": scene, "term_font_size": 13})
            self.assertIn(CRT, pathlib.Path(io.OWN_CONF).read_text())
        self.assertEqual(sorted(os.listdir(io.TDIR)), ["own.conf", "user.conf", "user.conf.by-hand"], "one copy, not one per apply")

    def test_a_shader_they_put_into_own_conf_later(self):
        """own.conf is read last, so a shader there is theirs too: Off cannot turn it off, and the page says so."""
        io = self.io
        io.apply_settings({})
        self.assertEqual(io.state()["scene"], "ready")
        pathlib.Path(io.OWN_CONF).write_text("custom-shader = /home/me/crt.glsl\n")
        self.assertEqual(io.state()["scene"], "own")
        for scene in ("stars", "still", "off"):
            self.assertNotIn("custom-shader", io.render_user_conf({"term_scene": scene}), scene)
        # and the header is not pinned over a shader of theirs: the band is our scene's own picture
        text = io.render_user_conf({"term_scene": "stars", "term_header": "pinned"})
        self.assertNotIn("NYXUS_HEADER", text)
        self.assertRegex(text, r"(?m)^window-padding-y = \d+$")
        self.assertFalse(io.state()["header_pinned"])
        # an empty line there empties the list: that is deciding the shader as well
        pathlib.Path(io.OWN_CONF).write_text("custom-shader =\n")
        self.assertEqual(io.state()["scene"], "own")
        pathlib.Path(io.OWN_CONF).write_text("background = #010101\n")
        self.assertEqual(io.state()["scene"], "ready")

    def test_a_padding_of_two_numbers_is_theirs(self):
        io = self.io
        pathlib.Path(io.USER_CONF).write_text("window-padding-y = 40,8\nwindow-padding-x = 30\nbackground = #000000\n")
        io.apply_settings({})
        own = pathlib.Path(io.OWN_CONF).read_text()
        self.assertIn("window-padding-y = 40,8\n", own, "Settings has one number for it and cannot say this")
        self.assertNotIn("window-padding-x", own)

    def test_a_user_conf_written_by_hand_again_later(self):
        io = self.io
        pathlib.Path(io.USER_CONF).write_text(HAND)
        io.apply_settings({})
        first = pathlib.Path(io.OWN_CONF).read_text()
        pathlib.Path(io.USER_CONF).write_text("foreground = #eeeeee\n" + CRT)
        self.assertEqual(io.apply_settings({})["kept"], io.OWN_CONF)
        own = pathlib.Path(io.OWN_CONF).read_text()
        self.assertTrue(own.startswith(first), "not a line of theirs is changed: the new ones are added under it")
        self.assertIn("foreground = #eeeeee\n" + CRT, own)
        self.assertEqual(pathlib.Path(io.USER_CONF + ".by-hand").read_text(), HAND)
        self.assertEqual(pathlib.Path(io.USER_CONF + ".by-hand.2").read_text(), "foreground = #eeeeee\n" + CRT)
        self.assertEqual(io.state()["scene"], "own")

    @unittest.skipUnless(HAVE_GHOSTTY, "ghostty is not installed")
    def test_ghostty_ends_with_the_shader_it_had(self):
        """Whatever shader a hand-written user.conf gave the terminal, the terminal has the same after Settings wrote:
        with the shipped config (which names our scene too), with a config of their own, and with no scene files."""
        theirs_too = "font-size = 13\nconfig-file = ?~/.config/nyxus/terminal/user.conf\n"       # a config of their own that reads user.conf
        for config, files in (("shipped", True), (theirs_too, True), ("shipped", False)):
            for theirs in (CRT, "custom-shader =\n" + CRT, "custom-shader =\n", PREVIEW % self.home):
                shutil.rmtree(self.io.TDIR)
                pathlib.Path(self.io.TDIR).mkdir(parents=True)
                g = self.home / ".config/ghostty"
                (g / "config").write_text((GH / "config").read_text() if config == "shipped" else config)
                for f in (STARS, STILL):
                    if files:
                        shutil.copy(f, g)
                    elif (g / f.name).exists():
                        os.remove(g / f.name)
                pathlib.Path(self.io.USER_CONF).write_text(HAND + theirs)
                before = self.shaders()
                self.io.apply_settings({})                                   # the page is opened: nothing was chosen
                where = (config, files, theirs)
                self.assertEqual(self.shaders()[:2], before[:2], where)
                self.io.apply_settings({"term_font_size": 16, "term_scene": "still"})
                after = self.shaders()
                self.assertEqual(after[:2], before[:2], where)
                self.assertIn("font-size = 16\n", after[2], where)
                self.assertEqual(self.io.state()["scene"], "own", where)
                if theirs.startswith("background"):                         # the owner's preview: its room above the text too
                    self.assertIn("window-padding-y = 123,12\n", after[2])
                    self.assertIn("env = NYXUS_HEADER=pinned\n", after[2])

    def test_a_file_with_only_what_settings_decides_is_copied_too(self):
        """The verifier's note on cycle 2: `font-size = 15` by hand was replaced with no copy and no word about it."""
        io = self.io
        copies = {}
        for n, text in enumerate(("font-size = 15\n", "# only a note\n\n",
                                  "font-size = 15\ncustom-shader = nyxus-scene.glsl\ncustom-shader-animation = true\n")):
            pathlib.Path(io.USER_CONF).write_text(text)
            r = io.apply_settings({})
            copy = io.USER_CONF + ".by-hand" + (".%d" % (n + 1) if n else "")
            self.assertEqual((r["kept"], r["copied"]), ("", copy), "nothing for own.conf, and the page is told of the copy")
            copies[copy] = text
            for path, was in copies.items():
                self.assertEqual(pathlib.Path(path).read_text(), was, "each one as it was")
            self.assertFalse(os.path.exists(io.OWN_CONF), repr(text))
            self.assertNotIn("own.conf", pathlib.Path(io.USER_CONF).read_text())
            self.assertEqual(io.apply_settings({"term_font_size": 13 + n})["copied"], "", "our own file is never copied")
        # the same words again: that copy is there already
        pathlib.Path(io.USER_CONF).write_text("font-size = 15\n")
        self.assertEqual(io.apply_settings({})["copied"], io.USER_CONF + ".by-hand")
        self.assertEqual(sorted(os.listdir(io.TDIR)), ["user.conf"] + sorted(os.path.basename(c) for c in copies))
        # lines own.conf has already: nothing to add there, and the file is copied all the same
        pathlib.Path(io.OWN_CONF).write_text("background = #010101\n")
        pathlib.Path(io.USER_CONF).write_text("background = #010101\nfont-size = 9\n")
        r = io.apply_settings({})
        self.assertEqual((r["kept"], pathlib.Path(r["copied"]).read_text()), ("", "background = #010101\nfont-size = 9\n"))

    def test_nothing_to_keep_makes_no_file(self):
        io = self.io
        for text in ("", "\n \n"):
            pathlib.Path(io.USER_CONF).write_text(text)
            self.assertEqual(io.apply_settings({})["copied"], "")
            self.assertFalse(os.path.exists(io.OWN_CONF), repr(text))
            self.assertNotIn("own.conf", pathlib.Path(io.USER_CONF).read_text())
            self.assertFalse(os.path.exists(io.USER_CONF + ".by-hand"), repr(text))
        # and a file Settings wrote is never taken for a hand-written one
        io.apply_settings({"term_font_size": 13})
        self.assertFalse(os.path.exists(io.OWN_CONF))

    @unittest.skipUnless(HAVE_GHOSTTY, "ghostty is not installed")
    def test_ghostty_reads_what_was_kept(self):
        io = self.io
        pathlib.Path(io.USER_CONF).write_text(HAND.replace("#000000", "#0a0b0c"))
        io.apply_settings({"term_font_size": 14})
        env = dict(os.environ, HOME=str(self.home), XDG_CONFIG_HOME=str(self.home / ".config"))
        r = subprocess.run(["ghostty", "+show-config"], capture_output=True, text=True, env=env, timeout=30)
        self.assertIn("background = #0a0b0c\n", r.stdout, "theirs, kept")
        self.assertIn("font-size = 14\n", r.stdout, "Settings', not the 15 of the hand-written file")
        self.assertEqual([os.path.basename(s) for s in re.findall(r"^custom-shader = (.+)$", r.stdout, re.M)], ["nyxus-scene.glsl"],
                         "one scene, not theirs and ours on top of each other")


TOOLS = all(shutil.which(t) for t in ("cage", "grim", "wlr-randr", "ghostty"))
try:
    from PIL import Image, ImageChops
except Exception:                                                   # noqa: BLE001
    Image = None


@unittest.skipUnless(TOOLS and Image is not None, "a real picture needs ghostty, cage, grim, wlr-randr and PIL")
class RealTerminal(unittest.TestCase):
    """One real Ghostty in a headless cage, with the still scene: it is drawn only when the text changes, so the picture
    taken is the picture that stands there."""

    def picture(self, config_lines, bashrc, settings=None, header=False):
        """-> the picture of one window of 920 x 656, or the test is skipped where none can be taken."""
        with self.window(config_lines, bashrc, settings, header) as w:
            return w.shot()

    @contextlib.contextmanager
    def window(self, config_lines, bashrc, settings=None, header=False, own=""):
        """One window of 920 x 656 that stays open: .home, .io (the engine for its account), .pid (its Ghostty), .shot()."""
        d = tempfile.TemporaryDirectory(prefix="t317-")
        self.addCleanup(d.cleanup)
        home = pathlib.Path(d.name)
        (home / ".config").mkdir()
        run = home / "run"
        run.mkdir(mode=0o700)
        shutil.copytree(GH, home / ".config/ghostty")
        with open(home / ".config/ghostty/config", "a") as f:
            f.write(config_lines)
        io = engine(home)
        if own:
            os.makedirs(io.TDIR)
            pathlib.Path(io.OWN_CONF).write_text(own)
        if settings is not None:                     # what Settings > Apps > Terminal writes, by the engine itself
            io.apply_settings(settings)
        (home / ".bashrc").write_text(bashrc)
        env = {"HOME": str(home), "XDG_RUNTIME_DIR": str(run), "XDG_CONFIG_HOME": str(home / ".config"), "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8",
               "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1"}
        if header:                                   # as nyxus-session-start does: the shell of a window reads the header script
            env["GHOSTTY_BASH_RCFILE"] = str(HEADER)
        else:
            env["NYXUS_BANNER"] = "0"
        if os.path.exists("/dev/dri/renderD128"):
            env["WLR_RENDERER"] = "gles2"
        way = dict(env, WAYLAND_DISPLAY="wayland-0")
        log = open(home / "log", "wb")
        self.addCleanup(log.close)
        p = subprocess.Popen(["cage", "--", "ghostty", "--gtk-single-instance=false"], env=env, stdout=log, stderr=subprocess.STDOUT,
                             start_new_session=True)
        count = [0]

        def shot():
            count[0] += 1
            to = home / ("shot%d.png" % count[0])
            r = subprocess.run(["grim", str(to)], env=way, capture_output=True, text=True, timeout=20)
            if r.returncode != 0 or not to.exists():
                self.skipTest("no picture could be taken here: " + r.stderr[-200:])
            with Image.open(to) as im:
                return im.convert("RGB")
        try:
            end = time.monotonic() + 15
            while not (run / "wayland-0").exists() and time.monotonic() < end:
                time.sleep(0.1)
            if not (run / "wayland-0").exists():
                self.skipTest("no headless compositor could be started here")
            subprocess.run(["wlr-randr", "--output", "HEADLESS-1", "--custom-mode", "920x656"], env=way, capture_output=True, timeout=20)
            time.sleep(4.5)
            if "loaded custom shader" not in (home / "log").read_text(errors="replace"):
                self.skipTest("this Ghostty did not load a custom shader (no GPU for it here?)")
            kids = subprocess.run(["pgrep", "-x", "-s", str(p.pid), "ghostty"], capture_output=True, text=True).stdout.split()
            self.assertEqual(len(kids), 1, "one Ghostty in the session this test started")
            yield types.SimpleNamespace(home=home, io=io, pid=int(kids[0]), shot=shot)
        finally:
            try:
                os.killpg(p.pid, signal.SIGTERM)
            except OSError:
                pass
            p.wait(timeout=20)

    @contextlib.contextmanager
    def written_in(self, settings, own=""):
        """An open window whose shell prints what `write` is given, and `apply`, which is what the Settings page does. The
        engine may reload terminals here, and it is told of ONE: the Ghostty of this test, never those of the desktop."""
        with self.window("cursor-style-blink = false\n", "PS1=''\nPROMPT_COMMAND=()\nmkfifo ~/say\n"
                         "while :; do IFS= read -r f < ~/say && printf '\\e[H\\e[2J\\e[3J' && cat \"$f\"; done\n",
                         settings=settings, own=own) as w:
            n = [0]

            def write(text):
                n[0] += 1
                f = w.home / ("text%d" % n[0])
                f.write_text(text, encoding="utf-8")
                subprocess.run(["timeout", "5", "bash", "-c", 'echo "$1" > "$2"', "-", str(f), str(w.home / "say")], check=True)
                time.sleep(0.7)

            def apply(s):
                w.io.running_terminals = lambda: [w.pid]
                quiet = os.environ.pop("NYXUS_TERM_NO_RELOAD")
                try:
                    r = w.io.apply_settings(s)
                finally:
                    os.environ["NYXUS_TERM_NO_RELOAD"] = quiet
                time.sleep(2.0)
                return r
            w.write, w.apply = write, apply
            yield w

    BAND = (0, 0, 920, 160)

    def differs(self, a, b):
        """How many pixels of the band differ between two pictures by more than a shade."""
        d = ImageChops.difference(a.crop(self.BAND), b.crop(self.BAND)).convert("L").point(lambda v: 255 if v > 12 else 0)
        return d.histogram()[255]

    def name_there(self, im):
        """White pixels where the name stands in the band."""
        r, g, b = im.crop((251, 16, 691, 142)).split()
        return sum(ImageChops.darker(ImageChops.darker(r, g), b).histogram()[201:])

    def swirl_there(self, im):
        """Pixels of the band that are clearly redder than blue: the swirl's dots and the line under the name."""
        r, _, b = im.crop(self.BAND).split()
        return sum(ImageChops.subtract(r, b).histogram()[41:])

    LIST = "".join("drwxr-xr-x %3d nobody nobody %5d Dec 28 02:%02d a-name-in-a-listing-%d\n" % (n, n * 37, n, n) for n in range(24))
    # what may stand in the first lines of a window, as sparse and as faint as it comes. \\e[?25l hides the cursor: the
    # text alone has to be seen
    FIRST_LINES = {
        "a listing": "\x1b[?25l" + LIST,
        "one short line": "\x1b[?25l$ ls",
        "a prompt of one sign": "\x1b[?25l$",
        "a full stop": "\x1b[?25l.",
        "the cursor alone": "\x1b[?25h",
        "grey, wine and violet": "\x1b[?25l\x1b[90m# a comment\x1b[0m\n\n\x1b[34mfolder\x1b[0m\n",
        "the seventh line only": "\x1b[?25l\n\n\n\n\n\nhere",
        "a line in the middle": "\x1b[?25l\n\n\x1b[34Gin the middle of it\n",
        "a table from column 30": "\x1b[?25l" + "".join("\x1b[31Grow %d of a table\n" % n for n in range(9)),
        "a program's own page": "\x1b[?25l\x1b[7m  GNU nano 8.6            New Buffer            \x1b[0m\n\nsome text\n",
    }

    def test_an_open_window_never_gets_the_header_over_its_text(self):
        """The verifier's finding on cycle 2, step by step: a terminal is open with the header at the start; Settings >
        Header > Pinned at the top leaves it alone; the NEXT change (opacity) makes it read its settings again, so it has
        the pinned scene without the room for it. Its first lines must look as they do with no scene at all."""
        base = {"term_scene": "still", "term_header": "start"}
        with self.written_in(base) as w:
            w.write(self.FIRST_LINES["a listing"])
            before = w.shot()
            r = w.apply(dict(base, term_header="pinned"))
            self.assertEqual((r["changed"], r["waits"], r["reloaded"]), (True, True, 0))
            self.assertEqual(self.differs(before, w.shot()), 0, "left alone")
            r = w.apply(dict(base, term_header="pinned", term_opacity=95))
            self.assertEqual((r["changed"], r["waits"], r["reloaded"]), (True, False, 1), "this change is for the open ones too")
            seen = {}
            w.write("\x1b[?25l")
            self.assertGreater(self.name_there(w.shot()), 12000, "the window does have the pinned scene now: nothing is written, so it shows")
            for what, text in self.FIRST_LINES.items():
                w.write(text)
                seen[what] = w.shot()
            # the same window and the same words with no scene: out of the band (left alone), then one more change
            self.assertTrue(w.apply({"term_scene": "off", "term_opacity": 95})["waits"])
            self.assertEqual(w.apply({"term_scene": "off", "term_opacity": 95, "term_font_size": 12, "term_scrollback": 9000})["reloaded"], 1)
            for what, text in self.FIRST_LINES.items():
                w.write(text)
                with self.subTest(what):
                    self.assertEqual(self.differs(seen[what], w.shot()), 0, "the first lines are the terminal's own, pixel for pixel")

    def test_a_window_with_a_padding_of_its_own(self):
        """A padding that is read after user.conf (own.conf, a file given at the start) wins over the band's room: such a
        window has the pinned scene and never the room for it, also when it is new."""
        with self.written_in({"term_scene": "still", "term_header": "pinned"}, own="window-padding-y = 10,8\n") as w:
            w.write("\x1b[?25l")
            im = w.shot()
            self.assertGreater(self.name_there(im), 12000)
            self.assertGreater(self.swirl_there(im), 300)
            w.write(self.FIRST_LINES["a listing"])
            im = w.shot()
            self.assertLess(self.name_there(im), 6000, "no name between the words")
            self.assertEqual(self.swirl_there(im), 0, "nor the swirl or the line")

    def test_a_reload_leaves_the_header_of_a_window_that_has_the_room(self):
        """The other side: a window opened with the header pinned keeps it, whatever is written under it."""
        s = {"term_scene": "still", "term_header": "pinned"}
        with self.written_in(s) as w:
            w.write("\x1b[?25l")
            empty = w.shot()
            self.assertGreater(self.name_there(empty), 12000)
            for text in (self.LIST * 3, "\u00c5\u1ebc\u0302\U0001f300\u2588\u2588\u2502" * 6 + "\n", self.FIRST_LINES["a program's own page"]):
                w.write(text)
                self.assertGreater(self.name_there(w.shot()), 12000, repr(text[:20]))
            self.assertEqual(w.apply(dict(s, term_opacity=95))["reloaded"], 1)
            w.write(self.LIST * 3)
            self.assertLess(self.differs(empty, w.shot()), 40, "the same band, a trace of the picture behind it aside")

    def test_the_header_stays_in_its_band_and_the_text_under_it(self):
        """Pinned, as Settings writes it: the name and the swirl stand in the band; forty lines of solid blocks have
        scrolled, and not one of them is in the band: the first line of text starts right under it."""
        blocks = "printf '\\342\\226\\210%.0s' $(seq 1 20)"
        im = self.picture("cursor-style-blink = false\n", "PS1=''\nfor i in $(seq 1 40); do %s; echo; done\n" % blocks,
                          settings={"term_scene": "still", "term_header": "pinned"}, header=True)
        W, H = im.size
        px = im.load()

        def white(x, y):
            return min(px[x, y]) > 200
        # the name: white, right of the swirl, in the band
        name = sum(1 for y in range(16, 142) for x in range(251, 691) if white(x, y))
        self.assertGreater(name, 12000, "the name stands in the band")
        # the swirl: coral to wine dots left of it, never white
        swirl = sum(1 for y in range(16, 125) for x in range(41, 222) if px[x, y][0] > 120 and px[x, y][0] > px[x, y][2] + 40)
        self.assertGreater(swirl, 300, "the swirl stands in the band")
        # the wine line under them
        self.assertTrue(any(px[300, y][0] > 60 and px[300, y][0] > 2 * px[300, y][1] for y in range(146, 157)), "the line under the name")
        # the text: twenty blocks from the left edge. Left of the name the band has no white of its own, so any there is text
        rows = [y for y in range(H) if sum(1 for x in range(21, 221) if white(x, y)) >= 150]
        self.assertTrue(rows, "the lines of blocks are in the picture")
        self.assertGreaterEqual(rows[0], 160, "no line of text in the band")
        self.assertLessEqual(rows[0], 166, "the text starts right under the band")
        self.assertGreater(len(rows), 300, "and fills the window under it")

    def test_the_scene_is_drawn_and_keeps_away_from_text(self):
        # lines of solid blocks: where they stand is found in the picture itself, whatever the size of a character is here.
        # The second one starts in the middle of the window, where the planet is.
        im = self.picture("custom-shader =\ncustom-shader = nyxus-scene-still.glsl\ncustom-shader-animation = false\ncursor-style-blink = false\n",
                          "PS1=''\nprintf '\\n\\n\\n'; printf '\\342\\226\\210%.0s' $(seq 1 24); printf '\\n\\n\\n\\n\\n\\n\\n\\n\\n\\n\\n\\n'; "
                          "printf '%40s' ''; printf '\\342\\226\\210%.0s' $(seq 1 12); printf '\\n\\n\\n\\n'\n")
        W, H = im.size
        px = im.load()

        def art(x, y):                       # a pixel of the scene: clearly red, as nothing of the terminal is here
            r_, g_, b_ = px[x, y]
            return r_ > 70 and r_ > g_ + 30 and r_ > b_ + 20

        def white(x, y):
            return min(px[x, y]) > 200

        total = sum(1 for y in range(0, H, 2) for x in range(0, W, 2) if art(x, y))
        self.assertGreater(total, 1500, "the scene is drawn")
        # the two lines of blocks: rows of the picture that are mostly white over the blocks' width
        rows = [y for y in range(H) if sum(1 for x in range(W) if white(x, y)) >= 80]
        self.assertTrue(rows, "the lines of blocks are in the picture")
        bands, start = [], rows[0]
        for a, b in zip(rows, rows[1:] + [None]):
            if b is None or b != a + 1:
                bands.append((start, a))
                start = b
        self.assertEqual(len(bands), 2, bands)
        for top, bottom in bands:
            xs = [x for x in range(W) if white(x, (top + bottom) // 2)]
            left, right, cell_h = min(xs), max(xs), bottom - top + 1
            cell_w = max(1, round((right - left + 1) / (24 if left < W // 4 else 12)))
            # nothing of the scene in the line itself, two characters to its left and right
            x0, x1 = max(0, left - 2 * cell_w), min(W - 1, right + 2 * cell_w)
            near = sum(1 for y in range(top, bottom + 1) for x in range(x0, x1 + 1) if art(x, y))
            self.assertEqual(near, 0, "the scene beside the text at rows %d..%d" % (top, bottom))
        # and where the second line stands there WOULD be scene: the same place two lines further up or down has some
        top, bottom = bands[1]
        xs = [x for x in range(W) if white(x, (top + bottom) // 2)]
        around = sum(1 for y in list(range(max(0, top - 4 * cell_h), top - 2 * cell_h)) + list(range(bottom + 2 * cell_h, min(H, bottom + 4 * cell_h)))
                     for x in range(min(xs), max(xs) + 1) if art(x, y))
        self.assertGreater(around, 40, "the line of blocks stands in the planet: the scene made room for it")


if __name__ == "__main__":
    unittest.main(verbosity=2)
