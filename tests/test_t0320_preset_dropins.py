#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""T-0320 (PRP-0557): the start-up image of an installed computer is made with this computer's own settings.

nyxus-restore-linux-preset writes the mkinitcpio presets of an installation. A preset that names a config file makes
mkinitcpio skip /etc/mkinitcpio.conf.d, and with it 20-nyxus-hardware.conf: every computer then carried and loaded the
graphics drivers of the whole common set.

  Presets   the script is run in a sandbox; both presets name no config file, and keep the fallback image
  Images    the real mkinitcpio builds from those presets: a computer with Intel graphics gets i915 and no amdgpu, in the
            order HOOKS of the drop-in. The same with the old line put back gets amdgpu: the test sees the fault.

Nothing outside the sandbox is written. Images needs bwrap, mkinitcpio and an installed kernel with both drivers.
"""
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
ROOT = REPO / "iso-builder/profile/airootfs"
SCRIPT = ROOT / "usr/local/bin/nyxus-restore-linux-preset"
NAMES_A_CONFIG = re.compile(r"(?m)^\s*\w+_config=")
OLD_LINE = 'ALL_config="/etc/mkinitcpio.conf"\n'


def kernel():
    """The newest installed kernel that has i915 and amdgpu as modules, or None."""
    for d in sorted(Path("/usr/lib/modules").glob("*/vmlinuz"), reverse=True):
        if all(list(d.parent.glob(f"kernel/drivers/gpu/drm/{m}.ko*")) for m in ("i915/i915", "amd/amdgpu/amdgpu")):
            return d.parent
    return None


@unittest.skipUnless(shutil.which("bwrap"), "needs bwrap")
class Sandbox(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory(prefix="t0320-")
        self.addCleanup(t.cleanup)
        self.t = Path(t.name)
        for d in ("boot", "preset", "conf.d", "modules/7.0-a", "modules/6.0-lts", "tmp"):
            (self.t / d).mkdir(parents=True)
        (self.t / "modules/7.0-a/pkgbase").write_text("linux\n")
        (self.t / "modules/6.0-lts/pkgbase").write_text("linux-lts\n")
        # What the installer finds: the live preset, and the settings the image ships (archiso.conf is gone by then).
        shutil.copy(ROOT / "etc/mkinitcpio.d/linux.preset", self.t / "preset/linux.preset")
        shutil.copy(ROOT / "etc/mkinitcpio.conf", self.t / "mkinitcpio.conf")
        shutil.copy(ROOT / "etc/mkinitcpio.conf.d/10-nyxus-plymouth.conf", self.t / "conf.d/")

    def run_it(self, *cmd, modules=None):
        b = ["bwrap", "--unshare-all", "--die-with-parent", "--uid", "0", "--gid", "0", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc",
             "--unsetenv", "TMPDIR", "--unsetenv", "MKINITCPIO_CONF", "--bind", str(self.t / "tmp"), "/tmp", "--ro-bind", str(REPO), str(REPO)]
        for src, dst in (("boot", "/boot"), ("preset", "/etc/mkinitcpio.d"), ("conf.d", "/etc/mkinitcpio.conf.d"), ("mkinitcpio.conf", "/etc/mkinitcpio.conf")):
            b += ["--bind", str(self.t / src), dst]
        if modules:
            b += ["--ro-bind", str(modules), "/usr/lib/modules"]
        return subprocess.run([*b, *cmd], capture_output=True, text=True, timeout=300)

    def restore(self, modules):
        r = self.run_it("bash", str(SCRIPT), modules=modules)
        self.assertEqual((r.returncode, r.stderr), (0, ""), r.stdout)


class Presets(Sandbox):
    def test_no_preset_names_a_config_file(self):
        self.restore(self.t / "modules")
        for name in ("linux", "linux-lts"):
            text = (self.t / f"preset/{name}.preset").read_text()
            with self.subTest(name):
                self.assertIsNone(NAMES_A_CONFIG.search(text), text)
                self.assertNotIn("archiso", text)
                r = subprocess.run(["bash", "-c", '. "$1"; echo "$ALL_kver|${PRESETS[*]}|$default_image|$fallback_image|$fallback_options"', "-", str(self.t / f"preset/{name}.preset")],
                                   capture_output=True, text=True, check=True)
                self.assertEqual(r.stdout.strip(), f"/boot/vmlinuz-{name}|default fallback|/boot/initramfs-{name}.img|/boot/initramfs-{name}-fallback.img|-S autodetect")

    def test_no_second_preset_without_the_second_kernel(self):
        shutil.rmtree(self.t / "modules/6.0-lts")
        self.restore(self.t / "modules")
        self.assertEqual([p.name for p in (self.t / "preset").iterdir()], ["linux.preset"])

    def test_the_installer_runs_it_before_the_hardware_and_the_build(self):
        steps = re.findall(r'(?m)^  - command: "(.*)"$', (ROOT / "etc/calamares/modules/shellprocess_initramfs.conf").read_text())
        at = [next(i for i, s in enumerate(steps) if w in s) for w in ("rm -f /etc/mkinitcpio.conf.d/archiso.conf", "nyxus-restore-linux-preset", "nyxus-hwsetup", "mkinitcpio -P")]
        self.assertEqual(at, sorted(at))


@unittest.skipUnless(shutil.which("mkinitcpio") and shutil.which("lsinitcpio") and kernel(), "needs mkinitcpio and a kernel with i915 and amdgpu")
class Images(Sandbox):
    def setUp(self):
        super().setUp()
        shutil.copy(kernel() / "vmlinuz", self.t / "boot/vmlinuz-linux")
        # A computer with Intel graphics only, as the kernel shows it, for the program that writes the drop-in.
        dev = self.t / "sys/0000:00:02.0"
        dev.mkdir(parents=True)
        for f, v in (("class", "0x030000"), ("vendor", "0x8086"), ("device", "0x9a49")):
            (dev / f).write_text(v + "\n")
        r = subprocess.run(["bash", str(REPO / "bin/nyxus-hwdetect")], capture_output=True, text=True, env={
            "PATH": "/usr/bin", "NYXUS_HWDETECT_SYSFS": str(self.t / "sys"), "NYXUS_HWDETECT_HAVE": "i915 amdgpu nvidia", "NYXUS_HWDETECT_DROPIN": str(self.t / "conf.d/20-nyxus-hardware.conf")})
        self.assertEqual(r.returncode, 10, r.stdout + r.stderr)
        # Only so that the test is quick: few hooks and no compression. The last drop-in wins, if drop-ins are read at all.
        (self.t / "conf.d/99-quick.conf").write_text('HOOKS=(base)\nCOMPRESSION="cat"\n')
        base = self.t / "mkinitcpio.conf"
        base.write_text(re.sub(r"(?m)^HOOKS=.*", "HOOKS=(base)", base.read_text()).replace('COMPRESSION="zstd"', 'COMPRESSION="cat"'))
        (self.t / "modules").rename(self.t / "modules-made-up")
        self.restore(None)

    def build(self):
        """The drivers in the image that `mkinitcpio -p linux` makes, and what it said."""
        r = self.run_it("mkinitcpio", "-p", "linux")
        image = self.t / "boot/initramfs-linux.img"
        self.assertTrue(image.is_file(), r.stdout + r.stderr)
        listed = subprocess.run(["lsinitcpio", str(image)], capture_output=True, text=True, check=True).stdout
        return set(re.findall(r"/(i915|amdgpu)\.ko", listed)), r.stdout

    def test_the_hardware_drop_in_decides(self):
        drivers, said = self.build()
        self.assertEqual(drivers, {"i915"}, said)
        self.assertIn("20-nyxus-hardware.conf", said)
        self.assertIn("10-nyxus-plymouth.conf", said)

    def test_the_old_line_brings_the_fault_back(self):
        p = self.t / "preset/linux.preset"
        p.write_text(OLD_LINE + p.read_text())
        drivers, said = self.build()
        self.assertEqual(drivers, {"i915", "amdgpu"}, said)
        self.assertNotIn("20-nyxus-hardware.conf", said)


if __name__ == "__main__":
    unittest.main()
