import Foundation

/// Idempotency keys for till writes, the web POS's format (`shop-logic.ts::clientUuid`):
/// "sale-<32 alphanumerics>". A replay from the offline queue sends the same key, and the API's
/// `INSERT ... ON CONFLICT DO NOTHING` returns the original.
public enum ClientUUID {
    public static func make(_ prefix: String, uuid: UUID = UUID()) -> String {
        let raw = uuid.uuidString.filter { $0.isLetter || $0.isNumber }
        return "\(prefix)-\(raw.prefix(32))"
    }

    /// The API's pattern: 8–64 of `[A-Za-z0-9_-]`.
    public static func isValid(_ value: String) -> Bool {
        (8...64).contains(value.count)
            && value.unicodeScalars.allSatisfy {
                ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0)
                    || $0 == "_" || $0 == "-"
            }
    }
}

/// One cart line: a product with the chosen options, priced with the options' deltas.
public struct CartLine: Sendable, Hashable, Identifiable {
    public let item: PosCatalogItem
    /// Chosen choice keys per option group key.
    public let choices: [String: [String]]
    public var quantity: Int
    /// A discount on this line (agorot), with the reason from the business's list.
    public var discountAgorot: Int = 0
    public var discountReason: String?
    public var discountNote: String?

    public var id: String { CartLine.key(item.productId, choices) }

    public var unitAgorot: Int { Cart.unitPrice(item, choices) }
    /// Before the discount.
    public var grossAgorot: Int { unitAgorot * quantity }
    public var totalAgorot: Int { grossAgorot - min(discountAgorot, grossAgorot) }

    /// The discount as the API measures it (against the list price), in basis points.
    public var discountPctBps: Int {
        DiscountRules.line(
            listPrice: DiscountRules.listPrice(item), unitPrice: unitAgorot, quantity: quantity,
            extra: discountAgorot
        ).pctBps
    }

    static func key(_ product: UUID, _ choices: [String: [String]]) -> String {
        let parts = choices.keys.sorted().map { "\($0)=\(choices[$0]!.sorted().joined(separator: ","))" }
        return product.uuidString + "|" + parts.joined(separator: ";")
    }

    /// "גדול, עטיפה" — the choice names the API stores on the sale line.
    public func optionsLabel(locale: AppLocale) -> String {
        var names: [String] = []
        for group in item.options {
            for key in choices[group.key] ?? [] {
                if let choice = group.choices.first(where: { $0.key == key }) {
                    names.append(choice.name(locale: locale.rawValue))
                }
            }
        }
        return names.joined(separator: ", ")
    }
}

/// A combination in the cart at the owner's price (the server splits it over its components):
/// never a discount, so no reason.
public struct CartCombo: Sendable, Hashable, Identifiable {
    public let combo: PosCatalogCombo
    public var quantity: Int

    public var id: UUID { combo.comboId }
    public var totalAgorot: Int { combo.priceAgorot * quantity }
}

/// The till's cart. Pure value type; the POS model owns one.
public struct Cart: Sendable, Hashable {
    public private(set) var lines: [CartLine] = []
    public private(set) var combos: [CartCombo] = []
    public var phone: String = ""

    public init() {}

    public var totalAgorot: Int {
        lines.reduce(0) { $0 + $1.totalAgorot } + combos.reduce(0) { $0 + $1.totalAgorot }
    }
    public var discountAgorot: Int { lines.reduce(0) { $0 + min($1.discountAgorot, $1.grossAgorot) } }
    public var count: Int { lines.reduce(0) { $0 + $1.quantity } + combos.reduce(0) { $0 + $1.quantity } }
    public var isEmpty: Bool { lines.isEmpty && combos.isEmpty }

    public static func unitPrice(_ item: PosCatalogItem, _ choices: [String: [String]]) -> Int {
        var price = item.priceAgorot
        for group in item.options {
            for key in choices[group.key] ?? [] {
                price += group.choices.first(where: { $0.key == key })?.deltaAgorot ?? 0
            }
        }
        return max(0, price)
    }

    /// Required option groups the cashier hasn't picked yet (keys).
    public static func missingRequired(_ item: PosCatalogItem, _ choices: [String: [String]]) -> [String] {
        item.options.filter { ($0.required ?? false) && (choices[$0.key] ?? []).isEmpty }.map(\.key)
    }

    /// Adds one; the same product with the same choices stacks.
    public mutating func add(_ item: PosCatalogItem, choices: [String: [String]] = [:]) {
        let key = CartLine.key(item.productId, choices)
        if let i = lines.firstIndex(where: { $0.id == key }) {
            lines[i].quantity = min(500, lines[i].quantity + 1)
        } else {
            lines.append(CartLine(item: item, choices: choices, quantity: 1))
        }
    }

