#!/usr/bin/env python3
"""nyxus_safe -- the data-safety rules for every Nyxus app that keeps a file.

(fix-apps 2026-11-27, the owner: "nothing is deleted, overwritten or killed without asking".)

 * A file whose CONTENT is damaged is NEVER treated as empty and then
   overwritten. It is kept aside as `<name>.corrupt-<date>`, and the newest good
   backup (`<name>.bak`, then older backups) is restored in its place if there is
   one. The caller gets a plain-words note to show to the person.
 * A file that can not be READ (no permission, a disk error, a link to a drive
   that is not there) stays exactly where it is: it may be fine tomorrow. Every
   save to it is refused, with a sentence that names it, until it can be read
   again (T-0141, PRP-0346).
 * Every save is atomic (unique temp file in the same folder, fsync, rename) and
   first keeps the previous good copy as `<name>.bak`. A private file stays
   private, and a link to a file stays a link.
 * A good backup is never lost (T-0151, PRP-0384). A damaged file stays in its
   place until the backup that replaces it is on the disk, and a backup that was
   not brought back yet is not written over: it goes on as `<name>.bak-<date>`.
 * Looking changes nothing: read_json(..., look=True) uses the backup of a
   damaged file and leaves both where they are, for the next save to settle.
 * A failed save is REPORTED (returns an error string), never swallowed.

Pure standard library; safe to import from any helper script.
"""
from __future__ import annotations

import contextlib
import errno
import fcntl
import glob
import json
import os
import shutil
import stat
import subprocess
import sys
import threading
import time
import zlib
from pathlib import Path

#: Brackets inside brackets. No Nyxus file goes past ten; thousands of them made one save take minutes.
MAX_DEPTH = 100
#: The files this program could not read, and why. What it holds for them is not what is in them, so a save is
#: refused even when the disk answers again a moment later; reading the file is what lifts it.
_UNREAD: dict[str, str] = {}
#: The folders this thread has the lock of (see locked).
_HELD = threading.local()


def _stamp() -> str:
    return time.strftime("%Y-%m-%d-%H%M%S")


def _stem(name: str) -> str:
    """The start of the names of a file's temp and set-aside copies: its own name, or a cut one with a check sum when
    the whole would not fit in the 255 bytes a file name may have (80 Chinese letters are 240)."""
    raw = os.fsencode(name)
    return name if len(raw) <= 230 else raw[:220].decode("utf-8", "ignore") + f"~{zlib.crc32(raw):08x}"


def beside(path: Path, what: str) -> list[Path]:
    """The copies `<name>.<what>-*` next to a file, in order."""
    return sorted(path.parent.glob(glob.escape(_stem(path.name)) + f".{what}-*"))


def _free_name(path: Path, what: str) -> Path:
    """<name>.<what>-<date>, or -2, -3 ... : never one that is there."""
    base = path.with_name(f"{_stem(path.name)}.{what}-{time.strftime('%Y-%m-%d')}")
    dst, n = base, 1
    while os.path.lexists(dst):
        n += 1
        dst = base.with_name(f"{base.name}-{n}")
    return dst


def quarantine(path: Path) -> Path | None:
    """Move a damaged file aside (never overwrites an earlier quarantine)."""
    path = Path(path)
    if not path.exists():
        return None
    dst = _free_name(path, "corrupt")
    try:
        os.replace(path, dst)
    except OSError:
        try:
            shutil.copy2(path, dst)
        except OSError:
            return None
    return dst


def _set_aside(path: Path, raw: bytes) -> Path | None:
    """The damaged file under its second name, <name>.corrupt-<date>, while it also stays in its place: the caller
    renames the good one over it, so there is no moment without a file. A second name needs no room on a full disk."""
    for p in beside(path, "corrupt"):
        try:
            if os.path.samefile(p, path):            # a helper that was ended half way did this part already
                return p
        except OSError:
            pass
    dst = _free_name(path, "corrupt")
    if not path.is_symlink():
        try:
            os.link(path, dst)
            return dst
        except OSError:
            pass                                     # a drive without second names (FAT): a copy then
    return dst if _copy_to(dst, raw, os.stat(path).st_mode & 0o777) == "" else None


