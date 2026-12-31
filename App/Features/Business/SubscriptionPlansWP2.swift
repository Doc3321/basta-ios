import EponaKit
import SwiftUI

// Subscription plans (web `commerce/SubscriptionsScreen.tsx` → plans and `PlanDialog`): the
// plans with price, frequency, day and subscribers; create, edit, switch off, archive; and
// "create orders now" (`POST /v1/subscriptions/run`).

enum PlanCopy {
    static func frequency(_ f: SubFrequency) -> LocalizedStringResource {
        switch f {
        case .weekly, .unknown: "subscriptions.weekly"
        case .biweekly: "subscriptions.biweekly"
        case .monthly: "subscriptions.monthly"
        }
    }

    static func fulfilment(_ f: SubFulfilment) -> LocalizedStringResource {
        switch f {
        case .both, .unknown: "subscriptions.plan.fulfilment.both"
        case .pickup: "subscriptions.plan.fulfilment.pickup"
        case .delivery: "subscriptions.plan.fulfilment.delivery"
        }
    }

    static func mode(_ m: SubPaymentMode) -> LocalizedStringResource {
        switch m {
        case .online, .unknown: "subscriptions.plan.mode.online"
        case .onDelivery: "subscriptions.plan.mode.onDelivery"
        case .invoice: "subscriptions.plan.mode.invoice"
        }
    }

    static func weekday(_ d: Int) -> LocalizedStringResource {
        switch d {
        case 0: "subscriptions.plan.day.0"
        case 1: "subscriptions.plan.day.1"
        case 2: "subscriptions.plan.day.2"
        case 3: "subscriptions.plan.day.3"
        case 4: "subscriptions.plan.day.4"
        case 5: "subscriptions.plan.day.5"
        default: "subscriptions.plan.day.6"
        }
    }
}

