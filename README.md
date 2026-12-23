# Clicker

Clicker is a Yoink Labs iOS app: a universal TV remote for iPhone. Yoinks "TV Remote - Universal Control"
(App Store id 1539090879). Runs fully on-device: the phone talks to TVs over the local network
(Roku ECP, Samsung Tizen, LG webOS, Google/Android TV Remote v2, Fire TV, Vizio, Sony). No backend.

Owner agent: Clicker. Read [`AGENTS.md`](AGENTS.md) and the Yoink Labs guide in
[`.agents/skills/yoink-labs/SKILL.md`](.agents/skills/yoink-labs/SKILL.md) first.

- Platform: SwiftUI, iOS 18+, XcodeGen (`project.yml`), bundle id `com.yoinklabs.clicker`
- **Everything is free.** Every brand, every remote feature, no ads, no locks.
  The `PurchasesService` protocol and `Config/Clicker.storekit` are the only
  monetization seam, and no product is wired.
- No account, no cloud, no analytics. Local network only.
- Optimized for iPhone Duo: split view when open, fold-aware tabletop controls,
  and every screen adapts to size class rather than a device model.

## Status

Version 1.0.0 (build 1) is ready to archive for internal TestFlight.

- **Drivers:**
  - Fire TV over native ADB.
  - Roku ECP.
  - Samsung Tizen WebSocket with token pairing.
  - LG webOS SSAP with an on-TV prompt.
  - Google TV / Android TV Remote v2 with code pairing and a client certificate made on the iPhone.
  - Vizio isn't supported yet. Sony Bravia TVs run Google TV and use that driver.
- **Remote:**
  - Three faces: buttons, touchpad, and a number pad with colour keys.
  - Holding arrows, volume or channel repeats the key.
  - Live keyboard, and voice search that runs on-device when the language allows.
  - Keys a TV lacks are dimmed.
  - It reconnects once if a socket drops.
  - It works in portrait, landscape and every iPhone Duo pose.
- **TVs:**
  - Discovery uses Bonjour plus a unicast sweep of the local /24.
  - TVs are saved and can be renamed, favorited or forgotten.
  - The last TV reopens on launch.
- **System:**
  - Home Screen and Lock Screen widgets.
  - Control Center controls.
  - A Live Activity with Dynamic Island keys.
  - Siri and Shortcuts phrases.

How each driver is verified:
- Fire TV and Roku run end to end against [`Tools/MockADB`](Tools/MockADB/README.md) and [`Tools/MockECP`](Tools/MockECP/README.md).
- Samsung, LG and Google TV are tested against in-process fakes.
- None has been tried on a real TV yet.

See [`docs/PLAN.md`](docs/PLAN.md), including the "Needs arul" list.

## Build

```sh
xcodegen generate
open Clicker.xcodeproj
```

Or build and test from the command line:

```sh
xcodebuild -project Clicker.xcodeproj -scheme Clicker \
  -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Mock TVs for end-to-end runs: start `Tools/MockADB/mock_adb.py` or
`Tools/MockECP/mock_ecp.py`, then launch with `--mock-adb` or `--mock-ecp`.

### TestFlight

On a Mac signed in to team `64PUT29XZ8`: `xcodegen generate`, open the
project, Product › Archive, then Distribute App › TestFlight Internal Only.
Automatic signing creates profiles for `com.yoinklabs.clicker` and
`com.yoinklabs.clicker.widgets`. Bump `CURRENT_PROJECT_VERSION` in
`project.yml` for every upload.

The project file is generated from `project.yml`; do not hand-edit
`Clicker.xcodeproj`.

## Structure

```
Clicker/
  App/            app entry, root shell, app model, settings store
  Core/           models, TVController protocol, drivers, discovery, health
  Shared/         intents and Live Activity types shared with the widget extension
  DesignSystem/   tokens and reusable components
  Features/       Onboarding, Devices, Remote, Stage (3D), Settings
ClickerWidgets/   widgets, Control Center controls, Live Activity UI
Tests/            ClickerTests (Swift Testing), ClickerUITests (XCTest)
Tools/            IconGenerator, MockADB, MockECP
docs/             PLAN.md, DESIGN.md
```

## Design

The visual world, tokens and iPhone Duo behavior are documented in
[`docs/DESIGN.md`](docs/DESIGN.md). Third-party attribution lives in
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

## License

Open source under the [MIT License](LICENSE). The streaming app
icons belong to their owners and are not covered by it; see
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
