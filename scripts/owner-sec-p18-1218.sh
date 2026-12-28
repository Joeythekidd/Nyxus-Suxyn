#!/usr/bin/env bash
# owner-sec-p18-1218.sh — P1-8 part B owner step (T-0035): install the fixed-verb root helpers and their polkit actions,
# the hardened libexec helpers, the callers that use them, nyxus-session-start parity, and narrow the home-zone UDP
# rule (PRP-0028 / PRP-0034 / PRP-0035 / PRP-0038).
#
# OWNER RUNS THIS BY HAND (Rule 7). No agent runs --apply/--undo; builders only run --dry-run and the test.
#
# Re-pinned 2026-12-20 (T-0060): 6 source pins (nyxus-logind-helper, nyxus-parental-helper, nyxus-usbguard-helper, nyxus-kernel-switch, nyxus-mac-randomize, nyxus-secboot). In each of those files one line changed, the one
# that credits the author (the public credit, "Joseph Anthony"). In five it is a comment in the file's own header. In
# nyxus-logind-helper it is a string: the comment line the helper writes at the top of /etc/systemd/logind.conf.d/10-nyxus-lid.conf.
# No other line changed. `git diff 8863d1e8 -- <file>` shows each.
# Re-pinned 2026-12-23 (T-0136): nyxus-session-start, which brings Mono audio back at every sign-in.
# Re-pinned 2026-12-23 (T-0157): nyxus-session-start, which gives an account its Downloads, Music and other folders back once.
# Re-pinned 2026-12-24 (T-0210): nyxus-session-start, which names the program that draws the header of a new terminal.
# Re-pinned 2026-12-25 (T-0220): nyxus-session-start, which holds the sign-in picture until the desktop has the screen.
# The pins of what must be installed NOW, and every other row, are as reviewed.
#
#   owner-sec-p18-1218.sh --dry-run        (default) read-only: what is installed now, the plan, every pre-check
#   sudo bash owner-sec-p18-1218.sh --apply
#   sudo bash owner-sec-p18-1218.sh --undo
#
# What --apply does (every file it replaces is backed up first; nothing of yours is deleted):
#   /usr/local/libexec/nyxus-usbguard-root + /usr/share/polkit-1/actions/com.nyxus.usbguard.policy   new (PRP-0038):
#        the root side of `nyxus-usbguard-helper --mode`, installed TOGETHER with the helper that calls it
#   /usr/local/libexec/nyxus-{logind,locale}-helper, nyxus-{kernel,mac,secboot}-root + their 5 .policy files   new:
#        the fixed-verb helpers that replace every `pkexec sh -c` / `pkexec tee` (Settings → Power lid, Settings →
#        Language add, nyxus-kernel-switch, nyxus-mac-randomize, nyxus-secboot)
#   /usr/local/libexec/nyxus-*-helper (11)   replaced: the real-root prologue and `#!/usr/bin/bash -p` (P1-8 A + PRP-0035)
#   /usr/local/bin/nyxus-{usbguard-helper,kernel-switch,mac-randomize,secboot}   replaced: they call the helpers above
#   /usr/local/bin/nyxus-session-start   replaced: the build's copy (proxy, publish-look, --safe, colour vision)
#   /etc/firewalld/zones/home.xml        the 10.0.0.0/24 rule `1024-65535/udp` becomes `41641/udp` (Tailscale); the
#        AirPlay rule (MAC 40:ED:CF:A3:59:21, 6001-6010/udp) and everything else stay. RUNTIME FIRST: the running
#        firewall is changed and checked, then the file is written and firewalld reloaded and checked again.
#   NOT touched: the usbguard MODE (stays on hold until the 2 TB → 8 TB copy is done), the Quickshell pages (they come
#   with the shell deploy), any running service other than firewalld's reload.
#
# A file in the plan must be either the version this was built on (its sha256 below) or absent; anything else is
# refused before a change ("changed after review"). polkit picks the new .policy files up by itself.
#
# If an install or a check fails, every file is put back and the firewall rule restored → exit 4.
#
# --undo restores every replaced file from the backup, moves the new files into the state dir, and puts the
# 1024-65535/udp rule back (runtime and permanent). It refuses if a file it installed was changed after --apply.
# The state dir is archived, never deleted.
#
# Exit codes: 0 done / dry-run OK, 2 usage (exactly one non-empty mode), 3 refused (nothing changed), 4 failed + put
# back, 5 needs a hand step. INT/TERM/HUP during --apply go through the same put-back; the put-back and --undo
# themselves cannot be interrupted half way. Output can never abort a run (a dead `| tee` is ignored).
#
# Test hook (tests/test-owner-sec-p18.sh): NYXUS_OS_ROOT=<fake root> prefixes every path. With it set, the tool
# override NYXUS_P18_FIREWALL_CMD MUST be set or the script refuses, so a test can never reach the real firewall.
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
TAG="sec-p18-1218"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE="$R/var/lib/nyxus/owner-steps/$TAG"
ZONE="/etc/firewalld/zones/home.xml"
if [[ -n "$R" ]]; then FWCMD="${NYXUS_P18_FIREWALL_CMD:-}"; else FWCMD=/usr/bin/firewall-cmd; fi

