import Foundation

// Stall rules the screens preview before the API answers. Each mirrors the server (which stays
// the authority): `stall_ops/logic.py` (close of day, discounts), `payment_proof/logic.py`
// (when a photo is needed) and the web's `station-logic.ts` (codes). Pure and unit-tested.

/// One product on the close screen: what the ledger expects, what the employee counted.
public struct CloseCountLine: Sendable, Hashable, Identifiable {
    public let productId: UUID
    public let name: String
    public let expected: Int
    public var counted: Int

    public var id: UUID { productId }

    public init(productId: UUID, name: String, expected: Int, counted: Int? = nil) {
        self.productId = productId
        self.name = name
        self.expected = expected
        self.counted = counted ?? expected
    }

    /// Expected − counted: positive is missing, negative is more on the stand than expected.
    public var missing: Int { expected - counted }
}

public enum CloseMath {
    /// Units missing across products. A surplus never cancels a shortage
    /// (issued 50, sold 40, counted 7 → 3 missing).
    public static func missingTotal(_ lines: [CloseCountLine]) -> Int {
        lines.reduce(0) { $0 + max($1.missing, 0) }
    }

    /// The products with something missing, largest first (the result screen's "3 missing").
    public static func shortages(_ lines: [CloseCountLine]) -> [CloseCountLine] {
        lines.filter { $0.missing > 0 }.sorted { ($0.missing, $1.name) > ($1.missing, $0.name) }
    }

    /// Money expected per method: that method's sales; cash also + the opening float − the
    /// expenses paid from the till.
    public static func expected(sales: [String: Int], floatAgorot: Int, expensesAgorot: Int) -> [CloseMethod: Int] {
        var out: [CloseMethod: Int] = [:]
        for m in CloseMethod.allCases { out[m] = sales[m.rawValue] ?? 0 }
        out[.cash, default: 0] += floatAgorot - expensesAgorot
        return out
    }

    /// What the close reports from the typed amounts (`station-logic.ts::reportedAmounts`): cash is
    /// counted by hand, so blank is 0; Bit, PayBox and card have nothing to count at the stand, so
    /// blank means "as recorded", never a false gap of the whole day's Bit.
    public static func amounts(typed: [CloseMethod: Int], expected: [CloseMethod: Int]) -> [CloseMethod: Int] {
        var out: [CloseMethod: Int] = [:]
        for m in CloseMethod.allCases { out[m] = typed[m] ?? (m == .cash ? 0 : expected[m] ?? 0) }
        return out
    }

    /// Reported − expected per method (negative = short).
    public static func gaps(expected: [CloseMethod: Int], reported: [CloseMethod: Int]) -> [CloseMethod: Int] {
        var out: [CloseMethod: Int] = [:]
        for m in CloseMethod.allCases { out[m] = (reported[m] ?? 0) - (expected[m] ?? 0) }
        return out
    }

    public enum GapKind: Sendable, Hashable { case short, over, even }

    public static func kind(_ agorot: Int, tolerance: Int = 0) -> GapKind {
        if agorot < -tolerance { return .short }
        if agorot > tolerance { return .over }
        return .even
    }

    /// The server's per-method gaps (`CloseOut.gaps`) in the screen's order, zeros dropped.
    public static func ordered(_ gaps: [String: Int]) -> [(CloseMethod, Int)] {
        CloseMethod.allCases.compactMap { m in gaps[m.rawValue].flatMap { $0 == 0 ? nil : (m, $0) } }
    }
}

/// Discounts with a reason (`stall_ops/service.py::check_discounts`, `logic.line_discount`).
public enum DiscountRules {
    /// The price a till line is compared with: the catalog's (today's markdown included) plus
    /// the cheapest configuration's price change, as the API computes it (`_options_floor`).
    public static func listPrice(_ item: PosCatalogItem) -> Int {
        let floor = item.options.reduce(0) { sum, group in
            sum + min(0, group.choices.map { $0.deltaAgorot ?? 0 }.min() ?? 0)
        }
        return item.priceAgorot + floor
    }

    /// (discount in agorot, percent in basis points) for one line: the price below the list
    /// price plus the explicit line discount, never more than the line.
    public static func line(listPrice: Int?, unitPrice: Int, quantity: Int, extra: Int = 0) -> (amount: Int, pctBps: Int) {
        let base = listPrice ?? unitPrice
        let gross = base * quantity
        guard gross > 0 else { return (0, 0) }
        let below = max(base - unitPrice, 0) * quantity
        let amount = min(below + max(extra, 0), gross)
        return (amount, Int((Double(amount) * 10_000 / Double(gross)).rounded()))
    }

