#!/usr/bin/env python3
"""T-0035 (P1-8 part B, PRP-0028): the fixed-verb root helpers that replace every `pkexec sh -c` / `pkexec tee`.

Each helper runs for real (python3 -I) in TEST MODE (NYXUS_HELPER_TEST_ROOT): every path is under a scratch root and
every tool is a stand-in in <root>/usr/bin that records its argv and exits with a chosen code. Nothing touches /etc,
nothing is elevated.

  nyxus-logind-helper  lid A B C D        writes logind.conf.d/10-nyxus-lid.conf from its own template, HUPs logind
  nyxus-locale-helper  add NAME           enables "NAME UTF-8" (only if in SUPPORTED) in locale.gen, runs locale-gen
  nyxus-kernel-root    default KERNEL     finds the GRUB entry itself, rewrites GRUB_DEFAULT, runs grub-mkconfig
  nyxus-mac-root       mode M | once IF   NetworkManager snippet from a fixed table / ip+macchanger on one checked iface
  nyxus-secboot-root   enroll | sign-all  sbctl steps, stops at the first failure
  nyxus-usbguard-root                     write order (VER-0071): loosening writes the daemon conf BEFORE the rules

Also: the helpers share nyxus-usbguard-root's audited scaffold byte for byte; every new polkit action is auth_admin
(never _keep), names its helper and a verb the helper accepts, and is DTD-valid; the callers (SetPagePower,
SetPageLanguage, nyxus-kernel-switch, nyxus-mac-randomize, nyxus-secboot) use the helpers; and no `pkexec … sh -c`
or `pkexec tee` is left in quickshell/, bin/ or libexec/.

    python3 tests/test_p1_8b_helpers.py        exit 0 = PASS
"""
import importlib.machinery
import importlib.util
import os
import re
import shutil
import stat
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
LIBEXEC = os.path.join(REPO, "libexec")
ACTIONS = os.path.join(REPO, "polkit", "actions")
NEW = ("nyxus-logind-helper", "nyxus-locale-helper", "nyxus-kernel-root", "nyxus-mac-root", "nyxus-secboot-root")
POLICIES = {   # policy file -> (helper, {action id: verb})
    "com.nyxus.power.policy": ("nyxus-logind-helper", {"com.nyxus.power.lid": "lid"}),
    "com.nyxus.locale.policy": ("nyxus-locale-helper", {"com.nyxus.locale.add": "add"}),
    "com.nyxus.kernel.policy": ("nyxus-kernel-root", {"com.nyxus.kernel.default": "default"}),
    "com.nyxus.mac.policy": ("nyxus-mac-root", {"com.nyxus.mac.mode": "mode", "com.nyxus.mac.once": "once"}),
    "com.nyxus.secboot.policy": ("nyxus-secboot-root", {"com.nyxus.secboot.enroll": "enroll",
                                                        "com.nyxus.secboot.sign-all": "sign-all"}),
}
STUB = """#!/bin/sh
printf '%s\\n' "${0##*/} $*" >> "{root}/calls.log"
rc=0
if [ -f "{root}/rc.${0##*/}" ]; then read -r rc < "{root}/rc.${0##*/}"; fi
exit "$rc"
"""


class Root:
    """A scratch root with stand-in tools."""

    def __init__(self, tools):
        self.dir = tempfile.mkdtemp(prefix="p18b.")
        os.makedirs(self.p("/usr/bin"))
        for t in tools:
            self.stub(t)

    def p(self, path):
        return self.dir + path

    def stub(self, name, rc=0):
        path = self.p("/usr/bin/" + name)
        with open(path, "w") as f:
            f.write(STUB.replace("{root}", self.dir))
        os.chmod(path, 0o755)
        if rc:
            self.rc(name, rc)

    def rc(self, name, code):
        with open(self.p("/rc." + name), "w") as f:
            f.write("%d\n" % code)

    def write(self, path, text, mode=0o644):
        os.makedirs(os.path.dirname(self.p(path)), exist_ok=True)
        with open(self.p(path), "w") as f:
            f.write(text)
        os.chmod(self.p(path), mode)

    def read(self, path):
        with open(self.p(path)) as f:
            return f.read()

    def calls(self):
        try:
            with open(self.p("/calls.log")) as f:
                return [l.rstrip("\n") for l in f]
        except FileNotFoundError:
            return []

    def run(self, helper, *args):
        env = {"NYXUS_HELPER_TEST_ROOT": self.dir, "PATH": "/usr/bin:/bin", "LC_ALL": "C.UTF-8"}
        return subprocess.run([os.path.join(LIBEXEC, helper)] + list(args), env=env,
                              capture_output=True, text=True, timeout=60)

    def close(self):
        shutil.rmtree(self.dir, ignore_errors=True)


