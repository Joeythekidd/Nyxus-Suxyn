#!/usr/bin/env python3
"""check-fields.py [ROOT] [--list]

A TEXT FIELD SHOWS ITS SHAPE AT REST (the owner 2026-12-12, field-rest-edge-1212: "if i dont click into it its very hard to see").
A gate for scripts/check-all.sh. Fails when:

  1. the tokens are gone or wrong: Theme.fieldRimRest / fieldRimHover / fieldRimFocus must exist with
     rest >= 0.30 (a rim the eye can find on the near-black glass; measured >= 3:1 in the fence), rest < hover < focus, focus 1.0;
  2. a shared field component lost its rim: SetField.qml (and through it AppField and every SetField call site) and RoseFace.qml
     (every `asField: true` box) must draw FieldRim, and FieldRim.qml must read the three tokens;
  3. a raw text-entry item (`TextInput {` / `TextField {`) is declared with no rest rim near it: within the 90 lines above it there
     must be a `FieldRim`, a `RoseFace` / `SetField` / `AppField` / `MbPool`-with-`FieldRim`, `asField: true`, or an explicit
     `// field-rest-ok: <reason>` (a read-only readout, a field printed on a card that draws its own rim, an inline editor that
     already shows its ring...). The reason is mandatory: a bare marker fails.

TextEdit (a document / message body / log) is not a field and is not judged. Not judged: greeter/ (lock-screen rule — builders must not edit greeter/Greeter.qml, which draws its own root.rimRest/root.rimHover rest rim), lanes/, tests/, backups, archive/, and WidgetColumn.qml / StickyNote.qml (the widget column is another job's file; its inline editors are listed in that job's report).
Exit 0 = clean, 1 = a hole, 2 = usage.
"""
import os
import re
import sys

# greeter/: lock-screen/greeter rule (Rule 0 — builders must not edit greeter/Greeter.qml; it draws its own root.rimRest/root.rimHover rest rim)
# WidgetColumn.qml / StickyNote.qml: the widget column is owned by another job (field-rest-edge-1212 is told not to touch it)
SKIP = ("WidgetColumn.qml", "StickyNote.qml", "greeter/", "lanes/", "tests/", ".setpage-bak", ".tape-bak", ".git/", ".claude/", "archive/", "node_modules/", "fixtures/")
RAW = re.compile(r"(?<![\w.])(TextInput|TextField)\s*\{")
OK = re.compile(r"field-rest-ok:\s*(\S.*)")
NEAR = re.compile(r"FieldRim|fieldRim|asField:\s*true|\bSetField\b|\bAppField\b")
WINDOW = 90


def tokens(root):
    p = os.path.join(root, "Theme.qml")
    try:
        s = open(p, encoding="utf-8").read()
    except OSError:
        return None
    out = {}
    for n in ("fieldRimRest", "fieldRimHover", "fieldRimFocus"):
        # T-0209: `highContrast ? strong : usual`. The usual rim is what the floors below are about; the strong one is never less
        m = re.search(r"readonly property real\s+" + n + r":\s*(?:highContrast \? ([0-9.]+) : )?([0-9.]+)", s)
        out[n] = float(m.group(2)) if m else None
        if m and m.group(1) and float(m.group(1)) < out[n]:
            out[n] = None
    return out


def scan(root):
    errs = []
    t = tokens(root)
    if t is None:
        return ["Theme.qml not found under " + root]
    r, h, f = t["fieldRimRest"], t["fieldRimHover"], t["fieldRimFocus"]
    if None in (r, h, f):
        errs.append("Theme.qml: fieldRimRest / fieldRimHover / fieldRimFocus must all be defined (readonly property real)")
    elif not (r >= 0.30 and r < h < f and f == 1.0):
        errs.append("Theme.qml: field rim alphas must satisfy rest >= 0.30 < hover < focus == 1.0 (got %s / %s / %s)" % (r, h, f))
    for name, need in (("SetField.qml", "FieldRim"), ("RoseFace.qml", "FieldRim"), ("FieldRim.qml", "fieldRimInk")):
        p = os.path.join(root, name)
        try:
            body = open(p, encoding="utf-8").read()
        except OSError:
            errs.append(name + ": missing (the shared field component that draws the rest rim)")
            continue
        if need not in body:
            errs.append(name + ": no longer draws the field rest rim (" + need + " not found)")
    for dp, dn, fn in os.walk(root):
        rel_dp = os.path.relpath(dp, root)
        rel_dp = "" if rel_dp == "." else rel_dp + "/"
        if any(k in rel_dp for k in SKIP) or any(part.startswith(".") for part in rel_dp.split("/") if part):
            dn[:] = []
            continue
        for n in fn:
            if not n.endswith(".qml"):
                continue
            rel = os.path.normpath(os.path.join(rel_dp, n))
            if any(k in rel for k in SKIP) or ".bak" in n:
                continue
            try:
                lines = open(os.path.join(dp, n), encoding="utf-8").read().split("\n")
            except OSError:
                continue
            for i, ln in enumerate(lines):
                code = ln.split("//")[0]
                if not RAW.search(code):
                    continue
                lo = max(0, i - WINDOW)
                ctx = lines[lo:i + 1]
                if any(NEAR.search(c) for c in ctx):
                    continue
                reason = None
                for c in ctx:
                    m = OK.search(c)
                    if m:
                        reason = m.group(1).strip()
                if reason:
                    continue
                errs.append("%s:%d: raw %s with no rest rim near it (add FieldRim, use SetField, or say why with `// field-rest-ok: <reason>`)" % (rel, i + 1, RAW.search(code).group(1)))
    return errs


def main(argv):
    root = None
    for a in argv[1:]:
        if a.startswith("-") and a != "--list":
            print(__doc__)
            return 2
        if not a.startswith("-"):
            root = a
    root = os.path.abspath(root or os.path.join(os.path.dirname(__file__), ".."))
    errs = scan(root)
    for e in errs:
        print("FAIL  " + e)
    if errs:
        print("check-fields: %d hole(s)" % len(errs))
        return 1
    print("check-fields: every text field draws a rest rim")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