# source | target | mode | sha256 new | sha256 the target must have now ("absent" = new)
ITEMS=(
  "libexec/nyxus-usbguard-root|/usr/local/libexec/nyxus-usbguard-root|0755|fcf955736a49210d6cebdb67bc70d3aa4bf04fd46a8f55e99c1162202da527dd|absent"
  "libexec/nyxus-logind-helper|/usr/local/libexec/nyxus-logind-helper|0755|c2feee779a8a0c5e3186fb7d3df9f126fbd8fb9c394b7bc184db0c15437db45b|absent"
  "libexec/nyxus-locale-helper|/usr/local/libexec/nyxus-locale-helper|0755|c41f54fb9c1e2dddef3bf0b21d01808668f2e297f364e2789b86031b201eac81|absent"
  "libexec/nyxus-kernel-root|/usr/local/libexec/nyxus-kernel-root|0755|1bf6bec583659833a9ad3f06f757dbdc4537e424b03851af1aaff0daa3d7dbf3|absent"
  "libexec/nyxus-mac-root|/usr/local/libexec/nyxus-mac-root|0755|339b507fe8805a9ea50657737d85aaf95019520c2f00892ec034ca79d7873a9f|absent"
  "libexec/nyxus-secboot-root|/usr/local/libexec/nyxus-secboot-root|0755|dfdd669bc90ef8ce7d42cb9dad59bd1759b1c9d7b06dbe8697529d7c532cdbca|absent"
  "libexec/nyxus-backup-helper|/usr/local/libexec/nyxus-backup-helper|0755|2e984e885b66179e9f9dffe08249ccdc68a31c817b4e63462cb7b05f9e7e8d41|1d32df9c52b7786f7468b9e46d21f0c92ae360a1fb342c5c445e6974ee453922"
  "libexec/nyxus-update-helper|/usr/local/libexec/nyxus-update-helper|0755|9e8b4977158b68c843b58c66dc9855896beea7f94ae331a7a4081b934debc319|697f88dd4af374e4fb18571f0958ce6a2c215d72b98ceda809896a69cead2ce2"
  "libexec/nyxus-usbwatch-helper|/usr/local/libexec/nyxus-usbwatch-helper|0755|fd7fb53f2af11f1fe9bb43f40bd78de87aeaabc114309fbe2a211a49e4480a9e|ab57b98bff752362d531c23a8e64a86aef01736fe1f0d79f13b8bfe3c355c669"
  "libexec/nyxus-account-helper|/usr/local/libexec/nyxus-account-helper|0755|5550d764bd061c0a2a61302e06030fd381ab6c498fc77a8578dd1fd946d5733c|2b827e3d9cbd15070481601d6bc3f457329c683c2b013a084acc197444d60d4c"
  "libexec/nyxus-loginconfig-helper|/usr/local/libexec/nyxus-loginconfig-helper|0755|384980721a92d8f1f36677eff9b9d88d1eabc96d7686187506adb16c8c222cb3|ddb262cdc919ad5cf664efaba4d98f4cc0c90b3952978779b7d8cb1ff3177575"
  "libexec/nyxus-parental-helper|/usr/local/libexec/nyxus-parental-helper|0755|fa1de4c3ebc09728dc7e314929dbfede2438c94e59efc7327c5a863cfbefd36a|b2555bf30500a39bd0ec20b9b8dd3d7765fd83246f5c457de708ef674270a574"
  "libexec/nyxus-pkg-helper|/usr/local/libexec/nyxus-pkg-helper|0755|2a9cb1a888f4980927e0c19cf3595dc0da96e5454cb39810ce9bc461cc3615d1|19428d85fd6a03d95d45db70844b48f046f520bcf93757407d8c9f5b66884eda"
  "libexec/nyxus-recovery-helper|/usr/local/libexec/nyxus-recovery-helper|0755|cd6f7e1628505fa87e85b709aeebc214b8c98a745f17195c40a3a0ddc4e14e35|a85e30191e3274dd9bc1a7a4dec71a816dfb7c4358a104356b4196e7f5f2186b"
  "libexec/nyxus-sound-system-default|/usr/local/libexec/nyxus-sound-system-default|0755|1afbe0a8e01c7d213fb9037818ccbbb449a8f2cacbea7e0a627806e60928c74d|83db8bbaeef355628acc7681af4474289f2d02848651823bcd23919bcacb5f1c"
  "libexec/nyxus-welcome-helper|/usr/local/libexec/nyxus-welcome-helper|0755|0797892603eda09e80d9c039cbd8ca3a017c889ec48deb01675809f5cf65e9c8|6d4c803d95a0e1866a18cfea01d1d8001eed1636679cc2626610f78ec6112926"
  "libexec/nyxus-widevine-helper|/usr/local/libexec/nyxus-widevine-helper|0755|4942ee613819102c60a18d8c2eda8c7cde9358a9286364bd21969c902047494f|c2e198e540bffd7f21a0eefa2df007be59d43bd46bd1f641ffa9f63fc7dbf023"
  "polkit/actions/com.nyxus.usbguard.policy|/usr/share/polkit-1/actions/com.nyxus.usbguard.policy|0644|7d7ef57f5192840b8c808e6a01ed910fc32954eaf2eb372fc95cbf0f88e09582|absent"
  "polkit/actions/com.nyxus.power.policy|/usr/share/polkit-1/actions/com.nyxus.power.policy|0644|9a1ce257eec0601f24f4c8b8ad01ce19244ab287e7e3c0736ef3e581d830c71f|absent"
  "polkit/actions/com.nyxus.locale.policy|/usr/share/polkit-1/actions/com.nyxus.locale.policy|0644|255d37207e288ab50e96b1c8509150d9db67f1d5f54a431528640d31b981bd6e|absent"
  "polkit/actions/com.nyxus.kernel.policy|/usr/share/polkit-1/actions/com.nyxus.kernel.policy|0644|72ee5a20080cf42dff81a392efada990d454ad03e773a4fd6cd661f68ff61147|absent"
  "polkit/actions/com.nyxus.mac.policy|/usr/share/polkit-1/actions/com.nyxus.mac.policy|0644|a1331f613be2478fdf98a3df6be3bb909272cece94af2e3b24913cf8c0e05b53|absent"
  "polkit/actions/com.nyxus.secboot.policy|/usr/share/polkit-1/actions/com.nyxus.secboot.policy|0644|089b7eb5c482fe5a76de7693b4a8fedcc87d92cd1cc3c56926f00afe047428d6|absent"
  "bin/nyxus-usbguard-helper|/usr/local/bin/nyxus-usbguard-helper|0755|967a1014da7c8a0f14013b759430e13490e8f7067044938218e6d4192fce4857|14336547f42b0707d23363c1258eeb0c405971f275d4263f0ac4bb3c5492e741"
  "bin/nyxus-kernel-switch|/usr/local/bin/nyxus-kernel-switch|0755|cef37ce054d4bf9ebc084aa72f1003940c154b735f74ca88f4037d34b1f8c031|4e92b9ad683151ba2c35683e8984735e25a36e4783777ea359fb1aa3a7f4c27b"
  "bin/nyxus-mac-randomize|/usr/local/bin/nyxus-mac-randomize|0755|e7662aae071a285b553b8090a512fff141c208b5bc2ba4d68aa351ad08adf364|20fc7832ea5b6ab2912304a2f3f364fe1b96e34ec4befb95518d303fc76a4f66"
  "bin/nyxus-secboot|/usr/local/bin/nyxus-secboot|0755|d924beaa1ee508d69839fe93f488e90722eb5bb561561cc8206b9cfb4f617b0a|f6de48b01313a5ee4867cd991c7c39a9a0c32c0f8c8e2ee9085c221bbbc0c445"
  "bin/nyxus-session-start|/usr/local/bin/nyxus-session-start|0755|f586a1f302648c15420a92a73fa7c07570d475ff508c395aaca200083ca922e3|b16f3dbd45bd0cb4f539d1da56b2a8275e17c1e18aa88300cecf08e28e9b623e"
)
# the firewall rule: the home zone file as it is now, and as --apply leaves it (one substitution, inside the
# 10.0.0.0/24 rule only). Both pinned: a zone edited since review is refused.
ZONE_OLD_SHA="a6e6df94c596aad1c671e81a3f14485747c8779cb80d7d552068ffb3eca18cee"
ZONE_NEW_SHA="49a1e958ddc1961397478b7b75494ee4446efaa18b097e6ad6b08e90c76a4197"
RULE_OLD='rule family="ipv4" source address="10.0.0.0/24" port port="1024-65535" protocol="udp" accept'
RULE_NEW='rule family="ipv4" source address="10.0.0.0/24" port port="41641" protocol="udp" accept'
RULE_AIRPLAY='rule family="ipv4" source mac="40:ED:CF:A3:59:21" port port="6001-6010" protocol="udp" accept'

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
case "$MODE" in --dry-run|--apply|--undo) ;; -h|--help) sed -n '2,44p' "${BASH_SOURCE[0]}"; exit 0 ;;
  *) say "$USAGE"; exit 2 ;; esac
