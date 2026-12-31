import Foundation

// Stand presence and proactive transfers: the pure rules the screens and the location service
// use. The server decides inside / outside and keeps the absences; the phone's pre-check only
// labels a reading and spaces the pings. Unit-tested in `PresenceTests`.

/// Great-circle distance (haversine) in metres.
public enum GeoDistance {
    public static let earthRadiusM = 6_371_000.0

    public static func meters(lat1: Double, lng1: Double, lat2: Double, lng2: Double) -> Double {
        let rad = Double.pi / 180
        let dLat = (lat2 - lat1) * rad
        let dLng = (lng2 - lng1) * rad
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * rad) * cos(lat2 * rad) * sin(dLng / 2) * sin(dLng / 2)
        let c = 2 * atan2(a.squareRoot(), (1 - a).squareRoot())
        return earthRadiusM * c
    }
}

/// The inside / outside pre-check: `distance <= radius + min(accuracy, 100)`, so a blurry fix
/// near the edge counts as inside (never more than 100 m of slack).
public enum PresenceGeo {
    public static let maxSlackM = 100.0

    public static func likelyInside(distanceM: Double, radiusM: Double, accuracyM: Double) -> Bool {
        let slack = min(max(accuracyM, 0), maxSlackM)
        return distanceM <= radiusM + slack
    }

    public static func likelyInside(_ fix: PresenceFix, stand: PresenceStandOut, radiusM: Int) -> Bool {
        let d = GeoDistance.meters(lat1: fix.lat, lng1: fix.lng, lat2: stand.lat, lng2: stand.lng)
        return likelyInside(distanceM: d, radiusM: Double(radiusM), accuracyM: fix.accuracyM)
    }
}

/// One location reading, as plain values (CoreLocation stays in the app).
public struct PresenceFix: Sendable, Hashable {
    public let lat: Double
    public let lng: Double
    public let accuracyM: Double
    public let at: Date

    public init(lat: Double, lng: Double, accuracyM: Double, at: Date) {
        self.lat = lat
        self.lng = lng
        self.accuracyM = accuracyM
        self.at = at
    }

    /// CoreLocation marks an unusable fix with a negative accuracy.
    public var usable: Bool { accuracyM >= 0 && (-90.0...90.0).contains(lat) && (-180.0...180.0).contains(lng) }
}

/// The phone's location permission, as the presence card needs it.
public enum LocationPermission: Sendable, Hashable {
    case notDetermined, denied, whenInUse, always

    public var granted: Bool { self == .whenInUse || self == .always }
}

/// How long ago someone left: "18 דק׳" under an hour, "שעה ו־5 דק׳" above.
public enum AwaySpan: Sendable, Hashable {
    case minutes(Int)
    case hours(Int, Int)

    public static func of(minutes: Int) -> AwaySpan {
        let m = max(0, minutes)
        return m < 60 ? .minutes(m) : .hours(m / 60, m % 60)
    }

    /// Minutes away: the server's `away_min`, else since `since`; nil when neither is known.
    public static func minutesAway(awayMin: Int?, since: Date?, now: Date) -> Int? {
        if let awayMin { return max(0, awayMin) }
        guard let since else { return nil }
        return max(0, Int(now.timeIntervalSince(since) / 60))
    }
}

/// A worker's chip on the managers' screens: "בדוכן" / "יצא לפני 18 דק׳" / "אין מיקום" /
/// "מיקום כבוי".
public enum PresenceChip: Sendable, Hashable {
    case atStand
    /// Outside the stand; minutes when known.
    case away(Int?)
    /// No reading (the phone hasn't sent one, or it's too old).
    case noLocation
    /// The employee paused sharing.
    case locationOff

    /// nil when the business doesn't use stand presence (no `presence` sent).
    public static func of(_ presence: EmployeePresenceOut?, now: Date) -> PresenceChip? {
        guard let p = presence else { return nil }
        switch p.state {
        case .inside: return .atStand
        case .outside: return .away(AwaySpan.minutesAway(awayMin: p.awayMin, since: p.since, now: now))
        case .unknown: return .noLocation
        case .paused: return .locationOff
        }
    }

    /// Away past the break allowance (the chip turns to the warning colour).
    public func pastGrace(_ graceMin: Int?) -> Bool {
        guard case .away(let away) = self, let minutes = away, let graceMin else { return false }
        return minutes > graceMin
    }
}

/// The employee's own status line on the station home: "בדוכן ✓" / "מחוץ לדוכן" / "מיקום כבוי",
/// or "בודק מיקום…" before the first reading.
public enum PresenceLine: Sendable, Hashable {
    case atStand, outside, checking, off

    /// nil when presence isn't used or the consent card is showing instead.
    public static func of(_ presence: StationPresenceOut?, permission: LocationPermission) -> PresenceLine? {
        guard let p = presence, p.enabled, !p.consentNeeded else { return nil }
        if p.state == .paused || !permission.granted { return .off }
        switch p.state {
        case .inside: return .atStand
        case .outside: return .outside
        case .unknown, .paused: return .checking
        }
    }
}

/// When the next reading may go out. Region enter / exit always do (iOS may repeat one within a
/// minute; the repeat is dropped); the heartbeat goes every five minutes, sooner (after a
/// minute) when the phone's pre-check flipped since the last reading.
public struct PingThrottle: Sendable, Hashable {
    public static let heartbeatEvery: TimeInterval = 5 * 60
    /// Timer drift: a heartbeat a few seconds early still counts as five minutes.
    public static let heartbeatSlack: TimeInterval = 10
    public static let repeatWindow: TimeInterval = 60

    public private(set) var lastSent: Date?
    public private(set) var lastInside: Bool?
    private var lastByTrigger: [PresenceTrigger: Date] = [:]

    public init() {}

    public func shouldSend(_ trigger: PresenceTrigger, at now: Date, inside: Bool?) -> Bool {
        switch trigger {
        case .watch, .regionEnter, .regionExit:
            guard let last = lastByTrigger[trigger] else { return true }
            return now.timeIntervalSince(last) >= Self.repeatWindow
        case .heartbeat:
            guard let last = lastSent else { return true }
            let gap = now.timeIntervalSince(last)
            if gap >= Self.heartbeatEvery - Self.heartbeatSlack { return true }
            if let inside, let lastInside, inside != lastInside { return gap >= Self.repeatWindow }
            return false
        }
    }

    public mutating func record(_ trigger: PresenceTrigger, at now: Date, inside: Bool?) {
        lastSent = now
        lastByTrigger[trigger] = now
        if let inside { lastInside = inside }
    }

    public mutating func reset() { self = PingThrottle() }
}

/// "ייגמר בעוד כ־40 דק׳": the pace suggestion's minutes, rounded the way people say them.
public enum RunsOut: Sendable, Hashable {
    case now
    case minutes(Int)
    /// "בעוד כשעה".
    case hour
    /// Halves too: 1.5, 2, 2.5…
    case hours(Double)

    /// The website's rounding (`control-logic.ts::runsOutWhen`): five-minute steps up to an hour,
    /// then half hours.
    public static func of(minutes: Int) -> RunsOut {
        if minutes <= 0 { return .now }
        if minutes < 60 {
            return .minutes(minutes < 5 ? minutes : Int((Double(minutes) / 5).rounded()) * 5)
        }
        let hours = (Double(minutes) / 60 * 2).rounded() / 2
        return hours <= 1 ? .hour : .hours(hours)
    }
}
