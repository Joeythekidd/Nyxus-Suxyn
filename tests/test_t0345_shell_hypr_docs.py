#!/usr/bin/env python3
"""T-0345 regression tests covering PRP-0004, PRP-0574 (docs), PRP-0164, PRP-0280, PRP-0279, PRP-0340, PRP-0402.

Run: python3 -B tests/test_t0345_shell_hypr_docs.py   (exit 0 = PASS)
"""
from __future__ import annotations

import importlib.util
import os
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
HYPR_BIN = REPO / "opt/hyprland-0.56.2/bin/Hyprland"
HYPR_LIB = REPO / "opt/hyprland-0.56.2/lib"
QMLTESTRUNNER = Path("/usr/lib/qt6/bin/qmltestrunner")


def _extract_hooks(text: str) -> list[str]:
    return re.findall(r"HOOKS=\(([^)]+)\)", text)


class TestDiskEncryptionPlan(unittest.TestCase):
    """PRP-0004: docs/DISK-ENCRYPTION-PLAN.md matches T-0009 busybox HOOKS and warns against systemd+sd-encrypt."""

    def test_documents_working_busybox_hooks_and_snapshot_warning(self) -> None:
        plan = (REPO / "docs/DISK-ENCRYPTION-PLAN.md").read_text(encoding="utf-8")
        dropin = (
            REPO / "iso-builder/profile/airootfs/etc/mkinitcpio.conf.d/10-nyxus-plymouth.conf"
        ).read_text(encoding="utf-8")
        dropin_hooks = _extract_hooks(dropin)[-1]
        expected_fde = dropin_hooks.replace(" filesystems ", " encrypt filesystems ")

        self.assertIn(f"HOOKS=({expected_fde})", plan)
        self.assertIn("cryptdevice=UUID=<luks-uuid>:root root=/dev/mapper/root", plan)
        self.assertIn("grub-btrfs-overlayfs", plan)
        self.assertRegex(plan, r"(?i)do NOT switch.*systemd.*sd-encrypt")
        self.assertRegex(plan, r"(?i)no-op.*read-only Btrfs snapshot|breaks read-only Btrfs snapshot boot")
        self.assertNotIn("switch from busybox to systemd so the TPM can unlock", plan)


class TestIsoTestedHardware(unittest.TestCase):
    """PRP-0574 docs half: docs/ISO.md lists all three tested laptops plus VM cleanly."""

    def test_three_laptops_and_vm_in_iso_md(self) -> None:
        text = (REPO / "docs/ISO.md").read_text(encoding="utf-8")
        section = text.split("## Tested hardware", 1)[1].split("\n---", 1)[0]

        self.assertIn("Honestly: **three laptops, all the author's, plus one virtual machine.**", section)
        self.assertNotIn("two laptops", section.lower())
        self.assertIn("Ryzen 7 260, Radeon 780M, RTX 5050 Mobile, 24 GB RAM, UEFI", section)
        self.assertIn("Intel Core i7-12700H, RTX 3060, 8 GB RAM", section)
        self.assertIn("docs/from-msi/", section)
        self.assertIn("Ryzen 3 7320U, Radeon 610M, 6 GB usable RAM", section)
        self.assertIn("Reduce motion", section)
        self.assertIn("QEMU/KVM virtual machine", section)

        rows = [ln for ln in section.splitlines() if ln.startswith("| ") and not ln.startswith("| Machine |")]
        self.assertEqual(len(rows), 4, f"expected 3 laptops + 1 VM rows, got: {rows}")

    def test_check_personal_passes(self) -> None:
        r = subprocess.run(
            [sys.executable, "-B", str(REPO / "scripts/check-personal.py"), "--root", str(REPO)],
            capture_output=True,
            text=True,
            timeout=60,
        )
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)


