import SwiftData
import SwiftUI

@main
struct GumptionApp: App {
    @State private var store: StoreLoader
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        if CloudKitSchema.isRequested {
            do {
                try CloudKitSchema.initialize()
                print("CK_SCHEMA_OK")
                exit(0)
            } catch {
                print("CK_SCHEMA_FAILED", error)
                exit(1)
            }
        }
        #endif
        // Analytics first: build_type is set right after configure, before the first event.
        Analytics.shared.start()
        // Start listening for transactions at launch, so no renewal or refund is missed.
        _ = PlusStore.shared
        let loader = StoreLoader()
        _store = State(initialValue: loader)
        // Wired here, not in a view: Siri and the Live Activity's Done can launch the app in the
        // background with no UI, and their intents must find the store ready (D1).
        if case .ready(let container) = loader.state { AppServices.wire(container: container) }
    }

    var body: some Scene {
        WindowGroup {
            switch store.state {
            case .ready(let container):
                HomeView()
                    .modelContainer(container)
                    .task {
                        // Tasks removed more than 30 days ago go for good (D7).
                        try? Persistence.purgeExpired(container.mainContext)
                        await PlusStore.shared.load()
                    }
                    .onOpenURL { AppRouter.shared.handle($0) }
                    .onChange(of: scenePhase) { _, phase in
                        if phase == .active { AppServices.becameActive(container: container) }
                    }
            case .failed:
                // Never start with an empty store silently: that would look like data loss.
                StoreRecoveryView(store: store)
            }
        }
    }
}

/// Glue between the store and system services (widgets, intents, reminders).
@MainActor
enum AppServices {
    private static var wiredContainer: ModelContainer?

    static func wire(container: ModelContainer) {
        guard wiredContainer !== container else { return }
        wiredContainer = container
        let context = container.mainContext
        Persistence.didSave = { context in
            if SaveStatus.shared.failed { SaveStatus.shared.failed = false }
            WidgetRefresher.refresh(context)
        }
        Persistence.didFailToSave = { error in
            SaveStatus.shared.failed = true
            Analytics.shared.log("save_failed", ["error": String(describing: type(of: error))])
        }
        IntentActions.completeStep = { id in FocusEngine.completeStep(taskID: id, context: context) }
        IntentActions.addTask = { text in
            guard TaskActions.addTask(text, in: context) != nil else { return false }
            Analytics.shared.log("task_added", ["source": "siri"])
            return true
        }
        IntentActions.open = { AppRouter.shared.handle($0) }
        WidgetRefresher.refresh(context)
    }

    static func becameActive(container: ModelContainer) {
        let context = container.mainContext
        FocusEngine.closeExpiredSessions(context)
        let open = (try? context.fetchCount(HomeQueries.open)) ?? 0
        let dayStart = Calendar.current.startOfDay(for: .now)
        let focusedToday = ((try? context.fetchCount(FetchDescriptor<FocusSession>(
            predicate: #Predicate { $0.startedAt >= dayStart }))) ?? 0) > 0
        Analytics.shared.appBecameActive(openTasks: open)
        ReviewPrompt.appBecameActive()
        Assistant.shared.refreshStatus()
        WidgetRefresher.refresh(context)
        guard !Screenshots.isActive else { return }
        Task { await Reminders.reschedule(focusedToday: focusedToday, hasOpenTasks: open > 0) }
    }
}

/// Whether the last save failed; the home screen shows a calm note until a save works again.
@MainActor
@Observable
final class SaveStatus {
    static let shared = SaveStatus()
    var failed = false
}

/// Opens the store once at launch and lets the recovery screen retry.
@Observable
@MainActor
final class StoreLoader {
    enum State {
        case ready(ModelContainer)
        case failed
    }

    private(set) var state: State
    private let open: () throws -> ModelContainer

    init(open: (() throws -> ModelContainer)? = nil) {
        let opener = open ?? {
            if Screenshots.isActive { return try ScreenshotData.container() }
            return try Persistence.makeContainer()
        }
        self.open = opener
        state = Self.load(opener)
    }

    func retry() {
        state = Self.load(open)
        if case .ready(let container) = state { AppServices.wire(container: container) }
    }

    /// The safety copy taken before the last update, if there is one.
    var safetyCopyDate: Date? {
        guard let folder = try? StoreBackup.backups(storeURL: Persistence.defaultStoreURL).last,
              let seconds = TimeInterval(folder.lastPathComponent) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    /// The person chose to go back to the safety copy. The current files are kept in FailedStores.
    func restoreSafetyCopy() {
        Analytics.shared.log("store_restored_by_user")
        _ = try? StoreBackup.restoreLatest(storeURL: Persistence.defaultStoreURL)
        retry()
    }

    private static func load(_ open: () throws -> ModelContainer) -> State {
        do {
            return .ready(try open())
        } catch {
            // Only the error type goes to the log, never store contents (D12).
            print("Store open failed: \(type(of: error))")
            Analytics.shared.log("store_open_failed", ["error": String(describing: type(of: error))])
            return .failed
        }
    }
}

struct StoreRecoveryView: View {
    let store: StoreLoader

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "externaldrive.badge.checkmark")
                .font(.system(size: 44))
                .foregroundStyle(Palette.accent)
                .frame(width: 96, height: 96)
                .background(Palette.accentSoft, in: Circle())
            Text("Your tasks are safe")
                .font(.system(.title, design: .rounded, weight: .heavy))
                .multilineTextAlignment(.center)
            Text("Gumption couldn't open them just now. Nothing has been deleted. Try again, or restart your iPhone and open Gumption again.")
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            Spacer()
            Button("Try again", action: store.retry)
                .buttonStyle(PrimaryButtonStyle())
            if let date = store.safetyCopyDate {
                Button("Use the safety copy from \(date.formatted(date: .abbreviated, time: .omitted))",
                       action: store.restoreSafetyCopy)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                Text("Anything newer is kept aside on this iPhone, not deleted.")
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
    }
}
