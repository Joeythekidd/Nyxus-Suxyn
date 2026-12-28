#!/usr/bin/env python3
"""T-0009 (P0-7e): the installer's "Encrypt system" box, and bin/nyxus-secureboot.

Encryption: the box may only be on while everything behind it is there, so each part is pinned. A ticked box with one
part missing is a computer that does not start. Hibernation has to name the DECRYPTED file system.

nyxus-secureboot runs here for real, as a normal user, on a made-up computer: a folder tree (NYXUS_SECUREBOOT_ROOT) and
stand-ins for sbctl, grub-install and efibootmgr that write down what they are asked to do. Nothing on this machine is
read or changed. What real firmware and real GRUB do with the result is tried in QEMU (see the T-0009 submission).
"""
import hashlib, json, os, pathlib, re, shutil, struct, subprocess, sys, tempfile

import yaml

REPO = pathlib.Path(__file__).resolve().parent.parent
CAL = REPO / "iso-builder/profile/airootfs/etc/calamares"
TOOL = REPO / "bin/nyxus-secureboot"
GUID = "8be4df61-93ca-11d2-aa0d-00e098032b8c"
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"))
    if not cond:
        bad += 1


def conf(name):
    return yaml.safe_load((CAL / name).read_text(encoding="utf-8"))


# ── the box and what is behind it ─────────────────────────────────────────────
part = conf("modules/partition.conf")
ok(part.get("enableLuksAutomatedPartitioning") is True, "partition.conf: Encrypt system is on offer")
ok(part.get("luksGeneration") == "luks2", "partition.conf: LUKS2", part.get("luksGeneration"))
ok(part.get("preCheckEncryption") is True, "the box starts ticked (T-0307); unticking it is still possible")
# A swap PARTITION would be a second LUKS container that busybox `encrypt` never opens: resume could not find the image.
ok(part.get("userSwapChoices") == ["file", "none"] and part.get("initialSwapChoice") == "file",
   "partition.conf: swap is a file inside the encrypted root or none, never a partition of its own", part.get("userSwapChoices"))
steps = next(s["exec"] for s in conf("settings.conf")["sequence"] if "exec" in s)
at = {n: i for i, n in enumerate(steps)}
need = ["unpackfs", "luksbootkeyfile", "fstab", "shellprocess@initramfs", "grubcfg", "shellprocess@hibernate", "bootloader"]
ok(all(n in at for n in need) and [at[n] for n in need] == sorted(at[n] for n in need),
   "settings.conf: key file, crypttab, initramfs, GRUB settings, hibernation, boot loader: all there, in this order", steps)
cmds = [c["command"] for c in conf("modules/shellprocess_initramfs.conf")["script"]]
wire = [i for i, c in enumerate(cmds) if "nyxus-fde-wire" in c]
make = [i for i, c in enumerate(cmds) if c.startswith("mkinitcpio")]
ok(len(wire) == 1 and make and wire[0] < make[0] and not cmds[wire[0]].startswith("-") and "|| true" not in cmds[wire[0]],
   "nyxus-fde-wire runs before mkinitcpio, and its failure fails the install", cmds)
ok(conf("modules/fstab.conf").get("crypttabOptions") == "luks", "fstab.conf: crypttab entries are written")
r = subprocess.run(["bash", str(REPO / "bin/nyxus-fde-wire"), "--selftest", str(CAL.parent.parent)], capture_output=True, text=True)
ok(r.returncode == 0, "nyxus-fde-wire --selftest on the files as shipped", r.stdout + r.stderr)
hooks = re.findall(r"(?m)^HOOKS=\((.*)\)", (CAL.parent / "mkinitcpio.conf.d/10-nyxus-plymouth.conf").read_text(encoding="utf-8"))[-1].split()
ok("udev" in hooks and "systemd" not in hooks and hooks.index("block") < hooks.index("filesystems") < hooks.index("resume")
   and hooks[-1] == "grub-btrfs-overlayfs", "the shipped HOOKS are the busybox kind `encrypt` belongs to, snapshots last", hooks)

live = (REPO / "bin/nyxus-install-live").read_text(encoding="utf-8")
block = live[live.index("_pconf=/etc/calamares/modules/partition.conf"):live.index('_cala="$(command -v calamares')]
ok(not re.search(r"(?m)^[^#\n]*\bsed -i", live) and not re.search(r"(?m)^[^#\n]*fde-enabled", live), "nyxus-install-live no longer rewrites the installer's settings as root")


