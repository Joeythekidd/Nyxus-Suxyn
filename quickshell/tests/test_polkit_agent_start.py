#!/usr/bin/env python3
"""test_polkit_agent_start.py — the polkit agent watchdog (scripts/nyxus-polkit-agent-start, acc-polkit).

The rule under test: the session is NEVER left without a password prompt. Each scenario runs the real
launcher with a SEALED PATH (a stub dir only: a fake `qs` agent, a log-only `systemctl`, and links to a
few harmless coreutils). Nothing here can reach polkit, D-Bus, systemd or sudo.

    python3 -I tests/test_polkit_agent_start.py
"""
import os
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "..", "scripts", "nyxus-polkit-agent-start")
SH = "/bin/sh"
# harmless helpers the launcher uses; privileged tools are deliberately NOT linked
COREUTILS = ["dirname", "date", "mkdir", "cat", "tr", "grep", "sleep", "timeout", "rm"]
REFUSE = ["sudo", "pkexec", "run0", "doas", "busctl", "gdbus", "hyprpolkitagent"]

FAKE_QS = r"""#!/bin/sh
# fake qs: `qs -n -p FILE` = the agent (sleeps); `qs ipc --pid P call polkit state` = its answer
D="$FAKE_DIR"
if [ "$1" = ipc ]; then
    m=$(cat "$D/mode")
    echo "ipc $*" >> "$D/ipc.log"
    case "$m" in
        hang) sleep 30 ;;
        *) echo "$m" ;;
    esac
    exit 0
fi
echo "$$" > "$D/agent.pid"
echo "agent $*" >> "$D/ipc.log"
[ "$(cat "$D/mode")" = die ] && exit 1
exec sleep 1000
"""
FAKE_SYSTEMCTL = """#!/bin/sh
echo "systemctl $*" >> "$FAKE_DIR/systemctl.log"
exit 0
"""
REFUSER = """#!/bin/sh
echo "REFUSED $0 $*" >> "$FAKE_DIR/refused.log"
exit 99
"""


def write_exec(path, body):
    with open(path, "w") as f:
        f.write(body)
    os.chmod(path, stat.S_IRWXU)


class Env:
    def __init__(self, mode="registered", qml=True, test_env=False):
        self.dir = tempfile.mkdtemp(prefix="pk-agent-test-")
        self.stub = os.path.join(self.dir, "stub")
        os.mkdir(self.stub)
        for c in COREUTILS:
            real = shutil.which(c)
            assert real, c
            os.symlink(real, os.path.join(self.stub, c))
        write_exec(os.path.join(self.stub, "qs"), FAKE_QS)
        write_exec(os.path.join(self.stub, "systemctl"), FAKE_SYSTEMCTL)
        for r in REFUSE:
            write_exec(os.path.join(self.stub, r), REFUSER)
        self.qml = os.path.join(self.dir, "polkit-agent.qml")
        if qml:
            open(self.qml, "w").write("// stand-in\n")
        self.set_mode(mode)
        self.env = {
            "PATH": self.stub, "HOME": self.dir, "FAKE_DIR": self.dir,
            "NYXUS_POLKIT_AGENT_QML": self.qml, "NYXUS_POLKIT_RUN_DIR": os.path.join(self.dir, "run"),
            "NYXUS_POLKIT_LOG": os.path.join(self.dir, "agent.log"),
            "NYXUS_POLKIT_POLL": "1", "NYXUS_POLKIT_MISSES": "2", "NYXUS_POLKIT_PING_TIMEOUT": "1",
            "NYXUS_POLKIT_REG_WAIT": "6",
        }
        if test_env:
            self.env["NYXUS_POLKIT_TEST"] = "1"
        self.proc = None

    def set_mode(self, m):
        open(os.path.join(self.dir, "mode"), "w").write(m + "\n")

    def start(self, *args):
        self.proc = subprocess.Popen([SH, SCRIPT, *args], env=self.env, cwd=self.dir,
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        return self.proc

    def run(self, *args):
        return subprocess.run([SH, SCRIPT, *args], env=self.env, cwd=self.dir, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True, timeout=20)

    def read(self, name):
        p = os.path.join(self.dir, name)
        return open(p).read() if os.path.exists(p) else ""

    def state(self):
        return self.read("run/nyxus-polkit-agent.state")

    def agent_pid(self):
        t = self.read("agent.pid").strip()
        return int(t) if t else None

    def wait_for(self, pred, secs):
        t0 = time.time()
        while time.time() - t0 < secs:
            if pred():
                return True
            time.sleep(0.1)
        return pred()

    def done(self):
        if self.proc and self.proc.poll() is None:
            self.proc.kill()
            self.proc.wait()
        a = self.agent_pid()
        if a and alive(a):
            os.kill(a, signal.SIGKILL)
        assert "REFUSED" not in self.read("refused.log"), self.read("refused.log")
        shutil.rmtree(self.dir)


def alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    # a zombie is not alive
    try:
        with open(f"/proc/{pid}/stat") as f:
            return f.read().split()[2] != "Z"
    except FileNotFoundError:
        return False


STARTED_STOCK = "systemctl --user start hyprpolkitagent.service"
STOPPED_STOCK = "systemctl --user stop hyprpolkitagent.service"
FAILS = []


def check(name, cond, detail=""):
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else "  -- " + detail))
    if not cond:
        FAILS.append(name)


