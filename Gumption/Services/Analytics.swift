import Foundation
import StoreKit
import SwiftUI
#if canImport(FirebaseAnalytics)
import FirebaseAnalytics
import FirebaseCore
#endif

/// Anonymous product analytics through Google Analytics for Firebase (same scheme as the other apps).
///
/// - Never contains task or step text, only counts, ids of app screens and enum values (D12).
/// - User property `build_type` (debug / testflight / appstore), set right after `FirebaseApp.configure()`
///   and before the first event. DevDash keeps only `appstore`.
/// - Only App Store builds send anything: no GoogleService-Info.plist, Debug, the simulator,
///   TestFlight and screenshot mode send nothing. `-AnalyticsDebug` forces sending while debugging.
/// - Opt-out switch in Settings. No IDFA (FirebaseAnalyticsCore), IDFV and ad signals off in Info.plist.
@MainActor
final class Analytics {
    static let shared = Analytics()
    static let optOutKey = "analyticsOptOut"

    private let defaults = UserDefaults.standard
    private(set) var configured = false
    private var screenStack: [String] = []
    /// Events logged in this process, newest last. Used by tests and the debug log.
    private(set) var recent: [(name: String, params: [String: Any])] = []

    private enum Key {
        static let installSent = "analytics.installSent"
        static let firstSeen = "analytics.firstSeen"
        static let activeDay = "analytics.activeDay"
        static let onboarding = "analytics.onboarding"
        static let onboardingStep = "analytics.onboardingStep"
    }

    private init() {}

    static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    /// Synchronous TestFlight check, so the decision is made before `configure()`.
    static var isTestFlight: Bool {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    }

    static func sendsFrom(isDebug: Bool, isSimulator: Bool, isTestFlight: Bool, forced: Bool) -> Bool {
        forced || (!isDebug && !isSimulator && !isTestFlight)
    }

    static var isAvailable: Bool {
        guard !Screenshots.isActive,
              Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else { return false }
        return sendsFrom(isDebug: isDebugBuild, isSimulator: isSimulator, isTestFlight: isTestFlight,
                         forced: ProcessInfo.processInfo.arguments.contains("-AnalyticsDebug"))
    }

    enum BuildType: String {
        case debug, testflight, appstore

        static func make(isDebug: Bool, isSimulator: Bool, isSandbox: Bool) -> BuildType {
            if isDebug || isSimulator { return .debug }
            return isSandbox ? .testflight : .appstore
        }
    }

    /// TestFlight or an install from Xcode.
    private static func isSandbox() async -> Bool {
        guard let result = try? await AppTransaction.shared else { return isTestFlight }
        switch result {
        case .verified(let t), .unverified(let t, _): return t.environment != .production
        }
    }

    static func isUserEnabled(_ defaults: UserDefaults) -> Bool {
        !(defaults.bool(forKey: optOutKey))
    }

    var isUserEnabled: Bool { Self.isUserEnabled(defaults) }
    var isActive: Bool { configured && isUserEnabled }

    func start() {
        if defaults.object(forKey: Key.firstSeen) == nil { defaults.set(Date(), forKey: Key.firstSeen) }
        #if canImport(FirebaseAnalytics)
        guard Self.isAvailable, !configured,
              let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
              // A broken plist would crash in configure(); without it there's simply no analytics.
              let options = FirebaseOptions(contentsOfFile: path) else { return }
        FirebaseApp.configure(options: options)
        configured = true
        let enabled = isUserEnabled
        FirebaseAnalytics.Analytics.setAnalyticsCollectionEnabled(enabled)
        // build_type first, before any event (global rule for all apps).
        let type = BuildType.make(isDebug: Self.isDebugBuild, isSimulator: Self.isSimulator, isSandbox: Self.isTestFlight)
        FirebaseAnalytics.Analytics.setUserProperty(type.rawValue, forName: "build_type")
        if enabled { setUserProperties() }
        Task {
            // Refine with AppTransaction (also catches installs from Xcode).
            let refined = BuildType.make(isDebug: Self.isDebugBuild, isSimulator: Self.isSimulator,
                                         isSandbox: await Self.isSandbox())
            FirebaseAnalytics.Analytics.setUserProperty(refined.rawValue, forName: "build_type")
        }
        #endif
    }

    private func setUserProperties() {
        #if canImport(FirebaseAnalytics)
        if let first = defaults.object(forKey: Key.firstSeen) as? Date {
            FirebaseAnalytics.Analytics.setUserProperty(Self.weekKey(first), forName: "first_seen_week")
        }
        FirebaseAnalytics.Analytics.setUserProperty(AppLanguage.current.code, forName: "app_language")
        FirebaseAnalytics.Analytics.setUserProperty(AppleIntelligence.status().analyticsValue, forName: "ai_status")
        #endif
    }

    func setPlan(_ plan: String) {
        #if canImport(FirebaseAnalytics)
        guard isActive else { return }
        FirebaseAnalytics.Analytics.setUserProperty(plan, forName: "plan")
        #endif
    }

    func setEnabled(_ enabled: Bool) {
        defaults.set(!enabled, forKey: Self.optOutKey)
        #if canImport(FirebaseAnalytics)
        guard configured else { return }
        FirebaseAnalytics.Analytics.setAnalyticsCollectionEnabled(enabled)
        if enabled { setUserProperties() } else { FirebaseAnalytics.Analytics.resetAnalyticsData() }
        #endif
    }

