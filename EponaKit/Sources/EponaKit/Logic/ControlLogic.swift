import Foundation

// The stand control center's rules the screens use before (or alongside) the API's answer.
// Each mirrors the server, which stays the authority: `stall_ops/logic.py` (stock status, the
// red-first order, Hebrew place prefixes) and the web's `station-logic.ts` /
// `payment-proof/logic.ts` (the day opening's total, the till's three proof checks). Pure and
// unit-tested (`ControlTests`). The "דורש טיפול עכשיו" order is the server's
// (`logic.rank_actions`); the app keeps it as sent.

/// A business's stock-status thresholds (`stall_ops_settings`, defaults 40% / 15% / 3 units).
public struct StockThresholds: Sendable, Hashable {
    public let greenPct: Int
    public let redPct: Int
    public let redUnits: Int

    public init(greenPct: Int, redPct: Int, redUnits: Int) {
        self.greenPct = greenPct
        self.redPct = redPct
        self.redUnits = redUnits
    }

    public static let defaults = StockThresholds(greenPct: 40, redPct: 15, redUnits: 3)
}

public enum StockLevel {
    /// Green above `greenPct` of the day's stock left, orange from `redPct` to `greenPct`, red at
    /// or below `redPct` **or** at most `redUnits` left; nothing handed out before any supply
    /// (`logic.stock_status`, `station-logic.ts::stockStatus`).
    public static func status(left: Int, supplied: Int, thresholds: StockThresholds = .defaults) -> StockStatus {
        if supplied <= 0 { return .notHanded }
        if left <= thresholds.redUnits || left * 100 <= supplied * thresholds.redPct { return .urgent }
        if left * 100 <= supplied * thresholds.greenPct { return .low }
        return .good
    }

    /// Red first, then orange, green, nothing handed out; the fewest left first within each,
    /// then by name (`logic.by_urgency`).
    public static func byUrgency<T>(
        _ rows: [T], status: (T) -> StockStatus, left: (T) -> Int, name: (T) -> String
    ) -> [T] {
        rows.sorted { a, b in
            let ra = status(a).rank, rb = status(b).rank
            if ra != rb { return ra < rb }
            let la = left(a), lb = left(b)
            if la != lb { return la < lb }
            return name(a) < name(b)
        }
    }

    /// The employees screen: red first, then the fewest left; a closed day goes last.
    public static func employees(_ rows: [EmployeeRowOut]) -> [EmployeeRowOut] {
        let open = rows.filter { !$0.closed }
        let closed = rows.filter(\.closed)
        return byUrgency(open, status: \.status, left: \.left, name: \.name)
            + byUrgency(closed, status: \.status, left: \.left, name: \.name)
    }

    public static func stands(_ rows: [ControlStandOut]) -> [ControlStandOut] {
        byUrgency(rows, status: \.status, left: \.left, name: \.name)
    }

    /// "12 מתוך 34" applies only once something was handed out; before that the screen says
    /// "עוד לא חולק", never "0 מתוך 0".
    public static func showsFraction(left: Int, supplied: Int) -> Bool {
        supplied > 0 || left > 0
    }
}

public enum StockUnit {
    /// The business's word for a unit ("זרים" / "bunches"), else a neutral one.
    public static func word(he: String?, en: String?, locale: String) -> String {
        let chosen = locale == "en" ? en : he
        if let chosen, !chosen.trimmingCharacters(in: .whitespaces).isEmpty { return chosen }
        return locale == "en" ? "units" : "יחידות"
    }
}

/// Hebrew place prefixes (`logic.py::at_place`, `station-logic.ts::place`): ב/ל/מ joined to a
/// Hebrew name, with a maqaf before a name that starts with a Latin letter or a digit ("ב-BIG",
/// "לגן שמואל", "ממחנה 80"). English returns the name as it is.
public enum Place {
    public enum Prefix: String, Sendable { case at = "ב", to = "ל", from = "מ" }

    public static func name(_ prefix: Prefix, _ name: String, locale: String) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if locale == "en" { return n }
        if let first = n.unicodeScalars.first, (0x05D0...0x05EA).contains(first.value) {
            return prefix.rawValue + n
        }
        return prefix.rawValue + "-" + n
    }
}

/// The day opening and "+ הוסף מלאי": quantities per product (`station-logic.ts::openingTotal`,
/// `openingLines`).
public enum OpeningStock {
    /// The running total ("= 34"): negatives count as zero.
    public static func total(_ quantities: [UUID: Int]) -> Int {
        quantities.values.reduce(0) { $0 + max($1, 0) }
    }

