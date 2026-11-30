import Foundation

// Guided tours (`app/modules/tours`): what this person already finished or skipped, per tour
// and version. The web's tours point at its own screens; the app shows the same topics as native
// step cards (`LearnCatalog`) and remembers them through the same endpoints.

/// `GET /v1/tours/me`: `{tour id: {version, status}}`.
/// spec: ToursOut
public struct ToursOut: Codable, Sendable, Hashable {
    /// Each value is a `TourStateOut`; read it with `state(of:)`.
    public let tours: [String: JSONValue]

    public init(tours: [String: JSONValue]) { self.tours = tours }

    enum CodingKeys: String, CodingKey, CaseIterable { case tours }

    /// One tour's saved answer (nil when never finished or skipped, or not readable).
    public func state(of tour: String) -> TourStateOut? {
        guard let value = tours[tour], let status = value["status"]?.string, let version = value["version"]?.int
        else { return nil }
        return TourStateOut(status: status, version: version)
    }
}

/// spec: TourStateOut
public struct TourStateOut: Codable, Sendable, Hashable {
    /// `done` | `skipped`.
    public let status: String
    public let version: Int

    public init(status: String, version: Int) {
        self.status = status
        self.version = version
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case status, version }
}

/// `PUT /v1/tours/me/{tour}`: finished or skipped (the latest answer wins).
/// spec: TourIn
public struct TourIn: Codable, Sendable, Hashable {
    /// `done` | `skipped`.
    public let status: String
    public let version: Int

    public init(status: String, version: Int) {
        self.status = status
        self.version = version
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case status, version }
}
