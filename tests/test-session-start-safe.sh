#!/usr/bin/env bash
# test-session-start-safe.sh — Q-035: nyxus-session-start chooses the SAFE session only when asked
# (session list --safe, the one-time Settings flag, Shift held) and otherwise runs exactly as before.
# Every case runs bin/nyxus-session-start inside bubblewrap: read-only /, empty /run and /tmp, no network,
# no D-Bus, a throwaway HOME whose ~/.local/bin holds log-only stand-ins (start-hyprland records the
# environment it was started with instead of starting anything). Needs: bwrap. Exit 0 = all pass.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SS="${NYXUS_SESSION_START:-$HERE/bin/nyxus-session-start}"     # another copy (e.g. a patched install) to test
command -v bwrap >/dev/null || { echo "SKIP: bwrap not installed"; exit 0; }
SB="$(mktemp -d "${TMPDIR:-/tmp}/q035-sess.XXXXXX")"
trap 'rm -rf "$SB"' EXIT
pass=0; fail=0
ok()  { echo "PASS  $*"; pass=$((pass+1)); }
bad() { echo "FAIL  $*"; fail=$((fail+1)); }

setup() {
  rm -rf "$SB/hm"; mkdir -p "$SB/hm/.local/bin" "$SB/hm/.local/state/nyxus" "$SB/hm/.cache"
  local b="$SB/hm/.local/bin"
  for t in dbus-update-activation-environment gsettings nyxus-publish-look nyxus-gpu-probe lspci nyxus-hypr-launch; do
    printf '#!/bin/sh\necho "%s $*" >> "$HOME/stub.log"\nexit 0\n' "$t" > "$b/$t"; chmod +x "$b/$t"
  done
  printf '#!/bin/sh\n{ echo "SAFE=${NYXUS_SAFE_MODE:-}"; echo "REASON=${NYXUS_SAFE_REASON:-}"; echo "ARGS=$*"; } > "$HOME/started"\nexit 0\n' > "$b/start-hyprland"
  chmod +x "$b/start-hyprland"
  cp "$HERE/bin/nyxus-safe-keycheck" "$b/"
}
run() {   # run [env K=V ...] -- [args]
  local envs=() ; while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=(--setenv "${1%%=*}" "${1#*=}"); shift; done; shift
  rm -f "$SB/hm/started"
  bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /run --tmpfs /tmp --bind "$SB" "$SB" \
        --unshare-net --unshare-ipc --die-with-parent --clearenv \
        --setenv HOME "$SB/hm" --setenv PATH "/usr/bin" --setenv USER tester \
        --setenv DBUS_SESSION_BUS_ADDRESS unix:path=/nonexistent "${envs[@]}" \
        bash "$SS" "$@" </dev/null >/dev/null 2>"$SB/err"
  echo $?
}
got() { grep -h "^$1=" "$SB/hm/started" 2>/dev/null | cut -d= -f2-; }

setup
rc=$(run NYXUS_SAFE_KEYCHECK_STATE=0 --)
[ "$rc" = 0 ] && [ -f "$SB/hm/started" ] && [ -z "$(got SAFE)" ] && ok "normal sign-in: Hyprland started, no safe mode" || bad "normal sign-in (rc=$rc $(cat "$SB/err"))"
[ ! -f "$SB/hm/.local/state/nyxus/safe-last-login" ] && ok "normal sign-in writes no safe record" || bad "normal wrote a safe record"

rc=$(run NYXUS_SAFE_KEYCHECK_STATE=0 -- --safe)
[ "$(got SAFE)" = 1 ] && [ "$(got REASON)" = menu ] && ok "--safe (session list) -> safe, reason menu" || bad "--safe: $(cat "$SB/hm/started" 2>&1)"
grep -q '^reason=menu' "$SB/hm/.local/state/nyxus/safe-last-login" && ok "safe-last-login records how" || bad "no safe-last-login"
[ "$(got ARGS)" = "" ] && ok "--safe is not passed on to Hyprland" || bad "args leaked: $(got ARGS)"

setup; echo 1 > "$SB/hm/.local/state/nyxus/safe-next-login"
run NYXUS_SAFE_KEYCHECK_STATE=0 -- >/dev/null
[ "$(got SAFE)" = 1 ] && [ "$(got REASON)" = settings ] && ok "Settings flag -> safe, reason settings" || bad "flag: $(cat "$SB/hm/started" 2>&1)"
[ ! -f "$SB/hm/.local/state/nyxus/safe-next-login" ] && [ -f "$SB/hm/.local/state/nyxus/safe-next-login.used" ] && ok "flag is used up (renamed .used)" || bad "flag not used up"
run NYXUS_SAFE_KEYCHECK_STATE=0 -- >/dev/null
[ -z "$(got SAFE)" ] && ok "the sign-in after that is normal (once only)" || bad "safe repeated"

setup
run NYXUS_SAFE_KEYCHECK_STATE=1 -- >/dev/null
[ "$(got SAFE)" = 1 ] && [ "$(got REASON)" = key ] && ok "Shift held -> safe, reason key" || bad "key: $(cat "$SB/hm/started" 2>&1)"
run NYXUS_SAFE_KEYCHECK_STATE=1 NYXUS_SAFE_KEYCHECK=0 -- >/dev/null
[ -z "$(got SAFE)" ] && ok "NYXUS_SAFE_KEYCHECK=0 turns the Shift check off" || bad "keycheck not disabled"
rm -f "$SB/hm/.local/bin/nyxus-safe-keycheck"
run NYXUS_SAFE_KEYCHECK_STATE=1 -- >/dev/null
[ -f "$SB/hm/started" ] && [ -z "$(got SAFE)" ] && ok "no keycheck tool -> normal sign-in (fails closed)" || bad "missing keycheck broke sign-in"

# a keycheck that hangs, even one that ignores SIGTERM, must never hold up sign-in (timeout -k): <= 4 s
for body in 'sleep 30' 'trap "" TERM; sleep 30'; do
  setup; printf '#!/bin/bash\n%s\n' "$body" > "$SB/hm/.local/bin/nyxus-safe-keycheck"
  t0=$(date +%s%N); run -- >/dev/null; ms=$(( ($(date +%s%N) - t0) / 1000000 ))
  [ -f "$SB/hm/started" ] && [ -z "$(got SAFE)" ] && [ "$ms" -le 4000 ] && ok "keycheck '$body' -> normal sign-in in ${ms} ms" \
    || bad "keycheck '$body' held sign-in (${ms} ms, started=$([ -f "$SB/hm/started" ] && echo y || echo n))"
done

setup
run NYXUS_SAFE_MODE=1 NYXUS_SAFE_REASON=stale NYXUS_SAFE_KEYCHECK_STATE=0 -- >/dev/null
[ -z "$(got SAFE)" ] && [ -z "$(got REASON)" ] && ok "an inherited NYXUS_SAFE_MODE is cleared on a normal sign-in" || bad "stale env kept"
! grep -q nyxus-hypr-launch "$SB/hm/stub.log" 2>/dev/null && ok "the kernel-flag recovery path was not taken" || bad "hypr-launch ran"

echo "session-start safe tests: $pass passed, $fail failed"
[ "$fail" = 0 ]
