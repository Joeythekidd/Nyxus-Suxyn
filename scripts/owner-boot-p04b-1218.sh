#!/usr/bin/env bash
# owner-boot-p04b-1218.sh — P0-4b owner step: the DKMS-for-every-kernel autoupdate, recovery parity, and the
# reliability-1211 shell pieces (last-known-good shell + session watchdog) merged with the 12-12/12-13 hotfixes.
#
# OWNER RUNS THIS BY HAND (Rule 7). No agent runs --apply/--undo; builders only run --dry-run and the test.
#
# Re-pinned 2026-12-20 (T-0060): 1 source pin (nyxus-shell-supervisor). In that file the one line of the header that
# credits the author changed (the public credit, "Joseph Anthony"); no line of code did. `git diff 8863d1e8 -- <file>` shows it.
# Re-pinned 2026-12-25 (T-0220): nyxus-shell-supervisor, without the 0.6 s wait at its start.
# The pins of what must be installed NOW, and every other row, are as reviewed.
#
#   owner-boot-p04b-1218.sh --dry-run                        (default) read-only: every target, its state, the plan
#   sudo bash owner-boot-p04b-1218.sh --apply                install (watchdog fully armed at the next sign-in)
#   sudo bash owner-boot-p04b-1218.sh --apply --watchdog-log-only
#                                                            same, but the watchdog only LOGS what it would do
#                                                            (a first day of observation, as reliability-1211 advised)
#   sudo bash owner-boot-p04b-1218.sh --undo
#
# What --apply changes (each file it replaces is backed up first; nothing is deleted, ever):
#   /usr/local/sbin/nyxus-autoupdate          replaced: the NVIDIA DKMS check now runs on a linux, linux-lts,
#                                             -headers, nvidia-open-dkms/nvidia-dkms or dkms update and covers EVERY
#                                             installed kernel (was: only `linux`, only the newest *arch* kernel)
#   /usr/local/bin/nyxus-recover              the T-0154 version: `reinstall` names packages that exist
#   /usr/local/bin/nyxus-shell-supervisor     replaced: last-known-good shell tree (M-3) + N-5 restart wait, merged
#                                             with the hung-shell watcher and jemalloc settings it already has.
#                                             Atomic rename (new inode): the RUNNING supervisor keeps the old file
#                                             and the new one starts at the next sign-in.
#   /usr/local/bin/nyxus-shell-lkg            new (status / retry of the last-known-good shell)
#   /usr/local/bin/nyxus-session-watchdog     new (M-2: a crashed, hung or shell-less desktop goes back to the
#                                             sign-in screen; it runs OUTSIDE the compositor, in the user manager)
#   /etc/systemd/user/nyxus-session-watchdog.service                 new user unit (like the ISO ships it)
#   /etc/systemd/user/default.target.wants/nyxus-session-watchdog.service
#                                             new symlink = `systemctl --global enable` (what the ISO does for
#                                             every unit in 80-nyxus.preset): starts at every sign-in
#   /etc/systemd/user/nyxus-session-watchdog.service.d/50-log-only.conf   only with --watchdog-log-only
# It does not start or stop anything and does not touch the running desktop. To start the watchdog now, as yourself
# (not root): systemctl --user daemon-reload && systemctl --user start nyxus-session-watchdog.service
# Per user, `touch ~/.config/nyxus/session-watchdog.disabled` switches the watchdog off (ConditionPathExists).
#
# Pins: every source file must have the exact sha256 reviewed for this step, and every target must be either the
# version this was built on (then it is replaced) or already the new version (then it is left alone). Anything else
# is refused before a single file changes: merge forward and re-pin, never guess.
#
# Auto-rollback: after installing, every target is re-hashed and syntax-checked; on any mismatch every file is put
# back from the backup and the new files are moved into the state dir. Exit 4 = failed and rolled back. Exit 5 =
# rollback itself failed (message says what to do).
#
# --undo puts back every replaced file and moves every file this step created into the state dir (nothing deleted).
# It refuses if a target changed after --apply (someone else edited it). The state dir is archived (renamed with a
# time stamp), never deleted.
#
# Exit codes: 0 done / dry-run OK, 2 usage (exactly ONE mode; e.g. --dry-run --apply is refused, never applied),
# 3 refused (nothing changed), 4 failed + rolled back, 5 rollback failed.
#
# Test hook (tests/test-owner-boot-p04b.sh): NYXUS_OS_ROOT=<fake root> prefixes every target path; the root check
# is skipped in that mode. Symlink targets are written as the in-root path (/etc/systemd/user/...), as systemctl does.
# NYXUS_OS_ROOT must be an existing directory that is NOT the real root in any spelling (/, ///, /., /tmp/.., a
# symlink to /): anything else is refused (exit 3). To work on this machine, leave it unset.
set -euo pipefail

R_RAW="${NYXUS_OS_ROOT:-}"
R="$R_RAW"
while [[ "$R" == */ ]]; do R="${R%/}"; done   # trailing slashes never make "//etc/…"
# B4 (cycle 4): a fake root is checked and made canonical BEFORE any path is derived from it. Refused: anything that
# is the real root in disguise ("/", "///", "/.", "/./", "/tmp/..", a relative path to /, a symlink to /), a symlink,
# or a path that is not an existing directory. R becomes the realpath, so no "..", "." or link is left in any path,
# and the root check below can never be skipped while the targets are the real ones.
if [[ -n "$R_RAW" ]]; then
  _canon=""
  if [[ -z "$R" || -L "$R" || ! -d "$R_RAW" ]] || ! _canon=$(realpath -e -- "$R_RAW") || [[ -z "$_canon" || "$_canon" == / ]]; then
    printf 'refused: NYXUS_OS_ROOT=%q is not a fake root (the real root, a symlink, or not an existing directory): unset NYXUS_OS_ROOT to work on this machine\nnothing changed\n' "$R_RAW" || :
    exit 3
  fi
  R=$_canon
