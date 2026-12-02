#!/usr/bin/env python3
"""i18n-add.py FILE — FILE has lines  source ‖ spanish ‖ french  (separator is space,U+2016,space; or TABs; same escapes as the .tsv);
appends them to i18n/es.tsv and i18n/fr.tsv (skipping sources already there)."""
import os, sys
R = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "i18n")
have = {l: {x.split("\t", 1)[0] for x in open(f"{R}/{l}.tsv", encoding="utf-8") if "\t" in x} for l in ("es", "fr")}
add = {"es": [], "fr": []}; bad = 0
for n, line in enumerate(open(sys.argv[1], encoding="utf-8"), 1):
    line = line.rstrip("\n")
    if not line: continue
    f = line.split(" ‖ ") if " ‖ " in line else line.split("\t")
    if len(f) != 3 or not f[1] or not f[2]:
        print(f"line {n}: need 3 columns: {line[:50]!r}"); bad += 1; continue
    for l, t in (("es", f[1]), ("fr", f[2])):
        if f[0] not in have[l]: add[l].append(f"{f[0]}\t{t}\n"); have[l].add(f[0])
for l in add: open(f"{R}/{l}.tsv", "a", encoding="utf-8").writelines(add[l])
print("added", len(add["es"]), "es /", len(add["fr"]), "fr;", bad, "bad lines")
