"""nyxus-backup: ssh targets, extra set, pruning. Run: python3 -m unittest tests.test_nyxus_backup
A fake `ssh` shim on PATH runs the remote command locally, so no network or
second machine is needed (rsync -e ssh goes through the same shim)."""
import importlib.machinery, importlib.util, json, os, subprocess, sys, tempfile, unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parent.parent / "bin" / "nyxus-backup"
SHIM = '#!/bin/sh\nwhile [ "$1" = "-o" ]; do shift 2; done\nshift\nexec sh -c "$*"\n'


def load(home, env):
    os.environ.update(env)
    ldr = importlib.machinery.SourceFileLoader("nyxus_backup_t", str(TOOL))
    spec = importlib.util.spec_from_loader("nyxus_backup_t", ldr)
    m = importlib.util.module_from_spec(spec)
    ldr.exec_module(m)
    return m


class T(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = Path(self.tmp.name)
        self.home, self.dest, self.bin = t / "home", t / "dest", t / "bin"
        for d in (self.home, self.dest, self.bin):
            d.mkdir()
        shim = self.bin / "ssh"
        shim.write_text(SHIM)
        shim.chmod(0o755)
        self.env = {"HOME": str(self.home), "PATH": f"{self.bin}:{os.environ['PATH']}",
                    "XDG_CONFIG_HOME": str(t / "cfg"), "XDG_STATE_HOME": str(t / "st"),
                    "XDG_CACHE_HOME": str(t / "ca"), "USER": "tester"}
        self._old = dict(os.environ)
        self.m = load(self.home, self.env)
        (self.home / "Documents").mkdir()
        (self.home / "Documents" / "a.txt").write_text("hello")
        (self.home / ".cache").mkdir()
        (self.home / ".cache" / "junk").write_text("x")
        self.tdef = {"kind": "ssh", "host": "fakehost", "path": str(self.dest), "prune": True}
        self.m.write_json(self.m.CONFIG_FILE, {"targets": {"r": self.tdef}, "sets": ["home", "packages"],
                                               "extra_sources": []})

    def tearDown(self):
        os.environ.clear(); os.environ.update(self._old)
        self.tmp.cleanup()

    def root(self):
        return self.m.target_root("r", self.tdef)

    def test_ssh_target_reachable(self):
        r = self.root()
        self.assertTrue(r["reachable"]); self.assertEqual(r["mode"], "history")
        self.assertTrue(r["root"].startswith(str(self.dest)))

    def test_ssh_target_unreachable_dir(self):
        r = self.m.target_root("x", {"kind": "ssh", "host": "h", "path": "/nonexistent-zz"})
        self.assertFalse(r["reachable"])

    def test_run_and_hardlink_history(self):
        cfg = self.m.load_config(); t = self.root(); t["prune"] = False
        r1 = self.m.run_set("home", t, cfg, False, True)
        self.assertTrue(r1["ok"], r1)
        base = Path(t["root"]) / "home"
        s1 = (base / "latest.txt").read_text().strip()
        self.assertEqual((base / s1 / "Documents" / "a.txt").read_text(), "hello")
        self.assertFalse((base / s1 / ".cache").exists())
        import time; time.sleep(1.1)
        r2 = self.m.run_set("home", t, cfg, False, True)
        self.assertTrue(r2["ok"], r2)
        s2 = (base / "latest.txt").read_text().strip()
        self.assertNotEqual(s1, s2)
        self.assertEqual(os.stat(base / s1 / "Documents/a.txt").st_ino,
                         os.stat(base / s2 / "Documents/a.txt").st_ino)

    def test_extra_set(self):
        ext = Path(self.tmp.name) / "varlib"; ext.mkdir(); (ext / "v.jsonl").write_text("1")
        cfg = self.m.load_config(); cfg["extra_sources"] = [str(ext)]
        t = self.root()
        r = self.m.run_set("extra", t, cfg, False, True)
        self.assertTrue(r["ok"], r)
        latest = (Path(t["root"]) / "extra" / "latest.txt").read_text().strip()
        self.assertEqual((Path(t["root"]) / "extra" / latest / "varlib" / "v.jsonl").read_text(), "1")

    def test_prune_plan_policy(self):
        snaps = []
        import datetime as dt
        d0 = dt.date(2026, 11, 20)
        for i in range(60):
            d = d0 - dt.timedelta(days=i)
            snaps.append(d.strftime("%Y%m%d") + "-010000")
            snaps.append(d.strftime("%Y%m%d") + "-230000")
        latest = snaps[0] if False else sorted(snaps)[-1]
        gone = self.m.prune_plan(snaps, latest)
        keep = set(snaps) - set(gone)
        self.assertIn(latest, keep)
        self.assertEqual(len({n[:8] for n in keep if n[:8] > "20261113"}), 7)
        self.assertTrue(10 <= len(keep) <= 11 + 3 and len(keep) >= 11, len(keep))
        self.assertTrue(all(n in snaps for n in gone))

    def test_prune_never_touches_foreign_and_latest(self):
        t = self.root(); base = Path(t["root"]) / "home"
        base.mkdir(parents=True)
        for i in range(1, 20):
            (base / f"202611{i:02d}-120000").mkdir()
            if i != 2:  # leave 20261102-120000 incomplete: prune must leave it alone
                (base / f"202611{i:02d}-120000.complete").write_text("ok\n")
        (base / "notes-keep").mkdir(); (base / "20261101-bad").mkdir()
        (base / "latest.txt").write_text("20261119-120000\n")
        gone = self.m.prune_set(t, "home")
        self.assertTrue(gone)
        self.assertNotIn("20261102-120000", gone)
        self.assertTrue((base / "20261102-120000").exists())
        self.assertTrue((base / "notes-keep").exists() and (base / "20261101-bad").exists())
        self.assertTrue((base / "20261119-120000").exists())
        self.assertFalse((base / gone[0]).exists())

    def test_prune_without_latest_does_nothing(self):
        t = self.root(); base = Path(t["root"]) / "home"; base.mkdir(parents=True)
        for i in range(1, 15):
            (base / f"202611{i:02d}-120000").mkdir()
        self.assertEqual(self.m.prune_set(t, "home"), [])

    def test_restore_from_ssh_to_scratch(self):
        cfg = self.m.load_config(); t = self.root()
        self.m.run_set("home", t, cfg, False, True)
        out = Path(self.tmp.name) / "scratch"
        env = dict(os.environ)
        p = subprocess.run([sys.executable, str(TOOL), "restore", "Documents", "--from", "r",
                            "--to", str(out), "--json"], capture_output=True, text=True, env=env)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual((out / "Documents" / "a.txt").read_text(), "hello")

    def test_list_json_remote(self):
        cfg = self.m.load_config(); t = self.root()
        self.m.run_set("home", t, cfg, False, True)
        p = subprocess.run([sys.executable, str(TOOL), "list", "--from", "r", "--json"],
                           capture_output=True, text=True)
        self.assertEqual(len(json.loads(p.stdout)["sets"]["home"]["snapshots"]), 1)


if __name__ == "__main__":
    unittest.main()
