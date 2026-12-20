#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════
# build-nyxus-channel.sh — build the AUR-only packages this ISO needs
#                          into a local pacman repo
#
# WHY THIS EXISTS
#   packages.x86_64 said from 2026-07-28 to 2026-09-17 that calamares
#   "is a plain binary in [blackarch], which this profile's BUILD-TIME
#   pacman.conf already enables". It does not. profile/pacman.conf
#   enables exactly [core], [extra] and [multilib], and blackarch is not
#   configured on any machine that builds this. So pacstrap could not
#   find calamares, and the bake died partway through mkarchiso with a
#   package error rather than anything that named the real cause.
#
#   That is the same defect this audit keeps finding: the repo documents
#   a dependency on something it does not actually configure. It is also
#   why four ISOs shipped with no installer.
#
#   Both packages here are AUR-only. The options were to trust a
#   third-party pentest repo to supply the one component this ISO exists
#   for, or to build them here. This builds them here. Nothing
#   third-party is trusted, and the result is a normal pacman repo that
#   pacstrap can use like any other.
#
# WHAT IT PRODUCES
#   <channel>/x86_64/nyxus-channel.db.tar.gz  + the package files
#   build-iso.sh injects a [nyxus-channel] section pointing at it into
#   the staged pacman.conf when this directory exists.
#
# NOTES
#   - makepkg refuses to run as root, so this creates an unprivileged
#     build user when invoked as root (the container case).
#   - Some AUR sources are GPG-signed and makepkg will stop on an
#     unknown key rather than skip the check. Keys are named per package
#     below and imported before the build, because --skippgpcheck would
#     mean not verifying the source of the installer at all.
#   - The built packages are unsigned, so the injected repo section is
#     the ONLY place TrustAll is ever used, and only for a path on this
#     disk that this script just wrote. The installed system never sees
#     it: the packages are installed into the image, not the channel.
#
# © 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
# ════════════════════════════════════════════════════════════════════
set -euo pipefail

# /var/tmp, as build-iso.sh reads it: /tmp is wiped on reboot (2026-11-21), and the two defaults must agree.
CHANNEL="${1:-/var/tmp/nyxus-channel}"
ARCHDIR="${CHANNEL}/x86_64"
DBNAME="nyxus-channel"

# The AUR-only packages this profile needs, and the upstream signing keys
# their PKGBUILDs verify against. A package with no key needs no import.
AUR_PKGS=(calamares wlogout)
declare -A AUR_KEYS=(
    [wlogout]="E25D679AF73C6D2F"
)

# Nyxus's own COMPILED package(s), built from this repo's committed tree
# (git archive HEAD, exactly as tools/nyxus-release builds them). Everything
# else Nyxus ships is staged as files by build-iso.sh, but the Media engine is
# C++ and has to be compiled; without it an installed system had no player and
# Media opened the old in-shell app (ship audit M-16).
REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
LOCAL_PKGS=(nyxus-media)
declare -A LOCAL_PATHS=(
    [nyxus-media]="engine packaging/nyxus-media"
)
LOCAL_COMMON="packaging/common.sh LICENSE"
# Same version rule as nyxus-release: <commits touching the paths>.<date of the newest>.
local_version() { # $1 pkg
    local paths="${LOCAL_PATHS[$1]} ${LOCAL_COMMON}" n d
    # shellcheck disable=SC2086
    n="$(git -C "${REPO_ROOT}" -c safe.directory="${REPO_ROOT}" rev-list --count HEAD -- ${paths})"
    # shellcheck disable=SC2086
    d="$(git -C "${REPO_ROOT}" -c safe.directory="${REPO_ROOT}" log -1 --format=%cd --date=format:%Y%m%d -- ${paths})"
    printf '%s.%s' "${n}" "${d}"
}
# `--version-of PKG` prints the version this tree gives one of its own packages and exits. build-iso.sh asks it, so
# that the rule lives in one place and a channel built from other source is refused (T-0042 F-D5-09).
if [[ "${1:-}" == --version-of ]]; then
    [[ -n "${2:-}" && -n "${LOCAL_PATHS[${2}]:-}" ]] || { printf 'nyxus-channel: ERROR --version-of takes one of: %s\n' "${LOCAL_PKGS[*]}" >&2; exit 2; }
    local_version "$2"; printf '\n'; exit 0
