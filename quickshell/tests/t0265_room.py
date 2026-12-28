#!/usr/bin/env python3
"""T-0265: one sealed room for one real app window (Calendar or Reader), for tests/test_t0265_calendar_reader.py.

Room(quickshell, app).run(steps) copies the tree, opens the REAL window in a headless cage with a scratch HOME, and walks
through the steps. The helpers are the tree's own python programs, called through a stand-in `python3` that reads
$ST/mode before each call, so one step can make them die, hang or answer nonsense and the next one bring them back:
    ok        the real helper answers
    dead      nothing is said, exit code 1
    garbage   something that is no answer, exit code 0
    hang      no answer at all for a minute
    slow      the real answer, after 3 seconds
A step: { n: name, sh: shell line before it, js: code run in the window (`win`), hold: ms to wait at least, until: code
that must be true (at most `most` ms), get: code whose value is kept, size: "1280x800", shot: a picture's path }.
Each step keeps the words on the screen (`texts`), the value of `get` and how long it took.
"""
import fcntl, json, os, pathlib, shutil, subprocess, tempfile

REAL = {t: next((p for p in ("/usr/bin/" + t, "/usr/local/bin/" + t, os.environ.get("ROOM_TOOLS", "/nonexistent") + "/" + t) if os.path.exists(p)), None) for t in ("qs", "cage", "wlr-randr", "grim", "python3")}

PY = r"""#!/bin/bash
# the helper the window calls, in the mode this step asks for
m=$(cat "$ST/mode" 2>/dev/null); [ -f "$ST/only" ] && ! grep -qE "$(cat "$ST/only")" <<<"$*" && m=ok
printf '%s\n' "${*#"$TREE/"}" | cut -c1-300 >> "$ST/calls"
case "$m" in
  dead) echo "stand-in: the helper is dead" >&2; exit 1 ;;
  garbage) echo "<html>not an answer</html>"; exit 0 ;;
  hang) exec sleep 60 ;;
  slow) sleep 3 ;;
esac
exec /usr/bin/python3 "$@"
"""

PROBE = r"""import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    property var steps: []
    property int _stepIdx: -1
    property real began: 0
    property real acted: 0
    property int phase: 0
    APP { id: win; onVisibleChanged: if (!win.visible) console.log("WINDOW HIDDEN") }
    FileView { id: plan; path: Quickshell.env("ST") + "/steps.json"; blockLoading: true }
    function shown(it) { for (var p = it; p; p = p.parent) if (p.visible === false || p.opacity === 0) return false; return true; }
    function walk(f, from) {
        (function w(it) {
            if (!it || it.visible === false || it.opacity === 0) return;
            f(it);
            for (var k = 0; k < it.children.length; ++k) w(it.children[k]);
        })(from || win.contentItem);
    }
    function texts() { var out = []; root.walk(function (it) { if (typeof it.text === "string" && it.text.trim() !== "" && it.font !== undefined) out.push(it.text); }); return out; }
    function has(w) { return root.texts().some(function (t) { return t.indexOf(w) >= 0; }); }
    function named(n) { var r = null; root.walk(function (it) { if (it.objectName === n && !r) r = it; }); return r; }
    // words that are cut off without a mark: a line that is wider than the window or stands outside of it
    function outside() {
        var out = [], W = win.contentItem.width, H = win.contentItem.height;
        root.walk(function (it) {
            if (typeof it.text !== "string" || it.text.trim() === "" || it.contentWidth === undefined) return;
            var p = it.mapToItem(win.contentItem, 0, 0);
            if (p.x < -1 || p.x + Math.min(it.width, it.contentWidth) > W + 1) out.push([it.text.slice(0, 40), Math.round(p.x), Math.round(it.width)]);
        });
        return out;
    }
    function press(words) {          // the thing that says this and can be pressed
        var hit = null;
        root.walk(function (it) { if (!hit && it.Accessible && it.Accessible.name === words && typeof it.tapped === "function") hit = it; });
        if (!hit) root.walk(function (it) { if (!hit && it.mark === words && typeof it.tapped === "function") hit = it; });
        if (hit) hit.tapped();
        return hit !== null;
    }
    function ev(code) { try { return (function () { return eval(code); })(); } catch (e) { console.log("JSERR " + String(code).slice(0, 90) + ": " + e); return null; } }
    function next() {
        root._stepIdx++; root.phase = 0;
        if (root._stepIdx >= root.steps.length) { console.log("ALLDONE"); Qt.quit(); return; }
        var s = root.steps[root._stepIdx];
        root.began = Date.now();
        setup.command = ["/bin/bash", "-c", (s.size ? "wlr-randr --output HEADLESS-1 --custom-mode " + s.size + " || true; " : "") + (s.sh || "true")];
        setup.running = true;
    }
    Process { id: setup; onExited: { var s = root.steps[root._stepIdx]; if (s.js) root.ev(s.js); root.acted = Date.now(); root.phase = 1; } }
    Process { id: pic; onExited: root.say() }
    Timer {
        interval: 40; running: root.phase === 1; repeat: true
        onTriggered: {
            var s = root.steps[root._stepIdx], t = Date.now() - root.acted;
            if (t < (s.hold || 120)) return;
            if (s.until && !root.ev(s.until) && t < (s.most || 15000)) return;
            root.phase = 2;
            if (s.shot) { pic.command = ["grim", s.shot]; pic.running = true; } else root.say();
        }
    }
    function say() {
        var s = root.steps[root._stepIdx];
        console.log("STEP\u001f" + JSON.stringify({ n: s.n, ms: Date.now() - root.acted, met: s.until ? !!root.ev(s.until) : true, texts: s.quiet ? [] : root.texts(), got: s.get ? root.ev(s.get) : null,
                                                    size: [win.contentItem.width, win.contentItem.height] }));
        root.next();
    }
    Component.onCompleted: { root.steps = JSON.parse(plan.text()); OPEN; begin.start(); }
    Timer { id: begin; interval: 300; onTriggered: root.next() }
}
"""


