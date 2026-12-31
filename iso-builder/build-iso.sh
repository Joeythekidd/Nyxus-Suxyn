#!/usr/bin/env bash
# ============================================================================
# Nyxus Suxyn ISO baker
#
# This image is for ANYONE — different systems, different hardware.
# The machine that runs this script is only the build host.
# Do NOT copy Nyxus-Core. Do NOT clone this Alienware into the squashfs.
#
# HARD RULES (live stick):
#   - Stock Arch `linux` + full `linux-firmware` (do not strip
#     intel/nvidia/amd/atheros/realtek).
#   - Live initramfs MODULES: common GPU set
#       (i915 amdgpu nvidia nvidia_modeset nvidia_drm)
#     OR empty without autodetect. NEVER this laptop's
#     /etc/mkinitcpio.conf.d/20-nyxus-hardware.conf
#     (amdgpu nvidia … from the baker's PCI bus).
#   - Hyprland: `monitor = , preferred, auto, 1`, and nyxus-first-scale
#     for a readable size on a dense screen (T-0137).
#     NEVER `eDP-1, 1920x1200@165`. That 165 Hz line stays on the owner's
#     laptop locally, not in the ISO tree.
#   - GPU env (LIBVA, __GLX_VENDOR) is detected per machine. Not NVIDIA-only.
#   - Live user is `nyx`. Calamares creates the real user.
#     NEVER bake the baker's account, this hostname, Wi-Fi secrets, the
#     baker's weather location, or personal Brain/notes.
#   - Do NOT localmodconfig / strip kernel modules.
#
# INSTALLED system:
#   - nyxus-hwdetect writes MODULES from THAT machine's PCI bus
#   - first boot runs /etc/nyxus-firstboot.d/03-hardware-initramfs.sh
#   - nyxus-hwcaps drives Settings ▸ Hardware (hide fans if none)
#   - Shell from this repo (quickshell/hypr) with generic monitors
# ============================================================================
set -euo pipefail
# die/log first: the git stamp below logs a warning on a tree with no .git, and
# used to hit `log: command not found` there (set -e) before these were defined.
die() { printf 'build-iso: %s\n' "$*" >&2; exit 1; }
log() { printf 'build-iso: %s\n' "$*"; }

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
PROFILE_SRC="${SCRIPT_DIR}/profile"
BRANDING_SRC="${REPO_ROOT}/installer/calamares/branding/nyxus"
OUTDIR="${NYXUS_OUTDIR:-${SCRIPT_DIR}/out}"
# ── WHERE THE BUILD ACTUALLY HAPPENS ────────────────────────────────────
# This defaulted to /tmp/suxyn-iso. On Arch /tmp is tmpfs -- RAM -- sized at
# half of physical memory. mkarchiso unpacks the entire airootfs here, which
# is tens of gigabytes, so the build was writing the image into memory and
# calling it a disk. That is what took the MSI down mid-pacstrap (it read as
# a mysterious OOM) and what aborted the local bake with "Write failed"
# extracting lib32-nvidia-utils once tmpfs hit 100%.
#
# /var/tmp is the correct home for large, long-lived intermediate data --
# it is disk-backed and, unlike /tmp, is not cleared on reboot.
WORKDIR="${WORKDIR:-/var/tmp/suxyn-iso}"
STAGE="${WORKDIR}/profile"

# ── THE VERSION STAMP ───────────────────────────────────────────────────
# This was a bare `date`, so two builds of the same commit produced two
# differently named ISOs and neither name tied back to a tree state.
# SOURCE_DATE_EPOCH is the cross-distro convention for exactly this. When
# it is not set we derive it from the HEAD commit date rather than the wall
# clock, so the same commit stamps the same way on any machine on any day.
#
# This does NOT make mkarchiso bit-for-bit reproducible, and saying it did
# would be the dishonest version of this change. It pins what the build
# controls; the .buildinfo written beside the ISO records the rest, and
# docs/ISO.md states the limit plainly.
if [[ -z "${SOURCE_DATE_EPOCH:-}" ]] && git -C "${REPO_ROOT}" -c safe.directory="${REPO_ROOT}" rev-parse HEAD >/dev/null 2>&1; then
    SOURCE_DATE_EPOCH="$(git -C "${REPO_ROOT}" -c safe.directory="${REPO_ROOT}" log -1 --pretty=%ct 2>/dev/null || true)"
fi
if [[ -n "${SOURCE_DATE_EPOCH:-}" ]]; then
    export SOURCE_DATE_EPOCH
    ISO_DATE="$(date -u -d "@${SOURCE_DATE_EPOCH}" +%Y.%m.%d)"
    BUILD_TIME="$(date -u -d "@${SOURCE_DATE_EPOCH}" +'%Y-%m-%d %H:%M:%S UTC')"
else
    ISO_DATE="$(date -u +%Y.%m.%d)"
    BUILD_TIME="$(date -u +'%Y-%m-%d %H:%M:%S UTC')"
fi
GIT_COMMIT="unknown"
GIT_BRANCH="unknown"
GIT_DIRTY="unknown"
# The bake runs as root over a checkout owned by the build user, and git
# refuses that as "dubious ownership". Under sudo it still worked, because
# sudo keeps HOME and git found root's config; under a systemd unit HOME is
# empty, git reads no config at all, and the check fires. The failure was
# swallowed and the ISO was stamped commit=unknown — an ISO that cannot be
# traced back to the source that produced it, saying nothing about it.
#
# safe.directory is passed explicitly so ownership is not the deciding
# factor. Reading a commit is not a privileged operation.
if [[ -e "${REPO_ROOT}/.git" ]]; then
    if git -C "${REPO_ROOT}" -c safe.directory="${REPO_ROOT}" rev-parse --short HEAD >/dev/null 2>&1; then
        GIT_COMMIT="$(git -C "${REPO_ROOT}" -c safe.directory="${REPO_ROOT}" rev-parse --short HEAD)"
        GIT_BRANCH="$(git -C "${REPO_ROOT}" -c safe.directory="${REPO_ROOT}" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
        # Whether the SOURCE matched that commit, read now, before the bake runs anything in the tree (T-0008).
        # It was read at the very end, as `git diff --quiet` without safe.directory: staged changes did not count
        # (the record called such a tree clean), and when git refused the tree's owner it said YES with the reason
        # thrown away. Against HEAD, staged or not; if git cannot tell, the record says so instead of guessing.
        if git -C "${REPO_ROOT}" -c safe.directory="${REPO_ROOT}" diff --quiet HEAD --; then
            GIT_DIRTY=no
        else
            case $? in 1) GIT_DIRTY=YES ;; *) GIT_DIRTY=unknown; log "WARNING: git could not say whether the tree matches ${GIT_COMMIT}" ;; esac
        fi
    else
        # There is a repository here and we still cannot read it. That is a
        # fault worth stopping for: an unidentifiable release ISO is worse
        # than no ISO, because it looks finished.
        die "there is a git repository at ${REPO_ROOT} but its HEAD cannot be read, so the ISO could not be stamped with the commit that built it.
  git said: $(git -C "${REPO_ROOT}" rev-parse --short HEAD 2>&1 | head -1)"
    fi
else
    log "WARNING: no git repository at ${REPO_ROOT} — this ISO will not be traceable to a commit"
fi

# `pacman -Q x | awk '{print $2}' || echo unknown` does NOT fall back: awk
# exits 0 on empty input, so a missing package yields an empty field rather
# than the word it was supposed to yield. A build record with a blank where
# a version belongs is worse than one that admits it does not know.
pkgver() { local v; v="$(pacman -Q "$1" 2>/dev/null | awk '{print $2}')"; printf '%s' "${v:-unknown}"; }

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    cat <<EOF
Bake nyxus-suxyn-${ISO_DATE}-x86_64.iso (label NYXUS_SUXYN).

  sudo ${SCRIPT_DIR}/build-iso.sh

Needs archiso on the host:
  sudo pacman -S archiso

Work dir : ${WORKDIR}
Output   : ${OUTDIR}
Profile  : ${PROFILE_SRC}

This stick is for unknown PCs. The baker's laptop is not the target.
Do not upload the ISO to GitHub (release cap 2 GB; this image is ~8 GB).
EOF
    exit 0
fi

# Refuse to run from a Core tree.
if [[ "${REPO_ROOT}" == *Nyxus-Core* ]] || [[ -d "${REPO_ROOT}/../Nyxus-Core/iso-builder" && "${SCRIPT_DIR}" == *Nyxus-Core* ]]; then
    die "this is the Suxyn baker — do not copy or run Nyxus-Core's builder"
fi

# ── THE SHIP DRIFT GATE (runs FIRST; ship audit B-1, 2026-12-11) ─────────
# The image ships whatever quickshell/, bin/ and libexec/ hold right now.
# The shell is built live-first and harvested by hand, and the build tree
# once fell ~300 files behind the running desktop without anything noticing:
# on the baker's machine every missing piece still resolves from
# ~/.config/quickshell, ~/.local/bin or /usr/local/libexec. This gate reads
# only the tree and refuses the bake if any QML type, qmldir entry, helper
# file or nyxus-* program the shell names is not in it. It needs no root and
# no archiso, so it runs before anything is staged:
#   python3 -I scripts/check-ship-drift.py        (same check, by hand)
_drift_gate="${REPO_ROOT}/scripts/check-ship-drift.py"
[[ -f "${_drift_gate}" ]] || die "scripts/check-ship-drift.py is missing — refusing to bake without the drift gate"
if ! _drift_out=$(python3 -I "${_drift_gate}" --root "${REPO_ROOT}" 2>&1); then
    printf '%s\n' "${_drift_out}" >&2
    die "ship drift gate: the shell names files/programs that are not in this tree (see above)"
fi
log "${_drift_out}"

if ! command -v mkarchiso >/dev/null 2>&1; then
    cat >&2 <<EOF
build-iso: mkarchiso is not installed.

Install the baker, then re-run this script as root:

  sudo pacman -S archiso
  sudo ${SCRIPT_DIR}/build-iso.sh
EOF
    exit 1
fi

if [[ "$(id -u)" -ne 0 ]]; then
    if command -v sudo >/dev/null 2>&1; then
        log "re-executing as root via sudo"
        exec sudo --preserve-env=WORKDIR,SOURCE_DATE_EPOCH,NYXUS_LIVE_SSH_KEY,NYXUS_CHANNEL,NYXUS_CHANNEL_SERVER,NYXUS_SIGN_KEY,NYXUS_OVERLAY,NYXUS_OUTDIR,NYXUS_ALLOW_QT_PATCH_MISMATCH -- "$0" "$@"
    fi
    die "must run as root (or with sudo)"
fi

[[ -d "${PROFILE_SRC}" ]] || die "missing profile: ${PROFILE_SRC}"
[[ -f "${PROFILE_SRC}/profiledef.sh" ]] || die "missing ${PROFILE_SRC}/profiledef.sh"
[[ -e "${PROFILE_SRC}/packages.x86_64" ]] || die "missing ${PROFILE_SRC}/packages.x86_64"
[[ -d "${BRANDING_SRC}" ]] || die "missing Calamares branding: ${BRANDING_SRC}"

mkdir -p "${OUTDIR}"
rm -rf "${WORKDIR}"
mkdir -p "${STAGE}"

# ── THE WORK DIR MUST BE REAL DISK ──────────────────────────────────────
# Checked after the directory exists so we measure the filesystem that will
# actually receive the airootfs, not whatever a parent path resolves to.
#
# Two separate builds died here before this guard existed, and neither
# failure named its own cause: on the MSI the kernel OOM-killed the session
# (tmpfs pages are charged as memory), and locally pacman reported "Write
# failed" on a random package as tmpfs hit 100%. Both looked like a memory
# bug. Both were a build writing an ISO into RAM.
_work_fstype="$(findmnt -no FSTYPE --target "${WORKDIR}")"
if [[ "${_work_fstype}" == "tmpfs" || "${_work_fstype}" == "ramfs" ]]; then
    die "work dir ${WORKDIR} is on ${_work_fstype} (RAM, not disk).
     mkarchiso unpacks the whole airootfs there and would consume memory
     until this machine dies. Point WORKDIR at a disk-backed path, e.g.
       WORKDIR=/var/tmp/suxyn-iso sudo ${BASH_SOURCE[0]}"
fi

# 30 GB is not a guess: the airootfs plus the squashfs built from it plus
# the ISO assembled from that all live here at once.
_work_free_gb=$(( $(stat -f -c '%a' "${WORKDIR}") * $(stat -f -c '%S' "${WORKDIR}") / 1024 / 1024 / 1024 ))
if (( _work_free_gb < 30 )); then
    die "work dir ${WORKDIR} has only ${_work_free_gb}GB free; the build needs ~30GB"
fi
log "work dir ${WORKDIR} — ${_work_fstype}, ${_work_free_gb}GB free"

# Stage a writeable copy so bake stamps never dirty the git profile.
rsync -a --delete \
    --exclude '.git/' \
    --exclude 'packages.x86_64' \
    "${PROFILE_SRC}/" "${STAGE}/"
cp --dereference --remove-destination \
    "${PROFILE_SRC}/packages.x86_64" "${STAGE}/packages.x86_64"

# ONE package list. iso-builder/packages.x86_64 is the source; the profile
# entry is a symlink to it, so check-deps.py, the .buildinfo digest and
# pacstrap all read the same file. Two copies drifted apart before
# (wireless-regdb, keyd and glib2 were in one and not the one baked).
if [[ ! -L "${PROFILE_SRC}/packages.x86_64" ]] \
   || [[ "$(readlink -f "${PROFILE_SRC}/packages.x86_64")" != "$(readlink -f "${SCRIPT_DIR}/packages.x86_64")" ]]; then
    die "profile/packages.x86_64 must be a symlink to ../packages.x86_64 (one package list)"
fi
# Required package names must survive the copy.
for pkg in linux linux-firmware mkinitcpio mkinitcpio-archiso grub calamares \
           wireless-regdb glib2 zram-generator; do
    grep -qx "${pkg}" "${STAGE}/packages.x86_64" \
        || die "packages.x86_64 is missing required package: ${pkg}"
done
for banned in kage-ryu steam qemu virt-manager vscode code; do
    if grep -qx "${banned}" "${STAGE}/packages.x86_64"; then
        die "packages.x86_64 must not list ${banned}"
    fi
done
# Full firmware — never a stripped subset.
if grep -E '^linux-firmware-(amdgpu|intel|nvidia)$' "${STAGE}/packages.x86_64" \
    && ! grep -qx 'linux-firmware' "${STAGE}/packages.x86_64"; then
    die "do not ship a stripped linux-firmware subset without the meta package"
fi

# Calamares branding from THIS repo (not Core, not the baker's /etc).
install -d "${STAGE}/airootfs/etc/calamares/branding/nyxus"
rsync -a --delete \
    --exclude 'README.md' \
    "${BRANDING_SRC}/" \
    "${STAGE}/airootfs/etc/calamares/branding/nyxus/"

BRANDING_DESC="${STAGE}/airootfs/etc/calamares/branding/nyxus/branding.desc"
[[ -f "${BRANDING_DESC}" ]] || die "branding.desc missing after copy"
sed -i \
    -e "s/^    version:.*/    version:             \"Nyxus Suxyn · ${ISO_DATE}\"/" \
    -e "s/^    shortVersion:.*/    shortVersion:        \"${ISO_DATE}\"/" \
    -e "s/^    versionedName:.*/    versionedName:       \"Nyxus Suxyn · ${ISO_DATE}\"/" \
    "${BRANDING_DESC}"
if grep -E '^    (version|shortVersion|versionedName):' "${BRANDING_DESC}" | grep -vq "${ISO_DATE}"; then
    die "branding.desc version strings still have a stale date after substitution"
fi

# Hardware helpers come from THIS REPO only (repo/bin, else the profile
# seed). This used to prefer the build machine's /usr/local/bin,
# /usr/local/sbin/nyxus-firstboot and /etc/nyxus-firstboot.d copies, so the
# ISO carried whatever happened to be installed on the baker, unreviewed.
# NEVER read /usr/local or /etc of the build host here, and NEVER copy
# /etc/mkinitcpio.conf.d/20-nyxus-hardware.conf from the baker.
install -d "${STAGE}/airootfs/usr/local/bin" "${STAGE}/airootfs/usr/local/sbin"
install -d "${STAGE}/airootfs/etc/nyxus-firstboot.d"
for bin in nyxus-hwdetect nyxus-hwsetup nyxus-hwcaps nyxus-gpu-probe; do
    if [[ -f "${REPO_ROOT}/bin/${bin}" ]]; then
        install -m755 "${REPO_ROOT}/bin/${bin}" "${STAGE}/airootfs/usr/local/bin/${bin}"
        log "staged repo bin/${bin}"
    elif [[ -x "${STAGE}/airootfs/usr/local/bin/${bin}" ]]; then
        log "using profile copy of ${bin}"
    else
        die "${bin} missing from repo/bin and the profile — install-time hardware detection will not work"
    fi
done
[[ -x "${STAGE}/airootfs/usr/local/sbin/nyxus-firstboot" ]] \
    || die "missing profile usr/local/sbin/nyxus-firstboot"
[[ -x "${STAGE}/airootfs/etc/nyxus-firstboot.d/03-hardware-initramfs.sh" ]] \
    || die "missing 03-hardware-initramfs.sh"
