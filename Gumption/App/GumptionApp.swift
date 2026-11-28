import SwiftData
import SwiftUI

@main
struct GumptionApp: App {
    @State private var store = StoreLoader()

    var body: some Scene {
        WindowGroup {
            switch store.state {
            case .ready(let container):
                HomeView()
                    .modelContainer(container)
                    .task {
                        // Tasks removed more than 30 days ago go for good (D7).
                        try? Persistence.purgeExpired(container.mainContext)
                    }
            case .failed:
                // Never start with an empty store silently: that would look like data loss.
                StoreRecoveryView(store: store)
            }
        }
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

    init(open: @escaping () throws -> ModelContainer = { try Persistence.makeContainer() }) {
        self.open = open
        state = Self.load(open)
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
