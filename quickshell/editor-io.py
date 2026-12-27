#!/usr/bin/env python3
"""Text Editor backend for Editor.qml (Q-039a, 2026-12-04). Every command prints ONE JSON object.

Files
  open <path>                       the text (newlines as \\n), encoding, BOM, line endings, mtime, size,
                                    writable; refuses binary files and files over 50 MB in plain words
  save <path> <meta-json>           the text comes on STDIN. meta: {encoding, bom, eol, mtime, force}.
                                    Atomic (temp file in the same folder, fsync, rename), keeps the file's
                                    permissions, keeps its encoding / BOM / line endings. When the file
                                    changed on disk since it was opened (mtime differs) and force is not
                                    set, nothing is written: {ok:false, conflict:true}
  stat <path> [<path> ...]          {path: {exists, mtime, size, writable}} — "changed on disk" checks
Session (autosave: no edit is ever lost)
  backup <id>                       STDIN = the unsaved text of one tab -> state/buffers/<id>.txt (atomic)
  unbackup <id>                     that tab is saved or closed on purpose: its buffer moves to discarded/
                                    (the newest 30 are kept for "reopen closed tab")
  restore <id>                      the text of a buffer (live or discarded)
  session | setsession <json>       the open tabs, their order, cursors, which one is in front
Preferences and recent files
  prefs | setprefs <json>           wrap, font size, tab width, spaces, autosave, line numbers, ...
  recent | addrecent <path> | forget <path> | clearrecent
Dialogs
  pick open [dir]                   the Nyxus Open dialog (several files)
  pick save <name> [dir]            the Nyxus Save dialog
"""
from __future__ import annotations

import codecs
import json
import os
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nyxus_pick  # noqa: E402
import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)

CONF = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config")) / "nyxus" / "editor.json"
STATE = Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local" / "state")) / "nyxus" / "editor"
MAX_BYTES = 50 * 1024 * 1024
RECENT_MAX = 30
DISCARD_KEEP = 30
DEFAULT_PREFS = {"wrap": True, "fontSize": 14, "tabWidth": 4, "spaces": True, "autosave": False,
                 "lineNumbers": True, "currentLine": True, "brackets": True, "whitespace": False,
                 "autoIndent": True, "autoClose": True, "preview": False}


def out(obj) -> None:
    json.dump(obj, sys.stdout, ensure_ascii=False)


def _atomic_write(path: Path, data: bytes, mode: int | None = None) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix="." + path.name + ".", suffix=".tmp", dir=str(path.parent))
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        if mode is not None:
            os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def _load_json(p: Path, default):
    v = _safe.read_json(p, validate=lambda d: isinstance(d, type(default)), look=True)[0]
    return default if v is None else v


def _save_json(p: Path, v) -> None:
    """By nyxus_safe's rules (T-0151): never over a file that can not be read. Told as a notification, for the window
    does not read these answers."""
    err = _safe.write_json(p, v, indent=1, validate=lambda d: isinstance(d, type(v)))
    if err:
        _safe.tell("Text Editor", err)


def _plain_err(e: OSError, path: str, verb: str) -> str:
    name = os.path.basename(path) or path
    if isinstance(e, PermissionError):
        return "You don't have permission to %s “%s”." % (verb, name)
    if isinstance(e, FileNotFoundError):
        return "“%s” is no longer there." % name
    if isinstance(e, IsADirectoryError):
        return "“%s” is a folder, not a file." % name
    if getattr(e, "errno", 0) == 28:
        return "The disk is full: “%s” could not be saved." % name
    if getattr(e, "errno", 0) == 30:
        return "“%s” is on a read-only disk." % name
    return "Couldn't %s “%s”: %s." % (verb, name, e.strerror or str(e))


