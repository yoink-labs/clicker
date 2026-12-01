import SwiftUI

/// Shown while the TV itself is asking the person to allow Clicker.
struct PairingCard: View {
    let device: TVDevice
    let retry: () -> Void

    var body: some View {
        Panel(padding: Spacing.l, cornerRadius: Radius.l, isHighlighted: true) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.m) {
                    ZStack {
                        Circle()
                            .fill(Palette.gold.opacity(0.14))
                            .frame(width: 46, height: 46)
                        Image(systemName: "tv")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(Palette.gold)
                    }
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Check your TV")
                            .font(Typography.title(.title3))
                            .foregroundStyle(Palette.cream)
                        Text("\(device.brand.allowVerb) on \(device.name) to let Clicker connect.")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.mist)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Text(device.brand.pairingHelp)
                    .font(Typography.caption2)
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)

                SecondaryActionButton(title: "Try again", systemImage: "arrow.clockwise", action: retry)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Google TV and Android TV show a short code; the person types it here.
struct PairingCodeCard: View {
    let model: RemoteViewModel

    @State private var code = ""
    @FocusState private var isFocused: Bool

    private static let length = 6

    private var isComplete: Bool { code.count == Self.length }

    var body: some View {
        Panel(padding: Spacing.l, cornerRadius: Radius.l, isHighlighted: true) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Enter the code on your TV")
                        .font(Typography.title(.title3))
                        .foregroundStyle(Palette.cream)
                    Text("\(model.device.name) is showing a \(Self.length)-character code.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.mist)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ZStack {
                    TextField("", text: $code)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .textContentType(.oneTimeCode)
                        .focused($isFocused)
                        .opacity(0.02)
                        .accessibilityLabel("Pairing code")
                        .accessibilityValue(code.map(String.init).joined(separator: " "))
                        .accessibilityIdentifier("pairing-code-field")
                        .onChange(of: code) { _, newValue in
                            let filtered = String(
                                newValue.uppercased().filter { $0.isHexDigit }.prefix(Self.length)
                            )
                            if filtered != newValue { code = filtered }
                            if filtered.count == Self.length { submit() }
                        }

                    HStack(spacing: 8) {
                        ForEach(0..<Self.length, id: \.self) { index in
                            cell(at: index)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
                .onTapGesture { isFocused = true }

                if let error = model.pairingCodeError {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(Typography.caption2)
                        .foregroundStyle(Palette.alert)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: Spacing.m) {
                    SecondaryActionButton(title: "New code", systemImage: "arrow.clockwise") {
                        code = ""
                        Task { await model.retry() }
                    }
                    PrimaryActionButton(
                        title: model.isSubmittingCode ? "Pairing…" : "Pair",
                        systemImage: "checkmark",
                        isEnabled: isComplete && !model.isSubmittingCode
                    ) {
                        submit()
                    }
                    .accessibilityIdentifier("pairing-code-submit")
                }
            }
        }
        .onAppear { isFocused = true }
    }

    private func cell(at index: Int) -> some View {
        let characters = Array(code)
        let character = index < characters.count ? String(characters[index]) : ""
        let isCurrent = index == characters.count && isFocused
        return Text(character)
            .font(Typography.numeric(.title2))
            .foregroundStyle(Palette.cream)
            .frame(maxWidth: 46, minHeight: 52)
            .frame(maxWidth: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Palette.ink.opacity(0.7))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isCurrent ? Palette.gold : Palette.hairlineStrong, lineWidth: isCurrent ? 1.5 : 1)
            }
    }

    private func submit() {
        guard isComplete, !model.isSubmittingCode else { return }
        let value = code
        Task {
            let accepted = await model.submitPairingCode(value)
            if !accepted { code = "" }
        }
    }
}

extension TVBrand {
    /// What the person does on the TV's own prompt.
    var allowVerb: String {
        switch self {
        case .lg: "Choose Accept"
        default: "Choose Allow"
        }
    }

    /// Where to look when the TV's prompt doesn't appear.
    var pairingHelp: String {
        switch self {
        case .fireTV:
            "The prompt stays on screen until you choose. If you don't see it, open Settings › My Fire TV › Developer options and turn on ADB debugging."
        case .samsung:
            "If no prompt appears, open Settings › General › External Device Manager › Device Connection Manager and set Access Notification to First Time Only."
        case .lg:
            "If no prompt appears, make sure LG Connect Apps is on in the TV's network settings, then try again."
        case .androidTV:
            "Keep the TV on the same Wi-Fi as this iPhone. A code appears on the TV once it accepts the request."
        default:
            "Keep the TV on and on the same Wi-Fi as this iPhone, then try again."
        }
    }
}
