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

enum LiveActivityBridge {
    static var current: Activity<FocusActivityAttributes>? {
        Activity<FocusActivityAttributes>.activities.first
    }

    static func show(taskID: UUID, title: String, state: FocusActivityAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: state, staleDate: state.endsAt.addingTimeInterval(60 * 60))
        Task {
            if let activity = current, activity.attributes.taskID == taskID {
                await activity.update(content)
                return
            }
            for old in Activity<FocusActivityAttributes>.activities { await old.end(nil, dismissalPolicy: .immediate) }
            _ = try? Activity.request(attributes: FocusActivityAttributes(taskID: taskID, taskTitle: title),
                                      content: content, pushType: nil)
        }
    }

    static func end() {
        Task {
            for activity in Activity<FocusActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
