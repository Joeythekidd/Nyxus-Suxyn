#!/usr/bin/env python3
"""T-0141, PRP-0333: a key held down is one press of a button, never two.

A held Enter or Space repeats. On a dangerous SetButton the first press asks "sure?", and the first repeat was the yes:
half a second on the key deleted something. A real key, held down: a small Wayland client with a virtual keyboard, in a
headless compositor (cage) whose keyboard repeats as a real one does, and the real SetButton in the real shell tree.

Run: python3 -B tests/test_t0141_held_keys.py     (exit 0 = PASS)     T141_TREE=<checkout> tests another tree
"""
import json, os, pathlib, re, shutil, socket, struct, subprocess, sys, tempfile, time

ENTER, KEYPAD, SPACE = 28, 96, 57               # evdev numbers
STEPS = [("control", ENTER, 1.2), ("Enter", ENTER, 1.2), ("keypad Enter", KEYPAD, 1.2), ("Space", SPACE, 1.2), ("plain", ENTER, 1.2), ("first", ENTER, 0.05), ("second", ENTER, 0.05)]
QML = """import Quickshell
import QtQuick
ShellRoot {
    id: root
    property int at: 0
    property int reps: 0
    property int yes: 0
    property int plain: 0
    function say(what) { console.log("T141 " + JSON.stringify({ step: what, reps: root.reps, yes: root.yes, armed: b._armed, plain: root.plain })); }
    // a key was let go: say what it did, and get ready for the next one
    function next() {
        root.say(String(root.at)); root.at++; root.reps = 0;
        if (root.at === 4) p.forceActiveFocus();
        else b.forceActiveFocus();
        if (root.at <= 5) { root.yes = 0; b._armed = false; }
        root.say("ready");
    }
    FloatingWindow { implicitWidth: 500; implicitHeight: 300; visible: true
        Item { id: host; anchors.fill: parent; focus: true
            Keys.onPressed: function (ev) { if (ev.isAutoRepeat) root.reps++; ev.accepted = true; }
            Keys.onReleased: function (ev) { if (!ev.isAutoRepeat) root.next(); ev.accepted = true; }
            onActiveFocusChanged: if (host.activeFocus && root.at === 0 && !root.up) { root.up = true; root.say("ready"); }
            Row { SetButton { id: b; danger: true; text: "Erase"; onClicked: root.yes++ } SetButton { id: p; text: "Plain"; onClicked: root.plain++ } } } }
    property bool up: false
}
"""


