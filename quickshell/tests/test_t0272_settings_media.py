#!/usr/bin/env python3
"""T-0272, Settings, Media: the page says what it was told, and no more.

The page is loaded for real in the sealed window of test_t0243_repairs.py; media-io.py is a stand-in with invented answers.
  old reader   a media-io.py from before `library` is not asked for it (it would take the word for `list`, which writes); no figure is made up
  library      read, not read yet, empty, folder gone, unreadable, and an answer of no use
  layout       a new and a used account in a narrow, a normal and a full window: no text is cut, and the cards beside each other end level
  equalizer    heard as saved, another curve heard, none heard, not running, not known, unreadable
Usage: python3 -I -B tests/test_t0272_settings_media.py [the quickshell folder]
"""
import importlib.util, pathlib, shutil, sys

spec = importlib.util.spec_from_file_location("t0243_repairs", pathlib.Path(__file__).resolve().with_name("test_t0243_repairs.py"))
R = importlib.util.module_from_spec(spec)
spec.loader.exec_module(R)
H, step, say, RUN = R.H, R.step, R.say, R.RUN

NOW = int(H.NOW)
HEARD = {"ok": True, "none": False, "total": 1200, "since": NOW - 40 * 86400, "sinceDays": 40, "days": [{"dom": 1 + i, "n": 3, "secs": 600} for i in range(14)],
         "rows": [{"t": NOW - 60 * i, "title": "Song %d" % i, "artist": "Nobody", "secs": 200, "art": ""} for i in range(36)], "top": {"artist": "Nobody", "n": 42, "secs": 8400, "art": ""}}
NONE = {"ok": True, "none": True, "total": 0, "since": 0, "sinceDays": 0, "days": [{"dom": 1 + i, "n": 0, "secs": 0} for i in range(14)], "rows": [], "top": None}
FOLDER = {"path": "/home/u/Music", "shown": "~/Music", "there": True, "songs": 1234, "bytes": 3 * 1073741824}
LIB = {"ok": True, "state": "ready", "folders": [FOLDER], "names": {"state": "ready", "artists": 77, "withGenre": 66}}
WAIT = {"ok": True, "state": "wait", "folders": [{"path": "/home/u/Music", "there": True}]}
OLD_EQ = {"enabled": True, "preset": "Stand-in Curve", "bands": [6, 4, 2, 0, -2, 0, 1, 2, 3, 3], "labels": ["31", "50", "80", "125", "250", "500", "2k", "4k", "8k", "16k"]}


def eq(heard, loaded=None, **more):
    return {**OLD_EQ, "output": {"state": "ready", "label": "Stand-in Speaker"}, "heard": heard, "loaded": loaded or {"state": "none"}, **more}


SAME = eq({"state": "ready", "same": True})


def media(lib=LIB, q=SAME, heard=HEARD):
    """media-io.py from now on; what is a string is run as it stands."""
    answer = lambda v: v if isinstance(v, str) else say(v)
    return R.over("python3", 'case "$*" in *"media-io.py library"*) echo ASKED-LIBRARY >> "%s/calls"; %s;; *"media-io.py eq-get"*) %s;; *"media-io.py heard"*) %s;; esac'
                  % (RUN, answer(lib), answer(q), answer(heard)))


BRAIN = RUN / "tree" / "media-brain.py"            # the file `library` came with
FAILS = "echo '<html>'; exit 1"


# every shown text that ends in dots, and how far apart the lowest cards beside each other end (0 where they stand one below the other)
FITS = """(function () {
    var cut = [], card = {};
    (function walk(it) {
        if (!it || it.visible === false || it.opacity === 0) return;
        if (it.truncated === true) cut.push(it.text);
        if (typeof it.heading === "string" && it.heading !== "") card[it.heading] = it;
        for (var i = 0; i < it.children.length; ++i) walk(it.children[i]);
    })(page);
    var end = function (c) { return c.mapToItem(page, 0, c.height).y; }, eq = card["Equalizer"], fold = card["Library folders"], heard = card["Heard lately"];
    if (!eq || !fold || !heard) return false;
    var left = function (c) { return c.mapToItem(page, 0, 0).x; }, gap = 0;
    if (Math.abs(left(eq) - left(fold)) > 9) gap = Math.abs(end(eq) - end(fold));
    else if (Math.abs(left(heard) - left(fold)) > 9) gap = Math.abs(end(heard) - end(fold));
    var bad = cut.length > 0 || gap > 2;
    if (bad) console.log("CUT OR UNEVEN at " + page.width + ": " + cut.join(" | ") + " / " + gap);
    return !bad && Math.abs(page.width - page.parent.width) < 1;
})()"""


# as Settings.qml loads a page: the column's width and the gutter on both sides
WIDE = "page.colMax = %d; page.parent.width = page.colMax + 2 * page.gutter; page.reshown();"


def layout():
    for who, lib, heard in (("a new account, library not read yet", WAIT, NONE), ("a new account, library read", LIB, NONE), ("a used account", LIB, HEARD)):
        for size, w in (("the smallest window", 676), ("the usual window", 896), ("a full screen", 1120), ("a full screen with wide pages", 1640)):
            step("%s in %s: no text is cut, no hole beside a card" % (who, size), sh=media(lib=lib, heard=heard), js=WIDE % w,
                 want=["Resume where playback stopped", "Starts over when it ends", "Song 0" if heard is HEARD else "Nothing heard yet"], is_=FITS, least=6)
    step("nothing heard: the library is the figure", sh=media(heard=NONE), js=WIDE % 896, want=["1,234", "songs in your library"], never=["listened today"])
    step("nothing heard, nothing read: no minutes, and what to do", sh=media(lib=WAIT, heard=NONE), js="page.reshown();", want=["listened today", "Open it once, and it reads your music", "Open Media to read it"], never=["songs in your library", "in 14 days"])


