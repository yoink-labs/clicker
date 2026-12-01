import Foundation

enum TVBrand: String, CaseIterable, Codable, Sendable, Identifiable {
    case fireTV
    case roku
    case samsung
    case lg
    case androidTV
    case vizio
    case sony
    case demo
    case unknown

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fireTV: "Fire TV"
        case .roku: "Roku"
        case .samsung: "Samsung"
        case .lg: "LG"
        case .androidTV: "Google TV"
        case .vizio: "Vizio"
        case .sony: "Sony"
        case .demo: "Demo"
        case .unknown: "TV"
        }
    }

    /// The port a manual connection starts from. Nil means "ask the TV".
    var defaultPort: Int? {
        switch self {
        case .fireTV: 5555
        case .roku: 8060
        case .samsung: 8001
        case .lg: 3000
        case .androidTV: 6466
        case .vizio: 7345
        case .sony: 80
        case .demo: nil
        case .unknown: nil
        }
    }

    /// Every brand we plan to support, in the order they appear in pickers.
    static let selectable: [TVBrand] = [
        .fireTV, .roku, .samsung, .lg, .androidTV, .vizio, .sony
    ]
}
