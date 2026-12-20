"""python3 tests/test_portal_filechooser.py — the file-dialog portal never leaves an app waiting for ever (Q-001f).

The shell is a stand-in script (NYXUS_PORTAL_QS), so no real shell, bus or window is touched: it prints the
`files pickstate` reply the test chose and records every call it gets.
"""
import importlib.machinery, importlib.util, json, os, sys, tempfile, unittest
from pathlib import Path

SRC = Path(__file__).resolve().parent.parent / "bin" / "nyxus-portal-filechooser"

STUB = r'''#!/usr/bin/env python3
import json, os, sys
d = os.environ["PORTAL_STUB_DIR"]
with open(os.path.join(d, "calls"), "a") as f:
    f.write(json.dumps(sys.argv[1:]) + "\n")
st = open(os.path.join(d, "state")).read()
if st.startswith("EXIT"):
    sys.stderr.write("no shell\n")
    sys.exit(1)
if sys.argv[1:3] == ["files", "pickstate"]:
    print(st)
elif sys.argv[1:3] == ["files", "pickcancel"]:
    print("cancelled")
elif sys.argv[1:3] == ["files", "pickx"]:
    print("pick save")
'''


def load():
    loader = importlib.machinery.SourceFileLoader("pfc", str(SRC))
    spec = importlib.util.spec_from_loader("pfc", loader)
    m = importlib.util.module_from_spec(spec)
    loader.exec_module(m)
    return m


class FakeInvocation:
    def __init__(self):
        self.replies = []

    def return_value(self, v):
        self.replies.append(v.unpack())


class FakeSvc:
    def __init__(self):
        self.con = None
        self.done = []

    def job_done(self, job):
        self.done.append(job)


class Dialog(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.t = Path(self.tmp.name)
        (self.t / "run").mkdir()
        os.environ["XDG_RUNTIME_DIR"] = str(self.t / "run")
        os.environ["PORTAL_STUB_DIR"] = str(self.t)
        stub = self.t / "qs-stub"
        stub.write_text(STUB)
        stub.chmod(0o755)
        os.environ["NYXUS_PORTAL_QS"] = "%s %s" % (sys.executable, stub)
        self.m = load()
        self.inv = FakeInvocation()
        self.svc = FakeSvc()
        self.job = self.m.Job(self.svc, self.inv, "SaveFile", "/org/x/request/1", "Save File",
                              {"current_name": "report.pdf"})

    def tearDown(self):
        self.tmp.cleanup()

    def state(self, st):
        (self.t / "state").write_text(st if isinstance(st, str) else json.dumps(st))

    def calls(self):
        p = self.t / "calls"
        return [json.loads(x) for x in p.read_text().splitlines()] if p.exists() else []

    def check(self, n=1):
        for _ in range(n):
            self.job.next_alive = 0.0          # the 3 s check is due now
            self.job.poll()

    def started(self):
        self.state({"on": False})
        self.assertTrue(self.job.start())
        self.assertTrue(self.job.started)

    def ours(self, **kw):
        st = {"on": True, "mapped": True, "out": str(self.job.out), "kind": "save"}
        st.update(kw)
        return st

    # ── the contract: same answers as before ─────────────────────────────────
    def test_answer_path(self):
        self.started()
        self.job.out.write_text("/x/report.pdf\n")
        self.job.poll()
        self.assertEqual(self.inv.replies, [(0, {"uris": ["file:///x/report.pdf"]})])

    def test_answer_cancel(self):
        self.started()
        self.job.out.write_text("__CANCEL__\n")
        self.job.poll()
        self.assertEqual(self.inv.replies, [(1, {})])

    # ── liveness ─────────────────────────────────────────────────────────────
    def test_up_and_on_screen_keeps_waiting(self):
        self.started()
        self.state(self.ours())
        self.check(6)
        self.assertEqual(self.inv.replies, [])

    def test_not_on_screen_cancels_after_two_checks(self):
        """The 12-05 freeze: the dialog is up in the shell, but its window was closed by the compositor."""
        self.started()
        self.state(self.ours(mapped=False))
        self.check(1)
        self.assertEqual(self.inv.replies, [], "one check is not enough (the window may be mapping)")
        self.check(1)
        self.assertEqual(self.inv.replies, [(1, {})])
        self.assertIn(["files", "pickcancel", str(self.job.out)], self.calls(),
                      "the shell is told to take its invisible dialog down too (else every later request is 'busy')")

    def test_one_blip_does_not_cancel(self):
        self.started()
        self.state(self.ours(mapped=False))
        self.check(1)
        self.state(self.ours())
        self.check(1)
        self.state(self.ours(mapped=False))
        self.check(1)
        self.assertEqual(self.inv.replies, [], "misses must be consecutive")
        self.check(1)
        self.assertEqual(self.inv.replies, [(1, {})])

    def test_shell_restarted_cancels(self):
        self.started()
        self.state({"on": False, "mapped": False, "out": ""})
        self.check(2)
        self.assertEqual(self.inv.replies, [(1, {})])
        self.assertNotIn("pickcancel", [c[1] for c in self.calls() if len(c) > 1])

    def test_shell_gone_cancels(self):
        self.started()
        self.state("EXIT")
        self.check(2)
        self.assertEqual(self.inv.replies, [(1, {})])
        # Q-001g HF2: a hung shell that comes back must not keep an orphan dialog
        self.assertIn(["files", "pickcancel", str(self.job.out)], self.calls())

    def test_unreadable_reply_cancels_and_takes_dialog_down(self):
        self.started()
        self.state("garbage")
        self.check(2)
        self.assertEqual(self.inv.replies, [(1, {})])
        self.assertIn(["files", "pickcancel", str(self.job.out)], self.calls())

    def test_someone_elses_dialog_cancels_without_touching_it(self):
        self.started()
        self.state(self.ours(out="/run/other/answer"))
        self.check(2)
        self.assertEqual(self.inv.replies, [(1, {})])
        self.assertNotIn("pickcancel", [c[1] for c in self.calls() if len(c) > 1],
                         "never cancel another request's dialog")

    def test_older_shell_without_mapped_is_judged_on_on(self):
        self.started()
        self.state({"on": True, "kind": "save"})
        self.check(5)
        self.assertEqual(self.inv.replies, [])

    def test_answer_written_between_checks_wins(self):
        self.started()
        self.state(self.ours(mapped=False))
        self.check(1)
        self.job.out.write_text("/x/a.pdf\n")
        self.check(1)
        self.assertEqual(self.inv.replies, [(0, {"uris": ["file:///x/a.pdf"]})])


class Trouble(unittest.TestCase):
    def setUp(self):
        self.m = load()

    def test_table(self):
        f = self.m.dialog_trouble
        a = "/run/a/answer"
        self.assertEqual(f(1, "", a), "no shell")
        self.assertEqual(f(0, "garbage", a), "unreadable")
        self.assertEqual(f(0, "[1]", a), "unreadable")
        self.assertEqual(f(0, json.dumps({"on": False}), a), "not up")
        self.assertEqual(f(0, json.dumps({"on": True, "out": "/b"}), a), "not ours")
        self.assertEqual(f(0, json.dumps({"on": True, "out": a, "mapped": False}), a), "not on screen")
        self.assertEqual(f(0, json.dumps({"on": True, "out": a, "mapped": True}), a), "")
        self.assertEqual(f(0, json.dumps({"on": True, "out": "", "mapped": True}), a), "")
        self.assertEqual(f(0, json.dumps({"on": True}), a), "")


if __name__ == "__main__":
    unittest.main()
