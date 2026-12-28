#!/usr/bin/env bash
# stage-t0301-kernel-guard.sh -- owner step for T-0301: after a power cut in a kernel update the boot menu starts the
# kernel that is whole, by itself, and the other one is put back once the computer is up.
#
# THE OWNER RUNS THIS BY HAND (Rule 7). Agents only run --dry-run, the --root tests, and --apply inside a test machine.
#
#   scripts/stage-t0301-kernel-guard.sh --dry-run        (default) read-only: the plan and every check
#   sudo bash scripts/stage-t0301-kernel-guard.sh --apply
#   sudo bash scripts/stage-t0301-kernel-guard.sh --undo
#   ... --root DIR                                       act on DIR/... instead of / (tests; no root needed)
#
# It adds five files and changes none that is there:
#   /usr/local/libexec/nyxus-kernel-guard                         writes and takes away the marks (below)
#   /etc/pacman.d/hooks/59-nyxus-kernel-busy.hook                 before a kernel is replaced: mark it
#   /etc/pacman.d/hooks/zz-sbz-nyxus-kernel-whole.hook            after all of it: look at it, take the mark away
#   /etc/grub.d/42_nyxus_kernel_guard                             the boot menu passes over a marked or missing kernel
#   /etc/systemd/system/nyxus-kernel-repair.service               puts a marked kernel back (nyxus-update --repair);
#                                                                 started from a restore point: the real system's
# and makes /boot/grub/grub.cfg again (the old one is kept; the new one goes in only when grub finds no fault in it).
# A mark is an empty file /boot/nyxus-kernel-busy/<kernel>. With no mark and all files there, the menu is as before.
#
# A file of one of these names that is not ours is refused before any change. If a step fails, what was put in is taken
# out again. --undo takes the files out and makes grub.cfg again; what it takes out is kept in the state folder.
# Exit: 0 done / dry run OK, 2 usage, 3 refused (nothing changed), 4 failed and put back.
set -euo pipefail
umask 022
PATH=/usr/bin; export PATH

say() { printf '%s\n' "$*"; }
usage() { say "usage: $0 [--dry-run | --apply | --undo] [--root DIR]" >&2; exit 2; }
MODE=""; R=""
while (( $# )); do
  case "$1" in
    --dry-run|--apply|--undo) [[ -z "$MODE" ]] || usage; MODE="${1#--}" ;;
    --root)
      [[ -n "${2:-}" && -d "$2" && ! -L "$2" ]] || { say "--root needs an existing folder" >&2; exit 2; }
      R="$(cd "$2" && pwd -P)"
      [[ "$R" != / ]] || { say "--root / is the real system: leave --root out" >&2; exit 2; }
      shift ;;
    -h|--help) awk 'NR > 1 && !/^#/ { exit } NR > 1' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) usage ;;
  esac
  shift
done
MODE="${MODE:-dry-run}"
if [[ "$MODE" != dry-run && -z "$R" && "$EUID" -ne 0 ]]; then say "run --$MODE with sudo" >&2; exit 2; fi
STATE="$R/var/lib/nyxus/owner-steps/t0301-kernel-guard"
CFG="$R/boot/grub/grub.cfg"
WORK="$(mktemp -d)"; trap 'rm -rf -- "$WORK"' EXIT

