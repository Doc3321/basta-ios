import EponaKit
import SwiftUI

/// The Employees tab of the stand layout: the list in its own navigation stack, with the
/// control center's routes.
struct EmployeesTab: View {
    @Environment(AppModel.self) private var app
    let scope: BusinessScope

    var body: some View {
        NavigationStack {
            EmployeesView(model: scope.employees)
                .navigationDestination(for: ControlRoute.self) { route in
                    ControlDestination(route: route, scope: scope)
                }
                .navigationDestination(for: ChainTodayView.Route.self) { route in
                    if case .stand(let id) = route {
                        StandDetailView(model: StandDetailModel(api: app.api, branchID: id))
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { BusinessSwitcherButton() }
                }
        }
    }
}

/// עובדים: sort and search, chips with counts (הכל · פעילים · מלאי נמוך · צריך מילוי), then
/// every worker with stock today: photo or initials, name, stand, and the number left in a pill
/// tinted by its stock status; red first. Owners add a worker and invite them to the employee
/// app; each row says whether they joined. People who asked to join through an open team link
/// wait on top ("ממתינים לאישור": approve or reject).
struct EmployeesView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: EmployeesModel
    /// "ממתינים לאישור" (`staff:manage` only).
    @State private var joins: JoinRequestsModel?
    @State private var rejecting: JoinRequestOut?
    @State private var newWorker = false
    /// "צור תחנה" (owners and `shop:manage`): the stands manager's new-stand form.
    @State private var newStand = false
    @State private var inviting: InviteTarget?
    /// "+ הזמנת צוות" or "הזמנות צוות", each with its own model.
    @State private var team: TeamSheet?
    /// "עובדים שנמחקו" (`staff:manage`), with its own model.
    @State private var archive: ArchiveSheet?
    /// "איפוס שיבוץ אוטומטי" (`staff:manage` sees it, `ops:manage` changes it).
    @State private var reset: ResetSheet?

    struct InviteTarget: Identifiable, Hashable {
        let id: UUID
        let name: String
    }

    struct TeamSheet: Identifiable {
        let id = UUID()
        let model: TeamInviteModel
        let list: Bool
    }

    struct ArchiveSheet: Identifiable {
        let id = UUID()
        let model: ArchivedWorkersModel
    }

