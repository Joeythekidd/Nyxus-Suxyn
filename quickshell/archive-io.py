#!/usr/bin/env python3
"""archive-io.py — the engine behind Archive.qml, and the door Files / the desktop / scripts call.

Every verb prints JSON. Short verbs print ONE object. Long verbs (extract, create, add, delete,
rename, mkdir, test) stream one object per line while they work:
    {"p": 0.42, "f": "docs/a.txt"}            progress 0..1 and the file being worked on
and end with one line that has "done": true and the answer. SIGTERM (the window's Cancel) stops
cleanly: the helper kills its tool, removes only what THIS run created (its scratch folder or the
half-written new archive) and answers {"done": true, "ok": false, "cancelled": true}.

A password, when there is one, comes in through $NYXUS_ARCH_PW (never the command line, so it is
never in a process list) and is handed to 7-Zip on stdin.

  formats                                    what can be opened / made on this machine
  list <archive>                             the whole table of contents + the archive's facts
  extract <archive> [--mode smart|folder|into] [--dest DIR] [--policy ask|replace|skip|both|newer]
          [--base PREFIX] [member ...]       unpack (all, or the members named). NEVER overwrites
                                             unless the policy says replace/newer; "ask" reports
                                             the clashes ({"clash": true}) and writes nothing.
  test <archive>                             read every member and check it (CRC / stream)
  create --out PATH --format F [--level 0-9] [--names] [--split BYTES] <source ...>
                                             F = zip 7z tar tar.gz tar.bz2 tar.xz tar.zst
  add <archive> [--into PREFIX] [--policy ask|replace|both|skip] <source ...>
  delete <archive> <member ...>              remove members (a folder takes its contents)
  rename <archive> <old member> <new member>
  mkdir <archive> <member path>
  peek <archive> <member>                    unpack one member to the cache for preview/open
  stage <archive> [--base PREFIX] <member ...>  unpack members to the cache (drag out, copy, open)
  pick | pickfiles [start] | pickdir [start] the shell's file chooser (Files) or zenity
  recent [add PATH]                          the recently opened archives
  places                                     quick extract destinations (Downloads, Desktop ...)

Old forms still work: `extract <archive> fresh` and `extract <archive> into <dir> <policy> [m ...]`,
`compress <folder>`.
"""
from __future__ import annotations

import argparse
import errno
import hashlib
import importlib.util
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
from pathlib import Path
from urllib.parse import quote

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)

TAR = shutil.which("bsdtar") or shutil.which("tar")
SEVENZ = shutil.which("7z") or shutil.which("7zz")
HOME = Path(os.environ.get("HOME") or str(Path.home()))
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or (HOME / ".cache")) / "nyxus" / "archive"
CONF = Path(os.environ.get("XDG_CONFIG_HOME") or (HOME / ".config")) / "nyxus"
RECENT = CONF / "archive-recent.json"

TAR_KINDS = ("tar", "tar.gz", "tar.bz2", "tar.xz", "tar.zst")
EDIT_7Z = ("zip", "7z")                      # 7-Zip updates these in place
CREATE = ("zip", "7z", "tar", "tar.gz", "tar.bz2", "tar.xz", "tar.zst")
LABEL = {"zip": "ZIP", "7z": "7z", "rar": "RAR", "tar": "TAR", "tar.gz": "TAR · gzip",
         "tar.bz2": "TAR · bzip2", "tar.xz": "TAR · xz", "tar.zst": "TAR · zstd", "gz": "gzip",
         "bz2": "bzip2", "xz": "xz", "zst": "zstd", "iso": "ISO image", "other": "Archive"}
SUFFIX = {"zip": ".zip", "7z": ".7z", "tar": ".tar", "tar.gz": ".tar.gz", "tar.bz2": ".tar.bz2",
          "tar.xz": ".tar.xz", "tar.zst": ".tar.zst"}
STEM_SUFFIXES = (".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tgz", ".tbz2", ".tbz", ".txz",
                 ".tzst", ".tar", ".zip", ".7z", ".rar", ".gz", ".bz2", ".xz", ".zst", ".iso",
                 ".jar", ".cab")
TEXT_EXT = {"txt", "md", "markdown", "rst", "log", "csv", "tsv", "json", "xml", "yaml", "yml", "toml",
            "ini", "cfg", "conf", "py", "js", "ts", "qml", "c", "h", "cpp", "hpp", "rs", "go", "java",
            "kt", "sh", "bash", "zsh", "fish", "html", "htm", "css", "scss", "sql", "lua", "rb", "pl",
            "php", "desktop", "service", "srt", "vtt", "tex", "diff", "patch", "nfo", "gitignore"}
IMAGE_EXT = {"png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "ico", "avif", "tif", "tiff"}


class Cancelled(Exception):
    pass


_CHILD: list = []          # the tool running right now, so a cancel can stop it
_CLEAN: list = []          # paths THIS run created and must remove if it does not finish


def _on_term(_sig, _frm):
    raise Cancelled()


signal.signal(signal.SIGTERM, _on_term)
signal.signal(signal.SIGINT, _on_term)


def say(obj: dict) -> None:
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


STREAM = True        # long verbs stream progress lines; one-answer verbs (list, peek, stage, pick) do not


class Progress:
    """Throttled progress lines (about 12 a second)."""

    def __init__(self, total: int = 0):
        self.total = max(1, int(total or 0))
        self.done = 0
        self.last = 0.0

    def frac(self, f: float, name: str = "") -> None:
        if not STREAM:
            return
        now = time.monotonic()
        if now - self.last < 0.08 and f < 1:
            return
        self.last = now
        say({"p": round(max(0.0, min(1.0, f)), 4), "f": name})

    def add(self, n: int, name: str = "") -> None:
        self.done += n
        self.frac(self.done / self.total, name)


def _pw() -> str:
    return os.environ.get("NYXUS_ARCH_PW", "")


def _run(cmd, timeout=120, stdin_text=None, cwd=None):
    """Run a helper. It never reads the keyboard (a tool that asks for a password would hang):
    stdin is /dev/null or the text we give it."""
    try:
        p = subprocess.Popen(cmd, stdin=subprocess.PIPE if stdin_text is not None else subprocess.DEVNULL,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, cwd=cwd)
        _CHILD.append(p)
        try:
            out, err = p.communicate(input=stdin_text, timeout=timeout)
        except Cancelled:
            p.kill()
            raise
        finally:
            if p in _CHILD:
                _CHILD.remove(p)
        return p.returncode, out or "", err or ""
    except subprocess.TimeoutExpired:
        p.kill()
        return 124, "", "timed out"
    except Cancelled:
        raise
    except Exception as e:  # noqa: BLE001
        return 1, "", str(e)


_PCT = re.compile(r"(\d{1,3})%(?:\s+\d+)?(?:\s+[-+UDRT=]\s+(.*))?")


def _run7(args, pw_lines: str = "", prog: Progress | None = None, cwd=None):
    """7-Zip with its progress stream (-bsp1) parsed into our progress lines.
    Returns (rc, text) where text holds the error stream and the tail of stdout."""
    cmd = [SEVENZ] + args + ["-bsp1", "-bso1", "-bse2", "-bb0"]
    p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, cwd=cwd)
    _CHILD.append(p)
    err_chunks: list = []

    def drain_err():
        for chunk in iter(lambda: p.stderr.read(4096), b""):
            err_chunks.append(chunk)

    t = threading.Thread(target=drain_err, daemon=True)
    t.start()
    try:
        try:
            p.stdin.write((pw_lines or "\n").encode())
            p.stdin.close()
        except (BrokenPipeError, OSError):
            pass
        tail = ""
        buf = b""
        while True:
            chunk = p.stdout.read(512)
            if not chunk:
                break
            buf += chunk
            parts = re.split(rb"[\b\r\n]+", buf)
            buf = parts.pop()
            for part in parts:
                s = part.decode("utf-8", "replace").strip()
                if not s:
                    continue
                m = _PCT.match(s)
                if m and prog is not None:
                    prog.frac(int(m.group(1)) / 100.0, (m.group(2) or "").strip())
                elif not m:
                    tail = (tail + "\n" + s)[-1500:]
        p.wait()
        t.join(timeout=2)
    except Cancelled:
        p.kill()
        raise
    finally:
        if p in _CHILD:
            _CHILD.remove(p)
    err = b"".join(err_chunks).decode("utf-8", "replace")
    return p.returncode, (err + "\n" + tail)[-3000:]


def _plain(err: str, what: str = "unpack") -> tuple:
    """(kind, sentence). kind: password | wrongpw | space | perm | damaged | slow | other."""
    low = (err or "").lower()
    if "wrong password" in low:
        return "wrongpw", "That password did not work."
    if "passphrase" in low or "encrypted" in low or "password" in low:
        return "password", "This archive is locked with a password."
    if "no space left" in low or "disk full" in low:
        return "space", "There is not enough room on the drive for this."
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
                              "failed to read", "inconsistent", "can't open as archive", "headers error")):
        return "damaged", "This file is damaged, or it is not an archive Archive can open."
    return "other", {"unpack": "This archive could not be unpacked.", "read": "This archive could not be read.",
                     "make": "The archive could not be made.", "change": "The archive could not be changed."
                     }.get(what, "That did not work.")


# ── what kind of archive is it ────────────────────────────────────────────────────────────────