def _second_name(src: Path, dst: Path) -> None:
    """src under dst too. OSError when neither a second name nor a copy can be made: then nothing is written over it."""
    try:
        os.link(src, dst)
    except OSError:
        why = _copy_to(dst, src.read_bytes(), os.stat(src).st_mode & 0o777)
        if why:
            raise OSError(errno.EIO, f"its backup could not be kept: {why}") from None


def _copy_to(dst: Path, raw: bytes, mode: int) -> str:
    """raw as the new file dst, whole or not at all. "" or why not."""
    try:
        fd = os.open(dst, os.O_WRONLY | os.O_CREAT | os.O_EXCL, mode)
    except OSError as e:
        return str(e.strerror or e)
    try:
        with os.fdopen(fd, "wb") as fh:
            fh.write(raw)
        return ""
    except OSError as e:
        os.unlink(dst)
        return str(e.strerror or e)


def _too_deep(data) -> bool:
    """More than MAX_DEPTH lists and objects inside each other? Looks at each of them once."""
    level = [data]
    for _ in range(MAX_DEPTH + 1):
        level = [v for x in level if isinstance(x, (dict, list, tuple)) for v in (x.values() if isinstance(x, dict) else x)
                 if isinstance(v, (dict, list, tuple))]
        if not level:
            return False
    return True


def parse_json(raw: bytes):
    """The JSON in raw. ValueError for ANY damage: broken text, bytes that are no UTF-8, or brackets nested deeper than
    any real file (the parser gives up with a RecursionError, or worse does not, and then writing it back takes minutes)."""
    try:
        data = json.loads(raw.decode("utf-8"))
    except (RecursionError, MemoryError):
        raise ValueError("nested too deep") from None
    if _too_deep(data):
        raise ValueError("nested too deep")
    return data


def _shown(path: Path) -> str:
    """A path as a person reads it: ~/.config/nyxus/agenda.json"""
    try:
        return "~/" + str(Path(path).relative_to(Path.home()))
    except (ValueError, RuntimeError):
        return str(path)


def read_bytes(path: Path) -> bytes | None:
    """What is in the file, None when there is no file. OSError when there is one and it can not be read: a link to
    something that is not there now is such a file, and so is anything that is no ordinary file."""
    path = Path(path)
    try:
        if not stat.S_ISREG(os.stat(path).st_mode):
            raise OSError(errno.EINVAL, "it is not an ordinary file")
        return path.read_bytes()
    except FileNotFoundError:
        if path.is_symlink():
            raise OSError(errno.ENOENT, "it is a link to something that is not there") from None
        return None


def unreadable(path: Path) -> str:
    """"" when the file can be read or is not there yet; else the sentence to show. For a program that is about to
    change something: ask first, so nothing is half done when the save is refused."""
    try:
        read_bytes(path)
        why = _UNREAD.get(str(path), "")             # it can now, but it could not when this program wanted what is in it
    except OSError as e:
        why = str(e.strerror or e)
    return _unread_text(path, why) if why else ""


def _unread_text(path: Path, why: str) -> str:
    return f"{_shown(path)} can not be read ({why}). It was left as it is, and nothing is saved to it until it can be read again."


def _backups(path: Path) -> list[Path]:
    """Candidate backups, newest first: <name>.bak, then <name>.bak-*."""
    out = []
    for p in path.parent.glob(path.name + ".bak*"):
        if p.is_file():
            out.append(p)
    out.sort(key=lambda p: p.stat().st_mtime, reverse=True)
    bak = path.with_name(path.name + ".bak")
    if bak in out:
        out.remove(bak)
        out.insert(0, bak)
    return out


def undone(path: Path) -> bool:
    """Was this file damaged, and has no backup come back since? Then a missing file is not one the person deleted.

    How the two are told apart: setting a file aside, writing a .bak and bringing one back each stamp the file they touch
    (its change time). The set-aside copy is newer than every backup only as long as nothing was brought back and nothing
    was saved after the damage. A file deleted later has a newer backup beside the old set-aside copy, or no such copy."""
    def last(names) -> int:
        out = 0
        for p in names:
            try:
                out = max(out, os.stat(p).st_ctime_ns)
            except OSError:
                pass
        return out
    baks = _backups(path)
    return bool(baks) and last(beside(path, "corrupt")) > last(baks)


