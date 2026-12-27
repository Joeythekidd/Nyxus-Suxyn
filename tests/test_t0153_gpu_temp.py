#!/usr/bin/env python3
"""T-0153: the GPU temperature is the temperature of the chip whose GPU busy figure stands beside it.

A laptop with a built-in AMD chip and an NVIDIA card showed the built-in chip's 64 °C next to the card's busy figure,
while the card was at 80 °C.

  Computers  the real quickshell/vitals-io.py, as its own process, on made-up /sys and /proc trees (bwrap), one per kind
             of computer in MACHINES below, with a stand-in nvidia-smi that counts how often it is asked.
  Stream     the same process kept open while the shell goes from the ambient samples to the full ones and back.
  Shell      the real quickshell/Sys.qml (stand-ins from test_audit_pack_lock_power.py), fed with what the helper printed.

`python3 tests/test_t0153_gpu_temp.py --table` prints the table of computers with what the helper says for each.
"""
import importlib.util, json, os, pathlib, shutil, subprocess, sys, tempfile, unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
HELPER = ROOT / "quickshell/vitals-io.py"
AMD, NV, INTEL = "0x1002", "0x10de", "0x8086"


def amd(slot="0000:05:00.0", busy=7, temp=64):
    return {"slot": slot, "vendor": AMD, "busy": busy, "temp": temp}


def nvidia(power="active"):
    return {"slot": "0000:01:00.0", "vendor": NV, "power": power}


def intel():
    return {"slot": "0000:00:02.0", "vendor": INTEL, "mhz": (650, 1300)}


# name, chips in card order, the mainboard's "GPU" sensor (None: no such sensor), what nvidia-smi says (None: not
# installed) → line 7 of a full sample, GPU °C in a full sample, GPU °C in a core sample (0 = not shown)
MACHINES = [
    ("AMD + NVIDIA, Dell, card awake", [nvidia(), amd()], 79, "91, 80", "nv 91 80", 80, 79),
    ("AMD + NVIDIA, Dell, card asleep", [nvidia("suspended"), amd()], 52, "0, 45", "nv 0 0", 0, 0),
    ("AMD + NVIDIA, no board sensor, awake", [nvidia(), amd()], None, "91, 80", "nv 91 80", 80, 0),
    ("AMD + NVIDIA, no board sensor, asleep", [nvidia("suspended"), amd()], None, "0, 45", "nv 0 0", 0, 0),
    ("AMD + NVIDIA, nvidia-smi gives nothing", [nvidia(), amd()], None, "", "none", 0, 0),
    ("AMD + NVIDIA, Dell, no nvidia-smi", [nvidia(), amd()], 79, None, "amd 7", 64, 64),
    ("Intel + NVIDIA, awake", [intel(), nvidia()], None, "35, 71", "nv 35 71", 71, 0),
    ("Intel + NVIDIA, Dell, awake", [intel(), nvidia()], 70, "35, 71", "nv 35 71", 71, 70),
    ("Intel + NVIDIA, Dell, asleep", [intel(), nvidia("suspended")], 44, "0, 45", "nv 0 0", 0, 0),
    ("Intel + NVIDIA, Dell, no nvidia-smi", [intel(), nvidia()], 70, None, "igpu 50 650", 0, 0),
    ("NVIDIA only (desktop)", [nvidia()], None, "12, 52.06", "nv 12 52", 52, 0),
    ("AMD only", [amd()], None, None, "amd 7", 64, 64),
    ("AMD only, no busy figure", [amd(busy=None)], None, None, "none", 64, 64),
    ("two AMD chips", [amd("0000:03:00.0", 88, 77), amd("0000:0b:00.0", 3, 51)], None, None, "amd 88", 77, 77),
    ("Intel + AMD card asleep", [intel(), amd("0000:03:00.0", None, 41)], None, None, "igpu 50 650", 0, 0),
    ("Intel only", [intel()], None, None, "igpu 50 650", 0, 0),
    ("Intel only, Dell", [intel()], 48, None, "igpu 50 650", 48, 48),
    ("no graphics chip known", [], None, None, "none", 0, 0),
]


