#!/usr/bin/env python3
"""T-0326: an Intel GPU's busy % is engine time, not the time it was awake (100 % minus RC6)."""
import importlib.util
import sys
from pathlib import Path

SRC = Path(__file__).resolve().parent.parent / "quickshell" / "sysmon-io.py"
spec = importlib.util.spec_from_file_location("sysmon_io", SRC)
sm = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sm)
bad = 0


def ok(name, cond, got=""):
    global bad
    bad += not cond
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else f"   got: {got!r}"))


B = sm._engine_busy
S = 1_000_000_000
r = B({"1 render": 0, "2 render": 0}, {"1 render": S * 0.5, "2 render": S * 0.1}, 1.0)
ok("two programs on one engine add up", r == 60.0, r)
r = B({"1 render": 0, "1 copy": 0}, {"1 render": S * 0.3, "1 copy": S * 0.2}, 1.0)
ok("the busiest engine counts, engines are not added together", r == 30.0, r)
r = B({"1 render": 5 * S}, {"1 render": 5 * S}, 1.0)
ok("an idle GPU reads 0", r == 0.0, r)
r = B({"1 render": 0}, {"1 render": 0, "9 render": 40 * S}, 1.0)
ok("a program that is new is not guessed", r == 0.0, r)
r = B({"1 render": 0}, {"1 render": 3 * S}, 1.0)
ok("never above 100", r == 100.0, r)
ok("no first reading, no number", B({}, {"1 render": S}, 1.0) is None and B(None, {"1 render": S}, 1.0) is None)
ok("too short an interval, no number", B({"1 render": 0}, {"1 render": S}, 0.1) is None)


# a whole card, with a GPU that is awake all the time and works 12 % of it
class FakeCard:
    name = "card1"

    def __init__(self, p=""):
        self.p = p

    def __truediv__(self, x):
        return FakeCard(self.p + "/" + x)

    def is_dir(self):
        return True

    def resolve(self):
        return Path("/sys/devices/pci0000:00/0000:00:02.0")

    def __lt__(self, o):
        return False


class FakePath:
    def __init__(self, *_):
        pass

    def glob(self, _):
        return [FakeCard()]


real_path, real_rd, real_ns = sm.Path, sm._rd_text, sm._intel_engine_ns
sm.Path = FakePath
sm._rd_text = lambda c: {"/device/vendor": "0x8086", "/gt/gt0/rc6_residency_ms": "5000",
                         "/gt/gt0/rps_act_freq_mhz": "600", "/gt/gt0/rps_max_freq_mhz": "1400",
                         "/gt/gt0/rps_RP0_freq_mhz": "1400"}.get(c.p)
slot = "0000:00:02.0"
sm._intel_engine_ns = lambda: {slot: {"1 render": S * 1.24}}
try:
    gpus, rc6, eng = sm._intel_gpus({"card1": 5000}, 102.0, 100.0, {slot: {"1 render": S * 1.0}})
    g = gpus[0]
    ok("awake all the time, at work 12 %: busy says 12", g["utilPct"] == 12.0, g["utilPct"])
    ok("the awake time keeps a name of its own", g["awakePct"] == 100.0, g["awakePct"])
    ok("the counters are handed back for the next sample", rc6 == {"card1": 5000} and slot in eng, (rc6, eng))
    g = sm._intel_gpus({}, 100.0, 100.0)[0][0]
    ok("the first sample says why it has no number", g["utilPct"] is None and "second" in g["utilReason"], g)
    sm._intel_engine_ns = lambda: {}
    g = sm._intel_gpus({"card1": 5000}, 102.0, 100.0, {})[0][0]
    ok("without counters it never falls back to the awake time", g["utilPct"] is None and g["utilReason"], g)
finally:
    sm.Path, sm._rd_text, sm._intel_engine_ns = real_path, real_rd, real_ns

ok("the reader runs on this computer", isinstance(sm._intel_engine_ns(), dict))
print("test_t0326_intel_gpu_busy:", "FAIL" if bad else "PASS")
sys.exit(1 if bad else 0)
