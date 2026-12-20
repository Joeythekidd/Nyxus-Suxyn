#!/usr/bin/env bash
# stubs-1211-install.sh: `install; install; undo` must leave a (scratch) HOME byte-identical to before,
# for both a machine that had the old files and one that had none. Never touches the real HOME.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
root="$(mktemp -d "${NYXUS_TEST_TMP:-${TMPDIR:-/tmp}}/stubsinst.XXXXXX")"
case "$root" in */scratch/*|/tmp/*|"${TMPDIR:-/tmp}"/*) ;; *) echo "refusing: $root"; exit 2;; esac
fail=0; ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
snap() { (cd "$1" && find . -type f -not -path './.local/share/nyxus/*' -print0 | sort -z | xargs -0 -r sha256sum; find . -type f -not -path './.local/share/nyxus/*' -printf '%m %p\n' | sort) ; }
run() { HOME="$1" bash "$here/scripts/stubs-1211-install.sh" "${@:2}" >/dev/null 2>&1; }
for case_ in old none; do
  H="$root/$case_"; mkdir -p "$H/.local/bin" "$H/.local/share/dbus-1/services" "$H/.config/ghostty"
  if [ "$case_" = old ]; then
    printf 'old focus\n' > "$H/.local/bin/nyxus-focusmode"; chmod 755 "$H/.local/bin/nyxus-focusmode"
    printf '[D-BUS Service]\nName=org.freedesktop.Notifications\nExec=/bin/false\n' > "$H/.local/share/dbus-1/services/org.knopwob.dunst.service"
    printf 'old theme\n' > "$H/.config/ghostty/nyxus-look.conf"
  fi
  before="$(snap "$H")"
  run "$H" install; run "$H" install
  svc="$H/.local/share/dbus-1/services/org.knopwob.dunst.service"
  ck "$case_: activator is under the OLD name, Name= kept" "$(grep -c -E '^Name=org.freedesktop.Notifications$' "$svc" 2>/dev/null)" 1
  extra_svc=0
  for f in "$H/.local/share/dbus-1/services"/*; do
    [ -e "$f" ] || continue
    case "${f##*/}" in *dunst.service) ;; *) extra_svc=$((extra_svc + 1)) ;; esac
  done
  ck "$case_: no second service file" "$extra_svc" 0
  ck "$case_: activator Exec is ours" "$(grep -c 'nyxus-notify-activate' "$svc")" 1
  run "$H" undo
  # undo of a 'none' machine moves our files aside (never deletes): compare after sweeping those aside copies
  mkdir -p "$root/aside-$case_"; find "$H" -name '*.removed-by-undo-stubs-1211' -exec sh -c 'for f; do mv "$f" "$0/$(echo "$f" | tr / _)"; done' "$root/aside-$case_" {} +
  ck "$case_: install, install, undo = byte-identical" "$(snap "$H")" "$before"
done
rm -rf "$root"; [ $fail = 0 ] && echo PASS || { echo FAILED; exit 1; }
