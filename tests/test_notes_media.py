#!/usr/bin/env python3
"""notes-io pictures + attachments (audit Q1): store a COPY, caps with plain messages, magic-byte check, atomic
store (no half file under a real name after a kill), never runnable, path traversal refused, exports.
Run with HOME pointing at a SCRATCH dir (never the owner's real notes):

    HOME=<scratch> python3 tests/test_notes_media.py <worktree>
"""
import json
import os
import signal
import stat
import struct
import subprocess
import sys
import time
import zlib

WT = sys.argv[1]
HOME = os.environ["HOME"]
assert "/scratch/" in HOME, "refusing to run outside a scratch HOME"
ROOT = os.path.join(HOME, ".config/nyxus/notes")
MEDIA = os.path.join(ROOT, "_media")
SRC = os.path.join(HOME, "src")
os.makedirs(SRC, exist_ok=True)
IO = os.path.join(WT, "notes-io.py")
fails = 0


def run(*a, env=None):
    return subprocess.run([sys.executable, IO, *a], capture_output=True, text=True, env=env or os.environ, cwd=WT)


def io(*a):
    r = run(*a)
    assert r.returncode == 0, (a, r.stderr)
    o = r.stdout.strip()
    return json.loads(o) if o[:1] in "{[" else o


def check(name, cond, extra=""):
    global fails
    print(("PASS " if cond else "FAIL ") + name + ((" " + str(extra)) if (extra and not cond) else ""))
    fails += 0 if cond else 1