class Base(unittest.TestCase):
    TOOLS = ()

    def setUp(self):
        self.r = Root(self.TOOLS)

    def tearDown(self):
        self.r.close()

    def refused(self, res, code=2):
        self.assertEqual(res.returncode, code, res.stdout + res.stderr)


class Logind(Base):
    TOOLS = ("systemctl",)
    CONF = "/etc/systemd/logind.conf.d/10-nyxus-lid.conf"

    def test_writes_the_template_and_hups_logind(self):
        res = self.r.run("nyxus-logind-helper", "lid", "suspend", "lock", "ignore", "poweroff")
        self.assertEqual(res.returncode, 0, res.stderr)
        text = self.r.read(self.CONF)
        self.assertIn("[Login]\nHandleLidSwitch=suspend\nHandleLidSwitchExternalPower=lock\n"
                      "HandleLidSwitchDocked=ignore\nHandlePowerKey=poweroff\nIdleAction=ignore\n", text)
        self.assertTrue(text.startswith("# Nyxus Suxyn \u2014 lid-close and power-key policy\n"))
        self.assertEqual(stat.S_IMODE(os.stat(self.r.p(self.CONF)).st_mode), 0o644)
        self.assertEqual(self.r.calls(), ["systemctl kill -s HUP systemd-logind"])
        self.assertEqual([n for n in os.listdir(self.r.p("/etc/systemd/logind.conf.d"))], ["10-nyxus-lid.conf"],
                         "no temp file left")

    def test_refuses_anything_but_four_logind_actions(self):
        for args in (["lid", "suspend", "lock", "ignore"],                       # three
                     ["lid", "suspend", "lock", "ignore", "poweroff", "x"],      # five
                     ["set", "suspend", "lock", "ignore", "poweroff"],          # verb
                     ["lid", "suspend", "lock", "ignore", "poweroff\n[Login]\nKillUserProcesses=yes"],
                     ["lid", "suspend", "lock", "ignore", "Suspend"],
                     []):
            res = self.r.run("nyxus-logind-helper", *args)
            self.refused(res)
            self.assertFalse(os.path.exists(self.r.p(self.CONF)), args)
        self.assertEqual(self.r.calls(), [], "nothing signalled")

    def test_refuses_a_symlinked_target_or_directory(self):
        os.makedirs(self.r.p("/elsewhere"))
        os.makedirs(self.r.p("/etc/systemd"))
        os.symlink(self.r.p("/elsewhere"), self.r.p("/etc/systemd/logind.conf.d"))
        self.refused(self.r.run("nyxus-logind-helper", "lid", "suspend", "lock", "ignore", "poweroff"))
        os.unlink(self.r.p("/etc/systemd/logind.conf.d"))
        os.makedirs(self.r.p("/etc/systemd/logind.conf.d"))
        os.symlink(self.r.p("/elsewhere/x"), self.r.p(self.CONF))
        self.refused(self.r.run("nyxus-logind-helper", "lid", "suspend", "lock", "ignore", "poweroff"))
        self.assertEqual(os.listdir(self.r.p("/elsewhere")), [])

    def test_written_but_logind_not_told_is_exit_5(self):
        self.r.rc("systemctl", 1)
        res = self.r.run("nyxus-logind-helper", "lid", "lock", "lock", "lock", "ignore")
        self.assertEqual(res.returncode, 5, res.stderr)
        self.assertIn("HandlePowerKey=ignore", self.r.read(self.CONF))


