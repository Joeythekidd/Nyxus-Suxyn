#!/usr/bin/env python3
"""T-0073: nyxus-shield, and the three places that show it (Settings > Security, Settings > Privacy, Ctrl+Alt+Del).

  1. the twelve layers, each on a made-up hardened computer and a made-up exposed one, plus the cases in between that
     are easy to get wrong (nothing here reads this machine: the fake answers every question the tool asks)
  2. the score, the grade and the headline
  3. ports: LOOPBACK_SAFE against LAN_EXPOSED, whose socket it is, and what counts as unexpected
  4. the tool starts only the read-only programs on its list, and can never become root
  5. the lockdown script and the hardening bundle: --dry-run changes nothing, --apply then --undo gives back every byte
     (in a scratch folder, with stand-ins for systemctl, nft, rfkill, sysctl ...; nothing reaches the real ones)
  6. the QML: it parses, it names the tool's real fields and layers, and it cannot run what it only shows
  7. the real pages, headless, fed by a stand-in nyxus-shield: score, twelve cards, details, ports, plan, sensors.
     Part 7 needs qs and cage; without them it says SKIP for that part and the rest still counts.

Run: PYTHONDONTWRITEBYTECODE=1 python3 -B tests/test_security_shield.py     (exit 0 = PASS)
"""
import ast, datetime as dt, fnmatch, hashlib, importlib.machinery, importlib.util, io, json, os, pathlib, re, shutil, subprocess, sys, tempfile
from contextlib import redirect_stderr, redirect_stdout

repo = pathlib.Path(__file__).resolve().parent.parent
TOOL = repo / "bin/nyxus-shield"
QS = repo / "quickshell"
MINE = ["bin/nyxus-shield", "quickshell/SecurityScreen.qml", "quickshell/SetPageSecurity.qml", "quickshell/SetPagePrivacy.qml",
        "docs/SECURITY-V2.md", "tests/test_security_shield.py"]
bad = 0
def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg)
    if not cond: bad += 1

sys.dont_write_bytecode = True
_l = importlib.machinery.SourceFileLoader("nyxus_shield", str(TOOL))
S = importlib.util.module_from_spec(importlib.util.spec_from_loader("nyxus_shield", _l)); _l.exec_module(S)
NOW = dt.datetime(2026, 6, 15, 12, 0, tzinfo=dt.timezone.utc)

class Fake(S.System):
    """A made-up computer. files: path -> text / bytes; cmds: "prog arg" -> (code, text); units: name -> state."""
    def __init__(self, files=None, cmds=None, units=None, denied=(), links=None, later=None):
        super().__init__(home="/home/user")
        self.files, self.cmds, self.units = dict(files or {}), dict(cmds or {}), dict(units or {})
        self.no, self.links, self.later, self.asked, self.is_root = set(denied), dict(links or {}), later or {}, [], False
    def read(self, path):
        v = self.files.get(path); return v.decode("latin-1") if isinstance(v, bytes) else v
    def read_bytes(self, path):
        v = self.files.get(path); return v.encode() if isinstance(v, str) else v
    def denied(self, path): return path in self.no
    def _all(self):
        out = set(self.no)
        for f in self.files:
            while f != "/": out.add(f); f = os.path.dirname(f)
        return out
    def exists(self, path): return path in self._all()
    def listdir(self, path):
        if path in self.no: return []
        return sorted({p[len(path):].strip("/").split("/")[0] for p in self._all() if p.startswith(path + "/")})
    def glob(self, pattern):
        return sorted(p for p in self._all() if p.count("/") == pattern.count("/") and fnmatch.fnmatch(p, pattern))
    def realpath(self, path): return self.links.get(path, path)
    def pause(self, seconds): self.cmds.update(self.later)
    def now(self): return NOW
    def run(self, cmd, timeout=6.0):
        self.asked.append(cmd[0])
        if cmd[0] not in S.ALLOWED: raise PermissionError(cmd[0])
        return self.cmds.get(cmd[0], (127, ""))
    def unit(self, name, verb="is-active"):
        if not self.units: return "unknown"
        return self.units.get(name if verb == "is-active" else name + ":" + verb, "inactive" if verb == "is-active" else "disabled")

ZONE = '<zone%s><service name="ssh"/></zone>'
def ss(*rows): return "\n".join(rows) + "\n"
SAFE_SS = ss("tcp LISTEN 0 128 127.0.0.1:631 0.0.0.0:* uid:0 ino:1 sk:1 cgroup:/system.slice/cups.service <->",
             "tcp LISTEN 0 128 [::1]:631 [::]:* uid:0 ino:2 sk:2 cgroup:/system.slice/cups.service <->")
OPEN_SS = SAFE_SS + ss('tcp LISTEN 0 128 0.0.0.0:8000 0.0.0.0:* users:(("python3",pid=77,fd=3)) uid:1000 ino:3 sk:3 <->')
RESOLVED = "Global\n         Protocols: %s\n  resolv.conf mode: stub\n\nLink 2 (eth0)\n    Protocols: -DNSOverTLS DNSSEC=no\n"
MOUNT = "30 1 0:26 / / rw,relatime shared:1 - ext4 %s rw\n"
def node(i, cls, app, state="running", **p): return {"id": i, "type": "PipeWire:Interface:Node", "info": {"state": state, "props": {"media.class": cls, "application.name": app, **p}}}
def link(a, b): return {"id": 900 + a, "type": "PipeWire:Interface:Link", "info": {"output-node-id": a, "input-node-id": b}}
QUIET = {"privacy-watch": (0, '{"devices": ["video0"], "camera": []}'), "pw-dump": (0, "[]"), "wpctl": (0, "Volume: 0.50\n")}
SYSCTL_GOOD = {"/proc/sys/" + k.replace(".", "/"): "%d\n" % v for k, _, v, _ in S.SYSCTLS}
SYSCTL_BAD = {k: "0\n" for k in SYSCTL_GOOD}
EFI = "/sys/firmware/efi/efivars/%s-0000"
HYPRIDLE = "general {\n    before_sleep_cmd = nyxus-lock-guard\n}\n"
def snap(when): return {"/.snapshots/7/info.xml": "<snapshot><date>%s</date></snapshot>" % when.strftime("%Y-%m-%d %H:%M:%S")}
LOCKED = {"/home/user/.config/nyxus/settings.json": '{"power": {"lock_secs": 600}}', "/home/user/.config/hypr/hypridle.conf": HYPRIDLE,
          "/proc/9/comm": "hypridle\n", **snap(NOW - dt.timedelta(days=1))}

