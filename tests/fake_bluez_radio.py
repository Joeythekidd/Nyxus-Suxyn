#!/usr/bin/env python3
"""fake_bluez_radio.py — a BlueZ stand-in WITH A RADIO, for tests and the fence ONLY (bt-flyout-1204).

tests/fake_bluez.py (audit B2) only plays the pairing-agent conversation. This one is enough of
bluetoothd for Quickshell.Bluetooth and bt-scan.py to run against: ObjectManager at /, Adapter1 at
/org/bluez/hci0, Device1 objects, Properties Get/GetAll/Set + PropertiesChanged, per-client discovery
sessions, RSSI while discovering, temporary devices that expire, and BlueZ's real error names.

It refuses to run on anything but a PRIVATE bus (argv[1]); it never touches a real adapter.

THE DEFAULT SCENARIO ("away", 2026-12-04 — Joseph away from home):
  * JBL CINEMA SB580   paired + trusted, NOT in range: Connected=false, never heard, Connect() times out
                       with br-connection-page-timeout (exactly what the real radio said at 22:21).
  * Govee_H6008_7C1E   a STALE temporary object left over from someone else's earlier scan (has an old
                       RSSI, never advertises again) — must never be listed as nearby; BlueZ drops it.
  * while anyone is discovering, the radio hears (delay s, RSSI dBm):
      Galaxy Buds2 Pro 1.0 -52 | [TV] 50" Crystal UHD 1.5 -71 | 65" Crystal UHD 2.0 -79 |
      Vertuo_DV6_24DC 2.5 -88 | Govee_H705D_446B 3.0 -94 (real, weak: someone else's lamp) |
      Pixel 8 1.2 -80 -> -48 at 5 s -> stops advertising at 10 s (BlueZ removes it TEMP s later) |
      two unnamed random-address beacons -35/-41 (Alias = MAC with dashes) | "730445c3" (hex-id noise)
  * Powered=true -> a 1.5 s "off-enabling" window in which StartDiscovery fails NotReady (the real
    22:21:04 failure).
stdin (JSON lines): {"cmd":"connect","addr":A} {"cmd":"disconnect","addr":A} {"cmd":"leave","addr":A}
  {"cmd":"appear","addr":A,"name":N,"rssi":R} {"cmd":"rssi","addr":A,"rssi":R} {"cmd":"power","on":b}
  {"cmd":"dump"} {"cmd":"quit"}
stdout: one JSON line per fact (method calls, sessions, adds/removes) — the evidence log.
env: FAKE_BT_TEMP=<s> temporary-device timeout (default 30, like BlueZ); FAKE_BT_SCENARIO=away|alone|empty (alone = only the saved JBL, out of range, nothing else on the air: 12-04 01:53)
"""
import json
import os
import random
import sys
import time

import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

OM = "org.freedesktop.DBus.ObjectManager"
PROPS = "org.freedesktop.DBus.Properties"
AD = "org.bluez.Adapter1"
DEV = "org.bluez.Device1"
HCI = "/org/bluez/hci0"
TEMP = float(os.environ.get("FAKE_BT_TEMP", "30"))
T0 = time.monotonic()


def out(o):
    o["t"] = round(time.monotonic() - T0, 2)
    sys.stdout.write(json.dumps(o) + "\n")
    sys.stdout.flush()


class Err(dbus.DBusException):
    def __init__(self, name, msg=""):
        super().__init__(msg or name.split(".")[-1], name=name)


def path_of(addr):
    return HCI + "/dev_" + addr.replace(":", "_")


