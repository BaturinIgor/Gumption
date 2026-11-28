import Foundation

/// Moments in a session where the buddy says something (requirement 5).
enum BuddyMoment: String, CaseIterable, Sendable {
    case greeting
    case checkIn
    case wrapUp
    case stepDone
}

/// The buddy's canned lines. Always available, offline, in every language.
/// Apple Intelligence personalises them when it can; these are the floor.
enum BuddyLines {
    static func all(_ moment: BuddyMoment) -> [String] {
        switch moment {
        case .greeting:
            return [String(localized: "I'm right here. Just the first bit, nothing more."),
                    String(localized: "Let's do this together. Tiny is fine."),
                    String(localized: "I'll keep you company. Start whenever you like."),
                    String(localized: "No pressure. We're only doing this one step."),
                    String(localized: "Sitting with you. Let's begin small.")]
        case .checkIn:
            return [String(localized: "Still here with you. You're doing it."),
                    String(localized: "Halfway. Whatever you've done so far counts."),
                    String(localized: "Quick check-in: you're working on it, and that's the hard part."),
                    String(localized: "I see you. Keep going at your pace.")]
        case .wrapUp:
            return [String(localized: "Time's up. How did that go?"),
                    String(localized: "That's the timer. Done, or want a little longer?"),
                    String(localized: "Nice stretch of focus. Where did you get to?")]
        case .stepDone:
            return [String(localized: "Nice. That counts."),
                    String(localized: "Done. Starting was the hard part."),
                    String(localized: "Look at you go."),
                    String(localized: "One more thing off your mind."),
                    String(localized: "That's real progress.")]
        }
    }

    /// Picks a line that changes from session to session but stays stable within one.
    static func pick(_ moment: BuddyMoment, seed: Int) -> String {
        let lines = all(moment)
        return lines[abs(seed) % lines.count]
    }
}
