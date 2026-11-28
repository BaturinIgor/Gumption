import Foundation

/// What the widgets show, written by the app to the App Group on every save.
/// Widgets never open the database, so they can't interfere with it or with iCloud sync.
struct WidgetSnapshot: Codable, Equatable {
    struct Item: Codable, Equatable {
        var taskID: UUID
        var title: String
        var nextStep: String?
        var stepMinutes: Int?
    }

    var next: Item?
    var openCount: Int
    var focusMinutesToday: Int
    var updatedAt: Date

    static let key = "widget.snapshot"
    static let empty = WidgetSnapshot(next: nil, openCount: 0, focusMinutesToday: 0, updatedAt: .distantPast)

    static var defaults: UserDefaults { UserDefaults(suiteName: Persistence.appGroupID) ?? .standard }

    static func load() -> WidgetSnapshot {
        guard let data = defaults.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return .empty }
        return snapshot
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.defaults.set(data, forKey: Self.key)
    }
}