    /// A percent typed on the sheet, in agorot of the line (rounded, never above the line).
    public static func amount(lineAgorot: Int, percent: Double) -> Int {
        min(max(Int((Double(lineAgorot) * percent / 100).rounded()), 0), lineAgorot)
    }

    /// "Sell it for ₪X": the discount that brings the line to `finalAgorot` (never negative,
    /// never more than the line), like the web's `discountAgorot(line, { final })`.
    public static func amount(lineAgorot: Int, finalAgorot: Int) -> Int {
        min(max(lineAgorot - finalAgorot, 0), lineAgorot)
    }

    public static func overLimit(pctBps: Int, maxPct: Int) -> Bool { pctBps > maxPct * 100 }

    /// The largest discount (agorot) this seller may give on a line.
    public static func maxAmount(lineAgorot: Int, maxPct: Int) -> Int {
        min(lineAgorot * maxPct / 100, lineAgorot)
    }

    public enum Issue: Sendable, Hashable {
        case reasonRequired, noteRequired, overLimit(maxPct: Int)
    }

    /// What stops this discount, or nil when the API will take it.
    public static func issue(amount: Int, pctBps: Int, reason: DiscountReason?, note: String, maxPct: Int) -> Issue? {
        guard amount > 0 else { return nil }
        guard let reason else { return .reasonRequired }
        if reason.noteRequired == true && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .noteRequired
        }
        // Only a damaged item (`no_limit`) goes above the seller's maximum.
        if reason.noLimit != true && overLimit(pctBps: pctBps, maxPct: maxPct) {
            return .overLimit(maxPct: maxPct)
        }
        return nil
    }
}

extension ProductCode {
    /// A scanned or typed code: the product's QR label, its barcode (EAN/UPC, exact) or its SKU
    /// (any case), as the web till matches them (`station-logic.ts::findByCode`).
    public static func find(_ payload: String, in items: [PosCatalogItem]) -> PosCatalogItem? {
        let code = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return nil }
        if let id = productID(from: code), let item = items.first(where: { $0.productId == id }) { return item }
        if let item = items.first(where: { $0.barcode == code }) { return item }
        // EAN-13 scanners sometimes report a UPC-A with a leading zero, or the reverse.
        if code.count == 13, code.hasPrefix("0"), let item = items.first(where: { $0.barcode == String(code.dropFirst()) }) {
            return item
        }
        if code.count == 12, let item = items.first(where: { $0.barcode == "0" + code }) { return item }
        let lower = code.lowercased()
        return items.first { ($0.sku ?? "").lowercased() == lower && !lower.isEmpty }
    }
}

/// When the till asks for a photo of the payment (`payment_proof/logic.py::photo_required`).
/// Before the rules arrive (or offline on a fresh install) Bit and PayBox still need one, like
/// the web's `payment-proof/logic.ts::photoRequired`: no Bit/PayBox sale without its photo.
public enum ProofRules {
    public static func photoRequired(method: PayMethod, totalAgorot: Int, rules: PosProofRulesOut?) -> Bool {
        guard let rules else { return method == .bit || method == .paybox }
        if method == .cash {
            guard let threshold = rules.cashThresholdAgorot else { return false }
            return totalAgorot >= threshold
        }
        return rules.photoMethods.contains(method.rawValue)
    }
}

/// The badge a sale's proof shows at the till and in the manager's queue.
public enum ProofBadge: Sendable, Hashable {
    /// Waiting for the network (in the encrypted proof queue).
    case queued
    /// Sent; the background check hasn't finished.
    case checking
    case verified
    case review
    case flagged
    /// The API refused it for good (shown until dismissed).
    case refused

    public init(_ status: ProofStatus) {
        switch status {
        case .verified: self = .verified
        case .needsReview: self = .review
        case .flagged: self = .flagged
        case .awaitingPhoto, .processing, .unknown: self = .checking
        }
    }

    /// Still worth polling for.
    public var isFinal: Bool { self != .queued && self != .checking }
}

public enum StallBoard {
    /// The employee's leaderboard: the top three and the rows next to mine, `gap` where rows were
    /// left out (`station-logic.ts::boardAround`).
    public static func around(mine: Int?, count: Int) -> [(index: Int, gap: Bool)] {
        let near = mine.map { Array(($0 - 1)...($0 + 1)) } ?? []
        let keep = Set([0, 1, 2] + near).filter { $0 >= 0 && $0 < count }.sorted()
        return keep.enumerated().map { i, row in (row, i > 0 && keep[i - 1] != row - 1) }
    }
}
