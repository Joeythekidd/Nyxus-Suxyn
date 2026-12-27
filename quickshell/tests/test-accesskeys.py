#!/usr/bin/env python3
"""Unit tests for the AccessX filter and the device-event plumbing (m-42). Run: python3 -I tests/test-accesskeys.py"""
import os, sys, struct, unittest, json, tempfile
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts"))
import nyxus_accesskeys as A
SH, CT, KA, KB = A.KEY_LEFTSHIFT, A.KEY_LEFTCTRL, 30, 48
P, R, RP = A.PRESS, A.RELEASE, A.REPEAT

def mk(**kw):
    f = A.AccessFilter()
    f.configure(kw.get("sticky", False), kw.get("slow", False), kw.get("slow_ms", 300), kw.get("bounce", False), kw.get("bounce_ms", 500))
    return f

class Bounce(unittest.TestCase):
    def test_second_press_inside_window_ignored(self):
        f = mk(bounce=True)
        self.assertEqual(f.feed(0.0, KA, P), [(KA, P)])
        self.assertEqual(f.feed(0.05, KA, R), [(KA, R)])
        self.assertEqual(f.feed(0.20, KA, P), [])            # bounce: swallowed
        self.assertEqual(f.feed(0.25, KA, R), [])            # its release too
        self.assertEqual(f.feed(0.90, KA, P), [(KA, P)])     # outside 0.5 s counts
        self.assertEqual(f.feed(0.95, KA, R), [(KA, R)])
    def test_other_key_unaffected(self):
        f = mk(bounce=True)
        f.feed(0, KA, P); f.feed(0.05, KA, R)
        self.assertEqual(f.feed(0.1, KB, P), [(KB, P)])
    def test_off_passes_everything(self):
        f = mk()
        f.feed(0, KA, P); f.feed(0.05, KA, R)
        self.assertEqual(f.feed(0.1, KA, P), [(KA, P)])
    def test_window_follows_slider(self):
        f = mk(bounce=True, bounce_ms=100)
        f.feed(0, KA, P); f.feed(0.05, KA, R)
        self.assertEqual(f.feed(0.2, KA, P), [(KA, P)])

class Slow(unittest.TestCase):
    def test_short_press_never_happens(self):
        f = mk(slow=True, slow_ms=300)
        self.assertEqual(f.feed(0, KA, P), [])
        self.assertEqual(f.tick(0.1), [])
        self.assertEqual(f.feed(0.15, KA, R), [])
        self.assertEqual(f.tick(1.0), [])
    def test_long_press_accepted_at_threshold(self):
        f = mk(slow=True, slow_ms=300)
        f.feed(0, KA, P)
        self.assertEqual(f.tick(0.29), [])
        self.assertEqual(f.tick(0.31), [(KA, P)])
        self.assertEqual(f.feed(0.5, KA, RP), [(KA, RP)])
        self.assertEqual(f.feed(0.6, KA, R), [(KA, R)])
    def test_repeat_before_accept_dropped(self):
        f = mk(slow=True)
        f.feed(0, KA, P)
        self.assertEqual(f.feed(0.1, KA, RP), [])
    def test_two_keys_independent(self):
        f = mk(slow=True, slow_ms=200)
        f.feed(0, KA, P); f.feed(0.1, KB, P)
        self.assertEqual(f.tick(0.21), [(KA, P)])
        self.assertEqual(f.tick(0.31), [(KB, P)])
    def test_next_deadline(self):
        f = mk(slow=True, slow_ms=300)
        self.assertIsNone(f.next_deadline())
        f.feed(1.0, KA, P)
        self.assertAlmostEqual(f.next_deadline(), 1.3)

