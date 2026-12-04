#!/usr/bin/env python3
"""Backend tests for notes-io.py (create, index, pin, move, patch, append, find, lock, export, images, atomic writes).
Run with HOME pointing at a SCRATCH dir (never the owner's real notes):

    HOME=<scratch> python3 tests/test_notes_io.py <worktree>
"""
import json
import os
import struct
import subprocess
import sys
import zlib

WT = sys.argv[1]
HOME = os.environ["HOME"]
assert "/scratch/" in HOME, "refusing to run outside a scratch HOME"
ROOT = os.path.join(HOME, ".config/nyxus/notes")
fails = 0


def io(*a):
    r = subprocess.run([sys.executable, os.path.join(WT, "notes-io.py"), *a], capture_output=True, text=True,
                       env=os.environ, cwd=WT)
    assert r.returncode == 0, (a, r.stderr)
    o = r.stdout.strip()
    return json.loads(o) if o[:1] in "{[" else o


def check(name, cond, extra=""):
    global fails
    print(("PASS " if cond else "FAIL ") + name + ((" " + str(extra)) if (extra and not cond) else ""))
    fails += 0 if cond else 1


def png(path):
    def ch(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    raw = (b"\x00" + b"\xff\x00\x00\xff" * 2) * 2
    data = b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 2, 2, 8, 6, 0, 0, 0)) + \
        ch(b"IDAT", zlib.compress(raw)) + ch(b"IEND", b"")
    open(path, "wb").write(data)


a = io("create", "Notes", "--name", "alpha.md", "--text-uri", "# Alpha plan\n\n- [ ] one\n- [x] two\n#work #ideas\nhello [[Beta]]\n")
check("create returns a path inside the store", a.startswith(ROOT), a)
check("create twice with a name does not overwrite", io("create", "Notes", "--name", "alpha.md", "--text-uri", "X") == a
      and "Alpha plan" in open(a).read())
b = io("create", "Projects", "--name", "Beta.md", "--text-uri", "# Beta\nsecond note about kites\n")
check("create in a folder", os.path.dirname(b).endswith("Projects"))
idx = {r["name"]: r for r in io("index")}
check("index lists both with bodies", set(idx) == {"alpha.md", "Beta.md"} and "kites" in idx["Beta.md"]["body"])
check("index folder/book", idx["Beta.md"]["book"] == "Projects" and idx["alpha.md"]["book"] == "Notes")
check("title from the heading", idx["alpha.md"]["title"] == "Alpha plan", idx["alpha.md"]["title"])
io("pin", a, "1")
check("pin persists", {r["name"]: r for r in io("index")}["alpha.md"]["pinned"] is True)
io("pin", a, "0")
check("unpin persists", {r["name"]: r for r in io("index")}["alpha.md"]["pinned"] is False)
m = io("move", b, "Notes")
check("move to another folder", (m.get("ok") if isinstance(m, dict) else True) and
      any(r["name"] == "Beta.md" and r["book"] == "Notes" for r in io("index")), m)
bb = os.path.join(ROOT, "Beta.md")
f = io("find", a, "two")
check("find in a note", f.get("count") == 1 and f["offsets"], f)
before = open(a).read()
from urllib.parse import quote as q
r = io("patch", a, "2", q("- [ ] one"), q("- [x] one"))
after = open(a).read()
check("patch toggles exactly the checklist line", "- [x] one" in after and after.replace("- [x] one", "- [ ] one") == before, r)
r = io("patch", a, "2", q("- [ ] one"), q("- [x] zzz"))
check("patch refuses a stale line", open(a).read() == after and r.get("stale"), r)
io("append", a, q("- [ ] appended item"))
check("append adds a line, keeps the rest", open(a).read().startswith(after.rstrip("\n")) and "appended item" in open(a).read())
l = io("lock", a)
check("lock marks the note", open(a).read().startswith("NYXUS-NOTE-LOCK-v1\n"), l)
e = io("export", a, "md")
check("locked note is not exported", isinstance(e, dict) and e.get("ok") is False, e)
io("unlock", a)
check("unlock restores the text", "Alpha plan" in open(a).read() and not open(a).read().startswith("NYXUS-NOTE"))
dst = os.path.join(HOME, "scratch/export-out")
os.makedirs(dst, exist_ok=True)
for fmt in ("md", "txt", "pdf"):
    e = io("export", a, fmt, dst)
    check("export " + fmt, e.get("ok") and os.path.getsize(e["path"]) > 20, e)
