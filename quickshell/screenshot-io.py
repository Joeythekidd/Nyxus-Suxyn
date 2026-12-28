#!/usr/bin/env python3
"""grim/slurp/hyprpicker/record + the file side of the editor, for Screenshot.qml.

Every op prints ONE json object on stdout. Same folder as the GTK app by default.

  capture <region|window|fullscreen|lastregion|text>   take a shot (prefs decide the rest)
  recents [limit] [all]                                the library, newest first, with sizes
  scroll [region]                                      scrolling capture: grab a region while the page scrolls, stitch
  scrollstop                                           end a running scrolling capture
  eyedrop                                              hyprpicker
  record <region|window|fullscreen|stop>               nyxus-record
  copy <path>                                          the picture itself onto the clipboard
  copytext <text>                                      text onto the clipboard
  nextname <path>                                      a free "<name>-annotated[-N].png" beside <path>
  share <path>                                         copy it into the quick-share folder
  trash <path>                                         move it to the Trash (gio)
  prefs                                                the merged preferences
  setpref <key> <json>                                 save one of them

Preferences live in ~/.config/nyxus/screenshot.json (the window reads it and saves with setpref):
  folder  where shots are saved              template  strftime + {mode} {n}      format  png | jpg
  copy    also copy to the clipboard         cursor    include the pointer        sound   shutter sound
  share   quick-share folder                 lastRegion  "x,y wxh" of the last region
"""
from __future__ import annotations

import json
import os
import shutil
import stat
import struct
import subprocess
import sys
from datetime import datetime
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)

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
    p.update(_safe.read_json(PREFS_PATH, validate=_is_dict, look=True)[0] or {})
    for k in ("folder", "share"):
        p[k] = str(Path(str(p[k])).expanduser())
    return p


def _is_dict(d) -> bool:
    return isinstance(d, dict)


