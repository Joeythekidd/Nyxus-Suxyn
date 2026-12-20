#!/usr/bin/env python3
"""bt-scan.py — the Nyxus Bluetooth "what is in range right now" helper (bt-flyout-1204, 2026-12-04).

WHY IT EXISTS. Quickshell.Bluetooth mirrors BlueZ's device objects but drops RSSI on the floor
("Ignoring untracked property update RSSI"), so the shell could not tell a device that is HERE from a
paired one that is at home, or from a temporary object BlueZ still holds from an earlier scan. And the
shell started discovery by writing `adapter.discovering = true` once: when that call failed (the adapter
still powering up after an off/on: org.bluez.Error.NotReady; a stop still in flight: InProgress) nothing
retried, so the list never filled. This helper owns ONE discovery session for the surface that is open
(flyout Bluetooth list / Settings > Bluetooth), retries the transient errors, and reports which devices
the radio is actually hearing, with their signal.

Run by the shell (BtScan.qml) while a Bluetooth list is on screen. BlueZ ties a discovery session to the
D-Bus client that started it, so if this process dies the scan ends with it: it can never leave the
radio scanning. It never powers the adapter or removes anything on its own.

PAIR / CONNECT GO THROUGH HERE TOO (S04-02, 2026-12-04). Every pairing tried that night failed, and the
shell caused part of it: (1) Pair/Connect were sent WHILE discovery ran — an inquiry starves the page
window, so classic devices answer "Page Timeout" / br-connection-page-timeout; (2) a second tap on a row
whose device was mid-pairing saw Connected=true (BlueZ brings the link up to pair) and called
Disconnect(), killing the pairing ("Authentication Canceled", 23:40:23 and 00:09:55); (3) taps on two
surfaces called Pair() twice ("is already pairing"); (4) Quickshell's Pair() gives up after the 25 s D-Bus
default while the person is still reading the code ("Did not receive a reply"). So, as GNOME/Windows do:
one operation per device at a time, discovery paused for it (and resumed after), Pair with a 120 s
timeout, then Trusted=true + Connect (so it comes back by itself next time), all on a person's tap only.

stdout (one JSON object per line, to the shell):
  {"ev":"hello","adapter":path,"powered":bool}
  {"ev":"scan","on":bool,"why":"started|timeout|stopped|off|adapter|error","err":name?,"secs":S?}
  {"ev":"retry","err":name,"n":k}                StartDiscovery hit a transient error; trying again
  {"ev":"seen","addr":..,"rssi":int,"name":..,"paired":bool,"connected":bool}
        the radio heard this device during OUR session (throttled: first sighting, a change of >= 4 dB
        after >= 1 s, or a keep-alive every 5 s while it keeps advertising)
  {"ev":"lost","addr":..,"why":"removed|stale|off"}
        BlueZ dropped the object, or nothing was heard from it for STALE seconds, or the radio went off
  {"ev":"op","addr":..,"kind":"pair|connect|disconnect|cancel","state":"start|ok|fail|busy","err":name?}
  {"ev":"bye"}
stdin (one JSON object per line, from the shell):
  {"cmd":"scan","secs":S}    (re)start a session for S seconds (default: --timeout)
  {"cmd":"stop"}             end the session now, keep watching (devices still drop out)
  {"cmd":"pair"|"connect"|"disconnect"|"cancel","addr":A}   a person's tap on a device row
  {"cmd":"quit"} / EOF        end the session and exit

argv: [--timeout S]  (default 60; the session stops itself, the surface offers "Scan again")
env:  NYXUS_BT_SCAN_BUS=<dbus address>  a PRIVATE bus (tests); unset = the system bus
      NYXUS_BT_SCAN_STALE=<seconds>      default 35 (BlueZ's own temporary timeout is 30)
"""
import json
import os
import signal
import sys
import time

import dbus
import dbus.mainloop.glib
from gi.repository import GLib

