#!/bin/bash
# install-a11y-input.sh install|undo — for the HEAD to run (needs sudo for the system service). Builders never run it.
#   Sticky/slow/bounce keys (nyxus-accesskeys) + Mono audio (nyxus-mono-audio), m-42 (r2: verify D6, D7, HF8).
# install:
#   1. ~/.local/bin/nyxus-accesskeys  <- scripts/nyxus_accesskeys.py  (the session side: `session`, `stop`, `status`)
#   2. (nothing to copy) nyxus-mono-audio ships with the system tools (repo bin/, on the image in
#      /usr/local/bin), because Settings > Accessibility starts it by name on every install. This script only
#      adds its line to the login conf (step 4). T-0049 / F-D3-07: it used to live only here, so an image
#      had the switch without the program.
#   3. (sudo) /usr/local/lib/nyxus/nyxus-accesskeys (root-owned copy the service runs),
#      /etc/systemd/system/nyxus-accesskeys.service (enabled + started; grabs nothing until a switch is on), and
#      /etc/tmpfiles.d/nyxus-accesskeys.conf: /run/nyxus-accesskeys, the one directory this user writes the switches to.
#      NO udev uaccess rule: the user never gets read access to the keyboards (D6). The service reads them as its
#      own dynamic user in the `input` group.
#   4. ~/.config/hypr/conf.d/nyxus-a11y-input.conf (two exec-once lines) + ONE `source =` line appended to hyprland.conf
# undo: stops and disables the service and renames every installed file to *.removed (nothing is deleted). It
#   takes ONLY the `source =` line (and the blank line written before it) back out of hyprland.conf, so later edits
#   survive (D7); the install-time backup is used only when the file is exactly backup + that line.
set -eu
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HOME/.local/bin"; HC="$HOME/.config/hypr"; CONF="$HC/hyprland.conf"
SRC='source = ~/.config/hypr/conf.d/nyxus-a11y-input.conf'
R="${NYXUS_A11Y_ROOT:-}"                                   # tests stage everything under a scratch root
LIB=$R/usr/local/lib/nyxus/nyxus-accesskeys
UNIT=$R/etc/systemd/system/nyxus-accesskeys.service
TMPF=$R/etc/tmpfiles.d/nyxus-accesskeys.conf
OLDRULE=$R/etc/udev/rules.d/71-nyxus-accesskeys.rules    # round 1 put a uaccess rule here; it must not stay
retire_old_rule() {
    if [ -e "$OLDRULE" ]; then
        sudo mv -f "$OLDRULE" "$OLDRULE.removed"
        sudo udevadm control --reload && sudo udevadm trigger --subsystem-match=input --action=change
    fi
}
case "${1:-}" in
install)
    mkdir -p "$BIN" "$HC/conf.d"                                              # HF8
    install -m755 "$HERE/nyxus_accesskeys.py" "$BIN/nyxus-accesskeys"
    sudo install -D -o root -g root -m755 "$HERE/nyxus_accesskeys.py" "$LIB"
    sudo install -o root -g root -m644 "$HERE/nyxus-accesskeys.service" "$UNIT"
    printf '# m-42: the session writes the sticky/slow/bounce switches here; nyxus-accesskeys.service reads them\nd /run/nyxus-accesskeys 0755 %s %s -\n' \
        "$(id -u)" "$(id -g)" | sudo tee "$TMPF" >/dev/null
    sudo systemd-tmpfiles --create "$TMPF"
    retire_old_rule
    sudo systemctl daemon-reload
    sudo systemctl enable --now nyxus-accesskeys.service
    cat > "$HC/conf.d/nyxus-a11y-input.conf" <<'C'
# m-42: the session side of the key filter (sticky/slow/bounce keys) and mono audio, at every login. Both do
# nothing while their Settings > Accessibility switches are off.
exec-once = nyxus-accesskeys session
exec-once = sh -c 'sleep 6; nyxus-mono-audio apply'
C
    [ -f "$CONF" ] || { echo "no $CONF" >&2; exit 1; }
    grep -qxF "$SRC" "$CONF" || { cp -p "$CONF" "$CONF.bak-a11y-input"; printf '\n%s\n' "$SRC" >> "$CONF"; }
    echo "installed. The service runs now; the session side starts at the next login (or: nyxus-accesskeys session &)";;
undo)
    sudo systemctl disable --now nyxus-accesskeys.service || true
    for f in "$UNIT" "$TMPF" "$LIB"; do [ -e "$f" ] && sudo mv -f "$f" "$f.removed"; done
    sudo systemctl daemon-reload || true
    retire_old_rule
    if [ -f "$CONF" ]; then
        # D7: take out only our line. The backup is restored only when nothing else changed since install.
        if [ -f "$CONF.bak-a11y-input" ] && cmp -s "$CONF" <(cat "$CONF.bak-a11y-input"; printf '\n%s\n' "$SRC"); then
            cp -p "$CONF.bak-a11y-input" "$CONF"
        else
            python3 -I - "$CONF" "$SRC" <<'P'
import sys
path, src = sys.argv[1], sys.argv[2]
lines = open(path).read().split("\n")
out = []
for ln in lines:
    if ln == src:
        if out and out[-1] == "":
            out.pop()                      # the blank line install wrote before it
        continue
    out.append(ln)
with open(path, "r+") as f:                # in place: keeps the inode, owner and mode
    f.write("\n".join(out)); f.truncate()
P
        fi
    fi
    mv -f "$HC/conf.d/nyxus-a11y-input.conf" "$HC/conf.d/nyxus-a11y-input.conf.removed" 2>/dev/null || true
    "$BIN/nyxus-accesskeys" stop 2>/dev/null || true
    "$BIN/nyxus-mono-audio" off 2>/dev/null || true
    mv -f "$BIN/nyxus-accesskeys" "$BIN/nyxus-accesskeys.removed" 2>/dev/null || true
    # only a copy an OLDER run of this script put in ~/.local/bin is switched off and moved aside; the program
    # itself now ships with the system tools and stays
    mv -f "$BIN/nyxus-mono-audio" "$BIN/nyxus-mono-audio.removed" 2>/dev/null || true
    echo "undone (files renamed .removed, not deleted)";;
*) echo "usage: install-a11y-input.sh install|undo" >&2; exit 2;;
esac
