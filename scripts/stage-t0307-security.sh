#!/usr/bin/env bash
# stage-t0307-security.sh -- owner step for T-0307: nine kernel settings and key-only SSH.
#
# THE OWNER RUNS THIS BY HAND (Rule 7). Agents only run --dry-run and the --root tests.
#
#   scripts/stage-t0307-security.sh --dry-run       (default) read-only: what is there, the plan, every check
#   sudo bash scripts/stage-t0307-security.sh --apply
#   sudo bash scripts/stage-t0307-security.sh --undo
#   ... --skip-ssh                                  leave SSH alone (the other parts are still done)
#   ... --root DIR                                  act on DIR/etc/... instead of /: files only, no service, no kernel
#
# It only ADDS files, each written out below and sha256-pinned. It replaces nothing:
#   /etc/sysctl.d/99-nyxus-hardening.conf         the nine settings of docs/SECURITY-V2.md, P1
#   /etc/ssh/sshd_config.d/10-nyxus-keyonly.conf  SSH with keys only, never as root
#
# Neither belongs to a package. The guardian's service does (nyxus-settings-defaults), so it is NOT here: pacman stops a
# whole update when a file of its package is there already with no owner. To try it before: docs/dev/SECURITY-HARDENING.md
#
# It stops before any change when: one of these is there with other content; any folder on the way is a symlink; another
# SSH setting would win over the one above (sshd keeps the FIRST value it reads); or SSH is on and nobody has a key, so
# that this would lock everybody out. If a step fails or is interrupted, what was added is taken away again.
# --undo moves the files into the state folder (nothing is deleted) and puts the kernel settings back as they were.
# kernel.kexec_load_disabled is the exception: the kernel only lets go of it at a restart.
# Exit: 0 done / dry run OK, 2 usage, 3 refused (nothing changed), 4 failed and put back, 5 needs a hand step.
set -euo pipefail
umask 022
PATH=/usr/bin; export PATH

SYSCTL=/etc/sysctl.d/99-nyxus-hardening.conf
SSH=/etc/ssh/sshd_config.d/10-nyxus-keyonly.conf

declare -A PIN=(
  [$SYSCTL]=ea626948b2e3717ba12f791debcb26cb803b94555357bcb26cbd122e91a7bc7c
  [$SSH]=b7e58442006c96e680ab02f136ecbc9023b7a213969ce43f82db8f1eec00d01e
)

content() {
  case "$1" in
    "$SYSCTL") cat <<'EOF'
# Nyxus kernel hardening (docs/SECURITY-V2.md, P1). To take it back: stage-t0307-security.sh --undo
# hides kernel addresses from ordinary programs
kernel.kptr_restrict = 1
# keeps the kernel log for administrators: dmesg needs root
kernel.dmesg_restrict = 1
# one program cannot read another's memory: gdb -p needs root, starting a program under gdb does not
kernel.yama.ptrace_scope = 1
# ordinary programs cannot load code into the kernel (2, not 1: 1 could not be switched back)
kernel.unprivileged_bpf_disabled = 2
# drops packets with a forged sender address (2, not 1: 1 breaks a VPN, or Wi-Fi and cable at once)
net.ipv4.conf.all.rp_filter = 2
# keeps answering during a connection flood
net.ipv4.tcp_syncookies = 1
# block two classic tricks with links in shared folders
fs.protected_symlinks = 1
fs.protected_hardlinks = 1
# the running kernel cannot be swapped for another: no kexec or kdump until a restart without this file
kernel.kexec_load_disabled = 1
EOF
      ;;
    "$SSH") cat <<'EOF'
# Remote login with keys only, never as root (docs/SECURITY-V2.md, P6). This does not switch sshd on.
# sshd keeps the FIRST value it reads: a file here that sorts before this one can overrule it.
# "sudo sshd -T" says what is in force. To take it back: stage-t0307-security.sh --undo
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitEmptyPasswords no
PermitRootLogin no
EOF
      ;;
  esac
}