BLUEZ = "org.bluez"
OM = "org.freedesktop.DBus.ObjectManager"
PROPS = "org.freedesktop.DBus.Properties"
ADAPTER = "org.bluez.Adapter1"
DEVICE = "org.bluez.Device1"
TRANSIENT = ("org.bluez.Error.NotReady", "org.bluez.Error.InProgress", "org.bluez.Error.Busy",
             "org.freedesktop.DBus.Error.NoReply")
STALE = float(os.environ.get("NYXUS_BT_SCAN_STALE", "35"))
RETRY_MS = 700
RETRY_MAX = 20
PAIR_TIMEOUT = 120               # s: the person reads the code, walks to the device, presses its button
CONNECT_TIMEOUT = 60


def out(obj):
    try:
        sys.stdout.write(json.dumps(obj, separators=(",", ":")) + "\n")
        sys.stdout.flush()
    except (BrokenPipeError, ValueError):
        GLib.idle_add(lambda: (S.quit("pipe"), False)[1])


def arg_timeout():
    a = sys.argv[1:]
    if "--timeout" in a:
        try:
            return max(5, int(a[a.index("--timeout") + 1]))
        except (IndexError, ValueError):
            pass
    return 60


class Scanner:
    def __init__(self, bus, secs):
        self.bus = bus
        self.secs = secs
        self.adapter = None          # object path
        self.powered = False
        self.want = True             # the shell wants a session (until timeout / stop)
        self.on = False              # OUR session is running
        self.why = ""
        self.starting = False
        self.tries = 0
        self.stop_src = None
        self.devs = {}               # path -> {"addr","name","paired","connected"}
        self.seen = {}               # addr -> {"t": last heard (monotonic), "emit": last line, "rssi": int}
        self.ops = {}                # addr -> kind, one operation per device
        self.resume = False          # discovery was paused for an operation: start it again after
        self.loop = GLib.MainLoop()

    # ── objects ────────────────────────────────────────────────────────────
    def snapshot(self):
        om = dbus.Interface(self.bus.get_object(BLUEZ, "/"), OM)
        objs = om.GetManagedObjects()
        for path, ifs in objs.items():
            if ADAPTER in ifs and self.adapter is None:
                self.adapter = str(path)
                self.powered = bool(ifs[ADAPTER].get("Powered", False))
        for path, ifs in objs.items():
            if DEVICE in ifs and str(path).startswith((self.adapter or "/org/bluez/hci0") + "/"):
                self.track(str(path), ifs[DEVICE], fresh=False)

    def track(self, path, props, fresh):
        d = self.devs.setdefault(path, {"addr": "", "name": "", "paired": False, "connected": False})
        if "Address" in props:
            d["addr"] = str(props["Address"])
        for k_in, k_out in (("Alias", "name"), ("Name", "name")):
            if k_in in props and str(props[k_in]):
                d["name"] = str(props[k_in])
        if "Paired" in props:
            d["paired"] = bool(props["Paired"])
        if "Connected" in props:
            d["connected"] = bool(props["Connected"])
        # An RSSI is the radio hearing the device. Before our session it may be another client's
        # reading; only count it once we are scanning (fresh=True comes from live signals).
        if "RSSI" in props and self.on and fresh:
            self.heard(d, int(props["RSSI"]))

    def heard(self, d, rssi):
        addr = d["addr"]
        if not addr:
            return
        now = time.monotonic()
        s = self.seen.get(addr)
        if s is None:
            self.seen[addr] = {"t": now, "emit": now, "rssi": rssi}
            self.emit_seen(d, rssi)
            return
        s["t"] = now
        if (abs(rssi - s["rssi"]) >= 4 and now - s["emit"] >= 1.0) or now - s["emit"] >= 5.0:
            s["emit"] = now
            s["rssi"] = rssi
            self.emit_seen(d, rssi)

    def emit_seen(self, d, rssi):
        out({"ev": "seen", "addr": d["addr"], "rssi": rssi, "name": d["name"],
             "paired": d["paired"], "connected": d["connected"]})

    def lose(self, addr, why):
        if addr and self.seen.pop(addr, None) is not None:
            out({"ev": "lost", "addr": addr, "why": why})

    # ── signals ────────────────────────────────────────────────────────────
    def on_added(self, path, ifs):
        path = str(path)
        if ADAPTER in ifs and self.adapter is None:
            self.adapter = path
            self.powered = bool(ifs[ADAPTER].get("Powered", False))
            out({"ev": "hello", "adapter": self.adapter, "powered": self.powered})
            self.maybe_start()
        if DEVICE in ifs:
            self.track(path, ifs[DEVICE], fresh=True)

    def on_removed(self, path, ifs):
        path = str(path)
        if DEVICE in ifs:
            d = self.devs.pop(path, None)
            if d:
                self.lose(d["addr"], "removed")
        if ADAPTER in ifs and path == self.adapter:
            self.adapter = None
            self.powered = False
            self.set_on(False, "adapter")
            for a in list(self.seen):
                self.lose(a, "off")

    def on_props(self, iface, changed, invalidated, path=None):
        path = str(path)
        if iface == ADAPTER and path == self.adapter:
            if "Powered" in changed:
                was = self.powered
                self.powered = bool(changed["Powered"])
                if was and not self.powered:
                    self.set_on(False, "off")
                    for a in list(self.seen):
                        self.lose(a, "off")
                elif self.powered and not was:
                    self.tries = 0
                    self.maybe_start()
            if "Discovering" in changed and not bool(changed["Discovering"]) and self.on:
                # the adapter stopped discovering under us (powered down, reset): our session is gone
                self.set_on(False, "adapter")
                self.maybe_start()
        elif iface == DEVICE and self.adapter and path.startswith(self.adapter + "/"):
            if path not in self.devs:
                try:
                    p = dbus.Interface(self.bus.get_object(BLUEZ, path), PROPS)
                    self.track(path, p.GetAll(DEVICE), fresh=False)
                except dbus.DBusException:
                    return
            self.track(path, changed, fresh=True)

    def name_owner(self, name, old, new):
        if name != BLUEZ:
            return
        if not new:
            # bluetoothd went away: everything it told us is void
            self.adapter = None
            self.powered = False
            self.set_on(False, "adapter")
            for a in list(self.seen):
                self.lose(a, "off")
            self.devs.clear()
        else:
            try:
                self.snapshot()
            except dbus.DBusException:
                return
            out({"ev": "hello", "adapter": self.adapter, "powered": self.powered})
            self.tries = 0
            self.maybe_start()

    # ── the session ────────────────────────────────────────────────────────
    def set_on(self, v, why, **extra):
        if self.on == v and self.why == why and why not in ("timeout", "stopped"):
            return
        if v and not self.on:
            # a new listening period: what was heard before gets a fresh STALE window to be heard again
            # (it was dropped on the first sweep, then re-added a moment later: a flicker)
            now = time.monotonic()
            for s in self.seen.values():
                s["t"] = now
        self.on = v
        self.why = why
        line = {"ev": "scan", "on": v, "why": why}
        line.update(extra)
        out(line)

    def adapter_if(self):
        return dbus.Interface(self.bus.get_object(BLUEZ, self.adapter), ADAPTER)

    def maybe_start(self):
        if not self.want or self.on or self.starting or not self.adapter:
            return
        if any(k in ("pair", "connect") for k in self.ops.values()):
            # never scan while reaching a device; it starts again when the operation ends
            self.resume = True
            return
        if not self.powered:
            self.set_on(False, "off")
            return
        self.starting = True
        ad = self.adapter_if()
        try:
            # per-client and cleared when this process exits: every advertisement, so the signal stays live
            ad.SetDiscoveryFilter(dbus.Dictionary({"DuplicateData": dbus.Boolean(True)}, signature="sv"))
        except dbus.DBusException:
            pass
        ad.StartDiscovery(reply_handler=self.started, error_handler=self.start_failed)

    def started(self):
        self.starting = False
        self.tries = 0
        if not self.want:
            # stopped while the start was in flight
            self.stop_session("stopped")
            return
        self.set_on(True, "started", secs=self.secs)
        if self.stop_src:
            GLib.source_remove(self.stop_src)
        self.stop_src = GLib.timeout_add_seconds(self.secs, self.timed_out)

    def start_failed(self, e):
        self.starting = False
        name = e.get_dbus_name() if hasattr(e, "get_dbus_name") else str(e)
        if name in TRANSIENT and self.tries < RETRY_MAX and self.want:
            self.tries += 1
            out({"ev": "retry", "err": name, "n": self.tries})
            GLib.timeout_add(RETRY_MS, lambda: (self.maybe_start(), False)[1])
            return
        self.set_on(False, "error", err=name)

    def timed_out(self):
        self.stop_src = None
        self.want = False
        self.stop_session("timeout")
        return False

    def stop_session(self, why):
        if self.stop_src:
            GLib.source_remove(self.stop_src)
            self.stop_src = None
        if self.on and self.adapter:
            try:
                self.adapter_if().StopDiscovery()
            except dbus.DBusException:
                pass
        self.set_on(False, why)

    # ── a person's tap: pair / connect / disconnect / cancel ─────────────────
    def path_of(self, addr):
        a = str(addr).upper()
        for p, d in self.devs.items():
            if d["addr"].upper() == a:
                return p
        if self.adapter:
            return self.adapter + "/dev_" + a.replace(":", "_")
        return None

    def op(self, kind, addr):
        addr = str(addr or "").upper()
        path = self.path_of(addr)
        if not addr or not path:
            out({"ev": "op", "addr": addr, "kind": kind, "state": "fail", "err": "no-device"})
            return
        if kind == "cancel":
            out({"ev": "op", "addr": addr, "kind": kind, "state": "start"})
            try:
                dbus.Interface(self.bus.get_object(BLUEZ, path), DEVICE).CancelPairing()
            except dbus.DBusException:
                pass
            return
        if addr in self.ops:
            # one operation per device: a second tap (or the other surface) must not start another, and
            # above all must not Disconnect a device that is Connected only because it is mid-pairing
            out({"ev": "op", "addr": addr, "kind": kind, "state": "busy", "running": self.ops[addr]})
            return
        self.ops[addr] = kind
        out({"ev": "op", "addr": addr, "kind": kind, "state": "start"})
        if kind in ("pair", "connect") and self.on:
            # an inquiry starves the page window: pause discovery while we reach the device
            self.resume = self.resume or self.want
            self.want = False
            self.stop_session("paused")
        dev = dbus.Interface(self.bus.get_object(BLUEZ, path), DEVICE)
        props = dbus.Interface(self.bus.get_object(BLUEZ, path), PROPS)

        def done(ok, err=""):
            self.ops.pop(addr, None)
            line = {"ev": "op", "addr": addr, "kind": kind, "state": "ok" if ok else "fail"}
            if err:
                line["err"] = err
            out(line)
            if not self.ops and self.resume:
                self.resume = False
                self.want = True
                self.tries = 0
                self.maybe_start()

        def fail(e):
            done(False, e.get_dbus_name() + ((": " + e.get_dbus_message()) if e.get_dbus_message() else ""))

        if kind == "pair":
            def paired():
                # remember it like every desktop does (it reconnects by itself), then use it
                try:
                    props.Set(DEVICE, "Trusted", dbus.Boolean(True))
                except dbus.DBusException:
                    pass
                dev.Connect(reply_handler=lambda: done(True), timeout=CONNECT_TIMEOUT,
                            error_handler=lambda e: done(True, "paired; connect: " + e.get_dbus_name()))
            dev.Pair(reply_handler=paired, error_handler=fail, timeout=PAIR_TIMEOUT)
        elif kind == "connect":
            dev.Connect(reply_handler=lambda: done(True), error_handler=fail, timeout=CONNECT_TIMEOUT)
        elif kind == "disconnect":
            dev.Disconnect(reply_handler=lambda: done(True), error_handler=fail, timeout=20)
        else:
            done(False, "unknown-op")

    def sweep(self):
        # "gone quiet" only means something while we LISTEN: after the scan ends (or pauses for a pairing) a
        # paired device that was in range stays in range rather than dropping into "Saved · not nearby"
        # 35 s later. (Unpaired ones still go when BlueZ removes its temporary objects: "removed".)
        if not self.on:
            return True
        now = time.monotonic()
        for addr, s in list(self.seen.items()):
            if now - s["t"] > STALE:
                self.lose(addr, "stale")
        return True

    def on_stdin(self, fd, cond):
        try:
            data = os.read(fd, 65536)
        except OSError:
            data = b""
        if not data:
            self.quit("eof")
            return False
        for line in data.decode(errors="replace").splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                c = json.loads(line)
            except ValueError:
                continue
            cmd = c.get("cmd")
            if cmd == "scan":
                try:
                    self.secs = max(5, int(c.get("secs", self.secs)))
                except (TypeError, ValueError):
                    pass
                self.want = True
                self.tries = 0
                if self.on:
                    # extend the running session
                    if self.stop_src:
                        GLib.source_remove(self.stop_src)
                    self.stop_src = GLib.timeout_add_seconds(self.secs, self.timed_out)
                    out({"ev": "scan", "on": True, "why": "extended", "secs": self.secs})
                else:
                    self.maybe_start()
            elif cmd == "stop":
                self.want = False
                self.stop_session("stopped")
            elif cmd in ("pair", "connect", "disconnect", "cancel"):
                self.op(cmd, c.get("addr"))
            elif cmd == "quit":
                self.quit("quit")
                return False
        return True

    def quit(self, why):
        self.want = False
        if self.on:
            self.stop_session("stopped")
        out({"ev": "bye", "why": why})
        self.loop.quit()


