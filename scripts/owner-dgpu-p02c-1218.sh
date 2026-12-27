#!/usr/bin/env bash
# owner-dgpu-p02c-1218.sh — P0-2c owner step (Q-031 / S04-06): let the NVIDIA RTX 5050 power itself off.
#
# OWNER RUNS THIS BY HAND (Rule 7). No agent runs --apply/--undo; builders only run --dry-run and the test.
#
#   owner-dgpu-p02c-1218.sh --dry-run        (default) read-only: the machine, the plan, every pre-check
#   sudo bash owner-dgpu-p02c-1218.sh --apply
#   sudo bash owner-dgpu-p02c-1218.sh --undo
#
# What --apply installs (three NEW files; nothing existing is replaced, nothing is deleted):
#   /usr/local/bin/nyxus-igpu-env        the live /usr/local/bin/nyxus-desktop already looks for it beside itself and,
#                                        finding none, draws the desktop layer on the NVIDIA card. With it, the desktop
#                                        layer draws on the AMD chip; apps started from it still get the NVIDIA card
#                                        (the live launcher already restores their environment: checked below).
#                                        Takes effect when the desktop layer next starts (next login).
#   /usr/local/bin/nyxus-dgpu-doctor     read-only report of what holds the card awake (never wakes it).
#   /etc/modprobe.d/nvidia-s0ix.conf     NVreg_EnableS0ixPowerManagement=1: on this s2idle-only laptop the card powers
#                                        off fully while the machine sleeps. Read when the nvidia module next loads:
#                                        after a RESTART. Then run the S04-09 sleep test (q031-dgpu-power/README.md).
# It checks first that the S0ix option can coexist with what is already set: NVreg_PreserveVideoMemoryAllocations=1
# (required by S0ix), NVreg_DynamicPowerManagement=0x02 (RTD3, already on), nvidia-suspend/resume enabled, no other
# file setting S0ix, and nvidia NOT loaded from the initramfs (then the option would need mkinitcpio -P, which this
# step does not run: it refuses instead).
#
# It never: runs nvidia-smi (that wakes the card), loads/unloads a module, restarts anything, or touches what holds
# the card that is not Nyxus — a personal program that keeps ~3.4 GiB of VRAM and the card awake is OFF-LIMITS:
# while it runs, the card stays on by design. nyxus-dgpu-doctor names every holder.
# The polkit agent drop-in (q031 step user-polkit) is a USER file: checked and reported here, not installed.
#
# --undo moves the three files (only if unchanged since --apply) into the state dir; restart afterwards for the
# modprobe option to go. If --apply fails half way, the files it created are moved aside again → exit 4.
# Exit codes: 0 done / dry-run OK, 2 usage (exactly one non-empty mode), 3 refused (nothing changed), 4 failed + put
# back, 5 needs a hand step. INT/TERM/HUP during --apply go through the put-back; the put-back and --undo themselves
# cannot be interrupted half way.
#
# Test hook (tests/test-owner-dgpu-p02c.sh): NYXUS_OS_ROOT=<fake root> prefixes every path; NYXUS_P02C_USER_HOME
# (fake root only) is the home whose polkit drop-in is checked.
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
TAG="p02c-1218"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE="$R/var/lib/nyxus/owner-steps/$TAG"
# the q031 owner-step package (found by its step id under machines/*/owner-steps; exactly one)
Q031=""
for _d in "$REPO"/machines/*/owner-steps/q031-dgpu-power; do
  [[ -d "$_d" ]] || continue
  [[ -z "$Q031" ]] || { printf 'refused: more than one q031-dgpu-power package in this checkout\nnothing changed\n'; exit 3; }
  Q031=${_d#"$REPO/"}
done
[[ -n "$Q031" ]] || { printf 'refused: no machines/*/owner-steps/q031-dgpu-power package in this checkout\nnothing changed\n'; exit 3; }
DESKTOP="$R/usr/local/bin/nyxus-desktop"
DESKTOP_PY="$R/opt/nyxus/desktop/nyxus_desktop.py"
POLKIT_SHA="96e2d2664ab42456de0f126eedc52312f072774637926b49cfc44d4e3e3e832d"

