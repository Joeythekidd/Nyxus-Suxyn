#!/usr/bin/env python3
"""check_qml.py <qml-root> — two static QML checks (clean-build P3a).

 1. qmldir completeness: a type X instantiated by name in a .qml file must resolve:
    - If a directory has a qmldir, Qt/Quickshell disables implicit sibling-file type synthesization
      ("Found qmldir file, qmldir synthesization will be disabled"), so X.qml sitting beside its user
      (or in an imported qmldir-governed directory) does NOT count unless that qmldir declares X.
    - If a directory has NO qmldir, sibling X.qml files in that directory (or an imported qmldir-free
      directory) resolve implicitly.
    - Files loaded by URL (e.g. `Loader { source: "X.qml" }`) are unaffected.
    - Names with no X.qml anywhere in the tree are Qt / Quickshell built-ins and are not judged.
 2. IPC-hidden functions: a function defined only INSIDE an IpcHandler { } block is private to that
    handler object. Calling it as `<id>.fn(...)` from the rest of the file (a Connections / Timer / other
    handler) fails at runtime, and the fence cannot show it (no Hyprland events). Define it at the
    component root instead.
Exit 1 on any finding.
"""
import os, re, sys

root = os.path.abspath(sys.argv[1])
qmls = []
by_dir = {}
qmldirs = {}  # dir_abs -> (public_types, internal_types)

for d, dirs, files in os.walk(root):
    dirs[:] = [x for x in dirs if x not in (".git", "tests", "pv", "node_modules")]
    if "qmldir" in files:
        pub, priv = set(), set()
        with open(os.path.join(d, "qmldir"), encoding="utf-8") as fh:
            for line in fh:
                line = line.split("#", 1)[0].strip()
                m = re.match(r"^(?:(singleton|internal)\s+)?([A-Z]\w*)\s+(?:[\d.]+\s+)?(\S+\.(?:qml|js|mjs))$", line)
                if m:
                    (priv if m.group(1) == "internal" else pub).add(m.group(2))
        qmldirs[d] = (pub, priv)
    for f in files:
        if f.endswith(".qml"):
            p = os.path.join(d, f)
            qmls.append(p)
            by_dir.setdefault(d, set()).add(f[:-4])

if root not in qmldirs:
    print("no qmldir in", root)

by_name = {}
for p in qmls:
    by_name.setdefault(os.path.basename(p)[:-4], []).append(p)


def dir_types(d, include_internal=False):
    """Types a directory exposes by name: only its qmldir entries if it has a qmldir, else all *.qml in it."""
    if d in qmldirs:
        pub, priv = qmldirs[d]
        return pub | priv if include_internal else pub
    return by_dir.get(d, set())


root_pub = qmldirs[root][0] if root in qmldirs else set()


