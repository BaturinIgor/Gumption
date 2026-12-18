import StoreKit
import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.requestReview) private var requestReview
    @AppStorage(AppSettings.sessionMinutesKey) private var sessionMinutes = AppSettings.defaultSessionMinutes
    @AppStorage(AppSettings.breakMinutesKey) private var breakMinutes = AppSettings.defaultBreakMinutes
    @AppStorage(AppSettings.warmUpKey) private var warmUp = false
    @AppStorage(Ambience.key) private var ambienceRaw = Ambience.off.rawValue
    @AppStorage(Reminders.enabledKey) private var remindersOn = true
    @AppStorage(Reminders.countKey) private var remindersPerDay = 1
    @AppStorage(Reminders.morningHourKey) private var morningHour = 10
    @AppStorage(Reminders.afternoonHourKey) private var afternoonHour = 16
    @Query(filter: #Predicate<TaskItem> { $0.deletedAt != nil }) private var deleted: [TaskItem]

    @State private var store = PlusStore.shared
    @State private var assistant = Assistant.shared
    @State private var paywall: PaywallTrigger?
    @State private var feedback: Support.Kind?
    @State private var analyticsOn = Analytics.shared.isUserEnabled

    var body: some View {
        List {
            if store.isPlus || assistant.status.canSellPlus { Section { plusRow } }

            Section {
                Picker("Default session", selection: $sessionMinutes) {
                    ForEach([2, 5, 10, 15, 25], id: \.self) { Text("\($0) min").tag($0) }
                }
                Picker("Break length", selection: $breakMinutes) {
                    ForEach([3, 5, 10, 15], id: \.self) { Text("\($0) min").tag($0) }
                }
                Picker("Sound while you focus", selection: $ambienceRaw) {
                    ForEach(Ambience.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
                }
                Toggle("Warm-up before focus", isOn: $warmUp)
            } header: {
                SectionLabel(text: "Focus")
            }

            Section {
                Toggle("Gentle reminders", isOn: $remindersOn)
                if remindersOn {
                    Picker("How often", selection: $remindersPerDay) {
                        Text("Once a day").tag(1)
                        Text("Twice a day").tag(2)
                    }
                    Picker("Morning", selection: $morningHour) {
                        ForEach(7...12, id: \.self) { Text(hourLabel($0)).tag($0) }
                    }
                    if remindersPerDay == 2 {
                        Picker("Afternoon", selection: $afternoonHour) {
                            ForEach(13...20, id: \.self) { Text(hourLabel($0)).tag($0) }
                        }
                    }
                }
            } header: {
                SectionLabel(text: "Reminders")
            } footer: {
                Text("Never more than two a day, and none on a day you've already started something.")
            }

            Section {
                HStack(spacing: 12) {
                    Image(systemName: assistant.aiAvailable ? "apple.intelligence" : "sparkles")
                        .foregroundStyle(assistant.aiAvailable ? Palette.accent : Palette.muted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(assistant.aiAvailable ? "Apple Intelligence is on" : "Ready-made steps")
                        Text(aiDetail).font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                if assistant.status == .notEnabled { OpenSettingsButton() }
            } header: {
                SectionLabel(text: "AI help")
            } footer: {
                Text("Breakdowns and the buddy run on your iPhone. Your tasks are never sent anywhere.")
            }

            Section {
                NavigationLink {
                    DataView()
                } label: {
                    Label("iCloud sync and backups", systemImage: "icloud")
                }
                NavigationLink {
                    RecentlyDeletedView()
                } label: {
                    HStack {
                        Label("Recently deleted", systemImage: "archivebox")
                        Spacer()
                        if !deleted.isEmpty { Text("\(deleted.count)").foregroundStyle(Palette.muted) }
                    }
                }
            } header: {
                SectionLabel(text: "Your data")
            }

            Section {
                Button { feedback = .idea } label: { Label("Share an idea", systemImage: "lightbulb") }
                Button { feedback = .problem } label: { Label("Something's not working", systemImage: "ladybug") }
                Button {
                    Analytics.shared.log("rate_tapped")
                    if let url = Support.writeReviewURL { openURL(url) } else { requestReview() }
                } label: { Label("Rate Gumption", systemImage: "star") }
                ShareLink(item: URL(string: "https://baturinigor.github.io/Gumption/")!,
                          message: Text("Gumption helps me actually start things. Thought you might like it.")) {
                    Label("Tell a friend", systemImage: "square.and.arrow.up")
                }
            } header: {
                SectionLabel(text: "Talk to us")
            } footer: {
                Text("A real person reads every message.")
            }

            Section {
                Toggle("Share anonymous usage stats", isOn: $analyticsOn)
                    .onChange(of: analyticsOn) { _, on in Analytics.shared.setEnabled(on) }
                Button("Privacy policy") { openURL(Support.privacyURL) }
            } header: {
                SectionLabel(text: "Privacy")
            } footer: {
                Text("Stats help us see which screens confuse people. They never include what you write.")
            }

            Section {
                HStack {
                    Text("Version")
                    Spacer()
                    Text(Support.appVersion).foregroundStyle(Palette.muted)
                }
            }
        }
        .tint(Palette.accent)
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Settings")
        .sheet(item: $paywall) { PaywallView(trigger: $0) }
        .sheet(item: $feedback) { FeedbackView(kind: $0).presentationDetents([.medium, .large]) }
        .onChange(of: remindersOn) { _, _ in rescheduleReminders() }
        .onChange(of: remindersPerDay) { _, _ in rescheduleReminders() }
        .onChange(of: morningHour) { _, _ in rescheduleReminders() }
        .onChange(of: afternoonHour) { _, _ in rescheduleReminders() }
        .analyticsScreen("settings")
    }

    @ViewBuilder private var plusRow: some View {
        if store.isPlus {
            Button { paywall = .settings } label: {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(Palette.saved)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gumption Plus").font(.headline).foregroundStyle(Palette.ink)
                        Text(store.activeProductID == PlusStore.lifetimeID ? "Yours forever. Thank you!" : "Manage or cancel")
                            .font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
            }
        } else {
            Button { paywall = .settings } label: {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.title3)
                        .foregroundStyle(Palette.onAccent)
                        .frame(width: 44, height: 44)
                        .background(Palette.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Try Gumption Plus").font(.headline).foregroundStyle(Palette.ink)
                        Text(store.trialEligible ? "Unlimited AI help. First week free." : "Unlimited AI help.")
                            .font(.footnote).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted)
                }
            }
        }
    }

    private var aiDetail: String {
        switch assistant.status {
        case .available:
            if store.isPlus { return String(localized: "Unlimited breakdowns and buddy.") }
            return String(localized: "\(assistant.breakdownsLeftToday) free breakdowns left today.")
        case .notEnabled: return String(localized: "Turn on Apple Intelligence in iPhone Settings for steps made for each task.")
        case .notReady: return String(localized: "Apple Intelligence is still getting ready on this iPhone.")
        case .languageUnsupported: return String(localized: "Apple Intelligence doesn't support this language yet.")
        case .deviceNotEligible: return String(localized: "Works on every iPhone. Newer iPhones also get Apple Intelligence.")
        }
    }

    private func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    private func rescheduleReminders() {
        Analytics.shared.log("reminders_changed", ["on": remindersOn, "per_day": remindersPerDay])
        Task { await Reminders.reschedule(focusedToday: false, hasOpenTasks: true) }
    }
}

/// Feedback form: write here, send by Mail with technical details attached.
struct FeedbackView: View {
    let kind: Support.Kind
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var text = ""
    @State private var noMail = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(prompt).foregroundStyle(Palette.muted)
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 160)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                if noMail {
                    Text("No Mail app set up. Copied our address: \(Support.email)")
                        .font(.footnote).foregroundStyle(Palette.muted)
                }
                Text("We'll add your iPhone model, iOS and app version, so we can help faster. Never your tasks.")
                    .font(.footnote).foregroundStyle(Palette.muted)
                Spacer()
            }
            .padding(20)
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send", action: send).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .analyticsScreen("feedback")
        }
    }

    private var title: LocalizedStringKey {
        switch kind {
        case .idea: "Share an idea"
        case .problem: "Something's not working"
        case .love: "Tell us"
        }
    }

    private var prompt: LocalizedStringKey {
        switch kind {
        case .idea: "What would make starting easier for you?"
        case .problem: "What happened? What did you expect instead?"
        case .love: "What do you like?"
        }
    }

    private func send() {
        guard let url = Support.mailURL(kind, message: text) else { return }
        openURL(url) { accepted in
            if accepted {
                Analytics.shared.log("feedback_sent", ["kind": kind.rawValue])
                dismiss()
            } else {
                UIPasteboard.general.string = Support.email
                noMail = true
            }
        }
    }
}

/// Opens Settings with Apple's public link. Apps can't switch Apple Intelligence on, and links straight
/// to its page are private API that App Review rejects. Offered only where it would help, never as a popup.
struct OpenSettingsButton: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button("Open Settings") {
            Analytics.shared.log("ai_settings_opened")
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }
}
