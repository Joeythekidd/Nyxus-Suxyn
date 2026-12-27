#!/usr/bin/env python3
"""check-ipc-doc.py [--root REPO] — docs/dev/IPC.md is exactly what scripts/gen-ipc-doc.py prints today.

The IPC reference is generated from the IpcHandler blocks in quickshell/, but nothing checked it, so it drifted
(44 targets listed when the tree had 56; PRP-0061). This regenerates it in memory and compares. Exit 0 = up to
date; 1 = stale (the first differing lines are printed, with the command that fixes it); 2 = cannot run.
"""
import argparse
import difflib
import subprocess
import sys
from pathlib import Path


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", default=str(Path(__file__).resolve().parent.parent))
    root = Path(ap.parse_args().root).resolve()
    gen, doc, qs = root / "scripts" / "gen-ipc-doc.py", root / "docs" / "dev" / "IPC.md", root / "quickshell"
    if not (gen.is_file() and qs.is_dir()):
        print(f"check-ipc-doc: no {gen.relative_to(root)} or quickshell/ under {root}; nothing to check")
        return 0
    r = subprocess.run([sys.executable, "-I", str(gen), str(qs)], capture_output=True, text=True)
    if r.returncode != 0:
        print(f"check-ipc-doc: gen-ipc-doc.py failed (rc {r.returncode}): {r.stderr.strip()[-300:]}")
        return 2
    want = r.stdout
    have = doc.read_text(encoding="utf-8") if doc.is_file() else ""
    if have == want:
        print(f"check-ipc-doc: docs/dev/IPC.md is up to date ({want.count(chr(10) + '| `')} targets)")
        return 0
    diff = list(difflib.unified_diff(have.splitlines(), want.splitlines(), "docs/dev/IPC.md", "generated", lineterm="", n=0))
    print("check-ipc-doc: docs/dev/IPC.md is out of date with the IpcHandler blocks in quickshell/:")
    for line in diff[2:22]:
        print("  " + (line if len(line) <= 160 else line[:157] + "..."))
    if len(diff) > 22:
        print(f"  ... {len(diff) - 22} more diff line(s)")
    print("fix: python3 -I scripts/gen-ipc-doc.py quickshell > docs/dev/IPC.md")
    return 1


if __name__ == "__main__":
    sys.exit(main())
