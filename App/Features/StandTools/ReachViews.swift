import CoreImage
import CoreImage.CIFilterBuiltins
import EponaKit
import SwiftUI
import UIKit

// Customer reach (the web's `components/reach`): the "loved it?" QR card per stand with its
// opt-in counts, and Friday / holiday pre-orders picked up at a stand.

// MARK: the QR code

enum QRCode {
    /// A crisp QR image for a link (CoreImage's generator, scaled without smoothing).
    static func image(_ text: String, scale: CGFloat = 12) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else { return nil }
        guard let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: "loved it?" QR per stand

struct StandReachScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { StandReachHost(api: app.api) }
}

private struct StandReachHost: View {
    @State private var model: StandReachModel

    init(api: APIClient) { _model = State(initialValue: StandReachModel(api: api)) }

    var body: some View { StandReachView(model: model) }
}

/// "לקוחות חוזרים": each stand's opt-in count and its QR card (made, shown, shared, rotated).
struct StandReachView: View {
    @Bindable var model: StandReachModel
    @State private var open: StandReachOut?

    var body: some View {
        SitePage(title: Text("reach.title")) {
            SiteSections {
                Section {
                    Text("reach.lead").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                    if let reach = model.reach, !reach.broadcastsOn {
                        Label("reach.broadcastsOff", icon: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(BrandColor.warning)
                    }
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) { Task { await model.load() } } }
                }
                if let reach = model.reach {
                    Section {
                        if reach.stands.isEmpty {
                            Text("reach.noStands").foregroundStyle(BrandColor.inkMuted)
                        }
                        ForEach(reach.stands) { stand in
                            row(stand)
                        }
                    } header: {
                        Text("reach.qrTitle")
                    } footer: {
                        Text("reach.qrBody")
                    }
                } else if model.problem == nil {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                }
                Section {
                    NavigationLink(value: HubEntry.preorders) {
                        IconLabel(title: "reach.preordersTitle", symbol: "bag")
                    }
                    .buttonStyle(SiteRowStyle())
                } footer: {
                    Text("reach.preordersBody")
                }
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        .sheet(item: $open) { stand in
            StandQrSheet(model: model, branchID: stand.branchId)
        }
    }

    private func row(_ stand: StandReachOut) -> some View {
        HStack(spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: stand.name).font(.body.weight(.semibold))
                if let city = stand.city, !city.isEmpty {
                    Text(verbatim: city).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                if stand.fansTotal > stand.fans {
                    Text("reach.left \(stand.fansTotal - stand.fans)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(String(stand.fans)).font(.title3.weight(.bold)).monospacedDigit()
                Text("reach.fans").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            if stand.url == nil {
                Button {
                    Task {
                        if let made = await model.makeLink(stand) { open = made }
                    }
                } label: {
                    if model.making == stand.branchId {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("reach.make")
                    }
                }
                .buttonStyle(.brandPrimary)
                .controlSize(.small)
                .disabled(model.making != nil)
            } else {
                Button {
                    open = stand
                } label: {
                    BrandIcon("qrcode").font(.title2)
                }
                .buttonStyle(.brandSecondary)
                .accessibilityLabel(Text("reach.showCard"))
            }
        }
    }
}

/// One stand's card: the QR, the link, copy and share (the QR image or the link), and a new
/// link that retires a lost or copied card.
struct StandQrSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: StandReachModel
    let branchID: UUID
    @State private var confirmRotate = false
    @State private var copied = false

    private var stand: StandReachOut? { model.reach?.stands.first { $0.branchId == branchID } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.s4) {
                    if let stand, let url = stand.url {
                        Text("reach.cardHeadline").font(.title.weight(.bold))
                        Text("reach.cardText").font(.headline).foregroundStyle(BrandColor.inkMuted)
                        if let qr = QRCode.image(url) {
                            Image(uiImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: 260)
                                .padding(Space.s4)
                                .background(Color.white, in: .rect(cornerRadius: Radius.lg))
                                .accessibilityLabel(Text("reach.qrLabel \(stand.name)"))
                            ShareLink(item: Image(uiImage: qr), preview: SharePreview(stand.name, image: Image(uiImage: qr))) {
                                Label("reach.shareCard", icon: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.brandPrimary)
                        }
                        Text(verbatim: stand.name).font(.headline)
                        Text(verbatim: url)
                            .font(.footnote)
                            .foregroundStyle(BrandColor.inkMuted)
                            .textSelection(.enabled)
                            .environment(\.layoutDirection, .leftToRight)
                        HStack(spacing: Space.s2) {
                            Button {
                                UIPasteboard.general.string = url
                                copied = true
                            } label: {
                                Label(copied ? LocalizedStringKey("reach.copied") : LocalizedStringKey("reach.copy"),
                                      systemImage: copied ? "checkmark" : "doc.on.doc")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.brandSecondary)
                            if let link = URL(string: url) {
                                ShareLink(item: link) {
                                    Label("reach.shareLink", icon: "link")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.brandSecondary)
                            }
                        }
                        Text("reach.printHint").font(.footnote).foregroundStyle(BrandColor.inkMuted).multilineTextAlignment(.center)
                        if model.rotated {
                            NoticeBanner(text: "reach.rotated")
                        }
                        Button("reach.rotate", systemImage: "arrow.triangle.2.circlepath", role: .destructive) {
                            confirmRotate = true
                        }
                        .disabled(model.making != nil)
                        .confirmationDialog("reach.rotateConfirm", isPresented: $confirmRotate, titleVisibility: .visible) {
                            Button("reach.rotateYes", role: .destructive) {
                                Task { await model.makeLink(stand, rotate: true) }
                            }
                            Button("reach.cancel", role: .cancel) {}
                        }
                    } else {
                        Text("reach.noCard").foregroundStyle(BrandColor.inkMuted)
                    }
                    if let problem = model.problem { ProblemBanner(error: problem) }
                }
                .padding(Space.s4)
                .frame(maxWidth: .infinity)
            }
            .background(Backdrop())
            .navigationTitle(Text("reach.cardTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
            }
            .onDisappear { model.rotated = false }
        }
    }
}

// MARK: pre-orders

struct PreordersScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { PreordersHost(api: app.api) }
}

