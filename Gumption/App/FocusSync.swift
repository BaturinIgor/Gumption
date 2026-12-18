import AppIntents
import Foundation
import SwiftData
import WidgetKit

extension Notification.Name {
    /// A step was completed outside the focus screen (lock screen, Dynamic Island).
    static let focusChangedExternally = Notification.Name("gumption.focusChangedExternally")
}

/// App-side Live Activity updates from the focus screen's state.
@MainActor
enum LiveActivity {
    static func sync(task: TaskItem, session: FocusSession?, phase: FocusView.Phase, breakMinutes: Int) {
        guard !Screenshots.isActive else { return }
        switch phase {
        case .focusing:
            guard let session else { return }
            LiveActivityBridge.show(taskID: task.id, title: task.title, state: state(task: task, session: session))
        case .onBreak(let startedAt):
            LiveActivityBridge.show(taskID: task.id, title: task.title, state: .init(
                stepText: task.nextStep?.text ?? task.title,
                stepLabel: String(localized: "Break"),
                startedAt: startedAt,
                endsAt: startedAt.addingTimeInterval(TimeInterval(breakMinutes * 60)),
                isBreak: true))
        case .stepDone, .complete:
            end()
        }
    }

    static func state(task: TaskItem, session: FocusSession) -> FocusActivityAttributes.ContentState {
        let steps = task.orderedSteps
        var label = ""
        if let next = task.nextStep, let index = steps.firstIndex(where: { $0.id == next.id }) {
            label = String(localized: "Step \(index + 1) of \(steps.count)")
        }
        return .init(stepText: task.nextStep?.text ?? task.title, stepLabel: label,
                     startedAt: session.startedAt,
                     endsAt: session.startedAt.addingTimeInterval(TimeInterval(session.plannedSeconds)),
                     isBreak: false)
    }

    static func end() { LiveActivityBridge.end() }
}

/// Keeps the widgets' snapshot in step with the store.
@MainActor
enum WidgetRefresher {
    private static var pending: Task<Void, Never>?

    static func refresh(_ context: ModelContext) {
        // Coalesce bursts of saves (typing a task name saves on every keystroke).
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let snapshot = make(context)
            guard snapshot.next != WidgetSnapshot.load().next || snapshot.openCount != WidgetSnapshot.load().openCount
                    || snapshot.focusMinutesToday != WidgetSnapshot.load().focusMinutesToday else { return }
            snapshot.save()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    static func make(_ context: ModelContext, now: Date = .now) -> WidgetSnapshot {
        var descriptor = HomeQueries.open
        descriptor.sortBy = [SortDescriptor(\.updatedAt, order: .reverse)]
        let open = (try? context.fetch(descriptor)) ?? []
        let dayStart = Calendar.current.startOfDay(for: now)
        let sessions = (try? context.fetch(FetchDescriptor<FocusSession>(
            predicate: #Predicate { $0.startedAt >= dayStart }))) ?? []
        let running = sessions.first { $0.endedAt == nil }?.taskID
        // The task already in progress, else one with steps, else the newest.
        let next = open.first { $0.id == running } ?? open.first { $0.nextStep != nil } ?? open.first
        let minutes = sessions.filter { $0.outcome != FocusOutcome.breakTime }
            .reduce(0.0) { $0 + SessionRecord($1).seconds(now: now) } / 60
        return WidgetSnapshot(
            next: next.map { .init(taskID: $0.id, title: $0.title, nextStep: $0.nextStep?.text, stepMinutes: $0.nextStep?.minutes) },
            openCount: open.count,
            focusMinutesToday: Int(minutes.rounded()),
            updatedAt: now)
    }
}

/// Actions triggered from outside the focus screen.
@MainActor
enum FocusEngine {
    /// Closes sessions left running long past their time (D2 stays intact: closed at the planned end).
    static func closeExpiredSessions(_ context: ModelContext, now: Date = .now) {
        let running = (try? context.fetch(FetchDescriptor<FocusSession>(predicate: #Predicate { $0.endedAt == nil }))) ?? []
        var changed = false
        for session in running where FocusOutcome.isExpired(startedAt: session.startedAt, plannedSeconds: session.plannedSeconds, now: now) {
            session.endedAt = session.startedAt.addingTimeInterval(TimeInterval(session.plannedSeconds))
            session.outcome = FocusOutcome.expired
            changed = true
        }
        if changed {
            Persistence.save(context)
            LiveActivity.end()
        }
    }

    static func completeStep(taskID: UUID, context: ModelContext) {
        guard let task = try? context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == taskID })).first else {
            LiveActivity.end()
            return
        }
        let sessions = (try? context.fetch(FetchDescriptor<FocusSession>(
            predicate: #Predicate { $0.taskID == taskID && $0.endedAt == nil }))) ?? []
        for session in sessions {
            session.endedAt = .now
            session.outcome = FocusOutcome.done
        }
        if let step = task.nextStep {
            step.doneAt = .now
        }
        task.updatedAt = .now
        if let next = task.nextStep {
            let minutes = next.minutes ?? UserDefaults.standard.object(forKey: AppSettings.sessionMinutesKey) as? Int
                ?? AppSettings.defaultSessionMinutes
            let session = FocusSession(taskID: task.id, stepID: next.id, plannedSeconds: minutes * 60)
            context.insert(session)
            Persistence.save(context)
            LiveActivityBridge.show(taskID: task.id, title: task.title, state: LiveActivity.state(task: task, session: session))
        } else {
            task.completedAt = .now
            Persistence.save(context)
            LiveActivity.end()
        }
        Analytics.shared.log("step_done", ["from": "live_activity"])
        Analytics.shared.onboardingCompleted()
        NotificationCenter.default.post(name: .focusChangedExternally, object: taskID)
    }
}

/// Siri and Shortcuts phrases.
struct GumptionShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddTaskIntent(), phrases: ["Add a task in \(.applicationName)", "Add to \(.applicationName)"],
                    shortTitle: "Add a task", systemImageName: "plus.circle")
        AppShortcut(intent: StartFocusIntent(), phrases: ["Pick for me in \(.applicationName)", "Start focusing with \(.applicationName)"],
                    shortTitle: "Pick for me", systemImageName: "play.circle")
    }
}
