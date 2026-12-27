#!/usr/bin/env python3
"""T-0056: the lock screen's PIN and fingerprint, and that the password works whatever they do.

    python3 tests/test_unlock_fingerprint_pin.py            everything (about a minute)
    python3 tests/test_unlock_fingerprint_pin.py helper     one part: helper, files, stage, lock, settings
    ... lock --shots DIR                                    also save what the lock looks like

Nothing here can touch this machine's sign-in. The helper runs in its test mode as this user. The lock runs are REAL:
Lock.qml, LockQuick.qml, Quickshell's PAM code, Linux-PAM, pam_exec, etc/pam.d/nyxus-* and the helper, but inside bwrap,
where /etc/pam.d is a folder of this test, `pkexec` a stand-in that starts the helper in test mode, and `system-auth` a
script with a made-up password (so no pam_unix, no faillock). There is no D-Bus. The one thing replaced in Lock.qml is
the compositor's lock window (WlSessionLock), which needs a compositor: a stand-in with the same names draws it.
"""
import concurrent.futures as cf, getpass, hashlib, json, os, pathlib, re, shutil, stat, subprocess, sys, tempfile, time
import xml.etree.ElementTree as ET

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
HELPER = REPO / "libexec/nyxus-pin-helper"
STAGE = REPO / "scripts/stage-t0056-unlock.sh"
USER = getpass.getuser()
PIN, WRONG, PASSWORD = "739154", "739155", "correct horse"
HASH = "$y$j9T$abcdefgh$0123456789"
fails = []

def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond: fails.append(what)

