#!/usr/bin/env python3
"""T-0135, W1-21: a file on the desktop whose name reads like a command opens, it never runs.

"Pin to bar" and "Add to desktop" (the desktop's right-click menu) and "Add this app to the desktop" (the bar's) as they
stand in the QML, run in node. The pin's line goes to a real `sh -c`; the shortcut through the desktop's own
write_desktop_shortcut and launcher code. xdg-open is a stand-in that writes down what it was asked to open.
A pin made before this fix (the bare path) opens its file too.

Throwaway folders, nothing on the real desktop. Run: python3 -B tests/test_t0135_exec_names.py     (exit 0 = PASS)
T135_TREE=<checkout> tests another tree
"""
import ast, json, logging, os, pathlib, re, shlex, subprocess, sys, tempfile, typing, urllib.parse

REPO = pathlib.Path(__file__).resolve().parent.parent
TREE = pathlib.Path(os.environ.get("T135_TREE") or REPO)
FAILS = []

NAMES = ["plain.txt", "my holiday.jpg", "a;touch RAN", "b$(touch RAN)", "c`touch RAN`", "d&touch RAN&", "e|touch RAN", "it's; touch RAN; '",
         'f"; touch RAN; "', "g\ntouch RAN\n", "h\nExec=touch RAN", "back\\slash", "end\\", "100%.txt", "%f and %U.txt", "100%25 $(touch RAN).txt",
         "50%; touch RAN\\", "$HOME", "~", "naïve ☂ 雨.txt", "wild * ?.txt", "#hash", "tab\there", " lead and trail "]


def ok(cond, what, got=""):
    print(("ok    " if cond else "FAIL  ") + what + ("" if cond else "\n      got: %s" % str(got)[:400]))
    if not cond:
        FAILS.append(what)


def qml_fn(src, name):
    """The text of one QML function, "" when the file has none of that name."""
    m = re.search(r"^    function %s\(.*?(?:\}\n|^    \}\n)" % name, src, re.M | re.S)
    if not m:
        return ""
    line = src[m.start():src.index("\n", m.start())]
    return line if line.rstrip().endswith("}") else src[m.start():src.index("\n    }\n", m.start()) + 6]


def lines_for(paths):
    """What the menus hand over for each path: the pin, the pin's shell line, an old pin's, and the two shortcuts."""
    menu, tasks = ((TREE / "quickshell" / f).read_text() for f in ("ContextMenu.qml", "Tasks.qml"))
    pin = re.search(r'label: qsTr\("Pin to bar"\).*?action: function \(\) \{(.*?)\n            \} \}', menu, re.S)
    desk = re.search(r'label: qsTr\("Add to desktop"\).*?action: function \(\) \{(.*?)\n            \} \}', menu, re.S)
    bar = re.search(r'label: qsTr\("Add this app to the desktop"\),\s*action: function \(\) \{(.*?)\} \}\);', tasks, re.S)
    fns = [qml_fn(tasks, n) for n in ("openLine", "openEntry", "pinnedFile", "oneLine", "doorExec")]
    ok(pin and desk and bar and fns[-1], "the three menu rows and doorExec are found in the QML")
    js = """
%s
var tasks = { openLine: typeof openLine === "function" ? openLine : null, openEntry: typeof openEntry === "function" ? openEntry : null,
              pinnedFile: typeof pinnedFile === "function" ? pinnedFile : null, oneLine: typeof oneLine === "function" ? oneLine : null };
var got, Tasks = Object.assign({ pinApp: function (e, n, i) { got = { exec: e, name: n, icon: i, key: "pin:" + e }; } }, tasks);
var Bus = { addToDesktop: function (n, e, i) { got = { name: n, exec: e, icon: i }; } };
%s
var root = { iconTitle: iconTitle, isLauncher: function () { return false; } };      // an app's own icon: test_t0160
function pinRow(path) { %s\n }
function deskRow(path) { %s\n }
function barRow(entry, ex) { %s\n }
process.stdout.write(JSON.stringify(%s.map(function (p) {
    var o = {};
    pinRow(p); o.pin = got; o.run = doorExec(got, got.exec);
    barRow(got, got.exec); o.bar = got;
    o.old = doorExec({ key: "pin:x", icon: "folder" }, "xdg-open " + p);
    deskRow(p); o.desk = got;
    return o;
})));
""" % ("\n".join(fns), qml_fn(menu, "iconTitle"), pin.group(1), desk.group(1), bar.group(1), json.dumps(paths))
    r = subprocess.run(["node", "-"], input=js, capture_output=True, text=True, timeout=60)
    ok(r.returncode == 0, "the rows run as they stand", r.stderr[-600:])
    return json.loads(r.stdout) if r.returncode == 0 else []