# target | mode
ITEMS=(
  "/usr/local/libexec/nyxus-kernel-guard|0755"
  "/etc/pacman.d/hooks/59-nyxus-kernel-busy.hook|0644"
  "/etc/pacman.d/hooks/zz-sbz-nyxus-kernel-whole.hook|0644"
  "/etc/grub.d/42_nyxus_kernel_guard|0755"
  "/etc/systemd/system/nyxus-kernel-repair.service|0644"
)
file_of() {
  case "$1" in
/usr/local/libexec/nyxus-kernel-guard) cat <<'FILE'
#!/usr/bin/bash
# nyxus-kernel-guard before|after|repair -- the mark on a kernel that is being replaced (T-0301).
# before, after: from the two pacman hooks, with the kernels' vmlinuz paths on stdin. repair: from nyxus-kernel-repair.service.
# A failure here never stops an update.
set -u
PATH=/usr/bin; export PATH
BUSY=/boot/nyxus-kernel-busy
AGAIN=/var/lib/nyxus/half-installed/again                    # packages that the repair took out of pacman's list and has not put back
LIST=/boot/grub/grub-btrfs.cfg POINTS=/boot/grub/nyxus-restore-points.cfg
point() { [[ "$(findmnt -no FSTYPE /)" == overlay ]]; }      # started from a restore point: nothing written to / lasts
repair_below() { # ... then the real system is put right from here: it is mounted beside this one and repairs itself in there
  local r=/run/nyxus-real dev what at type opts _
  while read -r what at type opts _; do
    [[ "$type" == btrfs || "$type" == vfat ]] || continue
    case "$at" in /) mkdir -p "$r" ;; /boot|/boot/efi|/efi|/var/log|/var/cache/pacman/pkg) [[ -d "$r$at" ]] || continue ;; *) continue ;; esac
    mount -t "$type" -o "$opts" "$what" "$r${at%/}" || return 1
  done < <(grep -vE '^[[:space:]]*(#|$)' /etc/fstab | sort -k2,2)
  mountpoint -q "$r" && { [[ -d "$r$BUSY" && -n "$(ls -A "$r$BUSY")" ]] || [[ -d "$r$AGAIN" ]]; } || return 0
  for dev in proc sys dev run; do mount --rbind "/$dev" "$r/$dev" && mount --make-rslave "$r/$dev"; done
  SNAP_PAC_SKIP=y chroot "$r" /usr/local/bin/nyxus-update --repair --yes || return 1
  sync
  tell "The last update was cut off. It is put right now. Restart the computer to go on with your own system: what you change in the system until then is lost, your files are kept."
}
tell() { # the person who is signed in
  local u h
  echo "$1"
  for h in /run/user/[0-9]*; do u="$(id -nu "${h##*/}" 2>/dev/null)" || continue
    [[ -S "$h/bus" ]] && runuser -u "$u" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=$h/bus" timeout 10 notify-send -u critical -a Nyxus "Restart when you are ready" "$1"
  done
  return 0
}
made() { # the start-up images of kernel $1, one a line: those its preset makes (a uki is kernel and image in one file)
  local p="/etc/mkinitcpio.d/$1.preset" w t f
  if [[ -r "$p" ]]; then
    for w in $(sed -nE 's/^PRESETS=\(([^)]*)\).*/\1/p' "$p" | tr -d "\"'"); do for t in image uki; do
      f="$(sed -nE "s/^${w}_${t}=[\"']?([^\"' ]+)[\"']?.*/\1/p" "$p" | tail -n 1)"
      [[ -z "$f" ]] || echo "$f"
    done; done
  elif [[ -x /usr/bin/mkinitcpio ]]; then echo "/boot/initramfs-$1.img"; fi
}
whole() { # kernel $1 can start: kernel and start-up images are there, and an image can be read to its end
  local d k="" f
  for d in /usr/lib/modules/*/; do [[ -r "${d}pkgbase" && "$(tr -d '[:space:]' < "${d}pkgbase")" == "$1" ]] && k="${d}vmlinuz"; done
  [[ -n "$k" && -s "$k" && -s "/boot/vmlinuz-$1" ]] || return 1
  (( $(stat -c %s "/boot/vmlinuz-$1") >= $(stat -c %s "$k") )) || return 1        # signing makes it longer, never shorter
  while read -r f; do
    [[ -s "$f" ]] || return 1
    [[ "$f" == *.efi ]] || lsinitcpio "$f" >/dev/null 2>&1 </dev/null || return 1
  done < <(made "$1")
  return 0
}
case "${1:-}" in
  before)
    ! point || exit 0
    while read -r t; do
      [[ -r "/${t%/*}/pkgbase" ]] || continue               # a kernel that was not here before
      n="$(tr -d '[:space:]' < "/${t%/*}/pkgbase")"
      [[ "$n" =~ ^[a-z0-9@_+][a-z0-9@._+-]*$ ]] || continue
      mkdir -p "$BUSY" && : > "$BUSY/$n"
    done
    # A copy of the list of restore points, with the one in it that was made a moment ago. grub-btrfs moves its list
    # away while it writes the new one, which it does right now: a cut in there would leave the boot menu with none.
    if [[ -d "$BUSY" ]] && [[ -e "$LIST" || -e "$LIST.bkp" ]]; then
      last="$(find /.snapshots -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null | grep -xE '[0-9]+' | sort -n | tail -n 1)"
      for _ in $(seq 30); do
        if [[ -s "$LIST" && ! -e "$LIST.bkp" ]]; then
          cp -- "$LIST" "$POINTS.new" && mv -f -- "$POINTS.new" "$POINTS"
          [[ -n "$last" ]] && ! grep -qF "/$last/snapshot" "$LIST" && systemctl is-active -q grub-btrfsd || break
        fi
        sleep 0.5
      done
    fi
    sync ;;                                                  # all of it: the boot menu does not read the disk's journal
  after)
    ! point || exit 0
    sync
    for f in "$BUSY"/*; do
      [[ -e "$f" ]] || continue
      n="${f##*/}"
      if { [[ ! -e "$AGAIN/$n" ]] && ! pacman -Qq "$n" >/dev/null 2>&1; } || whole "$n"; then rm -f -- "$f"
      else echo "The kernel $n is not whole. The boot menu starts another one until it is put back: nyxus-update --repair"; fi
    done
    [[ ! -d "$BUSY" ]] || rmdir --ignore-fail-on-non-empty "$BUSY"
    [[ -d "$BUSY" ]] || rm -f -- "$POINTS"
    sync ;;
  repair)
    if point; then unshare -m "$0" repair-below; exit; fi
    [[ -d "$BUSY" && -n "$(ls -A "$BUSY")" ]] || [[ -d "$AGAIN" ]] || exit 0
    exec /usr/local/bin/nyxus-update --repair --yes ;;
  repair-below) repair_below; exit ;;                        # in mounts of its own, gone when it ends
  *) echo "usage: nyxus-kernel-guard before|after|repair" >&2; exit 2 ;;
