import Foundation

// Pure rules behind the employee tools, the owner insights and customer reach screens. They
// mirror the web's `stall-ops/employee-tools-logic.ts`, `owner-insights/{order,earn,speech}-logic.ts`
// and `reach/logic.ts`; numbers always come from the API, these only choose words and shapes.
// Unit-tested in `StandToolsTests`.

// MARK: "My goal today"

public enum GoalLine: Sendable, Hashable {
    case reached
    case units(Int, bonus: Bool)
    case combos(Int, bonus: Bool)
    case sales(agorot: Int, bonus: Bool)

    /// "עוד 4 יחידות לבונוס" / "עוד ₪120 ליעד" / "הגעת ליעד!".
    public init(_ goal: DailyGoalOut) {
        if goal.reached || goal.remaining <= 0 {
            self = .reached
            return
        }
        let bonus = !(goal.reward ?? "").isEmpty || (goal.rewardAgorot ?? 0) > 0
        switch goal.metric {
        case .sales: self = .sales(agorot: goal.remaining, bonus: bonus)
        case .combos: self = .combos(goal.remaining, bonus: bonus)
        case .units, .unknown: self = .units(goal.remaining, bonus: bonus)
        }
    }

    public var isReached: Bool { self == .reached }
}

public enum GoalProgress {
    /// 0…1 for the bar.
    public static func fraction(_ goal: DailyGoalOut) -> Double {
        guard goal.target > 0 else { return goal.reached ? 1 : 0 }
        return min(1, max(0, Double(goal.done) / Double(goal.target)))
    }
}

// MARK: voice and photo sale

public enum VoiceCart {
    /// The proposed lines as cart additions: positive whole quantities, one per product, in the
    /// server's order.
    public static func additions(_ lines: [ProposedLine]) -> [(productId: UUID, quantity: Int)] {
        var order: [UUID] = []
        var qty: [UUID: Int] = [:]
        for line in lines where line.quantity > 0 {
            if qty[line.productId] == nil { order.append(line.productId) }
            qty[line.productId, default: 0] += line.quantity
        }
        return order.map { ($0, qty[$0] ?? 0) }
    }
}

public enum PhotoConfidence: String, Sendable, Hashable {
    case high, medium, low

    public init(_ confidence: Double) {
        if confidence >= 0.6 { self = .high } else if confidence >= 0.3 { self = .medium } else { self = .low }
    }
}

// MARK: cash counted from a photo

public enum CashCountRules {
    /// counted − expected: negative = missing (the close's gaps use the same sign).
    public static func kind(_ differenceAgorot: Int) -> CloseMath.GapKind {
        if differenceAgorot == 0 { return .even }
        return differenceAgorot < 0 ? .short : .over
    }

    /// Agorot as a shekel field takes them ("330", "330.5", "330.05"), no grouping.
    public static func shekelsText(_ agorot: Int) -> String {
        let value = max(0, agorot)
        let whole = value / 100
        let rest = value % 100
        if rest == 0 { return String(whole) }
        if rest % 10 == 0 { return "\(whole).\(rest / 10)" }
        return "\(whole).\(rest < 10 ? "0" : "")\(rest)"
    }
}

// MARK: "How much more you can earn today"

public enum EarnMore {
    /// The suggestions that add revenue, most first.
    public static func earning(_ suggestions: [StandTransferSuggestionOut]) -> [StandTransferSuggestionOut] {
        suggestions
            .filter { ($0.extraRevenueAgorot ?? 0) > 0 && ($0.extraShekels ?? 0) > 0 }
            .sorted { ($0.extraRevenueAgorot ?? 0) > ($1.extraRevenueAgorot ?? 0) }
    }

    /// One suggestion per sender and receiver.
    public static func key(_ s: StandTransferSuggestionOut) -> String {
        "\(s.fromBranchId.uuidString):\(s.toBranchId.uuidString)"
    }

    /// The server's sentence in the screen's language (English falls back to the Hebrew one).
    public static func sentence(_ s: StandTransferSuggestionOut, locale: String) -> String {
        let en = s.earnSentenceEn?.trimmingCharacters(in: .whitespaces) ?? ""
        if locale == "en", !en.isEmpty { return en }
        return s.earnSentenceHe ?? s.sentence(locale: locale)
    }

    /// The card shows when something adds revenue and the total is positive.
    public static func shows(_ control: ControlOut) -> Bool {
        (control.earnMoreShekels ?? 0) > 0 && !earning(control.suggestions).isEmpty
    }
}

// MARK: the weekly supplier order

public enum SupplierOrderText {
    /// The quantity per product: the owner's edit, else the suggestion; never negative.
    public static func quantities(_ lines: [SupplierOrderLineOut], edits: [UUID: Int]) -> [UUID: Int] {
        var out: [UUID: Int] = [:]
        for l in lines { out[l.productId] = max(0, edits[l.productId] ?? l.recommended) }
        return out
    }

    /// Lines with something to order, in the server's order.
    public static func ordered(
        _ lines: [SupplierOrderLineOut], quantities: [UUID: Int], locale: String
    ) -> [(name: String, quantity: Int)] {
        var out: [(name: String, quantity: Int)] = []
        for l in lines {
            let q = quantities[l.productId] ?? 0
            if q > 0 { out.append((name: l.name(locale: locale), quantity: q)) }
        }
        return out
    }

    public static func total(_ quantities: [UUID: Int]) -> Int { quantities.values.reduce(0, +) }

    /// "11.10" from 2026-10-11.
    public static func dayMonth(_ day: LocalDate) -> String { String(format: "%02d.%02d", day.day, day.month) }

