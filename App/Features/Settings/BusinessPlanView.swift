import EponaKit
import StoreKit
import SwiftUI

/// Settings → "המסלול של העסק": only for whoever may manage billing, and only once plans are on
/// sale in the app (or this business already pays through the App Store).
struct BusinessPlanLink: View {
    @Environment(AppModel.self) private var app
    @State private var billing: AppleBillingOut?

    var body: some View {
        if app.session.capabilities.managePlan {
            Section {
                if let billing, billing.enabled || billing.paysWith == .apple || billing.secondPayment {
                    NavigationLink {
                        BusinessPlanScreen()
                    } label: {
                        Label("plan.title", systemImage: "creditcard")
                    }
                    .accessibilityIdentifier("settings.plan")
                }
            }
            .task { billing = try? await app.api.send(API.getAppleBilling()) }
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
        .navigationTitle(Text("plan.title"))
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
        Form {
            messages
            if let sub = model.subscription, let billing = model.billing {
                currentSection(sub, billing)
                if model.canBuy {
                    offersSection
                    accountSection(billing)
                    termsSection
                } else if billing.paysWith == .apple || billing.secondPayment {
                    accountSection(billing)
                }
            } else if model.problem == nil {
                Section { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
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
            Section { NoticeBannerText(text: Text(Self.copy(notice))) }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
        }
        if model.unconfirmed != nil {
            Section {
                Label("plan.unconfirmed", systemImage: "clock.badge.exclamationmark")
                Button("plan.unconfirmed.retry") { Task { await model.retry() } }
                    .disabled(model.busy != nil)
            }
        } else if let problem = model.problem {
            Section { ProblemBanner(error: problem) { Task { await model.load() } } }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
        }
    }

    private static func copy(_ notice: PlanModel.Notice) -> LocalizedStringResource {
        switch notice {
        case .bought: "plan.notice.bought"
        case .pending: "plan.notice.pending"
        case .restored: "plan.notice.restored"
        case .nothingToRestore: "plan.notice.nothing"
        }
    }

    // MARK: the plan now

    private func currentSection(_ sub: BusinessSubscriptionOut, _ billing: AppleBillingOut) -> some View {
        Section {
            HStack(spacing: Space.s2) {
                Text(verbatim: sub.plan.name(.current)).font(.title3.weight(.semibold))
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
            if billing.secondPayment {
                Label("plan.secondPayment", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(BrandColor.danger)
            }
        } header: {
            Text("plan.current")
        }
    }

    private func line(_ sub: BusinessSubscriptionOut, _ billing: AppleBillingOut) -> LocalizedStringResource {
        if sub.status == "trialing", let ends = sub.trialEndsOn { return "plan.line.trial \(fmt.day(ends))" }
        switch billing.paysWith {
        case .apple:
            if billing.state == "retry" { return "plan.line.retry" }
            if billing.state == "grace" { return "plan.line.grace \(fmt.day(sub.periodEnd))" }
            if sub.cancelAtPeriodEnd { return "plan.line.ends \(fmt.day(sub.periodEnd))" }
            if let next = model.nextPlan { return "plan.line.changes \(next.name(.current)) \(fmt.day(sub.periodEnd))" }
            return "plan.line.renews \(fmt.day(sub.periodEnd))"
        case .web, .invoice: return "plan.line.elsewhere"
        default: return "plan.line.free"
        }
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
                VStack(alignment: .leading, spacing: Space.s2) {
                    Label("plan.storeFailed", systemImage: "wifi.exclamationmark")
                    Button("action.retry") { Task { await model.loadPrices() } }
                }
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
                Text(verbatim: offer.plan.name(.current)).font(.headline)
                Spacer()
                if offer.plan.mostPopular { ToneBadge(text: Text("plan.popular"), tone: .info) }
            }
            // What is charged, and how often: the most prominent line (App Store 3.1.2).
            Text(price(offer.product.displayPrice))
                .font(.title2.weight(.bold))
            VStack(alignment: .leading, spacing: 2) {
                if let n = offer.plan.clients { Text("plan.clients \(fmt.number(Double(n)))") }
                if let n = offer.plan.aiCredits { Text("plan.credits \(fmt.number(Double(n)))") }
                if let n = offer.plan.staffSeats { Text("plan.seats \(fmt.number(Double(n)))") }
            }
            .font(.subheadline)
            .foregroundStyle(BrandColor.inkMuted)
            if offer.current {
                ToneBadge(text: Text("plan.yours"), tone: .success)
            } else {
                Button {
                    Task { await model.buy(offer) }
                } label: {
                    Group {
                        if model.busy == offer.id { ProgressView() } else {
                            Text(model.billing?.paysWith == .apple ? LocalizedStringKey("plan.switch") : LocalizedStringKey("plan.subscribe"))
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glassProminent)
                .disabled(model.busy != nil || model.unconfirmed != nil)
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
                    Label("plan.restore", systemImage: "arrow.clockwise")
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
    }

    private var termsSection: some View {
        Section {
            Link("plan.terms", destination: Self.terms)
            Link("settings.privacy", destination: app.environment.privacyURL(locale: .current))
        } footer: {
            Text("plan.renewal")
        }
    }
}