def read_json(path: Path, validate=None, look: bool = False, _again: int = 3):
    """-> (data, note).  data is None when there is nothing usable.

    note is "" normally; when a damaged file was found it says, in plain words,
    what was kept and what was restored. `validate(data) -> bool` may reject a
    parsed value (for example "must be a list"). With `look` nothing on the disk
    changes: for a page that only shows what is there.

    A backup is only put back under the lock every save takes, and only while the file is still as it was read: what
    another program saved in the meantime is newer, so it counts and the reading starts again."""
    path = Path(path)
    try:
        raw = read_bytes(path)
    except OSError as e:
        _UNREAD[str(path)] = str(e.strerror or e)
        return None, _unread_text(path, _UNREAD[str(path)])
    _UNREAD.pop(str(path), None)
    if raw is None:
        if not undone(path):
            return None, ""
    else:
        try:
            data = parse_json(raw)
            if validate is None or validate(data):
                return data, ""
        except ValueError:
            pass
    if not look and not _holds(path):
        with locked(path):
            return read_json(path, validate)
    what = f"{path.name} was damaged" if raw is not None else f"{path.name} was missing after it had been damaged"
    for cand in _backups(path):
        try:
            good = cand.read_bytes()
            data = parse_json(good)
            if validate is not None and not validate(data):
                continue
        except (OSError, ValueError):
            continue
        if look:
            return data, f"{what}. Its backup {cand.name} is being used; the files stay as they are until something is saved."
        real = _real(path)
        try:
            tmp = _tmp_with(real, good, None)
        except OSError as e:
            return data, f"{what}. Its backup {cand.name} is being used for now (could not be restored: {e.strerror or e})."
        try:
            kept = ""
            if raw is not None and read_bytes(path) == raw:
                aside = _set_aside(path, raw)
                if aside is None:
                    raise OSError(errno.EIO, "the damaged file could not be set aside")
                kept = f" The damaged copy is kept as {aside.name}, and"
            if not _put_back(tmp, real, path, raw):          # a program without the lock was faster
                tmp.unlink()
                if _again:
                    return read_json(path, validate, _again=_again - 1)
                raise OSError(errno.EBUSY, "another program keeps changing it")
        except OSError as e:
            with contextlib.suppress(OSError):
                tmp.unlink()
            return data, f"{what}. Its backup {cand.name} is being used for now (could not be restored: {e.strerror or e})."
        with contextlib.suppress(OSError):
            st = os.stat(cand)
            os.utime(cand, ns=(st.st_atime_ns, st.st_mtime_ns))  # brought back: see undone
        return data, f"{what}.{kept or ' Now'} your last good backup ({cand.name}) was restored."
    if raw is None:
        return None, ""
    if look:
        return None, f"{path.name} was damaged and no backup was found. It is set aside, not thrown away, when something is saved."
    if _again and _bytes_or(path, raw) != raw:
        return read_json(path, validate, _again=_again - 1)
    aside = quarantine(path)
    where = aside.name if aside else "(could not be moved)"
    return None, f"{path.name} was damaged. The damaged copy is kept as {where}; no backup was found, so it starts empty."


def _put_back(tmp: Path, real: Path, path: Path, raw: bytes | None) -> bool:
    """The backup in tmp goes into the place of the file, if that still holds `raw` (None: if there still is no file).
    Into an empty place with os.link, which never replaces anything."""
    if raw is None:
        try:
            os.link(tmp, real)
            tmp.unlink()
            return True
        except FileExistsError:
            return False
        except OSError:
            pass                                     # a drive without second names (FAT): look, then rename
    if _bytes_or(path, b"") != raw or raw is None and os.path.lexists(path):
        return False
    os.replace(tmp, real)
    return True


def _bytes_or(path: Path, default: bytes) -> bytes | None:
    try:
        return read_bytes(path)
    except OSError:
        return default


