#!/usr/bin/env python3
"""The login screen, as the build composes it from this tree, must LOAD (T-0051, PRP-0083, audit finding F-D1-10).

What went wrong: at ship ce05028a `quickshell/greeter/Greeter.qml` set `bleed:` on its `GreeterChrome { }`, and the
`GreeterChrome.qml` beside it had no such property. Quickshell's answer was "Failed to load configuration ... Cannot
assign to non-existent property "bleed"": a machine installed from that tree got a login screen that never drew. No
test loaded the composed login screen, so nothing saw it.

The black-glass kit (T-0054, PRP-0089): Greeter.qml draws its sign-in card from `greetbleed/`, a folder the tree did not
carry, so a machine installed from the tree fell back to the look before. The kit is in the tree now and the installer
copies it; this test holds both, and holds that the composed login screen finds it.

Three checks, the first two need no display:

  1. words   every property Greeter.qml sets on its GreeterChrome is one GreeterChrome.qml declares.
  2. kit     quickshell/greeter/greetbleed/ holds its 11 files, none of them executable, its qmldir names the
             components that are there, and scripts/install-greeter.sh copies the folder.
  3. load    the login screen is composed the way the build does it (`NYXUS_GREETER_DEST=<scratch>
             scripts/install-greeter.sh --install`, build-iso.sh's own recipe) and its shell.qml is loaded by the real
             Quickshell in a headless compositor. The composition must carry the kit, byte for byte the tree's, and
             the load must say "Configuration Loaded" with no QML error and no "File not found" for the kit.
             Then the control: the same composition with the kit moved out of the scratch copy is loaded once more,
             and that load MUST say "File not found" for the kit. So the line above is seen to catch a missing kit.

The load is sealed: its own HOME and runtime folder, no session bus, no system bus, no greetd socket and no sign-in
helper to call. Nothing is typed and nothing is shown on any screen. Without `qs`, `cage` or `rsync` the load is
SKIPPED (exit 77) after the first check has given its verdict.

To keep the logs of a run: GREETER_LOAD_KEEP=<folder>.
To load the composition with another black-glass kit laid over the tree's own:
GREETER_LOAD_KIT=<a greetbleed folder>, for example /usr/share/nyxus-greeter/greetbleed. It is only read.
"""
import os, pathlib, re, shutil, signal, subprocess, sys, tempfile, time

repo = pathlib.Path(__file__).resolve().parent.parent
OVERLAY = repo / "quickshell" / "greeter"
bad = 0
def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg)
    if not cond: bad += 1

# ── 1. words ─────────────────────────────────────────────────────────────────────────────────────────────────────────
def block_after(src, opener):
    """The text between the braces of the first `opener {` in src."""
    m = re.search(r"(?m)^[ \t]*" + re.escape(opener) + r"[ \t]*\{", src)
    if not m: return None
    depth, i, start = 1, m.end(), m.end()
    while i < len(src) and depth:
        c = src[i]
        if c == "{": depth += 1
        elif c == "}": depth -= 1
        i += 1
    return src[start:i - 1]

def top_level_names(block):
    """Names assigned straight inside the block (`name: value`), not inside a nested { }, ( ), [ ] or a comment."""
    block = re.sub(r"/\*.*?\*/", "", block, flags=re.S)
    names, depth = [], 0
    for line in block.split("\n"):
        code = re.sub(r"//.*$", "", line)
        if depth == 0:
            m = re.match(r"\s*([A-Za-z_][A-Za-z0-9_.]*)\s*:", code)
            if m: names.append(m.group(1))
        depth += sum(code.count(c) for c in "{([") - sum(code.count(c) for c in "})]")
        depth = max(depth, 0)
    return names

# what every Item has; a name outside this set must be declared by GreeterChrome.qml itself
ITEM = {"id", "objectName", "x", "y", "z", "width", "height", "implicitWidth", "implicitHeight", "visible", "opacity", "enabled", "focus",
        "clip", "scale", "rotation", "state", "parent", "activeFocusOnTab", "layer", "transformOrigin", "smooth", "antialiasing"}

