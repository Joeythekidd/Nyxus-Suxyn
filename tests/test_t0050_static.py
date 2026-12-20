#!/usr/bin/env python3
"""T-0050 (audit batch 2): the fixes that can be shown without a running shell.

Each numbered part names its finding in the final audit (T-0042). On ship f06c273a every part fails (kept as the
control log of the ticket); nothing here needs a display, a bus or the network.

  1. F-D1-03 / F-D1-04  the image build's two text guards (iso-builder/build-iso.sh, "application suite payloads are
                        referenced but not staged" and "referenced binaries are not staged") find nothing in the
                        folders this ticket may edit; the one line left is the SYSTEM-locked first-boot step
  2. F-D1-03            the Brain probe still asks for the same file, and still copes with it being absent
  3. F-D5-07            the update checker and the voice daemon have no fallback to a retired file
  4. F-D5-07            the bar's tape rows are built only where the recorder has reported itself (the code that
                        builds the menu is run; the running shell is in test_t0050_live.py)
  5. F-D2-01            no IPC function called `show` is the only door, and no comment gives the dead spelling
  6. F-D5-01            the five bin/ tools that run as root have the helpers' first line; the three bash ones fix
                        PATH under real root
  7. F-D5-04            the q032r test builds its sealed box from the system folders, not from the caller's PATH
  8. F-D5-08            the crash watcher stays quiet for a ticket worktree and for an agent session's scratch folder
  9. F-D1-09            no tracked data file under quickshell/ is executable (the Lock*.qml files wait for the
                        owner's Rule 0 word and are named), and the composed login-screen tree has the exec bit on
                        the one script the image profile names
 10. F-D6-05            scripts/check-all.sh: every linter is gated or listed with a reason; one in no list fails
 11. F-D3-14            the phone helper says whether it found a photo organizer
 12. q032r pins         the four changed bin/ files are the build source the owner step expects

Run: PYTHONDONTWRITEBYTECODE=1 python3 -B tests/test_t0050_static.py     (exit 0 = PASS)
"""
import hashlib, importlib.machinery, importlib.util, json, os, pathlib, re, shutil, subprocess, sys, tempfile

repo = pathlib.Path(__file__).resolve().parent.parent
QS = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def read(rel): return (repo / rel).read_text(encoding="utf-8", errors="replace")
def tracked(*paths):
    return subprocess.run(["git", "-C", str(repo), "ls-files", "-z", "--"] + list(paths), capture_output=True, text=True, check=True).stdout.split("\0")[:-1]
def load(rel, name, env=None):
    """a script without a .py name, loaded as a module (its `if __name__` block does not run)"""
    old = dict(os.environ)
    os.environ.update(env or {})
    try:
        loader = importlib.machinery.SourceFileLoader(name, str(repo / rel))
        spec = importlib.util.spec_from_loader(name, loader); m = importlib.util.module_from_spec(spec)
        sys.dont_write_bytecode = True
        loader.exec_module(m)
        return m
    finally:
        os.environ.clear(); os.environ.update(old)

# ── 1. the two text guards of the image build ────────────────────────────────────────────────────────────────────────
print("1. F-D1-03 / F-D1-04: the bake's text guards")
bake = read("iso-builder/build-iso.sh")
PAYLOAD = r"(/opt/nyxus|\$\{NYXUS_APP_DIR:-/opt/nyxus\})/?[A-Za-z0-9_./-]+\.py"
BINREF = r"/usr/local/(bin|sbin|libexec)/nyxus-[a-zA-Z0-9_-]+"
ok(PAYLOAD in bake and BINREF in bake, "this test reads with the build's own two patterns (they are still in build-iso.sh)")
def hits(pattern, bases, skip=()):
    out = {}
    for f in tracked(*bases):
        p = repo / f
        if p.name in skip or "homebase" in p.parts or not p.is_file(): continue
        try: text = p.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError): continue      # grep prints no match text from a binary file
        for n, line in enumerate(text.split("\n"), 1):
            for m in re.finditer(pattern, line):
                out.setdefault(m.group(0), []).append("%s:%d" % (f, n))
    return out
