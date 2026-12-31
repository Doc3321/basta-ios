import EponaKit
import SwiftUI

// WP4 pieces for the Business hub screens: the "worth ~₪X" badge, re-fitting the learned
// factors, the full business backup, the broadcasts' opt-in list and sending rules, and the
// occasion calendar's actions.

// MARK: "worth ~₪X"

/// "שווה ~₪X" on a suggestion before acting (transfers, end-of-day deals), from the same
/// formulas as the nightly values. Nothing shows without an estimate, like the web.
struct WorthBadge: View {
    @Environment(\.fmt) private var fmt
    let agorot: Int?

    var body: some View {
        if let agorot {
            ToneBadge(text: Text("decisions.worth \(fmt.money(DecisionMath.rounded(agorot)))"),
                      tone: agorot < 0 ? .danger : .success)
                .accessibilityHint(Text("decisions.worthHint"))
        }
    }
}

// MARK: learned factors

/// "ללמוד מחדש" (`chain:manage`): learns the factors again from the latest days.
struct FactorsRefitButton: View {
    let model: FactorsModel
    @State private var done = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Button {
                Task { if await model.refit() { done += 1 } }
            } label: {
                HStack(spacing: Space.s2) {
                    if model.fitting {
                        ProgressView().controlSize(.small)
                    } else {
                        BrandIcon("arrow.triangle.2.circlepath")
                    }
                    Text("factors.refit")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.brandSecondary)
            .disabled(model.fitting)
            Text("factors.refitHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
        }
        .sensoryFeedback(.success, trigger: done)
    }
}

// MARK: the full business backup

/// "כל נתוני העסק" (owners): a zip of every table, after a fresh second factor; the file shows
/// in the list above when ready and opens in the share sheet.
struct BackupSection: View {
    @Environment(AppModel.self) private var app
    let exports: ExportsModel
    @State private var model: BackupModel?

