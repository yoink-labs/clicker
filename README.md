# Clicker

Clicker is a Yoink Labs iOS app: a universal TV remote for iPhone. Yoinks "TV Remote - Universal Control"
(App Store id 1539090879). Runs fully on-device: the phone talks to TVs over the local network
(Roku ECP, Samsung Tizen, LG webOS, Google/Android TV Remote v2, Fire TV, Vizio, Sony). No backend.

Owner agent: Clicker. Read [`AGENTS.md`](AGENTS.md) and the Yoink Labs guide in
[`.agents/skills/yoink-labs/SKILL.md`](.agents/skills/yoink-labs/SKILL.md) first.

- Platform: SwiftUI, iOS 18+, XcodeGen (`project.yml`), bundle id `dev.yoinklabs.clicker`
- **Everything is free.** Every brand, every remote feature, no ads, no locks.
  The `PurchasesService` protocol and `Config/Clicker.storekit` are the only
  monetization seam, and no product is wired.
- No account, no cloud, no analytics. Local network only.
- Optimized for iPhone Duo: split view when open, fold-aware tabletop controls,
  and every screen adapts to size class rather than a device model.

## Status

The app shell is in place and runs in the simulator: onboarding, device
discovery (Bonjour), manual IP entry, the full remote, the TV health dashboard,
settings, and a working demo TV. The Fire TV driver is in: native ADB over
TCP 5555, a Keychain RSA key, the on-TV allow-prompt pairing card, keyevents,
text and app launch. It is verified end to end against
[`Tools/MockADB`](Tools/MockADB/README.md); the real Insignia TV check is next,
then Roku. See [`docs/PLAN.md`](docs/PLAN.md).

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

The project file is generated from `project.yml`; do not hand-edit
`Clicker.xcodeproj`.

## Structure

```
Clicker/
  App/            app entry, root shell, app model, settings store
  Core/           models, TVController protocol, discovery, health, utilities
  DesignSystem/   tokens and reusable components
  Features/       Onboarding, Devices, Remote, Stage (3D), Settings
Tests/            ClickerTests (Swift Testing), ClickerUITests (XCTest)
Tools/            IconGenerator, MockADB; MockECP later
docs/             PLAN.md, DESIGN.md
```

## Design

The visual world, tokens and iPhone Duo behavior are documented in
[`docs/DESIGN.md`](docs/DESIGN.md). Third-party attribution lives in
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
