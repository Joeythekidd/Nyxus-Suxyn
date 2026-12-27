#!/usr/bin/env python3
"""T-0229: Recently Deleted acts on exactly the pictures it showed.

The list on screen can be old: Files empties the Trash, and a newer picture takes the same name in it. An old entry must then
delete nothing and put nothing back, whatever the window sends. Runs the real photos-io.py in a scratch HOME.

And a picture that cannot be put back stays where it was, with its true reason: the drive is out (also one whose empty mount folder is
there), no room, no permission, a bin that cannot be read. Onto another disk (a real one) it is copied first and leaves the bin last: a
helper killed in the middle leaves it listed under its name, and no half picture with a picture's name anywhere.

  test_t0229_bin_exact.py [quickshell folder]
"""
import hashlib, json, os, pathlib, re, shutil, signal, struct, subprocess, sys, tempfile, time, zlib

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BAD = []


def ok(c, what, more=""):
    print(("  ok   " if c else "  FAIL ") + what + ("" if c else "   " + str(more)[:300]))
    if not c:
        BAD.append(what)


def png(shade):
    def part(k, d):
        return struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
    return b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 0, 0, 0, 0)) + part(b"IDAT", zlib.compress((b"\0" + bytes([shade]) * 8) * 8)) + part(b"IEND", b"")


class Room:
    def __enter__(self):
        self.home = pathlib.Path(tempfile.mkdtemp(prefix="t0229bin-"))
        self.bin = self.home / ".local/share/Trash"
        (self.bin / "files").mkdir(parents=True); (self.bin / "info").mkdir()
        for d in (self.bin, self.bin / "files", self.bin / "info"):
            d.chmod(0o700)
        (self.home / "Pictures").mkdir()
        return self

    def __exit__(self, *_):
        shutil.rmtree(self.home, ignore_errors=True)

    def throw(self, name, shade, where=None):
        f = self.bin / "files" / name
        f.write_bytes(png(shade))
        (self.bin / "info" / (name + ".trashinfo")).write_text("[Trash Info]\nPath=%s\nDeletionDate=2026-12-25T10:00:00\n" % (where or self.home / "Pictures" / name))
        return f

    def empty(self, name):
        (self.bin / "files" / name).unlink(); (self.bin / "info" / (name + ".trashinfo")).unlink()

    def io(self, *a):
        env = {"HOME": str(self.home), "XDG_DATA_HOME": str(self.home / ".local/share"), "PATH": os.environ["PATH"], "LANG": "C.UTF-8", "PYTHONDONTWRITEBYTECODE": "1"}
        r = subprocess.run([sys.executable, str(QS / "photos-io.py"), *map(str, a)], env=env, capture_output=True, text=True, timeout=50)
        try:
            return json.loads(r.stdout.strip().splitlines()[-1])
        except (ValueError, IndexError):
            return {"ok": False, "_err": r.stderr[-300:]}

    def ids(self):
        return [i["id"] for i in self.io("trashlist").get("items", [])]


for verb, done in (("purge", "purged"), ("restore", "restored")):
    with Room() as r:
        r.throw("holiday.png", 10)
        old = r.ids()
        ok(len(old) == 1, verb + ": the bin lists its one picture", old)
        r.empty("holiday.png")
        newer = r.throw("holiday.png", 200)
        a = r.io(verb, *old)
        ok(newer.exists() and newer.read_bytes() == png(200) and a.get(done) == 0, verb + ": an old list leaves a newer picture of the same name alone", a)
        ok((r.bin / "info/holiday.png.trashinfo").exists(), verb + ": and its note")
        ok(a.get("refused") == 1, verb + ": and says one was left alone", a)
        a = r.io(verb, *r.ids())
        ok(a.get(done) == 1 and not newer.exists(), verb + ": a fresh list works", a)