missing = {}
for ref, where in hits(PAYLOAD, ["bin", "quickshell", "hypr", "rofi", "scripts", "iso-builder"]).items():
    rel = ref.replace("${NYXUS_APP_DIR:-/opt/nyxus}", "/opt/nyxus")
    if rel.startswith("/opt/nyxus/") and not (repo / "opt/nyxus" / rel[len("/opt/nyxus/"):]).is_file():
        missing[rel] = where
# The one line T-0050 left, the first-boot step under LOCK: SYSTEM (04-welcome.sh:2), was T-0008's: it no longer names a payload path.
SYSTEM_LEFT = {}
ok(missing == SYSTEM_LEFT, "payload guard: no retired /opt/nyxus file is named in bin, quickshell, hypr, rofi, scripts or the "
   "first-boot steps (%s)" % (missing or "none"))
staged = {p.name for p in (repo / "bin").iterdir() if p.is_file()} | {p.name for p in (repo / "libexec").iterdir() if p.is_file()}
for d in ("usr/local/bin", "usr/local/sbin"):
    q = repo / "iso-builder/profile/airootfs" / d
    if q.is_dir(): staged |= {p.name for p in q.iterdir()}
unstaged = {r.rsplit("/", 1)[1]: w for r, w in hits(BINREF, ["iso-builder", "bin", "quickshell", "tools"], skip=("harvest.list", "harvest.exclude")).items()
            if r.rsplit("/", 1)[1] not in staged and r.rsplit("/", 1)[1] != "nyxus-security-helper"}
ok(not unstaged, "referenced-binary guard: every /usr/local/…/nyxus-* path that is spelled out is a staged program (%s)" % (unstaged or "none missing"))
ok("nyxus-tape" not in unstaged, "and nyxus-tape is not among them")

# ── 2. the Brain probe ───────────────────────────────────────────────────────────────────────────────────────────────
print("2. F-D1-03: the Brain probe keeps its behaviour")
bus = read("quickshell/Bus.qml")
m = re.search(r'readonly property string brainEngine:\s*((?:"[^"\n]*"\s*\+\s*)*"[^"\n]*")', bus)
engine = "".join(re.findall(r'"([^"]*)"', m.group(1))) if m else None
ok(engine == "/opt/nyxus/nyxus_brain.py", "the probe asks for the file it always asked for (%s)" % engine)
m = re.search(r'command: \["sh", "-c", "((?:[^"\\]|\\.)*)", "sh", bus\.brainEngine\]', bus)
ok(m is not None, "and hands that path to `test -r` as an argument")
if m:
    script = m.group(1).replace('\\"', '"')
    with tempfile.TemporaryDirectory() as t:
        there = os.path.join(t, "engine.py"); open(there, "w").close()
        blind = os.path.join(t, "blind.py"); open(blind, "w").close(); os.chmod(blind, 0)
        say = lambda p: subprocess.run(["sh", "-c", script, "sh", p], capture_output=True, text=True).stdout.strip()
        ok(say(there) == "yes" and say(os.path.join(t, "absent.py")) == "no", "the same script says yes for a file that is there and no for one that is absent")
        ok(say(blind) == "no" or os.geteuid() == 0, "and no for one that cannot be read (`test -r`, as before)")

