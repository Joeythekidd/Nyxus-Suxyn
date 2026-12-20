#!/usr/bin/env bash
# test-apply-shell-failclosed.sh — T-0007: tools/apply-shell.sh is a fail-closed developer helper. It refuses
# BEFORE changing anything outside a git checkout (unless --dev), when the preflight fails, and when the
# privileged parts need root it cannot get (unless --user-only). --user-only stages the user parts and says
# what it skipped. It runs the real script from a tiny fake tree, with a sandbox HOME and a sudo stand-in
# that never elevates. Nothing outside the temp dir is touched.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/apply-shell.XXXXXX")"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { echo "PASS $*"; pass=$((pass + 1)); }
bad() { echo "FAIL $*"; fail=$((fail + 1)); }

mkdir -p "$T/stub"
printf '#!/bin/sh\necho "sudo stand-in: $*" >>"%s/sudo.log"\nexit 1\n' "$T" >"$T/stub/sudo"; chmod 755 "$T/stub/sudo"

tree() { # $1 name $2 git|nogit $3 preflight rc -> a fake source tree
  local d="$T/$1"
  mkdir -p "$d/tools" "$d/quickshell" "$d/hypr" "$d/bin" "$d/libexec" "$d/polkit/actions"
  cp "$REPO/tools/apply-shell.sh" "$d/tools/"
  printf '#!/bin/sh\necho "preflight stand-in"\nexit %s\n' "$3" >"$d/tools/preflight-shell.sh"; chmod 755 "$d/tools/preflight-shell.sh"
  echo 'import QtQuick' >"$d/quickshell/shell.qml"
  echo '# fake' >"$d/hypr/hyprland.conf"
  printf '#!/bin/sh\n' >"$d/bin/nyxus-fake"; printf '#!/bin/sh\n' >"$d/libexec/nyxus-fake-helper"
  echo '<policyconfig/>' >"$d/polkit/actions/com.nyxus.fake.policy"
  if [[ $2 == git ]]; then git -C "$d" init -q && git -C "$d" add -A && git -C "$d" -c user.name=t -c user.email=t@t.invalid commit -qm fake; fi
  echo "$d"
}
run() { # $1 tree $2 home, rest: args
  local d="$1" h="$2"; shift 2; mkdir -p "$h"
  env -i HOME="$h" PATH="$T/stub:/usr/bin:/bin" LC_ALL=C.UTF-8 bash "$d/tools/apply-shell.sh" "$@"
}
untouched() { [[ -z "$(ls -A "$1" 2>/dev/null)" ]]; }

# 1 not a git checkout: refused, HOME untouched; --dev lets it past that check
d="$(tree nogit nogit 0)"; h="$T/h1"
if out="$(run "$d" "$h" 2>&1)"; then rc=0; else rc=$?; fi
[[ $rc -eq 3 ]] && grep -q "is not a git checkout" <<<"$out" && untouched "$h" \
  && ok "outside a git checkout: refused (3), HOME untouched" || { bad "not-git rc=$rc"; echo "$out"; }
grep -q "sudo pacman -S nyxus-tools nyxus-settings-defaults nyxus-apps nyxus-shell" <<<"$out" \
  && ok "the signed [nyxus] pacman install is printed first" || bad "no pacman route printed"
if out="$(run "$d" "$h" --dev --user-only 2>&1)"; then rc=0; else rc=$?; fi
[[ $rc -eq 0 && -f "$h/.config/quickshell/shell.qml" ]] && ok "--dev: a hand-made copy is accepted" || { bad "--dev rc=$rc"; echo "$out"; }

# 2 the preflight fails: refused, HOME untouched
d="$(tree badpre git 1)"; h="$T/h2"
if out="$(run "$d" "$h" --user-only 2>&1)"; then rc=0; else rc=$?; fi
[[ $rc -ne 0 ]] && grep -q "preflight stand-in" <<<"$out" && untouched "$h" \
  && ok "a failing preflight stops it (rc $rc), HOME untouched" || { bad "preflight rc=$rc"; echo "$out"; }

# 3 privileged parts, no root, no --user-only: refused before any change
d="$(tree noroot git 0)"; h="$T/h3"
if out="$(run "$d" "$h" 2>&1)"; then rc=0; else rc=$?; fi
[[ $rc -eq 3 ]] && grep -q "need root, and sudo needs a password" <<<"$out" && grep -q -- "--user-only" <<<"$out" && untouched "$h" \
  && ok "no root for the privileged parts: refused (3) before any change, --user-only named" || { bad "no-root rc=$rc"; echo "$out"; }

# 4 --user-only: user parts staged, root parts skipped and named, nothing elevated
h="$T/h4"
if out="$(run "$d" "$h" --user-only 2>&1)"; then rc=0; else rc=$?; fi
[[ $rc -eq 0 && -f "$h/.config/quickshell/shell.qml" && -f "$h/.config/hypr/hyprland.conf" && -x "$h/.local/bin/nyxus-fake" ]] \
  && ok "--user-only: shell, hypr and bin staged into HOME" || { bad "--user-only rc=$rc"; echo "$out"; }
grep -q "privileged helpers skipped (--user-only)" <<<"$out" && grep -q "polkit actions skipped (--user-only)" <<<"$out" \
  && ok "--user-only: the skipped helpers and polkit actions are named" || { bad "skip notes"; echo "$out"; }
! grep -qv "^sudo stand-in: -n true$" "$T/sudo.log" 2>/dev/null && ok "sudo was only ever asked 'sudo -n true' (never to install)" \
  || { bad "sudo was used to change something"; cat "$T/sudo.log"; }

# 5 an unknown option changes nothing
h="$T/h5"
if out="$(run "$d" "$h" --frobnicate 2>&1)"; then rc=0; else rc=$?; fi
[[ $rc -eq 2 ]] && untouched "$h" && ok "an unknown option: rc 2, nothing changed" || { bad "unknown option rc=$rc"; echo "$out"; }

echo "test-apply-shell-failclosed: $pass passed, $fail failed"
(( fail == 0 ))
