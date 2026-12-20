#!/usr/bin/env bash
# test-preflight-hyprland-guard.sh — P0-7b: tools/preflight-shell.sh fails CLOSED off Hyprland 0.56.x.
# The real script is sourced (it runs nothing when sourced) under a sealed PATH: stand-ins for hyprctl, Hyprland and
# qs, plus the three coreutils it needs. The other checks (GPU, binaries, audio, monitors) are switched off so `main`
# and its exit code reflect the version guard alone. Exit 0 = PASS.
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PF="$HERE/../tools/preflight-shell.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/pfguard.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }

# stub HYPRCTL HYPRLAND [QS_HELP_HAS_COMPAT QS_COMPAT_RC]: "-" = that tool is absent; "ERR" = it fails (no session)
stub() {
  rm -rf "${T:?}/bin"; mkdir -p "$T/bin"
  for u in head tr grep; do ln -s "$(command -v "$u")" "$T/bin/$u"; done
  mk() { printf '#!/bin/bash\n%s\n' "$2" > "$T/bin/$1"; chmod 755 "$T/bin/$1"; }
  case "$1" in -) ;; ERR) mk hyprctl 'echo "HYPRLAND_INSTANCE_SIGNATURE not set! (is hyprland running?)" >&2; exit 1' ;;
               STALE) mk hyprctl "echo 'Hyprland 0.56.2 built from branch v0.56.2 (stale socket)'; exit 1" ;;
               *) mk hyprctl "echo 'Hyprland $1 built from branch v$1 at commit efb5099 clean'" ;; esac
  case "$2" in -) ;; *) mk Hyprland "echo 'Hyprland $2 built from branch v$2 at commit efb5099 clean'" ;; esac
  local help="usage: qs [options]"; [[ "${3:-no}" == yes ]] && help="$help --private-check-compat"
  if [[ "${5:-qs}" == quickshell ]]; then local qn=quickshell; else local qn=qs; fi
  mk "$qn" "case \"\$1\" in --version) echo 'Quickshell 0.3.2 (revision f10ac8a)';; --help) echo '$help';; --private-check-compat) echo compat-ran >> '$T/compat'; exit ${4:-0};; esac"
}
# verdict: run main with only the version guard live; prints "<exit> <FAIL_COUNT>"
verdict() {
  ( PATH="$T/bin"
    # shellcheck source=/dev/null
    . "$PF"
    check_gpu() { :; }; check_binary() { :; }; check_audio_tool() { :; }; check_resolution() { :; }
    main > "$T/out" 2>&1; echo "0 $FAIL_COUNT" ) | tail -1 | grep . || echo "1 x"
}
case_() {  # name expect(pass|fail) stub-args…
  local name=$1 want=$2; shift 2; stub "$@"; rm -f "$T/compat"
  local v; v=$(verdict)
  if [[ $want == pass ]]; then [[ "$v" == "0 0" ]] && ok "$name → exit 0" || { bad "$name: wanted exit 0, got '$v'"; sed 's/^/      | /' "$T/out"; }
  else [[ "$v" == 1\ * ]] && ok "$name → exit 1 (fail closed)" || { bad "$name: wanted exit 1, got '$v'"; sed 's/^/      | /' "$T/out"; }; fi
}
case_ "hyprctl 0.56.2"                         pass 0.56.2 -
case_ "hyprctl 0.57.2 (Arch's breaking bump)"  fail 0.57.2 -
case_ "hyprctl 0.55.0"                         fail 0.55.0 -
case_ "hyprctl 1.56.0 (major)"                 fail 1.56.0 -
case_ "unparseable version"                    fail "git-dirty" "git-dirty"
case_ "no session (hyprctl errors) → Hyprland --version 0.56.2" pass ERR 0.56.2
case_ "no session → Hyprland --version 0.57.2" fail ERR 0.57.2
case_ "no hyprctl at all → Hyprland --version 0.56.1" pass - 0.56.1
case_ "neither hyprctl nor Hyprland answers"   fail - -
case_ "qs --private-check-compat supported and passes" pass 0.56.2 - yes 0
grep -q compat-ran "$T/compat" && ok "…the compat check really ran" || bad "compat check did not run"
case_ "qs --private-check-compat supported and FAILS" fail 0.56.2 - yes 3
case_ "qs without --private-check-compat (0.3.2 today): not run" pass 0.56.2 - no 3
case_ "only 'quickshell' (no qs): its compat check runs and FAILS closed" fail 0.56.2 - yes 3 quickshell
grep -q compat-ran "$T/compat" && grep -q 'quickshell --private-check-compat' "$T/out" && ok "…through the quickshell binary" || bad "quickshell compat not run"
case_ "0.08.0 (leading zero): fails cleanly, no octal error" fail 0.08.0 -
! grep -q 'value too great for base' "$T/out" && grep -q 'Hyprland 0.08.0 (hyprctl version) is not the tested' "$T/out" && ok "…the message is the version FAIL, not a bash error" || bad "0.08.0: $(cat "$T/out")"
case_ "0.56.2.9 (four numbers) is not 0.56.2"  fail 0.56.2.9 -
case_ "0.056.2 (leading zero minor) = 56: passes" pass 0.056.2 -
case_ "hyprctl FAILS but prints a version on stdout: not trusted, no Hyprland → fail" fail STALE -
case_ "hyprctl FAILS (stale) → Hyprland --version 0.56.2" pass STALE 0.56.2
[[ ! -e "$T/compat" ]] && ok "…and it was not called" || bad "compat check called although unsupported"
stub 0.57.2 -; ( PATH="$T/bin"; . "$PF"; check_versions > "$T/out" 2>&1 ); grep -q 'not the tested 0.56.x' "$T/out" && grep -q 'IgnorePkg' "$T/out" && ok "the 0.57.2 message names the tested range and what to do" || bad "message: $(cat "$T/out")"
! grep -nE '2>/dev/null' <(sed -n '/^version_of()/,/^}/p;/^check_versions()/,/^}/p' "$PF") >/dev/null && ok "no stderr hidden in version_of / check_versions" || bad "2>/dev/null in the version guard"
echo "---- $PASS passed, $FAILN failed"
[[ $FAILN -eq 0 ]]