fi
TAG="p04b-1218"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_BASE="$R/var/lib/nyxus/owner-steps"
STATE="$STATE_BASE/$TAG"
UNIT=nyxus-session-watchdog.service
UNITDIR_IN_ROOT=/etc/systemd/user
WANTS="$R$UNITDIR_IN_ROOT/default.target.wants/$UNIT"
WANTS_TARGET="$UNITDIR_IN_ROOT/$UNIT"
DROPIN_DIR="$R$UNITDIR_IN_ROOT/$UNIT.d"
DROPIN="$DROPIN_DIR/50-log-only.conf"

# The autoupdate payload sits under machines/<machine>/sbin (one per machine, each different): it is found by its NEW
# pin, exactly one match, so no machine name is spelled out here (check-personal). Two matches → refused at once; no
# match → refused for --apply / --dry-run only (after the arguments are read): --undo, --undo-log-only and --help
# never read a source file, and a later change to the repo's autoupdate must not make this step irreversible.
AUTOUPD_NEW=240e5d17f06dba106e99d05ab32bc096902b3fc50858eaf3b8ddadd7aa2405fc
AUTOUPD_SRC=""
for _f in "$REPO"/machines/*/sbin/nyxus-autoupdate; do
  [[ -f "$_f" && ! -L "$_f" ]] || continue
  [[ "$(sha256sum -- "$_f" | cut -d' ' -f1)" == "$AUTOUPD_NEW" ]] || continue
  [[ -z "$AUTOUPD_SRC" ]] || { printf 'refused: more than one machines/*/sbin/nyxus-autoupdate matches the pin %s\nnothing changed\n' "${AUTOUPD_NEW:0:12}" || :; exit 3; }
  AUTOUPD_SRC=${_f#"$REPO/"}
done
[[ -n "$AUTOUPD_SRC" ]] || AUTOUPD_SRC="machines/-/sbin/nyxus-autoupdate"   # no such file: refused below for --apply/--dry-run

# ── the payload: source | target | mode | sha256 of the new file | sha256 the target must have now ("absent" = new)
# OLD pins = the live owner machine 2026-12-18 = ship/main-1217 cf0b1cd7. NEW pins = work/opus-t0002, the
# supervisor as of T-0136 (a frozen fallback card is killed, not waited for) and T-0220, nyxus-recover as of T-0154.
ITEMS=(
  "$AUTOUPD_SRC|/usr/local/sbin/nyxus-autoupdate|0755|$AUTOUPD_NEW|0aa148e1cda5c01056deb84a315e1ea8ef321b2c5271763d1f7aacd755345166"
  "bin/nyxus-recover|/usr/local/bin/nyxus-recover|0755|4e24d591136adc83169c712440b4617e1dbed1962f11272934c6828e60748170|41515887a6e4c35a33d485ae1dc2b13ea43a6cdbce6cd63c6983eeec51d84f67"
  "bin/nyxus-shell-supervisor|/usr/local/bin/nyxus-shell-supervisor|0755|69e5d837c5bf8f5daafd60ae08c8c296ad86aac65980a3670dc7d4fe72fc331c|1c020e6aef9dc2d5df7b1281435e53855e9eb863b712ff0a52f6cc2b5421b49d"
  "bin/nyxus-shell-lkg|/usr/local/bin/nyxus-shell-lkg|0755|5796a517c5857bd6f2a7175499966a1619a4e7fd9d36ffbe7d403c58e4310b94|absent"
  "bin/nyxus-session-watchdog|/usr/local/bin/nyxus-session-watchdog|0755|f4bf9fbdcaf395f4637679368400508d30937b36418adc499136506afa466fa2|absent"
  "systemd/user/nyxus-session-watchdog.service|/etc/systemd/user/nyxus-session-watchdog.service|0644|bbaafb13857ef97e0ddac2aff71736c27708cdfc7ace99ef776e958bde4a7b38|absent"
)
DROPIN_BODY=$'# owner-boot-p04b-1218 --watchdog-log-only: the watchdog logs what it WOULD do (no signal, no sign-out,\n# no supervisor start). Arm it: sudo bash owner-boot-p04b-1218.sh --undo-log-only (or move this file away),\n# then: systemctl --user daemon-reload && systemctl --user restart nyxus-session-watchdog.service\n[Service]\nEnvironment=NYXUS_WD_DRY_RUN=1\n'

# SIGPIPE shield (Head #185): an output line to a dead stdout (| tee + Ctrl-C, a reader that quit) must never abort
# the script under set -e, least of all half way through a rollback or an undo (the modes also ignore SIGPIPE)
say()  { printf '%s\n' "$*" || :; }
ok()   { printf '  ok    %s\n' "$*" || :; }
warn() { printf '  WARN  %s\n' "$*" || :; }
bad()  { printf '  FAIL  %s\n' "$*" || :; }
now()  { date '+%Y-%m-%d %I:%M:%S %p %Z'; }
stamp(){ date '+%Y%m%d-%H%M%S'; }
refuse() { say "refused: $*"; say "nothing changed"; exit 3; }
sha() { sha256sum -- "$1" | cut -d' ' -f1; }
field() { local IFS='|'; local -a a; read -r -a a <<<"$1"; printf '%s' "${a[$2]}"; }
src_of() { local it; for it in "${ITEMS[@]}"; do [[ "$(field "$it" 1)" == "$1" ]] && { field "$it" 0; return 0; }; done; return 1; }
# a fresh archive DIRECTORY BASE-<stamp>.XXXXXX, made by mktemp -d (O_EXCL, 0700): never an existing path, never a
# guessable one; a directory is renamed over it (rename(2) replaces an empty directory), so same-second runs never nest
fresh_dir() { mktemp -d -- "$1-$(stamp).XXXXXX"; }
# is the drop-in the exact file this step writes? (no $(cat): byte compare, so a trailing newline counts)
dropin_is_ours() { [[ -f "$1" && ! -L "$1" ]] && cmp -s -- "$1" <(printf '%s' "$DROPIN_BODY"); }
# state of one target: new | old | absent | other:<what>
tstate() {  # dst new old
  local d="$R$1"
  if [[ -L "$d" ]]; then printf 'other:symlink'; return; fi
  if [[ ! -e "$d" ]]; then [[ "$3" == absent ]] && printf absent || printf 'other:missing'; return; fi
  if [[ ! -f "$d" ]]; then printf 'other:not-a-regular-file'; return; fi
  local h; h=$(sha "$d")
  if [[ "$h" == "$2" ]]; then printf new; elif [[ "$h" == "$3" ]]; then printf old; else printf 'other:%s' "${h:0:12}"; fi
}
syntax_ok() {  # file — bash scripts: bash -n; python: ast; units: a [Service] with ExecStart
  case "$(head -c 64 -- "$1")" in
    '#!/usr/bin/env python3'*|'#!/usr/bin/python3'*) python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$1" ;;
    '#!'*bash*|'#!/bin/sh'*) bash -n -- "$1" ;;
    *) grep -q -- '^\[Service\]' "$1" && grep -q -- '^ExecStart=' "$1" ;;
  esac
}

