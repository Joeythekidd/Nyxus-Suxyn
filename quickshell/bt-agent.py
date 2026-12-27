#!/usr/bin/env python3
"""bt-agent.py — the Nyxus Bluetooth pairing agent (org.bluez.Agent1), audit B2, 2026-12-02.

Run by the shell (BtPair.qml) as a long-lived child. It registers with BlueZ's AgentManager1 as the
DEFAULT agent with capability KeyboardDisplay, answers BlueZ's pairing/authorization questions by
asking the shell (JSON lines) and holding each D-Bus reply until the user answers.

stdout (one JSON object per line, to the shell):
  {"ev":"status","registered":bool,"bluez":bool}
  {"ev":"request","id":N,"kind":K,"device":path,"name":..,"address":..,"icon":..,"code":..,
   "service":uuid,"service_name":..,"timeout":S}
        name = "" when the device gives none that can be seen
        K = confirm (code = 6 digits)      RequestConfirmation
            pin (legacy PIN, 1-16 chars)   RequestPinCode
            passkey (6 digits)             RequestPasskey
            authorize                      RequestAuthorization (a device asks to pair, no code)
            service (service, service_name) AuthorizeService
            display_passkey (code, entered) DisplayPasskey  - "type this on the keyboard"
            display_pin (code)             DisplayPinCode
  {"ev":"progress","id":N,"entered":k}      DisplayPasskey called again with more digits typed
  {"ev":"done","id":N,"result":"accepted|rejected|cancelled|timeout|replaced|paired"}
        paired = a display sheet (type this code / PIN on the device) ended because pairing succeeded
  {"ev":"cancel","id":N}                   BlueZ called Cancel() while this was open
  {"ev":"released"}                        BlueZ called Release()
stdin (one JSON object per line, from the shell):
  {"cmd":"accept","id":N}                  confirm / authorize / service: yes
  {"cmd":"reject","id":N}                  any: no (reply org.bluez.Error.Rejected)
  {"cmd":"pin","id":N,"value":"1234"}      pin
  {"cmd":"passkey","id":N,"value":123456}  passkey
  {"cmd":"dismiss","id":N}                 close a display_* sheet (no D-Bus reply is owed)
  {"cmd":"state"} | {"cmd":"quit"}

NYXUS_BT_AGENT_BUS=<dbus address> selects a private bus (tests, the fence); unset = the system bus.
NYXUS_BT_AGENT_TIMEOUT=<seconds> overrides the answer timeout (default 50: BlueZ gives up at ~60).
This process never touches the adapter, rfkill or bluetoothctl: it only answers BlueZ's questions.
"""
import json
import os
import sys
import unicodedata

import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

AGENT_PATH = "/org/nyxus/BtAgent"
CAPABILITY = "KeyboardDisplay"
BLUEZ = "org.bluez"
ANSWER_TIMEOUT = float(os.environ.get("NYXUS_BT_AGENT_TIMEOUT", "50"))

SERVICES = {
    "0000110a": "audio source", "0000110b": "audio playback (A2DP)", "0000110c": "remote control target",
    "0000110e": "media remote control", "0000110f": "remote control", "00001108": "headset",
    "0000111e": "hands-free calling", "0000111f": "hands-free calling (gateway)", "00001112": "headset (audio gateway)",
    "00001124": "keyboard / mouse input (HID)", "00001812": "keyboard / mouse input (HID over GATT)",
    "00001105": "file transfer (OBEX push)", "00001106": "file transfer", "0000112f": "phonebook access",
    "00001132": "message access", "00001115": "personal network (PAN)", "00001116": "network access (NAP)",
    "00001101": "serial port", "0000112d": "SIM access", "0000180f": "battery", "0000180a": "device information",
}


def service_name(uuid):
    u = str(uuid).lower()
    return SERVICES.get(u[:8]) or ""


