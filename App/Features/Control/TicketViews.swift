import EponaKit
import SwiftUI

/// "בקשות" (the web's `/ops/requests` and `/station/requests`): managers see the requests of their
/// stands (open / mine / decided / all) and answer, approve or reject them; an employee sees their
/// own requests and opens a new one ("פתח בקשה"). A row opens the request's thread.
struct TicketListView: View {
    @Environment(AppModel.self) private var app
    let area: TicketArea
    var openID: UUID? = nil
    /// "פתח בקשה": straight to a new one.
    var startNew = false
    @State private var started = false
    @State private var model: TicketListModel?
    @State private var open: OpenTicket?
    @State private var creating: NewTicketModel?

    struct OpenTicket: Identifiable, Hashable {
        let id: UUID
    }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(Text(area == .office ? LocalizedStringKey("tickets.inboxTitle") : LocalizedStringKey("tickets.myTitle")))
        .task {
            if model == nil { model = TicketListModel(api: app.api, area: area) }
            if open == nil, let openID { open = OpenTicket(id: openID) }
            if startNew, !started {
                started = true
                creating = NewTicketModel(api: app.api)
            }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: TicketListModel) -> some View {
        @Bindable var model = model
        SitePage(title: Text(area == .office ? LocalizedStringKey("tickets.inboxTitle") : LocalizedStringKey("tickets.myTitle")),
                 subtitle: area == .office ? "tickets.inboxHint" : "tickets.myHint") {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
            }
            if area == .station {
                Button {
                    creating = NewTicketModel(api: app.api)
                } label: {
                    Label("tickets.open", icon: "plus.bubble").frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.brandPrimary)
            } else {
                SiteChips(label: "tickets.filters", value: $model.filter, options: TicketLogic.InboxFilter.allCases.map { f in
                    (f, Text(TicketCopy.filter(f)), model.data.flatMap { Self.count(f, $0.counts) })
                })
                .onChange(of: model.filter) { _, _ in Task { await model.load() } }
                if let branches = model.data?.branches, branches.count > 1 {
                    SiteSelect(label: "tickets.stand", placeholder: "tickets.allStands", value: $model.branch,
                               options: branches.map { ($0.id, $0.name) }, none: "tickets.allStands")
                        .onChange(of: model.branch) { _, _ in Task { await model.load() } }
                }
            }
            if let counts = model.data?.counts, counts.unread > 0 {
                Text("tickets.unreadCount \(counts.unread)").font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            }
            if let tickets = model.data?.tickets {
                if tickets.isEmpty {
                    EmptyState(title: area == .office ? "tickets.inboxEmpty" : "tickets.myEmpty",
                               message: area == .office ? "tickets.inboxEmptyHint" : nil, symbol: "text.bubble")
                }
                VStack(spacing: Space.s2) {
                    ForEach(tickets) { t in
                        Button { open = OpenTicket(id: t.id) } label: {
                            TicketRowView(ticket: t, showOpener: area == .office)
                                .padding(Space.s3)
                                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                                .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
        }
        .refreshable { await model.load() }
        .sheet(item: $open, onDismiss: { Task { await model.load() } }) { t in
            NavigationStack {
                TicketDetailView(model: TicketDetailModel(api: app.api, area: area, ticketID: t.id),
                                 assignees: model.data?.assignees ?? [])
            }
        }
        .sheet(item: Binding(get: { creating.map { NewTicketItem(model: $0) } }, set: { creating = $0?.model })) { item in
            NewTicketSheet(model: item.model) { opened in
                creating = nil
                Task { await model.load() }
                open = OpenTicket(id: opened)
            }
        }
    }

    private static func count(_ filter: TicketLogic.InboxFilter, _ counts: TicketCountsOut) -> Int? {
        switch filter {
        case .active: counts.active
        case .mine: counts.mine
        case .decided, .all: nil
        }
    }

    struct NewTicketItem: Identifiable {
        let model: NewTicketModel
        var id: ObjectIdentifier { ObjectIdentifier(model) }
    }
}

/// The status as a word (and a tone), never colour alone.
struct TicketStatusBadge: View {
    let status: TicketStatus

    var body: some View {
        Text(TicketCopy.status(status))
            .font(.caption.weight(.semibold))
            .padding(.horizontal, Space.s2)
            .padding(.vertical, 2)
            .background(tint.opacity(0.16), in: .capsule)
            .foregroundStyle(BrandColor.ink)
    }

    private var tint: Color {
        switch TicketLogic.tone(status) {
        case .warning: BrandColor.warning
        case .info: BrandColor.info
        case .success: BrandColor.success
        case .danger: BrandColor.danger
        case .neutral: BrandColor.inkMuted
        }
    }
}

struct TicketRowView: View {
    let ticket: TicketOut
    let showOpener: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: symbol)
                .foregroundStyle(BrandColor.meadow)
                .frame(width: 40, height: 40)
                .background(BrandColor.meadowSoft, in: .rect(cornerRadius: Radius.md))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.s2) {
                    if ticket.unread {
                        Circle().fill(BrandColor.gallop).frame(width: 9, height: 9)
                            .accessibilityLabel(Text("tickets.new"))
                    }
                    title.font(.body.weight(ticket.unread ? .bold : .semibold)).foregroundStyle(BrandColor.ink)
                }
                Text(meta).font(.caption).foregroundStyle(BrandColor.inkMuted)
                if !ticket.body.isEmpty {
                    Text(verbatim: ticket.body).font(.subheadline).foregroundStyle(BrandColor.inkMuted).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: Space.s1) {
                TicketStatusBadge(status: ticket.status)
                if ticket.priority == .urgent || ticket.priority == .high {
                    Text(TicketCopy.priority(ticket.priority))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(BrandColor.danger)
                }
            }
        }
        .frame(minHeight: 56)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var title: Text {
        ticket.title.isEmpty ? Text(TicketCopy.kind(ticket.kind)) : Text(verbatim: ticket.title)
    }

