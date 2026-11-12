import SwiftUI

struct AddTVByIPView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var host = ""
    @State private var port = ""
    @State private var brand: TVBrand = .fireTV
    @State private var errorMessage: String?
    @FocusState private var isHostFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                RoomBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.xl) {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            Text("Add a TV by IP")
                                .font(Typography.display(.title2))
                                .foregroundStyle(Palette.cream)
                            Text("Useful when a TV hides from discovery, or when you already know its address.")
                                .font(Typography.caption)
                                .foregroundStyle(Palette.mist)
                        }

                        brandPicker

                        VStack(alignment: .leading, spacing: Spacing.s) {
                            Text("Address")
                                .font(Typography.label)
                                .foregroundStyle(Palette.mist)

                            HStack(spacing: Spacing.s) {
                                TextField("192.168.1.24", text: $host)
                                    .font(Typography.numeric(.body))
                                    .foregroundStyle(Palette.cream)
                                    .keyboardType(.URL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .focused($isHostFocused)
                                    .padding(Spacing.m)
                                    .background {
                                        RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                                            .fill(Palette.velvetHi)
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                                            .strokeBorder(Palette.hairline, lineWidth: 1)
                                    }
                                    .accessibilityIdentifier("add-tv-host")

                                TextField("Port", text: $port)
                                    .font(Typography.numeric(.body))
                                    .foregroundStyle(Palette.cream)
                                    .keyboardType(.numberPad)
                                    .frame(width: 82)
                                    .padding(Spacing.m)
                                    .background {
                                        RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                                            .fill(Palette.velvetHi)
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                                            .strokeBorder(Palette.hairline, lineWidth: 1)
                                    }
                                    .accessibilityLabel("Port")
                                    .accessibilityIdentifier("add-tv-port")
                            }

                            Text("Port defaults to \(brand.defaultPort.map(String.init) ?? "the TV's own").")
                                .font(Typography.caption2)
                                .foregroundStyle(Palette.dim)
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(Typography.caption)
                                .foregroundStyle(Palette.alert)
                                .transition(.opacity)
                        }

                        PrimaryActionButton(title: "Connect", systemImage: "arrow.right", isEnabled: !host.isEmpty) {
                            connect()
                        }
                        .accessibilityIdentifier("add-tv-connect")

                        if brand == .fireTV {
                            fireTVNote
                        }

                        Spacer(minLength: Spacing.l)
                    }
                    .padding(Spacing.xl)
                }
            }
            .navigationTitle("Add a TV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Palette.mist)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .onAppear {
                isHostFocused = true
            }
            .animation(Motion.settle, value: errorMessage)
        }
        .presentationBackground(Palette.ink)
    }

    private var brandPicker: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("Brand")
                .font(Typography.label)
                .foregroundStyle(Palette.mist)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.s) {
                    ForEach(TVBrand.selectable) { option in
                        Button {
                            brand = option
                        } label: {
                            HStack(spacing: Spacing.s) {
                                Text(option.monogram)
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                Text(option.displayName)
                                    .font(Typography.caption)
                            }
                            .foregroundStyle(brand == option ? Palette.ink : Palette.cream)
                            .padding(.horizontal, Spacing.m)
                            .padding(.vertical, Spacing.s)
                            .background {
                                Capsule()
                                    .fill(brand == option ? Palette.gold : Palette.velvetHi)
                            }
                            .overlay {
                                Capsule()
                                    .strokeBorder(
                                        brand == option ? .clear : Palette.hairline,
                                        lineWidth: 1
                                    )
                            }
                        }
                        .buttonStyle(PressableStyle(scale: 0.95))
                        .accessibilityAddTraits(brand == option ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 1)
            }
        }
    }

    private var fireTVNote: some View {
        Panel(padding: Spacing.m, cornerRadius: Radius.m) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("One-time setup on the Fire TV")
                    .font(Typography.label)
                    .foregroundStyle(Palette.cream)
                Text("Settings › My Fire TV › About › tap Fire TV Stick 7 times › Developer options › ADB debugging on. The TV will ask you to allow this iPhone the first time.")
                    .font(Typography.caption2)
                    .foregroundStyle(Palette.mist)
            }
        }
    }

    private func connect() {
        let parsedPort = port.isEmpty ? nil : Int(port)
        guard let device = app.addManualDevice(host: host, port: parsedPort, brand: brand) else {
            errorMessage = "That doesn't look like an address. Try 192.168.1.24."
            return
        }
        errorMessage = nil
        dismiss()
        _ = device
    }
}
