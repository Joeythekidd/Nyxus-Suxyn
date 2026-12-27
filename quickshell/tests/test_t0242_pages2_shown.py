#!/usr/bin/env python3
"""T-0242 group 2: the pages loaded for real with dead helpers, judged by what is SHOWN.

Each page boots in a headless cage with its readers stubbed to fail. A dead reader must say
it could not be read; it must never melt into "nothing has crashed", "No online accounts",
"Not installed", "No layout saved yet", "No VPN set up", "No wired port was found",
"On mains power · No battery" or "The Bluetooth service is not running". Power and
Notifications must show their new drawn-over-time readings' honest empty words. All red on
the group's base commit, where the dead readers wear the empty-room faces.
"""
import fcntl, json, os, pathlib, re, shutil, subprocess, sys, tempfile

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0242-", dir=BASE))
PROBE = "qs-probe-t0242.qml"

PROBE_QML = """import Quickshell
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true; implicitWidth: 1100; implicitHeight: 2600
        property int ticks: 0
        Loader { id: ld; width: 1100; height: 2600 }
        function walk(it, out) {
            if (!it || it.visible === false) return;
            if (it.text !== undefined && String(it.text) !== "") out.push(String(it.text));
            for (var i = 0; i < it.children.length; ++i) walk(it.children[i], out);
        }
        Timer {
            interval: 700; running: true; repeat: true
            onTriggered: {
                w.ticks++;
                if (w.ticks === 1) { ld.setSource(Qt.resolvedUrl("TARGET"), {}); return; }
                if (ld.status === Loader.Error) { console.log("LOADFAIL"); Qt.quit(); return; }
                if (ld.status !== Loader.Ready) { if (w.ticks > 20) { console.log("NEVERREADY"); Qt.quit(); } return; }
                var out = []; w.walk(ld.item, out);
                console.log("SHOWN\\u001f" + out.join("\\u001f"));
                if (w.ticks >= 12) Qt.quit();
            }
        }
    }
}
"""

# every helper these pages read, stubbed to die; python3 kills every *-io.py reader
FAILERS = ("python3", "nyxus-share", "nyxus-session-layout", "nyxus-proxy",
           "nmcli", "pkexec", "nyxus-update")

def real(tool):
    # T-0242 check fault 4 (the pattern of test_t0146_settings_stages): the runner puts TRIPWIRE
    # stand-ins first in PATH for the tools a test must not reach; qs/cage for the probe itself
    # are meant to be real, so walk PATH past any stand-in.
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None

