import EponaKit
import SwiftUI

/// Shop orders for a day, by status. Swipe to advance one step (new → confirmed → preparing →
/// ready → collected / on the way), long-press for every allowed move. Optimistic, with rollback
/// when the API refuses.
struct OrdersBoardView: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: OrdersBoardModel
    @State private var status: OrderStatus = .new
    @State private var advanced = 0
    @Namespace private var glass

    var body: some View {
        NavigationStack {
            List {
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .listRowSeparator(.hidden)
                }
                let orders = model.orders(in: status)
                ForEach(orders) { order in
                    NavigationLink(value: order) {
                        OrderRow(order: order)
                    }
                    .listRowBackground(BrandColor.surfaceRaised)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if let next = OrderFlow.next(order.status, fulfilment: order.fulfilment) {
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
                        ForEach(OrderFlow.moves(order.status, fulfilment: order.fulfilment), id: \.self) { target in
                            Button {
                                Task { await model.move(order, to: target) }
                            } label: {
                                IconLabel(title: StatusCopy.action(target), symbol: StatusCopy.symbol(target))
                            }
                        }
                    }
                }
                if orders.isEmpty && !model.loading {
                    EmptyState(title: "orders.emptyTitle", message: "orders.emptyBody", symbol: "tray")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Backdrop())
            .safeAreaInset(edge: .top, spacing: 0) { statusBar }
            .navigationTitle(Text("orders.title"))
            .navigationDestination(for: ShopOrderOut.self) { order in
                OrderDetailView(model: model, orderID: order.id)
            }
            .toolbar {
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
            }
            .sensoryFeedback(.success, trigger: advanced)
            .refreshable { await model.load() }
            .task(id: model.day) { await model.load() }
        }
    }

    /// Status filter: glass capsules that morph as the selection moves.
    private var statusBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    ForEach(model.columns, id: \.self) { s in
                        let count = model.orders(in: s).count
                        Button {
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
                        .glassEffect(status == s ? .regular.tint(BrandColor.meadow.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
                        .glassEffectID(s.rawValue, in: glass)
                        .accessibilityAddTraits(status == s ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s2)
            }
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

/// One order: lines, the customer (tap to call), notes, and the moves.
struct OrderDetailView: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.openURL) private var openURL
    let model: OrdersBoardModel
    let orderID: UUID

    var body: some View {
        if let order = model.orders.first(where: { $0.id == orderID }) {
            List {
                Section {
                    LabeledContent("orders.status") { Text(StatusCopy.name(order.status)) }
                    LabeledContent("orders.customer") { Text(order.customerName) }
                    if let phone = order.customerPhone {
                        Button {
                            if let url = URL(string: "tel:\(phone)") { openURL(url) }
                        } label: {
                            LabeledContent("orders.phone") { Text(fmt.phone(phone)) }
                        }
                    }
                    if let start = order.windowStart, let end = order.windowEnd {
                        LabeledContent("orders.window") { Text(JerusalemTime.timeRange(startMinutes: start, endMinutes: end)) }
                    }
                    if let address = order.address {
                        LabeledContent("orders.address") { Text([address, order.city].compactMap { $0 }.joined(separator: ", ")) }
                    }
                }
                Section("orders.items") {
                    ForEach(order.items) { item in
                        HStack {
                            Text(Bidi.ltr("\(item.quantity)×")).monospacedDigit()
                            VStack(alignment: .leading) {
                                Text(item.name)
                                let label = AppLocale.current == .en ? item.optionsLabelEn : item.optionsLabelHe
                                if !label.isEmpty { Text(label).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            Text(fmt.money(item.lineTotalAgorot)).monospacedDigit()
                        }
                    }
                    LabeledContent("orders.total") { Text(fmt.money(order.totalAgorot)).bold() }
                }
                if let note = order.notes ?? order.cardMessage {
                    Section("orders.notes") { Text(note) }
                }
                let moves = OrderFlow.moves(order.status, fulfilment: order.fulfilment)
                if !moves.isEmpty {
                    Section {
                        ForEach(moves, id: \.self) { target in
                            Button {
                                Task { await model.move(order, to: target) }
                            } label: {
                                IconLabel(title: StatusCopy.action(target), symbol: StatusCopy.symbol(target))
                            }
                            .tint(target == .cancelled || target == .noShow ? BrandColor.danger : nil)
                        }
                    }
                }
            }
            .navigationTitle(Text(Bidi.ltr("#\(order.number)")))
            .navigationBarTitleDisplayMode(.inline)
        } else {
            EmptyState(title: "orders.goneTitle", message: "orders.goneBody", symbol: "tray")
        }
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
