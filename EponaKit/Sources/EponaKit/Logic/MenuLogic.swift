import Foundation

// Pure rules behind the menu editor, the till's tile layout, combinations, shift handover,
// decisions and competitions. Mirrored from the web (`components/shop/menu-logic.ts`,
// `combo-logic.ts`, `stall-ops/Handover.tsx`, `competitions/Competitions.tsx`) and the API
// (`shop/menu.py::arrange`, `shop/combos.py`). Unit-tested in `MenuLogicTests`.

// MARK: tile colours

/// The colour tokens a tile may take (`menu-logic.ts::TILE_COLORS`); the app maps each to a
/// brand token, never a literal colour.
public enum MenuColor: String, CaseIterable, Sendable, Hashable {
    case meadow, gallop, hay, info, success, warning, danger

    public init?(token: String?) {
        guard let token, let c = MenuColor(rawValue: token) else { return nil }
        self = c
    }
}

// MARK: combinations

public enum ComboLogic {
    /// A combination as the suggestion sees it.
    public struct Def: Sendable, Hashable {
        public let comboId: UUID
        public let name: String
        public let priceAgorot: Int
        public let components: [PosComboComponent]

        public init(comboId: UUID, name: String, priceAgorot: Int, components: [PosComboComponent]) {
            self.comboId = comboId
            self.name = name
            self.priceAgorot = priceAgorot
            self.components = components
        }

        public init(_ combo: PosCatalogCombo, locale: String) {
            self.init(comboId: combo.comboId, name: combo.name(locale: locale), priceAgorot: combo.priceAgorot,
                      components: combo.components)
        }
    }

    /// "נמצא שילוב": the cart makes up `times` × the combination, saving the difference.
    public struct Suggestion: Sendable, Hashable {
        public let comboId: UUID
        public let name: String
        public let times: Int
        public let listTotalAgorot: Int
        public let priceAgorot: Int
        public let savingAgorot: Int
    }

    /// The same product listed twice adds up (order kept), zero quantities dropped.
    public static func merged(_ components: [PosComboComponent]) -> [PosComboComponent] {
        var order: [UUID] = []
        var sums: [UUID: Int] = [:]
        for c in components {
            if sums[c.productId] == nil { order.append(c.productId) }
            sums[c.productId, default: 0] += c.quantity
        }
        return order.compactMap { id in
            let q = sums[id] ?? 0
            return q > 0 ? PosComboComponent(productId: id, quantity: q) : nil
        }
    }

    /// The components at their list prices.
    public static func listTotal(_ combo: Def, prices: [UUID: Int]) -> Int {
        merged(combo.components).reduce(0) { $0 + $1.quantity * (prices[$1.productId] ?? 0) }
    }

    /// How many times the cart holds the combination's components.
    public static func fits(_ cart: [UUID: Int], _ combo: Def) -> Int {
        let comps = merged(combo.components)
        guard !comps.isEmpty else { return 0 }
        return comps.map { (cart[$0.productId] ?? 0) / $0.quantity }.min() ?? 0
    }

    /// Combinations the cart's loose units make up, the largest saving first, no unit used twice.
    public static func suggest(_ cart: [UUID: Int], combos: [Def], prices: [UUID: Int]) -> [Suggestion] {
        var left = cart.filter { $0.value > 0 }
        var pool = combos.filter { !merged($0.components).isEmpty }
        var out: [Suggestion] = []
        while !pool.isEmpty {
            var best: (key: (Int, Int, String), s: Suggestion, index: Int)?
            for (index, c) in pool.enumerated() {
                let n = fits(left, c)
                let list = listTotal(c, prices: prices)
                guard n > 0, c.priceAgorot < list else { continue }
                let s = Suggestion(
                    comboId: c.comboId, name: c.name, times: n, listTotalAgorot: list * n,
                    priceAgorot: c.priceAgorot * n, savingAgorot: (list - c.priceAgorot) * n)
                let key = (s.savingAgorot, -c.components.count, c.comboId.uuidString.lowercased())
                if let current = best {
                    if key > current.key { best = (key, s, index) }
                } else {
                    best = (key, s, index)
                }
            }
            guard let chosen = best else { break }
            out.append(chosen.s)
            let used = pool.remove(at: chosen.index)
            for comp in merged(used.components) {
                left[comp.productId] = (left[comp.productId] ?? 0) - comp.quantity * chosen.s.times
            }
        }
        return out
    }

