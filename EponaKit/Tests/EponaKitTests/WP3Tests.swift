import Foundation
import Testing
@testable import EponaKit

// WP3: the stand's hours and place, the stall's week, the chain alerts' settings and the new
// deep-link targets (so the AI helper and the bell never open Safari for them).

@Suite("Stand hours and place")
struct StandConfigTests {
    @Test func hoursRoundTrip() {
        let hours: [String: JSONValue] = [
            "0": .array([.array([.number(480), .number(1200)])]),
            "5": .array([.array([.number(420), .number(900)])]),
        ]
        let week = StandHours.week(from: hours)
        #expect(week.count == 7)
        #expect(week[0] == StandDayHours(closed: false, start: 480, end: 1200))
        #expect(week[1].closed)
        #expect(week[5].end == 900)
        #expect(StandHours.hours(from: week) == hours)
    }

    @Test func newStandDefaultsAndCopySunday() {
        let week = StandHours.defaultWeek
        #expect(week[4] == StandDayHours(closed: false, start: 480, end: 1200))
        #expect(week[5] == StandDayHours(closed: false, start: 420, end: 900))
        #expect(week[6].closed)
        var edited = week
        edited[0] = StandDayHours(closed: false, start: 540, end: 1080)
        let copied = StandHours.copySunday(edited)
        #expect(copied[1...4].allSatisfy { $0 == edited[0] })
        #expect(copied[5] == week[5])
        #expect(copied[6] == week[6])
    }

    @Test func midnightClosingAndLabels() {
        #expect(StandHours.minutes(hour: 0, minute: 0, closing: true) == 1440)
        #expect(StandHours.minutes(hour: 0, minute: 0, closing: false) == 0)
        #expect(StandHours.label(1440) == "24:00")
        #expect(StandHours.label(485) == "08:05")
        #expect(!StandDayHours(closed: false, start: 600, end: 600).isValid)
        #expect(StandDayHours(closed: true, start: 600, end: 600).isValid)
    }

    @Test func draftSendsEditedHours() {
        var draft = StandDraft()
        draft.name = "דוכן הצפון"
        #expect(draft.isValid)
        let body = draft.body(for: nil)
        #expect(body.hours?["6"] == nil)
        #expect(body.hours?["0"] != nil)
        draft.week[2] = StandDayHours(closed: false, start: 900, end: 600)
        #expect(!draft.isValid)
    }

    @Test func placeBodyAlwaysSendsTheRadius() throws {
        var place = StandPlaceDraft(nil)
        #expect(place.mode == .city)
        place.cityKey = "tel_aviv"
        let data = try APICoding.encoder().encode(place.body)
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.contains("\"presence_radius_m\":null"))
        #expect(json.contains("\"city_key\":\"tel_aviv\""))
        #expect(!json.contains("\"lat\""))

        place.mode = .pin
        place.lat = 32.08
        place.lng = 34.78
        place.ownRadius = true
        place.radius = 200
        let pin = place.body
        #expect(pin.cityKey == nil)
        #expect(pin.presenceRadiusM == 200)
        #expect(place.isValid)
        place.lat = 40.7
        #expect(!place.isValid)
    }
}

@Suite("Stall weekly schedule")
struct StallWeekTests {
    private let market = UUID()

    @Test func overnightAndOverlap() {
        #expect(StallWeek.isOvernight(start: "20:00", end: "02:00"))
        #expect(!StallWeek.isOvernight(start: "08:00", end: "14:00"))
        let a = StallDraftSlot(placeId: market, weekday: 0, start: "08:00", end: "14:00")
        let b = StallDraftSlot(placeId: market, weekday: 0, start: "13:00", end: "16:00")
        let c = StallDraftSlot(placeId: market, weekday: 0, start: "14:00", end: "16:00")
        #expect(StallWeek.hasOverlap([a, b]))
        #expect(!StallWeek.hasOverlap([a, c]))
        // A Saturday night slot meets Sunday morning.
        let night = StallDraftSlot(placeId: market, weekday: 6, start: "22:00", end: "03:00")
        let morning = StallDraftSlot(placeId: market, weekday: 0, start: "02:00", end: "06:00")
        #expect(StallWeek.hasOverlap([night, morning]))
    }

