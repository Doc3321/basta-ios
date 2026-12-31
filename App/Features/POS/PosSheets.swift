import EponaKit
import SwiftUI

/// The cart: quantities, a discount per line with its reason (the business's list, this
/// seller's maximum percent), the punch-card phone, pay or Pay by QR.
struct CartSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: PosModel
    let pay: (PayMethod) async -> Void
    let qr: () -> Void
    /// Opened from the pay bar's discount button: go straight to the discount.
    var startDiscount = false
    @State private var discounting: DiscountTarget?
    @State private var pickingLine = false
    @State private var started = false

    /// One line: its discount sheet; several: which line first.
    private func openDiscount() {
        if model.cart.lines.count == 1, let line = model.cart.lines.first {
            discounting = DiscountTarget(id: line.id)
        } else if !model.cart.lines.isEmpty {
            pickingLine = true
        }
    }

    struct DiscountTarget: Identifiable {
        let id: String
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.cart.lines) { line in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.item.name(locale: AppLocale.current.rawValue)).font(.body.weight(.semibold))
                                let options = line.optionsLabel(locale: .current)
                                if !options.isEmpty { Text(options).font(.caption).foregroundStyle(.secondary) }
                                HStack(spacing: Space.s2) {
                                    Text(fmt.money(line.totalAgorot)).font(.subheadline).monospacedDigit()
                                    if line.discountAgorot > 0 {
                                        Text(fmt.money(line.grossAgorot)).font(.caption).strikethrough().foregroundStyle(.secondary)
                                    }
                                }
                                if line.discountAgorot > 0 {
                                    let issue = model.discountIssue(line)
                                    Label(model.reason(line.discountReason)?.label(locale: AppLocale.current.rawValue) ?? String(localized: "discount.needReason"),
                                          systemImage: issue == nil ? "percent" : "exclamationmark.triangle.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(issue == nil ? BrandColor.gallopInk : BrandColor.danger)
                                }
                            }
                            Spacer()
                            Stepper(value: Binding(
                                get: { line.quantity },
                                set: { model.cart.setQuantity(line.id, $0) }), in: 0...500) {
                                Text(String(line.quantity)).monospacedDigit()
                            }
                            .fixedSize()
                        }
                    }
                    .onDelete { offsets in
                        for i in offsets { model.cart.setQuantity(model.cart.lines[i].id, 0) }
                    }
                    // Combinations at the owner's price: never a discount, no reason asked.
                    ForEach(model.cart.combos) { line in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.combo.name(locale: AppLocale.current.rawValue)).font(.body.weight(.semibold))
                                Label("menu.comboLine", systemImage: "square.stack.3d.up")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(fmt.money(line.totalAgorot)).font(.subheadline).monospacedDigit()
                            }
                            Spacer()
                            Stepper(value: Binding(
                                get: { line.quantity },
                                set: { model.cart.setComboQuantity(line.id, $0) }), in: 0...500) {
                                Text(String(line.quantity)).monospacedDigit()
                            }
                            .fixedSize()
                        }
                    }
                    .onDelete { offsets in
                        for i in offsets { model.cart.setComboQuantity(model.cart.combos[i].id, 0) }
                    }
                } footer: {
                    if !model.cart.combos.isEmpty { Text("menu.qrNoCombos") }
                }
                Section {
                    TextField("pos.punchPhone", text: $model.cart.phone)
                        .keyboardType(.phonePad)
                        .ltrInput(.leading)
                        .textContentType(.telephoneNumber)
                } footer: {
                    Text("pos.punchPhoneHint")
                }
                // "יש לי כרטיס מתנה": checked, then taken off this sale by the server.
                Section {
                    PosGiftCardField(model: model)
                }
                Section {
                    ForEach(model.cart.lines) { line in
                        Button {
                            discounting = DiscountTarget(id: line.id)
                        } label: {
                            Label {
                                Text("pos.discountFor \(line.item.name(locale: AppLocale.current.rawValue))")
                            } icon: {
                                BrandIcon("percent")
                            }
                        }
                    }
                } header: {
                    Text("pos.discount")
                } footer: {
                    Text("discount.max \(model.maxDiscountPct)")
                }
                Section {
                    if model.cart.discountAgorot > 0 {
                        LabeledContent("pos.discountTotal") {
                            Text(fmt.signedMoney(-model.cart.discountAgorot)).monospacedDigit().foregroundStyle(BrandColor.gallopInk)
                        }
                    }
                    LabeledContent("pos.total") {
                        Text(fmt.money(model.cart.totalAgorot, always: true)).font(.title3.weight(.bold)).monospacedDigit()
                    }
                    if model.giftCard != nil {
                        LabeledContent("pos.gift.covers") {
                            Text(fmt.signedMoney(-model.giftCoveredAgorot)).monospacedDigit().foregroundStyle(BrandColor.gallopInk)
                        }
                        LabeledContent("pos.gift.due") {
                            Text(fmt.money(model.dueAgorot, always: true)).font(.title3.weight(.bold)).monospacedDigit()
                        }
                    }
                }
            }
            .siteGround()
            .navigationTitle(Text("pos.cart"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("pos.clearCart", systemImage: "trash", role: .destructive) {
                        model.cart.clear()
                        dismiss()
                    }
                    .disabled(model.cart.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) {
                GlassEffectContainer(spacing: Space.s3) {
                    VStack(spacing: Space.s3) {
                        if !model.cart.lines.isEmpty {
                            DiscountButton(amountAgorot: model.cart.discountAgorot) { openDiscount() }
                                .disabled(model.paying)
                        }
                        HStack(spacing: Space.s3) {
                            ForEach(PayMethod.offered, id: \.self) { method in
                                if method == .cash {
                                    payButton(method).buttonStyle(.brandPrimary)
                                } else {
                                    payButton(method).buttonStyle(.brandSecondary)
                                }
                            }
                        }
                        Button {
                            dismiss()
                            qr()
                        } label: {
                            Label("gateway.title", icon: "qrcode").frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.brandSecondary)
                        .disabled(!model.qrAllowed || model.paying)
                    }
                }
                .padding(Space.s4)
            }
            .sheet(item: $discounting) { target in
                DiscountSheet(model: model, lineID: target.id)
            }
            .confirmationDialog("pos.discountPick", isPresented: $pickingLine, titleVisibility: .visible) {
                ForEach(model.cart.lines) { line in
                    Button(line.item.name(locale: AppLocale.current.rawValue)) {
                        discounting = DiscountTarget(id: line.id)
                    }
                }
            }
            .task {
                guard startDiscount, !started else { return }
                started = true
                try? await Task.sleep(for: .milliseconds(350))
                openDiscount()
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func payButton(_ method: PayMethod) -> some View {
        Button {
            Task {
                dismiss()
                await pay(method)
            }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: PayCopy.symbol(method))
                Text(PayCopy.name(method)).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .disabled(model.cart.isEmpty || model.paying || !model.discountsReady)
    }
}

/// The till's discount button: icon + "הנחה", a 52pt glass button tinted in the brand's
/// highlight; with a discount applied it reads "הנחה ‑₪X" (the web's `pos-discbtn`).
struct DiscountButton: View {
    @Environment(\.fmt) private var fmt
    let amountAgorot: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s2) {
                BrandIcon("percent").font(.headline)
                if amountAgorot > 0 {
                    Text("pos.discountApplied \(fmt.signedMoney(-amountAgorot))").monospacedDigit()
                } else {
                    Text("pos.discount")
                }
            }
            .font(.headline)
            .foregroundStyle(BrandColor.gallopInk)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .brandSurface(.regular.tint(BrandColor.gallopSoft).interactive(), in: .capsule)
    }
}

