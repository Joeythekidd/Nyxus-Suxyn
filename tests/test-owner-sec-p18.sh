#!/usr/bin/env bash
# test-owner-sec-p18.sh — scripts/owner-sec-p18-1218.sh in a fake root (NYXUS_OS_ROOT), never the real system.
# Stand-in: firewall-cmd (NYXUS_P18_FIREWALL_CMD) keeping the home zone's RUNTIME rich rules in a file and, on
# --reload, re-reading them from the fake zone file; it fails on request. The script runs from a COPY of the repo
# payload whose OLD pins (the Alienware's installed files, not in git) are re-pointed at this test's fixtures; every
# NEW pin is the real one, and the zone fixture is the reviewed home.xml byte for byte, so its real pin is used.
# Exit 0 = PASS.
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/p18.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }
sha() { sha256sum "$1" | cut -d' ' -f1; }
SCRIPT="scripts/owner-sec-p18-1218.sh"
mapfile -t ITEMS < <(grep -oE '^  "[^"|]+\|[^"|]+\|[0-7]{4}\|[0-9a-f]{64}\|([0-9a-f]{64}|absent)"$' "$REPO/$SCRIPT" | tr -d ' "')
(( ${#ITEMS[@]} == 28 )) && ok "28 pinned items" || bad "expected 28 pinned items, found ${#ITEMS[@]}"

SR="$T/repo"; mkdir -p "$SR/scripts"; cp -a "$REPO/$SCRIPT" "$SR/$SCRIPT"
S="$SR/$SCRIPT"
mkdir -p "$T/fx"
for it in "${ITEMS[@]}"; do
  IFS='|' read -r src dst _mode _new old <<<"$it"
  mkdir -p "$SR/$(dirname "$src")"; cp -a "$REPO/$src" "$SR/$src"
  if [[ "$old" != absent ]]; then
    f="$T/fx/$(basename "$dst")"; printf '#!/bin/sh\n# installed before T-0035: %s\n' "$dst" > "$f"
    sed -i "s/|$old\"/|$(sha "$f")\"/" "$S"
  fi
done

# the reviewed home zone, byte for byte (its sha is the script's real ZONE_OLD_SHA pin)
cat > "$T/fx/home.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<zone>
  <short>Home</short>
  <description>For use in home areas. You mostly trust the other computers on networks to not harm your computer. Only selected incoming connections are accepted.</description>
  <service name="ssh"/>
  <service name="mdns"/>
  <service name="dhcpv6-client"/>
  <rule family="ipv4">
    <source mac="40:ED:CF:A3:59:21"/>
    <port port="6001-6010" protocol="udp"/>
    <accept/>
  </rule>
  <rule family="ipv4">
    <source address="10.0.0.0/24"/>
    <port port="1024-65535" protocol="udp"/>
    <accept/>
  </rule>
  <forward/>
</zone>
EOF
grep -q "ZONE_OLD_SHA=\"$(sha "$T/fx/home.xml")\"" "$S" && ok "the zone fixture is the reviewed file (real pin)" || bad "zone fixture does not match the pin"

RULE_OLD='rule family="ipv4" source address="10.0.0.0/24" port port="1024-65535" protocol="udp" accept'
RULE_NEW='rule family="ipv4" source address="10.0.0.0/24" port port="41641" protocol="udp" accept'
RULE_AIR='rule family="ipv4" source mac="40:ED:CF:A3:59:21" port port="6001-6010" protocol="udp" accept'
mkdir -p "$T/bin"
cat > "$T/bin/firewall-cmd" <<'EOF'
#!/bin/bash
X="$NYXUS_OS_ROOT/.."; RT="$X/fw-runtime"
echo "firewall-cmd $*" >> "$X/fw.log"
case "$1" in
  --state) [[ -e "$X/fw-running" ]]; exit ;;
  --reload)
    [[ -e "$X/fw-reload-fails" ]] && exit 1
    z="$NYXUS_OS_ROOT/etc/firewalld/zones/home.xml"
    { echo 'rule family="ipv4" source mac="40:ED:CF:A3:59:21" port port="6001-6010" protocol="udp" accept'
      p=$(awk '/10\.0\.0\.0\/24/ { f = 1 } f && /<port / { match($0, /port="[^"]*"/); print substr($0, RSTART + 6, RLENGTH - 7); exit }' "$z")
      echo "rule family=\"ipv4\" source address=\"10.0.0.0/24\" port port=\"$p\" protocol=\"udp\" accept"; } > "$RT"
    exit 0 ;;
esac
[[ "$1" == --zone=home ]] || exit 2
case "$2" in
  --add-rich-rule=*)    [[ -e "$X/fw-add-fails" ]] && exit 1; echo "${2#--add-rich-rule=}" >> "$RT" ;;
  --remove-rich-rule=*) grep -vxF -- "${2#--remove-rich-rule=}" "$RT" > "$RT.n"; mv "$RT.n" "$RT" ;;
  --query-rich-rule=*)  grep -qxF -- "${2#--query-rich-rule=}" "$RT"; exit ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$T/bin/firewall-cmd"

