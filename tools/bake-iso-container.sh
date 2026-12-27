#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════
# bake-iso-container.sh — build the ISO in a throwaway Arch container
#
# WHY THIS EXISTS
#   build-iso.sh needs archiso, and archiso needs root. Installing
#   archiso onto the daily-driver machine to bake an image is a
#   permanent change made for a temporary reason, and the bake then
#   inherits whatever else that machine happens to have -- which is the
#   exact failure this whole audit has been chasing: the build working
#   because of something only the baker's disk provides.
#
#   A container has none of that. It starts from stock Arch every time,
#   so anything the ISO needs must be declared, not inherited.
#
#   Rootless podman gets surprisingly far -- loop devices, tmpfs mounts,
#   the whole staging phase, every guard, and mkarchiso itself -- but it
#   cannot bind-mount /dev into the install root, which pacstrap needs.
#   So this runs under `sudo podman`. The container is still disposable;
#   only the container's root is real.
#
# USAGE
#   sudo tools/bake-iso-container.sh
#
#   Output lands in iso-builder/out/ owned by root; the script hands it
#   back to the invoking user at the end.
#
# © 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
# ════════════════════════════════════════════════════════════════════
set -euo pipefail

REPO_ROOT="$(cd "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="docker.io/library/archlinux:latest"

# The build-host packages. These are NOT the ISO's package list -- that
# lives in profile/packages.x86_64. These are only what build-iso.sh and
# mkarchiso themselves shell out to:
#   archiso        mkarchiso
#   rsync          the staging copies
#   git            the commit stamp baked into the image
#   python/gobject scripts/check-gtk-css.py imports gi to parse the
#                  stylesheets; without it every sheet reports a parse
#                  error that is really a missing import
#   jq             the helper scripts
#   imagemagick    boot art
HOST_PKGS="archiso git rsync python python-gobject gtk3 gtk4 jq imagemagick"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "bake-iso-container: needs root for the chroot mount." >&2
    echo "  run:  sudo $0" >&2
    exit 1
fi

if ! command -v podman >/dev/null 2>&1; then
    echo "bake-iso-container: podman is not installed." >&2
    exit 1
fi

# Who to hand the ISO back to. SUDO_UID is set by sudo; fall back to the
# repo's owner so a direct root run still produces a usable file.
OWNER_UID="${SUDO_UID:-$(stat -c %u "${REPO_ROOT}")}"
OWNER_GID="${SUDO_GID:-$(stat -c %g "${REPO_ROOT}")}"

# What iso-builder/bake-refuse.sh cannot see from inside: the account behind this bake (the container has no such user),
# this machine's host name (the container has its own), and the private list in that account's home. Without the account
# the build stops, because a guard that looks for nothing passes everything.
BAKER="${SUDO_USER:-$(stat -c %U "${REPO_ROOT}")}"
guard=(--env "SUDO_USER=${BAKER}" --env "NYX_BAKE_HOST=$(cat /proc/sys/kernel/hostname)")
if [[ -n "${NYX_PERSONAL_WORDS:-}" ]]; then guard+=(--env "NYX_PERSONAL_WORDS=${NYX_PERSONAL_WORDS}"); fi
_list="${NYX_BAKE_REFUSE_FILE:-}"
if [[ -n "${_list}" && ! -r "${_list}" ]]; then
    echo "bake-iso-container: NYX_BAKE_REFUSE_FILE names ${_list}, which cannot be read." >&2
    exit 1
fi
if [[ -z "${_list}" ]]; then
    _home="$(getent passwd "${BAKER}" | cut -d: -f6 || true)"
    if [[ -n "${_home}" && -r "${_home}/.config/nyxus/bake-refuse.list" ]]; then _list="${_home}/.config/nyxus/bake-refuse.list"; fi
fi
if [[ -n "${_list}" ]]; then
    guard+=(-v "$(realpath -- "${_list}"):/bake-refuse.list:ro" --env NYX_BAKE_REFUSE_FILE=/bake-refuse.list)
fi

mkdir -p "${REPO_ROOT}/iso-builder/out"

runner="$(mktemp)"
trap 'rm -f "${runner}"' EXIT
cat > "${runner}" <<EOS
set -e
echo "bake: installing build-host packages"
pacman -Sy --noconfirm --needed ${HOST_PKGS} >/dev/null
git config --global --add safe.directory /repo || true
cd /repo
export WORKDIR=/tmp/suxyn-iso
exec bash iso-builder/build-iso.sh
EOS
chmod 0644 "${runner}"

echo "bake-iso-container: starting ${IMAGE}"
podman run --rm --privileged \
    -v "${REPO_ROOT}:/repo" \
    -v "${runner}:/bake.sh:ro" \
    "${guard[@]}" \
    "${IMAGE}" bash /bake.sh

# mkarchiso writes as the container's root, which is this machine's root.
# Give the result back so the ISO can be copied to a stick without sudo.
if [[ -d "${REPO_ROOT}/iso-builder/out" ]]; then
    chown -R "${OWNER_UID}:${OWNER_GID}" "${REPO_ROOT}/iso-builder/out"
fi

echo "bake-iso-container: done"
ls -lh "${REPO_ROOT}/iso-builder/out" 2>/dev/null || true
