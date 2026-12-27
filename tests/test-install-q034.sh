#!/usr/bin/env bash
# tests/test-install-q034.sh — install / undo into a SANDBOX ROOT. Never touches the real system.
# SEALED PATH: a stand-in directory ONLY. The few plain tools the script needs are linked in by name;
# every privileged or system tool is a stand-in that records the call and fails. /usr/bin is never on
# PATH, and the sandbox lives under the user's state dir (not /tmp).
set -eu
HERE="$(cd "$(dirname "$0")/.." && pwd)"
BASE="${NYXUS_TEST_TMP:-${XDG_STATE_HOME:-$HOME/.local/state}/nyxus-tests}"
mkdir -p "$BASE"
T="$(mktemp -d -p "$BASE" q034.XXXXXX)"; trap 'echo "(sandbox kept at $T)"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
STUB="$T/stub"; mkdir -p "$STUB"
for tool in bash id mkdir mv cp install dirname cat grep sha256sum cut sed head cmp python3 chmod basename date ls; do
  real="$(command -v "$tool")" || fail "test needs $tool"
  ln -s "$real" "$STUB/$tool"
done
for priv in sudo pkexec run0 doas systemctl firewall-cmd nmcli rfkill busctl gdbus paccache pacman flatpak paru yay bluetoothctl; do
  printf '#!/bin/sh\necho "%s $*" >> "%s/priv-calls"\nexit 97\n' "$priv" "$T" > "$STUB/$priv"; chmod 755 "$STUB/$priv"
done
export PATH="$STUB"
run() { bash "$HERE/scripts/install-q034.sh" "$@"; }
sha() { sha256sum "$1" | cut -d' ' -f1; }

R="$T/root"; mkdir -p "$R/usr/local/bin" "$R/etc/firewalld/zones" "$R/etc/NetworkManager/system-connections"
printf 'DefaultZone=public\n' > "$R/etc/firewalld/firewalld.conf"
printf '<zone><service name="dhcpv6-client"/><rule family="ipv4"><accept/></rule></zone>\n' > "$R/etc/firewalld/zones/public.xml"
printf '<zone target="ACCEPT"><interface name="tailscale0"/></zone>\n' > "$R/etc/firewalld/zones/trusted.xml"
echo "OLD-WATCH" > "$R/usr/local/bin/nyxus-portal-watch"; chmod 755 "$R/usr/local/bin/nyxus-portal-watch"
NYXUS_Q034_BASE_SHA="$(sha "$R/usr/local/bin/nyxus-portal-watch")"
export NYXUS_Q034_BASE_SHA

# stale-copy guard: a watcher that is neither the base nor this version is never replaced
echo "HAND-PATCHED" > "$T/patched"; cp "$T/patched" "$R/usr/local/bin/nyxus-portal-watch"
set +e; run --root "$R" >"$T/out0" 2>&1; rc=$?; set -e
[ "$rc" = 4 ] || fail "a hand-patched watcher was not refused (rc=$rc)"
[ "$(cat "$R/usr/local/bin/nyxus-portal-watch")" = "HAND-PATCHED" ] || fail "refused install still changed the watcher"
[ ! -e "$R/etc/firewalld/services/nyxus-nearby.xml" ] || fail "refused install still wrote the service"
echo "OLD-WATCH" > "$R/usr/local/bin/nyxus-portal-watch"

