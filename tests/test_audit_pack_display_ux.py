#!/usr/bin/env python3
"""T-0097 (audit pack 5: screens, the way back, the screen reader, colour vision). Five findings, each one RUN, not read.

  B5   Settings > Display: a change nobody confirmed ALWAYS goes back: on Esc, when the page goes, when the whole shell
       is killed, when the time is up. Keep is the only thing that stops it.
  F1   Start and the Control Center open on the screen you are using, not on the one that was in use at sign-in (two
       screens, real Launcher.qml and SidePanel.qml), and outlive a screen that is unplugged.
  F2   a screen plugged into the graphics card a hybrid laptop leaves asleep gets one clear notice, not silence, and the
       next sign-in no longer calls it dark (VER-0220).
  F10  the screen reader is started again at sign-in (the real page writes the entry, the real `dex` starts it).
  F12  the colour filter is a correction, not a simulation: numbers taken from the shader the real script writes.

Sealed: own HOME, runtime folder and PATH stand-ins, no session or system bus, no real compositor, nothing on a screen.
A part whose program is missing (qs, cage, dex) says SKIP. NYXUS_T0097_ONLY=F12,B5 runs those parts alone.
"""
import json, math, os, pathlib, random, re, shutil, signal, socket, subprocess, sys, tempfile, threading, time
sys.dont_write_bytecode = True

repo = pathlib.Path(__file__).resolve().parent.parent
QS, BIN = repo / "quickshell", repo / "bin"
bad = 0
lock = threading.Lock()

class Part:
    """One part's results, kept together: the parts run side by side."""
    def __init__(self, name): self.name, self.out = name, []
    def ok(self, cond, msg):
        global bad
        self.out.append(("  ok   " if cond else "FAIL ") + msg)
        if not cond:
            with lock: bad += 1
        return bool(cond)
    def note(self, msg): self.out.append("  " + msg)

# scripts/run-tests.sh puts stand-ins that only print TRIPWIRE first on PATH; the sealed runs below need the real program.
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin"]:
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

def until(cond, secs, step=0.05):
    end = time.monotonic() + secs
    while True:
        v = cond()
        if v or time.monotonic() > end: return v
        time.sleep(step)

def stub(path, body):
    path.write_text("#!/bin/sh\n" + body + "\n"); path.chmod(0o755)

# Everything a page could reach on this machine is a stand-in that only writes down how it was called.
QUIET = ("gsettings orca notify-send systemctl loginctl nmcli rfkill bluetoothctl pactl wpctl pw-cli pw-dump brightnessctl nyxus-brightness "
         "playerctl udisksctl powerprofilesctl systemd-inhibit udevadm busctl dbus-send cliphist wl-copy wl-paste sudo pkexec wlsunset squeekboard "
         "nyxus-default-app nyxus-shader nyxus-icc-profile xdg-open").split()

class Seal:
    """A scratch HOME, runtime folder and PATH, removed at the end."""
    def __init__(self):
        self.w = pathlib.Path(tempfile.mkdtemp(prefix="n97-"))
        self.home, self.run, self.bin, self.calls = self.w / "h", self.w / "r", self.w / "bin", self.w / "calls"
        (self.home / ".config/nyxus").mkdir(parents=True); self.run.mkdir(mode=0o700); self.bin.mkdir(); self.calls.write_text("")
        (self.home / ".config/nyxus/settings.json").write_text('{"schema_version": 5}')
        for t in QUIET: self.stand(t)
        # a socket path ends at 107 characters and Quickshell's lies up to 45 below the runtime folder: in a deep TMPDIR that folder gets a short name
        self.fd = os.open(self.run, os.O_PATH)
        if len(str(self.run)) > 62: self.run = pathlib.Path("/proc/%d/fd/%d" % (os.getpid(), self.fd))
        self.env = {"PATH": "%s:/usr/bin:/bin" % self.bin, "HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.run), "LANG": "C.UTF-8", "USER": "tester",
                    "XDG_CONFIG_DIRS": str(self.w / "no-system-config"), "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software", "PYTHONDONTWRITEBYTECODE": "1",
                    "NYXUS_LOOK_SOCK": str(self.w / "no-look.sock"), "NYXUS_LOOK_FILE": str(self.w / "no-look/look"), "NYXUS_BIN_DIR": str(self.bin),
                    "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus"}
        self.kids = []
    def stand(self, tool, then="exit 0"):          # one line per call: seconds, name, words
        stub(self.bin / tool, 'printf "%%s %s %%s\\n" "$(date +%%s.%%N)" "$*" >> "%s"\n%s' % (tool, self.calls, then))
    def said(self, tool):                          # [(seconds, words)]
        return [(float(l.split(" ", 2)[0]), l.split(" ", 2)[2].strip()) for l in self.calls.read_text().splitlines()
                if len(l.split(" ", 2)) == 3 and l.split(" ", 2)[1] == tool]
    def shell(self, qml, edit=None, through=(), env=None):
        """Real qs on a copy of quickshell/ with `qml` as its root. `edit`: {file: [(old, new)]} for the copy."""
        tree = self.w / "qs"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", ".git", "*.bak*"))
        for f, pairs in (edit or {}).items():
            t = (tree / f).read_text(encoding="utf-8")
            for a, b in pairs:
                assert t.count(a) == 1, "%s: %r is there %d times" % (f, a, t.count(a))
                t = t.replace(a, b)
            (tree / f).write_text(t, encoding="utf-8")
        self.root = tree / "zz_t0097.qml"; self.root.write_text(qml, encoding="utf-8")
        self.logf = open(self.w / "log", "w")
        p = subprocess.Popen(list(through) + [real("qs"), "-p", str(self.root)], env=dict(self.env, **(env or {})), stdout=self.logf, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, start_new_session=True)
        self.kids.append(p); return p
    def log(self): return re.sub(r"\x1b\[[0-9;]*m", "", (self.w / "log").read_text(errors="replace")) if (self.w / "log").exists() else ""
    def rows(self): return {d["step"]: d for d in (json.loads(m) for m in re.findall(r"T97 (\{.*\})", self.log()))}
    def ipc(self, *a):
        r = subprocess.run([real("qs"), "-p", str(self.root), "ipc", "--any-display", "call", *a], env=self.env, capture_output=True, text=True, timeout=30)
        return (r.stdout + r.stderr).strip()
    def close(self):
        for p in self.kids:
            try: os.killpg(p.pid, signal.SIGTERM)
            except ProcessLookupError: pass
            try: p.wait(8)
            except subprocess.TimeoutExpired: os.killpg(p.pid, signal.SIGKILL); p.wait(5)
        os.close(self.fd); shutil.rmtree(self.w, ignore_errors=True)

