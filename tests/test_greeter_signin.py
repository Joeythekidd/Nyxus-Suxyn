#!/usr/bin/env python3
"""T-0218: the sign-in card signs in. The whole way, with nothing real at the far end.

The real card (composed by scripts/install-greeter.sh into a scratch folder) talks to the real helper
(libexec/nyxus-greet-auth), and that talks to a pretend login service in this file, over greetd's own protocol. The
pretend service knows one made-up user and password, starts nothing, and writes down what it was asked.

  1. a wrong password is refused: the card says so, empties the field and can be used again, and no session is asked for;
  2. the right password is accepted: the card leaves, and only then is the session asked for, once;
  3. the password reaches the service and appears nowhere else: not in the log, not on a command line.

A timer in the scratch copy types for the person; the tree's files are not touched. No screen, no bus, no real greetd.
"""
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

repo = pathlib.Path(__file__).resolve().parent.parent
USER, WRONG, RIGHT = "newuser", "w" + os.urandom(9).hex(), "r" + os.urandom(9).hex()      # made for this run only
bad = 0


def ok(cond, what, got=""):
    global bad
    bad += not cond
    print(("ok   " if cond else "FAIL ") + what + ("" if cond else "  [%s]" % (got,)))
    return bool(cond)


class Service(threading.Thread):
    """greetd's side of the talk: create_session, one secret question, start_session."""

    def __init__(self, path):
        super().__init__(daemon=True)
        self.asked, self.sock = [], socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.bind(str(path)); self.sock.listen(4)

    def run(self):
        while True:
            try: conn, _ = self.sock.accept()
            except OSError: return
            threading.Thread(target=self.talk, args=(conn,), daemon=True).start()

    def talk(self, conn):
        f = conn.makefile("rwb")
        def say(o):
            b = json.dumps(o).encode(); f.write(struct.pack("=I", len(b)) + b); f.flush()
        while True:
            head = f.read(4)
            if len(head) < 4: return
            m = json.loads(f.read(struct.unpack("=I", head)[0])); self.asked.append(m)
            kind = m.get("type")
            if kind == "create_session": say({"type": "auth_message", "auth_message_type": "secret", "auth_message": "Password:"})
            elif kind == "post_auth_message_response" and m.get("response") != RIGHT: say({"type": "error", "error_type": "auth_error", "description": "pam_authenticate: AUTH_ERR"})
            else: say({"type": "success"})


DRIVER = """
    Timer {   // the test's hands
        property int step: 0; property int t: 0
        running: true; repeat: true; interval: 100
        function say(w) { console.log("SIGNIN " + w + " " + JSON.stringify({ bad: root.status === "bad", busy: root.busy, left: root.unlocking, empty: pw.text.length === 0, usable: pw.enabled && pw.visible })); }
        onTriggered: {
            t++;
            if (step === 0 && t > 15) { say("start"); pw.text = "%s"; root.submit(); step = 1; }
            else if (step === 1 && !root.busy) { say("wrong"); step = 2; t = 0; }
            else if (step === 2 && t > 8) { SHOT step = 3; t = 0; }
            else if (step === 3 && t > 5) { pw.text = "%s"; root.submit(); step = 4; }
            else if (step === 4 && !root.busy) { say("right"); step = 5; t = 0; }
            else if (step === 5 && t > 15) { say("end"); step = 6; }
        }
    }
""" % (WRONG, RIGHT)


