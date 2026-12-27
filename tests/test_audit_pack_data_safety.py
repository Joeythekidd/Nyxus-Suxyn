#!/usr/bin/env python3
"""T-0090: six audit findings where Nyxus could lose somebody's files, mail, notes or settings.

  A1   Empty Trash (and list, restore, delete for good, trash) never goes through a link: a stick whose .Trash-<uid>,
       files or info is a link to the home folder, belongs to someone else, is open to others or lies on another drive
       is left alone and named. The real files-io.py, on a stand-in stick, and in a box (bwrap) with real mounts.
  D5   wallpaper.conf is read as text and never run; a picture whose path could run something is refused.
  A9   Delete in Mail is decided for each account; the question names the accounts; mail-io.py removes nothing for good
       without --forever. The real backend on two stand-in mail servers, and the real Mail.qml.
  A10  a damaged settings.json is copied, never written over, until the person chooses. The real SettingsStore.
  A11  Reader never forgets a book with a bookmark, highlight or note; reader.json is locked, synced and never written
       over when it is damaged. The real reader-io.py.
  F7   a note of more than 200 KiB prints; a helper that can not start says so. The real PrintSheet and print-io.py.

Everything runs in throwaway homes on sealed PATHs (stand-ins for lp, notify-send, awww, gio ...), without a session or
system bus. No test reads this machine's mount table: every files-io.py run gets a stand-in, so a real drive's Trash is
never opened. On the code before this change every part but the lint fails (97 of 145 checks).

Run: python3 -I -B tests/test_audit_pack_data_safety.py     (exit 0 = PASS; under a minute)
     NYX_ONLY=A1,D5 ... runs some parts only
"""
import concurrent.futures, contextlib, json, os, pathlib, re, shutil, socket, stat, subprocess, sys, tempfile, threading, time, traceback

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
UID = os.getuid()
PNG = b"\x89PNG\r\n\x1a\n" + b"\0" * 32


def real(tool):
    """The real program: under scripts/run-tests.sh the first one on PATH can be a stand-in that prints TRIPWIRE."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin", "/usr/local/bin"]:
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


class Part:
    """The results of one part, printed together when it is done."""
    def __init__(self, name, title):
        self.name, self.title, self.rows, self.bad = name, title, [], 0

    def ok(self, cond, msg, extra=""):
        self.rows.append(("  ok   " if cond else "FAIL ") + msg + ("" if cond else "   <- " + str(extra)[:900]))
        self.bad += not cond
        return bool(cond)

    def skip(self, msg):
        self.rows.append("  skip " + msg)


@contextlib.contextmanager
def room(name):
    """A throwaway folder with a home, a runtime folder and a sealed PATH."""
    w = pathlib.Path(tempfile.mkdtemp(prefix="t90-%s-" % name))
    try:
        (w / "h/.config/nyxus").mkdir(parents=True)
        (w / "r").mkdir(mode=0o700)
        (w / "bin").mkdir()
        (w / "calls").write_text("")
        yield w
    finally:
        for d, _dirs, _files in os.walk(w):
            if not os.path.islink(d):
                os.chmod(d, 0o700)
        for _ in range(20):                        # something a script left running may still write its last line
            shutil.rmtree(w, ignore_errors=True)
            if not w.exists():
                break
            time.sleep(0.1)


def stub(w, name, body="exit 0"):
    """A stand-in program: logs its call (one line, arguments quoted), then runs `body`."""
    p = w / "bin" / name
    if p.is_symlink() or p.exists():
        p.unlink()
    p.write_text('#!/bin/bash\n{ printf \'%%s\' "%s"; printf \' %%q\' "$@"; echo; } >> "%s"\n%s\n' % (name, w / "calls", body))
    p.chmod(0o755)


def link(w, *tools):
    for t in tools:
        p = real(t)
        if p and not (w / "bin" / t).exists():
            (w / "bin" / t).symlink_to(p)


def calls(w, name=""):
    return [ln for ln in (w / "calls").read_text(errors="replace").splitlines() if ln.split(" ")[0] == name or not name]


def soon(w, name, n=1, secs=4):
    """The calls of a program that is started in the background, as soon as there are n."""
    end = time.monotonic() + secs
    while len(calls(w, name)) < n and time.monotonic() < end:
        time.sleep(0.05)
    return calls(w, name)


def env(w, **more):
    e = {"HOME": str(w / "h"), "PATH": str(w / "bin"), "LANG": "C.UTF-8", "XDG_RUNTIME_DIR": str(w / "r"), "PYTHONDONTWRITEBYTECODE": "1",
         "TMPDIR": str(w), "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus",
         "NYXUS_FILES_MOUNTS": str(w / "mounts")}
    e.update({k: str(v) for k, v in more.items()})
    return e


def last_json(text):
    for ln in reversed(text.strip().splitlines()):
        with contextlib.suppress(ValueError):
            return json.loads(ln)
    return {}


def tree(p):
    """What a folder holds, links as links: {path: contents}."""
    out = {}
    for d, dirs, files in os.walk(p):
        for n in dirs + files:
            q = os.path.join(d, n)
            out[os.path.relpath(q, p)] = os.readlink(q) if os.path.islink(q) else "dir" if os.path.isdir(q) else open(q, "rb").read()
    return out


def put(p, text="x"):
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text)
    return p


# ══ A1: the Trash ═══════════════════════════════════════════════════════════════════════════════════════════════════
# files-io.py as it is, with the list of drives (it only takes /run/media, /media and /mnt) and, for "somebody else's",
# the user number put in from outside.
FILES_RUN = """
import importlib.util, json, os, sys
io, tops, uid, evil = sys.argv[1], json.loads(sys.argv[2]), int(sys.argv[3]), json.loads(sys.argv[4])
s = importlib.util.spec_from_file_location("files_io", io); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
m._mount_tops = lambda: tops
if uid >= 0: os.getuid = lambda: uid
if evil:                       # somebody swaps a folder for a link between the look at it and the way into it
    real_open, folder, target = os.open, evil[0], evil[1]
    def swapped(name, *a, **k):
        if os.path.basename(str(name)) == os.path.basename(folder) and not os.path.islink(folder):
            os.rename(folder, folder + ".was"); os.symlink(target, folder)
        return real_open(name, *a, **k)
    os.open = swapped
sys.argv = [io] + sys.argv[5:]
m.main()
"""


def files_io(w, tops, *args, uid=-1, evil=None, fs="ext4"):
    (w / "mounts").write_text("".join("/dev/sdz1 %s %s rw 0 0\n" % (t, fs) for t in tops))
    r = subprocess.run([sys.executable, "-B", "-c", FILES_RUN, str(QS / "files-io.py"), json.dumps([str(t) for t in tops]), str(uid),
                        json.dumps([str(x) for x in evil] if evil else []), *map(str, args)],
                       env=env(w, XDG_DATA_HOME=w / "h/.local/share"), cwd=w, capture_output=True, text=True, timeout=60)
    return dict(last_json(r.stdout), _err=r.stderr[-600:])


def a_stick(w, name="STICK", uid=UID):
    """A stick with a normal Trash: one thrown-away file, one folder with a link to the victim's folder in it."""
    top = w / "media" / name
    t = top / (".Trash-%d" % uid)
    for d in (t / "files", t / "info"):
        d.mkdir(parents=True)
    for d in (t, t / "files", t / "info"):
        d.chmod(0o700)
    put(t / "files/old.txt", "thrown away")
    put(t / "info/old.txt.trashinfo", "[Trash Info]\nPath=papers/old.txt\nDeletionDate=2026-12-01T10:00:00\n")
    return top, t


def a_victim(w):
    """Stands in for the home folder: it even has a files/ and an info/ of its own."""
    v = w / "victim"
    for n in ("Documents/thesis.txt", "files/letter.txt", "info/letter.txt.trashinfo", ".ssh/key"):
        put(v / n, "irreplaceable " + n)
    return v


