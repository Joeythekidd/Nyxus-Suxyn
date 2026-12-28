#!/usr/bin/env python3
"""T-0315: the boot menu guard comes with nyxus-tools, and gets into the menu of a computer that is installed already.

The guard runs in a sealed box (bwrap, no network, the real system read-only) with a made-up /boot. The real thing, on an
encrypted disk and with the power cut during the repair as well, is in docs/dev/KERNEL-POWERCUT-LAYER2.md.
Run: python3 tests/test_t0315_kernel_layer2.py
"""
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
PKG = REPO / "packaging/nyxus-tools"
GUARD = REPO / "libexec/nyxus-kernel-guard"
CHECK = PKG / "42_nyxus_kernel_guard"
WHOLE = PKG / "99-nyxus-kernel-whole.hook"
UNIT = PKG / "nyxus-kernel-repair.service"
NOTICE = REPO / "systemd/user/nyxus-selfcheck-notify.service"
U = "3c81ac98-6058-4339-8696-5b92dd948562"
VERSION = re.search(r"# nyxus-kernel-guard menu \d+", CHECK.read_text()).group(0)


def part(name, body):
    return "### BEGIN /etc/grub.d/%s ###\n%s### END /etc/grub.d/%s ###\n" % (name, body, name)


def line(title, ident):
    return "menuentry '%s' --class os $menuentry_id_option '%s' {\n\ttrue\n}\n" % (title, ident)


KERNELS = line("Linux", "gnulinux-linux-advanced-" + U) + line("LTS", "gnulinux-linux-lts-advanced-" + U)
MENU = part("00_header", "set default=0\n") + part("10_linux", KERNELS) + part("30_os-prober", line("Windows", "osprober-1")) \
    + part("41_snapshots-btrfs", "") + part("41_custom", line("My own line", "mine"))
OURS = VERSION + '\nset nyxus_good="gnulinux-linux-advanced-' + U + '"\n'


