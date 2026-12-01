import Foundation
import StoreKit

struct PurchaseProduct: Identifiable, Equatable, Sendable {
    let id: String
    let displayName: String
    let displayPrice: String
}

enum PurchaseOutcome: Equatable, Sendable {
    case purchased
    case pending
    case cancelled
    case unavailable
    case failed(String)
}

/// The one monetization seam in the app. Clicker is free; this exists so a
/// future tip jar or cosmetic pack can be added without touching features.
/// No core feature ever asks this service for permission.
@MainActor
protocol PurchasesService: AnyObject {
    var products: [PurchaseProduct] { get }
    var isSupporter: Bool { get }
    func loadProducts() async
    func purchase(productID: String) async -> PurchaseOutcome
    func restore() async -> Bool
}

/// StoreKit 2, with no products configured yet. `Config/Clicker.storekit` is
/// the matching local configuration; adding a product there and to
/// `productIDs` is all it takes.
@MainActor
final class StoreKitPurchasesService: PurchasesService {
    private(set) var products: [PurchaseProduct] = []
    private(set) var isSupporter = false
    private let productIDs: Set<String>

    init(productIDs: Set<String> = []) {
        self.productIDs = productIDs
    }

    func loadProducts() async {
        guard !productIDs.isEmpty else {
            products = []
            return
        }
        do {
            let storeProducts = try await Product.products(for: productIDs)
            products = storeProducts.map {
                PurchaseProduct(
                    id: $0.id,
                    displayName: $0.displayName,
                    displayPrice: $0.displayPrice
                )
            }
        } catch {
            products = []
        }
    }

    func purchase(productID: String) async -> PurchaseOutcome {
        guard productIDs.contains(productID) else { return .unavailable }

        do {
            guard let product = try await Product.products(for: [productID]).first else {
                return .unavailable
            }

            switch try await product.purchase() {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    isSupporter = true
                    return .purchased
                case .unverified(_, _):
                    return .failed("The purchase could not be verified.")
                }
            case .pending:
                return .pending
            case .userCancelled:
                return .cancelled
            @unknown default:
                return .failed("The App Store returned an unknown result.")
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    func restore() async -> Bool {
        try? await AppStore.sync()
        return isSupporter
    }
}
