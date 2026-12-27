#!/usr/bin/env python3
"""T-0111, audit pack 8: D2 (who may copy the screen, which keyboards may type) and the F5 follow-up (alarms).

  D2  Rules      hypr/hyprland.conf as text: only programs under /usr, no interpreter, nothing that undoes an answer, and the
                 question about keyboards after every file it sources. USB, Bluetooth, on-screen and keyd keyboards are never asked about.
      Shipped    the shipped Hyprland 0.56.2 (opt/hyprland-0.56.2) reads the whole config without an error.
      Compositor the shipped rules in that same Hyprland, running for real: grim, wf-recorder, hyprpicker and quickshell copy
                 the screen without a question; anybody else is asked, once when the answer is remembered; a program's own keyboard
                 types nothing until it is allowed, except in Safe Mode. Broken sets of rules must fail the same way every time.
  F5  Missed     the real Reminders.qml in the Qt 6 engine: an alarm or timer that was due while nothing could ring says so.
      Rings      the real Sys.qml and Reminders.qml together: alarms and timers, missed ones too, are shown and heard through Do Not
                 Disturb and quiet hours, as the Settings text says; reminders wait. Without Sys.ringAlarm's door it must fail.
  Lint           Qt 6 qmllint on the two QML files.

Sealed: the compositor runs in bubblewrap inside `cage` on a headless backend, with an empty home, no session bus, no network and
no input device; only the render node is shared. Nothing here reaches the session, its screen or its keyboards. Without
bwrap, cage, gcc or a render node those tests are SKIPPED, and say so.

    python3 tests/test_hypr_permissions.py            exit 0 = PASS
"""
import concurrent.futures
import glob
import importlib.util
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
CONF = ROOT / "hypr/hyprland.conf"
HYPR = ROOT / "opt/hyprland-0.56.2"
QT6 = pathlib.Path("/usr/lib/qt6/bin")
SCREEN = ["/usr/bin/quickshell", "/usr/lib/xdg-desktop-portal-hyprland", "/usr/bin/grim", "/usr/bin/wf-recorder", "/usr/bin/hyprpicker"]
RULE = re.compile(r"^\s*permission\s*=\s*([^,]+?)\s*,\s*([a-z-]+)\s*,\s*([a-z]+)\s*$")


def code(text):
    """The lines Hyprland reads: (number, line) without comments and empty ones."""
    return [(n, line) for n, line in enumerate(text.split("\n"), 1) if line.strip() and not line.lstrip().startswith("#")]


def rules(text):
    """→ [(line number, pattern, type, mode)] in the order Hyprland tries them"""
    return [(n, *m.groups()) for n, line in code(text) for m in [RULE.match(line)] if m]


def decide(text, kind, name):
    """What Hyprland 0.56.2 answers: the first rule whose pattern matches the whole name. Without one it asks, but lets a keyboard type."""
    for _n, pattern, k, mode in rules(text):
        if k == kind and re.fullmatch(pattern, name):
            return mode
    return "allow" if kind == "keyboard" else "ask"


