#!/usr/bin/env python3
"""T-0347 (TK-1207): regression tests for 7 backend/store/mail/backup fixes.

Covers:
  - PRP-0185: nyxus_usb_watch.py deduplicates add toasts against nyxus-shieldd open USB alerts
  - PRP-0404: nyxus_backup.py & nyxus_doctor.py point to `nyxus-recover reinstall` (no `nyxus-scripts`)
  - PRP-0206: nyxus-beatd uses #!/usr/bin/bash (real pgrep -x matches) & nyxus-beat skips restoring daemon in sweep
  - PRP-0209: nyxus-backup `settings` set excludes ~/.nyxus/*.py before /.nyxus/*** (real rsync proof)
  - PRP-0425: mail-io.py _change_accounts(first=False) refuses backup read blip instead of writing []
  - PRP-0181: store-io.py carries Flathub `verified` bool onto catalog/Home, search, updates, installed rows
  - PRP-0308: store-io.py _removal_set() handles pacman HoldPkg on -Rsp (real pacman + line-parse fallback)

Run: python3 -B tests/test_t0347_backend_store_mail_backup.py -v
"""
from __future__ import annotations

import contextlib
import gzip
import importlib.machinery
import importlib.util
import io
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
import zlib
from unittest import mock

REPO = pathlib.Path(__file__).resolve().parent.parent


def load_module(name: str, path: pathlib.Path, extra_env: dict[str, str] | None = None):
    old_env = dict(os.environ)
    if extra_env:
        os.environ.update(extra_env)
    try:
        ldr = importlib.machinery.SourceFileLoader(name, str(path))
        spec = importlib.util.spec_from_loader(name, ldr)
        assert spec is not None
        mod = importlib.util.module_from_spec(spec)
        ldr.exec_module(mod)
        return mod
    finally:
        os.environ.clear()
        os.environ.update(old_env)


def write_exec(path: pathlib.Path, content: str) -> None:
    path.write_text(content, encoding="utf-8")
    path.chmod(0o755)


def wait_for(pred, timeout: float = 5.0, step: float = 0.05) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if pred():
            return True
        time.sleep(step)
    return pred()


def pid_gone(pid: int) -> bool:
    try:
        stat = pathlib.Path(f"/proc/{pid}/stat").read_text(encoding="utf-8")
        return stat.rsplit(")", 1)[1].split()[0] == "Z"
    except OSError:
        return True


# ── PRP-0185: USB watch dedup against nyxus-shieldd ───────────────────────────
class TestPRP0185UsbWatchShielddDedup(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="t0347-usb-")
        self.root = pathlib.Path(self.tmp.name)
        self.home = self.root / "home"
        self.bin = self.root / "bin"
        self.home.mkdir()
        self.bin.mkdir()
        self.sent = self.root / "sent.log"
        write_exec(
            self.bin / "notify-send",
            f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{self.sent}"\n',
        )
        self.shieldd = self.bin / "nyxus-shieldd"
        self._old_env = dict(os.environ)
        os.environ.update(
            HOME=str(self.home),
            XDG_CONFIG_HOME=str(self.home / ".config"),
            PATH=f"{self.bin}:/usr/bin:/bin",
            NYXUS_SHIELDD=str(self.shieldd),
        )
        self.w = load_module("nyxus_usb_watch_t0347", REPO / "opt/nyxus/nyxus_usb_watch.py")
        self.offers: list[str] = []
        self.w._offer_backup = self.offers.append

    def tearDown(self):
        os.environ.clear()
        os.environ.update(self._old_env)
        self.tmp.cleanup()

    def set_shieldd_json(self, doc: dict, rc: int = 0) -> None:
        payload = json.dumps(doc)
        write_exec(
            self.shieldd,
            f"#!/usr/bin/env python3\nimport sys\nsys.stdout.write({payload!r})\nsys.exit({rc})\n",
        )

    def toasts(self) -> list[str]:
        return self.sent.read_text(encoding="utf-8").splitlines() if self.sent.exists() else []

    def test_open_shieldd_usb_alert_silences_add_only(self):
        self.set_shieldd_json({
            "daemon": {"running": True, "pid": 4242},
            "alerts": [
                {"kind": "usb", "usb_id": "0781:5583", "severity": "warning", "title": "New USB drive"},
            ],
        })
        # Uppercase / unpadded hex still normalizes to 0781:5583
        self.w._flush("add", "/dev/sdz1", "partition", "Ultra", "SanDisk", "MYBACKUP",
                      "/devices/pci0/usb1/1-1", "0x781", "5583")
        self.assertEqual(self.toasts(), [], "duplicate add toast must be suppressed when shieldd alerts")
        self.assertEqual(self.offers, ["MYBACKUP"], "backup offer still runs for matching partition label")

        # Unplugging the same device still posts the removal toast
        self.w._flush("remove", "/dev/sdz1", "partition", "Ultra", "SanDisk", "MYBACKUP",
                      "/devices/pci0/usb1/1-1", "0781", "5583")
        self.assertEqual(len(self.toasts()), 1)
        self.assertIn("Device removed", self.toasts()[0])

    def test_known_drive_or_other_alert_still_notifies(self):
        self.set_shieldd_json({
            "daemon": {"running": True, "pid": 4242},
            "alerts": [
                {"kind": "usb", "usb_id": "1111:2222"},
                {"kind": "ports", "usb_id": "0781:5583"},
            ],
        })
        self.w._flush("add", "/dev/sdz", "disk", "Ultra", "SanDisk", "",
                      "/devices/pci0/usb1/1-1", "0781", "5583")
        self.assertEqual(len(self.toasts()), 1)
        self.assertIn("Device connected", self.toasts()[0])

    def test_fail_open_when_shieldd_stopped_absent_broken_or_slow(self):
        # 1) daemon not running
        self.set_shieldd_json({
            "daemon": {"running": False, "pid": 0},
            "alerts": [{"kind": "usb", "usb_id": "0781:5583"}],
        })
        self.w._flush("add", "/dev/sdz", "disk", "Ultra", "SanDisk", "",
                      "/devices/pci0/usb1/1-1", "0781", "5583")
        self.assertEqual(len(self.toasts()), 1)

        # 2) non-zero exit / invalid JSON
        self.sent.unlink(missing_ok=True)
        write_exec(self.shieldd, "#!/bin/sh\necho 'not-json'\nexit 1\n")
        self.w._flush("add", "/dev/sdz", "disk", "Ultra", "SanDisk", "",
                      "/devices/pci0/usb1/1-1", "0781", "5583")
        self.assertEqual(len(self.toasts()), 1)

        # 3) disabled / absent
        self.sent.unlink(missing_ok=True)
        os.environ["NYXUS_SHIELDD"] = ""
        self.w._flush("add", "/dev/sdz", "disk", "Ultra", "SanDisk", "",
                      "/devices/pci0/usb1/1-1", "0781", "5583")
        self.assertEqual(len(self.toasts()), 1)

    def test_sysfs_fallback_finds_vendor_product(self):
        sys_root = self.root / "sys"
        dev_dir = sys_root / "devices/pci0/usb1/1-2/1-2:1.0/host0/target0/block/sdz"
        dev_dir.mkdir(parents=True)
        (sys_root / "devices/pci0/usb1/1-2/idVendor").write_text("046D\n", encoding="utf-8")
        (sys_root / "devices/pci0/usb1/1-2/idProduct").write_text("C52B\n", encoding="utf-8")
        got = self.w._usb_id_from_sysfs("/devices/pci0/usb1/1-2/1-2:1.0/host0/target0/block/sdz", str(sys_root))
        self.assertEqual(got, "046d:c52b")


