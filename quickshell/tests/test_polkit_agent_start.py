#!/usr/bin/env python3
"""test_polkit_agent_start.py — the polkit agent watchdog (scripts/nyxus-polkit-agent-start, acc-polkit).

The rule under test: the session is NEVER left without a password prompt. Each scenario runs the real
launcher with a SEALED PATH (a stub dir only: a fake `qs` agent, a fake stock agent binary (a copy of
bash, so argv[0] and the executable are its own path, as with the real one), a REFUSING
`systemctl` (12-13: the stock agent is never started or stopped through the systemd user unit, which
polkit binds to a stale session), and links to a few harmless coreutils). Nothing here can reach polkit, D-Bus, systemd or sudo.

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
COREUTILS = ["dirname", "date", "mkdir", "cat", "tr", "grep", "sleep", "timeout", "rm", "id", "readlink", "env"]
REFUSE = ["sudo", "pkexec", "run0", "doas", "busctl", "gdbus", "hyprpolkitagent", "systemctl"]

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
echo "BEAT_OFF=${NYXUS_BEAT_OFF:-} LOOK_OFF=${NYXUS_LOOK_OFF:-}" > "$D/agent.env"
[ "$(cat "$D/mode")" = die ] && exit 1
exec sleep 1000
"""
# what the fake stock agent does (sourced through BASH_ENV by the bash copy standing in for it)
FAKE_STOCK = """echo "$$ stock started env=$__EGL_VENDOR_LIBRARY_FILENAMES" >> "$FAKE_DIR/stock.log"
echo "$$" >> "$FAKE_DIR/stock.pids"
[ -f "$FAKE_DIR/stock.dies" ] && exit 1
while :; do sleep 1; done
"""
# fake hyprctl: -i SIG dispatch exec CMD. "ok" runs CMD the way the compositor would (its own session env),
# "nothing" says ok and starts nothing, "fail" cannot reach Hyprland
FAKE_HYPRCTL = r"""#!/bin/sh
echo "$*" >> "$FAKE_DIR/hyprctl.log"
case "$(cat "$FAKE_DIR/hyprctl.mode")" in
    fail) echo "HYPRLAND_INSTANCE_SIGNATURE not set!" >&2; exit 1 ;;
    nothing) echo ok; exit 0 ;;
esac
HYPRLAND_INSTANCE_SIGNATURE="$2" WAYLAND_DISPLAY=wayland-test /bin/sh -c "$5" </dev/null >/dev/null 2>&1 &
echo ok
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
        self.stock_bin = os.path.join(self.dir, "hyprpolkitagent")
        shutil.copy(shutil.which("bash"), self.stock_bin)
        open(os.path.join(self.dir, "stock.sh"), "w").write(FAKE_STOCK)
        self.cg = os.path.join(self.dir, "cg")
        os.mkdir(self.cg)
        self.set_cgroup("default", SESSION_CG)
        os.mkdir(os.path.join(self.dir, "xdg"))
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
            "NYXUS_POLKIT_REG_WAIT": "6", "NYXUS_POLKIT_STOCK_BIN": self.stock_bin,
            "NYXUS_POLKIT_SETTLE": "0.4", "NYXUS_POLKIT_CGROUP_DIR": self.cg,
            "BASH_ENV": os.path.join(self.dir, "stock.sh"), "XDG_RUNTIME_DIR": os.path.join(self.dir, "xdg"),
            "WAYLAND_DISPLAY": "wayland-test", "HYPRLAND_INSTANCE_SIGNATURE": "sig-test",
        }
        self.others = []
        if test_env:
            self.env["NYXUS_POLKIT_TEST"] = "1"
        self.proc = None

    def set_cgroup(self, who, line):
        open(os.path.join(self.cg, str(who)), "w").write(line + "\n")

    def hyprctl(self, mode):
        write_exec(os.path.join(self.stub, "hyprctl"), FAKE_HYPRCTL)
        open(os.path.join(self.dir, "hyprctl.mode"), "w").write(mode + "\n")

    def live_instance(self, sig="sig-test"):
        d = os.path.join(self.dir, "xdg", "hypr", sig)
        os.makedirs(d)
        open(os.path.join(d, "hyprland.lock"), "w").write(f"{os.getpid()}\nwayland-test\n")

    def tty(self):
        del self.env["WAYLAND_DISPLAY"], self.env["HYPRLAND_INSTANCE_SIGNATURE"]

    def spawn_stock(self, **env):
        """A stock agent somebody else started (a process this test owns)."""
        n = self.stock_started()
        p = subprocess.Popen([self.stock_bin], env={**self.env, **env}, cwd=self.dir, stdin=subprocess.DEVNULL)
        self.others.append(p)
        self.wait_for(lambda: self.stock_started() == n + 1, 3)
        return p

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

    def stock_pids(self):
        return [int(x) for x in self.read("stock.pids").split()]

    def stock_started(self):
        return len(self.stock_pids())

    def wait_for(self, pred, secs):
        t0 = time.time()
        while time.time() - t0 < secs:
            if pred():
                return True
            time.sleep(0.1)
        return pred()

    def done(self):
        for p in self.others:
            if p.poll() is None:
                p.kill()
            p.wait()
        if self.proc and self.proc.poll() is None:
            self.proc.kill()
            self.proc.wait()
        a = self.agent_pid()
        if a and alive(a):
            os.kill(a, signal.SIGKILL)
        for sp in self.stock_pids():
            if alive(sp):
                os.kill(sp, signal.SIGKILL)
        assert "REFUSED" not in self.read("refused.log"), self.read("refused.log")
        shutil.rmtree(self.dir)


SESSION_CG = "0::/user.slice/user-1001.slice/session-5.scope"
UNIT_CG = "0::/user.slice/user-1001.slice/user@1001.service/app.slice/hyprpolkitagent.service"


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
        check("registered agent: no stock agent started, systemd unit never touched",
              e.stock_started() == 0 and "REFUSED" not in e.read("refused.log"),
              e.read("stock.log"))
        pid = e.agent_pid()
        e.set_mode("hang")                      # the agent stops answering IPC (frozen)
        ok = e.wait_for(lambda: e.state().startswith("stock"), 12)
        check("frozen agent: falls back to stock", ok and e.stock_started() == 1,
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
        check("unregistered (polkitd refused): falls back", ok and e.stock_started() == 1,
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
        check("agent dies at start: falls back", ok and e.stock_started() == 1, e.state())
    finally:
        e.done()


def t_missing_qml():
    e = Env("registered", qml=False)
    try:
        r = e.run()
        check("no polkit-agent.qml: stock started at once",
              r.returncode == 0 and e.stock_started() == 1 and "not found" in e.state(),
              r.stdout + e.state())
        check("no polkit-agent.qml: stock started directly with the iGPU env",
              "50_mesa.json" in e.read("stock.log"), e.read("stock.log"))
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
        check("--stock undo: stock agent started", e.stock_started() == 1)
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
        check("session end (TERM): stock NOT started", e.stock_started() == 0,
              e.read("stock.log"))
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


def t_replace_stock():
    # the live switch: the caller captured the running stock agent's PID; the launcher ends exactly that PID
    e = Env("registered")
    try:
        stock = e.spawn_stock()
        bystander = subprocess.Popen([SH, "-c", "while :; do sleep 1; done"], env=e.env, cwd=e.dir)
        try:
            e.wait_for(lambda: e.stock_started() == 1, 3)
            e.start("--replace-stock", str(stock.pid))
            ok = e.wait_for(lambda: stock.poll() is not None, 5)
            check("--replace-stock: the captured stock pid is ended", ok)
            check("--replace-stock: Nyxus agent then registers", e.wait_for(lambda: e.state().startswith("nyxus"), 8), e.state())
            check("--replace-stock: stock NOT restarted while Nyxus is healthy", e.stock_started() == 1)
            e.proc.send_signal(signal.SIGTERM)
            e.proc.wait(timeout=5)
            # a pid that is not a stock agent is refused (nothing killed)
            e.start("--replace-stock", str(bystander.pid))
            ok = e.wait_for(lambda: "left alone" in e.read("agent.log"), 5)
            check("--replace-stock: a non-stock pid is left alone", ok and bystander.poll() is None, e.read("agent.log"))
            e.proc.send_signal(signal.SIGTERM)
            e.proc.wait(timeout=5)
        finally:
            for pr in (stock, bystander):
                if pr.poll() is None:
                    pr.kill()
                pr.wait()
    finally:
        e.done()


def t_uncaptured_stock_untouched():
    # a stock agent we know nothing about keeps running; the Nyxus agent is refused -> still exactly ONE stock agent
    e = Env("unregistered")
    try:
        stock = e.spawn_stock()
        try:
            e.start()
            ok = e.wait_for(lambda: e.state().startswith("stock"), 10)
            check("uncaptured stock agent: left running", ok and stock.poll() is None, e.state())
            check("uncaptured stock agent: no second stock agent started", e.stock_started() == 1, e.read("stock.pids"))
        finally:
            stock.kill(); stock.wait()
    finally:
        e.done()


def t_own_stock_replaced_on_restart():
    # fall back (stock started by us, pid recorded), then a later start ends only that recorded pid
    e = Env("die")
    try:
        e.start()
        e.wait_for(lambda: e.state().startswith("stock"), 6)
        e.wait_for(lambda: e.stock_started() == 1, 3)
        first = e.stock_pids()[0]
        e.set_mode("registered")
        e.start()
        check("restart: the stock agent we started is ended", e.wait_for(lambda: not alive(first), 6))
        check("restart: Nyxus agent registers", e.wait_for(lambda: e.state().startswith("nyxus"), 8), e.state())
    finally:
        e.done()


# ── F2: --stock never says "started" without a running stock agent ─────────────
def no_prompt_said(r, e):
    return (r.returncode != 0 and "NO PASSWORD PROMPT IS RUNNING" in r.stdout and "TTY" in r.stdout
            and "hyprctl -i 0 dispatch exec" in r.stdout and "--status" in r.stdout
            and "running (verified)" not in r.stdout and e.state().startswith("none"))


def t_undo_from_tty_fails_loudly():
    for label, mode in (("hyprctl failing", "fail"), ("hyprctl starts nothing", "nothing"), ("no hyprctl", None)):
        for live in (False, True):
            e = Env("registered")
            try:
                e.tty()
                if mode:
                    e.hyprctl(mode)
                if live:
                    e.live_instance()
                r = e.run("--stock")
                check(f"--stock, no session env, {label}, live instance {live}: exit != 0 + TTY steps",
                      no_prompt_said(r, e) and e.stock_started() == 0, f"{r.returncode} {r.stdout} {e.state()}")
            finally:
                e.done()


def t_undo_stock_dies():
    e = Env("registered")
    try:
        open(os.path.join(e.dir, "stock.dies"), "w").close()
        r = e.run("--stock")
        check("--stock, the stock agent exits at once: exit != 0 + TTY steps", no_prompt_said(r, e),
              f"{r.returncode} {r.stdout} {e.state()}")
    finally:
        e.done()


def t_undo_from_tty_works():
    e = Env("registered")
    try:
        e.tty()
        e.live_instance()
        e.hyprctl("ok")
        r = e.run("--stock")
        check("--stock from a TTY: asks the one live Hyprland, verified running",
              r.returncode == 0 and e.stock_started() == 1 and alive(e.stock_pids()[0])
              and "-i sig-test dispatch exec" in e.read("hyprctl.log"), r.stdout + e.read("hyprctl.log"))
        st = e.run("--status")
        check("--status from a TTY reports the stock agent", "stock agent running" in st.stdout, st.stdout)
    finally:
        e.done()


def t_terminal_in_user_scope():
    # a terminal started by the user manager: a direct start would be bound to polkit's stale session
    e = Env("registered")
    try:
        e.live_instance()
        e.hyprctl("ok")
        e.set_cgroup("self", UNIT_CG)
        r = e.run("--stock")
        check("--stock from a user-manager terminal: goes through hyprctl",
              r.returncode == 0 and "dispatch exec" in e.read("hyprctl.log"), r.stdout)
    finally:
        e.done()


def t_fallback_cannot_start():
    e = Env("die")
    try:
        open(os.path.join(e.dir, "stock.dies"), "w").close()
        e.start()
        ok = e.wait_for(lambda: e.proc.poll() is not None, 15)
        check("fallback that cannot start stock: state none, exit != 0",
              ok and e.proc.returncode != 0 and e.state().startswith("none"), e.state() + e.read("agent.log"))
    finally:
        e.done()


def t_orphan_agent_ended():
    e = Env("registered")
    try:
        e.start()
        e.wait_for(lambda: e.state().startswith("nyxus"), 6)
        pid = e.agent_pid()
        check("state names the watchdog", f"watchdog={e.proc.pid}" in e.state(), e.state())
        e.proc.kill(); e.proc.wait()                # the watchdog dies, its agent is left behind
        # the fake agent execs sleep; give the recorded pid an agent's command line
        os.kill(pid, signal.SIGKILL)
        orphan = subprocess.Popen(["bash", "-c", 'exec -a qs bash -c "while :; do sleep 1; done" x "$0"', e.qml],
                                  cwd=e.dir)
        e.others.append(orphan)
        time.sleep(0.3)
        open(os.path.join(e.dir, "run", "nyxus-polkit-agent.child"), "w").write(f"{orphan.pid}\n")
        r = e.run("--stock")
        check("--stock with a dead watchdog ends the recorded orphan agent",
              r.returncode == 0 and e.wait_for(lambda: orphan.poll() is not None, 4), r.stdout)
    finally:
        e.done()


# ── F3: which process counts as "a stock agent of this session" ────────────────
def t_path_in_cmdline_is_not_an_agent():
    e = Env("registered")
    try:
        decoy = subprocess.Popen([SH, "-c", "while :; do sleep 1; done", "x", e.stock_bin, "y"], env=e.env, cwd=e.dir)
        e.others.append(decoy)
        time.sleep(0.2)
        r = e.run("--stock")
        check("a process that only mentions the path is not counted: a real agent is started",
              r.returncode == 0 and e.stock_started() == 1 and decoy.poll() is None, r.stdout)
    finally:
        e.done()


def t_other_session_agent_is_not_ours():
    for label, env, cg in (("stale session", {"HYPRLAND_INSTANCE_SIGNATURE": "sig-old"}, None),
                           ("user unit", {}, UNIT_CG)):
        e = Env("registered")
        try:
            e.live_instance()
            e.hyprctl("ok")
            other = e.spawn_stock(**env)
            if cg:
                e.set_cgroup(other.pid, cg)
            r = e.run("--stock")
            check(f"a {label} agent does not count: one is started here, the other left alone",
                  r.returncode == 0 and e.stock_started() == 2 and other.poll() is None, r.stdout)
        finally:
            e.done()


# ── F6 + minor: the agent process borrows the Theme without side effects ───────
def qml_src(name):
    return open(os.path.join(HERE, "..", name)).read()


def t_agent_has_no_side_effects():
    e = Env("registered")
    try:
        e.start()
        e.wait_for(lambda: e.state().startswith("nyxus"), 6)
        check("agent env: music tap and look push off", "BEAT_OFF=1 LOOK_OFF=1" in e.read("agent.env"),
              e.read("agent.env"))
    finally:
        e.done()
    body = qml_src("Prefs.qml").split("function applyHyprLook() {", 1)[1]
    code = [l.strip() for l in body.splitlines() if l.strip() and not l.strip().startswith("//")]
    check("Prefs.applyHyprLook returns first thing under NYXUS_LOOK_OFF",
          code[0] == 'if (Quickshell.env("NYXUS_LOOK_OFF") === "1") return;', code[0])
    sheet = qml_src("PolkitSheet.qml")
    for verb in ("details", "dismiss"):
        line = next(l for l in sheet.splitlines() if f"function {verb}()" in l)
        check(f"ipc {verb} needs developer mode", 'boolValue("developer_mode", false)) return' in line, line)


if __name__ == "__main__":
    for t in (t_healthy_then_frozen, t_unregistered, t_agent_crash, t_dies_at_start, t_missing_qml,
              t_never_answers, t_replace_stock, t_uncaptured_stock_untouched, t_own_stock_replaced_on_restart, t_stock_undo, t_session_end, t_single_instance, t_test_state,
              t_undo_from_tty_fails_loudly, t_undo_stock_dies, t_undo_from_tty_works, t_terminal_in_user_scope,
              t_fallback_cannot_start, t_orphan_agent_ended, t_path_in_cmdline_is_not_an_agent,
              t_other_session_agent_is_not_ours, t_agent_has_no_side_effects):
        t()
    print(f"{'FAIL' if FAILS else 'OK'}: {len(FAILS)} failed")
    sys.exit(1 if FAILS else 0)
