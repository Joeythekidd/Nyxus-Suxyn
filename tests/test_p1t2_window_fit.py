#!/usr/bin/env python3
"""P1-T2 (cycle 2): the work-area fit in AppWindow.qml and Settings.qml.

Two defects the first cut had, held shut here by reading the two files:
  1. The fit must not WRITE implicitWidth / implicitHeight / minimumSize. A write replaces the app's own binding with
     a number (Media sizes itself from `tv`), so an app clamped on a small laptop kept that size on a TV. It lays its
     value over them with three Binding elements that restore the binding when switched off.
  2. The work area must not trust a monitor whose bar zone the compositor has not taken off yet (cold start): where
     the bar is (not the TV, not arcade mode: Prefs.isTvScreen) and the work height is still the whole monitor, the bar's height
     comes off here.
Reads repo files only."""
import pathlib, re, sys

repo = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1

def body(src, name):
    """the text of `function name(...) { ... }`, braces matched"""
    m = re.search(r"\n    function %s\([^)]*\) \{" % re.escape(name), src)
    if not m: return None
    i = m.end(); depth = 1
    while depth and i < len(src):
        depth += {"{": 1, "}": -1}.get(src[i], 0); i += 1
    return src[m.end():i - 1]
def code(s):                                    # comments out
    return re.sub(r"//[^\n]*", "", s)

for f in ("quickshell/AppWindow.qml", "quickshell/Settings.qml"):
    src = (repo / f).read_text(encoding="utf-8")
    fit, area = body(src, "fitToScreen"), body(src, "workArea")
    ok(fit is not None and area is not None, "%s has fitToScreen() and workArea()" % f)
    if fit is None or area is None: continue
    fit, area = code(fit), code(area)
    wrote = re.findall(r"win\.(implicitWidth|implicitHeight|minimumSize)\s*=[^=]", fit)
    ok(not wrote, "%s: fitToScreen() never assigns the window's size or minimum (assigned: %s)" % (f, wrote))
    for prop, val, when in (("implicitWidth", "win._fitW", "win._fitW > 0"), ("implicitHeight", "win._fitH", "win._fitH > 0"),
                            ("minimumSize", "win._fitMin", "win._fitMinOn")):
        pat = r'Binding \{ target: win; property: "%s";\s+value: %s;\s+when: %s;\s+restoreMode: Binding\.RestoreBindingOrValue \}' % (
            prop, re.escape(val), re.escape(when))
        ok(len(re.findall(pat, src)) == 1, "%s: %s is laid over by one Binding that gives the app's own binding back" % (f, prop))
    first = fit.find("win._fitW = 0; win._fitH = 0; win._fitMinOn = false;")
    ok(0 <= first < fit.find("win.minimumSize") and first < fit.find("win.implicitWidth"),
       "%s: the fit steps back to the app's own values before it reads them" % f)
    ok("Math.max(mw, Math.min(ow, aw))" in fit and "Math.max(mh, Math.min(oh, ah))" in fit,
       "%s: the fitted size is never above the room nor below the minimum" % f)
    ok("_held" not in src, "%s: the first cut's held copies are gone" % f)
    ok("const barHere = !Prefs.isTvScreen(m);" in area          # P1-T5: Prefs says which screen is the TV (arcade included)
       and re.search(r"barHere && m\.wh >= m\.h && m\.h > Theme\.chromeH\) \? m\.h - Theme\.chromeH : m\.wh", area) is not None,
       "%s: workArea() takes the bar off a monitor whose zone the compositor has not reported yet (not on a TV)" % f)

bar = (repo / "quickshell/Bar.qml").read_text(encoding="utf-8")
ok("readonly property bool onTv: Prefs.isTvScreen(bar.screen)" in bar and "visible: !bar.onTv && !Prefs.arcadeMode" in bar
   and "exclusiveZone: Theme.chromeH" in bar, "Bar.qml: the bar is where workArea() assumes it is, and reserves Theme.chromeH")
app = (repo / "quickshell/AppWindow.qml").read_text(encoding="utf-8")
ok("win.sizeReady = false; sizeArm.stop(); sizeSettle.stop();" in app, "AppWindow.qml: the size memory is disarmed when the window hides")
ok("const mnW = ra ? Math.min(mn.width, ra.w) : mn.width, mnH = ra ? Math.min(mn.height, ra.h) : mn.height;" in app
   and "if (w >= mnW && h >= mnH" in app, "AppWindow.qml: a remembered size is held against the minimum as fitted to this screen")

print("test_p1t2_window_fit: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