N=0
fresh_root() {   # a fresh fake root with every "old" file and the zone; firewalld running
  N=$((N+1)); W="$T/w$N"; R="$W/root"; mkdir -p "$R/usr/local/bin" "$R/usr/local/libexec" "$R/usr/share/polkit-1/actions" \
    "$R/etc/firewalld/zones" "$R/var/lib/nyxus"
  local it src dst mode new old
  for it in "${ITEMS[@]}"; do
    IFS='|' read -r src dst mode new old <<<"$it"
    [[ "$old" != absent ]] && install -m 0755 "$T/fx/$(basename "$dst")" "$R$dst"
  done
  cp "$T/fx/home.xml" "$R/etc/firewalld/zones/home.xml"
  printf '%s\n%s\n' "$RULE_AIR" "$RULE_OLD" > "$W/fw-runtime"
  touch "$W/fw-running"
}
run() { NYXUS_OS_ROOT="$R" NYXUS_P18_FIREWALL_CMD="$T/bin/firewall-cmd" bash "$S" "$@" > "$W/out" 2>&1; echo $?; }
tree() { (cd "$R" && find . -path ./var/lib/nyxus/owner-steps -prune -o -type f -print0 | sort -z | xargs -0 sha256sum); cat "$W/fw-runtime"; }
rt_has() { grep -qxF -- "$1" "$W/fw-runtime"; }

# ── usage and refusals ───────────────────────────────────────────────────────────────────────────────────────────
fresh_root
[[ $(run --apply --undo) == 2 ]] && ok "two modes: exit 2" || bad "two modes"
[[ $(run "") == 2 ]] && ok "empty mode: exit 2" || bad "empty mode"
[[ $(run --frobnicate) == 2 ]] && ok "unknown mode: exit 2" || bad "unknown mode"
rc=$(NYXUS_OS_ROOT=/ NYXUS_P18_FIREWALL_CMD="$T/bin/firewall-cmd" bash "$S" --dry-run > "$W/out" 2>&1; echo $?)
[[ $rc == 3 ]] && grep -q "not a fake root" "$W/out" && ok "NYXUS_OS_ROOT=/ refused" || bad "NYXUS_OS_ROOT=/ ($rc)"
rc=$(NYXUS_OS_ROOT="$R/../root/." NYXUS_P18_FIREWALL_CMD="$T/bin/firewall-cmd" bash "$S" --dry-run > "$W/out" 2>&1; echo $?)
[[ $rc == 0 ]] && ok "a non-canonical fake root is made canonical" || bad "canonical root ($rc)"
rc=$(NYXUS_OS_ROOT="$R" bash "$S" --dry-run > "$W/out" 2>&1; echo $?)
[[ $rc == 3 ]] && grep -q "NYXUS_P18_FIREWALL_CMD is not" "$W/out" && ok "fake root without the firewall stand-in refused" || bad "no stand-in ($rc)"
rc=$(env -u NYXUS_OS_ROOT NYXUS_P18_FIREWALL_CMD=/bin/true bash "$S" --dry-run > "$W/out" 2>&1; echo $?)
[[ $rc == 3 ]] && grep -q "test seam" "$W/out" && ok "a tool override on the real root refused" || bad "override on real root ($rc)"

