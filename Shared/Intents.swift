import AppIntents
import Foundation

/// Work the intents need from the app. Set by the app at launch; intents marked as
/// LiveActivityIntent or with openAppWhenRun always run in the app's process.
@MainActor
enum IntentActions {
    static var completeStep: ((UUID) async -> Void)?
    static var addTask: ((String) async -> Bool)?
    static var open: ((URL) -> Void)?
}

/// "Done" on the lock screen and in the Dynamic Island.
struct CompleteStepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Mark step done"
    static let isDiscoverable = false

    @Parameter(title: "Task") var taskID: String

    init() {}
    init(taskID: UUID) { self.taskID = taskID.uuidString }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: taskID) { await IntentActions.completeStep?(id) }
        return .result()
    }
}

/// Opens the app and picks a task to start (widget, control, Siri).
struct StartFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Start focusing"
    static let description = IntentDescription("Opens Gumption and picks one thing to start.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentActions.open?(URL(string: "gumption://pick")!)
        return .result()
    }
}

/// Opens the app ready to capture by voice (Control Center, Action button).
struct VoiceCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a task by voice"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentActions.open?(URL(string: "gumption://add?voice=1")!)
        return .result()
    }
}

/// "Add a task in Gumption": Siri and Shortcuts, no app opening needed.
struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a task"
    static let description = IntentDescription("Adds a task to Gumption.")

    @Parameter(title: "Task", requestValueDialog: "What's the task?") var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // Never claim it was saved unless it was (D1).
        guard let add = IntentActions.addTask, await add(text) else {
            throw AddTaskError.notSaved
        }
        return .result(dialog: "Added. Start whenever you're ready.")
    }
}

enum AddTaskError: Error, CustomLocalizedStringResourceConvertible {
    case notSaved

    var localizedStringResource: LocalizedStringResource {
        "Couldn't add it just now. Please open Gumption and try again."
    }
}
