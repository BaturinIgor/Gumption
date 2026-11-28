import Foundation

/// One step of a breakdown, before it is saved as a `TaskStep`.
struct PlannedStep: Equatable, Sendable {
    var text: String
    var minutes: Int
}

/// "Smaller / fewer" toggle (requirement 3).
enum BreakdownSize: String, CaseIterable, Sendable {
    /// More, tinier steps: for low-energy moments.
    case smaller
    /// Fewer, bigger steps.
    case fewer

    var stepRange: ClosedRange<Int> { self == .smaller ? 5...7 : 3...4 }
}

/// Where a breakdown came from. Analytics records only this, never the text (D12).
enum BreakdownSource: String, Sendable {
    case appleIntelligence = "apple_intelligence"
    case template
}

struct Breakdown: Equatable, Sendable {
    var steps: [PlannedStep]
    var source: BreakdownSource
}

/// Rules every breakdown must satisfy, whatever produced it: 3–7 steps, short text,
/// the first step at most 2 minutes so starting is easy (requirement 3).
enum BreakdownRules {
    static let minSteps = 3
    static let maxSteps = 7
    static let maxFirstStepMinutes = 2
    static let maxStepMinutes = 25
    static let maxTextLength = 80

    /// Cleans model output; returns nil if too little is usable, so the caller falls back.
    static func normalize(_ raw: [PlannedStep], taskTitle: String) -> [PlannedStep]? {
        var seen = Set<String>()
        var steps: [PlannedStep] = []
        for step in raw {
            var text = step.text.trimmingCharacters(in: .whitespacesAndNewlines)
            // Models like to number steps; the app numbers them itself.
            text = text.replacingOccurrences(of: #"^\s*(\d+[\.\)]|[-•*])\s*"#, with: "", options: .regularExpression)
            text = text.trimmingCharacters(in: CharacterSet(charactersIn: " .")).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            if text.count > maxTextLength { text = String(text.prefix(maxTextLength - 1)) + "…" }
            let key = text.lowercased()
            guard !seen.contains(key), key != taskTitle.lowercased() else { continue }
            seen.insert(key)
            steps.append(PlannedStep(text: text, minutes: min(max(step.minutes, 1), maxStepMinutes)))
        }
        guard steps.count >= minSteps else { return nil }
        steps = Array(steps.prefix(maxSteps))
        steps[0].minutes = min(steps[0].minutes, maxFirstStepMinutes)
        return steps
    }
}

/// Anything that can break a task into steps.
protocol BreakdownProvider: Sendable {
    func breakdown(_ title: String, size: BreakdownSize, language: AppLanguage) async throws -> Breakdown
}

/// The app's current UI language, used to make the model answer in it (requirement 20).
struct AppLanguage: Equatable, Sendable {
    /// BCP-47 code such as "en", "pt-BR", "zh-Hans".
    let code: String

    static var current: AppLanguage {
        AppLanguage(code: Bundle.main.preferredLocalizations.first ?? "en")
    }

    var locale: Locale { Locale(identifier: code) }

    /// English name of the language for the model's instructions, e.g. "Russian".
    var englishName: String {
        Locale(identifier: "en").localizedString(forIdentifier: code) ?? "English"
    }
}
