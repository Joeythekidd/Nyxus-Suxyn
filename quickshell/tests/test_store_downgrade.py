"""upd-rollback: store-io's `downgrade` transaction (Settings > Updates, "Put the earlier versions back").
Run: python3 -I tests/test_store_downgrade.py   (from the shell's folder)

Uses the Q-021 harness (tests/test_store_q021.py): STORE_MODE=stub, a sealed PATH of the test's own stand-ins
and plain tools only, a canary for every privileged tool. The helper stand-in has the real `# verbs:` contract.
"""
import importlib.util
import os
import sys
import unittest
from pathlib import Path

_spec = importlib.util.spec_from_file_location("q021", Path(__file__).resolve().parent / "test_store_q021.py")
q021 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(q021)

HELPER_NEW = ('#!/bin/sh\n# verbs: install remove remove-deps clean-cache install-file downgrade-files update\n'
              'v=$1; shift\necho "helper $v $*" >> "$STUB_STATE/calls"\n'
              'case $v in downgrade-files) exec pacman -U --noconfirm "$@";; esac\nexit 2\n')


class Downgrade(q021.Base):
    def setUp(self):
        super().setUp()
        self.cache = self.t / "cache"
        self.cache.mkdir()

    def pkg(self, name, sig=True):
        p = self.cache / name
        p.write_text("pkg")
        if sig:
            (self.cache / (name + ".sig")).write_text("sig")
        return str(p)

    def test_needs_the_new_helper_verb(self):
        a = self.pkg("mesa-1:26.0.1-1-x86_64.pkg.tar.zst")
        d, _ = self.done("downgrade", "pacman", a)           # the harness helper has no downgrade-files
        self.assertFalse(d["ok"])
        self.assertIn("newer package helper", d["error"])
        self.assertEqual(self.calls(), [])

    def test_one_transaction_through_the_helper(self):
        q021.write_exec(self.stub / "nyxus-pkg-helper", HELPER_NEW)
        a = self.pkg("mesa-1:26.0.1-1-x86_64.pkg.tar.zst")
        b = self.pkg("linux-7.3.5.arch1-1-x86_64.pkg.tar.zst")
        d, _ = self.done("downgrade", "pacman", a, b)
        self.assertTrue(d["ok"], d)
        calls = self.calls()
        self.assertIn("pkexec %s/nyxus-pkg-helper downgrade-files %s %s" % (self.stub, a, b), calls)
        self.assertEqual(sum(1 for c in calls if c.startswith("pacman -U")), 1)

    def test_refuses_unsigned_and_non_files(self):
        q021.write_exec(self.stub / "nyxus-pkg-helper", HELPER_NEW)
        a = self.pkg("mesa-1:26.0.1-1-x86_64.pkg.tar.zst", sig=False)
        for args in ([a], ["mesa"], ["/nope/x-1-1-any.pkg.tar.zst"], []):
            d, _ = self.done("downgrade", "pacman", *args)
            self.assertFalse(d["ok"], args)
        self.assertEqual(self.calls(), [])

    def test_password_cancelled_in_words(self):
        q021.write_exec(self.stub / "nyxus-pkg-helper", HELPER_NEW)
        (self.state / "deny").write_text("")
        d, _ = self.done("downgrade", "pacman", self.pkg("zlib-1.3-1-x86_64.pkg.tar.zst"))
        self.assertFalse(d["ok"])
        self.assertIn("password was cancelled", d["error"])


if __name__ == "__main__":
    unittest.main()