# ── 3. dead fallbacks ────────────────────────────────────────────────────────────────────────────────────────────────
print("3. F-D5-07: no fallback to a retired file")
with tempfile.TemporaryDirectory() as t:
    uc = load("bin/nyxus-update-check", "t50_update_check", {"HOME": t, "XDG_CACHE_HOME": t + "/c", "XDG_CONFIG_HOME": t + "/k"})
    ok(not hasattr(uc, "STORE_MODULE"), "nyxus-update-check has no STORE_MODULE any more")
    started = []
    class Popen:
        def __init__(self, cmd, **kw): started.append(list(cmd))
    real_popen, uc.subprocess.Popen = uc.subprocess.Popen, Popen
    try:
        uc.STORE_WRAPPER = t + "/absent-store"; uc.open_store()
        ok(started == [], "no Store wrapper: the notification's Open does nothing, and starts nothing (%s)" % started)
        w = t + "/nyxus-store"; open(w, "w").write("#!/bin/sh\n"); os.chmod(w, 0o755)
        uc.STORE_WRAPPER = w; uc.open_store()
        ok(started == [[w, "--section", "updates"]], "with the wrapper: it opens the Store on Updates, as before (%s)" % started)
    finally:
        uc.subprocess.Popen = real_popen
    vd = load("bin/nyxus-voiced", "t50_voiced", {"HOME": t})
    which = vd.shutil.which
    try:
        vd.shutil.which = lambda exe: None
        ok(vd._screenshot_argv() == ["nyxus-screenshot"], "nyxus-voiced with no tool on PATH names the image's own screenshot command (%s)" % vd._screenshot_argv())
        vd.shutil.which = lambda exe: "/usr/bin/grim" if exe == "grim" else None
        ok(vd._screenshot_argv() == ["grim", "-"], "with only grim installed it uses grim, as before (%s)" % vd._screenshot_argv())
        vd.shutil.which = lambda exe: "/x/" + exe
        ok(vd._screenshot_argv() == ["nyxus-screenshot"], "and nyxus-screenshot comes first when it is there")
    finally:
        vd.shutil.which = which
    ok(not any(".nyxus" in " ".join(c) for c in vd.SCREENSHOT_CANDIDATES) and "nyxus_screenshot.py" not in read("bin/nyxus-voiced"),
       "no candidate is the retired ~/.nyxus script")

# ── 4. the bar's tape rows ───────────────────────────────────────────────────────────────────────────────────────────
print("4. F-D5-07: the bar's tape rows")
bar = read("quickshell/Bar.qml")
m = re.search(r'\n(\s*const tape = [^\n]*\n.*?entries\.push\(\{ label: qsTr\("Sound settings…"\)[^\n]*\n)', bar, re.S)
ok(m is not None, "the Now-playing menu's block is where it was")
cond = re.search(r"\n\s*readonly property bool tapeReported: ([^\n]+)\n", bar)
ok(cond is not None and "const tape = bar.tapeReported ? TapeState : null;" in bar,
   "the condition is a property of the bar (bound at start, so the recorder's report is read before the first right-click), and the menu asks that property")
node = shutil.which("node")
if m and cond and node:
    js = ("function qsTr(s) { return { arg: function (a) { return s.replace('%1', a); }, toString: function () { return s; }, valueOf: function () { return s; } }; }\n"
          # the bar's property is worked out from Bar.qml's own expression, for the TapeState each case hands in
          "function menu(TapeState) { var bar = { shippedPath: 'PATH=/x', tapeReported: (" + cond.group(1) + ") }; var entries = []; var title = '';\n" + m.group(1) + "\nreturn entries.map(function (e) { return e.separator ? '-' : String(e.label); }); }\n"
          "var T = { armed: false, waitingForNextTrack: false, have: '', taping: '' };\n"
          "console.log(JSON.stringify({ none: menu(undefined), fresh: menu(Object.assign({ keepsDir: '' }, T)),\n"
          "  his: menu(Object.assign({ keepsDir: '/home/u/Music/NYXUS Keeps' }, T)),\n"
          "  armed: menu(Object.assign({ keepsDir: '/k' }, T, { armed: true, taping: 'A — B' })) }));\n")
    r = subprocess.run([node, "-e", js], capture_output=True, text=True)
    try: got = json.loads(r.stdout)
    except ValueError: got = {"error": r.stderr[-400:]}
    ok(got.get("fresh") == ["Sound settings…"], "a fresh image (the recorder never wrote its state): the menu is Sound settings… alone (%s)" % got.get("fresh", got))
    ok(got.get("none") == ["Sound settings…"], "TapeState taken out altogether: the same, and nothing throws (%s)" % got.get("none"))
    ok(got.get("his") == ["Keep the songs I play", "Not keeping anything", "-", "Open my kept songs…", "Sound settings…"],
       "the owner's machine (the recorder's state names its folder): the menu is what it was (%s)" % got.get("his"))
    ok(got.get("armed") == ["Stop keeping songs", "Keeping: A — B", "-", "Open my kept songs…", "Sound settings…"], "and while it records (%s)" % got.get("armed"))
elif m:
    print("  SKIP node is not installed: the menu block was not run")
