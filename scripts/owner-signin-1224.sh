#!/usr/bin/env bash
# owner-signin-1224.sh — the owner's step for the clean sign-in, and (with --startup) for the start-up picture.
#
# THE OWNER RUNS THIS BY HAND. No agent runs --apply or --undo.
#
#   bash scripts/owner-signin-1224.sh --dry-run              (default) read-only: every target, its state, the plan
#   sudo bash scripts/owner-signin-1224.sh --apply           the sign-in
#   sudo bash scripts/owner-signin-1224.sh --apply --startup the sign-in and the start-up picture (rebuilds the start-up image)
#   sudo bash scripts/owner-signin-1224.sh --undo            everything back as it was, also after a power cut half way
#   bash scripts/owner-signin-1224.sh --pins                 print the pins of this repo and this machine (for the reviewer)
#
# Replaced, each one kept first:
#   /usr/local/bin/nyxus-greeter, nyxus-session-start, nyxus-greet-users, /usr/local/libexec/nyxus-greet-auth
#   /usr/local/bin/nyxus-hold-picture     new: the planet on the console while the desktop starts
#   /etc/tmpfiles.d/nyxus-greeter.conf    and the folder /var/cache/nyxus-hold it names
#   /usr/share/nyxus-greeter              the sign-in's picture, as scripts/install-greeter.sh puts it together
#   --startup: /usr/share/plymouth/themes/nyxus-earth, then mkinitcpio -P; the old start-up images are kept
#
# Nothing is started, stopped or restarted: the next sign-in is the first to use it. The older sign-in programs stay where
# they are, unused. If the picture ever fails at the sign-in, the text sign-in comes by itself; to force text:
#   sudo touch /etc/nyxus/no-qs-greeter
#
# THE WAY BACK BY ITSELF. The older sign-in stays on the disk, and the new one is on trial until it has let somebody in
# for 20 seconds. If the computer is started and nobody gets in, the next start puts the older sign-in back before anything
# is shown, and so it does after an --apply that a power cut stopped half way. So whoever is shut out restarts twice. It
# happens only while the computer starts: a sign-in that is on the screen is never taken away. A computer that was started
# once and only left standing gets the older one too; that costs a second --apply and never locks anybody out. A sign-in
# on a text console does not count. The start-up picture and the start-up images are left alone by it (they have just
# worked). It is done by nyxus-signin-return.service, which goes when somebody has signed in, and with --undo.
#
# Every source must be the reviewed one and every target one this was made for, or already the new one (owner-signin-1224.pins).
# Anything else is refused before a single file changes. After installing, everything is checked again; if a check fails all
# of it goes back; the same when the terminal is closed or Ctrl+C is pressed. Nothing is deleted: --undo moves what this step
# made into /var/lib/nyxus/owner-steps. A file that was changed after this step is left as it is and named; the rest goes back.
# What was said is also in /var/lib/nyxus/owner-steps/signin-1224.log.
# Exit: 0 done, 2 usage, 3 refused and nothing changed, 4 failed and put back, 5 putting back failed, 6 undone but for what
# was changed later.
# Test hook: NYXUS_OS_ROOT=<folder> puts a stand-in in front of every target (tests/test_owner_signin.py).
set -euo pipefail
umask 022          # root runs a copy of this at the start of the machine: nobody else may write to it
trap '' PIPE
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; TAG=signin-1224; PINS="$REPO/scripts/owner-$TAG.pins"
R=""
if [[ -n "${NYXUS_OS_ROOT:-}" ]]; then
  R="$(realpath -e -- "$NYXUS_OS_ROOT" 2>/dev/null)" && [[ -d "$R" && "$R" != / ]] || { echo "refused: NYXUS_OS_ROOT is not a stand-in folder"; exit 3; }
