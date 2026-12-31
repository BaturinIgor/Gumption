import Foundation
import UserNotifications

/// Gentle reminders (requirement 9): local only, at most two a day, never guilt.
/// The schedule is rebuilt every time the app becomes active, for the next 7 days, so the
/// copy varies and a day the person already focused gets no nudge.
enum Reminders {
    static let enabledKey = "reminders.enabled"
    static let countKey = "reminders.perDay"
    static let morningHourKey = "reminders.morningHour"
    static let afternoonHourKey = "reminders.afternoonHour"
    static let permissionAskedKey = "reminders.permissionAsked"
    static let idPrefix = "gentle."
    static let maxPerDay = 2
    static let daysAhead = 7

    struct Settings: Equatable {
        var enabled = true
        var perDay = 1
        var morningHour = 10
        var afternoonHour = 16

        static func load(_ defaults: UserDefaults = .standard) -> Settings {
            var s = Settings()
            if defaults.object(forKey: enabledKey) != nil { s.enabled = defaults.bool(forKey: enabledKey) }
            if defaults.object(forKey: countKey) != nil { s.perDay = min(max(defaults.integer(forKey: countKey), 1), maxPerDay) }
            if defaults.object(forKey: morningHourKey) != nil { s.morningHour = min(max(defaults.integer(forKey: morningHourKey), 0), 23) }
            if defaults.object(forKey: afternoonHourKey) != nil { s.afternoonHour = min(max(defaults.integer(forKey: afternoonHourKey), 0), 23) }
            return s
        }
    }

    struct Planned: Equatable {
        var date: Date
        var body: String
    }

    /// Pure schedule so it can be tested: which reminders to fire, from `now` for `daysAhead` days.
    static func plan(settings: Settings, now: Date, focusedToday: Bool, hasOpenTasks: Bool,
                     calendar: Calendar = .current) -> [Planned] {
        guard settings.enabled, hasOpenTasks else { return [] }
        let hours = Array([settings.morningHour, settings.afternoonHour].prefix(min(settings.perDay, maxPerDay)))
        var result: [Planned] = []
        let today = calendar.startOfDay(for: now)
        for day in 0..<daysAhead {
            guard let date = calendar.date(byAdding: .day, value: day, to: today) else { continue }
            if day == 0 && focusedToday { continue }
            for (index, hour) in hours.enumerated() {
                guard let fire = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date), fire > now else { continue }
                result.append(Planned(date: fire, body: line(day * maxPerDay + index)))
            }
        }
        return result
    }

    static func line(_ index: Int) -> String {
        let lines = [
            String(localized: "One tiny step? Your next one takes about 2 minutes."),
            String(localized: "If you've got a minute, I'm here to start something small with you."),
            String(localized: "No pressure. Want to do just the first bit of something?"),
            String(localized: "A small start counts. Tap to begin with me."),
            String(localized: "Whenever you're ready: one step, two minutes, together."),
        ]
        return lines[index % lines.count]
    }

    @MainActor private static var queue: Task<Void, Never>?

    /// Rebuilds the schedule. Calls are queued so two rebuilds never interleave.
    @MainActor
    static func reschedule(focusedToday: Bool, hasOpenTasks: Bool) async {
        let previous = queue
        let task = Task {
            await previous?.value
            await rebuild(focusedToday: focusedToday, hasOpenTasks: hasOpenTasks)
        }
        queue = task
        await task.value
    }

    private static func rebuild(focusedToday: Bool, hasOpenTasks: Bool) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }
        for (i, item) in plan(settings: .load(), now: .now, focusedToday: focusedToday, hasOpenTasks: hasOpenTasks).enumerated() {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Gumption")
            content.body = item.body
            content.sound = nil
            content.interruptionLevel = .passive
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
            let request = UNNotificationRequest(identifier: "\(idPrefix)\(i)", content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
            try? await center.add(request)
        }
    }

    /// Asked only after the first finished session (requirement 13).
    static var shouldAskPermission: Bool {
        !UserDefaults.standard.bool(forKey: permissionAskedKey)
    }

    @discardableResult
    static func requestPermission() async -> Bool {
        UserDefaults.standard.set(true, forKey: permissionAskedKey)
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        await MainActor.run { Analytics.shared.log("notification_permission", ["granted": granted]) }
        // Asked right after a session: today already has a start, schedule from tomorrow.
        if granted { await reschedule(focusedToday: true, hasOpenTasks: true) }
        return granted
    }
}

/// Removing notifications waits for the system's answer. On the main thread a slow answer froze the app
/// just as the focus screen opened, so it happens here, one at a time and in order.
private let notificationQueue = DispatchQueue(label: "app.gumption.notifications", qos: .userInitiated)

/// A soft nudge back to a focus session that was minimized and is still running. One at most,
/// local, never guilt, and only while the session still has time left.
enum FocusReturn {
    static let id = "focus.return"
    static let delay: TimeInterval = 3 * 60

    /// When to nudge, or nil when the session would end before the nudge anyway.
    static func fireDate(minimizedAt: Date, sessionEndsAt: Date) -> Date? {
        let fire = minimizedAt.addingTimeInterval(delay)
        return fire < sessionEndsAt ? fire : nil
    }

    @MainActor
    static func schedule(minimizedAt: Date = .now, sessionEndsAt: Date) async {
        await withCheckedContinuation { done in
            cancel()
            notificationQueue.async { done.resume() }
        }
        guard Reminders.Settings.load().enabled,
              let fire = fireDate(minimizedAt: minimizedAt, sessionEndsAt: sessionEndsAt) else { return }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Gumption")
        content.body = String(localized: "Your step is still here. Come back whenever you're ready.")
        content.sound = nil
        content.interruptionLevel = .passive
        let interval = max(1, fire.timeIntervalSinceNow)
        try? await center.add(UNNotificationRequest(identifier: id, content: content,
                                                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)))
        Analytics.shared.log("focus_return_prompt", ["scheduled": true])
    }

    static func cancel() {
        notificationQueue.async {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [id])
            center.removeDeliveredNotifications(withIdentifiers: [id])
        }
    }
}

/// Honest pricing (principle 6): a reminder two days before a free trial turns into a charge.
enum TrialReminder {
    static let id = "trial.ending"
    static let leadTime: TimeInterval = 2 * 86_400

    static func fireDate(endsAt: Date, now: Date = .now) -> Date? {
        let date = endsAt.addingTimeInterval(-leadTime)
        return date > now ? date : nil
    }

    static func sync(isTrial: Bool, endsAt: Date?) {
        notificationQueue.async {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [id])
            guard isTrial, let endsAt, let fire = fireDate(endsAt: endsAt) else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Your free week ends in 2 days")
            content.body = String(localized: "If Plus isn't for you, cancel in Settings → Apple ID → Subscriptions. No hard feelings, your data stays.")
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            center.add(UNNotificationRequest(identifier: id, content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }

    /// Whether the in-app banner should show (also covers people who declined notifications).
    static func showBanner(isTrial: Bool, endsAt: Date?, now: Date = .now) -> Bool {
        guard isTrial, let endsAt else { return false }
        let left = endsAt.timeIntervalSince(now)
        return left > 0 && left <= leadTime
    }
}