def volumes(p: Path) -> list:
    """All the parts of a split set (name.001, name.002 ...), or [p]."""
    m = re.match(r"^(.*)\.(\d{3})$", p.name)
    if not m:
        return [p]
    base, out, n = m.group(1), [], 1
    while True:
        q = p.parent / f"{base}.{n:03d}"
        if not q.is_file():
            break
        out.append(q)
        n += 1
    return out or [p]


class Concat:
    """The parts of a split set read as one seekable file."""

    def __init__(self, parts):
        self.parts = [Path(x) for x in parts]
        self.sizes = [q.stat().st_size for q in self.parts]
        self.total = sum(self.sizes)
        self.pos = 0
        self.fhs = {}

    def readable(self):
        return True

    def seekable(self):
        return True

    def writable(self):
        return False

    def tell(self):
        return self.pos

    def seek(self, off, whence=0):
        self.pos = off if whence == 0 else (self.pos + off if whence == 1 else self.total + off)
        self.pos = max(0, self.pos)
        return self.pos

    def read(self, n=-1):
        if n is None or n < 0:
            n = self.total - self.pos
        out = bytearray()
        while n > 0 and self.pos < self.total:
            acc = 0
            for i, sz in enumerate(self.sizes):
                if self.pos < acc + sz:
                    fh = self.fhs.get(i) or open(self.parts[i], "rb")
                    self.fhs[i] = fh
                    fh.seek(self.pos - acc)
                    chunk = fh.read(min(n, acc + sz - self.pos))
                    out += chunk
                    self.pos += len(chunk)
                    n -= len(chunk)
                    break
                acc += sz
            else:
                break
        return bytes(out)

    def close(self):
        for fh in self.fhs.values():
            fh.close()
        self.fhs = {}


def _head(p: Path, n: int = 600) -> bytes:
    try:
        with open(volumes(p)[0], "rb") as fh:
            return fh.read(n)
    except OSError:
        return b""


def _inner_is_tar(opener) -> bool:
    try:
        with opener() as fh:
            blk = fh.read(512)
        return len(blk) >= 262 and blk[257:262] == b"ustar"
    except Exception:  # noqa: BLE001
        return False


def detect(p: Path) -> str:
    h = _head(p)
    name = p.name.lower()
    parts = volumes(p)
    if h.startswith(b"7z\xbc\xaf\x27\x1c"):
        return "7z"
    if h.startswith(b"Rar!\x1a\x07"):
        return "rar"
    if h[:4] in (b"PK\x03\x04", b"PK\x05\x06", b"PK\x07\x08", b"PK00"):
        return "zip"
    if len(h) >= 262 and h[257:262] == b"ustar":
        return "tar"

    def raw():
        return Concat(parts) if len(parts) > 1 else open(p, "rb")

    if h.startswith(b"\x1f\x8b"):
        import gzip
        return "tar.gz" if _inner_is_tar(lambda: gzip.GzipFile(fileobj=raw())) else "gz"
    if h.startswith(b"BZh"):
        import bz2
        return "tar.bz2" if _inner_is_tar(lambda: bz2.BZ2File(raw())) else "bz2"
    if h.startswith(b"\xfd7zXZ\x00"):
        import lzma
        return "tar.xz" if _inner_is_tar(lambda: lzma.LZMAFile(raw())) else "xz"
    if h.startswith(b"\x28\xb5\x2f\xfd"):
        try:
            from compression import zstd as _z  # Python 3.14
            return "tar.zst" if _inner_is_tar(lambda: _z.ZstdFile(raw())) else "zst"
        except ImportError:
            return "tar.zst" if re.search(r"\.(tar\.zst|tzst)(\.\d{3})?$", name) else "zst"
    if name.endswith((".iso", ".img")):
        return "iso"
    return "other"


def editable(kind: str) -> tuple:
    if kind in EDIT_7Z:
        return (bool(SEVENZ), "" if SEVENZ else "Changing this archive needs 7-Zip, which is not installed.")
    if kind in TAR_KINDS:
        return (True, "")
    if kind == "rar":
        return (False, "RAR archives can be opened and unpacked, but not changed.")
    return (False, "This kind of archive can be opened and unpacked, but not changed.")


IS_COPY = "This archive is inside another one. Unpack it to change it."


def in_cache(p: Path) -> bool:
    """A copy this app unpacked for itself. It is thrown away after two days, so it must never be changed."""
    try:
        return p.resolve().is_relative_to(CACHE.resolve())
    except OSError:
        return True


# ── listing ───────────────────────────────────────────────────────────────────────────────────

def _epoch(s: str) -> int:
    s = (s or "").strip()
    for fmt in ("%Y-%m-%d %H:%M:%S", "%Y-%m-%d %H:%M"):
        try:
            return int(time.mktime(time.strptime(s[:19] if "S" in fmt else s[:16], fmt)))
        except ValueError:
            continue
    return 0


def _list_7z(p: Path, pw: str):
    """(rc, entries, meta, text). entries = dicts in the wire format."""
    if not SEVENZ:
        return 1, [], {}, "7z missing"
    rc, out, err = _run([SEVENZ, "l", "-slt", "-sccUTF-8", str(p)], timeout=300,
                        stdin_text=(pw + "\n") if pw else "\n")
    entries, meta, cur, seen = [], {}, {}, False
    for line in out.splitlines() + [""]:
        if line.startswith("----------"):
            seen = True
            meta = dict(cur)
            cur = {}
            continue
        if not line.strip():
            if seen and cur.get("Path") is not None:
                path = cur["Path"].replace("\\", "/").strip("/")
                attr = (cur.get("Attributes") or "")
                is_dir = cur.get("Folder") == "+" or attr.startswith("D")
                try:
                    size = int(cur.get("Size") or 0)
                except ValueError:
                    size = 0
                try:
                    packed = int(cur.get("Packed Size")) if cur.get("Packed Size", "") != "" else -1
                except ValueError:
                    packed = -1
                if path:
                    entries.append({"p": path, "d": 1 if is_dir else 0, "s": size, "c": packed,
                                    "t": _epoch(cur.get("Modified") or ""),
                                    "e": 1 if cur.get("Encrypted") == "+" else 0,
                                    "m": cur.get("Method") or "", "k": cur.get("CRC") or "",
                                    "l": cur.get("Symbolic Link") or ""})
            if not seen and cur:
                pass
            if seen:
                cur = {}
            continue
        if " = " in line:
            k, v = line.split(" = ", 1)
            cur[k.strip()] = v.strip()
        elif line.endswith(" ="):
            cur[line[:-2].strip()] = ""
    return rc, entries, meta, (err + out)[-1500:]


def _tar_open(p: Path, stream: bool = False):
    parts = volumes(p)
    src = Concat(parts) if len(parts) > 1 else None
    mode = "r|*" if stream else "r:*"
    if src is not None:
        return tarfile.open(fileobj=src, mode=mode)
    try:
        return tarfile.open(str(p), mode=mode)
    except tarfile.CompressionError:
        # an older Python without zstd: decompress through the zstd tool, as a stream
        zs = shutil.which("zstd")
        if not zs:
            raise
        proc = subprocess.Popen([zs, "-dcq", str(p)], stdout=subprocess.PIPE, stdin=subprocess.DEVNULL)
        _CHILD.append(proc)
        return tarfile.open(fileobj=proc.stdout, mode="r|")


def _list_tar(p: Path):
    out = []
    with _tar_open(p) as tf:
        for ti in tf:
            name = ti.name.lstrip("./") if ti.name.startswith("./") else ti.name
            name = name.strip("/")
            if not name:
                continue
            out.append({"p": name, "d": 1 if ti.isdir() else 0, "s": ti.size if ti.isfile() else 0, "c": -1,
                        "t": int(ti.mtime or 0), "e": 0, "m": "", "k": "",
                        "l": ti.linkname if (ti.issym() or ti.islnk()) else ""})
    return out


def _with_parents(entries: list) -> list:
    have = {e["p"] for e in entries}
    extra = []
    for e in entries:
        parts = e["p"].split("/")
        for i in range(1, len(parts)):
            d = "/".join(parts[:i])
            if d not in have:
                have.add(d)
                extra.append({"p": d, "d": 1, "s": 0, "c": -1, "t": 0, "e": 0, "m": "", "k": "", "l": ""})
    # one row per path (a tar can hold the same name twice; the last one wins on unpack)
    seen, out = {}, []
    for e in entries + extra:
        if e["p"] in seen:
            out[seen[e["p"]]] = e
        else:
            seen[e["p"]] = len(out)
            out.append(e)
    return out


def read_table(p: Path, pw: str):
    """(ok, kind, entries, meta, error dict). Shared by list / extract / test / edit verbs."""
    kind = detect(p)
    if kind in TAR_KINDS:
        try:
            return True, kind, _with_parents(_list_tar(p)), {}, {}
        except Cancelled:
            raise
        except Exception as e:  # noqa: BLE001
            return False, kind, [], {}, {"error": _plain(str(e), "read")[1]}
    if not SEVENZ:
        return False, kind, [], {}, {"error": "This kind of archive needs 7-Zip, which is not installed."}
    first = volumes(p)[0]
    rc, entries, meta, text = _list_7z(first, pw)
    low = text.lower()
    if rc != 0 and entries:
        meta["_damaged"] = True
    if rc != 0 and not entries:
        if "wrong password" in low or "cannot open encrypted archive" in low or "enter password" in low \
                or ("encrypted" in low and kind in ("7z", "rar", "zip")):
            return False, kind, [], {}, {"password": True, "wrong": bool(pw),
                                         "error": "That password did not work." if pw
                                         else "This archive is locked with a password.", "names": True}
        return False, kind, [], {}, {"error": _plain(text, "read")[1]}
    if kind in ("gz", "bz2", "xz", "zst") and len(entries) == 1 and entries[0]["s"] == 0:
        entries[0]["s"] = -1          # the stream does not say how big it unpacks to
    return True, kind, _with_parents(entries), meta, {}


