import EponaKit
import SwiftUI

/// Shop orders for a day, by status. Swipe to advance one step (new → confirmed → preparing →
/// ready → collected / on the way), long-press for every allowed move. Optimistic, with rollback
/// when the API refuses. Filters by pickup / delivery and stand; "בחירה" picks several orders
/// and moves them at once (each buyer gets their notice); a tap opens the order's sheet.
struct OrdersBoardView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: OrdersBoardModel
    @State private var status: OrderStatus = .new
    @State private var advanced = 0
    @State private var editMode: EditMode = .inactive
    @State private var selection: Set<UUID> = []
    @State private var bulkNotice: ShopBulkStatusOut?
    @Namespace private var glass

    private var caps: Capabilities { app.session.capabilities }
    /// Moving orders: `pos:sell` or `shop:manage` (the API's rule).
    private var canMove: Bool { caps.isOwner || caps.manageShop || caps.sell }
    private var selecting: Bool { editMode.isEditing }

    var body: some View {
        NavigationStack {
            List(selection: $selection) {
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .listRowSeparator(.hidden)
                }
                let orders = model.orders(in: status)
                ForEach(orders) { order in
                    row(order)
                }
                if orders.isEmpty && !model.loading {
                    EmptyState(title: "orders.emptyTitle", message: "orders.emptyBody", symbol: "tray")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                if model.finishedCount > 0 && !model.showClosed {
                    Text("orders.board.finished \(model.finishedCount)")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .environment(\.editMode, $editMode)
            .scrollContentBackground(.hidden)
            .background(Backdrop())
            .safeAreaInset(edge: .top, spacing: 0) { statusBar }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if selecting { bulkBar }
            }
            .overlay(alignment: .bottom) { noticeToast }
            .navigationTitle(Text("orders.title"))
            .navigationDestination(for: ShopOrderOut.self) { order in
                OrderDetailScreen(board: model, orderID: order.id)
            }
            .toolbar { toolbarItems }
            .sensoryFeedback(.success, trigger: advanced)
            .refreshable { await model.load() }
            .task(id: model.queryKey) { await model.load() }
            .task(id: bulkNotice) {
                guard bulkNotice != nil else { return }
                try? await Task.sleep(for: NoticeTiming.dwell)
                if !Task.isCancelled { bulkNotice = nil }
            }
            .onChange(of: model.fulfilment) { _, _ in
                if !model.columns.contains(status) { status = model.columns.first ?? .new }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { BusinessSwitcherButton() }
        ToolbarItem(placement: .topBarTrailing) { BellButton() }
        ToolbarItem(placement: .topBarTrailing) {
            DatePicker(
                "orders.day",
                selection: Binding(
                    get: { JerusalemTime.start(of: model.day) },
                    set: { model.day = JerusalemTime.day(of: $0) }),
                displayedComponents: .date)
            .labelsHidden()
        }
        ToolbarItem(placement: .topBarTrailing) {
            if canMove {
                Button(selecting ? LocalizedStringKey("orders.bulk.done") : LocalizedStringKey("orders.bulk.select")) {
                    withAnimation(Motion.spring(reduceMotion)) {
                        editMode = selecting ? .inactive : .active
                        selection = []
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ order: ShopOrderOut) -> some View {
        NavigationLink(value: order) {
            OrderRow(order: order)
        }
        .listRowBackground(BrandColor.surfaceRaised)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if canMove, let next = OrderFlow.next(order.status, fulfilment: order.fulfilment) {
                Button {
                    Task {
                        if await model.advance(order) { advanced += 1 }
                    }
                } label: {
                    IconLabel(title: StatusCopy.action(next), symbol: StatusCopy.symbol(next))
                }
                .tint(BrandColor.meadow)
            }
        }
        .contextMenu {
            if canMove {
                ForEach(OrderFlow.moves(order.status, fulfilment: order.fulfilment), id: \.self) { target in
                    Button {
                        Task { await model.move(order, to: target) }
                    } label: {
                        IconLabel(title: StatusCopy.action(target), symbol: StatusCopy.symbol(target))
                    }
                }
            }
        }
    }

    /// Status filter: glass capsules that morph as the selection moves, after the filter menu.
    private var statusBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    filterMenu
                    ForEach(model.columns, id: \.self) { s in
                        statusChip(s)
                    }
                }
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s2)
            }
        }
    }

    private func statusChip(_ s: OrderStatus) -> some View {
        let count = model.orders(in: s).count
        let selected = status == s
        return Button {
            withAnimation(Motion.spring(reduceMotion)) { status = s }
        } label: {
            HStack(spacing: Space.s1) {
                Text(StatusCopy.name(s))
                if count > 0 {
                    Text(String(count)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, Space.s3)
            .padding(.vertical, Space.s2)
        }
        .buttonStyle(.plain)
        .glassEffect(selected ? .regular.tint(BrandColor.meadow.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
        .glassEffectID(s.rawValue, in: glass)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// "סוג" (all / pickup / delivery), the stand, and finished orders.
    private var filterMenu: some View {
        let filtered = model.fulfilment != .all || model.branch != nil
        return Menu {
            Picker("orders.filter.fulfilment", selection: $model.fulfilment) {
                Text("orders.filter.all").tag(OrderFulfilmentFilter.all)
                Text("orders.pickup").tag(OrderFulfilmentFilter.pickup)
                Text("orders.delivery").tag(OrderFulfilmentFilter.delivery)
            }
            if model.branches.count > 1 {
                Picker("orders.filter.stand", selection: $model.branch) {
                    Text("orders.filter.allStands").tag(UUID?.none)
                    ForEach(model.branches) { b in
                        Text(verbatim: b.name).tag(UUID?.some(b.id))
                    }
                }
            }
            Toggle("orders.filter.showClosed", isOn: $model.showClosed)
        } label: {
            Image(systemName: filtered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, Space.s3)
                .padding(.vertical, Space.s2)
        }
        .glassEffect(filtered ? .regular.tint(BrandColor.meadow.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityLabel(Text("orders.filter.title"))
    }

    /// The bulk bar: how many are chosen and the two moves (the web's "סימון מוכנות" / "אישור").
    private var bulkBar: some View {
        let chosen = model.orders.filter { selection.contains($0.id) }
        let readyCount = OrderActions.movable(chosen, to: .ready)
        let confirmCount = OrderActions.movable(chosen, to: .confirmed)
        return VStack(spacing: Space.s2) {
            Text("orders.bulk.selected \(chosen.count)")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Space.s2) {
                Button {
                    Task { await runBulk(.ready) }
                } label: {
                    Text("orders.bulk.markReady").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(model.bulkBusy || readyCount == 0)
                Button {
                    Task { await runBulk(.confirmed) }
                } label: {
                    Text("orders.bulk.markConfirmed").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .disabled(model.bulkBusy || confirmCount == 0)
                if model.bulkBusy { ProgressView() }
            }
        }
        .padding(Space.s4)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.lg))
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s2)
    }

    @ViewBuilder
    private var noticeToast: some View {
        if let notice = bulkNotice, let target = model.bulkTarget {
            VStack(alignment: .leading, spacing: 2) {
                Text("orders.bulk.moved \(notice.changed.count) \(String(localized: StatusCopy.name(target)))")
                    .font(.subheadline.weight(.semibold))
                if !notice.skipped.isEmpty {
                    Text("orders.bulk.skipped \(notice.skipped.count)")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.vertical, Space.s3)
            .glassEffect(.regular, in: .rect(cornerRadius: Radius.lg))
            .padding(.bottom, selecting ? 120 : Space.s4)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .combine)
        }
    }

    private func runBulk(_ target: OrderStatus) async {
        guard let out = await model.bulk(selection, to: target) else { return }
        advanced += 1
        withAnimation(Motion.spring(reduceMotion)) {
            bulkNotice = out
            selection = []
            editMode = .inactive
        }
    }
}

struct OrderRow: View {
    @Environment(\.fmt) private var fmt
    let order: ShopOrderOut

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Text(Bidi.ltr("#\(order.number)"))
                .font(.headline.monospacedDigit())
                .foregroundStyle(.tint)
                .frame(minWidth: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(order.customerName).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                Text(order.items.map { "\($0.quantity)× \($0.name)" }.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(BrandColor.inkMuted)
                    .lineLimit(2)
                HStack(spacing: Space.s2) {
                    Label(order.fulfilment == "delivery" ? LocalizedStringKey("orders.delivery") : LocalizedStringKey("orders.pickup"),
                          systemImage: order.fulfilment == "delivery" ? "box.truck" : "bag")
                    if let start = order.windowStart, let end = order.windowEnd {
                        Text(JerusalemTime.timeRange(startMinutes: start, endMinutes: end))
                    }
                    if order.gift { Image(systemName: "gift").accessibilityLabel(Text("orders.gift")) }
                }
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(fmt.money(order.totalAgorot)).font(.body.weight(.semibold)).monospacedDigit()
                if order.paymentStatus != "paid" {
                    Text("orders.unpaid").font(.caption.weight(.semibold)).foregroundStyle(BrandColor.warning)
                }
            }
        }
        .padding(.vertical, Space.s1)
    }
}

enum StatusCopy {
    static func name(_ s: OrderStatus) -> LocalizedStringResource {
        switch s {
        case .awaitingPayment: "status.awaiting_payment"
        case .new: "status.new"
        case .confirmed: "status.confirmed"
        case .preparing: "status.preparing"
        case .ready: "status.ready"
        case .outForDelivery: "status.out_for_delivery"
        case .completed: "status.completed"
        case .cancelled: "status.cancelled"
        case .noShow: "status.no_show"
        case .unknown: "status.unknown"
        }
    }

    /// The verb on the swipe button ("Mark ready").
    static func action(_ s: OrderStatus) -> LocalizedStringResource {
        switch s {
        case .confirmed: "move.confirmed"
        case .preparing: "move.preparing"
        case .ready: "move.ready"
        case .outForDelivery: "move.out_for_delivery"
        case .completed: "move.completed"
        case .cancelled: "move.cancelled"
        case .noShow: "move.no_show"
        default: "move.other"
        }
    }

    static func symbol(_ s: OrderStatus) -> String {
        switch s {
        case .confirmed: "checkmark.circle"
        case .preparing: "flame"
        case .ready: "bag.fill"
        case .outForDelivery: "box.truck"
        case .completed: "checkmark.seal.fill"
        case .cancelled: "xmark.circle"
        case .noShow: "person.crop.circle.badge.xmark"
        default: "circle"
        }
    }
}