def t_healthy_then_frozen():
    e = Env("registered")
    try:
        e.start()
        ok = e.wait_for(lambda: e.state().startswith("nyxus"), 6)
        check("registered agent: state nyxus", ok, e.state() + e.read("agent.log"))
        check("registered agent: stock agent stopped first, not started",
              STOPPED_STOCK in e.read("systemctl.log") and STARTED_STOCK not in e.read("systemctl.log"),
              e.read("systemctl.log"))
        pid = e.agent_pid()
        e.set_mode("hang")                      # the agent stops answering IPC (frozen)
        ok = e.wait_for(lambda: e.state().startswith("stock"), 12)
        check("frozen agent: falls back to stock", ok and STARTED_STOCK in e.read("systemctl.log"),
              e.state() + e.read("agent.log"))
        check("frozen agent: its own agent pid ended", e.wait_for(lambda: not alive(pid), 3), str(pid))
        check("frozen agent: watchdog exits", e.wait_for(lambda: e.proc.poll() is not None, 3))
    finally:
        e.done()


def t_unregistered():
    e = Env("unregistered")
    try:
        e.start()
        ok = e.wait_for(lambda: e.state().startswith("stock"), 10)
        check("unregistered (polkitd refused): falls back", ok and STARTED_STOCK in e.read("systemctl.log"),
              e.state())
        check("unregistered: reason recorded", "did not accept" in e.state(), e.state())
    finally:
        e.done()


def t_agent_crash():
    e = Env("registered")
    try:
        e.start()
        e.wait_for(lambda: e.state().startswith("nyxus"), 6)
        pid = e.agent_pid()
        os.kill(pid, signal.SIGKILL)            # the agent crashes
        ok = e.wait_for(lambda: e.state().startswith("stock"), 6)
        check("agent crash: falls back", ok and "agent exited" in e.state(), e.state())
    finally:
        e.done()


def t_dies_at_start():
    e = Env("die")
    try:
        e.start()
        ok = e.wait_for(lambda: e.state().startswith("stock"), 6)
        check("agent dies at start: falls back", ok and STARTED_STOCK in e.read("systemctl.log"), e.state())
    finally:
        e.done()


def t_missing_qml():
    e = Env("registered", qml=False)
    try:
        r = e.run()
        check("no polkit-agent.qml: stock started at once",
              r.returncode == 0 and STARTED_STOCK in e.read("systemctl.log") and "not found" in e.state(),
              r.stdout + e.state())
        check("no polkit-agent.qml: stock agent never stopped", STOPPED_STOCK not in e.read("systemctl.log"))
    finally:
        e.done()


def t_never_answers():
    e = Env("hang")
    try:
        e.start()
        ok = e.wait_for(lambda: e.state().startswith("stock"), 14)
        check("agent never answers at start: falls back after the wait", ok and "not registered" in e.state(),
              e.state())
    finally:
        e.done()


def t_stock_undo():
    e = Env("registered")
    try:
        e.start()
        e.wait_for(lambda: e.state().startswith("nyxus"), 6)
        pid = e.agent_pid()
        r = e.run("--stock")
        check("--stock undo: exit 0", r.returncode == 0, r.stdout)
        check("--stock undo: agent ended + watchdog gone",
              e.wait_for(lambda: not alive(pid) and e.proc.poll() is not None, 4))
        check("--stock undo: stock agent started", STARTED_STOCK in e.read("systemctl.log"))
        st = e.run("--status")
        check("--status after undo", "stock" in st.stdout and "watchdog not running" in st.stdout, st.stdout)
    finally:
        e.done()


def t_session_end():
    e = Env("registered")
    try:
        e.start()
        e.wait_for(lambda: e.state().startswith("nyxus"), 6)
        pid = e.agent_pid()
        e.proc.send_signal(signal.SIGTERM)
        check("session end (TERM): agent ended", e.wait_for(lambda: not alive(pid), 4))
        check("session end (TERM): stock NOT started", STARTED_STOCK not in e.read("systemctl.log"),
              e.read("systemctl.log"))
    finally:
        e.done()


def t_single_instance():
    e = Env("registered")
    try:
        e.start()
        e.wait_for(lambda: e.state().startswith("nyxus"), 6)
        r = e.run()
        check("second launcher: exits, first keeps running",
              r.returncode == 0 and "already running" in r.stdout and e.proc.poll() is None, r.stdout)
    finally:
        e.done()


def t_test_state():
    e = Env("test")
    try:
        e.start()
        ok = e.wait_for(lambda: e.state().startswith("stock"), 14)
        check("'test' answer on a real session = not healthy (falls back)", ok, e.state())
    finally:
        e.done()
    e = Env("test", test_env=True)
    try:
        e.start()
        ok = e.wait_for(lambda: e.state().startswith("nyxus"), 6)
        check("'test' answer with NYXUS_POLKIT_TEST=1 = healthy", ok, e.state())
    finally:
        e.done()


if __name__ == "__main__":
    for t in (t_healthy_then_frozen, t_unregistered, t_agent_crash, t_dies_at_start, t_missing_qml,
              t_never_answers, t_stock_undo, t_session_end, t_single_instance, t_test_state):
        t()
    print(f"{'FAIL' if FAILS else 'OK'}: {len(FAILS)} failed")
    sys.exit(1 if FAILS else 0)
