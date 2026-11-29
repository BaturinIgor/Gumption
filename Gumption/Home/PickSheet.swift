import SwiftData
import SwiftUI

/// "Pick for me" (requirement 2): choose energy, get one task, up to 3 re-rolls, Start.
struct PickSheet: View {
    let tasks: [TaskItem]
    let onStart: (TaskItem) -> Void

    @AppStorage("pick.lastEnergy") private var energyRaw = Energy.some.rawValue
    @State private var picked: TaskItem?
    @State private var shown: Set<UUID> = []
    @State private var rerolls = 0

    private var energy: Energy { Energy(rawValue: energyRaw) ?? .some }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ScrollView {
            VStack(alignment: .leading, spacing: 18) {
            Text("How's your energy right now?")
                .font(.system(.title2, design: .rounded, weight: .heavy))
                .fixedSize(horizontal: false, vertical: true)

            AdaptiveButtons {
                ForEach(Energy.allCases) { level in
                    Button {
                        energyRaw = level.rawValue
                        shown = []
                        rerolls = 0
                        pick()
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: level.symbol).font(.title2)
                            Text(level.label).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                            .frame(maxWidth: .infinity, minHeight: 78)
                            .background(level == energy ? Palette.accent : Palette.surfaceMuted,
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .foregroundStyle(level == energy ? Palette.onAccent : Palette.ink)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(level == energy ? .isSelected : [])
                }
            }

            if let picked {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(text: "Let's do")
                    Text(picked.title)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let minutes = picked.nextStep?.minutes ?? picked.estimateMinutes {
                        Text("~\(minutes) min").font(.footnote.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Palette.accentSoft, in: Capsule()).foregroundStyle(Palette.accentInk)
                    }
                    if let next = picked.nextStep {
                        Text("First: \(next.text)").foregroundStyle(Palette.muted)
                    } else {
                        Text("We'll start with the tiniest first step.").foregroundStyle(Palette.muted)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .id(picked.id)
                .transition(.push(from: .trailing))
            }

            }
            }
            .scrollBounceBehavior(.basedOnSize)

            AdaptiveButtons {
                if rerolls < TaskPicker.maxRerolls && tasks.count > 1 {
                    Button {
                        rerolls += 1
                        Analytics.shared.log("pick_reroll", ["count": rerolls])
                        pick()
                    } label: {
                        Text("Another one") + Text(verbatim: " (\(TaskPicker.maxRerolls - rerolls))")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Palette.accentSoft, foreground: Palette.accentInk))
                }
                Button {
                    guard let picked else { return }
                    Analytics.shared.log("start_tapped", ["from": "pick", "energy": energy.analyticsValue, "rerolls": rerolls])
                    onStart(picked)
                } label: {
                    Label("Start", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(picked == nil)
            }
        }
        .padding(20)
        .background(Palette.background.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .animation(.snappy, value: picked?.id)
        .onAppear { if picked == nil { pick() } }
    }

    private func pick() {
        let candidates = tasks.map {
            TaskPicker.Candidate(id: $0.id, energy: $0.energy, nextStepMinutes: $0.nextStep?.minutes, createdAt: $0.createdAt)
        }
        guard let id = TaskPicker.pick(from: candidates, energy: energy, excluding: shown) else { return }
        shown.insert(id)
        picked = tasks.first { $0.id == id }
    }
}

/// Tasks set aside, by hand or on a welcome back. Nothing here is lost or counted against you.
struct LaterView: View {
    @Environment(\.modelContext) private var context
    @Query(Self.descriptor) private var parked: [TaskItem]

    private static var descriptor: FetchDescriptor<TaskItem> {
        let predicate = #Predicate<TaskItem> { (task: TaskItem) -> Bool in
            task.deletedAt == nil && task.completedAt == nil && task.parkedAt != nil
        }
        return FetchDescriptor(predicate: predicate, sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
    }

    var body: some View {
        List {
            Section {
                ForEach(parked) { task in
                    HStack {
                        Text(task.title)
                        Spacer()
                        Button("Bring back") {
                            TaskActions.unpark(task, in: context)
                            Analytics.shared.log("task_unparked")
                        }
                        .font(.callout.weight(.semibold))
                        .buttonStyle(.borderless)
                    }
                    .swipeActions {
                        Button("Remove", systemImage: "archivebox") { TaskActions.softDelete(task, in: context) }
                            .tint(Palette.muted)
                    }
                }
            } footer: {
                Text("Things you set aside. They wait here quietly, as long as you like.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Later")
        .analyticsScreen("later")
    }
}

/// After 7+ days away (requirement 16): warm, no counting, one small thing.
struct WelcomeBackView: View {
    let tasks: [TaskItem]
    var parked: [TaskItem] = []
    var onBringBack: () -> Void = {}
    let onStart: (TaskItem) -> Void
    @State private var broughtBack = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(AppSettings.sessionMinutesKey) private var sessionMinutes = AppSettings.defaultSessionMinutes

    private var offered: TaskItem? {
        tasks.min { ($0.energy, $0.nextStep?.minutes ?? 99) < ($1.energy, $1.nextStep?.minutes ?? 99) }
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "sun.max.fill")
                .font(.system(size: 44))
                .foregroundStyle(Palette.praise)
                .frame(width: 96, height: 96)
                .background(Palette.praiseSoft, in: Circle())
            Text("Hey, good to see you.")
                .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                .multilineTextAlignment(.center)
            Text("Life happens. Nothing's lost: older tasks are waiting in Later, so your list feels light again.")
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            if !parked.isEmpty && !broughtBack {
                HStack(spacing: 8) {
                    Text("I moved \(parked.count) older tasks to Later.")
                        .font(.footnote).foregroundStyle(Palette.muted)
                    Button("Bring them back") {
                        onBringBack()
                        broughtBack = true
                    }
                    .font(.footnote.weight(.semibold))
                }
            }
            if let offered {
                VStack(spacing: 6) {
                    SectionLabel(text: "How about just 5 minutes of")
                    Text(offered.title).font(.system(.title3, design: .rounded, weight: .bold)).multilineTextAlignment(.center)
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            Spacer()
            if let offered {
                Button {
                    Analytics.shared.log("welcome_back_started")
                    onStart(offered)
                } label: { Label("Start 5 minutes", systemImage: "play.fill") }
                    .buttonStyle(PrimaryButtonStyle())
            }
            Button("Just look around") { dismiss() }
                .font(.callout.weight(.semibold))
        }
        .padding(24)
        .background(Palette.background.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .analyticsScreen("welcome_back")
    }
}
