"""APP-store finish: offline, the three signature/hash failures, the reviewed-recipe refusal,
cancel that is checked, Flatpak permissions, search paging.
Run: python3 -m unittest tests.test_store_finish   (from the shell's folder)

Same SEALED PATH harness as tests/test_store_q021.py (stand-ins + plain tools only, a canary for
every privileged / package tool, each test fails if one is reached). Nothing touches the system."""
import json
import os
import signal
import subprocess
import sys
import time
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_store_q021 import Base, IO, write_exec  # noqa: E402

SLOW_PACMAN = r'''#!/usr/bin/env python3
import json, os, sys, time
st = os.environ["STUB_STATE"]; f = os.path.join(st, "local.json")
local = json.load(open(f)) if os.path.exists(f) else {}
a = sys.argv[1:]; names = [x for x in a if not x.startswith("-")]
op = "".join(x[1:] for x in a if x.startswith("-") and not x.startswith("--"))
if op.startswith("Q"):
    for n in names:
        if n in local: print(n, local[n])
    sys.exit(0 if all(n in local for n in names) else 1)
print("(1/1) installing " + names[0], flush=True)
time.sleep(6)
local[names[0]] = "1-1"; json.dump(local, open(f, "w")); sys.exit(0)
'''
PARU = r'''#!/bin/sh
echo "paru $*" >> "$STUB_STATE/calls"
echo "nyxus-pkgsign-makepkg: demo was not built: its build script is not the one you reviewed in the Store. (It changed before the build started.)" >&2
exit 1
'''


