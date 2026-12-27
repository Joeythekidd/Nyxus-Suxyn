#!/usr/bin/env python3
"""snapshots-io.py — the restore-point browser and "Undo last update" reader behind Settings > Recovery and
Settings > Updates (bak-restore-ui, upd-rollback). Never root; every verb prints ONE JSON object.

    list                         every restore point of the system (root) and home configs, newest first, with
                                 its kind (hourly, daily, update, before an update, made by you, before a change),
                                 whether this account may open it, and "yesterday's" pair
    ls CONFIG NUM REL            one folder inside a restore point: name, type, size, modified, and how it compares
                                 with the same place on the computer now (same, changed, gone, new)
    info CONFIG NUM REL          one item: total size and file count (capped), now-state, where it would go back,
                                 and the free space there
    restore CONFIG NUM REL MODE [DEST]
                                 copy one file or folder out of a restore point (MODE keep-both | replace |
                                 to-folder). Home items inside your own home folder, and system items to a folder
                                 of your choice; putting a SYSTEM item back in its place goes through the recovery
                                 helper (root) and is refused here with needs_admin
    restores                     the restores made from here, newest first, with whether each can be undone;
                                 restores that did not finish and still hold a half-made copy (or an item that
                                 could not be moved back) are listed too, with canClean
    restore-clean ID             remove ONLY the half-made copy of one restore that did not finish (asked for by
                                 the person; an item that was moved aside is never touched). sys-ID: note that
                                 the recovery helper removed it
    record-system-failed ID CONFIG NUM REL MODE
                                 note a system restore that did not finish and left a half-made copy with the helper
    restore-undo ID              undo one: the restored copy is moved aside into its journal folder, the item it
                                 replaced is moved back (nothing is ever deleted)
    record-system ID CONFIG NUM REL MODE DEST
                                 note a system restore the helper made (so Undo survives a reload)
    mark-system-undone ID        the helper undid it
    pick-folder [START]          the Files folder picker; the chosen folder, or cancelled
    cache-check NAME=VER...      for each package version: is that exact file still in the package cache, with
                                 its signature beside it (what "put the old versions back" needs)

Safety rules: paths are relative, normalised and walked one component at a time with lstat, so a shortcut
(symlink) inside a restore point can never lead the copy outside it; the copy is written to a ".part" next to
the target first, so a full disk or a crash leaves the current item untouched; a replaced item is MOVED into
the restore's journal folder (~/.local/state/nyxus/restore/ID), never deleted; nothing outside the person's own
home folder (or the folder they chose) is written.
Test hooks (env): NYXUS_SNAP_DIR, NYXUS_SNAP_HOME_DIR, NYXUS_LIVE_ROOT, NYXUS_LIVE_HOME_ROOT,
NYXUS_PKG_CACHE, NYXUS_RESTORE_STATE, NYXUS_NOW (epoch seconds, "today" for yesterday), NYXUS_FREE_BYTES
(pretend free space, for the disk-full proof), NYXUS_FILES_PICK (a stand-in picker result file).
"""
from __future__ import annotations

import errno
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

HOME = Path(os.environ.get("HOME") or str(Path.home()))
SNAP_ROOT = Path(os.environ.get("NYXUS_SNAP_DIR") or "/.snapshots")
SNAP_HOME = Path(os.environ.get("NYXUS_SNAP_HOME_DIR") or "/home/.snapshots")
LIVE_ROOT = Path(os.environ.get("NYXUS_LIVE_ROOT") or "/")
LIVE_HOME_ROOT = Path(os.environ.get("NYXUS_LIVE_HOME_ROOT") or "/home")
PKG_CACHE = Path(os.environ.get("NYXUS_PKG_CACHE") or "/var/cache/pacman/pkg")
STATE = Path(os.environ.get("NYXUS_RESTORE_STATE") or (HOME / ".local" / "state" / "nyxus" / "restore"))

LS_MAX = 5000          # entries listed in one folder
WALK_MAX = 200000      # files counted for a folder's size
WALK_SECONDS = 6.0
MARGIN = 64 * 1024 * 1024
NAME_SAFE = re.compile(r"^[A-Za-z0-9._@+,=:~%#() \-/]{1,1024}$")   # what the root helper accepts


def out(obj) -> int:
    json.dump(obj, sys.stdout)
    sys.stdout.write("\n")
    return 0


def now() -> float:
    v = os.environ.get("NYXUS_NOW", "")
    return float(v) if re.fullmatch(r"\d+(\.\d+)?", v) else time.time()


# ── restore points ───────────────────────────────────────────────────────────────────────────────────

def xml_field(text: str, tag: str) -> str:
    m = re.search(r"<%s>(.*?)</%s>" % (tag, tag), text, re.S)
    if not m:
        return ""
    return (m.group(1).strip().replace("&lt;", "<").replace("&gt;", ">")
            .replace("&quot;", '"').replace("&apos;", "'").replace("&amp;", "&"))