ok(len(re.findall(r"\bTapeState\b", re.sub(r"//[^\n]*", "", bar))) == 3 and "TapeState.keepsDir.length > 0" in bar, "one condition was added (two names in the property, one in the menu), and nothing else in Bar.qml reads the tape")
old_tape = subprocess.run(["git", "-C", str(repo), "show", "ed0ef79c^:bin/nyxus-tape"], capture_output=True, text=True).stdout
if old_tape:
    writes = re.findall(r'write_json\(STATE, \{.*?\}\)|json\.dumps\(\{"v": 1.*?\}\)|"v": 1, "armed": True.*?\}', old_tape, re.S)
    ok(len(writes) >= 4 and all('"dir"' in w for w in writes), "every state the recorder wrote names its folder (`dir`): %d of %d write sites in the last tracked nyxus-tape"
       % (sum('"dir"' in w for w in writes), len(writes)))
else:
    print("  SKIP the last tracked nyxus-tape (ed0ef79c^) is not in this clone's history")

# ── 5. IPC doors ─────────────────────────────────────────────────────────────────────────────────────────────────────
print("5. F-D2-01: `show` is never the only door")
lonely, dead = [], []
for f in tracked("quickshell"):
    if not f.endswith(".qml") or "/tests/" in f: continue
    text = read(f)
    code = re.sub(r"(?m)^\s*//.*$", "", re.sub(r"/\*.*?\*/", " ", text, flags=re.S))
    for h in re.finditer(r"IpcHandler\s*\{", code):
        depth, i = 1, h.end()
        while depth and i < len(code):
            depth += {"{": 1, "}": -1}.get(code[i], 0); i += 1
        body = code[h.end():i]
        if re.search(r"\bfunction show\(", body) and not re.search(r"\bfunction (?!show\b)\w+\([^)]*\)\s*:\s*\w+\s*\{[^{}]*\bshow\(", body):
            t = re.search(r'target:\s*"([^"]+)"', body); lonely.append("%s (%s)" % (f, t.group(1) if t else "?"))
for f in tracked("quickshell", "bin", "hypr", "docs/dev"):
    if "/i18n/" in f or f.endswith((".png", ".qsb", ".qm", ".jpg", ".svg", ".ttf")): continue
    try: text = read(f)
    except OSError: continue
    for n, line in enumerate(text.split("\n"), 1):
        if re.search(r"qs\s+ipc\s+call\s+[\w|-]+\s+show\b", line) and "never arrives" not in line and "calls nothing" not in line and "prints the target" not in line:
            dead.append("%s:%d" % (f, n))
ok(not lonely, "every IpcHandler that has `show` has a second name that calls it (%s)" % (lonely or "welcome, tour: open; osd: say"))
ok(not dead, "nothing gives `qs ipc call <target> show` as a way in (%s)" % (dead or "0 lines"))
osd = read("quickshell/Osd.qml")
ok(re.search(r"function say\(glyph: string, text: string\): void \{ show\(glyph, text\); \}", osd) is not None, "the OSD's second door is `say`")

# ── 6. root tools ────────────────────────────────────────────────────────────────────────────────────────────────────
print("6. F-D5-01: the five bin/ tools that run as root")
for f in ("nyxus-undo", "nyxus-autotz"):
    ok(read("bin/" + f).split("\n", 1)[0] == "#!/usr/bin/python3 -I", "bin/%s starts with #!/usr/bin/python3 -I" % f)
for f in ("nyxus-guest-create", "nyxus-install-live", "nyxus-set-grub-default-kage"):
    t = read("bin/" + f)
    ok(t.split("\n", 1)[0] == "#!/usr/bin/bash -p", "bin/%s starts with #!/usr/bin/bash -p" % f)
    pin = t.find("if _nyx_real_root; then PATH='/usr/sbin:/usr/bin:/sbin:/bin'; export PATH; fi")
    body = [l for l in t[:pin].split("\n")[1:] if l.strip() and not l.lstrip().startswith("#")]
    ok(pin > 0 and all(re.match(r"set -|_nyx_real_root\(\) \{|  \(\( EUID|  local m;|  \[\[ \"\$m\"|\}", l) for l in body),
       "and fixes PATH under real root before it runs anything (%s)" % ([l for l in body if not re.match(r"set -|_nyx_real_root|  |\}", l)] or "ok"))
    # as an ordinary user (and as root inside a user namespace, which a test box is) the caller's PATH stays
    probe = t[:pin + len("if _nyx_real_root; then PATH='/usr/sbin:/usr/bin:/sbin:/bin'; export PATH; fi")] + '\nprintf "%s" "$PATH"\n'
    r = subprocess.run(["/usr/bin/bash", "-p", "-c", probe], capture_output=True, text=True, env={"PATH": "/t50/stand-ins:/usr/bin"})
    ok(r.stdout == "/t50/stand-ins:/usr/bin", "an unprivileged run keeps its own PATH, so the tests' stand-ins still work (%r %s)" % (r.stdout, r.stderr[-120:]))
    if shutil.which("unshare"):
        r = subprocess.run(["unshare", "-r", "/usr/bin/bash", "-p", "-c", probe], capture_output=True, text=True, env={"PATH": "/t50/stand-ins:/usr/bin"})
        ok(r.stdout == "/t50/stand-ins:/usr/bin", "so does uid 0 inside a user namespace: only real root is pinned (%r)" % r.stdout)

