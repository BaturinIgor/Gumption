import Foundation
import Observation
import StoreKit

/// Gumption Plus: products and entitlement, StoreKit 2, no server.
/// Losing Plus never locks data (D9): it only brings back the daily AI limit.
@MainActor
@Observable
final class PlusStore {
    static let shared = PlusStore()

    static let monthlyID = "app.gumption.plus.monthly"
    static let yearlyID = "app.gumption.plus.yearly"
    static let lifetimeID = "app.gumption.plus.lifetime"
    static let productIDs = [monthlyID, yearlyID, lifetimeID]
    static let groupID = "gumption_plus"

    private(set) var products: [Product] = []
    private(set) var isPlus = false
    private(set) var loadFailed = false
    private(set) var isLoading = false
    /// This Apple ID can still get the free week.
    private(set) var trialEligible = true
    /// Active subscription renewal info: when the trial or period ends.
    private(set) var activeExpiration: Date?
    private(set) var activeIsTrial = false
    private(set) var activeProductID: String?
    private var updates: Task<Void, Never>?

    init() {
        if Screenshots.isActive { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refresh()
            }
        }
    }

    var monthly: Product? { products.first { $0.id == Self.monthlyID } }
    var yearly: Product? { products.first { $0.id == Self.yearlyID } }
    var lifetime: Product? { products.first { $0.id == Self.lifetimeID } }

    func load() async {
        if Screenshots.isActive { return }
        isLoading = true
        defer { isLoading = false }
        do {
            products = try await Product.products(for: Self.productIDs).sorted { $0.price < $1.price }
            loadFailed = products.isEmpty
            if let sub = yearly?.subscription ?? monthly?.subscription {
                trialEligible = await sub.isEligibleForIntroOffer
            }
        } catch {
            loadFailed = true
        }
        await refresh()
    }

    func refresh() async {
        var active = false
        var expiration: Date?
        var trial = false
        var productID: String?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, Self.productIDs.contains(t.productID), t.revocationDate == nil else { continue }
            active = true
            productID = t.productID
            if let date = t.expirationDate {
                expiration = date
                if #available(iOS 17.2, *) {
                    trial = t.offer?.type == .introductory
                } else {
                    trial = t.offerType == .introductory
                }
            }
        }
        isPlus = active
        activeExpiration = expiration
        activeIsTrial = trial
        activeProductID = productID
        Analytics.shared.setPlan(active ? (productID == Self.lifetimeID ? "lifetime" : trial ? "trial" : "plus") : "free")
        TrialReminder.sync(isTrial: trial, endsAt: expiration)
    }

    enum PurchaseOutcome {
        case purchased, cancelled, pending, failed
    }

    func buy(_ product: Product) async -> PurchaseOutcome {
        Analytics.shared.log("purchase_started", ["item_id": product.id])
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                guard case .verified(let t) = verification else {
                    Analytics.shared.log("purchase_failed", ["item_id": product.id, "reason": "unverified"])
                    return .failed
                }
                await t.finish()
                await refresh()
                Analytics.shared.purchase(product)
                return .purchased
            case .userCancelled:
                Analytics.shared.log("purchase_cancelled", ["item_id": product.id])
                return .cancelled
            case .pending:
                return .pending
            @unknown default:
                return .failed
            }
        } catch {
            Analytics.shared.log("purchase_failed", ["item_id": product.id, "reason": "error"])
            return .failed
        }
    }

    func restore() async {
        try? await AppStore.sync()
        await refresh()
        Analytics.shared.log("purchase_restored", ["is_plus": isPlus])
    }

    /// Yearly price per month, e.g. "$3.33", for the honest comparison on the paywall.
    func monthlyEquivalent(of product: Product) -> String? {
        guard let period = product.subscription?.subscriptionPeriod, period.unit == .year else { return nil }
        let perMonth = product.price / Decimal(12 * period.value)
        return perMonth.formatted(product.priceFormatStyle)
    }

    /// Percent saved by yearly against twelve monthly payments.
    var yearlySavingsPercent: Int? {
        guard let yearly, let monthly, monthly.price > 0 else { return nil }
        let full = monthly.price * 12
        let saved = (full - yearly.price) / full * 100
        let value = NSDecimalNumber(decimal: saved).doubleValue
        return value > 0 ? Int(value.rounded()) : nil
    }
}
