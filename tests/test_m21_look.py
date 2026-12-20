#!/usr/bin/env python3
"""m-21: helper accepts only ice|magma, writes atomically 0644; nyxus-publish-look reaches it over a socket
(a stand-in for systemd Accept=yes); staged install/undo scripts. Scratch dirs only, never touches /var/lib."""
import os, socket, stat, subprocess, sys, tempfile, threading, pathlib
repo = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1
scr = os.path.expanduser("~/.nyxus/agent-state/scratch")
if not os.path.isdir(scr):
    scr = os.environ.get("NYX_TEST_TMP") or os.environ.get("TMPDIR") or tempfile.gettempdir()
    os.makedirs(scr, exist_ok=True)
# HF6: an AF_UNIX path is limited to ~107 bytes, so bind the socket under a SHORT directory
# ($XDG_RUNTIME_DIR, e.g. /run/user/1001), never under a long HOME/scratch path.
_sockbase = os.environ.get("XDG_RUNTIME_DIR") or scr
if not os.path.isdir(_sockbase) or len(_sockbase) > 40:
    _sockbase = scr
if not os.path.isdir(_sockbase) or len(_sockbase) > 40:
    _sockbase = tempfile.gettempdir()
if (not os.path.isdir(_sockbase) or len(_sockbase) > 40) and os.path.isdir("/tmp"):
    _sockbase = "/tmp"
