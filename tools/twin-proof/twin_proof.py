#!/usr/bin/env python3
"""twin_proof.py - Nyxus Twin, stage 0: can a throwaway copy of this system reach the desktop, and at what cost?

NOT SHIPPED. For a test computer only. Runs as an ordinary user: no root, nothing installed, the system in use is only read.

  twin_proof.py unpack            unpack the downloaded virtual machine packages into WORK/vm/root
  twin_proof.py copy              make the copy (btrfs reflink: shares its blocks with the original), then take secrets out
  twin_proof.py boot [--greeter]  start it without network, wait for the desktop (or the sign-in screen), measure, take pictures
  twin_proof.py boot --break shell    the same with a shell file spoiled IN THE COPY: the answer must be "no desktop"
  twin_proof.py clean             remove the copy (only a folder carrying this program's own mark)

What an ordinary user cannot read is not copied: password hashes, saved Wi-Fi, SSH and VPN keys. `copy` also removes what is
readable but personal, and stops when something on the MUST_NOT list is still there. The copy is given to the machine
READ-ONLY; everything the test system writes goes to its own memory and is gone when it stops.
The real product would use a btrfs snapshot through a small root helper instead of `copy`; the rest is the same.
"""
import argparse, glob, json, os, re, shutil, signal, socket, subprocess, sys, time

WORK = os.path.expanduser("~/t0233-bench")
VM, COPY, OUT = WORK + "/vm", WORK + "/twin-copy", WORK + "/twin-out"
MARK = ".nyxus-twin-copy"
USER = "twin"
PARTS = ["/usr", "/etc", "/opt", "/var"]
SKIP = ["var/lib/flatpak", "var/lib/containers", "var/lib/docker", "var/lib/machines", "var/lib/libvirt", "var/lib/systemd/coredump",
        "var/lib/tailscale", "var/lib/bluetooth", "var/lib/NetworkManager", "var/lib/fprint", "var/lib/AccountsService", "var/cache",
        "var/log", "var/tmp", "var/spool", "var/db/sudo"]
SECRET = ["etc/machine-id", "etc/ssh/ssh_host_*", "etc/NetworkManager/system-connections", "etc/wireguard", "etc/openvpn", "etc/ipsec*",
          "etc/shadow*", "etc/gshadow*", "etc/passwd-", "etc/group-", "etc/subuid*", "etc/subgid*", "etc/crypttab", "etc/cryptsetup-keys.d", "etc/credstore*", "etc/sudoers.d",
          "etc/samba", "etc/krb5.keytab", "etc/pacman.d/gnupg", "var/lib/systemd/random-seed", "var/lib/systemd/credential.secret",
          "var/lib/dbus/machine-id", "var/lib/fwupd", "var/lib/geoclue", "var/lib/upower"]
MUST_NOT = ["etc/ssh/ssh_host_*", "etc/NetworkManager/system-connections/*", "etc/wireguard/*", "etc/crypttab", "etc/pacman.d/gnupg",
            "var/lib/tailscale", "var/lib/bluetooth", "var/lib/NetworkManager", "home/*", "root/*"]
# needs hardware or a network the test machine does not have
MASK = ["tailscaled", "sshd", "smartd", "thermald", "fwupd", "nyxus-power-cap", "nyxus-power-cap-reassert.timer", "nyxus-cooler-boost",
        "grub-btrfsd", "reflector.timer", "NetworkManager-wait-online", "snapper-timeline.timer", "snapper-cleanup.timer"]

