#!/usr/bin/env python3
"""Verify DNS and mDNS in the BUILT image, not in the profile that fed it.

scripts/check-resolver.py reads the repo profile. That is the right place to
catch what we put there, and it is what caught the original defect: a
/etc/resolv.conf symlink pointing at systemd-resolved's stub while nothing
in the build ever enabled systemd-resolved, so the live ISO had no DNS at
all.

But the profile is only half of what lands on the image. pacstrap installs
around 1500 packages into the same /etc, and any one of them may ship,
replace or relink these files. A profile that is provably clean can still
produce an image that cannot resolve a name, and check-resolver.py cannot
see that by construction -- it is looking at the wrong tree.

This reads the airootfs after mkarchiso has populated it, which is the only
place the answer is actually true. It exists because a hand check of the
built image during a bake turned up a /etc/resolv.conf that the profile did
not contain; that one was harmless -- the stock commented file from the
`filesystem` package, which NetworkManager overwrites at runtime -- but
nothing in the build could tell the harmless case from the fatal one.

Usage:  check-image-dns.py <airootfs-dir>
"""

from __future__ import annotations

import os
import sys
from fnmatch import fnmatch
from pathlib import Path

# The stub the original defect pointed at. A symlink here means something
# expects systemd-resolved to be listening, and we deliberately do not run it.
RESOLVED_STUBS = (
    "/run/systemd/resolve/stub-resolv.conf",
    "/run/systemd/resolve/resolv.conf",
)


class Report:
    def __init__(self) -> None:
        self.failures: list[str] = []
        self.notes: list[str] = []

    def ok(self, area: str, msg: str) -> None:
        self.notes.append(f"  ok    {area:<9} {msg}")

    def fail(self, area: str, msg: str) -> None:
        self.failures.append(f"FAIL  {area:<9} {msg}")


def check_resolv(root: Path, r: Report) -> None:
    p = root / "etc/resolv.conf"

    # os.path.lexists, not exists: a dangling symlink must register as
    # present-and-broken rather than absent. That distinction is the whole
    # original bug.
    if not os.path.lexists(p):
        # Legitimate: NetworkManager creates it on first boot.
        r.ok("resolv", "no /etc/resolv.conf — NetworkManager writes one at runtime")
        return

    if p.is_symlink():
        target = os.readlink(p)
        if target in RESOLVED_STUBS or "systemd/resolve" in target:
            r.fail("resolv",
                   f"/etc/resolv.conf -> {target}; that stub is only served by "
                   "systemd-resolved, which this image does not enable — the "
                   "image would boot with no DNS")
            return
        if not p.resolve().exists():
            r.fail("resolv", f"/etc/resolv.conf -> {target} which does not exist in the image")
            return
        r.ok("resolv", f"/etc/resolv.conf -> {target} (resolves)")
        return

    text = p.read_text(encoding="utf-8", errors="replace")
    servers = [ln for ln in text.splitlines() if ln.strip().startswith("nameserver")]
    if servers:
        # A baked-in nameserver is someone else's DNS shipped to every user.
        r.fail("resolv",
               f"/etc/resolv.conf has a hardcoded {len(servers)} nameserver line(s): "
               f"{servers[0].strip()!r} — the image would ship the build host's resolver")
        return
    r.ok("resolv", "/etc/resolv.conf is a real file with no baked-in nameserver")


def check_nsswitch(root: Path, r: Report) -> None:
    p = root / "etc/nsswitch.conf"
    if not p.is_file():
        r.fail("nss", "/etc/nsswitch.conf is missing — .local names would not resolve")
        return
    hosts = [ln for ln in p.read_text(encoding="utf-8", errors="replace").splitlines()
             if ln.strip().startswith("hosts:")]
    if not hosts:
        r.fail("nss", "/etc/nsswitch.conf has no hosts: line")
        return
    line = hosts[-1]

    # Tokenised, not substring-matched. `"dns" in line` is true for a line
    # whose only database is `mdns_minimal`, so the missing-fallback rule
    # could never fire -- the check would have passed an image with no unicast
    # DNS at all. Bracketed [ACTION=value] items are reactions to the previous
    # database, not databases, so they are dropped before matching.
    tokens = [t for t in line.split(":", 1)[1].split()
              if not t.startswith("[")]

    if not any(t.startswith("mdns") for t in tokens):
        r.fail("nss", f"hosts: has no mdns entry, so avahi announces but cannot resolve: {line.strip()!r}")
        return
    if "resolve" in tokens:
        r.fail("nss",
               f"hosts: routes through `resolve` (systemd-resolved), which this "
               f"image does not enable: {line.strip()!r}")
        return
    if "dns" not in tokens:
        r.fail("nss", f"hosts: has no plain `dns` fallback, so only .local names would resolve: {line.strip()!r}")
        return
    r.ok("nss", f"hosts: {line.split(':', 1)[1].strip()}")


