#!/usr/bin/env bash
# test-polkit-rules-upgrade.sh — T-0007 cycle 2 (N4): upgrading from the nyxus-settings-defaults that owned
# /etc/polkit-1/rules.d/50-nyxus-udisks.rules (backup=) to the one that ships /usr/share/polkit-1/rules.d keeps an
# admin's EDITED rule working. pacman itself (real pacman, a sandbox root under `unshare -r`, --noscriptlet)
# makes the .pacsave; then the package's real migration function runs under bwrap with the sandbox's rules.d
# folders bound over the system's. Two look-alike packages carry exactly the relevant paths, the backup= entry
# and the real .install. Nothing outside the temp dir is touched.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INST="$REPO/packaging/nyxus-settings-defaults/nyxus-settings-defaults.install"
RULE=50-nyxus-udisks.rules
for c in makepkg pacman unshare bwrap fakeroot bsdtar; do command -v "$c" >/dev/null || { echo "SKIP: $c is not installed"; exit 77; }; done
[[ -d /etc/polkit-1/rules.d && -d /usr/share/polkit-1/rules.d ]] || { echo "SKIP: no polkit rules.d folders to bind over"; exit 77; }
T="$(mktemp -d "${TMPDIR:-/tmp}/polkit-upg.XXXXXX")"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { echo "PASS $*"; pass=$((pass + 1)); }
bad() { echo "FAIL $*"; fail=$((fail + 1)); }

# two look-alike packages: v1 = the old layout (/etc + backup=), v2 = the new layout (/usr/share + the real .install)
mk() { # $1 version  $2 etc|usr
  local d="$T/build-$1"; mkdir -p "$d"
  cp "$REPO/polkit/rules.d/$RULE" "$d/$RULE"; cp "$INST" "$d/nyxus-settings-defaults.install"
  {
    echo "pkgname=nyxus-settings-defaults; pkgver=$1; pkgrel=1; arch=(any); pkgdesc='T-0007 look-alike'; license=(MIT)"
    echo "source=($RULE); sha256sums=(SKIP)"
    if [[ $2 == etc ]]; then
      echo "backup=(etc/polkit-1/rules.d/$RULE)"
      echo "package() { install -d -m750 \"\$pkgdir/etc/polkit-1/rules.d\"; install -m644 $RULE \"\$pkgdir/etc/polkit-1/rules.d/\"; }"
    else
      echo "install=nyxus-settings-defaults.install"
      echo "package() { install -d -m755 \"\$pkgdir/usr/share/polkit-1/rules.d\"; install -m644 $RULE \"\$pkgdir/usr/share/polkit-1/rules.d/\"; }"
    fi
  } >"$d/PKGBUILD"
  ( cd "$d" && PKGDEST="$T/pkgs" SRCDEST="$d" BUILDDIR="$d/b" PKGEXT=.pkg.tar PACKAGER="test <t@t.invalid>" \
      makepkg -f --nodeps --noconfirm >"$d/makepkg.log" 2>&1 ) || { cat "$d/makepkg.log"; exit 1; }
}
mkdir -p "$T/pkgs"; mk 1 etc; mk 2 usr
V1="$T/pkgs/nyxus-settings-defaults-1-1-any.pkg.tar"; V2="$T/pkgs/nyxus-settings-defaults-2-1-any.pkg.tar"

root() { # $1 name -> a sandbox root with v1 installed
  local r="$T/$1"; mkdir -p "$r/var/lib/pacman" "$r/hooks" "$r/cache" "$r/gnupg"
  printf '[options]\nArchitecture = auto\nSigLevel = Never\nLocalFileSigLevel = Never\n' >"$T/pacman.conf"
  pac "$r" -U "$V1" >/dev/null; echo "$r"
}
pac() { local r="$1"; shift
  unshare -r pacman --config "$T/pacman.conf" -r "$r" --dbpath "$r/var/lib/pacman" --cachedir "$r/cache" \
    --gpgdir "$r/gnupg" --hookdir "$r/hooks" --logfile "$r/pacman.log" --noconfirm --noscriptlet -dd "$@"
}
migrate() { # $1 root: the real migration function, with the sandbox's two rules.d folders bound over the system's
  mkdir -p "$1/etc/polkit-1/rules.d"   # on a real system polkit owns it; here pacman removed it with the old package
  bwrap --dev-bind / / --bind "$1/etc/polkit-1/rules.d" /etc/polkit-1/rules.d \
    --bind "$1/usr/share/polkit-1/rules.d" /usr/share/polkit-1/rules.d \
    bash -c 'set -eu; source "$1"; _nyxus_polkit_rules_home' _ "$INST"
}
E=etc/polkit-1/rules.d/$RULE

# 1 the admin edited the rule: pacman saves it as .pacsave, the migration puts it back and names it
r="$(root edited)"; printf '// admin: only wheel may mount\n' >>"$r/$E"; want="$(sha256sum <"$r/$E")"
out="$(pac "$r" -U "$V2" 2>&1)"
[[ ! -e "$r/$E" && -f "$r/$E.pacsave" ]] && grep -qi "pacsave" <<<"$out" \
  && ok "pacman: the upgrade turns the edited /etc rule into .pacsave (what the migration must undo)" || { bad "pacman pacsave"; echo "$out"; ls -la "$r/etc/polkit-1/rules.d"; }
m="$(migrate "$r")"
[[ -f "$r/$E" && "$(sha256sum <"$r/$E")" == "$want" && ! -e "$r/$E.pacsave" ]] && grep -q "is active again" <<<"$m" && grep -q "is a local version and overrides" <<<"$m" \
  && ok "migration: the admin's edit is the active /etc rule again, byte-for-byte, and is named" || { bad "edited rule restored"; echo "$m"; }

# 2 an unedited rule: pacman removes it (no .pacsave); the migration does nothing and says nothing
r="$(root plain)"; pac "$r" -U "$V2" >/dev/null 2>&1
m="$(migrate "$r")"
[[ ! -e "$r/$E" && ! -e "$r/$E.pacsave" && -f "$r/usr/share/polkit-1/rules.d/$RULE" && -z "$m" ]] \
  && ok "unedited rule: removed by pacman, the /usr/share one is used, migration silent" || { bad "plain upgrade"; echo "$m"; }

# 3 a .pacsave that is byte-for-byte a shipped version is never made active again
r="$(root stale)"; pac "$r" -U "$V2" >/dev/null 2>&1; mkdir -p "$r/etc/polkit-1/rules.d"; cp "$REPO/polkit/rules.d/$RULE" "$r/$E.pacsave"
m="$(migrate "$r")"
[[ ! -e "$r/$E" && -f "$r/$E.pacsave" && -z "$m" ]] && ok "a .pacsave equal to a shipped version stays a .pacsave" || { bad "stale pacsave"; echo "$m"; }

echo "test-polkit-rules-upgrade: $pass passed, $fail failed"
(( fail == 0 ))
