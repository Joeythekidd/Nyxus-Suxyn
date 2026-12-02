#!/usr/bin/env python3
"""Backend for Clipboard.qml — the clipboard history app (cliphist + pins).

2026-11-30 (app-clipboard-1130). Reads cliphist directly and shares the pin store with
`nyxus-clipboard` (~/.local/state/nyxus/clipboard-pins/pins.json), so pins made here and in
the flyout are the same pins. Every answer is one JSON line.

  list                          history + pins, newest first, with kind / time / image previews
  full <ref>                    whole text (up to 256 KiB) or the image file of one entry
  copy <ref> [plain]            put it back on the clipboard (plain = as text/plain)
  copytext <text>               copy edited / joined text
  pin <id>... | unpin <key>...  pin history entries (kept even when history is cleared)
  delete <id>...                remove history entries (pins are untouched)
  clear                         empty the history; pins stay
  save <ref>                    write it to ~/Documents/Clipboard as a new file (never overwrites)
  recording [on|off]            the watcher (nyxus-clipboard watch / stop), or its state
<ref> is a cliphist id, or pin:<key>. Secrets: the watcher (`nyxus-clipboard store`) keeps
the sensitive-clipboard hint, so password-manager copies never reach the history.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
try:
    from nyxus_safe import log_exc
except Exception:
    def log_exc(where, exc=None):
        return ""

HOME = Path.home()
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or HOME / ".cache")
STATE = Path(os.environ.get("XDG_STATE_HOME") or HOME / ".local/state")
PIN_DIR = STATE / "nyxus" / "clipboard-pins"
PIN_FILE = PIN_DIR / "pins.json"
SEEN_FILE = STATE / "nyxus" / "clipboard-seen.json"
PREV_DIR = CACHE / "nyxus" / "clipboard-previews"
NC = shutil.which("nyxus-clipboard") or "/usr/local/bin/nyxus-clipboard"
FULL_CAP = 256 * 1024
LIST_CAP = 400


def out(o) -> None:
    sys.stdout.write(json.dumps(o, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def run(args, data=None, timeout=10):
    return subprocess.run(args, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)


def _write_private(path: Path, data: bytes) -> None:
    """Create/replace a file that only this user can read (0600 from the first byte, never 0644)."""
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | getattr(os, "O_NOFOLLOW", 0), 0o600)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "wb") as fh:
            fh.write(data)
    except BaseException:
        try:
            os.close(fd)
        except OSError:
            pass
        raise


def _atomic(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + f".{os.getpid()}.tmp")
    _write_private(tmp, text.encode("utf-8"))
    os.replace(tmp, path)


def _harden() -> None:
    """Privacy: clipboard history can hold passwords. Make everything this app or cliphist keeps
    readable by this user only, including files an older version wrote as 0644 (audit S-9)."""
    def fix(p: Path, mode: int) -> None:
        try:
            if p.is_symlink():
                return
            if (p.stat().st_mode & 0o777) & ~mode:
                os.chmod(p, mode)
        except OSError:
            pass
    fix(CACHE / "cliphist", 0o700)
    fix(CACHE / "cliphist" / "db", 0o600)
    for d in (PIN_DIR, PREV_DIR, HOME / "Documents" / "Clipboard"):
        if d.is_dir():
            fix(d, 0o700)
            for f in d.iterdir():
                if f.is_file():
                    fix(f, 0o600)
    fix(SEEN_FILE, 0o600)


def load_pins() -> list:
    try:
        d = json.loads(PIN_FILE.read_text(encoding="utf-8"))
        return d if isinstance(d, list) else []
    except (OSError, ValueError):
        return []


def save_pins(rows: list) -> None:
    _atomic(PIN_FILE, json.dumps(rows[:200], ensure_ascii=False, indent=2))


def history() -> list:
    """[(id, preview)] newest first."""
    try:
        r = run(["cliphist", "list"])
    except (OSError, subprocess.TimeoutExpired):
        return []
    rows = []
    for line in r.stdout.decode("utf-8", "replace").splitlines():
        if not line:
            continue
        ident, _, prev = line.partition("\t")
        rows.append((ident.strip(), prev))
    return rows


def decode(ident: str) -> bytes:
    return run(["cliphist", "decode"], data=str(ident).encode()).stdout


_IMG = re.compile(r"\[\[ binary data .*?\b(png|jpe?g|webp|gif|bmp)\b", re.I)
_URL = re.compile(r"^(https?://|ftp://|mailto:|www\.)\S+$", re.I)
_HEX = re.compile(r"^#?([0-9a-f]{3}|[0-9a-f]{4}|[0-9a-f]{6}|[0-9a-f]{8})$", re.I)
_RGB = re.compile(r"^(rgba?|hsla?)\(\s*[-\d.%]+\s*,\s*[-\d.%]+\s*,\s*[-\d.%]+\s*(,\s*[-\d.%]+\s*)?\)$", re.I)
_CODE = re.compile(r"(;\s*$|[{}]\s*$|^\s*(def|class|import|from|function|const|let|var|if|for|while|return|#include|<\?php|<!DOCTYPE|<[a-z]+[ >])\b|=>|::|\$\(|^\s*[$#] )", re.I | re.M)


def _to_hex(s: str) -> str:
    """#rrggbb[aa] for a hex / rgb() / hsl() colour text (QML cannot read CSS functions)."""
    import colorsys
    s = s.strip()
    m = _HEX.match(s)
    if m:
        h = m.group(1)
        if len(h) in (3, 4):
            h = "".join(c * 2 for c in h)
        return "#" + (h[6:8] + h[:6] if len(h) == 8 else h)    # QML wants #aarrggbb
    nums = re.findall(r"[-\d.]+%?", s[s.index("(") + 1:])
    def num(v, scale):
        return float(v[:-1]) / 100 * scale if v.endswith("%") else float(v)
    try:
        if s.lower().startswith("rgb"):
            r, g, b = (max(0, min(255, round(num(v, 255)))) for v in nums[:3])
        else:
            hh = float(nums[0]) / 360
            ss = num(nums[1], 1) if nums[1].endswith("%") else float(nums[1]) / 100
            ll = num(nums[2], 1) if nums[2].endswith("%") else float(nums[2]) / 100
            r, g, b = (round(x * 255) for x in colorsys.hls_to_rgb(hh, ll, ss))
        return "#%02x%02x%02x" % (r, g, b)
    except (ValueError, IndexError):
        return "#000000"