# repo/bin is staged wholesale below and overwrites any same-named profile
# copy, so a profile copy that differs is dead code that reads as the truth.
for _pbin in "${PROFILE_SRC}/airootfs/usr/local/bin"/*; do
    [[ -f "${_pbin}" && -f "${REPO_ROOT}/bin/$(basename "${_pbin}")" ]] || continue
    cmp -s "${_pbin}" "${REPO_ROOT}/bin/$(basename "${_pbin}")" \
        || die "profile usr/local/bin/$(basename "${_pbin}") differs from repo/bin (repo/bin wins at bake time) — sync them"
done


# ══ THE TOOLING ════════════════════════════════════════════ TRK-4131 ══
#
# Same audit finding as tools/apply-shell.sh. This script used to copy
# binaries out of the BAKER'S /usr/local/bin — and only three of them by
# name. Everything else the shell calls was inherited from whatever
# happened to be installed on the machine doing the bake. That is not a
# build; that is a photograph of one laptop.
#
# repo/bin is now the source of truth and it is staged wholesale, so the
# ISO carries the same tools the repo does, on any machine.
if [[ -d "${REPO_ROOT}/bin" ]]; then
    install -d "${STAGE}/airootfs/usr/local/bin"
    # Regular files only. A bare glob hands install any directory that
    # happens to sit under repo/bin, install refuses it with "omitting
    # directory", and set -e takes the whole bake down. __pycache__
    # appears there the moment anything imports a repo script, so this
    # was a bake that broke on a side effect of running the tools.
    while IFS= read -r -d '' _tool; do
        install -m755 "${_tool}" "${STAGE}/airootfs/usr/local/bin/"
    done < <(find "${REPO_ROOT}/bin" -maxdepth 1 -type f -print0)
    log "staged $(find "${REPO_ROOT}/bin" -maxdepth 1 -type f | wc -l) tools from repo/bin"
else
    die "repo/bin is missing — the shell's tooling would not ship"
fi

# ══ THE APP DESKTOP ENTRIES ════════════════════════════════════════════
#
# The image shipped no nyxus-*.desktop at all: the owner's live in
# ~/.local/share/applications with /home/<user> Exec paths and were never in
# the repo. On a fresh install folders opened ranger, PDFs and photos opened
# Chromium and text opened Helix, while Settings ▸ Apps & defaults said
# "Folders open Files" (VM install test, 2026-11-20). repo/applications holds
# generic entries; etc/xdg/mimeapps.list in the profile makes them default.
# Gate: no home path, and every Exec command is staged on the image.
if [[ -d "${REPO_ROOT}/applications" ]]; then
    install -d "${STAGE}/airootfs/usr/share/applications"
    for _de in "${REPO_ROOT}"/applications/*.desktop; do
        grep -qE '/home/' "${_de}" && die "$(basename "${_de}") contains a home path"
        _cmd="$(sed -n 's/^Exec=\([^ ]*\).*/\1/p' "${_de}" | head -1)"
        [[ -x "${STAGE}/airootfs/usr/local/bin/${_cmd}" ]] \
            || die "$(basename "${_de}") runs ${_cmd}, which is not staged in /usr/local/bin"
        install -m644 "${_de}" "${STAGE}/airootfs/usr/share/applications/"
    done
    log "staged $(ls "${REPO_ROOT}"/applications/*.desktop | wc -l) app desktop entries from repo/applications"
else
    die "repo/applications is missing — Files, Notes, Viewer and Reader would not be default apps"
fi

# ══ THE PRIVILEGED HELPERS ═════════════════════════════════════════════
#
# Same finding again, one directory over. Six helpers live at
# /usr/local/libexec and do the things the desktop is not allowed to do
# itself: authenticate at the greeter, install a package for the Store,
# run an update, take a pre-update snapshot, set the system sound
# default, apply the welcome screen's security toggles.
#
# Nothing staged them. They existed on the baker's disk, so every bake
# quietly inherited them and no test ever noticed. On a fresh install
# built anywhere else the Store could not install, updates could not
# run, and the Quickshell greeter had no way to check a password.
#
# They are root-owned and world-readable by design — they are the
# privilege boundary, so they must be auditable. They are now in
# repo/libexec and staged from there, like everything else.
if [[ -d "${REPO_ROOT}/libexec" ]]; then
    install -d "${STAGE}/airootfs/usr/local/libexec"
    # Same glob hazard as repo/bin above.
    while IFS= read -r -d '' _helper; do
        install -m755 "${_helper}" "${STAGE}/airootfs/usr/local/libexec/"
    done < <(find "${REPO_ROOT}/libexec" -maxdepth 1 -type f -print0)
    log "staged $(find "${REPO_ROOT}/libexec" -maxdepth 1 -type f | wc -l) privileged helpers from repo/libexec"
else
    die "repo/libexec is missing — the greeter could not authenticate and the Store could not install"
fi

# ══ THE GUARD AGAINST A CUT-OFF KERNEL UPDATE ══════════════════════════
#
# nyxus-kernel-guard is one of the helpers above. What calls it is in the nyxus-tools package, which the image does not
# install, so a fresh system had no guard until its first Nyxus update, and that update itself was not covered (T-0350,
# PRP-0567). The same files go to the same places here. The first update takes them over: every path is in ADOPT_GLOBS
# of bin/nyxus-update and of libexec/nyxus-updater-helper. The boot menu part is in /etc/grub.d as well, where the
# package only has the guard put it: the installer's own grub-mkconfig then writes it into the first menu.
_guard="${REPO_ROOT}/packaging/nyxus-tools"
_root="${STAGE}/airootfs"
[[ -x "${_root}/usr/local/libexec/nyxus-kernel-guard" ]] || die "nyxus-kernel-guard is not staged — its hooks would call nothing"
for _f in 59-nyxus-kernel-busy.hook 99-nyxus-kernel-whole.hook; do
    install -Dm644 "${_guard}/${_f}" "${_root}/usr/share/libalpm/hooks/${_f}"
done
install -Dm755 "${_guard}/42_nyxus_kernel_guard" "${_root}/usr/lib/nyxus/42_nyxus_kernel_guard"
install -Dm755 "${_guard}/42_nyxus_kernel_guard" "${_root}/etc/grub.d/42_nyxus_kernel_guard"
install -Dm644 "${_guard}/nyxus-kernel-repair.service" "${_root}/usr/lib/systemd/system/nyxus-kernel-repair.service"
install -d "${_root}/usr/lib/systemd/system/multi-user.target.wants"
ln -sfn ../nyxus-kernel-repair.service "${_root}/usr/lib/systemd/system/multi-user.target.wants/nyxus-kernel-repair.service"
log "staged the guard against a cut-off kernel update (hooks, boot menu part, repair at start)"

# ══ THE APPLICATION SUITE ═══════════════════════════════════════════════
#
# Same finding a third time, this time under /opt. Thirty-one bin/ entries
# reference /opt/nyxus, and the wrappers for the GTK apps exec Python
# payloads from there. Before this block the repo staged none of it, so the
# ISO only worked on a machine that already had the author's local suite.
#
# The repo copy is now the source of truth. Generated pycache and local backup
# files are deliberately not a source: they appear as a side effect of running
# or editing the suite, not as payloads to publish.
if [[ -d "${REPO_ROOT}/opt/nyxus" ]]; then
    install -d "${STAGE}/airootfs/opt/nyxus"
    _suite_source_count=0
    while IFS= read -r -d '' _payload; do
        _rel="${_payload#"${REPO_ROOT}/opt/nyxus/"}"
        _mode=644
        [[ -x "${_payload}" ]] && _mode=755
        install -D -m "${_mode}" "${_payload}" "${STAGE}/airootfs/opt/nyxus/${_rel}"
        _suite_source_count=$((_suite_source_count + 1))
    done < <(find "${REPO_ROOT}/opt/nyxus" \
        -path '*/__pycache__' -prune -o \
        -type f \
        ! -name '*.pyc' \
        ! -name '*.pyo' \
        ! -name '*.bak' \
        ! -name '*.bak-*' \
        ! -name '*.trk*-backup' \
        -print0)
    _suite_staged_count=$(find "${STAGE}/airootfs/opt/nyxus" -type f | wc -l)
    [[ "${_suite_staged_count}" == "${_suite_source_count}" ]] \
        || die "application suite staging copied ${_suite_staged_count} of ${_suite_source_count} files"
    _suite_py_count=$(find "${STAGE}/airootfs/opt/nyxus" -type f -name '*.py' | wc -l)
    [[ "${_suite_py_count}" -gt 0 ]] \
        || die "repo/opt/nyxus contains no Python payloads — the application suite would not ship"
    log "staged ${_suite_source_count} application suite files (${_suite_py_count} Python payloads) from repo/opt/nyxus"
else
    die "repo/opt/nyxus is missing — 31 bin wrappers would point at absent app payloads"
fi
# ══ HYPRLAND PIN (interim) ═════════════════════════════════════════════
# Arch's hyprland 0.57+ reads only hyprland.lua and ignores the Nyxus
# hyprland.conf, so a fresh install logged into a stock default desktop.
# Until the Lua config (branch feat/hypr-lua) lands, the image carries
# Hyprland 0.56.2 at /opt/hyprland-0.56.2 with wrappers in /usr/local/bin.
# See opt/hyprland-0.56.2/README. Remove this block when the Lua branch merges.
_HPIN="${REPO_ROOT}/opt/hyprland-0.56.2"
if [[ -d "${_HPIN}" ]]; then
    ( cd "${_HPIN}" && sha256sum --quiet -c SHA256SUMS ) \
        || die "opt/hyprland-0.56.2 does not match its SHA256SUMS"
    install -d "${STAGE}/airootfs/opt/hyprland-0.56.2/bin" "${STAGE}/airootfs/opt/hyprland-0.56.2/lib"
    install -m755 "${_HPIN}/bin/"* "${STAGE}/airootfs/opt/hyprland-0.56.2/bin/"
    # cp -P, not install: lib/ carries SONAME symlinks (libjxl.so.0.12 ->
    # libjxl.so.0.12.0) and install would copy each target twice.
    cp -P --no-preserve=ownership "${_HPIN}/lib/"* "${STAGE}/airootfs/opt/hyprland-0.56.2/lib/"
    chmod 755 "${STAGE}/airootfs/opt/hyprland-0.56.2/lib/"*.so.*[0-9] 2>/dev/null || true
    install -m644 "${_HPIN}/README" "${STAGE}/airootfs/opt/hyprland-0.56.2/README"
    for _w in Hyprland hyprctl start-hyprland; do
        install -m755 "${_HPIN}/wrappers/${_w}" "${STAGE}/airootfs/usr/local/bin/${_w}"
    done
    ln -sfn Hyprland "${STAGE}/airootfs/usr/local/bin/hyprland"
    log "staged Hyprland 0.56.2 pin → /opt/hyprland-0.56.2 + /usr/local/bin wrappers"
else
    die "opt/hyprland-0.56.2 is missing — new installs would run Hyprland 0.57, which ignores hyprland.conf"
fi

# ══ THE [nyxus] UPDATE CHANNEL (feat/updates) ══════════════════════════════
# The public signing key always ships, so an installed system can trust the
# channel the moment it is switched on (shellprocess.conf populates it into
# the installed keyring). The repo entry itself stays COMMENTED unless this
# bake is given a server: NYXUS_CHANNEL_SERVER='https://<host>/nyxus/$arch'.
# A tailnet (100.64.0.0/10) address is refused: that is the private test host
# and must never reach an image somebody else boots.
_NKEYS="${REPO_ROOT}/packaging/keys"
for _k in nyxus.gpg nyxus-trusted nyxus-revoked; do
    [[ -f "${_NKEYS}/${_k}" ]] || die "packaging/keys/${_k} is missing — the [nyxus] channel key would not ship"
    install -Dm644 "${_NKEYS}/${_k}" "${STAGE}/airootfs/usr/share/pacman/keyrings/${_k}"
