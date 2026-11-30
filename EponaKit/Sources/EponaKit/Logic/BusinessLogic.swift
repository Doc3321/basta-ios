import Foundation

// Pure rules behind the Business hub screens: which entries a person sees, status tones, the
// quote board's moves (mirroring `quotes/logic.py::MOVES`), the quick-message templates, the
// rules' main threshold, and the factor percentages. Unit-tested in `BusinessLogicTests`.

// MARK: the hub

public enum HubSection: String, CaseIterable, Sendable, Hashable {
    case sales, operations, marketing, finance, team
}

/// Every screen the More tab's Business sections can open.
public enum HubEntry: String, CaseIterable, Sendable, Hashable, Identifiable {
    case quotes, subscriptions, giftCards, waOrdering, preorders
    case transfers, supplySplit, factors, rules, stallToday
    case menu, stock, stands, markdowns, ordering, supplierOrder, decisions
    case broadcasts, campaigns, reach
    case profit, discounts, dayEnd, accountant, invoices, exports, audit
    /// The settings screens: הגדרות דוכנים (`ops:manage`) and the stand payment settings
    /// (`payments:manage`: photo rules, the Bit/PayBox receiving numbers).
    case opsSettings, proofSettings
    /// The shop's back room (the web's `/shop/*` tabs): the delivery run, the production list,
    /// clock shifts, the workers' sales report and the ready-made products.
    case deliveries, production, shopShifts, shopWorkers, shopSetup
    /// "מוצרים" (`/shop/catalog`): every product with the full product sheet.
    case catalog
    /// The payments ledger (`/payments`), the stands comparison (`/chain/compare`) and the office
    /// team (`/settings/staff`).
    case payments, compare, staff

    public var id: String { rawValue }

    public var section: HubSection {
        switch self {
        case .deliveries, .production, .shopShifts, .shopWorkers, .shopSetup, .catalog: .operations
        case .quotes, .subscriptions, .giftCards, .waOrdering, .preorders: .sales
        case .transfers, .supplySplit, .factors, .rules, .stallToday: .operations
        case .menu, .stock, .stands, .markdowns, .ordering, .supplierOrder, .decisions: .operations
        case .broadcasts, .campaigns, .reach: .marketing
        case .profit, .discounts, .dayEnd, .accountant, .invoices, .exports, .audit: .finance
        case .opsSettings: .operations
        case .proofSettings: .finance
        case .payments: .finance
        case .compare: .operations
        case .staff: .team
        }
    }

    /// The catalog features (`hub/catalog.py`) that switch the screen on; any one is enough.
    /// Mirrors the web office nav (`components/office/nav.ts`).
    public var features: [String] {
        switch self {
        case .quotes: ["quotes"]
        case .subscriptions: ["subscriptions"]
        case .giftCards: ["gift_cards"]
        case .waOrdering: ["wa_ordering"]
        case .transfers, .supplySplit, .rules, .exports, .audit: ["chain"]
        case .factors: ["forecast", "chain"]
        case .stallToday: ["stall_location"]
        case .menu, .stock: ["pos", "shop"]
        case .stands: ["pos", "shop", "chain"]
        // The stand layout's "מחשבון רווח" (the web shows it when the till is on).
        case .profit: ["pos"]
        // Owner insights and the stand QR cards: businesses with the till (the web's More).
        case .supplierOrder, .dayEnd, .accountant, .reach: ["pos"]
        // "כמה סה״כ הנחות": discounts are given at the till.
        case .discounts: ["pos"]
        // Pre-orders are shop orders.
        case .preorders: ["shop", "pos"]
        case .markdowns: ["forecast"]
        case .ordering: ["forecast", "chain"]
        case .decisions: ["chain"]
        case .broadcasts, .campaigns: ["broadcasts"]
        case .invoices: ["invoicing"]
        // Stand settings and payment photo rules: businesses with the till (the web's stand nav).
        case .opsSettings: ["pos", "chain"]
        case .proofSettings: ["pos"]
        // The web's shop pages gate on `shop` (orders) or `pos` (the till's workers and shifts).
        case .deliveries, .production, .shopSetup, .catalog: ["shop"]
        case .shopShifts, .shopWorkers: ["pos"]
        // The web's nav: payments with its feature, the comparison under the chain; the team
        // is in settings for every business (no feature switch).
        case .payments: ["payments"]
        case .compare: ["chain"]
        case .staff: []
        }
    }

