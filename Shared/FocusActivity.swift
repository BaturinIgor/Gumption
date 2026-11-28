import ActivityKit
import Foundation

/// The Live Activity and Dynamic Island for a running focus or break (requirement 8).
/// The countdown is drawn by the system from `endsAt`, so it is right even when the app is not running (D2).
struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var stepText: String
        /// "Step 2 of 5" or empty.
        var stepLabel: String
        var startedAt: Date
        var endsAt: Date
        var isBreak: Bool
    }

    var taskID: UUID
    var taskTitle: String
}

@MainActor
enum LiveActivityBridge {
    /// Requests and updates run one after another, so two quick calls can't start two activities.
    private static var queue: Task<Void, Never>?

    private static func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = queue
        queue = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    static var current: Activity<FocusActivityAttributes>? {
        Activity<FocusActivityAttributes>.activities.first
    }

    static func show(taskID: UUID, title: String, state: FocusActivityAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: state, staleDate: state.endsAt.addingTimeInterval(60 * 60))
        enqueue {
            if let activity = current, activity.attributes.taskID == taskID {
                await activity.update(content)
                return
            }
            for old in Activity<FocusActivityAttributes>.activities { await old.end(nil, dismissalPolicy: .immediate) }
            do {
                _ = try Activity.request(attributes: FocusActivityAttributes(taskID: taskID, taskTitle: title),
                                         content: content, pushType: nil)
            } catch {
                print("Live Activity request failed: \(type(of: error))")
            }
        }
    }

    static func end() {
        enqueue {
            for activity in Activity<FocusActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
