#!/usr/bin/env python3
"""List / create / lock notes for Notes.qml. Same store as the retired GTK app.

Lock is a header, not encryption. `NYXUS-NOTE-LOCK-v1` prepended means the
glass window refuses the body until unlock strips it.
"""
from __future__ import annotations

import contextlib
import fcntl
import json
import errno
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.parse
from pathlib import Path

import nyxus_safe as _safe

ROOT = Path.home() / ".config/nyxus/notes"
# One previous copy of each note lives OUTSIDE the notes folder (so it never shows up as a note).
BAK = Path.home() / ".config/nyxus/notes-backup"
# Crash drafts (and the spell checker's input) hold note text too: they live in a 0700 folder, each file 0600.
DRAFTS = Path.home() / ".config/nyxus/notes-drafts"
DRAFT_BASE = "nyxus-draft-base "
LOCK = "NYXUS-NOTE-LOCK-v1\n"
MEDIA = "_media"
DEFAULT_BOOK = "Notes"
IMG_LINE = re.compile(r"^\s*!\[([^\]]*)\]\(([^)\s]+)\)\s*$")


def _alt(a: str) -> str:
    """A picture's name without its display size (`![name|small](...)`)."""
    return re.sub(r"\|(small|medium|full)\s*$", "", a or "")


IMG_EXT = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp", ".tif", ".tiff", ".avif", ".heic"}


def _title_snip(path: Path) -> tuple[str, str, int, bool]:
    title, snippet, words, locked = path.stem, "", 0, False
    try:
        head = path.read_text(encoding="utf-8", errors="replace")[:4096]
    except OSError:
        return title, snippet, words, locked
    if head.startswith(LOCK):
        return path.stem, "", 0, True
    lines = [ln.strip() for ln in head.split("\n")]
    body: list[str] = []
    got = False
    for ln in lines:
        s = re.sub(r"!\[([^\]]*)\]\([^)]*\)", lambda m: "[picture]" if not _alt(m.group(1)) else "[" + _alt(m.group(1)) + "]", ln.lstrip("#").strip())
        s = re.sub(r"\[([^\]]+)\]\(" + MEDIA + r"/[^)]*\)", r"[\1]", s)
        if not s:
            continue
        if not got:
            title, got = s[:70], True
            continue
        if s.startswith("```") or set(s) <= set("-*_= "):
            continue
        body.append(s.lstrip(">-*+ ").strip())
        if len(" ".join(body)) > 120:
            break
    snippet = " ".join(body)[:120]
    words = len(head.split())
    return title, snippet, words, locked


def _inside(path: str) -> Path:
    p = Path(path).expanduser()
    try:
        p = p.resolve()
        p.relative_to(ROOT.resolve())
    except ValueError:
        sys.exit("refusing a file outside the notes folder")
    return p


def cmd_list() -> None:
    ROOT.mkdir(parents=True, exist_ok=True)
    items = []
    for p in ROOT.rglob("*"):
        if not p.is_file():
            continue
        if p.name.startswith(".") or p.suffix == ".tmp" or p.name.endswith(".migrated"):
            continue
        if MEDIA in p.parts:
            continue
        try:
            st = p.stat()
        except OSError:
            continue
        title, snippet, words, locked = _title_snip(p)
        book = "Notes" if p.parent == ROOT else p.parent.name
        items.append({
            "path": str(p),
            "name": p.name,
            "book": book,
            "title": title,
            "snippet": snippet,
            "words": words,
            "locked": locked,
            "mtime": int(st.st_mtime),
        })
    items.sort(key=lambda r: r["mtime"], reverse=True)
    json.dump(items, sys.stdout)


def _book_dir(book: str) -> Path:
    name = (book or DEFAULT_BOOK).strip() or DEFAULT_BOOK
    if name == DEFAULT_BOOK:
        return ROOT
    if "/" in name or name.startswith(".") or name == MEDIA:
        sys.exit("refusing that notebook name")
    return ROOT / name


def cmd_books() -> None:
    ROOT.mkdir(parents=True, exist_ok=True)
    books = [DEFAULT_BOOK]
    for p in sorted(ROOT.iterdir()):
        if p.is_dir() and not p.name.startswith(".") and p.name != MEDIA:
            books.append(p.name)
    json.dump(books, sys.stdout)


def cmd_create_book(name: str) -> None:
    name = name.strip()
    if not name or "/" in name or name.startswith(".") or name == MEDIA:
        json.dump({"ok": False, "error": "plain name, no / or leading dot"}, sys.stdout)
        return
    d = ROOT / name
    try:
        d.mkdir(parents=True, exist_ok=True)
    except OSError as e:
        json.dump({"ok": False, "error": str(e)}, sys.stdout)
        return
    json.dump({"ok": True, "book": name}, sys.stdout)


def _free_names(d: Path, stem: str, ext: str):
    n = 0
    while True:
        yield d / (f"{stem}{ext}" if n == 0 else f"{stem}-{n}{ext}")
        n += 1


def _publish(d: Path, stem: str, ext: str, text: str, only: bool = False) -> Path:
    """TEXT as a new note in D: whole or not at all (T-0269: a full disk left an empty file that then counted as the note),
    and never onto a name that is there or appears meanwhile. `only`: under this very name, FileExistsError when it is
    taken; else under the first free one. OSError: nothing is left behind."""
    tmp = d / f".{stem}{ext}.tmp{os.getpid()}-{time.monotonic_ns()}"
    try:
        with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o666), "wb") as fh:
            fh.write(text.encode("utf-8"))
            fh.flush()
            os.fsync(fh.fileno())
        for p in _free_names(d, stem, ext):
            try:
                _to_new_name(tmp, p)
                return p
            except FileExistsError:
                if only:
                    raise
    finally:
        with contextlib.suppress(OSError):
            tmp.unlink()


def _to_new_name(src: Path, dst: Path) -> None:
    """src becomes dst. FileExistsError, and nothing changed, when there is a dst: also one that appears at the same moment."""
    try:
        os.link(src, dst, follow_symlinks=False)
    except FileExistsError:
        raise
    except OSError as e:
        if e.errno not in _NOLINK_ERRNOS:
            raise
        if os.path.lexists(dst):                 # a drive without second names (FAT), or another drive: look, then move
            raise FileExistsError(errno.EEXIST, "it is there already", str(dst)) from None
        try:
            shutil.move(str(src), str(dst))
        except OSError:
            if src.exists():                     # half a copy is no note
                with contextlib.suppress(OSError):
                    dst.unlink()
            raise
        return
    try:
        os.unlink(src)
    except OSError:
        os.unlink(dst)                           # it stays where it was, once
        raise


def cmd_create(book: str = DEFAULT_BOOK, name: str = "", text: str = "") -> None:
    """A new note. With a NAME that already exists nothing is created or overwritten: the
    existing note's path is printed (the Journal's "today" note is opened, not replaced). One with nothing at all in it
    (a full disk left such files) gets the text it should have begun with."""
    text = text if text else "Untitled\n\n"
    ROOT.mkdir(parents=True, exist_ok=True)
    d = _book_dir(book)
    d.mkdir(parents=True, exist_ok=True)
    if name:
        safe = re.sub(r"[^A-Za-z0-9._ -]", "-", name).strip(". ") or "note"
        if "." not in safe:
            safe += ".txt"
        p = d / safe
        try:
            if not os.path.lexists(p):
                _publish(d, p.stem, p.suffix, text, only=True)
        except FileExistsError:                  # made at the same moment: that one
            pass
        except OSError as e:
            sys.exit(f"the note could not be made: {e.strerror or e}")
        with _safe.locked(p):
            if p.is_file() and p.stat().st_size == 0:
                err = _safe.write_text(p, text, keep_bak=False)
                if err:
                    sys.exit(err)
    else:
        try:
            p = _publish(d, time.strftime("note-%Y%m%d-%H%M%S"), ".txt", text)
        except OSError as e:
            sys.exit(f"the note could not be made: {e.strerror or e}")
    print(p.as_posix())


def cmd_import(src: str, book: str = DEFAULT_BOOK) -> None:
    """A text file dropped on the Notes window becomes a NEW note (a copy; the file is not touched).

    Refuses anything that is not a regular file, is over 2 MiB, or is not text: a note is text, and
    a picture or an archive pulled in by mistake would be a note full of noise.
    """
    f = Path(src).expanduser()
    if not f.is_file():
        sys.exit("not a file")
    if f.stat().st_size > 2 * 1024 * 1024:
        sys.exit("too large to be a note (over 2 MiB)")
    raw = f.read_bytes()
    if b"\x00" in raw:
        sys.exit("not a text file")
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        sys.exit("not a text file (not UTF-8)")
    ROOT.mkdir(parents=True, exist_ok=True)
    d = _book_dir(book)
    d.mkdir(parents=True, exist_ok=True)
    first = text.lstrip().split("\n", 1)[0].strip()
    # a note's title is its first line: a file that starts with a blank or a very long line gets its name
    if not first or len(first) > 80:
        text = f.stem + "\n\n" + text
    try:
        p = _publish(d, time.strftime("note-%Y%m%d-%H%M%S"), ".txt", text if text.endswith("\n") else text + "\n")
    except OSError as e:
        sys.exit(f"the note could not be made: {e.strerror or e}")
    print(p.as_posix())


