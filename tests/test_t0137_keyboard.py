#!/usr/bin/env python3
"""T-0137 (INSTAL-05, W4-03): the installer's keyboard layout is the one every password is typed with.

Runs the real nyxus-install-keymap against scratch systems and the real layout block of nyxus-greeter with a scratch
file. The ways through the installer, and `follow`, are walked in test_t0137_installer_walk.py. Nothing here reads or
changes this computer's own keyboard, session or /etc.
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

import yaml

REPO = pathlib.Path(__file__).resolve().parent.parent
ROOTFS = REPO / "iso-builder/profile/airootfs"
TOOL = ROOTFS / "usr/local/bin/nyxus-install-keymap"
CAL = ROOTFS / "etc/calamares"
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"))
    bad += 0 if cond else 1


def text(p):
    return p.read_text(encoding="utf-8") if p.is_file() else ""


def record(layout, variant="", options=""):
    """What `follow` writes down on the password pages."""
    return f"XKB_DEFAULT_LAYOUT={layout}\nXKB_DEFAULT_VARIANT={variant}\nXKB_DEFAULT_OPTIONS={options}\n"


# ── the installer asks in the right order and hands the choice on ───────────────
conf = yaml.safe_load(text(CAL / "settings.conf"))
show = conf["sequence"][0]["show"]
ok([p for p in show if p in ("partition", "keyboard", "users") or p.startswith("notesqml@")]
   == ["notesqml@diskkeys", "partition", "keyboard", "notesqml@passwordkeys", "users"],
   "each password is asked for right after the page that says which keyboard types it", show)
kb = yaml.safe_load(text(CAL / "modules/keyboard.conf"))
ok(kb.get("useLocale1") is True, "the keyboard page tells systemd-localed, which writes the file the live desktop follows", kb)
seed = text(ROOTFS / "etc/X11/xorg.conf.d/00-keyboard.conf")
ok('Option "XkbLayout" "us"' in seed, "the live stick starts on us, so the keyboard page does too")
steps = [s["command"] for s in yaml.safe_load(text(CAL / "modules/shellprocess.conf"))["script"]]
jobs = next(p["exec"] for p in conf["sequence"] if "exec" in p)
job = yaml.safe_load(text(CAL / "modules/shellprocess_keyboard.conf"))
line = " ".join(c if isinstance(c, str) else c["command"] for c in job["script"])
ok(job["dontChroot"] is True and "nyxus-install-keymap install $USER $ROOT" in line and not any("install-keymap install" in s for s in steps),
   "the install writes the layout from outside the new system, where the record of what was typed is", line)
ok(jobs.index("users") < jobs.index("shellprocess@keyboard") < jobs.index("shellprocess"),
   "after the account is made, and before the live stick's own files are taken out", jobs)
ok({"module": "shellprocess", "id": "keyboard", "config": "shellprocess_keyboard.conf"} in conf["instances"], "the installer knows that job")
build = text(REPO / "iso-builder/build-iso.sh")
guard = re.search(r"(?s)# ── the keyboard that passwords are typed with \(T-0137\).*?\n\n(?=# ── ORPHANED)", build)
ok(guard is not None and "calamares/modules/notesqml" in build, "the bake looks for all of it")
if guard:
    with tempfile.TemporaryDirectory(prefix="t0137-bake-", dir=os.environ.get("TMPDIR")) as d:
        def bake(change=None):
            r = pathlib.Path(d) / "r"
            shutil.rmtree(r, ignore_errors=True)
            for part in ("etc/calamares", "etc/initcpio", "etc/systemd/system/multi-user.target.wants"):
                shutil.copytree(ROOTFS / part, r / part, symlinks=True)
            (r / "usr/local/bin").mkdir(parents=True)
            shutil.copy(TOOL, r / "usr/local/bin")
            if change:
                change(r)
            p = subprocess.run(["bash", "-c", 'set -euo pipefail\ndie() { echo "DIE: $*"; exit 9; }\n' + guard.group(0) + "\n:"], env={"PATH": "/usr/bin:/bin", "ROOT": str(r)}, capture_output=True, text=True)
            return p.returncode, p.stdout + p.stderr
        ok(bake()[0] == 0, "the profile passes", bake())
        for f in ("etc/calamares/nyxus/PasswordKeys.qml", "etc/calamares/nyxus/InstallKeys.qml", "etc/initcpio/install/nyxus-us-passphrase", "etc/calamares/modules/shellprocess_keyboard.conf", "etc/calamares/modules/notesqml_diskkeys.conf"):
            got = bake(lambda r: (r / f).unlink())
            ok(got[0] == 9 and f in got[1], f"without {f.rsplit('/', 1)[1]} it stops", got)
        def no_page(r):
            c = r / "etc/calamares/settings.conf"
            c.write_text(re.sub(r"(?m)^ *- *notesqml@passwordkeys\n", "", c.read_text()))
        ok(bake(no_page)[0] == 9, "without the page before the password it stops", bake(no_page))
made = re.search(r"(?s)# ══ THE INSTALLER'S KEYBOARD PAGES.*?(?=# ══ )", build)
if made:
    with tempfile.TemporaryDirectory(prefix="t0137-qml-", dir=os.environ.get("TMPDIR")) as d:
        run = lambda: subprocess.run(["bash", "-c", 'die() { echo "DIE: $*"; exit 9; }\n' + made.group(0) + "\n:"], env={"PATH": "/usr/bin:/bin", "_AIROOTFS": d}, capture_output=True).returncode
        first = run()
        os.makedirs(d + "/usr/lib/calamares/modules/notesqml")
        ok(first == 9 and run() == 0 and made.start() > build.index('_AIROOTFS="${WORKDIR}/work/x86_64/airootfs"'), "a calamares that cannot show the two pages stops it")
else:
    ok(False, "a calamares that cannot show the two pages stops it")
unit = text(ROOTFS / "etc/systemd/system/nyxus-live-keymap.service")
ok("ConditionDirectoryNotEmpty=/run/archiso" in unit and "User=nyx" in unit and "nyxus-install-keymap follow" in unit,
   "the live stick follows the installer's pages, as the live user")
ok("RuntimeDirectory=nyxus-install-keymap" in unit and "RuntimeDirectoryPreserve=yes" in unit, "what was typed is still known after the helper was started again")
want = ROOTFS / "etc/systemd/system/multi-user.target.wants/nyxus-live-keymap.service"
ok(want.is_symlink() and want.resolve() == (ROOTFS / "etc/systemd/system/nyxus-live-keymap.service").resolve(), "and it is switched on")
gone = [s for s in steps if s.startswith("rm -f") and "/etc/systemd/system/nyxus-live-keymap.service" in s and "wants/nyxus-live-keymap" in s]
ok(bool(gone) and any(s.startswith("test ! -e") and "nyxus-live-keymap.service" in s for s in steps),
   "the installed system does not keep it, and the install checks that")

if not TOOL.is_file():
    ok(False, "nyxus-install-keymap is in the image")
    sys.exit(1)
ok(os.access(TOOL, os.X_OK), "nyxus-install-keymap can be started")
TMP = pathlib.Path(tempfile.mkdtemp(prefix="t0137-kb-", dir=os.environ.get("TMPDIR")))
SHARD = text(REPO / "hypr/conf.d/nyxus-machine.conf")


def system(name, typed, settings=None, console="us"):
    """A freshly unpacked system with one account, `anna`, and the live stick's record of what was typed."""
    r = TMP / name
    (r / "etc").mkdir(parents=True)
    (r / "etc/passwd").write_text(f"root:x:0:0::/root:/bin/bash\nanna:x:{os.getuid()}:{os.getgid()}::/home/anna:/bin/bash\n")
    (r / "etc/vconsole.conf").write_text(f"KEYMAP={console}\n")
    (TMP / (name + ".live") / "run/nyxus-install-keymap").mkdir(parents=True)
    if typed is not None:
        (TMP / (name + ".live") / "run/nyxus-install-keymap/typed").write_text(typed)
    for home in ("etc/skel", "home/anna"):
        c = r / home / ".config"
        (c / "nyxus").mkdir(parents=True)
        (c / "hypr/conf.d").mkdir(parents=True)
        (c / "hypr/conf.d/nyxus-machine.conf").write_text(SHARD)
        if name == "french":            # a desktop of its own (Nyxus 1.0); every other one has the system's (T-0159)
            (c / "quickshell").mkdir()
            shutil.copy(REPO / "quickshell/SettingsSchema.js", c / "quickshell")
        if settings is not None:
            (c / "nyxus/settings.json").write_text(settings)
    if name != "french":
        (r / "usr/share/nyxus/quickshell").mkdir(parents=True)
        shutil.copy(REPO / "quickshell/SettingsSchema.js", r / "usr/share/nyxus/quickshell")
    return r


