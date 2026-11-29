#!/usr/bin/env python3
# tierpairs.py <SetDiscArt.js>: for every name drawn at both tiers, is the small glyph the disc's drawing?
# Compares the element sequence (tag + geometry attributes + colour slots), ignoring stroke widths and the
# outer placement transform. Prints SAME / DOT-RADIUS-ONLY / DIFFERENT per name.
import re, json, sys, xml.etree.ElementTree as ET
s = open(sys.argv[1]).read()
def obj(n): return json.loads(re.search(r"var %s = (\{.*?\});\n" % n, s, re.S).group(1))
ART, SM = obj("ART"), obj("SM")
GEO = ("d", "cx", "cy", "r", "x", "y", "width", "height", "points", "x1", "y1", "x2", "y2", "rx", "fill", "stroke", "opacity")
def seq(m):
    root = ET.fromstring('<g xmlns="http://www.w3.org/2000/svg">' + m + '</g>')
    out = []
    for el in root.iter():
        tag = el.tag.split("}")[1]
        if tag == "g": continue
        out.append((tag,) + tuple((k, el.attrib.get(k)) for k in GEO if k in el.attrib))
    return out
res = {}
for n in sorted(set(ART) & set(SM)):
    a, b = seq(ART[n]), seq(SM[n])
    if a == b: res[n] = "SAME"; continue
    if len(a) == len(b) and all(x[0] == y[0] for x, y in zip(a, b)):
        diffs = [(i, x, y) for i, (x, y) in enumerate(zip(a, b)) if x != y]
        if all(x[0] == "circle" and dict(x[1:]).get("cx") == dict(y[1:]).get("cx") and dict(x[1:]).get("cy") == dict(y[1:]).get("cy") for i, x, y in diffs):
            res[n] = "DOT-RADIUS-ONLY " + "; ".join("r %s vs %s" % (dict(x[1:]).get("r"), dict(y[1:]).get("r")) for i, x, y in diffs); continue
    res[n] = "DIFFERENT (art %d elements, sm %d)" % (len(a), len(b))
for n, v in res.items(): print("%-34s %s" % (n, v))
print("SUMMARY", sum(1 for v in res.values() if v == "SAME"), "same,", sum(1 for v in res.values() if v.startswith("DOT")), "dot radius only,", sum(1 for v in res.values() if v.startswith("DIFF")), "different;", len(set(ART) ^ set(SM)), "single-tier names")
