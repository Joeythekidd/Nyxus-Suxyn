#!/usr/bin/env bash
# install-q034.sh — Network (Q-034): the portal-watch tweak, the firewalld service for Nearby Share and
# the dedicated home zone it may be opened in.
#   sudo bash scripts/install-q034.sh [--root DIR]      install (DIR = a sandbox root for tests; default /)
#   sudo bash scripts/install-q034.sh --undo [--root DIR]
# It installs three files and nothing else. It never runs firewall-cmd, nmcli or systemctl: the zone
# choice is the person's, printed as separate steps. It keeps what it replaces under
# <root>/var/lib/nyxus/q034-undo/ and never deletes: undo MOVES files back or aside.
# Stale-copy guard: it refuses to replace a portal watcher that is not the exact version it was built
# against (or this one), so it can never roll back a newer or hand-patched watcher. Undo has the same
# guard the other way round: it puts the old watcher back only while the installed one is still the
# exact file this script installed (sha recorded at install), and it KEEPS that file (copied aside
# under a fresh name) before restoring. Nothing is ever overwritten in the undo folder either: every
# kept file gets a name that is free at that moment (stamp + counter), so two runs in the same second
# can not collide. A nyxus-home.xml zone that was there BEFORE install is the person's: install keeps
# it and undo leaves it in place (only the zone this script installed, unchanged since, is moved aside).
set -eu
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT=""; UNDO=0
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:?--root needs a directory}"; shift 2 ;;
    --undo) UNDO=1; shift ;;
    *) echo "usage: $0 [--undo] [--root DIR]" >&2; exit 2 ;;
  esac
done
ROOT="${ROOT%/}"
if [ -z "$ROOT" ] && [ "$(id -u)" != 0 ]; then echo "run as root (sudo bash $0)" >&2; exit 1; fi
# the watcher this change was built on (nyxus/main-1204 bin/nyxus-portal-watch); a sandbox may name its own
BASE_SHA="0b2665cdb5c099ee0858c335ecbd44a2114b1a13c401fc4cd4fa8a7b846ddac2"
if [ -n "$ROOT" ] && [ -n "${NYXUS_Q034_BASE_SHA:-}" ]; then BASE_SHA="$NYXUS_Q034_BASE_SHA"; fi
SVC="$ROOT/etc/firewalld/services/nyxus-nearby.xml"
ZONE="$ROOT/etc/firewalld/zones/nyxus-home.xml"
ZONES="$ROOT/etc/firewalld/zones"
BIN="$ROOT/usr/local/bin/nyxus-portal-watch"
UND="$ROOT/var/lib/nyxus/q034-undo"
NMDIR="$ROOT/etc/NetworkManager/system-connections"
sha() { sha256sum "$1" | cut -d' ' -f1; }
STAMP="$(date +%Y%m%d-%H%M%S)"
# free NAME: a path in the undo folder that does not exist yet: NAME, else NAME.<stamp>, else NAME.<stamp>.<n>
free() {
  local base="$UND/$1" n=1
  if [ -e "$base" ] || [ -L "$base" ]; then case "$1" in *."$STAMP") ;; *) base="$UND/$1.$STAMP" ;; esac; fi
  local dst="$base"
  while [ -e "$dst" ] || [ -L "$dst" ]; do dst="$base.$n"; n=$((n+1)); done
  printf '%s\n' "$dst"
}
# aside SRC NAME: move SRC into the undo folder under a free name (never overwrite: mv -n, then checked)
aside() {
  local dst; dst="$(free "$2")"
  mv -n "$1" "$dst" && [ -e "$dst" ] && [ ! -e "$1" ] || { echo "could not move $1 aside without overwriting; stopped" >&2; exit 6; }
  echo "moved aside: $1 -> $dst"
}
# keep SRC NAME: copy SRC into the undo folder under a free name (cp -n, then checked)
keep() {
  local dst; dst="$(free "$2")"
  cp -pn "$1" "$dst" && cmp -s "$1" "$dst" || { echo "could not keep a copy of $1; stopped" >&2; exit 6; }
  echo "kept: $1 as $dst"
}
ZONE_REC="$UND/nyxus-home.xml.installed.sha256"