def install(root, user="anna"):
    return subprocess.run(["python3", "-I", str(TOOL), "install", user, str(root)], capture_output=True, text=True,
                          env={"PATH": "/usr/bin:/bin", "NYXUS_KEYMAP_ROOT": str(root) + ".live"})


def login(root):
    return dict(re.findall(r"(?m)^(XKB_DEFAULT_\w+)=(.*)$", text(root / "etc/nyxus/login-keyboard.conf")))


def desktop(root, home="home/anna"):
    c = root / home / ".config"
    s = json.loads(text(c / "nyxus/settings.json") or "{}")
    h = text(c / "hypr/conf.d/nyxus-machine.conf")
    block = h.split("# installer keyboard", 1)[1] if "# installer keyboard" in h else ""
    return s, dict(re.findall(r"(?m)^\s+(kb_\w+) = (.*)$", block)), h


schema = int(re.search(r'"current"\s*:\s*(\d+)', text(REPO / "quickshell/SettingsSchema.js")).group(1))
CASES = [("german", ("de", "nodeadkeys", "")), ("french", ("fr", "", "")),
         ("russian", ("us,ru", ",phonetic", "grp:alt_shift_toggle")), ("greek", ("us,gr", "", "grp:alt_shift_toggle"))]
for name, (lay, var, opts) in CASES:
    r = system(name, record(lay, var, opts))
    p = install(r)
    ok(p.returncode == 0, f"{name}: the install step works", p.stderr)
    ok(login(r) == {"XKB_DEFAULT_LAYOUT": lay, "XKB_DEFAULT_VARIANT": var, "XKB_DEFAULT_OPTIONS": opts},
       f"{name}: the login screen gets {lay} / {var or '-'}", login(r))
    for home in ("home/anna", "etc/skel"):
        s, h, whole = desktop(r, home)
        ok((s.get("kb_layout"), s.get("kb_variant"), s.get("schema_version")) == (lay, var, schema),
           f"{name}: the shell's setting in {home}", s)
        ok(h == {k: v for k, v in (("kb_layout", lay), ("kb_variant", var), ("kb_options", opts)) if v},
           f"{name}: Hyprland's own configuration in {home}, for the fallback lock", h)
        ok(whole.startswith(SHARD.rstrip("\n")), f"{name}: what the file held before is still there")
    ok((r / "home/anna/.config/nyxus/settings.json").stat().st_mode & 0o777 == 0o600, f"{name}: settings.json is the person's alone")
    before = {f: f.read_bytes() for f in r.rglob("*") if f.is_file()}
    ok(install(r).returncode == 0 and before == {f: f.read_bytes() for f in r.rglob("*") if f.is_file()}, f"{name}: a second run changes nothing")