# ── LEFT AND SHOWN AGAIN (VER-0561) ──────────────────────────────────────────────────────────────────────────────────
# The firewall, disk encryption, Secure Boot and a VPN: what was read before Settings was left is not said when it is shown
# again. The whole Settings window stands on Home, and the Network and Account pages stand beside it, for real; every word
# they show is written down ten times a second, so an old one is caught even if it stands for a moment.
RETURN_QML = """import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    property var steps: STEPS
    property int at: -1
    property int waited: 0
    Settings { id: home }
    FloatingWindow {
        visible: true; implicitWidth: 1100; implicitHeight: 2600
        Loader { id: net; width: 1100; height: 2600; source: Qt.resolvedUrl("SetPageNetwork.qml") }
        Loader { id: acc; width: 1100; height: 2600; source: Qt.resolvedUrl("SetPageAccount.qml") }
    }
    function walk(it, out) {
        if (!it || it.visible === false) return out;
        for (const k of ["text", "title", "sub", "valueText", "value", "note", "chip"])
            if (typeof it[k] === "string" && it[k] !== "") out.push(it[k]);
        for (var i = 0; i < it.children.length; ++i) walk(it.children[i], out);
        return out;
    }
    Process { id: put; onExited: {
        const s = root.steps[root.at];
        if (s.act === "leave") Bus.settingsOpen = false;
        else if (s.act === "return") { Bus.settingsOpen = true; net.item.reshown(); acc.item.reshown(); }
        else if (s.act === "home") home.goHome();
        else if (s.act !== "") Bus.openSettings(s.act);
        else if (root.at === 0) Bus.settingsOpen = true;
        root.waited = 0; sample.restart();
    } }
    function next() {
        root.at++;
        if (root.at >= root.steps.length) { Qt.quit(); return; }
        const p = root.steps[root.at].put, c = [];
        for (const k in p) c.push("printf %s '" + p[k] + "' > \\"$ST/" + k + "\\"");
        put.command = ["/bin/sh", "-c", c.join("; ") + "; :"]; put.running = true;
    }
    Timer {
        id: sample; interval: 100; repeat: true
        onTriggered: {
            root.waited += 100;
            const s = root.steps[root.at], o = { home: root.walk(home.contentItem, []), net: root.walk(net.item, []), acc: root.walk(acc.item, []) };
            for (const k in o) console.log("SAMPLE\\u001f" + s.name + "\\u001f" + root.waited + "\\u001f" + k + "\\u001f" + o[k].join("\\u001f"));
            if (root.waited < s.ms) return;
            sample.stop(); root.next();
        }
    }
    Timer { interval: 900; running: true; onTriggered: root.next() }
}
"""
# a stand-in answers what its file in $ST says; "hang" = it never ends, "old:x" = it says x, but only after a second and a half
SAY = """#!/bin/sh
case "$(/usr/bin/basename "$0") $*" in *"vpn list"*) k=vpn;; *"vpn tailscale"*) k=ts;; systemctl*firewalld*) k=fw;; systemctl*) echo inactive; exit 3;; lsblk*) k=luks;; *) exit 1;; esac
v=$(/usr/bin/cat "$ST/$k")
while [ "$v" = hang ]; do /usr/bin/sleep 0.1; [ -e "$ST/$k" ] || exit 1; done
case "$v" in old:*) /usr/bin/sleep 1.5; v=${v#old:};; esac
echo "$v"
"""
VPN = lambda *on: json.dumps({"ok": True, "rows": [{"name": n, "type": "wireguard", "kind": "wireguard", "active": True, "endpoint": "vpn.example:1"} for n in on]})
TS = lambda up: json.dumps({"installed": True, "ok": True, "running": up, "ips": ["100.64.0.9"], "peers": 2})
GOOD = {"fw": "active", "luks": "crypto_LUKS", "vpn": VPN("maple-vpn"), "ts": TS(True)}
WORSE = {"fw": "inactive", "luks": "ext4", "vpn": VPN(), "ts": TS(False)}
NEVER = dict.fromkeys(GOOD, "hang")
OF_BEFORE = {"home": ("Encrypted volume", "Firewall on", "Firewall is off", "No encrypted volume", "Firewall, encryption", "Secure Boot is off", "protections on"),
             "net": ("maple-vpn", "Connected · 100.64"), "acc": ("Encrypted", "1 encrypted volume", "Open", "No encrypted volumes")}