@unittest.skipUnless(shutil.which("bwrap") and shutil.which("grub-script-check"), "bwrap or grub is not installed")
class Menu(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory(prefix="t315.")
        self.addCleanup(d.cleanup)
        self.t = Path(os.path.realpath(d.name))
        for n in ("boot/grub", "preset", "grub.d", "bin", "run"):
            (self.t / n).mkdir(parents=True)
        for k in ("linux", "linux-lts"):
            (self.t / "preset" / (k + ".preset")).write_text("PRESETS=('default')\ndefault_image=\"/boot/initramfs-%s.img\"\n" % k)
            for f in ("vmlinuz-%s", "initramfs-%s.img"):
                (self.t / "boot" / (f % k)).write_text("x")
        self.menu = self.t / "boot/grub/grub.cfg"
        self.menu.write_text(MENU)
        self.menu.chmod(0o600)
        # a grub-mkconfig that is newer than the menu: it knows no Windows and writes other commands
        self.made = self.t / "made"
        text = GUARD.read_text()                                # (this machine may have no /usr/lib/nyxus to put a file in)
        self.assertEqual(text.count("OURS=/usr/lib/nyxus/42_nyxus_kernel_guard"), 1)
        (self.t / "guard").write_text(text.replace("OURS=/usr/lib/nyxus/42_nyxus_kernel_guard", "OURS=%s/ours" % self.t))
        self.made.write_text(part("10_linux", "new-command\n" + KERNELS) + part("42_nyxus_kernel_guard", OURS))
        self.tool("grub-mkconfig", 'echo made >> "%s/log"; cat "%s/made" > "$2"' % (self.t, self.t))
        self.tool("pacman", "exit 0")
        self.tool("sync", "exit 0")

    def tool(self, name, text):
        (self.t / "bin" / name).write_text("#!/bin/bash\n" + text + "\n")
        (self.t / "bin" / name).chmod(0o755)

    def run_it(self, verb="after"):
        b = ["bwrap", "--unshare-all", "--die-with-parent", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--unsetenv", "TMPDIR", "--tmpfs", "/tmp",
             "--bind", str(self.t), str(self.t), "--ro-bind", str(CHECK), str(self.t / "ours")]
        for src, dst in (("boot", "/boot"), ("preset", "/etc/mkinitcpio.d"), ("grub.d", "/etc/grub.d"), ("run", "/run")):
            b += ["--bind", str(self.t / src), dst]
        for p in (self.t / "bin").iterdir():
            b += ["--ro-bind", str(p), "/usr/bin/" + p.name]
        r = subprocess.run(b + ["bash", str(self.t / "guard"), verb], capture_output=True, text=True, stdin=subprocess.DEVNULL)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stderr, "")
        return r.stdout

    def tried(self):
        return (self.t / "log").exists()

    def test_only_our_part_goes_in(self):
        self.assertIn("now passes over", self.run_it())
        got = self.menu.read_text()
        self.assertEqual(got.replace("\n" + part("42_nyxus_kernel_guard", OURS), ""), MENU)
        self.assertGreater(got.index(VERSION), got.index("### END /etc/grub.d/41_snapshots-btrfs ###"))
        self.assertEqual(self.menu.stat().st_mode & 0o777, 0o600)
        self.assertEqual((self.t / "boot/grub/grub.cfg.nyxus-before").read_text(), MENU)
        (self.t / "log").unlink()
        self.assertEqual(self.run_it(), "")                     # and only once
        self.assertFalse(self.tried())

    def test_the_check_is_put_into_grub_d(self):
        to = self.t / "grub.d/42_nyxus_kernel_guard"
        for old in (None, "the one of the owner's script"):
            if old:
                to.write_text(old)
            self.run_it()
            self.assertEqual(to.read_bytes(), CHECK.read_bytes())
            self.assertEqual(to.stat().st_mode & 0o777, 0o755)
            self.assertEqual([p.name for p in to.parent.iterdir()], [to.name])
        to.chmod(0o644)                                         # GRUB's own way to switch one off
        self.menu.write_text(MENU)
        self.run_it()
        self.assertEqual((to.stat().st_mode & 0o777, self.menu.read_text()), (0o644, MENU))

    def test_an_older_part_is_replaced(self):
        self.menu.write_text(MENU + part("42_nyxus_kernel_guard", "# nyxus-kernel-guard menu 0\nset old=1\n"))
        self.run_it()
        got = self.menu.read_text()
        self.assertNotIn("old=1", got)
        self.assertEqual(got.count("### BEGIN /etc/grub.d/42_nyxus_kernel_guard ###"), 1)

    def test_without_restore_points_it_goes_behind_the_kernels(self):
        self.menu.write_text(MENU.replace(part("41_snapshots-btrfs", ""), ""))
        self.run_it()
        got = self.menu.read_text()
        self.assertLess(got.index("### END /etc/grub.d/10_linux ###"), got.index(VERSION))
        self.assertLess(got.index(VERSION), got.index("Windows"))

    def test_not_while_a_kernel_is_away(self):
        (self.t / "boot/vmlinuz-linux").unlink()
        self.assertEqual(self.run_it(), "")
        self.assertFalse(self.tried())
        self.assertEqual(self.menu.read_text(), MENU)

    def test_a_kernel_that_is_one_file_has_no_image_to_wait_for(self):
        (self.t / "boot/initramfs-linux.img").unlink()
        self.assertEqual(self.run_it(), "")
        (self.t / "preset/linux.preset").write_text("PRESETS=('default')\ndefault_uki=\"/boot/linux.efi\"\n")
        (self.t / "boot/linux.efi").write_text("x")
        self.assertIn("now passes over", self.run_it())

    def test_the_check_asks_only_for_images_that_are_made(self):
        env = {"PATH": "/usr/bin", "pkgdatadir": "/usr/share/grub", "GRUB_DEVICE": "/dev/null", "grub_probe": "/usr/bin/true"}
        def text():
            return subprocess.run(["bwrap", "--ro-bind", "/", "/", "--dev", "/dev", "--bind", str(self.t / "boot"), "/boot", "--bind", str(self.t / "preset"),
                                   "/etc/mkinitcpio.d", "sh", str(CHECK)], env=env, capture_output=True, text=True, check=True).stdout
        self.assertIn('initramfs-linux.img"', text())
        (self.t / "boot/initramfs-linux.img").unlink()
        self.assertIn('initramfs-linux.img"', text())           # missing, and its preset makes it
        (self.t / "preset/linux.preset").write_text("PRESETS=('default')\ndefault_uki=\"/boot/linux.efi\"\n")
        got = text()
        self.assertNotIn('initramfs-linux.img"', got)
        self.assertIn('initramfs-linux-lts.img"', got)
        subprocess.run(["grub-script-check"], input=got, text=True, check=True)

    def test_the_menu_stays_when_anything_is_wrong(self):
        cases = {
            "grub-mkconfig fails": lambda: self.tool("grub-mkconfig", "exit 1"),
            "our part is not in it": lambda: self.made.write_text(part("10_linux", KERNELS)),
            "our part is damaged": lambda: self.made.write_text(part("42_nyxus_kernel_guard", OURS + "if [\n")),
            "the menu names its lines otherwise": lambda: self.made.write_text(part("42_nyxus_kernel_guard", OURS.replace(U, "other"))),
            "somebody wrote the menu by hand": lambda: self.menu.write_text(KERNELS),
        }
        for name, spoil in cases.items():
            with self.subTest(name):
                self.menu.write_text(MENU)
                self.made.write_text(part("42_nyxus_kernel_guard", OURS))
                self.tool("grub-mkconfig", 'cat "%s/made" > "$2"' % self.t)
                spoil()
                was = self.menu.read_text()
                self.assertIn(":: nyxus-tools: ", self.run_it())
                self.assertEqual(self.menu.read_text(), was)
                self.assertEqual(sorted(p.name for p in self.menu.parent.iterdir()), ["grub.cfg"])

    def test_no_grub_is_fine(self):
        self.menu.unlink()
        self.assertEqual(self.run_it(), "")

    def test_the_repair_says_that_it_runs_only_when_there_is_something(self):
        self.run_it("repair")
        self.assertEqual(list((self.t / "run").iterdir()), [])
        (self.t / "boot/nyxus-kernel-busy").mkdir()
        (self.t / "boot/nyxus-kernel-busy/linux").touch()
        (self.t / "run/archiso").mkdir()                        # never on the install stick
        self.run_it("repair")
        self.assertFalse((self.t / "run/nyxus-kernel-repair").exists())


