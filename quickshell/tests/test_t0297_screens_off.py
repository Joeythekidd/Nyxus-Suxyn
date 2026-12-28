#!/usr/bin/env python3
"""T-0297: with every screen off the shell stops drawing, and nothing else stops.

The REAL shell files (Sys, PowerState, Beat, HeadlinerSky, PlanetSky, Widgets, Media, Reminders) run in one real `qs` in a
headless cage with a scratch HOME. Around them stand a Hyprland that says what this test wants about its screens (two unix
sockets, as the real one has), a sound engine that sends 94 frames a second, `pactl`, the route probe, and, on a private
bus, a player that plays. The idle clock is the compositor's own and the input is a real pointer.

  answers   what counts as "every screen is off": all of them say so, in words that make sense. Anything else is "on".
  watching  nobody asks while somebody is there; the screens going off is noticed; one of two still on is "on".
  dark      the engine, its events and the levels stop, the bar's graph is let go of, sky, planet, widgets and the Media
            window stand still.
  goes on   a timer and an alarm ring, a critical notice arrives, the music's sleep timer still ends the music, the player
            goes on and is told nothing; a TV that shows the beat still gets it.
  waking    without input within a second; with input, or with a new screen, at once, also when Hyprland answers late or
            wrongly.

NOT checked here: the load on the owner's laptop. Hyprland's real screens cannot be switched off in a test.

    python3 -B tests/test_t0297_screens_off.py [SHELL FOLDER]       exit 0 all right, 1 a fault, 77 no qs or cage here
"""
from __future__ import annotations

import json
import os
import pathlib
import re
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time

sys.dont_write_bytecode = True
QS = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]
REAL = {t: next((p for p in ("/usr/bin/" + t, "/usr/local/bin/" + t) if os.path.exists(p)), None) for t in ("qs", "cage", "dbus-daemon", "python3")}
FAILS = []


def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + (("\n       " + str(detail)[:600]) if (detail != "" and not cond) else ""), flush=True)
    if not cond:
        FAILS.append(what)


