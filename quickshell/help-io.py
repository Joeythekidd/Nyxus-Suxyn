#!/usr/bin/env python3
"""Dump Help topics for Help.qml. Same book as GTK nyxus_help_content.py."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

# nyxus_help_content ships next to this file. It used to be imported from
# /opt/nyxus, a tree on the developer's machine that nothing in this
# repository installs, with /opt inserted at sys.path[0]. Everywhere else
# the import raised ModuleNotFoundError and Help never opened — 23 topics
# written for exactly the person who needed them, reaching nobody.
#
# sys.path[0] is already this script's directory. /opt is appended as a
# fallback only, so the shipped book is the one that gets read.
_OPT = "/opt/nyxus"
if Path(_OPT).is_dir() and _OPT not in sys.path:
    sys.path.append(_OPT)
from nyxus_help_content import BY_SLUG, CATEGORIES, TOPICS  # noqa: E402


def _ordered():
    """Topics grouped by CATEGORIES order (declaration order inside each)."""
    cats = list(CATEGORIES)
    return sorted(TOPICS, key=lambda t: cats.index(t.category) if t.category in cats else len(cats))


def cmd_list() -> None:
    topics = [{
        "slug": t.slug,
        "title": t.title,
        "category": t.category,
        "summary": getattr(t, "summary", "") or "",
    } for t in _ordered()]
    json.dump({"ok": True, "categories": list(CATEGORIES), "topics": topics}, sys.stdout)


# The page text carries this placeholder where the old GTK toolkit's shortcut
# table went. The Quickshell windows share one frame (AppWindow), so say what
# that frame actually binds.
_APPKIT = ("@APPKIT_SHORTCUTS@",
           "* **Esc** — close the window\n"
           "* **F1** — open Help at this app's page\n"
           "* **?** in the title bar — the same, with the mouse")


def cmd_page(slug: str) -> None:
    t = BY_SLUG.get(slug)
    if t is None:
        json.dump({"ok": False, "error": "unknown topic"}, sys.stdout)
        return
    json.dump({
        "ok": True,
        "slug": t.slug,
        "title": t.title,
        "category": t.category,
        "body": (t.body or "").replace(_APPKIT[0], _APPKIT[1]),
    }, sys.stdout)


_MD = re.compile(r"[#*_`>\\]|\[|\]")


def _plain(text: str) -> str:
    return re.sub(r"\s+", " ", _MD.sub("", text)).strip()


def _snippet(body: str, words: list[str], width: int = 110) -> str:
    """A short piece of the page around the first word that appears in it."""
    body = re.sub(r"^\s*#[^\n]*\n", "", body, count=1)       # the page's own title line
    flat = _plain(body)
    low = flat.lower()
    pos = min((p for p in (low.find(w) for w in words) if p >= 0), default=-1)
    if pos < 0:
        return ""
    start = max(0, pos - width // 3)
    end = min(len(flat), start + width)
    piece = flat[start:end].strip()
    return ("…" if start > 0 else "") + piece + ("…" if end < len(flat) else "")


def cmd_search(query: str, limit: int = 30) -> None:
    """Full-text search over every page (title, summary, keywords, body).
    Every word must appear somewhere on the page; title hits rank first,
    then summary / keywords, then how often the words occur in the body."""
    words = [w for w in query.lower().split() if w]
    if not words:
        json.dump({"ok": True, "query": query, "hits": []}, sys.stdout)
        return
    ranked = []
    for i, t in enumerate(_ordered()):
        title, summ = t.title.lower(), (t.summary or "").lower()
        kw, body = (t.keywords or "").lower(), (t.body or "").lower()
        hay = " ".join((title, summ, kw, t.slug, body))
        if not all(w in hay for w in words):
            continue
        score = 0
        for w in words:
            score += 100 if w in title else 0
            score += 40 if w in summ else 0
            score += 30 if w in kw else 0
            score += min(body.count(w), 10)
        ranked.append((-score, i, t))
    ranked.sort(key=lambda r: (r[0], r[1]))
    hits = [{
        "slug": t.slug, "title": t.title, "category": t.category,
        "snippet": _snippet(t.body or "", words) or (t.summary or ""),
    } for _, _, t in ranked[:limit]]
    json.dump({"ok": True, "query": query, "hits": hits, "total": len(ranked)}, sys.stdout)


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "list"
    if op == "page" and len(sys.argv) > 2:
        cmd_page(sys.argv[2])
    elif op == "search":
        cmd_search(" ".join(sys.argv[2:]))
    else:
        cmd_list()