class Locale(Base):
    TOOLS = ("locale-gen",)
    SUPPORTED = "en_US.UTF-8 UTF-8\nen_US ISO-8859-1\nde_DE.UTF-8 UTF-8\nfr_FR.UTF-8 UTF-8\nsr_RS@latin UTF-8\n"

    def setUp(self):
        super().setUp()
        self.r.write("/usr/share/i18n/SUPPORTED", self.SUPPORTED)

    def test_uncomments_in_place_keeps_mode_and_generates(self):
        self.r.write("/etc/locale.gen", "# header\n#de_DE.UTF-8 UTF-8\nen_US.UTF-8 UTF-8\n", 0o640)
        res = self.r.run("nyxus-locale-helper", "add", "de_DE.UTF-8")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.r.read("/etc/locale.gen"), "# header\nde_DE.UTF-8 UTF-8\nen_US.UTF-8 UTF-8\n")
        self.assertEqual(stat.S_IMODE(os.stat(self.r.p("/etc/locale.gen")).st_mode), 0o640)
        self.assertEqual(self.r.calls(), ["locale-gen "])

    def test_appends_once_even_without_a_trailing_newline(self):
        self.r.write("/etc/locale.gen", "en_US.UTF-8 UTF-8")
        self.assertEqual(self.r.run("nyxus-locale-helper", "add", "fr_FR.UTF-8").returncode, 0)
        self.assertEqual(self.r.read("/etc/locale.gen"), "en_US.UTF-8 UTF-8\nfr_FR.UTF-8 UTF-8\n")
        self.assertEqual(self.r.run("nyxus-locale-helper", "add", "fr_FR.UTF-8").returncode, 0)
        self.assertEqual(self.r.read("/etc/locale.gen"), "en_US.UTF-8 UTF-8\nfr_FR.UTF-8 UTF-8\n",
                         "already enabled: the file is not touched")
        self.assertEqual(self.r.calls(), ["locale-gen ", "locale-gen "], "generated both times")

    def test_refuses_what_supported_does_not_list(self):
        self.r.write("/etc/locale.gen", "en_US.UTF-8 UTF-8\n")
        for name in ("xx_XX.UTF-8", "en_US", "de_DE.UTF-8 UTF-8\nevil", "../../etc/shadow", "C.UTF-8", ""):
            self.refused(self.r.run("nyxus-locale-helper", "add", name))
        self.refused(self.r.run("nyxus-locale-helper", "append", "de_DE.UTF-8"))
        self.refused(self.r.run("nyxus-locale-helper", "add", "de_DE.UTF-8", "extra"))
        self.assertEqual(self.r.read("/etc/locale.gen"), "en_US.UTF-8 UTF-8\n")
        self.assertEqual(self.r.calls(), [], "locale-gen never ran")

    def test_locale_gen_failure_is_exit_6_with_the_line_kept(self):
        self.r.write("/etc/locale.gen", "")
        self.r.rc("locale-gen", 1)
        res = self.r.run("nyxus-locale-helper", "add", "de_DE.UTF-8")
        self.assertEqual(res.returncode, 6, res.stderr)
        self.assertIn("de_DE.UTF-8 UTF-8", self.r.read("/etc/locale.gen"))

    def test_symlinked_locale_gen_is_refused(self):
        self.r.write("/elsewhere", "x\n")
        os.makedirs(self.r.p("/etc"))
        os.symlink(self.r.p("/elsewhere"), self.r.p("/etc/locale.gen"))
        self.refused(self.r.run("nyxus-locale-helper", "add", "de_DE.UTF-8"))
        self.assertEqual(self.r.read("/elsewhere"), "x\n")


GRUB_CFG = """### BEGIN /etc/grub.d/10_linux ###
menuentry 'Arch Linux, with Linux linux-kage-ryu' --class arch {
}
submenu 'Advanced options for Arch Linux' {
	menuentry 'Arch Linux, with Linux linux-kage-ryu (fallback initramfs)' {
	}
	menuentry 'Arch Linux, with Linux linux' --class arch {
	}
	menuentry 'Arch Linux, with Linux linux (fallback initramfs)' {
	}
}
"""