class PropObj(dbus.service.Object):
    iface = ""

    def __init__(self, bus, path, props):
        super().__init__(bus, path)
        self.path = path
        self.props = props

    def typed(self):
        return dbus.Dictionary(self.props, signature="sv")

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, iface, name):
        if iface != self.iface or name not in self.props:
            raise Err("org.freedesktop.DBus.Error.InvalidArgs", "No such property " + name)
        return self.props[name]

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        if iface != self.iface:
            return dbus.Dictionary({}, signature="sv")
        return self.typed()

    @dbus.service.method(PROPS, in_signature="ssv")
    def Set(self, iface, name, value):
        self.on_set(name, value)

    @dbus.service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, iface, changed, invalidated):
        pass

    def change(self, **kv):
        ch = {}
        for k, v in kv.items():
            if self.props.get(k) != v:
                self.props[k] = v
                ch[k] = v
        if ch:
            self.PropertiesChanged(self.iface, dbus.Dictionary(ch, signature="sv"), dbus.Array([], signature="s"))

    def invalidate(self, name):
        if name in self.props:
            del self.props[name]
            self.PropertiesChanged(self.iface, dbus.Dictionary({}, signature="sv"), dbus.Array([name], signature="s"))

    def on_set(self, name, value):
        raise Err("org.freedesktop.DBus.Error.PropertyReadOnly", name)