if [[ -n "$R" ]]; then
  [[ -n "${NYXUS_P18_FIREWALL_CMD:-}" ]] || refuse "NYXUS_OS_ROOT is set but NYXUS_P18_FIREWALL_CMD is not (would reach the real firewall)"
else
  if [[ -n "${NYXUS_P18_FIREWALL_CMD+set}" ]]; then refuse "NYXUS_P18_FIREWALL_CMD is set: tool overrides are for the test seam (NYXUS_OS_ROOT) only — unset it"; fi
  if [[ "$MODE" != --dry-run && "$EUID" -ne 0 ]]; then say "run $MODE with sudo"; exit 2; fi
fi

tstate() {  # dst new old -> new | old | absent | other:<what>
  local d="$R$1" h
  if [[ -L "$d" ]]; then printf 'other:symlink'; return; fi
  if [[ ! -e "$d" ]]; then [[ "$3" == absent ]] && printf absent || printf 'other:missing'; return; fi
  if [[ ! -f "$d" ]]; then printf 'other:not-a-regular-file'; return; fi
  h=$(sha "$d") || { printf 'other:unreadable'; return; }
  if [[ "$h" == "$2" ]]; then printf new; elif [[ "$h" == "$3" ]]; then printf old; else printf 'other:%s' "${h:0:12}"; fi
}
plain() {  # path [must]
  if [[ -L "$1" ]]; then bad "${1#"$R"} is a symlink — refusing to read or write through it"; return 1; fi
  if [[ -e "$1" && ! -f "$1" ]]; then bad "${1#"$R"} is not a regular file"; return 1; fi
  if [[ "${2:-}" == must && ! -e "$1" ]]; then bad "${1#"$R"} is missing"; return 1; fi
  return 0
}
plain_dir() {  # path
  if [[ -L "$1" ]]; then bad "${1#"$R"} is a symlink — refusing to read or write through it"; return 1; fi
  if [[ -e "$1" && ! -d "$1" ]]; then bad "${1#"$R"} is not a directory"; return 1; fi
  return 0
}
# every directory on the way to anything this step writes or archives into, and its state files: no symlink anywhere
no_links() {
  local d n=0 f
  for d in "$R/usr" "$R/usr/local" "$R/usr/local/bin" "$R/usr/local/libexec" "$R/usr/share" "$R/usr/share/polkit-1" \
           "$R/usr/share/polkit-1/actions" "$R/etc" "$R/etc/firewalld" "$R/etc/firewalld/zones" "$R/var" "$R/var/lib" \
           "$R/var/lib/nyxus" "$R/var/lib/nyxus/owner-steps" "$STATE" "$STATE/backup" "$STATE/backup/usr" \
           "$STATE/backup/usr/local" "$STATE/backup/usr/local/bin" "$STATE/backup/usr/local/libexec" "$STATE/backup/etc" \
           "$STATE/backup/etc/firewalld" "$STATE/backup/etc/firewalld/zones" "$STATE/removed-by-undo"; do
    plain_dir "$d" || n=$((n+1))
  done
  for f in "$STATE/applied" "$STATE/installed" "$STATE/firewall"; do
    plain "$f" || n=$((n+1))
  done
  return "$n"
}
# the zone file as --apply writes it: the 10.0.0.0/24 rule's port only. Prints it; fails if the shape is not the
# pinned one (the sha check before it makes that impossible, this is the belt to its braces).
zone_new_text() {  # file
  awk '
    /<rule family="ipv4">/ { inrule = 1; lan = 0 }
    inrule && /<source address="10\.0\.0\.0\/24"\/>/ { lan = 1 }
    inrule && lan && /<port port="1024-65535" protocol="udp"\/>/ { sub(/port="1024-65535"/, "port=\"41641\""); n++ }
    /<\/rule>/ { inrule = 0 }
    { print }
    END { if (n != 1) exit 1 }
  ' "$1"
}
fw_running() { "$FWCMD" --state >/dev/null 2>&1; }
fw_query() { "$FWCMD" --zone=home --query-rich-rule="$1" >/dev/null 2>&1; }

