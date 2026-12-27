#!/usr/bin/env python3
"""T-0137 (PRP-0233, W1-11): the right-click power menu locks before it suspends and asks nyxus-hibernate before it
hibernates; and after a kernel update nothing hibernates until the restart, the lid included.

Everything runs with stand-ins for systemctl, busctl, hyprctl and notify-send first on PATH, and a scratch /run.
"""
import json, os, pathlib, re, shutil, struct, subprocess, sys, tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
ROOTFS = REPO / "iso-builder/profile/airootfs"
MENU = (REPO / "bin/nyxus-context-menu.sh").read_text(encoding="utf-8")
HOLD = ROOTFS / "usr/local/bin/nyxus-hibernate-hold"
HOOK = ROOTFS / "usr/share/libalpm/hooks/95-nyxus-hibernate-hold.hook"
TMP = pathlib.Path(tempfile.mkdtemp(prefix="t0137-sleep-", dir=os.environ.get("TMPDIR")))
BIN = TMP / "bin"
BIN.mkdir()
LOG = TMP / "log"
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"))
    bad += 0 if cond else 1


def tool(name, body):
    (BIN / name).write_text("#!/bin/bash\n" + body + "\n")
    (BIN / name).chmod(0o755)


def log():
    t = LOG.read_text().splitlines() if LOG.exists() else []
    LOG.unlink(missing_ok=True)
    return t


for n in ("systemctl", "notify-send", "loginctl"):
    tool(n, f'echo "{n} $*" >> {LOG}')

# ── the menu ────────────────────────────────────────────────────────────────────
fns = "".join(m.group(0) for m in re.finditer(r"(?ms)^_(?:lock_then_suspend|hibernate)\(\) \{.*?^\}\n", MENU))
case = re.search(r'(?ms)^        case "\$p" in\n          \*Suspend\).*?^        esac\n', MENU).group(0)


def menu(choice):
    r = subprocess.run(["bash", "-c", f"set -euo pipefail\n{fns}\nf() {{\nlocal p={choice!r}\n{case}}}\nf"],
                       env={"PATH": f"{BIN}:/usr/bin:/bin", "HOME": str(TMP)}, capture_output=True, text=True, timeout=30)
    return r.returncode, log()


tool("hyprctl", f'[ "$1" = locked ] && {{ [ -e {TMP}/locked ] && echo true || echo false; }}')
tool("nyxus-lock-guard", f'echo "lock $*" >> {LOG}; sleep 0.4; echo locked >> {LOG}; touch {TMP}/locked; sleep 1')
rc, did = menu(" Suspend")
ok(rc == 0 and did == ["lock --now", "locked", "systemctl suspend"], "Suspend: locks, waits until the screen is locked, then sleeps", did)
(TMP / "locked").unlink(missing_ok=True)
tool("nyxus-lock-guard", "exit 1")
rc, did = menu(" Suspend")
ok(rc == 0 and did == ["systemctl suspend"], "a lock that dies does not keep the computer awake", did)
tool("nyxus-hibernate", f'echo "nyxus-hibernate $*" >> {LOG}')
rc, did = menu(" Hibernate")
ok(rc == 0 and did == ["nyxus-hibernate now"], "Hibernate: goes through nyxus-hibernate, which checks the kernel first", did)
tool("nyxus-hibernate", 'echo "nyxus-hibernate: not hibernating: a system update installed a new kernel. Restart the computer first" >&2; exit 1')
rc, did = menu(" Hibernate")
ok(rc == 0 and did == ["notify-send -u critical Hibernate not hibernating: a system update installed a new kernel. Restart the computer first"],
   "and says why when it does not", did)

# ── the hold after a kernel update ──────────────────────────────────────────────
hook = HOOK.read_text() if HOOK.is_file() else ""
ok("Target = usr/lib/modules/*/vmlinuz" in hook and "Exec = /usr/local/bin/nyxus-hibernate-hold --hook" in hook and "When = PostTransaction" in hook,
   "a kernel package change starts it")
if not HOLD.is_file():
    ok(False, "nyxus-hibernate-hold is in the image")
    shutil.rmtree(TMP)
    sys.exit(1)
ok(os.access(HOLD, os.X_OK) and (HOOK.name > "90-mkinitcpio-install.hook"), "after the new kernel is in /boot")
RUN, MOD, BOOT = TMP / "run", TMP / "modules", TMP / "boot"
SLEEP, LOGIND = RUN / "systemd/sleep.conf.d/90-nyxus-kernel.conf", RUN / "systemd/logind.conf.d/90-nyxus-kernel.conf"
(RUN / "systemd/system").mkdir(parents=True)
BOOT.mkdir()
OLD, NEW = "7.3.8-arch1-1", "7.3.9-arch1-1"
keys = {}


def kernel(*installed):
    shutil.rmtree(MOD, ignore_errors=True)
    for v in installed:
        (MOD / v).mkdir(parents=True)
        (MOD / v / "pkgbase").write_text("linux\n")
    img = bytearray(1024)                    # x86 boot protocol: the version text is where 0x20E points
    img[0x202:0x206] = b"HdrS"
    img[0x20E:0x210] = struct.pack("<H", 0x100)
    v = installed[-1].encode() + b" (builder) #1\0"
    img[0x300:0x300 + len(v)] = v
    (BOOT / "vmlinuz-linux").write_bytes(img)


