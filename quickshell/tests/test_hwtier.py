#!/usr/bin/env python3
"""tests for bin/nyxus-hwtier: made-up computers in a scratch folder (never this machine's /sys), and the write rules."""
import json
import os
import re
import stat
import subprocess
import sys
import tempfile
import unittest

TREE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = os.path.join(TREE, "bin", "nyxus-hwtier")
PCI_IDS = """# test list
1002  Advanced Micro Devices, Inc. [AMD/ATI]
\t1900  HawkPoint1
\t67df  Ellesmere [Radeon RX 570/580]
\t\t1002 0001  a board, not a card name
10de  NVIDIA Corporation
\t2d98  GB207M [GeForce RTX 5050 Max-Q / Mobile]
8086  Intel Corporation
\t46a6  Alder Lake-P GT2 [Iris Xe Graphics]
\t5916  HD Graphics 620
\t46d1  Alder Lake-N [UHD Graphics]
\tffff  Future Lake [Intel Arc Graphics 999]
"""


def w(p, text):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        f.write(text)


def txt(p):
    with open(p, encoding="utf-8") as f:
        return f.read()


class Machine:
    def __init__(self, box, cpu=("AuthenticAMD", 25, 117, "AMD Ryzen 7", 8, 16), avx2=True, ram_gib=15.0):
        self.root, self.home = os.path.join(box, "root"), os.path.join(box, "home")
        os.makedirs(self.home)
        os.makedirs(self.root + "/sys/class/drm")
        vendor, fam, model, name, cores, threads = cpu
        w(self.root + "/proc/cpuinfo", "\n".join(
            f"processor\t: {i}\nvendor_id\t: {vendor}\ncpu family\t: {fam}\nmodel\t\t: {model}\nmodel name\t: {name}\n"
            f"physical id\t: 0\ncore id\t\t: {i % cores}\ncpu cores\t: {cores}\nflags\t\t: fpu sse4_2{' avx2' if avx2 else ''}\n"
            for i in range(threads)))
        w(self.root + "/proc/meminfo", f"MemTotal:       {int(ram_gib * 1048576)} kB\nMemFree: 1 kB\n")
        w(self.root + "/usr/share/hwdata/pci.ids", PCI_IDS)
        self.n, self.egl = 0, "/nonexistent"

    def gpu(self, vendor, device, driver, pci, boot=False, screens=(), vram_mib=None, apu=None, kfd=None):
        card, dev = f"card{self.n}", f"{self.root}/sys/devices/pci/{pci}"
        w(dev + "/vendor", vendor + "\n")
        w(dev + "/device", device + "\n")
        w(dev + "/boot_vga", "1\n" if boot else "0\n")
        minor = 128 + self.n
        os.makedirs(f"{dev}/drm/renderD{minor}")
        if driver:
            os.makedirs(f"{self.root}/sys/bus/pci/drivers/{driver}", exist_ok=True)
            os.symlink(f"../../../bus/pci/drivers/{driver}", dev + "/driver")
        if vram_mib:
            w(dev + "/mem_info_vram_total", f"{vram_mib * 1048576}\n")
        if apu is not None:
            w(dev + "/hwmon/hwmon3/in0_label", "vddgfx\n")
            if apu:
                w(dev + "/hwmon/hwmon3/in1_label", "vddnb\n")
        if kfd:
            w(f"{self.root}/sys/class/kfd/kfd/topology/nodes/{self.n + 1}/properties",
              f"simd_count {kfd[1] * 2}\nsimd_per_cu 2\ngfx_target_version {kfd[0]}\ndrm_render_minor {minor}\n")
        os.makedirs(f"{self.root}/sys/class/drm/{card}")
        os.symlink(f"../../../devices/pci/{pci}", f"{self.root}/sys/class/drm/{card}/device")
        for name, mode in screens:
            w(f"{self.root}/sys/class/drm/{card}-{name}/status", "connected\n" if mode else "disconnected\n")
            w(f"{self.root}/sys/class/drm/{card}-{name}/modes", (mode or "") + "\n")
        self.n += 1
        return self

    def gl(self, body):
        self.egl = os.path.join(self.root, "eglinfo")
        w(self.egl, "#!/bin/sh\n" + body)
        os.chmod(self.egl, 0o755)
        return self

    def run(self, *args, root=False):
        env = {"PATH": "/usr/bin", "HOME": self.home, "NYXUS_HWTIER_ROOT": self.root, "NYXUS_HWTIER_EGLINFO": self.egl}
        cmd = [sys.executable, "-I", TOOL, *args]
        if root:
            cmd = [sys.executable, "-I", "-c", "import os,sys,runpy; os.geteuid=lambda: 0; sys.argv=sys.argv[1:]; "
                   "runpy.run_path(sys.argv[0], run_name='__main__')", TOOL, *args]
        return subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=30)

    def doc(self):
        r = self.run("--json")
        assert r.returncode == 0 and not r.stderr, r.stderr
        return json.loads(r.stdout)

    @property
    def settings(self):
        return self.home + "/.config/nyxus/settings.json"


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.k = 0

    def box(self, **kw):
        self.k += 1
        return Machine(os.path.join(self.tmp.name, str(self.k)), **kw)

    def alienware(self, **kw):
        return (self.box(**kw)
                .gpu("0x10de", "0x2d98", "nvidia", "0000:01:00.0", screens=[("HDMI-A-1", None)])
                .gpu("0x1002", "0x1900", "amdgpu", "0000:05:00.0", boot=True, screens=[("eDP-1", "1920x1200")],
                     vram_mib=512, apu=True, kfd=(110003, 12)))

    def why(self, m):
        d = m.doc()
        return d["tier"], {r["part"]: r["code"] for r in d["reasons"]}