def _top_rows(entries: list) -> list:
    """The first Archive's `entries`: the top level, as name/member/size/mode/when/dir (Files reads these)."""
    out = []
    for e in entries:
        if "/" in e["p"]:
            continue
        size = e["s"] if not e["d"] else sum(max(0, x["s"]) for x in entries if x["p"].startswith(e["p"] + "/") and not x["d"])
        out.append({"name": e["p"], "member": e["p"], "size": size, "mode": "d" if e["d"] else "-",
                    "when": time.strftime("%Y-%m-%d %H:%M", time.localtime(e["t"])) if e["t"] else "", "dir": bool(e["d"])})
    out.sort(key=lambda r: (not r["dir"], r["name"].lower()))
    return out


def cmd_list(path: str, full: bool = False) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        say({"ok": False, "error": "That archive is not there any more.", "path": str(p)})
        return
    pw = _pw()
    ok, kind, entries, meta, err = read_table(p, pw)
    if not ok:
        say({"ok": False, "path": str(p), "kind": kind, **err})
        return
    parts = volumes(p)
    st = p.stat()
    files = [e for e in entries if not e["d"]]
    enc = any(e["e"] for e in entries)
    names_hidden = kind == "7z" and bool(pw) and _names_need_pw(volumes(p)[0])
    copy = in_cache(p)
    can, why = (False, IS_COPY) if copy else editable(kind)
    method = meta.get("Method") or ""
    if not method and kind in TAR_KINDS:
        method = {"tar": "Stored", "tar.gz": "Deflate", "tar.bz2": "BZip2", "tar.xz": "LZMA2",
                  "tar.zst": "Zstandard"}[kind]
    if not method:
        ms = sorted({e["m"].split(":")[0] for e in files if e["m"]})
        method = " ".join(ms[:3])
    say({
        "ok": True, "path": str(p.resolve()), "name": p.name, "dir": str(p.resolve().parent),
        "kind": kind, "label": LABEL.get(kind, "Archive"),
        "bytes": sum(q.stat().st_size for q in parts), "mtime": int(st.st_mtime),
        "volumes": len(parts), "method": method,
        "solid": meta.get("Solid") == "+", "comment": meta.get("Comment", ""),
        "locked": enc or names_hidden, "namesHidden": names_hidden,
        "copy": copy, "editable": can and not (len(parts) > 1), "readOnlyWhy": why if not can else
        ("Split archives can be opened and unpacked, but not changed." if len(parts) > 1 else ""),
        "count": len(entries), "files": len(files), "folders": len(entries) - len(files),
        "unpacked": sum(max(0, e["s"]) for e in files),
        "cwd": "",
        "warning": "This archive looks damaged or cut off, so some files may be missing. Test shows which."
                   if meta.get("_damaged") else "",
        "entries": _top_rows(entries),
        **({"all": entries} if full else {}),
    })


def _names_need_pw(p: Path) -> bool:
    """True when the 7z cannot even be listed without its password (names are hidden)."""
    rc, entries, _meta, text = _list_7z(p, "")
    return not entries and ("encrypted" in text.lower() or "password" in text.lower())


# ── unpacking ─────────────────────────────────────────────────────────────────────────────────

def _stem(archive: Path) -> str:
    name = re.sub(r"\.\d{3}$", "", archive.name)
    low = name.lower()
    for suf in STEM_SUFFIXES:
        if low.endswith(suf) and len(name) > len(suf):
            return name[: -len(suf)]
    return Path(name).stem or name


def _unique(parent: Path, name: str) -> Path:
    """`name`, or `name (2)`, `name (3)` … (the number goes before the extension of a file)."""
    cand = parent / name
    if not os.path.lexists(cand):
        return cand
    stem, ext = name, ""
    if "." in name.strip(".") and not name.startswith("."):
        stem, ext = name.rsplit(".", 1)
        ext = "." + ext
        if stem.lower().endswith(".tar"):
            stem, ext = stem[:-4], ".tar" + ext
    n = 2
    while True:
        cand = parent / f"{stem} ({n}){ext}"
        if not os.path.lexists(cand):
            return cand
        n += 1


def _select(entries: list, members: list) -> list:
    """The entries the user chose: a folder brings everything under it."""
    if not members:
        return entries
    ms = [m.strip("/") for m in members if m.strip("/")]
    return [e for e in entries if any(e["p"] == m or e["p"].startswith(m + "/") for m in ms)]


def _rel(member: str, base: str) -> str:
    b = base.strip("/")
    if b and (member == b or member.startswith(b + "/")):
        return member[len(b):].lstrip("/")
    return member


def _safe_rel(rel: str) -> bool:
    return bool(rel) and not rel.startswith("/") and ".." not in Path(rel).parts


def _clashes(dest: Path, chosen: list, base: str) -> list:
    hits = []
    for e in chosen:
        if e["d"]:
            continue                    # a folder alone only merges
        rel = _rel(e["p"], base)
        if not _safe_rel(rel):
            continue
        t = dest / rel
        if os.path.lexists(t):
            try:
                st = t.lstat()
                hits.append({"name": rel, "newSize": e["s"], "newTime": e["t"],
                             "oldSize": st.st_size, "oldTime": int(st.st_mtime)})
            except OSError:
                hits.append({"name": rel})
    return hits


def _listfile(names: list) -> Path:
    CACHE.mkdir(parents=True, exist_ok=True)
    fd, lf = tempfile.mkstemp(prefix=".list-", dir=str(CACHE))
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write("\n".join(names) + "\n")
    _CLEAN.append(Path(lf))
    return Path(lf)


def _unpack(p: Path, kind: str, stage: Path, chosen: list, all_: bool, pw: str, prog: Progress) -> tuple:
    """Unpack into `stage` (empty, ours). Returns ("", "") or (kind, sentence)."""
    if kind in TAR_KINDS:
        want = None if all_ else {e["p"] for e in chosen}
        total = sum(max(0, e["s"]) for e in chosen if not e["d"]) or 1
        prog.total = total
        try:
            with _tar_open(p, stream=True) as tf:
                for ti in tf:
                    nm = ti.name[2:] if ti.name.startswith("./") else ti.name
                    nm = nm.strip("/")
                    if want is not None and nm not in want:
                        continue
                    try:
                        tf.extract(ti, path=str(stage), filter="data", set_attrs=True)
                    except tarfile.FilterError:
                        continue          # an unsafe member (absolute path, .., device): skipped
                    if ti.isfile():
                        prog.add(ti.size, nm)
        except Cancelled:
            raise
        except Exception as e:  # noqa: BLE001
            return _plain(str(e))
        return "", ""
    if not SEVENZ:
        return "other", "This kind of archive needs 7-Zip, which is not installed."
    args = ["x", "-y", "-aoa", "-spd", "-sccUTF-8", "-scsUTF-8", f"-o{stage}", str(volumes(p)[0])]
    if not all_:
        args.append("@" + str(_listfile([e["p"] for e in chosen])))
    rc, text = _run7(args, (pw + "\n") if pw else "\n", prog)
    if rc != 0:
        low = text.lower()
        if "wrong password" in low:
            return "wrongpw", "That password did not work."
        if not pw and ("enter password" in low or "encrypted" in low or "data error" in low):
            return "password", "This archive is locked with a password."
        return _plain(text)
    return "", ""


_files = None


def _files_io():
    """files-io.py, loaded once: the one place that knows how a Trash may be used (only through checked open folders, never
    through a link). Only a replace needs it."""
    global _files
    if _files is None:
        spec = importlib.util.spec_from_file_location("nyxus_files_io", Path(__file__).resolve().parent / "files-io.py")
        m = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(m)
        _files = m
    return _files


def _open_drive_trash(fio, top: str):
    """The Trash of the drive mounted at `top`, open and checked, made (0700) when there is none. Raises OSError when it must
    not be used: a stick with a link there would choose where the replaced files go (T-0141, PRP-0201)."""
    *shared, own = fio._drive_bases(top)
    for base in shared:                          # $top/.Trash/<uid>, only when it is there already
        try:
            b = fio._open_drive_trash(top, base)
        except OSError:
            continue
        if b.ifd >= 0:
            return b
        b.close()
    modes = fio._mount_type(top) not in fio._NO_MODES
    fds = [os.open(top, fio._DIR_FLAGS)]
    try:
        for parent, name in ((0, own[0]), (1, "files"), (1, "info")):
            try:
                os.mkdir(name, 0o700, dir_fd=fds[parent])
            except FileExistsError:
                pass
            fds.append(fio._open_own(name, fds[parent], modes))
    finally:
        for fd in fds:
            os.close(fd)
    return fio._open_drive_trash(top, own)