def says(text):
    with tempfile.TemporaryDirectory() as d:
        f = pathlib.Path(d) / "partition.conf"
        if text is not None:
            f.write_text(text, encoding="utf-8")
        code = '_say() { printf "%s\\n" "$*"; }\n' + block.replace("/etc/calamares/modules/partition.conf", str(f))
        return subprocess.run(["bash", "-euo", "pipefail", "-c", code], capture_output=True, text=True).stdout


shipped = (CAL / "modules/partition.conf").read_text(encoding="utf-8")
ok(says(shipped).startswith("disk encryption is offered"), "it says the box is on offer, for the file as shipped", says(shipped))
off = says(shipped.replace("enableLuksAutomatedPartitioning: true", "enableLuksAutomatedPartitioning: false"))
ok(off.startswith("WARNING") and "missing" in off, "it warns when the box is off", off)
ok(says(None).startswith("WARNING: cannot read"), "it says so when the file cannot be read", says(None))

# ── hibernation on an encrypted disk ──────────────────────────────────────────
# /dev/vda2 is the LUKS partition; / and /swap/swapfile are on the btrfs inside it.
LUKS, INNER = "aaaaaaaa-1111-2222-3333-444444444444", "bbbbbbbb-5555-6666-7777-888888888888"


def fakes(d, **scripts):
    d.mkdir(parents=True, exist_ok=True)
    for name, body in scripts.items():
        (d / name).write_text("#!/bin/bash\n" + body + "\n", encoding="utf-8")
        (d / name).chmod(0o755)


with tempfile.TemporaryDirectory(dir=pathlib.Path.home()) as d:
    d = pathlib.Path(d)
    (d / "conf.d").mkdir()
    swap = d / "swapfile"
    with open(swap, "wb") as f:
        f.truncate(64 << 30)                        # sparse: big enough for any machine, so no resize is planned
    (d / "fstab").write_text(f"/dev/mapper/luks-{LUKS} / btrfs subvol=/@ 0 0\n{swap} none swap defaults 0 0\n")
    (d / "grub").write_text(f"GRUB_CMDLINE_LINUX_DEFAULT='quiet cryptdevice=UUID={LUKS}:luks-{LUKS} root=/dev/mapper/luks-{LUKS}'\n")
    (d / "mkinitcpio.conf").write_text("HOOKS=(base udev block encrypt filesystems resume fsck)\n")
    fakes(d / "bin", findmnt=f'case "$*" in *FSTYPE*) echo btrfs ;; *UUID*) echo {INNER} ;; *SOURCE*) echo "/dev/mapper/luks-{LUKS}[/@swap]" ;; esac',
          blkid=f"echo {LUKS}", btrfs="echo 533760")
    env = {"PATH": f"{d}/bin:/usr/bin", "HOME": str(d), "NYXUS_GRUB_DEFAULT": str(d / "grub"), "NYXUS_FSTAB": str(d / "fstab"),
           "NYXUS_MKINITCPIO_CONF": str(d / "mkinitcpio.conf"), "NYXUS_MKINITCPIO_DIR": str(d / "conf.d"),
           "NYXUS_GRUB_CFG": str(d / "none.cfg"), "NYXUS_HIB_STATE": str(d / "state")}
    r = subprocess.run(["bash", str(REPO / "bin/nyxus-hibernate"), "--setup", "--strict"], env=env, capture_output=True, text=True)
    line = (d / "grub").read_text()
    ok(r.returncode == 0 and f"resume=UUID={INNER} resume_offset=533760" in line and f"resume=UUID={LUKS}" not in line,
       "nyxus-hibernate: resume= names the file system inside the encrypted partition, not the partition", line + r.stdout + r.stderr)
    ok(f"cryptdevice=UUID={LUKS}:luks-{LUKS}" in line and line.count("resume=") == 1, "and cryptdevice= stays as it was", line)