PROBE = r"""import QtQuick
import Quickshell
import Quickshell.Io
ShellRoot {
    id: root
    property int empties: 0
    property int urgents: 0
    property int asks: 0           // Sys's own question only: WinCtl asks for windows of its own
    FloatingWindow {
        id: win
        implicitWidth: 800; implicitHeight: 500; color: "black"
        HeadlinerSky { id: desk; width: 300; height: 200; restWhenAway: true }
        HeadlinerSky { id: saver; x: 300; width: 300; height: 200 }
        PlanetSky { id: planet; y: 200; width: 400; height: 300 }
    }
    Loader { id: wid; active: SettingsStore.loaded; sourceComponent: Widgets { locked: false } }
    Loader { id: med; active: SettingsStore.loaded; sourceComponent: Media { open: true } }
    Connections { target: Beat; function onSpectrumChanged() { if (Beat.spectrum.length === 0) root.empties++; } }
    Connections { target: Sys; function onUrgent() { root.urgents++; } function on_ScreensAskingChanged() { if (Sys._screensAsking) root.asks++; } }
    function state() {
        var w = wid.item, m = med.item;
        return { t: Date.now(), off: PowerState.allScreensOff, level: PowerState.level, asks: root.asks,
                 beat: Beat.enabled, hot: Beat.hot, spec: Beat.spectrum.length, energy: Beat.energy, kick: Beat.kick, empties: root.empties,
                 sky: desk.children[0].uTime, saver: saver.children[0].uTime, planet: planet.resting,
                 up: !!w && w.up, live: !!w && w.live, tick: w ? w.clockTickMs : 0,
                 seen: !!m && m.seen, sleep: m ? m.sleepMode : "", playing: MediaSource.playing,
                 ringing: Reminders.ringing.map(function (r) { return r.kind; }), urgents: root.urgents, notes: Sys.notifHistory.length };
    }
    Timer { interval: 50; repeat: true; running: true; onTriggered: console.log("T0297 " + JSON.stringify(root.state())) }
    Process {
        running: true
        command: ["tail", "-n", "+1", "-f", Quickshell.env("ST") + "/say"]
        stdout: SplitParser {
            onRead: function (line) {
                var r = null;
                try { r = eval(line); } catch (e) { r = "threw " + e; }
                console.log("T0297SAID " + JSON.stringify({ line: line.slice(0, 40), r: r === undefined ? null : r }));
            }
        }
    }
}
"""
ENGINE = '''#!/usr/bin/python3
import json, os, signal, sys, time
def _term(*_):
    if os.path.exists(os.environ["ST"] + "/slow-exit"):
        time.sleep(0.5)
    sys.exit(0)
signal.signal(signal.SIGTERM, _term)
open(os.environ["ST"] + "/engine.pids", "a").write("%d\\n" % os.getpid())
i = 0
while True:
    i += 1; d = {"hot": True, "bass": .6, "low": .4, "mid": .3, "high": .2, "air": .1, "lock": True, "bpm": 118, "bar": 0, "down": False, "beat": i % 47 == 0}
    if i % 2: d["sp"] = [500 + (i + k) % 90 for k in range(384)]
    print(json.dumps(d), flush=True); time.sleep(1 / 94)
'''
PACTL = '''#!/bin/sh
[ "$1" = subscribe ] || exit 1
echo $$ >> "$ST/pactl.pids"; echo "Event 'change' on sink-input #7"; exec sleep 600
'''
SS = '#!/bin/sh\n[ -e "$ST/tv" ] && echo "UNCONN 0 0 127.0.0.1:46781 0.0.0.0:*"\nexit 0\n'
# the shell's own python helpers: only what the reminders need is real, the rest is noted and says nothing
PY = '''#!/bin/sh
printf '%s\\n' "$*" | cut -c1-200 >> "$ST/calls"
case "$*" in *nyxus_remstore.py*|*clock-io.py*) exec /usr/bin/python3 "$@" ;; esac
exit 1
'''
PLAYER = '''#!/usr/bin/python3
import os, dbus, dbus.service, dbus.mainloop.glib
from gi.repository import GLib
dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
P = "org.mpris.MediaPlayer2"
class Player(dbus.service.Object):
    V = {P: {"Identity": "Browser", "CanQuit": False, "CanRaise": False, "HasTrackList": False, "SupportedUriSchemes": dbus.Array([], "s"), "SupportedMimeTypes": dbus.Array([], "s")},
         P + ".Player": {"PlaybackStatus": "Playing", "Rate": 1.0, "MinimumRate": 1.0, "MaximumRate": 1.0, "Volume": 1.0, "Position": dbus.Int64(5000000), "CanGoNext": True, "CanGoPrevious": True,
                         "CanPlay": True, "CanPause": True, "CanSeek": True, "CanControl": True,
                         "Metadata": dbus.Dictionary({"mpris:trackid": dbus.ObjectPath("/t/1"), "xesam:title": "A song", "xesam:artist": dbus.Array(["Somebody"], "s"), "mpris:length": dbus.Int64(240000000)}, "sv")}}
    def told(self, w): open(os.environ["ST"] + "/player.told", "a").write(w + "\\n")
    @dbus.service.method("org.freedesktop.DBus.Properties", "ss", "v")
    def Get(self, i, n): return self.V[i][n]
    @dbus.service.method("org.freedesktop.DBus.Properties", "s", "a{sv}")
    def GetAll(self, i): return self.V.get(i, {})
    @dbus.service.method("org.freedesktop.DBus.Properties", "ssv")
    def Set(self, i, n, v): self.told("Set " + n)
    @dbus.service.signal("org.freedesktop.DBus.Properties", "sa{sv}as")
    def PropertiesChanged(self, i, c, x): pass
class Full(Player):
    @dbus.service.method(P + ".Player")
    def Play(self): self.told("Play")
    @dbus.service.method(P + ".Player")
    def Pause(self): self.told("Pause")
    @dbus.service.method(P + ".Player")
    def PlayPause(self): self.told("PlayPause")
    @dbus.service.method(P + ".Player")
    def Stop(self): self.told("Stop")
    @dbus.service.method(P + ".Player")
    def Next(self): self.told("Next")
b = dbus.SessionBus(); name = dbus.service.BusName(P + ".browser", b); Full(b, "/org/mpris/MediaPlayer2")
GLib.MainLoop().run()
'''
NOTIFY = '''import dbus
o = dbus.SessionBus().get_object("org.freedesktop.Notifications", "/org/freedesktop/Notifications")
dbus.Interface(o, "org.freedesktop.Notifications").Notify("Disk", 0, "", "The disk is failing", "Save your work", [], {"urgency": dbus.Byte(2)}, 0)
'''