# ── 1 · each layer: (hardened computer, exposed computer) ────────────────────────────────────────────────────────────
GOOD = {
    "firewall": dict(files={"/etc/firewalld/firewalld.conf": "DefaultZone=public\n", "/usr/lib/firewalld/zones/public.xml": ZONE % ""}, units={"firewalld": "active"}),
    "mac": dict(files={"/sys/module/apparmor/parameters/enabled": "Y\n", "/etc/apparmor.d/usr.bin.a": "profile a /usr/bin/a {\n}\n"}, units={"apparmor": "active"}),
    "fde": dict(files={"/proc/self/mountinfo": MOUNT % "/dev/mapper/root", "/sys/class/block/dm-0/dm/uuid": "CRYPT-LUKS2-00ff-root\n",
                       "/proc/swaps": "Filename Type Size Used Priority\n/dev/zram0 partition 1 0 100\n"}, links={"/dev/mapper/root": "/dev/dm-0"}),
    "secureboot": dict(files={EFI % "SecureBoot": b"\x06\0\0\0\x01", EFI % "SetupMode": b"\x06\0\0\0\0"}),
    "sysctl": dict(files=SYSCTL_GOOD),
    "ports": dict(cmds={"ss": (0, SAFE_SS)}),
    "ssh": dict(units={"sshd": "active"}, files={"/etc/ssh/sshd_config": "Include /etc/ssh/sshd_config.d/*.conf\nPasswordAuthentication yes\n",
                "/etc/ssh/sshd_config.d/10-a.conf": "PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin no\n"}),
    "dns": dict(units={"systemd-resolved": "active"}, cmds={"resolvectl": (0, RESOLVED % "+DNSOverTLS DNSSEC=yes/supported")}),
    "usb": dict(units={"usbguard": "active"}, files={"/etc/usbguard/usbguard-daemon.conf": "ImplicitPolicyTarget=block\n", "/sys/class/iommu/dmar0/x": "",
                "/sys/bus/thunderbolt/devices/domain0/security": "user\n"}),
    "packages": dict(files={"/etc/pacman.conf": "[options]\nSigLevel = Required DatabaseOptional\nLocalFileSigLevel = Required\n[core]\nServer = x\n"}),
    "privacy": dict(cmds=QUIET),
    "lock": dict(files=LOCKED),
}
EXPOSED = {
    "firewall": dict(units={"firewalld": "inactive"}),
    "mac": dict(files={"/sys/module/apparmor/parameters/enabled": "N\n"}, units={"apparmor": "inactive"}),
    "fde": dict(files={"/proc/self/mountinfo": MOUNT % "/dev/vda2", "/sys/class/block/vda2/size": "9"}),
    "secureboot": dict(files={"/proc/version": "x"}),
    "sysctl": dict(files=SYSCTL_BAD),
    "ports": dict(cmds={"ss": (0, OPEN_SS)}),
    "ssh": dict(units={"sshd": "active"}, files={"/etc/ssh/sshd_config": "PermitRootLogin yes\n"}),
    "dns": dict(units={"systemd-resolved": "active"}, cmds={"resolvectl": (0, RESOLVED % "-DNSOverTLS DNSSEC=no")}),
    "usb": dict(units={"usbguard": "inactive"}, files={"/sys/bus/thunderbolt/devices/domain0/security": "none\n"}),
    "packages": dict(files={"/etc/pacman.conf": "[options]\nSigLevel = Never\n[core]\nServer = x\n"}),
    "privacy": dict(cmds={**QUIET, "privacy-watch": (0, '{"devices": ["video0"], "camera": [{"app": "", "pid": 5}]}')}),
    "lock": dict(files={"/home/user/.config/nyxus/settings.json": '{"power": {"lock_secs": 0}}'}),
}
CHECK = {l[0]: l[5] for l in S.LAYERS}
def look(lid, spec): return CHECK[lid](Fake(**spec))