PLAN=(); ZONE_PLAN=""
preflight() {
  local p=0 it src dst new old st h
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
  st=$(tstate "$ZONE" "$ZONE_NEW_SHA" "$ZONE_OLD_SHA")
  case "$st" in
    new) ok "$ZONE already allows only 41641/udp from 10.0.0.0/24" ;;
    old) if zone_new_text "$R$ZONE" > /dev/null; then ok "$ZONE: 10.0.0.0/24 1024-65535/udp → 41641/udp (AirPlay rule kept)"; ZONE_PLAN=yes
         else bad "$ZONE: the 10.0.0.0/24 1024-65535/udp rule is not where it was reviewed"; p=$((p+1)); fi ;;
    *)   bad "$ZONE is ${st#other:}, not the version this was reviewed on (merge the rule change by hand)"; p=$((p+1)) ;;
  esac
  if [[ -n "$ZONE_PLAN" ]]; then
    if fw_running; then ok "firewalld is running: the rule changes at runtime first, then on disk"
    else warn "firewalld is not running: only the file changes (it is read when firewalld starts)"; fi
  fi
  return "$p"
}

TMPS=()          # temp files of this run (same dir as their target): cleaned on failure
put() {  # src dst mode — same-dir mktemp + install -T + rename -T
  local tmp
  tmp=$(mktemp "$(dirname "$2")/.$(basename "$2").$TAG.XXXXXX") || return 1
  TMPS+=("$tmp")
  install -T -m "$3" -- "$1" "$tmp" || return 1
  [[ -n "$R" ]] || chown root:root -- "$tmp" || return 1
  mv -fT -- "$tmp" "$2"
}
record() { printf '%s\t%s\n' "$1" "$2" >> "$STATE/applied"; }
restore_from() {  # backup dst
  local t m
  [[ -f "$1" && ! -L "$1" && ! -L "$2" ]] || return 1
  m=$(stat -c '%a' -- "$1") || return 1
  t=$(mktemp "$(dirname "$2")/.$(basename "$2").$TAG.rb.XXXXXX") || return 1
  TMPS+=("$t")
  cat -- "$1" > "$t" && mv -fT -- "$t" "$2" && chown --reference="$1" -- "$2" && chmod "$m" -- "$2" && touch -r "$1" -- "$2"
}
clean_tmps() { local t; for t in "${TMPS[@]}"; do [[ -f "$t" && ! -L "$t" ]] && rm -f -- "$t"; done; return 0; }
# the runtime rule back to the old one (only if this run changed it)
fw_back() {
  [[ -f "$STATE/firewall" ]] || return 0
  grep -qx runtime "$STATE/firewall" || return 0
  fw_running || { warn "firewalld is not running: no runtime rule to put back"; return 0; }
  "$FWCMD" --zone=home --add-rich-rule="$RULE_OLD" >/dev/null 2>&1 || true
  "$FWCMD" --zone=home --remove-rich-rule="$RULE_NEW" >/dev/null 2>&1 || true
  fw_query "$RULE_OLD" && ok "runtime: 10.0.0.0/24 1024-65535/udp is back" || { bad "runtime: could not put the old rule back"; return 1; }
}
put_back_all() {  # restore every backed-up file and move the created ones aside
  set +e; trap '' INT TERM HUP PIPE
  local rc=0 dst act out i
  local -a lines=()
  clean_tmps
  out=$(fresh "$STATE/rolled-back") || { bad "no archive name under ${STATE#"$R"}"; return 1; }
  mkdir -p -- "$out" || rc=1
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
  fw_back || rc=1
  # the zone file is restored above; a reload makes firewalld's own copy agree. The running rules were already put
  # back and CHECKED by fw_back, so a reload that fails is reported, not a failed put-back.
  if [[ -f "$STATE/firewall" ]] && grep -qx permanent "$STATE/firewall" && fw_running; then
    if "$FWCMD" --reload >/dev/null 2>&1; then
      fw_query "$RULE_OLD" && ok "firewalld reloaded from the restored zone file" || { bad "after reload the old rule is missing"; rc=1; }
    else warn "firewall-cmd --reload failed again; the running rules were put back by hand (checked above) and the file is restored"; fi
  fi
  clean_tmps
  return $rc
}
fail_apply() {  # reason
  set +e; trap - ERR; trap '' INT TERM HUP PIPE
  bad "$*"
  say ""; say "== PUTTING BACK ($(now))"
  local arch
  if put_back_all; then
    arch=$(fresh "$STATE.failed")
    if mv -T -- "$STATE" "$arch"; then say "put back: every file and the firewall rule are as before (backups in ${arch#"$R"})"; exit 4; fi
    say "put back everything, but could not archive ${STATE#"$R"}: rename it by hand before running --apply again"; exit 5
  fi
  say "PUT-BACK INCOMPLETE: copy the files in ${STATE#"$R"}/backup back by hand (cp -a), then run --dry-run"; exit 5
}
cut_off_refuse() {
  local dst act
  say "${STATE#"$R"} exists but records no finished --apply (no installed list): an earlier --apply was cut off (kill -9 or power loss)."
  say "Nothing is changed automatically. The way out:"
  say "  1. sudo mv ${STATE#"$R"} ${STATE#"$R"}.cut-off        (keeps every backup; nothing is deleted)"
  say "  2. sudo bash $0 --dry-run        (files this step already installed show as \"already the new version\";"
  say "     a file that shows as neither old nor new: copy its complete backup below back first)"
  say "  3. sudo bash $0 --apply"
  if [[ -f "$STATE/applied" && ! -L "$STATE/applied" ]]; then
    say "  Complete backups (each is recorded only after its copy finished), for a hand merge only:"
    while IFS=$'\t' read -r dst act; do
      [[ "$act" == replaced ]] && say "    ${STATE#"$R"}/backup$dst"
    done < "$STATE/applied"
    say "  Any other file under ${STATE#"$R"}/backup may be a partial copy: never use it."
  fi
  if grep -qx runtime "$STATE/firewall" 2>/dev/null; then
    say "  The running firewall may already have 41641/udp instead of 1024-65535/udp (firewall-cmd --zone=home --list-rich-rules)."
  fi
  refuse "no finished --apply recorded in ${STATE#"$R"} (move the dir aside, see above)"
}