class Shape(unittest.TestCase):
    def test_the_package_has_all_five(self):
        s = (PKG / "PKGBUILD").read_text()
        s = s[s.index("package() {"):]
        for n in ("59-nyxus-kernel-busy", "99-nyxus-kernel-whole", "42_nyxus_kernel_guard", "nyxus-kernel-repair.service",
                  "multi-user.target.wants/nyxus-kernel-repair.service", "libexec/*"):
            self.assertIn(n, s)
        for f in (GUARD, CHECK):
            self.assertTrue(os.access(f, os.X_OK), f)
            subprocess.run(["bash" if f == GUARD else "sh", "-n", str(f)], check=True)

    def test_the_menu_step_never_runs_inside_the_transaction(self):
        """an install scriptlet can run while pacman has the kernels out of /boot: a menu made then has none in it"""
        self.assertNotIn("grub-mkconfig", (PKG / "nyxus-tools.install").read_text())
        for t in WHOLE.read_text().split("[Trigger]")[1:]:
            self.assertRegex(t, r"Target = (usr/lib/modules/\*/vmlinuz|usr/lib/nyxus/42_nyxus_kernel_guard)\n")
        self.assertIn("When = PostTransaction", WHOLE.read_text())

    def test_the_notice_starts_for_a_verdict_or_a_repair(self):
        c = re.findall(r"^ConditionPathExists=(.*)$", NOTICE.read_text(), re.M)
        self.assertEqual(c, ["|/var/lib/nyxus/update/last.json", "|/run/nyxus-kernel-repair", "!%h/.config/nyxus/selfcheck-notify.disabled"])
        self.assertIn("/run/nyxus-kernel-repair", GUARD.read_text())
        self.assertRegex(UNIT.read_text(), r"(?m)^ExecStopPost=.*/run/nyxus-kernel-repair$")

    def test_what_was_put_in_by_hand_is_named(self):
        with tempfile.TemporaryDirectory() as d:
            say = lambda: subprocess.run(["bash", "-euc", 'source "$1"; _nyxus_guard_by_hand "$2"', "_", str(PKG / "nyxus-tools.install"), d],
                                         capture_output=True, text=True, check=True).stdout
            self.assertEqual(say(), "")
            h = Path(d, "etc/pacman.d/hooks")
            h.mkdir(parents=True)
            (h / "59-nyxus-kernel-busy.hook").touch()
            self.assertIn("--undo", say())


if __name__ == "__main__":
    unittest.main(verbosity=2)