    /// The permissions the screen's main endpoint requires (all of them), as the API checks.
    public var permissions: [String] {
        switch self {
        case .quotes, .subscriptions, .giftCards, .waOrdering: ["shop:read"]
        case .transfers, .factors, .rules, .exports: ["chain:read"]
        case .supplySplit: ["chain:read", "shop:manage"]
        case .stallToday: ["settings:manage"]
        case .menu, .markdowns, .stands: ["shop:manage"]
        case .stock: ["shop:read"]
        case .ordering, .decisions: ["chain:read"]
        case .broadcasts, .campaigns: ["clients:read"]
        case .invoices: ["payments:read"]
        case .audit: ["audit:read"]
        // Owners hold it too; `BusinessHub.entries` also lets owners in by role (`Capabilities.profit`).
        case .profit: ["finance:read"]
        case .dayEnd: ["finance:read"]
        case .discounts: ["ops:read"]
        case .supplierOrder: ["supply:manage", "finance:read"]
        // Owners only (`BusinessHub.entries` checks the role).
        case .accountant: ["settings:manage"]
        case .reach: ["clients:read"]
        case .preorders: ["shop:read"]
        case .opsSettings: ["ops:manage"]
        case .proofSettings: ["payments:manage"]
        case .deliveries, .production: ["shop:read"]
        case .shopShifts, .shopWorkers, .shopSetup, .catalog: ["shop:manage"]
        case .payments: ["payments:read"]
        case .compare: ["chain:read"]
        case .staff: ["staff:manage"]
        }
    }
}

extension HubEntry {
    /// The web office route of the screen (`apps/web/src/app/[locale]/office/(app)/…`), for
    /// "edit on the web" links.
    public var webPath: String {
        switch self {
        case .quotes: "quotes"
        case .subscriptions: "subscriptions"
        case .giftCards: "gift-cards"
        case .waOrdering: "wa-ordering"
        case .transfers: "chain/transfers"
        case .supplySplit: "chain/supply"
        case .factors: "forecast/factors"
        case .rules: "chain/rules"
        case .stallToday: "stall"
        case .menu: "shop/menu"
        case .stock: "shop/catalog"
        case .stands: "chain/branches"
        case .markdowns: "forecast/markdowns"
        case .ordering: "forecast/ordering"
        case .decisions: "chain/decisions"
        case .broadcasts: "broadcasts"
        case .campaigns: "campaigns"
        case .invoices: "invoicing"
        case .exports: "exports"
        case .audit: "audit"
        case .profit: "ops/profit"
        case .discounts: "ops/discounts"
        case .supplierOrder: "ops/supplier-order"
        case .accountant: "ops/accountant"
        case .dayEnd: "ops/day-end"
        case .reach: "reach"
        case .preorders: "preorders"
        case .opsSettings: "ops/settings"
        case .proofSettings: "payments/proof-settings"
        case .deliveries: "shop/deliveries"
        case .production: "shop/production"
        case .shopShifts: "shop/shifts"
        case .shopWorkers: "shop/workers"
        case .shopSetup: "shop/setup"
        case .catalog: "shop/catalog"
        case .payments: "payments"
        case .compare: "chain/compare"
        case .staff: "settings/staff"
        }
    }

    /// The in-app screen for a notification's web link ("/chain/transfers#…" → transfers).
    public static func forWebPath(_ url: String?) -> HubEntry? {
        guard var path = url, path.hasPrefix("/") else { return nil }
        if let cut = path.firstIndex(where: { $0 == "#" || $0 == "?" }) { path = String(path[..<cut]) }
        let trimmed = path.split(separator: "/").joined(separator: "/")
        let stripped = trimmed.hasPrefix("en/") ? String(trimmed.dropFirst(3)) : trimmed
        return HubEntry.allCases.first { $0.webPath == stripped }
    }
}

/// One section of the hub with its entries, in order.
public struct HubGroup: Sendable, Hashable, Identifiable {
    public let section: HubSection
    public let entries: [HubEntry]

    public var id: HubSection { section }

    public init(section: HubSection, entries: [HubEntry]) {
        self.section = section
        self.entries = entries
    }
}

