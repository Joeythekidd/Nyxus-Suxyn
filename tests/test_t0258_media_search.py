#!/usr/bin/env python3
"""T-0258: Media's search gives the best hit first (Enter plays it), finds every word in any field, and folds a song's words once.

MediaLib.js runs under node, as in test_files_media_polish.py. Run: python3 -B tests/test_t0258_media_search.py"""
import json, os, pathlib, shutil, subprocess, unittest

QS = pathlib.Path(os.environ.get("T258_TREE") or pathlib.Path(__file__).resolve().parent.parent) / "quickshell"
JS = r"""
const fs = require("fs"), vm = require("vm"), c = {};
vm.createContext(c); vm.runInContext(fs.readFileSync(process.argv[1], "utf8").replace(/^\.pragma.*$/m, ""), c);
let n = 0;
const T = (title, artist, album, more) => Object.assign({ path: "/m/" + n++, title, artist, album, albumArtist: "", genre: "Folk", year: 2001 }, more || {});
const rows = [T("The Night Bus", "Ola", "A"), T("Rain", "Night", "B"), T("Night", "Ola", "C"), T("Night Drive", "Zo\u00eb", "D"), T("Fortnight", "Quinn", "E"),
              T("Moon", "Slow Night", "F"), T("Sun", "Quinn", "Night Songs"), T("Slow Rain on Glass", "Neon Harbor", "G"), T(null, undefined, "", { year: 0 }),
              T("Don't Wait (Live)", "\u00d8stre \u0141uk", "H"), T("\u6771\u4eac\u306e\u591c", "\u0421\u0435\u0432\u0435\u0440", "\u0130z")];
const idx = [];
function ask(q, o) {
    o = Object.assign({ rows, idx, most: 300, few: 5, ms: 1000 }, o || {});
    const s = c.begin([{ rows: o.rows, idx: o.idx, most: o.most, few: o.few }], q); let turns = 0;
    while (!s.done && turns < 1e6) { c.step(s, o.ms); turns++; }
    const name = (t) => t.title !== undefined ? t.title : t.name;
    return { hits: s.parts[0].hits.map(name), near: s.parts[0].near.map(name), turns, tries: Object.keys(s.memo[0] || {}).length };
}
const out = { asked: {} };
for (const q of JSON.parse(process.argv[2])) out.asked[q] = ask(q);
out.most = ask("night", { most: 2 }).hits; out.long = ask("night ".repeat(400)).hits.length; out.enough = ask("nigh", { few: 1 });
const kept = idx[0]; ask("night"); out.kept = idx[0] === kept;
rows[2] = T("Day", "Ola", "C"); out.anew = ask("night").hits; out.day = ask("day").hits;
rows.length = 3; out.shorter = ask("rain").hits; out.idx = idx.length;
out.lists = ask("harbro", { rows: [{ name: "Neon Harbor", genre: "Folk" }, { name: "Tidewater" }], idx: [] });
const many = Array.from({ length: 3000 }, (_, i) => T("Song " + i, "Harbor", "B")), fresh = [];
out.slices = ask("song 299", { rows: many, idx: fresh, ms: 0 }); out.whole = ask("song 299", { rows: many, idx: [] });
out.memo = ask("harbro", { rows: many, idx: fresh }).tries;
out.order = ask("lantrens", { idx: [], rows: [T("A", "Zo", "Paper Lanterns"), T("B", "Slow Lanterns", "X"), T("Lanterns", "Zo", "X"), T("Lantrems", "Zo", "X"), T("C", "Zo", "X", { genre: "Lanterns" })] }).near;
let at = 0; const warm = []; while (at >= 0) at = c.foldSome(warm, many, at, 0); out.warm = [warm.length, c.foldSome([], [], 0, 5)];
out.slips = [["night", "nihgt"], ["night", "nght"], ["night", "nigght"], ["night", "nixht"], ["night", "nxxht"], ["", "a"], ["abc", "abcdef"]].map((x) => c.slips(x[0], x[1], 2));
console.log(JSON.stringify(out));
"""
ASK = ["night", "harbor rain", "ZOE", "zo\u00eb drive", "", "   ", "?!", "xyzzy", "2001", "(night", "dont wait", "don't", "ostre luk", "\u6771\u4eac", "\u0441\u0435\u0432\u0435\u0440",
       "nihgt", "harbr", "hrabor", "harborr", "harbxr", "hxrbxr", "ran", "rian", "quin", "fortnihgt", "fortnxgxt", "fxrtnxgxt", "slow rian", "slwo rian", "\u0441\u0432\u0435\u0435\u0440"]


