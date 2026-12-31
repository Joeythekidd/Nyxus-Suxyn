#!/usr/bin/env python3
"""T-0301: a power cut in a kernel update always leaves a kernel that starts.

bin/nyxus-update runs for real, as an ordinary user, in a sealed box (bwrap: no network, the real system read-only) with a
made-up /boot, package list and download folder. A stand-in for the root helper does to that /boot what pacman and Arch's
hooks do, and writes down what it was asked. The boot menu guard and its owner script run against scratch folders.
The real thing, power cuts included, is tried in a virtual machine: docs/dev/KERNEL-POWERCUT.md.
Run: python3 tests/test_t0301_kernel_powercut.py
"""
import os
import re
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
UPDATER = REPO / "bin/nyxus-update"
STAGE = REPO / "scripts/stage-t0301-kernel-guard.sh"
OLD = {"linux": "7.3.10.arch1-1", "linux-lts": "6.18.70-1"}
NEW = {"linux": "7.3.11.arch1-2", "linux-lts": "6.18.71-2"}
MOD = {"7.3.10.arch1-1": "7.3.10-arch1-1", "7.3.11.arch1-2": "7.3.11-arch1-2", "6.18.70-1": "6.18.70-1-lts", "6.18.71-2": "6.18.71-2-lts"}

HELPER = r'''#!/usr/bin/python3
# stand-in for nyxus-updater-helper: does to the made-up system what pacman and Arch's kernel hooks do
import glob, os, re, shutil, sys, time
S = os.environ["T301"]
if os.stat("/boot").st_mode & 0o777 == 0:                       # the person cannot look into /boot, root can
    import atexit
    os.chmod("/boot", 0o755)
    atexit.register(os.chmod, "/boot", 0)
NEW, MOD = eval(open(S + "/new").read()), eval(open(S + "/mod").read())
def log(t):
    with open(S + "/calls", "a") as f:
        f.write(t + "\n")
def state():
    r = []
    for k in ("linux", "linux-lts"):
        if os.path.exists("/boot/vmlinuz-" + k) and os.path.exists("/boot/initramfs-" + k + ".img"):
            r.append(k)
    return ",".join(r)
def put(k, v):
    for p in (k, k + "-headers"):
        for d in glob.glob("/var/lib/pacman/local/" + p + "-[0-9]*"):
            shutil.rmtree(d)
        d = "/var/lib/pacman/local/%s-%s" % (p, v)
        os.makedirs(d)
        open(d + "/desc", "w").write("%%NAME%%\n%s\n\n%%INSTALLDATE%%\n%d\n" % (p, time.time() - 1))
        open(d + "/files", "w").write("%FILES%\n")
    for d in glob.glob("/usr/lib/modules/*"):
        if open(d + "/pkgbase").read().strip() == k:
            shutil.rmtree(d)
    d = "/usr/lib/modules/" + MOD[v]
    os.makedirs(d)
    open(d + "/pkgbase", "w").write(k + "\n"); open(d + "/vmlinuz", "w").write("kernel " + v)
    open("/boot/vmlinuz-" + k, "w").write("kernel " + v)
    for i in ("", "-fallback"):
        if os.path.exists(S + "/spoil-" + k):
            continue                    # mkinitcpio failed
        open("/boot/initramfs-%s%s.img" % (k, i), "w").write("image " + v)
def replace(jobs):
    for k in jobs:                      # 60-mkinitcpio-remove.hook: all of them, first
        for f in glob.glob("/boot/vmlinuz-" + k) + glob.glob("/boot/initramfs-" + k + ".img") + glob.glob("/boot/initramfs-" + k + "-fallback.img"):
            os.remove(f)
    log("  while it runs, these start: [%s]" % state())
    for k, v in jobs.items():
        put(k, v)
a = sys.argv[1:]
log(" ".join(a))
if a[0] == "upgrade":
    held = a[a.index("--ignore") + 1].split(",") if "--ignore" in a else []
    if os.path.exists(S + "/fail"):
        sys.exit(1)
    have = lambda k: glob.glob("/var/lib/pacman/local/%s-%s" % (k, NEW[k]))
    installed = lambda k: glob.glob("/var/lib/pacman/local/%s-[0-9]*" % k)
    replace({k: NEW[k] for k in NEW if k not in held and installed(k) and not have(k)})
elif a[0] == "install-bundle":
    jobs = {}
    for f in a[1:]:
        m = re.search(r"/(linux(?:-lts)?)-([0-9].*)-x86_64\.pkg", f)
        if f[0] == "/" and m:
            assert os.path.exists(f + ".sig"), f
            jobs[m.group(1)] = m.group(2)
    replace(jobs)
sys.exit(int(open(S + "/rc").read()) if os.path.exists(S + "/rc") else 0)
'''
TOOL = r'''#!/bin/bash
n=${0##*/}
case "$n $1" in
  "checkupdates "*) [ -e "$T301/check-fails" ] && exit 1; cat "$T301/pending"; [ -s "$T301/pending" ] || exit 2 ;;
  "pkexec /usr/local/bin/nyxus-update") echo "password" >> "$T301/calls"; echo "as root: $*" >> "$T301/calls" ;;
  "pkexec "*) echo "password" >> "$T301/calls"; exec "$@" ;;
  "pacman -U") echo "pacman $*" >> "$T301/calls"; [ ! -e "$T301/unpack-fails" ] || exit 1; exec "$T301/libexec/nyxus-updater-helper" install-bundle "${@: -2}" ;;
  "pacman-key --verify") echo "pacman-key $*" >> "$T301/calls"; [ ! -e "$T301/bad-signature" ] || exit 1 ;;
  "pacman -Sp") f="$2-$(sed -n "s/^$2 //p" "$T301/server/versions")-x86_64.pkg.tar.zst"           # as pacman does: what is downloaded has a file:// address
    if [ -e "/var/cache/pacman/pkg/$f" ]; then echo "file:///var/cache/pacman/pkg/$f"; else echo "https://mirror.test/$f"; fi ;;
  "curl "*) # AppArmor's rules for curl: it reads no file of the system
    echo "curl ${@: -1}" >> "$T301/calls"; to=""; for a; do [ "$last" != -o ] || to="$a"; last="$a"; done
    case "${@: -1}" in https://mirror.test/*) cp -- "$T301/server/${last##*/}" "$to" || exit 22 ;; *) echo "curl: (37) Could not open file" >&2; exit 37 ;; esac ;;
  "sudo "*|"systemctl "*|"snapper "*) echo "UNEXPECTED $n $*" >> "$T301/calls"; exit 1 ;;
esac
exit 0
'''