def kind_of(typ: str, desc: str, cleanup: str, local: datetime | None) -> tuple[str, str]:
    """(code, plain words). daily = the timeline point a day keeps (midnight), hourly = the others."""
    d = desc.lower()
    if typ == "post":
        return "update", "Update"
    if typ == "pre":
        return "before-update", "Before an update"
    if "autoupdate" in d or "nyxus-update" in d or "pre-update" in d or d.startswith("pre nyxus"):
        return "before-update", "Before an update"
    if cleanup == "timeline" or d == "timeline":
        if local is not None and local.hour == 0:
            return "daily", "Daily"
        return "hourly", "Hourly"
    if d.startswith("before") or "nyxus-undo" in d or "safety" in d:
        return "before-change", "Before a change"
    return "manual", "Made by you"


def snap_base(config: str) -> Path:
    return SNAP_HOME if config == "home" else SNAP_ROOT


def live_base(config: str) -> Path:
    return LIVE_HOME_ROOT if config == "home" else LIVE_ROOT


def home_rel() -> str:
    """The person's own home folder, relative to the home config's top (e.g. "alex"), or ""."""
    try:
        rel = os.path.relpath(os.path.realpath(HOME), os.path.realpath(LIVE_HOME_ROOT))
    except ValueError:
        return ""
    if rel.startswith("..") or rel in (".", ""):
        return ""
    return rel


