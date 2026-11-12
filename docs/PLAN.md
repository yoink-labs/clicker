# Clicker — plan

Clicker is a free, on-device universal TV remote for iPhone. It talks to TVs
over the local network; there is no backend, no account and no analytics. The
whole product bet is design and generosity: every feature the paid apps lock
away is free here.

Owner agent: Clicker (repo `yoink-labs/clicker`). Work happens on branches and
PRs, never on `main`.

## Milestones

### 0. App shell (this branch)

- [x] XcodeGen project, app target `dev.yoinklabs.clicker`, iOS 18 minimum
- [x] Unit test and UI test targets
- [x] Info.plist: Local Network usage, Bonjour service types, local ATS
- [x] Folder architecture (`App/`, `Core/`, `DesignSystem/`, `Features/`)
- [x] Design system: color, type, spacing, radius, motion tokens
- [x] Room background, panel, keys, rocker, D-pad, gauge, sparkline components
- [x] RealityKit TV + remote hero, drag to turn
- [x] Onboarding: value, privacy, Local Network priming
- [x] Device list with demo TV and manual IP entry
- [x] Remote screen with D-pad, navigation, volume/channel, playback, apps, text
- [x] TV health sheet with real measured latency and session counts
- [x] `TVController` protocol, demo controller, discovery protocol, Bonjour browser
- [x] `PurchasesService` (StoreKit 2 ready, no products) + `Config/Clicker.storekit`
- [x] Settings, haptics, replay intro
- [x] iPhone Duo: two panes when wide, panes meet the fold in book mode,
      content up and controls down in tabletop
- [x] Adaptive shell: stacked on a narrow phone, two-pane on wide screens;
      the landscape remote becomes pad-left, keys-right
- [x] Unit tests for address parsing, health math, remote view model, app model
- [x] UI test: open the demo remote and send a key

### 1. Fire TV, then Roku

Fire TV first: arul's TV is an Insignia Fire TV.

- [x] Native ADB over TCP 5555: CNXN, AUTH with an RSA key generated and stored
      in the Keychain, OPEN `shell:input keyevent …`
- [x] On-TV "Allow USB debugging" flow: pairing card with the prompt
      explanation, retry, and a 60 s wait for the TV to allow
- [x] Discovery: `_amzn-wplay._tcp` + manual IP; resolve Bonjour names to hosts
- [x] Keys: D-pad, OK, back, home, menu, volume, mute, power
- [x] Keyboard: `input text` with escaping
- [x] App launch: `monkey -p <pkg>`, app list from `pm list packages -3`
- [x] Unit tests against a fake ADB transport (no sockets)
- [x] `Tools/MockADB` local server: real CNXN/AUTH, public key, keyevents
- [ ] Real-device check on arul's Insignia Fire TV (needs arul)
- [ ] Roku ECP: `/keypress`, `/launch`, `/query/apps`, `/query/device-info`,
      `Lit_` text keys, SSDP discovery
- [ ] `Tools/MockECP` local mock server used by Roku tests and a manual demo

### 2. Samsung Tizen, LG webOS, Google TV

- [ ] Samsung WebSocket 8001/8002 with token pairing in the Keychain
- [ ] LG SSAP 3000/3001 with on-TV prompt and client-key
- [ ] Android TV Remote v2: TLS 6467 pairing code, 6466 commands, client cert
- [ ] Fakes for every driver; shared command mapping tests
- [ ] Vizio SmartCast and Sony Bravia after the first three

### 3. Touchpad, keyboard, voice

- [ ] Touchpad mode with continuous swipe-to-direction and acceleration
- [ ] Keyboard polish: repeat, backspace, enter, clipboard paste
- [ ] On-device voice search with `SFSpeechRecognizer` → text into the TV
- [ ] Haptics per key type and a "sent" confirmation

### 4. System surfaces

- [ ] Home Screen widget: current TV + four keys
- [ ] Control Center controls (iOS 18 `ControlWidget`)
- [ ] Lock Screen widget
- [ ] Live Activity while connected
- [ ] App Intents / Shortcuts for every key and app launch

### 5. iPhone Duo, 3D, accessibility, store

- [ ] Duo design review against `iphone-duo-design-review` in every pose
- [ ] Tabletop polish: content up, controls down, nothing in the fold
- [ ] Hinge-driven 3D effect with a Reduce Motion fallback
- [ ] 3D hero polish: screen content per TV, press reactions, idle life
- [ ] VoiceOver pass, Dynamic Type audit at accessibility sizes, contrast audit
- [ ] App Store screenshots for iPhone and iPhone Duo, preview video
- [ ] Privacy page copy approved by a human before submission

## Needs arul

- [ ] **Multicast entitlement.** SSDP (UPnP M-SEARCH) needs
      `com.apple.developer.networking.multicast`, which Apple grants on request.
      Until it is approved, discovery is mDNS + manual IP. Roku can still be
      found by mDNS on some networks, but SSDP is the reliable path.
- [ ] **A physical Fire TV check.** arul's Insignia Fire TV has ADB debugging
      on, so the hardware is ready. The protocol is verified against
      `Tools/MockADB`; the remaining check is a real TV on the same Wi-Fi and
      the one-time "Allow USB debugging" prompt.
- [ ] **App Store Connect app record** for `dev.yoinklabs.clicker`, and the
      bundle id registered to team `64PUT29XZ8`.
- [ ] **Privacy policy / support URL** approved for submission. The app collects
      nothing; the page still needs a human sign-off.
- [ ] **Monetization decision.** Core features stay free. If we add an optional
      tip jar or cosmetic pack later, the `PurchasesService` hook and
      `Config/Clicker.storekit` are ready.

## Open source to evaluate

Read for ideas and protocol details; copy only MIT / Apache-2.0 / BSD code, with
attribution in `THIRD_PARTY_NOTICES.md`. GPL/AGPL/LGPL code is read-only unless
arul says otherwise, and must be flagged in the PR.

| Area | Projects to read | Notes |
| --- | --- | --- |
| ADB over network | `python-adb`, `adbkit`, Swift/ObjC ADB ports | Protocol framing, RSA auth, key event names |
| Roku ECP | `node-roku`, `roku-ecp`, Home Assistant `roku` | ECP is documented and small |
| Samsung Tizen | `samsungtvws` | WebSocket channel names, token pairing |
| LG webOS | `aiowebostv`, `lgtv2` | SSAP handshake, client-key |
| Android TV | `androidtvremote2` | TLS pairing, protobuf messages |
| Discovery | `python-zeroconf`, HA integrations | Service type names and TXT records |

No third-party code has been copied into this repository yet.

## Working agreements

- One focused PR per milestone step, with simulator proof in the description.
- Do not merge your own PRs.
- Keep this file and `README.md` current.
- Every UI PR gets an iPhone Duo design review pass.
