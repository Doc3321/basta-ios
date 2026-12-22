import Testing
@testable import EponaKit

@Suite struct ActiveHoursTests {
    @Test func roundTripsSavedRanges() {
        let saved = [ActiveRange(day: 5, start: 420, end: 900)]
        let rows = ActiveHoursLogic.rows(saved)
        #expect(rows.count == 7)
        #expect(rows.filter(\.on).map(\.day) == [5])
        #expect(ActiveHoursLogic.ranges(rows) == saved)
    }

    @Test func presetsMatchTheWeb() {
        let friday = ActiveHoursLogic.apply(.fridayOnly, to: ActiveHoursLogic.rows([]))
        #expect(ActiveHoursLogic.ranges(friday) == [ActiveRange(day: 5, start: 420, end: 900)])
        let weekdays = ActiveHoursLogic.apply(.weekdays, to: ActiveHoursLogic.rows([]))
        #expect(ActiveHoursLogic.ranges(weekdays).map(\.day) == [0, 1, 2, 3, 4, 5])
        #expect(ActiveHoursLogic.ranges(ActiveHoursLogic.apply(.none, to: weekdays)).isEmpty)
    }

    @Test func flagsClosingBeforeOpening() {
        var rows = ActiveHoursLogic.rows([])
        rows[2] = ActiveDayRow(day: 2, on: true, start: 600, end: 500)
        #expect(ActiveHoursLogic.badDays(rows) == [2])
        #expect(ActiveHoursLogic.ranges(rows).isEmpty)
    }
}