# ── decoding ────────────────────────────────────────────────────────────────────────────────────
def decode(raw: bytes) -> tuple[str, str, bool]:
    """-> (text, encoding, bom). UTF-8 (with or without BOM), UTF-16 with a BOM, else Latin-1."""
    if raw.startswith(codecs.BOM_UTF8):
        return raw[3:].decode("utf-8", errors="replace"), "utf-8", True
    if raw.startswith(codecs.BOM_UTF16_LE) or raw.startswith(codecs.BOM_UTF16_BE):
        return raw.decode("utf-16", errors="replace"), "utf-16", True
    try:
        return raw.decode("utf-8"), "utf-8", False
    except UnicodeDecodeError:
        return raw.decode("latin-1"), "latin-1", False


def looks_binary(raw: bytes) -> bool:
    head = raw[:8192]
    if head.startswith((codecs.BOM_UTF16_LE, codecs.BOM_UTF16_BE)):
        return False
    if b"\x00" in head:
        return True
    ctrl = sum(1 for b in head if b < 32 and b not in (9, 10, 12, 13, 27))
    return len(head) > 0 and ctrl / len(head) > 0.10


def eol_of(text: str) -> str:
    crlf = text.count("\r\n")
    lf = text.count("\n") - crlf
    cr = text.count("\r") - crlf
    if crlf and not lf and not cr:
        return "crlf"
    if cr and not lf and not crlf:
        return "cr"
    if (crlf and lf) or (cr and (lf or crlf)):
        return "mixed"
    return "lf"


def normalise(text: str) -> str:
    return text.replace("\r\n", "\n").replace("\r", "\n")


def encode(text: str, encoding: str, bom: bool, eol: str) -> bytes:
    t = text
    if eol == "crlf":
        t = t.replace("\n", "\r\n")
    elif eol == "cr":
        t = t.replace("\n", "\r")
    if encoding == "utf-16":
        return t.encode("utf-16")                # Python writes the BOM for utf-16
    data = t.encode(encoding)                    # may raise UnicodeEncodeError (Latin-1 + new characters)
    if bom and encoding == "utf-8":
        data = codecs.BOM_UTF8 + data
    return data


def _stat(p: Path) -> dict:
    try:
        st = p.stat()
        return {"exists": True, "mtime": st.st_mtime_ns // 1000, "size": st.st_size,
                "writable": os.access(p, os.W_OK), "dir": p.is_dir()}
    except OSError:
        return {"exists": False, "mtime": 0, "size": 0, "writable": os.access(p.parent, os.W_OK), "dir": False}