def page():
    step("an older reader: what it can read is there, nothing is said about the library", "SetPageMedia.qml", sh='/usr/bin/rm -f "%s"; ' % BRAIN + media(q=OLD_EQ),
         want=["Song 0", "1,200 songs in all", "Stand-in Curve", "Saved in Media"], never=["Library", "LIBRARY", "Artists", "could not be read", "Not read", "heard now", "Reading"], is_="page.libSongs === 0 && !page.hasLib", least=8)
    step("a reader that has the word: the library in figures", "SetPageCalculator.qml", sh='echo NEW-READER >> "%s/calls"; : > "%s"; ' % (RUN, BRAIN) + media())
    step("… songs, size, artists, the folder", "SetPageMedia.qml", want=["1,234 songs", "3.0 GB", "77", "66 with a known genre", "/home/u/Music"], never=["Not read"])
    step("not read yet is not empty", sh=media(lib=WAIT), js="page.reshown();", want=["Not read yet", "/home/u/Music"], never=["Empty", "No music here yet", "1,234"], is_="!page.hasLib")
    step("… nor with nothing heard yet", sh=media(lib=WAIT, heard=NONE), js="page.reshown();", want=["Nothing heard yet", "Not read yet"], never=["Empty", "No music here yet", "0 songs"])
    step("an empty library says so, and where songs go", sh=media(lib={**LIB, "folders": [{**FOLDER, "songs": 0, "bytes": 0}]}, heard=NONE), js="page.reshown();", want=["No music here yet", "Put songs into the library folder below", "Empty"], never=["Not read"])
    step("songs were heard, but none names its artist: that is not nobody", sh=media(heard={**HEARD, "top": None}), js="page.reshown();", want=["Not known", "These songs name no artist"], never=["Nobody yet"])
    step("a folder that is gone is named", sh=media(lib={**LIB, "state": "old", "folders": [{**FOLDER, "there": False}]}), js="page.reshown();", want=["Not there", "/home/u/Music"])
    for what, bad in (("no answer", FAILS), ("null", "echo null; exit 0"), ("refused", {"ok": False, "error": "x"}), ("a list", [1])):
        step("the library, %s: it could not be read, and the rest stands" % what, sh=media(lib=bad), js="page.reshown();", want=["The library could not be read", "Song 0", "Stand-in Curve"], never=["1,234", "Empty", "No music here yet"])
    step("the equalizer is heard as it is saved", sh=media(), js="page.reshown();", want=["Stand-in Curve", "Saved in Media, and heard now · Stand-in Speaker", "+6", "\u22122"], never=["could not be read"], is_="!page.eqTwo")
    other = {"state": "ready", "same": False, "bypass": False, "bands": [1, 1.5, 0, 0, -4.5, 0, 0, 2, 5.5, 0]}
    step("another curve is heard: that one is drawn, and the saved one named", sh=media(q=eq(other, {"state": "ready", "preset": "Elsewhere", "ours": False})), js="page.reshown();",
         want=["Elsewhere", "Heard now. Saved in Media: Stand-in Curve", "+5.5", "\u22124.5"], never=["and heard now", "+6"], is_="page.eqTwo")
    step("another one without a name", sh=media(q=eq(other)), js="page.reshown();", want=["Another setting", "+5.5"])
    step("none is heard though one is saved", sh=media(q=eq({**other, "bypass": True})), js="page.reshown();", want=["No equalizer", "Saved in Media: Stand-in Curve"], never=["and heard now"], is_="page.eqPast")
    step("nothing plays: nobody hears it", sh=media(q=eq({"state": "none", "same": None})), js="page.reshown();", want=["heard when a song plays"], never=["and heard now"])
    step("what is heard is not known", sh=media(q=eq({"state": "unread", "same": None})), js="page.reshown();", want=["What is heard now could not be read"], never=["and heard now"])
    step("switched off", sh=media(q=eq({"state": "ready", "same": True}, enabled=False)), js="page.reshown();", want=["Switched off in Media"], never=["heard now"])
    step("the equalizer cannot be read", sh=media(q=FAILS), js="page.reshown();", want=["The equalizer could not be read", "1,234 songs"], never=["Stand-in Curve"])
    step("all is back", sh=media(), js="page.reshown();", want=["1,234 songs", "Stand-in Curve", "Song 0"], never=["could not be read"])
    layout()


if __name__ == "__main__":
    try:
        rc = R.main((page,), "test_t0272_settings_media")
        calls = (RUN / "calls").read_text().splitlines()
        cut = calls.index("NEW-READER") if "NEW-READER" in calls else 0
        H.ok(cut > 0 and "ASKED-LIBRARY" not in calls[:cut] and "ASKED-LIBRARY" in calls[cut:], "the older reader was never asked for the library, the newer one was")
        rc = 1 if H.BAD else rc
    finally:
        shutil.rmtree(RUN, ignore_errors=True)
    sys.exit(rc)
