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
    /// False after the person cancelled: the paywall then says when Plus ends, not "Renews".
    private(set) var willRenew = false
    private var updates: Task<Void, Never>?

    init() {
        if Screenshots.isActive { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result {
                    await self?.refresh(justBought: t)
                    await t.finish()
                } else {
                    await self?.refresh()
                }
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

    /// `justBought` is a purchase Apple has just verified. The entitlement list can lag behind it when it
    /// was read earlier in the same run, and someone who has paid must get Plus at once.
    func refresh(justBought: Transaction? = nil) async {
        var lifetime = false
        var best: Transaction?
        var owned: [Transaction] = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result { owned.append(t) }
        }
        if let justBought, !owned.contains(where: { $0.id == justBought.id }),
           (justBought.expirationDate ?? .distantFuture) > .now { owned.append(justBought) }
        for t in owned {
            guard Self.productIDs.contains(t.productID), t.revocationDate == nil else { continue }
            if t.productID == Self.lifetimeID {
                lifetime = true
            } else if (t.expirationDate ?? .distantPast) > (best?.expirationDate ?? .distantPast) {
                best = t
            }
        }
        isPlus = lifetime || best != nil
        // Lifetime wins: a lifetime owner with an old subscription never sees renewal dates or trial notes.
        if lifetime {
            activeProductID = Self.lifetimeID
            activeExpiration = nil
            activeIsTrial = false
            willRenew = false
        } else if let best {
            activeProductID = best.productID
            activeExpiration = best.expirationDate
            activeIsTrial = Self.isFreeTrial(best)
            willRenew = await Self.willAutoRenew(productID: best.productID, products: products)
        } else {
            activeProductID = nil
            activeExpiration = nil
            activeIsTrial = false
            willRenew = false
        }
        Analytics.shared.setPlan(lifetime ? "lifetime" : best == nil ? "free" : activeIsTrial ? "trial" : "plus")
        // Remind before a charge only if one is actually coming.
        TrialReminder.sync(isTrial: activeIsTrial && willRenew, endsAt: activeExpiration)
    }

    static func isFreeTrial(_ t: Transaction) -> Bool {
        if #available(iOS 17.2, *) {
            return t.offer?.type == .introductory && t.offer?.paymentMode == .freeTrial
        }
        return t.offerType == .introductory
    }

    static func willAutoRenew(productID: String, products: [Product]) async -> Bool {
        guard let product = products.first(where: { $0.id == productID }),
              let statuses = try? await product.subscription?.status else { return true }
        for status in statuses {
            if case .verified(let info) = status.renewalInfo, info.currentProductID == productID || info.autoRenewPreference == productID {
                return info.willAutoRenew
            }
        }
        return true
    }

    /// True only when App Store Connect really offers a one-week free trial for this product,
    /// so the paywall never promises a free week that isn't there.
    static func offersFreeWeek(_ product: Product) -> Bool {
        guard let offer = product.subscription?.introductoryOffer, offer.paymentMode == .freeTrial else { return false }
        return (offer.period.unit == .week && offer.period.value == 1) || (offer.period.unit == .day && offer.period.value == 7)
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
                await refresh(justBought: t)
                await t.finish()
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