with Room() as r:
    f = r.throw("a.png", 10); r.throw("b.png", 20)
    old = r.ids()
    (r.bin / "info/a.png.trashinfo").unlink()
    (r.bin / "info/a.png.trashinfo").write_text("[Trash Info]\nPath=/elsewhere/a.png\nDeletionDate=2026-12-25T11:00:00\n")
    a = r.io("purge", *old)
    ok(f.exists() and not (r.bin / "files/b.png").exists() and a.get("purged") == 1, "a changed note counts as another entry; the unchanged one goes", a)
    a = r.io("purge", "a.png", "../../../Pictures", "", "/a.png", "--all-media")
    ok(f.exists() and a.get("purged") == 0, "a bare name, a path and 'everything' delete nothing", a)

with Room() as r:
    p = r.home / "Pictures/undo.png"; p.write_bytes(png(40))
    a = r.io("trash", p)
    ok(not p.exists() and len(a.get("ids", [])) == 1, "a picture goes to the bin", a)
    b = r.io("restore", *a.get("ids", []))
    ok(p.exists() and b.get("restored") == 1, "Undo puts exactly it back", b)

# the moment between the look and the delete: another program swaps the file just then
SWAP = r"""
import importlib.util, json, os, sys
spec = importlib.util.spec_from_file_location("pio", sys.argv[1]); m = importlib.util.module_from_spec(spec); sys.modules["pio"] = m; spec.loader.exec_module(m)
new, name, verb, ident = sys.argv[2:6]
real, done = os.rename, []
def rename(a, b, **k):
    if a == name and not done:
        done.append(1); real(new, name, dst_dir_fd=k["src_dir_fd"])
    return real(a, b, **k)
os.rename = rename
getattr(m, "cmd_" + verb)([ident]); print(json.dumps({"swapped": bool(done)}))
"""
for verb in ("purge", "restore"):
    with Room() as r:
        f = r.throw("c.png", 10); old = r.ids()
        other = r.home / "other.png"; other.write_bytes(png(222))
        env = {"HOME": str(r.home), "XDG_DATA_HOME": str(r.home / ".local/share"), "PATH": os.environ["PATH"], "LANG": "C.UTF-8", "PYTHONDONTWRITEBYTECODE": "1"}
        x = subprocess.run([sys.executable, "-c", SWAP, str(QS / "photos-io.py"), str(other), "c.png", verb, *old], env=env, capture_output=True, text=True, timeout=50)
        ok('"swapped": true' in x.stdout, verb + ": a file is swapped in at the last moment", x.stdout + x.stderr[-300:])
        ok(f.exists() and f.read_bytes() == png(222), verb + ": and the swapped-in picture is still in the bin under its name", sorted(os.listdir(r.bin / "files")))
        ok(not [n for n in os.listdir(r.bin / "files") if n.startswith(".")], verb + ": and no private name is left behind")

# ── why one was left alone, and pictures that go back to another disk ──
DRIVER = r"""
import errno, importlib.util, os, resource, shutil, signal, sys, time
spec = importlib.util.spec_from_file_location("pio", sys.argv[1]); m = importlib.util.module_from_spec(spec); sys.modules["pio"] = m; spec.loader.exec_module(m)
exec(sys.argv[2])
getattr(m, "cmd_" + sys.argv[3])(sys.argv[4:])
"""
CUT = "resource.setrlimit(resource.RLIMIT_CORE, (1, 1)); signal.signal(signal.SIGXFSZ, signal.SIG_DFL); resource.setrlimit(resource.RLIMIT_FSIZE, (2 << 20, 2 << 20))"
AFTER = "real = shutil.copyfileobj\ndef slow(a, b, n=0):\n    real(a, b, n); b.flush()\n    %s\nshutil.copyfileobj = slow"
HALF = re.compile(r"\.nyx-[0-9a-f]{24}\.part")


def sha(p):
    return hashlib.sha256(pathlib.Path(p).read_bytes()).hexdigest()


