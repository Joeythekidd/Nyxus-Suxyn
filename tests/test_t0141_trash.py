#!/usr/bin/env python3
"""T-0141, PRP-0201: Archive, Viewer and Photos use a Trash by the same rules as Files: only through checked open folders.

  Archive   the files a replace takes away went to a drive's .Trash-<uid> by path: a stick with a link there chose where
            they and their notes were written.
  Viewer    trash, trash many, and "save over the original".
  Photos    trash, Recently Deleted, put back, delete permanently (which followed a link and deleted what lay behind it).

The real helpers in throwaway homes; the drives are real mounts in a box (bwrap). No real Trash or drive is touched.
Run: python3 -B tests/test_t0141_trash.py     (exit 0 = PASS)     T141_TREE=<checkout> tests another tree
"""
import json, os, pathlib, shutil, stat, subprocess, sys, zipfile
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_audit_pack_data_safety as A  # noqa: E402  (the rooms, stand-ins and helpers of the T-0090 test)

A.QS = pathlib.Path(os.environ.get("T141_TREE") or A.REPO) / "quickshell"
UID = os.getuid()
STICK = "/mnt/STICK"
DATE = "DeletionDate=2026-12-20T10:00:0%d\n"


def io(w, helper, *args):
    (w / "mounts").touch()
    r = subprocess.run([sys.executable, "-B", str(A.QS / helper), *map(str, args)], env=A.env(w), cwd=w, capture_output=True, text=True, timeout=60)
    return dict(A.last_json(r.stdout), _err=r.stderr[-600:])


def bin_of(w):
    return w / "h/.local/share/Trash"


def thrown(w, name, orig, n=0, body="old"):
    A.put(bin_of(w) / "files" / name, body)
    A.put(bin_of(w) / "info" / (name + ".trashinfo"), "[Trash Info]\nPath=%s\n%s" % (orig, DATE % n))


def picture(p):
    from PIL import Image
    p.parent.mkdir(parents=True, exist_ok=True)
    Image.new("RGB", (8, 8), "red").save(p)
    return p


def home_trash(P):
    """A home Trash whose files or info is a link: nothing goes into it, nothing behind it is shown or deleted."""
    for part in ("files", "info"):
        for helper, verb in (("viewer-io.py", "trash"), ("viewer-io.py", "trashmany"), ("viewer-io.py", "edit"), ("photos-io.py", "trash"), ("photos-io.py", "purge")):
            with A.room("t141") as w:
                A.stub(w, "gio")
                v = w / "victim"
                A.put(v / "thesis.jpg", "irreplaceable")
                A.put(v / "thesis.jpg.trashinfo", "[Trash Info]\nPath=/x/thesis.jpg\n" + DATE % 1)
                other = "info" if part == "files" else "files"
                shutil.copytree(v, bin_of(w) / other)
                (bin_of(w) / part).symlink_to(v)
                pic = picture(w / "h/Pictures/beach.png")
                was, before = pic.read_bytes(), A.tree(v)
                args = {"edit": ["edit", pic, json.dumps({"rot": 90}), "replace"], "purge": ["purge", "thesis.jpg"]}.get(verb, [verb, pic])
                r = io(w, helper, *args)
                P.ok(A.tree(v) == before, "%s %s, %s is a link: nothing behind it is touched" % (helper[:-6], verb, part), (sorted(set(A.tree(v)) ^ set(before)), r))
                if verb == "purge":
                    P.ok(r.get("purged") == 0 and io(w, helper, "trashlist").get("items") == [], "   nothing is counted as deleted, nothing behind it is listed", r)
                else:
                    P.ok(not r.get("ok") and pic.read_bytes() == was and not A.calls(w, "gio"), "   the picture stays, gio is not asked to do it instead, and it is said", (r, A.calls(w)))
                if (helper, verb) == ("viewer-io.py", "trash"):
                    P.ok("The Trash was left alone" in r.get("error", ""), "   in Files' words (%s)" % r.get("error"), r)