def layers():
    print("1. the twelve layers")
    ok(list(CHECK) == list(GOOD) == list(EXPOSED) and len(CHECK) == 12, "there are twelve, and each has a hardened and an exposed computer here")
    for lid in CHECK:
        g, e = look(lid, GOOD[lid]), look(lid, EXPOSED[lid])
        ok(g["status"] == "HARDENED" and g["frac"] == 1.0 and g["verified"] and not g["fix"], "%-10s hardened: %s" % (lid, g["summary"]))
        ok(e["status"] == "EXPOSED" and e["frac"] < 0.4 and len(e["fix"]) > 0, "%-10s exposed:  %s" % (lid, e["summary"]))
        n = look(lid, {})                       # a computer that answers nothing is not called fine
        ok(n["status"] != "HARDENED", "%-10s with no answers at all: %s, never HARDENED" % (lid, n["status"]))
    print("   the cases in between")
    def is_(lid, spec, status, why, **extra):
        r = look(lid, spec); ok(r["status"] == status and all(r.get(k) == v for k, v in extra.items()), "%-10s %s: %s (%s)" % (lid, why, r["status"], r["summary"])); return r
    fw = dict(files={"/etc/firewalld/firewalld.conf": "DefaultZone=trusted\n", "/usr/lib/firewalld/zones/trusted.xml": ZONE % ' target="ACCEPT"'}, units={"firewalld": "active"})
    is_("firewall", fw, "EXPOSED", "running with a zone that lets everything in")
    net = {**GOOD["firewall"]["files"], "/etc/firewalld/zones/open.xml": ZONE % ' target="ACCEPT"'}
    is_("firewall", dict(files=net, units={"firewalld": "active"}, cmds={"nyxus-listeners-check": (0, '{"interfaces": {"wlan0": "open"}}')}), "EXPOSED", "one network in an open zone")
    is_("firewall", dict(files=net, units={"firewalld": "active"}, cmds={"nyxus-listeners-check": (0, '{"interfaces": {"tun0": "open"}}')}), "HARDENED", "a VPN in a zone of its own")
    is_("firewall", dict(units={"nftables": "active"}, files={"/etc/nftables.conf": "table inet f {\n chain i {\n type filter hook input priority 0; policy drop;\n ct state { established } accept\n }\n}"}), "HARDENED", "nftables with a drop policy")
    is_("firewall", dict(units={"nftables": "active"}, files={"/etc/nftables.conf": "table inet f { chain i { type filter hook input priority 0; } }"}), "EXPOSED", "nftables with no policy (accept is the default)")
    is_("mac", dict(files={"/sys/module/apparmor/parameters/enabled": "Y", "/etc/apparmor.d/a": "profile a flags=(complain) {\n}\n"}, units={"apparmor": "active"}), "WARN", "profiles that only log")
    fde = GOOD["fde"]
    is_("fde", dict(fde, files={**fde["files"], "/proc/swaps": "h\n/dev/vda3 partition 1 0 1\n"}), "WARN", "encrypted, with open swap", root_encrypted=True)
    is_("fde", dict(files={"/proc/self/mountinfo": MOUNT % "/dev/vda2", "/sys/class/block/dm-9/dm/uuid": "CRYPT-LUKS2-x"}), "EXPOSED", "another disk is encrypted, the system's is not", root_encrypted=False)
    is_("fde", dict(files={"/proc/self/mountinfo": MOUNT % "/dev/dm-1", "/sys/class/block/dm-1/dm/uuid": "LVM-x", "/sys/class/block/dm-1/slaves/dm-0/x": "", "/sys/class/block/dm-0/dm/uuid": "CRYPT-LUKS2-x"}), "HARDENED", "LVM on LUKS")
    is_("secureboot", dict(files={EFI % "SecureBoot": b"\x06\0\0\0\0"}), "WARN", "UEFI, switched off")
    is_("secureboot", dict(files={EFI % "SecureBoot": b"\x06\0\0\0\x01", EFI % "SetupMode": b"\x06\0\0\0\x01"}), "WARN", "on, still in Setup Mode")
    rp = {**SYSCTL_GOOD, "/proc/sys/net/ipv4/conf/all/rp_filter": "0", "/proc/sys/net/ipv4/conf/eth0/rp_filter": "2"}
    is_("sysctl", dict(files=rp), "HARDENED", "rp_filter set per network (systemd's way) is not a false alarm")
    one = is_("sysctl", dict(files={**SYSCTL_GOOD, "/proc/sys/kernel/kptr_restrict": "0"}), "WARN", "one of nine is off")
    ok(one["weak"] == ["kernel.kptr_restrict"], "           and it is named")
    is_("ssh", dict(units={"sshd": "inactive"}), "HARDENED", "off")
    is_("ssh", dict(units={"sshd": "inactive", "sshd:is-enabled": "enabled"}), "WARN", "off now, on at the next start")
    is_("ssh", dict(units={"sshd": "active"}, files={"/etc/ssh/sshd_config": "PasswordAuthentication no\nKbdInteractiveAuthentication no\n"}), "WARN", "keys only, root allowed with a key")
    is_("ssh", dict(units={"sshd": "active"}, files={"/etc/ssh/sshd_config": "PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin no\nMatch User guest\n PasswordAuthentication yes\n"}), "EXPOSED", "one Match block lets a password in")
    is_("ssh", dict(units={"sshd": "active"}), "WARN", "settings that cannot be read", verified=False)
    is_("dns", dict(units={"systemd-resolved": "active"}, cmds={"resolvectl": (0, RESOLVED % "DNSOverTLS=opportunistic DNSSEC=no")}), "WARN", "encrypted only when offered", action="dns=on")
    is_("usb", dict(units={"usbguard": "inactive"}, files={"/sys/class/iommu/dmar0/x": ""}), "WARN", "memory guarded, no USBGuard")
    is_("packages", dict(files={"/etc/pacman.conf": "[options]\nSigLevel = Required\n[mine]\nSigLevel = Optional TrustAll\n"}), "EXPOSED", "one source that trusts anyone")
    is_("packages", dict(files={"/etc/pacman.conf": "[options]\nSigLevel = Required\nLocalFileSigLevel = Never\n"}), "WARN", "own files unchecked")
    mic = [node(1, "Audio/Source", "mic"), node(2, "Stream/Input/Audio", "Recorder"), link(1, 2)]
    is_("privacy", dict(cmds={**QUIET, "pw-dump": (0, json.dumps(mic))}), "WARN", "an app is recording")
    is_("privacy", dict(cmds={**QUIET, "pw-dump": (0, json.dumps(mic)), "wpctl": (0, "Volume: 0.50 [MUTED]\n")}), "HARDENED", "the same app, with the microphone muted")
    vis = [node(1, "Audio/Sink", "speakers"), node(2, "Stream/Input/Audio", "Visualiser"), link(1, 2)]
    is_("privacy", dict(cmds={**QUIET, "pw-dump": (0, json.dumps(vis))}), "HARDENED", "a visualiser hears the speakers, not you")
    is_("lock", dict(files={**LOCKED, **snap(NOW - dt.timedelta(days=30))}), "WARN", "an old restore point")
    is_("lock", dict(files={k: v for k, v in LOCKED.items() if not k.startswith("/.snap")}, denied=["/.snapshots"]), "WARN", "restore points it may not read", verified=False)
    r = S.radios(Fake(files={"/sys/class/rfkill/rfkill0/type": "bluetooth", "/sys/class/rfkill/rfkill0/soft": "0", "/sys/class/rfkill/rfkill0/hard": "1",
                             "/sys/class/rfkill/rfkill1/type": "wlan", "/sys/class/rfkill/rfkill1/soft": "0", "/sys/class/rfkill/rfkill1/hard": "0"}))
    ok(r["bluetooth"]["hard"] and "switch on the computer" in r["bluetooth"]["line"] and r["wlan"]["line"] == "On", "radios   : a hardware switch is told apart from an ordinary Off")