# A device picks its own name, and anybody in radio range can be a device. The name is cleaned here, once, before
# the shell sees it (VER-0332): line breaks pushed the buttons off the screen, direction marks mirrored our question.
NAME_MAX = 60
MARKS_MAX = 2                                  # accents on one letter
JOINERS = "\u200c\u200d"                       # Persian, Sinhala and family emoji need these inside a word
# drawn as nothing, though Unicode files them under letters, marks or symbols (or has not named them yet: 2065)
UNSEEN = set("\u034f\u115f\u1160\u17b4\u17b5\u180b\u180c\u180d\u180f\u2065\u2800\u3164\uffa0\U00013441\U00013442")


def is_blank(c):
    return (unicodedata.category(c) in ("Cc", "Cf", "Cs", "Co", "Zs", "Zl", "Zp") or c in UNSEEN
            or 0xFFF0 <= ord(c) <= 0xFFF8 or 0xE0000 <= ord(c) <= 0xE0FFF)


def joins(a, c, b):
    """A joiner stays where it does its work: between two characters of a script (or two emoji) that uses it."""
    return (c in JOINERS and a > "\u02ff" and b > "\u02ff" and not is_blank(a) and not is_blank(b)
            and unicodedata.category(b)[0] in "LS")


def letters(text):
    """The text in pieces that must not be split: a letter with its accents, a flag, a joined emoji."""
    parts, flag = [], False
    for c in text:
        o = ord(c)
        half = 0x1F1E6 <= o <= 0x1F1FF
        if parts and (unicodedata.category(c)[0] == "M" or c in JOINERS or parts[-1][-1] in JOINERS
                      or 0x1F3FB <= o <= 0x1F3FF or 0x1160 <= o <= 0x11FF or (half and flag)):
            parts[-1] += c
            flag = False
        else:
            parts.append(c)
            flag = half
    return parts


def clean_name(raw):
    """One line of at most NAME_MAX visible characters, or "" if nothing is left."""
    raw = str(raw)
    kept, marks = [], 0
    for i, c in enumerate(raw):
        if is_blank(c) and not (0 < i < len(raw) - 1 and joins(raw[i - 1], c, raw[i + 1])):
            c = " "
        kind = unicodedata.category(c)
        if kind[0] != "M":
            marks = 0
        elif kind != "Mc":                     # a vowel sign beside its letter (Mc) takes no room above or below
            marks += 1
            if marks > MARKS_MAX:
                continue
        kept.append(c)
    name = " ".join("".join(kept).split())
    if all(unicodedata.category(c)[0] in "MZ" for c in name):
        return ""                              # accents with no letter under them
    if len(name) <= NAME_MAX:
        return name
    cut = ""
    for part in letters(name):
        if len(cut) + len(part) > NAME_MAX - 1:
            break
        cut += part
    return (cut or name[:NAME_MAX - 1]).rstrip(" " + JOINERS) + "\u2026"


def out(obj):
    try:
        sys.stdout.write(json.dumps(obj, separators=(",", ":")) + "\n")
        sys.stdout.flush()
    except (BrokenPipeError, ValueError):
        # the shell is gone: nobody to ask any more
        GLib.idle_add(lambda: (LOOP.quit(), False)[1])


class Rejected(dbus.DBusException):
    _dbus_error_name = "org.bluez.Error.Rejected"


class Canceled(dbus.DBusException):
    _dbus_error_name = "org.bluez.Error.Canceled"


class Pending:
    """One open question. `ok`/`err` are the held D-Bus reply callbacks (None for display_*)."""

    def __init__(self, rid, kind, device, ok, err):
        self.id, self.kind, self.device, self.ok, self.err = rid, kind, device, ok, err
        self.timer = None
        self.entered = 0