class TestShellRestartBackoffWake(unittest.TestCase):
    """PRP-0164: bin/nyxus-shell-restart wakes a supervisor in backoff via SIGUSR1 while keeping lock safety."""

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory(prefix="t0345-restart-")
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.bin = self.tmp / "bin"
        self.bin.mkdir()
        self.state = self.tmp / "state"
        self.state.mkdir()
        self.procs: list[subprocess.Popen[str]] = []
        self.addCleanup(self._reap_procs)

        # Fake hyprctl controlled by state/locked (default "false"); verifies expected HIS.
        hyprctl = self.bin / "hyprctl"
        hyprctl.write_text(
            "#!/usr/bin/env bash\n"
            f'echo "his=${{HYPRLAND_INSTANCE_SIGNATURE:-}} args=$*" >> "{self.state}/hyprctl.log"\n'
            'if [[ "$1" == "locked" ]]; then\n'
            f'  cat "{self.state}/locked"\n'
            "  exit 0\n"
            "fi\n"
            "exit 1\n",
            encoding="utf-8",
        )
        hyprctl.chmod(0o755)

        # Fake qs controlled by state/ipc_state (default "open").
        qs = self.bin / "qs"
        qs.write_text(
            "#!/usr/bin/env bash\n"
            f'echo "wl=${{WAYLAND_DISPLAY:-}} args=$*" >> "{self.state}/qs.log"\n'
            f'if [[ -f "{self.state}/ipc_state" ]]; then\n'
            f'  cat "{self.state}/ipc_state"\n'
            "  exit 0\n"
            "fi\n"
            "exit 1\n",
            encoding="utf-8",
        )
        qs.chmod(0o755)

        # Fake pgrep that resolves real test process PIDs from state files.
        pgrep = self.bin / "pgrep"
        pgrep.write_text(
            "#!/usr/bin/env bash\n"
            'if [[ "$1" == "-f" && "$2" == *nyxus-shell-supervisor* ]]; then\n'
            f'  [[ -s "{self.state}/sup.pid" ]] && cat "{self.state}/sup.pid" && exit 0\n'
            "  exit 1\n"
            'elif [[ "$1" == "-x" && "$2" == "qs" ]]; then\n'
            f'  [[ -s "{self.state}/qs.pids" ]] && cat "{self.state}/qs.pids" && exit 0\n'
            "  exit 1\n"
            'elif [[ "$1" == "-x" && "$2" == "hyprlock" ]]; then\n'
            f'  [[ -s "{self.state}/hyprlock.pids" ]] && cat "{self.state}/hyprlock.pids" && exit 0\n'
            "  exit 1\n"
            "fi\n"
            "exit 1\n",
            encoding="utf-8",
        )
        pgrep.chmod(0o755)

        (self.state / "locked").write_text("false\n", encoding="utf-8")
        (self.state / "ipc_state").write_text("open\n", encoding="utf-8")

    def _reap_procs(self) -> None:
        for p in self.procs:
            if p.poll() is None:
                try:
                    os.killpg(p.pid, signal.SIGTERM)
                except OSError:
                    p.terminate()
        for p in self.procs:
            if p.poll() is None:
                try:
                    p.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    try:
                        os.killpg(p.pid, signal.SIGKILL)
                    except OSError:
                        p.kill()
                    p.wait(timeout=3)

    def _spawn_fake_supervisor(
        self,
        *,
        with_child: bool = False,
        his: str | None = "his-t0345",
        wl: str | None = "wayland-t0345",
    ) -> subprocess.Popen[str]:
        script = self.tmp / "fake-sup.sh"
        script.write_text(
            "#!/usr/bin/env bash\n"
            "set -u\n"
            "child=0\n"
            "spawn_child() {\n"
            "  sleep 60 &\n"
            "  child=$!\n"
            f'  printf "%s\\n" "$child" > "{self.state}/qs.pids"\n'
            f'  printf "spawn %s\\n" "$child" >> "{self.state}/sup.events"\n'
            "}\n"
            "on_usr1() {\n"
            f'  printf "usr1\\n" >> "{self.state}/sup.events"\n'
            "  spawn_child\n"
            "}\n"
            "on_term() {\n"
            '  (( child > 0 )) && kill "$child" 2>/dev/null || true\n'
            "  exit 0\n"
            "}\n"
            "trap on_usr1 USR1\n"
            "trap on_term TERM INT\n"
            f'printf "%s\\n" "$$" > "{self.state}/sup.pid"\n'
            f'if [[ "{1 if with_child else 0}" == "1" ]]; then\n'
            "  spawn_child\n"
            "fi\n"
            f'printf "ready\\n" > "{self.state}/sup.ready"\n'
            "while :; do\n"
            "  if (( child > 0 )) && ! kill -0 \"$child\" 2>/dev/null; then\n"
            '    wait "$child" 2>/dev/null || true\n'
            f'    printf "child_exited %s\\n" "$child" >> "{self.state}/sup.events"\n'
            "    spawn_child\n"
            "  fi\n"
            "  sleep 0.05\n"
            "done\n",
            encoding="utf-8",
        )
        script.chmod(0o755)
        env = {"PATH": "/usr/bin:/bin", "HOME": str(self.tmp)}
        if his is not None:
            env["HYPRLAND_INSTANCE_SIGNATURE"] = his
        if wl is not None:
            env["WAYLAND_DISPLAY"] = wl
        p = subprocess.Popen(
            ["bash", str(script)],
            env=env,
            start_new_session=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            text=True,
        )
        self.procs.append(p)
        deadline = time.time() + 5.0
        while time.time() < deadline and not (self.state / "sup.ready").exists():
            time.sleep(0.02)
        self.assertTrue((self.state / "sup.ready").exists(), "fake supervisor did not become ready")
        return p

    def _spawn_fake_hyprlock(self, wl: str | None) -> subprocess.Popen[str]:
        env = {"PATH": "/usr/bin:/bin", "HOME": str(self.tmp)}
        if wl is not None:
            env["WAYLAND_DISPLAY"] = wl
        p = subprocess.Popen(
            ["sleep", "60"],
            env=env,
            start_new_session=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            text=True,
        )
        self.procs.append(p)
        (self.state / "hyprlock.pids").write_text(f"{p.pid}\n", encoding="utf-8")
        return p

    def _run_restart(self, *args: str) -> subprocess.CompletedProcess[str]:
        env = {
            "PATH": f"{self.bin}:/usr/bin:/bin",
            "HOME": str(self.tmp),
            "XDG_RUNTIME_DIR": str(self.tmp),
            "NYXUS_QS_CONFIG": str(self.tmp / "shell.qml"),
            "NYXUS_HYPRCTL": str(self.bin / "hyprctl"),
        }
        return subprocess.run(
            ["bash", str(REPO / "bin/nyxus-shell-restart"), *args],
            env=env,
            capture_output=True,
            text=True,
            timeout=15,
        )

    def _events(self) -> list[str]:
        f = self.state / "sup.events"
        return f.read_text(encoding="utf-8").splitlines() if f.exists() else []

    def test_no_supervisor_refuses(self) -> None:
        r = self._run_restart("--check")
        self.assertEqual(r.returncode, 1)
        self.assertIn("no live nyxus-shell-supervisor", r.stderr)

    def test_backoff_check_exits_zero_without_sending_sigusr1(self) -> None:
        self._spawn_fake_supervisor(with_child=False)
        r = self._run_restart("--check")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("unlocked", r.stderr)
        self.assertIn("backoff", r.stderr)
        self.assertNotIn("usr1", self._events())
        self.assertIn("his=his-t0345 args=locked", (self.state / "hyprctl.log").read_text(encoding="utf-8"))

    def test_backoff_refuses_when_hyprland_locked(self) -> None:
        self._spawn_fake_supervisor(with_child=False)
        (self.state / "locked").write_text("true\n", encoding="utf-8")
        r = self._run_restart()
        self.assertEqual(r.returncode, 1)
        self.assertIn("NOT restarting", r.stderr)
        self.assertNotIn("usr1", self._events())

    def test_backoff_refuses_when_hyprlock_on_same_display(self) -> None:
        self._spawn_fake_supervisor(with_child=False, wl="wayland-t0345")
        self._spawn_fake_hyprlock("wayland-t0345")
        r = self._run_restart()
        self.assertEqual(r.returncode, 1)
        self.assertIn("hyprlock", r.stderr)
        self.assertNotIn("usr1", self._events())

    def test_backoff_ignores_hyprlock_on_other_display(self) -> None:
        self._spawn_fake_supervisor(with_child=False, wl="wayland-t0345")
        self._spawn_fake_hyprlock("wayland-other")
        r = self._run_restart("--check")
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_backoff_refuses_when_supervisor_env_missing(self) -> None:
        self._spawn_fake_supervisor(with_child=False, his=None, wl="wayland-t0345")
        r = self._run_restart()
        self.assertEqual(r.returncode, 1)
        self.assertIn("cannot read the supervisor environment", r.stderr)
        self.assertNotIn("usr1", self._events())

    def test_backoff_sends_sigusr1_and_waits_for_new_qs_ipc(self) -> None:
        self._spawn_fake_supervisor(with_child=False)
        r = self._run_restart()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("sent SIGUSR1 to supervisor", r.stderr)
        self.assertIn("is up and answers IPC (lock state: open)", r.stderr)
        events = self._events()
        self.assertIn("usr1", events)
        self.assertTrue(any(e.startswith("spawn ") for e in events), events)

    def test_normal_restart_with_live_qs_still_works(self) -> None:
        self._spawn_fake_supervisor(with_child=True)
        old_pid = (self.state / "qs.pids").read_text(encoding="utf-8").strip()
        chk = self._run_restart("--check")
        self.assertEqual(chk.returncode, 0, chk.stderr)
        self.assertEqual((self.state / "qs.pids").read_text(encoding="utf-8").strip(), old_pid)

        # Locked shell IPC still refuses to kill qs.
        (self.state / "ipc_state").write_text("locked\n", encoding="utf-8")
        locked = self._run_restart()
        self.assertEqual(locked.returncode, 1)
        self.assertEqual((self.state / "qs.pids").read_text(encoding="utf-8").strip(), old_pid)

        # Open shell IPC sends SIGTERM to qs (not SIGUSR1 to supervisor) and waits for respawn.
        (self.state / "ipc_state").write_text("open\n", encoding="utf-8")
        r = self._run_restart()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn(f"sent SIGTERM to qs {old_pid}", r.stderr)
        self.assertNotIn("usr1", self._events())
        new_pid = (self.state / "qs.pids").read_text(encoding="utf-8").strip()
        self.assertNotEqual(new_pid, old_pid)


