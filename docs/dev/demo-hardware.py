#!/usr/bin/env python3
"""The demo computer Hardware reads in the pictures and the film: every name and number is invented. Same shape as quickshell/hardware-io.py."""
import json, random, sys, time
T = time.time()
def walk(t, per, seed):
    def at(i): return random.Random(i * 7919 + seed).uniform(-1, 1)
    i, f = int(t // per), t % per / per; f = f * f * (3 - 2 * f); return at(i) * (1 - f) + at(i + 1) * f
def w(base, amp, per, ph=0.0):
    """A reading that wanders round `base` and never repeats itself."""
    s = int(per * 100 + ph * 1000); return base + amp * (.75 * walk(T, per * .6, s) + .35 * walk(T, per * .21, s + 1) + .12 * walk(T, 2.3, s + 2))
GB = 1024 ** 3
def snap():
    load = max(4, w(29, 24, 23)); heat = w(56, 5, 31, 1); gu = max(2, w(24, 20, 19, 2)); up = int(T - time.mktime(time.localtime()[:3] + (7, 12, 0, 0, 0, -1)))
    used = int(w(9.1, .25, 41) * GB); total = 32 * GB
    temps = sorted([("k10temp/Tctl", heat), ("spd5118/temp1_input", 41.5), ("spd5118/temp1_input", 40.8), ("nvidia/GPU", w(47, 2, 37, 2)), ("nvme/Composite", w(36, .8, 50)),
                    ("nvme/Sensor 1", 35.9), ("acpitz/temp1_input", heat - 6), ("system/CPU", heat - 2), ("system/GPU", w(48, 2, 37)), ("system/Ambient", 33.0)], key=lambda x: -x[1])
    temps = [{"name": n, "c": round(c, 1)} for n, c in temps]
    fans = [{"name": "system/Processor Fan", "rpm": int(w(1840, 120, 29)), "min": 0, "max": 4800}, {"name": "system/Video Fan", "rpm": int(w(1520, 90, 33)), "min": 0, "max": 4600}]
    cores = [{"cpu": "cpu%d" % i, "i": i, "mhz": int(min(5080, w(4300, 700, 11 + i, i * 1.3)))} for i in range(16)]; f = [c["mhz"] for c in cores]
    n0 = int(T * 2.1e6) % 10 ** 12
    return {"ok": True, "temps": temps, "hot": temps[0], "fans": fans, "loud": fans[0], "pwm": [{"name": "system/pwm1", "value": 118, "writable": True}], "has_pwm": True,
      "mem": {"total": total, "used": used, "available": total - used, "cached": int(6.2 * GB), "buffers": int(.2 * GB), "shmem": int(.3 * GB), "pct": round(used / total * 100, 1),
              "swap": {"total": 8 * GB, "used": 0, "free": 8 * GB, "pct": 0.0, "devices": [{"name": "/dev/zram0", "type": "partition", "total": 8 * GB, "used": 0, "prio": 100, "kind": "zram", "comp": "zstd"}]}},
      "cpu": {"load": [round(w(4.4, .8, 40), 2), 3.86, 3.12], "n": 16, "pct": round(load, 1), "cores": cores, "freq": {"min": min(f), "avg": sum(f) // 16, "max": max(f)},
              "base_mhz": 3200, "hw_max_mhz": 5100, "hw_min_mhz": 400, "governor": "powersave", "governors": ["performance", "powersave"], "epp": "balance_performance", "driver": "amd-pstate-epp"},
      "batt": {"present": True, "pct": 92, "status": "Discharging", "name": "BAT0", "manufacturer": "Demo", "model": "Demo Cell 80", "technology": "Li-ion", "cycle_count": 24, "full_wh": 79.2, "design_wh": 80.0,
               "now_wh": 72.9, "health_pct": 99.0, "power_w": round(w(18.4, 2.2, 21), 1), "voltage_v": 15.6, "time_min": 236, "time_kind": "empty", "ac": False},
      "boost": True, "power": {"active": "balanced", "modes": ["performance", "balanced", "power-saver"], "via": "power-profiles-daemon", "backed": True, "platform": "balanced", "platform_choices": ["quiet", "balanced", "performance"]},
      "profile": "balanced", "gpu": gpu(gu), "gpus": [gpu(gu)],
      "net": [{"name": "wlan0", "kind": "wifi", "state": "up", "mac": "02:00:00:00:00:01", "mtu": 1500, "speed_mbps": None, "rx_bytes": 48 * GB + n0, "tx_bytes": 6 * GB + n0 // 9, "rx_rate": int(w(2.6e6, 1.4e6, 13)), "tx_rate": int(w(3.1e5, 1.2e5, 17)),
               "addrs": ["192.0.2.24/24"], "wifi": {"connected": True, "ssid": "Harbor Wi-Fi", "signal_dbm": int(w(-44, 2.4, 27)), "freq_mhz": 5180, "tx_mbit": 1201, "rx_mbit": 1201}}],
      "machine": {"vendor": "Demo", "product": "Demo Laptop 16", "board": "Demo Board", "bios": "1.0.0", "host": "nyxus"}, "host": "nyxus",
      "uptime": {"s": up, "text": "%dh %02dm" % (up // 3600, up % 3600 // 60)}, "caps": {"fans": True, "temps": True, "pwm": True, "boost": True, "power": True}, "rgb_binary": True}
def gpu(u): return {"detected": True, "card": "card0", "slot": "0000:01:00.0", "driver": "nvidia", "vendor_id": "0x10de", "device_id": "0x0000", "name": "Demo Graphics 8 GB", "runtime": "active", "dstate": "D0",
      "link": "16.0 GT/s ×8", "sleeping": False, "vendor": "nvidia", "driver_version": "610.43", "vbios": "1.0", "temp": round(w(49, 2, 37), 1), "power_draw": round(w(6.4, 1.6, 19, 2), 1), "mem_used": round(w(1650, 40, 33)), "mem_total": 8192.0,
      "util": round(u), "sclk_mhz": int(w(1480, 420, 19, 2)), "mclk_mhz": 2000.0, "pstate": None}
def inv():
    c = lambda t, i: {"total": t, "instances": i}
    return {"ok": True, "firmware": {"vendor": "Demo", "product": "Demo Laptop 16", "family": "Demo", "serial_present": False, "board_vendor": "Demo", "board": "Demo Board", "bios_vendor": "Demo", "bios_version": "1.0.0", "bios_date": "12/01/2026",
              "chassis": "Laptop", "boot_mode": "UEFI", "secure_boot": True, "tpm": {"present": True, "version": "2"}, "kernel": "7.3.10-arch1-1", "arch": "x86_64", "host": "nyxus"},
      "cpu": {"model": "Demo CPU 8-Core", "vendor": "Demo", "arch": "x86_64", "family": "26", "microcode": "0x1", "sockets": 1, "cores": 8, "threads": 16, "threads_per_core": 2, "virt": "AMD-V",
              "cache": {"L1d": c(262144, 8), "L1i": c(262144, 8), "L2": c(8388608, 8), "L3": c(33554432, 1)}, "features": [{"flag": x, "label": y, "on": True} for x, y in (("avx2", "AVX2"), ("aes", "AES"), ("sha_ni", "SHA"), ("svm", "Virtualisation"))]},
      "gpu_caps": {"gl_renderer": "Demo Graphics 8 GB", "gl_version": "4.6", "session": "wayland", "vulkan": [{"api": "1.4", "type": "DISCRETE_GPU", "name": "Demo Graphics 8 GB", "driver": "NVIDIA"}], "vaapi_driver": "Demo", "vaapi_profiles": 16, "session_vendor": "nvidia"},
      "storage": {"disks": [{"name": "nvme0n1", "model": "Demo SSD 1 TB", "size": 1000204886016, "tran": "nvme", "rotational": False, "temp": round(w(36, .8, 50), 1), "smart": {"available": True, "healthy": True, "power_on_hours": 612, "power_cycles": 148, "wear_pct": 1, "spare_pct": 100}}],
              "mounts": [{"src": "/dev/nvme0n1p2", "fstype": "btrfs", "size": 999130399744, "used": 236 * 10 ** 9, "avail": 763130399744, "pct": 23.6, "target": "/", "disks": ["nvme0n1"]},
                         {"src": "/dev/nvme0n1p1", "fstype": "vfat", "size": 1072693248, "used": 94371840, "avail": 978321408, "pct": 8.8, "target": "/boot", "disks": ["nvme0n1"]}]},
      "pci": [{"slot": "01:00.0", "cls": "VGA compatible controller", "vendor": "Demo", "device": "Demo Graphics 8 GB"}], "usb": [{"product": "Demo Keyboard", "manufacturer": "Demo", "speed_mbps": 12}, {"product": "Demo Webcam", "manufacturer": "Demo", "speed_mbps": 480}],
      "displays": [{"name": "eDP-1", "desc": "Demo Display 16", "width": 3840, "height": 2160, "refresh": 120.0, "scale": 2.0, "focused": True}], "inputs": ["Demo Keyboard", "Demo Touchpad"],
      "kernel": {"os": "Nyxus Suxyn", "os_id": "nyxus", "running": "7.3.10-arch1-1", "module_tree": True, "other_kernels": [], "pending": "", "tainted": 0, "taint": [], "cmdline": ""}, "printer": "Studio Printer"}
def D(cat, name, kind, bus, driver, *props): return {"cat": cat, "name": name, "vendor": "Demo", "bus": bus, "addr": props[0][1] if props and props[0][0] == "@" else "", "ids": "", "driver": driver, "module": driver.replace("-", "_"), "path": "", "problem": "", "kind": kind,
      "props": [[a, b] for a, b in props if a != "@"] or [["Device", name], ["Driver", driver or "none needed"]]}
def devices():
    d = [D("cpu", "Demo CPU 8-Core", "Processor", "CPU", "amd-pstate-epp", ("Model", "Demo CPU 8-Core"), ("Cores / threads", "8 / 16")),
      D("display", "Demo Graphics 8 GB", "VGA compatible controller", "PCI", "nvidia", ("@", "0000:01:00.0"), ("Device", "Demo Graphics 8 GB"), ("Vendor", "Demo")),
      D("monitor", "Demo Display 16", "Built-in panel", "DRM", "nvidia", ("Connector", "eDP-1"), ("Native mode", "3840×2160"), ("Model", "Demo Display 16")),
      D("audio", "Demo Sound", "Audio device", "PCI", "snd_hda_intel"), D("net", "Demo Wi-Fi 6E", "Network controller", "PCI", "mt7921e"), D("storage", "Demo SSD 1 TB", "Non-Volatile memory controller", "PCI", "nvme"),
      D("usb", "Demo USB 3.2 controller", "USB controller", "PCI", "xhci_hcd"), D("usb", "Demo USB4 controller", "USB controller", "PCI", "xhci_hcd"), D("input", "Demo Keyboard", "Keyboard", "I2C", "hid-generic"), D("input", "Demo Touchpad", "Touchpad", "I2C", "hid-multitouch"),
      D("camera", "Demo Webcam", "Video", "USB", "uvcvideo"), D("bluetooth", "Demo Bluetooth 5.4", "Wireless", "USB", "btusb"), D("power", "Demo Cell 80", "Battery", "ACPI", "battery"), D("power", "Demo Charger", "Mains", "ACPI", "ac"),
      D("memory", "DDR5 16 GB", "Memory module", "SMBIOS", "", ("Slot", "DIMM A"), ("Size", "16 GB")), D("memory", "DDR5 16 GB", "Memory module", "SMBIOS", "", ("Slot", "DIMM B"), ("Size", "16 GB")),
      D("sensors", "k10temp", "Sensor chip", "hwmon", "k10temp"), D("sensors", "nvme", "Sensor chip", "hwmon", "nvme"), D("sensors", "spd5118", "Sensor chip", "hwmon", "spd5118"),
      D("firmware", "UEFI firmware 1.0.0", "Firmware", "Firmware", ""), D("firmware", "TPM 2.0", "Security chip", "TPM", "tpm_crb"), D("system", "Host bridge", "Host bridge", "PCI", ""), D("system", "Real-time clock", "Clock", "Platform", "rtc_cmos")]
    m = lambda n: {"locator": "DIMM " + n, "bank": "BANK 0", "size": 16 * GB, "type": "DDR5", "type_detail": "Synchronous", "speed": "5600 MT/s", "configured_speed": "5600 MT/s", "manufacturer": "Demo", "part": "DEMO-16G", "form_factor": "SODIMM", "rank": "1", "data_width": "64 bits"}
    return {"ok": True, "devices": d, "memory": {"modules": [m("A"), m("B")], "max_capacity": 96 * GB, "slots": 2, "ecc": "None", "location": "System Board"}, "problems": 0}
def drivers():
    n = ("nvidia", "nvme", "mt7921e", "btusb", "xhci_hcd", "snd_hda_intel", "uvcvideo", "hid_multitouch", "k10temp", "btrfs")
    return {"ok": True, "kernel": inv()["kernel"], "modules": [{"name": x, "size": 4096 * (9 + i * 7), "refs": 1, "used_by": [], "state": "Live", "version": "", "taint": "", "drivers": [x], "devices": [], "params": 0} for i, x in enumerate(n)], "builtin": [], "total_size": 61698048}
def sensors():
    t = snap()["temps"]; ch = {}
    for x in t: a, b = x["name"].split("/"); ch.setdefault(a, []).append((b, x["c"]))
    return {"ok": True, "t": T, "chips": [{"chip": k, "node": "hwmon%d" % i, "driver": k, "channels": [{"id": "temp%d" % (j + 1), "kind": "temp", "unit": "°C", "label": b, "value": v, "min": None, "max": 95.0, "crit": 100.0, "lcrit": None, "lowest": None, "highest": None, "alarm": False}
            for j, (b, v) in enumerate(l)]} for i, (k, l) in enumerate(ch.items())], "zones": [], "cooling": [], "ec": None}
def caps(): return {"machine": {"vendor": "Demo", "product": "Demo Laptop 16", "board": "Demo Board", "bios": "1.0.0"}, "tools": {"pkexec": True, "adminHelper": True}, "backlight": [{"name": "demo_bl", "value": 400, "max": 1000, "writable": True, "root_writable": True, "provider": "demo_bl"}],
      "thermal": {"fans": [{"name": f["name"].replace("/", ":"), "rpm": f["rpm"]} for f in snap()["fans"]], "temps": [{"name": t["name"].replace("/", ":"), "c": t["c"]} for t in snap()["temps"]], "pwm": [{"name": "system:pwm1", "writable": True}], "pwm_writable": ["system:pwm1"], "hottest": snap()["hot"]["c"], "fan_mode": "auto",
                  "fan_manual_unknown": False, "fan_rpm_now": snap()["loud"]["rpm"], "fan_modes": [{"value": "auto", "duty": None, "rpm": None}], "fan_steps_probed": False, "fan_min_duty": 128},
      "leds": {"keyboard": []}, "fn_lock": {"present": False}, "battery": [{"name": "BAT0", "capacity": 92, "status": "Discharging", "end_threshold": 80, "end_writable": True}],
      "cpufreq": {"epp": "balance_performance", "governor": "powersave", "epp_available": ["default", "performance", "balance_performance", "balance_power", "power"], "governor_available": ["performance", "powersave"], "driver": "amd-pstate-epp", "policies": 16, "writable": True, "user_writable": False},
      "platform_profile": {"current": "balanced", "choices": ["quiet", "balanced", "performance"], "writable": True, "user_writable": True}, "vendor": {"modules": ["nvidia"]}, "providers": {"hwmon": ["fan readings"], "acpi": ["power profile"], "cpufreq": ["cpu scaling"]}}
def procs(): return {"ok": True, "n": 0, "procs": []}
c = sys.argv[1] if len(sys.argv) > 1 else "snapshot"
T_ = {"snapshot": snap, "inventory": inv, "devices": devices, "drivers": drivers, "sensors": sensors, "--json": caps}
if c in T_: print(json.dumps(T_[c](), ensure_ascii=False))
elif c == "procs": print(json.dumps(procs()))
elif c == "profiles": print(json.dumps({"ok": True, "error": "", "profiles": [{"name": "Balanced", "governor": "powersave", "boost": True, "fan_pwm_pct": 50, "fan_mode": "auto", "description": "Everyday"}], "path": ""}))
elif c == "rgb": print(json.dumps({"ok": True, "backed": True, "binary": True, "devices": [{"id": 0, "name": "Demo Keyboard"}], "n": 1, "names": ["Ice", "Red", "White"], "colors": {"Ice": "#CFE8FF", "Red": "#C81E3A", "White": "#FFFFFF"}}))
else: print(json.dumps({"ok": False, "error": "not in the film"}))
