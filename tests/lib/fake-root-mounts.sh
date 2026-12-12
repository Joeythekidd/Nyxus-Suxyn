#!/usr/bin/env bash
# fake-root-mounts.sh FAKE_HOME FAKE_OPT KEEP_DIR CMD [ARG...]
# Run INSIDE `unshare -rm` (user + mount namespace, fake root, no sudo): show FAKE_HOME as /home and FAKE_OPT as
# /opt, keep KEEP_DIR (the test's own temp dir: stubs, copies of the scripts, fixtures) reachable at its usual
# path, then exec CMD.
#
# WHY (audit R4, 12-11): the old one-liner `mount --bind FAKE_HOME /home && mount --bind FAKE_OPT /opt` only works
# when the test's temp dir is OUTSIDE /home: with TMPDIR under /home (an agent's scratch, a sealed runner HOME) the
# first bind hides the temp dir, so FAKE_OPT, the stubs and the script under test vanish and the test fails for a
# reason that has nothing to do with the code. Order-independent now:
#   /opt first (its source is still visible), then, when KEEP_DIR is under /home: hold KEEP_DIR open on fd 9, put
#   an empty tmpfs on /home, re-attach KEEP_DIR at the same path from the fd, and bind each FAKE_HOME/<user>
#   to /home/<user>. Outside /home the plain bind is used, exactly as before.
# What the command sees under /home: the fake users, plus (when KEEP_DIR is under /home) the bare directory chain
# leading to KEEP_DIR, which holds no .local/ of its own (a user with nothing installed).
set -e
[ $# -ge 4 ] || { echo "usage: fake-root-mounts.sh FAKE_HOME FAKE_OPT KEEP_DIR CMD..." >&2; exit 2; }
fh=$1 fo=$2 keep=$3; shift 3
mount --bind "$fo" /opt
case "$keep/" in
  /home/*)
    exec 9<"$keep"
    mount -t tmpfs -o mode=0755 nyx-fake-home /home
    mkdir -p "$keep"
    mount --no-canonicalize --bind /proc/self/fd/9 "$keep"   # no-canonicalize: util-linux would resolve the fd link to its (now hidden) path
    exec 9<&-
    for d in "$fh"/*/; do
      [ -d "$d" ] || continue
      n=$(basename "$d"); mkdir -p "/home/$n"; mount --bind "$d" "/home/$n"
    done ;;
  *) mount --bind "$fh" /home ;;
esac
exec "$@"
