import EponaKit
import SwiftUI

// WhatsApp ordering's settings and simulator (web `commerce/WaOrderingScreen.tsx`): confirm by
// "yes", new customers, and "try it": a message as a customer would write it → the reply they'd
// get, with what was understood (prices, stock and times from the shop; nothing is saved; each
// try is one AI call from the business's credits).

/// The two extra switches under "take orders over WhatsApp".
struct WaSettingsRows: View {
    let model: WaOrderingModel
    let canManage: Bool

    var body: some View {
        Toggle(isOn: Binding(get: { model.settings?.waConfirmByReply ?? false }, set: { v in Task { await model.setConfirmByReply(v) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("waOrders.settings.confirmByReply")
                Text("waOrders.settings.confirmByReplyHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .disabled(!canManage || model.saving || model.settings == nil)
        Toggle(isOn: Binding(get: { model.settings?.waNewCustomers ?? false }, set: { v in Task { await model.setNewCustomers(v) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("waOrders.settings.newCustomers")
                if model.settings?.ownNumber == true {
                    Text("waOrders.settings.newCustomersHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
                } else {
                    Text("waOrders.settings.newCustomersNoNumber").font(.caption).foregroundStyle(BrandColor.warning)
                }
            }
        }
        .disabled(!canManage || model.saving || model.settings == nil)
    }
}

/// "How it works", four steps.
struct WaHowSection: View {
    var body: some View {
        Section("waOrders.how.title") {
            Label("waOrders.how.step1", systemImage: "1.circle")
            Label("waOrders.how.step2", systemImage: "2.circle")
            Label("waOrders.how.step3", systemImage: "3.circle")
            Label("waOrders.how.step4", systemImage: "4.circle")
        }
        .font(.subheadline)
    }
}

/// The simulator: the chat, the composer, three examples, and what was understood.
struct WaSimulatorSection: View {
    @Environment(\.fmt) private var fmt
    let model: WaOrderingModel
    let canManage: Bool
    @State private var text = ""

    private static let examples: [LocalizedStringResource] = ["waOrders.sim.example1", "waOrders.sim.example2", "waOrders.sim.example3"]

    var body: some View {
        Section {
            chat
            composer
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: Space.s2) {
                    HStack(spacing: Space.s2) {
                        ForEach(Array(Self.examples.enumerated()), id: \.offset) { _, example in
                            Button {
                                send(String(localized: example))
                            } label: {
                                Text(example).font(.caption).lineLimit(1).padding(.horizontal, Space.s3).padding(.vertical, Space.s2)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .disabled(!canManage || model.simulating)
                        }
                    }
                    .padding(.vertical, Space.s1)
                }
            }
            .listRowInsets(EdgeInsets(top: 0, leading: Space.s3, bottom: 0, trailing: Space.s3))
        } header: {
            Text("waOrders.sim.title")
        } footer: {
            Text("waOrders.sim.charge")
        }
        if let last = model.last { WaParsedSection(result: last) }
    }

    private var chat: some View {
        VStack(spacing: Space.s2) {
            HStack(spacing: Space.s1) {
                Image(systemName: "message.fill").foregroundStyle(BrandColor.meadow)
                Text("waOrders.sim.chat").font(.caption.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                Spacer()
                if !model.chat.isEmpty {
                    Button("waOrders.sim.clear") { model.clearChat() }
                        .font(.caption)
                        .buttonStyle(.borderless)
                }
            }
            if model.chat.isEmpty {
                Text("waOrders.sim.empty")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            ForEach(model.chat) { line in bubble(line) }
            if model.simulating {
                HStack {
                    ProgressView().controlSize(.small)
                    Spacer()
                }
            }
        }
        .padding(.vertical, Space.s1)
        .accessibilityElement(children: .contain)
    }

    private func bubble(_ line: WaChatLine) -> some View {
        HStack {
            if line.fromCustomer { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(line.text)
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.ink)
                    .textSelection(.enabled)
                if !line.buttons.isEmpty {
                    HStack(spacing: Space.s1) {
                        ForEach(line.buttons, id: \.self) { b in
                            Text(b)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, Space.s2)
                                .padding(.vertical, 4)
                                .background(BrandColor.surfaceRaised, in: .capsule)
                                .foregroundStyle(BrandColor.info)
                        }
                    }
                }
            }
            .padding(Space.s3)
            .background(line.fromCustomer ? BrandColor.meadowSoft : BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
            if !line.fromCustomer { Spacer(minLength: 40) }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: Space.s2) {
            TextField("waOrders.sim.placeholder", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .disabled(!canManage)
            Button {
                send(text)
            } label: {
                Image(systemName: "paperplane.fill").frame(width: 44, height: 44)
            }
            .buttonStyle(.glassProminent)
            .disabled(!canManage || model.simulating || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel(Text("waOrders.sim.send"))
        }
    }

    private func send(_ message: String) {
        let notOrder = String(localized: "waOrders.sim.notOrder")
        Task {
            if await model.simulate(message, notOrder: notOrder) { text = "" }
        }
    }
}

/// "מה המערכת הבינה": the outcome, the items as read, when, pickup/delivery, the card, the
/// priced lines and the total.
private struct WaParsedSection: View {
    @Environment(\.fmt) private var fmt
    let result: WaSimulateOut

    var body: some View {
        Section {
            ToneBadge(text: Text(Self.outcome(result.outcome)), tone: result.outcome == "ready" ? .success : .warning)
            ForEach(Array(result.parsed.items.enumerated()), id: \.offset) { _, item in
                LabeledContent("waOrders.sim.phrase") {
                    Text(verbatim: "\(item.quantity) × " + item.phrase + (item.options.isEmpty ? "" : " (" + item.options.joined(separator: ", ") + ")"))
                }
            }
            if let day = result.day {
                LabeledContent("waOrders.sim.when") { Text(whenText(day)) }
            }
            if let f = result.fulfilment {
                LabeledContent(f == "delivery" ? LocalizedStringKey("waOrders.sim.delivery") : LocalizedStringKey("waOrders.sim.pickup")) { Text(result.place) }
            }
            if !result.cardMessage.isEmpty {
                LabeledContent("waOrders.sim.card") { Text(verbatim: "“" + result.cardMessage + "”") }
            }
            ForEach(Array(result.lines.enumerated()), id: \.offset) { _, line in
                HStack {
                    Text(verbatim: "\(line.quantity) × " + line.name + (line.optionsLabel.isEmpty ? "" : " · " + line.optionsLabel))
                    Spacer()
                    Text(fmt.money(line.lineTotalAgorot)).monospacedDigit()
                }
                .font(.subheadline)
            }
            if result.deliveryFeeAgorot > 0 {
                HStack {
                    Text("waOrders.sim.deliveryFee")
                    Spacer()
                    Text(fmt.money(result.deliveryFeeAgorot)).monospacedDigit()
                }
                .font(.subheadline)
            }
            if !result.lines.isEmpty {
                HStack {
                    Text("waOrders.sim.total").font(.headline)
                    Spacer()
                    Text(fmt.money(result.totalAgorot)).font(.headline).monospacedDigit()
                }
            }
        } header: {
            Text("waOrders.sim.parsedTitle")
        } footer: {
            Text("waOrders.sim.parsedNote")
        }
    }

    private func whenText(_ day: LocalDate) -> String {
        guard let start = result.windowStart, let end = result.windowEnd else { return fmt.day(day) }
        return fmt.day(day) + " · " + JerusalemTime.timeRange(startMinutes: start, endMinutes: end)
    }

    static func outcome(_ o: String) -> LocalizedStringResource {
        switch o {
        case "ready": "waOrders.sim.outcome.ready"
        case "ask": "waOrders.sim.outcome.ask"
        case "refuse": "waOrders.sim.outcome.refuse"
        case "handoff": "waOrders.sim.outcome.handoff"
        default: "waOrders.sim.outcome.notOrder"
        }
    }
}
