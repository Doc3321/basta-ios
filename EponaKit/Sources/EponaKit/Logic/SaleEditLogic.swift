import Foundation

// A sale correction's draft (the manager's "ערוך מכירה" and the employee's "דווח על טעות"):
// mirrors the web's `components/control/sale-edit-logic.ts` (tested the same way in
// `SaleEditLogicTests`). The preview total follows `stall_ops/sale_edit_logic.py::rebuild` for
// the numbers on screen only; the API computes the real ones and checks everything again.

/// A recorded line as the draft remembers it.
public struct SaleLineSnapshot: Sendable, Hashable {
    public let line: Int
    public let productId: UUID?
    public let name: String
    public let quantity: Int
    public let unitPriceAgorot: Int
    public let totalAgorot: Int

    public init(line: Int, productId: UUID?, name: String, quantity: Int, unitPriceAgorot: Int, totalAgorot: Int) {
        self.line = line
        self.productId = productId
        self.name = name
        self.quantity = quantity
        self.unitPriceAgorot = unitPriceAgorot
        self.totalAgorot = totalAgorot
    }

    public init(_ out: ManagedSaleLineOut) {
        self.init(line: out.line, productId: out.productId, name: out.name, quantity: out.quantity,
                  unitPriceAgorot: out.unitPriceAgorot, totalAgorot: out.totalAgorot)
    }
}

/// A recorded line in the draft: its quantity (0 removes it) and price per unit (agorot).
public struct SaleDraftLine: Sendable, Hashable, Identifiable {
    public let line: Int
    public let name: String
    public var quantity: Int
    public var price: Int
    public let original: SaleLineSnapshot

    public var id: Int { line }
}

/// Another product that was really sold; `replaces` = the recorded line it swaps ("החלפת מוצר").
public struct SaleDraftAdded: Sendable, Hashable, Identifiable {
    public let key: String
    public let productId: UUID
    public let name: String
    public var quantity: Int
    public var price: Int
    public var replaces: Int?

    public var id: String { key }

    public init(key: String, productId: UUID, name: String, quantity: Int, price: Int, replaces: Int? = nil) {
        self.key = key
        self.productId = productId
        self.name = name
        self.quantity = quantity
        self.price = price
        self.replaces = replaces
    }
}

public struct SaleDraft: Sendable, Hashable {
    public var lines: [SaleDraftLine]
    public var added: [SaleDraftAdded]
    public var method: PayMethod
    /// What the customer really paid, when lower than the items ("" = the items' total).
    public var amount: String
    public var reason: String

    public init(lines: [SaleDraftLine], added: [SaleDraftAdded] = [], method: PayMethod, amount: String = "",
                reason: String = "") {
        self.lines = lines
        self.added = added
        self.method = method
        self.amount = amount
        self.reason = reason
    }
}

public enum SaleDraftProblem: Sendable, Hashable { case reason, empty, amount, unchanged }

/// The one-tap reasons, worded on the screen (`sale.edit.quick.*`); the API stores the text.
public enum SaleQuickReason: String, Sendable, CaseIterable, Hashable {
    case method, price, quantity, product
    case double, notSold

    public static let edit: [SaleQuickReason] = [.method, .price, .quantity, .product]
    public static let cancel: [SaleQuickReason] = [.double, .notSold]
}

public enum SaleEditLogic {
    /// The methods a new pick offers: cash, Bit and PayBox (cards are being switched off).
    public static let newMethods: [PayMethod] = [.cash, .bit, .paybox]

    /// A sale already recorded by card keeps card as an option so it shows.
    public static func methods(for current: PayMethod) -> [PayMethod] {
        current == .card ? newMethods + [.card] : newMethods
    }

    /// The method a request may ask for (cash / Bit / PayBox; a card sale left as card sends none).
    public static func ticketMethod(_ method: PayMethod) -> PayMethod? {
        newMethods.contains(method) ? method : nil
    }

    /// The shortest reason the API accepts (3–300 characters).
    public static let minReason = 3
    public static let maxReason = 300

    /// Tapping a quick reason: an empty reason (or another quick reason as it was) becomes this
    /// one; something the person typed keeps it with the quick reason in front.
    public static func pickReason(_ current: String, text: String, quick: [String]) -> String {
        let now = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if now.isEmpty || quick.contains(now) { return text }
        if now.hasPrefix(text) { return now }
        return "\(text). \(now)"
    }

