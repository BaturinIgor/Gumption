import Foundation

/// Why a step feels stuck. Optional: the sheet works without picking one. Raw values go to
/// analytics (never any task text), so keep them stable.
enum StuckReason: String, CaseIterable, Sendable {
    case boring
    case scary
    case unclear
    case tired

    /// Which of the sheet's options fits the reason best. The person can still pick any.
    enum Suggestion: Equatable, Sendable {
        /// "Split this step for me": the app does the thinking.
        case split
        /// "Write a smaller step": the tiniest first move.
        case smallerStep
        case breakTime
    }

    var suggestion: Suggestion {
        switch self {
        case .boring, .unclear: .split
        case .scary: .smallerStep
        case .tired: .breakTime
        }
    }
}