def read_points(config: str) -> dict:
    base = snap_base(config)
    try:
        names = os.listdir(base)
    except OSError as e:
        state = "missing" if e.errno == errno.ENOENT else "locked"
        return {"config": config, "access": state, "error": e.strerror or str(e), "points": []}
    pts = []
    for n in names:
        if not n.isdigit() or n == "0":
            continue
        try:
            text = (base / n / "info.xml").read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        raw = xml_field(text, "date")
        local_s, ts, local = raw, 0, None
        try:
            dt = datetime.strptime(raw, "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc)
            local = dt.astimezone()
            local_s = local.strftime("%Y-%m-%d %H:%M")
            ts = int(dt.timestamp())
        except ValueError:
            pass
        typ = xml_field(text, "type") or "single"
        desc = xml_field(text, "description")
        cleanup = xml_field(text, "cleanup")
        code, label = kind_of(typ, desc, cleanup, local)
        pre = xml_field(text, "pre_num")
        snap = base / n / "snapshot"
        pts.append({"config": config, "num": int(n), "type": typ, "date": local_s, "ts": ts,
                    "description": "" if desc == "timeline" else desc, "cleanup": cleanup,
                    "kind": code, "label": label, "pre": int(pre) if pre.isdigit() else 0,
                    "open": os.access(snap, os.R_OK | os.X_OK)})
    pts.sort(key=lambda p: p["num"], reverse=True)
    return {"config": config, "access": "open", "error": "", "points": pts}


def yesterday_pick(points: list) -> dict | None:
    """The newest point taken yesterday (local time); else the newest one before today."""
    t = datetime.fromtimestamp(now()).astimezone()
    midnight = t.replace(hour=0, minute=0, second=0, microsecond=0)
    y0 = (midnight - timedelta(days=1)).timestamp()
    before = [p for p in points if p["ts"] and p["ts"] < midnight.timestamp()]
    if not before:
        return None
    best = max(before, key=lambda p: p["ts"])
    return {"num": best["num"], "date": best["date"], "ts": best["ts"], "yesterday": best["ts"] >= y0}


def cmd_list(_a) -> int:
    root = read_points("root")
    home = read_points("home")
    # an update is a pre/post pair: listed once, as the post (the finished update), keeping the pre number
    posts = {p["pre"] for p in root["points"] if p["type"] == "post" and p["pre"]}
    latest = max([p["num"] for p in root["points"]] or [0])
    root_rows = [p for p in root["points"] if not (p["type"] == "pre" and p["num"] in posts)]
    rows = root_rows + home["points"]
    rows.sort(key=lambda p: (p["ts"], p["num"]), reverse=True)
    singles = [p for p in root["points"] if p["type"] != "pre"]
    return out({"ok": True, "latest": latest, "points": rows,
                "counts": {"root": len(root_rows), "home": len(home["points"])},
                "access": {"root": root["access"], "home": home["access"]},
                "errors": {"root": root["error"], "home": home["error"]},
                "homeRel": home_rel(),
                "yesterday": {"root": yesterday_pick(singles), "home": yesterday_pick(home["points"])}})


# ── paths inside a restore point ───────────────────────────────────────────────────────────────────

class Refused(Exception):
    pass


def clean_rel(rel: str) -> str:
    """A relative path, normalised; refuses absolute paths, '..', NUL and empty components."""
    if "\x00" in rel or len(rel) > 4096:
        raise Refused("That name is not a path.")
    rel = rel.strip("/") if rel not in ("", "/") else ""
    if rel == "":
        return ""
    parts = rel.split("/")
    if any(p in ("", ".", "..") for p in parts):
        raise Refused("That path is not inside the restore point.")
    return "/".join(parts)


def snap_dir(config: str, num: str) -> Path:
    if config not in ("root", "home"):
        raise Refused("Unknown restore point kind.")
    if not re.fullmatch(r"\d{1,9}", str(num)) or int(num) == 0:
        raise Refused("That is not a restore point number.")
    d = snap_base(config) / str(int(num)) / "snapshot"
    try:
        st = os.lstat(d)
    except OSError as e:
        if e.errno in (errno.EACCES, errno.EPERM):
            raise Refused("This account may not open that restore point.")
        raise Refused("That restore point no longer exists. It may have been cleaned up.")
    if not stat.S_ISDIR(st.st_mode):
        raise Refused("That restore point is damaged.")
    return d


def walk_safe(base: Path, rel: str, *, last_may_be_link: bool) -> Path:
    """base/rel, checked one component at a time: no component may be a symlink (except the last, when the
    caller copies a link AS a link), so nothing can lead outside BASE."""
    p = base
    parts = rel.split("/") if rel else []
    for i, part in enumerate(parts):
        p = p / part
        try:
            st = os.lstat(p)
        except FileNotFoundError:
            raise Refused("missing")
        except OSError as e:
            if e.errno in (errno.EACCES, errno.EPERM):
                raise Refused("Only an administrator can open this folder.")
            raise Refused(e.strerror or str(e))
        if stat.S_ISLNK(st.st_mode) and not (last_may_be_link and i == len(parts) - 1):
            raise Refused("This is a shortcut to another place, so it is not opened from here.")
    return p


def kind_of_mode(m: int) -> str:
    if stat.S_ISDIR(m):
        return "dir"
    if stat.S_ISREG(m):
        return "file"
    if stat.S_ISLNK(m):
        return "link"
    return "other"


def now_state(snap_st: os.stat_result, live: Path, snap_path: Path | None = None) -> str:
    """same | changed | gone | unknown, for the same place on the computer now."""
    try:
        st = os.lstat(live)
    except FileNotFoundError:
        return "gone"
    except OSError:
        return "unknown"
    a, b = kind_of_mode(snap_st.st_mode), kind_of_mode(st.st_mode)
    if a != b:
        return "changed"
    if a == "dir":
        return "same"
    if a == "link":
        try:
            return "same" if snap_path is not None and os.readlink(live) == os.readlink(snap_path) else "changed"
        except OSError:
            return "unknown"
    if st.st_size == snap_st.st_size and int(st.st_mtime) == int(snap_st.st_mtime):
        return "same"
    return "changed"


def live_path(config: str, rel: str) -> Path | None:
    """Where REL lives on the computer now, if the path on the way has no shortcut; else None."""
    try:
        return walk_safe(live_base(config), rel, last_may_be_link=True)
    except Refused as r:
        if str(r) == "missing":
            return live_base(config) / rel
        return None


def cmd_ls(a) -> int:
    if len(a) != 3:
        return out({"ok": False, "error": "usage: ls CONFIG NUM REL"})
    config, num, rel = a
    try:
        rel = clean_rel(rel)
        base = snap_dir(config, num)
        d = walk_safe(base, rel, last_may_be_link=False)
        if rel and not stat.S_ISDIR(os.lstat(d).st_mode):
            raise Refused("That is a file, not a folder.")
    except Refused as r:
        msg = str(r)
        if msg == "missing":
            msg = "That folder is not in this restore point."
        return out({"ok": False, "error": msg, "rel": a[2] if len(a) > 2 else ""})
    entries, truncated = [], False
    live_dir = live_path(config, rel)
    try:
        it = os.scandir(d)
    except OSError as e:
        msg = ("Only an administrator can open this folder." if e.errno in (errno.EACCES, errno.EPERM)
               else (e.strerror or str(e)))
        return out({"ok": False, "error": msg, "rel": rel})
    with it:
        for e in it:
            if len(entries) >= LS_MAX:
                truncated = True
                break
            try:
                st = e.stat(follow_symlinks=False)
            except OSError:
                continue
            k = kind_of_mode(st.st_mode)
            target = ""
            if k == "link":
                try:
                    target = os.readlink(e.path)
                except OSError:
                    target = ""
            readable = os.access(e.path, os.R_OK | (os.X_OK if k == "dir" else 0), follow_symlinks=False) \
                if k != "link" else True
            ns = now_state(st, live_dir / e.name, Path(e.path)) if live_dir is not None else "unknown"
            entries.append({"name": e.name, "kind": k, "size": st.st_size if k == "file" else 0,
                            "mtime": int(st.st_mtime), "now": ns, "readable": bool(readable), "target": target})
    entries.sort(key=lambda x: (x["kind"] != "dir", x["name"].lower()))
    hr = home_rel()
    return out({"ok": True, "config": config, "num": int(num), "rel": rel, "entries": entries,
                "truncated": truncated, "path": str(d), "homeRel": hr,
                "inOwnHome": config == "home" and hr != "" and (rel == hr or rel.startswith(hr + "/")),
                "liveExists": bool(live_dir is not None and os.path.lexists(live_dir))})


def tree_size(p: Path) -> tuple[int, int, bool]:
    """(bytes, files, complete). Stops at WALK_MAX files or WALK_SECONDS."""
    t0 = time.monotonic()
    try:
        st = os.lstat(p)
    except OSError:
        return 0, 0, False
    if not stat.S_ISDIR(st.st_mode):
        return st.st_size, 1, True
    total, files, stack = 0, 0, [str(p)]
    while stack:
        cur = stack.pop()
        try:
            with os.scandir(cur) as it:
                for e in it:
                    try:
                        s = e.stat(follow_symlinks=False)
                    except OSError:
                        continue
                    if stat.S_ISDIR(s.st_mode):
                        stack.append(e.path)
                    else:
                        total += s.st_size
                        files += 1
                    if files >= WALK_MAX or time.monotonic() - t0 > WALK_SECONDS:
                        return total, files, False
        except OSError:
            return total, files, False
    return total, files, True


def free_bytes(p: Path) -> int:
    fake = os.environ.get("NYXUS_FREE_BYTES", "")
    if fake.isdigit():
        return int(fake)
    q = p
    while not q.exists() and q != q.parent:
        q = q.parent
    try:
        s = os.statvfs(q)
        return s.f_bavail * s.f_frsize
    except OSError:
        return -1


def cmd_info(a) -> int:
    if len(a) != 3:
        return out({"ok": False, "error": "usage: info CONFIG NUM REL"})
    config, num, rel = a
    try:
        rel = clean_rel(rel)
        if rel == "":
            raise Refused("Pick a file or folder inside the restore point.")
        src = walk_safe(snap_dir(config, num), rel, last_may_be_link=True)
        st = os.lstat(src)
    except Refused as r:
        return out({"ok": False, "error": "That item is not in this restore point." if str(r) == "missing" else str(r)})
    size, files, complete = tree_size(src)
    live = live_path(config, rel)
    hr = home_rel()
    own = config == "home" and hr != "" and rel.startswith(hr + "/")
    return out({"ok": True, "config": config, "num": int(num), "rel": rel, "name": src.name,
                "kind": kind_of_mode(st.st_mode), "size": size, "files": files, "complete": complete,
                "now": now_state(st, live, src) if live is not None else "unknown",
                "readable": os.access(src, os.R_OK, follow_symlinks=False) or stat.S_ISLNK(st.st_mode),
                "dest": str(live) if live is not None else "", "free": free_bytes(live.parent if live else HOME),
                "inOwnHome": own, "inPlace": own,
                "needsAdmin": config == "root",
                "helperSafe": config == "root" and bool(NAME_SAFE.match(rel))})


# ── restoring ───────────────────────────────────────────────────────────────────────────────────────

def _stamp() -> str:
    return time.strftime("%Y%m%d-%H%M%S") + "-%d" % os.getpid()


def _journal_write(jdir: Path, data: dict) -> None:
    jdir.mkdir(parents=True, exist_ok=True)
    tmp = jdir / "journal.json.part"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, jdir / "journal.json")


