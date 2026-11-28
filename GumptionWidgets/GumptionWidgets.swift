import AppIntents
import SwiftUI
import WidgetKit

@main
struct GumptionWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NextStepWidget()
        QuickAddWidget()
        FocusLiveActivity()
        StartFocusControl()
        VoiceCaptureControl()
    }
}

// MARK: - Timeline from the app's snapshot

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let snapshot = WidgetSnapshot.load()
        completion(SnapshotEntry(date: .now, snapshot: context.isPreview && snapshot.next == nil ? .sample : snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        // The app reloads timelines on every change; this is just a safety refresh.
        completion(Timeline(entries: [SnapshotEntry(date: .now, snapshot: WidgetSnapshot.load())],
                            policy: .after(.now.addingTimeInterval(60 * 60))))
    }
}

extension WidgetSnapshot {
    static var sample: WidgetSnapshot {
        WidgetSnapshot(next: .init(taskID: UUID(), title: String(localized: "Clean the kitchen"),
                                   nextStep: String(localized: "Do only the cups first"), stepMinutes: 5),
                       openCount: 4, focusMinutesToday: 25, updatedAt: .now)
    }
}

// MARK: - Next step (Home Screen and Lock Screen)

struct NextStepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextStep", provider: SnapshotProvider()) { entry in
            NextStepView(entry: entry)
                .containerBackground(for: .widget) { Palette.surface }
        }
        .configurationDisplayName("Next step")
        .description("Your one next tiny step. Tap to start.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct NextStepView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var startURL: URL {
        if let id = entry.snapshot.next?.taskID { return URL(string: "gumption://focus?task=\(id.uuidString)")! }
        return URL(string: "gumption://add")!
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "play.fill").font(.title2)
            }
            .widgetURL(startURL)
            .accessibilityLabel("Start next step")
        case .accessoryInline:
            Text(entry.snapshot.next?.nextStep ?? entry.snapshot.next?.title ?? String(localized: "Add one thing"))
                .widgetURL(startURL)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Next", systemImage: "play.fill").font(.caption.weight(.semibold))
                Text(entry.snapshot.next?.nextStep ?? entry.snapshot.next?.title ?? String(localized: "Add one thing"))
                    .font(.headline).lineLimit(2)
            }
            .widgetURL(startURL)
        default:
            homeScreen
        }
    }

    @ViewBuilder private var homeScreen: some View {
        if let next = entry.snapshot.next {
            VStack(alignment: .leading, spacing: 6) {
                Text(family == .systemSmall ? "Next" : "Next tiny step")
                    .font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(Palette.muted)
                Text(next.nextStep ?? next.title)
                    .font(.system(family == .systemSmall ? .headline : .title3, design: .rounded, weight: .heavy))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(3)
                if next.nextStep != nil {
                    Text(next.title).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                HStack {
                    Label(next.stepMinutes.map { String(localized: "\($0) min") } ?? String(localized: "Start"),
                          systemImage: "play.fill")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Palette.accent, in: Capsule())
                        .foregroundStyle(Palette.onAccent)
                    Spacer()
                    if family != .systemSmall && entry.snapshot.focusMinutesToday > 0 {
                        Text("\(entry.snapshot.focusMinutesToday) min today")
                            .font(.caption).foregroundStyle(Palette.muted)
                    }
                }
            }
            .widgetURL(startURL)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("What's one thing?")
                    .font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
                Label("Add", systemImage: "plus")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Palette.accent, in: Capsule())
                    .foregroundStyle(Palette.onAccent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(URL(string: "gumption://add"))
        }
    }
}

// MARK: - Quick add

struct QuickAddWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuickAdd", provider: SnapshotProvider()) { _ in
            QuickAddView()
                .containerBackground(for: .widget) { Palette.accent }
        }
        .configurationDisplayName("Quick add")
        .description("Catch a thought before it's gone. Type or say it.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct QuickAddView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill").font(.title2)
            }
            .widgetURL(URL(string: "gumption://add?voice=1"))
            .accessibilityLabel("Add a task by voice")
        } else {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Link(destination: URL(string: "gumption://add")!) {
                        Image(systemName: "keyboard").font(.title2.weight(.semibold))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Palette.onAccent.opacity(0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .accessibilityLabel("Type a task")
                    Link(destination: URL(string: "gumption://add?voice=1")!) {
                        Image(systemName: "mic.fill").font(.title2.weight(.semibold))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Palette.onAccent.opacity(0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .accessibilityLabel("Say a task")
                }
                Text("Add one thing").font(.caption.weight(.bold))
            }
            .foregroundStyle(Palette.onAccent)
        }
    }
}

