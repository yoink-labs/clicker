import SwiftUI

/// Type on the TV. In live mode every keystroke goes straight to the TV's
/// focused field, deletes included; otherwise the text goes in one piece.
struct SendTextSheet: View {
    let model: RemoteViewModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("keyboard.live") private var prefersLive = true
    @State private var text = ""
    @State private var isSending = false
    /// Set when the field changes because of a key Clicker already sent.
    @State private var suppressEcho = false
    @FocusState private var isFocused: Bool

    private var canTypeLive: Bool {
        model.supports(.backspace) && model.supports(.text(""))
    }

    private var isLive: Bool { prefersLive && canTypeLive }

    private var trimmed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RoomBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.l) {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            Text("Type on your TV")
                                .font(Typography.display(.title3))
                                .foregroundStyle(Palette.cream)
                            Text(isLive
                                 ? "Each letter appears on \(model.device.name) as you type. Pick a text field on the TV first."
                                 : "Clicker sends this to whatever field is focused on \(model.device.name).")
                                .font(Typography.caption)
                                .foregroundStyle(Palette.mist)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if canTypeLive {
                            Toggle(isOn: $prefersLive) {
                                Text("Type live")
                                    .font(Typography.label)
                                    .foregroundStyle(Palette.cream)
                            }
                            .tint(Palette.gold)
                            .accessibilityIdentifier("live-typing-toggle")
                        }

                        TextField("Search, a title, a channel…", text: $text, axis: .vertical)
                            .font(Typography.body)
                            .foregroundStyle(Palette.cream)
                            .lineLimit(1...3)
                            .autocorrectionDisabled(isLive)
                            .textInputAutocapitalization(isLive ? .never : .sentences)
                            .submitLabel(isLive ? .go : .send)
                            .focused($isFocused)
                            .padding(Spacing.m)
                            .background {
                                RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                                    .fill(Palette.velvetHi)
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                                    .strokeBorder(isLive ? Palette.gold.opacity(0.4) : Palette.hairline, lineWidth: 1)
                            }
                            .accessibilityIdentifier("send-text-field")
                            .onChange(of: text) { old, new in
                                // A return typed into a vertical field means "enter".
                                if new.hasSuffix("\n") {
                                    // Removing the newline isn't a delete on the TV.
                                    suppressEcho = true
                                    text = String(new.dropLast())
                                    submit()
                                    return
                                }
                                if isLive && !suppressEcho {
                                    model.typeChange(from: old, to: new)
                                }
                                suppressEcho = false
                            }
                            .onSubmit(submit)

                        if isLive {
                            HStack(spacing: Spacing.m) {
                                SecondaryActionButton(title: "Delete", systemImage: "delete.left") {
                                    model.press(.backspace)
                                    if !text.isEmpty {
                                        // Keep the field in step without sending a second delete.
                                        suppressEcho = true
                                        text.removeLast()
                                    }
                                }
                                PrimaryActionButton(title: "Enter", systemImage: "return") {
                                    model.press(.enter)
                                }
                                .accessibilityIdentifier("send-text-send")
                            }
                        } else {
                            PrimaryActionButton(
                                title: isSending ? "Sending…" : "Send",
                                systemImage: "arrow.up.circle.fill",
                                isEnabled: !trimmed.isEmpty && !isSending
                            ) {
                                sendAll()
                            }
                            .accessibilityIdentifier("send-text-send")
                        }
                    }
                    .padding(Spacing.xl)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .navigationTitle("Keyboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Palette.mist)
                }
            }
            .onAppear {
                isFocused = true
            }
        }
        .presentationDetents([.height(400), .large])
        .presentationBackground(Palette.ink)
    }

    private func submit() {
        if isLive {
            model.press(.enter)
        } else {
            sendAll()
        }
    }

    private func sendAll() {
        let value = trimmed
        guard !value.isEmpty, !isSending else { return }
        isSending = true
        Task {
            await model.sendText(value)
            isSending = false
            dismiss()
        }
    }
}
