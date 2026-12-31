#!/usr/bin/env python3
"""Text Editor backend for Editor.qml (Q-039a, 2026-12-04). Every command prints ONE JSON object.

Files
  open <path>                       the text (newlines as \\n), encoding, BOM, line endings, mtime, size,
                                    writable; refuses binary files and files over 50 MB in plain words
  save <path> <meta-json>           the text comes on STDIN. meta: {encoding, bom, eol, mtime, force, check, absent, len}.
                                    Atomic (temp file in the same folder, fsync, rename), keeps the file's
                                    permissions, keeps its encoding / BOM / line endings. When the file
                                    changed on disk since it was opened (mtime differs) and force is not
                                    set, nothing is written: {ok:false, conflict:true, mtime: the disk's}.
                                    check: compared even when mtime is 0. absent: the person was told the file
                                    is gone, so one that is there again is a conflict too. len: how long the
                                    text is (UTF-16 units, as the window counts); one that came cut off, because
                                    the shell ended in the middle, is refused and nothing is written
  stat <path> [<path> ...]          {path: {exists, mtime, size, writable}} — "changed on disk" checks
Session (autosave: no edit is ever lost)
  backup <id> [len]                 STDIN = the unsaved text of one tab -> state/buffers/<id>.txt (atomic);
                                    len as for save
  unbackup <id>                     that tab is saved or closed on purpose: its buffer moves to discarded/
                                    (the newest 30 are kept for "reopen closed tab")
  restore <id>                      the text of a buffer (live or discarded)
  orphans [<id> ...]                without ids: the live buffers not offered back yet, each with its first
                                    line, for "unsaved text from an earlier session". With ids: those were
                                    offered and declined — they are recorded in orphans-offered.json and
                                    never offered again (the buffers themselves stay untouched)
  session | setsession <json>       the open tabs, their order, cursors, which one is in front. `session` also names
                                    the live buffers (kept), or says that they can not be listed (keptBad); unread:
                                    session.json is there and can not be read now (not the same as damaged)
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
import stat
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
    """-> (value, note). note is nyxus_safe's plain sentence when the file was damaged or unreadable, else ""
    (a file that simply is not there yet gives the default and no note)."""
    v, note = _safe.read_json(p, validate=lambda d: isinstance(d, type(default)), look=True)
    return (default if v is None else v), note


def _save_json(p: Path, v) -> str:
    """By nyxus_safe's rules (T-0151): never over a file that can not be read. Told as a notification too, for the
    windows that do not read these answers. -> "" when saved, else the plain reason."""
    err = _safe.write_json(p, v, indent=1, validate=lambda d: isinstance(d, type(v)))
    if err:
        _safe.tell("Text Editor", err)
    return err or ""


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
    """-> (text, encoding, bom). UTF-8 (with or without BOM), UTF-16 with a BOM, else Latin-1.
    Never silently replaces damaged bytes with U+FFFD (PRP-0502): damaged UTF-8 with BOM falls back
    to lossless Latin-1 (preserving every byte including the BOM), and damaged UTF-16 raises
    UnicodeDecodeError so cmd_open refuses to open and corrupt it."""
    if raw.startswith(codecs.BOM_UTF8):
        try:
            return raw[3:].decode("utf-8"), "utf-8", True
        except UnicodeDecodeError:
            return raw.decode("latin-1"), "latin-1", False
    if raw.startswith((codecs.BOM_UTF16_LE, codecs.BOM_UTF16_BE)):
        return raw.decode("utf-16"), "utf-16", True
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
    except OSError as e:
        r = {"exists": False, "mtime": 0, "size": 0, "writable": os.access(p.parent, os.W_OK), "dir": False}
        if not isinstance(e, (FileNotFoundError, NotADirectoryError)):
            r["unread"] = _plain_err(e, str(p), "read")      # not seen is not gone (T-0247)
        return r


def _stdin_text(want) -> str | None:
    """The text on stdin, or None when it is not all there: a shell that ends in the middle of handing it over closes the
    pipe, and the part that came through must never be written over the whole (T-0247)."""
    try:
        t = sys.stdin.buffer.read().decode("utf-8")
        n = int(want) if want not in (None, "") else -1
    except ValueError:                                       # cut in the middle of a letter
        return None
    if n >= 0 and len(t.encode("utf-16-le", "surrogatepass")) // 2 != n:
        return None
    return normalise(t)


CUT = "The text did not arrive whole, so nothing was written."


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
        out({"ok": False, "gone": isinstance(e, FileNotFoundError), "error": _plain_err(e, str(p), "open")}); return
    if looks_binary(raw):
        out({"ok": False, "binary": True, "error": "“%s” isn't a text file — it holds binary data the Text Editor can't show." % p.name}); return
    try:
        text, enc, bom = decode(raw)
    except UnicodeDecodeError:
        out({"ok": False, "damaged": True,
             "error": "“%s” holds damaged UTF-16 bytes and can't be opened safely without losing data." % p.name}); return
    eol = eol_of(text)
    text = normalise(text)
    out({"ok": True, "path": str(p), "name": p.name, "text": text, "encoding": enc, "bom": bom, "eol": "lf" if eol == "mixed" else eol,
         "mixedEol": eol == "mixed", "mtime": st.st_mtime_ns // 1000, "size": st.st_size, "writable": os.access(p, os.W_OK),
         "lines": text.count("\n") + 1, "large": len(raw) > 1_500_000})


def cmd_save(path: str, meta_s: str) -> None:
    p = Path(path).expanduser()
    try:
        meta = json.loads(meta_s or "{}")
    except ValueError:
        meta = {}
    text = _stdin_text(meta.get("len"))
    if text is None:
        out({"ok": False, "cut": True, "error": CUT}); return
    enc = str(meta.get("encoding") or "utf-8")
    eol = str(meta.get("eol") or "lf")
    bom = bool(meta.get("bom"))
    want = int(meta.get("mtime") or 0)
    force = bool(meta.get("force"))
    absent = bool(meta.get("absent"))
    check = bool(want or meta.get("check")) and not absent
    cur = _stat(p)
    if cur["dir"]:
        out({"ok": False, "error": "“%s” is a folder, not a file." % p.name}); return
    if cur.get("unread"):
        out({"ok": False, "error": cur["unread"]}); return
    if cur["exists"] and not force and (absent or (check and cur["mtime"] != want)):
        out({"ok": False, "conflict": True, "mtime": cur["mtime"], "error": "“%s” was changed by another program since you opened it." % p.name}); return
    if check and not cur["exists"] and not force:
        out({"ok": False, "conflict": True, "gone": True, "error": "“%s” was moved or deleted since you opened it." % p.name}); return
    try:
        data = encode(text, enc, bom, eol)
    except (UnicodeEncodeError, LookupError):
        out({"ok": False, "encoding": True, "error": "Some characters can't be written as %s. Save it as UTF-8 instead." % enc.upper()}); return
    dest = p
    if p.is_symlink():
        if not cur["exists"]:
            out({"ok": False, "error": "“%s” is a broken link whose target is not there." % p.name}); return
        try:
            st_cur = p.stat()
        except OSError as e:
            out({"ok": False, "error": _plain_err(e, str(p), "save")}); return
        if not stat.S_ISREG(st_cur.st_mode):
            out({"ok": False, "error": "“%s” is not a regular file." % p.name}); return
        dest = Path(os.path.realpath(p))
    mode = None
    try:
        mode = dest.stat().st_mode & 0o7777
    except OSError:
        mode = None
    try:
        if mode is not None and not os.access(dest, os.W_OK):
            raise PermissionError(13, "read-only")
        _atomic_write(dest, data, mode)
        st = dest.stat()
    except OSError as e:
        out({"ok": False, "error": _plain_err(e, str(p), "save")}); return
    _add_recent(str(p))
    out({"ok": True, "path": str(p), "name": p.name, "mtime": st.st_mtime_ns // 1000, "size": st.st_size})


def cmd_stat(paths: list[str]) -> None:
    out({"ok": True, "files": {p: _stat(Path(p).expanduser()) for p in paths}})


# ── session buffers ─────────────────────────────────────────────────────────────────────────────
def _bid(i: str) -> str:
    return "".join(ch for ch in str(i) if ch.isalnum() or ch in "-_")[:64] or "x"


def _live() -> list[str]:
    """The ids that have a live buffer. Raises OSError when the folder is there and can not be listed."""
    try:
        with os.scandir(STATE / "buffers") as it:
            return sorted(e.name[:-4] for e in it if e.name.endswith(".txt") and not e.name.startswith("."))
    except FileNotFoundError:
        return []


def cmd_backup(i: str, want=None) -> None:
    text = _stdin_text(want)
    if text is None:
        out({"ok": False, "cut": True, "error": CUT}); return
    try:
        _atomic_write(STATE / "buffers" / (_bid(i) + ".txt"), text.encode("utf-8"))
        os.chmod(STATE / "buffers", 0o700)
    except OSError as e:
        out({"ok": False, "error": _plain_err(e, str(STATE), "keep a copy in")}); return
    out({"ok": True, "id": _bid(i), "at": time.time()})


def cmd_unbackup(i: str) -> None:
    src = STATE / "buffers" / (_bid(i) + ".txt")
    d = STATE / "discarded"
    try:
        d.mkdir(parents=True, exist_ok=True)
        os.replace(src, d / (_bid(i) + ".txt"))
    except FileNotFoundError:
        out({"ok": True, "moved": False}); return
    except OSError as e:
        out({"ok": False, "error": _plain_err(e, str(src), "put away")}); return
    olds = sorted(d.glob("*.txt"), key=lambda q: q.stat().st_mtime, reverse=True)
    for q in olds[DISCARD_KEEP:]:
        q.unlink()                               # the app's own oldest scratch copies, never a document
    out({"ok": True, "moved": True})


def cmd_restore(i: str) -> None:
    for sub in ("buffers", "discarded"):
        q = STATE / sub / (_bid(i) + ".txt")
        try:
            t = q.read_text(encoding="utf-8", errors="replace")
        except FileNotFoundError:
            continue
        except OSError as e:
            # the kept text is there but can not be read (or its folder can not): a plain sentence, and never
            # `gone` — only a true "no longer kept" answer may let the window give the buffer up
            out({"ok": False, "error": _plain_err(e, str(q), "read")}); return
        out({"ok": True, "text": t, "from": sub}); return
    out({"ok": False, "gone": True, "error": "That unsaved text is no longer kept."})


def cmd_orphans(mark: list[str]) -> None:
    """T-0247: kept text that no session row answers for any more. Listing never changes anything; marking
    only writes orphans-offered.json. Buffers are never deleted here (rule R1)."""
    f = STATE / "orphans-offered.json"
    offered, _ = _load_json(f, [])
    offered = [x for x in offered if isinstance(x, str)]
    if mark:
        new = [m for m in (_bid(x) for x in mark) if m not in offered]
        if new:
            _save_json(f, offered + new)
        out({"ok": True, "orphans": []}); return
    rows, unread = [], []
    try:
        live = _live()
    except OSError as e:
        out({"ok": False, "error": _plain_err(e, str(STATE / "buffers"), "read")}); return
    for bid in live:
        if bid in offered:
            continue
        try:
            with open(STATE / "buffers" / (bid + ".txt"), "r", encoding="utf-8", errors="replace") as fh:
                first = fh.readline()
        except FileNotFoundError:
            continue
        except OSError:
            unread.append(bid)                   # it can not be shown, but it is said, and it stays put
            continue
        if first:                                # an emptied tab's copy holds nothing to bring back
            rows.append({"id": bid, "first": first.strip()[:80]})
    out({"ok": True, "orphans": rows, "unread": unread})


def cmd_session() -> None:
    s, note = _load_json(STATE / "session.json", {})
    r = {"ok": True, "session": s}
    if note:
        r["note"] = note                         # the window must not write a new session over a damaged one
        r["unread"] = bool(_safe.unreadable(STATE / "session.json"))     # it may be fine: read again, never replaced
    try:
        r["kept"] = _live()                      # a row that says "nothing unsaved" can be older than its buffer
    except OSError:
        r["kept"], r["keptBad"] = [], True
    out(r)


def cmd_setsession(blob: str) -> None:
    try:
        s = json.loads(blob)
    except ValueError:
        out({"ok": False, "error": "bad session"}); return
    err = _save_json(STATE / "session.json", s)
    if err:
        out({"ok": False, "error": err}); return
    out({"ok": True})


# ── prefs / recent ──────────────────────────────────────────────────────────────────────────────
def _conf() -> tuple[dict, str]:
    c, note = _load_json(CONF, {})
    p = dict(DEFAULT_PREFS)
    p.update({k: v for k, v in (c.get("prefs") or {}).items() if k in DEFAULT_PREFS})
    c["prefs"] = p
    c["recent"] = [r for r in (c.get("recent") or []) if isinstance(r, str)][:RECENT_MAX]
    return c, note


def cmd_prefs() -> None:
    c, note = _conf()
    r = {"ok": True, "prefs": c["prefs"], "recent": _recent_rows(c["recent"])}
    if note:
        r["note"] = note                         # the defaults stand in for a damaged file: the window must say so
    out(r)


def cmd_setprefs(blob: str) -> None:
    try:
        v = json.loads(blob)
    except ValueError:
        out({"ok": False, "error": "bad prefs"}); return
    c, _ = _conf()
    c["prefs"].update({k: v[k] for k in v if k in DEFAULT_PREFS})
    err = _save_json(CONF, c)
    if err:
        out({"ok": False, "error": err, "prefs": c["prefs"]}); return
    out({"ok": True, "prefs": c["prefs"]})


def _recent_rows(lst: list[str]) -> list[dict]:
    rows = []
    for r in lst:
        st = _stat(Path(r))
        rows.append({"path": r, "name": os.path.basename(r), "dir": os.path.dirname(r), "exists": st["exists"], "mtime": st["mtime"], "size": st["size"]})
    return rows


def _add_recent(p: str) -> None:
    c, _ = _conf()
    c["recent"] = [p] + [r for r in c["recent"] if r != p]
    c["recent"] = c["recent"][:RECENT_MAX]
    _save_json(CONF, c)


def cmd_recent() -> None:
    c, note = _conf()
    r = {"ok": True, "recent": _recent_rows(c["recent"])}
    if note:
        r["note"] = note
    out(r)


def cmd_addrecent(p: str) -> None:
    _add_recent(str(Path(p).expanduser()))
    cmd_recent()


def cmd_forget(p: str) -> None:
    c, _ = _conf()
    c["recent"] = [r for r in c["recent"] if r != p]
    _save_json(CONF, c)
    cmd_recent()                                 # read back from the disk: the answer is what is truly there


def cmd_clearrecent() -> None:
    c, _ = _conf()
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
            cmd_save(a[0], a[1] if len(a) > 1 else "{}")
        elif op == "stat":
            cmd_stat(a)
        elif op == "backup" and a:
            cmd_backup(a[0], a[1] if len(a) > 1 else None)
        elif op == "unbackup" and a:
            cmd_unbackup(a[0])
        elif op == "restore" and a:
            cmd_restore(a[0])
        elif op == "orphans":
            cmd_orphans(a)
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
