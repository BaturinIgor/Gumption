import XCTest
@testable import Gumption

final class RemindersTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    func testAtMostTwoADay() {
        var settings = Reminders.Settings()
        settings.perDay = 5
        let plan = Reminders.plan(settings: settings, now: date(1, 8), focusedToday: false, hasOpenTasks: true, calendar: calendar)
        let byDay = Dictionary(grouping: plan) { calendar.startOfDay(for: $0.date) }
        XCTAssertTrue(byDay.values.allSatisfy { $0.count <= 2 })
        XCTAssertEqual(plan.count, 14)
    }

    func testSkipsTodayAfterFocusAndPastTimes() {
        let settings = Reminders.Settings(enabled: true, perDay: 2, morningHour: 10, afternoonHour: 16)
        let focused = Reminders.plan(settings: settings, now: date(1, 8), focusedToday: true, hasOpenTasks: true, calendar: calendar)
        XCTAssertFalse(focused.contains { calendar.isDate($0.date, inSameDayAs: date(1, 8)) })
        let afternoon = Reminders.plan(settings: settings, now: date(1, 12), focusedToday: false, hasOpenTasks: true, calendar: calendar)
        XCTAssertEqual(afternoon.first?.date, date(1, 16))
    }

    func testNothingWhenOffOrNoTasks() {
        XCTAssertTrue(Reminders.plan(settings: .init(enabled: false), now: .now, focusedToday: false, hasOpenTasks: true).isEmpty)
        XCTAssertTrue(Reminders.plan(settings: .init(), now: .now, focusedToday: false, hasOpenTasks: false).isEmpty)
    }

    func testCopyHasNoGuilt() {
        let banned = ["overdue", "late", "missed", "behind", "streak", "!"]
        for i in 0..<5 {
            let line = Reminders.line(i).lowercased()
            for word in banned { XCTAssertFalse(line.contains(word), line) }
        }
    }

    func testTrialReminderTwoDaysBefore() {
        let end = date(10, 12)
        XCTAssertEqual(TrialReminder.fireDate(endsAt: end, now: date(1, 0)), date(8, 12))
        XCTAssertNil(TrialReminder.fireDate(endsAt: end, now: date(9, 0)))
        XCTAssertTrue(TrialReminder.showBanner(isTrial: true, endsAt: end, now: date(9, 0)))
        XCTAssertFalse(TrialReminder.showBanner(isTrial: true, endsAt: end, now: date(5, 0)))
        XCTAssertFalse(TrialReminder.showBanner(isTrial: false, endsAt: end, now: date(9, 0)))
    }

    @MainActor
    func testReviewOnlyAfterRealUse() {
        XCTAssertFalse(ReviewPrompt.allowed(completed: 2, days: 5, promptedVersion: nil, currentVersion: "1.0", lastPrompt: nil))
        XCTAssertFalse(ReviewPrompt.allowed(completed: 5, days: 1, promptedVersion: nil, currentVersion: "1.0", lastPrompt: nil))
        XCTAssertTrue(ReviewPrompt.allowed(completed: 3, days: 2, promptedVersion: nil, currentVersion: "1.0", lastPrompt: nil))
        XCTAssertFalse(ReviewPrompt.allowed(completed: 9, days: 9, promptedVersion: "1.0", currentVersion: "1.0", lastPrompt: nil))
        XCTAssertFalse(ReviewPrompt.allowed(completed: 9, days: 9, promptedVersion: "0.9", currentVersion: "1.0",
                                            lastPrompt: .now.addingTimeInterval(-10 * 86_400)))
    }
}
