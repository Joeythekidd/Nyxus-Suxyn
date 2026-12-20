#!/usr/bin/env bash
# owner-power-p06a-1218.sh — P0-6a owner step: a swapfile big enough to hibernate, the hardened nyxus-hibernate, the
# resume checker, and logind's 12 s wait for the lock before sleep (S04-09).
#
# OWNER RUNS THIS BY HAND (Rule 7). No agent runs --apply/--undo; builders only run --dry-run and the test.
#
# Re-pinned 2026-12-20 (T-0060): 1 source pin (nyxus-hibernate). In that file the one line of the header that
# credits the author changed (the public credit, "Joseph Anthony"); no line of code did. `git diff 8863d1e8 -- <file>` shows it.
# The pins of what must be installed NOW, and every other row, are as reviewed.
#
#   owner-power-p06a-1218.sh --dry-run        (default) read-only: the machine, the plan, every pre-check
#   sudo bash owner-power-p06a-1218.sh --apply
#   sudo bash owner-power-p06a-1218.sh --undo
#
# What --apply does (every file it replaces is backed up first; nothing of yours is deleted):
#   /usr/local/bin/nyxus-hibernate            replaced: the swapfile resize no longer removes a swapfile that is still
#                                             in use (swapoff failing used to be ignored) and switches disk swap ON
#                                             again afterwards (it used to stay off until the next boot)
#   /usr/local/bin/nyxus-resume-check         new: the record of every sleep/wake (S04-09 step 1 enables its user unit)
#   /etc/systemd/logind.conf.d/30-nyxus-lock-before-sleep.conf   new: InhibitDelayMaxSec=12. NOT reloaded now: logind
#                                             reads it at the next boot, which this step needs anyway. systemd-logind
#                                             is never restarted (that would end the desktop session).
#   then runs the new `nyxus-hibernate --setup --strict`, which on this machine:
#     · resizes /swap/swapfile 17 → 25 GiB (RAM rounded up + 2 GiB) with `btrfs filesystem mkswapfile`:
#       swapoff first (its pages go back to RAM / zram; checked below), swapon again after;
#       the old swapfile is the only file this removes, and only once the new one is on
#     · writes resume=UUID=… resume_offset=<new> into /etc/default/grub and regenerates /boot/grub/grub.cfg
#     · records the verdict in /var/lib/nyxus/hibernate.state
#   then checks: swap on, 25 GiB, NOCOW (lsattr C), `btrfs inspect-internal map-swapfile -r` = the resume_offset in
#   /etc/default/grub AND in grub.cfg, state available=yes; and writes the new offset to /sys/power/resume_offset, so
#   that the RUNNING kernel writes a hibernation image to the right place. That matters before the reboot: UPower's
#   CriticalPowerAction here is HybridSleep, which hibernates on a nearly empty battery, and the running kernel still
#   points at where the OLD swapfile started.
#
# !! Do NOT hibernate on purpose (systemctl hibernate, Power menu > Hibernate) until you have restarted once and
# !! `cat /proc/cmdline` shows the new resume_offset. Then: nyxus-hibernate --check   (must say available)
#
# If --setup or a check fails:
#   · the swapfile was NOT replaced (its offset is unchanged): every file is put back exactly → exit 4
#   · the swapfile WAS replaced: an old resume_offset would point at the wrong place, so /etc/default/grub and
#     grub.cfg are NOT put back; the message says exactly what is wrong and what to run → exit 5
#
# --undo puts the old nyxus-hibernate back and moves the two new files into the state dir. It deliberately leaves the
# 25 GiB swapfile, /etc/default/grub, grub.cfg and hibernate.state as they are: they describe the swapfile that is on
# disk NOW, and the old resume_offset would point a resume at a place that no longer holds swap. It checks that they
# still agree and says so. It refuses if a file it installed was changed after --apply. The state dir is archived.
#
# Exit codes: 0 done / dry-run OK, 2 usage (exactly one non-empty mode), 3 refused (nothing changed), 4 failed + put
# back, 5 needs a hand step. INT/TERM/HUP during --apply go through the same put-back; the put-back and --undo
# themselves cannot be interrupted half way.
#
# Test hook (tests/test-owner-power-p06a.sh): NYXUS_OS_ROOT=<fake root> prefixes every path (/etc, /usr, /boot,
# /var, /proc, /sys). With it set, the tool overrides MUST all be set or the script refuses, so a test can never
# reach the real tools: NYXUS_P06A_SETUP (the --setup command), NYXUS_BTRFS, NYXUS_LSATTR, NYXUS_FINDMNT.
set -euo pipefail

R_RAW="${NYXUS_OS_ROOT:-}"
R="$R_RAW"
while [[ "$R" == */ ]]; do R="${R%/}"; done
# A fake root is checked and made canonical BEFORE any path is derived from it. Refused: the real root in disguise
# ("/", "///", "/.", "/./", "/tmp/..", a relative path to /, a symlink to /), a symlink, or not an existing directory.
if [[ -n "$R_RAW" ]]; then
  _canon=""
  if [[ -z "$R" || -L "$R" || ! -d "$R_RAW" ]] || ! _canon=$(realpath -e -- "$R_RAW") || [[ -z "$_canon" || "$_canon" == / ]]; then
    printf 'refused: NYXUS_OS_ROOT=%q is not a fake root (the real root, a symlink, or not an existing directory): unset NYXUS_OS_ROOT to work on this machine\nnothing changed\n' "$R_RAW"
    exit 3
  fi
  R=$_canon
