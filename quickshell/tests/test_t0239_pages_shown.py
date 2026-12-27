#!/usr/bin/env python3
"""T-0239 group 1: Updates, Firewall and Storage, loaded for real and walked through every state a reading can be in,
judged by what is SHOWN.

Two windows per page in a headless cage: the walk, and one in which no tool ever ends. Every tool the page asks is a stand-in that answers from a file, so one page walks
through: reading, first read failed, good, good then failed, Try again (while reading, and after), good again, an answer
that is garbage, one with fields missing, and a valid answer with nothing in it. In each state the page may say only what
it was told: never "up to date", "off", "empty", "0" or "Done" on behalf of a tool that did not answer. The table behind
the steps is t0239-claims.md on the ticket.

Nothing real is asked or changed: pkexec, systemctl, firewall-cmd, disk and update tools are stand-ins, D-Bus is not there.
A window that cannot be drawn FAILS this test, it never skips it.

    python3 -I -B tests/test_t0239_pages_shown.py TREE [updates|firewall|storage]     T0239_SHOTS=dir keeps a picture of each step
"""
import concurrent.futures, fcntl, json, os, pathlib, re, shutil, subprocess, sys, tempfile

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
PAGES = sys.argv[2:] or ["updates", "firewall", "storage"]
SHOTS = os.environ.get("T0239_SHOTS", "")
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0239-", dir=BASE))
SEP = "\u001f"

# One stand-in for every tool. Its answer is the file $ST/<key>: the first line is the exit code, or "hang" (it waits
# until the file says something else); the rest is what it prints. No file = it dies without a word. "held", then an exit
# code, then the answer: it has read that answer already and gives it only once the file says something else, which is a
# reading that began before the page was left and ends after it was shown again.
STAND_IN = r"""#!/bin/sh
n=${0##*/}
case $n in
  python3) k=$(/usr/bin/basename "$1")-$2;;
  systemctl) case "$*" in "is-active "*) k=active-$2;; *is-enabled*) k=weekly;; *"--user show"*) k=timer-user;; "show "*) k=timer-system;; *enable*|*disable*) k=weekly-write;; *) k=none;; esac;;
  nyxus-update|nyxus-storage|firewall-cmd) k=$n$1;;
  paccache) k=$n$2;;
  pacman) case "$1" in -Qdtq) k=pacman-Qdtq;; -Qi) k=pacman-Qi;; *) k=pacman;; esac;;
  du) case "$*" in *"$HOME"|*max-depth*) k=du-home;; *) k=du;; esac;;
  pkexec) k=pkexec; [ -n "$2" ] && echo "$*" >> "$ST/asked";;
  *) k=$n;;
esac
f=$ST/$k
if [ -f "$f" ] && [ "$(/usr/bin/head -n1 "$f")" = held ]; then
  c=$(/usr/bin/sed -n 2p "$f"); a=$(/usr/bin/tail -n +3 "$f")
  while [ -f "$f" ] && [ "$(/usr/bin/head -n1 "$f")" = held ]; do /usr/bin/sleep 0.05; done
  printf '%s\n' "$a"; exit "$c"
fi
while [ -f "$f" ] && [ "$(/usr/bin/head -n1 "$f")" = hang ]; do /usr/bin/sleep 0.05; done
[ -f "$f" ] || exit 1
[ "$(/usr/bin/head -n1 "$f")" = real ] && exec /usr/bin/$n "$@"
/usr/bin/tail -n +2 "$f"
[ -f "$f.err" ] && /usr/bin/cat "$f.err" >&2
exit "$(/usr/bin/head -n1 "$f")"
"""
NAMES = """python3 systemctl nyxus-update nyxus-storage nyxus-secure nyxus-shell-mode nyxus-listeners-check checkupdates firewall-cmd
pkexec sudo su paccache pacman du find df journalctl flatpak gio fwupdmgr ip hyprctl wl-copy nyxus-files lsblk snapper nmcli bluetoothctl
rfkill wpctl pactl pw-cli playerctl brightnessctl loginctl powerprofilesctl notify-send reboot poweroff shutdown curl wget tailscale
udisksctl smartctl busctl gdbus dbus-send xdg-open systemd-run systemd-inhibit upower ddcutil nyxus-update-check nyxus-store""".split()