class Hypr:
    """What the shell hears from Hyprland. `screens` = {name: lit}; `mode` says how it answers."""

    def __init__(self, folder):
        folder.mkdir(parents=True)
        self.screens, self.mode, self.ears = {"HEADLESS-1": True}, "ok", []
        for name, f in ((".socket.sock", self.asked), (".socket2.sock", self.ears.append)):
            s = socket.socket(socket.AF_UNIX)
            s.bind(str(folder / name))
            s.listen(16)
            threading.Thread(target=self.serve, args=(s, f), daemon=True).start()

    def serve(self, s, f):
        while True:
            c, _ = s.accept()
            threading.Thread(target=f, args=(c,), daemon=True).start()

    def monitors(self):
        return json.dumps([{"id": i, "name": n, "width": 1280, "height": 720, "x": 1280 * i, "y": 0, "scale": 1.0, "transform": 0, "focused": i == 0, "reserved": [0, 0, 0, 0],
                            "activeWorkspace": {"id": i + 1, "name": str(i + 1)}, "specialWorkspace": {"id": 0, "name": ""}, "disabled": False, "dpmsStatus": lit}
                           for i, (n, lit) in enumerate(self.screens.items())])

    def asked(self, c):
        try:
            q = c.recv(4096).decode(errors="replace")
            a = "ok"
            if "monitors" in q:
                a = self.monitors()                    # what was so when it was asked
                if self.mode == "late":
                    time.sleep(.7)
                elif self.mode == "nonsense":
                    a = '{"error": "not now"}'
            elif q.startswith("j/"):
                a = "{}" if "activew" in q else "[]"
            c.sendall(a.encode())
            c.close()
        except OSError:
            pass

    def event(self, line):
        for c in list(self.ears):
            try:
                c.sendall((line + "\n").encode())
            except OSError:
                self.ears.remove(c)


def move(sock, x):
    """One real pointer move (zwlr_virtual_pointer) in the compositor behind `sock`."""
    s = socket.socket(socket.AF_UNIX)
    s.connect(str(sock))
    st = {"b": b"", "n": 2, "g": {}}

    def new():
        st["n"] += 1
        return st["n"] - 1

    def send(o, op, d=b""):
        s.sendall(struct.pack("<IHH", o, op, 8 + len(d)) + d)

    def turn():
        cb = new()
        send(1, 0, struct.pack("<I", cb))
        while True:
            while len(st["b"]) >= 8:
                o, op, z = struct.unpack("<IHH", st["b"][:8])
                if len(st["b"]) < z:
                    break
                d, st["b"] = st["b"][8:z], st["b"][z:]
                if o == reg and op == 0:
                    k, n = struct.unpack("<II", d[:8])
                    st["g"][d[8:7 + n].decode()] = k
                if o == 1 and op == 0:
                    raise RuntimeError("wayland error %r" % d)
                if o == cb:
                    return
            st["b"] += s.recv(65536)
    reg = new()
    send(1, 1, struct.pack("<I", reg))
    turn()
    m, t = new(), b"zwlr_virtual_pointer_manager_v1\0"
    send(reg, 0, struct.pack("<II", st["g"]["zwlr_virtual_pointer_manager_v1"], len(t)) + t + b"\0" * (-len(t) % 4) + struct.pack("<II", 1, m))
    p = new()
    send(m, 0, struct.pack("<II", 0, p))
    for k in (0, 9):
        send(p, 1, struct.pack("<IIIII", int(time.monotonic() * 1000) & 0xffffffff, x + k, 300, 1280, 720))
        send(p, 4)
        turn()
    s.close()


