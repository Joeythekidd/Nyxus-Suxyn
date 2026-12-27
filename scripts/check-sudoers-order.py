#!/usr/bin/env python3
"""Refuse to ship an image whose live passwordless sudo is silently cancelled.

/etc/sudoers.d/99-nyxus-live grants `nyx ALL=(ALL:ALL) NOPASSWD: ALL` so the
live user can work in a terminal without typing a password nothing on screen
tells them. That grant is not self-enforcing.

sudo reads /etc/sudoers.d in LEXICOGRAPHIC ORDER and, when several rules
match the same user, THE LAST MATCH WINS. `nyx` is put in `wheel` by
customize_airootfs.sh, and 10-wheel says `%wheel ALL=(ALL:ALL) ALL` -- which
requires a password. While the live file was named 10-nyxus-live it sorted
BEFORE 10-wheel, so wheel won and the live user was prompted anyway. sudo
reported both rules, in the losing order, on the 2026.09.18 ISO:

    User nyx may run the following commands on suxyn:
        (ALL : ALL) NOPASSWD: ALL     <- 10-nyxus-live
        (ALL : ALL) ALL               <- 10-wheel, sorted later, won

Nothing failed. `visudo -c` was happy, the file was mode 0440 and owned by
root, the rule was present and correct, and it did nothing. This asserts the
one property that makes it real: among every sudoers.d file carrying a rule
that matches `nyx` -- directly or through a group `nyx` belongs to -- the
NOPASSWD file sorts last.

Usage:  check-sudoers-order.py <airootfs>

Takes the BUILT airootfs, not the profile, because `nyx` is added to wheel at
build time. Reading the profile would see a `nyx` in no groups at all and
conclude, wrongly, that nothing can override the grant.
"""
from __future__ import annotations

import sys
from pathlib import Path

LIVE_USER = "nyx"


def groups_of(root: Path, user: str) -> set[str]:
    """Every group `user` belongs to, primary and supplementary."""
    found: set[str] = set()
    gfile = root / "etc/group"
    if gfile.is_file():
        for line in gfile.read_text(errors="replace").splitlines():
            parts = line.split(":")
            if len(parts) >= 4 and user in [m for m in parts[3].split(",") if m]:
                found.add(parts[0])
    # Primary group, which /etc/group does not list members of.
    pfile = root / "etc/passwd"
    if pfile.is_file() and gfile.is_file():
        for line in pfile.read_text(errors="replace").splitlines():
            parts = line.split(":")
            if len(parts) >= 4 and parts[0] == user:
                for gline in gfile.read_text(errors="replace").splitlines():
                    g = gline.split(":")
                    if len(g) >= 3 and g[2] == parts[3]:
                        found.add(g[0])
    return found


def rules_matching(path: Path, user: str, groups: set[str]) -> list[str]:
    """Rule lines in `path` whose principal matches user or one of groups."""
    hits: list[str] = []
    try:
        text = path.read_text(errors="replace")
    except OSError:
        return hits
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        # Skip Defaults/alias declarations -- they grant nothing.
        if line.split()[0] in ("Defaults", "User_Alias", "Cmnd_Alias",
                               "Host_Alias", "Runas_Alias"):
            continue
        if "=" not in line:
            continue
        principal = line.split()[0]
        if principal == user or (principal.startswith("%")
                                 and principal[1:] in groups):
            hits.append(line)
    return hits


def main(argv: list[str]) -> int:
    if len(argv) != 1:
        print(__doc__, file=sys.stderr)
        print("error: expected exactly one argument, the airootfs directory",
              file=sys.stderr)
        return 2

    root = Path(argv[0])
    if not root.is_dir() or not (root / "etc").is_dir():
        print(f"FAIL  sudo      {root} is not an airootfs", file=sys.stderr)
        return 1

    d = root / "etc/sudoers.d"
    if not d.is_dir():
        print("FAIL  sudo      no /etc/sudoers.d in the image", file=sys.stderr)
        return 1

    # sudo ignores names containing '.' or ending in '~'.
    files = sorted(p for p in d.iterdir()
                   if p.is_file() and "." not in p.name
                   and not p.name.endswith("~"))
    if not files:
        print("FAIL  sudo      /etc/sudoers.d has no readable rule files",
              file=sys.stderr)
        return 1

    groups = groups_of(root, LIVE_USER)
    print(f"    ok    sudo      {LIVE_USER} groups: "
          f"{', '.join(sorted(groups)) or '(none)'}")

    relevant: list[tuple[Path, list[str]]] = []
    for p in files:
        hits = rules_matching(p, LIVE_USER, groups)
        if hits:
            relevant.append((p, hits))

    if not relevant:
        print(f"FAIL  sudo      nothing in sudoers.d grants {LIVE_USER} "
              "anything — the live user cannot use sudo at all",
              file=sys.stderr)
        return 1

    nopasswd = [p for p, hits in relevant
                if any("NOPASSWD" in h for h in hits)]
    if not nopasswd:
        print(f"FAIL  sudo      no NOPASSWD rule for {LIVE_USER} in sudoers.d",
              file=sys.stderr)
        return 1

    last_file, last_hits = relevant[-1]
    for p, hits in relevant:
        print(f"    ok    sudo      {p.name}: {'; '.join(hits)}")

    if not any("NOPASSWD" in h for h in last_hits):
        winner = last_hits[-1]
        print(f"\nFAIL  sudo      {last_file.name} sorts last and matches "
              f"{LIVE_USER} without NOPASSWD ({winner!r}), so it overrides the "
              f"passwordless grant in {nopasswd[-1].name}. sudo takes the LAST "
              "match: rename the live file so it sorts after "
              f"{last_file.name}.", file=sys.stderr)
        return 1

    print(f"    ok    sudo      {last_file.name} sorts last and keeps "
          f"NOPASSWD for {LIVE_USER}")
    print("  live sudo order check — all good")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
