#!/usr/bin/env python3
"""Refuse to ship an image whose executables arrive non-executable.

mkarchiso does NOT copy the profile's airootfs with its modes intact:

    cp -af --no-preserve=ownership,mode -- "${profile}/airootfs/." "${pacstrap_dir}"

Every permission bit in the staged tree is discarded. Regular files land as
0644 and directories as 0755, and the ONLY thing that puts an exec bit back is
the `file_permissions` array in profiledef.sh, which mkarchiso replays right
afterwards. A trailing '/' on a key makes it recursive; without one it applies
to that single path.

So `install -m755` into the stage proves nothing. build-iso.sh has always used
it for repo/libexec, and it was always thrown away, because profiledef.sh
listed /usr/local/bin/ and /usr/local/sbin/ but not /usr/local/libexec/. All
eleven privileged helpers shipped 0644 on the 2026.09.18 ISO:

    -rw-r--r-- 1 root root 5555 /usr/local/libexec/nyxus-greet-auth
    -rwxr-xr-x 1 root root 33265 /usr/local/bin/nyxus-greeter

Nothing failed loudly. The greeter spawned the helper, execve returned EACCES,
Quickshell's Process produced no stdout, and the QML sat on "Checking..." until
its 90-second watchdog gave up and handed the screen to the ReGreet fallback --
which is exactly what a user sees as "my login turned into a different login".
The Store, the updater, backups and parental controls were dead the same way.

mkarchiso only WARNS when a file_permissions key does not exist, so a typo in
that array is silent too. This checks both directions.

Usage:  check-exec-bits.py <profiledef.sh> <staged-airootfs>
"""
from __future__ import annotations

import re
import stat
import sys
from pathlib import Path

# What mkarchiso's `cp --no-preserve=mode` leaves behind, before
# file_permissions is replayed. Confirmed against the 2026.09.18 ISO.
DEFAULT_FILE_MODE = 0o644
DEFAULT_DIR_MODE = 0o755

ENTRY_RE = re.compile(r'\[\s*"([^"]+)"\s*\]\s*=\s*"([^"]*)"')

# mkarchiso handles this one itself and it never reaches the image:
#
#   mkarchiso:421   chmod -f -- +x .../root/customize_airootfs.sh
#   mkarchiso:424   arch-chroot ... /root/customize_airootfs.sh
#   mkarchiso:428   rm -- .../root/customize_airootfs.sh
#
# So requiring a file_permissions entry for it would be demanding cover for a
# file that is made executable, run, and deleted before the squashfs is built.
EXEMPT = {"root/customize_airootfs.sh"}


def parse_file_permissions(profiledef: Path) -> dict[str, str]:
    """The file_permissions array, as {path: "uid:gid:mode"}."""
    out: dict[str, str] = {}
    inside = False
    for raw in profiledef.read_text(errors="replace").splitlines():
        line = raw.strip()
        if line.startswith("#"):
            continue
        if not inside:
            if line.startswith("file_permissions=("):
                inside = True
                line = line[len("file_permissions=("):]
            else:
                continue
        if line.startswith(")"):
            break
        m = ENTRY_RE.search(line)
        if m:
            out[m.group(1)] = m.group(2)
        if ")" in line and not line.endswith("=("):
            break
    return out


def covering(entries: dict[str, str], rel: str) -> list[str]:
    """Every file_permissions key mkarchiso would apply to '/<rel>'."""
    target = "/" + rel
    hits = []
    for key in entries:
        if key.endswith("/"):
            if target.startswith(key) or target == key.rstrip("/"):
                hits.append(key)
        elif key == target:
            hits.append(key)
    return hits


def mode_of(entry: str) -> int | None:
    parts = entry.split(":")
    if len(parts) != 3:
        return None
    try:
        return int(parts[2], 8)
    except ValueError:
        return None


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__, file=sys.stderr)
        print("error: expected <profiledef.sh> <staged-airootfs>",
              file=sys.stderr)
        return 2

    profiledef, root = Path(argv[0]), Path(argv[1])
    if not profiledef.is_file():
        print(f"FAIL  execbit   {profiledef} is not a file", file=sys.stderr)
        return 1
    if not root.is_dir():
        print(f"FAIL  execbit   {root} is not a directory", file=sys.stderr)
        return 1

    entries = parse_file_permissions(profiledef)
    if not entries:
        print("FAIL  execbit   profiledef.sh declares no file_permissions — "
              "every staged executable would ship 0644", file=sys.stderr)
        return 1
    print(f"    ok    execbit   {len(entries)} file_permissions entries")

    failures: list[str] = []

    # 1. Every key must exist in the stage. mkarchiso only warns.
    for key in sorted(entries):
        p = root / key.lstrip("/")
        if not p.exists():
            failures.append(
                f"file_permissions has {key!r} but it does not exist in the "
                "stage — mkarchiso only prints a warning, so this silently "
                "sets nothing. Fix the path or drop the entry.")

    # 2. Every staged file carrying an exec bit must keep one.
    wanted = 0
    for p in sorted(root.rglob("*")):
        if p.is_symlink() or not p.is_file():
            continue
        st = p.lstat()
        if not st.st_mode & stat.S_IXUSR:
            continue
        wanted += 1
        rel = str(p.relative_to(root))
        if rel in EXEMPT:
            continue
        hits = covering(entries, rel)
        if not hits:
            failures.append(
                f"/{rel} is staged mode {stat.S_IMODE(st.st_mode):04o} but no "
                f"file_permissions entry covers it, so mkarchiso ships it "
                f"{DEFAULT_FILE_MODE:04o} and it cannot be executed. Add "
                f'["/{Path(rel).parent}/"]="0:0:755" to profiledef.sh.')
            continue
        modes = {h: mode_of(entries[h]) for h in hits}
        bad = [h for h, m in modes.items() if m is None or not m & 0o100]
        if bad:
            shown = ", ".join(f"{h}={entries[h]!r}" for h in bad)
            failures.append(
                f"/{rel} is staged executable but file_permissions grants no "
                f"owner exec bit through {shown}")
            continue
        if len({m for m in modes.values()}) > 1:
            shown = ", ".join(f"{h}={entries[h]!r}" for h in hits)
            failures.append(
                f"/{rel} is covered by conflicting file_permissions entries "
                f"({shown}). mkarchiso iterates that array in unordered hash "
                "order, so which one wins is not decidable — make them agree.")

    print(f"    ok    execbit   {wanted} staged executables examined")

    if failures:
        sys.stdout.flush()
        print("", file=sys.stderr)
        for f in failures:
            print(f"FAIL  execbit   {f}", file=sys.stderr)
        return 1

    print("  exec bit check — all good")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
