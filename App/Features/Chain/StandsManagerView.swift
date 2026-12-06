import EponaKit
import SwiftUI

/// "דוכנים" from More (and the hub's links): its own model, kept for the screen's life.
struct StandsManagerScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        StandsManagerHost(api: app.api)
    }
}

private struct StandsManagerHost: View {
    @State private var model: StandsManagerModel

    init(api: APIClient) { _model = State(initialValue: StandsManagerModel(api: api)) }

    var body: some View { StandsManagerView(model: model) }
}

/// The stands of the business (`/v1/shop/branches`): open and closed ones, added and edited
/// (name, address, city, phone, open/closed), deleted with a confirmation (a stand with sales is
/// archived instead, with "ביטול" in the toast) and restored from the archive. The sheet also
/// edits the opening hours, the map point (MapKit pin or city), code, radius and managers.
struct StandsManagerView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: StandsManagerModel
    @State private var editing: StandEdit?
    /// The stand whose supply screen is open ("ניהול מלאי").
    @State private var supplyFor: UUID?
    @State private var archivedToast: BranchOut?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum StandEdit: Identifiable {
        case new
        case stand(BranchOut)

        var id: String {
            switch self {
            case .new: "new"
            case .stand(let b): b.id.uuidString
            }
        }
    }

    private var canStock: Bool { app.session.capabilities.ops || app.session.capabilities.supply }

    var body: some View {
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
            }
            if !model.loaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                    .listRowBackground(Color.clear)
            } else if model.stands.isEmpty {
                EmptyState(title: "stand.manage.emptyTitle", message: "stand.manage.emptyBody", symbol: "storefront")
                    .listRowBackground(Color.clear)
            }
            if !model.stands.isEmpty {
                Section {
                    ForEach(model.stands) { stand in
                        Button { editing = .stand(stand) } label: { StandManagerRow(stand: stand) }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .leading) {
                                if canStock, stand.active != false {
                                    Button { supplyFor = stand.id } label: {
                                        Label("control.standSupply.manage", systemImage: "shippingbox")
                                    }
                                    .tint(BrandColor.meadow)
                                }
                            }
                            .contextMenu {
                                if canStock, stand.active != false {
                                    Button { supplyFor = stand.id } label: {
                                        Label("control.standSupply.manage", systemImage: "shippingbox")
                                    }
                                }
                            }
                    }
                } footer: {
                    Text("stand.manage.hint")
                }
            }
            if !model.archived.isEmpty {
                Section {
                    DisclosureGroup {
                        ForEach(model.archived) { stand in
                            HStack(spacing: Space.s3) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(stand.name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                                    if let city = stand.city { Text(city).font(.footnote).foregroundStyle(BrandColor.inkMuted) }
                                }
                                Spacer(minLength: Space.s2)
                                Button("stand.manage.restore") {
                                    Task { await model.restore(stand.id) }
                                }
                                .buttonStyle(.glass)
                                .controlSize(.small)
                                .disabled(model.busy)
                            }
                            .frame(minHeight: 52)
                        }
                    } label: {
                        Label {
                            Text("stand.manage.archived \(model.archived.count)")
                        } icon: {
                            Image(systemName: "archivebox")
                        }
                    }
                } footer: {
                    Text("stand.manage.archivedHint")
                }
            }
        }
        .background(Backdrop())
        .scrollContentBackground(.hidden)
        .navigationTitle(Text("hub.stands"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("stand.manage.add", systemImage: "plus") { editing = .new }
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        .navigationDestination(item: $supplyFor) { id in StandSupplyScreen(branchID: id) }
        .sheet(item: $editing) { edit in
            switch edit {
            case .new: StandSheet(model: model, stand: nil) { _ in }
            case .stand(let b): StandSheet(model: model, stand: b) { archived in archivedToast = archived }
            }
        }
        .overlay(alignment: .bottom) {
            if let stand = archivedToast {
                HStack(spacing: Space.s3) {
                    Image(systemName: "archivebox").foregroundStyle(BrandColor.inkMuted).accessibilityHidden(true)
                    Text("stand.manage.archivedToast \(stand.name)")
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.ink)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("stand.manage.undo") {
                        archivedToast = nil
                        Task { await model.restore(stand.id) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .disabled(model.busy)
                }
                .padding(.horizontal, Space.s4)
                .frame(minHeight: 52)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal, Space.s4)
                .padding(.bottom, Space.s4)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: archivedToast)
        .task(id: archivedToast) {
            guard archivedToast != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { archivedToast = nil }
        }
    }
}

private struct StandManagerRow: View {
    let stand: BranchOut

    var body: some View {
        HStack(spacing: Space.s3) {
            AccentChip(symbol: "storefront", color: AccentHue.sky.color, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.s2) {
                    Text(stand.name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink).lineLimit(1)
                    if stand.isDefault == true {
                        ToneBadge(text: Text("stand.manage.main"), tone: .neutral)
                    }
                }
                let place = [stand.address, stand.city].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
                if !place.isEmpty {
                    Text(place).font(.footnote).foregroundStyle(BrandColor.inkMuted).lineLimit(1)
                }
            }
            Spacer(minLength: Space.s2)
            ToneBadge(text: Text(stand.active == false ? LocalizedStringKey("stand.manage.closed") : LocalizedStringKey("stand.manage.open")),
                      tone: stand.active == false ? .neutral : .success)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 56)
        .contentShape(.rect)
    }
}

