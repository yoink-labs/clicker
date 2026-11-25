#!/usr/bin/env python3
"""A tiny Roku External Control Protocol (ECP) server for a Mac.

It answers /query/device-info and /query/apps with Roku-shaped XML, accepts
POST /keypress, /keydown, /keyup and /launch, and prints every one, so you
can see the exact keys the app sends.

    python3 Tools/MockECP/mock_ecp.py --port 8060
    # then add 127.0.0.1:8060 as a Roku in Clicker

Use it for protocol proof; it is not a full Roku. Requires Python 3.9+ and
nothing else.
"""

from __future__ import annotations

import argparse
import struct
import time
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote
from xml.sax.saxutils import escape

# Key names from Roku's ECP docs. The mock answers 400 for anything else so
# typos show up; a real Roku may behave differently.
KNOWN_KEYS = {
    "Home", "Rev", "Fwd", "Play", "Select", "Left", "Right", "Down", "Up",
    "Back", "InstantReplay", "Info", "Backspace", "Search", "Enter",
    "FindRemote", "VolumeDown", "VolumeMute", "VolumeUp", "PowerOff",
    "PowerOn", "Power", "ChannelUp", "ChannelDown", "InputTuner",
    "InputHDMI1", "InputHDMI2", "InputHDMI3", "InputHDMI4", "InputAV1",
}

APPS = [
    ("12", "appl", "5.1.0", "Netflix"),
    ("837", "appl", "2.21.0", "YouTube"),
    ("13", "appl", "14.0.0", "Prime Video"),
    ("291097", "appl", "1.40.0", "Disney+"),
    ("2285", "appl", "7.0.0", "Hulu"),
    ("13535", "appl", "8.0.0", "Plex"),
    ("999999", "appl", "1.0.0", "Mock Channel"),
]

TV_INPUTS = [
    ("tvinput.hdmi1", "tvin", "1.0.0", "HDMI 1"),
    ("tvinput.dtv", "tvin", "1.0.0", "Live TV"),
]

def tiny_png() -> bytes:
    """A 1x1 transparent PNG, for /query/icon/<id>."""
    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    header = struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0)
    pixels = zlib.compress(b"\x00\x00\x00\x00\x00")
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", pixels) + chunk(b"IEND", b"")


ICON_PNG = tiny_png()


def device_info_xml(name: str, is_tv: bool, power_mode: str) -> str:
    model = "Mock Roku TV" if is_tv else "Mock Roku Stick"
    fields = {
        "udn": "29380000-0800-1025-80a4-000000000000",
        "serial-number": "MOCK00000000",
        "device-id": "MOCK0000000",
        "vendor-name": "Roku",
        "model-number": "0000X",
        "model-name": model,
        "friendly-device-name": name,
        "friendly-model-name": model,
        "default-device-name": f"{model} - MOCK00000000",
        "user-device-name": name,
        "software-version": "0.0.0",
        "is-tv": "true" if is_tv else "false",
        "is-stick": "false" if is_tv else "true",
        "supports-suspend": "true" if is_tv else "false",
        "supports-find-remote": "true",
        "power-mode": power_mode,
        "ecp-setting-mode": "default",
    }
    body = "\n".join(f"    <{k}>{escape(v)}</{k}>" for k, v in fields.items())
    return f'<?xml version="1.0" encoding="UTF-8" ?>\n<device-info>\n{body}\n</device-info>\n'


def apps_xml(apps: list[tuple[str, str, str, str]]) -> str:
    rows = "\n".join(
        f'    <app id="{escape(i)}" type="{t}" version="{v}">{escape(n)}</app>'
        for i, t, v, n in apps
    )
    return f'<?xml version="1.0" encoding="UTF-8" ?>\n<apps>\n{rows}\n</apps>\n'


def describe_key(key: str) -> str:
    if key.startswith("Lit_"):
        return f"{key}  -> types {unquote(key[4:])!r}"
    return key


class Handler(BaseHTTPRequestHandler):
    server_version = "Roku/12.5.0 UPnP/1.0 MockECP/1.0"
    config: argparse.Namespace

    def log_message(self, fmt: str, *args) -> None:
        pass  # Our own log lines are clearer.

    def log(self, line: str) -> None:
        stamp = time.strftime("%H:%M:%S")
        print(f"[{stamp}] {self.client_address[0]} {line}", flush=True)

    def reply(self, status: int, body: bytes = b"", content_type: str = "text/xml; charset=utf-8") -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def denied(self) -> bool:
        if self.config.deny:
            self.log(f"{self.command} {self.path}  -> 403 (Control by mobile apps disabled)")
            self.reply(403)
            return True
        return False

    def do_GET(self) -> None:
        if self.denied():
            return
        path = self.path.split("?", 1)[0]
        cfg = self.config
        if path == "/query/device-info":
            self.log("GET /query/device-info")
            body = device_info_xml(cfg.name, not cfg.stick, cfg.power_mode)
            self.reply(200, body.encode())
        elif path == "/query/apps":
            self.log("GET /query/apps")
            apps = APPS + ([] if cfg.stick else TV_INPUTS)
            self.reply(200, apps_xml(apps).encode())
        elif path == "/query/active-app":
            self.log("GET /query/active-app")
            body = '<?xml version="1.0" encoding="UTF-8" ?>\n<active-app>\n    <app>Roku</app>\n</active-app>\n'
            self.reply(200, body.encode())
        elif path.startswith("/query/icon/"):
            self.log(f"GET {path}")
            self.reply(200, ICON_PNG, "image/png")
        else:
            self.log(f"GET {path}  -> 404")
            self.reply(404)

    do_HEAD = do_GET

    def do_POST(self) -> None:
        length = int(self.headers.get("Content-Length") or 0)
        if length:
            self.rfile.read(length)
        if self.denied():
            return
        path = self.path.split("?", 1)[0]
        parts = path.strip("/").split("/", 1)
        if len(parts) != 2:
            self.log(f"POST {path}  -> 404")
            self.reply(404)
            return
        action, target = parts

        if action in ("keypress", "keydown", "keyup"):
            if target.startswith("Lit_") or target in KNOWN_KEYS:
                self.log(f"{action.upper():8} {describe_key(target)}")
                self.reply(200)
            else:
                self.log(f"{action.upper():8} {target}  -> 400 (unknown key)")
                self.reply(400)
        elif action == "launch":
            app_id = unquote(target)
            ids = {a[0] for a in APPS + TV_INPUTS}
            if app_id in ids:
                self.log(f"LAUNCH   {app_id}")
                self.reply(200)
            else:
                self.log(f"LAUNCH   {app_id}  -> 404 (not installed)")
                self.reply(404)
        else:
            self.log(f"POST {path}  -> 404")
            self.reply(404)


def main() -> None:
    parser = argparse.ArgumentParser(description="Mock Roku ECP server")
    parser.add_argument("--host", default="127.0.0.1", help="address to bind (0.0.0.0 for a phone on Wi-Fi)")
    parser.add_argument("--port", type=int, default=8060)
    parser.add_argument("--name", default="Mock Roku", help="user-device-name to report")
    parser.add_argument("--stick", action="store_true", help="report a streaming stick (is-tv false)")
    parser.add_argument("--power-mode", default="PowerOn", help="power-mode to report, e.g. DisplayOff")
    parser.add_argument("--deny", action="store_true", help="answer 403, like Control by mobile apps set to Disabled")
    args = parser.parse_args()

    Handler.config = args
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    kind = "stick" if args.stick else "TV"
    print(f"Mock Roku {kind} '{args.name}' on http://{args.host}:{args.port}/", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