class Finish(Base):
    def test_explain_signature_and_recipe_failures(self):
        m = self.module()
        e = m._explain("install", ['error: key "8F1D" could not be looked up remotely', "error: required key missing from keyring",
                                   "error: failed to commit transaction (unexpected error)"], 1)
        self.assertIn("trusted keys", e["error"]); self.assertEqual(e["fix"], "upgrade")
        e = m._explain("install", ["error: failed to commit transaction (invalid or corrupted package (PGP signature))"], 1)
        self.assertIn("did not match its signature", e["error"]); self.assertEqual(e["fix"], "retry")
        e = m._explain("install", ["nyxus-pkgsign-makepkg: x was not built: its build script is not the one you reviewed in the Store."], 1)
        self.assertIn("changed after you reviewed", e["error"]); self.assertEqual(e["fix"], "review")
        e = m._explain("install", ["signing failed (nyxus-pkgsign exit 3); pacman will refuse the unsigned files"], 3)
        self.assertIn("could not be signed", e["error"]); self.assertEqual(e["fix"], "")

    def test_offline_is_read_without_a_socket_and_said(self):
        self.env["STORE_FIXTURE"] = str(self.t / "fx.json")
        (self.t / "fx.json").write_text(json.dumps({"updates": [{"id": "linux", "dlSize": 1}], "pool": [
            {"id": "yay-bin", "name": "yay-bin", "summary": "x", "source": "aur"}]}))
        self.assertTrue(json.loads(self.io("net"))["online"])
        (self.state / "offline").write_text("")
        n = json.loads(self.io("net"))
        self.assertFalse(n["online"])
        u = json.loads(self.io("updates"))
        self.assertFalse(u["ok"]); self.assertEqual(u["updates"], []); self.assertEqual(u["checked"], 0)
        self.assertIn("offline", u["errors"][0])
        s = json.loads(self.io("search", "yay", "--aur"))
        self.assertEqual(s["aur"], [])
        self.assertTrue(any("offline" in x for x in s["notes"]), s["notes"])

    def test_real_mode_reads_the_routing_table(self):
        m = self.module(STORE_MODE="")
        self.assertIn(m._net()["online"], (True, False))     # whatever this machine is: a bool, no exception, no socket

    def test_cancel_stops_the_whole_job_and_checks_what_it_left(self):
        write_exec(self.stub / "pacman", SLOW_PACMAN)
        p = subprocess.Popen([sys.executable, str(IO), "transaction", "install", "pacman", "krita"], stdout=subprocess.PIPE,
                             text=True, env=self.env)
        t0 = time.time()
        while time.time() - t0 < 10:
            line = p.stdout.readline()
            if "installing krita" in line:
                break
        p.send_signal(signal.SIGTERM)
        out = p.communicate(timeout=20)[0]
        done = [json.loads(l) for l in out.splitlines() if l.strip() and '"done"' in l][-1]
        self.assertTrue(done["cancelled"]); self.assertFalse(done["ok"])
        self.assertIn("not installed (checked after the stop)", done["error"])
        self.assertEqual(done["fix"], "retry")
        time.sleep(7)       # the stand-in pacman would have written by now had it survived the stop
        self.assertNotIn("krita", json.loads((self.state / "local.json").read_text()))

    def test_cancel_after_it_finished_says_so(self):
        m = self.module()
        (self.state / "local.json").write_text(json.dumps({"gimp": "3.0-1", "krita": "5.3-1"}))
        from unittest import mock
        with mock.patch.dict(os.environ, self.env, clear=True):      # the stand-ins read STUB_STATE at call time
            r = m._after_stop("install", "pacman", ["krita"], 0)
            r2 = m._after_stop("install", "pacman", ["steam"], -15)
        self.assertIn("not installed", r2["error"]); self.assertEqual(r2["fix"], "retry")
        self.assertTrue(r.get("stoppedLate")); self.assertIn("already finished", r["error"])

    def test_recipe_changed_after_review_offers_review_again(self):
        self.env["STORE_FIXTURE"] = str(self.t / "fx.json")
        (self.t / "fx.json").write_text(json.dumps({"pkgbuild": {"demo": "pkgname=demo\npkgver=2\n"}}))
        d, _ = self.done("install", "aur", "demo", "--aur", "--reviewed=" + "0" * 64)
        self.assertFalse(d["ok"]); self.assertEqual(d["fix"], "review")
        self.assertIn("changed after you reviewed", d["error"])
        self.assertEqual([c for c in self.calls() if c.startswith("paru")], [])     # nothing was built

    def test_reviewed_build_refused_by_the_signing_wrapper_is_explained(self):
        write_exec(self.stub / "paru", PARU)
        self.env["STORE_FIXTURE"] = str(self.t / "fx.json")
        text = "pkgname=demo\npkgver=2\n"
        (self.t / "fx.json").write_text(json.dumps({"pkgbuild": {"demo": text}}))
        import hashlib
        d, _ = self.done("install", "aur", "demo", "--aur", "--reviewed=" + hashlib.sha256(text.encode()).hexdigest())
        self.assertFalse(d["ok"]); self.assertEqual(d["fix"], "review")
        self.assertIn("was not built", d["detail"])

    def test_flatpak_permissions_in_plain_words(self):
        m = self.module()
        items = m._perm_items("[Context]\nshared=network;ipc;\nsockets=x11;pulseaudio;\ndevices=all;\n"
                              "filesystems=xdg-music:ro;home;!xdg-download;\n[Session Bus Policy]\norg.mpris.MediaPlayer2.x=own\n"
                              "org.freedesktop.Flatpak=talk\n")
        ids = {i["id"]: i for i in items}
        self.assertEqual(ids["network"]["risk"], "high")
        self.assertEqual(ids["devices:all"]["risk"], "high")
        self.assertEqual(ids["fs:home"]["risk"], "high")
        self.assertEqual(ids["fs:xdg-music:ro"]["risk"], "medium")
        self.assertIn("Reads your Music folder", ids["fs:xdg-music:ro"]["label"])
        self.assertNotIn("fs:!xdg-download", ids)
        self.assertEqual(ids["bus:org.freedesktop.Flatpak"]["risk"], "high")
        self.assertEqual(ids["bus:org.mpris.MediaPlayer2.x"]["risk"], "low")

    def test_search_pages_beyond_sixty(self):
        self.env["STORE_FIXTURE"] = str(self.t / "fx.json")
        pool = [{"id": "lib%04d" % i, "name": "lib%04d" % i, "summary": "x", "source": "pacman"} for i in range(500)]
        (self.t / "fx.json").write_text(json.dumps({"pool": pool}))
        s = json.loads(self.io("search", "lib"))
        self.assertEqual(len(s["pacman"]), 60); self.assertEqual(s["pacmanTotal"], 500)
        s = json.loads(self.io("search", "lib", "--limit=300"))
        self.assertEqual(len(s["pacman"]), 300)
        s = json.loads(self.io("search", "lib", "--limit=99999"))
        self.assertEqual(len(s["pacman"]), 500)


if __name__ == "__main__":
    unittest.main()
