import EponaKit
import SwiftUI

/// "סגירת קופה" (the site's `/station/close`): the employee's tab. The form is built once per
/// station and day, so what was counted stays while the tabs change; a closed day shows its result.
struct StationCloseTab: View {
    @Environment(AppModel.self) private var app
    let station: StationModel
    let scope: BusinessScope
    @State private var model: CloseDayModel?
    @State private var handover: HandoverItem?

    private struct HandoverItem: Identifiable {
        let id = UUID()
        let model: HandoverModel
    }

    var body: some View {
        NavigationStack {
            Group {
                if let model, model.phase == .queued {
                    CloseResultView(close: nil, queued: true, previewMissing: model.missingUnits, previewGaps: model.gaps)
                } else if let model, case .done(let close) = model.phase {
                    CloseResultView(close: close, queued: false)
                } else if let s = station.station, s.isClosed, let close = s.close {
                    CloseResultView(close: close, queued: false)
                } else if let model {
                    CloseDayForm(model: model) {
                        handover = HandoverItem(model: HandoverModel(api: app.api, queue: app.queue, mode: .station,
                                                                     branch: model.station.branchId, me: model.station.workerId))
                    }
                } else {
                    ScrollView {
                        if let problem = station.problem {
                            ProblemBanner(error: problem) { Task { await refresh() } }.padding(Space.s4)
                        } else {
                            ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                        }
                    }
                    .background(Backdrop())
                }
            }
            .navigationTitle(Text("ws.close.title"))
            .navigationBarTitleDisplayMode(.inline)
            .stationTopBar(scope) { await refresh() }
            .task { await refresh() }
            .onChange(of: station.station, initial: true) { _, s in follow(s) }
            .onChange(of: model?.phase) { _, phase in
                if case .done = phase { Task { await station.load() } }
            }
            .sheet(item: $handover) { item in
                NavigationStack { HandoverFlowView(model: item.model) }
                    .onDisappear { Task { await refresh() } }
            }
        }
    }

    private func refresh() async {
        await station.load()
        await model?.checkQueued()
    }

    /// The station as it is now: another day, stand or a reopened day starts a new form; sales made
    /// since only move what is expected, never what was already typed.
    private func follow(_ s: StationOut?) {
        guard let s else { return }
        if let model, model.continues(s) {
            model.follow(s)
        } else {
            model = s.isClosed ? nil : CloseDayModel(station: s, api: app.api, queue: app.queue, locale: .current)
        }
    }
}

