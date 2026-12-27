#!/usr/bin/env python3
"""T-0160: an app's icon on the desktop starts the app: by double-click, by the right-click menu's Open, by a pin.

The owner, Dec 23: "claude desktop icon on my main screen wont open but in start it does and make sure right click works".
bin/nyxus-desktop preloads GTK 4's layer-shell library, and the desktop handed that on: every app built on GTK 3 aborted.
The menu's Open gave the launcher to xdg-open, which takes it for a text file. The real code runs, in a scratch home."""
import ast
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DESK, MENU, QML = ROOT / "opt/nyxus/desktop/nyxus_desktop.py", ROOT / "bin/nyxus-context-menu.sh", ROOT / "quickshell/ContextMenu.qml"
LIB = "/usr/lib/libgtk4-layer-shell.so"
bad = []


def check(name, ok, why=""):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f": {why}"))
    if not ok:
        bad.append(name)


def part(*names):
    """These functions and tables of the real program, nothing else."""
    src = DESK.read_text()
    return "\n\n".join(ast.get_source_segment(src, n) for n in ast.parse(src).body
                       if getattr(n, "name", "") in names
                       or isinstance(n, ast.Assign) and any(getattr(t, "id", "") in names for t in n.targets))


ns = {"os": os}
exec(part("_IGPU_VARS", "_child_env"), ns)
env = ns["_child_env"]
check("the layer-shell library stays with the desktop", "LD_PRELOAD" not in env({"LD_PRELOAD": LIB}), env({"LD_PRELOAD": LIB}))
for given, want in ((f"{LIB}:/x/mine.so", "/x/mine.so"), (f"/x/a.so {LIB}.0 /x/b.so", "/x/a.so:/x/b.so"), ("/x/mine.so", "/x/mine.so")):
    check(f"another preload is kept ({given})", env({"LD_PRELOAD": given}).get("LD_PRELOAD") == want, env({"LD_PRELOAD": given}))
check("nothing else is touched", env({"A": "1"}) == {"A": "1"})

GTK3 = "import gi; gi.require_version('Gtk', '3.0'); from gi.repository import Gtk; Gtk.init_check([])"
base = {"PATH": "/usr/bin:/bin", "HOME": tempfile.gettempdir()}
nocore = lambda: __import__("resource").setrlimit(__import__("resource").RLIMIT_CORE, (0, 0))      # noqa: E731
plain = subprocess.run([sys.executable, "-c", GTK3], env=base, capture_output=True, text=True, preexec_fn=nocore)
if Path(LIB).exists() and plain.returncode == 0:
    run = lambda e: subprocess.run([sys.executable, "-c", GTK3], env=e, capture_output=True, text=True, preexec_fn=nocore)   # noqa: E731
    check("the fault is real: a GTK 3 app with the library aborts", run({**base, "LD_PRELOAD": LIB}).returncode == -signal.SIGABRT)
    r = run(env({**base, "LD_PRELOAD": LIB}))
    check("a GTK 3 app from the desktop starts", r.returncode == 0, r.stderr[-300:])
else:
    print("skip GTK 3 or the layer-shell library is not on this computer")

with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as td:
    home, stub = Path(td) / "home", Path(td) / "bin"
    (home / "Desktop").mkdir(parents=True)
    stub.mkdir()
    for tool in ("nyxus-desktop", "xdg-open", "notify-send"):
        (stub / tool).write_text(f'#!/bin/sh\nprintf "%s|" {tool} "$@" >> "{td}/said"\n')
        (stub / tool).chmod(0o755)
    entry = "[Desktop Entry]\nType=Application\nName=An app\nExec=true\n"
    app, off, text = home / "Desktop/an app.desktop", home / "elsewhere.desktop", home / "Desktop/notes.txt"
    app.write_text(entry), off.write_text(entry), text.write_text("x")

    def menu_open(path):
        said = Path(td) / "said"
        said.unlink(missing_ok=True)
        subprocess.run(["bash", str(MENU), "act", "open", str(path)], timeout=30,
                       env={"HOME": str(home), "PATH": f"{stub}:/usr/bin:/bin", "XDG_RUNTIME_DIR": td})
        end = time.time() + 5
        while not said.exists() and time.time() < end:
            time.sleep(0.05)
        return said.read_text() if said.exists() else ""

    check("Open on an app's icon starts it", menu_open(app) == f"nyxus-desktop|--open|{app}|", menu_open(app))
    check("Open on a file opens the file", menu_open(text) == f"xdg-open|{text}|", menu_open(text))
    check("a launcher that is not on the desktop is a file", menu_open(off) == f"xdg-open|{off}|", menu_open(off))

    # --open: the same code as the double-click, and an honest answer
    class Entry:
        def __init__(self, path): self.path = path
        def launch(self): seen.append(str(self.path)); return answer
    ns = {"Path": Path, "sys": sys, "DesktopEntry": Entry, "unquote": __import__("urllib.parse").parse.unquote}
    ns.update(os=os, GLib=__import__("gi.repository.GLib", fromlist=["GLib"]))
    exec("from __future__ import annotations\n" + part("_opened_by", "_goes_in_circles", "open_cli"), ns)
    seen, answer = [], True
    check("--open starts the icon", ns["open_cli"]([str(app)]) == 0 and seen == [str(app)], seen)
    check("--open takes an address", ns["open_cli"](["file://" + str(app).replace(" ", "%20")]) == 0 and seen[1:] == [str(app)], seen)
    answer = False
    check("--open says when nothing started", ns["open_cli"]([str(app)]) == 1)
    # a copy made by "Add to desktop", renamed to the name it opens, started itself once a second
    def shortcut(name, to):
        (home / "Desktop" / name).write_text(f'[Desktop Entry]\nType=Application\nName=x\nExec=nyxus-desktop --open {to}\n')
        return str(home / "Desktop" / name)
    d, answer = home / "Desktop", True
    me, a, b = shortcut("me too.desktop", f'"{d}/me too.desktop"'), shortcut("a.desktop", f"file://{d}/b.desktop"), shortcut("b.desktop", d / "a.desktop")
    good, before = shortcut("good.desktop", f'"{app}"'), len(seen)
    check("a shortcut that opens itself is refused", [ns["open_cli"]([p]) for p in (me, a, b)] == [1, 1, 1] and len(seen) == before, seen[before:])
    check("a shortcut to an app's icon still starts", ns["open_cli"]([good]) == 0 and seen[before:] == [good], seen[before:])
    check("--open without a file", ns["open_cli"]([]) == 1 and ns["open_cli"]([str(home / "gone")]) == 1)

node = shutil.which("node")
fns = re.findall(r"^    function (?:isLauncher|startLine)\(.*\}$", QML.read_text(), re.M)
check("the menu tells an app from a file", len(fns) == 2, fns)
if node and len(fns) == 2:
    js = "\n".join(fns) + """
      console.log([isLauncher("/d/a b.desktop"), isLauncher("/d/a.desktop.txt"), startLine("xdg-open '/d/a b.desktop'"),
                   startLine('xdg-open "/d/xdg-open /a.desktop"')].join("\\n"))"""
    got = subprocess.run([node, "-e", js], capture_output=True, text=True).stdout.split("\n")[:4]
    check("a pinned app is started, not shown as text", got == ["true", "false", "nyxus-desktop --open '/d/a b.desktop'",
                                                                'nyxus-desktop --open "/d/xdg-open /a.desktop"'], got)
print(f"{len(bad)} failed" if bad else "all passed")
sys.exit(1 if bad else 0)