def part_a1(P):
    def trap(label, build, uid=-1, fs="ext4", home=False):
        """A Trash that is a trap: nothing in the victim may go, nothing behind the trap may be listed, and it is said."""
        with room("a1") as w:
            stub(w, "gio")
            v = a_victim(w)
            top, t = a_stick(w)
            build(w, top, t, v)
            before = tree(v)
            seen = files_io(w, [top], "list", "trash:///", uid=uid, fs=fs)
            r = files_io(w, [top], "emptytrash", uid=uid, fs=fs)
            lost = sorted(set(before) - set(tree(v)))
            P.ok(tree(v) == before and before, "Empty Trash, %s: nothing behind it is touched" % label, "GONE: %s" % lost)
            P.ok(not [e for e in seen.get("entries", []) if e["name"] in before or "letter" in e["name"]], "   and nothing behind it is listed", seen)
            P.ok(r.get("ok") is False and ("The Trash was left alone" if home else "The Trash on “STICK” was left alone") in r.get("error", ""),
                 "   and the answer says which Trash was left alone (%s)" % r.get("error"), r)

    def to_link(p, target):
        shutil.rmtree(p)
        p.symlink_to(target)

    trap("the stick's .Trash-<uid> is a link to the home folder", lambda w, top, t, v: to_link(t, v))
    trap("its files is a link to the home folder", lambda w, top, t, v: to_link(t / "files", v))
    trap("its files is a link that climbs out (../..)", lambda w, top, t, v: to_link(t / "files", "../../../victim/Documents"))
    trap("its info is a link to the home folder", lambda w, top, t, v: to_link(t / "info", v))
    trap("others may write to files", lambda w, top, t, v: (shutil.rmtree(t / "files"), shutil.copytree(v / "Documents", t / "files"), (t / "files").chmod(0o777)))
    with room("a1") as w:                          # the same three, asking for the thrown-away file itself
        for label, prep, uid, fs, gone in (
                ("a Trash its group may write to is left as it is", lambda t: t.chmod(0o770), -1, "ext4", False),
                ("a Trash anybody may write to is left as it is", lambda t: (t / "files").chmod(0o777), -1, "ext4", False),
                ("somebody else's Trash is left as it is", lambda t: None, UID + 1, "ext4", False),
                ("on a disk that keeps no permissions (NTFS shows 0777 for every folder) it is emptied as before", lambda t: [d.chmod(0o777) for d in (t, t / "files", t / "info")], -1, "fuseblk", True)):
            top, t = a_stick(w, "S%d" % len(os.listdir(w)) if (w / "media").exists() else "S0", UID + 1 if uid >= 0 else UID)
            prep(t)
            r = files_io(w, [top], "emptytrash", uid=uid, fs=fs)
            P.ok((t / "files/old.txt").exists() is not gone and r.get("ok") is gone, label, r)
            shutil.rmtree(top)
    trap("files in the home Trash is a link to the home folder", home=True, build=lambda w, top, t, v: (
        shutil.rmtree(t), (w / "h/.local/share/Trash/info").mkdir(parents=True), (w / "h/.local/share/Trash/files").symlink_to(v)))

    with room("a1") as w:                          # $top/.Trash/<uid>, the shared form
        v = a_victim(w)
        top, t = a_stick(w)
        shutil.rmtree(t)
        (top / ".Trash").mkdir()
        (top / ".Trash").chmod(0o1777)
        (top / ".Trash" / str(UID)).symlink_to(v)
        before = tree(v)
        files_io(w, [top], "emptytrash")
        P.ok(tree(v) == before, "the shared form .Trash/<uid> as a link: nothing behind it is touched", sorted(set(before) - set(tree(v))))

    with room("a1") as w:                          # a normal Trash still does everything
        stub(w, "gio")
        v = a_victim(w)
        before = tree(v)
        top, t = a_stick(w)
        put(t / "files/box/deep/er/note.txt")
        (t / "files/box/deep/way-out").symlink_to(v)
        (t / "files/way-out").symlink_to(v / "Documents")
        put(t / "directorysizes", "")
        put(w / "h/doc.txt", "from home")
        P.ok(files_io(w, [top], "trash", w / "h/doc.txt").get("ok"), "a file from home goes to the home Trash")
        ls = files_io(w, [top], "list", "trash:///").get("entries", [])
        P.ok(sorted(e["name"] for e in ls) == ["box", "doc.txt", "old.txt", "way-out"], "the Trash lists the home's and the stick's", ls)
        put(t / "files/back.txt", "back")
        put(t / "info/back.txt.trashinfo", "[Trash Info]\nPath=papers/back.txt\nDeletionDate=2026-12-01T10:00:00\n")
        r = files_io(w, [top], "restore", t / "files/back.txt")
        P.ok(r.get("ok") and (top / "papers/back.txt").read_text() == "back" and not (t / "info/back.txt.trashinfo").exists(), "Restore puts a file back on the stick", r)
        put(t / "files/bye.txt")
        put(t / "info/bye.txt.trashinfo", "[Trash Info]\nPath=bye.txt\n")
        r = files_io(w, [top], "delperm", t / "files/bye.txt")
        P.ok(r.get("ok") and not (t / "files/bye.txt").exists() and not (t / "info/bye.txt.trashinfo").exists(), "Delete for good in the Trash takes the file and its note", r)
        r = files_io(w, [top], "emptytrash")
        P.ok(r.get("ok") and r.get("count") == 4 and not os.listdir(t / "files") and not os.listdir(t / "info") and not (t / "directorysizes").exists(), "Empty Trash empties both", r)
        P.ok(tree(v) == before, "   links inside the Trash go as links: what they point to stays", sorted(set(before) - set(tree(v))))

    with room("a1") as w:                          # a race, and a path that was right a moment ago
        v = a_victim(w)
        before = tree(v)
        top, t = a_stick(w)
        put(t / "files/box/letter.txt")
        r = files_io(w, [top], "emptytrash", evil=(t / "files/box", v))
        P.ok(tree(v) == before and (t / "files/box").is_symlink(), "a folder in the Trash swapped for a link while it is being emptied: not followed", r)
        top2, t2 = a_stick(w, "TWO")
        shutil.rmtree(t2 / "files")
        (t2 / "files").symlink_to(v)
        r = files_io(w, [top2], "delperm", t2 / "files/Documents")
        P.ok(tree(v) == before and "left alone" in r.get("error", ""), "Delete for good on a Trash path that now leads home is refused", r)
        r = files_io(w, [top2], "restore", t2 / "files/Documents")
        P.ok(tree(v) == before and r.get("ok") is False, "   and so is Restore", r)

    with room("a1") as w:                          # the home Trash is made private, whatever the umask
        put(w / "h/a.txt")
        old = os.umask(0)
        try:
            r = files_io(w, [], "trash", w / "h/a.txt")
        finally:
            os.umask(old)
        T = w / "h/.local/share/Trash"
        modes = [stat.S_IMODE(p.stat().st_mode) for p in (T, T / "files", T / "info")]
        P.ok(r.get("ok") and modes == [0o700] * 3, "the home Trash is made 0700 at every level under umask 0", (r, [oct(m) for m in modes]))
        T.chmod(0o777)
        r = files_io(w, [], "emptytrash")
        P.ok(r.get("ok") and r.get("count") == 1 and not stat.S_IMODE(T.stat().st_mode) & 0o022, "   one that is open to others is closed to them, not hidden from its owner", r)
        shutil.move(T, w / "bigger-disk")
        T.symlink_to(w / "bigger-disk")
        put(w / "h/b.txt")
        r = files_io(w, [], "trash", w / "h/b.txt")
        P.ok(r.get("ok") and (w / "bigger-disk/files/b.txt").exists() and files_io(w, [], "emptytrash").get("count") == 1, "a home Trash its owner keeps elsewhere through a link still works", r)

    bwrap = real("bwrap")                          # real mounts: another drive, and a second mount of the same one
    probe = bwrap and subprocess.run([bwrap, "--dev-bind", "/", "/", "--tmpfs", "/mnt", "--", "true"], capture_output=True, text=True)
    if not probe or probe.returncode:
        P.ok(os.environ.get("NYX_NO_BOX") == "1", "bwrap can not make a box here, so the mounts were not tried (NYX_NO_BOX=1 accepts that)", probe and probe.stderr)
        return
    for label, what in (("a second mount of the home folder inside a thrown-away folder", "files/box/mnt"), ("the home folder mounted on files itself", "files")):
        with room("a1") as w:
            v = a_victim(w)
            before = tree(v)
            top, t = a_stick(w)
            (t / "files/box/mnt").mkdir(parents=True)
            put(t / "files/box/x.txt")
            (w / "mounts").write_text("/dev/sdz1 /mnt/STICK ext4 rw 0 0\n")       # never this machine's own table
            r = subprocess.run([bwrap, "--dev-bind", "/", "/", "--tmpfs", "/mnt", "--dir", "/mnt/STICK", "--bind", str(top), "/mnt/STICK",
                                "--bind", str(v), "/mnt/STICK/.Trash-%d/%s" % (UID, what), "--", sys.executable, "-B", str(QS / "files-io.py"), "emptytrash"],
                               env=env(w, XDG_DATA_HOME=w / "h/.local/share"), capture_output=True, text=True, timeout=60)
            j = last_json(r.stdout)
            P.ok(tree(v) == before and j.get("ok") is False and "drive" in j.get("error", ""), "%s: untouched, and said (%s)" % (label, j.get("error")),
                 (sorted(set(before) - set(tree(v))), j, r.stderr[-300:]))


