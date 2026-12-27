#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# unblock-iso-vm.sh — the three root-only things an agent cannot do for you
#
# WHY THIS FILE EXISTS
#
# sudo caches its credential per-terminal (tty_tickets is on by default, and
# nothing here changes that). An agent shell is not a tty, so `sudo -v` typed
# in your terminal can never reach it. Rather than passing a password around,
# you run this once and it leaves behind everything the agent was missing.
#
# It does three things and nothing else:
#
#   1. Copies /etc/polkit-1/rules.d into a readable snapshot. That directory
#      is 0750 root:polkitd, so an unprivileged reader gets "Permission
#      denied" and — this is the trap — an `ls | grep nyxus` returns nothing
#      and LOOKS like a clean result. It is not. It is a false negative.
#      com.nyxus.install.policy defaults to auth_admin, and whether the live
#      Install button prompts for a password depends entirely on the rule
#      49-nyxus-calamares.rules. Until it is read, that is unknown.
#
#   2. Installs the ISO/VM toolchain, which is entirely absent: archiso
#      (mkarchiso), qemu, and the OVMF firmware needed to boot the image the
#      way real hardware will.
#
#   3. Prints the two commands to bake and boot, which must run as root.
#
# It installs no Nyxus files, changes no configuration, and touches nothing
# in ~/.config. Read it before you run it — that is the point of it being a
# file instead of a paste.
# ─────────────────────────────────────────────────────────────────────────────
set -uo pipefail

REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
OUT="${REPO}/.polkit-rules-snapshot"

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    echo "This needs root. Re-running under sudo…" >&2
    exec sudo -- "$0" "$@"
fi

# Whoever invoked us, so the snapshot is not left owned by root.
_user="${SUDO_USER:-$(id -un)}"

echo
echo "── 1. polkit rules snapshot ───────────────────────────────────────────"
install -d -o "${_user}" -g "${_user}" "${OUT}"
if [[ -d /etc/polkit-1/rules.d ]]; then
    cp -a /etc/polkit-1/rules.d/. "${OUT}/" 2>/dev/null || true
    chown -R "${_user}:${_user}" "${OUT}"
    chmod -R u+rw "${OUT}"
    _n=$(find "${OUT}" -maxdepth 1 -type f | wc -l)
    echo "   copied ${_n} rule file(s) to ${OUT}"
    _nx=$(find "${OUT}" -maxdepth 1 -type f -name '*nyxus*' -o -maxdepth 1 -type f -name '*calamares*' 2>/dev/null | wc -l)
    if [[ "${_nx}" -gt 0 ]]; then
        echo "   of those, ${_nx} are nyxus/calamares rules:"
        find "${OUT}" -maxdepth 1 -type f \( -name '*nyxus*' -o -name '*calamares*' \) -printf '     %f\n'
    else
        echo "   NO nyxus or calamares rule exists. That is now a real result,"
        echo "   not a permission error — com.nyxus.install stays auth_admin,"
        echo "   so the live Install button WILL prompt for a password."
    fi
else
    echo "   /etc/polkit-1/rules.d does not exist"
fi

echo
echo "── 2. ISO + VM toolchain ──────────────────────────────────────────────"
_want=(archiso qemu-desktop edk2-ovmf)
_missing=()
for p in "${_want[@]}"; do
    pacman -Qq "${p}" >/dev/null 2>&1 || _missing+=("${p}")
done
if [[ "${#_missing[@]}" -eq 0 ]]; then
    echo "   already installed: ${_want[*]}"
else
    echo "   installing: ${_missing[*]}"
    pacman -S --needed --noconfirm "${_missing[@]}" || {
        echo "   pacman failed — nothing else in this script depends on it" >&2
    }
fi

echo
echo "── 3. what to run next ────────────────────────────────────────────────"
echo "   Bake the image (root, 15-40 min, needs ~20 GB free):"
echo "     sudo ${REPO}/iso-builder/build-iso.sh"
echo

# The firmware path is FOUND, not assumed. edk2-ovmf has moved its files
# more than once (OVMF_CODE.fd, OVMF_CODE.4m.fd, /usr/share/ovmf/x64/…),
# so printing a hardcoded path is how you hand someone a command that
# fails on a detail that has nothing to do with their actual problem.
_ovmf=""
for _c in /usr/share/edk2/x64/OVMF_CODE.4m.fd \
          /usr/share/edk2/x64/OVMF_CODE.fd \
          /usr/share/edk2-ovmf/x64/OVMF_CODE.fd \
          /usr/share/ovmf/x64/OVMF_CODE.fd; do
    [[ -f "${_c}" ]] && { _ovmf="${_c}"; break; }
done
if [[ -z "${_ovmf}" ]]; then
    _ovmf="$(find /usr/share -name 'OVMF_CODE*.fd' 2>/dev/null | head -1)"
fi

echo "   Then boot it UEFI, which is how it will actually be used:"
if [[ -n "${_ovmf}" ]]; then
    echo "     qemu-system-x86_64 -enable-kvm -m 4096 -smp 4 \\"
    echo "       -drive if=pflash,format=raw,readonly=on,file=${_ovmf} \\"
    echo "       -cdrom <the .iso that build-iso.sh printed> -boot d"
else
    echo "     (OVMF firmware not found even after install — check 'pacman -Ql edk2-ovmf'"
    echo "      for the OVMF_CODE*.fd path and pass it as the pflash drive.)"
fi
echo
echo "   It is worth booting BIOS as well, because this ISO supports it:"
echo "     qemu-system-x86_64 -enable-kvm -m 4096 -smp 4 -cdrom <the .iso> -boot d"
echo
echo "   The thing to watch for is the Install button. Click it and see"
echo "   whether Calamares opens, opens after a password prompt, or does"
echo "   nothing at all. All three are informative; the third is the bug"
echo "   this repo has been carrying since 2026-08-08."
echo