r = system("us", record("us"), console="de")
ok(install(r).returncode == 0 and login(r)["XKB_DEFAULT_LAYOUT"] == "us" and desktop(r)[0] == {}, "us: nothing but the login screen's file")
ok(text(r / "etc/vconsole.conf") == "KEYMAP=us\n", "and the text login, when Calamares wrote the picked one there", text(r / "etc/vconsole.conf"))
for name, rec in (("unknown", record("zz")), ("no-variant", record("de", "nosuchvariant")), ("hostile", record("de;rm")), ("empty", ""), ("no-record", None)):
    r = system(name, rec)
    ok(install(r).returncode == 0 and login(r)["XKB_DEFAULT_LAYOUT"] == "us" and desktop(r)[0] == {},
       f"{name}: without a record that can be true, us everywhere, as the live desktop typed it", login(r))
r = system("kept", record("de"), '{"accent": "rose", "schema_version": 3}')
install(r)
ok(desktop(r)[0] == {"accent": "rose", "schema_version": 3, "kb_layout": "de", "kb_variant": ""}, "other settings stay as they are", desktop(r)[0])
r = system("broken", record("de"), "{not json")
p = install(r)
ok(p.returncode == 1 and login(r)["XKB_DEFAULT_LAYOUT"] == "de" and text(r / "home/anna/.config/nyxus/settings.json") == "{not json",
   "a settings file it cannot read is left alone, and the login screen still has the layout of the password", p.stderr)