def keep_copy(path: Path) -> str:
    """For a file that reads well but holds entries nobody can use (a number where an event belongs): the next save
    would drop them, so a copy of the file as it is goes to `<name>.kept-<date>`, once. -> the note to show. When no
    copy can be made, saves are refused as for a file that can not be read."""
    path = Path(path)
    try:
        raw = read_bytes(path)
        if raw is None:
            return ""
        for p in beside(path, "kept"):
            if p.is_file() and p.stat().st_size == len(raw) and p.read_bytes() == raw:
                return _kept_text(path, p)
        dst = _free_name(path, "kept")
        why = _copy_to(dst, raw, os.stat(path).st_mode & 0o777)
        if why:
            raise OSError(errno.EIO, why)
        return _kept_text(path, dst)
    except OSError as e:
        _UNREAD[str(path)] = f"it has entries that can not be used, and no copy of it could be kept: {e.strerror or e}"
        return f"{_shown(path)} has entries that can not be used, and no copy of it could be kept ({e.strerror or e}). Nothing is saved to it."


def _kept_text(path: Path, copy: Path) -> str:
    return (f"{path.name} had entries that can not be used. The rest works as before, and a copy of the whole file "
            f"is kept as {copy.name} (in {_shown(copy.parent)}).")


def _real(path: Path) -> Path:
    """The file a link leads to: a save goes there, and the link stays one."""
    return Path(os.path.realpath(path)) if path.is_symlink() and path.exists() else path


def _tmp_with(real: Path, blob: bytes, mode: int | None) -> Path:
    """blob on the disk beside `real`, under a name of this program's own. The file has the asked mode from its first
    byte, else that of the file it will replace. OSError: nothing is left behind."""
    if mode is None:
        with contextlib.suppress(OSError):
            mode = os.stat(real).st_mode & 0o777
    tmp = real.with_name(f".{_stem(real.name)}.tmp{os.getpid()}-{threading.get_native_id()}")
    try:
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o666 if mode is None else mode)
        with os.fdopen(fd, "wb") as fh:
            if mode is not None:
                os.fchmod(fh.fileno(), mode)
            fh.write(blob)
            fh.flush()
            os.fsync(fh.fileno())
    except OSError:
        with contextlib.suppress(OSError):
            tmp.unlink()
        raise
    return tmp


def leftovers(path: Path) -> list[Path]:
    """What a save that was ended half way left beside the file (and beside the one a link leads to). A save under way
    has such a file too, so only under the lock."""
    return [p for f in {Path(path), Path(os.path.realpath(path))} for p in f.parent.glob(f".{glob.escape(_stem(f.name))}.tmp*")]


def write_bytes(path: Path, blob: bytes, keep_bak: bool = True, check_json: bool = False, mode: int | None = None,
                validate=None) -> str:
    """Atomic write. Returns "" on success, or a plain-words error.

    Refused when the file that is there can not be read, or could not be when this program last looked. With check_json
    a file with damaged content is set aside first, as read_json does, and so is one `validate` rejects.
    mode: 0o600 for what only this person may read (the backup too); without it the file keeps the mode it has.
    Under the lock, so no program that looks at the file meanwhile puts an older backup over it."""
    path = Path(path)
    with locked(path):
        return _write_bytes(path, blob, keep_bak, check_json, mode, validate)


def _write_bytes(path: Path, blob: bytes, keep_bak: bool, check_json: bool, mode: int | None, validate) -> str:
    try:
        old = read_bytes(path)
        why = _UNREAD.get(str(path), "")
    except OSError as e:
        old, why = None, str(e.strerror or e)
    if why:
        return f"could not save {path.name}: {_shown(path)} can not be read ({why}), so it was left as it is"
    tmp = None
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        real = _real(path)
        tmp = _tmp_with(real, blob, mode)
        ok = old is not None
        if ok and check_json:
            try:
                data = parse_json(old)
                ok = validate is None or bool(validate(data))
            except ValueError:
                ok = False
            if not ok:                  # never replace a good .bak with a bad file, and never lose the bad one
                if _set_aside(path, old) is None:
                    raise OSError(errno.EIO, "the damaged file that is there could not be set aside") from None
        bak = path.with_name(path.name + ".bak")
        if check_json and undone(path) and os.path.lexists(bak):
            _second_name(bak, _free_name(path, "bak"))     # from before the damage, and not brought back: it stays
        if ok and keep_bak:
            with contextlib.suppress(OSError):             # beside it first: a full disk leaves the old .bak whole
                st = os.stat(path)
                new = _tmp_with(bak, old, st.st_mode & 0o777 if mode is None else mode)
                try:
                    os.utime(new, ns=(st.st_atime_ns, st.st_mtime_ns))
                    os.rename(new, bak)
                except OSError:
                    new.unlink()
        os.replace(tmp, real)
        return ""
    except OSError as e:
        if tmp is not None:
            with contextlib.suppress(OSError):
                tmp.unlink()
        return f"could not save {path.name}: {e.strerror or e}"


