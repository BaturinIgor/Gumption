import SwiftData
import SwiftUI

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Query(HomeQueries.open) private var tasks: [TaskItem]
    @Query(HomeQueries.parked) private var parked: [TaskItem]

    @State private var draft = ""
    @State private var focusTask: TaskItem?
    @State private var focusMinutes: Int?
    @State private var focusStuck = false
    @State private var path: [HomeDestination] = []
    /// Started from the task's own page, not from the list.
    @State private var focusFromDetail = false
    @State private var breakdownTask: TaskItem?
    /// The task shown on the right of a wide screen until another one is opened. Held, so that editing
    /// its energy doesn't swap it for another task mid-edit.
    @State private var suggested: TaskItem?
    /// Half-typed steps by task. Kept here because the task page is rebuilt when the phone folds.
    @State private var stepDrafts: [UUID: String] = [:]
    @State private var lastRemoved: (task: TaskItem, parked: Bool)?
    @State private var showPick = false
    @State private var paywall: PaywallTrigger?
    @State private var voice = VoiceCapture()
    @State private var showWelcomeBack = false
    @State private var welcomeParked: [TaskItem] = []
    @FocusState private var captureFocused: Bool
    @State private var store = PlusStore.shared
    @State private var router = AppRouter.shared

    var body: some View {
        FoldSplit(path: $path) { wide in
            home(wide: wide)
        } detail: { destination in
            page(destination)
        } fallback: {
            if let task = suggestion {
                page(.detail(task))
                    .id(task.id)
                    .onAppear { suggested = task }
            } else {
                BuddyPair()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.background.ignoresSafeArea())
                    .accessibilityHidden(true)
            }
        }
        .fullScreenCover(item: $focusTask) { task in
            FocusView(task: task, minutes: focusMinutes, openStuck: focusStuck)
        }
        .onChange(of: focusTask == nil) { _, closed in
            guard closed else { return }
            focusMinutes = nil
            focusStuck = false
            suggested = nil
            // On a wide screen the list is in view: a finished task leaves both sides.
            if sizeClass == .regular { path.removeAll { if case .detail(let task) = $0 { task.completedAt != nil } else { false } } }
            guard !focusFromDetail else { focusFromDetail = false; return }
            if UserDefaults.standard.bool(forKey: ReviewPrompt.plusIntroPendingKey) {
                UserDefaults.standard.set(false, forKey: ReviewPrompt.plusIntroPendingKey)
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    paywall = .intro
                }
            }
        }
        .sheet(isPresented: $showPick) {
            PickSheet(tasks: tasks) { task in
                showPick = false
                focusTask = task
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $paywall) { PaywallView(trigger: $0) }
        .sheet(isPresented: $showWelcomeBack) {
            WelcomeBackView(tasks: tasks, parked: welcomeParked, onBringBack: {
                for task in welcomeParked { TaskActions.unpark(task, in: context) }
                Analytics.shared.log("welcome_back_unparked", ["count": welcomeParked.count])
                welcomeParked = []
            }) { task in
                showWelcomeBack = false
                focusMinutes = WelcomeBack.offeredMinutes
                focusTask = task
            }
            .presentationDetents([.large])
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { checkWelcomeBack() }
            if phase == .background { UserDefaults.standard.set(Date(), forKey: WelcomeBack.lastActiveKey) }
        }
        .onChange(of: router.pending) { _, _ in handleRoute() }
        .task { if Screenshots.isActive { await ScreenshotData.route(context) } }
        .sheet(item: $breakdownTask) { task in
            BreakdownSheet(title: task.title) { steps in
                TaskActions.addSteps(steps, to: task, in: context)
            }
            .presentationDetents([.large])
        }
        .tint(Palette.accent)
    }

    private func home(wide: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if SaveStatus.shared.failed {
                    Label("Couldn't save just now. Gumption keeps trying, nothing is lost.", systemImage: "arrow.clockwise.icloud")
                        .font(.footnote)
                        .foregroundStyle(Palette.praiseInk)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.praiseSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if TrialReminder.showBanner(isTrial: store.activeIsTrial && store.willRenew, endsAt: store.activeExpiration) {
                    TrialBanner(endsAt: store.activeExpiration ?? .now)
                }

                Text(verbatim: "gumption")
                    .font(.system(.headline, design: .rounded, weight: .heavy))
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
                    .padding(.bottom, -10)

                Text(tasks.isEmpty ? "What's one thing you've been putting off?" : "What's one thing?")
                    .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                    .fixedSize(horizontal: false, vertical: true)

                if tasks.isEmpty && !wide { BuddyPair().scaleEffect(0.85, anchor: .bottomLeading).frame(height: 124, alignment: .bottomLeading) }

                captureField

                if typeSize.isAccessibilitySize && !tasks.isEmpty { bottomBar.padding(.horizontal, -20) }

                if tasks.isEmpty {
                    starterIdeas
                } else {
                    taskList(wide: wide)
                }

                if !parked.isEmpty {
                    OpenLink(value: HomeDestination.later, open: openOnRight(wide)) {
                        HStack {
                            Label("Later", systemImage: "tray")
                            Spacer()
                            Text("\(parked.count)").foregroundStyle(Palette.muted)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted)
                        }
                        .padding(16)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .padding(.bottom, 100)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { if !tasks.isEmpty && !typeSize.isAccessibilitySize { bottomBar } }
        .background(Palette.background.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                OpenLink(value: HomeDestination.week, open: openOnRight(wide)) { Image(systemName: "chart.bar.xaxis") }
                    .accessibilityLabel("Your week")
                OpenLink(value: HomeDestination.settings, open: openOnRight(wide)) { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: lastRemoved?.task.id)
        .animation(reduceMotion ? nil : .snappy, value: tasks.count)
        .onAppear(perform: checkWelcomeBack)
        .onAppear {
            let hasSessions = ((try? context.fetchCount(FetchDescriptor<FocusSession>())) ?? 0) > 0
            Analytics.shared.onboardingHomeAppeared(isEmpty: tasks.isEmpty && parked.isEmpty && !hasSessions)
        }
        .onAppear(perform: handleRoute)
        .analyticsScreen("home")
    }

    @ViewBuilder private func page(_ destination: HomeDestination) -> some View {
        switch destination {
        case .detail(let task):
            TaskDetailView(task: task,
                           newStep: Binding(get: { stepDrafts[task.id] ?? "" }, set: { stepDrafts[task.id] = $0 }),
                           onStart: {
                               focusFromDetail = true
                               focusTask = task
                           },
                           onBreakDown: { breakdownTask = task },
                           onRemoved: { closePage(of: task) })
        case .week: WeekView()
        case .settings: SettingsView()
        case .later: LaterView()
        }
    }

    // MARK: Wide screen

    private var suggestion: TaskItem? {
        if let suggested, tasks.contains(where: { $0.id == suggested.id }) { return suggested }
        return hero
    }

    private func openOnRight(_ wide: Bool) -> ((HomeDestination) -> Void)? {
        wide ? { path = [$0] } : nil
    }

    /// Whether the task is the one on the right, so its row can show it.
    private func isShown(_ task: TaskItem, wide: Bool) -> Bool {
        guard wide else { return false }
        return path.isEmpty ? suggestion?.id == task.id : path.last == .detail(task)
    }

    private func closePage(of task: TaskItem) {
        path.removeAll { $0 == .detail(task) }
    }

    // MARK: Capture

    private var captureField: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                TextField(voice.isListening ? String(localized: "Listening…") : String(localized: "Type or say it…"),
                          text: voice.isListening ? .constant(voice.transcript) : $draft, axis: .vertical)
                    .lineLimit(1...3)
                    .submitLabel(.done)
                    .focused($captureFocused)
                    .onSubmit { add(source: "text") }
                    .onChange(of: draft) { _, value in
                        // Return on the keyboard inserts a newline with axis: .vertical; treat it as submit.
                        if value.contains("\n") {
                            draft = value.replacingOccurrences(of: "\n", with: "")
                            add(source: "text")
                        }
                    }
                Button {
                    voice.toggle { text in
                        draft = text
                        add(source: "voice")
                    }
                } label: {
                    Image(systemName: voice.isListening ? "waveform" : "mic.fill")
                        .symbolEffect(.variableColor.iterative, isActive: voice.isListening)
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .foregroundStyle(voice.isListening ? Palette.onAccent : Palette.accent)
                        .background(voice.isListening ? Palette.accent : Palette.accentSoft, in: Circle())
                }
                .accessibilityLabel(voice.isListening ? "Stop listening" : "Add by voice")
            }
            .padding(.leading, 16).padding(.trailing, 6)
            .frame(minHeight: 56)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            if !draft.trimmingCharacters(in: .whitespaces).isEmpty {
            Button { add(source: "text") } label: {
                Image(systemName: "plus")
                    .font(.title3.weight(.bold))
                    .frame(width: 56, height: 56)
                    .background(Palette.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .foregroundStyle(Palette.onAccent)
            }
            .accessibilityLabel("Add")
            }
        }
        .overlay(alignment: .bottomLeading) {
            if voice.state == .denied {
                Text("Turn on the microphone and speech recognition for Gumption in Settings.")
                    .font(.footnote).foregroundStyle(Palette.muted)
                    .offset(y: 40)
            }
        }
    }

    /// First launch: no setup. One tap on an idea adds it and starts a session (principle 1).
    private var starterIdeas: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Or start with one of these. Tap, and we begin right away.")
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(StarterIdea.all) { idea in
                Button {
                    if let task = TaskActions.addTask(idea.title, in: context) {
                        task.energy = idea.energy
                        Persistence.save(context)
                        Analytics.shared.log("task_added", ["source": "starter", "idea": idea.id])
                        Analytics.shared.onboardingStep(.firstTask)
                        focusTask = task
                    }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: idea.symbol).font(.title3.weight(.semibold)).foregroundStyle(Palette.accentInk)
                            .frame(width: 48, height: 48)
                            .background(Palette.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(idea.title).font(.body.weight(.semibold))
                            Text(idea.detail).font(.footnote).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Image(systemName: "play.fill").foregroundStyle(Palette.accent)
                    }
                    .padding(12)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(PressScale())
            }
        }
    }

    // MARK: List

    private func taskList(wide: Bool) -> some View {
        VStack(spacing: 10) {
            if let hero {
                HeroCard(task: hero, open: openOnRight(wide), isShown: isShown(hero, wide: wide), onStart: { start(hero) })
                    .contextMenu {
                        Button("Move to Later", systemImage: "tray") { remove(hero, park: true) }
                        Button("Remove", systemImage: "archivebox") { remove(hero, park: false) }
                    }
                    .padding(.bottom, 6)
            }
            ForEach(tasks.filter { $0.id != hero?.id }) { task in
                TaskRow(task: task, open: openOnRight(wide), isShown: isShown(task, wide: wide), onStart: { start(task) })
                    .contextMenu {
                        Button("Start", systemImage: "play.fill") { start(task) }
                        Button("Move to Later", systemImage: "tray") { remove(task, park: true) }
                        Button("Remove", systemImage: "archivebox") { remove(task, park: false) }
                    }
            }
            if let lastRemoved {
                UndoToast(text: lastRemoved.parked
                          ? String(localized: "Moved \u{201C}\(lastRemoved.task.title)\u{201D} to Later")
                          : String(localized: "Removed \u{201C}\(lastRemoved.task.title)\u{201D}"),
                          onUndo: undoRemove)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    /// One screen, one task: the one already begun, else the easiest to start.
    private var hero: TaskItem? {
        tasks.first { $0.nextStep != nil && $0.orderedSteps.contains { $0.doneAt != nil } }
            ?? tasks.min { ($0.energy, $0.nextStep?.minutes ?? 99) < ($1.energy, $1.nextStep?.minutes ?? 99) }
    }

    private var bottomBar: some View {
        Button {
            showPick = true
            Analytics.shared.log("pick_opened")
        } label: {
            Label("Pick for me", systemImage: "sparkles")
        }
        .buttonStyle(PrimaryButtonStyle(tint: Palette.accentSoft, foreground: Palette.accentInk))
        .disabled(tasks.isEmpty)
        .opacity(tasks.isEmpty ? 0 : 1)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .background(Palette.background.opacity(tasks.isEmpty ? 0 : 0.94).ignoresSafeArea())
    }

    // MARK: Actions

    private func add(source: String) {
        guard let task = TaskActions.addTask(draft, in: context) else { return }
        draft = ""
        Analytics.shared.log("task_added", ["source": source, "open_tasks": tasks.count + 1])
        Analytics.shared.onboardingStep(.firstTask)
        _ = task
    }

    private func start(_ task: TaskItem) {
        Analytics.shared.log("start_tapped", ["from": "list"])
        focusTask = task
    }

    private func remove(_ task: TaskItem, park: Bool) {
        if park { TaskActions.park(task, in: context) } else { TaskActions.softDelete(task, in: context) }
        Analytics.shared.log(park ? "task_parked" : "task_removed")
        lastRemoved = (task, park)
        closePage(of: task)
        Task {
            try? await Task.sleep(for: .seconds(5))
            if lastRemoved?.task === task { lastRemoved = nil }
        }
    }

    private func undoRemove() {
        guard let lastRemoved else { return }
        if lastRemoved.parked { TaskActions.unpark(lastRemoved.task, in: context) } else { TaskActions.restore(lastRemoved.task, in: context) }
        Analytics.shared.log("undo")
        self.lastRemoved = nil
    }

    private func checkWelcomeBack() {
        let last = UserDefaults.standard.object(forKey: WelcomeBack.lastActiveKey) as? Date
        UserDefaults.standard.set(Date(), forKey: WelcomeBack.lastActiveKey)
        guard !Screenshots.isActive, WelcomeBack.isReturning(lastActive: last), !tasks.isEmpty else { return }
        // Never park a task that has a running session (it may be on the Lock Screen right now).
        let running = Set(((try? context.fetch(FetchDescriptor<FocusSession>(
            predicate: #Predicate { $0.endedAt == nil }))) ?? []).compactMap(\.taskID))
        let stale = tasks.filter { WelcomeBack.isStale(updatedAt: $0.updatedAt) && !running.contains($0.id) }
        // Keep at least one task in the list, so the welcome screen has something small to offer.
        welcomeParked = stale.count == tasks.count ? Array(stale.dropFirst()) : stale
        for task in welcomeParked { TaskActions.park(task, in: context) }
        let days = last.map { Int(Date().timeIntervalSince($0) / 86_400) } ?? 0
        Analytics.shared.log("welcome_back_shown", ["days_away": days])
        showWelcomeBack = true
    }

    private func handleRoute() {
        guard let route = router.pending else { return }
        router.pending = nil
        switch route {
        case .focus(let id, let stuck):
            focusStuck = stuck
            if let id, let task = try? context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == id })).first {
                focusTask = task
            } else if !tasks.isEmpty {
                showPick = true
            }
        case .add(let useVoice):
            captureFocused = !useVoice
            if useVoice { voice.toggle { text in draft = text; add(source: "voice") } }
        case .pick:
            if !tasks.isEmpty { showPick = true }
        case .detail(let id):
            if let task = try? context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == id })).first {
                path = [.detail(task)]
            }
        case .week:
            path = [.week]
        case .settings:
            path = [.settings]
        case .paywall:
            paywall = .settings
        }
    }
}

enum HomeDestination: Hashable {
    case detail(TaskItem)
    case week
    case settings
    case later
}

enum HomeQueries {
    static var open: FetchDescriptor<TaskItem> {
        let predicate = #Predicate<TaskItem> { (task: TaskItem) -> Bool in
            task.deletedAt == nil && task.completedAt == nil && task.parkedAt == nil
        }
        return FetchDescriptor(predicate: predicate, sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
    }

    static var parked: FetchDescriptor<TaskItem> {
        let predicate = #Predicate<TaskItem> { (task: TaskItem) -> Bool in
            task.deletedAt == nil && task.completedAt == nil && task.parkedAt != nil
        }
        return FetchDescriptor(predicate: predicate)
    }
}

