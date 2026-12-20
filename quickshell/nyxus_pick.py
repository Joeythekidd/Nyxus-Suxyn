#!/usr/bin/env python3
"""nyxus_pick -- Open / Save / Folder dialogs through the NYXUS file picker (Files `pickx`, Q-001).

Every app helper that needs "choose a file" calls one function here instead of shelling out to zenity,
so Reader, Text Editor and Mail ask in the same glass dialog as the rest of the desktop (Files.qml
"pickx": the shell's own Files window in picker mode, with filters, a name field and overwrite checks).

    pick(kind, title=..., accept=..., name=..., directory=..., filters=[(name, [globs])], multiple=False)
        -> {"ok": bool, "path": str, "paths": [str], "filter": int, "cancelled": bool, "error": str}

kind is "open" | "save" | "folder". The answer file lives in $XDG_RUNTIME_DIR (private to the user).
When the shell is not running (no `qs`, or the Files target does not answer) it falls back to zenity
when present, so a helper still works on a machine without the desktop shell. Nothing here ever waits
on a keyboard; the wait for the person's answer is bounded (15 minutes).

From QML use SetPickFile.qml, which runs this file as a program:

    nyxus_pick.py '{"kind": "open", "title": "...", "multiple": false, "filters": [{"name": "...", "globs": ["*.png"]}]}'

prints the same answer as one line of JSON, plus "why": "" | "busy" | "none" | "timeout" so the page can say it in the
person's language. Stopped early (the page was closed), it takes the open dialog down with it.

Pure standard library.
"""
from __future__ import annotations

import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

WAIT_S = 900
_open = {"out": ""}      # the dialog this process is waiting for, so a stop can close it


def _runtime_dir() -> str:
    d = os.environ.get("XDG_RUNTIME_DIR") or ""
    if d and os.path.isdir(d) and os.access(d, os.W_OK):
        return d
    return tempfile.gettempdir()


def _answer(path: Path) -> list[str] | None:
    try:
        t = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None
    if not t.strip() or not t.endswith("\n"):     # Files writes the answer with a final newline: wait for all of it
        return None
    return t.splitlines()


def parse_answer(lines: list[str]) -> dict:
    """The pickx answer: chosen path(s), one a line, then optionally `# filter N`; or __CANCEL__."""
    paths, filt = [], 0
    for ln in lines:
        s = ln.strip()
        if not s:
            continue
        if s == "__CANCEL__":
            return {"ok": False, "cancelled": True, "path": "", "paths": [], "filter": 0, "error": ""}
        if s.startswith("# filter"):
            try:
                filt = int(s.split()[-1])
            except ValueError:
                filt = 0
            continue
        if s.startswith("#"):
            continue
        paths.append(s)
    return {"ok": bool(paths), "cancelled": not paths, "path": paths[0] if paths else "", "paths": paths,
            "filter": filt, "error": ""}


def _zenity(kind: str, title: str, name: str, directory: str, filters: list, multiple: bool) -> dict:
    z = shutil.which("zenity")
    if not z:
        return {"ok": False, "cancelled": False, "path": "", "paths": [], "filter": 0,
                "why": "none", "error": "The file picker is not available (the desktop shell is not running)."}
    args = [z, "--file-selection", "--title=" + title]
    if kind == "folder":
        args.append("--directory")
    if kind == "save":
        args += ["--save", "--confirm-overwrite"]
        start = Path(directory or Path.home()) / (name or "")
        args.append("--filename=" + str(start))
    elif directory:
        args.append("--filename=" + directory.rstrip("/") + "/")
    if multiple and kind == "open":
        args += ["--multiple", "--separator=\n"]
    for fname, globs in filters:
        args.append("--file-filter=%s | %s" % (fname, " ".join(globs)))
    try:
        r = subprocess.run(args, capture_output=True, text=True, timeout=WAIT_S, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired) as e:
        return {"ok": False, "cancelled": False, "path": "", "paths": [], "filter": 0, "error": str(e)}
    lines = [ln for ln in (r.stdout or "").splitlines() if ln.strip()]
    if not lines:
        return {"ok": False, "cancelled": True, "path": "", "paths": [], "filter": 0, "error": ""}
    return {"ok": True, "cancelled": False, "path": lines[0], "paths": lines, "filter": 0, "error": ""}


