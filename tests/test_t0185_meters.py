#!/usr/bin/env python3
"""T-0185: one fill for a meter that says how much is used or done, wine into copper.

The owner, 2026-12-24, of the bar at the foot of Files ("87% used", dark wine running into copper): "i still want that
color on things like that or whatever i love that color". So that bar is kept and its fill is the ONE fill of every
meter of its kind under Black from the Glass: a drive, memory, a processor's share, a download or an update.

  1. One token pair in Theme.qml: meterWine (the pool's wine) and meterCopper (the copper that bar already had).
     No file writes either colour as a number of its own.
  2. One painter: MbBar { meter: true }. Its root is the wine, its tip the copper. A reading that is really wrong
     (`full`) ends in the danger colour instead, so copper alone is never a warning.
  3. The meters of that kind ask for it; a slider, a player's position and a battery do not.
  4. The figure beside such a bar is the same copper (and the danger colour when the bar is).
  5. A small graph with no status meaning draws its line in the wine's graph value; the reading's point stays white.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0185_meters.py     (exit 0 = PASS)
"""
import pathlib, re, sys

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def read(p): return (qs / p).read_text(encoding="utf-8")
def code(text): return re.sub(r"//[^\n]*", "", text)

# T-0209: a token's high-contrast value stands before its usual one (`highContrast ? strong : usual`); the usual one is read here
theme = re.sub(r'highContrast \? (?:"[^"]*"|[\w.]+|Qt\.rgba\([^)]*\)|\[[^\]]*\]) : ', "", code(read("Theme.qml")))
# ---------------------------------------------------------------- 1. the token pair
ok(re.search(r"readonly property color meterWine:\s*poolGlass\b", theme) is not None, "Theme.meterWine is the pool's wine (poolGlass)")
ok(re.search(r"readonly property color meterCopper:\s*mxEmber\b", theme) is not None, "Theme.meterCopper is the copper the Files bar already had (mxEmber)")
ok(re.search(r'readonly property color mxEmber:\s*"#E2733F"', theme) is not None, "that copper is #E2733F")
# T-0185, 1b: a warning is the icons' amber, so the copper means only "how full"
look = (qs / "LookIcons.qml").read_text(encoding="utf-8")
amber = re.search(r'A: \["#([0-9A-F]{6})"', look)
mine = re.search(r"readonly property color mxAmber:\s*Qt\.rgba\((\d+)/255, (\d+)/255, (\d+)/255, 1\)", theme)
ok(amber is not None and mine is not None and "%02X%02X%02X" % tuple(int(v) for v in mine.groups()) == amber.group(1),
   "Theme.mxAmber is the icons' amber (LookIcons.strong.A, #%s)" % (amber.group(1) if amber else None))
ok(re.search(r"readonly property color mxHot:\s*mxAmber\b", theme) is not None
   and re.search(r'property color\s+lmHot:\s*lm \? mxHot : mbW\b', theme) is not None
   and re.search(r"readonly property color swaWarnMi: mxBleed \? lmHot : warnMi", theme) is not None,
   "the warning tier (lmHot, and swaWarnMi through it) reads the amber, not the copper")
ok(re.search(r"readonly property color meterCopper:\s*mxEmber\b", theme) is not None, "a meter's full end is still the copper")
ok(re.search(r"readonly property color poolGlass:\s*Qt\.rgba\(52/255, 14/255, 40/255, 1\)", theme) is not None, "that wine is 52,14,40")
LITERAL = re.compile(r"#E2733F|#340E28|226\s*/\s*255,\s*115\s*/\s*255,\s*63\s*/\s*255", re.I)
own = [str(p.relative_to(qs)) for p in sorted(qs.rglob("*.qml")) + sorted(qs.rglob("*.js"))
       if "tests" not in p.parts and p.name != "Theme.qml" and "greeter" not in p.parts and LITERAL.search(code(p.read_text(encoding="utf-8")))]
ok(own == [], "no file writes the meter's copper or wine as a number of its own (%s)" % own)

