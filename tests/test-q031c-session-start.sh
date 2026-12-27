#!/usr/bin/env bash
# test-q031c-session-start.sh — Q-031c: the compositor-GPU block in bin/nyxus-session-start, and bin/prime-run.
# SEALED: every run is inside bubblewrap with no network/IPC/D-Bus, /usr/local and /run replaced by empty tmpfs (so
# nothing real under /usr/local/bin can ever be reached, whatever PATH the launcher builds), PATH = a stub folder
# only (a few coreutils + logging stand-ins for sudo, pkexec, run0, doas, systemctl, gsettings,
# dbus-update-activation-environment, lspci, nyxus-gpu-probe, pacman, paccache, flatpak, firewall-cmd, rfkill,
# nmcli, bluetoothctl). `start-hyprland` is a stub that only writes its environment to a file. A fake HOME.
# The SAME runs are made with the launcher as it was before this item (nyxus/main-1204 version, rebuilt by
# taking the block back out); "unchanged" means the environment Hyprland gets is byte-identical. Exit 0 = PASS.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/.."
NEW="$SRC/bin/nyxus-session-start"
command -v bwrap >/dev/null || { echo "SKIP: bwrap missing"; exit 0; }
T="$(mktemp -d "${TMPDIR:-/tmp}/q031c-ss.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }

# the launcher before this item: same file with the Q-031c block removed (block = its heading line up to the line
# before "# Prefer the distro wrapper")
OLD="$T/nyxus-session-start.before"
awk '/^# ── COMPOSITOR GPU \(Q-031c/{skip=1} /^# Prefer the distro wrapper/{skip=0} !skip' "$NEW" > "$OLD"
[ "$(grep -c 'nyxus-compositor-gpu' "$OLD")" = 0 ] && [ "$(wc -l < "$NEW")" -gt "$(wc -l < "$OLD")" ] \
    && ok "the before-version is the launcher minus the block" || bad "could not rebuild the before-version"
cmp -s "$NEW" "$SRC/iso-builder/profile/airootfs/usr/local/bin/nyxus-session-start" \
    && ok "ISO copy == bin copy" || bad "ISO copy differs from bin copy"

mkdir -p "$T/stub" "$T/home" "$T/run" "$T/egl"
for t in bash sh env sort mkdir dirname grep sed head cat timeout sleep printf tr diff; do
    r=$(type -P "$t") || { echo "missing $t"; exit 2; }
    ln -sf "$r" "$T/stub/$t"
done
for t in sudo pkexec run0 doas systemctl gsettings dbus-update-activation-environment lspci nyxus-gpu-probe \
         pacman paccache flatpak firewall-cmd rfkill nmcli bluetoothctl; do
    printf '#!/bin/sh\necho "%s $*" >> "%s/stand-in.log"\nexit 1\n' "$t" "$T" > "$T/stub/$t"; chmod 755 "$T/stub/$t"
done
cat > "$T/stub/start-hyprland" <<EOF
#!/bin/sh
env | sort > "$T/env.out"
EOF
chmod 755 "$T/stub/start-hyprland"
# the helper stand-in: behaviour from $T/cg.mode
cat > "$T/cg" <<EOF
#!/bin/sh
echo "called \$*" >> "$T/cg.log"
echo "helper says hello on stderr" >&2
case "\$(cat "$T/cg.mode")" in
  valid)     echo "/dev/dri/card7 $T/egl/50_mesa.json" ;;
  garbage)   echo "hello world" ;;
  nodev)     echo "/dev/dri/card9 $T/egl/50_mesa.json" ;;
  extra)     echo "/dev/dri/card7 $T/egl/50_mesa.json more" ;;
  notjson)   echo "/dev/dri/card7 /etc/hostname" ;;
  badpath)   echo "/dev/dri/../card7 $T/egl/50_mesa.json" ;;
  fail)      echo "/dev/dri/card7 $T/egl/50_mesa.json"; exit 1 ;;
  hang)      sleep 10; echo "/dev/dri/card7 $T/egl/50_mesa.json" ;;
  empty)     : ;;
esac
EOF
chmod 755 "$T/cg"
echo '{}' > "$T/egl/50_mesa.json"

