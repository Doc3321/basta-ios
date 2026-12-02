import Foundation

// Pure helpers for the WP2 screens, mirrored from the web: quote totals
// (`components/quotes/logic.ts` ↔ `quotes/logic.py`), the builder's rules
// (`QuoteBuilder.tsx`), coupon codes (`sales/CouponsPanel.tsx`), the gateway's credential fields
// (`payment-proof/logic.ts`) and the invoicing document menu (`invoicing/DocumentsPanel.tsx`).
// The server's numbers are the ones saved; these are for live display only.

/// Live totals while building a quote (half-up to the agora, like the server).
public struct QuoteTotals: Sendable, Hashable {
    public let lines: Int
    public let subtotal: Int
    public let net: Int
    public let vat: Int
    public let total: Int
    public let deposit: Int

    /// Integer division rounded half away from zero.
    public static func divHalfUp(_ numerator: Int, _ denominator: Int) -> Int {
        guard denominator != 0 else { return 0 }
        let negative = (numerator < 0) != (denominator < 0)
        let n = abs(numerator)
        let d = abs(denominator)
        let q = (2 * n + d) / (2 * d)
        return negative ? -q : q
    }

    /// The deposit: the percent of the total, rounded to whole shekels from ₪1 up.
    public static func depositOf(_ total: Int, pct: Int) -> Int {
        let raw = divHalfUp(total * pct, 100)
        return raw >= 100 ? divHalfUp(raw, 100) * 100 : raw
    }

    public static func compute(
        lines: [QuoteLineIn], delivery: Int, setup: Int, discount: Int, inclusive: Bool, rateBps: Int, depositPct: Int
    ) -> QuoteTotals {
        let linesSum = lines.reduce(0) { $0 + $1.quantity * $1.unitAgorot }
        let gross = linesSum + delivery + setup - discount
        let subtotal = max(0, gross)
        var net = subtotal
        var vat = 0
        var total = subtotal
        if rateBps > 0 {
            if inclusive {
                net = divHalfUp(subtotal * 10000, 10000 + rateBps)
                vat = subtotal - net
            } else {
                vat = divHalfUp(subtotal * rateBps, 10000)
                total = subtotal + vat
            }
        }
        return QuoteTotals(
            lines: linesSum, subtotal: subtotal, net: net, vat: vat, total: total,
            deposit: depositOf(total, pct: depositPct))
    }
}

public enum QuoteBuilderRules {
    /// Statuses whose content can still be edited (`QuoteBuilder.tsx::editable`).
    public static func editable(_ status: QuoteStatus) -> Bool {
        switch status {
        case .draft, .sent, .viewed, .declined, .expired: true
        default: false
        }
    }

    /// A deposit document can be issued once the deposit is paid and none exists yet.
    public static func canInvoiceDeposit(_ quote: QuoteOut) -> Bool {
        quote.depositPaidAt != nil && quote.depositDocumentId == nil
    }

    /// The final document: from accepted to delivered, once.
    public static func canInvoiceFinal(_ quote: QuoteOut) -> Bool {
        guard quote.finalDocumentId == nil else { return false }
        switch quote.status {
        case .accepted, .depositPaid, .scheduled, .delivered: return true
        default: return false
        }
    }

    /// The board moves the detail screen offers ("expired" is the server's own move).
    public static func moves(from status: QuoteStatus) -> [QuoteStatus] {
        QuoteMoves.allowed(from: status).filter { $0 != .expired }
    }

    /// A phone as the builder edits it: the server's +972 back to a leading 0.
    public static func localPhone(_ phone: String?) -> String {
        guard let phone else { return "" }
        return phone.hasPrefix("+972") ? "0" + phone.dropFirst(4) : phone
    }

    /// An Israeli company / VAT id as typed: digits only, at most 9.
    public static func vatId(_ text: String) -> String { String(NumberInput.typed(text).filter(\.isNumber).prefix(9)) }

    /// A whole number typed into a field (digits only), or nil.
    public static func digits(_ text: String, max: Int) -> String { String(NumberInput.typed(text).filter(\.isNumber).prefix(max)) }

    /// "HH:mm" for a picked time on the Jerusalem clock.
    public static func timeText(hour: Int, minute: Int) -> String { String(format: "%02d:%02d", hour, minute) }

    /// "HH:mm" (or "HH:mm:ss") → (hour, minute), nil when it isn't a time.
    public static func parseTime(_ text: String?) -> (hour: Int, minute: Int)? {
        guard let text else { return nil }
        let parts = text.split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]), (0..<24).contains(h), (0..<60).contains(m)
        else { return nil }
        return (h, m)
    }
}

