import Foundation
import Testing
@testable import EponaKit

/// The till's live stock after a sale (mirrors the web's `pos-logic.test.ts` → afterSale).
struct TillStockTests {
    private let rose = UUID(), sun = UUID(), gerbera = UUID(), pair = UUID(), stand = UUID()
    private let day = LocalDate(year: 2026, month: 10, day: 8)

    private func catalog(own: Bool) -> PosCatalogOut {
        PosCatalogOut(
            categories: [], day: day,
            items: [
                PosCatalogItem(productId: rose, nameHe: "ורד", nameEn: "Rose", priceAgorot: 1_000, remaining: 4),
                PosCatalogItem(productId: sun, nameHe: "חמנייה", nameEn: "Sunflower", priceAgorot: 1_500, remaining: 2),
                PosCatalogItem(productId: gerbera, nameHe: "גרברה", nameEn: "Gerbera", priceAgorot: 800, remaining: 1),
            ],
            combos: [
                PosCatalogCombo(comboId: pair, nameHe: "זוג ורדים", priceAgorot: 1_800, listTotalAgorot: 2_000,
                                components: [PosComboComponent(productId: rose, quantity: 2)], remaining: 2),
            ],
            branchId: stand, sellerStock: own)
    }

    @Test func soldOneRoseShowsThreeLeft() {
        var cart = Cart()
        cart.add(catalog(own: true).items[0])
        let units = TillStock.units(cart)
        #expect(units == [rose: 1])
        let next = TillStock.afterSale(catalog(own: true), sold: units)
        #expect(next.items.map(\.remaining) == [3, 2, 1])
        #expect(next.combos?.first?.remaining == 1)
    }

    @Test func anEmployeesTillDropsWhatTheyNoLongerHold() {
        let next = TillStock.afterSale(catalog(own: true), sold: [gerbera: 1, rose: 4])
        #expect(next.items.map(\.productId) == [sun])
        #expect(next.combos?.isEmpty == true)
        #expect(!TillStock.noStock(next))
        let empty = TillStock.afterSale(next, sold: [sun: 2])
        #expect(TillStock.noStock(empty))
    }

    @Test func aStandsTillKeepsSoldOutTiles() {
        let next = TillStock.afterSale(catalog(own: false), sold: [gerbera: 3])
        #expect(next.items.count == 3)
        #expect(next.items[2].remaining == 0)
        #expect(!TillStock.noStock(next))
        #expect(TillStock.afterSale(catalog(own: false), sold: [:]) == catalog(own: false))
    }
}