def _trash(path: Path) -> None:
    """Move `path` to the freedesktop Trash with a .trashinfo, so Files can Put it Back.
    The home Trash when it is on the same drive, else $topdir/.Trash-$uid. Raises OSError."""
    fio = _files_io()
    p = Path(os.path.realpath(path.parent), path.name)
    if fio._home_trash(p):
        return
    dev = os.lstat(p).st_dev
    top = str(p.parent)
    while not os.path.ismount(top):
        top = os.path.dirname(top)
    if dev == os.stat(fio.DATA_HOME).st_dev or dev != os.stat(top).st_dev:
        raise OSError(errno.EXDEV, "no Trash for this place")       # the home Trash can not be made, or a subvolume
    b = _open_drive_trash(fio, top)
    try:
        n = 1
        while True:
            cand = fio._fit_name(p.name, "" if n == 1 else ".%d" % n, 255 - len(".trashinfo"))
            note = cand + ".trashinfo"
            n += 1
            try:
                fd = os.open(note, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600, dir_fd=b.ifd)
            except FileExistsError:
                continue
            if not b.has(cand):
                break
            os.close(fd)
            os.unlink(note, dir_fd=b.ifd)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:            # on a drive the note is relative to its top
            fh.write("[Trash Info]\nPath=%s\nDeletionDate=%s\n" % (quote(os.path.relpath(p, top)), time.strftime("%Y-%m-%dT%H:%M:%S")))
        try:
            os.rename(p, cand, dst_dir_fd=b.ffd)
        except OSError:
            os.unlink(note, dir_fd=b.ifd)
            raise
    finally:
        b.close()


def _merge(src: Path, dst: Path, policy: str, tally: dict) -> None:
    """Move everything from `src` into `dst`, never losing a file that was already there:
    replace (or newer, when the one from the archive is newer) moves the old file to the Trash
    first, so it can be put back. "cache" is this app's own unpack cache only (plain overwrite)."""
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
        both_files = not d_dir and not s_dir
        if policy == "cache" and both_files:
            os.replace(s, d)
            continue
        if policy in ("replace", "newer") and both_files:
            if policy == "newer" and s.lstat().st_mtime <= d.lstat().st_mtime + 1:
                tally["skipped"] += 1
                continue
            try:
                _trash(d)
            except OSError:
                # no Trash on that drive: keep both rather than lose the old one
                os.rename(s, _unique(dst, ent.name))
                tally["renamed"] += 1
                tally["noTrash"] = tally.get("noTrash", 0) + 1
                continue
            os.rename(s, d)
            tally["replaced"] += 1
            tally["trashed"] = tally.get("trashed", 0) + 1
        elif policy in ("both", "replace", "newer", "cache"):
            # keep both (also when a file and a folder meet: never replace a whole folder)
            os.rename(s, _unique(dst, ent.name))
            tally["renamed"] += 1
        else:                                   # skip, or anything unknown: the safe one
            tally["skipped"] += 1


def cmd_extract(a) -> None:
    p = Path(a.archive).expanduser()
    if not p.is_file():
        say({"done": True, "ok": False, "error": "That archive is not there any more."})
        return
    pw = _pw()
    ok, kind, entries, _meta, err = read_table(p, pw)
    if not ok:
        say({"done": True, "ok": False, **err})
        return
    chosen = _select(entries, a.members)
    if not chosen:
        say({"done": True, "ok": False, "error": "Nothing was chosen to unpack."})
        return
    if any(e["e"] for e in chosen) and not pw:
        say({"done": True, "ok": False, "password": True, "error": "This archive is locked with a password."})
        return
    base = (a.base or "").strip("/")
    parent = Path(a.dest).expanduser() if a.dest else p.parent
    if not parent.is_dir():
        say({"done": True, "ok": False, "error": "That folder is not there."})
        return
    if not os.access(parent, os.W_OK):
        say({"done": True, "ok": False, "error": "You do not have permission to write in that folder."})
        return
    policy = a.policy
    if a.mode == "into" and policy == "ask":
        hits = _clashes(parent, chosen, base)
        if hits:
            say({"done": True, "ok": False, "clash": True, "count": len(hits),
                 "names": [h["name"] for h in hits[:8]], "detail": hits[:8], "dest": str(parent)})
            return
        policy = "both"
    stage = Path(tempfile.mkdtemp(prefix=".nyxus-unpack-", dir=str(parent)))
    _CLEAN.append(stage)
    prog = Progress(sum(max(0, e["s"]) for e in chosen if not e["d"]))
    kind_err, msg = _unpack(p, kind, stage, chosen, not a.members, pw, prog)
    if msg:
        say({"done": True, "ok": False, "error": msg, "password": kind_err in ("password", "wrongpw"),
             "wrong": kind_err == "wrongpw"})
        return
    src = stage / base if base and (stage / base).is_dir() else stage
    tally = {"new": 0, "skipped": 0, "renamed": 0, "replaced": 0}
    if a.mode == "into":
        _merge(src, parent, policy, tally)
        final, reveal = parent, parent
    else:
        items = sorted(os.listdir(src))
        if a.mode == "smart" and len(items) == 1:
            final = _unique(parent, items[0])
            os.rename(src / items[0], final)
        else:
            final = _unique(parent, _stem(p))
            if src == stage:
                os.rename(stage, final)
                _CLEAN.remove(stage)
            else:
                os.rename(src, final)
        reveal = final
        tally["new"] = sum(len(f) for _r, _d, f in os.walk(final)) if final.is_dir() else 1
    prog.frac(1.0, "")
    say({"done": True, "ok": True, "dest": str(final), "reveal": str(reveal), "isDir": Path(final).is_dir(),
         "files": len([e for e in chosen if not e["d"]]), **tally})


# ── test ──────────────────────────────────────────────────────────────────────────────────────

def cmd_test(path: str) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        say({"done": True, "ok": False, "error": "That archive is not there any more."})
        return
    pw = _pw()
    ok, kind, entries, _meta, err = read_table(p, pw)
    if not ok:
        say({"done": True, "ok": False, **err})
        return
    files = [e for e in entries if not e["d"]]
    bad = []
    prog = Progress(sum(max(0, e["s"]) for e in files))
    if kind in TAR_KINDS:
        try:
            with _tar_open(p, stream=True) as tf:
                for ti in tf:
                    if ti.isfile():
                        fh = tf.extractfile(ti)
                        while True:
                            b = fh.read(1 << 20)
                            if not b:
                                break
                            prog.add(len(b), ti.name)
        except Cancelled:
            raise
        except Exception as e:  # noqa: BLE001
            bad.append({"name": "", "why": _plain(str(e), "read")[1]})
    else:
        if any(e["e"] for e in files) and not pw:
            say({"done": True, "ok": False, "password": True, "error": "This archive is locked with a password."})
            return
        rc, text = _run7(["t", "-sccUTF-8", str(volumes(p)[0])], (pw + "\n") if pw else "\n", prog)
        if rc != 0:
            low = text.lower()
            if "wrong password" in low:
                say({"done": True, "ok": False, "password": True, "wrong": True, "error": "That password did not work."})
                return
            for line in text.splitlines():
                m = re.search(r"(?:CRC Failed|Data Error|Unexpected end|Headers Error|ERROR)[^:]*:\s*(.*)", line)
                if m:
                    bad.append({"name": m.group(1).strip(), "why": line.split(":")[0].strip()})
            if not bad:
                bad.append({"name": "", "why": _plain(text, "read")[1]})
    say({"done": True, "ok": True, "intact": not bad, "tested": len(files), "bad": bad[:50]})


# ── making archives ───────────────────────────────────────────────────────────────────────────

class Volumes:
    """A write target that starts a new part every `split` bytes (name.001, .002 …)."""

    def __init__(self, out: Path, split: int):
        self.out, self.split, self.parts, self.fh, self.used = out, split, [], None, 0
        self._next()

    def _next(self):
        if self.fh:
            self.fh.close()
        q = Path(f"{self.out}.{len(self.parts) + 1:03d}") if self.split else self.out
        if os.path.lexists(q):
            raise OSError("A part of the new archive is already there: %s" % q.name)
        self.fh = open(q, "xb")
        _CLEAN.append(q)
        self.parts.append(q)
        self.used = 0

    def write(self, b) -> int:
        mv = memoryview(b)
        while len(mv):
            room = (self.split - self.used) if self.split else len(mv)
            if room <= 0:
                self._next()
                continue
            n = min(room, len(mv))
            self.fh.write(mv[:n])
            self.used += n
            mv = mv[n:]
        return len(b)

    def flush(self):
        self.fh.flush()

    def close(self):
        if self.fh:
            self.fh.close()
            self.fh = None


_COMP = {"tar.gz": ("pigz", "gzip"), "tar.bz2": ("pbzip2", "bzip2"), "tar.xz": ("xz",), "tar.zst": ("zstd",)}


def _compressor(fmt: str, level: int):
    tools = _COMP.get(fmt)
    if not tools:
        return None
    exe = next((shutil.which(t) for t in tools if shutil.which(t)), None)
    if not exe:
        raise OSError("Making a %s archive needs %s, which is not installed." % (LABEL[fmt], tools[-1]))
    if fmt == "tar.zst":
        lv = {0: 1, 1: 1, 2: 2, 3: 3, 4: 5, 5: 7, 6: 9, 7: 12, 8: 16, 9: 19}[level]
        return [exe, f"-{lv}", "-T0", "-q", "-c"]
    if fmt == "tar.xz":
        return [exe, f"-{level}", "-T0", "-c"]
    return [exe, f"-{max(1, level)}", "-c"]


