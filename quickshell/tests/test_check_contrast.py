#!/usr/bin/env python3
"""Self-test of scripts/check-contrast.py: the real Theme.qml passes, and a planted weak value fails."""
import importlib.util
import os
import re
import shutil
import sys
import tempfile

sys.dont_write_bytecode = True      # loading the checker must leave nothing behind in scripts/ (test_repo_clean)
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
spec = importlib.util.spec_from_file_location("cc", os.path.join(ROOT, "scripts", "check-contrast.py"))
cc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cc)


def planted(edit):
    d = tempfile.mkdtemp(prefix="cc-")
    try:
        src = open(os.path.join(ROOT, "Theme.qml")).read()
        out = edit(src)
        assert out != src, "the plant changed nothing"
        open(os.path.join(d, "Theme.qml"), "w").write(out)
        return cc.check(d)
    finally:
        shutil.rmtree(d, ignore_errors=True)


fails = 0
if cc.check(ROOT) != 0:
    print("FAIL: the real Theme.qml does not pass"); fails += 1
plants = {
    "a dim OFF rim": lambda s: re.sub(r"(swOffRimA:\s*highContrast \? \S+ : rd \? )[0-9.]+", r"\g<1>0.10", s),
    "a hollow OFF knob": lambda s: re.sub(r"(swOffKnob:\s*highContrast \? \S+ : rd \? )mbA\([0-9.]+\)", r"\g<1>mbA(0.05)", s),
    "an ON rim quieter than OFF": lambda s: re.sub(r"(swOnRimA:\s*highContrast \? \S+ : rd \? )[0-9.]+", r"\g<1>0.20", s),
    "dark hint text": lambda s: re.sub(r'(mbT3:\s*highContrast \? \S+ : rd \? )"#[0-9A-Fa-f]{6}"', r'\g<1>"#4A444A"', s),
    "a fading picture edge": lambda s: re.sub(r"(rdArtEdgeEnd:\s*rd \? )[0-9.]+", r"\g<1>0.05", s),
    "a dim OFF rim under high contrast": lambda s: re.sub(r"(swOffRimA:\s*highContrast \? )[0-9.]+", r"\g<1>0.38", s),
    "grey hint text under high contrast": lambda s: re.sub(r'(mbT3:\s*highContrast \? )"#[0-9A-Fa-f]{6}"', r'\g<1>"#808080"', s),
    "a hairline picture stroke": lambda s: re.sub(r"(rdArtMinPx:\s*rd \? )[0-9.]+", r"\g<1>0.4", s),
}
for name, edit in plants.items():
    if planted(edit) != 1:
        print("FAIL: %s was not caught" % name); fails += 1
if fails:
    sys.exit(1)
print("test_check_contrast: PASS (%d plants caught)" % len(plants))