class Room:
    def __init__(self):
        self.dir = d = pathlib.Path(tempfile.mkdtemp(prefix="t0297-"))
        for x in ("bin", "r", "st", "h/.config/nyxus", "h/.local/state/nyxus", "h/Music"):
            (d / x).mkdir(parents=True)
        (d / "r").chmod(0o700)
        (d / "h/.config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5}))
        self.st = d / "st"
        self.st.joinpath("say").write_text("")
        tree = d / "tree"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("tests", "__pycache__", ".git", "archive"))
        (tree / "zz_t0297.qml").write_text(PROBE, encoding="utf-8")
        for f, text in ((tree / "nyxus-beat-tap.sh", '#!/bin/sh\nprintf "out-a.monitor\\n1\\nok\\n"\n'), (d / "engine", ENGINE), (d / "bin/pactl", PACTL), (d / "bin/python3", PY), (d / "bin/ss", SS), (d / "player", PLAYER)):
            f.write_text(text, encoding="utf-8")
            f.chmod(0o755)
        for t in "sh bash cat sleep env tail cut grep sed test date mkdir rm mv cp ls id setpriv true false".split():
            (d / "bin" / t).symlink_to("/usr/bin/" + t)
        self.hypr = Hypr(d / "r/hypr/t0297")
        self.env = {"LANG": "C.UTF-8", "HOME": str(d / "h"), "TMPDIR": str(d), "ST": str(self.st), "PATH": str(d / "bin"), "XDG_RUNTIME_DIR": str(d / "r"), "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_LANG": "en",
                    "HYPRLAND_INSTANCE_SIGNATURE": "t0297", "NYXUS_BEAT_ENGINE": str(d / "engine"), "NYXUS_FORECAST_NOFETCH": "1", "PULSE_SERVER": "unix:/nonexistent", "PIPEWIRE_REMOTE": "/nonexistent",
                    "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0297", "DBUS_SESSION_BUS_ADDRESS": "unix:path=" + str(d / "r/bus"),
                    "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland", "LIBGL_ALWAYS_SOFTWARE": "1"}
        self.procs = []
        self.bus = self.player = None
        if REAL["dbus-daemon"]:
            self.bus = self.start([REAL["dbus-daemon"], "--session", "--nofork", "--nopidfile", "--address=" + self.env["DBUS_SESSION_BUS_ADDRESS"]], "bus.log")
            self.until(lambda: (d / "r/bus").exists(), 5)
            self.player = self.start([str(d / "player")], "player.log")
            time.sleep(.6)
            if self.player.poll() is not None:
                self.player = None
        self.shell = self.start([REAL["cage"], "--", REAL["qs"], "-p", str(tree / "zz_t0297.qml")], "log")
        self.at, self.rows, self.said = 0, [], []

    def start(self, cmd, log):
        with open(self.dir / log, "wb") as f:
            p = subprocess.Popen(cmd, env=self.env, stdout=f, stderr=subprocess.STDOUT, start_new_session=True)
        self.procs.append(p)
        return p

    def log(self):
        return re.sub(r"\x1b\[[0-9;]*m", "", (self.dir / "log").read_text(errors="replace"))

    def look(self):
        """Takes in what the shell has said since the last look; the newest state."""
        with open(self.dir / "log", "rb") as f:
            f.seek(self.at)
            new = f.read()
        new = new[:new.rfind(b"\n") + 1]
        self.at += len(new)
        for line in re.sub(r"\x1b\[[0-9;]*m", "", new.decode(errors="replace")).splitlines():
            m = re.search(r"T0297(SAID)? (\{.*\})", line)
            if m:
                (self.said if m.group(1) else self.rows).append(json.loads(m.group(2)))
        return self.rows[-1] if self.rows else {}

    def until(self, cond, limit):
        end = time.time() + limit
        while time.time() < end:
            if cond():
                return True
            time.sleep(.02)
        return bool(cond())

    def turns(self, off, limit):
        """How long until PowerState says so, in ms by the shell's own clock; None = never."""
        t = time.time() * 1000
        return self.rows[-1]["t"] - t if self.until(lambda: self.look().get("off") is off and self.rows[-1]["t"] >= t, limit) else None

    def since(self, t):
        self.look()
        return [r for r in self.rows if r["t"] >= t]

    def say(self, js):
        n = len(self.said)
        with open(self.st / "say", "a") as f:
            f.write(js.replace("\n", " ") + "\n")
        self.until(lambda: self.look() is not None and len(self.said) > n, 5)
        return self.said[-1]["r"] if len(self.said) > n else "no answer"

    def alive(self, which):
        f = self.st / (which + ".pids")
        out = []
        for pid in (f.read_text().split() if f.exists() else []):
            try:
                if pathlib.Path("/proc", pid, "stat").read_text().rsplit(")", 1)[1].split()[0] != "Z":
                    out.append(int(pid))
            except OSError:
                pass
        return out

    def told(self, name):
        f = self.st / name
        return f.read_text().split("\n")[:-1] if f.exists() else []

    def display(self):
        return next(p for p in sorted((self.dir / "r").glob("wayland-*")) if p.suffix != ".lock")

    def end(self):
        for p in reversed(self.procs):
            for s in (signal.SIGTERM, signal.SIGKILL):
                try:
                    os.killpg(p.pid, s)
                    p.wait(4)
                    break
                except (ProcessLookupError, subprocess.TimeoutExpired):
                    pass
        shutil.rmtree(self.dir, ignore_errors=True)


