#!/usr/bin/env python3
"""T-0313: the four security patches prepared by T-0307, in the tree.

  1. key-only SSH in the image, under a name that sorts before what other packages add: asked of the real sshd, also together
     with the live image's own file and with a later file that wants passwords
  2. the nine kernel settings are the ones docs/SECURITY-V2.md decided on
  3. the guardian's unit: systemd accepts it, the preset switches it on, nothing in it hides who owns a port
  4. the installer's box starts ticked and can be unticked
  5. the server installer: --tpm2 with a PIN, or with Secure Boot

Nothing real is read or touched: scratch folders only, no root, no service, no TPM, no network.
Run: PYTHONDONTWRITEBYTECODE=1 python3 -B tests/test_t0313_security_wave2.py     (exit 0 = PASS, some seconds)
"""
import contextlib, importlib.machinery, importlib.util, io, os, pathlib, re, shutil, subprocess, sys, tempfile

import yaml

sys.dont_write_bytecode = True
REPO = pathlib.Path(__file__).resolve().parent.parent
ETC = REPO / "iso-builder/profile/airootfs/etc"
KEYONLY = "10-nyxus-keyonly.conf"
UNIT, PRESET = REPO / "systemd/user/nyxus-shieldd.service", REPO / "systemd/user-preset/80-nyxus.preset"
SCRATCH = pathlib.Path(os.path.realpath(tempfile.mkdtemp(prefix="t0313-")))
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"), flush=True)
    if not cond:
        bad += 1


def pairs(text, sep=None):
    return dict(tuple(x.strip() for x in l.split(sep, 1)) for l in text.splitlines() if l.strip() and not l.lstrip().startswith("#"))


# ══ 1 · SSH ══════════════════════════════════════════════════════════════════════════════════════════════════════
def ssh():
    print("1 SSH with keys only")
    ours = ETC / "ssh/sshd_config.d" / KEYONLY
    want = {"passwordauthentication": "no", "kbdinteractiveauthentication": "no", "permitemptypasswords": "no", "permitrootlogin": "no"}
    ok({k.lower(): v for k, v in pairs(ours.read_text()).items()} == want, "the file says four things and no more", ours.read_text())
    old = [p.name for p in (ETC / "ssh/sshd_config.d").iterdir() if "keyonly" in p.name and p.name != KEYONLY]
    ok(old == [], "and there is no second one under another name", old)

    if not shutil.which("sshd") or not shutil.which("ssh-keygen"):
        print("  skip   no sshd here to ask")
        return
    key = SCRATCH / "key"
    subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", str(key)], check=True)

    def says(name, **files):
        d = SCRATCH / name
        d.mkdir()
        for f, text in files.items():
            (d / f"{f}.conf").write_text(text)
        (d / "main").write_text(f"Include {d}/*.conf\n")
        r = subprocess.run([shutil.which("sshd"), "-T", "-f", str(d / "main"), "-h", str(key)], capture_output=True, text=True)
        return {k.lower(): v for k, v in (l.split(None, 1) for l in r.stdout.splitlines() if " " in l)} or {"error": r.stderr}

    def keyonly(got):
        return {k: got.get(k) for k in want} == want

    mine, live = ours.read_text(), (ETC / "ssh/sshd_config.d/10-nyxus-live.conf").read_text()
    wants = "PasswordAuthentication yes\nKbdInteractiveAuthentication yes\nPermitRootLogin yes\n"
    got = says("none")
    ok(got.get("passwordauthentication") == "yes", "without it sshd takes passwords (so the checks below mean something)", got)
    got = says("alone", **{KEYONLY[:-5]: mine})
    ok(keyonly(got), "with it: keys only, and no root", got)
    got = says("later", **{KEYONLY[:-5]: mine, "50-cloud-init": wants, "60-other": wants})
    ok(keyonly(got), "a later file that wants passwords does not get them", got)
    got = says("nineties", **{"90-nyxus-keyonly": mine, "50-cloud-init": wants})
    ok(not keyonly(got), "which the name 90- would have allowed", got)
    got = says("live", **{KEYONLY[:-5]: mine, "10-nyxus-live": live})
    ok(keyonly(got) and got.get("authorizedkeysfile") == "/etc/ssh/authorized_keys/%u" and got.get("maxauthtries") == "3",
       "on the live image its own file still says where the keys are", got)


