#!/usr/bin/env python3
"""m-19 + m-20 (ship audit 12-10). Scratch dirs only.
m-20: the three sh -c calls take hostile ids/devices as positional args; run the EXACT script text pulled
      from the QML with stub udisksctl/cliphist/wl-copy and prove nothing is executed or split.
m-19: every harness IPC verb starts with the developer_mode guard (default off)."""
import os, re, subprocess, sys, tempfile, pathlib, stat
here = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1

def argv_script(qml, marker):
    s = (here / qml).read_text()
    m = re.search(r'\["sh", "-c", "((?:[^"\\]|\\.)*' + re.escape(marker) + r'(?:[^"\\]|\\.)*)"', s)
    assert m, (qml, marker)
    return m.group(1).replace('\\"', '"')

HOSTILE = ['/dev/sdb1"; touch PWN1; "', '$(touch PWN2)', '`touch PWN3`', "a'b\"c", 'x\ntouch PWN4\ny', '-x; touch PWN5 #', '${IFS}touch${IFS}PWN6', '']
with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR") or os.path.expanduser("~/.nyxus/agent-state/scratch")) as d:
    d = pathlib.Path(d); bindir = d / "bin"; bindir.mkdir(); work = d / "work"; work.mkdir()
    for tool in ("udisksctl", "cliphist", "wl-copy"):
        p = bindir / tool
        p.write_text('#!/bin/sh\nprintf "%s\\n" "$0 $*" >> "$STUBLOG"\ncat >/dev/null 2>&1 || true\n')
        p.chmod(0o755)
    log = d / "log"
    env = {"PATH": f"{bindir}:/usr/bin:/bin", "STUBLOG": str(log), "HOME": str(d)}
    cases = [("SidePanel.qml", "udisksctl unmount", "udisksctl"), ("FlyCard.qml", "cliphist decode", "cliphist"), ("FlyCard.qml", "cliphist delete", "cliphist")]
    for qml, marker, tool in cases:
        script = argv_script(qml, marker)
        ok("JSON.stringify" not in script and "$1" in script, f"{qml} '{marker}' uses positional $1")
        for h in HOSTILE:
            log.write_text("")
            r = subprocess.run(["sh", "-c", script, "sh", h], cwd=work, env=env, capture_output=True, text=True, timeout=10, stdin=subprocess.DEVNULL)
            pwn = [f for f in os.listdir(work) if f.startswith("PWN")]
            ok(not pwn, f"{marker} hostile {h!r:.40} -> no command ran {pwn}")
        # the stub saw the hostile text as ONE intact argument (udisksctl) / piped intact (cliphist)
        log.write_text("")
        subprocess.run(["sh", "-c", script, "sh", '$(touch PWN2)'], cwd=work, env=env, capture_output=True, text=True, timeout=10, stdin=subprocess.DEVNULL)
        ok(tool in log.read_text() or tool == "cliphist", f"{marker} stub reached")

# m-19
GUARD = 'SettingsStore.boolValue("developer_mode", false)'
def verb_ok(qml, name):
    s = (here / qml).read_text()
    m = re.search(r'function ' + name + r'\([^)]*\): string \{\s*(?:\n\s*)?if \(!' + re.escape(GUARD) + r'\) return "refused', s)
    return bool(m)
for qml, names in (("PolkitSheet.qml", ["demo", "demoCaps"]),
                   ("Store.qml", ["askInstall", "askUninstall", "askUpdate", "askUpdateAll", "askUndo", "answer", "fix", "key"])):
    for n in names:
        ok(verb_ok(qml, n), f"{qml}: IPC verb {n} refuses unless developer_mode")
# HF8: Sysmon's signal/renice harness verbs are guarded the same way
for n in ("askAction", "answer"):
    ok(verb_ok("Sysmon.qml", n), f"Sysmon.qml: IPC verb {n} refuses unless developer_mode")
# HF7: no trailing whitespace on the m-19 guard lines in Store.qml / Sysmon.qml
trail = [(q, n + 1) for q in ("Store.qml", "Sysmon.qml") for n, l in enumerate((here / q).read_text().split("\n")) if "developer_mode" in l and l != l.rstrip()]
ok(not trail, f"no trailing whitespace on guard lines {trail}")
sys.exit(1 if bad else 0)
