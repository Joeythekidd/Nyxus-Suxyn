#!/usr/bin/env bash
# test-polkit-agent-launch.sh — P0-7b: where nyxus-polkit-agent-start finds polkit-agent.qml (user tree, then the
# system-package locations /etc/xdg/quickshell and /usr/share/nyxus/quickshell), and hyprland.conf's exec-once line
# that starts it: only a launcher with the NYXUS_POLKIT_LAUNCHER=2 marker is run, otherwise the stock agent (the
# fail-safe). Everything under a temp dir; the system locations are re-rooted with NYXUS_POLKIT_SYS_ROOT and the stock
# agent path is swapped for a stand-in. The watchdog itself is covered by quickshell/tests/test_polkit_agent_start.py.
# Exit 0 = PASS.
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
L="$REPO/quickshell/scripts/nyxus-polkit-agent-start"
T="$(mktemp -d "${TMPDIR:-/tmp}/pkqml.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }

# a launcher installed WITHOUT a polkit-agent.qml beside it (the system-package layout)
mkdir -p "$T/inst/scripts"; cp "$L" "$T/inst/scripts/"; LI="$T/inst/scripts/nyxus-polkit-agent-start"
qml() { env -i PATH=/usr/bin:/bin HOME="$T/home" NYXUS_POLKIT_SYS_ROOT="$T/sys" NYXUS_POLKIT_RUN_DIR="$T/run" \
          NYXUS_POLKIT_LOG="$T/log" ${XQ:+NYXUS_POLKIT_AGENT_QML="$XQ"} sh "$LI" --qml; }
put() { mkdir -p "$(dirname "$1")"; echo '// polkit agent' > "$1"; }

out=$(qml 2> "$T/err"); rc=$?
[[ $rc == 1 && -z "$out" ]] && grep -q 'no polkit-agent.qml found' "$T/err" && ok "--qml with none anywhere: exit 1, says so" || bad "none: rc=$rc out=$out"
put "$T/sys/usr/share/nyxus/quickshell/polkit-agent.qml"
[[ "$(qml)" == "$T/sys/usr/share/nyxus/quickshell/polkit-agent.qml" ]] && ok "system package only: /usr/share/nyxus/quickshell/polkit-agent.qml" || bad "usr/share: $(qml)"
put "$T/sys/etc/xdg/quickshell/polkit-agent.qml"
[[ "$(qml)" == "$T/sys/etc/xdg/quickshell/polkit-agent.qml" ]] && ok "/etc/xdg/quickshell wins over /usr/share/nyxus" || bad "etc/xdg: $(qml)"
put "$T/home/.config/quickshell/polkit-agent.qml"
[[ "$(qml)" == "$T/home/.config/quickshell/polkit-agent.qml" ]] && ok "the user's ~/.config/quickshell wins over the system copies" || bad "user: $(qml)"
put "$T/inst/polkit-agent.qml"
[[ "$(qml)" == "$T/inst/scripts/../polkit-agent.qml" ]] && ok "the copy next to the launcher wins (a deployed tree)" || bad "beside: $(qml)"
[[ "$(XQ="$T/sys/etc/xdg/quickshell/polkit-agent.qml" qml)" == "$T/sys/etc/xdg/quickshell/polkit-agent.qml" ]] && ok "NYXUS_POLKIT_AGENT_QML still overrides" || bad "override"
[[ "$(env -i PATH=/usr/bin:/bin HOME="$T/home" NYXUS_POLKIT_RUN_DIR="$T/run" NYXUS_POLKIT_LOG="$T/log" sh "$L" --qml)" == "$(dirname "$L")/../polkit-agent.qml" ]] \
  && ok "the repo tree: quickshell/polkit-agent.qml next to the launcher" || bad "repo tree"
[[ -x "$L" ]] && ok "the launcher is executable" || bad "launcher not executable"
# --qml is strictly read-only: no run dir, no log dir, even when both would be creatable
mkdir -p "$T/rw"
r=$(env -i PATH=/usr/bin:/bin HOME="$T/rw/home" XDG_RUNTIME_DIR="$T/rw/xdg" NYXUS_POLKIT_RUN_DIR="$T/rw/run" NYXUS_POLKIT_LOG="$T/rw/cache/log" sh "$L" --qml)
[[ -n "$r" && -z "$(ls -A "$T/rw")" ]] && ok "--qml creates no directory or file (run dir, log, HOME untouched)" || bad "--qml wrote: $(cd "$T/rw" && find . -mindepth 1)"
grep -q '^# NYXUS_POLKIT_LAUNCHER=2' "$L" && [[ "$(wc -l < "$L")" -ge 328 ]] && ok "the launcher is the v2 watchdog (marker present, $(wc -l < "$L") lines)" || bad "launcher is not v2"