ok(install(r, "a;b").returncode == 2, "an account name that is not one is refused")
ok(subprocess.run(["python3", "-I", str(TOOL), "install", "anna", "/"], capture_output=True).returncode == 2, "it never writes into the system it runs on")

# ── every layout the installer offers: a-z can be typed at the login screen (VER-0322 S5) ───────
RULES = text(pathlib.Path("/usr/share/X11/xkb/rules/base.lst"))
part = lambda name: [ln.split(None, 1) for ln in RULES.split("! " + name + "\n", 1)[1].split("\n\n")[0].splitlines() if ln.strip()]
every = [(n, "") for n, _ in part("layout")] + [(d.split(":")[0], v) for v, d in part("variant")]
ASK = f"""
import importlib.machinery as a, importlib.util as b, json, sys
sys.dont_write_bytecode = True
l = a.SourceFileLoader("k", {str(TOOL)!r}); m = b.module_from_spec(b.spec_from_loader("k", l)); l.exec_module(m)
print(json.dumps([m.usable(*x) for x in json.load(sys.stdin)]))
"""
cut = [every[i::8] for i in range(8)]
with ThreadPoolExecutor(8) as pool:
    done = list(pool.map(lambda c: json.loads(subprocess.run(["python3", "-B", "-c", ASK], input=json.dumps(c), capture_output=True, text=True).stdout), cut))
gets = {tuple(k): tuple(v) for c, d in zip(cut, done) for k, v in zip(c, d)}
ok(len(gets) > 500, f"{len(gets)} layouts and variants looked at")


def a_to_z(layout, variant):
    """The letters without AltGr, from the compiled keymap: asked here in another way than the tool asks."""
    out = subprocess.run(["xkbcli", "how-to-type", "--layout", layout, "--variant", variant, "a"], capture_output=True, text=True)
    return out.returncode == 0 and re.search(r"(?m)^\s*\d+\s+\S+", out.stdout) is not None


alone = {k for k, v in gets.items() if v[0] == k[0] and k != ("us", "")}
beside = {k for k, v in gets.items() if v[0] == "us," + k[0]}
refused = {k for k, v in gets.items() if v == ("us", "", "")} - {("us", "")}
ok(all(gets[k][2] == "grp:alt_shift_toggle" and gets[k][1] == ("," + k[1] if k[1] else "") for k in beside), "each one with us beside it can be switched to")
ok({("ru", ""), ("gr", ""), ("ua", ""), ("il", ""), ("np", ""), ("ara", ""), ("th", ""), ("ge", ""), ("am", ""), ("in", "")} <= beside,
   "the scripts without a-z have us beside them", {k for k in [("np", ""), ("ge", ""), ("am", "")] if k not in beside})
ok({("de", ""), ("de", "neo"), ("fr", ""), ("tr", ""), ("es", ""), ("us", "dvorak"), ("jp", ""), ("pl", "")} <= alone, "the ones with a-z stand alone")
with ThreadPoolExecutor(8) as pool:
    cannot = [k for k, good in zip(sorted(alone), pool.map(lambda k: a_to_z(*k), sorted(alone))) if not good]
ok(not cannot, f"all {len(alone)} that stand alone type an a", cannot)
print(f"       {len(alone)} alone, {len(beside)} with us beside them, {len(refused)} refused: {sorted(refused)[:12]}")

