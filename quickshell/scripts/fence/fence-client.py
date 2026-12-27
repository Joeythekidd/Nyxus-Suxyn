#!/usr/bin/env python3
"""fence-client: a bare test window (no title bar of its own) for the sealed test session.
Use: GSK_RENDERER=cairo GTK_A11Y=none python3 -I fence-client.py APP_ID TITLE [WIDTH HEIGHT [#rrggbb]]"""
import sys
import gi
gi.require_version("Gtk", "4.0"); gi.require_version("Gdk", "4.0")
from gi.repository import Gtk, Gdk, GLib

app_id, title = sys.argv[1], sys.argv[2]
w = int(sys.argv[3]) if len(sys.argv) > 3 else 640
h = int(sys.argv[4]) if len(sys.argv) > 4 else 420
colour = sys.argv[5] if len(sys.argv) > 5 else "#203040"
GLib.set_prgname(app_id)          # with no application object, GTK 4 gives this as the Wayland app id
Gtk.init()
win = Gtk.Window(title=title, default_width=w, default_height=h, decorated=False)
css = Gtk.CssProvider(); css.load_from_data(("window { background: %s; } label { color: white; font-size: 20px; }" % colour).encode())
Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
win.set_child(Gtk.Label(label=title))
loop = GLib.MainLoop()
win.connect("close-request", lambda *_: loop.quit())
win.present()
loop.run()
