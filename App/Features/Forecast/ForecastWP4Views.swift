import EponaKit
import SwiftUI

// WP4: filling the day's stock from the forecast, and the evening briefing's settings.

/// "למלא את המלאי מהתחזית" (`shop:manage`): the recommended quantities become that day's stock at
/// every branch, or at one, behind a confirmation; the forecast reloads after.
struct ForecastApplySection: View {
    @Environment(AppModel.self) private var app
    let forecast: ForecastModel
    @State private var model: ForecastApplyModel?
    @State private var branch: UUID?
    @State private var confirming: ApplyScope?

    enum ApplyScope: Hashable, Identifiable {
        case all
        case one(ForecastBranch)

        var id: String {
            switch self {
            case .all: "all"
            case .one(let b): b.id.uuidString
            }
        }
    }

    var body: some View {
        if app.session.capabilities.manageShop, ForecastApplyLogic.canApply(forecast.forecast) {
            let branches = ForecastApplyLogic.branches(forecast.forecast)
            Section {
                Button {
                    confirming = .all
                } label: {
                    Label("forecast.apply.all", systemImage: "shippingbox.and.arrow.backward")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glassProminent)
                .disabled(model?.busy ?? true)
                if branches.count > 1 {
                    Picker("forecast.apply.branch", selection: Binding(
                        get: { branch ?? branches.first?.id },
                        set: { branch = $0 })) {
                        ForEach(branches) { b in Text(verbatim: b.name).tag(UUID?.some(b.id)) }
                    }
                    Button("forecast.apply.one", systemImage: "storefront") {
                        let id = branch ?? branches.first?.id
                        if let chosen = branches.first(where: { $0.id == id }) { confirming = .one(chosen) }
                    }
                    .disabled(model?.busy ?? true)
                }
                status
            } header: {
                Text("forecast.apply.title")
            } footer: {
                Text("forecast.apply.hint")
            }
            .task {
                if model == nil { model = ForecastApplyModel(api: app.api) }
            }
            .onChange(of: forecast.day) { _, _ in model?.clear() }
            .confirmationDialog(Text("forecast.apply.confirmTitle"),
                                isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                                titleVisibility: .visible, presenting: confirming) { scope in
                Button("forecast.apply.confirm") { Task { await apply(scope) } }
                Button("action.cancel", role: .cancel) {}
            } message: { scope in
                switch scope {
                case .all: Text("forecast.apply.confirmAll")
                case .one(let b): Text("forecast.apply.confirmOne \(b.name)")
                }
            }
            .sensoryFeedback(.success, trigger: model?.updated ?? -1)
        }
    }

    @ViewBuilder
    private var status: some View {
        if let model {
            if model.busy {
                HStack(spacing: Space.s2) {
                    ProgressView().controlSize(.small)
                    Text("forecast.apply.working").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
            } else if let n = model.updated {
                Label("forecast.apply.done \(n)", systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.success)
            }
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear)
            }
        }
    }

    private func apply(_ scope: ApplyScope) async {
        guard let model else { return }
        let target: UUID?
        switch scope {
        case .all: target = nil
        case .one(let b): target = b.id
        }
        if await model.apply(day: forecast.day, branch: target) {
            await forecast.load()
        }
    }
}

/// "הגדרות הסיכום" (owners): send it or not, at what time, by push and/or a WhatsApp copy to the
/// owner's own number, and the AI insight of the day (one credit an evening).
struct BriefingSettingsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var model: BriefingSettingsModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model, model.loaded {
                    form(model)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(Text("briefing.settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { if await model?.save() == true { dismiss() } }
                    } label: {
                        if model?.saving == true { ProgressView() } else { Text("action.save") }
                    }
                    .disabled(!(model?.canSave ?? false))
                }
            }
        }
        .task {
            if model == nil {
                let m = BriefingSettingsModel(api: app.api)
                model = m
                await m.load()
            }
        }
        .sensoryFeedback(.success, trigger: model?.savedCount ?? 0)
    }

    @ViewBuilder
    private func form(_ model: BriefingSettingsModel) -> some View {
        @Bindable var model = model
        Form {
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) { Task { await model.load() } } }
            }
            Section {
                Toggle("briefing.settings.enabled", isOn: $model.draft.enabled)
                DatePicker("briefing.settings.time", selection: timeBinding($model.draft.minutes), displayedComponents: .hourAndMinute)
                    .disabled(!model.draft.enabled)
            }
            Section {
                Toggle("briefing.settings.push", isOn: $model.draft.push)
                Toggle(isOn: $model.draft.whatsapp) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("briefing.settings.whatsapp")
                        Text("briefing.settings.whatsappHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                }
                if model.draft.whatsapp {
                    TextField("briefing.settings.phone", text: $model.draft.phone)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .environment(\.layoutDirection, .leftToRight)
                    if !model.draft.valid {
                        Text("briefing.settings.phoneNeeded").font(.caption).foregroundStyle(BrandColor.warning)
                    }
                }
            } header: {
                Text("briefing.settings.channels")
            }
            .disabled(!model.draft.enabled)
            Section {
                Toggle("briefing.settings.aiInsight", isOn: $model.draft.aiInsight)
            } footer: {
                Text("briefing.settings.aiInsightHint")
            }
            .disabled(!model.draft.enabled)
        }
    }

    private func timeBinding(_ minutes: Binding<Int>) -> Binding<Date> {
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
}
