import Foundation

/// An RFC 9457 problem document (`app/core/errors.py`). `type` is a `urn:epona:problem:*` URI;
/// screens key their copy by it (the same keys as the web's `problems.json`).
public struct Problem: Decodable, Sendable, Hashable, Error {
    public let type: String
    public let title: String
    public let status: Int
    public let detail: String?

    public init(type: String, title: String, status: Int, detail: String? = nil) {
        self.type = type
        self.title = title
        self.status = status
        self.detail = detail
    }

    enum CodingKeys: String, CodingKey { case type, title, status, detail }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = (try? c.decode(String.self, forKey: .type)) ?? "about:blank"
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        status = (try? c.decode(Int.self, forKey: .status)) ?? 0
        detail = try? c.decodeIfPresent(String.self, forKey: .detail)
    }

    /// The last path segment of the URN ("credits-exhausted"), used as the copy key.
    public var key: String {
        type.split(separator: ":").last.map(String.init) ?? type
    }
}

public enum APIError: Error, Sendable, Equatable {
    /// No answer (offline, timeout, dropped connection). Queueable writes go to the offline queue.
    case network
    /// The session is gone or never finished 2FA.
    case unauthenticated(Problem?)
    /// Any other problem document from the API.
    case problem(Problem)
    /// A 2xx whose body didn't match the model (a contract drift; the spec test should catch it).
    case decoding(String)
    /// The screen needs an endpoint that isn't in the API yet (see `FeatureFlags`).
    case unavailable(feature: String)

    public var problem: Problem? {
        switch self {
        case .problem(let p): p
        case .unauthenticated(let p): p
        default: nil
        }
    }

    /// Normalizes anything thrown by a call into an `APIError` (a non-API error means no answer).
    public static func from(_ error: any Error) -> APIError {
        (error as? APIError) ?? .network
    }

    /// Worth retrying later from the offline queue (no answer, or the server was overloaded).
    public var isTransient: Bool {
        switch self {
        case .network: true
        case .problem(let p): p.status == 408 || p.status == 425 || p.status == 429 || p.status >= 500
        default: false
        }
    }
}
