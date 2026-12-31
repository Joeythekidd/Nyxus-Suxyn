#!/usr/bin/env bash
# qs-loadtest.sh — headless load test for the Nyxus Quickshell tree.
#
# Loads the shell (shell.qml) in BOTH looks (glacier + magma) and then every
# Settings page and system app one at a time in a Loader, inside an isolated
# headless cage (pixman renderer) with a scratch HOME and its own
# XDG_RUNTIME_DIR. It never touches the live session: no window appears on
# any screen, no IPC socket of the live shell is used, live settings are not read.
#
# FAILS (exit 1) on any QML type/load error, e.g. "X is not a type",
# "Type X unavailable", "Failed to load configuration", ReferenceError,
# TypeError, a page that does not reach Loader.Ready, a qs that dies early,
# or the Quickshell/Qt version-mismatch warning (lockout-class, see P0-1).
#
# Usage:
#   tests/qs-loadtest.sh [TREE] [--mode shell|pages|all] [--looks "glacier magma"]
#                        [--allow-qt-mismatch] [--keep]
#   TREE defaults to <repo>/quickshell.
# Env:
#   QS_BIN=/path/to/quickshell     test another quickshell binary (e.g. an
#                                  extracted, not-yet-installed package). NOTE: a package's
#                                  usr/bin/qs is an absolute symlink to /usr/bin/quickshell,
#                                  so point QS_BIN at usr/bin/quickshell, not qs.
#   QS_QML_IMPORT=/path/usr/lib/qt6/qml   its QML import dir (put first)
#   QS_LOADTEST_WORK=dir           scratch dir (default ~/.nyxus/agent-state/scratch/qs-loadtest)
#   QS_SHELL_SECONDS=25            how long the shell must stay up
# Needs: cage, quickshell. Exit 0 = pass, 1 = fail, 2 = harness problem.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TREE=""; MODE=all; LOOKS="glacier magma"; ALLOW_QT=0; KEEP=0
while [ $# -gt 0 ]; do
  case $1 in
    --mode) MODE=$2; shift 2;;
    --looks) LOOKS=$2; shift 2;;
    --allow-qt-mismatch) ALLOW_QT=1; shift;;
    --keep) KEEP=1; shift;;
    -h|--help) sed -n '2,30p' "$0"; exit 0;;
    *) TREE=$1; shift;;
  esac
done
TREE=${TREE:-$HERE/../quickshell}
TREE=$(cd "$TREE" 2>/dev/null && pwd) || { echo "qs-loadtest: no tree $TREE" >&2; exit 2; }
[ -f "$TREE/shell.qml" ] || { echo "qs-loadtest: $TREE/shell.qml missing" >&2; exit 2; }
QS=${QS_BIN:-$(command -v qs)}
command -v cage >/dev/null || { echo "qs-loadtest: cage not installed" >&2; exit 2; }
[ -x "$QS" ] || { echo "qs-loadtest: qs not found" >&2; exit 2; }
SECS=${QS_SHELL_SECONDS:-25}
# keep the path short: the qs IPC socket path must fit in sun_path (108 bytes)
WORK=${QS_LOADTEST_WORK:-$HOME/.nyxus/agent-state/scratch/qs-loadtest}
mkdir -p "$WORK"; RUN=$(mktemp -d "$WORK/r.XXXX")
APPS="$HERE/qs-loadtest.apps"
# PRP-0285: guard against libsane-hpaio SIGABRT on the nonexistent system D-Bus socket
# when SetPagePrinters probes scanners inside the headless cage.
STUB_BIN="$RUN/stub-bin"
SANE_EMPTY="$RUN/sane-empty"
mkdir -p "$STUB_BIN" "$SANE_EMPTY"
printf '#!/bin/sh\nexit 0\n' > "$STUB_BIN/scanimage"
chmod 755 "$STUB_BIN/scanimage"

# Patterns that mean "the QML did not load". Headless artefacts (no layershell,
# no pipewire, no DBus, no Hyprland socket, icon misses) are NOT in here.
FATAL='is not a type|Type [A-Za-z0-9_.]+ unavailable|Failed to load configuration|ReferenceError|TypeError|is not defined|Cannot assign|Non-existent attached object|module "[^"]+" is not installed|No such file or directory.*\.qml|Script .* unavailable|is ambiguous|Invalid property assignment|Cannot override FINAL|Expected type name|Syntax ?Error.*\.qml'
QTMISMATCH='was built against Qt .* but the system has updated'

FAILS=0
strip() { sed 's/\x1b\[[0-9;]*m//g' "$1"; }