# ── arguments: exactly one mode; --watchdog-log-only only beside --apply or --dry-run ────────────────────────────
USAGE="usage: $0 [--dry-run [--watchdog-log-only] | --apply [--watchdog-log-only] | --undo | --undo-log-only | --help]"
MODE=dry-run; MODE_SET=0; LOGONLY=0
for a in "$@"; do
  case "$a" in
    --dry-run|--apply|--undo|--undo-log-only|-h|--help)
      if (( MODE_SET )); then say "$USAGE"; say "one mode only (got: $*)"; exit 2; fi
      MODE_SET=1
      case "$a" in --dry-run) MODE=dry-run ;; --apply) MODE=apply ;; --undo) MODE=undo ;;
                   --undo-log-only) MODE=undo-log-only ;; *) MODE=help ;; esac ;;
    --watchdog-log-only)
      if (( LOGONLY )); then say "$USAGE"; say "--watchdog-log-only given twice"; exit 2; fi
      LOGONLY=1 ;;
    *) say "$USAGE"; exit 2 ;;
  esac
done
if [[ "$MODE" == help ]]; then
  if (( LOGONLY )); then say "$USAGE"; exit 2; fi
  sed -n '2,49p' "${BASH_SOURCE[0]}"; exit 0
fi
if (( LOGONLY )) && { (( ! MODE_SET )) || [[ "$MODE" != apply && "$MODE" != dry-run ]]; }; then
  say "$USAGE"; say "--watchdog-log-only goes with --apply (or --dry-run to preview it)"; exit 2
fi
if [[ ! -f "$REPO/$AUTOUPD_SRC" ]] && [[ "$MODE" == apply || "$MODE" == dry-run ]]; then
  say "refused: no machines/*/sbin/nyxus-autoupdate in this checkout matches the pin ${AUTOUPD_NEW:0:12}"; say "nothing changed"; exit 3
fi
if [[ -z "$R" && "$MODE" != dry-run && "$(id -u)" -ne 0 ]]; then say "run --$MODE with sudo (the targets are root-owned)"; exit 2; fi

# B2: no symlink (dangling or not) and no non-directory on the way to anything this step writes, reads back or
# archives into — every target parent, the state dirs — and the state files must not be symlinks (`: >` and `>>`
# would write through one). Prints a FAIL line each; returns the number of problems.
check_dirs_no_symlinks() {
  local d n=0
  for d in "$R/usr" "$R/usr/local" "$R/usr/local/bin" "$R/usr/local/sbin" "$R/etc" "$R/etc/systemd" "$R$UNITDIR_IN_ROOT" \
           "$(dirname "$WANTS")" "$DROPIN_DIR" "$R/var" "$R/var/lib" "$R/var/lib/nyxus" "$STATE_BASE" "$STATE" \
           "$STATE/backup" "$STATE/backup/usr" "$STATE/backup/usr/local" "$STATE/backup/usr/local/bin" "$STATE/backup/usr/local/sbin" \
           "$STATE/backup/etc" "$STATE/backup/etc/systemd" "$STATE/backup/etc/systemd/user" \
           "$STATE/removed-by-undo" "$STATE/log-only-archive" "$STATE/log-only-archive/partial"; do
    if [[ -L "$d" ]]; then bad "${d#"$R"} is a symlink — refusing to write through it"; n=$((n+1))
    elif [[ -e "$d" && ! -d "$d" ]]; then bad "${d#"$R"} exists and is not a directory"; n=$((n+1)); fi
  done
  # B2 (cycle 4): the backup of every target too — a symlink there would be followed by the backup copy (clobbering
  # what it points at) and by a restore (putting a foreign file in place); a directory there would swallow the copy
  local it
  for it in "${ITEMS[@]}"; do
    d="$STATE/backup$(field "$it" 1)"
    if [[ -L "$d" ]]; then bad "${d#"$R"} is a symlink (dangling or not) — refusing to copy through it"; n=$((n+1))
    elif [[ -e "$d" && ! -f "$d" ]]; then bad "${d#"$R"} exists and is not a regular file"; n=$((n+1)); fi
  done
  for d in "$STATE/applied" "$STATE/applied-at" "$STATE/applied-complete"; do
    if [[ -L "$d" ]]; then bad "${d#"$R"} is a symlink (dangling or not) — refusing to write through it"; n=$((n+1))
    elif [[ -e "$d" && ! -f "$d" ]]; then bad "${d#"$R"} exists and is not a regular file"; n=$((n+1)); fi
  done
  return "$n"
}

