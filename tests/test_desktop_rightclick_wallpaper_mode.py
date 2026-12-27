#!/usr/bin/env python3
"""T-0130: a right-click on bare desktop works in wallpaper mode (`sky_mode: "wallpaper"`).

There the picture is drawn by the external wallpaper program, and neither Headliner nor LiveWall exists,
so shell.qml mounts a see-through click surface. Holds:

  1. WHEN it mounts: the model expression is taken out of shell.qml as written and RUN (node) with the
     mode flags Prefs.qml defines: wallpaper mounts one per screen; Starlight (headliner), layered, voyage,
     settings not loaded yet, the living wallpaper and the magma near plate mount none.
  2. WHAT it is: Background layer (desktop icons are on Bottom, above it), all four edges, exclusiveZone -1,
     see-through, no keyboard, right button only.
  3. WHERE a right-click goes: the click handler is RUN and the command it starts is the same one
     Headliner.qml and LiveWall.qml start, to the `menu desktop` IPC door in ContextMenu.qml.
  4. Qt 6 qmllint finds no error in shell.qml, and scripts/check-personal.py passes.

Reads repo files only: no shell, no display, no input. A full load of the shell is tests/qs-loadtest.sh's job."""
import json
import pathlib
import re
import shutil
import subprocess
import sys

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0


def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m)
    bad += 0 if c else 1


def note(m):
    print("NOTE " + m)


def code(name):
    """A QML file with its // and /* */ comments taken out."""
    t = (qs / name).read_text(encoding="utf-8")
    t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", line) for line in t.split("\n"))


def block(text, start):
    """The braced block whose opening brace is the first one at or after `start`."""
    i = text.index("{", start)
    depth = 0
    for j in range(i, len(text)):
        depth += {"{": 1, "}": -1}.get(text[j], 0)
        if depth == 0:
            return text[start:j + 1]
    raise ValueError("unbalanced braces")


shell, prefs = code("shell.qml"), code("Prefs.qml")
menu_cmd = re.compile(r'command: \["qs", "ipc", "call", "menu", "desktop",\s*'
                      r'String\(Math\.round\(px\)\), String\(Math\.round\(py\)\)\]')

found = [b for b in (block(shell, m.start()) for m in re.finditer(r"\bVariants\s*\{", shell))
         if '"nyxus-wallpaper-click"' in b]
ok(len(found) == 1, "shell.qml has exactly one Variants that makes the `nyxus-wallpaper-click` surface")
if len(found) != 1:
    sys.exit(1)
click = found[0]

# ---------------------------------------------------------------- 1. when it mounts
model = re.search(r"model:\s*(.*?)\n\s*PanelWindow", click, re.S)
ok(model is not None, "the Variants has a model, ahead of its PanelWindow")
flags = dict(re.findall(r"readonly property bool (skyWants\w+): (adapter\.sky_mode === \"\w+\")", prefs))
ok({"skyWantsWallpaper", "skyWantsHeadliner", "skyWantsLayered"} <= set(flags),
   "Prefs.qml: the sky flags are one-of-N readings of sky_mode")
ok("readonly property bool skyWantsWallpaper: Prefs.skyWantsWallpaper" in shell,
   "shell.qml: skyWantsWallpaper is Prefs' answer")

node = shutil.which("node")
if node is None:
    note("node is not installed: the model and the click handler were not run")
elif model is not None:
    cases = [  # label, sky_mode, settings loaded, living wallpaper, magma near plate, surfaces expected
        ("wallpaper mode", "wallpaper", True, False, False, 2),
        ("Starlight (headliner)", "headliner", True, False, False, 0),
        ("layered", "layered", True, False, False, 0),
        ("Starlight Voyage", "voyage", True, False, False, 0),
        ("settings not loaded yet", "wallpaper", False, False, False, 0),
        ("living wallpaper on (LiveWall takes the click)", "wallpaper", True, True, False, 0),
        ("magma near plate (Headliner takes the click)", "wallpaper", True, False, True, 0),
    ]
    js = ("const cases = %s;\n"
          "console.log(JSON.stringify(cases.map(c => {\n"
          "  const adapter = { sky_mode: c[1] };\n"
          "  const shellRoot = { skyWantsWallpaper: %s, livingWallpaper: c[3], magmaPlanet: c[4] };\n"
          "  const SettingsStore = { loaded: c[2] };\n"
          "  const Quickshell = { screens: ['eDP-1', 'HDMI-A-1'] };\n"
          "  return (%s).length;\n"
          "})));\n") % (json.dumps(cases), flags.get("skyWantsWallpaper", "false"), model.group(1).strip())
    run = subprocess.run([node, "-e", js], capture_output=True, text=True, timeout=60)
    ok(run.returncode == 0, "the model expression runs" + ("" if run.returncode == 0 else ": " + run.stderr[-400:]))
    if run.returncode == 0:
        for case, got in zip(cases, json.loads(run.stdout)):
            ok(got == case[5], "%s: %d click surfaces for 2 screens (got %d)" % (case[0], case[5], got))