public enum BusinessHub {
    /// The entries this person sees: permitted by their role and switched on for the business.
    /// `features` is the set of enabled feature keys, or nil when the layout couldn't be read
    /// (then every permitted entry shows, like the web's nav; the API still checks each call).
    /// Stand employees get none.
    public static func entries(_ caps: Capabilities, features: Set<String>?) -> [HubEntry] {
        if caps.employee { return [] }
        return HubEntry.allCases.filter { entry in
            let allowed = BusinessHub.permitted(entry, caps)
            let switchedOn = entry.features.isEmpty
                || (features.map { on in entry.features.contains { on.contains($0) } } ?? true)
            return allowed && switchedOn
        }
    }

    /// Owners by role for the money screens (the web's `canSeeProfit`): the profit calculator
    /// and the voice summary for whoever sees the money, the supplier order for them when they
    /// also order stock, the accountant report for owners only; the rest by permission.
    static func permitted(_ entry: HubEntry, _ caps: Capabilities) -> Bool {
        switch entry {
        case .profit, .dayEnd: return caps.profit
        case .discounts: return caps.isOwner || caps.ops
        case .supplierOrder: return caps.isOwner || (caps.profit && caps.supply)
        case .accountant: return caps.isOwner
        // Owners hold every permission (the API's rule); the rest by the screen's own.
        case .opsSettings: return caps.isOwner || caps.manageOps
        case .proofSettings: return caps.isOwner || caps.permissions.contains("payments:manage")
        case .staff: return caps.isOwner || caps.permissions.contains("staff:manage")
        default: return entry.permissions.allSatisfy { caps.permissions.contains($0) }
        }
    }

    /// The entries grouped in section order, empty sections left out.
    public static func sections(_ caps: Capabilities, features: Set<String>?) -> [HubGroup] {
        let all = entries(caps, features: features)
        return HubSection.allCases.compactMap { section in
            let rows = all.filter { $0.section == section }
            return rows.isEmpty ? nil : HubGroup(section: section, entries: rows)
        }
    }

    /// The enabled keys from `/v1/app-features` (office-side and shared features).
    public static func enabledKeys(_ features: [FeatureOut]) -> Set<String> {
        Set(features.filter { $0.enabled && $0.placement != .client }.map(\.key))
    }
}

// MARK: status tones

public enum Tone: String, Sendable, Hashable {
    case neutral, info, success, warning, danger
}

public enum StatusTone {
    public static func severity(_ value: String) -> Tone {
        switch value {
        case "critical": .danger
        case "warning": .warning
        default: .info
        }
    }

    public static func quote(_ status: QuoteStatus) -> Tone {
        switch status {
        case .draft, .unknown: .neutral
        case .sent, .viewed: .info
        case .accepted, .depositPaid, .scheduled: .success
        case .delivered, .closed: .neutral
        case .declined, .expired: .danger
        }
    }

    public static func invoice(_ status: InvoiceStatus) -> Tone {
        switch status {
        case .pending, .issuing: .info
        case .issued: .success
        case .failed: .danger
        case .unknown: .neutral
        }
    }

    public static func broadcast(_ status: BroadcastStatus) -> Tone {
        switch status {
        case .scheduled, .sending: .info
        case .sent: .success
        case .failed: .danger
        case .draft, .cancelled, .unknown: .neutral
        }
    }

    public static func export(_ job: ExportJobOut) -> Tone {
        if job.done { return .success }
        if job.failed { return .danger }
        return .info
    }

    public static func subscription(_ status: String) -> Tone {
        switch status {
        case "active": .success
        case "paused": .warning
        case "cancelled": .neutral
        default: .neutral
        }
    }

    public static func giftCard(_ status: String) -> Tone {
        switch status {
        case "active": .success
        case "pending": .info
        case "void": .danger
        default: .neutral
        }
    }
}

// MARK: quotes

/// The quote board's columns, left to right.
public enum QuoteStage: String, CaseIterable, Sendable, Hashable {
    case drafts, waiting, won, done, lost

    public static func of(_ status: QuoteStatus) -> QuoteStage {
        switch status {
        case .draft, .unknown: .drafts
        case .sent, .viewed: .waiting
        case .accepted, .depositPaid, .scheduled: .won
        case .delivered, .closed: .done
        case .declined, .expired: .lost
        }
    }
}