# ── PRP-0404: Accurate `nyxus-recover reinstall` guidance ─────────────────────
class TestPRP0404RecoverReinstallHints(unittest.TestCase):
    def test_no_nonexistent_nyxus_scripts_package_in_backup_or_doctor(self):
        backup_src = (REPO / "opt/nyxus/nyxus_backup.py").read_text(encoding="utf-8")
        doctor_src = (REPO / "opt/nyxus/nyxus_doctor.py").read_text(encoding="utf-8")
        self.assertNotIn("nyxus-scripts", backup_src)
        self.assertNotIn("nyxus-scripts", doctor_src)
        self.assertIn("nyxus-recover reinstall", backup_src)
        self.assertIn("nyxus-recover reinstall", doctor_src)

    def test_doctor_check_chrome_reports_recover_reinstall(self):
        with tempfile.TemporaryDirectory(prefix="t0347-doc-") as td:
            home = pathlib.Path(td) / "home"
            home.mkdir()
            empty_opt = pathlib.Path(td) / "empty-opt"
            empty_opt.mkdir()
            doc = load_module(
                "nyxus_doctor_t0347",
                REPO / "opt/nyxus/nyxus_doctor.py",
                {"HOME": str(home), "NYXUS_APP_DIR": str(empty_opt)},
            )
            doc.HOME = home
            doc.results.clear()
            real_is_file = pathlib.Path.is_file

            def fake_is_file(self_p: pathlib.Path) -> bool:
                if self_p.name == "nyxus_chrome.py":
                    return False
                return real_is_file(self_p)

            with mock.patch.object(pathlib.Path, "is_file", fake_is_file):
                doc.check_chrome()
            chrome = [f for f in doc.results if f["name"] == "app chrome"]
            self.assertEqual(len(chrome), 1)
            self.assertEqual(chrome[0]["level"], "fail")
            self.assertIn("nyxus-recover reinstall", chrome[0]["fix"])
            self.assertNotIn("nyxus-scripts", chrome[0]["fix"])