# ══ 2 · the kernel ═══════════════════════════════════════════════════════════════════════════════════════════════
def kernel():
    print("\n2 the kernel settings")
    got = pairs((ETC / "sysctl.d/99-nyxus-hardening.conf").read_text(), "=")
    text = (REPO / "docs/SECURITY-V2.md").read_text(encoding="utf-8")
    decided = dict(re.findall(r"(?m)^((?:kernel|net|fs)\.[\w.]+) = (\d+)\s*$", text))
    ok(len(got) == 9 and got == decided, "the nine that docs/SECURITY-V2.md lists, with its values", (got, decided))


# ══ 3 · the guardian ═════════════════════════════════════════════════════════════════════════════════════════════
def guardian():
    print("\n3 the guardian's unit")
    text = UNIT.read_text(encoding="utf-8")
    lines = [l for l in text.splitlines() if l and not l.startswith("#")]
    ok("ExecStart=/usr/local/bin/nyxus-shieldd --daemon" in lines and (REPO / "bin/nyxus-shieldd").is_file(), "it starts the program that the tree has")
    hides = [l for l in lines if re.match(r"(Protect|Private)\w*=", l)]
    ok(hides == [], "no Protect or Private line: they would hide which program has a port", hides)
    ok("ConditionPathExists=!%h/.config/nyxus/shieldd.disabled" in lines and "ConditionUser=!@system" in lines, "it has the off switch, and is for people only")
    preset = [l.split() for l in PRESET.read_text().splitlines() if l and not l.startswith("#")]
    ok(preset.count(["enable", UNIT.name]) == 1, "the preset switches it on, once")
    lost = [u for verb, u in preset if verb == "enable" and not (REPO / "systemd/user" / u).is_file()]
    ok(lost == [], "and names no unit that the tree does not have (build-iso.sh stops at one)", lost)
    if not shutil.which("systemd-analyze"):
        print("  skip   no systemd-analyze here")
        return
    # The program is not in /usr/local/bin where tests run, so a copy names one that is.
    tool = SCRATCH / "nyxus-shieldd"
    tool.write_text("#!/bin/sh\n")
    tool.chmod(0o755)
    copy = SCRATCH / "unit" / UNIT.name
    copy.parent.mkdir()
    copy.write_text(text.replace("/usr/local/bin/nyxus-shieldd", str(tool)))
    copy.chmod(0o644)
    env = {**os.environ, "XDG_RUNTIME_DIR": str(SCRATCH), "HOME": str(SCRATCH)}
    r = subprocess.run(["systemd-analyze", "--user", "verify", "--man=no", str(copy)], capture_output=True, text=True, env=env)
    about = [l for l in (r.stdout + r.stderr).splitlines() if UNIT.name in l]
    ok(r.returncode == 0 and about == [], "systemd accepts every line", r.stdout + r.stderr)


# ══ 4 · the installer ════════════════════════════════════════════════════════════════════════════════════════════
def installer():
    print("\n4 the installer")
    part = yaml.safe_load((ETC / "calamares/modules/partition.conf").read_text())
    ok(part.get("preCheckEncryption") is True, "the box Encrypt system starts ticked")
    ok(part.get("enableLuksAutomatedPartitioning") is True, "it is a box, so it can be unticked")
    ok(part.get("luksGeneration") == "luks2" and part.get("userSwapChoices") == ["file", "none"], "what stands behind it is as it was: LUKS2, no swap partition")
    notes = " ".join((REPO / "iso-builder/RELEASE-NOTES.md").read_text(encoding="utf-8").split())
    ok("**Disk encryption** is on unless you untick **Encrypt system**" in notes and "is off unless you tick" not in notes, "the release notes say so")


