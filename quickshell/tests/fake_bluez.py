#!/usr/bin/env python3
"""fake_bluez.py — a small stand-in for bluetoothd, for tests and the fence ONLY (audit B2).

Connects to the bus in argv[1] (a PRIVATE dbus-daemon, never the system bus), owns org.bluez, exports
org.bluez.AgentManager1 at /org/bluez and a few org.bluez.Device1 objects, and plays BlueZ's side of the
pairing conversation when told to on stdin:
  {"call":"RequestConfirmation","device":"dev_A","args":[123456],"tag":"t1"}
  {"call":"DisplayPasskey","device":"dev_A","args":[482913,2],"tag":"t2"}
  {"cmd":"vanish"} / {"cmd":"appear"}     bluetoothd stops / starts (name released / owned)
  {"cmd":"release"}                       call Agent1.Release() on the registered agent
Prints one JSON line per fact: registered / default / reply / error / vanished / appeared.
"""
import json
import os
import sys

import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

DEVICES = {
    "dev_AA_BB_CC_DD_EE_01": {"Alias": "Joey's Pods", "Address": "AA:BB:CC:DD:EE:01", "Icon": "audio-headphones"},
    "dev_AA_BB_CC_DD_EE_02": {"Alias": "Keyboard K3", "Address": "AA:BB:CC:DD:EE:02", "Icon": "input-keyboard"},
    "dev_AA_BB_CC_DD_EE_03": {"Alias": "Galaxy S24", "Address": "AA:BB:CC:DD:EE:03", "Icon": "phone"},
    "dev_AA_BB_CC_DD_EE_04": {"Alias": "Old Car Kit", "Address": "AA:BB:CC:DD:EE:04", "Icon": "audio-card"},
}
SIG = {
    "RequestPinCode": "o", "DisplayPinCode": "os", "RequestPasskey": "o", "DisplayPasskey": "ouq",
    "RequestConfirmation": "ou", "RequestAuthorization": "o", "AuthorizeService": "os", "Cancel": "",
}


def out(o):
    sys.stdout.write(json.dumps(o) + "\n")
    sys.stdout.flush()


class Dev(dbus.service.Object):
    def __init__(self, bus, name, props):
        super().__init__(bus, "/org/bluez/hci0/" + name)
        self.props = props

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        return dbus.Dictionary(self.props, signature="sv")


class Mgr(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, "/org/bluez")
        self.agent = None          # (sender, path)

    @dbus.service.method("org.bluez.AgentManager1", in_signature="os", sender_keyword="sender")
    def RegisterAgent(self, path, cap, sender=None):
        if self.agent and self.agent[1] == str(path):
            raise dbus.DBusException("exists", name="org.bluez.Error.AlreadyExists")
        self.agent = (sender, str(path))
        out({"ev": "registered", "path": str(path), "capability": str(cap)})

    @dbus.service.method("org.bluez.AgentManager1", in_signature="o", sender_keyword="sender")
    def RequestDefaultAgent(self, path, sender=None):
        if not self.agent or self.agent[1] != str(path):
            raise dbus.DBusException("no", name="org.bluez.Error.DoesNotExist")
        out({"ev": "default", "path": str(path)})

    @dbus.service.method("org.bluez.AgentManager1", in_signature="o", sender_keyword="sender")
    def UnregisterAgent(self, path, sender=None):
        self.agent = None
        out({"ev": "unregistered", "path": str(path)})


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    addr = sys.argv[1]
    if not addr.startswith("unix:") or addr == os.environ.get("DBUS_SYSTEM_BUS_ADDRESS"):
        sys.exit("fake_bluez: needs a private bus address")
    bus = dbus.bus.BusConnection(addr)
    st = {"mgr": Mgr(bus), "devs": [Dev(bus, n, p) for n, p in DEVICES.items()]}
    st["name"] = dbus.service.BusName("org.bluez", bus)
    loop = GLib.MainLoop()

    def cmd(c):
        if c.get("cmd") == "vanish":
            st["mgr"].agent = None
            bus.release_name("org.bluez")
            out({"ev": "vanished"})
        elif c.get("cmd") == "appear":
            bus.request_name("org.bluez")
            out({"ev": "appeared"})
        elif c.get("cmd") == "release" and st["mgr"].agent:
            s, p = st["mgr"].agent
            st["mgr"].agent = None          # bluetoothd forgets the agent when it releases it
            bus.call_async(s, p, "org.bluez.Agent1", "Release", "", (), lambda *a: out({"ev": "reply", "tag": "release"}),
                           lambda e: out({"ev": "error", "tag": "release", "err": e.get_dbus_name()}))
        elif c.get("cmd") == "quit":
            loop.quit()
        elif "call" in c:
            m, tag = c["call"], c.get("tag", c["call"])
            if not st["mgr"].agent:
                out({"ev": "error", "tag": tag, "err": "no-agent"})
                return
            s, p = st["mgr"].agent
            sig = SIG[m]
            vals = (["/org/bluez/hci0/" + c["device"]] if c.get("device") else []) + list(c.get("args", []))
            kinds = {"o": dbus.ObjectPath, "u": dbus.UInt32, "q": dbus.UInt16, "s": dbus.String}
            args = [kinds[t](v) for t, v in zip(sig, vals)]
            bus.call_async(s, p, "org.bluez.Agent1", m, sig, args,
                           lambda *a, tag=tag: out({"ev": "reply", "tag": tag, "value": (a[0] if a else None)}),
                           lambda e, tag=tag: out({"ev": "error", "tag": tag, "err": e.get_dbus_name()}),
                           timeout=70)

    def on_in(fd, cond):
        data = os.read(fd.fileno(), 65536)
        if not data:
            loop.quit()
            return False
        for line in data.decode().splitlines():
            if line.strip():
                try:
                    cmd(json.loads(line))
                except Exception as e:           # a bad line must not kill the fake
                    out({"ev": "bad-line", "err": str(e)})
        return True

    GLib.io_add_watch(sys.stdin, GLib.IO_IN, on_in)
    out({"ev": "up"})
    loop.run()


main()
