#!/usr/bin/env python3
"""T-0341: regression tests for slow dell_smm hwmon caching in quickshell/vitals-io.py (PRP-0580).

Verifies:
  - SLOW_HWMON == {"dell_smm"} and SLOW_EVERY == 3.
  - Across 6 consecutive sample(True) ticks on a mixed hwmon tree (dell_smm + k10temp + amdgpu + spd5118):
    - dell_smm temp*_input and fan*_input are read ONLY on ticks 0 and 3 (2 reads instead of 6),
      repeating cached integer readings on ticks 1, 2, 4, 5.
    - Static metadata (hwmon*/name, *_label, fan*_max) is read once per topology and cached.
    - Fast sensors (k10temp, amdgpu, spd5118, fast fans) are read fresh on every tick.
  - Switching from core (ticks 0, 1) to full (tick 2+) immediately reads dell_smm fans on the first
    full sample (never returning stale zeros) and throttles every 3rd full sample thereafter;
    re-entering full after core also refreshes fans immediately.
  - Hotplug / hwmon directory additions, removals, sensor file changes, and symlink target swaps
    invalidate the cache immediately and re-read fresh.
  - Zero-RPM cached dell_smm fans stay cached on off-ticks (key membership, not truthiness).
  - Real CLI `once core`, `once full`, and streaming stdin/stdout modes emit exact 7-line / 9-line blocks.

Run: python3 -B -m unittest -v tests/test_t0341_vitals_dell_cache.py
"""
from __future__ import annotations

import collections
import importlib.util
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True

REPO = pathlib.Path(__file__).resolve().parent.parent
VITALS_IO = REPO / "quickshell" / "vitals-io.py"


def _load_vitals(name: str = "vitals_io_t0341"):
    spec = importlib.util.spec_from_file_location(name, str(VITALS_IO))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _put(path: pathlib.Path, text: str | int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f"{text}\n", encoding="utf-8")


class _MockHwmonTree:
    """Synthetic /sys/class/hwmon tree with both slow dell_smm and fast hardware sensors."""

    def __init__(self, root: pathlib.Path):
        self.root = root
        self.hwmon_root = root / "sys" / "class" / "hwmon"
        self.hwmon_root.mkdir(parents=True, exist_ok=True)
        self.devices = root / "sys" / "devices"
        self.devices.mkdir(parents=True, exist_ok=True)

        # hwmon0: fast k10temp
        self.k10 = self._add_hwmon(
            "hwmon0",
            "cpu_k10",
            "k10temp",
            temps=[(1, "Tctl", 58000)],
        )
        # hwmon1: fast amdgpu (with real device dir symlink for realpath lookup)
        self.amd_dev = self.devices / "pci_amd"
        self.amd = self._add_hwmon(
            "hwmon1",
            "pci_amd",
            "amdgpu",
            temps=[(1, "edge", 52000)],
        )
        # hwmon2: fast spd5118 (RAM DIMM sensor)
        self.mem = self._add_hwmon(
            "hwmon2",
            "i2c_ram",
            "spd5118",
            temps=[(1, None, 44000)],
        )
        # hwmon3: slow dell_smm (5 temps + 2 fans + labels + fan_max)
        self.dell = self._add_hwmon(
            "hwmon3",
            "platform_dell",
            "dell_smm",
            temps=[
                (1, "Other", 61000),
                (2, "CPU", 56000),
                (3, "Other", 49000),
                (4, "Ambient", 41000),
                (5, "GPU", 53000),
            ],
            fans=[
                (1, "Processor Fan", 3200, 6800),
                (2, "Video Fan", 2900, 6800),
            ],
        )

    def _add_hwmon(
        self,
        slot: str,
        dev_name: str,
        driver: str,
        temps: list[tuple[int, str | None, int]] = (),
        fans: list[tuple[int, str | None, int, int | None]] = (),
    ) -> pathlib.Path:
        dev = self.devices / dev_name
        h = dev / "hwmon" / slot
        h.mkdir(parents=True, exist_ok=True)
        _put(h / "name", driver)
        for idx, label, val in temps:
            _put(h / f"temp{idx}_input", val)
            if label is not None:
                _put(h / f"temp{idx}_label", label)
        for idx, label, val, fmax in fans:
            _put(h / f"fan{idx}_input", val)
            if label is not None:
                _put(h / f"fan{idx}_label", label)
            if fmax is not None:
                _put(h / f"fan{idx}_max", fmax)
        dev_link = h / "device"
        if not dev_link.exists() and not dev_link.is_symlink():
            dev_link.symlink_to("../..")
        link = self.hwmon_root / slot
        if link.is_symlink() or link.exists():
            link.unlink()
        link.symlink_to(os.path.relpath(h, self.hwmon_root))
        return h

    def hwmon_path(self, slot: str, filename: str) -> str:
        return str(self.hwmon_root / slot / filename)