def cmd_trash(path: str) -> None:
    """Move to the Trash. If the Trash step fails NOTHING is deleted: the note
    stays where it is and the caller is told in plain words.
    Under the note's own lock, as every change to it is: a concurrent write or
    append finishes before the note goes or finds no note there, and never
    resurrects a trashed note."""
    p = _inside(path)
    with _safe.locked(p):
        if not os.path.lexists(p):
            json.dump({"ok": False, "error": "the note is not there any more: it was moved or deleted meanwhile"}, sys.stdout)
            return
        try:
            r = subprocess.run(["gio", "trash", str(p)], capture_output=True, text=True, timeout=30)
            ok, why = r.returncode == 0, (r.stderr or r.stdout or "").strip()
        except FileNotFoundError:
            ok, why = False, "the Trash tool (gio) is not installed"
        except subprocess.TimeoutExpired:
            ok, why = False, "the Trash tool did not answer"
    if ok:
        _clear_note_drafts(path)
        json.dump({"ok": True}, sys.stdout)
    else:
        json.dump({"ok": False, "error": "Could not move the note to the Trash" + (": " + why if why else "")
                   + ". The note was NOT deleted; it is still in your notes."}, sys.stdout)


def _clear_note_drafts(note: str) -> None:
    """The note is in the Trash (with its latest saved text): empty every draft slot that names THIS note, so the
    next start does not bring it back as "(recovered)". Drafts of other notes are never touched."""
    try:
        for c in _slots_of(note):
            try:
                if c.is_symlink() or not c.is_file():
                    continue
                if _read_draft(c)[0] == note:
                    with open(c, "r+", encoding="utf-8") as f:
                        f.truncate(0)
            except (OSError, ValueError):
                continue
    except OSError:
        pass


def _backup(p: Path) -> str:
    """The note as it is, into the folder of backups: whole, or the copy that is there stays. "" or why not."""
    try:
        b = BAK / (str(p.relative_to(ROOT.resolve())).replace("/", "__") + ".bak")
        st = p.stat()
        err = _safe.write_bytes(b, p.read_bytes(), keep_bak=False, mode=st.st_mode & 0o777)
        if not err:
            os.utime(b, ns=(st.st_atime_ns, st.st_mtime_ns))
        return err
    except (OSError, ValueError) as e:
        return str(e)


def cmd_backup(path: str) -> None:
    """Keep one previous copy of a note (taken when it is opened), outside the notes folder."""
    err = _backup(_inside(path))
    json.dump({"ok": False, "error": err} if err else {"ok": True}, sys.stdout)


def _lock_write(p: Path, raw: bytes, locked: bool) -> None:
    err = _safe.write_bytes(p, raw, keep_bak=False)          # atomic, never a half-written note
    if err:
        json.dump({"ok": False, "error": err, "locked": not locked}, sys.stdout)
    else:
        json.dump({"ok": True, "locked": locked, "path": str(p)}, sys.stdout)


def cmd_lock(path: str, on: bool = True) -> None:
    """The mark goes before the note's own bytes, or away again; none of them is changed, whatever encoding they are in."""
    p, mark = _inside(path), LOCK.encode()
    with _safe.locked(p):
        try:
            raw = p.read_bytes()
        except OSError as e:
            json.dump({"ok": False, "error": str(e), "locked": not on}, sys.stdout)
            return
        if raw.startswith(mark) == on:
            json.dump({"ok": True, "locked": on, "path": str(p)}, sys.stdout)
            return
        if on:
            _backup(p)
        _lock_write(p, mark + raw if on else raw[len(mark):], on)


def cmd_unlock(path: str) -> None:
    cmd_lock(path, False)


def cmd_find(path: str, query: str) -> None:
    p = _inside(path)
    try:
        raw = p.read_text(encoding="utf-8", errors="replace")
    except OSError as e:
        json.dump({"count": 0, "offsets": [], "locked": False, "error": str(e)}, sys.stdout)
        return
    locked = raw.startswith(LOCK)
    if locked:
        json.dump({"count": 0, "offsets": [], "locked": True}, sys.stdout)
        return
    q = query.lower()
    offsets: list[int] = []
    if q:
        hay = raw.lower()
        i = 0
        step = max(1, len(q))
        while True:
            j = hay.find(q, i)
            if j < 0:
                break
            offsets.append(j)
            i = j + step
    json.dump({"count": len(offsets), "offsets": offsets, "locked": False}, sys.stdout)



# ───────────────────────── Notes depth (additive; `list` and every op above are unchanged) ─────────────────────────
# The store stays one plain text file per note. Everything new is READ from that text (tags, [[links]],
# `- [ ]` tasks) or kept in one dot-file beside the notes, which an older app ignores (`list` skips
# dot-files): ~/.config/nyxus/notes/.notes-meta.json  {"v": 1, "pinned": {"Folder/note.txt": true}}
META = ".notes-meta.json"
BODY_CAP = 256 * 1024


def _meta_read() -> dict:
    """The pins. A file of another shape is set aside like a damaged one, never taken for empty and written over."""
    data, _note = _safe.read_json(ROOT / META, validate=lambda d: isinstance(d, dict) and isinstance(d.get("pinned") or {}, dict))
    return data if isinstance(data, dict) else {}


def _rel(p: Path) -> str:
    return p.relative_to(ROOT.resolve()).as_posix()


def _is_note_file(p: Path) -> bool:
    if not p.is_file() or p.name.startswith(".") or p.suffix == ".tmp" or p.name.endswith(".migrated"):
        return False
    return MEDIA not in p.parts


def cmd_index() -> None:
    """Every note WITH its text (capped), so the window can search, tag, link and count in one pass."""
    ROOT.mkdir(parents=True, exist_ok=True)
    with os.scandir(ROOT):                       # rglob says "no notes" for a folder it may not read: this says why (T-0269)
        pass
    pinned = (_meta_read().get("pinned") or {})
    items = []
    for p in ROOT.rglob("*"):
        if not _is_note_file(p):
            continue
        try:
            st = p.stat()
            with p.open("r", encoding="utf-8", errors="replace") as fh:
                raw = fh.read(BODY_CAP + 1)
        except OSError:
            continue
        title, snippet, words, locked = _title_snip(p)
        rel = p.relative_to(ROOT).as_posix()
        items.append({
            "path": str(p),
            "name": p.name,
            "book": "Notes" if p.parent == ROOT else p.parent.name,
            "title": title,
            "snippet": snippet,
            "locked": locked,
            "mtime": int(st.st_mtime),
            "size": st.st_size,
            "pinned": bool(pinned.get(rel)),
            "truncated": len(raw) > BODY_CAP,
            "body": "" if locked else raw[:BODY_CAP],
        })
    items.sort(key=lambda r: r["mtime"], reverse=True)
    json.dump(items, sys.stdout)


def cmd_pin(path: str, val: str = "") -> None:
    p = _inside(path)
    rel = _rel(p)
    with _safe.locked(ROOT / META):
        meta = _meta_read()
        pins = dict(meta.get("pinned") or {})
        on = (val not in ("0", "off", "false")) if val else not pins.get(rel)
        if on:
            pins[rel] = True
        else:
            pins.pop(rel, None)
        meta["v"] = 1
        meta["pinned"] = pins
        err = _safe.write_json(ROOT / META, meta, indent=1)
    json.dump({"ok": not err, "pinned": on != bool(err), **({"error": err} if err else {})}, sys.stdout)
    if err:
        sys.stdout.flush()
        _safe.tell("Notes", "The pin was not changed: " + err)            # the window does not read this answer


def cmd_move(path: str, book: str) -> None:
    """Move a note into another folder. Never overwrites: a name clash gets -1, -2 ... The pin moves with it.
    Under the note's own lock, as every change to it is: a line added at the same moment is in the note before it goes, or
    finds no note there; it never writes the old one back beside the moved one (T-0269). The pins' lock comes after it, not inside."""
    p = _inside(path)
    d = _book_dir(book)
    err = ""
    try:
        d.mkdir(parents=True, exist_ok=True)
        if d.resolve() == p.parent.resolve():
            json.dump({"ok": True, "path": str(p)}, sys.stdout)
            return
        old_rel = _rel(p)
        with _safe.locked(p):
            for dest in _free_names(d, p.stem, p.suffix):
                try:
                    _to_new_name(p, dest)
                    break
                except FileExistsError:
                    continue
        with _safe.locked(ROOT / META):
            meta = _meta_read()
            err = _safe.unreadable(ROOT / META)             # was it pinned? Nobody can tell now
            pins = dict(meta.get("pinned") or {})
            if pins.pop(old_rel, None):
                pins[dest.resolve().relative_to(ROOT.resolve()).as_posix()] = True
                meta["v"], meta["pinned"] = 1, pins
                err = _safe.write_json(ROOT / META, meta, indent=1)
        json.dump({"ok": True, "path": str(dest), **({"error": err} if err else {})}, sys.stdout)
        if err:
            sys.stdout.flush()
            _safe.tell("Notes", "The note was moved, but if it was pinned, its pin was not: " + err)
    except FileNotFoundError:
        json.dump({"ok": False, "error": "the note is not there any more: it was moved or deleted meanwhile"}, sys.stdout)
    except OSError as e:
        json.dump({"ok": False, "error": str(e)}, sys.stdout)


def _arg(s: str) -> str:
    """Text arrives percent-encoded (JavaScript's encodeURIComponent), so any text survives the command line."""
    return urllib.parse.unquote(s)


def _change(path: str, fn) -> None:
    """Read, change, save, under one lock: what somebody else adds meanwhile is not lost. fn(the lines, what stands
    between them) changes the lines, or says why not. Every other byte of the note stays as it was, its line ends too."""
    p, err, more = _inside(path), "", {}
    with _safe.locked(p):
        try:
            text = p.read_bytes().decode("utf-8")
            if text.startswith(LOCK):
                err = "the note is locked"
            else:
                bits = re.split(r"(\r\n|\r|\n)", text)
                lines, ends = bits[::2], bits[1::2]
                more = fn(lines, ends) or {}
                err = more.pop("error", "")
            if not err:
                _backup(p)
                err = _safe.write_bytes(p, "".join(x for z in zip(lines, ends + [""]) for x in z).encode("utf-8"), keep_bak=False)
        except (OSError, UnicodeDecodeError) as e:
            err = str(e)
    json.dump({"ok": not err, **({"error": err} if err else {}), **more}, sys.stdout)