    var body: some View {
        Section {
            if let model {
                Button {
                    Task { await model.start(exports: exports) }
                } label: {
                    HStack(spacing: Space.s2) {
                        if model.busy { ProgressView().controlSize(.small) } else { BrandIcon("archivebox") }
                        Text("exports.backup.button")
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.brandSecondary)
                .disabled(model.busy)
                if model.started {
                    Label("exports.backup.started", icon: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.success)
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } header: {
            Text("exports.backup.title")
        } footer: {
            Text("exports.backup.hint")
        }
        .task {
            if model == nil {
                model = BackupModel(api: app.api, hasPassword: app.session.me?.user.hasPassword ?? true,
                                    hasSms: app.session.hasSms)
            }
        }
        .sheet(isPresented: Binding(get: { model?.verify.asking ?? false }, set: { if !$0 { model?.verify.dismiss() } })) {
            if let model { ReverifySheet(step: model.verify) }
        }
        .sensoryFeedback(.success, trigger: model?.started ?? false)
    }
}

// MARK: broadcasts: who agreed to get updates

/// "מי הסכים לקבל עדכונים": every customer with their consent; record a consent (with how it
/// was given) or take it back (`clients:write`).
struct BroadcastOptInsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let onChange: () -> Void
    @State private var model: BroadcastOptInsModel?
    @State private var recording: BroadcastOptInRow?
    @State private var note = ""
    @State private var changed = 0

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    list(model)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(Text("broadcasts.optins.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .task {
            if model == nil { model = BroadcastOptInsModel(api: app.api) }
        }
        .sensoryFeedback(.success, trigger: changed)
        .sheet(item: $recording) { row in
            recordSheet(row)
        }
    }

    private var canSend: Bool { app.session.capabilities.permissions.contains("clients:write") }

    @ViewBuilder
    private func list(_ model: BroadcastOptInsModel) -> some View {
        @Bindable var model = model
        List {
            Section {
                Text("broadcasts.optins.body").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                Picker("broadcasts.optins.filter", selection: $model.filter) {
                    Text("broadcasts.optins.filter.all").tag(BroadcastOptInsModel.Filter.all)
                    Text("broadcasts.optins.status.opted_in").tag(BroadcastOptInsModel.Filter.optedIn)
                    Text("broadcasts.optins.status.none").tag(BroadcastOptInsModel.Filter.none)
                    Text("broadcasts.optins.status.opted_out").tag(BroadcastOptInsModel.Filter.optedOut)
                }
                .pickerStyle(.segmented)
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            Section {
                if model.loaded && model.rows.isEmpty {
                    EmptyState(title: "broadcasts.optins.emptyTitle", message: "broadcasts.optins.emptyBody", symbol: "person.2.slash")
                        .listRowBackground(Color.clear)
                } else if !model.loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                }
                ForEach(model.rows) { row in
                    optInRow(row, model: model)
                }
            }
        }
        .siteGround()
        .searchable(text: $model.query, prompt: Text("broadcasts.optins.search"))
        .refreshable { await model.load() }
        .task(id: "\(model.filter.rawValue)|\(model.query)") {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { await model.load() }
        }
    }

    private func optInRow(_ row: BroadcastOptInRow, model: BroadcastOptInsModel) -> some View {
        HStack(spacing: Space.s2) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.name).font(.body.weight(.semibold))
                HStack(spacing: Space.s2) {
                    if let at = row.consentedAt, row.status == .optedIn {
                        Text("broadcasts.optins.since \(fmt.dateTime(at))")
                    }
                    if !row.hasPhone { Text("broadcasts.optins.noPhone") }
                    if row.demo { Text("broadcasts.optins.demo") }
                }
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer()
            ToneBadge(text: Text(OptInCopy.status(row.status)), tone: OptInCopy.tone(row.status))
            if canSend {
                if model.busyID == row.clientId {
                    ProgressView().controlSize(.small)
                } else if row.status == .optedIn {
                    Button("broadcasts.optins.remove") {
                        Task { if await model.remove(row) { changed += 1; onChange() } }
                    }
                    .buttonStyle(.brandSecondary)
                    .controlSize(.small)
                    .disabled(model.busyID != nil)
                } else {
                    Button("broadcasts.optins.record") {
                        note = ""
                        recording = row
                    }
                    .buttonStyle(.brandSecondary)
                    .controlSize(.small)
                    .disabled(model.busyID != nil || !row.hasPhone)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func recordSheet(_ row: BroadcastOptInRow) -> some View {
        NavigationStack {
            Form {
                Section {
                    TextField("broadcasts.optins.notePlaceholder", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                        .onChange(of: note) { _, v in
                            if v.count > OptInLogic.noteLimit { note = String(v.prefix(OptInLogic.noteLimit)) }
                        }
                } header: {
                    Text("broadcasts.optins.noteLabel \(row.name)")
                } footer: {
                    Text("broadcasts.optins.noteHint")
                }
                if let problem = model?.problem {
                    Section { ProblemBanner(error: problem) }
                }
            }
            .siteGround()
            .navigationTitle(Text("broadcasts.optins.record"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { recording = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") {
                        Task {
                            guard let model else { return }
                            if await model.record(row, note: note) {
                                changed += 1
                                recording = nil
                                onChange()
                            }
                        }
                    }
                    .disabled(OptInLogic.note(note) == nil || model?.busyID != nil)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

enum OptInCopy {
    static func status(_ s: BroadcastOptInStatus) -> LocalizedStringResource {
        switch s {
        case .optedIn: "broadcasts.optins.status.opted_in"
        case .optedOut: "broadcasts.optins.status.opted_out"
        case .none, .unknown: "broadcasts.optins.status.none"
        }
    }

    static func tone(_ s: BroadcastOptInStatus) -> Tone {
        switch s {
        case .optedIn: .success
        case .optedOut: .warning
        case .none, .unknown: .neutral
        }
    }
}

// MARK: broadcasts: the sending rules

/// "כללי שליחה": Shabbat by sunset / fixed times / off, holidays, the SMS fallback. Saved on each
/// change (after a short pause), like the web; read-only without `settings:manage`.
struct BroadcastSettingsSection: View {
    @Environment(AppModel.self) private var app
    let broadcasts: BroadcastsModel
    @State private var model: BroadcastSettingsModel?

    var body: some View {
        let canManage = app.session.capabilities.permissions.contains("settings:manage")
        Section {
            if let model {
                fields(model, canManage: canManage)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } header: {
            Text("broadcasts.settings.title")
        } footer: {
            Text("broadcasts.settings.quiet")
        }
        .task {
            if model == nil { model = BroadcastSettingsModel(api: app.api, settings: broadcasts.setup?.settings) }
        }
        .onChange(of: broadcasts.setup?.settings) { _, s in model?.sync(s) }
    }

    @ViewBuilder
    private func fields(_ model: BroadcastSettingsModel, canManage: Bool) -> some View {
        @Bindable var model = model
        Text("broadcasts.settings.body")
            .font(.footnote)
            .foregroundStyle(BrandColor.inkMuted)
            .task(id: model.draft) {
                guard canManage, model.dirty else { return }
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                if await model.save() { await broadcasts.load() }
            }
            .sensoryFeedback(.success, trigger: model.savedCount)
        Picker("broadcasts.settings.shabbat", selection: $model.draft.mode) {
            Text("broadcasts.settings.mode.sunset").tag(ShabbatMode.sunset)
            Text("broadcasts.settings.mode.fixed").tag(ShabbatMode.fixed)
            Text("broadcasts.settings.mode.off").tag(ShabbatMode.off)
        }
        .pickerStyle(.segmented)
        .disabled(!canManage)
        Text(SettingsCopy.modeHint(model.draft.mode)).font(.caption).foregroundStyle(BrandColor.inkMuted)
        if model.draft.mode == .fixed {
            DatePicker("broadcasts.settings.friday", selection: minuteBinding($model.draft.fridayMinutes), displayedComponents: .hourAndMinute)
                .disabled(!canManage)
            DatePicker("broadcasts.settings.saturday", selection: minuteBinding($model.draft.saturdayMinutes), displayedComponents: .hourAndMinute)
                .disabled(!canManage)
        }
        Toggle("broadcasts.settings.holidays", isOn: $model.draft.holidays)
            .disabled(!canManage)
        Toggle(isOn: $model.draft.smsFallback) {
            VStack(alignment: .leading, spacing: 2) {
                Text("broadcasts.settings.sms")
                Text("broadcasts.settings.smsHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .disabled(!canManage)
        if model.saving {
            HStack(spacing: Space.s2) {
                ProgressView().controlSize(.small)
                Text("broadcasts.settings.saving").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
        }
        if let problem = model.problem {
            ProblemBanner(error: problem).listRowBackground(Color.clear)
        }
    }

    private func minuteBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: {
                let m = minutes.wrappedValue
                return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            })
    }

    private enum SettingsCopy {
        static func modeHint(_ mode: ShabbatMode) -> LocalizedStringKey {
            switch mode {
            case .sunset: "broadcasts.settings.modeHint.sunset"
            case .fixed: "broadcasts.settings.modeHint.fixed"
            case .off: "broadcasts.settings.modeHint.off"
            }
        }
    }
}

// MARK: the occasion calendar's actions

/// A campaign's own actions, native: a message opens the composer, pre-orders open the
/// pre-orders screen. The landing page action belongs to the web's growth area (not in this
/// app), so it isn't offered.
struct CampaignActionsRow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let campaign: CampaignOut
    let broadcasts: BroadcastsModel
    let compose: () -> Void

    var body: some View {
        let caps = app.session.capabilities
        let canSend = caps.permissions.contains("clients:write")
        let entries = BusinessHub.entries(caps, features: app.scope?.hub.features)
        let preorders = CampaignActionLogic.showsPreorders(campaign, entries: entries)
        HStack(spacing: Space.s2) {
            if canSend && campaign.actions.contains(where: { $0.kind == .broadcast }) {
                Button("campaigns.message", systemImage: "megaphone") {
                    broadcasts.reset()
                    broadcasts.start(occasion: campaign.key, name: campaign.name(fmt.locale))
                    compose()
                }
                .buttonStyle(.brandPrimary)
            }
            if canSend && preorders {
                NavigationLink(value: HubEntry.preorders) {
                    Label("campaigns.preorders", icon: "bag")
                }
                .buttonStyle(.brandSecondary)
            }
        }
        .controlSize(.small)
    }
}

enum CampaignActionLogic {
    /// Pre-orders show when the calendar offers them and the person has the pre-orders screen.
    static func showsPreorders(_ c: CampaignOut, entries: [HubEntry]) -> Bool {
        c.actions.contains { $0.kind == .preorders } && entries.contains(.preorders)
    }
}
