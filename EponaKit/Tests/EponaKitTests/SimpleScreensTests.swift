import Foundation
import Testing
@testable import EponaKit

struct SimpleScreensTests {
    @Test func badgeHidesZeroAndCapsAtNine() {
        #expect(BadgeCount.label(0) == nil)
        #expect(BadgeCount.label(-3) == nil)
        #expect(BadgeCount.label(1) == "1")
        #expect(BadgeCount.label(9) == "9")
        #expect(BadgeCount.label(10) == "9+")
        #expect(BadgeCount.label(181) == "9+")
    }

    @Test func noticesStayAtLeastEightSeconds() {
        #expect(NoticeTiming.seconds >= 8)
        #expect(NoticeTiming.dwell == .seconds(NoticeTiming.seconds))
    }

    @Test func todayPrimaryFollowsTheDay() {
        // Closed: nothing prominent, whatever the permissions.
        #expect(TodayPrimaryAction.pick(dayClosed: true, nothingHandedOut: true, canOpen: true, canClose: true) == .none)
        #expect(TodayPrimaryAction.pick(dayClosed: true, nothingHandedOut: false, canOpen: true, canClose: true) == .none)
        // Nothing handed out yet: open the day (closing an empty day is never the next step).
        #expect(TodayPrimaryAction.pick(dayClosed: false, nothingHandedOut: true, canOpen: true, canClose: true) == .openDay)
        #expect(TodayPrimaryAction.pick(dayClosed: false, nothingHandedOut: true, canOpen: false, canClose: true) == .none)
        // Running: close it; someone who only hands out stock keeps "open the day".
        #expect(TodayPrimaryAction.pick(dayClosed: false, nothingHandedOut: false, canOpen: true, canClose: true) == .closeDay)
        #expect(TodayPrimaryAction.pick(dayClosed: false, nothingHandedOut: false, canOpen: true, canClose: false) == .openDay)
        #expect(TodayPrimaryAction.pick(dayClosed: false, nothingHandedOut: false, canOpen: false, canClose: false) == .none)
    }

    @Test func productSymbolFromTheName() {
        #expect(ProductSymbol.symbol(name: "צרור טוליפים") == "camera.macro")
        #expect(ProductSymbol.symbol(name: "זר ורדים אדומים") == "camera.macro")
        #expect(ProductSymbol.symbol(name: "Red roses") == "camera.macro")
        // Greenery for a bouquet is greenery, not a bouquet (the first group wins).
        #expect(ProductSymbol.symbol(name: "ירק לזר") == "leaf")
        #expect(ProductSymbol.symbol(name: "עטיפה") == "gift")
        #expect(ProductSymbol.symbol(name: "כרטיס ברכה") == "envelope")
        // Unknown name: the category's name, then the neutral tag.
        #expect(ProductSymbol.symbol(name: "מיוחד", category: "פרחים") == "camera.macro")
        #expect(ProductSymbol.symbol(name: "מיוחד") == ProductSymbol.fallback)
        #expect(ProductSymbol.symbol(name: "", category: nil) == ProductSymbol.fallback)
    }

    @Test func suggestionSummaryCountsUnitsAndKinds() throws {
        let control = try APICoding.decoder().decode(ControlOut.self, from: Data(ControlSample.control.utf8))
        let s = try #require(control.suggestions.first)
        let he = TransferSuggestionSummary(s, locale: "he")
        #expect(he.units == 3)
        #expect(he.kinds == 1)
        #expect(he.product == "גרברות")
        #expect(TransferSuggestionSummary(s, locale: "en").product == "Gerberas")
    }

    @Test func dayEndDropsEmptyTiles() {
        let shown = DayEndTiles.shown([("cash", 1200), ("bit", 0), ("paybox", 0), ("units", 4), ("refund", -50)])
        #expect(shown == ["cash", "units", "refund"])
        #expect(DayEndTiles.shown([("a", 0)]).isEmpty)
    }
}
