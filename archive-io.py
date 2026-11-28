#!/usr/bin/env python3
"""bsdtar / 7z listing + extract for Archive.qml. Same rules as GTK nyxus_archive.py,
plus the rule Joseph asked for: unpacking NEVER overwrites a file silently.

  list <archive> [cwd] [filter] [sort]     what is inside (password in $NYXUS_ARCH_PW)
  extract <archive> fresh                  into a NEW folder next to it, named after it
  extract <archive> into <folder> <policy> [member ...]
                                           into a folder you chose; policy is
                                           ask | replace | skip | both. With "ask", clashes
                                           are reported ({"clash": true, ...}) and nothing is written.
  pick | pickdest | compress [folder]

Every answer is one JSON object. Errors are plain sentences, never tool output.
The password, when there is one, comes in through the environment (not the
command line, so it never shows up in a process list) and is fed to 7z on stdin.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

TAR = shutil.which("bsdtar") or shutil.which("tar")
SEVENZ = shutil.which("7z") or shutil.which("7zz")
SEVENZ_ONLY = (".7z", ".rar")           # bsdtar cannot decrypt these; 7z can
LOCKABLE = (".zip", ".7z", ".rar")


def _pw() -> str:
    return os.environ.get("NYXUS_ARCH_PW", "")


def _run(cmd, timeout=60, stdin_text=None):
    """Run a helper. It never reads the keyboard (a tool that asks for a
    password on stdin would hang): stdin is /dev/null or the text we give it."""
    try:
        if stdin_text is not None:
            r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, input=stdin_text)
        else:
            r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                               stdin=subprocess.DEVNULL)
        return r.returncode, r.stdout or "", r.stderr or ""
    except subprocess.TimeoutExpired:
        return 124, "", "timed out"
    except Exception as e:  # noqa: BLE001
        return 1, "", str(e)


def _say(obj: dict) -> None:
    json.dump(obj, sys.stdout)


def _plain(err: str, what: str = "unpack") -> tuple[str, str]:
    """(kind, sentence). kind: password | wrongpw | space | perm | damaged | slow | other."""
    low = (err or "").lower()
    if "wrong password" in low:
        return "wrongpw", "That password did not work."
    if "passphrase" in low or "encrypted" in low or "password" in low:
        return "password", "This archive is locked with a password."
    if "no space left" in low:
        return "space", "There is not enough room on the drive to unpack this."
    if "permission denied" in low or "operation not permitted" in low:
        return "perm", "You do not have permission to write in that folder."
    if "read-only file system" in low:
        return "perm", "That folder is on a read-only drive."
    if "timed out" in low:
        return "slow", "This archive took too long to %s." % what
    if any(k in low for k in ("unrecognized archive", "unsupported", "truncated", "corrupt", "damaged",
                              "premature end", "unexpected end", "crc", "data error", "header",
                              "is not archive", "can not open the file as archive", "checksum",
                              "invalid", "malformed", "error opening archive", "missing type keyword",
                              "failed to read", "inconsistent", "can't open as archive")):
        return "damaged", "This file is damaged, or it is not an archive Archive can open."
    return "other", "This archive could not be %s." % ("read" if what == "read" else "unpacked")


def _children(entries, cwd, filt, sort):
    pre = cwd or ""
    dirs = {}
    files = []
    q = (filt or "").lower()
    for member, size, mode, when in entries:
        if pre and not member.startswith(pre):
            continue
        rest = member[len(pre):].lstrip("/")
        if not rest:
            continue
        if "/" in rest.rstrip("/"):
            top = rest.split("/", 1)[0]
            if q and q not in top.lower():
                continue
            dirs[top] = dirs.get(top, 0) + size
        elif rest.endswith("/"):
            name = rest.rstrip("/")
            if q and q not in name.lower():
                continue
            dirs.setdefault(name, 0)
        else:
            if q and q not in rest.lower():
                continue
            files.append({"name": rest, "member": member, "size": size,
                          "mode": mode, "when": when, "dir": False})
    if sort == "size":
        files.sort(key=lambda f: f["size"], reverse=True)
    elif sort == "when":
        files.sort(key=lambda f: f["when"], reverse=True)
    else:
        files.sort(key=lambda f: f["name"].lower())
    out = [{"name": n, "member": (pre.rstrip("/") + "/" + n).lstrip("/"),
            "size": s, "mode": "d", "when": "", "dir": True}
           for n, s in sorted(dirs.items())]
    return out + files


def _list_7z(p: Path, pw: str) -> tuple[int, list, bool, str]:
    """Entries through 7z (-slt): rc, [(member, size, mode, when)], any-encrypted?, tool text."""
    if not SEVENZ:
        return 1, [], False, "7z missing"
    rc, out, err = _run([SEVENZ, "l", "-slt", str(p)], timeout=60, stdin_text=(pw + "\n") if pw else None)
    entries: list = []
    enc = False
    cur: dict = {}
    seen_sep = False
    for line in out.splitlines() + [""]:
        if line.startswith("----------"):
            seen_sep = True
            continue
        if not seen_sep:
            continue
        if not line.strip():
            if cur.get("Path"):
                name = cur["Path"].replace("\\", "/")
                attr = (cur.get("Attributes") or "").split(" ")[0]
                is_dir = "D" in attr or cur.get("Folder") == "+"
                try:
                    size = int(cur.get("Size") or 0)
                except ValueError:
                    size = 0
                entries.append((name + ("/" if is_dir and not name.endswith("/") else ""),
                                size, "d" if is_dir else "-", (cur.get("Modified") or "")[:16]))
                if cur.get("Encrypted") == "+":
                    enc = True
            cur = {}
            continue
        if " = " in line:
            k, v = line.split(" = ", 1)
            cur[k.strip()] = v.strip()
    return rc, entries, enc, (err + out)[-400:]


def _is_locked(p: Path) -> bool:
    """True when some member needs a password (the names may still be readable)."""
    if p.suffix.lower() not in LOCKABLE or not SEVENZ:
        return False
    _rc, _entries, enc, _e = _list_7z(p, "")
    return enc


def cmd_list(path: str, cwd: str = "", filt: str = "", sort: str = "name") -> None:
    if not TAR:
        _say({"ok": False, "error": "Archive needs bsdtar, which is not installed."})
        return
    p = Path(path).expanduser()
    if not p.is_file():
        _say({"ok": False, "error": "That archive is not there any more."})
        return
    pw = _pw()
    entries = []
    locked = False
    if pw or p.suffix.lower() in SEVENZ_ONLY:
        rc, entries, locked, text = _list_7z(p, pw)
        if not entries:
            low = text.lower()
            if "enter password" in low or "can't open as archive" in low or "wrong password" in low or pw:
                if p.suffix.lower() in LOCKABLE and ("password" in low or "can't open as archive" in low):
                    _say({"ok": False, "password": True, "wrong": bool(pw), "path": str(p),
                          "error": "That password did not work." if pw else "This archive is locked with a password."})
                    return
            _say({"ok": False, "error": _plain(text, "read")[1]})
            return
    else:
        rc, out, err = _run([TAR, "-tvf", str(p)], timeout=60)
        if rc != 0:
            kind, msg = _plain(err, "read")
            if "header is encrypted" in (err or "").lower():
                _say({"ok": False, "password": True, "path": str(p), "error": "This archive is locked with a password."})
            else:
                _say({"ok": False, "error": msg, "password": kind == "password", "path": str(p)})
            return
        for line in out.splitlines():
            parts = line.split(None, 8)
            if len(parts) < 9:
                continue
            try:
                size = int(parts[4])
            except ValueError:
                size = 0
            entries.append((parts[8], size, parts[0], " ".join(parts[5:8])))
        locked = _is_locked(p)
    rows = _children(entries, cwd, filt, sort)
    _say({
        "ok": True,
        "path": str(p.resolve()),
        "name": p.name,
        "bytes": p.stat().st_size,
        "count": len(entries),
        "cwd": cwd,
        "locked": bool(locked),
        "entries": rows,
    })


def _stem(archive: Path) -> str:
    stem = archive.name
    for suf in (".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tgz", ".tbz2", ".txz", ".tzst"):
        if stem.lower().endswith(suf):
            return stem[: -len(suf)] or archive.name
    return archive.stem or archive.name


def _unique(parent: Path, name: str) -> Path:
    """`name`, or `name (2)`, `name (3)` ... for a folder that does not exist yet."""
    cand = parent / name
    n = 2
    while os.path.lexists(cand):
        cand = parent / f"{name} ({n})"
        n += 1
    return cand


def _unique_file(parent: Path, name: str) -> Path:
    cand = parent / name
    if not os.path.lexists(cand):
        return cand
    stem, ext = name, ""
    if "." in name and not name.startswith("."):
        stem, ext = name.rsplit(".", 1)
        ext = "." + ext
    n = 2
    while True:
        cand = parent / f"{stem} ({n}){ext}"
        if not os.path.lexists(cand):
            return cand
        n += 1


def _members(p: Path, pw: str) -> list[str]:
    """Names inside the archive, for the clash check (no extraction)."""
    if pw or p.suffix.lower() in SEVENZ_ONLY:
        _rc, entries, _enc, _e = _list_7z(p, pw)
        return [e[0] for e in entries]
    rc, out, _err = _run([TAR, "-tf", str(p)], timeout=60)
    return out.splitlines() if rc == 0 else []


def _clashes(dest: Path, names: list[str], only: list[str]) -> list[str]:
    hits = []
    for raw in names:
        rel = raw[2:] if raw.startswith("./") else raw
        if not rel or rel.startswith("/") or ".." in Path(rel).parts:
            continue
        if only and not any(rel.rstrip("/") == m.rstrip("/") or rel.startswith(m.rstrip("/") + "/") for m in only):
            continue
        if raw.endswith("/"):
            continue                    # a folder alone only merges
        t = dest / rel
        if os.path.lexists(t):
            hits.append(rel)
    return hits


def _extract_to(p: Path, stage: Path, only: list[str], pw: str, locked: bool) -> tuple[str, str]:
    """Unpack into `stage`. Returns ("", "") or (kind, sentence)."""
    use7z = bool(pw) or p.suffix.lower() in SEVENZ_ONLY or (locked and bool(SEVENZ))
    if use7z:
        if not SEVENZ:
            return "other", "This kind of archive needs 7-Zip, which is not installed."
        cmd = [SEVENZ, "x", "-y", "-aoa", f"-o{stage}", str(p)] + [m.rstrip("/") for m in only]
        rc, out, err = _run(cmd, timeout=900, stdin_text=(pw + "\n") if pw else "\n")
        if rc != 0:
            low = (out + err).lower()
            if "wrong password" in low or (pw and "data error" in low):
                return "wrongpw", "That password did not work."
            if not pw and ("enter password" in low or "encrypted" in low or "data error" in low):
                return "password", "This archive is locked with a password."
            return _plain(out + err)
        return "", ""
    if p.suffix.lower() == ".zip" and SEVENZ:
        # bsdtar happily unpacks a cut-off zip and says nothing: test it first
        rc, out, err = _run([SEVENZ, "t", str(p)], timeout=900)
        if rc != 0:
            return "damaged", "This archive looks damaged, so it was not unpacked."
    rc, out, err = _run([TAR, "-xf", str(p), "-C", str(stage)] + list(only), timeout=900)
    if rc != 0:
        return _plain(err)
    return "", ""


def _merge(src: Path, dst: Path, policy: str, tally: dict) -> None:
    """Move everything from `src` into `dst`, never losing a file that was
    already there unless the policy says replace."""
    dst.mkdir(parents=True, exist_ok=True)
    for ent in sorted(os.scandir(src), key=lambda e: e.name):
        s = Path(ent.path)
        d = dst / ent.name
        if not os.path.lexists(d):
            os.rename(s, d)
            tally["new"] += 1
            continue
        s_dir = ent.is_dir(follow_symlinks=False)
        d_dir = d.is_dir() and not d.is_symlink()
        if s_dir and d_dir:
            _merge(s, d, policy, tally)
            continue
        if policy == "replace" and not d_dir and not s_dir:
            os.replace(s, d)
            tally["replaced"] += 1
        elif policy == "both" or policy == "replace":
            # keep both (also when a file and a folder meet: never replace a whole folder)
            os.rename(s, _unique_file(dst, ent.name))
            tally["renamed"] += 1
        else:                                   # skip, or anything unknown: the safe one
            tally["skipped"] += 1


def cmd_extract(path: str, mode: str = "fresh", dest: str = "", policy: str = "ask", *only: str) -> None:
    if not TAR:
        _say({"ok": False, "error": "Archive needs bsdtar, which is not installed."})
        return
    p = Path(path).expanduser()
    if not p.is_file():
        _say({"ok": False, "error": "That archive is not there any more."})
        return
    pw = _pw()
    only_l = [o for o in only if o]
    locked = True if pw else _is_locked(p)
    if locked and not pw:
        _say({"ok": False, "password": True, "error": "This archive is locked with a password."})
        return
    target = None
    if mode == "into":
        target = Path(dest).expanduser()
        if not target.is_dir():
            _say({"ok": False, "error": "That folder is not there."})
            return
        if not os.access(target, os.W_OK):
            _say({"ok": False, "error": "You do not have permission to write in that folder."})
            return
        if policy == "ask":
            hits = _clashes(target, _members(p, pw), only_l)
            if hits:
                _say({"ok": False, "clash": True, "count": len(hits), "names": hits[:5], "dest": str(target)})
                return
            policy = "both"            # nothing clashes, so any policy is the same
        parent = target
    else:
        parent = p.parent
        if not os.access(parent, os.W_OK):
            _say({"ok": False, "error": "You do not have permission to write in that folder."})
            return
    try:
        stage = Path(tempfile.mkdtemp(prefix=".nyxus-unpack-", dir=str(parent)))
    except OSError as e:
        _say({"ok": False, "error": _plain(str(e))[1]})
        return
    kind, msg = _extract_to(p, stage, only_l, pw, locked)
    if msg:
        shutil.rmtree(stage, ignore_errors=True)       # our own half-unpacked scratch folder
        _say({"ok": False, "error": msg, "password": kind in ("password", "wrongpw"), "wrong": kind == "wrongpw"})
        return
    tally = {"new": 0, "skipped": 0, "renamed": 0, "replaced": 0}
    final = parent
    try:
        if mode == "into":
            _merge(stage, target, policy, tally)
            final = target
        else:
            final = _unique(parent, _stem(p))
            os.rename(stage, final)          # atomic: the folder is new, so nothing can be overwritten
            tally["new"] = sum(len(f) for _r, _d, f in os.walk(final))
    except OSError as e:
        _say({"ok": False, "error": _plain(str(e))[1]})
        return
    finally:
        if stage.exists():
            shutil.rmtree(stage, ignore_errors=True)   # leftovers of our own scratch folder
    _say({"ok": True, "dest": str(final), **tally})


def cmd_pickdest() -> None:
    try:
        r = subprocess.run(["zenity", "--file-selection", "--directory", "--title=Unpack into which folder?"],
                           capture_output=True, text=True, timeout=300, stdin=subprocess.DEVNULL)
        path = (r.stdout or "").strip()
    except Exception:  # noqa: BLE001
        path = ""
    _say({"ok": bool(path) and Path(path).is_dir(), "path": path})


def cmd_pick() -> None:
    try:
        r = subprocess.run(
            ["zenity", "--file-selection", "--title=Open an archive",
             "--file-filter=Archives | *.zip *.tar *.tar.gz *.tgz *.tar.xz *.txz *.tar.bz2 *.tbz2 *.tar.zst *.7z *.rar *.gz *.xz *.bz2"],
            capture_output=True, text=True, timeout=300, stdin=subprocess.DEVNULL,
        )
        path = (r.stdout or "").strip()
    except Exception:  # noqa: BLE001
        path = ""
    if path and Path(path).is_file():
        cmd_list(path)
    else:
        _say({"ok": False, "entries": [], "cancelled": True})


def cmd_compress(folder: str) -> None:
    if not folder:
        # no folder given: ask for one (the UI's "Create archive")
        try:
            r = subprocess.run(["zenity", "--file-selection", "--directory",
                                "--title=Choose a folder to archive"],
                               capture_output=True, text=True, timeout=300, stdin=subprocess.DEVNULL)
            folder = (r.stdout or "").strip()
        except Exception:  # noqa: BLE001
            folder = ""
        if not folder:
            _say({"ok": False, "cancelled": True, "error": ""})
            return
    src = Path(folder).expanduser()
    if not src.is_dir():
        _say({"ok": False, "error": "That is not a folder."})
        return
    if not TAR:
        _say({"ok": False, "error": "Archive needs bsdtar, which is not installed."})
        return
    out = src.parent / (src.name + ".tar.gz")
    n = 2
    while out.exists():          # never overwrite an existing archive
        out = src.parent / (f"{src.name} ({n}).tar.gz")
        n += 1
    rc, _o, err = _run([TAR, "-czf", str(out), "-C", str(src.parent), src.name], timeout=900)
    if rc != 0:
        try:
            out.unlink()                 # the half-written archive we just made
        except OSError:
            pass
    _say({"ok": rc == 0, "path": str(out),
          "error": "" if rc == 0 else _plain(err, "make")[1].replace("unpacked", "made")})


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "pick"
    args = sys.argv[2:]
    if op == "list" and args:
        cmd_list(args[0], args[1] if len(args) > 1 else "",
                 args[2] if len(args) > 2 else "",
                 args[3] if len(args) > 3 else "name")
    elif op == "extract" and args:
        cmd_extract(args[0], args[1] if len(args) > 1 else "fresh",
                    args[2] if len(args) > 2 else "", args[3] if len(args) > 3 else "ask", *args[4:])
    elif op == "pickdest":
        cmd_pickdest()
    elif op == "compress":
        cmd_compress(args[0] if args else "")
    else:
        cmd_pick()
