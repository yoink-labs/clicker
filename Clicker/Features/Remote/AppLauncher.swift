import SwiftUI

struct AppLauncher: View {
    let model: RemoteViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Apps")
                    .font(Typography.title(.title3))
                    .foregroundStyle(Palette.cream)
                    .accessibilityAddTraits(.isHeader)

                Spacer()

                if !model.apps.isEmpty {
                    Text("\(model.apps.count) on this TV")
                        .font(Typography.caption2)
                        .foregroundStyle(Palette.dim)
                }
            }

            if model.apps.isEmpty {
                Panel(padding: Spacing.m, cornerRadius: Radius.m) {
                    HStack(spacing: Spacing.m) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Palette.dim)
                        Text("Your TV's apps appear here once it's connected.")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.mist)
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Spacing.m) {
                        ForEach(model.apps) { app in
                            Button {
                                model.press(.launchApp(app.id))
                            } label: {
                                tile(for: app)
                            }
                            .buttonStyle(DepthButtonStyle(scale: 0.93))
                            .accessibilityLabel("Open \(app.name)")
                        }
                    }
                    .padding(.vertical, Spacing.xxs)
                }
                .scrollClipDisabled()
            }
        }
    }

    private func tile(for app: TVApp) -> some View {
        VStack(spacing: Spacing.s) {
            if let iconName = app.iconName {
                Image(iconName)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 62, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                            .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.45), radius: 6, x: 0, y: 4)
            } else {
                monogramTile(for: app)
            }

            Text(app.name)
                .font(Typography.caption2)
                .foregroundStyle(Palette.mist)
                .lineLimit(1)
                .frame(width: 68)
        }
    }

    private func monogramTile(for app: TVApp) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [app.tint.color, app.tint.color.opacity(0.62)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text(app.initial)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 2, x: 0, y: 1)
        }
        .frame(width: 62, height: 62)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.4), radius: 6, x: 0, y: 4)
    }
}