def main():
    if not all(shutil.which(t) for t in ("qs", "cage", "rsync")):
        print("SKIP: needs qs, cage and rsync"); return 0
    work = pathlib.Path(tempfile.mkdtemp(prefix="gs-", dir="/tmp"))      # short: a socket path has 107 bytes
    proc = None
    try:
        dest, stub, run = work / "g", work / "stub", work / "r"
        (work / "h/.config").mkdir(parents=True); stub.mkdir(); run.mkdir(mode=0o700)
        for tool in ("loginctl", "systemctl", "udevadm", "nyxus-brightness", "nyxus-set-wallpaper", "hyprctl"):
            (stub / tool).write_text("#!/bin/sh\necho '[]'\n"); (stub / tool).chmod(0o755)
        env = {"PATH": "%s:/usr/bin" % stub, "LANG": "C.UTF-8", "HOME": str(work / "h"), "USER": USER, "TMPDIR": str(work), "XDG_RUNTIME_DIR": str(run),
               "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/b", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/b"}
        r = subprocess.run(["bash", str(repo / "scripts/install-greeter.sh"), "--install"], env=dict(env, NYXUS_GREETER_DEST=str(dest)), cwd=work, capture_output=True, text=True)
        if not ok(r.returncode == 0, "the sign-in screen is composed into a scratch folder", (r.stdout + r.stderr)[-300:]): return 1
        g = dest / "Greeter.qml"; src = g.read_text(encoding="utf-8")
        mark = "    // ── the watchdog"
        ok(src.count(mark) == 1, "there is a place for the test's hands in the scratch copy", src.count(mark))
        shot = os.environ.get("GREETER_SIGNIN_SHOT", "")
        grab = 'panel.grabToImage(function (r) { r.saveToFile("%s"); });' % shot if shot else ""
        g.write_text(src.replace(mark, DRIVER.replace("SHOT", grab) + mark), encoding="utf-8")

        svc = Service(work / "s"); svc.start()
        env.update({"WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland", "NYXUS_LOOK": "ice",
                    "NYXUS_GREET_BLEED": "on", "NYXUS_GREET_USER": USER, "NYXUS_GREET_USERS": USER, "GREETD_SOCK": str(work / "s"),
                    "NYXUS_GREET_AUTH": str(repo / "libexec/nyxus-greet-auth"), "QT_LOGGING_RULES": "qt.qpa.*=false"})
        log, seen, lines = work / "log", {}, set()
        with open(log, "wb") as out:
            proc = subprocess.Popen(["cage", "--", "qs", "-p", str(dest / "shell.qml")], env=env, cwd=work, stdout=out, stderr=subprocess.STDOUT, start_new_session=True)
        t0 = time.time()
        while time.time() - t0 < 45 and proc.poll() is None and "end" not in seen:
            for m in re.finditer(r"SIGNIN (\w+) (\{.*?\})", log.read_text(errors="replace")): seen[m.group(1)] = json.loads(m.group(2))
            for p in pathlib.Path("/proc").glob("[0-9]*/cmdline"):
                try: c = p.read_bytes()
                except OSError: continue
                if WRONG.encode() in c or RIGHT.encode() in c: lines.add(c[:80])
            time.sleep(0.1)
        text = log.read_text(errors="replace")
        kinds = [m.get("type") for m in svc.asked]
        if not ok("end" in seen, "the card came up and went through both tries (%.0f s)" % (time.time() - t0), text[-600:]): return 1
        ok(seen["start"]["usable"] and not seen["start"]["bad"], "at the start the field can be typed in", seen["start"])
        ok(seen["wrong"]["bad"] and seen["wrong"]["empty"] and seen["wrong"]["usable"] and not seen["wrong"]["left"], "a wrong password is refused, said so, and the field is empty and ready", seen["wrong"])
        ok(seen["right"]["left"] and not seen["right"]["bad"], "the right password is accepted after it", seen["right"])
        answers = [m.get("response") for m in svc.asked if m.get("type") == "post_auth_message_response"]
        ok(answers == [WRONG, RIGHT], "the service was given each password once, in order", len(answers))
        ok([m.get("username") for m in svc.asked if m.get("type") == "create_session"] == [USER, USER], "for the user on the card")
        ok(kinds.count("start_session") == 1 and kinds[-1] == "start_session", "the session is asked for once, and last", kinds)
        ok(WRONG not in text and RIGHT not in text and not lines, "no password is in the log or on a command line", sorted(lines))
        errs = [l for l in text.split("\n") if re.search(r"TypeError|ReferenceError|Failed to load|Cannot assign", l)]
        ok(not errs, "no error line", errs[:3])
        return 0
    finally:
        if proc is not None and proc.poll() is None:
            os.killpg(proc.pid, signal.SIGTERM)
            try: proc.wait(timeout=5)
            except subprocess.TimeoutExpired: os.killpg(proc.pid, signal.SIGKILL)
        shutil.rmtree(work, ignore_errors=True)


rc = main()
print("\ntest_greeter_signin: " + ("PASS" if not (bad or rc) else "%d FAILED" % max(bad, 1)))
sys.exit(1 if bad or rc else 0)