run_one() {  # look mode
  local look=$1 mode=$2 setlook; [ "$look" = glacier ] && setlook=ice || setlook=magma
  local id="$look-$mode" h="$RUN/h-$look-$mode" r="$RUN/x$look${mode:0:1}" log="$RUN/log-$look-$mode.txt"
  mkdir -p "$h/.config/nyxus" "$h/.local/share" "$h/.cache" "$r"; chmod 700 "$r"
  echo "{\"schema_version\":5,\"look_set\":\"$setlook\"}" > "$h/.config/nyxus/settings.json"
  local tree="$TREE" entry=shell.qml to=$SECS
  if [ "$mode" = pages ]; then
    # copy so the probe + list sit next to the pages (Qt.resolvedUrl); live tree untouched
    tree="$RUN/tree-$look"; mkdir -p "$tree"
    (cd "$TREE" && tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - .) | (cd "$tree" && tar -xf -)
    cp "$HERE/qs-loadtest-pages.qml" "$tree/"
    { (cd "$tree" && ls SetPage*.qml); grep -v '^\s*#' "$APPS" | sed '/^\s*$/d'; } > "$tree/pagelist.txt"
    entry=qs-loadtest-pages.qml; to=$(( $(wc -l < "$tree/pagelist.txt") / 2 + 60 ))
  fi
  local imp=""; [ -n "${QS_QML_IMPORT:-}" ] && imp="QML_IMPORT_PATH=$QS_QML_IMPORT QML2_IMPORT_PATH=$QS_QML_IMPORT"
  # PYTHONDONTWRITEBYTECODE: the shell starts the tree's own Python helpers, and without it they leave
  # quickshell/__pycache__ in the tree under test (tests/test_repo_clean.py then fails on it).
  # DBUS_SYSTEM_BUS_ADDRESS points nowhere: the test must not talk to this machine's system bus (asking
  # for a power profile there can START power-profiles-daemon on the host). "No bus" is already a state
  # the shell handles, and the session bus is absent as well (env -i).
  env -i LANG=C.UTF-8 QML_XHR_ALLOW_FILE_READ=1 PATH="$STUB_BIN:$PATH" HOME="$h" XDG_RUNTIME_DIR="$r" \
      PYTHONDONTWRITEBYTECODE=1 DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent/qs-loadtest-system-bus \
      SANE_CONFIG_DIR="$SANE_EMPTY" \
      WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman \
      NYXUS_LOOK=$setlook QT_QPA_PLATFORM=wayland $imp \
      timeout -k 5 "$to" cage -- "$QS" -p "$tree/$entry" > "$log" 2>&1
  local rc=$? why=""
  local s; s=$(strip "$log")
  local fatal; fatal=$(printf '%s\n' "$s" | grep -E "$FATAL" | grep -v 'HyprCompat: could not read hyprctl version' | head -5)
  [ -n "$fatal" ] && why="QML errors"
  printf '%s\n' "$s" | grep -q 'Launching config' || why="${why:+$why; }qs never launched the config"
  if [ $ALLOW_QT = 0 ] && printf '%s\n' "$s" | grep -qE "$QTMISMATCH"; then why="${why:+$why; }Qt version mismatch warning"; fi
  if [ "$mode" = shell ]; then
    # timeout (124) = the shell stayed up the whole time = good; anything else = it died
    [ $rc -eq 124 ] || why="${why:+$why; }shell exited early (rc=$rc)"
  else
    local want got bad; want=$(wc -l < "$tree/pagelist.txt")
    got=$(printf '%s\n' "$s" | grep -c 'PAGE .* status=')
    bad=$(printf '%s\n' "$s" | grep 'PAGE .* status=' | grep -v 'status=1$' | sed 's/.*PAGE //' | head -10)
    [ "$got" -eq "$want" ] || why="${why:+$why; }only $got/$want pages reported (rc=$rc)"
    [ -n "$bad" ] && { why="${why:+$why; }pages not Ready"; fatal="$fatal"$'\n'"$bad"; }
  fi
  if [ -n "$why" ]; then
    FAILS=$((FAILS+1)); echo "FAIL $id: $why"; [ -n "$fatal" ] && printf '%s\n' "$fatal" | sed 's/^/      /'
    echo "      log: $log"
  else
    echo "PASS $id"
  fi
}

echo "qs-loadtest: tree=$TREE qs=$QS ($("$QS" --version 2>/dev/null | head -1))"
for look in $LOOKS; do
  case $MODE in
    shell) run_one "$look" shell;;
    pages) run_one "$look" pages;;
    all) run_one "$look" shell; [ "$look" = "${LOOKS%% *}" ] && run_one "$look" pages;;
  esac
done
if [ $FAILS -eq 0 ]; then
  echo "qs-loadtest: PASS"; [ $KEEP = 1 ] || rm -rf "$RUN"; exit 0
fi
echo "qs-loadtest: FAIL ($FAILS) — logs kept in $RUN"; exit 1
