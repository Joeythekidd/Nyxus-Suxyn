#!/usr/bin/env python3
"""test_lock_release.py [ROOT] - nothing but a PAM success may unlock the lock (lock-ipc-release-1212).

`qs ipc call lock release` used to unlock without a password, for every process of this user. This reads the QML
(no Quickshell needed) and fails when a second way out appears:
  1. Lock.qml's unlockProven() is called from exactly two places, both on a PAM Success;
  2. lockPersist.engaged is only cleared in engage() (re-arm), unlockProven() and on the compositor's refusal;
  3. the handler with target "lock" never calls an unlock and never answers "released";
  4. no other file reaches into the lock (unlockProven, the old release()).
It then plants each of those mistakes in a copy and checks that they are found."""
import glob, os, re, sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
HOSTS = ("shell.qml", "lock-shell.qml")      # the files that own a Lock / an IpcHandler "lock"


def code(text):
    text = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group(0)), text, flags=re.S)
    return "\n".join(re.sub(r"(^|\s)//.*$", r"\1", line) for line in text.split("\n"))


def block(text, start):
    """the {...} that opens at or after start"""
    i = text.index("{", start); depth = 0
    for j in range(i, len(text)):
        depth += (text[j] == "{") - (text[j] == "}")
        if depth == 0:
            return text[i:j + 1]
    raise ValueError("unbalanced braces")


def problems(files):
    bad = []
    lock = code(files["Lock.qml"])
    calls = [l.strip() for l in lock.split("\n") if "unlockProven" in l and "function unlockProven" not in l]
    if lock.count("function unlockProven(): void") != 1:
        bad.append("Lock.qml: unlockProven() is not defined exactly once")
    if len(calls) != 2 or not (any("PamResult.Success" in c for c in calls)
                              and any(c.startswith('if (word === "accepted")') for c in calls)):
        bad.append("Lock.qml: unlockProven() is called from somewhere other than the two PAM results: %s" % calls)
    if len(re.findall(r'PamResult\.Success \? "accepted"', lock)) != 1 or lock.count('"accepted"') != 2:
        bad.append('Lock.qml: "accepted" no longer comes from PamResult.Success alone')
    body = {n: block(lock, lock.index("function %s(" % n)) for n in ("engage", "unlockProven") if "function %s(" % n in lock}
    clears = len(re.findall(r"lockPersist\.engaged\s*=(?!=)(?!\s*true\b)", lock))
    if clears != 3 or "lockPersist.engaged = false" not in body.get("unlockProven", "") or "lockPersist.engaged = false" not in body.get("engage", ""):
        bad.append("Lock.qml: lockPersist.engaged is cleared in %d places, expected 3" % clears)
    if re.search(r"sessionLock\.(locked\s*=[^=]|unlock)", lock):
        bad.append("Lock.qml: sessionLock is unlocked directly")
    if "IpcHandler" in lock:
        bad.append("Lock.qml: has an IpcHandler")
    seen = 0
    for name, text in files.items():
        if name == "Lock.qml":
            continue
        text = code(text)
        if "unlockProven" in text:
            bad.append("%s: calls unlockProven()" % name)
        if re.search(r"\bnyxLock\.(release|engaged\s*=[^=])", text):
            bad.append("%s: releases the lock" % name)
        for m in re.finditer(r"IpcHandler\s*\{", text):
            h = block(text, m.start())
            if not re.search(r'target:\s*"lock"', h):
                continue
            seen += 1
            for call in re.findall(r"nyxLock\.(\w+)", h):
                if call not in ("locked", "engage"):
                    bad.append('%s: the "lock" IPC handler uses nyxLock.%s' % (name, call))
            if '"released"' in h:
                bad.append('%s: the "lock" IPC handler answers "released"' % name)
    if not seen:
        bad.append('no IpcHandler with target "lock" found')
    return bad


def main():
    files = {}
    for f in sorted(glob.glob(ROOT + "/*.qml")):
        with open(f, errors="replace") as fh:
            files[os.path.basename(f)] = fh.read()
    found = problems(files)
    for p in found:
        print("FAIL  " + p)
    host = next(h for h in HOSTS[::-1] if h in files and "function engage(): string" in files[h])
    plants = {
        "IPC calls the unlock": (host, 'return "ready"; }', 'return "ready"; }\n        function open(): string { nyxLock.unlockProven(); return "x"; }'),
        "IPC clears engaged": (host, 'return "ready"; }', 'return "ready"; }\n        function open(): string { nyxLock.engaged = false; return "x"; }'),
        "the old release is back": (host, 'return "ready"; }', 'return "ready"; }\n        function drop(): string { nyxLock.release(); return "released"; }'),
        "a timer unlocks": ("Lock.qml", "    PamContext {\n        id: proofPam", "    Timer { onTriggered: lock.unlockProven() }\n    PamContext {\n        id: proofPam"),
        "a refused password unlocks": ("Lock.qml", 'result === PamResult.Error ? "error" : "refused"', 'result === PamResult.Error ? "error" : "accepted"'),
        "an extra engaged = false": ("Lock.qml", "    PamContext {\n        id: proofPam", "    Timer { onTriggered: lockPersist.engaged = false }\n    PamContext {\n        id: proofPam"),
    }
    missed = 0
    for what, (name, old, new) in plants.items():
        if files[name].count(old) != 1:
            print("FAIL  plant '%s': its anchor is not in %s once" % (what, name)); missed += 1; continue
        if len(problems({**files, name: files[name].replace(old, new)})) <= len(found):
            print("FAIL  planted and not found: " + what); missed += 1
    print("lock release: %d problem(s), %d of %d planted mistakes found" % (len(found), len(plants) - missed, len(plants)))
    return 1 if found or missed else 0


if __name__ == "__main__":
    sys.exit(main())