class Agent(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, AGENT_PATH)
        self.bus = bus
        self.next_id = 1
        self.pending = {}
        self.registered = False
        self.bluez_up = False
        self.reg_try = None

    # ---- shell-facing bookkeeping ---------------------------------------------------------
    def device_facts(self, path):
        facts = {"device": str(path), "name": "", "address": "", "icon": ""}
        try:
            props = dbus.Interface(self.bus.get_object(BLUEZ, path), "org.freedesktop.DBus.Properties")
            allp = props.GetAll("org.bluez.Device1")
            facts["address"] = str(allp.get("Address") or "")
            for key in ("Alias", "Name"):
                name = clean_name(allp.get(key) or "")
                # BlueZ makes an alias of the address (AA-BB-..) for a device that has told no name
                if name and name.replace("-", ":").upper() != facts["address"].upper():
                    facts["name"] = name
                    break
            facts["icon"] = str(allp.get("Icon") or "")
        except dbus.DBusException:
            pass
        if not facts["address"]:
            facts["address"] = str(path).split("/")[-1].replace("dev_", "").replace("_", ":")
        return facts

    def open_request(self, kind, device, ok=None, err=None, **extra):
        rid = self.next_id
        self.next_id += 1
        p = Pending(rid, kind, str(device), ok, err)
        self.pending[rid] = p
        ev = {"ev": "request", "id": rid, "kind": kind, "timeout": ANSWER_TIMEOUT}
        ev.update(self.device_facts(device))
        ev.update(extra)
        if kind not in ("display_passkey", "display_pin"):
            p.timer = GLib.timeout_add(int(ANSWER_TIMEOUT * 1000), self.on_timeout, rid)
        else:
            # a display sheet stays until BlueZ finishes pairing; give it a generous ceiling
            p.timer = GLib.timeout_add(int((ANSWER_TIMEOUT + 70) * 1000), self.on_timeout, rid)
        out(ev)
        return p

    def close(self, rid, result, reply=None, error=None):
        p = self.pending.pop(rid, None)
        if p is None:
            return False
        if p.timer:
            GLib.source_remove(p.timer)
            p.timer = None
        if p.ok is not None:
            if error is not None:
                p.err(error)
            elif reply is not None:
                p.ok(*reply)
            else:
                p.ok()
        out({"ev": "done", "id": rid, "result": result})
        return True

    def on_timeout(self, rid):
        p = self.pending.get(rid)
        if p:
            p.timer = None
            self.close(rid, "timeout", error=Rejected("no answer in time"))
        return False

    def drop_for_device(self, device, kinds):
        for rid, p in list(self.pending.items()):
            if p.device == str(device) and p.kind in kinds:
                self.close(rid, "replaced", error=Canceled("superseded"))

    # ---- org.bluez.Agent1 --------------------------------------------------------------------
    @dbus.service.method("org.bluez.Agent1", in_signature="", out_signature="")
    def Release(self):
        for rid in list(self.pending):
            self.close(rid, "cancelled", error=Canceled("released"))
        self.registered = False
        out({"ev": "released"})
        self.status()
        self.schedule_register(3000)

    @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="s",
                         async_callbacks=("ok", "err"))
    def RequestPinCode(self, device, ok, err):
        self.open_request("pin", device, ok, err)

    @dbus.service.method("org.bluez.Agent1", in_signature="os", out_signature="")
    def DisplayPinCode(self, device, pincode):
        self.drop_for_device(device, ("display_pin", "display_passkey"))
        self.open_request("display_pin", device, code=str(pincode))

    @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="u",
                         async_callbacks=("ok", "err"))
    def RequestPasskey(self, device, ok, err):
        self.open_request("passkey", device, ok, err)

    @dbus.service.method("org.bluez.Agent1", in_signature="ouq", out_signature="")
    def DisplayPasskey(self, device, passkey, entered):
        for rid, p in self.pending.items():
            if p.device == str(device) and p.kind == "display_passkey":
                p.entered = int(entered)
                out({"ev": "progress", "id": rid, "entered": int(entered)})
                return
        p = self.open_request("display_passkey", device, code="%06d" % int(passkey), entered=int(entered))
        p.entered = int(entered)

    @dbus.service.method("org.bluez.Agent1", in_signature="ou", out_signature="",
                         async_callbacks=("ok", "err"))
    def RequestConfirmation(self, device, passkey, ok, err):
        self.drop_for_device(device, ("display_pin", "display_passkey"))
        self.open_request("confirm", device, ok, err, code="%06d" % int(passkey))

    @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="",
                         async_callbacks=("ok", "err"))
    def RequestAuthorization(self, device, ok, err):
        self.open_request("authorize", device, ok, err)

    @dbus.service.method("org.bluez.Agent1", in_signature="os", out_signature="",
                         async_callbacks=("ok", "err"))
    def AuthorizeService(self, device, uuid, ok, err):
        self.open_request("service", device, ok, err, service=str(uuid), service_name=service_name(uuid))

    # bt-flyout-1204 / S04-02: BlueZ also calls Cancel() when a DISPLAY request ends because pairing
    # SUCCEEDED (the code was typed on the keyboard), and the sheet then said "Keyboard K3 stopped pairing.
    # Nothing was paired" over a device that had just paired. A display sheet ends as "paired" when the
    # device is Paired (now, or within a moment: BlueZ's Cancel and the Paired change race); only a real
    # cancellation reads "stopped pairing".
    def device_paired(self, path):
        try:
            props = dbus.Interface(self.bus.get_object(BLUEZ, path), "org.freedesktop.DBus.Properties")
            return bool(props.Get("org.bluez.Device1", "Paired"))
        except dbus.DBusException:
            return False

    def on_device_props(self, iface, changed, invalidated, path=None):
        if iface != "org.bluez.Device1" or not bool(changed.get("Paired", False)):
            return
        for rid, p in list(self.pending.items()):
            if p.device == str(path) and p.kind in ("display_passkey", "display_pin"):
                self.close(rid, "paired")

    @dbus.service.method("org.bluez.Agent1", in_signature="", out_signature="")
    def Cancel(self):
        for rid, p in list(self.pending.items()):
            if p.kind in ("display_passkey", "display_pin"):
                if self.device_paired(p.device):
                    self.close(rid, "paired")
                else:
                    GLib.timeout_add(700, self.cancel_display_later, rid)
                continue
            out({"ev": "cancel", "id": rid})
            self.close(rid, "cancelled", error=Canceled("cancelled by BlueZ"))

    def cancel_display_later(self, rid):
        p = self.pending.get(rid)
        if p is None:
            return False                       # already closed (paired)
        if self.device_paired(p.device):
            self.close(rid, "paired")
        else:
            out({"ev": "cancel", "id": rid})
            self.close(rid, "cancelled")
        return False

    # ---- answers from the shell ----------------------------------------------------------
    def command(self, c):
        cmd = c.get("cmd")
        rid = c.get("id")
        p = self.pending.get(rid)
        if cmd == "quit":
            self.unregister()
            LOOP.quit()
        elif cmd == "state":
            self.status()
        elif p is None:
            out({"ev": "error", "msg": "no open request %s" % rid})
        elif cmd == "accept" and p.kind in ("confirm", "authorize", "service"):
            self.close(rid, "accepted", reply=())
        elif cmd == "reject":
            self.close(rid, "rejected", error=Rejected("rejected by the user"))
        elif cmd == "pin" and p.kind == "pin":
            v = str(c.get("value", ""))
            if 1 <= len(v) <= 16:
                self.close(rid, "accepted", reply=(dbus.String(v),))
            else:
                out({"ev": "error", "id": rid, "msg": "a PIN is 1 to 16 characters"})
        elif cmd == "passkey" and p.kind == "passkey":
            try:
                v = int(c.get("value"))
            except (TypeError, ValueError):
                v = -1
            if 0 <= v <= 999999:
                self.close(rid, "accepted", reply=(dbus.UInt32(v),))
            else:
                out({"ev": "error", "id": rid, "msg": "a passkey is 6 digits"})
        elif cmd == "dismiss" and p.kind in ("display_passkey", "display_pin"):
            self.close(rid, "cancelled")
        else:
            out({"ev": "error", "id": rid, "msg": "cannot %s a %s request" % (cmd, p.kind)})

    # ---- registration with BlueZ ------------------------------------------------------------
    def status(self):
        out({"ev": "status", "registered": self.registered, "bluez": self.bluez_up})

    def schedule_register(self, ms=300):
        if self.reg_try is None:
            self.reg_try = GLib.timeout_add(ms, self.try_register)

    def try_register(self):
        self.reg_try = None
        if not self.bluez_up:
            return False
        try:
            mgr = dbus.Interface(self.bus.get_object(BLUEZ, "/org/bluez"), "org.bluez.AgentManager1")
            try:
                mgr.RegisterAgent(dbus.ObjectPath(AGENT_PATH), CAPABILITY)
            except dbus.DBusException as e:
                if e.get_dbus_name() != "org.bluez.Error.AlreadyExists":
                    raise
            mgr.RequestDefaultAgent(dbus.ObjectPath(AGENT_PATH))
            self.registered = True
        except dbus.DBusException as e:
            self.registered = False
            out({"ev": "error", "msg": "register failed: %s" % e.get_dbus_name()})
            self.schedule_register(5000)
        self.status()
        return False

    def unregister(self):
        if self.registered and self.bluez_up:
            try:
                dbus.Interface(self.bus.get_object(BLUEZ, "/org/bluez"),
                               "org.bluez.AgentManager1").UnregisterAgent(dbus.ObjectPath(AGENT_PATH))
            except dbus.DBusException:
                pass
        self.registered = False

    def on_bluez_owner(self, owner):
        up = bool(owner)
        if up == self.bluez_up:
            return
        self.bluez_up = up
        if not up:
            self.registered = False
            for rid in list(self.pending):
                self.close(rid, "cancelled", error=Canceled("bluetoothd went away"))
            self.status()
        else:
            self.status()
            self.schedule_register()


