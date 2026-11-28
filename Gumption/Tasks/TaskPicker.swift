import Foundation

/// Energy levels used by "Pick for me" (requirement 2). Stored as `TaskItem.energy`.
enum Energy: Int, CaseIterable, Identifiable {
    case low = 0, some = 1, lots = 2
    var id: Int { rawValue }

    var label: String {
        switch self {
        case .low: String(localized: "Low")
        case .some: String(localized: "Some")
        case .lots: String(localized: "Lots")
        }
    }

    /// How much energy a task needs, for list rows.
    var needsLabel: String {
        switch self {
        case .low: String(localized: "Easy start")
        case .some: String(localized: "Needs some energy")
        case .lots: String(localized: "Needs lots of energy")
        }
    }

    var symbol: String {
        switch self {
        case .low: "battery.25percent"
        case .some: "battery.50percent"
        case .lots: "battery.100percent"
        }
    }

    var analyticsValue: String { ["low", "some", "lots"][rawValue] }
}

/// Picks one task to start. A task fits if it needs no more energy than the person has.
/// Low energy prefers tasks with a tiny next step. Re-rolls never repeat a task until all were shown.
enum TaskPicker {
    static let maxRerolls = 3

    struct Candidate: Equatable {
        let id: UUID
        let energy: Int
        /// Minutes of the next step, if known.
        let nextStepMinutes: Int?
        let createdAt: Date
    }

    static func pick(from candidates: [Candidate], energy: Energy, excluding shown: Set<UUID>,
                     random: (Int) -> Int = { Int.random(in: 0..<$0) }) -> UUID? {
        guard !candidates.isEmpty else { return nil }
        let fitting = candidates.filter { $0.energy <= energy.rawValue }
        // Nothing fits: offer the gentlest task anyway, with a smaller first step suggested on screen.
        var pool = fitting.isEmpty ? candidates.sorted { $0.energy < $1.energy }.prefix(1).map { $0 } : fitting
        let fresh = pool.filter { !shown.contains($0.id) }
        if !fresh.isEmpty { pool = fresh }
        if energy == .low {
            let tiny = pool.filter { ($0.nextStepMinutes ?? 99) <= 5 }
            if !tiny.isEmpty { pool = tiny }
        }
        return pool[random(pool.count)].id
    }
}

/// Welcome back after a long gap (requirement 16): no counting of missed days, old tasks
/// quietly moved to "Later", one small task offered.
enum WelcomeBack {
    static let lastActiveKey = "welcomeBack.lastActive"
    static let gapDays = 7
    /// Tasks untouched this long are moved to "Later" on return.
    static let staleDays = 14
    static let offeredMinutes = 5

    static func isReturning(lastActive: Date?, now: Date = .now) -> Bool {
        guard let lastActive else { return false }
        return now.timeIntervalSince(lastActive) >= Double(gapDays) * 86_400
    }

    static func isStale(updatedAt: Date, now: Date = .now) -> Bool {
        now.timeIntervalSince(updatedAt) >= Double(staleDays) * 86_400
    }
}