INIT = r"""#!/bin/bash
# first program of the test system: put a memory layer over the read-only copy, make the test user's home, start systemd
export PATH=/usr/bin
mount -t proc proc /proc; mount -t sysfs sys /sys; mountpoint -q /dev || mount -t devtmpfs dev /dev
echo "TWIN init $(cut -d' ' -f1 /proc/uptime)" > /dev/ttyS0
modprobe overlay
mount -t tmpfs -o mode=755,size=60% layer /run
mkdir -p /run/up /run/work /run/new
mount -t overlay -o lowerdir=/,upperdir=/run/up,workdir=/run/work overlay /run/new || { echo "TWIN fail overlay" > /dev/ttyS0; exec sleep 999; }
cd /run/new; mkdir -p old var/log var/tmp var/cache var/spool; chmod 1777 var/tmp
cp -a etc/skel home/@USER@; chown -R @UID@:@UID@ home/@USER@; chmod 700 home/@USER@
chroot . /usr/bin/bash -c 'chown -R greeter:greeter /var/lib/greetd 2>/dev/null; chgrp dbus /usr/lib/dbus-daemon-launch-helper; chown -R polkitd /etc/polkit-1/rules.d; chown -R colord:colord /var/lib/colord' 2>/dev/ttyS0
mount -t proc proc proc; mount -t sysfs sys sys; mount -t devtmpfs dev dev
pivot_root . old
exec chroot . /usr/lib/systemd/systemd
"""
CHECK = r"""#!/bin/bash
# inside the test system: say on the serial line how far it got. Looks only.
say() { echo "TWIN $* $(cut -d' ' -f1 /proc/uptime)" > /dev/ttyS0; }
say userspace
seen=""; once() { case " $seen " in *" $1 "*) ;; *) seen="$seen $1"; say "$@";; esac; }
for i in $(seq 1 @TRIES@); do
  pgrep -u greeter . >/dev/null && once greeter
  if u=$(pgrep -u @USER@ -x Hyprland | head -1) && [ -n "$u" ]; then
    once compositor
    pgrep -u @USER@ -x qs >/dev/null && once shell-process
    s=$(ls /run/user/@UID@/hypr 2>/dev/null | head -1)
    l=$(runuser -u @USER@ -- env XDG_RUNTIME_DIR=/run/user/@UID@ HYPRLAND_INSTANCE_SIGNATURE=$s hyprctl layers 2>/dev/null)
    for n in awww-daemon nyxus-headliner nyxus-bar nyxus-desktop nyxus-widget-column; do case "$l" in *"namespace: $n,"*|*"namespace: $n"$'\n'*) once "layer:$n";; esac; done
    case "$l" in *"namespace: nyxus-bar"*) [ -z "$at" ] && at=$i;; esac
  fi
  [ -n "$at" ] && [ $((i - at)) -ge 40 ] && break
  sleep 0.5
done
runuser -u @USER@ -- env XDG_RUNTIME_DIR=/run/user/@UID@ pactl info >/dev/null 2>&1 && say sound-server || say no-sound-server
say "failed-units:$(systemctl --failed --no-legend --plain | awk '{print $1}' | paste -sd,)"
say "gl:$(runuser -u @USER@ -- env XDG_RUNTIME_DIR=/run/user/@UID@ WAYLAND_DISPLAY=wayland-1 eglinfo -B 2>/dev/null | grep -m1 -i 'renderer' | sed 's/.*: //; s/ /_/g')"
say "memory-used-mb:$(free -m | awk '/^Mem/{print $3}')"
{ echo "=====JOURNAL"; journalctl -b -p warning --no-pager -o short-monotonic | tail -150; echo "=====HOME"; tail -40 /home/@USER@/.local/state/nyxus/*.log; } > /dev/ttyS0 2>&1
say end
"""
UNIT = """[Unit]
Description=Nyxus Twin checker
After=systemd-user-sessions.service
[Service]
ExecStart=/usr/bin/bash /twin-check
[Install]
WantedBy=multi-user.target
"""


def text(p):
    with open(p, errors="replace") as f:
        return f.read()


def used_kb():
    return int(subprocess.run(["df", "--output=used", "-k", WORK], capture_output=True, text=True).stdout.split()[-1])


def unpack():
    root = VM + "/root"
    os.makedirs(root, exist_ok=True)
    for p in sorted(glob.glob(VM + "/pkgs/*.pkg.tar.zst")):
        subprocess.run(["bsdtar", "-xf", p, "-C", root, "usr"], check=True)
    print(subprocess.run([root + "/usr/bin/qemu-system-x86_64", "--version"], env=vmenv(), capture_output=True, text=True).stdout.split("\n")[0])


def vmenv():
    r = VM + "/root/usr"
    return dict(os.environ, LD_LIBRARY_PATH=r + "/lib", QEMU_MODULE_DIR=r + "/lib/qemu", LC_ALL="C.UTF-8")


def wipe(rel):
    for p in glob.glob(os.path.join(COPY, rel)):
        if os.path.isdir(p) and not os.path.islink(p):
            subprocess.run(["chmod", "-R", "u+rwX", p])
            shutil.rmtree(p)
        else:
            os.remove(p)


