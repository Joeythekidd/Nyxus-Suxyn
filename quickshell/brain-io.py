#!/usr/bin/env python3
"""Ask the local Brain. Same core as GTK nyxus_brain.py (nothing leaves the machine)."""
from __future__ import annotations

import json
import os
import subprocess
import sys

ENGINE = "/opt/nyxus/nyxus_brain.py"

# TRK-4143 — the engine is not part of Nyxus. It is installed separately and
# is absent on a stock system, so `subprocess.run` was handing the interpreter
# error straight to the chat window:
#
#     python3: can't open file '/opt/nyxus/nyxus_brain.py':
#     [Errno 2] No such file or directory
#
# The Launcher tile and Bus.openBrain() are now gated on this same file, so
# this branch should be unreachable from the UI. It stays anyway: a traceback
# is never the right answer to a typed question, and `qs ipc` can still reach
# Brain directly.
def _missing() -> None:
    json.dump({
        "ok": False,
        "text": "The Brain engine is not installed on this system.",
    }, sys.stdout)


def cmd_ask(q: str) -> None:
    if not os.access(ENGINE, os.R_OK):
        return _missing()
    r = subprocess.run(
        ["python3", ENGINE, "--ask", q],
        capture_output=True, text=True, timeout=180,
    )
    out = (r.stdout or "").strip()
    err = (r.stderr or "").strip()
    json.dump({
        "ok": r.returncode == 0 and bool(out),
        "text": out or err or "No answer.",
    }, sys.stdout)


def cmd_reindex() -> None:
    if not os.access(ENGINE, os.R_OK):
        return _missing()
    r = subprocess.run(
        ["python3", ENGINE, "--reindex"],
        capture_output=True, text=True, timeout=180,
    )
    json.dump({"ok": r.returncode == 0, "text": (r.stdout or r.stderr or "").strip()[-400:]}, sys.stdout)


# ── CONVERSATIONS (2026-12-01) ───────────────────────────────────────────────
# Brain kept one thread in memory and lost it when the window closed. A chat app
# keeps its conversations: each is one JSON file under the person's own data
# directory. Nothing here talks to the network — it is files on this machine.
# "Delete" MOVES the file into trash/ beside them (it can be put back by hand).
def _store():
    from pathlib import Path
    base = Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local" / "share")) / "nyxus" / "brain"
    (base / "chats").mkdir(parents=True, exist_ok=True)
    return base


def _safe(cid: str) -> str:
    import re
    return re.sub(r"[^A-Za-z0-9_-]", "", cid)[:40]


def cmd_chats(args: list[str]) -> None:
    import time
    base = _store()
    op = args[0] if args else "list"
    if op == "list":
        rows = []
        for f in (base / "chats").glob("*.json"):
            try:
                j = json.loads(f.read_text(encoding="utf-8"))
            except Exception:
                continue
            msgs = j.get("messages") or []
            rows.append({"id": f.stem, "title": str(j.get("title") or "Conversation"), "updated": j.get("updated") or f.stat().st_mtime,
                         "count": len(msgs), "pinned": bool(j.get("pinned")),
                         "text": " ".join(str(m.get("text", "")) for m in msgs)[:4000].lower()})
        rows.sort(key=lambda r: (not r["pinned"], -float(r["updated"])))
        json.dump({"ok": True, "chats": rows}, sys.stdout)
        return
    cid = _safe(args[1]) if len(args) > 1 else ""
    path = base / "chats" / (cid + ".json")
    if op == "save":
        try:
            # the window hands the conversation over in BRAIN_DOC (no temp file, no shell quoting); stdin for scripts
            j = json.loads(os.environ.get("BRAIN_DOC") or sys.stdin.read() or "{}")
        except Exception:
            json.dump({"ok": False, "error": "bad conversation data"}, sys.stdout)
            return
        if not cid:
            cid = time.strftime("%Y%m%d-%H%M%S")
            path = base / "chats" / (cid + ".json")
        old = {}
        if path.is_file():
            try:
                old = json.loads(path.read_text(encoding="utf-8"))
            except Exception:
                old = {}
        doc = {"title": str(j.get("title") or old.get("title") or "Conversation")[:120], "messages": j.get("messages") or [],
               "created": old.get("created") or time.time(), "updated": time.time(), "pinned": bool(j.get("pinned", old.get("pinned", False)))}
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(doc, ensure_ascii=False, indent=1), encoding="utf-8")
        os.replace(tmp, path)
        json.dump({"ok": True, "id": cid}, sys.stdout)
    elif op == "load" and path.is_file():
        j = json.loads(path.read_text(encoding="utf-8"))
        json.dump({"ok": True, "id": cid, "title": j.get("title"), "messages": j.get("messages") or [], "pinned": bool(j.get("pinned"))}, sys.stdout)
    elif op in ("rename", "pin") and path.is_file():
        j = json.loads(path.read_text(encoding="utf-8"))
        if op == "rename":
            j["title"] = " ".join(args[2:]).strip()[:120] or j.get("title") or "Conversation"
        else:
            j["pinned"] = not bool(j.get("pinned"))
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(j, ensure_ascii=False, indent=1), encoding="utf-8")
        os.replace(tmp, path)
        json.dump({"ok": True, "id": cid}, sys.stdout)
    elif op == "delete" and path.is_file():
        (base / "trash").mkdir(exist_ok=True)
        os.replace(path, base / "trash" / ("%s-%d.json" % (cid, int(time.time()))))
        json.dump({"ok": True, "id": cid, "moved_to": str(base / "trash")}, sys.stdout)
    else:
        json.dump({"ok": False, "error": "no such conversation"}, sys.stdout)


def cmd_info() -> None:
    json.dump({"ok": True, "engine": os.access(ENGINE, os.R_OK), "store": str(_store())}, sys.stdout)


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "ask"
    if op == "reindex":
        cmd_reindex()
    elif op == "chats":
        cmd_chats(sys.argv[2:])
    elif op == "info":
        cmd_info()
    else:
        q = " ".join(sys.argv[2:] if op == "ask" else sys.argv[1:]).strip()
        if not q:
            json.dump({"ok": False, "text": "Ask something."}, sys.stdout)
        else:
            cmd_ask(q)