# source | target | mode | sha256 new | sha256 the target must have now ("absent" = new)
ITEMS=(
  "bin/nyxus-igpu-env|/usr/local/bin/nyxus-igpu-env|0755|5148dbe81a968b6efbf71e0bc4388e89c3a0de08b8497e30ba530a74ec5f6515|absent"
  "bin/nyxus-dgpu-doctor|/usr/local/bin/nyxus-dgpu-doctor|0755|aa2d9d5afd535e4d4bb0ea0f209fc5e7fd0c789c73525264f8f7842396cb3795|absent"
  "$Q031/files/nvidia-s0ix.conf|/etc/modprobe.d/nvidia-s0ix.conf|0644|2370912060aa102ff690581b47eced2fbd21c3d2d5ebcff04e873da74796d135|absent"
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
# a fresh archive path: BASE-<stamp>.<pid>[.n] that does not exist (same-second runs never nest)
fresh() { local p c n=1; p="$1-$(stamp).$$"; c="$p"; while [[ -e "$c" || -L "$c" ]]; do n=$((n+1)); c="$p.$n"; done; printf '%s' "$c"; }
USAGE="usage: $0 --dry-run | --apply | --undo | --help   (exactly one)"

if (( $# > 1 )); then say "$USAGE"; say "one mode only (got: $*)"; exit 2; fi
if (( $# == 1 )) && [[ -z "$1" ]]; then say "$USAGE"; say "an empty argument is not a mode"; exit 2; fi
MODE="${1:---dry-run}"
case "$MODE" in --dry-run|--apply|--undo) ;; -h|--help) sed -n '2,40p' "${BASH_SOURCE[0]}"; exit 0 ;;
  *) say "$USAGE"; exit 2 ;; esac
if [[ -n "$R" ]]; then
  USER_HOME="${NYXUS_P02C_USER_HOME:-}"
else
  [[ -z "${NYXUS_P02C_USER_HOME+set}" ]] || refuse "NYXUS_P02C_USER_HOME is set: it is for the test seam (NYXUS_OS_ROOT) only — unset it"
  if [[ "$MODE" != --dry-run && "$EUID" -ne 0 ]]; then say "run $MODE with sudo"; exit 2; fi
  USER_HOME=""
  if [[ "$EUID" -ne 0 ]]; then USER_HOME="${HOME:-}"
  elif [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != root ]]; then USER_HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6) || USER_HOME=""; fi
fi

