# Third-party notices

Clicker borrows ideas from other open-source projects in this space. This file
records anything copied or ported into the app, with the license text and
source URL. Reading a project for protocol details is not copying; only code
that ends up in this repository needs attribution here.

## Copied code

Nothing yet.

## ADB protocol

The ADB framing and the Android `RSAPublicKey` blob format are implemented
from the public Android protocol; no code was copied. The format and the
Montgomery `n0inv` lifting are documented in:

- AOSP `system/core/libcrypto_utils/android_pubkey.cpp` (Apache-2.0)
- AOSP `system/adb` protocol documentation (Apache-2.0)
- `libadb` key-format notes (MIT)

## Protocol references

These projects are being read for protocol details and design ideas. Before any
code is ported, its license is confirmed and added above.

| Project | Area | License to confirm |
| --- | --- | --- |
| [`python-adb`](https://github.com/google/python-adb) | ADB framing and auth | Apache-2.0 |
| [`adbkit`](https://github.com/openstf/adbkit) | ADB client behavior | Apache-2.0 |
| [`node-roku`](https://github.com/bschwind/node-roku) | Roku ECP | MIT |
| [`samsungtvws`](https://github.com/xchwarze/samsung-tv-ws-api) | Samsung Tizen WebSocket | MIT |
| [`aiowebostv`](https://github.com/home-assistant-libs/aiowebostv) | LG webOS SSAP | MIT |
| [`androidtvremote2`](https://github.com/tronikos/androidtvremote2) | Android TV Remote v2 | Apache-2.0 |
| [Home Assistant](https://github.com/home-assistant/core) integrations | Discovery and per-brand quirks | Apache-2.0 |

## App icons

The app launcher uses the official icons of the apps it can launch, so people
can recognise them. Those icons are trademarks of their respective owners and
are not covered by this repository's license. They were fetched from the
public iTunes Search API for development; replace them with licensed assets if
a rights holder asks.

The Clicker app icon, grain texture and the 3D scene are generated from code
in `Tools/IconGenerator` and `Clicker/Features/Stage`.