class Keyboard:
    """The few Wayland messages a virtual keyboard needs."""
    def __init__(self, keymap):
        self.s = socket.socket(socket.AF_UNIX)
        self.s.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))
        self.s.settimeout(5)
        self.send(1, 1, struct.pack("=I", 2))                                     # wl_display.get_registry -> 2
        self.send(1, 0, struct.pack("=I", 3))                                     # wl_display.sync -> 3
        have, buf = {}, b""
        while 3 not in have:
            buf += self.s.recv(65536)
            while len(buf) >= 8 and len(buf) >= struct.unpack_from("=I", buf, 4)[0] >> 16:
                obj, word = struct.unpack_from("=II", buf)
                msg, buf = buf[8:word >> 16], buf[word >> 16:]
                if obj == 3:
                    have[3] = True
                elif obj == 2 and word & 0xffff == 0:
                    name, n = struct.unpack_from("=II", msg)
                    have[msg[8:8 + n - 1].decode()] = name
        for i, what in ((4, "wl_seat"), (5, "zwp_virtual_keyboard_manager_v1")):
            text = what.encode() + b"\0"
            self.send(2, 0, struct.pack("=II", have[what], len(text)) + text.ljust(-(-len(text) // 4) * 4, b"\0") + struct.pack("=II", 1, i))
        self.send(5, 0, struct.pack("=II", 4, 6))                                 # create_virtual_keyboard(seat) -> 6
        fd = os.memfd_create("keymap")
        os.write(fd, keymap + b"\0")
        self.send(6, 0, struct.pack("=II", 1, len(keymap) + 1), fd)

    def send(self, obj, op, body, fd=None):
        more = [(socket.SOL_SOCKET, socket.SCM_RIGHTS, struct.pack("=i", fd))] if fd is not None else []
        self.s.sendmsg([struct.pack("=II", obj, (len(body) + 8) << 16 | op) + body], more)

    def key(self, code, down):
        self.send(6, 1, struct.pack("=III", int(time.monotonic() * 1000) & 0xffffffff, code, down))


def inside(qs, entry, keymap):
    """In the compositor: start the shell, and hold a key each time it says it is ready."""
    kb = Keyboard(pathlib.Path(keymap).read_bytes())
    p = subprocess.Popen([qs, "-p", entry], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    todo = list(STEPS)
    try:
        for ln in p.stdout:
            print(ln, end="", flush=True)
            if '"step":"ready"' in ln:
                if not todo:
                    break
                _name, code, secs = todo.pop(0)
                time.sleep(0.3)
                kb.key(code, 1)
                time.sleep(secs)
                kb.key(code, 0)
    finally:
        p.kill()
        p.wait()


def main():
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import test_audit_pack_data_safety as A          # (the throwaway rooms)
    tree = pathlib.Path(os.environ.get("T141_TREE") or A.REPO) / "quickshell"
    qs, cage, xkb = A.real("qs"), A.real("cage"), A.real("xkbcli")
    if not (qs and cage and xkb):
        print("SKIP: needs qs, cage and xkbcli")
        return 0
    work = pathlib.Path(tempfile.mkdtemp(prefix="t141-tree-"))
    try:
        shutil.copytree(tree, work / "q", ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        (work / "q/zz_t141.qml").write_text(QML)
        (work / "keymap").write_bytes(subprocess.run([xkb, "compile-keymap", "--layout", "us"], capture_output=True, check=True).stdout)
        with A.room("t141k") as w:
            for t in ("hyprctl", "udevadm", "nyxus-brightness", "notify-send"):
                A.stub(w, t)
            A.link(w, "sh", "mv", "mkdir", "cat", "rm", "sleep", "env", "true", "bash")
            e = A.env(w, WLR_BACKENDS="headless", WLR_RENDERER="pixman", WLR_LIBINPUT_NO_DEVICES="1", QT_QPA_PLATFORM="wayland", QT_QUICK_BACKEND="software",
                      NYXUS_LOOK_SOCK=w / "no-look.sock", NYXUS_LOOK_FILE=w / "no-look/look")
            r = subprocess.run([A.real("timeout"), "-k", "5", "90", cage, "--", sys.executable, "-B", str(pathlib.Path(__file__).resolve()), "--inside", qs, str(work / "q/zz_t141.qml"), str(work / "keymap")],
                               env=e, capture_output=True, text=True, errors="replace")
    finally:
        shutil.rmtree(work, ignore_errors=True)
    rows = [json.loads(m) for m in re.findall(r"T141 (\{.*?\})", r.stdout)]
    got = {STEPS[int(d["step"])][0]: d for d in rows if d["step"] != "ready"}
    bad = 0

    def ok(cond, what, extra=""):
        nonlocal bad
        bad += not cond
        print(("  ok   " if cond else "FAIL ") + what + ("" if cond else "   <- %s" % (extra,)))
    if len(got) != len(STEPS):
        ok(False, "the shell answered every key", (sorted(got), r.stdout[-900:], r.stderr[-600:]))
        return 1
    ok(got["control"]["reps"] >= 5, "the keyboard here does repeat a held key", got["control"])
    for k in ("Enter", "keypad Enter", "Space"):
        ok(got[k]["armed"] and got[k]["yes"] == 0, "%s held for a second on a dangerous button: it asks, and waits" % k, got[k])
    ok(got["plain"]["plain"] == 1, "Enter held on a harmless button: one press", got["plain"])
    ok(got["first"]["armed"] and got["first"]["yes"] == 0 and got["second"]["yes"] == 1, "two presses are still a yes", (got["first"], got["second"]))
    print("test_t0141_held_keys: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    if sys.argv[1:2] == ["--inside"]:
        inside(*sys.argv[2:5])
    else:
        sys.exit(main())