def merged(specs):
    out = dict(files={}, cmds={}, units={}, links={})
    for s in specs:
        for k, v in s.items(): out[k].update(v)
    return out

# ── 2 · score, grade, headline ───────────────────────────────────────────────────────────────────────────────────────
def score():
    print("2. the score")
    ok(sum(l[4] for l in S.LAYERS) == 100, "the weights add up to 100")
    want = {100: "A+", 97: "A+", 96: "A", 90: "A", 89: "B", 80: "B", 79: "C", 70: "C", 69: "D", 60: "D", 59: "F", 0: "F"}
    ok(all(S.grade_for(k) == v for k, v in want.items()), "every grade starts where the document says")
    ok(S.grade_for(98, 1) == "A", "A+ is never given while a layer is EXPOSED")
    mk = lambda *f: [{"weight": l[4], "frac": x, "title": l[1], "status": "HARDENED"} for l, x in zip(S.LAYERS, f)]
    ok(S.score_of(mk(*[1] * 12)) == 100 and S.score_of(mk(*[0] * 12)) == 0 and S.score_of([]) == 0, "all = 100, none = 0")
    ok(S.score_of(mk(0, *[1] * 11)) == 86 and S.score_of(mk(*[0.5] * 12)) == 50, "a lost firewall costs its 14, and half of everything is 50")
    ok(S.score_of(mk(*[1] * 11, 0.999)) == 99, "rounded down: 100 is only for a complete computer")
    best, worst = S.status(Fake(**merged(GOOD.values()))), S.status(Fake(**merged(EXPOSED.values())))
    ok((best["score"], best["grade"], best["counts"]["HARDENED"]) == (100, "A+", 12) and best["headline"] == "All twelve layers are in place", "the hardened computer: 100, A+")
    ok(worst["score"] < 15 and worst["grade"] == "F" and worst["counts"]["EXPOSED"] == 12 and worst["headline"].startswith("Exposed: "), "the exposed computer: %d, F" % worst["score"])
    for x in best["layers"] + worst["layers"]:
        if not (x["status"] in ("HARDENED", "WARN", "EXPOSED") and x["title"] and x["why"] and x["summary"] and x["evidence"] and 0 <= x["frac"] <= 1): ok(False, "a layer is incomplete: %s" % x)
    ok(all(l["fix"] for l in worst["layers"]), "every layer that is not hardened says what to do")
    def boom(sy): raise ValueError("x")
    real_layers = S.LAYERS; S.LAYERS = tuple((*l[:5], boom, l[6]) if l[0] == "dns" else l for l in real_layers)
    try: one = S.status(Fake(**merged(GOOD.values())))
    finally: S.LAYERS = real_layers
    d = one["layers"][7]
    ok(d["status"] == "WARN" and d["verified"] is False and one["counts"]["HARDENED"] == 11, "a layer that trips is `could not be checked`; the other eleven still report")
    return best, worst

# ── 3 · ports ────────────────────────────────────────────────────────────────────────────────────────────────────────
def port_rules():
    print("3. ports")
    for addr, want in {"127.0.0.1": "LOOPBACK_SAFE", "127.0.0.53": "LOOPBACK_SAFE", "::1": "LOOPBACK_SAFE", "::ffff:127.0.0.1": "LOOPBACK_SAFE",
                       "0.0.0.0": "LAN_EXPOSED", "::": "LAN_EXPOSED", "*": "LAN_EXPOSED", "192.0.2.7": "LAN_EXPOSED", "2001:db8::1": "LAN_EXPOSED", "nonsense": "LAN_EXPOSED"}.items():
        ok(S.classify(addr, "") == want, "%-17s %s" % (addr, want))
    ok(S.classify("192.0.2.7", "lo") == "LOOPBACK_SAFE", "anything on lo   LOOPBACK_SAFE")
    r = S.ports_report(Fake(cmds={"ss": (0, OPEN_SS)}))
    ok(r["counts"] == {"total": 3, "loopback": 2, "exposed": 1, "unexpected": 1}, "counted: %s" % r["counts"])
    p = r["sockets"][0]
    ok((p["port"], p["process"], p["pid"], p["owner"], p["class"], p["risk"]) == (8000, "python3", 77, "python3", "LAN_EXPOSED", True), "the unexpected one comes first, with its program and pid")
    ok(r["sockets"][1]["owner"] == "cups" and not r["sockets"][1]["risk"], "a system service is named by its unit when the program is hidden")
    v = {"listeners": [{"proto": "tcp", "port": 8000, "addr": "0.0.0.0", "verdict": "expected", "name": "my server", "reach": [{"state": "open"}]}]}
    r = S.ports_report(Fake(cmds={"ss": (0, OPEN_SS), "nyxus-listeners-check": (0, json.dumps(v))}))
    ok(r["counts"]["unexpected"] == 0 and r["sockets"][0]["firewall"] == "lets it in" and r["sockets"][0]["name"] == "my server", "the Firewall page's own tool decides what is expected and who gets through")
    v["listeners"][0].update(verdict="unexpected", reach=[{"state": "closed"}])
    c = S.check_ports(Fake(cmds={"ss": (0, OPEN_SS), "nyxus-listeners-check": (1, json.dumps(v))}))
    ok(c["status"] == "WARN", "unexpected, but blocked by the firewall: WARN and not EXPOSED")
    eph = 'udp UNCONN 0 0 192.0.2.7:47000 0.0.0.0:* users:(("%s",pid=8,fd=3)) uid:1000 ino:5 sk:5 <->\n'
    ok(S.check_ports(Fake(cmds={"ss": (0, SAFE_SS + eph % "chromium")}))["status"] == "HARDENED", "a browser's passing call port is not a service")
    ok(S.check_ports(Fake(cmds={"ss": (0, SAFE_SS + eph % "getname")}, later={"ss": (0, SAFE_SS)}))["status"] == "HARDENED", "a UDP question that is over half a second later is not reported")
    ok(S.check_ports(Fake(cmds={"ss": (0, SAFE_SS + eph % "implant")}))["status"] == "EXPOSED", "one that stays is")
    proc = {"/proc/net/tcp": "h\n 0: 0100007F:0277 00000000:0000 0A 0:0 0:0 0 0 0 1\n 1: 00000000:1F40 00000000:0000 0A 0:0 0:0 0 1000 0 2\n 2: 0100007F:9999 0100007F:0277 01 0:0 0:0 0 0 0 3\n",
            "/proc/net/tcp6": "h\n", "/proc/net/udp": "h\n", "/proc/net/udp6": "h\n"}
    r = S.ports_report(Fake(files=proc))
    ok(r["source"] == "/proc/net" and [(s["addr"], s["port"], s["class"]) for s in r["sockets"]] == [("0.0.0.0", 8000, "LAN_EXPOSED"), ("127.0.0.1", 631, "LOOPBACK_SAFE")],
       "without ss the kernel's own table gives the same answer, and an open connection is not a listener")
    ok(S.ports_report(Fake())["ok"] is False, "with neither, it says it could not read them")

