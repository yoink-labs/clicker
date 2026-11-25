# Mock Roku ECP server

A tiny Roku stand-in for protocol proof on a Mac. It speaks the HTTP side of
Roku's External Control Protocol (ECP) on port 8060: it answers
`/query/device-info`, `/query/apps`, `/query/active-app` and
`/query/icon/<id>`, accepts `POST /keypress/<Key>`, `/keydown`, `/keyup` and
`/launch/<id>`, and prints each one. `Lit_` keys also show the character
they type.

```sh
python3 Tools/MockECP/mock_ecp.py            # a Roku TV on 127.0.0.1:8060
python3 Tools/MockECP/mock_ecp.py --stick    # a streaming stick (is-tv false)
python3 Tools/MockECP/mock_ecp.py --deny     # 403s, like Control by mobile apps set to Disabled
python3 Tools/MockECP/mock_ecp.py --port 9060 --name "Den TV" --power-mode DisplayOff
```

Use `--host 0.0.0.0` to reach it from a phone on the same Wi-Fi.

In Clicker:

1. Add a TV by IP: `127.0.0.1`, port `8060`, brand Roku. (The simulator
   reaches the Mac's loopback.)
2. Tap it. The mock logs `GET /query/device-info` and the remote connects.
3. Tap keys. The mock prints `KEYPRESS Up`, `KEYPRESS Select`, and so on.
   Typed text arrives as one `Lit_` key per character.
4. Tap Apps; the mock answers `/query/apps`, and opening one logs `LAUNCH 12`.

With `--stick`, volume, channel and number keys are dimmed. With `--deny`,
the connect error explains the Control by mobile apps setting.

## `--mock-ecp` launch argument

Not wired yet. To add it, put this next to the `--mock-adb` block in
`AppModel.live()`:

```swift
// A local mock Roku ECP server on the Mac.
if arguments.contains("--mock-ecp") {
    if let device = model.addManualDevice(host: "127.0.0.1", port: 8060, brand: .roku) {
        model.navigationPath = [device]
    }
}
```

Then:

```sh
xcrun simctl launch booted dev.yoinklabs.clicker --mock-ecp
```

## Limits

The mock answers 400 for key names that are not in Roku's ECP docs, so typos
show up. A real Roku may answer differently. It does not model power states,
active apps or text fields; it only proves what the app sends.