# ── PRP-0206: nyxus-beatd comm + nyxus-beat sweep skips restoring daemon ──────
class TestPRP0206BeatdCommAndSweep(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="t0347-beat-")
        self.w = pathlib.Path(self.tmp.name)
        self.home = self.w / "home"
        self.runtime = self.w / "run"
        self.bin = self.w / "bin"
        for d in (self.home, self.runtime, self.bin):
            d.mkdir(parents=True)
        self.tag = f"T0347_BEAT_{os.getpid()}_{time.time_ns()}"
        for tool in ("bash", "sh", "env", "python3", "cat", "rm", "awk", "grep", "pkill", "jq", "nohup", "mkdir", "sleep", "tail"):
            real = shutil.which(tool)
            self.assertTrue(real, f"missing host tool: {tool}")
            (self.bin / tool).symlink_to(real)
        real_pgrep = shutil.which("pgrep")
        self.assertTrue(real_pgrep, "missing host pgrep")
        # Wrapper calls REAL pgrep -x nyxus-beatd and scopes matches strictly to this sandbox's tag
        # (and skips already-exited zombies when container PID 1 does not reap orphaned grandchildren)
        # so we prove real kernel comm matching without ever touching any outside host process.
        write_exec(
            self.bin / "pgrep",
            f"""#!/usr/bin/env python3
import pathlib, subprocess, sys
r = subprocess.run([{real_pgrep!r}, *sys.argv[1:]], capture_output=True, text=True)
matched = []
for tok in r.stdout.split():
    try:
        st = pathlib.Path(f"/proc/{{tok}}/stat").read_text(encoding="utf-8")
        if st.rsplit(")", 1)[1].split()[0] == "Z":
            continue
        env = pathlib.Path(f"/proc/{{tok}}/environ").read_bytes()
    except OSError:
        continue
    if {self.tag.encode()!r} in env:
        matched.append(tok)
if matched:
    print("\\n".join(matched))
    sys.exit(0)
sys.exit(1)
""",
        )
        for name in ("nyxus-beat", "nyxus-beatd"):
            (self.bin / name).symlink_to(REPO / "bin" / name)
        cfg = self.home / ".config/nyxus"
        cfg.mkdir(parents=True)
        shutil.copy(REPO / "skel/nyxus/cava-beat.conf", cfg / "cava-beat.conf")
        write_exec(self.bin / "notify-send", "#!/bin/sh\nexit 0\n")
        write_exec(
            self.bin / "cava",
            '#!/bin/sh\nwhile :; do echo "5;5;5;5;5;5;5;5;"; sleep 0.05; done\n',
        )
        write_exec(
            self.bin / "playerctl",
            '#!/bin/sh\ncase " $* " in *" --follow "*) exec tail -n +1 -f "$W/feed" ;; *) cat "$W/players" ;; esac\n',
        )
        (self.w / "feed").write_text("", encoding="utf-8")
        (self.w / "players").write_text("Paused\n", encoding="utf-8")
        (self.w / "border").write_text("", encoding="utf-8")
        self.set_hyprctl(restore_delay=0.0)
        self.pidfile = self.runtime / "nyxus-beatd.pid"
        self.env = {
            "HOME": str(self.home),
            "XDG_CONFIG_HOME": str(self.home / ".config"),
            "XDG_STATE_HOME": str(self.home / ".local/state"),
            "XDG_RUNTIME_DIR": str(self.runtime),
            "PATH": str(self.bin),
            "W": str(self.w),
            "NYXUS_BEAT_TEST_TAG": self.tag,
        }

    def tearDown(self):
        with contextlib.suppress(Exception):
            self.beat("off")
        self.tmp.cleanup()

    def set_hyprctl(self, restore_delay: float = 0.0) -> None:
        delay_cmd = f"sleep {restore_delay}\n" if restore_delay > 0 else ""
        write_exec(
            self.bin / "hyprctl",
            f"""#!/bin/sh
case "$1" in
  getoption) echo '{{"custom":"ff112233 ff445566 270deg"}}' ;;
  keyword)
    {delay_cmd}echo "$3" >> "$W/border"
    ;;
esac
""",
        )

    def beat(self, verb: str) -> str:
        r = subprocess.run(
            [str(self.bin / "nyxus-beat"), verb],
            env=self.env,
            capture_output=True,
            text=True,
            timeout=15,
        )
        self.assertEqual((r.returncode, r.stderr), (0, ""), f"nyxus-beat {verb}")
        return r.stdout.strip()

    def test_shebang_is_direct_bash(self):
        first_line = (REPO / "bin/nyxus-beatd").read_text(encoding="utf-8").splitlines()[0]
        self.assertEqual(first_line, "#!/usr/bin/bash")

    def test_real_pgrep_matches_comm_and_sweeps_orphan_without_pidfile(self):
        self.assertEqual(self.beat("on"), "beat: on")
        self.assertTrue(wait_for(self.pidfile.exists), "daemon never wrote pidfile")
        pid = int(self.pidfile.read_text(encoding="utf-8").strip())

        # Direct real /usr/bin/pgrep -x nyxus-beatd and /proc/<pid>/comm check
        comm = pathlib.Path(f"/proc/{pid}/comm").read_text(encoding="utf-8").strip()
        self.assertEqual(comm, "nyxus-beatd")
        real_pgrep = subprocess.run(
            [shutil.which("pgrep") or "pgrep", "-x", "nyxus-beatd"],
            capture_output=True,
            text=True,
            timeout=5,
        )
        self.assertIn(str(pid), real_pgrep.stdout.split(), f"real pgrep -x missed pid {pid}: {real_pgrep.stdout!r}")

        # Lose the pidfile: stray daemon must still be detected by status, block duplicate `on`, and be swept by `off`
        self.pidfile.unlink()
        self.assertEqual(self.beat("status"), "on")
        self.assertEqual(self.beat("on"), "beat: already on")
        self.assertEqual(self.beat("off"), "beat: off")
        self.assertTrue(wait_for(lambda: pid_gone(pid)), "orphan daemon survived off")
        self.assertEqual(self.beat("status"), "off")
        borders = [ln for ln in (self.w / "border").read_text(encoding="utf-8").splitlines() if ln]
        self.assertTrue(borders and borders[-1] == "0xff112233 0xff445566 270deg", borders)

    def test_sweep_skips_pidfile_daemon_still_handing_border_back(self):
        # Slow hyprctl keyword inside restore() so the daemon is still handing the border back
        # when nyxus-beat reaches its orphan sweep loop.
        self.set_hyprctl(restore_delay=0.35)
        self.assertEqual(self.beat("on"), "beat: on")
        self.assertTrue(wait_for(self.pidfile.exists), "daemon never wrote pidfile")
        pid = int(self.pidfile.read_text(encoding="utf-8").strip())

        self.assertEqual(self.beat("off"), "beat: off")
        self.assertTrue(pid_gone(pid), "daemon outlived off")
        borders = [ln for ln in (self.w / "border").read_text(encoding="utf-8").splitlines() if ln]
        self.assertEqual(
            borders[-1] if borders else "",
            "0xff112233 0xff445566 270deg",
            "orphan sweep killed hyprctl before the border was handed back",
        )