# ── 4 · it can only look ─────────────────────────────────────────────────────────────────────────────────────────────
def read_only():
    print("4. it only reads")
    src = TOOL.read_text(encoding="utf-8")
    ok(os.access(TOOL, os.X_OK) and src.startswith("#!/usr/bin/python3 -I\n"), "it is executable, and runs isolated (no code from the current folder)")
    for cmd in (["sudo", "true"], ["pkexec", "true"], ["firewall-cmd", "--state"], ["systemctl", "stop", "x"], ["systemctl", "enable", "x"], ["wpctl", "set-mute", "x"], ["resolvectl", "dns"], ["sh", "-c", "x"]):
        try: S.System(home="/nonexistent").run(cmd); ok(False, "`%s` was allowed" % " ".join(cmd))
        except PermissionError: ok(True, "`%s` raises" % " ".join(cmd))
    tree, calls = ast.parse(src), []
    for n in ast.walk(tree):
        if isinstance(n, ast.Call) and isinstance(n.func, ast.Attribute) and isinstance(n.func.value, ast.Name) and n.func.value.id in ("subprocess", "os", "pty"):
            calls.append(n.func.value.id + "." + n.func.attr)
    starts = [c for c in calls if c.startswith(("subprocess.", "pty.")) or re.match(r"os\.(system|popen|exec|spawn|posix_spawn|set(e|re)?[ug]id|remove|unlink|rename|replace|rmdir|chmod)", c)]
    ok(starts == ["subprocess.run"], "one place starts programs, and nothing deletes, renames or changes identity (%s)" % starts)
    f = Fake(**merged(GOOD.values())); S.status(f); S.ports_report(f); S.lockdown_status(f)
    ok(set(f.asked) <= set(S.ALLOWED), "a whole report asks only: %s" % ", ".join(sorted(set(f.asked))))

# ── 5 · the scripts ──────────────────────────────────────────────────────────────────────────────────────────────────
def cli(*args):
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        try: rc = S.main(list(args))
        except SystemExit as e: rc = int(e.code or 0)
    return rc, out.getvalue(), err.getvalue()

def files_of(root): return {str(p.relative_to(root)): (p.read_bytes(), p.stat().st_mode & 0o777) for p in sorted(root.rglob("*")) if p.is_file()}

def scripts():
    print("5. the lockdown script and the hardening bundle")
    real_system, S.System = S.System, lambda *a, **k: Fake(**merged(GOOD.values()))
    work = pathlib.Path(tempfile.mkdtemp(prefix="shield-"))
    try:
        rc, out, _ = cli("lockdown", "--status", "--json"); st = json.loads(out)
        ok(rc == 0 and [s["id"] for s in st["steps"]] == ["inbound", "bluetooth", "discovery", "dns", "lid"] and st["total"] == 5 and all(s["state"] in ("IN PLACE", "NOT YET", "NOT CHECKED") for s in st["steps"]), "lockdown --status: %s" % st["headline"])
        lock = work / "a b" / "lock.sh"
        rc, out, _ = cli("lockdown", "--plan", "--json", "--out", str(lock)); plan = json.loads(out)
        ok(rc == 0 and lock.read_text() == plan["script"] and plan["sha256"] == hashlib.sha256(lock.read_bytes()).hexdigest() and plan["saved"] == str(lock), "--plan --out writes what it shows, and gives its sha256")
        ok([r.split()[-1] for r in plan["run"]] == ["--dry-run", "--apply", "--undo"] and "'" in plan["run"][0], "and the three lines to type, quoted for a folder with a space")
        ok(cli("lockdown", "--plan", "--out", str(lock))[0] == 0, "saving the same plan twice is fine")
        lock2 = work / "mine.sh"; lock2.write_text("mine\n"); rc, _, err = cli("lockdown", "--plan", "--out", str(lock2))
        ok(rc == 1 and lock2.read_text() == "mine\n" and "already there" in err, "a file that is something else is never written over")
        t = plan["script"]
        for need, what in (("policy drop", "default-deny inbound"), ("ct state established,related accept", "open sessions stay"), ("rfkill block bluetooth", "Bluetooth off"), ("avahi-daemon", "mDNS off"), ("cups-browsed", "casting and printer discovery off"),
                           ("DNSOverTLS=yes", "strict DNS over TLS"), ("HandleLidSwitch=suspend", "the lid sleeps"), ("before_sleep_cmd", "lock before sleep is verified"), ("--undo", "there is a way back")):
            ok(need in t, "the plan has: " + what)
        rc, _, _ = cli("stage-hardening", "--out", str(work / "bundle"))
        got = set(files_of(work / "bundle"))
        ok(rc == 0 and {"apply.sh", "README.md", "SHA256SUMS", "sysctl/90-nyxus-hardening.conf", "nftables/nyxus-strict.nft", "apparmor/enforce.list", "systemd/resolved-90-nyxus-dot.conf"} <= got, "stage-hardening writes %d files" % len(got))
        ok(cli("stage-hardening", "--out", str(work / "bundle"))[0] == 1, "and refuses a folder that is not empty")
        ok(all(k + " = " in (work / "bundle/sysctl/90-nyxus-hardening.conf").read_text() for k, *_ in S.SYSCTLS), "the sysctl file sets all nine keys the score looks at")
        for name, script in (("lockdown", lock), ("hardening", work / "bundle/apply.sh")): run_script(work, name, script)
        (work / "bundle/sysctl/90-nyxus-hardening.conf").write_text("kernel.kptr_restrict = 0\n")
        r, _ = sh(work, "tamper", work / "bundle/apply.sh", "--apply")
        ok(r.returncode == 1 and "Nothing was changed" in r.stdout and not any((work / "tamper").rglob("*.conf")), "a bundle file that was changed stops --apply before anything is written")
    finally:
        S.System = real_system; shutil.rmtree(work, ignore_errors=True)