def _walk_size(paths) -> int:
    tot = 0
    for s in paths:
        s = Path(s)
        if s.is_file() and not s.is_symlink():
            tot += s.stat().st_size
        elif s.is_dir() and not s.is_symlink():
            for r, _d, fs in os.walk(s):
                for f in fs:
                    try:
                        tot += os.lstat(os.path.join(r, f)).st_size
                    except OSError:
                        pass
    return tot


class _Counting:
    """A file wrapper that reports how much of it tarfile has read."""

    def __init__(self, fh, prog: Progress, name: str):
        self.fh, self.prog, self.name = fh, prog, name

    def read(self, n=-1):
        b = self.fh.read(n)
        self.prog.add(len(b), self.name)
        return b


def _tar_write(target, fmt: str, level: int, feed) -> None:
    """Write a tar (compressed per fmt) into `target` (a Volumes). `feed(tf)` adds the members."""
    cmd = _compressor(fmt, level)
    if cmd is None:
        with tarfile.open(fileobj=target, mode="w|", format=tarfile.PAX_FORMAT) as tf:
            feed(tf)
        return
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    _CHILD.append(proc)
    errs: list = []

    def pump():
        try:
            for chunk in iter(lambda: proc.stdout.read(1 << 20), b""):
                target.write(chunk)
        except Exception as e:  # noqa: BLE001
            errs.append(e)

    t = threading.Thread(target=pump, daemon=True)
    t.start()
    try:
        with tarfile.open(fileobj=proc.stdin, mode="w|", format=tarfile.PAX_FORMAT) as tf:
            feed(tf)
        proc.stdin.close()
        proc.wait()
        t.join()
    finally:
        if proc in _CHILD:
            _CHILD.remove(proc)
    if errs:
        raise errs[0]
    if proc.returncode != 0:
        raise OSError("The compressor stopped with an error.")


def _add_path(tf, src: Path, arc: str, prog: Progress) -> None:
    ti = tf.gettarinfo(str(src), arcname=arc)
    if ti.isfile():
        with open(src, "rb") as fh:
            tf.addfile(ti, _Counting(fh, prog, arc))
    else:
        tf.addfile(ti)
    if src.is_dir() and not src.is_symlink():
        for child in sorted(os.listdir(src)):
            _add_path(tf, src / child, arc + "/" + child, prog)


def cmd_create(a) -> None:
    fmt = a.format
    if fmt not in CREATE:
        say({"done": True, "ok": False, "error": "Archive cannot make that kind of archive."})
        return
    srcs = [Path(s).expanduser() for s in a.sources if s]
    srcs = [s for s in srcs if os.path.lexists(s)]
    if a.from_archive:
        # Convert: unpack the archive into this app's cache, then pack what came out
        src_arch = Path(a.from_archive).expanduser()
        ok, kind, entries, _meta, err = read_table(src_arch, _pw())
        if not ok:
            say({"done": True, "ok": False, **err})
            return
        CACHE.mkdir(parents=True, exist_ok=True)
        stage = Path(tempfile.mkdtemp(prefix=".convert-", dir=str(CACHE)))
        _CLEAN.append(stage)
        say({"p": 0.0, "f": "unpacking"})
        k, msg = _unpack(src_arch, kind, stage, entries, True, _pw(), Progress(1))
        if msg:
            say({"done": True, "ok": False, "error": msg, "password": k in ("password", "wrongpw"), "wrong": k == "wrongpw"})
            return
        srcs = [stage / n for n in sorted(os.listdir(stage))]
    if not srcs:
        say({"done": True, "ok": False, "error": "Nothing to put in an archive."})
        return
    names = [s.name for s in srcs]
    dup = sorted({n for n in names if names.count(n) > 1})
    if dup:
        say({"done": True, "ok": False, "error": "Two of the chosen items have the same name (“%s”). "
             "Put them in one folder first." % dup[0]})
        return
    # the NEW archive's password; the open archive's own one ($NYXUS_ARCH_PW) is only for reading it
    pw = os.environ["NYXUS_ARCH_NEWPW"] if "NYXUS_ARCH_NEWPW" in os.environ else _pw()
    if pw and fmt not in ("zip", "7z"):
        say({"done": True, "ok": False, "error": "Only ZIP and 7z archives can have a password."})
        return
    out = Path(a.out).expanduser()
    if not out.name.lower().endswith(SUFFIX[fmt]):
        out = out.with_name(out.name + SUFFIX[fmt])
    if not out.parent.is_dir():
        say({"done": True, "ok": False, "error": "The folder for the new archive is not there."})
        return
    if not os.access(out.parent, os.W_OK):
        say({"done": True, "ok": False, "error": "You do not have permission to write in that folder."})
        return
    out = _unique(out.parent, out.name)       # never overwrite an archive that is already there
    if a.split:                              # nor any part of a split set with the same name
        n = 2
        base_out = out
        while any(out.parent.glob(glob_escape(out.name) + ".[0-9][0-9][0-9]")) or os.path.lexists(out):
            stem = base_out.name[: -len(SUFFIX[fmt])]
            out = base_out.with_name(f"{stem} ({n}){SUFFIX[fmt]}")
            n += 1
    level = max(0, min(9, int(a.level)))
    total = _walk_size(srcs)
    prog = Progress(total)
    say({"p": 0.0, "f": "", "out": str(out)})
    if fmt in ("zip", "7z"):
        if not SEVENZ:
            say({"done": True, "ok": False, "error": "Making this kind of archive needs 7-Zip, which is not installed."})
            return
        args = ["a", f"-t{fmt}", f"-mx={level}", "-sccUTF-8", "-scsUTF-8", "-ssw"]
        if pw:
            args.append("-p")
            if fmt == "zip":
                args.append("-mem=AES256")
            elif a.names:
                args.append("-mhe=on")
        if a.split:
            args.append(f"-v{int(a.split)}b")
        args += [str(out)] + [str(s) for s in srcs]
        # 7-Zip writes the file(s) itself. Nothing with these names existed (checked above), so a
        # cancel or failure removes exactly what this run wrote.
        _CLEAN.append(out)
        if a.split:
            _CLEAN.append(("parts", out))
        rc, text = _run7(args, (pw + "\n" + pw + "\n") if pw else "\n", prog)
        if rc != 0:
            kind, msg = _plain(text, "make")
            say({"done": True, "ok": False, "error": msg if kind != "damaged" else
                 "One of the files could not be read, so no archive was made."})
            return
        parts = [out] if out.exists() else sorted(out.parent.glob(glob_escape(out.name) + ".[0-9][0-9][0-9]"))
    else:
        try:
            tgt = Volumes(out, int(a.split or 0))

            def feed(tf):
                for s in srcs:
                    _add_path(tf, s, s.name, prog)
            _tar_write(tgt, fmt, level, feed)
            tgt.close()
            parts = tgt.parts
        except Cancelled:
            raise
        except PermissionError as e:
            say({"done": True, "ok": False, "error": "No permission to read “%s”, so no archive was made."
                 % Path(getattr(e, "filename", "") or "").name})
            return
        except OSError as e:
            msg = str(e) if str(e).endswith(".") else _plain(str(e), "make")[1]
            say({"done": True, "ok": False, "error": msg})
            return
    # finished: these are the user's now
    _CLEAN[:] = [c for c in _CLEAN if not (c == out or c == ("parts", out) or c in parts)]
    size = sum(q.stat().st_size for q in parts if q.exists())
    say({"done": True, "ok": True, "path": str(parts[0]), "parts": [str(q) for q in parts], "bytes": size,
         "source": total, "count": len(srcs), "locked": bool(pw),
         "message": "Archive made: %s (%d item%s)" % (parts[0].name, len(srcs), "" if len(srcs) == 1 else "s")})


# ── changing an archive ───────────────────────────────────────────────────────────────────────

def _tar_rewrite(p: Path, kind: str, prog: Progress, drop=lambda n: False, rename=lambda n: n,
                 additions=None) -> None:
    """Write a new copy of a tar archive with members dropped / renamed / added, then swap it in
    (the old file is replaced only after the new one is complete)."""
    tmp = Path(tempfile.mkstemp(prefix=".%s.nyxus-new-" % p.name, dir=str(p.parent))[1])
    os.unlink(tmp)
    _CLEAN.append(tmp)
    tgt = Volumes(tmp, 0)
    level = {"tar.zst": 3, "tar.xz": 6}.get(kind, 6)

    def feed(tf):
        with _tar_open(p, stream=True) as old:
            for ti in old:
                nm = (ti.name[2:] if ti.name.startswith("./") else ti.name).strip("/")
                if not nm or drop(nm):
                    continue
                new = rename(nm)
                if new != nm:
                    ti.name = new
                    # a PAX record carries the name too, and it wins over ti.name on write
                    ti.pax_headers = {k: v for k, v in ti.pax_headers.items() if k != "path"}
                if ti.isfile():
                    tf.addfile(ti, _Counting(old.extractfile(ti), prog, nm))
                else:
                    tf.addfile(ti)
        for src, arc in (additions or []):
            if src is None:                              # a new empty folder
                ti = tarfile.TarInfo(arc)
                ti.type = tarfile.DIRTYPE
                ti.mode = 0o755
                ti.mtime = int(time.time())
                tf.addfile(ti)
            else:
                _add_path(tf, Path(src), arc, prog)
    _tar_write(tgt, kind, level, feed)
    tgt.close()
    try:
        shutil.copymode(p, tmp)
    except OSError:
        pass
    os.replace(tmp, p)
    _CLEAN.remove(tmp)


