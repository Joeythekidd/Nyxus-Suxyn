"""Q-022 fix 1: the password-store matrix for bin/nyxus-chromium.

A profile whose saved passwords are encrypted by the system keyring ("v11") must ALWAYS start with
--password-store=gnome-libsecret: whatever the flags file, the extra flags or the caller ask for,
whether the keyring answers or not, and when the password file is torn, unreadable or behind a
folder that cannot be opened. Only a readable profile with nothing keyring-encrypted may get the
browser's own file ("basic"), and Automatic decides that at each launch, never from a file.

Everything runs on SANITIZED fixtures made here (random bytes after the prefix, no real data) with a
SEALED PATH: a stub folder only (no /usr/bin), stand-ins for every privileged tool, and a recorder in
place of chromium. Run: python3 -m unittest tests/test_q022_chromium_wrapper.py
"""
import itertools
import os
import shutil
import sqlite3
import stat
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
WRAPPER = os.path.join(os.path.dirname(HERE), "bin", "nyxus-chromium")
BASH = "/bin/bash"
REAL = {n: shutil.which(n) for n in ("grep", "mkdir", "date", "timeout", "sleep", "stat")}
PRIVILEGED = ("sudo", "pkexec", "run0", "doas", "paccache", "pacman", "systemctl", "flatpak", "paru", "yay",
              "grub-install", "grub-mkconfig", "firewall-cmd", "rfkill", "nmcli", "bluetoothctl", "busctl", "gdbus")

SECRET_TOOL = """#!/bin/bash
echo "$*" >> "$STUBLOG"
case "$KR" in
 up) exit 1;;
 down) echo "secret-tool: Cannot autolaunch D-Bus without X11 \\$DISPLAY" >&2; exit 1;;
 nosvc) echo "secret-tool: The name org.freedesktop.secrets was not provided by any .service files" >&2; exit 1;;
 hang) sleep 8; exit 1;;
 crash) exit 139;;
esac
exit 1
"""
RECORDER = """#!/bin/bash
for a in "$@"; do printf '%s\\n' "$a"; done > "$REC"
"""
STANDIN = """#!/bin/bash
echo "STANDIN $(basename "$0") $*" >> "$STUBLOG"
exit 1
"""


def _read(path):
    with open(path) as f:
        return f.read()


def _read_bytes(path):
    with open(path, "rb") as f:
        return f.read()


def _x(path, text):
    with open(path, "w") as f:
        f.write(text)
    os.chmod(path, 0o755)


def make_stub(d, secret_tool=True):
    os.makedirs(d)
    for n, p in REAL.items():
        os.symlink(p, os.path.join(d, n))
    for n in PRIVILEGED:
        _x(os.path.join(d, n), STANDIN)
    if secret_tool:
        _x(os.path.join(d, "secret-tool"), SECRET_TOOL)
    _x(os.path.join(d, "chromium-rec"), RECORDER)


