import EponaKit
import SwiftUI

/// "בניית האפליקציה" (`AppBuilder.tsx`, `LayoutPresets.tsx`, `TabNameSheet.tsx`): the client
/// app's layout presets, the business's features in order (drag to reorder), on/off, where each
/// shows (office, clients or both) and its name in the client tab bar. Every office member sees
/// it; only the owner changes it. Custom features, the business type and the AI studio stay on
/// the web.
struct AppBuilderScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { AppBuilderHost(api: app.api, isOwner: app.session.capabilities.isOwner) }
}

private struct AppBuilderHost: View {
    @State private var model: AppBuilderModel

    init(api: APIClient, isOwner: Bool) { _model = State(initialValue: AppBuilderModel(api: api, isOwner: isOwner)) }

    var body: some View { AppBuilderView(model: model) }
}

private struct AppBuilderView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: AppBuilderModel
    @State private var renaming: AppFeatureOut?

    private var english: Bool { fmt.locale == .en }

    var body: some View {
        List {
            if let notice = model.notice {
                PresenceNotice(text: Self.text(notice)) { model.notice = nil }
                    .id(notice)
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if !model.isOwner {
                Label("settings.appBuilder.readOnly", icon: "eye")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            if !model.presets.isEmpty { presets }
            if model.loaded { features }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("settings.appBuilder.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.isOwner && model.loaded {
                ToolbarItem(placement: .primaryAction) { EditButton() }
            }
        }
        .overlay {
            if !model.loaded && model.problem == nil { ProgressView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.isOwner && model.dirty { saveBar }
        }
        .sheet(item: $renaming) { feature in
            TabNameSheet(model: model, feature: feature, english: english) { renaming = nil }
        }
        .sensoryFeedback(.success, trigger: model.notice) { _, new in new != nil }
        .refreshable { await model.load() }
        .task { if !model.loaded { await model.load() } }
    }

    private static func text(_ notice: AppBuilderModel.Notice) -> Text {
        switch notice {
        case .saved: Text("settings.appBuilder.saved")
        case .presetApplied(let key): Text(PresetCopy.applied(key))
        case .tabSaved: Text("settings.appBuilder.tabSaved")
        }
    }

    // MARK: layout presets

    private var presets: some View {
        Section {
            ForEach(model.presets) { preset in
                PresetRow(preset: preset, english: english, canApply: model.isOwner,
                          applying: model.applying == preset.key, disabled: model.applying != nil) {
                    Task { await model.apply(preset: preset.key) }
                }
            }
        } header: {
            Text("settings.appBuilder.layoutTitle")
        } footer: {
            Text("settings.appBuilder.layoutBody")
        }
    }

    // MARK: features

    private var features: some View {
        Section {
            ForEach(model.rows) { feature in
                FeatureRow(
                    feature: feature, english: english, isOwner: model.isOwner,
                    enabled: Binding(get: { model.enabled[feature.key] ?? feature.enabled },
                                     set: { model.setEnabled(feature.key, $0) }),
                    placement: Binding(get: { model.placement[feature.key] ?? feature.placement },
                                       set: { model.setPlacement(feature.key, $0) }),
                    rename: { renaming = feature })
            }
            .onMove { from, to in model.move(from: from, to: to) }
            .moveDisabled(!model.isOwner)
        } header: {
            Text("settings.appBuilder.count \(model.enabledCount) \(model.order.count)")
        } footer: {
            Text("settings.appBuilder.subtitle")
        }
    }

    private var saveBar: some View {
        HStack(spacing: Space.s3) {
            Button("settings.appBuilder.reset") { model.undo() }
                .buttonStyle(.brandSecondary)
                .disabled(model.saving)
            Button {
                Task { await model.save() }
            } label: {
                HStack(spacing: Space.s2) {
                    if model.saving { ProgressView() }
                    Text("settings.appBuilder.save").lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.brandPrimary)
            .disabled(model.saving)
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .brandSurface(.regular, in: .rect(cornerRadius: Radius.lg))
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s2)
    }
}

/// Names of the presets (`hub.layout.<key>.*`); an unknown preset shows its key.
enum PresetCopy {
    static func name(_ key: String) -> LocalizedStringResource {
        switch key {
        case "classic": "settings.appBuilder.classicName"
        case "standard": "settings.appBuilder.standardName"
        case "shop": "settings.appBuilder.shopName"
        default: LocalizedStringResource(stringLiteral: key)
        }
    }

    static func body(_ key: String) -> LocalizedStringResource? {
        switch key {
        case "classic": "settings.appBuilder.classicBody"
        case "standard": "settings.appBuilder.standardBody"
        case "shop": "settings.appBuilder.shopBody"
        default: nil
        }
    }

    static func apply(_ key: String) -> LocalizedStringResource {
        switch key {
        case "classic": "settings.appBuilder.classicApply"
        case "standard": "settings.appBuilder.standardApply"
        case "shop": "settings.appBuilder.shopApply"
        default: "settings.appBuilder.applyGeneric"
        }
    }

    static func applied(_ key: String) -> LocalizedStringResource {
        switch key {
        case "classic": "settings.appBuilder.classicApplied"
        case "standard": "settings.appBuilder.standardApplied"
        case "shop": "settings.appBuilder.shopApplied"
        default: "settings.appBuilder.saved"
        }
    }
}

private struct PresetRow: View {
    let preset: LayoutPresetOut
    let english: Bool
    let canApply: Bool
    let applying: Bool
    let disabled: Bool
    let apply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Text(PresetCopy.name(preset.key)).font(.headline).foregroundStyle(BrandColor.ink)
                if preset.active {
                    Text("settings.appBuilder.current")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, Space.s2)
                        .padding(.vertical, 2)
                        .background(BrandColor.meadowSoft, in: .capsule)
                }
            }
            if let body = PresetCopy.body(preset.key) {
                Text(body).font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            if !preset.tabs.isEmpty {
                Text(verbatim: tabs).font(.caption).foregroundStyle(BrandColor.inkMuted)
                    .accessibilityLabel(Text("settings.appBuilder.tabsLabel \(tabs)"))
            }
            if preset.active {
                Label("settings.appBuilder.inUse", icon: "checkmark")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            } else if canApply {
                Button(action: apply) {
                    HStack(spacing: Space.s2) {
                        if applying { ProgressView() }
                        Text(PresetCopy.apply(preset.key))
                    }
                }
                .buttonStyle(.brandSecondary)
                .disabled(disabled)
            }
        }
        .padding(.vertical, Space.s1)
    }

    private var tabs: String {
        let home = String(localized: "settings.appBuilder.home")
        let names = preset.tabs.map { english ? $0.labelEn : $0.labelHe }
        return ([home] + names).joined(separator: " · ")
    }
}

