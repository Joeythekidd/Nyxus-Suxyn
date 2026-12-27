#!/usr/bin/env python3
"""T-0039 / PRP-0050: every `qs ipc call TARGET FUNCTION` in the tree has a shell IpcHandler that answers it.

A call with no handler fails quietly: qs prints "Function not found." and the caller takes its fallback. That is how
a crash notification's "View report" (bin/nyxus-crash-view -> `qs ipc call recovery crash FILE`) opened a terminal
for months: the "recovery" handler in shell.qml only had state(). auditor-fable-1 found it by cross-checking every
call against every handler; this test keeps that cross-check in the suite.

Read the way a person would:
  handlers  every `IpcHandler { target: "x" ... function name( }` in quickshell/**/*.qml (not archive/, tests/, i18n/)
  calls     literal TARGET FUNCTION pairs on CODE lines (comments are skipped) of the shipped tree:
              shell / bare words     qs ipc call recovery crash "$arg"    (also `call -- t f`, `ipc -p X call t f`)
              argv lists             ["qs", "ipc", "call", "nyxus", "launcher"]   (python / QML / JS)
            A target that is a Python constant in the same file (MENU_IPC_TARGET = "menu") is resolved; a target or
            function that is a variable (`"usb", fn`) cannot be read statically and is not judged.
Self-checks prove the reader finds a planted unanswered call and does not flag a comment.
"""
from __future__ import annotations

import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SKIP_DIRS = ("archive/", "legacy/", "quickshell/archive/", "quickshell/tests/", "tests/", "docs/", "quickshell/i18n/",
             "ledger-src/", "REDESIGN/")
# Known misses OUTSIDE this ticket's files, each with the proposal that carries it. A RATCHET: a listed pair must still
# be unanswered (fix it -> drop the row, the test says so), and no new pair may join without a row here.
KNOWN = {
    ("toasts", "system"): "PRP-0055: nyxus-shell-supervisor's last-known-good toast calls "
                          "`toasts system`; Toasts.qml (in Fable's T-0030) has no system(), so it always falls back to "
                          "notify-send",
}
PASS = FAIL = 0

TOKEN = r"[A-Za-z_][\w-]*"
# bare words: `ipc [opts] call [--] TARGET FUNCTION` (shell scripts, hypr binds, exec lines)
RE_BARE = re.compile(r"\bipc\b(?:\s+-{1,2}[\w-]+(?:\s+(?![\w-]*\bcall\b)\S+)?)*\s+call\s+(?:--\s+)?(" + TOKEN + r")\s+(" + TOKEN + r")\b")
# argv lists: "ipc", ..., "call", "TARGET"|CONST, "FUNCTION"
RE_LIST = re.compile(r"""["']ipc["']\s*,(?:\s*[^,\]\[]+?\s*,)*?\s*["']call["']\s*,\s*(?:["'](""" + TOKEN + r""")["']|([A-Z][A-Z0-9_]+))\s*,\s*["'](""" + TOKEN + r""")["']""")
RE_CONST = re.compile(r"""^([A-Z][A-Z0-9_]+)\s*=\s*["']([\w-]+)["']\s*$""", re.M)


def check(cond: bool, msg: str, detail: str = "") -> None:
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"ok    {msg}")
    else:
        FAIL += 1
        print(f"FAIL  {msg}" + (f": {detail}" if detail else ""))


def handlers(root: Path) -> dict[str, set[str]]:
    out: dict[str, set[str]] = defaultdict(set)
    for p in (root / "quickshell").rglob("*.qml"):
        rel = str(p.relative_to(root))
        if any(rel.startswith(d) for d in SKIP_DIRS):
            continue
        src = p.read_text(errors="replace")
        for m in re.finditer(r"\bIpcHandler\s*\{", src):
            i, depth = m.end(), 1
            while i < len(src) and depth:
                depth += {"{": 1, "}": -1}.get(src[i], 0)
                i += 1
            body = src[m.end():i]
            t = re.search(r'\btarget:\s*"([^"]+)"', body)
            if not t:
                continue
            out[t.group(1)].update(re.findall(r"\bfunction\s+(\w+)\s*\(", body))
    return out