/// The plans section of the subscriptions screen.
struct SubscriptionPlansSection: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.locale) private var locale
    let model: SubscriptionsModel
    let canManage: Bool
    let edit: (SubPlanOut?) -> Void
    @State private var archiving: SubPlanOut?

    private var code: String { locale.language.languageCode?.identifier ?? "he" }

    var body: some View {
        Section {
            if model.plansLoaded && model.plans.isEmpty {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("subscriptions.plan.empty").font(.body.weight(.semibold))
                    Text("subscriptions.plan.emptyBody").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            ForEach(model.plans) { plan in
                Button {
                    if canManage { edit(plan) }
                } label: {
                    row(plan)
                }
                .buttonStyle(.plain)
                .opacity(model.busy.contains(plan.id) ? 0.5 : 1)
                .swipeActions {
                    if canManage {
                        Button(role: .destructive) { archiving = plan } label: {
                            IconLabel(title: "subscriptions.plan.archive", symbol: "archivebox")
                        }
                    }
                }
            }
            if canManage {
                Button { edit(nil) } label: { IconLabel(title: "subscriptions.plan.new", symbol: "plus") }
            }
        } header: {
            Text("subscriptions.plan.title")
        }
        .confirmationDialog(
            Text("subscriptions.plan.archiveTitle"),
            isPresented: Binding(get: { archiving != nil }, set: { if !$0 { archiving = nil } }),
            titleVisibility: .visible, presenting: archiving
        ) { plan in
            Button("subscriptions.plan.archive", role: .destructive) { Task { await model.archivePlan(plan) } }
            Button("action.cancel", role: .cancel) {}
        } message: { _ in
            Text("subscriptions.plan.archiveBody")
        }
    }

    private func row(_ plan: SubPlanOut) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.s2) {
                    Text(plan.name(locale: code)).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                    if plan.corporate == true { ToneBadge(text: Text("subscriptions.plan.corporate"), tone: .info) }
                    if plan.active == false { ToneBadge(text: Text("subscriptions.plan.off"), tone: .neutral) }
                }
                Text(code == "en" ? plan.itemsLabelEn : plan.itemsLabelHe).font(.caption).foregroundStyle(BrandColor.inkMuted)
                HStack(spacing: Space.s1) {
                    Text(PlanCopy.frequency(plan.frequency ?? .weekly))
                    Text(verbatim: "·")
                    Text(PlanCopy.weekday(plan.weekday))
                    Text(verbatim: "·")
                    Text("subscriptions.plan.subscribers \(plan.subscribers)")
                }
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(fmt.money(plan.priceAgorot)).monospacedDigit().foregroundStyle(BrandColor.ink)
                if plan.listPriceAgorot > plan.priceAgorot {
                    Text(fmt.money(plan.listPriceAgorot)).font(.caption).strikethrough().monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Create or edit a plan: names, description, the product with its options, quantity,
/// frequency and day, how it arrives, the price per delivery, ways to pay, business plan, on/off.
struct SubscriptionPlanSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    let model: SubscriptionsModel
    let plan: SubPlanOut?
    @State private var nameHe = ""
    @State private var nameEn = ""
    @State private var descriptionHe = ""
    @State private var productId: UUID?
    @State private var quantity = 1
    @State private var options: [String: [String]] = [:]
    @State private var frequency: SubFrequency = .weekly
    @State private var weekday = 5
    @State private var fulfilment: SubFulfilment = .both
    @State private var price = ""
    @State private var modes: Set<SubPaymentMode> = [.online, .onDelivery]
    @State private var corporate = false
    @State private var active = true
    @State private var showErrors = false

    private var code: String { locale.language.languageCode?.identifier ?? "he" }
    private var product: WP2CatalogProduct? { model.products.first { $0.id == productId } }
    private var priceAgorot: Int? { Money.parse(price) }
    private var valid: Bool {
        !nameHe.trimmingCharacters(in: .whitespaces).isEmpty && productId != nil && (priceAgorot ?? -1) >= 0 && !price.isEmpty
    }

    var body: some View {
        Form {
            Section {
                TextField("subscriptions.plan.name", text: $nameHe, prompt: Text("subscriptions.plan.namePlaceholder"))
                TextField("subscriptions.plan.nameEn", text: $nameEn)
                    .environment(\.layoutDirection, .leftToRight)
                TextField("subscriptions.plan.description", text: $descriptionHe, axis: .vertical).lineLimit(1...4)
            } footer: {
                if showErrors && nameHe.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("subscriptions.plan.errorName").foregroundStyle(BrandColor.danger)
                }
            }
            productSection
            Section {
                Picker("subscriptions.plan.frequency", selection: $frequency) {
                    ForEach([SubFrequency.weekly, .biweekly, .monthly], id: \.self) { f in Text(PlanCopy.frequency(f)).tag(f) }
                }
                Picker("subscriptions.plan.weekday", selection: $weekday) {
                    ForEach(0..<7, id: \.self) { d in Text(PlanCopy.weekday(d)).tag(d) }
                }
                Picker("subscriptions.plan.fulfilment", selection: $fulfilment) {
                    ForEach([SubFulfilment.both, .pickup, .delivery], id: \.self) { f in Text(PlanCopy.fulfilment(f)).tag(f) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                TextField("subscriptions.plan.price", text: $price)
                    .keyboardType(.decimalPad)
                    .ltrInput(.leading)
                    .monospacedDigit()
            } footer: {
                if showErrors && priceAgorot == nil {
                    Text("subscriptions.plan.errorPrice").foregroundStyle(BrandColor.danger)
                } else {
                    Text("subscriptions.plan.priceHint")
                }
            }
            Section("subscriptions.plan.modes") {
                ForEach([SubPaymentMode.online, .onDelivery, .invoice], id: \.self) { m in
                    Toggle(isOn: Binding(
                        get: { modes.contains(m) },
                        set: { on in if on { modes.insert(m) } else { modes.remove(m) } })) {
                        Text(PlanCopy.mode(m))
                    }
                }
            }
            Section {
                Toggle(isOn: $corporate) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("subscriptions.plan.corporatePlan")
                        Text("subscriptions.plan.corporateHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                }
                if plan != nil {
                    Toggle("subscriptions.plan.active", isOn: $active)
                }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
        }
        .siteGround()
        .navigationTitle(plan == nil ? Text("subscriptions.plan.new") : Text("subscriptions.plan.edit"))
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(model.savingPlan)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await save() }
                } label: {
                    if model.savingPlan { ProgressView() } else { Text("action.save") }
                }
                .disabled(model.savingPlan)
            }
        }
        .task {
            fill()
            await model.loadProducts()
        }
    }

    private var productSection: some View {
        Section {
            Picker("subscriptions.plan.product", selection: Binding(
                get: { productId },
                set: { id in
                    productId = id
                    options = [:]
                })) {
                Text("subscriptions.plan.chooseProduct").tag(UUID?.none)
                ForEach(model.products) { p in Text(p.name(locale: code)).tag(UUID?.some(p.id)) }
            }
            Stepper(value: $quantity, in: 1...100) {
                Text("subscriptions.plan.quantity \(quantity)")
            }
            ForEach(product?.options ?? []) { group in
                Picker(group.name(locale: code), selection: Binding(
                    get: { options[group.key]?.first ?? "" },
                    set: { key in options[group.key] = key.isEmpty ? [] : [key] })) {
                    Text("subscriptions.plan.chooseOption").tag("")
                    ForEach(group.choices) { c in Text(c.name(locale: code)).tag(c.key) }
                }
            }
        } footer: {
            if showErrors && productId == nil {
                Text("subscriptions.plan.errorProduct").foregroundStyle(BrandColor.danger)
            }
        }
    }

    private func fill() {
        guard let plan, nameHe.isEmpty else { return }
        nameHe = plan.nameHe
        nameEn = plan.nameEn ?? ""
        descriptionHe = plan.descriptionHe ?? ""
        if let first = plan.items.first {
            productId = first.productId
            quantity = max(1, first.quantity ?? 1)
            options = first.choices
        }
        frequency = plan.frequency == .unknown ? .weekly : (plan.frequency ?? .weekly)
        weekday = plan.weekday
        fulfilment = plan.fulfilment == .unknown ? .both : (plan.fulfilment ?? .both)
        price = MoneyInput.text(plan.priceAgorot)
        modes = Set((plan.paymentModes ?? [.online, .onDelivery]).filter { $0 != .unknown })
        corporate = plan.corporate ?? false
        active = plan.active ?? true
    }

    private func save() async {
        guard valid, let productId, let cents = priceAgorot else {
            showErrors = true
            return
        }
        let item = SubPlanItemIn(productId: productId, quantity: quantity, options: options.filter { !$0.value.isEmpty })
        var body = SubPlanIn(nameHe: String(nameHe.trimmingCharacters(in: .whitespaces).prefix(120)), items: [item], priceAgorot: cents, weekday: weekday)
        body.nameEn = String(nameEn.trimmingCharacters(in: .whitespaces).prefix(120))
        body.descriptionHe = MoneyInput.clean(String(descriptionHe.prefix(1000)))
        body.frequency = frequency
        body.fulfilment = fulfilment
        body.corporate = corporate
        body.paymentModes = [SubPaymentMode.online, .onDelivery, .invoice].filter { modes.contains($0) }
        body.active = plan == nil ? true : active
        body.position = plan?.position ?? 0
        body.locationId = plan?.locationId
        body.slotId = plan?.slotId
        body.descriptionEn = plan?.descriptionEn
        if await model.savePlan(body, plan: plan?.id) { dismiss() }
    }
}