@contextlib.contextmanager
def locked(path: Path, secs: float = 10.0):
    """Around read, change and save: a second program that changes the same file waits its turn, so neither change is
    lost. The lock is on the folder and leaves no file. After `secs`, or where locks do not work, it goes on without
    (every save is whole either way). Inside another `locked` of the same folder it does nothing more."""
    folder = os.path.realpath(Path(path).parent)
    held = _HELD.__dict__.setdefault("folders", set())
    if folder in held:
        yield
        return
    fd = None
    try:
        os.makedirs(folder, exist_ok=True)
        fd = os.open(folder, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)
        end = time.monotonic() + secs
        while True:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() > end:
                    break
                time.sleep(0.02)
    except OSError:
        pass
    held.add(folder)
    try:
        yield
    finally:
        held.discard(folder)
        if fd is not None:
            os.close(fd)


def _holds(path: Path) -> bool:
    return os.path.realpath(Path(path).parent) in getattr(_HELD, "folders", ())


def write_json(path: Path, data, keep_bak: bool = True, indent=None, mode: int | None = None, validate=None) -> str:
    if _too_deep(data):
        return f"could not save {Path(path).name}: it is nested too deep"
    blob = (json.dumps(data, indent=indent) + ("\n" if indent else "")).encode("utf-8")
    return write_bytes(path, blob, keep_bak=keep_bak, check_json=True, mode=mode, validate=validate)


def write_text(path: Path, text: str, keep_bak: bool = True) -> str:
    return write_bytes(path, text.encode("utf-8"), keep_bak=keep_bak)


# ── notices: tell the person once ────────────────────────────────────────
def _ack_path() -> Path:
    base = os.environ.get("XDG_STATE_HOME")
    root = Path(base) if base else Path.home() / ".local" / "state"
    return root / "nyxus" / "data-notices-acked.json"


def _acked() -> set:
    """The notices already seen. A damaged list only means a notice is shown once more."""
    try:
        seen = parse_json(_ack_path().read_bytes())
    except (OSError, ValueError):
        return set()
    return {x for x in seen if isinstance(x, str)} if isinstance(seen, list) else set()


def pending_notices(files: list[Path]) -> list[dict]:
    """What the person has not yet acknowledged about these stores: [{file, text}]. The set-aside
    `<name>.corrupt-*` and the kept `<name>.kept-*` files next to each, and a store that can not be read
    (said again the next day, for as long as that lasts)."""
    acked = _acked()
    out = []
    for f in files:
        f = Path(f)
        why = unreadable(f)
        today = f"{f}.unreadable-{time.strftime('%Y-%m-%d')}"
        if why and today not in acked:
            out.append({"file": today, "text": why})
        for p in beside(f, "corrupt"):
            if str(p) not in acked:
                out.append({
                    "file": str(p),
                    "text": f"{f.name} was damaged, so Nyxus set it aside as {p.name} "
                            f"(in {p.parent}) and carried on from the newest good backup if there was one. "
                            f"Nothing was thrown away."})
        for p in beside(f, "kept"):
            if str(p) not in acked:
                out.append({"file": str(p), "text": _kept_text(f, p)})
    return out


def ack_notices(paths: list[str]) -> str:
    """-> "" or why the list of seen notices could not be saved (they are shown again then)."""
    acked = _acked()
    acked.update(paths)
    return write_json(_ack_path(), sorted(acked), keep_bak=False)