PROBE = """import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    property var steps: STEPS
    property int at: -1
    property int waited: 0
    FloatingWindow {
        id: w
        visible: true; implicitWidth: 1100; implicitHeight: HIGH
        color: "#0b0710"
        Loader { id: ld; width: 1100; height: HIGH }
    }
    function walk(it, out) {
        if (!it || it.visible === false) return;
        if (it.text !== undefined && String(it.text) !== "") out.push(String(it.text).replace(/\\n/g, " "));
        for (var i = 0; i < it.children.length; ++i) walk(it.children[i], out);
    }
    function buttons(it, t, out) {
        if (!it || it.visible === false) return out;
        if (it.text === t && it.clicked !== undefined && it.press !== undefined) out.push(it);
        for (var i = 0; i < it.children.length; ++i) buttons(it.children[i], t, out);
        return out;
    }
    // the row with this title, and the switch in it
    function row(it, t) {
        if (!it || it.visible === false) return null;
        if (it.title === t && it.activated !== undefined) return it;
        for (var i = 0; i < it.children.length; ++i) { var r = row(it.children[i], t); if (r) return r; }
        return null;
    }
    function knob(it) {
        if (!it || it.visible === false) return null;
        if (it.checked !== undefined && it.toggled !== undefined) return it;
        for (var i = 0; i < it.children.length; ++i) { var r = knob(it.children[i]); if (r) return r; }
        return null;
    }
    function drawing(it) {
        if (!it || it.visible === false) return "";
        if (it.artState !== undefined && it.art !== undefined && it.title !== undefined) return it.art + " " + JSON.stringify(it.artState) + " TITLE=" + it.title;
        for (var i = 0; i < it.children.length; ++i) { var r = drawing(it.children[i]); if (r) return r; }
        return "";
    }
    function shown() { var out = []; walk(ld.item, out); out.push("ART=" + drawing(ld.item)); out.push("COUNT=" + UpdateWatch.count + " KNOWN=" + (UpdateWatch.checkedAt > 0)); return out; }
    Process { id: put; onExited: root.act() }
    Process { id: grab; onExited: root.next() }
    // A stand-in whose file still says "hang" sleeps in a loop forever; qs's own shutdown then waits on it until the
    // outer `timeout 240` kills the whole group (the updates walk ends on u26 with two of them). So before quitting,
    // rewrite every file still saying "hang" or "held" -- the loops see the change within 0.05 s and die -- then quit.
    Process { id: unhang; onExited: quitSoon.restart() }
    Timer { id: quitSoon; interval: 250; onTriggered: Qt.quit() }
    function finish() {
        unhang.command = ["/bin/sh", "-c", 'for f in "$ST"/*; do if [ -f "$f" ] && /usr/bin/head -n1 "$f" | /usr/bin/grep -qE "^(hang|held)$"; then echo 1 > "$f"; fi; done'];
        unhang.running = true;
    }
    function next() {
        at++;
        if (at >= steps.length) { root.finish(); return; }
        put.command = ["sh", Quickshell.env("ST") + "/steps/" + at]; put.running = true;
    }
    function act() {
        var s = steps[at], p = ld.item;
        waited = 0;
        if (s.act === "load") ld.setSource(Qt.resolvedUrl("TARGET"), {});
        else if (s.act === "reshow") p.reshown();
        else if (s.act.indexOf("press:") === 0) {
            var n = s.act.slice(6).split("#"), b = buttons(p, n[0], [])[Number(n[1] || 1) - 1];     // "press:Reload#2" = the second one
            if (b) b.clicked(); else console.log("NOBUTTON " + s.name + " " + s.act);
        } else if (s.act.indexOf("open:") === 0) row(p, s.act.slice(5)).activated();
        else if (s.act.indexOf("switch:") === 0) { var k = knob(row(p, s.act.slice(7))); if (k.enabled) k.toggled(!k.checked); else console.log("NOBUTTON " + s.name); }
        else if (s.act.indexOf("pick:") === 0) p.svcPick = s.act.slice(5);
        else if (s.act.indexOf("undo:") === 0) {              // how an undo came out, as UpdateWatch tells the page; none is run
            var u = JSON.parse(s.act.slice(5)), j = UpdateWatch.rollbackJob;
            j.meta = { from: "updates", route: "downgrade" }; j.seen = true; j.phase = u.phase; j.code = u.code; j.result = u.result; j.finished();
        } else if (s.act.indexOf("unlock:") === 0) p.runDiskAction("unlock", s.act.slice(7));
        else if (s.act.indexOf("set:") === 0) { var kv = s.act.slice(4).split("="); SettingsStore.setValue(kv[0], JSON.parse(kv[1])); }
        poll.restart();
    }
    // a step is looked at once its own words are there (or after eight seconds, and then the test says what is missing)
    Timer {
        id: poll; interval: 100; repeat: true
        onTriggered: {
            root.waited += 100;
            if (ld.status === Loader.Error) { console.log("LOADFAIL"); poll.stop(); root.finish(); return; }
            var s = root.steps[root.at], out = ld.status === Loader.Ready ? root.shown() : [];
            var there = out.length > 1 && s.until.every(function (u) { return out.some(function (x) { return u.charAt(0) === "=" ? x.trim() === u.slice(1) : x.indexOf(u) >= 0; }); });
            if (!(there && root.waited >= s.least) && root.waited < 8000) return;
            poll.stop();
            console.log("SHOWN\\u001f" + s.name + "\\u001f" + out.join("\\u001f"));
            var dir = Quickshell.env("SHOTS");
            if (dir) { grab.command = ["/bin/sh", "-c", '/usr/bin/sleep 0.4; exec /usr/bin/grim "$1"', "sh", dir + "/" + s.name + ".png"]; grab.running = true; } else root.next();
        }
    }
    Timer { interval: 700; running: true; onTriggered: root.next() }
}
"""


