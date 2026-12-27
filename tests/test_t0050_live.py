#!/usr/bin/env python3
"""T-0050 (audit batch 2): the fixes that only show on a RUNNING shell.

Each part builds the real QML headless (Qt's offscreen platform, or the headless compositor `cage` for a panel), on a
copy of quickshell/ with its own HOME and runtime folder, no session bus and no system bus, and reads the real
components afterwards. On ship f06c273a every part fails (kept as the control log of the ticket).

  F-D5-07  the bar's "Keep the songs I play" rows: the REAL TapeState on a home the recorder never wrote to, and on
           one it did, feeding the menu code taken from Bar.qml as it is
  F-D3-13  Settings > Security says about fingerprint only what this system's PAM files make true: the page's own
           probe run against five PAM layouts (in a box, so /etc/pam.d is the test's), and the three sentences read
           off the real page for each answer
  F-D3-14  Settings > Phone offers "Import after each backup" and its folder only when the helper found a photo
           organizer; search follows
  F-D3-15  Settings > Browser offers the "New tab page" choice only where the packed Nyxus page is installed
  F-D2-01  `qs ipc call osd say …` reaches the real OSD; `… show …` still does not (which is why `say` exists);
           `… -- show …` does

NOT covered here, and said so in the ticket: the right-click itself on a live bar, a phone on a cable (the toast
actions and the card's Import button are held by text in this file's last part), Chromium itself.

Run: PYTHONDONTWRITEBYTECODE=1 python3 -B tests/test_t0050_live.py     (exit 0 = PASS)
"""
import ast, json, os, pathlib, re, shutil, subprocess, sys, tempfile

repo = pathlib.Path(__file__).resolve().parent.parent
QS = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg)
    if not cond: bad += 1

HEAD = "import Quickshell\nimport Quickshell.Io\nimport QtQuick\nShellRoot {\n    id: root\n    function say(step, o) { o.step = step; console.log(\"T50 \" + JSON.stringify(o)); }\n"
# rows of a Settings page, by their title (a SetRow has `title`, `sub`, `available`)
ROWS = """
    function row(page, title) {
        var found = null;
        function walk(o, d) {
            if (!o || found || d > 70) return;
            if (o.title !== undefined && o.available !== undefined && String(o.title) === title) { found = o; return; }
            var kids = o.children || [];
            for (var i = 0; i < kids.length; i++) walk(kids[i], d + 1);
            if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1);
        }
        walk(page, 0); return found;
    }
    function shown(page, title) { var r = root.row(page, title); return r ? (r.available === true && r.visible === true) : null; }
"""
PLAN = """
    property int at: 0
    Timer { id: step; interval: root.plan[0][0]; running: true
        onTriggered: { var p = root.plan[root.at]; p[1](); root.at++; if (root.at < root.plan.length) { step.interval = root.plan[root.at][0]; step.start(); } } }
}
"""

# Under scripts/run-tests.sh the first `qs` (and `cage`, `bwrap`) on PATH may be a stand-in that only prints TRIPWIRE.
# These runs are sealed (own HOME and runtime folder, no bus), so they take the real programs by full path; PATH itself
# goes to the shell under test untouched, so every other stand-in (sudo, pkexec, systemctl, ...) is what it would reach.
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

