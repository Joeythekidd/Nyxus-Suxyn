#!/usr/bin/env python3
"""m-18: clip-io hardens the clipboard db (and everything it keeps) to owner-only on first run.
Runs in a scratch HOME; never touches the real one."""
import os, stat, subprocess, sys, tempfile, pathlib
sys.dont_write_bytecode = True
here = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m)
    bad += 0 if c else 1
def mode(p): return stat.S_IMODE(os.stat(p).st_mode)
with tempfile.TemporaryDirectory() as h:
    home = pathlib.Path(h)
    cdir = home / ".cache" / "cliphist"
    cdir.mkdir(parents=True)
    os.chmod(cdir, 0o755)
    db = cdir / "db"
    db.write_bytes(b"x" * 64)
    os.chmod(db, 0o644)
    pins = home / ".local/state/nyxus/clipboard-pins"
    pins.mkdir(parents=True)
    pf = pins / "pins.json"
    pf.write_text("[]")
    os.chmod(pf, 0o644)
    env = {"HOME": h, "PATH": "/nonexistent", "PYTHONDONTWRITEBYTECODE": "1", "XDG_CACHE_HOME": "", "XDG_STATE_HOME": ""}
    env = {k: v for k, v in env.items() if v}
    r = subprocess.run([sys.executable, "-I", "-B", str(here / "clip-io.py"), "recording"], env=env,
                       capture_output=True, text=True, timeout=30)
    ok(mode(cdir) == 0o700, "cliphist dir 0700 (was 0755) -> %o" % mode(cdir))
    ok(mode(db) == 0o600, "existing 0644 db fixed to 0600 on first run -> %o" % mode(db))
    ok(mode(pf) == 0o600, "pins file 0600 -> %o" % mode(pf))
    # new files this helper writes are 0600 from the first byte, even under umask 0
    os.umask(0)
    sys.path.insert(0, str(here))
    os.environ["HOME"] = h
    import importlib.util
    spec = importlib.util.spec_from_file_location("clipio", here / "clip-io.py")
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    t = home / "fresh.json"
    m._write_private(t, b"{}")
    ok(mode(t) == 0o600, "new file written 0600 under umask 0 -> %o" % mode(t))
    s = home / "sym"
    os.symlink(db, s)
    try:
        m._write_private(s, b"y"); ok(False, "refuses to write through a symlink")
    except OSError:
        ok(True, "refuses to write through a symlink")
sys.exit(1 if bad else 0)
