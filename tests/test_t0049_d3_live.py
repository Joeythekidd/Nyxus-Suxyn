#!/usr/bin/env python3
"""T-0049: the Settings findings of the final audit (T-0042, domain 3) that only show on a RUNNING shell.

Each part builds the real QML headless (Qt's offscreen platform, a copy of quickshell/, its own HOME and runtime
folder, no session bus, no system bus) and goes in by the door a person uses: the page is opened, the settings store
is changed the way a Settings control or a Reset row changes it, and the real component is read afterwards.

  F-D3-09  the terminal's colours follow the look: Appearance and Layer Lab find and run the colours writer, and the
           page's own message shows when that cannot be done
  F-D3-03  the Bluetooth pairing prompt is on by default and "Reset all settings" leaves it on (PRP-0073)
  F-D3-02  Settings > Date & time > Reset reaches the Clock's focus timer at once
  F-D3-04  Settings > Notifications > Reset takes the per-app rules back too, and the running shell follows
  F-D3-08  Sticky, Slow and Bounce keys are offered only where the service they need is installed: the rows are on
           the Accessibility page and in search with it, and in neither without it (the owner, 2026-12-19)

On ship ce05028a every part fails (kept as the control log of the ticket).
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile

repo = pathlib.Path(__file__).resolve().parent.parent
QS = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg)
    if not cond: bad += 1

HEAD = "import Quickshell\nimport Quickshell.Io\nimport QtQuick\nShellRoot {\n    id: root\n    function say(step, o) { o.step = step; console.log(\"T49 \" + JSON.stringify(o)); }\n"
PLAN = """
    property int at: 0
    Timer { id: step; interval: root.plan[0][0]; running: true
        onTriggered: { var p = root.plan[root.at]; p[1](); root.at++; if (root.at < root.plan.length) { step.interval = root.plan[root.at][0]; step.start(); } } }
}
"""

# Under scripts/run-tests.sh the first `qs` (and `cage`) on PATH is a stand-in that only prints TRIPWIRE. These runs are
# sealed (own HOME and runtime folder, no bus), so they take the real programs by full path; PATH itself goes to the
# shell under test untouched, so every other stand-in (sudo, pkexec, systemctl, ...) is still what it would reach.
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

def run(qs, body, settings=None, prepare=None, secs=60, cage=None, more_env=None):
    """One headless run. Returns ({step: reading}, the scratch HOME's files as {relative path: text}, log).
    `cage`: run inside that headless compositor (a PanelWindow such as BtPair cannot be built on Qt's offscreen platform)."""
    work = pathlib.Path(tempfile.mkdtemp(prefix="t49-"))
    try:
        tree = work / "tree" / "quickshell"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        (tree / "zz_t0049.qml").write_text(HEAD + body + PLAN, encoding="utf-8")
        home = work / "h"
        (home / ".config/nyxus").mkdir(parents=True); (work / "r").mkdir(mode=0o700)
        doc = {"schema_version": 5}; doc.update(settings or {})
        (home / ".config/nyxus/settings.json").write_text(json.dumps(doc))
        if prepare: prepare(work, home)
        (work / "bin").mkdir()
        for tool in ("hyprctl", "udevadm", "nyxus-brightness"):   # silent stand-ins: a page's probe must not hear this machine
            (work / "bin" / tool).write_text("#!/bin/sh\nexit 0\n"); (work / "bin" / tool).chmod(0o755)
        env = {"PATH": "%s%s%s" % (work / "bin", os.pathsep, os.environ.get("PATH", "/usr/bin")), "LANG": "C.UTF-8", "HOME": str(home),
               "XDG_RUNTIME_DIR": str(work / "r"), "QT_QPA_PLATFORM": "offscreen", "PYTHONDONTWRITEBYTECODE": "1",
               "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look"),   # PRP-0102
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus"}
        for k, v in (more_env or {}).items(): env[k] = v.replace("@WORK@", str(work))
        cmd = [qs, "-p", str(tree / "zz_t0049.qml")]
        if cage:
            env.update({"QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1", "WLR_BACKENDS": "headless",
                        "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman"})
            cmd = [cage, "--"] + cmd
        r = subprocess.run(["timeout", "-k", "5", str(secs)] + cmd, env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        files = {}
        for p in sorted((home / ".config").rglob("*")):
            if p.is_file():
                try: files[str(p.relative_to(home))] = p.read_text(encoding="utf-8")
                except (OSError, UnicodeDecodeError): pass
    finally:
        shutil.rmtree(work, ignore_errors=True)
    rows = {}
    for m in re.finditer(r"T49 (\{.*\})", log):
        d = json.loads(m.group(1)); rows[d["step"]] = d
    return rows, files, log

def need(rows, steps, log, what):
    miss = [s for s in steps if s not in rows]
    ok(not miss, "%s: every reading came back%s" % (what, "" if not miss else " (missing %s)\n%s" % (miss, log[-1800:])))
    return not miss

# ── F-D3-09 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
WRITER = repo / "ghostty" / "nyxus-ghostty-theme"
MSG = "Could not update the terminal colours to match the look."
LOOK = ".config/ghostty/nyxus-look.conf"
APPEARANCE = """
    SetPageAppearance { id: page }
    property var plan: [
        [3500, function () { root.say("opened", { notes: page.failNotes }); page.writeGhosttyLook("magma"); }],
        [1500, function () { root.say("magma", { notes: page.failNotes }); }],
        [200,  function () { Qt.quit(); }]
    ]
"""
LAYERLAB = """
    SetPageLayerLab { id: page }
    property var plan: [
        [3000, function () { root.say("opened", { notes: page.failNotes }); page.writeGhosttyLook("magma"); }],
        [1500, function () { root.say("magma", { notes: page.failNotes }); }],
        [200,  function () { Qt.quit(); }]
    ]
"""
def beside(work, home):          # the writer next to the shell folder: a checkout, and ~/.config on an installed desktop
    (work / "tree/ghostty").mkdir(); shutil.copy2(WRITER, work / "tree/ghostty/nyxus-ghostty-theme")
def in_config(work, home):       # only in the person's config folder (the shell itself runs from somewhere else)
    (home / ".config/ghostty").mkdir(parents=True); shutil.copy2(WRITER, home / ".config/ghostty/nyxus-ghostty-theme")
    (home / ".config/ghostty/config").write_text("config-file = ?nyxus-look.conf\n")
def failing(work, home):
    (work / "tree/ghostty").mkdir(); p = work / "tree/ghostty/nyxus-ghostty-theme"; p.write_text("#!/bin/sh\nexit 3\n"); p.chmod(0o755)
def config_but_no_writer(work, home):
    (home / ".config/ghostty").mkdir(parents=True); (home / ".config/ghostty/config").write_text("font-size = 12\n")

def ghostty(qs):
    print("F-D3-09: the terminal's colours follow the look")
    rows, files, log = run(qs, APPEARANCE, prepare=beside)
    if need(rows, ["opened", "magma"], log, "Appearance, writer beside the shell folder"):
        ok("qs-blackhole" not in log and "Process failed to start" not in log, "the command is a real path, and it starts (no 'qrc:/qs-blackhole', no 'failed to start' in the log)")
        ok(files.get(LOOK, "").startswith("# GENERATED by ghostty/nyxus-ghostty-theme — MAGMA"),
           "opening the page and then choosing MAGMA writes the terminal's MAGMA colours (%r)" % files.get(LOOK, "no file")[:60])
        ok(rows["opened"]["notes"] == [] and rows["magma"]["notes"] == [], "and the page shows no error (%s)" % rows["magma"]["notes"])
    rows, files, log = run(qs, APPEARANCE.replace('page.writeGhosttyLook("magma")', "0"), prepare=beside)
    if need(rows, ["opened"], log, "Appearance, opened and left alone"):
        ok(files.get(LOOK, "").startswith("# GENERATED by ghostty/nyxus-ghostty-theme — ICE"),
           "just opening the page brings the terminal in step with the look in use (ICE here) (%r)" % files.get(LOOK, "no file")[:60])
    rows, files, log = run(qs, APPEARANCE, prepare=in_config)
    if need(rows, ["opened", "magma"], log, "Appearance, writer only in ~/.config/ghostty"):
        ok(files.get(LOOK, "").startswith("# GENERATED by ghostty/nyxus-ghostty-theme — MAGMA") and rows["magma"]["notes"] == [],
           "the writer in the person's own config folder is found too (%r, %s)" % (files.get(LOOK, "no file")[:40], rows["magma"]["notes"]))
    rows, files, log = run(qs, LAYERLAB, prepare=beside)
    if need(rows, ["opened", "magma"], log, "Layer Lab"):
        ok(files.get(LOOK, "").startswith("# GENERATED by ghostty/nyxus-ghostty-theme — MAGMA") and rows["magma"]["notes"] == [],
           "Layer Lab, the other look writer, does the same (%r, %s)" % (files.get(LOOK, "no file")[:40], rows["magma"]["notes"]))
    rows, files, log = run(qs, APPEARANCE, prepare=failing)
    if need(rows, ["opened", "magma"], log, "Appearance, a writer that fails"):
        ok(rows["magma"]["notes"] == [MSG], "a writer that fails (exit 3) puts the page's message up (%s)" % rows["magma"]["notes"])
    rows, files, log = run(qs, APPEARANCE, prepare=config_but_no_writer)
    if need(rows, ["opened", "magma"], log, "Appearance, a Ghostty config with no writer"):
        ok(rows["opened"]["notes"] == [MSG] and LOOK not in files,
           "a Ghostty config with NO writer: the message shows, it is not silently skipped (%s)" % rows["opened"]["notes"])
    rows, files, log = run(qs, APPEARANCE)
    if need(rows, ["opened", "magma"], log, "Appearance, no Ghostty config at all"):
        ok(rows["magma"]["notes"] == [] and not any(k.startswith(".config/ghostty") for k in files),
           "no Ghostty config at all: nothing to update, so no message and nothing written (%s)" % rows["magma"]["notes"])

# ── F-D3-03 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
BTPAIR = """
    BtPair { id: bp }
    function now() { return { wanted: bp.wanted, state: bp.stateLine(), page: SettingsStore.boolValue("bt_pair_agent", true), doc: SettingsStore.doc }; }
    property var plan: [
        [2600, function () { root.say("start", root.now()); SettingsStore.setValue("bt_pair_agent", false); }],
        [900,  function () { root.say("switched-off", root.now()); SettingsStore.setValue("clock_24h", true); SettingsStore.resetAll(); }],
        [1200, function () { root.say("reset-all", root.now()); SettingsStore.setValue("clock_24h", true); }],
        [2200, function () { root.say("later", root.now()); SettingsStore.flush(); }],
        [500,  function () { Qt.quit(); }]
    ]
"""
BTPAIR_START = """
    BtPair { id: bp }
    property var plan: [
        [2800, function () { root.say("start", { wanted: bp.wanted, state: bp.stateLine(), doc: SettingsStore.doc }); }],
        [200,  function () { Qt.quit(); }]
    ]
"""
def btpair(qs):
    print("F-D3-03: the Bluetooth pairing prompt is on by default (PRP-0073)")
    cage = real("cage")
    if not cage:
        ok(False, "cage is not installed, so the pairing sheet (a panel window) could not be built"); return
    rows, files, log = run(qs, BTPAIR, cage=cage)
    if need(rows, ["start", "switched-off", "reset-all", "later"], log, "a new account"):
        ok(rows["start"]["wanted"] is True and rows["start"]["state"] != "off", "a new account has the prompt on (%s)" % rows["start"]["state"])
        ok("bt_pair_agent" not in rows["start"]["doc"], "and nothing had to be WRITTEN for that: the file still holds only its version (%s)" % rows["start"]["doc"])
        ok(rows["switched-off"]["wanted"] is False and rows["switched-off"]["state"] == "off", "the switch still turns it off (%s)" % rows["switched-off"]["state"])
        ok(rows["reset-all"]["wanted"] is True and rows["reset-all"]["page"] is True, "Reset all settings brings it back ON, in the shell and on the Bluetooth page (%s)" % rows["reset-all"])
        ok(rows["later"]["wanted"] is True and "bt_pair_agent" not in rows["later"]["doc"], "and it stays on after another setting is changed (%s)" % rows["later"])
    rows, files, log = run(qs, BTPAIR_START, settings={"clock_24h": True}, cage=cage)
    if need(rows, ["start"], log, "the next start after a reset"):
        ok(rows["start"]["wanted"] is True, "the next start, with other settings in the file and no key for it: still on (%s)" % rows["start"])
    rows, files, log = run(qs, BTPAIR_START, settings={"clock_24h": True, "bt_pair_agent": False}, cage=cage)
    if need(rows, ["start"], log, "someone who switched it off"):
        ok(rows["start"]["wanted"] is False and rows["start"]["state"] == "off", "someone who switched it off keeps it off (%s)" % rows["start"])
    page = (QS / "SetPageBluetooth.qml").read_text(encoding="utf-8")
    ok('boolValue("bt_pair_agent", false)' not in page and page.count('boolValue("bt_pair_agent", true)') == 2,
       "the Bluetooth page's switch and its line of text read the same default")

# ── F-D3-02 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
FOCUS = """
    ClockApp { id: clock }
    function now() { return { clock: clock.focus, defaults: clock.focusDefaults, ready: clock.slotReady,
                              page: { work: SettingsStore.value("focus_work", 25), short: SettingsStore.value("focus_short", 5) } }; }
    property var plan: [
        [3200, function () { root.say("start", root.now()); SettingsStore.setValues({ focus_work: 45, focus_short: 10, focus_long: 30, focus_rounds: 6, focus_dnd: false, focus_auto: false, focus_chime: false }); }],
        [1500, function () { root.say("set", root.now()); SettingsStore.clearValues(RESETKEYS); }],
        [1500, function () { root.say("reset", root.now()); SettingsStore.setValue("focus_work", 50); }],
        [1200, function () { root.say("set-again", root.now()); SettingsStore.resetAll(); }],
        [1500, function () { root.say("reset-all", root.now()); }],
        [200,  function () { Qt.quit(); }]
    ]
"""
def focus(qs):
    print("F-D3-02: a Date & time Reset reaches the Clock's focus timer")
    page = (QS / "SetPageDatetime.qml").read_text(encoding="utf-8")
    m = re.search(r'SetResetRow\s*\{[^}]*?keys:\s*\[([^\]]*)\]', page, re.S)
    keys = re.findall(r'"([a-z0-9_]+)"', m.group(1)) if m else []
    ok({"focus_work", "focus_short", "focus_long", "focus_rounds", "focus_dnd", "focus_auto", "focus_chime"} <= set(keys),
       "the page's own Reset row is what is pressed here (%d keys)" % len(keys))
    rows, files, log = run(qs, FOCUS.replace("RESETKEYS", json.dumps(keys)))
    if not need(rows, ["start", "set", "reset", "set-again", "reset-all"], log, "the Clock"): return
    first = rows["start"]["clock"]; d = rows["start"].get("defaults") or {}
    ok(rows["start"]["ready"] is True and first == d, "the Clock starts on its stated defaults (%s)" % first)
    s = rows["set"]["clock"]
    ok((s["work"], s["short"], s["long"], s["rounds"], s["dnd"], s["auto"], s["chime"]) == (45, 10, 30, 6, False, False, False),
       "it follows the page: 45 / 10 / 30, 6 rounds, three switches off (%s)" % s)
    ok(rows["reset"]["clock"] == first and rows["reset"]["page"] == {"work": 25, "short": 5},
       "after the page's Reset the Clock is back on every default at once, the same as the page shows (%s)" % rows["reset"]["clock"])
    ok(rows["set-again"]["clock"]["work"] == 50 and rows["reset-all"]["clock"] == first, "and after Reset all settings too (%s)" % rows["reset-all"]["clock"])
    # the three places that state a default say the same thing
    on_page = {}
    for k, v in re.findall(r'key:\s*"focus_([a-z]+)"\s*;?\s*\n?\s*defaultValue:\s*([0-9a-z]+)', page):
        on_page[k] = {"true": True, "false": False}.get(v, int(v) if v.isdigit() else v)
    ok(len(on_page) == 7 and all(d.get(k) == v for k, v in on_page.items()), "the Clock's defaults are the page's defaults (%s)" % on_page)

# ── F-D3-04 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
NOTIFY = """
    function now() { return { allow: Sys.appNotifyAllowed("Thunderbird"), sound: Sys.appNotifySound("Thunderbird"), stored: SettingsStore.value("notify_apps", null) }; }
    property var plan: [
        [2600, function () { root.say("start", root.now()); Sys.setAppNotifyRule("Thunderbird", "allow", false); Sys.setAppNotifyRule("Thunderbird", "sound", false); }],
        [900,  function () { root.say("muted", root.now()); SettingsStore.clearValues(RESETKEYS); }],
        [900,  function () { root.say("reset", root.now()); }],
        [200,  function () { Qt.quit(); }]
    ]
"""
def notify(qs):
    print("F-D3-04: a Notifications Reset takes the per-app rules back")
    page = (QS / "SetPageNotifications.qml").read_text(encoding="utf-8")
    m = re.search(r'SetResetRow\s*\{.*?keys:\s*\[(.*?)\]', page, re.S)
    keys = re.findall(r'"([a-z0-9_]+)"', re.sub(r"//[^\n]*", "", m.group(1))) if m else []
    rows, files, log = run(qs, NOTIFY.replace("RESETKEYS", json.dumps(keys)))
    if not need(rows, ["start", "muted", "reset"], log, "the per-app rules"): return
    ok(rows["start"]["allow"] is True and rows["muted"]["allow"] is False and rows["muted"]["stored"] is not None,
       "an app muted the way the page mutes it (Sys.setAppNotifyRule) is muted (%s)" % rows["muted"])
    ok(rows["reset"]["allow"] is True and rows["reset"]["sound"] is True and rows["reset"]["stored"] is None,
       "the page's Reset row unmutes it, in the file and in the running shell (%s)" % rows["reset"])

# ── F-D3-08 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
KEYS = """
    SetPageAccess { id: page }
    function card() {
        var found = null;
        function walk(o, d) {
            if (!o || found || d > 60) return;
            if (o.objectName === "keyboardAidsCard") { found = o; return; }
            var kids = o.children || [];
            for (var i = 0; i < kids.length; i++) walk(kids[i], d + 1);
            if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1);
        }
        walk(page, 0); return found;
    }
    // what a search for q says about the Accessibility page: [] = the page is not an answer
    function hits(q) { return SettingsCatalog.search(q).filter(function (r) { return r.key === "access"; })
                                             .map(function (r) { return r.hit ? String(r.hit.label) : "(the page)"; }); }
    property var plan: [
        [3200, function () { var c = root.card(); var o = { installed: SettingsCatalog.accessKeysInstalled, offered: page.keysOffered, card: c ? c.visible : null, find: {} };
                             var qs = ["sticky keys", "sticky", "slow keys", "slow keys delay", "bounce keys", "bounce", "filter keys", "mono audio", "contrast", "screen reader"];
                             for (var i = 0; i < qs.length; i++) o.find[qs[i]] = root.hits(qs[i]);
                             root.say("read", o); }],
        [200,  function () { Qt.quit(); }]
    ]
"""
def with_service(work, home):       # the two files scripts/install-a11y-input.sh puts down, under its own staging root
    lib = work / "root/usr/local/lib/nyxus"; lib.mkdir(parents=True)
    shutil.copy2(QS / "scripts/nyxus_accesskeys.py", lib / "nyxus-accesskeys"); (lib / "nyxus-accesskeys").chmod(0o755)
    unit = work / "root/etc/systemd/system"; unit.mkdir(parents=True); shutil.copy2(QS / "scripts/nyxus-accesskeys.service", unit / "nyxus-accesskeys.service")
def half_installed(work, home):     # the program without its unit: not a service that can start
    with_service(work, home); (work / "root/etc/systemd/system/nyxus-accesskeys.service").unlink()
def in_session(work, home):         # development: the filter runs in this session (its pid file names a live process)
    (work / "r/nyxus-accesskeys.pid").write_text("%d\n" % os.getpid())

ROWS = ["sticky keys", "sticky", "slow keys", "slow keys delay", "bounce keys", "bounce", "filter keys"]
def accesskeys(qs):
    print("F-D3-08: Sticky, Slow and Bounce keys are offered only where their service is installed")
    root_env = {"NYXUS_A11Y_ROOT": "@WORK@/root"}
    rows, files, log = run(qs, KEYS, prepare=with_service, more_env=root_env)
    if need(rows, ["read"], log, "service installed"):
        r = rows["read"]; f = r.get("find", {})
        ok(r.get("installed") is True and r.get("offered") is True and r.get("card") is True, "service installed: the Keyboard aids card is shown (installed %s, card %s)" % (r.get("installed"), r.get("card")))
        ok(all(f.get(q) for q in ROWS), "and search finds its rows (%s)" % {q: f.get(q) for q in ROWS})
        ok(f.get("slow keys delay") == ["Slow keys delay"], "by the row's own name where the page's words do not have it (%s)" % f.get("slow keys delay"))
    rows, files, log = run(qs, KEYS, more_env=root_env)
    if need(rows, ["read"], log, "service absent"):
        r = rows["read"]; f = r.get("find", {})
        ok(r.get("installed") is False and r.get("offered") is False, "service absent (a fresh image): the page knows (installed %s)" % r.get("installed"))
        ok(r.get("card") is False, "the Keyboard aids card is there in the code and hidden (%s)" % r.get("card"))
        ok(all(f.get(q) == [] for q in ROWS), "and search does not find it: none of %s leads to Accessibility (%s)" % (ROWS, {q: f.get(q) for q in ROWS if f.get(q) != []}))
        ok(all(f.get(q) for q in ("mono audio", "contrast", "screen reader")), "the rest of the page is still found (%s)" % {q: f.get(q) for q in ("mono audio", "contrast", "screen reader")})
    rows, files, log = run(qs, KEYS, prepare=half_installed, more_env=root_env)
    if need(rows, ["read"], log, "program without its unit"):
        ok(rows["read"].get("installed") is False and rows["read"].get("card") is False, "the program without its unit file is not an installed service: hidden (%s)" % rows["read"].get("installed"))
    rows, files, log = run(qs, KEYS, prepare=in_session, more_env=root_env)
    if need(rows, ["read"], log, "the filter running in the session"):
        ok(rows["read"].get("installed") is True and rows["read"].get("card") is True, "the filter running in this session (development) counts, as it does for the page's own readings (%s)" % rows["read"].get("installed"))
    src = (QS / "SetPageAccess.qml").read_text(encoding="utf-8")
    ok(all(('key: "%s"' % k) in src for k in ("sticky_keys", "slow_keys", "slow_keys_ms", "bounce_keys", "bounce_keys_ms")), "the five rows are still in the page for v1.1")

def main() -> int:
    qs = real("qs")
    if not qs:
        ok(False, "qs is not installed, so nothing could be run"); return 1
    ghostty(qs); btpair(qs); focus(qs); notify(qs); accesskeys(qs)
    return 1 if bad else 0

rc = main()
print("\ntest_t0049_d3_live: %s" % ("PASS" if rc == 0 else "FAIL (%d)" % bad))
sys.exit(rc)
