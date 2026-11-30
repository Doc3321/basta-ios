import Foundation
import Testing
@testable import EponaKit

// The menu, combinations on the till, shift handover, decisions and competitions: the pure rules
// (mirrors of the web's `menu-logic.ts`, `combo-logic.ts` and the API) and their view models
// against a canned API.

private let rose = UUID(uuidString: "7b000000-0000-4000-8000-000000000001")!
private let wrap = UUID(uuidString: "7b000000-0000-4000-8000-000000000002")!
private let card = UUID(uuidString: "7b000000-0000-4000-8000-000000000003")!
private let bouquetCombo = UUID(uuidString: "7c100000-0000-4000-8000-000000000001")!
private let cardCombo = UUID(uuidString: "7c100000-0000-4000-8000-000000000002")!
private let singles = UUID(uuidString: "7c200000-0000-4000-8000-000000000001")!

private func item(_ id: UUID, _ name: String, _ price: Int, section: UUID? = nil, sort: Int = 0) -> PosCatalogItem {
    PosCatalogItem(productId: id, nameHe: name, nameEn: "", priceAgorot: price, sectionId: section, posSort: sort)
}

/// 3 roses + a wrap for ₪50 (₪20 + 3 × ₪12 = ₪56 separately).
private let bouquet = PosCatalogCombo(
    comboId: bouquetCombo, nameHe: "זר קטן", priceAgorot: 5000, listTotalAgorot: 5600,
    components: [PosComboComponent(productId: rose, quantity: 3), PosComboComponent(productId: wrap, quantity: 1)])
/// A rose + a card for ₪14 (₪12 + ₪5 = ₪17).
private let roseCard = PosCatalogCombo(
    comboId: cardCombo, nameHe: "ורד וכרטיס", priceAgorot: 1400, listTotalAgorot: 1700,
    components: [PosComboComponent(productId: rose, quantity: 1), PosComboComponent(productId: card, quantity: 1)])
private let prices: [UUID: Int] = [rose: 1200, wrap: 2000, card: 500]

@Suite("Combinations")
struct ComboLogicTests {
    @Test func mergedAddsTheSameProduct() {
        let m = ComboLogic.merged([.init(productId: rose, quantity: 2), .init(productId: wrap, quantity: 1), .init(productId: rose, quantity: 1)])
        #expect(m == [.init(productId: rose, quantity: 3), .init(productId: wrap, quantity: 1)])
    }

    @Test func suggestsTheLargestSavingAndUsesNoUnitTwice() {
        let defs = [ComboLogic.Def(bouquet, locale: "he"), ComboLogic.Def(roseCard, locale: "he")]
        // 4 roses, a wrap, a card: the bouquet saves ₪6, then one rose + card saves ₪3.
        let s = ComboLogic.suggest([rose: 4, wrap: 1, card: 1], combos: defs, prices: prices)
        #expect(s.map(\.comboId) == [bouquetCombo, cardCombo])
        #expect(s[0].savingAgorot == 600 && s[0].times == 1)
        #expect(s[1].priceAgorot == 1400)
        // Not enough roses: only the rose + card.
        #expect(ComboLogic.suggest([rose: 2, wrap: 1, card: 1], combos: defs, prices: prices).map(\.comboId) == [cardCombo])
        // A combination that costs more than its parts is never suggested.
        let dear = ComboLogic.Def(comboId: UUID(), name: "x", priceAgorot: 9000, components: bouquet.components)
        #expect(ComboLogic.suggest([rose: 3, wrap: 1], combos: [dear], prices: prices).isEmpty)
    }

