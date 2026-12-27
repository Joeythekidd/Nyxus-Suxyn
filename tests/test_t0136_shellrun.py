#!/usr/bin/env python3
"""T-0136: the shared runner of this ticket's live tests (run on its own it only proves that the runner works).

run(qml) loads a copy of the shell tree, with `qml` as its entry file, in a headless cage with its own HOME, runtime
folder and private session bus (which starts nothing). Lines the entry prints as `T0136 <json>` come back as dicts.
`files` are written into that HOME first, `stubs` are put first on PATH, `patch` changes files in the COPY of the tree, `env` adds
variables ("@BIN@" in a value is the stubs' folder), `in_order` keeps the log's lines in the order they were written.
It never talks to the live session.
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
BUS_CONF = """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:dir=%s</listen><auth>EXTERNAL</auth>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
"""


def real(tool):
    """The tool's own path, stepping past the stand-ins scripts/run-tests.sh puts first on PATH."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


def run(entry, settings=None, files=None, stubs=None, patch=None, seconds=60, env=None, in_order=False):
    """(readings by step, QML errors, log), or (None, why, "") when the machine cannot run it."""
    at = {t: real(t) for t in ("cage", "qs", "dbus-run-session", "gdbus")}
    for t, p in at.items():
        if not p:
            return None, "%s is not installed" % t, ""
    # short: a unix socket path inside it must fit in 107 bytes, whatever TMPDIR is
    base = os.environ.get("T0136_WORK") or str(pathlib.Path.home() / ".cache")
    pathlib.Path(base).mkdir(parents=True, exist_ok=True)
    work = pathlib.Path(tempfile.mkdtemp(prefix="t36-", dir=base))
    try:
        tree = work / "tree"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        (tree / "zz_t0136.qml").write_text(entry.replace("@GDBUS@", at["gdbus"]), encoding="utf-8")
        for name, edit in (patch or {}).items():
            (tree / name).write_text(edit((tree / name).read_text(encoding="utf-8")), encoding="utf-8")
        home, rt, bin_ = work / "h", work / "r", work / "bin"
        (home / ".config/nyxus").mkdir(parents=True)
        rt.mkdir(mode=0o700)
        bin_.mkdir()
        (home / ".config/nyxus/settings.json").write_text(json.dumps(dict({"schema_version": 5}, **(settings or {}))))
        for rel, text in (files or {}).items():
            (home / rel).parent.mkdir(parents=True, exist_ok=True)
            (home / rel).write_text(text)
        for name, text in dict({"nyxus-brightness": "#!/bin/sh\nexit 0\n", "udevadm": "#!/bin/sh\nexit 0\n"}, **(stubs or {})).items():
            (bin_ / name).write_text(text)
            (bin_ / name).chmod(0o755)
        extra = {k: v.replace("@BIN@", str(bin_)) for k, v in (env or {}).items()}
        env = {"LANG": "C.UTF-8", "PATH": "%s%s%s" % (bin_, os.pathsep, os.environ.get("PATH", "/usr/bin")),
               "HOME": str(home), "XDG_RUNTIME_DIR": str(rt), "PYTHONDONTWRITEBYTECODE": "1",
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t36-system-bus",
               "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look"),
               "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman",
               "QT_QPA_PLATFORM": "wayland"}
        env.update(extra)
        (work / "bus").mkdir(mode=0o700)
        (work / "bus.conf").write_text(BUS_CONF % (work / "bus"))
        cmd = [at["dbus-run-session"], "--config-file", str(work / "bus.conf"), "--", "timeout", "-k", "5", str(seconds),
               at["cage"], "--", at["qs"], "-p", str(tree / "zz_t0136.qml")]
        r = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT if in_order else subprocess.PIPE, text=True, errors="replace")
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + (r.stderr or ""))
        if os.environ.get("T0136_LOG"):
            pathlib.Path(os.environ["T0136_LOG"]).write_text(log)
        out = {}
        for m in re.finditer(r"T0136 (\{.*\})", log):
            d = json.loads(m.group(1))
            out[d["step"]] = d
        errs = [line for line in log.split("\n")
                if re.search(r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign|Failed to load configuration)", line)]
        return out, "\n".join(errs[:8]), log
    finally:
        shutil.rmtree(work, ignore_errors=True)


def checker(name):
    """(ok, finish): the usual PASS/FAIL lines and exit code."""
    bad = []

    def ok(cond, msg):
        print(("PASS " if cond else "FAIL ") + msg)
        if not cond:
            bad.append(msg)

    def finish():
        print("\n%s: %s" % (name, "PASS" if not bad else "FAIL (%d)" % len(bad)))
        sys.exit(1 if bad else 0)

    return ok, finish


if __name__ == "__main__":
    ok, finish = checker("test_t0136_shellrun")
    out, errs, log = run('''import Quickshell
import QtQuick
ShellRoot { Timer { interval: 300; running: true; onTriggered: { console.log("T0136 " + JSON.stringify({ step: "up" })); Qt.quit(); } } }
''')
    ok(out is not None and "up" in out, "the headless runner loads an entry file and reads it back (%s)" % (errs or "ok"))
    finish()
