import Foundation

/// The profit calculator's periods, in Israel's calendar (mirrors the web's
/// `components/control/profit-logic.ts`).
public enum ProfitPeriod: String, CaseIterable, Sendable, Hashable {
    /// "חישוב נוכחי": since the last "אפס מחשבון" (the server picks the range; the default).
    case current
    case today, week, month, thisMonth
}

/// What the cost field of a product row means right now (mirrors `ProfitCalculator.tsx`).
public struct ProfitCostEdit: Sendable, Hashable {
    /// The agorot to send (nil clears the cost).
    public let value: Int?
    /// Something typed that isn't an amount.
    public let invalid: Bool
    /// Differs from the saved cost and can be sent.
    public let changed: Bool
}

public enum ProfitLogic {
    /// The first and last day (both inclusive) of a period ending today: today, the last 7 days,
    /// the last 30 days, or this calendar month so far.
    public static func range(_ period: ProfitPeriod, today: LocalDate) -> (start: LocalDate, end: LocalDate) {
        switch period {
        // The running calculation's range comes from the server (`ProfitOut.start` / `end`).
        case .current, .today: return (start: today, end: today)
        case .week: return (start: JerusalemTime.adding(days: -6, to: today), end: today)
        case .month: return (start: JerusalemTime.adding(days: -29, to: today), end: today)
        case .thisMonth: return (start: LocalDate(year: today.year, month: today.month, day: 1), end: today)
        }
    }

    /// The range for the business day it is now in Jerusalem.
    public static func range(_ period: ProfitPeriod, now: Date = Date()) -> (start: LocalDate, end: LocalDate) {
        range(period, today: JerusalemTime.today(now: now))
    }

    /// The typed cost ("4.5", "₪4.50", empty to clear) against the saved one.
    public static func costEdit(_ text: String, saved: Int?) -> ProfitCostEdit {
        let blank = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let parsed = blank ? nil : Money.parse(text)
        let invalid = !blank && parsed == nil
        let changed = !invalid && parsed != saved
        return ProfitCostEdit(value: parsed, invalid: invalid, changed: changed)
    }

    /// The saved cost as the field shows it (450 → "4.50", whole shekels without decimals).
    public static func costText(_ agorot: Int?) -> String {
        guard let agorot else { return "" }
        let shekels = agorot / 100, rest = agorot % 100
        return rest == 0 ? String(shekels) : String(format: "%d.%02d", shekels, rest)
    }

    /// The "עלויות" tile: goods + waste + workers + bonuses + expenses (VAT has its own tile).
    public static func costs(_ t: ProfitTotalsOut) -> Int {
        t.goodsAgorot + t.wasteAgorot + t.laborAgorot + (t.bonusesAgorot ?? 0) + t.expensesAgorot
    }

    // MARK: the price list and daily wages

    /// The daily wage the wages sheet suggests while the business has none (₪350).
    public static let suggestedDailyWage = 35_000

    /// What the price list sends: only products whose sale price or cost changed. A blank price
    /// or anything that isn't an amount is `invalid` (nothing is sent then); a blank cost clears
    /// a saved one. `prices` / `costs` are the fields as typed, by product (missing = untouched).
    public static func priceListItems(
        _ products: [PriceListItemOut], prices: [UUID: String], costs: [UUID: String], canSetPrices: Bool
    ) -> (items: [PriceListItemIn], invalid: Set<UUID>) {
        var items: [PriceListItemIn] = []
        var invalid: Set<UUID> = []
        for p in products {
            var price: Int?
            if canSetPrices, let text = prices[p.productId] {
                guard let v = Money.parse(text) else {
                    invalid.insert(p.productId)
                    continue
                }
                if v != p.priceAgorot { price = v }
            }
            var cost: Int?
            var clear = false
            if let text = costs[p.productId] {
                let edit = costEdit(text, saved: p.costAgorot)
                if edit.invalid {
                    invalid.insert(p.productId)
                    continue
                }
                if edit.changed {
                    if let v = edit.value { cost = v } else { clear = true }
                }
            }
            if price != nil || cost != nil || clear {
                items.append(PriceListItemIn(productId: p.productId, priceAgorot: price, costAgorot: cost, clearCost: clear))
            }
        }
        return (items, invalid)
    }

    /// What the wages sheet sends: the business's daily wage (nil when blank or not an amount)
    /// and every worker's own (a blank field = the business's).
    public static func wages(business: String, workers: [WageWorkerOut], typed: [UUID: String]) -> WagesIn? {
        guard let daily = Money.parse(business) else { return nil }
        var out: [WageWorkerIn] = []
        for w in workers {
            let text = typed[w.workerId] ?? costText(w.dailyWageAgorot)
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                out.append(WageWorkerIn(workerId: w.workerId, dailyWageAgorot: nil))
            } else if let v = Money.parse(text) {
                out.append(WageWorkerIn(workerId: w.workerId, dailyWageAgorot: v))
            } else {
                return nil
            }
        }
        return WagesIn(dailyWageAgorot: daily, workers: out)
    }

    /// The business's daily wage as the field opens: the saved one, else the suggestion.
    public static func dailyWageText(_ saved: Int) -> String {
        costText(saved > 0 ? saved : suggestedDailyWage)
    }

    /// VAT in percent for the "מע״מ (18%)" line (1800 bps → 18).
    public static func vatPercent(_ bps: Int) -> Double { Double(bps) / 100 }
}
