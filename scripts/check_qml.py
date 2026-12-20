#!/usr/bin/env python3
"""check_qml.py <qml-root> — two static QML checks (clean-build P3a).

 1. qmldir completeness: a type X used in a .qml file must resolve: X is registered in the qmldir next to
    the root, or X.qml sits in the SAME directory as the file using it. A type whose X.qml exists in the
    tree but is not reachable that way would load as "X is not a type" at runtime. (Names with no X.qml
    anywhere are Qt / Quickshell built-ins and are not judged.)
 2. IPC-hidden functions: a function defined only INSIDE an IpcHandler { } block is private to that
    handler object. Calling it as `<id>.fn(...)` from the rest of the file (a Connections / Timer / other
    handler) fails at runtime, and the fence cannot show it (no Hyprland events). Define it at the
    component root instead.
Exit 1 on any finding.
"""
import os, re, sys

root = os.path.abspath(sys.argv[1])
qmls = []
for d, dirs, files in os.walk(root):
    dirs[:] = [x for x in dirs if x not in (".git", "tests", "pv", "node_modules")]
    for f in files:
        if f.endswith(".qml"):
            qmls.append(os.path.join(d, f))
by_name = {}
for p in qmls:
    by_name.setdefault(os.path.basename(p)[:-4], []).append(p)

reg = set()
try:
    for line in open(os.path.join(root, "qmldir"), encoding="utf-8"):
        m = re.match(r"\s*(?:singleton\s+)?(\w+)\s+[\d.]+\s+(\S+)", line)
        if m:
            reg.add(m.group(1))
except OSError:
    print("no qmldir in", root)

def strip(src):
    src = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group(0)), src, flags=re.S)
    src = re.sub(r"//[^\n]*", "", src)
    return re.sub(r'"(?:\\.|[^"\\\n])*"', '""', src)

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
    if re.match(r"\s*pragma\s+Singleton", open(p, encoding="utf-8", errors="replace").read(400)) and os.path.basename(p)[:-4] not in reg:
        bad.append(f"{os.path.relpath(p, root)}: a singleton that is not registered in qmldir ('X is not defined' at runtime)")
    src = strip(open(p, encoding="utf-8", errors="replace").read())
    rel = os.path.relpath(p, root)
    here = os.path.dirname(p)
    imported = {os.path.normpath(os.path.join(here, m)) for m in re.findall(r'^\s*import\s+"([^"]+)"', open(p, encoding="utf-8", errors="replace").read(), re.M)}
    for name in set(re.findall(r"(?<![\w.\"])([A-Z]\w*)\s*\{", src)):
        if name not in by_name or name in reg or re.search(r"\bcomponent\s+%s\s*:" % name, src):
            continue
        if any(os.path.dirname(q) == here or os.path.dirname(q) in imported for q in by_name[name]):
            continue
        bad.append(f"{rel}: type {name} exists ({os.path.relpath(by_name[name][0], root)}) but is not in qmldir and not beside this file")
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
