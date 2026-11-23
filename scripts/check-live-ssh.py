#!/usr/bin/env python3
"""Refuse to build an image that would accept a password over SSH.

The live user is `nyx`, the password is `nyx`, and `nyx` is in `wheel`. That
is fine on an image with no listening sshd, and it is a root shell for anyone
on the network the moment one appears. nyxus-live-ssh.service deliberately
starts sshd so that an install can be driven remotely, and the ONLY thing that
makes that safe is the drop-in which turns password authentication off.

That is too much safety resting on one file that nothing enforces, so the four
things that have to remain true are asserted here:

  DROP-IN    If the live SSH unit is enabled, the drop-in exists and sets
             PasswordAuthentication no. Without it sshd falls back to its
             own defaults, where passwords are accepted.

  NO KEY     No authorised key is committed to the profile. The generic
             image is for strangers; a baked key is a standing login for
             whoever owns it (with passwordless sudo on the live user). A
             builder who wants remote installs passes NYXUS_LIVE_SSH_KEY at
             bake time, and the unit is conditioned on that file, so without
             it the unit is skipped and nothing listens.

  SECRETS    No authorized_keys file anywhere in the profile, and no private
             key anywhere in a shipped tree (profile, skel, systemd, bin,
             libexec, opt, quickshell, hypr).

  LIVE ONLY  sshd.service itself is not enabled in the profile. Calamares
             copies the whole airootfs onto the installed disk, so anything
             enabled here outlives the live image.

  CONDITION  The unit is conditioned on /run/archiso, which is what confines
             it to the live image even though it ships in the same tree.

Exit status is 1 if any check fails, so build-iso.sh can gate on it.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
AIROOTFS = REPO / "iso-builder/profile/airootfs"

UNIT = AIROOTFS / "etc/systemd/system/nyxus-live-ssh.service"
DROPIN = AIROOTFS / "etc/ssh/sshd_config.d/10-nyxus-live.conf"
KEYFILE = AIROOTFS / "etc/ssh/authorized_keys/nyx"
WANTS = AIROOTFS / "etc/systemd/system/multi-user.target.wants"
SHIPPED = [AIROOTFS] + [REPO / d for d in (
    "skel", "systemd", "bin", "libexec", "opt", "quickshell", "hypr",
    "installer", "polkit")]
PRIVATE_NAMES = {"id_rsa", "id_dsa", "id_ecdsa", "id_ed25519", "ssh_host_rsa_key",
                 "ssh_host_ecdsa_key", "ssh_host_ed25519_key"}
# Assembled so this file does not match its own pattern.
PRIVATE_MARK = re.compile(rb"-----BEGIN (?:[A-Z]+ )?" + b"PRIVATE KEY-----")


def directive(text: str, name: str) -> str | None:
    """Last effective value of an sshd directive, comments ignored.

    Read over the whole file rather than stopping at the first hit: a later
    line does not override an earlier one in sshd, but a reviewer scanning
    for the word would see both, and a check that stops early would pass an
    image whose only occurrence is inside a comment.
    """
    found = None
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(None, 1)
        if len(parts) == 2 and parts[0].lower() == name.lower():
            if found is None:
                found = parts[1].strip()
    return found


def main() -> int:
    failed = False

    def ok(msg: str) -> None:
        print(f"  ok    live-ssh   {msg}")

    def fail(msg: str) -> None:
        nonlocal failed
        failed = True
        print(f"  FAIL  live-ssh   {msg}")

    enabled = (WANTS / "nyxus-live-ssh.service").exists() if WANTS.is_dir() else False

    if not enabled:
        ok("the live SSH unit is not enabled, so nothing listens on the image")
        # Even disabled, a stray enabled sshd.service would still be fatal.
    else:
        if not UNIT.is_file():
            fail("nyxus-live-ssh.service is enabled but the unit file is missing")
            print("  live-ssh check — FAILED")
            return 1

        unit_text = UNIT.read_text()

        # DROP-IN — the thing the whole arrangement rests on.
        if not DROPIN.is_file():
            fail(
                "live SSH is enabled but the drop-in is missing: sshd would "
                "fall back to accepting the live password `nyx` from anyone"
            )
        else:
            text = DROPIN.read_text()
            pw = directive(text, "PasswordAuthentication")
            if pw is None or pw.lower() != "no":
                fail(
                    "live SSH is enabled but PasswordAuthentication is "
                    f"{pw or 'unset'} — `nyx`/`nyx` would be a network login"
                )
            else:
                ok("PasswordAuthentication is off, so the live password is not a credential")

            kbd = directive(text, "KbdInteractiveAuthentication")
            if kbd is not None and kbd.lower() == "no":
                ok("keyboard-interactive is off too, closing the other password path")
            else:
                fail(
                    "KbdInteractiveAuthentication is not disabled, which can "
                    "accept a password even with PasswordAuthentication no"
                )

            if (directive(text, "PermitRootLogin") or "").lower() not in ("no", "prohibit-password"):
                fail("PermitRootLogin is not restricted on an image with a known password")
            else:
                ok("root login over SSH is restricted")

        # KEY — must come from the builder at bake time, never the repo.
        if "ConditionFileNotEmpty=/etc/ssh/authorized_keys/nyx" not in unit_text:
            fail(
                "the live SSH unit is not conditioned on the key file, so an "
                "image baked without NYXUS_LIVE_SSH_KEY would show a failed unit"
            )
        else:
            ok("the unit is skipped unless a key was supplied at bake time")

        # CONDITION — what keeps it off installed machines.
        if "ConditionDirectoryNotEmpty=/run/archiso" not in unit_text:
            fail(
                "the live SSH unit is not conditioned on /run/archiso, so an "
                "installed machine would inherit a listening sshd"
            )
        else:
            ok("the unit is confined to the live image by /run/archiso")

    # LIVE ONLY — independent of whether our own unit is enabled.
    stray = [
        p for p in (AIROOTFS / "etc/systemd").rglob("*.wants/*")
        if p.name == "sshd.service"
    ] if (AIROOTFS / "etc/systemd").is_dir() else []
    if stray:
        fail(
            "sshd.service is enabled directly in the profile, so every "
            f"installed machine would listen too: {stray[0]}"
        )
    else:
        ok("sshd.service is not enabled in the profile, so installs do not inherit it")

    # NO KEY / SECRETS — independent of whether the unit is enabled.
    if KEYFILE.exists():
        fail(f"{KEYFILE.relative_to(REPO)} is committed: a personal key would open every live ISO")
    ak = [p for p in AIROOTFS.rglob("*")
          if p.is_file() and ("authorized_keys" in p.parts or p.name.startswith("authorized_keys"))]
    if ak:
        fail("authorized_keys file(s) in the profile: " + ", ".join(str(p.relative_to(REPO)) for p in ak))
    else:
        ok("no authorized_keys file is committed to the profile")
    priv = []
    for top in SHIPPED:
        if not top.exists():
            continue
        for p in top.rglob("*"):
            if not p.is_file() or p.is_symlink():
                continue
            if p.name in PRIVATE_NAMES:
                priv.append(p)
                continue
            try:
                if p.stat().st_size > 2_000_000:
                    continue
                head = p.read_bytes()
            except OSError:
                continue
            if PRIVATE_MARK.search(head):
                priv.append(p)
    if priv:
        fail("private key material in a shipped tree: " + ", ".join(str(p.relative_to(REPO)) for p in priv))
    else:
        ok("no private key material in any shipped tree")

    print("  live-ssh check — %s" % ("FAILED" if failed else "all good"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