def png(path, w=2, h=2):
    def ch(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    raw = (b"\x00" + b"\xff\x00\x00\xff" * w) * h
    data = b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + \
        ch(b"IDAT", zlib.compress(raw)) + ch(b"IEND", b"")
    open(path, "wb").write(data)
    return path


def snapshot():
    out = set()
    for r, ds, fs in os.walk(MEDIA):
        out |= {os.path.join(r, f) for f in fs}
    return out


note = io("create", "Notes", "--name", "pics.md", "--text-uri", "# Pics\n\nbody\n")
pic = png(os.path.join(SRC, "holiday photo.png"))
orig_bytes = open(pic, "rb").read()

# ── store a copy ──
r = io("add", note, pic)
rel = r.get("rel", "")
check("add: a picture becomes a picture line", r.get("ok") and r["md"].startswith("![holiday photo](_media/") and r["pictures"] == 1, r)
check("add: the copy is inside notes/_media", os.path.isfile(os.path.join(ROOT, rel)) and rel.startswith("_media/") and "/" not in rel[7:], rel)
check("add: the copy is byte-identical and the original untouched",
      open(os.path.join(ROOT, rel), "rb").read() == orig_bytes and open(pic, "rb").read() == orig_bytes)
check("add: the copy is 0600 (never executable)", stat.S_IMODE(os.stat(os.path.join(ROOT, rel)).st_mode) == 0o600)
check("add: the note line never points at the original path", SRC not in r["md"])
r2 = io("add", note, pic)
check("add twice: a second, separate copy (no overwrite)", r2.get("ok") and r2["rel"] != rel and os.path.isfile(os.path.join(ROOT, rel)), (rel, r2))
check("add: no hidden temp left behind", not [f for f in os.listdir(MEDIA) if f.startswith(".")], os.listdir(MEDIA))

# ── attachments ──
pdf = os.path.join(SRC, "Report [final] (v2).pdf")
open(pdf, "wb").write(b"%PDF-1.4\n%fake\n")
a = io("add", note, pdf)
check("add: another file becomes an attachment line under _media/files",
      a.get("ok") and a["files"] == 1 and a["rel"].startswith("_media/files/") and a["md"].endswith("(" + a["rel"] + ")"), a)
check("attachment: brackets in the name cannot break the Markdown", a["md"].startswith("[Report (final) (v2).pdf]("), a["md"])
ang = os.path.join(SRC, "list <b>bold.csv")
open(ang, "w").write("a,b\n")
an = io("add", note, ang)
check("attachment: angle brackets never reach the Markdown as markup", an["md"].startswith("[list \u2039b\u203abold.csv]("), an["md"])
check("attachment: copy is 0600", stat.S_IMODE(os.stat(os.path.join(ROOT, a["rel"])).st_mode) == 0o600)
fake = os.path.join(SRC, "not-really.png")
open(fake, "w").write("<html>I am not a picture</html>")
fa = io("add", note, fake)
check("add: a .png that is not a picture is ATTACHED, never shown as a picture", fa.get("ok") and fa["files"] == 1 and fa["pictures"] == 0, fa)
check("addimage: a non-picture is refused with a plain message", io("addimage", note, fake).get("error", "").startswith("That is not a picture"))
sh = os.path.join(SRC, "run me.sh")
open(sh, "w").write("#!/bin/sh\necho pwned\n")
os.chmod(sh, 0o755)
af = io("addfile", note, sh)
check("addfile: a script attaches as a plain 0600 copy", af.get("ok") and stat.S_IMODE(os.stat(os.path.join(ROOT, af["rel"])).st_mode) == 0o600, af)
oc = io("opencheck", af["rel"])
check("opencheck: a script is never safe to open", oc.get("ok") and oc["safe"] is False, oc)
elf = os.path.join(SRC, "innocent.pdf")
open(elf, "wb").write(b"\x7fELF\x02\x01\x01" + b"\x00" * 40)
ae = io("addfile", note, elf)
check("opencheck: an ELF program named .pdf is refused by its bytes", io("opencheck", ae["rel"])["safe"] is False)
desk = os.path.join(SRC, "x.desktop")
open(desk, "w").write("[Desktop Entry]\nExec=sh\n")
check("opencheck: a .desktop launcher is refused", io("opencheck", io("addfile", note, desk)["rel"])["safe"] is False)
check("opencheck: a real pdf is safe", io("opencheck", a["rel"])["safe"] is True)
os.chmod(os.path.join(ROOT, a["rel"]), 0o755)
io("opencheck", a["rel"])
check("opencheck: an exec bit set from outside is stripped", stat.S_IMODE(os.stat(os.path.join(ROOT, a["rel"])).st_mode) & 0o111 == 0)

# ── path traversal / outside the store ──
secret = os.path.join(HOME, "secret.txt")
open(secret, "w").write("SECRET")
for bad in ("../secret.txt", "_media/../../../secret.txt", secret, "_media/files/../../../../secret.txt", "", "notes.md"):
    o = io("opencheck", bad)
    check("opencheck refuses %r" % bad, o.get("ok") is False and "path" not in o, o)
link = os.path.join(MEDIA, "files", "evil-link.txt")
os.symlink(secret, link)
check("opencheck refuses a link out of _media", io("opencheck", "_media/files/evil-link.txt").get("ok") is False)
mi = io("mediainfo", a["rel"], "_media/files/nope.pdf", "../secret.txt")
check("mediainfo: size for a real attachment, missing for gone/outside",
      mi[a["rel"]]["bytes"] > 0 and mi["_media/files/nope.pdf"]["missing"] and mi["../secret.txt"]["missing"], mi)
outside = os.path.join(HOME, "elsewhere.md")
open(outside, "w").write("# x\n")
r = run("add", outside, pic)
check("add refuses a note outside the notes folder", r.returncode != 0 or json.loads(r.stdout).get("ok") is False, r.stdout + r.stderr)
r = run("add", os.path.join(ROOT, "_media", "x.md"), pic)
check("add refuses a 'note' inside _media", r.returncode != 0 or json.loads(r.stdout).get("ok") is False, r.stdout)
check("add refuses a folder", io("add", note, SRC).get("ok") is False)
check("add refuses a device", io("add", note, "/dev/zero").get("ok") is False)
check("add refuses a missing file with a plain message", io("add", note, os.path.join(SRC, "gone.png")).get("error") == "That file is not there any more.")

# ── caps ──
big = os.path.join(SRC, "big.png")
with open(big, "wb") as fh:
    fh.write(open(pic, "rb").read())
    fh.truncate(61 * 1024 * 1024)
before = snapshot()
r = io("add", note, big)
check("cap: a picture over 60 MB is refused with a plain message", r.get("ok") is False and "over 60 MB" in r.get("error", ""), r)
check("cap: nothing was stored for it", snapshot() == before)
bigf = os.path.join(SRC, "big.bin")
with open(bigf, "wb") as fh:
    fh.truncate(101 * 1024 * 1024)
r = io("addfile", note, bigf)
check("cap: a file over 100 MB is refused with a plain message", r.get("ok") is False and "over 100 MB" in r.get("error", ""), r)
many = [png(os.path.join(SRC, "m%d.png" % i)) for i in range(21)]
r = io("add", note, *many)
check("cap: more than 20 files at once is refused, nothing stored", r.get("ok") is False and "up to 20" in r.get("error", "") and snapshot() == before, r)
if subprocess.run(["sh", "-c", "command -v identify"], capture_output=True).returncode == 0:
    huge = os.path.join(SRC, "wide.png")
    # 40000 x 1 header: refused by its size, never decoded
    png(huge, 1, 1)
    d = bytearray(open(huge, "rb").read())
    d[16:24] = struct.pack(">II", 40000, 1)
    d[29:33] = struct.pack(">I", zlib.crc32(bytes(d[12:29])) & 0xFFFFFFFF)
    open(huge, "wb").write(bytes(d))
    r = io("add", note, huge)
    check("cap: a picture over 30000 px a side is refused (or unreadable), never stored",
          r.get("ok") is False and snapshot() == before, r)
mixed = io("add", note, pic, os.path.join(SRC, "gone.png"), pdf)
check("a mixed drop keeps the good ones and names the bad one", mixed.get("ok") and mixed["pictures"] == 1 and mixed["files"] == 1
      and len(mixed["errors"]) == 1 and "gone.png" in mixed["errors"][0] and mixed["md"].count("\n") == 1, mixed)

# ── atomic store: a copy killed mid-way leaves no file under a real name ──
slow = os.path.join(SRC, "slow.bin")
with open(slow, "wb") as fh:
    fh.truncate(90 * 1024 * 1024)
before = snapshot()
fifo = os.path.join(SRC, "slowpipe")
p = subprocess.Popen([sys.executable, "-c", (
    "import importlib.util,sys,time,shutil\n"
    "s=importlib.util.spec_from_file_location('nio',%r); m=importlib.util.module_from_spec(s); sys.argv=['x']; s.loader.exec_module(m)\n"
    "orig=shutil.copyfileobj\n"
    "def slowcopy(r,w,n):\n"
    "    w.write(r.read(1024*1024)); w.flush(); print('MID',flush=True); time.sleep(30)\n"
    "shutil.copyfileobj=slowcopy\n"
    "m._many(%r,[%r],'file')\n") % (IO, note, slow)], cwd=WT, stdout=subprocess.PIPE, text=True, env=os.environ)
line = p.stdout.readline()
os.kill(p.pid, signal.SIGKILL)
p.wait()
after = snapshot() - before
check("atomic: killed mid-copy (got %r)" % line.strip(), line.strip() == "MID")
check("atomic: the only leftover is a hidden .tmpPID (no half file under a real name)",
      all(os.path.basename(f).startswith(".") and ".tmp" in os.path.basename(f) for f in after) and len(after) == 1, after)
leftover = list(after)[0] if after else ""
os.utime(leftover, (time.time() - 3600, time.time() - 3600)) if leftover else None
io("draft-scan", "Notes", "%20(recovered)")
check("atomic: the draft sweep quarantines that leftover (moved, never deleted)",
      leftover and not os.path.exists(leftover) and any(os.path.basename(leftover) in fs for r_, d_, fs in os.walk(os.path.join(HOME, ".config/nyxus"))), leftover)

# ── the note text + exports ──
body = "# Pics\n\n%s\n![holiday photo|small](%s)\n%s\nend\n" % ("text", rel, a["md"])
open(note, "w").write(body)
ls = {x["name"]: x for x in io("list")}
check("list snippet shows the picture name without its size word", "[holiday photo]" in ls["pics.md"]["snippet"] and "|small" not in ls["pics.md"]["snippet"], ls["pics.md"])
dst = os.path.join(HOME, "export")
os.makedirs(dst, exist_ok=True)
e = io("export", note, "md", dst)
md = open(e["path"]).read()
fdir = os.path.join(dst, os.path.splitext(os.path.basename(e["path"]))[0] + "-files")
check("export md: picture AND attachment copied beside it, links rewritten",
      e.get("ok") and os.path.isdir(fdir) and len(os.listdir(fdir)) == 2 and "_media/" not in md, (md, os.listdir(fdir) if os.path.isdir(fdir) else None))
t = io("export", note, "txt", dst)
txt = open(t["path"]).read()
check("export txt: says clearly what is left out", t["left_out"] == 2 and "[picture: holiday photo]" in txt and "[attachment not included: Report (final) (v2).pdf]" in txt, (t, txt))
pp = io("export", note, "pdf", dst)
check("export pdf: works and counts the attachment as left out", pp.get("ok") and pp["left_out"] >= 1, pp)
print("FAILS", fails)
sys.exit(1 if fails else 0)