def left_and_shown_again():
    steps = [dict(name="good", act="", put=GOOD, ms=2600), dict(name="left", act="leave", put=NEVER, ms=400),
             dict(name="nobody answers", act="return", put={}, ms=1300), dict(name="after the limit", act="", put={}, ms=3600),
             dict(name="left 2", act="leave", put={k: "old:" + v for k, v in GOOD.items()}, ms=300),
             dict(name="an old answer is under way", act="return", put={}, ms=500), dict(name="left 3", act="leave", put=WORSE, ms=200),
             dict(name="and now it is worse", act="return", put={}, ms=3400),
             dict(name="to the Firewall page", act="firewall", put=NEVER, ms=500), dict(name="and back to Home", act="home", put={}, ms=1300)]
    tree = RUN / "tree-return"; tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | (cd %s && tar -xf -)" % tree, shell=True, cwd=QS, check=True)
    for n in ("Settings", "SetPageNetwork", "SetPageAccount"):                # the same limits, only shorter
        q = tree / (n + ".qml"); q.write_text(re.sub(r'\["timeout", "-k", "2", "\d+"', '["timeout", "-k", "2", "3"', q.read_text(encoding="utf-8")), encoding="utf-8")
    (tree / PROBE).write_text(RETURN_QML.replace("STEPS", json.dumps(steps)))
    stubs, h, r, st = (RUN / (x + "-return") for x in ("bin", "h", "x", "st"))
    for d in (stubs, h / ".config/nyxus", h / ".local/share", h / ".cache", r, st): d.mkdir(parents=True)
    r.chmod(0o700)
    for n in FAILERS: (stubs / n).write_text("#!/bin/sh\nexit 1\n")
    for n in ("python3", "systemctl", "lsblk"): (stubs / n).write_text(SAY)
    for f in stubs.iterdir(): f.chmod(0o755)
    (h / ".config/nyxus/settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    for k, v in GOOD.items(): (st / k).write_text(v)                        # the pages ask as soon as they stand
    rows, log = cage(tree, stubs, h, r, {"ST": str(st)}, "SAMPLE\u001f")
    for f in st.iterdir(): f.unlink()                                       # whatever still waits sees that and ends
    seen = {}
    for l in rows:
        _, name, ms, who, *words = l.split("\u001f")
        seen.setdefault((name, who), []).append((int(ms), words))
    ok(len(seen) == 3 * len(steps), "Home, Network and Account stand and speak through all %d steps" % len(steps))
    last = lambda name, who, *w: bool(seen.get((name, who))) and all(any(x in t for t in seen[(name, who)][-1][1]) for x in w)
    def never(name, who, after=0, words=None):
        bad = [(ms, t) for ms, ws in seen.get((name, who), []) if ms > after for t in ws for x in (words or OF_BEFORE[who]) if (t.strip() == x if x in ("Open", "Encrypted") else x in t)]
        ok(bool(seen.get((name, who))) and not bad, "%s, %s: nothing from before is said" % (who, name) + (" %s" % bad[:3] if bad else ""))
    ok(last("good", "home", "protections on") and last("good", "net", "maple-vpn", "Connected · 100.64") and last("good", "acc", "Encrypted"), "all three say what they read at first")
    for who in ("home", "net", "acc"):
        never("nobody answers", who); never("after the limit", who)
    ok(last("nobody answers", "home", "Checking…") and last("nobody answers", "net", "Reading the VPN list…") and last("nobody answers", "acc", "Reading…"), "while it is read, they say that")
    ok(last("after the limit", "home", "could not be checked") and last("after the limit", "net", "The VPN list could not be read") and last("after the limit", "acc", "Not known"), "a tool that never ends is, after its limit, one that could not be read")
    never("an old answer is under way", "home"); never("an old answer is under way", "net"); never("an old answer is under way", "acc")
    good = {"home": ("Encrypted volume", "Firewall on", "Firewall, encryption", "Secure Boot is off", "2 of 3", "All 3"), "net": OF_BEFORE["net"], "acc": ("Encrypted", "1 encrypted volume")}
    for who in good: never("and now it is worse", who, words=good[who])
    ok(last("and now it is worse", "home", "Firewall is off") and last("and now it is worse", "net", "No VPN set up") and last("and now it is worse", "acc", "No encrypted volumes"), "the answer that is said was read after the return")
    never("and back to Home", "home", after=500)


# ── A CHECK THAT HANGS, IS DEAD, OR IS SLOW BUT GOOD (VER-0568) ─────────────────────────────────────────────────────
# The hero of Privacy & security and Network's drawing of the way out say what each reading says, and nothing for one that is not
# there. The whole Settings window stands on Privacy & security, the Network page beside it on a joined network (its three facts
# "joined", "by cable" and the sign-in check are put in by hand: NetworkManager is not there); ip, nmcli, systemctl and lsblk are stand-ins.
STATE_QML = """import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    property var steps: STEPS
    property int at: -1
    property double since: 0
    Settings { id: home }
    FloatingWindow {
        visible: true; implicitWidth: 1100; implicitHeight: 600
        Loader { id: net; width: 1100; height: 2600; source: Qt.resolvedUrl("SetPageNetwork.qml") }
    }
    function kind(it, name, out) {
        if (!it) return out;
        if (String(it).indexOf(name) === 0) out.push(it);
        for (var i = 0; i < it.children.length; ++i) kind(it.children[i], name, out);
        return out;
    }
    function words(it, out) {
        if (!it || it.visible === false) return out;
        if (typeof it.text === "string" && it.text !== "") out.push(it.text);
        for (var i = 0; i < it.children.length; ++i) words(it.children[i], out);
        return out;
    }
    Process { id: put; onExited: {
        Bus.settingsOpen = true; home.openCategory("privacy");
        if (root.at > 0) net.item.reshown();
        root.since = Date.now(); sample.restart();
    } }
    function next() {
        root.at++;
        if (root.at >= root.steps.length) { Qt.quit(); return; }
        const p = root.steps[root.at].put, c = [];
        Bus.settingsOpen = false;
        for (const k in p) c.push("printf %s '" + p[k] + "' > \\"$ST/" + k + "\\"");
        put.command = ["/bin/sh", "-c", c.join("; ") + "; :"]; put.running = true;
    }
    Timer {
        id: sample; interval: 100; repeat: true
        onTriggered: {
            const s = root.steps[root.at], ms = Date.now() - root.since;
            const hero = root.kind(home.contentItem, "SetRoomHero", [])[0], way = root.kind(net.item, "SetNetPath", [])[0];
            if (way) { way.up = true; way.wired = true; way.reach = s.reach; }
            if (hero) console.log("STATE\\u001f" + JSON.stringify({ step: s.name, ms: ms, who: "hero", status: hero.status, tone: hero.statusTone, shield: hero.artState,
                reads: hero.reads.map(function (r) { return [r.label, r.value, r.note, r.hot === true]; }) }));
            if (way) console.log("STATE\\u001f" + JSON.stringify({ step: s.name, ms: ms, who: "way", verdict: way.verdict, words: root.words(way, []) }));
            if (ms >= s.ms) { sample.stop(); root.next(); }
        }
    }
    Timer { interval: 700; running: true; onTriggered: root.next() }
}
"""
ASK = """#!/bin/sh
case "$(/usr/bin/basename "$0") $*" in systemctl*firewalld*) k=fw;; systemctl*) k=ufw;; lsblk*) k=luks;; ip*route*) k=ip;; nmcli*GENERAL.DEVICE,GENERAL.TYPE,GENERAL.HWADDR*) k=nm;; *) exit 1;; esac
v=$(/usr/bin/cat "$ST/$k")
while [ "$v" = hang ]; do /usr/bin/sleep 0.1; [ -e "$ST/$k" ] || exit 1; v=$(/usr/bin/cat "$ST/$k"); done
[ "$v" = dead ] && exit 1
case "$v" in slow:*) /usr/bin/sleep 0.6; v=${v#slow:};; esac
printf '%s\\n' "$v"
"""
NM = "GENERAL.DEVICE:eth0\nGENERAL.TYPE:ethernet\nGENERAL.CONNECTION:desk\nIP4.ADDRESS[1]:192.0.2.7/24\nIP4.GATEWAY:192.0.2.1\nIP4.DNS[1]:192.0.2.1"
WELL = {"fw": "active", "ufw": "inactive", "luks": "crypto_LUKS", "ip": "default via 192.0.2.1 dev eth0", "nm": NM}
FALSE_HERO = ("No encrypted volume", "Any system can start", "Inbound is open", "0 of 3 on", "1 of 3 on", "2 of 3 on", "Protected", "None", "Firewall is off")
FALSE_WAY = ("no way out", "no address yet")


def three_answers():
    steps = [dict(name="hanging", reach="", ms=5200, put={k: "hang" for k in WELL}), dict(name="dead", reach="", ms=1800, put={k: "dead" for k in WELL}),
             dict(name="dead but online", reach="online", ms=1200, put=dict(WELL, ip="dead")), dict(name="slow but good", reach="", ms=3800, put={k: "slow:" + v for k, v in WELL.items()}),
             dict(name="really off", reach="", ms=1800, put=dict(WELL, fw="inactive", luks="ext4"))]
    tree = RUN / "tree-state"; tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | (cd %s && tar -xf -)" % tree, shell=True, cwd=QS, check=True)
    for n in ("Settings", "SetPageNetwork"):                                  # the same limits, only shorter
        q = tree / (n + ".qml"); q.write_text(re.sub(r'\["timeout", "-k", "2", "\d+"', '["timeout", "-k", "2", "3"', q.read_text(encoding="utf-8")), encoding="utf-8")
    (tree / PROBE).write_text(STATE_QML.replace("STEPS", json.dumps(steps)))
    stubs, h, r, st = (RUN / (x + "-state") for x in ("bin", "h", "x", "st"))
    for d in (stubs, h / ".config/nyxus", h / ".local/share", h / ".cache", r, st): d.mkdir(parents=True)
    r.chmod(0o700)
    for n in FAILERS: (stubs / n).write_text("#!/bin/sh\nexit 1\n")
    for n in ("systemctl", "lsblk", "ip", "nmcli"): (stubs / n).write_text(ASK)
    for f in stubs.iterdir(): f.chmod(0o755)
    (h / ".config/nyxus/settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    for k in WELL: (st / k).write_text("hang")                               # the pages ask as soon as they stand
    rows, log = cage(tree, stubs, h, r, {"ST": str(st)}, "STATE\u001f")
    for f in st.iterdir(): f.unlink()
    seen = {}
    for l in rows:
        j = json.loads(l.split("\u001f", 1)[1]); seen.setdefault((j["step"], j["who"]), []).append(j)
    ok(len(seen) == 2 * len(steps), "the hero and the way out stand through all %d states" % len(steps))
    def got(step, who, a=0, b=99999): return [j for j in seen.get((step, who), []) if a <= j["ms"] <= b]
    def false_words(js): return sorted({w for j in js for w in [j["status"]] + [str(x) for r in j["reads"] for x in r[1:3]] if w in FALSE_HERO})
    def false_way(js): return sorted({w for j in js for w in [j["verdict"]] + j["words"] if any(f in w for f in FALSE_WAY)})
    def by(js): return {r[0]: r for r in js[-1]["reads"]} if js else {"Firewall": [0] * 4, "Encryption": [0] * 4}
    claims = lambda js: [j["shield"].get("n") for j in js if j["shield"].get("n") in (0, 1, 2, 3)]
    early, all_, w = got("hanging", "hero", 0, 2300), got("hanging", "hero"), got("hanging", "way")
    ok(early and not false_words(all_) and early[-1]["status"] == "Checking" and all(r[2] == "Checking…" for r in early[-1]["reads"]), "hanging: the hero says it is checking, and nothing else %s" % false_words(all_))
    ok(all_ and not claims(all_), "hanging: the shield carries neither a tick, a cross nor a number")
    ok(all_ and all_[-1]["status"] == "Could not be checked" and all_[-1]["tone"] == "dim" and all(r[1] == "" and r[2] == "Could not be checked" for r in all_[-1]["reads"]), "hanging: it does not check for ever %s" % all_[-1:])
    ok(w and not false_way(w) and any("Reading the way out" in j["verdict"] for j in w), "hanging: the way out is being read, not missing %s" % false_way(w))
    ok(w and "could not be read" in w[-1]["verdict"], "hanging: and that does not go on for ever either %s" % w[-1:])
    end, w = got("dead", "hero"), got("dead", "way")
    ok(end and end[-1]["status"] == "Not all could be checked" and by(end)["Firewall"][1:] == ["", "Could not be checked", False] and by(end)["Encryption"][1:3] == ["", "Could not be checked"], "dead: neither the firewall nor the encryption is called off %s" % end[-1:])
    ok(end and not claims(end), "dead: the shield makes no claim")
    ok(w and not false_way(w) and "could not be read" in w[-1]["verdict"] and w[-1]["words"].count("Not known") >= 2, "dead: the way out is not known, not missing %s" % w[-1:])
    w = got("dead but online", "way")
    ok(w and not false_way(w) and w[-1]["verdict"] == "Online, all the way", "no route reading, but the sign-in check says online: that still counts %s" % w[-1:])
    early, end, w = got("slow but good", "hero", 0, 1400), got("slow but good", "hero"), got("slow but good", "way")
    ok(early and not false_words(early) and not false_way(w), "slow: nothing false before the answer %s %s" % (false_words(early), false_way(w)))
    ok(end and by(end)["Firewall"][1] == "On" and by(end)["Encryption"][1:3] == ["On", "An encrypted volume is in use"] and claims(end[-1:]) and claims(end)[-1] in (2, 3), "slow: then it says what it read %s" % end[-1:])
    ok(w and "192.0.2.1" in w[-1]["words"] and "192.0.2.7" in w[-1]["words"], "slow: then the way out names both addresses %s" % w[-1:])
    end = got("really off", "hero")
    ok(end and by(end)["Firewall"][1:] == ["Off", "Inbound is open", True] and by(end)["Encryption"][1:3] == ["None", "No encrypted volume"] and end[-1]["tone"] == "hot", "really off: that is still said, and hot %s" % end[-1:])


def cage(tree, stubs, h, r, more, mark):
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": str(stubs) + ":" + os.environ["PATH"],
           "HOME": str(h), "XDG_RUNTIME_DIR": str(r), "PYTHONDONTWRITEBYTECODE": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0242-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman",
           "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland", "NYXUS_BIN_DIR": str(stubs), **more}
    qs = real("qs") or real("quickshell")
    # VER-0548 #7 (same fix as group 1): the runner's scratch HOME has no .nyx-test
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK",
                str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        p = subprocess.run(["timeout", "-k", "5", "80", real("cage") or "cage", "--", qs, "-p", str(tree / PROBE)],
                           env=env, capture_output=True, text=True)
    log = p.stdout + p.stderr
    if os.environ.get("T0242_KEEP"): pathlib.Path(os.environ["T0242_KEEP"]).write_text(log)
    return [l[l.index(mark):] for l in log.splitlines() if mark in l], log


def boot(target, extra_stubs=(), tag="", custom=None):
    tag = tag or target[7:16].lower() or "home"
    tree = RUN / ("tree-" + tag); tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | (cd %s && tar -xf -)" % tree,
                   shell=True, cwd=QS, check=True)
    (tree / PROBE).write_text(PROBE_QML.replace("TARGET", target))
    stubs = RUN / ("bin-" + tag); stubs.mkdir()
    # custom maps a stub name to its own script (e.g. an answer that is garbage, not death)
    for name in sorted(set(FAILERS + tuple(extra_stubs) + tuple(custom or ()))):
        (stubs / name).write_text((custom or {}).get(name, "#!/bin/sh\nexit 1\n")); (stubs / name).chmod(0o755)
    h = RUN / ("h-" + tag); r = RUN / ("x-" + tag)
    (h / ".config" / "nyxus").mkdir(parents=True); (h / ".local" / "share").mkdir(parents=True); (h / ".cache").mkdir()
    r.mkdir(); r.chmod(0o700)
    (h / ".config" / "nyxus" / "settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    rows, log = cage(tree, stubs, h, r, {}, "SHOWN\u001f")
    return (rows[-1].split("\u001f")[1:] if rows else None), log

BAD = []
def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond: BAD.append(what)

def main():
    if "state" not in sys.argv[2:]: left_and_shown_again()
    if "return" not in sys.argv[2:]: three_answers()
    if {"return", "state"} & set(sys.argv[2:]): print("test_t0242_pages2_shown: " + ("PASS" if not BAD else "FAIL %d" % len(BAD))); return 1 if BAD else 0
    t, log = boot("SetPageRecovery.qml")
    ok(t is not None, "Recovery loads and speaks with dead readers")
    ok(bool(t) and any("could not be read" in x for x in t), "Recovery: a dead reader is said")
    ok(bool(t) and not any("nothing has crashed" in x for x in t), 'Recovery: no "nothing has crashed" unread')
    ok(bool(t) and not any("The first one is made within the hour" in x for x in t), "Recovery: no within-the-hour promise from a dead snapshots helper")
    ok(bool(t) and not any("No restore point from before today yet" in x for x in t), 'Recovery: no "No restore point from before today" unread')
    ok(bool(t) and not any("No restore points yet" in x for x in t), 'Recovery: no "No restore points yet" unread')

    t, log = boot("SetPageOnline.qml")
    ok(t is not None, "Online loads and speaks with a dead lister")
    ok(bool(t) and any("The accounts could not be read" in x for x in t), "Online: the dead lister is said")
    ok(bool(t) and not any("No online accounts" in x for x in t), 'Online: no "No online accounts" unread')

    # fault 20: the real lister answers ok:false with exit 0 when it cannot read
    t, log = boot("SetPageOnline.qml", tag="online-okfalse",
                  custom={"python3": '#!/bin/sh\necho \'{"ok": false, "error": "keyring locked"}\'\nexit 0\n'})
    ok(t is not None, "Online loads when the lister answers ok:false")
    ok(bool(t) and any("The accounts could not be read" in x for x in t), "Online: ok:false is honoured as a failed read")
    ok(bool(t) and not any("No online accounts" in x for x in t), 'Online: no "No online accounts" out of ok:false')

    t, log = boot("SetPageSharing.qml")
    ok(t is not None, "Sharing loads and speaks with a dead status helper")
    ok(bool(t) and any(x.strip() == "Not known" for x in t), "Sharing: an unanswered status reads Not known")
    ok(bool(t) and not any("Not installed" in x for x in t), 'Sharing: no "Not installed" unread')
    ok(bool(t) and not any("Nothing is shared" in x for x in t), 'Sharing: no "Nothing is shared" unread')
    ok(bool(t) and not any("Sharing is off" in x for x in t), 'Sharing: no "Sharing is off" unread')
    ok(bool(t) and not any("Needs the samba package" in x for x in t), 'Sharing: no "Needs the samba package" unread')
    ok(bool(t) and not any("which is missing" in x for x in t), "Sharing: no gio-is-missing claim unread")

    t, log = boot("SetPageSessions.qml")
    ok(t is not None, "Sessions loads and speaks with a dead layout tool")
    ok(bool(t) and any("could not be read" in x for x in t), "Sessions: the dead tool is said")
    ok(bool(t) and not any("No layout saved yet" in x for x in t), 'Sessions: no "No layout saved yet" unread')
    ok(bool(t) and not any(x.strip() == "Ready" for x in t), 'Sessions: no "Ready" beside a dead tool')

    # fault 18: Account's one script exits 0 with every tool dead — sh itself dead is the same face
    t, log = boot("SetPageAccount.qml", extra_stubs=("sh",))
    ok(t is not None, "Account loads and speaks with dead readers")
    ok(bool(t) and any("could not be read" in x for x in t), "Account: a dead reader is said")
    ok(bool(t) and not any("No failed sign-in recorded" in x for x in t), 'Account: no "No failed sign-in recorded" unread')
    ok(bool(t) and not any("No encrypted volumes" in x for x in t), 'Account: no "No encrypted volumes" unread')
    ok(bool(t) and not any("No accounts found" in x for x in t), 'Account: no "No accounts found" unread')
    ok(bool(t) and not any("only people with a password" in x for x in t), 'Account: no "Guest Off" claim unread')
    ok(bool(t) and not any(x.strip() == "Create" for x in t), "Account: Create guest is not offered while the id tool is dead")

    t, log = boot("SetPageNetwork.qml")
    ok(t is not None, "Network loads and speaks with dead helpers")
    ok(bool(t) and any("The VPN list could not be read" in x for x in t), "Network: a dead VPN reader is said")
    ok(bool(t) and not any("No VPN set up" in x for x in t), 'Network: no "No VPN set up" unread')
    ok(bool(t) and any("The proxy helper could not be read" in x for x in t), "Network: the dead proxy helper is said")
    ok(bool(t) and not any("No wired port was found" in x for x in t), 'Network: no "No wired port was found" out of a dead nmcli')
    ok(bool(t) and any("the wired ports are not known" in x for x in t), "Network: the dead port lister is said")

    t, log = boot("SetPagePower.qml")
    ok(t is not None, "Power loads with dead readers")
    ok(bool(t) and any("every wake writes a line" in x for x in t), "Power: the sleeps reading exists and is honest when empty")
    ok(bool(t) and not any("On mains power" in x for x in t), 'Power: no "On mains power" with the power service unread')
    ok(bool(t) and not any("This computer has no battery" in x for x in t), 'Power: no "no battery" claim with the power service unread')
    ok(bool(t) and any("The power service could not be read" in x for x in t), "Power: the dead power service is said")

    t, log = boot("SetPageNotifications.qml")
    ok(t is not None, "Notifications loads")
    ok(bool(t) and any("none arrived since midnight" in x for x in t), 'Notifications: "Today" counts since midnight and is honest when quiet')

    t, log = boot("SetPageBluetooth.qml", extra_stubs=("systemctl",))
    ok(t is not None, "Bluetooth loads with a dead systemctl")
    ok(bool(t) and not any("The Bluetooth service is not running" in x for x in t), 'Bluetooth: no "service is not running" out of a dead systemctl')
    ok(bool(t) and any("could not be checked" in x for x in t), "Bluetooth: the dead service probe is said")

    print("test_t0242_pages2_shown: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
    return 1 if BAD else 0

try:
    sys.exit(main())
finally:
    shutil.rmtree(RUN, ignore_errors=True)
