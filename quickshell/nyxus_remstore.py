#!/usr/bin/env python3
"""Shared access to the Reminders store file for the Nyxus shell helpers.

The store is ~/.local/state/nyxus/reminders.json (or $XDG_STATE_HOME/nyxus),
the same file Reminders.qml owns. clock-io.py and calendar-io.py use this
module only for the one-time migrations; the running shell remains the
normal writer.

Everything resolves $HOME / $XDG_STATE_HOME at CALL time, never at import,
so the helpers work unchanged whether HOME is /home/cosmic or /home/gowski
(and under a scratch HOME in tests).
"""
from __future__ import annotations

import contextlib
import fcntl
import json
import os
import shutil
from pathlib import Path

BACKUP_TAG = "bak-apps23"


def state_dir() -> Path:
    base = os.environ.get("XDG_STATE_HOME")
    root = Path(base) if base else Path.home() / ".local" / "state"
    return root / "nyxus"


def store_path() -> Path:
    return state_dir() / "reminders.json"


@contextlib.contextmanager
def locked():
    """Serialise read-modify-write between the helper processes."""
    d = state_dir()
    d.mkdir(parents=True, exist_ok=True)
    with open(d / ".reminders.lock", "w") as fh:
        fcntl.flock(fh, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(fh, fcntl.LOCK_UN)


def load() -> list:
    """Items list. Missing file -> []. A corrupt file raises ValueError so
    callers never overwrite something they could not read."""
    p = store_path()
    try:
        raw = json.loads(p.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return []
    except (OSError, json.JSONDecodeError) as e:
        raise ValueError(f"{p} unreadable: {e}") from e
    return raw if isinstance(raw, list) else []


def save(items: list) -> None:
    p = store_path()
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_name(".reminders.tmp")
    tmp.write_text(json.dumps(items), encoding="utf-8")
    os.replace(tmp, p)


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
    shutil.copy2(path, dst)
    return dst
