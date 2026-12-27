#!/usr/bin/env python3
"""Reader backend for Reader.qml — PDF (poppler CLI), EPUB, plain text and Markdown.

Every command prints ONE JSON object on stdout. Nothing here ever waits on a keyboard.

Documents
  info <path>                       kind, title/author, pages + page sizes (PDF) or chapters (books),
                                    table of contents, metadata, the saved reading state
  chapter <path> <n>                one chapter of a book as Qt rich text (EPUB / TXT / MD)
  render <path> <page> <dpi> <rot> [tone]     one PDF page as a PNG (tone: none | night | sepia)
  renderset <path> <dpi> <rot> <tone> <p,p,..> several PDF pages; returns the ones now on disk
  thumbs <path> <from> <to> <w>     page thumbnails (PDF) into the document's cache
  words <path> <page>               word boxes of a PDF page (0..1 of the page), for selecting,
                                    highlighting and find
  find <path> <query> [case]        every match: PDF hits carry page + boxes, book hits carry chapter + nth
  toc <path>                        the PDF outline (kept for older callers)
  print <path>                      send to the printer (PDF, text, Markdown)
State  (~/.config/nyxus/reader.json: every change is read + changed + written under one lock; a failed save
        answers {"ok": false, "error"} and shows a notification, because the window does not wait for it)
  save <path> <json>                merge reading state (page, zoom, layout, marks, highlights, pos ...)
  last                              the most recently read document that still exists
  prefs | setprefs <json>           global reading preferences (type, theme, layout)
Library
  shelf                             every book the reader knows + every file in the library folders
  covers <path> [<path> ...]        make missing cover images; returns {path: png}
  addfolder <dir> | rmfolder <dir>  library folders (scanned, never written to)
  forget <path>                     take a book off the shelf (the file is not touched)
  add <path> [<path> ...]           put files on the shelf without opening them
  mark <path> <finished|unread|reading>
Notes
  notes <path>                      bookmarks + highlights + notes as Markdown text
  export <path> <dest|->            write that Markdown to a file (default ~/Documents/Reader notes/)
Pickers
  pick | pickdir | picksave <name>  the Nyxus Open / Folder / Save dialog (Files pickx; zenity only without the shell)
"""
from __future__ import annotations

import contextlib
import fcntl
import hashlib
import html as htmlmod
import json
import os
import posixpath
import re
import shutil
import signal
import subprocess
import sys
import time
import urllib.parse
import zipfile
from html.parser import HTMLParser
from pathlib import Path
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nyxus_pick  # noqa: E402  (the Nyxus Open / Save dialog)
import nyxus_safe  # noqa: E402  (a damaged file is set aside, never written over)

STORE = Path.home() / ".config/nyxus/reader.json"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "nyxus" / "reader"
KINDS = {".pdf": "pdf", ".epub": "epub", ".txt": "txt", ".text": "txt", ".md": "md",
         ".markdown": "md", ".mdown": "md", ".mkd": "md"}
CONV_VERSION = "5"          # bump when the book conversion changes: old caches are rebuilt
WPM = 230                   # reading speed used for "time left"


def out(obj) -> None:
    json.dump(obj, sys.stdout, ensure_ascii=False)


def _run(cmd: list[str], timeout: int = 30) -> tuple[int, str, str]:
    try:
        # no keyboard: a helper must never sit waiting for a password or an answer
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                           stdin=subprocess.DEVNULL, errors="replace")
        return r.returncode, r.stdout or "", r.stderr or ""
    except subprocess.TimeoutExpired:
        return 124, "", "timed out"
    except Exception as e:  # noqa: BLE001
        return 1, "", str(e)


def _plain(err: str, what: str = "open") -> str:
    """Poppler's own words are for developers. Say it in a sentence."""
    low = (err or "").lower()
    if "password" in low or "encrypted" in low:
        return "This PDF is protected with a password."
    if "timed out" in low:
        return "This document took too long to %s." % what
    if "permission denied" in low:
        return "You do not have permission to read this file."
    if "no such file" in low:
        return "That file is not there any more."
    if "not a pdf" in low or "syntax error" in low or "xref" in low or "may be damaged" in low \
            or "couldn't read" in low or "end of file" in low or "incorrect" in low:
        return "This file is damaged, or it is not a document Reader can open."
    return "This document could not be %s." % ("shown" if what == "show" else "opened")


def _pw() -> list[str]:
    """A protected PDF's password comes in the environment (never on our own command line)."""
    pw = os.environ.get("READER_PW") or ""
    return ["-upw", pw] if pw else []


def kind_of(p: Path) -> str:
    return KINDS.get(p.suffix.lower(), "")


# ── store ───────────────────────────────────────────────────────────────────────────────────────

KEEP_DOCS = 400             # books remembered; one with a bookmark, highlight or note in it is never dropped for this
KEEP_RECENT = 50            # and however many of those there are, the last 50 others keep their place too
NOTES: list[str] = []       # what the person must be told once this answer is out (see _tell)


class StoreError(Exception):
    """reader.json could not be read, or not be saved. str(e) is the sentence to show."""


@contextlib.contextmanager
def _locked():
    """One helper at a time: a page turn, "mark as finished" and a pref can run at the same moment, and each of
    them reads, changes and writes the whole file. A kill waits until the file is written."""
    fh = None
    try:
        STORE.parent.mkdir(parents=True, exist_ok=True)
        fh = open(STORE.with_name(".reader.lock"), "a", encoding="utf-8")
        fcntl.flock(fh, fcntl.LOCK_EX)
    except OSError:
        pass                                 # a read-only home: a look still works, and a save says why it failed
    old = signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGTERM, signal.SIGINT, signal.SIGHUP})
    try:
        yield
    finally:
        if fh is not None:
            fh.close()                       # lets go of the lock
        signal.pthread_sigmask(signal.SIG_SETMASK, old)


def _good_store(raw) -> bool:
    return isinstance(raw, dict) and isinstance(raw.get("docs", {}), dict)


def _read_store() -> dict:
    """The store, with the lock held. A damaged file is NEVER taken for an empty one (audit A11): nyxus_safe keeps it
    as reader.json.corrupt-<date> and puts the last good copy back. One that can not be read at all stays as it is."""
    raw, note = nyxus_safe.read_json(STORE, validate=_good_store)
    if note:
        if raw is None and os.path.lexists(STORE):
            raise StoreError(note)
        NOTES.append(note)
    raw = raw or {}
    raw.setdefault("docs", {})
    for k, kind in (("folders", list), ("prefs", dict)):
        if not isinstance(raw.get(k), kind):
            if raw.get(k) is not None:
                NOTES.append(nyxus_safe.keep_copy(STORE))        # the next save drops what is no list of folders, no settings
            raw[k] = kind()
    if not all(isinstance(st, dict) for st in raw["docs"].values()):
        NOTES.append(nyxus_safe.keep_copy(STORE))
        raw["docs"] = {k: st for k, st in raw["docs"].items() if isinstance(st, dict)}
    return raw


def _load() -> dict:
    """The store, to look at."""
    with _locked():
        return _read_store()


@contextlib.contextmanager
def _store():
    """The store, to change: `with _store() as raw: raw["docs"][k] = ...`. Written when the block ends without an
    error; StoreError when it can not be read (nothing is written then) or not be saved."""
    with _locked():
        raw = _read_store()
        yield raw
        _prune(raw["docs"])
        raw["version"] = 2
        err = nyxus_safe.write_json(STORE, raw, indent=0)     # temp file, fsync, rename; the previous one stays as .bak
        if err:
            raise StoreError("Your place and notes in Reader were not saved: %s." % err)


def _annotated(st) -> bool:
    """Is there anything in this book that the reader put there: a bookmark, a highlight, a note?"""
    return isinstance(st, dict) and any(st.get(k) for k in ("marks", "highlights", "notes", "note"))


def _recent(st) -> float:
    """When the book was last read, or put on the shelf."""
    when = [0.0]
    for k in ("seen", "added"):
        try:
            when.append(float((st or {}).get(k) or 0))
        except (AttributeError, TypeError, ValueError):
            pass
    return max(when)


def _prune(docs: dict) -> None:
    """Forget the oldest books beyond KEEP_DOCS, but only ones without a bookmark, highlight or note."""
    if len(docs) <= KEEP_DOCS:
        return
    bare = sorted((k for k, st in docs.items() if not _annotated(st)), key=lambda k: _recent(docs[k]), reverse=True)
    for k in bare[max(KEEP_DOCS - (len(docs) - len(bare)), KEEP_RECENT):]:
        del docs[k]