# ══ the text ══════════════════════════════════════════════════════════════════════════════════════════════════════════
class Rules(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.text = CONF.read_text(encoding="utf-8")
        cls.rules = rules(cls.text)

    def test_asking_is_switched_on_once(self):
        block = re.search(r"(?m)^ecosystem \{\n(.*?)^\}", self.text, re.S).group(1)
        self.assertRegex(block, r"(?m)^\s*enforce_permissions = true$")
        self.assertEqual(sum("enforce_permissions" in line for _n, line in code(self.text)), 1)
        for other in (ROOT / "hypr").rglob("*.conf"):
            if other != CONF:
                self.assertNotIn("enforce_permissions", other.read_text(encoding="utf-8"), other)

    def test_every_permission_line_is_understood(self):
        lines = [n for n, line in code(self.text) if re.match(r"\s*permission\b", line)]
        self.assertEqual([r[0] for r in self.rules], lines)

    def test_exactly_these_programs_may_copy_the_screen(self):
        self.assertEqual([(p, m) for _n, p, k, m in self.rules if k == "screencopy"], [(p, "allow") for p in SCREEN])

    def test_only_real_programs_under_usr(self):
        for _n, pattern, kind, mode in self.rules:
            if kind == "keyboard":
                continue
            self.assertRegex(pattern, r"^/usr/(bin|lib)/[a-z-]+$", "a plain absolute path: no pattern, no home folder, no /usr/local")
            self.assertNotRegex(pattern, r"/(python|bash|sh|zsh|fish|perl|ruby|node|lua|env|qml|java|gjs)[0-9.]*$", "allowing an interpreter allows every script")

    def test_who_is_asked(self):
        for path in SCREEN:
            self.assertEqual(decide(self.text, "screencopy", path), "allow")
        for path in ("/home/a/.local/bin/grim", "/tmp/grim", "/usr/local/bin/grim", "/usr/bin/grim2", "/usr/bin/python3.14", "/usr/bin/obs", "/home/a/usr/bin/grim"):
            self.assertEqual(decide(self.text, "screencopy", path), "ask", path)

    def test_no_rule_undoes_a_remembered_answer(self):
        # Hyprland adds the answer behind the rules of the config, so an `ask` that matches first would win every time (see Compositor)
        self.assertEqual([r for r in self.rules if r[2] != "keyboard" and r[3] == "ask"], [])

    def test_the_paths_exist_and_are_the_real_files(self):
        here = [p for p in SCREEN if os.path.exists(p)]
        if not here:
            self.skipTest("none of the programs is installed here")
        for p in here:
            self.assertEqual(os.path.realpath(p), p, "Hyprland compares the real file, not a link")
            self.assertEqual(os.stat(p).st_uid, 0, p)

    OURS = ("at-translated-set-2-keyboard", "nyxus-access-keys", "keyd-virtual-keyboard", "keyd-virtual-keyboard-1", "hl-virtual-keyboard-squeekboard", "hl-virtual-keyboard-fcitx5",
            "power-button", "power-button-1", "sleep-button", "video-bus", "video-bus-1", "gpio-keys", "dell-wmi-hotkeys", "hp-wmi-hotkeys", "intel-hid-events",
            "intel-hid-5-button-array", "acme-extra-buttons", "jbl-cinema-sb580-(avrcp)")
    PLUGGED_IN = ("logitech-usb-receiver", "logitech-usb-receiver-keyboard", "keychron-k2", "keychron-keychron-k2-1", "hid-keyboard-device", "magic-keyboard", "mx-keys-mini-keyboard",
                  "at-translated-set-2-keyboard-1", "usb-usb-keyboard", "usb-usb-keyboard-consumer-control", "bluetooth-3.0-keyboard", "qemu-qemu-usb-keyboard", "ydotoold-virtual-device")

    def test_every_real_keyboard_types_at_login(self):
        """PRP-0275: a USB or Bluetooth keyboard may be the only one, so no question that needs a mouse"""
        for name in self.OURS + self.PLUGGED_IN:
            self.assertEqual(decide(self.text, "keyboard", name), "allow", name)

    def test_a_program_with_its_own_keyboard_is_asked_about(self):
        for name in ("hl-virtual-keyboard-python3.14", "hl-virtual-keyboard-wtype", "hl-virtual-keyboard-", "hl-virtual-keyboard-squeekboard2", "hl-virtual-keyboard-fcitx5-1"):
            self.assertEqual(decide(self.text, "keyboard", name), "ask", name)

    def test_the_stricter_rule_from_the_comment(self):
        """It goes into conf.d/nyxus-machine.conf, so it is read before the last line. Nyxus's own keyboards must keep typing."""
        strict = [m.group(1) for m in re.finditer(r"(?m)^#     (permission = .*)$", self.text)]
        self.assertEqual(strict, ["permission = my-usb-keyboard.*, keyboard, allow", "permission = .*, keyboard, ask"])
        source = "source = ~/.config/hypr/conf.d/nyxus-machine.conf"
        self.assertEqual(self.text.count("\n" + source + "\n"), 1)
        text = self.text.replace("\n" + source + "\n", "\n" + "\n".join(strict) + "\n")
        for name in (*self.OURS, "my-usb-keyboard", "my-usb-keyboard-1"):
            self.assertEqual(decide(text, "keyboard", name), "allow", name)
        for name in (*self.PLUGGED_IN, "nyxus-access-keys-1", "my-power-button", "usb-(avrcp)-keyboard"):
            self.assertEqual(decide(text, "keyboard", name), "ask", name)

    def test_the_on_screen_keyboard_and_keyd_are_the_ones_nyxus_starts(self):
        tool = (ROOT / "bin/nyxus-accessibility").read_text(encoding="utf-8")
        self.assertRegex(tool, r"(?m)^\s*exec squeekboard$")
        self.assertRegex(tool, r"(?m)^\s*systemctl enable --now keyd\.service$")

    def test_the_name_of_the_access_keys_keyboard(self):
        name = re.search(r'^VIRT_NAME = b"([^"]+)"', (ROOT / "quickshell/scripts/nyxus_accesskeys.py").read_text(encoding="utf-8"), re.M).group(1)
        self.assertEqual(decide(self.text, "keyboard", name.lower().replace(" ", "-")), "allow", "Hyprland's own spelling: lower case, dashes")

    def test_the_question_comes_last(self):
        self.assertEqual([r[1:] for r in self.rules if r[3] != "allow"], [("hl-virtual-keyboard-.*", "keyboard", "ask")])
        self.assertEqual(self.rules[-1][3], "ask")
        last_source = max(n for n, line in code(self.text) if re.match(r"\s*source\s*=", line))
        self.assertGreater(self.rules[-1][0], last_source, "an allow rule in conf.d/nyxus-machine.conf has to come before it")

    def test_but_not_in_safe_mode(self):
        lines = self.text.split("\n")
        n = self.rules[-1][0]
        self.assertEqual((lines[n - 2], lines[n]), ("# hyprlang if !NYXUS_SAFE_MODE", "# hyprlang endif"))

    def test_the_other_files_add_no_rules(self):
        for other in (ROOT / "hypr").rglob("*.conf"):
            if other != CONF:
                self.assertEqual(rules(other.read_text(encoding="utf-8")), [], other)


# ══ the shipped Hyprland ══════════════════════════════════════════════════════════════════════════════════════════════
def bwrap(home, run, tail, env, extra=()):
    """The sealed box: nothing of this session in it. → the command line"""
    return ["bwrap", "--unshare-all", "--die-with-parent", "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64", "--symlink", "usr/bin", "/bin",
            "--ro-bind", "/etc", "/etc", "--proc", "/proc", "--dev", "/dev", "--ro-bind", "/sys", "/sys", "--tmpfs", "/run", "--tmpfs", "/home", "--tmpfs", "/tmp", "--ro-bind", str(HYPR), "/opt/h",
            "--bind", str(home), "/tmp/h", "--bind", str(run), "/tmp/run", *extra, "--clearenv",
            *[x for k, v in {"HOME": "/tmp/h", "XDG_RUNTIME_DIR": "/tmp/run", "LANG": "C.UTF-8", **env}.items() for x in ("--setenv", k, v)], *tail]


def can_seal():
    if not shutil.which("bwrap"):
        return "bwrap is not installed"
    if not (HYPR / "bin/Hyprland").exists():
        return "opt/hyprland-0.56.2 is not in this tree"
    r = subprocess.run(["bwrap", "--unshare-all", "--ro-bind", "/", "/", "true"], capture_output=True, text=True, timeout=20)
    return "" if r.returncode == 0 else "bwrap cannot make a sandbox here: " + r.stderr.strip()[:200]


class Shipped(unittest.TestCase):
    def test_the_whole_config_is_read_without_an_error(self):
        why = can_seal()
        if why:
            self.skipTest(why)
        t = pathlib.Path(tempfile.mkdtemp(prefix="nyx-t0111-"))
        self.addCleanup(shutil.rmtree, t, True)
        (t / "run").mkdir(mode=0o700)
        shutil.copytree(ROOT / "hypr", t / "home/.config/hypr")

        def verify():
            r = subprocess.run(bwrap(t / "home", t / "run", ["/opt/h/bin/Hyprland", "--verify-config", "-c", "/tmp/h/.config/hypr/hyprland.conf"], {"PATH": "/usr/bin", "LD_LIBRARY_PATH": "/opt/h/lib"}),
                               capture_output=True, text=True, timeout=60)
            return r.returncode, r.stdout + r.stderr
        rc, out = verify()
        self.assertEqual((rc, "config ok" in out), (0, True), out[-2500:])
        # and it would have said so
        with open(t / "home/.config/hypr/hyprland.conf", "a") as f:
            f.write("permission = /usr/bin/grim, screencoppy, allow\n")
        rc, out = verify()
        self.assertFalse(rc == 0 and "config ok" in out, "a wrong rule goes unnoticed: " + out[-800:])


# Runs INSIDE the box, next to the compositor. Prints one JSON object.
INSIDE = r'''
import glob, json, mmap, os, shutil, socket, struct, subprocess, sys, time
T = "/tmp/h/"
res = {}
def questions():
    try: return open(T + "asked").read().split("\n")[:-1]
    except OSError: return []
class Client:
    """A Wayland client in a few lines: enough for one virtual keyboard or mouse."""
    def __init__(self):
        self.s = socket.socket(socket.AF_UNIX); self.s.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"])); self.s.settimeout(4); self.n = 1; self.globals = {}
    def new(self): self.n += 1; return self.n
    def send(self, obj, op, data=b"", fds=()):
        m = struct.pack("=IHH", obj, op, 8 + len(data)) + data
        self.s.sendmsg([m], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, struct.pack("i" * len(fds), *fds))] if fds else [])
    def exact(self, n):
        b = b""
        while len(b) < n:
            c = self.s.recv(n - len(b))
            if not c: raise EOFError("the compositor closed the connection")
            b += c
        return b
    def sync(self):
        cb = self.new(); self.send(1, 0, struct.pack("=I", cb))
        while True:
            obj, op, size = struct.unpack("=IHH", self.exact(8)); d = self.exact(size - 8)
            if obj == cb: return
            if obj == 1 and op == 0: raise RuntimeError("protocol error %r" % d)
            if obj == getattr(self, "reg", 0) and op == 0:
                name, n = struct.unpack("=II", d[:8]); self.globals[d[8:8 + n - 1].decode()] = name
    def bind(self, iface):
        i = self.new(); b = iface.encode() + b"\0"; b += b"\0" * (-len(b) % 4)
        self.send(self.reg, 0, struct.pack("=II", self.globals[iface], len(iface) + 1) + b + struct.pack("=II", 1, i)); return i
    def look(self): self.reg = self.new(); self.send(1, 1, struct.pack("=I", self.reg)); self.sync()
    def mouse(self):
        self.look(); self.send(self.bind("zwlr_virtual_pointer_manager_v1"), 0, struct.pack("=II", self.bind("wl_seat"), self.new())); self.sync()
    def keyboard(self):
        self.look(); seat, mgr = self.bind("wl_seat"), self.bind("zwp_virtual_keyboard_manager_v1")
        self.k = self.new(); self.send(mgr, 0, struct.pack("=II", seat, self.k))
        m = (b'xkb_keymap { xkb_keycodes { minimum = 8; maximum = 255; <AC01> = 38; }; xkb_types { include "complete" }; '
             b'xkb_compat { include "complete" }; xkb_symbols { key <AC01> { [ a, A ] }; }; };\0')
        fd = os.memfd_create("k"); os.write(fd, m); self.send(self.k, 0, struct.pack("=II", 1, len(m)), [fd]); self.sync()
    def press(self):
        for state in (1, 0): self.send(self.k, 1, struct.pack("=III", 1, 30, state))
        self.sync()
if sys.argv[1:] == ["type"]:            # started as another program: one keyboard, one key press for every line that comes in
    c = Client(); c.keyboard(); print("ready", flush=True)
    for _ in sys.stdin: c.press(); print("pressed", flush=True)
    sys.exit()
os.environ["LD_LIBRARY_PATH"] = "/opt/h/lib"
parent = os.environ["WAYLAND_DISPLAY"]
log = open(T + "hypr.log", "w")
hypr = subprocess.Popen(["/opt/h/bin/Hyprland", "-c", T + "test.conf"], stdout=log, stderr=log)
def wait(f, secs=12):
    end = time.time() + secs
    while time.time() < end:
        v = f()
        if v: return v
        time.sleep(0.05)
    return f()
sig = wait(lambda: glob.glob("/tmp/run/hypr/*/.socket.sock"))
os.environ["HYPRLAND_INSTANCE_SIGNATURE"] = os.path.basename(os.path.dirname(sig[0])) if sig else ""
disp = wait(lambda: [os.path.basename(p) for p in glob.glob("/tmp/run/wayland-*") if not p.endswith(".lock") and os.path.basename(p) != parent])
def ctl(*a): return subprocess.run(["/opt/h/bin/hyprctl", *a], capture_output=True, text=True, timeout=10).stdout
wait(lambda: "ok" in ctl("output", "create", "headless", "T1")); wait(lambda: "Monitor T1" in ctl("monitors"))
os.environ["WAYLAND_DISPLAY"] = disp[0]; env = {k: v for k, v in os.environ.items() if k != "LD_LIBRARY_PATH"}
res["on"] = ctl("getoption", "ecosystem:enforce_permissions").split("\n")[0]; res["errors"] = ctl("configerrors").strip()
def run(cmd, secs):
    before = len(questions())
    p = subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    try: out = p.communicate(timeout=secs)[0]
    except subprocess.TimeoutExpired: p.terminate(); out = p.communicate(timeout=5)[0]
    return {"rc": p.returncode, "asked": len(questions()) - before, "out": out[-600:]}
def shows(f):
    """Which part of a .ppm picture is the colour of our screen, 0 to 1; -1 = no picture"""
    try: d = open(f, "rb").read()
    except OSError: return -1
    return round(d.count(b"\x20\xc0\x60") * 3 / max(1, len(d)), 2)
held = []
def apart():                            # Hyprland remembers an answer by the address of the connection: keep the old addresses in use
    for _ in range(5): held.append(Client())
os.makedirs(T + "x"); shutil.copy("/usr/bin/grim", T + "x/spy")
res["grim"] = run(["grim", "-t", "ppm", "-o", "T1", T + "grim.ppm"], 6); res["grim"]["screen"] = shows(T + "grim.ppm"); apart()
open(T + "s.qml", "w").write("""import QtQuick
import Quickshell
import Quickshell.Wayland
PanelWindow { implicitWidth: 64; implicitHeight: 64
    ScreencopyView { anchors.fill: parent; captureSource: Quickshell.screens[0]; onHasContentChanged: if (hasContent) { console.log("COPIED"); Qt.quit(); } } }
""")
held.append(Client()); held[-1].mouse()      # hyprpicker does not start without one
jobs = {"wf-recorder": ["wf-recorder", "-o", "T1", "-c", "libx264", "-f", T + "r.mkv"], "hyprpicker": ["hyprpicker"], "quickshell": ["quickshell", "-p", T + "s.qml"]}
for name in jobs:
    if shutil.which(name): res[name] = run(jobs[name], 3.0); apart()
res["spy"] = []
for i in range(3):
    f = T + "spy%d.ppm" % i
    res["spy"].append(run([T + "x/spy", "-t", "ppm", "-o", "T1", f], 5)); res["spy"][-1]["screen"] = shows(f); apart()
py = os.path.realpath(sys.executable)
def typed(): return open(T + "typed").read().count("x") if os.path.exists(T + "typed") else 0
for name in ("fcitx5", "squeekboard", "rogue"):
    exe = T + "x/" + name; shutil.copy(py, exe); q0, t0 = len(questions()), typed()
    p = subprocess.Popen([exe, __file__, "type"], env={**env, "PYTHONHOME": "/usr"}, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    def press(): p.stdin.write("\n"); p.stdin.flush(); p.stdout.readline(); time.sleep(0.25)
    ready = p.stdout.readline().strip(); press(); first = typed() - t0
    wait(lambda: os.path.exists(T + "answered-" + name), 2.5); time.sleep(0.2); press()
    res[name] = {"ready": ready, "asked": len(questions()) - q0, "at once": first, "after the answer": typed() - t0 - first}
    p.stdin.close(); p.wait(5)
res["questions"] = questions(); res["alive"] = hypr.poll() is None
if hypr.poll() is None: hypr.terminate()
else: res["log"] = open(T + "hypr.log").read()[-2500:]
print("RESULT " + json.dumps(res), file=open(T + "result", "w"))
'''
DIALOG = r'''#!/usr/bin/bash
# stands in for hyprland-dialog: writes the question down and gives the answer of this run
echo "$*" | tr '\n' ' ' >> /tmp/h/asked; echo >> /tmp/h/asked
sleep 0.8
case "$ANSWER,$*" in Deny*) echo Deny ;; *"Allow and remember"*) echo "Allow and remember" ;; *) echo Allow ;; esac
case "$*" in *keyboard*) touch /tmp/h/answered-rogue ;; esac
'''
# cage's wlroots offers xdg_wm_base 5; Hyprland 0.56.2 as a client wants 6
SHIM = r'''#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
void *wlr_xdg_shell_create(void *d, uint32_t v) { void *(*f)(void *, uint32_t) = (void *(*)(void *, uint32_t))dlsym(RTLD_NEXT, "wlr_xdg_shell_create"); return f(d, v < 6 ? 6 : v); }
'''


def render_node():
    nodes = sorted(glob.glob("/dev/dri/renderD*"))
    vendor = lambda n: pathlib.Path("/sys/class/drm", os.path.basename(n), "device/vendor")      # noqa: E731
    nodes.sort(key=lambda n: vendor(n).exists() and vendor(n).read_text().strip() == "0x10de")     # NVIDIA needs more than its node
    return next((n for n in nodes if os.access(n, os.R_OK | os.W_OK)), "")


class Compositor(unittest.TestCase):
    """One Hyprland for each set of rules, all at the same time."""

    @classmethod
    def setUpClass(cls):
        why = can_seal() or next((p + " is not installed" for p in ("cage", "gcc", "grim") if not shutil.which(p)), "") or ("" if render_node() else "no render node that can be opened")
        if why:
            raise unittest.SkipTest(why)
        cls.t = pathlib.Path(tempfile.mkdtemp(prefix="nyx-t0111-"))
        cls.addClassCleanup(shutil.rmtree, cls.t, True)
        (cls.t / "shim.c").write_text(SHIM)
        subprocess.run(["gcc", "-shared", "-fPIC", "-o", cls.t / "shim.so", cls.t / "shim.c"], check=True, timeout=60)
        text = CONF.read_text(encoding="utf-8")
        eco = re.search(r"(?m)^ecosystem \{\n.*?^\}\n", text, re.S).group(0)
        gated = re.findall(r"(?m)^# hyprlang if [^\n]*\npermission = [^\n]*\n# hyprlang endif$|^permission = [^\n]*$", text)       # with the Safe Mode marks around them
        lines = [line for part in gated for line in part.split("\n")]
        assert [line for _n, line in code("\n".join(lines))] == [line for _n, line in code(text) if RULE.match(line)]
        runs = {"allow": ("Allow", lines), "deny": ("Deny", lines), "none": ("Allow", []), "forgets": ("Allow", [*lines, "permission = .*, screencopy, ask"]), "safe": ("Deny", lines),
                "plugged": ("Deny", [line.replace("hl-virtual-keyboard-.*", "another-name") for line in lines])}
        with concurrent.futures.ThreadPoolExecutor(len(runs)) as pool:
            cls.res = dict(zip(runs, pool.map(lambda k: cls.run_one(k, eco, *runs[k]), runs)))

    @classmethod
    def run_one(cls, name, eco, answer, lines):
        home, run = cls.t / name / "h", cls.t / name / "run"
        (home / "bin").mkdir(parents=True)
        run.mkdir(mode=0o700)
        (home / "test.conf").write_text(eco + "misc {\n disable_hyprland_logo = true\n force_default_wallpaper = 0\n background_color = rgb(20c060)\n}\nbind = , A, exec, echo x >> /tmp/h/typed\n" + "\n".join(lines) + "\n")
        (home / "inside.py").write_text(INSIDE)
        (home / "bin/hyprland-dialog").write_text(DIALOG)
        (home / "bin/hyprland-dialog").chmod(0o755)
        shutil.copy(cls.t / "shim.so", home / "shim.so")
        node = render_node()
        env = {"PATH": "/tmp/h/bin:/usr/bin", "ANSWER": answer, "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "gles2", "WLR_RENDER_DRM_DEVICE": node, "LD_PRELOAD": "/tmp/h/shim.so",
               **({"NYXUS_SAFE_MODE": "1"} if name == "safe" else {})}
        cmd = bwrap(home, run, ["/usr/bin/cage", "--", "/usr/bin/env", "-u", "LD_PRELOAD", "/usr/bin/python3", "/tmp/h/inside.py"], env, ["--dev-bind", node, node])
        r = subprocess.run(["timeout", "-k", "3", "75", *cmd], capture_output=True, text=True)
        done = home / "result"
        return json.loads(done.read_text().split("RESULT ", 1)[1]) if done.exists() else {"broken": (r.stdout + r.stderr)[-3000:]}

    def setUp(self):
        for name, r in self.res.items():
            self.assertNotIn("broken", r, name)
            self.assertEqual((r["on"], r["errors"], r["alive"]), ("int: 1", "", True), (name, r))

    def test_nyxus_own_tools_are_not_asked_about(self):
        for name in ("allow", "deny"):
            r = self.res[name]
            self.assertEqual((r["grim"]["rc"], r["grim"]["asked"], r["grim"]["screen"] > 0.8), (0, 0, True), r["grim"])
            for tool in ("wf-recorder", "hyprpicker", "quickshell"):
                if tool in r:
                    self.assertEqual(r[tool]["asked"], 0, (tool, r[tool]))
            if "quickshell" in r:
                self.assertIn("COPIED", r["quickshell"]["out"])
            if "hyprpicker" in r:
                self.assertNotIn("CRITICAL", r["hyprpicker"]["out"])

    def test_and_without_the_rules_each_of_them_is(self):
        r = self.res["none"]
        for tool in ("grim", "wf-recorder", "hyprpicker", "quickshell"):
            if tool in r:
                self.assertEqual(r[tool]["asked"], 1, (tool, r[tool]))

    def test_anybody_else_is_asked_once(self):
        spy = self.res["allow"]["spy"]
        self.assertEqual([(s["rc"], s["asked"], s["screen"] > 0.8) for s in spy], [(0, 1, True), (0, 0, True), (0, 0, True)], spy)
        self.assertTrue(any("<b>spy</b> is trying to capture your screen" in q for q in self.res["allow"]["questions"]))

    def test_no_means_nothing_of_the_screen(self):
        # Hyprland does not send an error: the program gets a picture without the screen in it
        for s in self.res["deny"]["spy"]:
            self.assertLessEqual(s["screen"], 0, s)

    def test_why_there_is_no_ask_rule_for_the_rest(self):
        self.assertEqual([s["asked"] for s in self.res["forgets"]["spy"]], [1, 1, 1], "`.*, screencopy, ask` forgets the answer: if this changes, the comment in hyprland.conf is out of date")

    def test_the_input_method_and_the_on_screen_keyboard_type_at_once(self):
        for name in ("allow", "deny"):
            for program in ("fcitx5", "squeekboard"):
                self.assertEqual(self.res[name][program], {"ready": "ready", "asked": 0, "at once": 1, "after the answer": 1}, (name, program))

    def test_a_keyboard_no_rule_names_types_at_once(self):
        # what a USB or Bluetooth keyboard is to Hyprland. The box has no real ones, so here the question is about another name instead
        self.assertEqual(self.res["plugged"]["rogue"], {"ready": "ready", "asked": 0, "at once": 1, "after the answer": 1})
        self.assertEqual([(s["asked"], s["screen"] <= 0) for s in self.res["plugged"]["spy"]][0], (1, True), "the screen is still asked about")

    def test_a_programs_own_keyboard_types_nothing_until_it_is_allowed(self):
        self.assertEqual(self.res["allow"]["rogue"], {"ready": "ready", "asked": 1, "at once": 0, "after the answer": 1})
        self.assertEqual(self.res["deny"]["rogue"], {"ready": "ready", "asked": 1, "at once": 0, "after the answer": 0})

    def test_safe_mode_never_blocks_a_keyboard_and_still_asks_about_the_screen(self):
        self.assertEqual(self.res["safe"]["rogue"], {"ready": "ready", "asked": 0, "at once": 1, "after the answer": 1})
        self.assertEqual([(s["asked"], s["screen"] <= 0) for s in self.res["safe"]["spy"]][0], (1, True))

    def test_and_without_the_last_rule_it_would(self):
        self.assertEqual(self.res["none"]["rogue"], {"ready": "ready", "asked": 0, "at once": 1, "after the answer": 1})


# ══ F5 follow-up: an alarm that was due while nothing could ring ══════════════════════════════════════════════════════
SYS = """QtObject {
    property var said: []
    function announce(label, body, app, sound, critical, isAlarm) { said = said.concat([{ label: label, body: body, alarm: isAlarm === true }]); }
    function stopAlarm() { }
}"""
MISSED = r"""import QtQuick
import QtTest
import Quickshell
import "../shell"

Item { TestCase {
    name: "F5"
    readonly property int hour: 3600000
    function init() { Reminders.items = []; Reminders.ringing = []; Sys.said = []; Quickshell.procs = []; }
    // one that was due `ago` ms ago and was set the day before
    function late(kind, ago, more) {
        Reminders.items = [Object.assign({ id: "m1", kind: kind, text: "Up", ts: Date.now() - ago, recur: "none", created: Date.now() - 23 * hour, since: Date.now() - 23 * hour }, more || {})];
        Reminders._fireDue();
    }
    function test_1_it_says_when_data() { return [{ tag: "alarm", label: "Missed alarm at " }, { tag: "timer", label: "Timer ended at " }]; }
    function test_1_it_says_when(d) {
        var at = Date.now() - 2 * hour; late(d.tag, 2 * hour);
        compare(Sys.said.length, 1); compare(Sys.said[0].label, d.label + Qt.formatTime(new Date(at), "HH:mm")); verify(Sys.said[0].alarm); compare(Reminders.ringing.length, 1);
        Reminders.dismiss("m1"); Reminders._fireDue(); compare(Sys.said.length, 1, "once");
    }
    function test_2_not_missed_data() { return [
        { tag: "more than a day ago", ago: 25 * hour, more: { since: Date.now() - 30 * hour } }, { tag: "switched on again since", ago: 2 * hour, more: { since: Date.now() - 60000 } },
        { tag: "it did ring", ago: 2 * hour, more: { lastFired: Date.now() - 2 * hour } }, { tag: "from an older version", ago: 2 * hour, more: { since: 0 } },
        { tag: "switched off", ago: 2 * hour, more: { done: true } }, { tag: "a reminder", kind: "reminder", ago: 2 * hour }]; }
    function test_2_not_missed(d) { late(d.kind || "alarm", d.ago, d.more); compare(Sys.said.length, 0); compare(Reminders.ringing.length, 0); }
    function test_3_a_few_minutes_late_is_just_the_alarm() { late("alarm", 300000); compare(Sys.said.length, 1); compare(Sys.said[0].label, "Alarm"); }
    function test_4_every_day_only_the_last_one() {
        late("alarm", 3 * 24 * hour + 2 * hour, { recur: "daily", since: Date.now() - 4 * 24 * hour, lastFired: Date.now() - 2 * 24 * hour - 2 * hour });
        compare(Sys.said.length, 1); verify(Sys.said[0].label.indexOf("Missed alarm at ") === 0); Reminders._fireDue(); compare(Sys.said.length, 1);
    }
    function test_5_switching_on_is_no_miss() {
        late("alarm", 2 * hour, { recur: "daily", done: true }); Reminders.toggleDone("m1"); Reminders._fireDue(); compare(Sys.said.length, 0);
    }
    function test_6_waking_up() {
        var w = function () { return Quickshell.procs.filter(function (p) { return p.command[0] === "gdbus"; }); };
        Reminders.items = [{ id: "m1", kind: "alarm", text: "Up", ts: Date.now() + 2 * hour, recur: "none", since: Date.now() }]; compare(w().length, 1); verify(w()[0].running, "it listens while something waits");
        var line = "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (%1,)";
        Reminders.items[0].ts = Date.now() - 1000; w()[0].stdout.read(line.arg("true")); compare(Sys.said.length, 0); w()[0].stdout.read(line.arg("false")); compare(Sys.said.length, 1);
        var p = w()[0]; Reminders.items = []; verify(!p.running, "and not when nothing does");
    }
} }
"""


class F5_Missed(unittest.TestCase):
    def qml(self, reminders):
        runner = QT6 / "qmltestrunner"
        if not runner.exists():
            self.skipTest("Qt 6 qmltestrunner is not installed")
        spec = importlib.util.spec_from_file_location("nyx_lock_power", ROOT / "tests/test_audit_pack_lock_power.py")      # its stand-ins for the Quickshell modules
        lp = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(lp)
        t = pathlib.Path(tempfile.mkdtemp(prefix="nyx-t0111-qml-"))
        self.addCleanup(shutil.rmtree, t, True)
        for mod, types in lp.MODULES.items():
            d = t / "imports" / mod.replace(".", "/")
            d.mkdir(parents=True, exist_ok=True)
            qmldir = ["module " + mod]
            for name, body in types.items():
                single, name = name.startswith("singleton "), name.split()[-1]
                (d / (name + ".qml")).write_text(("pragma Singleton\n" if single else "") + "import QtQuick\n" + ("" if name == "Quickshell" else "import Quickshell\n") + body + "\n")
                qmldir.append("%s%s 1.0 %s.qml" % ("singleton " if single else "", name, name))
            (d / "qmldir").write_text("\n".join(qmldir) + "\n")
        shell = t / "shell"
        shell.mkdir()
        singles = {**lp.SIBLINGS, "Sys": SYS, "Prefs": lp.SIBLINGS["Prefs"].replace("QtObject {", 'QtObject { property string timeFmt: "HH:mm";', 1)}
        for name, body in singles.items():
            (shell / (name + ".qml")).write_text("pragma Singleton\nimport QtQuick\n" + body + "\n")
        (shell / "Reminders.qml").write_text(reminders, encoding="utf-8")
        (shell / "qmldir").write_text("".join("singleton %s 1.0 %s.qml\n" % (n, n) for n in [*singles, "Reminders"]))
        (t / "tests").mkdir()
        (t / "tests/tst_it.qml").write_text(MISSED)
        env = {"PATH": "/nonexistent", "HOME": str(t), "XDG_RUNTIME_DIR": str(t), "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software", "QML_DISABLE_DISK_CACHE": "1", "LANG": "C.UTF-8"}
        r = subprocess.run([str(runner), "-import", str(t / "imports"), "-input", str(t / "tests")], env=env, capture_output=True, text=True, timeout=120)
        out = r.stdout + r.stderr
        return r.returncode, {m.group(2): m.group(1) for m in re.finditer(r"(?m)^(PASS|FAIL!)\s+: qmltestrunner::(\w+::\w+(?:\([^)]*\))?)", out)}, out

    def test_as_shipped(self):
        rc, res, out = self.qml((ROOT / "quickshell/Reminders.qml").read_text(encoding="utf-8"))
        self.assertEqual((rc, [k for k, v in res.items() if v != "PASS"]), (0, []), out[-4000:])
        self.assertEqual(sum(re.match(r"F5::test_", k) is not None for k in res), 12, res)
        self.assertNotRegex(out, "TypeError|ReferenceError")

    def test_without_the_look_back_it_is_dropped_without_a_word(self):
        text = (ROOT / "quickshell/Reminders.qml").read_text(encoding="utf-8")
        head = "function _missed(it, now) {\n"
        self.assertEqual(text.count(head), 1)
        _rc, res, out = self.qml(text.replace(head, head + "        return -1;\n"))
        failed = {k for k, v in res.items() if v == "FAIL!"}
        self.assertTrue({"F5::test_1_it_says_when(alarm)", "F5::test_1_it_says_when(timer)", "F5::test_4_every_day_only_the_last_one()"} <= failed, out[-3000:])

    def test_the_settings_say_so(self):
        page = (ROOT / "quickshell/SetPageNotifications.qml").read_text(encoding="utf-8")
        self.assertNotIn("Timers and reminders", page)
        self.assertIn("alarms and timers always ring", page)
        self.assertIn('writeQuiet("alarms_always"', page, "the switch for critical notifications stays")


RINGS = r"""import QtQuick
import QtTest
import Quickshell
import "../shell"

Item {
    SignalSpy { id: shown; target: Sys; signalName: "notified" }
    function rung() { return Quickshell.procs.some(function (p) { return p.command[3] === "alarm-sound" && p.running; }); }
    function chimes() { return Quickshell.calls.filter(function (c) { return c[0] === "nyxus-sound"; }).length; }
    TestCase {
        name: "Rings"
        readonly property int hour: 3600000
        function init() {
            Reminders.items = []; Reminders.ringing = []; Sys.stopAlarm(); SettingsStore.store = {}; Sys.dnd = false; Prefs.uiSounds = true; Prefs.uiSoundNotify = true;
            Quickshell.procs = []; Quickshell.calls = []; shown.clear();
        }
        // `alarms_always` is "Let urgent ones through": off, and the alarm has to come anyway
        function hush(how) {
            SettingsStore.setValue("notifications", { quiet_hours: how === "quiet hours", quiet_from: "00:00", quiet_to: "23:59", alarms_always: false });
            Sys.dnd = how === "do not disturb"; compare(Sys.holdToasts, true, how);
        }
        function due(kind, ago) {
            Reminders.items = [{ id: "m1", kind: kind, text: "Up", ts: Date.now() - ago, recur: "none", created: Date.now() - 23 * hour, since: Date.now() - 23 * hour }];
            Reminders._fireDue();
        }
        function test_1_it_rings_data() {
            var out = [];
            ["do not disturb", "quiet hours"].forEach(function (h) { ["alarm", "timer"].forEach(function (k) { [0, 2].forEach(function (late) {
                out.push({ tag: (late ? "missed " : "") + k + ", " + h, hold: h, kind: k, late: late * hour, label: (late ? { alarm: "Missed alarm at ", timer: "Timer ended at " } : { alarm: "Alarm", timer: "Timer" })[k] }); }); }); });
            return out;
        }
        function test_1_it_rings(d) {
            hush(d.hold); due(d.kind, d.late);
            compare(shown.count, 1, "the card"); compare(shown.signalArguments[0][0].indexOf(d.label), 0, shown.signalArguments[0][0]); verify(rung(), "the sound");
            Reminders.dismiss("m1"); verify(!rung(), "until it is answered");
        }
        function test_2_the_rest_waits_data() { return [{ tag: "do not disturb" }, { tag: "quiet hours" }]; }
        function test_2_the_rest_waits(d) { hush(d.tag); due("reminder", 0); compare(shown.count, 0); compare(chimes(), 0); verify(!rung()); }
        function test_3_and_is_heard_otherwise() { due("reminder", 0); compare(shown.count, 1); compare(chimes(), 1); verify(!rung()); }
    }
}
"""


class F5_Rings(unittest.TestCase):
    """VER-0252: "alarms and timers always ring" has to be true in this tree, not only written there."""

    def qml(self, change=lambda s: s):
        spec = importlib.util.spec_from_file_location("nyx_wave1_6", ROOT / "tests/test_audit_pack_wave1_6.py")      # it runs the real Sys.qml
        p6 = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(p6)
        lp = p6.lock_power()
        read = lambda f: (ROOT / "quickshell" / f).read_text(encoding="utf-8")      # noqa: E731
        copies = {f: read(f) for f in ("Reminders.qml", "HealthGate.js", "BtModel.js", "NotifyRules.js")}
        prefs = lp.SIBLINGS["Prefs"].replace("QtObject {", 'QtObject { property string timeFmt: "HH:mm";', 1)
        return p6.engine(self, lp.MODULES, {**lp.SIBLINGS, "Prefs": prefs}, {}, {"Sys.qml": change(read("Sys.qml")), **copies}, RINGS)

    def test_through_do_not_disturb_and_quiet_hours(self):
        rc, res, out = self.qml()
        self.assertEqual((rc, [k for k, v in res.items() if v != "PASS"]), (0, []), out[-4000:])
        self.assertEqual(sum(k.startswith("Rings::test_1_it_rings(") for k in res), 8, res)
        self.assertEqual(sum(k.startswith("Rings::test_") for k in res), 11, res)
        self.assertNotRegex(out, "TypeError|ReferenceError")

    def test_without_its_own_door_nothing_rings(self):
        def old(s):
            self.assertEqual(s.count("if (isAlarm === true) {"), 1)
            return s.replace("if (isAlarm === true) {", "if (false) {")
        _rc, res, out = self.qml(old)
        failed = {k for k, v in res.items() if v == "FAIL!"}
        self.assertEqual(failed, {k for k in res if k.startswith("Rings::test_1_it_rings(")}, out[-3000:])
        self.assertEqual(len(failed), 8, out[-3000:])


class Lint(unittest.TestCase):
    def test_qmllint(self):
        if not (QT6 / "qmllint").exists():
            self.skipTest("Qt 6 qmllint is not installed")
        r = subprocess.run([str(QT6 / "qmllint"), "-I", str(ROOT / "quickshell"), *[str(ROOT / "quickshell" / f) for f in ("Reminders.qml", "SetPageNotifications.qml")]], capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 0, (r.stdout + r.stderr)[-3000:])


if __name__ == "__main__":
    unittest.main(verbosity=2 if "-v" in sys.argv else 1)
