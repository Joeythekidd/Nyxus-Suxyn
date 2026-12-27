#!/usr/bin/env python3
"""T-0137 (W1-22): restore points are closed to everybody but administrators, and nothing in them runs as root.

Runs the real nyxus-snapshots-private against scratch systems, and once more as root of a private user namespace with a
real mount at /.snapshots. This computer's own /.snapshots and /etc/fstab are not touched.
"""
import os, pathlib, shutil, subprocess, sys, tempfile

import yaml

REPO = pathlib.Path(__file__).resolve().parent.parent
ROOTFS = REPO / "iso-builder/profile/airootfs"
TOOL = ROOTFS / "usr/local/bin/nyxus-snapshots-private"
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"))
    bad += 0 if cond else 1


steps = [s["command"] for s in yaml.safe_load((ROOTFS / "etc/calamares/modules/shellprocess.conf").read_text())["script"]]
snap = next(i for i, s in enumerate(steps) if "snapper --no-dbus -c root create-config" in s)
mine = [i for i, s in enumerate(steps) if "/usr/local/bin/nyxus-snapshots-private" in s]
ok(len(mine) == 1 and mine[0] > snap, "the installer closes the restore points after snapper has made their folder", mine)
srv = (REPO / "iso-builder/homebase/nyxus-server-install").read_text()
ok('snap_opts = f"{opts},nosuid,nodev"' in srv and 'f"{snap_opts},subvol=@snapshots"' in srv and "snap_opts if sv == '@snapshots'" in srv,
   "the server installer mounts them nosuid,nodev too, and genfstab writes that down")
if not TOOL.is_file():
    ok(False, "nyxus-snapshots-private is in the image")
    sys.exit(1)
ok(os.access(TOOL, os.X_OK), "nyxus-snapshots-private can be started")
TMP = pathlib.Path(tempfile.mkdtemp(prefix="t0137-snap-", dir=os.environ.get("TMPDIR")))
# as Calamares 3.4.2 writes it (fstab module), with a comment and a second folder that must stay as they are
FSTAB = ("# /etc/fstab: static file system information.\n# /.snapshots is where snapper keeps restore points\n"
         "UUID=1111-2222                            /boot/efi      vfat    umask=0077 0 2\n"
         "UUID=aaaa /              btrfs   subvol=/@,noatime,compress=zstd 0 0\n"
         "UUID=aaaa /home          btrfs   subvol=/@home,noatime,compress=zstd 0 0\n"
         "UUID=aaaa /.snapshots    btrfs   subvol=/@snapshots,noatime,compress=zstd 0 0\n"
         "tmpfs                                     /tmp           tmpfs   defaults,noatime,mode=1777 0 0\n")


def system(name, fstab=FSTAB, folder=True):
    r = TMP / name
    (r / "etc").mkdir(parents=True)
    if fstab is not None:
        (r / "etc/fstab").write_text(fstab)
    if folder:
        (r / ".snapshots/1/snapshot").mkdir(parents=True)
        (r / ".snapshots").chmod(0o755)
    return r


def run(r):
    return subprocess.run([str(TOOL)], env={"PATH": "/usr/bin:/bin", "NYXUS_SNAPPRIV_ROOT": str(r)}, capture_output=True, text=True)


r = system("fresh")
p = run(r)
new = (r / "etc/fstab").read_text()
ok(p.returncode == 0 and new == FSTAB.replace("subvol=/@snapshots,noatime,compress=zstd", "subvol=/@snapshots,noatime,compress=zstd,nosuid,nodev"),
   "fstab: that one line gets nosuid,nodev, everything else stays byte for byte", new + p.stderr)
v = subprocess.run(["findmnt", "--fstab", "--tab-file", str(r / "etc/fstab"), "-no", "OPTIONS", "/.snapshots"], capture_output=True, text=True)
ok({"nosuid", "nodev", "subvol=/@snapshots"} <= set(v.stdout.strip().split(",")), "and mount(8)'s own reader sees it", v.stdout + v.stderr)
ok((r / ".snapshots").stat().st_mode & 0o007 == 0, "a standard account or a guest cannot open the folder", oct((r / ".snapshots").stat().st_mode))
acl = subprocess.run(["getfacl", "-pE", str(r / ".snapshots")], capture_output=True, text=True).stdout.split("\n")
ok("group:wheel:r-x" in acl and "other::---" in acl, "an administrator still can: Settings > Backup and Browse files read it", acl)
ok((r / ".snapshots/1/snapshot").stat().st_mode & 0o777 == 0o755, "the restore points themselves are not changed")
once = (r / "etc/fstab").read_bytes()
ok(run(r).returncode == 0 and (r / "etc/fstab").read_bytes() == once and [p.read_text() for p in (r / "etc").glob("fstab.*")] == [FSTAB], "a second run changes nothing; the file as it was before the first one is kept, once")
r = system("half", FSTAB.replace("zstd 0 0\ntmpfs", "zstd,nodev 0 0\ntmpfs"))
run(r)
ok((r / "etc/fstab").read_text().count("nodev") == 1 and "zstd,nodev,nosuid" in (r / "etc/fstab").read_text(), "an option that is there already is not added twice")
r = system("ext4", FSTAB, folder=False)
ok(run(r).returncode == 0 and (r / "etc/fstab").read_text() == FSTAB, "no /.snapshots (not btrfs): nothing happens")
r = system("link", FSTAB, folder=False)
(TMP / "elsewhere").mkdir(); (TMP / "elsewhere").chmod(0o755); (r / ".snapshots").symlink_to(TMP / "elsewhere")
run(r)
ok((TMP / "elsewhere").stat().st_mode & 0o777 == 0o755, "a link in its place is not followed")

# ── as root, with a real mount, inside a private user and mount namespace ───────
inner = r"""
set -e
R="$1"; mount -t tmpfs t "$R"; mkdir -p "$R"/{usr,etc,proc,dev,.snapshots}
for l in bin lib lib64 sbin; do ln -s usr/$([ $l = lib64 ] && echo lib || echo $l) "$R/$l"; done
mount --rbind /usr "$R/usr"; mount --rbind /proc "$R/proc"; mount --rbind /dev "$R/dev"
printf 'root:x:0:0::/:/bin/sh\n' > "$R/etc/passwd"; printf 'root:x:0:\n' > "$R/etc/group"
printf 'snap /.snapshots tmpfs mode=0755 0 0\n' > "$R/etc/fstab"
mount -t tmpfs -o mode=0755 snap "$R/.snapshots"
cp "$2" "$R/tool"
chroot "$R" /usr/bin/findmnt -no OPTIONS /.snapshots
chroot "$R" /tool || true
chroot "$R" /usr/bin/findmnt -no OPTIONS /.snapshots
chroot "$R" /usr/bin/stat -c '%a %U' /.snapshots
"""
(TMP / "ns").mkdir()
p = subprocess.run(["unshare", "-rm", "bash", "-c", inner, "x", str(TMP / "ns"), str(TOOL)], capture_output=True, text=True)
out = p.stdout.strip().splitlines()
if len(out) == 3:
    ok("nosuid" not in out[0] and "nosuid" in out[1] and "nodev" in out[1], "a mounted /.snapshots is nosuid,nodev at once, not only after a restart", out)
    ok(out[2] == "750 root", "and root's, closed", out[2])
else:
    print("  skip  no private namespace here: " + (p.stderr.strip().splitlines() or ["?"])[-1])
shutil.rmtree(TMP)
print(f"\n{bad} failed" if bad else "\nall passed")
sys.exit(1 if bad else 0)
