import Foundation
import Observation

/// The employee's stand presence (`/v1/station/presence`): whether the business uses it, the
/// consent card, the status line, and the readings the app's location service sends. Nothing
/// about location is kept here beyond the last answer; the service hands over one fix at a time.
@MainActor
@Observable
public final class StationPresenceModel {
    public private(set) var presence: StationPresenceOut?
    /// False when the API doesn't offer it (404 / 403): nothing shows.
    public private(set) var available = true
    public private(set) var busy = false
    /// The last reading was refused because no shift is open (409 `no-open-shift`).
    public private(set) var noOpenShift = false
    /// Set by the location service.
    public var permission: LocationPermission = .notDetermined
    public var problem: APIError?
    /// "לא עכשיו" on the consent card hides it until the next launch (nothing is sent).
    public var consentDismissed = false
    public private(set) var throttle = PingThrottle()

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            presence = try await api.send(API.getStationPresence())
            available = true
            problem = nil
        } catch {
            let failure = APIError.from(error)
            if case .problem(let p) = failure, p.status == 404 || p.status == 403 {
                available = false
                presence = nil
            } else {
                problem = failure
            }
        }
    }

    /// The consent card shows: the business uses presence and this version wasn't answered.
    public var showsConsent: Bool {
        guard available, let p = presence else { return false }
        return p.enabled && p.consentNeeded && !consentDismissed
    }

    public var line: PresenceLine? { available ? PresenceLine.of(presence, permission: permission) : nil }

    /// Grant (or resume) with `true`, pause with `false`.
    @discardableResult
    public func setConsent(_ granted: Bool) async -> Bool {
        guard let version = presence?.consentVersion else { return false }
        busy = true
        defer { busy = false }
        do {
            presence = try await api.send(API.setStationPresenceConsent(PresenceConsentIn(version: version, granted: granted)))
            if !granted { throttle.reset() }
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public enum PingResult: Sendable, Equatable {
        case sent, throttled, noOpenShift, notSharing, failed
    }

    /// Sends one reading when sharing and the throttle allows it. The phone's pre-check
    /// (`PresenceGeo`) only spaces the heartbeats; the server decides.
    @discardableResult
    public func ping(
        _ fix: PresenceFix, trigger: PresenceTrigger, now: Date = Date(),
        clientUUID: String = ClientUUID.make("presence")
    ) async -> PingResult {
        // Before the first answer (a cold start from a region event) the server decides.
        if let p = presence, !p.sharing { return .notSharing }
        guard fix.usable else { return .failed }
        var inside: Bool?
        if let p = presence, let stand = p.stand {
            inside = PresenceGeo.likelyInside(fix, stand: stand, radiusM: p.radiusM)
        }
        guard throttle.shouldSend(trigger, at: now, inside: inside) else { return .throttled }
        let body = PresencePingIn(
            clientUuid: clientUUID, at: fix.at, lat: fix.lat, lng: fix.lng, accuracyM: fix.accuracyM, trigger: trigger)
        do {
            presence = try await api.send(API.pingStationPresence(body))
            throttle.record(trigger, at: now, inside: inside)
            noOpenShift = false
            return .sent
        } catch {
            let failure = APIError.from(error)
            if case .problem(let p) = failure, p.status == 409, p.key == "no-open-shift" {
                noOpenShift = true
                return .noOpenShift
            }
            return .failed
        }
    }

    /// Sign-out or a business switch: forget everything.
    public func reset() {
        presence = nil
        available = true
        noOpenShift = false
        consentDismissed = false
        problem = nil
        throttle.reset()
    }
}
