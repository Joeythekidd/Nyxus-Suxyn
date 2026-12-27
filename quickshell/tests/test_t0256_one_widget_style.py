#!/usr/bin/env python3
"""T-0256: the six widget styles of 2026-11-20 are gone with their files. The styles are Classic, Open and Board (T-0259).

    python3 tests/test_t0256_one_widget_style.py [path to quickshell]

1. Nothing of them is left: no faces/ folder, no file that loads from it, no line in living code that names one.
2. A settings file from before still says one of them, for all widgets or for one: every widget comes out classic, Prefs
   says no error, and the file is byte for byte what it was. The keep-out for the foreground sky is the classic one too
   (a style that moved the left column 54 px must not leave its shift behind).
3. The three styles that are there are read as they are saved, and "one widget's own style" of an old file changes nothing for them.
"""
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
OLD = ("reactor", "deck", "cryo", "orrery", "monolith", "instrument")
SLUGS = ("clock", "vitals", "calendar", "weather", "sticky", "nowplaying")
BADS = []


def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        BADS.append(what)


def tool(name):
    """The program itself, past the log-only stand-ins scripts/run-tests.sh puts first in PATH."""
    for d in os.environ.get("PATH", "/usr/bin").split(":"):
        p = os.path.join(d, name)
        if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
            return p
    return None


def living():
    """Source files that are used: not the archive, not the tests, and not face_fluid.frag (a compiled shader nobody loads)."""
    for p in sorted(QS.rglob("*")):
        r = p.relative_to(QS)
        if p.suffix in (".qml", ".js", ".py", ".sh", ".mjs", "") and p.is_file() and not {"archive", "tests", "__pycache__", "docs"} & set(r.parts):
            yield r, p.read_text(encoding="utf-8", errors="replace")


def nothing_left():
    ok(not (QS / "faces").exists(), "the folder of the six styles is gone")
    # "deck", "reactor" and "instrument" are words of their own elsewhere: they count only as a style's name in quotes or a path
    word = re.compile(r"\b(orrery|monolith|cryo|engineering deck|themed (?:widget|face|card)s?)\b|faces/(?:%s)|widget_style[^\n]*\b(?:%s)\b" % ("|".join(OLD), "|".join(OLD)), re.I)
    hits = [f"{r}:{t[:m.start()].count(chr(10)) + 1} {m.group(0)}" for r, t in living() for m in word.finditer(t) if not re.search(r"suxyn-plum-$", t[max(0, m.start() - 11):m.start()])]     # a wallpaper that ends in the same word
    ok(not hits, f"no line of the shell names one {hits[:6]}")
    cat = (QS / "SettingsCatalog.qml").read_text(encoding="utf-8")
    ok(not re.search(r"\b(?:%s)\b" % "|".join(n for n in OLD if n != "deck"), cat), "the search of Settings does not lead to a choice that is not there")
    prefs = (QS / "Prefs.qml").read_text(encoding="utf-8")
    ok('readonly property var widgetStyles: ["classic", "open", "board"]' in prefs, "Prefs knows Classic, Open and Board")


PROBE = """import Quickshell
import QtQuick
ShellRoot {
    property int waited: 0
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            waited += 100;
            if (!Prefs._settingsRead && waited < 8000) return;
            if (waited < 1500) return;                     // time enough for a write nobody asked for
            var o = { read: Prefs._settingsRead, all: Prefs.widgetStyle, left: Prefs.widgetBoardLeft(1920), one: {} };
            %s.forEach(function (s) { o.one[s] = Prefs.widgetStyleFor(s); });
            console.log("STYLES " + JSON.stringify(o));
            Qt.quit();
        }
    }
}
""" % json.dumps(list(SLUGS))


def run(tree, home, settings):
    f = home / ".config/nyxus/settings.json"
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(settings)
    x = home / "x"
    x.mkdir(exist_ok=True)
    x.chmod(0o700)
    env = {"HOME": str(home), "XDG_RUNTIME_DIR": str(x), "PATH": "/usr/bin", "LANG": "C.UTF-8", "QT_QPA_PLATFORM": "offscreen",
           "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent"}
    r = subprocess.run(["timeout", "-k", "3", "40", tool("qs"), "-p", str(tree / "probe-t0256.qml")], env=env, capture_output=True, text=True)
    log = r.stdout + r.stderr
    m = re.search(r"STYLES (\{.*\})", log)
    return (json.loads(m.group(1)) if m else None), log, f.read_text() == settings


def old_names():
    if not tool("qs"):
        print("  SKIP the settings files: no qs here")
        return
    with tempfile.TemporaryDirectory(prefix="t0256-", dir=os.environ.get("TMPDIR") or None) as d:
        d = pathlib.Path(d)
        tree = d / "t"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", ".git", "tests", "archive", "*.bak*"))
        (tree / "probe-t0256.qml").write_text(PROBE)
        base = {"schema_version": 5, "look_set": "ice", "widgets_enabled": True}
        want, log, _ = run(tree, d / "h0", json.dumps({**base, "widget_style": "classic"}, indent=4))
        ok(want is not None and want["read"], "a classic settings file is read" + ("" if want else ": " + log[-300:]))
        if not want:
            return
        files = {"all " + n: {"widget_style": n} for n in OLD}
        files.update({"one widget each": {"widget_style": "classic", **{"widget_style_" + s: n for s, n in zip(SLUGS, OLD) if s != "nowplaying"}},
                      "all and one": {"widget_style": "orrery", "widget_style_clock": "monolith", "widget_motion": False},
                      "a name nobody ever used": {"widget_style": "nonsense", "widget_style_vitals": "\u2603"}, "not even a word": {"widget_style": "", "widget_style_clock": "classic"}})
        for i, (name, keys) in enumerate(files.items(), 1):
            got, log, same = run(tree, d / f"h{i}", json.dumps({**base, **keys}, indent=4))
            ok(got is not None and got["read"] and got["all"] == "classic" and all(got["one"][s] == "classic" for s in SLUGS), f"{name}: every widget is classic {got}")
            ok(got is not None and got["left"] == want["left"], f"{name}: and stands where classic stands")
            ok(same, f"{name}: the settings file is as it was")
            noise = [l for l in log.splitlines() if re.search(r"Prefs\.qml|widget", l) and re.search(r"WARN|ERROR|Error", l)]
            ok(not noise, f"{name}: without an error {noise[:2]}")


def new_names():
    if not tool("qs"):
        return
    with tempfile.TemporaryDirectory(prefix="t0256-", dir=os.environ.get("TMPDIR") or None) as d:
        d = pathlib.Path(d)
        tree = d / "t"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", ".git", "tests", "archive", "*.bak*"))
        (tree / "probe-t0256.qml").write_text(PROBE)
        for i, style in enumerate(("classic", "open", "board")):
            got, log, same = run(tree, d / f"n{i}", json.dumps({"schema_version": 5, "look_set": "ice", "widget_style": style, "widget_style_clock": "orrery"}, indent=4))
            ok(got is not None and got["all"] == style and all(v == style for v in got["one"].values()) and same, f"{style}: read as it is saved, for every widget {got}")


if __name__ == "__main__":
    nothing_left()
    old_names()
    new_names()
    print("test_t0256_one_widget_style: " + ("PASS" if not BADS else "FAIL %d" % len(BADS)))
    sys.exit(1 if BADS else 0)
