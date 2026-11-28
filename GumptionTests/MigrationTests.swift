import SwiftData
import XCTest
@testable import Gumption

/// D8: every store an earlier build wrote must open in this build with all data intact.
/// When a schema version is added, add a test here that writes a store with the old
/// schema and opens it through `Persistence.makeContainer`.
@MainActor
final class MigrationTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    /// Builds before the versioned schema used a plain `Schema` of the same models.
    func testUnversionedStoreOpensWithMigrationPlan() throws {
        let url = tempDir.appending(path: "old.store")
        let taskID: UUID
        do {
            let oldSchema = Schema([GumptionSchemaV1.TaskItem.self, GumptionSchemaV1.TaskStep.self,
                                    GumptionSchemaV1.FocusSession.self])
            let config = ModelConfiguration(schema: oldSchema, url: url, cloudKitDatabase: .none)
            let container = try ModelContainer(for: oldSchema, configurations: config)
            let context = ModelContext(container)
            let task = TaskItem(title: "Call the dentist", energy: 0, estimateMinutes: 5)
            taskID = task.id
            context.insert(task)
            let step = TaskStep(text: "Find the number", order: 0, minutes: 1)
            context.insert(step)
            step.task = task
            context.insert(FocusSession(taskID: task.id, stepID: step.id, plannedSeconds: 120))
            try context.save()
        }

        let container = try Persistence.makeContainer(storeURL: url, appVersion: "test",
                                                      cloudKitDatabase: .none)
        let context = ModelContext(container)
        let task = try XCTUnwrap(context.fetch(FetchDescriptor<TaskItem>()).first)
        XCTAssertEqual(task.id, taskID)
        XCTAssertEqual(task.title, "Call the dentist")
        XCTAssertEqual(task.energy, 0)
        XCTAssertEqual(task.orderedSteps.map(\.text), ["Find the number"])
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FocusSession>()), 1)
    }

    /// A store that can't be opened is restored from the backup, and the broken
    /// files are kept in FailedStores instead of being deleted.
    func testRestoreKeepsFailedStoreAside() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let url = tempDir.appending(path: "app.store")
        try Data("good".utf8).write(to: url)
        try StoreBackup.backupIfVersionChanged(storeURL: url, appVersion: "1", defaults: defaults)
        try Data("broken".utf8).write(to: url)

        XCTAssertTrue(try StoreBackup.restoreLatest(storeURL: url))

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "good")
        let failed = StoreBackup.failedStoresDirectory(for: url)
        let kept = try FileManager.default.contentsOfDirectory(at: failed, includingPropertiesForKeys: nil)
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(try String(contentsOf: kept[0].appending(path: "app.store"), encoding: .utf8), "broken")
    }

    func testRestoreWithoutBackupReportsFalse() throws {
        let url = tempDir.appending(path: "none.store")
        try Data("x".utf8).write(to: url)
        XCTAssertFalse(try StoreBackup.restoreLatest(storeURL: url))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "x")
    }

    func testLegacyStoreMovesWithoutOverwriting() throws {
        let legacy = tempDir.appending(path: "legacy/Gumption.store")
        let target = tempDir.appending(path: "group/Gumption.store")
        try FileManager.default.createDirectory(at: legacy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("legacy".utf8).write(to: legacy)

        try StoreLocation.moveLegacyStoreIfNeeded(from: legacy, to: target)
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "legacy")
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))

        // A second legacy file never replaces a store that is already there.
        try Data("other".utf8).write(to: legacy)
        try StoreLocation.moveLegacyStoreIfNeeded(from: legacy, to: target)
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "legacy")
    }
}
