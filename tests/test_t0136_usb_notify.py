#!/usr/bin/env python3
"""T-0136 (PRP-0296): the USB service obeys Settings > USB > Show a notification.

The real watcher's event handler, with a stand-in notify-send and a throw-away HOME. No udev, no real drive.
Run: python3 tests/test_t0136_usb_notify.py   (exit 0 = PASS)
"""
import json, os, pathlib, sys, tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
bad = 0


def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    bad += 0 if cond else 1


with tempfile.TemporaryDirectory() as tmp:
    home = pathlib.Path(tmp)
    (home / "bin").mkdir()
    sent = home / "sent"
    (home / "bin/notify-send").write_text('#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s"\n' % sent)
    (home / "bin/notify-send").chmod(0o755)
    os.environ.update(HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"), PATH="%s:/usr/bin:/bin" % (home / "bin"))
    sys.path.insert(0, str(REPO / "opt/nyxus"))
    sys.dont_write_bytecode = True
    import nyxus_usb_watch as w  # noqa: E402  (HOME is set first: it makes its log folder at import)
    offers = []
    w._offer_backup = offers.append  # never starts a real nyxus-backup
    cfg = home / ".config/nyxus/settings.json"
    cfg.parent.mkdir(parents=True)

    def toasts(text):
        if text is None:
            cfg.unlink(missing_ok=True)
        else:
            cfg.write_text(text)
        sent.unlink(missing_ok=True)
        for action in ("add", "remove"):
            w._flush(action, "/dev/sdz1", "partition", "Acme", "Stick", "TESTLABEL", "/devices/pci0/usb1/1-1")
        return len(sent.read_text().splitlines()) if sent.exists() else 0

    ok(toasts(None) == 2, "no settings file: a pop-up for plugging in and one for removing (the default is on)")
    ok(toasts(json.dumps({"usb_notify": True})) == 2, "switched on: both pop-ups")
    n = toasts(json.dumps({"usb_notify": False}))
    ok(n == 0, "switched off: no pop-up (%d)" % n)
    ok(offers and offers[-1] == "TESTLABEL", "switched off: a registered backup drive is still offered its backup")
    ok(toasts("{ not json") == 2, "a broken settings file: the default")

print("\ntest_t0136_usb_notify: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
