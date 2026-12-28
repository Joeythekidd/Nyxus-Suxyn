#!/usr/bin/env python3
"""T-0307: the security hardening wave.

  1. bin/nyxus-shieldd as a service: it starts and stops cleanly at any moment, also when systemd signals the whole unit; it
     lives through a lack of open files; a setting that cannot be a path blinds no watcher; it does not take itself for
     malware; ordinary files stay quiet and real ones are reported
  2. scripts/stage-t0307-security.sh on a scratch root: dry-run, apply, undo, and everything it must refuse
  3. docs/dev/SECURITY-HARDENING.md: every patch for a locked file applies to this tree (or is in it already), says what the
     script installs, and does what it promises: the guardian's unit, the installer's box ticked, --tpm2 with a PIN or Secure Boot
  4. nothing in the tree calls nyxus-pin-auth but its own test and two templates that nothing installs

Nothing real is read or touched: scratch folders only, no root, no service, no TPM, no network.
Run: PYTHONDONTWRITEBYTECODE=1 python3 -B tests/test_t0307_security_hardening.py     (exit 0 = PASS, about 20 seconds)
"""
import contextlib, hashlib, importlib.machinery, importlib.util, io, json, os, pathlib, re, resource, shutil, signal, subprocess, sys
import tempfile, time

import yaml

sys.dont_write_bytecode = True
REPO = pathlib.Path(__file__).resolve().parent.parent
TOOL, STAGE = REPO / "bin/nyxus-shieldd", REPO / "scripts/stage-t0307-security.sh"
DOC = REPO / "docs/dev/SECURITY-HARDENING.md"
UNIT = "systemd/user/nyxus-shieldd.service"
SYSCTL, SSH = "etc/sysctl.d/99-nyxus-hardening.conf", "etc/ssh/sshd_config.d/10-nyxus-keyonly.conf"
SCRATCH = pathlib.Path(os.path.realpath(tempfile.mkdtemp(prefix="t0307-")))
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"), flush=True)
    if not cond:
        bad += 1