def _copy_any(src: Path, dst: Path) -> None:
    """Copy file, folder or link SRC to DST (which must not exist); links are copied as links."""
    st = os.lstat(src)
    if stat.S_ISLNK(st.st_mode):
        os.symlink(os.readlink(src), dst)
    elif stat.S_ISDIR(st.st_mode):
        shutil.copytree(src, dst, symlinks=True, copy_function=shutil.copy2)
    elif stat.S_ISREG(st.st_mode):
        shutil.copy2(src, dst, follow_symlinks=False)
        with open(dst, "rb") as f:
            os.fsync(f.fileno())
    else:
        raise OSError(errno.EINVAL, "this kind of item (a device or a pipe) is not copied")


def _move_aside(p: Path, into: Path) -> Path:
    into.mkdir(parents=True, exist_ok=True)
    dst = into / p.name
    n = 2
    while os.path.lexists(dst):
        dst = into / ("%s %d" % (p.name, n))
        n += 1
    shutil.move(str(p), str(dst))
    return dst


def _stash_part(part: Path, jdir: Path, journal: dict) -> str:
    """A failed restore: move the half-made .part into the journal folder (listed, removed only when asked). If it
    cannot go there (another disk, or full), remove it: it is only a copy of what is still in the restore point.
    Returns "" or the path it was left at (then the message must say so, never "nothing was changed")."""
    if not os.path.lexists(part):
        return ""
    try:
        _move_aside(part, jdir / "partial")
        return ""
    except (OSError, shutil.Error):
        pass
    try:
        if os.path.isdir(part) and not os.path.islink(part):
            shutil.rmtree(part)
        else:
            os.unlink(part)
        journal["partialRemoved"] = str(part)
        return ""
    except OSError:
        journal["partialLeft"] = str(part)
        return str(part)


def _nothing(left: str, name: str) -> str:
    if not left:
        return "Nothing was changed: %s is as it was." % name
    return ("%s itself is as it was, but a half-made hidden copy is left at %s (Earlier restores can remove it)."
            % (name, left))


def _keep_both_name(parent: Path, name: str, when: str) -> Path:
    stem, ext = name, ""
    if "." in name[1:]:
        i = name.rfind(".")
        if 0 < i and len(name) - i <= 8:
            stem, ext = name[:i], name[i:]
    tag = "restored %s" % when if when else "restored"
    cand = parent / ("%s (%s)%s" % (stem, tag, ext))
    n = 2
    while os.path.lexists(cand):
        cand = parent / ("%s (%s %d)%s" % (stem, tag, n, ext))
        n += 1
    return cand


def _in(p: Path, top: Path) -> bool:
    try:
        rp, rt = os.path.realpath(p), os.path.realpath(top)
    except OSError:
        return False
    return rp == rt or rp.startswith(rt.rstrip("/") + "/")