# ── checks shared by --dry-run and --apply: returns the number of problems; fills PLAN with the work ────────────
PLAN=()
preflight() {
  local problems=0 it src dst mode new old st h d
  say "sources (repo: $REPO)"
  for it in "${ITEMS[@]}"; do
    src=$(field "$it" 0); new=$(field "$it" 3)
    if [[ -L "$REPO/$src" || ! -f "$REPO/$src" ]]; then bad "$src missing or not a regular file"; problems=$((problems+1)); continue; fi
    h=$(sha "$REPO/$src")
    if [[ "$h" != "$new" ]]; then bad "$src is ${h:0:12}, pinned ${new:0:12} (changed after review: re-pin)"; problems=$((problems+1)); continue; fi
    if ! syntax_ok "$REPO/$src"; then bad "$src does not parse"; problems=$((problems+1)); continue; fi
    ok "$src ${new:0:12} (pinned, parses)"
  done
  say "targets"
  for it in "${ITEMS[@]}"; do
    src=$(field "$it" 0); dst=$(field "$it" 1); mode=$(field "$it" 2); new=$(field "$it" 3); old=$(field "$it" 4)
    st=$(tstate "$dst" "$new" "$old")
    case "$st" in
      new)    if [[ "$(stat -c '%a' -- "$R$dst")" == "${mode#0}" ]]; then ok "$dst already the new version — left alone"
              else bad "$dst has the new bytes but mode $(stat -c '%a' -- "$R$dst"), not ${mode#0}"; problems=$((problems+1)); fi ;;
      old)    ok "$dst ${old:0:12} → ${new:0:12} ($(wc -l < "$R$dst") → $(wc -l < "$REPO/$src") lines): will be REPLACED (backup kept)"
              PLAN+=("$it") ;;
      absent) ok "$dst absent: will be CREATED (mode $mode)"; PLAN+=("$it") ;;
      *)      bad "$dst is ${st#other:}, expected ${old:0:12}$([[ "$old" == "$new" ]] || printf ' or %s' "${new:0:12}") — not the version this was built on"
              problems=$((problems+1)) ;;
    esac
  done
  # no symlinked directory on the way to anything this step writes (it would write somewhere else)
  check_dirs_no_symlinks || problems=$((problems+$?))
  if [[ -L "$WANTS" ]]; then
    if [[ "$(readlink -- "$WANTS")" == "$WANTS_TARGET" ]]; then ok "${WANTS#"$R"} already enabled globally"
    else bad "${WANTS#"$R"} points to $(readlink -- "$WANTS")"; problems=$((problems+1)); fi
  elif [[ -e "$WANTS" ]]; then bad "${WANTS#"$R"} exists and is not a symlink"; problems=$((problems+1))
  else ok "${WANTS#"$R"}: will be CREATED (global enable: starts at every sign-in)"; PLAN+=("wants"); fi
  if [[ "$LOGONLY" == 1 ]]; then
    if dropin_is_ours "$DROPIN" && [[ "$(stat -c '%a' -- "$DROPIN")" == 644 ]]; then ok "${DROPIN#"$R"} already there (mode 644)"
    elif dropin_is_ours "$DROPIN"; then bad "${DROPIN#"$R"} has this step's bytes but mode $(stat -c '%a' -- "$DROPIN"), not 644"; problems=$((problems+1))
    elif [[ -e "$DROPIN" || -L "$DROPIN" ]]; then bad "${DROPIN#"$R"} exists and is not the file this step writes"; problems=$((problems+1))
    else ok "${DROPIN#"$R"}: will be CREATED (watchdog log-only)"; PLAN+=("dropin"); fi
  elif [[ -e "$DROPIN" || -L "$DROPIN" ]]; then warn "${DROPIN#"$R"} exists: the watchdog stays LOG-ONLY until it is removed (--undo-log-only)"; fi
  # A copy in someone's ~/.local/bin wins over /usr/local/bin (the session's PATH puts it first): warn, never touch.
  local hb n
  for hb in "$R"/home/*/.local/bin; do
    [[ -d "$hb" ]] || continue
    for n in nyxus-shell-supervisor nyxus-shell-lkg nyxus-session-watchdog; do
      if [[ -e "$hb/$n" ]]; then warn "${hb#"$R"}/$n shadows /usr/local/bin/$n for that user (its PATH puts ~/.local/bin first); not touched — archive it by hand"; fi
    done
  done
  if [[ -e "$STATE/applied" || -L "$STATE/applied" ]]; then warn "an earlier --apply is recorded in ${STATE#"$R"} (--undo first to start over)"; fi
  return "$problems"
}

# ── --apply helpers ──────────────────────────────────────────────────────────────────────────────────────────────
# Temp files (cycle 4): made by mktemp beside the target (O_CREAT|O_EXCL, 0600, an unguessable dot-name
# .<name>.$TAG.<kind>.XXXXXX), never a predictable $$ name another process could plant first. Every temp of this
# run is remembered in TMPS; one still there after a failure is moved into the state dir (rollback/undo), not deleted.
TMPS=()
mktmp_for() { mktemp -- "$(dirname -- "$1")/.$(basename -- "$1").$TAG.$2.XXXXXX"; }   # PATH KIND → prints the temp
# copy_in SRC DST KIND: a byte-and-metadata copy of SRC (cp -a) put in place at DST by rename from a fresh temp:
# never follows or writes through whatever is at DST (a symlink is replaced, not followed)
copy_in() {
  local t; t=$(mktmp_for "$2" "$3") || return 1
  TMPS+=("$t")
  cp -aT --remove-destination -- "$1" "$t" && mv -fT -- "$t" "$2"
}
# put SRC DST MODE: atomic (temp in the same dir, then rename): a RUNNING bash script must never be rewritten in place
put() {
  local t; t=$(mktmp_for "$2" new) || return 1
  TMPS+=("$t")
  install -T -m "$3" -- "$1" "$t" && mv -fT -- "$t" "$2"
}
# put_text TEXT DST MODE: the same, from a string
put_text() {
  local t; t=$(mktmp_for "$2" new) || return 1
  TMPS+=("$t")
  printf '%s' "$1" > "$t" && chmod "$3" -- "$t" && mv -fT -- "$t" "$2"
}
# park_temps OUT: every temp of this run still lying about goes to OUT/partial (at its own path); 1 if one could not
park_temps() {
  local t rc=0
  for t in "${TMPS[@]}"; do
    [[ -e "$t" || -L "$t" ]] || continue
    if keep_under "$1/partial" "${t#"$R"}"; then ok "moved the partial ${t#"$R"} into ${1#"$R"}/partial"; else bad "could not move ${t#"$R"}"; rc=1; fi
  done
  return "$rc"
}
record() { printf '%s\t%s\n' "$1" "$2" >> "$STATE/applied"; }
# record_new_dirs IN-ROOT-DIR: every directory on the way that does not exist yet, outermost first (so the reversed
# `applied` meets the innermost first); --undo / rollback move such a directory aside only if it is empty again
record_new_dirs() {
  local d="$1" i; local -a miss=()
  while [[ "$d" != / && "$d" != . && ! -e "$R$d" ]]; do miss=("$d" "${miss[@]}"); d=$(dirname "$d"); done
  for i in "${miss[@]}"; do record "$i" created-dir || return 1; done
}
# a step of --apply failed: say which, then put everything back (exits 4, or 5 if that fails too)
fail_apply() { bad "$*"; rollback; }
# keep FILE (a target, as an in-root path) under OUT, at its own path, so two files with one name never collide
keep_under() {  # out in-root-path
  mkdir -p -- "$1$(dirname "$2")" && mv -fT -- "$R$2" "$1$2"
}
# B1: an empty directory this run made goes to OUT/empty-dirs under a FLAT name (/etc/x/y.d → %etc%x%y.d): it can
# never land inside the copy of itself that keep_under made for the files it held, and a made parent never meets
# the already-moved made child (no self-nesting, no mv INTO an existing directory)
keep_dir() {  # out in-root-dir
  mkdir -p -- "$1/empty-dirs" && mv -T -- "$R$2" "$1/empty-dirs/${2//\//%}"
}
# B3: is DIR empty? A find error is NOT "empty" (fail closed: a non-empty owner directory is never moved)
dir_empty() { local e; e=$(find -- "$1" -mindepth 1 -maxdepth 1 -print -quit) && [[ -z "$e" ]]; }
# B3: the recorded steps, read in full and checked (a read error never looks like "nothing was recorded")
APPLIED_LINES=()
read_applied() { APPLIED_LINES=(); mapfile -t APPLIED_LINES < "$STATE/applied"; }
rollback() {  # put every target back from the backup / move created files into the state dir
  # from here on nothing may abort half way: no ERR trap, and INT/TERM/HUP are IGNORED (not reset to default, which
  # would let a second Ctrl-C kill the rollback half done, and not left armed, which would start a second rollback)
  set +e; trap - ERR; trap '' INT TERM HUP PIPE
  say "rolling back"
  local rc=0 dst act b out i
  out=$(fresh_dir "$STATE/rolled-back") || { say "ROLLBACK FAILED: no archive dir ${STATE#"$R"}/rolled-back-*. Backups: ${STATE#"$R"}/backup"; exit 5; }
  if [[ -f "$STATE/applied" && ! -L "$STATE/applied" ]]; then
    if ! read_applied; then bad "could not read ${STATE#"$R"}/applied"; rc=1; APPLIED_LINES=(); fi
    for (( i=${#APPLIED_LINES[@]}-1; i>=0; i-- )); do
      IFS=$'\t' read -r dst act <<<"${APPLIED_LINES[i]}"
      case "$act" in
        replaced) b="$STATE/backup$dst"
                  # recorded but its backup never got written (or is no plain file): the target was not touched yet
                  # (the backup comes first) — and nothing that is not a plain backup is ever copied back
                  if [[ -L "$b" || ! -f "$b" ]]; then
                    if [[ -f "$R$dst" && ! -L "$R$dst" ]] && cmp -s -- "$R$dst" "$REPO/$(src_of "$dst")"; then bad "$dst is the NEW file but its backup is missing"; rc=1
                    else ok "$dst untouched (its backup was never written)"; fi
                    continue
                  fi
                  # recorded but its write failed: still the old file, nothing to put back
                  if [[ -f "$R$dst" && ! -L "$R$dst" ]] && cmp -s -- "$b" "$R$dst"; then ok "$dst unchanged"; continue; fi
                  if [[ -e "$R$dst" || -L "$R$dst" ]]; then
                    if ! { mkdir -p -- "$out$(dirname "$dst")" && cp -aT -- "$R$dst" "$out$dst"; }; then bad "could not keep a copy of the new $dst"; rc=1; fi
                  fi
                  if copy_in "$b" "$R$dst" rb; then ok "restored $dst"
                  else bad "could not restore $dst from ${b#"$R"}"; rc=1; fi ;;
        created)  if [[ -e "$R$dst" || -L "$R$dst" ]]; then
                    if keep_under "$out" "$dst"; then ok "moved new $dst into ${out#"$R"}"; else bad "could not move $dst"; rc=1; fi
                  fi ;;
        created-dir)
                  # only a directory THIS run made, and only once it is empty again
                  if [[ -d "$R$dst" && ! -L "$R$dst" ]] && dir_empty "$R$dst"; then
                    if keep_dir "$out" "$dst"; then ok "moved the new empty directory $dst into ${out#"$R"}/empty-dirs"; else bad "could not move $dst"; rc=1; fi
                  fi ;;
        *)        bad "unknown entry in ${STATE#"$R"}/applied: ${APPLIED_LINES[i]}"; rc=1 ;;
      esac
    done
  fi
  # a temp file of this run that never got renamed: keep it out of the way (in the state dir, not deleted)
  park_temps "$out" || rc=1
  if (( rc )); then
    say "ROLLBACK INCOMPLETE. Backups: ${STATE#"$R"}/backup — copy each file back by hand (cp -a), then: sudo bash $0 --dry-run"
    exit 5
  fi
  if [[ -f "$STATE/applied" ]] && ! mv -fT -- "$STATE/applied" "$out/applied.rolled-back"; then
    say "rolled back every file, but could not move ${STATE#"$R"}/applied aside: move it by hand before running --apply again"
    exit 5
  fi
  if [[ -f "$STATE/applied-complete" ]] && ! mv -fT -- "$STATE/applied-complete" "$out/applied-complete.rolled-back"; then
    say "rolled back every file, but could not move ${STATE#"$R"}/applied-complete aside: move it by hand before running --apply again"
    exit 5
  fi
  say "rolled back: every target is as it was. Nothing else changed."
  exit 4
}

# An --apply that was cut off (kill -9, power loss) leaves `applied` without `applied-complete`. --apply would say
# "--undo first" and --undo "changed after --apply" (a recorded target that was never written): a loop. Say the way
# out instead, change nothing. Every backup and every target write is atomic (mktemp + rename), so a backup that
# exists is whole, and each target is either the old file or the new one.
cut_off_refuse() {
  local line dst act b n=0
  say "${STATE#"$R"} records an --apply that did not finish (no applied-complete): it was cut off (kill -9 or power loss)."
  say "Nothing is changed automatically. To put the machine back as it was, run these as root, in this order"
  say "(newest record first; each backup is a whole file):"
  if [[ -f "$STATE/applied" && ! -L "$STATE/applied" ]] && read_applied; then
    local i
    for (( i=${#APPLIED_LINES[@]}-1; i>=0; i-- )); do
      IFS=$'\t' read -r dst act <<<"${APPLIED_LINES[i]}"
      case "$act" in
        replaced) b="$STATE/backup$dst"
                  if [[ -f "$b" && ! -L "$b" ]]; then say "  sudo cp -a -- ${b#"$R"} $dst"; n=$((n+1))
                  else say "  # $dst: no backup was written, so it was never replaced — leave it"; fi ;;
        created)  if [[ -e "$R$dst" || -L "$R$dst" ]]; then say "  sudo mv -T -- $dst $dst.p04b-cut-off"; n=$((n+1)); fi ;;
        created-dir) ;;
        *)        say "  # unknown record (look by hand): ${APPLIED_LINES[i]}" ;;
      esac
    done
  fi
  (( n )) || say "  (nothing to put back: the cut came before the first file was written)"
  say "then keep the record (nothing is deleted):  sudo mv -T -- ${STATE#"$R"} ${STATE#"$R"}.cut-off"
  say "and check:  sudo bash $0 --dry-run"
  refuse "an --apply was cut off: put back by hand as above, then move ${STATE#"$R"} aside"
}
# (only a plain `applied` file: a symlink or other type there is refused by the pre-flight checks, by name)
cut_off() { [[ -f "$STATE/applied" && ! -L "$STATE/applied" && ! -e "$STATE/applied-complete" && ! -L "$STATE/applied-complete" ]]; }

do_apply() {
  trap '' PIPE     # a dead stdout must never end --apply before its rollback
  say "P0-4b owner step — apply — $(now)"
  if cut_off; then cut_off_refuse; fi
  if ! preflight; then refuse "fix the FAIL lines above first"; fi
  if [[ -e "$STATE/applied" ]] && (( ${#PLAN[@]} > 0 )); then refuse "an earlier --apply is recorded and targets differ from it: --undo first"; fi
  if (( ${#PLAN[@]} == 0 )); then say "nothing to do: every target is already the new version"; exit 0; fi
  # a completion record with no `applied` beside it belongs to nothing: never let it vouch for the run that starts now
  if [[ -e "$STATE/applied-complete" && ! -e "$STATE/applied" ]]; then refuse "${STATE#"$R"}/applied-complete is there without an applied record: look at ${STATE#"$R"} by hand"; fi
  mkdir -p -- "$STATE/backup" || refuse "could not create ${STATE#"$R"}/backup"
  : > "$STATE/applied" || refuse "could not write ${STATE#"$R"}/applied"
  # From here on every failure rolls back: each step is checked by hand (|| fail_apply), and the ERR trap (with
  # errtrace, so it reaches into functions) catches anything that slips through — under `set -e` alone a failed
  # command would exit WITHOUT the rollback.
  set -E
  # (errtrace also hands the trap to $(…) subshells: there it must do nothing — the failure comes back to this shell
  # as the substitution's status, and the rollback runs here, once)
  trap '(( BASH_SUBSHELL == 0 )) && fail_apply "unexpected failure (line $LINENO)"' ERR
  trap 'trap "" INT TERM HUP PIPE; say "interrupted"; rollback' INT TERM HUP
  local ts; ts=$(now) || fail_apply "could not read the clock"
  printf '%s\n' "$ts" > "$STATE/applied-at" || fail_apply "could not write ${STATE#"$R"}/applied-at"
  # A target is recorded in `applied` right BEFORE it is written, so a half-done step is rolled back too.
  local it src dst mode d
  for it in "${PLAN[@]}"; do
    case "$it" in
      wants)  d="$(dirname "$WANTS")"
              record_new_dirs "${d#"$R"}" || fail_apply "could not record ${d#"$R"}"
              record "${WANTS#"$R"}" created || fail_apply "could not record ${WANTS#"$R"}"
              { mkdir -p -- "$d" && ln -s -- "$WANTS_TARGET" "$WANTS"; } || fail_apply "could not create ${WANTS#"$R"}"
              ok "enabled globally: ${WANTS#"$R"}" ;;
      dropin) record_new_dirs "${DROPIN_DIR#"$R"}" || fail_apply "could not record ${DROPIN_DIR#"$R"}"
              record "${DROPIN#"$R"}" created || fail_apply "could not record ${DROPIN#"$R"}"
              { mkdir -p -- "$DROPIN_DIR" && put_text "$DROPIN_BODY" "$DROPIN" 0644; } || fail_apply "could not write ${DROPIN#"$R"}"
              ok "watchdog set to log-only: ${DROPIN#"$R"}" ;;
      *)      src=$(field "$it" 0); dst=$(field "$it" 1); mode=$(field "$it" 2)
              if [[ -e "$R$dst" ]]; then
                { mkdir -p -- "$STATE/backup$(dirname "$dst")" && copy_in "$R$dst" "$STATE/backup$dst" bk; } || fail_apply "could not back up $dst"
                record "$dst" replaced || fail_apply "could not record $dst"
                put "$REPO/$src" "$R$dst" "$mode" || fail_apply "could not install $dst"
                ok "replaced $dst"
              else
                d="$(dirname "$dst")"
                record_new_dirs "$d" || fail_apply "could not record $d"
                record "$dst" created || fail_apply "could not record $dst"
                { mkdir -p -- "$R$d" && put "$REPO/$src" "$R$dst" "$mode"; } || fail_apply "could not install $dst"
                ok "created $dst"
              fi ;;
    esac
  done
  say "verify"
  local fails=0 new m
  for it in "${ITEMS[@]}"; do
    dst=$(field "$it" 1); new=$(field "$it" 3); mode=$(field "$it" 2)
    if [[ -L "$R$dst" || ! -f "$R$dst" ]]; then bad "$dst is not a regular file"; fails=$((fails+1)); continue; fi
    if [[ "$(sha "$R$dst" || true)" != "$new" ]]; then bad "$dst hash ≠ pinned ${new:0:12}"; fails=$((fails+1)); continue; fi
    m=$(stat -c '%a' -- "$R$dst" || true)
    if [[ "$m" != "${mode#0}" ]]; then bad "$dst mode $m ≠ ${mode#0}"; fails=$((fails+1)); continue; fi
    if ! syntax_ok "$R$dst"; then bad "$dst does not parse"; fails=$((fails+1)); continue; fi
    ok "$dst ${new:0:12} mode ${mode#0}"
  done
  if [[ -L "$WANTS" && "$(readlink -- "$WANTS")" == "$WANTS_TARGET" ]]; then ok "${WANTS#"$R"} → $WANTS_TARGET"; else bad "global enable link wrong"; fails=$((fails+1)); fi
  if [[ "$LOGONLY" == 1 ]]; then
    m=""; if [[ -f "$DROPIN" && ! -L "$DROPIN" ]]; then m=$(stat -c '%a' -- "$DROPIN" || true); fi
    if dropin_is_ours "$DROPIN" && [[ "$m" == 644 ]]; then ok "${DROPIN#"$R"} log-only, mode 644"
    else bad "${DROPIN#"$R"} is not the log-only drop-in with mode 644 (mode ${m:-none})"; fails=$((fails+1)); fi
  fi
  if (( fails )); then rollback; fi
  # the LAST write: only a finished, verified --apply has it (a cut-off one is told apart by its absence)
  printf 'complete %s\n' "$(now)" > "$STATE/applied-complete" || fail_apply "could not write ${STATE#"$R"}/applied-complete"
  trap - ERR INT TERM HUP
  set +E
  say ""
  say "done — $(now). Backups: ${STATE#"$R"}/backup   Undo: sudo bash $0 --undo"
  say "  · the new shell supervisor (last-known-good shell) runs from the NEXT sign-in; the running one is untouched"
  say "  · the watchdog starts at the next sign-in$([[ "$LOGONLY" == 1 ]] && printf ' in LOG-ONLY mode'). To start it now, as yourself (not root):"
  say "      systemctl --user daemon-reload && systemctl --user start $UNIT"
  say "    log: ~/.cache/nyxus/session-watchdog.log, journalctl --user -u $UNIT"
  say "  · the next nightly autoupdate checks NVIDIA DKMS for every installed kernel"
}

do_undo() {
  trap '' PIPE     # a dead stdout must never stop --undo half way
  say "P0-4b owner step — undo — $(now)"
  check_dirs_no_symlinks || refuse "a symlink / non-directory where this step reads or writes (FAIL lines above)"
  if cut_off; then cut_off_refuse; fi
  [[ -f "$STATE/applied" && ! -L "$STATE/applied" ]] || refuse "no --apply recorded in ${STATE#"$R"}"
  read_applied || refuse "could not read ${STATE#"$R"}/applied"
  (( ${#APPLIED_LINES[@]} > 0 )) || refuse "${STATE#"$R"}/applied is empty: nothing recorded to undo (look at the dir by hand)"
  local dst act new it changed=0 out i line
  # everything --apply wrote must still be exactly what it wrote
  for line in "${APPLIED_LINES[@]}"; do
    IFS=$'\t' read -r dst act <<<"$line"
    case "$act" in replaced|created|created-dir) ;; *) bad "unknown entry in ${STATE#"$R"}/applied: $line"; changed=1; continue ;; esac
    [[ "$act" == created-dir ]] && continue
    if [[ "$dst" == "${WANTS#"$R"}" ]]; then
      if [[ ! -L "$R$dst" || "$(readlink -- "$R$dst")" != "$WANTS_TARGET" ]]; then bad "$dst changed after --apply"; changed=1; fi; continue
    fi
    if [[ "$dst" == "${DROPIN#"$R"}" ]]; then
      dropin_is_ours "$R$dst" || { bad "$dst changed after --apply"; changed=1; }; continue
    fi
    new=""
    for it in "${ITEMS[@]}"; do [[ "$(field "$it" 1)" == "$dst" ]] && new=$(field "$it" 3); done
    if [[ -z "$new" || -L "$R$dst" || ! -f "$R$dst" || "$(sha "$R$dst")" != "$new" ]]; then bad "$dst changed after --apply (not ${new:0:12})"; changed=1; fi
    if [[ "$act" == replaced ]] && [[ -L "$STATE/backup$dst" || ! -f "$STATE/backup$dst" ]]; then bad "backup of $dst missing or not a regular file"; changed=1; fi
  done
  (( changed == 0 )) || refuse "a file changed after --apply; the backups in ${STATE#"$R"}/backup are kept for a hand merge"
  out="$STATE/removed-by-undo"
  [[ -e "$out" || -L "$out" ]] && refuse "${out#"$R"} already exists (an earlier --undo stopped half way): look at it, archive it by hand"
  # from here on, an interrupt must not stop the undo half way: INT/TERM/HUP are ignored BEFORE the first write,
  # and no failure ends it early (set +e): every remaining item is still put back, then exit 5 names what failed
  trap '' INT TERM HUP PIPE
  set +e
  mkdir -p -- "$out" || refuse "could not create ${out#"$R"}"
  local rc=0
  for (( i=${#APPLIED_LINES[@]}-1; i>=0; i-- )); do
    IFS=$'\t' read -r dst act <<<"${APPLIED_LINES[i]}"
    case "$act" in
      replaced) if { mkdir -p -- "$out$(dirname "$dst")" && cp -aT -- "$R$dst" "$out$dst" \
                     && copy_in "$STATE/backup$dst" "$R$dst" undo; }
                then ok "restored $dst"
                else bad "could not restore $dst from ${STATE#"$R"}/backup$dst"; rc=1
                fi ;;
      created)  if keep_under "$out" "$dst"; then ok "moved $dst (new in this step) into ${out#"$R"}"; else bad "could not move $dst"; rc=1; fi ;;
      created-dir)
                if [[ -d "$R$dst" && ! -L "$R$dst" ]] && dir_empty "$R$dst"; then
                  if keep_dir "$out" "$dst"; then ok "moved the now-empty $dst (made by --apply) into ${out#"$R"}/empty-dirs"; else bad "could not move $dst"; rc=1; fi
                fi ;;
    esac
  done
  park_temps "$out" || rc=1
  if (( rc )); then say "UNDO INCOMPLETE (FAIL lines above). Nothing was deleted: backups in ${STATE#"$R"}/backup"; exit 5; fi
  local arch; arch=$(fresh_dir "$STATE.undone") || { say "undone, but no archive dir for ${STATE#"$R"}: rename it by hand"; exit 5; }
  mv -T -- "$STATE" "$arch" || { say "undone, but could not archive ${STATE#"$R"}: rename it by hand"; exit 5; }
  say "done — $(now). Everything this step replaced is back; what it added is in ${arch#"$R"}/removed-by-undo."
  say "  as yourself: systemctl --user stop $UNIT; systemctl --user daemon-reload   (a running watchdog keeps running until then)"
  say "  the supervisor that is running now is unaffected; the restored one runs from the next sign-in"
}

do_undo_log_only() {
  trap '' PIPE
  say "P0-4b owner step — arm the watchdog (leave log-only) — $(now)"
  check_dirs_no_symlinks || refuse "a symlink / non-directory where this step reads or writes (FAIL lines above)"
  [[ -L "$DROPIN" ]] && refuse "${DROPIN#"$R"} is a symlink, not the file this step wrote"
  [[ -e "$DROPIN" ]] || refuse "${DROPIN#"$R"} is not there: the watchdog is already armed"
  dropin_is_ours "$DROPIN" || refuse "${DROPIN#"$R"} is not the file this step wrote"
  # cycle 4: signals are ignored BEFORE the first file is made, and no failure below may end it with a raw exit 1:
  # every path ends in refuse (3, nothing changed: the new list is parked) or exit 5 (named), never half way
  trap '' INT TERM HUP
  set +e
  local arch t="" g
  # refuse_parked MSG: nothing was moved yet — park the new list (if any) in log-only-archive/partial, then refuse
  refuse_parked() {
    if [[ -n "$t" && ( -e "$t" || -L "$t" ) ]]; then
      keep_under "$STATE/log-only-archive/partial" "${t#"$R"}" || bad "could not move ${t#"$R"} aside: move it by hand"
    fi
    refuse "$1"
  }
  if [[ -f "$STATE/applied" ]]; then
    # the drop-in leaves `applied`; a directory --apply made for it stays recorded (--undo moves it once empty).
    # Write the new list to a fresh mktemp FIRST (nothing moved yet if that fails), and check it.
    t=$(mktemp -- "$STATE/.applied.$TAG.XXXXXX") || refuse "could not make a temp file in ${STATE#"$R"}"
    D="${DROPIN#"$R"}" awk -F'\t' '$1 != ENVIRON["D"]' "$STATE/applied" > "$t" || refuse_parked "could not write ${t#"$R"}"
    grep -qF -- "${DROPIN#"$R"}" "$t"; g=$?
    case "$g" in
      1) ;;                                                      # not listed any more: good
      0) refuse_parked "could not take the drop-in out of ${STATE#"$R"}/applied" ;;
      *) refuse_parked "could not read back ${t#"$R"} (grep exit $g)" ;;
    esac
  fi
  mkdir -p -- "$STATE/log-only-archive" || refuse_parked "could not create ${STATE#"$R"}/log-only-archive"
  arch=$(mktemp -- "$STATE/log-only-archive/50-log-only.conf-$(stamp).XXXXXX") || refuse_parked "could not make an archive name in ${STATE#"$R"}/log-only-archive"
  if ! mv -fT -- "$DROPIN" "$arch"; then
    refuse_parked "could not move ${DROPIN#"$R"} aside (an empty ${arch#"$R"} is left)"
  fi
  if [[ -n "$t" ]] && ! mv -fT -- "$t" "$STATE/applied"; then
    bad "the drop-in IS archived (${arch#"$R"}), but ${STATE#"$R"}/applied still lists it"
    say "fix by hand: sudo mv ${t#"$R"} ${STATE#"$R"}/applied"
    exit 5
  fi
  ok "watchdog armed (drop-in archived as ${arch#"$R"})"
  say "  as yourself: systemctl --user daemon-reload && systemctl --user restart $UNIT"
}

case "$MODE" in
  dry-run)
    say "P0-4b owner step — dry run (read-only) — $(now)"
    if preflight; then
      say ""
      if (( ${#PLAN[@]} == 0 )); then say "dry run OK: nothing to do (already applied)"; else say "dry run OK: ${#PLAN[@]} change(s) above. Apply: sudo bash $0 --apply$([[ "$LOGONLY" == 1 ]] && printf ' --watchdog-log-only')"; fi
      exit 0
    fi
    say ""; say "dry run: --apply would be REFUSED (FAIL lines above)"; exit 3 ;;
  apply) do_apply ;;
  undo) do_undo ;;
  undo-log-only) do_undo_log_only ;;
esac