def _edit_guard(p: Path, pw: str):
    if not p.is_file():
        return None, None, {"error": "That archive is not there any more."}
    if in_cache(p):
        return None, None, {"error": IS_COPY}
    ok, kind, entries, meta, err = read_table(p, pw)
    if not ok:
        return None, None, err
    can, why = editable(kind)
    if not can:
        return None, None, {"error": why}
    if len(volumes(p)) > 1:
        return None, None, {"error": "Split archives can be opened and unpacked, but not changed."}
    if not os.access(p.parent, os.W_OK) or not os.access(p, os.W_OK):
        return None, None, {"error": "You do not have permission to change this archive."}
    return kind, (entries, meta), None


def _7z_update_flags(kind: str, meta: dict, entries: list, pw: str) -> list:
    out = []
    if pw:
        out.append("-p")
        if kind == "zip" and any("AES" in (e["m"] or "") for e in entries):
            out.append("-mem=AES256")
        if kind == "7z" and _names_need_pw_cached.get("v"):
            out.append("-mhe=on")
    return out


_names_need_pw_cached: dict = {}


def cmd_add(a) -> None:
    p = Path(a.archive).expanduser()
    pw = _pw()
    kind, tbl, err = _edit_guard(p, pw)
    if err:
        say({"done": True, "ok": False, **err})
        return
    entries, meta = tbl
    into = (a.into or "").strip("/")
    srcs = [Path(s).expanduser() for s in a.sources if s and os.path.lexists(Path(s).expanduser())]
    if not srcs:
        say({"done": True, "ok": False, "error": "Nothing to add."})
        return
    if any(str(p.resolve()) == str(s.resolve()) or str(p.resolve()).startswith(str(s.resolve()) + "/")
           for s in srcs):
        say({"done": True, "ok": False, "error": "An archive cannot be put inside itself."})
        return
    have = {e["p"] for e in entries}
    plan, hits = [], []
    for s in srcs:
        arc = (into + "/" + s.name) if into else s.name
        if arc in have:
            hits.append(s.name)
            if a.policy == "skip":
                continue
            if a.policy == "both":
                n = 2
                stem, ext = (s.name.rsplit(".", 1) + [""])[:2] if "." in s.name.strip(".") else (s.name, "")
                while True:
                    cand = f"{stem} ({n})" + (("." + ext) if ext else "")
                    arc = (into + "/" + cand) if into else cand
                    if arc not in have:
                        break
                    n += 1
        plan.append((s, arc))
    if hits and a.policy == "ask":
        say({"done": True, "ok": False, "clash": True, "count": len(hits), "names": hits[:8], "dest": into})
        return
    if not plan:
        say({"done": True, "ok": True, "added": 0, "skipped": len(hits)})
        return
    prog = Progress(_walk_size([s for s, _ in plan]))
    if kind in TAR_KINDS:
        replaced = {arc for _s, arc in plan}
        _tar_rewrite(p, kind, prog, drop=lambda n: any(n == r or n.startswith(r + "/") for r in replaced),
                     additions=plan)
    else:
        if any(e["e"] for e in entries) and not pw:
            say({"done": True, "ok": False, "password": True, "error": "This archive is locked with a password."})
            return
        CACHE.mkdir(parents=True, exist_ok=True)
        stage = Path(tempfile.mkdtemp(prefix=".add-", dir=str(CACHE)))
        _CLEAN.append(stage)
        tops = set()
        for s, arc in plan:
            link = stage / arc
            link.parent.mkdir(parents=True, exist_ok=True)
            os.symlink(str(s.resolve()), str(link))      # 7-Zip follows the link and stores the file
            tops.add(arc.split("/")[0])
        _names_need_pw_cached["v"] = kind == "7z" and pw and _names_need_pw(p)
        args = ["a", "-sccUTF-8", "-scsUTF-8", "-spd"] + _7z_update_flags(kind, meta, entries, pw) + [str(p)] + sorted(tops)
        rc, text = _run7(args, (pw + "\n" + pw + "\n") if pw else "\n", prog, cwd=str(stage))
        if rc != 0:
            say({"done": True, "ok": False, "error": _plain(text, "change")[1]})
            return
    say({"done": True, "ok": True, "added": len(plan), "skipped": len(hits) if a.policy == "skip" else 0,
         "names": [arc for _s, arc in plan][:8]})


def cmd_delete(a) -> None:
    p = Path(a.archive).expanduser()
    pw = _pw()
    kind, tbl, err = _edit_guard(p, pw)
    if err:
        say({"done": True, "ok": False, **err})
        return
    entries, meta = tbl
    gone = _select(entries, a.members)
    if not gone:
        say({"done": True, "ok": False, "error": "Those items are not in the archive."})
        return
    prog = Progress(sum(max(0, e["s"]) for e in entries))
    ms = [m.strip("/") for m in a.members]
    if kind in TAR_KINDS:
        _tar_rewrite(p, kind, prog, drop=lambda n: any(n == m or n.startswith(m + "/") for m in ms))
    else:
        _names_need_pw_cached["v"] = kind == "7z" and pw and _names_need_pw(p)
        args = ["d", "-sccUTF-8", "-scsUTF-8", "-spd"] + _7z_update_flags(kind, meta, entries, pw) + \
            [str(p), "@" + str(_listfile(sorted({e["p"] for e in gone})))]
        rc, text = _run7(args, (pw + "\n") if pw else "\n", prog)
        if rc != 0:
            say({"done": True, "ok": False, "error": _plain(text, "change")[1]})
            return
    say({"done": True, "ok": True, "removed": len([e for e in gone if not e["d"]]), "items": len(ms)})


def cmd_rename(a) -> None:
    p = Path(a.archive).expanduser()
    pw = _pw()
    kind, tbl, err = _edit_guard(p, pw)
    if err:
        say({"done": True, "ok": False, **err})
        return
    entries, meta = tbl
    old, new = a.old.strip("/"), a.new.strip("/")
    leaf = new.split("/")[-1]
    if not leaf or leaf in (".", "..") or "\\" in leaf:
        say({"done": True, "ok": False, "error": "That name cannot be used."})
        return
    have = {e["p"] for e in entries}
    if old not in have:
        say({"done": True, "ok": False, "error": "That item is not in the archive."})
        return
    if new in have and new != old:
        say({"done": True, "ok": False, "error": "Something named “%s” is already there." % leaf})
        return
    if new == old:
        say({"done": True, "ok": True, "renamed": 0})
        return
    prog = Progress(sum(max(0, e["s"]) for e in entries))
    if kind in TAR_KINDS:
        def ren(n):
            if n == old:
                return new
            if n.startswith(old + "/"):
                return new + n[len(old):]
            return n
        _tar_rewrite(p, kind, prog, rename=ren)
    else:
        _names_need_pw_cached["v"] = kind == "7z" and pw and _names_need_pw(p)
        args = ["rn", "-sccUTF-8", "-scsUTF-8", "-spd"] + _7z_update_flags(kind, meta, entries, pw) + [str(p), old, new]
        rc, text = _run7(args, (pw + "\n") if pw else "\n", prog)
        if rc != 0:
            say({"done": True, "ok": False, "error": _plain(text, "change")[1]})
            return
    say({"done": True, "ok": True, "renamed": 1, "path": new})


def cmd_mkdir(a) -> None:
    p = Path(a.archive).expanduser()
    pw = _pw()
    kind, tbl, err = _edit_guard(p, pw)
    if err:
        say({"done": True, "ok": False, **err})
        return
    entries, meta = tbl
    new = a.member.strip("/")
    if not new or ".." in new.split("/"):
        say({"done": True, "ok": False, "error": "That name cannot be used."})
        return
    if new in {e["p"] for e in entries}:
        say({"done": True, "ok": False, "error": "Something with that name is already there."})
        return
    prog = Progress(sum(max(0, e["s"]) for e in entries))
    if kind in TAR_KINDS:
        _tar_rewrite(p, kind, prog, additions=[(None, new)])
    else:
        CACHE.mkdir(parents=True, exist_ok=True)
        stage = Path(tempfile.mkdtemp(prefix=".add-", dir=str(CACHE)))
        _CLEAN.append(stage)
        (stage / new).mkdir(parents=True)
        _names_need_pw_cached["v"] = kind == "7z" and pw and _names_need_pw(p)
        args = ["a", "-sccUTF-8", "-scsUTF-8", "-spd"] + _7z_update_flags(kind, meta, entries, pw) + \
            [str(p), new]
        rc, text = _run7(args, (pw + "\n" + pw + "\n") if pw else "\n", prog, cwd=str(stage))
        if rc != 0:
            say({"done": True, "ok": False, "error": _plain(text, "change")[1]})
            return
    say({"done": True, "ok": True, "path": new})


# ── the cache: preview, open, drag out, copy ──────────────────────────────────────────────────

def _cache_dir(p: Path) -> Path:
    st = p.stat()
    key = hashlib.sha1(f"{p.resolve()}|{st.st_mtime_ns}|{st.st_size}".encode()).hexdigest()[:16]
    return CACHE / key