fi
STATE="$R/var/lib/nyxus/owner-steps/$TAG"
FILES=(   # source | target | mode
  "bin/nyxus-greeter|/usr/local/bin/nyxus-greeter|0755"
  "bin/nyxus-hold-picture|/usr/local/bin/nyxus-hold-picture|0755"
  "bin/nyxus-session-start|/usr/local/bin/nyxus-session-start|0755"
  "bin/nyxus-greet-users|/usr/local/bin/nyxus-greet-users|0755"
  "libexec/nyxus-greet-auth|/usr/local/libexec/nyxus-greet-auth|0755"
  "iso-builder/profile/airootfs/etc/tmpfiles.d/nyxus-greeter.conf|/etc/tmpfiles.d/nyxus-greeter.conf|0644"
)
SIGNIN=/usr/share/nyxus-greeter; THEME=/usr/share/plymouth/themes/nyxus-earth; HOLD=/var/cache/nyxus-hold; COMPOSE=scripts/install-greeter.sh
UNIT=/etc/systemd/system/nyxus-signin-return.service; WANT=/etc/systemd/system/multi-user.target.wants/nyxus-signin-return.service

LOGF=""
say() { printf '%s\n' "$*" || :; [[ -z "$LOGF" ]] || printf '%(%F %T)T %s\n' -1 "$*" >>"$LOGF" || :; } 2>/dev/null
refuse() { say "refused: $*"; say "nothing changed"; exit 3; }
sha() { sha256sum -- "$1" | cut -d' ' -f1; }
tree() { (cd "$1" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum) | sha256sum | cut -d' ' -f1; }      # one number for a folder
what() { if [[ -L "$1" ]]; then echo link; elif [[ -d "$1" ]]; then tree "$1"; elif [[ -f "$1" ]]; then sha "$1"; else echo absent; fi; }
now_of() { what "$R$1"; }
pin() { awk -v w="$1" -v t="$2" '$1==w && $2==t {print $3}' "$PINS"; }          # new|old  target
on_disk() { if [[ -d "$1" ]]; then find "$1" -type f -exec sync -- {} + ; else sync -- "$1"; fi; }

