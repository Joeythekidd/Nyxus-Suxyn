#!/usr/bin/env bash
# test-polkit-rules-move.sh — T-0007: nyxus-settings-defaults ships its polkit rules in /usr/share/polkit-1/rules.d
# and its .install sets aside an OLD Nyxus copy in /etc/polkit-1/rules.d (which would override it), never an
# admin's own version, never deleting anything. The real .install function runs under bwrap with sandbox
# folders bound over both rules.d paths: the system's own folders are never touched.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INST="$REPO/packaging/nyxus-settings-defaults/nyxus-settings-defaults.install"
PKGB="$REPO/packaging/nyxus-settings-defaults/PKGBUILD"
command -v bwrap >/dev/null || { echo "SKIP: bwrap is not installed"; exit 77; }
[[ -d /etc/polkit-1/rules.d && -d /usr/share/polkit-1/rules.d ]] || { echo "SKIP: no polkit rules.d folders to bind over"; exit 77; }
T="$(mktemp -d "${TMPDIR:-/tmp}/polkit-move.XXXXXX")"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { echo "PASS $*"; pass=$((pass + 1)); }
bad() { echo "FAIL $*"; fail=$((fail + 1)); }

# the package payload: rules under /usr/share at 0755, nothing under /etc/polkit-1, no calamares rule
grep -q 'install -d -m755 "${pkgdir}/usr/share/polkit-1/rules.d"' "$PKGB" && ! grep -v '^[[:space:]]*#' "$PKGB" | grep -q 'etc/polkit-1' \
  && ok "PKGBUILD ships rules to /usr/share/polkit-1/rules.d (0755) and nothing to /etc/polkit-1" || bad "PKGBUILD rules path"
ls "$REPO"/polkit/rules.d/*calamares* >/dev/null 2>&1 && bad "a calamares rule is in polkit/rules.d (live-ISO only)" \
  || ok "no live-ISO calamares rule in the packaged rules"
for r in "$REPO"/polkit/rules.d/*.rules; do
  s="$(sha256sum "$r" | cut -d' ' -f1)"
  grep -q "$(basename "$r")).*${s}" "$INST" \
    && ok "known-versions list has the current $(basename "$r")" || bad "known-versions list lacks the current $(basename "$r") ($s)"
done

run() { # $1 case dir: runs _nyxus_polkit_rules_home with $1/etc and $1/usr bound over the real folders
  bwrap --dev-bind / / --bind "$1/etc" /etc/polkit-1/rules.d --bind "$1/usr" /usr/share/polkit-1/rules.d \
    bash -c 'set -eu; source "$1"; _nyxus_polkit_rules_home' _ "$INST"
}
fresh() { local d="$T/$1"; mkdir -p "$d/etc" "$d/usr"; cp "$REPO"/polkit/rules.d/*.rules "$d/usr/"; echo "$d"; }
U=50-nyxus-udisks.rules; P=49-nyxus-no-keep-python.rules

# 1 an old Nyxus copy (byte-identical) is set aside, not deleted; the vendor copy is untouched
d="$(fresh same)"; cp "$d/usr/$U" "$d/etc/$U"; before="$(sha256sum "$d/usr/$U")"
out="$(run "$d")"
moved=("$d/etc/$U".nyxus-moved-*)
[[ ! -e "$d/etc/$U" && -f "${moved[0]}" ]] && cmp -s "${moved[0]}" "$d/usr/$U" && [[ "$(sha256sum "$d/usr/$U")" == "$before" ]] \
  && grep -q "old Nyxus copy /etc/polkit-1/rules.d/$U set aside" <<<"$out" \
  && ok "identical /etc copy set aside as ${moved[0]##*/} (kept, polkit ignores it); vendor copy untouched" || { bad "identical copy"; echo "$out"; }
case "${moved[0]##*/}" in *.rules) bad "the set-aside name still ends in .rules (polkit would load it)";; *) ok "set-aside name does not end in .rules";; esac

# 2 an admin's own version is left in place and named
d="$(fresh edited)"; { cat "$d/usr/$P"; echo "// local change"; } >"$d/etc/$P"; s0="$(sha256sum "$d/etc/$P")"
out="$(run "$d")"
[[ "$(sha256sum "$d/etc/$P")" == "$s0" ]] && ! ls "$d/etc/$P".nyxus-moved-* >/dev/null 2>&1 \
  && grep -q "/etc/polkit-1/rules.d/$P is a local version and overrides" <<<"$out" \
  && ok "an admin's edited /etc copy is left as it is and named" || { bad "edited copy"; echo "$out"; }

# 3 a symlink in /etc is never followed or moved
d="$(fresh link)"; ln -s "/usr/share/polkit-1/rules.d/$U" "$d/etc/$U"
out="$(run "$d")"
[[ -L "$d/etc/$U" ]] && grep -q "is a local version" <<<"$out" && ok "a symlink in /etc is left alone" || { bad "symlink"; echo "$out"; }

# 4 nothing in /etc: silent no-op; 5 second run after a move: no-op
d="$(fresh none)"; out="$(run "$d")"
[[ -z "$out" && -z "$(ls -A "$d/etc")" ]] && ok "no /etc copy: nothing done, nothing said" || { bad "empty /etc"; echo "$out"; }
d="$T/same"; n0="$(ls "$d/etc" | wc -l)"; out="$(run "$d")"
[[ -z "$out" && "$(ls "$d/etc" | wc -l)" == "$n0" ]] && ok "second run after a move: no-op" || { bad "second run"; echo "$out"; }

echo "test-polkit-rules-move: $pass passed, $fail failed"
(( fail == 0 ))