def login_db(path, prefixes, wal=False):
    """A sanitized Login Data: the 3-byte prefix + random bytes, scrubbed URL and user name."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    con = sqlite3.connect(path)
    con.execute("create table logins (origin_url text, username_value text, password_value blob)")
    con.commit()
    if wal:
        con.execute("pragma journal_mode=wal")
        con.execute("pragma wal_autocheckpoint=0")
    for i, p in enumerate(prefixes):
        con.execute("insert into logins values (?, ?, ?)", ("https://example.invalid/%d" % i, "user%d" % i,
                                                            p + os.urandom(29)))
    con.commit()
    if wal:
        # copy the pair while the log still holds the rows (closing would fold them into the file)
        snap = path + ".snap"
        shutil.copyfile(path, snap)
        shutil.copyfile(path + "-wal", snap + "-wal")
        con.close()
        os.replace(snap, path)
        os.replace(snap + "-wal", path + "-wal")
        return
    con.close()


# profile -> (builder, protected?)
def p_keyring(udd):
    login_db(os.path.join(udd, "Default", "Login Data"), [b"v11"] * 17)


def p_keyring_corrupt(udd):
    p_keyring(udd)
    with open(os.path.join(udd, "Default", "Login Data"), "r+b") as f:
        f.write(b"\x00" * 100)                        # torn header: sqlite refuses it


def p_keyring_chmod(udd):
    p_keyring(udd)
    os.chmod(os.path.join(udd, "Default", "Login Data"), 0)


def p_keyring_dirchmod(udd):
    p_keyring(udd)
    os.chmod(os.path.join(udd, "Default"), 0)


def p_keyring_wal(udd):
    login_db(os.path.join(udd, "Default", "Login Data"), [b"v11"] * 3, wal=True)


def p_keyring_other_profile(udd):
    login_db(os.path.join(udd, "Default", "Login Data"), [b"v10"])
    login_db(os.path.join(udd, "Profile 1", "Login Data"), [b"v11"])


def p_keyring_account_store(udd):
    login_db(os.path.join(udd, "Default", "Login Data"), [])
    login_db(os.path.join(udd, "Default", "Login Data For Account"), [b"v11"])


def p_mixed(udd):
    login_db(os.path.join(udd, "Default", "Login Data"), [b"v10", b"v11"])


def p_basic(udd):
    login_db(os.path.join(udd, "Default", "Login Data"), [b"v10"] * 4)


def p_empty(udd):
    login_db(os.path.join(udd, "Default", "Login Data"), [])


def p_fresh(udd):
    pass


PROFILES = {
    "keyring": (p_keyring, True), "keyring-corrupt": (p_keyring_corrupt, True),
    "keyring-chmod000": (p_keyring_chmod, True), "keyring-dir000": (p_keyring_dirchmod, True),
    "keyring-wal": (p_keyring_wal, True), "keyring-profile1": (p_keyring_other_profile, True),
    "keyring-account": (p_keyring_account_store, True), "mixed": (p_mixed, True),
    "basic": (p_basic, False), "empty": (p_empty, False), "fresh": (p_fresh, False),
}
# flags file as Settings writes it (no line = Automatic), and the old/hand-made variants
FLAGFILES = {
    "absent": None,
    "auto": "--force-dark-mode\n--ozone-platform-hint=auto\n",
    "keyring": "--force-dark-mode\n--password-store=gnome-libsecret\n",
    "basic": "--force-dark-mode\n--password-store=basic\n",
}
KEYRING = ("up", "down", "nosvc", "crash", "missing")
ARGS = {"none": [], "basic-arg": ["--password-store=basic", "https://example.invalid/"]}


class Matrix(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = tempfile.mkdtemp(prefix="q022-wrapper-", dir=os.environ.get("Q22_SCRATCH") or None)
        make_stub(os.path.join(cls.root, "stub"))
        make_stub(os.path.join(cls.root, "stub-nost"), secret_tool=False)

    @classmethod
    def tearDownClass(cls):
        for dp, dn, fn in os.walk(cls.root):
            for n in dn:
                os.chmod(os.path.join(dp, n), 0o755)
            for n in fn:
                p = os.path.join(dp, n)
                if not os.path.islink(p):
                    os.chmod(p, 0o644)
        shutil.rmtree(cls.root)

    def launch(self, profile, flagfile, kr, args, extra=""):
        home = tempfile.mkdtemp(dir=self.root)
        cfg = os.path.join(home, ".config")
        PROFILES[profile][0](os.path.join(cfg, "chromium"))
        if FLAGFILES[flagfile] is not None:
            os.makedirs(os.path.join(cfg, "nyxus", "browser"))
            with open(os.path.join(cfg, "nyxus", "browser", "flags"), "w") as f:
                f.write("# GENERATED\n" + FLAGFILES[flagfile])
        stub = os.path.join(self.root, "stub-nost" if kr == "missing" else "stub")
        rec = os.path.join(home, "rec")
        env = {"PATH": stub, "HOME": home, "XDG_CONFIG_HOME": cfg, "XDG_STATE_HOME": os.path.join(home, ".state"),
               "NYXUS_CHROMIUM_BIN": os.path.join(stub, "chromium-rec"), "REC": rec, "KR": kr,
               "STUBLOG": os.path.join(home, "stub.log"), "NYXUS_CHROMIUM_EXTRA_FLAGS": extra}
        r = subprocess.run([BASH, WRAPPER] + ARGS[args], env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, 0, r.stderr)
        got = _read(rec).split("\n")
        log = os.path.join(home, ".state", "nyxus", "nyxus-chromium.log")
        stublog = _read(env["STUBLOG"]) if os.path.exists(env["STUBLOG"]) else ""
        self.assertNotIn("STANDIN", stublog)          # no privileged tool was ever called
        return got, (_read(log) if os.path.exists(log) else ""), stublog

    def test_matrix(self):
        rows = []
        for profile, flagfile, kr, args in itertools.product(PROFILES, FLAGFILES, KEYRING, ARGS):
            got, log, stublog = self.launch(profile, flagfile, kr, args)
            stores = [a for a in got if a.startswith("--password-store=")]
            rows.append((profile, flagfile, kr, args, stores))
            with self.subTest(profile=profile, flags=flagfile, keyring=kr, args=args):
                self.assertEqual(len(stores), 1, got)          # exactly one, decided by the wrapper
                protected = PROFILES[profile][1] or profile.startswith("keyring")
                asked = "basic" if args == "basic-arg" else flagfile
                if protected:
                    self.assertEqual(stores[0], "--password-store=gnome-libsecret")
                    self.assertEqual(stublog.count("lookup"), 0)    # nothing to decide: no probe
                    if asked == "basic":
                        self.assertIn("REFUSED --password-store=basic", log)
                elif asked == "basic":
                    self.assertEqual(stores[0], "--password-store=basic")
                elif asked == "keyring":
                    self.assertEqual(stores[0], "--password-store=gnome-libsecret")
                else:   # Automatic, decided now: keyring when it answers, else the own file for this run
                    want = "gnome-libsecret" if kr == "up" else "basic"
                    self.assertEqual(stores[0], "--password-store=" + want)
                self.assertTrue(got[0].startswith("--user-data-dir=") and got[0].endswith("/.config/chromium"), got)
        out = os.environ.get("Q22_MATRIX_OUT")
        if out:
            with open(out, "w") as f:
                for r in rows:
                    f.write("%-17s flags=%-8s launch-kr=%-8s args=%-10s -> %s\n" % (r[0], r[1], r[2], r[3], " ".join(r[4])))
        self.assertEqual(len(rows), len(PROFILES) * len(FLAGFILES) * len(KEYRING) * len(ARGS))

    def test_extra_flags_basic_refused(self):
        got, log, _ = self.launch("keyring", "absent", "down", "none", extra="--no-sandbox --password-store=basic")
        self.assertIn("--password-store=gnome-libsecret", got)
        self.assertNotIn("--password-store=basic", got)
        self.assertIn("--no-sandbox", got)
        self.assertIn("REFUSED", log)

    # ── Q-022c: allow-list, every spelling, CHROME_EXTRA_FLAGS, links, races, custom folders ──────────
    def run_wrapper(self, setup, args=(), flags=None, env_extra=None, kr="up", name="x"):
        home = tempfile.mkdtemp(dir=self.root)
        cfg = os.path.join(home, ".config")
        setup(os.path.join(cfg, "chromium"))
        if flags is not None:
            os.makedirs(os.path.join(cfg, "nyxus", "browser"))
            with open(os.path.join(cfg, "nyxus", "browser", "flags"), "w") as f:
                f.write(flags)
        stub = os.path.join(self.root, "stub")
        rec = os.path.join(home, "rec")
        env = {"PATH": stub, "HOME": home, "XDG_CONFIG_HOME": cfg, "XDG_STATE_HOME": os.path.join(home, ".state"),
               "NYXUS_CHROMIUM_BIN": os.path.join(stub, "chromium-rec"), "REC": rec, "KR": kr,
               "STUBLOG": os.path.join(home, "stub.log")}
        env.update(env_extra or {})
        r = subprocess.run([BASH, WRAPPER] + list(args), env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, 0, r.stderr)
        got = _read(rec).split("\n")
        log = os.path.join(home, ".state", "nyxus", "nyxus-chromium.log")
        return got, (_read(log) if os.path.exists(log) else ""), env

    def test_every_spelling_is_forced_to_keyring(self):
        asks = ["--password-store=basic", "-password-store=basic", "--password-store=kwallet", "--password-store=kwallet5",
                "--password-store=Basic", "--password-store=basic ", "-PASSWORD-STORE=Basic",
                "--password-store=kwallet6", "-password-store=kwallet"]
        for ask in asks:
            for where in ("cli", "flags", "extra"):
                kw = {}
                if where == "cli":
                    kw["args"] = [ask, "--keep-me"]
                elif where == "flags":
                    kw["flags"] = ask + "\n--keep-me\n"
                else:
                    kw["env_extra"] = {"NYXUS_CHROMIUM_EXTRA_FLAGS": ask + " --keep-me"}
                got, log, _ = self.run_wrapper(p_keyring, **kw)
                with self.subTest(ask=ask, where=where):
                    self.assertEqual([a for a in got if "password-store" in a.lower()], ["--password-store=gnome-libsecret"], got)
                    self.assertIn("--keep-me", got)
                    self.assertIn("REFUSED", log)

    # ── Q-022c fix round: a caller's --user-data-dir ────────────────────────────────────────────────
    def _udd_run(self, where, ask, other=p_keyring, live=p_basic, kr="up", cwd=None, name="ud11"):
        home = tempfile.mkdtemp(dir=self.root)
        cfg = os.path.join(home, ".config")
        live(os.path.join(cfg, "chromium"))
        od = os.path.join(home, name)
        if other:
            other(od)
        a = ask(od)
        stub = os.path.join(self.root, "stub")
        rec = os.path.join(home, "rec")
        env = {"PATH": stub, "HOME": home, "XDG_CONFIG_HOME": cfg, "XDG_STATE_HOME": os.path.join(home, ".state"),
               "NYXUS_CHROMIUM_BIN": os.path.join(stub, "chromium-rec"), "REC": rec, "KR": kr,
               "STUBLOG": os.path.join(home, "stub.log")}
        args = []
        if where == "cli":
            args = a
        elif where == "flags":
            os.makedirs(os.path.join(cfg, "nyxus", "browser"))
            with open(os.path.join(cfg, "nyxus", "browser", "flags"), "w") as f:
                f.write("\n".join(a) + "\n")
        elif where == "extra":
            env["NYXUS_CHROMIUM_EXTRA_FLAGS"] = " ".join(a)
        r = subprocess.run([BASH, WRAPPER] + args, env=env, capture_output=True, text=True, timeout=30, cwd=cwd or home)
        return r, home, od, (_read(rec).split("\n") if os.path.exists(rec) else None)

    def test_user_data_dir_forms_scan_the_dir_chromium_opens(self):
        # ud11 holds keyring-encrypted ("v11") passwords, the live profile is clear: a caller pointing
        # at ud11 with --password-store=basic must still end on gnome-libsecret, with ONE user-data-dir.
        forms = {
            "eq": lambda d: ["--user-data-dir=" + d, "--password-store=basic"],
            "single-dash": lambda d: ["-user-data-dir=" + d, "--password-store=basic"],
            "upper": lambda d: ["--USER-DATA-DIR=" + d, "--password-store=basic"],
            "separate": lambda d: ["--user-data-dir", d, "--password-store=basic"],
            "single-dash-separate": lambda d: ["-user-data-dir", d, "--password-store=basic"],
        }
        for name, ask in forms.items():
            for where in ("cli", "flags"):
                r, home, od, got = self._udd_run(where, ask)
                with self.subTest(form=name, where=where):
                    self.assertEqual(r.returncode, 0, r.stderr)
                    self.assertEqual([a for a in got if "user-data-dir" in a.lower()], ["--user-data-dir=" + od], got)
                    self.assertEqual([a for a in got if "password-store" in a], ["--password-store=gnome-libsecret"], got)
        # extra flags are split on spaces, so only forms without spaces apply
        for name in ("eq", "single-dash", "separate"):
            r, home, od, got = self._udd_run("extra", forms[name])
            with self.subTest(form=name, where="extra"):
                self.assertEqual([a for a in got if "user-data-dir" in a.lower()], ["--user-data-dir=" + od], got)
                self.assertEqual([a for a in got if "password-store" in a], ["--password-store=gnome-libsecret"], got)

    def test_user_data_dir_verifier_ud11_repro(self):
        r, home, od, got = self._udd_run("cli", lambda d: ["--user-data-dir=" + d, "--password-store=basic"], name="ud11")
        self.assertEqual(got[0], "--user-data-dir=" + od)
        self.assertEqual(sum(1 for a in got if a.startswith("--user-data-dir")), 1)
        self.assertIn("--password-store=gnome-libsecret", got)
        self.assertNotIn("--password-store=basic", got)

    def test_user_data_dir_other_direction_keyring_live_clear_target(self):
        # live profile is keyring-protected, caller points at a CLEAR dir with basic: that is honoured
        r, home, od, got = self._udd_run("cli", lambda d: ["--user-data-dir=" + d, "--password-store=basic"], other=p_basic, live=p_keyring)
        self.assertEqual([a for a in got if "user-data-dir" in a], ["--user-data-dir=" + od])
        self.assertEqual([a for a in got if "password-store" in a], ["--password-store=basic"])
        # and a nonexistent target does not borrow the live profile's state: it is simply clear
        r, home, od, got = self._udd_run("cli", lambda d: ["--user-data-dir=/nonexistent-q022c"], other=None, live=p_keyring)
        self.assertEqual([a for a in got if "user-data-dir" in a], ["--user-data-dir=/nonexistent-q022c"])

    def test_user_data_dir_last_one_wins_across_sources(self):
        home = tempfile.mkdtemp(dir=self.root)
        cfg = os.path.join(home, ".config")
        p_basic(os.path.join(cfg, "chromium"))
        a, b = os.path.join(home, "a"), os.path.join(home, "b")
        p_basic(a); p_keyring(b)
        os.makedirs(os.path.join(cfg, "nyxus", "browser"))
        with open(os.path.join(cfg, "nyxus", "browser", "flags"), "w") as f:
            f.write("--user-data-dir=" + b + "\n")
        stub = os.path.join(self.root, "stub")
        env = {"PATH": stub, "HOME": home, "XDG_CONFIG_HOME": cfg, "XDG_STATE_HOME": os.path.join(home, ".state"),
               "NYXUS_CHROMIUM_BIN": os.path.join(stub, "chromium-rec"), "REC": os.path.join(home, "rec"), "KR": "up",
               "STUBLOG": os.path.join(home, "stub.log"), "NYXUS_CHROMIUM_EXTRA_FLAGS": "--user-data-dir=" + a}
        # flags file says b (keyring), extra says a (clear), argv says b again: last = b
        subprocess.run([BASH, WRAPPER, "--user-data-dir=" + b, "--password-store=basic"], env=env, check=True, timeout=30)
        got = _read(env["REC"]).split("\n")
        self.assertEqual([x for x in got if "user-data-dir" in x], ["--user-data-dir=" + b])
        self.assertIn("--password-store=gnome-libsecret", got)
        # last = a (clear): basic is honoured
        subprocess.run([BASH, WRAPPER, "--user-data-dir=" + a, "--password-store=basic"], env=env, check=True, timeout=30)
        got = _read(env["REC"]).split("\n")
        self.assertEqual([x for x in got if "user-data-dir" in x], ["--user-data-dir=" + a])
        self.assertIn("--password-store=basic", got)

    def test_user_data_dir_chrome_extra_flags_env(self):
        r, home, od, got = self._udd_run("cli", lambda d: [])
        home = tempfile.mkdtemp(dir=self.root)
        cfg = os.path.join(home, ".config")
        p_basic(os.path.join(cfg, "chromium")); od = os.path.join(home, "ud11"); p_keyring(od)
        stub = os.path.join(self.root, "stub")
        envrec = os.path.join(stub, "chromium-env2")
        _x(envrec, '#!/bin/bash\nprintf "%s|%s" "${CHROME_EXTRA_FLAGS-<unset>}" "$*" > "$REC"\n')
        env = {"PATH": stub, "HOME": home, "XDG_CONFIG_HOME": cfg, "XDG_STATE_HOME": os.path.join(home, ".state"),
               "NYXUS_CHROMIUM_BIN": envrec, "REC": os.path.join(home, "rec"), "KR": "up", "STUBLOG": os.path.join(home, "s.log"),
               "CHROME_EXTRA_FLAGS": "--user-data-dir=" + od + " --keep=1"}
        subprocess.run([BASH, WRAPPER], env=env, check=True, timeout=30)
        out = _read(env["REC"])
        self.assertTrue(out.startswith("--keep=1|"), out)
        self.assertEqual(out.count("--user-data-dir"), 1, out)
        self.assertIn("--user-data-dir=" + od, out)

    def test_user_data_dir_tilde_relative_spaces(self):
        home = tempfile.mkdtemp(dir=self.root)
        cfg = os.path.join(home, ".config")
        p_basic(os.path.join(cfg, "chromium"))
        spaced = os.path.join(home, "my data", "ud 11")
        p_keyring(spaced)
        stub = os.path.join(self.root, "stub")
        base = {"PATH": stub, "HOME": home, "XDG_CONFIG_HOME": cfg, "XDG_STATE_HOME": os.path.join(home, ".state"),
                "NYXUS_CHROMIUM_BIN": os.path.join(stub, "chromium-rec"), "REC": os.path.join(home, "rec"), "KR": "up",
                "STUBLOG": os.path.join(home, "stub.log")}
        cases = [
            (["--user-data-dir=~/my data/ud 11", "--password-store=basic"], home),
            (["--user-data-dir", "~/my data/ud 11", "--password-store=basic"], home),
            (["--user-data-dir=my data/ud 11", "--password-store=basic"], home),            # relative to cwd
            (["--user-data-dir=ud 11", "--password-store=basic"], os.path.join(home, "my data")),
            (["--user-data-dir=" + spaced, "--password-store=basic"], "/"),
        ]
        for args, cwd in cases:
            subprocess.run([BASH, WRAPPER] + args, env=base, check=True, timeout=30, cwd=cwd)
            got = _read(base["REC"]).split("\n")
            with self.subTest(args=args, cwd=cwd):
                self.assertEqual([x for x in got if "user-data-dir" in x], ["--user-data-dir=" + spaced], got)
                self.assertIn("--password-store=gnome-libsecret", got)
        # bare "~" means the home dir itself
        subprocess.run([BASH, WRAPPER, "--user-data-dir=~"], env=base, check=True, timeout=30)
        self.assertIn("--user-data-dir=" + home, _read(base["REC"]).split("\n"))

    def test_user_data_dir_empty_is_refused(self):
        for where, ask in (("cli", ["--user-data-dir="]), ("cli", ["-user-data-dir="]), ("cli", ["--user-data-dir", ""]),
                           ("cli", ["--user-data-dir"]), ("flags", ["--user-data-dir="]), ("extra", ["--user-data-dir="])):
            r, home, od, got = self._udd_run(where, lambda d, ask=ask: ask)
            with self.subTest(where=where, ask=ask):
                self.assertEqual(r.returncode, 2, r.stderr)
                self.assertIsNone(got)               # Chromium never started
                self.assertIn("empty --user-data-dir", r.stderr)

    def test_no_user_data_dir_given_uses_default_one(self):
        r, home, od, got = self._udd_run("cli", lambda d: [])
        self.assertEqual([a for a in got if "user-data-dir" in a], ["--user-data-dir=" + os.path.join(home, ".config", "chromium")])

    def test_chrome_extra_flags_env_is_cleaned(self):
        got, log, _ = self.run_wrapper(p_keyring, env_extra={"CHROME_EXTRA_FLAGS": "--password-store=basic --user-agent=KEEP -password-store=kwallet"})
        self.assertEqual([a for a in got if "password-store" in a], ["--password-store=gnome-libsecret"])
        self.assertIn("CHROME_EXTRA_FLAGS", log)

    def test_chrome_extra_flags_reaches_exec_cleaned(self):
        stubdir = os.path.join(self.root, "stub")
        envrec = os.path.join(stubdir, "chromium-env")
        _x(envrec, '#!/bin/bash\nprintf "%s" "${CHROME_EXTRA_FLAGS-<unset>}" > "$REC"\n')
        for given, want in (("--password-store=basic --user-agent=KEEP", "--user-agent=KEEP"),
                            ("--password-store=basic", "<unset>"), ("--user-agent=KEEP", "--user-agent=KEEP"),
                            ("-password-store=basic  --a=1 --password-store=kwallet --b=2", "--a=1 --b=2")):
            got, _, env = self.run_wrapper(p_keyring, env_extra={"CHROME_EXTRA_FLAGS": given, "NYXUS_CHROMIUM_BIN": envrec})
            with self.subTest(given=given):
                self.assertEqual("\n".join(got), want)

    def test_harmless_switch_positive_control(self):
        got, log, _ = self.run_wrapper(p_keyring, args=["--user-agent=A", "-user-agent=B", "--lang=en"],
                                       env_extra={"NYXUS_CHROMIUM_EXTRA_FLAGS": "--no-sandbox"}, flags="--force-dark-mode\n")
        self.assertEqual(got[1:5], ["--force-dark-mode", "--password-store=gnome-libsecret", "--no-sandbox", "--user-agent=A"])
        self.assertIn("-user-agent=B", got)
        self.assertIn("--lang=en", got)
        self.assertEqual(log, "")

    def test_clear_profile_keeps_basic_and_other_asks(self):
        got, _, _ = self.run_wrapper(p_basic, args=["-password-store=basic"])
        self.assertEqual([a for a in got if "password-store" in a], ["--password-store=basic"])
        got, _, _ = self.run_wrapper(p_basic, args=["--password-store=Basic "])
        self.assertEqual([a for a in got if "password-store" in a], ["--password-store=basic"])

    def test_links_are_protected_like_the_engine(self):
        def dangling(udd):
            os.makedirs(os.path.join(udd, "Default"))
            os.symlink(os.path.join(udd, "nowhere"), os.path.join(udd, "Default", "Login Data"))

        def loop(udd):
            os.makedirs(os.path.join(udd, "Default"))
            os.symlink("Login Data", os.path.join(udd, "Default", "Login Data"))

        def dirdangling(udd):
            os.makedirs(udd)
            os.symlink(os.path.join(udd, "nowhere"), os.path.join(udd, "Default"))

        def valid_clear(udd):
            p_basic(udd)
            os.rename(os.path.join(udd, "Default", "Login Data"), os.path.join(udd, "real"))
            os.symlink(os.path.join(udd, "real"), os.path.join(udd, "Default", "Login Data"))

        def valid_keyring(udd):
            p_keyring(udd)
            os.rename(os.path.join(udd, "Default", "Login Data"), os.path.join(udd, "real"))
            os.symlink(os.path.join(udd, "real"), os.path.join(udd, "Default", "Login Data"))

        for fn, protected in ((dangling, True), (loop, True), (dirdangling, True), (valid_keyring, True), (valid_clear, False)):
            for kr in ("up", "down"):
                got, log, _ = self.run_wrapper(fn, kr=kr, args=["--password-store=basic"])
                with self.subTest(case=fn.__name__, kr=kr):
                    if protected:
                        self.assertIn("--password-store=gnome-libsecret", got)
                        self.assertNotIn("--password-store=basic", got)
                    else:
                        self.assertIn("--password-store=basic", got)

    def test_rewrite_race_never_gives_basic(self):
        """Login Data truncated and rewritten in place while the launcher scans it."""
        import threading
        home = tempfile.mkdtemp(dir=self.root)
        cfg = os.path.join(home, ".config")
        p_keyring(os.path.join(cfg, "chromium"))
        target = os.path.join(cfg, "chromium", "Default", "Login Data")
        blob = _read_bytes(target)
        stop = threading.Event()

        def churn():
            while not stop.is_set():
                with open(target, "wb") as f:      # truncate, then rewrite
                    f.write(b"")
                    f.flush()
                    f.write(blob)
        stub = os.path.join(self.root, "stub")
        env = {"PATH": stub, "HOME": home, "XDG_CONFIG_HOME": cfg, "XDG_STATE_HOME": os.path.join(home, ".state"),
               "NYXUS_CHROMIUM_BIN": os.path.join(stub, "chromium-rec"), "REC": os.path.join(home, "rec"), "KR": "down",
               "STUBLOG": os.path.join(home, "stub.log")}
        t = threading.Thread(target=churn)
        t.start()
        try:
            for _ in range(60):
                subprocess.run([BASH, WRAPPER, "--password-store=basic"], env=env, check=True, timeout=30)
                self.assertEqual([a for a in _read(env["REC"]).split("\n") if "password-store" in a],
                                 ["--password-store=gnome-libsecret"])
        finally:
            stop.set()
            t.join()

    def test_custom_profile_folder_is_scanned(self):
        def custom(udd):
            login_db(os.path.join(udd, "Default", "Login Data"), [b"v10"])
            login_db(os.path.join(udd, "Work", "Login Data"), [b"v11"])

        def custom_locked(udd):
            login_db(os.path.join(udd, "Default", "Login Data"), [b"v10"])
            login_db(os.path.join(udd, "Work", "Login Data"), [b"v10"])
            os.chmod(os.path.join(udd, "Work"), 0)
        got, _, _ = self.run_wrapper(custom, args=["--profile-directory=Work", "--password-store=basic"], kr="down")
        self.assertEqual([a for a in got if "password-store" in a], ["--password-store=gnome-libsecret"])
        got, _, _ = self.run_wrapper(custom, args=["--password-store=basic"], kr="down")    # folder not even named
        self.assertEqual([a for a in got if "password-store" in a], ["--password-store=gnome-libsecret"])
        got, _, _ = self.run_wrapper(custom_locked, args=["--profile-directory=Work", "--password-store=basic"], kr="down")
        self.assertEqual([a for a in got if "password-store" in a], ["--password-store=gnome-libsecret"])

    def test_hanging_keyring_times_out_to_own_file_on_fresh_only(self):
        got, _, _ = self.launch("fresh", "absent", "hang", "none")
        self.assertIn("--password-store=basic", got)
        got, _, _ = self.launch("keyring", "absent", "hang", "none")
        self.assertIn("--password-store=gnome-libsecret", got)

    def test_temporary_fallback_does_not_stick(self):
        """Keyring down at one launch, up at the next: the second launch is on the keyring again."""
        home = tempfile.mkdtemp(dir=self.root)
        cfg = os.path.join(home, ".config")
        stub = os.path.join(self.root, "stub")
        env = {"PATH": stub, "HOME": home, "XDG_CONFIG_HOME": cfg, "XDG_STATE_HOME": os.path.join(home, ".state"),
               "NYXUS_CHROMIUM_BIN": os.path.join(stub, "chromium-rec"), "REC": os.path.join(home, "rec"),
               "STUBLOG": os.path.join(home, "stub.log")}
        for kr, want in (("down", "basic"), ("up", "gnome-libsecret"), ("down", "basic"), ("up", "gnome-libsecret")):
            subprocess.run([BASH, WRAPPER], env=dict(env, KR=kr), check=True, timeout=30)
            self.assertIn("--password-store=" + want, _read(env["REC"]).split("\n"))
        self.assertFalse(os.path.exists(os.path.join(cfg, "nyxus", "browser", "flags")))   # nothing persisted

    def test_fixture_is_sanitized_and_keeps_its_entries(self):
        d = tempfile.mkdtemp(dir=self.root)
        p_keyring(d)
        con = sqlite3.connect(os.path.join(d, "Default", "Login Data"))
        rows = con.execute("select substr(password_value,1,3), count(*), max(origin_url) from logins group by 1").fetchall()
        con.close()
        self.assertEqual(rows, [(b"v11", 17, "https://example.invalid/9")])


if __name__ == "__main__":
    unittest.main()
