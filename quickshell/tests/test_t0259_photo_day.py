#!/usr/bin/env python3
"""T-0259: `photos-io.py day`, the picture of the day of the Photos widget (WidgetPhotos.qml has the answer written down).

    python3 -I -B tests/test_t0259_photo_day.py [path to quickshell]

The real helper on a small invented library in a folder of its own. No window, no session.
  none      no library: "empty", and none is made
  same      the same day gives the same picture; it is one of the library, with its size, and its own date only when it has one
  others    a picture that comes or goes does not change the choice, unless it is the one chosen
  never     a clip, a hidden picture, one in Recently Deleted, one whose file is gone or damaged
  not       pictures the widget could not draw are passed over; with nothing left it is a failure, not an empty library
  last      screenshots, the wallpapers Nyxus brings, very small and very long ones come only when there is nothing else
  drawable  a kind Qt can not draw is answered as a picture it can, and `file` is still the picture itself
  told      `changed` is written when the library changes, and not by a look at it
  broken    a damaged index is a failure, with no picture and another end than 0
"""
import datetime
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BADS = []


def ok(cond, what, more=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond else "  <- %s" % (more,)))
    if not cond:
        BADS.append(what)


class Lib:
    def __init__(self, home):
        self.home, self.pics, self.state = home, home / "Pictures", home / ".local/share/nyxus/photos"
        self.pics.mkdir(parents=True)
        self.env = {"HOME": str(home), "PATH": "/usr/bin", "LANG": "C.UTF-8", "PYTHONDONTWRITEBYTECODE": "1", "TZ": "UTC"}

    def run(self, *a):
        r = subprocess.run([sys.executable, "-I", "-B", str(QS / "photos-io.py"), *map(str, a)], env=self.env, capture_output=True, text=True, timeout=60)
        rows = [json.loads(x) for x in r.stdout.splitlines() if x.startswith("{")]
        return (rows[-1] if rows else {}), r.returncode

    def day(self):
        return self.run("day")[0]

    def told(self):
        f = self.state / "changed"
        return f.read_text() if f.is_file() else ""

    def picture(self, name, size=(1200, 800), taken=None):
        from PIL import Image
        p = self.pics / name
        p.parent.mkdir(parents=True, exist_ok=True)
        im = Image.new("RGB", size, (hash(name) % 200, 60, 90))
        ex = im.getexif()
        if taken:
            ex.get_ifd(0x8769)[0x9003] = taken
        im.save(p, exif=ex) if p.suffix in (".jpg", ".jpeg") else im.save(p)
        return p


