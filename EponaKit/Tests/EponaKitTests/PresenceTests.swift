import Foundation
import Testing
@testable import EponaKit

enum PresenceSample {
    static let big = ControlSample.big

    static func presence(state: String = "unknown", consentNeeded: Bool = false, enabled: Bool = true) -> String {
        """
        {"enabled":\(enabled),"consent_needed":\(consentNeeded),"consent_version":"2026-10","radius_m":80,"grace_min":15,
         "stand":{"branch_id":"\(big)","name":"BIG","lat":32.0853,"lng":34.7818},
         "state":"\(state)","since":"2026-10-04T06:10:00Z"}
        """
    }

    /// About 50 m north of the stand.
    static let nearFix = PresenceFix(lat: 32.08575, lng: 34.7818, accuracyM: 12, at: fixedNow)
    /// About 1 km north.
    static let farFix = PresenceFix(lat: 32.0943, lng: 34.7818, accuracyM: 12, at: fixedNow)
}

@Suite("Stand presence rules")
struct PresenceLogicTests {
    @Test func haversineMatchesKnownDistances() {
        // One degree of latitude is ~111.2 km.
        let d = GeoDistance.meters(lat1: 32, lng1: 34.78, lat2: 33, lng2: 34.78)
        #expect(abs(d - 111_195) < 50)
        #expect(GeoDistance.meters(lat1: 32.0853, lng1: 34.7818, lat2: 32.0853, lng2: 34.7818) == 0)
        // Tel Aviv → Jerusalem, ~54 km.
        let tlvJlm = GeoDistance.meters(lat1: 32.0853, lng1: 34.7818, lat2: 31.7683, lng2: 35.2137)
        #expect(abs(tlvJlm - 54_000) < 1_500)
    }

    @Test func preCheckAddsTheAccuracyUpToOneHundredMetres() {
        #expect(PresenceGeo.likelyInside(distanceM: 80, radiusM: 80, accuracyM: 0))
        #expect(!PresenceGeo.likelyInside(distanceM: 81, radiusM: 80, accuracyM: 0))
        #expect(PresenceGeo.likelyInside(distanceM: 120, radiusM: 80, accuracyM: 40))
        #expect(PresenceGeo.likelyInside(distanceM: 180, radiusM: 80, accuracyM: 500))  // slack capped at 100
        #expect(!PresenceGeo.likelyInside(distanceM: 181, radiusM: 80, accuracyM: 500))
        #expect(!PresenceGeo.likelyInside(distanceM: 81, radiusM: 80, accuracyM: -1))  // invalid accuracy: no slack
    }

    @Test func preCheckOnRealCoordinates() {
        let stand = PresenceStandOut(branchId: UUID(), name: "BIG", lat: 32.0853, lng: 34.7818)
        #expect(PresenceGeo.likelyInside(PresenceSample.nearFix, stand: stand, radiusM: 80))
        #expect(!PresenceGeo.likelyInside(PresenceSample.farFix, stand: stand, radiusM: 80))
        #expect(!PresenceFix(lat: 0, lng: 0, accuracyM: -1, at: fixedNow).usable)
    }

    @Test func minutesAwayFormatting() {
        #expect(AwaySpan.of(minutes: 18) == .minutes(18))
        #expect(AwaySpan.of(minutes: 0) == .minutes(0))
        #expect(AwaySpan.of(minutes: -3) == .minutes(0))
        #expect(AwaySpan.of(minutes: 60) == .hours(1, 0))
        #expect(AwaySpan.of(minutes: 125) == .hours(2, 5))
        let since = fixedNow.addingTimeInterval(-18 * 60 - 30)
        #expect(AwaySpan.minutesAway(awayMin: nil, since: since, now: fixedNow) == 18)
        #expect(AwaySpan.minutesAway(awayMin: 22, since: since, now: fixedNow) == 22)  // the server's number wins
        #expect(AwaySpan.minutesAway(awayMin: nil, since: nil, now: fixedNow) == nil)
    }

    @Test func chipStateMapping() {
        #expect(PresenceChip.of(nil, now: fixedNow) == nil)
        #expect(PresenceChip.of(EmployeePresenceOut(state: .inside), now: fixedNow) == .atStand)
        #expect(PresenceChip.of(EmployeePresenceOut(state: .outside, awayMin: 18), now: fixedNow) == .away(18))
        #expect(PresenceChip.of(EmployeePresenceOut(state: .outside), now: fixedNow) == .away(nil))
        #expect(PresenceChip.of(EmployeePresenceOut(state: .unknown), now: fixedNow) == .noLocation)
        #expect(PresenceChip.of(EmployeePresenceOut(state: .paused), now: fixedNow) == .locationOff)
        #expect(PresenceChip.away(18).pastGrace(15))
        #expect(!PresenceChip.away(10).pastGrace(15))
        #expect(!PresenceChip.atStand.pastGrace(15))
    }