GAMEMODE_DND_QML = r"""import QtQuick
import QtTest
import Quickshell
import "../shell"

Item {
    function gmOffCalls() {
        return Quickshell.calls.filter(function (c) { return c.length === 2 && c[0] === "nyxus-gamemode" && c[1] === "off"; }).length;
    }

    TestCase {
        name: "GameModeDndOff"

        function init() {
            SettingsStore.store = {};
            Quickshell.calls = [];
            Sys.hydrateDnd();
            Quickshell.calls = [];
        }

        function test_1_dnd_off_ends_game_mode_and_runs_helper_once() {
            compare(Sys.applyModeAction("game", "on"), "on");
            compare(Sys.gameMode, true);
            compare(Sys.dnd, true);
            compare(gmOffCalls(), 0);

            Sys.dnd = false;
            compare(Sys.gameMode, false);
            compare(Sys.dnd, false);
            compare(SettingsStore.boolValue("game_mode_on", true), false);
            compare(SettingsStore.boolValue("notify_dnd", true), false);
            compare(gmOffCalls(), 1, "manual DND off while Game Mode active must invoke nyxus-gamemode off once");

            // Simulate nyxus-gamemode off calling back via IPC (`modes set game off`).
            compare(Sys.applyModeAction("game", "off"), "off");
            compare(Sys.dnd, false);
            compare(gmOffCalls(), 1, "IPC callback must not double-invoke nyxus-gamemode off");
        }

        function test_2_toggle_game_mode_off_via_script_does_not_double_invoke() {
            Sys.applyModeAction("game", "on");
            compare(gmOffCalls(), 0);
            Sys.applyModeAction("game", "off");
            compare(Sys.gameMode, false);
            compare(Sys.dnd, false);
            compare(gmOffCalls(), 0, "setMode('game', false) from script IPC must not re-invoke nyxus-gamemode off");
        }

        function test_3_dnd_off_while_focus_only_does_not_call_gamemode() {
            Sys.applyModeAction("focus", "on");
            compare(Sys.focusMode, true);
            compare(Sys.gameMode, false);
            Sys.dnd = false;
            compare(Sys.focusMode, false);
            compare(gmOffCalls(), 0);
        }

        function test_4_dnd_was_on_before_game_mode_stays_off_after_manual_dnd_off() {
            Sys.dnd = true;
            Sys.applyModeAction("game", "on");
            compare(Sys.gameMode, true);
            compare(Sys.dnd, true);

            Sys.dnd = false;
            compare(Sys.gameMode, false);
            compare(Sys.dnd, false);
            compare(gmOffCalls(), 1);

            // Callback from nyxus-gamemode off must NOT restore pre-game DND=true.
            Sys.applyModeAction("game", "off");
            compare(Sys.dnd, false);
            compare(gmOffCalls(), 1);
        }

        function test_5_hydrate_persisted_game_mode_is_idempotent_and_clears_cleanly() {
            SettingsStore.store = { notify_dnd: false, focus_mode_on: false, game_mode_on: true };
            Sys.hydrateDnd();
            compare(Sys.gameMode, true);
            compare(Sys.dnd, true);
            compare(gmOffCalls(), 0, "hydrateDnd must not invoke nyxus-gamemode off on startup");

            // Calling hydrateDnd again while gameMode is active must not falsely trigger onDndChanged.
            Sys.hydrateDnd();
            compare(Sys.gameMode, true);
            compare(Sys.dnd, true);
            compare(gmOffCalls(), 0, "repeated hydrateDnd must stay guarded by _modeBusy");

            Sys.dnd = false;
            compare(Sys.gameMode, false);
            compare(gmOffCalls(), 1, "manual DND off after hydrated game_mode_on=true invokes nyxus-gamemode off");
        }
    }
}
"""