# ── dry run changes nothing ──────────────────────────────────────────────────────────────────────────────────────
before=$(tree)
[[ $(run --dry-run) == 0 ]] && grep -q "would install 28 file(s) and narrow the home-zone UDP rule" "$W/out" \
  && ok "dry run: 28 files + the zone rule" || { bad "dry run"; cat "$W/out"; }
[[ "$(tree)" == "$before" && ! -e "$R/var/lib/nyxus/owner-steps" ]] && ok "dry run changed nothing" || bad "dry run changed something"

# ── apply ────────────────────────────────────────────────────────────────────────────────────────────────────────
rc=$(run --apply)
[[ $rc == 0 ]] && ok "apply: exit 0" || { bad "apply exit $rc"; cat "$W/out"; }
allok=1
for it in "${ITEMS[@]}"; do
  IFS='|' read -r src dst mode new old <<<"$it"
  [[ "$(sha "$R$dst")" == "$new" && "$(stat -c %a "$R$dst")" == "${mode#0}" ]] || { allok=0; echo "  $dst"; }
  [[ "$old" == absent || -f "$R/var/lib/nyxus/owner-steps/sec-p18-1218/backup$dst" ]] || { allok=0; echo "  no backup $dst"; }
done
(( allok )) && ok "apply: every target is the pinned new file with its mode; every replaced one backed up" || bad "apply: targets"
grep -q 'ZONE_NEW_SHA="'"$(sha "$R/etc/firewalld/zones/home.xml")"'"' "$S" && ok "zone file = the pinned new zone" || bad "zone file"
grep -q '<port port="41641" protocol="udp"/>' "$R/etc/firewalld/zones/home.xml" && grep -q '<port port="6001-6010" protocol="udp"/>' "$R/etc/firewalld/zones/home.xml" \
  && ok "zone: 41641/udp from the LAN, AirPlay rule kept" || bad "zone content"
rt_has "$RULE_NEW" && rt_has "$RULE_AIR" && ! rt_has "$RULE_OLD" && ok "runtime: new rule, AirPlay kept, old gone" || bad "runtime after apply"
a=$(grep -n -- "--add-rich-rule=$RULE_NEW" "$W/fw.log" | head -1 | cut -d: -f1); l=$(grep -n -- "--reload" "$W/fw.log" | head -1 | cut -d: -f1)
[[ -n "$a" && -n "$l" ]] && (( a < l )) && ok "runtime changed (line $a) before the reload from the new file (line $l)" || bad "order: runtime first ($a/$l)"
[[ $(wc -l < "$R/var/lib/nyxus/owner-steps/sec-p18-1218/installed") == 29 ]] && ok "installed list: 28 files + zone" || bad "installed list"
[[ $(run --apply) == 3 ]] && grep -q "already applied" "$W/out" && ok "second apply refused" || bad "second apply"
[[ $(run --dry-run) == 0 ]] && grep -q "would install 0 file(s)" "$W/out" && ok "dry run after apply: nothing left to do" || bad "dry run after apply"

# ── undo ─────────────────────────────────────────────────────────────────────────────────────────────────────────
rc=$(run --undo)
[[ $rc == 0 ]] && ok "undo: exit 0" || { bad "undo exit $rc"; cat "$W/out"; }
[[ "$(tree)" == "$before" ]] && ok "undo: every file and the runtime rules exactly as before apply" || bad "undo: tree differs"
ls -d "$R/var/lib/nyxus/owner-steps/sec-p18-1218.undone-"* > /dev/null 2>&1 && [[ ! -e "$R/var/lib/nyxus/owner-steps/sec-p18-1218" ]] \
  && ok "undo: state archived, not deleted" || bad "undo: archive"
[[ -f "$(ls -d "$R/var/lib/nyxus/owner-steps/sec-p18-1218.undone-"*)/removed-by-undo/usr/local/libexec/nyxus-logind-helper" ]] \
  && ok "undo: new files moved aside, not deleted" || bad "undo: moved aside"

