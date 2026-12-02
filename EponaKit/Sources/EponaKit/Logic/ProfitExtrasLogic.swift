import Foundation

/// The profit calculator's extras, pure (mirrors `ProfitCalculator.tsx` / `ProfitAssistant.tsx`):
/// the hand-entered salary / expense form, the assistant's progress and question order, and
/// which of the read proposals are kept. Every number comes from the API.
public enum ProfitExtrasLogic {
    /// The longest description the API takes.
    public static let labelMax = 80

    /// What "שמירה" sends for an entry, or nil while the form isn't complete: a description
    /// (trimmed, 1–80 characters) and an amount above zero (agorot from "350" / "₪350.50").
    public static func entryBody(kind: ProfitEntryKind, label: String, amount: String,
                                 day: LocalDate?, branch: UUID?) -> ProfitEntryIn? {
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= labelMax, kind != .unknown,
              let agorot = Money.parse(amount), agorot > 0
        else { return nil }
        return ProfitEntryIn(kind: kind, label: text, amountAgorot: agorot, day: day, branchId: branch)
    }

    /// Something typed in the amount field that isn't an amount.
    public static func amountInvalid(_ amount: String) -> Bool {
        let blank = amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return !blank && Money.parse(amount) == nil
    }

    /// The products-with-a-cost share as 0…1 for the assistant's bar (1 without products).
    public static func progress(_ a: ProfitAssistantOut) -> Double {
        guard a.productsTotal > 0 else { return 1 }
        return min(max(Double(a.productsWithCost) / Double(a.productsTotal), 0), 1)
    }

    /// The questions still open after the skipped ones, in the server's order.
    public static func open(_ a: ProfitAssistantOut, skipped: Set<String>) -> [AssistantQuestionOut] {
        a.questions.filter { !skipped.contains($0.key) && $0.kind != .unknown }
    }

    /// The expense kinds a question offers, then "other".
    public static func expenseLabels(_ q: AssistantQuestionOut) -> [String] {
        (q.labels ?? []) + ["other"]
    }

    /// The body that answers one question through the calculator's own endpoints.
    public enum Answer: Sendable, Hashable {
        case cost(PriceListIn)
        case wage(WagesIn)
        case expense(ProfitEntryIn)
    }

    /// One answer: a product's cost on the price list (cost only), the business's daily wage
    /// (like the web, no per-worker change), or today's expense under its label.
    public static func answer(_ q: AssistantQuestionOut, agorot: Int, expenseLabel: String, today: LocalDate) -> Answer? {
        guard agorot > 0 else { return nil }
        switch q.kind {
        case .productCost:
            guard let product = q.productId else { return nil }
            return .cost(PriceListIn(items: [PriceListItemIn(productId: product, priceAgorot: nil, costAgorot: agorot)]))
        case .dailyWage:
            return .wage(WagesIn(dailyWageAgorot: agorot, workers: []))
        case .expense:
            let label = String(expenseLabel.trimmingCharacters(in: .whitespacesAndNewlines).prefix(labelMax))
            guard !label.isEmpty else { return nil }
            return .expense(ProfitEntryIn(kind: .expense, label: label, amountAgorot: agorot, day: today, branchId: nil))
        case .unknown:
            return nil
        }
    }

    /// A proposal read from the owner's words, keyed like the web (`c:<product>`, `wage`, `e:<i>`).
    public static func costKey(_ c: CostProposalOut) -> String { "c:\(c.productId.uuidString.lowercased())" }
    public static let wageKey = "wage"
    public static func expenseKey(_ index: Int) -> String { "e:\(index)" }

    /// What "שמירת הכל" sends: the ticked costs on one price list, the daily wage, and each
    /// ticked expense as today's entry. Unticked keys are in `off`.
    public static func answers(_ read: ProfitAssistantReadOut, off: Set<String>, today: LocalDate) -> [Answer] {
        var out: [Answer] = []
        let costs = read.costs.filter { !off.contains(costKey($0)) }
        if !costs.isEmpty {
            out.append(.cost(PriceListIn(items: costs.map {
                PriceListItemIn(productId: $0.productId, priceAgorot: nil, costAgorot: $0.costAgorot)
            })))
        }
        if let wage = read.dailyWageAgorot, wage > 0, !off.contains(wageKey) {
            out.append(.wage(WagesIn(dailyWageAgorot: wage, workers: [])))
        }
        for (i, e) in read.expenses.enumerated() where !off.contains(expenseKey(i)) && e.amountAgorot > 0 {
            let label = String(e.label.prefix(labelMax))
            guard !label.isEmpty else { continue }
            out.append(.expense(ProfitEntryIn(kind: .expense, label: label, amountAgorot: e.amountAgorot, day: today, branchId: nil)))
        }
        return out
    }
}

/// The till's gift card (mirrors the web's `commerce-logic.ts`): codes are 16 characters of
/// `2-9`, `A-Z` without `I` and `O`, typed in groups of four.
public enum GiftCardCode {
    /// "XXXX-XXXX-XXXX-XXXX" as typed: upper case, letters and digits only, at most 16.
    public static func format(_ raw: String) -> String {
        let clean = String(raw.uppercased().unicodeScalars.filter {
            ("A"..."Z").contains($0) || ("0"..."9").contains($0)
        }.map(Character.init).prefix(16))
        var out = ""
        for (i, ch) in clean.enumerated() {
            if i > 0, i % 4 == 0 { out.append("-") }
            out.append(ch)
        }
        return out
    }

    /// Worth asking the API about (16 characters from the code alphabet).
    public static func plausible(_ raw: String) -> Bool {
        let clean = raw.uppercased().unicodeScalars.filter {
            ("A"..."Z").contains($0) || ("0"..."9").contains($0)
        }
        guard clean.count == 16 else { return false }
        return clean.allSatisfy { s in
            ("2"..."9").contains(s) || (("A"..."Z").contains(s) && s != "I" && s != "O")
        }
    }

    /// What the card takes off a sale: its balance, at most the total.
    public static func covers(balance: Int, total: Int) -> Int { max(0, min(balance, total)) }
}

/// A gift card checked at the till and applied to the sale being built (the server re-checks
/// and takes the amount when the sale is recorded).
public struct AppliedGift: Sendable, Hashable {
    public let code: String
    public let last4: String
    public let balanceAgorot: Int

    public init(code: String, last4: String, balanceAgorot: Int) {
        self.code = code
        self.last4 = last4
        self.balanceAgorot = balanceAgorot
    }
}

/// "החלף עובד": the people who can take the stand (everyone else on the employees list, at a
/// stand today or idle, each once, in the list's order).
public enum ReplaceWorkerLogic {
    public struct Candidate: Sendable, Hashable, Identifiable {
        public let id: UUID
        public let name: String
    }

    public static func candidates(_ list: EmployeesOut?, leaving: UUID) -> [Candidate] {
        guard let list else { return [] }
        var seen: Set<UUID> = [leaving]
        var out: [Candidate] = []
        for (id, name) in list.rows.map({ ($0.workerId, $0.name) }) + list.idle.map({ ($0.workerId, $0.name) })
        where !seen.contains(id) {
            seen.insert(id)
            out.append(Candidate(id: id, name: name))
        }
        return out
    }
}

/// The till PIN as typed: digits only, at most 6 (the API checks 4–6 and not all the same).
public enum WorkerPin {
    public static func clean(_ raw: String) -> String { String(NumberInput.typed(raw).filter(\.isASCII).filter(\.isNumber).prefix(6)) }
    public static func ready(_ pin: String) -> Bool { (4...6).contains(pin.count) && pin.allSatisfy(\.isNumber) }
}
