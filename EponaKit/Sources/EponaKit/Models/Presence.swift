import Foundation

// Stand presence (geofence), privacy first (`docs/runbooks/ios-app.md` → Stand presence). The
// employee's phone says only whether they are at their stand during an open shift: one fix per
// region enter / exit and a foreground heartbeat, never a route. The server keeps the state and
// the absences; managers see "בדוכן" / "יצא לפני 18 דק׳".
//
// Pending contract: these schemas are being added to the API in parallel and are not in
// `openapi.json` yet. They carry `/// spec:` so the checker compares them once they land, and
// `scripts/check-models.py` (`PENDING_SCHEMAS`) skips them until then. They are not in
// `SpecConformanceTests.swift` yet; add them there after `pnpm gen:api`.

/// Where the employee is, as the server last decided (`state`).
public enum PresenceState: String, OpenEnum, CaseIterable {
    case inside, outside
    /// No reading yet (or too old to say).
    case unknown
    /// The employee paused location sharing (or never consented).
    case paused
    public static var unknownValue: PresenceState { .unknown }
}

/// What made the phone send a reading (`PresencePingIn.trigger`).
public enum PresenceTrigger: String, Sendable, Hashable, Codable, CaseIterable {
    /// The first reading when the phone starts watching the stand.
    case watch
    case regionEnter = "region_enter"
    case regionExit = "region_exit"
    /// The app came to the front, and every five minutes while it is there.
    case heartbeat
}

/// Why a stand transfer is suggested (`StandTransferSuggestionOut.reason`): the stand is in the
/// red, or at today's pace it runs out soon.
public enum TransferReason: String, OpenEnum, CaseIterable {
    case red, pace
    case unknown
    public static var unknownValue: TransferReason { .unknown }
}

/// spec: PresenceStandOut
public struct PresenceStandOut: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let lat: Double
    public let lng: Double
    public let name: String

    public init(branchId: UUID, name: String, lat: Double, lng: Double) {
        self.branchId = branchId
        self.name = name
        self.lat = lat
        self.lng = lng
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case lat, lng, name
    }
}

/// spec: StationPresenceOut
public struct StationPresenceOut: Codable, Sendable, Hashable {
    public let consentNeeded: Bool
    public let consentVersion: String
    public let enabled: Bool
    public let graceMin: Int
    public let radiusM: Int
    public let since: Date?
    public let stand: PresenceStandOut?
    public let state: PresenceState

    public init(
        enabled: Bool, consentNeeded: Bool, consentVersion: String, radiusM: Int, graceMin: Int,
        stand: PresenceStandOut?, state: PresenceState, since: Date?
    ) {
        self.enabled = enabled
        self.consentNeeded = consentNeeded
        self.consentVersion = consentVersion
        self.radiusM = radiusM
        self.graceMin = graceMin
        self.stand = stand
        self.state = state
        self.since = since
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case consentNeeded = "consent_needed"
        case consentVersion = "consent_version"
        case enabled
        case graceMin = "grace_min"
        case radiusM = "radius_m"
        case since, stand, state
    }

    /// The employee agreed and didn't pause: the phone may send readings during a shift.
    public var sharing: Bool { enabled && !consentNeeded && state != .paused }
}

/// spec: PresenceConsentIn
public struct PresenceConsentIn: Codable, Sendable, Hashable {
    public let granted: Bool
    public let version: String

    public init(version: String, granted: Bool) {
        self.version = version
        self.granted = granted
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case granted, version }
}

/// spec: PresencePingIn
public struct PresencePingIn: Codable, Sendable, Hashable {
    public let accuracyM: Double
    public let at: Date
    public let clientUuid: String
    public let lat: Double
    public let lng: Double
    public let source: String
    public let trigger: String

    public init(clientUuid: String, at: Date, lat: Double, lng: Double, accuracyM: Double, trigger: PresenceTrigger) {
        self.clientUuid = clientUuid
        self.at = at
        self.lat = lat
        self.lng = lng
        self.accuracyM = accuracyM
        self.source = "ios"
        self.trigger = trigger.rawValue
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accuracyM = "accuracy_m"
        case at
        case clientUuid = "client_uuid"
        case lat, lng, source, trigger
    }
}

/// A worker's presence on the employees list and their screen.
/// spec: PresenceBriefOut
public struct EmployeePresenceOut: Codable, Sendable, Hashable {
    public let awayMin: Int?
    public let since: Date?
    public let state: PresenceState

    public init(state: PresenceState, since: Date? = nil, awayMin: Int? = nil) {
        self.state = state
        self.since = since
        self.awayMin = awayMin
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case awayMin = "away_min"
        case since, state
    }
}

/// One time away from the stand today. `distance_bucket` is coarse on purpose ("near" / "far"),
/// never a place.
/// spec: PresenceAbsenceOut
public struct PresenceAbsenceOut: Codable, Sendable, Hashable, Identifiable {
    public let distanceBucket: String?
    public let endedAt: Date?
    public let minutes: Int?
    public let startedAt: Date

    public var id: Date { startedAt }

    public init(startedAt: Date, endedAt: Date?, minutes: Int?, distanceBucket: String?) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.minutes = minutes
        self.distanceBucket = distanceBucket
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case distanceBucket = "distance_bucket"
        case endedAt = "ended_at"
        case minutes
        case startedAt = "started_at"
    }
}

/// Managers' presence board (`GET /v1/stall-ops/presence?day=`).
/// spec: PresenceRowOut
public struct PresenceRowOut: Codable, Sendable, Hashable, Identifiable {
    public let absencesToday: Int
    public let awayMin: Int?
    public let branchId: UUID
    public let branchName: String
    public let longestAbsenceMin: Int?
    public let number: Int?
    public let since: Date?
    public let state: PresenceState
    public let workerId: UUID
    public let workerName: String

    public var id: UUID { workerId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case absencesToday = "absences_today"
        case awayMin = "away_min"
        case branchId = "branch_id"
        case branchName = "branch_name"
        case longestAbsenceMin = "longest_absence_min"
        case number, since, state
        case workerId = "worker_id"
        case workerName = "worker_name"
    }

    public var presence: EmployeePresenceOut { EmployeePresenceOut(state: state, since: since, awayMin: awayMin) }
}