# ── failure in the firewall step puts everything back ────────────────────────────────────────────────────────────
fresh_root; before=$(tree); touch "$W/fw-add-fails"
rc=$(run --apply)
[[ $rc == 4 ]] && ok "firewall add fails: exit 4" || { bad "firewall fail exit $rc"; cat "$W/out"; }
[[ "$(tree)" == "$before" ]] && ok "firewall add fails: every file and rule put back" || bad "put back after firewall failure"
ls -d "$R/var/lib/nyxus/owner-steps/sec-p18-1218.failed-"* > /dev/null 2>&1 && ok "failed run archived" || bad "failed archive"

fresh_root; before=$(tree); touch "$W/fw-reload-fails"
rc=$(run --apply)
[[ $rc == 4 && "$(tree)" == "$before" ]] && ok "reload fails after the zone write: exit 4, zone + runtime put back" || { bad "reload fail ($rc)"; cat "$W/out"; }

# ── firewalld not running: only the file ─────────────────────────────────────────────────────────────────────────
fresh_root; rm "$W/fw-running"
rc=$(run --apply)
[[ $rc == 0 ]] && grep -q '41641' "$R/etc/firewalld/zones/home.xml" && rt_has "$RULE_OLD" && ok "firewalld off: file written, runtime untouched" || bad "firewalld off ($rc)"

# ── refusals before any change ───────────────────────────────────────────────────────────────────────────────────
fresh_root; echo "edited by hand" >> "$R/usr/local/libexec/nyxus-pkg-helper"; before=$(tree)
[[ $(run --apply) == 3 && "$(tree)" == "$before" ]] && grep -q "not the version this was built on" "$W/out" && ok "a target changed since review: refused, nothing changed" || bad "changed target"
fresh_root; sed -i 's/6001-6010/6001-6011/' "$R/etc/firewalld/zones/home.xml"; before=$(tree)
[[ $(run --apply) == 3 && "$(tree)" == "$before" ]] && grep -q "home.xml is" "$W/out" && ok "zone edited since review: refused" || bad "zone edited"
fresh_root; echo "# drift" >> "$SR/libexec/nyxus-mac-root"; before=$(tree)
[[ $(run --apply) == 3 && "$(tree)" == "$before" ]] && grep -q "changed after review: re-pin" "$W/out" && ok "a payload changed after pinning: refused" || bad "payload drift"
cp -a "$REPO/libexec/nyxus-mac-root" "$SR/libexec/nyxus-mac-root"
fresh_root; mv "$R/usr/local/libexec" "$W/elsewhere"; ln -s "$W/elsewhere" "$R/usr/local/libexec"; before=$(tree)
[[ $(run --apply) == 3 ]] && grep -q "libexec is a symlink" "$W/out" && ok "symlinked libexec refused" || bad "symlinked dir"
fresh_root; mkdir -p "$R/var/lib/nyxus/owner-steps/sec-p18-1218/backup"; : > "$R/var/lib/nyxus/owner-steps/sec-p18-1218/applied"
[[ $(run --apply) == 3 ]] && grep -q "was cut off" "$W/out" && ok "cut-off earlier apply: refused with the way out" || bad "cut-off"
[[ $(run --undo) == 3 ]] && grep -q "was cut off" "$W/out" && ok "cut-off: undo refused too" || bad "cut-off undo"

# ── undo refuses a file changed after apply ──────────────────────────────────────────────────────────────────────
fresh_root; run --apply > /dev/null; echo "# local edit" >> "$R/usr/local/bin/nyxus-secboot"
[[ $(run --undo) == 3 ]] && grep -q "nyxus-secboot changed after --apply" "$W/out" && ok "undo refuses a file changed after apply" || bad "undo changed file"

# ── a dead stdout (| head) does not stop apply half way ──────────────────────────────────────────────────────────
fresh_root
NYXUS_OS_ROOT="$R" NYXUS_P18_FIREWALL_CMD="$T/bin/firewall-cmd" bash "$S" --apply 2> "$W/err" | head -c 1 > /dev/null
[[ -s "$R/var/lib/nyxus/owner-steps/sec-p18-1218/installed" ]] && rt_has "$RULE_NEW" && ok "apply through a closed pipe still finishes" || bad "dead pipe"

echo "== test-owner-sec-p18: $PASS passed, $FAILN failed"
(( FAILN == 0 ))
