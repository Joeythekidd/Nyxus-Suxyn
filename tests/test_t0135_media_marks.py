#!/usr/bin/env python3
"""T-0135 (W1-09), Media: the file with the hearts, stars, play counts and corrected titles.

A damaged stats.json is set aside and the last good copy put back; it is never read as empty and written over. One that can not
be opened is left alone, and that is said. The real media-io.py, in a home of its own.
Run: python3 -B tests/test_t0135_media_marks.py          T135_TREE=<checkout> tests another tree"""
import json
import os
import sys
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_t0135_media_queue as Q  # noqa: E402


class Marks(Q.Home):
    GOOD = {"/a.mp3": {"loved": True, "rating": 5, "plays": 41}, "/b.mp3": {"edit": {"title": "Kept"}}}
    DAMAGE = {"cut off": b'{"/a.mp3": {"loved": true, "ra', "empty": b"", "not text": b"\xff\xfe\x00{\x9c", "a list": b"[]"}

    def write(self, name, blob):
        with open(os.path.join(self.data, name), "wb") as fh:
            fh.write(blob)

    def aside(self):
        return [f for f in sorted(os.listdir(self.data)) if ".corrupt-" in f]

    def now(self):
        with open(self.stats, encoding="utf-8") as fh:
            return json.load(fh)

    def test_a_damaged_file_is_never_written_over(self):
        for what, blob in self.DAMAGE.items():
            for verb in (("love", "on", "/c.mp3"), ("rate", "4", "/c.mp3"), ("edit", "/c.mp3", '{"title": "New"}'), ("played", "/c.mp3", "300")):
                with self.subTest(what, verb=verb[0]):
                    for f in os.listdir(self.data):
                        os.unlink(os.path.join(self.data, f))
                    self.write("stats.json.bak", json.dumps(self.GOOD).encode())
                    self.write("stats.json", blob)
                    self.assertTrue(self.io(*verb).get("ok"))
                    now = self.now()
                    self.assertEqual({k: now.get(k) for k in self.GOOD}, self.GOOD, "the last good copy is back")
                    self.assertIn("/c.mp3", now, "and the new mark is in it")
                    self.assertEqual(len(self.aside()), 1)
                    with open(os.path.join(self.data, self.aside()[0]), "rb") as fh:
                        self.assertEqual(fh.read(), blob, "the damaged one is kept, byte for byte")

    def test_without_a_backup_the_damaged_one_is_still_kept(self):
        self.write("stats.json", self.DAMAGE["cut off"])
        self.assertTrue(self.io("love", "on", "/c.mp3").get("ok"))
        self.assertEqual(self.now(), {"/c.mp3": {"loved": True}})
        self.assertEqual(len(self.aside()), 1)

    def test_every_save_keeps_the_one_before(self):
        self.io("love", "on", "/a.mp3")
        self.io("rate", 3, "/a.mp3")
        with open(self.stats + ".bak", encoding="utf-8") as fh:
            self.assertEqual(json.load(fh), {"/a.mp3": {"loved": True}})
        self.assertEqual(self.now(), {"/a.mp3": {"loved": True, "rating": 3}})

    @unittest.skipIf(os.getuid() == 0, "root can open everything")
    def test_a_file_that_can_not_be_opened_is_left_alone(self):
        self.write("stats.json", json.dumps(self.GOOD).encode())
        os.chmod(self.stats, 0)
        r = self.io("love", "on", "/c.mp3")
        os.chmod(self.stats, 0o600)
        self.assertEqual(r.get("ok"), False, r)
        self.assertRegex(r.get("error", ""), "Nothing was changed|left as it is")
        self.assertEqual(self.now(), self.GOOD)

    def test_the_listing_says_it_until_it_was_seen(self):
        os.makedirs(os.path.join(self.home, "Music"))
        self.write("stats.json.bak", json.dumps(self.GOOD).encode())
        self.write("stats.json", self.DAMAGE["cut off"])
        rows = self.io("list").get("notices") or []
        self.assertEqual(len(rows), 1, rows)
        self.assertIn("stats.json was damaged", rows[0]["text"])
        self.assertEqual(self.now(), self.GOOD, "looking is enough to put it right")
        self.assertTrue(self.io("ack-notices", rows[0]["file"]).get("ok"))
        self.assertEqual(self.io("list").get("notices"), [])


if __name__ == "__main__":
    unittest.main()
