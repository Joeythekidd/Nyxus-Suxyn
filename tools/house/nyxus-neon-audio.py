#!/usr/bin/env python3
"""Serve Neon Abyss and relay Nyxus's existing local beat telemetry."""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import signal
import sys
from pathlib import Path

from aiohttp import WSMsgType, web


def arguments() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--scene", required=True, type=Path)
    parser.add_argument("--artwork", required=True, type=Path)
    parser.add_argument("--port-file", required=True, type=Path)
    parser.add_argument("--udp-port", type=int, default=46781)
    return parser.parse_args()


async def serve() -> None:
    args = arguments()
    for asset in (args.scene, args.artwork):
        if not asset.is_file():
            raise FileNotFoundError(f"Neon scene asset is missing: {asset}")
    if not 1 <= args.udp_port <= 65535:
        raise ValueError("UDP port must be between 1 and 65535")

    clients: set[web.WebSocketResponse] = set()
    latest: dict[str, object] = {"hot": False, "sp": []}
    version = [0]
    transport: asyncio.DatagramTransport | None = None

    def ingest(payload: bytes) -> None:
        try:
            state = json.loads(payload)
        except (json.JSONDecodeError, UnicodeDecodeError):
            return
        if not isinstance(state, dict):
            return
        latest.clear()
        latest.update(state)
        version[0] += 1

    class BeatReceiver(asyncio.DatagramProtocol):
        def datagram_received(self, data: bytes, _address: tuple[str, int]) -> None:
            ingest(data)

    async def scene(_request: web.Request) -> web.FileResponse:
        return web.FileResponse(args.scene, headers={"Cache-Control": "no-store"})

    async def artwork(_request: web.Request) -> web.FileResponse:
        return web.FileResponse(args.artwork, headers={"Cache-Control": "no-store"})

    async def beat_socket(request: web.Request) -> web.WebSocketResponse:
        socket = web.WebSocketResponse(heartbeat=20.0, max_msg_size=0)
        await socket.prepare(request)
        clients.add(socket)
        await socket.send_json(latest)
        try:
            async for message in socket:
                if message.type in (WSMsgType.ERROR, WSMsgType.CLOSE, WSMsgType.CLOSED):
                    break
        finally:
            clients.discard(socket)
        return socket

    app = web.Application()
    app.router.add_get("/", scene)
    app.router.add_get("/NeonFantasy.svg", artwork)
    app.router.add_get("/beat", beat_socket)
    runner = web.AppRunner(app, access_log=None)
    await runner.setup()
    loop = asyncio.get_running_loop()
    current_task = asyncio.current_task()
    assert current_task is not None
    for caught_signal in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(caught_signal, current_task.cancel)

    try:
        site = web.TCPSite(runner, "127.0.0.1", 0)
        await site.start()
        transport, _ = await loop.create_datagram_endpoint(
            BeatReceiver,
            local_addr=("127.0.0.1", args.udp_port),
        )
        server = site._server
        if server is None:
            raise RuntimeError("local scene server did not start")
        port = server.sockets[0].getsockname()[1]
        args.port_file.parent.mkdir(parents=True, exist_ok=True)
        temporary = args.port_file.with_suffix(".tmp")
        temporary.write_text(f"{port}\n", encoding="ascii")
        os.replace(temporary, args.port_file)
        print(f"neon-audio: serving on 127.0.0.1:{port}", flush=True)

        last_sent = -1
        while True:
            await asyncio.sleep(1.0 / 30.0)
            if not clients or last_sent == version[0]:
                continue
            last_sent = version[0]
            payload = json.dumps(latest, separators=(",", ":"))
            dead = []
            for client in tuple(clients):
                try:
                    await client.send_str(payload)
                except (ConnectionError, RuntimeError):
                    dead.append(client)
            for client in dead:
                clients.discard(client)
    finally:
        args.port_file.unlink(missing_ok=True)
        if transport is not None:
            transport.close()
        await runner.cleanup()


def main() -> None:
    try:
        asyncio.run(serve())
    except asyncio.CancelledError:
        pass
    except Exception as exc:
        print(f"nyxus-neon-audio: {exc}", file=sys.stderr, flush=True)
        raise


if __name__ == "__main__":
    main()
