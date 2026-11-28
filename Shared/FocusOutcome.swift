import Foundation

/// Values stored in `FocusSession.outcome`. Stored as strings so old stores stay readable.
enum FocusOutcome {
    static let done = "done"
    static let stuck = "stuck"
    /// Session ended for a break. The break runs from `endedAt` for the break length,
    /// so it survives a relaunch without any extra state (D2).
    static let breakTime = "break"
    /// A session left running long after its time (app minimized and forgotten). Closed at its
    /// planned end, so it counts what was planned and is not resumed days later.
    static let expired = "expired"

    /// How long after the planned end a running session is still picked up again.
    static let resumeGrace: TimeInterval = 60 * 60
    /// Time past the planned end that still counts as focus (people often keep going a bit).
    static let overtimeCounted: TimeInterval = 15 * 60

    static func isExpired(startedAt: Date, plannedSeconds: Int, now: Date = .now) -> Bool {
        now.timeIntervalSince(startedAt) > TimeInterval(plannedSeconds) + resumeGrace
    }
}

/// Plain values copied out of `FocusSession`, so stats math is testable without a store.
struct SessionRecord: Equatable {
    var taskID: UUID?
    var startedAt: Date
    var endedAt: Date?
    /// Planned length; nil when unknown (older callers), then time is not capped.
    var plannedSeconds: Int?

    init(taskID: UUID?, startedAt: Date, endedAt: Date?, plannedSeconds: Int? = nil) {
        self.taskID = taskID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.plannedSeconds = plannedSeconds
    }

    init(_ session: FocusSession) {
        self.init(taskID: session.taskID, startedAt: session.startedAt, endedAt: session.endedAt,
                  plannedSeconds: session.plannedSeconds)
    }

    /// Focus time of a session. Running sessions count up to `now`. Never more than the planned
    /// time plus a little overtime, so a forgotten session can't turn into days of "focus".
    func seconds(now: Date) -> TimeInterval {
        let raw = max(0, (endedAt ?? now).timeIntervalSince(startedAt))
        guard let plannedSeconds else { return raw }
        return min(raw, TimeInterval(plannedSeconds) + FocusOutcome.overtimeCounted)
    }
}

struct TaskSummary: Equatable {
    var stepsDone: Int
    var focusSeconds: TimeInterval

    var focusMinutes: Int { Int((focusSeconds / 60).rounded()) }

    static func make(stepsDone: Int, sessions: [SessionRecord], now: Date = .now) -> TaskSummary {
        TaskSummary(stepsDone: stepsDone,
                    focusSeconds: sessions.reduce(0) { $0 + $1.seconds(now: now) })
    }
}