    /// "11.10–17.10", isolated left to right so it never flips inside Hebrew.
    public static func weekRange(_ start: LocalDate, _ end: LocalDate) -> String {
        Bidi.ltr("\(dayMonth(start))–\(dayMonth(end))")
    }

    /// Greeting, intro, one "• name: quantity unit" line per product, thanks.
    public static func message(
        greeting: String, intro: String, thanks: String, unit: String, lines: [(name: String, quantity: Int)]
    ) -> String {
        let body = lines.map { "• \($0.name): \($0.quantity) \(unit)".trimmingCharacters(in: .whitespaces) }
        return ([greeting, intro] + body + [thanks]).joined(separator: "\n")
    }

    /// The wa.me link for the supplier's number (digits only), or nil without a number.
    public static func whatsAppURL(phone: String?, text: String) -> URL? {
        let digits = (phone ?? "").filter { $0.isASCII && $0.isNumber }
        guard digits.count >= 8 else { return nil }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        let encoded = text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return URL(string: "https://wa.me/\(digits)?text=\(encoded)")
    }
}

// MARK: the accountant report

public enum AccountantStatus: String, Sendable, Hashable {
    case queued, running, done, failed

    public init(_ raw: String) { self = AccountantStatus(rawValue: raw) ?? .queued }
}

// MARK: reading the evening summary aloud

public enum SpeechVoice {
    /// `he` → "he-IL", `en` → "en-US".
    public static func language(_ locale: AppLocale) -> String { locale == .en ? "en-US" : "he-IL" }

    /// The best voice's index for a language: an exact match ("he-IL"), then the same language
    /// ("he", "iw-IL": older engines still report Hebrew as "iw"); nil when none.
    public static func pick(_ languages: [String], want: String) -> Int? {
        let wanted = want.lowercased()
        let base = wanted.split(separator: "-").first.map(String.init) ?? wanted
        let bases = base == "he" ? ["he", "iw"] : [base]
        let norm = languages.map { $0.lowercased().replacingOccurrences(of: "_", with: "-") }
        if let exact = norm.firstIndex(of: wanted) { return exact }
        return norm.firstIndex { lang in bases.contains(lang.split(separator: "-").first.map(String.init) ?? lang) }
    }
}

// MARK: customer reach

public enum ReachLogic {
    /// 540, 570 → "09:00–09:30" (isolated); empty without a window.
    public static func window(_ start: Int?, _ end: Int?) -> String {
        guard let start, let end else { return "" }
        return JerusalemTime.timeRange(startMinutes: start, endMinutes: end)
    }

    /// Minutes after midnight from "HH:MM" (nil when not a time).
    public static func minutes(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]), h <= 24, m <= 59
        else { return nil }
        return h * 60 + m
    }

    /// An instant on the Jerusalem clock: that day at `minutes` after midnight.
    public static func instant(_ day: LocalDate, minutes: Int) -> Date {
        let c = DateComponents(year: day.year, month: day.month, day: day.day, hour: minutes / 60, minute: minutes % 60)
        return JerusalemTime.calendar.date(from: c) ?? JerusalemTime.start(of: day)
    }

    /// The default cutoff: the evening before pickup at 20:00.
    public static func defaultCutoff(_ pickup: LocalDate) -> Date {
        instant(JerusalemTime.adding(days: -1, to: pickup), minutes: 20 * 60)
    }

    /// One stand in the setup form.
    public struct DraftStand: Sendable, Hashable, Identifiable {
        public let branchId: UUID
        public var start: String
        public var end: String
        /// Product → cap (0 = not offered).
        public var caps: [UUID: Int]
        public var id: UUID { branchId }

        public init(branchId: UUID, start: String = "09:00", end: String = "14:00", caps: [UUID: Int] = [:]) {
            self.branchId = branchId
            self.start = start
            self.end = end
            self.caps = caps
        }
    }

    public enum SetupProblem: String, Sendable, Hashable {
        case title, stands, window, items
    }

    /// What the setup form is missing, or nil when it is ready.
    public static func problem(title: String, stands: [DraftStand]) -> SetupProblem? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .title }
        if stands.isEmpty { return .stands }
        for s in stands {
            guard let a = minutes(s.start), let b = minutes(s.end), b - a >= 30 else { return .window }
            if !s.caps.values.contains(where: { $0 > 0 }) { return .items }
        }
        return nil
    }

    /// The API body (caps of zero left out; prices are the products' own).
    public static func body(
        title: String, pickup: LocalDate, cutoff: Date?, stands: [DraftStand], occasionKey: String?,
        productOrder: [UUID]
    ) -> PreorderIn {
        PreorderIn(
            title: String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)),
            pickupDate: pickup, cutoffAt: cutoff,
            stands: stands.map { s -> PreorderStandIn in
                PreorderStandIn(
                    branchId: s.branchId, startMinute: minutes(s.start) ?? 0, endMinute: minutes(s.end) ?? 0,
                    items: productOrder.compactMap { p -> PreorderItemIn? in
                        guard let cap = s.caps[p], cap > 0 else { return nil }
                        return PreorderItemIn(productId: p, cap: min(cap, 10_000))
                    })
            },
            occasionKey: occasionKey)
    }

    /// An existing campaign back into the form (editing).
    public static func drafts(_ campaign: PreorderOut) -> [DraftStand] {
        campaign.stands.map { s in
            DraftStand(
                branchId: s.branchId, start: JerusalemTime.clock(minutes: s.startMinute),
                end: JerusalemTime.clock(minutes: s.endMinute),
                caps: Dictionary(s.items.map { ($0.productId, $0.cap) }, uniquingKeysWith: { a, _ in a }))
        }
    }
}