# ── hyprland.conf's exec-once line ─────────────────────────────────────────────────────────────────
line=$(grep -E '^exec-once = sh -c .*nyxus-polkit-agent-start' "$REPO/hypr/hyprland.conf")
[[ -n "$line" ]] && ok "hyprland.conf starts the agent through nyxus-polkit-agent-start" || bad "no launcher exec-once line"
! grep -qE '^exec-once = env .*/usr/lib/hyprpolkitagent/hyprpolkitagent$' "$REPO/hypr/hyprland.conf" && ok "the direct stock exec-once line is gone (it is the fallback inside the new line)" || bad "stock agent still started directly too"
# hyprlang's value parse, as libhyprlang 0.6.x does it: a single hash starts a comment ANYWHERE (inside quotes too),
# a doubled hash is one literal hash. The value sh gets is what is left — it must be the whole line.
hyprlang_value() { python3 -I -c '
import sys
s, out, i = sys.argv[1], [], 0
while i < len(s):
    if s[i] == "#":
        if s[i+1:i+2] == "#": out.append("#"); i += 2; continue
        print("".join(out).rstrip()); sys.exit(3)       # truncated here
    out.append(s[i]); i += 1
print("".join(out))' "$1"; }
val=$(hyprlang_value "$line"); vrc=$?
[[ $vrc == 0 && "$val" == *"'" ]] && ok "hyprlang keeps the whole exec-once line (no single hash; ## → #)" || bad "hyprlang truncates the line (rc=$vrc): …${val: -60}"
[[ "$val" == *'grep -q "^# NYXUS_POLKIT_LAUNCHER=2"'* ]] && ok "…and sh is handed the real marker pattern ^# NYXUS_POLKIT_LAUNCHER=2" || bad "marker pattern after hyprlang: $val"
cmd=${val#exec-once = sh -c \'}; cmd=${cmd%\'}
cmd=${cmd//\/usr\/lib\/hyprpolkitagent\/hyprpolkitagent/$T/stock}
cmd=${cmd//\/usr\/share\/nyxus\/quickshell\/scripts\/nyxus-polkit-agent-start/$T/sysl/nyxus-polkit-agent-start}
printf '#!/bin/sh\necho "STOCK env=$__EGL_VENDOR_LIBRARY_FILENAMES vk=$VK_LOADER_DRIVERS_DISABLE"\n' > "$T/stock"; chmod 755 "$T/stock"
runline() { env -i PATH=/usr/bin:/bin HOME="$T/h2" sh -c "$cmd"; }
mkdir -p "$T/h2/.config/quickshell/scripts" "$T/sysl"
mkdir -p "$T/h2/.config/quickshell/scripts" && touch "$T/h2/.config/quickshell/scripts/nvidia-glob-bait"   # an unquoted *nvidia* must not glob
[[ "$(cd "$T/h2/.config/quickshell/scripts" && runline)" == "STOCK env=/usr/share/glvnd/egl_vendor.d/50_mesa.json vk=*nvidia*" ]] \
  && ok "no launcher anywhere: the stock agent, with the iGPU env (EGL mesa + VK_LOADER_DRIVERS_DISABLE=*nvidia*, literal)" || bad "fallback: $(runline)"
rm -f "$T/h2/.config/quickshell/scripts/nvidia-glob-bait"
printf '#!/bin/sh\n# an old launcher without the marker\necho OLD\n' > "$T/h2/.config/quickshell/scripts/nyxus-polkit-agent-start"; chmod 755 "$T/h2/.config/quickshell/scripts/nyxus-polkit-agent-start"
[[ "$(runline)" == STOCK* ]] && ok "a launcher WITHOUT the v2 marker is not run: stock agent" || bad "old launcher run: $(runline)"
printf '#!/bin/sh\n# NYXUS_POLKIT_LAUNCHER=2\necho SYS-V2\n' > "$T/sysl/nyxus-polkit-agent-start"; chmod 755 "$T/sysl/nyxus-polkit-agent-start"
[[ "$(runline)" == SYS-V2 ]] && ok "system-package v2 launcher is run when the user tree has none usable" || bad "sys launcher: $(runline)"
printf '#!/bin/sh\n# NYXUS_POLKIT_LAUNCHER=2\necho USER-V2\n' > "$T/h2/.config/quickshell/scripts/nyxus-polkit-agent-start"
[[ "$(runline)" == USER-V2 ]] && ok "the user tree's v2 launcher wins" || bad "user launcher: $(runline)"
echo "---- $PASS passed, $FAILN failed"
[[ $FAILN -eq 0 ]]