/// Required and optional choices for one product (size, wrap…), each with its price change.
struct OptionsSheet: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    let item: PosCatalogItem
    let add: ([String: [String]]) -> Void
    @State private var choices: [String: [String]] = [:]

    var body: some View {
        NavigationStack {
            List {
                ForEach(item.options, id: \.key) { group in
                    Section {
                        ForEach(group.choices, id: \.key) { choice in
                            let on = choices[group.key, default: []].contains(choice.key)
                            Button {
                                toggle(group, choice.key)
                            } label: {
                                HStack {
                                    Text(choice.name(locale: AppLocale.current.rawValue)).foregroundStyle(BrandColor.ink)
                                    Spacer()
                                    if let delta = choice.deltaAgorot, delta != 0 {
                                        Text(fmt.signedMoney(delta)).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(BrandColor.lineStrong))
                                }
                            }
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    } header: {
                        HStack {
                            Text(group.name(locale: AppLocale.current.rawValue))
                            if group.required == true { Text("pos.required").foregroundStyle(BrandColor.gallopInk) }
                        }
                    }
                }
            }
            .siteGround()
            .navigationTitle(item.name(locale: AppLocale.current.rawValue))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    add(choices)
                    dismiss()
                } label: {
                    HStack {
                        Text("pos.addToCart")
                        Spacer()
                        Text(fmt.money(Cart.unitPrice(item, choices))).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .padding(.horizontal, Space.s2)
                }
                .buttonStyle(.brandPrimary)
                .disabled(!Cart.missingRequired(item, choices).isEmpty)
                .padding(Space.s4)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func toggle(_ group: ShopOptionGroupIn, _ key: String) {
        var picked = choices[group.key, default: []]
        if group.multi == true {
            if let i = picked.firstIndex(of: key) {
                picked.remove(at: i)
            } else if picked.count < (group.max ?? Int.max) {
                picked.append(key)
            }
        } else {
            picked = picked == [key] && group.required != true ? [] : [key]
        }
        choices[group.key] = picked
    }
}

/// Who's selling: pick a worker, enter the PIN on a big keypad. Five wrong PINs lock the worker
/// for 15 minutes (the API answers `pin-locked`).
struct WorkerSwitchSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: PosModel
    @State private var selected: PosWorkerOut?
    @State private var pin = ""
    @State private var wrong = 0
    /// A PIN on its way: a second tap (or the keypad's auto-submit) would spend another of the
    /// five attempts.
    @State private var checking = false

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.s6) {
                if let worker = selected {
                    Text("pos.pinFor \(worker.name)").font(.title3.weight(.semibold))
                    HStack(spacing: Space.s3) {
                        ForEach(0..<6, id: \.self) { i in
                            Circle()
                                .fill(i < pin.count ? AnyShapeStyle(.tint) : AnyShapeStyle(BrandColor.line))
                                .frame(width: 14, height: 14)
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityLabel(Text("pos.pinDigits \(pin.count)"))
                    if let problem = model.problem { ProblemBanner(error: problem) }
                    PinPad(pin: $pin) { submit(worker) }
                } else {
                    if let problem = model.problem, model.workers.isEmpty {
                        ProblemBanner(error: problem).padding(.horizontal, Space.s4)
                    }
                    List(model.workers) { worker in
                        Button {
                            selected = worker
                            pin = ""
                        } label: {
                            Label(worker.name, systemImage: "person.crop.circle")
                                .font(.title3)
                                .frame(minHeight: 48)
                        }
                    }
                    .siteGround()
                    .listStyle(.insetGrouped)
                    if model.worker != nil {
                        Button("pos.endWorker", role: .destructive) {
                            Task {
                                await model.endWorker()
                                dismiss()
                            }
                        }
                    }
                }
            }
            .padding(.vertical, Space.s4)
            .navigationTitle(Text("pos.whoSells"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
                if selected != nil {
                    ToolbarItem(placement: .navigation) {
                        Button("action.back", systemImage: "chevron.backward") { selected = nil }
                    }
                }
            }
            .sensoryFeedback(.error, trigger: wrong)
        }
    }

    private func submit(_ worker: PosWorkerOut) {
        guard (4...6).contains(pin.count), !checking else { return }
        checking = true
        Task {
            if await model.switchWorker(worker.id, pin: pin) {
                dismiss()
            } else {
                wrong += 1
                pin = ""
            }
            checking = false
        }
    }
}

/// A numeric keypad with large Liquid Glass keys, always laid out left-to-right.
struct PinPad: View {
    @Binding var pin: String
    var maxDigits = 6
    let submit: () -> Void

    var body: some View {
        GlassEffectContainer(spacing: Space.s3) {
            Grid(horizontalSpacing: Space.s4, verticalSpacing: Space.s3) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]], id: \.self) { row in
                    GridRow { ForEach(row, id: \.self) { key($0) } }
                }
                GridRow {
                    Button { if !pin.isEmpty { pin.removeLast() } } label: {
                        Image(systemName: "delete.left").font(.title2).frame(width: 76, height: 76)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("pos.pinDelete"))
                    key("0")
                    Button(action: submit) {
                        BrandIcon("checkmark").font(.title2.weight(.bold)).frame(width: 76, height: 76)
                    }
                    .buttonStyle(.plain)
                    .brandSurface(.regular.tint(BrandColor.meadow).interactive(), in: .circle)
                    .foregroundStyle(BrandColor.onMeadow)
                    .disabled(pin.count < 4)
                    .accessibilityLabel(Text("action.confirm"))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func key(_ digit: String) -> some View {
        Button {
            if pin.count < maxDigits { pin.append(digit) }
        } label: {
            Text(digit)
                .font(.display(30, relativeTo: .largeTitle))
                .frame(width: 76, height: 76)
        }
        .buttonStyle(.plain)
        .brandSurface(.regular.interactive(), in: .circle)
        .sensoryFeedback(.selection, trigger: pin)
    }
}

/// Clock in with the opening float, or clock out with the counted cash; the server computes the
/// expected cash and the difference.
struct ShiftSheet: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    let model: PosModel
    @State private var amount = ""
    @State private var result: PosShiftOut?
    @State private var busy = false
    /// An older error of the till is not this sheet's.
    @State private var submitted = false

    var body: some View {
        NavigationStack {
            Form {
                if let r = result {
                    Section("shift.closed") {
                        LabeledContent("shift.expected") { Text(fmt.money(r.expectedCashAgorot, always: true)) }
                        LabeledContent("shift.counted") { Text(fmt.money(r.countedCashAgorot ?? 0, always: true)) }
                        LabeledContent("shift.difference") {
                            Text(fmt.signedMoney(r.differenceAgorot ?? 0))
                                .foregroundStyle((r.differenceAgorot ?? 0) == 0 ? BrandColor.success : BrandColor.danger)
                                .bold()
                        }
                        LabeledContent("shift.sales") { Text(String(r.sales)) }
                    }
                } else if model.shiftOpen {
                    if let s = model.shift {
                        Section("shift.current") {
                            LabeledContent("shift.openedAt") { Text(fmt.clock(s.openedAt)) }
                            LabeledContent("shift.float") { Text(fmt.money(s.openingFloatAgorot)) }
                            LabeledContent("shift.cashSales") { Text(fmt.money(s.cashAgorot)) }
                            LabeledContent("shift.expected") { Text(fmt.money(s.expectedCashAgorot, always: true)) }
                        }
                    } else {
                        Section { Label("shift.waitingSync", icon: "icloud.and.arrow.up") }
                    }
                    Section {
                        TextField("shift.countedCash", text: $amount)
                            .keyboardType(.decimalPad)
                            .ltrInput(.leading)
                    } footer: {
                        Text("shift.countHint")
                    }
                } else {
                    Section {
                        TextField("shift.openingFloat", text: $amount)
                            .keyboardType(.decimalPad)
                            .ltrInput(.leading)
                    } footer: {
                        Text("shift.floatHint")
                    }
                }
                if submitted, result == nil, let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
            }
            .siteGround()
            .navigationTitle(model.shiftOpen || result != nil ? Text("pos.clockOut") : Text("pos.clockIn"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
                if result == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("action.confirm", systemImage: "checkmark") { submit() }
                            .disabled(Money.parse(amount) == nil && model.shiftOpen || busy)
                    }
                }
            }
            .sensoryFeedback(.success, trigger: result)
        }
        .presentationDetents([.medium, .large])
    }

    private func submit() {
        busy = true
        submitted = true
        Task {
            if model.shiftOpen {
                if let closed = await model.clockOut(countedAgorot: Money.parse(amount) ?? 0) {
                    result = closed
                } else if model.problem == nil {
                    dismiss()
                }
            } else {
                await model.clockIn(floatAgorot: Money.parse(amount) ?? 0)
                if model.problem == nil { dismiss() }
            }
            busy = false
        }
    }
}

