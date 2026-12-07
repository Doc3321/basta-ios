import EponaKit
import SwiftUI

/// רישום מכירה, the stand layout's middle tab: "בחר סוגי זרים" as photo tiles with the price
/// and a −/qty/+ stepper (the accent edge when chosen), search and the barcode scanner, the item
/// count and total, and the pay bar: one big button per method (מזומן / Bit / PayBox) records
/// the sale; for Bit / PayBox (or cash above the threshold) that tap opens the camera and the
/// photo records it (the sale is recorded only once the photo is attached), then the three checks
/// resolve inline. A discount in percent ("עוד אפשרויות") needs a reason from the business's
/// list and stays within the seller's maximum. Everything else is
/// the till's: offline queue, combinations, the worker (PIN), the shift and the handover; the
/// full till (cart, per-line discounts, card, Pay by QR) is one tap away in the menu.
struct SaleEntryView: View {
    @Environment(AppModel.self) private var app
    @Environment(Theme.self) private var theme
    @Environment(\.fmt) private var fmt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: PosModel
    let proofs: PaymentProofModel

    @State private var method: PayMethod = .cash
    @State private var query = ""
    @State private var percent = ""
    @State private var reason: String?
    @State private var note = ""
    /// The percent this screen spread over the lines (so clearing it clears them).
    @State private var appliedPercent = false
    @State private var photo: CapturedPhoto?
    @State private var withLocation = false
    @State private var location = LocationOnce()
    @State private var camera = false
    @State private var gallery = false
    @State private var last: Receipt?
    @State private var sheet: Sheet?
    @State private var addedTick = 0
    @State private var soldTick = 0
    /// A method tapped in the pay bar that waits for its receipt photo (then records at once).
    @State private var fastPending = false
    @State private var moreOptions = false

    enum Sheet: Identifiable {
        case worker, shift, scan, sales, fullTill
        case receipt(Receipt)
        case options(PosCatalogItem)
        case handover(HandoverModel)
        var id: String {
            switch self {
            case .worker: "worker"
            case .shift: "shift"
            case .scan: "scan"
            case .sales: "sales"
            case .fullTill: "till"
            case .receipt(let r): "receipt-\(r.id)"
            case .options(let i): "options-\(i.productId.uuidString)"
            case .handover: "handover"
            }
        }
    }

    private static let methods: [PayMethod] = [.cash, .bit, .paybox]
    private var locale: String { AppLocale.current.rawValue }

    // MARK: derived

    private var percentValue: Double {
        let v = Double(percent.replacingOccurrences(of: ",", with: ".")) ?? 0
        return min(max(v, 0), 100)
    }

    /// The cart as it will be sold (the percent spread over the lines).
    private var preview: Cart {
        model.cart.withPercentDiscount(percentValue, reason: reason, note: note)
    }

    private var discountIssue: DiscountRules.Issue? {
        guard percentValue > 0 else { return nil }
        return preview.lines.compactMap { model.discountIssue($0) }.first
    }

    private var needsPhoto: Bool { proofs.needsPhoto(method, totalAgorot: preview.totalAgorot) }

    private var items: [PosCatalogItem] {
        let all = model.catalog?.items ?? []
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        if let exact = model.item(forCode: q) { return [exact] }
        return all.filter {
            $0.name(locale: locale).lowercased().contains(q) || $0.nameHe.lowercased().contains(q)
        }
    }

