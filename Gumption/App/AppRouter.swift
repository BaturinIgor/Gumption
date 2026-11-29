import Foundation
import Observation

/// Routes from outside the app (widgets, Live Activity, controls, notifications, Siri)
/// into the right screen. URL scheme: gumption://focus?task=<uuid>, gumption://add, gumption://pick.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    enum Route: Equatable {
        case focus(UUID?, stuck: Bool)
        case add(voice: Bool)
        case pick
        case detail(UUID)
        case week
        case settings
        case paywall
    }

    var pending: Route?

    func handle(_ url: URL) {
        guard url.scheme == "gumption" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        switch url.host {
        case "focus":
            pending = .focus(items.first { $0.name == "task" }?.value.flatMap(UUID.init(uuidString:)),
                             stuck: items.contains { $0.name == "stuck" })
        case "add":
            pending = .add(voice: items.contains { $0.name == "voice" })
        case "pick":
            pending = .pick
        case "week":
            pending = .week
        default:
            return
        }
        Analytics.shared.log("deep_link", ["route": url.host ?? ""])
    }
}