class TestSysQmlGameModeDndOff(unittest.TestCase):
    """PRP-0280: Sys.qml ends Game Mode cleanly via nyxus-gamemode off when DND is turned off."""

    def test_sys_qml_gamemode_dnd_wiring(self) -> None:
        if not QMLTESTRUNNER.exists():
            self.skipTest("Qt 6 qmltestrunner is not installed")
        spec = importlib.util.spec_from_file_location("nyx_wave1_6", REPO / "tests/test_audit_pack_wave1_6.py")
        assert spec is not None and spec.loader is not None
        p6 = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(p6)
        lp = p6.lock_power()
        read = lambda f: (REPO / "quickshell" / f).read_text(encoding="utf-8")
        copies = {f: read(f) for f in ("Sys.qml", "Reminders.qml", "HealthGate.js", "BtModel.js", "NotifyRules.js")}
        prefs = lp.SIBLINGS["Prefs"].replace("QtObject {", 'QtObject { property string timeFmt: "HH:mm";', 1)
        rc, res, out = p6.engine(self, lp.MODULES, {**lp.SIBLINGS, "Prefs": prefs}, {}, copies, GAMEMODE_DND_QML)
        self.assertEqual((rc, [k for k, v in res.items() if v != "PASS"]), (0, []), out[-4000:])
        self.assertEqual(sum(k.startswith("GameModeDndOff::test_") for k in res), 5, res)
        self.assertNotRegex(out, r"TypeError|ReferenceError")


