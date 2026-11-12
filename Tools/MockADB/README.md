# Mock ADB server

A tiny Fire TV stand-in for protocol proof on a Mac. It listens on TCP 5555,
does the real CNXN/AUTH handshake, waits like the on-TV “Allow USB debugging”
prompt, then answers shell streams and prints every keyevent.

```sh
python3 Tools/MockADB/mock_adb.py --port 5555 --pair-delay 4
```

In Clicker:

1. Add a TV by IP: `127.0.0.1`, port `5555`, brand Fire TV. (The simulator
   reaches the Mac's loopback.)
2. Tap it. The pairing card appears; the mock logs the public key and waits
   `--pair-delay` seconds, then accepts.
3. Tap keys. The mock prints `OPEN shell:input keyevent 19`, `23`, etc.
4. Tap Apps; the mock answers `pm list packages -3`.

Or launch the app with `--mock-adb` to seed `127.0.0.1:5555` and open the
remote immediately:

```sh
xcrun simctl launch booted dev.yoinklabs.clicker --mock-adb
```

`--no-auth` skips the prompt for a quick connection test. The mock does not
verify the RSA signature; `ADBTests` checks the key blob and the client signs
the token with the Keychain key.