# ── 7. the q032r box ─────────────────────────────────────────────────────────────────────────────────────────────────
print("7. F-D5-04: the q032r test's sealed box")
q = read("machines/alienware/owner-steps/q032r-security/tests/test-q032r.sh")
ok('p=$(PATH=/usr/bin:/bin command -v "$n" 2>/dev/null) || continue' in q and 'p=$(command -v "$n" 2>/dev/null)' not in q,
   "each tool of the box is looked up in /usr/bin and /bin only")
with tempfile.TemporaryDirectory() as t:
    os.symlink("/usr/bin/true", t + "/rm")      # a wrapper first on PATH, as an agent session's rm guard is
    r = subprocess.run(["/usr/bin/bash", "-c", 'p=$(PATH=/usr/bin:/bin command -v rm); printf "%s" "$p"'], capture_output=True, text=True, env={"PATH": t + ":/usr/bin"})
    ok(r.stdout in ("/usr/bin/rm", "/bin/rm"), "with a wrapper first on the caller's PATH the box still gets the system's rm (%s)" % r.stdout)

# ── 8. the crash watcher ─────────────────────────────────────────────────────────────────────────────────────────────
print("8. F-D5-08: the crash watcher's quiet roots")
with tempfile.TemporaryDirectory() as t:
    probe = ("import importlib.util, json, os, sys\n"
             "s = importlib.util.spec_from_file_location('crashd', sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)\n"
             "H = os.path.expanduser('~'); U = os.getuid()\n"
             "P = lambda **k: m._is_agent_test({('COREDUMP_' + a.upper()): v for a, v in k.items()})\n"
             "print(json.dumps({\n"
             " 'worktree_cmdline': P(cmdline='cage -- qs -p ' + H + '/.nyxus/worktrees/fable-t0042/quickshell/zz.qml', cwd='/'),\n"
             " 'worktree_cwd': P(cmdline='/usr/bin/cage -- qs', cwd=H + '/.nyxus/worktrees/fable-t0050', exe='/usr/bin/cage'),\n"
             " 'scratch_cwd': P(cmdline='Hyprland', cwd='/tmp/claude-%d/s/123/scratchpad/run' % U, exe='/usr/bin/Hyprland'),\n"
             " 'scratch_bytes': P(cmdline=list(('qs -p /tmp/claude-%d/x/shell.qml' % U).encode()), cwd='/'),\n"
             " 'agent_state': P(cmdline='qs', cwd=H + '/.nyxus/agent-state/scratch/x'),\n"
             " 'sealed_box': P(cmdline='/usr/bin/quickshell', cwd=H, container_cmdline='bwrap --unshare-net --unshare-pid --unshare-uts -- qs'),\n"
             " 'his_shell': P(cmdline='/usr/bin/qs -p ' + H + '/.config/quickshell', cwd=H, exe='/usr/bin/quickshell'),\n"
             " 'his_app': P(cmdline='/usr/bin/chromium', cwd=H + '/Downloads', exe='/usr/lib/chromium/chromium'),\n"
             " 'other_tmp': P(cmdline='/tmp/claude-desktop/app', cwd='/tmp/claude', exe='/tmp/claudette/x'),\n"
             " 'other_uid': P(cmdline='qs', cwd='/tmp/claude-%d/s/1' % (U + 1)),\n"
             " 'flatpak': P(cmdline='app', cwd=H, container_cmdline='bwrap --unshare-pid --args 41 app') }))\n")
    r = subprocess.run([sys.executable, "-I", "-B", "-c", probe, str(repo / "opt/nyxus/nyxus_crashd.py")], capture_output=True, text=True,
                       env={"HOME": t, "PATH": os.environ.get("PATH", "/usr/bin"), "XDG_CACHE_HOME": t + "/cache"})
    try: got = json.loads(r.stdout.strip().split("\n")[-1])
    except (ValueError, IndexError): got = {"error": (r.stdout + r.stderr)[-500:]}
    quiet = ["worktree_cmdline", "worktree_cwd", "scratch_cwd", "scratch_bytes", "agent_state", "sealed_box"]
    loud = ["his_shell", "his_app", "other_tmp", "other_uid", "flatpak"]
    ok(all(got.get(k) is True for k in quiet), "quiet (no notice on the owner's screen): a ticket worktree, a session scratch folder, agent-state, the sealed box (%s)"
       % ({k: got.get(k) for k in quiet if got.get(k) is not True} or got.get("error") or "all 6"))
    ok(all(got.get(k) is False for k in loud), "still a notice: the owner's shell, his apps, another folder under /tmp, another user's session, a Flatpak app (%s)"
       % ({k: got.get(k) for k in loud if got.get(k) is not False} or "all 5"))