def normal(P):
    with A.room("t141") as w:
        A.stub(w, "gio")
        pics = w / "h/Pictures"
        a, b, c = (picture(pics / n) for n in ("a.png", "b.png", "c.png"))
        r = io(w, "viewer-io.py", "trash", a)
        P.ok(r.get("ok") and not a.exists() and (bin_of(w) / "files/a.png").exists() and "a.png" not in str(r["files"]), "Viewer: a picture goes to the Trash", r)
        r = io(w, "viewer-io.py", "trashmany", b, pics / "gone.png")
        P.ok(r.get("ok") and r["moved"] == [str(b)] and r["failed"] == [str(pics / "gone.png")], "Viewer: several; the one that is not there is said", r)
        was = c.read_bytes()
        r = io(w, "viewer-io.py", "edit", c, json.dumps({"rot": 90}), "replace")
        P.ok(r.get("ok") and c.exists() and (bin_of(w) / "files/c.png").read_bytes() == was, "Viewer: saving over the original keeps the original in the Trash", r)
        P.ok([stat.S_IMODE((bin_of(w) / n).stat().st_mode) for n in ("", "files", "info")] == [0o700] * 3, "the Trash it made is private")

    with A.room("t141") as w:
        A.stub(w, "gio")
        pics = w / "h/Pictures"
        ids = []
        for i in range(3):                           # the same name three times within the minute: Undo takes the last one back
            p = picture(pics / "same.png")
            p.write_bytes(p.read_bytes() + b"%d" % i)
            ids += io(w, "photos-io.py", "trash", p).get("ids", [])
        P.ok([i.partition("/")[2] for i in ids] == ["same.png", "same.png.2", "same.png.3"], "Photos: Trash answers with the names in the Trash", ids)
        ls = [i["id"] for i in io(w, "photos-io.py", "trashlist").get("items", [])]
        P.ok(ls == ids[::-1], "Photos: Recently Deleted, newest first", ls)
        r = io(w, "photos-io.py", "restore", ids[1])
        P.ok(r.get("restored") == 1 and (pics / "same.png").read_bytes().endswith(b"1") and not (bin_of(w) / "info/same.png.2.trashinfo").exists(), "Photos: put back is exactly that one, its note gone", r)
        r = io(w, "photos-io.py", "restore", ids[2])
        P.ok(r.get("paths") == [str(pics / "same (2).png")] and (pics / "same.png").read_bytes().endswith(b"1"), "Photos: a taken place is not written over", r)
        thrown(w, "letter.txt", "/x/letter.txt")
        out = A.put(w / "h/keep.jpg", "keep")
        (bin_of(w) / "files/way.jpg").symlink_to(out)
        A.put(bin_of(w) / "info/way.jpg.trashinfo", "[Trash Info]\nPath=/x/way.jpg\n" + DATE % 2)
        A.put(bin_of(w) / "files/box.jpg/in.txt")
        r = io(w, "photos-io.py", "purge", "../../../../keep.jpg", "box.jpg", "nothing.jpg")
        P.ok(r.get("purged") == 0 and out.exists() and (bin_of(w) / "files/box.jpg/in.txt").exists(), "Photos: a path, a folder and a name that is not there delete nothing", r)
        r = io(w, "photos-io.py", "purge", *[i["id"] for i in io(w, "photos-io.py", "trashlist").get("items", [])])
        P.ok(r.get("purged") == 2 and out.read_text() == "keep" and sorted(os.listdir(bin_of(w) / "files")) == ["box.jpg", "letter.txt"], "Photos: delete all takes the pictures, links as links, nothing else", (r, os.listdir(bin_of(w) / "files")))
    with A.room("t141") as w:
        P.ok(io(w, "photos-io.py", "trashlist").get("items") == [] and io(w, "photos-io.py", "purge", "a.jpg").get("purged") == 0 and not bin_of(w).exists(), "Photos: no Trash yet: empty, and none is made by looking")


INSIDE = r"""
import json, os, pathlib, shutil, subprocess, sys
sys.path.insert(0, sys.argv[1])
import test_audit_pack_data_safety as A
qs, w, trap, verb = pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3]), sys.argv[4], sys.argv[5]
top = pathlib.Path("/mnt/STICK"); t = top / (".Trash-%d" % os.getuid()); v = w / "victim"
A.put(top / "docs/a.txt", "mine"); shutil.copy(w / "pic.png", top / "docs/pic.png")
if trap == "link": t.symlink_to(v)
elif trap == "climb":
    t.mkdir(0o700); (t / "info").mkdir(0o700); (t / "files").symlink_to(v / "files")
elif trap == "notes":
    t.mkdir(0o700); (t / "files").mkdir(0o700); (t / "info").symlink_to(v / "info")
elif trap == "open":
    (t / "files").mkdir(parents=True); (t / "info").mkdir()
    for d in (t, t / "files", t / "info"): d.chmod(0o777)
def run(helper, *a):
    r = subprocess.run([sys.executable, "-B", str(qs / helper), *map(str, a)], capture_output=True, text=True)
    return dict(A.last_json(r.stdout), _err=r.stderr[-500:])
if verb == "archive":
    out = [run("archive-io.py", "extract", w / "new.zip", "--mode", "into", "--dest", top / "docs", "--policy", "replace") for _ in range(1 if trap else 2)]
else:
    out = [run("viewer-io.py", "trash", top / "docs/pic.png")]
seen = {k: x.decode("latin-1") if isinstance(x, bytes) and len(x) < 200 else "big" if isinstance(x, bytes) else x for k, x in A.tree(top).items()}
modes = [oct(p.stat().st_mode & 0o777) for p in (t, t / "files", t / "info") if p.exists()]
back = run("files-io.py", "restore", t / "files/a.txt") if verb == "archive" and not trap else {}
print("SEEN " + json.dumps({"out": out, "top": seen, "modes": modes, "back": back, "after": sorted(k for k in A.tree(top / "docs"))}))
"""


