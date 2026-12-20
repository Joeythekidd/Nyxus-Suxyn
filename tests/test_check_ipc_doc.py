#!/usr/bin/env python3
"""test_check_ipc_doc.py — scripts/check-ipc-doc.py (PRP-0061): the gate passes on a fresh IPC.md, fails when an
IpcHandler gains a function the doc does not list, and the real tree's doc is current. Sandbox tree in a temp dir."""
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
PASS = FAIL = 0


def check(cond: bool, msg: str, detail: str = "") -> None:
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"ok    {msg}")
    else:
        FAIL += 1
        print(f"FAIL  {msg}" + (f": {detail}" if detail else ""))


def gate(root: Path) -> tuple[int, str]:
    r = subprocess.run([sys.executable, "-I", str(REPO / "scripts" / "check-ipc-doc.py"), "--root", str(root)],
                       capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


def main() -> int:
    with tempfile.TemporaryDirectory() as td:
        root = Path(td)
        (root / "scripts").mkdir()
        (root / "docs" / "dev").mkdir(parents=True)
        (root / "quickshell").mkdir()
        shutil.copy(REPO / "scripts" / "gen-ipc-doc.py", root / "scripts" / "gen-ipc-doc.py")
        qml = root / "quickshell" / "Demo.qml"
        qml.write_text('Item {\n  IpcHandler {\n    target: "demo"\n    function ping(): string { return "pong"; }\n  }\n}\n')
        doc = subprocess.run([sys.executable, "-I", str(root / "scripts" / "gen-ipc-doc.py"), str(root / "quickshell")],
                             capture_output=True, text=True, check=True).stdout
        (root / "docs" / "dev" / "IPC.md").write_text(doc)
        rc, out = gate(root)
        check(rc == 0 and "up to date (1 targets)" in out, "a freshly generated IPC.md passes", out)

        qml.write_text(qml.read_text().replace('function ping', 'function state(): string { return "{}"; }\n    function ping'))
        rc, out = gate(root)
        check(rc == 1 and "state()" in out and "gen-ipc-doc.py quickshell > docs/dev/IPC.md" in out,
              "a handler that gains a function makes the gate fail, naming it and the fix", out)

        (root / "docs" / "dev" / "IPC.md").unlink()
        rc, out = gate(root)
        check(rc == 1, "a missing IPC.md fails the gate", out)

    rc, out = gate(REPO)
    check(rc == 0, "the real tree's docs/dev/IPC.md is current", out)
    print(f"test_check_ipc_doc: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok)")
    return 0 if not FAIL else 1


if __name__ == "__main__":
    sys.exit(main())
