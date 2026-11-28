import Foundation
import SwiftData

// CloudKit-compatible models (docs/data-safety.md):
// every property is optional or has a default, no unique constraints,
// relationships are optional. Stable UUIDs keep export/import lossless (D10).
//
// The models live in a versioned schema (D8). The app always uses the latest
// version through the typealiases below. To change a model: copy the schema to
// `GumptionSchemaV2`, change it there, add a stage to `GumptionMigrationPlan`,
// and add a test that opens a V1 store.

typealias TaskItem = GumptionSchemaV2.TaskItem
typealias TaskStep = GumptionSchemaV2.TaskStep
typealias FocusSession = GumptionSchemaV2.FocusSession

/// Shipped in 0.1 builds. Frozen: never edit, only copy forward.
enum GumptionSchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [TaskItem.self, TaskStep.self, FocusSession.self]
    }

    @Model
    final class TaskItem {
        var id: UUID = UUID()
        var title: String = ""
        var createdAt: Date = Date.now
        var updatedAt: Date = Date.now
        /// Energy the task needs: 0 low, 1 some, 2 lots.
        var energy: Int = 1
        var estimateMinutes: Int?
        var completedAt: Date?
        /// Soft delete (D7). A task with `deletedAt` set is hidden and purged after 30 days.
        var deletedAt: Date?

        @Relationship(deleteRule: .cascade, inverse: \TaskStep.task)
        var steps: [TaskStep]? = []

        init(title: String, energy: Int = 1, estimateMinutes: Int? = nil) {
            self.title = title
            self.energy = energy
            self.estimateMinutes = estimateMinutes
        }

        var orderedSteps: [TaskStep] {
            (steps ?? []).sorted { $0.order < $1.order }
        }

        var nextStep: TaskStep? {
            orderedSteps.first { $0.doneAt == nil }
        }
    }

    @Model
    final class TaskStep {
        var id: UUID = UUID()
        var text: String = ""
        var order: Int = 0
        var minutes: Int?
        var doneAt: Date?
        var task: TaskItem?

        init(text: String, order: Int, minutes: Int? = nil) {
            self.text = text
            self.order = order
            self.minutes = minutes
        }
    }

    @Model
    final class FocusSession {
        var id: UUID = UUID()
        var taskID: UUID?
        var stepID: UUID?
        /// Timer state is stored as timestamps, never as a counter (D2).
        var startedAt: Date = Date.now
        var plannedSeconds: Int = 120
        var endedAt: Date?
        /// "done", "stuck" or nil while running.
        var outcome: String?

        init(taskID: UUID?, stepID: UUID?, plannedSeconds: Int, startedAt: Date = .now) {
            self.taskID = taskID
            self.stepID = stepID
            self.plannedSeconds = plannedSeconds
            self.startedAt = startedAt
        }
    }
}

/// V2: `TaskItem.parkedAt` for the "Later" list.
enum GumptionSchemaV2: VersionedSchema {
    static var versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [TaskItem.self, TaskStep.self, FocusSession.self]
    }

    @Model
    final class TaskItem {
        var id: UUID = UUID()
        var title: String = ""
        var createdAt: Date = Date.now
        var updatedAt: Date = Date.now
        /// Energy the task needs: 0 low, 1 some, 2 lots.
        var energy: Int = 1
        var estimateMinutes: Int?
        var completedAt: Date?
        /// Soft delete (D7). A task with `deletedAt` set is hidden and purged after 30 days.
        var deletedAt: Date?
        /// Moved to "Later" (welcome back after a long break, or by hand). Hidden from the
        /// main list but never deleted; one tap brings it back. Added in V2.
        var parkedAt: Date?

        @Relationship(deleteRule: .cascade, inverse: \TaskStep.task)
        var steps: [TaskStep]? = []

        init(title: String, energy: Int = 1, estimateMinutes: Int? = nil) {
            self.title = title
            self.energy = energy
            self.estimateMinutes = estimateMinutes
        }

        var orderedSteps: [TaskStep] {
            (steps ?? []).sorted { $0.order < $1.order }
        }

        var nextStep: TaskStep? {
            orderedSteps.first { $0.doneAt == nil }
        }
    }

    @Model
    final class TaskStep {
        var id: UUID = UUID()
        var text: String = ""
        var order: Int = 0
        var minutes: Int?
        var doneAt: Date?
        var task: TaskItem?

        init(text: String, order: Int, minutes: Int? = nil) {
            self.text = text
            self.order = order
            self.minutes = minutes
        }
    }

    @Model
    final class FocusSession {
        var id: UUID = UUID()
        var taskID: UUID?
        var stepID: UUID?
        /// Timer state is stored as timestamps, never as a counter (D2).
        var startedAt: Date = Date.now
        var plannedSeconds: Int = 120
        var endedAt: Date?
        /// "done", "stuck" or nil while running.
        var outcome: String?

        init(taskID: UUID?, stepID: UUID?, plannedSeconds: Int, startedAt: Date = .now) {
            self.taskID = taskID
            self.stepID = stepID
            self.plannedSeconds = plannedSeconds
            self.startedAt = startedAt
        }
    }
}

/// Every schema version the app has ever shipped, oldest first (D8).
enum GumptionMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [GumptionSchemaV1.self, GumptionSchemaV2.self] }
    static var stages: [MigrationStage] { [v1ToV2] }

    /// Adds an optional property: no data changes.
    static let v1ToV2 = MigrationStage.lightweight(fromVersion: GumptionSchemaV1.self, toVersion: GumptionSchemaV2.self)
}
