#!/usr/bin/env python3
"""grim/slurp/hyprpicker/record + the file side of the editor, for Screenshot.qml.

Every op prints ONE json object on stdout. Same folder as the GTK app by default.

  capture <region|window|fullscreen|lastregion|text>   take a shot (prefs decide the rest)
  recents [limit] [all]                                the library, newest first, with sizes
  eyedrop                                              hyprpicker
  record <region|window|fullscreen|stop>               nyxus-record
  copy <path>                                          the picture itself onto the clipboard
  copytext <text>                                      text onto the clipboard
  nextname <path>                                      a free "<name>-annotated[-N].png" beside <path>
  share <path>                                         copy it into the quick-share folder
  trash <path>                                         move it to the Trash (gio)
  prefs                                                the merged preferences

Preferences live in ~/.config/nyxus/screenshot.json (the QML writes it, this reads it):
  folder  where shots are saved              template  strftime + {mode} {n}      format  png | jpg
  copy    also copy to the clipboard         cursor    include the pointer        sound   shutter sound
  share   quick-share folder                 lastRegion  "x,y wxh" of the last region
"""
from __future__ import annotations

import json
import os
import shutil
import struct
import subprocess
import sys
from datetime import datetime
from pathlib import Path

HOME = Path.home()
PREFS_PATH = HOME / ".config" / "nyxus" / "screenshot.json"
DEFAULTS = {
    "folder": str(HOME / "Pictures" / "Screenshots"),
    "template": "nyxus-%Y%m%d-%H%M%S",
    "format": "png",
    "copy": True,
    "cursor": False,
    "sound": False,
    "share": str(HOME / "Pictures" / "Shared"),
    "lastRegion": "",
}
EXTS = (".png", ".jpg", ".jpeg", ".webp")


def prefs() -> dict:
    p = dict(DEFAULTS)
    try:
        p.update(json.loads(PREFS_PATH.read_text()))
    except (OSError, ValueError):
        pass
    for k in ("folder", "share"):
        p[k] = str(Path(str(p[k])).expanduser())
    return p


def save_pref(key: str, value) -> None:
    try:
        cur = json.loads(PREFS_PATH.read_text())
    except (OSError, ValueError):
        cur = {}
    cur[key] = value
    PREFS_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp = PREFS_PATH.with_suffix(".tmp")
    tmp.write_text(json.dumps(cur, indent=2))
    os.replace(tmp, PREFS_PATH)


def out(obj) -> None:
    json.dump(obj, sys.stdout)


def have(cmd: str) -> bool:
    return shutil.which(cmd) is not None


def _run(cmd, timeout=60, stdin=None):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, input=stdin)
        return r.returncode, (r.stdout or "").strip(), (r.stderr or "").strip()
    except Exception as e:  # noqa: BLE001 - every failure becomes a message for the UI
        return 1, "", str(e)


def image_size(p: Path):
    """(w, h) from the file header; (0, 0) if it is not something we can read."""
    try:
        with open(p, "rb") as f:
            head = f.read(32)
            if head[:8] == b"\x89PNG\r\n\x1a\n":
                return struct.unpack(">II", head[16:24])
            if head[:2] == b"\xff\xd8":
                f.seek(2)
                while True:
                    b = f.read(1)
                    while b and b != b"\xff":
                        b = f.read(1)
                    m = f.read(1)
                    while m == b"\xff":
                        m = f.read(1)
                    if not m:
                        return 0, 0
                    if 0xC0 <= m[0] <= 0xCF and m[0] not in (0xC4, 0xC8, 0xCC):
                        f.read(3)
                        h, w = struct.unpack(">HH", f.read(4))
                        return w, h
                    ln = struct.unpack(">H", f.read(2))[0]
                    f.seek(ln - 2, 1)
            if head[:4] == b"RIFF" and head[8:12] == b"WEBP" and head[12:16] == b"VP8X":
                return (int.from_bytes(head[24:27], "little") + 1,
                        int.from_bytes(head[27:30], "little") + 1)
    except (OSError, struct.error):
        pass
    return 0, 0


def target_path(mode: str, p: dict) -> Path:
    folder = Path(p["folder"])
    folder.mkdir(parents=True, exist_ok=True)
    ext = ".jpg" if p["format"] in ("jpg", "jpeg") else ".png"
    now = datetime.now()
    try:
        name = now.strftime(str(p["template"]) or DEFAULTS["template"])
    except ValueError:
        name = now.strftime(DEFAULTS["template"])
    today = [x for x in folder.glob("*") if x.suffix.lower() in EXTS
             and datetime.fromtimestamp(x.stat().st_mtime).date() == now.date()]
    name = name.replace("{mode}", mode).replace("{n}", str(len(today) + 1))
    name = "".join(c for c in name if c not in '/\\:*?"<>|').strip() or "screenshot"
    path = folder / (name + ext)
    n = 2
    while path.exists():
        path = folder / f"{name}-{n}{ext}"
        n += 1
    return path