STAND = """#!/bin/sh
echo "$(basename "$0") $*" >> "$STAND_LOG"
case "$(basename "$0") $1 $2" in
  "systemctl is-active bluetooth.service"|"systemctl is-active avahi-daemon.service") echo active ;;
  "systemctl is-enabled avahi-daemon.service") echo enabled ;;
  "systemctl is-active "*) echo inactive; exit 3 ;;
  "systemctl is-enabled "*) echo disabled; exit 1 ;;
  "rfkill --noheadings "*) echo "bluetooth unblocked" ;;
  "sysctl -n "*) echo 0 ;;
esac
exit 0
"""
def sh(work, name, script, mode):
    root, stand = work / name, work / "stand"
    root.mkdir(exist_ok=True); stand.mkdir(exist_ok=True)
    for t in ("systemctl", "nft", "rfkill", "sysctl", "sshd", "aa-enforce", "apparmor_parser", "sudo", "pkexec"):
        (stand / t).write_text(STAND); (stand / t).chmod(0o755)
    log = work / (name + ".log"); log.write_text("")
    env = {"PATH": "%s:/usr/bin:/bin" % stand, "HOME": str(work), "USER": "nobody", "LC_ALL": "C", "NYXUS_SHIELD_ROOT": str(root), "STAND_LOG": str(log)}
    r = subprocess.run(["bash", str(script), mode], env=env, capture_output=True, text=True, timeout=60)
    return r, log.read_text()

def run_script(work, name, script):
    ok(subprocess.run(["bash", "-n", str(script)], capture_output=True).returncode == 0, "%s: bash accepts it" % name)
    lines = [l.split("#")[0] for l in script.read_text().splitlines() if not re.match(r"\s*(#|say |echo )", l) and "say \"" not in l]
    ok(not any(re.search(r"\b(sudo|pkexec|su|doas)\b", l) for l in lines), "%s: it never asks for more rights by itself" % name)
    if os.geteuid() == 0:
        print("  SKIP %s: apply and undo are tried in a scratch folder, which the script refuses as root" % name); return
    root = work / name
    for p, text in (("etc/systemd/resolved.conf.d/10-mine.conf", "[Resolve]\nDNS=192.0.2.1\n"), ("etc/systemd/logind.conf.d/99-zzz-nyxus-lockdown.conf", "[Login]\n# mine\n"),
                    ("etc/sysctl.d/90-nyxus-hardening.conf", "# mine\n"), ("etc/apparmor.d/usr.bin.a", "profile a {\n}\n")):
        (root / p).parent.mkdir(parents=True, exist_ok=True); (root / p).write_text(text); (root / p).chmod(0o640)
    before = files_of(root)
    r, log = sh(work, name, script, "--dry-run")
    ok(r.returncode == 0 and files_of(root) == before and not re.search(r"enable|disable|restart|reload|block| -f | -w ", log), "%s: --dry-run changes nothing" % name)
    r, log = sh(work, name, script, "--apply")
    mid = files_of(root)
    ok(r.returncode == 0 and "nft -c -f" in log and "systemctl enable --now nyxus-" in log and mid != before, "%s: --apply works, and checks the rules before it loads them%s" % (name, "" if r.returncode == 0 else "\n" + r.stdout + r.stderr))
    ok(sh(work, name, script, "--apply")[0].returncode == 1 and files_of(root) == mid, "%s: a second --apply is refused, so the kept state is never written over" % name)
    r, log = sh(work, name, script, "--undo")
    after = {k: v for k, v in files_of(root).items() if not k.startswith("var/lib/nyxus/")}
    ok(r.returncode == 0 and after == before, "%s: --undo gives back every file, byte for byte and mode for mode" % name)
    if name == "lockdown": ok("rfkill unblock bluetooth" in log and "systemctl start bluetooth.service" in log and "systemctl enable avahi-daemon.service" in log and "enable bluetooth" not in log, "%s: and only the services that were on come back" % name)
    ok(sh(work, name, script, "--undo")[0].returncode == 1, "%s: nothing left to undo the second time" % name)
    env = {"PATH": "%s:/usr/bin:/bin" % (work / "stand"), "HOME": str(work), "STAND_LOG": str(work / "x.log")}
    r = subprocess.run(["bash", str(script), "--apply"], env=env, capture_output=True, text=True, timeout=60)
    ok(r.returncode == 1 and "run it yourself" in r.stdout and not (work / "x.log").exists(), "%s: --apply without root explains itself and stops" % name)

