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

    enum Sheet: Identifiable {
        case waste(StationProductOut?), returned(StationProductOut?), supply(StationProductOut?), close(CloseDayModel)
        case handover(HandoverModel)
        case restock(RestockModel)
        var id: String {
            switch self {
            case .handover: "handover"
            case .restock: "restock"
            case .waste(let p): "waste-\(p?.productId.uuidString ?? "")"
            case .returned(let p): "return-\(p?.productId.uuidString ?? "")"
            case .supply(let p): "supply-\(p?.productId.uuidString ?? "")"
            case .close: "close"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s4) {
                        if let problem = model.problem {
                            ProblemBanner(error: problem) { Task { await model.load() } }
                        }
                        if model.queuedWrites > 0 {
                            GlassChip(text: Text("status.pending \(model.queuedWrites)"), symbol: "icloud.and.arrow.up", tint: BrandColor.warning.opacity(0.3))
                        }
                        if let s = model.station {
                            if let incoming = model.incomingHandover {
                                HandoverBanner(name: incoming.fromName) { sheet = .handover(handoverModel(s)) }
                            }
                            // "היום קיבלת 34 זרים" + "קיבלתי", and stock on its way from another stand.
                            StationReceiptCard(model: scope.receipt) {
                                Task { await model.load() }
                            }
                            // Like the web's station home: one status line, the stock list
                            // right under it, then requests and pre-orders; the goal and the
                            // money fold under "עוד נתונים"; the everyday actions sit in the
                            // thumb zone (the bar below).
                            status(s)
                            products(s)
                            if !model.openRequests.isEmpty { requests }
                            // Pre-orders to hand over today, with "נאסף".
                            StationPreordersCard(model: model)
                            // Stand presence: consent first, then "בדוכן ✓" / "מחוץ לדוכן" / "מיקום כבוי".
                            StationPresenceCard(model: scope.presence, shiftOpen: shiftOpen)
                            actions(s)
                            // "פתח בקשה": a request to the managers, and my requests with news.
                            NavigationLink {
                                TicketListView(area: .station)
                            } label: {
                                HStack {
                                    Label("tickets.open", systemImage: "plus.bubble")
                                        .font(.headline)
                                    Spacer()
                                    if scope.stationTickets.unread > 0 {
                                        Text("tickets.unreadCount \(scope.stationTickets.unread)")
                                            .font(.caption.weight(.bold))
                                            .padding(.horizontal, Space.s2)
                                            .padding(.vertical, 2)
                                            .background(BrandColor.gallop, in: .capsule)
                                            .foregroundStyle(BrandColor.onGallop)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .padding(.horizontal, Space.s3)
                                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                            }
                            .buttonStyle(.plain)
                            // "המשמרות שלי": confirm my shifts, hand one over, take one from the market.
                            NavigationLink {
                                MyShiftsView()
                            } label: {
                                Label("shifts.mine.title", systemImage: "calendar.badge.clock")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                    .padding(.horizontal, Space.s3)
                                    .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                            }
                            .buttonStyle(.plain)
                            // The AI helper ("עוזר AI"): fixes become requests to the managers.
                            CopilotCard { Task { await model.load() } }
                            // המכירות שלי היום, with "דווח על טעות" on each sale.
                            MySalesLink()
                            DisclosureGroup(isExpanded: $moreOpen) {
                                VStack(alignment: .leading, spacing: Space.s3) {
                                    // "My goal today", refreshed with the station (and after each sale).
                                    if let goal = model.goal {
                                        GoalCard(goal: goal)
                                    }
                                    header(s)
                                }
                                .padding(.top, Space.s2)
                            } label: {
                                Text("station.moreData")
                                    .font(.headline)
                                    .foregroundStyle(BrandColor.ink)
                                    .frame(minHeight: 44)
                            }
                        } else if model.loading {
                            ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                        } else {
                            EmptyState(title: "station.emptyTitle", message: "station.emptyBody", symbol: "shippingbox")
                        }
                    }
                    .padding(.horizontal, Space.s4)
                    .padding(.bottom, Space.s12)
                }
                .safeAreaInset(edge: .bottom) {
                    if let s = model.station { thumbBar(s) }
                }
                .refreshable {
                    await model.load()
                    await scope.receipt.load(branch: model.station?.branchId)
                    await syncPresence()
                }
            }
            .navigationTitle(Text("station.title"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BusinessSwitcherButton() }
                // "קהילת הצוות", like the web station's header link.
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        TeamFeedView()
                    } label: {
                        Label("team.title", systemImage: "person.3")
                    }
                }
            }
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
                case .close(let close):
                    // The model lives in the sheet's value, so a re-render never loses the count.
                    CloseDayView(model: close) {
                        Task { await model.load() }
                    }
                }
            }
            .task {
                await model.load()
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

    // MARK: under "עוד נתונים": supplied / sold / left and the day's money

    private func header(_ s: StationOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s3) {
                StockTile(title: "station.supplied", value: s.supplied, symbol: "shippingbox")
                StockTile(title: "station.sold", value: s.sold, symbol: "cart")
                StockTile(title: "station.left", value: s.left, symbol: "tray", accent: true)
            }
            HStack(spacing: Space.s3) {
                MetricTile(title: "station.salesToday", value: fmt.money(s.salesAgorot), symbol: "banknote")
                MetricTile(title: "station.salesCount", value: String(s.salesCount), symbol: "number")
            }
            // Expected from the stock beside what was actually sold (never added together).
            if let expected = s.expectedAgorot, expected > 0 {
                HStack(spacing: Space.s3) {
                    MetricTile(title: "station.expected", value: fmt.money(ControlMoney.whole(expected)), symbol: "tag")
                    MetricTile(title: "station.actual", value: fmt.money(ControlMoney.whole(s.actualAgorot ?? 0)), symbol: "checkmark.circle")
                    MetricTile(title: "station.remaining", value: fmt.money(ControlMoney.whole(s.remainingValueAgorot ?? 0)), symbol: "shippingbox")
                }
                ExpectedBreakdownView(lines: s.expectedLines ?? [], unit: StockUnit.word(he: nil, en: nil, locale: AppLocale.current.rawValue))
            }
        }
    }

    // MARK: the status line

    /// The stand, the shift and today's numbers in one line: left (strong), sold, sales.
    private func status(_ s: StationOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack {
                Label(s.branchName, systemImage: "storefront")
                    .font(.headline)
                    .foregroundStyle(BrandColor.ink)
                Spacer()
                if s.isClosed {
                    GlassChip(text: Text("station.closed"), symbol: "lock.fill", tint: BrandColor.meadow.opacity(0.25))
                } else if s.shiftOpen {
                    GlassChip(text: Text("status.onShift"), symbol: "clock.badge.checkmark", tint: BrandColor.success.opacity(0.2))
                }
            }
            HStack(spacing: Space.s2) {
                GlassChip(text: Text("station.leftChip \(s.left)"), symbol: "tray", tint: BrandColor.meadow.opacity(0.25))
                GlassChip(text: Text("station.soldChip \(s.sold)"), symbol: "cart", tint: BrandColor.surfaceSunken)
                GlassChip(text: Text(verbatim: fmt.money(s.salesAgorot)), symbol: "banknote", tint: BrandColor.surfaceSunken)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: the thumb zone

    /// "בקשת מלאי", "דיווח פחת" and the close of the day, always one tap away above the tabs.
    private func thumbBar(_ s: StationOut) -> some View {
        GlassEffectContainer(spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                // "בקשת מלאי": several products at once, sourced by the server (like the web).
                Button { sheet = .restock(RestockModel(api: app.api, queue: app.queue, branch: s.branchId)) } label: {
                    Label("station.request", systemImage: "shippingbox.and.arrow.backward")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.glassProminent)
                Button { sheet = .waste(nil) } label: {
                    Label("station.waste", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.glass)
                Button {
                    sheet = .close(CloseDayModel(station: s, api: app.api, queue: app.queue, locale: .current))
                } label: {
                    Label("station.closeDay", systemImage: "moon.stars")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.glass)
            }
            .disabled(s.isClosed)
            .padding(.horizontal, Space.s4)
            .padding(.vertical, Space.s2)
        }
    }

    // MARK: actions

    /// The less frequent ones, after the stock: a return, a handover, the closed day's view.
    private func actions(_ s: StationOut) -> some View {
        GlassEffectContainer(spacing: Space.s3) {
            VStack(spacing: Space.s3) {
                HStack(spacing: Space.s3) {
                    actionButton("station.return", symbol: "arrow.uturn.backward") { sheet = .returned(nil) }
                }
                .disabled(s.isClosed)
                // Leaving mid-day and someone takes over: hand over instead of closing.
                Button {
                    sheet = .handover(handoverModel(s))
                } label: {
                    Label("handover.entryButton", systemImage: "arrow.left.arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glass)
                .disabled(s.isClosed)
            }
        }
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
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
    }

    // MARK: supply requests

    private var requests: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("station.requests").sectionTitle()
            ForEach(model.openRequests) { r in
                Card {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "\(r.productName) · \(Bidi.ltr("\(r.quantity)"))")
                                .font(.body.weight(.semibold))
                            SupplyStatusLabel(request: r)
                        }
                        Spacer()
                        if r.awaitingReceipt {
                            Button("station.received") { Task { await model.confirmReceived(r) } }
                                .buttonStyle(.glassProminent)
                                .controlSize(.small)
                                .disabled(model.busy)
                        } else if r.state == .pending {
                            Button("action.cancel", role: .destructive) { Task { await model.cancel(r) } }
                                .buttonStyle(.glass)
                                .controlSize(.small)
                                .disabled(model.busy)
                        }
                    }
                }
            }
        }
    }

    // MARK: products

    private func products(_ s: StationOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("station.products").sectionTitle()
            ForEach(s.products) { p in
                Card(padding: Space.s3) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name(locale: AppLocale.current.rawValue)).font(.body.weight(.semibold))
                            Text("station.productLine \(p.supplied) \(p.sold) \(p.waste + p.returned)")
                                .font(.caption)
                                .foregroundStyle(BrandColor.inkMuted)
                                .monospacedDigit()
                            if p.expected > 0 {
                                EtaLabel(minutes: p.etaMin, at: p.etaAt, confidence: p.etaConfidence)
                                    .font(.caption)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(String(p.expected))
                                .font(.system(.title2, design: .rounded).weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(p.expected <= 3 ? BrandColor.gallopInk : BrandColor.ink)
                            Text("station.left").font(.caption2).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                    .contextMenu {
                        Button("station.waste", systemImage: "trash") { sheet = .waste(p) }
                        Button("station.return", systemImage: "arrow.uturn.backward") { sheet = .returned(p) }
                        Button("station.request", systemImage: "shippingbox.and.arrow.backward") { sheet = .supply(p) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct StockTile: View {
    let title: LocalizedStringKey
    let value: Int
    let symbol: String
    var accent = false

    var body: some View {
        VStack(spacing: Space.s1) {
            Image(systemName: symbol).font(.footnote).foregroundStyle(BrandColor.inkMuted)
            Text(String(value))
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(accent ? BrandColor.meadow : BrandColor.ink)
                .contentTransition(.numericText())
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.s3)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

struct SupplyStatusLabel: View {
    let request: SupplyRequestOut

    var body: some View {
        switch request.state {
        case .pending:
            Label("supply.pending", systemImage: "hourglass").foregroundStyle(BrandColor.warning).font(.caption.weight(.semibold))
        case .approved:
            Label("supply.approved", systemImage: "checkmark.circle").foregroundStyle(BrandColor.success).font(.caption.weight(.semibold))
        case .partial:
            Label("supply.partial \(request.approvedQuantity ?? 0)", systemImage: "circle.lefthalf.filled")
                .foregroundStyle(BrandColor.success).font(.caption.weight(.semibold))
        case .rejected:
            Label("supply.rejected", systemImage: "xmark.circle").foregroundStyle(BrandColor.danger).font(.caption.weight(.semibold))
        case .received:
            Label("supply.received", systemImage: "shippingbox.fill").foregroundStyle(BrandColor.inkMuted).font(.caption.weight(.semibold))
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
                                    if reason == label { Image(systemName: "checkmark").foregroundStyle(.tint) }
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
            Image(systemName: "arrow.left.arrow.right").font(.title2)
            Text("handover.bannerIncoming \(name)").font(.subheadline)
            Spacer()
            Button("handover.bannerOpen", action: open)
                .buttonStyle(.glassProminent)
                .controlSize(.small)
        }
        .padding(Space.s4)
        .background(BrandColor.hay, in: .rect(cornerRadius: Radius.lg))
        .foregroundStyle(BrandColor.ink)
        .accessibilityElement(children: .combine)
    }
}
