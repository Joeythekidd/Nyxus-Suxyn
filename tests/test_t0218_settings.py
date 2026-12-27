#!/usr/bin/env python3
"""T-0218: every Settings page and both password windows in the look of 2026-12-24.

The page's first card wears the Board's frame, what stands in it is matte (an outline, no fill, no lit edge), counts and
usage bars run from wine into copper, and nothing glows over the glass. The password windows wear the same line and
answer exactly as they did."""
import pathlib
import re
import sys

QS = pathlib.Path(__file__).resolve().parent.parent / "quickshell"
bad = []


def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        bad.append(what)


def code(name):
    s = (QS / name).read_text(encoding="utf-8")
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", ln) for ln in s.splitlines())


def part(src, name):
    """the body of `component NAME: ... { }`"""
    at = re.search(r"\bcomponent " + name + r":[^{]*\{", src)
    if not at:
        return ""
    depth, i = 1, at.end()
    while depth and i < len(src):
        depth += {"{": 1, "}": -1}.get(src[i], 0)
        i += 1
    return src[at.end():i]


hero = code("SetHero.qml")
ok(len(re.findall(r"BoardFrame\s*\{", hero)) >= 2, "a page's first card and its live stage wear the Board's frame")
ok("ComponentBehavior" not in hero, "SetHero keeps its components unbound (its pages count on it)")
plate = part(hero, "Plate")
ok(plate and "gradient" not in plate and "Rule {" not in plate, "a plate lays no fill on the glass and has no lit edge")
ok("Theme.wineLine" in plate and "Theme.wineGraph" in plate, "a plate's outline is the wine line, stronger when lit")
bar = part(hero, "Bar")
ok("Theme.meterCopper" in bar and "Theme.meterWine" in bar, "a count's bar rises from wine into copper")
ok(re.search(r'tone !== ""\s*\?\s*Theme\.soften\(bar\.ink', bar), "a bar with a state still takes the state's colour")
ok("Theme.wineGraph" in part(hero, "Trace"), "the light under a graph's line is the wine's")
ok(re.search(r"Theme\.mxGlowA > 0 && !Theme\.mxBleed", hero), "no glow is laid on the black glass")

drives = code("SetPartBar.qml")
ok(re.search(r"MbBar\s*\{[^\n]*meter:\s*true", drives) and "gradient" not in drives, "a drive's used part is the look's own usage bar")

sec = code("SetPageSecurity.qml")
ok(sec.count("Layout.leftMargin: Math.round(Theme.rPlate) + Theme.s4") >= 4, "Security's group names stand clear of the card's line")
ok(re.search(r"small:\s*true\s*\n\s*key:\s*\"widget_size_\"", code("WidgetGalleryTile.qml")), "a widget's three sizes keep inside its tile")

for name, answer, refuse in (("NmAgent.qml", "na.accept()", "na.reject()"), ("PolkitSheet.qml", "pk.submit()", "pk.cancel()")):
    s = code(name)
    ok(len(re.findall(r"BoardFrame\s*\{", s)) == 1, name + ": what asks is set into the Board's line")
    ok("Keys.onReturnPressed: function (ev) { %s; ev.accepted = true; }" % answer in s
       and "Keys.onEscapePressed: function (ev) { %s; ev.accepted = true; }" % refuse in s, name + ": Enter still answers, Esc still refuses")
    ok("echoMode" in s and "TextInput.Password" in s, name + ": what is typed stays hidden")

print("test_t0218_settings: " + ("FAIL %d" % len(bad) if bad else "PASS"))
sys.exit(1 if bad else 0)