def hold(chroot=False, logind=None, how="--hook"):
    keys.update(logind or {})
    tool("busctl", 'case "${@: -1}" in ' + " ".join(f"{k}) echo 's \"{v}\"' ;;" for k, v in keys.items()) + " *) echo 's \"ignore\"' ;; esac")
    tool("systemd-detect-virt", "exit " + ("0" if chroot else "1"))
    r = subprocess.run([str(HOLD), how], capture_output=True, text=True, timeout=30,
                       env={"PATH": f"{BIN}:/usr/bin:/bin", "NYXUS_HOLD_RUN": str(RUN), "NYXUS_HOLD_LIB": str(REPO / "bin/nyxus-hibernate"),
                            "NYXUS_HOLD_KERNEL": OLD, "NYXUS_HIB_MODULES": str(MOD), "NYXUS_HIB_BOOT": str(BOOT)})
    return r.returncode, r.stdout + r.stderr, log()


LID = {"HandleLidSwitch": "suspend-then-hibernate", "HandleLidSwitchExternalPower": "ignore", "HandlePowerKey": "poweroff", "HandleHibernateKey": "hibernate"}
kernel(OLD)
rc, out, did = hold(logind=LID)
ok(rc == 0 and not SLEEP.exists() and not LOGIND.exists() and did == [], "the same kernel again: nothing is held", out)
kernel(NEW)
rc, out, did = hold()
sleep = SLEEP.read_text() if SLEEP.exists() else ""
ok(rc == 0 and all(f"\n{k}=no\n" in sleep for k in ("AllowHibernation", "AllowHybridSleep", "AllowSuspendThenHibernate")), "a new kernel: systemd itself refuses to hibernate", sleep + out)
setting = lambda: [ln for ln in (LOGIND.read_text() if LOGIND.exists() else "").splitlines() if "=" in ln and not ln.startswith("#")]
was = lambda: sorted(ln for ln in (LOGIND.read_text() if LOGIND.exists() else "").splitlines() if ln.startswith("# was "))
got = setting()
WAS = ["# was HandleHibernateKey=hibernate", "# was HandleLidSwitch=suspend-then-hibernate"]
ok(was() == WAS, "and what they are set to is written down for Settings", was())
ok(sorted(got) == ["HandleHibernateKey=suspend", "HandleLidSwitch=suspend"], "a lid that would hibernate suspends; the other keys keep their action", got)
ok(did == ["systemctl kill -s HUP systemd-logind"], "logind is told", did)
rc, out, did = hold(logind={"HandleLidSwitch": "suspend", "HandleHibernateKey": "suspend"})
ok(sorted(setting()) == sorted(got) and was() == WAS, "a second update of the same session keeps the lid held, and what it is set to", LOGIND.read_text())
kernel(OLD)
rc, out, did = hold()
ok(rc == 0 and not SLEEP.exists() and not LOGIND.exists() and len(did) == 1, "going back to the running kernel lifts it", out)
# VER-0322: an update that is killed before its last hooks
before = HOOK.with_name("94-nyxus-hibernate-hold-before.hook")
pre = before.read_text() if before.is_file() else ""
trigger = lambda t: t[t.index("[Trigger]"):t.index("[Action]")] if "[Action]" in t else t
ok("When = PreTransaction" in pre and "Exec = /usr/local/bin/nyxus-hibernate-hold --before" in pre and trigger(pre) == trigger(hook), "the same package change starts the first half, before any file changes")
rc, out, did = hold(logind=LID, how="--before")
ok(rc == 0 and SLEEP.exists() and was() == WAS and sorted(setting()) == sorted(got) and len(did) == 1, "it holds although the running kernel is still the installed one", out)
kernel(NEW)                                  # killed here: no hook ran after this
HELD = {"HandleLidSwitch": "suspend", "HandleHibernateKey": "suspend"}
rc, out, did = hold(logind=HELD)
ok(rc == 0 and "a system update is changing" not in SLEEP.read_text() and OLD in SLEEP.read_text() and was() == WAS, "an update that ends well keeps holding, and says why", SLEEP.read_text())
kernel(OLD)
hold(how="--before", logind=HELD); rc, out, did = hold()
ok(rc == 0 and not SLEEP.exists() and not LOGIND.exists(), "the same kernel once more (a reinstall): held, then open again", out)
hold(chroot=True, how="--before", logind=LID)
ok(not SLEEP.exists() and not LOGIND.exists(), "in a chroot the first half does nothing either")
ok(subprocess.run([str(HOLD), "--other"], env={"PATH": "/usr/bin:/bin", "NYXUS_HOLD_RUN": str(RUN)}, capture_output=True).returncode == 2, "it takes no other word")

