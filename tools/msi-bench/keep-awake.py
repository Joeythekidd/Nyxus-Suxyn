#!/usr/bin/env python3
"""keep-awake.py [HOURS] - hold the ordinary desktop "keep awake" request (what a video player does) for a while.

hypridle then does not dim, lock or switch the screen off. Ends by itself; stopping this program ends it at once.
It does not touch the shell's own five-minute rest: measure.py records that as scene.away.
"""
import sys
import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

hours = float(sys.argv[1]) if len(sys.argv) > 1 else 5
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
cookie = bus.call_sync("org.freedesktop.ScreenSaver", "/org/freedesktop/ScreenSaver", "org.freedesktop.ScreenSaver", "Inhibit",
                       GLib.Variant("(ss)", ("T-0233 bench", "Measuring the desktop")), None, 0, 5000).unpack()[0]
print("awake for %g h, cookie %s" % (hours, cookie), flush=True)
loop = GLib.MainLoop()
GLib.timeout_add_seconds(int(hours * 3600), loop.quit)
loop.run()