def words():
    print("1. every property Greeter.qml sets on GreeterChrome is one GreeterChrome.qml has")
    greeter = (OVERLAY / "Greeter.qml").read_text(encoding="utf-8")
    chrome = (OVERLAY / "GreeterChrome.qml").read_text(encoding="utf-8")
    block = block_after(greeter, "GreeterChrome")
    ok(block is not None, "Greeter.qml builds a GreeterChrome")
    if block is None: return
    declared = set(re.findall(r"(?m)^\s*(?:default\s+|required\s+|readonly\s+)*property\s+[A-Za-z0-9_.<>]+\s+([A-Za-z_][A-Za-z0-9_]*)", chrome))
    declared |= set(re.findall(r"(?m)^\s*signal\s+([A-Za-z_][A-Za-z0-9_]*)", chrome))
    names = top_level_names(block)
    ok(len(names) >= 3, "the reading found what it sets (%d names: %s)" % (len(names), ", ".join(names)))
    missing = []
    for n in names:
        head = n.split(".")[0]
        if head in ITEM or head in ("anchors", "Layout", "Keys", "Accessible", "KeyNavigation", "Component"): continue
        if re.match(r"on[A-Z]", head):          # a handler: its signal or property must be there
            sig = head[2].lower() + head[3:]
            if sig in declared or (sig.endswith("Changed") and (sig[:-7] in declared or sig[:-7] in ITEM)): continue
            missing.append(n); continue
        if head not in declared: missing.append(n)
    ok(not missing, "none is missing from GreeterChrome.qml" + ("" if not missing else " (MISSING: %s)" % ", ".join(missing)))

# ── 2. kit ───────────────────────────────────────────────────────────────────────────────────────────────────────────
KIT = OVERLAY / "greetbleed"
KIT_FILES = ["MbBar.qml", "MbDot.qml", "MbGlass.qml", "MbHot.qml", "MbPool.qml", "MbT.qml", "Theme.qml", "qmldir",
             "shaders/mbglass.frag.qsb", "shaders/mbwear.frag.qsb", "textures/mbwear-noise.png"]

def kit():
    print("2. the black-glass kit is in the tree, and the installer copies it")
    have = sorted(str(f.relative_to(KIT)) for f in KIT.rglob("*") if f.is_file()) if KIT.is_dir() else []
    ok(have == sorted(KIT_FILES), "quickshell/greeter/greetbleed/ holds exactly its 11 files"
       + ("" if have == sorted(KIT_FILES) else " (missing: %s; extra: %s)" % (sorted(set(KIT_FILES) - set(have)), sorted(set(have) - set(KIT_FILES)))))
    execs = [f for f in have if (KIT / f).stat().st_mode & 0o111]
    ok(bool(have) and not execs, "none of them is executable (audit finding F-D1-09)" + ("" if not execs else " (%s)" % ", ".join(execs)))
    manifest = (KIT / "qmldir").read_text(encoding="utf-8") if (KIT / "qmldir").is_file() else ""
    named = re.findall(r"(?m)^\s*(?:singleton\s+)?[A-Za-z]+\s+[0-9.]+\s+(\S+\.qml)\s*$", manifest)
    ok(bool(named) and sorted(named) == sorted(f for f in KIT_FILES if f.endswith(".qml")),
       "its qmldir names the components that are there (%s)" % ", ".join(named))
    installer = (repo / "scripts" / "install-greeter.sh").read_text(encoding="utf-8")
    line = re.findall(r"(?m)^[ \t]*\[ -d \"\$OVERLAY/greetbleed\" \] && cp -r \"\$OVERLAY/greetbleed\" \"\$out/greetbleed\"[ \t]*$", installer)
    ok(len(line) == 1, "scripts/install-greeter.sh copies the kit into the composed login screen (the one copy line, %d found)" % len(line))

# ── 3. load ──────────────────────────────────────────────────────────────────────────────────────────────────────────
# Under scripts/run-tests.sh the first `qs` on PATH is a stand-in that only prints TRIPWIRE. This run is sealed, so it
# takes the real programs by full path; every other stand-in stays where the login screen would reach it.
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

# a line Quickshell or the QML engine prints when a file, a type, a name or a value is wrong
QML_ERROR = re.compile(r"Failed to load configuration|caused by @|ReferenceError|TypeError|SyntaxError|is not a type|is not defined|"
                       r"Cannot assign|non-existent property|Unable to assign|Type \S+ unavailable|is not installed|module \"[^\"]*\" is not|"
                       r"Cannot read property|No such file or directory|File not found|Binding loop")