def m(*lit):
    return [{"name": "S%d" % i, "dpmsStatus": x} for i, x in enumerate(lit)]


ANSWERS = [("one screen, on", m(True), False), ("one screen, off", m(False), True), ("one screen, on again", m(True), False), ("two, one off and one on", m(False, True), False),
           ("two, one on and one off", m(True, False), False), ("two, both off", m(False, False), True), ("the same said with 0 and 1", m(0, 0), True), ("0 and 1 mixed", m(0, 1), False),
           ("no screen at all", [], False), ("a screen that does not say", [{"name": "S0"}], False), ("one off, one that does not say", m(False) + [{"name": "S1"}], False),
           ("null", m(None), False), ("words", m("off"), False), ("off beside an output that is disabled", m(False) + [{"name": "S1", "disabled": True, "dpmsStatus": True}], True),
           ("only a disabled output", [{"name": "S0", "disabled": True, "dpmsStatus": False}], False), ("an entry that is nothing", [None], False), ("no list", {"dpmsStatus": False}, False),
           ("cut short", '[{"name": "S0", "dpmsStatus": false', False), ("not JSON", "unknown request", False), ("nothing", "", False)]


def drawing(r, what):
    """Everything that is only drawn is at it again."""
    t = time.time() * 1000
    good = r.until(lambda: (lambda x: x["beat"] and x["hot"] and x["spec"] == 384 and x["live"] and not x["planet"] and x["seen"])(r.look()), 6)
    a = r.rows[-1]
    ok(good and len(r.alive("engine")) == 1 and len(r.alive("pactl")) == 1, what + ": the levels, the widgets, the planet and the Media window are live, from one engine", a)
    ok(r.until(lambda: r.look()["sky"] > a["sky"] and r.rows[-1]["saver"] > a["saver"] and r.rows[-1]["tick"] > a["tick"], 3), what + ": both skies and the clock move", (a, r.rows[-1]))
    return a["t"] - t