class TestVitalsDellCache(unittest.TestCase):
    """Unit tests for dell_smm throttling, static metadata caching, mode switches, and hotplug."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="nyx-t0341-")
        self.addCleanup(self.tmp.cleanup)
        self.tree = _MockHwmonTree(pathlib.Path(self.tmp.name))
        self.mod = _load_vitals(f"vitals_io_t0341_{id(self)}")
        self.mod.HWMON_ROOT = str(self.tree.hwmon_root)
        self.mod.reset_hwmon_cache()

        # Keep sample() completely deterministic and independent of host GPU/network state.
        self.amd_dev_str = str(self.tree.amd_dev)
        self.mod.gpu_pick = lambda: ("amd", self.amd_dev_str, "amd 19")
        self.mod.nv_suspended = lambda: False
        self.mod.nv_ask = lambda: ("none", 0)
        self.mod.one_card = lambda: False
        self.mod.links = lambda: "1 1 eth0 1000 wired -1"
        self.mod.cpu_line = lambda: "100 1000"
        self.mod.mem_line = lambda: "32000000 16000000 0 0"
        self.mod.disk_line = lambda: "1000 2000"
        self.mod.net_bytes = lambda proc_net_dev=None: "42"

        self.reads: collections.Counter[str] = collections.Counter()
        self.tick_reads: list[collections.Counter[str]] = []
        orig_rd = self.mod.rd

        def counting_rd(path: str) -> str:
            self.reads[path] += 1
            if self.tick_reads:
                self.tick_reads[-1][path] += 1
            return orig_rd(path)

        self.mod.rd = counting_rd

    def _run_sample(self, full: bool) -> list[str]:
        self.tick_reads.append(collections.Counter())
        raw = self.mod.sample(full)
        self.assertTrue(raw.endswith("\n"))
        return raw.rstrip("\n").split("\n")

    def test_constants_contract(self):
        self.assertEqual(self.mod.SLOW_HWMON, {"dell_smm"})
        self.assertEqual(self.mod.SLOW_EVERY, 3)

    def test_six_consecutive_full_samples_throttle_dell_smm_and_keep_fast_fresh(self):
        dell_temps = [self.tree.hwmon_path("hwmon3", f"temp{i}_input") for i in range(1, 6)]
        dell_fans = [self.tree.hwmon_path("hwmon3", f"fan{i}_input") for i in (1, 2)]
        dell_labels = [self.tree.hwmon_path("hwmon3", f"temp{i}_label") for i in range(1, 6)] + [
            self.tree.hwmon_path("hwmon3", f"fan{i}_label") for i in (1, 2)
        ]
        dell_fmax = [self.tree.hwmon_path("hwmon3", f"fan{i}_max") for i in (1, 2)]
        hwmon_names = [self.tree.hwmon_path(f"hwmon{i}", "name") for i in range(4)]

        k10_temp = self.tree.hwmon_path("hwmon0", "temp1_input")
        amd_temp = self.tree.hwmon_path("hwmon1", "temp1_input")
        mem_temp = self.tree.hwmon_path("hwmon2", "temp1_input")

        outputs: list[list[str]] = []

        # Tick 0: initial read (fresh for everything)
        outputs.append(self._run_sample(True))
        self.assertEqual(len(outputs[0]), 9)
        self.assertEqual(outputs[0][5], "61000 58000 52000 44000 41000")
        self.assertEqual(outputs[0][7], "amd 19")
        self.assertEqual(outputs[0][8], "2 3200 3200 2900 6800")

        # Tick 1: mutate BOTH fast sensors and dell_smm sensors on disk.
        # Fast sensors MUST reflect new values immediately; dell_smm MUST stay cached!
        _put(self.tree.k10 / "temp1_input", 72000)
        _put(self.tree.amd / "temp1_input", 64000)
        _put(self.tree.mem / "temp1_input", 47000)
        _put(self.tree.dell / "temp1_input", 88000)
        _put(self.tree.dell / "temp4_input", 48000)
        _put(self.tree.dell / "fan1_input", 5100)
        _put(self.tree.dell / "fan2_input", 4900)
        outputs.append(self._run_sample(True))
        self.assertEqual(outputs[1][5], "72000 72000 64000 47000 41000")
        self.assertEqual(outputs[1][8], "2 3200 3200 2900 6800")

        # Tick 2: fast CPU drops below cached dell_smm temp1 (61000) -> hot preserves cached 61000!
        _put(self.tree.k10 / "temp1_input", 55000)
        _put(self.tree.amd / "temp1_input", 51000)
        outputs.append(self._run_sample(True))
        self.assertEqual(outputs[2][5], "61000 55000 51000 47000 41000")
        self.assertEqual(outputs[2][8], "2 3200 3200 2900 6800")

        # Tick 3 (3 % 3 == 0): dell_smm MUST refresh and pick up new values!
        _put(self.tree.k10 / "temp1_input", 60000)
        _put(self.tree.amd / "temp1_input", 59000)
        _put(self.tree.dell / "temp1_input", 67000)
        _put(self.tree.dell / "temp4_input", 45000)
        _put(self.tree.dell / "fan1_input", 4400)
        _put(self.tree.dell / "fan2_input", 4100)
        outputs.append(self._run_sample(True))
        self.assertEqual(outputs[3][5], "67000 60000 59000 47000 45000")
        self.assertEqual(outputs[3][8], "2 4400 4400 4100 6800")

        # Tick 4: dell_smm mutates again, stays cached at tick 3 readings; fast refreshes.
        _put(self.tree.k10 / "temp1_input", 63000)
        _put(self.tree.amd / "temp1_input", 61000)
        _put(self.tree.dell / "temp1_input", 79000)
        _put(self.tree.dell / "temp4_input", 50000)
        _put(self.tree.dell / "fan1_input", 6000)
        _put(self.tree.dell / "fan2_input", 5800)
        outputs.append(self._run_sample(True))
        self.assertEqual(outputs[4][5], "67000 63000 61000 47000 45000")
        self.assertEqual(outputs[4][8], "2 4400 4400 4100 6800")

        # Tick 5: still cached for dell_smm; fast refreshes.
        _put(self.tree.k10 / "temp1_input", 65000)
        _put(self.tree.amd / "temp1_input", 62000)
        outputs.append(self._run_sample(True))
        self.assertEqual(outputs[5][5], "67000 65000 62000 47000 45000")
        self.assertEqual(outputs[5][8], "2 4400 4400 4100 6800")

        # Verify exact read counts across all 6 ticks:
        # dell_smm temp*_input and fan*_input read ONLY on ticks 0 and 3 (2 reads each, 0 on off-ticks).
        for path in dell_temps + dell_fans:
            self.assertEqual(self.reads[path], 2, msg=f"expected 2 reads for {path}, got {self.reads[path]}")
            per_tick = [c[path] for c in self.tick_reads]
            self.assertEqual(per_tick, [1, 0, 0, 1, 0, 0], msg=f"unexpected read schedule for {path}: {per_tick}")

        # Fast sensors read fresh on ALL 6 ticks.
        for path in (k10_temp, amd_temp, mem_temp):
            self.assertEqual(self.reads[path], 6, msg=f"expected 6 reads for {path}, got {self.reads[path]}")
            per_tick = [c[path] for c in self.tick_reads]
            self.assertEqual(per_tick, [1, 1, 1, 1, 1, 1], msg=f"unexpected read schedule for {path}: {per_tick}")

        # Static metadata (name, *_label, fan*_max) read ONLY ONCE (tick 0) across all 6 ticks!
        for path in hwmon_names + dell_labels + dell_fmax:
            self.assertEqual(self.reads[path], 1, msg=f"expected 1 cached metadata read for {path}, got {self.reads[path]}")
            per_tick = [c[path] for c in self.tick_reads]
            self.assertEqual(per_tick, [1, 0, 0, 0, 0, 0], msg=f"metadata re-read on later tick for {path}: {per_tick}")

    def test_core_to_full_switch_reads_fans_immediately_then_throttles_every_third_full(self):
        dell_temp1 = self.tree.hwmon_path("hwmon3", "temp1_input")
        dell_fan1 = self.tree.hwmon_path("hwmon3", "fan1_input")
        dell_fan2 = self.tree.hwmon_path("hwmon3", "fan2_input")
        dell_fan1_label = self.tree.hwmon_path("hwmon3", "fan1_label")
        dell_fan1_max = self.tree.hwmon_path("hwmon3", "fan1_max")

        # Tick 0 (core): reads dell_smm temps fresh, does NOT touch fan files.
        t0 = self._run_sample(False)
        self.assertEqual(len(t0), 7)
        self.assertEqual(t0[5], "61000 58000 52000 44000 41000")
        self.assertEqual(self.reads[dell_fan1], 0)
        self.assertEqual(self.reads[dell_fan1_label], 0)
        self.assertEqual(self.reads[dell_fan1_max], 0)

        # Tick 1 (core): dell_smm temps cached, still 0 fan reads.
        t1 = self._run_sample(False)
        self.assertEqual(len(t1), 7)
        self.assertEqual(self.reads[dell_temp1], 1)
        self.assertEqual(self.reads[dell_fan1], 0)

        # Tick 2 (first full sample!): MUST read dell_smm fans immediately (never 0s!).
        t2 = self._run_sample(True)
        self.assertEqual(len(t2), 9)
        self.assertEqual(t2[8], "2 3200 3200 2900 6800")
        self.assertEqual(self.reads[dell_fan1], 1)
        self.assertEqual(self.reads[dell_fan2], 1)
        self.assertEqual(self.reads[dell_temp1], 1)

        # Tick 3 (2nd full sample): fans cached; temps refresh (temp_tick == 3).
        _put(self.tree.dell / "fan1_input", 4500)
        _put(self.tree.dell / "temp4_input", 46000)
        t3 = self._run_sample(True)
        self.assertEqual(t3[5], "61000 58000 52000 44000 46000")
        self.assertEqual(t3[8], "2 3200 3200 2900 6800")
        self.assertEqual(self.reads[dell_temp1], 2)
        self.assertEqual(self.reads[dell_fan1], 1)

        # Tick 4 (3rd full sample): both cached.
        t4 = self._run_sample(True)
        self.assertEqual(t4[8], "2 3200 3200 2900 6800")
        self.assertEqual(self.reads[dell_fan1], 1)

        # Tick 5 (4th full sample = 3 full ticks after tick 2): fans MUST refresh!
        t5 = self._run_sample(True)
        self.assertEqual(t5[8], "2 4500 4500 2900 6800")
        self.assertEqual(self.reads[dell_fan1], 2)
        self.assertEqual(self.reads[dell_fan1_label], 1)
        self.assertEqual(self.reads[dell_fan1_max], 1)

        # Tick 6 (back to core) -> Tick 7 (re-enter full): re-entering full refreshes fans immediately
        # rather than showing stale values from before core mode!
        _put(self.tree.dell / "fan1_input", 5200)
        self._run_sample(False)
        t7 = self._run_sample(True)
        self.assertEqual(t7[8], "2 5200 5200 2900 6800")
        self.assertEqual(self.reads[dell_fan1], 3)

    def test_hotplug_hwmon_dir_and_sensor_and_symlink_changes_invalidate_cache(self):
        dell_temp4 = self.tree.hwmon_path("hwmon3", "temp4_input")
        dell_fan1 = self.tree.hwmon_path("hwmon3", "fan1_input")

        # Tick 0: prime cache
        t0 = self._run_sample(True)
        self.assertEqual(t0[5], "61000 58000 52000 44000 41000")
        self.assertEqual(t0[8], "2 3200 3200 2900 6800")
        self.assertEqual(self.reads[dell_temp4], 1)
        self.assertEqual(self.reads[dell_fan1], 1)

        # 1) Hotplug a new hwmon directory (hwmon4 nvme) BEFORE tick 1 (normally a cached tick!)
        self.tree._add_hwmon("hwmon4", "pci_nvme", "nvme", temps=[(1, "Composite", 75000)])
        _put(self.tree.dell / "temp4_input", 43000)
        _put(self.tree.dell / "fan1_input", 3800)
        t1 = self._run_sample(True)
        self.assertEqual(t1[5], "75000 58000 52000 44000 43000")
        self.assertEqual(t1[8], "2 3800 3800 2900 6800")
        self.assertEqual(self.reads[dell_temp4], 2)
        self.assertEqual(self.reads[dell_fan1], 2)

        # Next tick with unchanged topology returns to caching dell_smm.
        _put(self.tree.dell / "temp4_input", 49000)
        _put(self.tree.dell / "fan1_input", 4900)
        t2 = self._run_sample(True)
        self.assertEqual(t2[5], "75000 58000 52000 44000 43000")
        self.assertEqual(t2[8], "2 3800 3800 2900 6800")
        self.assertEqual(self.reads[dell_temp4], 2)
        self.assertEqual(self.reads[dell_fan1], 2)

        # 2) Add a new sensor file inside dell_smm -> invalidates cache immediately!
        _put(self.tree.dell / "temp6_input", 77000)
        _put(self.tree.dell / "temp6_label", "Other")
        t3 = self._run_sample(True)
        self.assertEqual(t3[5], "77000 58000 52000 44000 49000")
        self.assertEqual(t3[8], "2 4900 4900 2900 6800")
        self.assertEqual(self.reads[dell_temp4], 3)
        self.assertEqual(self.reads[dell_fan1], 3)

        # 3) Remove hwmon4 -> invalidates cache immediately!
        (self.tree.hwmon_root / "hwmon4").unlink()
        _put(self.tree.dell / "temp4_input", 40000)
        _put(self.tree.dell / "temp6_input", 50000)
        _put(self.tree.dell / "fan1_input", 3100)
        t4 = self._run_sample(True)
        self.assertEqual(t4[5], "61000 58000 52000 44000 40000")
        self.assertEqual(t4[8], "2 3100 3100 2900 6800")
        self.assertEqual(self.reads[dell_temp4], 4)
        self.assertEqual(self.reads[dell_fan1], 4)

        # 4) Repoint hwmon3 symlink to a reloaded dell_smm device directory -> invalidates cache!
        self.tree._add_hwmon(
            "hwmon3",
            "platform_dell_reloaded",
            "dell_smm",
            temps=[(1, "Other", 55000), (4, "Ambient", 39000)],
            fans=[(1, "Processor Fan", 2700, 7000)],
        )
        t5 = self._run_sample(True)
        self.assertEqual(t5[5], "58000 58000 52000 44000 39000")
        self.assertEqual(t5[8], "1 2700 2700 0 7000")
        self.assertEqual(self.reads[dell_temp4], 5)
        self.assertEqual(self.reads[dell_fan1], 5)

    def test_zero_rpm_dell_fan_stays_cached_and_fast_fans_stay_fresh(self):
        # Add a fast fan on amdgpu hwmon1, and set dell_smm fans to 0 RPM (idle laptop).
        _put(self.tree.amd / "fan1_input", 1500)
        _put(self.tree.amd / "fan1_label", "GPU Fan")
        _put(self.tree.amd / "fan1_max", 3000)
        _put(self.tree.dell / "fan1_input", 0)
        _put(self.tree.dell / "fan2_input", 0)

        dell_fan1 = self.tree.hwmon_path("hwmon3", "fan1_input")
        amd_fan1 = self.tree.hwmon_path("hwmon1", "fan1_input")

        t0 = self._run_sample(True)
        # 3 fans total: amd fan1 (1500, GPU) + dell fan1 (0, CPU) + dell fan2 (0, GPU overwrites gf -> 0)
        # Verify both read on tick 0.
        self.assertEqual(t0[8].split()[0], "3")
        self.assertEqual(t0[8].split()[1], "1500")
        self.assertEqual(self.reads[dell_fan1], 1)
        self.assertEqual(self.reads[amd_fan1], 1)

        # Tick 1: fast amdgpu fan changes to 2100; dell_smm 0 RPM must NOT re-read!
        _put(self.tree.amd / "fan1_input", 2100)
        _put(self.tree.dell / "fan1_input", 3333)
        t1 = self._run_sample(True)
        self.assertEqual(t1[8].split()[1], "2100")
        self.assertEqual(t1[8].split()[2], "0")
        self.assertEqual(self.reads[dell_fan1], 1)
        self.assertEqual(self.reads[amd_fan1], 2)

        # Tick 2: fast amdgpu fan changes to 2400; dell_smm still cached at 0.
        _put(self.tree.amd / "fan1_input", 2400)
        t2 = self._run_sample(True)
        self.assertEqual(t2[8].split()[1], "2400")
        self.assertEqual(self.reads[dell_fan1], 1)
        self.assertEqual(self.reads[amd_fan1], 3)

        # Tick 3: dell_smm refreshes to 3333!
        t3 = self._run_sample(True)
        self.assertEqual(t3[8].split()[1], "3333")
        self.assertEqual(t3[8].split()[2], "3333")
        self.assertEqual(self.reads[dell_fan1], 2)
        self.assertEqual(self.reads[amd_fan1], 4)

    def test_temps_populates_seen_and_preserves_dell_board_gpu_fallback(self):
        # Simulate NVIDIA card awake in core mode (nv_deg == 0 -> uses dell_smm GPU board sensor)
        # and verify `seen` dict receives cached dell_smm readings on cached ticks.
        seen0: dict[str, int] = {}
        out0 = self.mod.temps(seen0, "nv", "", False, 0)
        self.assertEqual(out0, "61000 58000 53000 44000 41000")
        dell_gpu_path = self.tree.hwmon_path("hwmon3", "temp5_input")
        self.assertEqual(seen0[dell_gpu_path], 53000)

        # Tick 1 (cached dell_smm): seen1 still gets cached dell_smm GPU reading; asleep still returns 0.
        _put(self.tree.dell / "temp5_input", 77000)
        seen1: dict[str, int] = {}
        out1 = self.mod.temps(seen1, "nv", "", False, 0)
        self.assertEqual(out1, "61000 58000 53000 44000 41000")
        self.assertEqual(seen1[dell_gpu_path], 53000)

        seen2: dict[str, int] = {}
        out2 = self.mod.temps(seen2, "nv", "", True, 0)
        self.assertEqual(out2, "61000 58000 0 44000 41000")

        # Tick 3 (refresh): picks up 77000!
        seen3: dict[str, int] = {}
        out3 = self.mod.temps(seen3, "nv", "", False, 0)
        self.assertEqual(out3, "77000 58000 77000 44000 41000")
        self.assertEqual(seen3[dell_gpu_path], 77000)

    def test_missing_hwmon_root_returns_zero_lines(self):
        self.mod.HWMON_ROOT = str(pathlib.Path(self.tmp.name) / "nonexistent-hwmon")
        self.assertEqual(self.mod.temps({}, "none", "", False, 0), "0 0 0 0 0")
        self.assertEqual(self.mod.fans(), "0 0 0 0 0")


class TestVitalsCliContract(unittest.TestCase):
    """Real subprocess checks for `once core`, `once full`, and streaming stdin/stdout."""

    def test_once_core_and_once_full_format(self):
        core = subprocess.run(
            [sys.executable, "-I", "-B", str(VITALS_IO), "once", "core"],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(core.returncode, 0, msg=core.stderr)
        self.assertEqual(core.stderr, "")
        core_lines = core.stdout.rstrip("\n").split("\n")
        self.assertEqual(len(core_lines), 7, msg=core_lines)
        self.assertEqual(len(core_lines[5].split()), 5, msg=core_lines[5])
        self.assertTrue(all(x.isdigit() for x in core_lines[5].split()), msg=core_lines[5])

        full = subprocess.run(
            [sys.executable, "-I", "-B", str(VITALS_IO), "once", "full"],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(full.returncode, 0, msg=full.stderr)
        self.assertEqual(full.stderr, "")
        full_lines = full.stdout.rstrip("\n").split("\n")
        self.assertEqual(len(full_lines), 9, msg=full_lines)
        self.assertEqual(len(full_lines[5].split()), 5, msg=full_lines[5])
        self.assertTrue(all(x.isdigit() for x in full_lines[5].split()), msg=full_lines[5])
        self.assertEqual(len(full_lines[8].split()), 5, msg=full_lines[8])
        self.assertTrue(all(x.isdigit() for x in full_lines[8].split()), msg=full_lines[8])

    def test_streaming_core_then_full_emits_valid_blocks(self):
        proc = subprocess.Popen(
            [sys.executable, "-I", "-B", str(VITALS_IO)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        blocks: list[list[str]] = []
        try:
            for cmd in ("core 60000", "core 60000", "full 60000", "full 60000"):
                proc.stdin.write(cmd + "\n")
                proc.stdin.flush()
                block: list[str] = []
                for line in proc.stdout:
                    if line == ".\n":
                        break
                    block.append(line.rstrip("\n"))
                blocks.append(block)
            proc.stdin.close()
            rc = proc.wait(timeout=15)
            err = proc.stderr.read()
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
            proc.stdout.close()
            proc.stderr.close()

        self.assertEqual(rc, 0, msg=err)
        self.assertEqual(err, "")
        self.assertEqual([len(b) for b in blocks], [7, 7, 9, 9])
        for b in blocks:
            self.assertEqual(len(b[5].split()), 5)
            self.assertTrue(all(x.isdigit() for x in b[5].split()))
        for b in blocks[2:]:
            self.assertEqual(len(b[8].split()), 5)
            self.assertTrue(all(x.isdigit() for x in b[8].split()))


if __name__ == "__main__":
    unittest.main()
