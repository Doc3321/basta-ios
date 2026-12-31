import EponaKit
import SwiftUI

/// "My station": the employee's own stock today (supplied / sold / left per product), waste and
/// returns with a photo, supply requests and their status, and the close of the day. Everything
/// comes from `GET /v1/station`, which resolves the worker from the session.
struct StationHomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: StationModel
    let scope: BusinessScope
    @State private var sheet: Sheet?
    /// "עוד נתונים": the goal, the tiles and the day's money.
    @State private var moreOpen = false
    @State private var newRequest = false

    enum Sheet: Identifiable {
        case waste(StationProductOut?), returned(StationProductOut?), supply(StationProductOut?)
        case handover(HandoverModel)
        case restock(RestockModel)
        var id: String {
            switch self {
            case .handover: "handover"
            case .restock: "restock"
            case .waste(let p): "waste-\(p?.productId.uuidString ?? "")"
            case .returned(let p): "return-\(p?.productId.uuidString ?? "")"
            case .supply(let p): "supply-\(p?.productId.uuidString ?? "")"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s4) {
                    if let problem = model.problem {
                        ProblemBanner(error: problem) { Task { await model.load() } }
                    }
                    // A sale or report the server refused after it waited offline: said here too.
                    if !scope.pos.refused.isEmpty { PendingBanner(model: scope.pos) }
                    if let s = model.station {
                        head(s)
                        if let incoming = model.incomingHandover {
                            HandoverBanner(name: incoming.fromName) { sheet = .handover(handoverModel(s)) }
                        }
                        // "היום קיבלת 34 זרים" + "קיבלתי", and stock on its way from another stand.
                        StationReceiptCard(model: scope.receipt) { Task { await model.load() } }
                        products(s)
                        pendingReports(s.pendingReports ?? [])
                        if !model.openRequests.isEmpty { requests }
                        // Pre-orders to hand over today, with "נאסף".
                        StationPreordersCard(model: model)
                        // Stand presence: consent first, then "בדוכן ✓" / "מחוץ לדוכן" / "מיקום כבוי".
                        StationPresenceCard(model: scope.presence, shiftOpen: shiftOpen)
                        requestLinks
                        moreData(s)
                        // The AI helper ("עוזר AI"): fixes become requests to the managers.
                        CopilotCard { Task { await model.load() } }
                        ForEach(model.competitions) { c in CompetitionCard(data: c) }
                    } else if model.loading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                    } else {
                        EmptyState(title: "station.emptyTitle", message: "station.emptyBody", symbol: "shippingbox")
                    }
                }
                .padding(Space.s4)
            }
            .background(Backdrop())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let s = model.station { thumbBar(s) }
            }
            .refreshable { await refresh() }
            .navigationTitle(Text("ws.title"))
            .navigationBarTitleDisplayMode(.inline)
            .stationTopBar(scope) { await refresh() }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .waste(let p): StockSheet(model: model, kind: .waste, product: p)
                case .returned(let p): StockSheet(model: model, kind: .returned, product: p)
                case .supply(let p): SupplyRequestSheet(model: model, product: p)
                case .restock(let restock):
                    RestockView(model: restock) { Task { await model.load() } }
                        .onDisappear { Task { await model.load() } }
                case .handover(let handover):
                    NavigationStack { HandoverFlowView(model: handover) }
                        .onDisappear { Task { await model.load() } }
                }
            }
            .task {
                await model.load()
                await scope.pos.flush()
                await model.loadCompetitions()
                // The receipt every minute while the station is open (new stock, transfers), and
                // the presence state (a shift opened or closed, consent changed elsewhere).
                var first = true
                while !Task.isCancelled {
                    if !first { await model.refreshStation() }
                    first = false
                    await scope.receipt.load(branch: model.station?.branchId)
                    await model.loadGoal()
                    await model.loadPreorders()
                    await scope.stationTickets.load()
                    await syncPresence()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            .onChange(of: shiftOpen) { _, open in app.presenceTracker.sync(shiftOpen: open) }
            .onChange(of: scope.presence.presence) { _, _ in app.presenceTracker.sync(shiftOpen: shiftOpen) }
        }
    }

    private func refresh() async {
        await model.load()
        await scope.pos.flush()
        await scope.receipt.load(branch: model.station?.branchId)
        await syncPresence()
        await model.loadCompetitions()
    }

    /// Stand presence runs only during an open shift (and never after the day was closed).
    private var shiftOpen: Bool {
        guard let s = model.station else { return false }
        return s.shiftOpen && !s.isClosed
    }

    private func syncPresence() async {
        // A business without stand presence answered 404 once: don't ask every minute.
        if scope.presence.available { await scope.presence.load() }
        app.presenceTracker.sync(shiftOpen: shiftOpen)
    }

    // MARK: under "עוד נתונים"

    private func moreData(_ s: StationOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Button {
                moreOpen.toggle()
            } label: {
                HStack {
                    Text("ws.more").font(.sansSemibold(16)).foregroundStyle(BrandColor.ink)
                    Spacer()
                    BrandIcon("chevron.down").foregroundStyle(BrandColor.inkMuted)
                        .rotationEffect(.degrees(moreOpen ? 180 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(moreOpen ? [.isSelected] : [])
            if moreOpen {
                // "My goal today", refreshed with the station (and after each sale).
                if let goal = model.goal { GoalCard(goal: goal) }
                HStack(spacing: Space.s2) {
                    figure("ws.supplied", fmt.number(Double(s.supplied)))
                    figure("ws.sold", fmt.number(Double(s.sold)))
                    figure("ws.left", fmt.number(Double(s.left)), accent: true)
                }
                VStack(spacing: 2) {
                    Text("ws.salesToday").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                    Text(fmt.money(s.salesAgorot)).font(.display(32, relativeTo: .largeTitle)).monospacedDigit()
                        .foregroundStyle(BrandColor.meadow).lineLimit(1).minimumScaleFactor(0.6)
                    Text("ws.salesCount \(s.salesCount)").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                }
                .brandSectionCentered()
                // Expected from the stock beside what was actually sold (never added together).
                if let expected = s.expectedAgorot, expected > 0 {
                    VStack(alignment: .leading, spacing: Space.s2) {
                        Text("ws.money").font(.sansBold(16)).foregroundStyle(BrandColor.ink)
                        Text("ws.moneyInfo").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                        money("ws.expected", expected)
                        money("ws.actual", s.actualAgorot ?? 0)
                        money("ws.remaining", s.remainingValueAgorot ?? 0)
                        ExpectedBreakdownView(lines: s.expectedLines ?? [], unit: StockUnit.word(he: nil, en: nil, locale: AppLocale.current.rawValue))
                    }
                    .brandSection()
                }
                Button { sheet = .returned(nil) } label: {
                    Label("station.return", icon: "arrow.uturn.backward").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.brandSecondary)
                .disabled(s.isClosed)
            }
        }
        .brandSection()
    }

    private func figure(_ title: LocalizedStringKey, _ value: String, accent: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            Text(value).font(.display(24, relativeTo: .title2)).monospacedDigit()
                .foregroundStyle(accent ? BrandColor.meadow : BrandColor.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.s3)
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private func money(_ title: LocalizedStringKey, _ agorot: Int) -> some View {
        HStack {
            Text(title).foregroundStyle(BrandColor.inkMuted)
            Spacer()
            Text(fmt.money(ControlMoney.whole(agorot))).font(.sansBold(16)).monospacedDigit().foregroundStyle(BrandColor.ink)
        }
        .font(.sans(15, relativeTo: .subheadline))
    }

    // MARK: the head: where and when, then the day in one line

    private func head(_ s: StationOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text("ws.title").font(.display(28, relativeTo: .title)).foregroundStyle(BrandColor.ink)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Space.s2) {
                Text("ws.where \(s.branchName) \(fmt.weekdayAndDay(s.day))").font(.sans(13, relativeTo: .footnote))
                    .foregroundStyle(BrandColor.inkMuted)
                if s.isClosed { ToneBadge(text: Text("ws.closed"), tone: .neutral) }
            }
            WrapRow(spacing: Space.s2) {
                statusPill(fmt.number(Double(s.left)), "ws.left", strong: true)
                statusPill(fmt.number(Double(s.sold)), "ws.sold")
                statusPill(fmt.money(s.salesAgorot), "ws.salesToday")
            }
            .padding(.top, Space.s1)
        }
    }

    private func statusPill(_ value: String, _ title: LocalizedStringKey, strong: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value).font(.sansBold(18, relativeTo: .headline)).monospacedDigit().foregroundStyle(BrandColor.ink)
            Text(title).font(.sans(14, relativeTo: .footnote)).foregroundStyle(strong ? BrandColor.meadowStrong : BrandColor.inkMuted)
        }
        .lineLimit(1)
        .padding(.horizontal, Space.s3)
        .frame(minHeight: 36)
        .background(strong ? BrandColor.meadowSoft : BrandColor.surfaceRaised, in: .capsule)
        .overlay(Capsule().strokeBorder(strong ? BrandColor.meadow.opacity(0.3) : BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    // MARK: the thumb zone

    /// "בקשת מלאי" and "דיווח פחת", always one tap away above the bar.
    private func thumbBar(_ s: StationOut) -> some View {
        HStack(spacing: Space.s2) {
            // "בקשת מלאי": several products at once, sourced by the server (like the web).
            Button { sheet = .restock(RestockModel(api: app.api, queue: app.queue, branch: s.branchId)) } label: {
                Label("ws.request", icon: "shippingbox.and.arrow.backward").frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.brandPrimary)
            Button { sheet = .waste(nil) } label: {
                Label("ws.waste", icon: "shippingbox.badge.xmark").frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.brandSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .disabled(s.isClosed)
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s2)
        .background(BrandColor.surface.opacity(0.96))
        .overlay(alignment: .top) { BrandColor.line.frame(height: 1) }
    }

    // MARK: "פתח בקשה" and "הבקשות שלי"

    private var requestLinks: some View {
        HStack(spacing: Space.s3) {
            Button { newRequest = true } label: {
                Label("tickets.open", icon: "plus.bubble").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.brandSecondary)
            NavigationLink {
                TicketListView(area: .station)
            } label: {
                HStack(spacing: Space.s2) {
                    Text("ws.requests").font(.sansSemibold(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.meadowStrong)
                    if scope.stationTickets.unread > 0 { CountBadge(count: scope.stationTickets.unread) }
                }
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .navigationDestination(isPresented: $newRequest) { TicketListView(area: .station, startNew: true) }
    }

    private func handoverModel(_ s: StationOut) -> HandoverModel {
        HandoverModel(api: app.api, queue: app.queue, mode: .station, branch: s.branchId, me: s.workerId)
    }

    private func actionButton(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: Space.s1) {
                Image(systemName: symbol).font(.title3)
                Text(title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 64)
        }
        .buttonStyle(.plain)
        .brandSurface(.regular.interactive(), in: .rect(cornerRadius: 20))
    }

    // MARK: reports and requests waiting

    @ViewBuilder private func pendingReports(_ reports: [PendingReportOut]) -> some View {
        if !reports.isEmpty {
            SiteCard(title: "ws.pending.title") {
                ForEach(reports) { r in
                    let name = r.name(locale: AppLocale.current.rawValue)
                    let n = String(r.quantity)
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Group {
                                switch r.kind {
                                case "returned": Text("ws.pending.returned \(n) \(name)")
                                case "short": Text("ws.pending.short \(n) \(name)")
                                default: Text("ws.pending.waste \(n) \(name)")
                                }
                            }
                            .font(.sans(16)).foregroundStyle(BrandColor.ink)
                            Text("ws.pending.hint").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                        }
                        Spacer(minLength: Space.s2)
                        ToneBadge(text: Text("ws.pending.badge"), tone: .warning)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var requests: some View {
        SiteCard(title: "ws.requests") {
            ForEach(model.openRequests) { r in
                HStack(alignment: .center, spacing: Space.s2) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ws.reqLine \(String(r.quantity)) \(r.productName)").font(.sans(16)).foregroundStyle(BrandColor.ink)
                        if let approved = r.approvedQuantity, r.state != .rejected {
                            Text("ws.approved \(String(approved))").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                    Spacer(minLength: Space.s2)
                    SupplyStatusLabel(request: r)
                    if r.awaitingReceipt {
                        Button("station.received") { Task { await model.confirmReceived(r) } }
                            .buttonStyle(.brandPrimary).controlSize(.small).disabled(model.busy)
                    } else if r.state == .pending {
                        Button("action.cancel", role: .destructive) { Task { await model.cancel(r) } }
                            .buttonStyle(.brandGhost).controlSize(.small).disabled(model.busy)
                    }
                }
                .frame(minHeight: 48)
            }
        }
    }

    // MARK: the stock

    @ViewBuilder private func products(_ s: StationOut) -> some View {
        if s.products.isEmpty {
            EmptyState(title: "station.emptyTitle", message: "station.emptyBody", symbol: "shippingbox")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text("ws.products").font(.display(18, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                    .padding(Space.s4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(s.products) { p in
                    BrandColor.line.frame(height: 1)
                    row(p)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        }
    }

    private func row(_ p: StationProductOut) -> some View {
        HStack(spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: p.name(locale: AppLocale.current.rawValue)).font(.sansSemibold(16)).foregroundStyle(BrandColor.ink)
                    + Text(verbatim: p.kind.map { $0.isEmpty ? "" : " · \($0)" } ?? "")
                    .font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                if p.expected > 0 {
                    EtaLabel(minutes: p.etaMin, at: p.etaAt, confidence: p.etaConfidence).font(.sansSemibold(13, relativeTo: .footnote))
                }
                HStack(spacing: Space.s3) {
                    Text("ws.row.supplied \(String(p.supplied))")
                    Text("ws.row.sold \(String(p.sold))")
                    if p.waste > 0 { Text("ws.row.waste \(String(p.waste))") }
                }
                .font(.sans(13, relativeTo: .footnote)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: Space.s2)
            VStack(spacing: 0) {
                Text(verbatim: String(p.expected)).font(.display(24, relativeTo: .title2)).monospacedDigit().foregroundStyle(BrandColor.ink)
                Text("ws.left").font(.sansSemibold(12, relativeTo: .caption)).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s2)
        .frame(minHeight: 56)
        .contentShape(.rect)
        .contextMenu {
            Button("station.waste", systemImage: "trash") { sheet = .waste(p) }
            Button("station.return", systemImage: "arrow.uturn.backward") { sheet = .returned(p) }
            Button("station.request", systemImage: "shippingbox.and.arrow.backward") { sheet = .supply(p) }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    func brandSectionCentered() -> some View {
        frame(maxWidth: .infinity)
            .padding(Space.s3)
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
            .accessibilityElement(children: .combine)
    }
}

struct SupplyStatusLabel: View {
    let request: SupplyRequestOut

    var body: some View {
        switch request.state {
        case .pending:
            Label("supply.pending", icon: "hourglass").foregroundStyle(BrandColor.warning).font(.caption.weight(.semibold))
        case .approved:
            Label("supply.approved", icon: "checkmark.circle").foregroundStyle(BrandColor.success).font(.caption.weight(.semibold))
        case .partial:
            Label("supply.partial \(request.approvedQuantity ?? 0)", systemImage: "circle.lefthalf.filled")
                .foregroundStyle(BrandColor.success).font(.caption.weight(.semibold))
        case .rejected:
            Label("supply.rejected", icon: "xmark.circle").foregroundStyle(BrandColor.danger).font(.caption.weight(.semibold))
        case .received:
            Label("supply.received", icon: "shippingbox.fill").foregroundStyle(BrandColor.inkMuted).font(.caption.weight(.semibold))
        case .cancelled, .unknown:
            Label("supply.cancelled", systemImage: "minus.circle").foregroundStyle(BrandColor.inkMuted).font(.caption.weight(.semibold))
        }
    }
}

/// Waste (reason required) or a return, with an optional photo, for one product.
struct StockSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: StationModel
    let kind: StationModel.StockKind
    @State var product: StationProductOut?
    @State private var quantity = 1
    @State private var reason = ""
    @State private var note = ""
    @State private var photo: CapturedPhoto?
    @State private var camera = false
    @State private var saved = 0

    private static let wasteReasons: [LocalizedStringResource] = ["waste.damaged", "waste.wilted", "waste.broken", "waste.other"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("station.product", selection: $product) {
                        Text("station.chooseProduct").tag(StationProductOut?.none)
                        ForEach(model.products) { p in
                            Text(p.name(locale: AppLocale.current.rawValue)).tag(StationProductOut?.some(p))
                        }
                    }
                    Stepper(value: $quantity, in: 1...999) {
                        LabeledContent("station.quantity") { Text(String(quantity)).monospacedDigit() }
                    }
                }
                if kind == .waste {
                    Section("waste.reason") {
                        ForEach(Self.wasteReasons, id: \.key) { r in
                            let label = String(localized: r)
                            Button {
                                reason = label
                            } label: {
                                HStack {
                                    Text(r).foregroundStyle(BrandColor.ink)
                                    Spacer()
                                    if reason == label { BrandIcon("checkmark").foregroundStyle(.tint) }
                                }
                            }
                        }
                    }
                }
                Section {
                    TextField("station.note", text: $note, axis: .vertical)
                    PhotoSlotView(title: "waste.photo", symbol: "camera", jpeg: photo?.jpeg, uploading: model.busy && photo != nil,
                                  done: false, failed: false) { camera = true }
                } footer: {
                    Text(kind == .waste ? LocalizedStringKey("waste.photoHint") : LocalizedStringKey("return.photoHint"))
                }
                if let problem = model.problem { Section { ProblemBanner(error: problem) } }
            }
            .siteGround()
            .navigationTitle(kind == .waste ? Text("station.waste") : Text("station.return"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save", systemImage: "checkmark") { save() }
                        .disabled(product == nil || model.busy || (kind == .waste && reason.isEmpty))
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraCapture { captured in
                    camera = false
                    if let captured { photo = captured }
                }
                .ignoresSafeArea()
            }
            .sensoryFeedback(.success, trigger: saved)
        }
        .presentationDetents([.large])
    }

    private func save() {
        guard let product else { return }
        Task {
            if await model.record(kind, product: product.productId, quantity: quantity,
                                  reason: kind == .waste ? reason : nil, note: note, photo: photo?.jpeg) {
                saved += 1
                dismiss()
            }
        }
    }
}

/// Ask the managers for more of a product.
struct SupplyRequestSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: StationModel
    @State var product: StationProductOut?
    @State private var quantity = 10
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("station.product", selection: $product) {
                        Text("station.chooseProduct").tag(StationProductOut?.none)
                        ForEach(model.products) { p in
                            Text(p.name(locale: AppLocale.current.rawValue)).tag(StationProductOut?.some(p))
                        }
                    }
                    Stepper(value: $quantity, in: 1...999, step: 5) {
                        LabeledContent("station.quantity") { Text(String(quantity)).monospacedDigit() }
                    }
                    TextField("station.note", text: $note, axis: .vertical)
                } footer: {
                    Text("supply.hint")
                }
                if let problem = model.problem { Section { ProblemBanner(error: problem) } }
            }
            .siteGround()
            .navigationTitle(Text("station.request"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("supply.send", systemImage: "paperplane") {
                        guard let product else { return }
                        Task {
                            if await model.requestSupply(product: product.productId, quantity: quantity, note: note) { dismiss() }
                        }
                    }
                    .disabled(product == nil || model.busy)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// On the station's home: a colleague is handing me the stand.
struct HandoverBanner: View {
    let name: String
    let open: () -> Void

    var body: some View {
        HStack(spacing: Space.s3) {
            BrandIcon("arrow.left.arrow.right").font(.title2)
            Text("handover.bannerIncoming \(name)").font(.subheadline)
            Spacer()
            Button("handover.bannerOpen", action: open)
                .buttonStyle(.brandPrimary)
                .controlSize(.small)
        }
        .padding(Space.s4)
        .background(BrandColor.hay, in: .rect(cornerRadius: Radius.lg))
        .foregroundStyle(BrandColor.ink)
        .accessibilityElement(children: .combine)
    }
}