    /// The lines to send: products with a quantity above zero, in the given product order.
    public static func lines(_ quantities: [UUID: Int], order: [UUID]) -> [CloseCountIn] {
        var seen = Set<UUID>()
        var out: [CloseCountIn] = []
        for id in order + quantities.keys.sorted(by: { $0.uuidString < $1.uuidString }) where !seen.contains(id) {
            seen.insert(id)
            let q = quantities[id] ?? 0
            if q > 0 { out.append(CloseCountIn(productId: id, counted: q)) }
        }
        return out
    }
}

/// A worker's stock tab steppers ("מלאי עובד"): per product, + adds stock (`received`, through
/// `POST /v1/stall-ops/stations/issue`), − takes that many back (down to 0 of their total,
/// `POST /v1/stall-ops/stations/take-back` with the quantity). Mirrors the web's
/// `control-logic.ts::setAddition` / `takeBackLines` / `removalTotal`.
public enum WorkerStockChange {
    /// The most a stepper adds at once.
    public static let maxAddition = 10_000

    /// Sets one product's change: never below minus what they hold (down to 0 left), never
    /// above `maxAddition`; 0 drops it.
    public static func set(_ changes: [UUID: Int], product: UUID, to n: Int, held: Int) -> [UUID: Int] {
        let next = Swift.min(Swift.max(n, -Swift.max(held, 0)), maxAddition)
        var out = changes
        out[product] = next == 0 ? nil : next
        return out
    }

    /// Units being added (the + side).
    public static func additionTotal(_ changes: [UUID: Int]) -> Int {
        changes.values.reduce(0) { $0 + Swift.max($1, 0) }
    }

    /// Units being taken off (the − side), as a positive number.
    public static func removalTotal(_ changes: [UUID: Int]) -> Int {
        changes.values.reduce(0) { $0 + Swift.max(-$1, 0) }
    }

    /// Lines for `stations/issue` (kind `received`): the products going up, in the given order.
    public static func additionLines(_ changes: [UUID: Int], order: [UUID]) -> [CloseCountIn] {
        OpeningStock.lines(changes, order: order)
    }

    /// Lines for `stations/take-back`: how many of each product going down to take off (the
    /// change, never a new count; the server draws them from every station of theirs today),
    /// in the given order.
    public static func takeBackLines(_ changes: [UUID: Int], order: [UUID]) -> [TakeBackLineIn] {
        var seen = Set<UUID>()
        var out: [TakeBackLineIn] = []
        for id in order + changes.keys.sorted(by: { $0.uuidString < $1.uuidString }) where !seen.contains(id) {
            seen.insert(id)
            guard let n = changes[id], n < 0 else { continue }
            out.append(TakeBackLineIn(productId: id, remove: -n))
        }
        return out
    }
}

/// One of the till's three checks on a Bit / PayBox photo.
public enum CheckState: Sendable, Hashable {
    /// The check hasn't run yet (spinner).
    case pending
    case ok
    case fail
    /// Needs a person (no AI credits, unreadable amount): waits for a manager.
    case review
}

/// ✅ הסכום תואם ✅ לא זוהתה כפילות ✅ העסקה אושרה, from the verification's status and reasons
/// (`payment-proof/logic.ts::proofChecks`).
public struct ProofChecks: Sendable, Hashable {
    public let amount: CheckState
    public let duplicate: CheckState
    public let approved: CheckState

    public init(amount: CheckState, duplicate: CheckState, approved: CheckState) {
        self.amount = amount
        self.duplicate = duplicate
        self.approved = approved
    }

    static let amountFail: Set<String> = ["amount_mismatch"]
    static let amountReview: Set<String> = ["amount_partial", "amount_unreadable"]
    static let duplicates: Set<String> = ["duplicate_image", "near_duplicate", "duplicate_reference"]

    /// Until the check ran (no status yet, awaiting the photo, processing) every check is
    /// pending; a flagged sale is held ("העסקה לא נסגרה").
    public static func of(_ status: ProofStatus?, reasons: [String]) -> ProofChecks {
        guard let status, status != .awaitingPhoto, status != .processing, status != .unknown else {
            return ProofChecks(amount: .pending, duplicate: .pending, approved: .pending)
        }
        let codes = Set(reasons)
        let unread = codes.contains("credits_exhausted") || codes.contains("ai_unavailable")
        let amount: CheckState
        if !codes.isDisjoint(with: amountFail) {
            amount = .fail
        } else if !codes.isDisjoint(with: amountReview) || unread {
            amount = .review
        } else {
            amount = .ok
        }
        let duplicate: CheckState = codes.isDisjoint(with: duplicates) ? .ok : .fail
        let approved: CheckState
        switch status {
        case .verified: approved = .ok
        case .flagged: approved = .fail
        default: approved = .review
        }
        return ProofChecks(amount: amount, duplicate: duplicate, approved: approved)
    }

