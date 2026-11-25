import SwiftUI

struct OnboardingView: View {
    static let stepCount = 3

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fold = FoldInfo()

    private var step: Int { app.onboardingStep }
    private var isWide: Bool {
        sizeClass == .regular || verticalSizeClass == .compact
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                RoomBackground()

                if fold.isActive && fold.isTabletop {
                    tabletopLayout(size: proxy.size)
                } else if isWide {
                    wideLayout(size: proxy.size)
                } else {
                    narrowLayout(size: proxy.size)
                }

                topBar
            }
            .ignoresSafeArea(edges: .bottom)
            .foldAware($fold)
        }
        .animation(reduceMotion ? nil : Motion.reveal, value: step)
    }

    private func tabletopLayout(size: CGSize) -> some View {
        VStack(spacing: 0) {
            art(isWide: true)
                .frame(height: max(fold.frame.minY, 160))
                .frame(maxWidth: .infinity)

            copyBlock
                .padding(.horizontal, Spacing.xxl)
                .padding(.bottom, Spacing.xl)
                .frame(maxWidth: 620, alignment: .leading)

            Spacer(minLength: 0)
        }
        .id(step)
        .transition(.opacity)
    }

    // MARK: - Layouts

    private func narrowLayout(size: CGSize) -> some View {
        ZStack(alignment: .bottom) {
            art(isWide: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, size.height * 0.36)

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.30),
                    .init(color: Palette.ink.opacity(0.55), location: 0.52),
                    .init(color: Palette.ink.opacity(0.97), location: 0.74),
                    .init(color: Palette.ink, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            copyBlock
                .padding(.horizontal, Spacing.xl)
                .padding(.bottom, Spacing.xl)
        }
        .id(step)
        .transition(
            .asymmetric(
                insertion: .opacity.combined(with: .offset(y: 16)),
                removal: .opacity
            )
        )
    }

    private func wideLayout(size: CGSize) -> some View {
        let copyWidth = min(size.width * 0.40, 430)
        let artWidth = max(size.width - copyWidth - Spacing.xxxl - Spacing.xl, 280)
        let stageWidth = min(artWidth, 520)
        let stageHeight = stageWidth / 1.2

        return HStack(spacing: 0) {
            art(isWide: true)
                .frame(width: stageWidth, height: stageHeight)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.trailing, Spacing.xl)

            VStack(alignment: .leading) {
                Spacer()
                copyBlock
                Spacer()
            }
            .frame(width: copyWidth, alignment: .leading)
            .padding(.trailing, Spacing.xxxl)
        }
        .id(step)
        .transition(
            .asymmetric(
                insertion: .opacity.combined(with: .offset(x: 16)),
                removal: .opacity
            )
        )
    }

    // MARK: - Art

    @ViewBuilder
    private func art(isWide: Bool) -> some View {
        switch step {
        case 0:
            ZStack {
                StageGlow(intensity: 0.28)
                if isWide {
                    TVStage3D(zoom: 1.8)
                        .aspectRatio(1.15, contentMode: .fit)
                        .padding(.horizontal, Spacing.xl)
                } else {
                    TVStage3D()
                }
            }
            .accessibilityHidden(true)
        case 1:
            PrivacyDiagram()
        default:
            RadarArt()
        }
    }

    // MARK: - Copy

    private var copyBlock: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Capsule()
                .fill(Palette.gold)
                .frame(width: 30, height: 2)
                .padding(.bottom, Spacing.xs)

            Text(headline)
                .font(Typography.display(.largeTitle))
                .tracking(-0.6)
                .lineSpacing(-2)
                .foregroundStyle(Palette.cream)
                .fixedSize(horizontal: false, vertical: true)

            Text(bodyCopy)
                .font(Typography.body)
                .foregroundStyle(Palette.mist)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: Spacing.m) {
                OnboardingButton(
                    title: step == Self.stepCount - 1 ? "Allow and scan" : "Continue",
                    systemImage: step == Self.stepCount - 1 ? "wifi" : "arrow.right"
                ) {
                    if step == Self.stepCount - 1 {
                        app.completeOnboarding()
                    } else {
                        app.advanceOnboarding()
                    }
                }

                if step == Self.stepCount - 1 {
                    Button("Not now") {
                        app.completeOnboarding()
                    }
                    .font(Typography.label)
                    .foregroundStyle(Palette.mist)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, Spacing.s)
        }
        .frame(maxWidth: 520, alignment: .leading)
    }

    private var topBar: some View {
        VStack {
            HStack(alignment: .center, spacing: Spacing.l) {
                HStack(spacing: 6) {
                    ForEach(0..<Self.stepCount, id: \.self) { index in
                        Capsule()
                            .fill(index <= step ? Palette.gold : Color.white.opacity(0.14))
                            .frame(height: 2)
                    }
                }
                .frame(maxWidth: 200)
                .animation(reduceMotion ? nil : Motion.settle, value: step)
                .accessibilityElement()
                .accessibilityLabel("Step \(step + 1) of \(Self.stepCount)")

                Spacer()

                if step < Self.stepCount - 1 {
                    Button("Skip") {
                        app.completeOnboarding()
                    }
                    .font(Typography.caption)
                    .foregroundStyle(Palette.mist)
                }
            }
            .padding(.horizontal, Spacing.xl)
            .safeAreaPadding(.top, Spacing.s)

            Spacer()
        }
    }

    private var headline: String {
        switch step {
        case 0: "One remote for every screen."
        case 1: "It never leaves your Wi-Fi."
        default: "Let Clicker find your TV."
        }
    }

    private var bodyCopy: String {
        switch step {
        case 0:
            "Fire TV, Roku, Samsung, LG and Google TV. Clicker talks to them directly, over the network you already have."
        case 1:
            "No account, no cloud, no tracking. Your phone and your TV talk to each other directly, and Clicker keeps nothing about you."
        default:
            "iOS will ask for Local Network access. That is how Clicker sees the TVs on your Wi-Fi. You can say not now and add a TV by IP instead."
        }
    }
}

