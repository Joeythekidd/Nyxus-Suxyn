#!/usr/bin/env python3
"""The one place that loads, saves and recovers the Reminders store.

~/.local/state/nyxus/reminders.json (or $XDG_STATE_HOME/nyxus). Reminders.qml keeps the list in memory and rings
from there; it hands every change to `sync` here and never looks at the file itself (T-0148). clock-io.py and
calendar-io.py use load() and save() for their one-time migrations.

The rules are those of nyxus_safe: a file that can not be READ is left as it is and nothing is saved to it until it
can be; a DAMAGED one is set aside as reminders.json.corrupt-<date>; one with entries nobody can use is copied to
reminders.json.kept-<date> before they are left out; every save is atomic and keeps the last good file as .bak.

A repair can be stopped anywhere (the time limit, a kill, a power cut, a full disk). So the damaged file gets its second
name first and stays where it is, and then ONE rename puts the right list in its place: until then the next look finds
the same damage and starts again, after it all is done. That it was damaged is noted on the disk (_flag) before the
rename, until the person was told.

Everything resolves $HOME / $XDG_STATE_HOME at CALL time, never at import,
so the helpers work unchanged whether HOME is /home/<one user> or /home/<another>
(and under a scratch HOME in tests).
"""
from __future__ import annotations

import collections
import contextlib
import fcntl
import hashlib
import json
import os
import shutil
import signal
import sys
import time
from pathlib import Path

import nyxus_safe as _safe

BACKUP_TAG = "bak-apps23"


def state_dir() -> Path:
    base = os.environ.get("XDG_STATE_HOME")
    root = Path(base) if base else Path.home() / ".local" / "state"
    return root / "nyxus"


def store_path() -> Path:
    return state_dir() / "reminders.json"


@contextlib.contextmanager
def locked():
    """Serialise read-modify-write between the helper processes. In a folder nothing can be written to there is no
    lock, and no save gets through either."""
    fh = None
    try:
        d = state_dir()
        d.mkdir(parents=True, exist_ok=True)
        fh = open(d / ".reminders.lock", "w")
        fcntl.flock(fh, fcntl.LOCK_EX)
    except OSError:
        pass
    try:
        yield
    finally:
        if fh:
            fh.close()


# ── opening a file by the rules (clock-io.py uses it for clock.json too) ──
def copies(path: Path, kind: str) -> set[Path]:
    """The files set aside ("corrupt") or copied ("kept") next to it."""
    return set(path.parent.glob(f"{path.name}.{kind}-*"))


def good_backup(path: Path, ok):
    """-> (the backup file, what is in it) of the newest good one, or (None, None)."""
    for cand in _safe._backups(path):
        try:
            data = _safe.parse_json(_safe.read_bytes(cand) or b"")
        except (OSError, ValueError):
            continue
        if ok(data):
            return cand, data
    return None, None


def _copy(src: Path, dst: Path) -> None:
    """Whole or not at all."""
    tmp = dst.with_name(f".{dst.name}.tmp{os.getpid()}")
    try:
        shutil.copy2(src, tmp)
        os.replace(tmp, dst)
    finally:
        tmp.unlink(missing_ok=True)


def _same(path: Path, kind: str, raw: bytes, mtime=None):
    """The copy that was already made of this very file, or None."""
    for p in sorted(copies(path, kind)):
        with contextlib.suppress(OSError):
            st = p.stat()
            if st.st_size == len(raw) and mtime in (None, st.st_mtime_ns) and p.read_bytes() == raw:
                return p
    return None


def set_aside(path: Path, raw: bytes):
    """A second name for the damaged file, <name>.corrupt-<date>; it also stays where it is until something good takes
    its place. A name needs no space on a full disk, and it is there whole or not at all. -> the copy, None: impossible."""
    real = os.path.realpath(path)
    try:
        dst = _same(path, "corrupt", raw, os.stat(real).st_mtime_ns)
        if dst:                                     # a repair that was stopped had come this far
            return dst
        base = path.with_name(f"{path.name}.corrupt-{time.strftime('%Y-%m-%d')}")
        dst, n = base, 1
        while os.path.lexists(dst):
            n += 1
            dst = base.with_name(f"{base.name}-{n}")
        try:
            os.link(real, dst)
        except OSError:                             # another drive, or one that knows no second names
            _copy(Path(real), dst)
        return dst
    except OSError:
        return None