    public static func of(_ out: ProofStatusOut?) -> ProofChecks {
        // Notes the approval rules waived (severity info) are not failed checks.
        of(out?.status, reasons: out?.reasons.filter { $0.severity != .info }.map(\.code) ?? [])
    }

    /// Every check finished (passed, failed or waiting for a person).
    public var settled: Bool { amount != .pending && duplicate != .pending && approved != .pending }
}

public enum ControlMoney {
    /// Headline money in whole shekels ("₪2,460"), as the owner counts it (the web's `whole`).
    public static func whole(_ agorot: Int) -> Int {
        Int((Double(agorot) / 100).rounded(.toNearestOrAwayFromZero)) * 100
    }
}

/// The day opening on a closed day (`GET /v1/stall-ops/day-lock`), mirroring the web's
/// `components/control/day-lock-logic.ts`: reopen exactly the listed locks, widest first (End of
/// Day, then the stand, then the worker's own close), each once; when the viewer can't reopen
/// them all, name who can instead of a dead end.
public enum DayLockPlan {
    static func rank(_ kind: DayLockKind) -> Int {
        switch kind {
        case .dayEnd: 0
        case .stand: 1
        case .station: 2
        }
    }

    public static func steps(_ locks: [DayLockOut]) -> [DayLockOut] {
        var seen = Set<UUID>()
        return locks.enumerated()
            .sorted { (rank($0.element.closedBy), $0.offset) < (rank($1.element.closedBy), $1.offset) }
            .map(\.element)
            .filter { seen.insert($0.id).inserted }
    }

    public static func canReopenAll(_ locks: [DayLockOut]) -> Bool {
        locks.allSatisfy(\.canReopen)
    }

    /// People who can reopen what the viewer can't, each once, in the server's order.
    public static func reopeners(_ locks: [DayLockOut]) -> [String] {
        var out: [String] = []
        for lock in locks where !lock.canReopen {
            for name in lock.whoCanReopen where !out.contains(name) { out.append(name) }
        }
        return out
    }

    /// The lock the notice leads with: the widest one.
    public static func main(_ locks: [DayLockOut]) -> DayLockOut? { steps(locks).first }
}

/// The home's one-line weather chip ("גשם היום · 30° · בדרך כלל −16% במכירות"), mirroring the
/// web's `ops/logic.ts::weatherLine`: rain beats heat beats a fair day across the stands' cities;
/// the learned effect comes from the fitted factors (`summary.rain` / `.heat`, multipliers) and
/// is dropped under 2%. Nil without a weather provider or a forecast for the day.
public struct WeatherLine: Sendable, Hashable {
    public enum Kind: String, Sendable { case rain, heat, fair }
    public let kind: Kind
    /// The learned effect on sales as a whole signed percent.
    public let pct: Int?
    /// The warmest forecast across the stands' cities, rounded.
    public let temp: Int?

    public struct Day: Sendable, Hashable {
        public let day: LocalDate
        public let rainy: Bool
        public let hot: Bool
        public let tempMax: Double?

        public init(day: LocalDate, rainy: Bool, hot: Bool, tempMax: Double?) {
            self.day = day
            self.rainy = rainy
            self.hot = hot
            self.tempMax = tempMax
        }
    }

    public static func of(
        provider: String?, days: [Day], rain: Double?, heat: Double?, on day: LocalDate
    ) -> WeatherLine? {
        guard provider != nil else { return nil }
        let today = days.filter { $0.day == day }
        guard !today.isEmpty else { return nil }
        let temps = today.compactMap(\.tempMax)
        let temp = temps.max().map { Int($0.rounded()) }
        func effect(_ m: Double?) -> Int? {
            guard let m, m > 0 else { return nil }
            let pct = Int(((m - 1) * 100).rounded())
            return abs(pct) >= 2 ? pct : nil
        }
        if today.contains(where: \.rainy) { return WeatherLine(kind: .rain, pct: effect(rain), temp: temp) }
        if today.contains(where: \.hot) { return WeatherLine(kind: .heat, pct: effect(heat), temp: temp) }
        return WeatherLine(kind: .fair, pct: nil, temp: temp)
    }

    public static func of(_ f: FactorsOut, on day: LocalDate) -> WeatherLine? {
        func number(_ key: String) -> Double? {
            if case .number(let v)? = f.summary?[key] { return v }
            return nil
        }
        return of(
            provider: f.weatherProvider,
            days: f.upcoming.map { Day(day: $0.day, rainy: $0.rainy, hot: $0.hot, tempMax: $0.tempMax) },
            rain: number("rain"), heat: number("heat"), on: day)
    }
}
