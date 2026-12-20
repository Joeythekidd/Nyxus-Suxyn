#!/usr/bin/env python3
"""repo-tidy-1212 (DA-040): the tree carries no backup folders or bytecode, and .gitignore keeps them out.
Usage: python3 tests/test_repo_clean.py [TREE]   (TREE defaults to the parent of tests/)"""
import os, sys, fnmatch

root = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
bad = []
for dp, dns, fns in os.walk(root):
    dns[:] = [d for d in dns if d != ".git"]
    for d in dns:
        if d == "__pycache__" or fnmatch.fnmatch(d, ".setpage-bak-*") or fnmatch.fnmatch(d, ".tape-bak-*"):
            bad.append(os.path.relpath(os.path.join(dp, d), root))
    for f in fns:
        if f.endswith(".pyc"):
            bad.append(os.path.relpath(os.path.join(dp, f), root))
ign = open(os.path.join(root, ".gitignore")).read().split()
need = ["__pycache__/", "*.pyc", ".setpage-bak-*/", ".tape-bak-*/"]
miss = [n for n in need if n not in ign]
if bad or miss:
    print("FAIL leftovers in tree:", bad, "missing .gitignore lines:", miss)
    sys.exit(1)
print("PASS repo-clean (no backup folders, no bytecode, .gitignore covers them)")
