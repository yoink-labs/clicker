#!/usr/bin/env python3
"""A tiny ADB-over-TCP server that pretends to be a Fire TV.

It speaks the real CNXN/AUTH handshake, accepts the first RSA key the app
sends, waits like the on-TV "Allow USB debugging" prompt, then answers shell
streams. Every OPEN is printed, so you can see the exact keyevents the app
sends.

    python3 Tools/MockADB/mock_adb.py --port 5555
    # then add 127.0.0.1:5555 as a Fire TV in Clicker, or launch the app with
    # --mock-adb

Use it for protocol proof on a Mac; it does not verify the RSA signature (the
unit tests cover the key format). Requires Python 3.9+ and nothing else.
"""

from __future__ import annotations

import argparse
import os
import socket
import struct
import threading
import time

CNXN = 0x4E584E43
AUTH = 0x48545541
OPEN = 0x4E45504F
OKAY = 0x59414B4F
CLSE = 0x45534C43
WRTE = 0x45545257
VERSION = 0x01000001
MAX_PAYLOAD = 256 * 1024

AUTH_TOKEN = 1
AUTH_SIGNATURE = 2
AUTH_PUBLIC_KEY = 3

PACKAGES = [
    "com.amazon.avod",
    "com.netflix.ninja",
    "com.amazon.firetv.youtube",
    "com.disney.disneyplus",
    "com.plexapp.android",
    "com.spotify.tv.android",
]


def pack(command: int, arg0: int, arg1: int, payload: bytes = b"") -> bytes:
    header = struct.pack(
        "<IIIIII",
        command,
        arg0,
        arg1,
        len(payload),
        sum(payload) & 0xFFFFFFFF,
        command ^ 0xFFFFFFFF,
    )
    return header + payload


def recv_exact(sock: socket.socket, count: int) -> bytes:
    data = b""
    while len(data) < count:
        chunk = sock.recv(count - len(data))
        if not chunk:
            raise ConnectionError("peer closed")
        data += chunk
    return data


def recv_packet(sock: socket.socket) -> tuple[int, int, int, bytes]:
    header = recv_exact(sock, 24)
    command, arg0, arg1, length, _checksum, _magic = struct.unpack("<IIIIII", header)
    payload = recv_exact(sock, length) if length else b""
    return command, arg0, arg1, payload


def send(sock: socket.socket, command: int, arg0: int, arg1: int, payload: bytes = b"") -> None:
    sock.sendall(pack(command, arg0, arg1, payload))


def shell_response(service: str) -> bytes:
    if service.startswith("shell:pm list packages"):
        return "\n".join(f"package:{package}" for package in PACKAGES).encode() + b"\n"
    if service.startswith("shell:echo"):
        return b"ok\n"
    return b""


def handle(client: socket.socket, address: tuple[str, int], pair_delay: float, no_auth: bool) -> None:
    print(f"[mock] connection from {address[0]}:{address[1]}", flush=True)
    try:
        command, arg0, arg1, payload = recv_packet(client)
        if command != CNXN:
            print(f"[mock] expected CNXN, got 0x{command:08x}", flush=True)
            return
        print(f"[mock] CNXN version=0x{arg0:08x} maxdata={arg1} banner={payload!r}", flush=True)

        if no_auth:
            send(client, CNXN, VERSION, MAX_PAYLOAD, b"device::ro.product.name=mock;")
            print("[mock] accepted without pairing", flush=True)
        else:
            token = os.urandom(20)
            send(client, AUTH, AUTH_TOKEN, 0, token)
            print("[mock] AUTH token sent", flush=True)

            while True:
                command, arg0, arg1, payload = recv_packet(client)
                if command != AUTH:
                    print(f"[mock] expected AUTH, got 0x{command:08x}", flush=True)
                    return
                if arg0 == AUTH_SIGNATURE:
                    print(f"[mock] AUTH signature {len(payload)} bytes", flush=True)
                    send(client, AUTH, AUTH_TOKEN, 0, os.urandom(20))
                elif arg0 == AUTH_PUBLIC_KEY:
                    key = payload.rstrip(b"\0").decode("utf-8", "replace")
                    print(f"[mock] AUTH public key: {key}", flush=True)
                    print(
                        f"[mock] TV prompt: allow this key? auto in {pair_delay:.1f}s",
                        flush=True,
                    )
                    time.sleep(pair_delay)
                    send(client, CNXN, VERSION, MAX_PAYLOAD, b"device::ro.product.name=mock;")
                    print("[mock] allowed; CNXN sent", flush=True)
                    break
                else:
                    print(f"[mock] unknown AUTH arg0={arg0}", flush=True)

        while True:
            command, arg0, arg1, payload = recv_packet(client)
            if command == OPEN:
                local_id = arg0
                service = payload.rstrip(b"\0").decode("utf-8", "replace")
                print(f"[mock] OPEN {service}", flush=True)
                remote_id = 1000 + (local_id % 1000)
                send(client, OKAY, remote_id, local_id)
                output = shell_response(service)
                if output:
                    send(client, WRTE, remote_id, local_id, output)
                send(client, CLSE, remote_id, local_id)
            elif command == CLSE:
                break
            elif command == OKAY:
                continue
            else:
                print(f"[mock] ignoring 0x{command:08x}", flush=True)
    except (ConnectionError, OSError):
        pass
    finally:
        client.close()
        print(f"[mock] disconnected {address[0]}:{address[1]}", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description="Mock Fire TV ADB server")
    parser.add_argument("--port", type=int, default=5555)
    parser.add_argument("--pair-delay", type=float, default=2.0)
    parser.add_argument("--no-auth", action="store_true")
    args = parser.parse_args()

    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(("0.0.0.0", args.port))
    server.listen(4)
    print(f"[mock] listening on 0.0.0.0:{args.port} (pair delay {args.pair_delay}s)", flush=True)

    try:
        while True:
            client, address = server.accept()
            threading.Thread(
                target=handle,
                args=(client, address, args.pair_delay, args.no_auth),
                daemon=True,
            ).start()
    except KeyboardInterrupt:
        print("\n[mock] stopping", flush=True)
    finally:
        server.close()


if __name__ == "__main__":
    main()
