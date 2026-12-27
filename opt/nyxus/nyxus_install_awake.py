#!/usr/bin/env python3
"""Keep Calamares awake without changing any session preferences.

Wayland inhibition covers Quickshell's saver/lock timers and hypridle.
logind inhibition covers automatic sleep. Neither helper is daemonized.
The QML peer exits on socket disconnect even if this supervisor is killed.
"""

import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
import tempfile


def stop(process):
    if process is not None and process.poll() is None:
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            process.wait()
            return
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()


def run(installer):
    peer = None
    awake = None
    child = None
    previous = {}

    def interrupted(signum, _frame):
        raise InterruptedError(signum)

    try:
        for signum in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            previous[signum] = signal.signal(signum, interrupted)
        with tempfile.TemporaryDirectory(prefix="nyxus-installer-") as runtime:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
                address = str(Path(runtime) / "awake.sock")
                server.bind(address)
                server.listen(1)
                server.settimeout(10)
                env = dict(os.environ, NYXUS_INSTALLER_SOCKET=address)
                awake = subprocess.Popen(
                    ["qs", "--path", str(Path(__file__).with_name("installer-awake.qml"))],
                    env=env, start_new_session=True,
                )
                peer, _ = server.accept()
                peer.settimeout(10)
                with peer.makefile("rb") as ready:
                    if ready.readline(32) != b"ready\n":
                        raise RuntimeError("Wayland idle inhibitor did not become ready")
                child = subprocess.Popen(
                    ["systemd-inhibit", "--what=idle:sleep", "--mode=block",
                     "--who=Nyxus installer", "--why=Installing Nyxus", installer],
                    start_new_session=True,
                )
                result = child.wait()
                return result if result >= 0 else 128 - result
    except InterruptedError as error:
        return 128 + error.args[0]
    except (OSError, RuntimeError) as error:
        print(f"[nyxus-install-live] unable to keep installer awake: {error}", file=sys.stderr)
        return 1
    finally:
        # Ignore repeated termination while reaping the installer and helpers.
        for signum in previous:
            signal.signal(signum, signal.SIG_IGN)
        stop(child)
        if peer is not None:
            peer.close()
        stop(awake)
        for signum, handler in previous.items():
            signal.signal(signum, handler)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: nyxus_install_awake.py CALAMARES")
    sys.exit(run(sys.argv[1]))