# Greeter.qml LOOKS for its black-glass kit (greetbleed/MbPool.qml) and, by its own rule, draws the look before when the
# kit is not there ("a missing kit = the look before, never a broken login"). This is the line Quickshell prints then.
# With the kit in the composition it must not appear; in the control load, where the kit is moved out, it must.
KIT_PROBE = re.compile(r"@greetbleed/MbPool\.qml\[-1:-1\]: File not found")
KIT_ANY = re.compile(r"greetbleed.*File not found|File not found.*greetbleed")

def load():
    print("3. the composed login screen loads, with its black-glass kit")
    qs, cage, rsync = real("qs"), real("cage"), real("rsync")
    if not (qs and cage and rsync):
        print("SKIP the load: needs qs, cage and rsync (found: qs %s, cage %s, rsync %s)" % (qs, cage, rsync))
        return False
    work = pathlib.Path(tempfile.mkdtemp(prefix="gl-"))
    proc = None
    try:
        run_dir = work / "r"
        if len(str(run_dir / "wayland-0")) > 100:       # a socket path over 107 bytes makes the compositor abort: use a short one
            run_dir = pathlib.Path(tempfile.mkdtemp(prefix="gl-", dir="/tmp"))
        run_dir.mkdir(mode=0o700, exist_ok=True)
        dest, home, stub = work / "g", work / "h", work / "stub"
        (home / ".config").mkdir(parents=True); stub.mkdir()
        for tool in ("hyprctl", "loginctl", "systemctl", "udevadm", "nyxus-brightness", "nyxus-set-wallpaper"):
            (stub / tool).write_text("#!/bin/sh\nexit 0\n"); (stub / tool).chmod(0o755)
        (stub / "hyprctl").write_text("#!/bin/sh\necho '[]'\nexit 0\n")      # no compositor to ask: an empty JSON answer, which the shell reads as "nothing"
        base = {"PATH": "%s%s%s" % (stub, os.pathsep, os.environ.get("PATH", "/usr/bin")), "LANG": "C.UTF-8", "HOME": str(home), "USER": "newuser",
                "TMPDIR": str(work), "XDG_RUNTIME_DIR": str(run_dir), "PYTHONDONTWRITEBYTECODE": "1",
                "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/greeter-load-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/greeter-load-bus"}

        env = dict(base); env["NYXUS_GREETER_DEST"] = str(dest)
        r = subprocess.run(["bash", str(repo / "scripts" / "install-greeter.sh"), "--install"], env=env, cwd=str(work), capture_output=True, text=True)
        ok(r.returncode == 0, "scripts/install-greeter.sh --install composes it into a scratch folder (rc %d)%s" % (r.returncode, "" if r.returncode == 0 else ": " + (r.stdout + r.stderr)[-300:]))
        if r.returncode != 0: return True
        ok(all((dest / f).is_file() for f in ("shell.qml", "qmldir", "Greeter.qml", "GreeterChrome.qml", "Theme.qml")), "the entry, the manifest, the two login files and the shell's Theme are in it (%d qml)" % len(list(dest.glob("*.qml"))))
        ok((dest / "GreeterChrome.qml").read_bytes() == (OVERLAY / "GreeterChrome.qml").read_bytes(), "its GreeterChrome.qml is this tree's")

        composed = sorted(str(f.relative_to(dest / "greetbleed")) for f in (dest / "greetbleed").rglob("*") if f.is_file()) if (dest / "greetbleed").is_dir() else []
        same = composed == sorted(KIT_FILES) and all((dest / "greetbleed" / f).read_bytes() == (KIT / f).read_bytes() for f in KIT_FILES)
        ok(same, "the composition carries the kit, byte for byte the tree's (%d of 11 files)" % len(composed))
        other = os.environ.get("GREETER_LOAD_KIT")
        if other:
            shutil.copytree(other, dest / "greetbleed", dirs_exist_ok=True)
            print("       (another kit was laid over it from %s: %d files)" % (other, sum(1 for x in (dest / "greetbleed").rglob("*") if x.is_file())))
        env = dict(base)
        env.update({"WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland",
                    "NYXUS_LOOK": "ice", "NYXUS_GREET_BLEED": "on",    # the look's switch from here, not from this machine's /var/lib/nyxus/theme_bleed
                    "NYXUS_GREET_USER": "newuser", "NYXUS_GREET_USERS": "newuser", "NYXUS_GREET_AUTH": "/nonexistent/greeter-load-no-auth",
                    "QT_LOGGING_RULES": "qt.qpa.*=false"})
        keep = os.environ.get("GREETER_LOAD_KEEP")
        def run(name):
            """Load the composition once in the sealed headless compositor. Returns (log text, seconds it ran)."""
            nonlocal proc
            log_path = work / name
            with open(log_path, "wb") as out:
                proc = subprocess.Popen([cage, "--", qs, "-p", str(dest / "shell.qml")], env=env, cwd=str(work), stdout=out, stderr=subprocess.STDOUT, start_new_session=True)
                t0, verdict_at = time.time(), None
                while time.time() - t0 < 40 and proc.poll() is None:
                    text = log_path.read_text(encoding="utf-8", errors="replace")
                    if verdict_at is None and ("Configuration Loaded" in text or "Failed to load configuration" in text): verdict_at = time.time()
                    if verdict_at is not None and ("Failed to load configuration" in text or time.time() - verdict_at > 6): break   # 6 s more: what a running screen says
                    time.sleep(0.25)
                ran = time.time() - t0
                if proc.poll() is None:
                    os.killpg(proc.pid, signal.SIGTERM)
                    try: proc.wait(timeout=8)
                    except subprocess.TimeoutExpired: os.killpg(proc.pid, signal.SIGKILL); proc.wait()
                proc = None
            text = re.sub(r"\x1b\[[0-9;]*m", "", log_path.read_text(encoding="utf-8", errors="replace"))
            if keep:
                pathlib.Path(keep).mkdir(parents=True, exist_ok=True); (pathlib.Path(keep) / name).write_text(text, encoding="utf-8")
            return text, ran

        log, ran = run("greeter.log")
        has_kit = (dest / "greetbleed" / "MbPool.qml").is_file()
        errors = [l.strip() for l in log.split("\n") if QML_ERROR.search(l)]
        kit_lines = [l.strip() for l in log.split("\n") if KIT_ANY.search(l)]
        loaded = log.count("Configuration Loaded")
        ok("Failed to load configuration" not in log, "Quickshell does not say \"Failed to load configuration\"")
        ok(loaded >= 1, "it says \"Configuration Loaded\" (%d time(s), %.0f s run, %d log lines)" % (loaded, ran, len(log.split("\n"))))
        ok(has_kit and not kit_lines, "no \"File not found\" for the black-glass kit: the sign-in card is the kit's" + ("" if not kit_lines else " (%d line(s))" % len(kit_lines)))
        ok(not errors, "no QML error line" + ("" if not errors else " (%d)" % len(errors)))
        ok("TRIPWIRE" not in log, "it reached no real system tool")
        if errors or loaded < 1:
            print("     the log says:")
            for l in (errors or log.split("\n"))[:12]: print("       " + re.sub(r"^[0-9:. -]*", "", l)[:240])

        # the control: the same composition without the kit. It must still load (the look before), and it must say so.
        if has_kit:
            shutil.move(str(dest / "greetbleed"), str(work / "kit-moved-out"))
            log2, ran2 = run("greeter-no-kit.log")
            probe = [l for l in log2.split("\n") if KIT_PROBE.search(l)]
            ok(len(probe) >= 1, "control: with the kit moved out of the scratch copy, Quickshell says \"File not found\" for it (%d line(s), %.0f s run)" % (len(probe), ran2))
            ok(log2.count("Configuration Loaded") >= 1 and "Failed to load configuration" not in log2,
               "control: that login screen still loads (a missing kit is the look before, never a broken login)")
        return True
    finally:
        if proc is not None and proc.poll() is None:
            try: os.killpg(proc.pid, signal.SIGKILL)
            except OSError: pass
        shutil.rmtree(work, ignore_errors=True)
        if "run_dir" in locals() and run_dir.parent != work: shutil.rmtree(run_dir, ignore_errors=True)

def main() -> int:
    words()
    kit()
    ran = load()
    if bad:
        print("\ntest_greeter_load: FAIL (%d)" % bad); return 1
    if not ran:
        print("\ntest_greeter_load: SKIP (the first two checks passed; the load did not run)"); return 77
    print("\ntest_greeter_load: PASS"); return 0

if __name__ == "__main__":
    sys.exit(main())
