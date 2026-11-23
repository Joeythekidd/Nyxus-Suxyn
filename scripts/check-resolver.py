#!/usr/bin/env python3
"""Check that the image's name-resolution stack is internally consistent.

This exists because of a bug that was invisible for as long as nobody booted
the image and typed a hostname. The profile shipped `/etc/resolv.conf` as a
symlink to `/run/systemd/resolve/stub-resolv.conf` -- the correct modern
arrangement, and obviously deliberate to anyone reading it -- while nothing in
the profile ever enabled `systemd-resolved`. archiso does not run
`systemctl preset-all`, and Arch's default preset is `disable *`, so the
service never started, the target of that symlink never existed, and the live
image had no working DNS. The configuration looked more correct than a working
one would have.

Two further halves of the same stack can drift apart the same way, so all
three are asserted here:

  RESOLV    /etc/resolv.conf may only point into /run/systemd/resolve if
            systemd-resolved is actually enabled.

  NSS       If the image ships nss-mdns and enables avahi-daemon, the hosts
            line must list an mdns module -- otherwise the machine announces
            itself on the network and cannot resolve anybody else, which is
            the half-wired state this check was written for.

  NO GHOST  The hosts line may not name `resolve` unless systemd-resolved is
            enabled. Naming a resolver that never runs is the original bug
            wearing a different hat.

Exit status is 1 if any check fails, so build-iso.sh can gate on it.
"""

from __future__ import annotations

import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
PROFILE = REPO / "iso-builder/profile"
AIROOTFS = PROFILE / "airootfs"


def rel(p: Path) -> str:
    try:
        return str(p.relative_to(REPO))
    except ValueError:
        return str(p)


def resolved_enabled() -> bool:
    """True only if some .wants directory actually enables systemd-resolved.

    Counted over the whole tree rather than sampled: a unit enabled under an
    unexpected target still starts, and concluding from the first directory
    looked in is how the original bug survived.
    """
    systemd = AIROOTFS / "etc/systemd"
    if not systemd.is_dir():
        return False
    return any(
        p.name.startswith("systemd-resolved")
        for p in systemd.rglob("*.wants/*")
    )


def hosts_line() -> str | None:
    nss = AIROOTFS / "etc/nsswitch.conf"
    if not nss.is_file():
        return None
    for raw in nss.read_text().splitlines():
        line = raw.strip()
        if line.startswith("hosts:"):
            return line
    return None


def main() -> int:
    failed = False

    def ok(msg: str) -> None:
        print(f"  ok    resolver   {msg}")

    def fail(msg: str) -> None:
        nonlocal failed
        failed = True
        print(f"  FAIL  resolver   {msg}")

    if not AIROOTFS.is_dir():
        print(f"  FAIL  resolver   no airootfs at {rel(AIROOTFS)}")
        return 1

    have_resolved = resolved_enabled()

    # RESOLV — the symlink that started this.
    rc = AIROOTFS / "etc/resolv.conf"
    if rc.is_symlink():
        target = str(rc.readlink())
        if "systemd/resolve" in target and not have_resolved:
            fail(
                f"/etc/resolv.conf -> {target} but systemd-resolved is not "
                "enabled, so that target never exists and the image has no DNS"
            )
        else:
            ok(f"/etc/resolv.conf -> {target} is backed by an enabled service")
    elif rc.exists():
        ok("/etc/resolv.conf ships as a real file")
    else:
        ok("/etc/resolv.conf is absent, so NetworkManager writes it at runtime")

    # NSS — announcing without resolving.
    pkgs = PROFILE / "packages.x86_64"
    pkg_text = pkgs.read_text() if pkgs.is_file() else ""
    ships_mdns = any(
        line.strip() == "nss-mdns" for line in pkg_text.splitlines()
    )
    avahi_on = any(
        p.name.startswith("avahi-daemon")
        for p in (AIROOTFS / "etc/systemd").rglob("*.wants/*")
    ) if (AIROOTFS / "etc/systemd").is_dir() else False

    hosts = hosts_line()
    if ships_mdns and avahi_on:
        if hosts is None:
            fail(
                "nss-mdns ships and avahi-daemon is enabled, but the profile "
                "has no nsswitch.conf, so .local names cannot be resolved"
            )
        elif "mdns" not in hosts:
            fail(
                "avahi announces this machine but the hosts line has no mdns "
                f"module, so it cannot resolve anyone else: {hosts}"
            )
        else:
            ok("mdns is on the hosts line, so .local resolves both ways")
    elif hosts is not None and "mdns" in hosts:
        fail(
            "the hosts line names an mdns module but the image does not both "
            "ship nss-mdns and enable avahi-daemon"
        )

    # NO GHOST — a resolver named but never running.
    if hosts and "resolve" in hosts.split() and not have_resolved:
        fail(
            "the hosts line names `resolve` but systemd-resolved is not "
            "enabled on this image"
        )
    elif hosts:
        ok("the hosts line names no resolver that is not running")

    print("  resolver check — %s" % ("FAILED" if failed else "all good"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
