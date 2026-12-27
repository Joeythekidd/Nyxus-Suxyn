#!/usr/bin/env python3
"""End-to-end run of the real Daemon.loop (settings polling, select, slow-key timers) with pipes standing in for
/dev/input and a recording sink standing in for uinput. Real clock, real settings.json edits. python3 -I this file."""
import os, sys, json, struct, tempfile, threading, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts"))
import nyxus_accesskeys as A

class Sink:
    def __init__(s): s.ev = []; s.closed = False
    def emit(s, c, v): s.ev.append((round(time.monotonic() - T0, 2), c, v))
    def close(s): s.closed = True

def send(w, code, val):
    os.write(w, struct.pack(A.EVFMT, 0, 0, A.EV_KEY, code, val) + struct.pack(A.EVFMT, 0, 0, A.EV_SYN, 0, 0))

with tempfile.TemporaryDirectory() as d:
    os.environ["XDG_RUNTIME_DIR"] = d          # HF5: never touch the real session's pidfile
    sp = os.path.join(d, "settings.json"); evdir = os.path.join(d, "input"); os.mkdir(evdir)
    def cfg(**k):
        with open(sp, "w") as f: json.dump(k, f)
    cfg(sticky_keys=False)
    r, w = os.pipe(); os.set_blocking(r, False)
    dm = A.Daemon(settings_file=sp, event_dir=evdir); dm.devs["fake"] = r; sink = Sink(); dm.ui = sink
    T0 = time.monotonic(); th = threading.Thread(target=dm.loop, daemon=True); th.start()
    ok = True
    def check(name, cond):
        global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name)
    time.sleep(1.3)
    check("all switches off: daemon releases the keyboard (no grab) and the virtual device", not dm.devs and sink.closed)
    # the fake device was dropped by release_all(); re-add it as a replug would
    r, w = os.pipe(); os.set_blocking(r, False)
    dm.devs["fake"] = r; dm.ui = sink = Sink()
    cfg(slow_keys=True, slow_keys_ms=400); time.sleep(1.3)
    sink.ev.clear(); send(w, 30, 1); time.sleep(0.15); send(w, 30, 0); time.sleep(0.3)
    check("slow keys 400 ms: a 150 ms tap on A produces nothing", sink.ev == [])
    tp = time.monotonic() - T0; send(w, 30, 1); time.sleep(0.7); send(w, 30, 0); time.sleep(0.2)
    got = [(c, v) for _, c, v in sink.ev]
    check("slow keys 400 ms: a 700 ms hold produces press then release", got == [(30, 1), (30, 0)])
    check("  ...and the press came after the 400 ms hold, not at once", sink.ev and 0.35 <= sink.ev[0][0] - tp <= 0.6)
    cfg(slow_keys=False, bounce_keys=True, bounce_keys_ms=600); time.sleep(1.3)
    sink.ev.clear(); send(w, 48, 1); send(w, 48, 0); time.sleep(0.2); send(w, 48, 1); send(w, 48, 0); time.sleep(0.2)
    check("bounce keys 600 ms: a double press 200 ms apart gives ONE press/release", [(c, v) for _, c, v in sink.ev] == [(48, 1), (48, 0)])
    time.sleep(0.8); sink.ev.clear(); send(w, 48, 1); send(w, 48, 0); time.sleep(0.2)
    check("bounce keys: the same key again after the window counts", [(c, v) for _, c, v in sink.ev] == [(48, 1), (48, 0)])
    cfg(bounce_keys=False, sticky_keys=True); time.sleep(1.3)
    sink.ev.clear(); send(w, 42, 1); send(w, 42, 0); time.sleep(0.2)
    check("sticky keys: tap Shift leaves Shift down (press only)", [(c, v) for _, c, v in sink.ev] == [(42, 1)])
    send(w, 30, 1); send(w, 30, 0); time.sleep(0.2)
    check("sticky keys: next key A, then Shift is released", [(c, v) for _, c, v in sink.ev] == [(42, 1), (30, 1), (30, 0), (42, 0)])
    send(w, 29, 1); send(w, 29, 0); time.sleep(0.2); sink.ev.clear()
    cfg(sticky_keys=False); time.sleep(1.3)
    check("sticky keys switched off while Ctrl is latched: Ctrl is released", (29, 0) in [(c, v) for _, c, v in sink.ev])
    dm.stop = True; th.join(3)
    check("daemon stops cleanly on request", not th.is_alive())
    sys.exit(0 if ok else 1)