class Device(PropObj):
    iface = DEV

    def __init__(self, radio, addr, name, icon="", paired=False, rssi=None, random_addr=False):
        props = {
            "Address": dbus.String(addr), "AddressType": dbus.String("random" if random_addr else "public"),
            "Alias": dbus.String(name or addr.replace(":", "-")), "Icon": dbus.String(icon or ""),
            "Paired": dbus.Boolean(paired), "Bonded": dbus.Boolean(paired), "Trusted": dbus.Boolean(paired),
            "Blocked": dbus.Boolean(False), "LegacyPairing": dbus.Boolean(False),
            "Connected": dbus.Boolean(False), "ServicesResolved": dbus.Boolean(False),
            "WakeAllowed": dbus.Boolean(False), "Adapter": dbus.ObjectPath(HCI),
            "UUIDs": dbus.Array([], signature="s"),
        }
        if name:
            props["Name"] = dbus.String(name)
        if not icon:
            del props["Icon"]
        if rssi is not None:
            props["RSSI"] = dbus.Int16(rssi)
        super().__init__(radio.bus, path_of(addr), props)
        self.radio = radio
        self.addr = addr
        self.heard_at = time.monotonic()
        self.reachable = False         # is it actually advertising / answering pages now
        self.base_rssi = rssi
        self.op = None                 # "pair" | "connect" while one is in flight
        self.pending = None

    @property
    def temporary(self):
        return not bool(self.props["Paired"]) and not bool(self.props["Connected"]) and not self.op

    def ifaces(self):
        return {DEV: self.typed()}

    # ── the pairing conversation (what bluetoothd + the remote device do) ──
    # PAIR_MODE[addr]: justworks | confirm | display | entry | confirm-never (the remote never confirms:
    # a stranger's TV). Default for unknown devices: confirm.
    def busy_err(self):
        return Err("org.bluez.Error.InProgress", "In Progress")

    @dbus.service.method(DEV, in_signature="", out_signature="", async_callbacks=("ok", "fail"))
    def Connect(self, ok, fail):
        r = self.radio
        out({"ev": "Connect", "addr": self.addr, "while_discovering": r.discovering})
        if self.op:
            return fail(self.busy_err())
        if r.discovering and r.page_interference:
            # an inquiry running while we page a BR/EDR device: the page window is starved (modelled
            # deterministically so the race shows; real radios fail this way often, not always)
            self.op = "connect"
            GLib.timeout_add(2500, lambda: (self.end_op(), fail(Err("org.bluez.Error.Failed", "br-connection-page-timeout")), False)[2])
            return
        self.op = "connect"
        if self.reachable or bool(self.props["Connected"]):
            def done():
                self.end_op()
                self.change(Connected=dbus.Boolean(True), ServicesResolved=dbus.Boolean(True))
                ok()
                return False
            GLib.timeout_add(800, done)
        else:
            GLib.timeout_add(4000, lambda: (self.end_op(), fail(Err("org.bluez.Error.Failed", "br-connection-page-timeout")), False)[2])

    def end_op(self):
        self.op = None
        self.pending = None

    @dbus.service.method(DEV, in_signature="", out_signature="")
    def Disconnect(self):
        out({"ev": "Disconnect", "addr": self.addr, "during": self.op})
        if self.op == "pair" and self.pending:
            # cutting the link mid-pairing kills it — what a second tap did on the real machine (23:40:23)
            f = self.pending
            self.end_op()
            f(Err("org.bluez.Error.AuthenticationCanceled", "Authentication Canceled"))
        self.change(Connected=dbus.Boolean(False), ServicesResolved=dbus.Boolean(False))

    @dbus.service.method(DEV, in_signature="", out_signature="", async_callbacks=("ok", "fail"))
    def Pair(self, ok, fail):
        r = self.radio
        mode = PAIR_MODE.get(self.addr, "confirm")
        out({"ev": "Pair", "addr": self.addr, "mode": mode, "while_discovering": r.discovering, "busy": self.op})
        if self.op:
            return fail(self.busy_err())
        if bool(self.props["Paired"]):
            return fail(Err("org.bluez.Error.AlreadyExists", "Already Exists"))
        if not self.reachable:
            return GLib.timeout_add(3000, lambda: (fail(Err("org.bluez.Error.AuthenticationFailed", "Page Timeout")), False)[1])
        self.op = "pair"
        self.pending = fail
        if r.discovering and r.page_interference and not str(self.props["AddressType"]) == "random":
            GLib.timeout_add(3000, lambda: (self.end_op(), fail(Err("org.bluez.Error.AuthenticationFailed", "Page Timeout")), False)[2])
            return
        # the link comes up first (BlueZ shows Connected=true while pairing)
        GLib.timeout_add(400, lambda: (self.change(Connected=dbus.Boolean(True)), False)[1])

        def success():
            if self.op != "pair":
                return False
            self.end_op()
            self.change(Paired=dbus.Boolean(True), Bonded=dbus.Boolean(True), Connected=dbus.Boolean(True),
                        ServicesResolved=dbus.Boolean(True))
            out({"ev": "paired", "addr": self.addr})
            ok()
            return False

        def failed(name, msg):
            if self.op != "pair":
                return
            self.end_op()
            self.change(Connected=dbus.Boolean(False))
            out({"ev": "pair-failed", "addr": self.addr, "err": name})
            fail(Err(name, msg))

        if mode == "justworks":
            GLib.timeout_add(1500, success)
            return
        agent = r.agents.default()
        if not agent:
            GLib.timeout_add(600, lambda: (failed("org.bluez.Error.AuthenticationRejected", "Authentication Rejected"), False)[1])
            return
        dev = dbus.ObjectPath(self.path)
        code = 482913 if mode != "entry" else 0

        def answered(*a):
            out({"ev": "agent-reply", "addr": self.addr, "value": (int(a[0]) if a and not isinstance(a[0], str) else (str(a[0]) if a else None))})
            if mode == "confirm-never":
                GLib.timeout_add(int(r.auth_timeout * 1000), lambda: (failed("org.bluez.Error.AuthenticationTimeout", "Authentication Timeout"), False)[1])
            else:
                GLib.timeout_add(900, success)

        def refused(e):
            out({"ev": "agent-error", "addr": self.addr, "err": e.get_dbus_name()})
            failed("org.bluez.Error.AuthenticationCanceled", "Authentication Canceled")

        a_s, a_p = agent
        if mode in ("confirm", "confirm-never"):
            r.bus.call_async(a_s, a_p, "org.bluez.Agent1", "RequestConfirmation", "ou", [dev, dbus.UInt32(code)],
                             answered, refused, timeout=70)
        elif mode == "entry":
            r.bus.call_async(a_s, a_p, "org.bluez.Agent1", "RequestPasskey", "o", [dev], answered, refused, timeout=70)
        elif mode == "display":
            # we show the code; the keyboard user types it: DisplayPasskey again per key, then done
            for k in range(0, 7):
                GLib.timeout_add(300 + k * 450, lambda k=k: (r.bus.call_async(
                    a_s, a_p, "org.bluez.Agent1", "DisplayPasskey", "ouq", [dev, dbus.UInt32(code), dbus.UInt16(k)],
                    lambda *x: None, lambda e: None), False)[1])
            GLib.timeout_add(300 + 7 * 450, lambda: (r.bus.call_async(a_s, a_p, "org.bluez.Agent1", "Cancel", "", [],
                                                                       lambda *x: None, lambda e: None), success())[1])

    @dbus.service.method(DEV, in_signature="", out_signature="")
    def CancelPairing(self):
        out({"ev": "CancelPairing", "addr": self.addr})
        if self.op == "pair" and self.pending:
            f = self.pending
            self.end_op()
            self.change(Connected=dbus.Boolean(False))
            f(Err("org.bluez.Error.AuthenticationCanceled", "Authentication Canceled"))

    def on_set(self, name, value):
        out({"ev": "Set", "addr": self.addr, "prop": name, "value": bool(value)})
        if name in ("Trusted", "Blocked", "WakeAllowed"):
            self.change(**{name: dbus.Boolean(bool(value))})
        else:
            raise Err("org.freedesktop.DBus.Error.PropertyReadOnly", name)


