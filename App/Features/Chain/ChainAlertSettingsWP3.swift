import EponaKit
import SwiftUI

// The chain alerts' settings (the web's `ChainAlerts.tsx::SettingsCard`): each rule on or off
// with its threshold, and push. `chain:manage` edits, everyone else reads.

struct ChainAlertSettingsScreen: View {
    @Environment(AppModel.self) private var app
    let canManage: Bool

    var body: some View { ChainAlertSettingsHost(api: app.api, canManage: canManage) }
}

private struct ChainAlertSettingsHost: View {
    @State private var model: ChainAlertSettingsModel
    let canManage: Bool

    init(api: APIClient, canManage: Bool) {
        _model = State(initialValue: ChainAlertSettingsModel(api: api))
        self.canManage = canManage
    }

    var body: some View { ChainAlertSettingsView(model: model, canManage: canManage) }
}

struct ChainAlertSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: ChainAlertSettingsModel
    let canManage: Bool

    var body: some View {
        SitePage(title: Text("alerts.settings.title")) {
            SiteSections {
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                if model.draft != nil {
                    Section {
                        Text("alerts.settings.subtitle").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(ChainAlertRule.allCases) { rule in
                        ruleSection(rule)
                    }
                    Section {
                        Toggle("alerts.settings.push", isOn: pushBinding)
                    } footer: {
                        if !canManage { Text("alerts.settings.readOnly") }
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120).sitePlain()
                }
            }
        }
        .disabled(!canManage && model.draft != nil)
        .toolbar {
            if canManage {
                ToolbarItem(placement: .confirmationAction) {
                    Button("alerts.settings.save") {
                        Task { if await model.save() { dismiss() } }
                    }
                    .disabled(model.draft == nil || model.busy)
                }
            }
        }
        .sensoryFeedback(.success, trigger: model.saved)
        .task { if model.draft == nil { await model.load() } }
    }

    @ViewBuilder
    private func ruleSection(_ rule: ChainAlertRule) -> some View {
        let on = model.draft?.isOn(rule) ?? true
        Section {
            Toggle(isOn: ruleBinding(rule)) { Text(Self.title(rule)) }
            if on { extra(rule) }
        }
    }

    @ViewBuilder
    private func extra(_ rule: ChainAlertRule) -> some View {
        switch rule {
        case .noOpenShift:
            Stepper(value: int(\.openGraceMinutes, 30), in: 5...180, step: 5) {
                Text("alerts.settings.grace \(model.draft?.openGraceMinutes ?? 30)")
            }
        case .cashDiscrepancy:
            Stepper(value: shekels, in: 0...10_000, step: 10) {
                Text("alerts.settings.cash \((model.draft?.cashThresholdAgorot ?? 5000) / 100)")
            }
        case .soldOutEarly:
            DatePicker("alerts.settings.soldOutBefore", selection: time(\.soldOutBeforeMinute, 720), displayedComponents: .hourAndMinute)
                .environment(\.timeZone, JerusalemTime.zone)
        case .salesDrop:
            Stepper(value: int(\.salesDropPct, 30), in: 5...90, step: 5) {
                Text("alerts.settings.dropPct \(model.draft?.salesDropPct ?? 30)")
            }
            DatePicker("alerts.settings.checkAt", selection: time(\.salesCheckMinute, 780), displayedComponents: .hourAndMinute)
                .environment(\.timeZone, JerusalemTime.zone)
        case .highVoids:
            Stepper(value: int(\.voidsThreshold, 3), in: 1...50) {
                Text("alerts.settings.voids \(model.draft?.voidsThreshold ?? 3)")
            }
        case .orderLate:
            Stepper(value: int(\.orderLeadMinutes, 15), in: 5...120, step: 5) {
                Text("alerts.settings.lead \(model.draft?.orderLeadMinutes ?? 15)")
            }
        }
    }

    static func title(_ rule: ChainAlertRule) -> LocalizedStringResource {
        switch rule {
        case .noOpenShift: "alerts.settings.rule.noOpenShift"
        case .cashDiscrepancy: "alerts.settings.rule.cashDiscrepancy"
        case .soldOutEarly: "alerts.settings.rule.soldOutEarly"
        case .salesDrop: "alerts.settings.rule.salesDrop"
        case .highVoids: "alerts.settings.rule.highVoids"
        case .orderLate: "alerts.settings.rule.orderLate"
        }
    }

    // Bindings into the draft

    private func ruleBinding(_ rule: ChainAlertRule) -> Binding<Bool> {
        Binding<Bool>(
            get: { model.draft?.isOn(rule) ?? true },
            set: { value in model.draft?.set(rule, on: value) }
        )
    }

    private var pushBinding: Binding<Bool> {
        Binding<Bool>(
            get: { model.draft?.push ?? true },
            set: { value in model.draft?.push = value }
        )
    }

    private func int(_ key: WritableKeyPath<AlertSettingsIO, Int?>, _ fallback: Int) -> Binding<Int> {
        Binding<Int>(
            get: { model.draft?[keyPath: key] ?? fallback },
            set: { value in model.draft?[keyPath: key] = value }
        )
    }

    /// The cash threshold in whole shekels (stored in agorot).
    private var shekels: Binding<Int> {
        Binding<Int>(
            get: { (model.draft?.cashThresholdAgorot ?? 5000) / 100 },
            set: { value in model.draft?.cashThresholdAgorot = value * 100 }
        )
    }

    private func time(_ key: WritableKeyPath<AlertSettingsIO, Int?>, _ fallback: Int) -> Binding<Date> {
        Binding<Date>(
            get: { StandTime.date(model.draft?[keyPath: key] ?? fallback) },
            set: { date in model.draft?[keyPath: key] = StandTime.minutes(date, closing: false) }
        )
    }
}

/// "Run now" in the alerts list's menu (`chain:manage`): runs the rules, then the list reloads.
struct ChainAlertsRunButton: View {
    @Environment(AppModel.self) private var app
    let alerts: AlertsModel
    @State private var runner: ChainAlertSettingsModel?

    var body: some View {
        Button("alerts.runNow", systemImage: "arrow.clockwise.circle") {
            Task {
                let r = runner ?? ChainAlertSettingsModel(api: app.api)
                runner = r
                if await r.runNow() {
                    await alerts.load()
                } else if let problem = r.problem {
                    alerts.problem = problem
                }
            }
        }
        .disabled(runner?.running == true)
    }
}