def main():
    r = Room()
    h = r.hypr
    try:
        if not ok_start(r):
            return
        # ── answers ──
        got = [r.say("Sys._screensDark(%s)" % json.dumps(a if isinstance(a, str) else json.dumps(a))) for _, a, _ in ANSWERS]
        bad = [(n, g) for (n, _, want), g in zip(ANSWERS, got) if g is not want]
        ok(not bad, "%d answers are read right (on, off, two screens, damaged, empty)" % len(ANSWERS), bad)

        # ── watching ──
        x = 100
        move(r.display(), x)
        drawing(r, "a screen is on")
        a = r.look()["asks"]
        time.sleep(1.5)
        ok(r.look()["asks"] == a, "somebody is there: nobody asks about the screens", (a, r.rows[-1]["asks"]))
        ok(r.until(lambda: r.look()["asks"] > a, 6) and not r.rows[-1]["off"], "5 s without input: it asks, and a screen that is on is on", r.rows[-1])
        a, t = r.rows[-1]["asks"], time.time()
        h.screens = {"HEADLESS-1": False, "S-2": True}
        time.sleep(2)
        h.event("monitorremoved>>S-3")
        ok(r.until(lambda: r.look()["asks"] > a, 2), "a screen is unplugged: it asks at once")
        time.sleep(.5)
        ok(not r.look()["off"] and r.rows[-1]["live"] and r.rows[-1]["hot"], "two screens, one off and one on: on", r.rows[-1])
        h.screens = {"HEADLESS-1": False, "S-2": False}
        ok(r.turns(True, 11) is not None, "both off: noticed by itself (after %.0f s)" % (time.time() - t), r.rows[-1])

        # ── dark ──
        t0 = r.rows[-1]["t"]
        ok(r.rows[-1]["level"] == "rest", "PowerState: the level is rest", r.rows[-1])
        ok(r.until(lambda: not r.alive("engine") and not r.alive("pactl"), 2), "the sound engine and its events have ended", (r.alive("engine"), r.alive("pactl")))
        time.sleep(.3)
        b = r.look()
        ok(not b["beat"] and not b["hot"] and b["spec"] == 0 and b["energy"] == 0 and b["kick"] == 0, "no level is left behind", b)
        time.sleep(3.4)
        rows = [q for q in r.since(t0) if q["t"] >= b["t"]]
        c = rows[-1]
        ok(b["sky"] == c["sky"] and b["saver"] == c["saver"], "neither the desktop's sky nor the screensaver's takes a step", (b, c))
        ok(b["tick"] == c["tick"] and not c["live"] and c["planet"] and not c["seen"], "the widgets' clock, the planet and the Media window rest", c)
        n = c["empties"]
        ok(n - b["empties"] >= 60, "the bar's graph gets enough empty pictures to let go of the last one", n - b["empties"])
        a = c["asks"]
        calls = len(r.told("calls"))
        time.sleep(2)
        d = r.look()
        ok(d["empties"] == n, "and then no more of them", d["empties"] - n)
        ok(2 <= d["asks"] - a <= 6, "while they are off it asks about twice a second", d["asks"] - a)
        ok("audio engine stopped" not in r.log(), "the engine's rest is not reported as a fault")

        r.say("Beat._engineFrame(JSON.stringify({ hot: true, bass: 0.6, sp: [500, 500, 500] }))")
        r.say("Beat._frame('500;500;500;500;500;500;500;500;500;500;500;500;')")
        time.sleep(.2)
        d = r.look()
        ok(not d["hot"] and d["spec"] == 0 and d["energy"] == 0, "a frame that was still on its way does not bring the levels back", d)

        # ── what goes on ──
        ok(r.say("Reminders.startTimer(1, 'Tea') !== ''") is True, "a timer is set in the dark")
        r.say("Reminders.add(Date.now() + 1500, 'Up', 'alarm', 'none') !== ''")
        ok(r.until(lambda: set(r.look()["ringing"]) >= {"timer", "alarm"}, 6), "the timer and the alarm ring", r.rows[-1])
        r.say("med.item.setSleep('time', 0.02)")
        ok(r.until(lambda: r.look()["sleep"] == "time", 1), "the music's sleep timer is set in the dark", r.rows[-1])
        ok(r.until(lambda: r.look()["sleep"] == "" and any(q.endswith("ctl pause") for q in r.told("calls")[calls:]), 5), "it runs out and asks for the pause", r.told("calls")[calls:])
        if r.player:
            u = r.look()["notes"]
            q = subprocess.run([REAL["python3"], "-c", NOTIFY], env={**r.env, "PATH": "/usr/bin"}, capture_output=True, text=True, timeout=20)
            ok(q.returncode == 0 and r.until(lambda: r.look()["notes"] > u, 3), "a critical notice arrives", (q.stderr[-300:], r.rows[-1]))
            ok(all(q["playing"] for q in r.since(t0)) and r.player.poll() is None, "the player plays on through all of it")
            ok(not r.told("player.told"), "and nobody told it anything", r.told("player.told"))
        else:
            print("  SKIP the player and the critical notice: no private bus with python-dbus here")
        ok(r.look()["off"] and not r.alive("engine"), "none of this wakes the drawing", r.rows[-1])

        # ── waking ──
        h.screens["S-2"] = True
        w = r.turns(False, 3)
        ok(w is not None and w < 1000, "a screen comes on without input: noticed after %s ms" % (None if w is None else round(w)), r.rows[-1])
        drawing(r, "after that")

        # PRP-0533: fast dark->wake while the old engine is still exiting must restart it cleanly.
        old_eng = r.alive("engine")
        slow = r.st / "slow-exit"
        slow.write_text("")
        try:
            h.screens["S-2"] = False
            h.event("monitorremoved>>S-3")
            ok(r.turns(True, 2) is not None, "fast dark->wake: screens turn off")
            h.screens["S-2"] = True
            h.event("monitoradded>>S-2")
            ok(r.turns(False, 2) is not None, "fast dark->wake: screens wake immediately")
            ok(bool(old_eng) and old_eng[0] in r.alive("engine"), "fast dark->wake: wake arrived before the old engine exited", (old_eng, r.alive("engine")))
        finally:
            slow.unlink(missing_ok=True)
        ok(r.until(lambda: (lambda x, p: x["beat"] and x["hot"] and x["spec"] == 384 and len(p) == 1 and p != old_eng)(r.look(), r.alive("engine")), 4),
           "fast dark->wake: sound engine restarts cleanly after the old process exits", (old_eng, r.alive("engine"), r.rows[-1]))
        ok("audio engine stopped" not in r.log(), "fast dark->wake: not reported as an engine fault")

        h.screens["S-2"] = False
        h.event("monitorremoved>>S-3")
        ok(r.turns(True, 2) is not None, "off again")
        h.screens["S-3"] = True
        h.event("monitoradded>>S-3")
        w = r.turns(False, 2)
        ok(w is not None and w < 300, "a new screen: on after %s ms" % (None if w is None else round(w)), r.rows[-1])
        del h.screens["S-3"]
        h.event("monitorremoved>>S-3")
        ok(r.turns(True, 2) is not None, "it goes, and the others are off: off")
        tv = r.st / "tv"
        tv.write_text("")
        r.say("Beat._tvListening = true")
        ok(r.until(lambda: r.look()["hot"] and len(r.alive("engine")) == 1, 4) and r.rows[-1]["off"], "a TV listens to the beat, a screen of its own: the feed goes on for it in the dark", r.rows[-1])
        tv.unlink()
        r.say("Beat._tvListening = false")
        ok(r.until(lambda: not r.look()["hot"] and not r.alive("engine"), 2), "it no longer does: the feed rests again", r.rows[-1])

        h.mode = "nonsense"
        ok(r.turns(False, 2) is not None, "Hyprland answers nonsense: the screens count as on", r.rows[-1])
        h.mode = "ok"
        h.event("monitorremoved>>S-3")
        ok(r.turns(True, 2) is not None, "off again")

        h.mode = "late"
        time.sleep(1)                              # now there is always a question on its way that will be answered "off"
        move(r.display(), x + 200)
        w = r.turns(False, 2)
        ok(w is not None and w < 300, "the pointer moves while Hyprland is slow: on after %s ms" % (None if w is None else round(w)), r.rows[-1])
        woke = r.rows[-1]["t"]
        time.sleep(2)
        ok(not any(q["off"] for q in r.since(woke)), "the late answer from before does not put it out again")
        drawing(r, "after the pointer moved")

        bad = [q for q in r.log().splitlines() if re.search(r"(PowerState|Beat|HeadlinerSky|PlanetSky|Widgets|WidgetData|Sys|Media\w*|zz_t0297)\.qml", q)
               and re.search(r"ReferenceError|TypeError|is not a type|is not defined|Unable to assign|Binding loop", q)]
        ok(not bad, "no error of the shell's own files", "\n       ".join(sorted(set(bad))[:5]))
    finally:
        if os.environ.get("T0297_LOG"):
            shutil.copy(r.dir / "log", os.environ["T0297_LOG"])
        r.end()


def ok_start(r):
    good = r.until(lambda: r.look().get("up") and r.rows[-1]["seen"], 40)
    ok(good, "the shell's files load and their window is up", r.log()[-1500:])
    return good


if __name__ == "__main__":
    if not REAL["qs"] or not REAL["cage"]:
        print("no qs or cage on this machine")
        sys.exit(77)
    main()
    print("%d fault(s)" % len(FAILS))
    sys.exit(1 if FAILS else 0)