class AgentMgr(dbus.service.Object):
    def __init__(self, radio):
        super().__init__(radio.bus, "/org/bluez")
        self.radio = radio
        self.list = []                 # [(sender, path)], the default first

    def default(self):
        return self.list[0] if self.list else None

    @dbus.service.method("org.bluez.AgentManager1", in_signature="os", sender_keyword="sender")
    def RegisterAgent(self, path, cap, sender=None):
        if (str(sender), str(path)) in self.list:
            raise Err("org.bluez.Error.AlreadyExists", "Already Exists")
        self.list.append((str(sender), str(path)))
        out({"ev": "agent-registered", "path": str(path), "capability": str(cap)})

    @dbus.service.method("org.bluez.AgentManager1", in_signature="o", sender_keyword="sender")
    def RequestDefaultAgent(self, path, sender=None):
        k = (str(sender), str(path))
        if k not in self.list:
            raise Err("org.bluez.Error.DoesNotExist", "Does Not Exist")
        self.list.remove(k)
        self.list.insert(0, k)
        out({"ev": "agent-default", "path": str(path)})

    @dbus.service.method("org.bluez.AgentManager1", in_signature="o", sender_keyword="sender")
    def UnregisterAgent(self, path, sender=None):
        k = (str(sender), str(path))
        if k in self.list:
            self.list.remove(k)
        out({"ev": "agent-unregistered", "path": str(path)})

    def incoming(self, dev, ok_cb):
        a = self.default()
        if not a:
            out({"ev": "incoming-no-agent"})
            return
        self.radio.bus.call_async(a[0], a[1], "org.bluez.Agent1", "RequestAuthorization", "o", [dbus.ObjectPath(dev.path)],
                                  lambda *x: (out({"ev": "incoming-allowed", "addr": dev.addr}), ok_cb()),
                                  lambda e: out({"ev": "incoming-refused", "addr": dev.addr, "err": e.get_dbus_name()}),
                                  timeout=70)