def cmd_patch(path: str, line: str, expect_arg: str, new_arg: str) -> None:
    """Replace ONE line of a note, only if it still reads what the caller saw (another window or a sync may
    have changed it)."""
    i = int(line)

    def fn(lines, ends):
        if i < 0 or i >= len(lines) or lines[i] != _arg(expect_arg).rstrip("\r"):
            return {"error": "that line changed since it was read; nothing was written", "stale": True}
        lines[i] = _arg(new_arg).rstrip("\r")
    _change(path, fn)


def cmd_append(path: str, line_arg: str) -> None:
    def fn(lines, ends):
        end = ends[-1] if ends else "\n"
        if lines[-1]:                            # the last line has no end yet
            lines.append("")
            ends.append(end)
        lines[-1:] = [_arg(line_arg), ""]
        ends.append(end)
    _change(path, fn)


def cmd_due() -> None:
    """The data door for a calendar: every OPEN dated task across the notes ( `- [ ] text @YYYY-MM-DD` )."""
    out = []
    for p in ROOT.rglob("*") if ROOT.exists() else []:
        if not _is_note_file(p):
            continue
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        if text.startswith(LOCK):
            continue
        title = _title_snip(p)[0]
        infence = False
        for i, ln in enumerate(text.split("\n")):
            if re.match(r"^\s*(```|~~~)", ln):
                infence = not infence
                continue
            m = None if infence else re.match(r"^\s*[-*]\s*\[ \]\s*(.*)$", ln)
            if not m:
                continue
            d = re.search(r"(?:^|\s)@(\d{4}-\d{2}-\d{2})(?=\s|$)", m.group(1))
            if not d:
                continue
            body = re.sub(r"(?:^|\s)(@\d{4}-\d{2}-\d{2}|!pin)(?=\s|$)", " ", m.group(1))
            out.append({"date": d.group(1), "text": " ".join(body.split()), "note": title, "path": str(p), "line": i,
                        "pin": bool(re.search(r"(?:^|\s)!pin(?=\s|$)", m.group(1)))})
    out.sort(key=lambda r: (r["date"], r["text"]))
    json.dump(out, sys.stdout)


# ── export ──
def _plain_inline(s: str) -> str:
    s = re.sub(r"`([^`]+)`", r"\1", s)
    s = re.sub(r"\*\*([^*]+)\*\*", r"\1", s)
    s = re.sub(r"__([^_]+)__", r"\1", s)
    s = re.sub(r"(^|\s)\*([^*\s][^*]*)\*", r"\1\2", s)
    s = re.sub(r"~~([^~]+)~~", r"\1", s)
    s = re.sub(r"\[\[([^\]|]+)\|([^\]]+)\]\]", r"\2", s)
    s = re.sub(r"\[\[([^\]]+)\]\]", r"\1", s)
    s = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r"\1 (\2)", s)
    return s


TABLE_SEP = re.compile(r"^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$")


def _cells(row: str) -> list[str]:
    """The cells of one pipe-table row; `\\|` is a literal pipe inside a cell."""
    r = row.strip()
    if r.startswith("|"):
        r = r[1:]
    if r.endswith("|") and not r.endswith("\\|"):
        r = r[:-1]
    return [c.strip().replace("\\|", "|") for c in re.split(r"(?<!\\)\|", r)]


def _aligns(sep: str, n: int) -> list[str]:
    out_ = []
    for c in _cells(sep):
        c = c.strip()
        out_.append("center" if c.startswith(":") and c.endswith(":") else "right" if c.endswith(":") else "left")
    return (out_ + ["left"] * n)[:n]


