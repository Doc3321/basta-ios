import EponaKit
import SwiftUI

/// Today's stock per stand: sold and left per product, a new count or sold out (managers).
struct StockView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: StockModel
    @State private var editing: ShopStockOut?

    var body: some View {
        let canEdit = app.session.capabilities.manageShop
        List {
            if model.branches.count > 1 {
                Picker("stock.branch", selection: Binding(
                    get: { model.branch ?? model.branches.first?.id ?? UUID() },
                    set: { id in Task { await model.select(id) } })) {
                    ForEach(model.branches) { b in Text(b.name).tag(b.id) }
                }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            Section {
                if model.rows.isEmpty && model.problem == nil {
                    Text("stock.empty").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(model.rows) { row in
                    Button {
                        if canEdit { editing = row }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.nameHe).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                                Text("stock.sold \(row.sold)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                            Spacer()
                            if row.soldOut {
                                ToneBadge(text: Text("menu.soldOut"), tone: .danger)
                            } else if let left = row.remaining {
                                Text("stock.left \(left)")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(left <= 3 ? BrandColor.gallopInk : BrandColor.ink)
                            } else {
                                Text("stock.notCounted").font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            } footer: {
                Text("stock.hint")
            }
        }
        .siteGround()
        .navigationTitle(Text("hub.stock"))
        .refreshable { await model.load() }
        .task { await model.load() }
        .sheet(item: $editing) { row in
            NavigationStack { StockEditSheet(model: model, row: row) }
                .presentationDetents([.medium])
        }
    }
}

struct StockEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: StockModel
    let row: ShopStockOut
    @State private var counted: Bool
    @State private var quantity: Int
    @State private var soldOut: Bool

    init(model: StockModel, row: ShopStockOut) {
        self.model = model
        self.row = row
        _counted = State(initialValue: row.quantity != nil)
        _quantity = State(initialValue: row.quantity ?? 0)
        _soldOut = State(initialValue: row.soldOut)
    }

    var body: some View {
        Form {
            Section {
                Toggle("stock.counted", isOn: $counted)
                if counted {
                    Stepper(value: $quantity, in: 0...100_000) {
                        LabeledContent("stock.quantity") { Text(String(quantity)).monospacedDigit().bold() }
                    }
                }
                Toggle("menu.soldOut", isOn: $soldOut)
            } footer: {
                Text("stock.quantityHint \(row.sold)")
            }
            if let problem = model.problem { ProblemBanner(error: problem).listRowBackground(Color.clear) }
        }
        .siteGround()
        .navigationTitle(row.nameHe)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("action.save") {
                    Task { if await model.set(row, quantity: counted ? quantity : nil, soldOut: soldOut) { dismiss() } }
                }
                .disabled(model.busy)
            }
        }
    }
}

/// End-of-day deals: what's likely left at closing with a suggested price (never below cost),
/// one tap to put it on today's till and share it, end a running deal.
struct MarkdownsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: MarkdownsModel
    @State private var applying: MarkdownOut?
    @State private var worth: WorthEstimates?

    var body: some View {
        List {
            if model.branches.count > 1 {
                Picker("stock.branch", selection: Binding(
                    get: { model.branch ?? model.branches.first?.id ?? UUID() },
                    set: { id in Task { await model.select(id) } })) {
                    ForEach(model.branches) { b in Text(b.name).tag(b.id) }
                }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            if let m = model.markdowns {
                Section {
                    if let minutes = m.minutesToClose {
                        Label("markdowns.toClose \(m.branch) \(minutes)", icon: "clock")
                    } else {
                        Label(m.branch, systemImage: "storefront")
                    }
                }
                if let share = model.shareText {
                    Section {
                        Text(share).font(.footnote)
                        ShareLink(item: share) { Label("markdowns.share", icon: "square.and.arrow.up") }
                    } header: {
                        Text("markdowns.applied")
                    }
                }
                Section("markdowns.suggestions") {
                    if m.suggestions.isEmpty { Text("markdowns.none").foregroundStyle(BrandColor.inkMuted) }
                    ForEach(m.suggestions) { s in
                        VStack(alignment: .leading, spacing: Space.s2) {
                            HStack {
                                Text(s.name).font(.body.weight(.semibold))
                                Spacer()
                                Text(fmt.money(s.newPriceAgorot)).font(.headline).monospacedDigit()
                                Text(fmt.money(s.priceAgorot)).font(.caption).strikethrough().foregroundStyle(BrandColor.inkMuted)
                            }
                            Text("markdowns.left \(s.left) \(s.expectedLeft) \(s.discountPct)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                            if s.cappedByCost {
                                Text("markdowns.capped").font(.caption).foregroundStyle(BrandColor.warning)
                            }
                            WorthBadge(agorot: worth?.value(WorthLogic.item(s)))
                            Button("markdowns.apply", systemImage: "tag") { applying = s }
                                .buttonStyle(.brandPrimary)
                                .controlSize(.small)
                                .disabled(model.busy)
                        }
                        .padding(.vertical, Space.s1)
                    }
                }
                if !m.active.isEmpty {
                    Section("markdowns.active") {
                        ForEach(m.active) { o in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(o.product).font(.subheadline.weight(.semibold))
                                    Text("markdowns.priceWas \(fmt.money(o.priceAgorot)) \(fmt.money(o.regularAgorot))")
                                        .font(.caption)
                                        .foregroundStyle(BrandColor.inkMuted)
                                }
                                Spacer()
                                Button("markdowns.end") { Task { await model.end(o) } }
                                    .buttonStyle(.brandSecondary)
                                    .controlSize(.small)
                            }
                        }
                    }
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
        }
        .siteGround()
        .navigationTitle(Text("hub.markdowns"))
        .refreshable { await model.load() }
        .task { await model.load() }
        .task(id: model.markdowns?.suggestions.map { WorthLogic.item($0) } ?? []) {
            let items = model.markdowns?.suggestions.map { WorthLogic.item($0) } ?? []
            if worth == nil { worth = WorthEstimates(api: app.api) }
            await worth?.load(items)
        }
        .confirmationDialog("markdowns.confirm", isPresented: Binding(get: { applying != nil }, set: { if !$0 { applying = nil } }),
                            titleVisibility: .visible, presenting: applying) { s in
            Button("markdowns.applyAt \(fmt.money(s.newPriceAgorot))") {
                Task { await model.apply(s, priceAgorot: s.newPriceAgorot) }
            }
            Button("action.cancel", role: .cancel) {}
        } message: { s in
            Text("markdowns.confirmBody \(s.name) \(fmt.money(s.newPriceAgorot))")
        }
    }
}