/// Scan a product's barcode (EAN/UPC), QR label or SKU code into the cart (VisionKit).
struct ScanSheet: View {
    @Environment(AppModel.self) private var app
    let model: PosModel
    let done: () -> Void
    @State private var notFound = false
    @State private var picking: PosCatalogItem?

    var body: some View {
        NavigationStack {
            CodeScanner { code in
                guard let item = model.item(forCode: code) else {
                    notFound = true
                    return false
                }
                notFound = false
                if item.options.isEmpty {
                    model.add(item)
                    done()
                } else {
                    // The scan found the product; its options are picked on its sheet.
                    picking = item
                }
                return true
            }
            .ignoresSafeArea()
            .overlay(alignment: .bottom) {
                GlassChip(text: notFound ? Text("scan.notFound") : Text("scan.hint"), symbol: "barcode.viewfinder")
                    .padding(Space.s6)
            }
            .sheet(item: $picking) { item in
                OptionsSheet(item: item) { choices in
                    model.add(item, choices: choices)
                    done()
                }
            }
            .navigationTitle(Text("pos.scan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark", action: done)
                }
            }
        }
    }
}

/// The receipt after a sale: share it (WhatsApp, Messages) as text.
struct ReceiptSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    let receipt: Receipt
    let proofs: PaymentProofModel

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.s4) {
                Image(systemName: proofs.held(receipt.id) ? "exclamationmark.triangle.fill"
                      : receipt.queued ? "icloud.and.arrow.up" : "checkmark.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(proofs.held(receipt.id) ? BrandColor.danger
                                     : receipt.queued ? BrandColor.warning : BrandColor.success)
                    .symbolEffect(.bounce, value: receipt.id)
                Text(fmt.money(receipt.totalAgorot, always: true))
                    .font(.display(40, relativeTo: .largeTitle))
                    .monospacedDigit()
                (receipt.queued ? Text("receipt.queued") : Text("receipt.recorded \(String(localized: PayCopy.name(receipt.method)))"))
                    .foregroundStyle(.secondary)
                if receipt.rewardsEarned > 0 {
                    Label("receipt.reward", icon: "star.fill").foregroundStyle(BrandColor.gallopInk)
                }
                Card {
                    ForEach(receipt.lines, id: \.self) { line in
                        HStack {
                            Text(Bidi.ltr("\(line.quantity)×")).monospacedDigit()
                            Text(line.name)
                            Spacer()
                            Text(fmt.money(line.totalAgorot, always: true)).monospacedDigit()
                        }
                        .font(.subheadline)
                    }
                }
                if proofs.badges[receipt.id] != nil {
                    ProofResultView(saleUUID: receipt.id, proofs: proofs)
                        .task(id: receipt.id) { await proofs.watch(receipt.id) }
                }
                Spacer()
                HStack(spacing: Space.s3) {
                    ShareLink(item: text) {
                        Label("receipt.share", icon: "text.bubble").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    if let image = renderedImage() {
                        ShareLink(item: image, preview: SharePreview(Text("receipt.title"), image: image)) {
                            Label("receipt.shareImage", icon: "photo").frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                }
                .buttonStyle(.brandSecondary)
                Button { dismiss() } label: {
                    Text("receipt.next").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.brandPrimary)
            }
            .padding(Space.s6)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.large])
    }

    /// The receipt as an image (saved to Photos from the share sheet: add-only access).
    private func renderedImage() -> Image? {
        let renderer = ImageRenderer(content:
            Text(Bidi.strip(text))
                .font(.sansBold(16))
                .foregroundStyle(.black)
                .padding(24)
                .frame(width: 360, alignment: .leading)
                .background(.white)
                .environment(\.layoutDirection, AppLocale.current.isRTL ? .rightToLeft : .leftToRight))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }

    private var text: String {
        ReceiptText.render(
            receipt,
            labels: ReceiptLabels(
                business: app.theme.businessName.isEmpty ? (app.session.business?.name ?? "") : app.theme.businessName,
                total: String(localized: "receipt.total"),
                method: String(localized: "receipt.method"),
                methodName: String(localized: PayCopy.name(receipt.method)),
                seller: String(localized: "receipt.seller"),
                thanks: String(localized: "receipt.thanks")),
            locale: .current)
    }
}