#: data: what is in the file, or in its backup when `owed`; None: nothing. why: nothing may be saved to it now.
#: damaged: it is, and `aside` is its copy. owed: the file is damaged or gone after damage, and waits for a write()
#: with keep_bak=False. backup: the file `data` came from then.
Found = collections.namedtuple("Found", "data why damaged aside owed backup", defaults=(None, "", False, None, False, None))


def look(path: Path, ok) -> Found:
    """Under the lock of that file. Never writes to it: the caller does, once, with everything that has to be in it."""
    for f in {path, Path(os.path.realpath(path))}:
        for tmp in f.parent.glob(f".{f.name}*.tmp[0-9]*"):     # left by a helper that was killed
            with contextlib.suppress(OSError):
                tmp.unlink()
    try:
        raw = _safe.read_bytes(path)
    except OSError as e:
        return Found(why=str(e.strerror or e))
    if raw is None:
        old = sorted(copies(path, "corrupt"), key=lambda p: p.lstat().st_mtime_ns)
        cand, data = good_backup(path, ok) if old else (None, None)     # next to a set-aside one it is no first run
        return Found(data, aside=old[-1], owed=True, backup=cand) if cand else Found()
    with contextlib.suppress(ValueError):
        data = _safe.parse_json(raw)
        if ok(data):
            return Found(data)
    aside = set_aside(path, raw)
    cand, data = good_backup(path, ok)
    if aside is None:
        return Found(data, "it is damaged and could not be set aside", True, backup=cand)
    return Found(data, "", True, aside, True, cand)


def write(path: Path, data, keep_bak: bool = True, indent=None) -> str:
    """nyxus_safe.write_json, for a file that may be a link: it stays one, and what it points to is written. -> "" or why not."""
    real = Path(os.path.realpath(path)) if path.is_symlink() else path
    try:
        if real == path:
            return _safe.write_json(path, data, keep_bak=keep_bak, indent=indent)
        why = _safe.unreadable(path)
        if why:
            return why
        if keep_bak:
            with contextlib.suppress(OSError):
                _copy(real, path.with_name(path.name + ".bak"))         # next to the link, where it is looked for
        return _safe.write_bytes(real, (json.dumps(data, indent=indent) + ("\n" if indent else "")).encode("utf-8"), keep_bak=False)    # what was damaged is set aside already
    except BaseException:                           # Late: the half written file goes
        for half in real.parent.glob(f".*.tmp{os.getpid()}-*"):
            with contextlib.suppress(OSError):
                half.unlink()
        raise


# ── what the person was not told yet: an empty file per copy, so a stop or a power cut keeps it in mind ──
def _flag(copy: Path) -> Path:
    return copy.with_name(f".{copy.name}.untold")


def _untold(path: Path) -> list[str]:
    """The names of the copies the person has not heard of."""
    return sorted(p.name[1:-len(".untold")] for p in path.parent.glob(f".{path.name}.*.untold"))


def _keep(path: Path, told=()) -> str:
    """A copy of a file with entries nobody can use, to be told of by the next answer of sync(). -> "" or why there is none."""
    _safe.keep_copy(path)
    why = _safe._UNREAD.get(str(path), "")
    copy = None if why else _same(path, "kept", _safe.read_bytes(path) or b"")
    if copy and copy.name not in told:
        with contextlib.suppress(OSError):
            _flag(copy).touch()
    return why


def _said(path: Path, names) -> None:
    for n in names:
        with contextlib.suppress(OSError):
            if n in _untold(path):
                _flag(path.with_name(n)).unlink()


# ── what an entry is ──
def _number(v) -> bool:
    """A number JavaScript can use as one, no further out than its last date."""
    return isinstance(v, (int, float)) and not isinstance(v, bool) and abs(v) <= 8.64e15


FIELDS = {"id": str, "ts": _number, "text": str, "done": bool, "kind": str, "recur": str, "lastFired": _number, "days": list, "sound": str,
          "snoozeTs": _number, "created": _number, "since": _number, "ref": str, "dur": _number, "left": _number}


def is_list(data) -> bool:
    return isinstance(data, list)