/// What's left, pre-filled with what the ledger expects; money per method; the till and Z-report
/// photos; expenses with receipts; what the close will say; one button above the bar, asked once
/// more. The preview mirrors the API's math; the API decides and locks the day.
struct CloseDayForm: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: CloseDayModel
    let handOver: () -> Void
    @State private var camera: Camera?
    @State private var cash: [CloseMethod: String] = [:]
    @State private var addingExpense = false
    @State private var confirming = false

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

    private var offMethods: Int { model.methods.filter { (model.gaps[$0] ?? 0) != 0 }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                HStack(spacing: Space.s3) {
                    Text("ws.close.midday").font(.sans(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.ink)
                    Spacer(minLength: Space.s2)
                    Button(action: handOver) { Label("handover.entryButton", icon: "arrow.left.arrow.right") }
                        .buttonStyle(.brandSecondary)
                }
                .brandSection()
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("ws.close.title").font(.display(28, relativeTo: .title)).foregroundStyle(BrandColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("ws.where \(model.station.branchName) \(fmt.weekdayAndDay(model.station.day))")
                        .font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                }
                counts
                // "צלם את הקופה" (optional): the count fills the cash field only from its button.
                CashCountSection(model: model) { total in cash[.cash] = CashCountRules.shekelsText(total) }
                money
                expenses
                photos
                preview
                if let problem = model.problem { ProblemBanner(error: problem) }
                Text("ws.close.lock").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            }
            .padding(Space.s4)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Backdrop())
        .safeAreaInset(edge: .bottom, spacing: 0) { closeBar }
        .disabled(model.phase == .submitting)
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
        .alert(Text("ws.close.confirmTitle"), isPresented: $confirming) {
            Button("ws.close.submit") { Task { await model.submit() } }
            Button("ws.close.checkAgain", role: .cancel) {}
        } message: {
            Text(verbatim: confirmText)
        }
        .onAppear {
            // Back on this tab: the amounts typed before are the model's.
            for (m, agorot) in model.reported where cash[m] == nil { cash[m] = CashCountRules.shekelsText(agorot) }
        }
    }

    private var confirmText: String {
        var parts: [String] = []
        if model.cashUntyped { parts.append(String(localized: "ws.close.confirmCash")) }
        if model.photosFailed { parts.append(String(localized: "close.photoLeftOut")) }
        parts.append(model.missingUnits > 0 ? String(localized: "ws.close.missing \(model.missingUnits)") : String(localized: "ws.close.allThere"))
        for m in model.methods {
            let gap = model.gaps[m] ?? 0
            guard gap != 0 else { continue }
            let amount = fmt.money(abs(gap), always: true)
            let words = gap < 0 ? String(localized: "ws.close.short \(amount)") : String(localized: "ws.close.over \(amount)")
            parts.append("\(String(localized: CloseCopy.name(m))): \(words)")
        }
        parts.append(String(localized: "ws.close.confirmLock"))
        return parts.joined(separator: "\n")
    }

    // MARK: the bar

    private var closeBar: some View {
        HStack(spacing: Space.s3) {
            Group {
                if model.uploading {
                    Text("close.waitPhotos").foregroundStyle(BrandColor.ink)
                } else if model.cashUntyped {
                    Text("ws.close.cashFirst").foregroundStyle(BrandColor.ink)
                } else if model.missingUnits == 0, offMethods == 0 {
                    Text("ws.close.barEven").foregroundStyle(BrandColor.success)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        if model.missingUnits > 0 { Text("ws.close.missing \(model.missingUnits)") }
                        if offMethods > 0 { Text("ws.close.moneyOff \(offMethods)") }
                    }
                    .foregroundStyle(BrandColor.danger)
                }
            }
            .font(.sansSemibold(14, relativeTo: .footnote))
            Spacer(minLength: Space.s2)
            Button { confirming = true } label: {
                HStack(spacing: Space.s2) {
                    if model.phase == .submitting { ProgressView() }
                    Text("ws.close.submit")
                }
                .padding(.horizontal, Space.s2)
                .frame(minHeight: 48)
            }
            .buttonStyle(.brandPrimary)
            .fixedSize()
            .disabled(model.phase == .submitting || model.uploading)
            .accessibilityIdentifier("station.close.submit")
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s2)
        .background(BrandColor.surface)
        .overlay(alignment: .top) { BrandColor.line.frame(height: 1) }
    }

    // MARK: the stock

    private var counts: some View {
        SiteCard(title: "ws.close.count", subtitle: "ws.close.countHint") {
            if model.lines.isEmpty { Text("ws.close.noStock").font(.sans(16)).foregroundStyle(BrandColor.inkMuted) }
            ForEach($model.lines) { $line in
                VStack(alignment: .leading, spacing: Space.s2) {
                    HStack(spacing: Space.s3) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: line.name).font(.sansSemibold(16)).foregroundStyle(BrandColor.ink)
                            Text("ws.close.expectedN \(String(line.expected))").font(.sans(13, relativeTo: .footnote))
                                .foregroundStyle(BrandColor.inkMuted)
                        }
                        Spacer(minLength: Space.s2)
                        CountStepper(value: $line.counted, label: line.name)
                    }
                    if line.missing > 0 {
                        ToneBadge(text: Text("ws.close.missingN \(String(line.missing))"), tone: .danger)
                    } else if line.missing < 0 {
                        ToneBadge(text: Text("ws.close.extraN \(String(-line.missing))"), tone: .info)
                    }
                }
            }
        }
    }

    // MARK: the money

    private var money: some View {
        SiteCard(title: "ws.close.money", subtitle: "ws.close.moneyHint") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Space.s3, alignment: .top)], spacing: Space.s3) {
                ForEach(model.methods, id: \.self) { m in
                    VStack(alignment: .leading, spacing: Space.s1) {
                        Text(CloseCopy.name(m)).font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                        HStack(spacing: Space.s2) {
                            TextField(text: Binding(get: { cash[m] ?? "" }, set: { type(m, $0) })) { Text(verbatim: "") }
                                .keyboardType(.decimalPad)
                                .ltrInput(.leading)
                                .accessibilityLabel(Text(CloseCopy.name(m)))
                            Text(verbatim: "₪").foregroundStyle(BrandColor.inkMuted)
                        }
                        .font(.sans(16))
                        .padding(.horizontal, Space.s3)
                        .frame(minHeight: 48)
                        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.lineStrong, lineWidth: 1))
                        let expected = fmt.money(model.expected[m] ?? 0)
                        Group {
                            if m == .cash { Text("ws.close.expectedMoney \(expected)") } else { Text("ws.close.recordedMoney \(expected)") }
                        }
                        .font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
        }
    }

    /// Emptied again = not counted (cash) or as recorded (the rest), never ₪0 by itself.
    private func type(_ m: CloseMethod, _ text: String) {
        cash[m] = text
        model.reported[m] = text.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Money.parse(text) ?? 0
    }

    // MARK: expenses and photos

    private var expenses: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack {
                Text("ws.close.expenses").font(.display(18, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.s2)
                Button { addingExpense = true } label: { Label("ws.close.addExpense", icon: "plus") }
                    .buttonStyle(.brandGhost).controlSize(.small)
            }
            ForEach(model.station.expenses) { e in
                HStack {
                    Text(verbatim: e.category)
                    Spacer()
                    Text(fmt.money(e.amountAgorot, always: true)).monospacedDigit()
                }
                .font(.sans(16)).foregroundStyle(BrandColor.ink)
            }
            ForEach(model.expenses) { e in
                HStack(spacing: Space.s2) {
                    Text(verbatim: e.category)
                    Spacer()
                    Text(fmt.money(e.amountAgorot, always: true)).monospacedDigit()
                    Button { camera = .receipt(e.id) } label: { BrandIcon(receiptSymbol(e.receipt)).frame(width: 44, height: 44) }
                        .accessibilityLabel(Text("close.receiptPhoto"))
                    Button { model.expenses.removeAll { $0.id == e.id } } label: { BrandIcon("trash").frame(width: 44, height: 44) }
                        .foregroundStyle(BrandColor.danger)
                        .accessibilityLabel(Text("action.remove"))
                }
                .buttonStyle(.plain)
                .font(.sans(16)).foregroundStyle(BrandColor.ink)
            }
        }
        .brandSection()
    }

    private var photos: some View {
        SiteCard(title: "ws.close.photos", subtitle: "ws.close.photosHint") {
            HStack(alignment: .top, spacing: Space.s3) {
                PhotoTile(title: "ws.close.till", slot: model.till) { camera = .till } retry: { Task { await model.retry(.till) } }
                PhotoTile(title: "ws.close.z", slot: model.zReport) { camera = .zReport } retry: { Task { await model.retry(.zReport) } }
            }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text("ws.close.preview").font(.display(18, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(model.methods, id: \.self) { m in
                HStack {
                    Text(CloseCopy.name(m)).foregroundStyle(BrandColor.ink)
                    Spacer()
                    GapText(agorot: model.gaps[m] ?? 0)
                }
                .font(.sans(16))
            }
            Group {
                if model.missingUnits > 0 {
                    Text("ws.close.missing \(model.missingUnits)").font(.sansSemibold(16)).foregroundStyle(BrandColor.danger)
                } else {
                    Text("ws.close.allThere").font(.sans(16)).foregroundStyle(BrandColor.ink)
                }
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }

    private func receiptSymbol(_ slot: PhotoSlot) -> String {
        switch slot.state {
        case .empty: "camera"
        case .uploading: "arrow.clockwise"
        case .done: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        }
    }
}

/// The site's stepper: −, the number (typing works too) and +, each in its own box.
struct CountStepper: View {
    @Binding var value: Int
    let label: String
    var range = 0...10_000

    var body: some View {
        HStack(spacing: Space.s1) {
            button("minus", -1)
            TextField(text: Binding(get: { String(value) }, set: { value = clamp(Int($0.filter(\.isNumber).prefix(5)) ?? 0) })) {
                Text(verbatim: "")
            }
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .font(.sansSemibold(16)).monospacedDigit()
            .frame(width: 64, height: 44)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
            .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.lineStrong, lineWidth: 1))
            .accessibilityLabel(Text(verbatim: label))
            button("plus", 1)
        }
    }

    private func clamp(_ n: Int) -> Int { min(max(n, range.lowerBound), range.upperBound) }

    private func button(_ icon: String, _ by: Int) -> some View {
        Button { value = clamp(value + by) } label: {
            BrandIcon(icon).font(.sans(16)).foregroundStyle(BrandColor.ink)
                .frame(width: 44, height: 44)
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.lineStrong, lineWidth: 1))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!range.contains(value + by))
        .accessibilityLabel(by < 0 ? Text("sale.less \(label)") : Text("sale.more \(label)"))
    }
}