do_apply() {
  local it src dst mode s inst zt
  trap '' PIPE     # a dead stdout (| tee + Ctrl-C) must never end --apply before its put-back
  [[ -L "$STATE" ]] && refuse "${STATE#"$R"} is a symlink"
  if [[ -d "$STATE" && ! -f "$STATE/installed" ]]; then cut_off_refuse; fi
  [[ ! -e "$STATE" ]] || refuse "${STATE#"$R"} exists: already applied (run --undo first)"
  preflight || refuse "pre-flight failed (FAIL lines above)"
  say ""; say "== APPLY ($(now))"
  { mkdir -p -- "$STATE/backup" && chmod 0700 "$STATE" && : > "$STATE/applied" && : > "$STATE/firewall"; } || refuse "cannot write ${STATE#"$R"}"
  set -E
  trap '(( BASH_SUBSHELL == 0 )) && fail_apply "unexpected failure (line $LINENO)"' ERR
  trap 'fail_apply "interrupted"' INT TERM HUP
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
  if [[ -n "$ZONE_PLAN" ]]; then
    say "-- firewall (runtime first)"
    if fw_running; then
      printf 'runtime\n' >> "$STATE/firewall" || fail_apply "could not record the firewall step"
      "$FWCMD" --zone=home --add-rich-rule="$RULE_NEW" >/dev/null || fail_apply "firewall-cmd could not add the 41641/udp rule"
      "$FWCMD" --zone=home --remove-rich-rule="$RULE_OLD" >/dev/null || fail_apply "firewall-cmd could not remove the 1024-65535/udp rule"
      fw_query "$RULE_NEW" && ! fw_query "$RULE_OLD" && fw_query "$RULE_AIRPLAY" \
        && ok "runtime: 41641/udp from 10.0.0.0/24, 1024-65535/udp gone, AirPlay rule still there" \
        || fail_apply "runtime rules are not as expected after the change"
    fi
    { mkdir -p -- "$STATE/backup$(dirname "$ZONE")" && cp -aT -- "$R$ZONE" "$STATE/backup$ZONE"; } || fail_apply "could not back up $ZONE"
    record "$ZONE" replaced || fail_apply "could not record $ZONE"
    zt=$(mktemp "$STATE/.zone.XXXXXX") || fail_apply "could not stage the zone file"
    TMPS+=("$zt")
    zone_new_text "$R$ZONE" > "$zt" || fail_apply "could not derive the new zone file"
    [[ "$(sha "$zt")" == "$ZONE_NEW_SHA" ]] || fail_apply "the derived zone file is not the reviewed one"
    put "$zt" "$R$ZONE" 0644 || fail_apply "could not write $ZONE"
    printf 'permanent\n' >> "$STATE/firewall" || fail_apply "could not record the firewall step"
    ok "written $ZONE"
    if fw_running; then
      "$FWCMD" --reload >/dev/null || fail_apply "firewall-cmd --reload failed"
      fw_query "$RULE_NEW" && ! fw_query "$RULE_OLD" && fw_query "$RULE_AIRPLAY" \
        && ok "after reload: the file and the running firewall agree" || fail_apply "after reload the rules are not as expected"
    fi
  fi
  inst=$(mktemp "$STATE/.installed.XXXXXX") || fail_apply "could not create the installed list"
  TMPS+=("$inst")
  for it in "${ITEMS[@]}"; do
    dst=$(field "$it" 1)
    s=$(sha "$R$dst") || fail_apply "could not hash $dst"
    [[ "$s" =~ ^[0-9a-f]{64}$ ]] || fail_apply "could not hash $dst"
    printf '%s %s\n' "$s" "$dst" >> "$inst" || fail_apply "could not write the installed list"
  done
  if [[ -n "$ZONE_PLAN" ]]; then printf '%s %s\n' "$(sha "$R$ZONE")" "$ZONE" >> "$inst" || fail_apply "could not write the installed list"; fi
  mv -fT -- "$inst" "$STATE/installed" || fail_apply "could not write ${STATE#"$R"}/installed"
  trap - ERR INT TERM HUP; set +E      # PIPE stays ignored: the closing lines must not turn a finished run into 141
  say ""
  say "DONE — $(now). ${#PLAN[@]} file(s) installed${ZONE_PLAN:+, home zone narrowed to 41641/udp}."
  say "  usbguard: its MODE is unchanged (still on hold). Settings → Power / Language use the new helpers after the next shell deploy."
  say "  Undo: sudo bash $0 --undo"
}