def _norm(t: str) -> str:
    return " ".join(str(t).split())[:80]


def classify(preview: str) -> tuple:
    """(kind, mime, ext, extra) from cliphist's one-line preview."""
    m = _IMG.search(preview)
    if m:
        ext = m.group(1).lower().replace("jpg", "jpeg")
        return "image", f"image/{ext}", ext, {}
    if preview.startswith("[[ binary data"):
        return "binary", "", "bin", {}
    s = preview.strip()
    if _URL.match(s):
        return "link", "text/plain;charset=utf-8", "txt", {"url": s if "://" in s or s.startswith("mailto:") else "https://" + s}
    if (s.startswith("#") and _HEX.match(s)) or _RGB.match(s) \
            or (re.fullmatch(r"[0-9a-f]{6}", s, re.I) and re.search(r"\d", s)):
        return "color", "text/plain;charset=utf-8", "txt", {"color": _to_hex(s), "value": s}
    if _CODE.search(preview):
        return "code", "text/plain;charset=utf-8", "txt", {}
    return "text", "text/plain;charset=utf-8", "txt", {}


def _seen_map(ids: list) -> dict:
    """First time each history id was seen (cliphist stores no time). New ids get now."""
    try:
        seen = json.loads(SEEN_FILE.read_text(encoding="utf-8"))
        if not isinstance(seen, dict):
            seen = {}
    except (OSError, ValueError):
        seen = {}
    now = int(time.time())
    live = set(ids)
    changed = False
    for i in ids:
        if i not in seen:
            seen[i] = now
            changed = True
    for k in list(seen):
        if k not in live:
            del seen[k]
            changed = True
    if changed:
        try:
            _atomic(SEEN_FILE, json.dumps(seen))
        except OSError:
            pass
    return seen


def _image_cache(ident: str, ext: str) -> str:
    PREV_DIR.mkdir(parents=True, exist_ok=True, mode=0o700)
    p = PREV_DIR / f"{re.sub(r'[^A-Za-z0-9_.-]', '_', ident)}.{ext}"
    if not p.exists():
        data = decode(ident)
        if not data:
            return ""
        _write_private(p, data)
    return str(p)


def _dims(path: str) -> str:
    try:
        from PIL import Image  # noqa: PLC0415
        with Image.open(path) as im:
            return f"{im.width} × {im.height}"
    except Exception as e:  # noqa: BLE001
        log_exc("clipboard image size (python-pillow missing or bad image)", e)
        return ""


def _recording() -> bool:
    try:
        r = run([NC, "status"], timeout=4)
        return r.stdout.decode().strip().startswith("running")
    except (OSError, subprocess.TimeoutExpired):
        return False


