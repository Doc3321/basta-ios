import EponaKit
import SwiftUI

// "What each decision was worth" and "what to bring and where" (the ordering plan).

/// The value strip on Today: "your decisions this month were worth ₪12,400". Hidden when the
/// API doesn't answer (not allowed, or no decisions module), like the web.
struct DecisionsStrip: View {
    @Environment(\.fmt) private var fmt
    let model: DecisionsModel

    var body: some View {
        if let s = model.summary {
            NavigationLink(value: HubEntry.decisions) {
                VStack(alignment: .leading, spacing: Space.s2) {
                    BrandIcon("lightbulb").font(.sans(18)).foregroundStyle(BrandColor.inkMuted)
                    Text("decisions.strip.label").font(.sans(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.inkMuted)
                    if s.count > 0 {
                        let amount = Text(fmt.money(DecisionMath.rounded(s.totalAgorot)))
                            .foregroundStyle(s.totalAgorot < 0 ? BrandColor.danger : BrandColor.success)
                        Text("decisions.strip.total \(amount)")
                            .font(.display(24, relativeTo: .title2))
                            .foregroundStyle(BrandColor.ink)
                    } else {
                        Text("decisions.strip.none").font(.display(20, relativeTo: .title3)).foregroundStyle(BrandColor.ink)
                    }
                    if s.pendingAgorot != 0 {
                        Text("decisions.strip.pending \(fmt.money(DecisionMath.rounded(s.pendingAgorot)))")
                            .font(.sans(13, relativeTo: .footnote))
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                    if !s.byKind.isEmpty {
                        HStack(alignment: .bottom, spacing: Space.s2) {
                        WrapRow(spacing: Space.s2) {
                            ForEach(s.byKind, id: \.kind) { k in
                                Text("decisions.kindTotal \(String(localized: DecisionCopy.kind(k.kind))) \(fmt.money(DecisionMath.rounded(k.totalAgorot)))")
                                    .font(.sansSemibold(13, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                                    .padding(.horizontal, 10).padding(.vertical, 3)
                                    .background((k.totalAgorot < 0 ? BrandColor.danger : BrandColor.success).opacity(0.15), in: .capsule)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(BrandColor.ink).accessibilityHidden(true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Space.s4)
                .padding(.horizontal, Space.s6)
                .background(BrandColor.meadow.opacity(0.1), in: .rect(cornerRadius: 24))
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(BrandColor.meadow.opacity(0.3), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("decisions.strip.open"))
        }
    }
}

enum DecisionCopy {
    static func kind(_ k: DecisionKind) -> LocalizedStringResource {
        switch k {
        case .transfer: "decisions.kinds.transfer"
        case .markdown: "decisions.kinds.markdown"
        case .supply: "decisions.kinds.supply"
        case .discount: "decisions.kinds.discount"
        case .combo, .unknown: "decisions.kinds.combo"
        }
    }

    /// The decision's own numbers in a sentence (templates, never a model).
    static func why(_ d: DecisionOut, fmt: Fmt) -> String {
        let f = DecisionFacts(d)
        let product = f.product(locale: fmt.locale.rawValue)
        switch d.kind {
        case .transfer:
            return String(localized: "decisions.why.transfer \(f.number("quantity")) \(product) \(f.label("from")) \(f.label("to")) \(f.number("sold_from_transfer")) \(f.number("giver_loss"))")
        case .markdown:
            let units = f.has("units_after") ? f.number("units_after") : f.number("extra")
            return String(localized: "decisions.why.markdown \(product) \(f.label("branch")) \(f.label("pct")) \(units) \(f.number("anyway"))")
        case .supply:
            return String(localized: "decisions.why.supply \(product) \(f.number("units_avoided")) \(f.number("stands"))")
        case .discount:
            return String(localized: "decisions.why.discount \(f.number("count")) \(f.label("branch")) \(fmt.money(DecisionMath.rounded(f.number("amount_agorot"))))")
        case .combo:
            if !f.has("avg_with") {
                return String(localized: "decisions.why.comboNoBase \(f.number("combos")) \(f.label("combo"))")
            }
            return String(localized: "decisions.why.combo \(f.number("combos")) \(f.label("combo")) \(fmt.money(DecisionMath.rounded(f.number("avg_with")))) \(fmt.money(DecisionMath.rounded(f.number("avg_without"))))")
        case .unknown:
            return ""
        }
    }
}

/// The month's decisions: each with its estimate and, the next morning, what really happened.
struct DecisionsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: DecisionsModel

    var body: some View {
        SitePage(title: Text("hub.decisions")) {
            SiteSections {
                Section {
                    Text("decisions.subtitle").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    if let s = model.summary {
                        HStack(spacing: Space.s2) {
                            StatPill(title: "decisions.total", value: DecisionMath.signed(s.totalAgorot, locale: fmt.locale),
                                     tone: s.totalAgorot < 0 ? .danger : .success)
                            StatPill(title: "decisions.measured", value: DecisionMath.signed(s.measuredAgorot, locale: fmt.locale))
                            StatPill(title: "decisions.count", value: String(s.count))
                        }
                        .sitePlain()
                    }
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }.sitePlain()
                }
                Section {
                    LabeledContent("decisions.filter") {
                        Picker("decisions.filter", selection: Binding(get: { model.kind }, set: { k in Task { await model.filter(k) } })) {
                            Text("decisions.all").tag(DecisionKind?.none)
                            ForEach(DecisionKind.listed, id: \.self) { k in Text(DecisionCopy.kind(k)).tag(DecisionKind?.some(k)) }
                        }
                        .labelsHidden()
                    }
                }
                Section {
                    if model.loaded && model.decisions.isEmpty {
                        EmptyState(title: "decisions.empty", message: "decisions.emptyBody", symbol: "lightbulb")
                            .sitePlain()
                    }
                    if !model.decisions.isEmpty { SiteLazyRows(items: model.decisions) { d in
                        VStack(alignment: .leading, spacing: Space.s2) {
                            HStack {
                                ToneBadge(text: Text(DecisionCopy.kind(d.kind)), tone: .info)
                                if let branch = d.branchName { Text(branch).font(.caption).foregroundStyle(BrandColor.inkMuted) }
                                Spacer()
                                Text(fmt.day(d.day)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                            Text(DecisionCopy.why(d, fmt: fmt)).font(.subheadline)
                            HStack(spacing: Space.s4) {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text("decisions.estimated").font(.caption2).foregroundStyle(BrandColor.inkMuted)
                                    Text(DecisionMath.signed(d.estimatedAgorot, locale: fmt.locale)).font(.subheadline.weight(.semibold)).monospacedDigit()
                                }
                                VStack(alignment: .leading, spacing: 0) {
                                    Text("decisions.measuredOne").font(.caption2).foregroundStyle(BrandColor.inkMuted)
                                    if let m = d.measuredAgorot {
                                        Text(DecisionMath.signed(m, locale: fmt.locale))
                                            .font(.subheadline.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(m < 0 ? BrandColor.danger : BrandColor.success)
                                    } else {
                                        Text("decisions.tomorrow").font(.subheadline)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, Space.s1)
                    } }
                } footer: {
                    Text("decisions.method")
                }
            }
        }
        .toolbar {
            if app.session.capabilities.permissions.contains("chain:manage") {
                ToolbarItem(placement: .primaryAction) {
                    Button("decisions.recompute", systemImage: "arrow.clockwise") { Task { await model.recompute() } }
                        .disabled(model.busy)
                }
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
    }
}

// MARK: the ordering plan

/// "What to bring and where": per product, how much each stand needs that day and where it
/// comes from (a stand nearby with spare, one tap to move; then the supplier in whole packs), and
/// the supplier orders to send by WhatsApp.
struct SupplyOrderingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Environment(\.openURL) private var openURL
    @Bindable var model: SupplyOrderModel

    var body: some View {
        let canMove = app.session.capabilities.manageShop
        List {
            Section {
                HStack {
                    Button { Task { await model.shift(days: -1) } } label: { Image(systemName: "chevron.backward") }
                        .disabled(!model.canGoBack)
                        .accessibilityLabel(Text("ordering.prevDay"))
                    Spacer()
                    VStack(spacing: 0) {
                        Text(model.isTomorrow ? LocalizedStringKey("ordering.tomorrow") : LocalizedStringKey("ordering.forDay"))
                            .font(.caption)
                            .foregroundStyle(BrandColor.inkMuted)
                        Text(fmt.day(model.day)).font(.headline)
                    }
                    Spacer()
                    Button { Task { await model.shift(days: 1) } } label: { Image(systemName: "chevron.forward") }
                        .disabled(!model.canGoForward)
                        .accessibilityLabel(Text("ordering.nextDay"))
                }
                .buttonStyle(.borderless)
                if let p = model.plan {
                    Text("ordering.summary \(p.products.count) \(p.transfers) \(p.supplierUnits)")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            if let p = model.plan {
                if p.products.isEmpty {
                    EmptyState(title: "ordering.empty", message: "ordering.emptyBody", symbol: "shippingbox")
                        .listRowBackground(Color.clear)
                }
                if !p.orders.isEmpty {
                    Section("ordering.suppliers") {
                        ForEach(Array(p.orders.enumerated()), id: \.offset) { _, order in
                            supplierRow(order, day: p.day)
                        }
                    }
                }
                ForEach(p.products) { product in
                    Section {
                        ForEach(product.lines) { line in
                            VStack(alignment: .leading, spacing: Space.s2) {
                                HStack {
                                    Text(line.branch).font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text("ordering.need \(line.need)").font(.caption.weight(.semibold)).monospacedDigit()
                                }
                                Text(line.sentence(fmt.locale)).font(.subheadline)
                                Text(line.explain(fmt.locale)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                                ForEach(Array(line.moves.enumerated()), id: \.offset) { _, move in
                                    moveRow(product, line, move, canMove: canMove)
                                }
                            }
                            .padding(.vertical, Space.s1)
                        }
                    } header: {
                        HStack {
                            Text(product.product)
                            Spacer()
                            Text("ordering.totals \(product.need) \(product.fromStands) \(product.supplierUnits)").monospacedDigit()
                        }
                    }
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
        }
        .siteGround()
        .navigationTitle(Text("hub.ordering"))
        .refreshable { await model.load() }
        .task { if model.plan == nil { await model.load() } }
    }

    @ViewBuilder
    private func moveRow(_ product: PlanProductOut, _ line: PlanLineOut, _ move: PlanMoveOut, canMove: Bool) -> some View {
        let key = SupplyOrderModel.key(product, line, move)
        HStack {
            Label("ordering.from \(move.quantity) \(move.fromBranch) \(NumberText.decimal(move.km, maxFraction: 1))", icon: "arrow.left.arrow.right")
                .font(.caption)
            Spacer()
            if model.moved.contains(key) {
                Label("ordering.moved", icon: "checkmark.circle.fill").font(.caption).foregroundStyle(BrandColor.success)
            } else if canMove {
                Button {
                    Task { await model.move(product, line, move, note: String(localized: "ordering.note")) }
                } label: {
                    if model.moving == key { ProgressView().controlSize(.small) } else { Text("ordering.move") }
                }
                .buttonStyle(.brandSecondary)
                .controlSize(.small)
                .disabled(model.moving != nil)
            }
        }
    }

    private func supplierRow(_ order: PlanSupplierOrderOut, day: LocalDate) -> some View {
        let text = SupplyOrderModel.orderText(
            order, day: day, title: String(localized: "ordering.orderTitle"),
            packs: { packs, size in String(localized: "ordering.packs \(packs) \(size)") })
        return VStack(alignment: .leading, spacing: Space.s2) {
            HStack {
                Text(order.supplier.name ?? String(localized: "ordering.noSupplier")).font(.subheadline.weight(.semibold))
                Spacer()
                if let phone = order.supplier.phone { Text(fmt.phone(phone)).font(.caption).foregroundStyle(BrandColor.inkMuted) }
            }
            ForEach(Array(order.lines.enumerated()), id: \.offset) { _, l in
                HStack {
                    Text(l.product).font(.caption)
                    Spacer()
                    Text(l.packSize > 1 ? LocalizedStringKey("ordering.unitsPacks \(l.units) \(l.packs)") : LocalizedStringKey("ordering.units \(l.units)"))
                        .font(.caption)
                        .monospacedDigit()
                }
            }
            HStack {
                if let url = SupplyOrderModel.whatsappURL(phone: order.supplier.phone, text: text) {
                    Button("ordering.sendWhatsApp", systemImage: "message") { openURL(url) }
                        .buttonStyle(.brandPrimary)
                        .controlSize(.small)
                }
                ShareLink(item: text) { Label("action.share", icon: "square.and.arrow.up") }
                    .buttonStyle(.brandSecondary)
                    .controlSize(.small)
            }
        }
    }
}
