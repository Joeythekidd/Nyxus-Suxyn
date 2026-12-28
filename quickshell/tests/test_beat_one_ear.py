#!/usr/bin/env python3
"""T-0277: the shell listens with one ear at a time.

Beat.qml has two sources for the music's levels: the sound engine (nyxus-beat-engine, 384 columns) and, only while
the engine does not deliver, cava (12 columns). restartCava used to set `proc.running` by hand, which took away the
binding that stops cava: every song that started before the engine was up kept both, and the bar's line was drawn from
one and the other in turn, many times a second.

This runs the real Beat.qml in a real `qs`, with an invented engine, cava, pactl and route probe around it. No sound
server, no message bus and no window: every address points into a folder of its own.

    python3 -B tests/test_beat_one_ear.py [SHELL FOLDER]        exit 0 all right, 1 a fault, 77 no qs here
"""
from __future__ import annotations

import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

QS = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]
FAILS = []

SHELL = """import Quickshell
import QtQuick
ShellRoot {
    Connections {
        target: Beat
        function onSpectrumChanged() {
            const s = Beat.spectrum;
            console.warn("EAR " + Date.now() + " " + s.length + " " + (s.length ? Number(s[0]).toFixed(3) : "-"));
        }
    }
    Component.onCompleted: console.warn("READY " + Beat.enabled)
}
"""
PREFS = "pragma Singleton\nimport QtQuick\nQtObject { property bool swirlMusic: true }\n"
AWAY = "pragma Singleton\nimport QtQuick\nQtObject { property bool away: false }\n"
POWER = "pragma Singleton\nimport QtQuick\nQtObject { property bool allScreensOff: false }\n"
# what the real probe answers, three lines: the output, 1 while something plays, the state
TAP = '#!/bin/sh\ncat "$EAR/route"\n'
PACTL = '''#!/usr/bin/env python3
import os, sys, time
if sys.argv[1:] != ["subscribe"]: sys.exit(1)
f = os.environ["EAR"] + "/events"; seen = 0
while True:
    n = os.path.getsize(f)
    if n != seen: seen = n; print("Event 'change' on sink-input #7", flush=True)
    time.sleep(.05)
'''
CAVA = '''#!/usr/bin/env python3
import os, time
open(os.environ["EAR"] + "/cava.pids", "a").write("%d\\n" % os.getpid())
i = 0
while True:
    i += 1; print(";".join(str(100 + 40 * ((i + k) % 9)) for k in range(12)) + ";", flush=True); time.sleep(1 / 45)
'''
# like the real one it needs a moment before the first frame, and sends the levels with every second frame
ENGINE = '''#!/usr/bin/env python3
import json, os, time
open(os.environ["EAR"] + "/engine.pids", "a").write("%d\\n" % os.getpid())
time.sleep(.6); i = 0
while True:
    i += 1; d = {"hot": True, "bass": .5, "low": .4, "mid": .3, "high": .2, "air": .1, "lock": False, "bpm": 0, "bar": 0, "down": False}
    if i % 2: d["sp"] = [500 + (i + k) % 90 for k in range(384)]
    print(json.dumps(d), flush=True); time.sleep(1 / 94)
'''


def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + (("\n       " + str(detail)[:300]) if (detail and not cond) else ""))
    if not cond:
        FAILS.append(what)