def clean(items) -> tuple[list, bool]:
    """-> (the entries that can be used, every field of the right kind; True when anything had to be left out)."""
    out, ids, odd = [], {}, False
    for raw in items if isinstance(items, list) else []:
        if not isinstance(raw, dict) or not _number(raw.get("ts")) or not isinstance(raw.get("text"), str):
            odd = True
            continue
        it = {}
        for k, v in raw.items():
            kind = FIELDS.get(k)
            if k == "id" and _number(v):
                v = str(v)
            elif k == "done" and _number(v):
                v = bool(v)
            elif k == "days" and isinstance(v, list):
                was, v = v, [int(d) for d in v if _number(d) and d in range(7)]
                odd = odd or len(v) != len(was)
            if v is None and kind:
                continue
            if kind is None or (isinstance(v, kind) if isinstance(kind, type) else kind(v)):
                it[k] = v                           # a field this version does not know stays in the file
            else:
                odd = True
        if not it.get("id"):                        # the same one with every look, until it is saved
            it["id"] = "r-" + hashlib.sha1(json.dumps(it, sort_keys=True).encode()).hexdigest()[:12]
        first, n = it["id"], 1
        if ids.get(first) == it:
            continue                                # twice the same: once is enough
        while it["id"] in ids:
            n += 1
            it["id"] = f"{first}~{n}"
        ids[it["id"]] = it
        out.append(it)
    return out, odd


def load() -> list:
    """Items list, for the migrations. Missing file -> []. A file that can not be read, is damaged, holds no list, or
    is set aside with its backup not put back yet raises ValueError so callers never overwrite something they could
    not read. Entries that can not be used are left out, after a copy of the file was kept."""
    p = store_path()
    try:
        raw = _safe.read_bytes(p)
        items = [] if raw is None else _safe.parse_json(raw)
    except (OSError, ValueError) as e:
        raise ValueError(f"{p} unreadable: {e}") from e
    if not isinstance(items, list):
        raise ValueError(f"{p} unreadable: it holds no list of reminders")
    if raw is None and copies(p, "corrupt") and good_backup(p, is_list)[0]:
        raise ValueError(f"{p} was damaged and set aside, and its backup is not put back yet")
    items, odd = clean(items)
    if odd:
        if _keep(p):
            raise ValueError(_safe.unreadable(p))
    return items


def save(items: list) -> None:
    """Atomic save that keeps the previous copy as reminders.json.bak. Raises
    OSError (never swallowed) if the write fails."""
    err = write(store_path(), items)
    if err:
        raise OSError(err)


# ── the shell's only way to the file ──
#: What is known while a sync runs: the answer when it is stopped by the time limit.
_sofar: dict = {}


def _newer(backup, stamps) -> bool:
    """Is it a version the shell never saw, made after the one it knows? (Others saved twice since. A backup keeps the
    time of the file it was made from.)"""
    try:
        at = backup.stat().st_mtime_ns
        return str(at) not in stamps and at > int(stamps[0])
    except (AttributeError, IndexError, TypeError, ValueError, OSError):
        return False


def _stamps(path: Path) -> list[str]:
    """The versions of the file and of its backup, as _newer() wants them."""
    out = []
    for p in (path, path.with_name(path.name + ".bak")):
        with contextlib.suppress(OSError):
            out.append(str(p.stat().st_mtime_ns))
    return out


