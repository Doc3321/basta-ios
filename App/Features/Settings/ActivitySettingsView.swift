import EponaKit
import SwiftUI

/// "אפליקציות פעילות" (the web's `/settings/activity`, `ActivitySettings.tsx`, `settings:manage`):
/// which activity apps the business's clients may connect in their app, and the daily steps
/// goal they start with.
struct ActivitySettingsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: ActivitySettingsModel?

    var body: some View {
        Group {
            if !app.session.capabilities.permissions.contains("settings:manage") {
                EmptyState(title: "settings.activity.title", message: "settings.activity.noAccess", symbol: "lock")
            } else if let model {
                ActivitySettingsView(model: model)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(Text("settings.activity.title"))
        .task {
            guard app.session.capabilities.permissions.contains("settings:manage") else { return }
            if model == nil { model = ActivitySettingsModel(api: app.api) }
            await model?.load()
        }
    }
}

struct ActivitySettingsView: View {
    @Bindable var model: ActivitySettingsModel

    var body: some View {
        Form {
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) { Task { await model.load() } } }
                    .listRowBackground(Color.clear)
            }
            if let settings = model.settings {
                Section {
                    Text("settings.activity.intro").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                }
                .listRowBackground(Color.clear)
                Section {
                    TextField("settings.activity.defaultGoal", text: $model.goal.numberInput())
                        .keyboardType(.numberPad)
                        .monospacedDigit()
                    if model.goalInvalid {
                        Text("settings.activity.goalInvalid").font(.caption).foregroundStyle(BrandColor.danger)
                    }
                } header: {
                    Text("settings.activity.defaultGoal")
                } footer: {
                    Text("settings.activity.defaultGoalHint")
                }
                Section("settings.activity.apps") {
                    if settings.providers.isEmpty {
                        Text("settings.activity.noApps").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(settings.providers) { p in providerRow(p) }
                }
                if model.saved {
                    Section { NoticeBannerText(text: Text("settings.activity.saved")) }
                        .listRowBackground(Color.clear)
                }
            } else if model.problem == nil {
                Section { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .refreshable { await model.load() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await model.save() }
                } label: {
                    if model.saving { ProgressView() } else { Text("settings.activity.save") }
                }
                .disabled(!model.canSave)
            }
        }
        .sensoryFeedback(.success, trigger: model.saved) { _, new in new }
    }

    private func providerRow(_ p: ActivityProviderOut) -> some View {
        Toggle(isOn: Binding(get: { model.offered(p.key) }, set: { model.setOffered(p.key, $0) })) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: p.name).font(.body.weight(.semibold))
                Text("settings.activity.connected \(model.connected(p.key))")
                    .font(.caption).foregroundStyle(BrandColor.inkMuted)
                ToneBadge(text: Text(Self.availability(p.availability)), tone: ActivityRules.tone(p.availability))
            }
        }
    }

    static func availability(_ value: String) -> LocalizedStringResource {
        switch value {
        case "demo": "settings.activity.availability.demo"
        case "coming_soon": "settings.activity.availability.comingSoon"
        case "native_only": "settings.activity.availability.nativeOnly"
        default: "settings.activity.availability.available"
        }
    }
}