    @Test func cartSwapsPlainLinesForTheCombination() throws {
        var cart = Cart()
        let r = item(rose, "ורד", 1200)
        let w = item(wrap, "עטיפה", 2000)
        for _ in 0..<4 { cart.add(r) }
        cart.add(w)
        let found = cart.comboSuggestion([bouquet, roseCard], prices: prices, locale: "he")
        #expect(found?.comboId == bouquetCombo)
        cart.apply(try #require(found), combo: bouquet)
        #expect(cart.combos.count == 1 && cart.combos[0].quantity == 1)
        #expect(cart.lines.count == 1 && cart.lines[0].quantity == 1)  // one rose left loose
        #expect(cart.totalAgorot == 5000 + 1200)
        #expect(cart.saleCombos == [PosComboIn(comboId: bouquetCombo, quantity: 1)])
        #expect(!cart.qrAllowed)  // Pay by QR doesn't take combinations
        cart.setComboQuantity(bouquetCombo, 0)
        #expect(cart.combos.isEmpty && cart.qrAllowed)
    }

    @Test func discountedLinesAreNeverSwapped() {
        var cart = Cart()
        for _ in 0..<3 { cart.add(item(rose, "ורד", 1200)) }
        cart.add(item(wrap, "עטיפה", 2000))
        cart.setDiscount(cart.lines[0].id, agorot: 300, reason: "damaged", note: nil)
        #expect(cart.comboSuggestion([bouquet], prices: prices, locale: "he") == nil)
    }
}

@Suite("Menu layout")
struct MenuLayoutTests {
    @Test func tillFollowsTheOwnersSectionsThenCombosThenCategories() {
        let cat = UUID(uuidString: "7a000000-0000-4000-8000-000000000001")!
        let catalog = PosCatalogOut(
            categories: [ShopCategoryOut.sample(cat, "זרים")],
            day: LocalDate(year: 2026, month: 10, day: 4),
            items: [item(rose, "ורד", 1200, section: singles, sort: 2), item(wrap, "עטיפה", 2000, section: singles, sort: 1),
                    PosCatalogItem(productId: card, nameHe: "כרטיס", nameEn: "", priceAgorot: 500, categoryId: cat)],
            combos: [bouquet],
            sections: [PosMenuSection(id: singles, nameHe: "בודדים", position: 0)])
        let s = MenuArrange.arrange(catalog, locale: "he")
        #expect(s.map(\.kind) == [.section, .combos, .category])
        #expect(s[0].tiles.map(\.id) == ["product:\(wrap.uuidString)", "product:\(rose.uuidString)"])
        #expect(s[2].name == "זרים")
    }

    @Test func movesStayInsideTheirColumnAndSectionsKeepUnplacedLast() {
        let a = MenuTileRef(id: rose, type: .product)
        let b = MenuTileRef(id: wrap, type: .product)
        let c = MenuTileRef(id: bouquetCombo, type: .combo)
        let other = UUID()
        var cols = [MenuColumn(sectionId: singles, refs: [a, b]), MenuColumn(sectionId: other, refs: []), MenuColumn(sectionId: nil, refs: [c])]
        cols = MenuLayoutLogic.move(cols, a, by: 1)
        #expect(cols[0].refs == [b, a])
        #expect(MenuLayoutLogic.move(cols, a, by: 1) == cols)  // already last
        cols = MenuLayoutLogic.move(cols, c, to: singles)
        #expect(cols[0].refs == [b, a, c] && cols[2].refs.isEmpty)
        cols = MenuLayoutLogic.moveSection(cols, other, by: -1)
        #expect(cols.map(\.sectionId) == [other, singles, nil])
        let body = MenuLayoutLogic.body(cols)
        #expect(body.sections.count == 3 && body.sections[1].items == [b, a, c])
    }
}

@Suite("Shift handover")
struct HandoverMathTests {
    let lines = [
        HandoverLineOut(productId: rose, nameHe: "ורד", expected: 10, counted: 10),
        HandoverLineOut(productId: wrap, nameHe: "עטיפה", expected: -2, counted: 0),
    ]

    @Test func outgoingCountsStartAtWhatShouldBeThere() {
        #expect(HandoverMath.shortTotal(lines, [:]) == 0)
        #expect(HandoverMath.shortTotal(lines, [rose: 7]) == 3)
        #expect(HandoverMath.startCounts(lines, [rose: 7]).map(\.counted) == [7, 0])
        #expect(HandoverMath.cashInput(125_050) == "1250.5")
        #expect(HandoverMath.cashInput(-100) == "0")
    }

    @Test func acceptSendsOnlyTheDifferences() {
        #expect(HandoverMath.acceptCounts(lines, [:]).isEmpty)
        #expect(HandoverMath.acceptCounts(lines, [rose: 9]) == [HandoverCountIn(productId: rose, counted: 9)])
    }
}

@Suite("Competitions and decisions")
struct CompetitionLogicTests {
    @Test func targetsAreShekelsForMoneyMetrics() {
        #expect(CompetitionLogic.target(fromInput: "1,200", metric: .sales) == 120_000)
        #expect(CompetitionLogic.target(fromInput: "40", metric: .units) == 40)
        #expect(CompetitionLogic.target(fromInput: " ", metric: .sales) == nil)
        #expect(DecisionMath.rounded(1_249_949) == 1_249_900)
        #expect(DecisionMath.month(LocalDate(year: 2026, month: 10, day: 4)) == "2026-10")
    }

    private func competition(prize: String?, prizes: [String]?) throws -> CompetitionOut {
        var json: [String: Any] = [
            "branch_ids": [String](), "daily_goal": NSNull(), "days_left": 1, "ends_on": "2026-10-10",
            "finished_at": NSNull(), "id": "6f1d1c1e-0000-4000-8000-000000000001", "metric": "sales",
            "name": "שבוע הוורדים", "name_mode": "named", "per_hour": false, "period": "week",
            "prize": prize.map { $0 as Any } ?? NSNull(), "product_id": NSNull(), "product_kind": NSNull(), "scope": "all",
            "starts_on": "2026-10-04", "status": "active", "target": NSNull(), "whatsapp": false, "winner": NSNull(),
        ]
        if let prizes { json["prizes"] = prizes }
        let data = try JSONSerialization.data(withJSONObject: json)
        return try APICoding.decoder().decode(CompetitionOut.self, from: data)
    }