with tempfile.TemporaryDirectory(prefix="m21s", dir=_sockbase) as sockdir, \
     tempfile.TemporaryDirectory(dir=scr) as _d:
    d = pathlib.Path(_d); look = d / "look"; look.write_text("ice\n"); os.chmod(look, 0o664)
    sock = pathlib.Path(sockdir) / "s.sock"
    srv = socket.socket(socket.AF_UNIX); srv.bind(str(sock)); srv.listen(8)
    env = dict(os.environ, NYXUS_LOOK_TEST_FILE=str(look))
    stop = False
    def serve():
        while not stop:
            try: c, _ = srv.accept()
            except OSError: return
            subprocess.run([str(repo / "libexec/nyxus-look-helper")], stdin=c, stdout=c, env=env, timeout=10)
            c.close()
    threading.Thread(target=serve, daemon=True).start()
    def ask(payload: bytes) -> str:
        c = socket.socket(socket.AF_UNIX); c.connect(str(sock)); c.sendall(payload); c.shutdown(socket.SHUT_WR)
        return c.recv(256).decode().strip()
    ok(ask(b"magma\n") == "ok" and look.read_text() == "magma\n", "magma accepted")
    ok(stat.S_IMODE(os.stat(look).st_mode) == 0o644, "file mode 0644 after write (was 0664)")
    for bad_in in (b"../../etc/passwd\n", b"ice; touch PWNED\n", b"", b"ICE\n", b"magma\nice\n", b"x" * 400, b"$(touch PWNED)\n", b"\x00\xff"):
        look.write_text("ice\n")
        r = ask(bad_in)
        ok(r.startswith("refused") and look.read_text() == "ice\n", f"refused {bad_in[:24]!r}: {r}")
    ok(not (d / "PWNED").exists() and not list(d.glob(".look.*")), "no stray files")
    # symlink target is replaced, not followed
    other = d / "other"; other.write_text("keep\n"); look.unlink(); look.symlink_to(other)
    ok(ask(b"ice\n") == "ok" and other.read_text() == "keep\n" and not look.is_symlink(), "symlink never written through")
    # refused as real root cannot be tested here; confirm the code path exists
    ok("os.geteuid() == 0" in (repo / "libexec/nyxus-look-helper").read_text(), "test override refused as root (code)")
    # client end to end
    look.write_text("ice\n")
    r = subprocess.run(["bash", str(repo / "bin/nyxus-publish-look"), "magma"], env=dict(os.environ, NYXUS_LOOK_SOCK=str(sock), NYXUS_LOOK_FILE=str(look), NYXUS_LOOK_TEST_FILE=""), capture_output=True, text=True, timeout=20)
    ok(r.returncode == 0 and look.read_text() == "magma\n", f"publish-look via socket (rc {r.returncode}) {r.stderr.strip()}")
    r = subprocess.run(["bash", str(repo / "bin/nyxus-publish-look"), "evil"], capture_output=True, text=True)
    ok(r.returncode == 2, "publish-look refuses a bad word")
    # old-style fallback: no socket, group-writable file
    look.write_text("ice\n"); os.chmod(look, 0o664)
    subprocess.run(["bash", str(repo / "bin/nyxus-publish-look"), "magma"], env=dict(os.environ, NYXUS_LOOK_SOCK=str(d / "none"), NYXUS_LOOK_FILE=str(look)), check=True)
    ok(look.read_text() == "magma\n", "legacy fallback still works before the helper is installed")
    # hardened file: not writable for the caller and no socket -> exits 0 with a message, file untouched
    look.write_text("ice\n"); os.chmod(look, 0o444)
    r = subprocess.run(["bash", str(repo / "bin/nyxus-publish-look"), "magma"], env=dict(os.environ, NYXUS_LOOK_SOCK=str(d / "none"), NYXUS_LOOK_FILE=str(look)), capture_output=True, text=True)
    ok(look.read_text() == "ice\n" and "cannot write" in r.stderr, "read-only file untouched, says why")
    stop = True; srv.close()
    # staged install / undo
    st = d / "root"; (st / "var/lib/nyxus").mkdir(parents=True); (st / "var/lib/nyxus/look").write_text("magma\n"); os.chmod(st / "var/lib/nyxus/look", 0o664)
    e = dict(os.environ, NYXUS_M21_ROOT=str(st))
    r = subprocess.run([str(repo / "scripts/install-m21-look.sh")], env=e, capture_output=True, text=True)
    ok(r.returncode == 0, "staged install rc 0 " + r.stderr.strip())
    ok(stat.S_IMODE(os.stat(st / "var/lib/nyxus/look").st_mode) == 0o644, "staged look 0644")
    for f in ("usr/local/libexec/nyxus-look-helper", "etc/systemd/system/nyxus-look.socket", "etc/systemd/system/nyxus-look@.service", "etc/tmpfiles.d/nyxus-look.conf"):
        ok((st / f).exists(), "installed " + f)
    r = subprocess.run([str(repo / "scripts/install-m21-look.sh")], env=e, capture_output=True, text=True)
    ok(r.returncode != 0, "second install refused")
    r = subprocess.run([str(repo / "scripts/undo-m21-look.sh")], env=e, capture_output=True, text=True)
    ok(r.returncode == 0 and stat.S_IMODE(os.stat(st / "var/lib/nyxus/look").st_mode) == 0o664 and not (st / "usr/local/libexec/nyxus-look-helper").exists(), "undo restores 0664, archives new files " + r.stderr.strip())
    ok((st / "var/lib/nyxus/look").read_text() == "magma\n", "look content kept")

    # ---------------------------------------------------------------- round 2 (verifier D1 + HF1..HF5)
    import hashlib, time, re
    def rd(p): return (repo / p).read_text()
    # D1: the shipped image is hardened, not just the hand installer
    tmpf = rd("iso-builder/profile/airootfs/etc/tmpfiles.d/nyxus-look.conf")
    ok(re.search(r"^f\s+/var/lib/nyxus/look\s+0644\s+root\s+root\s", tmpf, re.M) is not None and "0664" not in re.sub(r"^#.*$", "", tmpf, flags=re.M), "D1 image tmpfiles creates the look file root:root 0644")
    lnk = repo / "iso-builder/profile/airootfs/etc/systemd/system/sockets.target.wants/nyxus-look.socket"
    ok(lnk.is_symlink() and os.readlink(lnk).endswith("nyxus-look.socket"), "D1 nyxus-look.socket enabled on the image (sockets.target.wants link)")
    ok("sockets.target.wants/nyxus-look.socket" in rd("iso-builder/build-iso.sh"), "D1 build-iso.sh asserts the enable link")
    cts = rd("scripts/check-theme-switch.py")
    ok("0664" not in "".join(l for l in cts.splitlines() if "nyxus/look" in l) and "sockets.target.wants/nyxus-look.socket" in cts, "D1 check-theme-switch accepts only the hardened form and checks the enable link")
    for fpath in ("iso-builder/profile/airootfs/etc/calamares/modules/users.conf", "iso-builder/profile/airootfs/usr/local/bin/nyxus-greeter", "iso-builder/profile/airootfs/etc/tmpfiles.d/nyxus-look.conf"):
        ok("root:users 0664" not in rd(fpath), "D1 stale 'root:users 0664' comment gone from " + fpath.split("/")[-1])
    # HF3 / HF1 / HF2 on the unit files
    sk = rd("systemd/system/nyxus-look.socket"); sv = rd("systemd/system/nyxus-look@.service")
    ok("SocketGroup=users" in sk and "SocketMode=0660" in sk and "0666" not in sk, "HF3 socket is group users, mode 0660")
    ok("MaxConnectionsPerSource=2" in sk, "HF1 socket MaxConnectionsPerSource=2")
    ok("RuntimeMaxSec=5" in sv, "HF1 service RuntimeMaxSec=5")
    for k in ("CapabilityBoundingSet=\n", "PrivateDevices=yes", "ProtectKernelModules=yes", "RestrictNamespaces=yes", "SystemCallFilter=@system-service", "SystemCallFilter=~@privileged @resources", "IPAddressDeny=any", "ProtectProc=invisible", "LockPersonality=yes", "UMask=0022"):
        ok(k in sv + "\n", "HF2 unit has " + k.strip())
    a = subprocess.run(["systemd-analyze", "security", "--offline=yes", str(repo / "systemd/system/nyxus-look@.service")], capture_output=True, text=True)
    m = re.search(r"exposure level for \S+: ([0-9.]+) (\w+)", a.stdout)
    ok(m is not None and float(m.group(1)) <= 1.5, "HF2 systemd-analyze security score " + (m.group(1) + " " + m.group(2) if m else "n/a: " + a.stderr[:80]))
    # HF2: the helper only makes syscalls the hardened filter allows (@system-service minus @privileged @resources)
    def expand(g, seen=None):
        seen = seen if seen is not None else set(); out = set()
        for l in subprocess.run(["systemd-analyze", "syscall-filter", g], capture_output=True, text=True).stdout.splitlines():
            l = l.strip()
            if not l or l.startswith("#") or l == g: continue
            if l.startswith("@"):
                if l not in seen: seen.add(l); out |= expand(l, seen)
            else: out.add(l)
        return out
    allowed = expand("@system-service") - expand("@privileged") - expand("@resources")
    tdir = pathlib.Path(sockdir); tl = tdir / "look2"; tl.write_text("ice\n")
    a_s, b_s = socket.socketpair(); a_s.sendall(b"magma\n"); a_s.shutdown(socket.SHUT_WR)
    trace = tdir / "trace"
    subprocess.run(["strace", "-f", "-qq", "-o", str(trace), str(repo / "libexec/nyxus-look-helper")], stdin=b_s, stdout=b_s, env=dict(os.environ, NYXUS_LOOK_TEST_FILE=str(tl)), timeout=20)
    used = {re.match(r"(?:\d+\s+)?([a-z_0-9]+)\(", l).group(1) for l in trace.read_text().splitlines() if re.match(r"(?:\d+\s+)?[a-z_0-9]+\(", l)}
    bad_sys = sorted(used - allowed)
    ok(tl.read_text() == "magma\n" and len(allowed) > 100 and not bad_sys, f"HF2 helper runs under the hardened syscall filter ({len(used)} syscalls used, denied: {bad_sys})")
    # HF1: an idle client is dropped by the helper itself (3 s), not left hanging
    a_s, b_s = socket.socketpair(); t0 = time.monotonic()
    p = subprocess.Popen([str(repo / "libexec/nyxus-look-helper")], stdin=b_s, stdout=b_s, env=dict(os.environ, NYXUS_LOOK_TEST_FILE=str(tl)))
    try: rc = p.wait(timeout=6)
    except subprocess.TimeoutExpired: p.kill(); p.wait(); rc = None
    dt = time.monotonic() - t0
    ok(rc == 2 and dt < 4.5 and a_s.recv(64).startswith(b"refused timeout"), f"HF1 idle client dropped after {dt:.1f}s (rc {rc})")
    # a slow-but-honest client (sends in two pieces within the window) still works
    a_s, b_s = socket.socketpair(); tl.write_text("ice\n")
    p = subprocess.Popen([str(repo / "libexec/nyxus-look-helper")], stdin=b_s, stdout=b_s, env=dict(os.environ, NYXUS_LOOK_TEST_FILE=str(tl)))
    a_s.sendall(b"mag"); time.sleep(0.5); a_s.sendall(b"ma\n"); p.wait(timeout=6)
    ok(tl.read_text() == "magma\n" and a_s.recv(16).startswith(b"ok"), "HF1 a split request inside the window is still accepted")
    # HF4 / HF5: install must survive a partial run; undo must be byte-identical
    def snap(root):
        out = {}
        for p in sorted(pathlib.Path(root).rglob("*")):
            rel = str(p.relative_to(root))
            if rel.startswith("var/lib/nyxus/m21-backup") or p.is_dir(): continue
            out[rel] = (hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() and not p.is_symlink() else "link", stat.S_IMODE(p.lstat().st_mode))
        return out
    def mkroot(name, look, pre_unit=True):
        r = d / name; (r / "var/lib/nyxus").mkdir(parents=True); (r / "etc/systemd/system").mkdir(parents=True); (r / "etc/tmpfiles.d").mkdir(parents=True)
        if look is not None: (r / "var/lib/nyxus/look").write_text(look); os.chmod(r / "var/lib/nyxus/look", 0o664)
        if pre_unit: (r / "etc/systemd/system/nyxus-look.socket").write_text("# ORIGINAL socket unit\n")
        (r / "etc/tmpfiles.d/nyxus-look.conf").write_text("# ORIGINAL tmpfiles\nf /var/lib/nyxus/look 0664 root users - ice\n")
        return r
    # HF5: look file absent before install -> after undo it is absent again (byte-identical tree)
    r5 = mkroot("r5", None); before = snap(r5); e5 = dict(os.environ, NYXUS_M21_ROOT=str(r5))
    ok(subprocess.run([str(repo / "scripts/install-m21-look.sh")], env=e5, capture_output=True).returncode == 0, "HF5 install with no look file")
    u = subprocess.run([str(repo / "scripts/undo-m21-look.sh")], env=e5, capture_output=True, text=True)
    after = snap(r5); extra_f = sorted(set(after) ^ set(before)); chg = sorted(k for k in before if k in after and before[k] != after[k])
    ok(u.returncode == 0 and not extra_f and not chg and not (r5 / "var/lib/nyxus/look").exists(), f"HF5 undo is byte-identical when the look file was absent (diff {extra_f + chg}) {u.stderr.strip()}")
    # HF4: partial run (a failing `install` on the 3rd call), then re-run, then undo -> original state restored
    r4 = mkroot("r4", "magma\n"); before = snap(r4)
    stubs = d / "stubs"; stubs.mkdir(); cnt = d / "cnt"; cnt.write_text("0")
    (stubs / "install").write_text(f'#!/bin/sh\nn=$(cat {cnt}); n=$((n+1)); echo $n >{cnt}\nif [ "$n" = 3 ] && [ -z "$M21_OK" ]; then echo "stub install failure" >&2; exit 1; fi\nexec /usr/bin/install "$@"\n')
    os.chmod(stubs / "install", 0o755)
    e4 = dict(os.environ, NYXUS_M21_ROOT=str(r4), PATH=str(stubs) + ":" + os.environ["PATH"])
    ok(subprocess.run(["sh", "-c", "install /dev/null " + str(d / "x") + "; install /dev/null " + str(d / "x")], env=e4, capture_output=True).returncode == 0 and not (subprocess.run(["sh", "-c", "install /dev/null " + str(d / "x")], env=e4, capture_output=True).returncode == 0), "HF4 stub install is on PATH and fails on call 3")
    cnt.write_text("0")
    r1 = subprocess.run([str(repo / "scripts/install-m21-look.sh")], env=e4, capture_output=True, text=True)
    ok(r1.returncode != 0, "HF4 first run fails midway (stub), as planned")
    cnt.write_text("0"); e4b = dict(e4, M21_OK="1")
    r2 = subprocess.run([str(repo / "scripts/install-m21-look.sh")], env=e4b, capture_output=True, text=True)
    ok(r2.returncode == 0, "HF4 re-run after the partial run succeeds " + r2.stderr.strip())
    u = subprocess.run([str(repo / "scripts/undo-m21-look.sh")], env=e4b, capture_output=True, text=True)
    after = snap(r4); extra_f = sorted(set(after) ^ set(before)); chg = sorted(k for k in before if k in after and before[k] != after[k])
    ok(u.returncode == 0 and not extra_f and not chg, f"HF4 undo after partial+re-run restores the ORIGINAL files (diff {extra_f + chg}) {u.stderr.strip()}")
    # and undo straight after a partial run (no re-run) works too
    r4b = mkroot("r4b", "ice\n"); before = snap(r4b); cnt.write_text("0")
    e4c = dict(os.environ, NYXUS_M21_ROOT=str(r4b), PATH=str(stubs) + ":" + os.environ["PATH"])
    subprocess.run([str(repo / "scripts/install-m21-look.sh")], env=e4c, capture_output=True)
    u = subprocess.run([str(repo / "scripts/undo-m21-look.sh")], env=e4c, capture_output=True, text=True)
    after = snap(r4b); extra_f = sorted(set(after) ^ set(before)); chg = sorted(k for k in before if k in after and before[k] != after[k])
    ok(u.returncode == 0 and not extra_f and not chg, f"HF4 undo right after a partial run restores the original (diff {extra_f + chg}) {u.stderr.strip()}")
sys.exit(1 if bad else 0)
