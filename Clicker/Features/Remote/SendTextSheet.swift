import SwiftUI

struct SendTextSheet: View {
    let model: RemoteViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isSending = false
    @FocusState private var isFocused: Bool

    private var trimmed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RoomBackground()

                VStack(alignment: .leading, spacing: Spacing.l) {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        Text("Type on your TV")
                            .font(Typography.display(.title3))
                            .foregroundStyle(Palette.cream)
                        Text("Clicker sends this to whatever field is focused on \(model.device.name).")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.mist)
                    }

                    TextField("Search, a title, a channel…", text: $text, axis: .vertical)
                        .font(Typography.body)
                        .foregroundStyle(Palette.cream)
                        .lineLimit(1...3)
                        .focused($isFocused)
                        .padding(Spacing.m)
                        .background {
                            RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                                .fill(Palette.velvetHi)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                                .strokeBorder(Palette.hairline, lineWidth: 1)
                        }
                        .accessibilityIdentifier("send-text-field")

                    PrimaryActionButton(
                        title: isSending ? "Sending…" : "Send",
                        systemImage: "arrow.up.circle.fill",
                        isEnabled: !trimmed.isEmpty && !isSending
                    ) {
                        send()
                    }
                    .accessibilityIdentifier("send-text-send")

                    Spacer(minLength: 0)
                }
                .padding(Spacing.xl)
            }
            .navigationTitle("Send text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Palette.mist)
                }
            }
            .onAppear {
                isFocused = true
            }
        }
        .presentationDetents([.height(330), .medium])
        .presentationBackground(Palette.ink)
    }

    private func send() {
        let value = trimmed
        guard !value.isEmpty else { return }
        isSending = true
        Task {
            await model.sendText(value)
            isSending = false
            dismiss()
        }
    }
}
