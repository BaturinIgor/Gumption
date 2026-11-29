import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Whether Apple's on-device model can be used right now. On-device only: task text
/// never leaves the iPhone (D12), and there is no cost per request.
enum AIStatus: Equatable, Sendable {
    case available
    /// iPhone too old or iOS too old for Apple Intelligence.
    case deviceNotEligible
    /// The iPhone could, but Apple Intelligence is off in Settings.
    case notEnabled
    /// Still downloading the model.
    case notReady
    /// The app's language isn't supported by the model yet.
    case languageUnsupported

    /// Plus only lifts the AI limit, so it is offered only where AI works or can be switched on.
    /// On an unsupported iPhone or language there would be nothing to sell.
    var canSellPlus: Bool {
        switch self {
        case .available, .notEnabled, .notReady: true
        case .deviceNotEligible, .languageUnsupported: false
        }
    }

    var analyticsValue: String {
        switch self {
        case .available: "available"
        case .deviceNotEligible: "device"
        case .notEnabled: "off"
        case .notReady: "downloading"
        case .languageUnsupported: "language"
        }
    }
}

enum AppleIntelligence {
    static func status(language: AppLanguage = .current) -> AIStatus {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            let model = SystemLanguageModel.default
            // Checked first: switching Apple Intelligence on would not help in an unsupported language.
            if case .unavailable(.deviceNotEligible) = model.availability { return .deviceNotEligible }
            guard model.supportsLocale(language.locale) else { return .languageUnsupported }
            switch model.availability {
            case .available:
                return model.supportsLocale(language.locale) ? .available : .languageUnsupported
            case .unavailable(.deviceNotEligible): return .deviceNotEligible
            case .unavailable(.appleIntelligenceNotEnabled): return .notEnabled
            case .unavailable(.modelNotReady): return .notReady
            case .unavailable: return .deviceNotEligible
            }
        }
        #endif
        return .deviceNotEligible
    }
}

#if canImport(FoundationModels)
@available(iOS 26, *)
@Generable
struct GeneratedBreakdown {
    @Guide(description: "Steps in order. The first one is tiny and physical, takes 1-2 minutes, and gets the person moving.")
    var steps: [GeneratedStep]
}

@available(iOS 26, *)
@Generable
struct GeneratedStep {
    @Guide(description: "One concrete action starting with a verb, under 8 words. No numbering.")
    var text: String
    @Guide(description: "Realistic minutes for this step", .range(1...25))
    var minutes: Int
}

/// Breakdown with Apple's on-device model.
@available(iOS 26, *)
struct AppleBreakdown: BreakdownProvider {
    func breakdown(_ title: String, size: BreakdownSize, language: AppLanguage) async throws -> Breakdown {
        let range = size.stepRange
        let session = LanguageModelSession(instructions: """
            You help people with ADHD start tasks they are avoiding. Break the task into \
            \(range.lowerBound) to \(range.upperBound) tiny, concrete, physical steps. \
            The first step must take one or two minutes and be almost too easy. \
            Be warm and plain. No judgement, no deadlines, no words like "should" or "overdue". \
            Write every step in \(language.englishName).
            """)
        let response = try await session.respond(
            to: "Task: \(title)",
            generating: GeneratedBreakdown.self,
            options: GenerationOptions(temperature: 0.4)
        )
        let raw = response.content.steps.map { PlannedStep(text: $0.text, minutes: $0.minutes) }
        guard let steps = BreakdownRules.normalize(raw, taskTitle: title) else { throw BreakdownError.unusable }
        return Breakdown(steps: steps, source: .appleIntelligence)
    }
}

/// One short, warm line from the buddy with the task in mind.
@available(iOS 26, *)
enum AppleBuddy {
    static func line(for moment: BuddyMoment, task: String, step: String, language: AppLanguage) async throws -> String {
        let session = LanguageModelSession(instructions: """
            You are a calm, kind body-double buddy sitting next to someone with ADHD while they work. \
            Reply with one short sentence, at most 14 words, in \(language.englishName). \
            No questions about why. No pressure, no guilt, no exclamation marks overload, no emoji.
            """)
        let prompt: String
        switch moment {
        case .greeting: prompt = "They are about to start this step: \(step). Say something that makes starting feel easy."
        case .checkIn: prompt = "They are halfway through the step: \(step). Give a gentle check-in."
        case .wrapUp: prompt = "Their timer for the step \(step) just ended. Ask kindly how it went."
        case .stepDone: prompt = "They just finished the step: \(step), part of the task \(task). Praise them briefly and sincerely."
        }
        let response = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.8))
        let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”")))
        guard !text.isEmpty, text.count <= 140 else { throw BreakdownError.unusable }
        return text
    }
}
#endif

enum BreakdownError: Error {
    case unusable
    case timedOut
}

/// Runs work with a time limit, so a slow model never blocks the person (requirement 3: under 2 s feel).
func withTimeout<T: Sendable>(seconds: Double, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await work() }
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw BreakdownError.timedOut
        }
        defer { group.cancelAll() }
        guard let first = try await group.next() else { throw BreakdownError.timedOut }
        return first
    }
}