def cmd_list() -> None:
    rows = history()[:LIST_CAP]
    seen = _seen_map([i for i, _p in rows])
    entries = []
    for p in load_pins():
        key = str(p.get("key", ""))
        if not key:
            continue
        prev = str(p.get("preview") or "Pinned item")
        kind = p.get("kind", "text")
        extra = {}
        if kind == "text":
            kind, _m, _e, extra = classify(prev)
        e = {"ref": "pin:" + key, "id": "", "pinKey": key, "pinned": True, "kind": kind,
             "mime": p.get("mime", ""), "text": prev[:400], "time": int(p.get("pinned_at") or 0)}
        e.update(extra)
        if kind == "image":
            e["imagePath"] = p.get("path", "")
            e["dims"] = _dims(e["imagePath"])
        entries.append(e)
    pinned_keys = {e["pinKey"] for e in entries}
    pinned_text = {_norm(e["text"]) for e in entries if e["kind"] != "image"}
    for ident, prev in rows:
        kind, mime, ext, extra = classify(prev)
        if kind != "image" and _norm(prev) in pinned_text:
            continue                    # already shown under Pinned (pins live in their own store)
        e = {"ref": ident, "id": ident, "pinKey": "", "pinned": False, "kind": kind, "mime": mime,
             "text": prev[:400], "time": int(seen.get(ident, 0))}
        e.update(extra)
        if kind == "image":
            try:
                e["imagePath"] = _image_cache(ident, ext)
                e["dims"] = _dims(e["imagePath"])
            except (OSError, subprocess.TimeoutExpired):
                e["imagePath"] = ""
        entries.append(e)
    counts = {}
    for e in entries:
        counts[e["kind"]] = counts.get(e["kind"], 0) + 1
    out({"ok": True, "entries": entries, "pinned": len(pinned_keys), "history": len(rows),
         "counts": counts, "recording": _recording()})


def _pin_of(key: str) -> dict:
    for p in load_pins():
        if p.get("key") == key:
            return p
    return {}


def _bytes_of(ref: str) -> tuple:
    """(data, kind, mime) of a ref."""
    if ref.startswith("pin:"):
        p = _pin_of(ref[4:])
        if not p:
            raise FileNotFoundError("That pin is gone.")
        return Path(p.get("path", "")).read_bytes(), p.get("kind", "text"), p.get("mime", "")
    prev = dict(history()).get(ref, "")
    kind, mime, _ext, _x = classify(prev)
    return decode(ref), kind, mime


def cmd_full(ref: str) -> None:
    try:
        data, kind, mime = _bytes_of(ref)
    except (OSError, subprocess.TimeoutExpired) as e:
        out({"ok": False, "error": str(e) or "That entry could not be read."})
        return
    if kind in ("image", "binary"):
        out({"ok": True, "kind": kind, "bytes": len(data)})
        return
    text = data[:FULL_CAP].decode("utf-8", "replace").replace("\r\n", "\n")
    out({"ok": True, "kind": kind, "text": text, "bytes": len(data), "chars": len(text),
         "words": len(text.split()), "lines": text.count("\n") + 1 if text else 0,
         "cut": len(data) > FULL_CAP})


def _wlcopy(data: bytes, mime: str = "") -> bool:
    args = ["wl-copy"] + (["--type", mime] if mime else [])
    try:
        r = subprocess.run(args, input=data, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           timeout=5, start_new_session=True)
        return r.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def cmd_copy(ref: str, plain: bool) -> None:
    try:
        data, kind, mime = _bytes_of(ref)
    except (OSError, subprocess.TimeoutExpired) as e:
        out({"ok": False, "error": str(e) or "That entry could not be read."})
        return
    if plain and kind not in ("image", "binary"):
        mime = "text/plain;charset=utf-8"
    ok = _wlcopy(data, "" if kind == "binary" else mime)
    out({"ok": ok, "error": "" if ok else "The clipboard is not available.",
         "message": "Copied" + (" as plain text" if plain else "")})


def cmd_copytext(text: str) -> None:
    ok = _wlcopy(text.encode("utf-8"), "text/plain;charset=utf-8")
    out({"ok": ok, "error": "" if ok else "The clipboard is not available.", "message": "Copied"})


