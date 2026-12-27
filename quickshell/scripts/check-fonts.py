#!/usr/bin/env python3
"""check-fonts.py [ROOT] [--list]

ONE FONT IN THE WHOLE SYSTEM (T-0253, the owner 2026-12-25: "all font must be the same and mathch system wide"). A gate for
quickshell/scripts/check-all.sh. ROOT is the quickshell folder; in a checkout opt/nyxus and bin beside it are read too.

Words and numbers stand in the system's face (Inter / Inter Display: Theme.fUi, Theme.fUiTitle, Theme.swaNum; FONT_UI,
FONT_DISPLAY). Everything else is red unless it is written down below, with how many and why:

  other   a face that is not the system's: Orbitron, Caveat, Permanent Marker, Michroma ... by name or by its token
          (Theme.fTech / fScript / fMark / swaTech)
  fixed   the fixed-width face (Theme.fNum, FONT_MONO, a monospace name): only code, terminal text, paths, keys, checksums,
          addresses and log lines

The two lists only get shorter: a count above the list is red, and so is a count below it (take the entry down).
Not read: Theme.qml and nyxus_palette.py (they define the faces), comments, tests, lanes, backups.
Exit 0 = clean, 1 = a face that is not allowed, 2 = usage.
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SKIP_DIRS = {"tests", "lanes", "node_modules", "floor-art", ".git", ".claude", "scripts", "fonts", "__pycache__", "archive"}
DEFINES = {"Theme.qml", "nyxus_palette.py"}
OURS = {"inter", "inter display", "cantarell", "dejavu sans", "sans-serif", "sans", "noto color emoji", "noto emoji"}
FIXED = {"jetbrains mono", "jetbrainsmono nerd font", "jetbrainsmono nerd font mono", "fira code", "dejavu sans mono", "monospace"}
TOKEN = re.compile(r"\b(?:Theme|FaceKit)\.(fTech|fScript|fMark|swaTech|fNum)\b")
QML_FAMILY = re.compile(r"(?<![\w.-])(?:font\.)?family\s*:\s*([^;\n]*)")
HTML_FAMILY = re.compile(r"font-family\s*:\s*\\?['\"]?([A-Za-z][\w -]*)")
QML_CANVAS = re.compile(r"\.font\s*=\s*([^;\n]*)")
CSS_FAMILY = re.compile(r"font-family\s*:\s*([^;}\n]*)")
CAIRO = re.compile(r"(?:select_font_face|set_family)\(\s*([^,)\n]*)")
QUOTED = re.compile(r"\"([^\"\n]*)\"|'([^'\n]*)'")


def bare(text, kind):
    """The text without its comments, every line still on its own number."""
    def blank(m):
        return re.sub(r"[^\n]", " ", m.group())
    if kind == "py":
        text = re.sub(r"(?m)^[ \t]*#[^\n]*", blank, text)
        return re.sub(r"/\*.*?\*/", blank, text, flags=re.S)
    text = re.sub(r"/\*.*?\*/", blank, text, flags=re.S)
    return re.sub(r"(?m)(?<![:\"'])//[^\n]*", blank, text)


def judge(name):
    """'' = the system's own, else 'fixed' or 'other'."""
    n = name.strip().strip("\"'").strip().lower()
    if not n or n in OURS or re.fullmatch(r"\{?\w*font_(ui|display)\}?|%\(ui\)s", n):
        return ""
    if n in FIXED or re.fullmatch(r"\{?\w*font_mono\}?|%\(mono\)s", n):
        return "fixed"
    return "" if re.fullmatch(r"[a-z_][\w.\[\]]*", n) and not name.strip().startswith(("\"", "'")) else "other"


