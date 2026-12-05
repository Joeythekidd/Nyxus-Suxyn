#!/usr/bin/env python3
"""Files backend tests (Q-017): drives in the sidebar — mount, Eject, and the no-password-box rule.

    python3 tests/test_files_drives.py

files-io.py runs as a subprocess in a throwaway HOME with a SEALED PATH: one stub dir and nothing
else (never /usr/bin), holding stand-in `lsblk`, `udisksctl` and `gio` (they log every call) and
refusing stand-ins for every privileged or package tool (sudo, pkexec, systemctl, pacman, ...),
and NYXUS_FILES_MOUNTS pointed at a stand-in mount table, so no
real drive, D-Bus service or polkit agent is ever reached. Proves: removable / internal / read-only
rows; a mount is asked with --no-user-interaction; "not authorized" comes back as needsAdmin (the
window then shows the drive locked) and never falls through to a tool that could raise a prompt."""
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

IO = Path(os.environ.get("FILES_IO") or Path(__file__).resolve().parent.parent / "files-io.py")

# The stand-ins below need a few plain file tools; they are called by absolute path, so PATH itself
# stays sealed to the stub dir (a real root tool can never be found through it).
_T = {t: shutil.which(t) or f"/usr/bin/{t}" for t in ("cat", "grep", "mkdir", "mv", "sleep")}
# Every privileged / package / radio tool gets a stand-in that only logs and refuses.
SEALED = ("sudo", "pkexec", "run0", "doas", "paccache", "pacman", "systemctl", "flatpak", "paru", "yay",
          "grub-mkconfig", "grub-install", "firewall-cmd", "rfkill", "nmcli", "bluetoothctl", "busctl", "gdbus")

LSBLK = {"blockdevices": [
    {"name": "sdz", "path": "/dev/sdz", "label": None, "fstype": None, "mountpoints": [None], "rm": True,
     "hotplug": True, "type": "disk", "size": "28.9G", "parttype": None, "ro": False, "model": "Stick",
     "children": [{"name": "sdz1", "path": "/dev/sdz1", "label": "STICK", "fstype": "exfat", "mountpoints": [None],
                   "rm": True, "hotplug": True, "type": "part", "size": "28.9G", "parttype": None, "ro": False,
                   "model": None}]},
    {"name": "sdy", "path": "/dev/sdy", "label": None, "fstype": None, "mountpoints": [None], "rm": False,
     "hotplug": False, "type": "disk", "size": "931.5G", "parttype": None, "ro": False, "model": "Internal",
     "children": [{"name": "sdy1", "path": "/dev/sdy1", "label": "Vault", "fstype": "ext4", "mountpoints": [None],
                   "rm": False, "hotplug": False, "type": "part", "size": "931.5G", "parttype": None, "ro": False,
                   "model": None},
                  {"name": "sdy2", "path": "/dev/sdy2", "label": None, "fstype": "swap", "mountpoints": [None],
                   "rm": False, "hotplug": False, "type": "part", "size": "8G", "parttype": None, "ro": False,
                   "model": None}]},
]}

UDISKS = r'''#!/bin/sh
echo "udisksctl $*" >> "$T_LOG"
verb=$1; dev=""; inter=yes
while [ $# -gt 0 ]; do [ "$1" = -b ] && dev=$2; [ "$1" = --no-user-interaction ] && inter=no; shift; done
[ "$inter" = no ] || { echo "PROMPT WOULD SHOW" >> "$T_LOG"; exit 9; }
case "$verb:$dev" in
  mount:/dev/sdz1) @mkdir@ -p "$T_MEDIA/STICK"; echo "/dev/sdz1 $T_MEDIA/STICK exfat rw,nosuid 0 0" >> "$NYXUS_FILES_MOUNTS"
     echo "Mounted /dev/sdz1 at $T_MEDIA/STICK"; exit 0 ;;
  mount:/dev/sdy1|unmount:/dev/sdy1)
     echo "Error: GDBus.Error:org.freedesktop.UDisks2.Error.NotAuthorizedCanObtain: Not authorized to perform operation" >&2; exit 1 ;;
  mount:/dev/sdx1) echo "Error mounting /dev/sdx1: GDBus.Error:org.freedesktop.UDisks2.Error.AlreadyMounted: Device /dev/sdx1 is already mounted" >&2; exit 1 ;;
  unmount:/dev/sdz1) @grep@ -v "^/dev/sdz1 " "$NYXUS_FILES_MOUNTS" > "$NYXUS_FILES_MOUNTS.n"; @mv@ "$NYXUS_FILES_MOUNTS.n" "$NYXUS_FILES_MOUNTS"
     echo "Unmounted /dev/sdz1."; exit 0 ;;
  unmount:/dev/sdw1) echo "Error unmounting /dev/sdw1: target is busy" >&2; exit 1 ;;
  unmount:/dev/sdv1) exec @sleep@ 30 ;;
esac
echo "Error looking up object for device $dev" >&2; exit 1
'''
GIO = r'''#!/bin/sh
echo "gio $*" >> "$T_LOG"
[ "$1" = mount ] && [ "$2" = -l ] && exit 0
[ "$1" = mount ] && [ "$2" = -u ] && [ "$3" = "$T_MEDIA/HANG" ] && exec @sleep@ 30
[ "$1" = mount ] && [ "$2" = -u ] && { [ "$3" = "$T_MEDIA/FUSE" ] && exit 0; echo "gio: not mounted" >&2; exit 2; }
exit 1
'''