struct OnboardingButton: View {
    let title: String
    var systemImage: String = "arrow.right"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.m) {
                Text(title)
                    .font(Typography.bodyEmphasis)
                    .foregroundStyle(Palette.cream)

                Spacer(minLength: Spacing.s)

                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Palette.gold, Palette.goldDeep],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Palette.ink)
                }
                .frame(width: 46, height: 46)
            }
            .padding(.leading, Spacing.xl)
            .padding(.trailing, 7)
            .frame(height: 60)
            .background {
                Capsule().fill(Palette.velvetHi)
            }
            .overlay {
                Capsule().strokeBorder(Palette.hairlineStrong, lineWidth: 1)
            }
        }
        .buttonStyle(PressableStyle(scale: 0.985))
    }
}

// MARK: - Privacy diagram

private struct PrivacyDiagram: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let lineWidth = min(width * 0.30, 200)

            ZStack {
                HStack(spacing: Spacing.l) {
                    device(symbol: "iphone", label: "This iPhone")

                    ZStack {
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: 0))
                            path.addLine(to: CGPoint(x: lineWidth, y: 0))
                        }
                        .stroke(
                            Palette.gold.opacity(0.7),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [5, 7])
                        )
                        .frame(width: lineWidth, height: 1)

                        if reduceMotion {
                            Circle()
                                .fill(Palette.gold)
                                .frame(width: 7, height: 7)
                        } else {
                            TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                                let t = timeline.date.timeIntervalSinceReferenceDate
                                let progress = (t / 2.6).truncatingRemainder(dividingBy: 1)
                                Circle()
                                    .fill(Palette.gold)
                                    .frame(width: 7, height: 7)
                                    .offset(x: -lineWidth / 2 + lineWidth * progress)
                                    .shadow(color: Palette.gold.opacity(0.7), radius: 6)
                            }
                        }
                    }
                    .frame(width: lineWidth)

                    device(symbol: "tv", label: "Your TV")
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your iPhone and your TV talking directly over Wi-Fi, with no cloud in between.")
    }

    private func device(symbol: String, label: String) -> some View {
        VStack(spacing: Spacing.m) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Palette.velvetHi, Palette.velvet.opacity(0.2), .clear],
                            center: .center,
                            startRadius: 8,
                            endRadius: 74
                        )
                    )
                    .frame(width: 148, height: 148)

                Image(systemName: symbol)
                    .font(.system(size: 54, weight: .light))
                    .foregroundStyle(Palette.cream)
                    .shadow(color: .black.opacity(0.4), radius: 12, x: 0, y: 8)
            }

            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Palette.mist)
        }
    }
}

// MARK: - Radar art

private struct RadarArt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            StageGlow(intensity: 0.26)

            if reduceMotion {
                rings(phase: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    rings(phase: t / 2.8)
                }
            }

            VStack(spacing: Spacing.l) {
                ZStack {
                    Circle()
                        .fill(Palette.velvet)
                        .frame(width: 132, height: 132)
                    Circle()
                        .strokeBorder(Palette.gold.opacity(0.55), lineWidth: 1)
                        .frame(width: 132, height: 132)
                    Image(systemName: "wifi.router")
                        .font(.system(size: 46, weight: .light))
                        .foregroundStyle(Palette.gold)
                }
                .shadow(color: Palette.gold.opacity(0.25), radius: 28)

                Text("Local network")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.mist)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Clicker looking for TVs on the local network.")
    }

    private func rings(phase: Double) -> some View {
        ZStack {
            ForEach(0..<4, id: \.self) { index in
                let progress = (phase + Double(index) / 4).truncatingRemainder(dividingBy: 1)
                Circle()
                    .stroke(
                        Palette.gold.opacity(0.32 * (1 - progress)),
                        lineWidth: 1
                    )
                    .frame(width: 160, height: 160)
                    .scaleEffect(0.7 + progress * 1.5)
            }
        }
    }
}
