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
# © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
# ════════════════════════════════════════════════════════════════════
set -euo pipefail

CHANNEL="${1:-/tmp/nyxus-channel}"
ARCHDIR="${CHANNEL}/x86_64"
DBNAME="nyxus-channel"

# The AUR-only packages this profile needs, and the upstream signing keys
# their PKGBUILDs verify against. A package with no key needs no import.
AUR_PKGS=(calamares wlogout)
declare -A AUR_KEYS=(
    [wlogout]="E25D679AF73C6D2F"
)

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

if (( ${#missing[@]} == 0 )) && [[ -f "${ARCHDIR}/${DBNAME}.db.tar.gz" ]]; then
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

log "indexing the channel"
repo-add "${ARCHDIR}/${DBNAME}.db.tar.gz" "${ARCHDIR}"/*.pkg.tar.* >/dev/null \
    || die "repo-add failed"

# The guard: a repo that pacman cannot read is the same as no repo, and
# that failure would surface again inside mkarchiso rather than here.
[[ -f "${ARCHDIR}/${DBNAME}.db.tar.gz" ]] || die "no database after repo-add"

# And a channel missing one of the two is just as fatal, only later.
for pkg in "${AUR_PKGS[@]}"; do
    compgen -G "${ARCHDIR}/${pkg}-[0-9]*.pkg.tar."* >/dev/null \
        || die "channel was indexed but ${pkg} is not in it"
done

log "channel ready at ${CHANNEL}"
ls -1 "${ARCHDIR}" | sed 's/^/  /'
