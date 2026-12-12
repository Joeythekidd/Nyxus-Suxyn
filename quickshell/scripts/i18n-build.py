#!/usr/bin/env python3
"""Extract every qsTr/qsTranslate string of the shell and build the catalogues.

  python3 scripts/i18n-build.py            regenerate i18n/nyxus-shell.pot, es.po, fr.po, es.qm, fr.qm
  python3 scripts/i18n-build.py --pot-to F write only the template to F (used by check-i18n.py)
  python3 scripts/i18n-build.py --todo es  list source strings with no translation yet

The translations live in i18n/<lang>.tsv  (source TAB translation; \\n \\t \\\\ escaped; a plural
holds its forms separated by " ¦ ").  One translation serves every context where the same source
text occurs.  Everything else (.po/.qm/.pot) is generated from the code + those tables.
Qt tools: lupdate / lconvert / lrelease from /usr/lib/qt6/bin.
"""
import os, re, subprocess, sys, tempfile
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
QT = "/usr/lib/qt6/bin"
LANGS = ("es", "fr")
SKIP = {"tests", "pv", "thumbs", "textures", "shaders", "i18n", "scripts", "st-icons", "st-icons-rose", "floor-art", "faces"}


def sources():
    out = []
    for d, dirs, files in os.walk(ROOT):
        dirs[:] = sorted(x for x in dirs if x not in SKIP and not x.startswith("."))
        for f in sorted(files):
            if f.endswith((".qml", ".js")):
                out.append(os.path.relpath(os.path.join(d, f), ROOT))
    return out


def lupdate(ts):
    r = subprocess.run([f"{QT}/lupdate", "-no-obsolete", "-locations", "none", "-extensions", "qml,js"]
                       + sources() + ["-ts", ts], cwd=ROOT, capture_output=True, text=True)
    if r.returncode:
        sys.exit("lupdate failed:\n" + r.stderr)


def unesc(s):
    return re.sub(r"\\(n|t|\\)", lambda m: {"n": "\n", "t": "\t", "\\": "\\"}[m.group(1)], s)


def esc(s):
    return s.replace("\\", "\\\\").replace("\n", "\\n").replace("\t", "\\t")


def load_tsv(lang):
    d = {}
    p = os.path.join(ROOT, "i18n", lang + ".tsv")
    if os.path.exists(p):
        for line in open(p, encoding="utf-8"):
            line = line.rstrip("\n")
            if not line or line.startswith("#! ") or "\t" not in line:
                continue
            a, b = line.split("\t", 1)
            d[unesc(a)] = unesc(b)
    return d


def main():
    if "--pot-to" in sys.argv:
        out = sys.argv[sys.argv.index("--pot-to") + 1]
        with tempfile.TemporaryDirectory() as t:
            ts = os.path.join(t, "t.ts")
            lupdate(ts)
            subprocess.run([f"{QT}/lconvert", "-locations", "none", "-i", ts, "-o", out], check=True, capture_output=True)
        return
    if "--todo" in sys.argv:
        lang = sys.argv[sys.argv.index("--todo") + 1]
        tr = load_tsv(lang)
        with tempfile.TemporaryDirectory() as t:
            ts = os.path.join(t, "t.ts"); lupdate(ts)
            seen = set()
            want = sys.argv[sys.argv.index("--ctx") + 1].split(",") if "--ctx" in sys.argv else None
            for c in ET.parse(ts).getroot().iter("context"):
                cn = c.find("name").text
                if want and not any(cn == w or (w.endswith("*") and cn.startswith(w[:-1])) for w in want):
                    continue
                for m in c.iter("message"):
                    s = m.find("source").text or ""
                    if s not in tr and s not in seen:
                        seen.add(s); print(esc(s))
        return
    i18n = os.path.join(ROOT, "i18n")
    with tempfile.TemporaryDirectory() as t:
        base = os.path.join(t, "base.ts")
        lupdate(base)
        subprocess.run([f"{QT}/lconvert", "-locations", "none", "-i", base, "-o", os.path.join(i18n, "nyxus-shell.pot")], check=True, capture_output=True)
        for lang in LANGS:
            tr = load_tsv(lang)
            tree = ET.parse(base); root = tree.getroot(); root.set("language", lang)
            n_done = n_all = 0
            for m in root.iter("message"):
                src = m.find("source").text or ""
                tel = m.find("translation")
                n_all += 1
                if src not in tr or not tr[src]:
                    continue
                n_done += 1
                tel.attrib.pop("type", None)
                if m.get("numerus") == "yes":
                    for c in list(tel): tel.remove(c)
                    forms = tr[src].split(" ¦ ")
                    if len(forms) == 1: forms = forms * 2
                    for f in forms[:2]:
                        ET.SubElement(tel, "numerusform").text = f
                else:
                    tel.text = tr[src]
            ts = os.path.join(t, lang + ".ts")
            tree.write(ts, encoding="utf-8", xml_declaration=True)
            subprocess.run([f"{QT}/lconvert", "-locations", "none", "-i", ts, "-o", os.path.join(i18n, lang + ".po")], check=True, capture_output=True)
            subprocess.run([f"{QT}/lrelease", "-silent", ts, "-qm", os.path.join(i18n, lang + ".qm")], check=True, capture_output=True)
            print(f"{lang}: {n_done}/{n_all} messages translated")


main()