    @Test func stationLineMapping() throws {
        let decoder = APICoding.decoder()
        let inside = try decoder.decode(StationPresenceOut.self, from: Data(PresenceSample.presence(state: "inside").utf8))
        let outside = try decoder.decode(StationPresenceOut.self, from: Data(PresenceSample.presence(state: "outside").utf8))
        let paused = try decoder.decode(StationPresenceOut.self, from: Data(PresenceSample.presence(state: "paused").utf8))
        let consent = try decoder.decode(StationPresenceOut.self, from: Data(PresenceSample.presence(consentNeeded: true).utf8))
        let fresh = try decoder.decode(StationPresenceOut.self, from: Data(PresenceSample.presence().utf8))
        #expect(PresenceLine.of(inside, permission: .always) == .atStand)
        #expect(PresenceLine.of(outside, permission: .whenInUse) == .outside)
        #expect(PresenceLine.of(paused, permission: .always) == .off)
        #expect(PresenceLine.of(inside, permission: .denied) == .off)
        #expect(PresenceLine.of(fresh, permission: .always) == .checking)
        #expect(PresenceLine.of(consent, permission: .always) == nil)
        #expect(PresenceLine.of(nil, permission: .always) == nil)
        #expect(inside.radiusM == 80 && inside.graceMin == 15 && inside.stand?.name == "BIG")
        #expect(!paused.sharing && inside.sharing && !consent.sharing)
    }

    @Test func throttleSpacesHeartbeatsAndDropsRepeatedRegionEvents() {
        var t = PingThrottle()
        let t0 = fixedNow
        #expect(t.shouldSend(.heartbeat, at: t0, inside: true))
        t.record(.heartbeat, at: t0, inside: true)
        #expect(!t.shouldSend(.heartbeat, at: t0.addingTimeInterval(120), inside: true))
        #expect(t.shouldSend(.heartbeat, at: t0.addingTimeInterval(295), inside: true))  // within the slack
        // The pre-check flipped: after a minute, not before.
        #expect(!t.shouldSend(.heartbeat, at: t0.addingTimeInterval(30), inside: false))
        #expect(t.shouldSend(.heartbeat, at: t0.addingTimeInterval(61), inside: false))
        // Region events always go, except the same one again within a minute.
        #expect(t.shouldSend(.regionExit, at: t0.addingTimeInterval(5), inside: false))
        t.record(.regionExit, at: t0.addingTimeInterval(5), inside: false)
        #expect(!t.shouldSend(.regionExit, at: t0.addingTimeInterval(30), inside: false))
        #expect(t.shouldSend(.regionEnter, at: t0.addingTimeInterval(30), inside: true))
        #expect(t.shouldSend(.regionExit, at: t0.addingTimeInterval(70), inside: false))
        t.reset()
        #expect(t.lastSent == nil && t.shouldSend(.heartbeat, at: t0, inside: nil))
    }

    @Test func runsOutRoundsTheWayPeopleSayIt() {
        #expect(RunsOut.of(minutes: 40) == .minutes(40))
        #expect(RunsOut.of(minutes: 42) == .minutes(40))
        #expect(RunsOut.of(minutes: 43) == .minutes(45))
        #expect(RunsOut.of(minutes: 4) == .minutes(4))
        #expect(RunsOut.of(minutes: 7) == .minutes(5))
        #expect(RunsOut.of(minutes: 0) == .now)
        #expect(RunsOut.of(minutes: 60) == .hour)
        #expect(RunsOut.of(minutes: 74) == .hour)
        #expect(RunsOut.of(minutes: 80) == .hours(1.5))
        #expect(RunsOut.of(minutes: 150) == .hours(2.5))
    }
}

@Suite("Proactive transfer suggestions")
struct ProactiveTransferTests {
    static let suggestion = """
    {"product_id":"\(ControlSample.gerbera)","product_he":"גרברות","product_en":"Gerberas","photo_url":null,
     "from_branch_id":"\(ControlSample.camp)","from_name":"מחנה 80","to_branch_id":"\(ControlSample.big)","to_name":"BIG",
     "quantity":3,"to_left":9,"from_left":14,"km":4.2,"reason":"pace","runs_out_in_min":40,"source_sold":6,"source_left":14,
     "sentence_he":"ב-BIG ייגמרו הגרברות בעוד כ־40 דקות.","sentence_en":"BIG runs out of Gerberas in about 40 minutes."}
    """

    @Test func decodesTheNewOptionalFields() throws {
        let s = try APICoding.decoder().decode(StandTransferSuggestionOut.self, from: Data(Self.suggestion.utf8))
        #expect(s.reason == .pace && s.paceMinutes == 40)
        #expect(s.sourceSold == 6 && s.sourceLeft == 14)
        #expect(s.sentence(locale: "en").hasPrefix("BIG runs out"))
    }