def run(qs, body, settings=None, prepare=None, secs=60, cage=None, more_env=None):
    """One headless run. Returns ({step: reading}, log)."""
    work = pathlib.Path(tempfile.mkdtemp(prefix="t50-"))
    try:
        tree = work / "tree" / "quickshell"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        (tree / "zz_t0050.qml").write_text(HEAD + ROWS + body + PLAN, encoding="utf-8")
        home = work / "h"
        (home / ".config/nyxus").mkdir(parents=True); (work / "r").mkdir(mode=0o700)
        doc = {"schema_version": 5}; doc.update(settings or {})
        (home / ".config/nyxus/settings.json").write_text(json.dumps(doc))
        (work / "bin").mkdir()
        for tool in ("hyprctl", "udevadm", "nyxus-brightness"):   # silent stand-ins: a page's probe must not hear this machine
            (work / "bin" / tool).write_text("#!/bin/sh\nexit 0\n"); (work / "bin" / tool).chmod(0o755)
        if prepare: prepare(work, home)
        env = {"PATH": "%s%s%s" % (work / "bin", os.pathsep, os.environ.get("PATH", "/usr/bin")), "LANG": "C.UTF-8", "HOME": str(home),
               "XDG_RUNTIME_DIR": str(work / "r"), "QT_QPA_PLATFORM": "offscreen", "PYTHONDONTWRITEBYTECODE": "1",
               "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look"),   # PRP-0102
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus",
               "T50_QS": qs, "T50_ENTRY": str(tree / "zz_t0050.qml")}
        for k, v in (more_env or {}).items(): env[k] = v.replace("@WORK@", str(work))
        cmd = [qs, "-p", str(tree / "zz_t0050.qml")]
        if cage:
            env.update({"QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1", "WLR_BACKENDS": "headless",
                        "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman"})
            cmd = [cage, "--"] + cmd
        r = subprocess.run(["timeout", "-k", "5", str(secs)] + cmd, env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    rows = {}
    for m in re.finditer(r"T50 (\{.*\})", log):
        d = json.loads(m.group(1)); rows[d["step"]] = d
    return rows, log

def need(rows, steps, log, what):
    miss = [s for s in steps if s not in rows]
    ok(not miss, "%s: every reading came back%s" % (what, "" if not miss else " (missing %s)\n%s" % (miss, log[-1800:])))
    return not miss

# ── F-D5-07: the bar's tape rows ─────────────────────────────────────────────────────────────────────────────────────
def tape(qs):
    print("F-D5-07: the bar's tape rows follow the recorder's own report")
    bar = (QS / "Bar.qml").read_text(encoding="utf-8")
    m = re.search(r'\n(\s*const tape = [^\n]*\n.*?entries\.push\(\{ label: qsTr\("Sound settings…"\)[^\n]*\n)', bar, re.S)
    cond = re.search(r"\n\s*readonly property bool tapeReported: ([^\n]+)\n", bar)
    ok(m is not None and cond is not None, "the Now-playing menu's block and the bar's `tapeReported` property are where they were in Bar.qml")
    if not m or not cond: return
    # The two pieces of Bar.qml as they are: the property (bound when this root is built, as it is when the bar is) and
    # the menu block. The menu is asked ONCE, 1.8 s after the start, and nothing here names TapeState before that: it is
    # the first right-click after a start. TapeState is built on first use and reads tape.json in the background, so a
    # menu that asks it first finds no folder yet; that is why the condition is a property and not a line in the menu.
    body = ('    readonly property var bar: root\n'
            '    readonly property string shippedPath: "PATH=/x"\n'
            '    readonly property bool tapeReported: ' + cond.group(1) + '\n'
            '    function menu() { var entries = []; var title = "";\n' + m.group(1) +
            '        return entries.map(function (e) { return e.separator ? "-" : String(e.label); }); }\n'
            '    property var plan: [\n'
            '        [1800, function () { var first = root.menu(); root.say("read", { menu: first, dir: TapeState.keepsDir, armed: TapeState.armed }); }],\n'
            '        [200,  function () { Qt.quit(); }]\n    ]\n')
    rows, log = run(qs, body)
    if need(rows, ["read"], log, "a home the recorder never wrote to (a fresh image)"):
        r = rows["read"]
        ok(r["dir"] == "" and r["menu"] == ["Sound settings…"], "the real TapeState has no folder to name, and the menu is Sound settings… alone (%s, %s)" % (r["dir"], r["menu"]))
    def his(work, home):       # what the recorder writes when it is switched off: nyxus-tape's own disarm record
        (home / ".config/nyxus/tape.json").write_text(json.dumps({"v": 1, "armed": False, "pid": 0, "beat": 0, "taping": "", "kept": 12,
                                                                    "last": "A — B", "have": "", "source": "", "dir": str(home / "Music/NYXUS Keeps")}))
    rows, log = run(qs, body, prepare=his)
    if need(rows, ["read"], log, "a home with the recorder's state file (the owner's machine)"):
        r = rows["read"]
        ok(r["dir"].endswith("/Music/NYXUS Keeps") and r["menu"] == ["Keep the songs I play", "Not keeping anything", "-", "Open my kept songs…", "Sound settings…"],
           "the real TapeState names the folder, and the first right-click after a start already has the menu as it was (%s)" % r["menu"])

# ── F-D3-13: fingerprint ─────────────────────────────────────────────────────────────────────────────────────────────
def signin_script():
    """the shell script of SetPageSecurity.qml's signinProc, as the QML engine would hand it to sh"""
    t = (QS / "SetPageSecurity.qml").read_text(encoding="utf-8")
    m = re.search(r'id: signinProc\s+running: false\s+command: \["sh", "-c",\n(.*?)\n\s*\]\n\s*stdout:', t, re.S)
    if not m: return None
    parts = []
    for line in m.group(1).split("\n"):
        s = line.strip()
        if not s or s.startswith("//"): continue
        s = s.lstrip("+ ").strip()
        parts.append(ast.literal_eval(s))       # each piece is one single-quoted literal with \\n, \\\\ and \\" only
    return "".join(parts)

PAM = {   # five layouts of /etc/pam.d: (files, lock asks the fingerprint module, sign-in does)
    "the stock image (hyprlock includes login; greetd is password-only)":
        ({"hyprlock": "auth include login\n", "login": "auth requisite pam_nologin.so\nauth include system-local-login\n",
          "system-local-login": "auth include system-login\n", "system-login": "auth include system-auth\n",
          "system-auth": "auth required pam_unix.so\n", "greetd": "auth include system-login\nauth optional pam_gnome_keyring.so\n"}, "0", "0"),
    "the owner's machine (hyprlock asks the reader first; greetd is password-only)":
        ({"hyprlock": "auth      sufficient   pam_fprintd.so\nauth      include      system-auth\n", "system-auth": "auth required pam_unix.so\n",
          "greetd": "auth       include    system-login\n", "system-login": "auth include system-auth\n"}, "1", "0"),
    "the module two includes away, for both":
        ({"hyprlock": "auth include login\n", "login": "auth substack system-local-login\n",
          "system-local-login": "-auth [success=1 default=ignore] pam_fprintd.so max-tries=3\nauth include system-auth\n",
          "system-auth": "auth required pam_unix.so\n", "greetd": "@include login\n"}, "1", "1"),
    "the line is there but commented out, and only for `account`":
        ({"hyprlock": "# auth sufficient pam_fprintd.so\naccount required pam_fprintd.so\nauth include system-auth\n", "system-auth": "auth required pam_unix.so\n",
          "greetd": "#auth sufficient pam_fprintd.so\nauth include system-auth\n"}, "0", "0"),
    "two files that include each other (must end, and say no)":
        ({"hyprlock": "auth include a\n", "a": "auth include b\n", "b": "auth include a\nauth include hyprlock\n", "greetd": "auth include b\n"}, "0", "0"),
}
FPRINTD = {"enrolled": 'printf "Fingerprints for user %s on Reader (press):\\n - #0: right-index-finger\\n - #1: left-index-finger\\n" "$1"\n',
           "empty": 'printf "User %s has no fingers enrolled for Reader.\\n" "$1"\n', "noreader": 'echo "No devices available"; exit 1\n'}
NOTES = {("1", "1"): "2 enrolled — used at sign-in and lock, not from this page", ("1", "0"): "2 enrolled — unlocks the lock screen. Sign-in asks for your password.",
         ("0", "1"): "2 enrolled — used at sign-in. The lock screen asks for your password.", ("0", "0"): "2 enrolled, but the lock screen and sign-in ask for your password only"}

SECURITY = """
    SetPageSecurity { id: page }
    function read() {
        var st = page.setupSteps.filter(function (s) { return s.id === "lock"; })[0];
        return { lock: String(root.row(page, "Lock the screen").sub), face: String(root.row(page, "Face").sub), fp: String(root.row(page, "Fingerprint").sub),
                 setup: st ? String(st.lines[st.lines.length - 1]) : null };      // not `step`: say() stamps that key with the reading's name
    }
    function put(lock, signin, state) { page.fpLock = lock; page.fpSignin = signin; page.fpState = state; page.howdyState = "missing"; }
    property var plan: [
        [4000, function () { root.put(false, false, "enrolled"); }],
        [300,  function () { root.say("neither", root.read()); root.put(true, false, "enrolled"); }],
        [300,  function () { root.say("lockonly", root.read()); root.put(true, true, "enrolled"); }],
        [300,  function () { root.say("both", root.read()); root.put(true, true, "empty"); }],
        [300,  function () { root.say("wired_no_finger", root.read()); root.put(false, true, "enrolled"); }],
        [300,  function () { root.say("signinonly", root.read()); }],
        [200,  function () { Qt.quit(); }]
    ]
"""
def fingerprint(qs):
    print("F-D3-13: Security says about fingerprint what this system's PAM files make true")
    script = signin_script()
    ok(bool(script) and "pamfp hyprlock" in script and "pamfp greetd" in script, "the page's probe asks the two PAM services the lock and the sign-in screen use")
    bwrap = real("bwrap")
    if script and bwrap:
        for name, (files, lk, si) in PAM.items():
            with tempfile.TemporaryDirectory(prefix="t50-pam-") as t:
                os.mkdir(t + "/pam.d"); os.mkdir(t + "/bin")
                for f, text in files.items(): open(t + "/pam.d/" + f, "w").write(text)
                open(t + "/bin/fprintd-list", "w").write("#!/bin/sh\n" + FPRINTD["enrolled"]); os.chmod(t + "/bin/fprintd-list", 0o755)
                r = subprocess.run(["timeout", "20", bwrap, "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--ro-bind", t + "/pam.d", "/etc/pam.d",
                                    "--unshare-net", "--unshare-pid", "--unshare-uts", "--die-with-parent", "/bin/sh", "-c", script],
                                   capture_output=True, text=True, env={"PATH": t + "/bin:/usr/bin:/bin", "HOME": t})
                got = dict(l.split("\t", 1) for l in r.stdout.split("\n") if "\t" in l)
                ok(r.returncode == 0 and got.get("fp.lock") == lk and got.get("fp.signin") == si,
                   "%s: lock %s, sign-in %s (read lock %s, sign-in %s, rc %d)" % (name, lk, si, got.get("fp.lock"), got.get("fp.signin"), r.returncode))
                ok(got.get("fp") == "enrolled" and got.get("fp.note") == NOTES[(lk, si)], "   and with two fingers saved the row says: %s" % got.get("fp.note"))
        with tempfile.TemporaryDirectory(prefix="t50-pam-") as t:
            os.mkdir(t + "/pam.d"); os.mkdir(t + "/bin")
            open(t + "/bin/fprintd-list", "w").write("#!/bin/sh\n" + FPRINTD["empty"]); os.chmod(t + "/bin/fprintd-list", 0o755)
            r = subprocess.run(["timeout", "20", bwrap, "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--ro-bind", t + "/pam.d", "/etc/pam.d",
                                "--unshare-net", "--unshare-pid", "--unshare-uts", "--die-with-parent", "/bin/sh", "-c", script],
                               capture_output=True, text=True, env={"PATH": t + "/bin:/usr/bin:/bin", "HOME": t})
            got = dict(l.split("\t", 1) for l in r.stdout.split("\n") if "\t" in l)
            ok(got.get("fp") == "empty" and "fprintd-enroll" in got.get("fp.note", "") and "sign-in surface" not in got.get("fp.note", "") and got.get("fp.lock") == "0",
               "a reader with no finger saved, and no PAM files at all: the row names the way that works today (%s)" % got.get("fp.note"))
    elif script:
        print("  SKIP bwrap is not installed: the probe was not run against the five PAM layouts")
    rows, log = run(qs, SECURITY)
    steps = ["neither", "lockonly", "both", "wired_no_finger", "signinonly"]
    if need(rows, steps, log, "the Security page"):
        LOCK_FP = "Anyone at the keyboard needs your password · a fingerprint works on the lock screen"
        r = rows["neither"]
        ok(r["lock"] == "Anyone at the keyboard needs your password" and r["face"] == "Your password signs you in" and r["setup"] == "Your password unlocks it",
           "a saved finger that nothing asks for (a fresh image with a reader): no sentence promises it (%s | %s | %s)" % (r["lock"], r["face"], r["setup"]))
        r = rows["lockonly"]
        ok(r["lock"] == LOCK_FP and r["setup"] == "A saved fingerprint unlocks it, or your password" and r["face"] == "Your password signs you in",
           "the lock asks the reader, the sign-in screen does not (the owner's machine): the lock sentences say so, sign-in says password (%s)" % r["face"])
        r = rows["both"]
        ok(r["lock"] == LOCK_FP and r["face"] == "Your password, or a saved fingerprint, signs you in", "both ask the reader: both sentences say so")
        r = rows["wired_no_finger"]
        ok(r["lock"] == "Anyone at the keyboard needs your password" and r["face"] == "Your password signs you in" and r["setup"] == "Your password unlocks it",
           "wired, but no finger saved: still password only (%s)" % r["lock"])
        r = rows["signinonly"]
        ok(r["lock"] == "Anyone at the keyboard needs your password" and r["face"] == "Your password, or a saved fingerprint, signs you in", "sign-in only: the other way round")

# ── F-D3-14: phone import ────────────────────────────────────────────────────────────────────────────────────────────
PHONE = """
    // SetPagePhone is not a named type (quickshell/qmldir does not list it): Settings loads the page by file, and so does this.
    Loader { id: ld; source: Qt.resolvedUrl("SetPagePhone.qml") }
    readonly property var page: ld.item
    function hits(q) { return SettingsCatalog.search(q).filter(function (r) { return r.key === "phone"; })
                                             .map(function (r) { return r.hit ? String(r.hit.label) : "(the page)"; }); }
    property var plan: [
        [4000, function () { root.say("read", { hub: page.hub, loaded: PhoneHub.loaded, organizer: PhoneHub.status.organizer === undefined ? "unset" : PhoneHub.status.organizer,
                                                 can: PhoneHub.canImport, after: root.shown(page, "Import after each backup"), goes: root.shown(page, "Imports go to"),
                                                 toast: root.shown(page, "Show a toast"), never: root.shown(page, "Never delete from phones"),
                                                 find: { after: root.hits("import after each backup"), goes: root.hits("imports go to"), toast: root.hits("show a toast") } }); }],
        [200,  function () { Qt.quit(); }]
    ]
"""
def helper(organizer):
    def prepare(work, home):
        st = {"ok": True, "version": 1, "updated": "2026-12-19T07:00:00-05:00", "devices": [], "remembered": {}, "jobs": {}, "tools": {}}
        if organizer is not None: st["organizer"] = organizer
        (work / "run").mkdir(); (work / "run/status.json").write_text(json.dumps(st))
        p = work / "bin/t50-phone-usb"
        p.write_text("#!/bin/sh\ncase \"$1\" in status) cat '%s' ;; watch) exec sleep 120 ;; *) exit 0 ;; esac\n" % (work / "run/status.json")); p.chmod(0o755)
    return prepare
def phone(qs):
    print("F-D3-14: phone import is offered only where the helper found an organizer")
    env = {"NYXUS_PHONE_USB": "@WORK@/bin/t50-phone-usb", "NYXUS_PHONE_RUN": "@WORK@/run", "NYXUS_PHONE_STATE": "@WORK@/state"}
    rows, log = run(qs, PHONE, prepare=helper(False), more_env=env)
    if need(rows, ["read"], log, "no organizer (a fresh image)"):
        r = rows["read"]
        ok(r["hub"] is True and r["loaded"] is True and r["organizer"] is False and r["can"] is False, "the shell has the helper's answer: no organizer (%s)" % {k: r[k] for k in ("hub", "loaded", "organizer", "can")})
        ok(r["after"] is False and r["goes"] is False, "\"Import after each backup\" and \"Imports go to\" are not shown (%s, %s)" % (r["after"], r["goes"]))
        ok(r["toast"] is True and r["never"] is True, "the rows beside them are (%s, %s)" % (r["toast"], r["never"]))
        # search gives one row per page, the nearest: with the two rows hidden it offers the page's next-nearest row, never them
        ok("Import after each backup" not in r["find"]["after"] and "Imports go to" not in r["find"]["goes"] and r["find"]["toast"] == ["Show a toast"],
           "search does not lead to the two hidden rows, and still finds the others (%s)" % r["find"])
    rows, log = run(qs, PHONE, prepare=helper(True), more_env=env)
    if need(rows, ["read"], log, "an organizer is installed (the owner's machine)"):
        r = rows["read"]
        ok(r["can"] is True and r["after"] is True and r["goes"] is True, "both rows are shown, as before (%s, %s)" % (r["after"], r["goes"]))
        ok(r["find"]["after"] == ["Import after each backup"] and r["find"]["goes"] == ["Imports go to"], "and search finds them (%s)" % r["find"])
    rows, log = run(qs, PHONE, prepare=helper(None), more_env=env)
    if need(rows, ["read"], log, "a helper from before this change (no `organizer` in its answer)"):
        r = rows["read"]
        ok(r["organizer"] == "unset" and r["can"] is True and r["after"] is True, "the offer stays, as it was: nothing is hidden on a guess (%s, %s)" % (r["can"], r["after"]))
    hub = (QS / "PhoneHub.qml").read_text(encoding="utf-8"); hero = (QS / "PhoneHero.qml").read_text(encoding="utf-8")
    offers = [l.strip() for l in hub.split("\n") if 'qsTr("Import photos")' in l]
    ok(len(offers) == 2 and all("hub.canImport" in l.split("acts.push")[0] for l in offers), "by text only (no phone on a cable here): both toasts add \"Import photos\" under the same condition")
    ok(re.search(r'visible: hero\.trusted && !hero\.android && PhoneHub\.canImport[^\n]*\n\s*enabled: !PhoneHub\.busy\(\)\n\s*text: qsTr\("Import photos & messages"\)', hero) is not None,
       "by text only: so does the phone card's Import button")
    ok("if (hub.importAfter && hub.canImport) importLater.go(u);" in hub, "by text only: and the automatic import after a backup")

# ── F-D3-15: the new tab row ─────────────────────────────────────────────────────────────────────────────────────────
BROWSER = """
    SetPageBrowser { id: page }
    function rd() { return { newtab: root.shown(page, "New tab page"), opens: root.shown(page, "When it opens"), theme: root.shown(page, "Nyxus theme") }; }
    property var plan: [
        [3500, function () { page.st = { ok: true, theme: "", newtab: "" }; }],
        [300,  function () { root.say("absent", root.rd()); page.st = { ok: true, theme: "", newtab: "/usr/share/nyxus/chromium-newtab" }; }],
        [300,  function () { root.say("present", root.rd()); page.st = { ok: true, theme: "/usr/share/nyxus/chromium-theme", newtab: "" }; }],
        [300,  function () { root.say("themeonly", root.rd()); }],
        [200,  function () { Qt.quit(); }]
    ]
"""
def browser(qs):
    print("F-D3-15: the New tab page choice is offered only where the Nyxus page is installed")
    rows, log = run(qs, BROWSER)
    if need(rows, ["absent", "present", "themeonly"], log, "the Browser page"):
        r = rows["absent"]
        ok(r["newtab"] is False and r["opens"] is True, "the helper found no packed page (a fresh image): the row that promised the Nyxus page is not shown; the row above it is (%s)" % r)
        r = rows["present"]
        ok(r["newtab"] is True and r["theme"] is False, "the page is installed: the row is back, on its own fact and not the theme's (%s)" % r)
        r = rows["themeonly"]
        ok(r["newtab"] is False and r["theme"] is True, "the theme without the page: only the theme row (%s)" % r)
    io = (QS / "browser-io.py").read_text(encoding="utf-8")
    ok(re.search(r'"theme": theme_dir\(\), "newtab": newtab_dir\(\)', io) is not None, "the helper's status carries `newtab` beside `theme` (browser-io.py)")

# ── F-D2-01: the OSD's door ──────────────────────────────────────────────────────────────────────────────────────────
OSD = """
    Osd { id: osd }
    property string out: ""
    property string err: ""
    property int code: -1
    Process { id: call
        stdout: StdioCollector { onStreamFinished: root.out = String(this.text) }
        stderr: StdioCollector { onStreamFinished: root.err = String(this.text) }
        onExited: (c, s) => root.code = c }
    function ipc(words, tag) { root.out = ""; root.err = ""; root.code = -1; osd.msgText = ""; osd.msgGlyph = "";
        call.command = [Quickshell.env("T50_QS"), "ipc", "--pid", String(Quickshell.processId), "call", "osd"].concat(words, ["bell", "hello " + tag]); call.running = true; }
    function got() { return { text: osd.msgText, glyph: osd.msgGlyph, out: root.out.slice(0, 400), err: root.err.slice(0, 400), code: root.code }; }
    property var plan: [
        [2500, function () { root.ipc(["say"], "say"); }],
        [1500, function () { root.say("say", root.got()); root.ipc(["show"], "show"); }],
        [1500, function () { root.say("show", root.got()); root.ipc(["--", "show"], "dashes"); }],
        [1500, function () { root.say("dashes", root.got()); }],
        [200,  function () { Qt.quit(); }]
    ]
"""
def osd(qs):
    print("F-D2-01: the OSD can be reached from the command line")
    cage = real("cage")
    if not cage:
        print("  SKIP cage is not installed: the OSD is a panel and cannot be built without a compositor"); return
    rows, log = run(qs, OSD, cage=cage, secs=40)
    if need(rows, ["say", "show", "dashes"], log, "the real OSD in a headless compositor"):
        r = rows["say"]
        ok(r["text"] == "hello say" and r["glyph"] == "bell" and r["code"] == 0, "`qs ipc call osd say bell \"hello say\"` puts the message on the OSD (%s)" % r)
        r = rows["show"]
        ok(r["text"] == "" and r["code"] != 0 and "not expected" in r["err"],
           "`qs ipc call osd show bell …` still calls nothing: the command line takes `show` for itself and refuses the arguments, which is why `say` exists (rc %s, %r)" % (r["code"], r["err"][:70]))
        r = rows["dashes"]
        ok(r["text"] == "hello dashes" and r["glyph"] == "bell", "`qs ipc call osd -- show bell …` does arrive, as Osd.qml says (%s)" % {k: r[k] for k in ("text", "glyph", "code")})

def main() -> int:
    qs = real("qs")
    if not qs:
        ok(False, "qs is not installed, so nothing could be run"); return 1
    tape(qs); fingerprint(qs); phone(qs); browser(qs); osd(qs)
    return 1 if bad else 0

rc = main()
print("\ntest_t0050_live: %s" % ("PASS" if rc == 0 else "FAIL (%d)" % bad))
sys.exit(rc)
