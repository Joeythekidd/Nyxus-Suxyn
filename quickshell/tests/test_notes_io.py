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

# Q-020c: a draft is NEVER skipped and overwritten (D6), and never stranded when its note is gone (D7)
import glob  # noqa: E402
import shutil  # noqa: E402


def jsname(paths):
    """draftPathFor() exactly as Notes.qml computes it (run in node when present, else the same arithmetic)."""
    js = ("var h=5381;for(var i=0;i<p.length;i++)h=((h*33)^p.charCodeAt(i))>>>0;")
    node = shutil.which("node")
    if node:
        src = "var a=JSON.parse(process.argv[1]);console.log(JSON.stringify(a.map(function(p){" + js + \
              "return 'notes-draft-'+h.toString(16)+'.txt';})))"
        r = subprocess.run([node, "-e", src, json.dumps(paths)], capture_output=True, text=True)
        assert r.returncode == 0, r.stderr
        return json.loads(r.stdout)
    out = []
    for p in paths:
        h, u = 5381, p.encode("utf-16-le", "surrogatepass")
        for i in range(0, len(u), 2):
            h = ((h * 33) & 0xFFFFFFFF) ^ (u[i] | (u[i + 1] << 8))
        out.append("notes-draft-%x.txt" % h)
    return out


def recs(folder):
    return sorted(glob.glob(os.path.join(folder, "*(recovered*")))


def dwrite(name, note, body, base="1:0"):
    p = os.path.join(DR, name)
    open(p, "w").write(note + "\n" + ("nyxus-draft-base " + base + "\n" if base is not None else "") + body)
    os.chmod(p, 0o600)
    return p


SUF = q(" (recovered)")
c = io("create", "Ideas", "--name", "Kites.md", "--text-uri", "# Kites\nbox kite\n")
cdir = os.path.dirname(c)
odd = os.path.join(cdir, "Café ☕ list.md")                     # (made outside Notes: create() keeps names ASCII)
open(odd, "w").write("# Café\n")
names = jsname([c, odd])
s1 = io("draft-slot", c, "Notes", SUF)
check("draft-slot names the same draft file as Notes.qml draftPathFor (node)", s1.get("ok")
      and os.path.basename(s1["path"]) == names[0] and s1["recovered"] == [], (s1, names))
s2 = io("draft-slot", odd, "Notes", SUF)
check("draft-slot / draftPathFor agree on a non-ASCII name (UTF-16 units)", os.path.basename(s2["path"]) == names[1],
      (s2, names))
check("the chosen draft is made 0600 before anything is written", stat.S_IMODE(os.stat(s1["path"]).st_mode) == 0o600)

# D6 repro (verifier mkdraft badpath): the header names another note -> kept as a (recovered) note, then reused
prim = s1["path"]
dwrite(os.path.basename(prim), c + ".corrupt", "CORRUPT-PATH-TEXT keep me\n")
r6 = io("draft-slot", c, "Notes", SUF)
check("D6: a draft whose header names another note is kept as a (recovered) note", r6.get("ok") and len(r6["recovered"]) == 1
      and open(r6["recovered"][0]["path"]).read() == "CORRUPT-PATH-TEXT keep me (recovered)\n", r6)
check("D6: the recovered note is next to the note, named after it", r6["recovered"] and
      os.path.basename(r6["recovered"][0]["path"]) == "Kites (recovered).md", r6)
check("D6: only then is the file handed to the note (emptied)", r6["path"] == prim and open(prim).read() == "", r6)
check("D6: asking again makes nothing twice", io("draft-slot", c, "Notes", SUF)["recovered"] == []
      and len(recs(cdir)) == 1)

# D6 variant: keeping it fails (folder not writable) -> the draft stays untouched and the note gets another file
dwrite(os.path.basename(prim), c + ".corrupt", "CANNOT-KEEP-YET\n")
gone = os.path.join(HOME, "nowhere-note.md")                      # header outside the store -> the Notes folder
nd = ROOT
os.chmod(cdir, 0o500)
os.chmod(nd, 0o500)
try:
    rf = io("draft-slot", c, "Notes", SUF)
finally:
    os.chmod(cdir, 0o755)
    os.chmod(nd, 0o755)
