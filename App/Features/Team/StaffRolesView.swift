import EponaKit
import SwiftUI

// Roles (the web's `components/office/RolesManager.tsx` and the stand role templates of
// `components/control/RolePicker.tsx`) and an office member's stands (`StaffRoleSheet`'s
// `StandPicker`, `PUT /v1/staff/{id}/branches`).

/// "תפקידים" (owners): custom roles with their permissions, and the stand role templates
/// installed in one tap so the team screen can give them.
struct StaffRolesScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: CustomRolesModel?

    var body: some View {
        Group {
            if let model { StaffRolesView(model: model) } else { ProgressView() }
        }
        .navigationTitle(Text("team.roles.title"))
        .task {
            if model == nil { model = CustomRolesModel(api: app.api) }
            await model?.load()
        }
    }
}

struct StaffRolesView: View {
    @Bindable var model: CustomRolesModel
    @State private var editing: RoleEditTarget?
    @State private var deleting: StaffRoleOut?

    struct RoleEditTarget: Identifiable {
        let id = UUID()
        let role: StaffRoleOut?
    }

    var body: some View {
        List {
            if let notice = model.notice {
                NoticeBannerText(text: noticeText(notice))
                    .listRowBackground(Color.clear)
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(4))
                        model.notice = nil
                    }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
            }
            if model.roles == nil, model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160).listRowBackground(Color.clear)
            } else if model.roles != nil {
                customSection
                standSection
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .refreshable { await model.load() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("team.roles.new", systemImage: "plus") { editing = RoleEditTarget(role: nil) }
                    .disabled(model.roles == nil)
            }
        }
        .sheet(item: $editing) { target in
            RoleEditorSheet(model: model, role: target.role)
        }
        .confirmationDialog(
            Text("team.roles.deleteTitle"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { role in
            Button("team.roles.delete", role: .destructive) { Task { await model.delete(role) } }
            Button("action.cancel", role: .cancel) {}
        } message: { role in
            Text("team.roles.confirmDelete \(role.name)")
        }
        .sensoryFeedback(.success, trigger: model.notice)
    }

    private var customSection: some View {
        Section {
            if model.custom.isEmpty {
                Text("team.roles.empty").foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(model.custom) { role in
                Button {
                    editing = RoleEditTarget(role: role)
                } label: {
                    roleRow(name: Text(verbatim: role.name), count: role.permissions.count)
                }
                .disabled(model.busyID != nil)
                .swipeActions(edge: .trailing) {
                    Button("team.roles.delete", systemImage: "trash", role: .destructive) { deleting = role }
                }
                .contextMenu {
                    Button("team.roles.edit", systemImage: "pencil") { editing = RoleEditTarget(role: role) }
                    Button("team.roles.delete", systemImage: "trash", role: .destructive) { deleting = role }
                }
            }
            Button {
                editing = RoleEditTarget(role: nil)
            } label: {
                Label("team.roles.new", systemImage: "plus")
            }
        } header: {
            Text("team.roles.customTitle")
        } footer: {
            Text("team.roles.subtitle")
        }
        .listRowBackground(BrandColor.surface)
    }

    @ViewBuilder
    private var standSection: some View {
        let installed = model.installed
        let missing = model.missingBundles
        if !installed.isEmpty || !missing.isEmpty {
            Section {
                ForEach(installed) { role in
                    VStack(alignment: .leading, spacing: 2) {
                        roleRow(name: Text(RoleCopy.name(role.bundle ?? "")), count: role.permissions.count)
                        if let raw = role.bundle, let bundle = InviteBundle(rawValue: raw) {
                            Text(RoleCopy.describe(bundle))
                                .font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
                if !missing.isEmpty {
                    Button {
                        Task { await model.installBundles() }
                    } label: {
                        HStack {
                            Label("team.roles.install", systemImage: "square.and.arrow.down.on.square")
                            Spacer()
                            if model.installing { ProgressView() }
                        }
                    }
                    .disabled(model.installing)
                }
            } header: {
                Text("team.roles.standTitle")
            } footer: {
                Text(missing.isEmpty ? LocalizedStringKey("team.roles.standHint") : LocalizedStringKey("team.roles.installHint"))
            }
            .listRowBackground(BrandColor.surface)
        }
    }

    private func roleRow(name: Text, count: Int) -> some View {
        HStack {
            name.font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
            Spacer()
            Text("team.roles.count \(count)")
                .font(.caption).foregroundStyle(BrandColor.inkMuted).monospacedDigit()
        }
        .contentShape(Rectangle())
    }

    private func noticeText(_ n: CustomRolesModel.Notice) -> Text {
        switch n {
        case .saved(let name): Text("team.roles.saved \(name)")
        case .deleted(let name): Text("team.roles.deleted \(name)")
        case .installed: Text("team.roles.installed")
        }
    }
}

/// A role's name and permissions, grouped by area (stand areas first). New roles start from the
/// default staff permissions, like the web.
struct RoleEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: CustomRolesModel
    let role: StaffRoleOut?
    @State private var name: String
    @State private var permissions: Set<String>
    @State private var saving = false

    init(model: CustomRolesModel, role: StaffRoleOut?) {
        self.model = model
        self.role = role
        _name = State(initialValue: role?.name ?? "")
        _permissions = State(initialValue: Set(role?.permissions ?? PermissionCatalog.defaultStaff))
    }

    private var canSave: Bool { !saving && RoleRules.validName(name) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("team.roles.name", text: $name)
                } footer: {
                    Text("team.roles.permissionsCount \(permissions.count)")
                }
                ForEach(PermissionCatalog.groups(standFirst: true)) { group in
                    Section {
                        ForEach(group.permissions, id: \.self) { perm in
                            Toggle(isOn: Binding(
                                get: { permissions.contains(perm) },
                                set: { on in
                                    if on { permissions.insert(perm) } else { permissions.remove(perm) }
                                })) {
                                Text(PermissionCopy.action(PermissionCatalog.split(perm).action))
                            }
                        }
                    } header: {
                        Text(PermissionCopy.area(group.area))
                    }
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }.listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Backdrop())
            .navigationTitle(Text(role == nil ? LocalizedStringKey("team.roles.new") : LocalizedStringKey("team.roles.editTitle")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            saving = true
                            let ok = await model.save(role, name: name, permissions: permissions)
                            saving = false
                            if ok { dismiss() }
                        }
                    } label: {
                        if saving { ProgressView() } else { Text(role == nil ? LocalizedStringKey("team.roles.create") : LocalizedStringKey("team.roles.update")) }
                    }
                    .disabled(!canSave)
                }
            }
            .onAppear { model.problem = nil }
        }
        .interactiveDismissDisabled(saving)
    }
}