    /// App came to the foreground: install once, an active day once a day.
    func appBecameActive(openTasks: Int) {
        if !defaults.bool(forKey: Key.installSent) {
            defaults.set(true, forKey: Key.installSent)
            log("app_installed")
        }
        let today = DailyQuota.dayKey(.now)
        guard defaults.string(forKey: Key.activeDay) != today else { return }
        defaults.set(today, forKey: Key.activeDay)
        var params: [String: Any] = ["open_tasks": openTasks]
        if let first = defaults.object(forKey: Key.firstSeen) as? Date {
            params["days_since_first_seen"] = max(0, Calendar.current.dateComponents([.day], from: first, to: .now).day ?? 0)
        }
        log("active_day", params)
    }

    // MARK: Screens

    func screenAppeared(_ screen: String) {
        screenStack.removeAll { $0 == screen }
        screenStack.append(screen)
        logScreen(screen)
    }

    func screenDisappeared(_ screen: String) {
        let wasTop = screenStack.last == screen
        screenStack.removeAll { $0 == screen }
        if wasTop, let top = screenStack.last { logScreen(top) }
    }

    private func logScreen(_ screen: String) {
        #if canImport(FirebaseAnalytics)
        guard isActive else { return }
        FirebaseAnalytics.Analytics.logEvent(AnalyticsEventScreenView, parameters: [
            AnalyticsParameterScreenName: screen, AnalyticsParameterScreenClass: screen,
        ])
        #endif
    }

    // MARK: Onboarding

    /// There is no separate onboarding: the first session is the onboarding (requirements 1 and 13).
    /// Steps in order; each is logged once, only on a fresh install.
    enum OnboardingStep: Int {
        case welcome = 1, firstTask, firstFocus

        var name: String {
            switch self {
            case .welcome: "welcome"
            case .firstTask: "first_task"
            case .firstFocus: "first_focus"
            }
        }
    }

    private enum OnboardingState: String { case active, done }

    private var onboardingState: OnboardingState? {
        get { defaults.string(forKey: Key.onboarding).flatMap(OnboardingState.init) }
        set { defaults.set(newValue?.rawValue, forKey: Key.onboarding) }
    }

    /// Home appeared. Starts onboarding on a fresh install (nothing captured yet); people who
    /// already have tasks are treated as onboarded and never get these events.
    func onboardingHomeAppeared(isEmpty: Bool) {
        guard onboardingState == nil, !Screenshots.isActive else { return }
        guard isEmpty else { onboardingState = .done; return }
        onboardingState = .active
        onboardingStep(.welcome)
    }

    func onboardingStep(_ step: OnboardingStep) {
        guard onboardingState == .active, defaults.integer(forKey: Key.onboardingStep) < step.rawValue else { return }
        defaults.set(step.rawValue, forKey: Key.onboardingStep)
        log("onboarding_step", ["step": step.rawValue, "step_name": step.name])
    }

    /// The first step of the first task is done.
    func onboardingCompleted() {
        guard onboardingState == .active else { return }
        onboardingState = .done
        log("onboarding_completed", ["last_step": defaults.integer(forKey: Key.onboardingStep)])
    }

    /// The first focus screen was left without doing a step (and without a session still running).
    func onboardingSkipped() {
        guard onboardingState == .active else { return }
        onboardingState = .done
        log("onboarding_skipped", ["last_step": defaults.integer(forKey: Key.onboardingStep)])
    }

    // MARK: Purchases

    func purchase(_ product: Product) {
        log("purchase", [
            "value": NSDecimalNumber(decimal: product.price).doubleValue,
            "currency": product.priceFormatStyle.currencyCode,
            "item_id": product.id,
        ])
    }

    // MARK: Sending

    func log(_ name: String, _ payload: [String: Any] = [:]) {
        recent.append((name, payload))
        if recent.count > 200 { recent.removeFirst(recent.count - 200) }
        #if DEBUG
        print("[analytics]", name, payload)
        #endif
        #if canImport(FirebaseAnalytics)
        guard isActive else { return }
        var payload = payload
        if let screen = screenStack.last { payload["screen"] = screen }
        FirebaseAnalytics.Analytics.logEvent(Self.firebaseName(name), parameters: Self.firebaseParameters(payload))
        #endif
    }

    /// "taskAdded" and "task.added" become "task_added": letters, digits and _, up to 40 characters.
    static func firebaseName(_ name: String) -> String {
        var result = ""
        var previous: Character = "_"
        for char in name {
            defer { previous = char }
            if char == "." || char == "-" || char == " " {
                if !result.hasSuffix("_") { result.append("_") }
            } else if char.isUppercase {
                if !result.isEmpty && !result.hasSuffix("_") && (previous.isLowercase || previous.isNumber) { result.append("_") }
                result.append(contentsOf: char.lowercased())
            } else if char.isLetter || char.isNumber || char == "_" {
                result.append(char)
            }
        }
        while let first = result.first, !first.isLetter { result.removeFirst() }
        return String(result.prefix(40))
    }

    /// At most 25 parameters, strings up to 100 characters, flags as 0/1, nothing else.
    static func firebaseParameters(_ payload: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for (key, value) in payload.sorted(by: { $0.key < $1.key }).prefix(25) {
            let name = firebaseName(key)
            switch value {
            case let flag as Bool: result[name] = flag ? 1 : 0
            case let number as Int: result[name] = number
            case let number as Double: result[name] = number
            case let text as String: result[name] = String(text.prefix(100))
            default: continue
            }
        }
        return result
    }

    static func weekKey(_ date: Date) -> String {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(format: "%04d-W%02d", parts.yearForWeekOfYear ?? 0, parts.weekOfYear ?? 0)
    }
}

extension View {
    /// Marks a screen as shown (screen_view).
    func analyticsScreen(_ screen: String) -> some View {
        onAppear { Analytics.shared.screenAppeared(screen) }
            .onDisappear { Analytics.shared.screenDisappeared(screen) }
    }
}