done
install -Dm644 "${_NKEYS}/nyxus.gpg" "${STAGE}/airootfs/usr/share/nyxus/keys/nyxus.gpg"
install -Dm644 "${_NKEYS}/nyxus-signing.asc" "${STAGE}/airootfs/usr/share/nyxus/keys/nyxus-signing.asc"
log "staged the [nyxus] signing key ($(cat "${_NKEYS}/FINGERPRINT"))"
if [[ -n "${NYXUS_CHANNEL_SERVER:-}" ]]; then
    [[ "${NYXUS_CHANNEL_SERVER}" =~ ^https?://100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\. ]] \
        && die "NYXUS_CHANNEL_SERVER is a Tailscale address — the test host is never baked into an image"
    sed -i -e 's|^#\[nyxus\]$|[nyxus]|' \
           -e 's|^#SigLevel = Required DatabaseRequired$|SigLevel = Required DatabaseRequired|' \
           -e "s|^#Server = NYXUS_CHANNEL_SERVER\$|Server = ${NYXUS_CHANNEL_SERVER}|" \
        "${STAGE}/airootfs/etc/pacman.conf"
    grep -q '^\[nyxus\]$' "${STAGE}/airootfs/etc/pacman.conf" \
        || die "could not enable [nyxus] in the staged pacman.conf"
    log "[nyxus] channel ENABLED in the image: ${NYXUS_CHANNEL_SERVER}"
else
    grep -q '^\[nyxus\]' "${STAGE}/airootfs/etc/pacman.conf" \
        && die "the profile pacman.conf has [nyxus] enabled without NYXUS_CHANNEL_SERVER"
    log "[nyxus] channel left disabled (no NYXUS_CHANNEL_SERVER) — key shipped, repo commented"
fi

missing_apps=()
while read -r _app_ref; do
    [[ -z "${_app_ref}" ]] && continue
    case "${_app_ref}" in /opt/nyxus/*) ;; *) continue ;; esac
    _rel="${_app_ref#/opt/nyxus/}"
    [[ -f "${STAGE}/airootfs/opt/nyxus/${_rel}" ]] && continue
    missing_apps+=("${_rel}")
done < <(grep -RhoE '(/opt/nyxus|\$\{NYXUS_APP_DIR:-/opt/nyxus\})/?[A-Za-z0-9_./-]+\.py' \
             "${REPO_ROOT}/bin" "${REPO_ROOT}/quickshell" "${REPO_ROOT}/hypr" \
             "${REPO_ROOT}/rofi" "${REPO_ROOT}/scripts" "${REPO_ROOT}/iso-builder" \
             2>/dev/null \
         | sed -E 's|\$\{NYXUS_APP_DIR:-/opt/nyxus\}|/opt/nyxus|g' \
         | sort -u || true)
if (( ${#missing_apps[@]} )); then
    die "application suite payloads are referenced but not staged: ${missing_apps[*]}"
fi
log "application-suite guard: every referenced /opt/nyxus Python payload is staged"

# ══ THE POLKIT ACTIONS ═════════════════════════════════════ WIP-631 ══
#
# Staging a libexec helper without its polkit action ships half a
# privilege boundary. pkexec matches on the annotated exec.path, so an
# unannotated helper cannot be invoked at all, and Calamares' own Install
# button had no com.nyxus.install action to match — the single reason the
# ISO exists did not work anywhere but the author's disk.
if [[ -d "${REPO_ROOT}/polkit/actions" ]]; then
    install -d "${STAGE}/airootfs/usr/share/polkit-1/actions"
    install -m644 "${REPO_ROOT}/polkit/actions"/*.policy \
        "${STAGE}/airootfs/usr/share/polkit-1/actions/"
    log "staged $(find "${REPO_ROOT}/polkit/actions" -maxdepth 1 -name '*.policy' | wc -l) polkit actions from repo/polkit"
else
    die "repo/polkit/actions is missing — every privileged Settings control and the Install button would be refused"
fi

# Every staged policy must be well-formed XML. polkit does not complain about
# a malformed action file, it just ignores it, so a stray character turns a
# privileged control into a button that does nothing and says nothing: the
# same silence as an exec.path that is not there. This guard exists because
# the 2026-09-17 audit broke one of these files while editing a comment (an
# XML comment cannot contain a double hyphen) and nothing in the build
# noticed. Caught by hand that time.
for _pol in "${STAGE}/airootfs/usr/share/polkit-1/actions"/*.policy; do
    [[ -e "${_pol}" ]] || continue
    python3 -c "import sys,xml.dom.minidom; xml.dom.minidom.parse(sys.argv[1])" "${_pol}" 2>/dev/null \
        || die "staged polkit policy is not well-formed XML: $(basename "${_pol}") — polkit would ignore it silently"
done
log "polkit policies validated as XML"

# The live installer RULE, as opposed to the actions above. com.nyxus.install
# defaults to auth_admin on purpose so an installed system never inherits a
# weakened rule; the prompt-free live behaviour is granted only by
# 49-nyxus-calamares.rules. That file was referenced by four places in this
# repo and tracked by none, and nothing here wrote rules.d at all, so a baked
# image asked the live user for an administrator password on the one button
# the ISO exists for. It lives in the committed profile now. This guard is
# here because the failure is invisible: polkit falls back to the policy
# default silently, and the button still "works", just not the way it should.
# Repo-tracked polkit RULES (polkit/rules.d). 50-nyxus-udisks.rules
# (2026-11-19) lets the local active seat mount/eject USB disks without a
# prompt, because UsbWatch.qml is the shell's only automounter and calls
# udisksctl --no-user-interaction (udiskie is no longer started).
if compgen -G "${REPO_ROOT}/polkit/rules.d/*.rules" >/dev/null; then
    install -d -m755 "${STAGE}/airootfs/etc/polkit-1/rules.d"
    install -m644 "${REPO_ROOT}/polkit/rules.d"/*.rules \
        "${STAGE}/airootfs/etc/polkit-1/rules.d/"
    log "staged $(find "${REPO_ROOT}/polkit/rules.d" -maxdepth 1 -name '*.rules' | wc -l) polkit rule(s) from repo/polkit/rules.d"
fi
[[ -s "${STAGE}/airootfs/etc/polkit-1/rules.d/50-nyxus-udisks.rules" ]] \
    || die "50-nyxus-udisks.rules is not staged — USB disks would never mount from the shell"
[[ -s "${STAGE}/airootfs/etc/polkit-1/rules.d/49-nyxus-calamares.rules" ]] \
    || die "49-nyxus-calamares.rules is not staged — the live Install button would prompt for a password"
grep -q 'com.nyxus.install' "${STAGE}/airootfs/etc/polkit-1/rules.d/49-nyxus-calamares.rules" \
    || die "the staged installer rule does not name com.nyxus.install — it would grant nothing"
grep -q '49-nyxus-calamares.rules' \
    "${STAGE}/airootfs/etc/calamares/modules/shellprocess.conf" \
    || die "shellprocess.conf does not remove the installer rule — it would outlive the live session"
grep -q 'rm -rf /etc/ssh/authorized_keys /etc/ssh/sshd_config.d/10-nyxus-live.conf' \
    "${STAGE}/airootfs/etc/calamares/modules/shellprocess.conf" \
    || die "shellprocess.conf does not remove the live SSH policy — installed users' ~/.ssh keys would be ignored"
for _live_only in volatile-storage.conf pacman-init.service etc-pacman.d-gnupg.mount 'pacman-key --populate archlinux'; do
    grep -qF -- "${_live_only}" "${STAGE}/airootfs/etc/calamares/modules/shellprocess.conf" \
        || die "shellprocess.conf does not handle ${_live_only} — a live-only RAM journal/keyring would reach installs"
done

# Firewall zones and the Nearby Share service (audit M-15). The image ships
# firewalld (packages.x86_64) and the Settings network page and Nearby Share
# name these by id, but they used to exist only on the baker's machine, so an
# installed system had the stock zones alone. Single source:
# packaging/nyxus-nearby/. firewalld reads /etc/firewalld/{zones,services} at
# start; nothing here opens a port by itself: nyxus-home carries the Nearby
# service and only applies to the one network profile the person puts in it.
install -d -m755 "${STAGE}/airootfs/etc/firewalld/zones" "${STAGE}/airootfs/etc/firewalld/services"
for _fwz in nyxus nyxus-home; do
    install -m644 "${REPO_ROOT}/packaging/nyxus-nearby/${_fwz}.xml" \
        "${STAGE}/airootfs/etc/firewalld/zones/${_fwz}.xml" \
        || die "packaging/nyxus-nearby/${_fwz}.xml is missing — the ${_fwz} firewall zone would not ship"
done
install -m644 "${REPO_ROOT}/packaging/nyxus-nearby/nyxus-nearby.xml" \
    "${STAGE}/airootfs/etc/firewalld/services/nyxus-nearby.xml" \
    || die "packaging/nyxus-nearby/nyxus-nearby.xml is missing — Nearby Share would have no firewall service"
grep -q 'name="nyxus-nearby"' "${STAGE}/airootfs/etc/firewalld/zones/nyxus-home.xml" \
    || die "the staged nyxus-home zone does not carry the nyxus-nearby service"
# The Nearby service must never be open in a zone that applies to every network.
if grep -q 'nyxus-nearby' "${STAGE}/airootfs/etc/firewalld/zones/nyxus.xml"; then
    die "the default nyxus zone must not carry nyxus-nearby (it would open file receive on every network)"
fi
log "staged firewalld zones nyxus + nyxus-home and service nyxus-nearby"

# Lock-screen PAM services (T-0056, PRP-0309). LockQuick.qml asks nyxus-pin and
# nyxus-fingerprint by name, and hyprlock is the fallback lock. They lived only
# in repo/etc/pam.d, so a fresh install had no PIN or fingerprint unlock and got
# hyprlock's stock file. /etc/pam.d/hyprlock is in that package's backup=()
# list, so pacstrap keeps this copy. Exactly these three are named, never a
# glob: the login's own PAM file comes from the profile and is not touched here.
for _pam in hyprlock nyxus-pin nyxus-fingerprint; do
    [[ -s "${REPO_ROOT}/etc/pam.d/${_pam}" ]] \
        || die "etc/pam.d/${_pam} is missing — the lock screen's ${_pam} PAM service would not ship"
    install -Dm644 "${REPO_ROOT}/etc/pam.d/${_pam}" "${STAGE}/airootfs/etc/pam.d/${_pam}"
done
# Rule 0: the password must always open the fallback lock.
grep -Eq '^auth[[:space:]]+include[[:space:]]+system-auth([[:space:]]|$)' "${STAGE}/airootfs/etc/pam.d/hyprlock" \
    || die "the staged etc/pam.d/hyprlock does not include system-auth — the password could not unlock the screen (Rule 0)"
log "staged lock-screen PAM services hyprlock, nyxus-pin and nyxus-fingerprint"

# ══ THE POLKIT EXEC-PATH GUARD ═════════════════════════════ WIP-631 ══
#
# A polkit action authorises exactly one absolute path. If that path is
# not in the image, the action is dead weight and the button it backs
# does nothing — silently, because polkit simply finds no match.
#
# com.nyxus.security.policy was the reason this guard exists: it annotated
# /usr/local/libexec/nyxus-security-helper, which never existed. S-13
# (2026-12-02) deleted that policy, so nothing is dormant any more.
_pk_dormant=" "
_pk_bad=0
while read -r _p; do
    [[ -z "${_p}" ]] && continue
    case "${_p}" in /usr/bin/*|/usr/sbin/*) continue ;; esac
    [[ "${_pk_dormant}" == *" ${_p} "* ]] && continue
    if [[ ! -e "${STAGE}/airootfs${_p}" ]]; then
        log "ERROR polkit action annotates ${_p}, which is not staged in the image"
        _pk_bad=$((_pk_bad + 1))
    fi
done < <(grep -h '<annotate[^>]*exec\.path' "${STAGE}/airootfs/usr/share/polkit-1/actions"/*.policy \
         | sed 's/.*<annotate[^>]*>\(.*\)<\/annotate>.*/\1/' | sort -u)
if [[ "${_pk_bad}" -gt 0 ]]; then
    die "${_pk_bad} polkit action(s) point at paths this image does not contain"
fi
log "polkit exec-path guard: every annotated path is staged (no dormant exceptions)"

# ══ NO GENERIC INTERPRETER AS AN EXEC PATH ═════════════ Q-006 / S-2 ══
#
# An action whose exec.path is /usr/bin/env (or a shell / interpreter /
# mkinitcpio, whose config file is sourced as bash) authorises ANY root
# command after one password, and auth_admin_keep keeps that open for five
# minutes. com.nyxus.loginscreen.* and com.nyxus.plymouth.* did exactly that
# until 2026-12-04; they now name fixed-verb helpers in /usr/local/libexec.
# pacman (config file, hook folder, any local package) and firewall-cmd (every
# firewall change, files read as root) are the same hole by another name:
# com.nyxus.updater.* and com.nyxus.firewall.* named them, auth_admin_keep,
# until ship audit M-13 (2026-12-11). This stops the pattern coming back.
_pk_generic="$(grep -l '<annotate[^>]*exec\.path[^>]*>[[:space:]]*/usr/s\{0,1\}bin/\(env\|sh\|bash\|dash\|zsh\|python[0-9.]*\|perl\|mkinitcpio\|pacman\|pacman-key\|firewall-cmd\)[[:space:]]*<' \
    "${STAGE}/airootfs/usr/share/polkit-1/actions"/*.policy 2>/dev/null || true)"
if [[ -n "${_pk_generic}" ]]; then
    die "polkit action(s) authorise a generic interpreter as exec.path (S-2): ${_pk_generic//$'\n'/ }"
fi
log "polkit S-2 guard: no action names env / a shell / an interpreter / mkinitcpio / pacman / firewall-cmd"

# ══ THE REFERENCED-BINARY GUARD ════════════════════════════ TRK-4129 ══
#
# Audit 2026-09-14: three binaries — nyxus-fde-wire, nyxus-fde-check and
# nyxus-hibernate — were named by Calamares module configs but were never
# staged into the profile and were never copied by this script. They only
# worked because they happened to exist in /usr/local/bin ON THIS ONE
# MACHINE. Baked anywhere else, the ISO still built and still installed;
# full-disk-encryption wiring and hibernate setup just quietly did not
# happen. The FDE shellprocess ends in `|| true`, so there was not even
# an installer error to notice. They are now committed to the profile.
#
# This guard exists so that cannot come back. Every /usr/local/{bin,sbin}
# nyxus-* path mentioned ANYWHERE under iso-builder/ must resolve to a
# file staged in the image. Adding a new module config that calls a tool
# you only have locally now fails the bake instead of shipping a silently
# broken installer.
#
# Deliberately scans the SOURCE tree, not the stage: the point is to
# catch a reference the moment it is written, and the reference is what
# defines the requirement.
#
# 2026-09-17 (audit): widened twice, because it missed a whole directory.
# It used to check only /usr/local/{bin,sbin} and only under iso-builder/.
# The shell's references to /usr/local/libexec live in bin/ and quickshell/,
# so six privileged helpers — greeter auth, the Store's installer, updates,
# snapshots, sound default, welcome toggles — were referenced by name,
# staged by nothing, and inherited from the baker's disk. Exactly the bug
# this guard was written to stop, one directory outside its blind spot.
#
# 2026-09-17 (bake): the widening above made this guard see the polkit
# annotation for nyxus-security-helper, and the bake died. That helper is
# the SAME deliberate gap the polkit exec-path guard declares dormant ten
# lines up: the feature was rewritten around bin/nyxus-secure, the old
# root helper was never imported, and its action is annotated as
# superseded rather than deleted. Two guards reading the same reference
# must reach the same verdict, so the exemption is named here too - as an
# explicit entry that stays visible, never a softened rule.
_ref_dormant=" nyxus-security-helper "
missing_refs=()
while read -r ref; do
    [[ -z "${ref}" ]] && continue
    [[ "${_ref_dormant}" == *" ${ref} "* ]] && continue
    [[ -e "${STAGE}/airootfs/usr/local/bin/${ref}"     ]] && continue
    [[ -e "${STAGE}/airootfs/usr/local/sbin/${ref}"    ]] && continue
    [[ -e "${STAGE}/airootfs/usr/local/libexec/${ref}" ]] && continue
    missing_refs+=("${ref}")
# tools/harvest.list and harvest.exclude name LIVE paths on the owner's
# machines (e.g. the MSI cooler-boost helper) that are harvested into
# machines/, which never ships; they are not image requirements.
# iso-builder/homebase/ is excluded: its tools ship only in the private
# variant's overlay, which build-homebase.sh adds after these gates.
done < <(grep -rhoE --exclude=harvest.list --exclude=harvest.exclude --exclude-dir=homebase \
             '/usr/local/(bin|sbin|libexec)/nyxus-[a-zA-Z0-9_-]+' \
             "${REPO_ROOT}/iso-builder" "${REPO_ROOT}/bin" \
             "${REPO_ROOT}/quickshell" "${REPO_ROOT}/tools" 2>/dev/null \
         | sed 's|.*/||' | sort -u)
if (( ${#missing_refs[@]} )); then
    die "referenced binaries are not staged in the image: ${missing_refs[*]}"
fi
log "referenced-binary guard: all /usr/local nyxus-* references are staged"

# ══ THE SAME GUARD, FOR NAMES WITHOUT A PATH ═══════════════════════════
#
# The guard above only sees references spelled as a full path. The two
# files that decide whether a session starts at all do not spell them
# that way:
#
#   usr/share/wayland-sessions/nyxus-hyprland.desktop   Exec=nyxus-session-start
#   hypr/conf.d/nyxus-services.conf                     exec-once = nyxus-beat
#
# A bare name is resolved against PATH by whoever runs it. For a session
# file that is the GREETER, before any user profile is read, so a missing
# tool there is not a degraded feature - it is a login that returns to the
# greeter with nothing on screen to say why. The baker never sees it,
# because on the baker's disk the tool is in ~/.local/bin and works.
#
# 15 such names ship today and all 15 resolve. This keeps it that way.
missing_bare=()
while read -r ref; do
    [[ -z "${ref}" ]] && continue
    [[ -e "${STAGE}/airootfs/usr/local/bin/${ref}"     ]] && continue
    [[ -e "${STAGE}/airootfs/usr/local/sbin/${ref}"    ]] && continue
    [[ -e "${STAGE}/airootfs/usr/local/libexec/${ref}" ]] && continue
    missing_bare+=("${ref}")
done < <(grep -rhE '^[[:space:]]*(Exec|ExecStart)[[:space:]]*=|^[[:space:]]*exec-once[[:space:]]*=' \
             "${REPO_ROOT}/iso-builder/profile/airootfs" "${REPO_ROOT}/hypr" 2>/dev/null \
         | grep -oE '(^|[[:space:]=])nyxus-[a-zA-Z0-9-]+' \
         | sed -E 's|^[[:space:]=]+||' | sort -u)
if (( ${#missing_bare[@]} )); then
    die "startup files launch tools that are not staged: ${missing_bare[*]}"
fi
log "bare-name guard: every Exec/exec-once nyxus-* target is on the image PATH"

# The README states how many nyxus-* programs ship, in four places. A number
# written by hand in prose rots the moment a tool is added, and a README that
# undercounts its own contents is the small end of the same problem as a
# CONTRIBUTING that describes a different project (item 8). Warn rather than
# die: a stale count is embarrassing, not a broken image.
if [[ -f "${REPO_ROOT}/README.md" ]]; then
    _bin_count=$(find "${REPO_ROOT}/bin" -maxdepth 1 -type f -name 'nyxus-*' | wc -l)
    _readme_count=$(grep -oE '[0-9]+ `nyxus-\*` programs' "${REPO_ROOT}/README.md" \
                    | head -1 | grep -oE '^[0-9]+' || true)
    if [[ -n "${_readme_count}" && "${_readme_count}" != "${_bin_count}" ]]; then
        log "WARN README says ${_readme_count} nyxus-* programs; repo/bin has ${_bin_count}"
    fi
fi

# ── THE SPAWNED-COMMAND GUARD ───────────────────────────────────────────
# Every nyxus-* program the QML actually launches must exist in the
# image. This is the check that would have caught the original problem:
# on the baker's machine all of them resolve on PATH, so nothing looks
# wrong until someone else installs the result.
#
# ⚠ TWO spawn styles, and the guard MUST cover both. A first version
# scanned only `command: [...]` arrays and silently passed while
# nyxus-beat-engine was deleted from the stage — the visualizer's engine
# is launched from inside a shell string (`... exec nyxus-beat-engine
# --tap "$1"`), not from a command array. A guard with a blind spot over
# the exact binary that started this audit is worse than no guard,
# because it reads as proof.
missing_cmds=()
while read -r cmd; do
    [[ -z "${cmd}" ]] && continue
    [[ -e "${STAGE}/airootfs/usr/local/bin/${cmd}" ]] && continue
    missing_cmds+=("${cmd}")
done < <( { grep -rhoE 'command:[[:space:]]*\[[^]]*' "${REPO_ROOT}/quickshell"/*.qml 2>/dev/null \
                | grep -oE '"nyxus-[a-z0-9-]+"' | tr -d '"'
            grep -rhoE '\bexec[[:space:]]+nyxus-[a-z0-9-]+' "${REPO_ROOT}/quickshell"/*.qml 2>/dev/null \
                | grep -oE 'nyxus-[a-z0-9-]+'
          } | sort -u )
if (( ${#missing_cmds[@]} )); then
    die "the shell spawns commands that are not in the image: ${missing_cmds[*]}"
fi
log "spawned-command guard: every nyxus-* command the shell launches is staged"

# ── THE PERSONAL-BRAND GUARD ────────────────────────────────────────────
# "Blast From The Past" is the owner's personal arcade cabinet build. It was
# shipping as a wayland-sessions entry, so it was the SECOND thing printed on
# the login screen of an ISO meant for strangers, above the session picker.
# The greeter entry is gone, and since T-0037/T-0041 the whole arcade is too:
# the Floor pages, the arcade helpers and the `blast-from-the-past` command
# were archived out, so neither the phrase nor any of those commands may be
# staged.
personal_hits="$(grep -ril "blast from the past" "${STAGE}/airootfs" 2>/dev/null || true)"
if [[ -n "${personal_hits}" ]]; then
    log "personal-brand guard: found the phrase in:"
    printf '  %s\n' ${personal_hits} >&2
    die "a personal build name is on the shipped image"
fi
if [[ -e "${STAGE}/airootfs/usr/share/wayland-sessions/nyxus-arcade.desktop" ]]; then
    die "the personal arcade session is being offered by the greeter"
fi
for _arcade in blast-from-the-past nyxus-arcade-autostart nyxus-arcade-start nyxus-arcade-display; do
    if [[ -e "${STAGE}/airootfs/usr/local/bin/${_arcade}" ]]; then
        die "an archived arcade command is on the image: /usr/local/bin/${_arcade}"
    fi
done
log "personal-brand guard: no personal build name on the image"

# ── THE THIRD-PARTY COMMAND GUARD ───────────────────────────────────────
# The guard above covers our own tools. It says nothing about the stock
# commands the shell also shells out to — gio, cava, cliphist, pkexec,
# snapper, nmcli and the rest. Those resolve on the machine doing the bake
# whether or not anything asked for them, so an undeclared one is invisible
# until a stranger boots the result and a feature is quietly dead with no
# error in the log.
#
# gio was exactly that: nothing in packages.x86_64 requested glib2. It
# arrived as a dependency of GTK, and the file-manager integration was one
# unrelated package change away from disappearing.
#
# iso-builder/required-commands.txt is the declaration; scripts/check-deps.py
# enforces it in both directions, so adding a Process without declaring what
# it needs stops the build instead of shipping.
if [[ -x "${REPO_ROOT}/scripts/check-deps.py" ]]; then
    if ! _deps_out=$("${REPO_ROOT}/scripts/check-deps.py" 2>&1); then
        printf '%s\n' "${_deps_out}" >&2
        die "undeclared runtime dependencies — see iso-builder/required-commands.txt"
    fi
    log "${_deps_out##*$'\n'}"
else
    die "scripts/check-deps.py is missing — runtime dependencies would go unchecked"
fi

# The resolver stack is three files that have to agree with each other, and
# they drifted apart silently: /etc/resolv.conf pointed into systemd-resolved's
# runtime directory while nothing enabled systemd-resolved, so the live image
# had no DNS at all. That is not visible in the profile, only on a booted
# machine, which is why it is gated here rather than left to a boot test.
if [[ -x "${REPO_ROOT}/scripts/check-resolver.py" ]]; then
    if ! _res_out=$("${REPO_ROOT}/scripts/check-resolver.py" 2>&1); then
        printf '%s\n' "${_res_out}" >&2
        die "the image's name resolution is inconsistent — see the failures above"
    fi
    log "${_res_out##*$'\n'}"
else
    die "scripts/check-resolver.py is missing — the image's DNS would go unchecked"
fi

# This image now starts sshd so an install can be driven remotely, and the
# live account is `nyx` with the password `nyx`, in wheel. The single thing
# standing between those two facts and a root shell for anyone on the network
# is a drop-in that turns password authentication off. A file that important
# does not get to depend on nobody having edited it, so the build refuses to
# produce an image where it has gone missing or been reversed.
if [[ -x "${REPO_ROOT}/scripts/check-live-ssh.py" ]]; then
    if ! _ssh_out=$("${REPO_ROOT}/scripts/check-live-ssh.py" 2>&1); then
        printf '%s\n' "${_ssh_out}" >&2
        die "the image would accept a password over SSH — see the failures above"
    fi
    log "${_ssh_out##*$'\n'}"
else
    die "scripts/check-live-ssh.py is missing — refusing to ship a listening sshd unchecked"
fi

# ── OPT-IN LIVE SSH KEY ─────────────────────────────────────────────────
# The generic image carries NO authorised key (check-live-ssh.py fails the
# build if one is committed). A builder who wants to drive installs remotely
# points NYXUS_LIVE_SSH_KEY at a PUBLIC key file outside the repo; it goes
# into the stage only, never the profile, and nyxus-live-ssh.service is
# conditioned on it. Calamares deletes /etc/ssh/authorized_keys on install.
if [[ -n "${NYXUS_LIVE_SSH_KEY:-}" ]]; then
    [[ -s "${NYXUS_LIVE_SSH_KEY}" ]] || die "NYXUS_LIVE_SSH_KEY=${NYXUS_LIVE_SSH_KEY} is not a readable, non-empty file"
    case "$(readlink -f "${NYXUS_LIVE_SSH_KEY}")" in
        "${REPO_ROOT}"/*) die "NYXUS_LIVE_SSH_KEY must live outside the repo" ;;
    esac
    if grep -q 'PRIVATE KEY' "${NYXUS_LIVE_SSH_KEY}"; then
        die "NYXUS_LIVE_SSH_KEY points at a PRIVATE key — pass the .pub file"
    fi
    grep -qE '^(ssh-(ed25519|rsa)|ecdsa-sha2-|sk-)' "${NYXUS_LIVE_SSH_KEY}" \
        || die "NYXUS_LIVE_SSH_KEY does not look like an OpenSSH public key"
    install -D -m644 "${NYXUS_LIVE_SSH_KEY}" "${STAGE}/airootfs/etc/ssh/authorized_keys/nyx"
    log "live SSH: staged opt-in key from NYXUS_LIVE_SSH_KEY (this ISO is NOT generic)"
else
    log "live SSH: no key staged (generic image; nyxus-live-ssh is skipped on boot)"
fi

# ══ THE THEME AND THE APPS ═════════════════════════════════════════════
#
# check-theme-switch.py has existed for a long time and was never wired in
# here, which made it a check in name only: it could be green on a machine,
# red in the repo, and the build would not care either way. That is exactly
# how the `users`-group defect shipped -- the greeter look silently failed
# on every installed system while the test that would have caught it sat
# unrun. A test that the build does not run does not protect anything.
#
# It now also carries the two app suites' no-inline-colour rule, so a
# hardcoded hex in Hardware or Sysmon fails the build rather than quietly
# breaking one of the two looks.
if [[ -x "${REPO_ROOT}/scripts/check-theme-switch.py" ]]; then
    if ! _theme_out=$("${REPO_ROOT}/scripts/check-theme-switch.py" 2>&1); then
        printf '%s\n' "${_theme_out}" >&2
        die "the ICE/MAGMA switch is broken — see the failures above"
    fi
    log "  ${_theme_out##*$'\n'}"
else
    die "scripts/check-theme-switch.py is missing — the two looks would go unchecked"
fi

if [[ -x "${REPO_ROOT}/scripts/check-sysmon-app.py" ]]; then
    if ! _sysmon_out=$("${REPO_ROOT}/scripts/check-sysmon-app.py" 2>&1); then
        printf '%s\n' "${_sysmon_out}" >&2
        die "the system monitor would ship incomplete — see the failures above"
    fi
    log "  ${_sysmon_out##*$'\n'}"
else
    die "scripts/check-sysmon-app.py is missing — the monitor app would go unchecked"
fi

if [[ -x "${REPO_ROOT}/scripts/check-readout-labels.py" ]]; then
    if ! _label_out=$("${REPO_ROOT}/scripts/check-readout-labels.py" 2>&1); then
        printf '%s\n' "${_label_out}" >&2
        die "a readout is labelled as something it is not — see the failures above"
    fi
    log "  ${_label_out##*$'\n'}"
else
    die "scripts/check-readout-labels.py is missing — readout labels would go unchecked"
fi

# ══ THE ICON THEME ═════════════════════════════════════════ TRK-4132 ══
#
# gtk-3.0/settings.ini, gtk-4.0/settings.ini and the firstboot
# 05-icon-cache.sh hook all name NYXUS-Dark. Nothing installed it. The
# packages list ships papirus-icon-theme and hicolor-icon-theme, which
# NYXUS-Dark inherits FROM — they are its fallbacks, not the theme.
#
# So every install except the build machine's own booted with GTK pointed
# at a theme that was not there, and all 51 Nyxus app glyphs resolved to
# application-x-executable. The dock still drew its magma stone correctly
# and etched a generic gear into the face of every tile.
if [[ -d "${REPO_ROOT}/icons" ]]; then
    install -d "${STAGE}/airootfs/usr/share/icons"
    cp -a "${REPO_ROOT}/icons/." "${STAGE}/airootfs/usr/share/icons/"
    log "staged icon theme(s) from repo/icons"
else
    die "repo/icons is missing — every Nyxus app glyph would fall back"
fi
[[ -f "${STAGE}/airootfs/usr/share/icons/NYXUS-Dark/index.theme" ]] \
    || die "NYXUS-Dark is not staged — gtk settings.ini names it and would miss"

# The CURSOR theme is named in five places — hyprland.conf sets XCURSOR_THEME
# and HYPRCURSOR_THEME and runs `hyprctl setcursor`, and both gtk settings.ini
# files set gtk-cursor-theme-name — but it shipped in none. NYXUS-Aurora
# inherits Adwaita, so a missing theme does not error: every galaxy cursor
# silently becomes a stock Adwaita one, which is the quietest possible way for
# a build to stop looking like itself.
[[ -f "${STAGE}/airootfs/usr/share/icons/NYXUS-Aurora/index.theme" ]] \
    || die "NYXUS-Aurora is not staged — the cursor theme would fall back to Adwaita"

# ── the sound theme ────────────────────────────────────────────────────────
# bin/nyxus-sound.sh resolves /usr/share/sounds/nyxus/<event>.oga and then
# falls through to `canberra-gtk-play -i <event>`, and the theme's own
# index.theme carries Inherits=freedesktop. So an unstaged sound theme is the
# third member of the family this bake keeps finding: it does not error, it
# just quietly plays somebody else's sounds. The ice bell -- near-harmonic
# partials, ui events 16 dB under system events -- is composed in the repo and
# was reaching the image not at all.
#
# stereo/ is the only directory index.theme declares. The .bak-* trees that
# exist on the author's installed copy are his own rebuild backups and are
# deliberately not in the repo; compose_nyxus.py is the source, not an asset.
if [[ -d "${REPO_ROOT}/sounds/nyxus" ]]; then
    install -d "${STAGE}/airootfs/usr/share/sounds"
    rsync -a --exclude '*.py' --exclude '__pycache__' --exclude '*.bak-*' \
        "${REPO_ROOT}/sounds/nyxus" \
        "${STAGE}/airootfs/usr/share/sounds/"
    log "staged sound theme → /usr/share/sounds/nyxus ($(find "${STAGE}/airootfs/usr/share/sounds/nyxus" -name '*.oga' | wc -l) events)"
else
    die "repo/sounds/nyxus is missing — every UI sound would fall back to freedesktop"
fi
[[ -f "${STAGE}/airootfs/usr/share/sounds/nyxus/index.theme" ]] \
    || die "sound theme staged without index.theme — canberra would not find it"
[[ -d "${STAGE}/airootfs/usr/share/sounds/nyxus/stereo" ]] \
    || die "sound theme staged without stereo/ — index.theme declares it"

# ── the three character faces ──────────────────────────────────────────────
# quickshell/Theme.qml says these "ship in the profile at usr/share/fonts/
# nyxus/". They did not -- no font file was tracked at all, and the package
# list covers JetBrains Mono, FiraCode, Inter, Noto and Font Awesome but none
# of these. Theme.qml resolves families through fam([...]) fallback chains, so
# the wordmark just quietly became Inter Display. Fourth member of the family.
#
# No Arch package provides them and pacman -Qo reports no owner for the
# installed copies, so they cannot be pulled in as dependencies. Licences are
# recorded in docs/ASSET-MANIFEST.md, read from each font's own name table.
if [[ -d "${REPO_ROOT}/fonts/nyxus" ]]; then
    install -d "${STAGE}/airootfs/usr/share/fonts/nyxus"
    cp -a "${REPO_ROOT}/fonts/nyxus/." "${STAGE}/airootfs/usr/share/fonts/nyxus/"
    log "staged fonts → /usr/share/fonts/nyxus ($(find "${STAGE}/airootfs/usr/share/fonts/nyxus" -name '*.ttf' | wc -l) faces)"
else
    die "repo/fonts/nyxus is missing — the wordmark would fall back to Inter"
fi
# Their licences ask for the texts beside them. The nyxus-look package writes them, at the place it has them.
( cd "${REPO_ROOT}" && startdir="${REPO_ROOT}/packaging" pkgdir="${STAGE}/airootfs" \
    bash -euo pipefail -c 'umask 022; source "${startdir}/nyxus-look/PKGBUILD"; _font_licences' ) \
    || die "packaging/nyxus-look could not write the licence texts of the fonts"
for _lic in OFL-1.1-fonts.txt Apache-2.0-fonts.txt; do
    [[ -s "${STAGE}/airootfs/usr/share/licenses/nyxus-look/${_lic}" ]] || die "the fonts would ship without ${_lic}"
done
log "staged the licence texts of the fonts → /usr/share/licenses/nyxus-look"
for _face in Orbitron.ttf Caveat.ttf PermanentMarker-Regular.ttf; do
    [[ -f "${STAGE}/airootfs/usr/share/fonts/nyxus/${_face}" ]] \
        || die "font ${_face} is not staged — Theme.qml names it and would fall back"
done

# ── THE DESKTOP, WHERE THE nyxus-shell PACKAGE HAS IT (T-0159) ─────────────
# /usr/share/nyxus/quickshell, with /etc/xdg/quickshell pointing at it. It used to go into /etc/skel/.config, so the
# account the installer makes ran a copy of its own, which no update changes (MAINTAINING.md, "Which desktop a user
# runs"). From THIS REPO, never ~/.config. The package's own package() puts the files down, so image and package cannot
# differ, and the first nyxus-update takes them over (ADOPT_GLOBS).
install -d "${STAGE}/airootfs/etc/skel/.config" "${WORKDIR}/nyxus-shell-src"
ln -sfn "${REPO_ROOT}" "${WORKDIR}/nyxus-shell-src/nyxus"
startdir="${REPO_ROOT}/packaging" srcdir="${WORKDIR}/nyxus-shell-src" pkgdir="${STAGE}/airootfs" \
    bash -euo pipefail -c 'umask 022; source "${startdir}/nyxus-shell/PKGBUILD"; package' \
    || die "packaging/nyxus-shell could not put the desktop on the image"
_shell=/usr/share/nyxus/quickshell
[[ -s "${STAGE}/airootfs${_shell}/shell.qml" && "$(readlink "${STAGE}/airootfs/etc/xdg/quickshell")" == "${_shell}" ]] \
    || die "the desktop is not staged at ${_shell} with /etc/xdg/quickshell pointing at it — nobody would get a desktop"
[[ ! -e "${STAGE}/airootfs/etc/skel/.config/quickshell" ]] \
    || die "/etc/skel/.config/quickshell is staged — new accounts would run a copy that no update changes"
for _d in tests archive; do     # T-0042 F-D6-06
    [[ ! -e "${STAGE}/airootfs${_shell}/${_d}" ]] || die "quickshell/${_d} would reach the image"
done
# The package also brings the sign-in and the start-up animation, for nyxus-signin-files to put in place. The image has
# them in place already (THE LOGIN SCREEN and F-D1-06 below), made by the same script and from the same folder.
rm -rf -- "${STAGE}/airootfs/usr/share/nyxus/"{signin,startup}{,.sha256}
# mkarchiso drops every staged mode (see THE EXEC BITS), so each program of the desktop is named in the staged
# profiledef.sh. One by one: an entry for the folder would make every picture executable, which the package does not.
( cd "${STAGE}/airootfs" && find "${_shell#/}" usr/bin/nyxus-first-scale -type f -perm -u+x -printf '  ["/%p"]="0:0:755"\n' ) | LC_ALL=C sort \
    > "${WORKDIR}/nyxus-shell-programs"
sed -i "/@SHELL_PROGRAMS@/r ${WORKDIR}/nyxus-shell-programs" "${STAGE}/profiledef.sh"
log "staged the desktop as nyxus-shell has it → ${_shell} ($(wc -l < "${WORKDIR}/nyxus-shell-programs") programs)"

# ── the login screen ───────────────────────────────────────────────────────
# /etc/greetd/config.toml runs /usr/local/bin/nyxus-greeter, which execs
#     qs -p /usr/share/nyxus-greeter/shell.qml
# That directory is COMPOSED, not copied: quickshell/ plus the four overlay
# components, with a merged qmldir (once a qmldir exists Qt turns off implicit
# same-directory registration, so the two manifests must not drift). The
# script that knows how is scripts/install-greeter.sh, so call it rather than
# duplicating the recipe here -- it takes its destination from the
# environment and needs no root to write into a staging tree.
#
# Without this the bake still boots: nyxus-greeter finds no picture
# and lands on the text sign-in. Nobody is locked out -- the image
# just shows a stock login instead of this one, which is the first thing
# anyone ever sees of NYXUS.
if [[ -x "${REPO_ROOT}/scripts/install-greeter.sh" ]] \
   || [[ -f "${REPO_ROOT}/scripts/install-greeter.sh" ]]; then
    NYXUS_GREETER_DEST="${STAGE}/airootfs/usr/share/nyxus-greeter" \
        bash "${REPO_ROOT}/scripts/install-greeter.sh" --install >/dev/null \
        || die "greeter composition failed — the ISO would fall back to the text sign-in"
    [[ -f "${STAGE}/airootfs/usr/share/nyxus-greeter/shell.qml" ]] \
        || die "greeter staged without shell.qml — nyxus-greeter has nothing to exec"
    [[ -f "${STAGE}/airootfs/usr/share/nyxus-greeter/qmldir" ]] \
        || die "greeter staged without qmldir — components fail as 'not a type'"
    log "composed greeter → /usr/share/nyxus-greeter ($(find "${STAGE}/airootfs/usr/share/nyxus-greeter" -type f | wc -l) files)"
else
    die "scripts/install-greeter.sh is missing — cannot stage the login screen"
fi

if [[ -d "${REPO_ROOT}/hypr" ]]; then
    rsync -a --delete \
        --exclude 'walls/live/' \
        "${REPO_ROOT}/hypr/" \
        "${STAGE}/airootfs/etc/skel/.config/hypr/"
fi
# The ISO's own monitor file, back over the one hypr/ just brought: any panel, and a readable size on a dense one
# (nyxus-first-scale, T-0137). It lives in the profile and only there; until T-0137 this script and
# customize_airootfs.sh each wrote their own version of it over that one.
_mon=etc/skel/.config/hypr/nyxus-monitors.conf
install -D -m644 "${PROFILE_SRC}/airootfs/${_mon}" "${STAGE}/airootfs/${_mon}"
grep -qxF 'monitor = , preferred, auto, 1' "${STAGE}/airootfs/${_mon}" \
    || die "${_mon} has no catch-all line — a screen nobody has set up would stay dark"
grep -qxF 'exec-once = nyxus-first-scale' "${STAGE}/airootfs/${_mon}" \
    || die "${_mon} does not start nyxus-first-scale — a 4K laptop would come up with unreadably small text"
[[ -f "${STAGE}/airootfs/usr/local/bin/nyxus-first-scale" ]] || die "nyxus-first-scale is not staged"
log "generic Hyprland monitor file, with a first size for dense screens"

# ── GTK THEMING ───────────────────────────────────────────── item 2 ──
# The 2026-09-16 audit found 3,427 lines of GTK theming that existed only on
# the author's machine. The repo shipped settings.ini and nothing else, and
# nothing here, in installer/ or in scripts/ ever mentioned gtk.css — so every
# GTK application on an installed Nyxus fell back to plain adw-gtk3-dark while
# the shell around it was fully themed. The desktop looked half-finished and
# the cause was invisible, because on the baker's machine it all looked right.
#
# Staged from the repo for the same reason quickshell/ is: ~/.config is one
# laptop's opinion, the repo is the product.
for gtkdir in gtk-3.0 gtk-4.0; do
    if [[ -d "${REPO_ROOT}/${gtkdir}" ]]; then
        rsync -a --delete \
            "${REPO_ROOT}/${gtkdir}/" \
            "${STAGE}/airootfs/etc/skel/.config/${gtkdir}/"
        log "staged repo ${gtkdir} → /etc/skel/.config/${gtkdir}"
    fi
done
# gtk.css names a picture where a new account does not have it (T-0159). The nyxus-desktop-defaults package runs the
# same script, so the first update finds the file it expects.
bash "${REPO_ROOT}/iso-builder/gtk-picture-path.sh" "${STAGE}/airootfs/etc/skel/.config/gtk-4.0/gtk.css"
# A gate, not a hope. settings.ini alone is the exact state this item fixed,
# so "the directory exists" is not good enough to pass.
for required in \
    gtk-3.0/gtk.css gtk-3.0/settings.ini \
    gtk-4.0/gtk.css gtk-4.0/settings.ini gtk-4.0/look-override.css
do
    [[ -s "${STAGE}/airootfs/etc/skel/.config/${required}" ]] \
        || die "${required} is not staged — GTK apps would fall back to adw-gtk3-dark"
done
# gtk.css ends with @import url("look-override.css"); if that file is absent
# the first GTK app on a fresh install logs a parse error. It is generated at
# runtime by Prefs.applyHyprLook(), so an ICE-valued default must ship.
log "GTK theming staged for both toolkits"

# ── the ten other config directories ───────────────────────────────────────
# tools/apply-shell.sh installs rofi, wlogout, dunst, swaync, alacritty,
# kitty, cava, btop, qt5ct and qt6ct into ~/.config and writes up exactly why:
# twenty-five accent targets lived only on the build machine, and two keybinds
# were dead because the scripts behind them were never in the repo. That was
# fixed for the repo and for a live apply -- and not here. The bake staged
# quickshell, hypr and the two GTK trees into skel and stopped, so a fresh
# install got the shell themed and everything around it stock.
#
# Super+/ is the visible one. hyprland.conf binds it to the shortcut cheat
# sheet, which is how a new user discovers every other key, and Help promises
# in so many words that it "shows every keyboard shortcut this machine
# actually has". On an image built before this block it opened nothing.
for cfgdir in ghostty rofi wlogout dunst swaync alacritty kitty cava btop qt5ct qt6ct; do
    [[ -d "${REPO_ROOT}/${cfgdir}" ]] || continue
    install -d "${STAGE}/airootfs/etc/skel/.config/${cfgdir}"
    rsync -a --delete --exclude '__pycache__' \
        "${REPO_ROOT}/${cfgdir}/" \
        "${STAGE}/airootfs/etc/skel/.config/${cfgdir}/"
    log "staged repo ${cfgdir} → /etc/skel/.config/${cfgdir}"
done
# Gates on the two files a keybind actually executes. A themed rofi that
# cannot answer Super+/ is the state this block exists to end.
[[ -x "${STAGE}/airootfs/etc/skel/.config/rofi/cheatsheet.sh" ]] \
    || die "rofi/cheatsheet.sh is not staged executable — Super+/ would open nothing"
[[ -s "${STAGE}/airootfs/etc/skel/.config/wlogout/layout" ]] \
    || die "wlogout/layout is not staged — Super+Shift+E would open an empty menu"
[[ -s "${STAGE}/airootfs/etc/skel/.config/cava/config" ]] \
    || die "cava/config is not staged — the visualiser would use package defaults"
# Ghostty is the terminal three keybinds open, Super+Return first among them,
# and packages.x86_64 installs it -- so it was guaranteed to run and
# guaranteed to run unthemed. Neither this script nor apply-shell.sh mentioned
# it. Eighth instance of the pattern, and the same silence: a terminal with no
# config is a working terminal, so nothing ever complained.
[[ -s "${STAGE}/airootfs/etc/skel/.config/ghostty/config" ]] \
    || die "ghostty/config is not staged — Super+Return would open a stock terminal"
# Its material background is a file the config names, not something Ghostty
# ships. The image carried the config without the picture, so every new
# terminal logged FileNotFound and opened on a flat fill (VM QA, 2026-11-20).
_gbg="$(sed -n 's|^background-image *= *~/\.config/ghostty/||p' "${STAGE}/airootfs/etc/skel/.config/ghostty/config" | head -1)"
if [[ -n "${_gbg}" && ! -s "${STAGE}/airootfs/etc/skel/.config/ghostty/${_gbg}" ]]; then
    die "ghostty/config names background ${_gbg}, which is not staged"
fi

# ── harvested system pieces (tools/nyxus-harvest, 2026-11-19) ──────────────
# skel/nyxus/   ~/.config/nyxus defaults with personal values left out
#               (no settings.json, weather, wallpaper paths or secrets.env).
# systemd/user/ generic nyxus-* user units -> /etc/systemd/user. The ones in
#               systemd/user-preset/80-nyxus.preset are enabled globally.
# systemd/system/ generic nyxus-* system units -> /etc/systemd/system.
# machines/ is never staged: it holds one machine's monitors, power caps and
#               initramfs modules, which the gates below forbid on the image.
if [[ -d "${REPO_ROOT}/skel/nyxus" ]]; then
    install -d -m700 "${STAGE}/airootfs/etc/skel/.config/nyxus"
    rsync -a --exclude '__pycache__' --exclude '*.bak*' --exclude 'secrets.env' \
        "${REPO_ROOT}/skel/nyxus/" "${STAGE}/airootfs/etc/skel/.config/nyxus/"
    for _personal in settings.json secrets.env weather.conf weather.json wallpaper.conf wallpaper.json; do
        [[ ! -e "${STAGE}/airootfs/etc/skel/.config/nyxus/${_personal}" ]] \
            || die "skel/nyxus/${_personal} is personal state and must not ship"
    done
    log "staged repo skel/nyxus → /etc/skel/.config/nyxus"
fi

# ══ A NEW ACCOUNT STARTS THE WAY THE OWNER'S DESKTOP DOES (T-0008) ═══════
# Each of these is a file in the Owner's home that nothing in the tree made, so a
# fresh install behaved differently (T-0042 audit). Settings ▸ Startup lists the
# hidden entries and can switch them back on, so nothing is taken away.
#   F-D5-11  KDE Connect's daemon started at every sign-in whatever the Phone link
#            switch said (it listens on *:1716 and announces the computer). The
#            switch starts it when it is on; dex must not start it otherwise.
#   F-D2-03  blueman-applet and nm-applet: two stock tray icons for things the
#            shell has its own panels for, and two more programs that can answer a
#            pairing or Wi-Fi password request with a stock window.
#   F-D4-01  the shell is the notification service. This user file takes the name
#            of dunst's packaged activator, so a notification sent before the shell
#            owns the name WAITS for it (nyxus-notify-activate) instead of starting
#            dunst, which would then keep the name for the whole session.
_skel="${STAGE}/airootfs/etc/skel"
install -d "${_skel}/.config/autostart" "${_skel}/.local/share/dbus-1/services"
printf '[Desktop Entry]\nType=Application\nName=KDE Connect\nHidden=true\nX-NYXUS-Note=Phone link is a choice: Settings or the Welcome starts it when it is switched on.\n' \
    > "${_skel}/.config/autostart/org.kde.kdeconnect.daemon.desktop"
for _app in blueman nm-applet; do
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=/bin/true\nHidden=true\nX-NYXUS-Note=The shell has its own Wi-Fi and Bluetooth panels. Settings > Startup switches this back on.\n' \
        "${_app}" > "${_skel}/.config/autostart/${_app}.desktop"
done
printf '[D-BUS Service]\nName=org.freedesktop.Notifications\nExec=/usr/local/bin/nyxus-notify-activate\n' \
    > "${_skel}/.local/share/dbus-1/services/org.knopwob.dunst.service"
[[ -x "${REPO_ROOT}/bin/nyxus-notify-activate" ]] || die "bin/nyxus-notify-activate is missing — the skeleton's notification activator would name nothing"
for _f in .config/autostart/org.kde.kdeconnect.daemon.desktop .config/autostart/blueman.desktop .config/autostart/nm-applet.desktop; do
    grep -qx 'Hidden=true' "${_skel}/${_f}" || die "skeleton ${_f} does not hide its autostart entry"
done
log "staged skeleton: KDE Connect, blueman and nm-applet autostarts hidden; notifications wait for the shell"

# F-D3-16: Settings ▸ Date & time ▸ automatic time zone runs nyxus-autotz as root,
# which rightly loads its location helper only from a root-owned place. Only an
# owner-run script put it there, so on a fresh install the switch could not work.
install -D -m644 "${REPO_ROOT}/quickshell/nyxus_location.py" "${STAGE}/airootfs/usr/local/lib/nyxus/nyxus_location.py"
log "staged the location helper → /usr/local/lib/nyxus/nyxus_location.py"

# F-D1-06: the Nyxus Earth boot animation. The image has plymouth and its hook, and
# the installer adds `splash`, but the theme was only ever put on the Owner's
# machine by hand, so a stranger's install showed Plymouth's stock spinner. The
# installer's mkinitcpio run puts the theme named here into the initramfs.
# (The GRUB look: that the menu stays out of sight, and Esc opens it, comes from the
# installer's grubcfg.conf, PRP-0550. boot/install/41_nyxus_text is NOT staged: it finds / with a
# plain search and passes no cryptdevice=, so on an "Encrypt system" install its
# menu entry could not start.)
if [[ -f "${REPO_ROOT}/boot/plymouth/nyxus-earth/nyxus-earth.plymouth" ]]; then
    install -d "${STAGE}/airootfs/usr/share/plymouth/themes" "${STAGE}/airootfs/etc/plymouth"
    rsync -a --delete "${REPO_ROOT}/boot/plymouth/nyxus-earth/" "${STAGE}/airootfs/usr/share/plymouth/themes/nyxus-earth/"
    printf '[Daemon]\nTheme=nyxus-earth\n' > "${STAGE}/airootfs/etc/plymouth/plymouthd.conf"
    for _f in nyxus-earth.plymouth nyxus-earth.script; do
        [[ -s "${STAGE}/airootfs/usr/share/plymouth/themes/nyxus-earth/${_f}" ]] || die "plymouth theme file ${_f} is not staged"
    done
    log "staged the Nyxus Earth boot animation (plymouthd.conf Theme=nyxus-earth)"
else
    die "boot/plymouth/nyxus-earth is missing — installs would show Plymouth's stock spinner"
fi

# F-D3-15 (Owner's call, #723): the browser a stranger gets is the one the Owner
# runs: the Nyxus theme and new tab page where browser-io.py looks for them, and
# the four managed policy files (HTTPS-only forced, Safe Browsing on, no metrics,
# no leak-check upload, no promotional tabs, ask where to save a download, the
# streaming apps' nyxus-watch links).
install -d "${STAGE}/airootfs/usr/share/nyxus" "${STAGE}/airootfs/etc/chromium/policies/managed"
rsync -a --delete --exclude '*.sh' "${REPO_ROOT}/chromium/theme/" "${STAGE}/airootfs/usr/share/nyxus/chromium-theme/"
rsync -a --delete --exclude '*.sh' "${REPO_ROOT}/chromium/newtab/" "${STAGE}/airootfs/usr/share/nyxus/chromium-newtab/"
for _pol in "${REPO_ROOT}"/chromium/policies/*.json; do
    python3 -I -c 'import json, sys; json.load(open(sys.argv[1]))' "${_pol}" || die "chromium policy ${_pol##*/} is not valid JSON"
    install -m644 "${_pol}" "${STAGE}/airootfs/etc/chromium/policies/managed/"
done
[[ -s "${STAGE}/airootfs/usr/share/nyxus/chromium-theme/manifest.json" && -s "${STAGE}/airootfs/usr/share/nyxus/chromium-newtab/manifest.json" ]] \
    || die "the Nyxus browser theme or new tab page is not staged"
log "staged the browser's Nyxus theme, new tab page and $(ls "${STAGE}/airootfs/etc/chromium/policies/managed" | wc -l) managed policies"
if [[ -d "${REPO_ROOT}/systemd/user" ]]; then
    install -d "${STAGE}/airootfs/etc/systemd/user"
    rsync -a --exclude '*.bak*' "${REPO_ROOT}/systemd/user/" \
        "${STAGE}/airootfs/etc/systemd/user/"
    log "staged repo systemd/user → /etc/systemd/user"
fi
# New accounts must get the generic user units without a terminal. The list
# lives in systemd/user-preset/80-nyxus.preset (shipped, so `systemctl --user
# preset-all` agrees) and is enabled globally here, which is what writes the
# /etc/systemd/user/*.wants links every user manager reads. The prefix
# drop-ins nyxus-.{service,timer}.d keep system accounts (the greeter) out.
if [[ -f "${REPO_ROOT}/systemd/user-preset/80-nyxus.preset" ]]; then
    install -D -m644 "${REPO_ROOT}/systemd/user-preset/80-nyxus.preset" \
        "${STAGE}/airootfs/etc/systemd/user-preset/80-nyxus.preset"
    mapfile -t _uunits < <(awk '$1=="enable"{print $2}' "${REPO_ROOT}/systemd/user-preset/80-nyxus.preset")
    for _u in "${_uunits[@]}"; do
        [[ -f "${STAGE}/airootfs/etc/systemd/user/${_u}" ]] \
            || die "80-nyxus.preset enables ${_u}, which systemd/user does not ship"
        # The unit that actually runs: a .timer or .path starts its Unit= (default: the .service of the same name).
        # (T-0034 / PRP-0032: this used to map only .timer, so nyxus-sound-refresh.path was checked against
        # itself — no ExecStart, always "fine" — while its service ran from %h/.local/bin.)
        _svc="${_u}"
        case "${_u}" in
            *.timer|*.path)
                _svc="$(sed -n 's/^Unit=[[:space:]]*//p' "${STAGE}/airootfs/etc/systemd/user/${_u}" | tail -n 1)"
                [[ -n "${_svc}" ]] || _svc="${_u%.*}.service" ;;
        esac
        _svcf="${STAGE}/airootfs/etc/systemd/user/${_svc}"
        [[ -f "${_svcf}" ]] || die "${_u} starts ${_svc}, which systemd/user does not ship"
        if grep -qE '^Exec[A-Za-z]*=[-@:+!]*%h/\.(nyxus|local/bin)/' "${_svcf}"; then
            die "${_svc} (started by ${_u}) runs from %h/.nyxus or %h/.local/bin, which a new user does not have"
        fi
        # ExecSearchPath= also BECOMES the service's PATH when the unit sets none (systemd.exec(5)): without /usr/bin
        # every `#!/usr/bin/env python3|bash` tool exits 127, and so does every pactl/qs it runs (VER-0073).
        if grep -q '^ExecSearchPath=' "${_svcf}" && ! grep -qE '^Environment=(.*[[:space:]])?"?PATH=' "${_svcf}"; then
            [[ ":$(sed -n 's/^ExecSearchPath=//p' "${_svcf}" | paste -sd: -):" == *":/usr/bin:"* ]] \
                || die "${_svc} sets ExecSearchPath without /usr/bin and no Environment=PATH: its PATH would have no /usr/bin"
        fi
        # A nyxus tool comes only from repo/bin (staged to /usr/local/bin above). Absolute: it must be staged.
        # Bare (found through ExecSearchPath, or systemd's default path without one): /usr/local/bin must be
        # searched, before any %h dir (a new user has none), and hold it.
        _cmd="$(sed -n 's/^ExecStart=[-@:+!]*\([^ ]*\).*/\1/p' "${_svcf}" | head -n 1)"
        case "${_cmd}" in
            /usr/local/bin/*)
                [[ -x "${STAGE}/airootfs${_cmd}" ]] || die "${_svc} runs ${_cmd}, which is not staged" ;;
            nyxus-*)
                _esp="$(sed -n 's/^ExecSearchPath=//p' "${_svcf}" | paste -sd: -)"
                [[ -n "${_esp}" ]] || _esp="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin"
                _first=""; IFS=: read -r -a _dirs <<<"${_esp}"
                for _d in "${_dirs[@]}"; do [[ "${_d}" == /* ]] && { _first="${_d}"; break; }; done
                [[ "${_esp}" == *"/usr/local/bin"* && "${_first}" == /usr/local/* ]] \
                    || die "${_svc} runs '${_cmd}' through ExecSearchPath=${_esp}: a new user's first match must be /usr/local/bin"
                [[ -x "${STAGE}/airootfs/usr/local/bin/${_cmd}" ]] \
                    || die "${_svc} runs '${_cmd}', which is not staged in /usr/local/bin" ;;
        esac
    done
    systemctl --root="${STAGE}/airootfs" --global enable "${_uunits[@]}" >/dev/null 2>&1 \
        || die "systemctl --global enable failed for the nyxus user units"
    for _u in "${_uunits[@]}"; do
        compgen -G "${STAGE}/airootfs/etc/systemd/user/*.wants/${_u}" >/dev/null \
            || die "${_u} was not enabled globally"
    done
    log "enabled ${#_uunits[@]} nyxus user units globally (80-nyxus.preset)"
else
    die "systemd/user-preset/80-nyxus.preset is missing — new users would get no background services"
fi
# ══ THE OPEN/SAVE DIALOG (T-0034 / PRP-0032) ═══════════════════════════
# Nyxus Files answers xdg-desktop-portal's FileChooser (repo/portals): nyxus.portal declares the backend,
# /etc/xdg-desktop-portal/{hyprland-,}portals.conf prefers it (gtk as the fallback). It used to live only in the
# owner's ~/.local/share and ~/.config, so a fresh install got the GTK dialog. Gate: the backend's tool is staged
# and its unit is enabled globally (a preferred backend that never runs only slows every dialog down).
if [[ -f "${REPO_ROOT}/portals/nyxus.portal" ]]; then
    [[ -x "${STAGE}/airootfs/usr/local/bin/nyxus-portal-filechooser" ]] \
        || die "portals/nyxus.portal needs nyxus-portal-filechooser, which is not staged in /usr/local/bin"
    compgen -G "${STAGE}/airootfs/etc/systemd/user/*.wants/nyxus-portal-filechooser.service" >/dev/null \
        || die "portals/nyxus.portal needs nyxus-portal-filechooser.service enabled (80-nyxus.preset)"
    install -D -m644 "${REPO_ROOT}/portals/nyxus.portal" \
        "${STAGE}/airootfs/usr/share/xdg-desktop-portal/portals/nyxus.portal"
    install -d "${STAGE}/airootfs/etc/xdg-desktop-portal"
    for _pc in "${REPO_ROOT}"/portals/*portals.conf; do
        [[ -f "${_pc}" ]] || continue
        grep -q '/home/' "${_pc}" && die "portals/$(basename "${_pc}") contains a home path"
        install -m644 "${_pc}" "${STAGE}/airootfs/etc/xdg-desktop-portal/"
    done
    [[ -f "${STAGE}/airootfs/etc/xdg-desktop-portal/portals.conf" ]] || die "portals/portals.conf is missing"
    log "staged the Nyxus Files portal (nyxus.portal + /etc/xdg-desktop-portal/*portals.conf)"
else
    die "portals/nyxus.portal is missing — a fresh install would get the GTK Open/Save dialog"
fi
if [[ -d "${REPO_ROOT}/systemd/system" ]]; then
    for _unit in "${REPO_ROOT}/systemd/system"/*; do
        [[ -f "${_unit}" ]] || continue
        _dst="${STAGE}/airootfs/etc/systemd/system/$(basename "${_unit}")"
        _prof="${PROFILE_SRC:-${REPO_ROOT}/iso-builder/profile}/airootfs/etc/systemd/system/$(basename "${_unit}")"
        if [[ -f "${_prof}" ]] && ! cmp -s "${_prof}" "${_unit}"; then
            die "systemd/system/$(basename "${_unit}") differs from the profile copy — reconcile the two"
        fi
        install -D -m644 "${_unit}" "${_dst}"
    done
    log "staged repo systemd/system → /etc/systemd/system"
fi
# m-21: the login-look socket must be ENABLED on the image, or the root helper is dead weight and
# nyxus-publish-look silently has nothing to talk to.
_look_link="${STAGE}/airootfs/etc/systemd/system/sockets.target.wants/nyxus-look.socket"
[[ -L "${_look_link}" && -f "${STAGE}/airootfs/etc/systemd/system/nyxus-look.socket" ]] \
    || die "nyxus-look.socket is not enabled on the image (sockets.target.wants link missing)"
# A home path of any account but the live one (nyx). The account doing THIS bake is worked out, and looked for in
# the whole staged root, by iso-builder/bake-refuse.sh in the hard-rule gates below.
# -r, not -R: the units enabled above are links that lead nowhere here; grep -R then ends with 2, and a leak it had
# found did not stop the bake. What was found decides, not an exit code.
_homes="$(grep -rIhoE '/home/[A-Za-z_][A-Za-z0-9_.-]*' \
        "${STAGE}/airootfs/etc/skel/.config/nyxus" "${STAGE}/airootfs/etc/systemd/user" 2>/dev/null | grep -vx '/home/nyx' | sort -u || true)"
[[ -z "${_homes}" ]] || die "a home path of another account leaked into skel/nyxus or the user units: ${_homes//$'\n'/ }"

# Parse the staged CSS with GTK's own parser and confirm every url() and
# @import resolves inside the staged tree. This is the check that catches the
# class of bug that made this item necessary: the committed stylesheet carried
# an absolute path into the author's home directory, which parsed perfectly and
# simply never drew anywhere else.
if [[ -x "${REPO_ROOT}/scripts/check-gtk-css.py" ]]; then
    if ! "${REPO_ROOT}/scripts/check-gtk-css.py" \
            "${STAGE}/airootfs/etc/skel/.config"; then
        die "staged GTK stylesheets failed validation"
    fi
fi

# ── the pictures the system opens by name ─────────────────────────────────
# The power menu, the screensaver, the live wallpaper's fallback, the lock card and the login screen open their picture at
# /usr/share/backgrounds/nyxus/<name>, because it must be there for every account. Only the login wall was ever staged,
# so on a fresh install the others opened nothing (PRP-0092). The list is read from the code that opens them: a name
# somebody adds later is staged too, and one this repo has no picture for stops the bake.
_wall_src=()
for _d in bin libexec opt quickshell wlogout greeter iso-builder/profile/airootfs; do
    [[ -d "${REPO_ROOT}/${_d}" ]] && _wall_src+=("${REPO_ROOT}/${_d}")
done
_walls="$(grep -rhoE --exclude-dir=archive --exclude-dir=tests --exclude-dir=__pycache__ \
    '/usr/share/backgrounds/nyxus/[A-Za-z0-9._-]+\.(png|jpe?g|webp)' "${_wall_src[@]}" | sort -u)" \
    || die "no code names a picture in /usr/share/backgrounds/nyxus any more — if that is right, take this step out"
_wall_n=0
while IFS= read -r _w; do
    [[ -f "${REPO_ROOT}/hypr/walls/${_w##*/}" ]] \
        || die "the shipped code opens ${_w}, and hypr/walls has no ${_w##*/}"
    _no="$("${REPO_ROOT}/iso-builder/check-picture.py" "${REPO_ROOT}/hypr/walls/${_w##*/}")" \
        || die "the shipped code opens ${_w}, and that is no picture: ${_no:-check-picture.py did not run}"
    install -D -m644 "${REPO_ROOT}/hypr/walls/${_w##*/}" "${STAGE}/airootfs${_w}"
    _wall_n=$((_wall_n + 1))
done <<< "${_walls}"
[[ -s "${STAGE}/airootfs/usr/share/backgrounds/nyxus/nyxus-login-wall.png" ]] \
    || die "the login screen's own picture (hypr/walls/nyxus-login-wall.png) was not staged"
log "staged ${_wall_n} picture(s) the system opens by name → /usr/share/backgrounds/nyxus"

# A value as sed's replacement text takes it literally. A branch name is the case that bit (T-0042 F-D1-11):
# `ship/main-1217` holds the `/` delimiter, sed refused the expression and `set -e` ended the bake with no word of
# its own. git also allows `&` (sed's "the matched text") and `\` in branch names, so all three are escaped.
sed_lit() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\//\\/}"; s="${s//&/\\&}"; printf '%s' "$s"; }
stamp() {
    local file="$1"
    [[ -f "${file}" ]] || die "missing stamp target: ${file}"
    sed -i \
        -e "s/@ISO_DATE@/$(sed_lit "${ISO_DATE}")/g" \
        -e "s/@ISO_NAME@/$(sed_lit "nyxus-suxyn-${ISO_DATE}-x86_64.iso")/g" \
        -e "s/@GIT_COMMIT@/$(sed_lit "${GIT_COMMIT}")/g" \
        -e "s/@GIT_BRANCH@/$(sed_lit "${GIT_BRANCH}")/g" \
        -e "s/@BUILD_TIME@/$(sed_lit "${BUILD_TIME}")/g" \
        "${file}"
    # THE GUARD USED TO READ ONLY '@[A-Z_]*@' AND THAT IS WHY IT NEVER FIRED.
    # Until 2026-09-18 every stamp target was written with UNDERSCORE
    # placeholders -- /etc/nyxus-build carried __ISO_NAME__, __STAMP__,
    # __COMMIT__, __BRANCH__ and /etc/os-release carried __BUILD_ID__,
    # __ISO_DATE__ -- while the sed above only ever matched @AT@ form. The two
    # sets did not share a single token, so sed replaced nothing, the guard
    # looked for a shape that was never present, and the bake sailed past.
    # Shipped result, confirmed on the 2026.09.18 ISO: /etc/nyxus-build said
    # "source commit : __COMMIT__" -- the one file whose stated job is to tell
    # you whether you are booting a stale image, structurally unable to.
    # Both forms are checked now, so either spelling fails the bake loudly.
    if grep -qE '@[A-Z_]+@|__[A-Z_]+__' "${file}"; then
        die "unsubstituted stamp token in ${file}: $(grep -oE '@[A-Z_]+@|__[A-Z_]+__' "${file}" | sort -u | tr '\n' ' ')"
    fi
}

stamp "${STAGE}/airootfs/etc/os-release"
stamp "${STAGE}/airootfs/etc/nyxus-build"
# The slideshow's slide-1 tagline carries @ISO_DATE@. It is stamped HERE and
# not beside the branding rsync at line ~215 because stamp() is not defined
# until this point in the file -- calling it earlier is a "command not found"
# mid-bake. Observed shipping wrong on 2026.09.18: slide 1 read "2026.09.02".
stamp "${STAGE}/airootfs/etc/calamares/branding/nyxus/show.qml"
sed -i "s/^iso_version=.*/iso_version=\"${ISO_DATE}\"/" "${STAGE}/profiledef.sh"

# ── HARD RULE gates (fail the bake, do not ship a one-chassis ISO) ─────────
ROOT="${STAGE}/airootfs"

if [[ -e "${ROOT}/etc/mkinitcpio.conf.d/20-nyxus-hardware.conf" ]]; then
    die "20-nyxus-hardware.conf is install-time only — remove it from the ISO profile"
fi

if grep -RIl --exclude-dir=branding -E '^[[:space:]]*monitor[[:space:]]*=[[:space:]]*eDP-1' \
    "${ROOT}" >/dev/null 2>&1; then
    die "active eDP-1 monitor pin found — ISO default must be monitor = , preferred, auto, 1"
fi

# Nothing of the person or the machine doing this bake: account, home folder, host name, or an entry of their
# private list (that is where a weather location belongs). Who that is gets worked out now, not written here (T-0061; the rules and the list are in bake-refuse.sh).
. "${SCRIPT_DIR}/bake-refuse.sh"
log "$(nyx_bake_refuse_summary "${REPO_ROOT}")"
if ! _refused="$(nyx_bake_refuse_scan "${ROOT}" "${REPO_ROOT}")"; then
    while IFS= read -r _line; do printf 'build-iso:   %s\n' "${_line}" >&2; done <<< "${_refused}"
    die "the staged image was refused: it holds something of the person or machine doing this bake, or that could not be checked (see the lines above)"
fi
log "nothing of the baking account or machine is in the staged image"

if [[ -d "${ROOT}/etc/NetworkManager/system-connections" ]] && \
   compgen -G "${ROOT}/etc/NetworkManager/system-connections/*" >/dev/null 2>&1; then
    die "Wi-Fi/system-connections leaked into the image"
fi

# Live MODULES must be the common GPU set (or empty). Fail if it is only
# the baker's amdgpu+nvidia pair without i915.
live_mods="$(grep -E '^MODULES=' "${ROOT}/etc/mkinitcpio.conf.d/archiso.conf" "${ROOT}/etc/mkinitcpio.conf" 2>/dev/null || true)"
if echo "${live_mods}" | grep -q 'amdgpu' && echo "${live_mods}" | grep -q 'nvidia' && ! echo "${live_mods}" | grep -q 'i915'; then
    die "live MODULES looks like this Alienware (amdgpu+nvidia, no i915) — use the common GPU set"
fi
if grep -E '^HOOKS=' "${ROOT}/etc/mkinitcpio.conf.d/archiso.conf" | grep -q autodetect; then
    die "live archiso.conf must not use autodetect (that would bake the host's modules)"
fi

# NVIDIA-only env must not be the only /etc path.
if grep -RIl --include='*.conf' -E '^[[:space:]]*(LIBVA_DRIVER_NAME|__GLX_VENDOR_LIBRARY_NAME)=' \
    "${ROOT}/etc/environment.d" "${ROOT}/etc/environment" >/dev/null 2>&1; then
    die "NVIDIA-only LIBVA/GLX env in /etc — session-start must detect per machine"
fi

[[ -x "${ROOT}/usr/local/bin/nyxus-hwdetect" ]] || die "nyxus-hwdetect not staged"
[[ -x "${ROOT}/usr/local/bin/nyxus-hwsetup" ]] || die "nyxus-hwsetup not staged — install-time hardware setup would not run"
[[ -f "${ROOT}/etc/udev/rules.d/80-nyxus-legacy-nvidia.rules" ]] || die "legacy NVIDIA udev rule not staged — GTX 10xx cards would get no driver on the stick"
[[ -x "${ROOT}/usr/local/bin/nyxus-hwcaps" ]] || die "nyxus-hwcaps not staged"
[[ -f "${ROOT}/etc/calamares/settings.conf" ]] || die "Calamares settings.conf not staged"
[[ -f "${ROOT}/etc/calamares/modules/shellprocess_initramfs.conf" ]] || die "shellprocess@initramfs missing"
grep -q 'nyxus-fde-wire' "${ROOT}/etc/calamares/modules/shellprocess_initramfs.conf" \
    || die "shellprocess@initramfs does not run nyxus-fde-wire — a manual LUKS root would not unlock"

# ── the keyboard that passwords are typed with (T-0137) ───────────────────
# Without one of these the installer still runs, and somebody ends up with a password nothing can take.
for _f in etc/calamares/modules/{shellprocess_keyboard,notesqml_diskkeys,notesqml_passwordkeys}.conf \
          etc/initcpio/install/nyxus-us-passphrase \
          usr/local/bin/nyxus-install-keymap etc/systemd/system/multi-user.target.wants/nyxus-live-keymap.service \
          $(sed -n 's/^qmlFilename: *"\{0,1\}\/\([^" ]*\)"\{0,1\} *$/\1/p' "${ROOT}"/etc/calamares/modules/notesqml_*.conf) \
          etc/calamares/nyxus/InstallKeys.qml; do
    [[ -e "${ROOT}/${_f}" || -L "${ROOT}/${_f}" ]] || die "/${_f} is not staged — the installer would not say, or not keep, which keyboard types a password"
done
[[ "$(grep -cE '^ *- *notesqml@(diskkeys|passwordkeys) *$' "${ROOT}/etc/calamares/settings.conf")" == 2 ]] \
    || die "settings.conf does not show both keyboard pages (notesqml@diskkeys, notesqml@passwordkeys)"
grep -q 'nyxus-install-keymap initramfs' "${ROOT}/etc/calamares/modules/shellprocess_initramfs.conf" \
    || die "shellprocess@initramfs does not run nyxus-install-keymap — the start-up image would ask for the disk passphrase with another keyboard"

# ── ORPHANED CALAMARES MODULE CONFIGS ──────────────────────────────────────
# A shellprocess_<id>.conf that is never declared in `instances:` is dead
# weight that reads like a working feature. shellprocess_hibernate.conf was
# exactly that: the installer offered "Swap (with Hibernate)", partition.conf
# documented that `nyxus-hibernate --setup` resizes the 512 MiB swapfile the
# fstab module hardcodes, and the step was never instantiated — so hibernation
# silently did not work and nothing said why.
#
# shellprocess_fdeprep.conf is deliberately dormant: the "Encrypt system"
# checkbox is OFF by the owner's ruling (WIP-585, partition.conf:37), so the
# FDE path is infrastructure kept for when encryption is wired for real. It is
# listed here so it stays a decision rather than an oversight.
_cal_dormant=" fdeprep "
_orphans=()
for _cfg in "${ROOT}"/etc/calamares/modules/shellprocess_*.conf; do
    [[ -e "${_cfg}" ]] || continue
    _id="$(basename "${_cfg}" .conf)"; _id="${_id#shellprocess_}"
    [[ "${_cal_dormant}" == *" ${_id} "* ]] && continue
    grep -qE "^\s*config:\s*shellprocess_${_id}\.conf\s*$" \
        "${ROOT}/etc/calamares/settings.conf" || _orphans+=("${_id}")
done
if (( ${#_orphans[@]} )); then
    die "Calamares module configs exist but are never instantiated: ${_orphans[*]}"
fi
log "calamares guard: every shellprocess config is instantiated or declared dormant"

# ── NO SHELL VARIABLES IN AN INSTALLER COMMAND (T-0008) ────────────────────
# Calamares expands every $word and ${word} in a shellprocess command (and in
# its environment lines) BEFORE the shell sees it, knows only ROOT, USER, LANG
# and gs[key], and fails the whole install on any other name. The 2026-12-19
# rehearsal install of the release image stopped at shellprocess@initramfs
# with "Missing variables are: rc,rc,rc": a shell `rc=$?; [ $rc = 0 ]` that no
# gate read the way Calamares reads it. $? and $(...) are not names and pass.
# Parsed as YAML, like Calamares does: a `#` line inside a block scalar is
# command text, not a comment.
_cal_vars=$(python3 -I - "${ROOT}"/etc/calamares/modules/shellprocess*.conf <<'PY'
import re, sys, yaml
KNOWN = {"ROOT", "USER", "LANG"}
bad = []
for path in sys.argv[1:]:
    name = path.rsplit("/", 1)[-1]
    try:
        with open(path, encoding="utf-8") as f:
            doc = yaml.safe_load(f) or {}
    except (OSError, yaml.YAMLError) as e:
        bad.append(f"{name}: cannot be read as YAML: {e}")
        continue
    script = doc.get("script") or []
    if isinstance(script, (str, dict)):
        script = [script]
    texts = []
    for entry in script:
        cmd = entry.get("command") if isinstance(entry, dict) else entry
        if not isinstance(cmd, str):
            bad.append(f"{name}: a script entry has no command: {entry!r}")
            continue
        texts.append(cmd)
    texts += [e for e in (doc.get("environment") or []) if isinstance(e, str)]
    for text in texts:
        i = 0
        while (i := text.find("$", i)) != -1:
            nxt = text[i + 1:i + 2]
            if nxt == "$":              # $$ is Calamares' escape for a literal dollar
                i += 2
                continue
            if nxt == "{":
                end = text.find("}", i + 2)
                if end == -1:
                    i += 1
                    continue
                var, i = text[i + 2:end], end + 1
            else:
                m = re.match(r"[A-Za-z0-9_]+", text[i + 1:])
                if not m:
                    i += 1
                    continue
                var = m.group(0)
                i += 1 + len(var)
            if not var or var in KNOWN or re.fullmatch(r"gs\[[^\]]+\]", var):
                continue
            first = text.strip().splitlines()[0][:90] if text.strip() else ""
            bad.append(f"{name}: ${var} in: {first}")
print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
) || {
    printf '%s\n' "${_cal_vars}" >&2
    die "a Calamares shellprocess command uses a name Calamares does not define, so the install would stop there (it expands every \$word itself and knows only ROOT, USER, LANG and gs[key]): write the command without shell variables"
}
log "calamares guard: no shellprocess command uses a name Calamares does not define"

# ══ THE INSTALLER'S PACKAGE ════════════════════════════════════════════
#
# packages.x86_64 has said since 2026-07-28 that calamares "is a plain
# binary in [blackarch], which this profile's BUILD-TIME pacman.conf
# already enables". It does not - that file enables [core], [extra] and
# [multilib] and nothing else. calamares is AUR-only, so pacstrap could
# never resolve it, and the bake died deep inside mkarchiso with a
# package error that never named the real cause. Four ISOs shipped with
# no installer for this reason.
#
# tools/build-nyxus-channel.sh builds it into a local pacman repo.
# This injects that repo into the STAGED pacman.conf, which is the copy
# pacstrap reads at bake time. It is deliberately not written into the
# committed profile and not into airootfs/etc/pacman.conf: the live ISO
# and the installed system ship [core] [extra] [multilib] exactly as
# before. The image receives the calamares binary, not the channel.
#
# TrustAll appears here and nowhere else in this project. It applies to
# one directory on the build host that build-nyxus-channel.sh wrote
# minutes earlier, and it never reaches a user's machine.
NYXUS_CHANNEL="${NYXUS_CHANNEL:-/var/tmp/nyxus-channel}"   # not /tmp: wiped on reboot (2026-11-21)
if [[ -f "${NYXUS_CHANNEL}/x86_64/nyxus-channel.db.tar.gz" ]]; then
    if ! grep -q '^\[nyxus-channel\]' "${STAGE}/pacman.conf"; then
        # AHEAD of [core] (T-0008): pacman takes a package from the first repo
        # that has it, and the channel pins the installer's own library. The
        # channel's calamares 3.4.2 was built against kpmcore 26.08 and needs
        # it: kpmcore 26.12 renamed every filesystem id Calamares and its
        # modules compare against ("btrfs" became "Btrfs", "linuxswap" became
        # "Linux swap"), so with Arch's kpmcore an install silently went to
        # ext4 and fstab lost the btrfs subvolumes. Appended after [extra], the
        # channel's kpmcore lost to Arch's and the 2026-12-19 bake shipped an
        # installer that could not start (libkpmcore.so.13 missing).
        _chan_block="# Injected by build-iso.sh for this bake only - see THE INSTALLER'S
# PACKAGE in build-iso.sh. Build-host path, never shipped. Ahead of [core]
# on purpose: the channel's packages win over the same names in Arch.
[nyxus-channel]
SigLevel = Optional TrustAll
Server = file://${NYXUS_CHANNEL}/\$arch
"
        awk -v blk="${_chan_block}" '!done && /^\[/ && $0 != "[options]" { print blk; done = 1 } { print } END { if (!done) print blk }' \
            "${STAGE}/pacman.conf" > "${STAGE}/pacman.conf.channel" \
            && mv -- "${STAGE}/pacman.conf.channel" "${STAGE}/pacman.conf" \
            || die "could not add the local channel to the staged pacman.conf"
        log "staged pacman.conf: local channel enabled for this bake, ahead of [core]"
    fi
    _first_repo=$(grep -E '^\[' "${STAGE}/pacman.conf" | grep -v -x -F '[options]' | head -n 1 || true)
    [[ "${_first_repo}" == "[nyxus-channel]" ]] \
        || die "the local channel is not the first repo in the staged pacman.conf (first: ${_first_repo:-none}) — Arch's copy of a package the channel pins would win"
else
    log "no local channel at ${NYXUS_CHANNEL} (tools/build-nyxus-channel.sh builds one)"
fi

# Fail here, by name, instead of twenty minutes later inside pacstrap
# with a message that does not say which package or why.
#
# `pacman -Sp` needs a SYNCED database, and a freshly written channel
# section has never been synced, so asking it first reports "no repo
# provides calamares" while the package is sitting right there. Look at
# the channel directory before falling back to the repo query.
_cal_ok=0
if compgen -G "${NYXUS_CHANNEL}/x86_64/calamares-[0-9]*.pkg.tar."* >/dev/null 2>&1; then
    _cal_ok=1
    log "installer package: calamares supplied by the local channel"
elif pacman -Sp calamares --config "${STAGE}/pacman.conf" >/dev/null 2>&1; then
    _cal_ok=1
    log "installer package: calamares resolves from an enabled repo"
fi
if (( ! _cal_ok )); then
    log "ERROR calamares is in packages.x86_64 but nothing provides it."
    log "ERROR calamares is AUR-only; [blackarch] is NOT enabled in this profile."
    log "ERROR build the local channel first:"
    log "ERROR     sudo tools/build-nyxus-channel.sh ${NYXUS_CHANNEL}"
    die "pacstrap would fail on calamares - stopping before mkarchiso"
fi

# The same early, named failure for the Media player, which the channel
# compiles from this repo (packaging/nyxus-media; ship audit M-16).
if grep -qx 'nyxus-media' "${STAGE}/packages.x86_64"; then
    if compgen -G "${NYXUS_CHANNEL}/x86_64/nyxus-media-[0-9]*.pkg.tar."* >/dev/null 2>&1; then
        log "media player: nyxus-media supplied by the local channel"
    elif pacman -Sp nyxus-media --config "${STAGE}/pacman.conf" >/dev/null 2>&1; then
        log "media player: nyxus-media resolves from an enabled repo"
    else
        log "ERROR nyxus-media is in packages.x86_64 but nothing provides it."
        log "ERROR build the local channel first (it compiles engine/):"
        log "ERROR     sudo tools/build-nyxus-channel.sh ${NYXUS_CHANNEL}"
        die "pacstrap would fail on nyxus-media - stopping before mkarchiso"
    fi
fi

# ══ WHAT THE CHANNEL HOLDS (T-0042 F-D5-09) ════════════════════════════
# The channel is trusted completely (TrustAll above) and its install
# scripts run as root inside the image, so "a file with that name is
# there" is not enough. The player has to be the one THIS tree gives
# (same version rule as the channel builder, asked from it), and every
# package from the channel is named with its sha256 in the build log and
# in the image's /etc/nyxus-build, so a bake can be traced to the files.
if compgen -G "${NYXUS_CHANNEL}/x86_64/nyxus-media-[0-9]*.pkg.tar."* >/dev/null 2>&1; then
    _media_ver="$("${REPO_ROOT}/tools/build-nyxus-channel.sh" --version-of nyxus-media 2>&1)" || _media_ver=""
    if [[ "${_media_ver}" =~ ^[0-9]+\.[0-9]{8}$ ]]; then
        if ! compgen -G "${NYXUS_CHANNEL}/x86_64/nyxus-media-${_media_ver}-1-"*.pkg.tar.* >/dev/null 2>&1; then
            log "ERROR the channel's nyxus-media is not ${_media_ver}, the version this tree gives:"
            ls -1 "${NYXUS_CHANNEL}/x86_64/"nyxus-media-[0-9]*.pkg.tar.* | sed 's#.*/#ERROR     #' >&2
            log "ERROR rebuild it from this tree: tools/build-nyxus-channel.sh ${NYXUS_CHANNEL}"
            die "the local channel's nyxus-media was built from other source - stopping before mkarchiso"
        fi
        log "media player: nyxus-media ${_media_ver} is the version this tree gives"
    else
        log "WARNING cannot tell which nyxus-media version this tree gives (${_media_ver:-no answer}); not checked"
    fi
fi
if [[ -d "${NYXUS_CHANNEL}/x86_64" ]]; then
    if [[ "$(stat -c %u "${NYXUS_CHANNEL}/x86_64")" != 0 ]] || find "${NYXUS_CHANNEL}/x86_64" -maxdepth 0 -perm /022 | grep -q .; then
        log "WARNING ${NYXUS_CHANNEL}/x86_64 can be written by someone other than root; a release bake builds the channel into a root-only folder"
    fi
    {
        printf '\nlocal channel packages (sha256), from %s\n' "${NYXUS_CHANNEL}"
        for _p in "${NYXUS_CHANNEL}/x86_64/"*.pkg.tar.*; do
            [[ -f "${_p}" && "${_p}" != *.sig ]] || continue
            printf '  %s  %s\n' "$(sha256sum < "${_p}" | cut -d' ' -f1)" "${_p##*/}"
        done
    } > "${WORKDIR}/channel-sha256.txt"
    sed 's/^/build-iso: /' "${WORKDIR}/channel-sha256.txt"
    cat "${WORKDIR}/channel-sha256.txt" >> "${STAGE}/airootfs/etc/nyxus-build"
fi

# ══ THE EXEC BITS ══════════════════════════════════════════════════════
#
# Last gate before mkarchiso, because mkarchiso is what breaks this:
# it copies the staged airootfs with --no-preserve=ownership,mode and then
# replays ONLY the paths in profiledef.sh's file_permissions array. Every
# `install -m755` above is discarded. /usr/local/libexec/ was missing from
# that array, so all eleven privileged helpers shipped 0644 and the greeter
# could not authenticate anybody. Nothing reported it.
_execchk="${REPO_ROOT}/scripts/check-exec-bits.py"
if [[ ! -x "${_execchk}" ]]; then
    die "scripts/check-exec-bits.py is missing or not executable — refusing to bake an image whose exec bits nothing verified"
fi
log "checking staged exec bits against profiledef.sh file_permissions"
if ! "${_execchk}" "${STAGE}/profiledef.sh" "${STAGE}/airootfs"; then
    die "staged executables would ship non-executable — see FAIL lines above"
fi

# ══ PRIVATE OVERLAY (opt-in, never for the public image) ═══════════════
#
# NYXUS_OVERLAY names a directory OUTSIDE the repo whose tree is copied over
# the staged airootfs AFTER every gate above has passed, so a private build
# (iso-builder/homebase/build-homebase.sh: Wi-Fi profile, SSH keys, beacon)
# can carry secrets the personal-data gates would rightly refuse in the
# public tree. Its file modes are replayed through profiledef.sh, because
# mkarchiso copies the airootfs with --no-preserve=mode. A private build
# must also set NYXUS_OUTDIR outside the repo, so the image never lands in
# iso-builder/out next to the public one.
if [[ -n "${NYXUS_OVERLAY:-}" ]]; then
    [[ -d "${NYXUS_OVERLAY}" ]] || die "NYXUS_OVERLAY=${NYXUS_OVERLAY} is not a directory"
    case "$(readlink -f "${NYXUS_OVERLAY}")/" in "${REPO_ROOT}"/*) die "NYXUS_OVERLAY must live outside the repo" ;; esac
    [[ -n "${NYXUS_OUTDIR:-}" ]] || die "NYXUS_OVERLAY needs NYXUS_OUTDIR (a private output dir outside the repo)"
    case "$(readlink -f "${NYXUS_OUTDIR}")/" in "${REPO_ROOT}"/*) die "NYXUS_OUTDIR must live outside the repo for a private build" ;; esac
    cp -a "${NYXUS_OVERLAY}/." "${STAGE}/airootfs/"
    _perm=""
    while IFS= read -r -d '' _f; do
        _rel="/${_f#"${NYXUS_OVERLAY}"/}"
        # Directories only when they are not plain 755: archiso applies a
        # directory entry RECURSIVELY, so "/etc/" would flatten /etc/shadow.
        if [[ -d "${_f}" ]]; then
            [[ "$(stat -c '%a' "${_f}")" == 755 ]] && continue
            _rel="${_rel}/"
        fi
        _perm+="  [\"${_rel}\"]=\"0:0:$(stat -c '%a' "${_f}")\""$'\n'
    done < <(find "${NYXUS_OVERLAY}" -mindepth 1 \( -type f -o -type d \) -print0)
    # Append inside the file_permissions=( … ) array of the STAGED profile.
    python3 - "${STAGE}/profiledef.sh" "${_perm}" <<'PY'
import sys, re
p, add = sys.argv[1], sys.argv[2]
s = open(p).read()
m = re.search(r"file_permissions=\(\n(.*?)\n\)", s, re.S)
s = s[:m.end(1)] + "\n" + add.rstrip("\n") + s[m.end(1):]
open(p, "w").write(s)
PY
    log "PRIVATE overlay applied from ${NYXUS_OVERLAY} — this image is NOT the public one"
fi

# ══ WHO CAN READ THE PASSWORD FILES (T-0104) ═══════════════════════════
#
# The other half of the exec-bit problem. The same dropped modes that made
# helpers non-executable made /etc/shadow and /etc/gshadow 0644, on the
# image and on every install from it, and nothing said so. This works out
# the mode and owner each sensitive path will have: password files, sudoers,
# polkit, ssh, NetworkManager connections, /root. It runs after the private
# overlay because that adds files and file_permissions entries of its own.
# The finished image is checked again below, so its reader is asked for here,
# before the long part of the bake.
_posturechk="${REPO_ROOT}/scripts/check-posture.py"
if [[ ! -x "${_posturechk}" ]]; then
    die "scripts/check-posture.py is missing or not executable — refusing to bake an image whose password file modes nothing verified"
fi
command -v unsquashfs >/dev/null 2>&1 \
    || die "unsquashfs (squashfs-tools) is missing — the finished image's file modes could not be checked"
log "checking the modes of password, sudo, polkit, ssh and network files"
if ! "${_posturechk}" "${STAGE}/profiledef.sh" "${STAGE}/airootfs"; then
    die "the image would ship sensitive files with unsafe modes — see FAIL lines above"
fi

log "mkarchiso  work=${WORKDIR}/work  out=${OUTDIR}  date=${ISO_DATE}  commit=${GIT_COMMIT}"
log "kernel: stock linux + full linux-firmware; any typical PC"
log "will not upload to GitHub"

mkarchiso -v -w "${WORKDIR}/work" -o "${OUTDIR}" "${STAGE}"

# ══ THE BOOT FILES ═════════════════════════════════════════════════════
#
# The first ISO that ever finished did not boot. systemd-boot stopped at
# "Error preparing initrd: Not found" and fell through to PXE, because both
# loader entries listed
#
#     initrd /suxyn/boot/intel-ucode.img
#     initrd /suxyn/boot/amd-ucode.img
#
# and mkarchiso ships neither. It has not needed to for years: the
# mkinitcpio [microcode] hook puts AuthenticAMD.bin and GenuineIntel.bin
# in the early uncompressed CPIO at the front of initramfs-linux.img, so
# the separate images stopped being produced. The entries were still
# written for the old layout, and so were both syslinux configs - nine
# references across four files, on every firmware path the ISO offers.
#
# This is the twelfth instance of the one defect this audit keeps finding:
# the repo referencing something it does not ship. Every earlier instance
# degraded quietly - a fallback icon, a stock cursor, a dead button. This
# one is the first that made the product not start at all, which is the
# whole argument for checking it here rather than trusting the profile.
#
# So: read the finished ISO and confirm every path its own boot entries
# name is really inside it. bsdtar reads ISO9660 directly, so this needs
# no loop device, no mount and no root beyond what the bake already has.
_check_boot_files() {
    local iso="$1" listing missing=0 ref
    command -v bsdtar >/dev/null 2>&1 || { log "WARN  bsdtar absent - cannot verify boot files"; return 0; }

    listing="$(bsdtar -tf "${iso}" 2>/dev/null)" || { log "WARN  could not read ${iso}"; return 0; }
    [[ -n "${listing}" ]] || { log "WARN  empty ISO listing - not verifying boot files"; return 0; }

    # Every path named by a loader entry (linux/initrd) or a syslinux
    # LINUX/INITRD line, with the PXE "::" prefix and comma lists handled.
    while read -r ref; do
        [[ -n "${ref}" ]] || continue
        if ! grep -qxF "${ref#/}" <<<"${listing}"; then
            log "ERROR boot entry references a file the ISO does not contain: /${ref#/}"
            missing=1
        fi
    done < <(
        {
            grep -hiE '^[[:space:]]*(linux|initrd)[[:space:]]' \
                "${STAGE}/efiboot/loader/entries"/*.conf 2>/dev/null |
                awk '{print $2}'
            grep -hiE '^[[:space:]]*(LINUX|INITRD)[[:space:]]' \
                "${STAGE}/syslinux"/*.cfg 2>/dev/null |
                cut -d' ' -f2- | tr ',' '\n'
        } | sed 's|^::||; s|^[[:space:]]*//*|/|; s|[[:space:]]*$||' |
            sed "s|%INSTALL_DIR%|${INSTALL_DIR:-suxyn}|g; s|%ARCH%|x86_64|g" |
            grep -v '%' | sort -u
    )

    (( missing == 0 )) || die "the ISO would not boot - boot entries name files it does not ship"
    log "boot files: every path the loader and syslinux entries name is present in the ISO"
}
_check_boot_files "${OUTDIR}/nyxus-suxyn-${ISO_DATE}-x86_64.iso"

# ══ FILE MODES IN THE IMAGE WE ACTUALLY BUILT (T-0104) ═════════════════
#
# The staged check above works out what mkarchiso will do. Packages and
# customize_airootfs.sh then write to the same files (chpasswd rewrites
# shadow and leaves a shadow- backup), so read the modes back from the
# finished squashfs. It lists names, modes and owners only, no contents.
_sfs="${WORKDIR}/work/iso/${INSTALL_DIR:-suxyn}/x86_64/airootfs.sfs"
_sfs_list="${WORKDIR}/airootfs-modes.txt"
[[ -s "${_sfs}" ]] || die "no finished image at ${_sfs} — its file modes could not be checked"
if ! unsquashfs -lls "${_sfs}" > "${_sfs_list}"; then
    die "unsquashfs could not list ${_sfs} — its file modes could not be checked"
fi
if ! "${_posturechk}" --image "${_sfs_list}"; then
    die "the finished image has sensitive files with unsafe modes — see FAIL lines above. Do not publish it"
fi

# ══ DNS IN THE IMAGE WE ACTUALLY BUILT ═════════════════════════════════
#
# check-resolver.py runs above, and it reads the profile. That is where the
# original defect lived and it is the right place to catch what we put
# there, but the profile is only half of what lands on the image: pacstrap
# installs ~1500 packages into the same /etc, and any of them can ship,
# replace or relink these files. A profile that is provably clean can still
# produce an image that cannot resolve a name, and check-resolver.py cannot
# see that -- it is reading a different tree.
#
# So this reads the airootfs, on the same principle as _check_boot_files
# above: verify the artifact, not the recipe. mkarchiso only deletes the
# pacstrap directory when it is given -r, and the call above does not give
# it, so the tree is still here. If that ever changes this fails loudly
# rather than skipping, because a check that silently does nothing when its
# input moves is the thing this whole file keeps trying to stamp out.
_AIROOTFS="${WORKDIR}/work/x86_64/airootfs"
if [[ -x "${REPO_ROOT}/scripts/check-image-dns.py" ]]; then
    if [[ -d "${_AIROOTFS}/etc" ]]; then
        if ! _dns_out=$("${REPO_ROOT}/scripts/check-image-dns.py" "${_AIROOTFS}" 2>&1); then
            printf '%s\n' "${_dns_out}" >&2
            die "the built image's DNS is broken — see the failures above"
        fi
        log "  ${_dns_out##*$'\n'}"
    else
        die "airootfs is gone from ${_AIROOTFS} — the image DNS check could not run (was mkarchiso given -r?)"
    fi
else
    die "scripts/check-image-dns.py is missing — the built image's DNS would go unchecked"
fi

# The live user's passwordless sudo is a filename-ordering property, not a
# file-contents property: the grant can be present, correct, mode 0440 and
# accepted by `visudo -c` while a later-sorting file quietly overrides it.
# That is not something reading the profile can see, because `nyx` is put
# into wheel at build time, so it runs here against the built tree for the
# same reason the DNS check above does.
if [[ -x "${REPO_ROOT}/scripts/check-sudoers-order.py" ]]; then
    if [[ -d "${_AIROOTFS}/etc" ]]; then
        if ! _sudo_out=$("${REPO_ROOT}/scripts/check-sudoers-order.py" "${_AIROOTFS}" 2>&1); then
            printf '%s\n' "${_sudo_out}" >&2
            die "the live user's sudo rules do not do what they say — see above"
        fi
        log "  ${_sudo_out##*$'\n'}"
    else
        die "airootfs is gone from ${_AIROOTFS} — the sudo order check could not run (was mkarchiso given -r?)"
    fi
else
    die "scripts/check-sudoers-order.py is missing — the live sudo grant would go unchecked"
fi

# ══ THE PINNED HYPRLAND MUST LINK IN THE IMAGE WE BUILT ══════════════════
#
# The 0.56.2 pin links system libraries as well as its private ones, and
# Arch moves those on. libjxl went 0.12 -> 0.13 (SONAME bump) after the pin
# was assembled, and the first ISO baked on current mirrors carried a
# Hyprland that could not start: the live autologin fell back to the
# greeter and an install would have had no desktop. Every gate above passed,
# because they read the repo, not what pacstrap put next to the binary.
#
# So resolve every pinned ELF inside the built airootfs, with the same
# LD_LIBRARY_PATH the /usr/local/bin wrappers set. Any "not found" fails
# the bake. Remove with the rest of the HYPRLAND PIN block.
if [[ -d "${_AIROOTFS}/opt/hyprland-0.56.2" ]]; then
    _hmiss=""
    for _elf in "${_AIROOTFS}"/opt/hyprland-0.56.2/bin/* "${_AIROOTFS}"/opt/hyprland-0.56.2/lib/*.so.*; do
        [[ -L "${_elf}" ]] && continue
        _rel="/${_elf#"${_AIROOTFS}"/}"
        _out=$(chroot "${_AIROOTFS}" /usr/bin/env -i LD_LIBRARY_PATH=/opt/hyprland-0.56.2/lib \
               /usr/bin/ldd "${_rel}" 2>&1) || { _hmiss+="${_rel}: ldd failed: ${_out}"$'\n'; continue; }
        if grep -q 'not found' <<<"${_out}"; then
            _hmiss+="${_rel}:"$'\n'"$(grep 'not found' <<<"${_out}")"$'\n'
        fi
    done
    if [[ -n "${_hmiss}" ]]; then
        printf '%s' "${_hmiss}" >&2
        die "the pinned Hyprland 0.56.2 cannot load in the built image — bundle the missing SONAMEs in opt/hyprland-0.56.2/lib"
    fi
    log "  pinned Hyprland 0.56.2: every ELF resolves in the built image"
else
    die "airootfs has no /opt/hyprland-0.56.2 — the pin link check could not run"
fi

# ══ THE INSTALLER'S KEYBOARD PAGES (T-0137) ═════════════════════════════
# The installer's two keyboard pages are QML (T-0137). A calamares built without its QML modules refuses settings.conf
# as a whole, so nothing could be installed.
[[ -d "${_AIROOTFS}/usr/lib/calamares/modules/notesqml" ]] \
    || die "the image's calamares has no notesqml module, which the two keyboard pages need: the installer would not start"

# ══ QUICKSHELL AND QT ARE ONE PAIR (T-0137) ════════════════════════════
# Quickshell is the login screen, the lock screen and the whole shell, and it uses Qt's private interfaces, which Qt
# keeps only within one exact version. The image takes whatever pair Arch has that day. The 2026-12-19 one had a
# quickshell built for 6.12.0 on Qt 6.12.1, and its log said "This is likely to cause crashes" (PRP-0116). The built image's own
# quickshell is asked, so nothing here has to know how the package was made.
_qs_out="$(chroot "${_AIROOTFS}" /usr/bin/env -i /usr/bin/qs --version -v 2>&1)" \
    || die "quickshell in the built image does not start: ${_qs_out}"
_qt_pair="$(sed -nE 's/^[[:space:]]*Qt: ([0-9.]+) \(built against ([0-9.]+)\).*/\1 \2/p' <<< "${_qs_out}" | head -n1)"
read -r _qt_run _qt_built <<< "${_qt_pair}" || true
[[ -n "${_qt_run:-}" && -n "${_qt_built:-}" ]] \
    || die "cannot read which Qt the image's quickshell was built for; \`qs --version -v\` said: ${_qs_out}"
if [[ "${_qt_run}" == "${_qt_built}" ]]; then
    log "  quickshell was built for the image's Qt ${_qt_run}"
elif [[ "${_qt_run%.*}" == "${_qt_built%.*}" && "${NYXUS_ALLOW_QT_PATCH_MISMATCH:-}" == "${_qt_built}:${_qt_run}" ]]; then
    log "  WARNING: quickshell was built for Qt ${_qt_built} and runs on ${_qt_run}; allowed by NYXUS_ALLOW_QT_PATCH_MISMATCH. Test the login screen, the lock and the shell of THIS image before anyone gets it"
else
    die "the image's quickshell was built for Qt ${_qt_built} but the image has Qt ${_qt_run}: the login screen, the lock and the shell can crash. Bake again once Arch has rebuilt quickshell, or put a quickshell built for ${_qt_run} into the local channel. See docs/ISO.md, \"quickshell and Qt\""
fi

# ══ THE LOCAL CHANNEL'S PROGRAMS MUST LINK IN THE IMAGE WE BUILT (T-0008) ══
#
# The same failure as the Hyprland pin above, one layer over. The channel's
# calamares 3.4.2-2 was built on Nov 21 against kpmcore 26.08.3 (libkpmcore.so.13);
# Arch moved kpmcore to 26.12 (libkpmcore.so.14), pacstrap installed that, and
# the first release bake (eef728b0) shipped an installer that could not start:
# "libkpmcore.so.13: cannot open shared object file". Every gate passed and the
# image verified and signed, because nothing looked at what the channel's own
# binaries link against in the image. A channel package is built once and kept;
# the repo moves under it. So: every ELF file every channel package installs is
# resolved inside the built airootfs, and any "not found" fails the bake.
[[ -d "${NYXUS_CHANNEL:-}/x86_64" ]] || die "no local channel at ${NYXUS_CHANNEL:-<unset>} — the channel link check could not run"
command -v bsdtar >/dev/null 2>&1 || die "bsdtar (libarchive) is missing — the channel link check could not run"
_cmiss=""; _cn=0
for _pkg in "${NYXUS_CHANNEL}"/x86_64/*.pkg.tar.*; do
    [[ "${_pkg}" == *.sig ]] && continue
    _list=$(bsdtar -tf "${_pkg}") || die "cannot list ${_pkg}"
    while IFS= read -r _p; do
        [[ -z "${_p}" || "${_p}" == .* || "${_p}" == */ ]] && continue
        _elf="${_AIROOTFS}/${_p}"
        [[ -f "${_elf}" && ! -L "${_elf}" ]] || continue
        [[ "$(head -c4 -- "${_elf}" | tr -d '\0')" == $'\x7f'ELF ]] || continue
        _cn=$((_cn + 1))
        if ! _out=$(chroot "${_AIROOTFS}" /usr/bin/env -i /usr/bin/ldd "/${_p}" 2>&1); then
            grep -q 'not a dynamic executable' <<<"${_out}" && continue    # static: nothing to resolve
            _cmiss+="/${_p}: ldd failed: ${_out}"$'\n'; continue
        fi
        if grep -q 'not found' <<<"${_out}"; then
            _cmiss+="/${_p} (${_pkg##*/}):"$'\n'"$(grep 'not found' <<<"${_out}")"$'\n'
        fi
    done <<<"${_list}"
done
if [[ -n "${_cmiss}" ]]; then
    printf '%s' "${_cmiss}" >&2
    die "a local channel package cannot load in the built image (it was built against other libraries than pacstrap installed): move it out of ${NYXUS_CHANNEL}/x86_64 and run tools/build-nyxus-channel.sh ${NYXUS_CHANNEL}, which builds what is missing against current Arch. Not for calamares: it pairs with the kpmcore the channel pins (THE INSTALLER'S FILESYSTEM NAMES below), so put that kpmcore back instead"
fi
(( _cn > 0 )) || die "no ELF file of any local channel package is in the airootfs — the channel link check checked nothing"
log "  local channel: all ${_cn} ELF files of its packages resolve in the built image"

# ══ THE INSTALLER'S FILESYSTEM NAMES (T-0008) ═══════════════════════════
#
# kpmcore 26.12 renamed the filesystem ids it hands Calamares: "btrfs" became
# "Btrfs", "linuxswap" became "Linux swap", likewise XFS, F2FS and "LUKS 2".
# Calamares 3.4.2 and its Python modules (fstab, grubcfg, bootloader) compare
# against the old ids. Measured in the 2026-12-19 rehearsal with a calamares
# rebuilt against kpmcore 26.12: the btrfs default was refused
# ("defaultFileSystemType is bad (btrfs) using ext4"), and with btrfs picked
# by hand fstab got a bare `/ btrfs defaults` and none of the @home,
# @snapshots, @log, @pkg and @swap lines: a system that mounts the btrfs top
# level as / and cannot boot. Every link check passes for that pair. So the
# channel carries Arch's own kpmcore 26.08.3-1 (signed by an Arch packager)
# beside the calamares built against it, ahead of [extra] (see the staged
# pacman.conf above), and the bake refuses kpmcore 26.12 or later. A newer
# Calamares that knows the new names lifts this only with a btrfs install
# that boots.
_kpm=$(pacman --dbpath "${_AIROOTFS}/var/lib/pacman" -Q kpmcore) \
    || die "kpmcore is not in the built image — the installer cannot partition"
_kpm_v=${_kpm#kpmcore }; _kpm_v=${_kpm_v%-*}
if (( $(vercmp "${_kpm_v}" 26.12) >= 0 )); then
    die "the image has kpmcore ${_kpm_v}, whose filesystem ids (\"Btrfs\", \"Linux swap\") Calamares 3.4 does not know: an install would default to ext4, and a btrfs one would lose its subvolumes in fstab and not boot. Put Arch's kpmcore-26.08.3-1 package and its .sig (from /var/cache/pacman/pkg or archive.archlinux.org) in ${NYXUS_CHANNEL}/x86_64 beside the calamares built against it, repo-add both, and bake again"
fi
log "  installer: kpmcore ${_kpm_v} names filesystems the way Calamares 3.4 compares them"

# ══ THE LOGIN SCREEN'S PICTURES DECODE IN THE IMAGE WE BUILT (T-0008) ══════
#
# qt6-base decodes PNG, JPEG, GIF and ICO by itself; WebP, TIFF, TGA, ICNS and
# WBMP need the plugins of qt6-imageformats. The greeter's Earth is an animated
# WebP, and Greeter.qml flies the login card in only once it has loaded
# (`go: … earth.status === Image.Ready`). Measured in the 2026-12-19 Phase B
# install: without libqwebp.so the installed system showed the stars and the
# NYXUS mark and nothing to sign in with ("Error Reading Animated Image File
# …/earth.webp" in the greeter's log); with Arch's qt6-imageformats added the
# card came up and the account signed in. So every such picture the greeter, the
# desktop or a new account ships must find its decoder in the image.
[[ -d "${_AIROOTFS}/usr/share/nyxus-greeter" ]] \
    || die "the built image has no /usr/share/nyxus-greeter — the login screen's picture check could not run"
_pic_need=()
_pic_n=0
while IFS= read -r -d '' _pic; do
    case "${_pic,,}" in
        *.webp)       _pic_plug=libqwebp.so ;;
        *.tif|*.tiff) _pic_plug=libqtiff.so ;;
        *.tga)        _pic_plug=libqtga.so ;;
        *.icns)       _pic_plug=libqicns.so ;;
        *.wbmp)       _pic_plug=libqwbmp.so ;;
        *)            continue ;;
    esac
    _pic_n=$((_pic_n + 1))
    [[ -f "${_AIROOTFS}/usr/lib/qt6/plugins/imageformats/${_pic_plug}" ]] \
        || _pic_need+=("${_pic#"${_AIROOTFS}"} needs ${_pic_plug}")
done < <(find "${_AIROOTFS}/usr/share/nyxus-greeter" "${_AIROOTFS}/usr/share/nyxus/quickshell" "${_AIROOTFS}/etc/skel" -type f -print0)
if (( ${#_pic_need[@]} )); then
    printf '    %s\n' "${_pic_need[@]}" >&2
    die "the image ships pictures Qt cannot decode without qt6-imageformats, which is not in the built image: the login card waits for the greeter's earth.webp, so nobody could sign in to an installed system. Keep qt6-imageformats in packages.x86_64"
fi
log "  login screen: ${_pic_n} WebP/TIFF/TGA/ICNS/WBMP picture(s) in the greeter, the desktop and the new-account files, each with its Qt decoder in the image"

# ══ PUBLISHING ═════════════════════════════════════════════════════════
#
# A sha256 was already written here, and it was close to useless on its
# own: it lived next to the ISO, was never published anywhere a downloader
# could reach, and nothing told anyone how to check it. A checksum you
# fetch from the same place as the file only proves the download did not
# corrupt — it cannot tell you the file is the one we built. That needs a
# signature, and it needs a written procedure.
#
# So this step emits four things:
#   .sha256     the download-integrity check everyone knows how to run
#   .b2         BLAKE2, which is what pacman and archiso use themselves
#   .buildinfo  what this ISO actually is: commit, stamp, tool versions,
#               package-list digest. The part that makes a build auditable
#               even though mkarchiso is not bit-reproducible.
#   .sig        optional GPG detached signature, when NYXUS_SIGN_KEY is set
#
# docs/ISO.md is the other half and is written for the person downloading,
# not for us.
ISO_PATH="${OUTDIR}/nyxus-suxyn-${ISO_DATE}-x86_64.iso"
if [[ -f "${ISO_PATH}" ]]; then
    ( cd "${OUTDIR}" && sha256sum "$(basename "${ISO_PATH}")" > "$(basename "${ISO_PATH}").sha256" )
    log "sha256  $(cut -d' ' -f1 < "${ISO_PATH}.sha256")"

    if command -v b2sum >/dev/null 2>&1; then
        ( cd "${OUTDIR}" && b2sum "$(basename "${ISO_PATH}")" > "$(basename "${ISO_PATH}").b2" )
        log "blake2  $(cut -d' ' -f1 < "${ISO_PATH}.b2" | cut -c1-32)…"
    fi

    # The package list is the single input most likely to drift between two
    # builds of the same commit, so its digest is recorded rather than
    # assumed. mkarchiso also writes the resolved package versions into the
    # image at /arch/pkglist.x86_64.txt; that file is the ground truth and
    # ISO.md says how to read it back out.
    _pkg_digest="$(sha256sum "${SCRIPT_DIR}/packages.x86_64" | cut -d' ' -f1)"
    cat > "${ISO_PATH}.buildinfo" <<BUILDINFO
# nyxus-suxyn build record — what this ISO is and what made it.
# mkarchiso is not bit-for-bit reproducible. This file exists so a build
# can be audited and repeated even though it cannot be byte-matched.
iso              = $(basename "${ISO_PATH}")
iso_size_bytes   = $(stat -c%s "${ISO_PATH}")
iso_date         = ${ISO_DATE}
build_time       = ${BUILD_TIME}
source_date_epoch= ${SOURCE_DATE_EPOCH:-unset}
git_commit       = ${GIT_COMMIT}
git_branch       = ${GIT_BRANCH}
git_dirty        = ${GIT_DIRTY}
packages_sha256  = ${_pkg_digest}
package_count    = $(grep -cvE '^\s*(#|$)' "${SCRIPT_DIR}/packages.x86_64")
archiso_version  = $(pkgver archiso)
pacman_version   = $(pkgver pacman)
builder_kernel   = $(uname -r)
sha256           = $(cut -d' ' -f1 < "${ISO_PATH}.sha256")
BUILDINFO
    log "wrote $(basename "${ISO_PATH}").buildinfo"

    if [[ -n "${NYXUS_SIGN_KEY:-}" ]]; then
        if command -v gpg >/dev/null 2>&1; then
            if gpg --detach-sign --armor --local-user "${NYXUS_SIGN_KEY}" \
                   --output "${ISO_PATH}.sig" --yes "${ISO_PATH}"; then
                log "signed with ${NYXUS_SIGN_KEY} → $(basename "${ISO_PATH}").sig"
            else
                log "WARN signing FAILED — publish without a signature or retry"
            fi
        else
            log "WARN NYXUS_SIGN_KEY is set but gpg is not installed; not signed"
        fi
    else
        log "not signed (set NYXUS_SIGN_KEY to a key id to sign) — see docs/ISO.md"
    fi

    log "baked ${ISO_PATH}"
    # GitHub caps a single release asset at 2 GiB, and this image is larger
    # than that, so "put it on the releases page" is not a plan. ISO.md
    # covers where it can actually go and what has to travel with it.
    _iso_mib=$(( $(stat -c%s "${ISO_PATH}") / 1048576 ))
    if (( _iso_mib > 2048 )); then
        log "ISO is ${_iso_mib} MiB — over GitHub's 2 GiB per-asset cap; see docs/ISO.md"
    fi
    log "verify with: bin/nyxus-iso-verify ${ISO_PATH}"
else
    log "mkarchiso finished; expected ${ISO_PATH}"
    ls -l "${OUTDIR}" || true
fi
