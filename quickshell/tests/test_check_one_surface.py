#!/usr/bin/env python3
"""check-one-surface.py must FAIL on a planted nested surface and PASS on the clean tree (not vacuous) - one-surface-1212.

Two halves:
  1. a synthetic tree: a clean page passes; each kind of violation planted in it fails and is named; a pool that is a
     surface (`plain`) passes; a count that goes DOWN passes;
  2. mutation of the REAL tree (a copy of the files the check reads): a section card gets a second glass slab, a row
     gets a resting black pool, a page gets a direct dark fill and a gold literal - the checker must name each file.
"""
import json, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TREE = os.path.dirname(HERE)
CHECK = os.path.join(TREE, "scripts", "check-one-surface.py")
fails = 0


def run(root, *flags):
    return subprocess.run([sys.executable, "-I", CHECK, root] + list(flags), capture_output=True, text=True)


def expect(root, code, what, needle=None):
    global fails
    r = run(root)
    ok = r.returncode == code and (needle is None or needle in r.stdout)
    if not ok:
        fails += 1
        print("FAIL", what, "rc", r.returncode, r.stdout[-700:], r.stderr[-300:])
    else:
        print("ok  ", what)


def write(root, name, body):
    p = os.path.join(root, name)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "w").write(body)


CLEAN = 'import QtQuick\nItem {\n    // StartSlab { } in a comment is not a slab\n    MbPool { kind: "tile" }\n    MbPool { kind: "none"; hover: h.hovered }\n    MbPool { kind: "deep"; plain: true }\n    Text { color: Theme.mbW; text: "#ECC47E is only words here" }\n}\n'
CASES = [
    # (what, file body, category named in the failure)
    ("a second glass slab inside a page", CLEAN.replace("MbPool { kind: \"tile\" }", "StartSlab { cornerRadius: Theme.r2 }"), "glass"),
    ("a resting deep pool (a bed drawn as a slab)", CLEAN.replace("kind: \"deep\"; plain: true", "kind: \"deep\""), "kept-pool"),
    ("a tile forced to draw at rest", CLEAN.replace("MbPool { kind: \"tile\" }", "MbPool { kind: \"tile\"; plain: false }"), "kept-pool"),
    ("a direct dark fill", CLEAN.replace("Text {", "Rectangle { color: Theme.mbK1 }\n    Text {"), "dark-fill"),
    ("a gold colour literal", CLEAN.replace("Text {", "Rectangle { color: \"#ECC47E\" }\n    Text {"), "warm-hex"),
    ("old cream lettering token", CLEAN.replace("color: Theme.mbW", "color: Theme.textLabel"), "old-ink"),
    ("old gold light token", CLEAN.replace("color: Theme.mbW", "color: Theme.goldGlow"), "old-ink"),
]

with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as tmp:
    # 1. synthetic
    root = os.path.join(tmp, "syn")
    write(root, "shell.qml", "import QtQuick\nItem {}\n")
    write(root, "Page.qml", CLEAN)
    os.makedirs(os.path.join(root, "scripts"))
    r = run(root, "--update-baseline")
    base = json.load(open(os.path.join(root, "scripts", "one-surface-baseline.json")))
    if r.returncode != 0 or base["_totals"] != {"glass": 0, "kept-pool": 0, "dark-fill": 0, "warm-hex": 0, "old-ink": 0}:
        fails += 1; print("FAIL clean page must record zero debt", base.get("_totals"))
    expect(root, 0, "clean page passes (plain pools, hover pool, comment and words are not violations)")
    for what, body, cat in CASES:
        write(root, "Page.qml", body)
        expect(root, 1, "planted: " + what, "Page.qml: " + cat)
    write(root, "Page.qml", CLEAN)
    write(root, "New.qml", 'import QtQuick\nItem { StartSlab {} }\n')
    expect(root, 1, "a NEW file drawing glass starts at zero allowed", "New.qml: glass 1 > 0")
    run(root, "--update-baseline")
    expect(root, 0, "recorded on purpose (--update-baseline) passes")
    os.remove(os.path.join(root, "New.qml"))
    expect(root, 0, "a count that goes DOWN passes (ratchet)")
    write(root, "Lock.qml", 'import QtQuick\nItem { StartSlab {} }\n')
    write(root, "greeter/G.qml", 'import QtQuick\nItem { StartSlab {} }\n')
    write(root, "BarSeam.qml", 'import QtQuick\nItem { Rectangle { color: Theme.mbK1 } }\n')
    expect(root, 0, "Lock*, greeter/ and Bar* are not opened / not judged")

    # 2. the real tree, mutated in a copy
    real = os.path.join(tmp, "real")
    def ig(d, names):
        return [n for n in names if n in (".git", "lanes", "tests", "floor-art", "shaders", "textures", "fonts", "thumbs", "st-icons", "st-icons-rose")
                or n.startswith((".setpage-bak", ".tape-bak")) or n.endswith((".png", ".webm", ".qsb", ".svg", ".ttf", ".otf"))]
    shutil.copytree(TREE, real, ignore=ig)
    expect(real, 0, "the real tree passes against its own baseline")
    MUT = [
        ("SetCard.qml", "            ColumnLayout {\n                id: rowColumn", "            StartSlab { anchors.fill: rowColumn }\n            ColumnLayout {\n                id: rowColumn", "glass"),
        ("SetRow.qml", 'kind: "none"; radius: Theme.r2; feather: Theme.mbRow; wear: false', 'kind: "deep"; radius: Theme.r2; feather: Theme.mbRow; wear: false', "kept-pool"),
        ("SetPageAbout.qml", "\n}\n", "\n    Rectangle { color: Theme.mbJet }\n}\n", "dark-fill"),
        ("SetPageSound.qml", "\n}\n", "\n    Rectangle { color: \"#B4843F\" }\n}\n", "warm-hex"),
        ("SetPagePower.qml", "\n}\n", "\n    Text { color: Theme.textValue }\n}\n", "old-ink"),
    ]
    for name, old, new, cat in MUT:
        p = os.path.join(real, name)
        if not os.path.isfile(p):
            fails += 1; print("FAIL real-tree mutation target missing:", name); continue
        src = open(p).read()
        if old not in src:
            fails += 1; print("FAIL real-tree mutation anchor missing in", name); continue
        i = src.rindex(old) if old == "\n}\n" else src.index(old)
        open(p, "w").write(src[:i] + new + src[i + len(old):])
        expect(real, 1, "real tree, " + name + " gains a " + cat, name + ": " + cat)
        open(p, "w").write(src)
    expect(real, 0, "the real tree passes again once every mutation is reverted")

print("test_check_one_surface: " + ("PASS" if fails == 0 else "%d FAILED" % fails))
sys.exit(1 if fails else 0)