# run <script> <helper:yes|no> [VAR=VAL ...]  -> $T/env.out
run() {
    local script=$1 helper=$2 kv; shift 2
    local -a extra_env=()
    for kv in "$@"; do
        extra_env+=(--setenv "${kv%%=*}" "${kv#*=}")
    done
    rm -f "$T/env.out" "$T/stub/nyxus-compositor-gpu"
    [ "$helper" = yes ] && ln -s "$T/cg" "$T/stub/nyxus-compositor-gpu"
    bwrap --ro-bind / / --tmpfs /usr/local --tmpfs /run --dev /dev --dev-bind /dev/null /dev/dri/card7 --proc /proc \
          --bind "$T" "$T" --unshare-all --die-with-parent --new-session \
          --clearenv --setenv PATH "$T/stub" --setenv HOME "$T/home" --setenv XDG_RUNTIME_DIR "$T/run" \
          "${extra_env[@]}" \
          "$T/stub/bash" "$script" < /dev/null > "$T/run.stdout" 2>&1
    sleep 0.3          # the launcher's background gsettings subshell (stand-in) is done by now
    grep -v -E '^(_|SHLVL|PWD|OLDPWD)=' "$T/env.out" 2>&1
}
same_as_before() {   # mode label [vars...]
    local mode=$1 label=$2; shift 2
    echo "$mode" > "$T/cg.mode"
    local a b; a=$(run "$OLD" yes "$@"); b=$(run "$NEW" yes "$@")
    if [ -n "$a" ] && [ "$a" = "$b" ]; then ok "$label: Hyprland's environment is byte-identical to before"
    else bad "$label: environment differs"; diff <(echo "$a") <(echo "$b") | head -10; fi
}

# 1. no helper installed at all
a=$(run "$OLD" no); b=$(run "$NEW" no)
[ -n "$a" ] && [ "$a" = "$b" ] && ok "helper missing: environment byte-identical to before" || bad "helper missing"
# 2..9 every bad helper answer = unchanged
same_as_before garbage "garbage line"
same_as_before nodev   "device node that does not exist"
same_as_before extra   "a third field"
same_as_before notjson "EGL file that is not a .json"
same_as_before badpath "card path with .."
same_as_before fail    "valid line but the helper exited 1"
same_as_before empty   "helper printed nothing"
t0=$(date +%s); same_as_before hang "helper hangs (10 s)"; t1=$(date +%s)
[ $((t1 - t0)) -le 9 ] && ok "a hanging helper costs at most the 3 s timeout per launcher run ($((t1 - t0)) s for both runs)" \
    || bad "hang took $((t1 - t0)) s"

# 10. valid -> exactly the four variables, nothing else
echo valid > "$T/cg.mode"
a=$(run "$OLD" yes); b=$(run "$NEW" yes)
d=$(diff <(echo "$a") <(echo "$b") | grep '^[<>]' | sort)
want=$(printf '%s\n' "> AQ_DRM_DEVICES=/dev/dri/card7" "> NYXUS_IGPU_ENV=1" "> NYXUS_IGPU_SAVED=" \
       "> __EGL_VENDOR_LIBRARY_FILENAMES=$T/egl/50_mesa.json" | sort)
[ "$d" = "$want" ] && ok "valid answer: Hyprland gets AQ_DRM_DEVICES + Mesa EGL + the Q-031 markers, nothing else" \
    || { bad "valid answer diff"; echo "$d"; }
grep -q -- '--session' "$T/cg.log" && ok "helper called with --session" || bad "helper args"
grep -q 'helper says hello on stderr' "$T/home/.cache/nyxus/hyprland-session.log" \
    && grep -q 'compositor GPU pinned: AQ_DRM_DEVICES=/dev/dri/card7' "$T/home/.cache/nyxus/hyprland-session.log" \
    && ! grep -q 'hello' "$T/run.stdout" \
    && ok "helper messages + the pin line go to the session log, never to the VT" || bad "log routing"

# 11. a Vulkan setting from before is saved, so children can get it back
b=$(run "$NEW" yes VK_LOADER_DRIVERS_DISABLE=mine)
grep -qx 'NYXUS_IGPU_SAVED=VK_LOADER_DRIVERS_DISABLE' <<<"$b" && grep -qx 'NYXUS_IGPU_ORIG_VK=mine' <<<"$b" \
    && grep -qx 'VK_LOADER_DRIVERS_DISABLE=mine' <<<"$b" && ok "VK_LOADER_DRIVERS_DISABLE kept and saved" || bad "VK save"

