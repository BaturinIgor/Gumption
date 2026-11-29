import Foundation
import StoreKit
import UIKit

/// Asks for an App Store rating at a good moment: right after a task is completed (the
/// person just felt proud), once they've finished at least 3 tasks on 2+ different days.
/// Never after "I'm stuck", never mid-session, at most once per version and every 60 days.
/// iOS itself shows the dialog at most 3 times a year.
@MainActor
enum ReviewPrompt {
    static let minTasksCompleted = 3
    static let minActiveDays = 2
    static let minGapDays = 60.0

    private enum Key {
        static let completed = "review.tasksCompleted"
        static let days = "review.activeDays"
        static let lastDay = "review.lastDay"
        static let version = "review.promptedVersion"
        static let date = "review.promptedAt"
    }

    private static let defaults = UserDefaults.standard

    static var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    static func appBecameActive() {
        let today = DailyQuota.dayKey(.now)
        guard defaults.string(forKey: Key.lastDay) != today else { return }
        defaults.set(today, forKey: Key.lastDay)
        defaults.set(defaults.integer(forKey: Key.days) + 1, forKey: Key.days)
    }

    static func allowed(completed: Int, days: Int, promptedVersion: String?, currentVersion: String,
                        lastPrompt: Date?, now: Date = .now) -> Bool {
        guard completed >= minTasksCompleted, days >= minActiveDays, promptedVersion != currentVersion else { return false }
        if let lastPrompt, now.timeIntervalSince(lastPrompt) < minGapDays * 86_400 { return false }
        return true
    }

    static let plusIntroShownKey = "plus.introShown"
    static let plusIntroPendingKey = "plus.introPending"
    /// The Plus intro shows once, after this many completed tasks: they already got value, never at launch.
    static let plusIntroAfterTasks = 2

    /// The task-complete screen was closed with a happy outcome.
    static func taskCompleted() {
        let completed = defaults.integer(forKey: Key.completed) + 1
        defaults.set(completed, forKey: Key.completed)
        if completed >= plusIntroAfterTasks, !defaults.bool(forKey: plusIntroShownKey), !PlusStore.shared.isPlus,
           Assistant.shared.status.canSellPlus,
           !Screenshots.isActive {
            defaults.set(true, forKey: plusIntroShownKey)
            defaults.set(true, forKey: plusIntroPendingKey)
            return
        }
        guard !Screenshots.isActive,
              allowed(completed: completed, days: defaults.integer(forKey: Key.days),
                      promptedVersion: defaults.string(forKey: Key.version), currentVersion: currentVersion,
                      lastPrompt: defaults.object(forKey: Key.date) as? Date) else { return }
        // After the completion screen animates away, so the dialog doesn't land on a transition.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else { return }
            defaults.set(currentVersion, forKey: Key.version)
            defaults.set(Date(), forKey: Key.date)
            AppStore.requestReview(in: scene)
            Analytics.shared.log("review_prompt_shown", ["tasks_completed": completed])
        }
    }
}