def on_stdin(fd, cond, state, buf=[b""]):
    data = os.read(fd.fileno(), 65536) if cond & GLib.IO_IN else b""
    if not data:
        if state["agent"] is not None:
            state["agent"].unregister()
        LOOP.quit()
        return False
    buf[0] += data
    while b"\n" in buf[0]:
        line, buf[0] = buf[0].split(b"\n", 1)
        if not line.strip():
            continue
        try:
            c = json.loads(line.decode("utf-8", "replace"))
            if state["agent"] is not None:
                state["agent"].command(c)
            elif c.get("cmd") == "quit":
                LOOP.quit()
            else:
                out({"ev": "status", "registered": False, "bluez": False})
        except (ValueError, AttributeError):
            out({"ev": "error", "msg": "bad command line"})
    return True


def connect():
    addr = os.environ.get("NYXUS_BT_AGENT_BUS", "")
    if addr:
        return dbus.bus.BusConnection(addr)
    return dbus.SystemBus()


def main():
    global LOOP
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    LOOP = GLib.MainLoop()
    state = {"agent": None}

    def attach():
        if state["agent"] is not None:
            return False
        try:
            bus = connect()
        except dbus.DBusException:
            return True            # the bus is not there yet (the fence starts it late): retry
        agent = Agent(bus)
        state["agent"] = agent
        bus.watch_name_owner(BLUEZ, agent.on_bluez_owner)
        bus.add_signal_receiver(agent.on_device_props, "PropertiesChanged", "org.freedesktop.DBus.Properties",
                                BLUEZ, path_keyword="path")
        agent.status()
        return False

    out({"ev": "status", "registered": False, "bluez": False})
    GLib.io_add_watch(sys.stdin, GLib.IO_IN | GLib.IO_HUP, on_stdin, state)
    if attach():
        GLib.timeout_add(2000, attach)
    try:
        LOOP.run()
    except KeyboardInterrupt:
        pass
    if state["agent"] is not None:
        state["agent"].unregister()


LOOP = None

if __name__ == "__main__":
    main()