extension PaywallTrigger: Identifiable {
    var id: String { rawValue }
}

/// The one task the screen is about: what, the first tiny step, how long, and one big button.
struct HeroCard: View {
    let task: TaskItem
    var open: ((HomeDestination) -> Void)?
    var isShown = false
    let onStart: () -> Void
    @ScaledMetric(relativeTo: .title) private var buddy: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            OpenLink(value: HomeDestination.detail(task), open: open) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Let's do").font(.footnote.weight(.semibold)).foregroundStyle(Palette.accentInk)
                        Text(task.title)
                            .font(.system(.title2, design: .rounded, weight: .heavy))
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if let next = task.nextStep {
                            Text("First: \(next.text)").font(.callout).foregroundStyle(Palette.muted)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("We'll start with the tiniest first step.").font(.callout).foregroundStyle(Palette.muted)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 0)
                    BuddyFace().frame(width: min(buddy, 84), height: min(buddy, 84) * 1.15)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: onStart) {
                if let minutes = task.nextStep?.minutes {
                    Label { Text("Start") + Text(verbatim: " · ") + Text("\(minutes) min") } icon: { Image(systemName: "play.fill") }
                } else {
                    Label("Start", systemImage: "play.fill")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(20)
        .background(Palette.accentSoft, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay { if isShown { RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Palette.accent, lineWidth: 2) } }
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

struct TaskRow: View {
    let task: TaskItem
    var open: ((HomeDestination) -> Void)?
    var isShown = false
    let onStart: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            OpenLink(value: HomeDestination.detail(task), open: open) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.title)
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(Palette.ink)
                    if let next = task.nextStep {
                        Text("Next: \(next.text)").font(.footnote).foregroundStyle(Palette.muted).lineLimit(1)
                    } else {
                        if let energy = Energy(rawValue: task.energy) {
                            Label(energy.needsLabel, systemImage: energy.symbol)
                                .font(.footnote).foregroundStyle(Palette.muted)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: onStart) {
                Image(systemName: "play.fill")
                    .frame(width: 44, height: 44)
                    .background(Palette.accentSoft, in: Circle())
                    .foregroundStyle(Palette.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start \(task.title)")
        }
        .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 10)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { if isShown { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.accent, lineWidth: 2) } }
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

struct UndoToast: View {
    let text: String
    let onUndo: () -> Void

    var body: some View {
        HStack {
            Text(text).lineLimit(1).foregroundStyle(Palette.focusText)
            Spacer()
            Button("Undo", action: onUndo)
                .font(.callout.weight(.bold))
                .padding(.horizontal, 14).frame(height: 40)
                .background(Palette.focusRing, in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(Palette.onFocusRing)
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 8)
        .background(Palette.focusBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct TrialBanner: View {
    let endsAt: Date
    @State private var showManage = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "bell").foregroundStyle(Palette.praiseInk)
            VStack(alignment: .leading, spacing: 4) {
                Text("Your free week ends \(endsAt.formatted(date: .abbreviated, time: .omitted)).")
                    .font(.callout.weight(.semibold))
                Text("Keep Plus and do nothing, or cancel in one tap. Your data stays either way.")
                    .font(.footnote).foregroundStyle(Palette.muted)
                Button("Manage subscription") { showManage = true }.font(.footnote.weight(.semibold))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.praiseSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .manageSubscriptionsSheet(isPresented: $showManage)
    }
}

/// Ideas for the very first launch, so starting needs no typing.
struct StarterIdea: Identifiable {
    let id: String
    let symbol: String
    let title: String
    let detail: String
    let energy: Int

    static var all: [StarterIdea] {
        [
            StarterIdea(id: "reply", symbol: "envelope.fill", title: String(localized: "Reply to that one message"),
                        detail: String(localized: "2 minutes, tops"), energy: 0),
            StarterIdea(id: "tidy", symbol: "sparkles", title: String(localized: "Tidy one small surface"),
                        detail: String(localized: "A desk, a shelf, a chair"), energy: 0),
            StarterIdea(id: "call", symbol: "phone.fill", title: String(localized: "Make that phone call"),
                        detail: String(localized: "We'll plan what to say first"), energy: 1),
        ]
    }
}