# ── PRP-0209: nyxus-backup settings set excludes ~/.nyxus/*.py ────────────────
class TestPRP0209BackupSettingsExcludesNyxusPy(unittest.TestCase):
    @unittest.skipUnless(shutil.which("rsync"), "rsync not installed")
    def test_settings_set_real_rsync_excludes_nyxus_py_only(self):
        with tempfile.TemporaryDirectory(prefix="t0347-bak-") as td:
            root = pathlib.Path(td)
            home = root / "home"
            dest = root / "dest"
            home.mkdir()
            dest.mkdir()
            (home / ".nyxus/sub").mkdir(parents=True)
            (home / ".nyxus/tool.py").write_text("print('shipped')\n", encoding="utf-8")
            (home / ".nyxus/nyxus_chrome.py").write_text("# shipped\n", encoding="utf-8")
            (home / ".nyxus/keep.json").write_text('{"ok": true}\n', encoding="utf-8")
            (home / ".nyxus/sub/note.txt").write_text("keep nested\n", encoding="utf-8")
            (home / ".config/nyxus").mkdir(parents=True)
            (home / ".config/nyxus/settings.json").write_text("{}\n", encoding="utf-8")
            (home / ".config/nyxus/custom.py").write_text("# user script in config\n", encoding="utf-8")
            (home / "Documents").mkdir()
            (home / "Documents/outside.txt").write_text("not in settings\n", encoding="utf-8")

            env = {
                "HOME": str(home),
                "XDG_CONFIG_HOME": str(root / "xdg-cfg"),
                "XDG_STATE_HOME": str(root / "xdg-st"),
                "XDG_CACHE_HOME": str(root / "xdg-ca"),
                "USER": "tester",
            }
            m = load_module("nyxus_backup_t0347", REPO / "bin/nyxus-backup", env)
            rules = m.set_rules("settings", {})
            ex_idx = rules.index("/.nyxus/*.py")
            inc_idx = rules.index("/.nyxus/***")
            self.assertLess(ex_idx, inc_idx, "exclude /.nyxus/*.py must precede include /.nyxus/***")

            # 1) Real rsync --dry-run check
            dry = subprocess.run(
                ["rsync", "-a", "--dry-run", "--out-format=%n", *rules, f"{home}/", f"{dest}/"],
                capture_output=True,
                text=True,
                check=True,
            )
            listed = set(dry.stdout.splitlines())
            self.assertNotIn(".nyxus/tool.py", listed)
            self.assertNotIn(".nyxus/nyxus_chrome.py", listed)
            self.assertNotIn("Documents/outside.txt", listed)
            self.assertIn(".nyxus/keep.json", listed)
            self.assertIn(".nyxus/sub/note.txt", listed)
            self.assertIn(".config/nyxus/settings.json", listed)
            self.assertIn(".config/nyxus/custom.py", listed)

            # 2) Real nyxus-backup run_set("settings", ...) check
            t = m.target_root("local", {"kind": "path", "path": str(dest), "prune": False, "allow_on_disk": True})
            self.assertTrue(t["reachable"], t)
            res = m.run_set("settings", t, {"excludes_extra": [], "sets": ["settings"]}, False, True)
            self.assertTrue(res["ok"], res)
            snap = (pathlib.Path(t["root"]) / "settings" / "latest.txt").read_text(encoding="utf-8").strip()
            snap_dir = pathlib.Path(t["root"]) / "settings" / snap
            self.assertFalse((snap_dir / ".nyxus/tool.py").exists())
            self.assertFalse((snap_dir / ".nyxus/nyxus_chrome.py").exists())
            self.assertFalse((snap_dir / "Documents/outside.txt").exists())
            self.assertTrue((snap_dir / ".nyxus/keep.json").is_file())
            self.assertTrue((snap_dir / ".nyxus/sub/note.txt").is_file())
            self.assertTrue((snap_dir / ".config/nyxus/settings.json").is_file())

            # 3) Mirror restore filter protects /.nyxus/*.py on destination
            mf = m.mirror_filters("settings", {}, [], rules)
            self.assertIn("P /.nyxus/*.py", mf)


# ── PRP-0425: mail-io.py refuses backup blip instead of writing [] ────────────
class TestPRP0425MailAccountsBackupBlip(unittest.TestCase):
    def _acc(self, aid: str) -> dict:
        return {
            "id": aid,
            "email": f"{aid}@example.org",
            "name": aid,
            "label": "",
            "colour": 0,
            "secretIn": "file",
            "imapHost": "127.0.0.1",
            "imapPort": 1,
            "imapSec": "none",
            "smtpHost": "127.0.0.1",
            "smtpPort": 1,
            "smtpSec": "none",
            "provider": "other",
            "auth": "basic",
        }

    def _run_mail(self, home: pathlib.Path, args: list[str], extra: str = "") -> dict:
        driver = f"""import importlib.util, sys
s = importlib.util.spec_from_file_location("mail_io", {str(REPO / "quickshell/mail-io.py")!r})
m = importlib.util.module_from_spec(s)
s.loader.exec_module(m)
{extra}
sys.exit(m.main())
"""
        env = {
            "HOME": str(home),
            "XDG_CONFIG_HOME": str(home / ".config"),
            "XDG_STATE_HOME": str(home / ".local/state"),
            "XDG_CACHE_HOME": str(home / ".cache"),
            "PATH": "/usr/bin:/bin",
            "LANG": "C.UTF-8",
        }
        p = subprocess.run(
            [sys.executable, "-B", "-c", driver, *args],
            env=env,
            capture_output=True,
            text=True,
            timeout=30,
        )
        lines = [ln for ln in p.stdout.splitlines() if ln.strip()]
        self.assertTrue(lines, f"no stdout; stderr={p.stderr}")
        return json.loads(lines[-1])

    def _setup_damaged_with_backup(self, td: str) -> tuple[pathlib.Path, pathlib.Path]:
        home = pathlib.Path(td) / "home"
        conf = home / ".config/nyxus/mail"
        conf.mkdir(parents=True)
        (conf / "accounts.json").write_text("[", encoding="utf-8")
        (conf / "accounts.json").chmod(0o600)
        (conf / "accounts.json.bak").write_text(json.dumps([self._acc(i) for i in "abc"]), encoding="utf-8")
        (conf / "accounts.json.bak").chmod(0o600)
        (conf / "secrets.json").write_text(json.dumps({"a": "pw-a", "b": "pw-b", "c": "pw-c"}), encoding="utf-8")
        (conf / "secrets.json").chmod(0o600)
        return home, conf

    def test_blip_refused_for_remove_edit_and_reorder(self):
        # Fail accounts.json.bak on the Nth read (when _open() runs after _accounts() succeeded)
        blip_code = """import errno, pathlib
_real_rb = pathlib.Path.read_bytes
_n = [0]
def _blip_rb(self):
    if self.name == "accounts.json.bak":
        _n[0] += 1
        if _n[0] >= {fail_on}:
            raise OSError(errno.EIO, "Input/output error")
    return _real_rb(self)
pathlib.Path.read_bytes = _blip_rb
"""
        cases = [
            # removeaccount: _account() reads bak (#1), _change_accounts()->_accounts() (#2), _open() (#3)
            ("removeaccount", ["removeaccount", "a"], 3),
            # editaccount: _account() (#1), _change_accounts()->_accounts() (#2), _open() (#3)
            ("editaccount", ["editaccount", "a", '{"label": "Work"}'], 3),
            # reorder: _change_accounts()->_accounts() (#1), _open() (#2)
            ("reorder", ["reorder", '["c", "b", "a"]'], 2),
        ]
        for label, argv, fail_on in cases:
            with self.subTest(op=label), tempfile.TemporaryDirectory(prefix=f"t0347-mail-{label}-") as td:
                home, conf = self._setup_damaged_with_backup(td)
                r = self._run_mail(home, argv, extra=blip_code.format(fail_on=fail_on))
                self.assertFalse(r.get("ok"), (label, r))
                self.assertEqual(r.get("kind"), "store", (label, r))
                self.assertEqual(r["store"]["what"], "accounts", (label, r))
                self.assertEqual(r["store"]["state"], "closed", (label, r))
                # Must NEVER overwrite accounts.json with []
                acc_file = conf / "accounts.json"
                if acc_file.exists():
                    self.assertNotEqual(acc_file.read_text(encoding="utf-8").strip(), "[]", (label, "wrote empty []"))
                # Backup and secrets must stay completely intact
                self.assertEqual([x["id"] for x in json.loads((conf / "accounts.json.bak").read_text())], ["a", "b", "c"])
                self.assertEqual(json.loads((conf / "secrets.json").read_text()), {"a": "pw-a", "b": "pw-b", "c": "pw-c"})

                # Once the blip ends, accounts are still there and operations work normally
                r_list = self._run_mail(home, ["accounts"])
                self.assertEqual([x["id"] for x in r_list["accounts"]], ["a", "b", "c"], (label, r_list))
                if label == "removeaccount":
                    r_rm = self._run_mail(home, ["removeaccount", "a"])
                    self.assertTrue(r_rm.get("ok"), r_rm)
                    self.assertEqual([x["id"] for x in json.loads((conf / "accounts.json").read_text())], ["b", "c"])

    def test_legitimate_remove_last_account_still_succeeds(self):
        with tempfile.TemporaryDirectory(prefix="t0347-mail-last-") as td:
            home = pathlib.Path(td) / "home"
            conf = home / ".config/nyxus/mail"
            conf.mkdir(parents=True)
            (conf / "accounts.json").write_text(json.dumps([self._acc("a")]), encoding="utf-8")
            (conf / "accounts.json").chmod(0o600)
            (conf / "secrets.json").write_text(json.dumps({"a": "pw-a"}), encoding="utf-8")
            (conf / "secrets.json").chmod(0o600)
            r = self._run_mail(home, ["removeaccount", "a"])
            self.assertTrue(r.get("ok"), r)
            self.assertEqual(json.loads((conf / "accounts.json").read_text()), [])


