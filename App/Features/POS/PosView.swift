import EponaKit
import SwiftUI

/// The stall till: big Liquid Glass product buttons, the cart, cash / Bit / PayBox (card while
/// `PaymentFlags.cardEnabled`)
/// (recorded, not processed) or Pay by QR (paid through the business's PSP), the photo of the
/// payment when the business requires one, the worker who sells (PIN), the shift drawer,
/// offline-first. Employees sell only at their own stands (the API scopes the till).
struct PosView: View {
    @Environment(AppModel.self) private var app
    @Environment(Theme.self) private var theme
    @Environment(\.fmt) private var fmt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var model: PosModel
    let proofs: PaymentProofModel

    @State private var sheet: Sheet?
    @State private var picking: PosCatalogItem?
    @State private var addedTick = 0
    @State private var soldTick = 0
    @Namespace private var glass

    enum Sheet: Identifiable {
        case cart, worker, shift, scan, receipt(Receipt), sales, gateway
        /// The cart opened straight on the discount (the pay bar's "הנחה" button).
        case discount
        /// The till's helpers: lines for the cart, never a sale by themselves.
        case voice, photo
        /// Bit / PayBox (or cash above the threshold): the photo first, then the sale.
        case proof(PayMethod, total: Int)
        /// The model lives in the sheet's value, so a re-render never loses the count.
        case handover(HandoverModel)
        var id: String {
            switch self {
            case .handover: "handover"
            case .gateway: "gateway"
            case .voice: "voice"
            case .photo: "photo"
            case .proof(let m, let total): "proof-\(m.rawValue)-\(total)"
            case .cart: "cart"
            case .discount: "discount"
            case .worker: "worker"
            case .shift: "shift"
            case .scan: "scan"
            case .receipt(let r): "receipt-\(r.id)"
            case .sales: "sales"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s4) {
                        if model.pending > 0 || !model.refused.isEmpty {
                            PendingBanner(model: model)
                        }
                        if let goal = model.goal {
                            GoalStrip(goal: goal)
                        }
                        if !model.shiftOpen {
                            ShiftPrompt { sheet = .shift }
                        }
                        SaleHelperButtons(voice: { sheet = .voice }, photo: { sheet = .photo })
                        if let problem = model.problem {
                            ProblemBanner(error: problem) { Task { await model.reloadCatalog() } }
                        }
                        if let found = model.comboSuggestion {
                            ComboSuggestionBanner(suggestion: found) {
                                withAnimation(Motion.snappy(reduceMotion)) { model.applyComboSuggestion() }
                                addedTick += 1
                            }
                        }
                        if model.noStock {
                            // A stand employee with nothing to sell: say so (never a blank area).
                            EmptyState(title: "pos.noStock.title", message: "pos.noStock.body", symbol: "shippingbox")
                                .frame(minHeight: 260)
                        } else if model.catalog == nil {
                            if model.problem == nil {
                                ProgressView().frame(maxWidth: .infinity, minHeight: 260)
                            }
                        } else if model.visibleSections.isEmpty {
                            EmptyState(title: "pos.noItems.title", message: "pos.noItems.body", symbol: "square.grid.2x2")
                                .frame(minHeight: 260)
                        } else {
                            TileSectionChips(sections: model.tileSections, selected: $model.section)
                            PosTileGrid(sections: model.visibleSections, inCart: inCart, tap: tap)
                        }
                    }
                    .padding(.horizontal, Space.s4)
                    .padding(.bottom, 120)
                }
                .scrollEdgeEffectStyle(.soft, for: .bottom)
                .refreshable { await model.load() }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { payBar }
            .navigationTitle(Text("pos.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .cart: CartSheet(model: model, pay: pay, qr: { self.sheet = .gateway })
                case .discount: CartSheet(model: model, pay: pay, qr: { self.sheet = .gateway }, startDiscount: true)
                case .worker: WorkerSwitchSheet(model: model)
                case .shift: ShiftSheet(model: model)
                case .scan: ScanSheet(model: model) { self.sheet = nil }
                case .receipt(let r): ReceiptSheet(receipt: r, proofs: proofs)
                case .sales: TillSalesSheet(model: model)
                case .handover(let handover):
                    NavigationStack { HandoverFlowView(model: handover, pos: model) }
                case .voice:
                    VoiceSaleSheet(pos: model, api: app.api) { needsOptions in
                        addedTick += 1
                        // Products with options open their picker, like a tap.
                        if let first = needsOptions.first {
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(450))
                                picking = first
                            }
                        }
                    }
                case .photo:
                    PhotoSaleSheet(pos: model, api: app.api) { item in
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(350))
                            tap(.product(item))
                        }
                    }
                case .gateway:
                    QrPaySheet(pos: model) { receipt in
                        soldTick += 1
                        self.sheet = .receipt(receipt)
                    }
                case .proof(let method, let total):
                    ProofStepSheet(method: method, totalAgorot: total, proofs: proofs) { photo, fix in
                        await payWithProof(method, photo: photo, fix: fix)
                    } done: { receipt in
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(350))
                            self.sheet = .receipt(receipt)
                        }
                    }
                }
            }
            .sheet(item: $picking) { item in
                OptionsSheet(item: item) { choices in
                    model.add(item, choices: choices)
                    addedTick += 1
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: addedTick)
            .sensoryFeedback(.success, trigger: soldTick)
            .task {
                await model.load()
                await proofs.loadRules()
                await model.loadDiscountReasons()
            }
            .task {
                // A till stays open all day: fresh photo links and prices every 15 minutes (a
                // stand employee's own stock every 30 seconds, so transfers show by themselves).
                await model.watchCatalog()
            }
            // Back from the background: the stock may have changed meanwhile.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await model.refreshCatalog() } }
            }
            .task {
                // Retry the offline queue every minute while the till is open.
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    if model.pending > 0 { await model.flush() }
                    if proofs.pending > 0 { await proofs.flush() }
                }
            }
        }
    }

    // MARK: toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { sheet = .worker } label: {
                Label(model.worker?.worker.name ?? String(localized: "pos.whoSells"), systemImage: "person.crop.circle")
                    .labelStyle(.titleAndIcon)
            }
            .accessibilityHint(Text("pos.switchWorkerHint"))
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if model.branches.count > 1 {
                Menu {
                    ForEach(model.branches) { b in
                        Button {
                            Task { await model.selectBranch(b.id) }
                        } label: {
                            if b.id == model.branchID { Label(b.name, systemImage: "checkmark") } else { Text(b.name) }
                        }
                    }
                } label: {
                    Image(systemName: "storefront")
                }
                .accessibilityLabel(Text("pos.branch"))
            }
            if CodeScanner.isAvailable {
                Button { sheet = .scan } label: { Image(systemName: "barcode.viewfinder") }
                    .accessibilityLabel(Text("pos.scan"))
            }
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if !app.session.capabilities.employee {
                    Button("pos.mySales", systemImage: "list.bullet.rectangle") { sheet = .sales }
                }
                Button(model.shiftOpen ? LocalizedStringKey("pos.clockOut") : LocalizedStringKey("pos.clockIn"), systemImage: "clock") { sheet = .shift }
                Button("handover.title", systemImage: "arrow.left.arrow.right") {
                    let pos = model
                    sheet = .handover(HandoverModel(api: app.api, queue: app.queue, mode: .till, branch: pos.branchID,
                                                    token: { pos.activeWorkerToken }))
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel(Text("action.more"))
        }
    }

    // MARK: catalog

    private func inCart(_ tile: PosTile) -> Int {
        switch tile {
        case .product(let item):
            model.cart.lines.filter { $0.item.productId == item.productId }.reduce(0) { $0 + $1.quantity }
        case .combo(let combo):
            model.cart.combos.first { $0.combo.comboId == combo.comboId }?.quantity ?? 0
        }
    }

    private func tap(_ tile: PosTile) {
        switch tile {
        case .combo(let combo):
            withAnimation(Motion.snappy(reduceMotion)) { model.addCombo(combo) }
            addedTick += 1
        case .product(let item):
            if item.options.isEmpty {
                withAnimation(Motion.snappy(reduceMotion)) { model.add(item) }
                addedTick += 1
            } else {
                picking = item
            }
        }
    }

    // MARK: pay bar

    /// The cart capsule; with items in it, it morphs into the three payment buttons.
    private var payBar: some View {
        GlassEffectContainer(spacing: Space.s3) {
            VStack(spacing: Space.s2) {
                Button { sheet = .cart } label: {
                    HStack {
                        Image(systemName: "cart.fill")
                        Text("pos.cartCount \(model.cart.count)")
                        Spacer()
                        Text(fmt.money(model.cart.totalAgorot))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .font(.headline)
                    .padding(.horizontal, Space.s4)
                    .frame(height: 52)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .glassEffectID("cart", in: glass)
                .disabled(model.cart.isEmpty)

                // The discount, labelled and in reach (never hidden in the cart): opens the cart
                // on the discount; once one is applied it shows the amount ("הנחה ‑₪X").
                if !model.cart.lines.isEmpty {
                    DiscountButton(amountAgorot: model.cart.discountAgorot) { sheet = .discount }
                        .glassEffectID("discount", in: glass)
                        .disabled(model.paying)
                }

                if !model.cart.isEmpty {
                    HStack(spacing: Space.s3) {
                        ForEach(PayMethod.offered, id: \.self) { method in
                            Button {
                                Task { await pay(method) }
                            } label: {
                                VStack(spacing: 2) {
                                    PaymentMark(method: method.rawValue, style: .icon, decorative: true)
                                    Text(PayCopy.name(method)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                                }
                                .frame(maxWidth: .infinity, minHeight: 64)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(method == .cash ? theme.onAccent : BrandColor.ink)
                            .overlay {
                                // The method a voice sale heard ("…, ביט"), marked until the sale.
                                if model.suggestedMethod == method {
                                    RoundedRectangle(cornerRadius: 22).strokeBorder(BrandColor.gallop, lineWidth: 3)
                                }
                            }
                            .glassEffect(method == .cash ? .regular.tint(theme.accent).interactive() : .regular.interactive(),
                                         in: .rect(cornerRadius: 22))
                            .glassEffectID("pay-\(method.rawValue)", in: glass)
                            .disabled(model.paying)
                            .accessibilityLabel(Text("pos.payWith \(String(localized: PayCopy.name(method)))"))
                        }
                        Button { sheet = .gateway } label: {
                            VStack(spacing: 2) {
                                Image(systemName: "qrcode").font(.title3)
                                Text("gateway.short").font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 64)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
                        .glassEffectID("pay-qr", in: glass)
                        .disabled(!model.qrAllowed || model.paying)
                        .accessibilityLabel(Text("gateway.title"))
                    }
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s2)
        }
        .animation(Motion.spring(reduceMotion), value: model.cart.isEmpty)
    }

    private func pay(_ method: PayMethod) async {
        guard model.discountsReady else {
            sheet = .cart
            return
        }
        let total = model.cart.totalAgorot
        // No Bit / PayBox sale without its photo (the web's PosScreen): the camera comes first,
        // the sale is recorded only once the photo is attached.
        if proofs.needsPhoto(method, totalAgorot: total) {
            sheet = .proof(method, total: total)
            return
        }
        if let receipt = await model.pay(method) {
            soldTick += 1
            sheet = .receipt(receipt)
            app.rating.goodMoment(.sale)
        }
    }

    /// The photo is attached: record the sale (queued offline with its `client_uuid`), then the
    /// photo for that sale (its own sealed queue offline, so the two travel together), then the
    /// receipt with the three checks resolving.
    private func payWithProof(_ method: PayMethod, photo: CapturedPhoto, fix: ProofFix?) async -> Receipt? {
        guard let receipt = await model.pay(method) else { return nil }
        soldTick += 1
        app.rating.goodMoment(.sale)
        await proofs.attach(saleUUID: receipt.id, jpeg: photo.jpeg, source: photo.source,
                            capturedAt: photo.takenAt, location: fix, branch: model.branchID)
        return receipt
    }
}

/// A product button: name, price, what's left today. Liquid Glass, interactive, with the count
/// already in the cart.
struct ProductTile: View {
    @Environment(\.fmt) private var fmt
    let item: PosCatalogItem
    let inCart: Int
    var readOnly = false
    let action: () -> Void

    var body: some View {
        let soldOut = item.isSoldOut
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.s2) {
                HStack(alignment: .top) {
                    Text(item.name(locale: AppLocale.current.rawValue))
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .foregroundStyle(BrandColor.ink)
                    Spacer(minLength: 0)
                    if inCart > 0 { CartBadge(count: inCart) }
                }
                if let label = item.tileLabel(locale: AppLocale.current.rawValue) {
                    Text(label).font(.caption).foregroundStyle(BrandColor.inkMuted).lineLimit(2)
                }
                Spacer(minLength: 0)
                HStack {
                    Text(fmt.money(item.priceAgorot))
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(BrandColor.ink)
                    Spacer()
                    if soldOut {
                        Text("menu.soldOut").font(.caption.weight(.bold)).foregroundStyle(BrandColor.danger)
                    } else if let left = item.remaining {
                        Text("pos.left \(left)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(left <= 3 ? BrandColor.gallopInk : BrandColor.inkMuted)
                    }
                    if !item.options.isEmpty {
                        Image(systemName: "slider.horizontal.3").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
            .padding(Space.s4)
            .frame(minHeight: 112)
            .overlay(alignment: .leading) { TileColorBar(token: item.tileColor) }
            .contentShape(.rect(cornerRadius: 24))
        }
        // A content tile on a solid surface (glass stays on the till's bars and payment buttons).
        .buttonStyle(TileButtonStyle(cornerRadius: 24))
        .disabled(readOnly || soldOut)
        .opacity(soldOut ? 0.55 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityHint(item.options.isEmpty ? Text("pos.addHint") : Text("pos.optionsHint"))
    }
}

struct ShiftPrompt: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.s3) {
                Image(systemName: "clock.badge.questionmark").font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("pos.noShiftTitle").font(.headline)
                    Text("pos.noShiftBody").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
                Spacer()
                Text("pos.clockIn").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
            }
            .padding(Space.s4)
            .background(BrandColor.hay, in: .rect(cornerRadius: Radius.lg))
        }
        .buttonStyle(.plain)
        .foregroundStyle(BrandColor.ink)
    }
}

/// Sales waiting for the network, and any the API refused.
struct PendingBanner: View {
    let model: PosModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if model.pending > 0 {
                HStack {
                    Image(systemName: "icloud.and.arrow.up")
                    Text("pos.pending \(model.pending)")
                    Spacer()
                    Button("action.retry") { Task { await model.flush() } }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
                .foregroundStyle(BrandColor.warning)
            }
            ForEach(model.refused) { write in
                HStack {
                    Image(systemName: "exclamationmark.octagon").foregroundStyle(BrandColor.danger)
                    VStack(alignment: .leading) {
                        Text("pos.refused").font(.subheadline.weight(.semibold))
                        Text(write.summary).font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                    Spacer()
                    Button("action.dismiss") { Task { await model.dismissRefused(write.id) } }
                        .controlSize(.small)
                }
            }
        }
        .font(.subheadline)
        .padding(Space.s3)
        .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
    }
}

enum PayCopy {
    static func name(_ m: PayMethod) -> LocalizedStringResource {
        switch m {
        case .cash: "pay.cash"
        case .bit: "pay.bit"
        case .paybox: "pay.paybox"
        case .card: "pay.card"
        }
    }

    static func symbol(_ m: PayMethod) -> String {
        switch m {
        case .cash: "banknote"
        case .bit: "iphone.radiowaves.left.and.right"
        case .paybox: "iphone.gen3"
        case .card: "creditcard"
        }
    }
}

/// "נמצא שילוב": the cart's plain lines make up a combination that costs less; one tap swaps.
struct ComboSuggestionBanner: View {
    @Environment(\.fmt) private var fmt
    let suggestion: ComboLogic.Suggestion
    let apply: () -> Void

    var body: some View {
        HStack(spacing: Space.s3) {
            Image(systemName: "square.stack.3d.up.fill").font(.title2).foregroundStyle(BrandColor.gallopInk)
            VStack(alignment: .leading, spacing: 2) {
                Text("menu.found").font(.headline)
                Text("menu.foundBody \(suggestion.name) \(fmt.money(suggestion.priceAgorot)) \(fmt.money(suggestion.listTotalAgorot))")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer()
            Button("menu.apply", action: apply)
                .buttonStyle(.glassProminent)
                .controlSize(.small)
        }
        .padding(Space.s4)
        .background(BrandColor.gallopSoft, in: .rect(cornerRadius: Radius.lg))
        .accessibilityElement(children: .combine)
    }
}
