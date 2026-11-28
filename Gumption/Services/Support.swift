import UIKit

/// Feedback by email with technical details attached (no task text, no personal data).
enum Support {
    /// Support address shown in the app, the App Store page and the privacy policy.
    /// TODO(owner): replace with the real support address before release.
    static let email = "support@gumption.app"
    static let privacyURL = URL(string: "https://gumption.app/privacy")!
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// TODO(owner): set after the app gets its App Store id.
    static let appStoreID = ""

    enum Kind: String, CaseIterable, Identifiable {
        case idea, problem, love
        var id: String { rawValue }
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    static var deviceModel: String {
        if let sim = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return sim }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self) }
    }

    @MainActor
    static var deviceInfo: String {
        [
            "Gumption \(appVersion)",
            "\(deviceModel), iOS \(UIDevice.current.systemVersion)",
            "Language: \(AppLanguage.current.code)",
            "Apple Intelligence: \(Assistant.shared.status.analyticsValue)",
            "Plus: \(PlusStore.shared.isPlus ? "yes" : "no")",
        ].joined(separator: "\n")
    }

    static func subject(_ kind: Kind) -> String {
        switch kind {
        case .idea: String(localized: "Gumption: an idea")
        case .problem: String(localized: "Gumption: something's not working")
        case .love: String(localized: "Gumption: something I love")
        }
    }

    @MainActor
    static func mailURL(_ kind: Kind, message: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = email
        parts.queryItems = [
            URLQueryItem(name: "subject", value: subject(kind)),
            URLQueryItem(name: "body", value: message + "\n\n\n---\n" + deviceInfo),
        ]
        return parts.url
    }

    static var writeReviewURL: URL? {
        appStoreID.isEmpty ? nil : URL(string: "https://apps.apple.com/app/id\(appStoreID)?action=write-review")
    }
}

/// Screenshot mode for App Store images: launched with `-Screenshots <scene>`, uses an
/// in-memory store filled with sample data in the current language, never sends analytics.
enum Screenshots {
    static var isActive: Bool { ProcessInfo.processInfo.arguments.contains("-Screenshots") }

    static var scene: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-Screenshots"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}
