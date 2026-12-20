#!/usr/bin/env python3
"""Unit tests for bin/nyxus-shell-fallback's non-GTK logic (Q-009): reason/status text,
the supervisor pid check, Restart (SIGUSR1 to a real supervisor only; a NEW supervisor
with the handed-over command line when the old one is gone), and Sign out's fallback
chain. Fakes live in a private temp dir on PATH; no display, no real hyprctl/loginctl.
Run: python3 tests/test-shell-fallback-card.py   (exit 0 = PASS)"""
import sys
sys.dont_write_bytecode = True     # never leave a __pycache__ in bin/
import importlib.machinery
import importlib.util
import json
import os
import signal
import stat
import subprocess
import sys
import shutil
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
CARD = os.path.join(HERE, "..", "bin", "nyxus-shell-fallback")
loader = importlib.machinery.SourceFileLoader("nyxus_shell_fallback", CARD)
spec = importlib.util.spec_from_loader("nyxus_shell_fallback", loader)
card = importlib.util.module_from_spec(spec)
loader.exec_module(card)

PASS = FAIL = 0


def check(cond, what):
    global PASS, FAIL
    if cond:
        PASS += 1
        print("ok    " + what)
    else:
        FAIL += 1
        print("FAIL  " + what)


def write_exe(path, body):
    with open(path, "w") as fh:
        fh.write(body)
    os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)


def wait_file(path, secs=5.0):
    end = time.time() + secs
    while time.time() < end:
        if os.path.exists(path) and os.path.getsize(path) > 0:
            return True
        time.sleep(0.05)
    return False


T = tempfile.mkdtemp(prefix="q009-card.", dir=os.environ.get("TMPDIR"))
BIN = os.path.join(T, "bin")
os.makedirs(BIN)
os.environ["PATH"] = BIN + ":/usr/bin:/bin"
state = os.path.join(T, "state.json")
started = []

# ── text ─────────────────────────────────────────────────────────────────────
check(card.reason_line({}) == "The desktop shell is not running.", "reason: no state")
r = card.reason_line({"rc": 139, "ran": 0, "streak": 3})
check("crashed (memory fault) 3 times in a row" in r and "less than a second" in r, "reason: rc 139, streak 3, ran 0 -> %r" % r)
check("ended on signal 10" in card.reason_line({"rc": 138, "ran": 5, "streak": 1}), "reason: unknown signal rc 138")
check("2 minutes" in card.reason_line({"rc": 1, "ran": 150, "streak": 1}), "reason: long run in minutes")
now = time.time()
fake_sup_state = {"phase": "waiting", "next_at": int(now) + 27, "sup": os.getpid()}
check("supervisor is not running" in card.status_line(fake_sup_state, now, False),
      "status: a pid that is not nyxus-shell-supervisor counts as no supervisor")

# ── supervisor pid check + Restart via SIGUSR1 ───────────────────────────────
sup_script = os.path.join(BIN, "nyxus-shell-supervisor")
got = os.path.join(T, "usr1.got")
write_exe(sup_script, "#!/bin/bash\ntrap 'echo usr1 > %s' USR1\nwhile :; do sleep 0.1; done\n" % got)
fake = subprocess.Popen(["bash", sup_script])
started.append(fake)
time.sleep(0.3)
check(card.supervisor_alive(fake.pid), "supervisor_alive: real nyxus-shell-supervisor pid")
stranger = subprocess.Popen(["sleep", "30"])
started.append(stranger)
for pid in (stranger.pid, 1, 0, -5, 999999):
    check(not card.supervisor_alive(pid), "supervisor_alive: rejects pid %d" % pid)
with open(state, "w") as fh:
    json.dump({"phase": "waiting", "sup": stranger.pid}, fh)