    struct ResetSheet: Identifiable {
        let id = UUID()
        let model: StandResetModel
    }

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        let caps = app.session.capabilities
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
            }
            if let removed = model.removed {
                NoticeBannerText(text: removed.archived
                    ? Text("control.workerAdmin.archivedToast \(removed.name)")
                    : Text("control.workerAdmin.deletedToast \(removed.name)"))
                    .listRowBackground(Color.clear)
                    .task(id: removed) {
                        try? await Task.sleep(for: .seconds(5))
                        model.removed = nil
                    }
            }
            if let joins {
                joinSection(joins)
            }
            if model.employees != nil {
                let unit = model.unit(locale: locale)
                let rows = model.visible
                Section {
                    EmployeeChips(model: model)
                        .listRowInsets(EdgeInsets(top: Space.s1, leading: 0, bottom: Space.s1, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                Section {
                    if rows.isEmpty { empty(caps) }
                    ForEach(rows) { row in
                        NavigationLink(value: ControlRoute.employee(row.workerId)) {
                            EmployeeRow(row: row, unit: unit, invite: caps.manageShop ? model.inviteState(row.workerId) : .none,
                                        absences: model.presenceRows[row.workerId]?.absencesToday)
                        }
                        .contextMenu { inviteMenu(row.workerId, name: row.name, caps: caps) }
                    }
                }
                let idle = model.visibleIdle
                if !idle.isEmpty {
                    Section {
                        ForEach(idle) { w in
                            IdleWorkerRow(worker: w, invite: caps.manageShop ? model.inviteState(w.workerId) : .none,
                                          canOpen: caps.supply)
                                .contextMenu { inviteMenu(w.workerId, name: w.name, caps: caps) }
                        }
                    } header: {
                        Text("control.employees.idleTitle")
                    }
                }
                if let control = app.scope?.control, let stands = control.control?.stands, !stands.isEmpty {
                    allStands(stands, unit: control.unit(locale: locale))
                }
                if caps.manageStaff {
                    Section {
                        Button {
                            reset = ResetSheet(model: StandResetModel(api: app.api))
                        } label: {
                            StockActionRow(title: "control.standReset.title", detail: "control.standReset.rowDetail",
                                           symbol: "calendar.badge.clock", color: AccentHue.sky.color)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if model.loading || model.problem == nil {
                EmployeeRowsSkeleton()
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("control.employees.title"))
        .searchable(text: $model.query, prompt: Text("control.employees.search"))
        .toolbar {
            // סגירת יום (owners and `finance:read`, like the web's button beside "צור בסטה").
            if caps.profit {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: ControlRoute.dayEnd) {
                        Label("control.dayEnd.title", systemImage: "checklist")
                            .labelStyle(.titleAndIcon)
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("control.employees.sort", selection: $model.sort) {
                        Text("control.employees.sort.urgency").tag(EmployeeSort.urgency)
                        Text("control.employees.sort.fewest").tag(EmployeeSort.fewest)
                        Text("control.employees.sort.name").tag(EmployeeSort.name)
                        Text("control.employees.sort.stand").tag(EmployeeSort.stand)
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .accessibilityLabel(Text("control.employees.sort"))
            }
            if caps.manageShop || caps.supply || caps.manageStaff || caps.manageStands {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if caps.manageShop {
                            Button("control.worker.new", systemImage: "person.badge.plus") { newWorker = true }
                        }
                        if caps.manageStands {
                            Button("control.workerAdmin.newStand", systemImage: "storefront") { newStand = true }
                        }
                        if caps.manageStaff {
                            Button("control.team.new", systemImage: "person.3") {
                                team = TeamSheet(model: TeamInviteModel(api: app.api), list: false)
                            }
                            Button("control.team.listTitle", systemImage: "link") {
                                team = TeamSheet(model: TeamInviteModel(api: app.api), list: true)
                            }
                            Button("control.workerAdmin.archiveOpen", systemImage: "archivebox") {
                                archive = ArchiveSheet(model: ArchivedWorkersModel(api: app.api))
                            }
                        }
                        if caps.supply {
                            NavigationLink(value: ControlRoute.openDay(worker: nil, branch: nil)) {
                                Label("control.openDay", systemImage: "shippingbox.and.arrow.backward")
                            }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(Text("control.employees.add"))
                }
            }
        }
        .refreshable {
            await model.load()
            if caps.manageShop { await model.loadWorkers() }
            await app.scope?.control.load()
        }
        .task { await model.live() }
        // "כל התחנות" reads the control center's own payload (polled like the web's, every 20 s).
        .task { await app.scope?.control.live() }
        .task(id: model.employees?.awaitingCount ?? 0) {
            guard caps.manageStaff else { return }
            if joins == nil { joins = JoinRequestsModel(api: app.api) }
            await joins?.load()
        }
        .confirmationDialog(
            Text("control.join.rejectTitle"),
            isPresented: Binding(get: { rejecting != nil }, set: { if !$0 { rejecting = nil } }),
            titleVisibility: .visible
        ) {
            Button("control.join.reject", role: .destructive) {
                if let r = rejecting { Task { await joins?.reject(r) } }
                rejecting = nil
            }
            Button("action.cancel", role: .cancel) { rejecting = nil }
        } message: {
            Text("control.join.rejectBody")
        }
        .task { if caps.manageShop { await model.loadWorkers() } }
        .sheet(isPresented: $newWorker) {
            NewWorkerSheet(model: model)
        }
        .sheet(isPresented: $newStand) {
            NewStandSheet(api: app.api) {
                Task { await app.scope?.control.load() }
            }
        }
        .sheet(item: $team) { sheet in
            if sheet.list {
                TeamInvitesSheet(model: sheet.model)
            } else {
                TeamInviteSheet(model: sheet.model) {
                    Task { if caps.manageShop { await model.loadWorkers() } }
                }
            }
        }
        .sheet(item: $archive) { sheet in
            ArchivedWorkersSheet(model: sheet.model) {
                Task {
                    await model.load()
                    if caps.manageShop { await model.loadWorkers() }
                }
            }
        }
        .sheet(item: $reset) { sheet in
            StandResetSheet(model: sheet.model, canEdit: caps.manageOps) {
                Task { await model.load() }
            }
        }
        .sheet(item: $inviting) { target in
            NavigationStack {
                InviteStep(model: model, workerID: target.id, name: target.name, phone: model.phone(of: target.id), closes: true)
            }
            .presentationDetents([.medium, .large])
        }
    }

    /// "כל התחנות": every stand with who works there today, what's left of what was supplied and
    /// its status (the control center's `stands`), each opening that stand's supply screen.
    @ViewBuilder
    private func allStands(_ stands: [ControlStandOut], unit: String) -> some View {
        Section {
            ForEach(stands) { stand in
                NavigationLink(value: ControlRoute.standSupply(stand.branchId)) {
                    AllStandsRow(stand: stand, unit: unit)
                }
            }
        } header: {
            Label {
                Text("control.allStands.title \(stands.count)")
            } icon: {
                Image(systemName: "storefront")
            }
        }
    }

    /// "ממתינים לאישור": each request with אשר / דחה, and the notice after a decision.
    @ViewBuilder
    private func joinSection(_ joins: JoinRequestsModel) -> some View {
        if let notice = joins.notice {
            NoticeBanner(text: JoinRequestCopy.notice(notice))
                .listRowBackground(Color.clear)
                .task(id: notice) {
                    try? await Task.sleep(for: .seconds(4))
                    joins.notice = nil
                }
        }
        if let problem = joins.problem {
            ProblemBanner(error: problem) { Task { await joins.load() } }
                .listRowBackground(Color.clear)
        }
        if !joins.requests.isEmpty {
            Section {
                ForEach(joins.requests) { r in
                    JoinRequestRow(
                        request: r, stands: joins.stands, busy: joins.busyID == r.id,
                        approve: { stands in
                            Task {
                                if await joins.approve(r, stands: stands) {
                                    await model.load()
                                    await model.loadWorkers()
                                }
                            }
                        },
                        reject: { rejecting = r })
                }
            } header: {
                Text("control.join.title \(joins.requests.count)")
            }
        }
    }

    @ViewBuilder
    private func inviteMenu(_ worker: UUID, name: String, caps: Capabilities) -> some View {
        if caps.manageShop {
            switch model.inviteState(worker) {
            case .connected:
                // Signed out again? A link back to their own sign-in (their role stays).
                Button("control.invite.signInLink", systemImage: "link") { inviting = InviteTarget(id: worker, name: name) }
            case .pending:
                Button("control.invite.again", systemImage: "paperplane") { inviting = InviteTarget(id: worker, name: name) }
                Button("control.invite.revoke", systemImage: "xmark.circle", role: .destructive) {
                    Task { await model.revokeInvite(worker) }
                }
            case .none:
                Button("control.invite.send", systemImage: "paperplane") { inviting = InviteTarget(id: worker, name: name) }
            }
        }
    }

    /// Nothing for this chip or search: say so, with one way back.
    @ViewBuilder
    private func empty(_ caps: Capabilities) -> some View {
        if model.filter != .all || !model.query.isEmpty {
            VStack(spacing: Space.s2) {
                Text("control.employees.noMatch").font(.headline).foregroundStyle(BrandColor.ink)
                Button("control.employees.showAll") {
                    model.filter = .all
                    model.query = ""
                }
                .buttonStyle(.glass)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.s4)
        } else {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text("control.employees.emptyTitle").font(.headline).foregroundStyle(BrandColor.ink)
                Text("control.employees.emptyBody").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                if caps.supply {
                    NavigationLink(value: ControlRoute.openDay(worker: nil, branch: nil)) {
                        Text("control.openDay").font(.subheadline.weight(.semibold))
                    }
                }
            }
            .padding(.vertical, Space.s2)
        }
    }
}

/// הכל · פעילים · מלאי נמוך · צריך מילוי with their counts, as glass capsules; the selected one in
/// the accent.
struct EmployeeChips: View {
    @Environment(Theme.self) private var theme
    @Bindable var model: EmployeesModel

    var body: some View {
        let counts = model.counts
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    ForEach(EmployeeFilter.allCases, id: \.self) { f in
                        chip(f, count: counts[f] ?? 0)
                    }
                }
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s1)
            }
        }
    }

    private func chip(_ f: EmployeeFilter, count: Int) -> some View {
        let on = model.filter == f
        return Button {
            model.filter = f
        } label: {
            HStack(spacing: Space.s1) {
                if let dot = dot(f) {
                    Circle().fill(dot).frame(width: 8, height: 8).accessibilityHidden(true)
                }
                Text(title(f))
                Text(verbatim: String(count)).monospacedDigit().fontWeight(.bold)
            }
            .font(.subheadline.weight(on ? .semibold : .medium))
            .foregroundStyle(BrandColor.ink)
            .padding(.horizontal, Space.s3)
            .frame(minHeight: 36)
            .overlay(Capsule().strokeBorder(on ? tint(f) : Color.clear, lineWidth: 1.5))
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        // Glass capsules like the other filter bars; the selected one tinted with the chip's own
        // colour (the stock colour for the two stock chips, the accent otherwise) and a ring of it.
        .glassEffect(.regular.tint(on ? tint(f).opacity(0.35) : nil).interactive(), in: .capsule)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func title(_ f: EmployeeFilter) -> LocalizedStringResource {
        switch f {
        case .all: "control.chip.all"
        case .active: "control.chip.active"
        case .low: "control.chip.low"
        case .refill: "control.chip.refill"
        }
    }

    /// The selected chip's colour.
    private func tint(_ f: EmployeeFilter) -> Color {
        dot(f) ?? theme.accent
    }

    /// The stock colour beside the two stock chips (the word says it too).
    private func dot(_ f: EmployeeFilter) -> Color? {
        switch f {
        case .low: StockStatus.low.color
        case .refill: StockStatus.urgent.color
        case .all, .active: nil
        }
    }
}

/// One worker: face, name, the stand with a pin, the invite state when there is one; the number
/// left in a pill tinted by its status (dot + number + "נשארו"). The list's chevron follows.
struct EmployeeRow: View {
    let row: EmployeeRowOut
    let unit: String
    var invite: InviteState = .none
    /// Times away from the stand today (stand presence board), when known.
    var absences: Int?

    var body: some View {
        HStack(spacing: Space.s3) {
            WorkerFace(name: row.name, photo: row.photoUrl, size: 48, id: row.workerId)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                    .lineLimit(1)
                Label {
                    Text(row.branchName).lineLimit(1).truncationMode(.tail)
                } icon: {
                    Image(systemName: "mappin.and.ellipse")
                }
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
                // Stand presence (only when the business uses it), and today's absences.
                if row.presence != nil && !row.closed {
                    HStack(spacing: Space.s2) {
                        PresenceChipView(presence: row.presence)
                        if let absences, absences > 0 {
                            Text("presence.absences.count \(absences)")
                                .font(.caption)
                                .foregroundStyle(BrandColor.inkMuted)
                                .lineLimit(1)
                        }
                    }
                }
                if row.closed {
                    Text("control.employees.closed").font(.caption).foregroundStyle(BrandColor.inkMuted)
                } else if !row.onShift {
                    Text("control.employees.offShift").font(.caption).foregroundStyle(BrandColor.inkMuted)
                } else if !row.confirmed {
                    Text("control.employees.unconfirmed").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                InviteStateLabel(state: invite)
            }
            Spacer(minLength: Space.s2)
            LeftPill(left: row.left, supplied: row.supplied, status: row.status, unit: unit)
        }
        .padding(.vertical, Space.s1)
        .opacity(row.closed ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// The number left in a soft pill of its stock colour, with the dot and "זרים נשארו" under it.
struct LeftPill: View {
    let left: Int
    let supplied: Int
    let status: StockStatus
    let unit: String

    var body: some View {
        let shows = StockLevel.showsFraction(left: left, supplied: supplied)
        VStack(alignment: .center, spacing: 0) {
            HStack(spacing: Space.s1) {
                Circle().fill(status.color).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(verbatim: shows ? String(left) : "—")
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(status == .notHanded || status == .unknown ? BrandColor.ink : status.textColor)
                    .lineLimit(1)
            }
            (shows ? Text("control.leftUnit \(unit)") : Text("control.status.none"))
                .font(.caption2)
                .foregroundStyle(BrandColor.inkMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, Space.s3)
        .padding(.vertical, Space.s1)
        .frame(minWidth: 72)
        .background(status.color.opacity(0.12), in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(status.label))
    }
}

/// "הוזמן · ממתין" / "מחובר" on a worker's row (owners).
struct InviteStateLabel: View {
    let state: InviteState

    var body: some View {
        switch state {
        case .none:
            EmptyView()
        case .pending:
            Label("control.invite.pending", systemImage: "paperplane")
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
        case .connected:
            Label("control.invite.connected", systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
        }
    }
}

/// A worker without stock today, with the day opening.
struct IdleWorkerRow: View {
    let worker: EmployeeIdleOut
    let invite: InviteState
    let canOpen: Bool

    var body: some View {
        HStack(spacing: Space.s3) {
            WorkerFace(name: worker.name, photo: worker.photoUrl, size: 40, id: worker.workerId)
            VStack(alignment: .leading, spacing: 2) {
                WorkerTag(name: worker.name, number: worker.number)
                InviteStateLabel(state: invite)
            }
            Spacer(minLength: Space.s2)
            if canOpen {
                NavigationLink(value: ControlRoute.openDay(
                    worker: worker.workerId, branch: worker.branchIds.count == 1 ? worker.branchIds.first : nil)) {
                    Text("control.openDay").font(.subheadline.weight(.semibold))
                }
                .fixedSize()
            }
        }
        .frame(minHeight: 48)
    }
}

/// Rows in the list's shape while it loads.
struct EmployeeRowsSkeleton: View {
    var body: some View {
        ForEach(0..<4, id: \.self) { _ in
            HStack(spacing: Space.s3) {
                Circle().fill(BrandColor.surfaceSunken).frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "דנה כהן").font(.body.weight(.semibold))
                    Text(verbatim: "כיכר רבין").font(.footnote)
                }
                Spacer()
                LeftPill(left: 12, supplied: 34, status: .notHanded, unit: "זרים")
            }
            .redacted(reason: .placeholder)
            .listRowBackground(Color.clear)
        }
        .accessibilityHidden(true)
    }
}

// MARK: one worker

/// One worker today: the header (photo, name, stand, #number, status), three numbers (left,
/// stock value, today's sales), then a segmented control: מלאי עובד (each kind with photo,
/// price, a stepper to add stock after a confirmation, the status dot; the transfer
/// recommendation highlighted under it) · פעילות (till, history, discounts, transfers) ·
/// המלצת העברה.
struct EmployeeDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: EmployeeDetailModel
    @State private var tab: Pane = .stock
    @State private var adding = false
    @State private var confirmAdd = false
    @State private var camera = false
    @State private var library = false
    @State private var photoMenu = false
    @State private var moving = false
    @State private var gmail = false
    @State private var role = false
    @State private var suggestion: StandTransferSuggestionOut?
    @Environment(\.dismiss) private var dismiss
    /// "הפיכה לבעלים", with its own model.
    @State private var owner: OwnerSheet?
    @State private var confirmDelete = false
    /// "החלף עובד" (`ops:manage`, the worker's current stand).
    @State private var replacing = false

    enum Pane: Hashable { case stock, activity, transfer, sales }

    struct OwnerSheet: Identifiable {
        let id = UUID()
        let model: MakeOwnerModel
    }

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
                if let notice = model.notice {
                    NoticeBanner(text: ControlCopy.notice(notice))
                        .task(id: notice) {
                            try? await Task.sleep(for: .seconds(4))
                            model.notice = nil
                        }
                }
                if let d = model.detail {
                    header(d)
                    numbers(d)
                    Picker("control.employee.pane", selection: $tab) {
                        Text("control.employee.paneStock").tag(Pane.stock)
                        Text("control.employee.paneActivity").tag(Pane.activity)
                        Text("control.employee.paneTransfer").tag(Pane.transfer)
                        Text("sale.edit.pane").tag(Pane.sales)
                    }
                    .pickerStyle(.segmented)
                    switch tab {
                    case .stock: stockPane(d)
                    case .activity: activityPane(d)
                    case .transfer: transferPane(d)
                    // מכירות: the day's recorded sales; managers correct or cancel them.
                    case .sales: EmployeeSalesSection(workerID: d.workerId)
                    }
                    if app.session.capabilities.manageStaff {
                        adminSection(d)
                    }
                } else {
                    DetailSkeleton()
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s12)
        }
        .background(Backdrop())
        .navigationTitle(Text("control.employee.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let d = model.detail, d.canManage, d.branchId != nil {
                    Button { adding = true } label: {
                        Label("control.employee.addStock", systemImage: "plus")
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.hasStockChanges { addBar }
        }
        .refreshable { await model.load() }
        .task { await model.live() }
        .task(id: app.scope?.products.revision ?? 0) { await model.loadCards() }
        .sheet(isPresented: $adding) {
            if let d = model.detail {
                AddStockSheet(model: StockIssueModel(api: app.api, addingFor: d.workerId, branch: d.branchId)) {
                    Task { await model.load() }
                }
            }
        }
        .sheet(item: $suggestion) { s in
            if let control = app.scope?.control {
                TransferSuggestionSheet(model: control, suggestion: s)
            }
        }
        .sheet(isPresented: $gmail) {
            if let d = model.detail {
                WorkerGmailSheet(model: model, name: d.name, current: d.googleEmail ?? "")
            }
        }
        .sheet(isPresented: $moving) {
            if let d = model.detail {
                WorkerStandSheet(model: model, name: d.name, current: d.branchIds ?? [])
            }
        }
        .sheet(isPresented: $role) {
            if let d = model.detail {
                WorkerRoleSheet(model: model, name: d.name, current: d.bundle, hasPhone: d.phoneHint != nil)
            }
        }
        .sheet(isPresented: $replacing) {
            if let d = model.detail, let branch = d.branchId {
                ReplaceWorkerSheet(api: app.api, leaving: d.workerId, name: d.name, branch: branch,
                                   branchName: d.branchName ?? "", unit: unit) {
                    Task {
                        await model.load()
                        await app.scope?.employees.load()
                    }
                }
            }
        }
        .sheet(item: $owner) { sheet in
            MakeOwnerSheet(model: sheet.model) {
                model.notice = .ownerPromoted
                Task { await model.load() }
            }
        }
        .confirmationDialog(
            Text("control.workerAdmin.deleteTitle \(model.detail?.name ?? "")"),
            isPresented: $confirmDelete, titleVisibility: .visible
        ) {
            Button("control.workerAdmin.deleteConfirm", role: .destructive) {
                Task { await deleteWorker() }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("control.workerAdmin.deleteBody \(model.detail?.name ?? "")")
        }
        .confirmationDialog(
            Text("control.workerAdmin.deleteTitle \(model.detail?.name ?? "")"),
            isPresented: Binding(
                get: { model.deleteFix != nil },
                set: { if !$0 { model.deleteFix = nil } }),
            titleVisibility: .visible
        ) {
            if let fix = model.deleteFix {
                Button(role: .destructive) {
                    Task { await deleteWorker(adding: fix) }
                } label: {
                    switch fix {
                    case .closeShift: Text("control.workerAdmin.deleteOnShiftGo")
                    case .takeBack: Text("control.workerAdmin.deleteHoldsStockGo")
                    }
                }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            // A forgotten open shift or stock still on their station today: explained, with
            // the one tap that settles it and deletes.
            switch model.deleteFix {
            case .closeShift: Text("control.workerAdmin.deleteOnShift \(model.detail?.name ?? "")")
            case .takeBack: Text("control.workerAdmin.deleteHoldsStock \(model.detail?.name ?? "")")
            case nil: EmptyView()
            }
        }
        .confirmationDialog(
            model.addingTotal > 0
                ? Text("control.employee.addConfirm \(model.addingTotal) \(unit) \(model.detail?.name ?? "")")
                : Text("control.employee.removePending \(model.removingTotal) \(unit) \(model.detail?.name ?? "")"),
            isPresented: $confirmAdd, titleVisibility: .visible
        ) {
            Button {
                Task { await model.sendAdding(removedNote: String(localized: "control.employee.removedNote")) }
            } label: {
                if model.addingTotal > 0 {
                    Text("control.employee.addConfirmGo \(model.addingTotal) \(unit)")
                } else {
                    Text("control.employee.removeConfirm")
                }
            }
            Button("control.employee.addClear", role: .destructive) { model.clearAdding() }
            Button("action.cancel", role: .cancel) {}
        } message: {
            // Adding and taking off at once: the dialog's title says the addition, this the rest.
            if model.addingTotal > 0, model.removingTotal > 0 {
                Text("control.employee.removePending \(model.removingTotal) \(unit) \(model.detail?.name ?? "")")
            }
        }
        .fullScreenCover(isPresented: $camera) {
            CameraCapture { captured in
                camera = false
                if let captured { Task { await model.setPhoto(captured.jpeg) } }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $library) {
            CameraCapture(source: .photoLibrary) { captured in
                library = false
                if let captured { Task { await model.setPhoto(captured.jpeg) } }
            }
        }
        .confirmationDialog("control.employee.photo", isPresented: $photoMenu, titleVisibility: .visible) {
            if CameraCapture.hasCamera {
                Button("photo.take") { camera = true }
            }
            Button("control.employee.photoLibrary") { library = true }
            Button("action.cancel", role: .cancel) {}
        }
        .sensoryFeedback(.success, trigger: model.notice == .stockAdded)
    }

    /// "מחיקת עובד/ת" confirmed: delete, then back to the list with a banner there.
    private func deleteWorker(adding fix: EmployeeDetailModel.DeleteFix? = nil) async {
        guard let name = model.detail?.name, let out = await model.deleteWorker(adding: fix) else { return }
        let employees = app.scope?.employees
        employees?.removed = EmployeesModel.RemovedWorker(name: name, archived: out.archived)
        dismiss()
        await employees?.load()
        await employees?.loadWorkers()
    }

    // MARK: managing the worker

    /// "ניהול העובד/ת" (`staff:manage`): "הפיכה לבעלים" (owners only) and "מחיקת עובד/ת".
    private func adminSection(_ d: EmployeeDetailOut) -> some View {
        let caps = app.session.capabilities
        return VStack(alignment: .leading, spacing: Space.s2) {
            Text("control.workerAdmin.title").sectionTitle()
            if let problem = model.adminProblem {
                ProblemBanner(error: problem)
            }
            // The till PIN (`shop:manage`) and the worker's own sign-in (`staff:manage`).
            WorkerAccessSection(api: app.api, workerID: d.workerId, name: d.name, bundle: d.bundle)
                .padding(Space.s3)
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
            VStack(spacing: Space.s2) {
                // Name, phone, rates for the estimates, stands, active (WP5's details form).
                if caps.manageShop {
                    WorkerDetailsButton(workerID: d.workerId) {
                        Task {
                            await model.load()
                            await app.scope?.employees.load()
                        }
                    }
                }
                if caps.isOwner {
                    Button {
                        owner = OwnerSheet(model: MakeOwnerModel(
                            api: app.api, workerID: d.workerId, name: d.name, email: d.googleEmail,
                            hasPassword: app.session.me?.user.hasPassword ?? true, hasSms: app.session.hasSms))
                    } label: {
                        Label("control.workerAdmin.makeOwner", systemImage: "crown")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glass)
                    .tint(BrandColor.meadow)
                }
                Button(role: .destructive) {
                    model.adminProblem = nil
                    confirmDelete = true
                } label: {
                    Label("control.workerAdmin.delete", systemImage: "trash")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glass)
                .disabled(model.busy)
            }
            .padding(Space.s3)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        }
        .padding(.top, Space.s4)
    }

    /// The business's unit word: the detail carries none, so the employees list's or the home's.
    private var unit: String {
        let th = app.scope?.employees.employees?.thresholds ?? app.scope?.control.control?.thresholds
        return th?.unit(locale: locale) ?? StockUnit.word(he: nil, en: nil, locale: locale)
    }

    // MARK: header

    private func header(_ d: EmployeeDetailOut) -> some View {
        HStack(alignment: .center, spacing: Space.s4) {
            ZStack(alignment: .bottomTrailing) {
                if let jpeg = model.photo.jpeg, let image = UIImage(data: jpeg), model.photo.isUploading {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 72, height: 72).clipShape(.circle)
                        .overlay(ProgressView())
                } else {
                    WorkerFace(name: d.name, photo: d.photoUrl, size: 72, id: d.workerId)
                }
                if app.session.capabilities.manageOps {
                    Button { photoMenu = true } label: {
                        Image(systemName: "camera.fill")
                            .font(.caption)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(d.photoUrl == nil ? Text("control.employee.photoAdd") : Text("control.employee.photoChange"))
                }
            }
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(d.name)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(BrandColor.ink)
                    .lineLimit(2)
                HStack(spacing: Space.s2) {
                    if let stand = d.branchName {
                        Label {
                            Text(stand).lineLimit(1).truncationMode(.tail)
                        } icon: {
                            Image(systemName: "mappin.and.ellipse")
                        }
                    }
                    if let number = d.number {
                        Text(verbatim: Bidi.ltr("#\(number)")).monospacedDigit()
                    }
                }
                .font(.subheadline)
                .foregroundStyle(BrandColor.inkMuted)
                if app.session.capabilities.manageOps {
                    Button {
                        moving = true
                    } label: {
                        Label(
                            LocalizedStringKey(
                                (d.branchIds ?? []).isEmpty ? "control.employee.standAssign" : "control.employee.standChange"),
                            systemImage: "arrow.left.arrow.right")
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .tint(BrandColor.meadow)
                    if let branch = d.branchId, (d.branchIds ?? []).contains(branch) {
                        Button {
                            replacing = true
                        } label: {
                            Label("control.replace.button", systemImage: "person.2.badge.gearshape")
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .tint(BrandColor.meadow)
                    }
                    Button {
                        gmail = true
                    } label: {
                        if let email = d.googleEmail {
                            Label {
                                Text(verbatim: email).lineLimit(1).truncationMode(.middle)
                            } icon: {
                                Image(systemName: "envelope")
                            }
                        } else {
                            Label("control.employee.gmailAdd", systemImage: "envelope")
                        }
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .tint(BrandColor.meadow)
                }
                if app.session.capabilities.manageStaff {
                    Button {
                        role = true
                    } label: {
                        Label {
                            if let bundle = d.bundle {
                                Text(RoleCopy.name(bundle))
                            } else {
                                Text("control.employee.role")
                            }
                        } icon: {
                            Image(systemName: "person.badge.key")
                        }
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .tint(BrandColor.meadow)
                    .accessibilityHint(Text("control.employee.roleChange"))
                }
                HStack(spacing: Space.s2) {
                    StatusChip(status: d.status)
                    PresenceChipView(presence: d.presence)
                }
                if case .failed = model.photo.state {
                    Button("action.retry") { Task { await model.retryPhoto() } }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, Space.s2)
    }

    /// Left · expected from the stock · actual · value left; one number each, equal heights;
    /// the expected revenue's calculation folded under them.
    private func numbers(_ d: EmployeeDetailOut) -> some View {
        Grid(horizontalSpacing: Space.s2, verticalSpacing: Space.s2) {
            GridRow {
                StatTile(
                    value: StockLevel.showsFraction(left: d.left, supplied: d.supplied) ? String(d.left) : "—",
                    label: Text("control.leftUnit \(unit)"),
                    detail: d.supplied > 0 ? Text("control.ofSupplied \(d.supplied)") : Text("control.status.none"))
                StatTile(
                    value: d.expectedAgorot.map { fmt.money(ControlMoney.whole($0)) } ?? "—",
                    label: Text("control.employee.expected"),
                    detail: Text("control.employee.expectedDetail"))
            }
            GridRow {
                StatTile(
                    value: fmt.money(ControlMoney.whole(d.actualAgorot ?? d.salesAgorot)),
                    label: Text("control.employee.actual"),
                    detail: Text("control.salesCount \(d.salesCount)"))
                StatTile(
                    value: (d.remainingValueAgorot ?? model.stockValueAgorot).map { fmt.money(ControlMoney.whole($0)) } ?? "—",
                    label: Text("control.employee.value"),
                    detail: Text("control.employee.valueDetail"))
            }
            GridRow {
                ExpectedBreakdownView(lines: d.expectedLines ?? [], unit: unit)
                    .gridCellColumns(2)
            }
        }
    }

    // MARK: stock

    @ViewBuilder
    private func stockPane(_ d: EmployeeDetailOut) -> some View {
        if d.stationId == nil {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text("control.employee.noStation").font(.headline).foregroundStyle(BrandColor.ink)
                if app.session.capabilities.supply {
                    NavigationLink(value: ControlRoute.openDay(worker: d.workerId, branch: d.branchId)) {
                        Text("control.openDay").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                }
            }
            .padding(Space.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        } else {
            let rows = model.stockRows(locale: locale)
            let canAdd = d.canManage && d.branchId != nil
            VStack(spacing: 0) {
                ForEach(rows) { r in
                    WorkerStockRowView(row: r, adding: model.addingCount(r.productId), canAdd: canAdd) { delta in
                        model.bump(r.productId, by: delta)
                    }
                    if r.id != rows.last?.id { Divider().padding(.leading, 72) }
                }
            }
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
            if canAdd {
                Text("control.employee.stepperHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            if let s = suggestions(d).first {
                RecommendationCard(suggestion: s, canAct: app.session.capabilities.supply) { suggestion = s }
            }
        }
    }

    /// "סה״כ +N" and/or "להוריד N … מ{name}?", then "הוסף" or "אישור והורדה" (confirmed again).
    private var addBar: some View {
        HStack(spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                if model.addingTotal > 0 {
                    Text("control.openDay.total \(model.addingTotal) \(unit)")
                        .font(.headline)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                if model.removingTotal > 0 {
                    Text("control.employee.removePending \(model.removingTotal) \(unit) \(model.detail?.name ?? "")")
                        .font(model.addingTotal > 0 ? Font.footnote : Font.headline)
                        .monospacedDigit()
                        .foregroundStyle(model.addingTotal > 0 ? BrandColor.inkMuted : BrandColor.ink)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: Space.s2)
            Button { confirmAdd = true } label: {
                HStack(spacing: Space.s2) {
                    if model.busy { ProgressView() }
                    if model.addingTotal > 0 {
                        Text("control.openDay.addSubmit \(model.addingTotal) \(unit)").lineLimit(1).minimumScaleFactor(0.8)
                    } else {
                        Text("control.employee.removeConfirm").lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .frame(minHeight: 44)
                .padding(.horizontal, Space.s2)
            }
            .buttonStyle(.glassProminent)
            .disabled(model.busy)
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.lg))
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s2)
    }

    // MARK: activity

    @ViewBuilder
    private func activityPane(_ d: EmployeeDetailOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if let confirmed = d.receivedConfirmedAt {
                Label("control.employee.confirmedAt \(fmt.clock(confirmed))", systemImage: "checkmark.circle")
            } else if d.stationId != nil {
                Label("control.employee.notConfirmed", systemImage: "hourglass")
            }
        }
        .font(.footnote)
        .foregroundStyle(BrandColor.inkMuted)
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("control.employee.till").sectionTitle()
            TillGrid(till: d.till)
        }
        // Stand presence: today's times away (only when the business uses it).
        if d.presence != nil || d.absences != nil {
            AbsencesTimeline(absences: d.absences ?? [])
        }
        history(d)
        if !d.discounts.isEmpty { discounts(d) }
        if !d.transfers.isEmpty { transfers(d) }
    }

    private func history(_ d: EmployeeDetailOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("control.employee.history").sectionTitle()
            if d.history.isEmpty {
                Text("control.employee.historyEmpty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(d.history) { h in
                        HStack(alignment: .top, spacing: Space.s3) {
                            Text(verbatim: Bidi.ltr(h.quantity > 0 ? "+\(h.quantity)" : "\(h.quantity)"))
                                .font(.headline)
                                .monospacedDigit()
                                .frame(minWidth: 44, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: "\(String(localized: ControlCopy.historyKind(h.kind))) · \(h.product(locale: locale))")
                                    .font(.subheadline.weight(.semibold))
                                Text(verbatim: "\(h.by ?? "—") · \(fmt.clock(h.at))")
                                    .font(.caption)
                                    .foregroundStyle(BrandColor.inkMuted)
                                if let note = h.note, !note.isEmpty {
                                    Text(note).font(.caption).foregroundStyle(BrandColor.inkMuted)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(Space.s3)
                        .accessibilityElement(children: .combine)
                        if h.id != d.history.last?.id { Divider() }
                    }
                }
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
            }
        }
    }

    private func discounts(_ d: EmployeeDetailOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("control.employee.discounts").sectionTitle()
            ForEach(d.discounts) { x in
                HStack(spacing: Space.s3) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("control.employee.discountLine \(x.pct) \(fmt.money(x.amountAgorot))")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        Text(verbatim: "\(x.reason) · \(fmt.clock(x.at))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                    Spacer()
                    if x.reviewed {
                        Label("control.employee.reviewed", systemImage: "checkmark.seal").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    } else if app.session.capabilities.manageOps {
                        Button("control.action.discountGo") { Task { await model.reviewDiscount(x) } }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                            .disabled(model.busy)
                    }
                }
                .padding(Space.s3)
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
            }
        }
    }

    private func transfers(_ d: EmployeeDetailOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("control.employee.transfers").sectionTitle()
            ForEach(d.transfers) { t in
                PendingTransferRow(transfer: t, canCancel: app.session.capabilities.supply, busy: model.busy) {
                    Task { await model.cancel(t) }
                }
            }
        }
    }

    // MARK: transfer recommendation

    /// The control center's suggestions that involve this worker's stand.
    private func suggestions(_ d: EmployeeDetailOut) -> [StandTransferSuggestionOut] {
        guard let branch = d.branchId else { return [] }
        return (app.scope?.control.control?.suggestions ?? []).filter { $0.toBranchId == branch || $0.fromBranchId == branch }
    }

    @ViewBuilder
    private func transferPane(_ d: EmployeeDetailOut) -> some View {
        let list = suggestions(d)
        if list.isEmpty {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text("control.employee.noRecommendation").font(.headline).foregroundStyle(BrandColor.ink)
                Text("control.employee.noRecommendationBody").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                NavigationLink(value: ControlRoute.transfers) {
                    Text("control.transfersTitle").font(.subheadline.weight(.semibold))
                }
            }
            .padding(Space.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        } else {
            ForEach(list) { s in
                RecommendationCard(suggestion: s, canAct: app.session.capabilities.supply) { suggestion = s }
            }
        }
    }
}

/// "מלאי חסר" / "מלאי נמוך" / "מלאי תקין" as a soft chip in the status colour.
struct StatusChip: View {
    let status: StockStatus

    var body: some View {
        StatusLabel(status: status)
            .padding(.horizontal, Space.s2)
            .padding(.vertical, 2)
            .background(status.color.opacity(0.12), in: .capsule)
    }
}

/// One kind on the worker's stock tab: photo, name, price, −/left/+ (the + adds stock after a
/// confirmation; − takes back what was typed), the status dot.
/// "כניסה עם Google": the worker's Gmail (`PUT /v1/stall-ops/workers/{id}/google`); with it
/// they tap "Continue with Google" instead of waiting for an SMS code. Empty removes it.
struct WorkerGmailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: EmployeeDetailModel
    let name: String
    let current: String
    @State private var email = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("control.employee.gmailPlaceholder", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .environment(\.layoutDirection, .leftToRight)
                        .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
                } header: {
                    Text("control.employee.gmailLabel \(name)")
                } footer: {
                    Text("control.employee.gmailHint \(name)")
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }
                }
            }
            .navigationTitle(Text("control.employee.gmailTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("control.employee.gmailSave") {
                        Task { if await model.setGoogle(email) { dismiss() } }
                    }
                    .disabled(email.trimmingCharacters(in: .whitespaces) == current || model.busy)
                }
            }
            .onAppear {
                email = current
                model.problem = nil
            }
        }
        .presentationDetents([.medium])
    }
}

/// "החלף דוכן": the stands a worker works at (one or more), saved with
/// `PUT /v1/stall-ops/workers/{id}/stand`. Today's stock stays at the old stand until it closes.
struct WorkerStandSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: EmployeeDetailModel
    let name: String
    let current: [UUID]
    @State private var picked: Set<UUID> = []

    var body: some View {
        NavigationStack {
            List {
                if let problem = model.problem {
                    ProblemBanner(error: problem)
                        .listRowBackground(Color.clear)
                }
                Section {
                    if model.stands.isEmpty {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    ForEach(model.stands) { stand in
                        Button {
                            if picked.contains(stand.id) { picked.remove(stand.id) } else { picked.insert(stand.id) }
                        } label: {
                            HStack(spacing: Space.s3) {
                                Image(systemName: picked.contains(stand.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(picked.contains(stand.id) ? BrandColor.meadow : BrandColor.inkMuted)
                                Text(stand.name).foregroundStyle(BrandColor.ink)
                                Spacer(minLength: 0)
                                if current.contains(stand.id) {
                                    Text("control.employee.standCurrent")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(BrandColor.inkMuted)
                                }
                            }
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(picked.contains(stand.id) ? .isSelected : [])
                    }
                } footer: {
                    Text("control.employee.standHint")
                }
            }
            .navigationTitle(Text("control.employee.standTitle \(name)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("control.employee.standSave") {
                        Task {
                            let ids = model.stands.map(\.id).filter { picked.contains($0) }
                            if await model.setStands(ids) { dismiss() }
                        }
                    }
                    .disabled(picked.isEmpty || model.busy)
                }
            }
            .task {
                picked = Set(current)
                model.problem = nil
                await model.loadStands()
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct WorkerStockRowView: View {
    @Environment(\.fmt) private var fmt
    let row: WorkerStockRow
    let adding: Int
    let canAdd: Bool
    let bump: (Int) -> Void

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        HStack(spacing: Space.s3) {
            ProductThumb(name: row.name(locale: locale), path: row.photoUrl, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name(locale: locale))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                    .lineLimit(2)
                if let price = row.priceAgorot {
                    Text(fmt.money(price)).font(.footnote).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                }
                EtaLabel(minutes: row.etaMin, confidence: row.etaConfidence)
                    .font(.caption)
            }
            Spacer(minLength: Space.s2)
            HStack(spacing: Space.s1) {
                if canAdd {
                    Button { bump(-1) } label: {
                        Image(systemName: "minus").frame(width: 32, height: 32)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    // Down to nothing left: below what they hold takes stock off (a correction).
                    .disabled(row.left + adding <= 0)
                    .accessibilityLabel(Text("control.openDay.less"))
                }
                VStack(spacing: 0) {
                    Text(verbatim: String(row.left))
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(BrandColor.ink)
                    if adding > 0 {
                        Text(verbatim: Bidi.ltr("+\(adding)"))
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(BrandColor.meadow)
                    } else if adding < 0 {
                        Text(verbatim: Bidi.ltr("\u{2212}\(-adding)"))
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(BrandColor.danger)
                    }
                }
                .frame(minWidth: 32)
                if canAdd {
                    Button { bump(1) } label: {
                        Image(systemName: "plus").frame(width: 32, height: 32)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(Text("control.openDay.more"))
                }
            }
            StatusDot(status: row.status, size: 10)
        }
        .padding(.horizontal, Space.s3)
        .padding(.vertical, Space.s2)
        .frame(minHeight: 64)
        .accessibilityElement(children: .contain)
    }
}

/// The transfer recommendation, highlighted: the server's sentence and one tap to open it.
struct RecommendationCard: View {
    let suggestion: StandTransferSuggestionOut
    let canAct: Bool
    let open: () -> Void

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: Space.s3) {
                Image(systemName: "lightbulb")
                    .font(.title3)
                    .foregroundStyle(BrandColor.gallopInk)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("control.employee.recommendation")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BrandColor.ink)
                    SmartTransferTags(suggestion: suggestion)
                    Text(suggestion.sentence(locale: locale))
                        .font(.footnote)
                        .foregroundStyle(BrandColor.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if canAct {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(BrandColor.gallopInk)
                }
            }
            .padding(Space.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrandColor.gallopSoft, in: .rect(cornerRadius: Radius.lg))
            .contentShape(.rect(cornerRadius: Radius.lg))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// One worker's screen while it loads.
struct DetailSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            HStack(spacing: Space.s4) {
                Circle().fill(BrandColor.surfaceSunken).frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "יוסי כהן").font(.title2.weight(.bold))
                    Text(verbatim: "כיכר רבין · #129").font(.subheadline)
                }
            }
            Grid(horizontalSpacing: Space.s2, verticalSpacing: Space.s2) {
                GridRow {
                    StatTile(value: "12", label: Text(verbatim: "זרים"), detail: Text(verbatim: "מתוך 34"))
                    StatTile(value: "₪120", label: Text(verbatim: "שווי"), detail: Text(verbatim: "מחירון"))
                    StatTile(value: "₪1,480", label: Text(verbatim: "מכירות"), detail: Text(verbatim: "12"))
                }
            }
            RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceSunken).frame(height: 240)
        }
        .redacted(reason: .placeholder)
        .accessibilityHidden(true)
    }
}

/// "תפקיד": a signed-in worker's role, each with one line on what it can do, saved with
/// `PUT /v1/stall-ops/workers/{id}/role` (the server moves their branch scope with it). Only the
/// owner gives or changes "מנהל/ת". Without a sign-in yet: with a phone on file the role comes
/// with an SMS sign-in (the server grants it); without a phone it is the invite instead.
struct WorkerRoleSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let model: EmployeeDetailModel
    let name: String
    let current: String?
    var hasPhone = false
    @State private var picked: InviteBundle = .stallEmployee

    private var isOwner: Bool { app.session.capabilities.isOwner }
    private var choices: [InviteBundle] { InviteBundle.allCases.filter { $0 != .manager || isOwner } }
    private var allowed: Bool { current != InviteBundle.manager.rawValue || isOwner }

    var body: some View {
        NavigationStack {
            if current == nil, !hasPhone, let employees = app.scope?.employees {
                InviteStep(
                    model: employees, workerID: model.workerID, name: name,
                    phone: employees.phone(of: model.workerID), closes: true)
            } else {
                List {
                    if let problem = model.roleProblem {
                        ProblemBanner(error: problem)
                            .listRowBackground(Color.clear)
                    }
                    if current == nil {
                        Text("control.roleSheet.withPhone \(name)")
                            .font(.subheadline)
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                    if !allowed {
                        Text("control.roleSheet.ownerOnly")
                            .font(.subheadline)
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                    Section {
                        ForEach(choices, id: \.self) { b in
                            Button {
                                picked = b
                            } label: {
                                HStack(alignment: .top, spacing: Space.s3) {
                                    Image(systemName: picked == b ? "largecircle.fill.circle" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(picked == b ? BrandColor.meadow : BrandColor.inkMuted)
                                    VStack(alignment: .leading, spacing: Space.s1) {
                                        HStack(spacing: Space.s2) {
                                            Text(InviteCopy.bundle(b))
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(BrandColor.ink)
                                            if current == b.rawValue {
                                                Text("control.roleSheet.current")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(BrandColor.inkMuted)
                                            }
                                        }
                                        Text(RoleCopy.describe(b))
                                            .font(.subheadline)
                                            .foregroundStyle(BrandColor.inkMuted)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: 44)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .disabled(!allowed)
                            .accessibilityAddTraits(picked == b ? .isSelected : [])
                        }
                    } footer: {
                        if picked == .shiftManager || picked == .branchManager {
                            Text("control.roleSheet.standsFollow")
                        }
                    }
                }
                .navigationTitle(Text("control.roleSheet.title \(name)"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("control.roleSheet.save") {
                            Task { if await model.setRole(picked) { dismiss() } }
                        }
                        .disabled(!allowed || picked.rawValue == current || model.busy)
                    }
                }
                .task {
                    picked = current.flatMap(InviteBundle.init(rawValue:)) ?? .stallEmployee
                    model.roleProblem = nil
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

enum RoleCopy {
    /// A role's name: a bundle's, or "תפקיד מותאם" for a custom role.
    static func name(_ bundle: String) -> LocalizedStringResource {
        if let b = InviteBundle(rawValue: bundle) { return InviteCopy.bundle(b) }
        return "control.role.custom"
    }

    static func describe(_ b: InviteBundle) -> LocalizedStringResource {
        switch b {
        case .stallEmployee: "control.role.desc.stallEmployee"
        case .shiftManager: "control.role.desc.shiftManager"
        case .branchManager: "control.role.desc.branchManager"
        case .finance: "control.role.desc.finance"
        case .supply: "control.role.desc.supply"
        case .manager: "control.role.desc.manager"
        }
    }
}

/// One row of "כל התחנות": the stand, today's workers (or "אין עובדים היום") and "סגור עכשיו",
/// then what's left of what was supplied and its status once anything was handed out.
struct AllStandsRow: View {
    let stand: ControlStandOut
    let unit: String

    var body: some View {
        HStack(spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(stand.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                    .lineLimit(1)
                Group {
                    if stand.workers.isEmpty {
                        Text("control.allStands.nobody")
                    } else {
                        Text(verbatim: stand.workers.joined(separator: ", "))
                    }
                }
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
                .lineLimit(1)
                if !stand.openNow {
                    Text("control.allStands.closed")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
            Spacer(minLength: Space.s2)
            VStack(alignment: .trailing, spacing: 2) {
                StockFraction(left: stand.left, supplied: stand.supplied, unit: unit)
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.ink)
                if stand.supplied > 0 { StatusLabel(status: stand.status) }
            }
        }
        .frame(minHeight: 48)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