    @Test func prizesPerPlaceFallBackToTheSinglePrize() throws {
        let c = try competition(prize: "₪200", prizes: ["₪200", "", "יום חופש"])
        #expect(CompetitionLogic.prizes(c) == ["₪200", "", "יום חופש"])
        #expect(CompetitionLogic.prizeBadges(c).map { $0.place } == [1, 3])
        #expect(CompetitionLogic.prizeFields(c) == ["₪200", "", "יום חופש"])
        let old = try competition(prize: "ארוחה", prizes: nil)
        #expect(CompetitionLogic.prizes(old) == ["ארוחה"])
        #expect(CompetitionLogic.prizeFields(old) == ["ארוחה", "", ""])
        #expect(CompetitionLogic.prizeFields(nil) == ["", "", ""])
        #expect(CompetitionLogic.prizeBadges(try competition(prize: nil, prizes: [])).isEmpty)

        var draft = CompetitionIn(competition: old)
        #expect(draft.prizes == ["ארוחה"])
        CompetitionLogic.applyPrizes([" ", " שובר ", "פרח"], to: &draft)
        #expect(draft.prizes == ["", "שובר", "פרח"])
        #expect(draft.prize == nil)
        CompetitionLogic.applyPrizes(["₪300"], to: &draft)
        #expect(draft.prizes == ["₪300", "", ""] && draft.prize == "₪300")
    }

    private func live(mode: String?, amounts: [Int]?, minutesLeft: Int?, endMinute: Int? = nil) throws -> CompetitionOut {
        var json: [String: Any] = [
            "branch_ids": [String](), "daily_goal": NSNull(), "days_left": 0, "ends_on": "2026-10-10",
            "finished_at": NSNull(), "id": "6f1d1c1e-0000-4000-8000-000000000002", "metric": "sales",
            "name": "מרוץ ערב", "name_mode": "named", "per_hour": false, "period": "day",
            "prize": NSNull(), "product_id": NSNull(), "product_kind": NSNull(), "scope": "all",
            "starts_on": "2026-10-10", "status": "active", "target": 50_000, "whatsapp": false, "winner": NSNull(),
            "minutes_left": minutesLeft.map { $0 as Any } ?? NSNull(), "end_minute": endMinute.map { $0 as Any } ?? NSNull(),
        ]
        if let mode { json["mode"] = mode }
        if let amounts { json["prize_amounts"] = amounts }
        let data = try JSONSerialization.data(withJSONObject: json)
        return try APICoding.decoder().decode(CompetitionOut.self, from: data)
    }

    @Test func kindsBonusesAndCountdown() throws {
        // Older servers send no mode: a leaderboard; unknown kinds read as one too.
        let old = try live(mode: nil, amounts: nil, minutesLeft: nil)
        #expect(CompetitionLogic.mode(old) == .leaderboard)
        #expect(CompetitionLogic.bonusBadges(old).isEmpty)
        #expect(CompetitionLogic.countdown(old) == nil)

        let board = try live(mode: "leaderboard", amounts: [20_000, 0, 5_000], minutesLeft: 95, endMinute: 1_110)
        #expect(CompetitionLogic.bonusBadges(board) == [.init(place: 1, agorot: 20_000), .init(place: 3, agorot: 5_000)])
        #expect(CompetitionLogic.bonus(board, place: 1) == 20_000)
        #expect(CompetitionLogic.bonus(board, place: 2) == nil)
        #expect(CompetitionLogic.bonusFields(board) == ["200", "", "50"])
        let left = try #require(CompetitionLogic.countdown(board))
        #expect(left.hours == 1 && left.minutes == 35)

        let race = try live(mode: "race", amounts: [10_000], minutesLeft: 12)
        #expect(CompetitionLogic.mode(race) == .race)
        #expect(CompetitionLogic.bonusBadges(race) == [.init(place: nil, agorot: 10_000)])
        #expect(CompetitionLogic.bonus(race, place: 1) == nil)
        #expect(CompetitionLogic.needsTarget(.race) && CompetitionLogic.needsTarget(.personal))
        #expect(!CompetitionLogic.needsTarget(.leaderboard) && !CompetitionLogic.needsTarget(.random))

        let draft = CompetitionIn(competition: board)
        #expect(draft.mode == .leaderboard && draft.prizeAmounts == [20_000, 0, 5_000] && draft.endMinute == 1_110)
    }

