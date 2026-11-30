import Foundation

// Screens whose endpoints aren't in the API yet are built against a protocol with a stub that
// answers `APIError.unavailable`, behind a flag that is off by default. When the endpoint lands:
// add the Codable models + `API` endpoint, write the live implementation next to the stub,
// switch the flag on in `FeatureFlags.live`, and add the model to the spec check.
//
// No screen is waiting today. Wired since they landed (no flag any more): employee stations,
// the supply ledger and requests, close of day, payment proof, Pay by QR, discount reasons,
// barcodes, staff/owner account deletion, and the notification centre (`/v1/ops/notifications`,
// formerly the `officeInbox` stub). `businessAppPush` is on: the API sends tokens registered
// with `target: business_app` with the platform's APNs key.

public struct FeatureFlags: Sendable, Hashable, Codable {
    public var businessAppPush = true

    public init() {}

    /// What production ships with today.
    public static let live = FeatureFlags()
}

/// The stub for a screen whose endpoint doesn't exist yet (none today).
public struct UnavailableFeature: Sendable {
    public let name: String

    public init(_ name: String) { self.name = name }

    public var error: APIError { .unavailable(feature: name) }
}

/// Product QR labels: a bare product UUID or `epona:product:<uuid>`. Barcodes and SKUs are
/// matched by `ProductCode.find` (`Logic/StallLogic.swift`).
public enum ProductCode {
    public static func productID(from payload: String) -> UUID? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = trimmed.lowercased().hasPrefix("epona:product:")
            ? String(trimmed.dropFirst("epona:product:".count)) : trimmed
        return UUID(uuidString: raw)
    }
}
