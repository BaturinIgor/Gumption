import SwiftData
import SwiftUI

/// Focus → (stuck / break) → next step → task complete. All state lives in
/// `FocusSession` timestamps, so a relaunch resumes exactly where it was (D2).
struct FocusView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppSettings.sessionMinutesKey) private var sessionMinutes = AppSettings.defaultSessionMinutes
    @AppStorage(AppSettings.breakMinutesKey) private var breakMinutes = AppSettings.defaultBreakMinutes

    let task: TaskItem
    /// Overrides the session length (welcome back offers 5 minutes).
    var minutes: Int?
    /// Opened from "Stuck" on the lock screen.
    var openStuck = false

    enum Phase: Equatable {
        case focusing
        case onBreak(startedAt: Date)
        case complete
    }

    @State private var session: FocusSession?
    @State private var phase: Phase = .focusing
    @State private var showStuck = false
    @State private var buddyLine: String?
    @State private var buddyAI = false
    @State private var buddySeed = Int.random(in: 0..<1000)
    @State private var spokenMoments: Set<String> = []
    @State private var breakingDown = false
    /// AI is splitting the current step; Done and Stuck wait so nothing changes underneath it.
    @State private var splitting = false
    @State private var paywall: PaywallTrigger?
    @State private var assistant = Assistant.shared
    @State private var completedSteps = 0

    var body: some View {
        Group {
            switch phase {
            case .focusing:
                focusContent
            case .onBreak(let startedAt):
                BreakView(timer: FocusTimer(startedAt: startedAt, plannedSeconds: breakMinutes * 60),
                          breakMinutes: breakMinutes,
                          stepText: currentText,
                          onResume: { startSession(); Analytics.shared.log("break_ended", ["early": true]) },
                          onStop: close)
            case .complete:
                TaskCompleteView(task: task, summary: summary(), onDone: finish)
            }
        }
        .onAppear(perform: resumeOrStart)
        .onAppear { if openStuck || Screenshots.scene == "stuck" { showStuck = true } }
        .onReceive(NotificationCenter.default.publisher(for: .focusChangedExternally)) { note in
            guard note.object as? UUID == task.id else { return }
            // "Done" was tapped on the lock screen: pick up the new state from the store.
            completedSteps += 1
            session = nil
            if case .onBreak = phase { phase = .focusing }
            if task.completedAt != nil {
                phase = .complete
            } else {
                resumeOrStart()
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sheet(isPresented: $showStuck) {
            StuckSheet(stepText: currentText,
                       breakMinutes: breakMinutes,
                       aiAvailable: assistant.nextBreakdownUsesAI,
                       onSmallerStep: makeSmaller,
                       onAISmaller: makeSmallerWithAI,
                       onBreak: takeBreak,
                       onSwitch: switchTask)
                .presentationDetents([.medium, .large])
                .presentationBackground(Palette.background)
        }
        .sheet(item: $paywall) { PaywallView(trigger: $0) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { LiveActivity.sync(task: task, session: session, phase: self.phase, breakMinutes: breakMinutes) }
        }
        .analyticsScreen(phaseName)
    }

    private var phaseName: String {
        switch phase {
        case .focusing: "focus"
        case .onBreak: "break"
        case .complete: "task_complete"
        }
    }

    private var currentText: String {
        task.nextStep?.text ?? task.title
    }

    private var stepLabel: String {
        let steps = task.orderedSteps
        guard let next = task.nextStep, let index = steps.firstIndex(where: { $0.id == next.id }) else {
            return task.title
        }
        return String(localized: "Step \(index + 1) of \(steps.count) · \(task.title)")
    }

    private var focusContent: some View {
        VStack(spacing: 22) {
            HStack {
                Button(action: close) {
                    Image(systemName: "chevron.down")
                        .frame(width: 44, height: 44)
                        .background(Palette.focusSurface, in: Circle())
                }
                .accessibilityLabel("Minimize")
                Spacer()
                if task.orderedSteps.isEmpty {
                    Button(action: breakDown) {
                        HStack(spacing: 6) {
                            if breakingDown { ProgressView().tint(Palette.focusText) } else { Image(systemName: "wand.and.stars") }
                            Text("Make it tiny")
                        }
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 14).frame(height: 44)
                        .background(Palette.focusSurface, in: Capsule())
                    }
                    .disabled(breakingDown)
                    .accessibilityHint("Breaks this task into small steps")
                }
            }
            .foregroundStyle(Palette.focusText)

            Text(stepLabel)
                .font(.subheadline)
                .foregroundStyle(Palette.focusMuted)
                .multilineTextAlignment(.center)
            Text(currentText)
                .font(.system(.title, design: .rounded, weight: .heavy))
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.focusText)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)

            if let session {
                let timer = FocusTimer(startedAt: session.startedAt, plannedSeconds: session.plannedSeconds)
                RingTimer(timer: timer, caption: String(localized: "of \(session.plannedSeconds / 60) min"))
                    .task(id: "\(session.id)-\(session.plannedSeconds)") { await buddyLoop(timer: timer) }
                if timerFinished(timer) {
                    Button {
                        extend(by: 5)
                    } label: {
                        Label("5 more minutes", systemImage: "plus")
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 16).frame(height: 40)
                            .background(Palette.focusSurface, in: Capsule())
                            .foregroundStyle(Palette.focusText)
                    }
                }
            }

            BuddyBubble(text: buddyLine ?? BuddyLines.pick(.greeting, seed: buddySeed), personal: buddyAI)

            Spacer(minLength: 0)

            HStack(spacing: 12) {
                Button("I'm stuck") {
                    showStuck = true
                    Analytics.shared.log("stuck_opened")
                }
                .buttonStyle(PrimaryButtonStyle(tint: Palette.focusSurface, foreground: Palette.focusText))
                Button("Done", action: markDone)
                    .buttonStyle(PrimaryButtonStyle(tint: Palette.focusRing, foreground: Palette.onFocusRing))
            }
            .disabled(splitting || breakingDown)
            .overlay { if splitting { ProgressView().tint(Palette.focusText) } }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.focusBackground.ignoresSafeArea())
        .animation(.snappy, value: currentText)
        .animation(.snappy, value: buddyLine)
        .sensoryFeedback(.success, trigger: completedSteps)
    }

    private func timerFinished(_ timer: FocusTimer) -> Bool {
        // Read once per render; RingTimer redraws every second, this button appears on the next redraw.
        timer.isFinished(at: .now)
    }

    /// Greeting at the start, a check-in halfway, a gentle question when time is up.
    private func buddyLoop(timer: FocusTimer) async {
        await say(.greeting)
        let half = max(0, TimeInterval(timer.plannedSeconds) / 2 - timer.elapsed(at: .now))
        if half > 0 {
            try? await Task.sleep(for: .seconds(half))
            guard !Task.isCancelled else { return }
            await say(.checkIn)
        }
        let left = timer.remaining(at: .now)
        if left > 0 {
            try? await Task.sleep(for: .seconds(left))
            guard !Task.isCancelled else { return }
        }
        await say(.wrapUp)
    }

    private func say(_ moment: BuddyMoment) async {
        let key = "\(session?.id.uuidString ?? "")-\(moment.rawValue)"
        guard !spokenMoments.contains(key) else { return }
        spokenMoments.insert(key)
        buddyLine = await assistant.buddyLine(moment, task: task.title, step: currentText, useAI: buddyAI, seed: buddySeed)
    }

    // MARK: - State from the store

    private func resumeOrStart() {
        guard session == nil, phase == .focusing else { return }
        if !Screenshots.isActive && spokenMoments.isEmpty { buddyAI = assistant.beginBuddySession(taskID: task.id) }
        let taskID = task.id
        let sessions = (try? context.fetch(FetchDescriptor<FocusSession>(
            predicate: #Predicate { $0.taskID == taskID },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        ))) ?? []

        for stale in sessions where stale.endedAt == nil
            && FocusOutcome.isExpired(startedAt: stale.startedAt, plannedSeconds: stale.plannedSeconds) {
            stale.endedAt = stale.startedAt.addingTimeInterval(TimeInterval(stale.plannedSeconds))
            stale.outcome = FocusOutcome.expired
            Persistence.save(context)
        }
        if let running = sessions.first(where: { $0.endedAt == nil }) {
            session = running
            Analytics.shared.log("focus_resumed")
            LiveActivity.sync(task: task, session: running, phase: phase, breakMinutes: breakMinutes)
            return
        }
        // A break that is still running resumes as a break.
        if let last = sessions.first, last.outcome == FocusOutcome.breakTime, let ended = last.endedAt,
           Date.now.timeIntervalSince(ended) < TimeInterval(breakMinutes * 60) {
            phase = .onBreak(startedAt: ended)
            LiveActivity.sync(task: task, session: nil, phase: phase, breakMinutes: breakMinutes)
            return
        }
        startSession()
    }

    private func startSession() {
        let step = task.nextStep
        let planned = minutes ?? step?.minutes ?? sessionMinutes
        let new = FocusSession(taskID: task.id, stepID: step?.id, plannedSeconds: max(1, planned) * 60)
        context.insert(new)
        Persistence.save(context)
        session = new
        phase = .focusing
        Analytics.shared.log("focus_started", ["has_steps": !task.orderedSteps.isEmpty, "minutes": planned,
                                               "buddy_ai": buddyAI])
        LiveActivity.sync(task: task, session: new, phase: phase, breakMinutes: breakMinutes)
    }

    private func endSession(_ outcome: String) {
        session?.endedAt = .now
        session?.outcome = outcome
        Persistence.save(context)
        session = nil
    }

    private func extend(by extra: Int) {
        session?.plannedSeconds += extra * 60
        Persistence.save(context)
        Analytics.shared.log("focus_extended", ["minutes": extra])
        LiveActivity.sync(task: task, session: session, phase: phase, breakMinutes: breakMinutes)
        // Re-arm the buddy for the extra time.
        if let id = session?.id.uuidString { spokenMoments.remove("\(id)-wrapUp") }
    }

    private func summary() -> TaskSummary {
        let taskID = task.id
        let sessions = (try? context.fetch(FetchDescriptor<FocusSession>(
            predicate: #Predicate { $0.taskID == taskID }
        ))) ?? []
        let stepsDone = task.orderedSteps.filter { $0.doneAt != nil }.count
        return TaskSummary.make(stepsDone: stepsDone, sessions: sessions.map(SessionRecord.init))
    }

    // MARK: - Actions

    private func markDone() {
        endSession(FocusOutcome.done)
        if let step = task.nextStep {
            TaskActions.setStepDone(step, done: true, in: context)
        }
        completedSteps += 1
        Analytics.shared.log("step_done", ["index": completedSteps, "buddy_ai": buddyAI])
        if task.nextStep != nil {
            startSession()
            // The praise for the finished step replaces the next session's greeting.
            if let id = session?.id.uuidString { spokenMoments.insert("\(id)-\(BuddyMoment.greeting.rawValue)") }
            Task { await say(.stepDone) }
        } else {
            TaskActions.complete(task, in: context)
            let summary = summary()
            Analytics.shared.log("task_completed", ["steps": summary.stepsDone, "minutes": summary.focusMinutes])
            phase = .complete
            LiveActivity.end()
        }
    }

    private func breakDown() {
        breakingDown = true
        let useAI = assistant.nextBreakdownUsesAI
        Task {
            let result = await assistant.breakdown(task.title, size: .smaller)
            TaskActions.addSteps(result.steps, to: task, in: context)
            // The running session now belongs to the first step, with that step's length.
            if let first = task.nextStep, let session {
                session.stepID = first.id
                // Time already spent stays; the first step gets its own minutes from now (timestamps only, D2).
                let elapsed = Int(Date.now.timeIntervalSince(session.startedAt))
                session.plannedSeconds = elapsed + (first.minutes ?? 2) * 60
                Persistence.save(context)
            }
            breakingDown = false
            LiveActivity.sync(task: task, session: session, phase: phase, breakMinutes: breakMinutes)
            if !useAI && assistant.aiAvailable && !PlusStore.shared.isPlus {
                // Templates were used because today's free AI ran out: tell them once, gently.
                paywall = .breakdownLimit
            }
        }
    }

    private func makeSmaller(_ text: String) {
        showStuck = false
        endSession(FocusOutcome.stuck)
        TaskActions.insertSmallerStep(text, before: task.nextStep, in: task, context: context)
        Analytics.shared.log("stuck_choice", ["choice": "smaller_typed"])
        buddyLine = String(localized: "Smaller is smart.")
        startSession()
    }

    private func makeSmallerWithAI() {
        showStuck = false
        let stepText = currentText
        let sessionID = session?.id
        let stepID = task.nextStep?.id
        Analytics.shared.log("stuck_choice", ["choice": "smaller_ai"])
        splitting = true
        Task {
            let result = await assistant.breakdown(stepText, size: .smaller)
            splitting = false
            // If anything moved on while we waited (Done tapped, lock screen, task finished), drop the result.
            guard phase == .focusing, session?.id == sessionID, task.nextStep?.id == stepID else {
                Analytics.shared.log("split_discarded")
                return
            }
            endSession(FocusOutcome.stuck)
            var before = task.nextStep
            // Insert in reverse so they end up in order before the current step.
            for planned in result.steps.prefix(3).reversed() {
                before = TaskActions.insertSmallerStep(planned.text, minutes: planned.minutes, before: before,
                                                       in: task, context: context) ?? before
            }
            buddyLine = String(localized: "Smaller is smart.")
            startSession()
        }
    }

    private func takeBreak() {
        showStuck = false
        let started = Date.now
        endSession(FocusOutcome.breakTime)
        phase = .onBreak(startedAt: started)
        Analytics.shared.log("stuck_choice", ["choice": "break"])
        LiveActivity.sync(task: task, session: nil, phase: phase, breakMinutes: breakMinutes)
    }

    private func switchTask() {
        showStuck = false
        endSession(FocusOutcome.stuck)
        Analytics.shared.log("stuck_choice", ["choice": "switch"])
        close()
    }

    /// Minimize keeps the session running (it lives on in the Live Activity).
    private func close() {
        if phase == .focusing, session != nil { Analytics.shared.log("focus_minimized") } else { LiveActivity.end() }
        // Something was started today: no nudge later today.
        if completedSteps > 0 { Task { await Reminders.reschedule(focusedToday: true, hasOpenTasks: true) } }
        afterFirstSession()
        dismiss()
    }

    private func finish() {
        ReviewPrompt.taskCompleted()
        afterFirstSession()
        dismiss()
    }

    /// Notification permission is asked only after the first session (requirement 13).
    private func afterFirstSession() {
        guard completedSteps > 0, Reminders.shouldAskPermission, !Screenshots.isActive else { return }
        Task { _ = await Reminders.requestPermission() }
    }
}

/// The buddy's speech bubble: a small companion, never pushy.
struct BuddyBubble: View {
    let text: String
    var personal = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "face.smiling")
                .font(.title3)
                .foregroundStyle(Palette.onFocusRing)
                .frame(width: 36, height: 36)
                .background(Palette.focusRing, in: Circle())
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(Palette.focusText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Palette.focusSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .id(text)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Buddy: \(text)"))
    }
}

struct StuckSheet: View {
    let stepText: String
    let breakMinutes: Int
    var aiAvailable = false
    let onSmallerStep: (String) -> Void
    var onAISmaller: () -> Void = {}
    let onBreak: () -> Void
    let onSwitch: () -> Void

    @State private var smaller = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("That's normal. Let's make it easier.")
                .font(.system(.title2, design: .rounded, weight: .heavy))
                .fixedSize(horizontal: false, vertical: true)

            Button(action: onAISmaller) {
                Label("Split this step for me", systemImage: "wand.and.stars")
            }
            .buttonStyle(PrimaryButtonStyle())

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Or write a smaller step")
                Text("What's the tiniest part of \u{201C}\(stepText)\u{201D}?")
                    .font(.callout).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    TextField("Just open the…", text: $smaller)
                        .padding(.horizontal, 14).frame(height: 48)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .submitLabel(.go)
                        .onSubmit { onSmallerStep(smaller) }
                    Button("Start") { onSmallerStep(smaller) }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.accent)
                        .disabled(smaller.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            Button("Take a \(breakMinutes)-minute break", action: onBreak)
                .buttonStyle(PrimaryButtonStyle(tint: Palette.accentSoft, foreground: Palette.accentInk))
            Button("Switch to another task", action: onSwitch)
                .buttonStyle(PrimaryButtonStyle(tint: Palette.surface, foreground: Palette.ink))

            Text("Your progress on this step is saved.")
                .font(.footnote).foregroundStyle(Palette.muted)
        }
        .padding(24)
    }
}

