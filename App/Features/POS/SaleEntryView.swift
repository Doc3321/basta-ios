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
    /// A stand employee's till: their top bar and goal; the stand and the seller are theirs.
    var station: BusinessScope? = nil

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
    /// From the tap until the sale is recorded, its location reading included.
    @State private var saving = false
    @State private var moreOptions = false

    enum Sheet: Identifiable {
        case worker, shift, scan, sales, fullTill, voice, photo
        case receipt(Receipt)
        case options(PosCatalogItem)
        case handover(HandoverModel)
        var id: String {
            switch self {
            case .worker: "worker"
            case .shift: "shift"
            case .scan: "scan"
            case .voice: "voice"
            case .photo: "photo"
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

    /// The owner's menu, section by section, with what the search leaves of it.
    private var sections: [PosTileSection] {
        let all = model.tileSections.filter { !$0.tiles.isEmpty }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        let exact = model.item(forCode: q)?.productId
        return all.compactMap { section in
            let hits = section.tiles.filter { tile in
                switch tile {
                case .product(let item):
                    if let exact { return item.productId == exact }
                    return item.name(locale: locale).lowercased().contains(q) || item.nameHe.lowercased().contains(q)
                case .combo(let combo):
                    return exact == nil
                        && (combo.name(locale: locale).lowercased().contains(q) || combo.nameHe.lowercased().contains(q))
                }
            }
            return hits.isEmpty ? nil : PosTileSection(id: section.id, kind: section.kind, name: section.name,
                                                       color: section.color, tiles: hits)
        }
    }

    // MARK: body

    var body: some View {
        NavigationStack {
            ScrollViewReader { page in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s3) {
                    if station == nil {
                        Text("till.title").font(.display(20, relativeTo: .title3)).foregroundStyle(BrandColor.ink)
                            .accessibilityAddTraits(.isHeader)
                    }
                    bar
                    banners
                    if let last { LastSaleCard(receipt: last, proofs: proofs) { sheet = .receipt(last) } }
                    picker
                    // An empty cart says nothing the tiles don't: the rest comes with the first product.
                    if !model.cart.isEmpty {
                    summary
                    // A method whose camera was cancelled: the photo step stays for a retake,
                    // the library or the location (the bar below records once it's there).
                    if needsPhoto && !model.cart.isEmpty { proofArea }
                    // "עוד אפשרויות": the discount on the whole sale (the web's "more options").
                    DisclosureGroup(isExpanded: $moreOptions) {
                        discount.padding(.top, Space.s2)
                        PosGiftCardField(model: model).padding(.top, Space.s2)
                    } label: {
                        Text("till.moreOptions")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BrandColor.ink)
                            .frame(minHeight: 44)
                    }
                    .id("options")
                    }
                }
                .padding(Space.s4)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Backdrop())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !model.cart.isEmpty {
                    saveBar {
                        moreOptions = true
                        withAnimation(Motion.snappy(reduceMotion)) { page.scrollTo("options", anchor: .top) }
                    }
                }
            }
            }
            .navigationTitle(Text("till.title"))
            .navigationBarTitleDisplayMode(.inline)
            .topBar(station: station) { await model.load() }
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
                case .voice:
                    VoiceSaleSheet(pos: model, api: app.api) { needsOptions in
                        addedTick += 1
                        // Products with options open their picker, like a tap.
                        if let first = needsOptions.first { later { self.sheet = .options(first) } }
                    }
                case .photo:
                    PhotoSaleSheet(pos: model, api: app.api) { item in later { plus(item) } }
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

    /// After the sheet on the screen has gone.
    private func later(_ act: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            act()
        }
    }

    // MARK: the bar

    /// `.pos-bar`: the shift, the stand, who sells, the handover and the day's summary, in one
    /// line that scrolls sideways.
    private var bar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s2) {
                if model.shiftOpen {
                    barButton("clock", { sheet = .shift }) {
                        if let shift = model.shift {
                            Text("till.onShift \(fmt.clock(shift.openedAt))")
                        } else {
                            Text("till.onShiftWaiting")
                        }
                    }
                } else {
                    Button { sheet = .shift } label: { Label("till.clockIn", icon: "clock").lineLimit(1) }
                        .buttonStyle(BrandButtonStyle(kind: .energy))
                }
                if station == nil {
                if model.branches.count > 1 { stands }
                barButton("person", { sheet = .worker }) {
                    if let name = model.worker?.worker.name { Text(verbatim: name) } else { Text("till.whoSells") }
                }
                .accessibilityHint(Text("pos.switchWorkerHint"))
                }
                barButton("arrow.left.arrow.right", {
                    let pos = model
                    sheet = .handover(HandoverModel(api: app.api, queue: app.queue, mode: .till, branch: pos.branchID,
                                                    token: { pos.activeWorkerToken }))
                }) { Text("till.handover") }
                if station == nil { barButton("list.bullet.rectangle", { sheet = .sales }) { Text("till.summary") } }
                barButton("cart", { sheet = .fullTill }) { Text("sale.fullTill") }
            }
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
    }

    private func barButton<Words: View>(_ icon: String, _ act: @escaping () -> Void, @ViewBuilder _ words: () -> Words) -> some View {
        Button(action: act) {
            HStack(spacing: Space.s2) {
                BrandIcon(icon).font(.sans(18))
                words().lineLimit(1)
            }
            .font(.sansSemibold(14, relativeTo: .footnote))
            .foregroundStyle(BrandColor.ink)
            .padding(.horizontal, Space.s3)
            .frame(minHeight: 48)
            .background(BrandColor.surfaceRaised, in: .capsule)
            .overlay(Capsule().strokeBorder(BrandColor.line, lineWidth: 1))
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    /// The stand as the site's select: a field with its name and an arrow.
    private var stands: some View {
        Menu {
            Picker("till.branch", selection: Binding(
                get: { model.branchID },
                set: { id in if let id { Task { await model.selectBranch(id) } } })) {
                ForEach(model.branches) { b in Text(b.name).tag(UUID?.some(b.id)) }
            }
        } label: {
            HStack(spacing: Space.s2) {
                Text(verbatim: model.branches.first { $0.id == model.branchID }?.name ?? "—")
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: 128, alignment: .leading)
                BrandIcon("chevron.down").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
            }
            .font(.sans(16))
            .foregroundStyle(BrandColor.ink)
            .padding(.horizontal, Space.s4)
            .frame(minHeight: 48)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
            .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.lineStrong, lineWidth: 1))
        }
        .accessibilityLabel(Text("till.branch"))
        .accessibilityValue(Text(verbatim: model.branches.first { $0.id == model.branchID }?.name ?? ""))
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
            HStack(spacing: Space.s1) {
                HStack(spacing: Space.s2) {
                    BrandIcon("magnifyingglass").foregroundStyle(BrandColor.inkMuted)
                    TextField("till.search", text: $query)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { BrandIcon("xmark.circle") }
                            .foregroundStyle(BrandColor.inkMuted)
                            .accessibilityLabel(Text("action.clear"))
                    }
                }
                .padding(.horizontal, Space.s3)
                .frame(minHeight: 48)
                .background(BrandColor.surfaceRaised, in: .capsule)
                .overlay(Capsule().strokeBorder(BrandColor.lineStrong, lineWidth: 1))
                tool("barcode.viewfinder", "till.scan") { sheet = .scan }
                tool("mic", "voiceSale.button") { sheet = .voice }
                tool("camera", "photoSale.button") { sheet = .photo }
            }
            if model.noStock {
                // A stand employee with nothing to sell: say so (never a blank area).
                EmptyState(title: "pos.noStock.title", message: "pos.noStock.body", symbol: "shippingbox")
                    .frame(minHeight: 220)
            } else if model.catalog == nil {
                LazyVGrid(columns: columns, spacing: Space.s2) {
                    ForEach(0..<6, id: \.self) { _ in SaleTileSkeleton() }
                }
            } else if sections.isEmpty {
                VStack(spacing: Space.s2) {
                    BrandIcon("camera.macro").font(.sans(24)).foregroundStyle(BrandColor.inkMuted)
                    Text(query.isEmpty ? LocalizedStringKey("till.noItems") : LocalizedStringKey("till.noMatch"))
                        .font(.sansBold(16)).foregroundStyle(BrandColor.ink)
                        .multilineTextAlignment(.center)
                    if !query.isEmpty {
                        Button("sale.clearSearch") { query = "" }.buttonStyle(.brandSecondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.s6)
            } else {
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: Space.s2) {
                        if !section.name.isEmpty {
                            HStack(spacing: Space.s2) {
                                if let color = MenuColor(token: section.color) {
                                    Circle().fill(color.color).frame(width: 10, height: 10)
                                }
                                Text(verbatim: section.name).font(.display(16, relativeTo: .headline))
                                    .foregroundStyle(BrandColor.inkMuted)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isHeader)
                        }
                        LazyVGrid(columns: columns, alignment: .leading, spacing: Space.s2) {
                            ForEach(section.tiles) { tile in cell(tile) }
                        }
                    }
                    .padding(.bottom, Space.s2)
                }
                // A photo whose signed link expired: fresh links (at most twice a minute).
                .environment(\.signedPhotoFailed, { [model] in Task { await model.photoFailed() } })
            }
        }
    }

    private func tool(_ icon: String, _ label: LocalizedStringKey, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { BrandIcon(icon).font(.sans(18)) }
            .buttonStyle(.brandRound)
            .accessibilityLabel(Text(label))
    }

    @ViewBuilder
    private func cell(_ tile: PosTile) -> some View {
        switch tile {
        case .product(let item):
            SaleTile(tile: tile, quantity: model.cart.quantity(of: item.productId)) {
                plus(item)
            } minus: {
                withAnimation(Motion.snappy(reduceMotion)) { model.cart.removeOne(of: item.productId) }
            }
        case .combo(let combo):
            let n = model.cart.combos.first { $0.combo.comboId == combo.comboId }?.quantity ?? 0
            SaleTile(tile: tile, quantity: n) {
                withAnimation(Motion.snappy(reduceMotion)) { model.addCombo(combo) }
                addedTick += 1
            } minus: {
                withAnimation(Motion.snappy(reduceMotion)) { model.cart.setComboQuantity(combo.comboId, n - 1) }
            }
        }
    }

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: 104), spacing: Space.s2, alignment: .top)] }

    private func plus(_ item: PosCatalogItem) {
        if item.options.isEmpty {
            withAnimation(Motion.snappy(reduceMotion)) { model.add(item) }
            addedTick += 1
        } else {
            sheet = .options(item)
        }
    }

    // MARK: total

    private var summary: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("till.toPay").font(.subheadline.weight(.medium)).foregroundStyle(BrandColor.ink)
                Text(fmt.money(preview.totalAgorot, always: true))
                    .font(.sansBold(26, relativeTo: .title).weight(.bold))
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
                        Label("sale.proofReady", icon: "checkmark.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BrandColor.ink)
                        Text("sale.proofReadyHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                    Spacer(minLength: Space.s2)
                    Button("proof.retake") { takePhoto() }
                        .buttonStyle(.brandSecondary)
                        .controlSize(.small)
                }
                .padding(Space.s3)
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
            } else {
                Button { takePhoto() } label: {
                    VStack(spacing: Space.s1) {
                        BrandIcon("camera").font(.title3).foregroundStyle(theme.accent)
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
                        .ltrInput(.center)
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
                        BrandIcon("chevron.up.chevron.down").font(.caption).foregroundStyle(BrandColor.inkMuted)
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

    /// The rush path, like the web's pay bar: the total and one big button per method. A tap
    /// records the sale; a method that needs a receipt photo (Bit/PayBox, large cash) opens the
    /// camera from that tap and records the sale as soon as the photo is taken.
    private func saveBar(options: @escaping () -> Void) -> some View {
        VStack(spacing: Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                Text("sale.items \(preview.count)").font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                Text(fmt.money(preview.totalAgorot)).font(.sansBold(22, relativeTo: .title2)).monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
                if preview.discountAgorot > 0 {
                    Text("sale.discountApplied \(fmt.money(preview.discountAgorot))")
                        .font(.sansBold(14, relativeTo: .footnote)).monospacedDigit()
                        .foregroundStyle(BrandColor.gallopInk)
                }
                Spacer(minLength: 0)
                if model.paying || saving { ProgressView() }
            }
            HStack(spacing: Space.s3) {
                if !model.cart.lines.isEmpty {
                    Button(action: options) {
                        Label("till.discount", icon: "percent")
                            .font(.sansBold(18, relativeTo: .headline))
                            .foregroundStyle(BrandColor.gallopInk)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(BrandColor.gallopSoft, in: .rect(cornerRadius: Radius.lg))
                            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.gallop, lineWidth: 2))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                Button(action: options) {
                    Text("till.moreOptions").font(.sansSemibold(14, relativeTo: .footnote))
                        .foregroundStyle(BrandColor.meadowStrong)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: Space.s2) {
                ForEach(Self.methods, id: \.self) { m in
                    let photoNeeded = proofs.needsPhoto(m, totalAgorot: preview.totalAgorot)
                    Button { fastPay(m) } label: {
                        VStack(spacing: Space.s1) {
                            PaymentMark(method: m.rawValue, style: .icon, decorative: true)
                            Text(PayCopy.name(m)).font(.sansBold(17, relativeTo: .headline))
                                .foregroundStyle(BrandColor.ink)
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.lineStrong, lineWidth: 2))
                        .overlay(alignment: .topTrailing) {
                            if photoNeeded {
                                BrandIcon("camera").font(.sans(15)).foregroundStyle(BrandColor.inkMuted).padding(7)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sale.pay.\(m.rawValue)")
                    .accessibilityHint(photoNeeded ? Text("sale.needPhoto") : Text(verbatim: ""))
                }
            }
            .disabled(model.paying || saving || discountIssue != nil)
            .opacity(discountIssue != nil ? 0.5 : 1)
        }
        .padding(Space.s3)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("sale.method"))
    }

    private func fastPay(_ m: PayMethod) {
        guard !model.cart.isEmpty, !model.paying, !saving, discountIssue == nil else { return }
        if method != m { photo = nil }
        method = m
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
        // One sale at a time, also while its location is read.
        guard !saving else { return }
        saving = true
        defer { saving = false }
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
            percent = ""
            reason = nil
            note = ""
            appliedPercent = false
            withLocation = false
        }
    }
}

/// `.mn-cell`: a product or a combination to sell: the photo on its category's colour, the name on
/// two lines, the owner's label, the price, what is left, and − / quantity / +; the green edge and
/// ring once chosen; sold out shown but not sellable.
struct SaleTile: View {
    @Environment(\.fmt) private var fmt
    let tile: PosTile
    let quantity: Int
    let plus: () -> Void
    let minus: () -> Void

    private var locale: String { AppLocale.current.rawValue }

    private var name: String {
        switch tile {
        case .product(let i): i.name(locale: locale)
        case .combo(let c): c.name(locale: locale)
        }
    }

    private var label: String? {
        let (he, en) = switch tile {
        case .product(let i): (i.tileLabelHe, i.tileLabelEn)
        case .combo(let c): (c.tileLabelHe, c.tileLabelEn)
        }
        let words = locale == "en" ? (en ?? he) : he
        return words?.isEmpty == false ? words : nil
    }

    private var remaining: Int? {
        switch tile {
        case .product(let i): i.remaining
        case .combo(let c): c.remaining
        }
    }

    private var soldOut: Bool {
        switch tile {
        case .product(let i): i.isSoldOut
        case .combo(let c): (c.remaining ?? 1) <= 0
        }
    }

    var body: some View {
        let on = quantity > 0
        VStack(spacing: 0) {
            Button(action: plus) { face }
                .buttonStyle(.plain)
                .disabled(soldOut)
            Spacer(minLength: 0)
            HStack(spacing: Space.s1) {
                Button(action: minus) { step("minus", ink: BrandColor.ink, edge: BrandColor.lineStrong, fill: BrandColor.surfaceRaised) }
                    .disabled(quantity == 0)
                    .opacity(quantity == 0 ? 0.4 : 1)
                    .accessibilityLabel(Text("sale.less \(name)"))
                Text(verbatim: String(quantity))
                    .font(.sansBold(16)).monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .contentTransition(.numericText())
                Button(action: plus) {
                    step("plus", ink: on ? BrandColor.onMeadow : BrandColor.meadowStrong, edge: BrandColor.meadow,
                         fill: on ? BrandColor.meadow : BrandColor.surfaceRaised)
                }
                .disabled(soldOut)
                .accessibilityIdentifier("sale.tile.add")
                .accessibilityLabel(Text("sale.more \(name)"))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 2)
            .padding(.bottom, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(on ? BrandColor.meadow : BrandColor.line, lineWidth: 2))
        .overlay {
            // The ring around a chosen tile, a hair off its edge.
            if on {
                RoundedRectangle(cornerRadius: Radius.lg + 4)
                    .strokeBorder(BrandColor.meadow.opacity(0.45), lineWidth: 2).padding(-4)
                    .accessibilityHidden(true)
            }
        }
        .opacity(soldOut ? 0.55 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityValue(Text(verbatim: String(quantity)))
    }

    /// A 36-point circle in a 44-point target.
    private func step(_ icon: String, ink: Color, edge: Color, fill: Color) -> some View {
        BrandIcon(icon).font(.sans(16)).foregroundStyle(ink)
            .frame(width: 36, height: 36)
            .background(fill, in: .circle)
            .overlay(Circle().strokeBorder(edge, lineWidth: 1))
            .frame(width: 44, height: 44)
            .contentShape(.rect)
    }

    private var face: some View {
        VStack(spacing: 2) {
            switch tile {
            case .product(let item):
                SalePhoto(name: name, path: item.photoUrl,
                          hue: (item.categoryId ?? item.sectionId).map { AccentHash.hue(for: $0) } ?? .meadow)
                    .padding(.bottom, Space.s1)
            case .combo(let combo):
                HStack(spacing: Space.s1) {
                    BrandIcon("square.stack.3d.up").font(.sans(12))
                    Text("till.combo")
                }
                .font(.sansSemibold(13, relativeTo: .caption))
                .foregroundStyle(BrandColor.ink)
                .padding(.horizontal, Space.s2).padding(.vertical, 1)
                .background((MenuColor(token: combo.color) ?? .hay).color.opacity(0.26), in: .capsule)
                .padding(.vertical, Space.s1)
            }
            Text(verbatim: name).font(.sansBold(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.ink)
                .lineLimit(2, reservesSpace: true)
            if let label {
                Text(verbatim: label).font(.sans(13, relativeTo: .caption)).foregroundStyle(BrandColor.inkMuted).lineLimit(3)
            }
            HStack(spacing: Space.s2) {
                Text(fmt.money(tile.priceAgorot)).font(.sansSemibold(14, relativeTo: .footnote))
                if case .combo(let combo) = tile, combo.listTotalAgorot > combo.priceAgorot {
                    Text(fmt.money(combo.listTotalAgorot)).font(.sans(13, relativeTo: .caption)).strikethrough()
                }
            }
            .monospacedDigit()
            .foregroundStyle(BrandColor.inkMuted)
            if soldOut {
                Text("menu.soldOut").font(.sans(13, relativeTo: .caption)).foregroundStyle(BrandColor.inkMuted)
            } else if let remaining {
                Text("till.left \(String(remaining))").font(.sans(13, relativeTo: .caption)).monospacedDigit()
                    .foregroundStyle(BrandColor.inkMuted)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Space.s2)
        .padding(.top, Space.s2)
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }
}

/// `.mn-tile__photo`: the photo four by three on its category's tint, the first letter behind it.
struct SalePhoto: View {
    let name: String
    let path: String?
    let hue: AccentHue

    var body: some View {
        RoundedRectangle(cornerRadius: Radius.md)
            .fill(hue.soft)
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay {
                GeometryReader { box in
                    let size = CGSize(width: max(box.size.width - 12, 1), height: max(box.size.height - 12, 1))
                    ZStack {
                        Text(verbatim: String(name.trimmingCharacters(in: .whitespaces).prefix(1)))
                            .font(.display(28, relativeTo: .title)).foregroundStyle(hue.color)
                        if let path {
                            SignedThumb(path: path, size: max(size.width, size.height), circle: false)
                                .frame(width: size.width, height: size.height)
                                .clipShape(.rect(cornerRadius: Radius.sm))
                        }
                    }
                    .frame(width: box.size.width, height: box.size.height)
                }
            }
            .accessibilityHidden(true)
    }
}

struct SaleTileSkeleton: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceSunken).frame(height: 176)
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
            case .ok: BrandIcon("checkmark.circle.fill").foregroundStyle(BrandColor.success)
            case .fail: BrandIcon("xmark.circle.fill").foregroundStyle(BrandColor.danger)
            case .review: BrandIcon("clock").foregroundStyle(BrandColor.warning)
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
        case .paybox: AccentHue.lilac.color
        case .card: BrandColor.inkMuted
        }
    }
}