def window_boxes() -> str:
    """One 'x,y wxh title' line per window on screen, so slurp can PICK a window."""
    _, raw, _ = _run(["hyprctl", "clients", "-j"])
    _, rawm, _ = _run(["hyprctl", "monitors", "-j"])
    try:
        clients, mons = json.loads(raw), json.loads(rawm)
    except ValueError:
        return ""
    live = set()
    for m in mons:
        live.add((m.get("activeWorkspace") or {}).get("id"))
        sp = (m.get("specialWorkspace") or {}).get("id")
        if sp:
            live.add(sp)
    lines = []
    for c in clients:
        if not c.get("mapped", True) or c.get("hidden"):
            continue
        if (c.get("workspace") or {}).get("id") not in live:
            continue
        at, sz = c.get("at") or [0, 0], c.get("size") or [0, 0]
        if sz[0] > 0 and sz[1] > 0:
            title = c.get("title", "")
            lines.append(f"{int(at[0])},{int(at[1])} {int(sz[0])}x{int(sz[1])} {title}")
    return "\n".join(lines)


def shutter(p: dict) -> None:
    if not p.get("sound"):
        return
    for cmd in (["canberra-gtk-play", "-i", "camera-shutter"],
                ["paplay", "/usr/share/sounds/freedesktop/stereo/camera-shutter.oga"]):
        if have(cmd[0]):
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return