check("D6: when the recovered note cannot be written the draft is left exactly as it is", rf.get("ok") and rf["failed"]
      and "CANNOT-KEEP-YET" in open(prim).read() and rf["path"] != prim and rf["path"].endswith("-2.txt"), rf)
r6b = io("draft-scan", "Notes", SUF)
check("D6: the start-up scan keeps it once the folder is writable again", len(r6b["recovered"]) == 1
      and open(prim).read() == "" and any("CANNOT-KEEP-YET" in open(f).read() for f in recs(cdir)), r6b)

# a real 32-bit draft-name collision between two existing notes
seen, pair = {}, None
rnd = __import__("random").Random(7)
for i in range(2000000):                                          # birthday search: ~80k names on average
    pth = os.path.join(cdir, "".join(rnd.choice("abcdefghijklmnopqrstuvwxyz") for _k in range(rnd.randint(4, 9))) + ".md")
    u = pth.encode("utf-16-le")
    hh = 5381
    for k in range(0, len(u), 2):
        hh = ((hh * 33) & 0xFFFFFFFF) ^ (u[k] | (u[k + 1] << 8))
    if hh in seen and seen[hh] != pth:
        pair = (seen[hh], pth)
        break
    seen[hh] = pth
check("found two note paths with the same draft name", pair is not None)
x, y = pair
open(x, "w").write("# X\n")
open(y, "w").write("# Y\n")
check("node agrees the two names collide", len(set(jsname([x, y]))) == 1)
sx = io("draft-slot", x, "Notes", SUF)
dwrite(os.path.basename(sx["path"]), x, "X-UNSAVED\n")
sy = io("draft-slot", y, "Notes", SUF)
check("collision: the second note gets a different draft file", sy.get("ok") and sy["path"] != sx["path"]
      and sy["path"].endswith("-2.txt") and sy["recovered"] == [], sy)
check("collision: the first note's unsaved text is untouched", open(sx["path"]).read().endswith("X-UNSAVED\n"))
dwrite(os.path.basename(sy["path"]), y, "Y-UNSAVED\n")
rx, ry = io("draft-read-for", x), io("draft-read-for", y)
check("collision: each note reads back its own draft", rx["body"] == "X-UNSAVED\n" and ry["body"] == "Y-UNSAVED\n"
      and rx["path"] == sx["path"] and ry["path"] == sy["path"], (rx, ry))
check("collision: the second note keeps its -2 file when asked again", io("draft-slot", y, "Notes", SUF)["path"] == sy["path"])
before = recs(cdir)
check("collision: the start-up scan leaves both live drafts alone", io("draft-scan", "Notes", SUF)["recovered"] == []
      and recs(cdir) == before and open(sx["path"]).read().endswith("X-UNSAVED\n"))
io("draft-clear", sx["path"])
io("draft-clear", sy["path"])

# D7: two drafts at once whose notes are gone (renamed / deleted outside Notes after a crash)
g = io("create", "Notes", "--name", "Groceries.md", "--text-uri", "# Groceries\n")
w = io("create", "Work", "--name", "Standup.md", "--text-uri", "# Standup\n")
gs, ws = io("draft-slot", g, "Notes", SUF), io("draft-slot", w, "Notes", SUF)
dwrite(os.path.basename(gs["path"]), g, "# Groceries\nRENAME-LOST-gg\n")
dwrite(os.path.basename(ws["path"]), w, "# Standup\nDELETE-LOST-dd\n")
os.rename(g, g.replace("Groceries.md", "Groceries-renamed.md"))
os.rename(w, os.path.join(HOME, "standup-moved-out.md"))          # gone from the store (as if deleted)
# a draft whose note exists and matches: the normal restore must still get it
good = dwrite(os.path.basename(io("draft-slot", a, "Notes", SUF)["path"]), a, "# Alpha plan\nNORMAL-RESTORE\n")
# a corrupt header with an empty body: no junk note
junk = dwrite("notes-draft-deadbeef.txt", "\x00garbage-line", "", base=None)
n0 = len(recs(os.path.dirname(g))) + len(recs(os.path.dirname(w)))
r7 = io("draft-scan", "Notes", SUF)
texts = sorted(open(t["path"]).read() for t in r7["recovered"])
check("D7: both stranded drafts become (recovered) notes in one scan", r7.get("ok") and len(r7["recovered"]) == 2
      and texts == ["# Groceries (recovered)\nRENAME-LOST-gg\n", "# Standup (recovered)\nDELETE-LOST-dd\n"], r7)
