#!/usr/bin/env python3
"""Q-036: updates-io.py against fake /proc, fake module version, fake pacman log, fake timers."""
import json, os, stat, subprocess, sys, tempfile, unittest
from pathlib import Path

IO = Path(__file__).resolve().parent.parent / "updates-io.py"
BOOT = 1796350000  # 2026-12-03 ~20:46 UTC


def run(verb, env):
    e = {"PATH": os.environ["PATH"], "HOME": os.environ.get("HOME", "/")}
    e.update(env)
    r = subprocess.run([sys.executable, "-I", str(IO), verb], env=e, capture_output=True, text=True, check=True)
    return json.loads(r.stdout)


class T(unittest.TestCase):
    def setUp(self):
        self.d = Path(tempfile.mkdtemp())
        mods = self.d / "modules"
        for rel in ("7.3.6-arch1-2", "7.3.7-arch1-1", "6.18.66-1-lts"):
            (mods / rel).mkdir(parents=True)
            (mods / rel / "modules.dep").write_text("")
        self.env = {"NYXUS_UPD_RELEASE": "7.3.6-arch1-2", "NYXUS_UPD_MODULES": str(mods),
                    "NYXUS_UPD_NVRM": str(self.d / "nvrm"), "NYXUS_UPD_PKGS": str(self.d / "pkgs"),
                    "NYXUS_UPD_BTIME": str(BOOT), "NYXUS_UPD_PACLOG": str(self.d / "pacman.log")}
        (self.d / "nvrm").write_text("NVRM version: NVIDIA UNIX Open Kernel Module for x86_64  620.73.04  Release Build  (x)\n")
        (self.d / "pkgs").write_text("nvidia-utils 620.73.04-1\n")
        (self.d / "pacman.log").write_text("")

    def mods(self, rel):  # remove a module dir
        import shutil; shutil.rmtree(Path(self.env["NYXUS_UPD_MODULES"]) / rel)

    def test_nothing(self):
        r = run("restartneeded", self.env)
        self.assertFalse(r["needed"]); self.assertEqual(r["reasons"], [])

    def test_kernel(self):
        self.mods("7.3.6-arch1-2")
        r = run("restartneeded", self.env)
        self.assertTrue(r["needed"]); self.assertEqual(r["reasons"][0]["kind"], "kernel")
        self.assertEqual(r["reasons"][0]["installed"], "7.3.7-arch1-1"); self.assertEqual(r["what"], "the kernel")

    def test_nvidia(self):
        (self.d / "pkgs").write_text("nvidia-utils 1:620.85.02-1\n")
        r = run("restartneeded", self.env)
        self.assertTrue(r["needed"]); self.assertEqual(r["reasons"][0]["kind"], "nvidia")
        self.assertEqual((r["reasons"][0]["running"], r["reasons"][0]["installed"]), ("620.73.04", "620.85.02"))

    def test_core_after_boot_only(self):
        (self.d / "pacman.log").write_text(
            "[2026-12-03T10:00:00+0000] [ALPM] upgraded glibc (1 -> 2)\n"            # before boot: ignored
            "[2026-12-04T05:17:00+0000] [ALPM] upgraded mesa (1:26.3.1-3 -> 1:26.3.2-1)\n"
            "[2026-12-04T05:17:01+0000] [ALPM] upgraded qt6-base (6.12.1-1 -> 6.12.2-1)\n"
            "[2026-12-04T05:17:02+0000] [ALPM] upgraded firefox (1 -> 2)\n")
        r = run("restartneeded", self.env)
        self.assertEqual([x["package"] for x in r["reasons"]], ["mesa", "qt6-base"])
        self.assertEqual(r["what"], "the graphics stack and the Qt toolkit")

    def test_shell_only_for_qt(self):
        (self.d / "pacman.log").write_text("[2026-12-04T05:17:01+0000] [ALPM] upgraded qt6-base (6.12.1-1 -> 6.12.2-1)\n")
        self.assertTrue(run("restartneeded", self.env)["shell_only"])
        (self.d / "pacman.log").write_text("[2026-12-04T05:17:01+0000] [ALPM] upgraded qt6-base (1 -> 2)\n[2026-12-04T05:17:02+0000] [ALPM] upgraded glibc (1 -> 2)\n")
        self.assertFalse(run("restartneeded", self.env)["shell_only"])
        self.assertFalse(run("restartneeded", {**self.env, "NYXUS_UPD_PACLOG": str(self.d / "none")})["shell_only"])

    def test_all_three(self):
        self.mods("7.3.6-arch1-2")
        (self.d / "pkgs").write_text("nvidia-utils 620.85.02-1\n")
        (self.d / "pacman.log").write_text("[2026-12-04T05:17:00+0000] [ALPM] upgraded glibc (1 -> 2)\n")
        r = run("restartneeded", self.env)
        self.assertEqual(r["what"], "the kernel, the NVIDIA graphics driver and the system core")
        self.assertIn("kernel:", r["sig"])

    def test_no_nvidia_module_is_fine(self):
        (self.d / "nvrm").unlink()
        (self.d / "pkgs").write_text("nvidia-utils 620.85.02-1\n")
        self.assertFalse(run("restartneeded", self.env)["needed"])

    def test_notes_groups(self):
        (self.d / "pacman.log").write_text(
            "[2026-12-04T05:16:00-0500] [ALPM] transaction started\n"
            "[2026-12-04T05:16:10-0500] [ALPM] upgraded linux (7.3.6.arch1-2 -> 7.3.7.arch1-1)\n"
            "[2026-12-04T05:16:11-0500] [ALPM] upgraded nvidia-utils (620.73.04-1 -> 620.85.02-1)\n"
            "[2026-12-04T05:16:12-0500] [ALPM] upgraded glow (3.0.0-2 -> 3.1.0-1)\n"
            "[2026-12-04T05:17:00-0500] [ALPM] transaction completed\n")
        # lastupdate keeps only the last 45 days relative to now: use a current stamp
        from datetime import datetime
        now = datetime.now().strftime("%Y-%m-%dT%H:%M:%S")
        txt = (self.d / "pacman.log").read_text().replace("2026-12-04T05:1", now[:14] + "1").replace("-0500", "")
        (self.d / "pacman.log").write_text(txt)
        r = run("notes", self.env)
        self.assertTrue(r["found"])
        keys = [g["key"] for g in r["groups"]]
        self.assertEqual(keys, ["system", "drivers", "apps"])
        self.assertIn("needs a restart", r["groups"][0]["items"][0]["plain"])
        self.assertEqual(r["summary"], "1 system, 1 drivers and 1 apps")

    def test_notes_no_log(self):
        self.env["NYXUS_UPD_PACLOG"] = str(self.d / "missing.log")
        self.assertFalse(run("notes", self.env)["ok"])

    def test_cadence_fake_timers(self):
        sc = self.d / "systemctl"
        sc.write_text("""#!/bin/sh
case "$*" in
 *--user*) printf 'UnitFileState=enabled\\nTimersMonotonic={ OnUnitActiveUSec=6h ; next_elapse=1h }\\n' ;;
 *) printf 'UnitFileState=enabled\\nActiveState=active\\nTimersCalendar={ OnCalendar=*-*-* 05:00:00 ; next_elapse=Sat }\\n' ;;
esac
""")
        sc.chmod(sc.stat().st_mode | stat.S_IXUSR)
        self.env["NYXUS_UPD_SYSTEMCTL"] = str(sc)
        r = run("cadence", self.env)
        self.assertEqual((r["install"], r["check"]), ("daily around 05:00", "every 6 hours"))
        sc.write_text("#!/bin/sh\nprintf 'UnitFileState=disabled\\nActiveState=inactive\\n'\n")
        r = run("cadence", self.env)
        self.assertFalse(r["install_enabled"]); self.assertEqual(r["install"], "")


if __name__ == "__main__":
    unittest.main()