def tell(app: str, text: str) -> None:
    """Show it as a notification: for a save nobody waits for, whose answer no window reads. The same sentence at
    most every ten minutes. Never raises."""
    last = _ack_path().with_name("data-told.json")
    now = time.time()
    try:
        old = parse_json(last.read_bytes())
        told = {k: v for k, v in old.items() if isinstance(v, (int, float)) and 0 <= now - v < 600}
    except (OSError, ValueError, AttributeError):
        told = {}
    if text in told:
        return
    told[text] = now
    write_json(last, told, keep_bak=False)           # not saved: then it is shown once more
    try:
        subprocess.Popen(["notify-send", "-a", app, "-u", "critical", app, text[:1].upper() + text[1:]], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        pass                                         # no notify-send here; the answer on stdout says it too


# ── one shared error log (clean-build P3a, 2026-12-02) ───────────────────
# A failure we choose not to show must still leave a trace. `log_exc(where)` appends one line to
# ~/.local/state/nyxus/errors.log (0600, rotated at 256 KB to errors.log.1). It never raises.
_LOG_MAX = 256 * 1024


def error_log_path() -> Path:
    base = os.environ.get("XDG_STATE_HOME")
    root = Path(base) if base else Path.home() / ".local" / "state"
    return root / "nyxus" / "errors.log"


def log_exc(where: str, exc: BaseException | None = None) -> str:
    """Record the exception being handled (or `exc`) and return its short plain text, so a caller
    can both log and show the reason: `except OSError as e: why = log_exc("files undo")`."""
    if exc is None:
        exc = sys.exc_info()[1]
    why = f"{type(exc).__name__}: {exc}" if exc is not None else "unknown error"
    try:
        p = error_log_path()
        p.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        try:
            if p.stat().st_size > _LOG_MAX:
                os.replace(p, p.with_name(p.name + ".1"))
        except OSError:
            pass
        line = f"{time.strftime('%Y-%m-%d %H:%M:%S')} [{os.path.basename(sys.argv[0] or 'py')}] {where}: {why}".replace("\n", " ")
        fd = os.open(p, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
        try:
            os.write(fd, (line + "\n").encode("utf-8", "replace"))
        finally:
            os.close(fd)
    except Exception:       # the logger itself must never be the failure
        pass
    return why


# ── for a window that keeps a file itself (SafeFile.qml) ─────────────────
def _window(op: str, path: Path, ask: dict) -> dict:
    """why: can the file be read, and if not, why.
    look: what a JSON file holds when the window could not use it, without touching anything.
    save: ask = {text, json, loaded, dropped}. `loaded` false: the window has not seen what is in the file, so it is
    not written over; the answer brings the text instead. `dropped`: the window left entries out, so a copy is kept."""
    if op == "why":
        try:
            read_bytes(path)
        except OSError as e:
            return {"ok": False, "why": str(e.strerror or e)}
        return {"ok": True}
    if op == "look":
        data, note = read_json(path, look=True, validate=lambda d: isinstance(d, dict))
        return {"ok": str(path) not in _UNREAD, "why": _UNREAD.get(str(path), ""), "note": note,
                "text": "" if data is None else json.dumps(data)}
    is_json, note = ask.get("json") is True, ""
    shape = (lambda d: isinstance(d, dict)) if is_json else None
    with locked(path):
        try:
            raw = read_bytes(path)
        except OSError as e:
            return {"ok": False, "unread": True, "file": _shown(path), "why": str(e.strerror or e)}
        if raw is not None and is_json:
            try:
                if not shape(parse_json(raw)):
                    raise ValueError("not an object")
                note = keep_copy(path) if ask.get("dropped") is True else ""
            except ValueError:
                if ask.get("loaded") is not True:
                    data, note = read_json(path, validate=shape)
                    raw = None if data is None else json.dumps(data).encode()
                else:
                    note = f"{path.name} was damaged. The damaged copy is kept beside it, and what was on the screen is saved."
        elif raw is not None:
            try:
                raw.decode("utf-8")
            except UnicodeDecodeError:
                note = keep_copy(path)
        if raw is not None and ask.get("loaded") is not True:
            return {"ok": False, "changed": True, "text": raw.decode("utf-8", "replace"), "note": note}
        err = write_bytes(path, str(ask.get("text", "")).encode("utf-8", "replace"), keep_bak=is_json, check_json=is_json, validate=shape)
    return {"ok": not err, "why": err, "note": note}


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("why", "look", "save"):
        sys.exit("usage: nyxus_safe.py why|look|save FILE   (save: the request as JSON on stdin)")
    json.dump(_window(sys.argv[1], Path(sys.argv[2]), json.loads(sys.stdin.read()) if sys.argv[1] == "save" else {}), sys.stdout)
