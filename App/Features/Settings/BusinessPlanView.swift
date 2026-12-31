import EponaKit
import StoreKit
import SwiftUI

/// Settings → "המסלול של העסק": only for whoever may manage billing, and only once plans are on
/// sale in the app (or this business already pays through the App Store).
struct BusinessPlanLink: View {
    /// Loaded by the settings screen: a section that starts empty never appears, so a `.task` on
    /// it would never run.
    let billing: AppleBillingOut?

    var body: some View {
        if let billing, billing.enabled || billing.paysWith == .apple || billing.secondPayment {
            Section {
                NavigationLink {
                    BusinessPlanScreen()
                } label: {
                    Label("plan.title", icon: "creditcard")
                }
                .accessibilityIdentifier("settings.plan")
            }
        }
    }
}

struct BusinessPlanScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: PlanModel?

    var body: some View {
        Group {
            if let model { BusinessPlanView(model: model) } else { ProgressView() }
        }
        .task {
            if model == nil { model = PlanModel(api: app.api, store: app.plans) }
            await model?.load()
        }
    }
}

struct BusinessPlanView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: PlanModel
    @State private var managing = false

    /// Apple's standard licence agreement, which applies to every app without its own.
    private static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    var body: some View {
        SitePage(title: Text("plan.title")) { SiteSections {
            messages
            if let sub = model.subscription, let billing = model.billing {
                currentSection(sub, billing)
                if model.canBuy {
                    if let units = sub.units { sizeSection(units) } else { offersSection }
                    accountSection(billing)
                    termsSection
                } else if billing.paysWith == .apple || billing.secondPayment {
                    accountSection(billing)
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160).sitePlain()
            }
        } }
        .refreshable { await model.load() }
        .sensoryFeedback(.success, trigger: model.notice) { _, new in new == .bought || new == .restored }
        .manageSubscriptionsSheet(isPresented: $managing)
        .onChange(of: managing) { _, open in
            // Back from Apple's sheet: a plan changed or cancelled there.
            if !open, let business = model.billing?.accountToken {
                Task {
                    await PlanSync.refresh(app.plans, business: business, api: app.api)
                    await model.load()
                }
            }
        }
    }

    // MARK: messages

    @ViewBuilder
    private var messages: some View {
        if let notice = model.notice {
            NoticeBannerText(text: Text(Self.copy(notice))).sitePlain()
        }
        if model.unconfirmed != nil {
            Section {
                Label("plan.unconfirmed", systemImage: "clock.badge.exclamationmark")
                Button("plan.unconfirmed.retry") { Task { await model.retry() } }
                    .buttonStyle(.brandSecondary)
                    .disabled(model.busy != nil)
            }
        } else if let problem = model.problem {
            ProblemBanner(error: problem) { Task { await model.load() } }.sitePlain()
        }
    }

    private static func copy(_ notice: PlanModel.Notice) -> LocalizedStringResource {
        switch notice {
        case .bought: "plan.notice.bought"
        case .pending: "plan.notice.pending"
        case .restored: "plan.notice.restored"
        case .nothingToRestore: "plan.notice.nothing"
        case .termsChanged: "plan.notice.termsChanged"
        }
    }

    // MARK: the plan now

    private func currentSection(_ sub: BusinessSubscriptionOut, _ billing: AppleBillingOut) -> some View {
        Section {
            HStack(spacing: Space.s2) {
                Text(verbatim: sub.plan.name(.current)).font(.display(20, relativeTo: .title3)).foregroundStyle(BrandColor.ink)
                Spacer()
                if sub.status == "trialing" {
                    ToneBadge(text: Text("plan.status.trial"), tone: .info)
                } else if billing.state == "grace" || sub.status == "past_due" {
                    ToneBadge(text: Text("plan.status.pastDue"), tone: .danger)
                } else {
                    ToneBadge(text: Text("plan.status.active"), tone: .success)
                }
            }
            .accessibilityElement(children: .combine)
            if billing.paysWith != .unlimited {
                Text(line(sub, billing)).foregroundStyle(BrandColor.inkMuted)
            }
            if let units = sub.units {
                Text(open(units)).foregroundStyle(BrandColor.inkMuted)
                if model.isShort, let paid = units.paidFor { shortNote(units, paid: paid) }
            }
            if billing.secondPayment {
                Label("plan.secondPayment", icon: "exclamationmark.triangle.fill")
                    .foregroundStyle(BrandColor.danger)
            }
        } header: {
            Text("plan.current")
        }
    }

    private func line(_ sub: BusinessSubscriptionOut, _ billing: AppleBillingOut) -> LocalizedStringResource {
        if sub.status == "trialing", let ends = sub.trialEndsOn {
            if billing.paysWith == .apple {
                return sub.cancelAtPeriodEnd ? "plan.line.ends \(fmt.day(ends))" : "plan.line.firstCharge \(fmt.day(ends))"
            }
            return sub.units == nil ? "plan.line.trial \(fmt.day(ends))" : "plan.line.freeUntil \(fmt.day(ends))"
        }
        switch billing.paysWith {
        case .apple:
            if billing.state == "retry" { return "plan.line.retry" }
            if billing.state == "grace" { return "plan.line.grace \(fmt.day(sub.periodEnd))" }
            if sub.cancelAtPeriodEnd { return "plan.line.ends \(fmt.day(sub.periodEnd))" }
            if let next = sub.units?.nextPaidFor, next != sub.units?.paidFor {
                return "plan.line.size \(fmt.day(sub.periodEnd)) \(fmt.number(Double(next)))"
            }
            if let next = model.nextPlan { return "plan.line.changes \(next.name(.current)) \(fmt.day(sub.periodEnd))" }
            return "plan.line.renews \(fmt.day(sub.periodEnd))"
        case .web, .invoice: return "plan.line.elsewhere"
        default: return "plan.line.free"
        }
    }

    private func open(_ units: PlanUnitsOut) -> LocalizedStringResource {
        let n = fmt.number(Double(units.count))
        return units.unit == .barber ? "plan.size.barbersNow \(n)" : "plan.size.standsNow \(n)"
    }

    private func shortNote(_ units: PlanUnitsOut, paid: Int) -> some View {
        let paid = fmt.number(Double(paid))
        return Label {
            if let until = units.addUntil, units.canAdd {
                Text("plan.size.short \(paid) \(fmt.day(until))")
            } else {
                Text("plan.size.full \(paid)")
            }
        } icon: {
            BrandIcon("info.circle")
        }
        .accessibilityIdentifier("plan.short")
    }

    // MARK: a subscription by stands or barbers

    private func sizeSection(_ units: PlanUnitsOut) -> some View {
        Section {
            if let sizes = model.sizes {
                Stepper(value: $model.size, in: sizes) {
                    let n = fmt.number(Double(model.size))
                    Text(units.unit == .barber ? "plan.size.barbers \(n)" : "plan.size.stands \(n)")
                        .font(.sansSemibold(16)).foregroundStyle(BrandColor.ink)
                }
                .disabled(model.busy != nil)
                .accessibilityIdentifier("plan.size")
                if model.storeFailed {
                    storeFailed
                } else if let offer = model.sizeOffer {
                    sizeRow(offer)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                }
            } else if let top = model.topSize {
                Text("plan.size.above \(fmt.number(Double(top)))")
            }
        } header: {
            Text("plan.size.header")
        } footer: {
            Text("plan.size.footer")
        }
    }

    private func sizeRow(_ offer: PlanModel.SizeOffer) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            // The amount charged stays the most prominent line, also with free days (App Store 3.1.2).
            Text("plan.price.month \(Bidi.ltr(offer.product.displayPrice))")
                .font(.display(24, relativeTo: .title2)).foregroundStyle(BrandColor.ink)
            if offer.product.displayPrice.contains("₪") {  // in Israel the App Store's price has VAT in it
                Text("plan.size.vat").font(.sans(14, relativeTo: .subheadline)).foregroundStyle(BrandColor.inkMuted)
            }
            if let days = offer.freeDays, !offer.current {
                Text("plan.size.free \(fmt.number(Double(days)))")
                    .font(.sans(14, relativeTo: .subheadline))
                    .foregroundStyle(BrandColor.inkMuted)
            }
            if offer.current {
                ToneBadge(text: Text("plan.yours"), tone: .success)
            } else {
                buyButton(offer.id) { await model.buy(offer) }
                    .accessibilityIdentifier("plan.buy.size")
            }
        }
        .padding(.vertical, Space.s1)
    }

    private var storeFailed: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Label("plan.storeFailed", systemImage: "wifi.exclamationmark")
            Button("action.retry") { Task { await model.loadPrices() } }.buttonStyle(.brandSecondary)
        }
    }

    private func buyButton(_ id: String, _ buy: @escaping () async -> Void) -> some View {
        Button {
            Task { await buy() }
        } label: {
            Group {
                if model.busy == id { ProgressView() } else {
                    Text(model.billing?.paysWith == .apple ? LocalizedStringKey("plan.switch") : LocalizedStringKey("plan.subscribe"))
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.brandPrimary)
        .disabled(model.busy != nil || model.unconfirmed != nil)
    }

    // MARK: plans on sale

    private var offersSection: some View {
        Section {
            Picker("plan.interval", selection: $model.interval) {
                Text("plan.monthly").tag(PlanInterval.month)
                Text("plan.yearly").tag(PlanInterval.year)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if model.storeFailed {
                storeFailed
            } else if model.offers.isEmpty {
                ProgressView().frame(maxWidth: .infinity, minHeight: 80)
            }
            ForEach(model.offers) { offer in row(offer) }
        } header: {
            Text("plan.choose")
        }
    }

    private func price(_ amount: String) -> LocalizedStringResource {
        // The App Store's own text, kept in one piece inside a Hebrew line.
        let amount = Bidi.ltr(amount)
        return model.interval == .year ? "plan.price.year \(amount)" : "plan.price.month \(amount)"
    }

    private func row(_ offer: PlanModel.Offer) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Text(verbatim: offer.plan.name(.current)).font(.sansSemibold(16)).foregroundStyle(BrandColor.ink)
                Spacer()
                if offer.plan.mostPopular { ToneBadge(text: Text("plan.popular"), tone: .info) }
            }
            // What is charged, and how often: the most prominent line (App Store 3.1.2).
            Text(price(offer.product.displayPrice))
                .font(.display(24, relativeTo: .title2)).foregroundStyle(BrandColor.ink)
            VStack(alignment: .leading, spacing: 2) {
                if let n = offer.plan.clients { Text("plan.clients \(fmt.number(Double(n)))") }
                if let n = offer.plan.aiCredits { Text("plan.credits \(fmt.number(Double(n)))") }
                if let n = offer.plan.staffSeats { Text("plan.seats \(fmt.number(Double(n)))") }
            }
            .font(.sans(14, relativeTo: .subheadline))
            .foregroundStyle(BrandColor.inkMuted)
            if offer.current {
                ToneBadge(text: Text("plan.yours"), tone: .success)
            } else {
                buyButton(offer.id) { await model.buy(offer) }
                    .accessibilityIdentifier("plan.buy.\(offer.plan.key)")
            }
        }
        .padding(.vertical, Space.s1)
    }

    // MARK: restore, manage, terms

    private func accountSection(_ billing: AppleBillingOut) -> some View {
        Section {
            if billing.paysWith == .apple || billing.secondPayment {
                Button("plan.manage", systemImage: "arrow.up.forward.app") { managing = true }
            }
            Button {
                Task { await model.restore() }
            } label: {
                HStack {
                    Label("plan.restore", icon: "arrow.clockwise")
                    if model.busy == "restore" {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(model.busy != nil)
            .accessibilityIdentifier("plan.restore")
        } footer: {
            if billing.paysWith == .apple || billing.secondPayment { Text("plan.manageHint") }
        }
        .buttonStyle(SiteRowStyle())
    }

    private var termsSection: some View {
        Section {
            Link("plan.terms", destination: Self.terms)
            Link("settings.privacy", destination: app.environment.privacyURL(locale: .current))
        } footer: {
            Text("plan.renewal")
        }
        .buttonStyle(SiteRowStyle())
    }
}
