import EponaKit
import SwiftUI

// "הגדרות דוכנים" (`ops:manage`; the web's `/ops/settings` = `OpsSettings.tsx`): discount
// reasons and the maximum discount per role, alerts, stock colours and the unit's name, smart
// transfers, stand presence (off by default, with its guardrails said on the screen), the daily
// target, bonuses and the leaderboard; "יעדים יומיים" (`GoalSettingsScreen`) is linked from here.
// Everything is saved with one "שמירה" (the API replaces the whole settings object).

struct OpsSettingsScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { OpsSettingsHost(api: app.api) }
}

private struct OpsSettingsHost: View {
    @State private var model: OpsSettingsModel

    init(api: APIClient) { _model = State(initialValue: OpsSettingsModel(api: api)) }

    var body: some View { OpsSettingsView(model: model) }
}

struct OpsSettingsView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: OpsSettingsModel

    var body: some View {
        Form {
            if model.notice {
                NoticeBanner(text: "control.settings.saved")
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .task {
                        try? await Task.sleep(for: .seconds(3))
                        model.notice = false
                    }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if model.saved != nil {
                Section {
                    NavigationLink {
                        ActiveHoursScreen()
                    } label: {
                        Label("activeHours.title", systemImage: "clock")
                    }
                } footer: {
                    Text("activeHours.subtitle")
                }
                reasons
                limits
                alerts
                colours
                presence
                team
                Section {
                    NavigationLink {
                        GoalSettingsScreen()
                    } label: {
                        Label("goals.title", systemImage: "target")
                    }
                } footer: {
                    Text("goals.settingsHint")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("control.settings.title"))
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.saved == nil && model.problem == nil { ProgressView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.saved != nil {
                VStack(spacing: Space.s2) {
                    if let issue = model.issue {
                        Label(Self.issue(issue), systemImage: "exclamationmark.circle")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(BrandColor.danger)
                            .padding(.horizontal, Space.s4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    SettingsSaveBar(busy: model.busy, enabled: model.dirty && !model.busy) {
                        Task { await model.save() }
                    }
                }
            }
        }
        .sensoryFeedback(.success, trigger: model.notice) { _, new in new }
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    // MARK: discount reasons

    private var reasons: some View {
        Section {
            ForEach(model.reasons) { r in
                VStack(alignment: .leading, spacing: Space.s2) {
                    HStack(spacing: Space.s2) {
                        TextField("control.settings.reasonHe", text: Binding(
                            get: { r.he }, set: { model.updateReason(r.key, he: $0) }))
                            .font(.body.weight(.semibold))
                        Button(role: .destructive) {
                            model.removeReason(r.key)
                        } label: {
                            Image(systemName: "trash").frame(width: 44, height: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("control.settings.removeReason"))
                    }
                    TextField("control.settings.reasonEn", text: Binding(
                        get: { r.en ?? "" }, set: { model.updateReason(r.key, en: $0) }))
                        .font(.subheadline)
                        .environment(\.layoutDirection, .leftToRight)
                    Toggle("control.settings.noteRequired", isOn: Binding(
                        get: { r.noteRequired ?? false }, set: { model.updateReason(r.key, noteRequired: $0) }))
                        .font(.subheadline)
                    Toggle("control.settings.noLimit", isOn: Binding(
                        get: { r.noLimit ?? false }, set: { model.updateReason(r.key, noLimit: $0) }))
                        .font(.subheadline)
                }
                .padding(.vertical, Space.s1)
            }
            if model.reasons.count < 20 {
                Button {
                    model.addReason()
                } label: {
                    Label("control.settings.addReason", systemImage: "plus.circle")
                }
            }
        } header: {
            Text("control.settings.reasonsTitle")
        } footer: {
            Text("control.settings.reasonsHint")
        }
    }

    private var limits: some View {
        Section {
            ForEach(OpsSettingsLogic.roles, id: \.self) { role in
                Stepper(value: Binding(get: { model.maxPct(role) }, set: { model.setMaxPct(role, $0) }), in: 0...100, step: 5) {
                    HStack {
                        Text(Self.role(role))
                        Spacer()
                        Text(verbatim: Bidi.ltr("\(model.maxPct(role))%")).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
        } header: {
            Text("control.settings.limitsTitle")
        } footer: {
            Text("control.settings.limitsHint")
        }
    }

    // MARK: alerts

    private var alerts: some View {
        Section {
            intStepper("control.settings.alertCount", \.discountAlertCount, 6, 1...100)
            Stepper(value: int(\.discountAlertPct, 30), in: 1...100, step: 5) {
                HStack {
                    Text("control.settings.alertPct")
                    Spacer()
                    Text(verbatim: Bidi.ltr("\(model.draft.discountAlertPct ?? 30)%")).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                }
            }
            intStepper("control.settings.missingUnits", \.missingAlertUnits, 1, 1...1000)
            moneyField("control.settings.cashGap", text: $model.gapText)
            if model.issue == .cashGap { invalidMoney }
            Toggle("control.settings.whatsapp", isOn: bool(\.whatsappAlerts, true))
        } header: {
            Text("control.settings.alertsTitle")
        }
    }

    // MARK: stock colours, the unit, transfers

    private var colours: some View {
        Section {
            Stepper(value: int(\.statusGreenPct, 40), in: 2...95) {
                HStack {
                    Circle().fill(BrandColor.success).frame(width: 10, height: 10).accessibilityHidden(true)
                    Text("control.settings.greenPct")
                    Spacer()
                    Text(verbatim: Bidi.ltr("\(model.draft.statusGreenPct ?? 40)%")).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                }
            }
            Stepper(value: int(\.statusRedPct, 15), in: 0...90) {
                HStack {
                    Circle().fill(BrandColor.danger).frame(width: 10, height: 10).accessibilityHidden(true)
                    Text("control.settings.redPct")
                    Spacer()
                    Text(verbatim: Bidi.ltr("\(model.draft.statusRedPct ?? 15)%")).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                }
            }
            if model.issue == .thresholds {
                Label("control.settings.thresholdsInvalid", systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(BrandColor.danger)
            }
            intStepper("control.settings.redUnits", \.statusRedUnits, 3, 0...1000)
            TextField("control.settings.unitHe", text: string(\.unitHe))
            TextField("control.settings.unitEn", text: string(\.unitEn))
                .environment(\.layoutDirection, .leftToRight)
            Stepper(value: int(\.transferExpiryMinutes, 120), in: 10...1440, step: 10) {
                HStack {
                    Text("control.settings.transferExpiry")
                    Spacer()
                    Text("control.settings.minutes \(model.draft.transferExpiryMinutes ?? 120)").monospacedDigit()
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
            Toggle(isOn: bool(\.autoTransfers, true)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("control.settings.autoTransfers")
                    Text("control.settings.autoTransfersHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
            }
        } header: {
            Text("control.settings.statusTitle")
        } footer: {
            Text("control.settings.statusHint")
        }
    }

    // MARK: stand presence

    private var presence: some View {
        Section {
            Toggle("control.settings.presenceOn", isOn: bool(\.presenceEnabled, false))
            let on = model.draft.presenceEnabled ?? false
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack {
                    Text("control.settings.presenceRadius")
                    Spacer()
                    Text("control.settings.meters \(model.draft.presenceRadiusM ?? 150)").monospacedDigit()
                        .foregroundStyle(BrandColor.inkMuted)
                }
                Slider(value: double(\.presenceRadiusM, 150), in: 50...1000, step: 10)
                    .accessibilityLabel(Text("control.settings.presenceRadius"))
                    .accessibilityValue(Text("control.settings.meters \(model.draft.presenceRadiusM ?? 150)"))
                Text("control.settings.presenceRadiusHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            .disabled(!on)
            .opacity(on ? 1 : 0.5)
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack {
                    Text("control.settings.presenceGrace")
                    Spacer()
                    Text("control.settings.minutes \(model.draft.presenceGraceMin ?? 15)").monospacedDigit()
                        .foregroundStyle(BrandColor.inkMuted)
                }
                Slider(value: double(\.presenceGraceMin, 15), in: 5...60, step: 5)
                    .accessibilityLabel(Text("control.settings.presenceGrace"))
                    .accessibilityValue(Text("control.settings.minutes \(model.draft.presenceGraceMin ?? 15)"))
                Text("control.settings.presenceGraceHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            .disabled(!on)
            .opacity(on ? 1 : 0.5)
        } header: {
            Text("control.settings.presenceTitle")
        } footer: {
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("control.settings.presenceHint")
                Text("control.settings.presenceGuardrails")
            }
        }
    }

    // MARK: target, leaderboard, bonuses

    private var team: some View {
        Section {
            moneyField("control.settings.target", text: $model.targetText)
            if model.issue == .target { invalidMoney }
            Picker("control.settings.mode", selection: Binding(
                get: { model.draft.leaderboardMode ?? "named" },
                set: { model.draft.leaderboardMode = $0 })) {
                Text("control.settings.named").tag("named")
                Text("control.settings.anonymous").tag("anonymous")
            }
            ForEach(Array(model.bonuses.enumerated()), id: \.offset) { index, rule in
                bonusRow(index, rule)
            }
            if model.bonuses.count < 10 {
                Button {
                    model.addBonus()
                } label: {
                    Label("control.settings.addBonus", systemImage: "plus.circle")
                }
            }
        } header: {
            Text("control.settings.teamTitle")
        } footer: {
            Text("control.settings.targetHint")
        }
    }

    private func bonusRow(_ index: Int, _ rule: BonusRule) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Picker("control.settings.bonusKind", selection: Binding(
                    get: { rule.kind },
                    set: { kind in model.updateBonus(at: index) { $0 = OpsSettingsLogic.withKind($0, kind) } })) {
                    ForEach(OpsSettingsLogic.bonusKinds, id: \.self) { k in
                        Text(Self.bonusKind(k)).tag(k)
                    }
                }
                Button(role: .destructive) {
                    model.removeBonus(at: index)
                } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("control.settings.removeBonus"))
            }
            if rule.kind == "over_target" {
                Stepper(value: Binding(
                    get: { (rule.pctBps ?? 0) / 100 },
                    set: { v in model.updateBonus(at: index) { $0.pctBps = v * 100 } }), in: 0...100) {
                    HStack {
                        Text("control.settings.bonusPct")
                        Spacer()
                        Text(verbatim: Bidi.ltr("\((rule.pctBps ?? 0) / 100)%")).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                    }
                }
            } else {
                Stepper(value: Binding(
                    get: { (rule.amountAgorot ?? 0) / 100 },
                    set: { v in model.updateBonus(at: index) { $0.amountAgorot = v * 100 } }), in: 0...100_000, step: 10) {
                    HStack {
                        Text("control.settings.bonusAmount")
                        Spacer()
                        Text(verbatim: fmt.money(rule.amountAgorot ?? 0)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
            if rule.kind == "streak" {
                Stepper(value: Binding(
                    get: { rule.days ?? 5 },
                    set: { v in model.updateBonus(at: index) { $0.days = v } }), in: 1...60) {
                    HStack {
                        Text("control.settings.bonusDays")
                        Spacer()
                        Text(verbatim: String(rule.days ?? 5)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
        }
        .padding(.vertical, Space.s1)
    }

    // MARK: pieces

    private var invalidMoney: some View {
        Label("control.settings.moneyInvalid", systemImage: "exclamationmark.circle")
            .font(.footnote)
            .foregroundStyle(BrandColor.danger)
    }

    private func moneyField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        LabeledContent(title) {
            HStack(spacing: Space.s1) {
                TextField(title, text: text, prompt: Text(verbatim: "0"))
                    .keyboardType(.decimalPad)
                    .ltrInput(.trailing)
                    .frame(maxWidth: 120)
                Text(verbatim: "₪").foregroundStyle(BrandColor.inkMuted)
            }
        }
    }

    private func intStepper(_ title: LocalizedStringKey, _ path: WritableKeyPath<StallOpsSettingsIO, Int?>, _ fallback: Int,
                            _ range: ClosedRange<Int>) -> some View {
        Stepper(value: int(path, fallback), in: range) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: String(model.draft[keyPath: path] ?? fallback)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
            }
        }
    }

    private func int(_ path: WritableKeyPath<StallOpsSettingsIO, Int?>, _ fallback: Int) -> Binding<Int> {
        Binding(get: { model.draft[keyPath: path] ?? fallback }, set: { model.draft[keyPath: path] = $0 })
    }

    private func double(_ path: WritableKeyPath<StallOpsSettingsIO, Int?>, _ fallback: Int) -> Binding<Double> {
        Binding(get: { Double(model.draft[keyPath: path] ?? fallback) },
                set: { model.draft[keyPath: path] = Int($0.rounded()) })
    }

    private func bool(_ path: WritableKeyPath<StallOpsSettingsIO, Bool?>, _ fallback: Bool) -> Binding<Bool> {
        Binding(get: { model.draft[keyPath: path] ?? fallback }, set: { model.draft[keyPath: path] = $0 })
    }

    private func string(_ path: WritableKeyPath<StallOpsSettingsIO, String?>) -> Binding<String> {
        Binding(get: { model.draft[keyPath: path] ?? "" }, set: { model.draft[keyPath: path] = $0 })
    }

    // MARK: copy

    static func role(_ role: String) -> LocalizedStringKey {
        switch role {
        case "shift_manager": "control.settings.role.shiftManager"
        case "branch_manager": "control.settings.role.branchManager"
        case "manager": "control.settings.role.manager"
        default: "control.settings.role.employee"
        }
    }

    static func bonusKind(_ kind: String) -> LocalizedStringKey {
        switch kind {
        case "over_target": "control.settings.bonus.overTarget"
        case "streak": "control.settings.bonus.streak"
        default: "control.settings.bonus.topWeek"
        }
    }

    static func issue(_ issue: OpsSettingsLogic.Issue) -> LocalizedStringKey {
        switch issue {
        case .reasonName: "control.settings.reasonNameMissing"
        case .thresholds: "control.settings.thresholdsInvalid"
        case .target, .cashGap: "control.settings.moneyInvalid"
        }
    }
}
