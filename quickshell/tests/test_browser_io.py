"""Unit tests for browser-io.py (Q-022). Run: python3 -m unittest tests/test_browser_io.py"""
import importlib.util
import json
import os
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(os.path.dirname(HERE), "browser-io.py")


def load(home, policy_dir, theme=""):
    os.environ.update({"HOME": home, "XDG_CONFIG_HOME": home + "/.config", "XDG_DATA_HOME": home + "/.local/share",
                       "NYXUS_CHROMIUM_POLICY_DIR": policy_dir, "NYXUS_CHROMIUM_THEME": theme})
    spec = importlib.util.spec_from_file_location("browser_io", SRC)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def rd(p):
    with open(p, encoding="utf-8") as f:
        return f.read()


class T(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.TemporaryDirectory()
        self.pol = os.path.join(self.d.name, "pol")
        os.makedirs(self.pol)
        self.theme = os.path.join(self.d.name, "theme")
        os.makedirs(self.theme)
        with open(os.path.join(self.theme, "manifest.json"), "w") as f:
            f.write('{"version": "1.2"}')
        with open(os.path.join(self.theme, "nyxus-theme.crx"), "wb") as f:
            f.write(b"Cr24")
        with open(os.path.join(self.theme, "theme.id"), "w") as f:
            f.write("abcdefghijklmnopabcdefghijklmnop")
        os.environ["NYXUS_KEYRING"] = "up"
        self.m = load(self.d.name, self.pol, self.theme)

    def tearDown(self):
        self.d.cleanup()

    def test_default_flags(self):
        f = self.m.flags_for({})
        self.assertIn("--force-dark-mode", f)
        # Automatic writes NO store line: the launcher decides it at every start
        self.assertFalse([x for x in f if x.startswith("--password-store")])
        self.assertIn("--password-store=gnome-libsecret", self.m.flags_for({"br_password_store": "keyring"}))
        self.assertNotIn("--restore-last-session", f)
        self.assertNotIn("WebContentsForceDark", " ".join(f))

    def test_options(self):
        f = self.m.flags_for({"br_dark_pages": True, "br_startup": "restore", "br_theme": False,
                              "br_password_store": "basic", "br_wayland": False})
        self.assertIn("--restore-last-session", f)
        self.assertIn("--enable-features=WebUIDarkMode,WebContentsForceDark", f)
        self.assertIn("--password-store=basic", f)
        self.assertFalse([x for x in f if x.startswith("--ozone")])

    def test_garbage_falls_back(self):
        s = self.m.normalise({"br_startup": "evil", "br_password_store": 5, "br_theme": "no"})
        self.assertEqual(s["br_startup"], "newtab")
        self.assertEqual(s["br_password_store"], "auto")
        self.assertEqual(s["br_newtab"], "nyxus")
        self.assertFalse(s["br_theme"])

    def _login_data(self, prefixes):
        import sqlite3
        d = os.path.join(self.m.CHROMIUM_DATA, "Default")
        os.makedirs(d, exist_ok=True)
        con = sqlite3.connect(os.path.join(d, "Login Data"))
        con.execute("create table logins (password_value blob)")
        for pre in prefixes:
            con.execute("insert into logins values (?)", (pre + b"\x00fake",))
        con.commit()
        con.close()

    def test_existing_keyring_profile_keeps_keyring_even_if_service_down(self):
        self._login_data([b"v11"])
        os.environ["NYXUS_KEYRING"] = "down"
        self.assertEqual(self.m.profile_store(), "keyring")
        self.assertEqual(self.m.effective_store("auto"), "gnome-libsecret")

    def test_own_file_profile_moves_to_keyring_when_one_answers(self):
        # Chromium on Linux reads v10 entries under the keyring store too, so Automatic does not
        # stay on the own file forever (Gate 2 D3)
        self._login_data([b"v10"])
        os.environ["NYXUS_KEYRING"] = "up"
        self.assertEqual(self.m.profile_store(), "basic")
        self.assertEqual(self.m.effective_store("auto"), "gnome-libsecret")
        self.assertEqual(self.m.effective_store("keyring"), "gnome-libsecret")
        os.environ["NYXUS_KEYRING"] = "down"
        self.assertEqual(self.m.effective_store("auto"), "basic")

    def test_fresh_profile_falls_back_only_when_no_keyring(self):
        os.environ["NYXUS_KEYRING"] = "up"
        self.assertEqual(self.m.effective_store("auto"), "gnome-libsecret")
        os.environ["NYXUS_KEYRING"] = "down"
        self.assertEqual(self.m.effective_store("auto"), "basic")

    def test_newtab_register_and_withdraw(self):
        nt = os.path.join(self.d.name, "nt")
        os.makedirs(nt)
        for n, c in (("manifest.json", '{"version": "1.0"}'), ("nyxus-newtab.crx", "Cr24"), ("newtab.id", "ponmlkjihgfedcbaponmlkjihgfedcba")):
            open(os.path.join(nt, n), "w").write(c)
        self.m.NEWTAB_DIRS[:] = [nt]
        self.assertEqual(self.m.sync_newtab(True), "on")
        f = os.path.join(self.m.CHROMIUM_DATA, "External Extensions", "ponmlkjihgfedcbaponmlkjihgfedcba.json")
        self.assertTrue(os.path.isfile(f))
        self.assertEqual(self.m.sync_newtab(False), "removed")
        self.assertFalse(os.path.exists(f))

    def test_theme_register_and_withdraw(self):
        ext = os.path.join(self.d.name, ".config", "chromium", "External Extensions", "abcdefghijklmnopabcdefghijklmnop.json")
        self.assertEqual(self.m.apply_settings({})["theme"], "on")
        doc = json.loads(rd(ext))
        self.assertEqual(doc["external_version"], "1.2")
        self.assertTrue(doc["external_crx"].endswith("nyxus-theme.crx"))
        self.assertEqual(self.m.sync_theme(True), "on")                 # idempotent
        self.assertEqual(self.m.apply_settings({"br_theme": False})["theme"], "removed")
        self.assertFalse(os.path.exists(ext))
        self.assertEqual(self.m.sync_theme(False), "off")

    def test_theme_withdraw_leaves_foreign_files(self):
        d = os.path.join(self.d.name, ".config", "chromium", "External Extensions")
        os.makedirs(d)
        with open(os.path.join(d, "zzzz.json"), "w") as f:
            f.write("{}")
        self.m.apply_settings({})
        self.m.apply_settings({"br_theme": False})
        self.assertTrue(os.path.exists(os.path.join(d, "zzzz.json")))

    def test_the_ids_of_1_0_are_withdrawn(self):
        """T-0208: the new colours came with new ids; an updated desktop must not end up with two themes."""
        d = os.path.join(self.d.name, ".config", "chromium", "External Extensions")
        os.makedirs(d)
        old = os.path.join(d, self.m.RETIRED["theme.id"][0] + ".json")
        other = os.path.join(d, self.m.RETIRED["newtab.id"][0] + ".json")
        for path, crx in ((old, "/usr/share/nyxus/chromium-theme/nyxus-theme.crx"), (other, "/home/x/somebody-elses.crx")):
            with open(path, "w") as f:
                json.dump({"external_crx": crx, "external_version": "1.1"}, f)
        for on in (True, False):
            self.m.sync_theme(on)
            self.assertFalse(os.path.exists(old))
        nt = os.path.join(self.d.name, "nt")
        os.makedirs(nt)
        with open(os.path.join(nt, "newtab.id"), "w") as f:
            f.write("ponmlkjihgfedcbaponmlkjihgfedcba")
        self.m._drop_retired(nt, "newtab.id", "nyxus-newtab.crx")
        self.assertTrue(os.path.exists(other))                          # not our packed file: left alone

    def test_no_theme_dir(self):
        m = load(self.d.name, self.pol, os.path.join(self.d.name, "absent"))
        self.assertEqual(m.sync_theme(True), "missing")

    def test_apply_writes_flags_file(self):
        r = self.m.apply_settings({"br_startup": "restore"})
        t = rd(r["file"])
        self.assertTrue(t.startswith("#"))
        self.assertIn("--restore-last-session\n", t)

    def test_policies_read_and_merge(self):
        with open(os.path.join(self.pol, "a.json"), "w") as f:
            json.dump({"_comment": "x", "HttpsOnlyMode": "force_enabled", "SafeBrowsingEnabled": True}, f)
        with open(os.path.join(self.pol, "b.json"), "w") as f:
            f.write("{broken")
        with open(os.path.join(self.pol, "c.json"), "w") as f:
            json.dump({"PasswordManagerEnabled": True}, f)
        st = self.m.state()
        self.assertTrue(st["https_only"])
        self.assertNotIn("dark_policy", st)
        self.assertTrue(st["password_manager"])
        self.assertFalse(st["leak_check"])
        broken = [p for p in st["policies"] if p["error"]]
        self.assertEqual([p["file"] for p in broken], ["b.json"])
        self.assertNotIn("_comment", st["policies"][0]["keys"])

    def test_shipped_policy_and_theme_files_parse(self):
        src = os.environ.get("Q22_SRC")
        if not src:
            self.skipTest("Q22_SRC not set")
        for name in os.listdir(os.path.join(src, "chromium", "policies")):
            doc = json.load(open(os.path.join(src, "chromium", "policies", name)))
            # every key must be a real Chromium policy: BrowserColorScheme is not one (Gate 2 D5)
            self.assertNotIn("BrowserColorScheme", doc, name)
        th = json.load(open(os.path.join(src, "chromium", "theme", "manifest.json")))
        tid = open(os.path.join(src, "chromium", "theme", "theme.id")).read().strip()
        self.assertRegex(tid, "^[a-p]{32}$")
        self.assertTrue(open(os.path.join(src, "chromium", "theme", "nyxus-theme.crx"), "rb").read(4) == b"Cr24")
        self.assertEqual(th["manifest_version"], 3)
        for k, v in th["theme"]["colors"].items():
            self.assertEqual(len(v), 3, k)
            self.assertTrue(all(0 <= c <= 255 for c in v), k)


# ── Q-022 fix 1: the password-store matrix (Gate 2 D1-D3) ─────────────────────────────────────────
# Sanitized fixtures only: the 3-byte prefix + random bytes, scrubbed URL and user name.
import itertools
import shutil
import sqlite3
import subprocess


def login_db(path, prefixes):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    con = sqlite3.connect(path)
    con.execute("create table logins (origin_url text, username_value text, password_value blob)")
    for i, p in enumerate(prefixes):
        con.execute("insert into logins values (?, ?, ?)", ("https://example.invalid/%d" % i, "u%d" % i, p + os.urandom(29)))
    con.commit()
    con.close()


def fx_keyring(udd):
    login_db(os.path.join(udd, "Default", "Login Data"), [b"v11"] * 17)


def fx_corrupt(udd):
    fx_keyring(udd)
    with open(os.path.join(udd, "Default", "Login Data"), "r+b") as f:
        f.write(b"\x00" * 100)


def fx_chmod(udd):
    fx_keyring(udd)
    os.chmod(os.path.join(udd, "Default", "Login Data"), 0)


def fx_dirchmod(udd):
    fx_keyring(udd)
    os.chmod(os.path.join(udd, "Default"), 0)


def fx_basic(udd):
    login_db(os.path.join(udd, "Default", "Login Data"), [b"v10"] * 3)


def fx_fresh(udd):
    pass


FIXTURES = {"keyring": (fx_keyring, "keyring"), "corrupt-header": (fx_corrupt, "keyring"),
            "chmod000": (fx_chmod, "unknown"), "dir000": (fx_dirchmod, "unknown"),
            "own-file": (fx_basic, "basic"), "fresh": (fx_fresh, "none")}


def unlock(root):
    for dp, dn, fn in os.walk(root):
        for n in dn:
            os.chmod(os.path.join(dp, n), 0o755)
        for n in fn:
            if not os.path.islink(os.path.join(dp, n)):
                os.chmod(os.path.join(dp, n), 0o644)


class StoreMatrix(unittest.TestCase):
    """Settings applied with the keyring up or down, for every choice and every profile shape."""

    def setUp(self):
        self.d = tempfile.TemporaryDirectory()
        self.pol = os.path.join(self.d.name, "pol")
        os.makedirs(self.pol)

    def tearDown(self):
        unlock(self.d.name)
        self.d.cleanup()

    def fresh_module(self, name, fx):
        home = os.path.join(self.d.name, name)
        os.makedirs(home)
        m = load(home, self.pol, "")
        FIXTURES[fx][0](m.CHROMIUM_DATA)
        return m

    def test_scan_classifies_every_shape(self):
        for fx, (_, want) in FIXTURES.items():
            with self.subTest(fixture=fx):
                m = self.fresh_module("scan-" + fx, fx)
                self.assertEqual(m.profile_store(), want)

    def test_engine_matrix(self):
        n = 0
        for fx, kr, choice in itertools.product(FIXTURES, ("up", "down"), ("auto", "keyring", "basic")):
            n += 1
            with self.subTest(fixture=fx, keyring_at_apply=kr, choice=choice):
                os.environ["NYXUS_KEYRING"] = kr
                m = self.fresh_module("e%d" % n, fx)
                os.makedirs(os.path.dirname(m.SETTINGS), exist_ok=True)
                with open(m.SETTINGS, "w") as f:
                    json.dump({"br_password_store": choice}, f)
                r = m.apply_settings(m.read_settings())
                lines = rd(r["file"]).splitlines()
                stores = [l for l in lines if l.startswith("--password-store")]
                st = m.state()
                protected = FIXTURES[fx][1] in ("keyring", "unknown")
                self.assertNotIn("--password-store=basic" if protected else "--never--", lines)
                if choice == "auto":
                    self.assertEqual(stores, [])                       # never persisted
                elif choice == "keyring" or protected:
                    self.assertEqual(stores, ["--password-store=gnome-libsecret"])
                else:
                    self.assertEqual(stores, ["--password-store=basic"])
                self.assertEqual(r["basic_refused"], choice == "basic" and protected)
                self.assertEqual(st["basic_refused"], choice == "basic" and protected)
                if protected:
                    self.assertEqual(st["store_now"], "gnome-libsecret")
        self.assertEqual(n, 36)

    def test_end_to_end_with_the_launcher(self):
        """apply (keyring up/down) -> launch (keyring up/down/no service/crash/missing) through
        bin/nyxus-chromium with a SEALED PATH and a recorder in place of chromium. Needs Q22_SRC."""
        src = os.environ.get("Q22_SRC")
        if not src:
            self.skipTest("Q22_SRC not set")
        wrapper = os.path.join(src, "bin", "nyxus-chromium")
        stub = os.path.join(self.d.name, "stub")
        os.makedirs(stub)
        for tool in ("grep", "mkdir", "date", "timeout", "sleep"):
            os.symlink(shutil.which(tool), os.path.join(stub, tool))
        for tool in ("sudo", "pkexec", "run0", "doas", "paccache", "pacman", "systemctl", "flatpak", "paru", "yay",
                     "grub-install", "grub-mkconfig", "firewall-cmd", "rfkill", "nmcli", "bluetoothctl"):
            with open(os.path.join(stub, tool), "w") as f:
                f.write('#!/bin/bash\necho "STANDIN $0" >> "$STUBLOG"\nexit 1\n')
            os.chmod(os.path.join(stub, tool), 0o755)
        with open(os.path.join(stub, "secret-tool"), "w") as f:
            f.write('#!/bin/bash\ncase "$KR" in up) exit 1;; down) echo "no D-Bus" >&2; exit 1;; '
                    'nosvc) echo "not provided" >&2; exit 1;; crash) exit 139;; esac\nexit 1\n')
        with open(os.path.join(stub, "chromium-rec"), "w") as f:
            f.write('#!/bin/bash\nfor a in "$@"; do printf "%s\\n" "$a"; done > "$REC"\n')
        for x in ("secret-tool", "chromium-rec"):
            os.chmod(os.path.join(stub, x), 0o755)
        nost = os.path.join(self.d.name, "stub-nost")
        shutil.copytree(stub, nost, symlinks=True)
        os.unlink(os.path.join(nost, "secret-tool"))
        rows, n = [], 0
        for fx, kr_apply, choice, kr_launch in itertools.product(
                FIXTURES, ("up", "down", "absent"), ("auto", "keyring", "basic"), ("up", "down", "nosvc", "crash", "missing")):
            n += 1
            m = self.fresh_module("x%d" % n, fx)
            if kr_apply != "absent":                                   # absent = Settings never opened
                os.environ["NYXUS_KEYRING"] = kr_apply
                m.apply_settings({"br_password_store": choice})
            home = os.path.dirname(m.CFG)
            env = {"PATH": nost if kr_launch == "missing" else stub, "HOME": home, "XDG_CONFIG_HOME": m.CFG,
                   "XDG_STATE_HOME": os.path.join(home, ".state"), "KR": kr_launch,
                   "NYXUS_CHROMIUM_BIN": os.path.join(stub, "chromium-rec"), "REC": os.path.join(home, "rec"),
                   "STUBLOG": os.path.join(home, "stub.log")}
            subprocess.run(["/bin/bash", wrapper], env=env, check=True, timeout=30)
            got = [a for a in rd(env["REC"]).split("\n") if a.startswith("--password-store")]
            self.assertFalse(os.path.exists(env["STUBLOG"]), "a privileged stand-in was called")
            rows.append("%-14s apply-kr=%-6s choice=%-7s launch-kr=%-7s -> %s" % (fx, kr_apply, choice, kr_launch, " ".join(got)))
            with self.subTest(fixture=fx, apply=kr_apply, choice=choice, launch=kr_launch):
                self.assertEqual(len(got), 1)
                if FIXTURES[fx][1] in ("keyring", "unknown"):
                    self.assertEqual(got[0], "--password-store=gnome-libsecret")
                elif choice == "basic" and kr_apply != "absent":
                    self.assertEqual(got[0], "--password-store=basic")
                elif choice == "keyring" and kr_apply != "absent":
                    self.assertEqual(got[0], "--password-store=gnome-libsecret")
                else:   # Automatic: decided at THIS launch, whatever the keyring did at apply time
                    self.assertEqual(got[0], "--password-store=" + ("gnome-libsecret" if kr_launch == "up" else "basic"))
        out = os.environ.get("Q22_E2E_OUT")
        if out:
            with open(out, "w") as f:
                f.write("\n".join(rows) + "\n")
        self.assertEqual(n, 6 * 3 * 3 * 5)


if __name__ == "__main__":
    unittest.main()
