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
            let task = GumptionSchemaV1.TaskItem(title: "Call the dentist", energy: 0, estimateMinutes: 5)
            taskID = task.id
            context.insert(task)
            let step = GumptionSchemaV1.TaskStep(text: "Find the number", order: 0, minutes: 1)
            context.insert(step)
            step.task = task
            context.insert(GumptionSchemaV1.FocusSession(taskID: task.id, stepID: step.id, plannedSeconds: 120))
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

    /// V1 store (0.1 builds, versioned) opens as V2 with every field kept and `parkedAt` empty.
    func testV1StoreMigratesToV2() throws {
        let url = tempDir.appending(path: "v1.store")
        let taskID: UUID
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        do {
            let schema = Schema(versionedSchema: GumptionSchemaV1.self)
            let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: config)
            let context = ModelContext(container)
            let task = GumptionSchemaV1.TaskItem(title: "Pay the electricity bill", energy: 2, estimateMinutes: 15)
            task.createdAt = created
            task.deletedAt = created
            taskID = task.id
            context.insert(task)
            for (i, text) in ["Find the bill", "Open the bank app", "Pay"].enumerated() {
                let step = GumptionSchemaV1.TaskStep(text: text, order: i, minutes: 2)
                if i == 0 { step.doneAt = created }
                context.insert(step)
                step.task = task
            }
            let session = GumptionSchemaV1.FocusSession(taskID: task.id, stepID: nil, plannedSeconds: 600, startedAt: created)
            session.endedAt = created.addingTimeInterval(600)
            session.outcome = FocusOutcome.done
            context.insert(session)
            try context.save()
        }

        let container = try Persistence.makeContainer(storeURL: url, appVersion: "v2-test", cloudKitDatabase: .none)
        let context = ModelContext(container)
        let task = try XCTUnwrap(context.fetch(FetchDescriptor<TaskItem>()).first)
        XCTAssertEqual(task.id, taskID)
        XCTAssertEqual(task.title, "Pay the electricity bill")
        XCTAssertEqual(task.energy, 2)
        XCTAssertEqual(task.estimateMinutes, 15)
        XCTAssertEqual(task.createdAt, created)
        XCTAssertEqual(task.deletedAt, created)
        XCTAssertNil(task.parkedAt)
        XCTAssertEqual(task.orderedSteps.map(\.text), ["Find the bill", "Open the bank app", "Pay"])
        XCTAssertEqual(task.orderedSteps.first?.doneAt, created)
        let session = try XCTUnwrap(context.fetch(FetchDescriptor<FocusSession>()).first)
        XCTAssertEqual(session.outcome, FocusOutcome.done)
        XCTAssertEqual(session.plannedSeconds, 600)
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
        try Data("newer".utf8).write(to: target)
        try Data("other".utf8).write(to: legacy)
        try StoreLocation.moveLegacyStoreIfNeeded(from: legacy, to: target)
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "newer")
    }

    /// An interrupted move (store copied, marker missing) is finished on the next launch, WAL included.
    func testInterruptedLegacyMoveIsRedone() throws {
        let legacy = tempDir.appending(path: "legacy/Gumption.store")
        let target = tempDir.appending(path: "group/Gumption.store")
        try FileManager.default.createDirectory(at: legacy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("db".utf8).write(to: legacy)
        try Data("wal".utf8).write(to: URL(fileURLWithPath: legacy.path + "-wal"))
        // State after a crash mid-move: the main file copied, the WAL not yet.
        try Data("db".utf8).write(to: target)
        FileManager.default.createFile(atPath: target.path + ".moving", contents: nil)

        try StoreLocation.moveLegacyStoreIfNeeded(from: legacy, to: target)

        XCTAssertEqual(try String(contentsOf: URL(fileURLWithPath: target.path + "-wal"), encoding: .utf8), "wal")
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
    }

    /// A store that fails to open without a fresh backup is never swapped for an old copy.
    func testOldBackupIsNotRestoredAutomatically() throws {
        let url = tempDir.appending(path: "keep.store")
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        try Data("old".utf8).write(to: url)
        try StoreBackup.backupIfVersionChanged(storeURL: url, appVersion: "1", defaults: defaults)
        try Data("not a database, but the newest data".utf8).write(to: url)
        XCTAssertFalse(try StoreBackup.backupIfVersionChanged(storeURL: url, appVersion: "1", defaults: defaults))
        // Same version: opening fails, and the newest file must still be in place.
        XCTAssertThrowsError(try Persistence.makeContainer(storeURL: url, appVersion: "1", cloudKitDatabase: .none,
                                                             defaults: defaults))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "not a database, but the newest data")
    }
}