private struct PreordersHost: View {
    @State private var model: PreordersModel

    init(api: APIClient) { _model = State(initialValue: PreordersModel(api: api)) }

    var body: some View { PreordersView(model: model) }
}

/// "הזמנות מראש": the campaigns (pickup day, orders, paid, collected), "פתיחת הזמנות" for
/// `shop:manage`, each campaign's detail with its link, stands, orders and "סימון שנאסף".
struct PreordersView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: PreordersModel
    @State private var form: FormTarget?

    struct FormTarget: Identifiable {
        let id = UUID()
        let campaign: PreorderOut?
        let suggestion: PickupSuggestionOut?
    }

    private var canManage: Bool { app.session.capabilities.manageShop }

    var body: some View {
        SitePage(title: Text("preorders.title")) {
            SiteSections {
                Section {
                    Text("preorders.lead").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                    if let list = model.list, !list.shopOn {
                        Label("preorders.shopOff", icon: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(BrandColor.warning)
                    }
                    if canManage, model.list?.shopOn ?? false {
                        Button {
                            form = FormTarget(campaign: nil, suggestion: nil)
                        } label: {
                            Label("preorders.new", icon: "plus.circle.fill")
                        }
                        .buttonStyle(.brandPrimary)
                    }
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) { Task { await model.load() } } }
                }
                if let list = model.list {
                    if canManage, list.shopOn, !list.suggestions.isEmpty {
                        Section("preorders.form.suggested") {
                            ForEach(list.suggestions) { s in
                                Button {
                                    form = FormTarget(campaign: nil, suggestion: s)
                                } label: {
                                    HStack {
                                        Text(verbatim: s.name(locale: AppLocale.current.rawValue))
                                        Spacer()
                                        Text(verbatim: fmt.day(s.date)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                                    }
                                }
                            }
                        }
                    }
                    Section {
                        if list.campaigns.isEmpty {
                            VStack(alignment: .leading, spacing: Space.s1) {
                                Text("preorders.emptyTitle").font(.headline)
                                Text("preorders.emptyBody").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                            }
                        }
                        ForEach(list.campaigns) { c in
                            NavigationLink {
                                PreorderDetailView(model: model, campaignID: c.id, canManage: canManage) { campaign in
                                    form = FormTarget(campaign: campaign, suggestion: nil)
                                }
                            } label: {
                                campaignRow(c)
                            }
                            .buttonStyle(SiteRowStyle())
                        }
                    }
                } else if model.problem == nil {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                }
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        .sheet(item: $form) { target in
            PreorderFormSheet(model: model, campaign: target.campaign, suggestion: target.suggestion)
        }
    }

    private func campaignRow(_ c: PreorderSummaryOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack {
                Text(verbatim: c.title).font(.body.weight(.semibold))
                Spacer()
                ToneBadge(text: c.status == .open ? Text("preorders.statusOpen") : Text("preorders.statusClosed"),
                          tone: c.status == .open ? .success : .neutral)
            }
            Text("preorders.pickupOn \(fmt.day(c.pickupDate))").font(.caption).foregroundStyle(BrandColor.inkMuted)
            HStack(spacing: Space.s3) {
                Text("preorders.ordersCount \(c.orders)")
                Text("preorders.paidAmount \(fmt.money(c.paidAgorot))")
                Text("preorders.collectedCount \(c.collected)")
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(BrandColor.inkMuted)
            if c.accepting {
                Text("preorders.until \(fmt.dateTime(c.cutoffAt))").font(.caption).foregroundStyle(BrandColor.inkMuted)
            } else {
                Text("preorders.notAccepting").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
        }
    }
}

/// One campaign: the customers' link, stop / reopen, each stand's window and caps, the paid
/// orders with "סימון שנאסף" (once only; the office writes no station rows).
struct PreorderDetailView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: PreordersModel
    let campaignID: UUID
    let canManage: Bool
    let edit: (PreorderOut) -> Void
    @State private var copied = false

    var body: some View {
        SitePage(title: Text(verbatim: model.detail[campaignID]?.title ?? "")) {
            SiteSections {
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }
                }
                if let c = model.detail[campaignID] {
                    Section {
                        LabeledContent("preorders.pickup") { Text(verbatim: fmt.day(c.pickupDate)).monospacedDigit() }
                        LabeledContent("preorders.cutoff") { Text(verbatim: fmt.dateTime(c.cutoffAt)).monospacedDigit() }
                        LabeledContent("preorders.ordersLabel") { Text(String(c.orders)).monospacedDigit() }
                        LabeledContent("preorders.paidLabel") { Text(fmt.money(c.paidAgorot)).monospacedDigit() }
                        LabeledContent("preorders.collectedLabel") { Text(String(c.collected)).monospacedDigit() }
                        HStack(spacing: Space.s2) {
                            Button {
                                UIPasteboard.general.string = c.link
                                copied = true
                            } label: {
                                Label(copied ? LocalizedStringKey("preorders.detail.copied") : LocalizedStringKey("preorders.detail.copy"),
                                      systemImage: copied ? "checkmark" : "doc.on.doc")
                            }
                            .buttonStyle(.borderless)
                            Spacer()
                            if let url = URL(string: c.link) {
                                ShareLink(item: url) { BrandIcon("square.and.arrow.up") }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel(Text("preorders.detail.share"))
                            }
                        }
                        if canManage {
                            Button(c.status == .open ? LocalizedStringKey("preorders.detail.close") : LocalizedStringKey("preorders.detail.reopen"),
                                   systemImage: c.status == .open ? "pause.circle" : "play.circle") {
                                Task { await model.setOpen(c.id, open: c.status != .open) }
                            }
                            .disabled(model.busy)
                            Button("preorders.detail.edit", systemImage: "pencil") { edit(c) }
                        }
                    } header: {
                        Text(verbatim: c.title)
                    }

                    ForEach(c.stands) { s in
                        Section {
                            ForEach(s.items) { item in
                                LabeledContent {
                                    Text("preorders.detail.taken \(item.reserved) \(item.cap)").monospacedDigit()
                                } label: {
                                    Text(verbatim: item.name(locale: AppLocale.current.rawValue))
                                }
                            }
                        } header: {
                            HStack {
                                Text(verbatim: s.name)
                                Spacer()
                                Text(verbatim: ReachLogic.window(s.startMinute, s.endMinute)).monospacedDigit()
                            }
                        }
                    }

                    Section {
                        if c.orderList.isEmpty {
                            Text("preorders.detail.noOrders").foregroundStyle(BrandColor.inkMuted)
                        }
                        ForEach(c.orderList) { o in
                            orderRow(o)
                        }
                    } header: {
                        Text("preorders.ordersLabel")
                    }
                } else {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                }
            }
        }
        .refreshable { await model.open(campaignID) }
        .task { await model.open(campaignID) }
    }

    private func orderRow(_ o: PreorderOrderOut) -> some View {
        HStack(alignment: .top, spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.s2) {
                    Text(verbatim: "#\(o.number)").font(.subheadline.weight(.bold)).monospacedDigit()
                    Text(verbatim: o.customerName).font(.subheadline.weight(.semibold))
                }
                Text(verbatim: o.branchName + " · " + ReachLogic.window(o.windowStart, o.windowEnd))
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
                if let phone = o.customerPhone, !phone.isEmpty {
                    Text(verbatim: fmt.phone(phone)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(o.lines.indices, id: \.self) { i in
                    Text(verbatim: "\(o.lines[i].name): \(o.lines[i].quantity)").font(.footnote)
                }
                Text(fmt.money(o.totalAgorot)).font(.footnote).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: Space.s2)
            if o.collectedAt != nil {
                VStack(alignment: .trailing, spacing: 2) {
                    Label("preorders.detail.collected", icon: "checkmark.circle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(BrandColor.success)
                    if let by = o.collectedBy, !by.isEmpty {
                        Text("preorders.detail.collectedBy \(by)").font(.caption2).foregroundStyle(BrandColor.inkMuted)
                    }
                }
            } else if canManage {
                Button {
                    Task { await model.collect(o) }
                } label: {
                    if model.collecting == o.orderId {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("preorders.detail.collect")
                    }
                }
                .buttonStyle(.brandSecondary)
                .controlSize(.small)
                .disabled(model.collecting != nil)
            }
        }
    }
}

