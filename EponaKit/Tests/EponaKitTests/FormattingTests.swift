import Foundation
import Testing
@testable import EponaKit

private let LRI = "\u{2066}"
private let PDI = "\u{2069}"

@Suite("Money: agorot → ₪")
struct MoneyTests {
    @Test func englishPutsTheSymbolFirst() {
        #expect(Money.format(12990, locale: .en) == "₪129.90")
        #expect(Money.format(12900, locale: .en) == "₪129")
        #expect(Money.format(12900, locale: .en, agorotMode: .always) == "₪129.00")
        #expect(Money.format(5, locale: .en) == "₪0.05")
        #expect(Money.format(123_456_700, locale: .en) == "₪1,234,567")
    }

    @Test func hebrewIsIsolatedWithTheSymbolAfter() {
        let s = Money.format(12990, locale: .he)
        #expect(s == "\u{2067}\(LRI)129.90\(PDI)\u{00A0}₪\(PDI)")
        #expect(Bidi.strip(Money.format(-4550, locale: .he)) == "-45.50\u{00A0}₪")
    }

    @Test func signedDifferences() {
        #expect(Money.signed(2000, locale: .en) == "\(LRI)+₪20\(PDI)")
        #expect(Money.signed(-3550, locale: .en) == "\(LRI)\u{2212}₪35.50\(PDI)")
        #expect(Money.signed(0, locale: .en) == "₪0")
        #expect(Bidi.strip(Money.signed(-3550, locale: .he)) == "\u{2212}35.50\u{00A0}₪")
    }

    @Test func compactAmounts() {
        #expect(Money.compact(1_240_000, locale: .en) == "₪12.4K")
        #expect(Money.compact(99_900, locale: .en) == "₪999")
        #expect(Money.compact(250_000_000, locale: .en) == "₪2.5M")
    }

    @Test(arguments: [
        ("120", 12000), ("120.5", 12050), ("1,250.90", 125090), ("₪80", 8000), (" 0.05 ", 5), (".5", 50),
    ])
    func parsesWhatACashierTypes(text: String, agorot: Int) {
        #expect(Money.parse(text) == agorot)
    }

    @Test(arguments: ["", "abc", "1.234", "-5", "1.2.3"])
    func rejectsNonAmounts(text: String) {
        #expect(Money.parse(text) == nil)
    }
}

@Suite("Bidi-safe numbers")
struct NumberTextTests {
    @Test func grouping() {
        #expect(NumberText.grouped(0) == "0")
        #expect(NumberText.grouped(999) == "999")
        #expect(NumberText.grouped(1000) == "1,000")
        #expect(NumberText.grouped(-1_234_567) == "1,234,567")
    }

    @Test func decimals() {
        #expect(NumberText.decimal(78.44) == "78.4")
        #expect(NumberText.decimal(78.0) == "78")
        #expect(NumberText.decimal(1.05, maxFraction: 2) == "1.05")
        #expect(NumberText.decimal(2.5, minFraction: 2, maxFraction: 2) == "2.50")
    }

    @Test func hebrewNegativesAreIsolated() {
        #expect(NumberText.number(-0.06, locale: .he, maxFraction: 2) == "\(LRI)-0.06\(PDI)")
        #expect(NumberText.number(-0.06, locale: .en, maxFraction: 2) == "-0.06")
        #expect(NumberText.number(12, locale: .he) == "12")
    }

    @Test func signedValuesUseTheMinusSign() {
        #expect(NumberText.signed(1.2, locale: .he) == "\(LRI)+1.2\(PDI)")
        #expect(NumberText.signed(-0.4, locale: .he) == "\(LRI)\u{2212}0.4\(PDI)")
        #expect(NumberText.signed(0.01, locale: .he) == "0")
    }

    @Test func changeVsLastWeek() {
        #expect(NumberText.change(11200, vs: 10000, locale: .he) == "\(LRI)+12%\(PDI)")
        #expect(NumberText.change(7000, vs: 10000, locale: .en) == "\(LRI)\u{2212}30%\(PDI)")
        #expect(NumberText.change(100, vs: 0, locale: .he) == nil)
    }

    @Test func israeliPhones() {
        #expect(PhoneText.format("+972541234567") == "\(LRI)054-123-4567\(PDI)")
        #expect(PhoneText.format("+97231234567") == "\(LRI)03-123-4567\(PDI)")
        #expect(PhoneText.format("0541234567") == "\(LRI)054-123-4567\(PDI)")
        #expect(PhoneText.format("+14155550100") == "\(LRI)+14155550100\(PDI)")
        #expect(PhoneText.format(nil) == "")
    }

