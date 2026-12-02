#!/usr/bin/env python3
"""Fails when i18n/nyxus-shell.pot is stale against the code, or when a translation breaks a
placeholder (%1 %n) or keyboard accelerator (&x) of its source.  Run from anywhere."""
import os, re, subprocess, sys, tempfile
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
bad = 0
with tempfile.TemporaryDirectory() as t:
    fresh = os.path.join(t, "fresh.pot")
    subprocess.run([sys.executable, os.path.join(ROOT, "scripts", "i18n-build.py"), "--pot-to", fresh], check=True)
    if open(fresh, encoding="utf-8").read() != open(os.path.join(ROOT, "i18n", "nyxus-shell.pot"), encoding="utf-8").read():
        print("check-i18n: i18n/nyxus-shell.pot is STALE — run: python3 scripts/i18n-build.py"); bad = 1
def toks(s):
    return sorted(re.findall(r"%\d|%n|&\w", s))
for lang in ("es", "fr"):
    p = os.path.join(ROOT, "i18n", lang + ".tsv")
    if not os.path.exists(p): continue
    for i, line in enumerate(open(p, encoding="utf-8"), 1):
        if not line.strip() or line.startswith("#! ") or "\t" not in line: continue
        a, b = line.rstrip("\n").split("\t", 1)
        forms = b.split(" ¦ ")
        if b and any(toks(a) != toks(f) for f in forms if "%n" not in a or True) and not all(toks(a) == toks(f) for f in forms):
            # a plural source may legitimately drop %n in the "one" form
            if "%n" in a and all(toks(a) == sorted(toks(f) + (["%n"] if "%n" not in f else [])) for f in forms):
                continue
            print(f"check-i18n: {lang}.tsv:{i}: placeholders/accelerators differ: {a[:60]!r}"); bad = 1
sys.exit(bad)
