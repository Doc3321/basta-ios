import Foundation

// Pure rules behind the shop's back office screens (web `OrdersBoard.tsx`, `CatalogScreen.tsx`,
// `ShopSetup.tsx`): which order actions show, the board's fulfilment filter, the product form
// (what the owner types → `ShopProductIn`), the setup forms. The API checks everything again.
// Tested in `WP1ShopTests`.

// MARK: orders

/// The board's fulfilment filter ("סוג": הכול · איסוף · משלוח).
public enum OrderFulfilmentFilter: String, CaseIterable, Sendable, Hashable {
    case all, pickup, delivery

    public func matches(_ order: ShopOrderOut) -> Bool {
        switch self {
        case .all: true
        case .pickup: order.fulfilment != "delivery"
        case .delivery: order.fulfilment == "delivery"
        }
    }

    /// The columns for this filter: pickup orders never go out for delivery.
    public func columns(_ base: [OrderStatus]) -> [OrderStatus] {
        self == .pickup ? base.filter { $0 != .outForDelivery } : base
    }
}

public enum OrderActions {
    /// Statuses after which nothing more happens (`shop/logic.py::TERMINAL`).
    public static let terminal: Set<OrderStatus> = [.completed, .cancelled, .noShow]

    /// "שולם ב…" shows while unpaid and still going (the API: 409 `shop-already-paid`).
    public static func canMarkPaid(_ order: ShopOrderOut) -> Bool {
        let settled = order.paymentStatus == "paid" || order.paymentStatus == "refunded"
        return !settled && order.status != .cancelled && order.status != .awaitingPayment
    }

    /// The methods offered for paid at the stall or on delivery (the web's
    /// `offeredMethods(["cash", "bit", "card"])`): card only while the till takes card.
    public static var paidMethods: [PayMethod] {
        [PayMethod.cash, .bit, .card].filter { PayMethod.offered.contains($0) }
    }

    /// "החזר כספי" (managers): only a paid order.
    public static func canRefund(_ order: ShopOrderOut) -> Bool { order.paymentStatus == "paid" }

    /// The recipient message: a gift with the recipient's phone, while the order is open.
    public static func canMessageRecipient(_ order: ShopOrderOut) -> Bool {
        guard order.gift, let phone = order.recipientPhone, !phone.isEmpty else { return false }
        return !terminal.contains(order.status)
    }

    public static let messageLimit = 500

    /// The text to send (trimmed), nil when empty or too long.
    public static func message(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= messageLimit else { return nil }
        return t
    }

    /// The note to save, nil when it didn't change.
    public static func notePatch(original: String?, edited: String) -> ShopOrderPatch? {
        let t = edited.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t != (original ?? "").trimmingCharacters(in: .whitespacesAndNewlines), t.count <= 1000 else { return nil }
        return ShopOrderPatch(staffNote: t)
    }

    /// The history lines the sheet shows (moves, paid, refunded), oldest first.
    public static func timeline(_ order: ShopOrderOut) -> [ShopOrderEventOut] {
        (order.events ?? [])
            .filter { ["status", "paid", "refunded", "recipient_message"].contains($0.kind) }
            .sorted { $0.at < $1.at }
    }

    /// The bulk bar's moves (the web's "סימון מוכנות" and "אישור").
    public static let bulkTargets: [OrderStatus] = [.ready, .confirmed]

    /// How many of the chosen orders can move to `target` (the rest are skipped by the API).
    public static func movable(_ orders: [ShopOrderOut], to target: OrderStatus) -> Int {
        orders.filter { OrderFlow.moves($0.status, fulfilment: $0.fulfilment).contains(target) }.count
    }
}

// MARK: numbers the owner types