def faces(text, kind):
    """[(line, 'fixed' | 'other', the words)] in one file."""
    out = []

    def add(at, what, words):
        out.append((text.count("\n", 0, at) + 1, what, words.strip()[:60]))
    if kind == "qml":
        for m in TOKEN.finditer(text):
            add(m.start(), "fixed" if m.group(1) == "fNum" else "other", m.group())
        for rx in (QML_FAMILY, QML_CANVAS):
            for m in rx.finditer(text):
                for q in QUOTED.finditer(m.group(1)):
                    if rx is QML_FAMILY and re.search(r"(?:[=!]==?|\()\s*$", m.group(1)[:q.start()]):
                        continue                    # a word something is compared with, or handed to a function: not a face
                    lit = q.group(1) if q.group(1) is not None else q.group(2)
                    if rx is QML_CANVAS:            # "600 11px Inter": what follows the size
                        lit = re.sub(r"^.*?\d(?:px|pt)\s*", "", lit) if re.search(r"\d(?:px|pt)", lit) else ""
                    for one in lit.split(","):
                        what = judge('"%s"' % one.strip(" \"'")) if one.strip(" \"'") else ""
                        if what:
                            add(m.start(), what, one)
        for m in HTML_FAMILY.finditer(text):        # a face inside a <span style="..."> the QML writes
            what = judge('"%s"' % m.group(1))
            if what:
                add(m.start(), what, m.group(1))
        return sorted(set(out))
    for m in CSS_FAMILY.finditer(text):
        first = next((x for x in m.group(1).split(",") if x.strip()), "")      # the first name is the face; the rest is what stands in for it
        what = judge(first if first.strip()[:1] in "\"'" or re.match(r"\s*[{%]", first) else '"%s"' % first.strip())
        if what:
            add(m.start(), what, first)
        for spare in m.group(1).split(",")[1:]:
            if judge('"%s"' % spare.strip(" \"'")) == "other" and "{" not in spare and "%" not in spare:
                add(m.start(), "other", spare)
    for m in CAIRO.finditer(text):
        what = judge(m.group(1))
        if what:
            add(m.start(), what, m.group(1))
    return sorted(set(out))


def files(root):
    for d, sub, names in os.walk(root):
        sub[:] = sorted(s for s in sub if s not in SKIP_DIRS and ".bak" not in s and not s.startswith("."))
        for n in sorted(names):
            if n.endswith((".qml", ".js")) and n not in DEFINES and ".bak" not in n:
                yield os.path.relpath(os.path.join(d, n), root), os.path.join(d, n), "qml"
    top = os.path.dirname(root)
    for part in ("opt/nyxus", "bin"):
        base = os.path.join(top, part)
        for n in sorted(os.listdir(base)) if os.path.isdir(base) else []:
            p = os.path.join(base, n)
            if os.path.isfile(p) and n not in DEFINES and (n.endswith(".py") or part == "bin") and ".bak" not in n:
                yield part + "/" + n, p, "py"


def main(argv):
    root = os.path.abspath(next((a for a in argv if not a.startswith("--")), os.path.join(HERE, "..")))
    if not os.path.isdir(root):
        print(__doc__)
        return 2
    with open(os.path.join(HERE, "fonts-allowed.json"), encoding="utf-8") as fh:
        allowed = json.load(fh)
    bad, seen = 0, set()
    for name, path, kind in files(root):
        try:
            with open(path, encoding="utf-8") as fh:
                text = fh.read()
        except UnicodeDecodeError:
            continue                                # a program, not a script
        got = faces(bare(text, kind), kind)
        for what in ("other", "fixed"):
            here = [g for g in got if g[1] == what]
            n, why = allowed[what].get(name, [0, ""])
            if here:
                seen.add((what, name))
            if "--list" in argv and here:
                print("%-5s %2d  %s  %s" % (what, len(here), name, why or "-"))
            if len(here) > n:
                bad += 1
                print("FONTS  %s: %d %s, %d allowed" % (name, len(here), "in the fixed-width face" if what == "fixed" else "in a face that is not the system's", n))
                for line, _, words in here:
                    print("       %s:%d  %s" % (name, line, words))
            elif len(here) < n:
                bad += 1
                print("FONTS  %s: %d %s now, the list says %d: take it down in fonts-allowed.json" % (name, len(here), what, n))
    top = os.path.dirname(root)
    for what in ("other", "fixed"):
        for name in allowed[what]:
            outside = name.startswith(("opt/", "bin/"))
            if (what, name) not in seen and not (outside and not os.path.isdir(os.path.join(top, name.split("/")[0]))):
                if not os.path.exists(os.path.join(top if outside else root, name)):
                    bad += 1
                    print("FONTS  %s is on the list and does not exist: take it off" % name)
    print("check-fonts: " + ("PASS" if not bad else "%d file(s) with a face that is not allowed" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
