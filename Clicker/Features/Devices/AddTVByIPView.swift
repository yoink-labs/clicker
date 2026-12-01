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

                        setupNote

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
                                if !option.hasDriver {
                                    Text("Soon")
                                        .font(.system(size: 9, weight: .bold, design: .rounded))
                                        .foregroundStyle(Palette.dim)
                                }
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
                        .disabled(!option.hasDriver)
                        .opacity(option.hasDriver ? 1 : 0.5)
                        .accessibilityAddTraits(brand == option ? .isSelected : [])
                        .accessibilityHint(option.hasDriver ? "" : "Not supported yet")
                    }
                }
                .padding(.horizontal, 1)
            }
        }
    }

    @ViewBuilder
    private var setupNote: some View {
        if let note = brand.setupNote {
            Panel(padding: Spacing.m, cornerRadius: Radius.m) {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text(note.title)
                        .font(Typography.label)
                        .foregroundStyle(Palette.cream)
                    Text(note.body)
                        .font(Typography.caption2)
                        .foregroundStyle(Palette.mist)
                        .fixedSize(horizontal: false, vertical: true)
                }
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

extension TVBrand {
    /// The one-time step a person takes on the TV before Clicker can reach it.
    var setupNote: (title: String, body: String)? {
        switch self {
        case .fireTV:
            ("One-time setup on the Fire TV", "Settings › My Fire TV › About › tap the device name 7 times. Then Developer options › ADB debugging on. The TV asks you to allow this iPhone the first time.")
        case .roku:
            ("Roku is ready to go", "Clicker uses Roku's own network control. If keys don't work, set Settings › System › Advanced system settings › Control by mobile apps › Network access to Default.")
        case .samsung:
            ("Allow on the TV", "The first time, the TV asks whether to allow Clicker. Use the TV's own remote to choose Allow.")
        case .lg:
            ("Accept on the TV", "The first time, the TV asks whether to accept Clicker. Turn on LG Connect Apps in the TV's network settings if no prompt appears.")
        case .androidTV:
            ("Pair with a code", "Google TV, Android TV and Sony Bravia TVs show a short code the first time. You type it into Clicker.")
        case .sony:
            ("Most Sony TVs run Google TV", "Pick Google TV above for Sony Bravia models from the last several years.")
        default:
            nil
        }
    }
}