# ── 6 · the QML as text ──────────────────────────────────────────────────────────────────────────────────────────────
def qml_text():
    print("6. the QML")
    sec, priv, scr = ((QS / n).read_text(encoding="utf-8") for n in ("SetPageSecurity.qml", "SetPagePrivacy.qml", "SecurityScreen.qml"))
    lint = next((p for p in ("/usr/lib/qt6/bin/qmllint", "/usr/lib64/qt6/bin/qmllint") if os.access(p, os.X_OK)), None)
    if lint:
        for n in ("SetPageSecurity.qml", "SetPagePrivacy.qml", "SecurityScreen.qml"):
            r = subprocess.run([lint, "--max-warnings", "-1", "-I", str(QS), str(QS / n)], capture_output=True, text=True)
            ok(r.returncode == 0 and not re.search(r"(?m)^Error", r.stdout + r.stderr), "%s: qmllint reads it with no error" % n)
    else: print("  SKIP Qt 6 qmllint is not installed: syntax is held by the live pages below")
    m = re.search(r"readonly property var layerIds: (\[[^\]]+\])", sec)
    ok(m is not None and json.loads(m.group(1)) == [l[0] for l in S.LAYERS], "Settings > Security shows the tool's twelve layers, by the same names")
    m = re.search(r"readonly property var layerFixes: (\[[^\]]+\])", sec)
    acts = set(re.findall(r'action="([a-z=]+)"', TOOL.read_text()))
    ok(m is not None and set(json.loads(m.group(1))) == acts == {"firewall=on", "apparmor=on", "dns=on"}, "its one-click fixes are the three switches the page already had, and nothing else")
    ok("layerFixes.indexOf(spec) >= 0" in sec, "a fix that is not on that list is never run")
    for name, text, verbs in (("Security", sec, [["status"], ["ports"]]), ("Privacy", priv, [["lockdown", "--plan"], ["lockdown", "--plan"], ["status"]]), ("Ctrl+Alt+Del", scr, [["status"]])):
        got = [re.findall(r'"([^"]+)"', c)[:2 if '"lockdown"' in c else 1] for c in re.findall(r'"nyxus-shield", ([^\]]+)\]', text)]
        ok(sorted(got) == sorted(verbs), "%s asks the tool for: %s" % (name, got))
    block = priv[priv.index("T-0073"):priv.index("function permLabel")] + priv[priv.index("the Travel / Lockdown plan: what"):priv.index('heading: qsTr("Camera and microphone")')]
    ok(not re.search(r'"(ba|da|z)?sh"|sudo|pkexec|execDetached|"-c"', block), "Settings > Privacy shows, copies and saves the plan; it has no way to run it")
    ok(not re.search(r"\bsudo\b", "\n".join(l.split("//")[0] for l in (sec + scr).splitlines())), "no page runs sudo")
    pages = {"firewall", "storage", "secboot", "network", "usb", "updates", "privacy", "idle"}
    idx = (QS / "SettingsIndex.qml").read_text(encoding="utf-8")
    ok({l[3] for l in S.LAYERS} - {""} <= pages and all('key: "%s"' % p in idx for p in pages), "every page a layer opens exists")
    icons = (QS / "NyxIcons.js").read_text(encoding="utf-8")
    glyphs = {l[2] for l in S.LAYERS} | {s["glyph"] for s in S.lockdown_steps(Fake())}
    ok(all(re.search(r'["\']?\b%s\b["\']?\s*:' % g, icons) for g in glyphs), "every icon the tool names is drawn (%s)" % " ".join(sorted(glyphs)))

# ── 7 · the real pages ───────────────────────────────────────────────────────────────────────────────────────────────
def real(tool):       # past scripts/run-tests.sh's TRIPWIRE stand-ins: these runs are sealed (own HOME, no bus)
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