def drives(P):
    bwrap = A.real("bwrap")
    probe = bwrap and subprocess.run([bwrap, "--dev-bind", "/", "/", "--tmpfs", "/mnt", "--", "true"], capture_output=True, text=True)
    if not probe or probe.returncode:
        P.ok(os.environ.get("NYX_NO_BOX") == "1", "bwrap can not make a box here, so the drives were not tried (NYX_NO_BOX=1 accepts that)", probe and probe.stderr)
        return

    def box(w, trap, verb):
        A.stub(w, "gio")
        A.link(w, "bsdtar", "7z", "7zz", "tar", "python3")
        with zipfile.ZipFile(w / "new.zip", "w") as z:
            z.writestr("a.txt", "from the archive")
        picture(w / "pic.png")
        for n in ("files/letter.txt", "info/letter.txt.trashinfo"):
            A.put(w / "victim" / n, "irreplaceable")
        for d in ("", "files", "info"):              # as private as a real home folder: only the link gives it away
            (w / "victim" / d).chmod(0o700)
        (w / "mounts").write_text("tmpfs %s tmpfs rw 0 0\n" % STICK)
        before = A.tree(w / "victim")
        r = subprocess.run([bwrap, "--dev-bind", "/", "/", "--tmpfs", "/mnt", "--perms", "0755", "--tmpfs", STICK, "--", sys.executable, "-B", "-c", INSIDE,
                            str(pathlib.Path(A.__file__).parent), str(A.QS), str(w), trap, verb], env=A.env(w), capture_output=True, text=True, timeout=90)
        seen = [json.loads(ln[5:]) for ln in r.stdout.splitlines() if ln.startswith("SEEN ")]
        return (seen or [{"out": [{}], "top": {}, "err": r.stderr[-800:]}])[0], A.tree(w / "victim") == before

    own = ".Trash-%d" % UID
    for trap, what in (("link", "the stick's Trash is a link into the home folder"), ("climb", "its files is one"), ("notes", "its info is one"), ("open", "it is open to everybody")):
        with A.room("t141") as w:
            s, same = box(w, trap, "archive")
            r = s["out"][0]
            P.ok(same, "Archive, replace on a stick, %s: nothing is written there" % what, (A.tree(w / "victim").keys(), s))
            P.ok(r.get("ok") and s["top"].get("docs/a.txt") == "mine" and s["top"].get("docs/a (2).txt") == "from the archive" and not s["top"].get(own + "/files/a.txt"),
                 "   the old file stays where it is and the new one is put beside it", s)
        with A.room("t141") as w:
            s, same = box(w, trap, "viewer")
            r = s["out"][0]
            P.ok(same and "docs/pic.png" in s["top"] and not r.get("ok") and not A.calls(w, "gio") and "left alone" in r.get("error", ""),
                 "Viewer, %s: the picture stays and it is said (%s)" % (what, r.get("error")), (s, A.calls(w)))
    with A.room("t141") as w:
        s, _same = box(w, "", "archive")
        top = s["top"]
        P.ok(all(r.get("ok") for r in s["out"]) and top.get("docs/a.txt") == "from the archive" and top.get(own + "/files/a.txt") == "mine" and top.get(own + "/files/a.txt.2") == "from the archive",
             "Archive, a stick with no Trash: one is made, replaced files go there, none over another", s)
        P.ok(s.get("modes") == ["0o700"] * 3, "   private at every level", s.get("modes"))
        P.ok("\nPath=docs/a.txt\n" in top.get(own + "/info/a.txt.trashinfo", ""), "   and the note names the place from the top of the drive", top.get(own + "/info/a.txt.trashinfo"))
        P.ok(s["back"].get("ok") and "a (2).txt" in s["after"], "   so Files puts it back", (s["back"], s.get("after")))
    with A.room("t141") as w:
        s, _same = box(w, "", "viewer")
        P.ok(any("trash" in c and "pic.png" in c for c in A.calls(w, "gio")), "Viewer, a stick with nothing wrong: gio is asked, as in Files", (s, A.calls(w)))


if __name__ == "__main__":
    bad = 0
    for title, part in (("a home Trash that leads somewhere else", home_trash), ("a normal Trash", normal), ("drives", drives)):
        P = A.Part("PRP-0201", title)
        part(P)
        print("\n%s: %s\n%s" % (P.name, title, "\n".join(P.rows)))
        bad += P.bad
    print("\ntest_t0141_trash: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
    sys.exit(1 if bad else 0)
