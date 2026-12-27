# settings-hub-1211 fence world: a fake org.freedesktop.UPower with one laptop battery, on the PRIVATE bus only.
# usage: fake_upower.py unix:path=/run/fx/... <percent> <state 1=charging 2=discharging 4=full> <seconds>
import sys, dbus, dbus.service, dbus.mainloop.glib
from gi.repository import GLib
addr, pct, st, secs = sys.argv[1], float(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
assert addr.startswith("unix:path=/run/fx/"), "private bus only"
dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.bus.BusConnection(addr); bus.request_name("org.freedesktop.UPower")
P = "org.freedesktop.DBus.Properties"; U = "org.freedesktop.UPower"; D = U + ".Device"
dev = dbus.Dictionary({"Type": dbus.UInt32(2), "PowerSupply": True, "Online": st != 2, "IsPresent": True, "Percentage": dbus.Double(pct), "State": dbus.UInt32(st),
  "Energy": dbus.Double(0.96 * pct), "EnergyFull": dbus.Double(96.0), "EnergyFullDesign": dbus.Double(99.9), "EnergyRate": dbus.Double(0.0 if st == 4 else 14.2),
  "TimeToEmpty": dbus.Int64(secs if st == 2 else 0), "TimeToFull": dbus.Int64(secs if st == 1 else 0), "Capacity": dbus.Double(96.1), "Voltage": dbus.Double(15.4),
  "IconName": "battery-symbolic", "Model": "DELL FENCE", "Vendor": "DELL", "Serial": "0", "NativePath": "BAT0", "IsRechargeable": True, "HasHistory": True, "HasStatistics": False,
  "Technology": dbus.UInt32(1), "WarningLevel": dbus.UInt32(1), "BatteryLevel": dbus.UInt32(1)}, signature="sv")
class O(dbus.service.Object):
    def __init__(s, path, props): super().__init__(bus, path); s.p = props
    @dbus.service.method(P, in_signature="s", out_signature="a{sv}")
    def GetAll(s, i): return s.p
    @dbus.service.method(P, in_signature="ss", out_signature="v")
    def Get(s, i, n): return s.p[n]
    # power-day-1212: a made-up but believable history, newest first, ending at the percent/state this was started with.
    # Hours ago: 0-T on battery down to now; then full; a charge from a low dip (under 15 %); a long run-down; a night asleep
    # (no readings: one "unknown" marker); and the same again before that.
    @dbus.service.method(D, in_signature="suu", out_signature="a(udu)")
    def GetHistory(s, kind, span, res):
        import time
        now = int(time.time()); span = int(span) or 86400; step = max(60, span // max(1, int(res)))
        t_run = max(0.3, (100.0 - pct) / 14.0) if st == 2 else 0.0
        def at(h):
            h = h % 31.0 if h > t_run + 30 else h
            if st == 2 and h < t_run: return (pct + 14.0 * h, 2)
            h -= t_run
            if h < 2.4: return (100.0, 4)
            if h < 4.4: return (100.0 - 44.0 * (h - 2.4), 1)            # charging, seen backwards: 100 -> 12
            if h < 10.5: return (min(98.0, 12.0 + 14.1 * (h - 4.4)), 2)   # the run-down that ended at 12 %
            if h < 17.5: return (0.0, 0)                                  # asleep
            if h < 20.0: return (98.0, 4)
            if h < 21.5: return (98.0 - 38.0 * (h - 20.0), 1)
            return (min(96.0, 41.0 + 9.0 * (h - 21.5)), 2)
        out, k = [], 0
        while k * step <= span:
            v, state = at(k * step / 3600.0)
            if not (state == 0 and out and out[-1][2] == 0):
                out.append((dbus.UInt32(now - k * step), dbus.Double(round(v, 1)), dbus.UInt32(state)))
            k += 1
        return dbus.Array(out, signature="(udu)")
    @dbus.service.method(U, out_signature="ao")
    def EnumerateDevices(s): return dbus.Array([dbus.ObjectPath("/org/freedesktop/UPower/devices/battery_BAT0")], signature="o")
    @dbus.service.method(U, out_signature="o")
    def GetDisplayDevice(s): return dbus.ObjectPath("/org/freedesktop/UPower/devices/DisplayDevice")
a = O("/org/freedesktop/UPower", dbus.Dictionary({"OnBattery": st == 2, "LidIsClosed": False, "LidIsPresent": True, "DaemonVersion": "1.90"}, signature="sv"))
b = O("/org/freedesktop/UPower/devices/DisplayDevice", dev); c = O("/org/freedesktop/UPower/devices/battery_BAT0", dev)
print("fake upower up", flush=True); GLib.MainLoop().run()