// MARK: - Live Activity and Dynamic Island

struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            LockScreenFocusView(context: context)
                .activityBackgroundTint(Palette.focusBackground)
                .activitySystemActionForegroundColor(Palette.focusText)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ring(context.state, size: 44)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: context.state.startedAt...context.state.endsAt, countsDown: true)
                        .monospacedDigit()
                        .font(.title2.weight(.heavy))
                        .foregroundStyle(context.state.isBreak ? Palette.breakRing : Palette.focusRing)
                        .frame(maxWidth: 90)
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.stepText).font(.headline).lineLimit(2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !context.state.isBreak {
                        FocusButtons(taskID: context.attributes.taskID)
                    }
                }
            } compactLeading: {
                ring(context.state, size: 20)
            } compactTrailing: {
                Text(timerInterval: context.state.startedAt...context.state.endsAt, countsDown: true)
                    .monospacedDigit()
                    .frame(maxWidth: 48)
                    .foregroundStyle(context.state.isBreak ? Palette.breakRing : Palette.focusRing)
            } minimal: {
                ring(context.state, size: 20)
            }
            .widgetURL(URL(string: "gumption://focus?task=\(context.attributes.taskID.uuidString)"))
            .keylineTint(Palette.focusRing)
        }
    }

    private func ring(_ state: FocusActivityAttributes.ContentState, size: CGFloat) -> some View {
        ProgressView(timerInterval: state.startedAt...state.endsAt, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
            .progressViewStyle(.circular)
            .tint(state.isBreak ? Palette.breakRing : Palette.focusRing)
            .frame(width: size, height: size)
    }
}

struct LockScreenFocusView: View {
    let context: ActivityViewContext<FocusActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                ProgressView(timerInterval: context.state.startedAt...context.state.endsAt, countsDown: true) {
                    EmptyView()
                } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.circular)
                    .tint(context.state.isBreak ? Palette.breakRing : Palette.focusRing)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.isBreak ? String(localized: "Break · your step is saved") :
                            (context.state.stepLabel.isEmpty ? context.attributes.taskTitle : context.state.stepLabel))
                        .font(.caption).foregroundStyle(Palette.focusMuted).lineLimit(1)
                    Text(context.state.stepText)
                        .font(.headline).foregroundStyle(Palette.focusText).lineLimit(2)
                }
                Spacer(minLength: 0)
                Text(timerInterval: context.state.startedAt...context.state.endsAt, countsDown: true)
                    .monospacedDigit()
                    .font(.system(.title, design: .rounded, weight: .heavy))
                    .foregroundStyle(context.state.isBreak ? Palette.breakRing : Palette.focusText)
                    .frame(maxWidth: 110, alignment: .trailing)
            }
            if !context.state.isBreak {
                FocusButtons(taskID: context.attributes.taskID)
            }
        }
        .padding(16)
    }
}

/// Done and Stuck right from the lock screen (requirement 8).
struct FocusButtons: View {
    let taskID: UUID

    var body: some View {
        HStack(spacing: 10) {
            Link(destination: URL(string: "gumption://focus?task=\(taskID.uuidString)&stuck=1")!) {
                Text("I'm stuck")
                    .font(.callout.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Palette.focusSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(Palette.focusText)
            }
            Button(intent: CompleteStepIntent(taskID: taskID)) {
                Text("Done")
                    .font(.callout.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Palette.focusRing, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(Palette.onFocusRing)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Control Center and Action button

struct StartFocusControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.gumption.Gumption.start") {
            ControlWidgetButton(action: StartFocusIntent()) {
                Label("Pick for me", systemImage: "play.circle.fill")
            }
        }
        .displayName("Start focusing")
        .description("Picks one thing and starts the timer.")
    }
}

struct VoiceCaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.gumption.Gumption.voice") {
            ControlWidgetButton(action: VoiceCaptureIntent()) {
                Label("Add by voice", systemImage: "mic.circle.fill")
            }
        }
        .displayName("Add a task by voice")
    }
}
