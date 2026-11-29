#!/usr/bin/env python3
# fa-coverage.py [tree] - lane 1 harness test. FAILS (exit 1) when any Font Awesome / private-use code point
# that a .qml or .js file in the tree passes (outside // comments and outside lanes/) does not resolve to a
# house drawing through SetIcons.js: either it is missing from the FA table, or the table names a glyph that
# no drawing has. Prints "FA-TEST PASS|FAIL <code> <files>" per code point and a summary line.
import re, os, sys, json
tree = sys.argv[1] if len(sys.argv) > 1 else "."
def src(n): return open(os.path.join(tree, n), encoding="utf-8").read()
seticons, nyx, art = src("SetIcons.js"), src("NyxIcons.js"), src("SetDiscArt.js")
fa = dict(re.findall(r'"([0-9a-f]{4})": "([A-Za-z0-9-]+)"', seticons[seticons.index("var FA = {"):seticons.index("};", seticons.index("var FA = {"))]))
def keys(block_start, text):
    i = text.index(block_start); j = text.index("\n};", i)
    return set(re.findall(r'^\s*"([A-Za-z0-9-]+)":', text[i:j], re.M))
names = keys("var ICONS = {", nyx) | keys("var EXTRA = {", seticons) | keys("var ALIAS = {", seticons)
for tier in ("ART", "SM"):
    names |= set(json.loads(re.search(r"var %s = (\{.*?\});" % tier, art, re.S).group(1)).keys())
codes = {}
for root, dirs, files in os.walk(tree):
    if "/lanes" in root or "/.git" in root: continue
    for f in files:
        if not f.endswith((".qml", ".js")): continue
        p = os.path.join(root, f)
        try: lines = open(p, encoding="utf-8").read().split("\n")
        except Exception: continue
        for ln in lines:
            code = ln.split("//", 1)[0] if not ln.lstrip().startswith("//") else ""
            for m in re.finditer(r"\\u([ef][0-9a-fA-F]{3})", code): codes.setdefault(m.group(1).lower(), set()).add(f)
            for ch in code:
                if 0xE000 <= ord(ch) <= 0xF8FF: codes.setdefault("%04x" % ord(ch), set()).add(f)
bad = 0
for c in sorted(codes):
    g = fa.get(c)
    ok = g is not None and g in names
    bad += 0 if ok else 1
    print("FA-TEST %s %s -> %s  (%s)" % ("PASS" if ok else "FAIL", c, g if g else "(unmapped)", ", ".join(sorted(codes[c]))))
print("FA-TEST SUMMARY %d code points passed in the tree, %d unresolved" % (len(codes), bad))
sys.exit(1 if bad else 0)