HEAD = "import Quickshell\nimport Quickshell.Io\nimport QtQuick\nShellRoot {\n    id: root\n    function say(step, o) { o.step = step; console.log(\"T97 \" + JSON.stringify(o)); }\n"

# ══ F12 · colour vision ═════════════════════════════════════════════════════════════════════════════════════════════
MODES = ("protanopia", "deuteranopia", "tritanopia")
# what bin/nyxus-shader put on the whole screen before (91241c07), straight on sRGB numbers: the simulation's middle
# step, which belongs in cone space, and which leaves one of the three channels out
OLD = {"protanopia": ((0, 1.05118294, -.05116099), (0, 1, 0), (0, 0, 1)),
       "deuteranopia": ((1, 0, 0), (.9513092, 0, .04866992), (0, 0, 1)),
       "tritanopia": ((1, 0, 0), (0, 1, 0), (-.86744736, 1.86727089, 0))}
def mul(m, v): return tuple(sum(m[r][c] * v[c] for c in range(3)) for r in range(3))
def mat(a, b): return tuple(tuple(sum(a[r][k] * b[k][c] for k in range(3)) for c in range(3)) for r in range(3))
def det(m): return (m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]))
def lin(v): return tuple(x / 12.92 if x <= .04045 else ((x + .055) / 1.055) ** 2.4 for x in v)
def enc(v): return tuple(x * 12.92 if x <= .0031308 else 1.055 * x ** (1 / 2.4) - .055 for x in (min(1, max(0, x)) for x in v))
def lab(v):                                        # linear light -> CIE L*a*b* (D65)
    x, y, z = mul(((.4124564, .3575761, .1804375), (.2126729, .7151522, .0721750), (.0193339, .1191920, .9503041)), v)
    f = [t ** (1 / 3) if t > .008856 else 7.787 * t + 16 / 116 for t in (max(0, x) / .95047, max(0, y), max(0, z) / 1.08883)]
    return 116 * f[1] - 16, 500 * (f[0] - f[1]), 200 * (f[1] - f[2])
def dE(a, b): return math.dist(lab(a), lab(b))     # how different two colours look (about 2 = just seen)