fi

log() { printf 'nyxus-channel: %s\n' "$*"; }
die() { printf 'nyxus-channel: ERROR %s\n' "$*" >&2; exit 1; }

command -v makepkg  >/dev/null 2>&1 || die "base-devel is not installed (no makepkg)"
command -v repo-add >/dev/null 2>&1 || die "pacman-contrib/pacman tools missing (no repo-add)"
command -v git      >/dev/null 2>&1 || die "git is not installed"

install -d "${ARCHDIR}"

# Which packages are actually missing? Building is expensive - calamares
# is a Qt/C++ source build - so a re-bake should only build what it must.
missing=()
for pkg in "${AUR_PKGS[@]}"; do
    if compgen -G "${ARCHDIR}/${pkg}-[0-9]*.pkg.tar."* >/dev/null; then
        log "channel already carries ${pkg}"
    else
        missing+=("${pkg}")
    fi
done

local_missing=()
for pkg in "${LOCAL_PKGS[@]}"; do
    ver="$(local_version "${pkg}")"
    if compgen -G "${ARCHDIR}/${pkg}-${ver}-1-"*.pkg.tar.* >/dev/null; then
        log "channel already carries ${pkg} ${ver}"
    else
        local_missing+=("${pkg}")
    fi
done

if (( ${#missing[@]} == 0 && ${#local_missing[@]} == 0 )) && [[ -f "${ARCHDIR}/${DBNAME}.db.tar.gz" ]]; then
    log "channel is complete, nothing to do"
    ls -1 "${ARCHDIR}"/*.pkg.tar.* | sed 's/^/  /'
    exit 0
fi

BUILDROOT="$(mktemp -d)"
cleanup() { rm -rf "${BUILDROOT}"; }
trap cleanup EXIT

# makepkg will not run as root. In the container we are root, so make a
# throwaway user that owns the build tree.
BUILD_USER="nyxbuild"
AS_BUILDER=()
if [[ "$(id -u)" -eq 0 ]]; then
    if ! id -u "${BUILD_USER}" >/dev/null 2>&1; then
        useradd -m -s /bin/bash "${BUILD_USER}"
    fi
    # makepkg -s needs to install deps, which needs pacman, which needs root.
    if [[ ! -f /etc/sudoers.d/${BUILD_USER} ]]; then
        printf '%s ALL=(ALL) NOPASSWD: /usr/bin/pacman\n' "${BUILD_USER}" \
            > "/etc/sudoers.d/${BUILD_USER}"
        chmod 0440 "/etc/sudoers.d/${BUILD_USER}"
    fi
    chown -R "${BUILD_USER}:${BUILD_USER}" "${BUILDROOT}"
    AS_BUILDER=(runuser -u "${BUILD_USER}" --)
fi

for pkg in "${missing[@]}"; do
    # Import the upstream key first. makepkg verifies as the build user,
    # so the key has to land in that user's keyring, not root's.
    key="${AUR_KEYS[$pkg]:-}"
    if [[ -n "${key}" ]]; then
        log "importing upstream signing key ${key} for ${pkg}"
        "${AS_BUILDER[@]}" gpg --keyserver keyserver.ubuntu.com --recv-keys "${key}" \
            || die "could not import key ${key} for ${pkg} - without it makepkg cannot verify the source"
    fi

    log "cloning ${pkg} from the AUR"
    "${AS_BUILDER[@]}" git clone --depth 1 \
        "https://aur.archlinux.org/${pkg}.git" "${BUILDROOT}/${pkg}" \
        || die "could not clone ${pkg} from the AUR"

    log "building ${pkg}"
    ( cd "${BUILDROOT}/${pkg}" \
      && "${AS_BUILDER[@]}" makepkg -s --noconfirm --needed ) \
        || die "makepkg failed for ${pkg}"

    shopt -s nullglob
    built=("${BUILDROOT}/${pkg}"/*.pkg.tar.*)
    shopt -u nullglob
    (( ${#built[@]} )) || die "makepkg reported success but produced no package for ${pkg}"

    for p in "${built[@]}"; do
        install -m644 "${p}" "${ARCHDIR}/"
        log "added $(basename "${p}")"
    done
done

for pkg in "${local_missing[@]}"; do
    ver="$(local_version "${pkg}")"
    B="${BUILDROOT}/local-${pkg}"
    install -d "${B}"
    git -C "${REPO_ROOT}" archive --format=tar --prefix=nyxus/ -o "${B}/nyxus-src.tar" HEAD \
        || die "git archive failed for ${pkg}"
    cp "${REPO_ROOT}/packaging/common.sh" "${REPO_ROOT}/packaging/${pkg}/"* "${B}/"
    printf '%s %s-1  (commit %s, local channel build)\n' "${pkg}" "${ver}" \
        "$(git -C "${REPO_ROOT}" rev-parse --short HEAD)" > "${B}/${pkg}.changelog"
    sed -i -e "s/^pkgver=.*/pkgver=${ver}/" -e "s/^pkgrel=.*/pkgrel=1/" "${B}/PKGBUILD"
    [[ "$(id -u)" -eq 0 ]] && chown -R "${BUILD_USER}:${BUILD_USER}" "${B}"
    log "building ${pkg} ${ver} from $(git -C "${REPO_ROOT}" rev-parse --short HEAD)"
    ( cd "${B}" && "${AS_BUILDER[@]}" makepkg -s --noconfirm --needed ) \
        || die "makepkg failed for ${pkg}"
    shopt -s nullglob
    built=("${B}/${pkg}-${ver}-1-"*.pkg.tar.*)
    shopt -u nullglob
    (( ${#built[@]} )) || die "makepkg reported success but produced no package for ${pkg}"
    for p in "${built[@]}"; do
        install -m644 "${p}" "${ARCHDIR}/"
        log "added $(basename "${p}")"
    done
done

log "indexing the channel"
# Packages only: a detached signature (the channel carries Arch's signed
# kpmcore-26.08.3-1 with its .sig, T-0008) is read by repo-add from beside its
# package, and --include-sigs puts it in the database so pacstrap checks it.
# Handed over as a file, it made repo-add refuse the whole set and write no
# database.
_pkgs=()
for _f in "${ARCHDIR}"/*.pkg.tar.*; do
    [[ "${_f}" == *.sig ]] || _pkgs+=("${_f}")
done
repo-add --include-sigs "${ARCHDIR}/${DBNAME}.db.tar.gz" "${_pkgs[@]}" >/dev/null \
    || die "repo-add failed"
# Older local builds stay on disk (nothing is deleted), and repo-add keeps the
# LAST file it is given per name, in glob order (9.x sorts after 10.x). Add the
# version this commit built once more, so it is the one the image installs.
for pkg in "${LOCAL_PKGS[@]}"; do
    cur=("${ARCHDIR}/${pkg}-$(local_version "${pkg}")-1-"*.pkg.tar.zst)
    [[ -f "${cur[0]}" ]] || die "no ${pkg} $(local_version "${pkg}") package in the channel"
    repo-add --include-sigs "${ARCHDIR}/${DBNAME}.db.tar.gz" "${cur[0]}" >/dev/null || die "repo-add failed for ${pkg}"
done

# The guard: a repo that pacman cannot read is the same as no repo, and
# that failure would surface again inside mkarchiso rather than here.
[[ -f "${ARCHDIR}/${DBNAME}.db.tar.gz" ]] || die "no database after repo-add"

# And a channel missing one of the two is just as fatal, only later.
for pkg in "${AUR_PKGS[@]}" "${LOCAL_PKGS[@]}"; do
    compgen -G "${ARCHDIR}/${pkg}-[0-9]*.pkg.tar."* >/dev/null \
        || die "channel was indexed but ${pkg} is not in it"
done

log "channel ready at ${CHANNEL}"
ls -1 "${ARCHDIR}" | sed 's/^/  /'
