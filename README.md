# remote (working name)

Yoink Labs iOS app: a universal TV remote for iPhone. Yoinks "TV Remote - Universal Control"
(App Store id 1539090879). Runs fully on-device: the phone talks to TVs over the local network
(Roku ECP, Samsung Tizen, LG webOS, Google/Android TV Remote v2, Fire TV, Vizio, Sony). No backend.

Owner agent: Remote Worker. Read [`AGENTS.md`](AGENTS.md) and the Yoink Labs guide in
[`.agents/skills/yoink-labs/SKILL.md`](.agents/skills/yoink-labs/SKILL.md) first.

- Platform: SwiftUI, iOS 18+, XcodeGen (`project.yml`), bundle id prefix `dev.yoinklabs.remote`
- Monetization: StoreKit 2 subscription; premium features are software locks