    private var meta: String {
        [showOpener ? ticket.openerName : nil, ticket.branchName.isEmpty ? nil : ticket.branchName]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private var symbol: String {
        switch ticket.kind {
        case .saleEdit: "receipt"
        case .stockEdit: "shippingbox"
        case .restock: "shippingbox.and.arrow.backward"
        case .shift: "calendar.badge.clock"
        case .other: "text.bubble"
        }
    }
}

/// One request: what was asked, the photo, the decision, the actions of my side and the thread.
struct TicketDetailView: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    @State var model: TicketDetailModel
    let assignees: [TicketPersonOut]

    var body: some View {
        SitePage(title: title) {
            SiteSections {
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                if let d = model.detail {
                    summary(d.ticket, supply: d.supplyRequest)
                    if model.area == .office { managerActions(d.ticket) } else { employeeActions(d.ticket) }
                    thread(d)
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.close", systemImage: "xmark") { dismiss() }
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    private var title: Text {
        guard let t = model.detail?.ticket else { return Text("tickets.loading") }
        return t.title.isEmpty ? Text(TicketCopy.kind(t.kind)) : Text(verbatim: t.title)
    }

    @ViewBuilder
    private func summary(_ t: TicketOut, supply: SupplyRequestOut?) -> some View {
        Section {
            HStack(spacing: Space.s2) {
                TicketStatusBadge(status: t.status)
                Text(TicketCopy.kind(t.kind)).font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            Text("tickets.meta \(t.openerName) \(t.branchName) \(fmt.dateTime(t.createdAt))")
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
            if !t.body.isEmpty {
                Text(verbatim: t.body).font(.body).foregroundStyle(BrandColor.ink).textSelection(.enabled)
            }
            if t.stockMode == "count", let counted = t.counted {
                Text("tickets.asked.count \(product(t)) \(counted) \(t.expected ?? 0)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            } else if let q = t.quantity, t.stockMode == "waste" {
                Text("tickets.asked.waste \(q) \(product(t))").font(.subheadline.weight(.semibold))
            } else if let q = t.quantity, t.stockMode == "returned" {
                Text("tickets.asked.returned \(q) \(product(t))").font(.subheadline.weight(.semibold))
            } else if let supply {
                Text("tickets.asked.restock \(supply.quantity) \(supply.productName)")
                    .font(.subheadline.weight(.semibold))
            }
            if let url = t.photoUrl {
                RemoteImage(path: url, size: 220)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Text("tickets.photoAlt"))
            }
            if let decided = t.decidedAt {
                Group {
                    if t.status == .approved {
                        Text("tickets.decidedApproved \(t.decidedByName ?? "—") \(fmt.dateTime(decided))")
                    } else {
                        Text("tickets.decidedRejected \(t.decidedByName ?? "—") \(fmt.dateTime(decided))")
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
        }
    }

    private func product(_ t: TicketOut) -> String {
        (AppLocale.current == .en ? t.productEn : t.productHe) ?? t.productHe ?? "—"
    }

    @ViewBuilder
    private func managerActions(_ t: TicketOut) -> some View {
        if t.canDecide {
            Section {
                TextField("tickets.decisionNote", text: $model.note, axis: .vertical).fieldStyle()
                Button {
                    Task { await model.decide(approve: true) }
                } label: {
                    Label("tickets.approve", icon: "checkmark").frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.brandPrimary)
                .tint(BrandColor.meadow)
                .disabled(model.busy)
                Button {
                    Task { await model.decide(approve: false) }
                } label: {
                    Label("tickets.reject", icon: "xmark").frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.brandSecondary)
                .disabled(model.busy)
            } footer: {
                if t.linkType != nil { Text("tickets.linkedNote") }
            }
        }
        if TicketLogic.isActive(t.status) || t.status == .closed {
            Section {
                if t.status == .open {
                    Button("tickets.markInProgress") { Task { await model.setStatus("in_progress") } }
                        .frame(minHeight: 44)
                }
                if TicketLogic.isActive(t.status) {
                    Button("tickets.closeTicket") { Task { await model.setStatus("closed") } }
                        .frame(minHeight: 44)
                    LabeledContent("tickets.assignee") {
                        Picker("tickets.assignee", selection: Binding(
                            get: { t.assigneeUserId },
                            set: { user in Task { await model.assign(user) } })) {
                            Text("tickets.unassigned").tag(UUID?.none)
                            ForEach(assignees) { p in Text(p.name).tag(UUID?.some(p.userId)) }
                        }
                        .labelsHidden()
                    }
                    LabeledContent("tickets.priorityLabel") {
                        Picker("tickets.priorityLabel", selection: Binding(
                            get: { t.priority },
                            set: { p in Task { await model.setPriority(p) } })) {
                            ForEach(TicketPriority.allCases, id: \.self) { p in
                                Text(TicketCopy.priority(p)).tag(p)
                            }
                        }
                        .labelsHidden()
                    }
                } else {
                    Button("tickets.reopen") { Task { await model.setStatus("open") } }
                        .frame(minHeight: 44)
                }
            }
            .disabled(model.busy)
        }
    }

    @ViewBuilder
    private func employeeActions(_ t: TicketOut) -> some View {
        if t.canClose {
            Section {
                Button("tickets.withdraw", role: .destructive) { Task { await model.withdraw() } }
                    .frame(minHeight: 44)
                    .disabled(model.busy)
            }
        }
    }

    @ViewBuilder
    private func thread(_ d: TicketDetailOut) -> some View {
        Section("tickets.thread") {
            if d.messages.isEmpty {
                Text("tickets.threadEmpty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(d.messages) { m in
                VStack(alignment: m.mine ? .trailing : .leading, spacing: 2) {
                    Text(verbatim: "\(m.mine ? String(localized: "tickets.you") : m.authorName) · \(fmt.clock(m.createdAt))")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                    Text(verbatim: m.body)
                        .padding(Space.s2)
                        .background(m.mine ? BrandColor.meadowSoft : BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                        .foregroundStyle(BrandColor.ink)
                }
                .frame(maxWidth: .infinity, alignment: m.mine ? .trailing : .leading)
            }
            TextField("tickets.reply", text: $model.reply, axis: .vertical).fieldStyle()
                .lineLimit(1...5)
            Button {
                Task { await model.send() }
            } label: {
                Label("tickets.send", icon: "paperplane").frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(!model.canSend)
        }
    }
}

/// "פתח בקשה": the kind first (stock, restock, shift, other; a sale is corrected from the sales
/// list), then only that kind's fields.
struct NewTicketSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var model: NewTicketModel
    let opened: (UUID) -> Void

    private let kinds: [TicketKind] = [.stockEdit, .restock, .shift, .other]

    var body: some View {
        NavigationStack {
            Form {
                if let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
                if let kind = model.kind {
                    fields(kind)
                } else {
                    Section("tickets.newHint") {
                        ForEach(kinds, id: \.self) { k in
                            Button {
                                model.kind = k
                                model.quantity = k == .restock ? 1 : 0
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(TicketCopy.kind(k)).font(.headline).foregroundStyle(BrandColor.ink)
                                    Text(TicketCopy.kindHint(k)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                                }
                                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .siteGround()
            .navigationTitle(Text(model.kind.map(TicketCopy.kind) ?? "tickets.newTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                if model.kind != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("tickets.sendRequest") {
                            Task {
                                await model.send()
                                if let id = model.opened?.ticket.id { opened(id) }
                            }
                        }
                        .disabled(model.blocked != nil || model.busy)
                    }
                }
            }
            .task { await model.loadProducts() }
        }
    }

    @ViewBuilder
    private func fields(_ kind: TicketKind) -> some View {
        if kind == .stockEdit || kind == .restock {
            Section {
                Picker("tickets.product", selection: $model.product) {
                    Text("tickets.productPick").tag(UUID?.none)
                    ForEach(model.products) { p in
                        Text(AppLocale.current == .en && !p.nameEn.isEmpty ? p.nameEn : p.nameHe).tag(UUID?.some(p.productId))
                    }
                }
                if kind == .stockEdit {
                    Picker("tickets.stockMode", selection: $model.mode) {
                        Text("tickets.stockModes.count").tag("count")
                        Text("tickets.stockModes.waste").tag("waste")
                        Text("tickets.stockModes.returned").tag("returned")
                    }
                    .pickerStyle(.segmented)
                }
                Stepper(value: $model.quantity, in: (kind == .restock ? 1 : 0)...10_000) {
                    LabeledContent(model.mode == "count" && kind == .stockEdit ? LocalizedStringKey("tickets.countLabel") : LocalizedStringKey("tickets.quantity")) {
                        Text(verbatim: String(model.quantity)).monospacedDigit()
                    }
                }
                if kind == .stockEdit, model.mode == "waste" {
                    Picker("tickets.wasteReason", selection: $model.reason) {
                        Text("tickets.wasteReasonPick").tag(String?.none)
                        ForEach(TicketLogic.wasteReasons, id: \.self) { r in
                            Text(TicketCopy.waste(r)).tag(String?.some(r))
                        }
                    }
                }
            }
        }
        Section {
            if kind == .shift || kind == .other {
                TextField("tickets.titleLabel", text: $model.title)
            }
            TextField(kind == .shift || kind == .other ? LocalizedStringKey("tickets.bodyLabel") : LocalizedStringKey("tickets.noteLabel"),
                      text: $model.body, axis: .vertical)
                .lineLimit(3...8)
            Toggle("tickets.urgent", isOn: $model.urgent)
        }
    }
}

/// The copy of the requests' fixed words (one literal key per value, so the catalog check sees
/// every one).
enum TicketCopy {
    static func status(_ s: TicketStatus) -> LocalizedStringKey {
        switch s {
        case .open: "tickets.status.open"
        case .inProgress: "tickets.status.in_progress"
        case .approved: "tickets.status.approved"
        case .rejected: "tickets.status.rejected"
        case .closed: "tickets.status.closed"
        }
    }

    static func kind(_ k: TicketKind) -> LocalizedStringKey {
        switch k {
        case .saleEdit: "tickets.kinds.sale_edit"
        case .stockEdit: "tickets.kinds.stock_edit"
        case .restock: "tickets.kinds.restock"
        case .shift: "tickets.kinds.shift"
        case .other: "tickets.kinds.other"
        }
    }

    static func kindHint(_ k: TicketKind) -> LocalizedStringKey {
        switch k {
        case .saleEdit: "tickets.kindHints.sale_edit"
        case .stockEdit: "tickets.kindHints.stock_edit"
        case .restock: "tickets.kindHints.restock"
        case .shift: "tickets.kindHints.shift"
        case .other: "tickets.kindHints.other"
        }
    }

    static func priority(_ p: TicketPriority) -> LocalizedStringKey {
        switch p {
        case .low: "tickets.priority.low"
        case .normal: "tickets.priority.normal"
        case .high: "tickets.priority.high"
        case .urgent: "tickets.priority.urgent"
        }
    }

    static func filter(_ f: TicketLogic.InboxFilter) -> LocalizedStringKey {
        switch f {
        case .active: "tickets.filter.active"
        case .mine: "tickets.filter.mine"
        case .decided: "tickets.filter.decided"
        case .all: "tickets.filter.all"
        }
    }

    static func waste(_ reason: String) -> LocalizedStringKey {
        switch reason {
        case "wilted": "tickets.waste.wilted"
        case "broken": "tickets.waste.broken"
        case "damaged": "tickets.waste.damaged"
        case "stolen": "tickets.waste.stolen"
        default: "tickets.waste.other"
        }
    }
}