# stranger pid in the state: must NOT be signalled; falls to "start a new supervisor"
newsup_log = os.path.join(T, "newsup.json")
os.rename(sup_script, sup_script + ".bak")
write_exe(sup_script, "#!/usr/bin/env python3\nimport json,os,sys\njson.dump({'argv':sys.argv[1:],"
          "'plugins':os.environ.get('QT_QPA_GENERIC_PLUGINS'),'cmdline':os.environ.get('NYXUS_SHELL_CMDLINE')},"
          "open(%r,'w'))\n" % newsup_log)
os.environ["NYXUS_SHELL_CMDLINE"] = "qs --log-rules quickshell.a=false\\;quickshell.network.\\*.debug=false -p /x\\ y/shell.qml "
os.environ["QT_QPA_GENERIC_PLUGINS"] = "other,nyxustranslator"
ok, err, new = card.restart_shell(state)
check(stranger.poll() is None, "restart: stranger pid from the state file was not signalled")
check(ok and new and not err, "restart: no live supervisor -> a new one is started (ok=%s new=%s err=%r)" % (ok, new, err))
if wait_file(newsup_log):
    rec = json.load(open(newsup_log))
    check(rec["argv"] == ["qs", "--log-rules", "quickshell.a=false;quickshell.network.*.debug=false", "-p", "/x y/shell.qml"],
          "new supervisor gets the exact supervised command line: %r" % rec["argv"])
    check(rec["plugins"] == "other", "new supervisor env: translator plugin not listed twice (%r)" % rec["plugins"])
    check(rec["cmdline"] is None, "new supervisor env: NYXUS_SHELL_CMDLINE not passed on")
else:
    check(False, "new supervisor never ran")
os.environ.pop("NYXUS_SHELL_CMDLINE")
os.remove(newsup_log)
check(card.supervisor_argv("/s") == ["/s", "qs"], "no handed-over command line -> plain qs")
os.rename(sup_script + ".bak", sup_script)
with open(state, "w") as fh:
    json.dump({"phase": "waiting", "sup": fake.pid}, fh)
ok, err, new = card.restart_shell(state)
check(ok and not new and wait_file(got), "restart: live supervisor gets SIGUSR1 (ok=%s new=%s)" % (ok, new))
with open(state, "w") as fh:
    fh.write("garbage{")
os.rename(sup_script, sup_script + ".off")
ok, err, new = card.restart_shell(state)
check(not ok and "not installed" in err, "restart: garbage state + no supervisor installed -> clear error")
os.rename(sup_script + ".off", sup_script)

# ── Sign out chain ───────────────────────────────────────────────────────────
calls = os.path.join(T, "calls.txt")
write_exe(os.path.join(BIN, "hyprctl"), "#!/bin/sh\necho \"hyprctl $*\" >> %s\necho 'error: no instance'\nexit 0\n" % calls)
write_exe(os.path.join(BIN, "loginctl"), "#!/bin/sh\necho \"loginctl $*\" >> %s\nexit 0\n" % calls)
os.environ["XDG_SESSION_ID"] = "7"
check(card.sign_out() == "", "sign out: hyprctl answers 'error' -> loginctl terminate-session succeeds")
log = open(calls).read()
check("hyprctl dispatch exit" in log and "loginctl terminate-session 7" in log, "sign out: both tried in order")
write_exe(os.path.join(BIN, "loginctl"), "#!/bin/sh\nexit 1\n")
check("did not work" in card.sign_out(), "sign out: everything fails -> a message, not silence")
write_exe(os.path.join(BIN, "hyprctl"), "#!/bin/sh\necho \"hyprctl $*\" >> %s\necho ok\nexit 0\n" % calls)
check(card.sign_out() == "", "sign out: hyprctl ok -> done")

for p in started:
    if p.poll() is None:
        p.send_signal(signal.SIGTERM)
        p.wait(timeout=5)
shutil.rmtree(T, ignore_errors=True)
print("---- %d passed, %d failed" % (PASS, FAIL))
print("PASS" if FAIL == 0 else "FAILED")
sys.exit(0 if FAIL == 0 else 1)