    public mutating func setQuantity(_ id: String, _ quantity: Int) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        if quantity <= 0 {
            lines.remove(at: i)
        } else {
            lines[i].quantity = min(500, quantity)
            lines[i].discountAgorot = min(lines[i].discountAgorot, lines[i].grossAgorot)
        }
    }

    /// Sets (or, with 0, removes) a line's discount and its reason.
    public mutating func setDiscount(_ id: String, agorot: Int, reason: String?, note: String?) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        let amount = min(max(agorot, 0), lines[i].grossAgorot)
        lines[i].discountAgorot = amount
        lines[i].discountReason = amount > 0 ? reason : nil
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        lines[i].discountNote = amount > 0 && !trimmed.isEmpty ? trimmed : nil
    }

    public mutating func clear() {
        lines.removeAll()
        combos.removeAll()
        phone = ""
    }

    // MARK: combinations

    /// Adds `times` × a combination; the same one stacks.
    public mutating func addCombo(_ combo: PosCatalogCombo, times: Int = 1) {
        guard times > 0 else { return }
        if let i = combos.firstIndex(where: { $0.combo.comboId == combo.comboId }) {
            combos[i].quantity = min(500, combos[i].quantity + times)
        } else {
            combos.append(CartCombo(combo: combo, quantity: min(500, times)))
        }
    }

    public mutating func setComboQuantity(_ id: UUID, _ quantity: Int) {
        guard let i = combos.firstIndex(where: { $0.id == id }) else { return }
        if quantity <= 0 { combos.remove(at: i) } else { combos[i].quantity = min(500, quantity) }
    }

    /// Units per product on plain lines (no options, no discount): what a combination may
    /// replace, like the web till.
    public var looseUnits: [UUID: Int] {
        var out: [UUID: Int] = [:]
        for line in lines where line.discountAgorot == 0 && line.choices.values.allSatisfy(\.isEmpty) {
            out[line.item.productId, default: 0] += line.quantity
        }
        return out
    }

    /// "נמצא שילוב": the best combination the plain lines make up (only combinations the owner
    /// marked to suggest), or nil.
    public func comboSuggestion(_ catalog: [PosCatalogCombo], prices: [UUID: Int], locale: String) -> ComboLogic.Suggestion? {
        let defs = catalog.filter(\.suggest).map { ComboLogic.Def($0, locale: locale) }
        return ComboLogic.suggest(looseUnits, combos: defs, prices: prices).first
    }

    /// Swaps the suggestion's components (first lines first) for the combination.
    public mutating func apply(_ suggestion: ComboLogic.Suggestion, combo: PosCatalogCombo) {
        guard suggestion.times > 0, combo.comboId == suggestion.comboId else { return }
        var need: [UUID: Int] = [:]
        for c in ComboLogic.merged(combo.components) { need[c.productId] = c.quantity * suggestion.times }
        var kept: [CartLine] = []
        for var line in lines {
            let plain = line.discountAgorot == 0 && line.choices.values.allSatisfy(\.isEmpty)
            if plain, let n = need[line.item.productId], n > 0 {
                let take = min(n, line.quantity)
                need[line.item.productId] = n - take
                line.quantity -= take
            }
            if line.quantity > 0 { kept.append(line) }
        }
        lines = kept
        addCombo(combo, times: suggestion.times)
    }

    /// The `combos` of `POST /v1/pos/sales`.
    public var saleCombos: [PosComboIn] {
        combos.map { PosComboIn(comboId: $0.combo.comboId, quantity: $0.quantity) }
    }

    /// The `items` of `POST /v1/pos/sales`, as the web till sends them.
    public func saleItems(locale: AppLocale) -> [PosItemIn] {
        lines.map { line in
            let label = line.optionsLabel(locale: locale)
            let discount = min(line.discountAgorot, line.grossAgorot)
            return PosItemIn(
                productId: line.item.productId, quantity: line.quantity,
                unitPriceAgorot: line.unitAgorot, options: label.isEmpty ? [] : [label],
                discountAgorot: discount > 0 ? discount : nil,
                discountReason: discount > 0 ? line.discountReason : nil,
                discountNote: discount > 0 ? line.discountNote : nil)
        }
    }

    /// The lines of a Pay by QR checkout (the amount is locked on the server from these).
    /// A QR checkout carries no discount reasons, so the till offers it only without discounts.
    public func qrItems(locale: AppLocale) -> [QrItemIn] {
        lines.map { line in
            let label = line.optionsLabel(locale: locale)
            return QrItemIn(
                productId: line.item.productId, quantity: line.quantity,
                unitPriceAgorot: line.unitAgorot, options: label.isEmpty ? [] : [label])
        }
    }

    /// Pay by QR is for carts without discounts or combinations (see `qrItems`).
    public var qrAllowed: Bool { !isEmpty && discountAgorot == 0 && combos.isEmpty }

    /// Lines with a discount but no reason yet (the sheet asks before paying).
    public var discountsMissingReason: [CartLine] {
        lines.filter { $0.discountAgorot > 0 && ($0.discountReason ?? "").isEmpty }
    }
}

/// Order statuses on the board (`shop/logic.py::TRANSITIONS`, mirrored like the web's
/// `shop-logic.ts`).
public enum OrderFlow {
    /// The one-tap "advance" (the swipe action).
    public static func next(_ status: OrderStatus, fulfilment: String) -> OrderStatus? {
        switch status {
        case .new: .confirmed
        case .confirmed: .preparing
        case .preparing: .ready
        case .ready: fulfilment == "delivery" ? .outForDelivery : .completed
        case .outForDelivery, .noShow: .completed
        default: nil
        }
    }

    /// Every move allowed from `status`.
    public static func moves(_ status: OrderStatus, fulfilment: String) -> [OrderStatus] {
        let table: [OrderStatus: [OrderStatus]] = [
            .awaitingPayment: [.cancelled],
            .new: [.confirmed, .preparing, .ready, .cancelled],
            .confirmed: [.preparing, .ready, .cancelled, .noShow],
            .preparing: [.ready, .cancelled],
            .ready: [.outForDelivery, .completed, .noShow, .cancelled],
            .outForDelivery: [.completed, .ready, .cancelled],
            .noShow: [.completed],
        ]
        return (table[status] ?? []).filter { $0 != .outForDelivery || fulfilment == "delivery" }
    }

    /// The board's columns, in order.
    public static let columns: [OrderStatus] = [.new, .confirmed, .preparing, .ready, .outForDelivery, .completed]

    public static func isOpen(_ status: OrderStatus) -> Bool {
        ![.completed, .cancelled, .noShow, .unknown].contains(status)
    }
}