def put(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(str(text) + "\n")


class Machine:
    def __init__(self, box, chips, board, smi):
        self.box, self.asked = box, box / "asked"
        sysfs, proc, bins = box / "sys", box / "proc", box / "bin"
        for d in (sysfs / "class/drm", sysfs / "class/hwmon", sysfs / "class/net", sysfs / "bus/pci/devices", proc, bins):
            d.mkdir(parents=True)
        self.asked.write_text("")
        put(proc / "stat", "cpu  100 0 50 1000 5 0 1 0 0 0")
        put(proc / "meminfo", "MemTotal: 32000000 kB\nMemAvailable: 16000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB")
        put(proc / "uptime", "1234.56 999.00")
        put(proc / "net/dev", "Inter-| Receive\n face |bytes\n  eth0: 1 0 0 0 0 0 0 0 1 0 0 0 0 0 0 0")
        hwmon = 0

        def sensors(device, name, temps):
            nonlocal hwmon
            h = device / "hwmon" / ("hwmon%d" % hwmon)
            put(h / "name", name)
            for i, (label, c) in enumerate(temps, 1):
                put(h / ("temp%d_input" % i), c * 1000)
                put(h / ("temp%d_label" % i), label)
            (h / "device").symlink_to("../..")
            (sysfs / "class/hwmon" / h.name).symlink_to(os.path.relpath(h, sysfs / "class/hwmon"))
            hwmon += 1

        sensors(sysfs / "devices/cpu", "k10temp" if not any(c["vendor"] == INTEL for c in chips) else "coretemp", [("Package id 0", 58)])
        for n, c in enumerate(chips):
            dev = sysfs / "devices/pci0000:00" / c["slot"]
            put(dev / "vendor", c["vendor"])
            put(dev / "class", "0x030000")
            put(dev / "power/runtime_status", c.get("power", "active"))
            (sysfs / "bus/pci/devices" / c["slot"]).symlink_to(os.path.relpath(dev, sysfs / "bus/pci/devices"))
            card = dev / "drm" / ("card%d" % n)
            card.mkdir(parents=True)
            (card / "device").symlink_to("../..")
            (sysfs / "class/drm" / card.name).symlink_to(os.path.relpath(card, sysfs / "class/drm"))
            (card / (card.name + "-DP-1")).mkdir()             # a screen socket: "card0-DP-1" is not another chip
            (sysfs / "class/drm" / (card.name + "-DP-1")).symlink_to(os.path.relpath(card / (card.name + "-DP-1"), sysfs / "class/drm"))
            if c["vendor"] == AMD:
                put(dev / "gpu_busy_percent", "" if c["busy"] is None else c["busy"])
                sensors(dev, "amdgpu", [("edge", c["temp"])])
            if c["vendor"] == INTEL:
                put(card / "gt/gt0/rps_act_freq_mhz", c["mhz"][0])
                put(card / "gt/gt0/rps_max_freq_mhz", c["mhz"][1])
            if c["vendor"] == NV:
                (proc / "driver/nvidia/gpus" / c["slot"]).mkdir(parents=True)
        if board is not None:
            sensors(sysfs / "devices/dell", "dell_smm", [("CPU", 57), ("Ambient", 40), ("GPU", board)])
        if smi is not None:
            f = bins / "nvidia-smi"
            f.write_text('#!/bin/sh\necho "$*" >> "%s"\necho "%s"\n' % (self.asked, smi))
            f.chmod(0o755)
        self.command = ["bwrap", "--ro-bind", "/", "/", "--dev", "/dev", "--bind", str(box), str(box), "--bind", str(sysfs), "/sys", "--bind", str(proc), "/proc",
                        "--die-with-parent", "--setenv", "PATH", str(bins), sys.executable, "-I", "-B", str(HELPER)]

    def times_asked(self):
        return len(self.asked.read_text().splitlines())

    def once(self, mode):
        r = subprocess.run([*self.command, "once", mode], capture_output=True, text=True, timeout=30)
        if r.returncode or r.stderr:
            raise AssertionError("the helper failed (%d): %s" % (r.returncode, r.stderr))
        return r.stdout.rstrip("\n").split("\n")


def gpu_c(lines):
    return int(lines[5].split()[2]) // 1000


class Box(unittest.TestCase):
    def machine(self, name):
        _n, chips, board, smi, *_ = next(m for m in MACHINES if m[0] == name)
        return self.build(chips, board, smi)

    def build(self, chips, board, smi):
        if not shutil.which("bwrap"):
            self.skipTest("bwrap is not installed")
        t = pathlib.Path(tempfile.mkdtemp(prefix="nyx-t0153-"))
        self.addCleanup(shutil.rmtree, t, True)
        return Machine(t, chips, board, smi)


class Computers(Box):
    def test_every_kind(self):
        for name, chips, board, smi, line7, full_c, core_c in MACHINES:
            with self.subTest(name):
                m = self.build(chips, board, smi)
                core = m.once("core")
                self.assertEqual((len(core), gpu_c(core)), (7, core_c), "core sample")
                self.assertEqual(m.times_asked(), 0, "a core sample asked nvidia-smi")
                full = m.once("full")
                self.assertEqual((len(full), full[7], gpu_c(full)), (9, line7, full_c), "full sample")
                asleep = any(c.get("power") == "suspended" for c in chips)
                self.assertEqual(m.times_asked(), 0 if smi is None or asleep else 1, "nvidia-smi calls for one full sample")

    def test_the_other_numbers_stay(self):
        """Hottest, processor and case are read as before, whatever the graphics chip does."""
        for name in ("AMD + NVIDIA, Dell, card awake", "AMD + NVIDIA, Dell, card asleep"):
            hot, cpu, _gpu, mem, case = self.machine(name).once("full")[5].split()
            self.assertEqual((hot, cpu, mem, case), ("79000" if "awake" in name else "64000", "58000", "0", "40000"), name)


class Stream(Box):
    def numbers(self, name):
        """One helper kept open: core, full, core, full. A command is answered with a sample at once."""
        m = self.machine(name)
        p = subprocess.Popen(m.command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        out = []
        try:
            for mode in ("core 60000", "full 60000", "core 60000", "full 60000"):
                p.stdin.write(mode + "\n")
                p.stdin.flush()
                block = []
                for line in p.stdout:
                    if line == ".\n":
                        break
                    block.append(line.rstrip("\n"))
                out.append(gpu_c(block))
            p.stdin.close()
            self.assertEqual(p.wait(10), 0)
        finally:
            p.kill()
            p.wait()
            p.stdout.close()
        return out, m.times_asked()

    def test_no_jump_to_the_other_chip(self):
        self.assertEqual(self.numbers("AMD + NVIDIA, Dell, card awake"), ([79, 80, 79, 80], 2))
        self.assertEqual(self.numbers("AMD + NVIDIA, no board sensor, awake"), ([0, 80, 0, 80], 2))
        self.assertEqual(self.numbers("AMD + NVIDIA, Dell, card asleep"), ([0, 0, 0, 0], 0))
        self.assertEqual(self.numbers("AMD only"), ([64, 64, 64, 64], 0))


SHELL_TEST = r"""import QtQuick
import QtTest
import Quickshell
import "../shell"

Item {
    SignalSpy { id: moved; target: Sys; signalName: "gpuTempCChanged" }
    TestCase {
        name: "Shell"
        function test_blocks_data() { return @ROWS@; }
        function test_blocks(d) {
            Sys.vitalsActive = true;
            var p = Quickshell.procs.filter(function (q) { return q.command.join(" ").indexOf("vitals-io.py") > 0; })[0];
            verify(p, "Sys started its helper");
            p.stdout.read(d.full);
            compare(Sys.gpuTempC, d.fullC, "full sample");
            compare(Sys.gpuPercent, d.busy, "busy figure");
            moved.clear();
            p.stdout.read(d.full);
            compare(moved.count, 0, "the same sample again moves nothing on screen");
            p.stdout.read(d.core);
            compare(Sys.gpuTempC, d.coreC, "core sample");
        }
    }
}
"""


class Shell(Box):
    def test_sys_shows_what_the_helper_says(self):
        spec = importlib.util.spec_from_file_location("nyx_lock_power", ROOT / "tests/test_audit_pack_lock_power.py")
        lp = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(lp)
        rows = []
        for name, chips, board, smi, line7, full_c, core_c in MACHINES:
            m = self.build(chips, board, smi)
            rows.append({"tag": name, "full": "\n".join(m.once("full")), "core": "\n".join(m.once("core")), "fullC": full_c, "coreC": core_c,
                         "busy": 0 if line7 == "none" else int(line7.split()[1])})
        lp.TESTS = SHELL_TEST.replace("@ROWS@", json.dumps(rows))
        rc, res, out = lp.F3_F4_Sys.engine(self)
        ran = {k: v for k, v in res.items() if "test_blocks" in k}
        self.assertEqual(len(ran), len(MACHINES), out[-4000:])
        self.assertEqual((rc, [k for k, v in ran.items() if v != "PASS"]), (0, []), out[-6000:])


def table():
    print("| Computer | GPU line, full sample | GPU °C, full | GPU °C, core | nvidia-smi calls |\n|---|---|---|---|---|")
    for name, chips, board, smi, *_ in MACHINES:
        with tempfile.TemporaryDirectory(prefix="nyx-t0153-") as t:
            m = Machine(pathlib.Path(t), chips, board, smi)
            full, core = m.once("full"), m.once("core")
            print("| %s | %s | %s | %s | %d |" % (name, full[7], gpu_c(full) or "–", gpu_c(core) or "–", m.times_asked()))


if __name__ == "__main__":
    if sys.argv[1:] == ["--table"]:
        table()
    else:
        unittest.main(verbosity=2)