/// My sales today, as a sheet from the till.
struct TillSalesSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: PosModel

    var body: some View {
        NavigationStack {
            MySalesList(model: model)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.close", systemImage: "xmark") { dismiss() }
                    }
                }
        }
    }
}

/// My sales today: the stand's totals from the API and this device's receipts.
struct MySalesList: View {
    @Environment(\.fmt) private var fmt
    let model: PosModel

    var body: some View {
            List {
                if let s = model.summary {
                    Section("sales.stand") {
                        LabeledContent("sales.total") { Text(fmt.money(s.totalAgorot)).bold() }
                        LabeledContent("sales.count") { Text(String(s.sales)) }
                        ForEach(s.byMethod, id: \.key) { m in
                            LabeledContent {
                                Text(fmt.money(m.revenueAgorot))
                            } label: {
                                Text(PayMethod(rawValue: m.key).map { PayCopy.name($0) } ?? LocalizedStringResource(stringLiteral: "pay.other"))
                            }
                        }
                        if s.voids > 0 { LabeledContent("sales.voids") { Text(String(s.voids)) } }
                    }
                    if !s.byProduct.isEmpty {
                        Section("sales.products") {
                            ForEach(s.byProduct, id: \.name) { p in
                                LabeledContent {
                                    Text(fmt.money(p.revenueAgorot))
                                } label: {
                                    Text(verbatim: "\(p.name) · \(Bidi.ltr("\(p.quantity)×"))")
                                }
                            }
                        }
                    }
                }
                Section("sales.thisDevice") {
                    if model.todayReceipts.isEmpty {
                        Text("sales.none").foregroundStyle(.secondary)
                    }
                    ForEach(model.todayReceipts) { r in
                        HStack {
                            Image(systemName: PayCopy.symbol(r.method)).foregroundStyle(.secondary)
                            Text(fmt.clock(r.soldAt)).monospacedDigit()
                            if r.queued { BrandIcon("icloud.and.arrow.up").foregroundStyle(BrandColor.warning) }
                            Spacer()
                            Text(fmt.money(r.totalAgorot)).monospacedDigit()
                        }
                    }
                }
            }
            .siteGround()
            .navigationTitle(Text("pos.mySales"))
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await model.loadSummary() }
            .task { await model.loadSummary() }
    }
}