class Session:
    def __init__(self, engine=True):
        self.dir = pathlib.Path(tempfile.mkdtemp(prefix="beat-one-ear-"))
        d = self.dir
        for x in ("shell", "bin", "run", "home"):
            (d / x).mkdir()
        (d / "run").chmod(0o700)
        for name in ("Beat.qml", "cava.raw.conf"):
            shutil.copyfile(QS / name, d / "shell" / name)
        for name, text in (("shell.qml", SHELL), ("Prefs.qml", PREFS), ("AwayWatch.qml", AWAY), ("PowerState.qml", POWER)):
            (d / "shell" / name).write_text(text, encoding="utf-8")
        for f, text in ((d / "shell" / "nyxus-beat-tap.sh", TAP), (d / "bin" / "pactl", PACTL), (d / "bin" / "cava", CAVA), (d / "engine.off", ENGINE)):
            f.write_text(text, encoding="utf-8")
            f.chmod(0o755)
        (d / "events").write_text("")
        (d / "route").write_text("out-a.monitor\n0\npaused\n")
        self.engine(engine)
        env = {"PATH": "%s:/usr/bin" % (d / "bin"), "HOME": str(d / "home"), "XDG_RUNTIME_DIR": str(d / "run"), "EAR": str(d), "LANG": "C.UTF-8",
               "NYXUS_BEAT_ENGINE": str(d / "engine"), "QT_QPA_PLATFORM": "offscreen", "PYTHONDONTWRITEBYTECODE": "1",
               "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent",
               "PULSE_SERVER": "unix:/nonexistent", "PIPEWIRE_REMOTE": "/nonexistent"}
        self.log = open(d / "log", "wb")
        self.p = subprocess.Popen(["qs", "-p", str(d / "shell")], env=env, stdout=self.log, stderr=subprocess.STDOUT, start_new_session=True)

    def text(self):
        return re.sub(r"\x1b\[[0-9;]*m", "", (self.dir / "log").read_text(errors="replace"))

    def engine(self, there):
        a, b = self.dir / "engine.off", self.dir / "engine"
        if there and a.exists():
            a.rename(b)
        if not there and b.exists():
            b.rename(a)

    def route(self, *lines):
        (self.dir / "route").write_text("\n".join(lines) + "\n")
        with open(self.dir / "events", "a") as f:
            f.write("x")

    def alive(self, which):
        f = self.dir / (which + ".pids")
        out = []
        for pid in (f.read_text().split() if f.exists() else []):
            try:
                if pathlib.Path("/proc", pid, "stat").read_text().rsplit(")", 1)[1].split()[0] != "Z":
                    out.append(int(pid))
            except OSError:
                pass
        return out

    def rows(self, since=0):
        r = [(int(a), int(n), v) for a, n, v in re.findall(r"EAR (\d+) (\d+) (\S+)", self.text())]
        return [x for x in r if x[0] >= since]

    def until(self, cond, limit):
        end = time.time() + limit
        while time.time() < end:
            if cond():
                return True
            time.sleep(.1)
        return False

    def hear(self, seconds):
        """The levels of the next seconds: how many came from each source, and how often they took turns."""
        t = int(time.time() * 1000)
        time.sleep(seconds)
        r = self.rows(t)
        return {"engine": sum(x[1] == 384 for x in r), "cava": sum(x[1] == 12 for x in r), "none": sum(x[1] == 0 for x in r),
                "turns": sum(a[1] != b[1] for a, b in zip(r, r[1:])), "values": len({x[2] for x in r})}

    def end(self):
        try:
            os.killpg(self.p.pid, signal.SIGTERM)
            self.p.wait(8)
        except (ProcessLookupError, subprocess.TimeoutExpired):
            pass
        try:
            os.killpg(self.p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        self.log.close()
        shutil.rmtree(self.dir, ignore_errors=True)


def only_engine(s, what):
    h = s.hear(2.5)
    ok(h["engine"] > 60 and h["cava"] == 0 and h["turns"] == 0, what + ": every level comes from the engine, 0 changes of source", h)
    ok(len(s.alive("engine")) == 1 and not s.alive("cava"), what + ": one engine runs and no cava", (s.alive("engine"), s.alive("cava")))


def engine_there():
    s = Session()
    try:
        ok(s.until(lambda: "READY true" in s.text(), 20), "the shell's Beat starts", s.text()[-300:])
        time.sleep(2.5)
        ok(not s.rows() and not s.alive("cava") and not s.alive("engine"), "nothing plays: no level, no engine, no cava", (len(s.rows()), s.alive("cava"), s.alive("engine")))
        s.route("out-a.monitor", "1", "ok")
        ok(s.until(lambda: any(x[1] == 384 for x in s.rows()), 10), "a song starts: the engine is heard")
        time.sleep(1)
        only_engine(s, "a song plays")

        s.engine(False)
        for pid in s.alive("engine"):
            os.kill(pid, signal.SIGKILL)
        ok(s.until(lambda: bool(s.alive("cava")), 5), "the engine dies during the song: cava takes over")
        time.sleep(.5)
        h = s.hear(1.5)
        ok(h["cava"] > 30 and h["engine"] == 0 and h["values"] > 3, "without the engine the levels go on and move", h)
        s.engine(True)
        ok(s.until(lambda: bool(s.rows()) and s.rows()[-1][1] == 384, 15), "the engine comes back by itself")
        time.sleep(1)
        only_engine(s, "the engine is back")

        t = int(time.time() * 1000)
        s.route("out-b.monitor", "1", "ok")
        time.sleep(3)
        r = [x for x in s.rows(t) if x[1]]
        gap = max([b[0] - a[0] for a, b in zip(r, r[1:])] or [99999])
        ok(gap < 2000, "another output during the song: the levels go on (longest pause %d ms)" % gap, gap)
        only_engine(s, "on the other output")

        s.route("out-b.monitor", "0", "paused")
        ok(s.until(lambda: s.rows()[-1][1] == 0 and not s.alive("cava"), 5), "the song stops: no level and no cava", (s.rows()[-1], s.alive("cava")))
        h = s.hear(1.5)
        ok(h["engine"] + h["cava"] == 0 and not s.alive("cava"), "and it stays quiet", h)
        s.route("out-b.monitor", "1", "ok")
        time.sleep(3)
        only_engine(s, "the next song")
    finally:
        s.end()


def engine_missing():
    s = Session(engine=False)
    try:
        ok(s.until(lambda: "READY true" in s.text(), 20), "without an engine: Beat starts", s.text()[-300:])
        time.sleep(1)
        s.route("out-a.monitor", "1", "ok")
        ok(s.until(lambda: any(x[1] == 12 for x in s.rows()), 8), "without an engine: a song is heard through cava")
        time.sleep(.5)
        h = s.hear(1.5)
        ok(h["cava"] > 30 and h["turns"] == 0 and h["values"] > 3 and len(s.alive("cava")) == 1, "without an engine: the levels move, from one cava", (h, s.alive("cava")))
        s.route("out-a.monitor", "0", "paused")
        ok(s.until(lambda: not s.alive("cava") and s.rows()[-1][1] == 0, 5), "without an engine: the song stops and cava with it", s.alive("cava"))
        time.sleep(3)
        ok(not s.alive("cava"), "without an engine: cava does not come back while nothing plays", s.alive("cava"))
    finally:
        s.end()


if __name__ == "__main__":
    if not shutil.which("qs"):
        print("no qs on this machine")
        sys.exit(77)
    engine_there()
    engine_missing()
    print("%d fault(s)" % len(FAILS))
    sys.exit(1 if FAILS else 0)