    /// Takes `times` × the combination's components out of the cart's loose quantities.
    public static func takeOut(_ cart: [UUID: Int], _ combo: Def, times: Int) -> [UUID: Int] {
        var next = cart
        for c in merged(combo.components) {
            next[c.productId] = max((next[c.productId] ?? 0) - c.quantity * times, 0)
        }
        return next
    }
}

// MARK: the till's tiles

/// One tile on the till: a product or a combination.
public enum PosTile: Sendable, Hashable, Identifiable {
    case product(PosCatalogItem)
    case combo(PosCatalogCombo)

    public var id: String {
        switch self {
        case .product(let item): "product:\(item.productId.uuidString)"
        case .combo(let combo): "combo:\(combo.comboId.uuidString)"
        }
    }

    public var priceAgorot: Int {
        switch self {
        case .product(let item): item.priceAgorot
        case .combo(let combo): combo.priceAgorot
        }
    }

    public var isCombo: Bool {
        switch self {
        case .product: false
        case .combo: true
        }
    }
}

/// A group of tiles on the till: an owner's section, the unplaced combinations, a catalog
/// category, or the loose rest.
public struct PosTileSection: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable { case section, combos, category, loose }

    public let id: String
    public let kind: Kind
    public let name: String
    public let color: String?
    public let tiles: [PosTile]

    public init(id: String, kind: Kind, name: String, color: String?, tiles: [PosTile]) {
        self.id = id
        self.kind = kind
        self.name = name
        self.color = color
        self.tiles = tiles
    }
}

public enum MenuArrange {
    private struct Placed {
        let tile: PosTile
        let sort: Int
        let name: String
        let section: UUID?
        let category: UUID?
    }

    private static func ordered(_ a: Placed, _ b: Placed) -> Bool {
        if a.sort != b.sort { return a.sort < b.sort }
        let byName = a.name.compare(b.name, locale: Locale(identifier: "he"))
        if byName != .orderedSame { return byName == .orderedAscending }
        return a.tile.id < b.tile.id
    }

    /// The till's layout, in the API's order (`shop/menu.py::arrange`): the owner's sections in
    /// order with their tiles by place, then the unplaced tiles: combinations first, then by
    /// catalog category, then the rest. Without any section this is the category layout.
    public static func arrange(_ catalog: PosCatalogOut, locale: String) -> [PosTileSection] {
        let sections = (catalog.sections ?? []).sorted {
            ($0.position, $0.id.uuidString) < ($1.position, $1.id.uuidString)
        }
        let known = Set(sections.map(\.id))
        let tiles: [Placed] =
            (catalog.combos ?? []).map {
                Placed(tile: .combo($0), sort: $0.posSort, name: $0.nameHe,
                       section: $0.sectionId.flatMap { known.contains($0) ? $0 : nil }, category: nil)
            }
            + catalog.items.map {
                Placed(tile: .product($0), sort: $0.posSort ?? 0, name: $0.nameHe,
                       section: $0.sectionId.flatMap { known.contains($0) ? $0 : nil }, category: $0.categoryId)
            }
        var out: [PosTileSection] = sections.map { s in
            PosTileSection(
                id: "section:\(s.id.uuidString)", kind: .section, name: s.name(locale: locale), color: s.color,
                tiles: tiles.filter { $0.section == s.id }.sorted(by: ordered).map(\.tile))
        }
        let rest = tiles.filter { $0.section == nil }
        let combos = rest.filter { $0.tile.isCombo }
        if !combos.isEmpty {
            out.append(PosTileSection(id: "combos", kind: .combos, name: "", color: nil,
                                      tiles: combos.sorted(by: ordered).map(\.tile)))
        }
        let categories = catalog.categories.filter { $0.hidden != true }.sorted { ($0.position ?? 0) < ($1.position ?? 0) }
        let products = rest.filter { !$0.tile.isCombo }
        for c in categories {
            let list = products.filter { $0.category == c.id }
            if !list.isEmpty {
                out.append(PosTileSection(id: "category:\(c.id.uuidString)", kind: .category, name: c.name(locale: locale),
                                          color: nil, tiles: list.map(\.tile)))
            }
        }
        let shown = Set(categories.map(\.id))
        let loose = products.filter { $0.category.map { !shown.contains($0) } ?? true }
        if !loose.isEmpty {
            out.append(PosTileSection(id: "loose", kind: .loose, name: "", color: nil, tiles: loose.map(\.tile)))
        }
        return out.filter { !$0.tiles.isEmpty }
    }
}