INTEL = "GenuineIntel"


class Choice(Base):
    def test_alienware_is_full(self):
        d = self.alienware(ram_gib=14.9).doc()
        self.assertEqual((d["tier"], d["graphics"]["pci"], d["graphics"]["compute_units"]), ("full", "0000:05:00.0", 12))
        self.assertEqual([g["vendor"] for g in d["other_graphics"]], ["nvidia"])
        self.assertTrue(d["minimum"]["ok"])

    def test_msi_is_full_and_a_big_screen_steps_it_down(self):
        cpu = (INTEL, 6, 154, "12th Gen Intel(R) Core(TM) i7-12700H", 14, 20)
        m = self.box(cpu=cpu).gpu("0x8086", "0x46a6", "i915", "0000:00:02.0", boot=True, screens=[("eDP-1", "1920x1080")])
        d = m.doc()
        self.assertEqual((d["tier"], d["processor"]["name"]), ("full", "12th Gen Intel Core i7-12700H"))
        m = self.box(cpu=cpu).gpu("0x8086", "0x46a6", "i915", "0000:00:02.0", boot=True,
                                  screens=[("eDP-1", "1920x1080"), ("DP-1", "3840x2160")])
        self.assertEqual(self.why(m)[0], "balanced")
        self.assertEqual(self.why(m)[1]["graphics"], "gpu_pixels")

    def test_2017_laptop_is_balanced(self):
        m = self.box(cpu=(INTEL, 6, 142, "i5-7200U", 2, 4), ram_gib=7.6).gpu(
            "0x8086", "0x5916", "i915", "0000:00:02.0", boot=True, screens=[("eDP-1", "1366x768")])
        self.assertEqual(self.why(m), ("balanced", {"graphics": "gpu_builtin", "processor": "cpu_small", "memory": "ram_mid"}))
        self.assertTrue(m.doc()["minimum"]["ok"])

    def test_2012_laptop_is_light(self):
        m = self.box(cpu=(INTEL, 6, 58, "i5-3320M", 2, 4), avx2=False, ram_gib=7.5).gpu(
            "0x8086", "0x0166", "i915", "0000:00:02.0", boot=True, screens=[("LVDS-1", "1366x768")])
        self.assertEqual(self.why(m)[0], "light")
        self.assertEqual(self.why(m)[1]["graphics"], "gpu_old")

    def test_small_new_computer_with_4gb_is_light_and_below_minimum(self):
        m = self.box(cpu=(INTEL, 6, 190, "N100", 4, 4), ram_gib=3.7).gpu(
            "0x8086", "0x46d1", "i915", "0000:00:02.0", boot=True, screens=[("HDMI-A-1", "1920x1080")])
        d = m.doc()
        self.assertEqual((d["tier"], d["minimum"]["ok"], d["minimum"]["missing"][0]["code"]), ("light", False, "memory"))
        self.assertIn("Below the minimum: needs 8 GB of memory (this has 3.7 GB)", m.run("--explain").stdout)

    def test_8gb_ryzen_that_lends_memory_to_its_graphics_still_has_8gb(self):
        def ideapad(usable, lent):      # Ryzen 3 7320U, Radeon 610M
            return self.box(cpu=("AuthenticAMD", 23, 160, "AMD Ryzen 3 7320U", 4, 8), ram_gib=usable).gpu(
                "0x1002", "0x1506", "amdgpu", "0000:04:00.0", boot=True, screens=[("eDP-1", "1920x1080")],
                vram_mib=lent, apu=True, kfd=(100306, 2)).doc()
        d = ideapad(5.7, 2048)
        self.assertEqual((d["tier"], d["minimum"]["ok"], d["memory"]), ("balanced", True, {"gib": 5.7, "fitted_gib": 7.7}))
        self.assertEqual(ideapad(3.2, 512)["minimum"]["missing"][0]["have"], "3.7 GB")

    def test_unknown_newer_intel_is_never_taken_for_old(self):
        cpu = (INTEL, 6, 250, "future", 8, 16)
        self.assertEqual(self.why(self.box(cpu=cpu).gpu("0x8086", "0xffff", "xe", "0000:00:02.0", boot=True))[0], "full")
        self.assertEqual(self.why(self.box(cpu=cpu).gpu("0x8086", "0xeeee", "xe", "0000:00:02.0", boot=True))[0], "balanced")

    def test_amd_kinds(self):
        def amd(apu, vram, kfd):
            return self.why(self.box(ram_gib=31).gpu("0x1002", "0x67df", "amdgpu", "0000:06:00.0", boot=True, apu=apu,
                                                     vram_mib=vram, kfd=kfd, screens=[("DP-1", "1920x1080")]))
        self.assertEqual(amd(False, 8192, (80003, 36))[0], "full")                          # RX 580
        self.assertEqual((amd(False, 2048, None)[0], amd(False, 1024, None)[0]), ("balanced", "light"))
        self.assertEqual(amd(True, 512, (100306, 2))[0], "balanced")                        # 2 units beside a big processor
        self.assertEqual(amd(True, 512, (90002, 8))[0], "balanced")                         # Ryzen 3500U
        self.assertEqual(amd(True, 512, (80001, 3))[0], "light")                            # 2016 A-series
        self.assertEqual(amd(True, 512, None)[0], "balanced")                               # nothing reported

    def test_old_drivers_virtual_and_missing(self):
        for args, code in ((("0x10de", "0x1c03", "nouveau", "0000:01:00.0"), "gpu_legacy"),
                           (("0x1002", "0x6779", "radeon", "0000:01:00.0"), "gpu_legacy"),
                           (("0x1af4", "0x1050", "virtio-pci", "0000:00:01.0"), "gpu_virtual"),
                           (("0x8086", "0x46a6", None, "0000:00:02.0"), "gpu_no_driver")):
            t, why = self.why(self.box().gpu(*args, boot=True))
            self.assertEqual((t, why["graphics"]), ("light", code))
        t, why = self.why(self.box())
        self.assertEqual((t, why["graphics"]), ("light", "gpu_none"))
        self.assertFalse(self.box().doc()["minimum"]["ok"])

    def test_desktop_nvidia(self):
        self.assertEqual(self.why(self.box(ram_gib=31).gpu("0x10de", "0x2d98", "nvidia", "0000:01:00.0", boot=True))[0], "full")

    def test_unreadable_computer_still_answers(self):
        m = self.alienware()
        os.remove(m.root + "/proc/cpuinfo")
        os.remove(m.root + "/proc/meminfo")
        self.assertEqual(self.why(m)[0], "balanced")

    def test_json_and_explain_write_nothing(self):
        m = self.alienware()
        for a in ("--json", "--explain"):
            self.assertEqual(m.run(a).returncode, 0)
        self.assertEqual(os.listdir(m.home), [])
        self.assertEqual(m.run("--nope").returncode, 2)
        self.assertEqual(m.run().returncode, 2)