struct BreakView: View {
    let timer: FocusTimer
    let breakMinutes: Int
    let stepText: String
    let onResume: () -> Void
    let onStop: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text("Break · your step is paused and saved")
                .font(.subheadline).foregroundStyle(Palette.focusMuted)
            RingTimer(timer: timer, ring: Palette.breakRing, caption: String(localized: "of \(breakMinutes) min"))
                .padding(.top, 12)
            Text("Rest is part of the plan.")
                .font(.system(.title2, design: .rounded, weight: .heavy))
                .foregroundStyle(Palette.focusText)

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Ideas, if you want one", color: Palette.focusMuted)
                HStack {
                    ForEach([String(localized: "Drink some water"), String(localized: "Stretch"), String(localized: "Look outside")], id: \.self) { idea in
                        Text(idea)
                            .font(.footnote)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(Palette.focusSurface, in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(Palette.focusText)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer()

            Button("Back to: \(stepText)", action: onResume)
                .buttonStyle(PrimaryButtonStyle(tint: Palette.focusRing, foreground: Palette.onFocusRing))
                .lineLimit(1)
            Button("Stop for today, that's fine", action: onStop)
                .font(.callout.weight(.semibold))
                .foregroundStyle(Palette.focusRing)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.focusBackground.ignoresSafeArea())
    }
}

struct TaskCompleteView: View {
    let task: TaskItem
    let summary: TaskSummary
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 12) {
                Image(systemName: "star.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Palette.praise)
                    .frame(width: 96, height: 96)
                    .background(Palette.praiseSoft, in: Circle())
                Text("\(task.title): done.")
                    .font(.system(.title, design: .rounded, weight: .heavy))
                    .multilineTextAlignment(.center)
                Text("That was the hard part, and you did it.")
                    .foregroundStyle(Palette.muted)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.top, 24)

            HStack(spacing: 8) {
                stat("\(summary.stepsDone)", "steps")
                stat(WeekStats.formatDuration(summary.focusSeconds), "focused")
            }

            Spacer()

            Button("I'm done for now", action: onDone)
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
    }

    private func stat(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title2, design: .rounded, weight: .heavy))
            Text(label).font(.footnote).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