/// Opening (or editing) a campaign: the name, the pickup day (a suggested date fills it), until
/// when people order, and per stand the pickup window and how many of each product.
struct PreorderFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: PreordersModel
    let campaign: PreorderOut?
    let suggestion: PickupSuggestionOut?
    @State private var title = ""
    @State private var pickup = Date()
    @State private var cutoff = Date()
    @State private var occasionKey: String?
    @State private var stands: [ReachLogic.DraftStand] = []
    @State private var showProblem = false
    @State private var started = false

    private var locale: String { AppLocale.current.rawValue }
    private var pickupDay: LocalDate { JerusalemTime.day(of: pickup) }
    private var problem: ReachLogic.SetupProblem? { ReachLogic.problem(title: title, stands: stands) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("preorders.form.body").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    TextField("preorders.form.name", text: $title)
                    DatePicker("preorders.form.date", selection: $pickup, in: Date()..., displayedComponents: .date)
                        .disabled((campaign?.orders ?? 0) > 0)
                        .onChange(of: pickup) { _, new in
                            if campaign == nil { cutoff = ReachLogic.defaultCutoff(JerusalemTime.day(of: new)) }
                        }
                    DatePicker("preorders.form.cutoff", selection: $cutoff, displayedComponents: [.date, .hourAndMinute])
                }
                .environment(\.timeZone, JerusalemTime.zone)

                Section("preorders.form.stands") {
                    ForEach(model.stands) { b in
                        Toggle(isOn: Binding(
                            get: { stands.contains { $0.branchId == b.id } },
                            set: { on in
                                if on {
                                    stands.append(ReachLogic.DraftStand(branchId: b.id))
                                } else {
                                    stands.removeAll { $0.branchId == b.id }
                                }
                            })) {
                            Text(verbatim: b.name)
                        }
                    }
                }

                ForEach($stands) { $draft in
                    Section {
                        HStack {
                            TextField("preorders.form.from", text: $draft.start)
                                .keyboardType(.numbersAndPunctuation)
                                .ltrInput(.leading)
                            Text(verbatim: "–")
                            TextField("preorders.form.to", text: $draft.end)
                                .keyboardType(.numbersAndPunctuation)
                                .ltrInput(.leading)
                        }
                        .environment(\.layoutDirection, .leftToRight)
                        ForEach(model.products) { p in
                            Stepper(value: Binding(
                                get: { draft.caps[p.id] ?? 0 },
                                set: { draft.caps[p.id] = max(0, $0) }), in: 0...10_000, step: 1) {
                                HStack {
                                    Text(verbatim: p.name(locale: locale))
                                    Spacer()
                                    Text(String(draft.caps[p.id] ?? 0)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                                }
                            }
                        }
                    } header: {
                        Text(verbatim: model.stands.first { $0.id == draft.branchId }?.name ?? "")
                    } footer: {
                        Text("preorders.form.capHint")
                    }
                }

                if showProblem, let problem {
                    Section { Text(problemText(problem)).foregroundStyle(BrandColor.danger) }
                }
                if let error = model.problem {
                    Section { ProblemBanner(error: error) }
                }
            }
            .siteGround()
            .navigationTitle(Text(campaign == nil ? LocalizedStringKey("preorders.form.title") : LocalizedStringKey("preorders.detail.edit")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("preorders.form.open", systemImage: "checkmark") {
                        Task { await save() }
                    }
                    .disabled(model.busy)
                }
            }
            .task {
                guard !started else { return }
                started = true
                await model.loadSetup()
                fill()
            }
        }
    }

    private func fill() {
        if let c = campaign {
            title = c.title
            pickup = JerusalemTime.start(of: c.pickupDate).addingTimeInterval(12 * 3600)
            cutoff = c.cutoffAt
            occasionKey = c.occasionKey
            stands = ReachLogic.drafts(c)
            return
        }
        let day = suggestion?.date ?? JerusalemTime.adding(days: 1, to: JerusalemTime.today())
        pickup = JerusalemTime.start(of: day).addingTimeInterval(12 * 3600)
        cutoff = ReachLogic.defaultCutoff(day)
        if let s = suggestion {
            title = String(localized: "preorders.form.defaultTitle \(s.name(locale: locale))")
            occasionKey = s.key
        }
        if model.stands.count == 1, let only = model.stands.first {
            stands = [ReachLogic.DraftStand(branchId: only.id)]
        }
    }

    private func save() async {
        guard problem == nil else {
            showProblem = true
            return
        }
        let body = ReachLogic.body(
            title: title, pickup: pickupDay, cutoff: cutoff, stands: stands, occasionKey: occasionKey,
            productOrder: model.products.map(\.id))
        if await model.save(body, campaign: campaign?.id) != nil { dismiss() }
    }

    private func problemText(_ p: ReachLogic.SetupProblem) -> LocalizedStringKey {
        switch p {
        case .title: "preorders.form.errors.title"
        case .stands: "preorders.form.errors.stands"
        case .window: "preorders.form.errors.window"
        case .items: "preorders.form.errors.items"
        }
    }
}