GOOD_GL = ("echo 'OpenGL core profile renderer: AMD Radeon 780M Graphics (radeonsi)'; "
           "echo 'OpenGL core profile version: 4.6 (Core Profile) Mesa'; echo 'OpenGL ES profile version: OpenGL ES 3.2 Mesa'\n")


class FirstBoot(Base):
    def test_new_account(self):
        m = self.alienware().gl('[ "$DRI_PRIME" = pci-0000_05_00_0 ] || exit 9\n' + GOOD_GL)
        r = m.run("--first-boot")
        self.assertEqual((r.returncode, r.stdout.strip(), r.stderr), (0, "nyxus-hwtier: full (written)", ""))
        self.assertEqual(json.loads(txt(m.settings)), {"quality_tier": "full"})
        self.assertEqual(stat.S_IMODE(os.stat(m.settings).st_mode), 0o600)
        rec = json.loads(txt(m.home + "/.local/state/nyxus/hwtier.json"))
        self.assertEqual((rec["setting"], rec["gl"]["gl"], rec["gl"]["gles"]), ("full", [4, 6], [3, 2]))
        self.assertEqual(m.doc()["gl"]["renderer"], "AMD Radeon 780M Graphics (radeonsi)")       # remembered for Settings
        self.assertEqual(m.doc()["setting"], "full")
        self.assertEqual([f for f in os.listdir(m.home + "/.config/nyxus")], ["settings.json"])   # no leftover temp file

    def test_account_in_use_is_left_byte_for_byte(self):
        m = self.alienware()
        for text in ('{"schema_version":5,  "look_set":"ice"}', '{"quality_tier":"light"}', '{"quality_tier":""}'):
            w(m.settings, text)
            before = os.stat(m.settings)
            r = m.run("--first-boot")
            self.assertEqual((r.returncode, txt(m.settings)), (0, text))
            self.assertEqual((os.stat(m.settings).st_ino, os.stat(m.settings).st_mtime_ns), (before.st_ino, before.st_mtime_ns))
            self.assertIn("nothing written", r.stdout)
            self.assertEqual(os.listdir(m.home), [".config"])

    def test_existing_adds_only_the_key(self):
        m = self.alienware()
        w(m.settings, '{"schema_version": 5, "look_set": "ice", "n": {"a": [1, "é"]}}')
        os.chmod(m.settings, 0o640)
        self.assertEqual(m.run("--first-boot", "--existing").returncode, 0)
        self.assertEqual(json.loads(txt(m.settings)),
                         {"schema_version": 5, "look_set": "ice", "n": {"a": [1, "é"]}, "quality_tier": "full"})
        self.assertEqual(stat.S_IMODE(os.stat(m.settings).st_mode), 0o640)

    def test_after_reset_everything_the_tier_is_chosen_again(self):
        m = self.alienware()
        w(m.settings, '{"schema_version": 5}')
        m.run("--first-boot")
        self.assertEqual(json.loads(txt(m.settings)), {"schema_version": 5, "quality_tier": "full"})

    def test_broken_settings_are_not_touched(self):
        m = self.alienware()
        for text in ('{"look_set": ', '[1]'):
            w(m.settings, text)
            r = m.run("--first-boot", "--existing")
            self.assertEqual((r.returncode, txt(m.settings)), (3, text))

    def test_linked_settings_file_stays_a_link(self):
        m = self.alienware()
        w(m.home + "/dots/s.json", "{}")
        os.makedirs(os.path.dirname(m.settings))
        os.symlink(m.home + "/dots/s.json", m.settings)
        m.run("--first-boot")
        self.assertTrue(os.path.islink(m.settings))
        self.assertEqual(json.loads(txt(m.home + "/dots/s.json")), {"quality_tier": "full"})

    def test_root_is_refused(self):
        m = self.alienware()
        self.assertEqual(m.run("--first-boot", root=True).returncode, 2)
        self.assertEqual(os.listdir(m.home), [])

    def test_opengl_answers_count(self):
        for body, code in (("echo 'OpenGL core profile renderer: llvmpipe (LLVM 22, 256 bits)'\n", "gpu_software"),
                           ("echo 'OpenGL core profile renderer: X'; echo 'OpenGL ES profile version: OpenGL ES 3.0 Mesa'\n", "gpu_old_gl")):
            m = self.alienware().gl(body)
            m.run("--first-boot")
            self.assertEqual(json.loads(txt(m.settings)), {"quality_tier": "light"})
            self.assertEqual(self.why(m)[1]["graphics"], code)

    def test_a_silent_or_stuck_opengl_never_blocks_the_start(self):
        for body in ("exit 1\n", "exec sleep 60\n"):
            m = self.alienware().gl(body)
            self.assertEqual(m.run("--first-boot").stdout.strip(), "nyxus-hwtier: full (written)")


class ShellSide(unittest.TestCase):
    """The full tier is the shell as it was before tiers existed: its numbers may not drift."""
    def test_full_tier_is_the_shipped_numbers(self):
        src = txt(os.path.join(TREE, "Theme.qml"))
        row = re.search(r'"full":\s+\(\{ ("swirl".*?) \}\)', src).group(1)
        self.assertEqual(json.loads("{" + row + "}"), {"swirl": "full", "bar_hz": 72, "sky_hz": 25, "viz_ms": 13, "sweep": True})
        rungs = re.findall(r'"(full|balanced|light)":\s+\(\{ "swirl": "(\w+)"', src)
        self.assertEqual(rungs, [("full", "full"), ("balanced", "medium"), ("light", "low")])

    def test_no_key_means_full(self):
        src = txt(os.path.join(TREE, "Prefs.qml"))
        self.assertIn('property string quality_tier: ""', src)
        self.assertIn('qualityTier: qualityTierSet ? adapter.quality_tier : "full"', src)


if __name__ == "__main__":
    unittest.main(verbosity=1)