esac
exit 0
FILE
;;
/etc/pacman.d/hooks/59-nyxus-kernel-busy.hook) cat <<'FILE'
# Nyxus Suxyn: before 60-mkinitcpio-remove.hook takes a kernel out of /boot, mark it for the boot menu (T-0301).
[Trigger]
Operation = Install
Operation = Upgrade
Operation = Remove
Type = Path
Target = usr/lib/modules/*/vmlinuz

[Action]
Description = Marking the kernel that is being replaced...
When = PreTransaction
Exec = /usr/local/libexec/nyxus-kernel-guard before
NeedsTargets
FILE
;;
/etc/pacman.d/hooks/zz-sbz-nyxus-kernel-whole.hook) cat <<'FILE'
# Nyxus Suxyn: after the start-up images and the signing (zz-sbctl), before the last restore point (zz-snap-pac-post):
# look at the new kernel and take its mark away (T-0301).
[Trigger]
Operation = Install
Operation = Upgrade
Operation = Remove
Type = Path
Target = usr/lib/modules/*/vmlinuz

[Action]
Description = Checking that the new kernel is whole...
When = PostTransaction
Exec = /usr/local/libexec/nyxus-kernel-guard after
NeedsTargets
FILE
;;
/etc/systemd/system/nyxus-kernel-repair.service) cat <<'FILE'
[Unit]
Description=Nyxus Suxyn: put back a kernel whose update was cut off
# nyxus-tools-repair finishes the other packages of a cut-off update first: only one can install at a time
After=local-fs.target dbus.service polkit.service network.target nyxus-tools-repair.service

[Service]
Type=exec
ExecStart=/usr/local/libexec/nyxus-kernel-guard repair
# /run/nyxus-kernel-repair is there exactly as long as the repair runs, for whoever tells the person about it
RuntimeDirectory=nyxus-kernel-repair
Nice=10

[Install]
WantedBy=multi-user.target
FILE
;;
/etc/grub.d/42_nyxus_kernel_guard) cat <<'FILE'
#!/bin/sh
# 42_nyxus_kernel_guard -- the boot menu passes over a kernel that is marked, or whose files are missing (T-0301).
# Runs after 10_linux and 41_snapshots-btrfs and only changes which line starts by itself. No whole kernel at all:
# the newest restore point.
set -e
. /usr/share/grub/grub-mkconfig_lib
BOOT="${NYXUS_GUARD_BOOT_DIR:-/boot}"
rel="$(make_system_path_relative_to_its_root "$BOOT")"; rel="${rel%/}"
id="$(grub_get_device_id "${GRUB_DEVICE}")"
main=linux
[ -z "${GRUB_TOP_LEVEL:-}" ] || main="${GRUB_TOP_LEVEL##*/vmlinuz-}"
pre="gnulinux-advanced-$id>"
[ "x${GRUB_DISABLE_SUBMENU:-}" != xtrue ] || pre=""
names=""
for f in "$BOOT/vmlinuz-$main" "$BOOT"/vmlinuz-* "$BOOT"/nyxus-kernel-busy/*; do
  [ -e "$f" ] || continue
  n="${f##*/}"; n="${n#vmlinuz-}"
  case "$n" in *[!a-z0-9@._+-]*) continue ;; esac
  case " $names " in *" $n "*) ;; *) names="$names $n" ;; esac