def pick(kind: str = "open", title: str = "", accept: str = "", name: str = "", directory: str = "",
         filters: list | None = None, multiple: bool = False, filter_index: int = 0) -> dict:
    kind = kind if kind in ("open", "save", "folder") else "open"
    filters = [(str(n), [str(g) for g in gl]) for n, gl in (filters or [])]
    spec = {"kind": kind, "title": title, "accept": accept, "multiple": bool(multiple and kind == "open"),
            "filters": [{"name": n, "globs": g} for n, g in filters], "filter": filter_index}
    if name:
        spec["name"] = name
    if directory:
        spec["dir"] = directory
    qs = shutil.which("qs")
    if not qs:
        return _zenity(kind, title, name, directory, filters, multiple)
    out = Path(_runtime_dir()) / ("nyxus-pick-%d-%d" % (os.getpid(), int(time.time() * 1000)))
    try:
        out.unlink()
    except FileNotFoundError:
        pass
    for n in range(7):   # Files still compiling just after login: ask again, 6 x 0.5 s
        if n:
            time.sleep(0.5)
        try:
            r = subprocess.run([qs, "ipc", "call", "files", "pickx", str(out), json.dumps(spec)],
                               capture_output=True, text=True, timeout=20, stdin=subprocess.DEVNULL)
            said = (r.stdout or "").strip()
        except (OSError, subprocess.TimeoutExpired) as e:
            said = "error: %s" % e
            break
        if said.startswith("pick") or "not found" not in (said + (r.stderr or "")).lower():
            break
    if said == "busy":
        return {"ok": False, "cancelled": False, "path": "", "paths": [], "filter": 0,
                "why": "busy", "error": "Another file dialog is already open. Finish that one first."}
    if not said.startswith("pick"):
        # no shell / no Files target: the plain dialog, so the helper still works
        return _zenity(kind, title, name, directory, filters, multiple)
    _open["out"] = str(out)
    t0 = time.monotonic()
    while time.monotonic() - t0 < WAIT_S:
        ans = _answer(out)
        if ans is not None:
            try:
                out.unlink()
            except OSError:
                pass
            _open["out"] = ""
            return parse_answer(ans)
        time.sleep(0.2)
    return {"ok": False, "cancelled": True, "path": "", "paths": [], "filter": 0, "why": "timeout",
            "error": "The file dialog timed out."}


def _stopped(_sig, _frm):
    """The page that asked is gone: nobody is left to take the answer, so the dialog goes too."""
    qs = shutil.which("qs")
    if _open["out"] and qs:
        try:
            subprocess.run([qs, "ipc", "call", "files", "pickcancel", _open["out"]], stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
            os.unlink(_open["out"])
        except (OSError, subprocess.TimeoutExpired):
            pass
    os._exit(0)


def main(argv: list[str]) -> int:
    try:
        o = json.loads(argv[1])
        if not isinstance(o, dict):
            raise ValueError
    except (IndexError, ValueError):
        print(json.dumps({"ok": False, "cancelled": False, "path": "", "paths": [], "filter": 0, "why": "none",
                          "error": "bad request"}))
        return 2
    signal.signal(signal.SIGTERM, _stopped)
    signal.signal(signal.SIGINT, _stopped)
    r = pick(str(o.get("kind") or "open"), title=str(o.get("title") or ""), accept=str(o.get("accept") or ""),
             name=str(o.get("name") or ""), directory=str(o.get("dir") or ""),
             filters=[(f.get("name", ""), f.get("globs") or []) for f in (o.get("filters") or []) if isinstance(f, dict)],
             multiple=bool(o.get("multiple")))
    r.setdefault("why", "")
    print(json.dumps(r))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