/// Add or edit one stand: details, opening hours, map point and managers.
/// "צור תחנה" from the employees list (owners and `shop:manage`): the same form as "דוכן חדש"
/// here, with its own model.
struct NewStandSheet: View {
    @State private var model: StandsManagerModel
    let onSaved: () -> Void

    init(api: APIClient, onSaved: @escaping () -> Void) {
        _model = State(initialValue: StandsManagerModel(api: api))
        self.onSaved = onSaved
    }

    var body: some View {
        // The model starts empty, so a stand in it is the one just created.
        StandSheet(model: model, stand: nil) { _ in }
            .onDisappear { if !model.stands.isEmpty { onSaved() } }
    }
}

struct StandSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Bindable var model: StandsManagerModel
    let stand: BranchOut?
    /// The stand was archived (it had history): the list shows "ביטול".
    let onArchived: (BranchOut) -> Void
    @State private var draft: StandDraft
    @State private var confirmDelete = false
    /// The map point, code, radius and managers (`/v1/chain/branches`), once loaded.
    @State private var config: StandConfigModel?
    @State private var place = StandPlaceDraft(nil)
    @State private var managers: Set<UUID> = []
    /// Saved once already (a new stand whose place or managers failed): later saves edit it.
    @State private var savedStand: BranchOut?

    init(model: StandsManagerModel, stand: BranchOut?, onArchived: @escaping (BranchOut) -> Void) {
        self.model = model
        self.stand = stand
        self.onArchived = onArchived
        _draft = State(initialValue: StandDraft(stand))
    }

    private var isMain: Bool { stand?.isDefault == true }

    private var canSave: Bool {
        let configBusy = config?.busy ?? false
        return draft.isValid && place.isValid && !model.busy && !configBusy
    }

    var body: some View {
        NavigationStack {
            Form {
                if let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
                Section {
                    TextField("stand.manage.name", text: $draft.name)
                        .textContentType(.organizationName)
                    TextField("stand.manage.address", text: $draft.address)
                        .textContentType(.streetAddressLine1)
                    TextField("stand.manage.city", text: $draft.city)
                        .textContentType(.addressCity)
                    TextField("stand.manage.phone", text: $draft.phone)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .environment(\.layoutDirection, .leftToRight)
                }
                Section {
                    Toggle("stand.manage.active", isOn: $draft.active)
                        .disabled(isMain)
                } footer: {
                    Text(isMain ? LocalizedStringKey("stand.manage.mainHint") : LocalizedStringKey("stand.manage.activeHint"))
                }
                StandHoursSection(week: $draft.week)
                if let config, config.canManage {
                    if let problem = config.problem {
                        ProblemBanner(error: problem).listRowBackground(Color.clear)
                    }
                    StandPlaceSection(draft: $place, cities: config.cities)
                    StandManagersSection(members: config.members, selected: $managers)
                } else if config?.loaded != true {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                }
                if stand != nil, !isMain {
                    Section {
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Label("stand.manage.delete", systemImage: "trash").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(model.busy)
                    }
                }
            }
            .navigationTitle(stand.map { Text(verbatim: $0.name) } ?? Text("stand.manage.add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("stand.manage.save") {
                        Task { await save() }
                    }
                    .disabled(!canSave)
                }
            }
            .confirmationDialog(Text("stand.manage.deleteTitle \(stand?.name ?? "")"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("stand.manage.deleteConfirm", role: .destructive) {
                    guard let stand else { return }
                    Task {
                        let outcome = await model.delete(stand)
                        if outcome == .archived { onArchived(stand) }
                        if outcome != nil { dismiss() }
                    }
                }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("stand.manage.deleteBody")
            }
            .onAppear { model.problem = nil }
            .task { await loadConfig() }
        }
    }

    private func loadConfig() async {
        guard config == nil else { return }
        let c = StandConfigModel(api: app.api)
        config = c
        await c.load()
        let branch = c.branch(stand?.id)
        place = StandPlaceDraft(branch)
        managers = Set(branch?.managers.map(\.userId) ?? [])
    }

    /// The stand first, then its managers and place (the web's order); the sheet closes only
    /// when everything is saved.
    private func save() async {
        let editing = savedStand ?? stand
        guard let saved = await model.save(draft, editing: editing) else { return }
        savedStand = saved
        guard let config else {
            dismiss()
            return
        }
        if await config.saveExtras(stand: saved.id, place: place, managers: managers, isNew: stand == nil) {
            dismiss()
        }
    }
}