    // MARK: body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s4) {
                    banners
                    if let last { LastSaleCard(receipt: last, proofs: proofs) { sheet = .receipt(last) } }
                    picker
                    if !(model.catalog?.combos ?? []).isEmpty { combos }
                    summary
                    // A method whose camera was cancelled: the photo step stays for a retake,
                    // the library or the location (the bar below records once it's there).
                    if needsPhoto && !model.cart.isEmpty { proofArea }
                    // "עוד אפשרויות": the discount on the whole sale (the web's "more options").
                    DisclosureGroup(isExpanded: $moreOptions) {
                        discount.padding(.top, Space.s2)
                        PosGiftCardField(model: model).padding(.top, Space.s2)
                    } label: {
                        Text("sale.moreOptions")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BrandColor.ink)
                            .frame(minHeight: 44)
                    }
                }
                .padding(.horizontal, Space.s4)
                .padding(.bottom, Space.s4)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Backdrop())
            .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
            .navigationTitle(Text("sale.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .refreshable { await model.load() }
            .task {
                await model.load()
                await proofs.loadRules()
                await model.loadDiscountReasons()
            }
            .task {
                // The screen stays open all day: fresh photo links and prices every 15 minutes.
                await model.watchCatalog()
            }
            .task(id: app.scope?.products.revision ?? 0) {
                // A product added from Stock or the menu: on the tiles at once.
                if (app.scope?.products.revision ?? 0) > 0 { await model.reloadCatalog() }
            }
            .task {
                // The offline queue, every minute while the screen is open.
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    if model.pending > 0 { await model.flush() }
                    if proofs.pending > 0 { await proofs.flush() }
                }
            }
            .onChange(of: model.cart.isEmpty) { _, empty in
                if !empty { last = nil }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .worker: WorkerSwitchSheet(model: model)
                case .shift: ShiftSheet(model: model)
                case .scan: ScanSheet(model: model) { self.sheet = nil }
                case .sales: TillSalesSheet(model: model)
                case .fullTill: PosView(model: model, proofs: proofs).presentationDetents([.large])
                case .receipt(let r): ReceiptSheet(receipt: r, proofs: proofs)
                case .options(let item):
                    OptionsSheet(item: item) { choices in
                        model.add(item, choices: choices)
                        addedTick += 1
                    }
                case .handover(let handover):
                    NavigationStack { HandoverFlowView(model: handover, pos: model) }
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraCapture { captured in
                    camera = false
                    if let captured {
                        photo = captured
                        // The rush path: the method's tap opened the camera; the photo records it.
                        if fastPending { fastPending = false; Task { await save() } }
                    } else {
                        fastPending = false
                    }
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $gallery) {
                CameraCapture(source: .photoLibrary) { captured in
                    gallery = false
                    if let captured { photo = captured }
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: addedTick)
            .sensoryFeedback(.success, trigger: soldTick)
        }
    }

    // MARK: toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { sheet = .worker } label: {
                Label(model.worker?.worker.name ?? String(localized: "pos.whoSells"), systemImage: "person.crop.circle")
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
            }
            .accessibilityHint(Text("pos.switchWorkerHint"))
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if model.branches.count > 1 {
                    Picker("pos.branch", selection: Binding(
                        get: { model.branchID },
                        set: { id in if let id { Task { await model.selectBranch(id) } } })) {
                        ForEach(model.branches) { b in Text(b.name).tag(UUID?.some(b.id)) }
                    }
                }
                Button(model.shiftOpen ? LocalizedStringKey("pos.clockOut") : LocalizedStringKey("pos.clockIn"), systemImage: "clock") {
                    sheet = .shift
                }
                Button("handover.title", systemImage: "arrow.left.arrow.right") {
                    let pos = model
                    sheet = .handover(HandoverModel(api: app.api, queue: app.queue, mode: .till, branch: pos.branchID,
                                                    token: { pos.activeWorkerToken }))
                }
                if !app.session.capabilities.employee {
                    Button("pos.mySales", systemImage: "list.bullet.rectangle") { sheet = .sales }
                }
                Button("sale.fullTill", systemImage: "cart") { sheet = .fullTill }
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel(Text("action.more"))
        }
    }

    // MARK: banners

    @ViewBuilder
    private var banners: some View {
        if let goal = model.goal {
            GoalStrip(goal: goal)
        }
        if model.pending > 0 || !model.refused.isEmpty {
            PendingBanner(model: model)
        }
        if !model.shiftOpen {
            ShiftPrompt { sheet = .shift }
        }
        if let problem = model.problem {
            ProblemBanner(error: problem) { Task { await model.reloadCatalog() } }
        }
        if let found = model.comboSuggestion {
            ComboSuggestionBanner(suggestion: found) {
                withAnimation(Motion.snappy(reduceMotion)) { model.applyComboSuggestion() }
                addedTick += 1
            }
        }
    }

    // MARK: products

    private var picker: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                pickTitle.sectionTitle()
                Spacer(minLength: Space.s2)
            }
            HStack(spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    Image(systemName: "magnifyingglass").foregroundStyle(BrandColor.inkMuted)
                    TextField("sale.search", text: $query)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .foregroundStyle(BrandColor.inkMuted)
                            .accessibilityLabel(Text("action.clear"))
                    }
                }
                .padding(.horizontal, Space.s3)
                .frame(minHeight: 44)
                .background(BrandColor.surfaceSunken, in: .capsule)
                if CodeScanner.isAvailable {
                    Button { sheet = .scan } label: {
                        Image(systemName: "barcode.viewfinder").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(Text("pos.scan"))
                }
            }
            if model.catalog == nil {
                LazyVGrid(columns: columns, spacing: Space.s2) {
                    ForEach(0..<6, id: \.self) { _ in SaleTileSkeleton() }
                }
            } else if items.isEmpty {
                VStack(spacing: Space.s2) {
                    Text(query.isEmpty ? LocalizedStringKey("sale.noProducts") : LocalizedStringKey("sale.noMatch"))
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.inkMuted)
                    if !query.isEmpty {
                        Button("sale.clearSearch") { query = "" }.buttonStyle(.glass)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.s6)
            } else {
                LazyVGrid(columns: columns, spacing: Space.s2) {
                    ForEach(items) { item in
                        SaleTile(item: item, quantity: model.cart.quantity(of: item.productId),
                                 category: categoryName(item)) {
                            plus(item)
                        } minus: {
                            withAnimation(Motion.snappy(reduceMotion)) { model.cart.removeOne(of: item.productId) }
                        }
                    }
                }
                // A photo whose signed link expired: fresh links (at most twice a minute).
                .environment(\.signedPhotoFailed, { [model] in Task { await model.photoFailed() } })
            }
        }
    }

    /// "בחר סוגי זרים" in the business's own unit word, else "בחר מוצרים".
    private var pickTitle: Text {
        let th = app.scope?.control.control?.thresholds
        let word = locale == "en" ? th?.unitEn : th?.unitHe
        if let word, !word.trimmingCharacters(in: .whitespaces).isEmpty {
            return Text("sale.pickUnit \(word)")
        }
        return Text("sale.pick")
    }

    // Wide enough for two 44 pt −/+ buttons and the count between them.
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: 124, maximum: 180), spacing: Space.s2)] }

    /// The product's category name (for its picture when there's no photo).
    private func categoryName(_ item: PosCatalogItem) -> String? {
        guard let id = item.categoryId else { return nil }
        guard let c = model.catalog?.categories.first(where: { $0.id == id }) else { return nil }
        return locale == "en" ? (c.nameEn ?? c.nameHe) : c.nameHe
    }

    private func plus(_ item: PosCatalogItem) {
        if item.options.isEmpty {
            withAnimation(Motion.snappy(reduceMotion)) { model.add(item) }
            addedTick += 1
        } else {
            sheet = .options(item)
        }
    }

    /// The owner's combinations as chips (priced by the server, never a discount).
    private var combos: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    ForEach(model.catalog?.combos ?? []) { combo in
                        let n = model.cart.combos.first { $0.combo.comboId == combo.comboId }?.quantity ?? 0
                        let soldOut = (combo.remaining ?? 1) <= 0
                        Button {
                            withAnimation(Motion.snappy(reduceMotion)) { model.addCombo(combo) }
                            addedTick += 1
                        } label: {
                            HStack(spacing: Space.s1) {
                                Image(systemName: "square.stack.3d.up")
                                Text(combo.name(locale: locale)).lineLimit(1)
                                Text(fmt.money(combo.priceAgorot)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                                if n > 0 { CartBadge(count: n) }
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(BrandColor.ink)
                            .padding(.horizontal, Space.s3)
                            .frame(minHeight: 44)
                            .overlay(Capsule().strokeBorder(n > 0 ? theme.accent : Color.clear, lineWidth: 2))
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        // Tappable chips over the tiles: interactive glass, like the till's section chips.
                        .glassEffect(.regular.interactive(!soldOut), in: .capsule)
                        .disabled(soldOut)
                        .opacity(soldOut ? 0.5 : 1)
                        .accessibilityLabel(Text("menu.comboTile \(combo.name(locale: locale))"))
                    }
                }
            }
        }
    }

    // MARK: total

    private var summary: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("sale.total").font(.subheadline.weight(.medium)).foregroundStyle(BrandColor.ink)
                Text(fmt.money(preview.totalAgorot, always: true))
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer(minLength: Space.s2)
            VStack(alignment: .trailing, spacing: 2) {
                Text("sale.items \(preview.count)").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                if preview.discountAgorot > 0 {
                    Text("sale.discountApplied \(fmt.money(preview.discountAgorot))")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .padding(.vertical, Space.s1)
        .accessibilityElement(children: .combine)
    }

    /// The receipt photo, right under the method: a dashed area to take it (camera first; the
    /// library only when the business allows it), then the preview with retake.
    private var proofArea: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if let photo, let image = UIImage(data: photo.jpeg) {
                HStack(spacing: Space.s3) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 64, height: 64)
                        .clipShape(.rect(cornerRadius: Radius.md))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Label("sale.proofReady", systemImage: "checkmark.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BrandColor.ink)
                        Text("sale.proofReadyHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                    Spacer(minLength: Space.s2)
                    Button("proof.retake") { takePhoto() }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
                .padding(Space.s3)
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
            } else {
                Button { takePhoto() } label: {
                    VStack(spacing: Space.s1) {
                        Image(systemName: "camera").font(.title3).foregroundStyle(theme.accent)
                        Text("sale.proofTitle \(String(localized: PayCopy.name(method)))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BrandColor.ink)
                        Text(method == .cash ? LocalizedStringKey("proof.cashHint") : LocalizedStringKey("sale.proofHint"))
                            .font(.caption)
                            .foregroundStyle(BrandColor.inkMuted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: 88)
                    .padding(Space.s3)
                    .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.lg)
                            .strokeBorder(BrandColor.lineStrong, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
                    .contentShape(.rect(cornerRadius: Radius.lg))
                }
                .buttonStyle(.plain)
                .disabled(!CameraCapture.hasCamera && proofs.rules?.galleryAllowed != true)
                if proofs.rules?.galleryAllowed == true, CameraCapture.hasCamera {
                    Button("proof.gallery", systemImage: "photo.on.rectangle") { gallery = true }
                        .font(.footnote.weight(.semibold))
                }
            }
            if proofs.rules?.gpsEnabled == true {
                Toggle(isOn: $withLocation) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("proof.location").font(.subheadline)
                        Text("proof.locationHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
        }
    }

    private func takePhoto() {
        if CameraCapture.hasCamera { camera = true } else { gallery = true }
    }

    // MARK: discount

    private var discount: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("sale.discount").font(.subheadline.weight(.medium)).foregroundStyle(BrandColor.ink)
            HStack(spacing: Space.s2) {
                HStack(spacing: Space.s1) {
                    TextField(text: $percent, prompt: Text(verbatim: "0")) { Text("sale.discountPercent") }
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.center)
                        .monospacedDigit()
                    Text(verbatim: "%").foregroundStyle(BrandColor.inkMuted)
                }
                .environment(\.layoutDirection, .leftToRight)
                .padding(.horizontal, Space.s3)
                .frame(width: 88, height: 44)
                .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                Menu {
                    Picker("discount.reason", selection: $reason) {
                        Text("sale.reasonPick").tag(String?.none)
                        ForEach(model.discountReasons?.reasons ?? []) { r in
                            Text(r.label(locale: locale)).tag(String?.some(r.key))
                        }
                    }
                } label: {
                    HStack {
                        Text(model.reason(reason)?.label(locale: locale) ?? (percentValue > 0 ? String(localized: "sale.reasonRequired") : String(localized: "sale.reasonPick")))
                            .lineLimit(1)
                            .foregroundStyle(reason == nil ? BrandColor.inkMuted : BrandColor.ink)
                        Spacer(minLength: Space.s1)
                        Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                    .font(.subheadline)
                    .padding(.horizontal, Space.s3)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                }
                .accessibilityLabel(Text("discount.reason"))
            }
            if model.reason(reason)?.noteRequired == true, percentValue > 0 {
                TextField("discount.note", text: $note, axis: .vertical)
                    .padding(Space.s3)
                    .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
            }
            if let issue = discountIssue, !model.cart.isEmpty {
                Label(issueText(issue), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.danger)
            } else {
                Text("discount.max \(model.maxDiscountPct)").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
        }
    }

    private func issueText(_ issue: DiscountRules.Issue) -> LocalizedStringResource {
        switch issue {
        case .reasonRequired: "discount.needReason"
        case .noteRequired: "discount.needNote"
        case .overLimit(let max): "discount.overLimit \(max)"
        }
    }

    // MARK: save

    /// The pay bar, always in the same place: how the customer pays (cash chosen to start with,
    /// the most common), then one big button that says what it does: "גבה ₪171 במזומן". A method
    /// that needs a receipt photo (Bit/PayBox, large cash) says so under the button, opens the
    /// camera from that tap and records the sale as soon as the photo is taken. A solid ground
    /// behind it, so the products never show through.
    private var saveBar: some View {
        let blocked = model.cart.isEmpty || model.paying || discountIssue != nil
        return VStack(spacing: Space.s2) {
            PayMethodButtons(methods: Self.methods, selection: $method)
                .disabled(model.paying)
            Button { fastPay(method) } label: {
                HStack(spacing: Space.s2) {
                    if model.paying { ProgressView() }
                    chargeTitle
                }
                .primaryActionLabel()
            }
            .buttonStyle(.glassProminent)
            .disabled(blocked)
            // The UI test sells with the cash identifier: cash is the method chosen to start with.
            .accessibilityIdentifier("sale.pay.\(method.rawValue)")
            .accessibilityHint(needsPhoto ? Text("sale.needPhoto") : Text(""))
            // Why the button can't be pressed, or what it will do next, in one line.
            Group {
                if model.cart.isEmpty, let last {
                    // The sale just recorded, right where the worker's thumb is.
                    Label {
                        Text(last.queued ? LocalizedStringKey("receipt.queued") : LocalizedStringKey("sale.savedAmount \(fmt.money(last.totalAgorot))"))
                    } icon: {
                        Image(systemName: last.queued ? "icloud.and.arrow.up" : "checkmark.circle.fill")
                            .foregroundStyle(last.queued ? BrandColor.warning : BrandColor.success)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                } else if model.cart.isEmpty {
                    Text("sale.charge.pickFirst")
                } else if discountIssue != nil {
                    Text("sale.charge.fixDiscount")
                } else if needsPhoto && photo == nil {
                    Label("sale.charge.photoNext", systemImage: "camera")
                }
            }
            .font(.footnote)
            .foregroundStyle(BrandColor.inkMuted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s2)
        .background {
            BrandColor.surface
                .overlay(alignment: .top) { Rectangle().fill(BrandColor.line).frame(height: 1) }
                .ignoresSafeArea(edges: .bottom)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("sale.method"))
        .onChange(of: method) { _, _ in photo = nil }
    }

    /// "גבה ₪171 במזומן" (the method in the words, so the button says exactly what happens).
    private var chargeTitle: Text {
        let total = fmt.money(preview.totalAgorot, always: true)
        switch method {
        case .cash: return Text("sale.charge.cash \(total)")
        case .bit: return Text("sale.charge.bit \(total)")
        case .paybox: return Text("sale.charge.paybox \(total)")
        case .card: return Text("sale.charge.other \(total)")
        }
    }

    private func fastPay(_ m: PayMethod) {
        guard !model.cart.isEmpty, !model.paying, discountIssue == nil else { return }
        if method != m {
            photo = nil
            method = m
        }
        if proofs.needsPhoto(m, totalAgorot: preview.totalAgorot) && photo == nil {
            fastPending = true
            takePhoto()
        } else {
            Task { await save() }
        }
    }

    /// The percent goes on the lines, then the sale is recorded (queued offline with its
    /// `client_uuid`); a required photo goes up for that sale right after (its own queue
    /// offline), and the checks resolve on the card at the top.
    private func save() async {
        if percentValue > 0 {
            model.cart = preview
            appliedPercent = true
        } else if appliedPercent {
            for line in model.cart.lines { model.cart.setDiscount(line.id, agorot: 0, reason: nil, note: nil) }
            appliedPercent = false
        }
        guard model.discountsReady else { return }
        let total = model.cart.totalAgorot
        let photoNeeded = proofs.needsPhoto(method, totalAgorot: total)
        if photoNeeded && photo == nil { return }
        var fix: ProofFix?
        if photoNeeded, withLocation, let loc = await location.fix() {
            fix = (loc.coordinate.latitude, loc.coordinate.longitude, max(loc.horizontalAccuracy, 0))
        }
        guard let receipt = await model.pay(method) else { return }
        soldTick += 1
        app.rating.goodMoment(.sale)
        if photoNeeded, let photo {
            await proofs.attach(saleUUID: receipt.id, jpeg: photo.jpeg, source: photo.source,
                                capturedAt: photo.takenAt, location: fix, branch: model.branchID)
        }
        withAnimation(Motion.snappy(reduceMotion)) {
            last = receipt
            photo = nil
            // Every sale starts the same way: cash chosen (the most common).
            method = .cash
            percent = ""
            reason = nil
            note = ""
            appliedPercent = false
            withLocation = false
        }
    }
}

/// A product to sell: its photo (or a calm placeholder), name, price, −/qty/+; the accent edge
/// once chosen; sold out shown but not sellable.
struct SaleTile: View {
    @Environment(Theme.self) private var theme
    @Environment(\.fmt) private var fmt
    let item: PosCatalogItem
    let quantity: Int
    /// The category's name, for the picture when there's no photo.
    var category: String? = nil
    let plus: () -> Void
    let minus: () -> Void

    private var locale: String { AppLocale.current.rawValue }

    /// One soft colour per category (else per menu section) behind the photo; meadow without.
    private var categoryTint: Color {
        guard let key = item.categoryId ?? item.sectionId else { return AccentHue.meadow.color }
        return AccentHash.hue(for: key).color
    }

    var body: some View {
        let soldOut = item.isSoldOut
        VStack(spacing: Space.s1) {
            Button(action: plus) {
                VStack(spacing: Space.s1) {
                    ProductThumb(name: item.name(locale: locale), path: item.photoUrl, size: 64, tint: categoryTint, category: category)
                    Text(item.name(locale: locale))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BrandColor.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .truncationMode(.tail)
                    Text(soldOut ? String(localized: "menu.soldOut") : fmt.money(item.priceAgorot))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(soldOut ? BrandColor.danger : BrandColor.inkMuted)
                }
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(soldOut)
            HStack(spacing: 0) {
                Button(action: minus) {
                    Image(systemName: "minus")
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .disabled(quantity == 0)
                .accessibilityLabel(Text("sale.less \(item.name(locale: locale))"))
                Text(verbatim: String(quantity))
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(quantity > 0 ? BrandColor.ink : BrandColor.inkMuted)
                    .frame(maxWidth: .infinity)
                    .contentTransition(.numericText())
                Button(action: plus) {
                    Image(systemName: "plus")
                        .frame(width: 36, height: 36)
                        .foregroundStyle(quantity > 0 ? theme.onAccent : BrandColor.ink)
                        .background(quantity > 0 ? theme.accent : BrandColor.surfaceSunken, in: .circle)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .disabled(soldOut)
                .accessibilityIdentifier("sale.tile.add")
                .accessibilityLabel(Text("sale.more \(item.name(locale: locale))"))
            }
            .buttonStyle(.plain)
        }
        .padding(Space.s2)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceRaised)
            if quantity > 0 {
                RoundedRectangle(cornerRadius: Radius.lg).fill(theme.accent.opacity(0.06))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: Radius.lg)
                .strokeBorder(quantity > 0 ? theme.accent : BrandColor.line, lineWidth: quantity > 0 ? 2 : 1))
        .overlay {
            // The accent ring around a chosen tile (a soft halo outside the edge).
            if quantity > 0 {
                RoundedRectangle(cornerRadius: Radius.lg + 3)
                    .strokeBorder(theme.accent.opacity(0.25), lineWidth: 3)
                    .padding(-4)
                    .accessibilityHidden(true)
            }
        }
        .opacity(soldOut ? 0.55 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityValue(Text(verbatim: String(quantity)))
    }
}

struct SaleTileSkeleton: View {
    var body: some View {
        VStack(spacing: Space.s1) {
            RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.surfaceSunken).frame(width: 64, height: 64)
            Text(verbatim: "גרברות").font(.subheadline.weight(.semibold))
            Text(verbatim: "₪60").font(.caption)
            Text(verbatim: "0").font(.headline)
        }
        .padding(Space.s2)
        .frame(maxWidth: .infinity)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .redacted(reason: .placeholder)
        .accessibilityHidden(true)
    }
}

/// The sale just recorded: total and method, and for a photo sale the three checks as chips
/// resolving live (✓ הסכום תואם ✓ לא זוהתה כפילות ✓ העסקה אושרה); held when flagged.
struct LastSaleCard: View {
    @Environment(\.fmt) private var fmt
    let receipt: Receipt
    let proofs: PaymentProofModel
    let open: () -> Void

    var body: some View {
        let checks = proofs.checks(receipt.id)
        let hasProof = proofs.badges[receipt.id] != nil
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Image(systemName: proofs.held(receipt.id) ? "exclamationmark.triangle.fill"
                      : receipt.queued ? "icloud.and.arrow.up" : "checkmark.circle.fill")
                    .foregroundStyle(proofs.held(receipt.id) ? BrandColor.danger
                                     : receipt.queued ? BrandColor.warning : BrandColor.success)
                Text(receipt.queued ? LocalizedStringKey("receipt.queued") : LocalizedStringKey("sale.saved"))
                    .accessibilityIdentifier(receipt.queued ? "sale.lastQueued" : "sale.lastSaved")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                Spacer(minLength: Space.s2)
                Text(fmt.money(receipt.totalAgorot)).font(.subheadline.weight(.semibold)).monospacedDigit()
                Button("sale.receipt", action: open)
                    .font(.subheadline)
            }
            if hasProof {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s2) {
                        CheckChip(state: checks.amount, ok: "proof.check.amount", fail: "proof.check.amountFail")
                        CheckChip(state: checks.duplicate, ok: "proof.check.duplicate", fail: "proof.check.duplicateFail")
                        CheckChip(state: checks.approved, ok: "proof.check.approved", fail: "proof.check.approvedFail")
                    }
                }
                if proofs.held(receipt.id) {
                    Text("proof.heldBody").font(.footnote.weight(.semibold)).foregroundStyle(BrandColor.danger)
                } else if proofs.badges[receipt.id] == .queued {
                    Text("proof.queuedBody").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .padding(Space.s3)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        .task(id: receipt.id) { await proofs.watch(receipt.id) }
        .accessibilityElement(children: .contain)
    }
}

/// One check as a chip: spinning while it runs, ✓ passed, ✕ failed, a clock for a person.
struct CheckChip: View {
    let state: CheckState
    let ok: LocalizedStringKey
    let fail: LocalizedStringKey

    var body: some View {
        HStack(spacing: Space.s1) {
            switch state {
            case .pending: ProgressView().controlSize(.mini)
            case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(BrandColor.success)
            case .fail: Image(systemName: "xmark.circle.fill").foregroundStyle(BrandColor.danger)
            case .review: Image(systemName: "clock").foregroundStyle(BrandColor.warning)
            }
            Text(state == .fail ? fail : ok)
                .foregroundStyle(BrandColor.ink)
                .lineLimit(1)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, Space.s2)
        .frame(minHeight: 28)
        .background(BrandColor.surfaceSunken, in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

/// Cash · Bit · PayBox as three buttons, each with its colour in an icon chip; the chosen one
/// in a soft tint of the accent with its ring (replaces the plain segmented control).
struct PayMethodButtons: View {
    @Environment(Theme.self) private var theme
    let methods: [PayMethod]
    @Binding var selection: PayMethod

    var body: some View {
        HStack(spacing: Space.s2) {
            ForEach(methods, id: \.self) { m in
                let on = selection == m
                Button {
                    selection = m
                } label: {
                    HStack(spacing: Space.s2) {
                        PaymentMark(method: m.rawValue, style: .icon, decorative: true)
                        Text(PayCopy.name(m))
                            .font(.subheadline.weight(on ? .semibold : .medium))
                            .foregroundStyle(BrandColor.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .padding(.horizontal, Space.s2)
                    .background {
                        RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.surfaceRaised)
                        if on { RoundedRectangle(cornerRadius: Radius.md).fill(theme.accent.opacity(0.1)) }
                    }
                    .overlay(RoundedRectangle(cornerRadius: Radius.md)
                        .strokeBorder(on ? theme.accent : BrandColor.line, lineWidth: on ? 2 : 1))
                    .contentShape(.rect(cornerRadius: Radius.md))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("sale.method"))
    }

    /// Cash green, Bit blue, PayBox plum (decorative; never the status colours).
    static func color(_ m: PayMethod) -> Color {
        switch m {
        case .cash: AccentHue.meadow.color
        case .bit: AccentHue.sky.color
        case .paybox: AccentHue.plum.color
        case .card: AccentHue.teal.color
        }
    }
}