PROBE = r"""import Quickshell
import QtQuick
ShellRoot {
  id: root
  function say(k, o) { o.step = k; console.log("T73 " + JSON.stringify(o)); }
  function find(o, name, d) { if (!o || d > 80) return null; if (o.objectName === name) return o;
    var k = o.children || []; for (var i = 0; i < k.length; i++) { var r = root.find(k[i], name, d + 1); if (r) return r; } return null; }
  function texts(o, out, d) { if (!o || d > 80 || o.visible === false) return out; if (typeof o.text === "string" && o.text !== "" && o.font !== undefined) out.push(o.text);
    var k = o.children || []; for (var i = 0; i < k.length; i++) root.texts(k[i], out, d + 1); return out; }
  FloatingWindow { visible: true; implicitWidth: 1100; implicitHeight: 900
    Loader { id: sec; width: 1060; height: 900; source: "SetPageSecurity.qml" }
    Loader { id: priv; width: 1060; height: 900; source: "SetPagePrivacy.qml" } }
  property int n: 0
  Timer { interval: 4000; running: true; repeat: true; onTriggered: { root.n++; var s = sec.item, p = priv.item;
    if (root.n === 1) {
      var t = root.find(s, "layer-fde", 0);
      root.say("load", { sec: sec.status, priv: priv.status, read: s.shieldRead, card: t ? root.texts(t, [], 0) : [], all: root.texts(s, [], 0), disk: s.diskEncrypted,
        cards: s.layerIds.filter(function (i) { return root.find(s, "layer-" + i, 0) !== null; }).length });
      root.find(s, "layer-dns", 0).toggle(); root.find(s, "ports-head", 0).toggle(); s.fixLayer("rm=on");
      p.planOpen = true; p.savePlan();
    } else if (root.n === 2) {
      root.say("open", { detail: root.texts(root.find(s, "layer-detail", 0), [], 0), ports: root.texts(root.find(s, "ports-list", 0), [], 0), spec: s.applySpec });
      root.say("plan", { saved: p.plan.saved, ok: p.planOk, script: root.texts(root.find(p, "plan-script", 0), [], 0), all: root.texts(p, [], 0), bt: root.texts(root.find(p, "sensor-bluetooth", 0), [], 0) });
      Qt.quit(); } } }
}
"""
def live(best, worst):
    print("7. the real pages, headless")
    qs, cage = real("qs"), real("cage")
    if not qs or not cage: print("  SKIP qs or cage is not installed: the pages were not built"); return
    st = json.loads(json.dumps(worst))
    st["layers"][10]["sensors"]["radios"] = {"bluetooth": {"soft": False, "hard": True, "line": "Cut off by a switch on the computer"}}
    ports = S.ports_report(Fake(cmds={"ss": (0, OPEN_SS)}))
    real_system, S.System = S.System, lambda *a, **k: Fake(**merged(GOOD.values()))
    try: plan = json.loads(cli("lockdown", "--plan", "--json")[1])
    finally: S.System = real_system
    work = pathlib.Path(tempfile.mkdtemp(prefix="t73-"))
    try:
        tree = work / "tree"; shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", ".git"))
        (tree / "zz.qml").write_text(PROBE, encoding="utf-8")
        home = work / "h"; (home / ".config/nyxus").mkdir(parents=True); (work / "r").mkdir(mode=0o700); b = work / "bin"; b.mkdir()
        (home / ".config/nyxus/settings.json").write_text('{"schema_version": 5}')
        for k, v in (("status", st), ("ports", ports), ("plan", plan), ("saved", {**plan, "saved": "/x/plan.sh", "run": ["bash /x/plan.sh --dry-run"]})): (work / (k + ".json")).write_text(json.dumps(v))
        (b / "nyxus-shield").write_text('#!/bin/sh\ncase "$*" in *--out*) f=saved ;; lockdown*) f=plan ;; *) f=$1 ;; esac\nexec cat "%s/$f.json"\n' % work)
        for t in ("hyprctl", "udevadm", "nyxus-brightness", "nyxus-secure", "nyxus-hemera", "nyxus-privacy-devices", "sudo", "pkexec", "wl-copy"): (b / t).write_text('#!/bin/sh\necho "%s $*" >> "%s/called"\nexit 0\n' % (t, work))
        for f in b.iterdir(): f.chmod(0o755)
        env = {"PATH": "%s%s%s" % (b, os.pathsep, os.environ.get("PATH", "/usr/bin")), "NYXUS_BIN_DIR": str(b), "LANG": "C.UTF-8", "HOME": str(home), "XDG_RUNTIME_DIR": str(work / "r"), "PYTHONDONTWRITEBYTECODE": "1",
               "NYXUS_LOOK_SOCK": str(work / "no.sock"), "NYXUS_LOOK_FILE": str(work / "no/look"), "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus",
               "QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1", "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman"}
        r = subprocess.run(["timeout", "-k", "5", "90", cage, "--", qs, "-p", str(tree / "zz.qml")], env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        called = (work / "called").read_text() if (work / "called").exists() else ""
    finally: shutil.rmtree(work, ignore_errors=True)
    rows = {d["step"]: d for d in (json.loads(m) for m in re.findall(r"T73 (\{.*\})", log))}
    if not {"load", "open", "plan"} <= set(rows): ok(False, "the pages did not answer:\n" + log[-2500:]); return
    errs = [l for l in log.splitlines() if re.search(r"(SetPageSecurity|SetPagePrivacy|SecurityScreen)\.qml.*(Error|Unable|loop|undefined|Cannot)", l)]
    ok(not errs, "no binding error in any of the three files%s" % ("" if not errs else ": " + errs[0]))
    a, o, p = rows["load"], rows["open"], rows["plan"]
    ok(a["sec"] == 1 and a["priv"] == 1 and a["read"] and a["cards"] == 12, "both pages build, with twelve layer cards")
    ok(str(worst["score"]) in a["all"] and "F" in a["all"] and worst["headline"] in a["all"], "the ring shows %s and F, the title says what is exposed" % worst["score"])
    ok("Disk encryption" in a["card"] and "EXPOSED" in a["card"] and worst["layers"][2]["summary"] in a["card"] and a["disk"] is False, "a card has its name, its pill and its finding")
    dns = worst["layers"][7]
    ok(dns["why"] in o["detail"] and all(f in o["detail"] for f in dns["fix"]) and "Turn on" in o["detail"], "opened, it says why, the steps, and offers the switch")
    ok("tcp 8000" in o["ports"] and "LAN EXPOSED" in o["ports"] and "tcp 631" not in o["ports"], "the drawer lists what the network can reach first")
    ok(o["spec"] == "" and not re.search(r"(?m)^(sudo|pkexec)|nyxus-secure apply", called), "a fix that is not on the list ran nothing, and no page asked for a password")
    ok(p["saved"] == "/x/plan.sh" and p["ok"] and plan["script"] in p["script"] and all(s["title"] in p["all"] for s in plan["steps"]) and "bash /x/plan.sh --dry-run" in p["all"], "Privacy shows the five steps, the whole script, where it was saved and what to type")
    ok("Cut off by a switch on the computer" in p["bt"], "and tells a hardware switch from an ordinary Off")

def leaks():
    print("8. nothing personal")
    for n in MINE:
        t = (repo / n).read_text(encoding="utf-8")
        ips = [i for i in re.findall(r"(?<![\d.])(?:10\.\d+|192\.168|172\.(?:1[6-9]|2\d|3[01])|100\.(?:6[4-9]|[7-9]\d|1[01]\d|12[0-7]))\.\d+\.\d+(?![\d.])", t)]
        ok(not ips and not re.search(r"/home/(?!user\b)[a-z]\w+", t) and not re.search(r"(?i)\b(?:[0-9a-f]{2}:){5}[0-9a-f]{2}\b", t), "%s: no private address, home folder or hardware address" % n)

def main():
    layers(); best, worst = score(); port_rules(); read_only(); scripts(); qml_text(); live(best, worst); leaks()
    return 1 if bad else 0

rc = main()
print("\ntest_security_shield: %s" % ("PASS" if rc == 0 else "FAIL (%d)" % bad))
sys.exit(rc)
