import EponaKit
import SwiftUI

// Sales and finance: event quotes, invoices, subscriptions, gift cards, WhatsApp ordering.
// The builders, settings and simulator these screens open live in the *WP2.swift files.

// MARK: quotes

enum QuoteCopy {
    static func status(_ s: QuoteStatus) -> LocalizedStringResource {
        switch s {
        case .draft, .unknown: "quotes.status.draft"
        case .sent: "quotes.status.sent"
        case .viewed: "quotes.status.viewed"
        case .accepted: "quotes.status.accepted"
        case .depositPaid: "quotes.status.depositPaid"
        case .scheduled: "quotes.status.scheduled"
        case .delivered: "quotes.status.delivered"
        case .closed: "quotes.status.closed"
        case .declined: "quotes.status.declined"
        case .expired: "quotes.status.expired"
        }
    }

    static func stage(_ s: QuoteStage) -> LocalizedStringResource {
        switch s {
        case .drafts: "quotes.stage.drafts"
        case .waiting: "quotes.stage.waiting"
        case .won: "quotes.stage.won"
        case .done: "quotes.stage.done"
        case .lost: "quotes.stage.lost"
        }
    }

    static func event(_ e: EventType) -> LocalizedStringResource {
        switch e {
        case .wedding: "quotes.event.wedding"
        case .barMitzvah: "quotes.event.barMitzvah"
        case .conference: "quotes.event.conference"
        case .office: "quotes.event.office"
        case .hotel: "quotes.event.hotel"
        case .`private`: "quotes.event.private"
        case .other, .unknown: "quotes.event.other"
        }
    }

    /// The board move as a verb ("Mark accepted", "Back to draft").
    static func move(_ s: QuoteStatus) -> LocalizedStringResource {
        switch s {
        case .draft: "quotes.move.draft"
        case .accepted: "quotes.move.accepted"
        case .depositPaid: "quotes.move.depositPaid"
        case .scheduled: "quotes.move.scheduled"
        case .delivered: "quotes.move.delivered"
        case .closed: "quotes.move.closed"
        case .declined: "quotes.move.declined"
        case .expired: "quotes.move.expired"
        default: "quotes.move.other"
        }
    }
}