# ── Settings changes the layout later: the start-up copy follows (`desktop`) ────
def settings_says(home, *keymap):
    return subprocess.run(["python3", "-I", str(TOOL), "desktop", *keymap], capture_output=True, text=True,
                          env={"PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_CONFIG_HOME": str(home / ".config")}).returncode


home = TMP / "german/home/anna"
shard = home / ".config/hypr/conf.d/nyxus-machine.conf"
ok(settings_says(home, "de", "") == 0 and desktop(TMP / "german")[1] == {"kb_layout": "de"}, "a variant that was cleared is gone at the next sign-in too", desktop(TMP / "german")[1])
ok(settings_says(home, "fr", "bepo") == 0 and desktop(TMP / "german")[1] == {"kb_layout": "fr", "kb_variant": "bepo"}, "another layout", desktop(TMP / "german")[1])
ok(text(shard).startswith(SHARD.rstrip("\n")) and text(shard).count("# installer keyboard") == 1, "one block, and the rest of the file is as it was")
was = text(shard)
ok(settings_says(home, "es", "neo") == 1 and settings_says(home, "de;rm") == 1 and text(shard) == was, "one that does not compile changes nothing")
home = TMP / "russian/home/anna"
ok(settings_says(home, "us,ru", ",phonetic_winkeys") == 0 and desktop(TMP / "russian")[1].get("kb_options") == "grp:alt_shift_toggle", "the switch keys stay with a pair")
home = TMP / "us/home/anna"
ok(settings_says(home, "de") == 0 and text(home / ".config/hypr/conf.d/nyxus-machine.conf") == SHARD, "a file the installer did not write into is not touched")

# ── the login screen ────────────────────────────────────────────────────────────
greeter = text(REPO / "bin/nyxus-greeter")
ok(greeter == text(ROOTFS / "usr/local/bin/nyxus-greeter"), "both copies of nyxus-greeter are the same")
m = re.search(r"(?ms)^_nyxus_login_keyboard\(\) \{.*?^\}\n_nyxus_login_keyboard\n", greeter)
ok(m is not None and greeter.index("_nyxus_login_keyboard\n") < greeter.index("_cage() {"), "nyxus-greeter reads the layout before it starts anything")


def greet(body, env=None):
    c = TMP / "login.conf"
    c.unlink(missing_ok=True)
    if body is not None:
        c.write_text(body)
    code = "set +e\nLOG=/dev/null\n" + m.group(0).replace("/etc/nyxus/login-keyboard.conf", str(c)) + 'env | grep "^XKB_DEFAULT_" | sort | tr "\\n" " "'
    return subprocess.run(["bash", "-c", code], capture_output=True, text=True, env={"PATH": "/usr/bin:/bin", **(env or {})}).stdout.strip()


if m:
    for case, want in (("german", "XKB_DEFAULT_LAYOUT=de XKB_DEFAULT_OPTIONS= XKB_DEFAULT_VARIANT=nodeadkeys"),
                       ("russian", "XKB_DEFAULT_LAYOUT=us,ru XKB_DEFAULT_OPTIONS=grp:alt_shift_toggle XKB_DEFAULT_VARIANT=,phonetic")):
        got = greet(text(TMP / case / "etc/nyxus/login-keyboard.conf"))
        ok(got == want, f"{case}: the login screen types what the installer wrote", got)
    ok(greet(None) == "", "no file (every install until now): us, as before")
    ok(greet("XKB_DEFAULT_LAYOUT=$(id)\n") == "", "a file that names no layout: us")
    ok(greet("XKB_DEFAULT_LAYOUT=zz\n") == "", "a layout that does not compile: us, not a dead keyboard")
    ok("XKB_DEFAULT_LAYOUT=de" in greet("XKB_DEFAULT_LAYOUT=de\nXKB_DEFAULT_VARIANT=gone\n"), "a variant that is gone costs only the variant")
    ok(greet("XKB_DEFAULT_LAYOUT=de\n", {"XKB_DEFAULT_LAYOUT": "fr"}) == "XKB_DEFAULT_LAYOUT=fr", "a layout somebody set for greetd wins")

shutil.rmtree(TMP)
print(f"\n{bad} failed" if bad else "\nall passed")
sys.exit(1 if bad else 0)
