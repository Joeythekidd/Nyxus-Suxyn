#!/usr/bin/env python3
"""photos-io.py: album cover + people rename / hide / merge are kept in Photos' own data, the phone's
People database is never written. Builds a tiny synthetic library and People database in a temp dir."""
import json, os, shutil, sqlite3, subprocess, sys, tempfile
from pathlib import Path
from PIL import Image

HERE = Path(__file__).resolve().parent.parent
tmp = Path(tempfile.mkdtemp(prefix="photos-test-"))
home = tmp / "home"
pics = home / "Pictures"
pics.mkdir(parents=True)
for i in range(4):
    Image.new("RGB", (64, 48), (i * 40, 90, 160)).save(pics / f"p{i}.jpg")
pdb = tmp / "people.sqlite"
c = sqlite3.connect(pdb)
c.executescript("""CREATE TABLE ZPERSON(Z_PK INTEGER PRIMARY KEY, ZFULLNAME TEXT, ZDISPLAYNAME TEXT, ZFACECOUNT INT, ZMERGETARGETPERSON INT);
CREATE TABLE ZDETECTEDFACE(Z_PK INTEGER PRIMARY KEY, ZPERSONFORFACE INT, ZASSETFORFACE INT, ZHIDDEN INT);
CREATE TABLE ZASSET(Z_PK INTEGER PRIMARY KEY, ZDIRECTORY TEXT, ZFILENAME TEXT, ZTRASHEDSTATE INT);
INSERT INTO ZPERSON VALUES(1,'Ada',NULL,2,NULL),(2,'Ben',NULL,1,NULL),(3,'Cleo',NULL,1,NULL);
INSERT INTO ZASSET VALUES(1,'','p0.jpg',0),(2,'','p1.jpg',0),(3,'','p2.jpg',0),(4,'','p3.jpg',0);
INSERT INTO ZDETECTEDFACE VALUES(1,1,1,0),(2,1,2,0),(3,2,3,0),(4,3,4,0);""")
c.commit(); c.close()
(home / ".local/share/nyxus/photos").mkdir(parents=True)
(home / ".local/share/nyxus/photos/config.json").write_text(json.dumps({"roots": [str(pics)], "people_db": str(pdb)}))
env = dict(os.environ, HOME=str(home), XDG_DATA_HOME=str(home / ".local/share"), XDG_CACHE_HOME=str(home / ".cache"))
before = pdb.read_bytes()


def io(*a):
    r = subprocess.run([sys.executable, "-I", str(HERE / "photos-io.py"), *a], env=env, capture_output=True, text=True)
    assert r.returncode == 0, r.stderr
    return json.loads(r.stdout.strip().splitlines()[-1])


fails = []
def check(name, ok):
    print(("PASS " if ok else "FAIL ") + name)
    if not ok: fails.append(name)

try:
    names = lambda *x: [p["name"] for p in io("people", *x)["people"]]
    check("people listed by face count", names() == ["Ada", "Ben", "Cleo"])
    io("personpref", "2", "rename", "Benjamin")
    check("rename", names() == ["Ada", "Benjamin", "Cleo"])
    io("personpref", "3", "hide")
    check("hide drops them from the list", names() == ["Ada", "Benjamin"])
    check("hidden list has them", names("hidden") == ["Cleo"])
    io("personpref", "3", "unhide")
    io("personpref", "2", "merge", "1")
    pl = io("people")["people"]
    check("merge: one person left in Ada's place, faces added", [p["name"] for p in pl] == ["Ada", "Cleo"] and pl[0]["faces"] == 3)
    check("merge: photos of both", len(io("person", "1")["paths"]) == 3)
    check("merge into self refused", io("personpref", "1", "merge", "1")["ok"] is False)
    check("merge cycle refused", io("personpref", "1", "merge", "2")["ok"] is False)
    io("personpref", "2", "unmerge")
    check("unmerge restores", len(io("people")["people"]) == 3)
    check("people database untouched", pdb.read_bytes() == before)
    io("scan")
    a = io("album", "create", "Trip", *[str(pics / f"p{i}.jpg") for i in range(3)])["id"]
    io("album", "cover", str(a), str(pics / "p2.jpg"))
    al = io("albums")["albums"][0]
    check("album cover first", al["paths"][0].endswith("p2.jpg") and len(al["paths"]) == 3)
    io("album", "remove", str(a), str(pics / "p2.jpg"))
    check("cover gone when removed from album", not io("albums")["albums"][0]["paths"][0].endswith("p2.jpg"))
finally:
    shutil.rmtree(tmp, ignore_errors=True)
print("FAILED: %s" % fails if fails else "ALL PASS")
sys.exit(1 if fails else 0)