class TestHyprlandConfigEnvAndSources(unittest.TestCase):
    """PRP-0279 & PRP-0340: Hyprland env fallbacks and conf.d sources (gamemode + release-bind)."""

    def test_env_fallbacks_and_source_ordering(self) -> None:
        text = (REPO / "hypr/hyprland.conf").read_text(encoding="utf-8")
        active = [ln.strip() for ln in text.splitlines() if ln.strip() and not ln.lstrip().startswith("#")]

        self.assertIn("env = QT_QPA_PLATFORM,wayland;xcb", active)
        self.assertIn("env = SDL_VIDEODRIVER,wayland,x11", active)
        self.assertNotIn("env = QT_QPA_PLATFORM,wayland", active)
        self.assertNotIn("env = SDL_VIDEODRIVER,wayland", active)

        src_freeform = "source = ~/.config/hypr/conf.d/nyxus-freeform.conf"
        src_gamemode = "source = ~/.config/hypr/conf.d/nyxus-gamemode.conf"
        src_user_rules = "source = ~/.config/hypr/conf.d/nyxus-user-rules.conf"
        src_release = "source = ~/.config/hypr/conf.d/nyxus-release-bind.conf"
        perm_last = "permission = hl-virtual-keyboard-.*, keyboard, ask"

        for line in (src_freeform, src_gamemode, src_user_rules, src_release, perm_last):
            self.assertIn(line, active)

        self.assertLess(active.index(src_freeform), active.index(src_gamemode))
        self.assertLess(active.index(src_gamemode), active.index(src_user_rules))
        self.assertLess(active.index(src_release), active.index(perm_last))

    def test_hypr_safe_gate_clean(self) -> None:
        r = subprocess.run(
            [sys.executable, "-B", str(REPO / "scripts/hypr-safe-gate.py"), str(REPO / "hypr/hyprland.conf"), "--check"],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_hyprland_verify_config_accepts_full_tree(self) -> None:
        if not HYPR_BIN.exists():
            self.skipTest("opt/hyprland-0.56.2 is not present")
        with tempfile.TemporaryDirectory(prefix="t0345-hypr-") as td:
            root = Path(td)
            home = root / "home"
            run = root / "run"
            run.mkdir(mode=0o700)
            shutil.copytree(REPO / "hypr", home / ".config/hypr")
            r = subprocess.run(
                [str(HYPR_BIN), "--verify-config", "-c", str(home / ".config/hypr/hyprland.conf")],
                env={
                    "HOME": str(home),
                    "XDG_RUNTIME_DIR": str(run),
                    "PATH": "/usr/bin:/bin",
                    "LD_LIBRARY_PATH": str(HYPR_LIB),
                },
                capture_output=True,
                text=True,
                timeout=60,
            )
            out = r.stdout + r.stderr
            self.assertEqual(r.returncode, 0, out[-2500:])
            self.assertIn("config ok", out)


class TestApplyShellHyprScripts(unittest.TestCase):
    """PRP-0402: tools/apply-shell.sh copies and updates hypr/scripts/* preserving executable permissions."""

    def test_copies_repairs_mode_updates_and_undoes_hypr_scripts(self) -> None:
        with tempfile.TemporaryDirectory(prefix="t0345-apply-") as td:
            root = Path(td)
            tree = root / "tree"
            home = root / "home"
            stub = root / "stub"
            home.mkdir()
            stub.mkdir()

            # Build a minimal valid git checkout carrying the real apply-shell.sh and real hypr/scripts/.
            (tree / "tools").mkdir(parents=True)
            (tree / "quickshell").mkdir()
            (tree / "hypr/conf.d").mkdir(parents=True)
            (tree / "bin").mkdir()
            shutil.copy2(REPO / "tools/apply-shell.sh", tree / "tools/apply-shell.sh")
            preflight = tree / "tools/preflight-shell.sh"
            preflight.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            preflight.chmod(0o755)
            (tree / "quickshell/shell.qml").write_text("import QtQuick\n", encoding="utf-8")
            (tree / "hypr/hyprland.conf").write_text("# test\n", encoding="utf-8")
            shutil.copytree(REPO / "hypr/scripts", tree / "hypr/scripts")

            git_env = {
                "PATH": "/usr/bin:/bin",
                "HOME": str(root),
                "GIT_CONFIG_GLOBAL": "/dev/null",
                "GIT_AUTHOR_NAME": "t",
                "GIT_AUTHOR_EMAIL": "t@t.invalid",
                "GIT_COMMITTER_NAME": "t",
                "GIT_COMMITTER_EMAIL": "t@t.invalid",
            }
            for cmd in (
                ["git", "-C", str(tree), "init", "-q"],
                ["git", "-C", str(tree), "add", "-A"],
                ["git", "-C", str(tree), "commit", "-qm", "init"],
            ):
                subprocess.run(cmd, env=git_env, check=True, capture_output=True, text=True)

            run_env = {
                "PATH": f"{stub}:/usr/bin:/bin",
                "HOME": str(home),
                "LC_ALL": "C.UTF-8",
            }
            r = subprocess.run(
                ["bash", str(tree / "tools/apply-shell.sh"), "--user-only"],
                env=run_env,
                capture_output=True,
                text=True,
                timeout=60,
            )
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

            expected_scripts = sorted(p.name for p in (REPO / "hypr/scripts").iterdir() if p.is_file())
            self.assertIn("nyxus-daily-line.sh", expected_scripts)
            self.assertIn("nyxus-lens.sh", expected_scripts)
            for name in expected_scripts:
                dest = home / ".config/hypr/scripts" / name
                src = REPO / "hypr/scripts" / name
                self.assertTrue(dest.is_file(), f"missing {dest}")
                self.assertEqual(dest.read_bytes(), src.read_bytes(), f"content mismatch for {name}")
                self.assertTrue(os.access(dest, os.X_OK), f"{dest} lost executable bit")
                self.assertEqual(stat.S_IMODE(dest.stat().st_mode) & 0o111, 0o111)

            # Dropping +x on an existing script is repaired on re-run.
            lens = home / ".config/hypr/scripts/nyxus-lens.sh"
            lens.chmod(0o644)
            self.assertFalse(os.access(lens, os.X_OK))
            r2 = subprocess.run(
                ["bash", str(tree / "tools/apply-shell.sh"), "--user-only"],
                env=run_env,
                capture_output=True,
                text=True,
                timeout=60,
            )
            self.assertEqual(r2.returncode, 0, r2.stdout + r2.stderr)
            self.assertTrue(os.access(lens, os.X_OK), "apply-shell did not restore +x on hypr/scripts/nyxus-lens.sh")

            # Local edit is set aside under the 'ours' rule and replaced, and undo restores it.
            lens.write_text("#!/bin/sh\n# local edit\n", encoding="utf-8")
            lens.chmod(0o755)
            r3 = subprocess.run(
                ["bash", str(tree / "tools/apply-shell.sh"), "--user-only"],
                env=run_env,
                capture_output=True,
                text=True,
                timeout=60,
            )
            self.assertEqual(r3.returncode, 0, r3.stdout + r3.stderr)
            self.assertEqual(lens.read_bytes(), (REPO / "hypr/scripts/nyxus-lens.sh").read_bytes())
            self.assertIn("nyxus-lens.sh", r3.stdout)

            baks = sorted((home / ".local/share/nyxus").glob("shell-bak-*"), key=lambda p: p.stat().st_mtime)
            latest_bak = baks[-1]
            self.assertTrue((latest_bak / "hypr/scripts/nyxus-lens.sh").is_file())
            u = subprocess.run(
                [sys.executable, "-I", str(latest_bak / "keep.py"), "undo", str(latest_bak)],
                env=run_env,
                capture_output=True,
                text=True,
                timeout=60,
            )
            self.assertEqual(u.returncode, 0, u.stdout + u.stderr)
            self.assertIn("# local edit", lens.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main(verbosity=2 if "-v" in sys.argv else 1)
