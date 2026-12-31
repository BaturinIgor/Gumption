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
        cloudKitDatabase: ModelConfiguration.CloudKitDatabase = .automatic,
        defaults: UserDefaults = .standard
    ) throws -> ModelContainer {
        if inMemory {
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            return try ModelContainer(for: schema, migrationPlan: GumptionMigrationPlan.self, configurations: config)
        }

        if storeURL == defaultStoreURL {
            try StoreLocation.moveLegacyStoreIfNeeded(to: storeURL)
        }
        let backedUpNow = try StoreBackup.backupIfVersionChanged(storeURL: storeURL, appVersion: appVersion, defaults: defaults)

        let config = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: cloudKitDatabase)
        do {
            return try ModelContainer(for: schema, migrationPlan: GumptionMigrationPlan.self, configurations: config)
        } catch {
            // Roll back automatically only when the copy was taken a moment ago, in this launch, before
            // this update's migration: then it holds exactly the same data and nothing newer can be lost.
            // Any other failure (disk full, device locked, a busy file) goes to the recovery screen,
            // where the person decides; the store is never swapped behind their back (D8).
            guard backedUpNow else { throw error }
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

    /// Called when a save fails twice (the app shows a calm banner and logs the error type).
    @MainActor static var didFailToSave: ((Error) -> Void)?

    /// Saves right away. Called after every user action (D1). Retries once; on failure the change
    /// stays in the context (the next save tries again) and the app is told, so it never pretends.
    @discardableResult
    static func save(_ context: ModelContext) -> Bool {
        do {
            try context.save()
        } catch {
            do {
                try context.save()
            } catch {
                print("Save failed: \(type(of: error))")
                if Thread.isMainThread { MainActor.assumeIsolated { didFailToSave?(error) } }
                return false
            }
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated { didSave?(context) }
        }
        return true
    }

    /// Removes tasks soft-deleted more than 30 days ago (D7).
    static func purgeExpired(_ context: ModelContext, now: Date = .now) throws {
        let cutoff = now.addingTimeInterval(-softDeleteRetention)
        // The date is compared here: SwiftData refuses a predicate that unwraps `deletedAt`.
        let deleted = try context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.deletedAt != nil }))
        for task in deleted {
            if let deletedAt = task.deletedAt, deletedAt < cutoff { context.delete(task) }
        }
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

    /// Returns true when a copy was taken now (first launch of a new version with an existing store).
    @discardableResult
    static func backupIfVersionChanged(
        storeURL: URL,
        appVersion: String,
        defaults: UserDefaults = .standard
    ) throws -> Bool {
        let fm = FileManager.default
        try fm.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { defaults.set(appVersion, forKey: versionKey) }

        guard fm.fileExists(atPath: storeURL.path),
              defaults.string(forKey: versionKey) != appVersion else { return false }

        let folder = backupDirectory(for: storeURL)
            .appending(path: "\(Int(Date.now.timeIntervalSince1970))", directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in storeFiles(storeURL) where fm.fileExists(atPath: file.path) {
            try fm.copyItem(at: file, to: folder.appending(path: file.lastPathComponent))
        }
        try pruneOldBackups(storeURL: storeURL, keep: 3)
        return true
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

    /// Moves a store written by an early build from Application Support into the App Group
    /// container, with its backups. All store files are copied first and the originals removed
    /// only after every copy succeeded, so an interrupted move is simply redone on the next launch
    /// (a marker file says the move finished). Never overwrites a store that was already in use there.
    static func moveLegacyStoreIfNeeded(from legacy: URL = legacyStoreURL, to storeURL: URL) throws {
        let fm = FileManager.default
        let marker = storeURL.deletingLastPathComponent().appending(path: ".legacy-move-done")
        guard legacy.standardizedFileURL != storeURL.standardizedFileURL,
              fm.fileExists(atPath: legacy.path),
              !fm.fileExists(atPath: marker.path) else { return }
        // A store at the destination without the marker can only be a half-finished copy from us,
        // unless it has data of its own from a newer launch: then leave everything as it is.
        if fm.fileExists(atPath: storeURL.path), !fm.fileExists(atPath: storeURL.path + ".moving") { return }
        try fm.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: storeURL.path + ".moving", contents: nil)
        for (old, new) in zip(StoreBackup.storeFiles(legacy), StoreBackup.storeFiles(storeURL)) {
            if fm.fileExists(atPath: new.path) { try fm.removeItem(at: new) }
            if fm.fileExists(atPath: old.path) { try fm.copyItem(at: old, to: new) }
        }
        let oldBackups = StoreBackup.backupDirectory(for: legacy)
        let newBackups = StoreBackup.backupDirectory(for: storeURL)
        if fm.fileExists(atPath: oldBackups.path), !fm.fileExists(atPath: newBackups.path) {
            try fm.copyItem(at: oldBackups, to: newBackups)
        }
        fm.createFile(atPath: marker.path, contents: nil)
        try? fm.removeItem(atPath: storeURL.path + ".moving")
        for old in StoreBackup.storeFiles(legacy) where fm.fileExists(atPath: old.path) {
            try? fm.removeItem(at: old)
        }
        if fm.fileExists(atPath: oldBackups.path) { try? fm.removeItem(at: oldBackups) }
    }
}
