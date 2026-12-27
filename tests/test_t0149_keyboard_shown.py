#!/usr/bin/env python3
"""T-0149 (VER-0322 S2): Settings shows the keyboard that is really in use, also after a Reset.

Without a stored choice the keyboard is the one the installer set up (HyprApply.kbLayout, T-0137). The Settings tiles, the
section page and Language & region said US there, and a second layout was added to "us" instead of the installer's.

The real files in a real quickshell, in a headless cage with a home, a runtime folder and an installer's file of its own.
Every tool that could change something is a stub, there is no session bus and no system bus. Needs qs and cage; without them
only the source is looked at, and the test says so.
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
FILE = '"/etc/nyxus/login-keyboard.conf"'
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"), flush=True)
    bad += 0 if cond else 1


# Any of them with a default of its own would say something else than what is typed.
own = [p.name for p in sorted(QS.glob("*.qml")) if p.name != "HyprApply.qml" and re.search(r"""\w\(\s*["']kb_layout["']\s*,\s*["']us["']""", p.read_text(encoding="utf-8"))]
ok(not own, "only HyprApply.qml knows what the keyboard is when none is stored", own)

SHELL = '''import Quickshell
import QtQuick
ShellRoot {
    id: root
    SetLive { id: live }
    FloatingWindow {
        implicitWidth: 1000; implicitHeight: 700
        SetRoomHero { id: hero; width: 900; room: "devices"; live: live }
        SetPageLanguage { id: page; anchors.fill: parent }
    }
    function shown() {
        const row = key => live.facts(key).map(f => f[1]);
        return { used: HyprApply.kbLayout, tile: live.of("keyboard"), shortcuts: row("shortcuts"), language: row("language"),
                 hero: hero.reads.map(r => String(r.value)), list: page.kbList };
    }
    property var out: []
    Timer { interval: 1200; running: true; onTriggered: {
        root.out.push(root.shown());
        SettingsStore.clearValue("kb_layout");
        root.out.push(root.shown());
        page.writeLayouts(page.kbList.concat(["pl"]));
        root.out.push(root.shown());
        console.log("T149 " + JSON.stringify(root.out));
        Qt.quit();
    } }
}
'''


def session(tmp, tree, name, settings, installer):
    """What Settings shows at the start, after the layout was reset, and after Polish was added on the language page."""
    d = tmp / name
    (d / "h/.config/nyxus").mkdir(parents=True)
    (d / "r").mkdir(mode=0o700)
    (d / "h/.config/nyxus/settings.json").write_text(settings)
    if installer:
        (d / "keyboard.conf").write_text(f"XKB_DEFAULT_LAYOUT={installer}\nXKB_DEFAULT_VARIANT=\nXKB_DEFAULT_OPTIONS=\n")
    none = "unix:path=/nonexistent/t0149-bus"
    env = {"PATH": f"{tmp}/bin:/usr/bin", "HOME": f"{d}/h", "TMPDIR": str(d), "XDG_RUNTIME_DIR": f"{d}/r", "LANG": "C.UTF-8", "USER": "newuser", "T0149_FILE": f"{d}/keyboard.conf",
           "DBUS_SESSION_BUS_ADDRESS": none, "DBUS_SYSTEM_BUS_ADDRESS": none, "QT_QPA_PLATFORM": "wayland", "QT_QUICK_BACKEND": "software", "WLR_BACKENDS": "headless",
           "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "NYXUS_LOOK_SOCK": f"{d}/no.sock", "NYXUS_LOOK_FILE": f"{d}/no-look/look"}
    p = subprocess.run(["timeout", "-k", "5", "60", "cage", "--", "qs", "-p", str(tree / "zz_t0149.qml")], env=env, cwd=d, capture_output=True, text=True)
    log = re.sub(r"\x1b\[[0-9;]*m", "", p.stdout + p.stderr)
    m = re.search(r"T149 (\[.*\])", log)
    return json.loads(m.group(1)) if m else [log[-2500:]]


def says(got, codes):
    """All five places name these layouts."""
    big = codes.upper()
    return isinstance(got, dict) and got["used"] == codes and got["tile"] == "Layout " + big.replace(",", ", ") and got["shortcuts"][-1] == big \
        and big in got["language"] and got["hero"][-1] == big and got["list"] == codes.split(",")


if not (shutil.which("qs") and shutil.which("cage")):
    print("SKIPPED, not passed: qs and cage are not both here, so only the source was looked at")
else:
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="t149-", dir="/tmp" if len(os.environ.get("TMPDIR", "")) > 50 else None))  # a socket path has 107 bytes
    try:
        tree = tmp / "qs"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("tests", "scripts", "__pycache__"))
        apply = (tree / "HyprApply.qml").read_text(encoding="utf-8")
        assert apply.count(FILE) == 1, "HyprApply.qml reads the installer's file somewhere else now"
        (tree / "HyprApply.qml").write_text(apply.replace(FILE, 'Quickshell.env("T0149_FILE")'), encoding="utf-8")
        (tree / "zz_t0149.qml").write_text(SHELL)
        (tmp / "bin").mkdir()
        for tool in ("hyprctl", "loginctl", "systemctl", "localectl", "pkexec", "sudo", "udevadm", "nyxus-install-keymap", "nyxus-publish-look", "nyxus-qt-look", "nyxus-brightness", "nyxus-set-wallpaper"):
            (tmp / "bin" / tool).write_text("#!/bin/sh\necho '[]'\n" if tool == "hyprctl" else "#!/bin/sh\nexit 1\n")
            (tmp / "bin" / tool).chmod(0o755)
        cases = {"stored": ('{"schema_version": 5, "kb_layout": "fr"}', "de"), "damaged": ("{not json", "de"), "no-installer": ('{"schema_version": 5}', "")}
        with ThreadPoolExecutor(3) as pool:
            got = dict(zip(cases, pool.map(lambda c: session(tmp, tree, c[0], *c[1]), cases.items())))
        one, broken, none = ((got[c] + [None] * 3)[:3] for c in cases)
        ok(says(one[0], "fr"), "a stored layout is shown everywhere", one[0])
        ok(says(one[1], "de"), "after a Reset it is the installer's, not US", one[1])
        ok(says(one[2], "de,pl"), "a second layout is added to the installer's, not to US", one[2])
        ok(says(broken[0], "de"), "the installer's too with a settings file nobody can read", broken[0])
        ok(says(none[0], "us"), "US on a computer that has no installer's file", none[0])
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
print("test_t0149_keyboard_shown:", f"FAIL ({bad})" if bad else "PASS")
sys.exit(1 if bad else 0)
