import Foundation

// The stand app's screen rules, pure and unit-tested (`StandBoardTests`): the employees' filter
// chips and their counts, search and sort; the value of a worker's stock; the forecast against
// the same weekday; a worker's stock rows (their kinds first, red first, then the rest of the
// catalog so a new product shows at once); the stands on the map; the invite's state; a whole-
// sale discount by percent; the till PIN for a new worker.

/// The chips over the employees list: הכל · פעילים · מלאי נמוך · צריך מילוי.
public enum EmployeeFilter: String, CaseIterable, Sendable, Hashable {
    case all, active, low, refill

    /// Active: on shift with the day still open. Low stock: orange. Needs refill: red. A closed
    /// day is never low or red (nothing to do there any more).
    public func matches(_ row: EmployeeRowOut) -> Bool {
        switch self {
        case .all: true
        case .active: row.onShift && !row.closed
        case .low: row.status == .low && !row.closed
        case .refill: row.status == .urgent && !row.closed
        }
    }

    public static func counts(_ rows: [EmployeeRowOut]) -> [EmployeeFilter: Int] {
        var out: [EmployeeFilter: Int] = [:]
        for filter in allCases { out[filter] = rows.filter(filter.matches).count }
        return out
    }
}

/// The employees list's order.
public enum EmployeeSort: String, CaseIterable, Sendable, Hashable {
    /// Red first, then the fewest left; closed days last (the default, as on the web).
    case urgency
    /// The fewest left first, closed days last.
    case fewest
    case name
    case stand
}

public enum EmployeeBoard {
    /// What the list shows for a chip, a search and an order.
    public static func rows(
        _ rows: [EmployeeRowOut], filter: EmployeeFilter = .all, query: String = "", sort: EmployeeSort = .urgency
    ) -> [EmployeeRowOut] {
        let hits = rows.filter { filter.matches($0) && matches($0, query: query) }
        let open = hits.filter { !$0.closed }
        let closed = hits.filter(\.closed)
        switch sort {
        case .urgency:
            return StockLevel.employees(hits)
        case .fewest:
            let order: (EmployeeRowOut, EmployeeRowOut) -> Bool = { a, b in
                a.left != b.left ? a.left < b.left : a.name < b.name
            }
            return open.sorted(by: order) + closed.sorted(by: order)
        case .name:
            return hits.sorted { a, b in a.name != b.name ? a.name < b.name : a.branchName < b.branchName }
        case .stand:
            return hits.sorted { a, b in
                if a.branchName != b.branchName { return a.branchName < b.branchName }
                if a.status.rank != b.status.rank { return a.status.rank < b.status.rank }
                return a.name < b.name
            }
        }
    }

    /// Name, stand or worker number ("129" or "#129"); blank matches everyone.
    public static func matches(_ row: EmployeeRowOut, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "#", with: "")
        if q.isEmpty { return true }
        if row.name.lowercased().contains(q) || row.branchName.lowercased().contains(q) { return true }
        if let number = row.number, String(number).hasPrefix(q) { return true }
        return false
    }
}

/// The value of stock at catalog prices (agorot): what a worker holds, or everything left.
public enum StockValue {
    public static func of(_ products: [EmployeeProductOut], prices: [UUID: Int]) -> Int {
        products.reduce(0) { sum, p in sum + max(p.left, 0) * (prices[p.productId] ?? 0) }
    }

    /// Prices by product from the control center's product cards.
    public static func prices(_ cards: [ProductCardOut]) -> [UUID: Int] {
        Dictionary(cards.map { ($0.productId, $0.priceAgorot) }, uniquingKeysWith: { first, _ in first })
    }

    /// Whether every held product has a known price (otherwise the screen says nothing).
    public static func priced(_ products: [EmployeeProductOut], prices: [UUID: Int]) -> Bool {
        products.filter { $0.left > 0 }.allSatisfy { prices[$0.productId] != nil }
    }
}

/// Today's forecast against the same weekday, in whole percent: the server's percent when it
/// sends one, else from its baseline; nil when there is nothing to compare with.
public enum ForecastCompare {
    public static func pct(forecast: Int, extras: ControlExtras) -> Int? {
        if let pct = extras.forecastChangePct, pct.isFinite { return Int(pct.rounded()) }
        guard let base = extras.forecastBaselineAgorot, base > 0 else { return nil }
        return Int((Double(forecast - base) / Double(base) * 100).rounded())
    }
}

/// One product on a worker's stock tab: what they hold of it, its price and photo.
public struct WorkerStockRow: Sendable, Hashable, Identifiable {
    public let productId: UUID
    public let nameHe: String
    public let nameEn: String
    public let photoUrl: String?
    public let priceAgorot: Int?
    public let left: Int
    public let supplied: Int
    public let status: StockStatus
    /// When their stock of it runs out (nil: lasts to closing).
    public var etaMin: Int? = nil
    public var etaConfidence: EtaConfidence? = nil