# ---------------------------------------------------------------- 2. the one painter
bar = code(read("MbBar.qml"))
ok("property bool meter: false" in bar, "MbBar has a meter mode, off unless asked for")
ok(re.search(r"readonly property color _tip:\s*b\.full \? Theme\.lmBad : Theme\.meterCopper", bar) is not None,
   "its tip is the copper; a reading that is really wrong ends in the danger colour")
stops = re.findall(r"GradientStop \{ position: ([^;\n]+?)(?:;|\n)\s*color: ([^}]+?) \}", bar)
ok(len(stops) == 3 and stops[0][1].startswith("b.meter ? Theme.meterWine :") and stops[2][1].startswith("b.meter ? b._tip :")
   and "b.meter ? Theme.soften(b._tip, 0.5) :" in stops[1][1], "the fill runs from the wine, through half the tip, to the tip (%d stops)" % len(stops))
ok("!b.full ? Theme.mbA(Theme.mbBarFade[0])" in bar and "b.full ? Theme.lmHot : Theme.mbW" in bar, "a bar that is not a meter is the white light it was")
ok(re.search(r"lmBad:\s*lm \? \"#FF5C7A\" : mbW", theme) is not None, "the danger colour is not the copper")

# ---------------------------------------------------------------- 3. who asks for it
ASK = {
    "Files.qml": [r"Theme\.mxBleed \? Theme\.meterWine : Theme\.calTodayPool", r"foot\.level === 2 \? Theme\.swaDangerMi : Theme\.mxBleed \? Theme\.meterCopper"],
    "files/FiSideEntry.qml": [r"MbBar \{[^}]*meter: true"],
    "files/FiStage.qml": [r"MbBar \{[^}]*usedFrac[^}]*meter: true"],
    "files/FiInfoView.qml": [r"MbBar \{[^}]*usedFrac[^}]*meter: true"],
    "files/FiProgress.qml": [r"value: xferBar\.eased; meter: true"],
    "ToastCard.qml": [r"MbBar \{[^}]*card\.progress[^}]*meter: true"],
    # T-0218: the volume pop-up only SHOWS a level, nothing on it takes the pointer, so it fills like everything that fills
    # (the owner chose it from the drawing, 2026-12-24). Until then it was listed under the controls below.
    "OsdCard.qml": [r"MbBar \{[^}]*value: card\.value; meter: true"],
    "MbVitalsFace.qml": [r"MbBar \{[^}]*full: br\.hot; meter: true"],
    "sysmon/SmOverview.qml": [r"MbBar \{[^}]*tr\.metric / 100\); meter: true", r"gradient: Theme\.mxBleed \? bzMeter : null",
                              r"Gradient \{ id: bzMeter;[^}]*GradientStop \{ position: 0; color: Theme\.meterWine \}"],
    "sysmon/SmStorage.qml": [r"MbBar \{[^}]*meter: true[^}]*full: fr\.alert"],
    "SetPips.qml": [r"property bool usage: false", r"MbBar \{[^}]*meter: pb\.usage && !pb\.thumb"],
    "SetRead.qml": [r"property bool usage: false", r"MbBar \{[^}]*meter: r\.usage"],
    "SetRow.qml": [r"property bool usage: false", r"MbBar \{[^}]*meter: row\.usage; full: row\.meterFull"],
    "SetHero.qml": [r"usage: d\.usage === true"],
    "SetStorageBar.qml": [r"GradientStop \{ position: 0; color: Theme\.meterWine \}", r"GradientStop \{ position: 1; color: Theme\.meterCopper \}"],
    "SetPageStorage.qml": [r"usage: true"],
    "hardware/HwMeterRow.qml": [r"property bool usage: false", r"usage: meterRow\.usage"],
    "hardware/HwLiveTile.qml": [r"property bool usage: false", r"usage: lt\.usage"],
    "hardware/HwOverview.qml": [r"usage: true"],
    "hardware/HwStorage.qml": [r"usage: true"],
    "hardware/HwMemory.qml": [r"usage: true"],
    "hardware/HwGraphics.qml": [r"usage: true"],
}
for f, pats in ASK.items():
    c = code(read(f))
    miss = [p for p in pats if re.search(p, c, re.S) is None]
    ok(miss == [], "%s asks for the meter fill (%s)" % (f, miss))