class Kernel(Base):
    TOOLS = ("pacman", "grub-mkconfig")

    def setUp(self):
        super().setUp()
        self.r.write("/boot/grub/grub.cfg", GRUB_CFG)
        self.r.write("/etc/default/grub", 'GRUB_DEFAULT=0\nGRUB_TIMEOUT=5\n')

    def test_kage_entry_backup_once_and_mkconfig(self):
        res = self.r.run("nyxus-kernel-root", "default", "linux-kage-ryu")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.r.read("/etc/default/grub"),
                         'GRUB_TIMEOUT=5\nGRUB_DEFAULT="Arch Linux, with Linux linux-kage-ryu"\n')
        self.assertEqual(self.r.read("/etc/default/grub.bak.nyxus"), 'GRUB_DEFAULT=0\nGRUB_TIMEOUT=5\n')
        self.assertEqual(self.r.calls(), ["pacman -Q linux-kage-ryu",
                                          "grub-mkconfig -o %s/boot/grub/grub.cfg" % self.r.dir])
        self.assertEqual(self.r.run("nyxus-kernel-root", "default", "linux").returncode, 0)
        self.assertIn('GRUB_DEFAULT="Arch Linux, with Linux linux"\n', self.r.read("/etc/default/grub"))
        self.assertEqual(self.r.read("/etc/default/grub.bak.nyxus"), 'GRUB_DEFAULT=0\nGRUB_TIMEOUT=5\n',
                         "the first backup is kept, never overwritten")

    def test_stock_prefers_a_rescue_title(self):
        self.r.write("/boot/grub/grub.cfg", GRUB_CFG + "menuentry 'Stock rescue linux' {\n}\n")
        self.assertEqual(self.r.run("nyxus-kernel-root", "default", "linux").returncode, 0)
        self.assertIn('GRUB_DEFAULT="Stock rescue linux"', self.r.read("/etc/default/grub"))

    def test_refusals(self):
        self.refused(self.r.run("nyxus-kernel-root", "default", "linux-zen"))
        self.refused(self.r.run("nyxus-kernel-root", "default", 'linux"; reboot; "'))
        self.refused(self.r.run("nyxus-kernel-root", "set", "linux"))
        self.r.rc("pacman", 1)
        self.refused(self.r.run("nyxus-kernel-root", "default", "linux"), 3)
        self.r.rc("pacman", 0)
        self.r.write("/boot/grub/grub.cfg", "menuentry 'Arch $(reboot) linux-kage-ryu' {\n}\n")
        self.refused(self.r.run("nyxus-kernel-root", "default", "linux-kage-ryu"))
        self.r.write("/boot/grub/grub.cfg", "menuentry 'Arch Linux, with Linux linux' {\n}\n")
        self.refused(self.r.run("nyxus-kernel-root", "default", "linux-kage-ryu"), 3)
        self.assertEqual(self.r.read("/etc/default/grub"), 'GRUB_DEFAULT=0\nGRUB_TIMEOUT=5\n', "never written")
        self.assertNotIn("grub-mkconfig", " ".join(self.r.calls()))


def old_mac_bodies():
    """The three NetworkManager bodies the user-side script built before T-0035 (git HEAD~ or HEAD)."""
    src = ""
    for rev in ("HEAD",):
        p = subprocess.run(["git", "-C", REPO, "show", rev + ":bin/nyxus-mac-randomize"], capture_output=True, text=True)
        if p.returncode == 0 and "<<'NM'" in p.stdout:
            src = p.stdout
    found = re.findall(r"    (off|perscan|always)\)\n      body=\"\$\(cat <<'NM'\n(.*?)\nNM\n", src, re.S)
    return {k: v + "\n" for k, v in found}