def main():
    if not shutil.which("python3") or subprocess.run([sys.executable, "-c", "import PIL"], capture_output=True).returncode:
        print("SKIP test_t0259_photo_day: no Pillow here")
        return 0
    with tempfile.TemporaryDirectory(prefix="t0259day-", dir=os.environ.get("TMPDIR") or None) as d:
        lib = Lib(pathlib.Path(d) / "h")
        today = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")

        a, rc = lib.run("day")
        ok(a == {"ok": True, "day": today, "state": "empty"} and rc == 0, "none: no library is an empty one", (a, rc))
        ok(not lib.state.exists() or not (lib.state / "index.db").exists(), "none: and the question does not make one")

        dated = {lib.picture("walk/p%d.jpg" % i, taken="2025:11:%02d 10:00:00" % (i + 1) if i % 2 else None) for i in range(8)}
        lib.run("scan")
        first = lib.day()
        ok(first.get("state") == "picture" and pathlib.Path(first["file"]) in dated and first["path"] == first["file"], "same: one of the library's own", first)
        ok((first["w"], first["h"]) == (1200, 800) and first["title"] == pathlib.Path(first["file"]).stem, "same: with its size and its name", first)
        ok(all(lib.day() == first for _ in range(3)), "same: asked again it is the same picture")
        seen = {}
        for _ in range(8):
            a = lib.day()
            seen[pathlib.Path(a["file"]).stem] = a["date"]
            lib.run("hide", "1", a["file"])
        want = {"p%d" % i: "2025-11-%02d" % (i + 1) if i % 2 else "" for i in range(8)}
        ok(seen == want, "same: a date only when the picture itself says one", seen)
        ok(lib.day()["state"] == "empty", "never: with every picture hidden there is none")
        for i in range(8):
            lib.run("hide", "0", lib.pics / ("walk/p%d.jpg" % i))
        ok(lib.day() == first, "same: shown again, the choice is the first one again")

        order = []                                                   # the order in which the day would take them
        for _ in range(8):
            order.append(lib.day()["file"])
            lib.run("hide", "1", order[-1])
        for f in order:
            lib.run("hide", "0", f)
        a = lib.run("day", "--not", order[0], order[1])[0]
        ok(a.get("file") == order[2] and lib.day() == first, "not: the next one of the day, and without the word it is the first again", a)
        a, rc = lib.run("day", "--not", *order)
        ok(a.get("ok") is False and a.get("error") and "path" not in a, "not: with nothing left it is a failure", (a, rc))
        os.unlink(order[-1])
        lib.run("scan")
        ok(lib.day() == first, "others: another picture goes, the choice stays")
        os.unlink(order[0])
        ok(lib.day()["file"] == order[1], "never: a file that is gone, even before the library knows it", lib.day())
        pathlib.Path(order[1]).write_bytes(b"no picture at all")
        ok(lib.day()["file"] == order[2], "never: one whose file is damaged", lib.day())
        lib.run("trash", order[2])
        ok(not pathlib.Path(order[2]).exists() and lib.day()["file"] == order[3], "never: one in Recently Deleted", lib.day())

        lib2 = Lib(pathlib.Path(d) / "h2")
        for name, size in (("Screenshot from today.png", (1600, 900)), ("small.jpg", (300, 200)), ("strip.jpg", (3600, 500)), ("Nyxus Wallpapers/ring.jpg", (1920, 1200))):
            lib2.picture(name, size)
        (lib2.pics / "clip.mp4").write_bytes(b"\0" * 5000)
        lib2.run("scan")
        got = set()
        for _ in range(4):
            a = lib2.day()
            got.add(str(pathlib.Path(a.get("file", "?")).relative_to(lib2.pics)) if a.get("file") else "?")
            lib2.run("hide", "1", a.get("file", "?"))
        ok(got == {"Screenshot from today.png", "small.jpg", "strip.jpg", "Nyxus Wallpapers/ring.jpg"}, "last: they take their turn when there is nothing else", got)
        ok(lib2.day()["state"] == "empty", "never: a clip", lib2.day())
        for n in got:
            lib2.run("hide", "0", lib2.pics / n)
        t0 = lib2.told()
        lib2.picture("a real one.jpg")
        lib2.run("scan")
        t1 = lib2.told()
        ok(lib2.day()["title"] == "a real one", "last: one photograph comes before all of them", lib2.day())
        lib2.day()
        lib2.run("scan")
        lib2.run("list")
        ok(t0 != "" and t1 != t0 and lib2.told() == t1, "told: written when a picture came, not by looking or by a scan that found nothing new", (t0, t1, lib2.told()))
        real = lib2.pics / "a real one.jpg"
        for what, args in (("hidden", ("hide", "1", real)), ("shown again", ("hide", "0", real)), ("described", ("describe", real, "The lake")), ("deleted", ("trash", real))):
            before = lib2.told()
            a, rc = lib2.run(*args)
            ok(lib2.told() != before, "told: " + what, (a, rc))
            if what == "described":
                ok(lib2.day()["title"] == "The lake", "same: its own words are its title", lib2.day())

        if shutil.which("magick"):
            lib3 = Lib(pathlib.Path(d) / "h3")
            w = lib3.picture("view.webp", (900, 700))
            lib3.run("scan")
            a = lib3.day()
            ok(a.get("file") == str(w) and a["path"] != a["file"] and a["path"].endswith(".png") and pathlib.Path(a["path"]).stat().st_size > 0,
               "drawable: a kind Qt can not draw comes as one it can", a)
        else:
            print("  SKIP drawable: no magick here")

        (lib2.state / "index.db").write_bytes(b"this is no database, it only has its name" * 40)
        a, rc = lib2.run("day")
        ok(a.get("ok") is False and rc != 0 and a.get("error") and "path" not in a, "broken: a damaged index is a failure", (a, rc))
    print("test_t0259_photo_day: " + ("PASS" if not BADS else "FAIL %d" % len(BADS)))
    return 1 if BADS else 0


if __name__ == "__main__":
    sys.exit(main())