do_undo() {
  local sum dst changed=0 out arch n=0 want it new old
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
  want=${#ITEMS[@]}; grep -qxF "$ZONE"$'\t'replaced "$STATE/applied" && want=$((want+1))
  (( n == want )) || { bad "${STATE#"$R"}/installed lists $n file(s), expected $want"; changed=1; }
  (( changed == 0 )) || refuse "a file changed after --apply; backups are in ${STATE#"$R"}/backup for a hand merge"
  trap '' INT TERM HUP     # an undo half done is worse than one that finishes
  say "== UNDO ($(now))"
  out="$STATE/removed-by-undo"; mkdir -p -- "$out" || { bad "cannot create ${out#"$R"}"; exit 5; }
  for it in "${ITEMS[@]}"; do
    dst=$(field "$it" 1); new=$(field "$it" 3); old=$(field "$it" 4)
    if grep -qxF "$dst"$'\t'created "$STATE/applied"; then
      { mkdir -p -- "$out$(dirname "$dst")" && mv -fT -- "$R$dst" "$out$dst"; } || { bad "could not move $dst"; exit 5; }
      ok "moved $dst into ${out#"$R"}"
    elif grep -qxF "$dst"$'\t'replaced "$STATE/applied"; then
      { mkdir -p -- "$out$(dirname "$dst")" && cp -aT -- "$R$dst" "$out$dst" && restore_from "$STATE/backup$dst" "$R$dst"; } \
        || { clean_tmps; bad "could not restore $dst"; exit 5; }
      ok "restored the old $dst"
    fi
    : "$new" "$old"
  done
  if grep -qxF "$ZONE"$'\t'replaced "$STATE/applied"; then
    { mkdir -p -- "$out$(dirname "$ZONE")" && cp -aT -- "$R$ZONE" "$out$ZONE" && restore_from "$STATE/backup$ZONE" "$R$ZONE"; } \
      || { clean_tmps; bad "could not restore $ZONE"; exit 5; }
    ok "restored the old $ZONE"
    if fw_running; then
      if "$FWCMD" --reload >/dev/null && fw_query "$RULE_OLD"; then ok "firewalld reloaded: 10.0.0.0/24 1024-65535/udp is back"
      else bad "firewalld did not come back with the old rule: firewall-cmd --reload, then --zone=home --list-rich-rules"; exit 5; fi
    fi
  fi
  arch=$(fresh "$STATE.undone")
  mv -T -- "$STATE" "$arch" || { bad "undone, but could not archive ${STATE#"$R"}: rename it by hand"; exit 5; }
  say "UNDONE — $(now). State archived in ${arch#"$R"}."
}

case "$MODE" in
  --dry-run) if preflight; then say ""; say "dry run OK: --apply would install ${#PLAN[@]} file(s)${ZONE_PLAN:+ and narrow the home-zone UDP rule}"; exit 0; fi
             say ""; say "dry run: --apply would be REFUSED (FAIL lines above)"; exit 3 ;;
  --apply) do_apply ;;
  --undo)  do_undo ;;
esac