private struct FeatureRow: View {
    let feature: AppFeatureOut
    let english: Bool
    let isOwner: Bool
    @Binding var enabled: Bool
    @Binding var placement: FeaturePlacement
    let rename: () -> Void

    var body: some View {
        let name = AppBuilderRules.label(feature, english: english)
        let tab = AppBuilderRules.tabLabel(feature, english: english)
        let client = AppBuilderRules.canShowInClient(feature.key)
        VStack(alignment: .leading, spacing: Space.s2) {
            Toggle(isOn: $enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Space.s2) {
                        Text(verbatim: name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                        if AppBuilderRules.isCustom(feature.key) {
                            badge(Text("settings.appBuilder.custom"), fill: BrandColor.gallopSoft)
                        }
                    }
                    if tab != name {
                        Text("settings.appBuilder.tabNamed \(tab)").font(.caption).foregroundStyle(BrandColor.meadow)
                    }
                    if let desc = english ? feature.descriptionEn : feature.descriptionHe, !desc.isEmpty {
                        Text(verbatim: desc).font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
            .disabled(!isOwner)
            .accessibilityLabel(Text("settings.appBuilder.showFeature \(name)"))
            if client {
                HStack(spacing: Space.s3) {
                    Picker(selection: $placement) {
                        Text("settings.appBuilder.placementOffice").tag(FeaturePlacement.office)
                        Text("settings.appBuilder.placementClient").tag(FeaturePlacement.client)
                        Text("settings.appBuilder.placementBoth").tag(FeaturePlacement.both)
                    } label: {
                        Text("settings.appBuilder.placementFor \(name)")
                    }
                    .pickerStyle(.segmented)
                    .disabled(!isOwner)
                    if isOwner {
                        Button(action: rename) {
                            Image(systemName: "character.cursor.ibeam").frame(width: 44, height: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("settings.appBuilder.renameTab"))
                    }
                }
            } else {
                Text("settings.appBuilder.officeOnly").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .padding(.vertical, Space.s1)
        .opacity(enabled ? 1 : 0.7)
    }

    private func badge(_ text: Text, fill: Color) -> some View {
        text.font(.caption.weight(.semibold))
            .padding(.horizontal, Space.s2)
            .padding(.vertical, 2)
            .background(fill, in: .capsule)
    }
}

/// A feature's name in the client app's tab bar and More (`PUT /v1/app-features/{key}/tab`);
/// empty fields go back to the feature's own name. The office keeps its name.
private struct TabNameSheet: View {
    let model: AppBuilderModel
    let feature: AppFeatureOut
    let english: Bool
    let close: () -> Void
    @State private var he = ""
    @State private var en = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("settings.appBuilder.renameHe", text: $he)
                        .onChange(of: he) { _, v in if v.count > 30 { he = String(v.prefix(30)) } }
                    TextField("settings.appBuilder.renameEn", text: $en)
                        .environment(\.layoutDirection, .leftToRight)
                        .onChange(of: en) { _, v in if v.count > 30 { en = String(v.prefix(30)) } }
                } footer: {
                    Text("settings.appBuilder.renameBody")
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }
                }
                Section {
                    Button("settings.appBuilder.renameSave") {
                        Task { if await model.rename(feature.key, he: he, en: en) { close() } }
                    }
                    .disabled(model.renaming)
                    Button("settings.appBuilder.renameReset", role: .destructive) {
                        Task { if await model.rename(feature.key, he: "", en: "") { close() } }
                    }
                    .disabled(model.renaming)
                }
            }
            .siteGround()
            .navigationTitle(Text("settings.appBuilder.renameTitle \(AppBuilderRules.label(feature, english: english))"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel", action: close) }
            }
            .onAppear {
                he = feature.tabLabelHe ?? ""
                en = feature.tabLabelEn ?? ""
            }
        }
        .presentationDetents([.medium, .large])
    }
}