class Sticky(unittest.TestCase):
    def test_tap_shift_then_key(self):
        f = mk(sticky=True)
        out = f.feed(0, SH, P) + f.feed(0.05, SH, R)
        self.assertEqual(out, [(SH, P)])                     # shift stays down downstream
        self.assertEqual(f.state()["latched"], [SH])
        out = f.feed(1, KA, P) + f.feed(1.05, KA, R)
        self.assertEqual(out, [(KA, P), (KA, R), (SH, R)])   # next key finishes it
        self.assertEqual(f.state()["latched"], [])
    def test_held_modifier_is_normal(self):
        f = mk(sticky=True)
        out = f.feed(0, CT, P) + f.feed(0.1, KA, P) + f.feed(0.15, KA, R) + f.feed(0.2, CT, R)
        self.assertEqual(out, [(CT, P), (KA, P), (KA, R), (CT, R)])
    def test_double_tap_locks_third_unlocks(self):
        f = mk(sticky=True)
        out = f.feed(0, SH, P) + f.feed(0.05, SH, R) + f.feed(0.2, SH, P) + f.feed(0.25, SH, R)
        self.assertEqual(out, [(SH, P)]); self.assertEqual(f.state()["locked"], [SH])
        out = f.feed(1, KA, P) + f.feed(1.05, KA, R) + f.feed(1.1, KB, P) + f.feed(1.15, KB, R)
        self.assertEqual(out, [(KA, P), (KA, R), (KB, P), (KB, R)])   # stays down
        out = f.feed(2, SH, P) + f.feed(2.05, SH, R)
        self.assertEqual(out, [(SH, R)]); self.assertEqual(f.state()["locked"], [])
    def test_two_modifiers_latch_together(self):
        f = mk(sticky=True)
        out = f.feed(0, CT, P) + f.feed(0.05, CT, R) + f.feed(0.3, SH, P) + f.feed(0.35, SH, R)
        self.assertEqual(out, [(CT, P), (SH, P)])
        out = f.feed(1, KA, P) + f.feed(1.05, KA, R)
        self.assertEqual(out, [(KA, P), (KA, R), (CT, R), (SH, R)])
    def test_turning_off_releases_latched(self):
        f = mk(sticky=True)
        f.feed(0, SH, P); f.feed(0.05, SH, R)
        self.assertEqual(f.configure(False, False, 300, False, 500), [(SH, R)])
        self.assertEqual(f.feed(1, KA, P), [(KA, P)])
    def test_plain_typing_unchanged(self):
        f = mk(sticky=True)
        self.assertEqual(f.feed(0, KA, P) + f.feed(0.05, KA, R), [(KA, P), (KA, R)])

class Combined(unittest.TestCase):
    def test_slow_then_sticky(self):
        f = mk(sticky=True, slow=True, slow_ms=200)
        f.feed(0, SH, P)
        out = f.tick(0.21)                                    # shift accepted
        out += f.feed(0.3, SH, R)
        self.assertEqual(out, [(SH, P)])
        self.assertEqual(f.state()["latched"], [SH])
    def test_bounce_then_slow(self):
        f = mk(bounce=True, slow=True, slow_ms=100)
        f.feed(0, KA, P); f.tick(0.11); f.feed(0.2, KA, R)
        f.feed(0.3, KA, P)                                    # bounce swallowed before slow sees it
        self.assertEqual(f.tick(0.5), [])

class Plumbing(unittest.TestCase):
    def test_parse_and_pipeline(self):
        buf = b"".join(struct.pack(A.EVFMT, 0, 0, t, c, v) for t, c, v in
                       [(A.EV_KEY, SH, 1), (A.EV_SYN, 0, 0), (A.EV_KEY, SH, 0), (A.EV_MSC, 4, 42), (A.EV_KEY, KA, 1), (A.EV_KEY, KA, 0)])
        ev = A.parse_events(buf); self.assertEqual(len(ev), 6)
        f = mk(sticky=True); got = []
        A.run_pipeline(f, 0.0, ev, lambda c, v: got.append((c, v)))
        self.assertEqual(got, [(SH, 1), (KA, 1), (KA, 0), (SH, 0)])
    def test_partial_struct_ignored(self):
        self.assertEqual(A.parse_events(b"\0" * (A.EVSIZE - 1)), [])
    def test_settings_defaults_and_clamp(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "s.json")
            self.assertEqual(A.read_settings(p)["slow_ms"], 300)       # missing file: all off
            self.assertFalse(A.read_settings(p)["sticky"])
            json.dump({"sticky_keys": True, "slow_keys": True, "slow_keys_ms": 99999, "bounce_keys_ms": "x"}, open(p, "w"))
            s = A.read_settings(p)
            self.assertTrue(s["sticky"]); self.assertEqual(s["slow_ms"], 2000); self.assertEqual(s["bounce_ms"], 500)
            open(p, "w").write("{broken")
            self.assertFalse(A.read_settings(p)["sticky"])

if __name__ == "__main__":
    unittest.main(verbosity=2)
