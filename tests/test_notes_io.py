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
print("FAILS", fails)
sys.exit(1 if fails else 0)
