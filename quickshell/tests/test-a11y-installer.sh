#!/bin/bash
# test-a11y-installer.sh WORKDIR — runs scripts/install-a11y-input.sh fully staged (m-42, verify D6/D7/HF8).
# A scratch HOME and a scratch root; sudo, systemctl, udevadm and systemd-tmpfiles are stubs that log and never touch
# the system (sudo strips -o/-g and moves any /etc, /usr/local or /run path under the scratch root). pkexec is a stub
# that fails, so nothing can reach polkit.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; INST="$HERE/../scripts/install-a11y-input.sh"
W="${1:?usage: test-a11y-installer.sh WORKDIR}"; mkdir -p "$W"; W="$(cd "$W" && pwd)"
FR="$W/root"; ST="$W/stub"; LOG="$W/calls.log"; : > "$LOG"
mkdir -p "$ST" "$FR"
cat > "$ST/sudo" <<S
#!/bin/bash
echo "sudo \$*" >> "$LOG"
a=(); skip=0
for x in "\$@"; do
  if [ \$skip = 1 ]; then skip=0; continue; fi
  case "\$x" in -o|-g) skip=1; continue;; /etc/*|/usr/local/*|/run/*) x="$FR\$x";; esac
  case "\$x" in "$FR"/*) mkdir -p "\$(dirname "\$x")";; esac
  a+=("\$x")
done
exec "\${a[@]}"
S
for t in systemctl udevadm systemd-tmpfiles pactl pw-loopback; do printf '#!/bin/bash\necho "%s $*" >> "%s"\n' "$t" "$LOG" > "$ST/$t"; done
printf '#!/bin/bash\necho BLOCKED >&2; exit 126\n' > "$ST/pkexec"
chmod +x "$ST"/*
mkdir -p "$W/rt"; chmod 700 "$W/rt"
export PATH="$ST:$PATH" NYXUS_A11Y_ROOT="$FR" XDG_RUNTIME_DIR="$W/rt"
unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_DATA_HOME WAYLAND_DISPLAY
FAIL=0; ok(){ echo "PASS $*"; }; bad(){ echo "FAIL $*"; FAIL=1; }
fresh_home() {   # $1 = with conf.d (1/0)
    export HOME="$W/home-$RANDOM"; mkdir -p "$HOME/.config/hypr"
    [ "$1" = 1 ] && mkdir -p "$HOME/.config/hypr/conf.d" "$HOME/.local/bin"
    printf '# user config\nmonitor = , preferred, auto, 1\nsource = ~/.config/hypr/mine.conf\n' > "$HOME/.config/hypr/hyprland.conf"
    cp -p "$HOME/.config/hypr/hyprland.conf" "$W/pristine.conf"
}
SRC='source = ~/.config/hypr/conf.d/nyxus-a11y-input.conf'

# 1. install
fresh_home 1
bash "$INST" install > "$W/install.out" 2>&1 && ok "install succeeds" || bad "install failed: $(tail -2 "$W/install.out")"
# 2. D6: no uaccess anywhere, the service is hardened and runs as its own user in `input`
if grep -rqs uaccess "$FR/etc" 2>&1; then bad "a uaccess rule was installed: $(grep -rls uaccess "$FR/etc")"; else ok "no uaccess rule installed (the user never gets read access to keyboards)"; fi
U="$FR/etc/systemd/system/nyxus-accesskeys.service"
if [ -f "$U" ]; then
    for l in DynamicUser=yes 'SupplementaryGroups=input nyxus-uinput' 'DeviceAllow=char-input r' 'DeviceAllow=/dev/uinput rw' \
             NoNewPrivileges=yes ProtectSystem=strict ProtectHome=yes PrivateNetwork=yes; do
        grep -qxF "$l" "$U" || bad "unit lacks $l"; done
    ok "unit has DynamicUser, input/nyxus-uinput groups, DeviceAllow, NoNewPrivileges, ProtectSystem/Home, PrivateNetwork"
else bad "no system unit installed"; fi
grep -q "^d /run/nyxus-accesskeys 0755 $(id -u) $(id -g) -$" "$FR/etc/tmpfiles.d/nyxus-accesskeys.conf" 2>&1 \
    && ok "tmpfiles: /run/nyxus-accesskeys owned by the seat user (the only thing it writes)" || bad "tmpfiles line wrong/missing"
grep -q "enable --now nyxus-accesskeys.service" "$LOG" && ok "service enabled + started" || bad "service not enabled"
grep -qxF 'exec-once = nyxus-accesskeys session' "$HOME/.config/hypr/conf.d/nyxus-a11y-input.conf" 2>&1 \
    && ok "session side starts from Hyprland" || bad "session exec-once missing"
# 3. idempotent
bash "$INST" install >/dev/null 2>&1
n=$(grep -cxF "$SRC" "$HOME/.config/hypr/hyprland.conf"); [ "$n" = 1 ] && ok "install twice: one source line" || bad "install twice: $n source lines"
# 4. install + undo = byte-identical
bash "$INST" undo > "$W/undo.out" 2>&1 || bad "undo failed: $(tail -2 "$W/undo.out")"
cmp -s "$HOME/.config/hypr/hyprland.conf" "$W/pristine.conf" && ok "install + undo: hyprland.conf byte-identical" || bad "install + undo: hyprland.conf differs"
[ -e "$U.removed" ] && [ ! -e "$U" ] && ok "undo renames the unit to .removed (nothing deleted)" || bad "undo left the unit / deleted it"
grep -q "disable --now nyxus-accesskeys.service" "$LOG" && ok "undo stops + disables the service" || bad "undo did not disable"
# 5. D7: an edit made after install survives undo
fresh_home 1
bash "$INST" install >/dev/null 2>&1
echo 'bind = SUPER, F12, exec, later-edit' >> "$HOME/.config/hypr/hyprland.conf"
bash "$INST" undo >/dev/null 2>&1
c=$(grep -c 'later-edit' "$HOME/.config/hypr/hyprland.conf"); s=$(grep -cxF "$SRC" "$HOME/.config/hypr/hyprland.conf")
[ "$c" = 1 ] && [ "$s" = 0 ] && ok "undo after a later edit keeps that edit and removes only the source line" || bad "undo after a later edit: edit count $c, source lines $s"
{ cat "$W/pristine.conf"; echo 'bind = SUPER, F12, exec, later-edit'; } | cmp -s - "$HOME/.config/hypr/hyprland.conf" \
    && ok "  ...and the result is exactly the original plus that edit" || bad "  ...the result is not original + edit"
# 6. a round-1 uaccess rule on the machine is retired by install
fresh_home 1; mkdir -p "$FR/etc/udev/rules.d"; echo 'TAG+="uaccess"' > "$FR/etc/udev/rules.d/71-nyxus-accesskeys.rules"
bash "$INST" install >/dev/null 2>&1
[ ! -e "$FR/etc/udev/rules.d/71-nyxus-accesskeys.rules" ] && [ -e "$FR/etc/udev/rules.d/71-nyxus-accesskeys.rules.removed" ] \
    && ok "an old round-1 uaccess rule is moved aside (.removed) by install" || bad "the old uaccess rule is still active"
# 7. HF8: a HOME with no conf.d and no ~/.local/bin
fresh_home 0
bash "$INST" install > "$W/install-hf8.out" 2>&1 && [ -f "$HOME/.config/hypr/conf.d/nyxus-a11y-input.conf" ] \
    && ok "install on a fresh HOME (no conf.d, no ~/.local/bin) completes" || bad "fresh HOME: $(tail -1 "$W/install-hf8.out")"
grep -q BLOCKED "$W"/*.out 2>&1 && bad "something tried pkexec"
[ $FAIL = 0 ] && echo "INSTALLER: PASS" || echo "INSTALLER: FAIL"
exit $FAIL