class Mac(Base):
    TOOLS = ("systemctl", "ip", "macchanger")
    OV = "/etc/NetworkManager/conf.d/zz-nyxus-mac.conf"

    def setUp(self):
        super().setUp()
        os.makedirs(self.r.p("/etc/NetworkManager/conf.d"))
        os.makedirs(self.r.p("/sys/class/net/wlan0"))

    def test_mode_writes_the_table_and_reloads(self):
        res = self.r.run("nyxus-mac-root", "mode", "always")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("wifi.cloned-mac-address=random\n", self.r.read(self.OV))
        self.assertEqual(self.r.calls(), ["systemctl reload NetworkManager"])

    def test_bodies_are_the_ones_the_script_used_to_write(self):
        old = old_mac_bodies()
        if not old:
            self.skipTest("git HEAD no longer has the old heredocs (already landed)")
        for mode, body in old.items():
            self.assertEqual(self.r.run("nyxus-mac-root", "mode", mode).returncode, 0)
            self.assertEqual(self.r.read(self.OV), body, mode)

    def test_reload_falls_back_to_restart_then_exit_5(self):
        self.r.rc("systemctl", 1)
        res = self.r.run("nyxus-mac-root", "mode", "off")
        self.assertEqual(res.returncode, 5, res.stderr)
        self.assertEqual(self.r.calls(), ["systemctl reload NetworkManager", "systemctl restart NetworkManager"])

    def test_once_runs_down_randomise_up(self):
        res = self.r.run("nyxus-mac-root", "once", "wlan0")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.r.calls(), ["ip link set dev wlan0 down", "macchanger -r wlan0", "ip link set dev wlan0 up"])

    def test_once_brings_the_link_back_up_when_macchanger_fails(self):
        self.r.rc("macchanger", 1)
        self.assertEqual(self.r.run("nyxus-mac-root", "once", "wlan0").returncode, 6)
        self.assertEqual(self.r.calls()[-1], "ip link set dev wlan0 up")

    def test_refusals(self):
        for args in (["once", "wl;an0"], ["once", "eth9"], ["once", "../wlan0"], ["once", ".."],
                     ["once", "a" * 16], ["mode", "sometimes"], ["mode"], ["set", "off"]):
            self.refused(self.r.run("nyxus-mac-root", *args))
        self.assertEqual(self.r.calls(), [])
        self.assertFalse(os.path.exists(self.r.p(self.OV)))


class Secboot(Base):
    TOOLS = ("sbctl",)

    def test_enroll_runs_three_steps_in_order(self):
        res = self.r.run("nyxus-secboot-root", "enroll")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.r.calls(), ["sbctl create-keys", "sbctl enroll-keys --microsoft", "sbctl sign-all"])

    def test_stops_at_the_first_failure(self):
        script = self.r.p("/usr/bin/sbctl")
        with open(script, "w") as f:
            f.write('#!/bin/sh\nprintf \'%%s\\n\' "sbctl $*" >> "%s/calls.log"\n[ "$1" = enroll-keys ] && exit 1\nexit 0\n'
                    % self.r.dir)
        res = self.r.run("nyxus-secboot-root", "enroll")
        self.assertEqual(res.returncode, 6)
        self.assertEqual(self.r.calls(), ["sbctl create-keys", "sbctl enroll-keys --microsoft"], "sign-all never ran")

    def test_sign_all_and_refusals(self):
        self.assertEqual(self.r.run("nyxus-secboot-root", "sign-all").returncode, 0)
        self.assertEqual(self.r.calls(), ["sbctl sign-all"])
        for args in (["reset"], ["enroll", "--yes-this-is-dangerous"], [], ["sign-all", "/boot/x"]):
            self.refused(self.r.run("nyxus-secboot-root", *args))
        os.unlink(self.r.p("/usr/bin/sbctl"))
        self.refused(self.r.run("nyxus-secboot-root", "sign-all"), 3)