// MARK: the menu editor's layout

/// One column of the editor: a section (nil: tiles in no section, always last) and its tiles
/// in order.
public struct MenuColumn: Sendable, Hashable, Identifiable {
    public let sectionId: UUID?
    public var refs: [MenuTileRef]

    public var id: String { sectionId?.uuidString ?? "unplaced" }

    public init(sectionId: UUID?, refs: [MenuTileRef]) {
        self.sectionId = sectionId
        self.refs = refs
    }
}

public enum MenuLayoutLogic {
    /// The editor's columns from the menu: sections by position, then the unplaced column. A
    /// tile the layout doesn't list joins its own section (or the unplaced column) at the end.
    public static func columns(_ menu: MenuOut) -> [MenuColumn] {
        let sections = menu.sections.sorted { ($0.position, $0.id.uuidString) < ($1.position, $1.id.uuidString) }
        let known = Set(menu.tiles.map(\.ref))
        var seen = Set<MenuTileRef>()
        func listed(_ id: UUID?) -> [MenuTileRef] {
            let refs = menu.layout.first { $0.sectionId == id }?.items ?? []
            return refs.filter { known.contains($0) && seen.insert($0).inserted }
        }
        var out = sections.map { MenuColumn(sectionId: $0.id, refs: listed($0.id)) }
        out.append(MenuColumn(sectionId: nil, refs: listed(nil)))
        let sectionIDs = Set(sections.map(\.id))
        for tile in menu.tiles.sorted(by: { ($0.sort, $0.nameHe) < ($1.sort, $1.nameHe) }) where !seen.contains(tile.ref) {
            let target = tile.sectionId.flatMap { sectionIDs.contains($0) ? $0 : nil }
            if let i = out.firstIndex(where: { $0.sectionId == target }) { out[i].refs.append(tile.ref) }
            seen.insert(tile.ref)
        }
        return out
    }

    /// Moves a tile up (−1) or down (+1) within its column.
    public static func move(_ columns: [MenuColumn], _ ref: MenuTileRef, by delta: Int) -> [MenuColumn] {
        var out = columns
        guard let c = out.firstIndex(where: { $0.refs.contains(ref) }),
              let i = out[c].refs.firstIndex(of: ref) else { return columns }
        let j = i + delta
        guard out[c].refs.indices.contains(j) else { return columns }
        out[c].refs.swapAt(i, j)
        return out
    }

    /// Moves a tile to the end of another column (nil: no section).
    public static func move(_ columns: [MenuColumn], _ ref: MenuTileRef, to section: UUID?) -> [MenuColumn] {
        guard let target = columns.firstIndex(where: { $0.sectionId == section }) else { return columns }
        var out = columns
        for i in out.indices { out[i].refs.removeAll { $0 == ref } }
        out[target].refs.append(ref)
        return out
    }

    /// Moves a section up (−1) or down (+1) among the sections; the unplaced column stays last.
    public static func moveSection(_ columns: [MenuColumn], _ section: UUID, by delta: Int) -> [MenuColumn] {
        var sections = columns.filter { $0.sectionId != nil }
        let rest = columns.filter { $0.sectionId == nil }
        guard let i = sections.firstIndex(where: { $0.sectionId == section }) else { return columns }
        let j = i + delta
        guard sections.indices.contains(j) else { return columns }
        sections.swapAt(i, j)
        return sections + rest
    }

    /// `PUT /v1/shop/menu/layout`: the sections' order and every tile's place.
    public static func body(_ columns: [MenuColumn]) -> MenuLayoutIn {
        MenuLayoutIn(sections: columns.map { MenuLayoutSection(sectionId: $0.sectionId, items: $0.refs) })
    }

