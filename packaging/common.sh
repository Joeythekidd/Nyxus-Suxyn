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
  install -d "$2"
  # One tar for the whole tree: a program started for every file took minutes on a busy machine. Files come out 755
  # when they are executable and 644 when not, symlinks stay symlinks.
  ( set -o pipefail
    cd "${srcdir}/nyxus/$1" && find . \
      \( -name '__pycache__' -o -name '.git' \) -prune -o \
      \( -type l -o -type f ! -name '*.pyc' ! -name '*.pyo' ! -name '*.bak' ! -name '*.bak-*' \
         ! -name '*.bak.*' ! -name '*.orig' ! -name '*.rej' ! -name '*~' ! -name '*.trk*-backup' \) \
      -print0 |
    tar --create --no-recursion --null --files-from=- --owner=0 --group=0 --numeric-owner --mode='u=rwX,go=rX' ) |
  tar --extract --directory="$2" --no-overwrite-dir --same-permissions
}

# srcdir, pkgdir, and pkgname are provided by the sourcing PKGBUILD (makepkg).
# shellcheck disable=SC2154
nyxus_license() {
  install -Dm644 "${srcdir}/nyxus/LICENSE" "${pkgdir}/usr/share/licenses/${pkgname}/LICENSE"
}