    @Test func stripRemovesMarksAndIsolates() {
        #expect(Bidi.strip("\u{200F}\(LRI)12\(PDI)") == "12")
    }
}

@Suite("Asia/Jerusalem business time")
struct JerusalemTimeTests {
    @Test func dayBoundaryFollowsJerusalemNotUTC() {
        // 21:30Z on Saturday is already Sunday 00:30 in Israel (IDT, UTC+3).
        let d = APIDateTime.parse("2026-10-03T21:30:00Z")!
        #expect(JerusalemTime.day(of: d) == LocalDate(year: 2026, month: 10, day: 4))
        #expect(JerusalemTime.hour(of: d) == 0)
        #expect(JerusalemTime.clock(d) == "00:30")
    }

    @Test func winterOffsetIsTwoHours() {
        let d = APIDateTime.parse("2026-12-31T22:30:00Z")!
        #expect(JerusalemTime.day(of: d) == LocalDate(year: 2027, month: 1, day: 1))
        #expect(JerusalemTime.clock(d) == "00:30")
    }

    @Test func dstEndNight() {
        // Clocks go back at 02:00 on 25 Oct 2026: 23:30Z is 01:30 IST, 00:30Z is 02:30 IST.
        #expect(JerusalemTime.clock(APIDateTime.parse("2026-10-24T23:30:00Z")!) == "01:30")
        #expect(JerusalemTime.clock(APIDateTime.parse("2026-10-25T00:30:00Z")!) == "02:30")
        let day = LocalDate(year: 2026, month: 10, day: 25)
        #expect(JerusalemTime.adding(days: 1, to: day) == LocalDate(year: 2026, month: 10, day: 26))
    }

    @Test func weekdaysAreSundayZero() {
        #expect(JerusalemTime.weekday(of: LocalDate(year: 2026, month: 10, day: 4)) == 0)
        #expect(JerusalemTime.weekday(of: LocalDate(year: 2026, month: 3, day: 27)) == 5)
        let week = JerusalemTime.week(containing: LocalDate(year: 2026, month: 10, day: 8))
        #expect(week.lowerBound == LocalDate(year: 2026, month: 10, day: 4))
        #expect(week.upperBound == LocalDate(year: 2026, month: 10, day: 10))
    }

    @Test func windowsAndRanges() {
        #expect(JerusalemTime.clock(minutes: 570) == "09:30")
        #expect(JerusalemTime.clock(minutes: 1500) == "01:00")
        #expect(JerusalemTime.timeRange(startMinutes: 570, endMinutes: 615) == "\(LRI)09:30–10:15\(PDI)")
        #expect(JerusalemTime.shortDate(LocalDate(year: 2026, month: 10, day: 4)) == "04/10")
    }
}

@Suite("API date-times and dates")
struct CodingTests {
    @Test func parsesPydanticDateTimes() {
        let a = APIDateTime.parse("2026-10-04T06:30:00Z")!
        #expect(APIDateTime.parse("2026-10-04T06:30:00.123456Z")!.timeIntervalSince(a) > 0.1234)
        #expect(APIDateTime.parse("2026-10-04T09:30:00+03:00") == a)
        #expect(APIDateTime.parse("2026-10-04T09:30:00+0300") == a)
        #expect(APIDateTime.parse("2026-10-04T06:30:00") == a)  // naive = UTC
        #expect(APIDateTime.parse("2026-10-04") == nil)
        #expect(APIDateTime.parse("2026-13-04T06:30:00Z") == nil)
        #expect(APIDateTime.parse("2026-10-04T06:30:00Zjunk") == nil)
    }

    @Test func formatsLikeTheWebPOS() {
        let d = APIDateTime.parse("2026-10-04T06:30:00.250Z")!
        #expect(APIDateTime.format(d) == "2026-10-04T06:30:00.250Z")
    }

    @Test func localDates() throws {
        #expect(LocalDate("2026-10-04") == LocalDate(year: 2026, month: 10, day: 4))
        #expect(LocalDate("2026-1-4") == nil)
        #expect(LocalDate(year: 2026, month: 1, day: 4).description == "2026-01-04")
        let decoded = try JSONDecoder().decode([LocalDate].self, from: Data(#"["2026-10-04"]"#.utf8))
        #expect(decoded.first == LocalDate(year: 2026, month: 10, day: 4))
    }

    @Test func unknownEnumValuesDontBreakDecoding() throws {
        let s = try JSONDecoder().decode([OrderStatus].self, from: Data(#"["ready","teleported"]"#.utf8))
        #expect(s == [.ready, .unknown])
    }
}