fi
TAG="p06a-1218"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE="$R/var/lib/nyxus/owner-steps/$TAG"
HIB="/usr/local/bin/nyxus-hibernate"
DEFAULT_GRUB="$R/etc/default/grub"
GRUB_CFG="$R/boot/grub/grub.cfg"
HSTATE="$R/var/lib/nyxus/hibernate.state"
FSTAB="$R/etc/fstab"
SYS_OFF="$R/sys/power/resume_offset"
# Tool overrides are the test seam ONLY: on the real root they are refused below and the real tools are used.
if [[ -n "$R" ]]; then
  SETUP=("${NYXUS_P06A_SETUP:-}"); BTRFS="${NYXUS_BTRFS:-}"; LSATTR="${NYXUS_LSATTR:-}"; FINDMNT="${NYXUS_FINDMNT:-}"
else
  SETUP=("$HIB" --setup --strict); BTRFS=btrfs; LSATTR=lsattr; FINDMNT=findmnt
fi
MARGIN_KB=$(( 2 * 1048576 ))      # swapoff needs the swapfile's used pages + 2 GiB to spare in MemAvailable

# source | target | mode | sha256 new | sha256 the target must have now ("absent" = new)
ITEMS=(
  "bin/nyxus-hibernate|/usr/local/bin/nyxus-hibernate|0755|1f83a789a542e818b3547d1c97cdb26576bd4f15364d07a95e0a7a5ab3daa85b|d8dd52ef149ec5c1b339ee9b45aebaf6ba36b23b55c1755d8cd89487f641f390"
  "bin/nyxus-resume-check|/usr/local/bin/nyxus-resume-check|0755|56b4443f42d2bb06573418d9db0fcb916826ab0762af384ee410412e7b29e0ef|absent"
  "iso-builder/profile/airootfs/etc/systemd/logind.conf.d/30-nyxus-lock-before-sleep.conf|/etc/systemd/logind.conf.d/30-nyxus-lock-before-sleep.conf|0644|502e8f76e89b947fc4f97754997652a20c802e43c8aef359154707acc8ed59a0|absent"
)

# Output can never abort the script: with `| tee` and a Ctrl-C (or a reader that quits early) stdout is a dead pipe,
# and a failed printf under `set -e` — or SIGPIPE itself, ignored from the first change on (trap '' PIPE below) —
# must not end the run before its put-back. Bash still says "write error: Broken pipe" on stderr (left visible).
say()  { printf '%s\n' "$*" || :; }
ok()   { printf '  ok    %s\n' "$*" || :; }
warn() { printf '  WARN  %s\n' "$*" || :; }
bad()  { printf '  FAIL  %s\n' "$*" || :; }
now()  { date '+%Y-%m-%d %I:%M:%S %p %Z'; }
stamp(){ date '+%Y%m%d-%H%M%S'; }
refuse() { say "refused: $*"; say "nothing changed"; exit 3; }
sha() { sha256sum "$1" | cut -d' ' -f1; }
field() { local IFS='|'; local -a a; read -r -a a <<<"$1"; printf '%s' "${a[$2]}"; }
gib() { printf '%s' $(( ($1 + 524288) / 1048576 )); }     # KiB -> GiB, rounded
# a fresh archive path: BASE-<stamp>.<pid>[.n] that does not exist (same-second runs never nest)
fresh() { local p c n=1; p="$1-$(stamp).$$"; c="$p"; while [[ -e "$c" || -L "$c" ]]; do n=$((n+1)); c="$p.$n"; done; printf '%s' "$c"; }
USAGE="usage: $0 --dry-run | --apply | --undo | --help   (exactly one)"