    public static func draft(items: [SaleLineSnapshot], method: PayMethod) -> SaleDraft {
        SaleDraft(
            lines: items.map { SaleDraftLine(line: $0.line, name: $0.name, quantity: $0.quantity,
                                             price: $0.unitPriceAgorot, original: $0) },
            method: method)
    }

    public static func draft(from sale: ManagedSaleOut) -> SaleDraft {
        draft(items: sale.items.map(SaleLineSnapshot.init), method: sale.payMethod ?? .cash)
    }

    /// "החלפת מוצר": the recorded line goes to 0 and the chosen product takes its quantity at its
    /// list price (still editable). Swapping again replaces the earlier choice; the recorded
    /// product itself is an undo.
    public static func swap(_ d: SaleDraft, line: Int, product: SaleProductOut, key: String) -> SaleDraft {
        guard let target = d.lines.first(where: { $0.line == line }) else { return d }
        if product.id == target.original.productId { return unswap(d, line: line) }
        var out = d
        out.lines = d.lines.map { l in
            var l = l
            if l.line == line { l.quantity = 0 }
            return l
        }
        out.added = d.added.filter { $0.replaces != line } + [
            SaleDraftAdded(key: key, productId: product.id, name: product.name,
                           quantity: max(target.original.quantity, 1), price: product.priceAgorot, replaces: line),
        ]
        return out
    }

    /// Undoes a swap: the recorded line is back as it was.
    public static func unswap(_ d: SaleDraft, line: Int) -> SaleDraft {
        var out = d
        out.lines = d.lines.map { l in
            var l = l
            if l.line == line { l.quantity = l.original.quantity }
            return l
        }
        out.added = d.added.filter { $0.replaces != line }
        return out
    }

    /// Another product that was really sold: one unit at its list price.
    public static func add(_ d: SaleDraft, product: SaleProductOut, key: String) -> SaleDraft {
        var out = d
        out.added.append(SaleDraftAdded(key: key, productId: product.id, name: product.name, quantity: 1,
                                        price: product.priceAgorot))
        return out
    }

    /// A line's total after the change: its discount scales with the quantity; a new price drops
    /// it (the manager set what was paid).
    public static func lineTotal(_ l: SaleDraftLine) -> Int {
        if l.quantity <= 0 { return 0 }
        if l.price != l.original.unitPriceAgorot { return l.quantity * l.price }
        let discount = l.original.quantity * l.original.unitPriceAgorot - l.original.totalAgorot
        let scaled = l.original.quantity > 0 ? floorDiv(discount * l.quantity, l.original.quantity) : 0
        return l.quantity * l.price - scaled
    }

    public static func itemsTotal(_ d: SaleDraft) -> Int {
        d.lines.reduce(0) { $0 + lineTotal($1) } + d.added.reduce(0) { $0 + max($1.quantity, 0) * $1.price }
    }