check("D7: the stranded drafts are emptied only after that", open(gs["path"]).read() == "" and open(ws["path"]).read() == "")
check("D7: a draft for a note that exists and matches is left for the normal restore",
      open(good).read().endswith("NORMAL-RESTORE\n") and io("draft-read-for", a)["body"] == "# Alpha plan\nNORMAL-RESTORE\n")
check("D7: a corrupt header with an empty body makes no junk note",
      not any(t["path"].endswith("note (recovered).txt") for t in r7["recovered"]) and os.path.exists(junk))
r7b = io("draft-scan", "Notes", SUF)
n1 = len(recs(os.path.dirname(g))) + len(recs(os.path.dirname(w)))
check("D7: a second start makes no duplicates", r7b["recovered"] == [] and n1 == n0 + 2, (r7b, n0, n1))

# crash between writing the recovered note and emptying the draft: the next scan reuses it, never a second copy
odraft = dwrite("notes-draft-1.txt", os.path.join(ROOT, "Vanished.md"), "# Vanished\nHALF-DONE\n")
first = io("draft-scan", "Notes", SUF)["recovered"]
open(odraft, "w").write(os.path.join(ROOT, "Vanished.md") + "\nnyxus-draft-base 1:0\n# Vanished\nHALF-DONE\n")
again = io("draft-scan", "Notes", SUF)["recovered"]
check("idempotent after a crash mid-recovery: the same note is reused", len(first) == 1 and len(again) == 1
      and again[0]["path"] == first[0]["path"] and open(odraft).read() == ""
      and not glob.glob(os.path.join(ROOT, "Vanished (recovered 2)*")), (first, again))

# a second draft of the SAME note (e.g. left in a -2 file) is kept as a note, never dropped
s5 = io("draft-slot", c, "Notes", SUF)
dwrite(os.path.basename(s5["path"]), c, "# Kites\nMAIN-DRAFT\n")
extra = dwrite(os.path.basename(s5["path"])[:-4] + "-3.txt", c, "# Kites\nSECOND-DRAFT\n")
r5 = io("draft-slot", c, "Notes", SUF)
check("a second draft of the same note is kept as a (recovered) note; the first stays the note's draft",
      r5["path"] == s5["path"] and len(r5["recovered"]) == 1 and "SECOND-DRAFT" in open(r5["recovered"][0]["path"]).read()
      and open(extra).read() == "" and open(s5["path"]).read().endswith("MAIN-DRAFT\n"), r5)
check("a non-ASCII note name survives in the recovered file name", (lambda r: r.get("ok") and
      os.path.basename(r["path"]) == "Café - list (recovered).md")(io("recover-draft", dwrite("notes-draft-2.txt", odd + ".bad", "x\n"), "Notes", SUF)))
outside = os.path.join(HOME, "outside-secret.txt")
open(outside, "w").write(os.path.join(ROOT, "Nope.md") + "\nnyxus-draft-base 1:0\nOUTSIDE-TEXT\n")
os.symlink(outside, os.path.join(DR, "notes-draft-feed.txt"))
rl = io("draft-scan", "Notes", SUF)
check("draft-scan never follows a link out of the folder", rl["recovered"] == [] and "OUTSIDE-TEXT" in open(outside).read(), rl)
# D8-notes: a killed write's leftover hidden tmp file is MOVED (never deleted) once its PID is gone and it is over a minute old
import time
os.makedirs(os.path.join(ROOT, "Ideas"), exist_ok=True)
dead = subprocess.Popen([sys.executable, "-c", "pass"]); dead.wait()
stale = os.path.join(ROOT, "Ideas", ".Kites (recovered).md.tmp%d" % dead.pid)
fresh = os.path.join(ROOT, "Ideas", ".Fresh.md.tmp%d" % dead.pid)
alive = os.path.join(ROOT, "Ideas", ".Alive.md.tmp%d" % os.getpid())
dstale = os.path.join(DR, ".notes-draft-9.txt.tmp%d" % dead.pid)
for f, t in ((stale, "STALE-TMP-TEXT"), (fresh, "FRESH"), (alive, "ALIVE"), (dstale, "DRAFT-TMP-TEXT")):
    open(f, "w").write(t)