done
[ -n "$names" ] || exit 0
echo "Boot menu guard for the kernels:$names" >&2
prepare_grub_to_access_device "$(${grub_probe} --target=device "$BOOT")"
echo 'set nyxus_good=""'
i=0
for n in $names; do
  i=$((i + 1))
  # a kernel that has no image of that name (one of another program, or a uki) is not looked at for one
  image=" -a -s \"$rel/initramfs-$n.img\""
  [ -e "$BOOT/initramfs-$n.img" ] || [ -e "$BOOT/nyxus-kernel-busy/$n" ] || grep -qs '^[a-z]*_image=' "/etc/mkinitcpio.d/$n.preset" || image=""
  cat << EOF
set nyxus_ok$i=""
if [ -s "$rel/vmlinuz-$n"$image ]; then
  if [ ! -f "$rel/nyxus-kernel-busy/$n" ]; then
    set nyxus_ok$i=1
    if [ -z "\$nyxus_good" ]; then set nyxus_good="${pre}gnulinux-$n-advanced-$id"; fi
  fi
fi
EOF
done
# In the list of restore points: 0 is its heading, 1 the newest one. In that: 0 its heading, then the main kernel with its
# fallback image, if it has one, and with its normal image.
line=1
[ ! -e "$BOOT/initramfs-$main-fallback.img" ] || line=2
# (source, not configfile: that one forgets which line is to start)
cat << EOF
if [ -z "\$nyxus_good" ]; then
  if [ -s "$rel/grub/grub-btrfs.cfg" -a ! -f "$rel/grub/grub-btrfs.cfg.bkp" ]; then
    submenu 'The newest restore point' --id nyxus-restore-points { source "$rel/grub/grub-btrfs.cfg"; }
    set nyxus_good="nyxus-restore-points>1>$line"
  elif [ -s "$rel/grub/nyxus-restore-points.cfg" ]; then
    # the power went while that list was being written: the copy from just before
    submenu 'The newest restore point' --id nyxus-restore-points { source "$rel/grub/nyxus-restore-points.cfg"; }
    set nyxus_good="nyxus-restore-points>1>$line"
  fi
fi
EOF
i=0
for n in $names; do
  i=$((i + 1))
  cond="\"\$default\" = \"${pre}gnulinux-$n-advanced-$id\""
  # the line that starts when nobody chose one
  [ "$i" != 1 ] || cond="$cond -o \"\$default\" = \"0\" -o -z \"\$default\" -o \"\$default\" = \"gnulinux-simple-$id\""
  cat << EOF
if [ $cond ]; then
  if [ -z "\$nyxus_ok$i" -a -n "\$nyxus_good" ]; then
    set default="\$nyxus_good"
    echo "The update of the kernel $n was cut off. Starting what is whole."
  fi
fi
EOF
done
FILE
;;
  esac
}

for it in "${ITEMS[@]}"; do t="${it%|*}"; mkdir -p "$WORK/new${t%/*}"; file_of "$t" > "$WORK/new$t"; done
ours() { # the file at target $1 is one this script put there (this version of it or an earlier one)
  [[ -f "$R$1" && ! -L "$R$1" ]] || return 1
  cmp -s "$WORK/new$1" "$R$1" && return 0
  [[ -f "$STATE/installed" ]] && grep -qxF "$(sha256sum < "$R$1" | cut -d' ' -f1)  $1" "$STATE/installed"
}
bad=""
for it in "${ITEMS[@]}"; do
  t="${it%|*}"
  if [[ -e "$R$t" || -L "$R$t" ]] && ! ours "$t"; then bad+=" $t"; fi
