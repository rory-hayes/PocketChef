import Foundation
import StoreKit

enum PocketChefSubscriptionProduct: String, CaseIterable {
    case proMonthly = "pocketchef_pro_monthly_usd_5_99"
    case proAnnualTrial7d = "pocketchef_pro_annual_usd_39_99_trial7d"

    static let entitlement = "pro_access"
}

struct SubscriptionProduct: Identifiable, Hashable {
    let id: String
    let displayName: String
    let displayPrice: String
    let hasIntroTrial: Bool
}

struct SubscriptionEntitlementState: Hashable {
    let hasProAccess: Bool
    let entitlement: String?
    let productID: String?
    let expirationDate: Date?
    let trialEndDate: Date?

    static let free = SubscriptionEntitlementState(
        hasProAccess: false,
        entitlement: nil,
        productID: nil,
        expirationDate: nil,
        trialEndDate: nil
    )
}

enum SubscriptionPurchaseStatus: String {
    case success
    case pending
    case cancelled
    case failed
}

struct SubscriptionPurchaseResult: Hashable {
    let status: SubscriptionPurchaseStatus
    let entitlementState: SubscriptionEntitlementState
    let message: String?

    static func success(_ state: SubscriptionEntitlementState) -> SubscriptionPurchaseResult {
        SubscriptionPurchaseResult(status: .success, entitlementState: state, message: nil)
    }

    static func pending(_ message: String? = nil) -> SubscriptionPurchaseResult {
        SubscriptionPurchaseResult(status: .pending, entitlementState: .free, message: message)
    }

    static func cancelled() -> SubscriptionPurchaseResult {
        SubscriptionPurchaseResult(status: .cancelled, entitlementState: .free, message: nil)
    }

    static func failed(_ message: String) -> SubscriptionPurchaseResult {
        SubscriptionPurchaseResult(status: .failed, entitlementState: .free, message: message)
    }
}

protocol SubscriptionManaging {
    func fetchProducts() async -> [SubscriptionProduct]
    func refreshEntitlement() async -> SubscriptionEntitlementState
    func purchase(productID: String) async -> SubscriptionPurchaseResult
    func restore() async -> SubscriptionPurchaseResult
}

struct StoreKitSubscriptionManager: SubscriptionManaging {
    private let productIDs: Set<String> = Set(PocketChefSubscriptionProduct.allCases.map(\.rawValue))

    func fetchProducts() async -> [SubscriptionProduct] {
        do {
            let products = try await Product.products(for: Array(productIDs))
            return products
                .map {
                    SubscriptionProduct(
                        id: $0.id,
                        displayName: $0.displayName,
                        displayPrice: $0.displayPrice,
                        hasIntroTrial: $0.subscription?.introductoryOffer != nil
                    )
                }
                .sorted {
                    sortPriority(for: $0.id) < sortPriority(for: $1.id)
                }
        } catch {
            return []
        }
    }

    func refreshEntitlement() async -> SubscriptionEntitlementState {
        var bestState: SubscriptionEntitlementState = .free

        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard productIDs.contains(transaction.productID) else { continue }
            guard transaction.revocationDate == nil else { continue }
            if let expirationDate = transaction.expirationDate, expirationDate <= .now {
                continue
            }

            let state = entitlementState(from: transaction)
            if shouldPrefer(state, over: bestState) {
                bestState = state
            }
        }

        return bestState
    }

    func purchase(productID: String) async -> SubscriptionPurchaseResult {
        guard productIDs.contains(productID) else {
            return .failed("Unsupported subscription product.")
        }

        do {
            let products = try await Product.products(for: [productID])
            guard let product = products.first else {
                return .failed("Product unavailable.")
            }

            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    return .failed("Could not verify purchase.")
                }
                let state = entitlementState(from: transaction)
                await transaction.finish()
                return .success(state)
            case .pending:
                return .pending("Purchase is pending approval.")
            case .userCancelled:
                return .cancelled()
            @unknown default:
                return .failed("Unknown purchase result.")
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    func restore() async -> SubscriptionPurchaseResult {
        do {
            try await AppStore.sync()
            let state = await refreshEntitlement()
            if state.hasProAccess {
                return .success(state)
            }
            return .failed("No active PocketChef Pro subscription found to restore.")
        } catch {
            return .failed("Restore failed. Please try again.")
        }
    }

    private func entitlementState(from transaction: Transaction) -> SubscriptionEntitlementState {
        let trialEndDate: Date?
        if transaction.offerType == .introductory {
            trialEndDate = transaction.expirationDate
        } else {
            trialEndDate = nil
        }

        return SubscriptionEntitlementState(
            hasProAccess: true,
            entitlement: PocketChefSubscriptionProduct.entitlement,
            productID: transaction.productID,
            expirationDate: transaction.expirationDate,
            trialEndDate: trialEndDate
        )
    }

    private func shouldPrefer(_ candidate: SubscriptionEntitlementState, over current: SubscriptionEntitlementState) -> Bool {
        guard candidate.hasProAccess else { return false }
        guard current.hasProAccess else { return true }
        return (candidate.expirationDate ?? .distantFuture) > (current.expirationDate ?? .distantFuture)
    }

    private func sortPriority(for productID: String) -> Int {
        switch productID {
        case PocketChefSubscriptionProduct.proAnnualTrial7d.rawValue:
            return 0
        case PocketChefSubscriptionProduct.proMonthly.rawValue:
            return 1
        default:
            return 9
        }
    }
}