# ── PRP-0181: Flathub `verified` flag on Store catalogue/list rows ────────────
class TestPRP0181StoreFlathubVerified(unittest.TestCase):
    SAMPLE_XML = """<?xml version="1.0" encoding="UTF-8"?>
<components version="0.14" origin="flathub">
  <component type="desktop-application">
    <id>org.example.Verified</id>
    <name>Verified App</name>
    <bundle type="flatpak">app/org.example.Verified/x86_64/stable</bundle>
    <custom>
      <value key="flathub::verification::verified">true</value>
      <value key="flathub::verification::website">example.org</value>
    </custom>
  </component>
  <component type="desktop-application">
    <id>org.example.DesktopId.desktop</id>
    <name>DesktopId App</name>
    <bundle type="flatpak">app/org.example.DesktopId/x86_64/stable</bundle>
    <custom>
      <value key="flathub::verification::verified">true</value>
    </custom>
  </component>
  <component type="desktop-application">
    <id>org.example.Unverified</id>
    <name>Unverified App</name>
    <bundle type="flatpak">app/org.example.Unverified/x86_64/stable</bundle>
  </component>
  <component type="desktop-application">
    <id>org.example.ExplicitFalse</id>
    <name>False App</name>
    <bundle type="flatpak">app/org.example.ExplicitFalse/x86_64/stable</bundle>
    <custom>
      <value key="flathub::verification::verified">false</value>
    </custom>
  </component>
</components>
"""

    def _capture_json(self, fn, *args, **kwargs) -> dict:
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            fn(*args, **kwargs)
        return json.loads(buf.getvalue())

    def test_flathub_verified_propagates_to_catalog_search_updates_and_installed(self):
        with tempfile.TemporaryDirectory(prefix="t0347-store-ver-") as td:
            root = pathlib.Path(td)
            home = root / "home"
            home.mkdir()
            as_gz = root / "appstream.xml.gz"
            with gzip.open(as_gz, "wt", encoding="utf-8") as fh:
                fh.write(self.SAMPLE_XML)

            catalog_path = home / ".config/nyxus/store-catalog.json"
            catalog_path.parent.mkdir(parents=True)
            catalog_path.write_text(json.dumps({
                "featured": ["ver-app", "unver-app"],
                "recommended": [{"id": "ver-app", "why": "trusted"}, {"id": "desk-app", "why": "bundle"}],
                "categories": [{
                    "id": "demo",
                    "name": "Demo",
                    "apps": [
                        {"id": "ver-app", "name": "Verified App", "pkgs": ["org.example.Verified"], "source": "flatpak"},
                        {"id": "desk-app", "name": "DesktopId App", "pkgs": ["org.example.DesktopId"], "source": "flatpak"},
                        {"id": "unver-app", "name": "Unverified App", "pkgs": ["org.example.Unverified"], "source": "flatpak"},
                        {"id": "false-app", "name": "False App", "pkgs": ["org.example.ExplicitFalse"], "source": "flatpak"},
                        {
                            "id": "dual-app",
                            "name": "Dual App",
                            "pkgs": ["dual-pkg"],
                            "source": "pacman",
                            "alt": [{"source": "flatpak", "pkgs": ["org.example.Verified"]}],
                        },
                    ],
                }],
            }), encoding="utf-8")

            m = load_module(
                "store_io_t0347_ver",
                REPO / "quickshell/store-io.py",
                {"HOME": str(home), "STORE_MODE": ""},
            )
            m.MOCK = False
            m.HAS_FLATPAK = True
            m.AUR_HELPER = ""
            m.NYXUS_UPDATE = ""
            m.CATALOG = catalog_path
            m.RECO = root / "no-reco.json"
            m.STATE_DIR = root / "cache"
            m.STATE = m.STATE_DIR / "store-state.json"
            m._FLATHUB_AS_FILES = [str(as_gz)]
            m._FLATHUB_VERIFIED_MEM = None
            m._installed = lambda: {}
            m._flatpak_installed = lambda: {"org.example.Verified": "1.0", "org.example.Unverified": "1.0"}
            m._repo_meta = lambda names: {}
            m._desktop_map_cached = lambda: {}

            # 1) Direct verified helper + disk cache written
            self.assertIs(m._flathub_verified("org.example.Verified"), True)
            self.assertIs(m._flathub_verified("org.example.DesktopId"), True)
            self.assertIs(m._flathub_verified("org.example.Unverified"), False)
            self.assertIs(m._flathub_verified("org.example.ExplicitFalse"), False)
            self.assertTrue((m.STATE_DIR / "store-flathub-verified.json").is_file())

            # 2) Home / Catalog (categories, featured, recommended, alt)
            cat_out = self._capture_json(m.cmd_catalog, False, True)
            by_id = {a["id"]: a for a in cat_out["categories"][0]["apps"]}
            self.assertIs(by_id["ver-app"]["verified"], True)
            self.assertIs(by_id["desk-app"]["verified"], True)
            self.assertIs(by_id["unver-app"]["verified"], False)
            self.assertIs(by_id["false-app"]["verified"], False)
            self.assertIs(by_id["dual-app"]["alt"][0]["verified"], True)
            feat = {a["id"]: a for a in cat_out["featured"]}
            self.assertIs(feat["ver-app"]["verified"], True)
            self.assertIs(feat["unver-app"]["verified"], False)
            rec = {a["id"]: a for a in cat_out["recommended"]}
            self.assertIs(rec["ver-app"]["verified"], True)
            self.assertIs(rec["desk-app"]["verified"], True)

            # 3) Search (`flatpak` results)
            def fake_run_ex(cmd, timeout=20, ok_rc=(0,)):
                if cmd[:2] == ["flatpak", "search"]:
                    return (
                        "org.example.Verified\tVerified App\tDesc\t1.0\tflathub\n"
                        "org.example.Unverified\tUnverified App\tDesc\t1.0\tflathub\n"
                        "org.example.Verified\tThirdParty Copy\tDesc\t1.0\tother-remote\n",
                        "",
                    )
                if cmd[:2] == ["flatpak", "list"]:
                    return (
                        "org.example.Verified\tVerified App\t1.0\t10 MB\tflathub\tsystem\tDesc\n"
                        "org.example.Unverified\tUnverified App\t1.0\t10 MB\tflathub\tsystem\tDesc\n"
                        "org.example.Verified\tOther Remote\t1.0\t10 MB\tfedora\tsystem\tDesc\n",
                        "",
                    )
                if cmd[:2] == ["pacman", "-Qi"]:
                    return ("Name            : demo-pkg\nVersion         : 1.0-1\nDescription     : Demo\nInstalled Size  : 1 MiB\nInstall Reason  : Explicitly installed\n", "")
                return ("", "")

            m._run_ex = fake_run_ex
            m._run = lambda cmd, timeout=20: ""
            fp_rows, fp_err = m._flatpak_search(["app"], {})
            self.assertEqual(fp_err, "")
            self.assertEqual([(r["repo"], r["id"], r["verified"]) for r in fp_rows], [
                ("flathub", "org.example.Verified", True),
                ("flathub", "org.example.Unverified", False),
                ("other-remote", "org.example.Verified", False),
            ])

            # 4) Updates (Flathub rows)
            def fake_list_cmd(cmd, timeout, label, errors, ok_codes=(0, 1, 2)):
                if cmd[:3] == ["flatpak", "remote-ls", "--updates"]:
                    return [
                        "org.example.Verified\tVerified App\t2.0\t5 MB\t10 MB",
                        "org.example.Unverified\tUnverified App\t2.0\t5 MB\t10 MB",
                    ]
                return []

            m._list_cmd = fake_list_cmd
            upd_out = self._capture_json(m.cmd_updates, False, True)
            upd = {r["id"]: r for r in upd_out["updates"]}
            self.assertIs(upd["org.example.Verified"]["verified"], True)
            self.assertIs(upd["org.example.Unverified"]["verified"], False)

            # 5) Installed (Flathub rows vs non-flathub origin)
            inst_out = self._capture_json(m.cmd_installed, False, True)
            fp_inst = [(r["repo"], r["id"], r["verified"]) for r in inst_out["installed"] if r["source"] == "flatpak"]
            self.assertEqual(fp_inst, [
                ("flathub", "org.example.Verified", True),
                ("flathub", "org.example.Unverified", False),
                ("fedora", "org.example.Verified", False),
            ])

            # 6) Cache invalidates when appstream.xml.gz changes
            updated_xml = self.SAMPLE_XML.replace(
                "<id>org.example.Unverified</id>\n    <name>Unverified App</name>",
                "<id>org.example.Unverified</id>\n    <name>Unverified App</name>\n"
                '    <custom><value key="flathub::verification::verified">true</value></custom>',
            )
            with gzip.open(as_gz, "wt", encoding="utf-8") as fh:
                fh.write(updated_xml)
            self.assertIs(m._flathub_verified("org.example.Unverified"), True)

    def test_mock_mode_verified_from_fixture_appstream(self):
        with tempfile.TemporaryDirectory(prefix="t0347-store-mock-") as td:
            root = pathlib.Path(td)
            fx = root / "fx.json"
            fx.write_text(json.dumps({
                "appstream": {"org.example.Verified": {"ratings": {"verified": True}}},
                "updates": [{"id": "org.example.Verified", "source": "flatpak", "dlSize": 1}],
                "installed_rows": [{"id": "org.example.Verified", "source": "flatpak"}],
                "flatpak_installed": {"org.example.Verified": "1.0"},
            }), encoding="utf-8")
            m = load_module(
                "store_io_t0347_mock",
                REPO / "quickshell/store-io.py",
                {"HOME": str(root), "STORE_MODE": "mock", "STORE_FIXTURE": str(fx)},
            )
            upd = self._capture_json(m.cmd_updates, False, True)
            self.assertIs(upd["updates"][0]["verified"], True)
            inst = self._capture_json(m.cmd_installed, False, True)
            self.assertIs(inst["installed"][0]["verified"], True)

    def _load_verified_store(self, root: pathlib.Path, as_files: list[str], mod_name: str):
        home = root / "home"
        home.mkdir(exist_ok=True)
        m = load_module(
            mod_name,
            REPO / "quickshell/store-io.py",
            {"HOME": str(home), "STORE_MODE": ""},
        )
        m.MOCK = False
        m.STATE_DIR = root / "cache"
        m._FLATHUB_AS_FILES = as_files
        m._FLATHUB_VERIFIED_MEM = None
        return m

    def test_truncated_appstream_gz_fails_open_without_crash(self):
        with tempfile.TemporaryDirectory(prefix="t0347-store-trunc-") as td:
            root = pathlib.Path(td)
            as_gz = root / "appstream.xml.gz"
            full_gz = gzip.compress(self.SAMPLE_XML.encode("utf-8"))
            # Truncate mid-stream so gzip.open().read() raises EOFError
            as_gz.write_bytes(full_gz[: max(12, len(full_gz) // 2)])
            with self.assertRaises(EOFError):
                with gzip.open(as_gz, "rt", encoding="utf-8", errors="replace") as fh:
                    fh.read()

            m = self._load_verified_store(root, [str(as_gz)], "store_io_t0347_trunc")
            self.assertIs(m._flathub_verified("org.example.Verified"), False)
            self.assertEqual(list(m.STATE_DIR.glob(".store-flathub-verified.*")), [])

    def test_corrupt_deflate_appstream_gz_fails_open_without_crash(self):
        with tempfile.TemporaryDirectory(prefix="t0347-store-zerr-") as td:
            root = pathlib.Path(td)
            as_gz = root / "appstream.xml.gz"
            # Valid 10-byte gzip header followed by reserved RFC 1951 block type 0b11 (0x06) -> zlib.error
            bad_gz = bytearray(gzip.compress(self.SAMPLE_XML.encode("utf-8")))
            bad_gz[10] = 0x06
            as_gz.write_bytes(bytes(bad_gz))
            with self.assertRaises(zlib.error):
                with gzip.open(as_gz, "rt", encoding="utf-8", errors="replace") as fh:
                    fh.read()

            m = self._load_verified_store(root, [str(as_gz)], "store_io_t0347_zerr")
            self.assertIs(m._flathub_verified("org.example.Verified"), False)
            self.assertEqual(list(m.STATE_DIR.glob(".store-flathub-verified.*")), [])

    def test_non_utf8_and_corrupt_cache_fail_open_rebuild_atomically(self):
        with tempfile.TemporaryDirectory(prefix="t0347-store-badcache-") as td:
            root = pathlib.Path(td)
            as_gz = root / "appstream.xml.gz"
            with gzip.open(as_gz, "wt", encoding="utf-8") as fh:
                fh.write(self.SAMPLE_XML)

            m = self._load_verified_store(root, [str(as_gz)], "store_io_t0347_badcache")
            m.STATE_DIR.mkdir(parents=True, exist_ok=True)
            cache = m.STATE_DIR / "store-flathub-verified.json"

            # 1) Invalid UTF-8 bytes in cache file -> UnicodeDecodeError caught, rebuilds from AppStream
            cache.write_bytes(b"\xff\xfe\x80\x81not-utf8")
            with self.assertRaises(UnicodeDecodeError):
                cache.read_text(encoding="utf-8")

            self.assertIs(m._flathub_verified("org.example.Unverified"), False)
            self.assertIs(m._flathub_verified("org.example.Verified"), True)
            rebuilt = json.loads(cache.read_text(encoding="utf-8"))
            self.assertIn("org.example.Verified", rebuilt["ids"])
            self.assertEqual(list(m.STATE_DIR.glob(".store-flathub-verified.*")), [])

            # 2) Corrupt JSON in cache file -> fails open and rebuilds cleanly without stray temp files
            m._FLATHUB_VERIFIED_MEM = None
            cache.write_text("{corrupt-json", encoding="utf-8")
            self.assertIs(m._flathub_verified("org.example.Unverified"), False)
            self.assertIs(m._flathub_verified("org.example.Verified"), True)
            self.assertIn("org.example.Verified", json.loads(cache.read_text(encoding="utf-8"))["ids"])
            self.assertEqual(list(m.STATE_DIR.glob(".store-flathub-verified.*")), [])

            # 3) Atomic replace failure cleans up its temp file without crashing
            m._FLATHUB_VERIFIED_MEM = None
            cache.unlink()
            with mock.patch.object(m.os, "replace", side_effect=OSError("simulated replace failure")):
                self.assertIs(m._flathub_verified("org.example.Unverified"), False)
                self.assertIs(m._flathub_verified("org.example.Verified"), True)
            self.assertEqual(list(m.STATE_DIR.glob(".store-flathub-verified.*")), [])


# ── PRP-0308: store-io.py HoldPkg handling on pacman -Rsp ─────────────────────
class TestPRP0308StoreHoldPkgRemovalSet(unittest.TestCase):
    def _load_real_store(self, td: str):
        m = load_module(
            "store_io_t0347_hold",
            REPO / "quickshell/store-io.py",
            {"HOME": td, "STORE_MODE": ""},
        )
        m.MOCK = False
        return m

    def _find_real_pkg_with_pulled_dep(self) -> tuple[str, str] | None:
        """Read-only search of the host's local pacman DB for an installed package whose
        `pacman -Rsp` removes at least one pulled-along dependency."""
        r_q = subprocess.run(
            ["pacman", "-Qeq"],
            capture_output=True,
            text=True,
            env={"LC_ALL": "C", "PATH": "/usr/bin:/bin"},
            timeout=15,
        )
        if r_q.returncode != 0:
            return None
        with tempfile.TemporaryDirectory(prefix="t0347-pacprobe-") as td:
            nohold = pathlib.Path(td) / "nohold.conf"
            nohold.write_text("[options]\nArchitecture = auto\n", encoding="utf-8")
            for pkg in r_q.stdout.splitlines()[:120]:
                r = subprocess.run(
                    ["pacman", "--config", str(nohold), "-Rsp", "--print-format", "%n|%v", pkg],
                    capture_output=True,
                    text=True,
                    stdin=subprocess.DEVNULL,
                    env={"LC_ALL": "C", "PATH": "/usr/bin:/bin"},
                    timeout=10,
                )
                if r.returncode == 0:
                    names = [ln.split("|")[0] for ln in r.stdout.splitlines() if "|" in ln]
                    pulled = [n for n in names if n != pkg]
                    if pulled:
                        return pkg, pulled[0]
        return None

    @unittest.skipUnless(shutil.which("pacman"), "pacman not installed")
    def test_real_pacman_holdpkg_pulled_along_triggers_honest_refusal(self):
        pair = self._find_real_pkg_with_pulled_dep()
        if pair is None:
            self.skipTest("no multi-package -Rsp candidate in local pacman DB")
        pkg, pulled = pair
        with tempfile.TemporaryDirectory(prefix="t0347-hold-real-") as td:
            conf = pathlib.Path(td) / "pacman.conf"
            conf.write_text(f"[options]\nArchitecture = auto\nHoldPkg = {pulled}\n", encoding="utf-8")

            # Confirm real pacman -Rsp exits 1 with HoldPkg (the exact PRP-0308 failure mode)
            raw = subprocess.run(
                ["pacman", "--config", str(conf), "-Rsp", "--print-format", "%n|%v", pkg],
                capture_output=True,
                text=True,
                stdin=subprocess.DEVNULL,
                env={"LC_ALL": "C", "PATH": "/usr/bin:/bin"},
                timeout=15,
            )
            self.assertNotEqual(raw.returncode, 0, "expected real pacman -Rsp to exit non-zero on HoldPkg")
            self.assertIn("HoldPkg", raw.stdout + raw.stderr)

            old_conf = os.environ.get("NYXUS_PACMAN_CONF")
            os.environ["NYXUS_PACMAN_CONF"] = str(conf)
            try:
                m = self._load_real_store(td)
                # Case A: pulled-along HoldPkg is ALSO in PROTECTED -> honest "would take X along" refusal
                orig_protected = m.PROTECTED
                m.PROTECTED = orig_protected | {pulled}
                try:
                    names, err = m._removal_set([pkg])
                    self.assertIn(pkg, names)
                    self.assertIn(pulled, names)
                    self.assertEqual(err, "")

                    with self.assertRaises(RuntimeError) as ctx:
                        m._refuse_protected([pkg])
                    self.assertIn(pulled, str(ctx.exception))
                    self.assertIn("would take", str(ctx.exception))

                    buf = io.StringIO()
                    with contextlib.redirect_stdout(buf):
                        m.cmd_preview("remove", "pacman", [pkg])
                    prev = json.loads(buf.getvalue())
                    self.assertTrue(prev["ok"], prev)
                    self.assertIn(pulled, prev["protected"])
                finally:
                    m.PROTECTED = orig_protected

                # Case B: pulled-along HoldPkg is NOT in PROTECTED (custom user HoldPkg) -> still refused honestly
                if not m._is_protected(pulled):
                    names2, err2 = m._removal_set([pkg])
                    self.assertIn(pulled, names2)
                    self.assertIn("HoldPkg", err2)
                    self.assertNotIn("It did not finish", err2)
                    with self.assertRaises(RuntimeError) as ctx2:
                        m._refuse_protected([pkg])
                    self.assertIn("HoldPkg", str(ctx2.exception))
            finally:
                if old_conf is None:
                    os.environ.pop("NYXUS_PACMAN_CONF", None)
                else:
                    os.environ["NYXUS_PACMAN_CONF"] = old_conf

    def test_designated_holdpkg_line_fallback_and_explain(self):
        with tempfile.TemporaryDirectory(prefix="t0347-hold-mock-") as td:
            m = self._load_real_store(td)
            # Explain covers both pacman HoldPkg messages cleanly
            e1 = m._explain("remove", [":: HoldPkg was found in target list. Do you want to continue? [y/N]"], 1)
            self.assertIn("HoldPkg", e1["error"])
            self.assertNotIn("It did not finish", e1["error"])
            e2 = m._explain("remove", [":: systemd is designated as a HoldPkg."], 1)
            self.assertIn("systemd", e2["error"])
            self.assertIn("HoldPkg", e2["error"])

            # Even if the --config retry fails, parsing `X is designated as a HoldPkg` still catches PROTECTED
            fake_r = subprocess.CompletedProcess(
                args=["pacman"],
                returncode=1,
                stdout=":: systemd is designated as a HoldPkg.\n",
                stderr="",
            )
            with mock.patch.object(m.subprocess, "run", return_value=fake_r):
                names, err = m._removal_set(["some-app"])
                self.assertIn("systemd", names)
                self.assertEqual(err, "")
                with self.assertRaises(RuntimeError) as ctx:
                    m._refuse_protected(["some-app"])
                self.assertIn("systemd", str(ctx.exception))
                self.assertIn("would take", str(ctx.exception))


if __name__ == "__main__":
    unittest.main()
