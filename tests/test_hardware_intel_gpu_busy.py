#!/usr/bin/env python3
"""PRP-0574: hardware-io.py Intel GPU busy % comes from DRM fdinfo engine time, not RC6 awake time."""
from __future__ import annotations

import importlib.util
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SRC = Path(__file__).resolve().parent.parent / "quickshell" / "hardware-io.py"
spec = importlib.util.spec_from_file_location("hardware_io", SRC)
hw = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hw)

SEC = 1_000_000_000


def _make_intel_sysfs(root: Path, driver: str = "i915", slot: str = "0000:00:02.0"):
    pci = root / "sys" / "devices" / "pci0000:00" / slot
    drv_dir = root / "sys" / "bus" / "pci" / "drivers" / driver
    card = root / "sys" / "class" / "drm" / "card1"
    (pci / "power").mkdir(parents=True)
    drv_dir.mkdir(parents=True)
    (card / "gt" / "gt0").mkdir(parents=True)

    (pci / "vendor").write_text("0x8086\n")
    (pci / "device").write_text("0x46a6\n")
    (pci / "power" / "runtime_status").write_text("active\n")
    (pci / "power_state").write_text("D0\n")
    os.symlink(drv_dir, pci / "driver")
    os.symlink(pci, card / "device")

    (card / "gt" / "gt0" / "rc6_residency_ms").write_text("5000\n")
    (card / "gt_act_freq_mhz").write_text("600\n")
    (card / "gt_max_freq_mhz").write_text("1400\n")
    (card / "gt_min_freq_mhz").write_text("300\n")
    return card


class TestHardwareIntelGpuBusy(unittest.TestCase):
    def test_engine_busy_math(self):
        b = hw._engine_busy
        self.assertEqual(b({"1 render": 0, "2 render": 0}, {"1 render": SEC * 0.5, "2 render": SEC * 0.1}, 1.0), 60.0)
        self.assertEqual(b({"1 render": 0, "1 copy": 0}, {"1 render": SEC * 0.3, "1 copy": SEC * 0.2}, 1.0), 30.0)
        self.assertEqual(b({"1 render": 5 * SEC}, {"1 render": 5 * SEC}, 1.0), 0.0)
        self.assertEqual(b({"1 render": 0}, {"1 render": 0, "9 render": 40 * SEC}, 1.0), 0.0)
        self.assertEqual(b({"1 render": 0}, {"1 render": 3 * SEC}, 1.0), 100.0)
        self.assertIsNone(b({}, {"1 render": SEC}, 1.0))
        self.assertIsNone(b(None, {"1 render": SEC}, 1.0))
        self.assertIsNone(b({"1 render": 0}, {"1 render": SEC}, 0.1))

    def test_awake_idle_and_active_engine_and_fallback(self):
        slot = "0000:00:02.0"
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            card = _make_intel_sysfs(tmp, driver="i915", slot=slot)
            cache_file = tmp / "hardware-gpu.json"
            rc6_file = card / "gt" / "gt0" / "rc6_residency_ms"
            real_path = hw.Path

            def fake_path(arg):
                if str(arg) == "/sys/class/drm":
                    return tmp / "sys" / "class" / "drm"
                return real_path(arg)

            t_now = [100.0]
            eng_map = [{slot: {"1 render": 1.0 * SEC}}]

            with mock.patch.object(hw, "_GPU_CACHE", cache_file), \
                 mock.patch.object(hw, "Path", side_effect=fake_path), \
                 mock.patch.object(hw, "_pci_name", return_value="Intel Iris Xe Graphics"), \
                 mock.patch.object(hw, "_intel_engine_ns", side_effect=lambda: eng_map[0]), \
                 mock.patch.object(hw.time, "time", side_effect=lambda: t_now[0]):

                # Poll 1: establishes baseline -> util and awakePct both None.
                g1 = hw._gpus()[0]
                self.assertEqual(g1["vendor"], "intel")
                self.assertIsNone(g1["util"])
                self.assertIsNone(g1["awakePct"])

                # Poll 2: 2s later, GPU stayed 100% awake (rc6 unchanged), 0 engine work -> util 0.0%, awakePct 100.0%.
                t_now[0] = 102.0
                g2 = hw._gpus()[0]
                self.assertEqual(g2["util"], 0.0)
                self.assertEqual(g2["awakePct"], 100.0)

                # Poll 3: 2s later, still 100% awake, engine ran 0.24s (12% of 2s).
                t_now[0] = 104.0
                eng_map[0] = {slot: {"1 render": 1.24 * SEC}}
                g3 = hw._gpus()[0]
                self.assertEqual(g3["util"], 12.0)
                self.assertEqual(g3["awakePct"], 100.0)

                # Poll 4: 2s later, 1500ms in RC6 (25% awake), engine ran 0.50s (25% busy).
                t_now[0] = 106.0
                rc6_file.write_text("6500\n")
                eng_map[0] = {slot: {"1 render": 1.74 * SEC}}
                g4 = hw._gpus()[0]
                self.assertEqual(g4["util"], 25.0)
                self.assertEqual(g4["awakePct"], 25.0)

                # Poll 5: fdinfo unreadable ({}) -> util is None (never falls back to awakePct), awakePct still works.
                t_now[0] = 108.0
                eng_map[0] = {}
                g5 = hw._gpus()[0]
                self.assertIsNone(g5["util"])
                self.assertEqual(g5["awakePct"], 100.0)

    def test_xe_driver_uses_engine_busy(self):
        slot = "0000:00:02.0"
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            _make_intel_sysfs(tmp, driver="xe", slot=slot)
            cache_file = tmp / "hardware-gpu.json"
            real_path = hw.Path

            def fake_path(arg):
                if str(arg) == "/sys/class/drm":
                    return tmp / "sys" / "class" / "drm"
                return real_path(arg)

            t_now = [200.0]
            eng_map = [{slot: {"7 rcs": 2.0 * SEC}}]

            with mock.patch.object(hw, "_GPU_CACHE", cache_file), \
                 mock.patch.object(hw, "Path", side_effect=fake_path), \
                 mock.patch.object(hw, "_pci_name", return_value="Intel Xe"), \
                 mock.patch.object(hw, "_intel_engine_ns", side_effect=lambda: eng_map[0]), \
                 mock.patch.object(hw.time, "time", side_effect=lambda: t_now[0]):

                hw._gpus()
                t_now[0] = 202.0
                eng_map[0] = {slot: {"7 rcs": 2.6 * SEC}}
                g = hw._gpus()[0]
                self.assertEqual(g["driver"], "xe")
                self.assertEqual(g["util"], 30.0)
                self.assertEqual(g["awakePct"], 100.0)

    def test_intel_engine_ns_handles_unreadable_proc(self):
        with mock.patch.object(hw.os, "listdir", side_effect=PermissionError("denied")):
            self.assertEqual(hw._intel_engine_ns(), {})
        self.assertIsInstance(hw._intel_engine_ns(), dict)


if __name__ == "__main__":
    unittest.main()
