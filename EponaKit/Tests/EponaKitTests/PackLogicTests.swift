import Foundation
import Testing
@testable import EponaKit

/// Packs mirror the API's `shop/packs.py` and the web's `packs.ts` (same cases).
struct PackLogicTests {
    func parts(_ p: (packs: Int, rest: Int)) -> [Int] { [p.packs, p.rest] }

    @Test func splitsIntoPacksAndRest() {
        #expect(parts(PackLogic.split(36, size: 12)) == [3, 0])
        #expect(parts(PackLogic.split(40, size: 12)) == [3, 4])
        #expect(parts(PackLogic.split(5, size: 7)) == [0, 5])
        #expect(parts(PackLogic.split(10, size: nil)) == [0, 10])
        #expect(parts(PackLogic.split(-9, size: 7)) == [-1, -2])
    }

    @Test func addsWholePacksWithinRange() {
        #expect(PackLogic.add(0, size: 7) == 7)
        #expect(PackLogic.add(7, size: 7, packs: 3) == 28)
        #expect(PackLogic.add(5, size: 7, packs: -1) == 0)
        #expect(PackLogic.add(995, size: 12) == 999)
        #expect(PackLogic.add(4, size: nil) == 4)
    }

    @Test func needsBothParts() {
        #expect(PackLogic.pack(size: 12, unit: "carton") == .init(size: 12, unit: "carton"))
        #expect(PackLogic.pack(size: 12, unit: nil) == nil)
        #expect(PackLogic.pack(size: 1, unit: "bucket") == nil)
        #expect(PackLogic.pack(size: 7, unit: "box") == nil)
    }

    @Test func packStepperKeepsLooseUnits() {
        #expect(PackLogic.packs(in: 23, size: 7) == 3)
        #expect(PackLogic.units(forPacks: 4, current: 21, size: 7) == 28)
        #expect(PackLogic.units(forPacks: 2, current: 23, size: 7) == 16)
        #expect(PackLogic.units(forPacks: 200, current: 0, size: 7) == 999)
    }

    @Test func repeatsTheLastOrder() {
        let a = UUID(), b = UUID(), gone = UUID()
        let lines = [
            LastIssueLineOut(productId: a, quantity: 28),
            LastIssueLineOut(productId: gone, quantity: 5),
            LastIssueLineOut(productId: b, quantity: 1200),
        ]
        #expect(PackLogic.repeatLast(lines, products: [a, b]) == [a: 28, b: 999])
    }

    @Test func soldSummaryKeepsStrawberriesApart() throws {
        let rose = UUID(), straw = UUID()
        let json = """
        [{"name_he":"ורדים","name_en":"Roses","price_agorot":1000,"product_id":"\(rose.uuidString)","total_agorot":6000,"units":6},
         {"name_he":"תותים","name_en":"Strawberries","price_agorot":1500,"product_id":"\(straw.uuidString)","total_agorot":10500,"units":7},
         {"name_he":"אירוס","name_en":"","price_agorot":900,"product_id":"\(UUID().uuidString)","total_agorot":0,"units":0}]
        """
        let sold = try JSONDecoder().decode([ExpectedLineOut].self, from: Data(json.utf8))
        let lines = SoldSummary.lines(sold, words: [straw: ("קופסאות", "boxes")], locale: "he", fallback: "זרים")
        #expect(lines.map(\.word) == ["קופסאות", "זרים"])
        let totals = SoldSummary.byWord(lines, business: "זרים")
        #expect(totals.map(\.word) == ["זרים", "קופסאות"])
        #expect(totals.map(\.units) == [6, 7])
        #expect(SoldSummary.word(he: " ", en: nil, locale: "he", fallback: "זרים") == "זרים")
        #expect(SoldSummary.word(he: "סלסלות", en: "", locale: "en", fallback: "bunches") == "סלסלות")
    }
}