say() { printf '%s\n' "$*"; }
usage() { say "usage: $0 [--dry-run | --apply | --undo] [--skip-ssh] [--root DIR]" >&2; exit 2; }
refuse() { say "REFUSED: $*. Nothing changed." >&2; exit 3; }
sha() { sha256sum -- "$1" | cut -d' ' -f1; }

MODE=""; R=""; SKIP_SSH=0
while (( $# )); do
  case "$1" in
    --dry-run|--apply|--undo) [[ -z "$MODE" ]] || usage; MODE="${1#--}" ;;
    --skip-ssh) SKIP_SSH=1 ;;
    --root)
      [[ -n "${2:-}" && -d "$2" && ! -L "$2" ]] || { say "--root needs an existing folder" >&2; exit 2; }
      R="$(cd "$2" && pwd -P)"
      [[ "$R" != / ]] || { say "--root / is the real system: leave --root out" >&2; exit 2; }
      shift ;;
    -h|--help) awk 'NR > 1 && !/^#/ { exit } NR > 1' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) usage ;;
  esac
  shift
done
MODE="${MODE:-dry-run}"
if [[ "$MODE" != dry-run && -z "$R" && "$EUID" -ne 0 ]]; then say "run --$MODE with sudo" >&2; exit 2; fi
OWN=(); [[ "$EUID" -ne 0 ]] || OWN=(-o root -g root)
STATE="$R/var/lib/nyxus/owner-steps/t0307-security"
ALL=("$SYSCTL" "$SSH")
WARNED=0
warn() { say "  WARNING: $*"; WARNED=$((WARNED + 1)); }

state() {   # target -> absent | ours | what is wrong
  local p="$R$1"
  if [[ -L "$p" ]]; then echo "a symlink"
  elif [[ ! -e "$p" ]]; then echo absent
  elif [[ ! -f "$p" ]]; then echo "not a regular file"
  elif [[ ! -r "$p" ]]; then echo "not readable without root"
  elif [[ "$(sha "$p")" == "${PIN[$1]}" ]]; then echo ours
  else echo "there with other content"; fi
}