# ── one target in, one target out. At every moment there is a whole one under its name: a power cut must not find none ──
swap_in() {  # TARGET HAD: what is ready as .new gets the name, the old one is kept as .before
  local t="$R$1" n="$R$1.new-$TAG" b="$R$1.before-$TAG"
  if [[ "$2" == absent ]]; then mv -T -- "$n" "$t" || return 1
  elif [[ -d "$t" ]]; then trade "$n" "$t" && mv -T -- "$n" "$b" || return 1
  else ln -- "$t" "$b" && mv -fT -- "$n" "$t" || return 1; fi          # a second name for the old one, then one rename
}
# Two folders change names at once. Where the disk cannot do that, for a moment there is no picture: the sign-in is text then.
trade() { mv --exchange -T -- "$1" "$2" 2>/dev/null || { mv -T -- "$2" "$2.away-$TAG" && mv -T -- "$1" "$2" && mv -T -- "$2.away-$TAG" "$1"; }; }
keep() {  # PATH: out of the way, into this step's folder
  [[ -e "$1" || -L "$1" ]] || return 0
  local i=1 b; b="$(basename "$1")"; mkdir -p "$STATE/removed" || return 1
  while [[ -e "$STATE/removed/$i-$b" ]]; do i=$((i + 1)); done
  mv -T -- "$1" "$STATE/removed/$i-$b"
}
# Put one target back, from wherever the step or an earlier undo was cut off. 0 it is as it was, 1 it could not be done,
# 2 it is somebody else's now and was left alone.
give_back() {  # TARGET HAD PUT
  local t="$R$1" old="" x is; is="$(now_of "$1")"
  if [[ "$is" != "$2" ]]; then
    if [[ "$is" != "$3" && "$is" != absent ]]; then keep "$t.before-$TAG"; keep "$t.new-$TAG"; return 2; fi
    if [[ "$2" == absent ]]; then keep "$t" || return 1
    else
      for x in "$t.before-$TAG" "$t.new-$TAG" "$t.away-$TAG"; do [[ "$(what "$x")" == "$2" ]] && { old="$x"; break; }; done
      [[ -n "$old" ]] || return 1
      if [[ "$is" == absent ]]; then mv -T -- "$old" "$t" || return 1
      elif [[ -d "$t" ]]; then trade "$old" "$t" || return 1
      else mv -fT -- "$old" "$t" || return 1; fi                       # the new one is in the repo, nothing is lost with it
    fi
    [[ "$(now_of "$1")" == "$2" ]] || return 1
  fi
  for x in "$t.before-$TAG" "$t.new-$TAG" "$t.away-$TAG"; do keep "$x" || return 1; done
}
build_images() { if [[ -n "$R" ]]; then "$R/usr/bin/mkinitcpio" -P; else mkinitcpio -P; fi; }
images_back() {
  local f g made="$STATE/boot-made"
  # Neither the kept one nor the one this step built: it was built again since, for a new kernel. The kept one belongs to
  # the kernel from before and would not start this one.
  for f in "$STATE"/boot/*.img; do
    [[ -e "$made" && -f "$f" ]] || continue; g="$R/boot/$(basename "$f")"
    if cmp -s -- "$f" "$g" || grep -qxF -- "$(sha256sum <"$g" | cut -d' ' -f1)  $(basename "$g")" "$made"; then continue; fi
    say "the start-up images are newer than this step: building them again"; build_images; return
  done
  for f in "$STATE"/boot/*.img; do      # each one whole under another name first, if /boot has the room
    [[ -f "$f" ]] || continue; g="$R/boot/$(basename "$f")"
    if cmp -s -- "$f" "$g"; then continue; fi
    if cp -p -- "$f" "$g.new-$TAG" && sync -- "$g.new-$TAG" && mv -fT -- "$g.new-$TAG" "$g"; then continue; fi
    rm -f -- "$g.new-$TAG"; cp -p -- "$f" "$g" && sync -- "$g" || return 1
  done
}
trial_over() { keep "$R$WANT"; keep "$R$UNIT"; }
# everything of the list back, or with "signin" all but the start-up picture. Sets left (changed later) and bad.
all_back() {
  local t had put rc; left=(); bad=0; theme=0
  while IFS='|' read -r t had put; do
    [[ "$put" =~ ^[0-9a-f]{64}$ && -n "$had" ]] || continue            # a line the power cut has torn: nothing was done for it yet
    if [[ "$t" == "$THEME" ]]; then theme=1; [[ "${1:-}" != signin ]] || continue; fi
    rc=0; give_back "$t" "$had" "$put" || rc=$?
    case $rc in 0) say "back: $t" ;; 2) left+=("$t"); say "left as it is, it was changed after this step: $t" ;; *) bad=1; say "NOT back: $t" ;; esac
  done <"$STATE/list"
  if [[ "${1:-}" != signin && -d "$STATE/boot" ]]; then if images_back; then say "back: the start-up images"; else bad=1; say "NOT back: the start-up images"; fi; fi
  [[ ! -e "$STATE/hold-is-ours" ]] || keep "$R$HOLD" || bad=1
}
close_step() {  # WORD: this step's folder is finished with, and kept under a name nobody has
  local name to i=1; printf -v name '%(%Y%m%d-%H%M%S)T' -1; name="$STATE-$1-$name"; to="$name"
  while [[ -e "$to" ]]; do i=$((i + 1)); to="$name-$i"; done
  mv -T -- "$STATE" "$to"
}
hint() { say "Not everything could be put back. Before a restart: sudo touch /etc/nyxus/no-qs-greeter"; }

mode=""; startup=0
for a in "$@"; do
  case "$a" in
    --dry-run|--apply|--undo|--pins|--boot|--watch) [[ -z "$mode" ]] || { say "one of --dry-run, --apply, --undo at a time"; exit 2; }; mode="$a" ;;
    --startup) startup=1 ;;
    *) sed -n '2,12p' "$0"; exit 2 ;;
  esac
done
mode="${mode:---dry-run}"
case "$mode" in --apply|--undo|--boot|--watch) if [[ -z "$R" && $EUID -ne 0 ]]; then say "this needs sudo"; exit 2; fi ;; esac
to_log() { mkdir -p "$(dirname "$STATE")" && LOGF="$STATE.log" && say "── $mode"; }

# ── --boot and --watch: only nyxus-signin-return.service calls these, from the copy in $STATE ──
if [[ "$mode" == --boot ]]; then
  [[ -f "$STATE/list" && ! -e "$STATE/signed-in" ]] || exit 0
  trap '' HUP INT TERM; id="$(cat "$R/proc/sys/kernel/random/boot_id")"; to_log
  part=signin
  if [[ ! -e "$STATE/installed" ]]; then why="the installation was cut off"; part=all
  elif [[ ! -e "$STATE/trial" ]]; then
    if printf '%s\n' "$id" >"$STATE/trial" && sync -- "$STATE/trial"; then say "the new sign-in is on trial"; exit 0; fi
    why="the trial could not be written down"
  elif [[ "$(cat "$STATE/trial")" == "$id" ]]; then exit 0
  else why="nobody has signed in since the change"; fi
  say "$why: the older sign-in comes back"; all_back "$part"; trial_over || :
  (( bad )) && { hint; exit 5; }
  if (( theme )) && [[ "$part" == signin ]]; then grep -F "$THEME|" "$STATE/list" >"$STATE/list.new"; sync -- "$STATE/list.new"; mv -fT -- "$STATE/list.new" "$STATE/list"; : >"$STATE/installed"; say "the start-up picture stays; --undo puts it back too"
  else close_step returned; fi
  exit 0
fi
if [[ "$mode" == --watch ]]; then
  every="${NYXUS_OS_EVERY:-5}"; seen=""; n=0
  while [[ -e "$STATE/installed" && ! -e "$STATE/signed-in" && -e "$R$UNIT" ]]; do
    ids=""      # people's sessions that greetd has opened; not the sign-in itself, not a text console
    for i in $(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $1}'); do
      p="$(loginctl show-session "$i" -p Class -p Service -p State 2>/dev/null || :)"
      if grep -qx 'Class=user' <<<"$p" && grep -qx 'Service=greetd' <<<"$p" && ! grep -qx 'State=closing' <<<"$p"; then ids+=" $i"; fi
    done
    if [[ -n "$seen" && " $ids " == *" $seen "* ]]; then n=$((n + 1)); else seen="${ids##* }"; n=0; fi
    if (( n >= 4 )); then to_log; : >"$STATE/signed-in"; say "somebody has signed in: the new sign-in stays"; trial_over; exit 0; fi
    sleep "$every"
  done
  exit 0
fi

tmp="$(mktemp -d)"; busy=0
trap 'rc=$?; if (( busy )); then put_back "it stopped (exit $rc)"; fi; rm -rf -- "$tmp"' EXIT
compose() {  # it runs as root: only the reviewed one
  [[ "$mode" == --pins || "$(pin new "$COMPOSE")" == "$(sha "$REPO/$COMPOSE")" ]] || refuse "$COMPOSE is not the reviewed one"
  NYXUS_GREETER_DEST="$tmp/signin" bash "$REPO/$COMPOSE" --install >"$tmp/compose.log" 2>&1 || { cat "$tmp/compose.log"; refuse "the sign-in's picture could not be put together"; }
}
targets() { local i; for i in "${FILES[@]}"; do echo "${i%|*}"; done; echo "$tmp/signin|$SIGNIN"; if (( startup )) || [[ "$mode" == --pins ]]; then echo "boot/plymouth/nyxus-earth|$THEME"; fi; }
new_of() { local s="$1"; [[ "$s" == /* ]] || s="$REPO/$s"; if [[ -e "$s" ]]; then what "$(realpath -- "$s")"; else echo missing; fi; }

if [[ "$mode" == --pins ]]; then
  compose; echo "# owner-$TAG.sh --pins: new = this repo, old = what the owner's machine had"
  echo "new $COMPOSE $(sha "$REPO/$COMPOSE")"
  while IFS='|' read -r s t; do echo "new $t $(new_of "$s")"; echo "old $t $(now_of "$t")"; done < <(targets); exit 0
fi

if [[ "$mode" == --undo ]]; then
  [[ -d "$STATE" ]] || refuse "there is nothing of this step to undo"
  trap '' HUP INT TERM; to_log; [[ -e "$STATE/list" ]] || : >"$STATE/list"
  all_back; trial_over || bad=1
  (( bad )) && { hint; say "Run --undo again when the reason is gone: it goes on where it stopped."; exit 5; }
  close_step undone
  (( ${#left[@]} )) && { say "undone, but for what was changed after this step: ${left[*]}"; exit 6; }
  say "undone. The next sign-in is the old one."; exit 0
fi

# ── the plan, and every reason not to ──
[[ -r "$PINS" ]] || refuse "$PINS is missing"
if [[ -e "$STATE" ]]; then [[ -e "$STATE/installed" ]] || refuse "an earlier --apply was cut off (--undo first)"; refuse "this step is installed already (--undo first)"; fi
for c in cage qs tuigreet agreety magick; do [[ -n "$R" ]] || command -v "$c" >/dev/null 2>&1 || refuse "$c is not installed"; done
compose; todo=()
while IFS='|' read -r s t; do
  want="$(pin new "$t")"; have="$(new_of "$s")"; is="$(now_of "$t")"
  [[ -n "$want" && "$have" == "$want" ]] || refuse "the source of $t is not the reviewed one (${have:0:12})"
  if [[ "$is" == "$want" ]]; then say "  same      $t"
  elif pin old "$t" | grep -qx -- "$is"; then say "  $([[ "$is" == absent ]] && echo "new      " || echo "replace  ") $t"; todo+=("$s|$t|$is|$want")
  else refuse "$t is not a version this step was made for (${is:0:12})"; fi
  for x in before new away; do [[ ! -e "$R$t.$x-$TAG" ]] || refuse "$t.$x-$TAG is in the way"; done
done < <(targets)
if (( startup )); then
  need=$(( $(stat -c %s "$R"/boot/initramfs-*.img | paste -sd+) )); need=$(( need / 1024 * 2 + 51200 )); free=$(df -Pk "$R/boot" | awk 'NR==2{print $4}')
  (( free > need )) || refuse "not enough room in /boot ($((free / 1024)) MB free, $((need / 1024)) MB needed)"
  say "  rebuild   the start-up images"
fi
say "  trial     the older sign-in comes back at the second start if nobody has signed in"
[[ "$mode" == --dry-run ]] && { say "This was the plan. Nothing was changed."; exit 0; }
(( ${#todo[@]} )) || { say "everything is installed already"; exit 0; }

put_back() {  # WHY
  busy=0; trap '' HUP INT TERM; trap - ERR; set +e
  say "$1: putting everything back"
  all_back; trial_over || bad=1
  close_step failed
  rm -rf -- "$tmp"; (( bad )) && { hint; exit 5; }
  say "everything is as it was"; exit 4
}
to_log; trap 'put_back "a check failed (line $LINENO)"' ERR; trap 'put_back "stopped (terminal closed or Ctrl+C)"' HUP INT TERM
busy=1; mkdir -p "$STATE"
# first the way back, then the change: whatever is cut off from here on, --undo or the next start finds the list
cp -- "$REPO/scripts/owner-$TAG.sh" "$STATE/return.sh"
for i in "${todo[@]}"; do IFS='|' read -r _ t had want <<<"$i"; echo "$t|$had|$want"; done >"$STATE/list"
if [[ ! -e "$R$HOLD" ]]; then : >"$STATE/hold-is-ours"; fi
mkdir -p "$R$(dirname "$WANT")"
cat >"$R$UNIT" <<U
# made by scripts/owner-$TAG.sh; it goes by itself when somebody has signed in, and with --undo
[Unit]
Description=The older sign-in comes back if the new one lets nobody in
After=local-fs.target
Before=greetd.service display-manager.service
[Service]
ExecStartPre=-/usr/bin/bash /var/lib/nyxus/owner-steps/$TAG/return.sh --boot
ExecStart=-/usr/bin/bash /var/lib/nyxus/owner-steps/$TAG/return.sh --watch
TimeoutStartSec=60
[Install]
WantedBy=multi-user.target
U
ln -s "$UNIT" "$R$WANT"
for f in "$STATE/return.sh" "$STATE/list" "$R$UNIT"; do on_disk "$f"; done
sync -f "$R$UNIT"; sync -f "$STATE/list"
for i in "${todo[@]}"; do
  IFS='|' read -r s t had want <<<"$i"; [[ "$s" == /* ]] || s="$REPO/$s"
  m=0755; for f in "${FILES[@]}"; do [[ "$f" == *"|$t|"* ]] && m="${f##*|}"; done
  mkdir -p "$(dirname "$R$t")"
  if [[ -d "$s" ]]; then mkdir -- "$R$t.new-$TAG"; cp -r -- "$s/." "$R$t.new-$TAG/"; chmod -R u=rwX,go=rX "$R$t.new-$TAG"; [[ -n "$R" ]] || chown -R root:root "$R$t.new-$TAG"
  else install -m "$m" -- "$s" "$R$t.new-$TAG"; fi
  on_disk "$R$t.new-$TAG"
done
for i in "${todo[@]}"; do IFS='|' read -r _ t had _ <<<"$i"; swap_in "$t" "$had"; done          # all is ready and on the disk: now quickly
if [[ -n "$R" ]]; then mkdir -p "$R$HOLD"; else install -d -o greeter -g greeter -m 0755 "$HOLD"; fi
# ── checked again, as installed ──
while IFS='|' read -r t had put; do [[ "$(now_of "$t")" == "$put" ]]; done <"$STATE/list"
for f in greeter hold-picture session-start greet-users; do case "$(head -c 40 "$R/usr/local/bin/nyxus-$f")" in *bash*) bash -n "$R/usr/local/bin/nyxus-$f" ;; esac; done
bash -n "$STATE/return.sh"
[[ -s "$R$SIGNIN/shell.qml" && -s "$R$SIGNIN/Greeter.qml" && -s "$R$SIGNIN/stars-earth-still.png" ]]
if (( startup )); then
  mkdir -p "$STATE/boot-part"; cp -p -- "$R"/boot/initramfs-*.img "$STATE/boot-part/"; on_disk "$STATE/boot-part"
  mv -T -- "$STATE/boot-part" "$STATE/boot"; sync -f "$STATE/boot"          # the name says that every copy in it is whole
  build_images
  for f in "$STATE"/boot/*.img; do g="$R/boot/$(basename "$f")"; (( $(stat -c %s "$g") * 2 > $(stat -c %s "$f") )); sync -- "$g"; done      # there, and not half a file
  (cd "$R/boot" && sha256sum -- initramfs-*.img) >"$STATE/boot-made"
fi
: >"$STATE/installed"; sync -f "$STATE/installed"
# shellcheck disable=SC2034  # the EXIT trap reads busy
busy=0; trap - ERR HUP INT TERM
say "installed. The next sign-in uses it. Back: sudo bash $0 --undo"