# ══ D5: wallpaper.conf ══════════════════════════════════════════════════════════════════════════════════════════════
def part_d5(P):
    names = {"$(…)": "$(touch PWNED).png", "backticks": "`touch PWNED`.png", "a double quote": 'a"; touch PWNED; ".png',
             "a backslash": "a\\nb.png", "a line break": "a\ntouch PWNED\n.png", "an apostrophe": "it's.png", "$HOME": "$HOME.png"}
    scripts = ("nyxus-set-wallpaper", "nyxus-wallpaper-autostart", "nyxus-accent-from-wallpaper")
    for s in scripts:
        r = subprocess.run(["bash", "-n", str(REPO / "bin" / s)], capture_output=True, text=True)
        P.ok(r.returncode == 0, "bash -n bin/%s" % s, r.stderr)

    def desk(w):
        link(w, "bash", "sh", "env", "grep", "sed", "cut", "tr", "head", "tail", "cat", "basename", "dirname", "mkdir", "find", "sleep", "seq",
             "awk", "mktemp", "mv", "rm", "touch", "id", "nohup", "jq", "chmod")
        for t in ("awww", "awww-daemon", "hyprctl", "swaybg", "notify-send", "nyxus-gen-backdrop", "nyxus-apply-accent"):
            stub(w, t)
        for t in ("pgrep", "pkill"):
            stub(w, t, "exit 1")
        stub(w, "nyxus-palette-extract", "echo '{}'")
        (w / "run").mkdir()
        (w / "h/.config/hypr/walls").mkdir(parents=True)
        (w / "h/.config/hypr/walls/good.png").write_bytes(PNG)
        put(w / "h/.config/nyxus/settings.json", json.dumps({"sky_mode": "wallpaper"}))
        return w / "h/.config/nyxus/wallpaper.conf"

    def sh(w, script, *args, **more):
        return subprocess.run(["bash", str(REPO / "bin" / script), *map(str, args)], env=env(w, **more), cwd=w / "run", capture_output=True, text=True, timeout=60)

    def ran(w):
        return [str(p.relative_to(w)) for p in w.rglob("PWNED*")]

    with room("d5") as w:
        conf = desk(w)
        good = w / "pics" / "Côte d azur (2) & more; ok.png"
        good.parent.mkdir()
        good.write_bytes(PNG)
        conf.write_text('WALLPAPER="x"\nWALLPAPER_PATH="/x.png"\nLIVE="1"\n# a note\n')
        r = sh(w, "nyxus-set-wallpaper", good)
        P.ok(r.returncode == 0 and 'WALLPAPER_PATH="%s"\n' % good in conf.read_text() and conf.read_text().endswith('LIVE="1"\n# a note\n') and calls(w, "awww"),
             "a normal name (spaces, é, &, ; and brackets) is set and remembered, other lines are kept", (r.returncode, r.stderr, conf.read_text()))
        was = conf.read_text()
        for label, n in names.items():
            f = w / "pics" / n
            f.write_bytes(PNG)
            (w / "calls").write_text("")
            r = sh(w, "nyxus-set-wallpaper", f)
            told = soon(w, "notify-send")
            sh(w, "nyxus-set-wallpaper", f)
            again = len(soon(w, "notify-send", 2, 0.3))
            P.ok(r.returncode not in (0, None) and conf.read_text() == was and not calls(w, "awww") and "was not changed" in r.stderr and not ran(w),
                 "a picture with %s in its name is refused: nothing is written, painted or run" % label, (r.returncode, r.stderr, conf.read_text(), ran(w)))
            P.ok(len(told) == 1 and again == 1, "   and it is said on the screen, once", (told, again))
        r = sh(w, "nyxus-set-wallpaper", w / "pics" / names["an apostrophe"], "--no-persist")
        P.ok(r.returncode == 0 and conf.read_text() == was and calls(w, "awww"), "--no-persist may still paint such a file (it writes nothing)", r.stderr)

    for label, n in list(names.items()) + [("a planted line", "x.png")]:      # a file the OLD setter already wrote
        with room("d5") as w:
            conf = desk(w)
            f = w / "pics" / n
            f.parent.mkdir()
            f.write_bytes(PNG)
            conf.write_text('WALLPAPER="%s"\nWALLPAPER_PATH="%s"\n' % ("good" if n != "x.png" else "x", f) + ("touch PWNED2\n" if n == "x.png" else ""))
            stub(w, "nyxus-set-wallpaper")
            r = sh(w, "nyxus-wallpaper-autostart")
            got = calls(w, "nyxus-set-wallpaper")
            r2 = sh(w, "nyxus-accent-from-wallpaper", NYXUS_ALLOW_WALLPAPER_ACCENT="1")
            pal = calls(w, "nyxus-palette-extract")
            P.ok(not ran(w), "login with %s in wallpaper.conf already: nothing is run, by the login script or the accent script" % label, (ran(w), r.stderr, r2.stderr))
            if n == names["an apostrophe"]:
                P.ok(len(got) == 1 and "it\\'s.png --no-persist" in got[0], "   a picture chosen before with an apostrophe is still painted, and not written again", got)
            elif n == "x.png":
                P.ok(len(got) == 1 and got[0].endswith("/pics/x.png"), "   and the picture is the one that was chosen", got)
            else:
                P.ok(len(got) == 1 and got[0].endswith("/hypr/walls/good.png") and len(pal) == 1 and pal[0].endswith("/hypr/walls/good.png"),
                     "   and the picture is found by its short name instead", (got, pal, r.stderr, r2.stderr))
    left = [p.name for p in (REPO / "bin").iterdir() if p.is_file() and re.search(
        r"(?m)^[^#\n]*(?:\bsource|(?:^|[;&|\s])\.)\s+[\"']?\S*(?:wallpaper\.conf|WCONF)", p.read_text(encoding="utf-8", errors="replace"))]
    code = "".join(re.sub(r"(?m)^\s*#.*$", "", (REPO / "bin" / s).read_text(encoding="utf-8")) for s in scripts)
    P.ok(not left and not re.search(r"\bsource\b|\beval\b", code), "no script in bin/ sources wallpaper.conf, and these three use neither source nor eval", left)


