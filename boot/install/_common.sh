# shared by the boot-earth scripts. Run them with sudo. Nothing here runs by itself.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE=/var/lib/nyxus-boot-earth          # backups live here
mkdir -p "$STATE"
backup() {                               # backup <file> : first copy only, never overwritten
  [ -e "$1" ] && [ ! -e "$STATE/$(basename "$1").orig" ] && cp -a "$1" "$STATE/$(basename "$1").orig" || true
}
restore() { [ -e "$STATE/$(basename "$1").orig" ] || { echo "no backup for $1 - nothing to undo"; return 1; }; cp -a "$STATE/$(basename "$1").orig" "$1"; }
regrub() { grub-mkconfig -o /boot/grub/grub.cfg; }
