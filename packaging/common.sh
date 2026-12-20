# shellcheck shell=bash
# Sourced by every Nyxus PKGBUILD. tools/nyxus-release builds each package in
# a scratch directory that holds:
#   PKGBUILD + this file + <pkg>.install   copied from packaging/
#   nyxus-src.tar                          `git archive` of the released commit
#   <pkg>.changelog                        git log of that package's paths
# and stamps pkgver/pkgrel into the copied PKGBUILD. The committed PKGBUILDs
# carry pkgver=0 on purpose: versions come from git, never from hand edits.
#
# Copy a repo directory into the package, leaving out the junk that running
# or editing the tree leaves behind (bytecode, editor/agent backups).
# srcdir is provided by the sourcing PKGBUILD (makepkg).
# shellcheck disable=SC2154
nyxus_copy_tree() { # $1 = source dir (relative to $srcdir/nyxus), $2 = destination dir
  local src="${srcdir}/nyxus/$1" dst="$2"
  install -d "${dst}"
  ( cd "${src}" && find . \
      \( -name '__pycache__' -o -name '.git' \) -prune -o \
      -type f ! -name '*.pyc' ! -name '*.pyo' ! -name '*.bak' ! -name '*.bak-*' \
      ! -name '*.bak.*' ! -name '*.orig' ! -name '*.rej' ! -name '*~' ! -name '*.trk*-backup' \
      -print0 ) |
  while IFS= read -r -d '' f; do
    f="${f#./}"
    if [[ -x "${src}/${f}" ]]; then
      install -Dm755 "${src}/${f}" "${dst}/${f}"
    else
      install -Dm644 "${src}/${f}" "${dst}/${f}"
    fi
  done
  # Symlinks inside the tree are kept as symlinks.
  ( cd "${src}" && find . \( -name '__pycache__' -o -name '.git' \) -prune -o -type l -print0 ) |
  while IFS= read -r -d '' l; do
    l="${l#./}"
    install -d "$(dirname "${dst}/${l}")"
    cp -P "${src}/${l}" "${dst}/${l}"
  done
}

# srcdir, pkgdir, and pkgname are provided by the sourcing PKGBUILD (makepkg).
# shellcheck disable=SC2154
nyxus_license() {
  install -Dm644 "${srcdir}/nyxus/LICENSE" "${pkgdir}/usr/share/licenses/${pkgname}/LICENSE"
}
