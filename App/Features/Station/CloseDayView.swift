import EponaKit
import SwiftUI

/// Close my day (סגירת קופה): what's left, pre-filled with what the ledger expects; money per
/// method; the till and Z-report photos; expenses with receipts; then the server's result with
/// the gaps ("3 missing"). The preview mirrors the API's math; the API decides and locks the day.
struct CloseDayView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Bindable var model: CloseDayModel
    let finished: () -> Void
    @State private var camera: Camera?
    @State private var cash: [CloseMethod: String] = [:]
    @State private var addingExpense = false

    enum Camera: Identifiable {
        case till, zReport, receipt(String)
        var id: String {
            switch self {
            case .till: "till"
            case .zReport: "z"
            case .receipt(let id): "r-\(id)"
            }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch model.phase {
                case .done(let close):
                    CloseResultView(close: close, queued: false) { finish() }
                case .queued:
                    CloseResultView(close: nil, queued: true, previewMissing: model.missingUnits, previewGaps: model.gaps) { finish() }
                case .editing, .submitting:
                    form
                }
            }
            .navigationTitle(Text("close.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .interactiveDismissDisabled(model.phase == .submitting)
    }

    private func finish() {
        finished()
        dismiss()
    }

    // MARK: the form

    private var form: some View {
        Form {
            Section {
                ForEach($model.lines) { $line in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.name).font(.body.weight(.semibold))
                            Text("close.expected \(line.expected)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                        Spacer()
                        if line.missing > 0 {
                            Text("close.missingShort \(line.missing)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(BrandColor.danger)
                        }
                        Stepper(value: $line.counted, in: 0...9999) {
                            Text(String(line.counted)).font(.title3.weight(.semibold)).monospacedDigit()
                        }
                        .fixedSize()
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("close.leftHeader")
            } footer: {
                if model.missingUnits > 0 {
                    Text("close.missingTotal \(model.missingUnits)").foregroundStyle(BrandColor.danger)
                } else {
                    Text("close.leftHint")
                }
            }

            Section {
                ForEach(CloseMethod.allCases, id: \.self) { m in
                    HStack {
                        Label { Text(CloseCopy.name(m)) } icon: { Image(systemName: CloseCopy.symbol(m)) }
                        Spacer()
                        TextField("close.amount", text: Binding(
                            get: { cash[m] ?? "" },
                            set: { cash[m] = $0; model.reported[m] = Money.parse($0) ?? 0 }))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 120)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                    let gap = model.gaps[m] ?? 0
                    if (cash[m] ?? "").isEmpty == false || gap != 0 {
                        HStack {
                            Text("close.expectedAmount \(fmt.money(model.expected[m] ?? 0, always: true))")
                            Spacer()
                            GapText(agorot: gap)
                        }
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                    }
                }
            } header: {
                Text("close.moneyHeader")
            } footer: {
                Text("close.moneyHint \(fmt.money(model.station.openingFloatAgorot, always: true))")
            }

            // "צלם את הקופה" (optional): the count fills the cash field only from its button.
            CashCountSection(model: model) { total in
                cash[.cash] = CashCountRules.shekelsText(total)
            }

            Section("close.photosHeader") {
                PhotoSlotView(title: "close.tillPhoto", symbol: "banknote", jpeg: model.till.jpeg, uploading: model.till.isUploading,
                              done: model.till.fileID != nil, failed: isFailed(model.till)) {
                    camera = .till
                } retry: { Task { await model.retry(.till) } }
                PhotoSlotView(title: "close.zPhoto", symbol: "doc.text", jpeg: model.zReport.jpeg, uploading: model.zReport.isUploading,
                              done: model.zReport.fileID != nil, failed: isFailed(model.zReport)) {
                    camera = .zReport
                } retry: { Task { await model.retry(.zReport) } }
            }

            Section {
                ForEach(model.station.expenses) { e in
                    LabeledContent {
                        Text(fmt.money(e.amountAgorot, always: true)).monospacedDigit()
                    } label: {
                        Label(e.category, systemImage: e.hasPhoto ? "doc.richtext" : "doc")
                    }
                }
                ForEach(model.expenses) { e in
                    HStack {
                        Text(e.category)
                        Spacer()
                        Text(fmt.money(e.amountAgorot, always: true)).monospacedDigit()
                        Button {
                            camera = .receipt(e.id)
                        } label: {
                            Image(systemName: receiptSymbol(e.receipt))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("close.receiptPhoto"))
                    }
                }
                .onDelete { model.expenses.remove(atOffsets: $0) }
                Button("close.addExpense", systemImage: "plus.circle") { addingExpense = true }
            } header: {
                Text("close.expensesHeader")
            } footer: {
                Text("close.expensesHint")
            }

            Section {
                TextField("close.note", text: $model.note, axis: .vertical)
            }

            if let problem = model.problem {
                Section { ProblemBanner(error: problem) }
            }

            Section {
                Button {
                    Task { await model.submit() }
                } label: {
                    HStack {
                        if model.phase == .submitting { ProgressView() }
                        Text(model.uploading ? LocalizedStringKey("close.waitPhotos") : LocalizedStringKey("close.submit"))
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.glassProminent)
                .disabled(model.phase == .submitting || model.uploading)
                .listRowBackground(Color.clear)
            } footer: {
                Text("close.lockHint")
            }
        }
        .fullScreenCover(item: $camera) { target in
            CameraCapture { photo in
                camera = nil
                guard let photo else { return }
                Task {
                    switch target {
                    case .till: await model.attach(.till, jpeg: photo.jpeg, takenAt: photo.takenAt)
                    case .zReport: await model.attach(.zReport, jpeg: photo.jpeg, takenAt: photo.takenAt)
                    case .receipt(let id): await model.attachReceipt(id, jpeg: photo.jpeg)
                    }
                }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $addingExpense) {
            ExpenseSheet { amount, category, note in
                model.expenses.append(.init(amountAgorot: amount, category: category, note: note))
            }
        }
    }

    private func isFailed(_ slot: PhotoSlot) -> Bool {
        if case .failed = slot.state { return true }
        return false
    }

    private func receiptSymbol(_ slot: PhotoSlot) -> String {
        switch slot.state {
        case .empty: "camera"
        case .uploading: "arrow.up.circle"
        case .done: "checkmark.circle.fill"
        case .failed: "exclamationmark.circle"
        }
    }
}

/// The result: the server's frozen close (missing units per product, gaps per method), or the
/// local preview while it waits for the network.
struct CloseResultView: View {
    @Environment(\.fmt) private var fmt
    let close: CloseOut?
    let queued: Bool
    var previewMissing = 0
    var previewGaps: [CloseMethod: Int] = [:]
    let done: () -> Void

    var body: some View {
        let missing = close?.missingUnits ?? previewMissing
        let gaps: [(CloseMethod, Int)] = close.map { CloseMath.ordered($0.gaps) }
            ?? CloseMethod.allCases.compactMap { m in previewGaps[m].flatMap { $0 == 0 ? nil : (m, $0) } }
        ScrollView {
            VStack(spacing: Space.s4) {
                Image(systemName: queued ? "icloud.and.arrow.up" : (missing == 0 && gaps.isEmpty ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"))
                    .font(.system(size: 56))
                    .foregroundStyle(queued ? BrandColor.warning : (missing == 0 && gaps.isEmpty ? BrandColor.success : BrandColor.danger))
                    .padding(.top, Space.s6)
                Text(queued ? LocalizedStringKey("close.queued") : LocalizedStringKey("close.done"))
                    .font(.title2.weight(.semibold))
                if missing > 0 {
                    Text("close.missingTotal \(missing)")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .foregroundStyle(BrandColor.danger)
                } else {
                    Text("close.nothingMissing").foregroundStyle(BrandColor.inkMuted)
                }
                if let close {
                    Card {
                        ForEach(close.products.filter { $0.missing != 0 }) { p in
                            HStack {
                                Text(p.name(locale: AppLocale.current.rawValue))
                                Spacer()
                                Text("close.countedOf \(p.counted) \(p.expected)").foregroundStyle(BrandColor.inkMuted).monospacedDigit()
                                Text(p.missing > 0 ? "close.missingShort \(p.missing)" : "close.surplusShort \(-p.missing)")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(p.missing > 0 ? BrandColor.danger : BrandColor.inkMuted)
                            }
                        }
                        if close.products.allSatisfy({ $0.missing == 0 }) {
                            Text("close.stockMatches").foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
                Card {
                    Text("close.moneyHeader").font(.headline)
                    if gaps.isEmpty {
                        Label("close.moneyMatches", systemImage: "checkmark.circle").foregroundStyle(BrandColor.success)
                    }
                    ForEach(gaps, id: \.0) { m, gap in
                        HStack {
                            Text(CloseCopy.name(m))
                            Spacer()
                            GapText(agorot: gap)
                        }
                    }
                    if let close {
                        Divider()
                        LabeledContent("close.sales") { Text(fmt.money(close.salesAgorot, always: true)).monospacedDigit() }
                        LabeledContent("close.expenses") { Text(fmt.money(close.expensesAgorot, always: true)).monospacedDigit() }
                        LabeledContent("close.net") { Text(fmt.money(close.netAgorot, always: true)).bold().monospacedDigit() }
                    }
                }
                if queued {
                    Text("close.queuedHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
                Button(action: done) {
                    Text("action.done").frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.glassProminent)
            }
            .padding(Space.s4)
        }
        .background(Backdrop())
        .sensoryFeedback(missing == 0 ? .success : .warning, trigger: close?.id)
    }
}

/// "₪20.00 short" / "₪5.00 over" / "even", coloured; the amount in an LTR isolate.
struct GapText: View {
    @Environment(\.fmt) private var fmt
    let agorot: Int

    var body: some View {
        switch CloseMath.kind(agorot) {
        case .short: Text("close.short \(fmt.money(-agorot, always: true))").foregroundStyle(BrandColor.danger).bold()
        case .over: Text("close.over \(fmt.money(agorot, always: true))").foregroundStyle(BrandColor.gallopInk).bold()
        case .even: Text("close.even").foregroundStyle(BrandColor.success)
        }
    }
}

struct ExpenseSheet: View {
    @Environment(\.dismiss) private var dismiss
    let add: (Int, String, String) -> Void
    @State private var amount = ""
    @State private var category = ""
    @State private var note = ""

    private static let categories: [LocalizedStringResource] = ["expense.bags", "expense.water", "expense.parking", "expense.food", "expense.other"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("close.amount", text: $amount)
                    .keyboardType(.decimalPad)
                    .environment(\.layoutDirection, .leftToRight)
                Picker("expense.category", selection: $category) {
                    Text("expense.choose").tag("")
                    ForEach(Self.categories, id: \.key) { c in Text(c).tag(String(localized: c)) }
                }
                TextField("close.note", text: $note)
            }
            .navigationTitle(Text("close.addExpense"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save", systemImage: "checkmark") {
                        add(Money.parse(amount) ?? 0, category, note)
                        dismiss()
                    }
                    .disabled((Money.parse(amount) ?? 0) <= 0 || category.isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

enum CloseCopy {
    static func name(_ m: CloseMethod) -> LocalizedStringResource {
        switch m {
        case .cash: "pay.cash"
        case .bit: "pay.bit"
        case .paybox: "pay.paybox"
        case .card: "pay.card"
        }
    }

    static func symbol(_ m: CloseMethod) -> String {
        switch m {
        case .cash: "banknote"
        case .bit: "iphone.radiowaves.left.and.right"
        case .paybox: "iphone.gen3"
        case .card: "creditcard"
        }
    }
}
