import Foundation

@MainActor
protocol DeviceDiscovery: AnyObject {
    var onUpdate: (([TVDevice]) -> Void)? { get set }
    var isScanning: Bool { get }
    func start()
    func stop()
}

struct DiscoveredService: Sendable, Equatable {
    let name: String
    let brand: TVBrand
    var host: String?
    var port: Int?
    var model: String? = nil
}