    /// What the combination's components cost separately, from the menu's product tiles.
    public static func listTotal(_ components: [ComboComponentIn], tiles: [MenuTileOut]) -> Int {
        let prices = Dictionary(tiles.filter { $0.type == .product }.map { ($0.id, $0.priceAgorot) }, uniquingKeysWith: { a, _ in a })
        return components.reduce(0) { $0 + max(0, $1.quantity) * (prices[$1.productId] ?? 0) }
    }
}

// MARK: shift handover

public enum HandoverMath {
    /// The cash field's starting text from agorot ("1250", "1250.5"), never negative.
    public static func cashInput(_ agorot: Int) -> String {
        NumberText.decimal(Double(max(agorot, 0)) / 100, maxFraction: 2).replacingOccurrences(of: ",", with: "")
    }

    /// The outgoing worker's count for a line: what they typed, else what should be there.
    public static func outgoing(_ line: HandoverLineOut, _ counts: [UUID: Int]) -> Int {
        counts[line.productId] ?? max(line.expected, 0)
    }

    /// The incoming worker's count for a line: what they typed, else the outgoing count.
    public static func incoming(_ line: HandoverLineOut, _ counts: [UUID: Int]) -> Int {
        counts[line.productId] ?? line.counted
    }

    /// Units short against what should be there (they're recorded on the outgoing worker).
    public static func shortTotal(_ lines: [HandoverLineOut], _ counts: [UUID: Int]) -> Int {
        lines.reduce(0) { $0 + max(max($1.expected, 0) - outgoing($1, counts), 0) }
    }

    /// `counts` of `POST /v1/pos/handovers`: every line.
    public static func startCounts(_ lines: [HandoverLineOut], _ counts: [UUID: Int]) -> [HandoverCountIn] {
        lines.map { HandoverCountIn(productId: $0.productId, counted: outgoing($0, counts)) }
    }

    /// `counts` of the accept: only the lines the incoming worker counted differently.
    public static func acceptCounts(_ lines: [HandoverLineOut], _ counts: [UUID: Int]) -> [HandoverCountIn] {
        lines.filter { incoming($0, counts) != $0.counted }
            .map { HandoverCountIn(productId: $0.productId, counted: incoming($0, counts)) }
    }

    /// The incoming count differs from the outgoing one (accepting records a dispute).
    public static func differs(_ handover: HandoverOut, counts: [UUID: Int], cashAgorot: Int?) -> Bool {
        handover.lines.contains { incoming($0, counts) != $0.counted }
            || (cashAgorot.map { $0 != handover.cashCountedAgorot } ?? false)
    }

    /// The cash to send with the accept: only when it differs from the outgoing count.
    public static func acceptCash(_ handover: HandoverOut, cashAgorot: Int?) -> Int? {
        guard let cashAgorot, cashAgorot != handover.cashCountedAgorot else { return nil }
        return cashAgorot
    }

    /// The handover waiting for me to accept (someone else's), and mine waiting for the next
    /// worker. With no worker of my own (a shared till), every pending one is to accept.
    public static func split(_ pending: [HandoverOut], me: UUID?) -> (mine: HandoverOut?, incoming: HandoverOut?) {
        let mine = me.flatMap { id in pending.first { $0.fromWorkerId == id } }
        let incoming = pending.first { me == nil || $0.fromWorkerId != me }
        return (mine, incoming)
    }
}

// MARK: decisions

/// A decision's own numbers for its templated explanation (`decisions.why.*`), read from
/// `facts`: names under `labels`, numbers under `measured` (else `estimate`).
public struct DecisionFacts: Sendable, Hashable {
    public let labels: [String: JSONValue]
    public let numbers: [String: JSONValue]

    public init(_ decision: DecisionOut) {
        if case .object(let l)? = decision.facts["labels"] { labels = l } else { labels = [:] }
        if case .object(let m)? = decision.facts["measured"] {
            numbers = m
        } else if case .object(let e)? = decision.facts["estimate"] {
            numbers = e
        } else {
            numbers = [:]
        }
    }

    public func label(_ key: String) -> String {
        switch labels[key] {
        case .string(let s)?: s
        case .number(let n)?: NumberText.decimal(n, maxFraction: 0)
        default: ""
        }
    }

