#!/usr/bin/env python3
"""T-0037 cycle 2 (Stage 1 FAIL, 2026-12-18): every row of tools/root-scripts.list and tools/root-drift.list must
name a file that exists in this build source.

scripts/install-root-scripts.sh exits 3 at the FIRST listed file that is missing ("MISSING in build source"), so one
stale row silently stops every row after it from being installed (cycle 1 deleted bin/nyxus-tape and
bin/nyxus-welcome but left their rows: 21 root programs, nyxus-welcome-helper among them, would never install).

Two proofs, both needed:
  1. the lists, read the way the installer reads them (`sed 's/#.*//'`, first two words), name existing files;
  2. the real installer, run as `--dry-run --drifted` into an empty ROOT= sandbox (writes nothing outside it),
     exits 0 and says MISSING for nothing.
Self-checks prove both catch a planted missing row (the installer must exit 3 on it).
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
INSTALLER = REPO / "scripts" / "install-root-scripts.sh"
LISTS = [REPO / "tools" / "root-scripts.list", REPO / "tools" / "root-drift.list"]
# archived out by T-0017 / T-0037: they must never come back into a root list
ARCHIVED = {"nyxus-tape", "nyxus-welcome", "nyxus-wallpaper-studio", "nyxus-powermenu",
            "nyxus-arcade-autostart", "nyxus-arcade-display", "nyxus-arcade-start"}
PASS = FAIL = 0


def check(cond: bool, msg: str, detail: str = "") -> None:
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"ok    {msg}")
    else:
        FAIL += 1
        print(f"FAIL  {msg}" + (f": {detail}" if detail else ""))


def rows(path: Path) -> list[tuple[int, str, str]]:
    """(line number, kind, name) the way install-root-scripts.sh reads the list"""
    out = []
    for n, line in enumerate(path.read_text().splitlines(), 1):
        words = line.split("#", 1)[0].split()
        if words:
            out.append((n, words[0], words[1] if len(words) > 1 else ""))
    return out


def missing(src: Path, path: Path) -> list[str]:
    bad = []
    for n, kind, name in rows(path):
        if kind not in ("bin", "libexec") or not name:
            bad.append(f"{path.name}:{n} bad row {kind!r} {name!r}")
        elif not (src / kind / name).is_file():
            bad.append(f"{path.name}:{n} {kind}/{name}")
    return bad


def run_installer(src: Path) -> subprocess.CompletedProcess:
    sandbox = Path(tempfile.mkdtemp(prefix="rootlists-"))
    try:
        for d in ("usr/local/bin", "usr/local/libexec"):
            (sandbox / d).mkdir(parents=True)
        env = {k: v for k, v in os.environ.items() if k not in ("SUDO_USER",)}
        env["ROOT"] = str(sandbox)
        return subprocess.run(["bash", str(src / "scripts" / "install-root-scripts.sh"), "--dry-run", "--drifted"],
                              env=env, capture_output=True, text=True, timeout=120)
    finally:
        shutil.rmtree(sandbox)


def main() -> int:
    if os.geteuid() == 0:
        print("test_root_lists_build_source: refuses to run as root (it drives the real installer)")
        return 1

    for lst in LISTS:
        rs = rows(lst)
        check(len(rs) > 0, f"{lst.name} has rows ({len(rs)})")
        bad = missing(REPO, lst)
        check(not bad, f"every row of {lst.name} names a file in the build source", "; ".join(bad))
        back = sorted({name for _, _, name in rs} & ARCHIVED)
        check(not back, f"{lst.name} names no archived-out program", ", ".join(back))

    r = run_installer(REPO)
    detail = f"rc={r.returncode}\n--- stdout ---\n{r.stdout[-2000:]}\n--- stderr ---\n{r.stderr[-2000:]}"
    check(r.returncode == 0, "install-root-scripts.sh --dry-run --drifted (ROOT= sandbox) exits 0", detail)
    check("MISSING" not in r.stdout + r.stderr, "the installer reports nothing MISSING in the build source", detail)
    # into an EMPTY sandbox every installable row is a "would add": root-scripts rows that are not `check`
    # (lockout-class, never installed) plus root-drift rows decided `install` (`leave` is never installed)
    planned = sum(1 for ln in r.stdout.splitlines() if ln.startswith("would add"))
    want = (sum(1 for ln in LISTS[0].read_text().splitlines() if (w := ln.split("#", 1)[0].split()) and w[2:3] != ["check"])
            + sum(1 for ln in LISTS[1].read_text().splitlines() if (w := ln.split("#", 1)[0].split()) and w[2:3] == ["install"]))
    check(planned == want and planned > 0,
          f"the installer plans every installable row into the empty sandbox ({planned} of {want})", detail)

    # self-check: a planted missing row is caught by both proofs
    with tempfile.TemporaryDirectory(prefix="rootlists-self-") as td:
        fake = Path(td)
        (fake / "scripts").mkdir()
        (fake / "tools").mkdir()
        (fake / "bin").mkdir()
        (fake / "libexec").mkdir()
        shutil.copy2(INSTALLER, fake / "scripts" / "install-root-scripts.sh")
        (fake / "bin" / "nyxus-present").write_text("#!/bin/sh\n")
        (fake / "tools" / "root-scripts.list").write_text("bin nyxus-present\nbin nyxus-gone user\nbin nyxus-after\n")
        (fake / "tools" / "root-drift.list").write_text("")
        check(missing(fake, fake / "tools" / "root-scripts.list") ==
              ["root-scripts.list:2 bin/nyxus-gone", "root-scripts.list:3 bin/nyxus-after"],
              "self-check: the list reader names each planted missing row")
        s = run_installer(fake)
        check(s.returncode == 3 and "MISSING in build source: bin/nyxus-gone" in s.stderr,
              "self-check: the real installer exits 3 at the planted missing row", f"rc={s.returncode} {s.stderr!r}")

    print(f"test_root_lists_build_source: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok)")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