public enum QuoteMoves {
    /// Moves the office can make by hand (`quotes/logic.py::MOVES`). Sending, viewing, accepting
    /// online and paying the deposit also happen by themselves.
    public static func allowed(from status: QuoteStatus) -> [QuoteStatus] {
        switch status {
        case .draft: [.declined]
        case .sent, .viewed: [.declined, .expired, .accepted]
        case .accepted: [.depositPaid, .scheduled, .declined]
        case .depositPaid: [.scheduled, .delivered]
        case .scheduled: [.delivered]
        case .delivered: [.closed]
        case .closed, .unknown: []
        case .declined, .expired: [.draft]
        }
    }

    public static func can(_ from: QuoteStatus, to: QuoteStatus) -> Bool { allowed(from: from).contains(to) }

    /// Sending (or re-sending) the link: before the customer answered.
    public static func canSend(_ status: QuoteStatus) -> Bool {
        [.draft, .sent, .viewed, .expired].contains(status)
    }

    /// The pipeline's open value: everything not lost or still a draft.
    public static func pipelineAgorot(_ quotes: [QuoteCardOut]) -> Int {
        quotes.filter { [.waiting, .won].contains(QuoteStage.of($0.status)) }.reduce(0) { $0 + $1.totalAgorot }
    }
}

// MARK: invoices

public enum InvoiceRules {
    public static func canRetry(_ doc: InvoiceDocumentOut) -> Bool { doc.status == .failed || doc.status == .pending }
    public static func canResend(_ doc: InvoiceDocumentOut) -> Bool { doc.status == .issued && doc.reachable }
    public static func hasPdf(_ doc: InvoiceDocumentOut) -> Bool { doc.status == .issued }
}

// MARK: subscriptions and gift cards

public enum SubscriptionRules {
    /// What the office can do with a subscription in this state.
    public static func actions(status: String) -> [SubscriptionAction] {
        switch status {
        case "active": [.skip, .pause, .cancel]
        case "paused": [.resume, .cancel]
        default: []
        }
    }

    /// The next cycle that can be skipped (a planned one, not yet an order).
    public static func nextSkippable(_ sub: ShopSubscriptionOut) -> CycleOut? {
        sub.next.first { $0.orderId == nil && $0.state != "skipped" }
    }

    /// Churn as a percentage ("4.5%"), isolated; nil without a base.
    public static func churnText(_ ratio: Double?, locale: AppLocale) -> String? {
        guard let ratio else { return nil }
        return Bidi.ltr(NumberText.decimal(ratio * 100, maxFraction: 1) + "%")
    }
}

public enum GiftCardRules {
    public static func canVoid(_ card: GiftCardOut) -> Bool { card.status == "active" || card.status == "pending" }

    /// Gift card codes as typed: spaces and dashes dropped, upper-cased.
    public static func normalize(_ code: String) -> String {
        String(code.uppercased().filter { $0.isLetter || $0.isNumber })
    }

    /// "•••• 1234", isolated so the dots stay in front in Hebrew.
    public static func masked(_ last4: String) -> String { Bidi.ltr("•••• " + last4) }
}

// MARK: broadcasts

public enum BroadcastText {
    /// Fills a quick message's `{item}` / `{count}` / `{until}` / `{deadline}` / `{occasion}`.
    /// Placeholders left empty stay visible so the owner sees what's missing.
    public static func fill(_ template: String, values: [String: String]) -> String {
        var out = template
        for (key, value) in values {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { out = out.replacingOccurrences(of: "{\(key)}", with: trimmed) }
        }
        return out
    }