for f, labels in (("Settings.qml", ("Storage", "Memory")), ("SetRoomHero.qml", ("Storage", "Memory")), ("SetPageAbout.qml", ("Memory", "Storage")), ("SetPageHealth.qml", ("Disk",))):
    c = code(read(f))
    miss = [l for l in labels if ('{ label: qsTr("%s"), usage: true,' % l) not in c]
    ok(miss == [], "%s: the reading of %s is a usage meter (%s)" % (f, ", ".join(labels), miss))
# not meters: a slider, the player's position, a sound level that is set where it is shown, a battery
for f, pat in (("SetSlider.qml", r"MbBar \{[^}]*\}"), ("SetDeviceTile.qml", r"MbBar \{[^}]*\}"), ("MediaCrest.qml", r"MbBar \{[^}]*\}")):
    hits = re.findall(pat, code(read(f)), re.S)
    ok(hits != [] and all("meter:" not in h for h in hits), "%s: its bar is a control or a level, not a usage meter: it stays white" % f)
ok(all(('label: qsTr("%s"), usage' % l) not in code(read(f)) for f in ("Settings.qml", "SetRoomHero.qml", "SetPagePower.qml", "SetPageSound.qml") for l in ("Battery", "Volume", "Charge", "Output", "Signal")),
   "a battery, the volume and a signal are not usage meters")

# ---------------------------------------------------------------- 4. the figure beside the bar
ok(re.search(r"color: foot\.level > 0 \|\| Theme\.mxBleed \? capBar\.light : Theme\.swaTextSoft", code(read("Files.qml"))) is not None,
   "Files: the figure beside the foot bar is the bar's own copper (the danger colour when nearly full)")
ok('qsTr("%1% used, nearly full")' in read("Files.qml"), "Files: nearly full is said in words, not by a colour alone")
ok(re.search(r"color: meterRow\.usage && Theme\.mxBleed \? \(meterRow\.warn \? Theme\.lmBad : Theme\.meterCopper\)", code(read("hardware/HwMeterRow.qml"))) is not None,
   "Hardware: the figure beside a usage bar is the copper, the danger colour when it warns")
ok(re.search(r"color: Theme\.mxBleed \? \(fr\.alert \? Theme\.lmBad : fr\.grave === 1 \? Theme\.lmHot : Theme\.meterCopper\) : Theme\.swaText", code(read("sysmon/SmStorage.qml"))) is not None,
   "System Monitor: the share beside a drive's bar is the copper; amber over its limit and the danger colour far over it, as the alert says (T-0218)")

# ---------------------------------------------------------------- 5. the small graph
paint, spark = code(read("MbPaint.js")), code(read("SetSpark.qml"))
ok("ink: Theme.wineGraph" in spark, "SetSpark hands the wine's graph value to the one small-graph painter")
ok(re.search(r"else if \(k\.ink && !hot\) \{", paint) is not None and "lg.addColorStop(1, css(k.ink, 1));" in paint,
   "the painter draws the line in it when the graph does not run hot")
ok("lg.addColorStop(1, css(k.hot, 1));" in paint and paint.count('c.fillStyle = white(1); c.beginPath(); c.arc(ex, ey, 2.5 * d, 0, 2 * Math.PI); c.fill();') == 1,
   "a graph that runs hot keeps its hot colour, and the reading's point is white")
ok(re.search(r"readonly property color wineGraph:\s*Qt\.rgba\(157/255, 58/255, 111/255, 1\)", theme) is not None, "the graph value is 157,58,111")

print("test_t0185_meters: %s" % ("PASS" if bad == 0 else "%d FAILED" % bad))
sys.exit(1 if bad else 0)