# ── nyxus-secureboot ──────────────────────────────────────────────────────────
TOOLMODS = re.search(r"(?s)^NEED=\((.*?)\).*?^WANT=\((.*?)\)", TOOL.read_text(encoding="utf-8"), re.M)
NEED, WANT = TOOLMODS.group(1).split(), TOOLMODS.group(2).split()
real = pathlib.Path("/usr/lib/grub/x86_64-efi")


def pe(signed=False, body=b""):
    b = bytearray(1024)
    b[0:2] = b"MZ"
    struct.pack_into("<I", b, 60, 128)
    b[128:132] = b"PE\0\0"
    struct.pack_into("<H", b, 128 + 24, 0x20B)
    struct.pack_into("<I", b, 128 + 24 + 112 + 4 * 8 + 4, 512 if signed else 0)
    return bytes(b) + body


LOG = 'printf "%s %s\\n" "${0##*/}" "$*" >> "$LOG"\n[[ "${FAIL:-}" == "${0##*/} $1" ]] && { echo "made to fail" >&2; exit 1; }\n'
# Like sbctl 0.18 (each tried with real sbctl and throwaway keys): `--json verify FILE` exits 0 whatever it finds and says
# it in "is_signed" (1 = our key, 0 = not signed or another key, -1 = could not tell); a signature carries its time, so two
# copies of one file differ once signed; and `sign -s` on a file that is signed already changes nothing and does NOT put
# it in sbctl's list (here: var/lib/sbctl/files). FAIL="sbctl verify" makes every answer 0, "sbctl verify -1" every
# answer -1, and the BOOTX64 variants pick out the spare copy alone.
SIGN = r"""
python3 - "$@" <<'P' || exit 1
import json, os, sys
a, fail = sys.argv[1:], os.environ.get("FAIL", "")
spare = a[-1].endswith("BOOTX64.EFI")
if a[0] == "sign":
    if fail == "sbctl sign BOOTX64" and spare:
        sys.exit("made to fail")
    b = bytearray(open(a[-1], "rb").read())
    if b[128 + 24 + 112 + 36 + 1] != 2:
        b[128 + 24 + 112 + 36 + 1] = 2; open(a[-1], "wb").write(bytes(b) + b"|sig " + os.urandom(8).hex().encode())
        db = os.environ["NYXUS_SECUREBOOT_ROOT"] + "/var/lib/sbctl"
        os.makedirs(db, exist_ok=True); open(db + "/files", "a").write(a[-1] + "\n")
if a[:2] == ["--json", "verify"]:
    v = 1 if open(a[-1], "rb").read()[128 + 24 + 112 + 36 + 1] == 2 else 0
    if fail == "sbctl verify" or (fail == "sbctl verify BOOTX64" and spare):
        v = 0
    if fail == "sbctl verify -1":
        v = -1
    print(json.dumps([{"file_name": a[-1], "is_signed": v}], indent=2))
P
if [[ "$1" == create-keys ]]; then mkdir -p "$NYXUS_SECUREBOOT_ROOT/var/lib/sbctl/keys/db"; echo k > "$NYXUS_SECUREBOOT_ROOT/var/lib/sbctl/keys/db/db.key"; fi
[[ "$1" == enroll-keys ]] && printf '\6\0\0\0\0' > "$NYXUS_SECUREBOOT_ROOT/sys/firmware/efi/efivars/SetupMode-%s"
exit 0
""" % GUID
GRUB = r"""
for a in "$@"; do case "$a" in --efi-directory=*) e="${a#*=}" ;; --bootloader-id=*) b="${a#*=}" ;; --boot-directory=*) g="${a#*=}" ;; esac; done
cp "$NYXUS_SECUREBOOT_ROOT/new.efi" "$e/EFI/$b/grubx64.efi"; echo new > "$g/grub/x86_64-efi/normal.mod"
[[ "${FAIL:-}" == "grub-install late" ]] && exit 1
exit 0
"""


BOOTMGR = r"""cat <<'T'
BootCurrent: 0003
BootOrder: 0003,0001
Boot0001* Other	HD(1,GPT,0000)/\EFI\other\grubx64.efi
Boot0003* Nyxus	HD(1,GPT,0000)/\EFI\NYXUS\grubx64.efi
T"""