# ── 9. exec bits ─────────────────────────────────────────────────────────────────────────────────────────────────────
print("9. F-D1-09: no data file is executable")
DATA = (".qml", ".qsb", ".frag", ".vert", ".png", ".jpg", ".jpeg", ".webp", ".svg", ".js", ".qm", ".po", ".pot", ".tsv", ".conf", ".json", ".cpp", ".ttf", ".otf", ".md", ".txt")
modes = subprocess.run(["git", "-C", str(repo), "ls-files", "-s", "--", "quickshell"], capture_output=True, text=True, check=True).stdout.split("\n")
execs = sorted(l.split("\t", 1)[1] for l in modes if l.startswith("100755"))
data_exec = [f for f in execs if f.endswith(DATA)]
# Rule 0: a Lock*.qml file is not touched, not even its mode, without the owner's word. He gave it for the mode alone
# (board message 782, relayed by Head, 2026-12-19), but the builder session's own permission check refused the command and
# it was not done another way. So these eight may still carry the bit: they are data all the same, the composer below
# does not carry the bit over, and this part passes with the bit on them or off. Nothing else may have it.
RULE0_WAITING = ["quickshell/Lock.qml", "quickshell/LockEarth.qml", "quickshell/LockGround.qml", "quickshell/LockMedia.qml",
                 "quickshell/LockMoon.qml", "quickshell/LockNotes.qml", "quickshell/LockOcular.qml", "quickshell/LockWeather.qml"]
ok(set(data_exec) <= set(RULE0_WAITING), "no tracked QML, shader, picture or catalog file under quickshell/ is executable, except the Lock*.qml files whose mode change waits for the owner (%s)"
   % ("%d others: %s" % (len(set(data_exec) - set(RULE0_WAITING)), sorted(set(data_exec) - set(RULE0_WAITING))[:6]) if not set(data_exec) <= set(RULE0_WAITING) else "%d Lock files still carry it" % len(data_exec)))