class UsbguardWriteOrder(unittest.TestCase):
    """VER-0071: the half-written pair is never stricter than both ends."""

    def order_for(self, mode):
        root = tempfile.mkdtemp(prefix="p18b-ug.")
        self.addCleanup(shutil.rmtree, root, True)
        os.makedirs(root + "/etc/usbguard")
        os.makedirs(root + "/usr/bin")
        with open(root + "/etc/usbguard/usbguard-daemon.conf", "w") as f:
            f.write("InsertedDevicePolicy=apply-policy\nImplicitPolicyTarget=block\n")
        with open(root + "/etc/usbguard/rules.conf", "w") as f:
            f.write('allow id 1d6b:0002 name "hub"\n')
        for tool, body in (("usbguard", '#!/bin/sh\n[ "$1" = generate-policy ] && echo \'allow id 1d6b:0002 serial "x" name "hub" hash "h" with-interface 09:00:00\'\nexit 0\n'),
                           ("systemctl", "#!/bin/sh\nexit 3\n")):
            with open(root + "/usr/bin/" + tool, "w") as f:
                f.write(body)
            os.chmod(root + "/usr/bin/" + tool, 0o755)
        old = os.environ.get("NYXUS_HELPER_TEST_ROOT")
        os.environ["NYXUS_HELPER_TEST_ROOT"] = root
        try:
            loader = importlib.machinery.SourceFileLoader("ugroot_%s" % mode, os.path.join(LIBEXEC, "nyxus-usbguard-root"))
            spec = importlib.util.spec_from_loader(loader.name, loader)
            mod = importlib.util.module_from_spec(spec)
            loader.exec_module(mod)
        finally:
            if old is None:
                os.environ.pop("NYXUS_HELPER_TEST_ROOT")
            else:
                os.environ["NYXUS_HELPER_TEST_ROOT"] = old
        order = []
        real = mod.write_atomic

        def spy(path, text, m, like=None):
            order.append(os.path.basename(path))
            return real(path, text, m, like)
        mod.write_atomic = spy
        self.assertEqual(mod.main([mode]), 0)
        return order

    def test_loosening_writes_the_conf_first(self):
        for mode in ("permissive", "audit"):
            self.assertEqual(self.order_for(mode), ["usbguard-daemon.conf", "rules.conf"], mode)

    def test_tightening_writes_the_rules_first(self):
        self.assertEqual(self.order_for("lockdown"), ["rules.conf", "usbguard-daemon.conf"])


def scaffold(text):
    a = text.index("def _real_root():")
    b = text.index("\n\n\ndef ", text.index("def write_atomic("))
    return text[a:b]


class Shape(unittest.TestCase):
    def test_helpers_share_the_audited_scaffold(self):
        with open(os.path.join(LIBEXEC, "nyxus-usbguard-root")) as f:
            ref = scaffold(f.read())
        for h in NEW:
            path = os.path.join(LIBEXEC, h)
            with open(path) as f:
                text = f.read()
            self.assertTrue(text.startswith("#!/usr/bin/python3 -I\n"), h)
            self.assertEqual(stat.S_IMODE(os.stat(path).st_mode), 0o755, h)
            self.assertEqual(scaffold(text), ref, h + ": scaffold differs from nyxus-usbguard-root's")
            self.assertIn("self_check()\n    os.umask(0o022)", text, h)
            self.assertNotIn("shell=True", text, h)

    def test_policies(self):
        dtd = "/usr/share/polkit-1/policyconfig-1.dtd"
        for fn, (helper, verbs) in POLICIES.items():
            path = os.path.join(ACTIONS, fn)
            with open(path) as f:
                raw = f.read()
            self.assertNotIn("auth_admin_keep", raw, fn)
            acts = {a.get("id"): a for a in ET.parse(path).getroot().findall("action")}
            self.assertEqual(set(acts), set(verbs), fn)
            for aid, a in acts.items():
                d = a.find("defaults")
                self.assertEqual([d.find(k).text for k in ("allow_any", "allow_inactive", "allow_active")],
                                 ["auth_admin"] * 3, aid)
                ann = {x.get("key"): x.text for x in a.findall("annotate")}
                self.assertEqual(ann["org.freedesktop.policykit.exec.path"], "/usr/local/libexec/" + helper, aid)
                self.assertEqual(ann["org.freedesktop.policykit.exec.argv1"], verbs[aid], aid)
            if shutil.which("xmllint") and os.path.exists(dtd):
                p = subprocess.run(["xmllint", "--nonet", "--noout", "--dtdvalid", dtd, path],
                                   capture_output=True, text=True)
                self.assertEqual(p.returncode, 0, fn + ": " + p.stderr)


def code_only(text, comment):
    return "\n".join(l for l in text.split("\n") if not l.lstrip().startswith(comment))