# ---------------------------------------------------------------- 2. what it is
for line, why in (
        ("screen: modelData", "one per screen"),
        ("anchors { left: true; right: true; top: true; bottom: true }", "covers all four edges"),
        ("exclusiveZone: -1", "reserves no space and is not pushed by the bar, so local = screen coordinates"),
        ('color: "transparent"', "draws nothing over the wallpaper"),
        ("WlrLayershell.layer: WlrLayer.Background", "below the Bottom layer"),
        ("WlrLayershell.keyboardFocus: WlrKeyboardFocus.None", "never takes the keyboard"),
        ("acceptedButtons: Qt.RightButton", "right button only")):
    ok(line in click, "click surface: `%s` (%s)" % (line, why))
ok("mask:" not in click, "click surface: no mask, so the whole bare desktop takes the click")
ok("import Quickshell.Wayland" in shell, "shell.qml imports Quickshell.Wayland for the layer settings")
desk = (repo / "opt/nyxus/desktop/nyxus_desktop.py").read_text(encoding="utf-8")
ok("Layer.BOTTOM" in desk, "desktop icons (nyxus-desktop) are on Bottom, above the Background click surface")

# ---------------------------------------------------------------- 3. where a right-click goes
ok(menu_cmd.search(click) is not None, "click surface starts `qs ipc call menu desktop x y`")
for name in ("Headliner.qml", "LiveWall.qml"):
    ok(menu_cmd.search(code(name)) is not None, "%s starts the same command" % name)
menu = code("ContextMenu.qml")
ok('target: "menu"' in menu and "function desktop(x: int, y: int): string" in menu,
   "ContextMenu.qml answers `menu desktop x y`")
ok(re.search(r"^\s*ContextMenu\s*\{\s*\}", shell, re.M) is not None, "shell.qml mounts ContextMenu")
handler = re.search(r"onClicked:\s*\(mouse\)\s*=>\s*\{", click)
ok(handler is not None, "the MouseArea has an onClicked(mouse) handler")
if node and handler:
    body = block(click, handler.end() - 1)
    js = ("const started = [];\n"
          "const wallMenu = { px: 0, py: 0, _on: false, set running(v) {\n"
          "  if (v && !this._on) started.push([String(Math.round(this.px)), String(Math.round(this.py))]);\n"
          "  this._on = v; } };\n"
          "const click = (mouse) => %s;\n"
          "click({ x: 640.4, y: 359.6 }); click({ x: 12, y: 900 });\n"
          "console.log(JSON.stringify(started));\n") % body
    run = subprocess.run([node, "-e", js], capture_output=True, text=True, timeout=60)
    ok(run.returncode == 0 and json.loads(run.stdout or "null") == [["640", "360"], ["12", "900"]],
       "each right-click starts the menu command at that click, also while the last one is still running")

# ---------------------------------------------------------------- 4. the gates
lint = pathlib.Path("/usr/lib/qt6/bin/qmllint")
if not lint.exists():
    note("Qt 6 qmllint is not installed: shell.qml was not linted")
else:
    run = subprocess.run([str(lint), str(qs / "shell.qml")], capture_output=True, text=True, timeout=120)
    errors = [line for line in (run.stdout + run.stderr).splitlines() if line.startswith("Error")]
    ok(run.returncode == 0 and not errors,
       "qmllint quickshell/shell.qml: exit %d, %d errors" % (run.returncode, len(errors)))
run = subprocess.run([sys.executable, "-B", str(repo / "scripts/check-personal.py")],
                     capture_output=True, text=True, timeout=120, cwd=repo)
ok(run.returncode == 0, "scripts/check-personal.py passes"
   + ("" if run.returncode == 0 else ": " + (run.stdout + run.stderr)[-600:]))

print("FAILED: %d" % bad if bad else "ALL PASS")
sys.exit(1 if bad else 0)
