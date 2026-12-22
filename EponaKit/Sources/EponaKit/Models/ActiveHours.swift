import Foundation

// The business's days and hours ("ימים ושעות פעילות", `GET/PUT /v1/stall-ops/active-hours`,
// `stall_ops/active_hours_router.py`; the web's `components/stall-ops/ActiveHours.tsx`).
// Automatic SMS to staff go out only inside these hours (and up to `leadMinutes` before an
// opening); with none set nothing is texted, which the screens say. Read with `ops:read`, set by
// `ops:manage` managers of every stand. Days 0 = Sunday … 6 = Saturday, minutes from midnight.

/// spec: ActiveRange
public struct ActiveRange: Codable, Sendable, Hashable {
    public var day: Int
    public var start: Int
    public var end: Int

    public init(day: Int, start: Int, end: Int) {
        self.day = day
        self.start = start
        self.end = end
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day, start, end
    }
}

/// spec: ActiveHoursOut
public struct ActiveHoursOut: Codable, Sendable, Hashable {
    public var ranges: [ActiveRange]
    /// False: automatic SMS/WhatsApp to staff are off until hours are set.
    public var isSet: Bool
    public var activeNow: Bool
    /// Automatic texts may go out right now.
    public var textsNow: Bool
    public var leadMinutes: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case ranges
        case isSet = "is_set"
        case activeNow = "active_now"
        case textsNow = "texts_now"
        case leadMinutes = "lead_minutes"
    }
}

/// spec: ActiveHoursIn
public struct ActiveHoursIn: Codable, Sendable, Hashable {
    /// Empty = not set.
    public var ranges: [ActiveRange]?

    public init(ranges: [ActiveRange]) { self.ranges = ranges }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case ranges
    }
}

extension API {
    public static func getActiveHours() -> Endpoint<ActiveHoursOut> {
        .init(.get, "/v1/stall-ops/active-hours")
    }
    /// An empty list clears the hours (automatic texts stop).
    public static func setActiveHours(_ body: ActiveHoursIn) -> Endpoint<ActiveHoursOut> {
        .json(.put, "/v1/stall-ops/active-hours", body)
    }
}