done
make_menu() { # makes grub.cfg again; the old one stays when anything is wrong with the new one
  if [[ -n "$R" ]]; then say "(--root: grub.cfg is not made again)"; return 0; fi
  if ! grub-mkconfig -o "$WORK/grub.cfg" 2>"$WORK/log"; then cat "$WORK/log" >&2; return 1; fi
  grub-script-check "$WORK/grub.cfg" || return 1
  grep -q '^menuentry ' "$WORK/grub.cfg" || return 1
  install -m "$(stat -c %a "$CFG")" -T "$WORK/grub.cfg" "$CFG.nyxus-new" || return 1
  sync; mv -fT "$CFG.nyxus-new" "$CFG" || return 1; sync
}
left=""
take_out() { # $left = those that somebody changed since, or that were never ours: they stay
  local it t
  for it in "${ITEMS[@]}"; do t="${it%|*}"
    if ours "$t"; then mkdir -p "$STATE/taken-out${t%/*}"; mv -f -- "$R$t" "$STATE/taken-out$t"
    elif [[ -e "$R$t" || -L "$R$t" ]]; then left+=" $t"; fi
  done
}
put_back() { # after a step of --apply that failed
  unit disable nyxus-kernel-repair.service || true
  take_out
  unit daemon-reload || true
  [[ -f "$WORK/grub.cfg.was" ]] && ! cmp -s "$WORK/grub.cfg.was" "$CFG" || return 0
  cp -p "$WORK/grub.cfg.was" "$CFG.nyxus-new" && sync && mv -fT "$CFG.nyxus-new" "$CFG" && sync
}
failed() { trap - ERR; set +e; put_back; say "FAILED: taken out again, and grub.cfg is the one from before." >&2; exit 4; }
unit() { [[ -n "$R" ]] || systemctl "$@"; }

case "$MODE" in
  dry-run)
    for it in "${ITEMS[@]}"; do t="${it%|*}"
      if cmp -s "$WORK/new$t" "$R$t"; then say "in place    $t"; elif [[ -e "$R$t" ]]; then say "other file  $t"; else say "to add      $t"; fi
    done
    if ! grep -qs -- '--repair)' "$R/usr/local/bin/nyxus-update"; then say "note: nyxus-update here has no --repair yet; --apply is refused until it has"; fi
    [[ -z "$bad" ]] || { say "REFUSED: not ours:$bad" >&2; exit 3; }
    say "Dry run: nothing was changed." ;;
  apply)
    [[ -z "$bad" ]] || { say "REFUSED: these files are there and are not ours:$bad. Nothing changed." >&2; exit 3; }
    grep -qs -- '--repair)' "$R/usr/local/bin/nyxus-update" || { say "REFUSED: nyxus-update is too old for this (it has no --repair). Nothing changed." >&2; exit 3; }
    [[ -n "$R" || -f "$CFG" ]] || { say "REFUSED: no $CFG. Nothing changed." >&2; exit 3; }
    mkdir -p "$STATE"
    [[ -n "$R" || -e "$STATE/grub.cfg.before" ]] || cp -p "$CFG" "$STATE/grub.cfg.before"
    [[ -n "$R" ]] || cp -p "$CFG" "$WORK/grub.cfg.was"
    trap failed ERR                        # (not for a step inside a function: those say || failed themselves)
    for it in "${ITEMS[@]}"; do t="${it%|*}"
      mkdir -p "$R${t%/*}"
      install -m "${it#*|}" -T "$WORK/new$t" "$R$t.t0301-new"
      mv -fT "$R$t.t0301-new" "$R$t"
    done
    for it in "${ITEMS[@]}"; do t="${it%|*}"; printf '%s  %s\n' "$(sha256sum < "$R$t" | cut -d' ' -f1)" "$t"; done > "$STATE/installed"
    make_menu || failed
    unit daemon-reload || failed
    unit enable nyxus-kernel-repair.service || failed
    trap - ERR
    say "Done. To take it out again: --undo" ;;
  undo)
    unit disable nyxus-kernel-repair.service || true
    take_out
    unit daemon-reload
    make_menu || { say "FAILED: the files are out, but grub.cfg could not be made again. The one from before is $STATE/grub.cfg.before" >&2; exit 4; }
    if [[ -d "$R/boot/nyxus-kernel-busy" ]]; then rm -f -- "$R/boot/nyxus-kernel-busy"/*; rmdir "$R/boot/nyxus-kernel-busy"; fi
    rm -f -- "$R/boot/grub/nyxus-restore-points.cfg"
    [[ -z "$left" ]] || say "NOT taken out, because they are not as this script put them there:$left"
    say "Undone. What was taken out is in $STATE/taken-out." ;;
esac