    public func number(_ key: String) -> Int { numbers[key]?.int ?? 0 }
    public func has(_ key: String) -> Bool { numbers[key]?.number != nil }

    /// The product's name in the app's language.
    public func product(locale: String) -> String {
        let en = label("product_en")
        return locale == "en" && !en.isEmpty ? en : label("product")
    }
}

public enum DecisionMath {
    /// Whole shekels, as the strip shows them ("₪12,400").
    public static func rounded(_ agorot: Int) -> Int { Int((Double(agorot) / 100).rounded()) * 100 }

    /// "+₪48" / "−₪12", isolated.
    public static func signed(_ agorot: Int, locale: AppLocale) -> String {
        Money.signed(rounded(agorot), locale: locale)
    }

    /// The month's key the API takes ("2026-10").
    public static func month(_ day: LocalDate) -> String { String(format: "%04d-%02d", day.year, day.month) }
}

// MARK: competitions

public enum CompetitionLogic {
    public enum Score: Sendable, Hashable {
        case money(Int)
        case units(String)
        case days(String)
    }

    public static func isMoney(_ metric: CompetitionMetric) -> Bool { metric == .sales || metric == .avgBasket }

    /// A score in the competition's own unit (money rounded to whole shekels).
    public static func score(_ c: CompetitionOut, _ value: Double) -> Score {
        if isMoney(c.metric) { return .money(DecisionMath.rounded(Int(value.rounded()))) }
        let text = NumberText.decimal(value, maxFraction: 1)
        return c.metric == .zeroMissingDays ? .days(text) : .units(text)
    }

    /// Scores per hour worked apply to the counting metrics only.
    public static func perHour(_ c: CompetitionOut) -> Bool {
        c.perHour && [.sales, .units, .combos].contains(c.metric)
    }

    /// The punch card's slots: every day of the competition, up to its last seven.
    public static func slots(_ c: CompetitionOut) -> [LocalDate] {
        var out: [LocalDate] = []
        var day = c.startsOn
        while day <= c.endsOn, out.count <= 31 {
            out.append(day)
            day = JerusalemTime.adding(days: 1, to: day)
        }
        return Array(out.suffix(7))
    }