/// The pipeline by stage (drafts, waiting for an answer, won, done, lost).
struct QuotesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: QuotesModel
    @State private var building = false
    @State private var opened: QuoteRoute?

    var body: some View {
        List {
            Section {
                StatPill(title: "quotes.pipeline", value: fmt.money(model.pipelineAgorot))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: Space.s2) {
                        HStack(spacing: Space.s2) {
                            ForEach(QuoteStage.allCases, id: \.self) { s in
                                stageChip(s)
                            }
                        }
                        .padding(.vertical, Space.s1)
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            Section {
                if model.loaded && model.visible.isEmpty {
                    Text("quotes.none").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(model.visible) { q in
                    NavigationLink(value: QuoteRoute(id: q.id)) { QuoteCardRow(quote: q) }
                }
            }
            if model.loaded {
                QuoteUpcomingSection(fulfilments: model.fulfilments)
            }
        }
        .siteGround()
        .navigationTitle(Text("hub.quotes"))
        .navigationDestination(for: QuoteRoute.self) { route in
            QuoteDetailView(model: model, id: route.id)
        }
        .navigationDestination(item: $opened) { route in
            QuoteDetailView(model: model, id: route.id)
        }
        .toolbar {
            if app.session.capabilities.manageShop {
                ToolbarItem(placement: .primaryAction) {
                    Button("quotes.builder.new", systemImage: "plus") { building = true }
                }
            }
        }
        .sheet(isPresented: $building) {
            QuoteBuilderSheet(quote: nil) { out in
                Task { await model.saved(out) }
                opened = QuoteRoute(id: out.id)
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    /// A stage of the pipeline with its count, as a glass chip (the selected one tinted).
    private func stageChip(_ s: QuoteStage) -> some View {
        let on = model.stage == s
        return Button {
            model.stage = s
        } label: {
            Text(verbatim: String(localized: QuoteCopy.stage(s)) + " · " + String(model.count(s)))
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s2)
        }
        .buttonStyle(.plain)
        .brandSurface(on ? .regular.tint(BrandColor.meadow.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct QuoteRoute: Hashable { let id: UUID }

struct QuoteCardRow: View {
    @Environment(\.fmt) private var fmt
    let quote: QuoteCardOut

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(alignment: .firstTextBaseline) {
                Text(quote.title.isEmpty ? quote.contactName : quote.title).font(.body.weight(.semibold)).lineLimit(1)
                Spacer()
                Text(fmt.money(quote.totalAgorot)).font(.body.weight(.semibold)).monospacedDigit()
            }
            HStack(spacing: Space.s2) {
                ToneBadge(text: Text(QuoteCopy.status(quote.status)), tone: StatusTone.quote(quote.status))
                Text(QuoteCopy.event(quote.eventType))
                if let d = quote.eventDate { Text(fmt.day(d)).monospacedDigit() }
                Text(verbatim: "#\(quote.number)").monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(BrandColor.inkMuted)
            if let change = quote.changeRequest, !change.isEmpty {
                Label(change, systemImage: "exclamationmark.bubble").font(.caption).foregroundStyle(BrandColor.warning).lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A quote: customer, event, lines and totals, its history; send or share the link, the
/// board's moves, and the PDF (QuickLook / share).
struct QuoteDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    let model: QuotesModel
    let id: UUID
    @State private var quote: QuoteOut?
    @State private var link: URL?
    @State private var sent = false
    @State private var editing = false
    @State private var deleting = false
    @State private var copied: QuoteRoute?

    var body: some View {
        let canManage = app.session.capabilities.manageShop
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear)
            }
            if let q = quote {
                Section {
                    HStack {
                        ToneBadge(text: Text(QuoteCopy.status(q.status)), tone: StatusTone.quote(q.status))
                        Spacer()
                        Text(verbatim: "#\(q.number)").monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                    }
                    LabeledContent("quotes.customer") { Text(q.companyName ?? q.contactName) }
                    if q.companyName != nil { LabeledContent("quotes.contact") { Text(q.contactName) } }
                    if let phone = q.contactPhone { LabeledContent("quotes.phone") { Text(fmt.phone(phone)) } }
                    LabeledContent("quotes.event") { Text(QuoteCopy.event(q.eventType)) }
                    if let d = q.eventDate {
                        LabeledContent("quotes.date") { Text(fmt.day(d) + (q.eventTime.map { " " + Bidi.ltr($0) } ?? "")) }
                    }
                    if let venue = q.venue { LabeledContent("quotes.venue") { Text(venue) } }
                    if let until = q.validUntil { LabeledContent("quotes.validUntil") { Text(fmt.day(until)) } }
                    if let change = q.changeRequest, !change.isEmpty {
                        Label(change, systemImage: "exclamationmark.bubble").foregroundStyle(BrandColor.warning)
                    }
                }
                Section("quotes.items") {
                    ForEach(Array(q.lines.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading) {
                                Text(line.description)
                                Text("quotes.lineQty \(line.quantity) \(fmt.money(line.unitAgorot))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                            Spacer()
                            Text(fmt.money(line.totalAgorot)).monospacedDigit()
                        }
                    }
                    if q.deliveryFeeAgorot > 0 { amountRow("quotes.delivery", q.deliveryFeeAgorot) }
                    if q.setupFeeAgorot > 0 { amountRow("quotes.setup", q.setupFeeAgorot) }
                    if q.discountAgorot > 0 { amountRow("quotes.discount", -q.discountAgorot) }
                    amountRow("quotes.vat", q.vatAgorot)
                    HStack {
                        Text("quotes.total").font(.headline)
                        Spacer()
                        Text(fmt.money(q.totalAgorot, always: true)).font(.headline).monospacedDigit()
                    }
                    if q.depositAgorot > 0 {
                        HStack {
                            Text("quotes.deposit")
                            Spacer()
                            if q.depositPaidAt != nil { BrandIcon("checkmark.circle.fill").foregroundStyle(BrandColor.success) }
                            Text(fmt.money(q.depositAgorot)).monospacedDigit()
                        }
                    }
                }
                Section {
                    FilePreviewButton(title: "quotes.pdf") { await model.pdf(q) }
                    if canManage && QuoteMoves.canSend(q.status) {
                        Button("quotes.sendMessage", systemImage: "paperplane") {
                            Task {
                                if let out = await model.send(q.id, byMessage: true) {
                                    quote = out.quote
                                    link = URL(string: out.url)
                                    sent = out.delivered != nil
                                }
                            }
                        }
                        .disabled(model.busy || q.contactPhone == nil)
                        Button("quotes.makeLink", systemImage: "link") {
                            Task {
                                if let out = await model.send(q.id, byMessage: false) {
                                    quote = out.quote
                                    link = URL(string: out.url)
                                }
                            }
                        }
                        .disabled(model.busy)
                    }
                    if let link {
                        ShareLink(item: link) {
                            Label("quotes.shareLink", icon: "square.and.arrow.up")
                        }
                        if sent { Text("quotes.sent").font(.caption).foregroundStyle(BrandColor.success) }
                    }
                } header: {
                    Text("quotes.customerLink")
                }
                QuoteDocumentsSection(model: model, quote: q, canManage: canManage) { quote = $0 }
                if canManage && !QuoteBuilderRules.moves(from: q.status).isEmpty {
                    Section("quotes.moves") {
                        ForEach(QuoteBuilderRules.moves(from: q.status), id: \.self) { target in
                            Button(role: target == .declined ? .destructive : nil) {
                                Task { if let out = await model.move(q.id, to: target) { quote = out } }
                            } label: {
                                Text(QuoteCopy.move(target))
                            }
                            .disabled(model.busy)
                        }
                    }
                }
                if !q.events.isEmpty {
                    Section("quotes.history") {
                        ForEach(Array(q.events.reversed().enumerated()), id: \.offset) { _, e in
                            HStack {
                                Text(verbatim: e.kind).environment(\.layoutDirection, .leftToRight)
                                Spacer()
                                Text(fmt.dateTime(e.createdAt)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                            .font(.subheadline)
                        }
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .siteGround()
        .navigationTitle(Text(quote?.title ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { detailToolbar(canManage: canManage) }
        .sheet(isPresented: $editing) {
            QuoteBuilderSheet(quote: quote) { out in
                quote = out
                Task { await model.saved(out) }
            }
        }
        .navigationDestination(item: $copied) { route in
            QuoteDetailView(model: model, id: route.id)
        }
        .confirmationDialog(Text("quotes.builder.deleteConfirm"), isPresented: $deleting, titleVisibility: .visible) {
            Button("quotes.builder.delete", role: .destructive) {
                Task { if await model.delete(id) { dismiss() } }
            }
            Button("action.cancel", role: .cancel) {}
        }
        .refreshable { if let out = await model.detail(id) { quote = out } }
        .task { quote = await model.detail(id) }
    }

    /// Edit (while the content can change), duplicate, delete.
    @ToolbarContentBuilder
    private func detailToolbar(canManage: Bool) -> some ToolbarContent {
        if canManage, let q = quote {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if QuoteBuilderRules.editable(q.status) {
                        Button { editing = true } label: { IconLabel(title: "quotes.builder.edit", symbol: "pencil") }
                    }
                    Button { duplicate(q.id) } label: { IconLabel(title: "quotes.builder.duplicate", symbol: "plus.square.on.square") }
                    Button(role: .destructive) { deleting = true } label: { IconLabel(title: "quotes.builder.delete", symbol: "trash") }
                } label: {
                    BrandIcon("ellipsis.circle")
                }
                .disabled(model.busy)
                .accessibilityLabel(Text("quotes.builder.more"))
            }
        }
    }

    private func duplicate(_ id: UUID) {
        Task { if let out = await model.duplicate(id) { copied = QuoteRoute(id: out.id) } }
    }

    private func amountRow(_ title: LocalizedStringKey, _ agorot: Int) -> some View {
        HStack {
            Text(title).foregroundStyle(BrandColor.inkMuted)
            Spacer()
            Text(agorot < 0 ? fmt.signedMoney(agorot) : fmt.money(agorot)).monospacedDigit()
        }
        .font(.subheadline)
    }
}

// MARK: invoices

enum InvoiceCopy {
    static func status(_ s: InvoiceStatus) -> LocalizedStringResource {
        switch s {
        case .pending: "invoices.status.pending"
        case .issuing: "invoices.status.issuing"
        case .issued: "invoices.status.issued"
        case .failed: "invoices.status.failed"
        case .unknown: "invoices.status.pending"
        }
    }

    static func type(_ t: InvoiceDocType) -> LocalizedStringResource {
        switch t {
        case .receipt: "invoices.type.receipt"
        case .taxInvoice: "invoices.type.taxInvoice"
        case .invoiceReceipt: "invoices.type.invoiceReceipt"
        case .creditNote: "invoices.type.creditNote"
        case .unknown: "invoices.type.receipt"
        }
    }
}

/// Documents with filters (status, type, range, search), totals, PDF, resend, failed + retry.
struct InvoicesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: InvoicesModel
    @State private var creating = false
    @State private var crediting: InvoiceDocumentOut?

    var body: some View {
        let canManage = app.session.capabilities.permissions.contains("payments:manage")
        List {
            Section {
                Picker("invoices.range", selection: $model.range) {
                    ForEach(ExportRange.allCases, id: \.self) { r in Text(RangeCopy.title(r)).tag(r) }
                }
                Picker("invoices.statusFilter", selection: $model.status) {
                    Text("invoices.all").tag(InvoiceStatus?.none)
                    ForEach([InvoiceStatus.issued, .pending, .failed], id: \.self) { s in Text(InvoiceCopy.status(s)).tag(InvoiceStatus?.some(s)) }
                }
                Picker("invoices.typeFilter", selection: $model.docType) {
                    Text("invoices.all").tag(InvoiceDocType?.none)
                    ForEach([InvoiceDocType.receipt, .taxInvoice, .invoiceReceipt, .creditNote], id: \.self) { t in
                        Text(InvoiceCopy.type(t)).tag(InvoiceDocType?.some(t))
                    }
                }
            }
            if let page = model.page {
                Section {
                    HStack(spacing: Space.s2) {
                        StatPill(title: "invoices.count", value: String(page.total))
                        StatPill(title: "invoices.sum", value: fmt.money(page.sumTotalAgorot))
                        StatPill(title: "invoices.failedCount", value: String(page.failed), tone: page.failed > 0 ? .danger : .neutral)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            Section {
                if model.page != nil && model.docs.isEmpty {
                    Text("invoices.none").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(model.docs) { doc in
                    InvoiceRow(doc: doc, canManage: canManage, busy: model.busy.contains(doc.id), model: model) { crediting = doc }
                }
            }
        }
        .siteGround()
        .searchable(text: $model.search, prompt: Text("invoices.search"))
        .onSubmit(of: .search) { Task { await model.load() } }
        .navigationTitle(Text("hub.invoices"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink {
                    InvoicingSettingsScreen(invoices: model)
                } label: {
                    BrandIcon("gearshape")
                }
                .accessibilityLabel(Text("invoices.settings.title"))
            }
            if canManage {
                ToolbarItem(placement: .primaryAction) {
                    Button("invoices.manual.new", systemImage: "plus") { creating = true }
                }
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack { ManualDocumentSheet(model: model) }
        }
        .sheet(item: $crediting) { doc in
            NavigationStack { CreditNoteSheet(model: model, doc: doc) }
                .presentationDetents([.medium])
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        .onChange(of: model.range) { _, _ in Task { await model.load() } }
        .onChange(of: model.status) { _, _ in Task { await model.load() } }
        .onChange(of: model.docType) { _, _ in Task { await model.load() } }
    }
}

struct InvoiceRow: View {
    @Environment(\.fmt) private var fmt
    let doc: InvoiceDocumentOut
    let canManage: Bool
    let busy: Bool
    let model: InvoicesModel
    var credit: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(doc.customerName.isEmpty ? String(localized: "invoices.walkIn") : doc.customerName).font(.body.weight(.semibold))
                    HStack(spacing: Space.s2) {
                        Text(InvoiceCopy.type(doc.docType))
                        if let n = doc.number { Text(verbatim: n).monospacedDigit().environment(\.layoutDirection, .leftToRight) }
                        Text(fmt.day(doc.issueDate)).monospacedDigit()
                        if let b = doc.branchName { Text(b) }
                    }
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(fmt.money(doc.totalAgorot)).font(.body.weight(.semibold)).monospacedDigit()
                    ToneBadge(text: Text(InvoiceCopy.status(doc.status)), tone: StatusTone.invoice(doc.status))
                }
            }
            if doc.demo {
                Text("invoices.demo").font(.caption2).foregroundStyle(BrandColor.warning)
            }
            if doc.creditedById != nil {
                Text("invoices.credited").font(.caption2).foregroundStyle(BrandColor.inkMuted)
            }
            if let allocation = doc.allocationNumber {
                Text("invoices.allocation \(Bidi.ltr(allocation))").font(.caption2).foregroundStyle(BrandColor.inkMuted)
            } else if doc.allocationRequired == true {
                Text("invoices.allocationMissing").font(.caption2).foregroundStyle(BrandColor.warning)
            }
            if doc.status == .failed, let error = doc.lastError {
                Text("invoices.failedWhy \(error) \(doc.attempts)").font(.caption).foregroundStyle(BrandColor.danger)
            }
            HStack(spacing: Space.s2) {
                if InvoiceRules.hasPdf(doc) {
                    FilePreviewButton(title: "invoices.pdf") { await model.pdf(doc) }
                }
                if canManage && InvoiceRules.canRetry(doc) {
                    Button("invoices.retry", systemImage: "arrow.clockwise") { Task { await model.retry(doc) } }
                        .buttonStyle(.brandPrimary)
                        .disabled(busy)
                }
                if canManage && InvoiceRules.canResend(doc) {
                    Button("invoices.resend", systemImage: "paperplane") { Task { await model.resend(doc) } }
                        .buttonStyle(.brandSecondary)
                        .disabled(busy)
                }
                if canManage && model.canCredit(doc) {
                    Button("invoices.credit.title", systemImage: "arrow.uturn.backward", role: .destructive, action: credit)
                        .buttonStyle(.brandSecondary)
                        .disabled(busy)
                }
            }
            .controlSize(.small)
        }
        .padding(.vertical, Space.s1)
        .opacity(busy ? 0.6 : 1)
    }
}

// MARK: subscriptions

/// MRR and churn, upcoming deliveries and failures, the list with pause / skip / cancel.
struct SubscriptionsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: SubscriptionsModel
    @State private var cancelling: ShopSubscriptionOut?
    @State private var editingPlan: PlanSheetItem?

    struct PlanSheetItem: Identifiable {
        let id = UUID()
        let plan: SubPlanOut?
    }

    var body: some View {
        let canManage = app.session.capabilities.manageShop
        List {
            if let s = model.stats {
                Section {
                    HStack(spacing: Space.s2) {
                        StatPill(title: "subscriptions.mrr", value: fmt.money(s.mrrAgorot))
                        StatPill(title: "subscriptions.active", value: String(s.active))
                    }
                    HStack(spacing: Space.s2) {
                        StatPill(title: "subscriptions.churn", value: SubscriptionRules.churnText(s.churn30d, locale: fmt.locale) ?? "—", tone: (s.churn30d ?? 0) > 0.05 ? .warning : .neutral)
                        StatPill(title: "subscriptions.new30", value: String(s.new30d), tone: .success)
                        StatPill(title: "subscriptions.paused", value: String(s.paused))
                    }
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
                if !s.failed.isEmpty {
                    Section("subscriptions.failed") {
                        ForEach(s.failed, id: \.self) { u in upcomingRow(u, tone: .danger) }
                    }
                }
                if !s.upcoming.isEmpty {
                    Section("subscriptions.upcoming") {
                        ForEach(s.upcoming.prefix(8), id: \.self) { u in upcomingRow(u, tone: .info) }
                    }
                }
            }
            if let run = model.lastRun {
                NoticeBannerText(text: run.created == 0 ? Text("subscriptions.run.none") : Text("subscriptions.run.created \(run.created)"))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .task(id: run) {
                        try? await Task.sleep(for: .seconds(5))
                        model.lastRun = nil
                    }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            SubscriptionPlansSection(model: model, canManage: canManage) { plan in editingPlan = PlanSheetItem(plan: plan) }
            Section {
                Picker("subscriptions.show", selection: $model.filter) {
                    Text("subscriptions.current").tag(String?.none)
                    Text("subscriptions.status.paused").tag(String?.some("paused"))
                    Text("subscriptions.status.cancelled").tag(String?.some("cancelled"))
                }
                .pickerStyle(.segmented)
                ForEach(model.visible) { sub in
                    VStack(alignment: .leading, spacing: Space.s1) {
                        HStack {
                            Text(sub.companyName ?? sub.customerName).font(.body.weight(.semibold))
                            Spacer()
                            Text(fmt.money(sub.priceAgorot)).monospacedDigit()
                        }
                        HStack(spacing: Space.s2) {
                            ToneBadge(text: Text(SubscriptionCopy.status(sub.status)), tone: StatusTone.subscription(sub.status))
                            Text(sub.name)
                            Text(SubscriptionCopy.frequency(sub.frequency))
                            if let next = sub.next.first { Text("subscriptions.next \(fmt.day(next.day))") }
                        }
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                        if let until = sub.pausedUntil {
                            Text("subscriptions.pausedUntil \(fmt.day(until))").font(.caption).foregroundStyle(BrandColor.warning)
                        }
                    }
                    .opacity(model.busy.contains(sub.id) ? 0.5 : 1)
                    .contextMenu {
                        if canManage {
                            ForEach(SubscriptionRules.actions(status: sub.status), id: \.self) { action in
                                if action == .cancel {
                                    Button(role: .destructive) { cancelling = sub } label: { IconLabel(title: SubscriptionCopy.action(action), symbol: "xmark.circle") }
                                } else if action != .skip || SubscriptionRules.nextSkippable(sub) != nil {
                                    Button { Task { await model.act(sub, action) } } label: { IconLabel(title: SubscriptionCopy.action(action), symbol: SubscriptionCopy.symbol(action)) }
                                }
                            }
                        }
                    }
                    .swipeActions {
                        if canManage && sub.status == "active" {
                            Button { Task { await model.act(sub, .pause) } } label: { IconLabel(title: SubscriptionCopy.action(.pause), symbol: "pause") }
                                .tint(BrandColor.warning)
                            if SubscriptionRules.nextSkippable(sub) != nil {
                                Button { Task { await model.act(sub, .skip) } } label: { IconLabel(title: SubscriptionCopy.action(.skip), symbol: "forward") }
                                    .tint(BrandColor.info)
                            }
                        }
                        if canManage && sub.status == "paused" {
                            Button { Task { await model.act(sub, .resume) } } label: { IconLabel(title: SubscriptionCopy.action(.resume), symbol: "play") }
                                .tint(BrandColor.success)
                        }
                    }
                }
            } footer: {
                if canManage { Text("subscriptions.hint") }
            }
        }
        .siteGround()
        .navigationTitle(Text("hub.subscriptions"))
        .toolbar {
            if canManage {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await model.runNow() }
                    } label: {
                        if model.running {
                            ProgressView()
                        } else {
                            Label("subscriptions.run.now", icon: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(model.running)
                }
            }
        }
        .sheet(item: $editingPlan) { item in
            NavigationStack { SubscriptionPlanSheet(model: model, plan: item.plan) }
        }
        .sensoryFeedback(.success, trigger: model.lastRun) { _, new in new != nil }
        .refreshable { await model.load() }
        .task { await model.load() }
        .confirmationDialog(Text("subscriptions.cancelTitle"), isPresented: Binding(get: { cancelling != nil }, set: { if !$0 { cancelling = nil } }), titleVisibility: .visible, presenting: cancelling) { sub in
            Button("subscriptions.cancelConfirm", role: .destructive) { Task { await model.act(sub, .cancel) } }
            Button("action.back", role: .cancel) {}
        } message: { sub in
            Text("subscriptions.cancelBody \(sub.customerName)")
        }
    }

    private func upcomingRow(_ u: UpcomingOut, tone: Tone) -> some View {
        HStack {
            Text(fmt.day(u.day)).monospacedDigit().foregroundStyle(tone.color)
            Text(u.customerName)
            Spacer()
            Text(fmt.money(u.priceAgorot)).monospacedDigit()
        }
        .font(.subheadline)
    }
}

enum SubscriptionCopy {
    static func status(_ s: String) -> LocalizedStringResource {
        switch s {
        case "active": "subscriptions.status.active"
        case "paused": "subscriptions.status.paused"
        default: "subscriptions.status.cancelled"
        }
    }

    static func frequency(_ f: String) -> LocalizedStringResource {
        switch f {
        case "weekly": "subscriptions.weekly"
        case "biweekly": "subscriptions.biweekly"
        default: "subscriptions.monthly"
        }
    }

    static func action(_ a: SubscriptionAction) -> LocalizedStringResource {
        switch a {
        case .pause: "subscriptions.action.pause"
        case .resume: "subscriptions.action.resume"
        case .skip: "subscriptions.action.skip"
        case .unskip: "subscriptions.action.unskip"
        case .cancel, .unknown: "subscriptions.action.cancel"
        }
    }

    static func symbol(_ a: SubscriptionAction) -> String {
        switch a {
        case .pause: "pause"
        case .resume: "play"
        case .skip: "forward"
        case .unskip: "backward"
        case .cancel, .unknown: "xmark.circle"
        }
    }
}

// MARK: gift cards

/// Balance lookup by code, issuing (the code is shown once, then gone), and void.
struct GiftCardsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: GiftCardsModel
    @State private var code = ""
    @State private var issuing = false
    @State private var voiding: GiftCardOut?
    @State private var reissuing: GiftCardOut?
    @State private var reason = ""
    @State private var showingCode = false

    var body: some View {
        let canManage = app.session.capabilities.manageShop
        List {
            if let stats = model.list?.stats {
                Section {
                    HStack(spacing: Space.s2) {
                        StatPill(title: "giftCards.outstanding", value: fmt.money(stats.outstandingAgorot))
                        StatPill(title: "giftCards.sold", value: fmt.money(stats.soldAgorot))
                        StatPill(title: "giftCards.active", value: String(stats.active))
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section("giftCards.lookup") {
                HStack {
                    TextField("giftCards.code", text: $code)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .environment(\.layoutDirection, .leftToRight)
                    Button("giftCards.check") { Task { await model.lookup(code) } }
                        .buttonStyle(.brandSecondary)
                        .disabled(code.isEmpty || model.busy)
                }
                if let c = model.checked {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(GiftCardRules.masked(c.last4)).monospacedDigit()
                            Spacer()
                            Text(fmt.money(c.balanceAgorot)).font(.headline).monospacedDigit()
                        }
                        HStack {
                            ToneBadge(text: c.usable ? Text("giftCards.usable") : Text("giftCards.notUsable"), tone: c.usable ? .success : .danger)
                            Text("giftCards.expires \(fmt.day(c.expiresOn))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            Section("giftCards.recent") {
                if model.list != nil && model.cards.isEmpty { Text("giftCards.none").foregroundStyle(BrandColor.inkMuted) }
                ForEach(model.cards) { card in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(GiftCardRules.masked(card.last4)).monospacedDigit()
                            Text(card.recipientName ?? card.buyerName ?? "").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("giftCards.balanceOf \(fmt.money(card.balanceAgorot)) \(fmt.money(card.initialAgorot))").font(.subheadline).monospacedDigit()
                            ToneBadge(text: Text(GiftCopy.status(card.status)), tone: StatusTone.giftCard(card.status))
                        }
                    }
                    .swipeActions {
                        if canManage && GiftCardRules.canVoid(card) {
                            Button("giftCards.void", systemImage: "nosign", role: .destructive) { voiding = card }
                        }
                        if canManage && card.status == "active" {
                            Button("giftCards.reissue", systemImage: "arrow.triangle.2.circlepath") {
                                reason = ""
                                reissuing = card
                            }
                            .tint(BrandColor.info)
                        }
                    }
                    .contextMenu {
                        if canManage && card.status == "active" {
                            Button {
                                reason = ""
                                reissuing = card
                            } label: {
                                IconLabel(title: "giftCards.reissue", symbol: "arrow.triangle.2.circlepath")
                            }
                        }
                        if canManage && GiftCardRules.canVoid(card) {
                            Button(role: .destructive) { voiding = card } label: { IconLabel(title: "giftCards.void", symbol: "nosign") }
                        }
                    }
                }
            }
        }
        .siteGround()
        .navigationTitle(Text("hub.giftCards"))
        .toolbar {
            if canManage {
                ToolbarItem(placement: .primaryAction) {
                    Button("giftCards.issue", systemImage: "plus") { issuing = true }
                }
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        .sheet(isPresented: $issuing, onDismiss: { model.forgetIssued() }) {
            NavigationStack { GiftIssueSheet(model: model) { issuing = false } }
        }
        .sheet(isPresented: $showingCode, onDismiss: { model.forgetIssued() }) {
            NavigationStack { GiftIssueSheet(model: model, title: "giftCards.reissue") { showingCode = false } }
        }
        .alert(
            Text("giftCards.reissueTitle \(reissuing?.last4 ?? "")"),
            isPresented: Binding(get: { reissuing != nil }, set: { if !$0 { reissuing = nil } }),
            presenting: reissuing
        ) { card in
            TextField("giftCards.reason", text: $reason)
            Button("giftCards.reissue") {
                let why = reason
                Task {
                    if await model.reissue(card, reason: String(why.prefix(200))) { showingCode = true }
                }
            }
            Button("action.back", role: .cancel) {}
        } message: { _ in
            Text("giftCards.reissueBody")
        }
        .confirmationDialog(Text("giftCards.voidTitle"), isPresented: Binding(get: { voiding != nil }, set: { if !$0 { voiding = nil } }), titleVisibility: .visible, presenting: voiding) { card in
            Button("giftCards.void", role: .destructive) { Task { await model.void(card, reason: nil) } }
            Button("action.back", role: .cancel) {}
        } message: { card in
            Text("giftCards.voidBody \(fmt.money(card.balanceAgorot))")
        }
    }
}

enum GiftCopy {
    static func status(_ s: String) -> LocalizedStringResource {
        switch s {
        case "active": "giftCards.status.active"
        case "pending": "giftCards.status.pending"
        case "void": "giftCards.status.void"
        default: "giftCards.status.other"
        }
    }
}

/// Issue a card: amount, names, message; then the code, once, with copy/share. It isn't stored
/// on the phone and can't be shown again.
struct GiftIssueSheet: View {
    @Environment(\.fmt) private var fmt
    let model: GiftCardsModel
    var title: LocalizedStringKey = "giftCards.issue"
    let done: () -> Void
    @State private var amount = ""
    @State private var buyer = ""
    @State private var recipient = ""
    @State private var message = ""

    var body: some View {
        Form {
            if let issued = model.issued {
                Section {
                    Text(verbatim: issued.code)
                        .font(.system(.title, design: .monospaced).weight(.bold))
                        .textSelection(.enabled)
                        .environment(\.layoutDirection, .leftToRight)
                        .frame(maxWidth: .infinity)
                    Text("giftCards.issuedAmount \(fmt.money(issued.card.initialAgorot))")
                    ShareLink(item: issued.code) { Label("giftCards.shareCode", icon: "square.and.arrow.up") }
                } header: {
                    Text("giftCards.codeTitle")
                } footer: {
                    Text("giftCards.codeOnce")
                }
            } else {
                Section {
                    TextField("giftCards.amount", text: $amount).keyboardType(.decimalPad)
                        .ltrInput(.leading)
                    TextField("giftCards.buyer", text: $buyer)
                    TextField("giftCards.recipient", text: $recipient)
                    TextField("giftCards.message", text: $message, axis: .vertical).lineLimit(2...4)
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
            }
        }
        .siteGround()
        .navigationTitle(Text(title))
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(model.issued != nil)
        .toolbar {
            if model.issued == nil {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { done() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("giftCards.issueConfirm") {
                        Task { await model.issue(amountAgorot: Money.parse(amount) ?? 0, buyer: buyer, recipient: recipient, message: message) }
                    }
                    .disabled((Money.parse(amount) ?? 0) <= 0 || model.busy)
                }
            } else {
                ToolbarItem(placement: .confirmationAction) { Button("action.done") { done() } }
            }
        }
    }
}

// MARK: WhatsApp ordering

/// The switches, the latest messages understood as orders, the simulator and how it works.
struct WaOrderingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let model: WaOrderingModel

    var body: some View {
        let canManage = app.session.capabilities.manageShop
        List {
            Section {
                Toggle(isOn: Binding(get: { model.on }, set: { v in Task { await model.setOn(v) } })) {
                    Label("waOrders.toggle", systemImage: "message.badge")
                }
                .disabled(!canManage || model.saving || model.settings == nil)
                WaSettingsRows(model: model, canManage: canManage)
            } footer: {
                Text("waOrders.hint")
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            Section("waOrders.latest") {
                if model.drafts.isEmpty { Text("waOrders.none").foregroundStyle(BrandColor.inkMuted) }
                ForEach(model.drafts) { d in
                    VStack(alignment: .leading, spacing: Space.s1) {
                        HStack {
                            Text(d.clientName).font(.body.weight(.semibold))
                            Spacer()
                            if let total = d.totalAgorot { Text(fmt.money(total)).monospacedDigit() }
                        }
                        ForEach(Array(d.lines.enumerated()), id: \.offset) { _, line in
                            Text("waOrders.line \(line.quantity) \(line.name)").font(.subheadline)
                        }
                        if let q = d.question { Label(q, systemImage: "questionmark.bubble").font(.caption).foregroundStyle(BrandColor.warning) }
                        HStack(spacing: Space.s2) {
                            ToneBadge(text: Text(WaCopy.status(d.status)), tone: d.orderNumber != nil ? .success : .info)
                            if let n = d.orderNumber { Text(verbatim: "#\(n)").monospacedDigit() }
                            Text(fmt.dateTime(d.createdAt))
                        }
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
            WaSimulatorSection(model: model, canManage: canManage)
            WaHowSection()
        }
        .siteGround()
        .navigationTitle(Text("hub.waOrdering"))
        .refreshable { await model.load() }
        .task { await model.load() }
    }
}

enum WaCopy {
    static func status(_ s: String) -> LocalizedStringResource {
        switch s {
        case "confirmed": "waOrders.status.placed"
        case "asked": "waOrders.status.asked"
        case "expired", "cancelled": "waOrders.status.expired"
        default: "waOrders.status.open"
        }
    }
}