/// `.so-photo`: the name, then a dashed box to tap, or the photo with its state.
struct PhotoTile: View {
    let title: LocalizedStringKey
    let slot: PhotoSlot
    let take: () -> Void
    let retry: () -> Void

    private var failed: Bool {
        if case .failed = slot.state { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(title).font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
            Button(action: take) {
                RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.surfaceSunken)
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .overlay {
                        if let jpeg = slot.jpeg, let image = UIImage(data: jpeg) {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            VStack(spacing: Space.s1) {
                                BrandIcon("camera").font(.sans(22))
                                Text("ws.photo").font(.sans(15, relativeTo: .subheadline))
                            }
                            .foregroundStyle(BrandColor.ink)
                        }
                    }
                    .overlay { if slot.isUploading { ProgressView().padding(Space.s2).background(BrandColor.surfaceRaised, in: .circle) } }
                    .clipShape(.rect(cornerRadius: Radius.md))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.md)
                            .strokeBorder(failed ? BrandColor.danger : BrandColor.lineStrong,
                                          style: slot.jpeg == nil ? .init(lineWidth: 2, dash: [6, 4]) : .init(lineWidth: 1))
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!CameraCapture.hasCamera)
            if failed {
                Text("photo.failed").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.danger)
                Button("action.retry", action: retry).buttonStyle(.brandSecondary).controlSize(.small)
            } else if slot.fileID != nil {
                Label("photo.done", icon: "checkmark.circle").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.success)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
    /// Shown over something: with its way out. On the tab there is nothing to go back to.
    var done: (() -> Void)?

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
                        .font(.display(32, relativeTo: .largeTitle))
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
                        Label("close.moneyMatches", icon: "checkmark.circle").foregroundStyle(BrandColor.success)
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
                if let done {
                    Button(action: done) {
                        Text("action.done").frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.brandPrimary)
                }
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
        case .short: Text("ws.close.short \(fmt.money(-agorot, always: true))").foregroundStyle(BrandColor.danger).bold()
        case .over: Text("ws.close.over \(fmt.money(agorot, always: true))").foregroundStyle(BrandColor.gallopInk).bold()
        case .even: Text("ws.close.even").foregroundStyle(BrandColor.success)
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
                    .ltrInput(.leading)
                Picker("expense.category", selection: $category) {
                    Text("expense.choose").tag("")
                    ForEach(Self.categories, id: \.key) { c in Text(c).tag(String(localized: c)) }
                }
                TextField("close.note", text: $note)
            }
            .siteGround()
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