def save_pref(key: str, value) -> str:
    """"" once it is saved, else why it is not."""
    with _safe.locked(PREFS_PATH):
        cur = _safe.read_json(PREFS_PATH, validate=_is_dict)[0] or {}
        cur[key] = value
        err = _safe.write_json(PREFS_PATH, cur, indent=2, validate=_is_dict)
    if err:
        _safe.tell("Screenshot", err)
    return err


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
        # the hub shows the recognised text in an editable sheet (ocr-io.py reads it, off the UI thread)
        shutter(p)
        out({"ok": True, "ocrPath": str(tmp)})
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
    why = _safe.unreadable(PREFS_PATH)          # it names the folder: another folder's captures are not the answer
    if why:
        out({"ok": False, "error": why})
        return
    folder = Path(prefs()["folder"])
    today_key = datetime.now().strftime("%Y-%m-%d")
    files = []
    try:
        folder.mkdir(parents=True, exist_ok=True)
        for x in folder.iterdir():
            if x.suffix.lower() in EXTS:
                try:
                    st = x.stat()
                except FileNotFoundError:       # moved away while the folder was being read
                    continue
                if stat.S_ISREG(st.st_mode):
                    files.append((x, st))
    except OSError as e:
        out({"ok": False, "error": f"{folder} can not be read ({e.strerror or e})."})
        return
    files.sort(key=lambda f: f[1].st_mtime, reverse=True)
    shots, total_bytes, today_n = [], 0, 0
    for x, st in files:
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
        p = subprocess.Popen([rec, kind], start_new_session=True,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError as e:
        out({"ok": False, "error": str(e)})
        return
    try:                                        # a recorder that can not start ends at once; one that runs is left alone
        rc = p.wait(timeout=8 if kind == "stop" else 1.2)
    except subprocess.TimeoutExpired:
        rc = 0
    out({"ok": True} if rc == 0 else {"ok": False, "error": f"The recorder ended with an error ({rc})."})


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



# ── scrolling capture ────────────────────────────────────────────────
# grim has no "scroll" mode: the page is scrolled by the USER (or by a script) while this loop grabs the same
# region every ~0.3 s, finds how far the picture moved between two grabs (a band of rows from the bottom of the
# last frame, located in the new one, verified over the whole overlap) and appends only the new rows. Scrolling
# DOWN only. Fixed headers / footers inside the region are not special-cased (pick the region inside the
# scrolling part). Progress lines go to stdout as {"progress":..}; the last line is the result.
SCROLL_STOP = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "nyxus-shot-scroll.stop"


def _gray(a):
    import numpy as np
    return (a[:, ::2, :3].astype("int16") @ np.array([77, 150, 29], dtype="int16")) >> 8


def scroll_shift(prev, cur, band=40, tol=6.0):
    """How many rows `cur` moved up relative to `prev` (both HxWx3 uint8), or None. 0 = unchanged."""
    import numpy as np
    h = prev.shape[0]
    if cur.shape != prev.shape:
        return None
    gp, gc = _gray(prev), _gray(cur)
    if np.abs(gp - gc).mean() < 0.15:
        return 0
    band = min(band, max(8, h // 4))
    # probe bands from the bottom of the last frame upwards; a blank band matches anywhere, so skip flat ones
    for b0 in (h - band - 4, h - 2 * band - 8, h * 2 // 3, h // 2):
        if b0 < 1 or b0 + band > h:
            continue
        probe = gp[b0:b0 + band]
        if float(probe.std()) < 4.0:
            continue
        win_ = np.lib.stride_tricks.sliding_window_view(gc[:b0 + band - 1], band, axis=0)   # (rows, W, band)
        dd = np.abs(win_[:b0] - probe.T[None, :, :]).mean(axis=(1, 2))
        y = int(dd.argmin())
        # text on a plain ground differs little on average even when the rows are the WRONG rows, so also
        # count the pixels that really differ: a true match has almost none
        bad = float((np.abs(gc[y:y + band] - probe) > 24).mean()) if float(dd[y]) < tol else 1.0
        best = (float(dd[y]), y) if bad < 0.004 else None
        if best is None:
            continue
        sft = b0 - best[1]
        if sft <= 0:
            continue
        full = float((np.abs(gp[sft:] - gc[:h - sft]) > 24).mean())
        if full < 0.01:
            return sft
    return None


def scroll_stitch(frames):
    """Stitch a list of HxWx3 frames (scrolled down between them) into one tall array. Returns (array, used, lost)."""
    import numpy as np
    out_rows = [frames[0]]
    prev, used, lost = frames[0], 1, 0
    for f in frames[1:]:
        sft = scroll_shift(prev, f)
        if sft is None:
            lost += 1
            continue
        if sft == 0:
            continue
        out_rows.append(f[f.shape[0] - sft:])
        prev = f
        used += 1
    return np.concatenate(out_rows, axis=0), used, lost


def cmd_scroll(region: str) -> None:
    p = prefs()
    if not have("grim"):
        out({"ok": False, "error": "grim is not installed"})
        return
    try:
        import numpy as np
        from PIL import Image
    except ImportError:
        out({"ok": False, "error": "Scrolling capture needs python numpy and Pillow"})
        return
    geom = region.strip()
    if not geom:
        if not have("slurp"):
            out({"ok": False, "error": "slurp is not installed"})
            return
        rc, geom, _ = _run(["slurp"], timeout=120)
        if rc != 0 or not geom:
            out({"ok": False, "error": "cancelled"})
            return
    try:
        SCROLL_STOP.unlink()
    except OSError:
        pass
    import io
    import time

    def grab():
        r = subprocess.run(["grim", "-g", geom, "-t", "ppm", "-"], capture_output=True, timeout=15)
        if r.returncode != 0:
            raise RuntimeError((r.stderr or b"grim failed").decode(errors="replace").strip())
        return np.array(Image.open(io.BytesIO(r.stdout)).convert("RGB"))

    try:
        first = grab()
    except Exception as e:  # noqa: BLE001
        out({"ok": False, "error": str(e)})
        return
    # keep the stitched rows incrementally so a long page never holds every frame in memory
    dbg, n_dbg = None, 0
    try:     # a developer switch: a folder named in this file keeps every grabbed frame
        dbg = Path((SCROLL_STOP.with_suffix(".debug")).read_text().strip())
        dbg.mkdir(parents=True, exist_ok=True)
    except OSError:
        dbg = None
    rows = [first]
    prev, used, lost, total = first, 1, 0, first.shape[0]
    t0 = last_move = last_stable = time.time()
    MAXH = 24000
    print(json.dumps({"progress": {"frames": 1, "height": total, "region": geom}}), flush=True)
    while time.time() - t0 < 180 and total < MAXH:
        if SCROLL_STOP.exists():
            break
        time.sleep(0.12)
        try:
            cur = grab()
            # a frame grabbed while the page is still gliding is torn (half old position, half new): only a frame
            # that is the same a moment later counts; a page that never settles for 2.5 s is taken as it is
            time.sleep(0.05)
            again = grab()
            if float(np.abs(cur.astype("int16") - again.astype("int16")).mean()) > 0.3:
                if time.time() - last_stable < 2.5:
                    continue
            cur = again
            last_stable = time.time()
        except Exception:  # noqa: BLE001
            continue
        sft = scroll_shift(prev, cur)
        if dbg is not None:
            n_dbg += 1
            Image.fromarray(cur).save(dbg / ("f%03d-%s.png" % (n_dbg, "lost" if sft is None else sft)))
        if sft is None:
            lost += 1
            continue
        if sft == 0:
            # the page stopped moving: after it has moved at least once, 4 quiet seconds end the capture
            if used > 1 and time.time() - last_move > 4:
                break
            continue
        rows.append(cur[cur.shape[0] - sft:])
        prev = cur
        used += 1
        total += sft
        last_move = time.time()
        print(json.dumps({"progress": {"frames": used, "height": total, "lost": lost}}), flush=True)
    try:
        SCROLL_STOP.unlink()
    except OSError:
        pass
    if used < 2:
        out({"ok": False, "error": "Nothing scrolled. Start the capture, then scroll the page down."})
        return
    big = np.concatenate(rows, axis=0)
    path = target_path("scroll", p)
    img = Image.fromarray(big)
    if path.suffix == ".jpg":
        img.save(path, quality=92)
    else:
        img.save(path)
    if p.get("copy") and have("wl-copy"):
        mime = "image/jpeg" if path.suffix == ".jpg" else "image/png"
        subprocess.Popen(["wl-copy", "-t", mime], stdin=open(path, "rb"),
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    shutter(p)
    out({"ok": True, "path": str(path), "w": int(big.shape[1]), "h": int(big.shape[0]),
         "bytes": path.stat().st_size, "mode": "scroll", "frames": used, "lost": lost})


def cmd_scrollstop() -> None:
    try:
        SCROLL_STOP.write_text("stop")
        out({"ok": True})
    except OSError as e:
        out({"ok": False, "error": str(e)})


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
    elif op == "scroll":
        cmd_scroll(arg)
    elif op == "scrollstop":
        cmd_scrollstop()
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
    elif op == "setpref" and len(sys.argv) == 4:
        err = save_pref(sys.argv[2], json.loads(sys.argv[3]))
        out({"ok": not err, "error": err})
    else:
        cmd_recents()
