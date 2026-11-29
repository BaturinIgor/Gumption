import Foundation
import SwiftData

/// Sample data for App Store screenshots, in the current app language.
/// Only used with the `-Screenshots <scene>` launch argument; lives in memory only.
@MainActor
enum ScreenshotData {
    static func container() throws -> ModelContainer {
        let container = try Persistence.makeContainer(inMemory: true)
        if Screenshots.scene != "first" { fill(container.mainContext) }
        return container
    }

    static let kitchenID = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    static let emailID = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!

    static func fill(_ context: ModelContext) {
        let now = Date.now
        let calendar = Calendar.current

        let email = TaskItem(title: String(localized: "Reply to the landlord"), energy: 0, estimateMinutes: 10)
        email.id = emailID
        add(email, steps: [(String(localized: "Open the message"), 1, false),
                           (String(localized: "Write one sentence: the main point"), 3, false),
                           (String(localized: "Press Send"), 1, false)], to: context)

        let kitchen = TaskItem(title: String(localized: "Clean the kitchen"), energy: 1, estimateMinutes: 30)
        kitchen.id = kitchenID
        add(kitchen, steps: [(String(localized: "Turn on some music"), 1, true),
                             (String(localized: "Clear the sink"), 3, true),
                             (String(localized: "Do only the cups first"), 5, false),
                             (String(localized: "Then the plates"), 5, false),
                             (String(localized: "Wipe the counter once"), 2, false)], to: context)

        for (title, energy) in [(String(localized: "Book the dentist"), 1), (String(localized: "Tax form, first page"), 2),
                                (String(localized: "Water the plants"), 0)] {
            context.insert(TaskItem(title: title, energy: energy))
        }

        // A week of gentle progress, including rest days.
        let minutesPerDay = [25, 0, 40, 15, 0, 55, 30]
        for (offset, minutes) in minutesPerDay.enumerated() where minutes > 0 {
            let day = calendar.date(byAdding: .day, value: offset - 6, to: calendar.startOfDay(for: now))!
            let start = day.addingTimeInterval(10 * 3600)
            let session = FocusSession(taskID: UUID(), stepID: nil, plannedSeconds: minutes * 60, startedAt: start)
            session.endedAt = start.addingTimeInterval(TimeInterval(minutes * 60))
            session.outcome = FocusOutcome.done
            context.insert(session)
            for i in 0..<(minutes / 10) {
                let step = TaskStep(text: "·", order: 100 + i, minutes: 5)
                step.doneAt = start
                context.insert(step)
            }
        }

        // The running session for the focus screenshot: 3:20 into 10 minutes.
        let running = FocusSession(taskID: kitchenID, stepID: kitchen.nextStep?.id, plannedSeconds: 600,
                                   startedAt: now.addingTimeInterval(-200))
        context.insert(running)
        try? context.save()
    }

    private static func add(_ task: TaskItem, steps: [(String, Int, Bool)], to context: ModelContext) {
        context.insert(task)
        for (i, item) in steps.enumerated() {
            let step = TaskStep(text: item.0, order: i, minutes: item.1)
            if item.2 { step.doneAt = .now }
            context.insert(step)
            step.task = task
        }
    }

    /// Opens the screen for the requested scene.
    static func route(_ context: ModelContext) async {
        // Let the navigation stack settle first; pushing during launch leaves an empty page.
        try? await Task.sleep(for: .milliseconds(1500))
        switch Screenshots.scene {
        case "focus", "stuck", "stepdone": AppRouter.shared.pending = .focus(kitchenID, stuck: false)
        case "detail", "breakdown": AppRouter.shared.pending = .detail(kitchenID)
        case "pick": AppRouter.shared.pending = .pick
        case "week": AppRouter.shared.pending = .week
        case "settings": AppRouter.shared.pending = .settings
        case "paywall": AppRouter.shared.pending = .paywall
        default: break
        }
    }
}