def _prune_cache() -> None:
    """This app's own unpack cache: folders it made that are older than two days go."""
    try:
        now = time.time()
        for d in CACHE.iterdir():
            if d.is_dir() and re.fullmatch(r"[0-9a-f]{16}", d.name) and now - d.stat().st_mtime > 2 * 86400:
                shutil.rmtree(d, ignore_errors=True)
    except OSError:
        pass


def _stage_members(p: Path, pw: str, members: list, base: str):
    ok, kind, entries, _meta, err = read_table(p, pw)
    if not ok:
        return None, err
    chosen = _select(entries, members)
    if not chosen:
        return None, {"error": "Those items are not in the archive."}
    root = _cache_dir(p)
    root.mkdir(parents=True, exist_ok=True)
    os.utime(root)
    full = root / "all"
    need = [e for e in chosen if not e["d"] and not (full / e["p"]).exists()]
    if need:
        if any(e["e"] for e in need) and not pw:
            return None, {"password": True, "error": "This archive is locked with a password."}
        stage = Path(tempfile.mkdtemp(prefix=".stage-", dir=str(root)))
        _CLEAN.append(stage)
        prog = Progress(sum(max(0, e["s"]) for e in need))
        k, msg = _unpack(p, kind, stage, need, False, pw, prog)
        if msg:
            return None, {"error": msg, "password": k in ("password", "wrongpw"), "wrong": k == "wrongpw"}
        tally = {"new": 0, "skipped": 0, "renamed": 0, "replaced": 0}
        _merge(stage, full, "cache", tally)
    for e in chosen:
        if e["d"]:
            (full / e["p"]).mkdir(parents=True, exist_ok=True)
    # what the user sees: the members as named relative to the folder they were picked in
    view = root / ("in-" + hashlib.sha1(base.encode()).hexdigest()[:8]) if base else full
    paths = []
    for m in members:
        m = m.strip("/")
        if base:
            rel = _rel(m, base)
            dst = view / rel
            if not os.path.lexists(dst):
                dst.parent.mkdir(parents=True, exist_ok=True)
                _link_copy(full / m, dst)
            paths.append(str(dst))
        else:
            paths.append(str(full / m))
    return paths, None


def _link_copy(src: Path, dst: Path) -> None:
    """Hard-link the cached copy into the view (no second copy of the bytes); copy if that fails."""
    if src.is_dir():
        shutil.copytree(src, dst, copy_function=_hl_or_copy)
    else:
        _hl_or_copy(str(src), str(dst))


def _hl_or_copy(s, d):
    try:
        os.link(s, d)
    except OSError:
        shutil.copy2(s, d)


def cmd_stage(a) -> None:
    p = Path(a.archive).expanduser()
    if not p.is_file():
        say({"ok": False, "error": "That archive is not there any more."})
        return
    paths, err = _stage_members(p, _pw(), a.members, (a.base or "").strip("/"))
    if err:
        say({"ok": False, **err})
        return
    say({"ok": True, "paths": paths, "uris": ["file://" + _quote(x) for x in paths]})


def _quote(path: str) -> str:
    from urllib.parse import quote
    return quote(path)


def cmd_peek(archive: str, member: str) -> None:
    p = Path(archive).expanduser()
    if not p.is_file():
        say({"ok": False, "error": "That archive is not there any more."})
        return
    paths, err = _stage_members(p, _pw(), [member], "")
    if err:
        say({"ok": False, "member": member, **err})
        return
    f = Path(paths[0])
    ext = f.name.rsplit(".", 1)[-1].lower() if "." in f.name else ""
    out = {"ok": True, "member": member, "path": str(f), "uri": "file://" + _quote(str(f)),
           "size": f.stat().st_size if f.is_file() else 0, "kind": "other"}
    if f.is_file():
        if ext in IMAGE_EXT:
            out["kind"] = "image"
        else:
            with open(f, "rb") as fh:
                head = fh.read(65536)
            txt = None
            if ext in TEXT_EXT:
                txt = head.decode("utf-8", "replace")
            elif b"\x00" not in head[:8192]:
                for cut in range(4):              # the 64 KB edge can split a character
                    try:
                        txt = head[: len(head) - cut].decode("utf-8")
                        break
                    except UnicodeDecodeError:
                        continue
            if txt is not None:
                out["kind"] = "text"
                out["text"] = txt
                out["truncated"] = out["size"] > len(head)
                out["lines"] = txt.count("\n") + 1
            if out["kind"] == "other":
                k = detect(f)
                if k not in ("other", "iso"):
                    out["kind"] = "archive"
                    out["label"] = LABEL.get(k, "Archive")
    say(out)


# ── choosers, recent, places ──────────────────────────────────────────────────────────────────

def _shell_pick(start: str, multiple: bool) -> list | None:
    """Files in pick mode (the shell's own chooser). None = not available (fall back)."""
    if not shutil.which("qs"):
        return None
    CACHE.mkdir(parents=True, exist_ok=True)
    res = Path(tempfile.mkstemp(prefix=".pick-", dir=str(CACHE))[1])
    res.write_text("")
    _CLEAN.append(res)
    args = ["qs", "ipc", "call", "files", "pick", str(res), start, "1" if multiple else "0"]
    rc, so, se = _run(args, timeout=10)
    if rc != 0 or "Target not found" in so + se:
        _run(["qs", "ipc", "call", "nyxus", "files"], timeout=5)
        time.sleep(0.4)
        rc, so, se = _run(args, timeout=10)
    for _ in range(6):   # Files still compiling just after login: ask again, 6 x 0.5 s
        if so.startswith("pick") or "not found" not in (so + se).lower():
            break
        time.sleep(0.5)
        rc, so, se = _run(args, timeout=10)
    if rc != 0 or "pick" not in so:
        return None
    deadline = time.time() + 900
    while time.time() < deadline:
        time.sleep(0.2)
        if res.stat().st_size > 0:
            break
    text = res.read_text(encoding="utf-8", errors="replace").strip()
    if not text or text == "__CANCEL__":
        return []
    return [ln.strip() for ln in text.splitlines() if ln.strip()]


def _zenity(args: list) -> list | None:
    """None = zenity is not installed (its own error, not a cancel); [] = the person cancelled."""
    if not shutil.which("zenity"):
        return None
    rc, out, _err = _run(["zenity"] + args, timeout=900)
    return [ln for ln in (out or "").strip().split("\n") if ln]


def cmd_pickfiles(start: str, multiple: bool = True, archives_only: bool = False) -> list | None:
    """None = no picker at all (neither Files nor zenity); [] = the person cancelled."""
    got = _shell_pick(start or str(HOME), multiple)
    if got is None:
        flt = ["--file-filter=Archives | *.zip *.7z *.rar *.tar *.tar.gz *.tgz *.tar.xz *.txz *.tar.bz2 "
               "*.tbz2 *.tar.zst *.tzst *.gz *.xz *.bz2 *.zst *.iso *.001"] if archives_only else []
        got = _zenity(["--file-selection", "--title=" + ("Open an archive" if archives_only else "Choose files")]
                      + (["--multiple", "--separator=\n"] if multiple else []) + flt
                      + (["--filename=" + start.rstrip("/") + "/"] if start else []))
    return got


def cmd_pickdir(start: str) -> str | None:
    """None = no picker at all; "" = the person cancelled."""
    got = _zenity(["--file-selection", "--directory", "--title=Choose a folder"]
                  + (["--filename=" + start.rstrip("/") + "/"] if start else []))
    if got is None:
        return None
    return got[0] if got else ""


def _recent_load() -> list:
    """By nyxus_safe's rules (T-0141): a list that can not be read stays as it is, a damaged one is set aside, of one with
    entries that are no archives a copy is kept. Each time the person is told."""
    data, note = _safe.read_json(RECENT, validate=lambda d: isinstance(d, list))
    items = [x for x in data or [] if isinstance(x, str)]
    if data is not None and items != data:
        note = _safe.keep_copy(RECENT)
    if note:
        _safe.tell("Archive", note)
    return items


def cmd_recent(add: str = "") -> None:
    items = _recent_load()
    why = _safe.unreadable(RECENT)
    if add and not why:
        add = str(Path(add).expanduser().resolve())
        items = [add] + [x for x in items if x != add]
        items = items[:12]
        why = _safe.write_json(RECENT, items)
        if why:
            _safe.tell("Archive", why)               # the window shows the list, not this answer's error
    rows = []
    for x in items:
        q = Path(x)
        if q.is_file():
            st = q.stat()
            rows.append({"path": x, "name": q.name, "bytes": st.st_size, "mtime": int(st.st_mtime),
                         "dir": str(q.parent)})
    say({"ok": not why, "error": why, "recent": rows[:8]})


def _xdg_dir(key: str, fallback: str) -> Path:
    try:
        for line in (_safe.read_bytes(CONF.parent / "user-dirs.dirs") or b"").decode("utf-8", "surrogateescape").splitlines():
            if line.startswith(f"XDG_{key}_DIR="):
                v = line.split("=", 1)[1].strip().strip('"').replace("$HOME", str(HOME))
                return Path(v)
    except OSError:
        pass
    return HOME / fallback


