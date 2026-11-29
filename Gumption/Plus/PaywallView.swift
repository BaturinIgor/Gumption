import StoreKit
import SwiftUI

/// Why the paywall opened. Only the reason goes to analytics.
enum PaywallTrigger: String {
    case breakdownLimit = "breakdown_limit"
    case buddyLimit = "buddy_limit"
    case settings
    case intro
    case week
}

/// Honest paywall (principle 6): yearly total shown, what happens after the free week said
/// plainly, reminder before any charge, cancel in one tap, and everything you already have
/// stays free forever (D9).
struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let trigger: PaywallTrigger

    @State private var store = PlusStore.shared
    @State private var selected: String = PlusStore.yearlyID
    @State private var working = false
    @State private var message: String?
    @State private var showManage = false
    @State private var assistant = Assistant.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if store.isPlus {
                        activePlan
                        // A subscriber still sees every plan. A lifetime owner has nothing left to choose.
                        if !ownsLifetime { plans }
                        if selected == PlusStore.lifetimeID && !ownsLifetime {
                            honestyLine("info.circle", "Lifetime doesn't cancel your subscription. Cancel it under Manage or cancel.")
                                .font(.footnote).foregroundStyle(Palette.muted)
                        }
                    } else if !assistant.status.canSellPlus {
                        unavailable
                    } else {
                        if assistant.status == .notEnabled { unavailable }
                        plans
                        honesty
                    }
                    benefits
                    footerLinks
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                if !store.isPlus && assistant.status.canSellPlus {
                    purchaseButton.padding(.horizontal, 20).padding(.vertical, 10)
                        .background(Palette.background.ignoresSafeArea())
                } else if store.isPlus, !ownsLifetime, selected != store.activeProductID, selectedProduct != nil {
                    Group {
                        if selected == PlusStore.lifetimeID {
                            purchaseButton
                        } else {
                            // Apple's sheet switches plans: the change may only start with the next period.
                            Button("Manage subscription") { showManage = true }.buttonStyle(PrimaryButtonStyle())
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(Palette.background.ignoresSafeArea())
                }
            }
            .background(Palette.background.ignoresSafeArea())
            .foregroundStyle(Palette.ink)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.body.weight(.semibold)) }
                        .accessibilityLabel("Close")
                        .tint(Palette.muted)
                }
            }
            .task {
                await store.load()
                if let current = store.activeProductID { selected = current }
            }
            .onChange(of: store.activeProductID) { _, current in if let current { selected = current } }
            .onChange(of: showManage) { _, shown in if !shown { Task { await store.load() } } }
            .manageSubscriptionsSheet(isPresented: $showManage)
            .analyticsScreen("paywall")
            .onAppear { Analytics.shared.log("paywall_shown", ["trigger": trigger.rawValue]) }
        }
    }

    private var ownsLifetime: Bool { store.activeProductID == PlusStore.lifetimeID }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            BuddyPair().scaleEffect(0.72, anchor: .bottomLeading).frame(height: 104, alignment: .bottomLeading)
            Text(headline)
                .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                .fixedSize(horizontal: false, vertical: true)
            Text("The timer, your tasks and your data are free forever. Plus gives you unlimited help from your AI buddy.")
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var headline: LocalizedStringKey {
        switch trigger {
        case .breakdownLimit: "You've used today's 3 free breakdowns"
        case .buddyLimit: "Your buddy can stay all day with Plus"
        default: "Gumption Plus"
        }
    }

    /// Said before any price: what AI needs on this iPhone, in plain words.
    private var unavailable: some View {
        Label {
            switch assistant.status {
            case .languageUnsupported: Text("Apple Intelligence doesn't support this language yet.")
            case .deviceNotEligible: Text("Works on every iPhone. Newer iPhones also get Apple Intelligence.")
            default: Text("Turn on Apple Intelligence in iPhone Settings for steps made for each task.")
            }
        } icon: { Image(systemName: "info.circle") }
        .font(.callout)
        .foregroundStyle(Palette.praiseInk)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.praiseSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 14) {
            benefit("wand.and.stars", "Unlimited AI breakdowns", "Any task, as tiny as you need, any time.")
            benefit("bubble.left.and.text.bubble.right", "Your buddy in every session", "Personal check-ins instead of the basic lines.")
            benefit("lock.shield", "Private by design", "Runs on your iPhone. Your tasks never leave it.")
            benefit("heart", "Supports a small, independent app", "No ads, no selling data. Ever.")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func benefit(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.callout).foregroundStyle(Palette.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var plans: some View {
        if store.products.isEmpty {
            HStack {
                Spacer()
                if store.loadFailed {
                    VStack(spacing: 8) {
                        Text("Couldn't reach the App Store. Check your connection.").foregroundStyle(Palette.muted)
                        Button("Try again") { Task { await store.load() } }
                    }
                } else {
                    ProgressView()
                }
                Spacer()
            }
            .frame(minHeight: 120)
        } else {
            EqualHeightStack(spacing: 10) {
                if let yearly = store.yearly { planRow(yearly, badge: savingsBadge) }
                if let monthly = store.monthly { planRow(monthly, badge: nil) }
                if let lifetime = store.lifetime { planRow(lifetime, badge: nil) }
            }
        }
    }

    private var savingsBadge: String? {
        store.yearlySavingsPercent.map { String(localized: "Save \($0)%") }
    }

    private func planRow(_ product: Product, badge: String?) -> some View {
        let isSelected = selected == product.id
        return Button {
            selected = product.id
        } label: {
            HStack(spacing: 14) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Palette.accent : Palette.muted)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(planTitle(product)).font(.headline)
                        if product.id == store.activeProductID {
                            planBadge(String(localized: "Your plan"), Palette.savedSoft, Palette.saved)
                        } else if let badge {
                            planBadge(badge, Palette.praiseSoft, Palette.praiseInk)
                        }
                    }
                    Text(planDetail(product)).font(.footnote).foregroundStyle(Palette.muted)
                }
                Spacer()
                Text(product.displayPrice).font(.headline)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(isSelected ? Palette.accent : Palette.surfaceMuted, lineWidth: isSelected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func planBadge(_ text: String, _ fill: Color, _ ink: Color) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(fill, in: Capsule())
            .foregroundStyle(ink)
    }

    private func planTitle(_ product: Product) -> String {
        switch product.id {
        case PlusStore.yearlyID: String(localized: "Yearly")
        case PlusStore.monthlyID: String(localized: "Monthly")
        default: String(localized: "Lifetime")
        }
    }

    private func planDetail(_ product: Product) -> String {
        switch product.id {
        case PlusStore.yearlyID:
            let perMonth = store.monthlyEquivalent(of: product) ?? ""
            return !store.isPlus && store.trialEligible && PlusStore.offersFreeWeek(product)
                ? String(localized: "7 days free, then \(product.displayPrice) a year (\(perMonth)/mo)")
                : String(localized: "\(product.displayPrice) a year (\(perMonth)/mo)")
        case PlusStore.monthlyID:
            return !store.isPlus && store.trialEligible && PlusStore.offersFreeWeek(product)
                ? String(localized: "7 days free, then \(product.displayPrice) a month")
                : String(localized: "\(product.displayPrice) a month")
        default:
            return String(localized: "Pay once, yours forever")
        }
    }

    private var selectedProduct: Product? { store.products.first { $0.id == selected } }

    private var purchaseButton: some View {
        VStack(spacing: 10) {
            Button {
                guard let product = selectedProduct else { return }
                working = true
                Task {
                    let outcome = await store.buy(product)
                    working = false
                    switch outcome {
                    case .purchased: dismiss()
                    case .pending: message = String(localized: "Waiting for approval. You'll get Plus as soon as it's approved.")
                    case .failed: message = String(localized: "The purchase didn't go through. You weren't charged.")
                    case .cancelled: break
                    }
                }
            } label: {
                if working { ProgressView().tint(Palette.onAccent) } else { Text(buttonTitle) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(selectedProduct == nil || working)

            if let message {
                Text(message).font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            }
        }
    }

    private var buttonTitle: String {
        guard let product = selectedProduct else { return String(localized: "Continue") }
        if store.trialEligible && PlusStore.offersFreeWeek(product) { return String(localized: "Start my free week") }
        return product.id == PlusStore.lifetimeID ? String(localized: "Buy for \(product.displayPrice)") : String(localized: "Subscribe")
    }

    private var honesty: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let product = selectedProduct, product.subscription != nil {
                if store.trialEligible && PlusStore.offersFreeWeek(product) {
                    honestyLine("bell", "We'll remind you 2 days before the free week ends.")
                }
                honestyLine("arrow.triangle.2.circlepath", "Renews automatically at the price above until you cancel.")
                honestyLine("hand.tap", "Cancel any time in Settings, in one tap. No questions.")
            }
            honestyLine("tray.full", "If you stop, everything you made stays yours and free.")
        }
        .font(.footnote)
        .foregroundStyle(Palette.muted)
    }

    private func honestyLine(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text) } icon: { Image(systemName: symbol).foregroundStyle(Palette.saved) }
    }

    private var activePlan: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("You have Plus. Thank you!", systemImage: "checkmark.seal.fill")
                .font(.headline)
                .foregroundStyle(Palette.saved)
            if let end = store.activeExpiration {
                Text(!store.willRenew ? "Plus ends \(end.formatted(date: .abbreviated, time: .omitted))."
                     : store.activeIsTrial ? "Free week ends \(end.formatted(date: .abbreviated, time: .omitted))."
                     : "Renews \(end.formatted(date: .abbreviated, time: .omitted)).")
                    .foregroundStyle(Palette.muted)
                Button("Manage or cancel") { showManage = true }.tint(Palette.accent).foregroundStyle(Palette.accent).frame(minHeight: 44)
            } else {
                // Lifetime doesn't end an earlier subscription, so the way to cancel it stays here.
                Button("Manage subscription") { showManage = true }.tint(Palette.accent).foregroundStyle(Palette.accent).frame(minHeight: 44)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var footerLinks: some View {
        HStack(spacing: 16) {
            Button("Restore purchases") { Task { await store.restore() } }
            Spacer()
            Button("Privacy") { openURL(Support.privacyURL) }
            Button("Terms") { openURL(Support.termsURL) }
        }
        .font(.footnote)
        .tint(Palette.muted)
    }
}

/// A column whose rows are all as wide as the column and as tall as the tallest one, in any language.
struct EqualHeightStack: Layout {
    var spacing: CGFloat

    private func rowHeight(_ width: CGFloat?, _ subviews: Subviews) -> CGFloat {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.max() ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let gaps = spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: width, height: rowHeight(width, subviews) * CGFloat(subviews.count) + gaps)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let height = rowHeight(bounds.width, subviews)
        for (i, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX, y: bounds.minY + CGFloat(i) * (height + spacing)),
                       proposal: ProposedViewSize(width: bounds.width, height: height))
        }
    }
}