class Adapter(PropObj):
    iface = AD

    def __init__(self, radio):
        super().__init__(radio.bus, HCI, {
            "Address": dbus.String("F4:26:79:00:12:34"), "AddressType": dbus.String("public"),
            "Name": dbus.String("fence-alienware"), "Alias": dbus.String("fence-alienware"),
            "Class": dbus.UInt32(0x6c010c), "Powered": dbus.Boolean(True), "PowerState": dbus.String("on"),
            "Discoverable": dbus.Boolean(False), "DiscoverableTimeout": dbus.UInt32(180),
            "Pairable": dbus.Boolean(False), "PairableTimeout": dbus.UInt32(0),
            "Discovering": dbus.Boolean(False), "UUIDs": dbus.Array([], signature="s"),
            "Modalias": dbus.String("usb:v8087p0033d0000"), "Roles": dbus.Array(["central", "peripheral"], signature="s"),
        })
        self.radio = radio

    def ifaces(self):
        return {AD: self.typed()}

    def on_set(self, name, value):
        out({"ev": "Set", "prop": name, "value": bool(value) if isinstance(value, dbus.Boolean) else str(value)})
        if name == "Powered":
            self.radio.power(bool(value))
        elif name == "Discoverable":
            self.change(Discoverable=dbus.Boolean(bool(value)))
        elif name == "Pairable":
            self.change(Pairable=dbus.Boolean(bool(value)))
        elif name == "Alias":
            self.change(Alias=dbus.String(str(value)))
        else:
            raise Err("org.freedesktop.DBus.Error.PropertyReadOnly", name)

    @dbus.service.method(AD, in_signature="", out_signature="", sender_keyword="sender")
    def StartDiscovery(self, sender=None):
        r = self.radio
        why = None
        if not bool(self.props["Powered"]) or str(self.props["PowerState"]) != "on":
            why = "org.bluez.Error.NotReady"
        elif r.fail_next > 0:
            r.fail_next -= 1
            why = "org.bluez.Error.NotReady"
        elif sender in r.sessions:
            why = "org.bluez.Error.InProgress"
        out({"ev": "StartDiscovery", "client": str(sender), "result": why or "ok"})
        if why:
            raise Err(why, "Resource Not Ready" if why.endswith("NotReady") else "Operation already in progress")
        r.sessions[str(sender)] = r.filters.get(str(sender), {})
        r.update_discovering()

    @dbus.service.method(AD, in_signature="", out_signature="", sender_keyword="sender")
    def StopDiscovery(self, sender=None):
        r = self.radio
        ok = str(sender) in r.sessions
        out({"ev": "StopDiscovery", "client": str(sender), "result": "ok" if ok else "Failed"})
        if not ok:
            raise Err("org.bluez.Error.Failed", "No discovery started")
        del r.sessions[str(sender)]
        r.update_discovering()

    @dbus.service.method(AD, in_signature="a{sv}", out_signature="", sender_keyword="sender")
    def SetDiscoveryFilter(self, f, sender=None):
        self.radio.filters[str(sender)] = {str(k): (bool(v) if isinstance(v, dbus.Boolean) else str(v)) for k, v in f.items()}
        out({"ev": "SetDiscoveryFilter", "client": str(sender), "filter": self.radio.filters[str(sender)]})
        if str(sender) in self.radio.sessions:
            self.radio.sessions[str(sender)] = self.radio.filters[str(sender)]

    @dbus.service.method(AD, in_signature="", out_signature="as")
    def GetDiscoveryFilters(self):
        return ["UUIDs", "RSSI", "Pathloss", "Transport", "DuplicateData", "Discoverable", "Pattern"]

    @dbus.service.method(AD, in_signature="o", out_signature="")
    def RemoveDevice(self, path):
        out({"ev": "RemoveDevice", "path": str(path)})
        for a, d in list(self.radio.devs.items()):
            if d.path == str(path):
                self.radio.remove(a)
                return
        raise Err("org.bluez.Error.DoesNotExist", "Does Not Exist")