def cmd_pin(ids: list) -> None:
    pins = load_pins()
    hist = dict(history())
    n = 0
    for ident in ids:
        prev = hist.get(ident)
        if prev is None:
            continue
        kind, mime, ext, _x = classify(prev)
        data = decode(ident)
        if not data:
            continue
        key = hashlib.sha256(data).hexdigest()
        PIN_DIR.mkdir(parents=True, exist_ok=True, mode=0o700)
        path = PIN_DIR / f"{key}.{ext}"
        _write_private(path, data)
        if kind not in ("image", "binary"):
            try:
                prev = " ".join(data.decode("utf-8").split())[:160]
            except UnicodeDecodeError:
                pass
            kind = "text"
        pins = [p for p in pins if p.get("key") != key]
        pins.insert(0, {"key": key, "kind": kind, "mime": mime, "preview": prev or "Pinned item",
                        "path": str(path), "pinned_at": int(time.time())})
        n += 1
    save_pins(pins)
    out({"ok": n > 0, "count": n, "message": "Pinned" if n == 1 else f"Pinned {n} items",
         "error": "" if n else "Nothing could be pinned."})


def cmd_unpin(keys: list) -> None:
    pins = load_pins()
    gone = [p for p in pins if p.get("key") in keys]
    save_pins([p for p in pins if p.get("key") not in keys])   # the pin's data file is left, like nyxus-clipboard
    out({"ok": True, "count": len(gone), "message": "Unpinned" if len(gone) == 1 else f"Unpinned {len(gone)} items"})


def cmd_delete(ids: list) -> None:
    n = 0
    for ident in ids:
        try:
            if run(["cliphist", "delete"], data=str(ident).encode()).returncode == 0:
                n += 1
        except (OSError, subprocess.TimeoutExpired):
            pass
    out({"ok": n == len(ids), "count": n, "message": "Removed from history" if n == 1 else f"Removed {n} items",
         "error": "" if n == len(ids) else "Some entries could not be removed."})


def cmd_clear() -> None:
    try:
        r = run(["cliphist", "wipe"])
    except (OSError, subprocess.TimeoutExpired):
        out({"ok": False, "error": "The history could not be cleared."})
        return
    out({"ok": r.returncode == 0, "message": "History cleared; pins were kept.",
         "error": "" if r.returncode == 0 else "The history could not be cleared."})


def cmd_save(ref: str) -> None:
    try:
        data, kind, mime = _bytes_of(ref)
    except (OSError, subprocess.TimeoutExpired) as e:
        out({"ok": False, "error": str(e) or "That entry could not be read."})
        return
    ext = {"image/png": "png", "image/jpeg": "jpg", "image/webp": "webp", "image/gif": "gif"}.get(mime, "")
    if not ext:
        ext = "txt" if kind not in ("image", "binary") else "bin"
    d = HOME / "Documents" / "Clipboard"
    d.mkdir(parents=True, exist_ok=True, mode=0o700)
    stem = "clip-" + time.strftime("%Y-%m-%d-%H%M%S")
    n = 1
    while True:
        p = d / (f"{stem}.{ext}" if n == 1 else f"{stem} ({n}).{ext}")
        try:
            fd = os.open(p, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)     # never overwrite; private (clips can be passwords)
            break
        except FileExistsError:
            n += 1
    with os.fdopen(fd, "wb") as fh:
        fh.write(data)
    out({"ok": True, "path": str(p), "message": f"Saved as {p.name} in Documents/Clipboard"})


def cmd_recording(state: str) -> None:
    if state in ("on", "off"):
        try:
            run([NC, "watch" if state == "on" else "stop"], timeout=8)
        except (OSError, subprocess.TimeoutExpired):
            pass
    rec = _recording()
    out({"ok": True, "recording": rec,
         "message": ("Recording the clipboard" if rec else "Not recording: new copies are not kept") if state else ""})


def main() -> None:
    _harden()
    a = sys.argv[1:]
    op = a[0] if a else "list"
    rest = a[1:]
    try:
        if op == "list":
            cmd_list()
        elif op == "full":
            cmd_full(rest[0] if rest else "")
        elif op == "copy":
            cmd_copy(rest[0] if rest else "", len(rest) > 1 and rest[1] == "plain")
        elif op == "copytext":
            cmd_copytext(rest[0] if rest else "")
        elif op == "pin":
            cmd_pin(rest)
        elif op == "unpin":
            cmd_unpin(rest)
        elif op == "delete":
            cmd_delete(rest)
        elif op == "clear":
            cmd_clear()
        elif op == "save":
            cmd_save(rest[0] if rest else "")
        elif op == "recording":
            cmd_recording(rest[0] if rest else "")
        else:
            out({"ok": False, "error": "unknown"})
    except Exception as e:  # noqa: BLE001 — the window shows a plain sentence
        out({"ok": False, "error": "Something went wrong: " + type(e).__name__})


if __name__ == "__main__":
    main()