# ── checks (read-only) ──────────────────────────────────────────────────────────────────────────────────────────
tstate() {  # dst new old -> new | absent | other:<why>
  local d="$R$1" h
  if [[ -L "$d" ]]; then printf 'other:symlink'; return; fi
  if [[ ! -e "$d" ]]; then [[ "$3" == absent ]] && printf absent || printf 'other:missing'; return; fi
  if [[ ! -f "$d" ]]; then printf 'other:not-a-regular-file'; return; fi
  h=$(sha "$d") || { printf 'other:unreadable'; return; }
  if [[ "$h" == "$2" ]]; then printf new; else printf 'other:%s' "${h:0:12}"; fi
}
plain() {  # path: no symlink, a regular file if present
  if [[ -L "$1" ]]; then bad "${1#"$R"} is a symlink — refusing to read or write through it"; return 1; fi
  if [[ -e "$1" && ! -f "$1" ]]; then bad "${1#"$R"} is not a regular file"; return 1; fi
  return 0
}
plain_dir() {  # path: no symlink, a directory if present
  if [[ -L "$1" ]]; then bad "${1#"$R"} is a symlink — refusing to read or write through it"; return 1; fi
  if [[ -e "$1" && ! -d "$1" ]]; then bad "${1#"$R"} is not a directory"; return 1; fi
  return 0
}
# every directory on the way to a target or the state, and the state's own files: no symlink anywhere
no_links() {
  local d n=0
  for d in "$R/usr" "$R/usr/local" "$R/usr/local/bin" "$R/etc" "$R/etc/modprobe.d" "$R/var" "$R/var/lib" "$R/var/lib/nyxus" \
           "$R/var/lib/nyxus/owner-steps" "$STATE" "$STATE/removed-by-undo" "$STATE/removed-by-undo/usr" \
           "$STATE/removed-by-undo/usr/local" "$STATE/removed-by-undo/usr/local/bin" "$STATE/removed-by-undo/etc" \
           "$STATE/removed-by-undo/etc/modprobe.d"; do
    plain_dir "$d" || n=$((n+1))
  done
  for d in "$STATE/applied" "$STATE/installed"; do plain "$d" || n=$((n+1)); done
  return "$n"
}
# `options nvidia …` words across modprobe.d (both dirs), except the file this step installs
nv_opts() {
  local f
  for f in "$R"/etc/modprobe.d/*.conf "$R"/usr/lib/modprobe.d/*.conf; do
    [[ -f "$f" && "$f" != "$R/etc/modprobe.d/nvidia-s0ix.conf" ]] || continue
    if [[ ! -r "$f" ]]; then printf 'UNREADABLE:%s\n' "${f#"$R"}"; continue; fi
    awk -v F="${f#"$R"}" '$1 == "options" && $2 == "nvidia" { for (i = 3; i <= NF; i++) { if ($i ~ /^#/) break; print F " " $i } }' "$f"
  done
}
# the MODULES the initramfs is built with: the last MODULES= of mkinitcpio.conf, then mkinitcpio.conf.d/*.conf in order
initramfs_modules() {
  local f line
  for f in "$R/etc/mkinitcpio.conf" "$R"/etc/mkinitcpio.conf.d/*.conf; do
    [[ -f "$f" && -r "$f" ]] || continue
    line=$( { grep -E '^[[:space:]]*MODULES=' "$f" || true; } | tail -n 1)
    # an empty MODULES=() is an assignment too: it clears what came before
    [[ -n "$line" ]] && printf 'M:%s\n' "$(sed -E 's/^[[:space:]]*MODULES=\(([^)]*)\).*/\1/' <<<"$line")"
  done | tail -n 1 | sed 's/^M://'
}
enabled_unit() { compgen -G "$R/etc/systemd/system/*.wants/$1" > /dev/null; }