def real(tool):
    """The program itself, past the log-only stand-ins scripts/run-tests.sh puts first in PATH (as tests/test_t0207_no_alien.py)."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin"]:
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


def step(name, act, until, no, files=None, least=0):
    """One state: change what the stand-ins answer, do `act`, wait for the words `until`, then none of `no` may be there.
    files: stand-in key -> (exit code, what it prints) | "hang" | "real" | None (it dies). "x.err" is what x says on stderr.
    In both lists a word is part of a line, "=word" a whole line."""
    return dict(name=name, act=act, until=list(until), no=list(no), least=least, files=files or {})


def boot(page, steps, high, limit=0):
    tree = RUN / ("t-" + page + ("-limit" if limit else ""))
    shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "tests"))
    bin_, st, h, x = (RUN / (p + page + ("-limit" if limit else "")) for p in ("b-", "s-", "h-", "x-"))
    for d in (bin_, st / "steps", st / "zones", h / ".config/nyxus", h / ".local/share/Trash/files", h / ".cache/thumbnails", h / "Downloads", x):
        d.mkdir(parents=True)
    x.chmod(0o700)
    for n in NAMES:
        (bin_ / n).write_text(STAND_IN); (bin_ / n).chmod(0o755)
    for n, xml in ZONES.items():
        (st / "zones" / (n + ".xml")).write_text(xml)
    for q in tree.glob("SetPage*.qml"):              # the absolute paths of the root door and its helper
        s = q.read_text(encoding="utf-8")
        s2 = s.replace("/usr/bin/pkexec", str(bin_ / "pkexec")).replace("/usr/local/libexec/nyxus-firewall-helper", str(bin_ / "sudo")) \
              .replace("/etc/firewalld/zones", str(st / "zones")).replace("/usr/lib/firewalld/zones", "/nonexistent")
        if limit: s2 = re.sub(r"page\.within\(\d+,", "page.within(%d," % limit, s2)       # the same limits, only shorter
        if s2 != s: q.write_text(s2, encoding="utf-8")
    for i, s in enumerate(steps):
        sh = []
        for k, v in s["files"].items():
            f = st / "steps" / ("%d-%s" % (i, k.replace("/", "_")))
            if v is None:
                sh.append('rm -f "%s"' % (st / k))
                continue
            f.write_text(v if isinstance(v, str) else "%d\n%s" % v)
            sh.append('mv -f "%s" "%s"' % (f, st / k))
        (st / "steps" / str(i)).write_text("\n".join(sh) + "\ntrue\n")
    (h / ".config/nyxus/settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    (tree / "qs-probe-t0239.qml").write_text(PROBE.replace("TARGET", "SetPage%s.qml" % page.capitalize()).replace("HIGH", str(high))
        .replace("STEPS", json.dumps([{k: s[k] for k in ("name", "act", "until", "least")} for s in steps])), encoding="utf-8")
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": "%s:/usr/bin" % bin_, "ST": str(st), "HOME": str(h),
           "XDG_RUNTIME_DIR": str(x), "TMPDIR": str(x), "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_BIN_DIR": str(bin_), "SHOTS": SHOTS,
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0239-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0239-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
    qs, cage = real("qs") or real("quickshell"), real("cage")
    if not qs or not cage:
        return {}, "quickshell or cage is not installed"
    cmd = "exec %s -p %s" % (qs, tree / "qs-probe-t0239.qml")
    if SHOTS and real("wlr-randr"):
        cmd = "%s --output HEADLESS-1 --custom-mode 1100x%d; %s" % (real("wlr-randr"), high, cmd)
    p = subprocess.run(["timeout", "-k", "5", "240", cage, "--", "/bin/sh", "-c", cmd], env=env, capture_output=True, text=True)
    log = re.sub(r"\x1b\[[0-9;]*m", "", p.stdout + p.stderr)
    got = {}
    for line in log.splitlines():
        if "SHOWN" + SEP in line:
            f = line.split("SHOWN" + SEP, 1)[1].split(SEP)
            got[f[0]] = f[1:]
    return got, log


BAD = []
sys.stdout.reconfigure(line_buffering=True)
def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n         " + str(detail)[:600]))
    if not cond: BAD.append(what)


# What a page starts to change something, or for a press; everything else is a reader. A reader has a time limit, and it is
# asked again (`fresh`) when the page is shown again. The full count of Storage is the one that is not: it runs only when
# asked, and it says when it was made.
ACTS = {"firewall": ["apply", "ruleWrite"], "updates": ["autoGate", "shellModeProc", "txCopy", "hyprReload", "undoPreview"],
        "storage": ["cleaner", "trashOpen", "trashWeeklyWrite", "diskAction"]}


def readers(page):
    src = (QS / ("SetPage%s.qml" % page.capitalize())).read_text(encoding="utf-8")
    found = {m[2]: m[3] for m in re.finditer(r"\n    (Reading|Process) \{\n        id: (\w+)(.*?)\n    \}\n", src, re.S)}
    loose = [i for i, b in found.items() if i not in ACTS[page] and "command: page.within(" not in b and i + ".command = page.within(" not in src]
    ok(len(found) > len(ACTS[page]) + 3 and not loose, "%s: every reader has a time limit" % page, loose or sorted(found))
    once = [i for i in found if i not in ACTS[page] + ["analyser", "cacheProc"] and i + ".fresh()" not in src]
    ok(not once and (page != "updates" or "cacheProc.old = cacheProc.running" in src), "%s: every reader can be asked for an answer that begins now" % page, once)


def judge(page, steps, limit, got, log):
    print(page + (" with a limit of %d s" % limit if limit else ""))
    if not limit: readers(page)
    if not got:
        ok(False, "%s: the page was drawn" % page, log[-1500:])
        return
    for line in log.splitlines():
        if "NOBUTTON" in line or re.search(r"SetPage%s\.qml.*(TypeError|ReferenceError|is not a type)" % page.capitalize(), line):
            ok(False, "%s: no error of its own" % page, line)
    for s in steps:
        t = got.get(s["name"])
        if t is None:
            ok(False, "%s was reached" % s["name"], log[-600:])
            continue
        # a word in a list is part of a line; "=word" is the whole line
        has = lambda w: any(x.strip() == w[1:] if w.startswith("=") else w in x for x in t)
        miss = [w for w in s["until"] if not has(w)]
        lies = [w for w in s["no"] + ["undefined", "NaN", "Invalid Date"] if has(w)]
        ok(not miss and not lies, s["name"], "missing %s, but shown %s\n         in: %s" % (miss, lies, " | ".join(t)[:1500]) if miss or lies else "")


J = lambda **k: (0, json.dumps(k))
dead = lambda d: {k: None for k in d}
hang = lambda d: {k: "hang" for k in d}
held = lambda v: "held\n%d\n%s" % v          # v is what was true before

# ── Updates ─────────────────────────────────────────────────────────────────────────────────────────
CHECK, NYX = "nyxus-update--check", "nyxus-update--json"
ONE = (10, "linux-lts 6.12.1-1 -> 6.12.2-1\n")
NYX0 = J(channel=True, nyxus=[], adopt=[], shell_mode="system")
NYX2 = J(channel=True, nyxus=[{"name": "nyxus-shell", "from": "2.0", "to": "2.1", "changes": []}], adopt=["nyxus-icons"], shell_mode="own")
FW0 = (0, '{"Devices":[]}')
REST = {
    "updates-io.py-cadence": J(ok=True, install_enabled=False, install="", check_enabled=True, check="every 6 hours"),
    "updates-io.py-notes": J(ok=True, found=False),
    "store-io.py-lastupdate": J(ok=True, found=True, ts=1766600000, count=1, status="completed", undo="ok", pair="10..11", pre=10, post=11, kernel=False,
                                upgraded=[{"name": "mesa", "from": "1-1", "to": "2-1"}], installed=[], removed=[], downgraded=[], reinstalled=[]),
    "store-io.py-mode": J(helperVerbs=["downgrade-files"]),
    "snapshots-io.py-cache-check": J(ok=True, packages=[{"name": "mesa", "version": "1-1", "state": "ready"}], files=["/x/mesa"]),
    "settings-io.py-pacman-history": J(ok=True, transactions=[]),
    "nyxus-shell-mode": (0, '{"mode":"own","system_installed":true}'),
}
LAST = lambda pre, name: J(ok=True, found=True, ts=1766600000 + pre * 1000, count=1, status="completed", undo="ok", pair="%d..%d" % (pre, pre + 1), pre=pre, post=pre + 1, kernel=False,
                           upgraded=[{"name": name, "from": "1-1", "to": "2-1"}], installed=[], removed=[], downgraded=[], reinstalled=[])
KEPT = lambda name: J(ok=True, packages=[{"name": name, "version": "1-1", "state": "ready"}], files=["/x/" + name])
CURRENT = ["Everything is up to date", "=Up to date", "all current"]
UNREAD = ["No update recorded", "No update in the last", "never automatic", "No changes yet", "not installed", "nothing offered", "No firmware updates"]
NO_SOURCE = ["No update source set up", "no Nyxus update source yet", "the desktop is current", "Nyxus is up to date"]
UPDATES = [
    step("u01 reading for the first time", "load",
         ['ART=find', "Checking for updates", "Reading the update schedule", "=Reading the update record", "Checking for Nyxus updates"],
         CURRENT + UNREAD + NO_SOURCE + ["Could not read the update schedule", "KNOWN=true", "=Install all"],
         {CHECK: "hang", NYX: "hang", "fwupdmgr": "hang", **hang(REST)}),
    step("u02 the first read failed", "wait",
         ['ART=update {"n":0,"on":false', "The update servers could not be reached", "The last check did not finish", "The Nyxus updates could not be read", "The firmware service could not be read",
          "Could not read the update schedule", "The update log could not be read", "The update record could not be read"],
         CURRENT + UNREAD + NO_SOURCE + ["Checked at", "KNOWN=true", "=Install all"],
         {CHECK: (1, ""), NYX: (1, '{"error":"no"}'), "fwupdmgr": (1, '{"Error":{"Code":1}}'), **dead(REST)}),
    step("u03 Try again, while it reads", "press:Check now", ["Checking for updates", "Checking for Nyxus updates"],
         CURRENT + NO_SOURCE + ["could not be reached", "did not finish", "firmware service could not", "=Done"], {CHECK: "hang", NYX: "hang", "fwupdmgr": "hang"}),
    step("u04 Try again failed too, so the button is not Done", "wait", ["The update servers could not be reached", "The Nyxus updates could not be read"],
         CURRENT + ["=Done", "=Install all"], {CHECK: (1, ""), NYX: (1, '{"error":"no"}'), "fwupdmgr": (0, "")}),
    step("u05 good again, with updates", "reshow",
         ["3 updates are waiting", "Checked at", "linux-lts", "nyxus-shell", "Takes over 1 part", "every 6 hours", "The earlier version is saved here", "Put 1 version back",
          "No update in the last 45 days", "No changes yet", "No firmware updates offered", "=Use the updated desktop", "COUNT=1 KNOWN=true", "=Install all"],
         ["could not be read", "Could not"], {CHECK: ONE, NYX: NYX2, "fwupdmgr": FW0, **REST}),
    step("u06 the Nyxus half dies after a good read", "reshow",
         ["The Nyxus updates could not be read, so nothing is known", "1 update is waiting", "not counted here"], CURRENT + NO_SOURCE + ["=nyxus-shell", "Takes over"], {NYX: None}),
    step("u07 no package waits, and the Nyxus half is not known", "reshow", ['ART=update {"n":0,"on":false', "Not everything could be checked", "Partly checked", "COUNT=0"],
         ["TITLE=Everything is up to date", "=Up to date", "Nyxus is up to date"], {CHECK: (0, "")}),
    step("u08 the same in the look without the big picture", "set:theme_bleed=false", ["Not everything could be checked", "Partly checked"], ["=Up to date", "Nyxus is up to date"]),
    step("u09 good, one waiting", "set:theme_bleed=true", ["Not everything could be checked"], []),
    step("u10 good, one waiting", "reshow", ["1 update is waiting", "Nyxus is up to date", "COUNT=1"], ["could not be read"], {CHECK: ONE, NYX: NYX0}),
    step("u11 lines that are no packages", "reshow", ["Could not check", "Update information is not available", "The last check did not finish", "COUNT=1"],
         CURRENT + ["Checked at", "404"], {CHECK: (0, "error: not a list\n<html>404</html>\n")}),
    step("u12 a checker that was killed", "reshow", ["Could not check", "COUNT=1"], CURRENT, {CHECK: (137, "")}, least=600),
    step("u13 no checker at all: then the desktop is not known either", "reshow", ["Could not check", "The Nyxus updates could not be read"], CURRENT + NO_SOURCE, {CHECK: (2, "")}),
    step("u14 answers without their fields", "reshow",
         ["The Nyxus updates could not be read", "The firmware service could not be read", "Could not read the update schedule", "The update log could not be read", "The update record could not be read"],
         ["=Up to date"] + UNREAD + NO_SOURCE, {CHECK: (0, ""), NYX: (0, "{}"), "fwupdmgr": (0, "{}"), **{k: (0, "{}") for k in REST}}),
    step("u15 answers that say ok and nothing more", "reshow", ["Could not read the update schedule", "The update log could not be read", "The update record could not be read"],
         UNREAD, {k: (0, '{"ok":true}') for k in REST}, least=900),
    step("u16 the package cache is dead", "reshow", ["The package cache could not be read"], ["checking…", "Looking in the package cache", "Put 1 version back"],
         {**REST, "snapshots-io.py-cache-check": None}),
    step("u17 the list of what the helper can do is dead", "reshow", ["The package helper could not be read"], ["not installed yet", "Put 1 version back"],
         {"snapshots-io.py-cache-check": REST["snapshots-io.py-cache-check"], "store-io.py-mode": None}),
    step("u18 valid, and nothing waits", "reshow", ['ART=update {"n":0,"on":true,"v":1}', "Everything is up to date", "=Up to date", "Nyxus is up to date", "No firmware updates offered", "COUNT=0", "Looks for updates every 6 hours"],
         ["could not be read", "Could not", "=Install all"], {CHECK: (0, ""), NYX: NYX0, "fwupdmgr": FW0, **REST}),
    step("u18a shown again, and what is read is what was true before", "reshow", ["Checking for updates"], ["=Install all"],
         {CHECK: held(ONE), "updates-io.py-cadence": held(J(ok=True, install_enabled=False, install="", check_enabled=True, check="every 9 hours"))}),
    step("u18b left and shown again before that answer came: it is not used", "reshow", ["Everything is up to date", "COUNT=0", "Looks for updates every 6 hours"],
         ["1 update is waiting", "every 9 hours", "=Install all"], {CHECK: (0, ""), "updates-io.py-cadence": REST["updates-io.py-cadence"]}, least=900),
    step("u18c another update went in: the record read before it is held back", "reshow", ["Reading the update record…"], ["goes back to #", "Put 1 version back", "=Undo update", "The earlier version is saved here"],
         {"store-io.py-lastupdate": held(LAST(10, "mesa"))}),
    step("u18d shown again: only the newest one can be undone", "reshow", ["goes back to #12", "Put 1 version back"], ["goes back to #10"],
         {"store-io.py-lastupdate": LAST(12, "zlib"), "snapshots-io.py-cache-check": KEPT("zlib")}, least=900),
    step("u18e and while the record is read again nothing can be undone", "reshow", ["Reading the update record…"], ["goes back to #", "Put 1 version back", "=Undo update"], {"store-io.py-lastupdate": "hang"}, least=900),
    step("u18f good again", "wait", ["goes back to #12", "Put 1 version back"], [], {"store-io.py-lastupdate": LAST(12, "zlib")}),
    step("u18g Check first is asked, and the password prompt stands", "press:Check first", ["goes back to #12"], ["would change this"], {"pkexec": "hang"}),
    step("u18h left and shown again, another update went in, and then it answers for the one before", "reshow", ["goes back to #14"], ["would change this", "#12"],
         {"store-io.py-lastupdate": LAST(14, "zlib"), "pkexec": J(ok=True, plan=dict(when="2026-12-25 10:00:00", pre=12, post=13, package_count=1, files=3))}, least=900),
    step("u18i one waits, and the same list is not offered while it is asked again", "reshow", ["1 update is waiting", "=Install all"], [], {CHECK: ONE, "store-io.py-lastupdate": REST["store-io.py-lastupdate"], "snapshots-io.py-cache-check": REST["snapshots-io.py-cache-check"]}),
    step("u18j shown again, while it reads", "reshow", ["Checking for updates"], ["=Install all", "=linux-lts", "1 update is waiting"], {CHECK: "hang", NYX: "hang"}, least=900),
    step("u18k the packages are in, the Nyxus half is not", "wait", ["TITLE=Checking for updates"], ["=Install all"], {CHECK: ONE}, least=900),
    step("u18l good again", "reshow", ["Everything is up to date"], ["=Install all"], {CHECK: (0, ""), NYX: NYX0}),
    step("u19 no Nyxus source, and a schedule that is off", "reshow", ["no update source yet", "No update source set up", "Background looking is off"], ["the desktop is current", "could not be read"],
         {NYX: J(channel=False, nyxus=[], adopt=[], shell_mode=""), "updates-io.py-cadence": J(ok=True, install_enabled=False, install="", check_enabled=False, check="")}),
    step("u20 (the buttons are at rest)", "wait", ["=Check now"], [], least=2200),
    step("u21 a reload that fails is not Done", "press:Reload#2", ["The reload did not go through"], ["=Done"], {"hyprctl": (1, "")}),
    step("u22 an undo that was lost: not 'not undone', and what waits is asked again", 'undo:{"phase":"lost","code":-1,"result":null}',
         ["The undo did not finish", "1 update is waiting", "COUNT=1"], ["were not put back", "Nothing was changed", "TITLE=Everything is up to date"], {CHECK: ONE}),
    step("u23 an undo stopped at its time limit", 'undo:{"phase":"ended","code":124,"result":null}', ["The undo did not finish", "stopped before it finished"], ["were not put back", "Nothing was changed"]),
    step("u24 an undo whose engine said nothing", 'undo:{"phase":"ended","code":1,"result":null}', ["The earlier versions were not put back", "without an answer"], ["The earlier versions are back"]),
    step("u25 an undo that worked", 'undo:{"phase":"ended","code":0,"result":{"ok":true}}', ["The earlier versions are back", "1 update is waiting"], ["not put back", "did not finish"]),
    step("u26 what was waiting before it is not offered while it is asked again", 'undo:{"phase":"ended","code":0,"result":{"ok":true}}', ["TITLE=Checking for updates", 'ART=find {"n":0'],
         ["=linux-lts", "=Install all", "1 update is waiting"], {CHECK: "hang", NYX: "hang"}),
]

# ── Firewall ────────────────────────────────────────────────────────────────────────────────────────
SEC, FWD, UFW, LST = "nyxus-secure", "active-firewalld", "active-ufw", "nyxus-listeners-check"
zone = lambda z: {"firewall-cmd--get-default-zone": (0, z + "\n"), "firewall-cmd--get-zone-of-interface=eno1": (0, z + "\n"),
                  "firewall-cmd--get-active-zones": (0, z + " (default)\n  interfaces: eno1\n")}
FWCMD = {**zone("public"), "firewall-cmd--get-services": (0, "ssh http https samba\n"), "ip": (0, "default via 10.0.0.1 dev eno1\n")}
def listeners(**k):
    return J(**{**dict(ok=True, findings=0, firewall={"running": True, "state": "active"}, listeners=[
        dict(proto="tcp", port=22, verdict="expected", name="sshd", process="sshd (pid 1)", scope="all", problems=[],
             reach=[dict(iface="eno1", zone="public", where="public", state="open")]),
        dict(proto="tcp", port=631, verdict="local", name="cups", scope="local")]), **k})
ON, OFF, UP, DOWN = (0, "firewall=on\ndns=off\n"), (0, "firewall=off\n"), (0, "active\n"), (3, "inactive\n")
CALLED_OPEN = ["The firewall is off", "The firewall is not running", "nothing is being blocked", "=Turn on", "=Start", "are allowed"]
CALLED_SAFE = ["=Blocking", "The firewall is on", "=Turn off", "are turned away"]
UNKNOWN = ["The firewall could not be read", "=Try again", "not known"]
FIREWALL = [
    step("f01 reading for the first time", "load", ['"wait":true}', "Reading the firewall", "Asking which firewall service runs"],
         CALLED_OPEN + CALLED_SAFE + ["no service running", "could not be read", "=Remove"], {SEC: "hang", FWD: "hang", UFW: DOWN, LST: "hang", **FWCMD}),
    step("f02 the first read failed", "wait", ['"wait":true}'] + UNKNOWN + ["nyxus-secure did not answer", "The listening check gave no answer"],
         CALLED_OPEN + CALLED_SAFE + ["=Remove", "Read from firewalld", "Find a service", "turn it on above"], {SEC: (1, ""), FWD: UP, LST: (1, "")}),
    step("f03 good", "reshow", ['ART=wall {"on":true,"wait":false}', "The firewall is on", "=Blocking", "1 service, 1 port", "everything not listed is blocked", "Only expected programs can be reached", "Show 1 program only"],
         CALLED_OPEN + ["could not", "1 programs", "1 services", "1 ports"], {SEC: ON, LST: listeners()}),
    step("f04 good, then failed", "reshow", UNKNOWN + ["The listening check gave no answer"], CALLED_OPEN + CALLED_SAFE + ["=Remove", "sshd", "Show 1 program"], {SEC: (1, ""), LST: None}),
    step("f05 Try again, while it reads", "press:Try again", ['"wait":true}', "Reading the firewall"], CALLED_OPEN + CALLED_SAFE + ["=Remove", "could not be read"], {SEC: "hang", LST: "hang"}),
    step("f06 Try again failed too", "wait", UNKNOWN, CALLED_OPEN + CALLED_SAFE, {SEC: (1, ""), LST: None}),
    step("f07 shown again, while it reads", "reshow", ["Reading the firewall"], CALLED_OPEN + CALLED_SAFE, {SEC: "hang", FWD: held(UP)}),
    step("f07a nyxus-secure has answered, systemd has not: no word yet", "wait", ["Reading the firewall"], CALLED_OPEN + CALLED_SAFE, {SEC: ON}, least=700),
    step("f08 good again", "wait", ["The firewall is on", "=Blocking", "=Remove"], CALLED_OPEN, {FWD: UP}),
    step("f08a shown again, and no reader has answered yet: not on, not blocking", "reshow", ['"wait":true}', "Reading the firewall"], CALLED_OPEN + CALLED_SAFE + ["=Remove", "Only expected programs", "1 service, 1 port"],
         {SEC: "hang", FWD: "hang", LST: "hang"}, least=1500),
    step("f08b only systemd has answered", "wait", ["Reading the firewall"], CALLED_OPEN + CALLED_SAFE, {FWD: UP}, least=700),
    step("f08c good again", "wait", ["The firewall is on", "=Blocking", "=Remove"], CALLED_OPEN, {SEC: ON, LST: listeners()}),
    step("f08d shown again, and systemd's answer is on its way", "reshow", ["Reading the firewall"], CALLED_OPEN + CALLED_SAFE, {FWD: held(UP)}, least=500),
    # f08d's question to systemd is still under way here, with the answer from before: it must not stand for this one
    step("f09 systemd does not answer: that is not 'not running'", "reshow", UNKNOWN + ["did not say which firewall service runs", "It could not be checked whether the firewall is running"],
         CALLED_OPEN + CALLED_SAFE + ["no service running", "No supported firewall", "nothing is blocked", "firewalld is unknown", "Anyone on every network"],
         {FWD: None, UFW: None, LST: listeners(ok=False, findings=1, firewall={"running": False, "state": "unknown"})}),
    step("f10 an answer that is neither on nor off", "reshow", UNKNOWN, CALLED_OPEN + CALLED_SAFE, {SEC: (0, "firewall=\n@@##\n"), FWD: UP, UFW: DOWN}),
    step("f11 the two answers contradict each other", "reshow", ['"wait":true}'] + UNKNOWN + ["disagree about the firewall"], CALLED_OPEN + CALLED_SAFE, {SEC: OFF}),
    step("f12 listeners without their fields", "reshow", ["The firewall is on", "The listening check gave no answer"], ["need a look", "needs a look", "0 reachable", "=Clean", "=Check"],
         {SEC: ON, LST: (0, '{"firewall":{"running":true},"listeners":[{"name":"sshd","proto":"tcp","port":22,"verdict":"expected"}]}')}),
    step("f13 one finding", "reshow", ["1 needs a look"], ["1 need a look"], {LST: listeners(ok=False, findings=1)}),
    step("f14 the check could not list the programs", "reshow", ["could not read everything it needs"], ["Only expected programs", "=Clean", "0 reachable"],
         {LST: listeners(listeners=[]), LST + ".err": "nyxus-listeners-check: ss: [Errno 2] No such file\n"}),
    step("f15 there is no such zone file", "reshow", ["The firewall is on", "Rules not readable", "the rules of this zone could not be read"],
         ["Nothing is let in", "everything not listed is blocked", "Everything not listed", "=Remove"], {LST: listeners(), LST + ".err": None, **zone("nosuchzone")}),
    step("f16 the trusted zone lets everything in", "reshow", ["The zone in use trusts everyone", "a trusted zone", "this zone lets everything in"],
         ["=Blocking", "are turned away", "=0", "Everything not listed", "Nothing is let in"], zone("trusted")),
    step("f17 a zone with rules of another kind", "reshow", ["1 rule of another kind is not listed here"], ["Nothing is let in", "everything not listed", "Service · http"], zone("ruled")),
    step("f18 good again", "reshow", ["The firewall is on", "=Blocking", "Service · dhcpv6-client", "=Remove"], ["Rules not readable"], {LST: "hang", **zone("public")}, least=1800),   # and no Done of the listening check beside the next ones
    step("f19 a refused press", "press:Turn off", ["it was cancelled or a tool is missing", "The firewall is on"], ["=Done", "Firewall updated"], {"pkexec": (126, "")}),
    step("f20 a read that fails after it does not take its answer away", "press:Turn off", ["it was cancelled or a tool is missing"] + UNKNOWN, ["=Done", "Firewall updated"], {SEC: (1, "")}),
    step("f21 left and come back: its answer is told, and it is still no Done", "reshow", ["The firewall is on", "=Remove"], ["it was cancelled", "=Done"], {SEC: ON}),
    step("f22 a removal that was refused", "press:Remove", ["The password prompt was cancelled or refused", "Not changed"], ["=Done", "show the new rules"]),
    step("f23 saved, but not applied", "press:Remove", ["Saved, not applied"], ["Not changed", "=Done", "show the new rules"], {"pkexec": (5, "")}),
    step("f23a a service is picked", "pick:samba", ["=Allow samba"], []),
    step("f23b allowing it is refused", "press:Allow", ["The password prompt was cancelled or refused"], ["=Done", "Service · samba", "show the new rules"], {"pkexec": (126, "")}),
    step("f23c picked again", "pick:samba", ["=Allow samba"], []),
    step("f23d and allowed: the rules are read again", "press:Allow", ["=Done", "Allowed samba"], ["cancelled or refused", "Not changed"], {"pkexec": (0, "")}),
    step("f24 turned off: not on until it is read", "press:Turn off", ["Reading the firewall", "Firewall updated"], CALLED_SAFE + CALLED_OPEN, {"pkexec": (0, ""), SEC: "hang", FWD: DOWN}),
    step("f25 off", "wait", ['ART=wall {"on":false,"wait":false}', "The firewall is off", "=Turn on", "Connections from outside are allowed", "The firewall is not running, so nothing is blocked"],
         CALLED_SAFE + ["everything not listed is blocked", "Everything not listed", "=Remove"], {SEC: OFF, FWD: DOWN, LST: listeners(firewall={"running": False, "state": "inactive"})}),
    step("f25a turned on elsewhere: 'on' is in, and systemd has not answered in this round", "reshow", ['"wait":true}', "Reading the firewall"], CALLED_OPEN + CALLED_SAFE, {SEC: ON, FWD: "hang", LST: listeners()}, least=900),
    step("f25b and then it does", "wait", ["The firewall is on", "=Blocking"], CALLED_OPEN, {FWD: UP}),
    step("f25c off again", "reshow", ["The firewall is off", "=Turn on"], CALLED_SAFE, {SEC: OFF, FWD: DOWN}),
    step("f26 off, then dead", "reshow", UNKNOWN, ["The firewall is off"] + CALLED_OPEN[2:] + CALLED_SAFE, {SEC: None}),
    step("f27 the same in the look without the big picture", "set:theme_bleed=false", ["this page cannot say whether the firewall is on", "=Try again"], CALLED_OPEN[2:] + ["Off · connections"]),
    step("f28 back", "set:theme_bleed=true", UNKNOWN, []),
    step("f29 ufw runs: that is not off", "reshow", ['"wait":true}', "Another firewall is running", "ufw keeps its own rules"], ["The firewall is off"] + CALLED_OPEN[2:] + CALLED_SAFE, {SEC: OFF, UFW: UP, LST: listeners()}),
]
ZONES = {
    "public": '<?xml version="1.0" encoding="utf-8"?>\n<zone>\n  <service name="dhcpv6-client"/>\n  <port port="6001-6010" protocol="udp"/>\n</zone>\n',
    "trusted": '<?xml version="1.0" encoding="utf-8"?>\n<zone target="ACCEPT">\n  <forward/>\n</zone>\n',
    "ruled": '<?xml version="1.0" encoding="utf-8"?>\n<zone>\n  <rule family="ipv4">\n    <source address="10.0.0.9"/>\n    <service name="http"/>\n    <reject/>\n  </rule>\n</zone>\n',
}

# ── Storage ─────────────────────────────────────────────────────────────────────────────────────────
LIST, UNLOCK, SMART = "nyxus-storagelist", "nyxus-storageunlock", "nyxus-storagesmart"
DF = (0, "Filesystem Size Used Avail Use% Mounted on\n/dev/x 954G 460G 488G 49% /\n")
DISKS = J(ok=True, tools=dict(smartctl=True, udisksctl=True), devices=[
    dict(name="nvme0n1", path="/dev/nvme0n1", type="disk", model="Disk_One", system=True, sizeText="954 GB", canSmart=True),
    dict(name="sdb1", path="/dev/sdb1", type="part", fstype="crypto_LUKS", label="Safe", removable=True, sizeText="8 GB", canUnlock=True, mounted=False, mounts=[])])
DRY = (0, "==> finished dry run: 1 candidates (disk space saved: 1.23 GiB)\n")
NODRY = (0, "==> no candidate packages found for pruning\n")
logs = lambda n: (0, "Archived and active journals take up %s in the file system.\n" % n)
SIZES = {"du": (0, "2048\t/x\n"), "find": "real", "paccache-dk2": DRY, "paccache-duk0": NODRY, "pacman": (0, "pacman\n"), "pacman-Qdtq": (0, "libfoo\n"), "pacman-Qdtq.err": None,
         "pacman-Qi": (0, "Installed Size  : 2.00 MiB\n"), "journalctl": logs("900.0M"), "flatpak": (1, " 1. org.x.Y  stable\n")}
CLEAN = ["nothing to clean now", "nothing to trim now", "the Trash is empty", "Nothing in Downloads", "No leftover packages", "Every runtime is in use", "nothing cached now", "=None", "=Empty"]
DBUS = "Failed to connect to user scope bus\n"
STORAGE = [
    step("s01 reading for the first time", "load", ['ART=disk {}', "Reading the system disk", "=Measuring…", "Reading the drives…", "=Reading…"],
         CLEAN + ["could not", "Could not", "Off · the Trash", "0%", "No health tool"], {**SIZES, "df": "hang", LIST: "hang", "weekly": "hang", "du": "hang"}),
    step("s02 the first read failed", "wait",
         ['ART=disk {}', "The disk could not be read", "Not readable · the disk tool did not answer", "=Could not be measured", "the Trash could not be measured", "their size could not be measured",
          "so it is not known whether this is on", "The journal's size could not be measured"],
         CLEAN + ["0%", "Off · the Trash", "No health tool", "Reading the drives"], {**dead(SIZES), "df": (1, ""), LIST: (1, ""), "weekly": (1, ""), "weekly.err": DBUS}),
    step("s03 shown again, while it reads", "reshow", ["Reading the system disk", "Reading the drives…"], ["The disk could not be read", "Not readable", "Off · the Trash", "0%"],
         {"df": "hang", LIST: "hang", "weekly": "hang"}),
    step("s04 good again", "wait", ['ART=disk {"v":0.49}', "488 GiB free", "Reading the drives…"], [], {"df": DF}),
    step("s05 good again, every reading", "reshow",
         ["1.2 GiB can go", "now 900 MiB", "1 package nothing needs", "1 runtime no installed app uses", "Nothing in Downloads is older than 90 days", "Off · the Trash", "=Disk One", "=Safe", "=Unlock"],
         ["could not", "Could not"], {LIST: DISKS, "weekly": (1, "disabled\n"), "weekly.err": None, **SIZES}),
    step("s05a shown again, while it reads: none of the figures from before", "reshow", ['ART=disk {}', "Reading the system disk", "Reading the drives…", "=Measuring…"],
         ["488 GiB", "=Disk One", "=Unlock", "1.2 GiB can go", "now 900 MiB", "Off · the Trash"], {"df": "hang", LIST: "hang", "weekly": "hang", "paccache-dk2": "hang"}, least=900),
    step("s05b good again", "reshow", ["488 GiB free", "1.2 GiB can go", "now 900 MiB", "Off · the Trash", "=Disk One", "=Unlock"], [], {"df": DF, LIST: DISKS, "weekly": (1, "disabled\n"), "paccache-dk2": DRY}),
    step("s06 a wrong passphrase", "unlock:/dev/sdb1", ["Incorrect passphrase"], ["=Done"], {UNLOCK: (1, '{"ok":false,"note":"Incorrect passphrase"}')}),
    step("s07 the list read right after it does not wipe it", "wait", ["Incorrect passphrase", "=Unlock"], ["=Done"], least=900),
    step("s08 an unlock that answers nothing is not a yes", "unlock:/dev/sdb1", ["The disk tool gave no readable answer"], ["Incorrect passphrase", "=Done"], {UNLOCK: (0, "")}),
    step("s09 a health check without a verdict", "press:Check health", ["Health could not be read"], ["SMART read complete", "=Done"], {SMART: (0, '{"ok":true,"note":"SMART read complete","smart":{}}')}),
    step("s10 a health check with one", "press:Check health", ["SMART passed"], ["Health could not"], {SMART: (0, '{"ok":true,"note":"SMART passed","smart":{"smart_status":{"passed":true}}}')}, least=1900),     # its own Done is over before the next
    step("s10a left and come back: a health that was read then is not today's", "reshow", ["=Check health", "now 900 MiB"], ["SMART passed"], least=900),
    step("s11 a cleanup that was refused", "press:Trim", ["System logs: the password prompt was dismissed"], ["=Done", "=Cleaned"], {"pkexec": (126, "")}),
    step("s11a left and come back right after a refusal: still no Done", "reshow", ["now 900 MiB", "=Trim"], ["password prompt was dismissed", "=Done", "=Cleaned"]),
    step("s12 stopped at the time limit: something may be gone", "press:Trim", ["stopped at the time limit", "=Trim"], ["nothing was removed", "=Done"], {"pkexec": (124, "")}),
    step("s13 cleaned: the old size is not said again", "press:Trim", ["=Cleaned", "not measured yet"], ["now 900 MiB", "=Trim"], {"pkexec": (0, ""), "journalctl": "hang"}),
    step("s14 and then the new size is", "wait", ["nothing to trim now", "48.0 MiB"], ["now 900 MiB"], {"journalctl": logs("48.0M")}, least=1900),
    step("s15 nothing could be counted", "press:Measure", ["Your folders could not be counted"], ["Measured ", "Counted ·", "=Done", "Installed programs", "0 B"],
         {"du-home": None, "du": (0, ""), "pacman-Qi": None}),
    step("s16 good, then garbage and dead tools", "reshow", ["The disk could not be read", "The disk tool gave no readable answer", "=Could not be measured"],
         ["=Disk One", "0%", "nothing to clean now", "No leftover packages"],
         {"df": (0, "Filesystem Size\n??? - - - -\n"), LIST: (0, "<html>"), "paccache-dk2": None, "pacman-Qdtq": (1, ""), "pacman-Qdtq.err": "error: could not open database\n"}),
    step("s17 the same in the look without the big picture", "set:theme_bleed=false", ["Could not read the disk"], ["- used of", "=Reading…"]),
    step("s18 back", "set:theme_bleed=true", ["The disk could not be read"], []),
    step("s19 a list without its fields", "reshow", ["The disk tool gave no readable answer"], ["Reading the drives…", "No health tool"], {LIST: (0, '{"ok":true}')}, least=700),
    step("s20 a list with no disk in it", "reshow", ["the disk tool found no disk at all"], ["Reading the drives…", "No health tool"], {LIST: J(ok=True, tools={}, devices=[])}),
    step("s21 valid, and nothing to clean", "reshow", ["488 GiB free", "nothing to clean now", "No leftover packages", "Every runtime is in use", "nothing to trim now", "the Trash is empty"], ["could not be read", "ould not be measured", "Could not read"],
         {**SIZES, "df": DF, LIST: DISKS, "paccache-dk2": NODRY, "pacman-Qdtq": (1, ""), "flatpak": (0, ""), "journalctl": logs("48.0M")}),
    step("s22 the weekly switch, and the timer refuses", "switch:Empty every week", ["Could not change the weekly empty timer", "Off · the Trash"], ["On · once a week"], {"weekly-write": None}),
    step("s23 the weekly switch works", "switch:Empty every week", ["On · once a week"], ["Could not change", "Off · the Trash"], {"weekly-write": (0, ""), "weekly": (0, "enabled\n")}),
    step("s24 the Trash does not open", "open:Open the Trash", ["Could not open the Trash."], [], {"nyxus-files": None}),
]

# Readers that never end: a good page, shown again, and not one tool answers. After its limit each reading has failed.
LIMITS = {
    "updates": [step("ul1 good", "load", ["1 update is waiting", "goes back to #10"], [], {CHECK: ONE, NYX: NYX0, "fwupdmgr": FW0, **REST}),
                step("ul2 nobody answers any more", "reshow", ["Checking for updates", "Reading the update record…"], ["=Install all", "goes back to #"], {CHECK: "hang", NYX: "hang", "fwupdmgr": "hang", **hang(REST)}),
                step("ul3 and after the limit it says so", "wait", ["Could not check", "The Nyxus updates could not be read", "The firmware service could not be read", "Could not read the update schedule",
                     "The update log could not be read", "The update record could not be read"], CURRENT + UNREAD + ["=Install all", "goes back to #", "TITLE=Checking"])],
    "firewall": [step("fl1 good", "load", ["The firewall is on", "=Blocking", "=Remove"], [], {SEC: ON, FWD: UP, UFW: DOWN, LST: listeners(), **FWCMD}),
                 step("fl2 nobody answers any more", "reshow", ["Reading the firewall"], CALLED_OPEN + CALLED_SAFE, {SEC: "hang", FWD: "hang", UFW: "hang", LST: "hang"}),
                 step("fl3 and after the limit it says so", "wait", UNKNOWN + ["The listening check gave no answer"], CALLED_OPEN + CALLED_SAFE + ["=Remove", "Reading the firewall"]),
                 step("fl4 half an answer: firewalld runs, and then the tool hangs", "reshow", UNKNOWN, CALLED_OPEN + CALLED_SAFE, {SEC: ON, UFW: DOWN, FWD: UP, "firewall-cmd--get-default-zone": "hang"}, least=2600)],
    "storage": [step("sl1 good", "load", ["488 GiB free", "=Disk One", "now 900 MiB"], [], {**SIZES, "df": DF, LIST: DISKS, "weekly": (1, "disabled\n")}),
                step("sl2 nobody answers any more", "reshow", ["Reading the system disk", "Reading the drives…"], ["488 GiB"], {"df": "hang", LIST: "hang", "weekly": "hang", "du": "hang"}),
                step("sl3 and after the limit it says so", "wait", ["The disk could not be read", "Not readable · the disk tool did not answer", "=Could not be measured", "so it is not known whether this is on"],
                     CLEAN + ["488 GiB", "=Disk One", "Reading the drives", "=Measuring…"])],
}

WALK = {"updates": (UPDATES, 4200), "firewall": (FIREWALL, 2400), "storage": (STORAGE, 3000)}
try:
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    for name in PAGES:                       # the walk and the readers that never end: two windows of one page, at the same time
        steps, high = WALK[name]
        with open(lockp, "w") as lk, concurrent.futures.ThreadPoolExecutor(2) as pool:
            fcntl.flock(lk, fcntl.LOCK_EX)
            walk, limit = pool.submit(boot, name, steps, high), pool.submit(boot, name, LIMITS[name], high, 2)
            walk, limit = walk.result(), limit.result()
        judge(name, steps, 0, *walk)
        judge(name, LIMITS[name], 2, *limit)
    print("test_t0239_pages_shown: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
finally:
    shutil.rmtree(RUN, ignore_errors=True)
sys.exit(1 if BAD else 0)