def is_comment(line: str) -> bool:
    s = line.lstrip()
    return s.startswith(("#", "//", "*", "/*"))


def calls_in(text: str, rel: str) -> list[tuple[str, str, str]]:
    consts = dict(RE_CONST.findall(text))
    found = []
    for n, line in enumerate(text.splitlines(), 1):
        if "ipc" not in line or "call" not in line or is_comment(line):
            continue
        code = re.sub(r"\s#\s.*$", "", line) if rel.endswith((".py", ".sh", ".conf")) or "/bin/" in rel else line
        for m in RE_LIST.finditer(code):
            tgt = m.group(1) or consts.get(m.group(2) or "", "")
            if tgt:
                found.append((tgt, m.group(3), f"{rel}:{n}"))
        if not RE_LIST.search(code):
            for m in RE_BARE.finditer(code):
                found.append((m.group(1), m.group(2), f"{rel}:{n}"))
    return found


def calls(root: Path) -> list[tuple[str, str, str]]:
    files = subprocess.run(["git", "-C", str(root), "grep", "-lI", "-e", "ipc", "--", "."],
                           capture_output=True, text=True, check=True).stdout.split()
    out = []
    for rel in files:
        if any(rel.startswith(d) for d in SKIP_DIRS) or rel.endswith((".md", ".po", ".pot", ".json", ".txt")):
            continue
        p = root / rel
        if p.is_file():
            out += calls_in(p.read_text(errors="replace"), rel)
    return out


def unanswered(h: dict[str, set[str]], cs: list[tuple[str, str, str]], known=()) -> list[str]:
    bad = defaultdict(list)
    for t, f, where in cs:
        if (t, f) in known:
            continue
        if t not in h:
            bad[f"no handler for target '{t}' ({t} {f})"].append(where)
        elif f not in h[t]:
            bad[f"target '{t}' has no function {f}()"].append(where)
    return [f"{k} at {', '.join(v[:3])}" for k, v in sorted(bad.items())]


def main() -> int:
    h = handlers(REPO)
    cs = calls(REPO)
    check(len(h) >= 20, f"found the shell's IpcHandlers ({len(h)} targets)")
    check(len(cs) >= 100, f"found the tree's literal `qs ipc call` sites ({len(cs)})")
    check("crash" in h.get("recovery", set()), "the 'recovery' handler has crash() (PRP-0050: nyxus-crash-view's door)")
    check(any(t == "recovery" and f == "crash" and w.startswith("bin/nyxus-crash-view") for t, f, w in cs),
          "the reader sees bin/nyxus-crash-view's `qs ipc call recovery crash`")
    bad = unanswered(h, cs, KNOWN)
    for (t, f), why in KNOWN.items():
        still = any(ct == t and cf == f for ct, cf, _ in cs) and f not in h.get(t, set())
        check(still, f"known miss `{t} {f}` is still open (when it is fixed, drop its KNOWN row)", why)
    check(not bad, "every literal `qs ipc call TARGET FUNCTION` in the tree has a handler", "\n      ".join([""] + bad))

    # self-checks
    planted = calls_in('#!/bin/sh\nr="$(qs ipc call recovery nosuchfn "$x")"\n# qs ipc call ghost show\n', "bin/x")
    check(planted == [("recovery", "nosuchfn", "bin/x:2")], "self-check: a bare-word call is read, a commented one is not",
          repr(planted))
    check(bool(unanswered(h, planted)), "self-check: a planted call to a function that does not exist is reported")
    lst = calls_in('MENU = "menu"\nsubprocess.run(["qs", "ipc", "-p", P, "call", MENU, "desktop"])\n'
                   'x = ["qs", "ipc", "call", "nyxus", "launcher"]\ny = ["qs", "ipc", "call", "usb", fn]\n', "opt/x.py")
    check([(t, f) for t, f, _ in lst] == [("menu", "desktop"), ("nyxus", "launcher")],
          "self-check: argv lists are read, a constant target is resolved, a variable function is not judged", repr(lst))

    print(f"test_ipc_calls_have_handlers: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok)")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