PLAN=()
preflight() {
  local p=0 it src dst new old st h opts mods line
  say "== PRE-FLIGHT ($(now))"
  for it in "${ITEMS[@]}"; do
    src=$(field "$it" 0); dst=$(field "$it" 1); new=$(field "$it" 3); old=$(field "$it" 4)
    if [[ -L "$REPO/$src" || ! -f "$REPO/$src" ]]; then bad "$src missing or not a regular file"; p=$((p+1)); continue; fi
    h=$(sha "$REPO/$src")
    if [[ "$h" != "$new" ]]; then bad "$src is ${h:0:12}, pinned ${new:0:12} (changed after review: re-pin)"; p=$((p+1)); continue; fi
    st=$(tstate "$dst" "$new" "$old")
    case "$st" in
      new)    ok "$dst already this version" ;;
      absent) ok "$dst: will be CREATED"; PLAN+=("$it") ;;
      *)      bad "$dst is ${st#other:}, not absent (this step only creates files: merge by hand)"; p=$((p+1)) ;;
    esac
  done
  no_links || p=$((p+$?))
  # the desktop layer: the live supervisor looks for nyxus-igpu-env beside itself, and its launcher gives apps back
  # the NVIDIA card (without that, a game started from a desktop icon would be kept off the NVIDIA card)
  if [[ -L "$DESKTOP" || ! -f "$DESKTOP" || ! -r "$DESKTOP" ]]; then bad "/usr/local/bin/nyxus-desktop missing or unreadable"; p=$((p+1))
  elif grep -q 'nyxus-igpu-env"$' "$DESKTOP" || grep -q '/nyxus-igpu-env"' "$DESKTOP"; then ok "/usr/local/bin/nyxus-desktop picks up nyxus-igpu-env beside itself"
  else bad "/usr/local/bin/nyxus-desktop does not use nyxus-igpu-env (a different version: q031 step user-desktop first)"; p=$((p+1)); fi
  if [[ -L "$DESKTOP_PY" || ! -f "$DESKTOP_PY" || ! -r "$DESKTOP_PY" ]]; then bad "/opt/nyxus/desktop/nyxus_desktop.py missing or unreadable"; p=$((p+1))
  elif grep -q '^def _child_env' "$DESKTOP_PY" && grep -q 'NYXUS_IGPU_ORIG_EGL' "$DESKTOP_PY"; then ok "the desktop launcher gives apps the NVIDIA card back (_child_env)"
  else bad "nyxus_desktop.py lacks _child_env: apps started from the desktop would lose the NVIDIA card (q031 step user-desktop first)"; p=$((p+1)); fi
  # modprobe coexistence
  opts=$(nv_opts)
  if grep -q '^UNREADABLE:' <<<"$opts"; then bad "cannot read $(grep '^UNREADABLE:' <<<"$opts" | cut -d: -f2- | tr '\n' ' ')"; p=$((p+1)); fi
  if grep -qE ' NVreg_PreserveVideoMemoryAllocations=1$' <<<"$opts"; then ok "NVreg_PreserveVideoMemoryAllocations=1 is set (S0ix needs it)"
  else bad "NVreg_PreserveVideoMemoryAllocations=1 is not set: S0ix without it loses video memory over sleep"; p=$((p+1)); fi
  if grep -qE ' NVreg_DynamicPowerManagement=(0x0?2|2)$' <<<"$opts"; then ok "NVreg_DynamicPowerManagement=0x02 (RTD3) is set"
  else warn "NVreg_DynamicPowerManagement=0x02 is not set: the card cannot power off while the machine is awake"; fi
  line=$(grep -E ' NVreg_(EnableS0ixPowerManagement|S0ixPowerManagementVideoMemoryThreshold)=' <<<"$opts" || true)
  if [[ -n "$line" ]]; then bad "already set elsewhere: $(tr '\n' ' ' <<<"$line")(merge by hand)"; p=$((p+1)); else ok "no other file sets the S0ix option"; fi
  for h in nvidia-suspend.service nvidia-resume.service; do
    if enabled_unit "$h"; then ok "$h is enabled"; else bad "$h is not enabled (S0ix needs it)"; p=$((p+1)); fi
  done
  mods=$(initramfs_modules)
  if [[ " $mods " == *" nvidia "* ]]; then bad "nvidia is loaded from the initramfs (MODULES=($mods)): the option would need mkinitcpio -P, not run here"; p=$((p+1))
  else ok "nvidia is loaded from the root filesystem (initramfs MODULES=(${mods})): the option is read at the next restart"; fi
  if [[ -r "$R/sys/power/mem_sleep" ]] && grep -q 's2idle' "$R/sys/power/mem_sleep"; then ok "sleep is s2idle ($(cat "$R/sys/power/mem_sleep")): S0ix is the one that applies"
  else warn "/sys/power/mem_sleep does not offer s2idle: the S0ix option will have no effect"; fi
  # the user part (not installed here)
  if [[ -z "$USER_HOME" ]]; then say "        polkit agent drop-in: run with sudo from your own account to check it"
  elif [[ -f "$USER_HOME/.config/systemd/user/hyprpolkitagent.service.d/nyxus-igpu.conf" ]] \
       && [[ "$(sha "$USER_HOME/.config/systemd/user/hyprpolkitagent.service.d/nyxus-igpu.conf")" == "$POLKIT_SHA" ]]; then
    ok "the polkit agent drop-in (user) is in place: it keeps the agent off the NVIDIA card"
  else warn "the polkit agent drop-in is not in place: as yourself run $Q031/install.sh --apply user-polkit"; fi
  say "        (this step never runs nvidia-smi or touches what else holds the card; nyxus-dgpu-doctor names every holder)"
  return "$p"
}

