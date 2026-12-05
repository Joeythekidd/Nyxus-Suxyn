"""sec-indicators (Q-032): privacy-watch.py reports who holds a camera node, on the open/close
EVENT (inotify), and nothing in between. Uses a stand-in /dev folder with a regular file named
video0; the holder is this test's own child process, seen through the real /proc."""
import json
import os
import pathlib
import select
import subprocess
import sys
import tempfile
import time

HERE = pathlib.Path(__file__).resolve().parent.parent
WATCH = HERE / "privacy-watch.py"


def read_line(p, timeout=5.0):
    r, _, _ = select.select([p.stdout], [], [], timeout)
    if not r:
        raise AssertionError("no line from privacy-watch within %.1fs" % timeout)
    return json.loads(p.stdout.readline())


def test_events():
    with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as d:
        dev = pathlib.Path(d) / "dev"
        dev.mkdir()
        (dev / "video0").write_bytes(b"")
        env = dict(os.environ, NYXUS_PRIVACY_DEV_DIR=str(dev))
        p = subprocess.Popen([sys.executable, "-I", "-u", str(WATCH)], stdout=subprocess.PIPE, text=True, env=env)
        try:
            first = read_line(p)
            assert first == {"camera": [], "devices": ["video0"]}, first
            # a "camera app" opens the device and keeps it open
            holder = subprocess.Popen([sys.executable, "-c",
                                       "import sys,time; f=open(sys.argv[1],'rb'); print('open',flush=True); time.sleep(30)",
                                       str(dev / "video0")], stdout=subprocess.PIPE, text=True)
            assert holder.stdout.readline().strip() == "open"
            st = read_line(p)
            assert [r["pid"] for r in st["camera"]] == [holder.pid], st
            assert st["camera"][0]["device"] == "video0" and st["camera"][0]["app"].startswith("python"), st
            # it closes (the process ends) -> one line saying nobody
            holder.kill(); holder.wait()
            st = read_line(p)
            assert st["camera"] == [], st
            # a camera is plugged in -> new device listed (the watcher watches it from then on)
            (dev / "video2").write_bytes(b"")
            st = read_line(p)
            assert st["devices"] == ["video0", "video2"], st
            # idle: no output at all (event-driven, never a timer)
            r, _, _ = select.select([p.stdout], [], [], 1.5)
            assert not r, "privacy-watch printed while nothing happened"
        finally:
            p.kill(); p.wait()


def test_once_fixture_proc():
    with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as d:
        dev = pathlib.Path(d) / "dev"; dev.mkdir(); (dev / "video0").write_bytes(b"")
        proc = pathlib.Path(d) / "proc"
        for pid, name in (("42", "obs"), ("43", "bash")):
            (proc / pid / "fd").mkdir(parents=True)
            (proc / pid / "comm").write_text(name + "\n")
        os.symlink(str(dev / "video0"), proc / "42" / "fd" / "7")
        os.symlink("/dev/null", proc / "43" / "fd" / "0")
        out = subprocess.run([sys.executable, "-I", str(WATCH), "--once"], capture_output=True, text=True,
                             env=dict(os.environ, NYXUS_PRIVACY_DEV_DIR=str(dev), NYXUS_PRIVACY_PROC_DIR=str(proc)))
        st = json.loads(out.stdout)
        assert st == {"camera": [{"app": "obs", "pid": 42, "device": "video0"}], "devices": ["video0"]}, st


if __name__ == "__main__":
    test_once_fixture_proc(); test_events(); print("ok: privacy-watch (fixture + live inotify events)")
