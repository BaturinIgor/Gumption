import Foundation
import SwiftData

enum Persistence {
    static let schema = Schema(versionedSchema: GumptionSchemaV2.self)
    /// Shared with the widgets and the Live Activity, so they read the same store.
    static let appGroupID = "group.app.gumption.Gumption"
    static let softDeleteRetention: TimeInterval = 30 * 24 * 60 * 60

    /// Opens the store on device, synced to the user's private iCloud database when
    /// the iCloud entitlement and account are available (D3). Takes a backup of the
    /// store first when the app version changed, so a failed migration can be rolled back (D8).
    static func makeContainer(
        inMemory: Bool = false,
        storeURL: URL = defaultStoreURL,
        appVersion: String = currentAppVersion,
        cloudKitDatabase: ModelConfiguration.CloudKitDatabase = .automatic
    ) throws -> ModelContainer {
        if inMemory {
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            return try ModelContainer(for: schema, migrationPlan: GumptionMigrationPlan.self, configurations: config)
        }

        if storeURL == defaultStoreURL {
            try StoreLocation.moveLegacyStoreIfNeeded(to: storeURL)
        }
        try StoreBackup.backupIfVersionChanged(storeURL: storeURL, appVersion: appVersion)

        let config = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: cloudKitDatabase)
        do {
            return try ModelContainer(for: schema, migrationPlan: GumptionMigrationPlan.self, configurations: config)
        } catch {
            // Migration or open failed: restore the pre-update copy and try once more.
            // The store that failed is kept aside, never deleted.
            guard try StoreBackup.restoreLatest(storeURL: storeURL) else { throw error }
            return try ModelContainer(for: schema, migrationPlan: GumptionMigrationPlan.self, configurations: config)
        }
    }

    static var defaultStoreURL: URL {
        StoreLocation.directory(appGroupID: appGroupID).appending(path: "Gumption.store")
    }

    static var currentAppVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "0"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "\(short)(\(build))"
    }

    /// Called after every successful save (the app refreshes widgets from it).
    @MainActor static var didSave: ((ModelContext) -> Void)?

    /// Saves right away. Called after every user action (D1).
    static func save(_ context: ModelContext) {
        do {
            try context.save()
            if Thread.isMainThread {
                MainActor.assumeIsolated { didSave?(context) }
            }
        } catch {
            // Keep the change in the context; SwiftData retries on the next save.
            assertionFailure("Save failed: \(error)")
        }
    }

    /// Removes tasks soft-deleted more than 30 days ago (D7).
    static func purgeExpired(_ context: ModelContext, now: Date = .now) throws {
        let cutoff = now.addingTimeInterval(-softDeleteRetention)
        let expired = try context.fetch(FetchDescriptor<TaskItem>(
            predicate: #Predicate { task in
                task.deletedAt != nil && task.deletedAt! < cutoff
            }
        ))
        for task in expired { context.delete(task) }
        try context.save()
    }
}

enum StoreBackup {
    private static let versionKey = "gumption.lastStoreVersion"

    static func backupDirectory(for storeURL: URL) -> URL {
        storeURL.deletingLastPathComponent().appending(path: "StoreBackups", directoryHint: .isDirectory)
    }

    /// SQLite keeps data in the main file plus -wal and -shm; all three are copied.
    static func storeFiles(_ storeURL: URL) -> [URL] {
        [storeURL,
         URL(fileURLWithPath: storeURL.path + "-wal"),
         URL(fileURLWithPath: storeURL.path + "-shm")]
    }

    static func backupIfVersionChanged(
        storeURL: URL,
        appVersion: String,
        defaults: UserDefaults = .standard
    ) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { defaults.set(appVersion, forKey: versionKey) }

        guard fm.fileExists(atPath: storeURL.path),
              defaults.string(forKey: versionKey) != appVersion else { return }

        let folder = backupDirectory(for: storeURL)
            .appending(path: "\(Int(Date.now.timeIntervalSince1970))", directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in storeFiles(storeURL) where fm.fileExists(atPath: file.path) {
            try fm.copyItem(at: file, to: folder.appending(path: file.lastPathComponent))
        }
        try pruneOldBackups(storeURL: storeURL, keep: 3)
    }

    /// Puts the latest backup in place of the store. The current store files are
    /// moved to `FailedStores` first, so changes made since the backup are never
    /// destroyed and can still be recovered by hand. Returns false if there is no backup.
    @discardableResult
    static func restoreLatest(storeURL: URL) throws -> Bool {
        let fm = FileManager.default
        guard let latest = try backups(storeURL: storeURL).last else { return false }
        try quarantine(storeURL: storeURL)
        for file in storeFiles(storeURL) {
            let source = latest.appending(path: file.lastPathComponent)
            if fm.fileExists(atPath: source.path) { try fm.copyItem(at: source, to: file) }
        }
        return true
    }

    static func failedStoresDirectory(for storeURL: URL) -> URL {
        storeURL.deletingLastPathComponent().appending(path: "FailedStores", directoryHint: .isDirectory)
    }

    private static func quarantine(storeURL: URL) throws {
        let fm = FileManager.default
        let present = storeFiles(storeURL).filter { fm.fileExists(atPath: $0.path) }
        guard !present.isEmpty else { return }
        let folder = failedStoresDirectory(for: storeURL)
            .appending(path: "\(Int(Date.now.timeIntervalSince1970))-\(UUID().uuidString.prefix(8))",
                       directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in present {
            try fm.moveItem(at: file, to: folder.appending(path: file.lastPathComponent))
        }
    }

    /// Backup folders, oldest first. Folder names are Unix timestamps.
    static func backups(storeURL: URL) throws -> [URL] {
        let dir = backupDirectory(for: storeURL)
        guard FileManager.default.fileExists(atPath: dir.path) else { return [] }
        return try FileManager.default
            .contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .sorted { (Int($0.lastPathComponent) ?? 0) < (Int($1.lastPathComponent) ?? 0) }
    }

    private static func pruneOldBackups(storeURL: URL, keep: Int) throws {
        let all = try backups(storeURL: storeURL)
        for old in all.dropLast(keep) { try FileManager.default.removeItem(at: old) }
    }
}

/// Where the store lives. The App Group container is shared with the widgets;
/// without the entitlement (unsigned test builds) it falls back to Application Support.
enum StoreLocation {
    static var legacyStoreURL: URL {
        URL.applicationSupportDirectory.appending(path: "Gumption.store")
    }

    static func directory(appGroupID: String) -> URL {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appending(path: "Library/Application Support", directoryHint: .isDirectory)
            ?? URL.applicationSupportDirectory
    }

    /// Moves a store written by an early build from Application Support into the
    /// App Group container, with its backups. Never overwrites an existing store.
    static func moveLegacyStoreIfNeeded(from legacy: URL = legacyStoreURL, to storeURL: URL) throws {
        let fm = FileManager.default
        guard legacy.standardizedFileURL != storeURL.standardizedFileURL,
              fm.fileExists(atPath: legacy.path),
              !fm.fileExists(atPath: storeURL.path) else { return }
        try fm.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        for (old, new) in zip(StoreBackup.storeFiles(legacy), StoreBackup.storeFiles(storeURL))
        where fm.fileExists(atPath: old.path) {
            try fm.moveItem(at: old, to: new)
        }
        let oldBackups = StoreBackup.backupDirectory(for: legacy)
        let newBackups = StoreBackup.backupDirectory(for: storeURL)
        if fm.fileExists(atPath: oldBackups.path), !fm.fileExists(atPath: newBackups.path) {
            try fm.moveItem(at: oldBackups, to: newBackups)
        }
    }
}
