#!/usr/bin/env bash
# Focus/Game mode scripts drive the shell's Do Not Disturb (audit m-2). Sealed PATH: only stand-ins.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d "${NYXUS_TEST_TMP:-${TMPDIR:-/tmp}}/modes.XXXXXX")"
mkdir -p "$T/stub" "$T/run" "$T/cache"
cat > "$T/stub/qs" <<'S'
#!/bin/sh
# fake shell: remembers focus/game in files; "down" file = shell not running
[ -e "$FAKE/down" ] && { echo "No running instances" >&2; exit 1; }
echo "$*" >> "$FAKE/calls"
which="$5"; act="$6"; f="$FAKE/$which"
cur=off; [ -f "$f" ] && cur="$(cat "$f")"
case "$act" in on) cur=on;; off) cur=off;; toggle) [ "$cur" = on ] && cur=off || cur=on;; esac
echo "$cur" > "$f"; echo "$cur"
S
printf '#!/bin/sh\necho "hyprctl $*" >> "$FAKE/calls"\n' > "$T/stub/hyprctl"
cat > "$T/stub/powerprofilesctl" <<'S'
#!/bin/sh
# fake power-profiles-daemon: remembers the profile in a file, logs only the changes
case "$1" in
  get) cat "$FAKE/profile" ;;
  set) echo "powerprofilesctl set $2" >> "$FAKE/calls"; echo "$2" > "$FAKE/profile" ;;
esac
S
echo balanced > "$T/profile"
chmod +x "$T/stub/"*
export FAKE="$T" NYXUS_QS="$T/stub/qs" XDG_RUNTIME_DIR="$T/run" XDG_CACHE_HOME="$T/cache"
export PATH="$T/stub:/usr/bin:/bin"
fail=0; ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2' want '$3'"; fail=1; fi; }
for m in focus game; do
  s="$here/bin/nyxus-${m}mode"
  ck "$m status starts off" "$("$s" status)" off
  "$s" toggle; ck "$m toggle -> on (shell)" "$(cat "$T/$m")" on
  ck "$m status reads the shell" "$("$s" status)" on
  "$s" toggle; ck "$m toggle -> off (shell)" "$(cat "$T/$m")" off
  "$s" on; "$s" on; ck "$m on is idempotent" "$(cat "$T/$m")" on
  "$s" off; ck "$m off" "$(cat "$T/$m")" off
  # shell flips it off behind the script's back (DND switched off by hand): next toggle must turn it ON again
  echo off > "$T/$m"; "$s" toggle; ck "$m toggle trusts the shell not the file" "$(cat "$T/$m")" on
  "$s" off
  # shell not running: honest message, no crash, state file fallback
  touch "$T/down"
  err="$("$s" on 2>&1 >/dev/null)"
  case "$err" in *"not silenced"*) ck "$m says so when the shell is down" ok ok;; *) ck "$m says so when the shell is down" "$err" "message";; esac
  ck "$m fallback state" "$("$s" status)" on
  "$s" off 2>/dev/null; rm -f "$T/down"
  "$s" bogus 2>/dev/null; ck "$m bad arg exits 2" "$?" 2
done
# HF6: the shell answers "queued" while it is still loading its settings; the script must not call that "not running"
for m in focus game; do
  s="$here/bin/nyxus-${m}mode"; cp "$T/stub/qs" "$T/stub/qs.real"
  printf '#!/bin/sh\necho queued\n' > "$T/stub/qs"
  err="$("$s" on 2>&1 >/dev/null)"
  ck "$m: a queued answer is not reported as shell-not-running" "$err" ""
  ck "$m: queued answer kept as the wanted state" "$(cat "$T/run/nyxus/${m}mode.state")" on
  cp "$T/stub/qs.real" "$T/stub/qs"; rm -f "$T/run/nyxus/${m}mode.state"; "$s" off
done
ck "no dunst/mako calls" "$(grep -c -E 'dunstctl|makoctl' "$T/calls")" 0
ck "game mode asked for the performance profile" "$(grep -cx 'powerprofilesctl set performance' "$T/calls" | awk '{print ($1>0)?"yes":"no"}')" yes
ck "  and put the profile it found back" "$(cat "$T/profile")" balanced
ck "  through power-profiles-daemon only, never cpupower" "$(grep -c '^[^#]*cpupower' "$here/bin/nyxus-gamemode")" 0
ck "game mode shadow key is the modern one" "$(grep -c 'decoration:shadow:enabled' "$T/calls" | awk '{print ($1>0)?"yes":"no"}')" yes
rm -rf "$T"
[ $fail = 0 ] && echo PASS || { echo FAILED; exit 1; }
