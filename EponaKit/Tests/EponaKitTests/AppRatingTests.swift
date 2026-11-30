import Foundation
import Testing
@testable import EponaKit

struct AppRatingTests {
    @Test func pacerAsksAfterEnoughGoodMomentsOnceADay() {
        var pacer = AppRatingPacer()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for _ in 0..<5 { #expect(pacer.record(.sale, now: start) == false) }
        let asked = pacer.record(.sale, now: start)
        #expect(asked)
        #expect(pacer.points == 0 && pacer.lastCheck == start)
        // A closed day is worth a check on its own, but not twice the same day.
        #expect(pacer.record(.dayClosed, now: start.addingTimeInterval(3600)) == false)
        let askedAgain = pacer.record(.sale, now: start.addingTimeInterval(AppRatingPacer.checkEvery + 1))
        #expect(askedAgain)
    }

    @Test func lowStarsAskWhatWasWrong() {
        #expect((1...5).map(AppRatingRules.asksWhatWasWrong) == [true, true, true, false, false])
        #expect(AppRatingRules.asksWhatWasWrong(0) == false)
        #expect(AppRatingRules.comment("  \n ") == nil)
        #expect(AppRatingRules.comment("  slow till ") == "slow till")
        #expect(AppRatingRules.comment(String(repeating: "x", count: 3000))?.count == AppRatingRules.commentMax)
    }
}