def main():
    global S
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    addr = os.environ.get("NYXUS_BT_SCAN_BUS", "")
    bus = dbus.bus.BusConnection(addr) if addr else dbus.SystemBus()
    S = Scanner(bus, arg_timeout())
    bus.add_signal_receiver(S.on_added, "InterfacesAdded", OM, BLUEZ)
    bus.add_signal_receiver(S.on_removed, "InterfacesRemoved", OM, BLUEZ)
    bus.add_signal_receiver(S.on_props, "PropertiesChanged", PROPS, BLUEZ, path_keyword="path")
    bus.add_signal_receiver(S.name_owner, "NameOwnerChanged", "org.freedesktop.DBus",
                            "org.freedesktop.DBus", "/org/freedesktop/DBus", arg0=BLUEZ)
    try:
        S.snapshot()
    except dbus.DBusException:
        pass                         # bluetoothd not up yet: NameOwnerChanged brings it
    out({"ev": "hello", "adapter": S.adapter, "powered": S.powered})
    try:
        from gi.repository import GLibUnix
        sig_add = GLibUnix.signal_add
    except ImportError:
        sig_add = GLib.unix_signal_add
    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        sig_add(GLib.PRIORITY_HIGH, sig, lambda *a: (S.quit("signal"), False)[1])
    GLib.io_add_watch(sys.stdin.fileno(), GLib.IO_IN | GLib.IO_HUP, S.on_stdin)
    GLib.timeout_add_seconds(5, S.sweep)
    S.maybe_start()
    S.loop.run()


S = None
if __name__ == "__main__":
    main()