public enum FormNumber {
    /// A whole number in range, nil when empty or invalid. `optional` tells empty apart: the
    /// caller decides whether empty is allowed.
    public static func int(_ text: String, in range: ClosedRange<Int>) -> Int? {
        let t = Bidi.strip(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let v = Int(t), range.contains(v) else { return nil }
        return v
    }

    public static func isEmpty(_ text: String) -> Bool {
        Bidi.strip(text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Hours as typed ("1.5", "2,5") in whole minutes.
    public static func hoursToMinutes(_ text: String) -> Int? {
        let t = Bidi.strip(text).trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        if t.isEmpty { return 0 }
        guard let h = Double(t), h >= 0, h.isFinite else { return nil }
        return Int((h * 60).rounded())
    }

    /// Minutes as hours text ("90" → "1.5", "0" → "").
    public static func minutesToHours(_ minutes: Int) -> String {
        minutes <= 0 ? "" : NumberText.decimal(Double(minutes) / 60, maxFraction: 2).replacingOccurrences(of: ",", with: "")
    }

    /// An amount that may be negative ("-5", "−2.5"), in agorot; empty is 0.
    public static func signedAgorot(_ text: String) -> Int? {
        var t = Bidi.strip(text).trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return 0 }
        var negative = false
        if t.hasPrefix("-") || t.hasPrefix(NumberText.minus) {
            negative = true
            t.removeFirst()
        }
        guard let v = Money.parse(t) else { return nil }
        return negative ? -v : v
    }

    /// Agorot as the text field's value ("12.5"; negatives with "-").
    public static func agorotText(_ agorot: Int) -> String {
        let body = HandoverMath.cashInput(abs(agorot))
        return agorot < 0 ? "-" + body : body
    }

    /// An optional amount: empty → nil (allowed), else parsed (`.failure` when invalid).
    public static func optionalAgorot(_ text: String, max: Int) -> Result<Int?, FormNumberError> {
        if isEmpty(text) { return .success(nil) }
        guard let v = Money.parse(text), v >= 0, v <= max else { return .failure(.invalid) }
        return .success(v)
    }
}

public enum FormNumberError: Error, Sendable, Equatable { case invalid }

/// "08:30" ↔ minutes after midnight, for the time pickers (a UTC reference day, so the
/// picker shows the clock time exactly, never shifted by daylight saving).
public enum ClockMinutes {
    public static let zone = TimeZone(identifier: "UTC") ?? .current
    private static let reference = Date(timeIntervalSince1970: 0)

    public static func date(_ minutes: Int) -> Date {
        reference.addingTimeInterval(TimeInterval(max(0, min(minutes, 1439)) * 60))
    }

    public static func minutes(_ date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

// MARK: the product form

public enum ProductFormIssue: Error, Sendable, Hashable {
    case nameRequired, nameTooLong, priceInvalid, dailyStockInvalid, maxPerOrderInvalid, leadInvalid
    case weekdaysEmpty, rangesInvalid, textTooLong
    case optionNameMissing, optionChoicesMissing, choiceNameMissing, choiceDeltaInvalid, tooManyOptions
}

public struct ProductChoiceRow: Sendable, Hashable, Identifiable {
    public let id: UUID
    public var key: String
    public var nameHe: String
    public var nameEn: String
    public var deltaText: String

    public init(key: String, nameHe: String = "", nameEn: String = "", deltaText: String = "") {
        id = UUID()
        self.key = key
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.deltaText = deltaText
    }
}

public struct ProductOptionRow: Sendable, Hashable, Identifiable {
    public let id: UUID
    public var key: String
    public var nameHe: String
    public var nameEn: String
    public var required: Bool
    public var multi: Bool
    /// Kept as it was (the web's editor doesn't change it).
    public var max: Int?
    public var choices: [ProductChoiceRow]

    public init(key: String, nameHe: String = "", nameEn: String = "", required: Bool = false, multi: Bool = false,
                max: Int? = nil, choices: [ProductChoiceRow]) {
        id = UUID()
        self.key = key
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.required = required
        self.multi = multi
        self.max = max
        self.choices = choices
    }

    /// A new choice with a key no other choice in this group has.
    public mutating func addChoice() {
        guard choices.count < ProductForm.maxChoices else { return }
        let key = ProductForm.uniqueKey(prefix: "c", taken: Set(choices.map(\.key)))
        choices.append(ProductChoiceRow(key: key))
    }
}

public struct ProductRangeRow: Sendable, Hashable, Identifiable {
    public let id: UUID
    public var start: LocalDate
    public var end: LocalDate

    public init(start: LocalDate, end: LocalDate) {
        id = UUID()
        self.start = start
        self.end = end
    }
}

/// The product sheet as the owner sees it. Built from the product (or empty for a new one),
/// turned back into the whole `ShopProductIn` by `build()` (the SKU, barcode, kind and
/// position ride along unchanged, since `PUT` replaces every field).
public struct ProductForm: Sendable, Hashable {
    public static let maxOptions = 10
    public static let maxChoices = 30
    public static let maxPhotos = 8
    public static let maxRanges = 20

    public var nameHe = ""
    public var nameEn = ""
    public var descriptionHe = ""
    public var descriptionEn = ""
    public var priceText = ""
    public var categoryId: UUID?
    public var dailyStockText = ""
    public var maxPerOrderText = ""
    public var leadHoursText = ""
    public var tags = ""
    public var allergens = ""
    public var availability: ShopAvailabilityKind = .always
    public var weekdays: Set<Int> = []
    public var ranges: [ProductRangeRow] = []
    public var options: [ProductOptionRow] = []
    public var hidden = false
    public var loyalty = true
    public var photoIds: [UUID] = []
    // Not on the sheet, sent back as they were.
    public var sku: String?
    public var barcode: String?
    public var kind: String?
    public var position = 0

    public init() {}

    public init(product p: ShopProductDetailOut) {
        nameHe = p.nameHe
        nameEn = p.nameEn
        descriptionHe = p.descriptionHe ?? ""
        descriptionEn = p.descriptionEn ?? ""
        priceText = ProductPrice.text(p.priceAgorot)
        categoryId = p.categoryId
        dailyStockText = p.dailyStock.map(String.init) ?? ""
        maxPerOrderText = p.maxPerOrder.map(String.init) ?? ""
        leadHoursText = FormNumber.minutesToHours(p.leadMinutes)
        tags = p.tags ?? ""
        allergens = p.allergens ?? ""
        let kind = p.availability.kind ?? .always
        availability = kind == .unknown ? .always : kind
        weekdays = Set(p.availability.weekdays ?? [])
        ranges = (p.availability.ranges ?? []).map { ProductRangeRow(start: $0.start, end: $0.end) }
        options = p.options.map { ProductForm.row($0) }
        hidden = p.hidden
        loyalty = p.loyalty
        photoIds = p.photos.map(\.id)
        sku = p.sku
        barcode = p.barcode
        self.kind = p.kind
        position = p.position
    }

    static func row(_ g: ShopOptionGroupIn) -> ProductOptionRow {
        let choices = g.choices.map { ProductForm.choiceRow($0) }
        return ProductOptionRow(
            key: g.key, nameHe: g.nameHe, nameEn: g.nameEn ?? "", required: g.required ?? false,
            multi: g.multi ?? false, max: g.max, choices: choices)
    }

    static func choiceRow(_ c: ShopChoiceIn) -> ProductChoiceRow {
        let delta = c.deltaAgorot ?? 0
        let text = delta == 0 ? "" : FormNumber.agorotText(delta)
        return ProductChoiceRow(key: c.key, nameHe: c.nameHe, nameEn: c.nameEn ?? "", deltaText: text)
    }

    /// `c1`, `c2`, … (or `g1`, …) not yet taken.
    public static func uniqueKey(prefix: String, taken: Set<String>) -> String {
        var n = taken.count + 1
        while taken.contains("\(prefix)\(n)") { n += 1 }
        return "\(prefix)\(n)"
    }

    /// "קבוצת אפשרויות חדשה": one empty choice to fill in.
    public mutating func addOption() {
        guard options.count < Self.maxOptions else { return }
        let key = Self.uniqueKey(prefix: "g", taken: Set(options.map(\.key)))
        options.append(ProductOptionRow(key: key, choices: [ProductChoiceRow(key: "c1")]))
    }

    /// A date range starting on `from` (one day).
    public mutating func addRange(from day: LocalDate) {
        guard ranges.count < Self.maxRanges else { return }
        ranges.append(ProductRangeRow(start: day, end: day))
    }

    /// The owner's text wins; an empty field takes the draft's (never the price).
    public mutating func apply(_ draft: ProductDraftOut) {
        func fill(_ mine: String, _ theirs: String?) -> String {
            mine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (theirs ?? "") : mine
        }
        nameHe = fill(nameHe, draft.nameHe)
        nameEn = fill(nameEn, draft.nameEn)
        descriptionHe = fill(descriptionHe, draft.descriptionHe)
        descriptionEn = fill(descriptionEn, draft.descriptionEn)
        tags = fill(tags, draft.tags)
        if categoryId == nil { categoryId = draft.categoryId }
    }

    /// The first thing that stops a save, nil when it can be saved.
    public var issue: ProductFormIssue? {
        if case .failure(let issue) = build() { return issue }
        return nil
    }

    public func build() -> Result<ShopProductEditIn, ProductFormIssue> {
        let name = trimmed(nameHe)
        if name.isEmpty { return .failure(.nameRequired) }
        if name.count > 120 || trimmed(nameEn).count > 120 { return .failure(.nameTooLong) }
        guard let price = ProductPrice.parse(priceText) else { return .failure(.priceInvalid) }
        if trimmed(descriptionHe).count > 2000 || trimmed(descriptionEn).count > 2000
            || trimmed(tags).count > 200 || trimmed(allergens).count > 200 {
            return .failure(.textTooLong)
        }
        var body = ShopProductEditIn(nameHe: name, priceAgorot: price)
        body.nameEn = trimmed(nameEn)
        body.descriptionHe = trimmed(descriptionHe)
        body.descriptionEn = trimmed(descriptionEn)
        body.categoryId = categoryId
        if !FormNumber.isEmpty(dailyStockText) {
            guard let v = FormNumber.int(dailyStockText, in: 0...100_000) else { return .failure(.dailyStockInvalid) }
            body.dailyStock = v
        }
        if !FormNumber.isEmpty(maxPerOrderText) {
            guard let v = FormNumber.int(maxPerOrderText, in: 1...1000) else { return .failure(.maxPerOrderInvalid) }
            body.maxPerOrder = v
        }
        guard let lead = FormNumber.hoursToMinutes(leadHoursText), lead <= 20_160 else { return .failure(.leadInvalid) }
        body.leadMinutes = lead
        body.tags = trimmed(tags)
        body.allergens = trimmed(allergens)
        switch availabilityResult() {
        case .success(let a): body.availability = a
        case .failure(let issue): return .failure(issue)
        }
        switch optionsResult() {
        case .success(let groups): body.options = groups
        case .failure(let issue): return .failure(issue)
        }
        body.hidden = hidden
        body.loyalty = loyalty
        body.photoIds = Array(photoIds.prefix(Self.maxPhotos))
        body.sku = sku
        body.barcode = barcode
        body.kind = kind
        body.position = position
        return .success(body)
    }

    private func availabilityResult() -> Result<ShopAvailabilityIn, ProductFormIssue> {
        switch availability {
        case .weekdays:
            if weekdays.isEmpty { return .failure(.weekdaysEmpty) }
            return .success(ShopAvailabilityIn(kind: .weekdays, weekdays: weekdays.sorted()))
        case .dates:
            if ranges.isEmpty || ranges.contains(where: { $0.end < $0.start }) { return .failure(.rangesInvalid) }
            let list = ranges.map { ShopDateRange(start: $0.start, end: $0.end) }
            return .success(ShopAvailabilityIn(kind: .dates, ranges: list))
        case .always, .unknown:
            return .success(ShopAvailabilityIn(kind: .always))
        }
    }

    private func optionsResult() -> Result<[ShopOptionGroupIn], ProductFormIssue> {
        if options.count > Self.maxOptions { return .failure(.tooManyOptions) }
        var groups: [ShopOptionGroupIn] = []
        for g in options {
            let name = trimmed(g.nameHe)
            if name.isEmpty || name.count > 80 { return .failure(.optionNameMissing) }
            if g.choices.isEmpty || g.choices.count > Self.maxChoices { return .failure(.optionChoicesMissing) }
            var choices: [ShopChoiceIn] = []
            for c in g.choices {
                let cname = trimmed(c.nameHe)
                if cname.isEmpty || cname.count > 80 { return .failure(.choiceNameMissing) }
                guard let delta = FormNumber.signedAgorot(c.deltaText), abs(delta) <= 1_000_000 else {
                    return .failure(.choiceDeltaInvalid)
                }
                choices.append(ShopChoiceIn(key: c.key, nameHe: cname, nameEn: trimmed(c.nameEn), deltaAgorot: delta))
            }
            groups.append(ShopOptionGroupIn(
                key: g.key, nameHe: name, nameEn: trimmed(g.nameEn), choices: choices, multi: g.multi,
                required: g.required, max: g.max))
        }
        return .success(groups)
    }

    private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension ShopOptionGroupIn {
    /// A group with English names (the editor's).
    public init(key: String, nameHe: String, nameEn: String, choices: [ShopChoiceIn], multi: Bool, required: Bool, max: Int?) {
        self.key = key
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.choices = choices
        self.multi = multi
        self.required = required
        self.max = max
    }
}

extension ShopChoiceIn {
    public init(key: String, nameHe: String, nameEn: String, deltaAgorot: Int) {
        self.key = key
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.deltaAgorot = deltaAgorot
    }
}

// MARK: shop setup

public enum SetupIssue: Error, Sendable, Hashable {
    case placeNameMissing, zoneNameMissing, slotTimesInvalid, capacityInvalid, amountInvalid
    case rewardAmountMissing, textTooLong
}

public struct SlotRow: Sendable, Hashable, Identifiable {
    public let id: UUID
    public var serverID: UUID?
    public var startMinute: Int
    public var endMinute: Int
    public var capacityText: String
    public var weekdays: [Int]
    public var active: Bool

    public init(serverID: UUID? = nil, startMinute: Int = 480, endMinute: Int = 600, capacity: Int? = nil,
                weekdays: [Int] = [], active: Bool = true) {
        id = UUID()
        self.serverID = serverID
        self.startMinute = startMinute
        self.endMinute = endMinute
        capacityText = capacity.map(String.init) ?? ""
        self.weekdays = weekdays
        self.active = active
    }

    init(_ out: ShopSlotOut) {
        self.init(serverID: out.id, startMinute: out.startMinute, endMinute: out.endMinute, capacity: out.capacity,
                  weekdays: out.weekdays ?? [], active: out.active ?? true)
    }

    func build() -> Result<ShopSlotIn, SetupIssue> {
        guard (0...1439).contains(startMinute), endMinute > startMinute, endMinute <= 1440 else {
            return .failure(.slotTimesInvalid)
        }
        var capacity: Int?
        if !FormNumber.isEmpty(capacityText) {
            guard let v = FormNumber.int(capacityText, in: 1...10_000) else { return .failure(.capacityInvalid) }
            capacity = v
        }
        return .success(ShopSlotIn(id: serverID, startMinute: startMinute, endMinute: endMinute, capacity: capacity,
                                   weekdays: weekdays, active: active))
    }
}

func buildSlots(_ rows: [SlotRow]) -> Result<[ShopSlotIn], SetupIssue> {
    var out: [ShopSlotIn] = []
    for row in rows {
        switch row.build() {
        case .success(let s): out.append(s)
        case .failure(let issue): return .failure(issue)
        }
    }
    return .success(out)
}

public struct SaleDayRow: Sendable, Hashable, Identifiable {
    public let id: UUID
    public var serverID: UUID?
    /// 0 = Sunday; nil for a one-off date.
    public var weekday: Int?
    public var onDate: LocalDate?
    public var cutoffDaysBefore: Int
    public var cutoffMinute: Int
    public var closed: Bool
    public var labelHe: String?
    public var labelEn: String?

    /// The web's new row: Friday, order by the day before at 22:00.
    public init(weekday: Int = 5) {
        id = UUID()
        self.weekday = weekday
        cutoffDaysBefore = 1
        cutoffMinute = 1320
        closed = false
    }

    init(_ out: ShopSaleDayOut) {
        id = UUID()
        serverID = out.id
        weekday = out.weekday
        onDate = out.onDate
        cutoffDaysBefore = out.cutoffDaysBefore ?? 1
        cutoffMinute = out.cutoffMinute ?? 1320
        closed = out.closed ?? false
        labelHe = out.labelHe
        labelEn = out.labelEn
    }

    var input: ShopSaleDayIn {
        ShopSaleDayIn(id: serverID, weekday: onDate == nil ? weekday : nil, onDate: onDate,
                      cutoffDaysBefore: max(0, min(cutoffDaysBefore, 14)), cutoffMinute: max(0, min(cutoffMinute, 1439)),
                      closed: closed, labelHe: labelHe, labelEn: labelEn)
    }
}

public struct PlaceRow: Sendable, Hashable, Identifiable {
    public let id: UUID
    public var serverID: UUID?
    public var nameHe: String
    public var nameEn: String
    public var address: String
    public var notes: String?
    public var branchId: UUID?
    public var active: Bool
    public var slots: [SlotRow]

    public init(branchId: UUID? = nil) {
        id = UUID()
        nameHe = ""
        nameEn = ""
        address = ""
        self.branchId = branchId
        active = true
        slots = []
    }

    init(_ out: ShopLocationOut) {
        id = UUID()
        serverID = out.id
        nameHe = out.nameHe
        nameEn = out.nameEn ?? ""
        address = out.address ?? ""
        notes = out.notes
        branchId = out.branchId
        active = out.active ?? true
        slots = out.slots.map { SlotRow($0) }
    }

    func build() -> Result<ShopLocationIn, SetupIssue> {
        let name = nameHe.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return .failure(.placeNameMissing) }
        if name.count > 80 || address.count > 200 { return .failure(.textTooLong) }
        switch buildSlots(slots) {
        case .failure(let issue): return .failure(issue)
        case .success(let s):
            let addr = address.trimmingCharacters(in: .whitespacesAndNewlines)
            return .success(ShopLocationIn(
                id: serverID, nameHe: name, nameEn: nameEn.trimmingCharacters(in: .whitespacesAndNewlines),
                address: addr.isEmpty ? nil : addr, notes: notes, branchId: branchId, active: active, slots: s))
        }
    }
}

public struct ZoneRow: Sendable, Hashable, Identifiable {
    public let id: UUID
    public var serverID: UUID?
    public var nameHe: String
    public var nameEn: String
    /// Cities and neighbourhoods, separated by commas.
    public var areasText: String
    public var feeText: String
    public var minimumText: String
    public var freeOverText: String
    public var branchId: UUID?
    public var weekdays: [Int]
    public var active: Bool
    public var slots: [SlotRow]

    public init(branchId: UUID? = nil) {
        id = UUID()
        nameHe = ""
        nameEn = ""
        areasText = ""
        feeText = ""
        minimumText = ""
        freeOverText = ""
        self.branchId = branchId
        weekdays = []
        active = true
        slots = []
    }

    init(_ out: ShopZoneOut) {
        id = UUID()
        serverID = out.id
        nameHe = out.nameHe
        nameEn = out.nameEn ?? ""
        areasText = (out.areas ?? []).joined(separator: ", ")
        feeText = (out.feeAgorot ?? 0) == 0 ? "" : HandoverMath.cashInput(out.feeAgorot ?? 0)
        minimumText = (out.minOrderAgorot ?? 0) == 0 ? "" : HandoverMath.cashInput(out.minOrderAgorot ?? 0)
        freeOverText = out.freeOverAgorot.map(HandoverMath.cashInput) ?? ""
        branchId = out.branchId
        weekdays = out.weekdays ?? []
        active = out.active ?? true
        slots = out.slots.map { SlotRow($0) }
    }

    /// The areas as a list: trimmed, empty pieces dropped.
    public var areas: [String] {
        areasText.split(whereSeparator: { $0 == "," || $0 == "،" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    func build() -> Result<ShopZoneIn, SetupIssue> {
        let name = nameHe.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return .failure(.zoneNameMissing) }
        if name.count > 80 || areas.count > 200 { return .failure(.textTooLong) }
        guard case .success(let fee) = FormNumber.optionalAgorot(feeText, max: 1_000_000),
              case .success(let minimum) = FormNumber.optionalAgorot(minimumText, max: 10_000_000),
              case .success(let freeOver) = FormNumber.optionalAgorot(freeOverText, max: 10_000_000)
        else { return .failure(.amountInvalid) }
        switch buildSlots(slots) {
        case .failure(let issue): return .failure(issue)
        case .success(let s):
            return .success(ShopZoneIn(
                id: serverID, nameHe: name, nameEn: nameEn.trimmingCharacters(in: .whitespacesAndNewlines),
                areas: areas, feeAgorot: fee ?? 0, minOrderAgorot: minimum ?? 0, freeOverAgorot: freeOver,
                branchId: branchId, weekdays: weekdays, active: active, slots: s))
        }
    }
}

/// "ימי מכירה, איסוף ומשלוחים" as one form; `build()` is the whole `PUT` body (rows keep ids).
public struct FulfilmentForm: Sendable, Hashable {
    public static let maxSaleDays = 60
    public static let maxPlaces = 20
    public static let maxZones = 40
    public static let maxSlots = 40

    public var saleDays: [SaleDayRow]
    public var places: [PlaceRow]
    public var zones: [ZoneRow]

    public init(_ out: ShopFulfilmentOut? = nil) {
        saleDays = (out?.saleDays ?? []).map { SaleDayRow($0) }
        places = (out?.locations ?? []).map { PlaceRow($0) }
        zones = (out?.zones ?? []).map { ZoneRow($0) }
    }

    public var issue: SetupIssue? {
        if case .failure(let issue) = build() { return issue }
        return nil
    }

    public func build() -> Result<ShopFulfilmentIn, SetupIssue> {
        var locations: [ShopLocationIn] = []
        for p in places {
            switch p.build() {
            case .success(let l): locations.append(l)
            case .failure(let issue): return .failure(issue)
            }
        }
        var zoneIns: [ShopZoneIn] = []
        for z in zones {
            switch z.build() {
            case .success(let v): zoneIns.append(v)
            case .failure(let issue): return .failure(issue)
            }
        }
        return .success(ShopFulfilmentIn(saleDays: saleDays.map(\.input), locations: locations, zones: zoneIns))
    }
}

public enum ShopSettingsRules {
    /// The pay-later methods the form offers: cash, Bit (card while the till takes card), and
    /// whatever is already chosen.
    public static func methods(selected: [String]) -> [String] {
        let base = ["cash", "bit", "card"].filter { m in
            m != "card" || PaymentFlags.cardEnabled || selected.contains(m)
        }
        return base + selected.filter { !base.contains($0) }
    }

    public static func toggled(_ method: String, in list: [String]) -> [String] {
        list.contains(method) ? list.filter { $0 != method } : list + [method]
    }

    /// The body to send: bounds kept, the intros trimmed.
    public static func clean(_ s: ShopSettingsIn) -> Result<ShopSettingsIn, SetupIssue> {
        var out = s
        out.daysAhead = max(0, min(s.daysAhead ?? 14, 60))
        out.voidWindowMinutes = max(0, min(s.voidWindowMinutes ?? 10, 240))
        out.introHe = (s.introHe ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        out.introEn = (s.introEn ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if (out.introHe ?? "").count > 1000 || (out.introEn ?? "").count > 1000 { return .failure(.textTooLong) }
        return .success(out)
    }
}

public enum LoyaltyRules {
    /// The body to send: an amount reward needs its amount (₪0.01–₪10,000); a free item drops it.
    public static func build(_ form: LoyaltyProgramIn, amountText: String) -> Result<LoyaltyProgramIn, SetupIssue> {
        var out = form
        out.punchesNeeded = max(2, min(form.punchesNeeded ?? 10, 50))
        out.titleHe = (form.titleHe ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        out.titleEn = (form.titleEn ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if (out.titleHe ?? "").count > 80 || (out.titleEn ?? "").count > 80 { return .failure(.textTooLong) }
        if form.rewardKind == "amount" {
            guard let v = Money.parse(amountText), v >= 1, v <= 1_000_000 else { return .failure(.rewardAmountMissing) }
            out.rewardAmountAgorot = v
        } else {
            out.rewardAmountAgorot = nil
        }
        return .success(out)
    }
}
