#!/usr/bin/env python3
"""T-0218: the small GTK tools wear the Control Board's wine line, matte (opt/nyxus/nyxus_glass.py BOARD_CSS).

The sheet is read from the module itself (run, no window), so what is checked is what a tool gets:
  1. a card has no picture (no sheen, no lit head), no shadow, and one hairline in the wine;
  2. the only gradient in the sheet is the usage meter's, and a busy or hot meter is left to its own colour;
  3. it stands above every tool's own sheet and below the window's controls;
  4. both ways a tool can be dressed (apply_glass, install_chrome) put it on;
  5. the three wine values are Theme.qml's.
"""
import os
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
OPT = REPO / "opt/nyxus"
bad = 0


def ok(cond, what, got=""):
    global bad
    bad += not cond
    print(("ok   " if cond else "FAIL ") + what + ("" if cond else "  [%s]" % (got,)))


r = subprocess.run([sys.executable, "-B", "-c", "import nyxus_glass as g; print(g.__file__); print(g.BOARD_PRIORITY_STEP); print(g.BOARD_CSS)"],
                   env=dict(os.environ, NYXUS_APP_DIR=str(OPT), PYTHONPATH=str(OPT)), capture_output=True, text=True)
where, step, css = (r.stdout.split("\n", 2) + ["", "", ""])[:3]
ok(r.returncode == 0 and Path(where) == OPT / "nyxus_glass.py", "the sheet is this tree's", (where, r.stderr[-300:]))
css = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
rules = [(m.group(1).strip(), m.group(2)) for m in re.finditer(r"([^{}]+)\{([^{}]*)\}", css)]
card = next((b for s, b in rules if s.startswith(".card, .nyx-card,")), "")
ok("background-image: none" in card and "box-shadow: none" in card, "a card is matte: no picture, no shadow", card)
ok(re.search(r"border: 1px solid rgba\(112, 24, 72, 0\.\d+\)", card) is not None, "a card has one hairline in the wine", card)
grad = [s for s, b in rules if "gradient(" in b]
ok(len(grad) == 1 and "progress" in grad[0], "the only gradient is the usage meter's", grad)
ok(grad and grad[0].count(":not(.busy):not(.hot)") == 2, "a busy or hot meter keeps its own colour", grad)

chrome = (OPT / "nyxus_chrome.py").read_text(encoding="utf-8")
controls = int(re.search(r"^CONTROLS_PRIORITY_STEP = (\d+)", chrome, re.M).group(1))
rungs = {f.name: [int(n) for n in re.findall(r"PRIORITY_USER\s*\+\s*(\d+)\)", f.read_text(encoding="utf-8"))] for f in OPT.glob("nyxus_*.py")}
top = max(n for v in rungs.values() for n in v)
ok(top < int(step or 0) < controls, "its rung is above the tools' own sheets and below the window's controls", (top, step, controls))
glass = (OPT / "nyxus_glass.py").read_text(encoding="utf-8")
ok("wear_board(window.get_display())" in glass[glass.index("def apply_glass("):], "apply_glass puts it on")
ok("wear_board(disp)" in chrome[chrome.index("def _install_global_css"):], "install_chrome puts it on")

theme = (REPO / "quickshell/Theme.qml").read_text(encoding="utf-8")
for name, value in (("poolGlass", "#340e28"), ("wineLine", "#701848"), ("wineGraph", "#9d3a6f")):
    m = re.search(name + r":.*?Qt\.rgba\((\d+)/255, (\d+)/255, (\d+)/255", theme)
    ok(m is not None and "#%02x%02x%02x" % tuple(map(int, m.groups())) == value and value in glass, "%s is the shell's (%s)" % (name, value), m and m.groups())
print("test_t0218_tools: " + ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