# ── apply ───────────────────────────────────────────────────────────────────────────────────────────────────────
TMPS=()
put() {  # src dst mode — same-dir mktemp (0600, O_EXCL) + install -T + rename -T
  local tmp
  tmp=$(mktemp "$(dirname "$2")/.$(basename "$2").$TAG.XXXXXX") || return 1
  TMPS+=("$tmp")
  install -T -m "$3" -- "$1" "$tmp" || return 1
  mv -fT -- "$tmp" "$2"
}
clean_tmps() { local t; for t in "${TMPS[@]}"; do [[ -f "$t" && ! -L "$t" ]] && rm -f -- "$t"; done; return 0; }
record() { printf '%s\t%s\n' "$1" "$2" >> "$STATE/applied"; }
# move every file this run created aside again, newest first, read in full (a read error is a failure)
put_back_all() {
  set +e; trap '' INT TERM HUP PIPE
  local rc=0 dst act out i
  local -a lines=()
  clean_tmps
  [[ -f "$STATE/applied" && ! -L "$STATE/applied" && -r "$STATE/applied" ]] || { bad "${STATE#"$R"}/applied missing or unreadable"; return 1; }
  mapfile -t lines < "$STATE/applied" || { bad "could not read ${STATE#"$R"}/applied"; return 1; }
  out=$(fresh "$STATE/rolled-back")
  mkdir -p -- "$out" || { bad "cannot create ${out#"$R"}"; return 1; }
  for (( i=${#lines[@]}-1; i>=0; i-- )); do
    IFS=$'\t' read -r dst act <<<"${lines[i]}"
    case "$act" in
      created) if [[ -e "$R$dst" || -L "$R$dst" ]]; then
                 if mkdir -p -- "$out$(dirname "$dst")" && mv -fT -- "$R$dst" "$out$dst"; then ok "moved new $dst aside"
                 else bad "could not move $dst"; rc=1; fi
               fi ;;
      *)       bad "unknown line in ${STATE#"$R"}/applied: '${lines[i]}'"; rc=1 ;;
    esac
  done
  return $rc
}
fail_apply() {
  set +e; trap - ERR; trap '' INT TERM HUP PIPE
  local arch
  bad "$*"
  say ""; say "== PUTTING BACK ($(now))"
  if put_back_all; then
    arch=$(fresh "$STATE.failed")
    if mv -T -- "$STATE" "$arch"; then say "put back: every file this run created is moved aside (in ${arch#"$R"})"; exit 4; fi
    say "put back, but could not archive ${STATE#"$R"}: rename it by hand before running --apply again"; exit 5
  fi
  say "PUT-BACK INCOMPLETE: move the files listed in ${STATE#"$R"}/applied aside by hand, then run --dry-run"; exit 5
}

do_apply() {
  local it src dst mode inst s
  trap '' PIPE     # a dead stdout (| tee + Ctrl-C) must never end --apply before its put-back
  [[ -L "$STATE" ]] && refuse "${STATE#"$R"} is a symlink"
  [[ ! -e "$STATE" ]] || refuse "${STATE#"$R"} exists: already applied (run --undo first)"
  preflight || refuse "pre-flight failed (FAIL lines above)"
  (( ${#PLAN[@]} > 0 )) || { say ""; say "nothing to do: every file is already in place"; exit 0; }
  say ""; say "== APPLY ($(now))"
  { mkdir -p -- "$STATE" && chmod 0700 "$STATE" && : > "$STATE/applied"; } || refuse "cannot write ${STATE#"$R"}"
  set -E
  trap '(( BASH_SUBSHELL == 0 )) && fail_apply "unexpected failure (line $LINENO)"' ERR
  trap 'fail_apply "interrupted"' INT TERM HUP
  for it in "${PLAN[@]}"; do
    src=$(field "$it" 0); dst=$(field "$it" 1); mode=$(field "$it" 2)
    record "$dst" created || fail_apply "could not record $dst"
    { mkdir -p -- "$(dirname "$R$dst")" && put "$REPO/$src" "$R$dst" "$mode"; } || fail_apply "could not install $dst"
    s=$(sha "$R$dst") || fail_apply "could not hash $dst"
    [[ "$s" == "$(field "$it" 3)" ]] || fail_apply "$dst is not what was installed (sha ${s:0:12})"
    ok "installed $dst ($mode)"
  done
  inst=$(mktemp "$STATE/.installed.XXXXXX") || fail_apply "could not create the installed list"
  TMPS+=("$inst")
  for it in "${PLAN[@]}"; do
    printf '%s %s\n' "$(field "$it" 3)" "$(field "$it" 1)" >> "$inst" || fail_apply "could not write the installed list"
  done
  mv -fT -- "$inst" "$STATE/installed" || fail_apply "could not write ${STATE#"$R"}/installed"
  trap - ERR INT TERM HUP; set +E      # PIPE stays ignored: the closing lines must not turn a finished run into 141
  say ""
  say "DONE — $(now). Nothing was restarted or reloaded."
  say "  · nyxus-igpu-env: the desktop layer moves to the AMD chip the next time it starts (next login)."
  say "  · nvidia-s0ix.conf: read when the nvidia module next loads — RESTART, then the S04-09 sleep test"
  say "    (q031-dgpu-power/README.md); /proc/driver/nvidia/gpus/*/power should say S0ix Status: Enabled."
  say "  · nyxus-dgpu-doctor   (read-only) names what still holds the card (a personal program may, by design)."
  say "  Undo: sudo bash $0 --undo"
}

do_undo() {
  local sum dst changed=0 out arch n=0
  local -a dsts=()
  trap '' PIPE     # a dead stdout must never stop --undo half way
  no_links || refuse "a symlink / wrong type where this step reads or writes (FAIL lines above)"
  [[ -f "$STATE/installed" && -r "$STATE/installed" && -s "$STATE/installed" ]] || refuse "no completed --apply recorded in ${STATE#"$R"}"
  while read -r sum dst; do
    n=$((n+1))
    case " ${ITEMS[*]} " in *"|$dst|"*) ;; *) bad "$dst is not a file this step installs"; changed=1; continue ;; esac
    if [[ -L "$R$dst" || ! -f "$R$dst" || "$(sha "$R$dst" || true)" != "$sum" ]]; then bad "$dst changed or missing after --apply"; changed=1; fi
    dsts+=("$dst")
  done < "$STATE/installed"
  (( n > 0 && n <= ${#ITEMS[@]} )) || { bad "${STATE#"$R"}/installed lists $n file(s)"; changed=1; }
  (( changed == 0 )) || refuse "a file changed after --apply: move it aside by hand"
  trap '' INT TERM HUP PIPE     # an undo half done is worse than one that finishes
  say "== UNDO ($(now))"
  out="$STATE/removed-by-undo"
  for dst in "${dsts[@]}"; do
    { mkdir -p -- "$out$(dirname "$dst")" && mv -fT -- "$R$dst" "$out$dst"; } || { bad "could not move $dst"; exit 5; }
    ok "moved $dst into ${out#"$R"}"
  done
  arch=$(fresh "$STATE.undone")
  mv -T -- "$STATE" "$arch" || { bad "undone, but could not archive ${STATE#"$R"}: rename it by hand"; exit 5; }
  say "UNDONE — $(now). State archived in ${arch#"$R"}. Restart for the modprobe option to go; the desktop layer"
  say "returns to its old GPU choice the next time it starts."
}

case "$MODE" in
  --dry-run) if preflight; then say ""; say "dry run OK: --apply would create ${#PLAN[@]} file(s)"; exit 0; fi
             say ""; say "dry run: --apply would be REFUSED (FAIL lines above)"; exit 3 ;;
  --apply) do_apply ;;
  --undo)  do_undo ;;
esac