def _point_date(config: str, num: int) -> str:
    try:
        text = (snap_base(config) / str(num) / "info.xml").read_text(encoding="utf-8", errors="replace")
        dt = datetime.strptime(xml_field(text, "date"), "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc)
        return dt.astimezone().strftime("%-d %b %H.%M")
    except (OSError, ValueError):
        return ""


def nice_error(e: OSError) -> str:
    if e.errno == errno.ENOSPC or e.errno == errno.EDQUOT:
        return "The disk is full."
    if e.errno in (errno.EACCES, errno.EPERM):
        return "This account may not write there."
    if e.errno == errno.EROFS:
        return "That place is read-only."
    return e.strerror or str(e)


def cmd_restore(a) -> int:
    if len(a) not in (4, 5):
        return out({"ok": False, "error": "usage: restore CONFIG NUM REL MODE [DEST]"})
    config, num, rel, mode = a[:4]
    dest_dir = a[4] if len(a) == 5 else ""
    if mode not in ("keep-both", "replace", "to-folder"):
        return out({"ok": False, "error": "Unknown way to restore."})
    try:
        rel = clean_rel(rel)
        if rel == "":
            raise Refused("Pick a file or folder inside the restore point.")
        base = snap_dir(config, num)
        src = walk_safe(base, rel, last_may_be_link=True)
    except Refused as r:
        msg = str(r)
        return out({"ok": False, "error": "That item is not in this restore point." if msg == "missing" else msg})
    name = src.name
    st0 = os.lstat(src)
    if not stat.S_ISLNK(st0.st_mode) and not os.access(src, os.R_OK | (os.X_OK if stat.S_ISDIR(st0.st_mode) else 0)):
        return out({"ok": False, "needs_admin": config == "root",
                    "error": "Only an administrator can read this item, so it cannot be copied to a folder."})
    when = _point_date(config, int(num))
    hr = home_rel()
    if mode == "to-folder":
        if not dest_dir:
            return out({"ok": False, "error": "Choose a folder to restore into."})
        dd = Path(os.path.expanduser(dest_dir))
        if not dd.is_absolute() or not dd.is_dir():
            return out({"ok": False, "error": "That folder does not exist."})
        if not os.access(dd, os.W_OK | os.X_OK):
            return out({"ok": False, "error": "This account may not write into that folder."})
        for b in (SNAP_ROOT, SNAP_HOME):
            if _in(dd, b):
                return out({"ok": False, "error": "Restore points are read-only; choose another folder."})
        parent = dd
        target = parent / name if not os.path.lexists(parent / name) else _keep_both_name(parent, name, when)
    else:
        if config == "root":
            return out({"ok": False, "needs_admin": True,
                        "error": "Putting a system file back in its place needs an administrator."})
        if not hr or not (rel.startswith(hr + "/")):
            return out({"ok": False, "error": "Only items inside your own home folder can be put back in place. "
                                              "Restore it to a folder instead."})
        try:
            walk_safe(LIVE_HOME_ROOT, os.path.dirname(rel), last_may_be_link=False)
            parent = LIVE_HOME_ROOT / os.path.dirname(rel)
        except Refused as r:
            if str(r) != "missing":
                return out({"ok": False, "error": "A folder on the way is now a shortcut, so nothing was "
                                                  "changed. Restore it to a folder instead."})
            parent = LIVE_HOME_ROOT / os.path.dirname(rel)
        if not _in(parent, HOME) and parent.exists():
            return out({"ok": False, "error": "That place is outside your home folder."})
        if _in(parent, STATE):
            return out({"ok": False, "error": "That is where restores keep their own records."})
        cur = parent / name
        if mode == "keep-both":
            target = _keep_both_name(parent, name, when) if os.path.lexists(cur) else cur
        else:
            target = cur
    size, files, _c = tree_size(src)
    free = free_bytes(parent)
    if free >= 0 and size + MARGIN > free:
        return out({"ok": False, "diskFull": True, "size": size, "free": free,
                    "error": "Not enough free space: this needs %s and %s is free. Nothing was changed."
                             % (human(size), human(max(0, free)))})
    rid = _stamp()
    jdir = STATE / rid
    journal = {"id": rid, "when": int(time.time()), "config": config, "num": int(num), "rel": rel,
               "name": name, "mode": mode, "dest": str(target), "replaced": "", "state": "started",
               "size": size, "files": files, "made": []}
    created_parents = []
    try:
        _journal_write(jdir, journal)
        if not parent.exists():
            # the folder it was in is gone: make the missing folders (inside the home folder only)
            q = parent
            while not q.exists():
                created_parents.append(q)
                q = q.parent
            parent.mkdir(parents=True, exist_ok=True)
            journal["made"] = [str(x) for x in reversed(created_parents)]
        part = parent / (".%s.nyxus-restore-%s.part" % (name[:80], rid))
        try:
            _copy_any(src, part)
        except OSError as e:
            left = _stash_part(part, jdir, journal)
            journal["state"] = "failed"
            journal["error"] = nice_error(e)
            _journal_write(jdir, journal)
            return out({"ok": False, "id": rid, "diskFull": e.errno in (errno.ENOSPC, errno.EDQUOT),
                        "error": "%s %s" % (nice_error(e), _nothing(left, name))})
        except shutil.Error as e:
            left = _stash_part(part, jdir, journal)
            journal["state"] = "failed"
            journal["error"] = str(e)[:400]
            _journal_write(jdir, journal)
            first = e.args[0][0][2] if e.args and e.args[0] and isinstance(e.args[0], list) else str(e)
            return out({"ok": False, "id": rid,
                        "error": "Some files could not be read (%s). %s" % (str(first)[:160], _nothing(left, name))})
        if mode == "replace" and os.path.lexists(target):
            kept = _move_aside(target, jdir / "replaced")
            journal["replaced"] = str(kept)
            _journal_write(jdir, journal)
        if os.path.lexists(target):
            left = _stash_part(part, jdir, journal)
            journal["state"] = "failed"
            _journal_write(jdir, journal)
            return out({"ok": False, "id": rid,
                        "error": "Something appeared at that place meanwhile. " + _nothing(left, name)})
        os.rename(part, target)
        journal["state"] = "done"
        _journal_write(jdir, journal)
    except OSError as e:
        left = _stash_part(part, jdir, journal) if "part" in locals() else ""
        # put a moved-aside item back if the swap itself failed
        if journal.get("replaced") and not os.path.lexists(target) and os.path.lexists(journal["replaced"]):
            try:
                shutil.move(journal["replaced"], str(target))
                journal["replaced"] = ""
            except OSError:
                pass
        journal["state"] = "failed"
        journal["error"] = nice_error(e)
        try:
            _journal_write(jdir, journal)
        except OSError:
            pass
        msg = _nothing(left, name).replace("Nothing was changed: ", "")
        if journal.get("replaced"):
            msg = "The item that was there is kept safe at %s." % journal["replaced"]
        return out({"ok": False, "id": rid, "diskFull": e.errno in (errno.ENOSPC, errno.EDQUOT),
                    "error": "%s %s" % (nice_error(e), msg)})
    return out({"ok": True, "id": rid, "dest": str(target), "name": target.name, "replaced": journal["replaced"],
                "made": journal["made"], "size": size, "files": files})


def human(n: int) -> str:
    v = float(n)
    for unit in ("bytes", "KB", "MB", "GB", "TB"):
        if v < 1000 or unit == "TB":
            return ("%d %s" % (v, unit)) if unit == "bytes" else ("%.1f %s" % (v, unit))
        v /= 1000.0
    return "%d bytes" % n


def _read_journal(jdir: Path) -> dict | None:
    try:
        return json.loads((jdir / "journal.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def _interrupted(j: dict, rid: str) -> bool:
    """Stopped half way (power cut, kill -9): the journal says "started" and the process that wrote it (the id ends
    in its pid) is gone. Its hidden .part is then worked out from the record (it never wrote partialLeft)."""
    if j.get("state") != "started":
        return False
    pid = rid.rsplit("-", 1)[-1]
    if not pid.isdigit() or os.path.exists("/proc/%s" % pid):
        return False
    dest, name = j.get("dest") or "", j.get("name") or ""
    if dest and name:
        j["partialLeft"] = os.path.join(os.path.dirname(dest), ".%s.nyxus-restore-%s.part" % (name[:80], rid))
    j["state"] = "failed"
    j["interrupted"] = True
    return True


def cmd_restores(_a) -> int:
    rows = []
    try:
        names = sorted(os.listdir(STATE), reverse=True)
    except OSError:
        names = []
    for n in names[:200]:
        j = _read_journal(STATE / n)
        if not j:
            continue
        _interrupted(j, n)
        st = j.get("state")
        j["canUndo"] = st in ("done", "system-done")
        j["canClean"] = False
        if st in ("failed", "cleaned"):
            # a restore that did not finish: listed while it still holds something (HF4)
            part = STATE / n / "partial"
            left = j.get("partialLeft") or ""
            j["partial"] = st == "failed" and (os.path.lexists(part) or bool(left and os.path.lexists(left)))
            j["partialSize"] = tree_size(part)[0] if j["partial"] and os.path.lexists(part) else 0
            rep_ = j.get("replaced") or ""
            j["kept"] = rep_ if rep_ and os.path.lexists(rep_) else ""
            if not j["partial"] and not j["kept"]:
                continue
            j["canClean"] = j["partial"]
        elif st == "system-failed":
            j["partial"] = True
            j["canClean"] = True
        elif st not in ("done", "undone", "system-done", "system-undone"):
            continue
        rows.append(j)
    return out({"ok": True, "restores": rows})


def cmd_restore_clean(a) -> int:
    if len(a) != 1 or not re.fullmatch(r"(sys-)?\d{8}-\d{6}-\d{1,9}", a[0]):
        return out({"ok": False, "error": "usage: restore-clean ID"})
    jdir = STATE / a[0]
    j = _read_journal(jdir)
    if not j:
        return out({"ok": False, "error": "That restore has no record."})
    if a[0].startswith("sys-"):
        if j.get("state") != "system-failed":
            return out({"ok": False, "error": "That restore did not fail."})
        j["state"] = "system-cleaned"
        _journal_write(jdir, j)
        return out({"ok": True, "id": a[0], "removed": 0})
    _interrupted(j, a[0])
    if j.get("state") != "failed":
        return out({"ok": False, "error": "That restore did not fail (or is still running), so there is no half-made "
                                          "copy to remove."})
    removed = 0
    try:
        part = jdir / "partial"
        if os.path.lexists(part):
            if os.path.isdir(part) and not os.path.islink(part):
                shutil.rmtree(part)
            else:
                os.unlink(part)
            removed += 1
        left = j.get("partialLeft") or ""
        if left:
            lp = Path(left)
            # only at the exact hidden name this restore used, next to where it was going
            if (lp.name.startswith(".") and lp.name.endswith(".nyxus-restore-%s.part" % a[0])
                    and str(lp.parent) == os.path.dirname(j.get("dest", "")) and os.path.lexists(lp)):
                if lp.is_dir() and not lp.is_symlink():
                    shutil.rmtree(lp)
                else:
                    os.unlink(lp)
                removed += 1
    except OSError as e:
        return out({"ok": False, "error": nice_error(e)})
    j["state"] = "cleaned"
    _journal_write(jdir, j)
    rep_ = j.get("replaced") or ""
    return out({"ok": True, "id": a[0], "removed": removed, "kept": rep_ if rep_ and os.path.lexists(rep_) else ""})


def cmd_record_system_failed(a) -> int:
    if len(a) != 5 or not re.fullmatch(r"\d{8}-\d{6}-\d{1,9}", a[0]):
        return out({"ok": False, "error": "usage: record-system-failed ID CONFIG NUM REL MODE"})
    rid, config, num, rel, mode = a
    jdir = STATE / ("sys-" + rid)
    _journal_write(jdir, {"id": "sys-" + rid, "helperId": rid, "when": int(time.time()), "config": config,
                          "num": int(num) if num.isdigit() else 0, "rel": rel, "name": os.path.basename(rel),
                          "mode": mode, "dest": "", "replaced": "", "state": "system-failed"})
    return out({"ok": True, "id": "sys-" + rid})


def cmd_restore_undo(a) -> int:
    if len(a) != 1 or not re.fullmatch(r"\d{8}-\d{6}-\d{1,9}", a[0]):
        return out({"ok": False, "error": "usage: restore-undo ID"})
    jdir = STATE / a[0]
    j = _read_journal(jdir)
    if not j:
        return out({"ok": False, "error": "That restore has no record."})
    if j.get("state") == "system-done":
        return out({"ok": False, "needs_admin": True, "error": "A system restore is undone by the administrator helper."})
    if j.get("state") != "done":
        return out({"ok": False, "error": "That restore was already undone."})
    dest = Path(j["dest"])
    if not _in(dest.parent, HOME) and j.get("mode") != "to-folder":
        return out({"ok": False, "error": "That place is outside your home folder."})
    try:
        if os.path.lexists(dest):
            _move_aside(dest, jdir / "undone")
        rep = j.get("replaced") or ""
        if rep and os.path.lexists(rep):
            if os.path.lexists(dest):
                return out({"ok": False, "error": "Something is at that place again, so nothing was moved back."})
            shutil.move(rep, str(dest))
        j["state"] = "undone"
        _journal_write(jdir, j)
    except OSError as e:
        return out({"ok": False, "error": nice_error(e)})
    return out({"ok": True, "id": a[0], "dest": str(dest), "putBack": bool(j.get("replaced"))})


def cmd_record_system(a) -> int:
    if len(a) != 6 or not re.fullmatch(r"\d{8}-\d{6}-\d{1,9}", a[0]):
        return out({"ok": False, "error": "usage: record-system ID CONFIG NUM REL MODE DEST"})
    rid, config, num, rel, mode, dest = a
    jdir = STATE / ("sys-" + rid)
    _journal_write(jdir, {"id": "sys-" + rid, "helperId": rid, "when": int(time.time()), "config": config,
                          "num": int(num) if num.isdigit() else 0, "rel": rel, "name": os.path.basename(rel),
                          "mode": mode, "dest": dest, "replaced": "kept by the system" if mode == "replace" else "",
                          "state": "system-done"})
    return out({"ok": True, "id": "sys-" + rid})


def cmd_mark_system_undone(a) -> int:
    if len(a) != 1 or not re.fullmatch(r"sys-\d{8}-\d{6}-\d{1,9}", a[0]):
        return out({"ok": False, "error": "usage: mark-system-undone sys-ID"})
    jdir = STATE / a[0]
    j = _read_journal(jdir)
    if not j:
        return out({"ok": False, "error": "no record"})
    j["state"] = "system-undone"
    _journal_write(jdir, j)
    return out({"ok": True})


def cmd_pick_folder(a) -> int:
    start = a[0] if a and os.path.isdir(a[0]) else str(HOME)
    fake = os.environ.get("NYXUS_FILES_PICK", "")
    if fake:
        try:
            text = Path(fake).read_text(encoding="utf-8").strip()
        except OSError:
            text = "__CANCEL__"
    else:
        if not shutil.which("qs"):
            return out({"ok": False, "error": "The folder chooser is not available."})
        tmpdir = Path(tempfile.mkdtemp(prefix="nyxus-restorepick-"))
        res = tmpdir / "result"
        spec = json.dumps({"dir": start, "kind": "folder", "multiple": False,
                           "title": "Restore into this folder"})
        try:
            p = subprocess.run(["qs", "ipc", "call", "files", "pickx", str(res), spec],
                               capture_output=True, text=True, timeout=10)
            if p.returncode != 0 or "Target not found" in (p.stdout + p.stderr):
                subprocess.run(["qs", "ipc", "call", "nyxus", "files"], capture_output=True, timeout=5)
                time.sleep(0.4)
                p = subprocess.run(["qs", "ipc", "call", "files", "pickx", str(res), spec],
                                   capture_output=True, text=True, timeout=10)
            for _ in range(6):   # Files still compiling just after login: ask again, 6 x 0.5 s
                if p.stdout.startswith("pick") or "not found" not in (p.stdout + p.stderr).lower():
                    break
                time.sleep(0.5)
                p = subprocess.run(["qs", "ipc", "call", "files", "pickx", str(res), spec],
                                   capture_output=True, text=True, timeout=10)
            if not p.stdout.startswith("pick"):   # no dialog is up, so no answer will ever come
                return out({"ok": False, "error": "The folder chooser did not open."})
            deadline = time.time() + 600
            while time.time() < deadline:
                time.sleep(0.25)
                if res.is_file() and res.stat().st_size > 0:
                    break
            text = res.read_text(encoding="utf-8").strip() if res.is_file() else "__CANCEL__"
        except (OSError, subprocess.SubprocessError):
            text = "__CANCEL__"
        finally:
            try:
                if res.exists():
                    res.unlink()
                tmpdir.rmdir()
            except OSError:
                pass
    first = text.splitlines()[0].strip() if text else ""
    if not first or first == "__CANCEL__" or first.startswith("#"):
        return out({"ok": False, "cancelled": True})
    return out({"ok": True, "path": first})


# ── the old versions in the package cache (upd-rollback) ──────────────────────────────────────────
# What the last update changed is read by store-io.py `lastupdate` (Q-021, the Store's reader: one parser
# of pacman.log for the whole shell). This only answers, for each NAME=VERSION it is given, whether that
# exact package file is still in the package cache WITH its signature beside it — what
# `nyxus-pkg-helper downgrade-files` needs to put the earlier version back.
PKG_EXT = (".pkg.tar.zst", ".pkg.tar.xz", ".pkg.tar.gz", ".pkg.tar.bz2", ".pkg.tar")
PKG_NAME = re.compile(r"^[a-z0-9@._+][a-z0-9@._+-]*$")
PKG_VER = re.compile(r"^[A-Za-z0-9._+:~]+-[A-Za-z0-9._+]+$")


def _cache_index() -> tuple[dict, str]:
    """{(name, version): (basename, has_sig)} for the package files in the cache."""
    idx, err = {}, ""
    try:
        names = os.listdir(PKG_CACHE)
    except OSError as e:
        return idx, e.strerror or str(e)
    have = set(names)
    for f in names:
        ext = next((x for x in PKG_EXT if f.endswith(x)), "")
        if not ext:
            continue
        parts = f[: -len(ext)].rsplit("-", 3)          # name-pkgver-pkgrel-arch
        if len(parts) != 4:
            continue
        key = (parts[0], "%s-%s" % (parts[1], parts[2]))
        sig = (f + ".sig") in have and os.path.isfile(PKG_CACHE / (f + ".sig"))
        if key not in idx or (sig and not idx[key][1]):
            idx[key] = (f, sig)
    return idx, err


def cmd_cache_check(a) -> int:
    idx, err = _cache_index()
    rows, ok_n = [], 0
    for arg in a:
        name, _, ver = arg.partition("=")
        if not PKG_NAME.match(name) or not PKG_VER.match(ver):
            rows.append({"name": name, "version": ver, "state": "bad"})
            continue
        hit = idx.get((name, ver))
        if hit and hit[1]:
            ok_n += 1
            rows.append({"name": name, "version": ver, "state": "ready", "file": str(PKG_CACHE / hit[0])})
        elif hit:
            rows.append({"name": name, "version": ver, "state": "no-signature", "file": str(PKG_CACHE / hit[0])})
        else:
            rows.append({"name": name, "version": ver, "state": "not-cached"})
    return out({"ok": err == "", "error": ("The package cache could not be read (%s)." % err) if err else "",
                "cacheDir": str(PKG_CACHE), "packages": rows, "ready": ok_n, "asked": len(a),
                "files": [r["file"] for r in rows if r["state"] == "ready"]})


VERBS = {"list": cmd_list, "ls": cmd_ls, "info": cmd_info, "restore": cmd_restore, "restores": cmd_restores,
         "restore-undo": cmd_restore_undo, "record-system": cmd_record_system,
         "mark-system-undone": cmd_mark_system_undone, "restore-clean": cmd_restore_clean,
         "record-system-failed": cmd_record_system_failed, "pick-folder": cmd_pick_folder,
         "cache-check": cmd_cache_check}

if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in VERBS:
        sys.stderr.write("usage: snapshots-io.py {%s}\n" % "|".join(VERBS))
        sys.exit(2)
    sys.exit(VERBS[sys.argv[1]](sys.argv[2:]))
