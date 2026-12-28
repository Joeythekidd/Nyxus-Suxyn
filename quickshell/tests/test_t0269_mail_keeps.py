#!/usr/bin/env python3
"""T-0269: what Mail keeps on this computer is never lost to a file that can not be read. mail-io.py on its own, in a throwaway
home; no server is asked and nothing is sent.
  1. Flags, snoozes and reminders (marks.json): a damaged file comes back from its backup, a file that can not be opened is left
     as it is and the change is refused.
  2. A scheduled message or a draft that can not be read is counted and never deleted.
  3. The copy of a folder that can not be read is not an empty folder.
Run: python3 -B tests/test_t0269_mail_keeps.py     exit 0 = PASS"""
import json, os, pathlib, shutil, subprocess, sys, tempfile, time

IO = pathlib.Path(__file__).resolve().parent.parent / "mail-io.py"
bad = n = 0


def ok(c, what, more=""):
    global bad, n
    n += 1
    bad += not c
    print("%s  %s%s" % ("ok  " if c else "FAIL", what, "" if c else "\n      %s" % str(more)[:700]))


def main():
    w = pathlib.Path(tempfile.mkdtemp(prefix="t269-"))
    e = dict(os.environ, HOME=str(w), XDG_CONFIG_HOME=str(w / "cfg"), XDG_CACHE_HOME=str(w / "cache"), XDG_STATE_HOME=str(w / "state"), DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent")

    def run(*a):
        r = subprocess.run([sys.executable, "-B", str(IO)] + list(a), input="", capture_output=True, text=True, env=e, timeout=60)
        try:
            return json.loads(r.stdout)
        except ValueError:
            return {"ok": False, "raw": r.stdout, "err": r.stderr}
    mark = lambda **k: run("setmark", json.dumps(k))
    snooze = lambda mid, until: mark(op="snooze", until=until, items=[{"mid": mid, "acct": "a", "folder": "INBOX", "uid": 1, "subject": mid}])
    later = time.time() + 9e5
    try:
        ok(snooze("one", later).get("ok") and mark(op="flag", colour=2, mids=["f1"]).get("ok"), "a snooze and a flag are kept")
        f = next(w.rglob("marks.json"))
        whole = f.read_text()
        f.write_text(whole[: len(whole) // 2])
        r = run("marks")
        ok([s["mid"] for s in r.get("snooze", [])] == ["one"], "the file is damaged: its backup is used", r)
        r = snooze("two", later)
        ok(sorted(s["mid"] for s in run("marks").get("snooze", [])) == ["one", "two"], "a change to a damaged file keeps what was there", (r, f.read_text()))
        before = f.read_bytes()
        f.chmod(0)
        r, look = snooze("three", later), run("marks")
        f.chmod(0o600)
        ok(r.get("ok") is False and look.get("ok") is False and f.read_bytes() == before, "a file that can not be opened: the change is refused, nothing is written over it", (r, look))
        ok(run("due").get("ok") and f.read_bytes() == before, "nothing is due: the file is not written", run("due"))

        conf = w / "cfg/nyxus/mail/accounts.json"
        conf.parent.mkdir(parents=True, exist_ok=True)
        conf.write_text(json.dumps([{"id": "a", "email": "sam@example.org"}]))
        r = run("queue", "a", json.dumps({"to": "ada@example.org", "subject": "s", "text": "Dear Ada", "sendAt": later}))
        box = next(w.rglob("outbox"))
        q = box / (str(r.get("id")) + ".json")
        words = q.read_bytes()
        q.chmod(0)
        r, look = run("unqueue", q.stem), run("outbox")
        there = q.exists()
        if there:
            q.chmod(0o600)
        ok(there and q.read_bytes() == words and r.get("ok") is False, "a scheduled message that can not be read is not deleted", r)
        ok(look.get("ok") and look.get("outbox") == [] and look.get("bad") == 1, "and it is counted", look)
        ok(run("unqueue", q.stem).get("message", {}).get("text") == "Dear Ada", "readable again, it is taken back whole")
        r = run("savedraft", json.dumps({"to": "ada@example.org", "subject": "d", "text": "x"}))
        (next(w.rglob("drafts")) / (r["id"] + ".json")).write_text("{")
        look = run("drafts")
        ok([x["subject"] for x in look.get("drafts", [])] == ["s"] and look.get("bad") == 1, "a draft that can not be read is counted, beside the letter that was taken back", look)

        sys.path.insert(0, str(IO.parent))
        os.environ.update({k: v for k, v in e.items() if k.startswith("XDG_") or k == "HOME"})
        import importlib.util
        spec = importlib.util.spec_from_file_location("mailio", IO)
        m = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(m)
        r = run("list", "a", "INBOX")
        ok(r.get("messages") == [] and r.get("lost") is False, "a folder that was never opened has no copy to lose", r)
        p = m._hdrs_path("a", "INBOX")
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text('[{"uid": 1}]')
        r = run("list", "a", "INBOX")
        ok(len(r.get("messages", [])) == 1 and r.get("lost") is False, "a copy", r)
        p.write_text('[{"uid": 1')
        r = run("list", "a", "INBOX")
        ok(r.get("messages") == [] and r.get("lost") is True, "a copy that can not be read is told", r)
    finally:
        shutil.rmtree(w, ignore_errors=True)
    print("\ntest_t0269_mail_keeps: %s  %d of %d checks" % ("PASS" if not bad else "FAIL", n - bad, n))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