class Two(Room):
    """a home and a folder on another disk"""
    def __enter__(self):
        super().__enter__()
        self.ext = None
        for d in ("/dev/shm", "/tmp", os.environ.get("XDG_RUNTIME_DIR", ""), "/var/tmp", os.path.expanduser("~")):
            if d and os.path.isdir(d) and os.access(d, os.W_OK) and os.stat(d).st_dev != os.stat(self.home).st_dev:
                self.ext = pathlib.Path(tempfile.mkdtemp(prefix="t0229ext-", dir=d)); break
        self.keep = {n: sha(self.throw(n, 90 + i)) for i, n in enumerate(("one.png", "two.png"))}
        return self

    def __exit__(self, *a):
        for d in [self.ext] if self.ext else []:
            for f in [d, *d.rglob("*")]:
                if f.is_dir() and not f.is_symlink():
                    f.chmod(0o755)
            shutil.rmtree(d, ignore_errors=True)
        super().__exit__(*a)

    def big(self, where, name="big.png", mb=6):
        f = self.throw(name, 60, where)
        f.write_bytes(f.read_bytes() + os.urandom(mb << 20)); os.utime(f, (1700000000, 1700000000))
        return sha(f)

    def drive(self, code, verb, *a, wait=True):
        env = {"HOME": str(self.home), "XDG_DATA_HOME": str(self.home / ".local/share"), "PATH": os.environ["PATH"], "LANG": "C.UTF-8", "PYTHONDONTWRITEBYTECODE": "1"}
        p = subprocess.Popen([sys.executable, "-c", DRIVER, str(QS / "photos-io.py"), code, verb, *map(str, a)], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        if not wait:
            return p
        o, e = p.communicate(timeout=50)
        try:
            return dict(json.loads(o.strip().splitlines()[-1]), rc=p.returncode)
        except (ValueError, IndexError):
            return {"rc": p.returncode, "_err": e[-300:]}

    def id(self, name):
        return next((i for i in self.ids() if i.endswith("/" + name)), "")

    def still(self, name, h, what):
        """the picture is in the bin under its name, byte for byte, listed, with its note; and so are the others"""
        f = self.bin / "files" / name
        good = f.is_file() and sha(f) == h and (self.bin / "info" / (name + ".trashinfo")).exists() and self.id(name) != ""
        ok(good, what + ": it is still in the bin, whole and listed", sorted(os.listdir(self.bin / "files")))
        others = {n: sha(self.bin / "files" / n) for n in self.keep if (self.bin / "files" / n).exists()}
        ok(others == self.keep, what + ": and the others are what they were")


def why(a):
    return [x.get("why") for x in a.get("left", [])] if a.get("restored", a.get("purged")) == 0 else a


with Two() as r:
    shut = r.home / "media"; shut.mkdir(); h = r.big(shut / "Stick/DCIM/big.png"); shut.chmod(0o555)
    a = r.io("restore", r.id("big.png"))
    ok(why(a) == ["away"], "the drive is out: said as that", a); r.still("big.png", h, "the drive is out")
    ok(a.get("refused") == 1 and [x.get("id", "").partition("/")[2] for x in a.get("left", [])] == ["big.png"], "and which picture it was", a)
    shut.chmod(0o755)

with Two() as r:
    spot = r.home / "my drive"; spot.mkdir(); h = r.big(spot / "DCIM/big.png")
    tab, mnt = r.home / "fstab", r.home / "mounts"
    tab.write_text("# a line\nUUID=1 / ext4 defaults 0 1\nUUID=2 %s ext4 noauto 0 2\nUUID=3 none swap sw 0 0\n" % str(spot).replace(" ", "\\040")); mnt.write_text("/dev/a / ext4 rw 0 0\n")
    a = r.drive("m.FSTAB, m.MOUNTS = %r, %r" % (str(tab), str(mnt)), "restore", r.id("big.png"))
    ok(why(a) == ["away"] and not list(spot.iterdir()), "a drive that is not mounted: nothing is put into its empty folder", a); r.still("big.png", h, "a drive that is not mounted")
    mnt.write_text("/dev/a / ext4 rw 0 0\n/dev/b %s ext4 rw 0 0\n" % str(spot).replace(" ", "\\040"))
    a = r.drive("m.FSTAB, m.MOUNTS = %r, %r" % (str(tab), str(mnt)), "restore", r.id("big.png"))
    ok(a.get("restored") == 1 and sha(spot / "DCIM/big.png") == h, "and once it is mounted the picture goes back", a)

with Two() as r:
    d = r.home / "locked"; d.mkdir(); h = r.big(d / "big.png"); d.chmod(0o555)
    a = r.io("restore", r.id("big.png")); d.chmod(0o755)
    ok(why(a) == ["denied"], "a folder that must not be changed: said as that", a); r.still("big.png", h, "a folder that must not be changed")
    (r.bin / "files").chmod(0o555); b = r.io("purge", r.id("big.png")); c = r.io("restore", r.id("big.png")); (r.bin / "files").chmod(0o700)
    ok(why(b) == ["denied"] and why(c) == ["denied"], "a bin that must not be changed: said as that, for good and back alike", (b, c)); r.still("big.png", h, "a bin that must not be changed")
    one = r.id("big.png"); (r.bin / "files").chmod(0); b = r.io("restore", one); (r.bin / "files").chmod(0o700)
    ok(why(b) == ["bin"], "a bin that cannot be read is not called a changed picture", b); r.still("big.png", h, "a bin that cannot be read")
    shutil.move(r.bin, r.home / "away-bin"); b = r.io("restore", one); shutil.move(r.home / "away-bin", r.bin)
    ok(why(b) == ["changed"], "no bin at all: the picture is gone from it", b)
    a = r.io("restore", one, r.id("one.png"), "x/none.png")
    ok(a.get("restored") == 2 and [x["why"] for x in a.get("left", [])] == ["changed"], "several at once: what can go back goes, the rest is named", a)

with Two() as r:                             # ended between taking the entry and finishing with it
    h = r.big(r.home / "Pictures/big.png")
    for verb in ("restore", "purge"):
        a = r.drive("real = os.rename\ndef rename(a, b, **k):\n    real(a, b, **k)\n    if str(b).startswith('.nyx-'): os.kill(os.getpid(), 9)\nos.rename = rename", verb, r.id("big.png"))
        ok(a["rc"] == -9 and not (r.bin / "files/big.png").exists(), verb + ": ended at the worst moment", a)
        r.still("big.png", h, verb + ": ended at the worst moment") if r.ids() else ok(False, verb + ": the bin is listed again")
    f = r.bin / "files"; os.rename(f / "big.png", f / (".nyx-" + "0a" * 12)) if (f / "big.png").exists() else None
    r.ids(); r.still("big.png", h, "one left nameless by an earlier build")
    if (f / "big.png").exists():
        os.rename(f / "big.png", f / (".nyx-" + "0a" * 12)); os.rename(f / "one.png", f / (".nyx-" + "0b" * 12)); r.ids()
        ok(sorted(n for n in os.listdir(f) if n.startswith(".")) == [".nyx-" + "0a" * 12, ".nyx-" + "0b" * 12], "two nameless ones without a mark: nobody guesses which is which", os.listdir(f))

with Two() as r:
    if r.ext is None:
        print("  SKIPPED, not passed: there is no second disk here, so no picture was put back onto one")
    else:
        there = r.ext / "DCIM"; there.mkdir(); mine = there / (".nyx-" + "ab" * 12 + ".part"); mine.write_bytes(b"not ours")
        h = r.big(there / "big.png"); old = r.id("big.png")
        a = r.drive(CUT, "restore", old)
        parts = [n for n in os.listdir(there) if HALF.fullmatch(n) and n != mine.name]
        ok(a["rc"] == -signal.SIGXFSZ, "the helper is killed in the middle of the copy", a)
        ok(sorted(os.listdir(there)) == sorted([mine.name, *parts]) and len(parts) == 1, "no half picture has a picture's name", os.listdir(there))
        ok(r.id("big.png") == old, "the bin shows the very same entry as before"); r.still("big.png", h, "killed in the middle")
        ok(os.listdir(there) == [mine.name], "the half copy is cleared the next time, a file nobody wrote down is not", os.listdir(there))
        for what, code in (("no room, seen before", "os.statvfs = lambda p: type('V', (), dict(f_blocks=100, f_bavail=1, f_frsize=4096))()"),
                           ("no room, met on the way", "def full(a, b, n=0):\n    b.write(a.read(99999)); b.flush(); raise OSError(errno.ENOSPC, 'full')\nshutil.copyfileobj = full")):
            a = r.drive(code, "restore", r.id("big.png"))
            ok(why(a) == ["room"] and os.listdir(there) == [mine.name], what + ": said as that, nothing left there", (a, os.listdir(there))); r.still("big.png", h, what)
        there.chmod(0o555); a = r.io("restore", r.id("big.png")); there.chmod(0o755)
        ok(why(a) == ["denied"], "another disk that must not be changed: said as that", a); r.still("big.png", h, "another disk that must not be changed")
        # the picture in the bin becomes another one while it is copied
        swap = "os.unlink(%r); open(%r, 'wb').write(b'another')" % ((str(r.bin / "files/big.png"),) * 2)
        save = r.home / "save.png"; shutil.copy2(r.bin / "files/big.png", save)
        a = r.drive(AFTER % swap, "restore", r.id("big.png"))
        ok(why(a) == ["changed"] and os.listdir(there) == [mine.name] and (r.bin / "files/big.png").read_bytes() == b"another", "it became another one meanwhile: neither is touched", (a, os.listdir(there)))
        shutil.copy2(save, r.bin / "files/big.png")
        # looked at while it is copied; and its place is taken meanwhile
        p = r.drive(AFTER % ("open(%r, 'wb').write(b'mine'); time.sleep(3)" % str(there / "big.png")), "restore", r.id("big.png"), wait=False)
        t = time.time()
        while time.time() - t < 20 and not (there / "big.png").exists():
            time.sleep(0.02)
        listed, parts = r.id("big.png"), [n for n in os.listdir(there) if HALF.fullmatch(n) and n != mine.name]
        ok(p.poll() is None and listed != "" and len(parts) == 1, "while it is copied it is still listed, and nobody clears the copy away", (p.poll(), listed, parts))
        a = json.loads(p.communicate(timeout=40)[0].strip().splitlines()[-1])
        got = there / "big (2).png"
        ok(a.get("restored") == 1 and a.get("paths") == [str(got)] and sha(got) == h and (there / "big.png").read_bytes() == b"mine", "it goes beside a file that took its place, never over it", a)
        ok(int(got.stat().st_mtime) == 1700000000, "with its own time")
        ok(sorted(os.listdir(r.bin / "files")) == ["one.png", "two.png"] and sorted(os.listdir(r.bin / "info")) == ["one.png.trashinfo", "two.png.trashinfo"], "and only then it leaves the bin, note and all", os.listdir(r.bin / "files"))
        ok(sorted(os.listdir(there)) == sorted([mine.name, "big.png", "big (2).png"]), "nothing else is left there", os.listdir(there))
        os.symlink("/nowhere/x.png", r.bin / "files/link.png"); (r.bin / "info/link.png.trashinfo").write_text("[Trash Info]\nPath=%s\nDeletionDate=2026-12-25T10:00:00\n" % (there / "link.png"))
        a = r.io("restore", r.id("link.png"))
        ok(a.get("restored") == 1 and os.path.islink(there / "link.png") and os.readlink(there / "link.png") == "/nowhere/x.png", "a link goes back as a link", a)

with Two() as r:                             # one disk, mounted twice: the rename is refused although it is the same disk
    h = r.big(r.home / "Pictures/big.png")
    a = r.drive("f = m._viewer_io()._files_io(); real = getattr(f, '_rename_noreplace')\ndef once(a, b):\n    if str(a).startswith('/proc'): raise OSError(errno.EXDEV, 'x')\n    return real(a, b)\nf._rename_noreplace = once", "restore", r.id("big.png"))
    ok(a.get("restored") == 1 and sha(r.home / "Pictures/big.png") == h and sorted(os.listdir(r.bin / "files")) == ["one.png", "two.png"], "one disk mounted twice: copied, then out of the bin", a)

print("test_t0229_bin_exact: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
sys.exit(1 if BAD else 0)
