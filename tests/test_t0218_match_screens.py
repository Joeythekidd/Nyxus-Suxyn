#!/usr/bin/env python3
"""T-0218: five small screens told by the Control Board's wine line: the pull-down, the Ctrl+Alt+Delete screen, the tour,
the emoji picker and the USB dock.

Only the drawing changed. This pins what was built:
  1. each card stands in the shared frame (BoardFrame / AskFrame) with its name in the line; cards side by side share a band
  2. it holds only under the black glass; the other looks keep the headings they had
  3. no second plate inside a frame, empty lists show the drawn picture, meters are the system's one meter
  4. the tour's ring round the real thing can be seen (it was drawn with a colour that look makes transparent)
  5. nothing was added that runs: no new timer, no new process, no colour of its own

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0218_match_screens.py     (exit 0 = PASS)
"""
import pathlib, re, sys

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def code(name): return re.sub(r"(?m)//[^\n]*$", "", (qs / name).read_text(encoding="utf-8"))
def flat(s): return re.sub(r"\s+", " ", s)

drop, sec, tour, emoji, usb = (code(n) for n in ("DropGlance.qml", "SecurityScreen.qml", "Tour.qml", "EmojiPicker.qml", "UsbDock.qml"))
band = code("DropBand.qml")          # T-0248: the sheet's glance (time, sky, machine, running now) is its own file
ALL = {"DropGlance": drop, "SecurityScreen": sec, "Tour": tour, "EmojiPicker": emoji, "UsbDock": usb}

# ---------------------------------------------------------------- 1. the frames
frames = re.findall(r"BoardFrame \{(.*?)\n        \}", drop, re.S)
# T-0248: two pages. Page 1 = the glance band over three framed lists; page 2 = the editor's one frame.
ok(len(frames) == 4 and [re.search(r'title: qsTr\("([^"]+)"\)', f).group(1) for f in frames]
   == ["Notifications", "Clipboard", "Recent files", "Scratch & scripts"], "pull-down: three framed lists and the editor's frame, by their names")
ok(all("capH: g.capH" in f for f in frames) and all("height: g.listsH" in f for f in frames[:3]), "pull-down: the lines are level and the three lists end together")
ok("readonly property int wFiles: g._lw - g.wNotif - g.wClip" in drop and "readonly property int colGap: Theme.s4" in drop
   and "readonly property int wMachine: band._w - band.wToday - band.wSky" in band,
   "pull-down: the lists and the band's frames share the sheet's width to the pixel (the last takes what the others leave)")
ok(len(re.findall(r"\bBoardFrame \{", band)) == 4, "pull-down: the band is four frames (today, sky, machine, running now), none inside another")
ok('title: qsTr("Security options")' in sec and 'title: qsTr("Protection")' in sec and 'title: qsTr("Power")' in sec, "security: the list, the protection and the power list are framed")
ok('question: qsTr("Change password")' in sec and "id: pwBtns" in sec, "security: the password sheet asks in the frame, its answers stand under it")
ok(re.search(r"level: Number\(\(sec\.shield\.counts \|\| \{\}\)\.EXPOSED \|\| 0\) > 0 \? 2 : 0", sec) is not None, "security: an open layer turns the protection's line to the failing colour")
ok("question: root.cur.title" in tour and 'note: stopFrame.roomy ? root.stepText : ""' in tour and "visible: !stopFrame.roomy" in tour and "visible: !stopFrame.inLine" in tour,
   "tour: the title is in the line, and title and step are printed inside when the line has no room for them")
ok('title: qsTr("EMOJI & SYMBOLS")' in emoji and "note: root.countText" in emoji, "emoji: the name and the count are in the line")
ok('title: qsTr("Removable")' in usb and "UsbWatch.devices.length > 0 ? String(UsbWatch.devices.length)" in usb, "USB: the name and how many are in the line")

# ---------------------------------------------------------------- 2. black glass only
for n, t in ALL.items():
    ok("readonly property bool framed: Theme.mxBleed" in t, "%s: the new drawing holds under the black glass only" % n)
ok("visible: !g.framed" in drop and "visible: !root.framed" in emoji and "visible: !root.framed" in usb, "the other looks keep their own headings")

# ---------------------------------------------------------------- 3. inside the frames
ok("bare: g.framed" in drop, "pull-down: no plate inside a frame")
ok("FieldRim { visible: g.framed;" in drop and "focused: ed.activeFocus" in drop, "pull-down: the editor shows a field's edge and its focus")
ok(len(re.findall(r'Nothing \{ visible: \w+\.count === 0;', drop)) == 4 and "EmptyArt { visible: g.framed && has;" in drop, "pull-down: all four empty lists show a drawn picture")
ok('name: "search"' in emoji and 'name: "box"' in usb, "emoji and USB: the empty view shows a drawn picture")
ok(re.search(r"MbBar \{\s+visible: song\.has && band\.host\.mpFrac >= 0\s[^}]*meter: true; value: song\.has \? Math\.max\(0, band\.host\.mpFrac\) : 0", band) is not None,
   "pull-down: the song's place is the system's one meter")
ok("visible: !sec.framed" in sec, "security: no plate over the protection's frame")

# ---------------------------------------------------------------- 4. the tour points at something
ok("readonly property color ringInk: Theme.highContrast ? Theme.mbW : Theme.wineGraph" in tour and tour.count("border.color: root.framed ? ") >= 2,
   "tour: the ring round the real thing has a colour under the black glass")
ok("running: root.shown && !Theme.stillMotion" in tour, "tour: the ring's breath stops under Reduce motion")

# ---------------------------------------------------------------- 5. nothing new runs
want = {"DropGlance": (1, 0), "SecurityScreen": (1, 3), "Tour": (0, 0), "EmojiPicker": (1, 1), "UsbDock": (0, 0)}
ok((len(re.findall(r"\bTimer \{", band)), len(re.findall(r"\bProcess \{", band)), len(re.findall(r'"#[0-9a-fA-F]{6}"', band))) == (0, 0, 0),
   "DropBand: no timer, no process and no colour of its own")
for n, t in ALL.items():
    got = (len(re.findall(r"\bTimer \{", t)), len(re.findall(r"\bProcess \{", t)))
    ok(got == want[n], "%s: as many timers and processes as before %s" % (n, got))
    hexes = [h for h in re.findall(r'"#[0-9a-fA-F]{6}"', t)]
    ok(len(hexes) == (6 if n == "EmojiPicker" else 0), "%s: no colour of its own (the picker's six are the skin tones)" % n)

# ---------------------------------------------------------------- 6. the pull-down's large readings (step two)
ok("font.family: Theme.fUiTitle" in band and "font.weight: Font.Light" in band and "font.pixelSize: band.figPx" in band
   and 'objectName: "dropClock"' in band and 'objectName: "dropTemp"' in band,
   "pull-down: the time and the temperature are the sheet's large readings (one thin figure per frame)")
ok(band.count("LookIcons.weatherName(") == 2 and "visible: !sky2.drawn" in band and "visible: !hs.drawn" in band,
   "pull-down: the sky, now and in the next hours, is drawn as the Weather app draws it, with the plain mark as the fallback")

print("%d failure(s)" % bad)
sys.exit(1 if bad else 0)