if [ "$UNDO" = 1 ]; then
  # the zone comes out only if THIS script installed it and nobody changed it since; a zone that was
  # there before install (or was edited after) is the person's and stays where it is
  ZONE_OURS=0
  if [ -f "$ZONE" ] && [ -f "$ZONE_REC" ] && [ "$(sha "$ZONE")" = "$(cut -d' ' -f1 "$ZONE_REC")" ]; then ZONE_OURS=1; fi
  # ORDER MATTERS: a zone or a network profile that still uses Nearby Share's service or zone would make
  # the next `firewall-cmd --reload` fail. Those come out first, by hand; until then undo refuses.
  blockers=""
  if [ -d "$ZONES" ]; then
    for z in "$ZONES"/*.xml; do
      [ -f "$z" ] || continue
      [ "$z" = "$ZONE" ] && continue
      if grep -q '<service name="nyxus-nearby"/>' "$z"; then blockers="$blockers zone:$(basename "$z" .xml)"; fi
    done
  fi
  if [ -d "$NMDIR" ] && [ "$ZONE_OURS" = 1 ]; then
    for c in "$NMDIR"/*; do
      [ -f "$c" ] || continue
      if grep -q '^zone=nyxus-home$' "$c"; then blockers="$blockers profile:$(basename "$c")"; fi
    done
  fi
  if [ -n "$blockers" ]; then
    echo "undo refused: still in use by$blockers" >&2
    echo "Do these first, then run --undo again:" >&2
    for b in $blockers; do
      case "$b" in
        zone:*) echo "  sudo firewall-cmd --permanent --zone=${b#zone:} --remove-service=nyxus-nearby" >&2 ;;
        profile:*) echo "  sudo nmcli connection modify \"<the profile stored in ${b#profile:}>\" connection.zone \"\"" >&2 ;;
      esac
    done
    echo "  sudo firewall-cmd --reload" >&2
    exit 3
  fi
  # stale-copy guard, undo side: the watcher must still be the exact file this script installed
  INSTALLED=""
  if [ -f "$UND/nyxus-portal-watch.installed.sha256" ]; then INSTALLED="$(cut -d' ' -f1 "$UND/nyxus-portal-watch.installed.sha256")"
  else INSTALLED="$(sha "$HERE/bin/nyxus-portal-watch")"; fi
  if [ -f "$BIN" ] && [ -f "$UND/nyxus-portal-watch.before" ] && [ "$(sha "$BIN")" != "$INSTALLED" ]; then
    echo "undo refused: $BIN changed since this script installed it (sha256 $(sha "$BIN"))." >&2
    echo "It may be newer or patched by hand; putting the old copy back would undo that. Nothing was changed." >&2
    echo "The old copy stays at $UND/nyxus-portal-watch.before if you want it by hand." >&2
    exit 5
  fi
  mkdir -p "$UND"
  if [ "$ZONE_OURS" = 1 ]; then
    aside "$ZONE" nyxus-home.xml.removed
    aside "$ZONE_REC" nyxus-home.xml.installed.sha256.undone
  elif [ -f "$ZONE" ]; then
    echo "kept: $ZONE (it was there before install, or was changed since; yours stays)"
  fi
  [ -f "$SVC" ] && aside "$SVC" nyxus-nearby.xml.removed
  if [ -f "$UND/nyxus-nearby.xml.before" ] && [ ! -e "$SVC" ]; then
    mv -n "$UND/nyxus-nearby.xml.before" "$SVC" && echo "restored: $SVC (the one that was there before install)"
  fi
  if [ -f "$UND/nyxus-portal-watch.before" ]; then
    [ -f "$BIN" ] && keep "$BIN" "nyxus-portal-watch.q034.$STAMP"
    cp -p "$UND/nyxus-portal-watch.before" "$BIN.q034-undo.$$" && mv "$BIN.q034-undo.$$" "$BIN" && echo "restored: $BIN"
    aside "$UND/nyxus-portal-watch.before" "nyxus-portal-watch.before.restored"
    [ -f "$UND/nyxus-portal-watch.installed.sha256" ] && aside "$UND/nyxus-portal-watch.installed.sha256" "nyxus-portal-watch.installed.sha256.undone"
  fi
  echo "undo done (nothing deleted). Then: sudo firewall-cmd --reload"
  echo "and, as yourself (not root): systemctl --user restart nyxus-portal-watch"
  exit 0
fi

NEW_SHA="$(sha "$HERE/bin/nyxus-portal-watch")"
if [ -f "$BIN" ]; then
  CUR="$(sha "$BIN")"
  if [ "$CUR" != "$BASE_SHA" ] && [ "$CUR" != "$NEW_SHA" ]; then
    echo "refused: $BIN is not the version this change was built on (sha256 $CUR)." >&2
    echo "It may be newer or patched by hand; installing would undo that. Nothing was changed." >&2
    exit 4
  fi
fi
mkdir -p "$UND" "$(dirname "$SVC")" "$(dirname "$ZONE")" "$(dirname "$BIN")"
if [ -f "$BIN" ] && [ ! -f "$UND/nyxus-portal-watch.before" ] && [ "$(sha "$BIN")" != "$NEW_SHA" ]; then cp -p "$BIN" "$UND/nyxus-portal-watch.before"; fi
install -m 755 "$HERE/bin/nyxus-portal-watch" "$BIN"
REC="$UND/nyxus-portal-watch.installed.sha256"
if [ -f "$REC" ] && [ "$(cut -d' ' -f1 "$REC")" != "$NEW_SHA" ]; then aside "$REC" nyxus-portal-watch.installed.sha256.old; fi
[ -f "$REC" ] || echo "$NEW_SHA  nyxus-portal-watch" > "$REC"
# a service file of the same name that is not ours is kept (moved aside, put back on undo), never overwritten
if [ -f "$SVC" ] && ! cmp -s "$SVC" "$HERE/packaging/nyxus-nearby/nyxus-nearby.xml"; then
  if [ -e "$UND/nyxus-nearby.xml.before" ]; then aside "$SVC" nyxus-nearby.xml.before; else mv -n "$SVC" "$UND/nyxus-nearby.xml.before" && echo "kept: the earlier $SVC as $UND/nyxus-nearby.xml.before"; fi
fi
install -m 644 "$HERE/packaging/nyxus-nearby/nyxus-nearby.xml" "$SVC"
if [ -f "$ZONE" ] && [ -f "$ZONE_REC" ] && [ "$(sha "$ZONE")" = "$(cut -d' ' -f1 "$ZONE_REC")" ]; then
  echo "kept: $ZONE (installed by an earlier run, unchanged)"
elif [ -f "$ZONE" ]; then
  # there before install (shipped-identical or not): the person's file. Not replaced, not recorded as ours,
  # so undo leaves it in place
  echo "kept: $ZONE (it was already there; yours stays, and undo leaves it)"
else
  install -m 644 "$HERE/packaging/nyxus-nearby/nyxus-home.xml" "$ZONE"
  echo "$(sha "$ZONE")  nyxus-home.xml" > "$ZONE_REC"
fi
echo "installed: $BIN"
echo "installed: $SVC"
echo "installed: $ZONE"
echo
echo "NEXT, as yourself (not root), so the running watcher picks up the change:"
echo "  systemctl --user restart nyxus-portal-watch"
echo
DEF="$(sed -n 's/^DefaultZone=//p' "$ROOT/etc/firewalld/firewalld.conf" 2>/dev/null | head -n1)"
echo "Nearby Share and the firewall (firewalld): YOUR decision. Nothing below has been run."
echo "  Default zone here: ${DEF:-unknown}. Every network without a zone of its own is in it."
echo "  Never add nyxus-nearby to the default zone or to public: port 53317 would be open on every"
echo "  hotel, airport and cafe network whenever Nearby Share is switched on."
echo "  To receive at home, put ONLY the home network's profile into the dedicated zone nyxus-home"
echo "  (mDNS, DHCPv6 and Nearby Share; no ssh):"
echo "    nmcli -t -f NAME,TYPE connection show                 # find the home Wi-Fi profile's name"
echo "    sudo nmcli connection modify \"<home Wi-Fi profile>\" connection.zone nyxus-home"
echo "    sudo firewall-cmd --reload"
if [ -n "$DEF" ] && [ -f "$ZONES/$DEF.xml" ]; then
  n="$(grep -c '<rule' "$ZONES/$DEF.xml" || true)"
  if [ "${n:-0}" -gt 0 ]; then
    echo "  Note: zone $DEF has $n rule(s) of your own. If the home network needs any of them, copy them"
    echo "  into nyxus-home before moving the profile (see $ZONES/$DEF.xml)."
  fi
fi
if [ -f "$ZONES/trusted.xml" ] && grep -q 'tailscale0' "$ZONES/trusted.xml"; then
  echo "  Note: tailscale0 is in the trusted zone, so devices on your tailnet reach Nearby Share whenever"
  echo "  it is on (they still get the Accept prompt)."
fi
echo "  Undo, in this order: sudo nmcli connection modify \"<home Wi-Fi profile>\" connection.zone \"\""
echo "                       sudo firewall-cmd --reload"
echo "                       sudo bash $0 --undo"