@unittest.skipUnless(shutil.which("bwrap"), "bwrap is not installed")
class Updater(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory(prefix="t301.")
        self.addCleanup(d.cleanup)
        self.t = Path(os.path.realpath(d.name))
        for n in ("boot", "modules", "local", "pkg", "preset", "bin", "libexec", "server", "home", "var-nyxus"):
            (self.t / n).mkdir()
        (self.t / "new").write_text(repr(NEW))
        (self.t / "mod").write_text(repr(MOD))
        self.calls_file = self.t / "calls"
        (self.t / "libexec/nyxus-updater-helper").write_text(HELPER)
        for n in ("checkupdates", "curl", "pkexec", "pacman", "pacman-key", "sudo", "systemctl", "snapper"):
            (self.t / "bin" / n).write_text(TOOL)
            (self.t / "bin" / n).chmod(0o755)
        (self.t / "libexec/nyxus-updater-helper").chmod(0o755)
        (self.t / "pacman.conf").write_text("[options]\n")
        self.system(OLD)
        self.pending(NEW)

    def system(self, versions, when=None):
        for k, v in versions.items():
            when = when or time.time() - 1000
            for p in (k, k + "-headers"):
                d = self.t / "local" / ("%s-%s" % (p, v))
                d.mkdir()
                (d / "desc").write_text("%%NAME%%\n%s\n\n%%INSTALLDATE%%\n%d\n" % (p, when))
                (d / "files").write_text("%FILES%\n")
            m = self.t / "modules" / MOD[v]
            m.mkdir()
            (m / "pkgbase").write_text(k + "\n")
            (m / "vmlinuz").write_text("kernel " + v)
            (self.t / "boot" / ("vmlinuz-" + k)).write_text("kernel " + v)
            for i in ("", "-fallback"):
                (self.t / "boot" / ("initramfs-%s%s.img" % (k, i))).write_text("image " + v)
            (self.t / "preset" / (k + ".preset")).write_text(
                "ALL_kver=\"/boot/vmlinuz-%s\"\nPRESETS=('default' 'fallback')\n#default_uki=\"x\"\ndefault_image=\"/boot/initramfs-%s.img\"\n"
                "fallback_image=\"/boot/initramfs-%s-fallback.img\"\n" % (k, k, k))

    def pending(self, versions, *more):
        (self.t / "pending").write_text("".join("%s%s %s -> %s\n" % (k, h, OLD[k], v) for k, v in versions.items() for h in ("", "-headers"))
                                        + "".join(m + " 1-1 -> 2-1\n" for m in more))

    def download(self, k, v, where="pkg", sig=True):
        for p in (k, k + "-headers"):
            f = self.t / where / ("%s-%s-x86_64.pkg.tar.zst" % (p, v))
            f.write_text("package")
            if sig:
                Path(str(f) + ".sig").write_text("signature")

    def run_it(self, *args, rc=0, root=False):
        b = ["bwrap", "--unshare-all", "--die-with-parent", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--unsetenv", "TMPDIR", "--tmpfs", "/tmp", "--ro-bind", str(REPO), str(REPO),
             "--bind", str(self.t), str(self.t)]
        for src, dst in (("boot", "/boot"), ("modules", "/usr/lib/modules"), ("local", "/var/lib/pacman/local"), ("pkg", "/var/cache/pacman/pkg"),
                         ("preset", "/etc/mkinitcpio.d"), ("pacman.conf", "/etc/pacman.conf"), ("bin/pkexec", "/usr/bin/pkexec"), ("bin/pacman", "/usr/bin/pacman"),
                         ("bin/pacman-key", "/usr/bin/pacman-key"), ("var-nyxus", "/var/lib/nyxus")):
            b += ["--bind", str(self.t / src), dst]
        b += ["--tmpfs", "/usr/local", "--dir", "/usr/local/libexec", "--ro-bind", str(self.t / "libexec/nyxus-updater-helper"), "/usr/local/libexec/nyxus-updater-helper"]
        b += ["--uid", "0", "--gid", "0"] if root else []
        r = subprocess.run(b + ["--", "bash", str(UPDATER), *args], capture_output=True, text=True, stdin=subprocess.DEVNULL, cwd="/",
                           env={"PATH": "%s:/usr/bin" % (self.t / "bin"), "HOME": str(self.t / "home"), "T301": str(self.t), "LC_ALL": "C.UTF-8"})
        self.out = r.stdout + r.stderr
        self.assertEqual(r.returncode, rc, self.out)
        self.calls = self.calls_file.read_text().split("\n")[:-1] if self.calls_file.exists() else []
        self.assertFalse([c for c in self.calls if "UNEXPECTED" in c], self.calls)
        self.asked = [c for c in self.calls if c.startswith(("upgrade", "install-bundle"))]
        self.during = [c.split("[")[1][:-1] for c in self.calls if "while it runs" in c]

    def versions(self):
        return {k: (self.t / "boot" / ("vmlinuz-" + k)).read_text().split()[1] for k in NEW if (self.t / "boot" / ("vmlinuz-" + k)).exists()}

    # ── one kernel at a time ──
    def test_two_kernels_go_one_after_the_other(self):
        self.pending(NEW, "firefox")
        self.run_it("--yes", "--no-snapshot", "--no-verify")
        self.assertEqual(self.asked, ["upgrade --noconfirm --ignore linux,linux-headers", "upgrade --noconfirm --ignore linux-lts,linux-lts-headers"])
        self.assertEqual(self.during, ["linux", "linux-lts"])
        self.assertEqual(self.versions(), NEW)

    def test_one_kernel_or_none_is_one_step_as_before(self):
        for what in ({"linux": NEW["linux"]}, {"linux-lts": NEW["linux-lts"]}, {}):
            with self.subTest(what=what):
                self.calls_file.unlink(missing_ok=True)
                self.pending(what, "firefox")
                self.run_it("--yes", "--no-snapshot", "--no-verify")
                self.assertEqual(self.asked, ["upgrade --noconfirm"])

    def test_a_computer_with_one_kernel_is_one_step(self):
        for f in list(self.t.glob("boot/*lts*")) + list(self.t.glob("preset/*lts*")):
            f.unlink()
        for d in list(self.t.glob("local/linux-lts*")) + list(self.t.glob("modules/*lts*")):
            shutil.rmtree(d)
        self.pending({"linux": NEW["linux"]})
        self.run_it("--yes", "--no-snapshot", "--no-verify")
        self.assertEqual(self.asked, ["upgrade --noconfirm"])

    def test_what_is_held_back_stays_held_in_both_steps(self):
        self.run_it("--yes", "--no-snapshot", "--no-verify", "--ignore", "qt6-base")
        self.assertEqual(self.asked, ["upgrade --noconfirm --ignore qt6-base,linux,linux-headers", "upgrade --noconfirm --ignore qt6-base,linux-lts,linux-lts-headers"])

    def test_a_list_that_could_not_be_made_still_splits(self):
        (self.t / "check-fails").touch()
        self.run_it("--yes", "--no-snapshot", "--no-verify")
        self.assertEqual(self.during, ["linux", "linux-lts"])

    def test_a_spare_kernel_that_comes_out_broken_leaves_the_main_one_alone(self):
        (self.t / "spoil-linux-lts").touch()
        self.run_it("--yes", "--no-snapshot", "--no-verify", rc=1)
        self.assertEqual(len(self.asked), 1)
        self.assertEqual(self.versions()["linux"], OLD["linux"])
        self.assertIn("main kernel is left as it was", self.out)

    def test_a_first_step_that_fails_is_the_end(self):
        (self.t / "fail").touch()
        self.run_it("--yes", "--no-snapshot", "--no-verify", rc=1)
        self.assertEqual(len(self.asked), 1)
        self.assertEqual(self.versions(), OLD)

    def test_an_offline_bundle_goes_in_two_steps(self):
        (self.t / "bundle").mkdir()
        for k, v in NEW.items():
            self.download(k, v, "bundle")
        self.run_it("--yes", "--no-snapshot", "--no-verify", "--from", str(self.t / "bundle"))
        self.assertEqual(self.during, ["linux", "linux-lts"])
        self.assertEqual([sorted(re.findall(r"/(linux[a-z-]*)-[0-9]", c)) for c in self.asked], [["linux-lts", "linux-lts-headers"], ["linux", "linux-headers"]])

    # ── putting a kernel back ──
    def cut(self, k="linux"):
        """the power went while kernel k was replaced: pacman has the new one, /boot has none"""
        for f in self.t.glob("boot/*-%s*" % k):
            if k != "linux" or "lts" not in f.name:
                f.unlink()
        (self.t / "preset" / (k + ".preset")).unlink(missing_ok=True)

    def test_repair_puts_it_back_from_the_download_folder(self):
        self.cut()
        self.download("linux", OLD["linux"])
        self.run_it("--repair", "--yes")
        self.assertEqual(self.asked, ["install-bundle --noconfirm " + " ".join("/var/cache/pacman/pkg/%s-%s-x86_64.pkg.tar.zst" % (p, OLD["linux"]) for p in ("linux", "linux-headers"))])
        self.assertEqual(self.during, ["linux-lts"])
        self.assertEqual(self.versions(), OLD)
        self.assertIn("The kernel linux is whole again", self.out)

    def test_repair_with_nothing_wrong_asks_for_nothing(self):
        self.run_it("--repair", "--yes")
        self.assertEqual(self.calls, [])
        self.assertIn("Nothing to repair", self.out)

    def test_repair_downloads_when_the_package_is_gone(self):
        self.cut()
        (self.t / "server/versions").write_text("linux %s\nlinux-headers %s\n" % (NEW["linux"], NEW["linux"]))
        self.download("linux", NEW["linux"], "server")
        self.run_it("--repair", "--yes")
        self.assertEqual(self.versions()["linux"], NEW["linux"])
        self.assertEqual(sum(c.startswith("curl https://") for c in self.calls), 4, self.calls)          # kernel and headers, each with its signature

    def test_repair_takes_the_new_kernel_that_is_downloaded_already(self):
        """The first kernel update of a new installation: the old package was never in the download folder, the new one is."""
        self.cut()
        (self.t / "server/versions").write_text("linux %s\nlinux-headers %s\n" % (NEW["linux"], NEW["linux"]))
        self.download("linux", NEW["linux"])
        self.run_it("--repair", "--yes")
        self.assertEqual(self.versions()["linux"], NEW["linux"])
        self.assertFalse([c for c in self.calls if c.startswith("curl")], self.calls)
        self.assertTrue(all("/var/cache/pacman/pkg/linux" in c for c in self.asked), self.asked)

    def test_a_downloaded_kernel_without_its_signature_is_not_used(self):
        self.cut()
        (self.t / "server/versions").write_text("linux %s\nlinux-headers %s\n" % (NEW["linux"], NEW["linux"]))
        self.download("linux", NEW["linux"], sig=False)
        self.run_it("--repair", "--yes", rc=1)
        self.assertEqual(self.asked, [])

    def test_a_package_without_a_signature_is_not_used(self):
        self.cut()
        self.download("linux", OLD["linux"], sig=False)
        self.run_it("--repair", "--yes", rc=1)
        self.assertEqual(self.asked, [])
        self.assertIn("Connect to the internet", self.out)

    def test_every_sign_of_a_cut_is_seen(self):
        boot, local = self.t / "boot", self.t / "local" / ("linux-" + OLD["linux"])
        signs = {
            "marked": lambda: ((boot / "nyxus-kernel-busy").mkdir(), (boot / "nyxus-kernel-busy/linux").touch()),
            "no kernel": lambda: (boot / "vmlinuz-linux").unlink(),
            "an empty kernel": lambda: (boot / "vmlinuz-linux").write_text(""),
            "no image": lambda: (boot / "initramfs-linux.img").unlink(),
            "only the first image was made": lambda: (boot / "initramfs-linux-fallback.img").unlink(),
            "an image from before": lambda: os.utime(boot / "initramfs-linux.img", (1, 1)),
            "half unpacked": lambda: (local / "desc").unlink(),
            "no modules": lambda: shutil.rmtree(self.t / "modules" / MOD[OLD["linux"]]),
        }
        for name, spoil in signs.items():
            with self.subTest(name):
                for n in ("boot", "modules", "local", "preset"):
                    shutil.rmtree(self.t / n)
                    (self.t / n).mkdir()
                self.system(OLD)
                spoil()
                self.run_it("--repair", "--yes", rc=1)          # nothing downloaded: it says so
                self.assertIn("The kernel linux cannot be started safely", self.out)
                self.assertNotIn("linux-lts cannot", self.out)

    def half(self, p):
        """the power went while package p was unpacked: an entry without its description and file list"""
        d = self.t / "local" / ("%s-%s" % (p, OLD["linux"]))
        for f in d.iterdir():
            f.unlink()

    def test_a_half_unpacked_kernel_is_unpacked_again(self):
        for p in ("linux", "linux-headers"):
            with self.subTest(p):
                self.calls_file.unlink(missing_ok=True)
                self.cut()
                self.download("linux", OLD["linux"])
                self.half(p)
                self.run_it("--repair", "--yes", root=True)
                self.assertEqual([c.split()[0] for c in self.calls if c.startswith(("finish", "pacman", "pacman-key"))], ["pacman-key", "pacman-key", "finish", "pacman"])
                self.assertIn("pacman -U --noconfirm --overwrite usr/lib/modules/* --overwrite usr/src/linux* --overwrite usr/share/licenses/linux* ", "\n".join(self.calls))
                self.assertEqual(self.versions(), OLD)
                self.assertEqual([x.name.rsplit(".", 1)[0] for x in (self.t / "var-nyxus/half-installed").iterdir()], ["%s-%s" % (p, OLD["linux"])])
                shutil.rmtree(self.t / "var-nyxus/half-installed")

    def test_a_repair_that_was_cut_off_itself_is_done_again(self):
        """the half entry is out of pacman's list and the new one is not in it yet: nothing in the list tells of the package"""
        for p in ("linux", "linux-headers"):
            with self.subTest(p):
                self.calls_file.unlink(missing_ok=True)
                self.cut()
                self.download("linux", OLD["linux"])
                self.half(p)
                (self.t / "unpack-fails").touch()
                self.run_it("--repair", "--yes", root=True, rc=1)
                self.assertFalse((self.t / "local" / ("%s-%s" % (p, OLD["linux"]))).exists())
                (self.t / "unpack-fails").unlink()
                self.calls_file.unlink()
                self.run_it("--repair", "--yes", root=True)
                self.assertIn("linux-headers-%s-x86_64.pkg" % OLD["linux"], [c for c in self.calls if c.startswith("pacman -U")][0])
                self.assertTrue((self.t / "local" / ("%s-%s" % (p, OLD["linux"])) / "desc").exists())
                self.assertEqual(self.versions(), OLD)
                self.run_it("--repair", "--yes", root=True)
                self.assertIn("Nothing to repair", self.out)
                shutil.rmtree(self.t / "var-nyxus/half-installed")

    def test_a_half_unpacked_kernel_with_a_bad_signature_is_left_alone(self):
        self.cut()
        self.download("linux", OLD["linux"])
        self.half("linux-headers")
        (self.t / "bad-signature").touch()
        self.run_it("--repair", "--yes", root=True, rc=1)
        self.assertFalse([c for c in self.calls if c.startswith("pacman -U")])
        self.assertTrue((self.t / "local" / ("linux-headers-" + OLD["linux"])).is_dir())

    def test_a_person_is_asked_once_for_a_half_unpacked_kernel(self):
        self.cut()
        self.download("linux", OLD["linux"])
        self.half("linux-headers")
        self.run_it("--repair", "--yes", rc=1)                  # (the made-up pkexec makes nobody root)
        self.assertIn("as root: /usr/local/bin/nyxus-update --repair --yes", self.calls)
        self.assertEqual(self.calls.count("password"), 1)

    def test_no_false_alarm(self):
        """a kernel that is signed later, one with a single image, a package that is no kernel, and a preset left behind"""
        os.utime(self.t / "boot/vmlinuz-linux")
        p = self.t / "preset/linux-lts.preset"
        p.write_text(p.read_text().replace("('default' 'fallback')", "('default')"))
        (self.t / "boot/initramfs-linux-lts-fallback.img").unlink()
        (self.t / "preset/linux-zen.preset").write_text("PRESETS=('default')\n")
        self.run_it("--repair", "--yes")
        self.assertEqual(self.calls, [])

    def uki(self):
        for k in OLD:
            (self.t / "preset" / (k + ".preset")).write_text("PRESETS=('default')\n#default_image=\"/boot/initramfs-%s.img\"\ndefault_uki=\"/boot/%s.efi\"\n" % (k, k))
            (self.t / "boot" / (k + ".efi")).write_text("kernel and image")
        for f in self.t.glob("boot/initramfs-*"):
            f.unlink()

    def test_no_false_alarm_for_a_kernel_that_is_one_file(self):
        self.uki()
        self.run_it("--repair", "--yes")
        self.assertEqual(self.calls, [])
        self.pending({}, "firefox")
        self.run_it("--yes", "--no-snapshot", "--no-verify")
        self.assertEqual(self.asked, ["upgrade --noconfirm"])
        (self.t / "boot/linux.efi").unlink()                    # ... but it is missed when it is gone
        self.run_it("--repair", "--yes", rc=1)
        self.assertIn("/boot/linux.efi is missing", self.out)

    def test_no_false_alarm_where_only_root_can_look_into_boot(self):
        (self.t / "boot").chmod(0)
        self.addCleanup((self.t / "boot").chmod, 0o755)
        self.run_it("--yes", "--no-snapshot", "--no-verify")
        self.assertEqual(self.during, ["linux", "linux-lts"])   # still one after the other, and it says what it did not see
        self.assertIn("Only root can look into /boot", self.out)
        self.calls_file.unlink()
        self.pending({}, "firefox")
        self.run_it("--yes", "--no-snapshot", "--no-verify")
        self.assertEqual(self.asked, ["upgrade --noconfirm"])
        self.run_it("--repair", "--yes")                        # asked for by name: root looks
        self.assertIn("as root: /usr/local/bin/nyxus-update --repair --yes", self.calls)

    def test_what_can_be_seen_still_counts_there(self):
        (self.t / "local" / ("linux-" + OLD["linux"]) / "desc").unlink()
        (self.t / "boot").chmod(0)
        self.addCleanup((self.t / "boot").chmod, 0o755)
        self.run_it("--yes", "--no-snapshot", "--no-verify", rc=1)
        self.assertIn("cut off while it was unpacked", self.out)

    def test_an_update_puts_a_cut_off_kernel_back_first(self):
        self.cut()
        self.download("linux", OLD["linux"])
        self.run_it("--yes", "--no-snapshot", "--no-verify")
        self.assertEqual([c.split()[0] for c in self.asked], ["install-bundle", "upgrade", "upgrade"])
        self.assertTrue(all(self.during), self.during)          # never a moment without one
        self.assertEqual(self.versions(), NEW)

    def test_an_update_stops_when_it_cannot_put_it_back(self):
        self.cut()
        self.run_it("--yes", "--no-snapshot", "--no-verify", rc=1)
        self.assertEqual(self.asked, [])
        self.assertEqual(self.versions(), {"linux-lts": OLD["linux-lts"]})

    def test_up_to_date_with_a_broken_kernel_is_not_up_to_date(self):
        self.cut()
        self.download("linux", OLD["linux"])
        self.pending({})
        self.run_it("--yes")
        self.assertEqual(self.versions(), OLD)


class Guard(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory(prefix="t301g.")
        self.addCleanup(d.cleanup)
        self.r = Path(d.name)
        (self.r / "usr/local/bin").mkdir(parents=True)
        shutil.copy(UPDATER, self.r / "usr/local/bin/nyxus-update")

    def stage(self, mode, rc=0):
        r = subprocess.run(["bash", str(STAGE), mode, "--root", str(self.r)], capture_output=True, text=True)
        self.assertEqual(r.returncode, rc, r.stdout + r.stderr)
        return r.stdout + r.stderr

    def files(self):
        return sorted(str(p.relative_to(self.r)) for p in self.r.rglob("*") if p.is_file() and "owner-steps" not in str(p))

    def test_in_and_out(self):
        before = self.files()
        self.assertIn("nothing was changed", self.stage("--dry-run"))
        self.assertEqual(self.files(), before)
        self.stage("--apply")
        self.assertEqual(len(self.files()), len(before) + 5)
        self.stage("--apply")                                   # a second time changes nothing
        self.stage("--undo")
        self.assertEqual(self.files(), before)

    def test_a_file_that_is_not_ours_is_left_alone(self):
        f = self.r / "etc/grub.d/42_nyxus_kernel_guard"
        f.parent.mkdir(parents=True)
        f.write_text("mine")
        self.assertIn("not ours", self.stage("--apply", 3))
        self.stage("--undo")
        self.assertEqual(f.read_text(), "mine")

    def test_undo_names_a_file_that_was_changed(self):
        self.stage("--apply")
        f = self.r / "etc/grub.d/42_nyxus_kernel_guard"
        f.write_text(f.read_text() + "# mine\n")
        self.assertIn("NOT taken out, because they are not as this script put them there: /etc/grub.d/42_nyxus_kernel_guard\n", self.stage("--undo"))
        self.assertTrue(f.exists())

    @unittest.skipUnless(shutil.which("bwrap") and shutil.which("grub-script-check"), "bwrap or grub is not installed")
    def test_a_unit_that_cannot_be_switched_on_puts_the_old_menu_back(self):
        r = self.r
        for n in ("boot/grub", "hooks", "grub.d", "unit", "state", "bin"):
            (r / n).mkdir(parents=True)
        (r / "boot/grub/grub.cfg").write_text("menuentry 'old' {\n true\n}\n")
        for n, text in (("grub-mkconfig", 'printf "menuentry new {\\n true\\n}\\n" > "$2"'), ("systemctl", '[ "$1" != "$(cat /boot/fail)" ]'), ("sync", "true")):
            (r / "bin" / n).write_text("#!/bin/bash\n" + text + "\n")
            (r / "bin" / n).chmod(0o755)
        b = ["bwrap", "--unshare-all", "--die-with-parent", "--uid", "0", "--gid", "0", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--unsetenv", "TMPDIR", "--tmpfs", "/tmp", "--ro-bind", str(REPO), str(REPO)]
        for src, dst in (("boot", "/boot"), ("usr/local", "/usr/local"), ("hooks", "/etc/pacman.d/hooks"), ("grub.d", "/etc/grub.d"), ("unit", "/etc/systemd/system"),
                         ("state", "/var/lib"), ("bin/grub-mkconfig", "/usr/bin/grub-mkconfig"), ("bin/systemctl", "/usr/bin/systemctl"), ("bin/sync", "/usr/bin/sync")):
            b += ["--bind", str(r / src), dst]
        go = lambda: subprocess.run(b + ["bash", str(STAGE), "--apply"], capture_output=True, text=True)
        for step in ("daemon-reload", "enable"):
            with self.subTest(step):
                (r / "boot/fail").write_text(step)
                p = go()
                self.assertEqual(p.returncode, 4, p.stdout + p.stderr)
                self.assertIn("grub.cfg is the one from before", p.stderr)
                self.assertIn("'old'", (r / "boot/grub/grub.cfg").read_text())
                self.assertEqual([x.name for n in ("hooks", "grub.d", "unit", "usr/local/libexec") for x in (r / n).iterdir()], [])
        (r / "boot/fail").write_text("nothing")
        p = go()
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn("new", (r / "boot/grub/grub.cfg").read_text())

    def test_an_updater_without_repair_is_refused(self):
        (self.r / "usr/local/bin/nyxus-update").write_text("#!/bin/bash\n")
        self.assertIn("too old", self.stage("--apply", 3))

    def test_the_hooks_stand_in_the_right_places(self):
        """marks are set after the restore point is made and before Arch's hook deletes; taken away after the images and the signing"""
        self.stage("--apply")
        ours = [p.name for p in (self.r / "etc/pacman.d/hooks").iterdir()]
        pre = sorted(["05-snap-pac-pre.hook", "60-mkinitcpio-remove.hook"] + [n for n in ours if n[0] == "5"])
        post = sorted(["90-mkinitcpio-install.hook", "zz-sbctl.hook", "zz-snap-pac-post.hook"] + [n for n in ours if n[0] == "z"])
        self.assertEqual(pre[1], "59-nyxus-kernel-busy.hook")
        self.assertEqual(post[2], "zz-sbz-nyxus-kernel-whole.hook")

    def test_the_scripts_in_it_are_sound(self):
        self.stage("--apply")
        for f, sh in (("usr/local/libexec/nyxus-kernel-guard", "bash"), ("etc/grub.d/42_nyxus_kernel_guard", "sh")):
            subprocess.run([sh, "-n", str(self.r / f)], check=True)
            self.assertTrue(os.access(self.r / f, os.X_OK))

    # ── the guard's own script, in a box with a made-up /boot ──
    def guard(self, verb, during="", preset=""):
        for n in ("boot/grub", "modules/1-a", "modules/2-b", "bin"):
            (self.r / n).mkdir(parents=True, exist_ok=True)
        for d, k in (("1-a", "linux"), ("2-b", "linux-lts")):
            (self.r / "modules" / d / "pkgbase").write_text(k + "\n")
            (self.r / "modules" / d / "vmlinuz").write_text("kernel")
        fake = self.r / "bin/ok"
        fake.write_text('#!/bin/bash\n[ "${0##*/}" != lsinitcpio ] || grep -q whole "$1"\n')
        fake.chmod(0o755)
        b = ["bwrap", "--unshare-all", "--die-with-parent", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--tmpfs", "/etc/mkinitcpio.d",
             "--bind", str(self.r / "boot"), "/boot", "--bind", str(self.r / "modules"), "/usr/lib/modules"]
        if preset:
            (self.r / "preset").mkdir(exist_ok=True)
            (self.r / "preset/linux.preset").write_text(preset)
            b += ["--bind", str(self.r / "preset"), "/etc/mkinitcpio.d"]
        (self.r / "snapshots/7").mkdir(parents=True, exist_ok=True)
        if Path("/.snapshots").is_dir():
            b += ["--bind", str(self.r / "snapshots"), "/.snapshots"]
        for n in ("pacman", "lsinitcpio", "sync", "systemctl"):
            b += ["--ro-bind", str(fake), "/usr/bin/" + n]
        g = self.r / "usr/local/libexec/nyxus-kernel-guard"
        r = subprocess.run(b + ["bash", "-c", during + ' bash "$1" "$2"', "-", str(g), verb], capture_output=True, text=True,
                           input="usr/lib/modules/1-a/vmlinuz\nusr/lib/modules/9-new/vmlinuz\n")
        self.assertEqual(r.returncode, 0, r.stderr)
        return r.stdout

    @unittest.skipUnless(shutil.which("bwrap"), "bwrap is not installed")
    def test_the_mark_stays_until_the_kernel_is_whole(self):
        self.stage("--apply")
        boot = self.r / "boot"
        self.guard("before")
        mark = boot / "nyxus-kernel-busy/linux"
        self.assertEqual([p.name for p in mark.parent.iterdir()], ["linux"])        # only the one that is replaced
        self.assertIn("not whole", self.guard("after"))                             # no kernel in /boot
        (boot / "vmlinuz-linux").write_text("kernel")
        (boot / "initramfs-linux.img").write_text("half")
        self.assertIn("not whole", self.guard("after"))                             # an image that cannot be read to its end
        self.assertTrue(mark.exists())
        (boot / "initramfs-linux.img").write_text("whole")
        self.assertEqual(self.guard("after"), "")
        self.assertFalse(mark.parent.exists())
        # a kernel that is one file has no such image
        (boot / "initramfs-linux.img").unlink()
        self.guard("before")
        uki = "PRESETS=('default')\ndefault_uki=\"/boot/linux.efi\"\n"
        self.assertIn("not whole", self.guard("after", preset=uki))
        (boot / "linux.efi").write_text("kernel and image")
        self.assertEqual(self.guard("after", preset=uki), "")
        self.assertFalse(mark.parent.exists())

    @unittest.skipUnless(shutil.which("bwrap"), "bwrap is not installed")
    def test_the_list_of_restore_points_is_copied_when_it_is_whole(self):
        self.stage("--apply")
        g = self.r / "boot/grub"
        g.mkdir(parents=True)
        (g / "grub-btrfs.cfg.bkp").write_text("old")            # grub-btrfs is writing it at this moment, and is done a second later
        self.guard("before", "(sleep 1; echo @snapshots/7/snapshot > /boot/grub/grub-btrfs.cfg; sleep 0.2; rm /boot/grub/grub-btrfs.cfg.bkp) &")
        self.assertEqual((g / "nyxus-restore-points.cfg").read_text(), "@snapshots/7/snapshot\n")

    @unittest.skipUnless(shutil.which("bwrap") and Path("/.snapshots").is_dir(), "needs bwrap and a /.snapshots folder")
    def test_the_copy_has_the_newest_restore_point_in_it(self):
        self.stage("--apply")
        g = self.r / "boot/grub"
        g.mkdir(parents=True)
        (g / "grub-btrfs.cfg").write_text("@snapshots/6/snapshot\n")               # not written again yet
        self.guard("before", "(sleep 1; echo @snapshots/7/snapshot > /boot/grub/grub-btrfs.cfg) &")
        self.assertEqual((g / "nyxus-restore-points.cfg").read_text(), "@snapshots/7/snapshot\n")

    @unittest.skipUnless(shutil.which("grub-script-check"), "grub is not installed")
    def test_the_menu_text_is_sound(self):
        self.stage("--apply")
        boot = self.r / "boot"
        boot.mkdir()
        env = {"PATH": "/usr/bin", "pkgdatadir": "/usr/share/grub", "GRUB_DEVICE": "/dev/null",  "GRUB_DISABLE_SUBMENU": "true", "grub_probe": "/usr/bin/true", "NYXUS_GUARD_BOOT_DIR": str(boot)}
        run = lambda: subprocess.run(["sh", str(self.r / "etc/grub.d/42_nyxus_kernel_guard")], env=env, capture_output=True, text=True, check=True).stdout
        self.assertEqual(run(), "")                             # no kernels: nothing to guard
        for k in ("linux-lts", "linux"):
            (boot / ("vmlinuz-" + k)).touch()
        out = run()
        subprocess.run(["grub-script-check"], input=out, text=True, check=True)
        self.assertLess(out.index("vmlinuz-linux\""), out.index("vmlinuz-linux-lts"))     # the main kernel is asked first
        self.assertIn("nyxus-restore-points>1>1", out)
        (boot / "initramfs-linux-fallback.img").touch()
        self.assertIn("nyxus-restore-points>1>2", run())
        self.assertNotIn("configfile", out)                     # it forgets which line is to start
        # a kernel whose files are away while the menu is made is still guarded: its mark names it
        (boot / "vmlinuz-linux").unlink()
        (boot / "nyxus-kernel-busy").mkdir()
        (boot / "nyxus-kernel-busy/linux").touch()
        self.assertIn("nyxus-kernel-busy/linux\"", run())


if __name__ == "__main__":
    unittest.main(verbosity=2)
