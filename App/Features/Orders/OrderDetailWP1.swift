import EponaKit
import SwiftUI

// One shop order (the web's `OrdersBoard.tsx` → `OrderSheet`): the customer and when, the
// lines and totals, the staff's internal note, paid at the stall or on delivery, refund
// (managers, after a confirmation; 409 and 502 said plainly), a coordination text to a gift's
// recipient, the moves and the history. Content on solid surfaces; glass on the buttons.

struct OrderDetailScreen: View {
    @Environment(AppModel.self) private var app
    let board: OrdersBoardModel
    let orderID: UUID
    @State private var model: OrderDetailModel?

    var body: some View {
        Group {
            if let model {
                OrderDetailView(model: model)
            } else {
                ProgressView()
            }
        }
        .task {
            if model == nil { model = OrderDetailModel(api: app.api, orderID: orderID, board: board) }
        }
    }
}

struct OrderDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Environment(\.openURL) private var openURL
    @Bindable var model: OrderDetailModel
    @State private var note = ""
    @State private var noteSeeded = false
    @State private var message = ""
    @State private var confirmRefund = false
    @State private var confirmMove: OrderStatus?
    @FocusState private var noteFocused: Bool

    private var caps: Capabilities { app.session.capabilities }
    /// `shop:manage`: the note, refund and the recipient message (the web's `canManage`).
    private var canManage: Bool { caps.isOwner || caps.manageShop }
    /// Paid and moves: `pos:sell` or `shop:manage`.
    private var canSell: Bool { canManage || caps.sell }
    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        Group {
            if let order = model.order {
                content(order)
            } else if model.loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let problem = model.problem {
                List {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .listRowBackground(Color.clear)
                }
            } else {
                EmptyState(title: "orders.goneTitle", message: "orders.goneBody", symbol: "tray")
            }
        }
        .background(Backdrop())
        .task { await model.load() }
        .onChange(of: model.order?.staffNote) { _, fresh in
            if !noteFocused { note = fresh ?? "" }
        }
        .sensoryFeedback(.success, trigger: model.doneCount)
        .sensoryFeedback(.error, trigger: model.problem != nil) { _, new in new }
    }

    @ViewBuilder
    private func content(_ order: ShopOrderOut) -> some View {
        List {
            if let problem = model.problem {
                Section {
                    if model.refundProviderFailed {
                        Label("orders.detail.refundFailed", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(BrandColor.danger)
                    } else {
                        ProblemBanner(error: problem)
                    }
                }
                .listRowBackground(Color.clear)
            }
            Section { badges(order) }
            customerSection(order)
            itemsSection(order)
            noteSection(order)
            paymentSection(order)
            if canManage && OrderActions.canMessageRecipient(order) {
                recipientSection(order)
            }
            movesSection(order)
            historySection(order)
        }
        .scrollContentBackground(.hidden)
        .refreshable { await model.load() }
        .navigationTitle(Text("orders.detail.title \(order.number)"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if !noteSeeded {
                note = order.staffNote ?? ""
                noteSeeded = true
            }
        }
        .confirmationDialog(Text("orders.detail.refundTitle"), isPresented: $confirmRefund, titleVisibility: .visible) {
            Button("orders.detail.refund", role: .destructive) {
                Task { await model.refund() }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("orders.detail.refundConfirm \(fmt.money(order.totalAgorot))")
        }
        .confirmationDialog(
            Text("orders.detail.moveTitle"),
            isPresented: Binding(get: { confirmMove != nil }, set: { if !$0 { confirmMove = nil } }),
            titleVisibility: .visible,
            presenting: confirmMove
        ) { target in
            Button(role: .destructive) {
                Task { await model.move(to: target) }
            } label: {
                Text(StatusCopy.action(target))
            }
            Button("action.cancel", role: .cancel) {}
        } message: { _ in
            Text("orders.detail.moveHint")
        }
    }

    // MARK: sections

    private func badges(_ order: ShopOrderOut) -> some View {
        HStack(spacing: Space.s2) {
            ToneBadge(text: Text(StatusCopy.name(order.status)), tone: statusTone(order.status))
            ToneBadge(text: Text(paymentCopy(order.paymentStatus)), tone: paymentTone(order.paymentStatus))
            if let method = methodCopy(order.paymentMethod) {
                Text(method).font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: 0)
            if order.gift {
                Image(systemName: "gift").foregroundStyle(BrandColor.inkMuted)
                    .accessibilityLabel(Text("orders.gift"))
            }
        }
        .listRowBackground(BrandColor.surfaceRaised)
    }

    @ViewBuilder
    private func customerSection(_ order: ShopOrderOut) -> some View {
        Section {
            LabeledContent("orders.customer") { Text(verbatim: order.customerName) }
            if let phone = order.customerPhone, !phone.isEmpty {
                callRow("orders.phone", phone: phone)
            }
            LabeledContent("orders.detail.when") { Text(verbatim: whenText(order)) }
            LabeledContent("orders.detail.fulfilment") {
                Label(order.fulfilment == "delivery" ? LocalizedStringKey("orders.delivery") : LocalizedStringKey("orders.pickup"),
                      systemImage: order.fulfilment == "delivery" ? "box.truck" : "bag")
            }
            if let place = order.placeName(locale: locale) {
                LabeledContent("orders.detail.place") { Text(verbatim: place) }
            }
            if let address = order.address, !address.isEmpty {
                LabeledContent("orders.address") {
                    Text(verbatim: [address, order.city].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
                        .multilineTextAlignment(.trailing)
                }
            }
            if order.gift {
                if let name = order.recipientName, !name.isEmpty {
                    LabeledContent("orders.detail.recipient") { Text(verbatim: name) }
                }
                if let phone = order.recipientPhone, !phone.isEmpty {
                    callRow("orders.detail.recipientPhone", phone: phone)
                }
                if let card = order.cardMessage, !card.isEmpty {
                    VStack(alignment: .leading, spacing: Space.s1) {
                        Text("orders.detail.card").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        Text(verbatim: card)
                    }
                }
            }
            if let notes = order.notes, !notes.isEmpty {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("orders.notes").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    Text(verbatim: notes)
                }
            }
        }
        .listRowBackground(BrandColor.surfaceRaised)
    }

    private func callRow(_ title: LocalizedStringKey, phone: String) -> some View {
        Button {
            if let url = URL(string: "tel:\(phone)") { openURL(url) }
        } label: {
            LabeledContent(title) {
                Label(fmt.phone(phone), systemImage: "phone").labelStyle(.titleAndIcon)
            }
        }
        .accessibilityHint(Text("orders.detail.callHint"))
    }

    @ViewBuilder
    private func itemsSection(_ order: ShopOrderOut) -> some View {
        Section("orders.items") {
            ForEach(order.items) { item in
                itemRow(item)
            }
            if let subtotal = order.subtotalAgorot, subtotal != order.totalAgorot {
                LabeledContent("orders.detail.subtotal") { Text(fmt.money(subtotal)).monospacedDigit() }
            }
            if let fee = order.deliveryFeeAgorot, fee > 0 {
                LabeledContent("orders.detail.deliveryFee") { Text(fmt.money(fee)).monospacedDigit() }
            }
            if let discount = order.discountAgorot, discount > 0 {
                LabeledContent("orders.detail.discount") { Text(fmt.signedMoney(-discount)).monospacedDigit() }
            }
            LabeledContent("orders.total") { Text(fmt.money(order.totalAgorot)).bold().monospacedDigit() }
        }
        .listRowBackground(BrandColor.surfaceRaised)
    }

    private func itemRow(_ item: ShopOrderItemOut) -> some View {
        let label = AppLocale.current == .en ? item.optionsLabelEn : item.optionsLabelHe
        return HStack(alignment: .top) {
            Text(Bidi.ltr("\(item.quantity)×")).monospacedDigit()
            VStack(alignment: .leading) {
                Text(verbatim: item.name)
                if !label.isEmpty {
                    Text(verbatim: label).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Spacer()
            Text(fmt.money(item.lineTotalAgorot)).monospacedDigit()
        }
    }

    @ViewBuilder
    private func noteSection(_ order: ShopOrderOut) -> some View {
        Section {
            TextField("orders.detail.notePlaceholder", text: $note, axis: .vertical)
                .lineLimit(2...6)
                .focused($noteFocused)
                .disabled(!canManage)
            if canManage && OrderActions.notePatch(original: order.staffNote, edited: note) != nil {
                Button {
                    noteFocused = false
                    Task { await model.saveNote(note) }
                } label: {
                    if model.running == .note {
                        ProgressView()
                    } else {
                        Label("orders.detail.saveNote", systemImage: "checkmark")
                    }
                }
                .buttonStyle(.glass)
                .disabled(model.running != nil)
            }
        } header: {
            Text("orders.detail.staffNote")
        } footer: {
            Text("orders.detail.staffNoteHint")
        }
        .listRowBackground(BrandColor.surfaceRaised)
    }

    @ViewBuilder
    private func paymentSection(_ order: ShopOrderOut) -> some View {
        let showPaid = canSell && OrderActions.canMarkPaid(order)
        let showRefund = canManage && OrderActions.canRefund(order)
        if showPaid || showRefund {
            Section {
                if showPaid {
                    ForEach(OrderActions.paidMethods, id: \.self) { method in
                        Button {
                            Task { await model.markPaid(method) }
                        } label: {
                            HStack {
                                Label {
                                    Text("orders.detail.paidWith \(String(localized: PayCopy.name(method)))")
                                } icon: {
                                    Image(systemName: PayCopy.symbol(method))
                                }
                                Spacer()
                                if model.running == .paid { ProgressView() }
                            }
                        }
                        .disabled(model.running != nil)
                    }
                }
                if showRefund {
                    Button(role: .destructive) {
                        confirmRefund = true
                    } label: {
                        HStack {
                            Label("orders.detail.refund", systemImage: "arrow.uturn.backward.circle")
                            Spacer()
                            if model.running == .refund { ProgressView() }
                        }
                    }
                    .disabled(model.running != nil)
                }
            } header: {
                Text("orders.detail.payment")
            } footer: {
                if showPaid { Text("orders.detail.paidHint") }
            }
            .listRowBackground(BrandColor.surfaceRaised)
        }
    }

    @ViewBuilder
    private func recipientSection(_ order: ShopOrderOut) -> some View {
        Section {
            TextField("orders.detail.message", text: $message, axis: .vertical)
                .lineLimit(2...5)
            HStack {
                Text(verbatim: "\(message.count)/\(OrderActions.messageLimit)")
                    .font(.caption).monospacedDigit()
                    .foregroundStyle(message.count > OrderActions.messageLimit ? BrandColor.danger : BrandColor.inkMuted)
                Spacer()
                Button {
                    Task {
                        if await model.sendMessage(message) { message = "" }
                    }
                } label: {
                    if model.running == .message {
                        ProgressView()
                    } else {
                        Label("orders.detail.send", systemImage: "paperplane")
                    }
                }
                .buttonStyle(.glassProminent)
                .disabled(OrderActions.message(message) == nil || model.running != nil)
            }
            if model.done == .message {
                Label("orders.detail.sent", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(BrandColor.success)
            }
        } header: {
            Text("orders.detail.recipientMessage")
        } footer: {
            Text("orders.detail.recipientMessageHint")
        }
        .listRowBackground(BrandColor.surfaceRaised)
    }

    @ViewBuilder
    private func movesSection(_ order: ShopOrderOut) -> some View {
        let moves = canSell ? OrderFlow.moves(order.status, fulfilment: order.fulfilment) : []
        if !moves.isEmpty {
            Section("orders.detail.moveTo") {
                ForEach(moves, id: \.self) { target in
                    Button(role: isDestructive(target) ? .destructive : nil) {
                        if isDestructive(target) {
                            confirmMove = target
                        } else {
                            Task { await model.move(to: target) }
                        }
                    } label: {
                        IconLabel(title: StatusCopy.action(target), symbol: StatusCopy.symbol(target))
                    }
                    .disabled(model.running != nil)
                }
            }
            .listRowBackground(BrandColor.surfaceRaised)
        }
    }

    @ViewBuilder
    private func historySection(_ order: ShopOrderOut) -> some View {
        let events = OrderActions.timeline(order)
        if !events.isEmpty {
            Section("orders.detail.history") {
                ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                    HStack(alignment: .firstTextBaseline) {
                        Text(eventCopy(event)).font(.subheadline)
                        if let who = event.workerName, !who.isEmpty {
                            Text(verbatim: "· \(who)").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                        }
                        Spacer()
                        Text(verbatim: fmt.dateTime(event.at)).font(.caption).monospacedDigit()
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .listRowBackground(BrandColor.surfaceRaised)
        }
    }

    // MARK: copy

    private func isDestructive(_ s: OrderStatus) -> Bool { s == .cancelled || s == .noShow }

    private func whenText(_ order: ShopOrderOut) -> String {
        let day = fmt.longDay(order.fulfilDate)
        guard let start = order.windowStart, let end = order.windowEnd else { return day }
        return day + " " + JerusalemTime.timeRange(startMinutes: start, endMinutes: end)
    }

    private func paymentCopy(_ status: String) -> LocalizedStringResource {
        switch status {
        case "paid": "orders.detail.paid"
        case "refunded": "orders.detail.refunded"
        default: "orders.unpaid"
        }
    }

    private func paymentTone(_ status: String) -> Tone {
        switch status {
        case "paid": .success
        case "refunded": .neutral
        default: .warning
        }
    }

    private func statusTone(_ s: OrderStatus) -> Tone {
        switch s {
        case .cancelled, .noShow: .danger
        case .completed: .success
        case .ready, .outForDelivery: .info
        default: .neutral
        }
    }

    private func methodCopy(_ method: String?) -> LocalizedStringResource? {
        guard let method else { return nil }
        if let m = PayMethod(rawValue: method) { return PayCopy.name(m) }
        if method == "online" { return "orders.detail.methodOnline" }
        return nil
    }

    private func eventCopy(_ e: ShopOrderEventOut) -> LocalizedStringResource {
        switch e.kind {
        case "paid": return "orders.detail.event.paid"
        case "refunded": return "orders.detail.event.refunded"
        case "recipient_message": return "orders.detail.event.message"
        default:
            if let raw = e.status, let s = OrderStatus(rawValue: raw) { return StatusCopy.name(s) }
            return "status.unknown"
        }
    }
}