def module(name, path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    m = importlib.util.module_from_spec(importlib.util.spec_from_loader(name, loader))
    loader.exec_module(m)
    return m


def put(path, text="", mode=None):
    path = pathlib.Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    if mode is not None:
        path.chmod(mode)
    return path


def until(what, seconds=20.0):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        try:
            if got := what():
                return got
        except (OSError, ValueError, KeyError):
            pass
        time.sleep(0.05)
    return None


# ══ 1 · the guardian as a service ════════════════════════════════════════════════════════════════════════════════
class Guard:
    """The real daemon in a made-up computer: a home, a /proc and /sys, and stand-ins for what it may start."""

    def __init__(self, name, settings=None):
        self.dir = SCRATCH / name
        self.home, self.root, self.bin = self.dir / "home", self.dir / "root", self.dir / "bin"
        for d in (self.home / "Downloads", self.home / ".config/autostart", self.root / "sys/bus/usb/devices", self.dir / "run"):
            d.mkdir(parents=True)
        put(self.root / "proc/sys/net/ipv4/ip_local_port_range", "32768 60999\n")
        self.listen()
        for n in ("tcp6", "udp", "udp6"):
            put(self.root / "proc/net" / n, "sl\n")
        put(self.bin / "notify-send", '#!/bin/sh\necho x >> "${0%/*}/toasts"\n', 0o755)
        put(self.bin / "systemctl", "#!/bin/sh\necho inactive; exit 3\n", 0o755)
        put(self.bin / "nyxus-shield", "#!/bin/sh\nexit 1\n", 0o755)
        if settings is not None:
            put(self.home / ".config/nyxus/shield.json", settings)
        self.env = {"HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.dir / "run"), "NYXUS_SHIELD_ROOT": str(self.root),
                    "NYXUS_SHIELD_BIN": str(self.bin), "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8"}

    def listen(self, *ports):
        rows = [f" {n}: 00000000:{p:04X} 00000000:0000 0A 00000000:00000000 00:00000000 00000000 {os.getuid()} 0 {9000 + p}" for n, p in enumerate(ports)]
        put(self.root / "proc/net/tcp", "\n".join(["sl", *rows]) + "\n")

    def start(self, files=0):
        limit = (lambda: resource.setrlimit(resource.RLIMIT_NOFILE, (files, files))) if files else None
        self.err = open(self.dir / "err", "ab+")
        self.p = subprocess.Popen([sys.executable, "-IS", str(TOOL), "--daemon"], env=self.env, stdin=subprocess.DEVNULL,
                                  stdout=self.err, stderr=self.err, start_new_session=True, preexec_fn=limit)
        return self

    def state(self):
        return json.loads((self.home / ".local/state/nyxus/shield/state.json").read_text())

    def ready(self):
        return until(lambda: len(self.state()["watchers"]) == 4 and self.state()["daemon"]["running"])

    def alerts(self):
        return self.state()["alerts"]

    def processes(self):
        out = []
        for p in pathlib.Path("/proc").glob("[0-9]*/stat"):
            with contextlib.suppress(OSError):
                f = p.read_text().rsplit(")", 1)[1].split()
                if int(f[3]) == self.p.pid and f[0] != "Z":
                    out.append(int(p.parent.name))
        return out

    def stop(self, everyone=False):
        for pid in self.processes() if everyone else [self.p.pid]:
            with contextlib.suppress(OSError):
                os.kill(pid, signal.SIGTERM)
        try:
            return self.p.wait(10)
        except subprocess.TimeoutExpired:
            self.p.kill()
            return "it had to be killed"

    def said(self):
        self.err.seek(0)
        return self.err.read().decode()


def guardian():
    print("1 the guardian as a service")
    g = Guard("live").start()
    ok(g.ready(), "it starts, and every watcher has looked once")
    put(g.home / "Downloads/holiday.jpg", "\xff\xd8 a picture")
    put(g.home / "Downloads/notes.txt", "curl is a program")
    put(g.home / "Downloads/report.pdf", "%PDF-1.7\n")
    (g.home / "Documents").mkdir()
    until(lambda: g.state()["watchers"]["downloads"]["looked"] >= 3)
    ok(g.alerts() == [] and not (g.bin / "toasts").exists(), "ordinary files make no alert and no notification", g.alerts())
    put(g.home / "Downloads/invoice.pdf.desktop", "[Desktop Entry]\nExec=x\n")
    put(g.home / ".config/autostart/new.desktop", "[Desktop Entry]\nExec=/opt/new\n")
    g.listen(8000)
    kinds = until(lambda: (k := sorted(e["kind"] for e in g.alerts())) == ["downloads", "persistence", "ports"] and k)
    ok(kinds, "a disguised download, a new autostart entry and a new listener: one alert each", g.alerts())
    put(g.home / ".config/autostart/new.desktop", "[Desktop Entry]\nExec=/opt/new\n")
    time.sleep(1.5)
    ok(len(g.alerts()) == 3, "written again with the same content, it is no news")
    ok(g.stop(everyone=True) == 0 and g.state()["daemon"]["running"] is False, "told to stop, it ends with 0 and writes down that it stopped")
    ok(g.said() == "", "it had nothing to say to the journal", g.said()[-400:])

    gs = [Guard(f"stop{n}").start() for n in range(8)]
    ends = []
    for n, one in enumerate(gs):                               # started together, stopped one after the other: 0 to 1.4 seconds of age
        time.sleep(0.2 if n else 0)
        t0 = time.monotonic()
        ends.append((one.stop(everyone=True), time.monotonic() - t0, one.said(), one.processes()))
    ok(all(rc in (0, -signal.SIGTERM) and t < 5 and not said and not left for rc, t, said, left in ends),
       "stopped at any moment of its start: at once, without a word, and nothing is left running", ends)

    few = Guard("few").start(files=9)
    time.sleep(1.5)
    alive, said = few.p.poll() is None, few.said()
    ok(alive and "could not start: Too many open files" in said and "Traceback" not in said, "no open file to be had: it says so and tries again, instead of ending", said[-300:])
    ok(few.stop() == 0, "and can still be stopped")

    odd = Guard("odd", json.dumps({"downloads": {"folder": "/x\0y"}, "persistence": {"extra": ["/tmp/\ud800", "~/kept"]}})).start()
    odd.ready()
    st = until(lambda: (s := odd.state())["settings_notes"] and s) or {"watchers": {}, "settings_notes": []}
    ok(len(st["watchers"]) == 4 and all(w["ok"] for w in st["watchers"].values()) and len(st["settings_notes"]) == 2,
       "a folder that cannot exist, in the settings: said, and all four watchers go on", st)
    put(odd.home / "Downloads/a.pdf.sh", "x")
    ok(until(lambda: any(e["kind"] == "downloads" for e in odd.alerts())), "and Downloads is still watched")
    ok(odd.stop() == 0 and odd.said() == "", "without a traceback in the journal", odd.said()[-300:])

    own = Guard("own")
    shutil.copy2(TOOL, put(own.home / ".local/bin/nyxus-shieldd"))
    own.start()
    own.ready()
    ok(own.alerts() == [], "its own program in ~/.local/bin is not taken for malware", [e["text"] for e in own.alerts()])
    put(own.home / ".local/bin/other", "#!/usr/bin/env python3\nexec(__import__('base64').b64decode('eA=='))\n", 0o755)
    ok(until(lambda: any(e["severity"] == "critical" and "hidden code" in e["text"] for e in own.alerts())), "a program that really unpacks and runs hidden code still is")
    own.stop()


# ══ 2 · the staging script ═══════════════════════════════════════════════════════════════════════════════════════
def stage(root, *args, path=STAGE):
    r = subprocess.run(["bash", str(path), *args, "--root", str(root)], capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


def picture(root):
    """Every path below root, with what it is: to compare before and after."""
    out = {}
    for p in sorted(root.rglob("*")):
        out[str(p.relative_to(root))] = os.readlink(p) if p.is_symlink() else p.read_text() if p.is_file() else "folder"
    return out


def computer(name, ssh="Include /etc/ssh/sshd_config.d/*.conf\n", on=False, key=False):
    root = SCRATCH / name
    put(root / "etc/passwd", "root:x:0:0::/root:/bin/bash\nann:x:1000:1000::/home/ann:/bin/bash\n")
    (root / "home/ann").mkdir(parents=True)
    if ssh is not None:
        put(root / "etc/ssh/sshd_config", ssh)
    if on:
        (root / "etc/systemd/system/multi-user.target.wants").mkdir(parents=True)
        (root / "etc/systemd/system/multi-user.target.wants/sshd.service").symlink_to("/usr/lib/systemd/system/sshd.service")
    if key:
        put(root / "home/ann/.ssh/authorized_keys", "ssh-ed25519 AAAA ann\n")
    return root


def staging():
    print("\n2 the staging script")
    shield = module("nyxus_shield", REPO / "bin/nyxus-shield")
    root = computer("plain", on=True, key=True)
    before = picture(root)
    rc, out = stage(root, "--dry-run")
    ok(rc == 0 and picture(root) == before and "nothing changed" in out and "WARNING" not in out, "--dry-run says what it would do and changes nothing", out)
    ok(stage(root)[0] == 0 and picture(root) == before, "without a mode it is a dry run")
    rc, out = stage(root, "--apply")
    ok(rc == 0 and all((root / f).is_file() for f in (SYSCTL, SSH)), "--apply adds the two files", out)
    ok(not (root / "etc/systemd/user").exists(), "and nothing where the package brings the guardian's unit: pacman would stop the whole update")
    lines = [ln.split(" = ") for ln in (root / SYSCTL).read_text().splitlines() if not ln.startswith("#")]
    ok(lines == [[k, str(v)] for k, _, v, _ in shield.SYSCTLS] and len(lines) == 9, "exactly the nine kernel settings of nyxus-shield and SECURITY-V2.md", lines)
    said = (REPO / "docs/SECURITY-V2.md").read_text().split("### P1.")[1].split("```")[1].split("\n")[1:-1]
    ok(said == [" = ".join(x) for x in lines], "in the words of the document", said)
    keyonly = [ln for ln in (root / SSH).read_text().splitlines() if not ln.startswith("#")]
    ok(keyonly == ["PasswordAuthentication no", "KbdInteractiveAuthentication no", "PermitEmptyPasswords no", "PermitRootLogin no"], "SSH: keys only, never as root", keyonly)
    ok({oct((root / f).stat().st_mode & 0o7777) for f in (SYSCTL, SSH)} == {"0o644"}, "readable by all, writable by root only")
    after = picture(root)
    rc, out = stage(root, "--apply")
    ok(rc == 0 and "nothing to do" in out and picture(root) == after, "a second --apply changes nothing")
    rc, out = stage(root, "--undo")
    now = {k: v for k, v in picture(root).items() if k in before}
    left = [k for k, v in picture(root).items() if k not in before and v != "folder" and "owner-steps" not in k]
    kept = [p for p in root.glob("var/lib/nyxus/owner-steps/t0307-security.undone-*/removed/etc/**/*") if p.is_file() or p.is_symlink()]
    ok(rc == 0 and now == before and left == [] and len(kept) == 2, "--undo takes them away again, and keeps a copy of each", (out, left, kept))
    ok(stage(root, "--undo")[0] == 0 and stage(root, "--apply")[0] == 0 and stage(root, "--undo")[0] == 0, "undo twice, and apply and undo once more")

    root = computer("edited")
    stage(root, "--apply")
    put(root / SYSCTL, "mine = 1\n")
    rc, out = stage(root, "--undo")
    ok(rc == 0 and "changed since" in out and any(p.read_text() == "mine = 1\n" for p in root.glob("var/**/99-nyxus-hardening.conf")), "a file that somebody edited is kept as they left it", out)

    if os.geteuid():
        root = computer("stuck")
        stage(root, "--apply")
        (root / SYSCTL).parent.chmod(0o555)                    # nothing can be moved out of it
        rc, out = stage(root, "--undo")
        ok(rc == 5 and "NEEDS A HAND STEP: run --undo again" in out, "a step of --undo that fails says what to do, and ends with 5", (rc, out))
        (root / SYSCTL).parent.chmod(0o755)
        rc, out = stage(root, "--undo")
        ok(rc == 0 and not (root / SYSCTL).exists() and not (root / SSH).exists(), "and once that is put right, --undo again finishes it", (rc, out))

    def refuses(name, text, change, *args, **made):
        root = computer(name, **made)
        change(root)
        before = picture(root)
        for mode in ("--dry-run", "--apply"):
            rc, out = stage(root, mode, *args)
            ok(rc == 3 and re.search(text, out) and picture(root) == before, f"refuses, and changes nothing ({mode[2:]}): {name}", (rc, out))
        return root

    def link(where, to):
        def change(root):
            (root / where).parent.mkdir(parents=True, exist_ok=True)
            put(root / to / "x", "")
            (root / where).symlink_to(root / to)
        return change

    refuses("a folder is a symlink", "is a symlink", link("etc/sysctl.d", "elsewhere"))
    refuses("the state folder is a symlink", "is a symlink", link("var/lib/nyxus", "elsewhere"))
    refuses("the file is a symlink", "is a symlink", lambda r: (put(r / "victim", "v"), (r / "etc/sysctl.d").mkdir(parents=True), (r / SYSCTL).symlink_to(r / "victim")))
    refuses("a dangling symlink", "is a symlink", lambda r: ((r / "etc/sysctl.d").mkdir(parents=True), (r / SYSCTL).symlink_to("/nowhere")))
    refuses("other content is there", "other content", lambda r: put(r / SYSCTL, "kernel.kptr_restrict = 0\n"))
    root = refuses("an older key-only file is there", "10-nyxus-keyonly.conf is there with other content .--skip-ssh", lambda r: put(r / SSH, "PasswordAuthentication no\n"))
    rc, out = stage(root, "--apply", "--skip-ssh")
    ok(rc == 0 and (root / SSH).read_text() == "PasswordAuthentication no\n" and (root / SYSCTL).exists(), "--skip-ssh leaves that one as it is and does the rest", out)
    refuses("an earlier file allows passwords", "05-cloud.conf: passwordauthentication yes", lambda r: put(r / "etc/ssh/sshd_config.d/05-cloud.conf", "PasswordAuthentication yes\n"))
    refuses("sshd_config allows root above its Include", "permitrootlogin yes", lambda r: None, ssh="PermitRootLogin yes\nInclude /etc/ssh/sshd_config.d/*.conf\n")
    refuses("a Match block allows passwords", "in a Match block", lambda r: put(r / "etc/ssh/sshd_config.d/95-x.conf", "Match User ann\n  PasswordAuthentication yes\n"))
    refuses("sshd_config reads no drop-ins", "does not read sshd_config.d", lambda r: None, ssh="Port 22\n")
    root = refuses("SSH is on and nobody has a key", "lock everybody out", lambda r: None, on=True)
    rc, out = stage(root, "--apply", "--skip-ssh")
    ok(rc == 0 and not (root / SSH).exists() and (root / SYSCTL).exists(), "--skip-ssh does the rest and leaves SSH alone", out)

    root = computer("fine", ssh="Include /etc/ssh/sshd_config.d/*.conf\nPasswordAuthentication yes\n")
    put(root / "etc/ssh/sshd_config.d/99-archlinux.conf", "KbdInteractiveAuthentication yes\nUsePAM yes\n")
    put(root / "etc/ssh/sshd_config.d/20-userdb.conf", "# PasswordAuthentication yes\nPasswordAuthentication no\n")
    put(root / "etc/sysctl.d/99-zz.conf", "kernel.kptr_restrict=0\n")
    rc, out = stage(root, "--apply")
    ok(rc == 0 and "99-zz.conf is read later and sets kernel.kptr_restrict = 0" in out, "what sshd reads after ours does not count; a sysctl file that is read later is named", out)
    if shutil.which("sshd") and shutil.which("ssh-keygen"):    # what does the real sshd make of it? (it reads, and listens to nothing)
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", str(root / "host")], check=True)
        conf = put(root / "sshd.conf", (root / "etc/ssh/sshd_config").read_text().replace("/etc/ssh", str(root / "etc/ssh")))
        r = subprocess.run([shutil.which("sshd"), "-T", "-f", str(conf), "-h", str(root / "host")], capture_output=True, text=True)
        want = {"passwordauthentication no", "kbdinteractiveauthentication no", "permitemptypasswords no", "permitrootlogin no"}
        ok(r.returncode == 0 and want <= set(r.stdout.lower().splitlines()), "the real sshd agrees: keys only, never as root", r.stderr)

    ask = re.search(r'grep (-\w+) -- "\$want"', STAGE.read_text())
    ok(ask and "i" in ask[1] and "x" in ask[1], "and the script understands its answer in either spelling, PasswordAuthentication or all small")

    cut = put(SCRATCH / "cut.sh", STAGE.read_text().replace('  mv -nT -- "$tmp" "$R$t"\n', '  mv -nT -- "$tmp" "$R$t"; [[ "$t" != "$SSH" ]] || kill -TERM $$\n'))
    root = computer("cut")
    before = picture(root)
    rc, out = stage(root, "--apply", path=cut)
    left = {k: v for k, v in picture(root).items() if v != "folder" and "owner-steps" not in k}
    ok("kill -TERM" in cut.read_text() and rc == 4 and left == {k: v for k, v in before.items() if v != "folder"}, "stopped half-way, it takes away what it added", (rc, out))
    forged = put(SCRATCH / "forged.sh", STAGE.read_text().replace("kernel.kptr_restrict = 1", "kernel.kptr_restrict = 0"))
    rc, out = stage(computer("forged"), "--apply", path=forged)
    ok(rc == 3 and "not the reviewed one" in out, "a text that is not the pinned one is refused", out)
    ok(subprocess.run(["bash", str(STAGE), "--apply", "--root", "/"], capture_output=True).returncode == 2, "--root / is refused")
    ok(subprocess.run(["bash", str(STAGE), "--apply", "--undo"], capture_output=True).returncode == 2, "and so are two modes at once")
    if os.geteuid():
        ok(subprocess.run(["bash", str(STAGE), "--apply"], capture_output=True).returncode == 2, "on the real system it does not start without root")
    code = re.sub(r'"[^"\n]*"', '""', "\n".join(ln for ln in STAGE.read_text().splitlines() if not re.match(r"\s*#", ln)))    # without what it says
    ok(not re.search(r"\b(sudo|pkexec|curl|wget)\b|\brm -r", code), "it asks for no password, fetches nothing and deletes no folder")


# ══ 3 · the patches for the locked files ═════════════════════════════════════════════════════════════════════════
def patches():
    print("\n3 the patches for the locked files")
    doc = DOC.read_text(encoding="utf-8")
    found = dict(re.findall(r"<!-- patch: ([\w-]+) -->\n```diff\n(.*?)^```$", doc, re.S | re.M))
    ok(sorted(found) == ["guardian-unit", "installer-encryption", "server-tpm2", "sysctl-ssh"], "four patches", sorted(found))
    tree = SCRATCH / "tree"
    names = {n for text in found.values() for n in re.findall(r"(?m)^diff --git a/(\S+) b/", text)}
    for n in names | {"tests/test_p07e_luks_secureboot.py"}:
        if (REPO / n).exists():
            (tree / n).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(REPO / n, tree / n)
    subprocess.run(["git", "init", "-q", str(tree)], check=True)
    for name, text in sorted(found.items()):
        def git(*args):
            return subprocess.run(["git", "-C", str(tree), "apply", *args, "-"], input=text, capture_output=True, text=True)
        there = git("--reverse", "--check").returncode == 0
        r = git()
        ok(there or r.returncode == 0, f"{name}: " + ("is in the tree already" if there else "applies to this tree"), r.stderr)

    part = yaml.safe_load((tree / "iso-builder/profile/airootfs/etc/calamares/modules/partition.conf").read_text())
    ok(part.get("preCheckEncryption") is True and part.get("enableLuksAutomatedPartitioning") is True, "the box Encrypt system starts ticked, and is still a box that can be unticked")
    ok(part.get("luksGeneration") == "luks2" and part.get("userSwapChoices") == ["file", "none"], "what stands behind it is as it was: LUKS2, no swap partition")

    root = computer("compare")
    stage(root, "--apply")
    air = "iso-builder/profile/airootfs/"
    same = [(tree / a).read_text() == (root / b).read_text() for a, b in ((air + SYSCTL, SYSCTL), (air + SSH, SSH))]
    ok(all(same), "the image gets exactly the files that the staging script installs", same)
    text = (tree / UNIT).read_text()
    if shutil.which("systemd-analyze"):
        probe = put(SCRATCH / "verify/nyxus-shieldd.service", text.replace("/usr/local/bin/nyxus-shieldd", str(TOOL)))
        r = subprocess.run(["systemd-analyze", "--user", "verify", str(probe)], capture_output=True, text=True, env={**os.environ, "XDG_RUNTIME_DIR": str(SCRATCH)})
        said = [ln for ln in r.stderr.splitlines() if "nyxus-shieldd" in ln]
        ok(r.returncode == 0 and not said, "systemd understands every line of the guardian's unit", r.stderr)
    ok(not re.search(r"(?m)^(Protect|Private)", text), "no Protect or Private line in it: it would no longer see which program has a port")
    ok("enable nyxus-shieldd.service" in (tree / "systemd/user-preset/80-nyxus.preset").read_text().splitlines(), "and the preset switches the guardian on")

    print("  the server installer")
    N = module("server_install", tree / "iso-builder/homebase/nyxus-server-install")
    vars_ = SCRATCH / "efivars"
    guid = "8be4df61-93ca-11d2-aa0d-00e098032b8c"

    def firmware(**values):
        shutil.rmtree(vars_, ignore_errors=True)
        vars_.mkdir()
        for k, v in values.items():
            (vars_ / f"{k}-{guid}").write_bytes(b"\6\0\0\0" + bytes([v]))
        return N.secure_boot_on(vars_)

    got = [firmware(SecureBoot=1, SetupMode=0), firmware(SecureBoot=0, SetupMode=0), firmware(SecureBoot=1, SetupMode=1), firmware(SecureBoot=1), firmware()]
    ok(got == [True, False, False, False, False], "Secure Boot counts only when it is on, out of Setup Mode, and both can be read", got)
    cmd, env = N.tpm2_enroll("/dev/x2", "correct horse")
    ok("--tpm2-with-pin=yes" in cmd and "correct horse" not in " ".join(cmd) and env["NEWPIN"] == "correct horse", "the PIN goes to the TPM, and not onto a command line", cmd)
    cmd, env = N.tpm2_enroll("/dev/x2", "")
    ok("--tpm2-with-pin=no" in cmd and env is None, "and without one it says so")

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


# ══ 4 · who calls nyxus-pin-auth ═════════════════════════════════════════════════════════════════════════════════
def pin_auth():
    print("\n4 who calls nyxus-pin-auth")
    r = subprocess.run(["git", "-C", str(REPO), "grep", "-lIE", "nyxus[-_]pin[-_]auth"], capture_output=True, text=True)
    if r.returncode > 1:
        print("  skip   this tree is not a git checkout")
        return
    own = {"docs/dev/SECURITY-HARDENING.md", "tests/test_t0307_security_hardening.py"}
    files = set(r.stdout.split()) - own
    doc = DOC.read_text(encoding="utf-8")
    ok(all(f"`{f}`" in doc for f in files), "every file that names it is in the audit", sorted(f for f in files if f"`{f}`" not in doc))
    calls = sorted(f for f in files if re.search(r"(?m)^[^#\n]*(?:/usr/local/bin/|\"bin\" / \")nyxus-pin-auth", (REPO / f).read_text(errors="replace"))
                   and not f.endswith((".md", ".html", ".txt")))
    ok(calls == ["scripts/test-nyxus-pin-auth-offline", "security/pin-unlock/pam.d/nyxus-pin-greeter", "security/pin-unlock/pam.d/nyxus-pin-lock"],
       "only its own test and the two PAM templates call it", calls)
    r = subprocess.run(["git", "-C", str(REPO), "grep", "-lE", r"security/pin-unlock|nyxus-pin-(lock|greeter)\b", "--", "iso-builder", "packaging", "installer",
                        "etc", "systemd", "quickshell", "bin", "libexec"], capture_output=True, text=True)
    ok(set(r.stdout.split()) <= {"bin/nyxus-pin-auth"}, "and nothing installs or uses those templates", r.stdout)
    ok((REPO / "bin/nyxus-pin-auth").is_file(), "it is still here: deleting it is the owner's decision")


try:
    ok(hashlib.sha256(STAGE.read_bytes()).hexdigest() in DOC.read_text(encoding="utf-8"), "the document names the staging script that was reviewed")
    guardian()
    staging()
    patches()
    pin_auth()
finally:
    for p in SCRATCH.rglob("*"):
        if p.is_dir() and not p.is_symlink():
            p.chmod(0o700)
    shutil.rmtree(SCRATCH)
print(f"\ntest_t0307_security_hardening: {'PASS' if not bad else f'{bad} FAILED'}")
sys.exit(1 if bad else 0)