# ══ A9: Mail ════════════════════════════════════════════════════════════════════════════════════════════════════════
def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def part_a9(P):
    """The backend on two mail servers: one with a Trash, one without."""
    with room("a9") as w:
        link(w, "python3")
        srv, ports = [], []
        try:
            for i, user in enumerate(("work@example.org", "club@example.org")):
                store = w / ("srv%d" % i)
                store.mkdir()
                ports.append((free_port(), free_port()))
                cmd = [sys.executable, "-B", str(QS / "tests/fake_mail.py"), "--store", str(store), "--imap", str(ports[i][0]), "--smtp", str(ports[i][1]),
                       "--user", user]
                if i:                              # the second server: the first one's seed, without its Trash folder
                    d = json.loads((w / "srv0/store.json").read_text())
                    del d["folders"]["Trash"]
                    (store / "store.json").write_text(json.dumps(d))
                srv.append(subprocess.Popen(cmd + ([] if i else ["--seed"]), env=env(w), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
                for _ in range(500):      # a busy machine
                    with contextlib.suppress(OSError):
                        socket.create_connection(("127.0.0.1", ports[i][0]), 0.2).close()
                        if (store / "store.json").exists():
                            break
                    time.sleep(0.05)

            def io(*a, stdin=""):
                r = subprocess.run([sys.executable, "-B", str(QS / "mail-io.py"), *map(str, a)], input=stdin, capture_output=True, text=True, timeout=60,
                                   env=env(w, XDG_CONFIG_HOME=w / "h/.config", XDG_CACHE_HOME=w / "h/.cache", NYXUS_MAIL_NO_KEYRING="1"))
                return last_json(r.stdout) or {"raw": r.stdout, "err": r.stderr[-500:]}

            ids = []
            for i, (label, user) in enumerate((("Work", "work@example.org"), ("Club", "club@example.org"))):
                acc = {"email": user, "name": "Sam", "label": label, "imapHost": "127.0.0.1", "imapPort": ports[i][0], "imapSec": "none",
                       "smtpHost": "127.0.0.1", "smtpPort": ports[i][1], "smtpSec": "none", "provider": "other"}
                r = io("addaccount", json.dumps(acc), stdin="app-pass-1234")
                if not P.ok(r.get("ok"), "mail server %d answers and the account is added" % (i + 1), r):
                    return
                ids.append(r["account"]["id"])
                io("editaccount", ids[i], json.dumps({"label": label}))
            work, club = ids
            uses = [{f["use"] for f in io("folders", a).get("folders", [])} for a in ids]
            P.ok("trash" in uses[0] and uses[1] and "trash" not in uses[1], "Work has a Trash folder, Club has none", uses)
            uids = lambda a, f: [m["uid"] for m in io("sync", a, f).get("messages", [])]
            wi, ci = uids(work, "INBOX"), uids(club, "INBOX")
            r = io("trash", work, "INBOX", wi[0])
            bin_ = uids(work, "Trash")
            P.ok(r.get("ok") and r.get("to") == "Trash" and len(bin_) == 1 and wi[0] not in uids(work, "INBOX"), "Work, Inbox: Delete moves to Trash", r)
            r = io("trash", work, "Trash", bin_[0])
            P.ok(r.get("ok") is False and r.get("needsForever") and uids(work, "Trash") == bin_, "Work, already in Trash, no --forever: refused, the message is still on the server", r)
            r = io("trash", club, "INBOX", ci[0])
            P.ok(r.get("ok") is False and r.get("needsForever") and "Club has no Trash folder" in r.get("error", "") and uids(club, "INBOX") == ci,
                 "Club (no Trash), no --forever: refused by name, the message is still on the server", r)
            r = io("trash", work, "INBOX", wi[1], "--forever")
            P.ok(r.get("ok") and r.get("to") == "Trash" and len(uids(work, "Trash")) == 2, "--forever on a message outside Trash, where there is a Trash: still only moved", r)
            r = io("trash", work, "Trash", bin_[0], "--forever")
            P.ok(r.get("ok") and r.get("forever") and bin_[0] not in uids(work, "Trash") and len(uids(work, "Trash")) == 1, "Work, Trash, --forever: that one is gone, the other stays", r)
            r = io("trash", club, "INBOX", ci[0], "--forever")
            P.ok(r.get("ok") and r.get("forever") and uids(club, "INBOX") == ci[1:], "Club, --forever: gone, and nothing else", r)
        finally:
            for p in srv:
                p.terminate()
                p.wait(10)


# ══ the shell's own QML, offscreen ══════════════════════════════════════════════════════════════════════════════════
HEAD = """import Quickshell
import Quickshell.Io
import QtQuick
import "appkit"
ShellRoot {
    id: root
    function say(step, o) { o.step = step; console.log("T90 " + JSON.stringify(o)); }
    FileView { id: raw; path: Quickshell.env("HOME") + "/.config/nyxus/settings.json"; printErrors: false; blockAllReads: true; blockWrites: true }
    FileView { id: snap; printErrors: false; blockWrites: true }
    // the bytes of settings.json as they are at this moment -> out/<name>
    function keep(name) { raw.reload(); raw.waitForJob(); snap.path = Quickshell.env("T90_OUT") + "/" + name; snap.setData(raw.data()); snap.waitForJob(); }
"""
# plan: [when, do, calm]. `when` is a time in ms, or a test that is looked at every 0.1 s until it has held `calm` times
# in a row (10 s at most, then the step is done anyway and its reading shows what is wrong).
PLAN = """
    property int at: 0
    property int looks: 0
    property int held: 0
    function gap() { var w = root.plan[root.at][0]; return typeof w === "number" ? w : 100; }
    Timer { id: step; interval: root.gap(); running: true
        onTriggered: { var p = root.plan[root.at];
            if (typeof p[0] === "function") {
                root.held = p[0]() ? root.held + 1 : 0;
                if (root.held < (p[2] || 1) && ++root.looks < 100) { step.start(); return; } }
            root.looks = 0; root.held = 0; p[1](); root.at++;
            if (root.at < root.plan.length) { step.interval = root.gap(); step.start(); } } }
}
"""
TREE = {}
SHELLS = threading.BoundedSemaphore(2)      # two shells at once at most: this also runs on small machines


def qml(w, name, body, secs=80, **more):
    """One run of the real tree with `body` as its entry. -> ({step: reading}, log)"""
    entry = TREE["dir"] / ("zz_t90_%s.qml" % name)
    entry.write_text(HEAD + body + PLAN, encoding="utf-8")
    (w / "out").mkdir(exist_ok=True)
    link(w, "sh", "mv", "mkdir", "cat", "rm", "sleep", "env", "true", "bash")
    for t in ("hyprctl", "udevadm", "nyxus-brightness"):
        stub(w, t)
    if not (w / "bin/notify-send").exists():
        stub(w, "notify-send")
    e = env(w, QT_QPA_PLATFORM="offscreen", T90_OUT=w / "out", NYXUS_LOOK_SOCK=w / "no-look.sock", NYXUS_LOOK_FILE=w / "no-look/look", **more)
    with SHELLS:
        r = subprocess.run([real("timeout"), "-k", "5", str(secs), TREE["qs"], "-p", str(entry)], env=e, capture_output=True, text=True, errors="replace")
    log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
    rows = {}
    for m in re.finditer(r"T90 (\{.*\})", log):
        d = json.loads(m.group(1))
        rows[d["step"]] = d
    return rows, log


def got_all(P, rows, steps, log, what):
    miss = [s for s in steps if s not in rows]
    return P.ok(not miss, "%s: every reading came back" % what, "missing %s\n%s" % (miss, log[-1500:]))


MAIL_STUB = """import json, os, sys
a = sys.argv[1:]
with open(os.environ["T90_OUT"] + "/mail.log", "a") as fh: fh.write(json.dumps(a) + "\\n")
sys.stdin.read()
bins = {"work": "Trash", "home": "Deleted Messages"}
rows = [{"name": n, "label": u, "use": u, "unread": 0} for n, u in (("INBOX", "inbox"), (bins.get((a + [""])[1]), "trash")) if n]
if a[:2] == ["trash", "late"]: print(json.dumps({"ok": False, "needsForever": True, "error": "Nothing was deleted: Late has no Trash folder."}))
else: print(json.dumps({"ok": True, "prefs": {}, "presets": [], "dicts": [], "drafts": [], "outbox": [], "keyring": False, "hunspell": False, "folders": rows,
                        "messages": [], "accounts": [], "to": "Trash", "from": "INBOX"}))
"""


def part_a9_window(P):
    """The real Mail.qml with a stand-in backend that writes down what it is asked to do."""
    body = r"""
    Mail { id: m; Component.onCompleted: Bus.mailOpen = true }      // its visible part is only built once it has been opened
    function sheet() { var hit = null; (function walk(o, d) { if (!o || hit || d > 60) return;
        if (typeof o.pick === "function" && o.codeMarks !== undefined && o.choices !== undefined) { hit = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(m, 0); return hit; }
    function fl(bin) { var f = [{ name: "INBOX", label: "Inbox", use: "inbox", unread: 0 }]; if (bin) f.push({ name: bin, label: "Trash", use: "trash", unread: 0 }); return f; }
    function row(acct, folder, uid) { return { acct: acct, folder: folder, uid: uid, mid: acct + uid, subject: acct + " " + uid, from: { name: "A", email: "a@example.org" }, date: 1000 + uid,
                                               seen: true, flagged: false, thread: acct + uid, labels: [], to: [], cc: [] }; }
    function pick(rows) { m.booted = true; m.prefs = Object.assign({}, m.prefs, { threads: false, pane: "off", markRead: 0 });
        m.accounts = [{ id: "work", label: "Work", email: "work@example.org", colour: 0 }, { id: "club", label: "", email: "club@example.org", colour: 1 },
                      { id: "home", label: "Home", email: "home@example.org", colour: 2 }, { id: "late", label: "Late", email: "late@example.org", colour: 3 }];
        m.folders = { work: root.fl("Trash"), home: root.fl("Deleted Messages"), club: root.fl("") };
        m.acctId = "work"; m.folder = "@all"; m.msgs = rows;
        var s = {}; rows.forEach(function (r) { s[m.keyOf(r)] = true; }); m.sel = s; }
    function ask() { var a = root.sheet(); return a ? { shown: a.shown, title: a.title, body: a.body, detail: a.detail } : null; }
    property var mixed: [root.row("work", "INBOX", 11), root.row("home", "Deleted Messages", 21), root.row("home", "Deleted Messages", 22), root.row("club", "INBOX", 31)]
    function now() { return { ask: root.ask(), left: m.msgs.length, notice: m.notice, undo: m.moveUndo ? m.moveUndo.label : "" }; }
    property var plan: [       // the window is ready when it has asked for the accounts, found none and shows "Set up mail"
        [function () { return m.sheet === "setup" && root.sheet() !== null; }, function () { root.pick(root.mixed); root.say("n", { targets: m.targets.length }); m.trash(); }, 3],
        [300, function () { root.say("mixed", root.now()); root.sheet().pick(""); }],
        [300, function () { root.say("cancelled", root.now()); m.trash(); root.sheet().pick("del"); }],
        [300, function () { root.say("yes", root.now()); root.pick(root.mixed.slice().reverse()); m.trash(); }],
        [300, function () { root.say("reversed", root.now()); root.sheet().pick(""); root.pick([root.row("work", "INBOX", 12)]); m.trash(); }],
        [300, function () { root.say("plain", root.now()); root.pick([root.row("late", "INBOX", 41)]); m.trash(); }],
        [function () { return m.notice.indexOf("Nothing was deleted") === 0; }, function () { root.say("late", root.now()); Qt.quit(); }]      // one call after the other: this answer is the last
    ]
"""
    with room("mail") as w:
        link(w, "python3")
        rows, log = qml(w, "mail", body)
        if not got_all(P, rows, ["n", "mixed", "cancelled", "yes", "reversed", "plain", "late"], log, "the real Mail window"):
            return
        did = [a[1:] for a in map(json.loads, (w / "out/mail.log").read_text().splitlines()) if a[0] == "trash"]
        q, first = rows["mixed"]["ask"] or {}, [["work", "INBOX", "11"], ["home", "Deleted Messages", "21,22", "--forever"], ["club", "INBOX", "31", "--forever"]]
        P.ok(rows["n"]["targets"] == 4 and q.get("shown") and rows["mixed"]["left"] == 4, "four messages of three accounts: it asks first, and nothing has happened yet", rows["mixed"])
        P.ok("3 messages for good" in q.get("title", ""), "   it counts only the ones that can't come back (%s)" % q.get("title"), q)
        P.ok("Home (2)" in q.get("detail", "") and "club@example.org (1)" in q["detail"].split("\n")[0] and "Work" not in q["detail"].split("\n")[0],
             "   and names the accounts whose mail is destroyed (%s)" % q.get("detail", "").replace("\n", " / "), q)
        P.ok("Work (1)" in q.get("detail", "").split("\n")[-1] and "no Trash folder" in q.get("body", ""), "   and what only moves to Trash, and why the rest does not", q)
        P.ok(rows["cancelled"]["left"] == 4 and not (rows["cancelled"]["ask"] or {}).get("shown"), "Cancel leaves everything", rows["cancelled"])
        P.ok(sorted(did[:3]) == sorted(first), "Yes: only the two confirmed accounts get --forever, Work's message is moved", did)
        P.ok(rows["yes"]["left"] == 0 and "1 moved to Trash, 3 deleted for good" in rows["yes"]["notice"] and rows["yes"]["undo"] == "Moved to Trash", "   it says both, and Undo covers the moved one", rows["yes"])
        P.ok((rows["reversed"]["ask"] or {}).get("title") == q.get("title") and (rows["reversed"]["ask"] or {}).get("shown") and rows["reversed"]["left"] == 4, "the order of the selection changes nothing", rows["reversed"])
        P.ok(not (rows["plain"]["ask"] or {}).get("shown") and rows["plain"]["left"] == 0 and rows["plain"]["undo"] == "Moved to Trash", "one message in an Inbox with a Trash: no question, and Undo", rows["plain"])
        P.ok("Nothing was deleted" in rows["late"]["notice"] and not (rows["late"]["ask"] or {}).get("shown"), "an account whose folders are not known yet: the helper's refusal is shown", rows["late"])
        P.ok(did[3:] == [["work", "INBOX", "12"], ["late", "INBOX", "41"]], "   both without --forever, and in the whole run the backend was asked for nothing else", did)


# ══ A10: settings.json ══════════════════════════════════════════════════════════════════════════════════════════════
BROKEN = b'{"schema_version": 5, "font_scale": 1.4, "name": "caf\xe9 \xff\xfe", "power": {"lock_secs": 55'


def copies(w):
    return sorted((w / "h/.config/nyxus").glob("settings.json.corrupt-*"))


def part_a10(P):
    S = "h/.config/nyxus/settings.json"
    state = "{ blocked: !!SettingsStore.blocked, err: SettingsStore.parseError, font: SettingsStore.value('font_scale', 0), mine: SettingsStore.value('mine', 0), status: SettingsStore.status, dirty: SettingsStore.dirty }"

    def held(w):
        (w / S).write_bytes(BROKEN)
        rows, log = qml(w, "a10_held", """
    property bool up: SettingsStore.blocked === true        // the store is made with the shell, as in the real one
    function saved() { return !SettingsStore.blocked && !SettingsStore.dirty; }
    property var plan: [
        [function () { return SettingsStore.blocked; }, function () { root.say("start", %(s)s); SettingsStore.setValue("mine", 7); }],
        [900, function () { root.say("held", %(s)s); SettingsStore.flush(); SettingsStore.setValues({ font_scale: 1.7 }); }],
        [900, function () { root.keep("held.json"); if (SettingsStore.startFresh) SettingsStore.startFresh(); }],
        [root.saved, function () { root.say("fresh", %(s)s); root.keep("fresh.json"); raw.setText("{ damaged"); }, 3],
        [function () { return SettingsStore.blocked && SettingsStore.corruptCopy !== ""; }, function () { root.say("again", %(s)s); SettingsStore.setValue("mine", 8); }, 3],
        [900, function () { root.keep("again.json"); raw.setText(JSON.stringify({ schema_version: 5, font_scale: 2, other: "kept" })); }],
        [root.saved, function () { root.say("healed", %(s)s); root.keep("healed.json"); raw.setText("[ damaged"); }, 3],
        [function () { return SettingsStore.blocked && SettingsStore.corruptCopy !== ""; }, function () { SettingsStore.setValue("mine", 9); Quickshell.execDetached(["rm", raw.path]); }, 3],
        [root.saved, function () { root.say("gone", %(s)s); root.keep("gone.json"); }, 3],
        [100, function () { Qt.quit(); }]
    ]
""" % {"s": state})
        if not got_all(P, rows, ["start", "held", "fresh", "again", "healed", "gone"], log, "the real SettingsStore on a damaged file"):
            return
        out = {n: (w / "out" / n).read_bytes() if (w / "out" / n).exists() else b"" for n in ("held.json", "fresh.json", "again.json", "healed.json", "gone.json")}
        made = copies(w)
        kept = [p.read_bytes() for p in made]
        P.ok(rows["start"]["blocked"] and kept[:1] == [BROKEN], "it is blocked at once, and settings.json.corrupt-<stamp> is the damaged file byte for byte", (rows["start"], [p.name for p in made]))
        P.ok(out["held.json"] == BROKEN, "two changes and a flush later the file on disk is still untouched", out["held.json"][:200])
        P.ok(rows["held"]["mine"] == 7 and rows["held"]["dirty"], "   the changes are kept in memory, and the status says they are not saved (%s)" % rows["held"]["status"], rows["held"])
        fresh = last_json(out["fresh.json"].decode().replace("\n", ""))
        P.ok(not rows["fresh"]["blocked"] and fresh.get("mine") == 7 and fresh.get("font_scale") == 1.7 and fresh.get("schema_version", 0) >= 5 and kept[:1] == [BROKEN],
             "“Start fresh”: a whole new file with the changes made meanwhile, and the copy is still there", (rows["fresh"], out["fresh.json"][:300]))
        P.ok(rows["again"]["blocked"] and out["again.json"] == b"{ damaged" and kept.count(b"{ damaged") == 1, "damaged again while the shell runs: blocked and copied again, not written", (rows["again"], out["again.json"], [p.name for p in made]))
        healed = last_json(out["healed.json"].decode().replace("\n", ""))
        P.ok(not rows["healed"]["blocked"] and healed.get("other") == "kept" and healed.get("font_scale") == 2 and healed.get("mine") == 8, "a repaired file is taken by itself, and the waiting change is saved on top of it", (rows["healed"], healed))
        gone = last_json(out["gone.json"].decode().replace("\n", ""))
        P.ok(not rows["gone"]["blocked"] and gone.get("mine") == 9 and gone.get("other") == "kept" and kept.count(b"[ damaged") == 1,
             "a damaged file that somebody takes away: the settings as last known and the waiting change are saved", (rows["gone"], gone, [p.name for p in made]))

    def asked(w, answer):
        (w / S).write_bytes(BROKEN)
        stub(w, "notify-send", ("printf '{\"schema_version\": 5, \"font_scale\": 3}' > \"%s\"\n" % (w / S) if answer == "retry" else "") + "echo " + answer)
        rows, log = qml(w, "a10_" + answer, """
    property var plan: [ [100, function () { SettingsStore.setValue("mine", 9); }], [function () { return SettingsStore.blocked; }, function () {}],
                         [function () { return !SettingsStore.blocked && !SettingsStore.dirty; }, function () { root.say("end", %s); root.keep("end.json"); }, 3], [100, function () { Qt.quit(); }] ]
""" % state)
        if not got_all(P, rows, ["end"], log, "the question on the screen, answer “%s”" % answer):
            return
        q, end = calls(w, "notify-send"), last_json((w / "out/end.json").read_text(errors="replace").replace("\n", ""))
        P.ok(len(q) == 1 and "Start\\ fresh\\ \\(keeps\\ a\\ copy\\)" in q[0] and "retry=Retry" in q[0] and "corrupt-" in q[0], "it asks once, with both choices and the name of the copy", q)
        P.ok(not rows["end"]["blocked"] and end.get("mine") == 9 and end.get("font_scale") == (3 if answer == "retry" else None) and [p.read_bytes() for p in copies(w)] == [BROKEN],
             "   “%s” %s" % (answer, "reads the repaired file and saves the change on top" if answer == "retry" else "writes a new file and keeps the copy"), (rows["end"], end))

    def others(w):
        """Not readable at all; nobody there yet; the lock screen's own instance."""
        if UID:
            (w / S).write_bytes(b'{"schema_version": 5, "font_scale": 1.4}')
            (w / S).chmod(0)
            rows, log = qml(w, "a10_unread", """
    property var plan: [ [900, function () { SettingsStore.setValue("mine", 4); }], [900, function () { root.say("held", %(s)s); }], [100, function () { if (SettingsStore.startFresh) SettingsStore.startFresh(); }],
                         [function () { return !SettingsStore.blocked && !SettingsStore.dirty; }, function () { root.say("fresh", %(s)s); }, 3], [100, function () { Qt.quit(); }] ]
""" % {"s": state})
            made = copies(w)
            for p in made + [w / S]:
                p.chmod(0o600)
            P.ok(rows.get("held", {}).get("blocked") and [p.read_bytes() for p in made] == [b'{"schema_version": 5, "font_scale": 1.4}'] and json.loads((w / S).read_text()).get("mine") == 4,
                 "a file it may not read is not replaced either: held, then moved aside whole by “Start fresh”", (rows, [p.name for p in made], (w / S).read_text(), log[-600:]))
        with room("a10n") as n:
            rows, log = qml(n, "a10_new", """
    property var plan: [ [100, function () { SettingsStore.setValue("mine", 5); }], [function () { return !SettingsStore.dirty; }, function () { root.say("saved", %s); }, 3], [100, function () { Qt.quit(); }] ]
""" % state)
            P.ok((n / S).exists() and json.loads((n / S).read_text()).get("mine") == 5 and not copies(n), "with no file yet (a new account) the first change is saved as before", (rows, log[-600:]))
        with room("a10l") as n:
            (n / S).write_bytes(BROKEN)
            rows, log = qml(n, "a10_lock", """
    property var plan: [ [700, function () { SettingsStore.setValue("mine", 5); }], [900, function () { root.say("lock", %s); }], [100, function () { Qt.quit(); }] ]
""" % state, NYXUS_SHELL_ROLE="lock")
            P.ok("lock" in rows and (n / S).read_bytes() == BROKEN and not copies(n) and not calls(n, "notify-send"), "the lock screen's own instance writes nothing at all, no copy either", (rows, copies(n)))

    for fn, args in ((held, ()), (asked, ("fresh",)), (asked, ("retry",)), (others, ())):
        with room("a10") as w:
            fn(w, *args)


# ══ A11: Reader ═════════════════════════════════════════════════════════════════════════════════════════════════════
def part_a11(P):
    def io(w, *a, stdin="", wrap="", **more):
        cmd = [sys.executable, "-B", str(QS / "reader-io.py"), *map(str, a)]
        if wrap:
            cmd = [sys.executable, "-B", "-c", wrap, str(QS / "reader-io.py"), *map(str, a)]
        r = subprocess.run(cmd, input=stdin, env=env(w, XDG_CACHE_HOME=w / "h/.cache", **more), cwd=w, capture_output=True, text=True, timeout=60)
        return last_json(r.stdout) or {"raw": r.stdout, "err": r.stderr[-500:]}

    def shelf(w, marked, bare):
        """`marked` old books with something written in them, `bare` newer ones without."""
        docs = {}
        for i in range(marked):
            what = ({"highlights": [{"text": "line %d" % i, "note": "n"}]}, {"marks": [{"page": i + 1}]}, {"highlights": [{"text": "h%d" % i}], "marks": [{"page": 2}]})[i % 3]
            docs["/books/m%03d.txt::9" % i] = dict(what, path="/books/m%03d.txt" % i, seen=1000 + i, title="M%d" % i)
        for i in range(bare):
            docs["/books/b%03d.txt::9" % i] = {"path": "/books/b%03d.txt" % i, "seen": 900000 + i, "page": 3, "marks": [], "highlights": []}
        put(w / "h/.config/nyxus/reader.json", json.dumps({"version": 2, "docs": docs, "folders": ["/books"], "prefs": {"size": 22}}))
        put(w / "now.txt", "a page of text\n")
        return w / "h/.config/nyxus/reader.json"

    notes = lambda d: {k for k, s in d["docs"].items() if s.get("marks") or s.get("highlights")}
    with room("a11") as w:
        stub(w, "notify-send")
        f = shelf(w, 450, 120)
        old = json.loads(f.read_text())
        r = io(w, "save", w / "now.txt", "-", stdin=json.dumps({"page": 4}))
        now = json.loads(f.read_text())
        P.ok(r.get("ok") and notes(old) <= set(now["docs"]) and len(notes(now)) == 450, "450 books with highlights, notes or bookmarks, all older than 120 others: every one is still there after a save",
             "%d of 450 left" % len(notes(now)))
        P.ok(all(now["docs"].get(k) == old["docs"][k] for k in notes(old)), "   with everything that was in them")
        P.ok(any(k.startswith(str(w / "now.txt")) for k in now["docs"]) and len(now["docs"]) == 500, "   the book being read is remembered too, with the 50 last ones without notes", len(now["docs"]))
        P.ok((f.parent / "reader.json.bak").exists() and now["prefs"] == {"size": 22} and now["folders"] == ["/books"], "   folders and preferences are as they were, the file before it is kept as reader.json.bak")
        f = shelf(w, 10, 440)
        io(w, "save", w / "now.txt", "-", stdin=json.dumps({"page": 4}))
        now = json.loads(f.read_text())
        P.ok(len(now["docs"]) == 400 and len(notes(now)) == 10, "the cap still holds for books without notes: 400 in all, the 10 oldest but annotated ones among them", (len(now["docs"]), len(notes(now))))
        P.ok(not calls(w, "notify-send"), "   and nobody is told anything while all is well", calls(w))

    for verb, args in (("save", ("-",)), ("mark", ("finished",)), ("setprefs", ('{"size": 30}',)), ("last", ())):
        with room("a11") as w:                     # damaged: kept, and the last good copy comes back
            stub(w, "notify-send")
            f = shelf(w, 5, 0)
            good = f.read_bytes()
            (f.parent / "reader.json.bak").write_bytes(good)
            f.write_bytes(good[:len(good) // 2])
            io(w, verb, *(() if verb in ("setprefs", "last") else (w / "now.txt",)), *args, stdin='{"page": 2}')
            kept = list(f.parent.glob("reader.json.corrupt-*"))
            P.ok([p.read_bytes() for p in kept] == [good[:len(good) // 2]] and len(notes(json.loads(f.read_text()))) == 5,
                 "`%s` on a damaged reader.json: it is kept as reader.json.corrupt-<date>, the last good copy with its notes is back" % verb, ([p.name for p in kept], f.read_text()[:200]))
            P.ok(["damaged" in c for c in soon(w, "notify-send")] == [True], "   and it is said on the screen", calls(w))
    with room("a11") as w:                         # damaged, no backup
        stub(w, "notify-send")
        f = shelf(w, 5, 0)
        half = f.read_bytes()[:300]
        f.write_bytes(half)
        io(w, "save", w / "now.txt", "-", stdin='{"page": 2}')
        kept = list(f.parent.glob("reader.json.corrupt-*"))
        P.ok([p.read_bytes() for p in kept] == [half] and len(json.loads(f.read_text())["docs"]) == 1, "damaged and no backup: the damaged file is kept whole beside the new one", [p.name for p in kept])

    if UID:
        with room("a11") as w:                     # can not be read / can not be written
            stub(w, "notify-send")
            f = shelf(w, 5, 0)
            good = f.read_bytes()
            f.chmod(0)
            r, r2 = io(w, "save", w / "now.txt", "-", stdin='{"page": 2}'), io(w, "info", w / "now.txt")
            f.chmod(0o600)
            P.ok(r.get("ok") is False and r.get("error") and f.read_bytes() == good, "a reader.json that can not be read is not replaced: the save says no (%s)" % r.get("error"), r)
            P.ok(r2.get("ok") is False and r2.get("error"), "   and the book does not open without its notes (the next page turn would have saved it so)", r2)
            f.parent.chmod(0o500)
            r, r2 = io(w, "save", w / "now.txt", "-", stdin='{"page": 2}'), io(w, "info", w / "now.txt")
            f.parent.chmod(0o700)
            P.ok(r.get("ok") is False and "were not saved" in r.get("error", "") and f.read_bytes() == good and any("were\\ not\\ saved" in c for c in soon(w, "notify-send", 2)), "a save that fails says so, also on the screen (%s)" % r.get("error"), (r, calls(w)))
            P.ok(r2.get("ok"), "   the book itself still opens", r2)

    with room("a11") as w:                         # many at once: the window, "add to library" and the menu
        stub(w, "notify-send")
        f = shelf(w, 40, 0)
        books = [put(w / ("book%02d.txt" % i), "text %d\n" % i) for i in range(16)]
        with concurrent.futures.ThreadPoolExecutor(8) as ex:
            done = list(ex.map(lambda b: io(w, "save", b, "-", stdin=json.dumps({"page": 2, "highlights": [{"text": b.name}]})), books))
        now = json.loads(f.read_text())
        there = [b.name for b in books if any(k.startswith(str(b)) for k in now["docs"])]
        P.ok(all(d.get("ok") for d in done) and len(there) == 16 and len(notes(now)) == 56, "16 saves at the same moment: none is lost", (len(there), len(notes(now))))
        wrap = """
import fcntl, os, runpy, sys
seen = []; fs, fl, rp = os.fsync, fcntl.flock, os.replace
os.fsync = lambda fd: (seen.append("fsync"), fs(fd))[1]
fcntl.flock = lambda fd, how: (seen.append("lock" if how & fcntl.LOCK_EX else "unlock"), fl(fd, how))[1]
os.replace = lambda a, b, **k: (seen.append("replace " + os.path.basename(str(b))), rp(a, b, **k))[1]
sys.argv = sys.argv[1:]; sys.path.insert(0, os.path.dirname(sys.argv[0]))
try: runpy.run_path(sys.argv[0], run_name="__main__")
finally: open("order", "w").write("\\n".join(seen))
"""
        io(w, "mark", books[0], "finished", wrap=wrap)
        order = (w / "order").read_text().splitlines()
        P.ok(order[:1] == ["lock"] and "fsync" in order and "replace reader.json" in order and order.index("lock") < order.index("fsync") < order.index("replace reader.json"),
             "a save takes the lock, syncs the new file to the disk, then puts it in place", order)
        P.ok(not list(f.parent.glob(".reader.json.tmp*")) and not list(f.parent.glob("*.tmp")), "   and leaves no half file behind")


# ══ F7: printing ════════════════════════════════════════════════════════════════════════════════════════════════════
def part_f7(P):
    LAST = "The last line of the long note"
    body = r"""
    FloatingWindow { visible: true; implicitWidth: 1000; implicitHeight: 700; color: "black"
        PrintSheet { id: prn; anchors.fill: parent; onPrinted: function (msg) { root.sent.push(msg); } } }
    property var sent: []
    property string big: { var s = "", i = 0; while (s.length < 230000) s += "Line " + (i++) + " of a very long note, written over many evenings.\n"; return s + "%(last)s\n"; }
    function now() { return { svc: prn.svc, msg: prn.svcMsg, can: prn.canPrint, sending: prn.sending, busy: prn.previewBusy, pages: prn.pages, err: prn.sendErr, perr: prn.previewErr, sent: root.sent, bytes: JSON.stringify(prn.spec()).length }; }
    property var plan: [
        [600, function () { prn.open({ kind: "note", title: "Long note", blocks: [{ t: "text", text: root.big }] }); }],
        [function () { return prn.canPrint && !prn.previewBusy && prn.pages > 1 || prn.previewErr !== ""; }, function () { root.say("ready", root.now()); prn.doPrint(); }, 8],
        [function () { return !prn.sending; }, function () { root.say("printed", root.now()); prn.open({ kind: "note", title: "Short", blocks: [{ t: "text", text: "short" }] }); }],
        [function () { return prn.canPrint && !prn.previewBusy && prn.pages === 1; }, function () { root.say("ready2", root.now()); Quickshell.execDetached(["rm", Quickshell.env("T90_OUT") + "/../bin/python3"]); }, 8],
        [1500, function () { prn.doPrint(); }],
        [function () { return !prn.sending; }, function () { root.say("no-helper", root.now()); prn.queueRender(); }],
        [function () { return prn.previewErr !== "" && !prn.previewBusy; }, function () { root.say("no-preview", root.now()); prn.open({ kind: "note", title: "Short", blocks: [] }); }],
        [function () { return prn.svc === "service"; }, function () { root.say("no-printers", root.now()); Qt.quit(); }]
    ]
""" % {"last": LAST}
    if subprocess.run([sys.executable, "-c", "import reportlab"], capture_output=True).returncode or not all(map(real, ("pdfinfo", "pdftoppm", "pdftotext"))):
        P.ok(False, "print-io.py needs python-reportlab and poppler here, so the real print could not be tried")
        return
    with room("f7") as w:
        link(w, "pdftoppm", "pdfinfo", "file", "convert", "magick")
        (w / "bin/python3").symlink_to(real("python3"))
        stub(w, "lp", 'for f; do :; done; /usr/bin/cp -- "$f" "$T90_OUT/job.pdf" && echo "request id is Office-7 (1 file(s))"')
        stub(w, "lpstat", 'case "$1" in -d) echo "system default destination: Office";; -a) echo "Office accepting requests since now";; *) echo "printer Office is idle.  enabled since now"; printf "\\tDescription: Office printer\\n";; esac')
        stub(w, "lpoptions", 'echo "PageSize/Media Size: *Letter A4"; echo "ColorModel/Color Mode: *RGB Gray"; echo "Duplex/2-Sided: *None DuplexNoTumble"')
        rows, log = qml(w, "print", body)
        steps = ["ready", "printed", "ready2", "no-helper", "no-preview", "no-printers"]
        if "ready" in rows:
            P.ok(rows["ready"]["bytes"] > 200 * 1024, "the job is %d KiB" % (rows["ready"]["bytes"] // 1024))
            P.ok(rows["ready"]["can"] and rows["ready"]["pages"] > 20 and not rows["ready"]["perr"], "a preview of the long note is drawn, all %s pages of it" % rows["ready"]["pages"], rows["ready"])
        if "printed" in rows:
            job = w / "out/job.pdf"
            text = subprocess.run([real("pdftotext"), str(job), "-"], capture_output=True, text=True).stdout if job.exists() else ""
            P.ok(not rows["printed"]["sending"] and rows["printed"]["sent"] == ["Sent to Office printer."] and len(calls(w, "lp")) == 1, "Print sends it, and says so", (rows["printed"], calls(w, "lp")))
            P.ok("Line 0 of" in text and LAST in text, "   lp got the whole note, first line to last", (job.exists(), text[-200:]))
        if got_all(P, rows, steps, log, "the real print sheet"):
            P.ok(not rows["no-helper"]["sending"] and "could not be started" in rows["no-helper"]["err"], "a helper that can not start: the sheet stops waiting and says it (%s)" % rows["no-helper"]["err"], rows["no-helper"])
            P.ok(not rows["no-preview"]["busy"] and "could not be started" in rows["no-preview"]["perr"], "   the preview too (%s)" % rows["no-preview"]["perr"], rows["no-preview"])
            P.ok(rows["no-printers"]["svc"] == "service" and "could not be started" in rows["no-printers"]["msg"], "   and the list of printers (%s)" % rows["no-printers"]["msg"], rows["no-printers"])


# ══ the QML itself ══════════════════════════════════════════════════════════════════════════════════════════════════
def part_lint(P):
    lint = next((p for p in ("/usr/lib/qt6/bin/qmllint", real("qmllint6") or "") if p and os.path.exists(p)), None)
    if not P.ok(lint, "Qt 6's qmllint is here"):
        return
    for f in ("Mail.qml", "SettingsStore.qml", "appkit/PrintSheet.qml"):
        r = subprocess.run([lint, "-I", str(QS), str(QS / f)], capture_output=True, text=True)
        P.ok(r.returncode == 0 and "Error:" not in r.stdout + r.stderr, "qmllint quickshell/%s" % f, (r.stdout + r.stderr)[-600:])


PARTS = [("A1", "the Trash never goes through a link, a foreign folder or a mount", part_a1), ("D5", "wallpaper.conf is text, never a script", part_d5),
         ("A9", "Mail: the backend removes nothing for good unasked", part_a9), ("A9w", "Mail: the window decides for each account", part_a9_window),
         ("A10", "a damaged settings.json is never written over", part_a10), ("A11", "Reader keeps every book with notes in it", part_a11),
         ("F7", "long jobs print, and a helper that can not start says so", part_f7), ("lint", "Qt 6 qmllint", part_lint)]


def main():
    only = {x for x in os.environ.get("NYX_ONLY", "").split(",") if x}
    todo = [(n, t, f) for n, t, f in PARTS if not only or n in only]
    work = pathlib.Path(tempfile.mkdtemp(prefix="t90-tree-"))
    try:
        TREE["qs"] = real("qs")
        if any(n in ("A9w", "A10", "F7") for n, _t, _f in todo):
            if not TREE["qs"]:
                print("FAIL qs is not installed, so the real QML could not be run")
                return 1
            TREE["dir"] = work / "quickshell"
            shutil.copytree(QS, TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
            (TREE["dir"] / "mail-io.py").write_text(MAIL_STUB)       # only the Mail window uses it; the real one is A9's

        def one(job):
            P = Part(job[0], job[1])
            try:
                job[2](P)
            except Exception as e:  # noqa: BLE001 - a part that breaks is a failure of that part, the others still count
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:] or e)
            return P
        with concurrent.futures.ThreadPoolExecutor(4) as ex:
            parts = list(ex.map(one, todo))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    for P in parts:
        print("\n%s: %s" % (P.name, P.title))
        print("\n".join(P.rows))
    bad = sum(P.bad for P in parts)
    n = sum(len(P.rows) for P in parts)
    print("\ntest_audit_pack_data_safety: %s" % ("PASS (%d checks)" % n if not bad else "FAIL (%d of %d)" % (bad, n)))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