class PC:
    """A made-up computer."""

    def __init__(self, setup=1, sb=0, uefi=True, tpm=True, ids=("nyxus",), cfg="insmod part_gpt\n\tinsmod  btrfs\ninsmod tga\ninsmod nosuch\n"):
        self.d = pathlib.Path(tempfile.mkdtemp(prefix="p07e-"))
        self.log = self.d / "log"
        self.r = self.d / "r"
        for p in ("boot/grub/x86_64-efi", "boot/efi/EFI", "usr/lib/grub/x86_64-efi", "sys"):
            (self.r / p).mkdir(parents=True)
        if tpm:
            (self.r / "sys/class/tpm/tpm0").mkdir(parents=True)
        if uefi:
            v = self.r / "sys/firmware/efi/efivars"
            v.mkdir(parents=True)
            for n, val in (("SecureBoot", sb), ("SetupMode", setup)):
                if val is not None:
                    (v / f"{n}-{GUID}").write_bytes(bytes([6, 0, 0, 0, val]))
        for i in ids:
            (self.r / "boot/efi/EFI" / i).mkdir()
            (self.r / "boot/efi/EFI" / i / "grubx64.efi").write_bytes(pe(body=b"old " + i.encode()))
        for k in ("linux", "linux-lts"):
            (self.r / f"boot/vmlinuz-{k}").write_bytes(pe(body=k.encode()))
        (self.r / "new.efi").write_bytes(pe(body=b"new"))
        (self.r / "boot/grub/x86_64-efi/normal.mod").write_text("old\n")
        (self.r / "boot/grub/grub.cfg").write_text(cfg)
        for m in NEED + [m for m in WANT if m != "mdraid09"] + ["tga"]:
            (self.r / f"usr/lib/grub/x86_64-efi/{m}.mod").write_text("m")
        fakes(self.d / "bin", sbctl=LOG + SIGN, **{"grub-install": LOG + GRUB,
              "efibootmgr": BOOTMGR})

    def run(self, *a, fail="", **env):
        e = {"PATH": f"{self.d}/bin:/usr/bin", "HOME": str(self.d), "LOG": str(self.log), "NYXUS_SECUREBOOT_ROOT": str(self.r), "FAIL": fail, **env}
        r = subprocess.run(["bash", str(TOOL), *a], env=e, capture_output=True, text=True)
        self.out = r.stdout + r.stderr
        return r.returncode

    def calls(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def state(self):
        h = hashlib.sha256()
        for p in sorted(self.r.rglob("*")):
            h.update(str(p.relative_to(self.r)).encode() + (p.read_bytes() if p.is_file() else b""))
        return h.hexdigest()

    def grub(self, i="nyxus"):
        return (self.r / f"boot/efi/EFI/{i}/grubx64.efi").read_bytes()

    def __enter__(self):
        return self

    def __exit__(self, *_):
        shutil.rmtree(self.d)


with PC() as pc:
    was = pc.state()
    ok(pc.run() == 0 and "Setup Mode       : on" in pc.out and "possible now" in pc.out and pc.run("--json") == 0, "--status and --json on a computer in Setup Mode", pc.out)
    j = json.loads(pc.out)
    ok(j == {"uefi": True, "secure_boot": False, "setup_mode": True, "tpm": True, "own_keys": False, "bootloader": "EFI/nyxus/grubx64.efi", "bootloader_signed": False,
             "kernels": [{"path": "/boot/vmlinuz-linux", "signed": False}, {"path": "/boot/vmlinuz-linux-lts", "signed": False}],
             "setup_possible": True, "reason": None}, "--json is JSON and says the same", j)
    ok(pc.run("--setup") == 0 and "Nothing was changed" in pc.out and "enroll-keys --microsoft" in pc.out and pc.state() == was and pc.calls() == [],
       "--setup alone shows the steps, changes no file and runs no tool", pc.out)
    ok(pc.run("--apply") == 2 and pc.run("--status", "--apply") == 2 and pc.run("--bogus") == 2 and pc.run("--setup", "--bootloader-id", "../x") == 2 and pc.calls() == [],
       "--apply without --setup, an unknown option and a path as a folder name are refused")

with PC() as pc:
    rc = pc.run("--setup", "--apply")
    c = pc.calls()
    r = str(pc.r)
    names = [" ".join(x.split()[:2]) for x in c]
    files = [f"{r}/boot/efi/EFI/nyxus/grubx64.efi", f"{r}/boot/vmlinuz-linux", f"{r}/boot/vmlinuz-linux-lts"]
    ok(rc == 0 and names == ["sbctl create-keys", "grub-install --target=x86_64-efi"] + ["sbctl sign"] * 3 + ["sbctl --json"] * 3 + ["sbctl enroll-keys"],
       "--setup --apply: keys, GRUB, signatures, check, and the firmware last", pc.out + "\n".join(names))
    ok(c[2:8] == [f"sbctl sign -s {f}" for f in files] + [f"sbctl --json verify {f}" for f in files], "GRUB and both kernels are signed, remembered (-s) and checked", c[2:8])
    ok(c[-1] == "sbctl enroll-keys --microsoft" and not any("brick" in x for x in c), "Microsoft's certificates go in too, and sbctl's own safety check is never overridden", c[-1])
    mods = re.search(r"--modules=(.*?) --disable-shim-lock --no-nvram$", c[1])
    mods = mods.group(1).split() if mods else []
    ok(set(NEED) <= set(mods) and {"cryptodisk", "luks2", "argon2", "btrfs", "gfxmenu", "png", "tpm"} <= set(mods), "GRUB gets its modules inside, encrypted disk and theme included", mods)
    ok("tga" in mods and "nosuch" not in mods and "mdraid09" not in mods and len(mods) == len(set(mods)),
       "also what the present grub.cfg loads; never one this GRUB does not have, and none twice", mods)
    ok(pc.run("--json") == 0 and json.loads(pc.out)["bootloader_signed"] is True and "not in Setup Mode" in json.loads(pc.out)["reason"], "afterwards it reports the signature, and that setup is over", pc.out)

for where, reach in (("sbctl create-keys", 1), ("grub-install --target=x86_64-efi", 2), ("grub-install late", 2), ("sbctl sign", 3), ("sbctl verify", 6),
                    ("sbctl verify -1", 6)):
    with PC() as pc:
        rc = pc.run("--setup", "--apply", fail=where)
        ok(rc == 1 and len(pc.calls()) == reach and not any("enroll" in x for x in pc.calls()) and pc.grub() == pe(body=b"old nyxus")
           and (pc.r / "boot/grub/x86_64-efi/normal.mod").read_text() == "old\n" and "starts as it did before" in pc.out,
           f"`{where}` fails: it stops there, nothing goes to the firmware, the old loader and its modules are back", pc.out + str(pc.calls()))
with PC() as pc:
    ok(pc.run("--setup", "--apply", fail="sbctl enroll-keys") == 1 and "did not take the keys" in pc.out and "still in Setup Mode" in pc.out and pc.grub() != pe(body=b"old nyxus"),
       "the firmware refuses the keys: it says so, and the signed loader stays", pc.out)


# ── the spare copy, EFI/BOOT/BOOTX64.EFI (Calamares installs one) ──────────────
def spare(pc):
    return pc.r / "boot/efi/EFI/BOOT/BOOTX64.EFI"


def with_spare(pc):
    spare(pc).parent.mkdir()
    shutil.copy(pc.r / "boot/efi/EFI/nyxus/grubx64.efi", spare(pc))


def remembered(pc):
    f = pc.r / "var/lib/sbctl/files"
    return f.read_text().splitlines() if f.exists() else []


def setup_mode_again(pc):
    """What clearing the firmware's keys after a firmware update does."""
    (pc.r / f"sys/firmware/efi/efivars/SetupMode-{GUID}").write_bytes(bytes([6, 0, 0, 0, 1]))


with PC() as pc:
    with_spare(pc)
    was = pc.state()
    ok(pc.run("--setup") == 0 and "would copy the new /boot/efi/EFI/nyxus/grubx64.efi over /boot/efi/EFI/BOOT/BOOTX64.EFI" in pc.out
       and "would copy the signed /boot/efi/EFI/nyxus/grubx64.efi over /boot/efi/EFI/BOOT/BOOTX64.EFI" in pc.out
       and pc.state() == was and pc.calls() == [], "--setup alone shows the spare copy's step too, and changes nothing", pc.out)
    rc = pc.run("--setup", "--apply")
    c = pc.calls()
    ok(rc == 0 and spare(pc).read_bytes() == pc.grub() and b"new" in pc.grub() and b"|sig " in pc.grub() and f"sbctl --json verify {spare(pc)}" in c,
       "the spare copy ends as the signed GRUB, the very same file, and is checked", pc.out + str(c))
    ok(str(spare(pc)) in remembered(pc) and len(remembered(pc)) == 4, "and sbctl has it in its list, with GRUB and both kernels (so it was given to sbctl unsigned)", remembered(pc))
    setup_mode_again(pc)
    n = len(pc.calls())
    rc = pc.run("--setup", "--apply")
    c = pc.calls()[n:]
    ok(rc == 0 and spare(pc).read_bytes() == pc.grub() and b"|sig " in pc.grub() and f"sbctl sign -s {spare(pc)}" in c
       and f"sbctl --json verify {spare(pc)}" in c and "sbctl create-keys" not in c,
       "run again (after a firmware update): the spare copy is still known as ours, renewed and checked", pc.out + str(c))

with PC() as pc:
    with_spare(pc)
    pc.run("--setup", "--apply")
    (pc.r / "boot/efi/EFI/nyxus/grubx64.efi").write_bytes(pe(signed=True, body=b"grub-install by hand, then sbctl sign-all"))
    setup_mode_again(pc)
    n = len(pc.calls())
    ok(pc.run("--setup", "--apply") == 0 and spare(pc).read_bytes() == pc.grub() and b"new" in pc.grub() and f"sbctl sign -s {spare(pc)}" in pc.calls()[n:],
       "run again after GRUB changed without it: the spare copy it left last time is still known and renewed", pc.out)

with PC() as pc:
    with_spare(pc)
    pc.run("--setup", "--apply")
    spare(pc).write_bytes(b"another system put its own here since")
    setup_mode_again(pc)
    n = len(pc.calls())
    ok(pc.run("--setup", "--apply") == 0 and spare(pc).read_bytes() == b"another system put its own here since" and not any("BOOTX64" in x for x in pc.calls()[n:]),
       "run again after another system replaced the spare copy: that one is left alone", pc.out)

for where, reach in (("grub-install late", 2), ("copy over BOOTX64", 2), ("sbctl sign", 3), ("sbctl sign BOOTX64", 6), ("sbctl verify", 7), ("sbctl verify BOOTX64", 10)):
    with PC() as pc:
        with_spare(pc)
        if where.startswith("copy"):
            spare(pc).parent.chmod(0o555)                   # the EFI partition is full, or will not take the file
        rc = pc.run("--setup", "--apply", fail="" if where.startswith("copy") else where)
        spare(pc).parent.chmod(0o755)
        ok(rc == 1 and len(pc.calls()) == reach and not any("enroll" in x for x in pc.calls()) and pc.grub() == pe(body=b"old nyxus")
           and spare(pc).read_bytes() == pe(body=b"old nyxus") and not (spare(pc).parent / "BOOTX64.EFI.new").exists()
           and (pc.r / "boot/grub/x86_64-efi/normal.mod").read_text() == "old\n" and "starts as it did before" in pc.out,
           f"with a spare copy, `{where}` fails: it stops, and the old loader, its spare copy and its modules are all back", pc.out + str(pc.calls()))

with PC() as pc:
    with_spare(pc)
    (pc.r / "var/lib/nyxus/secureboot").mkdir(parents=True)
    (pc.r / "var/lib/nyxus/secureboot").chmod(0o555)          # the copy of the old loader cannot be made
    rc = pc.run("--setup", "--apply")
    (pc.r / "var/lib/nyxus/secureboot").chmod(0o755)
    ok(rc == 1 and spare(pc).read_bytes() == pe(body=b"old nyxus") and pc.grub() == pe(body=b"old nyxus") and "grub-install" not in " ".join(pc.calls()),
       "when the old loader cannot be kept aside, it stops before anything is replaced", pc.out)

with PC() as pc:
    with_spare(pc)
    (pc.r / "boot/efi/EFI/nyxus").chmod(0o555)                 # GRUB's own folder will not take the old file back
    rc = pc.run("--setup", "--apply", fail="sbctl verify")
    (pc.r / "boot/efi/EFI/nyxus").chmod(0o755)
    ok(rc == 1 and "could not be put back" in pc.out and "starts as it did before" not in pc.out and "BOOTX64.EFI.before over" in pc.out,
       "when the old loader cannot be put back, it says what to copy and does NOT say the computer starts as before", pc.out)
with PC() as pc:
    (pc.r / "boot/efi/EFI/BOOT").mkdir()
    (pc.r / "boot/efi/EFI/BOOT/BOOTX64.EFI").write_bytes(b"somebody else's")
    ok(pc.run("--setup", "--apply") == 0 and (pc.r / "boot/efi/EFI/BOOT/BOOTX64.EFI").read_bytes() == b"somebody else's" and not any("BOOTX64" in x for x in pc.calls()),
       "another system's loader there is left alone", pc.out)
with PC() as pc:
    (pc.r / "var/lib/sbctl/keys/db").mkdir(parents=True)
    (pc.r / "var/lib/sbctl/keys/db/db.key").write_text("mine")
    ok(pc.run("--setup", "--apply") == 0 and not any("create-keys" in x for x in pc.calls()), "keys that are there already are used, not replaced", pc.calls())

for kw, want, what in ((dict(uefi=False), "legacy BIOS", "a legacy BIOS computer"), (dict(setup=0), "not in Setup Mode", "firmware that still has its keys"),
                       (dict(setup=0, sb=1), "already on", "Secure Boot already on"), (dict(setup=None), "does not say", "firmware that says nothing"),
                       (dict(tpm=False), "no security chip (TPM)", "no TPM (GRUB would refuse every kernel)"),
                       (dict(tpm=False, setup=0), "no security chip (TPM)", "no TPM: said before anybody clears the firmware's keys"),
                       (dict(ids=()), "no GRUB", "no GRUB on the EFI partition")):
    with PC(**kw) as pc:
        was = pc.state()
        both = [pc.run("--setup"), pc.run("--setup", "--apply")]
        ok(both == [3, 3] and want in pc.out and pc.calls() == [] and pc.state() == was, f"{what}: --setup and --apply refuse, say why, and touch nothing", f"{both} {pc.out}")
with PC(tpm=False) as pc:
    ok(pc.run("--json") == 0 and json.loads(pc.out)["tpm"] is False and json.loads(pc.out)["setup_possible"] is False, "--json says there is no TPM and that setup is not possible", pc.out)
ok("tpm" in NEED, "GRUB's tpm module is one it cannot do without")
with PC(ids=("nyxus", "other")) as pc:
    ok(pc.run("--setup", "--apply") == 0 and pc.grub("other") == pe(body=b"old other") and pc.grub() != pe(body=b"old nyxus"), "two GRUBs: the one the firmware started is ours, the other stays", pc.out)
with PC(ids=("arch", "other2")) as pc:
    first = pc.run("--setup", "--apply")
    said = pc.out
    ok(first == 3 and "--bootloader-id" in said and pc.calls() == [] and pc.run("--setup", "--bootloader-id", "arch") == 0 and "--bootloader-id=arch" in pc.out,
       "two GRUBs and neither is the one started: it asks which, and takes the answer", said)
with PC() as pc:
    (pc.r / "usr/lib/grub/x86_64-efi/normal.mod").unlink()
    ok(pc.run("--setup", "--apply") == 1 and "no module: normal" in pc.out and pc.calls() == [], "a GRUB without a module it cannot do without: stopped before anything is made", pc.out)

src = TOOL.read_text(encoding="utf-8")
ok(os.access(TOOL, os.X_OK) and not re.search(r"2>\s*/dev/null", "\n".join(l for l in src.splitlines() if "command -v" not in l)), "it is executable and hides no error message")
if real.is_dir():
    miss = [m for m in NEED + WANT if not (real / f"{m}.mod").is_file()]
    ok(not [m for m in miss if m in NEED] and len(miss) <= 2, "the module names are real ones (checked against the GRUB installed here)", miss)
doc = (REPO / "docs/SECURE-BOOT.md").read_text(encoding="utf-8")
ok(all(w in doc for w in ("nyxus-secureboot --setup --apply", "Setup Mode", "Microsoft", "must be off", "BitLocker", "initramfs", "TPM", "nobody cares", "prohibited by secure boot policy", "Access Denied")), "docs/SECURE-BOOT.md covers the steps, the limits and the way back")

print("\ntest_p07e_luks_secureboot: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
