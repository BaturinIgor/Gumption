import Foundation

extension StuckReason {
    var title: String {
        switch self {
        case .boring: String(localized: "Boring")
        case .scary: String(localized: "Scary")
        case .unclear: String(localized: "Unclear")
        case .tired: String(localized: "Tired")
        }
    }

    var symbol: String {
        switch self {
        case .boring: "zzz"
        case .scary: "bolt.heart"
        case .unclear: "questionmark.circle"
        case .tired: "battery.25percent"
        }
    }

    /// What the buddy says once the reason is picked. Warm, short, points at the suggested option.
    var buddyTip: String {
        switch self {
        case .boring: String(localized: "Boring is real. Let's shrink it to two minutes, then you can stop.")
        case .scary: String(localized: "That's a big feeling for a small step. Try writing the tiniest first move.")
        case .unclear: String(localized: "Not knowing where to start is the hard part. Let me split it for you.")
        case .tired: String(localized: "Your brain is asking for a pause. A short break counts as part of the plan.")
        }
    }
}