for _k, _v in _T.items():
    UDISKS = UDISKS.replace(f"@{_k}@", _v)
    GIO = GIO.replace(f"@{_k}@", _v)

class DriveCase(unittest.TestCase):
    def setUp(self):
        self.home = Path(tempfile.mkdtemp(prefix="files-drive-test-"))
        self.addCleanup(shutil.rmtree, self.home, True)
        self.bin = self.home / "bin"
        self.bin.mkdir()
        self.media = self.home / "media"            # stands in for /run/media/<user>
        self.media.mkdir()
        self.log = self.home / "calls.log"
        self.log.write_text("")
        self.mounts = self.home / "mounts"
        self.mounts.write_text("")
        (self.home / "lsblk.json").write_text(json.dumps(LSBLK))
        self.tool("lsblk", '#!/bin/sh\necho "lsblk $*" >> "$T_LOG"\n%s "$T_HOME/lsblk.json"\n' % _T["cat"])
        self.tool("udisksctl", UDISKS)
        self.tool("gio", GIO)
        for t in SEALED:
            self.tool(t, '#!/bin/sh\necho "SEALED %s $*" >> "$T_LOG"\nexit 1\n' % t)
        self.env = dict(os.environ, HOME=str(self.home), PATH=str(self.bin),
                        XDG_DATA_HOME=str(self.home / ".local/share"), XDG_STATE_HOME=str(self.home / ".local/state"),
                        XDG_CONFIG_HOME=str(self.home / ".config"), XDG_CACHE_HOME=str(self.home / ".cache"),
                        NYXUS_FILES_MOUNTS=str(self.mounts), T_LOG=str(self.log), T_HOME=str(self.home),
                        T_MEDIA=str(self.media))

    def tearDown(self):
        # nothing privileged was ever reached (the stand-ins log any attempt)
        self.assertNotIn("SEALED ", self.log.read_text())

    def tool(self, name, body):
        p = self.bin / name
        p.write_text(body)
        p.chmod(p.stat().st_mode | stat.S_IXUSR)

    def io(self, *args):
        r = subprocess.run([sys.executable, str(IO), *map(str, args)], capture_output=True, text=True,
                           env=self.env, cwd=str(self.home), timeout=60)
        lines = [ln for ln in r.stdout.strip().splitlines() if ln.strip()]
        self.assertTrue(lines, f"no output from {args}: rc={r.returncode} stderr={r.stderr[-400:]}")
        return json.loads(lines[-1])

    def calls(self, tool):
        return [ln for ln in self.log.read_text().splitlines() if ln.startswith(tool + " ")]

    def devices(self):
        return {d["label"]: d for d in self.io("places")["devices"]}


