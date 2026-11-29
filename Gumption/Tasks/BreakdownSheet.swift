import SwiftUI

/// AI breakdown with a "smaller / fewer" toggle (requirement 3). Nothing is saved until
/// "Use these steps"; the person can edit them afterwards like any step.
struct BreakdownSheet: View {
    let title: String
    let onUse: ([PlannedStep]) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var size: BreakdownSize = .smaller
    @State private var result: Breakdown?
    @State private var loading = false
    @State private var paywall: PaywallTrigger?
    @State private var assistant = Assistant.shared

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Picker("Size", selection: $size) {
                    Text("Smaller steps").tag(BreakdownSize.smaller)
                    Text("Fewer steps").tag(BreakdownSize.fewer)
                }
                .pickerStyle(.segmented)

                if loading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Making it tiny…").foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 240)
                } else if let result {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(result.steps.enumerated()), id: \.offset) { index, step in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text("\(index + 1)")
                                        .font(.callout.weight(.bold))
                                        .foregroundStyle(index == 0 ? Palette.onAccent : Palette.accentInk)
                                        .frame(width: 28, height: 28)
                                        .background(index == 0 ? Palette.accent : Palette.accentSoft, in: Circle())
                                    Text(step.text).font(index == 0 ? .system(.title3, design: .rounded, weight: .bold) : .callout)
                                        .foregroundStyle(index == 0 ? Palette.ink : Palette.muted).fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    Text("\(step.minutes) min").font(.footnote).foregroundStyle(Palette.muted)
                                }
                                .padding(index == 0 ? 18 : 10)
                                .overlay { if index == 0 { RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Palette.accent, lineWidth: 2) } }
                                .background(index == 0 ? Palette.surface : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                    }
                    footnote(result.source)
                }

                Spacer(minLength: 0)

                AdaptiveButtons {
                    Button("Try again") { Task { await load() } }
                        .buttonStyle(PrimaryButtonStyle(tint: Palette.accentSoft, foreground: Palette.accentInk))
                        .disabled(loading)
                    Button("Use these steps") {
                        guard let result else { return }
                        Analytics.shared.log("breakdown_used", ["source": result.source.rawValue, "steps": result.steps.count])
                        onUse(result.steps)
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(result == nil || loading)
                }
            }
            .padding(20)
            .background(Palette.background.ignoresSafeArea())
            .foregroundStyle(Palette.ink)
            .navigationTitle("Break it down")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .task(id: size) { await load() }
            .sheet(item: $paywall) { PaywallView(trigger: $0) }
            .analyticsScreen("breakdown")
        }
    }

    @ViewBuilder private func footnote(_ source: BreakdownSource) -> some View {
        switch source {
        case .appleIntelligence:
            Label("Made on your iPhone with Apple Intelligence. Your task never left it.", systemImage: "lock.shield")
                .font(.footnote).foregroundStyle(Palette.muted)
        case .template:
            VStack(alignment: .leading, spacing: 6) {
                Text(templateReason).font(.footnote).foregroundStyle(Palette.muted)
                if assistant.status == .notEnabled { OpenSettingsButton().font(.footnote.weight(.semibold)) }
                if assistant.aiAvailable && assistant.breakdownsLeftToday == 0 {
                    Button("Get unlimited with Plus") { paywall = .breakdownLimit }
                        .font(.footnote.weight(.semibold))
                }
            }
        }
    }

    private var templateReason: String {
        switch assistant.status {
        case .available:
            return String(localized: "You've used today's free AI breakdowns, so these are ready-made steps.")
        case .notEnabled:
            return String(localized: "Ready-made steps. Turn on Apple Intelligence in Settings for steps made for this exact task.")
        case .notReady:
            return String(localized: "Ready-made steps for now. Apple Intelligence is still getting ready on this iPhone.")
        case .languageUnsupported:
            return String(localized: "Ready-made steps. Apple Intelligence doesn't speak this language yet.")
        case .deviceNotEligible:
            return String(localized: "Ready-made steps that work on any iPhone. Edit them to fit.")
        }
    }

    private func load() async {
        loading = true
        result = await assistant.breakdown(title, size: size)
        loading = false
    }
}