    /// A price typed in shekels ("12.5", "12,5", "₪12") → agorot (nil when empty or invalid).
    public static func priceAgorot(_ text: String) -> Int? {
        let clean = NumberInput.typed(text).filter { $0 != "₪" && !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        return shekels(clean)
    }

    /// Shekels typed for the amount actually paid ("₪ 1,200" = 1200) → agorot (nil when empty or
    /// not a number).
    public static func amountAgorot(_ text: String) -> Int? {
        shekels(NumberInput.typed(text).filter { $0 != "₪" && $0 != "," && !$0.isWhitespace })
    }

    /// Agorot as the shekels a price field starts with ("12.5", "10").
    public static func shekelsText(_ agorot: Int) -> String {
        let whole = agorot / 100, rest = abs(agorot % 100)
        if rest == 0 { return String(whole) }
        return rest % 10 == 0 ? "\(whole).\(rest / 10)" : String(format: "%d.%02d", whole, rest)
    }

    /// What the sale will add up to: the items, or the lower amount typed.
    public static func total(_ d: SaleDraft) -> Int {
        let items = itemsTotal(d)
        if let typed = amountAgorot(d.amount), typed < items { return typed }
        return items
    }

    /// What still blocks sending (the API checks the same and more).
    public static func problem(_ d: SaleDraft, saleMethod: PayMethod) -> SaleDraftProblem? {
        let units = d.lines.reduce(0) { $0 + max($1.quantity, 0) } + d.added.reduce(0) { $0 + max($1.quantity, 0) }
        if units <= 0 { return .empty }
        let typed = amountAgorot(d.amount)
        let items = itemsTotal(d)
        if !d.amount.trimmingCharacters(in: .whitespaces).isEmpty, typed == nil || typed! > items { return .amount }
        let changed = d.method != saleMethod
            || d.added.contains { $0.quantity > 0 }
            || d.lines.contains { $0.quantity != $0.original.quantity || $0.price != $0.original.unitPriceAgorot }
            || (typed.map { $0 < items } ?? false)
        if !changed { return .unchanged }
        if d.reason.trimmingCharacters(in: .whitespacesAndNewlines).count < minReason { return .reason }
        return nil
    }

    /// The draft's lines as the API takes them: every recorded line by `line` (a new price only
    /// when changed and kept), then the added products.
    public static func lines(_ d: SaleDraft) -> [SaleLineIn] {
        d.lines.map { l in
            SaleLineIn(line: l.line, quantity: max(l.quantity, 0),
                       unitPriceAgorot: l.price != l.original.unitPriceAgorot && l.quantity > 0 ? l.price : nil)
        } + d.added.filter { $0.quantity > 0 }.map {
            SaleLineIn(productId: $0.productId, quantity: $0.quantity, unitPriceAgorot: $0.price)
        }
    }

    /// The lower amount to send (nil: the items' total).
    public static func lowerTotal(_ d: SaleDraft) -> Int? {
        guard let typed = amountAgorot(d.amount), typed < itemsTotal(d) else { return nil }
        return typed
    }

    /// The manager's correction (`POST /v1/stall-ops/sales/{id}/edit`).
    public static func editBody(_ d: SaleDraft, clientUUID: String) -> SaleEditIn {
        SaleEditIn(clientUuid: clientUUID, lines: lines(d), method: d.method,
                   reason: d.reason.trimmingCharacters(in: .whitespacesAndNewlines), totalAgorot: lowerTotal(d))
    }

    /// The employee's request's sale part: the corrected details, or cancelling the sale.
    public static func ticketSale(_ d: SaleDraft, saleID: UUID, cancel: Bool) -> TicketSaleIn {
        cancel
            ? TicketSaleIn(saleId: saleID, action: .cancel)
            : TicketSaleIn(saleId: saleID, action: .edit, lines: lines(d), method: ticketMethod(d.method),
                           totalAgorot: lowerTotal(d))
    }

    private static func shekels(_ clean: String) -> Int? {
        guard !clean.isEmpty, let n = Double(clean), n.isFinite, n >= 0 else { return nil }
        return Int((n * 100).rounded())
    }

    private static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
    }
}

/// The words on a recorded sale (the web's badges), picked from the API's facts.
public enum SaleRowLogic {
    /// An employee may report it: not cancelled, not on a closed day, no request already waiting.
    public static func canReport(_ s: ManagedSaleOut) -> Bool {
        s.status != .cancelled && !s.locked && s.requestStatus != .pending
    }

    /// The receipt is held (flagged or waiting for a manager).
    public static func receiptHeld(_ s: ManagedSaleOut) -> Bool {
        s.proofStatus == "flagged" || s.proofStatus == "needs_review"
    }

    /// "חובתך לדווח" because no payment photo was taken (else: a fault on the receipt).
    public static func missingPhoto(_ s: ManagedSaleOut) -> Bool {
        (s.mustReport ?? false) && !receiptHeld(s)
    }

    /// How many of the day's sales the employee must report.
    public static func owed(_ sales: [ManagedSaleOut]) -> Int {
        sales.filter { $0.mustReport ?? false }.count
    }

    /// Where a locked sale's day is reopened: End of Day, or the till / stand closes.
    public static func reopensInDayEnd(_ s: ManagedSaleOut) -> Bool {
        s.lockedBy == nil || s.lockedBy == .dayEnd || s.lockedBy == .unknown
    }
}