/// One line of the quote builder's or the manual document's form, as typed.
public struct DraftLine: Sendable, Hashable, Identifiable {
    public let id: UUID
    public var productId: UUID?
    public var description: String
    public var details: String
    public var quantity: String
    public var price: String

    public init(
        id: UUID = UUID(), productId: UUID? = nil, description: String = "", details: String = "",
        quantity: String = "1", price: String = ""
    ) {
        self.id = id
        self.productId = productId
        self.description = description
        self.details = details
        self.quantity = quantity
        self.price = price
    }

    /// From a saved or drafted line.
    public init(_ line: QuoteLineOut) {
        self.init(
            productId: line.productId, description: line.description, details: line.details ?? "",
            quantity: String(line.quantity), price: MoneyInput.text(line.unitAgorot))
    }

    public var quantityValue: Int { max(1, Int(quantity) ?? 1) }
    public var unitAgorot: Int { Money.parse(price) ?? 0 }
    public var totalAgorot: Int { (Int(quantity) ?? 0) * unitAgorot }

    /// nil for an empty description (the builder drops those lines).
    public var quoteLine: QuoteLineIn? {
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let more = details.trimmingCharacters(in: .whitespacesAndNewlines)
        return QuoteLineIn(
            description: text, details: more.isEmpty ? nil : more, productId: productId,
            quantity: quantityValue, unitAgorot: unitAgorot)
    }

    /// nil unless it has a description and an amount (a manual document's line).
    public var documentLine: DocLineIn? {
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, unitAgorot > 0 else { return nil }
        return DocLineIn(description: text, quantity: quantityValue, unitAgorot: unitAgorot)
    }
}

/// Agorot as an editable shekel amount ("120", "120.50"), "" for zero or none.
public enum MoneyInput {
    public static func text(_ agorot: Int?) -> String {
        guard let agorot, agorot != 0 else { return "" }
        let shekels = agorot / 100
        let cents = abs(agorot % 100)
        return cents == 0 ? String(shekels) : String(format: "%d.%02d", shekels, cents)
    }

    /// The typed amount in agorot, 0 when empty or not an amount.
    public static func agorot(_ text: String) -> Int { Money.parse(text) ?? 0 }

    /// "" or nil for empty text, else the trimmed text.
    public static func clean(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

public enum InvoiceDocRules {
    /// A credit note can be issued for an issued, uncredited document that isn't one itself,
    /// when the business's kind allows credit notes.
    public static func canCredit(_ doc: InvoiceDocumentOut, allowed: [InvoiceDocType]) -> Bool {
        doc.status == .issued && doc.docType != .creditNote && doc.creditedById == nil && allowed.contains(.creditNote)
    }

    /// The types a manual document may be (credit notes come from a document).
    public static func manualTypes(_ allowed: [InvoiceDocType]) -> [InvoiceDocType] {
        allowed.filter { $0 != .creditNote && $0 != .unknown }
    }
}

public enum CouponRules {
    /// 3 to 40 letters, digits, dashes or underscores.
    public static func validCode(_ code: String) -> Bool {
        let c = code.trimmingCharacters(in: .whitespaces)
        guard (3...40).contains(c.count) else { return false }
        return c.unicodeScalars.allSatisfy { s in
            (s.value >= 48 && s.value <= 57) || (s.value >= 65 && s.value <= 90) || (s.value >= 97 && s.value <= 122)
                || s == "-" || s == "_"
        }
    }

    public static func validPercent(_ text: String) -> Int? {
        guard let v = Int(text.trimmingCharacters(in: .whitespaces)), (1...100).contains(v) else { return nil }
        return v
    }
}

public enum GatewayRules {
    /// The fields each provider needs when the API doesn't list them (`payment-proof/logic.ts`).
    public static func defaultFields(_ provider: GatewayProvider) -> [String] {
        switch provider {
        case .grow: ["user_id", "page_code"]
        case .payplus: ["api_key", "secret_key", "payment_page_uid"]
        case .cardcom: ["terminal_number", "api_name"]
        case .demo, .unknown: []
        }
    }

    /// Fields typed as passwords (never shown as typed).
    public static func isSecret(_ field: String) -> Bool { field == "api_key" || field == "secret_key" }

    /// The providers the owner can connect.
    public static var connectable: [GatewayProvider] { [.grow, .payplus, .cardcom] }

    /// Every field filled (trimmed), else nil.
    public static func complete(_ fields: [String: String], for keys: [String]) -> [String: String]? {
        var out: [String: String] = [:]
        for key in keys {
            let v = (fields[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if v.isEmpty { return nil }
            out[key] = v
        }
        return keys.isEmpty ? nil : out
    }
}