# ── Settings > Power while it is held (VER-0322 S4) ─────────────────────────────
PAGE = (REPO / "quickshell/SetPagePower.qml").read_text(encoding="utf-8")
cut = lambda n: re.search(rf"(?ms)^    (function {n}\(.*?^    \}})$", PAGE).group(1)
probe = "".join(re.findall(r"'((?:[^'\\]|\\.)*)'", re.search(r'(?s)id: logindProbe.*?command: \["sh", "-c",(.*?)\]\n', PAGE).group(1))).replace("\\n", "\n")
kernel(NEW)
hold(logind=LID)
tool("busctl", """case "${@: -1}" in HandleLidSwitch) echo 's "suspend"' ;; HandleLidSwitch*) echo 's "ignore"' ;; HandlePowerKey) echo 's "poweroff"' ;; *) echo 's "yes"' ;; esac""")
lidfile = TMP / "10-nyxus-lid.conf"


def asked():
    r = subprocess.run(["sh", "-c", probe.replace("/run/systemd", str(RUN / "systemd")).replace("/etc/systemd/logind.conf.d/10-nyxus-lid.conf", str(lidfile))],
                       env={"PATH": f"{BIN}:/usr/bin:/bin"}, capture_output=True, text=True)
    return r.stdout.replace("NOPKEXEC\n", "")


def page(steps):
    """[text of the probe] reads, [key, value] picks. After each: the four rows, what is written, the note's kind."""
    js = ("const qsTr = s => s, Bus = {logindPolicyChanged() {}}, lidWriter = {};\n"
          "const page = {lidCanWrite: true, lidWant: null, logindHeld: {}, logindKnown: ['ignore','poweroff','suspend','hibernate','suspend-then-hibernate','lock']};\n"
          + cut("parseLogind") + "\n" + cut("setLogind") + f"\nconst out = [];\nfor (const s of {json.dumps(steps)}) {{ lidWriter.values = null; "
          "if (s.length === 1) parseLogind(s[0]); else setLogind(s[0], s[1]);\n"
          "out.push([page.lidBattery, page.lidAc, page.lidDocked, page.powerKey, lidWriter.values, page.logindNoteKind]); }\nconsole.log(JSON.stringify(out));")
    r = subprocess.run(["node", "-e", js], capture_output=True, text=True)
    return json.loads(r.stdout) if r.returncode == 0 else [[r.stderr[-400:]] + [None] * 5] * len(steps)


STH = "suspend-then-hibernate"
t = asked()
ok(f"HELD HandleLidSwitch={STH}" in t, "the page asks what is held", t)
g = page([[t], ["HandlePowerKey", "lock"], [t.replace('HandlePowerKey s "poweroff"', 'HandlePowerKey s "lock"')]])
ok(g[0][:4] == [STH, "ignore", "ignore", "poweroff"], "it shows what the lid is set to", g[0])
ok(g[1][4] == [STH, "ignore", "ignore", "lock"], "another key is changed: the lid's own setting is written with it, not the hold's", g[1])
ok(g[2][5] == "ok" and g[2][0] == STH, "logind confirms that key: applied", g[2])
lidfile.write_text("[Login]\nHandleLidSwitch=lock\nHandleLidSwitchExternalPower=ignore\nHandleLidSwitchDocked=ignore\nHandlePowerKey=poweroff\n")
g = page([[t], ["HandleLidSwitch", "lock"], [asked()], ["HandlePowerKey", "lock"]])
ok(g[1][4] == ["lock", "ignore", "ignore", "poweroff"] and g[2][5] == "warn", "the held lid itself is changed: saved, and it says that it starts after the restart", g[1:3])
ok(g[2][0] == "lock" and g[3][4] == ["lock", "ignore", "ignore", "lock"], "and the next change keeps the new choice, not the old one", g[2:])
g = page([[t.split("HELD")[0] + "FILE\n"], ["HandlePowerKey", "lock"]])
ok(g[1][4] == ["suspend", "ignore", "ignore", "lock"], "with nothing held it writes what logind reports, as before", g)
for f in (SLEEP, LOGIND):
    f.unlink()
log()
rc, out, did = hold(chroot=True)
ok(rc == 0 and not SLEEP.exists() and did == [], "in a chroot (the bake, the installer) it does nothing", out)
(RUN / "archiso").mkdir()
rc, out, did = hold()
ok(rc == 0 and not SLEEP.exists() and did == [], "on the live stick it does nothing", out)
(RUN / "archiso").rmdir()
if shutil.which("systemd-analyze"):
    hold(logind=LID)
    etc = TMP / "root/etc/systemd"
    (etc / "sleep.conf.d").mkdir(parents=True); (etc / "logind.conf.d").mkdir()
    shutil.copy(SLEEP, etc / "sleep.conf.d"); shutil.copy(LOGIND, etc / "logind.conf.d")
    for n in ("sleep", "logind"):
        r = subprocess.run(["systemd-analyze", f"--root={TMP}/root", "cat-config", f"systemd/{n}.conf"], capture_output=True, text=True)
        ok(r.returncode == 0 and "90-nyxus-kernel.conf" in r.stdout, f"systemd finds the {n} file under that name", r.stdout[-300:] + r.stderr)
shutil.rmtree(TMP)
print(f"\n{bad} failed" if bad else "\nall passed")
sys.exit(1 if bad else 0)
