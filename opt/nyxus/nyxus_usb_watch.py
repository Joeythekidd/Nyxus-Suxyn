#!/usr/bin/env python3
"""nyxus-usb-watch — toast on USB block-device add/remove.

Tails `udevadm monitor --udev --subsystem-match=block` and emits a
desktop notification through `notify-send` whenever a removable storage
device or media is plugged in or unplugged.

Why udevadm rather than pyudev: zero Python deps beyond stdlib so this
ships in the airootfs without needing a virtualenv.

Logs to ~/.cache/nyxus/usb-watch.log per the cross-cutting rule.
Designed to run as a user systemd service (nyxus-usb-watch.service);
SIGTERM/SIGINT exit cleanly.
"""
from __future__ import annotations

import json
import logging
import os
import signal
import subprocess
import sys
from logging.handlers import RotatingFileHandler
from pathlib import Path

LOG_DIR = Path.home() / ".cache" / "nyxus"
LOG_DIR.mkdir(parents=True, exist_ok=True)
LOG_PATH = LOG_DIR / "usb-watch.log"

logger = logging.getLogger("nyxus-usb-watch")
logger.setLevel(logging.INFO)
_h = RotatingFileHandler(LOG_PATH, maxBytes=512_000, backupCount=2)
_h.setFormatter(
    logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
logger.addHandler(_h)


def have(cmd: str) -> bool:
    from shutil import which
    return which(cmd) is not None


def notices_wanted() -> bool:
    """Settings > USB & removable devices > Show a notification (`usb_notify`, on
    unless switched off). Read at every event, so the switch works at once. A
    settings file that is missing or cannot be read means the default."""
    cfg = os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")
    try:
        with open(Path(cfg) / "nyxus" / "settings.json", encoding="utf-8") as f:
            doc = json.load(f)
        value = doc.get("usb_notify", True) if isinstance(doc, dict) else True
    except (OSError, ValueError):
        return True
    return value in (True, "true", 1)  # the same answers the Settings switch reads as on


def _normalize_usb_id(vendor_id: str, product_id: str) -> str:
    """Normalize a USB vendor/product pair to nyxus-shieldd's lowercase `vvvv:pppp` format."""
    v = (vendor_id or "").strip().lower()
    p = (product_id or "").strip().lower()
    if v.startswith("0x"):
        v = v[2:]
    if p.startswith("0x"):
        p = p[2:]
    if not (1 <= len(v) <= 4 and 1 <= len(p) <= 4):
        return ""
    if any(c not in "0123456789abcdef" for c in v + p):
        return ""
    return f"{v.zfill(4)}:{p.zfill(4)}"


def _usb_id_from_sysfs(devpath: str, sys_root: str = "/sys") -> str:
    """Fallback lookup of `idVendor`/`idProduct` by walking parent sysfs directories of `devpath`."""
    if not devpath or not devpath.startswith("/"):
        return ""
    root = os.path.realpath(sys_root)
    cur = os.path.normpath(os.path.join(root, devpath.lstrip("/")))
    if not (cur == root or cur.startswith(root + os.sep)):
        return ""
    if not os.path.exists(cur):
        return ""
    while cur and cur != root and cur.startswith(root + os.sep):
        vf = os.path.join(cur, "idVendor")
        pf = os.path.join(cur, "idProduct")
        if os.path.isfile(vf) and os.path.isfile(pf):
            try:
                v = Path(vf).read_text(encoding="utf-8", errors="replace").strip()
                p = Path(pf).read_text(encoding="utf-8", errors="replace").strip()
                uid = _normalize_usb_id(v, p)
                if uid:
                    return uid
            except OSError:
                return ""
        parent = os.path.dirname(cur)
        if parent == cur:
            break
        cur = parent
    return ""


def _shieldd_bin() -> str:
    """Locate nyxus-shieldd (unprivileged). `NYXUS_SHIELDD` overrides for tests; empty disables."""
    if "NYXUS_SHIELDD" in os.environ:
        override = os.environ.get("NYXUS_SHIELDD", "").strip()
        return override if (override and os.access(override, os.X_OK)) else ""
    from shutil import which
    found = which("nyxus-shieldd")
    if found:
        return found
    cli = "/usr/local/bin/nyxus-shieldd"
    return cli if os.access(cli, os.X_OK) else ""


def shieldd_has_usb_alert(usb_id: str) -> bool:
    """PRP-0185: True when nyxus-shieldd is running and has an open `kind == "usb"` alert
    matching `usb_id` (`vvvv:pppp`). Bounded timeout; fail-open (False) on absence or error."""
    if not usb_id or ":" not in usb_id:
        return False
    target = _normalize_usb_id(*usb_id.split(":", 1))
    if not target:
        return False
    cli = _shieldd_bin()
    if not cli:
        return False
    try:
        r = subprocess.run(
            [cli, "status", "--json"],
            capture_output=True,
            text=True,
            timeout=2,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as e:
        logger.debug("nyxus-shieldd status unavailable: %s", e)
        return False
    if r.returncode != 0 or not (r.stdout or "").strip():
        return False
    try:
        doc = json.loads(r.stdout)
    except ValueError:
        return False
    if not isinstance(doc, dict):
        return False
    daemon = doc.get("daemon")
    if not isinstance(daemon, dict) or not daemon.get("running"):
        return False
    alerts = doc.get("alerts")
    if not isinstance(alerts, list):
        return False
    for alert in alerts:
        if not isinstance(alert, dict) or alert.get("kind") != "usb":
            continue
        raw = str(alert.get("usb_id") or "")
        if ":" in raw and _normalize_usb_id(*raw.split(":", 1)) == target:
            return True
    return False


def notify(summary: str, body: str = "", urgency: str = "normal") -> None:
    if not notices_wanted():
        return
    if not have("notify-send"):
        logger.warning("notify-send missing — skipping toast: %s", summary)
        return
    try:
        subprocess.run(
            ["notify-send", "-u", urgency, "-a", "NYXUS", "-i",
             "drive-removable-media", summary, body],
            timeout=3,
            check=False)
    except Exception as e:
        logger.warning("notify-send: %s", e)


def main() -> int:
    if not have("udevadm"):
        logger.error("udevadm not on PATH; cannot watch USB events")
        return 2

    logger.info("nyxus-usb-watch starting (pid=%d)", os.getpid())

    # Track the currently-pending event so we can emit one toast per
    # block-device add/remove rather than one per attribute line.
    proc = subprocess.Popen(
        ["udevadm", "monitor", "--udev",
         "--subsystem-match=block", "--property"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )

    def _term(_sig: int, _frm: object) -> None:
        logger.info("nyxus-usb-watch stopping")
        try:
            proc.terminate()
        except Exception:
            pass
        sys.exit(0)

    signal.signal(signal.SIGTERM, _term)
    signal.signal(signal.SIGINT, _term)

    action: str = ""
    devname: str = ""
    devtype: str = ""
    id_model: str = ""
    id_vendor: str = ""
    id_fs_label: str = ""
    devpath: str = ""
    id_vendor_id: str = ""
    id_model_id: str = ""

    assert proc.stdout is not None
    for raw in proc.stdout:
        line = raw.rstrip("\n")
        # Header line marks a new event; flush previous before resetting.
        if line.startswith("UDEV  ") or line.startswith("KERNEL"):
            _flush(action, devname, devtype, id_model, id_vendor, id_fs_label, devpath,
                   id_vendor_id, id_model_id)
            action = ""
            devname = ""
            devtype = ""
            id_model = ""
            id_vendor = ""
            id_fs_label = ""
            devpath = ""
            id_vendor_id = ""
            id_model_id = ""
            # Parse the header itself for an action verb in [brackets].
            #   "UDEV  [12345.678] add /devices/... (block)"
            parts = line.split()
            if len(parts) >= 3:
                action = parts[2].strip()
            if len(parts) >= 4:
                devpath = parts[3].strip()
            continue
        if "=" not in line:
            continue
        k, _, v = line.partition("=")
        k = k.strip()
        v = v.strip()
        if k == "DEVNAME":
            devname = v
        elif k == "DEVTYPE":
            devtype = v
        elif k == "ID_MODEL":
            id_model = v.replace("_", " ")
        elif k == "ID_VENDOR":
            id_vendor = v.replace("_", " ")
        elif k == "ID_FS_LABEL":
            id_fs_label = v
        elif k == "ID_VENDOR_ID":
            id_vendor_id = v
        elif k == "ID_MODEL_ID":
            id_model_id = v
        elif k == "ID_PRODUCT_ID" and not id_model_id:
            id_model_id = v
    # Last event flush (only reached on EOF, e.g. udevadm killed).
    _flush(action, devname, devtype, id_model, id_vendor, id_fs_label, devpath,
           id_vendor_id, id_model_id)
    return 0


def _offer_backup(label: str) -> None:
    """CS-1054 (TRK-1350): when the arriving partition's filesystem LABEL is
    a registered nyxus-backup target, offer to back up now. All policy lives
    in `nyxus-backup offer` — it reads ~/.config/nyxus/backup.json (readable
    under this unit's ProtectHome=read-only), toasts through notify-send -A,
    and on a click starts the copy OUTSIDE this sandbox via systemd-run
    --user, because ProtectSystem=strict here would leave the stick
    read-only. Detached Popen: notify-send -A blocks until the toast closes,
    and this loop must keep consuming udev events meanwhile. A label that is
    not a target exits quietly (rc 0) without a toast."""
    cli = "/usr/local/bin/nyxus-backup"
    if not os.path.exists(cli):
        from shutil import which
        cli = which("nyxus-backup") or ""
        if not cli:
            return
    try:
        subprocess.Popen([cli, "offer", "--label", label],
                         stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL,
                         start_new_session=True)
        logger.info("backup offer spawned for label %r", label)
    except Exception as e:
        logger.warning("backup offer: %s", e)


_VIRTUAL_PREFIXES = ("loop", "zram", "ram", "nbd")


def _flush(action: str, devname: str, devtype: str,
           id_model: str, id_vendor: str, id_fs_label: str = "",
           devpath: str = "", id_vendor_id: str = "",
           id_model_id: str = "") -> None:
    if not action or action not in ("add", "remove"):
        return
    if devtype not in ("disk", "partition"):
        return
    if not devname:
        return
    # Virtual block devices are not something the user plugged in. systemd's
    # systemd-loop@ attaches optical media (and a VM's ISO) to /dev/loopN and
    # detaches it again on every sr0 change event, and zram/nbd/ram devices
    # come and go with services - each one toasted "Device connected/removed"
    # and offered a backup to the live stick's own NYXUS_SUXYN label.
    if os.path.basename(devname).startswith(_VIRTUAL_PREFIXES):
        return
    # Only things a person plugs in: USB storage and SD/MMC cards. Internal
    # disks change too (the installer partitioning /dev/vda, GNOME Disks,
    # a resize), and each of those toasted "Device connected/removed" by
    # the dozen (+38 waiting in the VM install test). udev's DEVPATH says
    # which bus the device hangs off; it is in the event header, so this
    # needs no extra property and no lookup.
    if devpath and "/usb" not in devpath and "/mmc" not in devpath:
        return
    title_bits = [b for b in (id_vendor, id_model) if b]
    title = " ".join(title_bits) if title_bits else devname
    if action == "add":
        usb_id = _normalize_usb_id(id_vendor_id, id_model_id) or _usb_id_from_sysfs(devpath)
        if usb_id and shieldd_has_usb_alert(usb_id):
            logger.info("add %s vendor=%r model=%r type=%s label=%r usb_id=%s (quiet: nyxus-shieldd open alert)",
                        devname, id_vendor, id_model, devtype, id_fs_label, usb_id)
        else:
            notify(f"Device connected: {title}",
                   f"{devname} ({devtype})", urgency="normal")
            logger.info("add %s vendor=%r model=%r type=%s label=%r",
                        devname, id_vendor, id_model, devtype, id_fs_label)
        if devtype == "partition" and id_fs_label:
            _offer_backup(id_fs_label)
    else:
        notify(f"Device removed: {title}",
               f"{devname} ({devtype})", urgency="low")
        logger.info("remove %s type=%s", devname, devtype)


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        raise SystemExit(0)
    except Exception as e:
        logger.exception("fatal: %s", e)
        raise