run --root "$R" >"$T/out1" || fail "install failed"
grep -q "shell_owns_portal" "$R/usr/local/bin/nyxus-portal-watch" || fail "new watcher not installed"
[ -x "$R/usr/local/bin/nyxus-portal-watch" ] || fail "watcher not executable"
python3 -I - "$R/etc/firewalld/services/nyxus-nearby.xml" "$R/etc/firewalld/zones/nyxus-home.xml" <<'PY' || fail "service/zone xml invalid"
import sys, xml.etree.ElementTree as ET
r = ET.parse(sys.argv[1]).getroot()
assert r.tag == "service"
ports = sorted((p.get("protocol"), p.get("port")) for p in r.findall("port"))
assert ports == [("tcp", "53317"), ("udp", "53317")], ports
z = ET.parse(sys.argv[2]).getroot()
assert z.tag == "zone"
assert sorted(s.get("name") for s in z.findall("service")) == ["dhcpv6-client", "kdeconnect", "mdns", "nyxus-nearby"]
assert not z.findall("port") and not z.findall("rule") and z.get("target") == "default"
PY
[ "$(cat "$R/var/lib/nyxus/q034-undo/nyxus-portal-watch.before")" = "OLD-WATCH" ] || fail "previous watcher not kept"
grep -q "systemctl --user restart nyxus-portal-watch" "$T/out1" || fail "watcher restart step not printed"
grep -q "connection.zone nyxus-home" "$T/out1" || fail "dedicated-zone step not printed"
grep -q "Default zone here: public" "$T/out1" || fail "default zone not reported"
grep -q "zone public has 1 rule" "$T/out1" || fail "own rules in the default zone not flagged"
grep -q "tailscale0 is in the trusted zone" "$T/out1" || fail "tailnet exposure not flagged"
if grep -E -- "--zone=(public|home) +--add-service|--add-service=nyxus-nearby" "$T/out1"; then fail "prints an add-service into a shared zone"; fi
# the script only PRINTS these: with every "quoted" string and every comment removed, none is left
ran="$(sed -e 's/"[^"]*"//g' -e 's/#.*$//' "$HERE/scripts/install-q034.sh" | grep -nE '(firewall-cmd|nmcli|systemctl)' || true)"
[ -z "$ran" ] || fail "script must not RUN firewall-cmd/nmcli/systemctl: $ran"
# a second install keeps the FIRST backup (never overwrites the original)
run --root "$R" >/dev/null || fail "reinstall failed"
[ "$(cat "$R/var/lib/nyxus/q034-undo/nyxus-portal-watch.before")" = "OLD-WATCH" ] || fail "reinstall overwrote the backup"

# undo ORDER: refused while a zone uses the service or a profile uses the zone
cp "$R/etc/firewalld/zones/public.xml" "$T/public.orig"
printf '<zone><service name="nyxus-nearby"/></zone>\n' > "$R/etc/firewalld/zones/public.xml"
printf '[connection]\nid=Home\nzone=nyxus-home\n' > "$R/etc/NetworkManager/system-connections/Home.nmconnection"
set +e; run --undo --root "$R" >"$T/out2" 2>&1; rc=$?; set -e
[ "$rc" = 3 ] || fail "undo did not refuse while still in use (rc=$rc)"
grep -q -- "--zone=public --remove-service=nyxus-nearby" "$T/out2" || fail "undo did not say which zone rule comes out first"
grep -q "connection.zone" "$T/out2" || fail "undo did not say which profile comes out first"
[ -f "$R/etc/firewalld/services/nyxus-nearby.xml" ] || fail "refused undo still moved the service"
cp "$T/public.orig" "$R/etc/firewalld/zones/public.xml"
mv "$R/etc/NetworkManager/system-connections/Home.nmconnection" "$T/Home.nmconnection.kept"

# Q-034c: undo refuses while the installed watcher was changed since (stale copy), and changes nothing
cp "$R/usr/local/bin/nyxus-portal-watch" "$T/installed.copy"
echo "NEWER-WATCH" > "$R/usr/local/bin/nyxus-portal-watch"
set +e; run --undo --root "$R" >"$T/out2b" 2>&1; rc=$?; set -e
[ "$rc" = 5 ] || fail "undo over a newer watcher was not refused (rc=$rc)"
[ "$(cat "$R/usr/local/bin/nyxus-portal-watch")" = "NEWER-WATCH" ] || fail "refused undo still changed the watcher"
[ -f "$R/etc/firewalld/services/nyxus-nearby.xml" ] || fail "refused undo still moved the service"
cp "$T/installed.copy" "$R/usr/local/bin/nyxus-portal-watch"
# an earlier undo left a .removed file: it must never be overwritten
echo "EARLIER" > "$R/var/lib/nyxus/q034-undo/nyxus-nearby.xml.removed"

run --undo --root "$R" >"$T/out3" || fail "undo failed"
[ "$(cat "$R/var/lib/nyxus/q034-undo/nyxus-nearby.xml.removed")" = "EARLIER" ] || fail "undo overwrote an earlier moved-aside file"
compgen -G "$R/var/lib/nyxus/q034-undo/nyxus-nearby.xml.removed.*" >/dev/null || fail "service file not moved aside under a fresh name"
kept="$(compgen -G "$R/var/lib/nyxus/q034-undo/nyxus-portal-watch.q034.*" | head -n1 || true)"
kept="${kept##*/}"
[ -n "$kept" ] || fail "undo did not keep the installed (current) watcher"
cmp -s "$R/var/lib/nyxus/q034-undo/$kept" "$T/installed.copy" || fail "kept watcher is not the installed one"
[ "$(cat "$R/usr/local/bin/nyxus-portal-watch")" = "OLD-WATCH" ] || fail "watcher not restored"
[ ! -e "$R/etc/firewalld/services/nyxus-nearby.xml" ] || fail "service file still there"
[ ! -e "$R/etc/firewalld/zones/nyxus-home.xml" ] || fail "zone file still there"
[ -f "$R/var/lib/nyxus/q034-undo/nyxus-nearby.xml.removed" ] || fail "service file was deleted instead of moved"
[ -f "$R/var/lib/nyxus/q034-undo/nyxus-portal-watch.before.restored" ] || fail "the restored backup was not kept"
[ -f "$R/var/lib/nyxus/q034-undo/nyxus-home.xml.removed" ] || fail "zone file was deleted instead of moved"
grep -q "systemctl --user restart nyxus-portal-watch" "$T/out3" || fail "undo does not say to restart the watcher"
# Q-034c D8 (verifier V4): install / undo / install / undo in the SAME second never overwrites a kept file
mkdir -p "$T/cyc"; R2="$T/cyc/root"; mkdir -p "$R2/usr/local/bin" "$R2/etc/firewalld/zones"
printf 'DefaultZone=public\n' > "$R2/etc/firewalld/firewalld.conf"
echo "OLD-WATCH" > "$R2/usr/local/bin/nyxus-portal-watch"
U2="$R2/var/lib/nyxus/q034-undo"
run --root "$R2" >/dev/null || fail "cycle install 1"
run --undo --root "$R2" >/dev/null || fail "cycle undo 1"
k1="$(compgen -G "$U2/nyxus-portal-watch.q034.*" | head -n1 || true)"; k1="${k1##*/}"; [ -n "$k1" ] || fail "cycle 1 kept nothing"
echo "MARK" >> "$U2/$k1"
run --root "$R2" >/dev/null || fail "cycle install 2"
run --undo --root "$R2" >/dev/null || fail "cycle undo 2"
run --root "$R2" >/dev/null || fail "cycle install 3"
run --undo --root "$R2" >/dev/null || fail "cycle undo 3"
grep -q MARK "$U2/$k1" || fail "a later undo overwrote the kept watcher $k1"
mapfile -t _w < <(compgen -G "$U2/nyxus-portal-watch.q034.*" || true)
[ "${#_w[@]}" = 3 ] || fail "three undos must keep three watchers: $(printf '%s ' "$U2"/*)"
mapfile -t _z < <(compgen -G "$U2/nyxus-home.xml.removed*" || true)
[ "${#_z[@]}" = 3 ] || fail "three undos must keep three zones aside"
[ "$(cat "$R2/usr/local/bin/nyxus-portal-watch")" = "OLD-WATCH" ] || fail "cycle: watcher not restored"

# Q-034c D8 (verifier V5): the person's own nyxus-home.xml (there before install) stays through install AND undo
R3="$T/own/root"; mkdir -p "$R3/usr/local/bin" "$R3/etc/firewalld/zones" "$R3/etc/firewalld/services" "$R3/etc/NetworkManager/system-connections"
printf 'DefaultZone=public\n' > "$R3/etc/firewalld/firewalld.conf"
echo "OLD-WATCH" > "$R3/usr/local/bin/nyxus-portal-watch"
echo '<zone><service name="ssh"/></zone>' > "$R3/etc/firewalld/zones/nyxus-home.xml"
echo '<service><port protocol="tcp" port="1"/></service>' > "$R3/etc/firewalld/services/nyxus-nearby.xml"
run --root "$R3" >"$T/own-i.out" || fail "own-zone install"
grep -q "kept: .*nyxus-home.xml" "$T/own-i.out" || fail "install did not say the own zone stays"
grep -q 'name="ssh"' "$R3/etc/firewalld/zones/nyxus-home.xml" || fail "install replaced the own zone"
[ "$(cat "$R3/var/lib/nyxus/q034-undo/nyxus-nearby.xml.before")" = '<service><port protocol="tcp" port="1"/></service>' ] || fail "an earlier service file was not kept"
# a profile in the person's own zone does not block undo (the zone is not ours to remove)
printf '[connection]\nid=Home\nzone=nyxus-home\n' > "$R3/etc/NetworkManager/system-connections/Home.nmconnection"
run --undo --root "$R3" >"$T/own-u.out" 2>&1 || fail "own-zone undo failed: $(cat "$T/own-u.out")"
grep -q 'name="ssh"' "$R3/etc/firewalld/zones/nyxus-home.xml" || fail "undo moved the own zone away"
if compgen -G "$R3/var/lib/nyxus/q034-undo/nyxus-home.xml.removed*" >/dev/null; then fail "undo moved the own zone aside"; fi
[ "$(cat "$R3/etc/firewalld/services/nyxus-nearby.xml")" = '<service><port protocol="tcp" port="1"/></service>' ] || fail "undo did not put the earlier service file back"
# a zone this script installed but the person edited later is also theirs
R4="$T/edit/root"; mkdir -p "$R4/usr/local/bin" "$R4/etc/firewalld/zones"; printf 'DefaultZone=public\n' > "$R4/etc/firewalld/firewalld.conf"
echo "OLD-WATCH" > "$R4/usr/local/bin/nyxus-portal-watch"
run --root "$R4" >/dev/null || fail "edit install"
echo '<!-- mine -->' >> "$R4/etc/firewalld/zones/nyxus-home.xml"
run --undo --root "$R4" >/dev/null || fail "edit undo"
grep -q "mine" "$R4/etc/firewalld/zones/nyxus-home.xml" || fail "undo moved away a zone edited after install"

# without --root and without root: refuses
if [ "$(id -u)" != 0 ]; then run >/dev/null 2>&1 && fail "ran without root and without a sandbox"; fi
[ ! -s "$T/priv-calls" ] || fail "a privileged stand-in was called: $(cat "$T/priv-calls")"
echo "test-install-q034: PASS (privileged stand-ins called: 0)"