def _tell(text: str) -> None:
    """Show it as a notification: the window saves in the background and does not read the answer. The same
    sentence at most every ten minutes (a page turn saves every second)."""
    last = CACHE / "told.json"
    try:
        old = json.loads(last.read_text(encoding="utf-8"))
        if old["text"] == text and 0 <= time.time() - old["at"] < 600:
            return
    except (OSError, ValueError, KeyError, TypeError):
        pass
    try:
        last.parent.mkdir(parents=True, exist_ok=True)
        last.write_text(json.dumps({"text": text, "at": time.time()}), encoding="utf-8")
    except OSError:
        pass                                 # then it is shown again next time
    try:
        subprocess.Popen(["notify-send", "-a", "Reader", "-u", "critical", "Reader", text], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        pass                                 # no notify-send here; the answer on stdout says it too


def _key(p: Path) -> str:
    try:
        return f"{p.resolve()}::{p.stat().st_size}"
    except OSError:
        return str(p)


def _state_for(raw: dict, p: Path) -> tuple[str, dict]:
    """The saved state of a file. A file that changed size keeps its state (same path)."""
    docs = raw["docs"]
    k = _key(p)
    if k in docs and isinstance(docs[k], dict):
        return k, docs[k]
    rp = str(p.resolve())
    for k2, st in list(docs.items()):
        if k2.split("::")[0] == rp and isinstance(st, dict):
            docs.pop(k2)
            docs[k] = st
            return k, st
    return k, {}


def _doc_dir(p: Path) -> Path:
    st = p.stat()
    h = hashlib.sha1(f"{p.resolve()}::{st.st_mtime_ns}::{st.st_size}".encode()).hexdigest()[:16]
    d = CACHE / h
    d.mkdir(parents=True, exist_ok=True)
    return d


# ── PDF ─────────────────────────────────────────────────────────────────────────────────────────

def _pdf_info(p: Path) -> dict:
    rc, o, err = _run(["pdfinfo"] + _pw() + ["-f", "1", "-l", "999999", str(p)])
    if rc != 0:
        low = (err or "").lower()
        return {"ok": False, "error": _plain(err), "password": "password" in low or "encrypted" in low}
    pages, title, author = 0, "", ""
    sizes: dict[int, list[float]] = {}
    meta = []
    for line in o.splitlines():
        m = re.match(r"Page\s+(\d+)\s+size:\s+([\d.]+) x ([\d.]+)", line)
        if m:
            sizes[int(m.group(1))] = [float(m.group(2)), float(m.group(3))]
            continue
        if ":" not in line:
            continue
        k, v = line.split(":", 1)
        k, v = k.strip(), v.strip()
        if k == "Pages":
            try:
                pages = int(v)
            except ValueError:
                pass
        elif k == "Title":
            title = v
        elif k == "Author":
            author = v
        label = {"Title": "Title", "Author": "Author", "Subject": "Subject", "Keywords": "Keywords",
                 "Creator": "Made with", "Producer": "Produced by", "CreationDate": "Created",
                 "ModDate": "Modified", "Page size": "Page size", "PDF version": "PDF version",
                 "Tagged": "Tagged for accessibility", "Encrypted": "Protected"}.get(k)
        if label and v and v != "(unspecified)":
            meta.append({"k": label, "v": v})
    first = sizes.get(1) or [612.0, 792.0]
    sz = [sizes.get(i) or first for i in range(1, pages + 1)]
    uniform = all(s == first for s in sz)
    return {"ok": True, "pages": pages, "title": title, "author": author, "meta": meta,
            "width": first[0], "height": first[1], "sizes": [] if uniform else sz}


def _pdf_outline(p: Path) -> list:
    rc, o, _e = _run(["pdftohtml"] + _pw() + ["-f", "1", "-l", "1", "-i", "-q", "-stdout", "-xml", str(p)], timeout=30)
    items = []
    if rc == 0:
        depth = 0
        for tok in re.finditer(r"<outline>|</outline>|<item page=\"(\d+)\"[^>]*>(.*?)</item>", o, re.S):
            if tok.group(0) == "<outline>":
                depth += 1
            elif tok.group(0) == "</outline>":
                depth -= 1
            elif tok.group(1):
                items.append({"depth": max(depth - 1, 0),
                              "title": htmlmod.unescape(re.sub(r"<[^>]+>", "", tok.group(2))).strip(),
                              "page": int(tok.group(1))})
    return items


def _tone(png: str, tone: str, rot: int = 0) -> None:
    """Page tone (night / sepia) and rotation. poppler's pdftocairo has no rotate option."""
    if tone not in ("night", "sepia") and not rot:
        return
    try:
        from PIL import Image, ImageOps
        im = Image.open(png).convert("RGB")
        if rot:
            im = im.rotate(-rot, expand=True)
        if tone not in ("night", "sepia"):
            im.save(png)
            return
        if tone == "night":
            # invert the light, keep the hues (a "smart invert"): pictures stay recognisable
            inv = ImageOps.invert(im)
            h, s, v = inv.convert("HSV").split()
            h = h.point(lambda x: (x + 128) % 256)
            im = Image.merge("HSV", (h, s, v)).convert("RGB")
            # lift the black a little so the page is not a hole in the window
            im = im.point(lambda x: 16 + x * 0.86)
        else:
            g = ImageOps.grayscale(im)
            im = ImageOps.colorize(g, black=(58, 42, 28), white=(244, 232, 208), mid=(180, 150, 112))
        im.save(png)
    except Exception:  # noqa: BLE001
        pass


def _render_dir(p: Path, dpi: int, rot: int, tone: str) -> Path:
    d = _doc_dir(p) / f"r{dpi}-{rot}-{tone}"
    d.mkdir(parents=True, exist_ok=True)
    return d


def _render_pages(p: Path, pages: list[int], dpi: int, rot: int, tone: str) -> tuple[list[int], str]:
    d = _render_dir(p, dpi, rot, tone)
    want = sorted({n for n in pages if n >= 1 and not (d / f"p{n}.png").is_file()})
    err = ""
    # contiguous runs: one poppler call per run
    runs: list[list[int]] = []
    for n in want:
        if runs and n == runs[-1][-1] + 1:
            runs[-1].append(n)
        else:
            runs.append([n])
    for run in runs:
        a, b = run[0], run[-1]
        prefix = str(d / f"tmp{a}")
        cmd = ["pdftocairo", "-png"] + _pw() + ["-r", str(dpi), "-f", str(a), "-l", str(b), str(p), prefix]
        rc, _o, e = _run(cmd, timeout=90)
        if rc != 0:
            err = e
        for f in d.glob(f"tmp{a}-*.png"):
            m = re.search(r"-(\d+)\.png$", f.name)
            if not m:
                continue
            n = int(m.group(1))
            _tone(str(f), tone, rot)
            os.replace(f, d / f"p{n}.png")
    done = [n for n in pages if (d / f"p{n}.png").is_file()]
    return done, err


def cmd_render(path: str, page: str, dpi: str, rot: str, tone: str = "none") -> None:
    p = Path(path).expanduser()
    try:
        n = max(1, int(page))
        r = max(36, min(int(dpi), 600))
        rotation = int(rot) if int(rot) in (0, 90, 180, 270) else 0
    except ValueError:
        return out({"ok": False, "error": "This page could not be shown."})
    if not p.is_file():
        return out({"ok": False, "error": "That file is not there any more."})
    done, err = _render_pages(p, [n], r, rotation, tone)
    if n not in done:
        return out({"ok": False, "error": _plain(err, "show")})
    out({"ok": True, "png": str(_render_dir(p, r, rotation, tone) / f"p{n}.png"), "page": n})


def cmd_renderset(path: str, dpi: str, rot: str, tone: str, pages: str) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        return out({"ok": False, "error": "That file is not there any more.", "pages": []})
    try:
        r = max(36, min(int(dpi), 600))
        rotation = int(rot) if int(rot) in (0, 90, 180, 270) else 0
        want = [int(x) for x in pages.split(",") if x.strip()][:24]
    except ValueError:
        return out({"ok": False, "pages": []})
    done, err = _render_pages(p, want, r, rotation, tone)
    out({"ok": bool(done) or not want, "pages": done, "dir": str(_render_dir(p, r, rotation, tone)),
         "dpi": r, "rot": rotation, "tone": tone, "error": _plain(err, "show") if err and not done else ""})


def cmd_thumbs(path: str, a: str, b: str, w: str) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        return out({"ok": False, "pages": []})
    try:
        first, last, width = max(1, int(a)), max(1, int(b)), max(48, min(int(w), 480))
    except ValueError:
        return out({"ok": False, "pages": []})
    d = _doc_dir(p) / f"t{width}"
    d.mkdir(parents=True, exist_ok=True)
    missing = [n for n in range(first, last + 1) if not (d / f"p{n}.png").is_file()]
    if missing:
        a2, b2 = missing[0], missing[-1]
        prefix = str(d / f"tmp{a2}")
        _run(["pdftocairo", "-png"] + _pw() + ["-scale-to-x", str(width), "-scale-to-y", "-1",
              "-f", str(a2), "-l", str(b2), str(p), prefix], timeout=90)
        for f in d.glob(f"tmp{a2}-*.png"):
            m = re.search(r"-(\d+)\.png$", f.name)
            if m:
                os.replace(f, d / f"p{int(m.group(1))}.png")
    done = [n for n in range(first, last + 1) if (d / f"p{n}.png").is_file()]
    out({"ok": True, "pages": done, "dir": str(d)})


def _words_dir(p: Path) -> Path:
    """Every page's word boxes, extracted once per document version (pdftotext -bbox-layout)."""
    d = _doc_dir(p) / "words"
    if (d / "done").is_file():
        return d
    d.mkdir(parents=True, exist_ok=True)
    rc, o, _e = _run(["pdftotext", "-q"] + _pw() + ["-bbox-layout", str(p), "-"], timeout=180)
    if rc == 0:
        for pm in re.finditer(r'<page width="([\d.]+)" height="([\d.]+)">(.*?)</page>', o, re.S):
            pw, ph = float(pm.group(1)) or 1, float(pm.group(2)) or 1
            words = []
            line_id = 0
            for lm in re.finditer(r"<line[^>]*>(.*?)</line>", pm.group(3), re.S):
                line_id += 1
                for wm in re.finditer(r'<word xMin="([\d.]+)" yMin="([\d.]+)" xMax="([\d.]+)" yMax="([\d.]+)">(.*?)</word>',
                                      lm.group(1), re.S):
                    x0, y0, x1, y1 = (float(wm.group(i)) for i in range(1, 5))
                    words.append([round(x0 / pw, 5), round(y0 / ph, 5), round((x1 - x0) / pw, 5),
                                  round((y1 - y0) / ph, 5), htmlmod.unescape(wm.group(5)), line_id])
            n = len(list(d.glob("p*.json"))) + 1
            (d / f"p{n}.json").write_text(json.dumps(words, ensure_ascii=False))
        (d / "done").write_text("1")
    return d


def cmd_words(path: str, page: str) -> None:
    p = Path(path).expanduser()
    try:
        n = int(page)
    except ValueError:
        return out({"ok": False, "words": []})
    if not p.is_file():
        return out({"ok": False, "words": []})
    f = _words_dir(p) / f"p{n}.json"
    try:
        words = json.loads(f.read_text())
    except (OSError, ValueError):
        words = []
    out({"ok": True, "page": n, "words": words})


def _norm(s: str) -> str:
    return re.sub(r"\s+", " ", s.replace("\u00a0", " ").replace("\u2029", " ")).strip()


def _pdf_find(p: Path, q: str, case: bool) -> list:
    d = _words_dir(p)
    hits = []
    needle = _norm(q) if case else _norm(q).lower()
    pages = sorted((int(f.stem[1:]) for f in d.glob("p*.json")))
    for n in pages:
        try:
            words = json.loads((d / f"p{n}.json").read_text())
        except (OSError, ValueError):
            continue
        # one string for the page, with each character's word index
        buf, owner = [], []
        for i, w in enumerate(words):
            t = w[4]
            if buf:
                buf.append(" ")
                owner.append(i)
            for ch in t:
                buf.append(ch)
                owner.append(i)
        text = "".join(buf)
        hay = text if case else text.lower()
        at = hay.find(needle)
        while at >= 0 and len(hits) < 2000:
            a, b = owner[at], owner[min(at + len(needle) - 1, len(owner) - 1)]
            rects = _merge_rects(words, a, b)
            snip = _norm(text[max(0, at - 48):at + len(needle) + 48])
            hits.append({"page": n, "rects": rects, "snip": snip, "w0": a, "w1": b})
            at = hay.find(needle, at + max(1, len(needle)))
    return hits


def _merge_rects(words: list, a: int, b: int) -> list:
    """Boxes of words a..b, one box per line."""
    rects: list[list[float]] = []
    cur_line = None
    for w in words[a:b + 1]:
        x, y, ww, hh, _t, line = w
        if rects and line == cur_line:
            r = rects[-1]
            x1 = max(r[0] + r[2], x + ww)
            y1 = max(r[1] + r[3], y + hh)
            r[0], r[1] = min(r[0], x), min(r[1], y)
            r[2], r[3] = x1 - r[0], y1 - r[1]
        else:
            rects.append([x, y, ww, hh])
            cur_line = line
    return [[round(v, 5) for v in r] for r in rects]


# ── books: EPUB / TXT / MD → chapters of Qt rich text ───────────────────────────────────────────

BLOCK = {"p", "div", "section", "article", "aside", "header", "footer", "figure", "figcaption",
         "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre", "ul", "ol", "li", "table", "tr",
         "dl", "dt", "dd", "hr", "br", "body", "nav", "center", "address", "caption"}
KEEP = {"p", "h1", "h2", "h3", "h4", "h5", "h6", "em", "i", "strong", "b", "u", "s", "sup", "sub",
        "br", "hr", "blockquote", "ul", "ol", "li", "pre", "code", "a", "img", "table", "tr", "td",
        "th", "small", "big", "dl", "dt", "dd", "tt", "cite", "del", "ins", "q", "abbr", "var",
        "kbd", "samp", "caption"}
MAP = {"div": "div", "section": "div", "article": "div", "aside": "blockquote", "header": "div",
       "footer": "div", "figure": "div", "figcaption": "div", "center": "center", "address": "p",
       "span": None, "body": None, "html": None, "nav": None, "tbody": None, "thead": None,
       "tfoot": None, "font": None, "main": None, "hgroup": None, "label": None}
SKIP = {"script", "style", "head", "title", "noscript", "iframe", "object", "audio", "video",
        "math", "button", "form", "input", "select", "textarea", "template"}


class _Clean(HTMLParser):
    """XHTML of a book chapter → the subset Qt rich text draws well. Collects plain text too."""

    def __init__(self, resolve_img, resolve_href):
        super().__init__(convert_charrefs=True)
        self.o: list[str] = []
        self.plain: list[str] = []
        self.skip = 0
        self.stack: list[str | None] = []
        self.resolve_img = resolve_img
        self.resolve_href = resolve_href
        self.anchors: dict[str, int] = {}    # id -> plain-text offset (approximate)
        self.svg = 0
        self.in_p = 0
        self.pre = 0

    def _plain_len(self) -> int:
        return sum(len(s) for s in self.plain)

    def _block_break(self):
        if self.plain and not self.plain[-1].endswith("\n"):
            self.plain.append("\n")

    def handle_starttag(self, tag, attrs):
        tag = tag.lower().split(":")[-1]
        a = dict(attrs)
        if tag in SKIP:
            self.skip += 1
            return
        if self.skip:
            return
        ident = a.get("id") or (a.get("name") if tag == "a" else None)
        if ident:
            self.anchors.setdefault(ident, self._plain_len())
            self.o.append('<a name="%s"></a>' % htmlmod.escape(ident, quote=True))
        if tag == "svg":
            self.svg += 1
            return
        if tag == "image" and self.svg:
            src = a.get("xlink:href") or a.get("href") or ""
            self._img(src, "")
            return
        if self.svg:
            return
        if tag == "img":
            self._img(a.get("src") or "", a.get("alt") or "")
            return
        if tag in BLOCK:
            self._block_break()
        out_tag = MAP.get(tag, tag) if tag in MAP else (tag if tag in KEEP else None)
        if out_tag == "p" and self.in_p:
            out_tag = None              # Qt does not nest paragraphs
        if tag in ("h1", "h2", "h3", "h4", "h5", "h6", "p", "li", "td", "th", "dd", "dt"):
            pass
        self.stack.append(out_tag)
        if out_tag is None:
            return
        if out_tag == "p":
            self.in_p += 1
        if out_tag == "pre":
            self.pre += 1
        if out_tag == "a":
            href = a.get("href") or ""
            self.o.append('<a href="%s">' % htmlmod.escape(self.resolve_href(href), quote=True))
        elif out_tag in ("td", "th") and (a.get("colspan") or a.get("rowspan")):
            extra = "".join(' %s="%s"' % (k, htmlmod.escape(a[k])) for k in ("colspan", "rowspan") if a.get(k))
            self.o.append("<%s%s>" % (out_tag, extra))
        elif out_tag == "table":
            self.o.append('<table cellspacing="0" cellpadding="4">')
        elif out_tag == "br":
            self.o.append("<br/>")
            self.plain.append("\n")
            self.stack.pop()
        elif out_tag == "hr":
            self.o.append("<hr/>")
            self.stack.pop()
        else:
            self.o.append("<%s>" % out_tag)

    def handle_startendtag(self, tag, attrs):
        t = tag.lower().split(":")[-1]
        self.handle_starttag(tag, attrs)
        if t not in ("br", "hr", "img", "image") and t not in SKIP and not self.skip and not self.svg:
            self.handle_endtag(tag)
        elif t in SKIP:
            self.skip = max(0, self.skip - 1)

    def handle_endtag(self, tag):
        tag = tag.lower().split(":")[-1]
        if tag in SKIP:
            self.skip = max(0, self.skip - 1)
            return
        if self.skip:
            return
        if tag == "svg":
            self.svg = max(0, self.svg - 1)
            return
        if self.svg or tag in ("img", "image", "br", "hr"):
            return
        if not self.stack:
            return
        out_tag = self.stack.pop()
        if tag in BLOCK:
            self._block_break()
        if out_tag is None:
            return
        if out_tag == "p":
            self.in_p = max(0, self.in_p - 1)
        if out_tag == "pre":
            self.pre = max(0, self.pre - 1)
        self.o.append("</%s>" % out_tag)

    def handle_data(self, data):
        if self.skip or self.svg:
            return
        if not self.pre:
            data = re.sub(r"[ \t\r\n\f]+", " ", data)
            if not data.strip() and (not self.o or self.o[-1].endswith(">")):
                if not self.o or re.search(r"</?(p|h\d|li|blockquote|ul|ol|table|tr|td|th|pre|dl|dt|dd)[^>]*>$", self.o[-1]):
                    return
        self.o.append(htmlmod.escape(data, quote=False))
        self.plain.append(data)

    def _img(self, src, alt):
        info = self.resolve_img(src)
        if not info:
            if alt:
                self.o.append("<i>[%s]</i>" % htmlmod.escape(alt))
            return
        path, w, h = info
        self.o.append('<img src="%s" width="%d" height="%d"/>' % (
            htmlmod.escape(Path(path).as_uri(), quote=True), w, h))
        self.plain.append("\ufffc")


def _img_size(path: Path) -> tuple[int, int]:
    try:
        from PIL import Image
        with Image.open(path) as im:
            return im.size
    except Exception:  # noqa: BLE001
        return (400, 300)


def _epub_open(p: Path):
    z = zipfile.ZipFile(p)
    container = ET.fromstring(z.read("META-INF/container.xml"))
    ns = {"c": "urn:oasis:names:tc:opendocument:xmlns:container"}
    rf = container.find(".//c:rootfile", ns)
    opf_path = rf.get("full-path") if rf is not None else None
    if not opf_path:
        raise ValueError("no package file")
    opf = ET.fromstring(z.read(opf_path))
    base = posixpath.dirname(opf_path)
    return z, opf, base


def _strip_ns(tag: str) -> str:
    return tag.split("}")[-1]


def _epub_meta(opf) -> dict:
    meta = {}
    for el in opf.iter():
        t = _strip_ns(el.tag)
        if t in ("title", "creator", "language", "publisher", "date", "description", "subject", "rights") \
                and el.text and el.text.strip():
            v = el.text.strip()
            if t == "subject":
                meta.setdefault("subjects", []).append(v)
            elif t not in meta:
                meta[t] = re.sub(r"<[^>]+>", "", v)
    return meta


def _epub_manifest(opf, base):
    items, cover_id = {}, None
    for el in opf.iter():
        t = _strip_ns(el.tag)
        if t == "item":
            href = posixpath.normpath(posixpath.join(base, urllib.parse.unquote(el.get("href") or "")))
            items[el.get("id")] = {"href": href, "type": el.get("media-type") or "",
                                   "props": el.get("properties") or ""}
        elif t == "meta" and el.get("name") == "cover":
            cover_id = el.get("content")
    spine, toc_id = [], None
    for el in opf.iter():
        t = _strip_ns(el.tag)
        if t == "spine":
            toc_id = el.get("toc")
        elif t == "itemref":
            if (el.get("linear") or "yes") == "no":
                continue
            it = items.get(el.get("idref"))
            if it and ("html" in it["type"] or it["href"].endswith((".xhtml", ".html", ".htm"))):
                spine.append(it["href"])
    cover = None
    for it in items.values():
        if "cover-image" in it["props"]:
            cover = it["href"]
    if not cover and cover_id and cover_id in items:
        cover = items[cover_id]["href"]
    if not cover:
        for it in items.values():
            if it["type"].startswith("image/") and "cover" in it["href"].lower():
                cover = it["href"]
                break
    nav = next((it["href"] for it in items.values() if "nav" in it["props"].split()), None)
    ncx = items.get(toc_id, {}).get("href") if toc_id else None
    if not ncx:
        ncx = next((it["href"] for it in items.values() if it["type"] == "application/x-dtbncx+xml"), None)
    return items, spine, cover, nav, ncx


def _epub_toc(z, nav, ncx) -> list:
    """[(depth, title, 'file#frag')]"""
    toc = []
    if nav:
        try:
            raw = z.read(nav).decode("utf-8", "replace")
            m = re.search(r'<nav[^>]*epub:type="toc"[^>]*>(.*?)</nav>', raw, re.S) or \
                re.search(r"<nav[^>]*>(.*?)</nav>", raw, re.S)
            if m:
                depth = -1
                for tok in re.finditer(r"<ol[^>]*>|</ol>|<a[^>]*href=\"([^\"]*)\"[^>]*>(.*?)</a>", m.group(1), re.S):
                    s = tok.group(0)
                    if s.startswith("<ol"):
                        depth += 1
                    elif s == "</ol>":
                        depth -= 1
                    else:
                        title = _norm(htmlmod.unescape(re.sub(r"<[^>]+>", "", tok.group(2))))
                        href = posixpath.normpath(posixpath.join(posixpath.dirname(nav),
                                                                 urllib.parse.unquote(tok.group(1))))
                        if title:
                            toc.append((max(depth, 0), title, href))
        except Exception:  # noqa: BLE001
            toc = []
    if not toc and ncx:
        try:
            root = ET.fromstring(z.read(ncx))

            def walk(el, depth):
                for np in el:
                    if _strip_ns(np.tag) != "navPoint":
                        continue
                    label, src = "", ""
                    for ch in np:
                        t = _strip_ns(ch.tag)
                        if t == "navLabel":
                            label = _norm("".join(ch.itertext()))
                        elif t == "content":
                            src = ch.get("src") or ""
                    if label:
                        toc.append((depth, label, posixpath.normpath(posixpath.join(
                            posixpath.dirname(ncx), urllib.parse.unquote(src)))))
                    walk(np, depth + 1)
            for el in root.iter():
                if _strip_ns(el.tag) == "navMap":
                    walk(el, 0)
                    break
        except Exception:  # noqa: BLE001
            pass
    return toc


def _write_book(d: Path, chapters: list[dict], toc: list[dict], meta: dict) -> dict:
    for i, ch in enumerate(chapters):
        (d / f"ch{i:04d}.html").write_text(ch["html"])
        (d / f"ch{i:04d}.txt").write_text(ch["plain"])
    man = {"v": CONV_VERSION, "title": meta.get("title", ""), "author": meta.get("author", ""),
           "meta": meta.get("list", []), "cover": meta.get("cover", ""),
           "chapters": [{"title": c["title"], "chars": len(c["plain"]),
                         "words": len(c["plain"].split())} for c in chapters],
           "toc": toc}
    (d / "book.json").write_text(json.dumps(man, ensure_ascii=False))
    return man


def _anchor_text(plain: str, off: int) -> str:
    return _norm(plain[off:off + 160])[:60]


def _convert_epub(p: Path, d: Path) -> dict:
    z, opf, base = _epub_open(p)
    md = _epub_meta(opf)
    items, spine, cover, nav, ncx = _epub_manifest(opf, base)
    names = set(z.namelist())
    imgdir = d / "img"
    spine_index = {h: i for i, h in enumerate(spine)}

    def make_resolvers(cur):
        def resolve_img(src):
            if not src or src.startswith(("http:", "https:", "data:")):
                return None
            target = posixpath.normpath(posixpath.join(posixpath.dirname(cur), urllib.parse.unquote(src)))
            if target not in names:
                return None
            imgdir.mkdir(exist_ok=True)
            fn = imgdir / re.sub(r"[^A-Za-z0-9._-]", "_", target)
            if not fn.is_file():
                fn.write_bytes(z.read(target))
            w, h = _img_size(fn)
            return (str(fn), w, h)

        def resolve_href(href):
            if re.match(r"^[a-z]+:", href):
                return href
            path_part, _, frag = href.partition("#")
            target = posixpath.normpath(posixpath.join(posixpath.dirname(cur), urllib.parse.unquote(path_part))) \
                if path_part else cur
            if target in spine_index:
                return "nyx:%d#%s" % (spine_index[target], frag)
            return "nyx:-1#"
        return resolve_img, resolve_href

    chapters, anchors = [], []
    for href in spine:
        try:
            raw = z.read(href).decode("utf-8", "replace")
        except KeyError:
            raw = ""
        ri, rh = make_resolvers(href)
        c = _Clean(ri, rh)
        try:
            c.feed(raw)
            c.close()
        except Exception:  # noqa: BLE001
            pass
        body = "".join(c.o)
        plain = re.sub(r"\n+", "\n", "".join(c.plain)).strip("\n")
        tm = re.search(r"<title>(.*?)</title>", raw, re.S)
        title = _norm(htmlmod.unescape(re.sub(r"<[^>]+>", "", tm.group(1)))).strip("\"'“”") if tm else ""
        chapters.append({"html": body, "plain": plain, "title": title})
        anchors.append((c.anchors, "".join(c.plain)))
    toc = []
    for depth, title, target in _epub_toc(z, nav, ncx):
        f, _, frag = target.partition("#")
        if f not in spine_index:
            continue
        ch = spine_index[f]
        at = ""
        if frag:
            amap, plain = anchors[ch]
            if frag in amap and amap[frag] > 0:
                at = _anchor_text(plain, amap[frag])
        toc.append({"depth": depth, "title": title, "ch": ch, "anchorText": at})
    # chapter titles from the toc where the file itself has none useful
    for t in toc:
        c = chapters[t["ch"]]
        if not c.get("_named"):
            c["title"] = t["title"]
            c["_named"] = True
    for i, c in enumerate(chapters):
        if not c["title"]:
            first = c["plain"].strip().split("\n", 1)[0][:60]
            c["title"] = first or "Section %d" % (i + 1)
    cover_png = ""
    if cover and cover in names:
        try:
            from PIL import Image
            import io
            im = Image.open(io.BytesIO(z.read(cover))).convert("RGB")
            im.thumbnail((360, 540))
            cover_png = str(d / "cover.png")
            im.save(cover_png)
        except Exception:  # noqa: BLE001
            cover_png = ""
    mlist = []
    for k, label in (("title", "Title"), ("creator", "Author"), ("publisher", "Publisher"),
                     ("date", "Published"), ("language", "Language"), ("rights", "Rights")):
        if md.get(k):
            mlist.append({"k": label, "v": md[k]})
    if md.get("subjects"):
        mlist.append({"k": "Subjects", "v": ", ".join(md["subjects"][:6])})
    if md.get("description"):
        mlist.append({"k": "Description", "v": _norm(htmlmod.unescape(md["description"]))[:600]})
    return _write_book(d, chapters, toc, {"title": md.get("title", ""), "author": md.get("creator", ""),
                                          "list": mlist, "cover": cover_png})


HEAD_RE = re.compile(r"^(?:(?:CHAPTER|Chapter|BOOK|Book|PART|Part|VOLUME|Volume|STAVE|Stave|LETTER|Letter)"
                     r"\s+(?:[IVXLCDM]+|\d+|[A-Z][a-z]+(?:-[a-z]+)?)\b[.:]?.{0,80}|PROLOGUE|EPILOGUE|"
                     r"Prologue|Epilogue|PREFACE|Preface|INTRODUCTION|Introduction)\s*$")


def _txt_paras(block: str) -> str:
    out_l = []
    for para in re.split(r"\n\s*\n", block):
        lines = [ln.rstrip() for ln in para.split("\n") if ln.strip()]
        if not lines:
            continue
        short = len(lines) > 1 and all(len(ln) < 52 for ln in lines)
        indented = all(ln.startswith(("  ", "\t")) for ln in lines) and len(lines) > 1
        if short or indented:
            body = "<br/>".join(htmlmod.escape(ln.strip()) for ln in lines)
        else:
            body = htmlmod.escape(" ".join(ln.strip() for ln in lines))
        out_l.append("<p>%s</p>" % body)
    return "".join(out_l)


def _plain_of(html_s: str) -> str:
    t = re.sub(r"<br/?>", "\n", html_s)
    t = re.sub(r"</(p|h\d|li|blockquote|pre|tr)>", "\n", t)
    t = re.sub(r"<img[^>]*>", "\ufffc", t)
    t = re.sub(r"<[^>]+>", "", t)
    return re.sub(r"\n+", "\n", htmlmod.unescape(t)).strip("\n")


def _chunk(html_parts: list[str], title: str, limit: int = 60000) -> list[dict]:
    """A very long section is cut at paragraph edges so one chapter never gets heavy."""
    chs, cur, n = [], [], 0
    for part in html_parts:
        cur.append(part)
        n += len(part)
        if n >= limit:
            chs.append(cur)
            cur, n = [], 0
    if cur or not chs:
        chs.append(cur)
    res = []
    for i, c in enumerate(chs):
        h = "".join(c)
        res.append({"html": h, "plain": _plain_of(h),
                    "title": title if len(chs) == 1 else "%s (%d/%d)" % (title, i + 1, len(chs))})
    return res


def _convert_txt(p: Path, d: Path) -> dict:
    raw = p.read_bytes().decode("utf-8", "replace").replace("\r\n", "\n").replace("\r", "\n").lstrip("﻿")
    # Project Gutenberg wraps the book in a header and a licence: keep both, as their own sections
    pre_txt, post_txt = "", ""
    ms = re.search(r"^\*\*\* ?START OF (THE|THIS) PROJECT GUTENBERG.*$", raw, re.M)
    me = re.search(r"^\*\*\* ?END OF (THE|THIS) PROJECT GUTENBERG.*$", raw, re.M)
    meta_src = raw[:6000]
    if me and (not ms or me.start() > ms.end()):
        post_txt, raw = raw[me.start():], raw[:me.start()]
    if ms:
        pre_txt, meta_src, raw = raw[:ms.end()], raw[:ms.end()], raw[ms.end():]
    lines = raw.split("\n")
    title, author = "", ""
    for ln in meta_src.split("\n")[:80]:
        m = re.match(r"^\s*Title:\s*(.+)$", ln)
        if m and not title:
            title = m.group(1).strip()
        m = re.match(r"^\s*Author:\s*(.+)$", ln)
        if m and not author:
            author = m.group(1).strip()
    # A heading stands flush left after a blank line. (A table of contents is usually indented
    # and has no blank lines between entries, so it is not mistaken for the chapters.)
    heads = [i for i, ln in enumerate(lines)
             if ln.strip() and ln == ln.lstrip() and HEAD_RE.match(ln.strip())
             and (i == 0 or not lines[i - 1].strip())]
    if heads:
        # the same heading twice (contents page + the chapter): keep the last one
        seen: dict[str, int] = {}
        for i in heads:
            key = " ".join(re.sub(r"[^\w\s]", "", lines[i].lower()).split()[:2])
            seen[key] = i
        heads = sorted(set(seen.values()))
    sections = []
    if len(heads) >= 2:
        if heads[0] > 0:
            sections.append(("Opening", "\n".join(lines[:heads[0]])))
        for j, s in enumerate(heads):
            e = heads[j + 1] if j + 1 < len(heads) else len(lines)
            head = lines[s].strip().strip("[]")
            name = ""
            body_start = s + 1
            # "CHAPTER I." with its name on the very next line: "CHAPTER I. Down the Rabbit-Hole"
            if body_start < e:
                nxt = lines[body_start].strip()
                after_blank = body_start + 1 >= e or not lines[body_start + 1].strip()
                if nxt and len(nxt) < 70 and after_blank:
                    name = nxt
                    body_start += 1
            stitle = ("%s %s" % (head.rstrip(".:"), name)) if name else head.rstrip(".:")
            sections.append((stitle, "\n".join(lines[body_start:e]), head, name))
    else:
        sections.append((title or p.stem, raw))
    if pre_txt.strip():
        sections.insert(0, ("About this edition", pre_txt))
    if post_txt.strip():
        sections.append(("Licence", post_txt))
    chapters, toc = [], []
    for sec in sections:
        head, body = sec[0], sec[1]
        htm = []
        if len(sec) > 2:
            htm.append("<h2>%s</h2>" % htmlmod.escape(sec[2]))
            if sec[3]:
                htm.append("<h3>%s</h3>" % htmlmod.escape(sec[3]))
        paras = _txt_paras(body)
        parts = re.findall(r"<p>.*?</p>", paras, re.S) or [paras]
        if htm:
            parts = ["".join(htm)] + parts
        for c in _chunk(parts, head):
            toc.append({"depth": 0, "title": c["title"], "ch": len(chapters), "anchorText": ""})
            chapters.append(c)
    mlist = [{"k": "Title", "v": title or p.stem}]
    if author:
        mlist.append({"k": "Author", "v": author})
    mlist.append({"k": "Format", "v": "Plain text"})
    return _write_book(d, chapters, toc, {"title": title or p.stem.replace("_", " "), "author": author,
                                          "list": mlist})


def _convert_md(p: Path, d: Path) -> dict:
    raw = p.read_bytes().decode("utf-8", "replace").lstrip("﻿")
    fm = {}
    m = re.match(r"^---\n(.*?)\n---\n", raw, re.S)
    if m:
        for ln in m.group(1).split("\n"):
            if ":" in ln:
                k, v = ln.split(":", 1)
                fm[k.strip().lower()] = v.strip().strip("'\"")
        raw = raw[m.end():]
    try:
        import markdown
        html_s = markdown.markdown(raw, extensions=["extra", "sane_lists", "toc"])
    except Exception:  # noqa: BLE001
        html_s = "".join("<p>%s</p>" % htmlmod.escape(x) for x in re.split(r"\n\s*\n", raw) if x.strip())
    # resolve relative images next to the file
    base = p.parent

    def ri(src):
        if not src or re.match(r"^[a-z]+:", src):
            return None
        f = (base / urllib.parse.unquote(src)).resolve()
        if not f.is_file():
            return None
        w, h = _img_size(f)
        return (str(f), w, h)

    def rh(href):
        return href if re.match(r"^[a-z]+:", href) else ("nyx:-1#" + href.partition("#")[2])
    heads = list(re.finditer(r"<h([12])[^>]*>(.*?)</h\1>", html_s, re.S))
    pieces: list[tuple[str, str]] = []
    if len(heads) >= 2:
        if heads[0].start() > 0 and re.sub(r"<[^>]+>|\s", "", html_s[:heads[0].start()]):
            pieces.append(("Opening", html_s[:heads[0].start()]))
        for j, h in enumerate(heads):
            e = heads[j + 1].start() if j + 1 < len(heads) else len(html_s)
            pieces.append((_norm(htmlmod.unescape(re.sub(r"<[^>]+>", "", h.group(2)))), html_s[h.start():e]))
    else:
        pieces.append((fm.get("title") or p.stem, html_s))
    chapters, toc = [], []
    for title, frag in pieces:
        c = _Clean(ri, rh)
        c.feed(frag)
        c.close()
        body = "".join(c.o)
        plain = re.sub(r"\n+", "\n", "".join(c.plain)).strip("\n")
        toc.append({"depth": 0, "title": title, "ch": len(chapters), "anchorText": ""})
        # sub-headings (h3) inside the chapter
        for h3 in re.finditer(r"<h3[^>]*>(.*?)</h3>", frag, re.S):
            t = _norm(htmlmod.unescape(re.sub(r"<[^>]+>", "", h3.group(1))))
            if t:
                toc.append({"depth": 1, "title": t, "ch": len(chapters), "anchorText": t[:60]})
        chapters.append({"html": body, "plain": plain, "title": title})
    title = fm.get("title") or ""
    if not title and heads and heads[0].group(1) == "1":
        title = _norm(htmlmod.unescape(re.sub(r"<[^>]+>", "", heads[0].group(2))))
    title = title or p.stem.replace("_", " ").replace("-", " ")
    mlist = [{"k": "Title", "v": title}, {"k": "Format", "v": "Markdown"}]
    if fm.get("author"):
        mlist.append({"k": "Author", "v": fm["author"]})
    return _write_book(d, chapters, toc, {"title": title, "author": fm.get("author", ""), "list": mlist})


def _book(p: Path) -> tuple[Path, dict]:
    d = _doc_dir(p)
    try:
        man = json.loads((d / "book.json").read_text())
        if man.get("v") == CONV_VERSION:
            return d, man
    except (OSError, ValueError):
        pass
    k = kind_of(p)
    if k == "epub":
        man = _convert_epub(p, d)
    elif k == "md":
        man = _convert_md(p, d)
    else:
        man = _convert_txt(p, d)
    return d, man


def _fmt_size(n: int) -> str:
    for unit in ("bytes", "KB", "MB", "GB"):
        if n < 1024 or unit == "GB":
            return ("%d %s" % (n, unit)) if unit == "bytes" else ("%.1f %s" % (n, unit))
        n /= 1024
    return str(n)


def cmd_info(path: str) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        return out({"ok": False, "error": "That file is not there any more."})
    k = kind_of(p)
    if not k:
        return out({"ok": False, "error": "Reader opens PDF, EPUB, text and Markdown files."})
    res = {"ok": True, "kind": k, "path": str(p.resolve()), "name": p.name, "size": p.stat().st_size,
           "sizeText": _fmt_size(p.stat().st_size), "cacheDir": str(_doc_dir(p))}
    if k == "pdf":
        info = _pdf_info(p)
        if not info.get("ok"):
            return out(info)
        res.update({"title": info["title"] or p.stem, "author": info["author"], "pages": info["pages"],
                    "width": info["width"], "height": info["height"], "sizes": info["sizes"],
                    "meta": info["meta"], "toc": _pdf_outline(p)})
    else:
        try:
            d, man = _book(p)
        except Exception as e:  # noqa: BLE001
            return out({"ok": False, "error": "This book could not be opened (%s)." % type(e).__name__})
        words = sum(c["words"] for c in man["chapters"])
        res.update({"title": man["title"] or p.stem, "author": man["author"], "chapters": man["chapters"],
                    "toc": man["toc"], "meta": man["meta"], "words": words, "cover": man.get("cover", ""),
                    "totalChars": sum(c["chars"] for c in man["chapters"]), "pages": 0})
    res["meta"] = list(res.get("meta") or []) + [{"k": "File", "v": str(p.resolve())},
                                                 {"k": "File size", "v": res["sizeText"]}]
    try:
        with _store() as raw:
            key, st = _state_for(raw, p)
            res["state"] = st
            # remember what this is, for the shelf
            st.update({"title": res["title"], "author": res.get("author", ""), "kind": k,
                       "pages": res.get("pages", 0), "seen": time.time(), "path": res["path"]})
            st.setdefault("added", time.time())
            if res.get("words"):
                st["words"] = res["words"]
            raw["docs"][key] = st
    except StoreError as e:
        NOTES.append(str(e))
        if "state" not in res:               # opened without its notes, the next page turn would save it without them
            return out({"ok": False, "error": str(e)})
    out(res)


def cmd_chapter(path: str, n: str) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        return out({"ok": False, "error": "That file is not there any more."})
    try:
        d, man = _book(p)
        i = max(0, min(int(n), len(man["chapters"]) - 1))
        html_s = (d / f"ch{i:04d}.html").read_text()
    except Exception:  # noqa: BLE001
        return out({"ok": False, "error": "This part of the book could not be shown."})
    out({"ok": True, "n": i, "html": html_s, "title": man["chapters"][i]["title"]})


def cmd_toc(path: str) -> None:
    out({"ok": True, "toc": _pdf_outline(Path(path).expanduser())})


def cmd_find(path: str, query: str, case: str = "0") -> None:
    p = Path(path).expanduser()
    q = (query or "").strip()
    if not p.is_file() or not q:
        return out({"ok": False, "hits": [], "error": "Type something to look for."})
    cs = case == "1"
    if kind_of(p) == "pdf":
        if not shutil.which("pdftotext"):
            return out({"ok": False, "hits": [], "error": "Searching needs pdftotext, which is not installed."})
        hits = _pdf_find(p, q, cs)
    else:
        d, man = _book(p)
        needle = _norm(q) if cs else _norm(q).lower()
        hits = []
        for i in range(len(man["chapters"])):
            try:
                plain = _norm((d / f"ch{i:04d}.txt").read_text())
            except OSError:
                continue
            hay = plain if cs else plain.lower()
            at, nth = hay.find(needle), 0
            while at >= 0 and len(hits) < 2000:
                hits.append({"ch": i, "nth": nth, "snip": plain[max(0, at - 48):at + len(needle) + 48],
                             "frac": at / max(1, len(plain))})
                nth += 1
                at = hay.find(needle, at + max(1, len(needle)))
    out({"ok": True, "hits": hits, "query": q, "case": cs})


# ── state ───────────────────────────────────────────────────────────────────────────────────────

STATE_KEYS = {"page", "zoom", "zoomMul", "rot", "sidebar", "sidePage", "marks", "highlights", "pos",
              "progress", "layout", "finished", "status", "tone", "spreadCover", "look"}


def cmd_save(path: str, blob: str, *legacy) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        return out({"ok": False})
    if blob == "-":
        blob = sys.stdin.read()          # a long notes list does not fit in one argument (128 KB)
    try:
        data = json.loads(blob)
        if not isinstance(data, dict):
            raise ValueError
    except ValueError:
        # the old positional form: page zoom rot sidebar marks
        data = {"page": int(blob or 1)}
        if legacy:
            data["zoom"] = legacy[0]
        if len(legacy) > 1:
            data["rot"] = int(legacy[1] or 0)
        if len(legacy) > 2:
            data["sidebar"] = legacy[2] == "1"
        if len(legacy) > 3:
            data["marks"] = [{"page": int(x)} for x in legacy[3].split(",") if x.strip()]
    with _store() as raw:
        key, st = _state_for(raw, p)
        for k, v in data.items():
            if k in STATE_KEYS:
                st[k] = v
        st["seen"] = time.time()
        st.setdefault("added", time.time())
        st.setdefault("path", str(p.resolve()))
        if st.get("progress", 0) >= 0.995 and "finished" not in data and not st.get("finished"):
            st["finished"] = True
        raw["docs"][key] = st
    out({"ok": True})


def cmd_last() -> None:
    raw = _load()
    best, best_seen = None, -1.0
    for k, st in raw["docs"].items():
        if not isinstance(st, dict):
            continue
        path = st.get("path") or k.split("::")[0]
        if not Path(path).is_file():
            continue
        seen = float(st.get("seen") or 0)
        if seen >= best_seen:
            best_seen, best = seen, path
    out({"ok": True, "path": best or ""})


DEFAULT_PREFS = {"font": "serif", "size": 19, "line": 1.6, "width": 680, "margin": 1.0, "justify": True,
                 "theme": "paper", "layout": "scroll", "pdfLayout": "scroll", "pdfTone": "none",
                 "spreadCover": True, "paraSpace": True, "hyphen": False}


def cmd_prefs() -> None:
    raw = _load()
    pr = dict(DEFAULT_PREFS)
    pr.update({k: v for k, v in (raw.get("prefs") or {}).items() if k in DEFAULT_PREFS})
    out({"ok": True, "prefs": pr})


def cmd_setprefs(blob: str) -> None:
    try:
        data = json.loads(blob)
    except ValueError:
        return out({"ok": False})
    with _store() as raw:
        pr = raw.get("prefs") or {}
        for k, v in (data or {}).items():
            if k in DEFAULT_PREFS:
                pr[k] = v
        raw["prefs"] = pr
    out({"ok": True})


# ── library ─────────────────────────────────────────────────────────────────────────────────────

META_CACHE = CACHE / "meta.json"


def _quick_meta(p: Path, mc: dict) -> dict:
    """Title / author / pages of a file that has not been opened yet (cached by mtime)."""
    k = f"{p}::{p.stat().st_mtime_ns}"
    if k in mc:
        return mc[k]
    kd = kind_of(p)
    m = {"title": p.stem.replace("_", " "), "author": "", "pages": 0, "kind": kd}
    try:
        if kd == "pdf":
            rc, o, _e = _run(["pdfinfo", str(p)], timeout=10)
            for line in o.splitlines():
                if line.startswith("Title:") and line[6:].strip():
                    m["title"] = line[6:].strip()
                elif line.startswith("Author:"):
                    m["author"] = line[7:].strip()
                elif line.startswith("Pages:"):
                    m["pages"] = int(line[6:].strip() or 0)
        elif kd == "epub":
            z, opf, _b = _epub_open(p)
            md = _epub_meta(opf)
            m["title"] = md.get("title") or m["title"]
            m["author"] = md.get("creator", "")
        elif kd == "txt":
            with open(p, encoding="utf-8", errors="replace") as fh:
                head = fh.read(6000)
            t = re.search(r"^\s*Title:\s*(.+)$", head, re.M)
            a = re.search(r"^\s*Author:\s*(.+)$", head, re.M)
            if t:
                m["title"] = t.group(1).strip()
            if a:
                m["author"] = a.group(1).strip()
        elif kd == "md":
            with open(p, encoding="utf-8", errors="replace") as fh:
                head = fh.read(4000)
            t = re.search(r"^#\s+(.+)$", head, re.M)
            if t:
                m["title"] = t.group(1).strip()
    except Exception:  # noqa: BLE001
        pass
    mc[k] = m
    return m


def _cover_path(p: Path) -> Path:
    h = hashlib.sha1(f"{p.resolve()}::{p.stat().st_mtime_ns}".encode()).hexdigest()[:16]
    return CACHE / "covers" / f"{h}.png"


def cmd_shelf() -> None:
    raw = _load()
    try:
        mc = json.loads(META_CACHE.read_text())
    except (OSError, ValueError, RecursionError):
        mc = {}
    mc = mc if isinstance(mc, dict) else {}
    books: dict[str, dict] = {}
    for k, st in raw["docs"].items():
        if not isinstance(st, dict) or st.get("forgotten"):
            continue
        path = st.get("path") or k.split("::")[0]
        p = Path(path)
        if not kind_of(p):
            continue
        books[str(p)] = {"path": str(p), "title": st.get("title") or p.stem, "author": st.get("author", ""),
                         "kind": st.get("kind") or kind_of(p), "pages": st.get("pages", 0),
                         "progress": float(st.get("progress") or (
                             (st.get("page", 1) / st["pages"]) if st.get("pages") and st.get("page", 1) > 1 else 0)),
                         "seen": float(st.get("seen") or 0), "added": float(st.get("added") or st.get("seen") or 0),
                         "finished": bool(st.get("finished")), "missing": not p.is_file(),
                         "opened": float(st.get("seen") or 0) > 0,
                         "marks": len(st.get("marks") or []), "notes": len(st.get("highlights") or []),
                         "words": st.get("words", 0)}
    forgotten = {st.get("path") for st in raw["docs"].values() if isinstance(st, dict) and st.get("forgotten")}
    folders = [f for f in raw.get("folders") or [] if isinstance(f, str)]
    for fd in folders:
        base = Path(fd)
        if not base.is_dir():
            continue
        count = 0
        for root, dirs, files in os.walk(base):
            dirs[:] = [x for x in dirs if not x.startswith(".")]
            if Path(root).relative_to(base).parts and len(Path(root).relative_to(base).parts) > 3:
                dirs[:] = []
            for fn in sorted(files):
                fp = Path(root) / fn
                if not kind_of(fp) or fn.startswith("."):
                    continue
                count += 1
                if count > 800:
                    break
                sp = str(fp.resolve())
                if sp in books or sp in forgotten:
                    if sp in books:
                        books[sp]["folder"] = fd
                    continue
                m = _quick_meta(fp, mc)
                try:
                    mt = fp.stat().st_mtime
                except OSError:
                    mt = 0
                books[sp] = {"path": sp, "title": m["title"], "author": m["author"], "kind": m["kind"],
                             "pages": m["pages"], "progress": 0.0, "seen": 0.0, "added": mt,
                             "finished": False, "missing": False, "opened": False, "folder": fd,
                             "marks": 0, "notes": 0, "words": 0}
    try:
        META_CACHE.parent.mkdir(parents=True, exist_ok=True)
        META_CACHE.write_text(json.dumps(mc))
    except OSError:
        pass
    res = []
    for b in books.values():
        p = Path(b["path"])
        try:
            b["size"] = p.stat().st_size
            b["sizeText"] = _fmt_size(b["size"])
            cp = _cover_path(p)
            b["cover"] = str(cp) if cp.is_file() else ""
        except OSError:
            b["size"], b["sizeText"], b["cover"] = 0, "", ""
        res.append(b)
    out({"ok": True, "books": res, "folders": folders})


def cmd_covers(paths: list[str]) -> None:
    done = {}
    for path in paths[:40]:
        p = Path(path)
        if not p.is_file():
            continue
        cp = _cover_path(p)
        if cp.is_file():
            done[path] = str(cp)
            continue
        cp.parent.mkdir(parents=True, exist_ok=True)
        k = kind_of(p)
        try:
            if k == "pdf":
                prefix = str(cp)[:-4]
                _run(["pdftocairo", "-png", "-singlefile", "-f", "1", "-l", "1", "-scale-to-x", "320",
                      "-scale-to-y", "-1", str(p), prefix], timeout=30)
            elif k == "epub":
                z, opf, base = _epub_open(p)
                _items, _spine, cover, _nav, _ncx = _epub_manifest(opf, base)
                if cover and cover in z.namelist():
                    from PIL import Image
                    import io
                    im = Image.open(io.BytesIO(z.read(cover))).convert("RGB")
                    im.thumbnail((320, 480))
                    im.save(cp)
        except Exception:  # noqa: BLE001
            pass
        if cp.is_file():
            done[path] = str(cp)
    out({"ok": True, "covers": done})


def cmd_addfolder(d: str) -> None:
    p = Path(d).expanduser()
    if not p.is_dir():
        return out({"ok": False, "error": "That folder is not there."})
    with _store() as raw:
        fl = [f for f in raw.get("folders") or [] if f != str(p.resolve())]
        fl.append(str(p.resolve()))
        raw["folders"] = fl
    out({"ok": True, "folders": fl})


def cmd_rmfolder(d: str) -> None:
    with _store() as raw:
        raw["folders"] = [f for f in raw.get("folders") or [] if f != d]
    out({"ok": True, "folders": raw["folders"]})


def cmd_forget(path: str) -> None:
    """Off the shelf: the reading state is kept (marked forgotten) so notes are never lost."""
    p = Path(path)
    with _store() as raw:
        found = False
        for k, st in raw["docs"].items():
            if isinstance(st, dict) and (st.get("path") == str(p) or k.split("::")[0] == str(p)):
                st["forgotten"] = True
                found = True
        if not found:
            raw["docs"][str(p)] = {"path": str(p), "forgotten": True, "seen": 0}
    out({"ok": True})


def cmd_add(paths: list[str]) -> None:
    """Put files on the shelf without opening them (a drop of several files)."""
    files = [p for p in (Path(path).expanduser() for path in paths[:200]) if p.is_file() and kind_of(p)]
    known, metas = _load(), {}
    for p in files:                          # pdfinfo on 200 files: before the lock, so nothing waits for it
        if not _state_for(known, p)[1].get("title"):
            metas[p] = _quick_meta(p, {})
    added = []
    with _store() as raw:
        for p in files:
            key, st = _state_for(raw, p)
            st.pop("forgotten", None)
            st.setdefault("path", str(p.resolve()))
            st.setdefault("added", time.time())
            st.setdefault("seen", 0)
            st.setdefault("kind", kind_of(p))
            m = metas.get(p)
            if m and not st.get("title"):
                st["title"], st["author"], st["pages"] = m["title"], m["author"], m["pages"]
            raw["docs"][key] = st
            added.append(str(p.resolve()))
    out({"ok": True, "added": added})


def cmd_mark(path: str, what: str) -> None:
    p = Path(path)
    with _store() as raw:
        key, st = _state_for(raw, p) if p.is_file() else (str(p), {})
        st["path"] = str(p.resolve()) if p.is_file() else str(p)
        st.pop("forgotten", None)
        if what == "finished":
            st["finished"] = True
            st["progress"] = 1.0
        elif what == "unread":
            st["finished"] = False
            st["progress"] = 0.0
            st["page"] = 1
            st["pos"] = {"ch": 0, "off": 0}
        elif what == "reading":
            st["finished"] = False
        st.setdefault("seen", time.time())
        st.setdefault("added", time.time())
        raw["docs"][key] = st
    out({"ok": True})


# ── notes export ────────────────────────────────────────────────────────────────────────────────

COLOR_NAMES = {"yellow": "Yellow", "green": "Green", "blue": "Blue", "pink": "Pink", "purple": "Purple",
               "orange": "Orange"}


def _notes_md(p: Path) -> tuple[str, str]:
    raw = _load()
    _k, st = _state_for(raw, p)
    title = st.get("title") or p.stem
    author = st.get("author") or ""
    lines = ["# %s" % title]
    if author:
        lines.append("*%s*" % author)
    lines.append("")
    lines.append("Notes exported from Reader on %s." % time.strftime("%d %B %Y"))
    marks = st.get("marks") or []
    hls = st.get("highlights") or []
    if marks:
        lines += ["", "## Bookmarks", ""]
        for m in marks:
            if isinstance(m, dict):
                lines.append("- %s%s" % (m.get("label") or ("Page %s" % m.get("page", "?")),
                                         (" — " + m["snip"]) if m.get("snip") else ""))
            else:
                lines.append("- Page %s" % m)
    if hls:
        lines += ["", "## Highlights and notes", ""]
        for h in hls:
            where = h.get("where") or (("Page %s" % h["page"]) if h.get("page") else "")
            q = _norm(h.get("text") or "")
            lines.append("> %s" % q)
            lines.append("")
            meta = " · ".join(x for x in (where, COLOR_NAMES.get(h.get("color", ""), "")) if x)
            if meta:
                lines.append("— %s" % meta)
            if h.get("note"):
                lines.append("")
                lines.append("**Note:** %s" % h["note"].strip())
            lines.append("")
    if not marks and not hls:
        lines += ["", "No bookmarks or highlights yet."]
    return title, "\n".join(lines).rstrip() + "\n"


def cmd_notes(path: str) -> None:
    p = Path(path)
    title, md = _notes_md(p)
    out({"ok": True, "title": title, "markdown": md})


def cmd_export(path: str, dest: str) -> None:
    p = Path(path)
    title, md = _notes_md(p)
    if not dest or dest == "-":
        safe = re.sub(r"[/\\:*?\"<>|]+", " ", title).strip()[:80] or "Book"
        dest_p = Path.home() / "Documents" / "Reader notes" / ("%s — notes.md" % safe)
    else:
        dest_p = Path(dest).expanduser()
    try:
        dest_p.parent.mkdir(parents=True, exist_ok=True)
        tmp = dest_p.with_name(dest_p.name + ".tmp")
        tmp.write_text(md)
        os.replace(tmp, dest_p)
    except OSError as e:
        return out({"ok": False, "error": "The notes could not be saved (%s)." % e.strerror})
    out({"ok": True, "dest": str(dest_p)})


# ── PDF form fill (poppler-glib: AcroForm text / check / radio / combo / list fields) ─────────────

def _poppler_doc(path: str):
    import gi
    gi.require_version("Poppler", "0.18")
    from gi.repository import Poppler
    return Poppler, Poppler.Document.new_from_file(Path(path).resolve().as_uri(), os.environ.get("READER_PW") or None)


def cmd_forms(path: str) -> None:
    """Every fillable field of a PDF: {id, page, type, name, rect (fractions of the page, top-left), value, ...}."""
    try:
        P, doc = _poppler_doc(path)
    except Exception:  # noqa: BLE001 - no poppler-glib, or a document it cannot open
        return out({"ok": True, "fields": [], "supported": False})
    fields = []
    T = P.FormFieldType
    for pi in range(doc.get_n_pages()):
        pg = doc.get_page(pi)
        w, h = pg.get_size()
        for m in pg.get_form_field_mapping() or []:
            f, a = m.field, m.area
            ft = f.get_field_type()
            d = {"id": f.get_id(), "page": pi + 1, "name": f.get_name() or "", "ro": bool(f.is_read_only()),
                 "tip": f.get_alternate_ui_name() or "",
                 "rect": [a.x1 / w, 1 - a.y2 / h, (a.x2 - a.x1) / w, (a.y2 - a.y1) / h]}
            if ft == T.TEXT:
                d.update(type="text", value=f.text_get_text() or "", maxlen=f.text_get_max_len(),
                         multi=f.text_get_text_type() == P.FormTextType.MULTILINE, password=bool(f.text_is_password()))
            elif ft == T.BUTTON:
                bt = f.button_get_button_type()
                if bt == P.FormButtonType.PUSH:
                    continue
                d.update(type="radio" if bt == P.FormButtonType.RADIO else "check", value=bool(f.button_get_state()))
            elif ft == T.CHOICE:
                items = [f.choice_get_item(i) for i in range(f.choice_get_n_items())]
                sel = [i for i in range(len(items)) if f.choice_is_item_selected(i)]
                d.update(type="combo" if f.choice_get_choice_type() == P.FormChoiceType.COMBO else "list",
                         items=items, value=items[sel[0]] if sel else (f.choice_get_text() or ""))
            else:
                continue                      # signatures are not filled here
            fields.append(d)
    out({"ok": True, "fields": fields, "supported": True})


def cmd_formfill(path: str, blob: str) -> None:
    """Set values {id: value} and write a COPY ("<name> (filled).pdf" beside the original); never overwrites."""
    if blob == "-":
        blob = sys.stdin.read()
    try:
        vals = json.loads(blob)
        P, doc = _poppler_doc(path)
    except Exception:  # noqa: BLE001
        return out({"ok": False, "error": "The form could not be read."})
    T = P.FormFieldType
    n = 0
    radios: dict = {}
    for pi in range(doc.get_n_pages()):
        for m in doc.get_page(pi).get_form_field_mapping() or []:
            f = m.field
            k = str(f.get_id())
            if k not in vals or f.is_read_only():
                continue
            v, ft = vals[k], f.get_field_type()
            if ft == T.TEXT:
                f.text_set_text(str(v)); n += 1
            elif ft == T.BUTTON and f.button_get_button_type() == P.FormButtonType.RADIO:
                radios.setdefault(f.get_name(), []).append((f, bool(v)))
            elif ft == T.BUTTON:
                f.button_set_state(bool(v)); n += 1
            elif ft == T.CHOICE:
                items = [f.choice_get_item(i) for i in range(f.choice_get_n_items())]
                f.choice_unselect_all()
                if str(v) in items:
                    f.choice_select_item(items.index(str(v)))
                elif f.choice_is_editable():
                    f.choice_set_text(str(v))
                n += 1
    for grp in radios.values():
        for f, on in grp:                      # turn the group off, then the chosen one on
            f.button_set_state(False)
        for f, on in grp:
            if on:
                f.button_set_state(True); n += 1
    src = Path(path).resolve()
    dest = src.with_name("%s (filled).pdf" % src.stem)
    i = 2
    while dest.exists():
        dest = src.with_name("%s (filled %d).pdf" % (src.stem, i)); i += 1
    try:
        ok = doc.save(dest.as_uri())
    except Exception:  # noqa: BLE001
        ok = False
    if not ok or not dest.exists():
        return out({"ok": False, "error": "The filled copy could not be saved here."})
    out({"ok": True, "dest": str(dest), "count": n})


# ── printing / pickers ──────────────────────────────────────────────────────────────────────────

def cmd_print(path: str) -> None:
    p = Path(path).expanduser()
    if not p.is_file():
        return out({"ok": False, "error": "There is no document to print."})
    if kind_of(p) == "epub":
        return out({"ok": False, "error": "EPUB books cannot be printed."})
    printer = shutil.which("lp") or shutil.which("lpr")
    if not printer:
        return out({"ok": False, "error": "Printing is not set up on this computer."})
    if shutil.which("lpstat"):
        rc, o, _err = _run(["lpstat", "-a"], timeout=10)
        if rc != 0 or not o.strip():
            return out({"ok": False, "error": "No printer is set up. Add one in Settings, then try again."})
    rc, o, err = _run([printer, str(p)], timeout=60)
    msg = ""
    if rc != 0:
        low = (err or o or "").lower()
        if "no default" in low or "no destination" in low or "unknown destination" in low:
            msg = "No printer is set up. Add one in Settings, then try again."
        elif "scheduler is not running" in low or "unable to connect" in low or "cannot connect" in low:
            msg = "The print service is not running."
        else:
            msg = "The document could not be sent to the printer."
    out({"ok": rc == 0, "error": msg})


def cmd_pick() -> None:
    # the Nyxus Open dialog (Files pickx, Q-001), several files at once like any reader
    r = nyxus_pick.pick("open", title="Open a document", accept="Open", multiple=True,
                        directory=str(Path.home() / "Documents"),
                        filters=[("Documents and books", ["*.pdf", "*.epub", "*.txt", "*.text", "*.md", "*.markdown"]),
                                 ("PDF", ["*.pdf"]), ("EPUB books", ["*.epub"]),
                                 ("Text and Markdown", ["*.txt", "*.text", "*.md", "*.markdown"]), ("All files", ["*"])])
    paths = [p for p in r.get("paths", []) if Path(p).is_file()]
    out({"ok": bool(paths), "path": paths[0] if paths else "", "paths": paths,
         "cancelled": r.get("cancelled", False), "error": r.get("error", "")})


def cmd_pickdir() -> None:
    r = nyxus_pick.pick("folder", title="Add a folder to the library", accept="Add folder")
    path = r.get("path", "")
    out({"ok": bool(path) and Path(path).is_dir(), "path": path, "cancelled": r.get("cancelled", False),
         "error": r.get("error", "")})


def cmd_picksave(name: str) -> None:
    r = nyxus_pick.pick("save", title="Save notes as", accept="Save", name=name or "notes.md",
                        directory=str(Path.home() / "Documents"), filters=[("Markdown", ["*.md"])])
    path = r.get("path", "")
    if path and not path.lower().endswith((".md", ".markdown")):
        path += ".md"
    out({"ok": bool(path), "path": path, "cancelled": r.get("cancelled", False), "error": r.get("error", "")})


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "last"
    a = sys.argv[2:]
    try:
        if op == "info" and a:
            cmd_info(a[0])
        elif op == "chapter" and len(a) >= 2:
            cmd_chapter(a[0], a[1])
        elif op == "render" and len(a) >= 2:
            cmd_render(a[0], a[1], a[2] if len(a) > 2 else "110", a[3] if len(a) > 3 else "0",
                       a[4] if len(a) > 4 else "none")
        elif op == "renderset" and len(a) >= 5:
            cmd_renderset(*a[:5])
        elif op == "thumbs" and len(a) >= 4:
            cmd_thumbs(*a[:4])
        elif op == "words" and len(a) >= 2:
            cmd_words(a[0], a[1])
        elif op == "toc" and a:
            cmd_toc(a[0])
        elif op == "save" and a:
            cmd_save(a[0], a[1] if len(a) > 1 else "{}", *a[2:])
        elif op == "find" and len(a) >= 2:
            cmd_find(a[0], a[1], a[2] if len(a) > 2 else "0")
        elif op == "print" and a:
            cmd_print(a[0])
        elif op == "prefs":
            cmd_prefs()
        elif op == "setprefs" and a:
            cmd_setprefs(a[0])
        elif op == "shelf":
            cmd_shelf()
        elif op == "covers":
            cmd_covers(a)
        elif op == "addfolder" and a:
            cmd_addfolder(a[0])
        elif op == "rmfolder" and a:
            cmd_rmfolder(a[0])
        elif op == "forget" and a:
            cmd_forget(a[0])
        elif op == "add" and a:
            cmd_add(a)
        elif op == "mark" and len(a) >= 2:
            cmd_mark(a[0], a[1])
        elif op == "notes" and a:
            cmd_notes(a[0])
        elif op == "export" and a:
            cmd_export(a[0], a[1] if len(a) > 1 else "-")
        elif op == "forms" and a:
            cmd_forms(a[0])
        elif op == "formfill" and len(a) >= 2:
            cmd_formfill(a[0], a[1])
        elif op == "pick":
            cmd_pick()
        elif op == "pickdir":
            cmd_pickdir()
        elif op == "picksave":
            cmd_picksave(a[0] if a else "notes.md")
        else:
            cmd_last()
    except StoreError as e:
        NOTES.append(str(e))
        out({"ok": False, "error": str(e)})
    except Exception as e:  # noqa: BLE001 — one JSON answer, always
        out({"ok": False, "error": "Reader hit a problem (%s)." % type(e).__name__})
    if NOTES:
        sys.stdout.flush()
        _tell(NOTES[-1])
