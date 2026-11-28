import SwiftData
import SwiftUI

@main
struct GumptionApp: App {
    @State private var store = StoreLoader()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Analytics first: build_type is set right after configure, before the first event.
        Analytics.shared.start()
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
                        AppServices.wire(container: container)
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
    static func wire(container: ModelContainer) {
        let context = container.mainContext
        Persistence.didSave = { WidgetRefresher.refresh($0) }
        IntentActions.completeStep = { id in FocusEngine.completeStep(taskID: id, context: context) }
        IntentActions.addTask = { text in
            if TaskActions.addTask(text, in: context) != nil { Analytics.shared.log("task_added", ["source": "siri"]) }
        }
        IntentActions.open = { AppRouter.shared.handle($0) }
        WidgetRefresher.refresh(context)
    }

    static func becameActive(container: ModelContainer) {
        let context = container.mainContext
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
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
    }
}