if (( $# > 1 )); then say "$USAGE"; say "one mode only (got: $*)"; exit 2; fi
if (( $# == 1 )) && [[ -z "$1" ]]; then say "$USAGE"; say "an empty argument is not a mode"; exit 2; fi
MODE="${1:---dry-run}"
case "$MODE" in --dry-run|--apply|--undo) ;; -h|--help) sed -n '2,48p' "${BASH_SOURCE[0]}"; exit 0 ;;
  *) say "$USAGE"; exit 2 ;; esac
if [[ -n "$R" ]]; then
  [[ -n "${NYXUS_P06A_SETUP:-}" && -n "${NYXUS_BTRFS:-}" && -n "${NYXUS_LSATTR:-}" && -n "${NYXUS_FINDMNT:-}" ]] \
    || refuse "NYXUS_OS_ROOT is set but a tool override is missing (would reach the real system tools)"
else
  for _v in NYXUS_P06A_SETUP NYXUS_BTRFS NYXUS_LSATTR NYXUS_FINDMNT; do
    if [[ -n "${!_v+set}" ]]; then refuse "$_v is set: tool overrides are for the test seam (NYXUS_OS_ROOT) only — unset it"; fi
  done
  if [[ "$MODE" != --dry-run && "$EUID" -ne 0 ]]; then say "run $MODE with sudo"; exit 2; fi
fi

# ── facts (read-only). Every helper returns 0 and prints nothing when it cannot answer, so a missing or odd file
# can never kill the script under `set -e` half way: the caller decides what an empty answer means. ──────────────
swapfile() { [[ -f "$FSTAB" && -r "$FSTAB" ]] || return 0; awk '$1 !~ /^#/ && $3 == "swap" && $1 ~ /^\// { print $1; exit }' "$FSTAB" || true; }
swaps_line() { [[ -r "$R/proc/swaps" ]] || return 0; F="$1" awk 'NR > 1 && $1 == ENVIRON["F"]' "$R/proc/swaps" || true; }
can_map() { [[ -n "$R" || "$EUID" -eq 0 ]]; }    # map-swapfile needs root
mem_kb() { [[ -r "$R/proc/meminfo" ]] || return 0; awk -v k="$1:" '$1 == k { print $2 }' "$R/proc/meminfo" || true; }
grub_off() {
  [[ -f "$DEFAULT_GRUB" && -r "$DEFAULT_GRUB" ]] || return 0
  { grep -E '^GRUB_CMDLINE_LINUX_DEFAULT=' "$DEFAULT_GRUB" || true; } | tail -n 1 | tr ' "'"'" '\n\n\n' | sed -n 's/^resume_offset=//p' | tail -n 1
}
cmd_off() { [[ -r "$R/proc/cmdline" ]] || return 0; tr ' ' '\n' < "$R/proc/cmdline" | sed -n 's/^resume_offset=//p' | tail -n 1; }
cfg_has_off() { [[ -n "$1" && -f "$GRUB_CFG" && -r "$GRUB_CFG" ]] && grep -qE "resume_offset=$1([^0-9]|\$)" "$GRUB_CFG"; }
map_off() { local o; o=$("$BTRFS" inspect-internal map-swapfile -r "$1") || return 0; printf '%s' "${o//[!0-9]/}"; }
nocow() { local a; a=$("$LSATTR" "$1") || return 1; [[ "${a%% *}" == *C* ]]; }
st_av() { [[ -f "$HSTATE" && -r "$HSTATE" ]] || return 0; sed -n 's/^available=//p' "$HSTATE" | tail -n 1; }
sys_off_now() { if [[ -f "$SYS_OFF" && -r "$SYS_OFF" && ! -L "$SYS_OFF" ]]; then cat "$SYS_OFF"; else printf '?'; fi; }
# hib_plan from the NEW nyxus-hibernate (one sizing rule, not a copy of it): "<need_bytes> <action> <reason>"
plan_for() {  # file
  local ram cur fa fs
  ram=$(mem_kb MemTotal); cur=$(stat -c %s "$1") || return 0
  fa=$(stat -f -c '%a' "$1") && fs=$(stat -f -c '%S' "$1") || return 0
  [[ "$ram" =~ ^[0-9]+$ && "$cur" =~ ^[0-9]+$ && "$fa" =~ ^[0-9]+$ && "$fs" =~ ^[0-9]+$ ]] || return 0
  ( export NYXUS_HIBERNATE_LIB=1; set +u
    # shellcheck source=/dev/null
    . "$REPO/bin/nyxus-hibernate"; hib_plan "$ram" "$cur" "$(( fa * fs ))" ) || true
}
other_wait() {   # another logind file already setting InhibitDelayMaxSec -> its name
  local f
  for f in "$R/etc/systemd/logind.conf" "$R"/etc/systemd/logind.conf.d/*.conf; do
    [[ -r "$f" ]] || continue
    [[ "$f" == "$R/etc/systemd/logind.conf.d/30-nyxus-lock-before-sleep.conf" ]] && continue
    if grep -qE '^[[:space:]]*InhibitDelayMaxSec[[:space:]]*=' "$f"; then printf '%s' "${f#"$R"}"; return 0; fi
  done
  return 1
}
tstate() {  # dst new old -> new | old | absent | other:<what>
  local d="$R$1" h
  if [[ -L "$d" ]]; then printf 'other:symlink'; return; fi
  if [[ ! -e "$d" ]]; then [[ "$3" == absent ]] && printf absent || printf 'other:missing'; return; fi
  if [[ ! -f "$d" ]]; then printf 'other:not-a-regular-file'; return; fi
  h=$(sha "$d") || { printf 'other:unreadable'; return; }
  if [[ "$h" == "$2" ]]; then printf new; elif [[ "$h" == "$3" ]]; then printf old; else printf 'other:%s' "${h:0:12}"; fi
}
# no symlink, and a regular file if present (MUST: it has to exist)
plain() {  # path [must]
  if [[ -L "$1" ]]; then bad "${1#"$R"} is a symlink — refusing to read or write through it"; return 1; fi
  if [[ -e "$1" && ! -f "$1" ]]; then bad "${1#"$R"} is not a regular file"; return 1; fi
  if [[ "${2:-}" == must && ! -e "$1" ]]; then bad "${1#"$R"} is missing"; return 1; fi
  return 0
}

# a directory (or absent), never a symlink
plain_dir() {  # path
  if [[ -L "$1" ]]; then bad "${1#"$R"} is a symlink — refusing to read or write through it"; return 1; fi
  if [[ -e "$1" && ! -d "$1" ]]; then bad "${1#"$R"} is not a directory"; return 1; fi
  return 0
}
# every directory on the way to anything this step reads, writes or archives into, and the state files and backups:
# no symlink anywhere (a link would let a write — or a put-back — land somewhere else). Prints FAIL lines; returns
# the number of problems.
no_links() {
  local d n=0 f
  for d in "$R/usr" "$R/usr/local" "$R/usr/local/bin" "$R/etc" "$R/etc/default" "$R/etc/systemd" "$R/etc/systemd/logind.conf.d" \
           "$R/boot" "$R/boot/grub" "$R/var" "$R/var/lib" "$R/var/lib/nyxus" "$R/var/lib/nyxus/owner-steps" "$R/sys" "$R/sys/power" \
           "$STATE" "$STATE/backup" "$STATE/backup/etc" "$STATE/backup/etc/default" "$STATE/backup/etc/systemd" \
           "$STATE/backup/etc/systemd/logind.conf.d" "$STATE/backup/boot" "$STATE/backup/boot/grub" "$STATE/backup/var" \
           "$STATE/backup/var/lib" "$STATE/backup/var/lib/nyxus" "$STATE/backup/usr" "$STATE/backup/usr/local" \
           "$STATE/backup/usr/local/bin" "$STATE/removed-by-undo"; do
    plain_dir "$d" || n=$((n+1))
  done
  for f in "$STATE/applied" "$STATE/installed" "$STATE/offset-before" "$STATE/backup/etc/default/grub" "$STATE/backup/boot/grub/grub.cfg" \
           "$STATE/backup/var/lib/nyxus/hibernate.state" "$STATE/backup/usr/local/bin/nyxus-hibernate"; do
    plain "$f" || n=$((n+1))
  done
  return "$n"
}

PLAN=(); SWAPF=""; NEED=0; ACT=""
preflight() {
  local p=0 it src dst new old st h line used_kb avail_kb why off_g off_c o
  say "== PRE-FLIGHT ($(now))"
  for it in "${ITEMS[@]}"; do
    src=$(field "$it" 0); dst=$(field "$it" 1); new=$(field "$it" 3); old=$(field "$it" 4)
    if [[ -L "$REPO/$src" || ! -f "$REPO/$src" ]]; then bad "$src missing or not a regular file"; p=$((p+1)); continue; fi
    h=$(sha "$REPO/$src")
    if [[ "$h" != "$new" ]]; then bad "$src is ${h:0:12}, pinned ${new:0:12} (changed after review: re-pin)"; p=$((p+1)); continue; fi
    st=$(tstate "$dst" "$new" "$old")
    case "$st" in
      new)    ok "$dst already the new version" ;;
      old)    ok "$dst ${old:0:12} → ${new:0:12}: will be REPLACED (backup kept)"; PLAN+=("$it") ;;
      absent) ok "$dst: will be CREATED"; PLAN+=("$it") ;;
      *)      bad "$dst is ${st#other:}, not the version this was built on"; p=$((p+1)) ;;
    esac
  done
  no_links || p=$((p+$?))
  plain "$DEFAULT_GRUB" must || p=$((p+1))
  plain "$GRUB_CFG" must || p=$((p+1))
  plain "$HSTATE" || p=$((p+1))
  plain "$SYS_OFF" || p=$((p+1))
  if o=$(other_wait); then bad "$o already sets InhibitDelayMaxSec (merge by hand first)"; p=$((p+1)); fi
  SWAPF=$(swapfile)
  if [[ -z "$SWAPF" ]]; then bad "no swapfile in /etc/fstab: nothing to size"; p=$((p+1)); return "$p"; fi
  if ! plain "$R$SWAPF" must; then p=$((p+1)); return "$p"; fi
  if ! plain_dir "$(dirname "$R$SWAPF")"; then p=$((p+1)); return "$p"; fi
  h=$("$FINDMNT" -no FSTYPE -T "$R$SWAPF") || h=""
  if [[ "$h" != btrfs ]]; then bad "$SWAPF is on '${h:-?}', not btrfs (this step is written for the btrfs @swap layout)"; p=$((p+1)); fi
  line=$(swaps_line "$SWAPF")
  used_kb=$(awk '{ print $4 }' <<<"$line"); [[ "$used_kb" =~ ^[0-9]+$ ]] || used_kb=0
  avail_kb=$(mem_kb MemAvailable)
  if [[ ! "$avail_kb" =~ ^[0-9]+$ ]]; then bad "cannot read MemAvailable from /proc/meminfo"; p=$((p+1))
  elif [[ -n "$line" ]]; then
    if (( avail_kb >= used_kb + MARGIN_KB )); then ok "swapoff can take back ${SWAPF}'s $(( used_kb / 1024 )) MiB: MemAvailable $(( avail_kb / 1024 )) MiB (needs + 2 GiB spare)"
    else bad "swapoff of ${SWAPF} needs $(( used_kb / 1024 )) MiB + 2 GiB free, MemAvailable is $(( avail_kb / 1024 )) MiB: close some apps first"; p=$((p+1)); fi
  else warn "$SWAPF is not active now (no swapoff/swapon needed)"; fi
  NEED=0; ACT=""; why=""
  read -r NEED ACT why < <(plan_for "$R$SWAPF") || true
  [[ "$NEED" =~ ^[0-9]+$ ]] || { NEED=0; ACT=""; why="the sizing rule could not be run (stat / meminfo)"; }
  case "$ACT" in
    grow) ok "size: ${why} → $(( NEED / 1048576 ))m with btrfs filesystem mkswapfile" ;;
    keep) ok "size: ${why}" ;;
    *)    bad "size: ${why:-?} (hibernate cannot be offered: nothing to do)"; p=$((p+1)) ;;
  esac
  off_g=$(grub_off); off_c=$(cmd_off)
  say "        resume_offset now: /etc/default/grub=${off_g:-none}  /proc/cmdline=${off_c:-none}  /sys/power/resume_offset=$(sys_off_now)"
  if [[ -n "$off_g" ]]; then
    if [[ -e "$GRUB_CFG" && ! -r "$GRUB_CFG" ]]; then say "        grub.cfg: needs root to read (--apply checks it after --setup)"
    elif cfg_has_off "$off_g"; then ok "grub.cfg carries resume_offset=${off_g} (agrees with /etc/default/grub)"
    else warn "grub.cfg does NOT carry resume_offset=${off_g}: --setup will regenerate it"; fi
  fi
  if ! can_map; then say "        map-swapfile -r ${SWAPF}: needs root (--apply reads it before changing anything)"
  else
    h=$(map_off "$R$SWAPF")
    if [[ -n "$h" ]]; then say "        map-swapfile -r ${SWAPF} = $h (current file)"
    else bad "btrfs inspect-internal map-swapfile -r ${SWAPF} failed"; p=$((p+1)); fi
  fi
  if pgrep --quiet -x rsync; then warn "an rsync is running: the resize writes ~25 GiB and will slow it (it is not interrupted)"; fi
  return "$p"
}

# ── apply ───────────────────────────────────────────────────────────────────────────────────────────────────────
TMPS=()          # temp files of this run (same dir as their target): cleaned on failure
put() {  # src dst mode — same-dir mktemp + install -T + rename -T
  local tmp
  tmp=$(mktemp "$(dirname "$2")/.$(basename "$2").$TAG.XXXXXX") || return 1
  TMPS+=("$tmp")
  install -T -m "$3" -- "$1" "$tmp" || return 1
  mv -fT -- "$tmp" "$2"
}
record() { printf '%s\t%s\n' "$1" "$2" >> "$STATE/applied"; }
# Run --setup with its stdout + stderr through `tee -p` into a fresh log in the state dir: it then always writes into
# a live pipe, so a dead terminal (| tee + Ctrl-C, a reader that quit) can neither kill it in the middle of the
# swapfile resize nor make it fail on a write error. Its output is still shown as it comes, and kept.
# VER-0051: tee sits in the terminal's foreground process group, so Ctrl-C, a hangup or a TERM to the group reaches
# it too. With the default dispositions it died there while --setup (which holds those signals through the resize)
# carried on into a dead pipe and failed at its next write — before grub.cfg. tee now IGNORES INT/TERM/HUP (set in
# its own subshell, kept across exec): it lives exactly as long as the tool writes, and the signal is handled by
# this script once the tool is done.
run_tool() {  # name cmd... — returns the TOOL's exit status
  local log rc
  log=$(mktemp "$STATE/.tool-$1.XXXXXX.log") || return 1
  shift
  "$@" 2>&1 | { trap '' INT TERM HUP; exec tee -p -a -- "$log"; }
  rc=${PIPESTATUS[0]}
  return "$rc"
}
# put a backup back over DST: mktemp beside it (0600, O_EXCL, unpredictable, tracked in TMPS), the bytes, an atomic
# rename (-T), and only then the backup's owner, mode and mtime (an executable temp never sits in /usr/local/bin)
restore_from() {  # backup dst
  local t m
  [[ -f "$1" && ! -L "$1" && ! -L "$2" ]] || return 1
  m=$(stat -c '%a' -- "$1") || return 1
  t=$(mktemp "$(dirname "$2")/.$(basename "$2").$TAG.rb.XXXXXX") || return 1
  TMPS+=("$t")
  cat -- "$1" > "$t" && mv -fT -- "$t" "$2" && chown --reference="$1" -- "$2" && chmod "$m" -- "$2" && touch -r "$1" -- "$2"
}
clean_tmps() { local t; for t in "${TMPS[@]}"; do [[ -f "$t" && ! -L "$t" ]] && rm -f -- "$t"; done; return 0; }
OFF_BEFORE=""
put_back_all() {  # restore every backed-up file and move the created ones aside (only when the swapfile is unchanged)
  set +e; trap '' INT TERM HUP PIPE
  local rc=0 dst act out i
  local -a lines=()
  clean_tmps
  out=$(fresh "$STATE/rolled-back") || { bad "no archive name under ${STATE#"$R"}"; return 1; }
  mkdir -p -- "$out" || rc=1
  # read in full and checked, walked newest first: a read error is a failure, never "nothing was recorded"
  [[ -f "$STATE/applied" && ! -L "$STATE/applied" && -r "$STATE/applied" ]] || { bad "${STATE#"$R"}/applied missing or unreadable"; return 1; }
  mapfile -t lines < "$STATE/applied" || { bad "could not read ${STATE#"$R"}/applied"; return 1; }
  for (( i=${#lines[@]}-1; i>=0; i-- )); do
    IFS=$'\t' read -r dst act <<<"${lines[i]}"
    case "$act" in
      replaced) if [[ -f "$R$dst" && ! -L "$R$dst" ]] && cmp -s -- "$STATE/backup$dst" "$R$dst"; then continue; fi
                if restore_from "$STATE/backup$dst" "$R$dst"; then ok "restored $dst"
                else bad "could not restore $dst"; rc=1; fi ;;
      created)  if [[ -e "$R$dst" || -L "$R$dst" ]]; then
                  if mkdir -p -- "$out$(dirname "$dst")" && mv -fT -- "$R$dst" "$out$dst"; then ok "moved new $dst aside"; else bad "could not move $dst"; rc=1; fi
                fi ;;
      *)        bad "unknown line in ${STATE#"$R"}/applied: '${lines[i]}'"; rc=1 ;;
    esac
  done
  clean_tmps
  return $rc
}
# write the running kernel's resume offset (B8: only into a real, writable, non-symlink file; read back)
set_sys_off() {
  [[ -n "$1" && -e "$SYS_OFF" && ! -L "$SYS_OFF" && -f "$SYS_OFF" && -w "$SYS_OFF" ]] || return 1
  printf '%s\n' "$1" > "$SYS_OFF" || return 1
  [[ "$(cat "$SYS_OFF")" == "$1" ]]
}
fail_apply() {  # reason
  set +e; trap - ERR; trap '' INT TERM HUP PIPE
  bad "$*"
  say ""; say "== PUTTING BACK ($(now))"
  local off_now arch; off_now=$(map_off "$R$SWAPF")
  if [[ -n "$OFF_BEFORE" && "$off_now" == "$OFF_BEFORE" ]]; then
    # the swapfile was not replaced: the old resume_offset is still right, so the machine can go back exactly
    if put_back_all; then
      arch=$(fresh "$STATE.failed")
      if mv -T -- "$STATE" "$arch"; then
        say "put back: the swapfile was not replaced and every file is as before (backups in ${arch#"$R"})"; exit 4
      fi
      say "put back every file, but could not archive ${STATE#"$R"}: rename it by hand before running --apply again"; exit 5
    fi
    say "PUT-BACK INCOMPLETE: copy the files in ${STATE#"$R"}/backup back by hand (cp -a), then run --dry-run"; exit 5
  fi
  clean_tmps
  say "the swapfile WAS replaced (offset ${OFF_BEFORE:-?} → ${off_now:-?}), so the old resume_offset must not come back."
  if set_sys_off "$off_now"; then
    say "the running kernel now hibernates to offset ${off_now} (/sys/power/resume_offset)"
  else
    say ""
    say "  !!!! COULD NOT SET /sys/power/resume_offset to '${off_now:-?}': the RUNNING kernel still points at the OLD swapfile."
    say "  !!!! A critical-battery HybridSleep / hibernate before a restart would write to the wrong place. Keep the"
    say "  !!!! charger in, and restart soon (after the step below), or write the offset by hand:"
    say "  !!!!     echo ${off_now:-<map-swapfile -r offset>} | sudo tee /sys/power/resume_offset"
    say ""
  fi
  say "DO NOT HIBERNATE. Run: sudo $HIB --setup --strict   then: sudo bash $0 --dry-run   (shows whether grub agrees)"
  say "backups kept in ${STATE#"$R"}/backup"
  exit 5
}

# VER-0051 note: a state dir with no `installed` list = an --apply that was cut off (kill -9, power loss). Neither
# --apply ("already applied") nor --undo ("nothing finished") can go on from it; say the way out, change nothing.
# The way out is NOT copying the old grub files back: if --setup had already replaced the swapfile, the old
# resume_offset points at the wrong place. Move the dir aside and run --apply again: what this step already
# installed shows as "already the new version", and --setup re-sizes (if needed) and re-wires resume_offset.
cut_off_refuse() {
  local dst act
  say "${STATE#"$R"} exists but records no finished --apply (no installed list): an earlier --apply was cut off (kill -9 or power loss)."
  say "Nothing is changed automatically. The way out:"
  say "  1. sudo mv ${STATE#"$R"} ${STATE#"$R"}.cut-off        (keeps every backup; nothing is deleted)"
  say "  2. sudo bash $0 --dry-run        (files this step already installed show as \"already the new version\")"
  say "  3. sudo bash $0 --apply          (re-sizes the swapfile if needed and re-wires resume_offset)"
  say "  Do NOT copy the old /etc/default/grub or grub.cfg back by hand: after a swapfile replace their resume_offset is wrong."
  if [[ -f "$STATE/applied" && ! -L "$STATE/applied" ]]; then
    say "  Complete backups (each is recorded only after its copy finished), for a hand merge only:"
    while IFS=$'\t' read -r dst act; do
      [[ "$act" == replaced ]] && say "    ${STATE#"$R"}/backup$dst"
    done < "$STATE/applied"
    say "  Any other file under ${STATE#"$R"}/backup may be a partial copy: never use it."
  fi
  refuse "no finished --apply recorded in ${STATE#"$R"} (move the dir aside, see above)"
}

do_apply() {
  local it src dst mode rc off_now off_g line size_kb sv s f inst
  trap '' PIPE     # a dead stdout (| tee + Ctrl-C) must never end --apply before its put-back; --setup inherits it
  [[ -L "$STATE" ]] && refuse "${STATE#"$R"} is a symlink"
  if [[ -d "$STATE" && ! -f "$STATE/installed" ]]; then cut_off_refuse; fi
  [[ ! -e "$STATE" ]] || refuse "${STATE#"$R"} exists: already applied (run --undo first)"
  preflight || refuse "pre-flight failed (FAIL lines above)"
  OFF_BEFORE=$(map_off "$R$SWAPF")
  [[ -n "$OFF_BEFORE" ]] || refuse "btrfs inspect-internal map-swapfile -r $SWAPF gave no offset"
  say ""; say "== APPLY ($(now))"
  { mkdir -p -- "$STATE/backup" && chmod 0700 "$STATE" && : > "$STATE/applied"; } || refuse "cannot write ${STATE#"$R"}"
  # From here on every failure goes through fail_apply: by hand (|| fail_apply), by the ERR trap (errtrace; acts in
  # this shell only, never inside a $(…) subshell) for anything that slips through, and on INT/TERM/HUP.
  set -E
  trap '(( BASH_SUBSHELL == 0 )) && fail_apply "unexpected failure (line $LINENO)"' ERR
  trap 'fail_apply "interrupted"' INT TERM HUP
  printf '%s\n' "$OFF_BEFORE" > "$STATE/offset-before" || fail_apply "could not write ${STATE#"$R"}/offset-before"
  for f in /etc/default/grub /boot/grub/grub.cfg /var/lib/nyxus/hibernate.state; do
    if [[ -e "$R$f" ]]; then
      { mkdir -p -- "$STATE/backup$(dirname "$f")" && cp -aT -- "$R$f" "$STATE/backup$f"; } || fail_apply "could not back up $f"
      record "$f" replaced || fail_apply "could not record $f"
    fi
  done
  ok "backed up /etc/default/grub, /boot/grub/grub.cfg, hibernate.state; swapfile offset now ${OFF_BEFORE}"
  for it in "${PLAN[@]}"; do
    src=$(field "$it" 0); dst=$(field "$it" 1); mode=$(field "$it" 2)
    if [[ -e "$R$dst" ]]; then
      { mkdir -p -- "$STATE/backup$(dirname "$dst")" && cp -aT -- "$R$dst" "$STATE/backup$dst"; } || fail_apply "could not back up $dst"
      record "$dst" replaced || fail_apply "could not record $dst"
    else
      record "$dst" created || fail_apply "could not record $dst"
    fi
    { mkdir -p -- "$(dirname "$R$dst")" && put "$REPO/$src" "$R$dst" "$mode"; } || fail_apply "could not install $dst"
    ok "installed $dst"
  done
  say "-- ${SETUP[*]}"
  rc=0; run_tool setup "${SETUP[@]}" || rc=$?
  (( rc == 0 )) || fail_apply "nyxus-hibernate --setup --strict exited $rc"
  say "-- checks"
  line=$(swaps_line "$SWAPF"); size_kb=$(awk '{ print $3 }' <<<"$line"); [[ "$size_kb" =~ ^[0-9]+$ ]] || size_kb=0
  [[ -n "$line" ]] && ok "$SWAPF is on (swapon)" || fail_apply "$SWAPF is not active after --setup"
  (( size_kb * 1024 >= NEED - 1048576 )) && ok "$SWAPF is $(gib "$size_kb") GiB (needed $(( (NEED + 536870912) / 1073741824 )) GiB)" || fail_apply "$SWAPF is ${size_kb} KiB, needed ${NEED} bytes"
  plain "$R$SWAPF" must || fail_apply "$SWAPF is not a plain file after --setup"
  nocow "$R$SWAPF" && ok "$SWAPF is NOCOW (lsattr C)" || fail_apply "$SWAPF is not NOCOW"
  off_now=$(map_off "$R$SWAPF"); off_g=$(grub_off)
  [[ -n "$off_now" && "$off_g" == "$off_now" ]] && ok "map-swapfile -r = ${off_now} = resume_offset in /etc/default/grub" || fail_apply "map-swapfile -r = ${off_now:-?} but /etc/default/grub has ${off_g:-none}"
  cfg_has_off "$off_now" && ok "grub.cfg carries resume_offset=${off_now}" || fail_apply "grub.cfg does not carry resume_offset=${off_now}"
  sv=$(st_av)
  [[ "$sv" == yes ]] && ok "hibernate.state: available=yes" || fail_apply "hibernate.state says available=${sv:-? (missing)}"
  set_sys_off "$off_now" && ok "running kernel: /sys/power/resume_offset = ${off_now} (a critical-battery HybridSleep now writes to the new file)" \
    || fail_apply "could not set /sys/power/resume_offset to ${off_now} (missing, a symlink, or not writable)"
  printf 'applied %s\n' "$(now)" >> "$STATE/offset-before" || fail_apply "could not write ${STATE#"$R"}/offset-before"
  inst=$(mktemp "$STATE/.installed.XXXXXX") || fail_apply "could not create the installed list"
  TMPS+=("$inst")
  for it in "${ITEMS[@]}"; do
    dst=$(field "$it" 1)
    s=$(sha "$R$dst") || fail_apply "could not hash $dst"
    [[ "$s" =~ ^[0-9a-f]{64}$ ]] || fail_apply "could not hash $dst"
    printf '%s %s\n' "$s" "$dst" >> "$inst" || fail_apply "could not write the installed list"
  done
  mv -fT -- "$inst" "$STATE/installed" || fail_apply "could not write ${STATE#"$R"}/installed"
  trap - ERR INT TERM HUP; set +E      # PIPE stays ignored: the closing lines must not turn a finished run into 141
  say ""
  say "DONE — $(now). Swapfile $(gib "$size_kb") GiB at offset ${off_now} (was ${OFF_BEFORE})."
  say ""
  say "  !! Do NOT hibernate on purpose until you have RESTARTED once and 'cat /proc/cmdline' shows resume_offset=${off_now}."
  say "  !! Then check: nyxus-hibernate --check   (must say available)"
  say "  logind's 12 s lock wait starts with that restart (logind is not restarted or reloaded now)."
  say "  Undo: sudo bash $0 --undo"
}

do_undo() {
  local sum dst changed=0 out off_now off_g arch n=0
  trap '' PIPE     # a dead stdout must never stop --undo half way
  no_links || refuse "a symlink / wrong type where this step reads or writes (FAIL lines above)"
  if [[ -d "$STATE" && ! -L "$STATE" && ! -e "$STATE/installed" && ! -L "$STATE/installed" ]]; then cut_off_refuse; fi
  [[ -f "$STATE/installed" && ! -L "$STATE/installed" && -s "$STATE/installed" ]] || refuse "no completed --apply recorded in ${STATE#"$R"}"
  [[ -f "$STATE/applied" && ! -L "$STATE/applied" && -r "$STATE/applied" ]] || refuse "${STATE#"$R"}/applied is missing or unreadable"
  while read -r sum dst; do
    n=$((n+1))
    if [[ -L "$R$dst" || ! -f "$R$dst" || "$(sha "$R$dst" || true)" != "$sum" ]]; then bad "$dst changed after --apply"; changed=1; fi
    if grep -qxF "$dst"$'\t'replaced "$STATE/applied" && [[ -L "$STATE/backup$dst" || ! -f "$STATE/backup$dst" ]]; then bad "backup of $dst missing"; changed=1; fi
  done < "$STATE/installed"
  (( n == ${#ITEMS[@]} )) || { bad "${STATE#"$R"}/installed lists $n file(s), expected ${#ITEMS[@]}"; changed=1; }
  (( changed == 0 )) || refuse "a file changed after --apply; backups are in ${STATE#"$R"}/backup for a hand merge"
  trap '' INT TERM HUP     # an undo half done is worse than one that finishes
  say "== UNDO ($(now))"
  out="$STATE/removed-by-undo"; mkdir -p -- "$out" || { bad "cannot create ${out#"$R"}"; exit 5; }
  local it new old
  for it in "${ITEMS[@]}"; do
    dst=$(field "$it" 1); new=$(field "$it" 3); old=$(field "$it" 4)
    [[ "$old" == "$new" ]] && continue
    if [[ "$old" == absent ]]; then
      if grep -qxF "$dst"$'\t'created "$STATE/applied"; then
        { mkdir -p -- "$out$(dirname "$dst")" && mv -fT -- "$R$dst" "$out$dst"; } || { bad "could not move $dst"; exit 5; }
        ok "moved $dst into ${out#"$R"}"
      fi
    elif [[ -f "$STATE/backup$dst" ]]; then
      { mkdir -p -- "$out$(dirname "$dst")" && cp -aT -- "$R$dst" "$out$dst" && restore_from "$STATE/backup$dst" "$R$dst"; } \
        || { clean_tmps; bad "could not restore $dst"; exit 5; }
      ok "restored the old $dst"
    fi
  done
  say "  left as they are, on purpose: ${SWAPF:-the swapfile} (the bigger size is harmless), /etc/default/grub, grub.cfg and"
  say "  hibernate.state — they describe the swapfile on disk now; the old resume_offset would point at the wrong place."
  off_now=$(map_off "$R$SWAPF"); off_g=$(grub_off)
  if [[ -n "$off_now" && "$off_now" == "$off_g" ]] && cfg_has_off "$off_now"; then ok "they agree: map-swapfile -r = ${off_now} = /etc/default/grub = grub.cfg"
  else
    # the nyxus-hibernate now in place is the OLD one again (it ignored a failed swapoff): do not send the owner to it
    warn "they do NOT agree (swapfile ${off_now:-?}, /etc/default/grub ${off_g:-?}): do not hibernate."
    warn "fix: sudo bash $0 --apply  (installs the fixed nyxus-hibernate and re-wires resume) — not the restored old nyxus-hibernate"
  fi
  arch=$(fresh "$STATE.undone")
  mv -T -- "$STATE" "$arch" || { bad "undone, but could not archive ${STATE#"$R"}: rename it by hand"; exit 5; }
  say "UNDONE — $(now). State archived in ${arch#"$R"}. The 12 s logind wait ends with the next restart (logind is not reloaded)."
}

case "$MODE" in
  --dry-run) if preflight; then say ""; say "dry run OK: --apply would install ${#PLAN[@]} file(s), then size the swapfile and wire resume"; exit 0; fi
             say ""; say "dry run: --apply would be REFUSED (FAIL lines above)"; exit 3 ;;
  --apply) do_apply ;;
  --undo)  SWAPF=$(swapfile); do_undo ;;
esac