class Root(dbus.service.Object):
    def __init__(self, radio):
        super().__init__(radio.bus, "/")
        self.radio = radio

    @dbus.service.method(OM, in_signature="", out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        r = self.radio
        objs = {HCI: r.adapter.ifaces()}
        for d in r.devs.values():
            objs[d.path] = d.ifaces()
        return objs

    @dbus.service.signal(OM, signature="oa{sa{sv}}")
    def InterfacesAdded(self, path, ifaces):
        pass

    @dbus.service.signal(OM, signature="oas")
    def InterfacesRemoved(self, path, ifaces):
        pass


# (delay s, address, name, icon, rssi, random) — heard while discovering
AWAY_NEARBY = [
    (1.0, "A0:B1:C2:D3:E4:01", "Galaxy Buds2 Pro", "audio-headphones", -52, False),
    (1.2, "5C:11:22:33:44:88", "Pixel 8", "phone", -80, False),
    (1.5, "04:CB:01:8B:08:38", "[TV] 50\" Crystal UHD", "audio-card", -71, False),
    (2.0, "00:7D:3B:14:EC:F7", "65\" Crystal UHD", "audio-card", -79, False),
    (2.5, "24:DC:C3:84:FE:12", "Vertuo_DV6_24DC", "", -88, False),
    (3.0, "C7:01:AE:1B:44:6B", "Govee_H705D_446B", "", -94, True),
    (0.4, "61:15:2A:11:5D:CE", "", "", -35, True),
    (0.6, "56:81:BF:0C:7A:BB", "", "", -41, True),
    (2.2, "78:15:58:34:C1:33", "730445c3", "", -89, True),
    (1.8, "DC:2C:26:00:0B:03", "Keychron K3", "input-keyboard", -58, False),
    (2.4, "E4:5F:01:AA:20:07", "Yale Assure Lock", "", -66, False),
]


PAIR_MODE = {
    "A0:B1:C2:D3:E4:01": "justworks",       # Galaxy Buds2 Pro
    "5C:11:22:33:44:88": "confirm",         # Pixel 8 (numeric comparison)
    "DC:2C:26:00:0B:03": "display",         # Keychron K3 (type the code on the keyboard)
    "E4:5F:01:AA:20:07": "entry",           # Yale lock (enter the code the device shows)
    "04:CB:01:8B:08:38": "confirm-never",   # a stranger's TV: it never confirms
    "00:7D:3B:14:EC:F7": "confirm-never",
}


class Radio:
    def __init__(self, bus, scenario):
        self.bus = bus
        self.sessions = {}            # client unique name -> filter
        self.filters = {}
        self.devs = {}                # addr -> Device
        self.scan_started = None
        self.script = []              # pending (due monotonic, fn)
        self.root = Root(self)
        self.adapter = Adapter(self)
        self.agents = AgentMgr(self)
        # an inquiry running while we page a classic device fails the page (see Device.Connect)
        self.page_interference = os.environ.get("FAKE_BT_INTERFERENCE", "1") == "1"
        self.auth_timeout = float(os.environ.get("FAKE_BT_AUTH_TIMEOUT", "10"))
        self.keep_stale_until = time.monotonic() + float(os.environ.get("FAKE_BT_STALE_KEEP", "45"))
        self.scenario = scenario
        self.n = 0
        self.fail_next = 0            # {"cmd":"notready","n":k}: the next k StartDiscovery calls fail NotReady
        if scenario in ("away", "alone"):
            jbl = Device(self, "34:D0:B8:82:52:76", "JBL CINEMA SB580", "audio-card", paired=True)
            self.devs[jbl.addr] = jbl
        if scenario == "away":
            stale = Device(self, "D4:AD:FC:7C:1E:00", "Govee_H6008_7C1E", "", rssi=-67, random_addr=True)
            stale.heard_at = time.monotonic()
            self.devs[stale.addr] = stale
        bus.add_signal_receiver(self.owner_changed, "NameOwnerChanged", "org.freedesktop.DBus",
                                "org.freedesktop.DBus", "/org/freedesktop/DBus")
        GLib.timeout_add(250, self.tick)

    # ── objects ──
    def add(self, d):
        self.devs[d.addr] = d
        self.root.InterfacesAdded(d.path, d.ifaces())
        out({"ev": "added", "addr": d.addr, "name": str(d.props.get("Alias"))})

    def remove(self, addr, why="expired"):
        d = self.devs.pop(addr, None)
        if not d:
            return
        self.root.InterfacesRemoved(d.path, dbus.Array([DEV, PROPS], signature="s"))
        d.remove_from_connection()
        out({"ev": "removed", "addr": addr, "why": why})

    # ── discovery ──
    @property
    def discovering(self):
        return bool(self.adapter.props["Discovering"])

    def dup(self):
        return any(f.get("DuplicateData") for f in self.sessions.values())

    def update_discovering(self):
        want = bool(self.sessions) and bool(self.adapter.props["Powered"])
        if want == self.discovering:
            return
        self.adapter.change(Discovering=dbus.Boolean(want))
        out({"ev": "discovering", "on": want, "clients": list(self.sessions)})
        now = time.monotonic()
        if want:
            self.scan_started = now
            if self.scenario == "away":
                for (delay, addr, name, icon, rssi, rnd) in AWAY_NEARBY:
                    self.script.append((now + delay, ("hear", addr, name, icon, rssi, rnd)))
                self.script.append((now + 5.0, ("rssi", "5C:11:22:33:44:88", -48)))
                self.script.append((now + 10.0, ("leave", "5C:11:22:33:44:88")))
        else:
            self.scan_started = None
            self.script = [s for s in self.script if s[1][0] not in ("hear", "rssi", "leave")]
            for d in list(self.devs.values()):
                # (reachable is the device's own state — it still answers pages; we just stop hearing it)
                d.invalidate("RSSI")
                d.heard_at = now if d.temporary else d.heard_at

    def hear(self, addr, name, icon, rssi, rnd):
        d = self.devs.get(addr)
        if d is None:
            d = Device(self, addr, name, icon, rssi=rssi, random_addr=rnd)
            d.reachable = True
            d.heard_at = time.monotonic()
            self.add(d)
        else:
            d.reachable = True
            d.base_rssi = rssi
            d.heard_at = time.monotonic()
            d.change(RSSI=dbus.Int16(rssi))

    def tick(self):
        now = time.monotonic()
        due = [s for s in self.script if s[0] <= now]
        self.script = [s for s in self.script if s[0] > now]
        for _, act in due:
            if act[0] == "hear" and self.discovering:
                self.hear(*act[1:])
            elif act[0] == "rssi" and act[1] in self.devs:
                self.devs[act[1]].base_rssi = act[2]
            elif act[0] == "leave" and act[1] in self.devs:
                self.devs[act[1]].reachable = False
                out({"ev": "stops-advertising", "addr": act[1]})
        # adverts: every live device is heard about once a second while discovering
        self.n += 1
        if self.discovering and self.n % 4 == 0:
            for d in list(self.devs.values()):
                if not d.reachable or d.base_rssi is None:
                    continue
                r = int(d.base_rssi + random.choice((-2, -1, 0, 1, 2)))
                old = int(d.props.get("RSSI", 0))
                d.heard_at = now
                if self.dup() or abs(r - old) >= 8 or "RSSI" not in d.props:
                    d.change(RSSI=dbus.Int16(r))
        # BlueZ's temporary timeout: an unpaired, unconnected object not heard for TEMP seconds goes
        for a, d in list(self.devs.items()):
            if a == "D4:AD:FC:7C:1E:00" and now < self.keep_stale_until:
                continue                  # the stale leftover stays long enough to be looked at
            if d.temporary and now - d.heard_at > TEMP:
                self.remove(a, "temporary-timeout")
        return True

    # ── power ──
    def power(self, on):
        ad = self.adapter
        if on and not bool(ad.props["Powered"]):
            ad.change(PowerState=dbus.String("off-enabling"))
            out({"ev": "powering", "on": True})

            def up():
                ad.change(Powered=dbus.Boolean(True), PowerState=dbus.String("on"))
                out({"ev": "powered", "on": True})
                self.update_discovering()
                return False
            GLib.timeout_add(1500, up)
        elif not on and bool(ad.props["Powered"]):
            self.sessions.clear()
            ad.change(Discovering=dbus.Boolean(False), Powered=dbus.Boolean(False), PowerState=dbus.String("off"))
            out({"ev": "powered", "on": False})
            for a, d in list(self.devs.items()):
                d.reachable = False
                d.change(Connected=dbus.Boolean(False))
                d.invalidate("RSSI")
                if d.temporary:
                    self.remove(a, "power-off")

    def owner_changed(self, name, old, new):
        if old and not new:
            self.agents.list = [x for x in self.agents.list if x[0] != name]
        if old and not new and name in self.sessions:
            del self.sessions[name]
            self.filters.pop(name, None)
            out({"ev": "client-gone", "client": name})
            self.update_discovering()

    # ── stdin ──
    def cmd(self, c):
        k = c.get("cmd")
        a = c.get("addr", "")
        if k == "connect" and a in self.devs:
            d = self.devs[a]
            d.reachable = True
            d.change(Connected=dbus.Boolean(True), ServicesResolved=dbus.Boolean(True))
            out({"ev": "connected", "addr": a})
        elif k == "disconnect" and a in self.devs:
            self.devs[a].reachable = False
            self.devs[a].change(Connected=dbus.Boolean(False), ServicesResolved=dbus.Boolean(False))
            out({"ev": "disconnected", "addr": a})
        elif k == "leave" and a in self.devs:
            self.devs[a].reachable = False
            out({"ev": "stops-advertising", "addr": a})
        elif k == "appear":
            self.hear(a, c.get("name", ""), c.get("icon", ""), int(c.get("rssi", -60)), bool(c.get("random")))
        elif k == "rssi" and a in self.devs:
            self.devs[a].base_rssi = int(c.get("rssi", -60))
        elif k == "incoming" and a in self.devs:
            d = self.devs[a]
            self.agents.incoming(d, lambda: d.change(Paired=dbus.Boolean(True), Bonded=dbus.Boolean(True),
                                                     Connected=dbus.Boolean(True)))
        elif k == "notready":
            self.fail_next = int(c.get("n", 1))
        elif k == "power":
            self.power(bool(c.get("on")))
        elif k == "dump":
            out({"ev": "dump", "discovering": self.discovering, "sessions": list(self.sessions),
                 "devs": {a: {"name": str(d.props.get("Alias")), "rssi": (int(d.props["RSSI"]) if "RSSI" in d.props else None),
                              "paired": bool(d.props["Paired"]), "connected": bool(d.props["Connected"])}
                          for a, d in self.devs.items()}})


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    addr = sys.argv[1] if len(sys.argv) > 1 else ""
    real = ("/run/dbus/system_bus_socket", "/var/run/dbus/system_bus_socket")
    if not addr.startswith("unix:") or any(r in addr for r in real):
        sys.exit("fake_bluez_radio: needs a PRIVATE bus address (never the system bus)")
    bus = dbus.bus.BusConnection(addr)
    if bus.name_has_owner("org.bluez"):
        sys.exit("fake_bluez_radio: org.bluez already owned on this bus — refusing")
    radio = Radio(bus, os.environ.get("FAKE_BT_SCENARIO", "away"))
    name = dbus.service.BusName("org.bluez", bus, do_not_queue=True)
    loop = GLib.MainLoop()

    def on_in(fd, cond):
        data = os.read(fd, 65536)
        if not data:
            return False                  # stdin closed: keep running (the fence feeds it via a tail -f)
        for line in data.decode().splitlines():
            if not line.strip():
                continue
            try:
                c = json.loads(line)
                if c.get("cmd") == "quit":
                    loop.quit()
                    return False
                radio.cmd(c)
            except Exception as e:         # a bad line must not kill the fake
                out({"ev": "bad-line", "err": str(e)})
        return True

    GLib.io_add_watch(sys.stdin.fileno(), GLib.IO_IN | GLib.IO_HUP, on_in)
    out({"ev": "up", "scenario": radio.scenario, "name": str(name.get_name())})
    loop.run()


if __name__ == "__main__":
    main()