noshebang = [f for f in execs if f not in data_exec and open(repo / f, "rb").read(2) != b"#!"]
ok(not noshebang, "every file that keeps the bit is a script with a first line that says what runs it (%s)" % (noshebang or "%d scripts" % (len(execs) - len(data_exec))))
with tempfile.TemporaryDirectory() as t:
    r = subprocess.run(["bash", str(repo / "scripts/install-greeter.sh"), "--install"], capture_output=True, text=True,
                       env={"PATH": os.environ.get("PATH", "/usr/bin"), "HOME": t, "NYXUS_GREETER_DEST": t + "/g"})
    out = pathlib.Path(t) / "g"
    files = [p for p in out.rglob("*") if p.is_file()] if out.is_dir() else []
    ok(r.returncode == 0 and len(files) > 300, "the login-screen tree composes (rc %d, %d files)%s" % (r.returncode, len(files), "" if r.returncode == 0 else "\n" + (r.stdout + r.stderr)[-600:]))
    ex = sorted(str(p.relative_to(out)) for p in files if p.stat().st_mode & 0o111)
    prof = re.findall(r'\["/usr/share/nyxus-greeter/([^"]+)"\]="0:0:755"', read("iso-builder/profile/profiledef.sh"))
    ok(ex == sorted(prof) == ["nyxus-beat-tap.sh"], "its only executable file is the one the image profile names: composed %s, profile %s" % (ex[:8] + (["…"] if len(ex) > 8 else []), prof))
    ok(all((p.stat().st_mode & 0o777) in (0o644, 0o755) for p in files) and all((p.stat().st_mode & 0o777) == 0o755 for p in out.rglob("*") if p.is_dir()),
       "every other file is 0644 and every folder 0755 (the login account can read all of it)")
    lockbit = [p.name for p in files if p.name.startswith("Lock") and p.stat().st_mode & 0o111]
    ok(not lockbit, "the Lock*.qml copies in it have no exec bit either, whatever the source carries (%s)" % (lockbit or "none"))

# ── 10. check-all.sh ─────────────────────────────────────────────────────────────────────────────────────────────────
print("10. F-D6-05: every linter is gated or listed")
ca = read("scripts/check-all.sh")
gated = " ".join(re.findall(r'^GATED="(?:\$GATED )?([^"]*)"', ca, re.M)).split()
needs = (re.search(r'^NEEDS_IMAGE="([^"]*)"', ca, re.M) or [None, ""])[1].split()
known = re.findall(r"^\s*\[([\w-]+)\]=\"[^\"]+\"", ca[ca.find("declare -A KNOWN_FAIL"):ca.find("runlint()")], re.M) if "declare -A KNOWN_FAIL" in ca else []
linters = sorted(p.name.rsplit(".", 1)[0] for p in (repo / "scripts").glob("check-*") if p.suffix in (".py", ".sh") and p.name != "check-all.sh")
nowhere = [l for l in linters if l not in gated + needs + known]
twice = [l for l in linters if (l in gated) + (l in needs) + (l in known) > 1]
ok(not nowhere and not twice, "each of the %d linters in scripts/ is in exactly one list (%s)" % (len(linters), {"in none": nowhere, "in two": twice} if nowhere or twice else "%d gated, %d need the image, %d known-failing" % (len(gated), len(needs), len(known))))
ok(all(x in gated for x in ("check-part6-features", "check-sysmon-app", "check-theme-switch", "check-assets")), "the three that were green and ungated are gated, and so is the asset gate (MSG #719, item 5)")
ok("is in neither GATED, NEEDS_IMAGE nor KNOWN_FAIL" in ca and "now PASSES: move it from KNOWN_FAIL to GATED" in ca and "(not gated, fails on baseline)" not in ca,
   "a linter in no list fails the run, and a listed one that turns green fails it too")
# the rule, run: the step-3 loop on a scratch tree with one linter of each kind
m = re.search(r'\necho "== 3\. linters"\n(.*?)\necho "== 4\.', ca, re.S)
if m:
    with tempfile.TemporaryDirectory() as t:
        s = pathlib.Path(t) / "scripts"; s.mkdir()
        def tree(extra):
            for p in s.iterdir(): p.unlink()
            for name in gated: (s / (name + ".py")).write_text("print('fine')\n")
            for name in needs: (s / (name + ".py")).write_text("import sys; sys.exit(2)\n")
            for name in known: (s / (name + ".sh")).write_text("exit 1\n")
            for name, text in extra.items(): (s / name).write_text(text)
        def loop():
            script = 'cd "$1"; TMP="$1/tmp"; mkdir -p "$TMP"; FAIL=0; fail(){ echo "FAIL  $*"; FAIL=$((FAIL+1)); }\n' + m.group(1) + '\nexit $FAIL\n'
            r = subprocess.run(["/usr/bin/bash", "-c", script, "t50", t], capture_output=True, text=True, env={"PATH": os.environ.get("PATH", "/usr/bin")})
            return r.returncode, r.stdout + r.stderr
        tree({}); rc, out = loop()
        ok(rc == 0 and out.count("(known-failing, listed:") == len(known) and out.count("(needs the staged image") == len(needs), "run on a scratch tree: all lists as they are = green (rc %d)%s" % (rc, "" if rc == 0 else "\n" + out[-400:]))
        tree({"check-new-thing.py": "print('hello')\n"}); rc, out = loop()
        ok(rc == 1 and "check-new-thing.py is in neither" in out, "a new linter nobody listed = red (rc %d)" % rc)
        tree({"check-new-gate.sh": "exit 0\n"}); rc, out = loop()
        ok(rc == 1 and "check-new-gate.sh is in neither" in out, "a new shell gate nobody listed = red too (rc %d)" % rc)
        tree({"check-assets.py": "import sys; print('204 not covered'); sys.exit(1)\n"}); rc, out = loop()
        ok(rc == 1 and "scripts/check-assets.py: 204 not covered" in out, "the asset gate red = red, with its last line (rc %d)" % rc)
        if known:
            tree({known[0] + ".sh": "exit 0\n"}); rc, out = loop()
            ok(rc == 1 and "now PASSES" in out, "a known-failing gate that turns green = red until it is moved to GATED (rc %d)" % rc)
