#!/usr/bin/env python3
"""print-io.py photo layouts (Q-019 D10): print sizes several to a sheet, full page, contact sheet, a selection,
true-size lp options. Nothing is sent to a printer (build_lp only builds the command). PATH is sealed to an empty
stub dir, so no outside tool can run; an unreadable picture prints as a labelled empty frame."""
import importlib.util, os, shutil, sys, tempfile
from pathlib import Path
from PIL import Image

HERE = Path(__file__).resolve().parent.parent
tmp = Path(tempfile.mkdtemp(prefix="photos-print-test-"))
(tmp / "stub").mkdir()
os.environ.update(HOME=str(tmp), XDG_RUNTIME_DIR=str(tmp), PATH=str(tmp / "stub"))
spec = importlib.util.spec_from_file_location("printio", HERE / "print-io.py")
pio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pio)

fails = []
def check(name, ok):
    print(("PASS " if ok else "FAIL ") + name)
    if not ok: fails.append(name)

try:
    pics = []
    for i, size in enumerate([(1200, 800), (800, 1200), (900, 900)]):
        p = tmp / f"p{i}.jpg"; Image.new("RGB", size, (i * 70, 120, 200)).save(p); pics.append(str(p))
    bad = tmp / "broken.jpg"; bad.write_bytes(b"not a picture")
    W, H = pio.paper_points("Letter")
    n = lambda lay: len(pio._photo_cells(W, H, lay))
    check("Letter: 8x10 one a sheet", n("8x10") == 1)
    check("Letter: 5x7 two a sheet (turned)", n("5x7") == 2)
    check("Letter: 4x6 two a sheet", n("4x6") == 2)
    check("Letter: wallet nine a sheet", n("wallet") == 9)
    c4 = pio._photo_cells(W, H, "4x6")
    check("4x6 frames are true size", all(round(w) in (288, 432) and round(h) in (288, 432) and w != h for _x, _y, w, h in c4))
    check("frames stay on the sheet", all(x >= 0 and y >= 0 and x + w <= W + 0.1 and y + h <= H + 0.1 for x, y, w, h in c4))
    A4 = pio.paper_points("A4")
    check("A4: wallet fits", len(pio._photo_cells(A4[0], A4[1], "wallet")) >= 6)
    sp = lambda lay, paths, **k: dict({"src": {"kind": "photos", "paths": paths, "title": "t"}, "paper": "Letter",
                                       "orient": "auto", "layout": lay, "fit": True}, **k)
    pr = pio._prepare(sp("4x6", pics + [str(bad)]))
    check("4 pictures at 4x6 = 2 sheets", pr["pages"] == 2 and Path(pr["file"]).read_bytes()[:4] == b"%PDF")
    check("full page: one a sheet", pio._prepare(sp("full", pics))["pages"] == 3)
    check("fill (trim edges) builds too", pio._prepare(sp("4x6", pics, fit=False))["pages"] == 2)
    check("wallet: 3 on one sheet", pio._prepare(sp("wallet", pics))["pages"] == 1)
    many = pics * 10
    check("contact sheet: 30 pictures on 2 sheets", pio._prepare(sp("contact", many))["pages"] == 2)
    check("unreadable only: still a sheet with its label", pio._prepare(sp("full", [str(bad)]))["pages"] == 1)
    s = sp("4x6", pics, printer="Fake", range="1", orient="landscape")
    cmd = pio.build_lp(s, pio._prepare(s), {})
    check("lp: true size (no fit-to-page), no second turn", "fit-to-page" not in cmd and not any("orientation-requested" in c for c in cmd))
    check("lp: range and paper kept", "-P" in cmd and cmd[cmd.index("-P") + 1] == "1" and "media=Letter" in cmd)
    f = {"src": {"kind": "file", "path": pics[0]}, "printer": "Fake", "paper": "Letter", "fit": True}
    check("a plain picture file still prints fitted (other apps unchanged)", "fit-to-page" in pio.build_lp(f, pio._prepare(f), {}))
finally:
    shutil.rmtree(tmp, ignore_errors=True)
print("FAILED: %s" % fails if fails else "ALL PASS")
sys.exit(1 if fails else 0)