def real(tool):
    """The real program: under run-tests.sh the first one on PATH may be a stand-in that prints TRIPWIRE."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin"]:
        p = os.path.join(d or ".", tool)
        if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
    return None

def shadow(root, field=HASH, changed="20000", longest="99999", expires=""):
    (root / "etc").mkdir(parents=True, exist_ok=True); (root / "var/lib").mkdir(parents=True, exist_ok=True)
    (root / "etc/shadow").write_text("root:!:1::::::\n%s:%s:%s:0:%s:7::%s:\n" % (USER, field, changed, longest, expires))

def helper(root, verb, data="", now=None, raw=None):
    env = {"NYXUS_HELPER_TEST_ROOT": str(root), "PATH": "/usr/bin"}
    if now is not None: env["NYXUS_HELPER_TEST_NOW"] = str(int(now))
    r = subprocess.run([sys.executable, "-I", str(HELPER)] + ([verb] if isinstance(verb, str) else verb),
                       input=raw if raw is not None else data.encode(), capture_output=True, env=env, timeout=30)
    return r.returncode, r.stdout.decode().strip(), r.stderr.decode().strip()

# ── the helper ───────────────────────────────────────────────────────────────────────────────────────────────────────
def t_helper():
    print("the root helper (test mode)")
    with tempfile.TemporaryDirectory(prefix="t56-h-") as t:
        R = pathlib.Path(t); shadow(R)
        status = lambda now=None: json.loads(helper(R, "status", now=now)[1])
        ok(status()["set"] is False and helper(R, "verify", PIN)[:2] == (3, "unavailable"), "no PIN set: status says so, and no digits are accepted")
        for bad, why in (("12345", "5 digits"), ("1" * 13, "13 digits"), ("", "nothing"), ("73915a", "a letter"), ("７３９１５４", "digits that are not ASCII"),
                         (" 739154", "a space"), ("-73915", "a sign"), ("000000", "one digit repeated"), ("123456", "a run up"), ("987654", "a run down"), ("890123", "a run over 9")):
            rc, _, err = helper(R, "set", bad)
            ok(rc == 2 and (bad == "" or bad not in err) and not (R / "var/lib/nyxus-pin").exists(), "set refuses %s, and writes nothing (rc %d)" % (why, rc))
        ok(helper(R, "set", PIN + "\n")[0] == 0 and status()["ready"] is True, "a good PIN is set")
        store = R / "var/lib/nyxus-pin"; f = store / ("%d.pin" % os.getuid()); doc = json.loads(f.read_text())
        ok(stat.S_IMODE(store.stat().st_mode) == 0o700 and stat.S_IMODE(f.stat().st_mode) == 0o600, "the folder is 0700 and the file 0600")
        ok(PIN not in f.read_text() and HASH not in f.read_text(), "neither the PIN nor the password hash is in the file")
        k = doc["kdf"]
        ok(k["name"] == "scrypt" and k["n"] >= 2 ** 17 and k["r"] == 8, "it is a scrypt hash with a cost of %d MB" % (128 * k["n"] * k["r"] // 2 ** 20))
        helper(R, "set", PIN); again = json.loads(f.read_text())
        ok(again["salt"] != doc["salt"] and again["hash"] != doc["hash"], "the same PIN again gives another salt and another hash")
        for end, name in (("\0", "a NUL (pam_exec)"), ("\n", "a newline"), ("", "nothing")):
            ok(helper(R, "verify", PIN + end)[:2] == (0, "accepted"), "the right PIN is accepted when it ends with " + name)
        ok(helper(R, "verify", raw=PASSWORD.encode() + b"\0")[1] == "unavailable" and status()["left"] == 5, "text that cannot be a PIN is not counted as a try")

        t0 = 1_800_000_000
        got = [helper(R, "verify", WRONG, now=t0)[:2] for _ in range(5)]
        ok(got == [(1, "refused 4"), (1, "refused 3"), (1, "refused 2"), (1, "refused 1"), (5, "paused 900")], "5 wrong PINs: 4, 3, 2, 1 left, then a 15 minute pause")
        ok(helper(R, "verify", PIN, now=t0 + 899)[:2] == (5, "paused 1"), "while paused the RIGHT PIN is refused too")
        ok(helper(R, "verify", PIN, now=t0 - 86400)[1] == "paused 900", "a clock set back does not end the pause")
        ok(status(t0 + 899)["ready"] is False and status(t0 + 900)["left"] == 1, "after the pause there is one try, not five")
        now, seen = t0 + 900, []
        for _ in range(6):
            w = helper(R, "verify", WRONG, now=now)[1].split(); seen.append(int(w[1])); now += int(w[1])
        ok(seen == [1800, 3600, 10800, 86400, 86400, 86400], "each further wrong try pauses longer, up to a day (%s)" % seen)
        helper(R, "remove"); ok(status(now)["set"] is False and helper(R, "verify", PIN, now=now)[1] == "unavailable", "removed: no PIN is accepted")
        helper(R, "set", PIN); ok(helper(R, "verify", PIN, now=now)[1] == "accepted" and status(now)["left"] == 5, "setting a new PIN (with the password) clears the count")

        # a check that is killed half-way must still have been counted
        env = {"NYXUS_HELPER_TEST_ROOT": t, "PATH": "/usr/bin"}
        p = subprocess.Popen([sys.executable, "-I", str(HELPER), "verify"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env)
        p.stdin.write(PIN.encode() + b"\n"); p.stdin.flush()
        tries = store / ("%d.tries" % os.getuid()); end = time.time() + 10
        while not tries.exists() and time.time() < end: time.sleep(0.002)
        p.kill(); out = p.communicate()[0]
        ok(out == b"" and status()["left"] == 4, "a check killed before its answer is still counted as a try")
        with cf.ThreadPoolExecutor(3) as ex: answers = sorted(r[1] for r in ex.map(lambda _: helper(R, "verify", WRONG), range(3)))
        ok(answers == ["refused 1", "refused 2", "refused 3"], "three checks at once count as three (%s)" % answers)

        helper(R, "set", PIN)
        for label, kw in (("passwd -l", dict(field="!" + HASH)), ("an account with no password", dict(field="")), ("an expired account", dict(expires="1")),
                          ("an expired password", dict(changed="100", longest="30")), ("a password that must be changed", dict(changed="0"))):
            shadow(R, **kw)
            ok(helper(R, "verify", PIN)[1] == "unavailable" and helper(R, "account")[0] == 3 and helper(R, "set", PIN)[0] == 3,
               "%s: the PIN does not work, a finger is refused, and no PIN can be set" % label)
        shadow(R, field=HASH + "x")
        ok(status()["why"] == "password" and helper(R, "verify", PIN)[1] == "unavailable" and helper(R, "account")[0] == 0, "a changed password turns the PIN off (a finger still works)")
        shadow(R); ok(helper(R, "verify", PIN)[1] == "accepted", "control: with the old shadow line back it works, so the refusals above were real")

        helper(R, "verify", WRONG); tries.write_text("{}")
        ok(helper(R, "verify", PIN)[1] == "unavailable", "a damaged count is a refusal, not a fresh start")
        helper(R, "set", PIN); weak = json.loads(f.read_text()); weak["kdf"]["n"] = 2; f.write_text(json.dumps(weak))
        ok(helper(R, "verify", PIN)[1] == "unavailable", "a file with a weaker cost is refused")
        helper(R, "set", PIN); f.chmod(0o644); ok(helper(R, "verify", PIN)[1] == "unavailable", "a file others can read is refused")
        f.unlink(); f.symlink_to("/etc/passwd"); ok(helper(R, "verify", PIN)[1] == "unavailable", "a link in its place is refused")
        f.unlink(); store.chmod(0o777); ok(helper(R, "verify", PIN)[1] == "unavailable" and helper(R, "set", PIN)[0] == 4, "a folder others can write is never used")
        for args in ([], ["status", USER], ["verify", "root"], ["nope"]): ok(helper(R, args)[0] == 2, "bad arguments are refused: %s" % args)
    r = subprocess.run([sys.executable, "-I", str(HELPER), "status"], capture_output=True, text=True, env={"PATH": "/usr/bin", "PKEXEC_UID": "0"})
    ok(r.returncode == 2 and "pkexec" in r.stderr, "started by hand, without root, it does nothing")
    src = HELPER.read_text()
    ok(src.startswith("#!/usr/bin/python3 -I\n") and 'is refused for real root' in src and "1000 <= uid < 60000" in src, "isolated Python; test mode is refused for real root; people's accounts only")

# ── the PAM files, the policy, the QML rules ─────────────────────────────────────────────────────────────────────────
def pam(name): return [l.split() for l in (REPO / "etc/pam.d" / name).read_text().splitlines() if l.strip() and not l.startswith("#")]

def t_files():
    print("the PAM files, the policy and the QML")
    for name in ("nyxus-pin", "nyxus-fingerprint"):
        rows = pam(name); text = str(rows)
        ok("pam_unix" not in text and "faillock" not in text and "include" not in text and "permit" not in text and "nullok" not in text,
           "%s: no password module, no lock-out counter, no include, no permit" % name)
        ok(all(r[1:] == ["required", "pam_deny.so"] for r in rows if r[0] != "auth"), "%s: it can authenticate and nothing else" % name)
    a = [r for r in pam("nyxus-pin") if r[0] == "auth"]
    ok(a[-1] == ["auth", "required", "pam_deny.so"] and a[0][1] == "sufficient" and a[0][-2:] == ["/usr/local/libexec/nyxus-pin-helper", "verify"] and len(a) == 2, "nyxus-pin: the helper's yes, or no")
    a = [r for r in pam("nyxus-fingerprint") if r[0] == "auth"]
    ok(a[0][1:3] == ["requisite", "pam_fprintd.so"] and a[1][1] == "required" and a[1][-1] == "account" and len(a) == 2, "nyxus-fingerprint: a good finger AND an account that may sign in")
    ok("fprintd" not in str(pam("hyprlock")) and ["auth", "include", "system-auth"] in pam("hyprlock"), "the fallback lock asks for the password only")
    ok(not (REPO / "etc/pam.d/greetd").exists() and not (REPO / "etc/pam.d/system-auth").exists(), "greetd and system-auth are not ours to ship")
    greeter = "\n".join(p.read_text() for p in (QS / "greeter").rglob("*.qml"))
    image = REPO / "iso-builder/profile/airootfs/etc/pam.d/greetd"
    ok("nyxus-pin" not in greeter and "fprint" not in greeter.lower() and (not image.exists() or "fprintd" not in re.sub(r"(?m)^#.*", "", image.read_text())), "the login screen is the password only, as before")

    root = ET.parse(REPO / "polkit/actions/com.nyxus.pin.policy").getroot(); seen = {}
    for act in root.findall("action"):
        ann = {x.get("key").rsplit(".", 1)[1]: x.text for x in act.findall("annotate")}; d = act.find("defaults")
        seen[ann.get("argv1")] = (ann.get("path"), d.findtext("allow_any"), d.findtext("allow_inactive"), d.findtext("allow_active"))
    ok(set(seen) == {"status", "verify", "account", "set", "remove"} and all(v[:3] == ("/usr/local/libexec/nyxus-pin-helper", "no", "no") for v in seen.values()), "one action per verb, this program only, only the person at the screen")
    ok(seen["set"][3] == "auth_self", "setting a PIN asks for the password every time (no _keep)")

    code = lambda f: re.sub(r"(?m)^\s*//.*$", "", (QS / f).read_text())
    lock, quick = code("Lock.qml"), code("LockQuick.qml")
    block = re.search(r"id: pam\n.*?onPamMessage", lock, re.S).group(0)
    ok('config: "system-auth"' in block, "the password conversation is on system-auth: no fingerprint line, no file of ours")
    ok("unlockProven" not in quick and "engaged" not in quick, "LockQuick cannot unlock: it only reports")
    ok(all("PamResult.Success" in l for l in quick.splitlines() if "quick.answered(" in l) and quick.count("quick.answered(") == 2, "and it reports only where PAM said Success")
    ok("LockQuick {" not in lock and 'Qt.resolvedUrl("LockQuick.qml")' in lock, "it is loaded by URL: a fault in it cannot stop Lock.qml from loading")
    lint = "/usr/lib/qt6/bin/qmllint"
    if os.access(lint, os.X_OK):
        for f in ("Lock.qml", "LockQuick.qml", "SetPageSecurity.qml"):
            r = subprocess.run([lint, str(QS / f)], capture_output=True, text=True); ok(r.returncode == 0, "qmllint %s: %d" % (f, r.returncode))
    r = subprocess.run([sys.executable, str(REPO / "scripts/check-personal.py")], capture_output=True, text=True, cwd=REPO)
    ok(r.returncode == 0, "check-personal: %s" % (r.stdout.strip().splitlines() or ["(nothing)"])[-1])

# ── the owner step ───────────────────────────────────────────────────────────────────────────────────────────────────
def tree(root): return {str(p.relative_to(root)): (hashlib.sha256(p.read_bytes()).hexdigest(), stat.S_IMODE(p.stat().st_mode)) for p in sorted(root.rglob("*")) if p.is_file() and "owner-steps" not in str(p)}

def t_stage():
    print("the owner step")
    text = STAGE.read_text()
    ok(subprocess.run(["bash", "-n", str(STAGE)]).returncode == 0, "bash can read it")
    for src, new in re.findall(r'^  "([^|"]+)\|[^|]+\|\d+\|([0-9a-f]{64})\|', text, re.M):
        ok(hashlib.sha256((REPO / src).read_bytes()).hexdigest() == new, "the pin of %s is the file in this tree" % src)
    old = re.search(r"etc/pam\.d/hyprlock\|/etc/pam\.d/hyprlock\|0644\|[0-9a-f]+\|([0-9a-f]{64})", text).group(1)
    def go(root, *a): return subprocess.run(["bash", str(STAGE), *a, "--root", str(root)], capture_output=True, text=True)
    with tempfile.TemporaryDirectory(prefix="t56-s-") as t:
        R = pathlib.Path(t) / "root"
        for d in ("usr/local/libexec", "usr/share/polkit-1/actions", "etc/pam.d"): (R / d).mkdir(parents=True)
        (R / "etc/pam.d/system-auth").write_text("auth required pam_deny.so\n")
        live = pathlib.Path("/etc/pam.d/hyprlock"); known = live.is_file() and hashlib.sha256(live.read_bytes()).hexdigest() == old
        (R / "etc/pam.d/hyprlock").write_bytes(live.read_bytes() if known else b"auth include system-auth\n")
        before = tree(R)
        r = go(R, "--dry-run"); ok(r.returncode == 0 and tree(R) == before and not (R / "var").exists(), "--dry-run is clean and writes nothing")
        r = go(R, "--apply"); after = tree(R)
        ok(r.returncode == 0 and all((R / p).is_file() for p in ("usr/local/libexec/nyxus-pin-helper", "etc/pam.d/nyxus-pin", "etc/pam.d/nyxus-fingerprint", "usr/share/polkit-1/actions/com.nyxus.pin.policy")), "--apply installs the four files (rc %d)" % r.returncode)
        ok(after["usr/local/libexec/nyxus-pin-helper"][1] == 0o755 and after["etc/pam.d/system-auth"] == before["etc/pam.d/system-auth"], "the helper can run, and system-auth is untouched")
        ok((after["etc/pam.d/hyprlock"] != before["etc/pam.d/hyprlock"]) == known, "hyprlock's file is replaced only when it is the known one (known here: %s)" % known)
        ok("nothing to do" in go(R, "--apply").stdout, "a second --apply has nothing to do")
        r = go(R, "--undo"); ok(r.returncode == 0 and tree(R) == before, "--undo gives back exactly what was there (rc %d)" % r.returncode)
        ok(go(R, "--apply").returncode == 0 and go(R, "--undo").returncode == 0 and tree(R) == before, "and once more, both ways")
        (R / "etc/pam.d/hyprlock").write_text("something else\n"); r = go(R, "--apply")
        ok(r.returncode == 0 and "left alone" in r.stdout and (R / "etc/pam.d/hyprlock").read_text() == "something else\n", "an unknown hyprlock file is left alone, and said"); go(R, "--undo")
        (R / "etc/pam.d/nyxus-pin").write_text("auth required pam_permit.so\n"); b = tree(R); r = go(R, "--apply")
        ok(r.returncode == 3 and tree(R) == b, "an unknown nyxus-pin already there: refused, nothing changed"); (R / "etc/pam.d/nyxus-pin").unlink()
        (R / "etc/pam.d/nyxus-pin").symlink_to("/etc/passwd"); ok(go(R, "--apply").returncode == 3, "a link in its place: refused"); (R / "etc/pam.d/nyxus-pin").unlink()
        b = tree(R); (R / "etc/pam.d").chmod(0o555); r = go(R, "--apply"); (R / "etc/pam.d").chmod(0o755)
        if os.geteuid(): ok(r.returncode == 4 and tree(R) == b, "a step that fails half-way puts everything back (rc %d)" % r.returncode)
    body = re.sub(r"(?m)^\s*#.*$", "", text)
    ok(not re.search(r"\b(sudo|pkexec|systemctl|passwd|chpasswd)\b", re.sub(r'say "[^"]*"', "", body)), "it runs no sudo, pkexec, systemctl or passwd itself")

# ── the real lock screen ─────────────────────────────────────────────────────────────────────────────────────────────
FAKE_LOCK = """import QtQuick
import Quickshell
Scope {
    id: root
    property bool locked: false
    readonly property bool secure: root.locked
    property Component surface: null
    readonly property Item view: ld.item
    signal lockStateChanged()
    onLockedChanged: root.lockStateChanged()
    FloatingWindow { visible: true; implicitWidth: 1920; implicitHeight: 1080
        Loader { id: ld; anchors.fill: parent; active: root.locked; sourceComponent: root.surface } }
}
"""
FAKE_SURFACE = "import QtQuick\nRectangle { }\n"
DRIVER = """import QtQuick
import Quickshell
import Quickshell.Io
ShellRoot {
    id: root
    Lock { id: lock }
    function find(it, test) {
        if (!it) return null;
        if (test(it)) return it;
        for (var i = 0; i < it.children.length; ++i) { var r = root.find(it.children[i], test); if (r) return r; }
        return null;
    }
    readonly property var field: { lock.locked; return root.find(lock.zzLock.view, i => i.echoMode !== undefined && i.passwordCharacter !== undefined); }
    readonly property var word: { lock.locked; return root.find(lock.zzLock.view, i => i.room !== undefined && typeof i.press === "function"); }
    function type(t) { root.field.text = t; }
    function enter() { root.field.accepted(); }
    function send(t) { root.type(t); root.enter(); }
    function hint() { var r = root.find(root.field, i => i !== root.field && i.text !== undefined && i.font !== undefined); return r ? r.text : ""; }
    function touch(name) { Quickshell.execDetached(["touch", "/w/flags/" + name]); }
    function lift(name) { Quickshell.execDetached(["rm", "-f", "/w/flags/" + name]); }
    function see() { return { locked: lock.locked, busy: lock.busy, pin: lock.pinMode, offered: lock.pinOffered, msg: lock.authMessage, err: lock.authError,
                              note: lock.quickNote, text: root.field ? root.field.text : null, usable: root.field ? root.field.enabled : null, quick: lock.quick !== null,
                              hint: root.field ? root.hint() : "", word: root.word ? root.word.visible : null }; }
    property var steps: [ %s ]
    property int at: 0
    property double since: 0
    property bool begun: false
    function shot(name, then) { lock.zzLock.view.grabToImage(r => { r.saveToFile("/w/shots/" + name + ".png"); then(); }); }
    Timer { interval: 40; repeat: true; running: true
        onTriggered: {
            if (root.at >= root.steps.length) { running = false; console.log("ZZ done"); Qt.quit(); return; }
            var s = root.steps[root.at];
            if (!root.begun) { root.begun = true; root.since = Date.now(); s[1](); return; }
            var t = Date.now() - root.since, yes = false;
            try { yes = s[2](); } catch (e) { console.log("ZZ error " + e); }
            if (!yes && t < (s[3] || 15000)) return;
            console.log("ZZ " + JSON.stringify({ step: s[0], ok: yes === true, ms: t, see: root.see() }));
            root.begun = false; root.at++;
            if (%s && lock.zzLock.view) { running = false; root.shot(s[0].replace(/[^a-z0-9]+/gi, "-"), () => { running = true; }); }
        }
    }
}
"""
LOCKIT = '["the screen locks", () => lock.engage(), () => lock.locked && root.field !== null && root.field.enabled]'
UNLOCK = '["the password unlocks", () => root.send(%s), () => !lock.locked]' % json.dumps(PASSWORD)
REFUSE = '["a wrong password is refused", () => root.send("wrong horse"), () => !lock.busy && lock.authError && lock.locked && root.field.text === "" && root.field.enabled]'
OFFERED = '["the PIN is offered", () => {}, () => lock.pinMode && root.hint() === "PIN" && root.word.visible]'
badpin = lambda left, name: '["%s", () => root.send("%s"), () => !lock.busy && lock.authError && lock.locked && lock.authMessage.indexOf("%s") >= 0]' % (name, WRONG, left)

SCENES = {
    "nothing installed": (dict(install=False), [LOCKIT, REFUSE, UNLOCK, '["and nothing else was offered", () => {}, () => !lock.pinOffered && lock.quickNote === ""]'], None),
    "LockQuick.qml missing": (dict(quick=None), [LOCKIT, REFUSE, UNLOCK, '["LockQuick is not there", () => {}, () => lock.quick === null]'], None),
    "LockQuick.qml broken": (dict(quick="import QtQuick\nItem { nonsense: 1 }\n"), [LOCKIT, REFUSE, UNLOCK, '["LockQuick is not there", () => {}, () => lock.quick === null]'], None),
    "a PIN": (dict(pin=True), [LOCKIT, OFFERED,
        '["too few digits are not sent", () => root.send("7391"), () => !lock.busy && !lock.authError && lock.authMessage.indexOf("6") >= 0 && root.field.text === "7391"]',
        '["a letter makes it the password field", () => root.type("7391a"), () => !lock.pinMode && lock.authMessage === ""]',
        '["without it, the PIN field again", () => root.type("7391"), () => lock.pinMode]',
        badpin("4 tries", "a wrong PIN is refused, with 4 tries left"), badpin("3 tries", "another, 3 left"),
        '["the PIN unlocks", () => root.send("%s"), () => !lock.locked]' % PIN,
        LOCKIT, OFFERED, '["the word button makes it the password field", () => root.word.press(), () => !lock.pinMode && root.hint() === "Password" && root.word.visible]',
        '["and back", () => root.word.press(), () => lock.pinMode]', UNLOCK], "pin-not-sent"),
    "a digits-only password": (dict(pin=True, password="48151623"), [LOCKIT, OFFERED, '["the word button", () => root.word.press(), () => !lock.pinMode]',
        '["the password of digits unlocks", () => root.send("48151623"), () => !lock.locked]'], None),
    "5 wrong PINs": (dict(pin=True), [LOCKIT, OFFERED, badpin("4 tries", "wrong 1"), badpin("3 tries", "wrong 2"), badpin("2 tries", "wrong 3"), badpin("1 try", "wrong 4"),
        badpin("15 minutes", "wrong 5 pauses the PIN"), '["the field is the password field", () => {}, () => !lock.pinOffered && root.hint() === "Password" && !root.word.visible && root.field.enabled]',
        REFUSE, UNLOCK, LOCKIT, '["locked again: still paused, and said", () => {}, () => !lock.pinOffered && lock.quickNote.indexOf("paused") >= 0]', UNLOCK], "pin-not-sent"),
    "the password changed since": (dict(pin=True, after=dict(field=HASH + "new")), [LOCKIT, '["the PIN is off, and why", () => {}, () => !lock.pinOffered && lock.quickNote.indexOf("changed") >= 0]', UNLOCK], None),
    "the PIN helper hangs at once": (dict(pin=True, flags=["hang-status"]), [LOCKIT, REFUSE, UNLOCK], None),
    "the PIN check hangs": (dict(pin=True, flags=["hang-verify"]), [LOCKIT, OFFERED, '["a PIN is sent", () => root.send("%s"), () => lock.busy]' % PIN,
        '["the word button gives it up at once", () => root.word.press(), () => !lock.busy && !lock.pinMode && root.field.enabled, 1000]', UNLOCK,
        LOCKIT, OFFERED, '["left alone, it ends by itself and the field is the password field", () => root.send("%s"), () => !lock.busy && lock.locked && lock.authError && !lock.pinOffered && root.field.enabled, 13000]' % PIN, UNLOCK], None),
    "the password check hangs": (dict(flags=["hang-password"]), [LOCKIT, '["a password is sent", () => root.send("%s"), () => lock.busy]' % PASSWORD,
        '["it ends by itself, and the field is back", () => {}, () => !lock.busy && lock.locked && lock.authError && root.field.enabled && root.field.text === ""]',
        '["the check answers again", () => root.lift("hang-password"), () => true]', UNLOCK], None),
    "a finger": (dict(finger=True), [LOCKIT, '["the reader is offered", () => {}, () => lock.quickNote.indexOf("finger") >= 0]', REFUSE,
        '["a good finger unlocks", () => root.touch("finger-good"), () => !lock.locked]'], None),
    "a finger while a password is checked": (dict(finger=True, flags=["hang-password"]), [LOCKIT, '["the reader is offered", () => {}, () => lock.quickNote !== ""]',
        '["a password is sent", () => root.send("x"), () => lock.busy]', '["a good finger unlocks", () => root.touch("finger-good"), () => !lock.locked && !lock.busy]'], None),
    "a finger on a locked account": (dict(finger=True, after=dict(field="!" + HASH)), [LOCKIT, '["the reader is offered", () => {}, () => lock.quickNote !== ""]',
        '["a good finger does NOT unlock", () => root.touch("finger-good"), () => lock.quickNote === ""]', '["still locked a second later", () => {}, () => false, 1000]'], "still-locked"),
    "fingers used up": (dict(finger=True, flags=["finger-max"]), [LOCKIT, '["the reader is off, and said", () => {}, () => lock.quickNote.indexOf("until the next lock") >= 0]', UNLOCK], None),
    "fprintd hangs": (dict(finger=True, pin=True, flags=["hang-list"]), [LOCKIT, OFFERED, REFUSE.replace("a wrong password", "a wrong password, typed in the PIN field,"), UNLOCK], None),
    "the reader hangs": (dict(finger=True), [LOCKIT, '["it listens", () => {}, () => lock.quickNote !== ""]', '["the password unlocks at once, reader or not", () => root.send("%s"), () => !lock.locked, 3000]' % PASSWORD], None),
    # T-0218: the wine line on the card is loaded by URL too. Broken or gone, a wrong password is refused and the right one unlocks.
    "the card's line will not load": (dict(frame="Item { this is not QML"), [LOCKIT, REFUSE, UNLOCK], None),
    "the card's line is missing": (dict(frame=""), [LOCKIT, REFUSE, UNLOCK], None),
    "a finger saved, no fingerprint PAM file": (dict(finger=True, drop="nyxus-fingerprint"), [LOCKIT, UNLOCK, '["it was never offered", () => {}, () => lock.quickNote === ""]'], None),
}

def scene(name, shots=None):
    opt, steps, extra = SCENES[name]
    W = pathlib.Path(tempfile.mkdtemp(prefix="t56-l-"))
    try:
        t = W / "tree"; shutil.copytree(QS, t, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", "tests"))
        src = (t / "Lock.qml").read_text()
        for a, b in (("    id: lock\n", "    id: lock\n    property alias zzLock: sessionLock\n"), ("    WlSessionLock {\n", "    ZzLock {\n"),
                     ("surface: WlSessionLockSurface {\n", "surface: ZzSurface {\n"), ("        interval: 40000\n", "        interval: 2500\n")):
            assert src.count(a) == 1, (a, src.count(a)); src = src.replace(a, b)
        (t / "Lock.qml").write_text(src); (t / "ZzLock.qml").write_text(FAKE_LOCK); (t / "ZzSurface.qml").write_text(FAKE_SURFACE)
        with open(t / "qmldir", "a") as f: f.write("\nZzLock 1.0 ZzLock.qml\nZzSurface 1.0 ZzSurface.qml\n")
        if "quick" in opt:
            (t / "LockQuick.qml").unlink()
            if opt["quick"]: (t / "LockQuick.qml").write_text(opt["quick"])
        if "frame" in opt:
            (t / "BoardFrame.qml").unlink()
            if opt["frame"]: (t / "BoardFrame.qml").write_text(opt["frame"])
        (t / "zz.qml").write_text(DRIVER % (",\n        ".join(steps), "true" if shots else "false"))
        for d in ("h/.config/nyxus", "r", "flags", "shots", "root", "libexec", "actions", "pam.d", "bin"): (W / d).mkdir(parents=True)
        (W / "r").chmod(0o700); (W / "h/.config/nyxus/settings.json").write_text('{"schema_version": 5}')
        for f in opt.get("flags", []): (W / "flags" / f).touch()
        shadow(W / "root")
        if opt.get("pin"): assert helper(W / "root", "set", PIN)[0] == 0
        if "after" in opt: shadow(W / "root", **opt["after"])
        def prog(path, text): path.write_text("#!/bin/bash\n" + text); path.chmod(0o755)
        prog(W / "bin/checkpw", 'IFS= read -r -d "" p; printf "%%s\\n" "$p" >> /w/passwords.log\nwhile [ -e /w/flags/hang-password ]; do sleep 0.1; done\n[ "$p" = %s ]\n' % json.dumps(opt.get("password", PASSWORD)))
        prog(W / "bin/pkexec", '[ "$1" = --disable-internal-agent ] && shift\n[ "$1" = /usr/local/libexec/nyxus-pin-helper ] || { echo "pkexec $*" >> /w/other.log; exit 127; }\n'
             '[ -e "/w/flags/hang-$2" ] && exec sleep 60\nexec /usr/bin/env -i PATH=/usr/bin NYXUS_HELPER_TEST_ROOT=/w/root "$@"\n')
        prog(W / "bin/fprintd-list", '[ -e /w/flags/hang-list ] && exec sleep 60\n' + ('echo "Fingerprints for user x on Reader (press):"; echo " - #0: right-index-finger"\n' if opt.get("finger") else 'echo "No devices available"; exit 1\n'))
        prog(W / "bin/finger", 'echo "Place your finger on the reader"\nwhile [ ! -e /w/flags/finger-good ]; do sleep 0.05; done\nrm -f /w/flags/finger-good\n')
        (W / "pam.d/system-auth").write_text("auth required pam_exec.so quiet expose_authtok /w/bin/checkpw\n")
        (W / "pam.d/other").write_text("auth required pam_deny.so\n")
        if opt.get("install", True):
            shutil.copy(HELPER, W / "libexec"); shutil.copy(REPO / "polkit/actions/com.nyxus.pin.policy", W / "actions")
            shutil.copy(REPO / "etc/pam.d/nyxus-pin", W / "pam.d")
            text = (REPO / "etc/pam.d/nyxus-fingerprint").read_text()
            line = "pam_fprintd.so max-tries=5 timeout=-1"; assert text.count(line) == 1
            # the reader is a script; "used up" is what the module returns after max-tries (PAM_MAXTRIES)
            text = text.replace(line, "pam_debug.so auth=maxtries" if "finger-max" in opt.get("flags", []) else "pam_exec.so quiet stdout /w/bin/finger")
            (W / "pam.d/nyxus-fingerprint").write_text(text)
        if "drop" in opt: (W / "pam.d" / opt["drop"]).unlink()
        # /w cannot be made on a read-only root: the whole of it is rebuilt from the top folders
        cmd = [real("bwrap")]
        for e in sorted(os.listdir("/")):
            if e in ("proc", "dev", "run", "tmp", "home", "root", "mnt", "media", "boot", "lost+found", "w"): continue
            p = "/" + e
            cmd += ["--symlink", os.readlink(p), p] if os.path.islink(p) else ["--ro-bind", p, p] if os.path.isdir(p) else []
        cmd += ["--dev", "/dev", "--proc", "/proc", "--tmpfs", "/run", "--tmpfs", "/tmp", "--bind", str(W), "/w", "--ro-bind", str(W / "pam.d"), "/etc/pam.d",
                "--tmpfs", "/usr/local", "--ro-bind", str(W / "libexec"), "/usr/local/libexec", "--ro-bind", str(W / "actions"), "/usr/share/polkit-1/actions",
                "--ro-bind", str(W / "bin/pkexec"), "/usr/bin/pkexec", "--unshare-net", "--unshare-pid", "--unshare-ipc", "--die-with-parent", "--new-session", "--clearenv"]
        for k, v in dict(PATH="/w/bin:/usr/bin", HOME="/w/h", USER=USER, XDG_RUNTIME_DIR="/w/r", LANG="C.UTF-8", QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                         NYXUS_LOOK_SOCK="/w/no-look.sock", NYXUS_LOOK_FILE="/w/no-look").items():
            if v: cmd += ["--setenv", k, v]
        try: log = subprocess.run(cmd + ["timeout", "-k", "3", "100", real("qs"), "-p", "/w/tree/zz.qml"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120).stdout
        except subprocess.TimeoutExpired as e: log = str(e.stdout)
        rows = [json.loads(l.split("ZZ ", 1)[1]) for l in log.splitlines() if "ZZ {" in l]
        read = lambda n: (W / n).read_text() if (W / n).exists() else ""
        if shots: shutil.copytree(W / "shots", pathlib.Path(shots) / re.sub(r"[^a-z0-9]+", "-", name.lower()), dirs_exist_ok=True)
        return name, rows, log, read("passwords.log"), read("other.log")
    finally: shutil.rmtree(W, ignore_errors=True)

def t_lock(shots=None):
    print("the real lock screen, in a box")
    if not real("bwrap") or not real("qs"): print("  SKIP bwrap or qs is not installed"); return
    names = [n for n in SCENES if not ONLY or ONLY in n]
    with cf.ThreadPoolExecutor(4) as ex:
        for name, rows, log, sent, other in ex.map(lambda n: scene(n, shots), names):
            print(" " + name)
            steps, extra = SCENES[name][1], SCENES[name][2]
            for r in rows:
                want = not (extra == "still-locked" and "a second later" in r["step"])
                if want: ok(r["ok"], "%s (%d ms)%s" % (r["step"], r["ms"], "" if r["ok"] else " " + json.dumps(r["see"])))
                else: ok(r["see"]["locked"], r["step"])
            ok(len(rows) == len(steps), "every step ran (%d of %d)" % (len(rows), len(steps)))
            if len(rows) != len(steps): print("\n".join(log.splitlines()[-25:]))
            if extra == "pin-not-sent": ok(PIN not in sent and WRONG not in sent and PASSWORD in sent, "no PIN was ever sent to the password check")
            own = "\n".join(l for l in log.splitlines() if "ZZ " not in l)      # not this test's own readings of the field
            ok(not any(x in own for x in (PIN, WRONG, PASSWORD)) and other == "", "nothing secret in the log, and pkexec was asked for the helper only%s"
               % "".join("\n       " + l[:200] for l in (own + "\n" + other).splitlines() if any(x in l for x in (PIN, WRONG, PASSWORD, "pkexec"))))

# ── Settings ─────────────────────────────────────────────────────────────────────────────────────────────────────────
ONLY = ""
SETTINGS = """import QtQuick
import Quickshell
ShellRoot { id: root
    FloatingWindow { visible: true; implicitWidth: 1100; implicitHeight: 900
        SetPageSecurity { id: page; anchors.fill: parent } }
    function rows(it, out) { if (!it) return out; if (it.isSetRow === true && it.visible) out.push(it);
        for (var i = 0; i < it.children.length; ++i) root.rows(it.children[i], out); return out; }
    function buttons(it, out) { if (it.visible === false) return out; if (it.confirmText !== undefined) out.push(it.text);
        for (var i = 0; i < it.children.length; ++i) root.buttons(it.children[i], out); return out; }
    function read(name) { var o = {}; root.rows(page, []).forEach(r => o[r.title] = { sub: r.sub, value: r.valueText, buttons: root.buttons(r, []) });
        console.log("ZZ " + JSON.stringify({ step: name, rows: o })); }
    function set(fp, fingers, ready, pin) { page.fpMsg = ""; page.fpState = fp; page.fingers = fingers; page.quickReady = ready; page.pin = pin; page.pinClose(); }
    property var plan: [
        () => root.read("probed"),
        () => page.quickReady = true, () => root.read("probed, all installed"),
        () => root.set("noreader", [], true, {}), () => root.read("no reader"),
        () => root.set("empty", [], true, { set: false, min: 6, max: 12, why: "none" }), () => root.read("reader, no finger"),
        () => root.set("enrolled", ["right-index-finger", "left-thumb"], true, { set: true, ready: true, min: 6, max: 12, why: "" }), () => root.read("two fingers and a PIN"),
        () => { page.pinEdit = true; page.pinNew = "739154"; page.pinAgain = "739155"; }, () => root.read("two different PINs"),
        () => page.pinAgain = "739154", () => root.read("the same PIN twice"),
        () => root.set("enrolled", ["right-index-finger"], false, {}), () => root.read("not installed"),
        () => console.log("ZZ " + JSON.stringify({ step: "rules", rows: ["12345", "123456", "654321", "890123", "111111", "73915a", "1234567890123", "739154"].map(p => page.pinProblem(p, p)) })),
        () => Qt.quit() ]
    property int at: 0
    Timer { interval: 250; repeat: true; running: true; onTriggered: if (Date.now() - root.t0 > 3000) root.plan[root.at++]() }
    property double t0: Date.now()
}
"""
# what fprintd-list answers (None: it is not there), and whether that proves a reader. The sentences are fprintd 1.94.5's
# own, but for the one this page does not know.
LISTS = {
    "no devices": ('echo "No devices available"; exit 1', False),
    "it is not installed": (None, False),
    "Impossible to get devices": ('echo "Impossible to get devices: GDBus.Error:org.freedesktop.DBus.Error.ServiceUnknown: The name is not activatable" >&2; exit 1', False),
    "Impossible to get devices, and exit 0": ('echo "Impossible to get devices: Timeout was reached"', False),
    "words this page does not know": ('echo "fprintd: something new happened"', False),
    "nothing at all": ("exit 0", False),
    "found 0 devices": ('echo "found 0 devices"', False),
    "a reader that then fails": ('echo "found 1 devices"; echo "Device at /net/reactivated/Fprint/Device/0"; echo "ListEnrolledFingers failed: gone"; exit 1', False),
    "a finger list, but exit 1": ('echo "Fingerprints for user x on Reader (press):"; echo " - #0: right-index-finger"; exit 1', False),
    "a reader, no finger": ('echo "found 1 devices"; echo "Device at /net/reactivated/Fprint/Device/0"; echo "Using device /net/reactivated/Fprint/Device/0"; echo "User x has no fingers enrolled for Reader."', True),
    "a reader and a finger": ('echo "found 1 devices"; echo "Device at /net/reactivated/Fprint/Device/0"; echo "Using device /net/reactivated/Fprint/Device/0"; echo "Fingerprints for user x on Reader (press):"; echo " - #0: right-index-finger"', True),
    "two readers": ('echo "found 2 devices"; echo "User x has no fingers enrolled for Reader A."; echo "User x has no fingers enrolled for Reader B."', True),
}

def security_page(lister, full=False):
    """The real page in a box where fprintd-list is `lister`: {reading: rows}, and the log."""
    W = pathlib.Path(tempfile.mkdtemp(prefix="t56-p-"))
    try:
        shutil.copytree(QS, W / "tree", ignore=shutil.ignore_patterns("__pycache__", "*.bak*", "tests"))
        cut = SETTINGS.index('        () => root.set("noreader"'); end = SETTINGS.index("        () => Qt.quit() ]")
        (W / "tree/zz.qml").write_text(SETTINGS if full else SETTINGS[:cut] + SETTINGS[end:])
        for d in ("h/.config/nyxus", "r", "bin", "pam.d"): (W / d).mkdir(parents=True)
        (W / "r").chmod(0o700); (W / "h/.config/nyxus/settings.json").write_text('{"schema_version": 5}')
        # not installed: what a shell answers for a command it cannot find
        (W / "bin/fprintd-list").write_text("#!/bin/sh\n" + (lister or 'echo "sh: fprintd-list: command not found" >&2; exit 127') + "\n"); (W / "bin/fprintd-list").chmod(0o755)
        for tool in ("pkexec", "hyprctl", "udevadm", "nyxus-shield", "nyxus-hemera", "nyxus-secure"): (W / "bin" / tool).write_text("#!/bin/sh\nexit 1\n"); (W / "bin" / tool).chmod(0o755)
        env = dict(PATH="%s:/usr/bin" % (W / "bin"), HOME=str(W / "h"), USER=USER, XDG_RUNTIME_DIR=str(W / "r"), LANG="C.UTF-8", QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   NYXUS_LOOK_SOCK=str(W / "no.sock"), NYXUS_LOOK_FILE=str(W / "no-look"), DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent", DBUS_SYSTEM_BUS_ADDRESS="unix:path=/nonexistent")
        log = subprocess.run([real("bwrap"), "--dev-bind", "/", "/", "--ro-bind", str(W / "pam.d"), "/etc/pam.d", "--ro-bind", str(W / "bin/pkexec"), "/usr/bin/pkexec", "--unshare-net", "--die-with-parent",
                              "timeout", "-k", "3", "50", real("qs"), "-p", str(W / "tree/zz.qml")], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env, timeout=70).stdout
    finally: shutil.rmtree(W, ignore_errors=True)
    got = {}
    for l in log.splitlines():
        if "ZZ {" in l: j = json.loads(l.split("ZZ ", 1)[1]); got[j["step"]] = j["rows"]
    return got, log

def t_settings():
    print("Settings, Security")
    if not real("bwrap") or not real("qs"): print("  SKIP bwrap or qs is not installed"); return
    with cf.ThreadPoolExecutor(3) as ex:
        for (name, (_, reader)), (got, log) in zip(LISTS.items(), ex.map(lambda v: security_page(v[0]), LISTS.values())):
            if "probed, all installed" not in got: ok(False, "%s: the page loaded and answered" % name); print("\n".join(log.splitlines()[-25:])); continue
            for step in ("probed", "probed, all installed"):
                g = got[step]; seen = json.dumps(g).lower()
                if reader: ok("Fingerprint" in g and (g["Fingerprint"]["buttons"] == ["Add fingerprint"]) == (step != "probed"), "%s (%s): the Fingerprint row is there" % (name, step))
                else: ok("PIN" in g and "Fingerprint" not in g and "fingerprint" not in seen, "%s (%s): no row says fingerprint, and nothing offers to add one" % (name, step))
            if name == "a reader and a finger": ok(got["probed"].get("Right index finger", {}).get("buttons") == ["Remove"], "   and the saved finger has its row")
    got, log = security_page(LISTS["no devices"][0], full=True)
    if "rules" not in got: ok(False, "the page loaded and answered"); print("\n".join(log.splitlines()[-25:])); return
    FP, P = "Fingerprint", "PIN"
    g = got["probed"]; ok(FP not in g and g[P]["value"] == "Not available" and g[P]["buttons"] == [], "nothing installed: no fingerprint row and no PIN button (%s)" % g[P]["sub"])
    g = got["no reader"]; ok(FP not in g and "fingerprint" not in json.dumps(g).lower() and g[P]["buttons"] == ["Set PIN"], "no reader: no fingerprint row, and the PIN can still be set")
    g = got["reader, no finger"]; ok(g[FP]["buttons"] == ["Add fingerprint"] and g[P]["buttons"] == ["Set PIN"], "a reader: Add fingerprint")
    g = got["two fingers and a PIN"]; ok(g["Right index finger"]["buttons"] == ["Remove"] and g["Left thumb"]["buttons"] == ["Remove"] and g[P]["buttons"] == ["Change PIN", "Remove PIN"], "each saved finger has its row and Remove; the PIN has Change and Remove")
    ok("New PIN" not in g and "New PIN" in got["two different PINs"], "the PIN fields are there only while it is being set")
    ok(got["two different PINs"]["Save PIN"]["buttons"] == [] and "do not match" in got["two different PINs"]["Confirm new PIN"]["sub"] and got["the same PIN twice"]["Save PIN"]["buttons"] == ["Save"], "Save is there only when both fields agree")
    g = got["not installed"]; ok(g[FP]["buttons"] == [] and "not installed" in g[FP]["sub"] and g[P]["buttons"] == [], "the root part is not installed yet: said, and nothing is offered that would not work")
    ok(all(got["rules"][:7]) and got["rules"][7] == "", "the page's PIN rules agree with the helper's (%s)" % got["rules"])

if __name__ == "__main__":
    args = sys.argv[1:]; shots = None
    if "--shots" in args: i = args.index("--shots"); shots = args[i + 1]; del args[i:i + 2]
    if "--only" in args: i = args.index("--only"); ONLY = args[i + 1]; del args[i:i + 2]
    parts = {"helper": t_helper, "files": t_files, "stage": t_stage, "lock": lambda: t_lock(shots), "settings": t_settings}
    for p in args or parts: parts[p]()
    print("\ntest_unlock_fingerprint_pin: %s" % ("PASS" if not fails else "FAIL (%d)" % len(fails)))
    for f in fails: print("  FAIL " + f)
    sys.exit(1 if fails else 0)