# ── files ───────────────────────────────────────────────────────────────────────────────────────
def cmd_open(path: str) -> None:
    p = Path(path).expanduser()
    try:
        st = p.stat()
        if p.is_dir():
            out({"ok": False, "error": "“%s” is a folder, not a file." % p.name}); return
        if st.st_size > MAX_BYTES:
            out({"ok": False, "error": "“%s” is %d MB — too big for the Text Editor (50 MB at most)." % (p.name, st.st_size // 1048576)}); return
        raw = p.read_bytes()
    except OSError as e:
        out({"ok": False, "error": _plain_err(e, str(p), "open")}); return
    if looks_binary(raw):
        out({"ok": False, "binary": True, "error": "“%s” isn't a text file — it holds binary data the Text Editor can't show." % p.name}); return
    text, enc, bom = decode(raw)
    eol = eol_of(text)
    text = normalise(text)
    out({"ok": True, "path": str(p), "name": p.name, "text": text, "encoding": enc, "bom": bom, "eol": "lf" if eol == "mixed" else eol,
         "mixedEol": eol == "mixed", "mtime": st.st_mtime_ns // 1000, "size": st.st_size, "writable": os.access(p, os.W_OK),
         "lines": text.count("\n") + 1, "large": len(raw) > 1_500_000})


def cmd_save(path: str, meta_s: str, text: str) -> None:
    p = Path(path).expanduser()
    try:
        meta = json.loads(meta_s or "{}")
    except ValueError:
        meta = {}
    enc = str(meta.get("encoding") or "utf-8")
    eol = str(meta.get("eol") or "lf")
    bom = bool(meta.get("bom"))
    want = int(meta.get("mtime") or 0)
    force = bool(meta.get("force"))
    cur = _stat(p)
    if cur["dir"]:
        out({"ok": False, "error": "“%s” is a folder, not a file." % p.name}); return
    if want and cur["exists"] and cur["mtime"] != want and not force:
        out({"ok": False, "conflict": True, "error": "“%s” was changed by another program since you opened it." % p.name}); return
    if want and not cur["exists"] and not force:
        out({"ok": False, "conflict": True, "gone": True, "error": "“%s” was moved or deleted since you opened it." % p.name}); return
    try:
        data = encode(text, enc, bom, eol)
    except (UnicodeEncodeError, LookupError):
        out({"ok": False, "encoding": True, "error": "Some characters can't be written as %s. Save it as UTF-8 instead." % enc.upper()}); return
    mode = None
    try:
        mode = p.stat().st_mode & 0o7777
    except OSError:
        mode = None
    try:
        if mode is not None and not os.access(p, os.W_OK):
            raise PermissionError(13, "read-only")
        _atomic_write(p, data, mode)
        st = p.stat()
    except OSError as e:
        out({"ok": False, "error": _plain_err(e, str(p), "save")}); return
    _add_recent(str(p))
    out({"ok": True, "path": str(p), "name": p.name, "mtime": st.st_mtime_ns // 1000, "size": st.st_size})


def cmd_stat(paths: list[str]) -> None:
    out({"ok": True, "files": {p: _stat(Path(p).expanduser()) for p in paths}})


# ── session buffers ─────────────────────────────────────────────────────────────────────────────
def _bid(i: str) -> str:
    return "".join(ch for ch in str(i) if ch.isalnum() or ch in "-_")[:64] or "x"


def cmd_backup(i: str, text: str) -> None:
    try:
        _atomic_write(STATE / "buffers" / (_bid(i) + ".txt"), text.encode("utf-8"))
        os.chmod(STATE / "buffers", 0o700)
    except OSError as e:
        out({"ok": False, "error": _plain_err(e, str(STATE), "keep a copy in")}); return
    out({"ok": True, "id": _bid(i), "at": time.time()})


def cmd_unbackup(i: str) -> None:
    src = STATE / "buffers" / (_bid(i) + ".txt")
    if not src.exists():
        out({"ok": True, "moved": False}); return
    d = STATE / "discarded"
    d.mkdir(parents=True, exist_ok=True)
    os.replace(src, d / (_bid(i) + ".txt"))
    olds = sorted(d.glob("*.txt"), key=lambda q: q.stat().st_mtime, reverse=True)
    for q in olds[DISCARD_KEEP:]:
        q.unlink()                               # the app's own oldest scratch copies, never a document
    out({"ok": True, "moved": True})


def cmd_restore(i: str) -> None:
    for sub in ("buffers", "discarded"):
        q = STATE / sub / (_bid(i) + ".txt")
        if q.exists():
            out({"ok": True, "text": q.read_text(encoding="utf-8", errors="replace"), "from": sub}); return
    out({"ok": False, "error": "That unsaved text is no longer kept."})


def cmd_session() -> None:
    s = _load_json(STATE / "session.json", {})
    out({"ok": True, "session": s})


def cmd_setsession(blob: str) -> None:
    try:
        s = json.loads(blob)
    except ValueError:
        out({"ok": False, "error": "bad session"}); return
    _save_json(STATE / "session.json", s)
    out({"ok": True})


# ── prefs / recent ──────────────────────────────────────────────────────────────────────────────
def _conf() -> dict:
    c = _load_json(CONF, {})
    p = dict(DEFAULT_PREFS)
    p.update({k: v for k, v in (c.get("prefs") or {}).items() if k in DEFAULT_PREFS})
    c["prefs"] = p
    c["recent"] = [r for r in (c.get("recent") or []) if isinstance(r, str)][:RECENT_MAX]
    return c


def cmd_prefs() -> None:
    c = _conf()
    out({"ok": True, "prefs": c["prefs"], "recent": _recent_rows(c["recent"])})


def cmd_setprefs(blob: str) -> None:
    try:
        v = json.loads(blob)
    except ValueError:
        out({"ok": False}); return
    c = _conf()
    c["prefs"].update({k: v[k] for k in v if k in DEFAULT_PREFS})
    _save_json(CONF, c)
    out({"ok": True, "prefs": c["prefs"]})


def _recent_rows(lst: list[str]) -> list[dict]:
    rows = []
    for r in lst:
        st = _stat(Path(r))
        rows.append({"path": r, "name": os.path.basename(r), "dir": os.path.dirname(r), "exists": st["exists"], "mtime": st["mtime"], "size": st["size"]})
    return rows


def _add_recent(p: str) -> None:
    c = _conf()
    c["recent"] = [p] + [r for r in c["recent"] if r != p]
    c["recent"] = c["recent"][:RECENT_MAX]
    _save_json(CONF, c)


def cmd_recent() -> None:
    out({"ok": True, "recent": _recent_rows(_conf()["recent"])})


def cmd_addrecent(p: str) -> None:
    _add_recent(str(Path(p).expanduser()))
    cmd_recent()


def cmd_forget(p: str) -> None:
    c = _conf()
    c["recent"] = [r for r in c["recent"] if r != p]
    _save_json(CONF, c)
    cmd_recent()


def cmd_clearrecent() -> None:
    c = _conf()
    c["recent"] = []
    _save_json(CONF, c)
    cmd_recent()


# ── dialogs ─────────────────────────────────────────────────────────────────────────────────────
TEXT_FILTERS = [("Text and code", ["*.txt", "*.md", "*.py", "*.js", "*.ts", "*.json", "*.sh", "*.c", "*.h", "*.cpp", "*.css",
                                   "*.html", "*.xml", "*.qml", "*.ini", "*.conf", "*.toml", "*.yaml", "*.yml", "*.log",
                                   "*.rs", "*.go", "*.lua", "*.sql", "*.diff", "*.patch", "*.csv"]),
                ("All files", ["*"])]


def cmd_pick(kind: str, a: list[str]) -> None:
    home_docs = str(Path.home() / "Documents")
    if kind == "save":
        name = a[0] if a else "Untitled.txt"
        d = a[1] if len(a) > 1 and a[1] else home_docs
        r = nyxus_pick.pick("save", title="Save as", accept="Save", name=name, directory=d,
                            filters=[("All files", ["*"]), ("Text", ["*.txt"])])
    else:
        d = a[0] if a and a[0] else home_docs
        r = nyxus_pick.pick("open", title="Open files", accept="Open", multiple=True, directory=d, filters=TEXT_FILTERS)
    out(r)


def main() -> int:
    op = sys.argv[1] if len(sys.argv) > 1 else ""
    a = sys.argv[2:]
    try:
        if op == "open" and a:
            cmd_open(a[0])
        elif op == "save" and a:
            cmd_save(a[0], a[1] if len(a) > 1 else "{}", sys.stdin.read())
        elif op == "stat":
            cmd_stat(a)
        elif op == "backup" and a:
            cmd_backup(a[0], sys.stdin.read())
        elif op == "unbackup" and a:
            cmd_unbackup(a[0])
        elif op == "restore" and a:
            cmd_restore(a[0])
        elif op == "session":
            cmd_session()
        elif op == "setsession" and a:
            cmd_setsession(a[0])
        elif op == "prefs":
            cmd_prefs()
        elif op == "setprefs" and a:
            cmd_setprefs(a[0])
        elif op == "recent":
            cmd_recent()
        elif op == "addrecent" and a:
            cmd_addrecent(a[0])
        elif op == "forget" and a:
            cmd_forget(a[0])
        elif op == "clearrecent":
            cmd_clearrecent()
        elif op == "pick" and a:
            cmd_pick(a[0], a[1:])
        else:
            out({"ok": False, "error": "unknown command"})
            return 2
    except Exception as e:  # noqa: BLE001 — one plain answer, never a traceback in the window
        out({"ok": False, "error": "Something went wrong: %s" % e})
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
