import Foundation
import Observation

/// The single entry point for AI features. Decides between Apple Intelligence and the
/// offline fallback, applies the free-tier limit, and never throws at the UI:
/// the person always gets steps and a buddy line.
@MainActor
@Observable
final class Assistant {
    static let shared = Assistant()

    /// Free tier: this many AI breakdowns and AI buddy sessions a day (pricing hypothesis).
    static let freeDailyBreakdowns = 3
    static let freeDailyBuddySessions = 3

    private(set) var status: AIStatus = .deviceNotEligible
    var quota: DailyQuota
    var isPlus: @MainActor () -> Bool

    init(quota: DailyQuota = DailyQuota(defaults: .standard), isPlus: (@MainActor () -> Bool)? = nil) {
        self.quota = quota
        self.isPlus = isPlus ?? { PlusStore.shared.isPlus }
        refreshStatus()
    }

    func refreshStatus() {
        status = AppleIntelligence.status()
    }

    var aiAvailable: Bool { status == .available }

    var breakdownsLeftToday: Int {
        isPlus() ? .max : max(0, Self.freeDailyBreakdowns - quota.used(.breakdown))
    }

    var buddySessionsLeftToday: Int {
        isPlus() ? .max : max(0, Self.freeDailyBuddySessions - quota.used(.buddy))
    }

    /// Whether the next breakdown will use Apple Intelligence (false: templates).
    var nextBreakdownUsesAI: Bool { aiAvailable && breakdownsLeftToday > 0 }

    func breakdown(_ title: String, size: BreakdownSize) async -> Breakdown {
        let language = AppLanguage.current
        if nextBreakdownUsesAI {
            #if canImport(FoundationModels)
            if #available(iOS 26, *) {
                do {
                    let result = try await withTimeout(seconds: 8) {
                        try await AppleBreakdown().breakdown(title, size: size, language: language)
                    }
                    quota.use(.breakdown)
                    Analytics.shared.log("breakdown_made", ["source": result.source.rawValue, "size": size.rawValue,
                                                            "steps": result.steps.count])
                    return result
                } catch {
                    Analytics.shared.log("breakdown_fallback", ["reason": String(describing: type(of: error))])
                }
            }
            #endif
        }
        let result = (try? await TemplateBreakdown().breakdown(title, size: size, language: language))
            ?? Breakdown(steps: TemplateBreakdown.steps(for: title, size: size), source: .template)
        Analytics.shared.log("breakdown_made", ["source": result.source.rawValue, "size": size.rawValue,
                                                "steps": result.steps.count])
        return result
    }

    /// A session starts: counts one buddy session when the AI buddy will be used.
    /// Returns whether this session gets the AI buddy.
    func beginBuddySession(taskID: UUID) -> Bool {
        guard aiAvailable else { return false }
        // Reopening the same task the same day doesn't use another free session.
        if quota.hasCounted(.buddy, id: taskID) { return true }
        guard buddySessionsLeftToday > 0 else { return false }
        quota.use(.buddy)
        quota.markCounted(.buddy, id: taskID)
        return true
    }

    /// A line for the moment. Canned line immediately if AI is off or slow.
    func buddyLine(_ moment: BuddyMoment, task: String, step: String, useAI: Bool, seed: Int) async -> String {
        let canned = BuddyLines.pick(moment, seed: seed)
        guard useAI else { return canned }
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            let language = AppLanguage.current
            if let line = try? await withTimeout(seconds: 3, {
                try await AppleBuddy.line(for: moment, task: task, step: step, language: language)
            }) {
                return line
            }
        }
        #endif
        return canned
    }
}

/// Per-day usage counters for the free tier. Resets at local midnight.
struct DailyQuota {
    enum Feature: String {
        case breakdown
        case buddy
    }

    let defaults: UserDefaults
    var now: () -> Date = { .now }

    private func key(_ feature: Feature) -> String {
        "quota.\(feature.rawValue).\(Self.dayKey(now()))"
    }

    func used(_ feature: Feature) -> Int {
        defaults.integer(forKey: key(feature))
    }

    func use(_ feature: Feature) {
        defaults.set(used(feature) + 1, forKey: key(feature))
    }

    func hasCounted(_ feature: Feature, id: UUID) -> Bool {
        (defaults.stringArray(forKey: key(feature) + ".ids") ?? []).contains(id.uuidString)
    }

    func markCounted(_ feature: Feature, id: UUID) {
        let k = key(feature) + ".ids"
        defaults.set((defaults.stringArray(forKey: k) ?? []) + [id.uuidString], forKey: k)
    }

    static func dayKey(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