# 12. owner already chose: AQ_DRM_DEVICES / EGL / marker set before -> helper never asked, unchanged
for pre in AQ_DRM_DEVICES=/dev/dri/card3 __EGL_VENDOR_LIBRARY_FILENAMES=/x.json NYXUS_IGPU_ENV=1; do
    : > "$T/cg.log"
    same_as_before valid "preset ${pre%%=*}" "$pre"
    [ ! -s "$T/cg.log" ] && ok "preset ${pre%%=*}: helper not called" || bad "preset ${pre%%=*}: helper called"
done

# 13. safe mode is never pinned: the block sits after the safe-mode exec
sm=$(grep -n 'exec nyxus-hypr-launch' "$NEW" | cut -d: -f1); bl=$(grep -n 'COMPOSITOR GPU (Q-031c' "$NEW" | cut -d: -f1)
[ -n "$sm" ] && [ -n "$bl" ] && [ "$bl" -gt "$sm" ] && ok "block after the safe-mode branch (line $bl > $sm)" || bad "block order"

# 14. nothing real was reached
[ ! -s "$T/stand-in.log" ] || ! grep -qE '^(sudo|pkexec|run0|doas|systemctl|pacman|paccache|flatpak|firewall-cmd|rfkill|nmcli|bluetoothctl) ' "$T/stand-in.log" \
    && ok "no privileged/system stand-in was called" || { bad "stand-ins called"; cat "$T/stand-in.log"; }

# ---------- prime-run ----------
PR="$SRC/bin/prime-run"
pr() { env -i PATH="$T/stub" "$@" "$T/stub/sh" "$PR" "$T/stub/env" | sort; }
o=$(pr NYXUS_IGPU_ENV=1 NYXUS_IGPU_SAVED= __EGL_VENDOR_LIBRARY_FILENAMES=/m.json)
! grep -q '^__EGL_VENDOR_LIBRARY_FILENAMES=' <<<"$o" && ! grep -q '^NYXUS_IGPU' <<<"$o" \
    && grep -qx '__NV_PRIME_RENDER_OFFLOAD=1' <<<"$o" && grep -qx '__GLX_VENDOR_LIBRARY_NAME=nvidia' <<<"$o" \
    && grep -qx '__VK_LAYER_NV_optimus=NVIDIA_only' <<<"$o" \
    && ok "prime-run under the pinned session: Mesa-only EGL removed, markers gone, offload variables set" || bad "prime-run strip"
o=$(pr NYXUS_IGPU_ENV=1 "NYXUS_IGPU_SAVED=__EGL_VENDOR_LIBRARY_FILENAMES" NYXUS_IGPU_ORIG_EGL=/orig.json __EGL_VENDOR_LIBRARY_FILENAMES=/m.json)
grep -qx '__EGL_VENDOR_LIBRARY_FILENAMES=/orig.json' <<<"$o" && ok "prime-run restores a saved original EGL value" || bad "prime-run restore"
o=$(pr NYXUS_IGPU_ENV=1 NYXUS_IGPU_SAVED= 'VK_LOADER_DRIVERS_DISABLE=*nvidia*')
! grep -q '^VK_LOADER_DRIVERS_DISABLE=' <<<"$o" && ok "prime-run drops the wrapper's Vulkan block" || bad "prime-run VK strip"
o=$(pr NYXUS_IGPU_ENV=1 NYXUS_IGPU_SAVED= VK_LOADER_DRIVERS_DISABLE=mine)
grep -qx 'VK_LOADER_DRIVERS_DISABLE=mine' <<<"$o" && ok "prime-run keeps a Vulkan value that is not the wrapper's" || bad "prime-run VK keep"
o=$(pr __EGL_VENDOR_LIBRARY_FILENAMES=/user.json)
grep -qx '__EGL_VENDOR_LIBRARY_FILENAMES=/user.json' <<<"$o" && ok "prime-run without the marker touches nothing" || bad "prime-run no-marker"
env -i PATH="$T/stub" "$T/stub/sh" "$PR" >/dev/null 2>&1; [ $? -eq 2 ] && ok "prime-run without a command: usage, exit 2" || bad "prime-run usage"

echo "== $PASS passed, $FAILN failed"
[ "$FAILN" -eq 0 ]