class Room:
    def __init__(self, qs, app="CalendarApp", opened="Bus.calendarOpen = true", renderer="pixman", keep=False):
        self.qs, self.app, self.opened, self.renderer = pathlib.Path(qs).resolve(), app, opened, renderer
        base = os.environ.get("TMPDIR") or tempfile.gettempdir()
        self.run_dir = pathlib.Path(tempfile.mkdtemp(prefix="t0265-", dir=base))
        self.home, self.st, self.bin = self.run_dir / "home", self.run_dir / "st", self.run_dir / "bin"
        for d in (self.home / ".config/nyxus", self.home / ".local/state/nyxus", self.st, self.bin, self.run_dir / "r", self.run_dir / "tmp", self.home / "Documents"):
            d.mkdir(parents=True)
        (self.run_dir / "r").chmod(0o700)
        (self.home / ".config/nyxus/settings.json").write_text('{"schema_version": 5, "look_set": "ice"}')
        (self.bin / "python3").write_text(PY)
        (self.bin / "python3").chmod(0o755)
        for t in ("bash sh cat sleep env mkdir rm mv cp ln ls id uname date grep sed awk tr head tail cut readlink stat flock basename dirname true false test printf touch chmod wc sort "
                  "pdftoppm pdftotext pdfinfo pdftocairo unzip grim").split():
            if os.path.exists("/usr/bin/" + t):
                (self.bin / t).symlink_to("/usr/bin/" + t)
        if REAL["wlr-randr"]:
            (self.bin / "wlr-randr").symlink_to(REAL["wlr-randr"])
        for t in ("wl-copy", "notify-send", "xdg-open", "hyprctl"):         # nothing here reaches a real desktop
            (self.bin / t).write_text("#!/bin/sh\nexit 0\n")
            (self.bin / t).chmod(0o755)
        (self.st / "mode").write_text("ok")
        self.tree = self.run_dir / "tree"
        shutil.copytree(self.qs, self.tree, symlinks=True, ignore=shutil.ignore_patterns("tests", "*.bak*", ".git", "__pycache__"))
        self.env = {"LANG": "C.UTF-8", "HOME": str(self.home), "TMPDIR": str(self.run_dir / "tmp"), "ST": str(self.st), "TREE": str(self.tree), "PATH": str(self.bin), "XDG_RUNTIME_DIR": str(self.run_dir / "r"),
                    "QML_XHR_ALLOW_FILE_READ": "1", "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_LANG": "en",
                    "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0265", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0265",
                    "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": renderer, "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
        if renderer != "pixman":
            self.env["WLR_RENDER_DRM_DEVICE"] = os.environ.get("WLR_RENDER_DRM_DEVICE", "/dev/dri/renderD128")
        if os.environ.get("TZ"):
            self.env["TZ"] = os.environ["TZ"]
        self.log = ""

    def helper(self, *args, stdin=None):
        """One call of a tree's own helper with the room's HOME: to lay out invented events or books, or to look."""
        return subprocess.run([REAL["python3"], str(self.tree / args[0]), *[str(a) for a in args[1:]]], env={**self.env, "PATH": "/usr/bin"}, input=stdin, capture_output=True, text=True, timeout=60)

    def run(self, steps, secs=240, lock=True):
        """-> {step name: what stood there}. {} when no window could be drawn (self.log says why)."""
        if not REAL["qs"] or not REAL["cage"]:
            self.log = "qs and cage are needed"
            return {}
        (self.st / "steps.json").write_text(json.dumps(steps))
        (self.st / "calls").write_text("")
        (self.tree / "qs-probe-t0265.qml").write_text(PROBE.replace("APP {", self.app + " {").replace("OPEN;", self.opened + ";"))
        cmd = ["/usr/bin/timeout", "-k", "5", str(secs), REAL["cage"], "--", REAL["qs"], "-p", str(self.tree / "qs-probe-t0265.qml")]

        def go():
            return subprocess.run(cmd, env={**self.env, "PATH": str(self.bin)}, capture_output=True, text=True, errors="replace")
        if lock:
            p = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
            p.parent.mkdir(parents=True, exist_ok=True)
            with open(p, "w") as lk:
                fcntl.flock(lk, fcntl.LOCK_EX)
                r = go()
        else:
            r = go()
        self.log = r.stdout + r.stderr
        said = {}
        for line in self.log.splitlines():
            if "STEP\u001f" in line:
                j = json.loads(line.split("STEP\u001f", 1)[1].replace("\x1b[0m", ""))
                said[j["n"]] = j
        return said

    def errors(self):
        return [x for x in self.log.splitlines() if any(w in x for w in ("JSERR", "TypeError", "ReferenceError", "is not a type", "Cannot assign", "Unable to assign", "Binding loop"))]

    def done(self):
        return "ALLDONE" in self.log

    def close(self):
        shutil.rmtree(self.run_dir, ignore_errors=True)
