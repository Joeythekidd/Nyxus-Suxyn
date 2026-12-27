#!/usr/bin/env python3
"""T-0136 (PRP-0145): Spanish and French weather never says "erase" for clear air or a clear sky.

The catalogues hold ONE translation per English text (i18n/<lang>.tsv), so a word of the weather must not be a text
another part of the shell uses for something else. Run: python3 tests/test_t0136_weather_words.py   (exit 0 = PASS)
"""
import pathlib, re, sys

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
bad = 0


def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    bad += 0 if cond else 1


src = (QS / "Weather.qml").read_text(encoding="utf-8")


def words(fn):
    body = src[src.index("function %s(" % fn):]
    body = body[:body.index("\n    }")]
    return re.findall(r'qsTr\("([^"]*)"\)', body)


spoken = words("visWord") + words("cloudWord")
ok(len(spoken) == 8, "eight words for how far one sees and how much cloud there is (%s)" % spoken)
ok("Clear" not in spoken, '"Clear", the Erase button\'s text, is not one of them')
for lang, erase in (("es", "Borrar"), ("fr", "Effacer")):
    table = dict(line.split("\t", 1) for line in (QS / "i18n" / (lang + ".tsv")).read_text(encoding="utf-8").splitlines() if "\t" in line)
    ok(table.get("Clear") == erase, '%s: "Clear" is still %s for the buttons' % (lang, erase))
    got = {w: table.get(w) for w in spoken}
    clear = [words("visWord")[0], words("cloudWord")[0]]
    ok(all(got.get(w) for w in clear), "%s: the words for clear air and a clear sky are in the table (%s)" % (lang, [got.get(w) for w in clear]))
    ok(erase not in got.values(), "%s: none of them says %s (%s, %s)" % (lang, erase, got.get(words("visWord")[0]), got.get(words("cloudWord")[0])))

print("\ntest_t0136_weather_words: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