e2 = io("export", a, "md", dst)
e3 = io("export", a, "md", dst)
check("export never overwrites", e2["path"] != e3["path"], (e2, e3))
png(os.path.join(HOME, "scratch/pic.png"))
im = io("addimage", a, os.path.join(HOME, "scratch/pic.png"))
check("addimage stores a copy under _media", im.get("ok") and os.path.exists(os.path.join(ROOT, im["rel"])) and im["rel"].startswith("_media/"), im)
bad = os.path.join(HOME, "scratch/notapic.png")
open(bad, "w").write("not an image")
check("addimage refuses a non-picture", io("addimage", a, bad).get("ok") is False)
check("export with a picture still works (pdf)", io("export", a, "pdf", dst).get("ok"))
# atomicity: no .tmp left behind, no partial file after many writes
for i in range(30):
    io("append", a, q("- [ ] n%d" % i))
left = [x for x in os.listdir(os.path.dirname(a)) if x.endswith(".tmp") or x.startswith(".")]
check("no temp files left after 30 writes", all(not x.endswith(".tmp") for x in left), left)
check("all 30 appends present", all(("n%d" % i) in open(a).read() for i in range(30)))

# crash drafts: a 0700 folder, 0600 files, never emptied by prep; recover-draft keeps BOTH texts
import stat  # noqa: E402
DR = os.path.join(HOME, ".config/nyxus/notes-drafts")
dp = os.path.join(DR, "notes-draft-abc.txt")
r = io("draft-prep", dp, os.path.join(DR, "spell-in.txt"))
check("draft-prep ok", r.get("ok"), r)
check("drafts folder is 0700", stat.S_IMODE(os.stat(DR).st_mode) == 0o700, oct(os.stat(DR).st_mode))
check("draft and spell files are 0600", all(stat.S_IMODE(os.stat(os.path.join(DR, f)).st_mode) == 0o600
                                             for f in ("notes-draft-abc.txt", "spell-in.txt")))
open(dp, "w").write(a + "\nnyxus-draft-base 3:abc\n# Alpha plan\nTYPED-BEFORE-CRASH\n")
os.chmod(dp, 0o644)
io("draft-prep", dp)
check("draft-prep never empties an existing draft", "TYPED-BEFORE-CRASH" in open(dp).read())
check("draft-prep tightens an old 0644 draft to 0600", stat.S_IMODE(os.stat(dp).st_mode) == 0o600)
check("draft-prep refuses a path outside the drafts folder",
      subprocess.run([sys.executable, os.path.join(WT, "notes-io.py"), "draft-prep", os.path.join(HOME, "x.txt")],
                     capture_output=True, text=True, env=os.environ, cwd=WT).returncode != 0
      and not os.path.exists(os.path.join(HOME, "x.txt")))
rd = io("draft-read", dp)
check("draft-read returns note, base and text fresh from disk", rd.get("ok") and rd["note"] == a and rd["base"] == "3:abc"
      and rd["body"] == "# Alpha plan\nTYPED-BEFORE-CRASH\n", rd)
check("draft-read of a missing draft is an empty answer, not an error",
      io("draft-read", os.path.join(DR, "notes-draft-none.txt")) == {"ok": True, "note": "", "base": None, "body": ""})
orig = open(a).read()
rv = io("recover-draft", dp, "Notes", q(" (recovered)"))
check("recover-draft makes a separate note", rv.get("ok") and os.path.isfile(rv["path"]) and rv["path"] != a, rv)
check("the recovered note holds the draft text with a marked title",
      open(rv["path"]).read() == "# Alpha plan (recovered)\nTYPED-BEFORE-CRASH\n", open(rv["path"]).read())
check("the original note is untouched", open(a).read() == orig)
check("the draft is emptied in place, still 0600", open(dp).read() == "" and stat.S_IMODE(os.stat(dp).st_mode) == 0o600)
check("recover-draft names the original note", rv.get("note") == a, rv)
bdraft = os.path.join(DR, "notes-draft-b.txt")
open(bdraft, "w").write(b + "\nnyxus-draft-base 1:0\n# Beta\nIN-A-FOLDER\n")
rb = io("recover-draft", bdraft, "Notes", q(" (recovered)"))
check("the recovered note lands in the original note's folder", rb.get("ok") and os.path.dirname(rb["path"]) == os.path.dirname(b), rb)
check("the banner title is plain words (no heading marks)", rv.get("title") == "Alpha plan (recovered)", rv)
check("an empty draft is refused (nothing to keep, nothing made)", io("recover-draft", dp, "Notes").get("ok") is False)
open(dp, "w").write(a + "\nnyxus-draft-base 3:abc\nSECOND\n")
rv2 = io("recover-draft", dp, "Notes", q(" (recovered)"))
check("a second recovery never overwrites the first", rv2.get("ok") and rv2["path"] != rv["path"]
      and open(rv["path"]).read().endswith("TYPED-BEFORE-CRASH\n"), rv2)
open(dp, "w").write("x\nkept")
check("draft-clear empties a draft", io("draft-clear", dp).get("ok") and open(dp).read() == ""
      and stat.S_IMODE(os.stat(dp).st_mode) == 0o600)
print("FAILS", fails)
sys.exit(1 if fails else 0)
