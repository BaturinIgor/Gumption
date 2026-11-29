#if DEBUG
import CoreData
import Foundation
import SwiftData

/// Creates every record type and field in the CloudKit Development environment.
/// Debug only, run by hand: launch with `-InitCloudKitSchema`. Uses a throwaway local store,
/// never the person's data. Deploying to Production stays a manual step in CloudKit Console.
enum CloudKitSchema {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-InitCloudKitSchema") }

    static func initialize() throws {
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: GumptionSchemaV2.models) else {
            throw CocoaError(.coreData)
        }
        let dir = FileManager.default.temporaryDirectory.appending(path: "ck-schema-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let description = NSPersistentStoreDescription(url: dir.appending(path: "schema.store"))
        description.cloudKitContainerOptions = .init(containerIdentifier: "iCloud.app.gumption.Gumption")
        description.shouldAddStoreAsynchronously = false
        let container = NSPersistentCloudKitContainer(name: "GumptionSchema", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { _, error in failure = error }
        if let failure { throw failure }
        try container.initializeCloudKitSchema()
    }
}
#endif
