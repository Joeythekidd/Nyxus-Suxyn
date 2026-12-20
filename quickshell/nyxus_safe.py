#!/usr/bin/env python3
"""nyxus_safe -- the data-safety rules for every Nyxus app that keeps a file.

(fix-apps 2026-11-27, the owner: "nothing is deleted, overwritten or killed without asking".)

 * A file that cannot be read or parsed is NEVER treated as empty and then
   overwritten. It is kept aside as `<name>.corrupt-<date>`, and the newest good
   backup (`<name>.bak`, then older backups) is restored in its place if there is
   one. The caller gets a plain-words note to show to the person.
 * Every save is atomic (unique temp file in the same folder, fsync, rename) and
   first keeps the previous good copy as `<name>.bak`.
 * A failed save is REPORTED (returns an error string), never swallowed.

Pure standard library; safe to import from any helper script.
"""
from __future__ import annotations

import json
import os
import shutil
import sys
import time
from pathlib import Path


def _stamp() -> str:
    return time.strftime("%Y-%m-%d-%H%M%S")


def quarantine(path: Path) -> Path | None:
    """Move an unreadable file aside (never overwrites an earlier quarantine)."""
    path = Path(path)
    if not path.exists():
        return None
    base = path.with_name(f"{path.name}.corrupt-{time.strftime('%Y-%m-%d')}")
    dst, n = base, 1
    while dst.exists():
        n += 1
        dst = base.with_name(f"{base.name}-{n}")
    try:
        os.replace(path, dst)
    except OSError:
        try:
            shutil.copy2(path, dst)
        except OSError:
            return None
    return dst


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


def read_json(path: Path, validate=None):
    """-> (data, note).  data is None when there is nothing usable.

    note is "" normally; when a damaged file was found it says, in plain words,
    what was kept and what was restored. `validate(data) -> bool` may reject a
    parsed value (for example "must be a list")."""
    path = Path(path)
    try:
        raw = path.read_text(encoding="utf-8")
    except FileNotFoundError:
        return None, ""
    except OSError as e:
        return None, f"{path.name} could not be read ({e.strerror or e}). Nothing was changed."
    try:
        data = json.loads(raw)
        if validate is None or validate(data):
            return data, ""
        raise ValueError("unexpected content")
    except (ValueError, json.JSONDecodeError):
        pass
    aside = quarantine(path)
    where = aside.name if aside else "(could not be moved)"
    for cand in _backups(path):
        try:
            data = json.loads(cand.read_text(encoding="utf-8"))
            if validate is not None and not validate(data):
                continue
        except (OSError, ValueError):
            continue
        err = write_json(path, data, keep_bak=False)
        if err:
            return data, f"{path.name} was damaged and kept as {where}. Its backup {cand.name} is being used for now (could not be restored: {err})."
        return data, f"{path.name} was damaged. The damaged copy is kept as {where}, and your last good backup ({cand.name}) was restored."
    return None, f"{path.name} was damaged. The damaged copy is kept as {where}; no backup was found, so it starts empty."


def write_bytes(path: Path, blob: bytes, keep_bak: bool = True, check_json: bool = False) -> str:
    """Atomic write. Returns "" on success, or a plain-words error."""
    path = Path(path)
    tmp = path.with_name(f".{path.name}.tmp{os.getpid()}")
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        with open(tmp, "wb") as fh:
            fh.write(blob)
            fh.flush()
            os.fsync(fh.fileno())
        if keep_bak and path.exists():
            ok = True
            if check_json:
                try:
                    json.loads(path.read_text(encoding="utf-8"))
                except (OSError, ValueError):
                    ok = False        # never replace a good .bak with a bad file
            if ok:
                try:
                    shutil.copy2(path, path.with_name(path.name + ".bak"))
                except OSError:
                    pass
        os.replace(tmp, path)
        return ""
    except OSError as e:
        try:
            tmp.unlink()
        except OSError:
            pass
        return f"could not save {path.name}: {e.strerror or e}"


def write_json(path: Path, data, keep_bak: bool = True, indent=None) -> str:
    blob = (json.dumps(data, indent=indent) + ("\n" if indent else "")).encode("utf-8")
    return write_bytes(path, blob, keep_bak=keep_bak, check_json=True)


def write_text(path: Path, text: str, keep_bak: bool = True) -> str:
    return write_bytes(path, text.encode("utf-8"), keep_bak=keep_bak)


# ── notices: tell the person once ────────────────────────────────────────
def _ack_path() -> Path:
    base = os.environ.get("XDG_STATE_HOME")
    root = Path(base) if base else Path.home() / ".local" / "state"
    return root / "nyxus" / "data-notices-acked.json"


def pending_notices(files: list[Path]) -> list[dict]:
    """Quarantined `<name>.corrupt-*` files next to each store that the person has
    not yet acknowledged: [{file, text}]."""
    try:
        acked = set(json.loads(_ack_path().read_text(encoding="utf-8")))
    except (OSError, ValueError):
        acked = set()
    out = []
    for f in files:
        f = Path(f)
        for p in sorted(f.parent.glob(f.name + ".corrupt-*")):
            if str(p) not in acked:
                out.append({
                    "file": str(p),
                    "text": f"{f.name} was damaged, so Nyxus set it aside as {p.name} "
                            f"(in {p.parent}) and carried on from the newest good backup if there was one. "
                            f"Nothing was thrown away."})
    return out


def ack_notices(paths: list[str]) -> None:
    try:
        acked = set(json.loads(_ack_path().read_text(encoding="utf-8")))
    except (OSError, ValueError):
        acked = set()
    acked.update(paths)
    write_json(_ack_path(), sorted(acked), keep_bak=False)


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