# ---- SSH: would ours be the value that counts, and can somebody still get in? ----
ssh_values() {   # stdin: one sshd file. "key value" for each of our four keys outside a Match, "match key value" inside one
  awk '{ sub(/#.*/, ""); gsub(/["=]/, " ") } NF < 2 { next }
       { k = tolower($1); v = tolower($2) }
       k == "match" { m = (v == "all") ? "" : "match "; next }
       k == "challengeresponseauthentication" { k = "kbdinteractiveauthentication" }
       k ~ /^(passwordauthentication|kbdinteractiveauthentication|permitemptypasswords|permitrootlogin)$/ { print m k, v }'
}
ssh_against() {  # file, "all" or "match": what in it overrules ours. A Match counts wherever it stands
  local f="$1" k v x
  if [[ ! -r "$f" ]]; then
    [[ "$MODE" == dry-run ]] || refuse "$f cannot be read"
    warn "$f cannot be read without root, so it was not checked"; return 0
  fi
  while read -r k v x; do
    if [[ "$k" == match ]]; then
      [[ "$x" == no ]] || CLASH+=("${f#"$R"}: $v $x, in a Match block")
    elif [[ "$2" == all && "$v" != no ]]; then CLASH+=("${f#"$R"}: $k $v, read before ours"); fi
  done < <(ssh_values < "$f")
}
sshd_on() {
  local p
  for p in "$R"/etc/systemd/system/*.wants/sshd.service "$R"/etc/systemd/system/*.wants/sshd.socket; do
    [[ ! -L "$p" && ! -e "$p" ]] || return 0
  done
  [[ -z "$R" ]] && { systemctl -q is-active sshd.service || systemctl -q is-active sshd.socket; }
}
has_key() { [[ -r "$1" ]] && grep -Eq '^[[:space:]]*[^#[:space:]]' -- "$1"; }
check_ssh() {
  local main="$R/etc/ssh/sshd_config" f u uid home found="" hidden="" before
  CLASH=()
  if [[ ! -e "$main" ]]; then say "  SSH: no sshd here; the file counts from the day it is installed"; return 0; fi
  [[ -r "$main" ]] || refuse "$main cannot be read"
  grep -Eiq '^[[:space:]]*Include[[:space:]=].*/?sshd_config\.d/\*\.conf' "$main" \
    || refuse "$main does not read sshd_config.d, so key-only SSH would have no effect (or use --skip-ssh)"
  # what stands above the Include is read before ours; what stands below it only counts inside a Match
  before="$(awk 'tolower($1) ~ /^include/ && /sshd_config\.d/ { exit } { print }' "$main")"
  while read -r f u uid; do
    [[ "$f" == match || "$u" == no ]] || CLASH+=("/etc/ssh/sshd_config: $f $u, above its Include line")
  done < <(ssh_values <<<"$before")
  ssh_against "$main" match
  for f in "$R"/etc/ssh/sshd_config.d/*.conf; do
    [[ -e "$f" && "$f" != "$R$SSH" ]] || continue
    if [[ "$(LC_ALL=C; [[ "${f##*/}" < "${SSH##*/}" ]] && echo yes)" == yes ]]; then ssh_against "$f" all; else ssh_against "$f" match; fi
  done
  if (( ${#CLASH[@]} )); then
    printf '  SSH: %s\n' "${CLASH[@]}" >&2
    refuse "another SSH setting would win over key-only. Change that first, or use --skip-ssh"
  fi
  if ! sshd_on; then say "  SSH: remote login is off, and stays off"; return 0; fi
  while IFS=: read -r u _ uid _ _ home _; do
    if [[ ! "$uid" =~ ^[0-9]+$ ]] || (( uid < 1000 || uid >= 60000 )); then continue; fi
    if has_key "$R$home/.ssh/authorized_keys"; then found+=" $u"
    elif [[ -d "$R$home" && ! -x "$R$home" ]]; then hidden+=" $u"; fi
  done < "$R/etc/passwd"
  if [[ -n "$found" ]]; then say "  SSH: on; can sign in with a key:$found"
  elif [[ "$MODE" == dry-run && -n "$hidden" ]]; then warn "SSH is on, and without root it cannot be seen whether$hidden can sign in with a key"
  else refuse "SSH is on, and nobody but root has a key in ~/.ssh/authorized_keys: this would lock everybody out. Add a key, or use --skip-ssh"; fi
  if has_key "$R/root/.ssh/authorized_keys"; then warn "root has an SSH key now. After this, nobody signs in as root over SSH"; fi
}

# ---- the kernel settings: does something else decide, or is it stricter already? ----
settings() { content "$SYSCTL" | awk '!/^#/ && NF == 3 { print $1, $3 }'; }
check_sysctl() {
  local key val f got now
  while read -r key val; do
    for f in "$R"/{usr/lib,run,etc}/sysctl.d/*.conf; do
      [[ -r "$f" && "${f##*/}" > "${SYSCTL##*/}" ]] || continue
      got="$(awk -F= -v k="$key" '{ gsub(/[ \t]/, ""); sub(/^-/, "") } $1 == k { v = $2 } END { print v }' "$f")"
      [[ -z "$got" || "$got" == "$val" ]] || warn "${f#"$R"} is read later and sets $key = $got"
    done
    [[ -z "$R" && -r "/proc/sys/${key//.//}" ]] || continue
    now="$(<"/proc/sys/${key//.//}")"
    case "$key" in
      kernel.kptr_restrict|kernel.yama.ptrace_scope) (( now <= val )) || warn "$key is $now now, which is stricter than $val" ;;
    esac
    [[ "$now" == "$val" ]] || say "  $key: $now now, $val after this"
  done < <(settings)
}

# ---- checks, for every mode, before anything is written ----
say "== $MODE ${R:+(root $R)}"
for f in "${ALL[@]}"; do
  [[ "$(content "$f" | sha256sum | cut -d' ' -f1)" == "${PIN[$f]}" ]] || refuse "the text for $f in this script is not the reviewed one (re-pin)"
done
for d in /etc/sysctl.d /etc/ssh/sshd_config.d /var/lib/nyxus/owner-steps/t0307-security/removed; do
  p="$R"; IFS=/ read -r -a parts <<<"${d#/}"
  for x in "${parts[@]}"; do p+="/$x"; [[ ! -L "$p" ]] || refuse "$p is a symlink"; [[ ! -e "$p" || -d "$p" ]] || refuse "$p is not a folder"; done
done

if [[ "$MODE" == undo ]]; then
  if [[ ! -f "$STATE/added" || -L "$STATE/added" ]]; then say "nothing to undo: this script has added nothing here"; exit 0; fi
  mapfile -t ADDED < "$STATE/added"
  for t in "${ADDED[@]}"; do
    [[ " ${ALL[*]} " == *" $t "* ]] || refuse "the list $STATE/added names $t, which is not one of ours"
    [[ ! -L "$R$t" ]] || refuse "$R$t is a symlink"
  done
else
  TODO=() hint=""
  for t in "${ALL[@]}"; do
    if [[ "$t" == "$SSH" && "$SKIP_SSH" == 1 ]]; then say "  $t: left out (--skip-ssh)"; continue; fi
    st="$(state "$t")"; say "  $t: $st"
    [[ "$t" != "$SSH" ]] || hint=" (--skip-ssh leaves SSH as it is and does the rest)"
    case "$st" in absent) TODO+=("$t") ;; ours) ;; *) refuse "$t is $st$hint" ;; esac
  done
  [[ "$SKIP_SSH" == 1 ]] || check_ssh
  check_sysctl
  if (( ${#TODO[@]} == 0 )); then say "nothing to do: everything is in place"; exit 0; fi
  if [[ "$MODE" == dry-run ]]; then
    for t in "${TODO[@]}"; do say "  would add $t (sha256 ${PIN[$t]:0:12}, mode 0644)"; done
    say "dry run OK: nothing changed$( (( WARNED == 0 )) || echo ", $WARNED warning(s) above")"; exit 0
  fi
fi

# ---- undo: everything this script added is moved into the state folder ----
aside() {   # target: out of the way, never deleted. A second one of the same name gets a number
  local to="$STATE/removed$1" n=0
  [[ -e "$R$1" || -L "$R$1" ]] || return 0
  while [[ -e "$to" || -L "$to" ]]; do n=$((n + 1)); to="$STATE/removed$1.$n"; done
  install -d -m 0755 -- "$(dirname -- "$to")" && mv -T -- "$R$1" "$to"
}
kernel_back() {
  local key val
  [[ -z "$R" && -f "$STATE/sysctl.before" ]] || return 0
  while read -r key val; do
    [[ "$(<"/proc/sys/${key//.//}")" == "$val" ]] && continue
    sysctl -q -w "$key=$val" || say "  $key stays as it is until a restart"
  done < "$STATE/sysctl.before"
}
reload_ssh() {   # a running sshd reads its files again; open sessions stay open
  [[ -z "$R" ]] || return 0
  if systemctl -q is-active sshd.service; then systemctl reload sshd.service; fi
}
close_state() {
  local base to n=1; base="$STATE.undone-$(date +%Y%m%d-%H%M%S)"; to="$base"
  [[ -d "$STATE" ]] || return 0                               # it stopped before there was anything to keep
  while [[ -e "$to" || -L "$to" ]]; do n=$((n + 1)); to="$base.$n"; done
  mv -T -- "$STATE" "$to" || return 1
  say "  kept: $to"
}
if [[ "$MODE" == undo ]]; then
  set -E                                                        # a step that fails inside a function counts too
  trap 'say "NEEDS A HAND STEP: run --undo again; what was moved so far is in $STATE/removed" >&2; exit 5' ERR
  for (( i = ${#ADDED[@]} - 1; i >= 0; i-- )); do
    t="${ADDED[i]}"; st="$(state "$t")"
    [[ "$st" == ours || "$st" == absent ]] || say "  $t was changed since: that version is kept as well"
    aside "$t"; say "  undo: $t"
  done
  kernel_back; reload_ssh; close_state
  trap - ERR
  say "undo complete"
  exit 0
fi

# ---- apply: all or nothing ----
put_back() {
  trap '' INT TERM HUP; trap - EXIT
  local t bad=0
  say "FAILED: taking away what was added" >&2
  if [[ -f "$STATE/added" ]]; then
    while IFS= read -r t; do aside "$t" || bad=1; done < "$STATE/added"
  fi
  rm -f -- "$R$SYSCTL.t0307-new" "$R$SSH.t0307-new"            # our own half-written copies
  kernel_back || bad=1
  reload_ssh || bad=1
  if (( bad )) || ! close_state >&2; then say "NEEDS A HAND STEP: look in $STATE" >&2; exit 5; fi
  say "everything is as it was" >&2; exit 4
}
SSHD_OK=0 SSHD_SAYS=""                                          # can sshd be asked afterwards? If not, that is said
if [[ -z "$R" ]] && command -v sshd >/dev/null; then
  if SSHD_SAYS="$(sshd -t 2>&1)"; then SSHD_OK=1; fi
fi
trap put_back EXIT; trap 'exit 1' INT TERM HUP
install -d -m 0755 "${OWN[@]}" -- "$STATE"
if [[ -z "$R" && ! -e "$STATE/sysctl.before" ]]; then
  while read -r key _; do
    [[ ! -r "/proc/sys/${key//.//}" ]] || printf '%s %s\n' "$key" "$(<"/proc/sys/${key//.//}")"
  done < <(settings) > "$STATE/sysctl.before"
fi
for t in "${TODO[@]}"; do
  install -d -m 0755 "${OWN[@]}" -- "$(dirname -- "$R$t")"
  tmp="$R$t.t0307-new"
  [[ ! -e "$tmp" && ! -L "$tmp" ]] || { say "$tmp is in the way" >&2; exit 1; }
  install -m 0644 "${OWN[@]}" -T -- <(content "$t") "$tmp"
  [[ "$(sha "$tmp")" == "${PIN[$t]}" ]] || { say "the copy for $t is not the pinned text" >&2; exit 1; }
  printf '%s\n' "$t" >> "$STATE/added"
  mv -nT -- "$tmp" "$R$t"
  [[ "$(state "$t")" == ours ]] || { say "$t did not arrive as it should" >&2; exit 1; }
  say "  apply: $t"
done
if [[ -z "$R" ]]; then
  if [[ " ${TODO[*]} " == *" $SSH "* && "$SSHD_OK" == 1 ]]; then
    sshd -t
    got="$(sshd -T -C user=nobody,host=localhost,addr=127.0.0.1)"
    # (OpenSSH 10.6 writes PasswordAuthentication here, older ones passwordauthentication)
    for want in "passwordauthentication no" "kbdinteractiveauthentication no" "permitemptypasswords no" "permitrootlogin no"; do
      grep -qix -- "$want" <<<"$got" || { say "sshd does not say: $want" >&2; exit 1; }
    done
    say "  SSH: sshd itself says keys only, and no root"
    reload_ssh
  elif [[ " ${TODO[*]} " == *" $SSH "* ]] && command -v sshd >/dev/null; then
    say "  WARNING: SSH was NOT checked and not reloaded: sshd could not read its setup before this script changed anything."
    say "    sshd said: ${SSHD_SAYS:-nothing}"
    say "    Put that right, then: sudo sshd -t && sudo sshd -T | grep -iE 'passwordauth|permitroot'"
  fi
  while read -r key val; do
    if [[ ! -e "/proc/sys/${key//.//}" ]]; then say "  $key: this kernel does not have it"; continue; fi
    [[ "$(<"/proc/sys/${key//.//}")" == "$val" ]] || sysctl -q -w "$key=$val" || say "  $key: not now; it is set at the next start"
  done < <(settings)
fi
trap - EXIT INT TERM HUP
say "applied. Undo with: sudo bash $0 --undo"