def sync(ask: dict) -> dict:
    """What is in the file, with what was changed in the shell put on top of it and saved.

    ask: items    the whole list the shell holds
         changed  ids of those made or changed since it last knew what is in the file; gone: ids removed since
         held     it has known what is in the file: its list is a good one, should the file turn out damaged
         stamps   as it got them with the last answer
         told     the copies the person was told of since (without it, an answer counts as told); quiet: not the shell
                  that rings, so it tells nothing and leaves a damaged file to that one
         early    a line with the note comes before the file is written, in case this ends half way
    ->   ok, items (what is in the file now), stamps, or missing (no file, and nothing to put in one);
         note, kept, tell: what to tell, and the copies it is about;
         not ok: why, unread (the file can not be read; else the save failed), whole (the list in use is not in the file)"""
    path, held, told = store_path(), bool(ask.get("held")), {str(n) for n in ask.get("told") or []}
    mine = {i["id"]: i for i in clean(ask.get("items"))[0]}
    changed, gone = ({str(i) for i in ask.get(k) or []} for k in ("changed", "gone"))

    def answer(done: str, wait: str, **more) -> dict:
        """`done`, `wait`: what became of the damaged file, when this one is ok and when it is not."""
        names = [] if ask.get("quiet") else [n for n in _untold(path) if n not in told]
        text = []
        for n in names:
            if found.owed and n == found.aside.name:
                text.append(f"{path.name} was damaged. The damaged copy is kept as {n}{done if more.get('ok') else wait}")
            elif n.startswith(path.name + ".corrupt-"):
                text.append(f"{path.name} was damaged. " + (f"The damaged copy is kept as {n}." if found.owed or found.why else f"It is repaired, and the damaged copy is kept as {n}."))
            else:
                text.append(_safe._kept_text(path, path.with_name(n)))
        res = {"note": " ".join(text), "kept": bool(names) and not any(".corrupt-" in n for n in names), **more}
        return dict(res, tell=names) if names else res

    with locked():
        found = look(path, is_list)
        if ask.get("quiet") and found.owed:         # the lock screen, an app: the shell that rings may hold a newer list
            return {"note": "", "kept": False, "ok": False, "unread": True, "whole": False, "why": "it is damaged, and the shell has not repaired it yet"}
        lost = held and (found.damaged or (found.data is None or found.owed) and not found.why)      # damaged or gone
        mine_wins = lost and not (found.owed and _newer(found.backup, ask.get("stamps")))
        if mine_wins:
            done, wait = ", and the list that was in use is saved again.", ". The list that is in use takes its place as soon as it can be saved."
        elif found.backup:
            done, wait = f", and your last good backup ({found.backup.name}) was restored.", f". Your last good backup ({found.backup.name}) takes its place as soon as it can be saved."
        else:
            done, wait = "; no backup was found, so it starts empty.", "; no backup was found."
        _said(path, told)
        if found.owed and (found.damaged or not held) and found.aside.name not in told:
            with contextlib.suppress(OSError):
                _flag(found.aside).touch()
        if found.why:
            return answer(done, wait, ok=False, unread=True, whole=lost, why=found.why)
        there, odd = clean(found.data)
        odd = odd and not found.owed
        if odd:
            why = _keep(path, told)
            if why:
                return answer(done, wait, ok=False, unread=True, whole=False, why=why)
        if found.data is None and not found.owed and not mine:
            return answer(done, wait, ok=True, missing=True)
        _sofar.update(answer(done, wait))
        if ask.get("early") and _sofar.get("tell"):
            os.write(1, (json.dumps(dict(_sofar, ok=False)) + "\n").encode())
        if mine_wins:
            new = list(mine.values())
        else:
            if held and odd:                        # what is missing may be what was broken: nothing counts as removed elsewhere
                changed = set(mine)
            new = [dict({k: v for k, v in i.items() if k not in FIELDS}, **mine[i["id"]]) if i["id"] in changed and i["id"] in mine else i
                   for i in there if i["id"] not in gone]
            have = {i["id"] for i in there}
            new += [i for k, i in mine.items() if k in changed and k not in have]
        if lost or found.owed or odd or changed or gone:
            now = int(time.time() * 1000)           # no `since`: stored before 2026-12-22, see Reminders._missed
            new = [i if i.get("since") else dict(i, since=mine.get(i["id"], {}).get("since") or now) for i in new]
            err = write(path, new, keep_bak=not found.owed)
            if err and found.owed and not held:
                return answer(done, wait, ok=False, unread=True, whole=False, why=f"it was damaged, and what takes its place could not be saved: {err}")
            if err:
                return answer(done, wait, ok=False, unread=False, whole=lost, why=err)
        return answer(done, wait, ok=True, items=[{k: v for k, v in i.items() if k in FIELDS} for i in new], stamps=_stamps(path))


class Late(BaseException):
    """The time is up. No Exception, so that nothing on the way takes it for a read error and goes on."""


def main() -> None:
    def late(*_):
        raise Late
    signal.signal(signal.SIGALRM, late)
    signal.alarm(int(os.environ.get("NYXUS_REM_SECS") or 10))
    ask = {}
    _sofar.update(note="", kept=False)
    try:
        ask = json.loads(sys.stdin.buffer.read().decode("utf-8", "replace"))
        res = sync(ask)
        signal.alarm(0)
    except Late:
        res = dict(_sofar, ok=False, unread=True, why="the disk did not answer in time")
    except OSError as e:
        res = dict(_sofar, ok=False, unread=True, why=str(e.strerror or e))
    signal.alarm(0)
    sys.stdout.write(json.dumps(res) + "\n")
    sys.stdout.flush()
    if "told" not in ask:
        _said(store_path(), res.get("tell", []))


def backup_once(path: Path, tag: str = BACKUP_TAG):
    """Copy `path` to `<path>.<tag>` if it exists and no such backup is there
    yet. The FIRST backup is the pre-migration original, so re-running a
    migration never overwrites it. Returns the backup path or None."""
    path = Path(path)
    if not path.exists():
        return None
    dst = path.with_name(path.name + "." + tag)
    if dst.exists():
        return None
    _copy(path, dst)                                # half a copy would never be made again
    return dst


if __name__ == "__main__":
    if sys.argv[1:] == ["sync"]:
        main()