    /// The target as the form takes it: shekels for money metrics (agorot on the wire).
    public static func target(fromInput text: String, metric: CompetitionMetric) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if isMoney(metric) { return Money.parse(trimmed) }
        return Int(trimmed.filter(\.isNumber))
    }

    /// How many places can carry a prize.
    public static let prizePlaces = 3

    /// [1st, 2nd, 3rd] place prizes: the server's list, else (saved before per-place prizes)
    /// `prize` as first place. Empty strings keep a place without a prize.
    public static func prizes(_ c: CompetitionOut) -> [String] {
        if let list = c.prizes, !list.isEmpty { return Array(list.prefix(prizePlaces)) }
        if let p = c.prize, !p.isEmpty { return [p] }
        return []
    }

    /// One "מקום {place}: {prize}" badge.
    public struct PrizeBadge: Sendable, Hashable, Identifiable {
        public let place: Int
        public let prize: String
        public var id: Int { place }
    }

    /// The badges "מקום {place}: {prize}": places with a prize, numbered from 1.
    public static func prizeBadges(_ c: CompetitionOut) -> [PrizeBadge] {
        prizes(c).enumerated().compactMap { i, p in
            let t = p.trimmingCharacters(in: .whitespaces)
            return t.isEmpty ? nil : PrizeBadge(place: i + 1, prize: t)
        }
    }

    /// The form's three prize fields, prefilled from a competition being edited.
    public static func prizeFields(_ c: CompetitionOut?) -> [String] {
        let list = c.map(prizes) ?? []
        return (0..<prizePlaces).map { $0 < list.count ? list[$0] : "" }
    }

    /// What the form sends: `prizes` trimmed (one per place) and `prize` = first place (older
    /// readers), like the web's `CompetitionDialog`.
    public static func applyPrizes(_ fields: [String], to draft: inout CompetitionIn) {
        let trimmed = (0..<prizePlaces).map { i in
            i < fields.count ? fields[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        }
        draft.prizes = trimmed
        draft.prize = trimmed[0].isEmpty ? nil : trimmed[0]
    }

    // MARK: kinds, cash bonuses, end time

    /// The kind, leaderboard for older servers.
    public static func mode(_ c: CompetitionOut) -> CompetitionMode {
        let m = c.mode ?? .leaderboard
        return m == .unknown ? .leaderboard : m
    }

    /// A race and a personal goal need a target (the API answers 422 otherwise).
    public static func needsTarget(_ mode: CompetitionMode) -> Bool { mode == .race || mode == .personal }

    /// How many cash-bonus fields the form shows: one per place for a leaderboard, else one
    /// amount every winner gets.
    public static func bonusPlaces(_ mode: CompetitionMode) -> Int { mode == .leaderboard || mode == .unknown ? prizePlaces : 1 }

    /// The form's three bonus fields in shekels ("" for none), prefilled from an edit.
    public static func bonusFields(_ c: CompetitionOut?) -> [String] {
        let list = c?.prizeAmounts ?? []
        return (0..<prizePlaces).map { i in
            i < list.count && list[i] > 0 ? ProfitLogic.costText(list[i]) : ""
        }
    }

    /// What the form sends as `prize_amounts` (agorot): per place for a leaderboard, else the
    /// first field only; blanks are 0 and trailing zeros dropped. nil when a field isn't an amount.
    public static func bonusAmounts(_ fields: [String], mode: CompetitionMode) -> [Int]? {
        var out: [Int] = []
        for i in 0..<bonusPlaces(mode) {
            let text = i < fields.count ? fields[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            if text.isEmpty {
                out.append(0)
            } else if let v = Money.parse(text) {
                out.append(v)
            } else {
                return nil
            }
        }
        while let last = out.last, last == 0 { out.removeLast() }
        return out
    }

    /// A cash bonus to show: a place (leaderboard) or nil for "each winner".
    public struct BonusBadge: Sendable, Hashable, Identifiable {
        public let place: Int?
        public let agorot: Int
        public var id: Int { place ?? 0 }
    }

    /// The cash bonuses worth showing (non-zero ones).
    public static func bonusBadges(_ c: CompetitionOut) -> [BonusBadge] {
        let amounts = c.prizeAmounts ?? []
        if mode(c) == .leaderboard {
            return amounts.prefix(prizePlaces).enumerated().compactMap { i, a in
                a > 0 ? BonusBadge(place: i + 1, agorot: a) : nil
            }
        }
        guard let first = amounts.first, first > 0 else { return [] }
        return [BonusBadge(place: nil, agorot: first)]
    }

    /// The cash bonus of a place in the standings (leaderboard places 1–3 only).
    public static func bonus(_ c: CompetitionOut, place: Int) -> Int? {
        guard mode(c) == .leaderboard, let amounts = c.prizeAmounts, place >= 1, place <= amounts.count else { return nil }
        let a = amounts[place - 1]
        return a > 0 ? a : nil
    }

    /// The countdown: whole hours and minutes left (nil without one).
    public static func countdown(_ c: CompetitionOut) -> (hours: Int, minutes: Int)? {
        guard c.status == .active, let left = c.minutesLeft else { return nil }
        let m = max(left, 0)
        return (m / 60, m % 60)
    }

    /// The end time's minutes after midnight on the Jerusalem clock.
    public static func endMinute(of date: Date) -> Int {
        let c = JerusalemTime.calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// A time picker's value for a saved end minute (on any day; only the clock matters).
    public static func endDate(minute: Int, on day: LocalDate = JerusalemTime.today()) -> Date {
        let noon = JerusalemTime.start(of: day).addingTimeInterval(12 * 3600)
        return JerusalemTime.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: noon) ?? noon
    }

    /// Active first, then upcoming, then the rest newest first.
    public static func ordered(_ list: [CompetitionOut]) -> [CompetitionOut] {
        func rank(_ s: CompetitionStatus) -> Int {
            switch s {
            case .active: 0
            case .upcoming: 1
            case .finished: 2
            case .cancelled, .unknown: 3
            }
        }
        return list.sorted { (rank($0.status), $1.startsOn) < (rank($1.status), $0.startsOn) }
    }
}