def cmd_places() -> None:
    rows = [{"label": "Home", "icon": "home", "path": str(HOME)}]
    for key, fb, icon in (("DESKTOP", "Desktop", "display"), ("DOWNLOAD", "Downloads", "dl"),
                          ("DOCUMENTS", "Documents", "note"), ("PICTURES", "Pictures", "img")):
        d = _xdg_dir(key, fb)
        if d.is_dir():
            rows.append({"label": d.name, "icon": icon, "path": str(d)})
    say({"ok": True, "places": rows})


def cmd_stat(paths: list) -> None:
    """Sizes of the things about to be packed (the New-archive sheet's summary)."""
    items, tot, files = {}, 0, 0
    for s in paths:
        q = Path(s).expanduser()
        if not os.path.lexists(q):
            continue
        b = _walk_size([q])
        n = 1
        if q.is_dir() and not q.is_symlink():
            n = sum(len(fs) for _r, _d, fs in os.walk(q))
        items[s] = {"bytes": b, "files": n, "dir": q.is_dir() and not q.is_symlink()}
        tot += b
        files += n
    say({"ok": True, "bytes": tot, "files": files, "items": items})


def cmd_formats() -> None:
    say({"ok": True, "sevenzip": bool(SEVENZ), "create": [f for f in CREATE if f in TAR_KINDS or SEVENZ],
         "read": ["zip", "7z", "rar", "tar", "tar.gz", "tar.bz2", "tar.xz", "tar.zst", "gz", "bz2", "xz", "zst",
                  "iso", "split .001"] if SEVENZ else list(TAR_KINDS),
         "password": ["zip", "7z"] if SEVENZ else []})


# ── the door ──────────────────────────────────────────────────────────────────────────────────

def _legacy(argv: list) -> list:
    """Old command forms -> new ones (Files / scripts written against the first Archive)."""
    if len(argv) >= 3 and argv[0] == "extract" and not argv[1].startswith("-") and argv[2] in ("fresh", "into"):
        arch, mode = argv[1], argv[2]
        if mode == "fresh":
            return ["extract", arch, "--mode", "folder"] + [f for f in argv[3:] if f]
        dest = argv[3] if len(argv) > 3 else ""
        pol = argv[4] if len(argv) > 4 else "ask"
        return ["extract", arch, "--mode", "into", "--dest", dest, "--policy", pol] + [m for m in argv[5:] if m]
    if len(argv) >= 4 and argv[0] == "create" and not argv[1].startswith("-"):
        # create <dest> <fmt> <path…> [--level N] [--names] [--split BYTES]
        # dest = the new archive's path, or a folder to make it in (named after what goes in).
        dest, fmt, rest = argv[1], argv[2].lower().lstrip("."), argv[3:]
        fmt = {"tgz": "tar.gz", "gz": "tar.gz", "txz": "tar.xz", "xz": "tar.xz", "tzst": "tar.zst", "zst": "tar.zst",
               "tbz2": "tar.bz2", "bz2": "tar.bz2"}.get(fmt, fmt)
        flags, paths, i = [], [], 0
        while i < len(rest):
            if rest[i] in ("--level", "--split") and i + 1 < len(rest):
                flags += rest[i:i + 2]
                i += 2
                continue
            if rest[i] == "--names":
                flags.append("--names")
            elif rest[i] != "--":
                paths.append(rest[i])
            i += 1
        d = Path(dest).expanduser()
        if d.is_dir():
            srcs = [Path(x) for x in paths if x]
            if len(srcs) == 1:
                stem = srcs[0].name if srcs[0].is_dir() else (_stem(srcs[0]) if srcs[0].suffix else srcs[0].name)
            else:
                stem = srcs[0].parent.name if srcs and srcs[0].parent.name else "Archive"
            d = d / (stem or "Archive")
        return ["create", "--out", str(d), "--format", fmt] + flags + ["--"] + paths
    if argv and argv[0] == "compress":
        src = argv[1] if len(argv) > 1 else ""
        if not src:
            d = cmd_pickdir(str(HOME))
            if not d:
                return ["__cancel__"]
            src = d
        s = Path(src).expanduser()
        return ["create", "--out", str(s.parent / s.name), "--format", "tar.gz", src]
    return argv


def main(argv: list) -> int:
    global STREAM
    argv = _legacy(argv)
    op = argv[0] if argv else "pick"
    STREAM = op in ("extract", "test", "create", "add", "delete", "rename", "mkdir")
    rest = argv[1:]
    try:
        if op == "__cancel__":
            say({"done": True, "ok": False, "cancelled": True, "error": ""})
        elif op == "formats":
            cmd_formats()
        elif op == "list" and rest:
            full = "--full" in rest
            args_ = [x for x in rest if x not in ("--full", "--")]
            cmd_list(args_[0], full)
        elif op == "extract":
            ap = argparse.ArgumentParser(prog="extract")
            ap.add_argument("archive")
            ap.add_argument("--mode", default="smart", choices=("smart", "folder", "into"))
            ap.add_argument("--dest", default="")
            ap.add_argument("--policy", default="ask", choices=("ask", "replace", "skip", "both", "newer"))
            ap.add_argument("--base", default="")
            ap.add_argument("members", nargs="*")
            cmd_extract(ap.parse_args(rest))
        elif op == "test" and rest:
            cmd_test(rest[0])
        elif op == "create":
            ap = argparse.ArgumentParser(prog="create")
            ap.add_argument("--out", required=True)
            ap.add_argument("--format", default="zip")
            ap.add_argument("--level", default="5")
            ap.add_argument("--names", action="store_true")
            ap.add_argument("--split", type=int, default=0)
            ap.add_argument("--from-archive", dest="from_archive", default="")
            ap.add_argument("sources", nargs="*")
            cmd_create(ap.parse_args(rest))
        elif op == "add":
            ap = argparse.ArgumentParser(prog="add")
            ap.add_argument("archive")
            ap.add_argument("--into", default="")
            ap.add_argument("--policy", default="ask", choices=("ask", "replace", "skip", "both"))
            ap.add_argument("sources", nargs="+")
            cmd_add(ap.parse_args(rest))
        elif op == "delete":
            ap = argparse.ArgumentParser(prog="delete")
            ap.add_argument("archive")
            ap.add_argument("members", nargs="+")
            cmd_delete(ap.parse_args(rest))
        elif op == "rename":
            ap = argparse.ArgumentParser(prog="rename")
            ap.add_argument("archive")
            ap.add_argument("old")
            ap.add_argument("new")
            cmd_rename(ap.parse_args(rest))
        elif op == "mkdir":
            ap = argparse.ArgumentParser(prog="mkdir")
            ap.add_argument("archive")
            ap.add_argument("member")
            cmd_mkdir(ap.parse_args(rest))
        elif op == "peek" and len(rest) >= 2:
            cmd_peek(rest[0], rest[1])
        elif op == "stage":
            ap = argparse.ArgumentParser(prog="stage")
            ap.add_argument("archive")
            ap.add_argument("--base", default="")
            ap.add_argument("members", nargs="+")
            cmd_stage(ap.parse_args(rest))
            _prune_cache()
        elif op == "pickfiles":
            got = cmd_pickfiles(rest[0] if rest else str(HOME), True)
            if got is None:
                say({"ok": False, "paths": [], "error": "The file picker is not installed."})
            else:
                say({"ok": bool(got), "paths": got, "cancelled": not got})
        elif op == "pickdir" or op == "pickdest":
            d = cmd_pickdir(rest[0] if rest else str(HOME))
            if d is None:
                say({"ok": False, "path": "", "error": "The file picker is not installed."})
            else:
                say({"ok": bool(d) and Path(d).is_dir(), "path": d, "cancelled": not d})
        elif op == "recent":
            cmd_recent(rest[1] if len(rest) > 1 and rest[0] == "add" else "")
        elif op == "places":
            cmd_places()
        elif op == "stat":
            cmd_stat([x for x in rest if x != "--"])
        else:                                            # pick: choose an archive, then list it
            got = cmd_pickfiles(rest[0] if rest else str(HOME), False, True)
            if got is None:
                say({"ok": False, "entries": [], "error": "The file picker is not installed."})
            elif got and Path(got[0]).is_file():
                cmd_list(got[0], True)
            else:
                say({"ok": False, "entries": [], "cancelled": True})
    except Cancelled:
        for c in list(_CHILD):
            try:
                c.kill()
            except OSError:
                pass
        _cleanup()
        say({"done": True, "ok": False, "cancelled": True, "error": "Stopped. Nothing was left half-done."})
        return 1
    except SystemExit:
        raise
    except Exception as e:  # noqa: BLE001
        _cleanup()
        say({"done": True, "ok": False, "error": _plain(str(e), "change")[1], "detail": str(e)[:300]})
        return 1
    _cleanup()
    return 0


def glob_escape(name: str) -> str:
    import glob
    return glob.escape(name)


def _cleanup() -> None:
    """Remove only what THIS run created and did not finish (scratch folders, half-made archives)."""
    for c in reversed(_CLEAN):
        if isinstance(c, tuple):                 # ("parts", out): the volumes 7-Zip was writing
            c = c[1]
            for q in c.parent.glob(glob_escape(c.name) + ".[0-9][0-9][0-9]"):
                try:
                    q.unlink()
                except OSError:
                    pass
            continue
        try:
            if os.path.isdir(c) and not os.path.islink(c):
                shutil.rmtree(c, ignore_errors=True)
            elif os.path.lexists(c):
                os.unlink(c)
        except OSError:
            pass
    _CLEAN.clear()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