class Callers(unittest.TestCase):
    def read(self, rel):
        with open(os.path.join(REPO, rel)) as f:
            return f.read()

    def test_settings_pages_use_the_helpers(self):
        power = code_only(self.read("quickshell/SetPagePower.qml"), "//")
        self.assertIn('"/usr/bin/pkexec", "/usr/local/libexec/nyxus-logind-helper", "lid"].concat(lidWriter.values)', power)
        self.assertNotIn("fileText", power)
        self.assertIn("[ -x /usr/local/libexec/nyxus-logind-helper ]", power, "no helper: the control says why it is off")
        lang = code_only(self.read("quickshell/SetPageLanguage.qml"), "//")
        self.assertIn('"/usr/bin/pkexec", "/usr/local/libexec/nyxus-locale-helper", "add", genRun.name]', lang)
        self.assertNotIn("genAppend", lang)
        self.assertNotIn('"tee"', lang)

    def test_bin_scripts_use_the_helpers(self):
        want = {"bin/nyxus-kernel-switch": ['/usr/bin/pkexec /usr/local/libexec/nyxus-kernel-root default "${target}"'],
                "bin/nyxus-mac-randomize": ['/usr/bin/pkexec /usr/local/libexec/nyxus-mac-root mode "${mode}"',
                                            '/usr/bin/pkexec /usr/local/libexec/nyxus-mac-root once "${iface}"'],
                "bin/nyxus-secboot": ["/usr/bin/pkexec /usr/local/libexec/nyxus-secboot-root enroll",
                                      "/usr/bin/pkexec /usr/local/libexec/nyxus-secboot-root sign-all"]}
        for rel, needles in want.items():
            text = self.read(rel)
            for n in needles:
                self.assertIn(n, text, rel)
            p = subprocess.run(["bash", "-n", os.path.join(REPO, rel)], capture_output=True, text=True)
            self.assertEqual(p.returncode, 0, rel + p.stderr)

    def test_no_pkexec_shell_or_tee_left(self):
        # pkexec running sh / tee / sbctl as ITS program: `pkexec /usr/bin/sh -c`, `"pkexec", "tee", "-a"`,
        # `"/usr/bin/pkexec", "/usr/bin/tee", real` ... but not a message such as "pkexec tee failed".
        bad = re.compile(r"""pkexec["',\s]+(/usr/bin/|/bin/)?(sh|tee)(\s+-|\s+/|["']\s*,|\s+["$])"""
                         r"""|pkexec["',\s]+(/usr/bin/)?sbctl\b""")
        for probe in ('printf x | /usr/bin/pkexec /usr/bin/sh -c \'', '"/usr/bin/pkexec", "sh", "-c",',
                      '"/usr/bin/pkexec", "tee", "-a", "/etc/locale.gen"]', '/usr/bin/pkexec /usr/bin/sbctl sign-all'):
            self.assertTrue(bad.search(probe), probe)
        self.assertFalse(bad.search('err = "pkexec tee failed"'))
        hits = []
        for top in ("quickshell", "bin", "libexec"):
            for root, dirs, files in os.walk(os.path.join(REPO, top)):
                dirs[:] = [d for d in dirs if d not in ("tests", "i18n", "__pycache__")]
                for name in files:
                    path = os.path.join(root, name)
                    try:
                        with open(path, encoding="utf-8") as f:
                            text = f.read()
                    except (UnicodeDecodeError, OSError):
                        continue
                    if text.startswith("#!/usr/bin/python3") and '"""' in text:       # the helpers' docstrings
                        text = text.split('"""', 2)[2]
                    for i, line in enumerate(text.split("\n"), 1):
                        s = line.lstrip()
                        if s.startswith(("#", "//")):
                            continue
                        if bad.search(line):
                            hits.append("%s:%d: %s" % (os.path.relpath(path, REPO), i, s[:100]))
        # Known, outside T-0035's globs, filed as PRP-0040 (one line, matched by content, not line number).
        known = [h for h in hits if h.startswith("quickshell/hardware-io.py:")
                 and h.endswith('["/usr/bin/pkexec", "/usr/bin/tee", real],')]
        self.assertLessEqual(len(known), 1)
        self.assertEqual([h for h in hits if h not in known], [])


if __name__ == "__main__":
    unittest.main(verbosity=1)