class Drives(DriveCase):
    # The helper only lists mounts under /run/media, /media and /mnt; the stand-in table uses the real
    # prefix so the row is recognised, but nothing is ever created there.
    def table(self, dev, name, opts="rw,nosuid"):
        self.mounts.write_text(f"{dev} /run/media/tester/{name} exfat {opts} 0 0\n")

    def test_unmounted_drives_are_listed_with_what_they_are(self):
        d = self.devices()
        self.assertEqual(sorted(d), ["STICK", "Vault"])                    # swap is not offered
        self.assertEqual(d["STICK"]["state"], "unmounted")
        self.assertTrue(d["STICK"]["removable"])
        self.assertEqual(d["STICK"]["mountTarget"], "/dev/sdz1")
        self.assertFalse(d["Vault"]["removable"])

    def test_mounted_drive_row(self):
        self.table("/dev/sdz1", "STICK")
        d = self.devices()["STICK"]
        self.assertEqual(d["state"], "mounted")
        self.assertEqual(d["path"], "/run/media/tester/STICK")
        self.assertTrue(d["removable"])
        self.assertEqual(d["dev"], "/dev/sdz1")
        self.assertFalse(d["readOnly"])
        self.assertEqual(sorted(self.devices()), ["STICK", "Vault"])       # not listed twice

    def test_read_only_mount_is_flagged(self):
        self.table("/dev/sdz1", "STICK", "ro,nosuid")
        self.assertTrue(self.devices()["STICK"]["readOnly"])

    def test_mount_never_allows_a_prompt(self):
        r = self.io("mount", "/dev/sdz1")
        self.assertTrue(r["ok"], r)
        self.assertEqual(r["path"], str(self.media / "STICK"))
        self.assertEqual(self.calls("udisksctl"), ["udisksctl mount -b /dev/sdz1 --no-user-interaction"])
        self.assertNotIn("PROMPT WOULD SHOW", self.log.read_text())

    def test_mount_that_needs_an_administrator(self):
        r = self.io("mount", "/dev/sdy1")
        self.assertFalse(r["ok"])
        self.assertTrue(r["needsAdmin"])
        self.assertIn("administrator", r["error"])
        self.assertEqual(len(self.calls("udisksctl")), 1)                  # asked once, quietly…
        self.assertEqual(self.calls("gio"), [])                            # …and no second tool that could prompt
        self.assertNotIn("PROMPT WOULD SHOW", self.log.read_text())

    def test_mount_already_mounted(self):
        r = self.io("mount", "/dev/sdx1")
        self.assertFalse(r["ok"])
        self.assertFalse(r.get("needsAdmin", False))
        self.assertIn("already mounted", r["error"])

    def test_eject_removable(self):
        self.io("mount", "/dev/sdz1")
        r = self.io("unmount", self.media / "STICK", "1", "/dev/sdz1")
        self.assertTrue(r["ok"], r)
        self.assertEqual(r["message"], "Unmounted. Safe to remove.")
        self.assertEqual(self.calls("udisksctl")[-1], "udisksctl unmount -b /dev/sdz1 --no-user-interaction")
        self.assertEqual(self.mounts.read_text(), "")
        self.assertEqual(self.calls("gio"), [])

    def test_unmount_that_needs_an_administrator_stays_mounted(self):
        r = self.io("unmount", "/mnt/vault", "0", "/dev/sdy1")
        self.assertFalse(r["ok"])
        self.assertTrue(r["needsAdmin"])
        self.assertIn("administrator", r["error"])
        self.assertEqual(self.calls("gio"), [])                            # no fall-through to a tool that may prompt
        self.assertNotIn("PROMPT WOULD SHOW", self.log.read_text())

    def test_unmount_busy(self):
        r = self.io("unmount", "/mnt/w", "1", "/dev/sdw1")
        self.assertFalse(r["ok"])
        self.assertIn("still in use", r["error"])

    def test_unmount_of_a_gvfs_or_unknown_mount_uses_gio(self):
        r = self.io("unmount", self.media / "FUSE", "0", "")
        self.assertTrue(r["ok"], r)
        self.assertEqual(r["message"], "Unmounted.")
        self.assertEqual(self.calls("udisksctl"), [])
        r = self.io("unmount", self.media / "FUSE", "0", "/dev/sdq1")      # udisks does not know it -> gio
        self.assertTrue(r["ok"], r)
        self.assertEqual(len(self.calls("udisksctl")), 1)

    def test_unmount_failure_is_plain(self):
        r = self.io("unmount", self.media / "nope", "0", "")
        self.assertFalse(r["ok"])
        self.assertEqual(r["error"], "It could not be unmounted.")

    def test_unmount_that_hangs_answers_and_does_not_pile_on(self):
        # udisks takes too long: one plain answer within the timeout, and no second unmount via gio
        self.env["NYXUS_FILES_UNMOUNT_TIMEOUT"] = "1.5"
        r = self.io("unmount", "/mnt/v", "1", "/dev/sdv1")
        self.assertFalse(r["ok"])
        self.assertIn("did not answer in time", r["error"])
        self.assertEqual(self.calls("gio"), [])

    def test_gio_unmount_that_hangs_is_bounded(self):
        self.env["NYXUS_FILES_UNMOUNT_TIMEOUT"] = "1.5"
        r = self.io("unmount", self.media / "HANG", "0", "")
        self.assertFalse(r["ok"])
        self.assertIn("did not answer in time", r["error"])

    def test_path_is_sealed(self):
        self.assertEqual(self.env["PATH"], str(self.bin))
        for t in SEALED + ("lsblk", "udisksctl", "gio"):
            self.assertTrue((self.bin / t).is_file(), t)


if __name__ == "__main__":
    unittest.main(verbosity=1)