def strip(src):
    def repl(m):
        tok = m.group(0)
        if tok.startswith("/*"):
            return re.sub(r"[^\n]", " ", tok)
        if tok.startswith("//"):
            return ""
        return '""'
    return re.sub(r'/\*.*?\*/|//[^\n]*|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'', repl, src, flags=re.S)


def blocks(src, head):
    """(start, end) of each `head { ... }` body (brace matched)."""
    out = []
    for m in re.finditer(head + r"\s*\{", src):
        i, depth = m.end(), 1
        while i < len(src) and depth:
            depth += {"{": 1, "}": -1}.get(src[i], 0)
            i += 1
        out.append((m.end(), i))
    return out


bad = []
for p in qmls:
    with open(p, encoding="utf-8", errors="replace") as fh:
        raw = fh.read()
    rel = os.path.relpath(p, root)
    here = os.path.dirname(p)
    stem = os.path.basename(p)[:-4]
    if re.match(r"\s*pragma\s+Singleton", raw[:400]):
        reg_here = dir_types(here, include_internal=True) if here in qmldirs else root_pub
        if stem not in reg_here:
            bad.append(f"{rel}: a singleton that is not registered in qmldir ('{stem} is not defined' at runtime)")
    src = strip(raw)
    imported = set()
    aliased_dirs = {}
    all_aliases = set()
    for m in re.finditer(r'^\s*import\s+("([^"]+)"|\S+(?:\s+[\d.]+)?)(?:\s+as\s+(\w+))?', raw, re.M):
        imp_path, alias = m.group(2), m.group(3)
        if alias:
            all_aliases.add(alias)
        if imp_path and not imp_path.endswith((".js", ".mjs")):
            target = os.path.normpath(os.path.join(here, imp_path))
            if alias:
                aliased_dirs[alias] = target
            else:
                imported.add(target)
    local_decls = set(re.findall(r"\bcomponent\s+([A-Z]\w*)\s*:", src))
    local_decls |= set(re.findall(r"\benum\s+([A-Z]\w*)\s*\{", src))
    avail = set(dir_types(here, include_internal=True)) | root_pub | local_decls
    for imp_dir in imported:
        avail |= dir_types(imp_dir, include_internal=False)
    for name in set(re.findall(r"(?<![\w.\"])([A-Z]\w*)\s*\{", src)):
        if name not in by_name or name in avail:
            continue
        if here in qmldirs and any(os.path.dirname(q) == here for q in by_name[name]):
            bad.append(f"{rel}: type {name} exists ({os.path.relpath(by_name[name][0], root)}) beside this file, but this directory's qmldir does not list it")
        elif any(os.path.dirname(q) in imported and os.path.dirname(q) in qmldirs for q in by_name[name]):
            bad.append(f"{rel}: type {name} exists ({os.path.relpath(by_name[name][0], root)}) in an imported directory, but that directory's qmldir does not list it")
        else:
            bad.append(f"{rel}: type {name} exists ({os.path.relpath(by_name[name][0], root)}) but is not in qmldir and not beside this file")
    for owner, part in set(re.findall(r"(?<![\w.\"])([A-Z]\w*)\.([A-Z]\w*)\s*\{", src)):
        if owner in aliased_dirs:
            imp_dir = aliased_dirs[owner]
            if part in by_name and part not in dir_types(imp_dir, include_internal=False):
                bad.append(f"{rel}: type {owner}.{part} exists ({os.path.relpath(by_name[part][0], root)}) but is not listed in {os.path.relpath(imp_dir, root)}/qmldir")
        elif owner not in all_aliases and owner in by_name and owner not in avail:
            bad.append(f"{rel}: type {owner} (used as {owner}.{part}) exists ({os.path.relpath(by_name[owner][0], root)}) but is not listed in qmldir")
    # 2. IPC-hidden functions
    ipc = blocks(src, r"IpcHandler")
    if not ipc:
        continue
    def inside(pos):
        return any(a <= pos < b for a, b in ipc)
    hidden = {}
    outside = set()
    for m in re.finditer(r"\bfunction\s+(\w+)\s*\(", src):
        (hidden.setdefault(m.group(1), m.start()) if inside(m.start()) else outside.add(m.group(1)))
    m0 = re.search(r"\bid\s*:\s*(\w+)", src)
    ids = {m0.group(1)} if m0 else set()      # only the component root: its functions are the ones a handler hides
    for fn in hidden:
        if fn in outside:
            continue
        for m in re.finditer(r"\b(\w+)\.%s\s*\(" % re.escape(fn), src):
            if m.group(1) in ids and not inside(m.start()):
                line = src.count("\n", 0, m.start()) + 1
                bad.append(f"{rel}:{line}: {m.group(1)}.{fn}() is defined only inside an IpcHandler; define it at the component root")
                break
for b in sorted(set(bad)):
    print("FAIL", b)
print(f"qml scan: {len(qmls)} files, {len(bad)} problem(s)")
sys.exit(1 if bad else 0)
