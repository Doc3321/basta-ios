import Foundation

/// Packs (a bucket of flowers, a carton of strawberry boxes), mirrored from the API's
/// `shop/packs.py` and the web's `components/control/packs.ts`. Stock is always units: a pack
/// is a faster way to type a quantity (one tap = `size` units) and a way to read a total.
public enum PackLogic {
    public static let minSize = 2
    public static let maxSize = 1000
    public static let units = ["bucket", "carton"]

    public struct Pack: Sendable, Hashable {
        public let size: Int
        /// "bucket" | "carton".
        public let unit: String
    }

    /// Both parts set and valid, or nil.
    public static func pack(size: Int?, unit: String?) -> Pack? {
        guard let size, let unit, units.contains(unit), size >= minSize, size <= maxSize else {
            return nil
        }
        return Pack(size: size, unit: unit)
    }

    /// `units` as (whole packs, units left over), the sign kept on both.
    public static func split(_ units: Int, size: Int?) -> (packs: Int, rest: Int) {
        guard let size, size >= minSize else { return (0, units) }
        let sign = units < 0 ? -1 : 1
        let whole = abs(units) / size
        return (sign * whole, sign * (abs(units) % size))
    }

    /// The quantity after tapping "+ pack" `packs` times (negative = "− pack"), within 0...cap.
    public static func add(_ current: Int, size: Int?, packs: Int = 1, cap: Int = 999) -> Int {
        guard let size, size >= minSize else { return current }
        return max(0, min(cap, current + packs * size))
    }

    /// The stepper's value in pack mode: whole packs in `units`.
    public static func packs(in units: Int, size: Int) -> Int { max(0, units) / size }

    /// Units after the pack stepper moves to `packs`, keeping loose units already typed.
    public static func units(forPacks packs: Int, current: Int, size: Int, cap: Int = 999) -> Int {
        let rest = max(0, current) % size
        return max(0, min(cap, packs * size + rest))
    }

    /// "כמו פעם שעברה": the last order as quantities, only products still on the grid.
    public static func repeatLast(_ lines: [LastIssueLineOut], products: Set<UUID>) -> [UUID: Int] {
        var out: [UUID: Int] = [:]
        for line in lines where products.contains(line.productId) && line.quantity > 0 {
            out[line.productId] = min(999, line.quantity)
        }
        return out
    }
}

/// "מה נמכר היום" (the home's sold tile, mirrors `ControlCenter.tsx::SoldSheet` over
/// `packs.ts::productUnit`): each product's units sold in its own word, and the totals per word
/// with the business's word first, so strawberry boxes never add into the bunches.
public enum SoldSummary {
    public struct Line: Sendable, Hashable, Identifiable {
        public let line: ExpectedLineOut
        public let word: String
        public var id: UUID { line.productId }
    }

    /// The word a product is counted in: its own, else the business's.
    public static func word(he: String?, en: String?, locale: String, fallback: String) -> String {
        let own = locale == "en" && !(en ?? "").trimmingCharacters(in: .whitespaces).isEmpty ? en : he
        if let own, !own.trimmingCharacters(in: .whitespaces).isEmpty { return own }
        return fallback
    }

    /// Products sold today, most units first, each with its word.
    public static func lines(_ sold: [ExpectedLineOut], words: [UUID: (he: String?, en: String?)],
                             locale: String, fallback: String) -> [Line] {
        sold.filter { $0.units > 0 }
            .sorted { $0.units > $1.units }
            .map { l in
                // The line's own word (from the API) first, then the product card's.
                let w = words[l.productId]
                let he = l.unitHe ?? w?.he
                let en = l.unitHe != nil ? l.unitEn : w?.en
                return Line(line: l, word: word(he: he, en: en, locale: locale, fallback: fallback))
            }
    }

    /// Units per word, the business's word first, then the most units.
    public static func byWord(_ lines: [Line], business: String) -> [(word: String, units: Int)] {
        var totals: [String: Int] = [:]
        var order: [String] = []
        for l in lines {
            if totals[l.word] == nil { order.append(l.word) }
            totals[l.word, default: 0] += l.line.units
        }
        return order.map { ($0, totals[$0] ?? 0) }.sorted { a, b in
            if a.word == business { return b.word != business }
            if b.word == business { return false }
            return a.units > b.units
        }
    }
}
