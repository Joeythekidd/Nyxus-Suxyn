#!/usr/bin/env python3
"""gen-ipc-doc.py [QML-ROOT] — print docs/dev/IPC.md: every `qs ipc call` target and its functions,
found by scanning the IpcHandler blocks in the QML tree. Only functions declared directly inside an
IpcHandler are listed (nested helpers are private to the handler).
    python3 -I scripts/gen-ipc-doc.py quickshell > docs/dev/IPC.md
"""
import glob, os, re, sys

root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "quickshell")
rows = {}
for f in sorted(glob.glob(root + "/**/*.qml", recursive=True)):
    rel = os.path.relpath(f, root)
    if rel.split(os.sep)[0] in ("tests", "pv", ".git"):
        continue
    s = open(f, errors="replace").read()
    s = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group(0)), s, flags=re.S)
    s = re.sub(r"(?m)^\s*//.*$", "", s)
    for m in re.finditer(r"IpcHandler\s*\{", s):
        i = m.end(); d = 1; j = i
        while j < len(s) and d > 0:
            d += (s[j] == "{") - (s[j] == "}"); j += 1
        body = s[i:j - 1]
        t = re.search(r'target\s*:\s*"([^"]+)"', body)
        if not t:
            continue
        fns = []; dd = 0; k = 0
        while k < len(body):
            c = body[k]
            if c == "{": dd += 1
            elif c == "}": dd -= 1
            elif dd == 0 and body.startswith("function", k) and (k == 0 or not body[k - 1].isalnum()):
                mm = re.match(r"function\s+(\w+)\s*\(([^)]*)\)\s*(?::\s*(\w+))?", body[k:])
                if mm:
                    args = ", ".join(a.strip().split(":")[0].strip() + (":" + a.split(":")[1].strip() if ":" in a else "")
                                     for a in mm.group(2).split(",") if a.strip())
                    fns.append((mm.group(1), args, mm.group(3) or "void"))
            k += 1
        e = rows.setdefault(t.group(1), {"files": set(), "fns": {}})
        e["files"].add(rel)
        for n, a, r in fns:
            e["fns"][n] = (a, r)

print("""# IPC reference

The Nyxus shell is one Quickshell (`qs`) process. Everything outside it (key
bindings, `nyxus-*` launchers, helper scripts, tests) talks to it with
`qs ipc call <target> <function> [args...]`.

This page is **generated** from the `IpcHandler` blocks in `quickshell/`:

    python3 -I scripts/gen-ipc-doc.py quickshell > docs/dev/IPC.md

Regenerate it when you add or change a handler (`scripts/check-ipc-doc.py`,
run by `scripts/check-all.sh`, fails while it is stale). Function lists below are
exactly what is declared; the argument names are the QML parameter names and
every argument is passed on the command line as text. Return type `string`
means the call prints that string; `void` prints nothing.

Conventions you will meet (not enforced by the tooling):

- `ready` answers that the app is loaded; `engage` opens or raises it;
  `dismiss` closes it; `state` returns a JSON snapshot for tests and scripts;
  `at(...)` opens at a page, path or section.
- A call to a target that is not loaded prints `Target not found.`. The
  `nyxus-*` launchers use that to fall back to the `nyxus` target
  (for example `qs ipc call calculator engage`, then `qs ipc call nyxus calculator`).
- Quickshell lists everything live: `qs ipc show`.

**Pitfall:** a function defined only inside an `IpcHandler { }` is private to
that handler object. Calling it as `someId.fn()` from the rest of the file
fails at runtime. Put shared logic at the component root and have the handler
call it. `scripts/check_qml.py` (run by `scripts/check-all.sh`) flags this.

Example:

    qs ipc call nyxus launcher
    qs ipc call files at ~/Pictures
    qs ipc call sysmon state
""")
print(f"{len(rows)} targets.\n")
print("| Target | Defined in | Functions |")
print("|---|---|---|")
for t in sorted(rows):
    e = rows[t]
    fl = ", ".join(f"`{n}({a})`" + ("" if r == "string" else f" -> {r}") for n, (a, r) in e["fns"].items())
    print(f"| `{t}` | {', '.join('`quickshell/' + x + '`' for x in sorted(e['files']))} | {fl} |")