# ══ 5 · the server installer ═════════════════════════════════════════════════════════════════════════════════════
def server():
    print("\n5 the server installer")
    loader = importlib.machinery.SourceFileLoader("server_install", str(REPO / "iso-builder/homebase/nyxus-server-install"))
    N = importlib.util.module_from_spec(importlib.util.spec_from_loader("server_install", loader))
    loader.exec_module(N)
    vars_ = SCRATCH / "efivars"

    def firmware(**values):
        shutil.rmtree(vars_, ignore_errors=True)
        vars_.mkdir()
        for k, v in values.items():
            (vars_ / f"{k}-8be4df61-93ca-11d2-aa0d-00e098032b8c").write_bytes(b"\6\0\0\0" + bytes([v]))
        return N.secure_boot_on(vars_)

    got = [firmware(SecureBoot=1, SetupMode=0), firmware(SecureBoot=0, SetupMode=0), firmware(SecureBoot=1, SetupMode=1), firmware(SecureBoot=1), firmware()]
    ok(got == [True, False, False, False, False], "Secure Boot counts only when it is on, out of Setup Mode, and both can be read", got)
    cmd, env = N.tpm2_enroll("/dev/x2", "correct horse")
    ok("--tpm2-with-pin=yes" in cmd and "correct horse" not in " ".join(cmd) and env["NEWPIN"] == "correct horse", "the PIN goes to the TPM, and not onto a command line", cmd)
    cmd, env = N.tpm2_enroll("/dev/x2", "")
    ok("--tpm2-with-pin=no" in cmd and env is None, "and without one it says so", cmd)

    def asked(args, stdin, secure):
        """What main() says before it touches anything. Every way to a program or a disk is closed."""
        def closed(*a, **k):
            raise AssertionError(f"it went on to {a}")

        class P(type(pathlib.Path())):
            def is_dir(self): return True
            def exists(self): return True
            def is_file(self): return True
            def is_block_device(self): return True

        err = io.StringIO()
        N.Path, N.run, N.secure_boot_on = P, closed, lambda *_: secure
        N.os = type("os", (), {"geteuid": staticmethod(lambda: 0), "environ": {}})
        N.subprocess = type("subprocess", (), {"run": staticmethod(closed)})
        old = sys.argv, sys.stdin
        sys.argv, sys.stdin = ["x", "--disk", "/dev/x", "--user", "ann", "--password-stdin", *args], io.StringIO(stdin)
        try:
            with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
                N.main()
        except SystemExit:
            return err.getvalue()
        finally:
            sys.argv, sys.stdin = old
        return "it went on"

    tpm, done = ["--encrypt", "--tpm2"], "without --yes"          # every question is answered, and it stops at the last one
    ok("needs a PIN" in asked(tpm, "password\n", True), "--tpm2 without a PIN is refused, with Secure Boot too")
    ok("needs a PIN" in asked(tpm, "password\n1234\n", False), "a short PIN as well")
    ok(done in asked(tpm, "password\n123456\n", False), "with a PIN it goes on")
    ok("needs Secure Boot" in asked([*tpm, "--tpm2-no-pin"], "password\n", False), "--tpm2-no-pin without Secure Boot is refused")
    ok(done in asked([*tpm, "--tpm2-no-pin"], "password\n", True), "with Secure Boot it goes on")
    ok("needs --tpm2" in asked(["--encrypt", "--tpm2-no-pin"], "password\n", True), "--tpm2-no-pin alone makes no sense")
    ok(done in asked(["--encrypt"], "password\n", False) and done in asked([], "password\n", False), "without --tpm2 nothing is asked that was not asked before")


try:
    ssh()
    kernel()
    guardian()
    installer()
    server()
finally:
    shutil.rmtree(SCRATCH, ignore_errors=True)
print(f"\ntest_t0313_security_wave2: {'PASS' if not bad else f'{bad} FAILED'}")
sys.exit(1 if bad else 0)