def _enabled(root: Path, unit: str) -> list[Path]:
    """Every .wants symlink enabling `unit`, system-wide."""
    found: list[Path] = []
    for base in ("etc/systemd/system", "usr/lib/systemd/system"):
        d = root / base
        if not d.is_dir():
            continue
        found.extend(sorted(d.glob(f"*.wants/{unit}")))
    return found


def check_units(root: Path, r: Report) -> None:
    # Both want UDP 5353. Running both is a port fight, and the loser is
    # whichever one the boot order happened to start second.
    resolved = _enabled(root, "systemd-resolved.service")
    avahi = _enabled(root, "avahi-daemon.service")

    if resolved:
        r.fail("units",
               f"systemd-resolved is enabled ({resolved[0].parent.name}) and so is "
               "avahi — they both bind UDP 5353")
    else:
        r.ok("units", "systemd-resolved not enabled (avahi owns mDNS)")

    if avahi:
        r.ok("units", f"avahi-daemon enabled via {avahi[0].parent.name}")
    else:
        r.fail("units", "avahi-daemon is not enabled — this box could not be found by name")


def _preset_verdict(root: Path, unit: str) -> tuple[str, str] | None:
    """What systemd's first-boot preset would do to `unit`.

    systemd.preset(5): files in /etc, /run and /usr/lib are merged by
    filename, a file in /etc shadows one of the same name in /usr/lib, the
    merged set is read in lexicographic order, and THE FIRST rule that
    matches a unit wins. Returns (verdict, source-file) or None if no rule
    matches, which systemd treats as enable-by-default only for units that
    ask for it -- so "no rule" is not something we assert on.
    """
    files: dict[str, Path] = {}
    # Later bases win for an identical filename, so walk lowest priority first.
    for base in ("usr/lib/systemd/system-preset",
                 "run/systemd/system-preset",
                 "etc/systemd/system-preset"):
        d = root / base
        if not d.is_dir():
            continue
        for p in d.glob("*.preset"):
            files[p.name] = p

    for name in sorted(files):
        try:
            text = files[name].read_text(errors="replace")
        except OSError:
            continue
        for line in text.splitlines():
            line = line.strip()
            if not line or line.startswith(("#", ";")):
                continue
            parts = line.split()
            if len(parts) < 2 or parts[0] not in ("enable", "disable"):
                continue
            # `enable foo@.service inst1 inst2` -- only the pattern matters.
            if fnmatch(unit, parts[1]):
                return parts[0], name
    return None


def check_preset(root: Path, r: Report) -> None:
    """Units can be disabled in the image and still switch themselves on.

    check_units() only proves no .wants symlink exists right now. systemd
    applies vendor presets on FIRST BOOT, so a stock
    90-systemd.preset saying `enable systemd-resolved.service` undoes that
    after the image has already shipped and passed every gate. That is
    exactly what happened on the 2026.09.18 ISO: resolved was disabled in
    the airootfs and `enabled`/`active` on the booted machine, and
    systemd-networkd-wait-online burned 2min 116ms on every boot before
    failing. Assert the merged preset actually leaves them off.
    """
    for unit in ("systemd-resolved.service",
                 "systemd-networkd.service",
                 "systemd-networkd-wait-online.service"):
        verdict = _preset_verdict(root, unit)
        if verdict is None:
            r.fail("preset",
                   f"no preset rule matches {unit} — stock Arch ships "
                   "`enable` for it, so a missing override means it comes "
                   "back on at first boot")
            continue
        action, source = verdict
        if action == "enable":
            r.fail("preset",
                   f"{source} presets {unit} to `enable` — it will switch "
                   "itself on at first boot even though the image ships it "
                   "disabled")
        else:
            r.ok("preset", f"{unit} presets to disable via {source}")


def main(argv: list[str]) -> int:
    if len(argv) != 1:
        print(__doc__, file=sys.stderr)
        print("error: expected exactly one argument, the airootfs directory", file=sys.stderr)
        return 2

    root = Path(argv[0])
    if not root.is_dir():
        print(f"FAIL  image     no airootfs at {root}", file=sys.stderr)
        return 1
    # Refuse to pass by looking at an empty or wrong directory.
    if not (root / "etc").is_dir():
        print(f"FAIL  image     {root} has no etc/ — this is not an airootfs", file=sys.stderr)
        return 1

    r = Report()
    check_resolv(root, r)
    check_nsswitch(root, r)
    check_units(root, r)
    check_preset(root, r)

    for note in r.notes:
        print(note)
    if r.failures:
        for f in r.failures:
            print(f, file=sys.stderr)
        print(f"\n{len(r.failures)} DNS/mDNS fault(s) in the built image.", file=sys.stderr)
        return 1
    print("  image DNS check — all good")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