    @Test func bonusFieldsBecomeAgorot() {
        #expect(CompetitionLogic.bonusAmounts(["200", "", "50.5"], mode: .leaderboard) == [20_000, 0, 5_050])
        #expect(CompetitionLogic.bonusAmounts(["200", "", ""], mode: .leaderboard) == [20_000])
        #expect(CompetitionLogic.bonusAmounts(["", "", ""], mode: .leaderboard) == [])
        // Other kinds send one amount for every winner (the other fields are ignored).
        #expect(CompetitionLogic.bonusAmounts(["100", "300", ""], mode: .race) == [10_000])
        #expect(CompetitionLogic.bonusAmounts(["abc"], mode: .personal) == nil)
        #expect(CompetitionLogic.bonusPlaces(.leaderboard) == 3 && CompetitionLogic.bonusPlaces(.random) == 1)
    }

    @Test func endTimeIsOnTheJerusalemClock() throws {
        let day = LocalDate(year: 2026, month: 10, day: 6)
        let at = CompetitionLogic.endDate(minute: 18 * 60 + 30, on: day)
        #expect(CompetitionLogic.endMinute(of: at) == 1_110)
        #expect(JerusalemTime.day(of: at) == day)
        // Sent as null when cleared, so an edit can remove it.
        var draft = CompetitionIn(name: "ערב")
        draft.endMinute = nil
        let sent = try JSONSerialization.jsonObject(with: JSONEncoder().encode(draft)) as? [String: Any]
        #expect(sent?["end_minute"] is NSNull)
        #expect(sent?["mode"] as? String == "leaderboard")
    }
}

@Suite("Menu, handover and decisions models")
@MainActor
struct MenuModelTests {
    @Test func stationHandoverQueuesOfflineWithItsOwnUuid() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/pos/handovers/pending", .json(200, "[]"))
        t.on("GET", "/v1/pos/workers", .json(200, "[]"))
        t.on("GET", "/v1/pos/handovers/prefill", .json(200, """
            {"branch_id":"7c000000-0000-4000-8000-000000000001","cash_expected_agorot":48000,"day":"2026-10-04",
             "lines":[{"counted":10,"expected":10,"gap":0,"name_en":"Rose","name_he":"ורד","product_id":"\(rose.uuidString.lowercased())"}],
             "worker_id":"7a100000-0000-4000-8000-000000000001","worker_name":"דנה"}
            """))
        let q = queue()
        let model = HandoverModel(api: makeClient(t), queue: q, mode: .station, branch: nil,
                                  me: UUID(uuidString: "7a100000-0000-4000-8000-000000000001"))
        await model.load()
        #expect(model.cashText == "480")
        model.counts[rose] = 8
        t.setOffline(true)
        #expect(await model.start())
        #expect(model.outcome == .startQueued)
        #expect(await q.pendingCount == 1)
    }

    @Test func tillHandoverNeedsThePin() async {
        let t = MockTransport()
        let model = HandoverModel(api: makeClient(t), queue: queue(), mode: .till, branch: nil)
        #expect(!(await model.start()))
        #expect(model.problem?.problem?.status == 422)
    }

    @Test func aRefusedMoveRollsTheLayoutBack() async {
        let t = MockTransport()
        t.on("GET", "/v1/shop/menu", .json(200, """
            {"colors":["meadow"],"layout":[{"items":[{"id":"\(rose.uuidString.lowercased())","type":"product"},{"id":"\(wrap.uuidString.lowercased())","type":"product"}],"section_id":null}],
             "sections":[],"tiles":[
              {"active":true,"color":null,"id":"\(rose.uuidString.lowercased())","label_en":null,"label_he":null,"name_en":"","name_he":"ורד","price_agorot":1200,"section_id":null,"sold_out":false,"sort":0,"type":"product"},
              {"active":true,"color":null,"id":"\(wrap.uuidString.lowercased())","label_en":null,"label_he":null,"name_en":"","name_he":"עטיפה","price_agorot":2000,"section_id":null,"sold_out":false,"sort":1,"type":"product"}]}
            """))
        t.on("PUT", "/v1/shop/menu/layout", problem(403, "forbidden"))
        let model = MenuEditorModel(api: makeClient(t))
        await model.load()
        let before = model.columns
        #expect(before.last?.refs.count == 2)
        await model.moveTile(MenuTileRef(id: rose, type: .product), by: 1)
        #expect(model.columns == before)
        #expect(model.problem?.problem?.status == 403)
    }
}

extension ShopCategoryOut {
    static func sample(_ id: UUID, _ name: String) -> ShopCategoryOut {
        try! APICoding.decoder().decode(ShopCategoryOut.self, from: Data(#"{"id":"\#(id.uuidString)","name_he":"\#(name)","position":0}"#.utf8))
    }
}