class Search(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        node = shutil.which("node")
        if not node: raise unittest.SkipTest("node is not installed")
        p = subprocess.run([node, "-e", JS, str(QS / "MediaLib.js"), json.dumps(ASK)], capture_output=True, text=True, timeout=60)
        if p.returncode: raise AssertionError(p.stderr)
        cls.got = json.loads(p.stdout)

    def hits(self, q): return self.got["asked"][q]["hits"]
    def near(self, q): return self.got["asked"][q]["near"]

    def test_the_best_hit_is_first(self):
        # the title itself, a title that begins so, the artist, a word of the title, of the artist, of the album, then the rest
        self.assertEqual(self.hits("night"), ["Night", "Night Drive", "Rain", "The Night Bus", "Moon", "Sun", "Fortnight"])
        self.assertEqual(self.got["most"], ["Night", "Night Drive"])

    def test_every_word_in_any_field_and_signs_do_not_matter(self):
        self.assertEqual(self.hits("harbor rain"), ["Slow Rain on Glass"])
        self.assertEqual(self.hits("ZOE"), ["Night Drive"])
        self.assertEqual(self.hits("zo\u00eb drive"), ["Night Drive"])
        self.assertEqual(self.hits("(night"), self.hits("night"))
        self.assertEqual((self.hits("dont wait"), self.hits("don't")), (["Don't Wait (Live)"], ["Don't Wait (Live)"]))
        self.assertEqual(len(self.hits("2001")), 10)
        self.assertEqual(self.got["long"], 7)

    def test_foreign_letters(self):
        self.assertEqual(self.hits("ostre luk"), ["Don't Wait (Live)"])
        self.assertEqual(self.hits("\u6771\u4eac"), ["\u6771\u4eac\u306e\u591c"])
        self.assertEqual(self.hits("\u0441\u0435\u0432\u0435\u0440"), ["\u6771\u4eac\u306e\u591c"])
        self.assertEqual(self.near("\u0441\u0432\u0435\u0435\u0440"), ["\u6771\u4eac\u306e\u591c"])

    def test_nothing_asked_nothing_found(self):
        for q in ("", "   ", "?!", "xyzzy"):
            self.assertEqual((self.hits(q), self.near(q)), ([], []), q)

    def test_one_slip_from_four_letters_on(self):
        self.assertIn("Night", self.near("nihgt"))
        for q in ("harbr", "hrabor", "harborr", "harbxr"):
            self.assertEqual((self.hits(q), self.near(q)), ([], ["Slow Rain on Glass"]), q)
        self.assertEqual(self.near("hxrbxr"), [], "two slips in six letters")
        self.assertEqual((self.hits("ran"), self.near("ran")), ([], []), "three letters are taken as they are")
        self.assertEqual(sorted(self.near("rian")), ["Rain", "Slow Rain on Glass"])

    def test_two_slips_from_eight_letters_on(self):
        self.assertEqual(self.near("fortnihgt"), ["Fortnight"])
        self.assertEqual(self.near("fortnxgxt"), ["Fortnight"])
        self.assertEqual(self.near("fxrtnxgxt"), [])

    def test_a_right_word_beside_a_wrong_one(self):
        self.assertEqual(self.near("slow rian"), ["Slow Rain on Glass"])
        self.assertEqual(self.near("slwo rian"), ["Slow Rain on Glass"])

    def test_near_ones_are_never_among_the_exact(self):
        for q, a in self.got["asked"].items():
            self.assertFalse(set(a["hits"]) & set(a["near"]), q)
        self.assertEqual(self.near("night"), [], "enough exact ones: nobody is asked to look at others")
        self.assertEqual((self.hits("quin"), self.near("quin")), (["Fortnight", "Sun"], []), "a word's beginning is an exact hit")
        self.assertEqual((len(self.got["enough"]["hits"]), self.got["enough"]["near"]), (7, []))

    def test_albums_artists_and_lists_too(self):
        self.assertEqual((self.got["lists"]["hits"], self.got["lists"]["near"]), ([], ["Neon Harbor"]))

    def test_in_slices_the_answer_is_the_same(self):
        self.assertGreater(self.got["slices"]["turns"], 90)
        self.assertEqual(self.got["whole"]["turns"], 2)
        self.assertEqual(self.got["slices"]["hits"], self.got["whole"]["hits"])
        self.assertEqual(self.got["slices"]["hits"][0], "Song 299")

    def test_a_song_is_folded_once_and_again_when_it_changed(self):
        self.assertTrue(self.got["kept"])
        self.assertNotIn("Night", self.got["anew"])
        self.assertEqual(self.got["day"], ["Day"])
        self.assertEqual((self.got["shorter"], self.got["idx"]), (["Rain"], 3))
        self.assertEqual(self.got["warm"], [3000, -1])

    def test_a_word_is_measured_once(self):
        self.assertLess(self.got["memo"], 3010)          # 3,000 numbers and five words; not 3,000 times "harbor"

    def test_near_ones_by_slips_and_then_by_place(self):
        self.assertEqual(self.got["order"], ["Lanterns", "Lantrems", "B", "A", "C"])        # title, artist, all else

    def test_the_count_of_slips(self):
        self.assertEqual(self.got["slips"], [1, 1, 1, 1, 2, 1, 3])


if __name__ == "__main__":
    unittest.main()