    public var id: UUID { productId }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

public enum WorkerStock {
    /// The worker's kinds red first (then the fewest left), then every other catalog product
    /// with nothing handed out, in the catalog's order: a product added a minute ago is there.
    public static func rows(cards: [ProductCardOut], stock: [EmployeeProductOut], locale: String = "he") -> [WorkerStockRow] {
        let byID = Dictionary(cards.map { ($0.productId, $0) }, uniquingKeysWith: { first, _ in first })
        let held = StockLevel.byUrgency(stock, status: \.status, left: \.left, name: { $0.name(locale: locale) })
        var out: [WorkerStockRow] = held.map { p in
            let card = byID[p.productId]
            return WorkerStockRow(
                productId: p.productId, nameHe: p.nameHe, nameEn: p.nameEn, photoUrl: p.photoUrl ?? card?.photoUrl,
                priceAgorot: card?.priceAgorot, left: p.left, supplied: p.supplied, status: p.status,
                etaMin: p.etaMin, etaConfidence: p.etaConfidence)
        }
        let seen = Set(stock.map(\.productId))
        for card in cards where !seen.contains(card.productId) {
            out.append(WorkerStockRow(
                productId: card.productId, nameHe: card.nameHe, nameEn: card.nameEn, photoUrl: card.photoUrl,
                priceAgorot: card.priceAgorot, left: 0, supplied: 0, status: .notHanded))
        }
        return out
    }
}

/// A transfer line's quantity on the sheet: whole units from 1 to what the sending stand can
/// spare (mirrors the web's `control-logic.clampQty`).
public enum TransferQuantity {
    public static func clamp(_ n: Int, max top: Int) -> Int {
        Swift.min(Swift.max(n, 1), Swift.max(top, 1))
    }
}

/// A stand with its map point (`chain_branch_profiles`, through `/v1/chain/today`).
public struct StandPoint: Sendable, Hashable, Identifiable {
    public let stand: ControlStandOut
    public let lat: Double
    public let lng: Double

    public var id: UUID { stand.branchId }
}

public enum StandPoints {
    /// The control center's stands that have a point on the map, red first.
    public static func join(_ stands: [ControlStandOut], _ branches: [BranchTodayOut]) -> [StandPoint] {
        var points: [UUID: (Double, Double)] = [:]
        for b in branches {
            if let lat = b.lat, let lng = b.lng { points[b.id] = (lat, lng) }
        }
        return StockLevel.stands(stands).compactMap { s in
            points[s.branchId].map { StandPoint(stand: s, lat: $0.0, lng: $0.1) }
        }
    }
}

/// The role bundles an invite can carry (`permissions.ROLE_BUNDLES`).
public enum InviteBundle: String, CaseIterable, Sendable, Hashable {
    case stallEmployee = "stall_employee"
    case shiftManager = "shift_manager"
    case branchManager = "branch_manager"
    case finance, supply, manager
}

/// A worker's employee-app state on their row: "מחובר", "הוזמן · ממתין", or nothing.
public enum InviteState: Sendable, Hashable {
    case none, pending, connected
}

public enum WorkerInvites {
    public static func state(hasLogin: Bool?, serverPending: Bool?, local: EmployeeInviteOut?, now: Date) -> InviteState {
        if hasLogin == true { return .connected }
        if serverPending == true { return .pending }
        if let local, local.expiresAt > now { return .pending }
        return .none
    }

    /// The phone as the worker typed it, digits and a leading + only; nil when empty.
    public static func phone(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = ""
        for (i, ch) in trimmed.enumerated() where ch.isNumber || (ch == "+" && i == 0) {
            out.append(ch)
        }
        return out.filter(\.isNumber).count >= 9 ? out : nil
    }
}

public enum PinCode {
    /// A four-digit till PIN for a new worker (the owner can change it before saving).
    public static func random() -> String {
        var rng = SystemRandomNumberGenerator()
        return String(format: "%04d", Int.random(in: 0...9999, using: &rng))
    }

    /// 4–6 digits (`WorkerCreateIn.pin`).
    public static func isValid(_ pin: String) -> Bool {
        (4...6).contains(pin.count) && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

extension Cart {
    /// The same percent off every product line with one reason (the sale screen's "הנחה %"),
    /// each line's amount rounded as the per-line discount is; combinations keep their price.
    /// Zero leaves the lines as they are.
    public func withPercentDiscount(_ percent: Double, reason: String?, note: String?) -> Cart {
        guard percent > 0 else { return self }
        var copy = self
        for line in lines {
            let amount = DiscountRules.amount(lineAgorot: line.grossAgorot, percent: min(percent, 100))
            copy.setDiscount(line.id, agorot: amount, reason: reason, note: note)
        }
        return copy
    }

    /// Units of a product in the cart, over every line (with any options).
    public func quantity(of product: UUID) -> Int {
        lines.filter { $0.item.productId == product }.reduce(0) { $0 + $1.quantity }
    }

    /// One fewer of a product: from its last line.
    public mutating func removeOne(of product: UUID) {
        guard let line = lines.last(where: { $0.item.productId == product }) else { return }
        setQuantity(line.id, line.quantity - 1)
    }
}