def desktop_code(folder):
    """write_desktop_shortcut and the launcher's _exec_argv, out of nyxus_desktop.py, on a folder of ours."""
    from gi.repository import GLib
    try:
        from gi.repository import GioUnix as Gio   # where the class lives in newer versions
    except ImportError:
        from gi.repository import Gio
    tree = ast.parse((TREE / "opt/nyxus/desktop/nyxus_desktop.py").read_text())
    want = [n for n in ast.walk(tree) if isinstance(n, ast.FunctionDef) and n.name in ("write_desktop_shortcut", "_exec_argv")]
    log = logging.getLogger("t0135")
    log.setLevel(100)
    ns = {"DESKTOP_DIR": folder, "GLib": GLib, "shlex": shlex, "subprocess": subprocess, "log": log, "Optional": typing.Optional}
    exec(compile(ast.Module(body=want, type_ignores=[]), "nyxus_desktop", "exec"), ns)

    class Icon:
        _exec_argv = ns["_exec_argv"]

        def __init__(self, path):
            self.path = pathlib.Path(path)
            try:
                self.app_info = Gio.DesktopAppInfo.new_from_filename(str(path))
            except TypeError:
                self.app_info = None
    return ns["write_desktop_shortcut"], Icon


def main():
    with tempfile.TemporaryDirectory(prefix="t135-") as d:
        w = pathlib.Path(d)
        files, desk, stub = w / "files", w / "desk", w / "bin"
        for f in (files, stub):
            f.mkdir()
        (stub / "xdg-open").write_text('#!/bin/sh\nfor a; do printf "%s\\0" "$a"; done >> "$OPENED"\n')
        (stub / "xdg-open").chmod(0o755)
        # gio would mark the shortcut trusted through the session's own service: not from a test
        (stub / "gio").write_text("#!/bin/sh\nexit 0\n")
        (stub / "gio").chmod(0o755)
        os.environ["PATH"] = "%s:%s" % (stub, os.environ["PATH"])
        env = {"PATH": os.environ["PATH"], "HOME": str(w), "OPENED": str(w / "opened"), "LC_ALL": "C.UTF-8"}

        def opened(argv, cwd):
            """Run it; what xdg-open was given, and what else came into being."""
            (w / "opened").unlink(missing_ok=True)
            before = {str(p) for p in w.rglob("*")}
            subprocess.run(argv, cwd=cwd, env=env, timeout=20, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            got = (w / "opened").read_bytes().decode().split("\0")[:-1] if (w / "opened").exists() else []
            new = {str(p) for p in w.rglob("*")} - before - {str(w / "opened")}
            return [urllib.parse.unquote(a[7:]) if a.startswith("file://") else a for a in got], sorted(new)

        for n in NAMES:
            (files / n).write_text("x")
        paths = [str(files / n) for n in NAMES]
        rows = lines_for(paths)
        write, Icon = desktop_code(desk)
        for n, p, r in zip(NAMES, paths, rows):
            for what, line in (("a pin", r["run"]), ("a pin from before", r["old"])):
                got = opened(["sh", "-c", line], files)
                ok(got == ([p], []), "%r: %s opens the file and runs nothing" % (n, what), (line, got))
            for what, s in (("a shortcut from the desktop's menu", r["desk"]), ("a shortcut from the bar's menu", r["bar"])):
                done, where = write(s["exec"], s["name"], s["icon"])
                body = pathlib.Path(where).read_text() if done else ""
                ok(done and body.count("\nExec=") == 1 and len(body.splitlines()) == 7, "%r: %s is one clean entry" % (n, what), body)
                argv = Icon(where)._exec_argv() if done else None
                got = opened(argv, files) if argv and argv[0] == "xdg-open" else (argv, ["not xdg-open"])
                ok(got == ([p], []), "%r: %s opens the file and runs nothing" % (n, what), (body, argv, got))
        if rows:
            ok(rows[0]["pin"]["exec"] == "xdg-open " + paths[0], "a plain name makes the same pin as before, so it is not pinned twice", rows[0]["pin"])
    print("test_t0135_exec_names: " + ("FAIL (%d)" % len(FAILS) if FAILS else "PASS"))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