    @Test func oldAnswersAndUnknownReasonsStillDecode() throws {
        let old = Self.suggestion
            .replacingOccurrences(of: #""reason":"pace","runs_out_in_min":40,"source_sold":6,"source_left":14,"#, with: "")
        let s = try APICoding.decoder().decode(StandTransferSuggestionOut.self, from: Data(old.utf8))
        #expect(s.reason == nil && s.paceMinutes == nil)
        let red = Self.suggestion.replacingOccurrences(of: #""reason":"pace""#, with: #""reason":"red""#)
        #expect(try APICoding.decoder().decode(StandTransferSuggestionOut.self, from: Data(red.utf8)).paceMinutes == nil)
        let odd = Self.suggestion.replacingOccurrences(of: #""reason":"pace""#, with: #""reason":"weather""#)
        #expect(try APICoding.decoder().decode(StandTransferSuggestionOut.self, from: Data(odd.utf8)).reason == .unknown)
    }

    @Test func employeeRowsCarryPresenceWhenSent() throws {
        let withPresence = ControlSample.employees.replacingOccurrences(
            of: #""on_shift":true,"closed":false,"confirmed":false}"#,
            with: #""on_shift":true,"closed":false,"confirmed":false,"presence":{"state":"outside","since":"2026-10-04T06:12:00Z","away_min":18}}"#)
        let out = try APICoding.decoder().decode(EmployeesOut.self, from: Data(withPresence.utf8))
        let dana = try #require(out.rows.first { $0.number == 129 })
        #expect(PresenceChip.of(dana.presence, now: fixedNow) == .away(18))
        #expect(out.rows.first { $0.number == 101 }?.presence == nil)
    }

    @Test func presenceActionsAreKnownAndOddOnesStayUnknown() throws {
        let raw = #"[{"kind":"presence","key":"presence:1","facts":{"worker":"דנה","away_min":25}},{"kind":"teleport","key":"x","facts":{}}]"#
        let actions = try APICoding.decoder().decode([ControlActionOut].self, from: Data(raw.utf8))
        #expect(actions.map(\.kind) == [.presence, .unknown])
        #expect(actions[0].int("away_min") == 25)
    }
}

@MainActor
@Suite("Stand presence model")
struct PresenceModelTests {
    @Test func consentAndPingsGoToTheAPI() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/station/presence", .json(200, PresenceSample.presence(consentNeeded: true)))
        t.on("POST", "/v1/station/presence/consent", .json(200, PresenceSample.presence(state: "unknown")))
        t.on("POST", "/v1/station/presence", .json(200, PresenceSample.presence(state: "inside")))
        let model = StationPresenceModel(api: makeClient(t))
        await model.load()
        #expect(model.showsConsent)
        #expect(await model.setConsent(true))
        let consent = json(try #require(t.requests(to: "/v1/station/presence/consent").first))
        #expect(consent["version"] as? String == "2026-10" && consent["granted"] as? Bool == true)
        #expect(!model.showsConsent)

        let result = await model.ping(PresenceSample.nearFix, trigger: .regionEnter, now: fixedNow, clientUUID: "presence-abc12345")
        #expect(result == .sent)
        #expect(model.presence?.state == .inside)
        let ping = json(try #require(t.requests(to: "/v1/station/presence").first { $0.httpMethod == "POST" }))
        #expect(ping["trigger"] as? String == "region_enter")
        #expect(ping["source"] as? String == "ios")
        #expect(ping["client_uuid"] as? String == "presence-abc12345")
        #expect(ping["accuracy_m"] as? Double == 12)
        #expect(ping["at"] is String)
        // A heartbeat right after is spaced out.
        #expect(await model.ping(PresenceSample.nearFix, trigger: .heartbeat, now: fixedNow.addingTimeInterval(30)) == .throttled)
    }

    @Test func noOpenShiftAndPausedStopReadings() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/station/presence", .json(200, PresenceSample.presence(state: "unknown")))
        t.on("POST", "/v1/station/presence", problem(409, "no-open-shift"))
        t.on("POST", "/v1/station/presence/consent", .json(200, PresenceSample.presence(state: "paused")))
        let model = StationPresenceModel(api: makeClient(t))
        await model.load()
        #expect(await model.ping(PresenceSample.farFix, trigger: .heartbeat, now: fixedNow) == .noOpenShift)
        #expect(model.noOpenShift)
        #expect(await model.setConsent(false))
        #expect(model.presence?.state == .paused)
        #expect(await model.ping(PresenceSample.farFix, trigger: .heartbeat, now: fixedNow) == .notSharing)
    }

    @Test func aBusinessWithoutPresenceShowsNothing() async {
        let t = MockTransport()  // every route answers 404
        let model = StationPresenceModel(api: makeClient(t))
        await model.load()
        #expect(!model.available && !model.showsConsent && model.line == nil)
    }
}
