import Foundation

/// A guess next to what actually happened, for the "time blindness" mirror on the complete
/// screen. Never judged: there is no "over time", only "longer than guessed".
struct EstimateComparison: Equatable {
    let estimateMinutes: Int
    let actualMinutes: Int

    /// Nil without an estimate, or when less than a minute of focus was recorded (too little to learn from).
    static func make(estimateMinutes: Int?, focusSeconds: TimeInterval) -> EstimateComparison? {
        guard let estimateMinutes, estimateMinutes > 0, focusSeconds >= 60 else { return nil }
        return EstimateComparison(estimateMinutes: estimateMinutes, actualMinutes: Int((focusSeconds / 60).rounded()))
    }

    var ratio: Double { Double(actualMinutes) / Double(estimateMinutes) }

    enum Verdict: Equatable { case quicker, close, longer }

    var verdict: Verdict {
        if ratio < 0.8 { return .quicker }
        return ratio <= 1.25 ? .close : .longer
    }
}

enum TimeSense {
    /// Finished tasks needed before the app says anything about "usually".
    static let minimumHistory = 3

    /// How much longer (or shorter) tasks usually take than the guess: the median ratio, rounded
    /// to the nearest half. Nil with too little history, or when guesses are about right.
    static func typicalMultiplier(_ history: [EstimateComparison]) -> Double? {
        guard history.count >= minimumHistory else { return nil }
        let ratios = history.map(\.ratio).sorted()
        let middle = ratios.count / 2
        let median = ratios.count.isMultiple(of: 2) ? (ratios[middle - 1] + ratios[middle]) / 2 : ratios[middle]
        guard median < 0.85 || median > 1.15 else { return nil }
        return min(max((median * 2).rounded() / 2, 0.5), 4)
    }
}