def cmd_capture(mode: str) -> None:
    p = prefs()
    if not have("grim"):
        out({"ok": False, "error": "grim is not installed"})
        return
    geom = ""
    if mode in ("region", "text"):
        if not have("slurp"):
            out({"ok": False, "error": "slurp is not installed"})
            return
        rc, geom, _ = _run(["slurp"], timeout=120)
        if rc != 0 or not geom:
            out({"ok": False, "error": "cancelled"})
            return
        if mode == "region":
            save_pref("lastRegion", geom)
    elif mode == "lastregion":
        geom = str(p.get("lastRegion") or "")
        if not geom:
            out({"ok": False, "error": "No region has been captured yet"})
            return
    elif mode == "window":
        boxes = window_boxes()
        if boxes and have("slurp"):
            rc, geom, _ = _run(["slurp", "-r"], timeout=120, stdin=boxes)
            if rc != 0 or not geom:
                out({"ok": False, "error": "cancelled"})
                return
            geom = " ".join(geom.split()[:2])
        else:
            _, raw, _ = _run(["hyprctl", "activewindow", "-j"])
            try:
                w = json.loads(raw)
                at, sz = w.get("at") or [0, 0], w.get("size") or [0, 0]
                geom = f"{int(at[0])},{int(at[1])} {int(sz[0])}x{int(sz[1])}"
            except ValueError:
                out({"ok": False, "error": "could not determine the window"})
                return
    base = ["grim"]
    if p.get("cursor"):
        base.append("-c")
    if geom:
        base += ["-g", geom]

    if mode == "text":
        if not have("tesseract"):
            out({"ok": False, "error": "Text capture needs tesseract, which is not installed"})
            return
        tmp = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "nyxus-shot-ocr.png"
        rc, _, err = _run(base + [str(tmp)])
        if rc != 0:
            out({"ok": False, "error": err or "grim failed"})
            return
        rc, txt, err = _run(["tesseract", str(tmp), "-", "--psm", "6"], timeout=90)
        if rc != 0 or not txt.strip():
            out({"ok": False, "error": "No text found in that region"})
            return
        if have("wl-copy"):
            _run(["wl-copy"], stdin=txt)
        shutter(p)
        out({"ok": True, "text": txt, "chars": len(txt)})
        return

    path = target_path(mode, p)
    fmt = ["-t", "jpeg", "-q", "92"] if path.suffix == ".jpg" else []
    rc, _, err = _run(base + fmt + [str(path)])
    if rc != 0 or not path.is_file():
        out({"ok": False, "error": err or "grim failed"})
        return
    if p.get("copy") and have("wl-copy"):
        mime = "image/jpeg" if path.suffix == ".jpg" else "image/png"
        subprocess.Popen(["wl-copy", "-t", mime], stdin=open(path, "rb"),
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    shutter(p)
    w, h = image_size(path)
    out({"ok": True, "path": str(path), "w": w, "h": h, "bytes": path.stat().st_size, "mode": mode})


def cmd_recents(limit: int = 60, scope: str = "today") -> None:
    p = prefs()
    folder = Path(p["folder"])
    folder.mkdir(parents=True, exist_ok=True)
    today_key = datetime.now().strftime("%Y-%m-%d")
    files = sorted((x for x in folder.iterdir() if x.is_file() and x.suffix.lower() in EXTS),
                   key=lambda x: x.stat().st_mtime, reverse=True)
    shots, total_bytes, today_n = [], 0, 0
    for x in files:
        st = x.stat()
        total_bytes += st.st_size
        day = datetime.fromtimestamp(st.st_mtime).strftime("%Y-%m-%d")
        if day == today_key:
            today_n += 1
        if (scope == "all" or day == today_key) and len(shots) < limit:
            w, h = image_size(x)
            shots.append({"path": str(x), "name": x.name, "mtime": int(st.st_mtime), "day": day,
                          "bytes": st.st_size, "w": w, "h": h})
    out({"ok": True, "shots": shots, "dir": str(folder), "count": len(files),
         "today": today_n, "bytes": total_bytes})


def cmd_eyedrop() -> None:
    if not have("hyprpicker"):
        out({"ok": False, "error": "hyprpicker is not installed"})
        return
    rc, txt, err = _run(["hyprpicker", "-a", "-n"], timeout=120)
    out({"ok": rc == 0 and bool(txt), "color": txt, "error": err})


def cmd_record(kind: str) -> None:
    rec = shutil.which("nyxus-record") or "/usr/local/bin/nyxus-record"
    if not Path(rec).exists():
        out({"ok": False, "error": "nyxus-record not installed"})
        return
    try:
        subprocess.Popen([rec, kind], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        out({"ok": True})
    except OSError as e:
        out({"ok": False, "error": str(e)})


def cmd_copy(path: str) -> None:
    f = Path(path).expanduser()
    if not f.is_file():
        out({"ok": False, "error": "That picture is not there any more."})
        return
    if not have("wl-copy"):
        out({"ok": False, "error": "Copying needs wl-clipboard, which is not installed."})
        return
    mime = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg",
            ".webp": "image/webp"}.get(f.suffix.lower(), "image/png")
    subprocess.Popen(["wl-copy", "-t", mime], stdin=open(f, "rb"),
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    out({"ok": True})


def cmd_copytext(text: str) -> None:
    if not have("wl-copy"):
        out({"ok": False, "error": "Copying needs wl-clipboard, which is not installed."})
        return
    _run(["wl-copy"], stdin=text)
    out({"ok": True})


def cmd_nextname(path: str) -> None:
    f = Path(path).expanduser()
    stem = f.stem
    if "-annotated" in stem:
        stem = stem.split("-annotated")[0]
    cand = f.with_name(f"{stem}-annotated.png")
    n = 2
    while cand.exists():
        cand = f.with_name(f"{stem}-annotated-{n}.png")
        n += 1
    out({"ok": True, "path": str(cand)})


def cmd_share(path: str) -> None:
    f = Path(path).expanduser()
    if not f.is_file():
        out({"ok": False, "error": "That picture is not there any more."})
        return
    dest = Path(prefs()["share"])
    try:
        dest.mkdir(parents=True, exist_ok=True)
        target = dest / f.name
        n = 2
        while target.exists():
            target = dest / f"{f.stem}-{n}{f.suffix}"
            n += 1
        shutil.copy2(f, target)
    except OSError as e:
        out({"ok": False, "error": str(e)})
        return
    out({"ok": True, "path": str(target), "dir": str(dest)})


def cmd_trash(path: str) -> None:
    f = Path(path).expanduser()
    if not f.is_file():
        out({"ok": False, "error": "That picture is not there any more."})
        return
    rc, _, err = _run(["gio", "trash", "--", str(f)], timeout=20)
    out({"ok": rc == 0, "error": "" if rc == 0 else (err or "Could not move it to the Trash.")})


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "recents"
    arg = sys.argv[2] if len(sys.argv) > 2 else ""
    if op in ("region", "window", "fullscreen", "lastregion", "text"):
        cmd_capture(op)
    elif op == "capture":
        cmd_capture(arg or "region")
    elif op == "recents":
        cmd_recents(int(arg) if arg.isdigit() else 60,
                    sys.argv[3] if len(sys.argv) > 3 else ("all" if arg == "all" else "today"))
    elif op == "eyedrop":
        cmd_eyedrop()
    elif op == "record" and arg:
        cmd_record(arg)
    elif op == "copy" and arg:
        cmd_copy(arg)
    elif op == "copytext":
        cmd_copytext(arg)
    elif op == "nextname" and arg:
        cmd_nextname(arg)
    elif op == "share" and arg:
        cmd_share(arg)
    elif op == "trash" and arg:
        cmd_trash(arg)
    elif op == "prefs":
        out(prefs())
    else:
        cmd_recents()