def write(rel, text, mode=0o644):
    p = os.path.join(COPY, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    if os.path.lexists(p):
        os.remove(p)
    with open(p, "w") as f:
        f.write(text)
    os.chmod(p, mode)


def copy():
    if os.path.exists(COPY):
        sys.exit("there is a copy already: run clean first")
    os.makedirs(COPY, 0o700)            # it holds set-user-ID files: nobody else may reach them
    open(COPY + "/" + MARK, "w").close()
    subprocess.run(["sync", "-f", WORK])
    before, t0, missing = used_kb(), time.monotonic(), []
    for part in PARTS:
        names = [part] if part != "/var" else [os.path.join("/var/lib", n) for n in sorted(os.listdir("/var/lib"))]
        for src in names:
            rel = src[1:]
            if any(rel == s or rel.startswith(s + "/") for s in SKIP):
                continue
            os.makedirs(os.path.dirname(os.path.join(COPY, rel)), exist_ok=True)
            r = subprocess.run(["cp", "-a", "--reflink=always", src, os.path.join(COPY, os.path.dirname(rel))], capture_output=True, text=True,
                               env=dict(os.environ, LC_ALL="C"))
            missing += re.findall(r"cannot (?:open|access) '([^']+)'", r.stderr)
            odd = [l for l in r.stderr.split("\n") if l and "Permission denied" not in l]
            if odd:
                sys.exit("copy failed: " + "\n".join(odd[:8]))
    for l in ("bin", "sbin", "lib", "lib64"):
        os.symlink("usr/bin" if "bin" in l else "usr/lib", os.path.join(COPY, l))
    for d in ("proc", "sys", "dev", "run", "tmp", "home", "root", "mnt", "boot", "srv", "old"):
        os.makedirs(os.path.join(COPY, d), exist_ok=True)
    t_copy = time.monotonic() - t0
    # an ordinary user's copy loses the set-user-ID marks: put back the ones the system has for root's own programs
    for p in subprocess.run(["find", "/usr", "/opt", "-xdev", "-type", "f", "-perm", "-4000", "-user", "root"], capture_output=True, text=True).stdout.split("\n"):
        if p and os.path.exists(COPY + p):
            os.chmod(COPY + p, os.stat(p).st_mode & 0o7777)
    scrub()
    subprocess.run(["sync", "-f", WORK])
    res = {"copy_s": round(t_copy, 1), "copy_and_clean_s": round(time.monotonic() - t0, 1), "disk_delta_mb": round((used_kb() - before) / 1024),
           "not_readable": len(missing), "not_readable_in_usr": [m for m in missing if m.startswith(("/usr", "/opt"))][:20]}
    save("copy.json", res)
    print(json.dumps(res, indent=1))


def scrub():
    me = os.environ.get("USER") or subprocess.run(["id", "-un"], capture_output=True, text=True).stdout.strip()
    uid = os.getuid()
    for rel in SECRET:
        wipe(rel)
    pw = [l for l in text("/etc/passwd").split("\n") if l]
    keep = [l for l in pw if l.split(":")[0] != me and not (1000 <= int(l.split(":")[2]) < 60000)]
    write("etc/passwd", "\n".join(keep + ["%s:x:%d:%d:Twin:/home/%s:/usr/bin/bash" % (USER, uid, uid, USER)]) + "\n")
    gr = []
    for l in text("/etc/group").split("\n"):
        if not l:
            continue
        n, x, g, m = l.split(":")
        if n == me or (1000 <= int(g) < 60000):
            continue
        gr.append(":".join((n, x, g, ",".join(USER if u == me else u for u in m.split(",")))))
    write("etc/group", "\n".join(gr + ["%s:x:%d:" % (USER, uid)]) + "\n")
    write("etc/shadow", "\n".join("%s:%s:20000:0:99999:7:::" % (l.split(":")[0], "" if l.startswith(USER + ":") else "!*")
                                  for l in text(COPY + "/etc/passwd").split("\n") if l) + "\n", 0o600)
    write("etc/gshadow", "\n".join(l.split(":")[0] + ":!::" + l.split(":")[3] for l in text(COPY + "/etc/group").split("\n") if l) + "\n", 0o600)
    write("etc/fstab", "")
    write("etc/hostname", "nyxus-twin\n")
    write("etc/machine-id", "uninitialized\n")
    write("twin-init", INIT.replace("@USER@", USER).replace("@UID@", str(uid)), 0o755)
    write("twin-check", CHECK.replace("@USER@", USER).replace("@UID@", str(uid)).replace("@TRIES@", "110"), 0o755)
    write("etc/systemd/system/twin-check.service", UNIT)
    os.makedirs(COPY + "/etc/systemd/system/multi-user.target.wants", exist_ok=True)
    os.symlink("../twin-check.service", COPY + "/etc/systemd/system/multi-user.target.wants/twin-check.service")
    for m in MASK:
        m = m if "." in m else m + ".service"
        wipe("etc/systemd/system/" + m)
        os.symlink("/dev/null", COPY + "/etc/systemd/system/" + m)
    left = [p for g in MUST_NOT for p in glob.glob(os.path.join(COPY, g))]
    name = subprocess.run(["grep", "-rlIw", "--", me, COPY + "/etc"], capture_output=True, text=True).stdout.split()
    if left:
        clean()
        sys.exit("a secret could not be taken out, the copy was removed: %s" % left)
    save("owner-name-in-etc.json", [p[len(COPY):] for p in name])


def save(name, obj):
    os.makedirs(OUT, exist_ok=True)
    with open(OUT + "/" + name, "w") as f:
        json.dump(obj, f, indent=1)


def clean():
    if not os.path.exists(COPY):
        return print("no copy")
    if os.path.realpath(COPY) != COPY or not os.path.isfile(COPY + "/" + MARK):
        sys.exit("not this program's copy: left alone")
    before, t0 = used_kb(), time.monotonic()
    subprocess.run(["find", COPY, "-xdev", "-type", "d", "!", "-perm", "-700", "-exec", "chmod", "u+rwx", "{}", "+"])
    shutil.rmtree(COPY)
    subprocess.run(["sync", "-f", WORK])
    print(json.dumps({"clean_s": round(time.monotonic() - t0, 1), "freed_mb": round((before - used_kb()) / 1024)}))


class Qmp:
    def __init__(self, path):
        self.s = socket.socket(socket.AF_UNIX)
        self.s.connect(path)
        self.f = self.s.makefile("rw")
        self.f.readline()
        self("qmp_capabilities")

    def __call__(self, cmd, **a):
        self.f.write(json.dumps({"execute": cmd, "arguments": a}) + "\n")
        self.f.flush()
        while True:
            d = json.loads(self.f.readline())
            if "return" in d or "error" in d:
                return d


def cg(name):
    path = re.search(r"0::(.*)", text("/proc/self/cgroup")).group(1)
    try:
        return text("/sys/fs/cgroup" + path + "/" + name)
    except OSError:
        return ""


def boot(o):
    base = text("/etc/greetd/config.toml")
    ses = "" if o.greeter else '\n[initial_session]\ncommand = "%s"\nuser = "%s"\n' % (o.session, USER)
    write("etc/greetd/config.toml", base + ses)
    tag = o.tag or ("greeter" if o.greeter else "desktop")
    qml = "/usr/share/nyxus/quickshell/shell.qml"
    if o.breaks:
        write(qml[1:], "this is not a shell {\n")
    out = OUT + "/" + tag
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out)
    run = "/run/user/%d/nyxus-twin" % os.getuid()
    shutil.rmtree(run, ignore_errors=True)
    os.makedirs(run, 0o700)
    r, kernel = VM + "/root/usr", "/usr/lib/modules/%s/vmlinuz" % os.uname().release
    uid, gid = os.getuid(), os.getgid()
    fsd = subprocess.Popen([r + "/lib/virtiofsd", "--socket-path", run + "/fs", "--shared-dir", COPY, "--readonly", "--sandbox", "namespace",
                            "--translate-uid", "map:0:%d:1" % uid, "--translate-gid", "map:0:%d:1" % gid, "--cache", "always", "--log-level", "warn"],
                           env=vmenv(), stdout=open(out + "/virtiofsd.log", "w"), stderr=subprocess.STDOUT)
    for _ in range(50):
        if os.path.exists(run + "/fs"):
            break
        time.sleep(0.1)
    t0 = time.monotonic()
    vm = subprocess.Popen([r + "/bin/qemu-system-x86_64", "-L", r + "/share/qemu", "-L", r + "/share/seabios", "-enable-kvm", "-cpu", "host", "-smp", str(o.cpus),
                           "-m", "%dM" % o.memory, "-object", "memory-backend-memfd,id=mem,size=%dM,share=on" % o.memory, "-machine", "q35,memory-backend=mem",
                           "-chardev", "socket,id=fs,path=" + run + "/fs", "-device", "vhost-user-fs-pci,chardev=fs,tag=nyxroot",
                           "-kernel", kernel, "-append", "root=nyxroot rootfstype=virtiofs ro init=/twin-init console=ttyS0 loglevel=4 vt.global_cursor_default=0",
                           "-nic", "none", "-display", "none", "-vga", "virtio", "-serial", "file:" + out + "/serial.log",
                           "-qmp", "unix:" + run + "/qmp,server,nowait", "-no-reboot"],
                          env=vmenv(), stdout=open(out + "/qemu.log", "w"), stderr=subprocess.STDOUT)
    marks, shots = {}, 0
    try:
        for _ in range(100):
            if os.path.exists(run + "/qmp"):
                break
            time.sleep(0.1)
        q = Qmp(run + "/qmp")
        nextshot = 14
        while time.monotonic() - t0 < o.limit and vm.poll() is None:
            time.sleep(0.25)
            now = time.monotonic() - t0
            for m in re.findall(r"TWIN (.+?) [0-9.]+\r?\n", text(out + "/serial.log")):
                if m not in marks:
                    marks[m] = round(now, 1)
                    print("%6.1f s  %s" % (now, m), flush=True)
            if now >= nextshot:
                shots, nextshot = shots + 1, now + 2.5
                q("screendump", filename="%s/at-%03ds.png" % (out, now), format="png")
            if "end" in marks or (o.greeter and "greeter" in marks and now > marks["greeter"] + 25):
                break
        q("screendump", filename=out + "/final.png", format="png")
        time.sleep(1)
        q("quit")
        vm.wait(15)
    finally:
        for p in (vm, fsd):
            if p.poll() is None:
                p.send_signal(signal.SIGTERM)
                try:
                    p.wait(10)
                except subprocess.TimeoutExpired:
                    p.kill()
        shutil.rmtree(run, ignore_errors=True)
        if o.breaks:
            os.remove(COPY + qml)
            subprocess.run(["cp", "-a", "--reflink=always", qml, COPY + qml], check=True)
    need = {"compositor", "shell-process", "layer:nyxus-bar", "layer:nyxus-desktop"}
    # three answers, never "safe": reached / not reached / could not test (the checker itself never finished)
    answer = ("sign-in screen started" if "greeter" in marks else "sign-in screen did not start") if o.greeter else (
        "could not test" if "userspace" not in marks else "desktop reached" if need <= set(marks) else "desktop NOT reached")
    cpu = re.search(r"usage_usec (\d+)", cg("cpu.stat"))
    res = {"what": tag, "answer": answer, "missing": sorted(need - set(marks)) if not o.greeter else [], "seconds": marks, "total_s": round(time.monotonic() - t0, 1), "vm_memory_mb": o.memory, "cpus": o.cpus,
           "peak_memory_mb": round(int(cg("memory.peak") or 0) / 1048576), "cpu_seconds": round(int(cpu.group(1)) / 1e6) if cpu else None}
    save(tag + "/result.json", res)
    print(json.dumps(res, indent=1))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("what", choices=("unpack", "copy", "boot", "clean"))
    ap.add_argument("--greeter", action="store_true")
    ap.add_argument("--break", dest="breaks", choices=("shell",))
    ap.add_argument("--tag", default="")
    ap.add_argument("--memory", type=int, default=3072)
    ap.add_argument("--cpus", type=int, default=6)
    ap.add_argument("--limit", type=float, default=300)
    ap.add_argument("--session", default="/usr/local/bin/nyxus-session-start")
    o = ap.parse_args()
    if os.getuid() == 0:
        sys.exit("not as root")
    {"unpack": unpack, "copy": copy, "clean": clean, "boot": lambda: boot(o)}[o.what]()


if __name__ == "__main__":
    main()