    @Test func validityAndBody() {
        let noPlace = StallDraftSlot(placeId: nil, weekday: 1, start: "08:00", end: "12:00")
        let same = StallDraftSlot(placeId: market, weekday: 1, start: "08:00", end: "08:00")
        let ok = StallDraftSlot(placeId: market, weekday: 3, start: "16:00", end: "21:00")
        #expect(!StallWeek.isValid(noPlace))
        #expect(!StallWeek.isValid(same))
        #expect(StallWeek.canSave([ok]))
        #expect(!StallWeek.canSave([ok, noPlace]))
        let body = StallWeek.body([ok])
        #expect(body.slots == [SlotIn(placeId: market, weekday: 3, start: "16:00", end: "21:00")])
        let late = StallDraftSlot(placeId: market, weekday: 2, start: "16:00", end: "18:00")
        #expect(StallWeek.slots(on: 3, [late, ok]).map(\.id) == [ok.id])
        #expect(StallWeek.hhmm(StallWeek.minutes("07:30")) == "07:30")
    }
}

@Suite("Chain alert settings")
struct ChainAlertSettingsTests {
    @Test func defaultsTogglesAndLimits() {
        var s = AlertSettingsIO(salesDropPct: 95).filled
        #expect(s.cashThresholdAgorot == 5000)
        #expect(s.isOn(.salesDrop))
        s.set(.salesDrop, on: false)
        #expect(!s.isOn(.salesDrop))
        #expect(s.disabledRules == ["sales_drop"])
        s.set(.salesDrop, on: true)
        #expect(s.disabledRules == [])
        #expect(s.clamped.salesDropPct == 90)
        #expect(ChainAlertRule.allCases.count == 6)
    }
}

@Suite("WP3 deep links")
struct WP3DeepLinkTests {
    private let id = UUID(uuidString: "6F1D0C4E-2B7A-4D8E-9A1B-3C5D7E9F1A2B")!

    @Test func standsStockPreviewCardsAndReview() {
        let lower = id.uuidString.lowercased()
        #expect(DeepLink.route(forWebPath: "/chain/branches/\(lower)") == .stand(id))
        #expect(DeepLink.route(forWebPath: "/chain/branches/nope") == .hub(.stands))
        #expect(DeepLink.route(forWebPath: "/chain/branches") == .hub(.stands))
        #expect(DeepLink.route(forWebPath: "/ops/stock") == .stockHub)
        #expect(DeepLink.route(forWebPath: "/ops/stock").presentation == .tab)
        #expect(DeepLink.route(forWebPath: "/en/ops/stock/\(lower)") == .standSupply(id))
        #expect(DeepLink.route(forWebPath: "/ops/preview") == .workerPreview(nil))
        #expect(DeepLink.route(forWebPath: "/ops/preview/\(lower)") == .workerPreview(id))
        #expect(DeepLink.route(forWebPath: "/reach/card/\(lower)") == .reachCard(id))
        #expect(DeepLink.route(forWebPath: "/payments/proofs/review") == .proofs(open: nil))
        #expect(DeepLink.route(forWebPath: "/chain/branches/\(lower)").presentation == .push)
    }

    @Test func copilotOpensThemInTheApp() {
        let web = URL(string: "https://app.example.com")!
        for path in ["/chain/branches/\(id.uuidString.lowercased())", "/ops/stock", "/ops/preview",
                     "/reach/card/\(id.uuidString.lowercased())", "/payments/proofs/review"] {
            if case .web = CopilotLogic.destination(path: path, officeWeb: web) {
                Issue.record("\(path) falls back to the web")
            }
        }
    }
}
