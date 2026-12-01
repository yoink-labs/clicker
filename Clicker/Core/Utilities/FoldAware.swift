import SwiftUI

/// What the fold is doing right now, in the coordinate space of the view that
/// reads it. On devices without a fold this stays at its default.
struct FoldInfo: Equatable, Sendable {
    var hasFold = false
    var isActive = false
    var isTabletop = false
    var frame: CGRect = .zero
}

extension View {
    /// Reads the division region iPhone Duo exposes while partially folded.
    /// Layout decisions use `size` and this region; hinge *angle* is for
    /// effects only and is not read here.
    func foldAware(_ info: Binding<FoldInfo>) -> some View {
        modifier(FoldReader(info: info))
    }
}

private struct FoldReader: ViewModifier {
    @Binding var info: FoldInfo

    func body(content: Content) -> some View {
        content.background {
            if #available(iOS 27.1, *) {
                GeometryReader { proxy in
                    let regions = proxy.reservedRegions(
                        kind: .division,
                        options: .includeInactive
                    )
                    let region = regions.first(where: \.isActive) ?? regions.first
                    let next = FoldInfo(
                        hasFold: region != nil,
                        isActive: region?.isActive ?? false,
                        isTabletop: (region?.frame.width ?? 0) > (region?.frame.height ?? 0),
                        frame: region?.frame ?? .zero
                    )

                    Color.clear
                        .onChange(of: next, initial: true) { _, value in
                            info = value
                        }
                }
            }
        }
    }
}