old = time.time() - 600
for f in (stale, alive, dstale):
    os.utime(f, (old, old))
rs = io("draft-scan", "Notes", SUF)
q = os.path.join(ROOT, ".quarantine", os.path.basename(stale))
check("stale tmp (dead PID, >1 min) is moved to .quarantine with its text, not deleted",
      not os.path.exists(stale) and os.path.isfile(q) and open(q).read() == "STALE-TMP-TEXT" and os.path.basename(stale) in rs["swept"], rs)
check("a draft-folder tmp is quarantined too", not os.path.exists(dstale) and
      open(os.path.join(DR, ".quarantine", os.path.basename(dstale))).read() == "DRAFT-TMP-TEXT")
check("a fresh tmp and a tmp of a live PID are left alone", os.path.exists(fresh) and os.path.exists(alive))
open(stale, "w").write("SECOND"); os.utime(stale, (old, old))
io("draft-scan", "Notes", SUF)
check("a second tmp with the same name never overwrites the quarantined one", open(q).read() == "STALE-TMP-TEXT"
      and open(q + ".1").read() == "SECOND")
check("quarantine folder is hidden from the note list", all(".quarantine" not in json.dumps(x) for x in [io("list", "Notes")]))

# ── Q-020d ──
def dn(n):                      # a note's own draft file name (same hash as the window)
    u = n.encode("utf-16-le", "surrogatepass"); h = 5381
    for i in range(0, len(u), 2): h = ((h * 33) & 0xFFFFFFFF) ^ (u[i] | (u[i + 1] << 8))
    return os.path.join(DR, "notes-draft-%x.txt" % h)
tn = io("create", "Notes", "--name", "Trashme.md", "--text-uri", "# Trash me\nthrowaway\n")
other = io("create", "Notes", "--name", "Keep.md", "--text-uri", "# Keep\nstay\n")
open(dn(tn), "w").write(tn + "\nnyxus-draft-base 1:0\n# Trash me\nTYPED-AFTER\n")
open(dn(other), "w").write(other + "\nnyxus-draft-base 1:0\n# Keep\nKEEP-DRAFT\n")
check("Q-020d trash succeeds", io("trash", tn).get("ok") is True and not os.path.exists(tn))
check("Q-020d trash empties THAT note's draft only", open(dn(tn)).read() == "" and "KEEP-DRAFT" in open(dn(other)).read())
rs = io("draft-scan", "Notes", SUF)
check("Q-020d a trashed note is not brought back as (recovered)", rs["recovered"] == [] and
      not any("Trash me" in n for r, d, fs in os.walk(ROOT) for n in fs), rs)
# odd hidden names never kill draft-scan
for nm in (".x.tmp" + "9" * 30, ".y.tmp" + "9" * 12 + "-1"):
    open(os.path.join(ROOT, nm), "w").write("odd"); open(os.path.join(DR, nm), "w").write("odd")
r = subprocess.run([sys.executable, os.path.join(WT, "notes-io.py"), "draft-scan", "Notes", SUF], capture_output=True, text=True, env=os.environ, cwd=WT)
check("Q-020d draft-scan survives .x.tmp<huge pid> names", r.returncode == 0 and json.loads(r.stdout).get("ok") is True, r.stderr[-300:])
# the failure reason is named: a symlinked draft slot (never followed) on a note being opened
sn = io("create", "Notes", "--name", "Sym.md", "--text-uri", "# Sym\n")
tgt = os.path.join(HOME, "slot-target.txt"); open(tgt, "w").write(sn + "\nnyxus-draft-base 1:0\n# Sym\nSYM\n")
os.symlink(tgt, dn(sn))
rs = io("draft-slot", sn, "Notes", SUF)
check("Q-020d a symlinked draft slot is reported with reason symlink", any(f.get("reason") == "symlink" for f in rs.get("failed", [])), rs)
check("Q-020d the symlink target text is untouched", "SYM" in open(tgt).read())
print("FAILS", fails)
sys.exit(1 if fails else 0)