def f12(P):
    s = Seal(); s.stand("hyprctl"); shader = s.home / ".config/hypr/shaders/nyxus-colour-vision.glsl"
    try:
        P.ok(subprocess.run(["bash", "-n", str(BIN / "nyxus-shader")]).returncode == 0, "bash -n bin/nyxus-shader")
        for mode in MODES:
            got = {}
            for sev in ("1.00", "0.70"):
                r = subprocess.run(["bash", str(BIN / "nyxus-shader"), "generate-colorblind", mode, sev], env=s.env, capture_output=True, text=True)
                src = shader.read_text() if r.returncode == 0 and shader.exists() else ""
                m = {n: tuple(zip(*[iter([float(x) for x in body.split(",")])] * 3)) for n, body in re.findall(r"mat3 (\w+)\s*=\s*mat3\(([^;]*?)\)\s*;", src, re.S)}
                got[sev] = {k: tuple(zip(*v)) for k, v in m.items()}      # GLSL lists columns; rows from here on
                if not P.ok(set(m) == {"rgb2lms", "lms2rgb", "dichromat", "shift"} and "const float severity = %s;" % sev in src, "%s %s: the script writes the shader (%s)" % (mode, sev, (r.stderr or "four matrices").strip()[:80])): return
            # Hyprland links it with a `#version 300 es` vertex shader: the version must be the first line and the same
            P.ok(src.startswith("#version 300 es\n") and not re.search(r"\b(varying|gl_FragColor|texture2D)\b", src) and re.search(r"\bin\s+vec2\s+v_texcoord;", src) and re.search(r"\bout\s+vec4\s+fragColor;", src),
                 "%s: written in the shader language version Hyprland links it with (the old one was not, and never loaded)" % mode)
            glslang = real("glslangValidator")
            if glslang:
                shutil.copy(shader, s.w / "c.frag"); r = subprocess.run([glslang, str(s.w / "c.frag")], capture_output=True, text=True)
                P.ok(r.returncode == 0, "%s: a GLSL compiler accepts it%s" % (mode, "" if r.returncode == 0 else ": " + r.stdout[:200]))
            m = got["1.00"]; one = ((1, 0, 0), (0, 1, 0), (0, 0, 1))
            near = lambda a, b, e: all(abs(a[i][j] - b[i][j]) < e for i in range(3) for j in range(3))
            see = mat(mat(m["lms2rgb"], m["dichromat"]), m["rgb2lms"])                      # what this eye is left with, in linear light
            lost = tuple(tuple(one[i][j] - see[i][j] for j in range(3)) for i in range(3))
            fix = lambda sev: tuple(tuple(one[i][j] + sev * mat(m["shift"], lost)[i][j] for j in range(3)) for i in range(3))
            full = fix(1.0)
            show = lambda v, sev=1.0: lin(enc(mul(fix(sev), v)))                             # as the screen shows it: clipped to its range
            eye = lambda v: tuple(max(0, x) for x in mul(see, v))
            P.ok(near(mat(m["rgb2lms"], m["lms2rgb"]), one, 2e-3), "%s: into cone space and back is the same colour" % mode)
            P.ok(near(mat(see, see), see, 5e-3) and abs(det(see)) < 1e-3, "%s: the simulation in it is a real one (seen twice = seen once; one of three dimensions is gone, det %.1e)" % (mode, det(see)))
            greys = [i / 16 for i in range(17)]
            P.ok(all(abs(a - g) < 1 / 255 for g in greys for a in enc(mul(full, lin((g, g, g))))), "%s: black, white and every grey stay as they are" % mode)
            P.ok(abs(det(full)) > .2 and abs(det(OLD[mode])) < 1e-9, "%s: no colour is thrown away (determinant %.2f; the old matrix had %.2f, a picture with a dimension missing)" % (mode, det(full), det(OLD[mode])))
            # the pairs people meet: status dots, graph lines, links. Told apart by this eye without and with the filter
            pairs = {"protanopia": (("red", (217, 26, 26)), ("green", (64, 107, 13))), "deuteranopia": (("red", (217, 26, 26)), ("green", (115, 128, 5))),
                     "tritanopia": (("blue", (25, 89, 217)), ("green", (13, 107, 102)))}[mode]
            a, b = (lin(tuple(x / 255 for x in c)) for _, c in pairs)
            before, after = dE(eye(a), eye(b)), dE(eye(show(a)), eye(show(b)))
            P.ok(after > before + 10 and after > 20, "%s: %s and %s come apart for this eye: difference %.1f without the filter, %.1f with it" % (mode, pairs[0][0], pairs[1][0], before, after))
            # and any two colours it cannot tell apart today (same pairs every run)
            rnd, conf = random.Random(97), []
            while len(conf) < 400:
                a = lin((rnd.random(), rnd.random(), rnd.random())); k = rnd.uniform(-1, 1)
                rows = see                                                                  # c: the direction this eye does not see
                c = max(((rows[i][1] * rows[j][2] - rows[i][2] * rows[j][1], rows[i][2] * rows[j][0] - rows[i][0] * rows[j][2], rows[i][0] * rows[j][1] - rows[i][1] * rows[j][0]) for i, j in ((0, 1), (0, 2), (1, 2))), key=lambda v: sum(x * x for x in v))
                size = max(abs(x) for x in c); b = tuple(a[i] + k * c[i] / size for i in range(3))
                if all(0 <= x <= 1 for x in b) and dE(a, b) > 25 and dE(eye(a), eye(b)) < 6: conf.append((a, b))
            for sev, least in ((1.0, 15), (.7, 12)):
                d = sorted(dE(eye(show(a, sev)), eye(show(b, sev))) for a, b in conf); still = sum(x < 6 for x in d) / len(d)
                P.ok(d[len(d) // 2] > least and still < .1, "%s at %d %%: of 400 pairs this eye mixes up, %.0f %% are still mixed up; the middle one is now %.1f apart" % (mode, sev * 100, still * 100, d[len(d) // 2]))
            # the collapse itself: colours that differ only in what the eye has lost came out of the old matrix as ONE colour
            rows = OLD[mode]; null = max(((rows[i][1] * rows[j][2] - rows[i][2] * rows[j][1], rows[i][2] * rows[j][0] - rows[i][0] * rows[j][2], rows[i][0] * rows[j][1] - rows[i][1] * rows[j][0]) for i, j in ((0, 1), (0, 2), (1, 2))), key=lambda v: sum(x * x for x in v))
            size = max(abs(x) for x in null); p, q = (tuple(.5 + sgn * .3 * x / size for x in null) for sgn in (1, -1))
            om, nm = math.dist(mul(OLD[mode], p), mul(OLD[mode], q)), math.dist(enc(mul(full, lin(p))), enc(mul(full, lin(q))))
            P.ok(om < 1e-6 and nm > .3, "%s: two clearly different colours the old matrix painted the same (%.3f apart) stay two (%.2f apart)" % (mode, om, nm))
        P.ok(s.said("hyprctl") == [], "writing the shader asks nothing of the compositor")
    finally: s.close()

# ══ B5 · the way back ═══════════════════════════════════════════════════════════════════════════════════════════════
MON = {"id": 0, "name": "eDP-1", "description": "", "make": "", "model": "", "serial": "", "width": 1920, "height": 1200, "refreshRate": 165.0, "x": 0, "y": 0, "activeWorkspace": {"id": 1, "name": "1"},
       "reserved": [0, 0, 0, 0], "scale": 1.0, "transform": 0, "focused": True, "dpmsStatus": True, "vrr": False, "disabled": False, "mirrorOf": "none", "availableModes": ["1920x1200@165.00Hz", "1920x1200@60.00Hz", "1280x800@60.00Hz"]}
OLDSPEC, NEWSPEC, NEWER = "eDP-1,1920x1200@165.00,0x0,1.000000", "eDP-1,1280x800@60.00,0x0,1.000000", "eDP-1,1920x1200@60.00,0x0,1.000000"
B5QML = HEAD + """
    FloatingWindow { id: win; visible: true; implicitWidth: 900; implicitHeight: 700
        Item { id: keys; anchors.fill: parent; focus: true
            Loader { id: ld; anchors.fill: parent; source: "SetPageDisplay.qml" } } }
    TestCase { id: tc; name: "t"; when: false }
    function find(o, text, d) { if (!o || d > 40) return null; if (o.text === text && o.clicked) return o; var k = o.children || []; for (var i = 0; i < k.length; i++) { var r = root.find(k[i], text, d + 1); if (r) return r; } return null; }
    IpcHandler { target: "t97"
        function ready(): string { var p = ld.item; return p && p.probed && p.monitors.length ? "yes" : "no"; }
        function change(spec: string): void { ld.item.applySpec(ld.item.monitors[0], spec); }
        function press(what: string): string { var b = root.find(ld.item, what, 0); if (!b) return "no button"; b.clicked(); return "pressed"; }
        function esc(): void { keys.forceActiveFocus(); tc.keyClick(Qt.Key_Escape); }
        function leave(): void { ld.setSource(""); }
        function asks(): string { var p = ld.item; return p ? p.pendingMonitor + "|" + p.countdown + "|" + p.slotDirty : "gone"; }
    }
}
"""
B5QML = B5QML.replace("import QtQuick\n", "import QtQuick\nimport QtTest\n", 1)

# the same, in the real Settings window with its own Esc (one level up), its navigation and its close button
SETQML = B5QML.replace(B5QML[B5QML.index("    FloatingWindow {"):B5QML.index("    TestCase {")], "    Settings { id: win }\n    function page() { return root.findPage(win.contentItem, 0); }\n"
    "    function findPage(o, d) { if (!o || d > 60) return null; if (o.applySpec && o.pendingMonitor !== undefined) return o; var k = o.children || []; for (var i = 0; i < k.length; i++) { var r = root.findPage(k[i], d + 1); if (r) return r; } return null; }\n"
).replace("ld.item", "root.page()").replace("keys.forceActiveFocus(); ", "").replace('ld.setSource("")', 'Bus.openSettings("network")').replace(
    "        function asks()", "        function go(key: string): void { Bus.openSettings(key); }\n        function shut(): void { Bus.settingsOpen = false; }\n        function at(): string { return win.currentKey; }\n        function asks()")

class Display:
    """The real page in a real qs; `hyprctl` and the savers are stand-ins that write down when they were called."""
    def __init__(self, secs=3, shot=None, qml=B5QML):
        s = self.s = Seal(); (s.w / "mon.json").write_text(json.dumps([MON]))
        s.stand("hyprctl", 'case "$*" in *monitors*) cat "%s/mon.json";; *version*) echo \'{"version":"0.56.2"}\';; esac' % s.w)
        s.stand("nyxus-monitor-save"); s.stand("nyxus-monitor-plan")
        if shot: shot(s)
        # fifteen seconds is the page's own number (checked below); the runs use a short one
        self.p = s.shell(qml, edit={"SetPageDisplay.qml": [("readonly property int confirmSecs: 15", "readonly property int confirmSecs: %d" % secs)]})
        if qml is SETQML: until(lambda: s.ipc("t97", "go", "display") == "" and s.ipc("t97", "ready") == "yes", 40, .5)
        self.up = until(lambda: s.ipc("t97", "ready") == "yes", 40, .3)
    def sets(self): return [(t, w.split("keyword monitor ", 1)[1]) for t, w in self.s.said("hyprctl") if "keyword monitor " in w]
    def change(self, spec): self.s.ipc("t97", "change", spec); return until(lambda: any(w == spec for _, w in self.sets()), 8)
    def back(self, secs): return until(lambda: self.sets() and self.sets()[-1][1] == OLDSPEC, secs)
    def tickets(self): return list(self.s.run.glob("nyxus-display-undo.*"))

def b5(P, which):
    d = Display(secs=60 if which in ("esc", "leave", "undo") else 3, shot={
        "noguard": lambda s: s.stand("setsid", "exit 1"),
        # a slow save: it ends when the test says so
        "keepleave": lambda s: s.stand("nyxus-monitor-save", 'for i in $(seq 200); do [ -e "%s/go" ] && break; sleep .05; done; : > "%s/saved"' % (s.w, s.w))}.get(which))
    s = d.s
    try:
        if not P.ok(d.up, "%s: the real Display page is up%s" % (which, "" if d.up else "\n" + s.log()[-1500:])): return
        if which == "noguard":
            s.ipc("t97", "change", NEWSPEC); time.sleep(1.5)
            P.ok(d.sets() == [] and s.ipc("t97", "asks").startswith("|"), "no guard process, no change: nothing is applied (%s)" % d.sets()); return
        P.ok(d.change(NEWSPEC), "%s: the new mode is applied" % which); t0 = time.time()
        P.ok(until(lambda: s.ipc("t97", "asks").startswith("eDP-1|"), 5) and s.ipc("t97", "asks").endswith("|true") and len(d.tickets()) == 1, "%s: the page asks, keeps Settings built, and the way back is armed" % which)
        if which == "esc":
            s.ipc("t97", "esc")
            P.ok(d.back(6) and time.time() - t0 < 20, "a real Esc key press on the page puts the old mode back at once (%s)" % d.sets())
            P.ok(until(lambda: s.ipc("t97", "asks").startswith("|"), 4), "and the page is still there, no longer asking")
        elif which == "leave":
            s.ipc("t97", "leave")
            P.ok(d.back(6) and time.time() - t0 < 20 and s.ipc("t97", "asks") == "gone", "the page is destroyed (another page, Esc in Settings): the old mode is back at once (%s)" % d.sets())
        elif which == "undo":
            P.ok(s.ipc("t97", "press", "Undo") == "pressed" and d.back(6), "the Undo button puts the old mode back")
        elif which == "killed":
            os.killpg(d.p.pid, signal.SIGKILL); d.p.wait(5)
            P.ok(len(d.sets()) == 1, "the whole shell is killed while it asks: the unread mode is still on (%s)" % d.sets())
            P.ok(d.back(10), "and the old mode comes back all the same, %.1f s after the change (asked for 3 s)" % (d.sets()[-1][0] - d.sets()[0][0]))
        elif which == "timeout":
            P.ok(d.back(10), "nobody answers: the old mode is back after %.1f s (asked for 3 s)" % (d.sets()[-1][0] - d.sets()[0][0]))
        elif which == "keep":
            P.ok(s.ipc("t97", "press", "Keep") == "pressed" and until(lambda: s.said("nyxus-monitor-save"), 6), "the Keep button saves the layout for the next sign-in")
        elif which == "keepleave":
            P.ok(s.ipc("t97", "press", "Keep") == "pressed" and until(lambda: s.said("nyxus-monitor-save"), 6), "Keep starts saving"); s.ipc("t97", "leave")
            P.ok(s.ipc("t97", "asks") == "gone" and not (s.w / "saved").exists(), "the page is left while it still saves"); (s.w / "go").write_text("")
            P.ok(until(lambda: (s.w / "saved").exists(), 6), "and the saving is finished all the same")
        elif which == "twice":
            time.sleep(1); P.ok(d.change(NEWER) and len(until(lambda: len(d.tickets()) == 1 and d.tickets(), 4) or []) == 1, "a second change while the first still asks: one way back is armed, not two")
            P.ok(d.back(10), "unanswered, it goes back past both to the last confirmed mode, not to the unconfirmed one (%s)" % [w for _, w in d.sets()])
        n = len(d.sets()); time.sleep(max(0, t0 + 6.5 - time.time()) if which in ("keep", "keepleave", "timeout", "killed", "twice") else 1)
        P.ok(len(d.sets()) == n and d.tickets() == [], "%s: that is the end of it: nothing more happens to the screen, no ticket is left" % which)
        if which.startswith("keep"): P.ok(d.sets()[-1][1] == NEWSPEC and len(s.said("nyxus-monitor-save")) == 1, "kept means kept: the new mode is still on after the time is up")
        else: P.ok(s.said("nyxus-monitor-save") == [], "%s: a mode nobody confirmed is never saved" % which)
    finally: s.close()

def b5settings(P):
    d = Display(secs=5, qml=SETQML); s = d.s; at = lambda: s.ipc("t97", "at")
    try:
        if not P.ok(d.up and at() == "display", "the real Settings window is open on Display%s" % ("" if d.up else "\n" + s.log()[-1500:])): return
        P.ok(d.change(NEWSPEC) and until(lambda: s.ipc("t97", "asks").startswith("eDP-1|"), 5), "a mode is changed there"); t0 = time.time(); s.ipc("t97", "esc")
        P.ok(d.back(3) and time.time() - t0 < 4 and at() == "display", "Esc puts the old mode back, and only that: Settings stays on Display (%s)" % at())
        s.ipc("t97", "esc"); P.ok(until(lambda: at() != "display", 4) == True, "with nothing to answer Esc goes one level up, as always")
        n = len(d.sets()); s.ipc("t97", "go", "display"); until(lambda: s.ipc("t97", "ready") == "yes", 10); d.change(NEWSPEC); t0 = time.time(); s.ipc("t97", "go", "network")
        P.ok(until(lambda: len(d.sets()) == n + 2 and d.sets()[-1][1] == OLDSPEC, 4) and at() == "network", "going to another page puts the old mode back at once (%s)" % at())
        n = len(d.sets()); s.ipc("t97", "go", "display"); until(lambda: s.ipc("t97", "ready") == "yes", 10); d.change(NEWSPEC); s.ipc("t97", "shut")
        P.ok(until(lambda: len(d.sets()) == n + 2 and d.sets()[-1][1] == OLDSPEC, 9), "closing the window changes nothing about it: the old mode is back when the time is up, %.1f s later (asked for 5 s)" % (d.sets()[-1][0] - d.sets()[-2][0]))
        time.sleep(2.5); P.ok(len(d.sets()) == n + 2 and d.tickets() == [] and s.said("nyxus-monitor-save") == [], "once each time, and nothing was saved")
    finally: s.close()

def b5page(P):
    src = (QS / "SetPageDisplay.qml").read_text(encoding="utf-8")
    P.ok("readonly property int confirmSecs: 15" in src and src.count("actor.command =") == 1 and re.search(r"if \(code !== 0\)\s*return;[^\n]*\n(?:.*\n){1,9}?\s*actor\.command = ", src),
         "the page asks for fifteen seconds, and its one place that changes the screen comes after the guard is armed")

# ══ F10 · the screen reader at sign-in ══════════════════════════════════════════════════════════════════════════════
F10QML = HEAD + """
    SetPageAccess { id: page }
    IpcHandler { target: "t97"
        function ready(): string { return page.probed ? "yes" : "no"; }
        function reader(on: bool): void { page.setOrca(on); }
        function note(): string { return page.lastNote; }
    }
}
"""
def f10(P):
    s = Seal(); s.stand("hyprctl"); s.stand("pgrep", "exit 1"); s.stand("pkill")
    entry, flag = s.home / ".config/autostart/nyxus-screen-reader.desktop", s.home / ".config/nyxus/screen-reader-on"
    dex = real("dex")
    def signin():                                  # what hypr/hyprland.conf runs at every sign-in, with this HOME's entries only
        s.calls.write_text("")
        r = subprocess.run([dex, "--autostart", "--environment", "Hyprland"], env=s.env, capture_output=True, text=True, timeout=30)
        until(lambda: s.said("orca"), 1.5); return [w for _, w in s.said("orca")], r.stderr.strip()
    try:
        s.shell(F10QML)
        if not P.ok(until(lambda: s.ipc("t97", "ready") == "yes", 40, .3), "the real Accessibility page is up"): P.note(s.log()[-1500:]); return
        s.ipc("t97", "reader", "true")
        P.ok(until(lambda: entry.exists() and flag.exists() and s.said("orca"), 8), "Screen reader on: Orca starts now, and the flag and the sign-in entry are written (%s)" % s.ipc("t97", "note"))
        P.ok("exec-once = dex --autostart --environment Hyprland" in (repo / "hypr/hyprland.conf").read_text(encoding="utf-8"), "the session starts autostart entries with dex")
        if dex:
            got, err = signin(); P.ok(got == ["--replace"] and err == "", "the next sign-in starts Orca, once (%s %s)" % (got, err))
            st = subprocess.run([sys.executable, "-B", str(QS / "settings-io.py"), "startup-list"], env=s.env, capture_output=True, text=True)
            row = [e for e in json.loads(st.stdout)["entries"] if e["file"] == entry.name]
            P.ok(len(row) == 1 and row[0]["enabled"] and row[0]["switchable"] and row[0]["name"] == "Screen reader", "Settings > Startup lists it as on (%s)" % (row and row[0]["reason"]))
            flag.rename(flag.with_name("away")); got, err = signin(); flag.with_name("away").rename(flag)
            P.ok(got == [], "the flag is the one truth: without it (scripts/nyxus-screen-reader off) nothing starts (%s)" % got)
        else: P.note("SKIP: dex is not installed")
        time.sleep(1.5); s.ipc("t97", "reader", "false")
        P.ok(until(lambda: not entry.exists() and not flag.exists(), 8), "Screen reader off: the flag and the entry are gone")
        if dex: P.ok(signin()[0] == [], "and the next sign-in is silent")
        # a config folder that cannot be written says so in the row, and the reader still starts
        (s.home / ".config/autostart").rmdir(); (s.home / ".config/autostart").write_text("in the way"); s.calls.write_text(""); time.sleep(1.5)
        s.ipc("t97", "reader", "true")
        P.ok(until(lambda: s.said("orca"), 8) and until(lambda: "could not be set to start at sign-in" in s.ipc("t97", "note"), 4), "it cannot be set to start at sign-in: the row says so (%s) and Orca starts now anyway" % s.ipc("t97", "note"))
    finally: s.close()

# ══ F2 · a screen on the sleeping card ══════════════════════════════════════════════════════════════════════════════
class Answers:
    """A unix socket that answers every request with fn(request): enough of Hyprland's request socket."""
    def __init__(self, path, fn):
        path.parent.mkdir(parents=True, exist_ok=True); self.s = socket.socket(socket.AF_UNIX); self.s.bind(str(path)); self.s.listen(32); self.fn = fn
        threading.Thread(target=self.loop, daemon=True).start()
    def loop(self):
        while True:
            try: c, _ = self.s.accept()
            except OSError: return
            threading.Thread(target=self.one, args=(c,), daemon=True).start()
    def one(self, c):
        try: c.sendall(self.fn(c.recv(65536).decode("utf-8", "replace")).encode())
        except OSError: pass
        finally: c.close()

HYPR = """import json, os, socket, sys
p = sys.argv[1]; os.makedirs(os.path.dirname(p)); s = socket.socket(socket.AF_UNIX); s.bind(p); s.listen(8); print("up", flush=True)
while True:
    c, _ = s.accept(); c.recv(100); c.sendall(json.dumps([{"name": "eDP-1"}]).encode()); c.close()
"""
def f2(P):
    s = Seal(); sysfs, dri, egl = s.w / "sys/class/drm", s.w / "dev/dri", s.w / "egl"
    def card(n, pci, vendor, conns):
        d = s.w / "sys/devices" / pci; d.mkdir(parents=True); (d / "vendor").write_text(vendor + "\n"); (d / "boot_vga").write_text("0\n")
        c = sysfs / ("card%d" % n); c.mkdir(parents=True); (c / "device").symlink_to(d); (dri / "by-path").mkdir(parents=True, exist_ok=True)
        (dri / ("card%d" % n)).symlink_to("/dev/null"); (dri / "by-path" / ("pci-%s-card" % pci)).symlink_to("../card%d" % n)
        for name, st in conns: (sysfs / ("card%d-%s" % (n, name))).mkdir(); (sysfs / ("card%d-%s" % (n, name)) / "status").write_text(st + "\n")
    def plug(conn, on): (sysfs / conn / "status").write_text("connected\n" if on else "disconnected\n")
    card(0, "0000:01:00.0", "0x10de", [("HDMI-A-1", "disconnected"), ("eDP-2", "disconnected")])
    card(1, "0000:05:00.0", "0x1002", [("eDP-1", "connected"), ("DP-1", "disconnected"), ("Writeback-1", "unknown")])
    egl.mkdir(); (egl / "50_mesa.json").write_text("{}")
    env = dict(s.env, NYXUS_DRM_SYSFS=str(sysfs), NYXUS_DRI_DIR=str(dri), NYXUS_IGPU_EGL_DIRS=str(egl), NYXUS_COMPOSITOR_GPU_WATCH_SECS="10", NYXUS_COMPOSITOR_GPU_PORT_SECS="0.2")
    tool = lambda mode: subprocess.run([sys.executable, "-I", "-B", str(BIN / "nyxus-compositor-gpu"), mode], env=env, capture_output=True, text=True, timeout=20)
    state = lambda: json.loads((s.home / ".local/state/nyxus/compositor-gpu.json").read_text())
    told = lambda: [w for _, w in s.said("notify-send")]
    def watchers(): return [l for l in subprocess.run(["ps", "-eo", "pid,args"], capture_output=True, text=True).stdout.splitlines() if "nyxus-compositor-gpu --session" in l and envhas(l.split()[0])]
    def envhas(pid):
        try: return str(s.w).encode() in pathlib.Path("/proc/%s/environ" % pid).read_bytes()
        except OSError: return False
    hypr = None
    try:
        j = json.loads(tool("--json").stdout)
        P.ok([(p["port"], p["gpu"]) for p in j["sign_in_ports"]] == [("HDMI-A-1", "NVIDIA")] and j["dark"] == [], "it knows which ports the resting card has (%s)" % j["sign_in_ports"])
        P.ok("needs a fresh sign-in on: HDMI-A-1 (NVIDIA, card0)" in tool("--explain").stdout, "--explain names them")
        s.stand("notify-send", '[ -e "%s/deaf" ] && exit 1; exit 0' % s.w)                  # `deaf`: no notification server yet
        hypr = subprocess.Popen([sys.executable, "-B", "-c", HYPR, str(s.run / "hypr/sig/.socket.sock")], stdout=subprocess.PIPE, text=True); s.kids_hypr = hypr; hypr.stdout.readline()
        P.ok(tool("--session").stdout.split() == [str(dri / "card1"), str(egl / "50_mesa.json")], "sign-in: the compositor is put on the built-in screen's card alone")
        P.ok(until(lambda: state()["state"] == "ok", 8), "and comes up"); time.sleep(.6)
        plug("card1-DP-1", True); time.sleep(.8); P.ok(told() == [], "a screen on a port that works needs no notice")
        plug("card0-HDMI-A-1", True)
        P.ok(until(told, 5) and "fresh sign-in" in told()[0] and "NVIDIA" in told()[0] and "HDMI port" in told()[0] and "sign out" in told()[0] and "-u critical" in told()[0], "HDMI plugged in after sign-in: one notice that says why it is dark and what to do\n         %s" % (told() or ["nothing"])[0])
        time.sleep(1); P.ok(len(told()) == 1 and state()["dark"] == ["HDMI-A-1"] and json.loads(tool("--json").stdout)["dark"] == ["HDMI-A-1"] and "Dark in this session: the screen on HDMI-A-1" in tool("--explain").stdout, "said once, and --explain and --json know about it")
        plug("card0-HDMI-A-1", False); P.ok(until(lambda: state()["dark"] == [], 5), "unplugged: over"); (s.w / "deaf").write_text("")
        plug("card0-HDMI-A-1", True); until(lambda: len(told()) >= 3, 5); (s.w / "deaf").unlink(); n = len(told()); time.sleep(1.2)
        P.ok(n >= 3 and len(told()) in (n, n + 1), "plugged in again: said again, and tried until somebody takes it, then not again (%d tries)" % len(told()))
        P.ok(len(watchers()) == 1, "one small watcher"); hypr.kill(); hypr.wait(5)
        P.ok(until(lambda: not watchers(), 6), "it ends with the compositor")
        P.ok(state()["dark"] == ["HDMI-A-1"], "the session is over with that screen still dark")
        P.ok(tool("--session").stdout == "" and not watchers(), "signing in with the screen plugged in: both cards are used, nothing to watch")
        j, words = json.loads(tool("--json").stdout), tool("--explain").stdout
        P.ok(j["dark"] == [] and "Dark in this session" not in words and "Sign out" not in words and j["state"] == "ok" and "Last pinned login: ok." in words, "and nobody is told to sign out and in once more: that screen is no longer called dark (%s)" % j["dark"])
        # every way through a sign-in, not only that one; and what the last pinned login did must outlive it ("failed" keeps the pin off)
        record, policy = s.home / ".local/state/nyxus/compositor-gpu.json", s.home / ".config/nyxus/compositor-gpu"
        for why, was, plugged, word, sys_at, then in (("a screen is plugged in, the last pinned login never came up", "pending", True, "auto", sysfs, "pending"), ("nothing plugged in, the last pinned login never came up", "pending", False, "auto", sysfs, "failed"),
                                                      ("pinning failed before", "failed", False, "auto", sysfs, "failed"), ("pinning failed before, a screen is plugged in", "failed", True, "auto", sysfs, "failed"),
                                                      ("switched off by the owner", "ok", False, "off", sysfs, "ok"), ("the cards cannot be read", "ok", False, "auto", s.w / "nothing", "ok")):
            old = {"state": was, "time": 1000, "device": "a card", "dark": ["HDMI-A-1"]}; record.write_text(json.dumps(old)); plug("card0-HDMI-A-1", plugged); policy.write_text(word + "\n")
            env["NYXUS_DRM_SYSFS"] = str(sys_at); out = tool("--session").stdout; env["NYXUS_DRM_SYSFS"] = str(sysfs); now = state(); kept = then != was or (now.get("time"), now.get("device")) == (1000, "a card")
            P.ok(out == "" and now["state"] == then and kept and not now.get("dark") and json.loads(tool("--json").stdout)["dark"] == [], "sign-in, %s: nothing is called dark, and the pinning record says %s" % (why, now["state"]))
        policy.unlink(); plug("card0-HDMI-A-1", True); quiet = json.dumps({"state": "ok", "time": 1000, "device": "a card"}); record.write_text(quiet); tool("--session")
        P.ok(record.read_text() == quiet, "with nothing to forget the record is not touched")
    finally:
        if hypr and hypr.poll() is None: hypr.kill()
        s.close()

# ══ F1 · Start and the Control Center on the screen in use ══════════════════════════════════════════════════════════
class Two:
    """Real qs on two screens (headless cage), with a stand-in for Hyprland that says which one is in use."""
    def __init__(self, qml):
        s = self.s = Seal(); s.stand("hyprctl"); self.focus, self.subs = "HEADLESS-1", []
        d = s.run / "hypr/sig"; self.a = Answers(d / ".socket.sock", self.reply); self.ev = socket.socket(socket.AF_UNIX); self.ev.bind(str(d / ".socket2.sock")); self.ev.listen(8)
        threading.Thread(target=self.hear, daemon=True).start(); self.qml, self.randr, self.have = qml, real("wlr-randr"), []
    def start(self):                               # -> the names of the screens, in the shell's own order
        s = self.s; s.shell(self.qml, through=[real("cage"), "-m", "extend", "--"], env={"QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1", "WLR_BACKENDS": "headless", "WLR_HEADLESS_OUTPUTS": "2", "WLR_LIBINPUT_NO_DEVICES": "1",
                "WLR_RENDERER": "pixman", "HYPRLAND_INSTANCE_SIGNATURE": "sig", "XDG_CURRENT_DESKTOP": "Hyprland"})
        if until(lambda: s.ipc("t97", "screens").startswith("["), 40, .3): self.have = self.screens()
        return self.have
    def mons(self): return [dict(MON, id=i, name=n, x=1920 * i, focused=n == self.focus, activeWorkspace={"id": i + 1, "name": str(i + 1)}) for i, n in enumerate(("HEADLESS-1", "HEADLESS-2"))]
    def reply(self, q):
        one = lambda r: json.dumps(self.mons()) if "monitors" in r else "{}" if "activewindow" in r else "[]" if re.search("workspaces|clients|layers|binds", r) else "ok"
        return "\n\n\n".join(one(r) for r in q[9:].split(";") if r.strip()) if q.startswith("[[BATCH]]") else one(q)
    def hear(self):
        while True:
            try: self.subs.append(self.ev.accept()[0])
            except OSError: return
    def screens(self): return json.loads(self.s.ipc("t97", "screens"))
    def use(self, name):
        self.focus = name
        for c in list(self.subs):
            try: c.sendall(("focusedmon>>%s,1\nfocusedmonv2>>%s,1\n" % (name, name)).encode())    # Hyprland sends both
            except OSError: self.subs.remove(c)
        return until(lambda: self.s.ipc("t97", "used") == name, 6)
    def plug(self, name, on):
        wl = next(p.name for p in self.s.run.glob("wayland-*") if p.suffix != ".lock")
        subprocess.run([self.randr, "--output", name, "--on" if on else "--off"], env=dict(self.s.env, WAYLAND_DISPLAY=wl), capture_output=True, timeout=10)
        return until(lambda: (name in self.screens()) == on, 6)
    def complaints(self, file): return [l for l in self.s.log().splitlines() if file in l and re.search("TypeError|ReferenceError|Binding loop", l)]
    def close(self): self.ev.close(); self.a.s.close(); self.s.close()

DOORS = """
    IpcHandler { target: "t97"
        function screens(): string { return JSON.stringify(Quickshell.screens.map(function (s) { return s.name; })); }
        function used(): string { var m = WinCtl.focusedMon(); return m ? m.name : ""; }
"""
F1QML = HEAD + "    Launcher {}\n" + DOORS + """
        function other(): void { Bus.launcherOpen = !Bus.launcherOpen; }
    }
}
"""
def f1(P):
    if not real("cage"): P.note("SKIP: cage is not installed, so there is no headless compositor with two screens"); return
    t = Two(F1QML); s, use, plug = t.s, t.use, t.plug; state = lambda: json.loads(s.ipc("start", "state"))
    try:
        have = t.start()
        if not P.ok(len(have) == 2, "the real Start menu is up on two screens (%s)" % (have or s.log()[-1200:])): return
        time.sleep(1); s.ipc("t97", "other"); r = state()                                    # nothing has asked for the focused screen yet
        P.ok(have[0] != t.focus and r["open"] is True and r["screen"] == t.focus, "the very first Start of the session opens on the screen in use too (%s; the first in the list is %s)" % (r["screen"], have[0])); s.ipc("t97", "other")
        for name in (have[1], have[0], have[1]):
            P.ok(use(name), "using %s" % name); s.ipc("t97", "other"); r = state()
            P.ok(r["open"] is True and r["screen"] == name, "Start opens on %s (open %s, on %s)" % (name, r["open"], r.get("screen")))
            if name == have[0]:
                use(have[1]); r = state(); P.ok(r["open"] is True and r["screen"] == have[0], "an open Start stays where it is when you go to the other screen (on %s)" % r["screen"]); use(have[0])
            s.ipc("t97", "other"); P.ok(state()["open"] is False, "and shuts")
        use(have[0]); r = json.loads(s.ipc("start", "search", "files")); P.ok(r["open"] and r["screen"] == have[0] and r["query"] == "files" and json.loads(s.ipc("start", "key", "Down"))["open"] and json.loads(s.ipc("start", "run"))["query"].startswith(">")
             and len(json.loads(s.ipc("start", "greetings"))["all"]) > 3 and json.loads(s.ipc("start", "hide"))["open"] is False and s.ipc("start", "key", "Down") == "closed", "the `start` door drives the one in use")
        if t.randr:
            shown = lambda name: until(lambda: s.ipc("start", "state").startswith("{") and state()["open"] is True and state()["screen"] == name, 4)
            use(have[0]); s.ipc("t97", "other")
            P.ok(shown(have[0]) and plug(have[0], False) and shown(have[1]), "its screen is unplugged while it is open: it goes on on the other one")
            P.ok(plug(have[1], False) and plug(have[1], True) and shown(have[1]), "every screen goes and one comes back: Start is on it, not open and out of sight")
        else: P.note("SKIP: wlr-randr is not installed, so no screen can be unplugged")
        src = (QS / "Launcher.qml").read_text(encoding="utf-8")
        P.ok("visible: surfKeep.gen >= 0 && !Prefs.arcadeMode" in src, "no Start window is taken down to do this (WIP-252)")
        P.ok(not t.complaints("Launcher"), "nothing in Start complains %s" % t.complaints("Launcher")[:3])
    finally: t.close()

FLYQML = HEAD + """    property int closes: 0
    SidePanel { id: fly }
    Connections { target: fly; function onClosed() { root.closes++; } }
""" + DOORS + """
        function key(): void { Bus.toggleFlyout(); }                            // Super+A and the bar's gauge
        function glyph(section: string): void { Bus.openFlyoutAt(section); }    // a glyph on the bar
        function edge(out: bool): void { fly.revealed = out; }                  // what resting on the screen edge does
        function state(): string { return JSON.stringify({ open: fly.open, out: fly.expanded, screen: fly.screen ? fly.screen.name : "", up: fly.visible, section: fly.lastKey, closes: root.closes }); }
    }
}
"""
def f1fly(P):
    if not real("cage"): P.note("SKIP: cage is not installed, so there is no headless compositor with two screens"); return
    t = Two(FLYQML); s, use, plug = t.s, t.use, t.plug; state = lambda: json.loads(s.ipc("t97", "state"))
    def at(name, **want):                          # there, up, and as wanted; it may take a moment after a screen came or went
        good = lambda: (lambda r: r["screen"] == name and r["up"] is True and all(r[k] == v for k, v in want.items()))(state())
        return until(good, 3)
    try:
        if not P.ok(len(t.start()) == 2, "the real Control Center is up with two screens (%s)" % (t.have or s.log()[-1200:])): return
        first, second = t.have; time.sleep(1)
        P.ok(at(first, out=False), "shut, it waits on the first screen, where its hover strip is (%s)" % state())
        for name, other in ((second, first), (first, second), (second, first), (second, first)):
            P.ok(use(name), "using %s" % name); s.ipc("t97", "key")
            P.ok(at(name, open=True, section="quick"), "the key opens the Control Center on %s (%s)" % (name, state()))
            use(other); P.ok(at(name, open=True), "open, it stays there when you go to the other screen"); s.ipc("t97", "key"); P.ok(state()["out"] is False, "and shuts")
        use(first); s.ipc("t97", "glyph", "wifi"); P.ok(at(first, open=True, section="network"), "a glyph on the bar of %s opens its own section there (%s)" % (first, state()))
        use(second); s.ipc("t97", "glyph", "sound"); P.ok(at(first, open=True, section="sound"), "another glyph re-aims the open one where it is"); s.ipc("t97", "key")
        use(first); s.ipc("t97", "edge", "true"); P.ok(at(first, open=False, out=True), "the screen edge brings it out on %s" % first)
        use(second); s.ipc("t97", "key"); P.ok(at(second, open=True), "and the key pressed on %s while it is still out there opens it on %s (%s)" % (second, second, state())); s.ipc("t97", "key")
        # Quickshell must never take a move for the window being closed: until it is told otherwise the flyout is then not wanted,
        # and a screen that went in that time took it along for good (real Hyprland, 5 of 5)
        P.ok(state()["closes"] == 0, "six moves, and none of them counts as the window being closed (%d did)" % state()["closes"])
        if t.randr:
            P.ok(at(second, out=False) and plug(second, False) and at(first, out=False), "its screen is unplugged: it waits on the other one")
            P.ok(plug(second, True) and at(second, out=False), "plugged in again: it is back on its own")
            use(second); s.ipc("t97", "key"); P.ok(at(second, open=True) and plug(second, False) and at(first), "unplugged while it is open: it is on the other one, not out of sight (%s)" % state())
            if state()["open"]: s.ipc("t97", "key")
            use(first); s.ipc("t97", "key"); P.ok(at(first, open=True), "and opens there"); s.ipc("t97", "key")
            P.ok(plug(first, False) and plug(second, True) and at(second, out=False), "every screen goes and one comes back: it is there (%s)" % state())
            use(second); s.ipc("t97", "key"); P.ok(at(second, open=True), "and opens")
        else: P.note("SKIP: wlr-randr is not installed, so no screen can be unplugged")
        P.ok(not t.complaints("SidePanel"), "nothing in the Control Center complains %s" % t.complaints("SidePanel")[:3])
    finally: t.close()

# ══ the touched files themselves ════════════════════════════════════════════════════════════════════════════════════
def files(P):
    lint, touched = next((p for p in ("/usr/lib/qt6/bin/qmllint",) if os.access(p, os.X_OK)), None), ("SetPageDisplay.qml", "SetPageAccess.qml", "Launcher.qml", "SidePanel.qml")
    # the image build looks for the programs the shell starts line by line (build-iso.sh, "spawned-command guard"): a name on a command's second line is one it never checks
    tools = lambda command, f: set(re.findall(r'"(nyxus-[a-z0-9-]+)"', " ".join(re.findall(command, (QS / f).read_text(encoding="utf-8")))))
    unseen = {f: tools(r"command:\s*\[[^\]]*", f) - tools(r"command:[ \t]*\[[^\]\n]*", f) for f in touched}
    P.ok("nyxus-monitor-save" in tools(r"command:\s*\[[^\]]*", "SetPageDisplay.qml") and not any(unseen.values()), "the image build sees every nyxus tool these pages start %s" % {f: sorted(n) for f, n in unseen.items() if n})
    for f in touched:
        if not lint: P.note("SKIP: qmllint is not installed"); break
        r = subprocess.run([lint, str(QS / f)], capture_output=True, text=True); out = r.stdout + r.stderr
        P.ok(r.returncode == 0 and "Error:" not in out, "qmllint finds no error in %s" % f)

def main():
    only = [x for x in os.environ.get("NYXUS_T0097_ONLY", "").split(",") if x]
    jobs = [("F12 colour filter", f12, ()), ("F2 dark screen", f2, ()), ("files", files, ()), ("B5 page", b5page, ())]
    if real("qs"):
        jobs += [("B5 Settings", b5settings, ())] + [("B5 " + w, b5, (w,)) for w in ("esc", "leave", "undo", "killed", "timeout", "keep", "keepleave", "twice", "noguard")] + [("F10 screen reader", f10, ()), ("F1 Start", f1, ()), ("F1 Control Center", f1fly, ())]
    else: print("  SKIP: qs is not installed, so B5, F10 and F1 cannot run")
    jobs = [j for j in jobs if not only or j[0].split()[0] in only or j[0] in only]
    gate, parts = threading.Semaphore(4), []       # four at a time: each shell is a whole Qt program
    def go(part, fn, args):
        with gate:
            try: fn(part, *args)
            except Exception as e: part.ok(False, "%s stopped: %r" % (part.name, e))
    threads = []
    for name, fn, args in jobs:
        part = Part(name); parts.append(part); t = threading.Thread(target=go, args=(part, fn, args)); threads.append(t); t.start()
    for t, part in zip(threads, parts): t.join(); print("%s\n%s" % (part.name, "\n".join(part.out)))
    print("\ntest_audit_pack_display_ux: %s" % ("PASS" if not bad else "FAIL (%d)" % bad)); return 1 if bad else 0

if __name__ == "__main__": sys.exit(main())