else:
    ok(False, "step 3 of scripts/check-all.sh was not found")

# ── 11. the phone helper ─────────────────────────────────────────────────────────────────────────────────────────────
print("11. F-D3-14: the phone helper's status says whether there is an organizer")
with tempfile.TemporaryDirectory() as t:
    shutil.copy2(repo / "bin/nyxus-phone-usb", t + "/nyxus-phone-usb")        # a copy: "beside itself" is then an empty folder
    env = {"PATH": "/nonexistent", "HOME": t, "NYXUS_PHONE_RUN": t + "/run", "NYXUS_PHONE_STATE": t + "/state"}
    def status(**more):
        e = dict(env); e.update(more)
        r = subprocess.run([sys.executable, "-B", t + "/nyxus-phone-usb", "status"], capture_output=True, text=True, env=e)
        try: return json.loads(r.stdout)
        except ValueError: return {"error": (r.stdout + r.stderr)[-300:]}
    a = status()
    ok(a.get("ok") is True and a.get("organizer") is False, "no organizer anywhere (a fresh image): organizer = false (%s)" % (a.get("organizer", a)))
    open(t + "/phone-organize.py", "w").write("# stand-in\n")
    b = status()
    ok(b.get("organizer") is True, "an organizer beside the helper: organizer = true (%s)" % b.get("organizer", b))
    os.unlink(t + "/phone-organize.py"); open(t + "/elsewhere.py", "w").write("# stand-in\n")
    c = status(NYXUS_PHONE_ORGANIZER=t + "/elsewhere.py")
    ok(c.get("organizer") is True, "one named by NYXUS_PHONE_ORGANIZER: true (%s)" % c.get("organizer", c))
    pub = json.loads(open(t + "/run/status.json").read())
    ok(pub.get("organizer") is True, "and the file the shell reads carries the same field")

# ── 12. the q032r pins ───────────────────────────────────────────────────────────────────────────────────────────────
print("12. the q032r owner step still knows its build source")
pins = {}
for line in read("machines/alienware/owner-steps/q032r-security/files/pins.txt").split("\n"):
    c = line.split()
    if len(c) == 5 and c[0] == "rootcopies": pins[c[4]] = (c[2].split(","), c[3])
wrong = {}
for src, (old, new) in sorted(pins.items()):
    p = repo / src
    if p.is_file() and hashlib.sha256(p.read_bytes()).hexdigest() != new: wrong[src] = new[:12]
ok(not wrong, "every rootcopies row's `new` sha256 is the build-source file as it is in this tree (%s)" % (wrong or "%d rows" % len(pins)))
for src in ("bin/nyxus-autotz", "bin/nyxus-install-live", "bin/nyxus-set-grub-default-kage", "bin/nyxus-update-check"):
    was = subprocess.run(["git", "-C", str(repo), "show", "f06c273a:" + src], capture_output=True)
    if was.returncode == 0 and src in pins:
        ok(hashlib.sha256(was.stdout).hexdigest() in pins[src][0], "%s: the version before this ticket is a known-old one, so a machine that has it is still recognised" % src)

print("\ntest_t0050_static: %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