    /// The fields of a quick message still empty.
    public static func missing(_ message: QuickMessage, values: [String: String]) -> [String] {
        message.fields.filter { (values[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Channels to send on, in the API's order.
    public static let allChannels = ["push", "whatsapp", "sms"]

    /// Whether a send now must be confirmed as urgent (quiet hours can be overridden; Shabbat
    /// never is, the API answers 409 `broadcast-blocked`).
    public static func needsUrgent(_ check: SendCheckOut) -> Bool { !check.allowed && check.overridable }
    public static func blocked(_ check: SendCheckOut) -> Bool { !check.allowed && !check.overridable }
}

// MARK: rules

public enum RuleLogic {
    /// The threshold the app lets you edit: the rule type's first number that isn't a time of
    /// day or a switch. Everything else stays on the web.
    public static func mainParam(_ type: RuleTypeOut?) -> ParamOut? {
        type?.params.first { $0.kind != "minute" && $0.kind != "bool" }
    }

    public static func value(_ rule: RuleOut, _ param: ParamOut) -> Double {
        rule.params?[param.key]?.number ?? param.defaultValue
    }

    /// The stepper's step: ₪1 for amounts (agorot), 1 otherwise.
    public static func step(_ param: ParamOut) -> Double { param.kind == "agorot" ? 100 : 1 }

    public static func clamp(_ value: Double, _ param: ParamOut) -> Double { min(param.max, max(param.min, value)) }

    /// The rule as `PUT` takes it with the threshold changed (clamped like the server does).
    public static func withValue(_ rule: RuleOut, _ param: ParamOut, _ value: Double) -> RuleIn {
        var body = RuleIn(rule: rule)
        var params = rule.params ?? [:]
        params[param.key] = .number(clamp(value, param))
        body.params = params
        return body
    }

    public static func toggled(_ rule: RuleOut, on: Bool) -> RuleIn {
        var body = RuleIn(rule: rule)
        body.enabled = on
        return body
    }

    /// The value as shown next to the stepper (units come from the catalog: "15%", "₪1",
    /// "5"), isolated in Hebrew.
    public static func display(_ value: Double, _ param: ParamOut, locale: AppLocale) -> String {
        switch param.kind {
        case "agorot": return Money.format(Int(value.rounded()), locale: locale)
        case "pct": return Bidi.ltr(NumberText.decimal(value, maxFraction: 0) + "%")
        default: return NumberText.number(value, locale: locale, maxFraction: 1)
        }
    }

    // MARK: the full editor (mirrors the web's `components/ops/logic.ts` + `RulesSettings.tsx`)

    public static let channels = ["inapp", "push", "whatsapp", "sms"]
    public static let roles = ["owner", "manager"]
    public static let severities = ["info", "warning", "critical"]
    /// `RuleIn.dedup_minutes` bounds.
    public static let dedupRange = 5...10080

    /// Minutes from midnight → "HH:MM" ("" for none).
    public static func minuteLabel(_ m: Int?) -> String {
        guard let m else { return "" }
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// "HH:MM" → minutes from midnight (nil when it isn't a time).
    public static func parseMinute(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2, parts[1].count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 60 + m
    }

    /// A threshold as the editor's text field shows it (agorot as shekels, minutes as a time).
    public static func paramToInput(_ param: ParamOut, _ value: Double) -> String {
        switch param.kind {
        case "minute": return minuteLabel(Int(value.rounded()))
        case "agorot": return String(Int((value / 100).rounded()))
        default:
            return value == value.rounded() ? String(Int(value)) : String(value)
        }
    }

    /// The field's text back into the stored value, clamped to the catalogue's range (nil: not valid).
    public static func inputToParam(_ param: ParamOut, _ text: String) -> Double? {
        let raw: Double
        if param.kind == "minute" {
            guard let m = parseMinute(text) else { return nil }
            raw = Double(m)
        } else {
            guard let n = Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)),
                  n.isFinite else { return nil }
            switch param.kind {
            case "agorot": raw = (n * 100).rounded()
            case "hours": raw = n
            default: raw = n.rounded()
            }
        }
        return clamp(raw, param)
    }

    /// Adds or removes a channel/role, keeping the API's order and never leaving the set empty
    /// (the server falls back to `inapp` / `owner` anyway).
    public static func toggle(_ value: String, on: Bool, in current: [String]?, all: [String], fallback: String) -> [String] {
        var set = Set(current ?? [fallback])
        if on { set.insert(value) } else { set.remove(value) }
        let out = all.filter(set.contains)
        return out.isEmpty ? [fallback] : out
    }

    public enum Invalid: Equatable, Sendable {
        /// A non-business scope needs at least one id (422 `ops-rule-scope`).
        case scopeEmpty
        /// The type can't be limited that way.
        case scopeKind
        /// A threshold field doesn't parse.
        case param(String)
    }

    /// What the server would refuse, checked before sending. `texts` are the threshold fields.
    public static func validate(_ body: RuleIn, type: RuleTypeOut?, texts: [String: String]) -> Invalid? {
        let kind = body.scopeKind ?? "business"
        if let type, !type.scopes.contains(kind) { return .scopeKind }
        if kind != "business", (body.scopeIds ?? []).isEmpty { return .scopeEmpty }
        for p in type?.params ?? [] {
            if let text = texts[p.key], !text.isEmpty, inputToParam(p, text) == nil { return .param(p.key) }
        }
        return nil
    }

    /// The body to send from the editor's state: thresholds parsed and clamped, the repeat
    /// window clamped, ids only for a limited scope.
    public static func body(_ base: RuleIn, type: RuleTypeOut?, texts: [String: String]) -> RuleIn {
        var out = base
        var params = base.params ?? [:]
        for p in type?.params ?? [] {
            if let text = texts[p.key], let v = inputToParam(p, text) { params[p.key] = .number(v) }
        }
        out.params = params.isEmpty ? nil : params
        if let d = out.dedupMinutes { out.dedupMinutes = min(dedupRange.upperBound, max(dedupRange.lowerBound, d)) }
        out.quietStart = out.quietStart.map { min(1439, max(0, $0)) }
        out.quietEnd = out.quietEnd.map { min(1439, max(0, $0)) }
        if (out.scopeKind ?? "business") == "business" { out.scopeIds = [] }
        let trimmed = (out.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        out.name = trimmed.isEmpty ? nil : String(trimmed.prefix(80))
        return out
    }

    /// The editor's starting text per threshold (saved value, else the catalogue default).
    public static func texts(_ rule: RuleOut?, _ type: RuleTypeOut?) -> [String: String] {
        var out: [String: String] = [:]
        for p in type?.params ?? [] {
            let v = rule.map { value($0, p) } ?? p.defaultValue
            out[p.key] = paramToInput(p, v)
        }
        return out
    }
}

// MARK: learned factors

public enum FactorsLogic {
    /// A multiplier as a signed change ("+18%", "−7%"), isolated.
    public static func effect(_ multiplier: Double) -> String {
        let pct = (multiplier - 1) * 100
        let body = NumberText.decimal(abs(pct), maxFraction: 0)
        if body == "0" { return Bidi.ltr("0%") }
        return Bidi.ltr((pct > 0 ? "+" : NumberText.minus) + body + "%")
    }

    /// The forecast's accuracy from its error (MAPE is a percentage: 12.5 → 88%).
    public static func accuracy(_ mape: Double?) -> Int? {
        guard let mape else { return nil }
        return max(0, min(100, Int((100 - mape).rounded())))
    }

    /// How much better than the naive baseline, in points (positive is better).
    public static func gain(mape: Double?, baseline: Double?) -> Double? {
        guard let mape, let baseline else { return nil }
        return baseline - mape
    }

    /// A share of the day's sales (0.18) as "18%", isolated.
    public static func share(_ ratio: Double) -> String {
        Bidi.ltr(NumberText.decimal(ratio * 100, maxFraction: 0) + "%")
    }

    /// A named effect from the fitted summary (`rain`, `heat`, `discount_10pts`, `trend_year`).
    public static func summaryValue(_ summary: [String: JSONValue]?, _ key: String) -> Double? {
        summary?[key]?.number
    }

    /// The hour profile's share for a weekday (0 = Sunday) and hour.
    public static func profileShare(_ profile: [String: JSONValue], weekday: Int, hour: Int) -> Double {
        profile[String(weekday)]?[String(hour)]?.number ?? 0
    }
}

// MARK: exports

public enum ExportRange: String, CaseIterable, Sendable, Hashable {
    case today, yesterday, week, month

    /// The range for today in Jerusalem: this Sunday-Saturday week so far, the month so far.
    public func dates(today: LocalDate) -> (start: LocalDate, end: LocalDate) {
        switch self {
        case .today: return (today, today)
        case .yesterday:
            let y = JerusalemTime.adding(days: -1, to: today)
            return (y, y)
        case .week: return (JerusalemTime.week(containing: today).lowerBound, today)
        case .month: return (LocalDate(year: today.year, month: today.month, day: 1), today)
        }
    }
}

public enum FileSize {
    /// "1.2 MB" / "340 KB" (digits isolated in Hebrew screens by the caller's `Text`).
    public static func text(_ bytes: Int?) -> String? {
        guard let bytes else { return nil }
        if bytes >= 1_000_000 { return NumberText.decimal(Double(bytes) / 1_000_000, maxFraction: 1) + " MB" }
        return NumberText.decimal(max(1, Double(bytes) / 1_000), maxFraction: 0) + " KB"
    }
}