def _blocks(text: str) -> list[tuple]:
    """A small markdown reader for the exports: (kind, indent, text[, extra]). A pipe table is
    ("table", 0, "", {"head": [...], "rows": [[...]], "align": [...]})."""
    out: list[tuple] = []
    first = True
    fence = ""
    lines_ = text.replace("\r", "").split("\n")
    skip = 0
    for li, ln in enumerate(lines_):
        if skip:
            skip -= 1
            continue
        if not fence and not first and "|" in ln and li + 1 < len(lines_) and TABLE_SEP.match(lines_[li + 1]):
            head = _cells(ln)
            rows, j = [], li + 2
            while j < len(lines_) and "|" in lines_[j] and lines_[j].strip():
                rows.append((_cells(lines_[j]) + [""] * len(head))[:len(head)])
                j += 1
            out.append(("table", 0, "", {"head": head, "rows": rows, "align": _aligns(lines_[li + 1], len(head))}))
            skip = j - li - 1
            continue
        f = re.match(r"^\s*(```|~~~)", ln)
        if f and (not fence or f.group(1) == fence):
            fence = "" if fence else f.group(1)
            continue
        if fence:
            out.append(("code", 0, ln))
            continue
        if not ln.strip():
            out.append(("gap", 0, ""))
            continue
        im = IMG_LINE.match(ln)
        if im and not first:
            out.append(("img", 0, _alt(im.group(1)), im.group(2)))
            continue
        fm = FILE_LINE.match(ln)
        if fm and not first:
            out.append(("file", 0, fm.group(1), fm.group(2)))
            continue
        m = re.match(r"^(#{1,6})\s+(.*?)\s*#*\s*$", ln)
        if first:
            out.append(("h", 1, _plain_inline(m.group(2) if m else ln.strip())))
            first = False
            continue
        if m:
            out.append(("h", min(len(m.group(1)), 4), _plain_inline(m.group(2))))
        elif re.match(r"^\s*([-*_])(\s*\1){2,}\s*$", ln):
            out.append(("hr", 0, ""))
        elif (t := re.match(r"^(\s*)[-*]\s*\[( |x|X)\]\s*(.*)$", ln)):
            body = t.group(3)
            due = re.search(r"(?:^|\s)@(\d{4}-\d{2}-\d{2})(?=\s|$)", body)
            body = re.sub(r"(?:^|\s)(@\d{4}-\d{2}-\d{2}|!pin)(?=\s|$)", " ", body)
            out.append(("task", len(t.group(1)) // 2, " ".join(_plain_inline(body).split()), (t.group(2) != " ", due.group(1) if due else "")))
        elif (b := re.match(r"^(\s*)[-*+]\s+(.*)$", ln)):
            out.append(("li", len(b.group(1)) // 2, _plain_inline(b.group(2)), ""))
        elif (o := re.match(r"^(\s*)(\d+)[.)]\s+(.*)$", ln)):
            out.append(("li", len(o.group(1)) // 2, _plain_inline(o.group(3)), o.group(2)))
        elif ln.lstrip().startswith(">"):
            out.append(("quote", 0, _plain_inline(re.sub(r"^\s*>\s?", "", ln))))
        else:
            out.append(("p", 0, _plain_inline(ln.strip())))
    return out


def _table_text(t: dict) -> list[str]:
    """A table as aligned plain text (also what the dependency-free PDF writer draws in Courier)."""
    allrows = [t["head"]] + t["rows"]
    n = len(t["head"])
    wid = [max(len(_plain_inline(r[i])) for r in allrows) for i in range(n)]

    def fmt(r: list[str]) -> str:
        cells = []
        for i in range(n):
            v = _plain_inline(r[i])
            a = t["align"][i]
            cells.append(v.rjust(wid[i]) if a == "right" else v.center(wid[i]) if a == "center" else v.ljust(wid[i]))
        return "| " + " | ".join(cells) + " |"
    sep = "|-" + "-|-".join("-" * w for w in wid) + "-|"
    return [fmt(t["head"]), sep] + [fmt(r) for r in t["rows"]]


def _to_txt(text: str) -> str:
    lines = []
    for b in _blocks(text):
        k = b[0]
        if k == "gap":
            lines.append("")
        elif k == "h":
            lines.append(b[2].upper() if b[1] == 1 else b[2])
            if b[1] == 1:
                lines.append("=" * min(len(b[2]), 60))
        elif k == "hr":
            lines.append("-" * 40)
        elif k == "task":
            lines.append("  " * b[1] + ("[x] " if b[3][0] else "[ ] ") + b[2] + (f"  (due {b[3][1]})" if b[3][1] else ""))
        elif k == "li":
            lines.append("  " * b[1] + (b[3] + ". " if b[3] else "- ") + b[2])
        elif k == "quote":
            lines.append("  | " + b[2])
        elif k == "code":
            lines.append("    " + b[2])
        elif k == "img":
            lines.append("[picture: %s]" % (b[2] or Path(b[3]).name))
        elif k == "file":
            lines.append("[attachment not included: %s]" % b[2])
        elif k == "table":
            lines.extend(_table_text(b[3]))
        else:
            lines.append(b[2])
    return re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip("\n") + "\n"


def _cw(c: str) -> float:
    if c in "ilI.,;:'|!jt f()[]/\\-":
        return 0.30
    if c in "mwMW@":
        return 0.86
    if c.isupper() or c.isdigit():
        return 0.66
    return 0.54


def _wrap(s: str, size: float, width: float, mono: bool = False) -> list[str]:
    def w(t: str) -> float:
        return len(t) * size * 0.6 if mono else sum(_cw(c) for c in t) * size
    out, cur = [], ""
    for word in (s.split(" ") if not mono else [s]):
        if mono:
            while w(s) > width and len(s) > 1:
                n = max(1, int(width / (size * 0.6)))
                out.append(s[:n])
                s = s[n:]
            out.append(s)
            return out
        trial = (cur + " " + word) if cur else word
        if w(trial) <= width or not cur:
            cur = trial
        else:
            out.append(cur)
            cur = word
    out.append(cur)
    return out


def _pdf_esc(s: str) -> bytes:
    return s.encode("cp1252", "replace").replace(b"\\", b"\\\\").replace(b"(", b"\\(").replace(b")", b"\\)")


def _to_pdf(text: str, title: str) -> bytes:
    """A plain, dependency-free PDF: A4, Helvetica, headings, lists, tasks, quotes, code. Latin-1 text."""
    W, H, M = 595.0, 842.0, 56.0
    pages: list[list[bytes]] = [[]]
    y = [H - M]

    def put(font: str, size: float, x: float, text_: str, grey: float = 0.0) -> None:
        pages[-1].append(b"BT /%s %.2f Tf %.2f g 1 0 0 1 %.2f %.2f Tm (" % (font.encode(), size, grey, x, y[0]) + _pdf_esc(text_) + b") Tj ET")

    def room(h: float) -> None:
        if y[0] - h < M:
            pages.append([])
            y[0] = H - M

    for b in _blocks(text):
        k = b[0]
        if k == "gap":
            y[0] -= 6
            continue
        if k == "hr":
            room(10)
            pages[-1].append(b"0.6 g %.2f %.2f %.2f 0.6 re f" % (M, y[0] - 3, W - 2 * M))
            y[0] -= 12
            continue
        if k == "table":
            for tl in _table_text(b[3]):
                room(11)
                y[0] -= 11
                put("F3", 8.5, M, tl, 0.1)
            y[0] -= 4
            continue
        size, font, indent, prefix, grey = 10.5, "F1", 0.0, "", 0.1
        body = b[2]
        if k == "h":
            size, font, grey = {1: 20.0, 2: 15.0, 3: 12.5}.get(b[1], 11.0), "F2", 0.0
            y[0] -= 4 if b[1] > 1 else 0
        elif k == "li":
            indent = 20.0 + b[1] * 14.0
            prefix = (b[3] + ".") if b[3] else "\u2022"
        elif k == "task":
            indent = 26.0 + b[1] * 14.0
            prefix = "[x]" if b[3][0] else "[ ]"
            if b[3][1]:
                body += f"   (due {b[3][1]})"
        elif k == "quote":
            indent, grey, font = 12.0, 0.35, "F1"
            prefix = "|"
        elif k == "code":
            size, font, grey, indent = 9.0, "F3", 0.2, 10.0
        lead = size * 1.4
        for n, seg in enumerate(_wrap(body, size, W - 2 * M - indent - (0 if not prefix else 0), k == "code")):
            room(lead)
            y[0] -= lead
            if n == 0 and prefix:
                put("F3" if k == "task" else "F1", size, M + indent - (25.0 if k == "task" else 14.0 if k == "li" else 10.0), prefix, grey)
            put(font, size, M + indent, seg, grey)
        if k == "h" and b[1] == 1:
            room(8)
            pages[-1].append(b"0.75 g %.2f %.2f %.2f 0.8 re f" % (M, y[0] - 6, W - 2 * M))
            y[0] -= 12

    objs: list[bytes] = []

    def add(b: bytes) -> int:
        objs.append(b)
        return len(objs)

    add(b"<< /Type /Catalog /Pages 2 0 R >>")
    kids_ph = len(objs) + 1
    add(b"")  # Pages, filled below
    f1 = add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
    f2 = add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>")
    f3 = add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>")
    kids = []
    for pg in pages:
        stream = b"\n".join(pg) or b" "
        c = add(b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream")
        kids.append(add(b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %.0f %.0f] /Resources << /Font << /F1 %d 0 R /F2 %d 0 R /F3 %d 0 R >> >> /Contents %d 0 R >>" % (W, H, f1, f2, f3, c)))
    objs[kids_ph - 1] = b"<< /Type /Pages /Kids [" + b" ".join(b"%d 0 R" % k for k in kids) + b"] /Count %d >>" % len(kids)
    info = add(b"<< /Title <FEFF" + title.encode("utf-16-be", "replace").hex().upper().encode() + b"> /Producer (Nyxus Notes) >>")
    out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offs = []
    for i, o in enumerate(objs, 1):
        offs.append(len(out))
        out += b"%d 0 obj\n" % i + o + b"\nendobj\n"
    xr = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    for o in offs:
        out += b"%010d 00000 n \n" % o
    out += b"trailer\n<< /Size %d /Root 1 0 R /Info %d 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, info, xr)
    return bytes(out)


def _media_file(rel: str) -> "Path | None":
    """A picture a note points at: only ever from inside the notes folder (nothing outside it is read)."""
    try:
        p = (ROOT / rel).resolve()
        p.relative_to(ROOT.resolve())
    except (ValueError, OSError):
        return None
    return p if p.is_file() else None


def _pdf_with_pictures(text: str, title: str, out: Path) -> bool:
    """A note with pictures becomes a PDF through the print backend (reportlab). False = fall back to the plain writer."""
    try:
        import importlib.util
        spec = importlib.util.spec_from_file_location("nyxus_print_io", Path(__file__).with_name("print-io.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        blocks, buf = [], []
        for ln in text.replace("\r", "").split("\n"):
            m = IMG_LINE.match(ln)
            f = _media_file(m.group(2)) if m else None
            if f:
                if buf:
                    blocks.append({"t": "text", "text": "\n".join(buf)})
                    buf = []
                blocks.append({"t": "image", "path": str(f)})
            else:
                buf.append(ln)
        if buf:
            blocks.append({"t": "text", "text": "\n".join(buf)})
        # the first line is the title: the print writer draws it as the heading, so take it out of the body
        if blocks and blocks[0].get("t") == "text":
            parts = blocks[0]["text"].split("\n", 1)
            blocks[0]["text"] = parts[1] if len(parts) > 1 else ""
        mod._build_pdf({"kind": "note", "title": title, "blocks": blocks}, "A4", "portrait", out)
        return True
    except Exception:  # noqa: BLE001
        return False


def _pdf_reportlab(text: str, title: str, out: Path) -> bool:
    """Every note PDF goes through the print backend (reportlab, the Print sheet's own writer): real headings,
    lists, checkboxes, quotes, code, tables, and the pictures embedded. False = fall back to the plain writer."""
    try:
        import importlib.util
        spec = importlib.util.spec_from_file_location("nyxus_print_io", Path(__file__).with_name("print-io.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        blocks: list[dict] = []
        code: list[str] = []

        def flush_code() -> None:
            if code:
                blocks.append({"t": "code", "text": "\n".join(code)})
                code.clear()
        first_h = True
        for b in _blocks(text):
            k = b[0]
            if k != "code":
                flush_code()
            if k == "code":
                code.append(b[2])
            elif k == "gap":
                blocks.append({"t": "gap"})
            elif k == "h":
                if first_h and b[1] == 1:
                    first_h = False     # the first line is the title: the writer draws it as the heading
                    continue
                first_h = False
                blocks.append({"t": "h", "level": b[1], "text": b[2]})
            elif k == "hr":
                blocks.append({"t": "hr"})
            elif k == "task":
                blocks.append({"t": "task", "indent": b[1], "text": b[2], "done": bool(b[3][0]), "due": b[3][1]})
            elif k == "li":
                blocks.append({"t": "li", "indent": b[1], "text": b[2], "num": b[3]})
            elif k == "quote":
                blocks.append({"t": "quote", "text": b[2]})
            elif k == "img":
                f = _media_file(b[3])
                blocks.append({"t": "image", "path": str(f)} if f else {"t": "p", "text": "[picture: %s]" % (b[2] or Path(b[3]).name)})
            elif k == "file":
                blocks.append({"t": "p", "text": "[attachment not included in the PDF: %s]" % b[2]})
            elif k == "table":
                blocks.append({"t": "table", **b[3]})
            else:
                blocks.append({"t": "p", "text": b[2]})
        flush_code()
        mod._build_pdf({"kind": "note", "title": title, "blocks": blocks}, "A4", "portrait", out)
        return out.is_file() and out.stat().st_size > 0
    except Exception:  # noqa: BLE001
        return False


# ── PICTURES + ATTACHMENTS (audit Q1). Everything a note shows or opens is a COPY inside notes/_media, written
# atomically (a hidden .NAME.tmpPID first, then linked to its final name, so a kill mid-copy never leaves a
# half picture under a real name; the draft sweep quarantines the leftover). Nothing is ever read back from the
# original path, nothing outside the notes folder is opened, and an attachment is never run.
PIC_CAP = 60 * 1024 * 1024            # a picture: 60 MB
FILE_CAP = 100 * 1024 * 1024          # any other attached file: 100 MB
PIX_CAP = 100_000_000                 # 100 megapixels (Qt refuses bigger decodes anyway)
SIDE_CAP = 30000
MANY_CAP = 20                         # files in one drop / paste / pick
FILE_DIR = "files"                    # attachments: notes/_media/files
SIZE_WORDS = ("small", "medium", "full")
# a file Notes will only SHOW in Files, never hand to the default app (it could run as a program)
RISKY_EXT = {".desktop", ".sh", ".bash", ".zsh", ".fish", ".csh", ".ksh", ".run", ".bin", ".appimage", ".exe", ".msi",
             ".bat", ".cmd", ".com", ".scr", ".ps1", ".vbs", ".jar", ".py", ".pyc", ".pl", ".rb", ".php", ".lua", ".elf",
             ".so", ".ko", ".deb", ".rpm", ".apk", ".command", ".x86_64", ".flatpakref", ".flatpakrepo", ".service",
             ".lnk", ".url", ".js", ".mjs", ".wsf", ".hta", ".reg"}
FILE_LINE = re.compile(r"^\s*\[([^\]]+)\]\((" + MEDIA + r"/[^)\s]+)\)\s*$")


def _sniff(head: bytes) -> str:
    """The picture type from the file's first bytes (never from its name): '' = not a picture Notes shows."""
    if head.startswith(b"\x89PNG\r\n\x1a\n"):
        return ".png"
    if head[:3] == b"\xff\xd8\xff":
        return ".jpg"
    if head[:6] in (b"GIF87a", b"GIF89a"):
        return ".gif"
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return ".webp"
    if head[:2] == b"BM":
        return ".bmp"
    if head[:4] in (b"II*\x00", b"MM\x00*"):
        return ".tif"
    return ""


def _plain_name(name: str, cap: int = 80) -> str:
    """A file name as it may appear INSIDE a note's Markdown: square brackets (they would end the link text) become
    round ones, angle brackets become ‹ › (no markup in any Markdown reader), control characters / new lines go.
    Shown as plain text everywhere."""
    s = name.replace("[", "(").replace("]", ")").replace("<", "\u2039").replace(">", "\u203a")
    s = re.sub(r"[\x00-\x1f\x7f]+", " ", s)
    s = " ".join(s.split())[:cap].strip()
    return s or "file"


def _note_ok(note: str) -> "Path | None":
    try:
        p = Path(note).expanduser().resolve()
        p.relative_to(ROOT.resolve())
    except (ValueError, OSError):
        return None
    if MEDIA in p.parts:
        return None
    return p


def _regular(src: str) -> "tuple[Path, os.stat_result] | str":
    """The source as a plain regular file (not a folder, device, pipe or socket), or a plain message why not."""
    f = Path(src).expanduser()
    try:
        st = os.stat(f)                       # follows a link: what it points at must be a regular file
    except OSError:
        return "That file is not there any more."
    import stat as _st
    if not _st.S_ISREG(st.st_mode):
        return "Only files can go into a note (not folders or devices)."
    return f, st


def _put(src: "Path | None", data: "bytes | None", sub: str, stem: str, ext: str) -> str:
    """Copy SRC (or DATA) into notes/_media[/sub] under a new, never-clashing name. Atomic: written to a hidden
    temp, fsynced, then hard-linked to the final name (exclusive) — or renamed when links are not allowed.
    Returns the path relative to the notes folder. Files are 0600: never executable."""
    d = ROOT / MEDIA / sub if sub else ROOT / MEDIA
    d.mkdir(parents=True, exist_ok=True)
    slug = re.sub(r"[^A-Za-z0-9._-]+", "-", stem).strip("-.")[:40] or ("picture" if not sub else "file")
    ext = re.sub(r"[^A-Za-z0-9.]+", "", ext.lower())[:12]
    stamp = time.strftime("%Y%m%d-%H%M%S")
    tmp = d / (".%s-%s%s.tmp%d" % (stamp, slug, ext, os.getpid()))
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as w:
            if data is not None:
                w.write(data)
            else:
                with open(src, "rb") as r:
                    shutil.copyfileobj(r, w, 1024 * 1024)
            w.flush()
            os.fsync(w.fileno())
        n = 0
        while True:
            dst = d / (f"{stamp}-{slug}{ext}" if n == 0 else f"{stamp}-{slug}-{n}{ext}")
            try:
                os.link(tmp, dst)
                break
            except FileExistsError:
                n += 1
            except OSError:
                if dst.exists():
                    n += 1
                    continue
                os.rename(tmp, dst)
                break
    finally:
        if tmp.exists():
            os.unlink(tmp)
    try:
        dfd = os.open(d, os.O_RDONLY)
        os.fsync(dfd)
        os.close(dfd)
    except OSError:
        pass
    return str(dst.relative_to(ROOT))


def _dims(path: Path) -> "tuple[int, int] | None":
    try:
        r = subprocess.run(["identify", "-format", "%w %h", str(path) + "[0]"], capture_output=True, text=True, timeout=20)
    except (FileNotFoundError, subprocess.TimeoutExpired):
        return None
    if r.returncode != 0:
        return (-1, -1)
    try:
        w, h = (int(x) for x in r.stdout.split()[:2])
        return w, h
    except ValueError:
        return (-1, -1)


def _too_big_pixels(w: int, h: int) -> str:
    if w > SIDE_CAP or h > SIDE_CAP or w * h > PIX_CAP:
        return "That picture is too big to show (%d × %d). Pictures up to 100 megapixels fit." % (w, h)
    return ""


def _picture(src: Path, size: int, name: str) -> dict:
    if size > PIC_CAP:
        return {"ok": False, "error": "That picture is over 60 MB, so it was not added."}
    with open(src, "rb") as fh:
        ext = _sniff(fh.read(16))
    if not ext:
        return {"ok": False, "error": "That is not a picture Notes can show (png, jpg, gif, webp, bmp, tiff)."}
    dm = _dims(src)
    if dm == (-1, -1):
        return {"ok": False, "error": "That file could not be read as a picture."}
    if dm and _too_big_pixels(*dm):
        return {"ok": False, "error": _too_big_pixels(*dm)}
    rel = _put(src, None, "", Path(name).stem, ext)
    alt = _plain_name(Path(name).stem, 60)
    return {"ok": True, "kind": "picture", "rel": rel, "md": f"![{alt}]({rel})"}


def _attachment(src: Path, size: int, name: str) -> dict:
    if size > FILE_CAP:
        return {"ok": False, "error": "That file is over 100 MB, so it was not attached."}
    p = Path(name)
    rel = _put(src, None, FILE_DIR, p.stem, p.suffix)
    return {"ok": True, "kind": "file", "rel": rel, "md": f"[{_plain_name(p.name)}]({rel})"}


def _add_one(src: str, mode: str) -> dict:
    got = _regular(src)
    if isinstance(got, str):
        return {"ok": False, "error": got}
    f, st = got
    try:
        if mode == "picture" or (mode == "auto" and f.suffix.lower() in IMG_EXT):
            r = _picture(f, st.st_size, f.name)
            if mode == "auto" and not r["ok"] and r["error"].startswith("That is not a picture"):
                return _attachment(f, st.st_size, f.name)   # a .png that is really something else: attach it, never show it
            return r
        return _attachment(f, st.st_size, f.name)
    except OSError as e:
        return {"ok": False, "error": "Could not copy it into the note: %s" % (e.strerror or e)}


def _many(note: str, srcs: list, mode: str) -> dict:
    if _note_ok(note) is None:
        return {"ok": False, "error": "refusing a note outside the notes folder"}
    if not srcs:
        return {"ok": False, "error": "Nothing to add."}
    if len(srcs) > MANY_CAP:
        return {"ok": False, "error": "That is %d files. Add up to %d at a time." % (len(srcs), MANY_CAP)}
    md, errors, kinds = [], [], []
    for s in srcs:
        r = _add_one(s, mode)
        if r["ok"]:
            md.append(r["md"])
            kinds.append(r["kind"])
        else:
            errors.append("%s: %s" % (_plain_name(Path(s).name, 60), r["error"]))
    out = {"ok": bool(md), "md": "\n".join(md), "pictures": kinds.count("picture"), "files": kinds.count("file"), "errors": errors}
    if not md:
        out["error"] = errors[0].split(": ", 1)[-1] if len(errors) == 1 else "; ".join(errors)
    if len(md) == 1:
        out["rel"] = re.search(r"\((" + MEDIA + r"/[^)]+)\)", md[0]).group(1)
    return out


def cmd_addimage(note: str, src: str) -> None:
    """A picture goes into the notes' folder of pictures (notes/_media), under a new name; the original is not touched.
    Prints {"ok", "rel", "md"}: the Markdown line to put in the note."""
    _inside(note)
    json.dump(_many(note, [src], "picture"), sys.stdout)


def cmd_add(note: str, srcs: list) -> None:
    """Pictures AND other files in one go (a drop, a paste, the Attach picker): a real picture becomes a picture
    line, anything else an attachment line [name](_media/files/...). ONE answer, so the note gets ONE edit."""
    _inside(note)
    json.dump(_many(note, srcs, "auto"), sys.stdout)


def cmd_addfile(note: str, srcs: list) -> None:
    """Attach as a FILE chip whatever it is (Attach file…)."""
    _inside(note)
    json.dump(_many(note, srcs, "file"), sys.stdout)


def _store_image(data: bytes, ext: str, name: str) -> None:
    if len(data) > PIC_CAP:
        return json.dump({"ok": False, "error": "That picture is over 60 MB, so it was not pasted."}, sys.stdout)
    real = _sniff(data[:16])
    if not real:
        return json.dump({"ok": False, "error": "The clipboard picture could not be read."}, sys.stdout)
    rel = _put(None, data, "", name, real)
    dm = _dims(ROOT / rel)
    if dm and dm != (-1, -1) and _too_big_pixels(*dm):
        # it is already copied: keep it (nothing is deleted) but do not put it in the note
        return json.dump({"ok": False, "error": _too_big_pixels(*dm)}, sys.stdout)
    json.dump({"ok": True, "kind": "picture", "rel": rel, "md": f"![{_plain_name(name, 60)}]({rel})"}, sys.stdout)


def cmd_pasteimage(note: str) -> None:
    """The clipboard's picture, if it holds one (a screenshot, a copied image), or copied files (from Files): pictures
    go in as pictures, other files as attachments."""
    _inside(note)
    try:
        t = subprocess.run(["wl-paste", "--list-types"], capture_output=True, text=True, timeout=5)
    except (FileNotFoundError, subprocess.TimeoutExpired):
        return json.dump({"ok": False, "none": True}, sys.stdout)
    types = t.stdout.split() if t.returncode == 0 else []
    for mt, ext in (("image/png", ".png"), ("image/jpeg", ".jpg"), ("image/webp", ".webp"), ("image/gif", ".gif"), ("image/bmp", ".bmp")):
        if mt in types:
            try:
                r = subprocess.run(["wl-paste", "-t", mt], capture_output=True, timeout=20)
            except subprocess.TimeoutExpired:
                return json.dump({"ok": False, "error": "The clipboard picture took too long to arrive."}, sys.stdout)
            if r.returncode == 0 and r.stdout:
                return _store_image(r.stdout, ext, "pasted")
    if "text/uri-list" in types:
        r = subprocess.run(["wl-paste", "-t", "text/uri-list"], capture_output=True, text=True, timeout=5)
        uris = [u.strip() for u in r.stdout.split("\n") if u.strip() and not u.startswith("#")]
        paths = [urllib.parse.unquote(urllib.parse.urlparse(u).path) for u in uris if u.startswith("file://")]
        if paths and len(paths) == len(uris):
            return json.dump(_many(note, paths, "auto"), sys.stdout)
    json.dump({"ok": False, "none": True}, sys.stdout)


def _media_rel(rel: str) -> "Path | None":
    """REL as a file inside notes/_media only (no absolute path, no .., no link out of it)."""
    if not rel or rel.startswith("/") or ".." in Path(rel).parts or not rel.startswith(MEDIA + "/"):
        return None
    try:
        p = (ROOT / rel).resolve()
        p.relative_to((ROOT / MEDIA).resolve())
    except (ValueError, OSError):
        return None
    return p if p.is_file() else None


def cmd_opencheck(rel: str) -> None:
    """Before an attachment is opened with the default app: it must be a file inside notes/_media, and not a
    program, script or launcher (by name AND by its first bytes). Prints {"ok", "path", "safe", "why"}."""
    p = _media_rel(rel)
    if p is None:
        return json.dump({"ok": False, "error": "That attachment is not in the notes folder any more."}, sys.stdout)
    safe, why = True, ""
    low = p.name.lower()
    if p.suffix.lower() in RISKY_EXT or low.endswith(".pkg.tar.zst") or low.endswith(".pkg.tar.xz"):
        safe, why = False, "program"
    else:
        try:
            with open(p, "rb") as fh:
                head = fh.read(4)
        except OSError:
            head = b""
        if head.startswith(b"\x7fELF") or head.startswith(b"#!") or head.startswith(b"MZ"):
            safe, why = False, "program"
    try:
        if os.stat(p).st_mode & 0o111:
            os.chmod(p, 0o600)                               # never runnable from the notes folder
    except OSError:
        pass
    json.dump({"ok": True, "path": str(p), "safe": safe, "why": why, "bytes": p.stat().st_size}, sys.stdout)


def cmd_mediainfo(rels: list) -> None:
    """Size + kind for each attachment the open note shows (the chips): {rel: {"bytes", "missing"}}."""
    out = {}
    for rel in rels[:200]:
        p = _media_rel(rel)
        out[rel] = {"bytes": p.stat().st_size, "missing": False} if p else {"bytes": 0, "missing": True}
    json.dump(out, sys.stdout)


def _export_dir() -> Path:
    try:
        r = subprocess.run(["xdg-user-dir", "DOCUMENTS"], capture_output=True, text=True, timeout=5)
        base = Path(r.stdout.strip()) if r.returncode == 0 and r.stdout.strip() else Path.home() / "Documents"
        if base.resolve() == Path.home().resolve():      # xdg-user-dir answers $HOME when no Documents folder is configured
            base = Path.home() / "Documents"
    except (OSError, subprocess.TimeoutExpired):
        base = Path.home() / "Documents"
    return base / "Notes export"


def cmd_export(path: str, fmt: str, dest: str = "") -> None:
    """Write a note out as markdown (.md, the text as it is), plain text (.txt) or a PDF. Never overwrites a
    file: a clash gets -1, -2 ... Prints {"ok", "path"}."""
    p = _inside(path)
    fmt = fmt.lower().lstrip(".")
    if fmt not in ("md", "txt", "pdf"):
        json.dump({"ok": False, "error": "formats are md, txt and pdf"}, sys.stdout)
        return
    try:
        text = p.read_text(encoding="utf-8", errors="replace")
    except OSError as e:
        json.dump({"ok": False, "error": str(e)}, sys.stdout)
        return
    if text.startswith(LOCK):
        json.dump({"ok": False, "error": "unlock the note first: a locked note is not exported"}, sys.stdout)
        return
    title = _title_snip(p)[0]
    d = Path(dest).expanduser() if dest else _export_dir()
    made = None
    try:
        d.mkdir(parents=True, exist_ok=True)
        slug = re.sub(r"[^A-Za-z0-9._-]+", "-", title).strip("-.")[:60] or p.stem
        for out in _free_names(d, slug, f".{fmt}"):
            try:
                out.open("xb").close()                     # the name is ours: two exports at once do not share one
                made = out
                break
            except FileExistsError:
                continue
        pics = [m for m in (IMG_LINE.match(x) for x in text.split("\n")) if m]
        files = [m for m in (FILE_LINE.match(x) for x in text.split("\n")) if m and _media_rel(m.group(2))]
        if fmt == "md":
            body = text if text.endswith("\n") else text + "\n"
            if files:
                # attachments travel the same way as pictures: copied into NAME-files, the links pointed there
                adir = d / (out.stem + "-files")
                adir.mkdir(exist_ok=True)

                def carry(m: "re.Match[str]") -> str:
                    srcf = _media_rel(m.group(3))
                    if not srcf:
                        return m.group(0)
                    dst = adir / srcf.name
                    k = 0
                    while dst.exists():
                        k += 1
                        dst = adir / ("%s-%d%s" % (srcf.stem, k, srcf.suffix))
                    shutil.copyfile(srcf, dst)
                    os.chmod(dst, 0o600)
                    return "%s[%s](%s/%s)%s" % (m.group(1), m.group(2), adir.name, dst.name, m.group(4))
                body = re.sub(r"(?m)^(\s*)\[([^\]]+)\]\((" + MEDIA + r"/[^)\s]+)\)(\s*)$", carry, body)
            if pics:
                # the pictures travel with the note: copied beside it, the links rewritten to point there
                fdir = d / (out.stem + "-files")
                fdir.mkdir(exist_ok=True)

                def move(m: "re.Match[str]") -> str:
                    srcf = _media_file(m.group(2))
                    if not srcf:
                        return m.group(0)
                    dst = fdir / srcf.name
                    k = 0
                    while dst.exists():
                        k += 1
                        dst = fdir / ("%s-%d%s" % (srcf.stem, k, srcf.suffix))
                    shutil.copy2(srcf, dst)
                    return "![%s](%s/%s)" % (m.group(1), fdir.name, dst.name)
                body = re.sub(r"(?m)^(\s*)!\[([^\]]*)\]\(([^)\s]+)\)(\s*)$",
                              lambda m: m.group(1) + move(re.match(r"!\[([^\]]*)\]\(([^)\s]+)\)", m.group(0).strip())) + m.group(4), body)
            out.write_text(body, encoding="utf-8")
        left = 0                              # pictures / attachments the format cannot carry (the caller says so)
        if fmt == "txt":
            out.write_text(_to_txt(text), encoding="utf-8")
            left = len(pics) + len(files)
        elif fmt == "pdf":
            if _pdf_reportlab(text, title, out):
                left = len(files)
            elif pics and _pdf_with_pictures(text, title, out):
                left = len(files)
            else:
                out.write_bytes(_to_pdf(text, title))
                left = len(pics) + len(files)
        json.dump({"ok": True, "path": str(out), "bytes": out.stat().st_size, "left_out": left,
                   "pictures": len(pics), "files": len(files)}, sys.stdout)
    except OSError as e:
        if made:
            with contextlib.suppress(OSError):
                made.unlink()                              # half an export is not one
        json.dump({"ok": False, "error": str(e)}, sys.stdout)


def _in_drafts(path: str) -> Path:
    p = Path(path).expanduser()
    if p.parent.resolve() != DRAFTS.resolve() or not p.name.endswith(".txt"):
        sys.exit("refusing a file outside the drafts folder")
    return p


def cmd_draft_prep(paths: list[str]) -> None:
    """Make the drafts folder 0700 and each named draft file 0600 BEFORE the window writes note text into it.
    An existing draft is never emptied or changed, only its mode (an older 0644 one is tightened)."""
    try:
        DRAFTS.mkdir(parents=True, exist_ok=True)
        os.chmod(DRAFTS, 0o700)
        for raw in paths:
            p = _in_drafts(raw)
            os.close(os.open(p, os.O_WRONLY | os.O_CREAT, 0o600))
            os.chmod(p, 0o600)
        json.dump({"ok": True, "dir": str(DRAFTS)}, sys.stdout)
    except OSError as e:
        json.dump({"ok": False, "error": str(e)}, sys.stdout)


def cmd_draft_clear(path: str) -> None:
    """Empty a draft in place once its note is saved (the file and its 0600 mode stay; nothing is deleted)."""
    p = _in_drafts(path)
    try:
        if p.exists():
            with open(p, "r+", encoding="utf-8") as f:
                f.truncate(0)
        json.dump({"ok": True}, sys.stdout)
    except OSError as e:
        json.dump({"ok": False, "error": str(e)}, sys.stdout)


def _read_draft(p: Path) -> tuple[str, str | None, str]:
    """(note path, base signature or None, body). The base is the on-disk text the draft was typed on top of."""
    return _split_draft(p.read_text(encoding="utf-8", errors="replace"))


def cmd_draft_read(path: str) -> None:
    """The draft as the window must judge it: which note, the on-disk base it was typed on, the text. Read here,
    fresh from disk, so the window never decides on a cached copy of another note's draft."""
    p = _in_drafts(path)
    try:
        note, base, body = _read_draft(p) if p.exists() else ("", None, "")
    except OSError as e:
        json.dump({"ok": False, "error": str(e)}, sys.stdout)
        return
    json.dump({"ok": True, "note": note, "base": base, "body": body}, sys.stdout)


def draft_name(note: str) -> str:
    """The draft file name Notes.qml's draftPathFor() gives NOTE: djb2-xor over the UTF-16 code units (as JS
    charCodeAt sees them), so both sides always agree."""
    h = 5381
    units = note.encode("utf-16-le", "surrogatepass")
    for i in range(0, len(units), 2):
        h = ((h * 33) & 0xFFFFFFFF) ^ (units[i] | (units[i + 1] << 8))
    return "notes-draft-%x.txt" % h


_SLOT_RE = re.compile(r"^notes-draft-([0-9a-f]+)(?:-([0-9]+))?\.txt$")


def _slots_of(note: str) -> list[Path]:
    """Every draft file that may hold NOTE's text: its own name first, then the -2, -3 ... names a note gets when
    its own name is held by another note's text (a 32-bit name collision, or a damaged first line)."""
    prim = draft_name(note)
    stem = prim[:-4]
    alts = []
    if DRAFTS.is_dir():
        for f in DRAFTS.iterdir():
            m = _SLOT_RE.match(f.name)
            if m and m.group(2) and f.name.startswith(stem + "-"):
                alts.append((int(m.group(2)), f))
    return [DRAFTS / prim] + [f for _n, f in sorted(alts)]


def _is_own_slot(f: Path, note: str) -> bool:
    m = _SLOT_RE.match(f.name)
    return bool(m) and "notes-draft-%s.txt" % m.group(1) == draft_name(note)


def _note_in_store(note: str) -> bool:
    """The header names a real note file inside the notes store (not a damaged line, not a file elsewhere)."""
    try:
        p = Path(note)
        if not p.is_absolute():
            return False
        p.resolve().relative_to(ROOT.resolve())
        return p.is_file()
    except (OSError, ValueError):
        return False


def _split_draft(d: str) -> tuple[str, str | None, str]:
    nl = d.find("\n")
    if nl < 0:
        return d, None, ""
    note, rest = d[:nl], d[nl + 1:]
    if rest.startswith(DRAFT_BASE):
        nl2 = rest.find("\n")
        if nl2 < 0:
            return note, rest[len(DRAFT_BASE):], ""
        return note, rest[len(DRAFT_BASE):nl2], rest[nl2 + 1:]
    return note, None, rest


def _recover_fd(fd: int, book: str, suffix: str) -> dict:
    """Turn the draft open on FD (locked by the caller) into a "(recovered)" note. The text is read through FD and
    the draft is emptied through FD, so if the window replaces the draft file meanwhile (an atomic rename) the new
    text is never touched. The draft is emptied ONLY after the new note is written and reads back exactly.
    Idempotent: if a "(recovered...)" note with exactly this text already exists (a crash between the write and the
    emptying), that one is reused and no second copy is made."""
    os.lseek(fd, 0, os.SEEK_SET)
    raw = b""
    while True:
        chunk = os.read(fd, 1 << 20)
        if not chunk:
            break
        raw += chunk
    note, _base, body = _split_draft(raw.decode("utf-8", errors="replace"))
    if not body.strip():
        return {"ok": False, "empty": True, "error": "the draft is empty"}
    nl = body.find("\n")
    first, rest = (body, "\n") if nl < 0 else (body[:nl], body[nl:])
    if not first.strip():
        first = Path(note).stem or "Note"
    text = first + suffix + rest
    ROOT.mkdir(parents=True, exist_ok=True)
    d = _book_dir(book)
    try:                                                  # next to the original note when its folder is in the store
        if Path(note).is_absolute():
            cand = Path(note).resolve().parent
            cand.relative_to(ROOT.resolve())
            if cand.is_dir() and not cand.name.startswith(".") and cand.name != MEDIA:
                d = cand
    except (OSError, ValueError):
        pass
    d.mkdir(parents=True, exist_ok=True)
    name = Path(note).name
    for e in (".md", ".txt"):
        if e in name:
            name = name[:name.rindex(e)] + e                # "Kites.md.corrupt" -> "Kites.md"
            break
    stem = re.sub(r"[^\w.() -]", "-", Path(name).stem).strip(". ")[:80] or "note"
    ext = Path(name).suffix if Path(name).suffix in (".md", ".txt") else ".txt"
    out = None
    for f in sorted(d.glob(f"{glob_escape(stem)} (recovered*){ext}")):
        try:
            if f.is_file() and f.read_text(encoding="utf-8") == text:
                out = f                                   # already kept by an earlier run: never a duplicate
                break
        except OSError:
            pass
    if out is None:
        out, err = _create_exclusive(d, stem, ext, text)
        back = None
        if out is not None:
            try:
                back = out.read_text(encoding="utf-8")
            except OSError as e:
                err = err or str(e)
        if err or back != text:
            return {"ok": False, "error": err or "the recovered note did not read back"}
    os.ftruncate(fd, 0)                                   # empty in place: the 0600 file and its mode stay
    return {"ok": True, "path": out.as_posix(), "title": (first.lstrip("#").strip() or out.stem) + suffix,
            "note": note}


# Why a draft could not be kept as a note (the window words each one differently):
#   "symlink"  the draft slot is a link (never followed), "nolink" the notes folder has no hard links, else "write".
_NOLINK_MARK = "no hard links"
_NOLINK_ERRNOS = (errno.EPERM, errno.EOPNOTSUPP, errno.EXDEV, errno.EMLINK, errno.ENOSYS)


def _fail_reason(err) -> str:
    if isinstance(err, OSError):
        return "symlink" if err.errno == errno.ELOOP else "write"
    return "nolink" if str(err).startswith(_NOLINK_MARK) else "write"


def _create_exclusive(d: Path, stem: str, ext: str, text: str) -> tuple:
    """Write TEXT to a NEW "(recovered...)" file in D, never onto a name that exists or appears meanwhile (D8):
    the text goes to a fsynced tmp file, then os.link() publishes it under the first free name. link() fails with
    EEXIST if the name is taken, so a concurrent recovery's file is never overwritten; we move on to the next n.
    If the taken file already holds exactly this text (a racing run kept the same draft), reuse it.
    Returns (path | None, error)."""
    tmp = d / f".{stem} (recovered){ext}.tmp{os.getpid()}-{time.monotonic_ns()}"
    try:
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "wb") as fh:
            fh.write(text.encode("utf-8"))
            fh.flush()
            os.fsync(fh.fileno())
        n = 1
        while True:
            out = d / (f"{stem} (recovered){ext}" if n == 1 else f"{stem} (recovered {n}){ext}")
            try:
                os.link(tmp, out)
                return out, ""
            except FileExistsError:
                try:
                    if out.is_file() and out.read_text(encoding="utf-8") == text:
                        return out, ""
                except OSError:
                    pass
                n += 1
    except OSError as e:
        mark = f"{_NOLINK_MARK}: " if e.errno in _NOLINK_ERRNOS else ""
        return None, f"{mark}could not save {stem}: {e.strerror or e}"
    finally:
        try:
            tmp.unlink()
        except OSError:
            pass


def glob_escape(s: str) -> str:
    return re.sub(r"([*?\[])", r"[\1]", s)


def _with_draft(p: Path, fn):
    """Open draft P (never following a link out of the folder), take its lock, run fn(fd)."""
    fd = os.open(p, os.O_RDWR | os.O_NOFOLLOW)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        return fn(fd)
    finally:
        os.close(fd)


def _peek(fd: int) -> tuple[str, str | None, str]:
    os.lseek(fd, 0, os.SEEK_SET)
    raw = b""
    while True:
        chunk = os.read(fd, 1 << 20)
        if not chunk:
            break
        raw += chunk
    return _split_draft(raw.decode("utf-8", errors="replace"))


def _already_saved(note: str, body: str) -> bool:
    """The draft's text is exactly what its note holds on disk now: there is nothing left to keep."""
    try:
        return _note_in_store(note) and Path(note).read_text(encoding="utf-8") == body
    except OSError:
        return False


def cmd_recover_draft(draft: str, book: str, suffix: str) -> None:
    """The note changed on disk after the shell died with unsaved text in its draft: keep BOTH. The draft's text
    becomes a NEW note next to the original (its first line gets SUFFIX); the original is not touched. The draft
    is emptied only once the new note is safely on disk, so a failure here loses nothing."""
    p = _in_drafts(draft)
    try:
        r = _with_draft(p, lambda fd: _recover_fd(fd, book, suffix))
    except OSError as e:
        r = {"ok": False, "error": str(e)}
    r.pop("empty", None)
    json.dump(r, sys.stdout)


def cmd_draft_slot(note: str, book: str, suffix: str) -> None:
    """Choose the draft file NOTE's unsaved text goes to, and make it 0600 before anything is written.
    A draft file that holds text this note does not own is never written over:
      - another EXISTING note's own draft (two note paths whose names hash to the same 32-bit draft name) is left
        exactly as it is for that note's normal restore, and this note takes the next free -2, -3 ... name;
      - a draft whose first line is damaged or names a note that is gone becomes a "(recovered)" note first
        (recovered[] tells the window, which tells the person); only then is the file reused. If keeping it fails,
        it stays exactly as it is and this note takes another name."""
    try:
        DRAFTS.mkdir(parents=True, exist_ok=True)
        os.chmod(DRAFTS, 0o700)
    except OSError as e:
        json.dump({"ok": False, "error": str(e)}, sys.stdout)
        return
    cands = _slots_of(note)
    mine = mine_empty = None
    free, held, recovered, failed = [], set(), [], []
    for c in cands:
        if not c.exists():
            continue
        try:
            def judge(fd, c=c):
                nonlocal mine, mine_empty
                n, _b, body = _peek(fd)
                if not body.strip():                      # nothing typed in it: free to use
                    if n == note and mine_empty is None:
                        mine_empty = c
                    else:
                        free.append(c)
                    return
                if n == note:
                    if mine is None:
                        mine = c                          # this note's own crash draft: the normal restore reads it
                        return
                    # a second draft of this same note: kept as its own note below, never dropped
                elif _already_saved(n, body):
                    os.ftruncate(fd, 0)
                    free.append(c)
                    return
                elif _note_in_store(n) and _is_own_slot(c, n):
                    held.add(c)                           # another note's own unsaved text (a 32-bit name collision):
                    return                                # left for that note's normal restore; this note moves on
                r = _recover_fd(fd, book, suffix)         # a damaged first line, or its note is gone: keep it as a note
                if r.get("ok"):
                    recovered.append(r)
                    free.append(c)
                else:
                    held.add(c)
                    failed.append({"draft": c.as_posix(), "error": r.get("error", ""), "reason": _fail_reason(r.get("error", ""))})
            _with_draft(c, judge)
        except OSError as e:
            held.add(c)
            failed.append({"draft": c.as_posix(), "error": str(e), "reason": _fail_reason(e)})
    slot = mine or mine_empty
    if slot is None:
        for c in cands:
            if c not in held and (not c.exists() or c in free):
                slot = c
                break
    if slot is None:
        stem = draft_name(note)[:-4]
        k = 2
        while (DRAFTS / f"{stem}-{k}.txt") in held or (DRAFTS / f"{stem}-{k}.txt").exists():
            k += 1
        slot = DRAFTS / f"{stem}-{k}.txt"
    try:
        os.close(os.open(slot, os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW, 0o600))
        os.chmod(slot, 0o600)
    except OSError as e:
        json.dump({"ok": False, "error": str(e), "recovered": recovered, "failed": failed}, sys.stdout)
        return
    json.dump({"ok": True, "path": slot.as_posix(), "recovered": recovered, "failed": failed}, sys.stdout)


def cmd_draft_read_for(note: str) -> None:
    """NOTE's own crash draft (the slot whose first line names it and holds text), read fresh from disk."""
    for c in _slots_of(note):
        try:
            n, base, body = _with_draft(c, _peek) if c.exists() else ("", None, "")
        except OSError as e:
            json.dump({"ok": False, "error": str(e)}, sys.stdout)
            return
        if n == note and body:
            json.dump({"ok": True, "path": c.as_posix(), "note": n, "base": base, "body": body}, sys.stdout)
            return
    json.dump({"ok": True, "path": "", "note": "", "base": None, "body": ""}, sys.stdout)


_TMP_RE = re.compile(r"^\..+\.tmp(\d+)(?:-\d+)?$")


def _sweep_tmp(top: Path, recurse: bool, quarantine: Path) -> list:
    """A write killed mid-way leaves a hidden ".NAME.tmpPID" file. When its PID is gone and it is over a minute old,
    MOVE it into QUARANTINE (a hidden folder next to the notes; never deleted, so no text can be lost). Returns the
    list of moved file names."""
    moved = []
    if not top.is_dir():
        return moved
    it = []
    if recurse:
        for r, ds, fs in os.walk(top):
            ds[:] = [d for d in ds if not d.startswith(".")]
            it += [Path(r) / f for f in fs]
    else:
        it = [f for f in top.iterdir() if f.is_file()]
    for f in it:
        m = _TMP_RE.match(f.name)
        if not m or f.is_symlink():
            continue
        try:
            os.kill(int(m.group(1)), 0)
            continue                                      # that process is still running: it may be mid-write
        except ProcessLookupError:
            pass
        except (OSError, OverflowError, ValueError):
            continue                                      # permission (it exists), or a PID too odd to be ours
        try:
            if time.time() - f.stat().st_mtime < 60:
                continue
            quarantine.mkdir(parents=True, exist_ok=True)
            k = 0
            while True:
                dest = quarantine / (f.name if k == 0 else f"{f.name}.{k}")
                try:
                    os.link(f, dest)                      # exclusive: never onto an existing quarantined file
                    break
                except FileExistsError:
                    k += 1
            os.unlink(f)
            moved.append(f.name)
        except OSError:
            continue
    return moved


def cmd_draft_scan(book: str, suffix: str) -> None:
    """When the Notes window starts: every draft with text that no note will ever open again becomes a
    "(recovered)" note: its note is gone (deleted or renamed outside Notes after a crash), its first line is
    damaged, or the file is not one of its note's own draft names. A draft whose note exists and owns that name is
    left for the normal restore when the note is opened. Running it twice makes nothing twice (a kept draft is
    emptied, and an identical "(recovered)" note is reused)."""
    recovered, failed = [], []
    swept = _sweep_tmp(ROOT, True, ROOT / ".quarantine") + _sweep_tmp(DRAFTS, False, DRAFTS / ".quarantine")
    if not DRAFTS.is_dir():
        json.dump({"ok": True, "recovered": [], "failed": [], "swept": swept}, sys.stdout)
        return
    for f in sorted(DRAFTS.iterdir()):
        if not _SLOT_RE.match(f.name) or f.is_symlink() or not f.is_file():
            continue
        try:
            def judge(fd):
                n, _b, body = _peek(fd)
                if not body.strip():
                    return None                           # nothing typed: no junk note
                if _note_in_store(n) and _is_own_slot(f, n):
                    return None                           # its note will restore it when opened
                if _already_saved(n, body):
                    os.ftruncate(fd, 0)
                    return None
                return _recover_fd(fd, book, suffix)
            r = _with_draft(f, judge)
        except OSError as e:
            r = {"ok": False, "error": str(e), "reason": _fail_reason(e)}
        if r is None or r.get("empty"):
            continue
        if r.get("ok"):
            recovered.append(r)
        else:
            failed.append({"draft": f.as_posix(), "error": r.get("error", ""), "reason": _fail_reason(r.get("error", ""))})
    json.dump({"ok": True, "recovered": recovered, "failed": failed, "swept": swept}, sys.stdout)


def main() -> int:
    op = sys.argv[1] if len(sys.argv) > 1 else "list"
    if op == "list":
        cmd_list()
        return 0
    if op == "books":
        cmd_books()
        return 0
    if op == "create-book" and len(sys.argv) > 2:
        cmd_create_book(" ".join(sys.argv[2:]))
        return 0
    if op == "create":
        a = sys.argv[2:]
        book = a[0] if a and not a[0].startswith("--") else DEFAULT_BOOK
        name = a[a.index("--name") + 1] if "--name" in a and a.index("--name") + 1 < len(a) else ""
        text = _arg(a[a.index("--text-uri") + 1]) if "--text-uri" in a and a.index("--text-uri") + 1 < len(a) else ""
        cmd_create(book, name, text)
        return 0
    if op == "index":
        cmd_index()
        return 0
    if op == "pin" and len(sys.argv) > 2:
        cmd_pin(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else "")
        return 0
    if op == "move" and len(sys.argv) > 3:
        cmd_move(sys.argv[2], sys.argv[3])
        return 0
    if op == "patch" and len(sys.argv) > 5:
        cmd_patch(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5])
        return 0
    if op == "append" and len(sys.argv) > 3:
        cmd_append(sys.argv[2], sys.argv[3])
        return 0
    if op == "due":
        cmd_due()
        return 0
    if op == "export" and len(sys.argv) > 3:
        cmd_export(sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else "")
        return 0
    if op == "import" and len(sys.argv) > 2:
        cmd_import(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else DEFAULT_BOOK)
        return 0
    if op == "trash" and len(sys.argv) > 2:
        cmd_trash(sys.argv[2])
        return 0
    if op == "addimage" and len(sys.argv) > 3:
        cmd_addimage(sys.argv[2], sys.argv[3])
        return 0
    if op == "pasteimage" and len(sys.argv) > 2:
        cmd_pasteimage(sys.argv[2])
        return 0
    if op == "add" and len(sys.argv) > 3:
        cmd_add(sys.argv[2], sys.argv[3:])
        return 0
    if op == "addfile" and len(sys.argv) > 3:
        cmd_addfile(sys.argv[2], sys.argv[3:])
        return 0
    if op == "opencheck" and len(sys.argv) > 2:
        cmd_opencheck(sys.argv[2])
        return 0
    if op == "mediainfo":
        cmd_mediainfo(sys.argv[2:])
        return 0
    if op == "backup" and len(sys.argv) > 2:
        cmd_backup(sys.argv[2])
        return 0
    if op == "lock" and len(sys.argv) > 2:
        cmd_lock(sys.argv[2])
        return 0
    if op == "unlock" and len(sys.argv) > 2:
        cmd_unlock(sys.argv[2])
        return 0
    if op == "draft-prep" and len(sys.argv) > 2:
        cmd_draft_prep(sys.argv[2:])
        return 0
    if op == "draft-read" and len(sys.argv) > 2:
        cmd_draft_read(sys.argv[2])
        return 0
    if op == "draft-clear" and len(sys.argv) > 2:
        cmd_draft_clear(sys.argv[2])
        return 0
    if op == "recover-draft" and len(sys.argv) > 3:
        cmd_recover_draft(sys.argv[2], sys.argv[3], _arg(sys.argv[4]) if len(sys.argv) > 4 else " (recovered)")
        return 0
    if op == "draft-slot" and len(sys.argv) > 3:
        cmd_draft_slot(sys.argv[2], sys.argv[3], _arg(sys.argv[4]) if len(sys.argv) > 4 else " (recovered)")
        return 0
    if op == "draft-read-for" and len(sys.argv) > 2:
        cmd_draft_read_for(sys.argv[2])
        return 0
    if op == "draft-scan" and len(sys.argv) > 2:
        cmd_draft_scan(sys.argv[2], _arg(sys.argv[3]) if len(sys.argv) > 3 else " (recovered)")
        return 0
    if op == "find" and len(sys.argv) > 2:
        cmd_find(sys.argv[2], " ".join(sys.argv[3:]))
        return 0
    print("usage: notes-io.py list|index|due|create|trash|pin|move|patch|append|export|add|addfile|addimage|pasteimage|opencheck|mediainfo|lock|unlock|find|draft-prep|draft-read|draft-read-for|draft-slot|draft-scan|draft-clear|recover-draft ...",
          file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
