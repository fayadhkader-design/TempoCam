import Foundation
import Observation
import StoreKit

enum ProPlanOption: String, CaseIterable, Identifiable, Sendable {
    case annual
    case monthly

    var id: String { rawValue }

    var productID: String {
        switch self {
        case .annual: return AppConstants.StoreKit.annualProductID
        case .monthly: return AppConstants.StoreKit.monthlyProductID
        }
    }

    var fallbackPrice: String {
        switch self {
        case .annual: return "$19.99/yr"
        case .monthly: return "$2.99/mo"
        }
    }

    var title: String {
        switch self {
        case .annual: return "Annual"
        case .monthly: return "Monthly"
        }
    }

    var subtitle: String {
        switch self {
        case .annual: return "7-day free trial, then $19.99/year"
        case .monthly: return "$2.99 billed monthly"
        }
    }
}

@MainActor
@Observable
final class ProEntitlementManager {
    private(set) var products: [Product] = []
    private(set) var isPro: Bool = false
    private(set) var isPurchasing: Bool = false
    var statusMessage: String?

    private var updatesTask: Task<Void, Never>?

    init() {
        updatesTask = Task { [weak self] in
            await self?.listenForTransactions()
        }
        Task { [weak self] in
            await self?.refreshProductsAndEntitlements()
        }
    }

    var shouldWatermarkExports: Bool {
        !isPro
    }

    func canCreatePiece(currentActiveCount: Int) -> Bool {
        if isPro { return true }
        return currentActiveCount < AppConstants.StoreKit.freePieceLimit
    }

    func product(for plan: ProPlanOption) -> Product? {
        products.first { $0.id == plan.productID }
    }

    func displayPrice(for plan: ProPlanOption) -> String {
        guard let product = product(for: plan) else { return plan.fallbackPrice }
        switch plan {
        case .annual: return "\(product.displayPrice)/yr"
        case .monthly: return "\(product.displayPrice)/mo"
        }
    }

    func refreshProductsAndEntitlements() async {
        do {
            let loaded = try await Product.products(for: AppConstants.StoreKit.allProductIDs)
            products = loaded.sorted { $0.price > $1.price }
        } catch {
            products = []
        }
        await refreshEntitlements()
    }

    func refreshEntitlements() async {
        var activePro = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               AppConstants.StoreKit.allProductIDs.contains(transaction.productID),
               transaction.revocationDate == nil {
                activePro = true
                break
            }
        }
        isPro = activePro
    }

    func purchase(plan: ProPlanOption) async -> Bool {
        guard let product = product(for: plan) else {
            statusMessage = "StoreKit products are loading. Try again in a moment."
            return false
        }

        isPurchasing = true
        statusMessage = nil
        defer { isPurchasing = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refreshEntitlements()
                    HapticsManager.clapMarked()
                    return true
                } else {
                    statusMessage = "Purchase could not be verified."
                    return false
                }
            case .pending:
                statusMessage = "Purchase is pending approval."
                return false
            case .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            statusMessage = error.localizedDescription
            return false
        }
    }

    func restorePurchases() async {
        statusMessage = nil
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            statusMessage = isPro ? "TempoCam Pro restored." : "No active subscription found."
        } catch {
            statusMessage = "Unable to restore purchases right now."
        }
    }

    private func listenForTransactions() async {
        for await result in Transaction.updates {
            if case .verified(let transaction) = result {
                await transaction.finish()
                await refreshEntitlements()
            }
        }
    }
}
