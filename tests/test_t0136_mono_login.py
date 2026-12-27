#!/usr/bin/env python3
"""T-0136 (PRP-0084): Mono audio that says On is really on again after sign-in.

1. The real bin/nyxus-mono-audio `login` against a stand-in sound server (its own pactl, pw-loopback and ps first on
   PATH; no real audio is touched): it waits for an output, then turns the down-mix on; with the setting off it does nothing.
2. The real bin/nyxus-session-start, sealed in bwrap, runs `nyxus-mono-audio login` and starts the session without
   waiting for it.
Run: python3 tests/test_t0136_mono_login.py   (exit 0 = PASS)
"""
import json, os, pathlib, shutil, signal, subprocess, sys, tempfile, time

REPO = pathlib.Path(__file__).resolve().parent.parent
bad = 0


def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    bad += 0 if cond else 1


def tool(path, text):
    path.write_text("#!/bin/sh\n" + text)
    path.chmod(0o755)


with tempfile.TemporaryDirectory() as tmp:
    tmp = pathlib.Path(tmp)
    bin_, cfg, state = tmp / "bin", tmp / "h/.config/nyxus", tmp / "h/.local/state"
    bin_.mkdir()
    cfg.mkdir(parents=True)
    d = tmp / "server"
    d.mkdir()
    # the sound server: for the first DUMMY asks there is no output yet, only its stand-in "auto_null"
    tool(bin_ / "pactl", '''D="%s"
case "$1" in
  get-default-sink) n=$(cat "$D/asks" 2>/dev/null || echo 0); n=$((n+1)); echo $n > "$D/asks"
      if [ -f "$D/default" ]; then cat "$D/default"; elif [ "$n" -le "$(cat "$D/dummy")" ]; then echo auto_null; else echo speakers; fi ;;
  set-default-sink) echo "$2" > "$D/default" ;;
  list) [ -f "$D/mono" ] && printf '1\\tnyxus_mono_sink\\tx\\n'; printf '2\\tspeakers\\tx\\n' ;;
esac
''' % d)
    tool(bin_ / "pw-loopback", 'D="%s"; echo "$$" >> "$D/loops"; printf "%%s\\n" "$*" > "$D/args"; : > "$D/mono"; sleep 60\n' % d)
    tool(bin_ / "ps", 'cat "%s/loops" 2>/dev/null\n' % d)          # never the machine's own processes
    env = {"HOME": str(tmp / "h"), "XDG_CONFIG_HOME": str(tmp / "h/.config"), "XDG_STATE_HOME": str(state),
           "PATH": "%s:/usr/bin:/bin" % bin_}

    def login(setting, dummy):
        for f in ("asks", "default", "mono", "args", "loops"):
            (d / f).unlink(missing_ok=True)
        (d / "dummy").write_text(str(dummy))
        if setting is None:
            (cfg / "settings.json").unlink(missing_ok=True)
        else:
            (cfg / "settings.json").write_text(json.dumps({"mono_audio": setting}))
        return subprocess.run(["bash", str(REPO / "bin/nyxus-mono-audio"), "login"], env=env, capture_output=True, text=True, timeout=120)

    def stop_loops():
        for pid in (d / "loops").read_text().split() if (d / "loops").exists() else []:
            try:
                os.killpg(int(pid), signal.SIGTERM)
            except (OSError, ValueError):
                pass

    r = login(True, 3)
    args = (d / "args").read_text() if (d / "args").exists() else ""
    ok(r.returncode == 0 and (d / "default").exists() and (d / "default").read_text().strip() == "nyxus_mono_sink",
       "setting on: the mono sink is made and becomes the output (rc %d %s)" % (r.returncode, r.stderr.strip()))
    ok("target.object=speakers" in args, "it feeds the real output, not the dummy it saw first")
    loops = (d / "loops").read_text().split() if (d / "loops").exists() else []
    r = subprocess.run(["bash", str(REPO / "bin/nyxus-mono-audio"), "apply"], env=env, capture_output=True, text=True, timeout=60)
    ok(r.returncode == 0 and len(loops) == 1 and (d / "loops").read_text().split() == loops, "asked again while on: still one loopback (and the lock is not held by it)")
    stop_loops()
    for setting in (False, None):
        r = login(setting, 0)
        ok(r.returncode == 0 and not (d / "args").exists() and not (d / "asks").exists(), "setting %s: nothing happens and nothing is waited for" % setting)

    # ── the session runs it, and does not wait for it ──
    if not shutil.which("bwrap"):
        print("SKIP: bwrap not installed: the session-start run was not made")
    else:
        local = tmp / "h/.local/bin"
        local.mkdir(parents=True)
        for name in ("dbus-update-activation-environment", "gsettings", "nyxus-publish-look", "nyxus-gpu-probe", "lspci",
                     "nyxus-hypr-launch", "nyxus-safe-keycheck", "nyxus-compositor-gpu", "nyxus-resolve-home-paths"):
            tool(local / name, "exit 1\n")
        tool(local / "start-hyprland", ': > "$HOME/started"\nsleep 2\n')
        tool(local / "nyxus-mono-audio", 'sleep 1; echo "$1" > "$HOME/mono-ran"\n')
        (tmp / "h/.cache").mkdir()
        t0 = time.monotonic()
        r = subprocess.run(["bwrap", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--tmpfs", "/run", "--tmpfs", "/tmp",
                            "--bind", str(tmp), str(tmp), "--unshare-net", "--unshare-ipc", "--die-with-parent", "--clearenv",
                            "--setenv", "HOME", str(tmp / "h"), "--setenv", "PATH", "/usr/bin", "--setenv", "USER", "tester",
                            "--setenv", "NYXUS_SAFE_KEYCHECK", "0", "--setenv", "DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent",
                            "bash", str(REPO / "bin/nyxus-session-start")], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
        ran = tmp / "h/mono-ran"
        ok(r.returncode == 0 and (tmp / "h/started").exists(), "the session starts (rc %d, %.1f s) %s" % (r.returncode, time.monotonic() - t0, r.stderr[-200:]))
        ok(ran.exists() and ran.read_text().strip() == "login", "and runs `nyxus-mono-audio login` beside it")

print("\ntest_t0136_mono_login: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