/// "באילו דוכנים" for a stand-limited office member without a worker: they see only the stands
/// picked here (at least one).
struct StaffStandsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let member: StaffOut
    var onSaved: (StaffOut) -> Void = { _ in }
    @State private var model: StaffStandsModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model { content(model) } else { ProgressView() }
            }
            .navigationTitle(Text("team.stands.title \(member.name)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            if let out = await model?.save() {
                                onSaved(out)
                                dismiss()
                            }
                        }
                    } label: {
                        if model?.saving == true { ProgressView() } else { Text("team.stands.save") }
                    }
                    .disabled(!(model?.canSave ?? false))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            if model == nil {
                let m = StaffStandsModel(api: app.api, member: member)
                model = m
                await m.load()
            }
        }
    }

    private func content(_ model: StaffStandsModel) -> some View {
        Form {
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) { Task { await model.load() } } }
                    .listRowBackground(Color.clear)
            }
            if let branches = model.branches {
                Section {
                    if branches.isEmpty {
                        Text("team.stands.empty").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(branches) { b in
                        Toggle(isOn: Binding(
                            get: { model.picked.contains(b.id) },
                            set: { on in
                                if on { model.picked.insert(b.id) } else { model.picked.remove(b.id) }
                            })) {
                            Text(verbatim: b.name).lineLimit(1)
                        }
                    }
                } footer: {
                    Text(model.picked.isEmpty ? LocalizedStringKey("team.stands.none") : LocalizedStringKey("team.stands.hint"))
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
    }
}

/// Area and permission words for the role editor (the web's `office.staff.permGroups/perms`).
/// Role names and descriptions come from `RoleCopy` (`EmployeesView.swift`).
enum PermissionCopy {
    static func action(_ action: String) -> LocalizedStringResource {
        switch action {
        case "read": "team.roles.perm.read"
        case "write": "team.roles.perm.write"
        case "delete": "team.roles.perm.delete"
        case "export": "team.roles.perm.export"
        case "admin": "team.roles.perm.admin"
        case "use": "team.roles.perm.use"
        case "manage": "team.roles.perm.manage"
        case "sell": "team.roles.perm.sell"
        case "self": "team.roles.perm.self"
        default: LocalizedStringResource(stringLiteral: action)
        }
    }

    static func area(_ area: String) -> LocalizedStringResource {
        switch area {
        case "clients": "team.roles.area.clients"
        case "engine": "team.roles.area.engine"
        case "nutrition": "team.roles.area.nutrition"
        case "workouts": "team.roles.area.workouts"
        case "measurements": "team.roles.area.measurements"
        case "chat": "team.roles.area.chat"
        case "community": "team.roles.area.community"
        case "booking": "team.roles.area.booking"
        case "ai": "team.roles.area.ai"
        case "dashboards": "team.roles.area.dashboards"
        case "automations": "team.roles.area.automations"
        case "forms": "team.roles.area.forms"
        case "payments": "team.roles.area.payments"
        case "shop": "team.roles.area.shop"
        case "pos": "team.roles.area.pos"
        case "chain": "team.roles.area.chain"
        case "station": "team.roles.area.station"
        case "supply": "team.roles.area.supply"
        case "finance": "team.roles.area.finance"
        case "ops": "team.roles.area.ops"
        case "imports": "team.roles.area.imports"
        case "settings": "team.roles.area.settings"
        case "staff": "team.roles.area.staff"
        case "billing": "team.roles.area.billing"
        case "audit": "team.roles.area.audit"
        case "api": "team.roles.area.api"
        default: LocalizedStringResource(stringLiteral: area)
        }
    }
}
